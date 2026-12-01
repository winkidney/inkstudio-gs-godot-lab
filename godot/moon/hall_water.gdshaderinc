uniform sampler2D hall_wet_atlas : filter_nearest, repeat_disable;
uniform vec4 hall_water_lamps;
uniform vec4 hall_water_rock;
uniform vec4 hall_petals[2]; // x,z,seconds since actual touchdown,gain

vec2 hall_ripple_texels(vec3 p, mat3 axes) {
	vec2 offset = vec2(0.0);
	for (int i = 0; i < 2; i++) {
		vec4 impact = hall_petals[i];
		if (impact.z < 0.0 || impact.w <= 0.0) continue;
		vec2 d = p.xz - impact.xy;
		float radius = max(.035, length(d));
		float edge = radius - (.055 + 0.94 * impact.z);
		float v = cos(edge * 25.0) * exp(-edge * edge * 25.0) * exp(-impact.z * 1.15);
		vec3 direction = axes * vec3(d.x / radius, 0.0, d.y / radius);
		offset += vec2(direction.x, -direction.y) * v * impact.w;
	}
	return offset;
}

vec3 hall_water_spill(vec3 p) {
	if (dot(hall_water_lamps, vec4(1.0)) <= .001) return vec3(0.0);
	// Two precomputed physical lobes, each following the real wet columns.
	// This is additional incoming light, not a painted or pasted reflection.
	ivec2 q = ivec2(clamp(p.xz / 13.0 + 0.5, vec2(0.0), vec2(0.999999)) * 160.0);
	vec4 left = texelFetch(hall_wet_atlas, q, 0);
	vec4 right = texelFetch(hall_wet_atlas, q + ivec2(0, 160), 0);
	float direct = dot(mix(left, right, hall_water_rock), hall_water_lamps);
	return min(0.91, direct) * vec3(.73,.42,.184);
}
