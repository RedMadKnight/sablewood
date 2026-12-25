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
	float mask_size = 0;
	uint8_t mask_open = 0;
};

// Where the build takes what it lays. What is answered must stay in place until the build is over.
struct NavSources {
	std::function<const std::vector<NavCell> *(int32_t scene)> cells;             // null: cannot be read
	std::function<std::shared_ptr<const SceneLayout>(int32_t scene)> scene;       // null: cannot be read
	std::function<const std::vector<CollisionMesh> &(int32_t appearance)> collision;
	std::function<bool(int32_t condition)> condition;                              // whether it holds
	std::function<std::shared_ptr<const SceneLayout>()> layers;                    // the world's layers; null: none
};

class NavBuild {
public:
	NavBuild(std::vector<NavChunk> chunks, NavSources sources);
	// Goes on for about `ms` milliseconds (0 or less: to the end); true when the grid is whole. A
	// read is one piece: one that would come late in the stretch waits for the next.
	bool step(double ms = 0);
	bool done() const { return stage_ == Stage::Done; }
	std::unique_ptr<NavGrid> take() { return std::move(grid_); }

	size_t skipped = 0, failed = 0;                      // chunks turned otherwise, chunks not read
	size_t obstacles = 0, layer_obstacles = 0;           // voxels laid of the chunks, of the layers
	size_t closed = 0, blockers = 0, passages = 0;
	double ms_cells = 0, ms_scene = 0, ms_add = 0, ms_collision = 0, ms_props = 0, ms_layers = 0;
	int steps = 0;
	double longest = 0;                                  // the longest step, ms
	const char *longest_in = "";                         // and what it ended in

private:
	enum class Stage { Cells, Scene, Ground, OwnRead, Own, Props, Blockers, Passages, LayersRead, Done };
	bool one(const std::function<bool()> &enough, const std::function<bool()> &late);
	bool props(const std::function<bool()> &enough, const std::function<bool()> &late, size_t &laid);
	void next_chunk();
	void blocker(const SceneBlocker &b);

	std::vector<NavChunk> chunks_;
	NavSources src_;
	std::unique_ptr<NavGrid> grid_;
	Stage stage_;
	bool in_layers_ = false;
	size_t chunk_ = 0, item_ = 0;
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
