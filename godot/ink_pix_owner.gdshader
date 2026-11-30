shader_type spatial;
// Write the 24-bit owner index of opaque coverage to the auxiliary art grid.
render_mode unshaded, cull_disabled;
#include "res://ink_splat.gdshaderinc"

void fragment() {
	int id = int(v_pix_id + 0.5);
	vec3 channels = vec3(float(id & 255), float((id >> 8) & 255), float((id >> 16) & 255)) / 255.0;
	ALBEDO = ink_srgb_to_linear(channels);
	ALPHA = ink_coverage();
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
