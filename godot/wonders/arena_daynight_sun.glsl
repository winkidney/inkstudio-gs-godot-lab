#[compute]
#version 450

// W01 director variant of wonder_sun.glsl. Retain the original CAD traversal
// and sun shaping, then add the four independently occluded receiver fields.

layout(local_size_x = 128, local_size_y = 1, local_size_z = 1) in;
layout(set = 0, binding = 0, std430) restrict readonly buffer Surfaces { vec4 surf[]; };
layout(set = 0, binding = 1, std430) restrict readonly buffer Nodes { vec4 node[]; };
layout(set = 0, binding = 2, std430) restrict readonly buffer Triangles { vec4 tri[]; };
layout(rgba8, set = 0, binding = 3) restrict uniform writeonly image2D colors;
// W holds the row count. A negative count switches off the direct light for a QA capture.
layout(set = 0, binding = 4, std430) restrict readonly buffer Torches { uint torch_mask[]; };
layout(push_constant, std430) uniform Params { vec4 solar; vec4 lighting; vec4 torch_gain; };
const float EPS = 0.002;
const float LIMIT = 40.0;
const int WIDTH = 512;

bool hit_triangle(int j, vec3 o, vec3 d) {
	vec3 e1 = tri[j + 1].xyz, e2 = tri[j + 2].xyz;
	vec3 p = cross(d, e2);
	float det = dot(e1, p);
	if (abs(det) < 1e-8) return false;
	vec3 s = o - tri[j].xyz;
	float u = dot(s, p) / det;
	if (u < 0.0 || u > 1.0) return false;
	vec3 q = cross(s, e1);
	float v = dot(d, q) / det;
	if (v < 0.0 || u + v > 1.0) return false;
	float distance = dot(e2, q) / det;
	return distance > .0001 && distance <= LIMIT;
}

bool occluded(vec3 o, vec3 d) {
	vec3 recip = mix(vec3(1.0), vec3(-1.0), lessThan(d, vec3(0.0))) / max(abs(d), vec3(1e-7));
	int stack[32];
	stack[0] = 0;
	int sp = 1;
	while (sp > 0) {
		int i = 2 * stack[--sp];
		vec4 a = node[i], b = node[i + 1];
		vec3 v = (a.xyz - o) * recip, w = (b.xyz - o) * recip;
		vec3 lo = min(v, w), hi = max(v, w);
		float enter = max(max(lo.x, lo.y), max(lo.z, .0001));
		float leave = min(min(hi.x, hi.y), min(hi.z, LIMIT));
		if (leave < enter) continue;
		int first = int(a.w), other = int(b.w);
		if (first < 0) {
			stack[sp++] = other;
			stack[sp++] = -first - 1;
		} else {
			for (int t = first * 3; t < (first + other) * 3; t += 3) {
				if (hit_triangle(t, o, d)) return true;
			}
		}
	}
	return false;
}

void main() {
	uint row = gl_GlobalInvocationID.x;
	if (row >= uint(abs(solar.w))) return;
	vec4 p = surf[row * 2];
	vec3 n = surf[row * 2 + 1].xyz;
	vec3 s = solar.xyz;
	float lambert = max(0.0, dot(n, s));
	if (solar.w < 0.0 || lighting.y <= 0.0 || (lambert > 0.0 && occluded(p.xyz + n * EPS, s))) lambert = 0.0;
	lambert *= lighting.y;
	uint rgb = uint(p.w);
	vec3 c = vec3(rgb & 255u, rgb >> 8u & 255u, rgb >> 16u & 255u);
	vec3 ambient_sky = (vec3(.49, .47, .56) + vec3(.13) * max(0.0, n.y)) * lighting.x;
	vec3 shade = ambient_sky + vec3(.91, .72, .50) * lambert;
	if (dot(torch_gain, torch_gain) > 0.0) {
		vec4 weights = unpackUnorm4x8(torch_mask[row]);
		shade += vec3(1.55, .86, .38) * min(dot(weights, torch_gain), 1.0);
	}
	vec3 lit = min(vec3(255.0), floor(c * shade + .5)) / 255.0;
	imageStore(colors, ivec2(int(row) % WIDTH, int(row) / WIDTH), vec4(lit, 1.0));
}
