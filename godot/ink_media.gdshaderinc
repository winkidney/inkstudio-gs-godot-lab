#include "res://ink_color.gdshaderinc"
#include "res://ink_occlusion.gdshaderinc"
// Ink Studio participating media, shared by the sky and the Ink-native splat shaders.
// Mirrors tools/export-ply.cjs fogAt(): values are sRGB (Ink's colour space for this blend),
// result = colour · T + in-scatter. Uniform slabs: T = exp(-density·L); one density field is
// ray-marched through a 3D grid with Ink's volumeLighting (ambient + point/spot lights).
uniform int media_n = 0;
uniform vec4 media_a[4]; // density, near, far, unused
uniform vec3 media_color[4];
uniform vec3 media_lo[4];
uniform vec3 media_hi[4];
uniform bool has_field = false;
uniform sampler3D field_tex : filter_linear, repeat_disable;
uniform bool field_lighthouse = false;
uniform float field_time = 0.0;
uniform vec3 field_lo;
uniform vec3 field_hi;
uniform float field_density = 0.0;
uniform float field_step = 0.3;
uniform vec2 field_range = vec2(0.0, 1e6); // near, far
uniform vec3 field_color;
uniform bool field_lit = false;
uniform float field_ambient = 0.25;
uniform float field_aniso = 0.0;
uniform int light_n = 0;
uniform vec4 light_pos[4];   // xyz, radius
uniform vec4 light_col[4];   // sRGB rgb, intensity
uniform vec4 spot_dir[4];    // xyz, 1 if spot
uniform vec2 spot_cos[4];    // inner, outer
uniform vec4 light_shadow = vec4(1.0);

vec3 medium_light(vec3 q, vec3 ray) {
	if (!field_lit) return vec3(1.0);
	vec3 o = vec3(field_ambient);
	for (int i = 0; i < 4; i++) {
		if (i >= light_n) break;
		vec3 dl = light_pos[i].xyz - q;
		float r = length(dl);
		if (r >= light_pos[i].w || r <= 1e-6) continue;
		vec3 to = dl / r;
		float w = 1.0;
		if (spot_dir[i].w > 0.5) {
			float c = -dot(to, spot_dir[i].xyz);
			if (c < spot_cos[i].y) continue;
			float u = c < spot_cos[i].x ? (c - spot_cos[i].y) / (spot_cos[i].x - spot_cos[i].y) : 1.0;
			w = u * u * (3.0 - 2.0 * u);
		}
		if (ink_has_sdf && light_shadow[i] > 0.5 && ink_sdf_blocked(q, to, r)) continue;
		float g = field_aniso;
		float ph = g == 0.0 ? 1.0 : (1.0 - g * g) / pow(1.0 + g * g - 2.0 * g * dot(ray, to), 1.5);
		float rr = 1.0 - r / light_pos[i].w;
		o += light_col[i].rgb * light_col[i].w * w * rr * rr * ph;
	}
	return o;
}

float ink_field_density(vec3 q) {
	if (!field_lighthouse) {
		return texture(field_tex, (q - field_lo) / (field_hi - field_lo)).r;
	}
	// lighthouse-mist's bounded density field, evaluated in the same world/time for sky and splats.
	float height = 0.23 + 0.68 * exp(-max(0.0, q.y) * 1.35);
	float fade = clamp((7.8 - q.y) * 0.49, 0.0, 1.0) * clamp((8.0 - q.z) * 0.32, 0.0, 1.0) *
		clamp((q.z + 23.0) * 0.28, 0.0, 1.0);
	float drift = 0.86 + 0.14 * sin(0.77 * q.x + 0.98 * q.z + field_time * 0.38) * sin(1.8 * q.y - 0.53 * q.z);
	return height * fade * drift;
}

// Clip [a, b] along from + dir·t to the box [lo, hi]; returns the clipped interval.
vec2 ink_box(vec3 from, vec3 dir, vec3 lo, vec3 hi, float a, float b) {
	for (int k = 0; k < 3; k++) {
		if (abs(dir[k]) < 1e-6) {
			if (from[k] < lo[k] || from[k] > hi[k]) b = a;
			continue;
		}
		float t0 = (lo[k] - from[k]) / dir[k];
		float t1 = (hi[k] - from[k]) / dir[k];
		a = max(a, min(t0, t1));
		b = min(b, max(t0, t1));
	}
	return vec2(a, b);
}

// rgb: in-scattered sRGB to add, a: transmittance to multiply the surface colour by.
vec4 ink_media(vec3 from, vec3 dir, float stop, float max_steps) {
	vec3 col = vec3(0.0);
	float trans = 1.0;
	for (int i = 0; i < 4; i++) {
		if (i >= media_n) break;
		vec2 ab = ink_box(from, dir, media_lo[i], media_hi[i], max(0.0, media_a[i].y), min(stop, media_a[i].z));
		if (ab.y > ab.x) {
			float t = exp(-media_a[i].x * (ab.y - ab.x));
			col = col * t + media_color[i] * (1.0 - t);
			trans *= t;
		}
	}
	if (has_field) {
		vec2 ab = ink_box(from, dir, field_lo, field_hi, max(0.0, field_range.x), min(stop, field_range.y));
		if (ab.y > ab.x) {
			float step_len = max(field_step, (ab.y - ab.x) / max_steps);
			float tr = 1.0;
			vec3 acc = vec3(0.0);
			for (float t = ab.x; t < ab.y && tr >= 0.001; t += step_len) {
				float length = min(step_len, ab.y - t);
				vec3 q = from + dir * (t + length * 0.5);
				float tau = exp(-field_density * ink_field_density(q) * length);
				acc += tr * (1.0 - tau) * field_color * medium_light(q, dir);
				tr *= tau;
			}
			col = col * tr + acc;
			trans *= tr;
		}
	}
	return vec4(col, trans);
}


