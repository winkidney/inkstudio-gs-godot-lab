#[compute]
#version 450
layout(local_size_x = 128) in;

// Ink's back-to-front gls recurrence. Compact around the live glass footprint, then sort
// those rows by view depth. Each tile stores a bit per sorted row, without an overlap cap.
layout(set = 0, binding = 0, std430) readonly buffer SceneRows { float splats[]; };
struct Projection {
	vec4 center; // art-grid x/y (top down), axial depth, density
	vec4 ellipse; // inverse covariance xx / xy / yy, packed coverage flags
	ivec4 bounds; // inclusive tile bounds, -1 if unused
};
layout(set = 0, binding = 1, std430) buffer Projections { Projection projected[]; };
layout(set = 0, binding = 2, std430) buffer SortRows { uint count; uvec2 keys[]; };
layout(set = 0, binding = 3, std430) buffer TileBits { uint tiles[]; };
layout(set = 0, binding = 4, std430) readonly buffer Skeleton { vec4 bones[]; };
layout(set = 0, binding = 5, r32f) uniform writeonly image2D thickness_image;
layout(push_constant, std430) uniform Params {
	vec4 right; // world-to-view rows, with eye translation in w
	vec4 down;
	vec4 forward;
	vec4 lens; // art grid width/height, focal length in art pixels, skinning time (-1 for rest)
	uvec4 stage; // operation, bitonic merge size, bitonic pair distance, tile size
	uvec4 shape; // total splats, number of static splats, horizontal tiles, vertical tiles
} params;

const uint PROJECT = 0;
const uint COMPACT = 1;
const uint SORT_BLOCK = 2;
const uint SORT_CROSS = 3;
const uint SORT_FINISH = 4;
const uint BIN = 5;
const uint RESOLVE = 6;
const uint SORT_SIZE = 1024;
const float MIN_ALPHA = 0.004;
const uvec2 END_KEY = uvec2(0xffffffffu);
shared uvec2 block_keys[SORT_SIZE];

vec3 bone_at(uint at, vec3 p) {
	vec4 point = vec4(p, 1.0);
	return vec3(dot(bones[at], point), dot(bones[at + 1], point), dot(bones[at + 2], point));
}

void project_row(uint index) {
	projected[index].bounds = ivec4(-1);
	uint row = index * 17u;
	float density = splats[row + 3];
	uint kind = uint(splats[row + 13] + 0.5);
	uint flags = kind / 1000u;
	bool glass = (flags & 1u) != 0u;
	if (!glass && (density < 1.0 || (flags & 4u) != 0u)) return;
	vec3 point = vec3(splats[row], splats[row + 1], splats[row + 2]);
	float c00 = splats[row + 7], c01 = splats[row + 8], c02 = splats[row + 9];
	float c11 = splats[row + 10], c12 = splats[row + 11], c22 = splats[row + 12];
	mat3 cov = mat3(c00,c01,c02,c01,c11,c12,c02,c12,c22);
	if (index >= params.shape.y && params.lens.w >= 0.0) {
		uint a = uint(splats[row + 14] + 0.5) * 3u, b = uint(splats[row + 15] + 0.5) * 3u;
		point = mix(bone_at(a, point), bone_at(b, point), splats[row + 16]);
		if (kind % 50u == 13u) {
			float motion = params.lens.w * 1.9 + 1.0;
			point += vec3(0.022 * sin(motion + point.y * 1.3 + point.z * 0.9),
				0.0132 * sin(motion * 1.3 + point.x * 1.1), 0.0);
		}
		mat3 rot = transpose(mat3(bones[a].xyz, bones[a + 1].xyz, bones[a + 2].xyz));
		cov = rot * cov * transpose(rot);
	}
	vec4 p = vec4(point, 1.0);
	vec2 xy = vec2(dot(p, params.right), dot(p, params.down));
	float d = dot(p, params.forward);
	if (d <= 0.05) return;
	// Ink's Jacobian clamps the projected position for covariance, not for the center.
	vec2 clamped = clamp(xy / d, -0.65 * params.lens.xy / params.lens.z, 0.65 * params.lens.xy / params.lens.z);
	float scale = params.lens.z / d;
	vec3 j0 = scale * (params.right.xyz - clamped.x * params.forward.xyz);
	vec3 j1 = scale * (params.down.xyz - clamped.y * params.forward.xyz);
	float v = (flags & 2u) != 0u ? 0.25 : 0.15;
	float a = dot(j0, cov * j0) + v, b = dot(j0, cov * j1), c = dot(j1, cov * j1) + v;
	float determinant = a * c - b * b;
	if (determinant <= 0.0) return;
	vec2 center = 0.5 * params.lens.xy + scale * xy;
	vec2 radii = 3.0 * sqrt(vec2(a, c));
	if (any(lessThan(center + radii, vec2(0.0))) || any(greaterThanEqual(center - radii, params.lens.xy))) return;
	float tile_size = float(params.stage.w);
	ivec2 lo = max(ivec2(0), ivec2(floor((center - radii) / tile_size)));
	ivec2 hi = min(ivec2(params.shape.zw) - 1, ivec2(floor((center + radii) / tile_size)));
	projected[index] = Projection(vec4(center, d, density),
		vec4(vec3(c, -b, a) / determinant, float(flags)), ivec4(lo, hi));
	if (glass) {
		for (int y = lo.y; y <= hi.y; y++)
		for (int x = lo.x; x <= hi.x; x++)
			atomicOr(tiles[uint(y) * params.shape.z + uint(x)], 1u);
	}
}

void compact_row(uint index) {
	Projection row = projected[index];
	if (row.bounds.x < 0) return;
	for (int y = row.bounds.y; y <= row.bounds.w; y++)
	for (int x = row.bounds.x; x <= row.bounds.z; x++) {
		if (tiles[uint(y) * params.shape.z + uint(x)] == 0u) continue;
		// Ascending key = descending positive depth; keep equal depths deterministic.
		keys[atomicAdd(count, 1u)] = uvec2(~floatBitsToUint(row.center.z), index);
		return;
	}
}

uint rounded_count() {
	return count <= 1u ? 1u : 2u << findMSB(count - 1u);
}

bool greater_key(uvec2 a, uvec2 b) {
	return a.x > b.x || (a.x == b.x && a.y > b.y);
}

void sort_block(bool first) {
	uint base = gl_WorkGroupID.x * SORT_SIZE, lid = gl_LocalInvocationID.x;
	uint padded = rounded_count();
	if (base >= padded || count == 0u || (!first && params.stage.y > padded)) return;
	for (uint i = lid; i < SORT_SIZE; i += gl_WorkGroupSize.x) {
		uint end = first ? count : padded;
		block_keys[i] = base + i < end ? keys[base + i] : END_KEY;
	}
	barrier();
	uint start = first ? 2u : params.stage.y, last = first ? SORT_SIZE : params.stage.y;
	for (uint k = start; k <= last; k <<= 1u) {
		for (uint j = first ? k >> 1u : SORT_SIZE >> 1u; j > 0u; j >>= 1u) {
			for (uint i = lid; i < SORT_SIZE / 2u; i += gl_WorkGroupSize.x) {
				uint x = (i / j) * (2u * j) + i % j, y = x + j;
				uvec2 a = block_keys[x], b = block_keys[y];
				bool increasing = ((base + x) & k) == 0u;
				if (increasing ? greater_key(a, b) : greater_key(b, a)) {
					block_keys[x] = b;
					block_keys[y] = a;
				}
			}
			barrier();
		}
	}
	for (uint i = lid; i < SORT_SIZE && base + i < padded; i += gl_WorkGroupSize.x)
		keys[base + i] = block_keys[i];
}

void sort_cross(uint pair) {
	uint k = params.stage.y, j = params.stage.z, padded = rounded_count();
	if (k > padded || pair >= padded / 2u) return;
	uint x = (pair / j) * (2u * j) + pair % j, y = x + j;
	uvec2 a = keys[x], b = keys[y];
	bool increasing = (x & k) == 0u;
	if (increasing ? greater_key(a, b) : greater_key(b, a)) {
		keys[x] = b;
		keys[y] = a;
	}
}

uint words_per_tile() {
	return (params.shape.x + 31u) >> 5u;
}

uint tile_base(uint tile) {
	return params.shape.z * params.shape.w + tile * words_per_tile();
}

void bin_rank(uint rank) {
	ivec4 span = projected[keys[rank].y].bounds;
	for (int y = span.y; y <= span.w; y++)
	for (int x = span.x; x <= span.z; x++) {
		uint tile = uint(y) * params.shape.z + uint(x);
		if (tiles[tile] != 0u)
			atomicOr(tiles[tile_base(tile) + (rank >> 5u)], 1u << (rank & 31u));
	}
}

void resolve_tile(uint tile) {
	uint size = params.stage.w;
	uvec2 origin = uvec2(tile % params.shape.z, tile / params.shape.z) * size;
	uint base = tile_base(tile), words = tiles[tile] != 0u ? (count + 31u) >> 5u : 0u;
	for (uint i = gl_LocalInvocationID.x; i < size * size; i += gl_WorkGroupSize.x) {
		uvec2 pixel = origin + uvec2(i % size, i / size);
		if (any(greaterThanEqual(pixel, uvec2(params.lens.xy)))) continue;
		vec2 sample_point = vec2(pixel) + vec2(0.5);
		float gls = 0.0;
		for (uint j = 0; j < words; j++) {
			uint bits = tiles[base + j];
			while (bits != 0u) {
				uint rank = j * 32u + uint(findLSB(bits));
				bits &= bits - 1u;
				Projection row = projected[keys[rank].y];
				vec2 d = sample_point - row.center.xy;
				float q = row.ellipse.x * d.x * d.x + row.ellipse.z * d.y * d.y + 2.0 * row.ellipse.y * d.x * d.y;
				if (q > 9.0) continue;
				float g = row.center.w * exp(-0.5 * q);
				uint flags = uint(row.ellipse.w);
				if ((flags & 1u) != 0u) {
					if (g >= MIN_ALPHA) gls = min(1.0, gls + 0.5 * min(0.99, g));
				} else {
					float a = (flags & 2u) != 0u ? smoothstep(0.16, 0.30, g) : 0.99 * smoothstep(0.38, 0.62, g);
					if (a >= MIN_ALPHA) gls *= 1.0 - a;
				}
			}
		}
		imageStore(thickness_image, ivec2(pixel), vec4(gls, 0.0, 0.0, 1.0));
	}
}

void main() {
	uint i = gl_GlobalInvocationID.x;
	switch (params.stage.x) {
		case PROJECT: if (i < params.shape.x) project_row(i); break;
		case COMPACT: if (i < params.shape.x) compact_row(i); break;
		case SORT_BLOCK: sort_block(true); break;
		case SORT_CROSS: sort_cross(i); break;
		case SORT_FINISH: sort_block(false); break;
		case BIN: if (i < count) bin_rank(i); break;
		case RESOLVE: resolve_tile(gl_WorkGroupID.x); break;
	}
}
