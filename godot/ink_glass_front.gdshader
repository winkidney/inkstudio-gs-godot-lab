shader_type spatial;
// Opaque coverage blocks the glass thickness buffer behind it.
render_mode unshaded, cull_disabled;
#include "res://ink_splat.gdshaderinc"

void fragment() {
	ALBEDO = vec3(0.0);
	ALPHA = ink_coverage();
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
