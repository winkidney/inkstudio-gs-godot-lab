shader_type canvas_item;
global uniform bool ink_srgb_space;
#include "res://ink_pix.gdshaderinc"
// Ink Studio's look comes from its renderer, not the splats: a coarse art grid, ordered dither
// and quantisation to the scene palette. The splats are rendered into a low-res SubViewport;
// this pass re-applies the palette and dither on that grid.

uniform bool enabled = true;
uniform vec3 pal[64];
uniform int pal_n = 0;
uniform bool shrine_summer_palette = false;
uniform vec3 summer_green[7];
uniform float dither = 0.1;
uniform float burn_dusk = 0.0;
uniform vec2 grid = vec2(300.0, 207.0);
uniform float glass_bend = 0.0;
uniform bool glass_mask_linear = false;
uniform float cabinet_flash = 0.0;
uniform sampler2D glass_mask : filter_nearest, repeat_disable;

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

float ink_glass_info(vec2 cell) {
	float x = texture(glass_mask, (clamp(cell, vec2(0.0), grid - 1.0) + 0.5) / grid).r;
	if (glass_mask_linear) return x;
	return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4);
}

vec3 ink_nearest(vec3 c) {
	float best = 1e9;
	vec3 closest = c;
	for (int i = 0; i < 64; i++) {
		if (i >= pal_n) break;
		vec3 d = c - pal[i];
		float metric = dot(d * d, vec3(0.3, 0.55, 0.15));
		if (metric < best) {
			best = metric;
			closest = pal[i];
		}
	}
	if (shrine_summer_palette) {
		for (int i = 0; i < 7; i++) {
			vec3 d = c - summer_green[i];
			float metric = dot(d * d, vec3(0.3, 0.55, 0.15));
			if (metric < best) {
				best = metric;
				closest = summer_green[i];
			}
		}
	}
	return closest;
}

vec3 ink_palette(vec3 rgb, vec2 cell) {
	// Ink's global palette pass uses bottom-up coordinates and a small Bayer bias.
	cell.y = grid.y - 1.0 - cell.y;
	return ink_nearest(clamp(rgb + bayer4(cell) * (0.105 * dither), 0.0, 1.0));
}

vec3 pair_palette(vec3 c, vec2 cell) {
	// Keep the existing two-colour treatment for the GDGS comparison.
	float best = 1e9, second = 1e9;
	vec3 a = c, b = c;
	for (int i = 0; i < 64; i++) {
		if (i >= pal_n) break;
		float e = dist2(c, pal[i]);
		if (e < best) { second = best; b = a; best = e; a = pal[i]; }
		else if (e < second) { second = e; b = pal[i]; }
	}
	vec3 ab = b - a;
	float t = clamp(dot(c - a, ab) / max(dot(ab, ab), 1e-9), 0.0, 1.0);
	float p = clamp((t - 0.5) / max(dither, 1e-3) + 0.5, 0.0, 1.0);
	return p > bayer4(cell) + 0.5 ? b : a;
}

void fragment() {
	vec2 cell = floor(UV * grid);
	vec2 uv = UV;
	if (glass_bend > 0.0 && enabled) {
		// gls(x+1)-gls(x-1) measures the thickness gradient in art pixels.
		vec2 dx = vec2(1.0, 0.0), dy = vec2(0.0, 1.0);
		vec2 grad = vec2(ink_glass_info(cell + dx) - ink_glass_info(cell - dx),
			ink_glass_info(cell + dy) - ink_glass_info(cell - dy));
		// Ink's ordered resolve rounds on the bottom-up grid before conversion to screen coordinates.
		vec2 axes = glass_mask_linear ? vec2(1.0, -1.0) : vec2(1.0);
		vec2 src_cell = clamp(cell + floor(grad * axes * glass_bend + 0.5) * axes, vec2(0.0), grid - 1.0);
		uv = (src_cell + 0.5) / grid;
	}
	vec4 src = texture(TEXTURE, uv);
	// Native mode stores sRGB values as linear (ink_color.gdshaderinc); the output encode is undone here.
	if (ink_srgb_space) {
		vec3 e = clamp(src.rgb, 0.0, 1.0);
		src.rgb = mix(e / 12.92, pow((e + 0.055) / 1.055, vec3(2.4)), step(0.04045, e));
	}
	if (!enabled || pal_n == 0) {
		COLOR = src;
	} else {
		if (pix_on) src.rgb = pix_shade(src.rgb, ivec2(cell), ivec2(grid));
		vec3 pick = ink_srgb_space ? ink_palette(src.rgb, cell) : pair_palette(src.rgb, cell);
		if (pix_on && pix_ink_on) {
			int edge = pix_ink_edge(ivec2(cell), ivec2(grid));
			if (edge == 2) pick = ink_nearest(pick * 0.73);
			else if (edge == 1) pick = pix_ink_shadow;
		}
		// Ink A.show leaves the first (background) swatch unchanged.
		if (cabinet_flash > 0.0 && distance(pick, pal[0]) > 0.001) {
			pick = 1.0 - (1.0 - pick) * (1.0 - cabinet_flash * vec3(1.0, 227.0 / 255.0, 173.0 / 255.0));
		}
		if (burn_dusk > 0.0 && pick != pal[12] && pick != pal[13] && pick != pal[14] && pick != pal[15]) {
			pick *= mix(vec3(1.0), vec3(0.5, 0.52, 0.72), burn_dusk);
		}
		COLOR = vec4(pick, 1.0);
	}
}
