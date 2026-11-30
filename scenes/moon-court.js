'use strict';

// C01-A01. The source rows are surface samples of the editable Blender mesh,
// not samples of pixels or captured animation.
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const crypto = require('node:crypto');
const M = require('./moon-court-state.cjs');
const model = require('./moon-court-data/model.json');
const packed = zlib.gunzipSync(fs.readFileSync(path.join(__dirname,'moon-court-data/static-surfaces.f32.gz')));
if (model.design!==M.spec.design || model.schema!==2 || model.stride!==14 || packed.length!==4*model.stride*model.splat_rows ||
  crypto.createHash('sha256').update(packed).digest('hex')!==model.surface_sha256) throw new Error('C01 surface package is invalid');
const rows=new Float32Array(packed.buffer,packed.byteOffset,packed.length/4);
const P = [
  0x171c32,0x1d2239,0x222842,0x262e47,0x2b334e,0x323b56,0x384263,0x3b4866,0x414c6b,
  0x26324e,0x283650,0x30415c,0x465472,0x506184,0x637493,0x7789a5,0x8da0bb,0xa7b5cc,
  0x55546f,0x686b86,0x767b93,0x878ba4,0x9398ad,0xa3a6b9,0xb4b4c8,0xc2bfd0,0xd0ccda,0xdcd7dd,
  0x382e41,0x4b3e53,0x5e4e64,0x705d6d,0x826b77,0x6c6577,0x877781,0xa194a4,0xb9aebb,
  0x526758,0x697b6c,0x7c8b7d,0x8e9b88,0x9da99a,0xb2c0a9,0xcdd3bc,0xdbdcc5,0xe8e4ca,
  0xf5ecd3,0xfff6de,0x9c6b55,0xce9462,0xefb575,0xfac27b,0xffd399,0xf1dfa8,0xfbf3dd,
];
const tau=Math.PI*2;
// The satin mirror is horizontal. A slight diagonal presentation angle
// gives the same moon a line of sight through the gap east of the pavilion.
const moonAt=[5.287737,3.593971,-3.642615];
const rgb=h=>[h>>16,(h>>8)&255,h&255];

function veil(id,radius,height,color,near) {
  const width=1024, h=144, pixels=new Uint8Array(width*h*4);
  const bell=(u,mid,falloff)=>Math.exp(-((u-mid)**2)/falloff);
  for(let y=0;y<h;y++) for(let x=0;x<width;x++) {
    const u=x/width+.055, v=1-y/(h-1);
    // The near ridge stays lower than the distant left crest and leaves an
    // open moonlit pocket on the right. These bands only colour the sky.
    const peak=(near?.65:.67) + (near?.105:.152)*bell(u,.563,.0031)+.085*bell(u,.410,.0015)-
      .090*bell(u,.494,.0024)+.020*Math.cos(tau*(u*21+.39))+.009*Math.sin(tau*u*53);
    const ledge=near?.86:.65;
    const rock=ledge*Math.max(0,Math.min(1,(peak-v)*94+0.5));
    const mist=(near?.13:.19)*Math.exp(-((v-peak+.029)**2)/.013)*
      (.76+.24*Math.cos(tau*(u*4+v*3)));
    const idx=(y*width+x)*4;
    const hue=color.map((c,k)=>Math.min(255,Math.round(c+mist*89*(.76+k*.12))));
    pixels.set([...hue,Math.round(255*Math.min(1,rock+mist))],idx);
  }
  return {id,radius,height,image:{width,height:h,pixels},opacity:1};
}

function moon(B) {
  // A distant moon proxy outside the physical disc. It survives both actual
  // capture cameras. Its crater pigment is procedural on the sphere.
  const d=moonAt, r=.584, first=B.count();
  // A minimal halo at the image silhouette is furnished by the sky layers;
  // the bright disk itself is real emissive volume in both renderers.
  for(let j=0;j<690;j++) {
    const y=1-2*(j+.5)/690, k=Math.sqrt(1-y*y), phi=j*2.3999632297;
    const x=k*Math.cos(phi), z=k*Math.sin(phi);
    const m=.5+.25*Math.sin(x*17+y*9+Math.sin(z*12))+.16*Math.sin(y*22-z*11);
    let col=rgb([0xc0bed0,0xdad4d6,0xede3d0,0xf8efda,0xfff4dc][Math.min(4,Math.floor(m*5.1))]);
    if (x*.45-y*.75>.3) col=col.map((c,i)=>Math.min(255,c+(i===2?3:6)));
    B.disc(d[0]+r*x,d[1]+r*y,d[2]+r*z,[x,y,z],.047,.010,col,2.78,{em:true});
  }
  B.describeSplats(first,B.count(),{object:'C01-bg-moon',material:'moonlight'});
}
function boneFor(part) {
  if(part.group!=='P11')return -1;
  if(part.source.startsWith('ear_'))return 3;
  if(part.source==='rabbit_head'||part.source.startsWith('eye_'))return 2;
  if(['rabbit_body','rabbit_haunch'].includes(part.source))return 1;
  return 0;
}
module.exports = ({makeBuilder,KIT:K})=>({
  id:'moon-court',name:'桂岛环水 · Moon Court',seed:1501,
  build(seed) {
    const B=makeBuilder(seed,P,{initialCapacity:model.splat_rows+1024});
    const ids=[], bones=[];
    let prev=-1,start=0;
    function flush(){
      if(prev>=0)B.describeSplats(start,B.count(),{object:model.parts[prev].id,material:model.parts[prev].group});
    }
    for(let i=0;i<rows.length;i+=model.stride) {
      const id=rows[i+13];
      if(id!==prev){flush();prev=id;start=B.count();}
      const part=model.parts[id], bone=boneFor(part), j=B.count();
      const [x,y,z]=rows.subarray(i,i+3), n=rows.subarray(i+3,i+6);
      const a=rows[i+9], b=rows[i+10], thickness=rows[i+11];
      const color=rgb(rows[i+12]), emission=part.source==='amber_diffuser'?{em:true}:undefined;
      const density=part.group==='P10'?1.69:2.83;
      if (rows[i+6]===0 && rows[i+7]===0 && rows[i+8]===0)
        B.disc(x,y,z,n,a,thickness,color,density,emission);
      else
        B.dab(x,y,z,n,rows.subarray(i+6,i+9),a,b,thickness,color,density,emission);
      if (bone>=0){ids.push(j);bones.push(bone);}
    }
    flush();
    moon(B);
    const firstFX=B.count();
    for(const drop of M.spec.drops) B.iso(0,-40,0,M.spec.petal.sigma,M.spec.petal.color,M.spec.petal.density,{em:true});
    // Rows are reserved at authoring time but their positions, covariance and
    // opacity are evaluated anew at every reference tick.
    for(let i=0;i<M.spec.ring.capacity;i++) B.disc(0,-40,0,[0,1,0],.035,.006,M.spec.ring.color,.6,{em:true});
    const wl=M.spec.waterY;
    const water=K.procedural.waterBodies.scene([K.procedural.waterBodies.create({
      id:'cistern',bounds:{min:[-M.spec.radius,-M.spec.radius],max:[M.spec.radius,M.spec.radius]},resolution:[64,64],
      sample:(x,z)=>M.wet(M.spec,x,z)?{bed:.4602,surface:wl,current:[0,0]}:null,
      optics:{optical:{reflection:.46,scattering:.26,absorption:10.2,scatteringColor:'#15233e',reflectionColor:'#acb6dc'},
        deepTint:[.046,.070,.138],depthRange:[.05,.27],surface:.44,foam:0,refraction:0,caustics:0,
        reflection:{plane:'cistern',distortion:0,blur:.5}},
    })]);
    const env={
      defaults:{zenith:'#333e58',horizon:'#272f48',ground:'#1b2035',sunStrength:0,daylight:.16},
    };
    const camDist=Math.hypot(20.2,10.35);
    const world=B.finish({id:'moon-court',bg:[28,34,55],radius:11.4,detail:24,dither:.043,
      cam:{target:[0,1.75,0],dist:camDist,yaw:-20*Math.PI/180,pitch:29.5*Math.PI/180,ortho:true,
        fov:2*Math.atan((16.65*620/900)/(2*camDist)),sway:0},
      look:{pixel:true,native:true,splatCoverage:'continuous',horizonBands:{
        camera:{yaw:[-180,180],pitch:[-90,90]},bands:[
          veil('far-blue-range',124,[-180,67],[30,39,64],false),
          veil('slate-foothills',94,[-146,55],[22,29,49],true),
        ]}},
      water, skyEnvironment:env, reflections:[K.reflection.plane({id:'cistern',at:[0,wl,0]})],
    });
    const impacts=M.contacts(M.spec), matrix=Float32Array.from(M.pose(M.spec,0));
    K.bones.bind(world,{ids,bid:bones,M:matrix,pose:t=>matrix.set(M.pose(M.spec,t))});
    const update=world.anim.update.bind(world.anim), data=world.data;
    world.anim.update=(dt,t)=>{
      update(dt,t);
      const s=M.visible(M.spec,impacts,t), p=M.spec.petal, r=M.spec.ring;
      function set(j, at, d, A, Y, C=A, XZ=0) {
        const o=(firstFX+j)*16;
        data.set(at??[0,-40,0],o);
        data[o+3]=at?d:0;
        data[o+4]=A; data[o+5]=0; data[o+6]=XZ; data[o+8]=Y; data[o+9]=0; data[o+10]=C;
      }
      for(let i=0;i<s.petals.length;i++)set(i,s.petals[i],p.density,p.sigma**2,p.thickness**2);
      const ring=s.rings[0];
      for(let i=0;i<r.capacity;i++) {
        const a=tau*i/r.capacity,u=Math.cos(a), v=Math.sin(a);
        let at=null, wide=.018**2;
        if(ring) {
          const x=ring.at[0]+u*ring.radius,z=ring.at[2]+v*ring.radius;
          if(M.wet(M.spec,x,z))at=[x,M.spec.waterY+r.lift,z];
          wide=Math.max(.018,ring.radius*tau/r.capacity*.72)**2;
        }
        const narrow=.018**2;
        set(s.petals.length+i,at,ring?.alpha??0,
          u*u*narrow+v*v*wide,.006**2,v*v*narrow+u*u*wide,u*v*(narrow-wide));
      }
    };
    // Exporter takes the static rows only; this recipe is evaluated locally
    // in the runtime, not emitted as PLY positions at the reference time.
    world.moonCourt={...M.spec, moonAt, firstFX, partCount: model.parts.length, geometrySha:model.surface_sha256};
    world.anim.update(0,0);
    return world;
  },
});
