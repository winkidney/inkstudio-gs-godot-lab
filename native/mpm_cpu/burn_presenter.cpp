// Ink Studio k1-stage, k5-fields, k6-voxels paint, k7-particles, k8-light and
// labscenes.js sceneBurn at 8e4b878. MIT, see docs/third-party/ink-studio-LICENSE.txt.
#include "burn_presenter.hpp"

#include <algorithm>
#include <cmath>

namespace ink {
namespace {

constexpr int authored_header = 25, ink_stride = 16, draw_stride = 20;
constexpr std::array<double, 12> fuel_bias{0, .05, .1, .15, .85, .9, .9, 1, 1, 1, .7, .7};
double dot(const Vector &a, const Vector &b) {
	return a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
}
double norm(const Vector &a) { return std::sqrt(dot(a, a)); }
double hash(double a, double b = 0, double c = 0) {
	double s = std::sin(a * 127.1 + b * 311.7 + c * 74.7) * 43758.5453;
	return s - std::floor(s);
}
double cube_interp(double a, double b, double t) { return a + (b - a) * t; }
Vector rgb_pair(int packed, bool low_red) {
	const int red = low_red ? packed & 255 : (packed >> 16) & 255;
	const int blue = low_red ? (packed >> 16) & 255 : packed & 255;
	return {red / 255., ((packed >> 8) & 255) / 255., blue / 255.};
}
int ink_color(const Vector &rgb) {
	const auto byte = [](double v) { return static_cast<int>(std::round(std::clamp(v, 0., 1.) * 255)); };
	return byte(rgb[0]) | (byte(rgb[1]) << 8) | (byte(rgb[2]) << 16);
}
double value_noise(double x, double y, double z) {
	const double i = std::floor(x), j = std::floor(y), k = std::floor(z);
	const auto fade = [](double v) { return v * v * (3 - 2 * v); };
	const double u = fade(x - i), v = fade(y - j), w = fade(z - k);
	double plane[2]{};
	for (int d = 0; d < 2; ++d) {
		const double a = cube_interp(hash(i, j, k + d), hash(i + 1, j, k + d), u);
		const double b = cube_interp(hash(i, j + 1, k + d), hash(i + 1, j + 1, k + d), u);
		plane[d] = cube_interp(a, b, v);
	}
	return cube_interp(plane[0], plane[1], w);
}
Vector flow_at(Vector p, double t) {
	const double x = p[0] * .3, y = p[1] * .3, z = p[2] * .3 + t * .13;
	constexpr double e = .1, k = 1.1 / (2 * e);
	return {
		.5 + k * (value_noise(x, y + e, z + 31) - value_noise(x, y - e, z + 31)
			- (value_noise(x, y + 17, z + e) - value_noise(x, y + 17, z - e))),
		.5 + k * (value_noise(x + 5, y, z + e) - value_noise(x + 5, y, z - e)
			- (value_noise(x + e, y, z + 31) - value_noise(x - e, y, z + 31))),
		.1 + k * (value_noise(x + e, y + 17, z) - value_noise(x - e, y + 17, z)
			- (value_noise(x + 5, y + e, z) - value_noise(x + 5, y - e, z))),
	};
}

} // namespace

double BurnPresenter::Field::sample(double x, double y, double z, double outside) const {
	const Vector p{x, y, z};
	std::array<int, 3> lo{}, hi{};
	Vector s{};
	for (int a = 0; a < 3; ++a) {
		if (dim[a] == 1) continue;
		double c = (p[a] - low[a]) / step[a];
		if (c < 0 || c > dim[a] - 1) return outside;
		lo[a] = static_cast<int>(c);
		hi[a] = std::min(lo[a] + 1, dim[a] - 1);
		s[a] = c - lo[a];
	}
	auto at = [&](int i, int j, int k) { return data[i + dim[0] * (j + dim[1] * k)]; };
	double a = cube_interp(at(lo[0], lo[1], lo[2]), at(hi[0], lo[1], lo[2]), s[0]);
	double b = cube_interp(at(lo[0], hi[1], lo[2]), at(hi[0], hi[1], lo[2]), s[0]);
	double c = cube_interp(at(lo[0], lo[1], hi[2]), at(hi[0], lo[1], hi[2]), s[0]);
	double d = cube_interp(at(lo[0], hi[1], hi[2]), at(hi[0], hi[1], hi[2]), s[0]);
	return cube_interp(cube_interp(a, b, s[1]), cube_interp(c, d, s[1]), s[2]);
}

bool BurnPresenter::configure(std::span<const float> input, std::span<const float> ground, std::span<const float> obstacle) {
	if (input.size() < authored_header || !std::all_of(input.begin(), input.begin() + authored_header,
			[](float x) { return std::isfinite(x) && std::abs(x) <= 1000000; })) return false;
	*this = BurnPresenter{};
	count_ = static_cast<int>(input[0]);
	pool_ = static_cast<int>(input[1]);
	cell_count_ = static_cast<int>(input[3]);
	if (count_ < pool_ || pool_ < 0 || count_ > 1000000 || count_ - pool_ != 900 ||
			input[2] != 900 || cell_count_ <= 0 || cell_count_ > 1000000) return false;
	dim_ = {static_cast<int>(input[4]), static_cast<int>(input[5]), static_cast<int>(input[6])};
	if (std::abs(input[7] - .36) > 1e-6) return false;
	span_ = .36;
	low_ = {input[8], input[9], input[10]};
	const int pal_count = static_cast<int>(input[11]), ramp_count = static_cast<int>(input[12]);
	height_.dim = {static_cast<int>(input[13]), static_cast<int>(input[14]), 1};
	height_.low = {input[15], input[16], 0};
	height_.step = {input[17], input[17], 1};
	obstacle_.dim = {static_cast<int>(input[18]), static_cast<int>(input[19]), static_cast<int>(input[20])};
	obstacle_.low = {input[21], input[22], input[23]};
	obstacle_.step = {input[24], input[24], input[24]};
	auto field_ok = [](const Field &field, std::span<const float> a) {
		auto [x, y, z] = field.dim;
		return x > 0 && y > 0 && z > 0 && x < 1000 && y < 1000 && z < 1000 &&
				static_cast<std::size_t>(x) * y * z == a.size() && field.step[0] > 0;
	};
	auto [nx, ny, nz] = dim_;
	if (nx <= 0 || ny <= 0 || nz <= 0 || int64_t(nx) * ny * nz != cell_count_ ||
			!field_ok(height_, ground) || !field_ok(obstacle_, obstacle) || pal_count < 24 || pal_count > 63 ||
			ramp_count < 1 || ramp_count > 10000 || span_ <= 0) return false;
	height_.data.assign(ground.begin(), ground.end());
	obstacle_.data.assign(obstacle.begin(), obstacle.end());
	std::size_t at = authored_header;
	const auto take_ints = [&](std::vector<int> &out, int size) -> bool {
		if (size < 0 || at + size > input.size()) return false;
		out.resize(size);
		for (int &v : out) v = static_cast<int>(input[at++]);
		return true;
	};
	if (!take_ints(palette_, pal_count)) return false;
	for (int i = 0; i < ramp_count; ++i) {
		if (at >= input.size()) return false;
		int size = static_cast<int>(input[at++]);
		ramps_.emplace_back();
		if (size <= 0 || !take_ints(ramps_.back(), size)) return false;
		for (int index : ramps_.back()) if (index < 0 || index >= pal_count) return false;
	}
	if (!take_ints(heads_, cell_count_) || !take_ints(links_, count_)) return false;
	if (at + static_cast<std::size_t>(count_) * (ink_stride + 8) != input.size()) return false;
	rest_.assign(input.begin() + at, input.begin() + at + count_ * ink_stride);
	material_.assign(input.begin() + at + count_ * ink_stride, input.end());
	rows_ = rest_;
	palette_index_.resize(count_, -1);
	motion_index_.resize(count_, 0);
	cells_.resize(cell_count_, 0);
	dirty_flag_.resize(count_, 0);
	carriers_.resize(900);
	rng_ = 0x9e3779b9u ^ static_cast<uint32_t>(count_);
	int motion = 0;
	for (int i = 0; i < count_; ++i) {
		const float *r = rest_.data() + i * ink_stride;
		const float *m = material_.data() + i * 8;
		const int ramp = static_cast<int>(m[3]), c = static_cast<int>(m[0]);
		if (ramp >= ramp_count || c >= cell_count_ || links_[i] >= count_) return false;
		if (ramp >= 0) {
			int n = static_cast<int>(ramps_[ramp].size());
			palette_index_[i] = std::clamp(static_cast<int>(std::floor(static_cast<double>(m[4]) * n)), 0, n - 1);
		}
		if (i < pool_) {
			if ((static_cast<int>(r[11]) & 15) == 11) motion_index_[i] = ++motion;
			(r[3] >= 1 ? hard_ : soft_).push_back(i);
		}
	}
	for (int head : heads_) if (head >= count_) return false;
	return true;
}

Vector BurnPresenter::center(int c) const {
	return {low_[0] + (c / (dim_[1] * dim_[2]) + .5) * span_,
		low_[1] + ((c / dim_[2]) % dim_[1] + .5) * span_,
		low_[2] + (c % dim_[2] + .5) * span_};
}

void BurnPresenter::dirty(int i) {
	if (!dirty_flag_[i]) {
		dirty_flag_[i] = 1;
		dirty_.push_back(i);
	}
}

void BurnPresenter::cell_dirty(int c) {
	for (int i = heads_[c]; i >= 0; i = links_[i]) dirty(i);
}

bool BurnPresenter::ingest(std::span<const int32_t> changes) {
	if (changes.empty()) return true;
	const int spawn_base = 6 + 2 * cell_count_;
	if (changes.size() != static_cast<std::size_t>(spawn_base + cell_count_) ||
			changes[0] < 0 || changes[0] > cell_count_ || changes[1] < 0 || changes[1] > cell_count_) return false;
	hot_count_ = changes[2];
	if (hot_count_ > 0)
		for (int a = 0; a < 3; ++a)
			hot_center_[a] = low_[a] + (static_cast<double>(changes[3 + a]) / hot_count_ + .5) * span_;
	for (int i = 0; i < changes[0]; ++i) {
		const int c = changes[6 + 2 * i];
		if (c < 0 || c >= cell_count_) return false;
		cells_[c] = static_cast<uint32_t>(changes[7 + 2 * i]);
		cell_dirty(c);
	}
	for (int i = 0; i < changes[1]; ++i) spawn_.push_back(changes[spawn_base + i]);
	return true;
}

bool BurnPresenter::advance(int64_t tick, std::span<const int32_t> changes) {
	if (count_ == 0 || tick != tick_ + 1) return false;
	tick_ = static_cast<int>(tick);
	time_ = tick / 30.0;
	const double dt = tick == 0 ? 0 : 1.0 / 30.0;
	light_update();
	if (!ingest(changes)) return false;
	for (int c : spawn_) {
		if (c < 0 || c >= cell_count_) return false;
		emit(c);
	}
	spawn_.clear();
	particles(dt);
	stage_control(dt);
	paint();
	return true;
}

void BurnPresenter::light_update() {
	if (!light_dirty_) return;
	light_dirty_ = false;
	const double radius2 = radius_ * radius_;
	for (int i = 0; i < pool_; ++i) {
		const float *m = material_.data() + i * 8;
		const int r = static_cast<int>(m[3]);
		if (r < 0) continue;
		const float *p = rest_.data() + i * ink_stride;
		const Vector dx{lamp_[0] - p[0], lamp_[1] - p[1], lamp_[2] - p[2]};
		const double dist2 = dot(dx, dx);
		double share = 0;
		if (radius_ > 0 && dist2 <= radius2) {
			const double d = dist2 > 0 ? std::sqrt(dist2) : .001, fade = 1 - d / radius_;
			const double nd = dot({m[5], m[6], m[7]}, dx) / d;
			share = fade * fade * strength_ * (.2 + .8 * std::max(0., nd));
		}
		int n = static_cast<int>(ramps_[r].size());
		const int c = std::clamp(static_cast<int>(std::floor((m[4] + share) * n)), 0, n - 1);
		if (c != palette_index_[i]) {
			palette_index_[i] = c;
			dirty(i);
		}
	}
}

void BurnPresenter::stage_control(double dt) {
	control_ += dt;
	if (control_ <= .08) return;
	control_ = 0;
	const double target = std::min(1., hot_count_ / 60.), w = std::sqrt(6.);
	for (int j = 0; j < 10; ++j) {
		spring_v_ += (6 * (target - dusk_) - 2 * w * spring_v_) * .008;
		dusk_ += spring_v_ * .008;
	}
	if (hot_count_ > 0) {
		lamp_ = hot_center_;
		lamp_[1] += .6;
		radius_ = 4 + std::min(5., std::sqrt(static_cast<double>(hot_count_)) * .5);
		strength_ = std::min(.75, .25 + hot_count_ * .012) * (.8 + .2 * std::sin(time_ * 23) * std::sin(time_ * 7.3));
	} else {
		radius_ = 0;
	}
	light_dirty_ = true;
}

void BurnPresenter::paint() {
	for (int i : dirty_) {
		dirty_flag_[i] = 0;
		const float *m = material_.data() + i * 8, *r = rest_.data() + i * ink_stride;
		float *dst = rows_.data() + i * ink_stride;
		const int c = static_cast<int>(m[0]);
		if (c < 0) continue;
		const uint32_t bit = cells_[c];
		const int heat = bit & 255, burnt = (bit >> 8) & 255, cool = (bit >> 16) & 255, frost = bit >> 24;
		const int ramp = static_cast<int>(m[3]), palette = ramp < 0 ? -1 : ramps_[ramp][palette_index_[i]];
		Vector rgb = palette < 0 ? rgb_pair(static_cast<int>(r[7]), true) : rgb_pair(palette_[palette], false);
		float density = r[3];
		const auto rgb_at = [&](int idx) { return rgb_pair(palette_[idx], false); };
		if (heat > 40 && hash(i, std::floor(time_ * 11)) < heat / 300.0) {
			constexpr int flame[5]{12, 13, 14, 14, 15};
			rgb = rgb_at(flame[static_cast<int>(std::floor(hash(i * 3.1, time_ * 7) * 5)) % 5]);
		} else if (burnt > 20) {
			const double u = burnt / 255., e = hash(i, 9);
			const int pi = static_cast<int>(m[2]);
			const double fu = pi >= 0 && pi < 12 ? fuel_bias[pi] : 0;
			if (m[1] > .5 && u > .55 + .4 * hash(i, 5)) density = 0;
			else if (cool == 255 && u < .75 && fu > .3 && hash(i, 21) < .5 * (1 - u))
				rgb = rgb_at(8 + static_cast<int>(std::floor(hash(i, 4) * 2)));
			else if (e > .9 && fu > .2) rgb = rgb_at(18 + static_cast<int>(std::floor(hash(i, 6) * 2)));
			else if (e < u * (.25 + .75 * fu)) rgb = rgb_at(16 + static_cast<int>(std::floor(hash(i, 2) * 2)));
			else for (double &value : rgb) value *= 1 - .45 * u;
		}
		if (frost > 0) {
			const double u = frost / 255., lm = dot(rgb, {.3, .59, .11});
			if (hash(i, 3) < u * (.35 + .65 * lm + std::fmod(r[1], 1.) * .1)) {
				constexpr int pale[3]{20, 20, 21};
				rgb = rgb_at(pale[std::min(2, static_cast<int>(std::floor(lm * 1.6 * 3)))]);
			} else {
				rgb[0] += (.6 - rgb[0]) * .25 * u;
				rgb[1] += (.75 - rgb[1]) * .25 * u;
				rgb[2] += (.9 - rgb[2]) * .3 * u;
			}
		}
		dst[3] = density;
		dst[7] = static_cast<float>(ink_color(rgb));
	}
	dirty_.clear();
}

double BurnPresenter::rand() {
	rng_ ^= rng_ << 13;
	rng_ ^= rng_ >> 17;
	rng_ ^= rng_ << 5;
	return rng_ / 4294967296.;
}

void BurnPresenter::emit(int cell) {
	const bool smoke = rand() >= .5;
	if (smoke && rand() >= .5) return;
	Particle &q = carriers_[next_];
	next_ = (next_ + 1) % 900;
	// Fixed draws are kept in Ink's order even when a pool slot is reused.
	const double a = between(0, 6.283), y = between(-1, 1), r = std::sqrt(1 - y * y), s = smoke ? .2 : .25;
	const Vector d{std::cos(a) * r * s, y * s, std::sin(a) * r * s};
	q.p = center(cell);
	for (int k = 0; k < 3; ++k) q.p[k] += d[k];
	if (smoke) q.p[1] += .3;
	q.v = {d[0], smoke ? between(.5, 1.1) : between(.8, 2), d[2]};
	q.life = q.max = smoke ? between(1.5, 2.8) : between(1.2, 3);
	q.size = smoke ? between(.12, .2) : between(.03, .05);
	q.smoke = smoke;
}

void BurnPresenter::particles(double dt) {
	for (int j = 0; j < 900; ++j) {
		Particle &q = carriers_[j];
		if (q.life <= 0) continue;
		float *row = rows_.data() + (pool_ + j) * ink_stride;
		q.life -= dt;
		if (q.life > 0) {
			q.v[1] += (q.smoke ? .4 : .6) * dt;
			Vector current = flow_at(q.p, time_);
			const auto sd = [&](Vector p) { return obstacle_.sample(p[0], p[1], p[2], 1.2); };
			const double d = sd(q.p);
			if (d <= .6) {
				Vector n{};
				for (int k = 0; k < 3; ++k) {
					Vector shifted = q.p;
					shifted[k] += .05;
					n[k] = sd(shifted) - d;
				}
				const double len = norm(n);
				if (len > 0) {
					for (double &v : n) v /= len;
					const double into = dot(current, n), steer = 1 - std::clamp(d / .6, 0., 1.);
					for (int k = 0; k < 3; ++k) {
						if (into < 0) current[k] -= n[k] * into * steer;
						if (d < .05) current[k] += n[k] * 1.5;
					}
				}
			}
			const double coupling = std::min(1., (q.smoke ? .6 : .8) * dt * 6);
			for (int k = 0; k < 3; ++k) {
				q.v[k] += (current[k] - q.v[k]) * coupling;
				if (q.smoke) q.v[k] *= std::max(0., 1 - .6 * dt);
				q.p[k] += q.v[k] * dt;
			}
			if (q.p[1] < height_.sample(q.p[0], q.p[2], 0, -.1) + q.size) q.life = 0;
		}
		if (q.life <= 0) {
			row[1] = -99;
			row[3] = 0;
			continue;
		}
		const double u = 1 - q.life / q.max, fade = q.smoke ? .7 : .4;
		const double size = q.size * (1 + (q.smoke ? 1.5 : 0.) * u) *
				(u > 1 - fade ? (1 - u) / fade : 1);
		constexpr int smoke[3]{18, 18, 19}, embers[4]{12, 13, 14, 15};
		const int idx = q.smoke ? smoke[std::min(2, static_cast<int>(std::floor(u * 3)))]
			: embers[std::min(3, static_cast<int>(std::floor(u * 4)))];
		for (int k = 0; k < 3; ++k) row[k] = static_cast<float>(q.p[k]);
		row[3] = 3;
		row[4] = row[8] = row[10] = static_cast<float>(size * size);
		row[5] = row[6] = row[9] = 0;
		row[7] = static_cast<float>(ink_color(rgb_pair(palette_[idx], false)));
	}
}

std::array<float, 4> BurnPresenter::pick(const Vector &origin, const Vector &direction) const {
	int hit = -1;
	double best = 1e9;
	for (int i = 0; i < count_; ++i) {
		const float *p = rows_.data() + i * ink_stride;
		if (p[3] < 1 || p[1] < -50) continue;
		const Vector delta{p[0] - origin[0], p[1] - origin[1], p[2] - origin[2]};
		const double t = dot(delta, direction);
		if (t <= 0 || t >= best) continue;
		const Vector e{delta[0] - direction[0] * t, delta[1] - direction[1] * t, delta[2] - direction[2] * t};
		if (dot(e, e) < .16 * .16) {
			hit = i;
			best = t;
		}
	}
	if (hit < 0) return {-1, 0, 0, 0};
	return {static_cast<float>(hit), static_cast<float>(origin[0] + direction[0] * best),
		static_cast<float>(origin[1] + direction[1] * best), static_cast<float>(origin[2] + direction[2] * best)};
}

std::size_t BurnPresenter::draw_count(bool soft) const {
	return soft ? soft_.size() + carriers_.size() : hard_.size();
}

void BurnPresenter::write_draw(float *out, bool soft, const Vector &back) const {
	auto write = [&](int id) {
		const float *p = rows_.data() + id * ink_stride;
		const Vector rgb = rgb_pair(static_cast<int>(p[7]), true);
		const int kind = static_cast<int>(p[11]);
		const std::array<float, draw_stride> row{
			p[4], p[5], p[6], p[0], p[5], p[8], p[9], p[1], p[6], p[9], p[10], p[2],
			static_cast<float>(rgb[0]), static_cast<float>(rgb[1]), static_cast<float>(rgb[2]), std::min(p[3] / 4, 1.f),
			static_cast<float>(motion_index_[id]), 0, 0, static_cast<float>((kind & 15) + (kind & 32 ? 50 : 0))};
		out = std::copy(row.begin(), row.end(), out);
	};
	if (!soft) {
		for (int id : hard_) write(id);
		return;
	}
	const auto distance = [&](int id) {
		const float *row = rows_.data() + id * ink_stride;
		return dot({row[0], row[1], row[2]}, back);
	};
	std::vector<int> order = soft_;
	for (int j = 0; j < 900; ++j) order.push_back(pool_ + j);
	std::stable_sort(order.begin(), order.end(), [&](int a, int b) { return distance(a) < distance(b); });
	for (int id : order) write(id);
}

} // namespace ink
