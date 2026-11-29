shader_type sky;
// Background for the splat scenes. Either Ink's own render of the empty world (backdrop, screen-locked)
// or Ink's sky gradient / flat bg seen through the live media (ink_media.gdshaderinc), all in sRGB
// values like the exporter, converted to linear at the end.
#include "res://ink_media.gdshaderinc"

uniform vec3 bg = vec3(0.0);
uniform bool has_backdrop = false;
uniform sampler2D backdrop : source_color, filter_nearest;
uniform bool has_gradient = false;
uniform vec3 zenith = vec3(0.0);
uniform vec3 horizon = vec3(0.0);
uniform vec3 ground = vec3(0.0);

void sky() {
	if (has_backdrop && !AT_CUBEMAP_PASS) {
		vec3 b = texture(backdrop, SCREEN_UV).rgb; // decoded to linear by source_color
		COLOR = ink_srgb_space ? ink_linear_to_srgb(b) : b;
	} else {
		vec3 dir = normalize(EYEDIR);
		vec3 col = bg;
		if (has_gradient) {
			// Ink src/sky-environment.js atmosphere(): sqrt(height) above the horizon, clamp(-3·height) below.
			col = dir.y > 0.0 ? mix(horizon, zenith, sqrt(dir.y)) : mix(horizon, ground, clamp(-dir.y * 3.0, 0.0, 1.0));
		}
		vec4 m = ink_media(POSITION, dir, 200.0, 96.0);
		COLOR = ink_out(col * m.a + m.rgb);
	}
}
