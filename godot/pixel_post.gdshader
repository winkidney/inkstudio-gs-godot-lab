shader_type canvas_item;
global uniform bool ink_srgb_space;
// Ink Studio's look comes from its renderer, not the splats: a coarse art grid, ordered dither
// and quantisation to the scene palette. The splats are rendered into a low-res SubViewport;
// this pass re-applies the palette and dither on that grid.

uniform bool enabled = true;
uniform vec3 pal[64];
uniform int pal_n = 0;
uniform float dither = 0.1;
uniform vec2 grid = vec2(300.0, 207.0);

float bayer4(vec2 p) {
	ivec2 q = ivec2(mod(p, 4.0));
	int i = q.x + q.y * 4;
	float m[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return m[i] / 16.0 - 0.5 + 1.0 / 32.0;
}

// Weighted RGB distance keeps hue families together better than plain Euclidean.
float dist2(vec3 a, vec3 b) {
	vec3 d = a - b;
	float r = (a.r + b.r) * 0.5;
	return (2.0 + r) * d.r * d.r + 4.0 * d.g * d.g + (3.0 - r) * d.b * d.b;
}

void fragment() {
	vec4 src = texture(TEXTURE, UV);
	// Native mode stores sRGB values as linear (ink_color.gdshaderinc); the output encode is undone here.
	if (ink_srgb_space) {
		vec3 e = clamp(src.rgb, 0.0, 1.0);
		src.rgb = mix(e / 12.92, pow((e + 0.055) / 1.055, vec3(2.4)), step(0.04045, e));
	}
	if (!enabled || pal_n == 0) {
		COLOR = src;
	} else {
		// Ordered dither between the two nearest palette colours: exact palette colours never move, and
		// only colours inside a band of width `dither` around the midpoint are dithered (a pair dither, like
		// Ink's steps between neighbouring ramp colours). Plain offset dithering flipped flat areas.
		vec2 cell = floor(UV * grid);
		vec3 c = src.rgb;
		float best = 1e9;
		float second = 1e9;
		vec3 a = c;
		vec3 b = c;
		for (int i = 0; i < 64; i++) {
			if (i >= pal_n) break;
			float e = dist2(c, pal[i]);
			if (e < best) { second = best; b = a; best = e; a = pal[i]; }
			else if (e < second) { second = e; b = pal[i]; }
		}
		vec3 ab = b - a;
		float t = clamp(dot(c - a, ab) / max(dot(ab, ab), 1e-9), 0.0, 1.0);
		float p = clamp((t - 0.5) / max(dither, 1e-3) + 0.5, 0.0, 1.0);
		vec3 pick = p > bayer4(cell) + 0.5 ? b : a;
		COLOR = vec4(pick, 1.0);
	}
}
