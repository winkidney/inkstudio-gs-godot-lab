// Rest-pose CAD rows + independently evaluated stage clock. No baked frames.
uniform int legendary_kind = 0;
uniform vec3 legendary_beat = vec3(0.0);

vec3 legendary_position(vec3 p, int tag) {
	float drift = legendary_beat.x;
	float breath = legendary_beat.y;
	float flutter = legendary_beat.z;
	if (legendary_kind == 19 && tag >= 1 && tag <= 3) {
		float tail = tag == 3 ? 0.0 : 0.22 * smoothstep(0.70, 4.8, p.x);
		if (tag == 2) tail += 0.10 * smoothstep(0.44, 2.82, abs(p.z + 0.22));
		float fin = tag == 3 ? 0.089 * smoothstep(1.3, 4.1, abs(p.z)) : 0.0;
		return p + vec3(0.79 * drift, 0.18 * breath + tail * flutter - fin * drift, 0.12 * breath);
	}
	if (legendary_kind == 20 && tag == 4) {
		return p + vec3(0.0, 0.102 * breath * smoothstep(1.06, 5.39, p.y), (p.z + 0.14) * 0.042 * breath);
	}
	if (legendary_kind == 21) {
		if (tag == 6) return p + vec3(0.0, 0.185 * breath, 0.119 * breath);
		if (tag == 7) {
			float grip = 1.0 - smoothstep(0.93, 3.83, abs(p.x));
			return p + grip * vec3(0.0, 0.185 * breath, 0.119 * breath);
		}
		if (tag == 8) {
			float u = p.x / 3.90;
			float tension = clamp(1.0 - u*u, 0.0, 1.0);
			return p + tension * vec3(0.0, 0.225 * breath + 0.044 * flutter, -0.15 * breath);
		}
	}
	return p;
}

vec3 legendary_colour(vec3 col, int tag, float heat_visibility) {
	if (legendary_kind != 20) return col;
	float breath = legendary_beat.y;
	vec3 rgb = col * 255.0;
	if (tag == 5) {
		rgb = mix(rgb, vec3(255.0, 136.0 + 45.0 * breath, 51.0), 0.47 + 0.32 * breath);
	} else {
		float gain = heat_visibility * (0.24 + 0.76 * breath);
		rgb += vec3(89.0, 38.0, 11.0) * gain;
	}
	return clamp(floor(rgb + 0.5), 0.0, 255.0) / 255.0;
}
