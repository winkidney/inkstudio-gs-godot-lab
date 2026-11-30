#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <span>
#include <vector>

namespace ink {

using Vector = std::array<double, 3>;

// One native solver for the authored Soft Things scene. Rows keep their Ink
// identities even when a scoop removes points from the material.
class MpmSolver {
public:
	bool configure(std::span<const float> rows, std::span<const int32_t> kinds,
			std::span<const float> solid);
	bool step_tick(const Vector &ball_center, const Vector &ball_velocity);
	int64_t poke(const Vector &hit, const Vector &direction);
	std::size_t row_float_count() const { return rest_rows_.size(); }
	void write_rows(float *output) const;

private:
	struct Point {
		std::array<float, 3> x{}, v{};
		std::array<float, 9> affine{};
		std::array<float, 6> strain{1, 0, 0, 1, 0, 1};
		std::array<float, 9> shape{1, 0, 0, 0, 1, 0, 0, 0, 1};
		int32_t kind = 0;
		bool alive = true;
	};

	struct Node {
		float mass = 0;
		float grip = 0;
		std::array<float, 3> v{};
	};

	void substep(double dt, const Vector &ball_center, const Vector &ball_velocity);

	std::vector<Point> points_;
	std::vector<float> rest_rows_;
	std::vector<float> solid_;
	std::vector<Node> grid_;
	std::vector<int> occupied_;
	double substep_size_ = 0.0;
	double accumulator_ = 0.0;
	int still_ = 0;
	bool awake_ = true;
};

} // namespace ink
