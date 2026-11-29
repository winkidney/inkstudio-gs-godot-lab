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
// One density field (Ink K.atmosphere.field), sampled on a grid by the exporter and ray-marched here.
uniform bool has_field = false;
uniform sampler3D field_tex : filter_linear, repeat_disable;
uniform vec3 field_lo;
uniform vec3 field_hi;
uniform float field_density = 0.0;
uniform float field_step = 0.3;
uniform vec3 field_color;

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
	if (has_field) {
		float a = 0.0;
		float b = 120.0;
		for (int k = 0; k < 3; k++) {
			float dk = abs(dir[k]) < 1e-6 ? 1e-6 : dir[k];
			float t0 = (field_lo[k] - POSITION[k]) / dk;
			float t1 = (field_hi[k] - POSITION[k]) / dk;
			a = max(a, min(t0, t1));
			b = min(b, max(t0, t1));
		}
		if (b > a) {
			float step_len = max(field_step, (b - a) / 96.0);
			float tr = 1.0;
			vec3 acc = vec3(0.0);
			for (float t = a + step_len * 0.5; t < b; t += step_len) {
				vec3 uvw = (POSITION + dir * t - field_lo) / (field_hi - field_lo);
				float tau = exp(-field_density * texture(field_tex, uvw).r * step_len);
				acc += tr * (1.0 - tau) * field_color;
				tr *= tau;
			}
			col = col * tr + acc;
		}
	}
	COLOR = col;
}
