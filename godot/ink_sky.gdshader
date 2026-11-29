shader_type sky;
// Background for the splat scenes: Ink's sky gradient (or flat bg) seen through the same
// homogeneous media the exporter bakes into splat colours (T = exp(-density·L)).

uniform vec3 bg = vec3(0.0);
uniform bool has_gradient = false;
uniform vec3 zenith = vec3(0.0);
uniform vec3 horizon = vec3(0.0);
uniform vec3 ground = vec3(0.0);
uniform int media_n = 0;
uniform vec4 media_a[4]; // density, near, far, unused
uniform vec3 media_color[4];
uniform vec3 media_lo[4];
uniform vec3 media_hi[4];

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec3 col = bg;
	if (has_gradient) {
		col = dir.y >= 0.0 ? mix(horizon, zenith, pow(dir.y, 0.6)) : mix(horizon, ground, pow(-dir.y, 0.6));
	}
	for (int i = 0; i < 4; i++) {
		if (i >= media_n) break;
		float a = max(0.0, media_a[i].y);
		float b = min(200.0, media_a[i].z);
		for (int k = 0; k < 3; k++) {
			float dk = dir[k];
			if (abs(dk) < 1e-6) {
				if (POSITION[k] < media_lo[i][k] || POSITION[k] > media_hi[i][k]) b = a;
				continue;
			}
			float t0 = (media_lo[i][k] - POSITION[k]) / dk;
			float t1 = (media_hi[i][k] - POSITION[k]) / dk;
			a = max(a, min(t0, t1));
			b = min(b, max(t0, t1));
		}
		if (b > a) {
			float tr = exp(-media_a[i].x * (b - a));
			col = col * tr + media_color[i] * (1.0 - tr);
		}
	}
	COLOR = col;
}
