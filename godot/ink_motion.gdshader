shader_type spatial;
// Replays Ink Studio's per-splat motion kinds (cli/render.js) on the GPU:
//   2 falling (rain), 3 rising (smoke, embers), 15 flutter (snow, leaves).
// Per instance: origin = rest position, basis scale = (sigma_xz, sigma_y, kind),
// INSTANCE_CUSTOM = (phase, speed, range, extra), COLOR = (rgb, density / 4).
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
#include "res://ink_color.gdshaderinc"
#include "res://ink_occlusion.gdshaderinc"

uniform float scene_time = 0.0; // export --t + seconds since the scene was shown
// Weather (Ink skyEnvironment + weatherBinding): rain/snow visibility and a uniform wind drift.
uniform bool weather_on = false;
uniform bool precipitation_ewa = false;
uniform float rain_gain = 1.0;
uniform float snow_gain = 1.0;
uniform vec2 wind = vec2(0.0);
uniform bool wind_cum_on = false;
uniform vec2 wind_cum[240]; // W(t) at 10 Hz from t = -12 s
uniform int flight_samples = 0;
uniform float flight_dt = 0.0;
uniform vec4 flight_wind[257]; // cumulative past displacement (xy) and velocity (zw)
vec2 wind_w(float t) {
	float x = clamp((t + 12.0) * 10.0, 0.0, 238.999);
	int i = int(x);
	return mix(wind_cum[i], wind_cum[i + 1], x - float(i));
}
vec2 flight_drift(float age) {
	float x = clamp(age / flight_dt, 0.0, float(flight_samples));
	int i = min(int(x), flight_samples - 1);
	float f = x - float(i);
	vec4 a = flight_wind[i], b = flight_wind[i + 1];
	return a.xy + (a.zw + (b.zw - a.zw) * f * 0.5) * (f * flight_dt);
}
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
uniform int flight_segments = 8;
varying float v_fade;
varying vec3 v_light;
varying float v_precip;
varying vec2 v_particle_q;

vec3 fall_point(vec3 origin, float fall, float age, float u, float phase, float range, float sway, bool snow) {
	float f = u * fall;
	vec2 offset = flight_drift(age) - flight_drift(age * (1.0 - u));
	if (snow) {
		offset.x += (sin(f * 11.0 + phase * 40.0) - sin(phase * 40.0)) * sway;
		offset.y += (cos(f * 7.0 + phase * 23.0) - cos(phase * 23.0)) * sway * 0.6;
	}
	return origin + vec3(offset.x, -f * range, offset.y);
}

void vertex() {
	vec3 p = MODEL_MATRIX[3].xyz;
	vec3 origin = p;
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	float kind_raw = length(MODEL_MATRIX[2].xyz);
	bool precip = kind_raw > 19.5; // precipitation rows (cli/precipitation.js pose)
	float kind = precip ? kind_raw - 20.0 : kind_raw;
	float ph = INSTANCE_CUSTOM.x, sp = INSTANCE_CUSTOM.y, rg = INSTANCE_CUSTOM.z, ex = INSTANCE_CUSTOM.w;
	float t = scene_time;
	// Ink leaves rows with range 0 in place (no fall, no fade).
	float pr = rg > 0.0 ? fract(t * sp / rg + ph) : 0.0;
	float fade = 1.0;
	float sc = 1.0;
	bool live_flight = precip && flight_samples > 0;
	if (!live_flight && weather_on && (kind < 2.5 || kind > 3.5)) {
		// Seconds since this drop/flake left the top, drifted by the current wind.
		float age = pr * rg / max(sp, 1e-4);
		p.xz += flight_samples > 0 ? flight_drift(age) : (wind_cum_on ? wind_w(t) - wind_w(t - age) : wind * age);
	}
	if (kind < 2.5) {
		p.y -= pr * rg;
		fade = (1.0 - pr * pr) * (weather_on ? rain_gain : 1.0);
		sc = 1.0 + pr * ex;
	} else if (kind < 3.5) {
		p.y += pr * rg;
		p.x += sin(pr * 7.0 + ph * 50.0) * 0.25 * pr;
		fade = (1.0 - pr) * smoothstep(0.0, 0.1, pr);
		sc = 0.6 + pr * ex;
	} else {
		p.y -= pr * rg;
		// Precipitation sway starts from zero (pose(): sin(flown·11+φ·40) − sin(φ·40)); leaves do not.
		p.x += (sin(pr * 11.0 + ph * 40.0) - (precip ? sin(ph * 40.0) : 0.0)) * ex;
		p.z += (cos(pr * 7.0 + ph * 23.0) - (precip ? cos(ph * 23.0) : 0.0)) * ex * 0.6;
		fade = smoothstep(0.0, 0.05, pr) * (1.0 - smoothstep(0.92, 1.0, pr)) * (weather_on ? snow_gain : 1.0);
	}
	if (live_flight) {
		float age = pr * rg / max(sp, 1e-4);
		bool snow = kind > 14.5;
		p = fall_point(origin, pr, age, 1.0, ph, rg, ex, snow);
		sc = 1.0;
		if (ink_has_sdf && fade > 0.0) {
			vec3 from = origin;
			for (int i = 1; i <= flight_segments; i++) {
				vec3 to = fall_point(origin, pr, age, float(i) / float(flight_segments), ph, rg, ex, snow);
				if (ink_sdf_between(from, to)) {
					fade = 0.0;
					break;
				}
				from = to;
			}
		}
	}
	if (has_occluder && !ink_has_sdf) {
		vec2 uv = (p.xz - occ_lo) / (occ_hi - occ_lo);
		if (all(greaterThanEqual(uv, vec2(0.0))) && all(lessThanEqual(uv, vec2(1.0))) && p.y < textureLod(occluder, uv, 0.0).r) {
			fade = 0.0;
		}
	}
	vec3 right = normalize(INV_VIEW_MATRIX[0].xyz);
	// Rain streaks stay vertical in the world; flakes and embers face the camera.
	vec3 up = kind < 2.5 ? vec3(0.0, 1.0, 0.0) : normalize(INV_VIEW_MATRIX[1].xyz);
	v_particle_q = VERTEX.xy * 6.0;
	if (precipitation_ewa && precip) {
		// Ink projects the world covariance with its perspective Jacobian and a 0.15 px² low pass.
		// Rain tilts with the same local flow that moves the drop. Snow has axial rest covariance.
		vec3 axis = kind < 2.5 ? normalize(vec3(wind.x, -sp, wind.y)) : vec3(0.0, 1.0, 0.0);
		float cross_variance = sx * sx * sc * sc;
		mat3 cov = mat3(cross_variance) + ((sy * sy - sx * sx) * sc * sc) * outerProduct(axis, axis);
		mat3 w = mat3(VIEW_MATRIX);
		mat3 cc = w * cov * transpose(w);
		vec4 pc = VIEW_MATRIX * vec4(p, 1.0);
		vec4 clip = PROJECTION_MATRIX * pc;
		float d = -pc.z;
		if (d < 0.05 || any(greaterThan(abs(clip.xy), vec2(1.3 * clip.w)))) {
			POSITION = vec4(2.0, 2.0, 2.0, 1.0);
		} else {
			vec2 f = vec2(PROJECTION_MATRIX[0][0], PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE * 0.5;
			bool ortho = PROJECTION_MATRIX[3][3] > 0.5;
			vec3 j0 = ortho ? vec3(f.x, 0.0, 0.0) : vec3(f.x / d, 0.0, f.x * pc.x / (d * d));
			vec3 j1 = ortho ? vec3(0.0, f.y, 0.0) : vec3(0.0, f.y / d, f.y * pc.y / (d * d));
			float a = dot(j0, cc * j0) + 0.15;
			float b = dot(j0, cc * j1);
			float c = dot(j1, cc * j1) + 0.15;
			float mid = (a + c) * 0.5;
			float rad = sqrt(0.25 * (a - c) * (a - c) + b * b);
			float l1 = mid + rad;
			vec2 e1 = abs(b) < 1e-9 ? (a >= c ? vec2(1.0, 0.0) : vec2(0.0, 1.0)) : normalize(vec2(b, l1 - a));
			vec2 e2 = vec2(-e1.y, e1.x);
			vec2 off = e1 * v_particle_q.x * sqrt(l1) + e2 * v_particle_q.y * sqrt(max(1e-6, mid - rad));
			clip.xy += off / (VIEWPORT_SIZE * 0.5) * clip.w;
			POSITION = clip;
		}
	} else {
		vec3 wp = p + (right * VERTEX.x * sx + up * VERTEX.y * sy) * sc * 6.0;
		POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(wp, 1.0);
	}
	v_fade = fade;
	v_precip = live_flight ? 1.0 : 0.0;
	v_light = vec3(0.0);
	for (int i = 0; i < 8; i++) {
		if (i >= lamp_n) break;
		float r = length(p - lamp_p[i].xyz);
		if (r < lamp_p[i].w && (!ink_has_sdf || !ink_sdf_between(p, lamp_p[i].xyz))) {
			float k = 1.0 - r / lamp_p[i].w;
			v_light += lamp_c[i].rgb * lamp_c[i].w * k * k;
		}
	}
	v_light *= lamp_strength;
}

void fragment() {
	vec2 q = (UV - 0.5) * 6.0;
	if (precipitation_ewa && v_precip > 0.5) {
		q = v_particle_q;
		if (dot(q, q) > 9.0) discard;
	}
	// Like Ink, fades and weather gains scale density before the solid/soft decision, so thinning
	// rain turns translucent instead of vanishing.
	float density = COLOR.a * 4.0 * v_fade;
	if (v_precip > 0.5) density = min(0.99, density);
	float g = density * exp(-0.5 * dot(q, q));
	float a = density >= 1.0 ? 0.99 * smoothstep(0.38, 0.62, g) : min(0.99, g);
	ALBEDO = ink_out(clamp(COLOR.rgb + v_light, 0.0, 1.0));
	// Blended like Ink's soft drops. GDGS composites before the transparent pass without writing splat
	// depth, so in GDGS mode a drop behind a splat object can show through it; thin rain makes that
	// hard to see, while alpha hash (opaque pass) turned translucent rain into sparse dots.
	ALPHA = a;
}
