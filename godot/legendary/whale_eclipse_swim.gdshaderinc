// Shared by the native splats and the original shadow-casting CAD.
uniform vec4 swim_stations[7]; // x, displacement, dY/dX, unused
uniform vec3 swim_glide;
uniform vec2 swim_jaw;
uniform vec3 swim_tail;
uniform vec4 swim_pec;

vec2 swim_spine(float x) {
	int k = 0;
	for (int i=1; i<6; i++) if (x>=swim_stations[i].x) k=i;
	vec4 a=swim_stations[k], b=swim_stations[k+1];
	float w=b.x-a.x;
	float t=clamp((x-a.x)/w,0.0,1.0), q=1.0-t;
	float y=(1.0+2.0*t)*q*q*a.y + t*t*(3.0-2.0*t)*b.y + t*q*q*a.z*w - t*t*q*b.z*w;
	float dy=6.0*t*q*(b.y-a.y)/w + q*(1.0-3.0*t)*a.z + t*(3.0*t-2.0)*b.z;
	return vec2(y, x>=swim_stations[0].x && x<=swim_stations[6].x ? dy : 0.0);
}

mat3 swim_rot_x(float r) {
	float c=cos(r),s=sin(r);
	return mat3(vec3(1,0,0),vec3(0,c,s),vec3(0,-s,c));
}

mat3 swim_rot_y(float r) {
	float c=cos(r),s=sin(r);
	return mat3(vec3(c,0,-s),vec3(0,1,0),vec3(s,0,c));
}

mat3 swim_rot_z(float r) {
	float c=cos(r),s=sin(r);
	return mat3(vec3(c,s,0),vec3(-s,c,0),vec3(0,0,1));
}

vec3 swim_local(vec3 p, int tag, out mat3 axes) {
	axes=mat3(1.0);
	vec3 r=p;
	if (tag==2) {
		vec3 hinge=vec3(4.22,6.06,-.22);
		float w=smoothstep(.33,1.64,length((p-hinge).xz*vec2(1.0,.84)));
		axes=swim_rot_z(w*swim_tail.x)*swim_rot_x(w*swim_tail.z);
		r=hinge+axes*(p-hinge)+vec3(0,w*swim_tail.y,0);
	} else if (tag==3) {
		float m=sign(p.z);
		vec3 hinge=vec3(-1.82,4.71,m*1.07);
		float w=smoothstep(.0,1.18,abs(p.z)-1.025);
		float drive=m*swim_pec.x;
		float fold=1.0-.14*drive*w;
		axes=swim_rot_z(w*(.048+.088*swim_pec.z+.104*swim_pec.w)) *
			swim_rot_y(m*w*(-.125*drive+.062*swim_pec.z+.175*swim_pec.w)) *
			swim_rot_x(m*w*(.02+.08*swim_pec.y+.206*drive+.077*swim_pec.w));
		axes[2]*=fold;
		r=hinge+axes*(p-hinge);
	}
	vec2 by=swim_spine(p.x);
	float lower=1.0-smoothstep(4.63,5.28,p.y);
	float jaw=(1.0-smoothstep(-5.05,-2.01,p.x))*lower;
	float folds=smoothstep(-5.25,-3.61,p.x)*(1.0-smoothstep(1.24,3.02,p.x))*lower;
	r.y+=by.x+jaw*swim_jaw.x+folds*swim_jaw.y;
	axes[0].y+=by.y;
	return r+swim_glide;
}
