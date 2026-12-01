shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_test_disabled, depth_draw_never, fog_disabled;
#include "res://ink_media.gdshaderinc"

uniform sampler2D solid_depth : hint_depth_texture, filter_nearest;
uniform vec3 facade_right;
uniform vec3 facade_normal;
uniform vec4 centers;
uniform vec4 gain;
uniform float plane;
uniform float density = .50;
uniform vec4 viewport_clip = vec4(-1.0,-1.0,1.0,1.0);

void vertex() {
	// Project the finite facade's bounds once per changed camera. No full
	// viewport march for the spill from four small window lanes.
	vec2 xy = mix(viewport_clip.xy, viewport_clip.zw, VERTEX.xy * 0.5 + 0.5);
	POSITION = vec4(xy, 1.0, 1.0);
}

vec3 court_space(vec3 p) { return vec3(dot(p,facade_right),p.y,dot(p,facade_normal)); }

bool paper_aperture(vec2 p) {
	if (abs(p.x) > .2765 || p.y < 1.312 || p.y > 2.978) return false;
	if (abs(p.x) < .020 || abs(abs(p.x)-.163) < .020) return false;
	return !((p.y > 1.430 && p.y < 1.482) || (p.y > 1.840 && p.y < 1.892) ||
		(p.y > 2.000 && p.y < 2.052) || (p.y > 2.400 && p.y < 2.452) ||
		(p.y > 2.850 && p.y < 2.902));
}

void fragment() {
	// Same per-pixel box intersection, Beer-Lambert transmission and clipped
	// last step used by s05's ink_media. Window shape is 3D CAD aperture.
	vec2 screen = SCREEN_UV * 2.0 - 1.0;
	vec4 near_point = INV_PROJECTION_MATRIX * vec4(screen, 1.0, 1.0);
	vec3 eye = (INV_VIEW_MATRIX * vec4(near_point.xy / near_point.w, 0.0, 1.0)).xyz;
	vec3 ray = -INV_VIEW_MATRIX[2].xyz;
	float depth = texture(solid_depth, SCREEN_UV).r;
	vec4 at = INV_PROJECTION_MATRIX * vec4(screen, depth, 1.0);
	float stop = depth > 0.0 ? -at.z / at.w : 60.0;
	vec3 p = court_space(eye), v = court_space(ray);
	float light = 0.0;
	for (int k = 0; k < 4; k++) {
		if (gain[k] < .009) continue;
		float lane = centers[k];
		vec2 ab = ink_box(p,v,vec3(lane-.62,.69,plane+.04),
			vec3(lane+.62,2.91,plane+1.50),0.0,stop);
		if (ab.y <= ab.x) continue;
		float step_len = max(.088,(ab.y-ab.x)/22.0);
		float trans = 1.0;
		for (float s = ab.x; s < ab.y && trans > .04; s += step_len) {
			float length_in_fog = min(step_len,ab.y-s);
			vec3 q = p+v*(s+.5*length_in_fog);
			float d = q.z-plane;
			float t = d/(d+.72);
			vec2 pixel = mix(q.xy,vec2(lane,2.795),t);
			if (!paper_aperture(pixel-vec2(lane,0.))) continue;
			float tau = exp(-density*(1.-d/1.58)*length_in_fog);
			light += trans*(1.-tau)*gain[k];
			trans *= tau;
		}
	}
	if (light < 0.008) discard;
	ALBEDO = vec3(.96,.58,.28);
	ALPHA = min(.45,light*.62);
}
