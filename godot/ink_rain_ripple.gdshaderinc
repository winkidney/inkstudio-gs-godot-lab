// Ink Studio src/ripple-field.js ring kernel and cli/scene-optics.js plane hit,
// (c) 2026 siliconjungle, MIT.
uniform int rain_ripple_slot = -1;
uniform int rain_ripple_count = 0;
uniform vec4 rain_ripple_rings[64]; // x, z, travelled radius, fading strength
uniform vec4 rain_ripple_shape;
uniform vec4 rain_ripple_bounds;
uniform float rain_ripple_y;
uniform float rain_ripple_footprint;
uniform int rain_splash_count = 0;
uniform int rain_runoff_count = 0;
uniform vec4 rain_splash_contacts[64]; // x, z, age and raw strength
uniform vec4 rain_runoff_contacts[64];
uniform vec4 rain_paving_bounds;
uniform vec4 rain_paving_shape; // world y, radius, lifetime and strength
uniform vec2 rain_runoff_shape; // lifetime and strength
uniform int rain_drain_count = 0;
uniform vec4 rain_drain_start[8]; // world xyz and width
uniform vec4 rain_drain_delta[8]; // world xyz and length squared
uniform vec2 rain_drain_time[8]; // delay and travel
uniform vec4 rain_coat_runoff[8]; // sRGB colour and strength by authored material
uniform vec4 rain_coat_splash[8];
uniform bool rain_pool_has_optics = false;
uniform sampler2D rain_pool_optics : filter_nearest, repeat_disable;
uniform vec3 rain_pool_spec_color;
uniform vec3 rain_pool_light;
uniform vec4 rain_pool_spec_shape; // tangent and bitangent widths, rotation, strength
varying flat int v_rain_layer; // reflection slot >= 0, inactive -1, material coat -2 - index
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

vec3 ink_rain_hit() {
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
	return position;
}

// Ink Studio cli/rain-impacts.js applies these coats at the splat's
// projected surface hit, not at its centre or a screen-space overlay.
float ink_paving_mask(vec3 p) {
	if (abs(p.y - rain_paving_shape.x) > 0.12 ||
		any(lessThan(p.xz, rain_paving_bounds.xy)) || any(greaterThan(p.xz, rain_paving_bounds.zw))) return 0.0;
	float value = 0.0;
	for (int i = 0; i < rain_splash_count; i++) {
		vec4 hit = rain_splash_contacts[i];
		float phase = clamp(hit.z / rain_paving_shape.z, 0.0, 1.0);
		float radius = rain_paving_shape.y * (0.28 + 0.72 * phase);
		float q = length(p.xz - hit.xy) / radius;
		float ring = clamp(1.0 - abs(q - phase * 0.65) * 3.0, 0.0, 1.0);
		value = max(value, ring * (1.0 - phase) * hit.w * rain_paving_shape.w);
	}
	return clamp(value, 0.0, 1.0);
}

float ink_runoff_mask(vec3 p) {
	float value = 0.0;
	for (int i = 0; i < rain_drain_count; i++) {
		vec4 d = rain_drain_delta[i];
		vec3 offset = p - rain_drain_start[i].xyz;
		float u = clamp(dot(offset, d.xyz) / d.w, 0.0, 1.0);
		float taper = clamp(1.0 - length(offset - u * d.xyz) / rain_drain_start[i].w, 0.0, 1.0);
		if (taper <= 0.0) continue;
		float lag = rain_drain_time[i].x + rain_drain_time[i].y * u;
		float wet = 0.0;
		for (int j = 0; j < rain_runoff_count; j++) {
			float age = rain_runoff_contacts[j].z - lag;
			if (age >= 0.0 && age < rain_runoff_shape.x) {
				float fade = 1.0 - age / rain_runoff_shape.x;
				wet += rain_runoff_contacts[j].w * fade * fade;
			}
		}
		value = max(value, taper * taper * clamp(wet * rain_runoff_shape.y, 0.0, 1.0));
	}
	return value;
}

vec3 ink_rain_coating(vec3 color, int coat) {
	vec3 p = ink_rain_hit();
	vec4 runoff = rain_coat_runoff[coat];
	vec4 splash = rain_coat_splash[coat];
	if (rain_runoff_count > 0 && runoff.a > 0.0) color = mix(color, runoff.rgb, ink_runoff_mask(p) * runoff.a);
	if (rain_splash_count > 0 && splash.a > 0.0) color = mix(color, splash.rgb, ink_paving_mask(p) * splash.a);
	return color;
}

vec3 ink_unpack_rain_normal(vec2 uv) {
	vec3 un = vec3(uv, 1.0 - abs(uv.x) - abs(uv.y));
	float folded = max(-un.z, 0.0);
	un.xy += vec2(uv.x >= 0.0 ? -folded : folded, uv.y >= 0.0 ? -folded : folded);
	return normalize(un);
}

vec3 ink_rain_tangent(vec3 axis, vec3 n) {
	vec3 t = axis - n * dot(axis, n);
	if (dot(t, t) <= 1e-14) {
		t = cross(abs(n.x) < 0.8 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0), n);
	}
	return normalize(t);
}

vec3 ink_rain_water(vec3 color) {
	vec3 position = ink_rain_hit();
	vec3 n = v_ripple_n;
	vec2 uv = position.xz;
	if (abs(position.y - rain_ripple_y) <= 0.12 && all(greaterThanEqual(uv, rain_ripple_bounds.xy)) && all(lessThanEqual(uv, rain_ripple_bounds.zw))) {
		vec2 slope = vec2(0.0);
		for (int i = 0; i < rain_ripple_count; i++) {
			slope += ink_ripple_slope(uv, rain_ripple_rings[i]);
		}
		slope *= rain_ripple_shape.x * (1.0 - smoothstep(0.35, 0.85, rain_ripple_footprint / rain_ripple_shape.y));
		n = normalize(n + vec3(slope.x, 0.0, slope.y));
	}
	vec3 view = normalize(v_ripple_eye - position);
	vec4 reflected = ink_reflection(v_rain_layer, n, view);
	color = mix(color, reflected.rgb, reflected.a);
	// Ink surface-look's anisotropic specular bell follows the very same
	// normal perturbed by rain; the captured tangent belongs to the splat.
	if (rain_pool_has_optics && rain_pool_spec_shape.w > 0.0 && v_refl.w > 0.0 && dot(n, rain_pool_light) > 0.0) {
		vec3 h = normalize(view + rain_pool_light);
		float nh = dot(n, h);
		if (nh > 0.0) {
			vec3 axis = v_refl.xyz;
			if (dot(axis, axis) == 0.0) axis = vec3(1.0, 0.0, 0.0);
			vec3 t = ink_rain_tangent(ink_rain_tangent(axis, v_ripple_n), n);
			vec3 b = cross(n, t);
			vec2 ht = vec2(dot(h, t), dot(h, b));
			float c = cos(rain_pool_spec_shape.z), s = sin(rain_pool_spec_shape.z);
			ht = vec2(ht.x * c + ht.y * s, ht.y * c - ht.x * s) / nh / rain_pool_spec_shape.xy;
			float gain = exp(-dot(ht, ht)) * v_refl.w * rain_pool_spec_shape.w;
			color = mix(color, rain_pool_spec_color, clamp(gain, 0.0, 1.0));
		}
	}
	return color;
}
