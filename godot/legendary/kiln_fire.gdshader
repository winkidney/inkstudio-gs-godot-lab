shader_type spatial;
// Hard-edged geometry on the same depth buffer and art grid as the opaque splats.
render_mode unshaded, cull_disabled;

void fragment() {
	ALBEDO = COLOR.rgb;
}
