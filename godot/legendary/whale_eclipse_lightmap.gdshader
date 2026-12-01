shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;
#include "res://legendary/legendary_motion.gdshaderinc"
#include "res://legendary/whale_eclipse_orbit.gdshaderinc"
uniform float whale_shadow_range = 30.0;
varying float v_dist;

void vertex() {
	int tag = int(COLOR.r * 255.0 + 0.5);
	if (tag > 0) VERTEX = whale_orbit(legendary_position(VERTEX, tag));
	v_dist = -(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z;
}

void fragment() {
	float k = floor(clamp(v_dist / whale_shadow_range, 0.0, 1.0) * 65535.0 + 0.5);
	float lead = floor(k / 256.0);
	ALBEDO = vec3(lead, k - lead * 256.0, 0.0) / 255.0;
}
