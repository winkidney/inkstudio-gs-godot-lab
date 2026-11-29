shader_type spatial;
// Soft Ink rows (density < 1: glow lines, haze): blended without depth writes, like Ink.
// GDGS composites after this pass, so soft rows in front of splats can be overdrawn; alpha hash
// avoids that but turns thin glow lines into speckle on the coarse art grid.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
#include "res://ink_splat.gdshaderinc"

void fragment() {
	ALBEDO = ink_albedo(COLOR.rgb);
	ALPHA = ink_coverage();
}
