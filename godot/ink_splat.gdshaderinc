// Ink-native splat for MultiMesh instances (static rows in the "native" renderer, animated rows always).
// Instance basis = world covariance (symmetric), origin = centre, COLOR = (sRGB, density / 4).
// The vertex stage projects the covariance with the perspective Jacobian (EWA, +0.3 px² low-pass like
// 3DGS) and stretches the quad to ±3σ along the screen-space eigenvectors.
#include "res://ink_media.gdshaderinc"

// Live media per splat (view-correct fog/mist); off when the colours were baked by the exporter.
uniform bool live_media = false;
varying vec2 v_q;
varying float v_density;
varying vec4 v_fog;

void vertex() {
	vec3 p = MODEL_MATRIX[3].xyz;
	vec4 pc = VIEW_MATRIX * vec4(p, 1.0);
	v_q = vec2(0.0);
	v_density = COLOR.a * 4.0;
	v_fog = vec4(0.0, 0.0, 0.0, 1.0);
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
		mat3 cov = mat3(MODEL_MATRIX[0].xyz, MODEL_MATRIX[1].xyz, MODEL_MATRIX[2].xyz);
		mat3 w = mat3(VIEW_MATRIX);
		mat3 sc = w * cov * transpose(w);
		float d = -pc.z;
		vec2 f = vec2(PROJECTION_MATRIX[0][0], PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE * 0.5;
		vec3 j0 = vec3(f.x / d, 0.0, f.x * pc.x / (d * d));
		vec3 j1 = vec3(0.0, f.y / d, f.y * pc.y / (d * d));
		float a = dot(j0, sc * j0) + 0.3;
		float b = dot(j0, sc * j1);
		float c = dot(j1, sc * j1) + 0.3;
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
	float g = v_density * exp(-0.5 * dot(v_q, v_q));
	return v_density >= 1.0 ? 0.99 * smoothstep(0.38, 0.62, g) : min(0.99, g);
}

// Ink colours are sRGB (fog is blended there, like the exporter); spatial ALBEDO is linear.
vec3 ink_albedo(vec3 c) {
	return ink_srgb_to_linear(c * v_fog.a + v_fog.rgb);
}
