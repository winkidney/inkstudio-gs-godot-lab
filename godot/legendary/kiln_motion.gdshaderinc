// The animation is bound to the moving CAD faces, not to camera-facing sprites.
uniform sampler2D kiln_bind : filter_nearest, repeat_disable;
uniform sampler2D kiln_tri : filter_nearest, repeat_disable;
uniform sampler2D kiln_pose : filter_nearest, repeat_disable;
uniform sampler2D kiln_heat : filter_nearest, repeat_disable;
uniform int kiln_row_height = 1;
uniform int kiln_pose_height = 1;
uniform vec3 kiln_pose_key;
uniform vec3 kiln_heat_key;
uniform vec4 kiln_pulses;
uniform bool kiln_rig_active = false;
uniform float kiln_rest_breath = 1.0;

ivec2 kiln_cell(int i, int layer_height, int layer) {
	return ivec2(i % 512, i / 512 + layer_height * layer);
}

vec3 kiln_corner(int id, int first, int second, float a) {
	vec3 p = texelFetch(kiln_pose, kiln_cell(id, kiln_pose_height, first), 0).xyz;
	if (first == second || a == 0.0) return p;
	return mix(p, texelFetch(kiln_pose, kiln_cell(id, kiln_pose_height, second), 0).xyz, a);
}

void kiln_deform(int row, inout vec3 p, inout mat3 cov) {
	vec4 binding = texelFetch(kiln_bind, kiln_cell(row, kiln_row_height, 0), 0);
	if (binding.x < 1.0) return;
	int start = (int(binding.x) - 1) * 4;
	ivec3 v = ivec3(texelFetch(kiln_tri, kiln_cell(start, 0, 0), 0).xyz);
	int first = int(kiln_pose_key.x);
	int second = int(kiln_pose_key.y);
	float t = kiln_pose_key.z;
	vec3 a = kiln_corner(v.x, first, second, t);
	vec3 b = kiln_corner(v.y, first, second, t) - a;
	vec3 c = kiln_corner(v.z, first, second, t) - a;
	mat3 face = mat3(b, c, normalize(cross(b, c)));
	mat3 inverse_rest = mat3(texelFetch(kiln_tri, kiln_cell(start+1, 0, 0), 0).xyz,
		texelFetch(kiln_tri, kiln_cell(start+2, 0, 0), 0).xyz,
		texelFetch(kiln_tri, kiln_cell(start+3, 0, 0), 0).xyz);
	mat3 f = face * inverse_rest;
	p = a + face * binding.yzw;
	cov = f * cov * transpose(f);
}

vec3 kiln_fire_colour(int row, vec3 rgb) {
	if (dot(kiln_pulses, vec4(1.0)) == 0.0) return rgb;
	vec4 w = mix(texelFetch(kiln_heat, kiln_cell(row, kiln_row_height, int(kiln_heat_key.x)), 0),
		texelFetch(kiln_heat, kiln_cell(row, kiln_row_height, int(kiln_heat_key.y)), 0), kiln_heat_key.z) * kiln_pulses;
	// Attenuated and CAD-occluded weights. The shared art pass still quantizes and dithers every pixel.
	vec3 warm = w.x * vec3(0.81, 0.31, 0.085) + w.y * vec3(0.98, 0.49, 0.15)
		+ w.z * vec3(0.94, 0.43, 0.12) + w.w * vec3(0.73, 0.27, 0.05);
	return clamp(rgb + (1.0 - rgb * 0.50) * warm, vec3(0.0), vec3(1.0));
}
