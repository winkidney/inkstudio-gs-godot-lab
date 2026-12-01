shader_type spatial;
#include "res://ink_color.gdshaderinc"
// A folded mesh in the scene's opaque depth pass. The art-grid pass does the
// final quantization and dither, like the adjoining shrine surfaces.
render_mode unshaded, cull_disabled, shadows_disabled;

void fragment() {
	ALBEDO = ink_out(COLOR.rgb);
}
