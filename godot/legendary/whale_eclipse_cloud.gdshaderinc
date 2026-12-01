uniform vec3 swim_sun_center;
uniform float swim_sun_radius = 12.0;
uniform float swim_halo = 0.0;
uniform vec3 swim_cloud_r;
uniform vec3 swim_cloud_u;
uniform vec3 swim_cloud_n;

float swim_solar_halo(vec2 ndc, mat4 inverse_view) {
	vec2 q = ndc*vec2(900.0/620.0,-1.0)*whale_solar_tangent;
	vec3 ray = normalize(inverse_view[0].xyz*q.x + inverse_view[1].xyz*q.y - inverse_view[2].xyz);
	vec3 to=swim_sun_center-whale_sky_eye;
	if (dot(ray,to)<=0.0) return 0.0;
	float r=length(cross(ray,to))/swim_sun_radius;
	return (1.0-smoothstep(.95,1.45,r))*smoothstep(.77,1.015,r);
}

float swim_wisp(vec2 p, vec2 center, vec2 radii, float salt) {
	vec2 t=p-center;
	float rag=.042*sin(t.x*3.29+salt)+.022*cos(t.x*6.82);
	float stroke=t.y+t.x*.083+rag;
	float n=length(vec2(t.x/radii.x,stroke/radii.y));
	return (1.0-smoothstep(.55,1.0,n))*(.59+.41*cos(t.x*.72+salt)*cos(t.x*.72+salt));
}

float swim_cirrus(vec3 eye, vec3 ray) {
	float facing=dot(ray,swim_cloud_n);
	if (abs(facing)<.01) return 0.0;
	vec3 plane=whale_source+swim_cloud_n*4.60;
	float t=dot(plane-eye,swim_cloud_n)/facing;
	if (t<=0.0) return 0.0;
	vec3 p=eye+ray*t-whale_source;
	vec2 q=vec2(dot(p,swim_cloud_r),dot(p,swim_cloud_u));
	float m=swim_wisp(q,vec2(-5.20,1.26),vec2(5.3,.41),1.51);
	m=max(m,.81*swim_wisp(q,vec2(-4.70,2.06),vec2(4.2,.27),2.24));
	m=max(m,.88*swim_wisp(q,vec2(4.61,1.47),vec2(4.7,.32),.85));
	m=max(m,.65*swim_wisp(q,vec2(7.31,2.68),vec2(3.6,.26),.46));
	return m;
}

vec3 swim_subcell_glow(vec3 base, vec2 uv, vec2 ndc, float d, bool hit, bool animal,
		mat4 inverse_view, mat4 inverse_projection, vec2 raster) {
	if (!hit) {
		float surround=swim_solar_halo(ndc,inverse_view);
		base+=vec3(.24,.137,.059)*surround*swim_halo;
	}
	if (!animal && whale_phase.x>.36) {
		// A very tight native-pixel halo samples the *posed* scene depth
		// next to the silhouette. Only sun-facing high geometry can seed it.
		for (int i=0; i<2; i++) {
			vec2 side= i==0 ? vec2(0,1) : vec2(-1,1);
			vec2 nei_uv=uv+side*1.85/raster;
			float near_d=texture(prior_depth,nei_uv).r;
			if (near_d > d+.0034) {
				vec4 adj=inverse_projection*vec4(nei_uv*2.0-1.0,near_d,1.0);
				vec3 eye=(inverse_view*vec4(adj.xyz/adj.w,1.0)).xyz;
				if (eye.y>3.13) {
					float lit=whale_visibility(eye+normalize(whale_source-eye)*.20,.102);
					base+=vec3(.127,.080,.028)*lit*whale_phase.x;
				}
			}
		}
	}
	return base;
}
