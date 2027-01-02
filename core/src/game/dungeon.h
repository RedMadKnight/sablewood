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
#include <functional>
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
	// The world's only pool is a plan laid by hand and holds this tile (dungeon_pools): the plan stands alone if it can.
	bool plan = false;
	// For a tile bigger than one cell: which segment of each side its exit is on (the segment
	// with the most walkable edge, DG2); 0 for one-cell tiles.
	std::array<int, 4> exit_seg{0, 0, 0, 0};
	// The set of tiles it is of (SceneDefinition.snoAudioContext, "Tileset_Cave_Root"); 0: goes with any (tile_sets below)
	int32_t set = 0;
	// It joins two sets ("TT_Cave_Root_to_ProtoDun_Crypt_EW_01"): the set each exit belongs to (x-, x+, y-, y+)
	bool joins = false;
	std::array<int32_t, 4> exit_set{0, 0, 0, 0};
	// What the names of sets of one kind begin with ("ProtoDun_Crypt", "ProtoDun_Flooded"), as a number; 0: not told
	uint32_t kind = 0;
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
	bool apart = false;   // one comes there by a portal alone: it stands by itself, joined to nothing
	std::vector<std::pair<int, int>> beside;   // cells beyond it, from its corner, where its layer has things standing: floor is wanted there
	bool far = false;     // the quest comes to it to leave by it: of a pool of entrances it is the far end, not the way in
};

// How a tile agrees with what the plan's marker set has standing in a cell: the share of its people that have a floor of
// the tile under them, were the tile put there at height `z`.
struct Stands {
	int di = 0, dj = 0;   // the cell, from the corner of the room that lists the set
	size_t tile = 0;
	float z = 0, share = 0;
};
// The plan's room and what lies beside it, as the people who stand there tell (Generator::told_by).
struct Told {
	size_t room = 0;
	std::vector<Stands> tiles;
};

struct Layout {
	std::vector<Placed> placed;
	std::map<size_t, float> height;   // index into placed -> the height told for it
	std::map<std::pair<int, int>, int> cell_owner;  // cell -> index into placed
	std::vector<std::string> notes;
	std::map<std::pair<int, int>, int32_t> zone;  // cell -> the set of tiles there (only with more sets than one)
	size_t joints = 0, bad_joints = 0, open_exits = 0;
	size_t seams = 0;   // joints where two sets meet without a tile made for it
	size_t strange = 0; // those of them where the two sets are of two kinds (Tile.kind)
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
	bool opened = false;        // its own rooms before all: a way no tile of the path asks for is opened, the path is of any length
	bool loops = false;         // where no tile has the ways a cell needs one with more stands there, and they are led on until they meet
	bool share_out = true;      // where its sets of tiles find no parts of their own: laid so that they meet least; false: mixed cell by cell
	std::vector<Stands> halls;   // tiles bigger than a cell where the things of a room's layer stand on their floor; of which room (its variant):
	int halls_of = 0;
	// whether the floor goes on from a tile's exit into a tile laid by its things, at that cell (counted along the edge) of its side: a tile's
	// record of openings knows one cell of a side, and the arena of 2147562 is open along all 64 m
	std::function<bool(const Tile &, int side, const Tile &, int cell, float up)> goes_on;
	std::function<float(const Layout &)> liked;   // how much of what the layers of its rooms have standing beside them has a floor: of `looks` layouts the most
	std::function<void(Layout &)> mend;   // what is put right in each layout laid (tiles whose floors do not meet)
	int looks = 1;
	std::function<Told()> told;   // asked where a plan laid by hand does not fit together by its openings alone
	bool ordered = true;        // a room beside the path comes before those the quest goes to after it
};

class Generator {
public:
	Generator(const std::vector<Tile> &tiles, const Params &p) : t_(tiles), p_(p) {
		for (auto &t : t_)
			if (t.set && !t.joins) {
				sets_.insert(t.set);
				if (t.kind) kinds_[t.set] = t.kind;
			}
		// Two sets that only a tile bigger than a cell joins (Guulrahn's town and jail: TT_Step_City_to_Protodun_Jail_
		// NSEW_01, 64 x 64 m): the main path leads through it (big_). With three sets or more such a tile is not used.
		bool small = false;
		for (size_t k = 0; k < t_.size(); ++k) {
			if (!t_[k].joins || sets_.size() != 2) continue;
			bool both = true;
			for (int32_t s : sets_) both &= std::count(t_[k].exit_set.begin(), t_[k].exit_set.end(), s) > 0;
			if (!both) continue;
			if (t_[k].w > 1 || t_[k].h > 1) big_.push_back(k);
			else small = true;
		}
		if (small) big_.clear();
	}

	// Which tile lies in each cell beside a plan's room, of those that agree with who stands there: the most agreement in
	// all, with openings that meet. OURS: the measure (a tile the plan itself names counts 0.15 more, a metre off the room's
	// height 0.02 less, an opening onto a wall 1 less), and that a cell where no tile has four in ten of them stand is left.
	static std::vector<Stands> told_by(const std::vector<Stands> &all, const std::vector<Tile> &t) {
		std::map<std::pair<int, int>, std::map<size_t, std::pair<float, Stands>>> cells;
		std::set<std::pair<int, int>> good;
		for (auto &s : all) {
			if (s.share <= 0) continue;
			const float v = s.share + (t[s.tile].plan ? 0.15f : 0.0f) - 0.02f * std::fabs(s.z);
			auto &c = cells[{-s.dj, s.di}];
			auto it = c.find(s.tile);
			if (it == c.end() || v > it->second.first) c[s.tile] = {v, s};
			if (s.share >= 0.4f) good.insert({-s.dj, s.di});
		}
		struct Way {
			float v = 0;
			std::map<std::pair<int, int>, Stands> at;
		};
		std::vector<Way> ways(1);
		for (auto &c : cells) {
			if (!good.count(c.first)) continue;
			std::vector<Way> next;
			for (auto &w : ways)
				for (auto &o : c.second) {
					Way n = w;
					const Stands &s = o.second.second;
					n.v += o.second.first;
					for (int sd = 0; sd < 4; ++sd) {
						auto q = w.at.find({s.di + DI[sd], s.dj + DJ[sd]});
						if (q != w.at.end() && !(t[s.tile].mask & bit_of_side(sd)) != !(t[q->second.tile].mask & bit_of_side(opposite(sd)))) n.v -= 1;
					}
					n.at[{s.di, s.dj}] = s;
					next.push_back(std::move(n));
				}
			std::stable_sort(next.begin(), next.end(), [](const Way &a, const Way &b) { return a.v > b.v; });
			if (next.size() > 600) next.resize(600);
			ways = std::move(next);
		}
		std::vector<Stands> out;
		for (auto &s : ways[0].at) out.push_back(s.second);
		return out;
	}

	// Tries the parameters as given, then without branches, then with the end room straight on
	// the entrance (for small dungeons whose pools have no corridor tiles). `mode` in the notes says
	// which one gave the layout.
	Layout run(uint64_t seed, int tries = 50) {
		auto laid = [&](uint64_t s) {
			Layout l = lay(s, tries);
			if (l.ok && p_.mend) p_.mend(l);
			return l;
		};
		if (!p_.liked || p_.looks < 2) return laid(seed);
		// OURS: the lot is drawn more than once, the layout with the most of them on a floor is taken (the first, where they are even)
		Layout best;
		float most = -10;
		std::string as;
		auto mode = [](const Layout &l) {
			for (auto &n : l.notes)
				if (n.rfind("mode: ", 0) == 0) return n;
			return std::string();
		};
		for (int k = 0; k < p_.looks && most < 1; ++k) {
			Layout l = laid(seed + uint64_t(k) * 7919);
			if (k && (!l.ok || mode(l) != as)) continue;   // (only among those laid as the first was: all its own rooms in it)
			const float v = l.ok ? p_.liked(l) : 0;
			if (!k) as = mode(l);
			if (v > most) most = v, best = l;
			if (!l.ok) break;
		}
		char told[64];
		std::snprintf(told, sizeof told, "the best of its lots: %.0f%%", most * 100);
		best.notes.push_back(told);
		return best;
	}

	// Its big rooms whose place beside the quest's room is known (Params.halls): these first, then corridors to the cells where the
	// room's layer has things standing, all joined, its other rooms of its own behind openings of these. OURS.
	Layout by_halls(uint64_t seed) const {
		Rng rng(seed);
		Layout l;
		std::map<std::pair<int, int>, int> link;
		std::set<int32_t> had;
		auto open = [&](size_t n) {   // the cells behind a placed tile's exits
			const Placed q = l.placed[n];
			for (int s = 0; s < 4; ++s) {
				if (!(t_[q.tile].mask & bit_of_side(s))) continue;
				int oi, oj, a, b;
				door(t_[q.tile], q.i, q.j, s, oi, oj, a, b);
				if (!l.cell_owner.count({oi, oj})) l.cell_owner[{oi, oj}] = -1;
				link[{oi, oj}] |= bit_of_side(opposite(s));
			}
		};
		for (auto &r : p_.rooms)
			for (size_t k = 0; k < t_.size() && l.placed.empty() && r.variant == p_.halls_of; ++k)
				if (t_[k].id == r.tile && t_[k].role != Role::Perimeter) put(l, t_, k, 0, 0), l.placed[0].variant = r.variant, had.insert(r.tile);
		if (l.placed.empty()) return l;
		for (auto &h : p_.halls) {
			if (had.count(t_[h.tile].id) || !free_rect(l, h.di, h.dj, t_[h.tile].w, t_[h.tile].h)) continue;
			put(l, t_, h.tile, h.di, h.dj);
			l.height[l.placed.size() - 1] = h.z;
			for (auto &r : p_.rooms)
				if (r.tile == t_[h.tile].id) l.placed.back().variant = r.variant;
			had.insert(t_[h.tile].id);
		}
		if (l.placed.size() < 2) return l;
		l.height[0] = 0;
		for (size_t n = 0, all = l.placed.size(); n < all; ++n) open(n);
		cover(l, link, &rng);
		// what does not hang together yet is joined by the shortest way over free cells
		for (int left = 40;; --left) {
			std::set<std::pair<int, int>> in;
			std::vector<std::pair<int, int>> todo{{0, 0}};
			in.insert({0, 0});
			auto go = [&](std::pair<int, int> c) {
				if (in.insert(c).second) todo.push_back(c);
			};
			for (size_t n = 0; n < todo.size(); ++n) {
				const auto c = todo[n];
				const int at = l.cell_owner.at(c);
				if (at >= 0) {
					const Placed &q = l.placed[size_t(at)];
					const Tile &t = t_[q.tile];
					for (int a = 0; a < t.w; ++a)
						for (int b = 0; b < t.h; ++b) go({q.i + a, q.j + b});
					for (int s = 0; s < 4; ++s) {
						if (!(t.mask & bit_of_side(s))) continue;
						int oi, oj, a, b;
						door(t, q.i, q.j, s, oi, oj, a, b);
						go({oi, oj});
					}
				} else
					for (int s = 0; s < 4; ++s)
						if (link[c] & bit_of_side(s)) go({c.first + DI[s], c.second + DJ[s]});
			}
			std::map<std::pair<int, int>, int> from;
			std::vector<std::pair<int, int>> way;
			for (auto &c : in)
				if (l.cell_owner.at(c) == -1) way.push_back(c), from[c] = -1;
			if (in.size() == l.cell_owner.size()) break;
			for (size_t n = way.size(); n > 1; --n) std::swap(way[n - 1], way[size_t(rng.below(int(n)))]);
			bool met = false;
			for (size_t n = 0; n < way.size() && !met && way.size() < 3000; ++n)
				for (int s = 0; s < 4 && !met; ++s) {
					std::pair<int, int> o{way[n].first + DI[s], way[n].second + DJ[s]};
					auto it = l.cell_owner.find(o);
					if (from.count(o) || in.count(o) || (it != l.cell_owner.end() && it->second != -1)) continue;
					from[o] = opposite(s);
					way.push_back(o);
					if (it == l.cell_owner.end()) continue;
					met = true;
					for (auto c = o; from[c] >= 0;) {
						const int b = from[c];
						link[c] |= bit_of_side(b);
						if (!l.cell_owner.count(c)) l.cell_owner[c] = -1;
						c = {c.first + DI[b], c.second + DJ[b]};
						link[c] |= bit_of_side(opposite(b));
					}
				}
			if (!met || left <= 0) {
				l.notes.push_back("its big rooms do not join");
				return l;
			}
		}
		auto behind = [&](const std::vector<size_t> &which, int variant) {
			for (int tries = 0; tries < 30; ++tries) {
				std::vector<std::pair<int, int>> cells;
				for (auto &c : l.cell_owner)
					if (c.second == -1) cells.push_back(c.first);
				if (cells.empty()) return false;
				const auto c = cells[size_t(rng.below(int(cells.size())))];
				const int at = attach_one(l, link, which, c.first, c.second, rng);
				if (at < 0) continue;
				l.placed[size_t(at)].variant = variant;
				had.insert(t_[l.placed[size_t(at)].tile].id);
				return true;
			}
			return false;
		};
		bool all = true;
		if (p_.must)
			for (size_t k = 0; k < t_.size(); ++k) {
				if (t_[k].role == Role::Perimeter || had.count(t_[k].id)) continue;
				int variant = 0;
				for (auto &r : p_.rooms)
					if (r.tile == t_[k].id) variant = r.variant;
				if (variant || t_[k].must) all &= behind({k}, variant);
			}
		if (!of(Role::Boss).empty() && std::none_of(l.placed.begin(), l.placed.end(), [&](const Placed &q) { return t_[q.tile].role == Role::Boss; })) all &= behind(of(Role::Boss), 0);
		// The way in, farthest from the quest's room: what its layer has standing leads from there to it (2152924: the quest's first
		// triggers lie at the far end, 290 m off). Without a place for one he starts in the room, as before. OURS.
		if (all && !of(Role::Entrance).empty() && std::none_of(l.placed.begin(), l.placed.end(), [&](const Placed &q) { return t_[q.tile].role == Role::Entrance; })) {
			std::vector<std::pair<int, int>> order{{0, 0}};
			std::set<std::pair<int, int>> in{{0, 0}};
			for (size_t n = 0; n < order.size(); ++n) {
				const auto c = order[n];
				auto go = [&](std::pair<int, int> o) {
					if (l.cell_owner.count(o) && in.insert(o).second) order.push_back(o);
				};
				const int at = l.cell_owner.at(c);
				if (at < 0) {
					for (int s = 0; s < 4; ++s)
						if (link[c] & bit_of_side(s)) go({c.first + DI[s], c.second + DJ[s]});
					continue;
				}
				const Placed q = l.placed[size_t(at)];
				const Tile &t = t_[q.tile];
				for (int a = 0; a < t.w; ++a)
					for (int b = 0; b < t.h; ++b) go({q.i + a, q.j + b});
				for (int s = 0; s < 4; ++s) {
					if (!(t.mask & bit_of_side(s))) continue;
					int oi, oj, a, b;
					door(t, q.i, q.j, s, oi, oj, a, b);
					go({oi, oj});
				}
			}
			for (size_t n = order.size(); n-- > 0;)
				if (l.cell_owner.at(order[n]) == -1 && attach_one(l, link, of(Role::Entrance), order[n].first, order[n].second, rng) >= 0) break;
		}
		if (!all) {
			l.notes.push_back("no room for one of its own rooms");
			return l;
		}
		fill_and_check(l, link, rng);
		l.notes.push_back("mode: its big rooms where its things stand");
		return l;
	}

	Layout lay(uint64_t seed, int tries) {
		for (int k = 0; k < 4 * tries && !p_.halls.empty(); ++k) {
			Layout l = by_halls(seed * 1000 + uint64_t(k));
			if (l.ok) return l;
		}
		if (!p_.halls.empty() && !p_.loops) {   // (no blind alley among the tiles, as in the streets of Temis: the ways are led on until they meet)
			Params q = p_;
			q.loops = true;
			const Generator led(t_, q);
			for (int k = 0; k < 4 * tries; ++k) {
				Layout l = led.by_halls(seed * 1000 + uint64_t(k));
				if (l.ok) return l;
			}
		}
		for (int k = 0; k < tries && std::any_of(t_.begin(), t_.end(), [](const Tile &t) { return t.plan; }); ++k) {
			Layout l = plan_alone(seed * 1000 + uint64_t(k));
			if (l.ok) return l;
			if (std::count_if(t_.begin(), t_.end(), [](const Tile &t) { return t.plan; }) > 1 && k >= 4) break;
		}
		if (p_.told && std::any_of(t_.begin(), t_.end(), [](const Tile &t) { return t.plan; })) {
			Layout l = plan_told(seed, p_.told());
			if (l.ok) return l;
		}
		const int STEPS = 7;
		Params steps[STEPS] = {p_, p_, p_, p_, p_, p_, p_};
		steps[1].ordered = false;
		steps[2].ordered = false, steps[2].opened = true;
		steps[3].must = false;
		steps[4].must = false, steps[4].branches = 0;
		steps[5].must = false, steps[5].branches = 0, steps[5].main_length = 0;
		steps[6].ordered = false, steps[6].opened = true, steps[6].loops = true, steps[6].branches = 0;
		const char *names[STEPS] = {"full", "its own rooms in any order", "its own rooms with ways opened", "without its own rooms", "no branches", "end room on the entrance", "ways led into one another"};
		bool any_must = false;
		for (auto &t : t_) any_must |= t.must;
		Layout first;
		std::map<std::string, int> why;   // what kept its own rooms out
		// With more sets of tiles than one each stands in a part of its own (lay_zones); where that finds no layout the ways
		// are laid first and the sets then given to the cells so that the fewest meet (share_out). Of such layouts the one
		// with the fewest meetings without a tile made for them is taken, of all the ways to lay the dungeon's own rooms.
		// The dungeon's own rooms matter more than whole parts. OURS.
		const int ORDER[2 * STEPS + 2][2] = {{0, 1}, {1, 1}, {0, 0}, {1, 0}, {2, 1}, {2, 0}, {6, 1}, {6, 0}, {3, 1}, {3, 0}, {4, 1}, {4, 0}, {5, 1}, {5, 0}, {6, 1}, {6, 0}};
		// (the ways led into one another, with rooms of its own, come before the steps that leave those out: 600744, whose
		// small pool has no corridor for some ways)
		auto own = [&](int m) { return m <= 2 || (m == 6 && any_must); };   // a step that lays its own rooms
		bool lost = false;    // the steps without them have begun
		Layout best;          // the one with the fewest meetings so far, laid with its own rooms or without (best_own)
		bool best_own = false;
		const size_t least = 2 * least_seams();
		int look = 400;       // ours: ways tried once the fewest meetings are had, for one where they are between sets of one kind
		for (auto &o : ORDER) {
			int m = o[0];
			if (o[1] && sets_.size() < 2) continue;
			lost |= m == 3;
			if (m == 6 && any_must == lost) continue;   // (once: before those steps or, with no rooms of its own, last)
			if (best.ok && (!own(m) || !best_own || best.seams <= least)) break;
			zoned_ = o[1] != 0;
			if ((m == 1 && (!any_must || p_.rooms.size() < 2)) || ((m == 2 || m == 3) && !any_must)) continue;   // (the same as the one before)
			Params keep = p_;
			p_ = steps[m];
			for (int k = 0; k < (m <= 2 && any_must ? tries * (m == 2 ? 160 : p_.rooms.size() > 1 ? 40 : 8) : tries); ++k) {
				Layout l = attempt(seed * 1000 + uint64_t(k));
				if (l.ok) {
					if (sets_.size() > 1) l.notes.push_back(zoned_ ? "sets in parts" : !p_.share_out ? "sets mixed" : l.seams <= least ? "sets shared out" : "sets shared out, " + std::to_string(l.seams / 2) + " meetings");
					l.notes.push_back(std::string("mode: ") + names[m]);
					if (m >= 3 && m <= 5 && !why.empty()) {
						auto most = std::max_element(why.begin(), why.end(), [](auto &a, auto &b) { return a.second < b.second; });
						l.notes.push_back("its own rooms: " + most->first + " (" + std::to_string(most->second) + " tries)");
					}
					if (p_.share_out && sets_.size() > 1 && !best.ok && !(zoned_ && m != 2) && l.seams > least) {
						best = l, best_own = own(m);
						continue;
					}
					if (p_.share_out && sets_.size() > 1 && !best.ok && !zoned_ && l.strange) {
						best = l, best_own = own(m);
						continue;
					}
					if (best.ok && std::pair(l.seams, l.strange) >= std::pair(best.seams, best.strange)) {
						if (best.seams <= least && --look < 0) {
							p_ = keep;
							return best;
						}
						continue;
					}
					if (!best.ok || (l.seams <= least && !l.strange)) {
						p_ = keep;
						return l;
					}
					best = l;
					continue;
				}
				if (own(m) && any_must) ++why[l.notes.empty() ? "no layout" : l.notes.back()];
				if (first.placed.empty()) first = l;
			}
			p_ = keep;
		}
		return best.ok ? best : first;
	}

	// How many times at least two sets meet without a tile made for it: the sets of the dungeon's own rooms, less those
	// that tiles of one cell join, one after another.
	size_t least_seams() const {
		std::map<int32_t, int32_t> group;
		for (int32_t s : sets_) group[s] = s;
		for (auto &t : t_)
			if (t.joins && t.w == 1 && t.h == 1)
				for (int32_t a : t.exit_set)
					for (int32_t b : t.exit_set) {
						if (!a || !b || !group.count(a) || !group.count(b)) continue;
						const int32_t from = group[a], to = group[b];
						for (auto &g : group)
							if (g.second == from) g.second = to;
					}
		std::set<int32_t> need;
		for (auto &t : t_)
			if (t.must && t.set && t.role != Role::Perimeter && group.count(t.set)) need.insert(group[t.set]);
		return need.empty() ? 0 : need.size() - 1;
	}

private:
	const std::vector<Tile> &t_;
	Params p_;
	std::set<int32_t> sets_;
	std::map<int32_t, uint32_t> kinds_;   // set -> its kind
	std::vector<size_t> big_;   // the tiles bigger than a cell that join its two sets, when no one-cell tile does
	bool zoned_ = false;

	bool in_zone(size_t k, int32_t z) const { return !z || !t_[k].set || t_[k].set == z; }
	bool strange(int32_t a, int32_t b) const {
		auto x = kinds_.find(a), y = kinds_.find(b);
		return x == kinds_.end() || y == kinds_.end() || x->second != y->second;
	}
	static int32_t zone_at(const Layout &l, int i, int j) {
		auto it = l.zone.find({i, j});
		return it == l.zone.end() ? 0 : it->second;
	}
	std::vector<size_t> of(Role r, int max_cells_w = 1000, int max_cells_h = 1000) const {
		std::vector<size_t> v;
		for (size_t k = 0; k < t_.size(); ++k)
			if (t_[k].role == r && !t_[k].joins && t_[k].w <= max_cells_w && t_[k].h <= max_cells_h && !(p_.must && t_[k].must)) v.push_back(k);
		return v;
	}
	// The one-cell tile of a role with this exact mask; npos when none.
	size_t pick_cell(Role r, int mask, Rng &rng, int32_t z = 0) const {
		std::vector<size_t> v;
		for (size_t k = 0; k < t_.size(); ++k)
			if (t_[k].role == r && !t_[k].joins && in_zone(k, z) && t_[k].w == 1 && t_[k].h == 1 && t_[k].mask == mask && !(p_.must && t_[k].must)) v.push_back(k);
		return v.empty() ? size_t(-1) : v[size_t(rng.below(int(v.size())))];
	}
	// Whether a one-cell tile that may fill a cell has exactly these ways.
	bool fills(int mask, int32_t z) const {
		for (size_t k = 0; k < t_.size(); ++k)
			if ((t_[k].role == Role::Filler || t_[k].role == Role::Arena) && !t_[k].joins && in_zone(k, z) && t_[k].w == 1 && t_[k].h == 1 && t_[k].mask == mask &&
				!(p_.must && t_[k].must))
				return true;
		return false;
	}
	// Some sets of tiles have no dead end and no straight corridor (Askari_City: corners, forks and crossings alone). Where no
	// tile has the ways a cell needs, one with more is taken for it and the others are led on, over free cells or into cells
	// not filled yet, until every cell has a tile: the ways close in rings. Ours; false when none is found in `left` steps.
	bool lead_on(Layout &l, std::map<std::pair<int, int>, int> &link, Rng &rng, int &left, int added = 0) const {
		std::pair<int, int> c{};
		bool found = false;
		for (auto &kv : l.cell_owner)
			if (kv.second == -1 && !fills(link[kv.first], zone_at(l, kv.first.first, kv.first.second))) {
				c = kv.first, found = true;
				break;
			}
		if (!found) return true;
		if (--left < 0 || added > 40) return false;
		const int32_t z = zone_at(l, c.first, c.second);
		const int had = link[c];
		std::vector<std::pair<int, int>> ways;   // cost, the ways it gets
		for (int m = 1; m < 16; ++m) {
			if ((m & had) != had || m == had || !fills(m, z)) continue;
			int cost = rng.below(3);
			bool can = true;
			for (int s = 0; s < 4 && can; ++s) {
				if (!(m & ~had & bit_of_side(s))) continue;
				std::pair<int, int> o{c.first + DI[s], c.second + DJ[s]};
				auto it = l.cell_owner.find(o);
				if (it == l.cell_owner.end()) cost += 6;
				else if (it->second != -1 || (zoned_ && zone_at(l, o.first, o.second) != z)) can = false;
				else cost += fills(link[o] | bit_of_side(opposite(s)), z) ? (fills(link[o], z) ? 2 : 0) : 4;
			}
			if (can) ways.push_back({cost, m});
		}
		std::sort(ways.begin(), ways.end());
		for (auto &w : ways) {
			std::vector<std::pair<int, int>> made;
			for (int s = 0; s < 4; ++s) {
				if (!(w.second & ~had & bit_of_side(s))) continue;
				std::pair<int, int> o{c.first + DI[s], c.second + DJ[s]};
				if (!l.cell_owner.count(o)) {
					made.push_back(o);
					l.cell_owner[o] = -1;
					if (zoned_) l.zone[o] = z;
				}
				link[o] |= bit_of_side(opposite(s));
			}
			link[c] = w.second;
			if (lead_on(l, link, rng, left, added + int(made.size()))) return true;
			link[c] = had;
			for (int s = 0; s < 4; ++s)
				if (w.second & ~had & bit_of_side(s)) link[{c.first + DI[s], c.second + DJ[s]}] &= ~bit_of_side(opposite(s));
			for (auto &o : made) l.cell_owner.erase(o), l.zone.erase(o), link.erase(o);
			if (left < 0) return false;
		}
		return false;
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
	// Goes on from the path's last cell through a tile that joins its two sets: the cell behind it is the path's next,
	// and every cell so far is of the set he comes from. The side he leaves the tile by, -1 when none fits.
	int through_big(Layout &l, std::map<std::pair<int, int>, int> &link, std::vector<std::pair<int, int>> &path, int32_t from, size_t &placed, Rng &rng) const {
		struct Way {
			size_t k;
			int in, out;
		};
		std::vector<Way> ways;
		for (size_t k : big_)
			for (int a = 0; a < 4; ++a)
				for (int b = 0; b < 4; ++b) {
					const Tile &t = t_[k];
					if (a == b || !(t.mask & bit_of_side(a)) || !(t.mask & bit_of_side(b))) continue;
					const int32_t sa = t.exit_set[size_t(a)], sb = t.exit_set[size_t(b)];
					if (sa && sb && sa != sb && (!from || sa == from)) ways.push_back({k, a, b});
				}
		for (int n = int(ways.size()); n > 1; --n) std::swap(ways[size_t(n - 1)], ways[size_t(rng.below(n))]);
		auto [pi, pj] = path.back();
		for (auto &w : ways) {
			const Tile &t = t_[w.k];
			int i = pi - DI[w.in], j = pj - DJ[w.in];
			const int seg = t.exit_seg[size_t(w.in)];
			if (w.in == XM) j -= seg;
			else if (w.in == XP) i -= t.w - 1, j -= seg;
			else if (w.in == YM) i -= seg;
			else i -= seg, j -= t.h - 1;
			if (!free_rect(l, i, j, t.w, t.h)) continue;
			bool room = true;
			std::array<std::pair<int, int>, 4> outer;
			for (int s = 0; s < 4 && room; ++s) {
				if (!(t.mask & bit_of_side(s))) continue;
				int a, b;
				door(t, i, j, s, outer[size_t(s)].first, outer[size_t(s)].second, a, b);
				if (s != w.in && l.cell_owner.count(outer[size_t(s)])) room = false;
			}
			if (!room) continue;
			placed = l.placed.size();
			put(l, t_, w.k, i, j);
			for (auto &c : path) l.zone[c] = t.exit_set[size_t(w.in)];
			for (int s = 0; s < 4; ++s) {
				if (!(t.mask & bit_of_side(s))) continue;
				l.cell_owner[outer[size_t(s)]] = -1;
				link[outer[size_t(s)]] |= bit_of_side(opposite(s));
				l.zone[outer[size_t(s)]] = t.exit_set[size_t(s)];
			}
			path.push_back(outer[size_t(w.out)]);
			return w.out;
		}
		return -1;
	}
	int attach_one(Layout &l, std::map<std::pair<int, int>, int> &link, std::vector<size_t> c, int pi, int pj, Rng &rng) const {
		for (int n = int(c.size()); n > 1; --n) std::swap(c[size_t(n - 1)], c[size_t(rng.below(n))]);
		std::stable_sort(c.begin(), c.end(), [&](size_t a, size_t b) { return t_[a].exits() < t_[b].exits(); });
		const int32_t z = zone_at(l, pi, pj);
		for (size_t k : c) {
			const Tile &t = t_[k];
			if (!in_zone(k, z)) continue;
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
					if (zoned_) l.zone[cp.first] = z;
				}
				return int(l.placed.size()) - 1;
			}
		}
		return -1;
	}

	// Whether a tile is one of a pool of entrances (and no pool of rooms holds it as well: 2139534 of 2404968).
	bool of_entrances(size_t k) const {
		return t_[k].role == Role::Entrance && std::none_of(t_.begin(), t_.end(), [&](const Tile &o) { return o.id == t_[k].id && o.role != Role::Entrance; }) &&
			std::count_if(t_.begin(), t_.end(), [&](const Tile &o) { return o.pool == t_[k].pool && o.id != t_[k].id; }) > 0;
	}

	// A dungeon of a few rooms and nothing between them (522988, the Heart of the Moors: the thicket one comes into, the
	// way out of it and the ground of the fight): the rooms are parts of one place, put together so that each opening
	// meets another's and none is left. HYPOTHESIS: no field says that they belong together; the three there fit in one way
	// alone. Of the ways they fit the one with the quest's rooms, then with the most, then by chance. A room that fits
	// none (another make of one that stands) is left out. False when no two fit so.
	// A plan laid by hand that is the whole world: its one room, or all its rooms where every opening meets another's.
	Layout plan_alone(uint64_t seed) const {
		Layout l;
		Rng rng(seed);
		std::vector<size_t> all;
		for (size_t k = 0; k < t_.size(); ++k)
			if (t_[k].plan) all.push_back(k);
		if (all.size() == 1 && t_[all[0]].role == Role::Entrance) return l;      // (an entrance leads somewhere: the cellar 2395347)
		if (all.size() == 1) {
			put(l, t_, all[0], 0, 0);
			for (auto &r : p_.rooms)
				if (p_.must && r.tile == t_[all[0]].id) {
					l.placed.back().variant = r.variant;
					break;
				}
			surround(l, rng);
			l.ok = true;
		} else if (!join_rooms(l, all, rng) || size_t(std::count_if(l.placed.begin(), l.placed.end(), [&](const Placed &q) { return t_[q.tile].plan; })) < all.size()) {
			l.ok = false;
		}
		l.notes.push_back("the plan alone");
		return l;
	}

	// A plan laid by hand of which no file has the places: the room that lists its marker set, the tiles told by who stands
	// on them (told_by), and OURS one ring of tiles of the same set where an opening of those leads on.
	Layout plan_told(uint64_t seed, const Told &told) const {
		Layout l;
		Rng rng(seed);
		if (told.tiles.empty() || told.room >= t_.size()) return l;
		const int32_t set = t_[told.room].set;
		put(l, t_, told.room, 0, 0);
		if (p_.must)
			for (auto &r : p_.rooms)
				if (r.tile == t_[told.room].id) {
					l.placed.back().variant = r.variant;
					break;
				}
		l.height[0] = 0;
		for (auto &s : told.tiles) {
			if (!free_rect(l, s.di, s.dj, 1, 1)) continue;
			l.height[l.placed.size()] = s.z;
			put(l, t_, s.tile, s.di, s.dj);
		}
		const size_t sure = l.placed.size();
		std::set<size_t> used;
		for (auto &q : l.placed) used.insert(q.tile);
		// what of a side of a cell is known: 1 an opening of a neighbour's, 0 its wall, -1 nobody there
		auto side = [&](int i, int j, int s) {
			auto it = l.cell_owner.find({i + DI[s], j + DJ[s]});
			if (it == l.cell_owner.end()) return -1;
			const Placed &q = l.placed[size_t(it->second)];
			if (!(t_[q.tile].mask & bit_of_side(opposite(s)))) return 0;
			int oi, oj, a, b;
			door(t_[q.tile], q.i, q.j, opposite(s), oi, oj, a, b);
			return oi == i && oj == j ? 1 : 0;
		};
		for (size_t n = 0; n < sure; ++n)
			for (int s = 0; s < 4; ++s) {
				const Placed q = l.placed[n];
				if (!(t_[q.tile].mask & bit_of_side(s))) continue;
				int oi, oj, a, b;
				door(t_[q.tile], q.i, q.j, s, oi, oj, a, b);
				if (l.cell_owner.count({oi, oj})) continue;
				int least = 99;
				std::vector<size_t> fit;
				for (size_t k = 0; k < t_.size(); ++k) {
					const Tile &t = t_[k];
					if (t.role != Role::Filler || t.w > 1 || t.h > 1 || t.joins || (set && t.set != set)) continue;
					int v = 0;
					for (int d = 0; d < 4 && v < 99; ++d) {
						const int is = side(oi, oj, d), has = (t.mask & bit_of_side(d)) != 0;
						if (is >= 0 && is != has) v = 99;
						else if (is < 0) v += 2 * has;
					}
					if (v >= 99) continue;
					v += t.plan && !used.count(k) ? 0 : 1;
					if (v < least) least = v, fit.clear();
					if (v == least) fit.push_back(k);
				}
				if (fit.empty()) continue;
				const size_t k = fit[size_t(rng.below(int(fit.size())))];
				used.insert(k);
				if (auto h = l.height.find(n); h != l.height.end()) l.height[l.placed.size()] = float(h->second);   // (the told ones stand at one height, and so does this)
				put(l, t_, k, oi, oj);
			}
		if (set)
			for (auto &c : l.cell_owner) l.zone[c.first] = set;
		surround(l, rng);
		check(l);
		l.notes.push_back("the plan by who stands on it: " + std::to_string(sure - 1) + " tiles");
		l.ok = true;
		return l;
	}

	bool join_rooms(Layout &l, const std::vector<size_t> &any, Rng &rng) const {
		std::vector<size_t> rooms;
		for (size_t k : any)
			if (t_[k].mask && std::none_of(rooms.begin(), rooms.end(), [&](size_t o) { return t_[o].id == t_[k].id; })) rooms.push_back(k);
		for (int n = int(rooms.size()); n > 1; --n) std::swap(rooms[size_t(n - 1)], rooms[size_t(rng.below(n))]);
		auto asked = [&](size_t k) -> const Room * {
			for (auto &r : p_.rooms)
				if (p_.must && r.tile == t_[k].id) return &r;
			return nullptr;
		};
		Layout best;
		std::pair<int, size_t> best_of{0, 1};
		int left = 20000;   // ours: places tried
		// the first opening of what stands that meets nothing; false when all meet, `bad` when one meets a wall
		auto open = [&](const Layout &x, size_t &at, int &side, bool &bad) {
			bool found = false;
			for (size_t n = 0; n < x.placed.size(); ++n)
				for (int s = 0; s < 4; ++s) {
					const Tile &t = t_[x.placed[n].tile];
					if (!(t.mask & bit_of_side(s))) continue;
					int oi, oj, a, b;
					door(t, x.placed[n].i, x.placed[n].j, s, oi, oj, a, b);
					auto it = x.cell_owner.find({oi, oj});
					if (it == x.cell_owner.end()) {
						if (!found) at = n, side = s, found = true;
						continue;
					}
					const Placed &q = x.placed[size_t(it->second)];
					int bi, bj, qi, qj;
					if (!(t_[q.tile].mask & bit_of_side(opposite(s)))) bad = true;
					else if (door(t_[q.tile], q.i, q.j, opposite(s), bi, bj, qi, qj), bi != a || bj != b) bad = true;
				}
			return found;
		};
		std::function<void(const Layout &)> go = [&](const Layout &x) {
			if (--left < 0) return;
			size_t at = 0;
			int side = 0;
			bool bad = false;
			const bool more = open(x, at, side, bad);
			if (bad) return;
			if (!more) {
				std::pair<int, size_t> is{0, x.placed.size()};
				for (auto &p : x.placed) is.first += asked(p.tile) != nullptr;
				if (is.second > 1 && is > best_of) best_of = is, best = x;
				return;
			}
			int oi, oj, a, b;
			door(t_[x.placed[at].tile], x.placed[at].i, x.placed[at].j, side, oi, oj, a, b);
			const int s = opposite(side);
			for (size_t k : rooms) {
				const Tile &t = t_[k];
				if (!(t.mask & bit_of_side(s)) || std::any_of(x.placed.begin(), x.placed.end(), [&](const Placed &p) { return p.tile == k; })) continue;
				const int seg = t.exit_seg[size_t(s)];
				const int i = s == XM ? oi : s == XP ? oi - t.w + 1 : oi - seg, j = s == YM ? oj : s == YP ? oj - t.h + 1 : oj - seg;
				if (!free_rect(x, i, j, t.w, t.h)) continue;
				Layout y = x;
				put(y, t_, k, i, j);
				go(y);
			}
		};
		for (size_t k : rooms) {
			Layout x;
			put(x, t_, k, 0, 0);
			go(x);
		}
		size_t wanted = 0;
		for (size_t k : any) wanted += asked(k) != nullptr;
		if (best.placed.empty() || (wanted && !best_of.first)) return false;
		best.notes = l.notes;
		for (auto &p : best.placed)
			if (auto r = asked(p.tile)) p.variant = r->variant;
		best.notes.push_back("rooms that fit together: " + std::to_string(best.placed.size()) + " of " + std::to_string(rooms.size()));
		surround(best, rng);
		check(best);
		best.ok = best.bad_joints == 0 && best.open_exits == 0;
		if (best.ok) l = best;
		return best.ok;
	}

	Layout attempt(uint64_t seed) const {
		Rng rng(seed);
		Layout l;
		const int main_length = p_.opened && p_.main_length > 2 ? 2 + rng.below(p_.main_length - 1) : p_.main_length;
		const int branches = p_.opened ? rng.below(p_.branches + 1) : p_.branches;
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
		// (a room of the quest's that is one of a pool of entrances, unless it is the one he leaves by; one alone in its pool
		// is a room called so)
		if (p_.must)
			for (size_t n = p_.rooms.size(); n-- > 0;)
				for (size_t k = 0; k < t_.size(); ++k)
					if (t_[k].id == p_.rooms[n].tile && !p_.rooms[n].far && of_entrances(k)) ent = {k};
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
			if (any.size() > 1 && of(Role::Filler).empty() && join_rooms(l, any, rng)) return l;
			if (any.size() == 1 || (!any.empty() && of(Role::Filler).empty())) {
				size_t one = any[size_t(rng.below(int(any.size())))];
				const Room *asked = nullptr;   // (the quest's own, with the room's layers)
				if (p_.must)
					for (auto &r : p_.rooms)
						for (size_t k : any)
							if (!asked && t_[k].id == r.tile) asked = &r, one = k;
				put(l, t_, one, 0, 0);
				if (asked) l.placed.back().variant = asked->variant;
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
			if (zoned_) l.zone[{oi, oj}] = t_[ek].set;
		}
		door(t_[ek], 0, 0, es, ci, cj, ii, jj);
		std::vector<std::pair<int, int>> path;
		if (main_length == 0) {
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
		const bool big = zoned_ && !big_.empty() && main_length >= 4;
		const int big_step = big ? 2 + rng.below(main_length - 3) : -1;   // (two cells before it and two after it, at least)
		int big_out = -1;         // the side the path leaves that tile by
		size_t big_at = 0, big_placed = 0;   // the path's first cell behind it; its place in l.placed
		for (int step = 1; step < main_length; ++step) {
			if (step == big_step) {
				big_at = path.size();
				big_out = through_big(l, link, path, t_[ek].set, big_placed, rng);
				if (big_out < 0) {
					l.notes.push_back("no place for the tile that joins its two sets");
					return l;
				}
				continue;
			}
			auto [pi, pj] = path.back();
			int order[4] = {0, 1, 2, 3};
			for (int n = 4; n > 1; --n) std::swap(order[n - 1], order[rng.below(n)]);
			bool moved = false;
			for (int s : order) {
				int ni = pi + DI[s], nj = pj + DJ[s];
				if (l.cell_owner.count({ni, nj})) continue;
				connect(pi, pj, s);
				l.cell_owner[{ni, nj}] = -1;
				if (big_out >= 0) l.zone[{ni, nj}] = zone_at(l, pi, pj);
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
		std::vector<Own> own_ends, own_cells, apart;
		auto far = [&](const Own &o) { return o.room.far && of_entrances(o.k); };
		if (p_.must) {
			auto add = [&](size_t k, const Room &r, int order = -1) {
				(r.apart ? apart : t_[k].exits() == 1 || t_[k].w > 1 || t_[k].h > 1 ? own_ends : own_cells).push_back({k, r, order});
			};
			std::set<int32_t> had{t_[ek].id};
			if (big_out >= 0) had.insert(t_[l.placed[big_placed].tile].id);
			for (auto &r : p_.rooms) {
				if (big_out >= 0 && r.tile == t_[l.placed[big_placed].tile].id) {
					l.placed[big_placed].variant = r.variant;
					continue;
				}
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
		if (zoned_ && big_out < 0) {
			std::set<int32_t> need, ends;
			bool any_end = false;
			auto end_of = [&](size_t k) { t_[k].set ? (void)ends.insert(t_[k].set) : (void)(any_end = true); };
			for (auto &o : own_ends) need.insert(t_[o.k].set);
			for (auto &o : own_cells) need.insert(t_[o.k].set);
			need.erase(0);
			const Own *boss = nullptr;
			for (auto &o : own_ends)
				if (t_[o.k].role == Role::Boss) boss = &o;
			if (boss) end_of(boss->k);
			else if (!of(Role::Boss).empty())
				for (size_t k : of(Role::Boss)) end_of(k);
			else if (!own_ends.empty()) end_of(own_ends.back().k);
			else for (size_t k : of(Role::Arena)) end_of(k);
			if (ends.empty()) any_end = true;
			if (!lay_zones(l, link, path, opposite(es), t_[ek].set, need, any_end ? std::set<int32_t>() : ends, rng)) return l;
		}
		{
			auto [pi, pj] = path.back();
			Role want = of(Role::Boss).empty() ? Role::Arena : Role::Boss;
			// (of its own rooms a boss's is the end)
			for (size_t n = 0; n < own_ends.size(); ++n)
				if (t_[own_ends[n].k].role == Role::Boss) std::swap(own_ends[n], own_ends.back()), want = Role::Arena;
			// (behind the tile that joins two sets the last room is one of the second set)
			if (want != Role::Boss && big_out >= 0)
				for (size_t n = own_ends.size(); n-- > 0;)
					if (in_zone(own_ends[n].k, zone_at(l, pi, pj))) {
						std::rotate(own_ends.begin() + long(n), own_ends.begin() + long(n) + 1, own_ends.end());
						break;
					}
			// (the one he leaves by, where no boss is the end)
			if (want != Role::Boss && !own_ends.empty() && t_[own_ends.back().k].role != Role::Boss)
				for (size_t n = 0; n + 1 < own_ends.size(); ++n)
					if (far(own_ends[n]) && in_zone(own_ends[n].k, zone_at(l, pi, pj))) {
						std::swap(own_ends[n], own_ends.back());
						break;
					}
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
				if (far(own)) at = std::max(at, path.size() - 1 - path.size() / 3);   // (the last third)
				if (big_out >= 0) {   // (among the cells of its own set)
					std::vector<size_t> fit;
					for (size_t c = 1; c + 1 < path.size(); ++c)
						if (in_zone(own.k, zone_at(l, path[c].first, path[c].second))) fit.push_back(c);
					if (fit.empty()) break;
					at = fit[size_t(rng.below(int(more ? (fit.size() + 1) / 2 : fit.size())))];
				}
				auto [pi, pj] = path[at];
				if (l.cell_owner[path[at]] != -1) continue;   // (a tile that joins two sets)
				done = attach_own(l, link, own, pi, pj, rng) >= 0;
				if (done && own.order >= 0) beside.push_back({own.order, at});
			}
			if (!done) {
				l.notes.push_back("no room for one of its own rooms");
				return l;
			}
		}

		// 4. branches from main path cells, each ending in a dead end or an arena
		for (int b = 0; b < branches; ++b) {
			if (path.size() < 3) break;
			size_t from = 1 + size_t(rng.below(int(path.size()) - 2));
			auto [pi, pj] = path[from];
			if (l.cell_owner[path[from]] != -1) continue;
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
					if (zoned_) l.zone[{ni, nj}] = zone_at(l, pi, pj);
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
			// (one no quest names has no order: with a tile between two sets its own may lie before the others)
			size_t first = big_out >= 0 && own.order < 0 ? 0 : from;
			for (auto &b : beside)
				if (p_.ordered && own.order > b.first) first = std::max(first, b.second + 1);
			for (size_t c = first; c < path.size(); ++c) {
				if (l.cell_owner[path[c]] != -1) continue;
				// (with a tile between two sets few cells are left to each: a way more is opened where there is room; three
				// rooms with exits to all sides, the Weeping Cairns', find no path with so many crossings: `opened`)
				bool ways = link[path[c]] == t_[own.k].mask;
				if (!ways && (big_out >= 0 || p_.opened) && !(link[path[c]] & ~t_[own.k].mask)) {
					ways = true;
					for (int s = 0; s < 4; ++s)
						if (t_[own.k].mask & ~link[path[c]] & bit_of_side(s)) ways &= !l.cell_owner.count({path[c].first + DI[s], path[c].second + DJ[s]});
				}
				if (!ways) continue;
				if (!in_zone(own.k, zone_at(l, path[c].first, path[c].second))) continue;
				int side = big_out >= 0 && c == big_at ? opposite(big_out) : opposite(es);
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
			for (int s = 0; s < 4; ++s) {
				if (!(t_[own.k].mask & ~link[c] & bit_of_side(s))) continue;
				std::pair<int, int> o{c.first + DI[s], c.second + DJ[s]};
				connect(c.first, c.second, s);
				l.cell_owner[o] = -1;
				l.zone[o] = zone_at(l, c.first, c.second);
			}
			l.cell_owner[c] = int(l.placed.size());
			l.placed.push_back({own.k, c.first, c.second, own.room.variant});
			if (own.room.variant) from = at + 1;
		}

		// the rooms one comes to by a portal alone: beside all the rest, an end behind every other exit
		for (auto &own : apart) {
			int i = -1000, j = 0;
			for (auto &kv : l.cell_owner) i = std::max(i, kv.first.first + 4);
			const Tile &t = t_[own.k];
			put(l, t_, own.k, i, j);
			l.placed.back().variant = own.room.variant;
			for (int s = 0; s < 4; ++s) {
				if (!(t.mask & bit_of_side(s))) continue;
				int oi, oj, a, b;
				door(t, i, j, s, oi, oj, a, b);
				l.cell_owner[{oi, oj}] = -1;
				link[{oi, oj}] |= bit_of_side(opposite(s));
				if (zoned_) l.zone[{oi, oj}] = t.set;
			}
		}

		cover(l, link);
		fill_and_check(l, link, rng);
		return l;
	}

	// The cells beyond the rooms where their layers have things standing get corridors, by the shortest way over free cells
	// to one that is no room. A layer drawn on the plan of a whole part (CSD_Skov_Lycander_Spear_01_FirstWing_BPMS) reaches past
	// the room that lists it, and no file has the plan. OURS; a cell with no way to it is left out.
	void cover(Layout &l, std::map<std::pair<int, int>, int> &link, Rng *rng = nullptr) const {
		if (!p_.must) return;
		std::vector<std::pair<int, int>> want;
		for (auto &pl : l.placed)
			for (auto &r : p_.rooms)
				if (pl.variant && r.variant == pl.variant)
					for (auto &b : r.beside) want.push_back({pl.i + b.first, pl.j + b.second});
		for (size_t n = want.size(); rng && n > 1; --n) std::swap(want[n - 1], want[size_t(rng->below(int(n)))]);
		size_t missed = 0;
		for (auto &w : want) {
			const int turn = rng ? rng->below(4) : 0;
			if (l.cell_owner.count(w)) continue;
			std::map<std::pair<int, int>, int> from{{w, -1}};   // cell -> the side one came to it from, seen from it
			std::vector<std::pair<int, int>> todo{w};
			std::pair<int, int> end = w;
			for (size_t n = 0; n < todo.size() && end == w && todo.size() < 400; ++n)
				for (int s0 = 0; s0 < 4 && end == w; ++s0) {
					const int s = s0 ^ turn;
					std::pair<int, int> o{todo[n].first + DI[s], todo[n].second + DJ[s]};
					if (from.count(o)) continue;
					auto it = l.cell_owner.find(o);
					if (it != l.cell_owner.end() && it->second != -1) continue;
					from[o] = opposite(s);
					if (it != l.cell_owner.end()) end = o;
					else todo.push_back(o);
				}
			if (end == w) {
				++missed;
				continue;
			}
			const int32_t z = zone_at(l, end.first, end.second);
			while (end != w) {
				const int s = from[end];
				link[end] |= bit_of_side(s);
				end = {end.first + DI[s], end.second + DJ[s]};
				link[end] |= bit_of_side(opposite(s));
				l.cell_owner[end] = -1;
				if (zoned_) l.zone[end] = z;
			}
		}
		if (missed) l.notes.push_back(std::to_string(missed) + " cells beside its own rooms left out");
	}

	// The sets of tiles along the main path: a chain of parts, each of one set, that begins with the entrance's, goes
	// through those of the dungeon's own rooms and ends with one that has an end room. Two parts meet in a tile made to
	// join them; which chain is ours: the fewest meetings without such a tile, then the most sets, then by chance.
	bool lay_zones(Layout &l, std::map<std::pair<int, int>, int> &link, const std::vector<std::pair<int, int>> &path, int in_side,
				   int32_t first, const std::set<int32_t> &need, const std::set<int32_t> &ends, Rng &rng) const {
		std::set<std::pair<int32_t, int32_t>> joined;
		for (auto &t : t_) {
			if (!t.joins || t.w > 1 || t.h > 1) continue;
			for (int a = 0; a < 4; ++a)
				for (int b = 0; b < 4; ++b)
					if (t.exit_set[size_t(a)] && t.exit_set[size_t(b)] && t.exit_set[size_t(a)] != t.exit_set[size_t(b)])
						joined.insert({t.exit_set[size_t(a)], t.exit_set[size_t(b)]});
		}
		const size_t n = path.size(), most = std::max<size_t>(1, std::min<size_t>(3, n / 3));
		std::vector<std::vector<int32_t>> best;
		std::pair<int, int> best_cost{1 << 30, 0};
		std::vector<int32_t> chain;
		std::function<void(int)> go = [&](int hard) {
			if (hard > best_cost.first) return;
			bool good = ends.empty() || ends.count(chain.back());
			for (int32_t s : need) good &= std::count(chain.begin(), chain.end(), s) > 0;
			if (good) {
				std::pair<int, int> cost{hard, -int(std::set<int32_t>(chain.begin(), chain.end()).size())};
				if (cost < best_cost) best.clear(), best_cost = cost;
				if (cost == best_cost) best.push_back(chain);
			}
			if (chain.size() >= most) return;
			for (int32_t s : sets_) {
				if (s == chain.back()) continue;
				bool made = joined.count({chain.back(), s}) > 0;
				chain.push_back(s);
				go(hard + !made);
				chain.pop_back();
			}
		};
		if (first) chain = {first}, go(0);
		else for (int32_t s : sets_) chain = {s}, go(0);
		if (best.empty()) {
			l.notes.push_back("no chain of its sets of tiles");
			return false;
		}
		const std::vector<int32_t> &c = best[size_t(rng.below(int(best.size())))];
		size_t from = 0;
		for (size_t part = 0; part < c.size(); ++part) {
			size_t to = n;   // the first cell that is no longer this part's
			bool made = part + 1 < c.size() && joined.count({c[part], c[part + 1]});
			if (part + 1 < c.size()) {
				size_t rest = c.size() - part - 1, lo = from + 1, hi = n - 2 * rest;   // (two cells left for each part after it)
				struct Fit {
					size_t at, k;
				};
				std::vector<Fit> fits;
				for (size_t q = lo; q <= hi && q + 1 < n; ++q) {
					if (!made) {
						fits.push_back({q, 0});
						continue;
					}
					int in = -1, out = -1;
					for (int s = 0; s < 4; ++s) {
						std::pair<int, int> o{path[q].first + DI[s], path[q].second + DJ[s]};
						if (o == path[q - 1]) in = s;
						if (o == path[q + 1]) out = s;
					}
					for (size_t k = 0; k < t_.size(); ++k) {
						const Tile &t = t_[k];
						if (!t.joins || t.w > 1 || t.h > 1 || t.exit_set[size_t(in)] != c[part] || t.exit_set[size_t(out)] != c[part + 1]) continue;
						bool room = true;
						for (int s = 0; s < 4; ++s)
							if (s != in && s != out && t.mask & bit_of_side(s))
								room &= !l.cell_owner.count({path[q].first + DI[s], path[q].second + DJ[s]});
						if (room) fits.push_back({q, k});
					}
				}
				if (fits.empty()) {
					l.notes.push_back("no place for a tile that joins two sets");
					return false;
				}
				Fit f = fits[size_t(rng.below(int(fits.size())))];
				to = f.at;
				if (made) {
					auto cell = path[f.at];
					l.cell_owner[cell] = int(l.placed.size());
					l.placed.push_back({f.k, cell.first, cell.second});
					for (int s = 0; s < 4; ++s) {
						std::pair<int, int> o{cell.first + DI[s], cell.second + DJ[s]};
						if (!(t_[f.k].mask & bit_of_side(s)) || l.cell_owner.count(o)) continue;
						l.cell_owner[o] = -1;
						link[o] |= bit_of_side(opposite(s));
						l.zone[o] = t_[f.k].exit_set[size_t(s)];
					}
				}
			}
			for (size_t q = from; q < to; ++q) l.zone[path[q]] = c[part];
			from = to + (made ? 1 : 0);
		}
		(void)in_side;
		return true;
	}

	// Gives every cell without a tile a set, or a tile that joins two, so that the fewest ways lead from one set into another
	// with no such tile. The ways are a tree but for a ring here and there: the best choice for a tree, then each cell's
	// for what its neighbours have. False when a cell's ways no set has a tile for.
	bool share_out(Layout &l, std::map<std::pair<int, int>, int> &link, Rng &rng) const {
		using Cell = std::pair<int, int>;
		struct Label {
			std::array<int32_t, 4> side{0, 0, 0, 0};
			int32_t set = 0;
			size_t tile = size_t(-1);   // the tile that joins two
		};
		// ours: a meeting, one more if the sets are of two kinds, and a tile that joins two where none is needed
		const int MEET = 100000, STRANGE = 1000, JOIN = 10;
		auto meets = [&](int32_t a, int32_t b) { return a && b && a != b ? MEET + (strange(a, b) ? STRANGE : 0) : 0; };
		std::vector<Cell> cells;
		std::map<Cell, size_t> at;
		for (auto &kv : l.cell_owner)
			if (kv.second == -1) at[kv.first] = cells.size(), cells.push_back(kv.first);
		std::map<int, std::vector<Label>> of_mask;
		auto labels = [&](int mask) -> const std::vector<Label> & {
			auto it = of_mask.find(mask);
			if (it != of_mask.end()) return it->second;
			std::vector<Label> v;
			for (int32_t s : sets_) {
				bool has = false;
				for (size_t k = 0; k < t_.size() && !has; ++k)
					has = (t_[k].role == Role::Filler || (p_.opened && t_[k].role == Role::Arena)) && !t_[k].joins && t_[k].set == s && t_[k].w == 1 && t_[k].h == 1 &&
						  t_[k].mask == mask && !(p_.must && t_[k].must);
				if (has) v.push_back({{s, s, s, s}, s, size_t(-1)});
			}
			for (size_t k = 0; k < t_.size(); ++k)
				if (t_[k].joins && t_[k].w == 1 && t_[k].h == 1 && t_[k].mask == mask) v.push_back({t_[k].exit_set, 0, k});
			if (v.empty() && fills(mask, 0)) v.push_back({});   // (tiles of no set alone)
			return of_mask[mask] = v;
		};
		std::vector<const std::vector<Label> *> can(cells.size());
		std::vector<std::vector<int>> own(cells.size());   // what each label costs by itself and beside the tiles that stand
		std::vector<std::array<int, 4>> next(cells.size(), std::array<int, 4>{-1, -1, -1, -1});
		for (size_t n = 0; n < cells.size(); ++n) {
			const int mask = link[cells[n]];
			can[n] = &labels(mask);
			if (can[n]->empty()) {
				l.notes.push_back("no filler tile with mask " + std::to_string(mask));
				return false;
			}
			std::array<int32_t, 4> beside{0, 0, 0, 0};
			for (int s = 0; s < 4; ++s) {
				if (!(mask & bit_of_side(s))) continue;
				auto it = l.cell_owner.find({cells[n].first + DI[s], cells[n].second + DJ[s]});
				if (it == l.cell_owner.end()) continue;
				if (it->second == -1) next[n][size_t(s)] = int(at[it->first]);
				else {
					const Tile &t = t_[l.placed[size_t(it->second)].tile];
					beside[size_t(s)] = t.joins ? t.exit_set[size_t(opposite(s))] : t.set;
				}
			}
			for (auto &b : *can[n]) {
				int cost = b.tile != size_t(-1) ? JOIN + rng.below(3) : 0;
				for (size_t s = 0; s < 4; ++s) cost += meets(beside[s], b.side[s]);
				own[n].push_back(cost);
			}
		}
		auto meet = [&](size_t n, size_t a, int s, size_t m, size_t b) {
			return meets((*can[n])[a].side[size_t(s)], (*can[m])[b].side[size_t(opposite(s))]);
		};
		std::vector<size_t> pick(cells.size(), 0);
		std::vector<int> up(cells.size(), -2);   // the side its parent is on; -1 a root, -2 not come to
		for (size_t root = 0; root < cells.size(); ++root) {
			if (up[root] != -2) continue;
			std::vector<size_t> order{root};
			up[root] = -1;
			for (size_t q = 0; q < order.size(); ++q)
				for (int s = 0; s < 4; ++s)
					if (int m = next[order[q]][size_t(s)]; m >= 0 && up[size_t(m)] == -2) up[size_t(m)] = opposite(s), order.push_back(size_t(m));
			std::vector<std::vector<int>> sum;
			std::map<size_t, size_t> pos;
			for (size_t q = 0; q < order.size(); ++q) pos[order[q]] = q, sum.push_back(own[order[q]]);
			for (size_t q = order.size(); q-- > 1;) {
				const size_t n = order[q], m = size_t(next[n][size_t(up[n])]);
				for (size_t b = 0; b < can[m]->size(); ++b) {
					int low = 1 << 30;
					for (size_t a = 0; a < can[n]->size(); ++a) low = std::min(low, sum[q][a] + meet(n, a, up[n], m, b));
					sum[pos[m]][b] += low;
				}
			}
			for (size_t q = 0; q < order.size(); ++q) {
				const size_t n = order[q];
				int low = 1 << 30;
				size_t from = size_t(rng.below(int(can[n]->size())));   // (of equal ones any)
				for (size_t e = 0; e < can[n]->size(); ++e) {
					const size_t a = (from + e) % can[n]->size();
					const int cost = sum[q][a] + (q ? meet(n, a, up[n], size_t(next[n][size_t(up[n])]), pick[size_t(next[n][size_t(up[n])])]) : 0);
					if (cost < low) low = cost, pick[n] = a;
				}
			}
		}
		for (int round = 0, moved = 1; moved && round < 8; ++round) {   // (the rings)
			moved = 0;
			for (size_t n = 0; n < cells.size(); ++n) {
				auto cost = [&](size_t a) {
					int c = own[n][a];
					for (int s = 0; s < 4; ++s)
						if (int m = next[n][size_t(s)]; m >= 0) c += meet(n, a, s, size_t(m), pick[size_t(m)]);
					return c;
				};
				for (size_t a = 0; a < can[n]->size(); ++a)
					if (cost(a) < cost(pick[n])) pick[n] = a, moved = 1;
			}
		}
		for (auto &kv : l.cell_owner)
			if (kv.second >= 0 && t_[l.placed[size_t(kv.second)].tile].set) l.zone[kv.first] = t_[l.placed[size_t(kv.second)].tile].set;
		for (size_t n = 0; n < cells.size(); ++n) {
			const Label &b = (*can[n])[pick[n]];
			if (b.tile == size_t(-1)) {
				if (b.set) l.zone[cells[n]] = b.set;
				continue;
			}
			l.cell_owner[cells[n]] = int(l.placed.size());
			l.placed.push_back({b.tile, cells[n].first, cells[n].second});
		}
		return true;
	}

	void fill_and_check(Layout &l, std::map<std::pair<int, int>, int> &link, Rng &rng) const {
		if (int left = 400; p_.loops && !lead_on(l, link, rng, left)) {
			l.notes.push_back("its ways do not close");
			return;
		}
		if (p_.share_out && !zoned_ && sets_.size() > 1 && !share_out(l, link, rng)) return;
		// 5. a one-cell tile for every reserved cell, its mask = its links
		for (auto &kv : l.cell_owner) {
			if (kv.second != -1) continue;
			int mask = link[kv.first];
			const int32_t z = zone_at(l, kv.first.first, kv.first.second);
			size_t k = size_t(-1);
			bool straight = mask == 3 || mask == 12;
			if (straight && rng.chance(p_.transition_pct)) k = pick_cell(Role::Transition, mask, rng, z);
			if (k == size_t(-1) && rng.chance(p_.poi_pct)) k = pick_cell(Role::Poi, mask, rng, z);
			if (k == size_t(-1)) k = pick_cell(Role::Filler, mask, rng, z);
			if (k == size_t(-1) && p_.opened) k = pick_cell(Role::Arena, mask, rng, z);   // (a swamp's only dead ends to two sides)
			if (k == size_t(-1)) {
				l.notes.push_back("no filler tile with mask " + std::to_string(mask));
				return;
			}
			kv.second = int(l.placed.size());
			l.placed.push_back({k, kv.first.first, kv.first.second});
		}

		surround(l, rng);
		check(l);
		l.ok = l.bad_joints == 0 && l.open_exits == 0;
	}

	// 6. perimeter tiles around everything (they have no real exits: not checked as joints)
	void surround(Layout &l, Rng &rng) const {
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
				for (auto &c : add) {
					if (l.cell_owner.count(c)) continue;
					// (of the set it stands beside: a side first, then a corner)
					std::vector<size_t> own;
					if (!l.zone.empty()) {
						int32_t z = 0;
						for (int far = 1; far <= 2 && !z; ++far)
							for (int a = -1; a <= 1 && !z; ++a)
								for (int b = -1; b <= 1 && !z; ++b)
									if (a * a + b * b == far) z = zone_at(l, c.first + a, c.second + b);
						for (size_t k : per)
							if (z && t_[k].set == z) own.push_back(k);
					}
					auto &from = own.empty() ? per : own;
					put(l, t_, from[size_t(rng.below(int(from.size())))], c.first, c.second);
				}
			}
		}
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
				if (!good && p_.goes_on && !p_.halls.empty() && l.height.count(n) && l.height.count(size_t(it->second)))
					good = p_.goes_on(t, s, u, s < 2 ? oj - q.j : oi - q.i, l.height.at(size_t(it->second)) - l.height.at(n));
				++l.joints;
				if (!good) ++l.bad_joints;
				int32_t here = t.joins ? t.exit_set[size_t(s)] : t.set, there = u.joins ? u.exit_set[size_t(os)] : u.set;
				if (here && there && here != there) ++l.seams, l.strange += strange(here, there);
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
	std::array<std::vector<size_t>, 4> open;  // per side, per segment: the places within 2 m of it where the map is open
	std::array<bool, 4> shown{};             // per side: the map is open somewhere within 2 m of it
};
// With `map_only` the navigation is not read: `map`, `open` and `shown` alone are told.
inline EdgeContact tile_edge_contact(SnoStore &st, const TypeDefs &defs, int32_t id, const json::Value &r, double cell = 32, bool map_only = false) {
	EdgeContact out;
	double tx = r.find("flTileX")->num, ty = r.find("flTileY")->num;
	int wcells = std::max(1, int(std::lround(tx / cell))), hcells = std::max(1, int(std::lround(ty / cell)));
	out.seg[0].assign(size_t(hcells), 0), out.seg[1].assign(size_t(hcells), 0);
	out.seg[2].assign(size_t(wcells), 0), out.seg[3].assign(size_t(wcells), 0);
	out.open = out.seg;
	std::vector<game::NavCell> cells;
	try {
		if (!map_only) cells = game::load_navigation(st, defs, id);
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
	for (int y = 0; y < ny && !map_only; ++y)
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
						size_t sy = std::min(size_t(y / per), size_t(hcells - 1)), sx = std::min(size_t(x / per), size_t(wcells - 1));
						if (x < in) out.shown[0] = true, out.open[0][sy]++;
						if (x >= nx - in) out.shown[1] = true, out.open[1][sy]++;
						if (y < in) out.shown[2] = true, out.open[2][sx]++;
						if (y >= ny - in) out.shown[3] = true, out.open[3][sx]++;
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
	std::vector<std::pair<int32_t, int32_t>> plan_sets;   // of a world that is one plan: the plan's marker sets, each with the plan's tile that lists it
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
// The id a reference field holds, as a number or as {"sno": number}.
inline int32_t ref_id(const json::Value *v) {
	if (v && v->is_object()) v = v->find("sno");
	return v && !v->is_null() ? int32_t(v->as_int(-1)) : -1;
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
				if (auto ac = r.find("snoAudioContext")) t.set = std::max(0, ref_id(ac));
				t.mask = m ? int(m->as_int()) : 0;
				t.w = std::max(1, int(std::lround(r.find("flTileX")->num / 32)));
				t.h = std::max(1, int(std::lround(r.find("flTileY")->num / 32)));
				good = t.mask >= 0 && t.mask < 16;  // 0: a filler with no exits (perimeter)
				// Of the 2015 one-cell tiles 1880 have the exits their map shows, and 23 fewer than the record says, as their names
				// tell ("Raid_Khazra_POI_EndCap_N_01", type 15): 15 is what the field holds when nobody set it. So the map goes first.
				if (good && t.mask && t.w == 1 && t.h == 1) {
					EdgeContact ec = tile_edge_contact(st, defs, id, r, 32, true);
					int shown = 0;
					for (int s = 0; s < 4; ++s) shown |= ec.map && ec.shown[size_t(s)] ? bit_of_side(s) : 0;
					if (t.mask & shown) t.mask &= shown;
				}
				if (good && (t.w > 1 || t.h > 1)) {
					EdgeContact ec = tile_edge_contact(st, defs, id, r);
					// A side the record gives as an exit and the tile's map shows shut is none (HYPOTHESIS): the chamber
					// of Inarius (type 15) has a wall at x-, the Monastery's hallway (type 3) nothing at x+.
					int shown = 0;
					for (int s = 0; s < 4; ++s) shown |= ec.map && ec.shown[size_t(s)] ? bit_of_side(s) : 0;
					if (t.mask & shown) t.mask &= shown;
					else if (ec.map) {
						// All the record gives are shut, and others stand open: those are its exits (HYPOTHESIS). The hall "..._BossHallway_NS_
						// DuranceOfHate" has type 4, y+, where it has no floor; its map is open at x- and x+, as its name says. Ours: 2 m of it.
						int wide = 0;
						for (int s = 0; s < 4; ++s)
							for (size_t n : ec.open[size_t(s)])
								if (float(n) * game::NavGrid::STEP * game::NavGrid::STEP >= 4.0f) wide |= bit_of_side(s);
						if (wide && t.mask) t.mask = wide;
					}
					for (int s = 0; s < 4; ++s) {
						if (!(t.mask & bit_of_side(s))) continue;
						// where no standing place of the tile's floor lies at the edge, the map alone says which: the way into
						// the Necropolis of the Firstborn (Ancients_Blood_POI_Entrance_…AncientMausoleum, x-, 32 to 64 m)
						size_t floor = 0;
						for (size_t n : ec.seg[size_t(s)]) floor += n;
						auto &by = floor == 0 && ec.shown[size_t(s)] ? ec.open[size_t(s)] : ec.seg[size_t(s)];
						size_t best = 0;
						for (size_t k = 1; k < by.size(); ++k)
							if (by[k] > by[best]) best = k;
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
// "ProtoDun_Crypt" -> "protoduncrypt" (the files write one set in more ways: Cave_Root, CaveRoot).
inline std::string set_key(const std::string &n) {
	std::string k;
	for (char c : n)
		if (c != '_') k += char(std::tolower((unsigned char)c));
	return k;
}
// "Tileset_ProtoDun_Crypt" -> "ProtoDun_Crypt", "Tileset_DGN_X" -> "X"; "" for another name. A word may stand before it: the
// sewers' set, in use in the third part's story, is called "zzCUT_Tileset_ProtoDun_Sewer".
inline std::string set_name(const std::string &n) {
	const size_t at = n.find("Tileset_");
	if (at == std::string::npos || n.rfind("DEBUG_", 0) == 0) return {};
	return n.substr(at + (n.compare(at, 12, "Tileset_DGN_") == 0 ? 12 : 8));
}
// Which set of tiles each belongs to, and which tiles join two. A set is a "Tileset_…" the tiles' records name
// (snoAudioContext) that has one-cell tiles for most ways a corridor goes; a tile of none such is of the set its name
// begins with, else of the one its things are of most, else it goes with any.
// A tile called "TT_<set>_to_<set>" joins the two. Which exit is whose no field was found to say: OURS, as seen on
// pictures of the 48 the game's dungeons use. A straight one ("_NS_", "_EW_") has the first set at x+ (y+), its second
// kind ("_02") the other way round, and the pair Hell_Fort to Cave_Lava along y is turned. Any other is told by the
// things that stand on it: those only one of the two sets uses, the nearer to an exit the more they count.
inline void tile_sets(std::vector<Tile> &tiles, const std::multimap<int32_t, tables::SnoRef> &edges, SceneTileCache &tc) {
	const size_t WAYS = 10;   // ours: of the 15 masks
	std::map<int32_t, std::set<int>> masks;
	for (auto &t : tiles)
		if (t.set && t.w == 1 && t.h == 1 && t.role != Role::Perimeter && t.name.rfind("TT_", 0) != 0) masks[t.set].insert(t.mask);
	std::map<int32_t, std::string> key;
	for (auto &kv : masks) {
		auto e = tc.st.toc().by_id(kv.first);
		if (kv.second.size() < WAYS || !e || set_name(e->name).empty()) continue;
		key[kv.first] = set_key(set_name(e->name));
	}
	auto by_name = [&](const std::string &k) {
		int32_t s = 0;
		size_t len = 0;
		for (auto &kv : key)
			if (k.rfind(kv.second, 0) == 0 && kv.second.size() > len) s = kv.first, len = kv.second.size();
		return s;
	};
	// the things a scene's layers hold
	auto things = [&](int32_t scene) {
		std::set<int32_t> out;
		auto r = edges.equal_range(scene);
		for (auto it = r.first; it != r.second; ++it) {
			if (it->second.group != 24) continue;
			auto r2 = edges.equal_range(it->second.id);
			for (auto i2 = r2.first; i2 != r2.second; ++i2)
				if (i2->second.group != 24 && i2->second.group != 33) out.insert(i2->second.id);
		}
		return out;
	};
	std::vector<Tile *> none;
	std::map<int32_t, size_t> size_of;
	for (auto &t : tiles) {
		bool tt = t.name.rfind("TT_", 0) == 0;
		size_t to = tt ? t.name.find("_to_") : std::string::npos;
		if (to != std::string::npos && t.exits() >= 2) {
			int32_t a = by_name(set_key(t.name.substr(3, to - 3))), b = by_name(set_key(t.name.substr(to + 4)));
			t.set = 0, t.joins = true, t.must = false;
			t.exit_set = {0, 0, 0, 0};
			if (a && b && a != b) t.exit_set[0] = a, t.exit_set[1] = b;   // (the two; sorted out below)
			continue;
		}
		if (!key.count(t.set)) t.set = by_name(set_key(t.name));
		if (t.set) ++size_of[t.set];
		else if (t.role != Role::Perimeter) none.push_back(&t);
	}
	if (key.size() < 2) {
		for (auto &t : tiles) t.set = 0;
		return;
	}
	// (OURS, by the names: sets whose names have the same first part are of one kind, and look less cut off from one another)
	for (auto &t : tiles) {
		auto e = t.set ? tc.st.toc().by_id(t.set) : nullptr;
		const std::string n = e ? set_name(e->name) : std::string();
		if (n.empty()) continue;
		uint32_t h = 2166136261u;
		for (char c : n.substr(0, n.find('_'))) h = (h ^ uint32_t(std::tolower((unsigned char)c))) * 16777619u;
		t.kind = h | 1u;
	}
	// how many tiles of each set use a thing
	std::map<int32_t, std::map<int32_t, double>> use;
	bool needed = !none.empty();
	for (auto &t : tiles) needed |= t.joins;
	if (!needed) return;
	for (auto &t : tiles)
		if (t.set && t.role != Role::Perimeter)
			for (int32_t a : things(t.id)) use[a][t.set] += 1.0 / double(size_of[t.set]);
	for (Tile *t : none) {
		std::map<int32_t, double> sum;
		for (int32_t a : things(t->id)) {
			auto it = use.find(a);
			if (it == use.end()) continue;
			double all = 0;
			for (auto &kv : it->second) all += kv.second;
			for (auto &kv : it->second) sum[kv.first] += kv.second / all;
		}
		double top = 0;
		for (auto &kv : sum)
			if (kv.second > top) top = kv.second, t->set = kv.first;
	}
	static std::map<int32_t, std::array<int32_t, 4>> sided;   // (a tile has the same sides in every dungeon)
	for (auto &t : tiles) {
		if (!t.joins || !t.exit_set[0]) continue;
		if (auto had = sided.find(t.id); had != sided.end()) {
			t.exit_set = had->second;
			continue;
		}
		const int32_t a = t.exit_set[0], b = t.exit_set[1];
		std::array<double, 4> v{0, 0, 0, 0}, w{0, 0, 0, 0};
		const double X = 32.0 * t.w, Y = 32.0 * t.h;
		auto r = edges.equal_range(t.id);
		for (auto it = r.first; it != r.second; ++it) {
			if (it->second.group != 24) continue;
			try {
				auto rec = tc.st.record(it->second.id);
				if (!rec) continue;
				json::Value m = tc.rr.read_record(*rec, tc.st.record_format_hash(it->second.id));
				const json::Value *list = m.find("tMarkerSet");
				if (!list) continue;
				for (auto &k : list->items) {
					const json::Value *sn = k.find("snoname"), *tr = k.find("transform");
					const json::Value *wp = tr ? tr->find("wp") : nullptr;
					if (!sn || !wp) continue;
					auto u = use.find(ref_id(sn));
					if (u == use.end()) continue;
					double fa = u->second.count(a) ? u->second[a] : 0, fb = u->second.count(b) ? u->second[b] : 0;
					if (fa + fb <= 0) continue;
					const json::Value *px = wp->is_object() ? wp->find("x") : wp->items.size() > 1 ? &wp->items[0] : nullptr;
					const json::Value *py = wp->is_object() ? wp->find("y") : wp->items.size() > 1 ? &wp->items[1] : nullptr;
					if (!px || !py) continue;
					double x = px->num, y = py->num;
					const double far[4] = {x, X - x, y, Y - y};
					for (size_t s = 0; s < 4; ++s) {
						double near = std::max(0.0, 1.0 - std::max(0.0, far[s]) / 32.0);
						near *= near;
						v[s] += near * (fa - fb) / (fa + fb), w[s] += near * std::abs(fa - fb) / (fa + fb);
					}
				}
			} catch (...) {
			}
		}
		if (t.mask == 3 || t.mask == 12) {
			bool turned = t.name.size() > 3 && t.name.compare(t.name.size() - 3, 3, "_02") == 0;
			if (t.mask == 12 && t.name.rfind("TT_Hell_Fort_to_Cave_Lava_", 0) == 0) turned = !turned;
			size_t s = t.mask == 3 ? 0 : 2;
			t.exit_set = {0, 0, 0, 0};
			t.exit_set[s] = turned ? a : b, t.exit_set[s + 1] = turned ? b : a;
			sided[t.id] = t.exit_set;
			continue;
		}
		double lo = 2, hi = -2;
		for (int s = 0; s < 4; ++s) {
			if (!(t.mask & bit_of_side(s))) continue;
			v[size_t(s)] = w[size_t(s)] > 0 ? v[size_t(s)] / w[size_t(s)] : 0;
			lo = std::min(lo, v[size_t(s)]), hi = std::max(hi, v[size_t(s)]);
		}
		t.exit_set = {0, 0, 0, 0};
		for (int s = 0; s < 4 && hi > lo; ++s)
			if (t.mask & bit_of_side(s)) t.exit_set[size_t(s)] = v[size_t(s)] > (lo + hi) / 2 ? a : b;
		sided[t.id] = t.exit_set;
	}
}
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
		bool plan = false;   // it lists a marker set of its own beside its tiles (a "..._BPMS")
		auto r2 = edges.equal_range(p);
		for (auto it = r2.first; it != r2.second; ++it) {
			if (it->second.group == 83) todo.push_back(it->second.id);
			plan |= it->second.group == 24;
			if (it->second.group != 33) continue;
			Tile t;
			if (!tc.get(it->second.id, t)) continue;
			ts.push_back(t);
			if (t.mask != 0 && !perimeter_name(t.name)) names.push_back(t.name);
		}
		Role role = role_from_names(names);
		d.pool_role[p] = role_name(role);
		for (auto &t : ts) {
			// a tile whose own name says its role keeps it (an entrance listed in an arena pool). HYPOTHESIS: a pool with a
			// marker set is the plan of a part laid by hand, all its tiles together, of which the table has no places; its plain
			// tiles are corridors, though a boss's room is among them (2400353 of the Askari dungeon, 2387946).
			Role own = role_from_names({t.name});
			t.role = t.mask == 0 || perimeter_name(t.name) ? Role::Perimeter : own != Role::Filler || plan ? own : role;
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
	// HYPOTHESIS: where a world names one pool alone and that is a plan, the pools the plan names are what it was drawn from
	// (the ship of Skovos: a deck, beside all the cave's tiles and a city's), not what stands there, but for the pool of
	// fillers, which lies round it.
	size_t named = 0;
	int32_t only = 0;
	for (auto it = range.first; it != range.second; ++it)
		if (it->second.group == 83) ++named, only = it->second.id;
	auto of_only = edges.equal_range(only);
	if (named == 1 && std::any_of(of_only.first, of_only.second, [](auto &kv) { return kv.second.group == 24; })) {
		for (auto &t : d.tiles) t.plan = t.pool == only && t.role != Role::Perimeter;
		for (auto it = of_only.first; it != of_only.second; ++it) {
			if (it->second.group != 24) continue;
			for (auto &t : d.tiles) {
				if (!t.plan) continue;
				auto its = edges.equal_range(t.id);
				if (std::none_of(its.first, its.second, [&](auto &kv) { return kv.second.group == 24 && kv.second.id == it->second.id; })) continue;
				d.plan_sets.push_back({it->second.id, t.id});
				break;
			}
		}
		std::set<int32_t> with_ways, its;   // the pools with rooms or ways; those the plan names itself
		for (auto &t : d.tiles)
			if (t.role != Role::Perimeter) with_ways.insert(t.pool);
		for (auto it = of_only.first; it != of_only.second; ++it)
			if (it->second.group == 83) its.insert(it->second.id);
		auto round_it = [&](const Tile &t) { return t.role == Role::Perimeter && its.count(t.pool) && !with_ways.count(t.pool); };
		if (std::any_of(d.tiles.begin(), d.tiles.end(), round_it))
			d.tiles.erase(std::remove_if(d.tiles.begin(), d.tiles.end(), [&](const Tile &t) { return t.role == Role::Perimeter && !round_it(t); }), d.tiles.end());
	}
	// (and of tiles those of the sets the plan's own are of: beside the city of the docks of Temis its pools hold four dead
	// ends of a cave, beside that of the council's room 15 trial tiles. OURS: where eight ways of a corridor are left)
	std::set<int32_t> plan_of;
	for (auto &t : d.tiles)
		if (t.plan && t.set) plan_of.insert(t.set);
	std::set<int> ways;
	for (auto &t : d.tiles)
		if (plan_of.count(t.set) && t.role != Role::Perimeter && t.w == 1 && t.h == 1) ways.insert(t.mask);
	const bool around = std::any_of(d.tiles.begin(), d.tiles.end(), [&](const Tile &t) { return t.role == Role::Perimeter && plan_of.count(t.set); });
	if (ways.size() >= 8)
		d.tiles.erase(std::remove_if(d.tiles.begin(), d.tiles.end(), [&](const Tile &t) { return t.set && !t.plan && !plan_of.count(t.set) && (around || t.role != Role::Perimeter); }), d.tiles.end());
	tile_sets(d.tiles, edges, tc);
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
	// the pools' scenes, and then their layers: what stands on a tile (tile_sets)
	for (int32_t group : {33, 24}) {
		std::set<int32_t> want;
		for (auto &kv : m)
			if (kv.second.group == group) want.insert(kv.second.id);
		for (auto &e : dt.entries)
			if (e.sno.group == group && want.count(e.sno.id))
				for (uint32_t k = 0; k < e.count; ++k)
					if (group == 24 || dt.refs[e.first + k].group == 24) m.insert({e.sno.id, dt.refs[e.first + k]});
	}
	return m;
}
// What the game's server lays in the level areas: level area -> the marker sets its table of spawns (group 84, whose records
// are not in the client's files, only what they depend on) names itself. The tables it names in turn are left out.
inline std::map<int32_t, std::vector<int32_t>> area_sets(const tables::DependencyTable &dt) {
	std::map<int32_t, std::vector<int32_t>> by_table, out;
	for (auto &e : dt.entries)
		if (e.sno.group == 84)
			for (uint32_t k = 0; k < e.count; ++k)
				if (dt.refs[e.first + k].group == 24) by_table[e.sno.id].push_back(dt.refs[e.first + k].id);
	for (auto &e : dt.entries)
		if (e.sno.group == 22)
			for (uint32_t k = 0; k < e.count; ++k) {
				auto it = dt.refs[e.first + k].group == 84 ? by_table.find(dt.refs[e.first + k].id) : by_table.end();
				if (it == by_table.end()) continue;
				auto &to = out[e.sno.id];
				for (int32_t s : it->second)
					if (std::find(to.begin(), to.end(), s) == to.end()) to.push_back(s);
			}
	return out;
}
}  // namespace sw::dungeon
