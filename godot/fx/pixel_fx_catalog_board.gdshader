shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
#include "res://ink_color.gdshaderinc"

uniform sampler2D source_canvas : filter_nearest, repeat_disable;
uniform sampler2D coverage_canvas : filter_nearest, repeat_disable;

void vertex() {
	MODELVIEW_MATRIX = mat4(vec4(1.0, 0.0, 0.0, 0.0), vec4(0.0, 1.0, 0.0, 0.0),
		vec4(0.0, 0.0, 1.0, 0.0), MODELVIEW_MATRIX[3]);
}

vec4 catalog_sample(ivec2 cell) {
	return vec4(texelFetch(source_canvas, cell, 0).rgb, texelFetch(coverage_canvas, cell, 0).a);
}

void fragment() {
	ivec2 size = textureSize(source_canvas, 0);
	vec2 texel = UV * vec2(size);
	vec2 footprint = min(fwidth(texel), vec2(14.0));
	vec4 chosen = catalog_sample(clamp(ivec2(floor(texel)), ivec2(0), size - 1));
	if (max(footprint.x, footprint.y) > 1.0) {
		// Fit color and coverage from the same source pixel. Do not wash away tiny sparks
		// when they are smaller than one art cell in the courtyard projection.
		ivec2 lo = max(ivec2(floor(texel - 0.5 * footprint)), ivec2(0));
		ivec2 hi = min(ivec2(ceil(texel + 0.5 * footprint)) - 1, size - 1);
		vec3 luma = vec3(0.30, 0.55, 0.15);
		float strongest = dot(chosen.rgb, luma);
		for (int y = lo.y; y <= hi.y; ++y) {
			for (int x = lo.x; x <= hi.x; ++x) {
				vec4 tap = catalog_sample(ivec2(x, y));
				float signal = dot(tap.rgb, luma);
				if (signal > strongest || (strongest == 0.0 && tap.a > chosen.a)) {
					chosen = tap;
					strongest = signal;
				}
			}
		}
	}
	if (chosen.a <= 0.0 && max(max(chosen.r, chosen.g), chosen.b) <= 0.0) {
		discard;
	}
	// The color pass keeps the author's original additive draws, in order. Their
	// blend writes alpha as a side effect, so use the coverage-only pass for
	// transmittance. Premultiplied blend preserves a glow even at zero coverage.
	ALBEDO = ink_out(chosen.rgb);
	ALPHA = chosen.a;
	PREMUL_ALPHA_FACTOR = 1.0;
}
