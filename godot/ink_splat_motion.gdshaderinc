// Ink Studio render-time row motion (cli/render.js), MIT.
uniform int render_motion_rows = 0;
uniform sampler2D render_motion_table : filter_nearest, repeat_disable;
uniform float anim_time = 0.0;

vec3 ink_move_splat(vec3 p, int kind, vec4 m, out float opacity) {
	// Phase, speed, range and extra (range/extra are pivot coordinates for kind 8).
	float t = anim_time, a = t * m.y + m.x;
	opacity = 1.0;
	switch (kind) {
		case 1:
			opacity = 0.62 + 0.38 * sin(a);
			break;
		case 5: {
			float s = sin(t * m.y), c = cos(t * m.y);
			p.xz = vec2(c * p.x + s * p.z, -s * p.x + c * p.z);
			break;
		}
		case 6:
			p.y += sin(a) * m.z;
			break;
		case 7:
			if (m.w != -7.0) opacity = 0.82 + 0.18 * sin(a); // Named light emission marker.
			break;
		case 8:
			p.xz = m.zw + (p.xz - m.zw) * (0.2 + 0.8 * abs(sin(a)));
			p.y += 0.14 * sin(t * m.y * 0.31 + m.x);
			break;
		case 9:
			p.xz *= 1.0 + m.z * sin(a - p.y * m.w);
			break;
		case 11: {
			float x = p.x;
			p.x += m.z * sin(a + p.y * 1.3 + p.z * 0.9);
			p.y += m.z * 0.6 * sin(t * m.y * 1.3 + x * 1.1 + m.x);
			break;
		}
		case 14: {
			float h = max(0.0, p.y - m.w);
			p.x += m.z * h * sin(a);
			p.z += m.z * 0.6 * h * sin(t * m.y * 0.73 + m.x * 1.7);
			break;
		}
	}
	return p;
}
