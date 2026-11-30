#[compute]
#version 450
// Ink Studio k6-voxels fire/frost rules, ported from the pinned MIT source.
// The linked rules inside one sparse step are ordered. Only this invocation
// advances the queues so a neighbor insertion consumes the same random draws
// and starts propagating on the same next step as Ink's ordered Sets.
layout(local_size_x = 1, local_size_y = 1, local_size_z = 1) in;

layout(set = 0, binding = 0, std430) readonly buffer Fixed { int fixed_data[]; };
layout(set = 0, binding = 1, std430) buffer State { int state[]; };
layout(set = 0, binding = 2, std430) readonly buffer Brushes { int brushes[]; };
layout(set = 0, binding = 3, std430) buffer Changes { int changes[]; };

layout(push_constant, std430) uniform Work {
	ivec4 grid; // dimensions and cell count
	ivec4 run;  // fire, frost, pre-update brush count, post-update brush count
} job;

// Endianness and offsets match burn_compute.gd, not the scene's draw format.
const int HEADER = 8;
const int FUEL = 0, HEAT = 1, BURNT = 2, COOL = 3, FROST = 4, FAR = 5, MEMBERS = 6, DIRTY = 7;
const int FIRE_ACTIVE = 0, HEALING = 1, FROST_ACTIVE = 2;
const int WORK_HEADER = 6;
const ivec3 neighbor_delta[6] = ivec3[6](
	ivec3(1, 0, 0), ivec3(-1, 0, 0), ivec3(0, 1, 0),
	ivec3(0, -1, 0), ivec3(0, 0, 1), ivec3(0, 0, -1));

int channel(int ch, int cell) { return HEADER + ch * job.grid.w + cell; }
int get_channel(int ch, int cell) { return state[channel(ch, cell)]; }
void set_channel(int ch, int cell, int value) { state[channel(ch, cell)] = value; }
int order(int set_id) { return HEADER + (8 + 2 * set_id) * job.grid.w; }
int counter(int set_id) { return 2 + set_id; }
int cell_at(ivec3 v) { return (v.x * job.grid.y + v.y) * job.grid.z + v.z; }
ivec3 cell_pos(int c) { return ivec3(c / (job.grid.z * job.grid.y), (c / job.grid.z) % job.grid.y, c % job.grid.z); }

int rand_word(int slot) {
	// Park-Miller using Schrage's factorization, with no overflowing products.
	int seed = state[slot];
	int next = 16807 * (seed % 127773) - 2836 * (seed / 127773);
	state[slot] = next <= 0 ? next + 2147483647 : next;
	return state[slot];
}

void mark_dirty(int cell) {
	if (get_channel(DIRTY, cell) != 0) return;
	set_channel(DIRTY, cell, 1);
	int i = changes[0]++;
	changes[WORK_HEADER + i * 2] = cell;
}

void insert_cell(int set_id, int cell) {
	int flags = get_channel(MEMBERS, cell);
	int bit = 1 << set_id;
	if ((flags & bit) != 0) return;
	set_channel(MEMBERS, cell, flags | bit);
	state[order(set_id) + state[counter(set_id)]++] = cell;
}

void remove_cell(int set_id, int i, int cell) {
	set_channel(MEMBERS, cell, get_channel(MEMBERS, cell) & ~(1 << set_id));
	state[order(set_id) + i] = -1;
}

void compact(int set_id) {
	int row = order(set_id), n = state[counter(set_id)], k = 0;
	for (int i = 0; i < n; ++i) {
		int c = state[row + i];
		if (c >= 0) state[row + k++] = c;
	}
	state[counter(set_id)] = k;
}

void brush(int first, int end) {
	for (int i = first; i < end; ++i) {
		int c = brushes[i * 3], gain = brushes[i * 3 + 1], ch = brushes[i * 3 + 2];
		int from = get_channel(ch, c), to = min(255, from + gain);
		if (from == to) continue;
		set_channel(ch, c, to);
		mark_dirty(c);
		if (ch == HEAT && get_channel(FUEL, c) > 0) insert_cell(FIRE_ACTIVE, c);
		if (ch == FROST) insert_cell(FROST_ACTIVE, c);
	}
}

bool in_grid(ivec3 pos) {
	return all(greaterThanEqual(pos, ivec3(0))) && all(lessThan(pos, job.grid.xyz));
}

void fire_step() {
	int n = state[counter(FIRE_ACTIVE)];
	for (int i = 0; i < n; ++i) {
		int c = state[order(FIRE_ACTIVE) + i];
		int heat = get_channel(HEAT, c), fuel = get_channel(FUEL, c);
		if (fuel > 0) {
			fuel = max(0, fuel - 7); // round(255 * .09 / 3.2)
			heat = min(255, heat + 60);
			set_channel(FUEL, c, fuel);
			set_channel(BURNT, c, max(get_channel(BURNT, c), 255 - fuel));
		} else {
			heat = max(0, heat - 38);
			set_channel(BURNT, c, 255);
			if (heat == 0) {
				remove_cell(FIRE_ACTIVE, i, c);
				set_channel(COOL, c, 0);
				insert_cell(HEALING, c);
			}
		}
		set_channel(HEAT, c, heat);
		if (heat > 120) {
			ivec3 p = cell_pos(c);
			for (int k = 0; k < 6; ++k) {
				ivec3 pos = p + neighbor_delta[k];
				if (!in_grid(pos)) continue;
				int next = cell_at(pos), next_fuel = get_channel(FUEL, next);
				if (fixed_data[next] == 0 || next_fuel == 0 || get_channel(HEAT, next) > 0) continue;
				int directional = k == 2 ? 1 : (k == 3 ? 2 : 0);
				int max_draw = fixed_data[2 * job.grid.w + directional * 256 + next_fuel];
				if (rand_word(0) <= max_draw) {
					set_channel(HEAT, next, 40);
					insert_cell(FIRE_ACTIVE, next);
				}
			}
		}
		mark_dirty(c);
		if (heat > 150 && rand_word(0) <= 536870911) {
			changes[WORK_HEADER + 2 * job.grid.w + changes[1]++] = c;
		}
	}
	compact(FIRE_ACTIVE);

	n = state[counter(HEALING)];
	for (int i = 0; i < n; ++i) {
		int c = state[order(HEALING) + i];
		if (get_channel(HEAT, c) > 0) {
			remove_cell(HEALING, i, c);
			continue;
		}
		int cool = get_channel(COOL, c);
		if (cool < 255) {
			set_channel(COOL, c, min(255, cool + 3));
			continue;
		}
		if (rand_word(0) <= 429496729) {
			int burnt = max(0, get_channel(BURNT, c) - 9);
			set_channel(BURNT, c, burnt);
			set_channel(FUEL, c, (fixed_data[job.grid.w + c] * (255 - burnt) + 127) / 255);
			mark_dirty(c);
			if (burnt == 0) remove_cell(HEALING, i, c);
		}
	}
	compact(HEALING);
}

void frost_step() {
	int n = state[counter(FROST_ACTIVE)];
	for (int i = 0; i < n; ++i) {
		int c = state[order(FROST_ACTIVE) + i], frost = get_channel(FROST, c);
		if (get_channel(HEAT, c) > 30) {
			frost = max(0, frost - 40);
			set_channel(FROST, c, frost);
			mark_dirty(c);
			if (frost == 0) remove_cell(FROST_ACTIVE, i, c);
			continue;
		}
		if (frost < 255) {
			frost = min(255, frost + 25);
			set_channel(FROST, c, frost);
			mark_dirty(c);
		}
		int far = get_channel(FAR, c);
		if (frost > 150 && far < 9) {
			ivec3 p = cell_pos(c);
			for (int k = 0; k < 6; ++k) {
				ivec3 pos = p + neighbor_delta[k];
				if (!in_grid(pos)) continue;
				int next = cell_at(pos);
				if (fixed_data[next] != 0 && get_channel(FROST, next) == 0 && get_channel(HEAT, next) < 30 &&
						rand_word(1) <= 225485782) {
					set_channel(FROST, next, 20);
					set_channel(FAR, next, far + 1);
					insert_cell(FROST_ACTIVE, next);
					mark_dirty(next);
				}
			}
		}
	}
	compact(FROST_ACTIVE);
}

void main() {
	for (int i = 0; i < changes[0]; ++i) set_channel(DIRTY, changes[WORK_HEADER + i * 2], 0);
	for (int i = 0; i < WORK_HEADER; ++i) changes[i] = 0;
	brush(0, job.run.z);
	if (job.run.x != 0) fire_step();
	if (job.run.y != 0) frost_step();
	brush(job.run.z, job.run.z + job.run.w);
	int n = state[counter(FIRE_ACTIVE)];
	for (int i = 0; i < n; ++i) {
		int c = state[order(FIRE_ACTIVE) + i];
		if (get_channel(HEAT, c) <= 100) continue;
		ivec3 p = cell_pos(c);
		changes[2]++;
		changes[3] += p.x;
		changes[4] += p.y;
		changes[5] += p.z;
	}
	for (int i = 0; i < changes[0]; ++i) {
		int c = changes[WORK_HEADER + i * 2];
		changes[WORK_HEADER + i * 2 + 1] = get_channel(HEAT, c) | (get_channel(BURNT, c) << 8) |
			(get_channel(COOL, c) << 16) | (get_channel(FROST, c) << 24);
	}
}
