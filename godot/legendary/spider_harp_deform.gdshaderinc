uniform float spider_frame = -1.0;
uniform vec4 web_bones[9];
uniform sampler2D web_receiver : filter_nearest, repeat_disable;
uniform vec4 web_emitter; // first travel u, return u, strength, bank (0=pluck, 1=impact)
uniform vec3 web_tip;
float ink_silk_receiver_tap(int row, int tap) {
	vec4 values = texelFetch(web_receiver, ivec2(row % 512, row / 512 + 161*(tap / 4)), 0);
	int lane = tap % 4;
	if (lane == 0) return values.r;
	if (lane == 1) return values.g;
	if (lane == 2) return values.b;
	return values.a;
}
float ink_silk_receiver_sample(int row, float u, int bank) {
	float x = clamp((u+0.9) / 0.30, 0.0, 6.0);
	int j = int(floor(x));
	int i = bank*7;
	return mix(ink_silk_receiver_tap(row,i+j), ink_silk_receiver_tap(row,i+min(j+1,6)), fract(x));
}
vec2 wave_distances(float u, float center, float age, float speed) {
	vec2 partner = vec2(center-age*speed, center+age*speed);
	vec2 reflect_pos = 1.0-abs(mod(partner+1.0, 4.0)-2.0);
	return u-reflect_pos;
}
vec3 wave(float u, float band, float frame, out float sheen) {
	float grip = max(0.0, 1.0-u*u);
	float pull = smoothstep(57.0, 70.0, frame)*(1.0-smoothstep(71.0, 78.0, frame));
	vec3 d = vec3(0, -0.10, 0.61) * grip*pull*exp(-pow((u-0.59)*4.7, 2.0)) * float(band == 2.0);
	sheen = 0.0;
	float ghost = 2.0-band;
	float age = frame-72.0-12.0*ghost;
	if (age >= 0.0 && age < 77.0) {
		vec2 w = wave_distances(u, 0.59, age, 0.022);
		vec2 v = exp(-pow(abs(w)*vec2(5.0, 5.5), vec2(2.0)));
		float packet = 0.71*smoothstep(0.0, 9.0, age)*(1.0-smoothstep(31.0, 77.0, age))*pow(0.59, ghost);
		float bend = (v.x*cos(12.0*w.x) + v.y*cos(13.0*w.y)) * packet;
		d += vec3(0.0, 0.57, 0.29)*bend*grip;
		sheen = packet * max(v.x, v.y);
	}
	float hit = frame-196.0-abs(band-1.0)*4.0;
	if (hit >= 0.0 && hit < 91.0) {
		vec2 w = wave_distances(u, -0.26, hit, 0.032);
		vec2 v = exp(-pow(abs(w)*vec2(3.6, 4.7), vec2(2.0)));
		float packet = smoothstep(0.0, 6.0, hit)*(1.0-smoothstep(18.0, 91.0, hit))*pow(0.75, abs(band-1.0));
		float bend = (v.x*cos(10.0*w.x) + v.y*cos(11.0*w.y))*packet;
		d += vec3(0.0, -0.33, -0.39)*bend*grip;
		sheen = max(sheen, packet*max(v.x, v.y));
	}
	return d;
}
void ink_spider_harp(int row, float frame, inout vec3 p, inout mat3 cov, inout vec3 col) {
	if (frame < 0.0) return;
	int j = row >= 75295 && row < 75451 ? 0 : -1;
	j = row >= 76145 && row < 76451 ? 1 : j;
	j = row >= 76451 && row < 76957 ? 2 : j;
	if (j >= 0) {
		// P12-004, P12-007 and P12-008. Fixed joints/roots are not modified.
		if (frame > 30.0 && frame < 124.0) {
			vec4 a = web_bones[3*j];
			vec4 b = web_bones[3*j+1];
			vec4 c = web_bones[3*j+2];
			mat3 rot = transpose(mat3(a.xyz, b.xyz, c.xyz));
			p = rot*p + vec3(a.w, b.w, c.w);
			cov = rot*cov*transpose(rot);
			if (j == 2) {
				float glint = smoothstep(50.0, 62.0, frame)*(1.0-smoothstep(72.0, 83.0, frame));
				col = mix(col, vec3(0.76, 0.66, 0.51), glint*0.65*(1.0-smoothstep(.08,.43,length(web_tip-p))));
			}
		}
		return;
	}
	float band = -1.0;
	float span = 1.0;
	if (row >= 76957 && row < 78491) { band = 0.0; span = 4.18; }
	if (row >= 78763 && row < 80292) { band = 1.0; span = 4.20; }
	if (row >= 80564 && row < 81837) { band = 2.0; span = 3.92; }
	if (band >= 0.0) {
		float u = clamp(p.x/span, -1.0, 1.0);
		float sheen = 0.0;
		p += wave(u, band, frame, sheen);
		vec3 bright = frame < 196.0 ? vec3(0.96, 0.847, 0.675) : vec3(0.72, 0.87, 0.88);
		col = mix(col, bright, min(0.90, sheen*1.44));
	} else if (row >= 0 && web_emitter.z > .001) {
		int bank = int(web_emitter.w);
		float w0 = ink_silk_receiver_sample(row, web_emitter.x, bank);
		float w1 = ink_silk_receiver_sample(row, web_emitter.y, bank);
		float w = web_emitter.z * (w0 + w1 * 0.62);
		vec3 bounce = bank == 0 ? vec3(0.65, 0.43, 0.18) : vec3(0.22, 0.53, 0.63);
		if (w > .0001) col = min(vec3(1.0), col + bounce*w*(0.72+0.48*col));
	}
}
