shader_type spatial;
// The visible non-depth-writing glass contributes half its alpha to Ink's gls buffer.
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;
#include "res://ink_splat.gdshaderinc"

void fragment() {
	if (v_glass < 0.5) discard;
	ALBEDO = vec3(0.5);
	ALPHA = ink_coverage();
}
