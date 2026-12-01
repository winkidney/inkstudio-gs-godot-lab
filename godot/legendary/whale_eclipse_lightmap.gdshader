shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;
#include "res://legendary/whale_eclipse_orbit.gdshaderinc"
#include "res://legendary/whale_eclipse_swim.gdshaderinc"
uniform float whale_shadow_range = 30.0;
varying float v_dist;

void vertex() {
	int tag = int(COLOR.r * 255.0 + 0.5);
	if (tag > 0) {
		mat3 axes;
		VERTEX = whale_orbit(swim_local(VERTEX, tag, axes));
	}
	v_dist = -(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z;
}

void fragment() {
	float k = floor(clamp(v_dist / whale_shadow_range, 0.0, 1.0) * 65535.0 + 0.5);
	float lead = floor(k / 256.0);
	ALBEDO = vec3(lead, k - lead * 256.0, 0.0) / 255.0;
}
