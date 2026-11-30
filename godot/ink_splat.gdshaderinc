// Ink-native splat for MultiMesh instances (static rows in the "native" renderer, animated rows always).
// Instance basis = world covariance (symmetric), origin = centre, COLOR = (sRGB, density / 4).
// The vertex stage projects the covariance with the perspective Jacobian (EWA, +0.15 px² low-pass like
// Ink's filterVariance) and stretches the quad to ±3σ along the screen-space eigenvectors.
#include "res://ink_media.gdshaderinc"
#include "res://ink_splat_motion.gdshaderinc"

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
varying vec4 v_refl;
// Ink legacy depth fog (live): mix toward legacy_color by smoothstep(start, 1, dn)·max (x=start, y=max, z=near, w=span).
uniform bool legacy_fog = false;
uniform vec3 legacy_color;
uniform vec4 legacy_params;
varying float v_legacy;
uniform vec4 bone_rows[192];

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
	mat3 cov = mat3(MODEL_MATRIX[0].xyz, MODEL_MATRIX[1].xyz, MODEL_MATRIX[2].xyz);
	float coverage_flags = floor(INSTANCE_CUSTOM.w / 1000.0);
	v_glass = mod(coverage_flags, 2.0);
	v_continuous = step(1.5, coverage_flags);
	v_pix_id = INSTANCE_CUSTOM.z;
	float flags = mod(INSTANCE_CUSTOM.w, 1000.0);
	int refl = int(flags / 100.0 + 0.001) - 1; // +100·(layer+1) marks reflective rows
	float kslot = mod(flags, 100.0);
	float kind = mod(kslot, 50.0); // +50 marks glowing rows (Ink kind & 32)
	bool glows = kslot >= 49.5;
	float opacity = 1.0;
	if (render_motion_rows > 0 && refl < 0 && kind != 12.0 && kind != 13.0) {
		int i = int(INSTANCE_CUSTOM.x + 0.5) - 1;
		if (i >= 0 && i < render_motion_rows) {
			vec4 m = texelFetch(render_motion_table, ivec2(i % 256, i / 256), 0);
			p = ink_move_splat(p, int(kind), m, opacity);
		}
	}
	v_refl = vec4(0.0);
	if (refl >= 0 && refl < refl_n) {
		vec3 n = normalize(INSTANCE_CUSTOM.xyz);
		vec3 vv = PROJECTION_MATRIX[3][3] > 0.5 ? INV_VIEW_MATRIX[2].xyz : normalize(CAMERA_POSITION_WORLD - p);
		float nv = clamp(dot(n, vv), 0.0, 1.0);
		float up = n.y * 2.0 * nv - vv.y;
		vec3 tint = up < 0.0 ? refl_ground[refl] : refl_sky[refl];
		// w = 1: scene sky (Ink sky-environment atmosphere(): sqrt(h) up, clamp(-3h) down); else smooth(0, .8, |up|).
		float k = refl_params[refl].w > 0.5 ? (up > 0.0 ? sqrt(up) : clamp(-3.0 * up, 0.0, 1.0)) : smoothstep(0.0, 0.8, abs(up));
		vec3 rc = mix(refl_horizon[refl], tint, k);
		float f0 = refl_params[refl].x;
		float fres = f0 + (1.0 - f0) * pow(1.0 - nv, refl_params[refl].y);
		v_refl = vec4(rc, clamp(fres * refl_params[refl].z, 0.0, 1.0));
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
	if (live_media) {
		vec3 eye = CAMERA_POSITION_WORLD;
		float dist = length(p - eye);
		v_fog = ink_media(eye, (p - eye) / max(dist, 1e-4), dist, 48.0);
	}
	vec4 centre = PROJECTION_MATRIX * pc;
	// Cull like 3DGS: centre behind the camera or outside 1.3x the frustum. Without this, huge
	// near-camera rows (lighthouse-mist's water) cover the screen.
	if (-pc.z < 0.05 || any(greaterThan(abs(centre.xy), vec2(1.3 * centre.w)))) {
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
		vec4 clip = centre;
		clip.xy += off / (VIEWPORT_SIZE * 0.5) * clip.w;
		POSITION = clip;
		v_q = q;
	}
}

float ink_coverage() {
	float radius = dot(v_q, v_q);
	if (radius > 9.0) return 0.0;
	float g = v_density * exp(-0.5 * radius);
	if (v_continuous > 0.5) return smoothstep(0.16, 0.30, g);
	return v_density >= 1.0 ? 0.99 * smoothstep(0.38, 0.62, g) : min(0.99, g);
}

// Ink colours are sRGB (fog is blended there, like the exporter); spatial ALBEDO is linear.
vec3 ink_albedo(vec3 c) {
	c = mix(c, v_refl.rgb, v_refl.a);
	c = mix(c, legacy_color, v_legacy);
	return ink_out(c * v_fog.a + v_fog.rgb);
}
