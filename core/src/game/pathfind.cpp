#include "pathfind.h"

#include "scene.h"
#include "collision.h"

#include <unordered_set>
#include <algorithm>
#include <functional>
#include <climits>
#include <cmath>
#include <queue>

namespace sw::game {

namespace {

uint64_t key2(int x, int y) { return (uint64_t(uint32_t(x)) << 32) | uint32_t(y); }

struct Node {
	int x, y, z;
};

uint64_t key3(int x, int y, int z) {
	// 21 bits each, offset so negative values fit
	return (uint64_t(uint32_t(x + (1 << 20)) & 0x1fffff) << 42) | (uint64_t(uint32_t(y + (1 << 20)) & 0x1fffff) << 21) |
		   (uint64_t(uint32_t(z + (1 << 20)) & 0x1fffff));
}

int floor_div(int a, int b) { return a >= 0 ? a / b : -((-a + b - 1) / b); }

}  // namespace

NavGrid::NavGrid(const std::vector<NavCell> &cells, int headroom, int climb) : headroom_(headroom), climb_(climb) {
	add(cells, {0, 0, 0}, {0, 0, 0, 1});
}

void NavGrid::put_bits(Column &col, int level, uint64_t f, uint64_t k, bool guess) {
	if (!k) return;
	col.stand_ok = false;
	for (auto &l : col.levels)
		if (l.first == level) {
			uint64_t add_k = k & (guess ? ~l.second.second : ~l.second.second | l.guess);  // keep what is there (first wins), a guess aside
			l.second.first = (l.second.first & ~add_k) | (f & add_k), l.second.second |= add_k;
			l.guess = guess ? l.guess | add_k : l.guess & ~add_k;
			return;
		}
	col.levels.push_back({level, {f & k, k}, 0, guess ? k : 0});
}

void NavGrid::put_solid(Column &col, int z) {
	int level = floor_div(z, 64);
	uint64_t bit = uint64_t(1) << (z - level * 64);
	col.stand_ok = false;
	for (auto &l : col.levels)
		if (l.first == level) {
			l.second.first &= ~bit, l.second.second |= bit, l.forced |= bit, l.guess &= ~bit;
			return;
		}
	col.levels.push_back({level, {0, bit}, bit});
}

namespace {
std::array<float, 3> qrot(const std::array<float, 4> &q, const std::array<float, 3> &v) {
	// v + 2 w (u x v) + 2 u x (u x v), u = (x, y, z)
	float ux = q[0], uy = q[1], uz = q[2], w = q[3];
	float cx = uy * v[2] - uz * v[1], cy = uz * v[0] - ux * v[2], cz = ux * v[1] - uy * v[0];
	float dx = uy * cz - uz * cy, dy = uz * cx - ux * cz, dz = ux * cy - uy * cx;
	return {v[0] + 2 * (w * cx + dx), v[1] + 2 * (w * cy + dy), v[2] + 2 * (w * cz + dz)};
}
}  // namespace

NavGrid::Column &NavGrid::Near::at(NavGrid &g, int x, int y) {
	if (!col || x != cx || y != cy) col = &g.cols_[key2(x, y)], cx = x, cy = y;
	return *col;
}

bool NavGrid::lay(Laying &l, const std::function<bool()> &enough) {
	const auto &meshes = *l.meshes;
	const auto &place = l.place;
	const bool floors = l.floors;
	size_t &set = l.set;
	Near near;   // the last column: a triangle's samples mostly fall in one after another
	size_t looked = 0;
	// asked every few triangles, so that asking costs nothing
	auto stop = [&] { return enough && (++looked & 63) == 0 && enough(); };
	// W6q. HYPOTHESIS: a building's floor is in its collision, not in navigation cells. Upward
	// solid triangles of placed props become floor first: the voxel under the surface solid, the
	// headroom over it free where nothing said otherwise. Walls follow and win.
	if (floors && l.pass == 0)
		for (; l.mesh < meshes.size(); ++l.mesh, l.triangle = 0) {
			auto &m = meshes[l.mesh];
			for (; l.triangle < m.triangles.size(); ++l.triangle) {
				if (stop()) return false;
				const size_t t = l.triangle;
				// props' triangles carry game flags 0 (their mesh's uFlags says solid); scenes' 64
				if (t >= m.game_flags.size() || (m.game_flags[t] != 0 && !(m.game_flags[t] & COLLISION_SOLID))) continue;
				std::array<float, 3> v[3];
				for (int k = 0; k < 3; ++k) v[k] = place(m.vertices[m.triangles[t][size_t(k)]]);
				float ax = v[1][0] - v[0][0], ay = v[1][1] - v[0][1], az = v[1][2] - v[0][2];
				float bx = v[2][0] - v[0][0], by = v[2][1] - v[0][1], bz = v[2][2] - v[0][2];
				float nx = ay * bz - az * by, ny = az * bx - ax * bz, nz = ax * by - ay * bx;
				float nl = std::sqrt(nx * nx + ny * ny + nz * nz);
				if (nl <= 0 || nz / nl < 0.7f) continue;
				float longest = 0;
				for (int k = 0; k < 3; ++k) {
					auto &p = v[k], &q = v[(k + 1) % 3];
					longest = std::max(longest, std::hypot(p[0] - q[0], p[1] - q[1]));
				}
				int n = std::max(1, int(std::ceil(longest / (STEP * 0.4f))));
				if (n > 400) continue;
				int hx = INT_MIN, hy = 0, hg = 0;   // the place whose height was noted last
				for (int i = 0; i <= n; ++i)
					for (int j = 0; i + j <= n; ++j) {
						float fa = float(i) / float(n), fb = float(j) / float(n), fc = 1 - fa - fb;
						int x = int(std::floor((v[0][0] * fc + v[1][0] * fa + v[2][0] * fb) / STEP));
						int y = int(std::floor((v[0][1] * fc + v[1][1] * fa + v[2][1] * fb) / STEP));
						int g = int(std::lround((v[0][2] * fc + v[1][2] * fa + v[2][2] * fb) / STEP));  // first air voxel
						if (x != hx || y != hy || g != hg) {
							// the triangle's plane at the column's middle
							hx = x, hy = y, hg = g;
							note_height(x, y, g, v[0][2] - (nx * ((float(x) + 0.5f) * STEP - v[0][0]) + ny * ((float(y) + 0.5f) * STEP - v[0][1])) / nz);
						}
						// a level plate only: ramps laid over stairs are what one walks on
						if (l.helper && nz / nl > 0.99f) {
							bool under = false;
							for (int z = l.yields ? g - 1 : g - 1 - climb_; z > g - 1 - headroom_ && !under; --z) under = standable(x, y, z);
							if (under) continue;
						}
						auto &col = near.at(*this, x, y);
						put_solid(col, g - 1);
						for (int z = g; z < g + headroom_; ++z) {
							int lv = floor_div(z, 64);
							put_bits(col, lv, uint64_t(1) << (z - lv * 64), uint64_t(1) << (z - lv * 64), true);
						}
						++floor_voxels;
					}
			}
		}
	if (l.pass == 0) l.pass = 1, l.mesh = 0, l.triangle = 0;
	const float D = STEP * 0.4f;  // sample spacing on a triangle
	for (; l.mesh < meshes.size(); ++l.mesh, l.triangle = 0) {
		auto &m = meshes[l.mesh];
		// W6u: a placed prop's mesh lower than STEP_OVER from its bottom to its top (a sill, a floor
		// beam, a stair's plank) is stepped over: its top is a floor (above), its sides close nothing.
		// A voxel is 0.5 m, so the sides of a 0.2 m beam that crosses a voxel's edge would otherwise
		// stand as a 1 m wall.
		bool low = false;
		if (floors && !m.vertices.empty()) {
			float lo = place(m.vertices[0])[2], hi = lo;
			for (auto &q : m.vertices) {
				float z = place(q)[2];
				lo = std::min(lo, z), hi = std::max(hi, z);
			}
			low = hi - lo < STEP_OVER;
		}
		for (; l.triangle < m.triangles.size(); ++l.triangle) {
			if (stop()) return false;
			const size_t t = l.triangle;
			if (low && t < m.game_flags.size() && !(m.game_flags[t] & COLLISION_BLOCK)) continue;
			// W9a: only triangles that stop movement (bit 64 solid, bit 8 blocking); game flags 0
			// (most of a scene's mesh) leave the way free
			// placed props (floors set): their triangles carry game flags 0 and count too
			if (t >= m.game_flags.size() ||
				(!(m.game_flags[t] & (COLLISION_SOLID | COLLISION_BLOCK)) && !(floors && m.game_flags[t] == 0)))
				continue;
			std::array<float, 3> v[3];
			for (int k = 0; k < 3; ++k) v[k] = place(m.vertices[m.triangles[t][size_t(k)]]);
			// steep after placing: |normal z| < 0.7
			float ax = v[1][0] - v[0][0], ay = v[1][1] - v[0][1], az = v[1][2] - v[0][2];
			float bx = v[2][0] - v[0][0], by = v[2][1] - v[0][1], bz = v[2][2] - v[0][2];
			float nx = ay * bz - az * by, ny = az * bx - ax * bz, nz = ax * by - ay * bx;
			float nl = std::sqrt(nx * nx + ny * ny + nz * nz);
			if (nl <= 0 || std::fabs(nz / nl) >= 0.7f) continue;
			float longest = 0;
			for (int k = 0; k < 3; ++k) {
				auto &p = v[k], &q = v[(k + 1) % 3];
				longest = std::max(longest, std::hypot(p[0] - q[0], p[1] - q[1], p[2] - q[2]));
			}
			int n = std::max(1, int(std::ceil(longest / D)));
			if (n > 400) continue;  // a huge sheet (bounds): not an obstacle
			++obstacle_flags[(m.flags << 16) | (t < m.game_flags.size() ? m.game_flags[t] : 0xffff)];
			// Ours: a voxel is 0.5 m, so a lintel whose underside hangs 0.1 m into a voxel would take
			// the whole voxel from the doorway under it (a 2.9 m door over a floor at 0.6 m came out
			// 1.5 m high). The lowest voxel of a triangle at least a voxel tall counts only when the
			// triangle reaches below that voxel's middle.
			float tlo = std::min({v[0][2], v[1][2], v[2][2]}), thi = std::max({v[0][2], v[1][2], v[2][2]});
			bool tall = thi - tlo >= STEP;
			int64_t last = INT64_MIN;
			for (int i = 0; i <= n; ++i)
				for (int j = 0; i + j <= n; ++j) {
					float fa = float(i) / float(n), fb = float(j) / float(n), fc = 1 - fa - fb;
					int x = int(std::floor((v[0][0] * fc + v[1][0] * fa + v[2][0] * fb) / STEP));
					int y = int(std::floor((v[0][1] * fc + v[1][1] * fa + v[2][1] * fb) / STEP));
					int z = int(std::floor((v[0][2] * fc + v[1][2] * fa + v[2][2] * fb) / STEP));
					if (tall && (float(z) + 0.5f) * STEP < tlo) continue;
					// W6u2, ours: the same at the top of a thing one may walk on (eNavBehavior 0): a beam that ends below
					// the middle of a voxel does not fill it
					if (l.walked && (float(z) + 0.5f) * STEP > thi) continue;
					int64_t key = (int64_t(x) * 73856093) ^ (int64_t(y) * 19349663) ^ (int64_t(z) * 83492791);
					if (key == last) continue;
					last = key;
					put_solid(near.at(*this, x, y), z);
					++set;
				}
		}
	}
	return true;
}

size_t NavGrid::add_obstacles(const std::vector<CollisionMesh> &meshes, const std::array<float, 3> &position,
							  const std::array<float, 4> &rotation) {
	Laying l;
	if (!begin_obstacles(l, meshes, position, rotation)) return 0;
	lay(l);
	return l.set;
}

size_t NavGrid::add_obstacles_placed(const std::vector<CollisionMesh> &meshes, const std::array<float, 3> &ipos,
									 const std::array<float, 4> &irot, const std::array<float, 3> &iscale,
									 const std::array<float, 3> &position, const std::array<float, 4> &rotation) {
	Laying l;
	if (!begin_obstacles_placed(l, meshes, ipos, irot, iscale, position, rotation)) return 0;
	lay(l);
	return l.set;
}

size_t NavGrid::fill_placed(int shape, const std::array<float, 3> &center, const std::array<float, 3> &extent,
							const std::array<float, 3> &ipos, const std::array<float, 4> &irot, const std::array<float, 3> &iscale,
							const std::array<float, 3> &position, const std::array<float, 4> &rotation) {
	int turns;
	if (!quarter_turns(rotation, turns) || iscale[0] == 0 || iscale[1] == 0 || iscale[2] == 0) return 0;
	const float low = shape == 1 ? center[2] : center[2] - extent[2], high = center[2] + extent[2];
	std::array<float, 3> lo{INFINITY, INFINITY, INFINITY}, hi{-INFINITY, -INFINITY, -INFINITY};
	for (int k = 0; k < 8; ++k) {
		auto p = qrot(irot, {(center[0] + (k & 1 ? extent[0] : -extent[0])) * iscale[0], (center[1] + (k & 2 ? extent[1] : -extent[1])) * iscale[1],
							 (k & 4 ? high : low) * iscale[2]});
		p = {p[0] + ipos[0], p[1] + ipos[1], p[2] + ipos[2]};
		for (int r = 0; r < turns; ++r) p = {-p[1], p[0], p[2]};
		for (size_t i = 0; i < 3; ++i) lo[i] = std::min(lo[i], p[i] + position[i]), hi[i] = std::max(hi[i], p[i] + position[i]);
	}
	int from[3], to[3];
	for (size_t i = 0; i < 3; ++i) {
		if (!(hi[i] - lo[i] < 400 * STEP)) return 0;   // as the walls: a huge sheet is no obstacle
		from[i] = int(std::floor(lo[i] / STEP)), to[i] = int(std::floor(hi[i] / STEP));
	}
	const std::array<float, 4> back{-irot[0], -irot[1], -irot[2], irot[3]};
	size_t set = 0;
	Near near;
	for (int y = from[1]; y <= to[1]; ++y)
		for (int x = from[0]; x <= to[0]; ++x)
			for (int z = from[2]; z <= to[2]; ++z) {
				std::array<float, 3> p{(float(x) + 0.5f) * STEP - position[0], (float(y) + 0.5f) * STEP - position[1], (float(z) + 0.5f) * STEP - position[2]};
				for (int r = 0; r < turns; ++r) p = {p[1], -p[0], p[2]};
				p = qrot(back, {p[0] - ipos[0], p[1] - ipos[1], p[2] - ipos[2]});
				for (size_t i = 0; i < 3; ++i) p[i] /= iscale[i];
				if (p[2] < low || p[2] > high) continue;
				const float dx = p[0] - center[0], dy = p[1] - center[1];
				if (shape == 1 ? dx * dx + dy * dy > extent[0] * extent[0] : std::fabs(dx) > extent[0] || std::fabs(dy) > extent[1]) continue;
				put_solid(near.at(*this, x, y), z);
				++set;
			}
	return set;
}

bool NavGrid::begin_obstacles(Laying &l, const std::vector<CollisionMesh> &meshes, const std::array<float, 3> &position,
							  const std::array<float, 4> &rotation) {
	int turns;
	if (!quarter_turns(rotation, turns)) return false;
	l = Laying();
	l.meshes = &meshes;
	l.place = [turns, position](std::array<float, 3> p) {
		for (int r = 0; r < turns; ++r) p = {-p[1], p[0], p[2]};
		return std::array<float, 3>{p[0] + position[0], p[1] + position[1], p[2] + position[2]};
	};
	return true;
}

bool NavGrid::begin_obstacles_placed(Laying &l, const std::vector<CollisionMesh> &meshes, const std::array<float, 3> &ipos,
									 const std::array<float, 4> &irot, const std::array<float, 3> &iscale,
									 const std::array<float, 3> &position, const std::array<float, 4> &rotation) {
	int turns;
	if (!quarter_turns(rotation, turns)) return false;
	l = Laying();
	l.meshes = &meshes;
	l.floors = true;
	l.place = [=](std::array<float, 3> p) {
		p = qrot(irot, {p[0] * iscale[0], p[1] * iscale[1], p[2] * iscale[2]});
		p = {p[0] + ipos[0], p[1] + ipos[1], p[2] + ipos[2]};
		for (int r = 0; r < turns; ++r) p = {-p[1], p[0], p[2]};
		return std::array<float, 3>{p[0] + position[0], p[1] + position[1], p[2] + position[2]};
	};
	return true;
}

// Ours: the floor reaches DEPTH m to each side of the door, the jambs take JAMB m.
size_t NavGrid::open_doors() {
	const float DEPTH = 1.0f, JAMB = 0.25f;
	size_t n = 0;
	for (auto &d : doors) n += open_passage(d.center, d.extent, d.position, d.rotation, d.scale, d.chunk, d.chunk_rotation, DEPTH, JAMB);
	doors.clear();
	return n;
}

size_t NavGrid::open_passage(const std::array<float, 3> &center, const std::array<float, 3> &extent, const std::array<float, 3> &ipos,
							 const std::array<float, 4> &irot, const std::array<float, 3> &iscale, const std::array<float, 3> &position,
							 const std::array<float, 4> &rotation, float depth, float jamb) {
	int turns;
	if (!quarter_turns(rotation, turns)) return 0;
	auto place = [&](std::array<float, 3> p) {
		p = qrot(irot, {p[0] * iscale[0], p[1] * iscale[1], p[2] * iscale[2]});
		p = {p[0] + ipos[0], p[1] + ipos[1], p[2] + ipos[2]};
		for (int r = 0; r < turns; ++r) p = {-p[1], p[0], p[2]};
		return std::array<float, 3>{p[0] + position[0], p[1] + position[1], p[2] + position[2]};
	};
	float hx = std::max(extent[0], depth), hy = std::max(0.25f, extent[1] - jamb);
	// A box may reach under the ground (nine of the game's doors, by 0.5 to 5 m: a town's gate): the
	// door then stands on its own place, not on the box's bottom.
	const float bottom = center[2] - extent[2], sill = center[2] + extent[2] > 0 ? std::max(bottom, 0.0f) : bottom;
	// A way that is open already needs no opening: a door in no wall, set to shut a way for a while, may stand under
	// the floor (Kor Valar's DesignKit_InvisibleDoor, 0.9 m), and a floor at its foot would be a ditch across the hall.
	// Ours: it is open where a way 1 m wide leads through it from side to side, each step up or down one
	// voxel at most, on a floor from 1 m under its foot to 1.5 m over it. (A share of its columns would not do: a thin
	// wall is a fifth of them.)
	const float WAY = 1.0f;
	int lines = 0, open = 0, widest = 0;
	for (float ly = -hy; ly <= hy + 1e-3f; ly += STEP * 0.4f, ++lines) {
		std::vector<int> on;   // the heights that can be stood on here, reached from the near side
		bool first = true;
		for (float lx = -hx; lx <= hx + 1e-3f; lx += STEP * 0.4f) {
			auto w = place({center[0] + lx, center[1] + ly, sill});
			int x = int(std::floor(w[0] / STEP)), y = int(std::floor(w[1] / STEP)), g = int(std::lround(w[2] / STEP));
			std::vector<int> next;
			for (int z = g - 2; z <= g + 3 && !closed_.count(key2(x, y)); ++z)
				if (standable(x, y, z) && (first || std::any_of(on.begin(), on.end(), [&](int o) { return std::abs(o - z) <= 1; })))
					next.push_back(z);
			on = std::move(next), first = false;
			if (on.empty()) break;
		}
		open = on.empty() ? 0 : open + 1;
		widest = std::max(widest, open);
	}
	if (widest >= std::min(lines, int(std::lround(WAY / (STEP * 0.4f))))) return 0;
	// A box thicker than the floor laid through a wall is no leaf in one: it stands on the ground it shuts, which may slope
	// (four DesignKit_InvisibleDoor of 6 m round the pillar of the Deathspeaker's temple, 1254477, on a bank that falls by
	// 2.5 m: a level floor at their foot was a ditch there). Ours: such a one lays floor only where it finds none within
	// its height, from 1 m under its foot.
	const bool thick = extent[0] * std::abs(iscale[0]) > depth;
	const int tall = int(std::lround((center[2] + extent[2] - sill) * std::abs(iscale[2]) / STEP));
	std::unordered_set<uint64_t> done;
	if (thick)
		for (float lx = -hx; lx <= hx + 1e-3f; lx += STEP * 0.4f)
			for (float ly = -hy; ly <= hy + 1e-3f; ly += STEP * 0.4f) {
				auto w = place({center[0] + lx, center[1] + ly, sill});
				int x = int(std::floor(w[0] / STEP)), y = int(std::floor(w[1] / STEP)), g = int(std::lround(w[2] / STEP));
				for (int z = g - 2; z <= g + tall; ++z)
					if (standable(x, y, z)) {
						done.insert(key2(x, y));
						break;
					}
			}
	size_t n = 0;
	for (float lx = -hx; lx <= hx + 1e-3f; lx += STEP * 0.4f)
		for (float ly = -hy; ly <= hy + 1e-3f; ly += STEP * 0.4f) {
			auto w = place({center[0] + lx, center[1] + ly, sill});
			int x = int(std::floor(w[0] / STEP)), y = int(std::floor(w[1] / STEP)), g = int(std::lround(w[2] / STEP));
			if (!done.insert(key2(x, y)).second) continue;
			auto &col = cols_[key2(x, y)];
			put_solid(col, g - 1);
			note_height(x, y, g, w[2]);
			for (int z = g; z < g + headroom_ + 1; ++z) {
				int lv = floor_div(z, 64);
				uint64_t bit = uint64_t(1) << (z - lv * 64);
				bool found = false;
				for (auto &l : col.levels)
					if (l.first == lv) l.second.first |= bit, l.second.second |= bit, l.forced |= bit, l.guess &= ~bit, found = true;
				if (!found) col.levels.push_back({lv, {bit, bit}, bit});
			}
			col.stand_ok = false;
			++n;
		}
	return n;
}

bool NavGrid::quarter_turns(const std::array<float, 4> &rotation, int &turns) {
	float qx = rotation[0], qy = rotation[1], qz = rotation[2], qw = rotation[3];
	if (std::abs(qx) > 1e-3f || std::abs(qy) > 1e-3f) return false;
	float q = 2.0f * std::atan2(qz, qw) / 1.57079633f;
	turns = int(std::lround(q));
	if (std::abs(q - float(turns)) > 1e-3f) return false;
	turns = ((turns % 4) + 4) % 4;
	return true;
}

namespace {
// The cells of a field the game draws something of; empty when it is not told (W4e).
std::vector<uint8_t> drawn_cells(const SceneTerrain &t) {
	std::vector<uint8_t> drawn;
	if (!t.has_triangles) return drawn;
	drawn.assign(size_t(t.samples_x) * size_t(t.samples_y), 0);
	for (size_t k = 0; k + 2 < t.triangles.size(); k += 3) {
		uint32_t i = ~0u, j = ~0u;
		for (size_t n = 0; n < 3; ++n) i = std::min(i, t.triangles[k + n] % uint32_t(t.samples_x)), j = std::min(j, t.triangles[k + n] / uint32_t(t.samples_x));
		size_t at = size_t(j) * size_t(t.samples_x) + i;
		if (at < drawn.size()) drawn[at] = 1;
	}
	return drawn;
}

// Whether column (i, j) of the field, counted from its corner, lies in such a cell.
bool drawn_at(const std::vector<uint8_t> &drawn, const SceneTerrain &t, int i, int j) {
	if (drawn.empty()) return true;
	size_t si = size_t((float(i) + 0.5f) * NavGrid::STEP * float(t.density)), sj = size_t((float(j) + 0.5f) * NavGrid::STEP * float(t.density));
	size_t at = sj * size_t(t.samples_x) + si;
	return at < drawn.size() && drawn[at];
}
}  // namespace

bool NavGrid::add_terrain(const SceneTerrain &t, const std::array<float, 3> &position, const std::array<float, 4> &rotation, int depth,
						  int height) {
	int turns;
	// W4d: a prefab's field may be turned in the scene, and so may the scene's own smaller ones: add_field lays them
	if (t.water || t.nested || t.turned() || t.raw.empty() || !quarter_turns(rotation, turns)) return false;
	int ox = int(std::lround(position[0] / STEP)), oy = int(std::lround(position[1] / STEP));
	int x0 = int(std::floor(t.position[0] / STEP)), y0 = int(std::floor(t.position[1] / STEP));
	int nx = int(std::lround(t.size_x / STEP)), ny = int(std::lround(t.size_y / STEP));
	const std::vector<uint8_t> drawn = t.density > 0 ? drawn_cells(t) : std::vector<uint8_t>();
	for (int j = 0; j < ny; ++j)
		for (int i = 0; i < nx; ++i) {
			if (!drawn_at(drawn, t, i, j)) continue;
			int lx = x0 + i, ly = y0 + j, wx = lx, wy = ly;
			float h = position[2] + t.position[2] + t.raw_at((float(lx) + 0.5f) * STEP, (float(ly) + 0.5f) * STEP) * terrain_unit;
			int g = int(std::lround(h / STEP));  // first air voxel: the ground's top rounded to a voxel face
			for (int k = 0; k < turns; ++k) {
				int rx = -wy - 1, ry = wx;
				wx = rx, wy = ry;
			}
			auto &col = cols_[key2(wx + ox, wy + oy)];
			note_height(wx + ox, wy + oy, g, h);
			for (int z = g - depth; z < g + height; ++z) {
				int lv = floor_div(z, 64), v = z - lv * 64;
				put_bits(col, lv, z >= g ? uint64_t(1) << v : 0, uint64_t(1) << v);
			}
		}
	return true;
}

bool NavGrid::add_surface(const SceneTerrain &t, const std::array<float, 3> &position, const std::array<float, 4> &rotation) {
	int turns;
	if (t.water || t.nested || t.turned() || t.raw.empty() || t.density <= 0 || !quarter_turns(rotation, turns)) return false;
	const std::vector<uint8_t> drawn = drawn_cells(t);
	int ox = int(std::lround(position[0] / STEP)), oy = int(std::lround(position[1] / STEP));
	int x0 = int(std::floor(t.position[0] / STEP)), y0 = int(std::floor(t.position[1] / STEP));
	int nx = int(std::lround(t.size_x / STEP)), ny = int(std::lround(t.size_y / STEP));
	for (int j = 0; j < ny; ++j)
		for (int i = 0; i < nx; ++i) {
			if (!drawn_at(drawn, t, i, j)) continue;
			int wx = x0 + i, wy = y0 + j;
			float h = position[2] + t.position[2] + t.raw_at((float(wx) + 0.5f) * STEP, (float(wy) + 0.5f) * STEP) * terrain_unit;
			int z = int(std::lround(h / STEP)) - 1, lv = floor_div(z, 64);
			for (int k = 0; k < turns; ++k) {
				int rx = -wy - 1, ry = wx;
				wx = rx, wy = ry;
			}
			put_bits(cols_[key2(wx + ox, wy + oy)], lv, 0, uint64_t(1) << (z - lv * 64));
		}
	return true;
}

bool NavGrid::add_field(const SceneTerrain &t, const std::array<float, 3> &position, const std::array<float, 4> &rotation) {
	if (t.water || t.density <= 0 || t.samples_x < 2 || t.samples_y < 2 || t.raw.size() < size_t(t.samples_x) * size_t(t.samples_y)) return false;
	std::vector<CollisionMesh> one(1);
	CollisionMesh &m = one[0];
	for (int j = 0; j < t.samples_y; ++j)
		for (int i = 0; i < t.samples_x; ++i)
			m.vertices.push_back({float(i) / float(t.density), float(j) / float(t.density), t.raw[size_t(j) * size_t(t.samples_x) + size_t(i)] * terrain_unit});
	auto face = [&](uint32_t a, uint32_t b, uint32_t c) {
		if (a >= m.vertices.size() || b >= m.vertices.size() || c >= m.vertices.size()) return;
		auto &p = m.vertices[a], &q = m.vertices[b], &r = m.vertices[c];
		if ((q[0] - p[0]) * (r[1] - p[1]) - (q[1] - p[1]) * (r[0] - p[0]) < 0) std::swap(b, c);   // its upper side up
		m.triangles.push_back({a, b, c});
	};
	if (t.has_triangles)
		for (size_t k = 0; k + 2 < t.triangles.size(); k += 3) face(t.triangles[k], t.triangles[k + 1], t.triangles[k + 2]);
	else
		for (int j = 0; j + 1 < t.samples_y; ++j)
			for (int i = 0; i + 1 < t.samples_x; ++i) {
				const uint32_t a = uint32_t(j * t.samples_x + i), b = a + uint32_t(t.samples_x);
				face(a, a + 1, b), face(a + 1, b + 1, b);
			}
	m.game_flags.assign(m.triangles.size(), COLLISION_SOLID);
	Laying l;
	if (!begin_obstacles_placed(l, one, t.position, t.rotation, {1, 1, 1}, position, rotation)) return false;
	return lay(l);
}

bool NavGrid::add(const std::vector<NavCell> &cells, const std::array<float, 3> &position, const std::array<float, 4> &rotation) {
	int turns;
	if (!quarter_turns(rotation, turns)) return false;
	int ox = int(std::lround(position[0] / STEP)), oy = int(std::lround(position[1] / STEP)), oz = int(std::lround(position[2] / STEP));
	const int N = NavCell::SIZE;
	for (auto &c : cells) {
		// vertical offset in voxels: the cell's level plus the scene's height, split into whole levels
		// when it is a multiple of 64 (otherwise bits shift across levels)
		for (int y = 0; y < N; ++y)
			for (int x = 0; x < N; ++x) {
				size_t i = size_t(y * N + x);
				if (!c.known[i]) continue;
				int lx = c.x * N + x, ly = c.y * N + y, wx = lx, wy = ly;
				// rotate the voxel centre (lx + 0.5, ly + 0.5) about the scene origin
				for (int t = 0; t < turns; ++t) {
					int nx = -wy - 1, ny = wx;
					wx = nx, wy = ny;
				}
				wx += ox, wy += oy;
				auto &col = cols_[key2(wx, wy)];
				int base = (c.level - 0x80) * 64 + oz;
				// store per 64-voxel level; a base that is not a multiple of 64 splits into two levels
				int lv = floor_div(base, 64), sh = base - lv * 64;
				auto put = [&](int level, uint64_t f, uint64_t k) { put_bits(col, level, f, k); };
				uint64_t f = c.free[i], k = c.known[i];
				if (sh == 0) put(lv, f, k);
				else {
					put(lv, f << sh, k << sh);
					put(lv + 1, f >> (64 - sh), k >> (64 - sh));
				}
			}
	}
	return true;
}

size_t NavGrid::keep_within(const std::array<float, 2> &from, const std::array<float, 2> &to) {
	size_t n = 0;
	for (auto it = cols_.begin(); it != cols_.end();) {
		float x = (float(int32_t(it->first >> 32)) + 0.5f) * STEP, y = (float(int32_t(uint32_t(it->first))) + 0.5f) * STEP;
		if (x < from[0] || y < from[1] || x > to[0] || y > to[1]) it = cols_.erase(it), ++n;
		else ++it;
	}
	return n;
}

void NavGrid::open_unmapped(std::vector<uint8_t> &mask, int w, int h, float size_x, float size_y, int sides, uint8_t open_from) {
	const float UNMAPPED = 10.0f;
	if (w <= 0 || h <= 0 || mask.size() < size_t(w) * size_t(h)) return;
	int row0 = h, row1 = -1, col0 = w, col1 = -1;
	for (int r = 0; r < h; ++r)
		for (int c = 0; c < w; ++c)
			if (mask[size_t(r) * size_t(w) + size_t(c)] >= open_from) row0 = std::min(row0, r), row1 = std::max(row1, r), col0 = std::min(col0, c), col1 = std::max(col1, c);
	if (row1 < 0) {
		std::fill(mask.begin(), mask.end(), uint8_t(255));
		return;
	}
	auto open = [&](int r0, int r1, int c0, int c1) {
		for (int r = r0; r < r1; ++r)
			for (int c = c0; c < c1; ++c) mask[size_t(r) * size_t(w) + size_t(c)] = 255;
	};
	const float by_row = size_x / float(h), by_col = size_y / float(w);
	if ((sides & 1) && float(row0) * by_row > UNMAPPED) open(0, row0, 0, w);
	if ((sides & 2) && float(h - 1 - row1) * by_row > UNMAPPED) open(row1 + 1, h, 0, w);
	if ((sides & 8) && float(col0) * by_col > UNMAPPED) open(0, h, 0, col0);
	if ((sides & 4) && float(w - 1 - col1) * by_col > UNMAPPED) open(0, h, col1 + 1, w);
}

size_t NavGrid::close_by_mask(const std::array<float, 2> &origin, const std::array<float, 2> &size, int w, int h, const uint8_t *mask, uint8_t open_from) {
	if (w <= 0 || h <= 0 || size[0] <= 0 || size[1] <= 0 || !mask) return 0;
	size_t n = 0;
	int x0 = int(std::lround(origin[0] / STEP)), y0 = int(std::lround(origin[1] / STEP));
	const int nx = int(std::lround(size[0] / STEP)), ny = int(std::lround(size[1] / STEP));
	for (int j = 0; j < ny; ++j)
		for (int i = 0; i < nx; ++i) {
			// the column's middle in the mask's oblong, 0..1; the mask's column runs along +y, its row along +x
			float fx = (float(i) + 0.5f) / float(nx), fy = (float(j) + 0.5f) / float(ny);
			int col = std::min(w - 1, int(fy * float(w))), row = std::min(h - 1, int(fx * float(h)));
			if (mask[size_t(row) * size_t(w) + size_t(col)] >= open_from) continue;
			if (closed_.insert(key2(x0 + i, y0 + j)).second) ++n;
		}
	return n;
}

size_t NavGrid::open_box(const std::array<float, 3> &at, const std::array<float, 4> &q, float half_x, float half_y) {
	if (closed_.empty()) return 0;
	const float yaw = 2.0f * std::atan2(q[2], q[3]), c = std::cos(yaw), s = std::sin(yaw), far = std::hypot(half_x, half_y) + STEP;
	const int x0 = int(std::floor((at[0] - far) / STEP)), x1 = int(std::ceil((at[0] + far) / STEP));
	const int y0 = int(std::floor((at[1] - far) / STEP)), y1 = int(std::ceil((at[1] + far) / STEP));
	size_t n = 0;
	for (int i = x0; i <= x1; ++i)
		for (int j = y0; j <= y1; ++j) {
			const float dx = (float(i) + 0.5f) * STEP - at[0], dy = (float(j) + 0.5f) * STEP - at[1];
			// half a column more: boxes set side by side leave a hand's breadth between them
			if (std::abs(dx * c + dy * s) <= half_x + STEP * 0.5f && std::abs(dy * c - dx * s) <= half_y + STEP * 0.5f) n += closed_.erase(key2(i, j));
		}
	return n;
}

size_t NavGrid::open_round(const std::vector<std::array<float, 2>> &places, float radius) {
	if (closed_.empty()) return 0;
	const int r = int(std::ceil(radius / STEP));
	size_t n = 0;
	for (auto &p : places) {
		const int x = int(std::floor(p[0] / STEP)), y = int(std::floor(p[1] / STEP));
		for (int i = -r; i <= r; ++i)
			for (int j = -r; j <= r; ++j)
				if (std::hypot(float(i), float(j)) * STEP <= radius) n += closed_.erase(key2(x + i, y + j));
	}
	return n;
}

size_t NavGrid::open_pinches() {
	std::vector<uint64_t> found;
	auto stand = [&](int x, int y) -> const Column * {
		auto it = cols_.find(key2(x, y));
		if (it == cols_.end()) return nullptr;
		if (!it->second.stand_ok) make_stand(it->second);
		return &it->second;
	};
	auto at = [](const Column *c, int z) {
		const int lv = floor_div(z, 64);
		for (auto &l : c->stand)
			if (l.first == lv) return ((l.second >> (z - lv * 64)) & 1) != 0;
		return false;
	};
	auto near_to = [&](const Column *c, int z) { return c && (at(c, z) || at(c, z - 1) || at(c, z + 1)); };
	auto open = [&](int x, int y) { return !closed_.count(key2(x, y)); };
	for (auto &kv : cols_) {
		if (!closed_.count(kv.first)) continue;
		const int x = int(int32_t(kv.first >> 32)), y = int(int32_t(kv.first & 0xffffffffu));
		const Column *own = nullptr;
		for (int q = 0; q < 4; ++q) {
			const int sx = q & 1 ? 1 : -1, sy = q & 2 ? 1 : -1;
			if (!open(x + sx, y) || !open(x, y + sy)) continue;
			const Column *a = stand(x + sx, y), *b = stand(x, y + sy);
			if (!a || !b || a->stand.empty() || b->stand.empty()) continue;
			if (!own) own = stand(x, y);
			const Column *over = open(x + sx, y + sy) ? stand(x + sx, y + sy) : nullptr;
			bool is = false;
			for (auto &l : own->stand)
				for (int v = 0; v < 64 && !is; ++v)
					if ((l.second >> v) & 1) {
						const int z = l.first * 64 + v;
						is = near_to(a, z) && near_to(b, z) && !near_to(over, z);
					}
			if (is) {
				found.push_back(kv.first);
				break;
			}
		}
	}
	for (uint64_t k : found) closed_.erase(k);
	return found.size();
}

uint64_t NavGrid::fingerprint() const {
	auto mix = [](uint64_t h, uint64_t v) {
		h ^= v + 0x9e3779b97f4a7c15ull + (h << 6) + (h >> 2);
		h *= 0xff51afd7ed558ccdull;
		return h ^ (h >> 32);
	};
	uint64_t sum = 0;   // a sum: the columns stand in no order
	for (auto &c : cols_) {
		uint64_t levels = 0;
		for (auto &l : c.second.levels) levels += mix(mix(mix(1, uint64_t(int64_t(l.first))), l.second.first), l.second.second);
		sum += mix(mix(2, c.first), levels);
	}
	for (uint64_t k : closed_) sum += mix(3, k);
	return sum;
}

bool NavGrid::same(const NavGrid &o) const {
	if (cols_.size() != o.cols_.size() || closed_ != o.closed_ || links_ != o.links_) return false;
	for (auto &c : cols_) {
		auto it = o.cols_.find(c.first);
		if (it == o.cols_.end() || it->second.levels.size() != c.second.levels.size()) return false;
		for (size_t i = 0; i < c.second.levels.size(); ++i) {
			auto &a = c.second.levels[i], &b = it->second.levels[i];
			if (a.first != b.first || a.second != b.second) return false;
		}
	}
	return true;
}

NavPiece NavGrid::piece() const {
	NavPiece p;
	size_t n = 0;
	for (auto &c : cols_) n += c.second.levels.size();
	p.keys.reserve(cols_.size()), p.from.reserve(cols_.size() + 1), p.levels.reserve(n);
	for (auto &c : cols_) {
		p.keys.push_back(c.first);
		p.from.push_back(uint32_t(p.levels.size()));
		for (auto &l : c.second.levels) p.levels.push_back({l.first, l.second.first, l.second.second, l.forced, l.guess});
	}
	p.from.push_back(uint32_t(p.levels.size()));
	p.closed.assign(closed_.begin(), closed_.end());
	p.obstacle_flags = obstacle_flags;
	p.floor_voxels = floor_voxels;
	p.links = links_;
	p.doors = doors;
	if (!own_heights_.empty()) {
		std::vector<std::pair<uint64_t, int8_t>> all(own_heights_.begin(), own_heights_.end());
		std::sort(all.begin(), all.end());
		auto h = std::make_shared<NavHeights>();
		h->places.reserve(all.size()), h->off.reserve(all.size());
		for (auto &a : all) h->places.push_back(a.first), h->off.push_back(a.second);
		p.heights = std::move(h);
	}
	return p;
}

void NavGrid::note_height(int x, int y, int z, float height) {
	const float off = std::clamp(height / STEP - float(z), -1.0f, 1.0f);
	auto at = own_heights_.emplace(height_key(x, y, z), int8_t(-127)).first;
	at->second = std::max(at->second, int8_t(std::lround(off * 127)));   // boards on the ground: the upper one is stood on
}

float NavGrid::height_of(int x, int y, int z) const {
	// The game's own floor may lie a voxel off the ground's: the noted height nearest to this one, no farther than a
	// voxel and a half. Up to it all is air (one stands here: no ceiling lies between); down, only the floor's own voxel.
	const float MOST = 1.5f;
	float nearest = 0;
	bool any = false;
	for (int dz : {0, 1, -1, 2}) {
		const uint64_t k = height_key(x, y, z + dz);
		int best = INT_MIN;
		if (auto it = own_heights_.find(k); it != own_heights_.end()) best = it->second;
		for (auto &h : heights_) {
			auto it = std::lower_bound(h->places.begin(), h->places.end(), k);
			if (it != h->places.end() && *it == k) best = std::max(best, int(h->off[size_t(it - h->places.begin())]));
		}
		const float off = float(dz) + float(best) / 127;
		if (best != INT_MIN && std::abs(off) <= MOST && (!any || std::abs(off) < std::abs(nearest))) nearest = off, any = true;
	}
	return (float(z) + nearest) * STEP;
}

bool NavGrid::top_height(int x, int y, int z, float &height) const {
	bool any = false;
	for (int dz = 1; dz >= -3; --dz) {
		const uint64_t k = height_key(x, y, z + dz);
		int best = INT_MIN;
		if (auto it = own_heights_.find(k); it != own_heights_.end()) best = it->second;
		for (auto &h : heights_) {
			auto it = std::lower_bound(h->places.begin(), h->places.end(), k);
			if (it != h->places.end() && *it == k) best = std::max(best, int(h->off[size_t(it - h->places.begin())]));
		}
		if (best == INT_MIN) continue;
		const float at = (float(z + dz) + float(best) / 127) * STEP;
		if (!any || at > height) height = at;
		any = true;
	}
	return any;
}

bool NavGrid::steps(int x, int y, int z, int x2, int y2, int z2) const {
	if (std::abs(z - z2) <= climb_) return true;
	if (std::abs(z - z2) > climb_ + 1) return false;
	if (z < z2) std::swap(x, x2), std::swap(y, y2), std::swap(z, z2);
	float up;
	return top_height(x, y, z, up) && up - height_of(x2, y2, z2) <= float(climb_) * STEP + 0.05f;
}

bool NavGrid::ground_at(const std::array<float, 3> &p, float &z) const {
	std::array<int, 3> c;
	if (!snap(p, c, 0)) return false;
	const float own = height_of(c[0], c[1], c[2]);
	const float fx = p[0] / STEP - 0.5f, fy = p[1] / STEP - 0.5f;
	const int x0 = int(std::floor(fx)), y0 = int(std::floor(fy));
	z = 0;
	for (int k = 0; k < 4; ++k) {
		const int x = x0 + (k & 1), y = y0 + (k >> 1);
		float h = own;   // (nobody stands there: a wall, an edge)
		for (int dz : {0, 1, -1})
			if (standable(x, y, c[2] + dz)) {
				h = height_of(x, y, c[2] + dz);
				break;
			}
		z += h * ((k & 1) ? fx - float(x0) : 1 - fx + float(x0)) * ((k >> 1) ? fy - float(y0) : 1 - fy + float(y0));
	}
	return true;
}

bool NavGrid::add_piece(const NavPiece &p, size_t &at, size_t &closed, const std::function<bool()> &enough) {
	for (; at < p.keys.size(); ++at) {
		if ((at & 1023) == 1023 && enough && enough()) return false;
		Column &col = cols_[p.keys[at]];
		col.stand_ok = false;
		for (uint32_t i = p.from[at]; i < p.from[at + 1]; ++i) {
			auto &a = p.levels[i];
			bool found = false;
			for (auto &l : col.levels)
				if (l.first == a.level) {
					const uint64_t said = a.known & ~a.guess;
					uint64_t takes = (a.known & ~l.second.second) | (said & l.guess) | a.forced;
					l.second.first = (l.second.first & ~takes) | (a.free & takes);
					l.second.second |= a.known;
					l.forced |= a.forced;
					l.guess = (l.guess & ~takes) | (a.guess & takes);
					found = true;
					break;
				}
			if (!found) col.levels.push_back({a.level, {a.free, a.known}, a.forced, a.guess});
		}
	}
	for (uint64_t k : p.closed) closed += closed_.insert(k).second;
	for (auto &kv : p.obstacle_flags) obstacle_flags[kv.first] += kv.second;
	floor_voxels += p.floor_voxels;
	for (auto &l : p.links) add_link(l);
	doors.insert(doors.end(), p.doors.begin(), p.doors.end());
	if (p.heights) heights_.push_back(p.heights);
	return true;
}

thread_local bool NavGrid::over_dark_ = false;

std::vector<std::array<int, 2>> NavGrid::dark_of(const std::vector<std::array<float, 3>> &path) const {
	std::vector<std::array<int, 2>> out;
	for (auto &p : path) {
		const std::array<int, 2> c{int(std::floor(p[0] / STEP)), int(std::floor(p[1] / STEP))};
		if (closed_.count(key2(c[0], c[1]))) out.push_back(c);
	}
	return out;
}

const NavGrid::Column *NavGrid::column(int x, int y) const {
	if (!over_dark_ && !closed_.empty() && closed_.count(key2(x, y))) return nullptr;
	auto it = cols_.find(key2(x, y));
	return it == cols_.end() ? nullptr : &it->second;
}

bool NavGrid::free(int x, int y, int z) const {
	auto c = column(x, y);
	if (!c) return false;
	int lv = floor_div(z, 64), v = z - lv * 64;
	for (auto &l : c->levels)
		if (l.first == lv) return ((l.second.second >> v) & 1) && ((l.second.first >> v) & 1);
	return false;
}

bool NavGrid::solid(int x, int y, int z) const {
	auto c = column(x, y);
	if (!c) return false;
	int lv = floor_div(z, 64), v = z - lv * 64;
	for (auto &l : c->levels)
		if (l.first == lv) return ((l.second.second >> v) & 1) && !((l.second.first >> v) & 1);
	return false;
}

void NavGrid::make_stand(const Column &col) const {
	// per level, as 64-bit words: a free voxel, a solid one right below (possibly in the level
	// below), and no solid voxel in the next headroom - 1 above (possibly in the level above)
	auto solid_word = [&](int lv) -> uint64_t {
		for (auto &l : col.levels)
			if (l.first == lv) return l.second.second & ~l.second.first;
		return 0;
	};
	col.stand.clear();
	for (auto &l : col.levels) {
		int lv = l.first;
		uint64_t F = l.second.first & l.second.second, S = solid_word(lv), Sd = solid_word(lv - 1), Su = solid_word(lv + 1);
		uint64_t w = F & ((S << 1) | (Sd >> 63));
		for (int k = 1; k < headroom_ && w; ++k) w &= ~((S >> k) | (k ? Su << (64 - k) : 0));
		if (w) col.stand.push_back({lv, w});
	}
	col.stand_ok = true;
}
void NavGrid::stand_all() {
	if (!closed_.empty()) open_pinches();
	for (auto &kv : cols_)
		if (!kv.second.stand_ok) make_stand(kv.second);
	ends_ = all_ends();
	stands_all_ = true;
}

bool NavGrid::roomy(const std::array<int, 3> &from, size_t enough, std::unordered_set<uint64_t> &narrow) const {
	if (narrow.count(key3(from[0], from[1], from[2]))) return false;
	std::unordered_set<uint64_t> met{key3(from[0], from[1], from[2])};
	std::vector<std::array<int, 3>> open{from};
	for (size_t i = 0; i < open.size(); ++i) {
		if (open.size() >= enough) return true;
		const auto n = open[i];
		for (auto &d : {std::array<int, 2>{1, 0}, {-1, 0}, {0, 1}, {0, -1}})
			for (int dz = -climb_ - 1; dz <= climb_ + 1; ++dz) {
				const std::array<int, 3> q{n[0] + d[0], n[1] + d[1], n[2] + dz};
				if (standable(q[0], q[1], q[2]) && steps(n[0], n[1], n[2], q[0], q[1], q[2]) && met.insert(key3(q[0], q[1], q[2])).second) open.push_back(q);
			}
	}
	narrow.insert(met.begin(), met.end());
	return false;
}

bool NavGrid::link_ends(const NavLink &l, std::array<int, 3> &from, std::array<int, 3> &to) const {
	if (l.way.size() < 2) return false;
	if (l.kind == TRAVERSAL_BOSS_DOOR) return door_ends(l, from, to);
	if (l.kind == TRAVERSAL_BOSS_DOOR_OUT) {
		NavLink in = l;
		std::reverse(in.way.begin(), in.way.end());
		return door_ends(in, to, from);
	}
	auto flat = [](const std::array<float, 3> &a, const std::array<float, 3> &b) {
		return (a[0] - b[0]) * (a[0] - b[0]) + (a[1] - b[1]) * (a[1] - b[1]);
	};
	auto nearest = [&](const std::array<float, 3> &p, const std::array<float, 3> &other, std::array<int, 3> &out) {
		const int cx = int(std::floor(p[0] / STEP)), cy = int(std::floor(p[1] / STEP)), cz = int(std::lround(p[2] / STEP));
		// a ladder's two ends may stand over one another: there the height alone tells them apart
		const bool apart = flat(p, other) > STEP * STEP;
		// by height first: half a metre to the side is a step, half a metre up may be the top of what one crawls under
		std::vector<std::pair<std::array<float, 2>, std::array<int, 3>>> places;
		for (int dy = -LINK_REACH; dy <= LINK_REACH; ++dy)
			for (int dx = -LINK_REACH; dx <= LINK_REACH; ++dx)
				for (int dz = -LINK_RISE; dz <= LINK_RISE; ++dz) {
					if (!standable(cx + dx, cy + dy, cz + dz)) continue;
					auto q = place({cx + dx, cy + dy, cz + dz});
					if (apart && flat(q, p) >= flat(q, other)) continue;
					places.push_back({{std::round(std::fabs(q[2] - p[2]) / STEP), flat(q, p)}, {cx + dx, cy + dy, cz + dz}});
				}
		if (places.empty()) return false;
		std::stable_sort(places.begin(), places.end(), [](auto &x, auto &y) { return x.first < y.first; });
		out = places[0].second;
		std::unordered_set<uint64_t> narrow;   // the places of the shelves met already
		for (auto &c : places)
			if (roomy(c.second, LINK_ROOM, narrow)) {
				out = c.second;
				break;
			}
		return true;
	};
	return nearest(l.way.front(), l.way.back(), from) && nearest(l.way.back(), l.way.front(), to) && from != to;
}

bool NavGrid::door_ends(const NavLink &l, std::array<int, 3> &from, std::array<int, 3> &to) const {
	const auto &door = l.way.front();
	if (!snap(l.way.back(), to)) return false;
	std::unordered_set<uint64_t> within{key3(to[0], to[1], to[2])};   // what one walks to from its other end
	std::vector<std::array<int, 3>> open{to};
	for (size_t i = 0; i < open.size(); ++i) {
		const auto n = open[i];
		for (auto &d : {std::array<int, 2>{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) {
			if (std::abs(n[0] + d[0] - to[0]) > DOOR_ROUND || std::abs(n[1] + d[1] - to[1]) > DOOR_ROUND) continue;
			for (int dz = -climb_ - 1; dz <= climb_ + 1; ++dz) {
				const std::array<int, 3> q{n[0] + d[0], n[1] + d[1], n[2] + dz};
				if (standable(q[0], q[1], q[2]) && steps(n[0], n[1], n[2], q[0], q[1], q[2]) && within.insert(key3(q[0], q[1], q[2])).second) open.push_back(q);
			}
		}
	}
	const int cx = int(std::floor(door[0] / STEP)), cy = int(std::floor(door[1] / STEP)), cz = int(std::lround(door[2] / STEP));
	std::vector<std::pair<float, std::array<int, 3>>> places;
	for (int dy = -DOOR_REACH; dy <= DOOR_REACH; ++dy)
		for (int dx = -DOOR_REACH; dx <= DOOR_REACH; ++dx)
			for (int dz = -LINK_RISE; dz <= LINK_RISE; ++dz)
				if (dx * dx + dy * dy <= DOOR_REACH * DOOR_REACH && standable(cx + dx, cy + dy, cz + dz) && !within.count(key3(cx + dx, cy + dy, cz + dz)))
					places.push_back({float(dx * dx + dy * dy + dz * dz), {cx + dx, cy + dy, cz + dz}});
	std::stable_sort(places.begin(), places.end(), [](auto &x, auto &y) { return x.first < y.first; });
	std::unordered_set<uint64_t> narrow;
	for (auto &p : places)
		if (roomy(p.second, LINK_ROOM, narrow)) {
			from = p.second;
			return true;
		}
	return false;
}

std::vector<NavGrid::Ends> NavGrid::all_ends() const {
	std::vector<Ends> out;
	for (size_t i = 0; i < links_.size(); ++i) {
		Ends e;
		e.link = i;
		if (link_ends(links_[i], e.from, e.to)) out.push_back(e);
	}
	return out;
}

std::vector<std::array<float, 3>> NavGrid::straight(const std::array<float, 3> &from, const std::array<float, 3> &to) const {
	std::vector<std::array<float, 3>> dense, out{from};
	line(from, to, &dense);   // (where it fails, what was walked till then is there)
	for (size_t i = 0; i < dense.size(); ++i)
		if (i % 4 == 3 || i + 1 == dense.size()) out.push_back(dense[i]);   // (a point every quarter voxel)
	return out;
}

bool NavGrid::standable(int x, int y, int z) const {
	// W6o: headroom needs no solid voxel; voxels the data leaves out (a level above that has no
	// cell) count as air
	auto c = column(x, y);
	if (!c) return false;
	if (!c->stand_ok) make_stand(*c);
	int lv = floor_div(z, 64), v = z - lv * 64;
	for (auto &l : c->stand)
		if (l.first == lv) return (l.second >> v) & 1;
	return false;
}

bool NavGrid::settle(const std::array<float, 3> &p, std::array<int, 3> &out, int reach) const {
	const int cx = int(std::floor(p[0] / STEP)), cy = int(std::floor(p[1] / STEP)), cz = int(std::floor(p[2] / STEP));
	std::vector<std::pair<float, std::array<int, 3>>> places;
	for (int dy = -reach; dy <= reach; ++dy)
		for (int dx = -reach; dx <= reach; ++dx) {
			auto col = column(cx + dx, cy + dy);
			if (!col) continue;
			for (auto &l : col->levels)
				for (int v = 0; v < 64; ++v) {
					const int z = l.first * 64 + v;
					if (standable(cx + dx, cy + dy, z)) places.push_back({float(dx * dx + dy * dy) + 0.01f * float(z - cz) * float(z - cz), {cx + dx, cy + dy, z}});
				}
		}
	std::stable_sort(places.begin(), places.end(), [](auto &a, auto &b) { return a.first < b.first; });
	std::unordered_set<uint64_t> narrow;
	for (auto &c : places)
		if (roomy(c.second, LINK_ROOM, narrow)) {
			out = c.second;
			return true;
		}
	return false;
}

bool NavGrid::snap(const std::array<float, 3> &p, std::array<int, 3> &out, int reach) const {
	// W6o: the nearest standing place within `reach` columns, at any height in those columns;
	// distance across counts far more than distance up or down (so a rough z is enough).
	int cx = int(std::floor(p[0] / STEP)), cy = int(std::floor(p[1] / STEP)), cz = int(std::floor(p[2] / STEP));
	float best = 1e30f;
	bool found = false;
	for (int dy = -reach; dy <= reach; ++dy)
		for (int dx = -reach; dx <= reach; ++dx) {
			auto col = column(cx + dx, cy + dy);
			if (!col) continue;
			for (auto &l : col->levels)
				for (int v = 0; v < 64; ++v) {
					int z = l.first * 64 + v;
					if (!((l.second.second >> v) & 1) || !((l.second.first >> v) & 1)) continue;
					if (!standable(cx + dx, cy + dy, z)) continue;
					float d = float(dx * dx + dy * dy) + 0.01f * float(z - cz) * float(z - cz);
					if (d < best) best = d, out = {cx + dx, cy + dy, z}, found = true;
				}
		}
	return found;
}

std::vector<std::array<float, 3>> NavGrid::find_path(const std::array<float, 3> &from, const std::array<float, 3> &to, size_t max_nodes,
													  float near_by, Found *found, std::vector<Crossing> *over, float dark) const {
	std::vector<std::array<float, 3>> path;
	struct Dark {
		const bool was = over_dark_;
		explicit Dark(bool on) { over_dark_ = on || was; }
		~Dark() { over_dark_ = was; }
	} through(dark > 0);
	auto tell = [&](size_t went, bool there) {
		if (found) found->expanded = went, found->reached = there, found->cut = false;
		else last_expanded = went, last_reached = there;
	};
	tell(0, false);
	if (over) over->clear();
	std::array<int, 3> s, g;
	if (!snap(from, s) || !snap(to, g)) return path;
	auto h = [&](int x, int y, int z) {
		float dx = float(std::abs(x - g[0])), dy = float(std::abs(y - g[1]));
		return std::max(dx, dy) + 0.41421356f * std::min(dx, dy) + 0.5f * float(std::abs(z - g[2]));
	};
	struct Open {
		float f;
		uint64_t k;
		bool operator<(const Open &o) const { return f > o.f; }
	};
	std::priority_queue<Open> open;
	struct Seen {
		float cost;
		uint64_t came;
	};
	std::unordered_map<uint64_t, Seen> seen;
	seen.reserve(1 << 16);
	auto node_of = [](uint64_t k) {
		return Node{int((k >> 42) & 0x1fffff) - (1 << 20), int((k >> 21) & 0x1fffff) - (1 << 20), int(k & 0x1fffff) - (1 << 20)};
	};
	std::unordered_multimap<uint64_t, Ends> leads;   // W6v: from which places a traversal leads, and where to
	if (over)
		for (auto &e : stands_all_ ? ends_ : all_ends()) leads.emplace(key3(e.from[0], e.from[1], e.from[2]), e);
	uint64_t sk = key3(s[0], s[1], s[2]), gk = key3(g[0], g[1], g[2]);
	seen[sk] = {0, sk};
	open.push({h(s[0], s[1], s[2]), sk});
	size_t expanded = 0;
	bool reached = false;
	while (!open.empty() && expanded < max_nodes) {
		auto cur = open.top();
		open.pop();
		if (cur.k == gk) {
			reached = true;
			break;
		}
		Node n = node_of(cur.k);
		float c0 = seen[cur.k].cost;
		if (cur.f > c0 + h(n.x, n.y, n.z) + 1e-4f) continue;  // stale entry
		++expanded;
		for (int dy = -1; dy <= 1; ++dy)
			for (int dx = -1; dx <= 1; ++dx) {
				if (!dx && !dy) continue;
				for (int i = -climb_; i <= climb_ + 2; ++i) {
					// (a voxel more, down then up, only where nothing nearer stands)
					const int dz = i <= climb_ ? i : i == climb_ + 1 ? -climb_ - 1 : climb_ + 1;
					int x = n.x + dx, y = n.y + dy, z = n.z + dz;
					if (!standable(x, y, z)) continue;
					if (i > climb_ && ((dx && dy) || !steps(n.x, n.y, n.z, x, y, z))) continue;
					// no corner cutting: both side columns need a standing place near this height
					if (dx && dy) {
						auto side = [&](int sx, int sy) {
							for (int e = -climb_; e <= climb_; ++e)
								if (standable(sx, sy, n.z + e)) return true;
							return false;
						};
						if (!side(n.x + dx, n.y) || !side(n.x, n.y + dy)) continue;
					}
					float step = (dx && dy ? 1.41421356f : 1.0f) + 0.5f * float(std::abs(dz));
					if (dark > 0 && closed_.count(key2(x, y))) step += dark;
					uint64_t k = key3(x, y, z);
					float c1 = c0 + step;
					auto it = seen.find(k);
					if (it != seen.end() && it->second.cost <= c1) continue;
					seen[k] = {c1, cur.k};
					open.push({c1 + h(x, y, z), k});
					break;  // one height per column and direction: the first that stands
				}
			}
		if (leads.empty()) continue;
		for (auto r = leads.equal_range(cur.k); r.first != r.second; ++r.first) {
			// as far as its way is long, and never less than walking there straight would cost (the search counts on that)
			auto &e = r.first->second;
			auto &way = links_[e.link].way;
			float step = 0;
			for (size_t i = 1; i < way.size(); ++i)
				step += std::hypot(way[i][0] - way[i - 1][0], way[i][1] - way[i - 1][1], way[i][2] - way[i - 1][2]) / STEP;
			const float ax = float(std::abs(e.to[0] - n.x)), ay = float(std::abs(e.to[1] - n.y));
			step = std::max(step, std::max(ax, ay) + 0.41421356f * std::min(ax, ay) + 0.5f * float(std::abs(e.to[2] - n.z)));
			uint64_t k = key3(e.to[0], e.to[1], e.to[2]);
			float c1 = c0 + step;
			auto it = seen.find(k);
			if (it != seen.end() && it->second.cost <= c1) continue;
			seen[k] = {c1, cur.k};
			open.push({c1 + h(e.to[0], e.to[1], e.to[2]), k});
		}
	}
	tell(expanded, reached);
	if (found) found->cut = !reached && !open.empty();
	if (reached_out && !found)
		for (auto &kv : seen) {
			Node n = node_of(kv.first);
			reached_out->push_back({n.x, n.y, n.z});
		}
	if (!reached && near_by > 0) {
		// by rings half a metre wide round the goal; in the nearest one, the shortest way
		int ring = 0;
		float cost = 0;
		uint64_t best = 0;
		bool any = false;
		for (auto &kv : seen) {
			Node n = node_of(kv.first);
			float dx = (float(n.x) + 0.5f) * STEP - to[0], dy = (float(n.y) + 0.5f) * STEP - to[1], dz = float(n.z) * STEP - to[2];
			if (dx * dx + dy * dy > near_by * near_by) continue;
			int r = int(std::sqrt(dx * dx + dy * dy + dz * dz) / 0.5f);
			if (any && (r > ring || (r == ring && (kv.second.cost > cost || (kv.second.cost == cost && kv.first > best))))) continue;
			any = true, ring = r, cost = kv.second.cost, best = kv.first;
		}
		if (any && best != sk) gk = best, reached = true;
	}
	if (!reached) return path;
	for (uint64_t k = gk;;) {
		Node n = node_of(k);
		path.push_back({(float(n.x) + 0.5f) * STEP, (float(n.y) + 0.5f) * STEP, float(n.z) * STEP});
		if (k == sk) break;
		uint64_t came = seen[k].came;
		if (!leads.empty()) {
			Node m = node_of(came);
			if (std::abs(m.x - n.x) > 1 || std::abs(m.y - n.y) > 1 || std::abs(m.z - n.z) > climb_ + 1)   // no step of walking
				for (auto r = leads.equal_range(came); r.first != r.second; ++r.first)
					if (auto &e = r.first->second; key3(e.to[0], e.to[1], e.to[2]) == k) {
						over->push_back({path.size(), e.link});   // counted from the end, turned about below
						break;
					}
		}
		k = came;
	}
	std::reverse(path.begin(), path.end());
	if (over) {
		std::reverse(over->begin(), over->end());
		for (auto &c : *over) c.at = path.size() - 1 - c.at;
	}
	return path;
}

bool NavGrid::line(const std::array<float, 3> &a, const std::array<float, 3> &b, std::vector<std::array<float, 3>> *out) const {
	float dx = b[0] - a[0], dy = b[1] - a[1];
	float len = std::sqrt(dx * dx + dy * dy);
	int n = std::max(1, int(std::ceil(len / (STEP * 0.25f))));
	int z = int(std::lround(a[2] / STEP));
	int px = int(std::floor(a[0] / STEP)), py = int(std::floor(a[1] / STEP));
	for (int i = 1; i <= n; ++i) {
		float t = float(i) / float(n);
		float x = a[0] + dx * t, y = a[1] + dy * t;
		int cx = int(std::floor(x / STEP)), cy = int(std::floor(y / STEP));
		if (cx != px || cy != py) {
			// a new column: the nearest floor within climb of the last; a diagonal move between
			// columns also needs both side columns (no corner cutting)
			int found = INT32_MIN;
			for (int e = 0; e <= climb_ + 1 && found == INT32_MIN; ++e)
				for (int sgn : {1, -1})
					if (standable(cx, cy, z + sgn * e) && (e <= climb_ || ((cx == px || cy == py) && steps(px, py, z, cx, cy, z + sgn * e)))) {
						found = z + sgn * e;
						break;
					}
			if (found == INT32_MIN) return false;
			if (cx != px && cy != py) {
				auto side = [&](int sx, int sy) {
					for (int e = -climb_; e <= climb_; ++e)
						if (standable(sx, sy, z + e)) return true;
					return false;
				};
				if (!side(cx, py) || !side(px, cy)) return false;
			}
			z = found, px = cx, py = cy;
		}
		if (out) out->push_back({x, y, float(z) * STEP});
	}
	return int(std::lround(b[2] / STEP)) == z;
}

std::vector<std::array<float, 3>> NavGrid::smooth(const std::vector<std::array<float, 3>> &path, std::vector<Crossing> *over) const {
	if (!over || over->empty()) return smooth_stretch(path);
	std::vector<std::array<float, 3>> out;   // each stretch between two traversals by itself
	size_t from = 0;
	for (size_t i = 0; i <= over->size(); ++i) {
		const size_t to = i < over->size() ? (*over)[i].at + 1 : path.size();
		auto s = smooth_stretch({path.begin() + std::ptrdiff_t(from), path.begin() + std::ptrdiff_t(to)});
		out.insert(out.end(), s.begin(), s.end());
		if (i < over->size()) (*over)[i].at = out.size() - 1;
		from = to;
	}
	return out;
}

std::vector<std::array<float, 3>> NavGrid::smooth_stretch(const std::vector<std::array<float, 3>> &path) const {
	if (path.size() < 3) return path;
	std::vector<std::array<float, 3>> dense{path.front()};
	size_t i = 0;
	while (i + 1 < path.size()) {
		size_t j = i + 1;
		// farthest reachable in a straight line (checked from the far end back: few long tries)
		// (at most 80 points ahead, 40 m or so, to bound the work on long paths)
		for (size_t k = std::min(path.size() - 1, i + 80); k > i + 1; --k)
			if (line(path[i], path[k], nullptr)) {
				j = k;
				break;
			}
		line(path[i], path[j], &dense);
		dense.back() = path[j];
		i = j;
	}
	// sample again every 0.5 m along the dense line
	std::vector<std::array<float, 3>> out{dense.front()};
	float carry = 0;
	for (size_t k = 1; k < dense.size(); ++k) {
		auto &p = dense[k - 1], &q = dense[k];
		carry += std::sqrt((q[0] - p[0]) * (q[0] - p[0]) + (q[1] - p[1]) * (q[1] - p[1]));
		if (carry >= STEP || k + 1 == dense.size()) out.push_back(q), carry = 0;
	}
	return out;
}

}  // namespace sw::game
