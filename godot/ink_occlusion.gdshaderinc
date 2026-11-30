// Ink Studio's signed-distance ray test from volume-light.js (MIT).
// Only the static geometry is sampled into the volume, not colours or visibility frames.
uniform bool ink_has_sdf = false;
uniform sampler3D ink_sdf : filter_linear, repeat_disable;
uniform vec3 ink_sdf_lo;
uniform vec3 ink_sdf_hi;
uniform vec4 ink_sdf_march; // bias, min step, safety, step count

float ink_sdf_at(vec3 p) {
	vec3 uv = (p - ink_sdf_lo) / (ink_sdf_hi - ink_sdf_lo);
	if (any(lessThan(uv, vec3(0.0))) || any(greaterThan(uv, vec3(1.0)))) {
		return max(0.01, length(p - clamp(p, ink_sdf_lo, ink_sdf_hi)));
	}
	return textureLod(ink_sdf, uv, 0.0).r;
}

bool ink_sdf_blocked(vec3 from, vec3 dir, float stop) {
	float at = ink_sdf_march.x;
	for (int i = 0; i < int(ink_sdf_march.w) && at < stop; i++) {
		float sdf = ink_sdf_at(from + dir * at);
		if (sdf < 0.0) return true;
		at += max(ink_sdf_march.y, sdf * ink_sdf_march.z);
	}
	return false;
}

bool ink_sdf_between(vec3 from, vec3 to) {
	vec3 d = to - from;
	float n = length(d);
	return n > 1e-6 && ink_sdf_blocked(from, d / n, n);
}
