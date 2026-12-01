// C01-A01 native rows. Assigned only to the real court and its one mirror.
uniform sampler2D hall_surfaces : filter_nearest, repeat_disable;
uniform int hall_row_height;
uniform vec3 hall_night_tint = vec3(.46,.52,.655);
uniform float hall_moon_power;
uniform float hall_moon_phase;
uniform vec4 hall_lamps;
uniform vec4 hall_paper;
uniform vec4 hall_rock;
uniform vec4 hall_panel_centers;
uniform vec3 hall_wall_axis;
uniform float hall_receiver_scale = 1.0;

vec3 ink_moon_hall_albedo(vec3 p, vec3 original, int row) {
	ivec2 cell = ivec2(row & 511, row >> 9);
	vec4 attributes = texelFetch(hall_surfaces, cell, 0);
	float phase = hall_moon_phase;
	float cold = hall_moon_power * (phase < 1.0
		? mix(attributes.r, attributes.g, phase)
		: mix(attributes.g, attributes.b, phase - 1.0));
	vec3 rgb = original * hall_night_tint + cold * vec3(.16,.19,.24);
	int flag = int(attributes.a * 255.0 + 0.5);
	if (flag == 1 && dot(hall_lamps, vec4(1.0)) > .001) {
		vec4 left = texelFetch(hall_surfaces, ivec2(cell.x, cell.y + hall_row_height), 0);
		vec4 right = texelFetch(hall_surfaces, ivec2(cell.x, cell.y + 2 * hall_row_height), 0);
		float gain = min(.93, dot(mix(left,right,hall_rock), hall_lamps));
		if (hall_receiver_scale != 1.0) gain *= hall_receiver_scale;
		rgb += gain * vec3(.940,.625,.265);
	} else if (flag >= 2) {
		// A warm lamp shape on the original opaque paper, not an overlay quad or a
		// claim of optical transmission. The unchanged wood lattice still occludes it.
		int bay = flag - 2;
		float u = dot(p,hall_wall_axis) - hall_panel_centers[bay] - (hall_rock[bay]-.5)*.109;
		float y = p.y - 2.185;
		float h = max(abs(u)/.202,abs(y)/.68);
		float center = 1.0 - smoothstep(.26,1.12,h);
		float lamp = max(abs(u)/.077,abs(y+.135)/.254);
		float shadow = (1.0 - smoothstep(.8,1.04,lamp)) * smoothstep(.43,.70,lamp);
		vec3 tone = mix(vec3(.885,.539,.295), vec3(.999,.895,.580), center)
			- shadow * vec3(.14,.17,.12);
		rgb = mix(rgb,tone,clamp(hall_paper[bay],0.0,1.0));
	}
	return clamp(rgb,0.0,1.0);
}
