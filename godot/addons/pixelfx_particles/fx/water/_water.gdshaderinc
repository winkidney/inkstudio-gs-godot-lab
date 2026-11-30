// Shared by the water shaders (fx/water/_*.gdshader): the water ramp as a uniform (deep to white, the original's
// WATER), value noise like the original's (smooth, in -1..1, seeded) and a tileable version for fields that must
// repeat over the loop. Coordinates are px from a shape's centre, pixel centres at .5 as in the original.
// (no source_color hint: shape() hands colour arrays over as PackedVector4Array, which a hinted array drops)
uniform vec4 pal[8];

// Godot 4.7.2 can confuse noise locals with same-name effect uniforms.
float w_hash(float pfx_water_i, float pfx_water_s) {
	return fract(sin(pfx_water_i * 127.1 + pfx_water_s * 311.7 + 0.5) * 43758.5453);
}

float w_hash2(vec2 pfx_water_i, float pfx_water_s) {
	return fract(sin(dot(pfx_water_i, vec2(127.1, 311.7)) + pfx_water_s * 74.7 + 0.5) * 43758.5453);
}

// smooth 1D value noise in -1..1
float w_noise(float pfx_water_x, float pfx_water_s) {
	float pfx_water_i = floor(pfx_water_x);
	float pfx_water_f = pfx_water_x - pfx_water_i;
	float pfx_water_u = pfx_water_f * pfx_water_f * (3.0 - 2.0 * pfx_water_f);
	return mix(w_hash(pfx_water_i, pfx_water_s), w_hash(pfx_water_i + 1.0, pfx_water_s), pfx_water_u) * 2.0 - 1.0;
}

// smooth 2D value noise in -1..1; px: the lattice repeats every px cells across (0: never)
float w_noise2p(vec2 pfx_water_p, float pfx_water_s, float pfx_water_px) {
	vec2 pfx_water_i = floor(pfx_water_p);
	vec2 pfx_water_f = pfx_water_p - pfx_water_i;
	vec2 pfx_water_u = pfx_water_f * pfx_water_f * (3.0 - 2.0 * pfx_water_f);
	vec2 pfx_water_i1 = pfx_water_i + 1.0;
	if (pfx_water_px > 0.0) {
		pfx_water_i.x = mod(pfx_water_i.x, pfx_water_px);
		pfx_water_i1.x = mod(pfx_water_i1.x, pfx_water_px);
	}
	float pfx_water_a = w_hash2(vec2(pfx_water_i.x, pfx_water_i.y), pfx_water_s);
	float pfx_water_b = w_hash2(vec2(pfx_water_i1.x, pfx_water_i.y), pfx_water_s);
	float pfx_water_c = w_hash2(vec2(pfx_water_i.x, pfx_water_i1.y), pfx_water_s);
	float pfx_water_d = w_hash2(vec2(pfx_water_i1.x, pfx_water_i1.y), pfx_water_s);
	return mix(mix(pfx_water_a, pfx_water_b, pfx_water_u.x), mix(pfx_water_c, pfx_water_d, pfx_water_u.x), pfx_water_u.y) * 2.0 - 1.0;
}

float w_noise2(vec2 pfx_water_p, float pfx_water_s) {
	return w_noise2p(pfx_water_p, pfx_water_s, 0.0);
}

// the ramp step for u in 0..1 (no blending: pixel art picks a colour)
vec4 w_at(float pfx_water_u) {
	return pal[clamp(int(floor(pfx_water_u * 8.0)), 0, 7)];
}

// the original's rand(a, b[, c]): its integer hash, exactly (uint arithmetic wraps as Math.imul does)
uint w_mix(uint pfx_water_h, int pfx_water_n) {
	pfx_water_h = (pfx_water_h ^ uint(pfx_water_n)) * 0x85ebca6bu;
	pfx_water_h ^= pfx_water_h >> 13u;
	pfx_water_h *= 0xc2b2ae35u;
	pfx_water_h ^= pfx_water_h >> 16u;
	return pfx_water_h;
}

float js_rand2(int pfx_water_a, int pfx_water_b) {
	return float(w_mix(w_mix(0x9e3779b9u, pfx_water_a), pfx_water_b)) / 4294967296.0;
}

float js_rand3(int pfx_water_a, int pfx_water_b, int pfx_water_c) {
	return float(w_mix(w_mix(w_mix(0x9e3779b9u, pfx_water_a), pfx_water_b), pfx_water_c)) / 4294967296.0;
}

// the original's noise(x, seed) and noise2(x, y, seed), exactly
float js_noise(float pfx_water_x, int pfx_water_s) {
	float pfx_water_i = floor(pfx_water_x);
	float pfx_water_f = pfx_water_x - pfx_water_i;
	float pfx_water_u = pfx_water_f * pfx_water_f * (3.0 - 2.0 * pfx_water_f);
	return mix(js_rand2(int(pfx_water_i), pfx_water_s), js_rand2(int(pfx_water_i) + 1, pfx_water_s), pfx_water_u) * 2.0 - 1.0;
}

float js_noise2(vec2 pfx_water_p, int pfx_water_s) {
	vec2 pfx_water_i = floor(pfx_water_p);
	vec2 pfx_water_f = pfx_water_p - pfx_water_i;
	vec2 pfx_water_u = pfx_water_f * pfx_water_f * (3.0 - 2.0 * pfx_water_f);
	int pfx_water_ix = int(pfx_water_i.x);
	int pfx_water_iy = int(pfx_water_i.y);
	float pfx_water_a = js_rand3(pfx_water_ix, pfx_water_iy, pfx_water_s);
	float pfx_water_b = js_rand3(pfx_water_ix + 1, pfx_water_iy, pfx_water_s);
	float pfx_water_c = js_rand3(pfx_water_ix, pfx_water_iy + 1, pfx_water_s);
	float pfx_water_d = js_rand3(pfx_water_ix + 1, pfx_water_iy + 1, pfx_water_s);
	return mix(mix(pfx_water_a, pfx_water_b, pfx_water_u.x), mix(pfx_water_c, pfx_water_d, pfx_water_u.x), pfx_water_u.y) * 2.0 - 1.0;
}

// the original's tileNoise(x, y, px, py, seed): value noise whose lattice repeats every px cells across and py down
// (0: no repeat), exactly
float js_tile(float pfx_water_x, float pfx_water_y, float pfx_water_px, float pfx_water_py, int pfx_water_s) {
	float pfx_water_ix = floor(pfx_water_x);
	float pfx_water_iy = floor(pfx_water_y);
	float pfx_water_fx = pfx_water_x - pfx_water_ix;
	float pfx_water_fy = pfx_water_y - pfx_water_iy;
	float pfx_water_ux = pfx_water_fx * pfx_water_fx * (3.0 - 2.0 * pfx_water_fx);
	float pfx_water_uy = pfx_water_fy * pfx_water_fy * (3.0 - 2.0 * pfx_water_fy);
	float pfx_water_x0 = pfx_water_px > 0.0 ? mod(pfx_water_ix, pfx_water_px) : pfx_water_ix;
	float pfx_water_x1 = pfx_water_px > 0.0 ? mod(pfx_water_ix + 1.0, pfx_water_px) : pfx_water_ix + 1.0;
	float pfx_water_y0 = pfx_water_py > 0.0 ? mod(pfx_water_iy, pfx_water_py) : pfx_water_iy;
	float pfx_water_y1 = pfx_water_py > 0.0 ? mod(pfx_water_iy + 1.0, pfx_water_py) : pfx_water_iy + 1.0;
	float pfx_water_a = js_rand3(int(pfx_water_x0), int(pfx_water_y0), pfx_water_s);
	float pfx_water_b = js_rand3(int(pfx_water_x1), int(pfx_water_y0), pfx_water_s);
	float pfx_water_c = js_rand3(int(pfx_water_x0), int(pfx_water_y1), pfx_water_s);
	float pfx_water_d = js_rand3(int(pfx_water_x1), int(pfx_water_y1), pfx_water_s);
	return mix(mix(pfx_water_a, pfx_water_b, pfx_water_ux), mix(pfx_water_c, pfx_water_d, pfx_water_ux), pfx_water_uy) * 2.0 - 1.0;
}
