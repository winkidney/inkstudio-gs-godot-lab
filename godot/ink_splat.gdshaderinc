// Ink-native splat for MultiMesh instances (static rows in the "native" renderer, animated rows always).
// Instance basis = world covariance (symmetric), origin = centre, COLOR = (sRGB, density / 4).
// The vertex stage projects the covariance with the perspective Jacobian (EWA, +0.15 px² low-pass like
// Ink's filterVariance) and stretches the quad to ±3σ along the screen-space eigenvectors.
#include "res://ink_media.gdshaderinc"
#include "res://ink_splat_motion.gdshaderinc"
#include "res://legendary/legendary_motion.gdshaderinc"
#include "res://fx/linked_fx_light.gdshaderinc"
#ifdef INK_KILN_PERFORMANCE
#include "res://legendary/kiln_motion.gdshaderinc"
#endif
#ifdef INK_SPIDER_HARP
#include "res://legendary/spider_harp_deform.gdshaderinc"
#endif
#ifdef INK_SHRINE_SEASONS
#include "res://shrine/season_color.gdshaderinc"
#endif
#ifdef INK_MOON_HALL
#include "res://moon/hall_color.gdshaderinc"
#endif
#ifdef INK_SHRINE_SNOW
uniform float shrine_snow_fill = 0.0;
#endif

// Live media per splat (view-correct fog/mist); off when the colours were baked by the exporter.
uniform bool live_media = false;
// Ink skinning (kinds 12/13, src/splat-frames.js): position = mix(Ba·p, Bb·p, w), covariance = Ra Σ Raᵀ.
// INSTANCE_CUSTOM = (bone a, bone b, weight, kind); bone_rows holds 3 rows (R | t) per bone.
uniform bool skinning = false;
// Surface reflection layers (Ink src/surface-look.js reflection()): sky/horizon/ground by the reflected
// ray's height, weighted by Fresnel f0 + (1-f0)(1-n·v)^power and the layer strength.
uniform int refl_n = 0;
uniform vec3 refl_sky[4];
uniform vec3 refl_horizon[4];
uniform vec3 refl_ground[4];
uniform vec4 refl_params[4]; // f0, power, strength, scene-sky flag
varying vec4 v_refl; // environment tint and mix, or rain-pool tangent and sun visibility
#include "res://ink_rain_ripple.gdshaderinc"
uniform vec4 water_wave = vec4(0.0, 0.49, 0.9, 48.0);
uniform float water_footprint = 0.05;
uniform vec3 water_sun;
uniform vec4 water_spark;
uniform vec4 water_spark_shape;
uniform vec3 water_spark_color;
uniform bool ink_clip_y = false;
uniform float ink_min_y;
uniform bool ink_reveal_on = false;
uniform float ink_reveal_u = 1.0;
varying flat int v_water_layer;
varying flat vec3 v_water_normal;
varying flat vec3 v_water_center;
// Ink legacy depth fog (live): mix toward legacy_color by smoothstep(start, 1, dn)·max (x=start, y=max, z=near, w=span).
uniform bool legacy_fog = false;
uniform vec3 legacy_color;
uniform vec4 legacy_params;
varying float v_legacy;
uniform vec4 bone_rows[192];
// For the two opaque wonder scenes custom.x is the stable solar row, not a motion slot.
uniform bool wonder_sun_on = false;
uniform sampler2D wonder_sun_colors : filter_nearest, repeat_disable;

vec3 ink_bone(int b, vec3 p) {
	return vec3(dot(bone_rows[b * 3].xyz, p) + bone_rows[b * 3].w,
		dot(bone_rows[b * 3 + 1].xyz, p) + bone_rows[b * 3 + 1].w,
		dot(bone_rows[b * 3 + 2].xyz, p) + bone_rows[b * 3 + 2].w);
}
varying vec2 v_q;
varying float v_density;
varying vec4 v_fog;
varying flat float v_glass;
varying flat float v_pix_id;
varying flat float v_continuous;

void vertex() {
	vec3 p = MODEL_MATRIX[3].xyz;
	if (wonder_sun_on) {
		int row = max(0, int(INSTANCE_CUSTOM.x + 0.5) - 1);
		COLOR.rgb = texelFetch(wonder_sun_colors, ivec2(row % 512, row / 512), 0).rgb;
	}
	mat3 cov = mat3(MODEL_MATRIX[0].xyz, MODEL_MATRIX[1].xyz, MODEL_MATRIX[2].xyz);
	if (legendary_kind > 0) {
		int tag = int(INSTANCE_CUSTOM.y + 0.5);
#ifdef INK_KILN_PERFORMANCE
		int kiln_row = int(INSTANCE_CUSTOM.x + 0.5) - 1;
		vec3 respire = legendary_position(p, tag) - p;
		if (kiln_rig_active) kiln_deform(kiln_row, p, cov);
		p += respire * kiln_rest_breath;
#elif defined(INK_SPIDER_HARP)
		if (spider_frame < 0.0) p = legendary_position(p, tag);
#else
		p = legendary_position(p, tag);
#endif
		COLOR.rgb = legendary_colour(COLOR.rgb, tag, INSTANCE_CUSTOM.z);
#ifdef INK_KILN_PERFORMANCE
		COLOR.rgb = kiln_fire_colour(kiln_row, COLOR.rgb);
#endif
	}
#ifdef INK_SPIDER_HARP
	ink_spider_harp(int(INSTANCE_CUSTOM.x + 0.5) - 1, spider_frame, p, cov, COLOR.rgb);
#endif
	float coverage_flags = floor(INSTANCE_CUSTOM.w / 1000.0);
	v_glass = mod(coverage_flags, 2.0);
	v_continuous = mod(floor(coverage_flags / 2.0), 2.0);
	v_pix_id = INSTANCE_CUSTOM.z;
	int rain_coat = PROJECTION_MATRIX[3][3] < 0.5 ? int(coverage_flags / 8.0) - 1 : -1;
	float flags = mod(INSTANCE_CUSTOM.w, 1000.0);
	int refl = int(flags / 100.0 + 0.001) - 1; // +100·(layer+1) marks reflective rows
	float kslot = mod(flags, 100.0);
	float kind = mod(kslot, 50.0); // +50 marks glowing rows (Ink kind & 32)
	bool glows = kslot >= 49.5;
	float opacity = 1.0;
#ifdef INK_SHRINE_SEASONS
	shrine_season(int(INSTANCE_CUSTOM.x + 0.5) - 1, COLOR.rgb, opacity);
#endif
#ifdef INK_SHRINE_SNOW
	// The authored per-dab reveal threshold follows the exposed roof/tread masks.
	if (shrine_snow_fill < 0.9999) {
		opacity = smoothstep(INSTANCE_CUSTOM.x - 0.04, INSTANCE_CUSTOM.x + 0.06, shrine_snow_fill);
	}
#endif
	COLOR.rgb = ink_linked_fx_light(COLOR.rgb, INSTANCE_ID);
	if (render_motion_rows > 0 && refl < 0 && rain_coat < 0 && kind != 12.0 && kind != 13.0) {
		int i = int(INSTANCE_CUSTOM.x + 0.5) - 1;
		if (i >= 0 && i < render_motion_rows) {
			vec4 m = texelFetch(render_motion_table, ivec2(i % 256, i / 256), 0);
			p = ink_move_splat(p, int(kind), m, opacity);
		}
	}
	v_refl = vec4(0.0);
	v_rain_layer = -2 - rain_coat;
	v_ripple_ray_point = vec3(0.0);
	if (rain_coat >= 0) {
		v_ripple_surface = vec4(p, 3.0 * sqrt(cov[0].x + cov[1].y + cov[2].z));
		v_ripple_n = normalize(INSTANCE_CUSTOM.xyz);
		v_ripple_eye = CAMERA_POSITION_WORLD;
	}
	v_water_layer = -1;
	v_water_normal = vec3(0.0, 1.0, 0.0);
	v_water_center = p;
	if (refl >= 0 && refl < refl_n) {
		bool has_rain_optics = rain_pool_has_optics && refl == rain_ripple_slot;
		vec3 n = has_rain_optics ? ink_unpack_rain_normal(INSTANCE_CUSTOM.xy) : normalize(INSTANCE_CUSTOM.xyz);
		if (refl_params[refl].w > 0.5) {
			v_water_layer = refl;
			v_water_normal = n;
		} else {
			vec3 vv = PROJECTION_MATRIX[3][3] > 0.5 ? INV_VIEW_MATRIX[2].xyz : normalize(CAMERA_POSITION_WORLD - p);
			v_refl = ink_reflection(refl, n, vv);
			if (refl == rain_ripple_slot && PROJECTION_MATRIX[3][3] < 0.5) {
				v_rain_layer = refl;
				// This branch recomputes reflection in the fragment, freeing its varying.
				if (has_rain_optics) {
					int optical_id = int(INSTANCE_CUSTOM.z + 0.5);
					v_refl = texelFetch(rain_pool_optics, ivec2(optical_id % 256, optical_id / 256), 0);
				}
				v_ripple_surface = vec4(p, 3.0 * sqrt(cov[0].x + cov[1].y + cov[2].z));
				v_ripple_n = n;
				v_ripple_eye = CAMERA_POSITION_WORLD;
			}
		}
	}
	if (skinning && kind > 11.5 && kind < 13.5) {
		int ba = int(INSTANCE_CUSTOM.x + 0.5);
		int bb = int(INSTANCE_CUSTOM.y + 0.5);
		float w = INSTANCE_CUSTOM.z;
		p = mix(ink_bone(ba, p), ink_bone(bb, p), w);
		if (kind > 12.5) {
			float unused = 1.0;
			p = ink_move_splat(p, 11, vec4(1.0, 1.9, 0.022, 0.0), unused);
		}
		mat3 r = transpose(mat3(bone_rows[ba * 3].xyz, bone_rows[ba * 3 + 1].xyz, bone_rows[ba * 3 + 2].xyz));
		cov = r * cov * transpose(r);
	}
	vec4 pc = VIEW_MATRIX * vec4(p, 1.0);
	v_q = vec2(0.0);
	v_density = COLOR.a * 4.0 * opacity;
	v_fog = vec4(0.0, 0.0, 0.0, 1.0);
	v_legacy = 0.0;
	if (legacy_fog && !glows) {
		float dn = clamp((-(VIEW_MATRIX * vec4(p, 1.0)).z - legacy_params.z) / legacy_params.w, 0.0, 1.0);
		v_legacy = smoothstep(legacy_params.x, 1.0, dn) * legacy_params.y;
	}
	if (live_media && v_water_layer < 0) {
		vec3 eye = CAMERA_POSITION_WORLD;
		float dist = length(p - eye);
		v_fog = ink_media(eye, (p - eye) / max(dist, 1e-4), dist, 48.0);
	}
	vec4 centre = PROJECTION_MATRIX * pc;
	// Cull like 3DGS: centre behind the camera or outside 1.3x the frustum. Without this, huge
	// near-camera rows (lighthouse-mist's water) cover the screen.
	if ((ink_reveal_on && INSTANCE_CUSTOM.x > ink_reveal_u) || (ink_clip_y && p.y <= ink_min_y)
#if defined(INK_SHRINE_SEASONS) || defined(INK_SHRINE_SNOW)
			|| opacity < 0.02
#endif
			|| -pc.z < 0.05 || any(greaterThan(abs(centre.xy), vec2(1.3 * centre.w)))) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	} else {
		mat3 w = mat3(VIEW_MATRIX);
		mat3 sc = w * cov * transpose(w);
		float d = -pc.z;
		vec2 f = vec2(PROJECTION_MATRIX[0][0], PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE * 0.5;
		// Orthographic cameras (Ink dioramas like water-garden) have no depth terms in the Jacobian.
		bool ortho = PROJECTION_MATRIX[3][3] > 0.5;
		vec3 j0 = ortho ? vec3(f.x, 0.0, 0.0) : vec3(f.x / d, 0.0, f.x * pc.x / (d * d));
		vec3 j1 = ortho ? vec3(0.0, f.y, 0.0) : vec3(0.0, f.y / d, f.y * pc.y / (d * d));
		float variance = v_continuous > 0.5 ? 0.25 : 0.15;
		float a = dot(j0, sc * j0) + variance;
		float b = dot(j0, sc * j1);
		float c = dot(j1, sc * j1) + variance;
		float mid = 0.5 * (a + c);
		float rad = sqrt(max(0.25 * (a - c) * (a - c) + b * b, 0.0));
		float l1 = min(mid + rad, 4.0e6); // σ ≤ 2000 px, like GDGS' footprint clamp
		float l2 = clamp(mid - rad, 1e-6, 4.0e6);
		vec2 e1 = abs(b) < 1e-9 ? (a >= c ? vec2(1.0, 0.0) : vec2(0.0, 1.0)) : normalize(vec2(b, l1 - a));
		vec2 e2 = vec2(-e1.y, e1.x);
		vec2 q = VERTEX.xy * 6.0;
		vec2 off = e1 * q.x * sqrt(l1) + e2 * q.y * sqrt(l2);
		if (v_rain_layer != -1) {
			v_ripple_ray_point = p + (INV_VIEW_MATRIX[0].xyz * (off.x / f.x) + INV_VIEW_MATRIX[1].xyz * (off.y / f.y)) * d;
			v_ripple_depth = d;
		}
		vec4 clip = centre;
		clip.xy += off / (VIEWPORT_SIZE * 0.5) * clip.w;
		POSITION = clip;
		v_q = q;
#ifdef INK_MOON_HALL
		COLOR.rgb = ink_moon_hall_albedo(p, COLOR.rgb, INSTANCE_ID);
#endif
	}
}

float ink_coverage() {
	float radius = dot(v_q, v_q);
	if (radius > 9.0) return 0.0;
	float g = v_density * exp(-0.5 * radius);
	if (v_continuous > 0.5) return smoothstep(0.16, 0.30, g);
	return v_density >= 1.0 ? 0.99 * smoothstep(0.38, 0.62, g) : min(0.99, g);
}

float ink_water_hash(ivec3 cell, uint salt) {
	uint n = uint(cell.x) * 374761393u ^ uint(cell.y) * 668265263u ^ uint(cell.z) * 1442695041u ^ salt * 1013904223u;
	n = (n ^ (n >> 13u)) * 1274126177u;
	return float(n ^ (n >> 16u)) / 4294967296.0;
}

vec3 ink_water_color(vec3 c, vec2 uv, mat4 inv_proj, mat4 inv_view, out vec4 media) {
	// cli/scene-optics.js surfacePoint: intersect the art pixel ray with the dab's tangent plane.
	bool ortho = inv_proj[3][3] > 0.99 && abs(inv_proj[2][3]) < 0.00001;
	vec4 screen = inv_proj * vec4(uv * 2.0 - 1.0, 1.0, 1.0);
	vec3 offset = (inv_view * vec4(screen.xyz / screen.w, 0.0)).xyz;
	vec3 eye = inv_view[3].xyz + (ortho ? offset : vec3(0.0));
	vec3 ray = ortho ? -inv_view[2].xyz : normalize(offset);
	vec3 back = inv_view[2].xyz;
	// Ink composites the water contribution at the dab's axial depth on this
	// pixel's ray, not a ray through the dab center. Do the same for the light beam.
	float dist = dot(eye - v_water_center, back) / max(1e-6, -dot(ray, back));
	media = live_media ? ink_media(eye, ray, dist, 64.0) : vec4(0.0, 0.0, 0.0, 1.0);
	vec3 n = v_water_normal;
	vec3 p = v_water_center;
	float facing = dot(n, ray);
	if (abs(facing) >= 1e-7) {
		float reach = dot(n, p - eye) / facing;
		if (reach >= 0.0 && abs(dot(ray * reach - (p - eye), inv_view[2].xyz)) <= water_wave.w) p = eye + ray * reach;
	}
	vec3 t = vec3(1.0, 0.0, 0.0) - n * n.x;
	t = dot(t,t) > 1e-8 ? normalize(t) : normalize(cross(vec3(0.0, 1.0, 0.0), n));
	vec3 b = cross(n, t);
	vec2 q = p.xz / water_wave.y;
	float phase = field_time * water_wave.z;
	float bump = water_wave.x * (1.0 - smoothstep(water_wave.y * 0.35, water_wave.y * 0.85, water_footprint));
	n = normalize(n + bump * (t * sin(TAU * (q.x + q.y * 0.23) + phase) + b * sin(TAU * (q.y - q.x * 0.33) - phase * 0.7)));
	vec3 v = ortho ? -ray : normalize(eye - p);
	vec3 sky_ray = reflect(-v, n);
	float f0 = refl_params[v_water_layer].x;
	float nv = clamp(dot(n, v), 0.0, 1.0);
	float fres = f0 + (1.0 - f0) * pow(1.0 - nv, refl_params[v_water_layer].y);
	vec3 tint = sky_ray.y > 0.0 ? refl_sky[v_water_layer] : refl_ground[v_water_layer];
	float amount = sky_ray.y > 0.0 ? sqrt(sky_ray.y) : clamp(-3.0 * sky_ray.y, 0.0, 1.0);
	c = mix(c, mix(refl_horizon[v_water_layer], tint, amount), fres * refl_params[v_water_layer].z);
	// The authored ripple glints use a world-anchored lattice, not a sampled image.
	vec3 half_vector = normalize(v + water_sun);
	float nh = dot(n, half_vector);
	if (water_spark.y > 0.0 && nh > 0.0 && dot(n, water_sun) > 0.0) {
		vec3 pos = p / water_spark.x;
		ivec3 cell = ivec3(floor(pos));
		if (ink_water_hash(cell, 17u) < water_spark.z) {
			float radius = water_spark_shape.z;
			float reach = min(0.44, max(radius, water_footprint / water_spark.x * 0.45));
			vec3 spark_offset = mix(vec3(0.45), vec3(0.55), vec3(ink_water_hash(cell, 3u), ink_water_hash(cell, 4u), ink_water_hash(cell, 5u)));
			float shape = 1.0 - smoothstep(0.5 * reach, reach, length(fract(pos) - spark_offset));
			if (shape > 0.0) {
				t = normalize(t - n * dot(n, t));
				b = cross(n, t);
				vec2 h = vec2(dot(t, half_vector), dot(b, half_vector)) / nh;
				h -= (vec2(ink_water_hash(cell, 25u), ink_water_hash(cell, 41u)) * 2.0 - 1.0) * water_spark.w;
				h /= water_spark_shape.xy;
				float filter_weight = min(1.0, (radius * water_spark.x) / max(1e-6, water_footprint * 0.5));
				c = mix(c, water_spark_color, pow(shape * exp(-dot(h,h)), water_spark_shape.w) * filter_weight * filter_weight * water_spark.y);
			}
		}
	}
	return c;
}

// Ink colours are sRGB (fog is blended there, like the exporter); spatial ALBEDO is linear.
vec3 ink_albedo(vec3 c, vec2 uv, mat4 inv_proj, mat4 inv_view) {
	vec4 media = v_fog;
	if (v_rain_layer >= 0 && (rain_ripple_count > 0 || rain_pool_has_optics)) c = ink_rain_water(c);
	else c = mix(c, v_refl.rgb, v_refl.a);
	if (v_rain_layer < -1 && (rain_splash_count > 0 || rain_runoff_count > 0)) c = ink_rain_coating(c, -2 - v_rain_layer);
	if (v_water_layer >= 0) c = ink_water_color(c, uv, inv_proj, inv_view, media);
	c = mix(c, legacy_color, v_legacy);
	return ink_out(c * media.a + media.rgb);
}
