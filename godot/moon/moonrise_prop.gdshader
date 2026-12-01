shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
#include "res://ink_color.gdshaderinc"

uniform vec3 pigment = vec3(1.0);
uniform vec3 rim = vec3(1.0);
uniform int pigment_mode = 0; // 0 material, 1 vertex rim mask, 2 instance RGB
uniform bool luminous = false;
varying vec3 normal_world;

void vertex() {
	normal_world = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec3 body = pigment;
	if (pigment_mode == 1) body = mix(pigment, rim, 1.0 - COLOR.r);
	if (pigment_mode == 2) body = COLOR.rgb;
	float fill = luminous ? 1.0 : 0.64 + 0.36 * max(dot(normalize(normal_world), normalize(vec3(-0.40, 0.8, 0.60))), 0.0);
	ALBEDO = ink_out(body * fill);
}
