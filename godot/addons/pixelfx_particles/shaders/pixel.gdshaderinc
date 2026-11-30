// Shared by every colour-layer shader: on/off alpha through a 4x4 Bayer matrix on the screen's pixel grid, and a
// snap to the effect's palette (PfxEffect sets `palette` and `palette_size` from its colour ramps).
uniform sampler2D palette : filter_nearest, repeat_disable;
uniform int palette_size = 0;
uniform float alpha_scale = 1.0;
// true: keep real translucency (smoke, dust, mist: the original blends those) in 32 steps instead of dithering it;
// a pixel between two steps takes one or the other through the Bayer matrix, so gradients don't band and a faint
// puff fades out instead of turning into a flat disc
uniform bool translucent = false;

const float PFX_BAYER[16] = float[](0., 8., 2., 10., 12., 4., 14., 6., 3., 11., 1., 9., 15., 7., 13., 5.);

// Godot 4.7.2 can confuse locals in includes with same-name effect uniforms.
float pfx_threshold(vec2 pfx_fragment_coord) {
	ivec2 pfx_bayer_cell = ivec2(pfx_fragment_coord) % 4;
	return (PFX_BAYER[pfx_bayer_cell.y * 4 + pfx_bayer_cell.x] + 0.5) / 16.0;
}

vec3 pfx_snap(vec3 pfx_source_rgb) {
	if (palette_size <= 0) {
		return pfx_source_rgb;
	}
	float pfx_best_error = 1e9;
	vec3 pfx_selected_rgb = pfx_source_rgb;
	for (int pfx_palette_index = 0; pfx_palette_index < palette_size; pfx_palette_index++) {
		vec3 pfx_palette_rgb = texelFetch(palette, ivec2(pfx_palette_index, 0), 0).rgb;
		vec3 pfx_color_delta = pfx_palette_rgb - pfx_source_rgb;
		float pfx_color_error = dot(pfx_color_delta, pfx_color_delta);
		if (pfx_color_error < pfx_best_error) {
			pfx_best_error = pfx_color_error;
			pfx_selected_rgb = pfx_palette_rgb;
		}
	}
	return pfx_selected_rgb;
}

// true when the pixel should be dropped; otherwise c becomes opaque and snapped
bool pfx_pixel(inout vec4 pfx_source_rgba, vec2 pfx_fragment_coord) {
	float pfx_sample_alpha = pfx_source_rgba.a * alpha_scale;
	if (translucent) {
		pfx_sample_alpha = floor(pfx_sample_alpha * 32.0 + pfx_threshold(pfx_fragment_coord)) / 32.0;
		if (pfx_sample_alpha <= 0.0) {
			return true;
		}
		pfx_source_rgba = vec4(pfx_snap(pfx_source_rgba.rgb), pfx_sample_alpha);
		return false;
	}
	if (pfx_sample_alpha < pfx_threshold(pfx_fragment_coord)) {
		return true;
	}
	pfx_source_rgba = vec4(pfx_snap(pfx_source_rgba.rgb), 1.0);
	return false;
}
