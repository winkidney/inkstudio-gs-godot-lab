shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
#include "res://ink_color.gdshaderinc"

uniform sampler2D source_canvas : filter_nearest, repeat_disable;
uniform bool billboard = true;
uniform vec4 source_window = vec4(0.0);
uniform vec4 taper = vec4(0.0);

void vertex() {
	if (billboard) {
		MODELVIEW_MATRIX = mat4(vec4(1.0, 0.0, 0.0, 0.0), vec4(0.0, 1.0, 0.0, 0.0),
			vec4(0.0, 0.0, 1.0, 0.0), MODELVIEW_MATRIX[3]);
	}
}

void fragment() {
	ivec2 size = textureSize(source_canvas, 0);
	vec2 texel = source_window.z > 0.0
		? source_window.xy + UV * source_window.zw : UV * vec2(size);
	// Remove the air column's flat source-canvas cap without feathering it.
	if (texel.y < taper.z) {
		float f = clamp((texel.y - taper.y) / (taper.z - taper.y), 0.0, 1.0);
		if (abs(texel.x - taper.x) >= floor(taper.w * f)) discard;
	}
	vec2 footprint = min(fwidth(texel), vec2(14.0));
	vec4 chosen = texelFetch(source_canvas, clamp(ivec2(floor(texel)), ivec2(0), size - 1), 0);
	if (max(footprint.x, footprint.y) > 1.0) {
		// Like the catalog plate, take a single visible source cell to preserve
		// thin strokes. An average would smear the engraving and lose sparks.
		ivec2 lo = max(ivec2(floor(texel - 0.5 * footprint)), ivec2(0));
		ivec2 hi = min(ivec2(ceil(texel + 0.5 * footprint)) - 1, size - 1);
		vec3 luma = vec3(0.30, 0.55, 0.15);
		float strongest = dot(chosen.rgb, luma);
		for (int y = lo.y; y <= hi.y; ++y) {
			for (int x = lo.x; x <= hi.x; ++x) {
				vec4 tap = texelFetch(source_canvas, ivec2(x, y), 0);
				float signal = dot(tap.rgb, luma);
				if (signal > strongest || (strongest == 0.0 && tap.a > chosen.a)) {
					chosen = tap;
					strongest = signal;
				}
			}
		}
	}
	if (chosen.a <= 0.0) discard;
	ALBEDO = ink_out(chosen.rgb);
	ALPHA = chosen.a;
	PREMUL_ALPHA_FACTOR = 1.0;
}
