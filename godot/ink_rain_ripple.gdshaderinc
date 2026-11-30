// Ink Studio src/ripple-field.js ring kernel and cli/scene-optics.js plane hit,
// (c) 2026 siliconjungle, MIT.
uniform int rain_ripple_slot = -1;
uniform int rain_ripple_count = 0;
uniform vec4 rain_ripple_rings[64]; // x, z, travelled radius, fading strength
uniform vec4 rain_ripple_shape;
uniform vec4 rain_ripple_bounds;
uniform float rain_ripple_y;
uniform float rain_ripple_footprint;
varying flat float v_ripple_layer;
varying flat vec4 v_ripple_surface; // centroid xyz, radius
varying flat vec3 v_ripple_n;
varying flat vec3 v_ripple_eye;
varying flat float v_ripple_depth;
varying vec3 v_ripple_ray_point;

vec4 ink_reflection(int refl, vec3 n, vec3 view) {
	float nv = clamp(dot(n, view), 0.0, 1.0);
	float up = n.y * 2.0 * nv - view.y;
	vec3 tint = up < 0.0 ? refl_ground[refl] : refl_sky[refl];
	// w = 1 marks Ink's scene sky; otherwise use the material's three-colour environment.
	float k = refl_params[refl].w > 0.5 ? (up > 0.0 ? sqrt(up) : clamp(-3.0 * up, 0.0, 1.0)) : smoothstep(0.0, 0.8, abs(up));
	vec3 rc = mix(refl_horizon[refl], tint, k);
	float f0 = refl_params[refl].x;
	float fres = f0 + (1.0 - f0) * pow(1.0 - nv, refl_params[refl].y);
	return vec4(rc, clamp(fres * refl_params[refl].z, 0.0, 1.0));
}

vec2 ink_ripple_slope(vec2 position, vec4 drop) {
	vec4 shape = rain_ripple_shape;
	vec2 offset = position - drop.xy;
	float radius = length(offset), travel = radius - drop.z;
	if (radius < 1e-8 || abs(travel) >= shape.z) return vec2(0.0);
	float envelope = (1.0 - smoothstep(0.2, 1.0, abs(travel) / shape.z))
		* smoothstep(0.0, shape.y * 0.25, drop.z) * exp(-shape.w * radius);
	return offset * (drop.w * sin(TAU * travel / shape.y) * envelope / radius);
}

vec4 ink_ripple_reflection() {
	vec3 ray = v_ripple_ray_point - v_ripple_eye;
	vec3 position = v_ripple_surface.xyz;
	vec3 n = v_ripple_n;
	float facing = dot(n, ray);
	if (abs(facing) >= 1e-7) {
		float along = dot(n, position - v_ripple_eye) / facing;
		if (along >= 0.0 && abs(along - 1.0) * v_ripple_depth <= v_ripple_surface.w) {
			position = v_ripple_eye + ray * along;
		}
	}
	vec2 uv = position.xz;
	if (abs(position.y - rain_ripple_y) <= 0.12 && all(greaterThanEqual(uv, rain_ripple_bounds.xy)) && all(lessThanEqual(uv, rain_ripple_bounds.zw))) {
		vec2 slope = vec2(0.0);
		for (int i = 0; i < rain_ripple_count; i++) {
			slope += ink_ripple_slope(uv, rain_ripple_rings[i]);
		}
		slope *= rain_ripple_shape.x * (1.0 - smoothstep(0.35, 0.85, rain_ripple_footprint / rain_ripple_shape.y));
		n = normalize(n + vec3(slope.x, 0.0, slope.y));
	}
	return ink_reflection(int(v_ripple_layer), n, normalize(v_ripple_eye - position));
}
