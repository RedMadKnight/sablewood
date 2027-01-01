#pragma once
// S7. Paths over the navigation voxels (docs/09_world.md W6n). Our own design, not the game's:
// A* over standing places, each a free voxel with a solid one below it and enough free voxels
// above it, stepping to the 8 neighbouring columns up or down by at most one voxel.

#include <array>
#include <cstdint>
#include <functional>
#include <map>
#include <memory>
#include <unordered_map>
#include <vector>

#include "navigation.h"
#include <unordered_set>

#include "collision.h"

namespace sw::game {

struct SceneTerrain;

// W6v2. A kind of our own beside eTraversalType's (0 to 7): the door of a boss's hall.
constexpr int TRAVERSAL_BOSS_DOOR = 8;
constexpr int TRAVERSAL_BOSS_DOOR_OUT = 9;   // and out of it again: its way begins at the start within

// W6v. A traversal in the world (SceneTraversal): from the first place of `way` to the last, no other way about.
struct NavLink {
	int kind = -1;
	int32_t actor = -1;
	float radius = 0;
	std::vector<std::array<float, 3>> way;
	bool operator==(const NavLink &o) const { return kind == o.kind && actor == o.actor && radius == o.radius && way == o.way; }
};

// Ours: how high the ground itself lies at a column's middle, beside the voxel's face its standing place has:
// one entry a (column, first air voxel), sorted. For what is drawn alone: no way and no place depends on it.
struct NavHeights {
	std::vector<uint64_t> places;    // NavGrid::height_key
	std::vector<int8_t> off;         // of the voxel's face, in 1/127 of a voxel
	size_t bytes() const { return places.capacity() * 8 + off.capacity(); }
};

// What one part of a world (a chunk, or the world's layers) lays in a grid, by itself, so that a grid
// can be put together again without laying the parts that stayed. A voxel's fate over a part's work is one
// of three, whatever stood there before: nothing; `known` but not `forced`: it gets the part's value
// where nothing said otherwise (cells, terrain); `guess`, free over a thing's floor: it yields to cells and terrain, of
// whatever part and order (W6u3); `forced`: the part's value wins (floors,
// walls, passages). So parts added in the order they would have been laid in give the same grid.
// A door of a chunk or a layer (W6t), opened once the whole grid is laid (NavGrid::open_doors).
struct NavDoor {
	std::array<float, 3> center{}, extent{}, position{};
	std::array<float, 4> rotation{0, 0, 0, 1};
	std::array<float, 3> scale{1, 1, 1}, chunk{};
	std::array<float, 4> chunk_rotation{0, 0, 0, 1};
};

struct NavPiece {
	struct Level {
		int level;
		uint64_t free, known, forced, guess;
	};
	std::vector<uint64_t> keys;      // the columns
	std::vector<uint32_t> from;      // where each one's levels begin, and the end of the last
	std::vector<Level> levels;       // of a column in the order they were first met
	std::vector<uint64_t> closed;    // the columns its mask closes
	std::map<uint32_t, size_t> obstacle_flags;
	size_t floor_voxels = 0;
	std::vector<NavLink> links;      // W6v
	std::vector<NavDoor> doors;      // W6t
	std::shared_ptr<const NavHeights> heights;   // shared with the grids it is laid in
	size_t bytes() const { return (heights ? heights->bytes() : 0) + keys.capacity() * 8 + from.capacity() * 4 + levels.capacity() * sizeof(Level) + closed.capacity() * 8; }
};

class NavGrid {
public:
	// cells: one scene's cells (any levels). headroom: free voxels needed above the floor (3: a
	// voxel is solid when anything stands in it, so what hangs 1.9 m up leaves only 1.5 m; the game leads one under such beams, W6o). climb: how many voxels a step may rise or fall.
	explicit NavGrid(const std::vector<NavCell> &cells, int headroom = 3, int climb = 1);
	NavGrid(int headroom = 3, int climb = 1) : headroom_(headroom), climb_(climb) {}

	// W6o. Adds a scene's cells placed in a world: `position` in metres (rounded to whole voxels)
	// and `rotation` (a quaternion; only turns about Z by multiples of 90 degrees are taken).
	// Returns false (and adds nothing) for any other rotation. Where scenes overlap, the column
	// added first wins.
	bool add(const std::vector<NavCell> &cells, const std::array<float, 3> &position, const std::array<float, 4> &rotation);
	size_t columns() const { return cols_.size(); }

	// W6p. Adds a scene's terrain height field as ground, placed like `add`: per 0.5 m column,
	// `depth` solid voxels under the ground and `height` free ones from it up. Only fills voxels
	// nothing added before has set, so add the scene's navigation cells first. Water and
	// rotations other than quarter turns about Z are refused.
	bool add_terrain(const SceneTerrain &terrain, const std::array<float, 3> &position, const std::array<float, 4> &rotation,
					 int depth = 4, int height = 8);

	// W6p. The top voxel of the field's drawn cells alone. A scene of several fields has this done for each of them
	// before add_terrain: the free voxels that lays over the lowest would else hide a floor that lies up to 4 m over it
	// (the hall of Veneration, 1017189: its plate at 9.15 m reaches 5 m out over the ground at 8 m).
	bool add_surface(const SceneTerrain &terrain, const std::array<float, 3> &position, const std::array<float, 4> &rotation);

	// W6w. A prefab's own height field (SceneTerrain.nested: the boards of a building's inside) as the floor it is
	// seen as: the triangles the game draws of it, turned as the prefab is, laid as a placed prop's upward faces are.
	// Lay it before the walls: those win.
	bool add_field(const SceneTerrain &terrain, const std::array<float, 3> &position, const std::array<float, 4> &rotation);

	// S9 (docs/09 W6q): obstacles from collision meshes (W9), placed like `add`: every voxel a
	// steep triangle (|normal z| < 0.7: walls, rocks' sides, trunks) passes through becomes solid,
	// whatever was there. Upward faces are left to the cells and terrain. Returns the voxels set.
	size_t add_obstacles(const std::vector<CollisionMesh> &meshes, const std::array<float, 3> &position,
						 const std::array<float, 4> &rotation);
	// The same for a placed prop: its meshes in its own space, placed by (ipos, irot, iscale) in
	// the scene, the scene placed by (position, rotation) as in `add`.
	size_t add_obstacles_placed(const std::vector<CollisionMesh> &meshes, const std::array<float, 3> &ipos,
								const std::array<float, 4> &irot, const std::array<float, 3> &iscale,
								const std::array<float, 3> &position, const std::array<float, 4> &rotation);

	// The inside of a placed body (docs/09 W6r): every voxel whose middle lies in it becomes solid, or one stands within
	// its walls. `shape` 1: an upright cylinder on `center`, `extent` its radius twice and its height; 2: a box round
	// `center`, `extent` its half sides. Returns the voxels set.
	size_t fill_placed(int shape, const std::array<float, 3> &center, const std::array<float, 3> &extent,
					   const std::array<float, 3> &ipos, const std::array<float, 4> &irot, const std::array<float, 3> &iscale,
					   const std::array<float, 3> &position, const std::array<float, 4> &rotation);

	// The same work in parts (nav_build.h): begin_* says what is laid (false: turned otherwise than
	// by quarter turns, nothing to lay), lay() goes on with it until it is done (true) or `enough`,
	// asked every few triangles, says to stop. `meshes` must stay where they are until then.
	struct Laying {
		const std::vector<CollisionMesh> *meshes = nullptr;
		std::function<std::array<float, 3>(std::array<float, 3>)> place;
		bool floors = false;
		// A level-building helper nothing is drawn of: a floor where there is none, but it takes no room from over a
		// floor more than a step under it (UberKit_Floor_4m, 1.5 m over the way through Ancients_Ruins_NS_POI_HoldoutTunnel_01).
		bool helper = false;
		bool yields = false;   // W6z2: such a helper told to leave the ways alone: a floor only where none lies up to 1 m under it either
		bool walked = false;   // W6u2: eNavBehavior 0: what ends below the middle of a voxel does not fill it
		int pass = 0;                       // 0 the floors, 1 the walls
		size_t mesh = 0, triangle = 0;      // where the pass stands
		size_t set = 0;                     // voxels set so far
	};
	bool begin_obstacles(Laying &l, const std::vector<CollisionMesh> &meshes, const std::array<float, 3> &position,
						 const std::array<float, 4> &rotation);
	bool begin_obstacles_placed(Laying &l, const std::vector<CollisionMesh> &meshes, const std::array<float, 3> &ipos,
								const std::array<float, 4> &irot, const std::array<float, 3> &iscale,
								const std::array<float, 3> &position, const std::array<float, 4> &rotation);
	bool lay(Laying &l, const std::function<bool()> &enough = {});

	// For checks: one number of every column's voxels and every closed column; the same for two
	// grids that hold the same.
	uint64_t fingerprint() const;
	// The same column by column, with the order of each one's levels (a tie between two heights is told by it).
	bool same(const NavGrid &o) const;

	// All that was laid in this grid as a part, and a part laid in this grid: from its column `at` on, until
	// it is done (true) or `enough` says to stop. `closed` counts the columns newly closed.
	NavPiece piece() const;
	bool add_piece(const NavPiece &p, size_t &at, size_t &closed, const std::function<bool()> &enough = {});
	void expect(size_t columns) { cols_.reserve(columns); }

	// Ours: the height of the ground itself (terrain, a field, a prop's upward face) where one stands at a point, even
	// between the columns' middles; false where nobody stands. The voxel's face where the ground is not known.
	bool ground_at(const std::array<float, 3> &p, float &z) const;

	// W6s. The game's own map of where one walks: a scene's minimap mask (texture mmap_<scene>,
	// white where the way is open), w x h bytes, over the square of `size` metres whose corner is
	// `origin`. The mask is the scene transposed (its rows run along +x, its columns along +y,
	// docs/11 HUD). Columns under a pixel below `open_from` take no standing place, whatever the
	// cells, terrain or props' floors say (cliffs, roofs, ground behind fences). Returns the
	// columns closed. Scenes placed unturned only.
	// Columns whose middle lies in the box (its middle, turn and half sides) are not closed by a mask any more; how many.
	size_t open_box(const std::array<float, 3> &at, const std::array<float, 4> &q, float half_x, float half_y);
	// W6s6: the columns the mask closes within `radius` of the places are open again. Before stand_all.
	size_t open_round(const std::vector<std::array<float, 2>> &places, float radius);
	// W6s7 (ours): a way that the mask's edge narrows to two places meeting at a corner: no step leads over the corner, and
	// where the mask alone closes one of the two columns beside it, with a floor a step from both, that one is open again.
	size_t open_pinches();
	size_t close_by_mask(const std::array<float, 2> &origin, const std::array<float, 2> &size, int w, int h, const uint8_t *mask, uint8_t open_from);

	// Lets go of every column whose centre lies outside the rectangle (metres); returns how many.
	size_t keep_within(const std::array<float, 2> &from, const std::array<float, 2> &to);

	// A tile's mask where its map leaves out the way to one of its exits: those rows or columns are made open, so that the
	// cells alone decide there. `sides`: the tile's exits (1 x-, 2 x+, 4 y+, 8 y-). The map of the Inarius chamber
	// (Zak_Mona_FLEX_POI_IGC_FIG_InariusChamber_01, 96 x 32 m) shows the upper room alone, not the 70 m of stairs up to it.
	// Ours: from UNMAPPED m between the edge and the first open place. A mask with nothing open closes nothing.
	static void open_unmapped(std::vector<uint8_t> &mask, int w, int h, float size_x, float size_y, int sides, uint8_t open_from);

	// W6t. A door's box (centre and half sizes in the door's space, placed as a prop is): the
	// columns under it get a floor at the box's bottom (at the door's own place, when the box
	// reaches below it) and free headroom, whatever stood there (the
	// wall's own collision closes the doorway). The box's width (y) is taken less `jamb` each side;
	// its depth (x) is at least `depth`, to reach the floors on both sides of the wall. Returns the
	// columns opened.
	std::vector<NavDoor> doors;
	size_t open_doors();   // the columns opened; `doors` are gone
	size_t open_passage(const std::array<float, 3> &center, const std::array<float, 3> &extent, const std::array<float, 3> &ipos,
						const std::array<float, 4> &irot, const std::array<float, 3> &iscale, const std::array<float, 3> &position,
						const std::array<float, 4> &rotation, float depth, float jamb);

	// W6v. A traversal. Its ends are the standing places nearest to them, at most LINK_REACH columns off and
	// LINK_RISE voxels up or down, each nearer to its own end than to the other (ours); one with no such place at
	// either end leads nowhere (false).
	static constexpr int LINK_REACH = 4, LINK_RISE = 4;   // (the climb of the Necropolis' middle hall hangs 1.8 m under its gallery)
	// Of these the one nearest in height, then across, from which one can walk on, to LINK_ROOM places at least (ours).
	// The top of the very heap one crawls under stands nearer to the gizmo than the ground before it does, and leads
	// nowhere. Where none leads on, the nearest in height.
	static constexpr size_t LINK_ROOM = 400;
	// W6v2. A boss's door may stand behind the bars that shut his hall (Duriel's, 5 m). Ours: it begins at the nearest place
	// up to DOOR_REACH columns off from which one does not walk to its other end within DOOR_ROUND columns of it.
	static constexpr int DOOR_REACH = 16, DOOR_ROUND = 60;
	bool door_ends(const NavLink &l, std::array<int, 3> &from, std::array<int, 3> &to) const;
	void add_link(const NavLink &l) { links_.push_back(l), stands_all_ = false; }
	const std::vector<NavLink> &links() const { return links_; }
	bool link_ends(const NavLink &l, std::array<int, 3> &from, std::array<int, 3> &to) const;
	std::array<float, 3> place(const std::array<int, 3> &c) const { return {(float(c[0]) + 0.5f) * STEP, (float(c[1]) + 0.5f) * STEP, float(c[2]) * STEP}; }
	// A path's step from point `at` to the next one is links()[link].
	struct Crossing {
		size_t at = 0, link = 0;
	};

	// Voxel z counts from 0 m in the scene (level 0x80's floor); it may be negative.
	bool free(int x, int y, int z) const;   // false when unknown
	bool solid(int x, int y, int z) const;  // false when unknown
	bool standable(int x, int y, int z) const;
	// Ours (W6y): whether one steps between two places side by side `climb` voxels apart, or one more where the cells
	// stand higher than the ground itself: the upper column's topmost noted height (a ramp laid over the stairs) is
	// then within `climb` of the lower one's.
	bool steps(int x, int y, int z, int x2, int y2, int z2) const;
	bool top_height(int x, int y, int z, float &height) const;   // the topmost noted height from a voxel over z to 3 under it

	// The standing place nearest to a point in metres: up to `reach` columns away across, at any
	// height (nearness across weighs far more than height). Returns false when there is none.
	bool snap(const std::array<float, 3> &p, std::array<int, 3> &out, int reach = 6) const;
	// As snap, of the places from which one can walk on (LINK_ROOM of them at least); false when there is none. For
	// setting someone down: the nearest place to a shut gate may be the nook behind its wing. Ours.
	bool settle(const std::array<float, 3> &p, std::array<int, 3> &out, int reach) const;

	struct Found;
	// A path between two points in metres: the centre of the floor of each standing place on it,
	// start and goal included. Empty when there is no path (or either end has no standing place).
	// max_nodes bounds the search. With `near_by` (metres), a goal that cannot be reached gives the
	// way to the reached place nearest to it, no farther from it than that (last_reached says
	// which it was): the one search that found the goal closed also knows every place there is.
	std::vector<std::array<float, 3>> find_path(const std::array<float, 3> &from, const std::array<float, 3> &to,
												size_t max_nodes = 2000000, float near_by = 0.0f, Found *found = nullptr,
												std::vector<Crossing> *over = nullptr, float dark = 0.0f) const;
	// (`dark`, ours: above 0 the columns the mask closes are ways too, each step on one this much dearer. dark_of: those
	// of a path that are such.)
	std::vector<std::array<int, 2>> dark_of(const std::vector<std::array<float, 3>> &path) const;
	// (`over`: traversals are ways too (W6v), and which steps of the path go over one is told there, in order.)
	// How a search went. Given to find_path, it is told there alone and the grid itself is left untouched:
	// with stand_all() done and nothing laid since, several threads may then ask one grid at once.
	struct Found {
		size_t expanded = 0;
		bool reached = false;
		bool cut = false;   // max_nodes ended it: there may be a way all the same
	};
	// Works out every column's standing places now (else each is on its first use, which writes to the grid).
	void stand_all();
	bool stands_all() const { return stands_all_; }

	// The straight walk from a floor point towards another, as far as the ground lets one go (as `smooth`
	// tries it): floor points every 0.5 m and the last one reached, the start first.
	std::vector<std::array<float, 3>> straight(const std::array<float, 3> &from, const std::array<float, 3> &to) const;

	// S8 M3. Straightens a path from find_path: from each point, the farthest later point (up to 80
	// on) that can
	// be walked to in a straight line (a standing place every quarter voxel along it, each within
	// `climb` of the last) replaces the points between. The result is sampled again every 0.5 m,
	// each sample on its floor, so slopes are followed. The steps of `over` stay as they are, and their
	// numbers are those of the new path afterwards.
	std::vector<std::array<float, 3>> smooth(const std::vector<std::array<float, 3>> &path, std::vector<Crossing> *over = nullptr) const;

	static constexpr float STEP = NavCell::STEP;
	static constexpr float STEP_OVER = 0.3f;  // ours: a placed prop's mesh lower than this is stepped over (W6u)
	std::map<uint32_t, size_t> obstacle_flags;  // (mesh uFlags << 16 | triangle game flags) -> steep triangles laid as obstacles
	size_t floor_voxels = 0;  // W6q: floor samples laid from props' upward collision
	mutable size_t last_expanded = 0;                         // standing places the last find_path expanded
	mutable bool last_reached = false;                        // whether it reached the goal itself
	std::vector<std::array<int, 3>> *reached_out = nullptr;  // when set, find_path fills it with every place it reached

private:
	// Whether `enough` places can be walked to from here; those of a shelf that is too small are told in `narrow`.
	bool roomy(const std::array<int, 3> &from, size_t enough, std::unordered_set<uint64_t> &narrow) const;
	struct Level {
		int first;                             // level - 0x80
		std::pair<uint64_t, uint64_t> second;  // free, known
		uint64_t forced = 0;                   // set whatever was there (NavPiece)
		uint64_t guess = 0;                    // free as headroom alone
	};
	struct Column {
		std::vector<Level> levels;
		// standing places per level, worked out on first use (put_bits clears them)
		mutable std::vector<std::pair<int, uint64_t>> stand;
		mutable bool stand_ok = false;
	};
	void make_stand(const Column &col) const;
	// Walks the straight line a -> b (floor points, metres); on success fills `out` (if given)
	// with floor points every quarter voxel, b included.
	bool line(const std::array<float, 3> &a, const std::array<float, 3> &b, std::vector<std::array<float, 3>> *out) const;
	const Column *column(int x, int y) const;
	static thread_local bool over_dark_;   // this thread's search goes over the closed columns too
	std::unordered_map<uint64_t, Column> cols_;
	std::vector<NavLink> links_;            // W6v
	static uint64_t height_key(int x, int y, int z) {
		return uint64_t(uint32_t(x + (1 << 21)) & 0x3FFFFF) << 42 | uint64_t(uint32_t(y + (1 << 21)) & 0x3FFFFF) << 20 | (uint32_t(z + (1 << 19)) & 0xFFFFF);
	}
	void note_height(int x, int y, int z, float height);
	float height_of(int x, int y, int z) const;
	std::unordered_map<uint64_t, int8_t> own_heights_;                // of what is laid in this grid itself
	std::vector<std::shared_ptr<const NavHeights>> heights_;          // of the parts laid in it
	struct Ends {
		std::array<int, 3> from, to;
		size_t link;
	};
	std::vector<Ends> ends_;                // of those that lead somewhere (stand_all)
	std::vector<Ends> all_ends() const;
	std::vector<std::array<float, 3>> smooth_stretch(const std::vector<std::array<float, 3>> &path) const;
	std::unordered_set<uint64_t> closed_;   // W6s: columns the minimap mask closes
	static void put_bits(Column &col, int level, uint64_t f, uint64_t k, bool guess = false);
	static void put_solid(Column &col, int z);
	struct Near {
		Column *col = nullptr;   // (an unordered_map's elements stay where they are as it grows)
		int cx = 0, cy = 0;
		Column &at(NavGrid &g, int x, int y);
	};
	static bool quarter_turns(const std::array<float, 4> &rotation, int &turns);
	int headroom_, climb_;
	bool stands_all_ = false;
};

}  // namespace sw::game
