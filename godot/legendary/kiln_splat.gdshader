shader_type spatial;
render_mode unshaded, cull_disabled;
#define INK_KILN_PERFORMANCE
#include "res://ink_splat.gdshaderinc"

void fragment() {
	ALPHA = ink_coverage();
	if (ALPHA < 0.5) discard;
	ALBEDO = ink_albedo(COLOR.rgb, SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
