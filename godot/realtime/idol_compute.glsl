#[compute]
#version 450
// Ink Studio k9-matter (MIT): fixed-step rubble contacts and debris, then parallel
// covariance/centre updates. The contact pass preserves the source's body order.
layout(local_size_x = 128) in;

struct Body {
    vec4 center;    // xyz current center, w: 0 retired, 1 rubble, 2 debris
    vec4 rest;      // xyz rest center, w radius
    vec4 speed;     // xyz velocity, w inverse mass
    vec4 turn;      // xyz angular velocity, w inverse inertia
    vec4 q;         // rotation quaternion
    vec4 state;     // age, life, still substeps, sleeping
    vec4 part;      // contact radius, points, splats, fracture generation
    vec4 mark;      // xyz last stable center, w elapsed substeps (-1: no mark)
    vec4 mark_q;
    vec4 event;     // max hard collision this tick, count of landings, break, support touched
    vec4 contact[5]; // xyz point of contact and speed, per ordered rubble substep then debris
    vec4 points[18];
};

layout(std430,set=0,binding=0) readonly buffer RestRows { float rest_rows[]; };
layout(std430,set=0,binding=1) readonly buffer Membership { int owner[]; };
layout(std430,set=0,binding=2) buffer Bodies { Body bodies[]; };
layout(std430,set=0,binding=3) readonly buffer Reveal { float when_revealed[]; };
layout(std430,set=0,binding=4) readonly buffer ColliderLut { float lut[]; };
layout(std430,set=0,binding=5) readonly buffer Detached { uint detached[]; };
layout(std430,set=0,binding=6) readonly buffer Holes { vec4 holes[]; };
layout(std430,set=0,binding=7) writeonly buffer RenderRows { float out_rows[]; };
layout(std430,set=0,binding=8) readonly buffer MovingRows { int moving_rows[]; };
layout(push_constant,std430) uniform Params {
    ivec4 sizes;      // splats, bodies, cuts, phase
    vec4 world;       // collision field origin and spacing
    ivec4 dims;
    vec4 support;     // solid connectivity lattice origin and spacing
    ivec4 support_dims;
    vec4 clock;       // time, frame dt, rigid step, steps
    ivec4 render;     // rest-row count, moving-row count
} p;

int lattice(ivec3 c, ivec3 d) { return (c.x*d.y+c.y)*d.z+c.z; }
bool inside(ivec3 c, ivec3 d) {
    return all(greaterThanEqual(c,ivec3(0))) && all(lessThan(c,d));
}
float idol_radius(int base,float u) {
    float t=u*1024.0;
    int i=min(int(t),1023);
    float a=lut[base+max(i-1,0)], b=lut[base+i], c=lut[base+i+1], d=lut[base+min(i+2,1024)];
    float k=t-float(i), m0=i==0?c-b:0.5*(c-a), m1=i==1023?c-b:0.5*(d-b);
    return b+k*(m0+k*(3.0*(c-b)-2.0*m0-m1+k*(2.0*(b-c)+m0+m1)));
}
float idol_tube(vec3 q,vec3 dir,float r0,float r1) {
    float t=clamp(dot(q,dir)/dot(dir,dir),0.0,1.0);
    return length(q-dir*t)-mix(r0,r1,t);
}
int idol_perm(int i) { return int(lut[i]); }
float idol_grad(int i) { return lut[512+idol_perm(i)]; }
float idol_noise(vec3 q) {
    ivec3 v=ivec3(floor(q))&255;
    vec3 u=fract(q);
    u=u*u*(3.0-2.0*u);
    int a=idol_perm(v.x)+v.y, b=idol_perm(v.x+1)+v.y;
    int aa=idol_perm(a)+v.z, ab=idol_perm(a+1)+v.z, ba=idol_perm(b)+v.z, bb=idol_perm(b+1)+v.z;
    float z0=mix(mix(idol_grad(aa),idol_grad(ba),u.x),mix(idol_grad(ab),idol_grad(bb),u.x),u.y);
    float z1=mix(mix(idol_grad(aa+1),idol_grad(ba+1),u.x),mix(idol_grad(ab+1),idol_grad(bb+1),u.x),u.y);
    return mix(z0,z1,u.z);
}
// @authored-idol-shapes
#ifndef INK_IDOL_SHADER
// Keep the editor's static import valid. Runtime compilation requires the authored shapes.
float idol_authored_sdf(vec3 at) { return at.y + lut[0]; }
#endif

float wall(vec3 at) {
    float d=idol_authored_sdf(at);
    for(int i=0;i<p.sizes.z;i++) d=max(d,holes[i].w-distance(at,holes[i].xyz));
    if(d<0.0) {
        ivec3 c=ivec3(floor((at-p.support.xyz)/p.support.w));
        if(inside(c,p.support_dims.xyz)) {
            int q=lattice(c,p.support_dims.xyz);
            if(((detached[q>>5] >> (q&31))&1u) != 0u) return p.support.w*0.5;
        }
    }
    return d;
}

vec4 multiply(vec4 a,vec4 b) {
    return vec4(a.w*b.xyz+b.w*a.xyz+cross(a.xyz,b.xyz),a.w*b.w-dot(a.xyz,b.xyz));
}
vec3 rotate(vec4 q,vec3 v) {
    vec3 u=2.0*cross(q.xyz,v);
    return v+q.w*u+cross(q.xyz,u);
}
void angular_step(inout Body b,float dt) {
    float w=length(b.turn.xyz);
    if(w>1e-4) {
        float h=0.5*w*dt;
        b.q=normalize(multiply(vec4(b.turn.xyz*(sin(h)/w),cos(h)),b.q));
    }
}
float impulse(inout Body b,vec3 r,vec3 n,vec3 other_v,float other_mass,float bounce,out vec3 reaction) {
    reaction=vec3(0);
    vec3 speed=b.speed.xyz+cross(b.turn.xyz,r)-other_v;
    float vn=dot(speed,n);
    if(vn>=0.0) return 0.0;
    vec3 c=cross(r,n);
    float j=-(1.0+(vn<-2.0?bounce:0.0))*vn/(b.speed.w+b.turn.w*dot(c,c)+other_mass);
    b.speed.xyz += n*j*b.speed.w;
    b.turn.xyz += c*j*b.turn.w;
    reaction = n*j*other_mass;
    vec3 slip=speed-n*vn;
    float tl=length(slip);
    if(tl>1e-4) {
        vec3 u=slip/tl;
        vec3 f=cross(r,u);
        float jt=min(0.6*j,tl/(b.speed.w+b.turn.w*dot(f,f)));
        b.speed.xyz -= u*jt*b.speed.w;
        b.turn.xyz -= f*jt*b.turn.w;
    }
    return -vn;
}
void sleep_body(inout Body b) {
    b.state.w=1.0;
    b.speed.xyz=vec3(0);
    b.turn.xyz=vec3(0);
    b.mark.w=-1.0;
}
void step_rubble(int i,float h,int substep) {
    Body b=bodies[i];
    if(b.center.w!=1.0 || b.state.w>0.5) return;
    b.state.x += h;
    b.speed.y -= 20.0*h;
    b.center.xyz += b.speed.xyz*h;
    angular_step(b,h);
    float deepest=0.0;
    vec3 deep_dir=vec3(0);
    float hard=0.0;
    int contacts=0;
    for(int j=0;j<int(b.part.y);j++) {
        vec3 r=rotate(b.q,b.points[j].xyz), at=b.center.xyz+r;
        float d=wall(at);
        if(d>=0.01) continue;
        ++contacts;
        vec3 n=vec3(wall(at+vec3(.02,0,0)),wall(at+vec3(0,.02,0)),wall(at+vec3(0,0,.02)))-vec3(d);
        n/=max(length(n),1e-8);
        vec3 unused;
        hard=max(hard,impulse(b,r,n,vec3(0),0.0,0.25,unused));
        if(-d>deepest) { deepest=-d; deep_dir=n; }
    }
    if(deepest>0.0) b.center.xyz+=deep_dir*(min(0.3,deepest)*0.7);
    for(int other_i=0;other_i<p.sizes.y;other_i++) {
        if(other_i==i || bodies[other_i].center.w!=1.0 ||
            distance(b.center.xyz,bodies[other_i].center.xyz)>b.rest.w+bodies[other_i].rest.w+.1) continue;
        vec3 center=bodies[other_i].center.xyz;
        vec4 q=bodies[other_i].q;
        float lim=(b.part.x+bodies[other_i].part.x)*0.7;
        for(int j=0;j<int(b.part.y);j++) {
            vec3 r=rotate(b.q,b.points[j].xyz), at=b.center.xyz+r;
            if(distance(at,center)>bodies[other_i].rest.w+b.part.x) continue;
            for(int k=0;k<int(bodies[other_i].part.y);k++) {
                vec3 diff=at-(center+rotate(q,bodies[other_i].points[k].xyz));
                float d=length(diff);
                if(d>=lim || d<1e-5) continue;
                vec3 reaction;
                vec3 n=diff/d;
                float s=impulse(b,r,n,bodies[other_i].speed.xyz,
                    bodies[other_i].state.w<0.5?bodies[other_i].speed.w:0.0,.1,reaction);
                bodies[other_i].speed.xyz-=reaction;
                b.center.xyz+=n*((lim-d)*0.4);
                ++contacts;
                if(s>1.2 && bodies[other_i].state.w>0.5) {
                    bodies[other_i].state.w=0.0;
                    bodies[other_i].state.z=0.0;
                }
            }
        }
    }
    b.speed.xyz*=1.0-.15*h;
    b.turn.xyz*=1.0-(contacts>0?3.5:.3)*h;
    if(hard>1.5) {
        b.event.x=max(b.event.x,hard);
        b.event.y+=1.0;
        b.contact[substep]=vec4(b.center.xyz,hard);
    }
    if(hard>4.5 && b.part.z>140.0 && b.part.w<2.0) b.event.z=1.0;
    if(contacts>0) b.event.w=1.0;
    float speed=length(b.speed.xyz)+length(b.turn.xyz)*b.rest.w;
    // Preserve a half-second dwell at 120 Hz. Summing h in Float32 waits an
    // extra substep relative to Ink, changing the next body's impulse.
    b.state.z=contacts>0 && speed<.35 ? b.state.z+1.0 : 0.0;
    if(b.state.z>=60.0) sleep_body(b);
    if(b.state.w<0.5) {
        if(contacts==0) b.mark.w=-1.0;
        else if(b.mark.w<0.0) {
            b.mark=vec4(b.center.xyz,0.0); b.mark_q=b.q;
        } else {
            b.mark.w+=1.0;
            if(b.mark.w>=60.0) {
                float angle=2.0*acos(clamp(abs(dot(b.mark_q,b.q)),0.0,1.0));
                if(distance(b.mark.xyz,b.center.xyz)+angle*b.rest.w<.06) sleep_body(b);
                else { b.mark=vec4(b.center.xyz,0.0); b.mark_q=b.q; }
            }
        }
    }
    if(b.center.y<-30.0) b.center.w=0.0;
    bodies[i]=b;
}
void step_debris(int i,float dt) {
    Body b=bodies[i];
    if(b.center.w!=2.0) return;
    b.speed.y-=18.0*dt;
    b.center.xyz+=b.speed.xyz*dt;
    angular_step(b,dt);
    float ground=(abs(b.center.x)<2.2 && abs(b.center.z)<1.8?1.2:0.0)+min(b.rest.w*.5,.25);
    if(b.center.y<ground) {
        b.center.y=ground;
        float hard=-b.speed.y;
        if(hard>1.2) {
            b.event.x=hard; b.event.y=1;
            b.contact[4]=vec4(b.center.xyz,hard);
        }
        b.event.w=1;
        b.speed.y=hard>1.0?hard*.32:0.0;
        b.speed.xz*=.55;
        b.turn.xyz*=.5;
    }
    b.state.y-=dt;
    if(b.state.y<=0) b.center.w=0.0;
    bodies[i]=b;
}

void write_splat(uint i,uint dest,bool fixed_row) {
    uint a=i*16u, b=dest*20u;
    vec3 center=vec3(rest_rows[a],rest_rows[a+1],rest_rows[a+2]);
    float density=p.clock.x>=when_revealed[i]?rest_rows[a+3]:0.0;
    mat3 s=mat3(
        rest_rows[a+4],rest_rows[a+5],rest_rows[a+6],
        rest_rows[a+5],rest_rows[a+8],rest_rows[a+9],
        rest_rows[a+6],rest_rows[a+9],rest_rows[a+10]);
    int part=owner[i];
    if(part==-2 || (fixed_row && part>=0)) density=0.0;
    if(!fixed_row && part>=0) {
        Body piece=bodies[part];
        if(piece.center.w==0.0) density=0.0;
        else {
            vec4 q=piece.q;
            mat3 R=mat3(rotate(q,vec3(1,0,0)),rotate(q,vec3(0,1,0)),rotate(q,vec3(0,0,1)));
            center=piece.center.xyz+R*(center-piece.rest.xyz);
            if(piece.center.w==2.0 && piece.state.y<.4) s*=pow(max(0.0,piece.state.y/.4),2.0);
            s=R*s*transpose(R);
        }
    }
    out_rows[b]=s[0][0]; out_rows[b+1]=s[1][0]; out_rows[b+2]=s[2][0]; out_rows[b+3]=center.x;
    out_rows[b+4]=s[0][1]; out_rows[b+5]=s[1][1]; out_rows[b+6]=s[2][1]; out_rows[b+7]=center.y;
    out_rows[b+8]=s[0][2]; out_rows[b+9]=s[1][2]; out_rows[b+10]=s[2][2]; out_rows[b+11]=center.z;
    uint c=uint(rest_rows[a+7]);
    out_rows[b+12]=float(c&255u)/255.0; out_rows[b+13]=float((c>>8u)&255u)/255.0;
    out_rows[b+14]=float((c>>16u)&255u)/255.0; out_rows[b+15]=density*.25;
    out_rows[b+16]=0; out_rows[b+17]=0; out_rows[b+18]=0;
    out_rows[b+19]=(int(rest_rows[a+11])&32)!=0?50.0:0.0;
}
void main() {
    uint i=gl_GlobalInvocationID.x;
    if(p.sizes.w==1) {
        if(i<uint(p.render.x)) write_splat(i,i,true);
    } else if(p.sizes.w==2) {
        uint first=uint(p.render.x), moving=uint(p.render.y);
        if(i<moving) write_splat(uint(moving_rows[i]),first+i,false);
        else if(first+i-moving<uint(p.sizes.x)) write_splat(first+i-moving,first+i,false);
    } else if(i==0u && p.clock.y>0.0) {
        for(int n=0;n<p.sizes.y;n++) {
            bodies[n].event=vec4(0);
            for(int k=0;k<5;k++) bodies[n].contact[k]=vec4(0);
        }
        for(int k=0;k<int(p.clock.w);k++)
            for(int n=p.sizes.y-1;n>=0;n--) step_rubble(n,p.clock.z,k);
        for(int n=p.sizes.y-1;n>=0;n--) step_debris(n,min(.033,p.clock.y));
    }
}
