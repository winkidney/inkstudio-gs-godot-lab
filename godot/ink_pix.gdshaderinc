// Unpatterned Ink PIX surface lighting (cli/render.js, MIT).
uniform bool pix_on = false;
uniform sampler2D pix_owner : filter_nearest, repeat_disable;
uniform sampler2D pix_rows : filter_nearest, repeat_disable;
uniform sampler2D pix_ramps : filter_nearest, repeat_disable;
uniform vec3 pix_back = vec3(0.0, 0.0, 1.0);
uniform float pix_depth_span = 1.0;
uniform bool pix_ink_on = false;
uniform vec3 pix_ink_light;
uniform vec3 pix_ink_shadow;
uniform vec3 pix_ink_thresholds; // lit cutoff, depth gap, normal cosine

int pix_id(ivec2 cell) {
	ivec3 c = ivec3(round(texelFetch(pix_owner, cell, 0).rgb * 255.0));
	return c.x + c.y * 256 + c.z * 65536;
}

vec4 pix_attr(int id, int slot) {
	int index = (id - 1) * 3 + slot;
	return texelFetch(pix_rows, ivec2(index % 256, index / 256), 0);
}

vec3 pix_shade(vec3 rgb, ivec2 cell, ivec2 size) {
	int id = pix_id(cell);
	if (id < 1) return rgb;
	vec4 a = pix_attr(id, 0), b = pix_attr(id, 1);
	int ramp = int(a.x) - 1;
	vec3 n = vec3(a.zw, b.x);
	float sum = 0.0, count = 0.0, wide = 0.0, wide_count = 0.0;
	for (int dy = -3; dy <= 3; dy++) {
		for (int dx = -3; dx <= 3; dx++) {
			ivec2 q = cell + ivec2(dx, dy);
			if (any(lessThan(q, ivec2(0))) || any(greaterThanEqual(q, size))) continue;
			int j = pix_id(q);
			if (j < 1) continue;
			vec4 c = pix_attr(j, 0);
			if (c.x != a.x) continue;
			vec4 d = pix_attr(j, 1);
			float sep = abs(dot(d.yzw - b.yzw, pix_back)) / pix_depth_span;
			if (abs(dx) <= 1 && abs(dy) <= 1 && sep <= 0.01) {
				sum += c.y;
				count += 1.0;
			}
			if (((dx + dy) & 1) == 0 && sep <= 0.03 && dot(n, vec3(c.zw, d.x)) >= 0.8) {
				wide += c.y;
				wide_count += 1.0;
			}
		}
	}
	float lit = count > 0.0 ? sum / count : a.y;
	if (wide_count > 0.0) lit = mix(lit, wide / wide_count, smoothstep(0.5, 0.85, wide_count / 25.0));
	float count_in_ramp = texelFetch(pix_ramps, ivec2(0, ramp), 0).a;
	int swatch = int(clamp(floor(lit * count_in_ramp), 0.0, count_in_ramp - 1.0));
	vec3 painted = texelFetch(pix_ramps, ivec2(swatch, ramp), 0).rgb;
	// Preserve the raster haze and transparent contribution over the owner.
	return clamp(rgb + painted - pix_attr(id, 2).rgb, 0.0, 1.0);
}

int pix_ink_edge(ivec2 cell, ivec2 size) {
	int id = pix_id(cell);
	if (id < 1) return 0;
	vec4 a = pix_attr(id, 0), b = pix_attr(id, 1);
	vec3 normal = vec3(a.zw, b.x);
	if (dot(normal, pix_ink_light) >= pix_ink_thresholds.x) return 0;
	float label = pix_attr(id, 2).a;
	int code = int(abs(label)) - 1;
	float gap = pix_ink_thresholds.y;
	bool boundary = false, crease = false;
	ivec2 steps[4] = ivec2[4](ivec2(-1, 0), ivec2(1, 0), ivec2(0, -1), ivec2(0, 1));
	for (int j = 0; j < 4; j++) {
		ivec2 q = cell + steps[j];
		if (any(lessThan(q, ivec2(0))) || any(greaterThanEqual(q, size))) return 0;
		int other = pix_id(q);
		if (other < 1) return 0; // Silhouettes are drawn by the native line pass.
		if (other == id) continue;
		vec4 c = pix_attr(other, 0), d = pix_attr(other, 1);
		int neighbor_code = int(abs(pix_attr(other, 2).a)) - 1;
		float dz = dot(b.yzw - d.yzw, pix_back);
		bool order = dz >= -gap && (j == 1 || j == 3);
		if (code != neighbor_code) {
			if (code % 1024 != neighbor_code % 1024 && (dz > gap || order)) boundary = true;
		} else if (label > 0.0 && (dz > gap || (order && dot(normal, vec3(c.zw, d.x)) < pix_ink_thresholds.z))) {
			crease = true;
		}
	}
	return boundary ? 2 : (crease ? 1 : 0);
}
