shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
#include "res://ink_color.gdshaderinc"

uniform sampler2D source_canvas : filter_nearest, repeat_disable;

void vertex() {
	// Rotate around the real world Y axis, preserving both the foot contact
	// and the same height as the baked W01 lamp. Pitch does not lift the pole.
	vec3 right = normalize(vec3(INV_VIEW_MATRIX[0].x, 0.0, INV_VIEW_MATRIX[0].z));
	vec3 up = vec3(0.0, 1.0, 0.0);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(right, 0.0), vec4(up, 0.0),
		vec4(cross(right, up), 0.0), MODEL_MATRIX[3]);
}

void fragment() {
	ivec2 size = textureSize(source_canvas, 0);
	vec2 texel = UV * vec2(size);
	vec4 c = texelFetch(source_canvas, clamp(ivec2(floor(texel)), ivec2(0), size - 1), 0);
	vec2 footprint = min(fwidth(texel), vec2(8.0));
	if (max(footprint.x, footprint.y) > 1.0) {
		// Select a real bright source texel instead of averaging the spark into the stone.
		ivec2 lo = max(ivec2(floor(texel - .5 * footprint)), ivec2(0));
		ivec2 hi = min(ivec2(ceil(texel + .5 * footprint)) - 1, size - 1);
		const vec3 luma = vec3(.30, .55, .15);
		float peak = dot(c.rgb, luma);
		for (int y = lo.y; y <= hi.y; ++y) {
			for (int x = lo.x; x <= hi.x; ++x) {
				vec4 tap = texelFetch(source_canvas, ivec2(x, y), 0);
				float brightness = dot(tap.rgb, luma);
				if (brightness > peak || (peak == 0.0 && tap.a > c.a)) {
					c = tap;
					peak = brightness;
				}
			}
		}
	}
	if (c.a <= 0.0) discard;
	ALBEDO = ink_out(c.rgb);
	ALPHA = c.a;
	PREMUL_ALPHA_FACTOR = 1.0;
}
