shader_type spatial;
// Soft Ink rows (density < 1: glow lines, haze): blended without depth writes, like Ink.
// In GDGS mode these draw after the GDGS composite, which writes no splat depth, so they can show
// through splats in front of them; alpha hash would fix that but turns thin glow lines into speckle.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
#include "res://ink_splat.gdshaderinc"

void fragment() {
	ALBEDO = ink_albedo(COLOR.rgb, SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
	ALPHA = ink_coverage();
}
