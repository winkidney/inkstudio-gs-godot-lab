#[compute]
#version 450

// Ink Studio (c) 2026 siliconjungle, MIT. Port of src/kit/kd-mpm.js for stuff.
// The scene's particle-to-grid, node solve, and grid-to-particle phases run in
// order at the authored CFL step. Each stage completes before the next reads it.
layout(local_size_x = 128) in;

const ivec3 SIZE = ivec3(69, 27, 33);
const vec3 LO = vec3(-8.5, -0.5, -4.0);
const float CELL = 0.25;
const float D4 = 64.0;
const float MASS = 0.001953125; // Stuff: volume = cell^3/8, density = 1.
const uint NODES = 69u * 27u * 33u;
const uint STRIDE = 20u;
const int DEAD = 255;
const float MU[4] = float[4](70.0, 160.0, 110.0, 0.0);
const float LAMBDA[4] = float[4](140.0, 220.0, 240.0, 260.0);
const float VISCOSITY[4] = float[4](50.0, 2.0, 0.0, 0.4);
const float GRIP[4] = float[4](0.3, 0.6, 0.9, 0.05);

struct Particle {
    vec4 center; // xyz position and material kind
    vec4 speed;
    mat3 affine;
    mat3 strain;
    mat3 deform;
};

layout(set = 0, binding = 0, std430) buffer Particles { Particle particles[]; };
// Each grid node stores mass, mass-weighted grip, and xyz momentum in float32
// bit patterns. A CAS loop needs only core storage-buffer atomics on Vulkan.
layout(set = 0, binding = 1, std430) buffer Grid { uint grid[]; };
layout(set = 0, binding = 2, std430) readonly buffer Solids { vec4 solid[]; };
layout(set = 0, binding = 3, std430) readonly buffer RestRows { float base_rows[]; };
layout(set = 0, binding = 4, std430) readonly buffer Materials { int kinds[]; };
layout(set = 0, binding = 5, std430) buffer Output {
    uint awake;
    uint still_steps;
    uint max_speed_sq;
    uint affected;
    float rows[]; // resident render rows, then a removal flag per source row
};

layout(push_constant, std430) uniform Params {
    vec4 point;  // ball/poke center, radius
    vec4 motion; // ball velocity or poke impulse
    float step;
    uint stage;
    uint count;
    int material;
} params;

bool in_grid(ivec3 c) {
    return all(greaterThanEqual(c, ivec3(0))) && all(lessThan(c, SIZE));
}

uint node_index(ivec3 c) {
    return uint(c.x + SIZE.x * (c.y + SIZE.y * c.z));
}

ivec3 node_coord(uint id) {
    return ivec3(int(id) % SIZE.x, (int(id) / SIZE.x) % SIZE.y, int(id) / (SIZE.x * SIZE.y));
}

void add_grid(uint index, float value) {
    uint old = atomicAdd(grid[index], 0u);
    for (;;) {
        uint next_bits = floatBitsToUint(uintBitsToFloat(old) + value);
        uint found = atomicCompSwap(grid[index], old, next_bits);
        if (found == old) return;
        old = found;
    }
}

float on_grid(uint index) { return uintBitsToFloat(grid[index]); }

mat3 weights(vec3 f) {
    vec3 a = vec3(1.5) - f;
    vec3 b = f - vec3(1.0);
    vec3 c = f - vec3(0.5);
    return mat3(0.5 * a * a, vec3(0.75) - b * b, 0.5 * c * c);
}

float det_sym(mat3 m) {
    float a = m[0][0], b = m[1][0], c = m[2][0];
    float d = m[1][1], e = m[2][1], f = m[2][2];
    return a * (d * f - e * e) - b * (b * f - e * c) + c * (b * e - d * c);
}

mat3 make_sym(mat3 m) {
    m[0][1] = m[1][0];
    m[0][2] = m[2][0];
    m[1][2] = m[2][1];
    return m;
}

void reset_particle(uint p) {
    uint at = STRIDE * p;
    particles[p].center = vec4(base_rows[at + 3u], base_rows[at + 7u], base_rows[at + 11u], kinds[p]);
    particles[p].speed = vec4(0.0);
    particles[p].affine = mat3(0.0);
    particles[p].strain = mat3(1.0);
    particles[p].deform = mat3(1.0);
}

void scatter_particle(uint p) {
    int kind = int(particles[p].center.w);
    if (kind == DEAD) return;
    vec3 g = (particles[p].center.xyz - LO) / CELL;
    ivec3 base = ivec3(floor(g - vec3(0.5)));
    vec3 f = g - vec3(base);
    mat3 w = weights(f);
    mat3 b = particles[p].strain;
    float j = sqrt(max(det_sym(b), 1e-6));
    float pressure = LAMBDA[kind] * log(j);
    mat3 stress = MU[kind] * (b - mat3(1.0)) + mat3(pressure);
    if (kind == 3) stress = mat3(j < 1.0 ? pressure : 0.0);
    mat3 a = MASS * particles[p].affine - (params.step * MASS * D4) * stress;
    vec3 momentum = MASS * particles[p].speed.xyz;
    for (int z = 0; z < 3; ++z)
    for (int y = 0; y < 3; ++y)
    for (int x = 0; x < 3; ++x) {
        ivec3 off = ivec3(x, y, z);
        ivec3 c = base + off;
        if (!in_grid(c)) continue;
        float weight = w[x].x * (w[y].y * w[z].z);
        if (weight == 0.0) continue;
        vec3 impulse = weight * (momentum + a * ((vec3(off) - f) * CELL));
        uint i = node_index(c) * 5u;
        add_grid(i, weight * MASS);
        add_grid(i + 1u, weight * (MASS * GRIP[kind]));
        add_grid(i + 2u, impulse.x);
        add_grid(i + 3u, impulse.y);
        add_grid(i + 4u, impulse.z);
    }
}

void solve_node(uint id) {
    uint i = id * 5u;
    float m = on_grid(i);
    if (m <= 1e-12) return;
    ivec3 c = node_coord(id);
    vec3 point = LO + vec3(c) * CELL;
    float hold = 1.0 - on_grid(i + 1u) / m;
    vec3 v = vec3(on_grid(i + 2u), on_grid(i + 3u), on_grid(i + 4u)) / m;
    v.y -= 9.8 * params.step;
    v *= max(0.0, 1.0 - 0.4 * params.step);
    if (point.y <= 1e-6 && v.y < 0.0) v = vec3(v.x * hold, 0.0, v.z * hold);
    if (solid[id].w != 0.0) {
        vec3 n = solid[id].xyz;
        float vn = dot(v, n);
        if (vn < 0.0) v = (v - vn * n) * hold;
    }
    vec3 rel = point - params.point.xyz;
    if (length(rel) < params.point.w) {
        // Ink samples the moving sphere SDF at +/- half a cell, not its analytic normal.
        const float E = 0.5 * CELL;
        const vec3 EX = vec3(E, 0.0, 0.0), EY = vec3(0.0, E, 0.0), EZ = vec3(0.0, 0.0, E);
        vec3 n = vec3(length(rel + EX) - length(rel - EX),
                      length(rel + EY) - length(rel - EY),
                      length(rel + EZ) - length(rel - EZ));
        float len = length(n);
        if (len > 0.0) n /= len;
        vec3 relative_v = v - params.motion.xyz;
        float vn = dot(relative_v, n);
        if (vn < 0.0) v = (relative_v - vn * n) * hold + params.motion.xyz;
    }
    if ((c.x < 2 && v.x < 0.0) || (c.x > SIZE.x - 3 && v.x > 0.0)) v.x = 0.0;
    if ((c.y < 2 && v.y < 0.0) || (c.y > SIZE.y - 3 && v.y > 0.0)) v.y = 0.0;
    if ((c.z < 2 && v.z < 0.0) || (c.z > SIZE.z - 3 && v.z > 0.0)) v.z = 0.0;
    grid[i + 2u] = floatBitsToUint(v.x);
    grid[i + 3u] = floatBitsToUint(v.y);
    grid[i + 4u] = floatBitsToUint(v.z);
}

mat3 project_strain(mat3 strain, int kind) {
    float det = det_sym(strain);
    float tr = strain[0][0] + strain[1][1] + strain[2][2];
    if (kind == 0) return (!(det > 0.02) || tr > 40.0) ? mat3(1.0) : strain;
    float j = sqrt(max(det, 1e-6));
    if (kind == 3) return mat3(pow(clamp(j, 0.55, 1.0), 2.0 / 3.0));
    if (kind == 2 && j >= 1.0) return mat3(1.0);
    float j23 = pow(j, 2.0 / 3.0);
    mat3 isotropic = mat3(tr / (3.0 * j23));
    mat3 shear = strain / j23 - isotropic;
    float s = MU[kind] * sqrt(dot(shear[0], shear[0]) + dot(shear[1], shear[1]) + dot(shear[2], shear[2]));
    float limit = kind == 1 ? 14.0 : max(0.0, -LAMBDA[kind] * log(j)) * 1.6;
    if (s > limit) return (shear * (limit / s) + isotropic) * j23;
    return strain;
}

void gather_particle(uint p) {
    int kind = int(particles[p].center.w);
    if (kind == DEAD) return;
    vec3 position = particles[p].center.xyz;
    vec3 g = (position - LO) / CELL;
    ivec3 base = ivec3(floor(g - vec3(0.5)));
    vec3 f = g - vec3(base);
    mat3 w = weights(f);
    vec3 v = vec3(0.0);
    mat3 affine = mat3(0.0);
    for (int z = 0; z < 3; ++z)
    for (int y = 0; y < 3; ++y)
    for (int x = 0; x < 3; ++x) {
        ivec3 off = ivec3(x, y, z);
        ivec3 c = base + off;
        if (!in_grid(c)) continue;
        float weight = w[x].x * (w[y].y * w[z].z);
        uint i = node_index(c) * 5u;
        vec3 u = weight * vec3(on_grid(i + 2u), on_grid(i + 3u), on_grid(i + 4u));
        v += u;
        affine += outerProduct(u, (vec3(off) - f) * CELL);
    }
    affine *= D4;
    float k = max(0.3, 1.0 - VISCOSITY[kind] * params.step);
    if (VISCOSITY[kind] > 0.0) {
        mat3 a_t = transpose(affine);
        affine = (affine + a_t) * (0.5 * k) + (affine - a_t) * 0.5;
    }
    particles[p].speed.xyz = v;
    particles[p].affine = affine;
    atomicMax(max_speed_sq, floatBitsToUint(dot(v, v)));
    vec3 hi = LO + (vec3(SIZE) - 3.0) * CELL;
    particles[p].center.xyz = clamp(position + v * params.step, LO + 2.0 * CELL, hi);
    mat3 move = mat3(1.0) + params.step * affine;
    mat3 strain = make_sym(move * particles[p].strain * transpose(move));
    particles[p].strain = project_strain(strain, kind);
    if (kind < 2) {
        mat3 f_next = move * particles[p].deform;
        float norm_sq = dot(f_next[0], f_next[0]) + dot(f_next[1], f_next[1]) + dot(f_next[2], f_next[2]);
        particles[p].deform = f_next * (norm_sq > 9.0 ? sqrt(9.0 / norm_sq) : 1.0);
    }
}

void write_row(uint p) {
    int kind = int(particles[p].center.w);
    if (kind == DEAD) return;
    uint at = p * STRIDE;
    vec3 pos = particles[p].center.xyz;
    rows[at + 3u] = pos.x;
    rows[at + 7u] = pos.y;
    rows[at + 11u] = pos.z;
    if (kind >= 2) return;
    mat3 base_cov = mat3(base_rows[at], base_rows[at + 1u], base_rows[at + 2u],
                         base_rows[at + 1u], base_rows[at + 5u], base_rows[at + 6u],
                         base_rows[at + 2u], base_rows[at + 6u], base_rows[at + 10u]);
    mat3 f = particles[p].deform;
    mat3 cov = make_sym(f * base_cov * transpose(f));
    for (uint y = 0u; y < 3u; ++y)
    for (uint x = 0u; x < 3u; ++x) rows[at + 4u * y + x] = cov[x][y];
}

void poke_particle(uint p) {
    int kind = int(particles[p].center.w);
    if (kind == DEAD) return;
    float d = distance(particles[p].center.xyz, params.point.xyz);
    if (d > params.point.w) return;
    if (params.material == 1 || params.material == 2) {
        if (kind != params.material) return;
        particles[p].center.w = float(DEAD);
        rows[STRIDE * p + 15u] = 0.0;
        rows[STRIDE * params.count + p] = 1.0;
    } else {
        particles[p].speed.xyz += params.motion.xyz * (1.0 - d / params.point.w);
    }
    atomicAdd(affected, 1u);
}

void main() {
    uint id = gl_GlobalInvocationID.x;
    switch (params.stage) {
        case 0u:
            if (id < params.count) reset_particle(id);
            if (id == 0u) awake = 1u;
            break;
        case 1u:
            if (id < NODES) for (uint k = 0u; k < 5u; ++k) grid[id * 5u + k] = 0u;
            if (id == 0u) max_speed_sq = 0u;
            break;
        case 2u: if (id < params.count) scatter_particle(id); break;
        case 3u: if (id < NODES) solve_node(id); break;
        case 4u: if (id < params.count) gather_particle(id); break;
        case 5u:
            if (id == 0u) {
                still_steps = uintBitsToFloat(max_speed_sq) < 0.005 ? still_steps + 1u : 0u;
                if (still_steps > 90u) awake = 0u;
            }
            break;
        case 6u:
            if (id < params.count && still_steps > 90u) {
                particles[id].speed = vec4(0.0);
                particles[id].affine = mat3(0.0);
            }
            break;
        case 7u: if (id < params.count) write_row(id); break;
        case 8u: if (id == 0u) affected = 0u; break;
        case 9u: if (id < params.count) poke_particle(id); break;
        case 10u:
            if (id == 0u && affected > 0u) {
                awake = 1u;
                still_steps = 0u;
            }
            break;
    }
}
