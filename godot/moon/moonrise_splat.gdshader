shader_type spatial;
render_mode unshaded, cull_disabled;
#include "res://ink_splat.gdshaderinc"

uniform int moonrise_source = 1;
uniform bool moonrise_mirror = false;
uniform float moonrise_lamp_mix = 1.0;
uniform float moonrise_moon_flash = 0.0;

void fragment() {
	ALPHA = ink_coverage();
	if (ALPHA < 0.5) discard;
	vec3 rgb = ink_albedo(COLOR.rgb, SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
	if (moonrise_source == 1) {
		rgb = mix(rgb, vec3(1.0, 0.965, 0.87), moonrise_moon_flash);
		if (moonrise_mirror) rgb.g = 0.0;
	} else {
		rgb = mix(vec3(0.235, 0.208, 0.258), rgb, moonrise_lamp_mix);
		if (moonrise_mirror && moonrise_lamp_mix > 0.35 && rgb.r > 0.54)
			rgb = vec3(rgb.r, 0.0, 0.0);
	}
	ALBEDO = rgb;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
