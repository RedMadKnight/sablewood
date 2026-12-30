#pragma once
// S7. A walk grid built in parts. A world's grid takes seconds (every chunk's cells, ground, walls
// and props), and the thread that builds it is the one that reads the game's files: NavBuild does
// the same work in the same order, a stretch at a time, so that other reads come in between.

#include <array>
#include <cstdint>
#include <functional>
#include <map>
#include <memory>
#include <vector>

#include "collision.h"
#include "navigation.h"
#include "pathfind.h"
#include "scene.h"

namespace sw::game {

// A scene placed in the world, with its minimap mask when it has one (NavGrid::close_by_mask).
struct NavChunk {
	int32_t scene = -1;
	std::array<float, 3> position{};
	std::array<float, 4> rotation{0, 0, 0, 1};
	std::vector<uint8_t> mask;   // empty: none
	int mask_w = 0, mask_h = 0;
	float mask_size = 0;    // metres along x
	float mask_size_y = 0;  // and along y, 0: as along x (a dungeon tile may be 64 x 32 m)
	uint8_t mask_open = 0;
	bool tile = false;      // a tile of a dungeon laid of tiles, mask_size by mask_size_y: what of it lies outside is not walked on nor in the way there
};

// What builds leave to the next one: the parts of the last grid. A chunk that stands as it stood (its scene, place,
// mask, and the conditions asked for it hold as they did) is not laid again; so with the world's layers.
// Let go (clear) when a scene, a cell or a collision may read otherwise than before.
struct NavPieces {
	struct Kept {
		NavChunk chunk;
		std::shared_ptr<const SceneLayout> layers;       // the world's layers it was laid from; null: a chunk
		std::map<int32_t, bool> conditions;              // asked for it, and the answers
		size_t obstacles = 0, blockers = 0, passages = 0, skipped = 0;
		NavPiece piece;
	};
	std::vector<std::shared_ptr<const Kept>> kept;
	std::vector<std::shared_ptr<const Kept>> made;   // chunks' parts laid from the game's files and not yet stored (nav_store.h)
	bool store = false;                              // whether `made` is wanted
	void clear() { kept.clear(), made.clear(); }
	size_t bytes() const;
};

// Where the build takes what it lays. What is answered must stay in place until the build is over.
struct NavSources {
	std::function<const std::vector<NavCell> *(int32_t scene)> cells;             // null: cannot be read
	std::function<std::shared_ptr<const SceneLayout>(int32_t scene)> scene;       // null: cannot be read
	std::function<const std::vector<CollisionMesh> &(int32_t appearance)> collision;
	std::function<bool(int32_t appearance, int look)> drawn;                       // whether the look shows anything; null: it does
	std::function<bool(int32_t condition)> condition;                              // whether it holds
	// The world's layers, in `layer_groups` groups, each a part of its own: when more are put down, those there are not
	// laid again. It may give up with LayoutPause: it is asked again in the next stretch. Null: none
	std::function<std::shared_ptr<const SceneLayout>(size_t group)> layers;
	size_t layer_groups = 1;
	std::function<std::shared_ptr<const NavPieces::Kept>(const NavChunk &)> stored;   // a part laid in an earlier run; null: none
};

class NavBuild {
public:
	// With `pieces`, the grid is put together from parts, those kept there first, and leaves its own there. The
	// grid is the same as without (tests.cpp test_nav_pieces). `pieces` must stay until the build is over.
	NavBuild(std::vector<NavChunk> chunks, NavSources sources, NavPieces *pieces = nullptr);
	// Goes on for about `ms` milliseconds (0 or less: to the end); true when the grid is whole. A
	// read is one piece: one that would come late in the stretch waits for the next.
	bool step(double ms = 0);
	bool done() const { return stage_ == Stage::Done; }
	std::unique_ptr<NavGrid> take() { return std::move(grid_); }

	size_t skipped = 0, failed = 0;                      // chunks turned otherwise, chunks not read
	size_t obstacles = 0, layer_obstacles = 0;           // voxels laid of the chunks, of the layers
	size_t closed = 0, blockers = 0, passages = 0;
	size_t traversals() const { return grid_ ? grid_->links().size() : 0; }   // W6v
	double ms_cells = 0, ms_scene = 0, ms_add = 0, ms_collision = 0, ms_props = 0, ms_layers = 0;
	double ms_join = 0;
	size_t pieces_laid = 0, pieces_kept = 0;             // with NavPieces: laid now, taken as they were
	size_t pieces_read = 0;                              // and those an earlier run had stored
	size_t stored_otherwise = 0;                         // stored, but a condition is answered otherwise now
	double ms_stored = 0;                                // looking for them
	int steps = 0;
	double longest = 0;                                  // the longest step, ms
	const char *longest_in = "";                         // and what it ended in

private:
	enum class Stage { Cells, Scene, Ground, OwnRead, Own, Props, Blockers, Passages, LayersRead, Join, Done };
	bool one(const std::function<bool()> &enough, const std::function<bool()> &late);
	bool props(const std::function<bool()> &enough, const std::function<bool()> &late, size_t &laid);
	void next_chunk(bool read);
	void next_group();
	bool take_kept(const NavChunk *chunk);               // a part laid before: null: the layers
	bool as_then(const NavPieces::Kept &k);              // whether the conditions asked for it hold as they did
	void take(std::shared_ptr<const NavPieces::Kept> k, bool chunk);
	void begin_piece();
	void end_piece(bool keep);
	bool holds(int32_t condition);
	void blocker(const SceneBlocker &b);
	void traverse(const SceneTraversal &t);

	std::vector<NavChunk> chunks_;
	NavSources src_;
	std::unique_ptr<NavGrid> grid_;
	Stage stage_;
	bool in_layers_ = false;
	size_t chunk_ = 0, item_ = 0, group_ = 0;
	NavPieces *pieces_;
	std::vector<std::shared_ptr<const NavPieces::Kept>> parts_;   // of this grid, in their order
	std::vector<bool> keep_;                             // whether each may serve the next build
	std::shared_ptr<NavPieces::Kept> part_;              // the one being laid
	bool mixed_ = false;                                 // a condition changed while it was laid
	bool joining_ = false;
	size_t joined_ = 0;                                  // columns of the part being joined
	std::shared_ptr<const SceneLayout> layout_;          // the chunk's, then the layers'
	std::vector<bool> shown_;                            // the layers' instances whose condition holds
	std::map<int32_t, const std::vector<CollisionMesh> *> known_;   // collisions asked for already
	const std::vector<CollisionMesh> *own_ = nullptr;
	NavGrid::Laying laying_;
	bool laying_on_ = false;
	std::array<float, 3> pos_{};
	std::array<float, 4> rot_{0, 0, 0, 1};
};

}  // namespace sw::game
