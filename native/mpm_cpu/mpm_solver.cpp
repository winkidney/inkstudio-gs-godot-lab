// Port of Ink Studio src/kit/kd-mpm.js at 8e4b878, using the material options
// in demos/labscenes.js::sceneStuff. Upstream and this port use the MIT license.
// See docs/third-party/ink-studio-LICENSE.txt.
#include "mpm_solver.hpp"

#include <algorithm>
#include <cmath>

namespace ink {
namespace {

constexpr int nx = 69, ny = 27, nz = 33, nodes = nx * ny * nz;
constexpr int stride = 20;
constexpr Vector lower{-8.5, -0.5, -4.0};
constexpr Vector first{lower[0] + 0.5, lower[1] + 0.5, lower[2] + 0.5};
constexpr Vector last{
	lower[0] + (nx - 3) * 0.25,
	lower[1] + (ny - 3) * 0.25,
	lower[2] + (nz - 3) * 0.25,
};
constexpr double cell = 0.25, inv_cell = 1.0 / cell;
constexpr double d4 = 4.0 * inv_cell * inv_cell;
constexpr double particle_volume = cell * cell * cell / 8;
constexpr double ram_radius = 0.6;
constexpr double frame_dt = 1.0 / 30.0;
constexpr std::array<int, 3> row_pos{3, 7, 11};
constexpr std::array<int, 6> row_cov{0, 1, 2, 5, 6, 10};
constexpr std::array<int, 3> row_cov_mirror{4, 8, 9};
constexpr std::array<double, 6> rest_strain{1, 0, 0, 1, 0, 1};
constexpr std::array<double, 6> isotropic(double v) { return {v, 0, 0, v, 0, v}; }

struct Material {
	double mu, lambda, yield, viscosity, grip;
};
constexpr std::array<Material, 4> material{{
	{70, 140, 9, 50, 0.30}, // jelly
	{160, 220, 14, 2, 0.60}, // cake (clay)
	{110, 240, 9, 0, 0.90}, // sand
	{0, 260, 9, 0.4, 0.05}, // water
}};

using Matrix = std::array<double, 9>;
using Symmetric = std::array<double, 6>;

template <std::size_t N>
std::array<double, N> widen(const std::array<float, N> &v) {
	std::array<double, N> result;
	std::copy(v.begin(), v.end(), result.begin());
	return result;
}

double dot(const Vector &u, const Vector &v) {
	return u[0] * v[0] + u[1] * v[1] + u[2] * v[2];
}

double square_distance(const Vector &a, const Vector &b) {
	Vector d{a[0] - b[0], a[1] - b[1], a[2] - b[2]};
	return dot(d, d);
}

bool finite(const Vector &v) {
	return std::all_of(v.begin(), v.end(), [](double x) { return std::isfinite(x); });
}

double determinant(const Symmetric &s) {
	return s[0] * (s[3] * s[5] - s[4] * s[4])
			- s[1] * (s[1] * s[5] - s[4] * s[2])
			+ s[2] * (s[1] * s[4] - s[3] * s[2]);
}

Matrix multiply(const Matrix &a, const Matrix &b) {
	Matrix m;
	for (int r = 0; r < 3; ++r) {
		for (int c = 0; c < 3; ++c) {
			m[3 * r + c] = a[3 * r] * b[c] + a[3 * r + 1] * b[3 + c] + a[3 * r + 2] * b[6 + c];
		}
	}
	return m;
}

// A S A^T, retaining only the six independent coefficients.
Symmetric congruence(const Matrix &a, const Symmetric &s) {
	const Matrix sm{s[0], s[1], s[2], s[1], s[3], s[4], s[2], s[4], s[5]};
	const Matrix q = multiply(a, sm);
	const auto pair = [&](int r, int c) {
		return q[3 * r] * a[3 * c] + q[3 * r + 1] * a[3 * c + 1] + q[3 * r + 2] * a[3 * c + 2];
	};
	return {pair(0, 0), pair(0, 1), pair(0, 2), pair(1, 1), pair(1, 2), pair(2, 2)};
}

struct Stencil {
	std::array<int, 3> base;
	std::array<Vector, 3> weight, displacement;

	explicit Stencil(const std::array<float, 3> &x) {
		for (int k = 0; k < 3; ++k) {
			const double grid_x = (x[k] - lower[k]) * inv_cell;
			base[k] = static_cast<int>(std::floor(grid_x - 0.5));
			const double f = grid_x - base[k];
			const double left = 1.5 - f, middle = f - 1.0, right = f - 0.5;
			weight[k] = {0.5 * left * left, 0.75 - middle * middle, 0.5 * right * right};
			displacement[k] = {-f * cell, (1 - f) * cell, (2 - f) * cell};
		}
	}

	template <typename Fn>
	void visit(Fn fn) const {
		for (int k = 0; k < 3; ++k) {
			const double dz = displacement[2][k];
			for (int j = 0; j < 3; ++j) {
				const double dy = displacement[1][j];
				const double wyz = weight[1][j] * weight[2][k];
				const int row = base[0] + nx * (base[1] + j + ny * (base[2] + k));
				for (int i = 0; i < 3; ++i) {
					const double w = weight[0][i] * wyz;
					if (w > 0.0) {
						fn(row + i, w, displacement[0][i], dy, dz);
					}
				}
			}
		}
	}
};

void collide(Vector &v, const Vector &normal, const Vector &obstacle_v, double hold) {
	Vector relative{v[0] - obstacle_v[0], v[1] - obstacle_v[1], v[2] - obstacle_v[2]};
	const double inward = dot(relative, normal);
	if (inward < 0) {
		for (int k = 0; k < 3; ++k) {
			v[k] = (relative[k] - inward * normal[k]) * hold + obstacle_v[k];
		}
	}
}

} // namespace

bool MpmSolver::configure(std::span<const float> rows, std::span<const int32_t> kinds,
		std::span<const float> solid) {
	if (rows.size() % stride != 0 || rows.size() / stride != kinds.size() || solid.size() != nodes * 4
			|| !std::all_of(rows.begin(), rows.end(), [](float f) { return std::isfinite(f); })
			|| !std::all_of(solid.begin(), solid.end(), [](float f) { return std::isfinite(f); })) {
		return false;
	}
	constexpr std::array<int, 3> extent{nx, ny, nz};
	std::vector<Point> points(kinds.size());
	double cmax = 1.0;
	for (std::size_t i = 0; i < kinds.size(); ++i) {
		const int k = kinds[i];
		if (k < 0 || k >= static_cast<int>(material.size())) {
			return false;
		}
		points[i].kind = k;
		const Material &m = material[k];
		cmax = std::max(cmax, std::sqrt(m.lambda + 2.0 * m.mu));
		for (int axis = 0; axis < 3; ++axis) {
			const float value = rows[i * stride + row_pos[axis]];
			const double q = std::floor((value - lower[axis]) * inv_cell - 0.5);
			if (q < 0 || q >= extent[axis] - 2) {
				return false; // an input point needs all 27 neighbours
			}
			points[i].x[axis] = value;
		}
	}
	points_.swap(points);
	rest_rows_.assign(rows.begin(), rows.end());
	solid_.assign(solid.begin(), solid.end());
	grid_.assign(nodes, Node{});
	occupied_.clear();
	occupied_.reserve(nodes);
	substep_size_ = std::min(1.0 / 120.0, 0.32 * cell / cmax);
	accumulator_ = 0.0;
	awake_ = true;
	still_ = 0;
	return true;
}

bool MpmSolver::step_tick(const Vector &ball_center, const Vector &ball_velocity) {
	if (!finite(ball_center) || !finite(ball_velocity)) {
		return false;
	}
	if (points_.empty() || (!awake_ && ball_velocity == Vector{})) {
		return true;
	}
	accumulator_ += frame_dt;
	int count = 0;
	while (accumulator_ >= substep_size_ && count++ < 40) {
		substep(substep_size_, ball_center, ball_velocity);
		accumulator_ -= substep_size_;
	}
	if (count >= 40) {
		accumulator_ = 0.0;
	}
	return true;
}

void MpmSolver::substep(double dt, const Vector &ball_center, const Vector &ball_velocity) {
	for (int q : occupied_) {
		grid_[q] = Node{};
	}
	occupied_.clear();

	// Particle to grid. Like Ink, grid accumulators round back to float32
	// after every contribution; the scalar expressions use doubles.
	for (const Point &p : points_) {
		if (!p.alive) {
			continue;
		}
		const Material &m = material[p.kind];
		const Symmetric b = widen(p.strain);
		const double j = std::sqrt(std::max(determinant(b), 1e-6));
		const double pressure = m.lambda * std::log(j);
		const Symmetric stress = p.kind == 3 ? isotropic(j < 1 ? pressure : 0.0)
				: Symmetric{
					m.mu * (b[0] - 1) + pressure, m.mu * b[1], m.mu * b[2],
					m.mu * (b[3] - 1) + pressure, m.mu * b[4], m.mu * (b[5] - 1) + pressure};
		const Matrix stress_mat{
			stress[0], stress[1], stress[2], stress[1], stress[3], stress[4], stress[2], stress[4], stress[5]};
		Matrix affine;
		for (int k = 0; k < 9; ++k) {
			affine[k] = (-dt * particle_volume * d4) * stress_mat[k] + particle_volume * p.affine[k];
		}
		const Vector momentum{particle_volume * p.v[0], particle_volume * p.v[1], particle_volume * p.v[2]};
		const Stencil s(p.x);
		s.visit([&](int q, double w, double dx, double dy, double dz) {
			Node &n = grid_[q];
			if (n.mass == 0.0f) {
				occupied_.push_back(q);
			}
			n.mass = static_cast<float>(n.mass + w * particle_volume);
			n.grip = static_cast<float>(n.grip + w * (particle_volume * m.grip));
			for (int axis = 0; axis < 3; ++axis) {
				const int a = 3 * axis;
				n.v[axis] = static_cast<float>(n.v[axis] + w *
						(momentum[axis] + affine[a] * dx + affine[a + 1] * dy + affine[a + 2] * dz));
			}
		});
	}

	// Grid velocity, wall/floor constraints, the authored basin and moving ram.
	const double drag = std::max(0.0, 1.0 - 0.4 * dt);
	for (int q : occupied_) {
		Node &n = grid_[q];
		if (n.mass <= 1e-12) {
			continue;
		}
		const double mass = n.mass, hold = 1.0 - n.grip / mass;
		const int i = q % nx, j = (q / nx) % ny, k = q / (nx * ny);
		const Vector at{lower[0] + i * cell, lower[1] + j * cell, lower[2] + k * cell};
		Vector v{(n.v[0] / mass) * drag, (n.v[1] / mass - 9.8 * dt) * drag, (n.v[2] / mass) * drag};
		if (at[1] <= 1e-6 && v[1] < 0) {
			v[1] = 0;
			v[0] *= hold;
			v[2] *= hold;
		}
		const float *wall = solid_.data() + q * 4;
		if (wall[3] > 0.5f) {
			collide(v, {wall[0], wall[1], wall[2]}, {}, hold);
		}
		if (square_distance(at, ball_center) < ram_radius * ram_radius) {
			Vector normal{};
			for (int axis = 0; axis < 3; ++axis) {
				Vector plus = at, minus = at;
				plus[axis] += cell * 0.5;
				minus[axis] -= cell * 0.5;
				normal[axis] = std::sqrt(square_distance(plus, ball_center)) -
						std::sqrt(square_distance(minus, ball_center));
			}
			const double norm = std::sqrt(dot(normal, normal));
			if (norm != 0) {
				for (double &value : normal) {
					value /= norm;
				}
				collide(v, normal, ball_velocity, hold);
			}
		}
		constexpr std::array<int, 3> extent{nx, ny, nz};
		const std::array<int, 3> cell_index{i, j, k};
		for (int axis = 0; axis < 3; ++axis) {
			if ((cell_index[axis] < 2 && v[axis] < 0) || (cell_index[axis] > extent[axis] - 3 && v[axis] > 0)) {
				v[axis] = 0.0;
			}
			n.v[axis] = static_cast<float>(v[axis]);
		}
	}

	// Grid to particle, including constitutive response and the separate shape
	// transform used when writing jelly and clay splat covariances.
	double vmax = 0.0;
	for (Point &p : points_) {
		if (!p.alive) {
			continue;
		}
		const Material &m = material[p.kind];
		Vector v{};
		Matrix affine{};
		const Stencil s(p.x);
		s.visit([&](int q, double w, double dx, double dy, double dz) {
			for (int axis = 0; axis < 3; ++axis) {
				const double value = grid_[q].v[axis] * w;
				v[axis] += value;
				affine[3 * axis] += value * dx;
				affine[3 * axis + 1] += value * dy;
				affine[3 * axis + 2] += value * dz;
			}
		});
		for (double &value : affine) {
			value *= d4;
		}
		if (m.viscosity > 0) {
			const double damping = std::max(0.3, 1.0 - m.viscosity * dt);
			for (int axis = 0; axis < 3; ++axis) {
				affine[4 * axis] *= damping;
				for (int k = axis + 1; k < 3; ++k) {
					double &a = affine[3 * axis + k], &b = affine[3 * k + axis];
					const double symmetric = (a + b) * 0.5, rotation = (a - b) * 0.5;
					a = symmetric * damping + rotation;
					b = symmetric * damping - rotation;
				}
			}
		}
		for (int axis = 0; axis < 3; ++axis) {
			p.v[axis] = static_cast<float>(v[axis]);
			p.x[axis] = static_cast<float>(std::clamp(p.x[axis] + v[axis] * dt, first[axis], last[axis]));
		}
		vmax = std::max(vmax, dot(v, v));
		Matrix increment;
		for (int k = 0; k < 9; ++k) {
			p.affine[k] = static_cast<float>(affine[k]);
			increment[k] = (k % 4 == 0 ? 1 : 0) + dt * affine[k];
		}
		Symmetric b = congruence(increment, widen(p.strain));
		const double det = determinant(b);
		if (p.kind > 0) {
			const double j = std::sqrt(std::max(det, 1e-6));
			const double j23 = std::cbrt(j * j);
			if (p.kind == 3) {
				const double jc = std::clamp(j, 0.55, 1.0);
				b = isotropic(std::cbrt(jc * jc));
			} else if (p.kind == 2 && j >= 1) {
				b = rest_strain;
			} else {
				const double trace = (b[0] + b[3] + b[5]) / (3 * j23);
				Symmetric d{
					b[0] / j23 - trace, b[1] / j23, b[2] / j23,
					b[3] / j23 - trace, b[4] / j23, b[5] / j23 - trace};
				const double shear = m.mu * std::sqrt(d[0] * d[0] + d[3] * d[3] + d[5] * d[5] +
						2 * (d[1] * d[1] + d[2] * d[2] + d[4] * d[4]));
				const double limit = p.kind == 1 ? m.yield : std::max(0.0, -m.lambda * std::log(j)) * 1.6;
				if (shear > limit) {
					for (int k = 0; k < 6; ++k) {
						b[k] = (d[k] * (limit / shear) + (k == 0 || k == 3 || k == 5 ? trace : 0.0)) * j23;
					}
				}
			}
		} else if (!(det > 0.02) || b[0] + b[3] + b[5] > 40) {
			b = rest_strain;
		}
		for (int k = 0; k < 6; ++k) {
			p.strain[k] = static_cast<float>(b[k]);
		}
		if (p.kind < 2) {
			const Matrix f = multiply(increment, widen(p.shape));
			double squared = 0;
			for (double value : f) {
				squared += value * value;
			}
			const double scale = squared > 9.0 ? std::sqrt(9.0 / squared) : 1.0;
			for (int k = 0; k < 9; ++k) {
				p.shape[k] = static_cast<float>(f[k] * scale);
			}
		}
	}
	if (vmax < 0.005) {
		if (++still_ > 90) {
			awake_ = false;
			for (Point &p : points_) {
				p.v.fill(0);
				p.affine.fill(0);
			}
		}
	} else {
		still_ = 0;
	}
}

int64_t MpmSolver::poke(const Vector &hit, const Vector &direction) {
	if (!finite(hit) || !finite(direction)) {
		return 0;
	}
	int kind = -1;
	double closest = 0.7 * 0.7;
	for (const Point &p : points_) {
		if (!p.alive) {
			continue;
		}
		const double distance = square_distance(widen(p.x), hit);
		if (distance < closest) {
			closest = distance;
			kind = p.kind;
		}
	}
	if (kind < 0) {
		return 0;
	}
	const bool scoop = kind == 1 || kind == 2;
	const double radius = kind == 1 ? 0.5 : kind == 2 ? 0.42 : 1.1;
	const Vector velocity{direction[0] * 5, direction[1] * 5 + 1.5, direction[2] * 5};
	int64_t count = 0;
	for (Point &p : points_) {
		if (!p.alive || (scoop && p.kind != kind)) {
			continue;
		}
		const double distance = square_distance(widen(p.x), hit);
		if (distance > radius * radius) {
			continue;
		}
		if (scoop) {
			p.alive = false;
		} else {
			const double gain = 1.0 - std::sqrt(distance) / radius;
			for (int axis = 0; axis < 3; ++axis) {
				p.v[axis] = static_cast<float>(p.v[axis] + velocity[axis] * gain);
			}
		}
		++count;
	}
	if (count > 0) {
		awake_ = true;
		still_ = 0;
	}
	return count;
}

void MpmSolver::write_rows(float *output) const {
	std::copy(rest_rows_.begin(), rest_rows_.end(), output);
	for (std::size_t i = 0; i < points_.size(); ++i) {
		const Point &p = points_[i];
		float *row = output + i * stride;
		for (int axis = 0; axis < 3; ++axis) {
			row[row_pos[axis]] = p.x[axis];
		}
		if (!p.alive) {
			row[15] = 0.0f;
		}
		if (p.kind < 2) {
			Symmetric rest;
			for (int k = 0; k < 6; ++k) {
				rest[k] = row[row_cov[k]];
			}
			Symmetric covariance = congruence(widen(p.shape), rest);
			for (int k = 0; k < 6; ++k) {
				row[row_cov[k]] = static_cast<float>(covariance[k]);
			}
			for (int k = 0; k < 3; ++k) {
				constexpr std::array<int, 3> coefficient{1, 2, 4};
				row[row_cov_mirror[k]] = static_cast<float>(covariance[coefficient[k]]);
			}
		}
	}
}

} // namespace ink
