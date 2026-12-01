// Shared world-to-source map for the hard rim, the stone impacts and media.
// Shadow distance is packed into two exact bytes at the light viewport.
uniform sampler2D whale_shadow_map : filter_nearest, repeat_disable;
uniform vec3 whale_source;
uniform vec3 whale_shadow_eye;
uniform vec3 whale_shadow_x;
uniform vec3 whale_shadow_y;
uniform vec3 whale_shadow_z;
uniform vec2 whale_shadow_lens;
uniform float whale_shadow_range = 30.0;

float whale_visibility(vec3 world, float bias) {
	vec3 d = world - whale_shadow_eye;
	float depth = -dot(d, whale_shadow_z);
	if (depth < 0.1 || depth >= whale_shadow_range) return 1.0;
	vec2 view = vec2(dot(d, whale_shadow_x), -dot(d, whale_shadow_y));
	vec2 uv = 0.5 + 0.5 * view * whale_shadow_lens / depth;
	if (min(uv.x, uv.y) < 0.0 || max(uv.x, uv.y) > 1.0) return 1.0;
	vec2 rg = textureLod(whale_shadow_map, uv, 0.0).rg;
	vec2 bytes = floor(rg * 255.0 + 0.5);
	float nearest = dot(bytes, vec2(256.0, 1.0)) * (whale_shadow_range / 65535.0);
	// Allow just the thickness of a shadow cell, not an image-space blur.
	return smoothstep(-0.07, 0.09, nearest - depth + bias);
}
