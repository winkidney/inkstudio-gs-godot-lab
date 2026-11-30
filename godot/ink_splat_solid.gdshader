shader_type spatial;
// Solid Ink rows (density ≥ 1): hard edge, depth-tested, no sorting needed.
render_mode unshaded, cull_disabled;
#include "res://ink_splat.gdshaderinc"

void fragment() {
	ALPHA = ink_coverage();
	if (ALPHA < 0.5) discard;
	ALBEDO = ink_albedo(COLOR.rgb, SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
