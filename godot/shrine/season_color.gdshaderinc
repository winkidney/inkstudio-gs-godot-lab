// Phase zero is the original live sun color, not an approximation from the atlas.
uniform bool shrine_season_active = false;
uniform sampler2D shrine_season_colors : filter_nearest, repeat_disable;
uniform sampler2D shrine_season_groups : filter_nearest, repeat_disable;
uniform int shrine_row_height = 275;
uniform vec3 shrine_phase;
uniform float shrine_winter_leaf;

vec4 shrine_sample(ivec2 p, int phase, vec3 original) {
	if (phase == 0) return vec4(original, 1.0);
	return texelFetch(shrine_season_colors, p + ivec2(0, (phase - 1) * shrine_row_height), 0);
}

void shrine_season(int row, inout vec3 rgb, inout float opacity) {
	if (!shrine_season_active) return;
	ivec2 p = ivec2(row % 512, row / 512);
	int first = int(shrine_phase.x);
	int second = int(shrine_phase.y);
	float t = shrine_phase.z;
	vec4 a = shrine_sample(p, first, rgb);
	if (first == second) {
		rgb = a.rgb;
		opacity *= a.a;
		return;
	}
	vec4 b = shrine_sample(p, second, rgb);
	int crown = int(texelFetch(shrine_season_groups, p, 0).r * 255.0 + 0.5);
	if (crown > 0) {
		if (first == 2 && second == 3) {
			// Finish shedding independently of the sunlight/snow clock. A
			// dormant winter crown carries the original pink source RGB but
			// has zero coverage. Never interpolate that hidden pigment in.
			float lose_lag = float(crown - 1) * 0.070;
			rgb = a.rgb;
			opacity *= 1.0 - smoothstep(lose_lag, lose_lag + 0.65, shrine_winter_leaf);
			return;
		}
		// Near fans catch the spring gust first. Fall color starts on the back.
		int rank = first == 1 ? 6 - crown : crown - 1;
		float lag = float(rank) * 0.070;
		t = smoothstep(lag, lag + 0.65, t);
	}
	rgb = mix(a.rgb, b.rgb, t);
	opacity *= mix(a.a, b.a, t);
}
