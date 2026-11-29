// Colour space shared by the Ink shaders. Ink composites on sRGB values (cli/render.js:
// col = c·a + col·(1−a) on 0–1 palette colours). With ink_srgb_space on (native renderer), every Ink
// material writes sRGB values into the framebuffer as if they were linear, so Godot's blending matches
// Ink's; pixel_post.gdshader decodes them again. Off: ordinary linear output (GDGS mode).
global uniform bool ink_srgb_space;

vec3 ink_srgb_to_linear(vec3 c) {
	c = clamp(c, 0.0, 1.0);
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

vec3 ink_linear_to_srgb(vec3 c) {
	c = clamp(c, 0.0, 1.0);
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// sRGB colour → value to write as ALBEDO / COLOR.
vec3 ink_out(vec3 srgb) {
	return ink_srgb_space ? clamp(srgb, 0.0, 1.0) : ink_srgb_to_linear(srgb);
}
