// Ink-native splat for MultiMesh instances (animated rows that GDGS cannot update per frame).
// Instance basis = world covariance (symmetric), origin = centre, COLOR = (rgb, density / 4).
// The vertex stage projects the covariance with the perspective Jacobian (EWA, +0.3 px² low-pass like
// 3DGS) and stretches the quad to ±3σ along the screen-space eigenvectors.
varying vec2 v_q;
varying float v_density;

void vertex() {
	vec3 p = MODEL_MATRIX[3].xyz;
	mat3 cov = mat3(MODEL_MATRIX[0].xyz, MODEL_MATRIX[1].xyz, MODEL_MATRIX[2].xyz);
	vec4 pc = VIEW_MATRIX * vec4(p, 1.0);
	mat3 w = mat3(VIEW_MATRIX);
	mat3 sc = w * cov * transpose(w);
	float d = max(-pc.z, 1e-4);
	vec2 f = vec2(PROJECTION_MATRIX[0][0], PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE * 0.5;
	vec3 j0 = vec3(f.x / d, 0.0, f.x * pc.x / (d * d));
	vec3 j1 = vec3(0.0, f.y / d, f.y * pc.y / (d * d));
	float a = dot(j0, sc * j0) + 0.3;
	float b = dot(j0, sc * j1);
	float c = dot(j1, sc * j1) + 0.3;
	float mid = 0.5 * (a + c);
	float rad = sqrt(max(0.25 * (a - c) * (a - c) + b * b, 0.0));
	float l1 = mid + rad;
	float l2 = max(mid - rad, 1e-6);
	vec2 e1 = abs(b) < 1e-9 ? (a >= c ? vec2(1.0, 0.0) : vec2(0.0, 1.0)) : normalize(vec2(b, l1 - a));
	vec2 e2 = vec2(-e1.y, e1.x);
	vec2 q = VERTEX.xy * 6.0;
	vec2 off = e1 * q.x * sqrt(l1) + e2 * q.y * sqrt(l2);
	vec4 clip = PROJECTION_MATRIX * pc;
	clip.xy += off / (VIEWPORT_SIZE * 0.5) * clip.w;
	POSITION = clip;
	v_q = q;
	v_density = COLOR.a * 4.0;
}

float ink_coverage() {
	float g = v_density * exp(-0.5 * dot(v_q, v_q));
	return v_density >= 1.0 ? 0.99 * smoothstep(0.38, 0.62, g) : min(0.99, g);
}
