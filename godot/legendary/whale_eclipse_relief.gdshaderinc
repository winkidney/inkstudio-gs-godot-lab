#include "res://legendary/whale_eclipse_orbit.gdshaderinc"
#include "res://legendary/whale_eclipse_swim.gdshaderinc"
#include "res://legendary/whale_eclipse_visibility.gdshaderinc"

uniform sampler2D whale_surface : filter_nearest, repeat_disable;
uniform vec4 whale_contacts[6]; // actual static CAD intersection, xyz and footprint
uniform vec3 whale_contacts_n[6];
uniform vec3 whale_phase = vec3(0.0); // shadow, aperture glow, opening light
uniform float whale_sunward_gain = 0.0;
uniform bool whale_wallpaper_light = false;

vec3 whale_tint(vec3 color, vec3 p, int row, int tag, vec3 camera_back, mat3 swim_axes) {
	if (whale_phase.x + whale_phase.y + whale_phase.z <= 0.001 && (!whale_wallpaper_light || tag <= 0)) return color;
	int at = row * 2 + 1;
	vec3 n = texelFetch(whale_surface, ivec2(at % 512, at / 512), 0).xyz;
	if (tag > 0) n = normalize(whale_basis() * transpose(inverse(swim_axes)) * n);
	vec3 ray = normalize(whale_shadow_eye - p);
	float lambert = max(0.0, dot(ray, n));
	if (tag > 0) {
		// Leave indigo and belly folds legible inside the silhouette.
		vec3 shaded = color * vec3(.47,.51,.63);
		color = mix(color, shaded, whale_phase.x * .92);
		float onset = smoothstep(.02,.36,lambert) * whale_visibility(p+n*.075,.12);
		float profile = 1.0 - smoothstep(.05,.48,abs(dot(n,camera_back)));
		float corona = profile * onset * (.94*whale_phase.x + .32*whale_phase.z);
		color = mix(color, vec3(.99,.77,.46), clamp(corona,0.0,.92));
		color += vec3(.20,.13,.04) * onset * whale_phase.z;
		if (whale_sunward_gain > .001) {
			// Sun-facing volume, not another shaft or a screen-space bloom.
			float face = smoothstep(.15,.90,lambert);
			color += (1.0-.42*color)*vec3(.34,.19,.059) * face * onset * whale_sunward_gain;
		}
		if (whale_wallpaper_light) {
			// Cool sky on the upward normals and warm rock bounce underneath.
			// Preserve the material's folds and do not raise the whole scene.
			float sky = .22 + .78 * smoothstep(-.20,.85,n.y);
			float bounce = smoothstep(.08,.85,-n.y);
			vec3 ambient = vec3(.075,.112,.178)*sky + vec3(.096,.062,.036)*bounce;
			color += (1.0-.73*color) * ambient * (.53+.39*whale_phase.x);
			color += vec3(.080,.045,.014) * profile * onset * (.25+.50*whale_phase.x);
		}
	} else {
		color *= mix(vec3(1.0),vec3(.82,.85,.91),whale_phase.x);
		float mark = 0.0;
		for (int i=0;i<6;i++) {
			if (whale_contacts[i].w <= 0.0) continue;
			vec3 from = p - whale_contacts[i].xyz;
			float r = length(from);
			float plane = abs(dot(from,whale_contacts_n[i]));
			float patch = 1.0-smoothstep(whale_contacts[i].w*.28,whale_contacts[i].w,r);
			float seat = 1.0-smoothstep(.07,.43,plane);
			mark = max(mark, patch * seat);
		}
		if (lambert > .03 && mark > .008) {
			float face = sqrt(lambert) * whale_visibility(p+n*.095,.13);
			float flash = mark * face * (whale_phase.y + .72*whale_phase.z);
			color += (1.0-.46*color)*vec3(.73,.52,.24)*flash;
		}
		if (lambert > .08 && whale_phase.z > .01) {
			// The opening kick stays on the physically lit face of each rock.
			color += vec3(.26,.155,.055) * lambert * whale_visibility(p+n*.09,.12) * whale_phase.z;
		}
	}
	return clamp(color, 0.0, 1.0);
}
