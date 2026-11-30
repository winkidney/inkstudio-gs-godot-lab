shader_type spatial;
// Ink sprite surfaces: nearest-filtered, alpha-scissored pixel cards in the Ink colour space.
render_mode unshaded, cull_disabled;
#include "res://ink_color.gdshaderinc"
uniform sampler2D tex : source_color, filter_nearest;
uniform bool ink_clip_y = false;
uniform float ink_min_y;
varying float v_y;

void vertex() { v_y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y; }

void fragment() {
	if (ink_clip_y && v_y <= ink_min_y) discard;
	vec4 c = texture(tex, UV);
	ALBEDO = ink_srgb_space ? ink_linear_to_srgb(c.rgb) : c.rgb;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
