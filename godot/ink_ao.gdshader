shader_type spatial;
// Ink's screen-space ambient occlusion (cli/render.js final pass, world.ao): on normalised depth dn,
// 8 taps (±2,0) (0,±2) (±1,±1); dd = (dc − d_tap)/range, 0.08 < dd < 3 adds min(1, dd); colour ×= 1 − k·min(1, occ/4).
// Multiplied onto everything drawn so far; native renderer only (needs splat depth).
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, blend_mul, fog_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform float ao_k = 0.5;
uniform float ao_range = 0.05;
uniform float near_d = 0.0;
uniform float span_d = 1.0;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float dn_at(vec2 uv, mat4 inv_proj) {
	float d = texture(depth_tex, uv).r;
	if (d <= 0.0) return 1.0;
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return clamp((-v.z / v.w - near_d) / span_d, 0.0, 1.0);
}

void fragment() {
	vec2 px = 1.0 / VIEWPORT_SIZE;
	float dc = dn_at(SCREEN_UV, INV_PROJECTION_MATRIX);
	vec2 taps[8] = vec2[8](vec2(2, 0), vec2(-2, 0), vec2(0, 2), vec2(0, -2), vec2(1, 1), vec2(-1, 1), vec2(1, -1), vec2(-1, -1));
	float occ = 0.0;
	for (int i = 0; i < 8; i++) {
		float dd = (dc - dn_at(SCREEN_UV + taps[i] * px, INV_PROJECTION_MATRIX)) / ao_range;
		if (dd > 0.08 && dd < 3.0) occ += min(1.0, dd);
	}
	ALBEDO = vec3(1.0 - ao_k * min(1.0, occ / 4.0));
}
