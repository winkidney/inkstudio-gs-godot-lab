shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
#include "res://ink_color.gdshaderinc"

uniform sampler2D plate : filter_nearest, repeat_disable;

void vertex() {
	// Only orientation is replaced. The translation and resulting eye depth
	// come from the authored world position, so actual Ink splats can cover it.
	MODELVIEW_MATRIX = mat4(vec4(1.0, 0.0, 0.0, 0.0), vec4(0.0, 1.0, 0.0, 0.0),
		vec4(0.0, 0.0, 1.0, 0.0), MODELVIEW_MATRIX[3]);
}

void fragment() {
	vec4 chosen = texture(plate, UV);
	ivec2 size = textureSize(plate, 0);
	vec2 texel = UV * vec2(size);
	vec2 footprint = min(fwidth(texel), vec2(14.0));
	if (max(footprint.x, footprint.y) > 1.0) {
		// Choose a source texel, not a blurred average. This preserves a tiny
		// firefly or ice glint when it occupies less than one final art cell.
		ivec2 lo = max(ivec2(floor(texel - 0.5 * footprint)), ivec2(0));
		ivec2 hi = min(ivec2(ceil(texel + 0.5 * footprint)) - 1, size - 1);
		vec3 luma = vec3(0.30, 0.55, 0.15);
		float strongest = dot(chosen.rgb, luma);
		for (int y = lo.y; y <= hi.y; ++y) {
			for (int x = lo.x; x <= hi.x; ++x) {
				vec4 tap = texelFetch(plate, ivec2(x, y), 0);
				float signal = dot(tap.rgb, luma);
				if (tap.a > 0.0 && (chosen.a == 0.0 || signal > strongest)) {
					chosen = tap;
					strongest = signal;
				}
			}
		}
	}
	if (chosen.a <= 0.0) discard;
	// Transparent 2D viewport color is premultiplied. The Ink board uses normal
	// alpha blending with the native sRGB values, then the shared palette pass.
	ALBEDO = ink_out(chosen.rgb / chosen.a);
	ALPHA = chosen.a;
}
