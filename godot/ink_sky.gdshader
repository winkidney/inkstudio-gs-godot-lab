shader_type sky;
// Background for the splat scenes. Either Ink's own render of the empty world (backdrop, screen-locked)
// or Ink's sky gradient / flat bg seen through the live media (ink_media.gdshaderinc), all in sRGB
// values like the exporter, converted to linear at the end.
#include "res://ink_media.gdshaderinc"
#include "res://ink_wonder_sky_ray.gdshaderinc"

uniform vec3 bg = vec3(0.0);
uniform bool has_backdrop = false;
uniform sampler2D backdrop : source_color, filter_nearest;
uniform bool has_gradient = false;
uniform vec3 zenith = vec3(0.0);
uniform vec3 horizon = vec3(0.0);
uniform vec3 ground = vec3(0.0);
uniform vec3 sun_direction = vec3(0.0, 1.0, 0.0);
uniform vec3 sun_color = vec3(1.0);
uniform vec3 sun_shape = vec3(0.0, 0.99975, 0.99982); // strength, edge, core
// Reproject the two architectural backdrop cylinders from the nominal eye.
// Use the authored sky lens rather than the orthographic geometry lens.
uniform bool has_wonder_sky = false;
uniform sampler2D wonder_horizon : filter_nearest, repeat_disable;
uniform vec4 wonder_bands[2];
uniform vec2 wonder_band_size = vec2(1.0);
uniform float wonder_sky_tangent = 0.34432761329; // Ink's 38 degree default
uniform vec3 wonder_eye;
uniform vec3 wonder_right;
uniform vec3 wonder_up;
uniform vec3 wonder_back;

vec3 wonder_ridges(vec3 dir, vec3 col) {
	float horiz = dot(dir.xz, dir.xz);
	if (horiz <= 1e-12) return col;
	float rr = length(wonder_eye.xz);
	float dot_view = dot(wonder_eye.xz, dir.xz);
	for (int i=0; i<2; i++) {
		vec4 band = wonder_bands[i];
		if (rr >= band.x) continue;
		float inside = (band.x + rr) * (band.x - rr);
		float root = sqrt(dot_view * dot_view + horiz * inside);
		float hit = dot_view > 0.0 ? inside / (root + dot_view) : (root - dot_view) / horiz;
		vec3 at = wonder_eye + dir * hit;
		float v = (at.y - band.y) / band.z;
		if (v <= 0.0 || v > 1.0) continue;
		float u = fract(atan(at.x, at.z) / TAU);
		ivec2 texel = min(ivec2(wonder_band_size)-1, ivec2(vec2(u, 1.0-v) * wonder_band_size));
		texel.y += i * int(wonder_band_size.y);
		vec4 rgba = texelFetch(wonder_horizon, texel, 0);
		col = mix(col, rgba.rgb, rgba.a * band.w * smoothstep(0.0, 1.0, (1.0 - rr/band.x)*10.0));
	}
	return col;
}

void sky() {
	if (has_backdrop && !AT_CUBEMAP_PASS) {
		vec3 b = texture(backdrop, SCREEN_UV).rgb; // decoded to linear by source_color
		COLOR = ink_srgb_space ? ink_linear_to_srgb(b) : b;
	} else {
		vec3 dir = normalize(EYEDIR);
		if (has_wonder_sky && !AT_CUBEMAP_PASS) {
			dir = ink_wonder_sky_ray(SCREEN_UV * 2.0 - vec2(1.0),
				wonder_right, wonder_up, wonder_back, wonder_sky_tangent);
		}
		vec3 col = bg;
		if (has_gradient) {
			// Ink src/sky-environment.js atmosphere(): sqrt(height) above the horizon, clamp(-3·height) below.
			col = dir.y > 0.0 ? mix(horizon, zenith, sqrt(dir.y)) : mix(horizon, ground, clamp(-dir.y * 3.0, 0.0, 1.0));
			if (dir.y >= 0.0 && sun_shape.x > 0.0) {
				float a = dot(dir, sun_direction);
				float disk = 0.92 * clamp((a - sun_shape.y) / (sun_shape.z - sun_shape.y), 0.0, 1.0);
				float glow = a > 0.0 ? 0.22 * exp(-19.0 * (1.0 - a)) : 0.0;
				col = mix(col, sun_color, clamp((disk + glow) * sun_shape.x, 0.0, 1.0));
			}
		}
		if (has_wonder_sky && !AT_CUBEMAP_PASS) col = wonder_ridges(dir, col);
		vec4 m = ink_media(POSITION, dir, 200.0, 96.0);
		COLOR = ink_out(col * m.a + m.rgb);
	}
}
