shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled, fog_disabled, depth_draw_never, blend_mix;
#include "res://legendary/whale_eclipse_visibility.gdshaderinc"
#include "res://ink_wonder_sky_ray.gdshaderinc"

uniform sampler2D dust_track : filter_nearest, repeat_disable;
uniform sampler2D dust_scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler3D dust_field : filter_linear, repeat_disable;
uniform int dust_frame = 0;
uniform vec2 dust_band_gain;
uniform float dust_sunward = 0.0;
uniform bool whale_wallpaper_light = false;
uniform vec3 dust_lo;
uniform vec3 dust_hi;
uniform float dust_keep_silhouette;
uniform vec3 dust_sky_eye;
uniform vec3 dust_solar_center;
uniform float dust_solar_radius;
uniform float dust_solar_tangent;
varying flat float opacity;
varying flat float illuminated;
varying flat float layer;
varying flat float wake;
varying flat float grain;
varying flat vec3 dust_light_view;

void vertex() {
	vec3 p=texelFetch(dust_track,ivec2(INSTANCE_ID,dust_frame),0).xyz;
	layer=INSTANCE_CUSTOM.b;
	grain=fract(INSTANCE_CUSTOM.a/.60);
	wake=floor(INSTANCE_CUSTOM.a)*smoothstep(139.0,158.0,float(dust_frame))*
		(1.0-smoothstep(204.0,230.0,float(dust_frame)));
	// Real hard geometry, with wider but more transparent front-facing traces.
	float aspect=layer < .5 ? 1.12 : (layer < 1.5 ? 1.03 : 1.0);
	float scale=whale_wallpaper_light ? (layer < .5 ? 1.12 : 1.05) : 1.0;
	VERTEX=p+VERTEX*INSTANCE_CUSTOM.r*vec3(aspect,.88,.92)*scale;
	opacity=INSTANCE_CUSTOM.g;
	dust_light_view=whale_wallpaper_light ? normalize((VIEW_MATRIX*vec4(whale_shadow_eye-p,0.0)).xyz) : vec3(0.0);
	illuminated=0.0;
	vec3 at=(p-dust_lo)/(dust_hi-dust_lo);
	if (dust_band_gain.x+dust_band_gain.y > .008 && min(min(at.x,at.y),at.z)>=0.0 && max(max(at.x,at.y),at.z)<=1.0) {
		float density=dot(textureLod(dust_field,at,0.0).rg,dust_band_gain);
		// Neither unlit field cells nor world geometry inside the lantern's
		// live CAD shadow can promote a mote to the warm palette.
		if (density>.075) {
			illuminated=smoothstep(.075,.43,density)*whale_visibility(p,.037);
		}
	}
	if (dust_sunward > .001) {
		// Direct sunlight on exposed motes after the aperture has passed.
		// Keep the existing palette blend, ray widths and silhouette mask.
		float reach = 1.0-smoothstep(9.0,23.0,length(whale_source-p));
		illuminated=max(illuminated,.68*dust_sunward*reach*whale_visibility(p,.037));
	}
}

bool body_at(vec2 uv, mat4 projection_i, mat4 view_i) {
	float d=texture(dust_scene_depth,uv).r;
	if (d<=.000001) return false;
	vec4 p=projection_i*vec4(uv*2.0-1.0,d,1.0);
	return (view_i*vec4(p.xyz/p.w,1.0)).y>dust_keep_silhouette;
}

bool sun_at(vec2 uv, mat4 view_i) {
	vec3 ray=ink_wonder_sky_ray(uv*2.0-1.0,view_i[0].xyz,view_i[1].xyz,view_i[2].xyz,dust_solar_tangent);
	vec3 toward=dust_solar_center-dust_sky_eye;
	return dot(ray,toward)>0.0 && length(cross(ray,toward))<dust_solar_radius*1.47;
}

void fragment() {
	// Hard depth protection for the actual silhouette and its nearby rim.
	if (body_at(SCREEN_UV,INV_PROJECTION_MATRIX,INV_VIEW_MATRIX) ||
			sun_at(SCREEN_UV,INV_VIEW_MATRIX)) discard;
	vec2 cell=2.30/VIEWPORT_SIZE;
	if (body_at(SCREEN_UV+vec2(cell.x,0.0),INV_PROJECTION_MATRIX,INV_VIEW_MATRIX) ||
			body_at(SCREEN_UV-vec2(cell.x,0.0),INV_PROJECTION_MATRIX,INV_VIEW_MATRIX) ||
			body_at(SCREEN_UV+vec2(0.0,cell.y),INV_PROJECTION_MATRIX,INV_VIEW_MATRIX) ||
			body_at(SCREEN_UV-vec2(0.0,cell.y),INV_PROJECTION_MATRIX,INV_VIEW_MATRIX)) discard;
	vec2 diag=1.51/VIEWPORT_SIZE;
	if (body_at(SCREEN_UV+diag,INV_PROJECTION_MATRIX,INV_VIEW_MATRIX) ||
			body_at(SCREEN_UV-diag,INV_PROJECTION_MATRIX,INV_VIEW_MATRIX) ||
			body_at(SCREEN_UV+vec2(diag.x,-diag.y),INV_PROJECTION_MATRIX,INV_VIEW_MATRIX) ||
			body_at(SCREEN_UV+vec2(-diag.x,diag.y),INV_PROJECTION_MATRIX,INV_VIEW_MATRIX)) discard;
	// The foreground haze is pale but never amber outside qualified rays.
	// The finer pair are cool/ash densities. No spatial image blur or bloom.
	vec3 cool= layer<.5 ? mix(vec3(.71,.687,.735),vec3(.82,.788,.813),grain)
			: (layer<1.5 ? mix(vec3(.262,.287,.379),vec3(.303,.309,.395),grain)
				: mix(vec3(.275,.273,.340),vec3(.320,.304,.364),grain));
	cool=mix(cool,vec3(.244,.260,.350),wake*.24);
	float ray_light=smoothstep(.04,.62,illuminated);
	vec3 tint=mix(cool,vec3(.949,.793,.568),ray_light);
	float alpha=opacity+wake*.030+ray_light*.083;
	if (whale_wallpaper_light) {
		// Light the 3D bead, not its screen-space silhouette. Dim cores and
		// lit rims are most legible in the larger, nearer layer of motes.
		vec3 n=normalize(NORMAL);
		float lambert=max(dot(n,dust_light_view),0.0);
		float rim=pow(1.0-max(dot(n,VIEW),0.0),1.4);
		tint=tint*(.83+.23*lambert)+rim*mix(vec3(.066,.078,.105),vec3(.17,.115,.054),ray_light);
		float depth_weight=layer < .5 ? 1.18 : (layer < 1.5 ? 1.09 : .96);
		alpha=alpha*depth_weight+rim*(.025+.050*ray_light);
	}
	ALBEDO=tint;
	ALPHA=min(1.0,alpha);
}
