shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled;
#include "res://legendary/whale_eclipse_visibility.gdshaderinc"
#include "res://ink_wonder_sky_ray.gdshaderinc"
// The isolated script installs the original lighthouse include with exactly
// one direct-light visibility hook. All integration/last-step code is reused.
uniform vec2 whale_density_mix = vec2(0.0); // lower fan, upper cloud gaps
uniform bool whale_wallpaper_light = false;
uniform float whale_backlight_drift = 0.0;
#include "res://ink_media.gdshaderinc"

uniform sampler2D prior_color : hint_screen_texture, filter_nearest, repeat_disable;
uniform sampler2D prior_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec3 whale_phase = vec3(0.0);
uniform sampler2D whale_solar_backdrop : filter_nearest, repeat_disable;
uniform vec2 whale_solar_size = vec2(1.0);
uniform vec4 whale_solar_band;
uniform vec3 whale_sky_eye;
uniform float whale_solar_tangent = .34432761329;
#include "res://legendary/whale_eclipse_cloud.gdshaderinc"

void vertex() { POSITION = vec4(VERTEX.xy,1.0,1.0); }

float disk_coverage(vec2 ndc, mat4 inverse_view) {
	// The original distant cylinder and authored sky lens. Do not exempt
	// generic bright sky colours, which would introduce a horizontal band.
	vec3 sky = ink_wonder_sky_ray(ndc, inverse_view[0].xyz, inverse_view[1].xyz,
		inverse_view[2].xyz, whale_solar_tangent);
	float x = dot(sky.xz,sky.xz);
	float b = dot(whale_sky_eye.xz,sky.xz);
	float h = whale_solar_band.x*whale_solar_band.x-dot(whale_sky_eye.xz,whale_sky_eye.xz);
	if (x < 1e-7 || h <= 0.0) return 0.0;
	vec3 w = whale_sky_eye+sky*((sqrt(b*b+x*h)-b)/x);
	float t = (w.y-whale_solar_band.y)/whale_solar_band.z;
	if (t <= 0.0 || t > 1.0) return 0.0;
	float s = fract(atan(w.x,w.z)/TAU);
	ivec2 cell = min(ivec2(whale_solar_size)-1, ivec2(vec2(s,1.0-t)*whale_solar_size));
	return smoothstep(.20,.70,texelFetch(whale_solar_backdrop,cell,0).a);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float d = texture(prior_depth,uv).r;
	bool hit = d > .0000001;
	vec2 ndc = uv * 2.0 - 1.0;
	vec4 a = INV_PROJECTION_MATRIX*vec4(ndc,1.0,1.0);
	vec4 b = INV_PROJECTION_MATRIX*vec4(ndc,d,1.0);
	vec3 eye = (INV_VIEW_MATRIX*vec4(a.xyz/a.w,1.0)).xyz;
	vec3 world = (INV_VIEW_MATRIX*vec4(b.xyz/b.w,1.0)).xyz;
	vec3 direction = PROJECTION_MATRIX[3][3] > 0.5
		? -normalize(INV_VIEW_MATRIX[2].xyz) : normalize(eye - INV_VIEW_MATRIX[3].xyz);
	float stop = hit ? max(0.0,dot(world-eye,direction)) : 200.0;
	vec3 base = texture(prior_color,uv).rgb;
	bool animal = hit && world.y > 2.78;
	// Exempt bright actual solar pixels and the CAD rim from the shade step.
	float disk = !hit && whale_phase.x > .02 ? disk_coverage(ndc,INV_VIEW_MATRIX) : 0.0;
	vec3 grade = hit ? (animal ? vec3(.95,.96,.97) : vec3(1.0)) : vec3(.872,.887,.941);
	base *= mix(vec3(1.0), grade, whale_phase.x * (1.0-disk));
	if (whale_density_mix.x + whale_density_mix.y > .006) {
		if (!hit && disk_coverage(ndc,INV_VIEW_MATRIX)<.13) {
			float veil=swim_cirrus(eye,direction)*min(1.0,whale_density_mix.y*2.1);
			base=mix(base,base*vec3(.82,.83,.91),veil*.64);
		}
		vec4 fog = ink_media(eye,direction,stop,36.0);
		base = base*fog.a+fog.rgb;
	}
	if (animal && whale_phase.x > .15) {
		// A hard one-cell edge, read from actual depth. The chosen neighbour
		// points toward the registered world aperture, not a texture decal.
		vec3 delta = (VIEW_MATRIX*vec4(whale_source-world,0.0)).xyz;
		vec2 side = vec2(delta.x,-delta.y);
		if (length(side) > .01) {
			vec2 next = uv + normalize(side)*1.35/VIEWPORT_SIZE;
			float behind = texture(prior_depth,next).r;
			float edge = behind < d - .0032 ? 1.0 : 0.0;
			float allowed = whale_visibility(world+normalize(whale_source-world)*.16,.10);
			base = mix(base,vec3(.997,.800,.488),edge*allowed*whale_phase.x*.72);
		}
	}
	base=swim_subcell_glow(base,uv,ndc,d,hit,animal,INV_VIEW_MATRIX,INV_PROJECTION_MATRIX,VIEWPORT_SIZE);
	ALBEDO = clamp(base,0.0,1.0);
	ALPHA = 1.0;
}
