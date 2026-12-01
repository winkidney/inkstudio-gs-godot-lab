shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
#include "res://ink_color.gdshaderinc"

uniform sampler2D source_canvas : filter_nearest, repeat_disable;
uniform sampler2D coverage_canvas : filter_nearest, repeat_disable;
uniform vec3 source_right = vec3(1.0, 0.0, 0.0);
uniform vec3 source_up = vec3(0.0, 1.0, 0.0);
uniform float water_y = 0.65;
varying float height_above_pool;

void vertex() {
	// The actual board is a camera-facing proxy. Use its MAIN-camera facing
	// plane as a world plane, so the mirror does not billboard it upright again.
	vec3 world = MODEL_MATRIX[3].xyz + VERTEX.x * source_right + VERTEX.y * source_up;
	height_above_pool = world.y - water_y;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

vec4 catalog_sample(ivec2 cell) {
	return vec4(texelFetch(source_canvas, cell, 0).rgb, texelFetch(coverage_canvas, cell, 0).a);
}

void fragment() {
	if (height_above_pool <= 0.001) discard;
	ivec2 size = textureSize(source_canvas, 0);
	vec2 texel = UV * vec2(size);
	vec2 footprint = min(fwidth(texel), vec2(14.0));
	vec4 chosen = catalog_sample(clamp(ivec2(floor(texel)), ivec2(0), size - 1));
	if (max(footprint.x, footprint.y) > 1.0) {
		// Match Catalog's sharp strongest-spark footprint, including coverage
		// from that SAME texel, instead of averaging an emissive halo.
		ivec2 low = max(ivec2(floor(texel - 0.5 * footprint)), ivec2(0));
		ivec2 high = min(ivec2(ceil(texel + 0.5 * footprint)) - 1, size - 1);
		vec3 luma = vec3(0.30, 0.55, 0.15);
		float strongest = dot(chosen.rgb, luma);
		for (int y = low.y; y <= high.y; ++y) {
			for (int x = low.x; x <= high.x; ++x) {
				vec4 tap = catalog_sample(ivec2(x, y));
				float signal = dot(tap.rgb, luma);
				if (signal > strongest || (strongest == 0.0 && tap.a > chosen.a)) {
					chosen = tap;
					strongest = signal;
				}
			}
		}
	}
	if (chosen.a <= 0.0 && max(max(chosen.r, chosen.g), chosen.b) <= 0.0) discard;
	ALBEDO = ink_out(chosen.rgb);
	ALPHA = chosen.a;
	PREMUL_ALPHA_FACTOR = 1.0;
}
