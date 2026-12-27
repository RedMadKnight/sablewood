// Our own dungeon layout generator over the game's tile pools (docs/11_dungeons.md), and the
// reader of those pools from the DependencyTable and the scenes. Header-only: swsurvey and the
// viewer include it; it needs nothing beyond swcore. The game
// builds dungeons on the server and its rules are not in the client files; only the pools (group
// 83, through the DependencyTable) and each tile's exits (SceneDefinition.eDRLGTileType) are. So
// this is a design of ours: an entrance, a main path, an end room, side branches, every exit
// joined to a matching exit.
//
// Grid: cells of `cell` metres (32 in all dungeons measured). Cell (i, j) lies at x = i * cell,
// y = j * cell. Exit bits, measured (DG2): N = 1 is the x- side, S = 2 x+, E = 4 y+, W = 8 y-.
#pragma once
#include <algorithm>
#include <cctype>
#include <cmath>
#include <set>
#include <array>
#include <cstdint>
#include <map>
#include <string>
#include <vector>

#include "../json.h"
#include "../storage.h"
#include "helper_tables.h"
#include "navigation.h"
#include "pathfind.h"
#include "record.h"
#include "sno_store.h"
#include "texture.h"
#include "types.h"

namespace sw::dungeon {

enum Side { XM = 0, XP = 1, YM = 2, YP = 3 };  // x-, x+, y-, y+
inline int side_of_bit(int bit) { return bit == 1 ? XM : bit == 2 ? XP : bit == 4 ? YP : YM; }
inline int bit_of_side(int s) { return s == XM ? 1 : s == XP ? 2 : s == YP ? 4 : 8; }
inline int opposite(int s) { return s ^ 1; }
inline const int DI[4] = {-1, 1, 0, 0}, DJ[4] = {0, 0, -1, 1};

enum class Role { Filler, Entrance, Arena, Boss, Transition, Poi, Perimeter };
inline const char *role_name(Role r) {
	switch (r) {
	case Role::Filler: return "filler";
	case Role::Entrance: return "entrance";
	case Role::Arena: return "arena";
	case Role::Boss: return "boss";
	case Role::Transition: return "transition";
	case Role::Poi: return "poi";
	case Role::Perimeter: return "perimeter";
	}
	return "?";
}

struct Tile {
	int32_t id = 0;
	std::string name;
	int mask = 0;      // eDRLGTileType
	int w = 1, h = 1;  // footprint in cells (x, y)
	Role role = Role::Filler;
	int32_t pool = 0;  // the group 83 id it came from
	// Its pool holds this tile alone, beside the pools of many: the room this dungeon is made for (the two of
	// CSD_Frac_GaleValley_OldMines hold the markers its quest names). Ours: such a tile is always placed.
	bool must = false;
	// For a tile bigger than one cell: which segment of each side its exit is on (the segment
	// with the most walkable edge, DG2); 0 for one-cell tiles.
	std::array<int, 4> exit_seg{0, 0, 0, 0};
	int exits() const { return (mask & 1) + (mask >> 1 & 1) + (mask >> 2 & 1) + (mask >> 3 & 1); }
};

struct Placed {
	size_t tile = 0;  // index into the tile list
	int i = 0, j = 0; // origin cell
	int variant = 0;  // the room's (Room), 0: none
};

// A room the quest in play needs, in the order it goes through them. One tile may be two rooms, each with other layers
// (Ancients_Ruins_NS_POI_HoldoutTunnel_01 of quest 486212: first the petals, then the holdout): `variant` tells them apart.
struct Room {
	int32_t tile = 0;     // the scene
	int in = 0, out = 0;  // sides (exit bits) he comes in by and leaves by, 0: any
	int variant = 0;
};

struct Layout {
	std::vector<Placed> placed;
	std::map<std::pair<int, int>, int> cell_owner;  // cell -> index into placed
	std::vector<std::string> notes;
	size_t joints = 0, bad_joints = 0, open_exits = 0;
	bool ok = false;
};

// Deterministic across compilers (std distributions are not).
struct Rng {
	uint64_t s;
	explicit Rng(uint64_t seed) : s(seed * 0x9E3779B97F4A7C15ull + 1) {}
	uint32_t next() {
		s ^= s << 13, s ^= s >> 7, s ^= s << 17;
		return uint32_t(s >> 11);
	}
	int below(int n) { return n <= 1 ? 0 : int(next() % uint32_t(n)); }
	bool chance(int percent) { return below(100) < percent; }
};

struct Params {
	int main_length = 10;   // cells on the main path between entrance and end room
	int branches = 3;       // side branches
	int branch_max = 3;     // cells per branch, at most
	int transition_pct = 30;
	int poi_pct = 20;
	int arena_branch_pct = 50;  // a branch ends in an arena when there is one
	bool perimeter = true;
	bool must = true;           // the tiles marked so are all placed
	std::vector<Room> rooms;    // with `must`: placed one after another along the main path
	bool ordered = true;        // a room beside the path comes before those the quest goes to after it
};

class Generator {
public:
	Generator(const std::vector<Tile> &tiles, const Params &p) : t_(tiles), p_(p) {}

	// Tries the parameters as given, then without branches, then with the end room straight on
	// the entrance (for small dungeons whose pools have no corridor tiles). `mode` in the notes says
	// which one gave the layout.
	Layout run(uint64_t seed, int tries = 50) {
		const int STEPS = 5;
		Params steps[STEPS] = {p_, p_, p_, p_, p_};
		steps[1].ordered = false;
		steps[2].must = false;
		steps[3].must = false, steps[3].branches = 0;
		steps[4].must = false, steps[4].branches = 0, steps[4].main_length = 0;
		const char *names[STEPS] = {"full", "its own rooms in any order", "without its own rooms", "no branches", "end room on the entrance"};
		bool any_must = false;
		for (auto &t : t_) any_must |= t.must;
		Layout first;
		for (int m = 0; m < STEPS; ++m) {
			if ((m == 1 && (!any_must || p_.rooms.size() < 2)) || (m == 2 && !any_must)) continue;   // (the same as the one before)
			Params keep = p_;
			p_ = steps[m];
			for (int k = 0; k < (m <= 1 && any_must ? tries * (p_.rooms.size() > 1 ? 40 : 8) : tries); ++k) {
				Layout l = attempt(seed * 1000 + uint64_t(k));
				if (l.ok) {
					p_ = keep;
					l.notes.push_back(std::string("mode: ") + names[m]);
					return l;
				}
				if (m == 0 && k == 0) first = l;
			}
			p_ = keep;
		}
		return first;
	}

private:
	const std::vector<Tile> &t_;
	Params p_;

	std::vector<size_t> of(Role r, int max_cells_w = 1000, int max_cells_h = 1000) const {
		std::vector<size_t> v;
		for (size_t k = 0; k < t_.size(); ++k)
			if (t_[k].role == r && t_[k].w <= max_cells_w && t_[k].h <= max_cells_h && !(p_.must && t_[k].must)) v.push_back(k);
		return v;
	}
	// The one-cell tile of a role with this exact mask; npos when none.
	size_t pick_cell(Role r, int mask, Rng &rng) const {
		std::vector<size_t> v;
		for (size_t k = 0; k < t_.size(); ++k)
			if (t_[k].role == r && t_[k].w == 1 && t_[k].h == 1 && t_[k].mask == mask && !(p_.must && t_[k].must)) v.push_back(k);
		return v.empty() ? size_t(-1) : v[size_t(rng.below(int(v.size())))];
	}
	// The cell just outside tile `k` placed at (i, j), through its exit on side s.
	void door(const Tile &t, int i, int j, int s, int &ii, int &jj, int &in_i, int &in_j) const {
		int seg = t.exit_seg[s];
		if (s == XM) in_i = i, in_j = j + seg;
		else if (s == XP) in_i = i + t.w - 1, in_j = j + seg;
		else if (s == YM) in_i = i + seg, in_j = j;
		else in_i = i + seg, in_j = j + t.h - 1;
		ii = in_i + DI[s], jj = in_j + DJ[s];
	}
	static bool free_rect(const Layout &l, int i, int j, int w, int h) {
		for (int a = 0; a < w; ++a)
			for (int b = 0; b < h; ++b)
				if (l.cell_owner.count({i + a, j + b})) return false;
		return true;
	}
	static void put(Layout &l, const std::vector<Tile> &t, size_t k, int i, int j) {
		int idx = int(l.placed.size());
		l.placed.push_back({k, i, j, 0});
		for (int a = 0; a < t[k].w; ++a)
			for (int b = 0; b < t[k].h; ++b) l.cell_owner[{i + a, j + b}] = idx;
	}
	// Places a tile of role r with one of its exits opening onto cell (pi, pj). Its other exits
	// get a reserved one-cell neighbour each, linked to it, which step 5 fills with a dead end.
	// Returns the placed index or -1.
	int attach_end(Layout &l, std::map<std::pair<int, int>, int> &link, Role r, int pi, int pj, Rng &rng) const {
		return attach_one(l, link, of(r), pi, pj, rng);
	}
	int attach_one(Layout &l, std::map<std::pair<int, int>, int> &link, std::vector<size_t> c, int pi, int pj, Rng &rng) const {
		for (int n = int(c.size()); n > 1; --n) std::swap(c[size_t(n - 1)], c[size_t(rng.below(n))]);
		std::stable_sort(c.begin(), c.end(), [&](size_t a, size_t b) { return t_[a].exits() < t_[b].exits(); });
		for (size_t k : c) {
			const Tile &t = t_[k];
			for (int s = 0; s < 4; ++s) {
				if (!(t.mask & bit_of_side(s))) continue;
				// door inside cell = (pi, pj) moved one step against s
				int in_i = pi - DI[s], in_j = pj - DJ[s];
				int seg = t.exit_seg[s];
				int i = in_i, j = in_j;
				if (s == XM) j -= seg;
				else if (s == XP) i -= t.w - 1, j -= seg;
				else if (s == YM) i -= seg;
				else i -= seg, j -= t.h - 1;
				if (!free_rect(l, i, j, t.w, t.h)) continue;
				// the other exits need free cells outside them
				bool room = true;
				std::vector<std::pair<std::pair<int, int>, int>> caps;
				for (int s2 = 0; s2 < 4 && room; ++s2) {
					if (s2 == s || !(t.mask & bit_of_side(s2))) continue;
					int oi, oj, a, b;
					door(t, i, j, s2, oi, oj, a, b);
					bool inside = oi >= i && oi < i + t.w && oj >= j && oj < j + t.h;
					if (inside || l.cell_owner.count({oi, oj})) room = false;
					caps.push_back({{oi, oj}, s2});
				}
				if (!room) continue;
				put(l, t_, k, i, j);
				link[{pi, pj}] |= bit_of_side(opposite(s));
				for (auto &cp : caps) {
					l.cell_owner[cp.first] = -1;
					link[cp.first] |= bit_of_side(opposite(cp.second));
				}
				return int(l.placed.size()) - 1;
			}
		}
		return -1;
	}

	Layout attempt(uint64_t seed) const {
		Rng rng(seed);
		Layout l;
		// links between one-cell path cells (and from end tiles into them): cell -> mask of sides used
		std::map<std::pair<int, int>, int> link;
		auto connect = [&](int i, int j, int s) {
			link[{i, j}] |= bit_of_side(s);
			link[{i + DI[s], j + DJ[s]}] |= bit_of_side(opposite(s));
		};

		// 1. entrance at (0, 0): an entrance tile with the fewest exits; without an entrance pool, a
		// one-cell dead end of another pool. One exit starts the main path; any other exit gets a
		// reserved cell (a dead end or more, filled in step 5).
		// an entrance the quest names is the entrance, unless the pool of entrances has others and this one stands alone
		std::vector<size_t> ent = of(Role::Entrance);
		if (ent.empty() && p_.must)
			for (size_t k = 0; k < t_.size(); ++k)
				if (t_[k].role == Role::Entrance) ent.push_back(k);
		// (the first room, when it is one of a pool of entrances; one alone in its pool is a room called so)
		if (p_.must && !p_.rooms.empty())
			for (size_t k = 0; k < t_.size(); ++k)
				if (t_[k].role == Role::Entrance && t_[k].id == p_.rooms[0].tile &&
					std::count_if(t_.begin(), t_.end(), [&](const Tile &o) { return o.pool == t_[k].pool; }) > 1)
					ent = {k};
		if (ent.empty()) {
			for (Role r : {Role::Filler, Role::Poi, Role::Arena, Role::Transition})
				for (size_t k : of(r, 1, 1))
					if (t_[k].exits() == 1) ent.push_back(k);
			if (!ent.empty()) l.notes.push_back("entrance: a dead end of another pool");
		}
		if (ent.empty()) {
			// one room and nothing to join it to (e.g. a boss arena world): place it alone
			std::vector<size_t> any;
			for (size_t k = 0; k < t_.size(); ++k)
				if (t_[k].role != Role::Perimeter) any.push_back(k);
			if (any.size() == 1 || (!any.empty() && of(Role::Filler).empty())) {
				put(l, t_, any[size_t(rng.below(int(any.size())))], 0, 0);
				l.notes.push_back("single room");
				l.ok = true;
				return l;
			}
			l.notes.push_back("no entrance tile");
			return l;
		}
		int fewest = 99;
		for (size_t k : ent) fewest = std::min(fewest, t_[k].exits());
		std::vector<size_t> best;
		for (size_t k : ent)
			if (t_[k].exits() == fewest) best.push_back(k);
		size_t ek = best[size_t(rng.below(int(best.size())))];
		put(l, t_, ek, 0, 0);
		int sides[4], ns = 0;
		for (int s2 = 0; s2 < 4; ++s2)
			if (t_[ek].mask & bit_of_side(s2)) sides[ns++] = s2;
		int es = sides[rng.below(ns)], ci, cj, ii, jj;
		for (int q = 0; q < ns; ++q) {
			if (sides[q] == es) continue;
			int oi, oj, a2, b2;
			door(t_[ek], 0, 0, sides[q], oi, oj, a2, b2);
			if (l.cell_owner.count({oi, oj})) return l;
			l.cell_owner[{oi, oj}] = -1;
			link[{oi, oj}] |= bit_of_side(opposite(sides[q]));
		}
		door(t_[ek], 0, 0, es, ci, cj, ii, jj);
		std::vector<std::pair<int, int>> path;
		if (p_.main_length == 0) {
			Role want = !of(Role::Boss).empty() ? Role::Boss : Role::Arena;
			if (of(want).empty() || attach_end(l, link, want, ii, jj, rng) < 0) {
				l.notes.push_back(std::string("no room for the ") + role_name(want) + " tile on the entrance");
				return l;
			}
			fill_and_check(l, link, rng);
			return l;
		}
		if (l.cell_owner.count({ci, cj})) return l;
		link[{ci, cj}] |= bit_of_side(opposite(es));
		path.push_back({ci, cj});
		l.cell_owner[{ci, cj}] = -1;  // reserved for a one-cell tile

		// 2. main path: a self-avoiding random walk
		for (int step = 1; step < p_.main_length; ++step) {
			auto [pi, pj] = path.back();
			int order[4] = {0, 1, 2, 3};
			for (int n = 4; n > 1; --n) std::swap(order[n - 1], order[rng.below(n)]);
			bool moved = false;
			for (int s : order) {
				int ni = pi + DI[s], nj = pj + DJ[s];
				if (l.cell_owner.count({ni, nj})) continue;
				connect(pi, pj, s);
				l.cell_owner[{ni, nj}] = -1;
				path.push_back({ni, nj});
				moved = true;
				break;
			}
			if (!moved) {
				l.notes.push_back("main path stuck");
				return l;
			}
		}

		// 3. end room on the last path cell: a boss room, else the dungeon's own room with one exit, else an arena
		struct Own {
			size_t k;
			Room room;
			int order = -1;  // its place among the rooms of the quest
		};
		std::vector<std::pair<int, size_t>> beside;  // [order, path cell] of the rooms put beside the main path
		std::vector<Own> own_ends, own_cells;
		if (p_.must) {
			auto add = [&](size_t k, const Room &r, int order = -1) {
				(t_[k].exits() == 1 || t_[k].w > 1 || t_[k].h > 1 ? own_ends : own_cells).push_back({k, r, order});
			};
			std::set<int32_t> had{t_[ek].id};
			for (auto &r : p_.rooms) {
				if (r.tile == t_[ek].id) {
					l.placed[0].variant = r.variant;
					continue;
				}
				for (size_t k = 0; k < t_.size(); ++k)
					if (t_[k].id == r.tile && t_[k].role != Role::Perimeter) {
						add(k, r, int(&r - p_.rooms.data())), had.insert(r.tile);
						break;
					}
			}
			for (size_t k = 0; k < t_.size(); ++k)
				if (t_[k].must && !had.count(t_[k].id)) add(k, Room());
		}
		auto attach_own = [&](Layout &to, std::map<std::pair<int, int>, int> &links, const Own &own, int pi, int pj, Rng &r) {
			int at = attach_one(to, links, {own.k}, pi, pj, r);
			if (at >= 0) to.placed[size_t(at)].variant = own.room.variant;
			return at;
		};
		{
			auto [pi, pj] = path.back();
			Role want = of(Role::Boss).empty() ? Role::Arena : Role::Boss;
			// (of its own rooms a boss's is the end)
			for (size_t n = 0; n < own_ends.size(); ++n)
				if (t_[own_ends[n].k].role == Role::Boss) std::swap(own_ends[n], own_ends.back()), want = Role::Arena;
			if (want != Role::Boss && !own_ends.empty()) {
				if (attach_own(l, link, own_ends.back(), pi, pj, rng) < 0) {
					l.notes.push_back("no room for its own end room");
					return l;
				}
				own_ends.pop_back();
			} else if (!of(want).empty() && attach_end(l, link, want, pi, pj, rng) < 0) {
				l.notes.push_back(std::string("no room for the ") + role_name(want) + " tile");
				return l;
			}
		}

		// the others of its own rooms that end a way, or are bigger than a cell: beside the main path
		for (auto &own : own_ends) {
			bool done = false;
			for (int tries = 0; tries < 12 && !done && path.size() > 2; ++tries) {
				// (a room to come after it needs path left: it goes beside the first half)
				bool more = false;
				for (auto &o : own_cells) more |= p_.ordered && own.order >= 0 && o.order > own.order;
				size_t at = 1 + size_t(rng.below(more ? std::max(1, (int(path.size()) - 2) / 2) : int(path.size()) - 2));
				auto [pi, pj] = path[at];
				done = attach_own(l, link, own, pi, pj, rng) >= 0;
				if (done && own.order >= 0) beside.push_back({own.order, at});
			}
			if (!done) {
				l.notes.push_back("no room for one of its own rooms");
				return l;
			}
		}

		// 4. branches from main path cells, each ending in a dead end or an arena
		for (int b = 0; b < p_.branches; ++b) {
			if (path.size() < 3) break;
			size_t from = 1 + size_t(rng.below(int(path.size()) - 2));
			auto [pi, pj] = path[from];
			int len = 1 + rng.below(p_.branch_max);
			for (int step = 0; step < len; ++step) {
				int order[4] = {0, 1, 2, 3};
				for (int n = 4; n > 1; --n) std::swap(order[n - 1], order[rng.below(n)]);
				bool moved = false;
				for (int s : order) {
					int ni = pi + DI[s], nj = pj + DJ[s];
					if (l.cell_owner.count({ni, nj})) continue;
					bool last = step == len - 1;
					if (last && !of(Role::Arena).empty() && rng.chance(p_.arena_branch_pct)) {
						if (attach_end(l, link, Role::Arena, pi, pj, rng) >= 0) break;
					}
					connect(pi, pj, s);
					l.cell_owner[{ni, nj}] = -1;
					pi = ni, pj = nj;
					moved = true;
					break;
				}
				if (!moved) break;
			}
		}

		// its own rooms of one cell with more exits: on the main path, where the ways are the room's
		// one after another, and none entered by the side one leaves it by
		size_t from = 0, left = own_cells.size();
		for (auto &own : own_cells) {
			--left;
			std::vector<size_t> fit;
			// not before the way to a room beside the path that the quest comes to first (a hall may be shut till its fight is over)
			size_t first = from;
			for (auto &b : beside)
				if (p_.ordered && own.order > b.first) first = std::max(first, b.second + 1);
			for (size_t c = first; c < path.size(); ++c) {
				if (l.cell_owner[path[c]] != -1 || link[path[c]] != t_[own.k].mask) continue;
				int side = opposite(es);
				if (c > 0)
					for (int s = 0; s < 4; ++s)
						if (path[c].first + DI[s] == path[c - 1].first && path[c].second + DJ[s] == path[c - 1].second) side = s;
				if (own.room.out & bit_of_side(side) || (own.room.in && !(own.room.in & bit_of_side(side)))) continue;
				fit.push_back(c);
			}
			if (fit.empty()) {
				l.notes.push_back("no place on the way for one of its own rooms");
				return l;
			}
			size_t at = fit[size_t(rng.below(int(fit.size() > left ? fit.size() - left : 1)))];
			auto c = path[at];
			l.cell_owner[c] = int(l.placed.size());
			l.placed.push_back({own.k, c.first, c.second, own.room.variant});
			if (own.room.variant) from = at + 1;
		}

		fill_and_check(l, link, rng);
		return l;
	}

	void fill_and_check(Layout &l, std::map<std::pair<int, int>, int> &link, Rng &rng) const {
		// 5. a one-cell tile for every reserved cell, its mask = its links
		for (auto &kv : l.cell_owner) {
			if (kv.second != -1) continue;
			int mask = link[kv.first];
			size_t k = size_t(-1);
			bool straight = mask == 3 || mask == 12;
			if (straight && rng.chance(p_.transition_pct)) k = pick_cell(Role::Transition, mask, rng);
			if (k == size_t(-1) && rng.chance(p_.poi_pct)) k = pick_cell(Role::Poi, mask, rng);
			if (k == size_t(-1)) k = pick_cell(Role::Filler, mask, rng);
			if (k == size_t(-1)) {
				l.notes.push_back("no filler tile with mask " + std::to_string(mask));
				return;
			}
			kv.second = int(l.placed.size());
			l.placed.push_back({k, kv.first.first, kv.first.second});
		}

		// 6. perimeter tiles around everything (they have no real exits: not checked as joints)
		if (p_.perimeter) {
			auto per = of(Role::Perimeter, 1, 1);
			if (!per.empty()) {
				std::vector<std::pair<int, int>> add;
				for (auto &kv : l.cell_owner)
					for (int a = -1; a <= 1; ++a)
						for (int b = -1; b <= 1; ++b) {
							std::pair<int, int> c{kv.first.first + a, kv.first.second + b};
							if (!l.cell_owner.count(c)) add.push_back(c);
						}
				for (auto &c : add)
					if (!l.cell_owner.count(c)) put(l, t_, per[size_t(rng.below(int(per.size())))], c.first, c.second);
			}
		}

		check(l);
		l.ok = l.bad_joints == 0 && l.open_exits == 0;
	}

	// Every exit of every non-perimeter tile must open onto a tile with the opposite exit on the
	// same cell boundary.
	void check(Layout &l) const {
		for (size_t n = 0; n < l.placed.size(); ++n) {
			const Placed &pl = l.placed[n];
			const Tile &t = t_[pl.tile];
			if (t.role == Role::Perimeter) continue;
			for (int s = 0; s < 4; ++s) {
				if (!(t.mask & bit_of_side(s))) continue;
				int oi, oj, in_i, in_j;
				door(t, pl.i, pl.j, s, oi, oj, in_i, in_j);
				auto it = l.cell_owner.find({oi, oj});
				if (it == l.cell_owner.end() || it->second < 0 || t_[l.placed[size_t(it->second)].tile].role == Role::Perimeter) {
					++l.open_exits;
					continue;
				}
				const Placed &q = l.placed[size_t(it->second)];
				const Tile &u = t_[q.tile];
				int os = opposite(s);
				bool good = false;
				if (u.mask & bit_of_side(os)) {
					int bi, bj, qi, qj;
					door(u, q.i, q.j, os, bi, bj, qi, qj);
					good = bi == in_i && bj == in_j;
				}
				++l.joints;
				if (!good) ++l.bad_joints;
			}
		}
	}
};

// ---- reading the pools (DG1, DG2)

using game::RecordReader;
using game::SnoStore;
using game::TypeDefs;

// DG2: walkable contact along each edge of a dungeon tile. The navigation's standable columns at
// the tile's heights are joined 4-way into regions; for the largest region we count, per side
// (x-, x+, y-, y+) and per cell-sized segment of that side, the columns within 1 m of the edge.
struct EdgeContact {
	std::array<std::vector<size_t>, 4> seg;  // per side, per segment
	size_t cells = 0;                        // navigation cells read
	bool map = false;                        // the tile's map was read and shows something
	std::array<bool, 4> shown{};             // per side: the map is open somewhere within 2 m of it
};
inline EdgeContact tile_edge_contact(SnoStore &st, const TypeDefs &defs, int32_t id, const json::Value &r, double cell = 32) {
	EdgeContact out;
	double tx = r.find("flTileX")->num, ty = r.find("flTileY")->num;
	int wcells = std::max(1, int(std::lround(tx / cell))), hcells = std::max(1, int(std::lround(ty / cell)));
	out.seg[0].assign(size_t(hcells), 0), out.seg[1].assign(size_t(hcells), 0);
	out.seg[2].assign(size_t(wcells), 0), out.seg[3].assign(size_t(wcells), 0);
	std::vector<game::NavCell> cells;
	try {
		cells = game::load_navigation(st, defs, id);
	} catch (...) {
		return out;
	}
	out.cells = cells.size();
	game::NavGrid g;
	g.add(cells, {0, 0, 0}, {0, 0, 0, 1});
	int nx = int(tx / game::NavGrid::STEP), ny = int(ty / game::NavGrid::STEP), per = int(cell / game::NavGrid::STEP);
	const json::Value *bb = r.find("aabbBounds");
	int z0 = -64, z1 = 64;
	if (bb && bb->find("wp") && bb->find("wvExt")) {
		double cz = bb->find("wp")->items[2].num, ez = bb->find("wvExt")->items[2].num;
		z0 = int(std::floor((cz - ez - 1) / game::NavGrid::STEP));
		z1 = int(std::ceil((cz + ez + 1) / game::NavGrid::STEP));
	}
	std::vector<int> reg(size_t(nx) * ny, -1);
	std::vector<char> ok(size_t(nx) * ny, 0);
	for (int y = 0; y < ny; ++y)
		for (int x = 0; x < nx; ++x)
			for (int z = z0; z <= z1; ++z)
				if (g.standable(x, y, z)) {
					ok[size_t(y) * nx + x] = 1;
					break;
				}
	// The game's own map of where one walks: the tile's minimap mask (texture mmap_<scene name>,
	// white where the way is open; rows run along +x, columns along +y, as NavGrid::close_by_mask
	// reads it). Dark columns are no way: a big room's wall has standing places in its cells along
	// the whole edge, and its door is where the mask is open. Ours: MASK_OPEN, the byte from which
	// a pixel is open (the same as the rule world.mask_open).
	const int MASK_OPEN = 77;
	try {
		auto se = st.toc().by_id(id);
		auto me = se ? st.toc().by_name(44, "mmap_" + se->name) : nullptr;
		auto mrec = me ? st.record(me->id) : decltype(st.record(0))();
		if (mrec) {
			RecordReader mr(defs);
			auto tex = game::Texture::from_record(me->id, mr.read_record(*mrec, st.record_format_hash(me->id)), *mrec);
			for (auto &lv : tex.levels) {
				if (lv.face != 0) continue;
				std::optional<Bytes> part;
				try {
					part = st.try_read(lv.part, me->id);
				} catch (const NotFoundError &) {
					continue;  // listed, not stored locally: a smaller level
				}
				if (!part) continue;
				auto rgba = game::decode_level(tex, lv, *part);
				int mw = int(lv.width), mh = int(lv.height);
				const int in = int(2.0f / game::NavGrid::STEP);
				for (int y = 0; y < ny; ++y)
					for (int x = 0; x < nx; ++x) {
						int mc = std::min(mw - 1, int((float(y) + 0.5f) / float(ny) * float(mw)));
						int mrow = std::min(mh - 1, int((float(x) + 0.5f) / float(nx) * float(mh)));
						if (rgba[(size_t(mrow) * mw + mc) * 4] < MASK_OPEN) {
							ok[size_t(y) * nx + x] = 0;
							continue;
						}
						out.map = true;
						if (x < in) out.shown[0] = true;
						if (x >= nx - in) out.shown[1] = true;
						if (y < in) out.shown[2] = true;
						if (y >= ny - in) out.shown[3] = true;
					}
				break;
			}
		}
	} catch (...) {
	}
	int best = -1, nreg = 0;
	size_t best_n = 0;
	std::vector<int> stack;
	for (int i = 0; i < nx * ny; ++i) {
		if (!ok[size_t(i)] || reg[size_t(i)] >= 0) continue;
		size_t n = 0;
		stack.push_back(i);
		reg[size_t(i)] = nreg;
		while (!stack.empty()) {
			int k = stack.back();
			stack.pop_back();
			++n;
			int x = k % nx, y = k / nx;
			const int nb[4][2] = {{x - 1, y}, {x + 1, y}, {x, y - 1}, {x, y + 1}};
			for (auto &q : nb) {
				if (q[0] < 0 || q[1] < 0 || q[0] >= nx || q[1] >= ny) continue;
				int j = q[1] * nx + q[0];
				if (ok[size_t(j)] && reg[size_t(j)] < 0) reg[size_t(j)] = nreg, stack.push_back(j);
			}
		}
		if (n > best_n) best_n = n, best = nreg;
		++nreg;
	}
	for (int y = 0; y < ny; ++y)
		for (int x = 0; x < nx; ++x) {
			if (reg[size_t(y) * nx + x] != best || best < 0) continue;
			size_t sy = std::min(size_t(y / per), size_t(hcells - 1)), sx = std::min(size_t(x / per), size_t(wcells - 1));
			if (x <= 1) out.seg[0][sy]++;
			if (x >= nx - 2) out.seg[1][sy]++;
			if (y <= 1) out.seg[2][sx]++;
			if (y >= ny - 2) out.seg[3][sx]++;
		}
	return out;
}

// The tiles of one dungeon world: its group 83 pools from the DependencyTable (and the pools those
// name), each pool's scenes with their exit masks, a role from the pool's scene names.
struct DungeonPools {
	std::vector<int32_t> pools;
	std::vector<Tile> tiles;
	std::map<int32_t, std::string> pool_role;
};
inline bool perimeter_name(const std::string &n) {
	std::string l = n;
	for (auto &c : l) c = char(std::tolower((unsigned char)c));
	return l.find("perimeter") != std::string::npos || l.find("filler") != std::string::npos;
}
// A pool's role from the names of its tiles, perimeter tiles left out (they are one per tile).
inline Role role_from_names(const std::vector<std::string> &names) {
	std::string all;
	for (auto &n : names) {
		std::string l = n;
		for (auto &c : l) c = char(std::tolower((unsigned char)c));
		all += l + " ";
	}
	auto has = [&](const char *k) { return all.find(k) != std::string::npos; };
	if (has("boss")) return Role::Boss;
	if (has("arena")) return Role::Arena;
	if (has("entrance")) return Role::Entrance;
	if (has("tr8")) return Role::Transition;
	if (has("poi") || has("flex")) return Role::Poi;
	return Role::Filler;
}
struct SceneTileCache {
	SnoStore &st;
	const TypeDefs &defs;
	RecordReader rr;
	std::map<int32_t, std::pair<bool, Tile>> cache;
	SceneTileCache(SnoStore &s, const TypeDefs &d) : st(s), defs(d), rr(d) {}
	// false when the scene has no record or no exit mask
	bool get(int32_t id, Tile &out) {
		auto it = cache.find(id);
		if (it != cache.end()) {
			out = it->second.second;
			return it->second.first;
		}
		Tile t;
		bool good = false;
		try {
			auto rec = st.record(id);
			if (rec) {
				json::Value r = rr.read_record(*rec, st.record_format_hash(id));
				const json::Value *m = r.find("eDRLGTileType");
				t.id = id;
				auto e = st.toc().by_id(id);
				t.name = e ? e->name : std::to_string(id);
				t.mask = m ? int(m->as_int()) : 0;
				t.w = std::max(1, int(std::lround(r.find("flTileX")->num / 32)));
				t.h = std::max(1, int(std::lround(r.find("flTileY")->num / 32)));
				good = t.mask >= 0 && t.mask < 16;  // 0: a filler with no exits (perimeter)
				if (good && (t.w > 1 || t.h > 1)) {
					EdgeContact ec = tile_edge_contact(st, defs, id, r);
					// A side the record gives as an exit and the tile's map shows shut is none (HYPOTHESIS): the chamber
					// of Inarius (type 15) has a wall at x-, the Monastery's hallway (type 3) nothing at x+.
					int shown = 0;
					for (int s = 0; s < 4; ++s) shown |= ec.map && ec.shown[size_t(s)] ? bit_of_side(s) : 0;
					if (t.mask & shown) t.mask &= shown;
					for (int s = 0; s < 4; ++s) {
						if (!(t.mask & bit_of_side(s))) continue;
						size_t best = 0;
						for (size_t k = 1; k < ec.seg[size_t(s)].size(); ++k)
							if (ec.seg[size_t(s)][k] > ec.seg[size_t(s)][best]) best = k;
						t.exit_seg[size_t(s)] = int(best);
					}
				}
			}
		} catch (...) {
			good = false;
		}
		cache[id] = {good, t};
		out = t;
		return good;
	}
};
inline DungeonPools dungeon_pools(int32_t world, const std::multimap<int32_t, tables::SnoRef> &edges, SceneTileCache &tc) {
	DungeonPools d;
	std::set<int32_t> seen;
	std::vector<int32_t> todo;
	auto range = edges.equal_range(world);
	for (auto it = range.first; it != range.second; ++it)
		if (it->second.group == 83) todo.push_back(it->second.id);
	while (!todo.empty()) {
		int32_t p = todo.back();
		todo.pop_back();
		if (!seen.insert(p).second) continue;
		d.pools.push_back(p);
		std::vector<Tile> ts;
		std::vector<std::string> names;
		auto r2 = edges.equal_range(p);
		for (auto it = r2.first; it != r2.second; ++it) {
			if (it->second.group == 83) todo.push_back(it->second.id);
			if (it->second.group != 33) continue;
			Tile t;
			if (!tc.get(it->second.id, t)) continue;
			ts.push_back(t);
			if (t.mask != 0 && !perimeter_name(t.name)) names.push_back(t.name);
		}
		Role role = role_from_names(names);
		d.pool_role[p] = role_name(role);
		for (auto &t : ts) {
			// a tile whose own name says its role keeps it (an entrance listed in an arena pool)
			Role own = role_from_names({t.name});
			t.role = t.mask == 0 || perimeter_name(t.name) ? Role::Perimeter : own != Role::Filler ? own : role;
			t.pool = p;
			d.tiles.push_back(t);
		}
	}
	std::sort(d.pools.begin(), d.pools.end());
	// the rooms of its own: a pool of one tile with exits, in a dungeon with fillers; the only entrance or boss room
	// is placed as such anyway
	std::map<int32_t, int> in_pool;
	std::map<Role, std::set<int32_t>> pools_of;
	size_t fillers = 0;
	for (auto &t : d.tiles) {
		if (t.role == Role::Perimeter) continue;
		in_pool[t.pool]++, pools_of[t.role].insert(t.pool);
		fillers += t.role == Role::Filler;
	}
	for (auto &t : d.tiles)
		t.must = fillers > 1 && t.role != Role::Perimeter && t.role != Role::Boss && in_pool[t.pool] == 1 &&
				 (t.role != Role::Entrance || pools_of[Role::Entrance].size() > 1);
	return d;
}
// Tiles that have to be there as well: the scenes whose layers the quest in play names (a scene in two pools once).
inline void need_tiles(std::vector<Tile> &tiles, const std::vector<int32_t> &scenes) {
	std::set<int32_t> had;
	for (auto &t : tiles)
		if (t.must) had.insert(t.id);
	for (auto &t : tiles)
		if (t.role != Role::Perimeter && std::find(scenes.begin(), scenes.end(), t.id) != scenes.end() && had.insert(t.id).second) t.must = true;
}
inline std::multimap<int32_t, tables::SnoRef> dungeon_edges(Storage &s) {
	auto dt = tables::DependencyTable::parse(s.read("base/DependencyTable.dat"));
	std::multimap<int32_t, tables::SnoRef> m;
	for (auto &e : dt.entries) {
		if (e.sno.group != 48 && e.sno.group != 83) continue;
		for (uint32_t k = 0; k < e.count; ++k) m.insert({e.sno.id, dt.refs[e.first + k]});
	}
	return m;
}
}  // namespace sw::dungeon
