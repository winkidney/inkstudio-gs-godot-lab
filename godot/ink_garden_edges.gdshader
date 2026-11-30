shader_type spatial;
// Keep the fractional lobe that falls outside the hard depth mask.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, fog_disabled;
#include "res://ink_splat.gdshaderinc"

void fragment() {
	float alpha = ink_coverage();
	if (alpha <= 0.004 || alpha >= 0.5) discard;
	ALBEDO = ink_albedo(COLOR.rgb, SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
	ALPHA = alpha;
}
