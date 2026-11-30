#pragma once

#include "mpm_solver.hpp"

namespace ink {

// Paint and carrier presentation for the GPU Burn scene. Cells, fuel,
// ordered propagation, freezing and spawn requests come from RenderingDevice.
class BurnPresenter {
public:
	bool configure(std::span<const float> authored, std::span<const float> ground,
			std::span<const float> obstacle);
	bool advance(int64_t tick, std::span<const int32_t> changes);
	bool ingest(std::span<const int32_t> changes);
	std::array<float, 4> pick(const Vector &origin, const Vector &direction) const;
	std::size_t draw_count(bool soft) const;
	void write_draw(float *rows, bool soft, const Vector &back) const;
	const std::vector<float> &ink_rows() const { return rows_; }
	double dusk() const { return dusk_; }

private:
	struct Particle {
		Vector p{}, v{};
		double life = 0, max = 0, size = 0;
		bool smoke = false;
	};
	struct Field {
		Vector low{}, step{};
		std::array<int, 3> dim{};
		std::vector<float> data;
		double sample(double x, double y, double z, double outside) const;
	};
	void dirty(int i);
	void cell_dirty(int c);
	void light_update();
	void stage_control(double dt);
	void paint();
	void emit(int cell);
	void particles(double dt);
	double rand();
	double between(double a, double b) { return a + (b - a) * rand(); }
	Vector center(int cell) const;

	int count_ = 0, pool_ = 0, cell_count_ = 0, next_ = 0;
	int hot_count_ = 0, tick_ = -1;
	std::array<int, 3> dim_{};
	Vector low_{}, lamp_{}, hot_center_{};
	double span_ = 0, radius_ = 0, strength_ = 0, dusk_ = 0, spring_v_ = 0, control_ = 0, time_ = 0;
	uint32_t rng_ = 0;
	bool light_dirty_ = false;
	std::vector<float> rest_, rows_, material_;
	std::vector<int> heads_, links_, palette_, palette_index_, motion_index_, dirty_, hard_, soft_;
	std::vector<uint8_t> dirty_flag_;
	std::vector<uint32_t> cells_;
	std::vector<std::vector<int>> ramps_;
	std::vector<Particle> carriers_;
	std::vector<int> spawn_;
	Field height_, obstacle_;
};

} // namespace ink
