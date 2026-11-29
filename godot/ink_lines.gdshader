shader_type spatial;
// Ink's depth-based line passes, drawn as a full-screen quad after the splats (native renderer only:
// it writes depth for solid splats; GDGS does not).
//  outline: legacy world.outline — far side of a depth break, max(2dc-dl-dr, 2dc-du-dd) > edge (normalised depth)
//  silhouette: look.ink — near side of a depth gap larger than gap (scene units), unless the pixel is lit (luma > lit_at)
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, blend_mix, fog_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform bool outline_on = false;
uniform vec3 outline_color;
uniform float outline_edge = 1.0;
uniform bool silhouette_on = false;
uniform vec3 silhouette_color;
uniform float silhouette_gap = 0.18;
uniform float lit_at = 1.0;
uniform float near_d = 0.0;
uniform float span_d = 1.0;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float view_depth(vec2 uv, mat4 inv_proj) {
	float d = texture(depth_tex, uv).r;
	if (d <= 0.0) return 1e6; // nothing drawn (reverse-Z far plane)
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return -v.z / v.w;
}

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

void fragment() {
	vec2 px = 1.0 / VIEWPORT_SIZE;
	vec2 uv = SCREEN_UV;
	float zc = view_depth(uv, INV_PROJECTION_MATRIX);
	float zl = view_depth(uv - vec2(px.x, 0.0), INV_PROJECTION_MATRIX);
	float zr = view_depth(uv + vec2(px.x, 0.0), INV_PROJECTION_MATRIX);
	float zu = view_depth(uv - vec2(0.0, px.y), INV_PROJECTION_MATRIX);
	float zd = view_depth(uv + vec2(0.0, px.y), INV_PROJECTION_MATRIX);
	ALPHA = 0.0;
	ALBEDO = vec3(0.0);
	if (silhouette_on && zc < 1e5) {
		float far_gap = max(max(zl, zr), max(zu, zd)) - zc;
		vec3 here = texture(screen_tex, uv).rgb;
		float luma = dot(here, vec3(0.30, 0.55, 0.15));
		if (far_gap > silhouette_gap && luma < lit_at) {
			ALBEDO = to_linear(silhouette_color);
			ALPHA = 1.0;
		}
	}
	if (outline_on) {
		float dc = clamp((zc - near_d) / span_d, 0.0, 1.0);
		float dl = clamp((zl - near_d) / span_d, 0.0, 1.0);
		float dr = clamp((zr - near_d) / span_d, 0.0, 1.0);
		float du = clamp((zu - near_d) / span_d, 0.0, 1.0);
		float dd = clamp((zd - near_d) / span_d, 0.0, 1.0);
		if (max(2.0 * dc - dl - dr, 2.0 * dc - du - dd) > outline_edge) {
			ALBEDO = to_linear(outline_color);
			ALPHA = 1.0;
		}
	}
}
