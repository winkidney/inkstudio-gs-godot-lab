shader_type spatial;
// Replays Ink Studio's per-splat motion kinds (cli/render.js) on the GPU:
//   2 falling (rain), 3 rising (smoke, embers), 15 flutter (snow, leaves).
// Per instance: origin = rest position, basis scale = (sigma_xz, sigma_y, kind),
// INSTANCE_CUSTOM = (phase, speed, range, extra), COLOR = (rgb, density / 4).
render_mode unshaded, cull_disabled;

uniform float time_offset = 0.0;
// Lamps lighting the precipitation (Ink cli/precipitation.js): added to the sRGB colour.
uniform int lamp_n = 0;
uniform vec4 lamp_p[8]; // xyz, radius
uniform vec4 lamp_c[8]; // rgb, intensity
uniform float lamp_strength = 0.0;
// Top-surface height map over the precipitation footprint: hide particles once they fall below it.
uniform bool has_occluder = false;
uniform sampler2D occluder : filter_nearest, repeat_disable;
uniform vec2 occ_lo;
uniform vec2 occ_hi;
varying float v_fade;
varying vec3 v_light;

void vertex() {
	vec3 p = MODEL_MATRIX[3].xyz;
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	float kind = length(MODEL_MATRIX[2].xyz);
	float ph = INSTANCE_CUSTOM.x, sp = INSTANCE_CUSTOM.y, rg = max(INSTANCE_CUSTOM.z, 1e-4), ex = INSTANCE_CUSTOM.w;
	float t = TIME + time_offset;
	float pr = fract(t * sp / rg + ph);
	float fade = 1.0;
	float sc = 1.0;
	if (kind < 2.5) {
		p.y -= pr * rg;
		fade = 1.0 - pr * pr;
		sc = 1.0 + pr * ex;
	} else if (kind < 3.5) {
		p.y += pr * rg;
		p.x += sin(pr * 7.0 + ph * 50.0) * 0.25 * pr;
		fade = (1.0 - pr) * smoothstep(0.0, 0.1, pr);
		sc = 0.6 + pr * ex;
	} else {
		p.y -= pr * rg;
		p.x += sin(pr * 11.0 + ph * 40.0) * ex;
		p.z += cos(pr * 7.0 + ph * 23.0) * ex * 0.6;
		fade = smoothstep(0.0, 0.05, pr) * (1.0 - smoothstep(0.92, 1.0, pr));
	}
	if (has_occluder) {
		vec2 uv = (p.xz - occ_lo) / (occ_hi - occ_lo);
		if (all(greaterThanEqual(uv, vec2(0.0))) && all(lessThanEqual(uv, vec2(1.0))) && p.y < textureLod(occluder, uv, 0.0).r) {
			fade = 0.0;
		}
	}
	vec3 right = normalize(INV_VIEW_MATRIX[0].xyz);
	// Rain streaks stay vertical in the world; flakes and embers face the camera.
	vec3 up = kind < 2.5 ? vec3(0.0, 1.0, 0.0) : normalize(INV_VIEW_MATRIX[1].xyz);
	vec3 wp = p + (right * VERTEX.x * sx + up * VERTEX.y * sy) * sc * 6.0; // quad spans ±3σ
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(wp, 1.0);
	v_fade = fade;
	v_light = vec3(0.0);
	for (int i = 0; i < 8; i++) {
		if (i >= lamp_n) break;
		float r = length(p - lamp_p[i].xyz);
		if (r < lamp_p[i].w) {
			float k = 1.0 - r / lamp_p[i].w;
			v_light += lamp_c[i].rgb * lamp_c[i].w * k * k;
		}
	}
	v_light *= lamp_strength;
}

void fragment() {
	vec2 q = (UV - 0.5) * 6.0;
	float density = COLOR.a * 4.0;
	float g = density * exp(-0.5 * dot(q, q)) * v_fade;
	float a = density >= 1.0 ? 0.99 * smoothstep(0.38, 0.62, g) : min(0.99, g);
	// Ink colours are sRGB; spatial ALBEDO is linear.
	vec3 c = clamp(COLOR.rgb + v_light, 0.0, 1.0);
	ALBEDO = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
	ALPHA = a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
