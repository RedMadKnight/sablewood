#include "nav_build.h"

#include <cstdlib>
#include <chrono>
#include <cmath>
#include <utility>

namespace sw::game {

namespace {
using clk = std::chrono::steady_clock;
double since(clk::time_point t) { return std::chrono::duration<double, std::milli>(clk::now() - t).count(); }
// ours: a read begins only in the first part of a stretch, else it waits for the next
const double READ_BY = 0.25;
const char *const NAMES[] = {"cells", "scene", "ground", "scene collision read", "scene collision", "props", "blockers", "passages", "layers read", "parts joined", "end"};
bool same_place(const NavChunk &a, const NavChunk &b) {
	return a.scene == b.scene && a.position == b.position && a.rotation == b.rotation && a.mask_w == b.mask_w && a.mask_h == b.mask_h &&
		   a.mask_size == b.mask_size && a.mask_size_y == b.mask_size_y && a.mask_open == b.mask_open && a.tile == b.tile && a.mask == b.mask;
}
}  // namespace

size_t NavPieces::bytes() const {
	size_t n = 0;
	for (auto &k : kept) n += k->piece.bytes() + k->chunk.mask.capacity();
	return n;
}

NavBuild::NavBuild(std::vector<NavChunk> chunks, NavSources sources, NavPieces *pieces)
	: chunks_(std::move(chunks)), src_(std::move(sources)), grid_(std::make_unique<NavGrid>()), stage_(Stage::Cells), pieces_(pieces) {
	if (chunks_.empty()) stage_ = Stage::LayersRead;
}

bool NavBuild::step(double ms) {
	if (done()) return true;
	auto t0 = clk::now();
	std::function<bool()> enough, late;
	// the first asked of each goes ahead whatever the clock says: every stretch does some of the work
	bool asked_enough = false, asked_late = false;
	if (ms > 0) {
		enough = [&] { return std::exchange(asked_enough, true) && since(t0) >= ms; };
		late = [&] { return std::exchange(asked_late, true) && since(t0) >= ms * READ_BY; };
	}
	Stage was = stage_;
	while (!done()) {
		was = stage_;
		if (!one(enough, late) || (enough && enough())) break;
	}
	if (done()) passages += grid_->open_doors();
	++steps;
	if (double took = since(t0); took > longest) longest = took, longest_in = NAMES[int(was)];
	return done();
}

// A condition's answer, noted with the part it was asked for.
bool NavBuild::holds(int32_t condition) {
	bool h = src_.condition(condition);
	if (part_ && condition > 0) {
		auto it = part_->conditions.emplace(condition, h).first;
		if (it->second != h) mixed_ = true;
	}
	return h;
}

bool NavBuild::take_kept(const NavChunk *chunk) {
	for (auto &k : pieces_->kept) {
		if (chunk ? k->layers || !same_place(k->chunk, *chunk) : k->layers != layout_) continue;
		if (!as_then(*k)) break;
		take(k, chunk != nullptr);
		++pieces_kept;
		return true;
	}
	if (!chunk || !src_.stored) return false;
	auto t0 = clk::now();
	auto k = src_.stored(*chunk);
	const bool as_it_was = !k || as_then(*k);
	const bool good = k && !k->layers && same_place(k->chunk, *chunk) && as_it_was;
	if (!as_it_was) ++stored_otherwise;
	if (good) take(std::move(k), true), ++pieces_read;
	ms_stored += since(t0);
	return good;
}

bool NavBuild::as_then(const NavPieces::Kept &k) {
	// every one is asked, also past the first that changed: the caller notes what a grid stands on
	bool same = true;
	for (auto &c : k.conditions)
		if (src_.condition(c.first) != c.second) same = false;
	return same;
}

void NavBuild::take(std::shared_ptr<const NavPieces::Kept> k, bool chunk) {
	(chunk ? obstacles : layer_obstacles) += k->obstacles;
	blockers += k->blockers, passages += k->passages, skipped += k->skipped;
	parts_.push_back(std::move(k));
	keep_.push_back(true);
}

void NavBuild::begin_piece() {
	grid_ = std::make_unique<NavGrid>();
	part_ = std::make_shared<NavPieces::Kept>();
	mixed_ = false;
	// what was counted till now, taken away again in end_piece
	part_->obstacles = in_layers_ ? layer_obstacles : obstacles;
	part_->blockers = blockers, part_->passages = passages, part_->skipped = skipped;
}

void NavBuild::end_piece(bool keep) {
	part_->obstacles = (in_layers_ ? layer_obstacles : obstacles) - part_->obstacles;
	part_->blockers = blockers - part_->blockers, part_->passages = passages - part_->passages, part_->skipped = skipped - part_->skipped;
	if (in_layers_) part_->layers = layout_;
	else part_->chunk = chunks_[chunk_];
	// W6x: a dungeon's tile has cliffs and far scenery up to 50 m outside its own rectangle, seen from it; where another
	// tile stands they shut that one's ways. OURS: 2 m beside it stay, for walls standing on the edge itself.
	if (!in_layers_ && chunks_[chunk_].tile) {
		const NavChunk &c = chunks_[chunk_];
		const float BESIDE = 2.0f;
		grid_->keep_within({c.position[0] - BESIDE, c.position[1] - BESIDE},
						   {c.position[0] + c.mask_size + BESIDE, c.position[1] + (c.mask_size_y > 0 ? c.mask_size_y : c.mask_size) + BESIDE});
	}
	part_->piece = grid_->piece();
	keep = keep && !mixed_;
	// at once, so that a build that is dropped leaves what it laid
	if (keep) {
		auto &kept = pieces_->kept;   // in the place of the one it was laid instead of
		for (size_t i = kept.size(); i-- > 0;)
			if (in_layers_ ? kept[i]->layers == layout_ : !kept[i]->layers && same_place(kept[i]->chunk, part_->chunk)) kept.erase(kept.begin() + std::ptrdiff_t(i));
		kept.push_back(part_);
		if (pieces_->store && !in_layers_) pieces_->made.push_back(part_);
	}
	parts_.push_back(std::move(part_));
	keep_.push_back(keep);
	part_.reset();
	++pieces_laid;
}

// `read`: the chunk's files could be read (else it is tried again by the next build).
void NavBuild::next_chunk(bool read) {
	if (part_) end_piece(read);
	layout_.reset();
	item_ = 0;
	stage_ = ++chunk_ < chunks_.size() ? Stage::Cells : Stage::LayersRead;
}

void NavBuild::next_group() {
	stage_ = ++group_ < src_.layer_groups ? Stage::LayersRead : pieces_ ? Stage::Join : Stage::Done;
}

// One piece of the work; false: the stretch is over (the piece goes on in the next).
bool NavBuild::one(const std::function<bool()> &enough, const std::function<bool()> &late) {
	auto t0 = clk::now();
	auto too_late = [&] { return late && late(); };
	switch (stage_) {
	case Stage::Cells: {
		if (pieces_ && take_kept(&chunks_[chunk_])) {
			next_chunk(true);
			return true;
		}
		if (too_late()) return false;
		if (pieces_) begin_piece();
		const NavChunk &c = chunks_[chunk_];
		pos_ = c.position, rot_ = c.rotation;
		size_t mask_closes = 0;
		// W6s: the scene's minimap mask closes what the game's map shows as no way (a turned scene's is left out)
		if (!c.mask.empty() && std::abs(c.rotation[3]) > 0.9999f && c.mask_w > 0 && c.mask_h > 0 && c.mask.size() >= size_t(c.mask_w) * size_t(c.mask_h))
			mask_closes = grid_->close_by_mask({c.position[0], c.position[1]}, {c.mask_size, c.mask_size_y > 0 ? c.mask_size_y : c.mask_size}, c.mask_w, c.mask_h, c.mask.data(), c.mask_open);
		if (!pieces_) closed += mask_closes;   // (else counted as the parts are joined)
		const std::vector<NavCell> *cells = src_.cells(c.scene);
		ms_cells += since(t0);
		if (!cells) {
			++failed;
			next_chunk(false);
			return true;
		}
		t0 = clk::now();
		if (!grid_->add(*cells, pos_, rot_)) ++skipped;
		ms_add += since(t0);
		stage_ = Stage::Scene;
		return true;
	}
	case Stage::Scene:
		if (too_late()) return false;
		layout_ = src_.scene(chunks_[chunk_].scene);
		ms_scene += since(t0);
		item_ = 0;
		if (layout_ && !chunks_[chunk_].mask.empty())
			for (auto &b : layout_->secrets) {   // W6s: the hidden places the map leaves out
				std::array<float, 3> p = b.position;
				p[0] += pos_[0], p[1] += pos_[1], p[2] += pos_[2];   // (a turned scene has no mask)
				grid_->open_box(p, b.rotation, std::abs(b.scale[0]) * 0.5f, std::abs(b.scale[1]) * 0.5f);
			}
		if (layout_) stage_ = Stage::Ground;
		else next_chunk(false);
		return true;
	case Stage::Ground:   // W6p: the scene's terrain as ground where the voxels say nothing
		// W6w: and prefabs' own fields, the floors of buildings (of the world's layers those alone)
		if (item_ == 0 && !in_layers_ && layout_->terrains.size() > 1)
			for (auto &t : layout_->terrains) grid_->add_surface(t, pos_, rot_);
		if (item_ < layout_->terrains.size()) {
			auto &t = layout_->terrains[item_++];
			if (t.nested || t.turned()) {
				if ((t.nested || !in_layers_) && holds(t.condition)) grid_->add_field(t, pos_, rot_);
			} else if (!in_layers_) grid_->add_terrain(t, pos_, rot_);
		} else item_ = 0, stage_ = in_layers_ ? Stage::Props : Stage::OwnRead;
		(in_layers_ ? ms_layers : ms_add) += since(t0);
		return true;
	case Stage::OwnRead:   // S9: the scene's collision meshes as obstacles (rocks, trunks, walls)
		if (layout_->appearance > 0) {
			if (too_late()) return false;
			own_ = &src_.collision(layout_->appearance);
			laying_on_ = grid_->begin_obstacles(laying_, *own_, pos_, rot_);
		}
		ms_collision += since(t0);
		stage_ = Stage::Own;
		return true;
	case Stage::Own: {
		bool whole = !laying_on_ || grid_->lay(laying_, enough);
		ms_collision += since(t0);
		if (!whole) return false;
		if (laying_on_) obstacles += laying_.set;
		laying_on_ = false;
		item_ = 0;
		stage_ = Stage::Props;
		return true;
	}
	case Stage::Props: {
		bool whole = props(enough, late, in_layers_ ? layer_obstacles : obstacles);
		(in_layers_ ? ms_layers : ms_props) += since(t0);
		if (!whole) return false;
		item_ = 0;
		stage_ = Stage::Blockers;
		return true;
	}
	case Stage::Blockers:
		if (item_ < layout_->blockers.size()) blocker(layout_->blockers[item_++]);
		else item_ = 0, stage_ = Stage::Passages;
		(in_layers_ ? ms_layers : ms_props) += since(t0);
		return true;
	case Stage::Passages: {
		// W6t: doors are ways through the walls they stand in (the wall's collision closes the doorway;
		// the door itself is an actor, kept out of the hero's way by its body until it opens).
		if (item_ < layout_->passages.size()) {
			auto &b = layout_->passages[item_++];
			// (whether it has to be opened is seen once all is joined: open_doors)
			grid_->doors.push_back({b.center, b.extent, b.position, b.rotation, b.scale, pos_, rot_});
		} else if (item_ < layout_->passages.size() + layout_->traversals.size()) {
			traverse(layout_->traversals[item_++ - layout_->passages.size()]);
		} else if (in_layers_) {
			if (part_) end_piece(true);
			next_group();
		} else next_chunk(true);
		(in_layers_ ? ms_layers : ms_props) += since(t0);
		return true;
	}
	case Stage::LayersRead:   // S9: the world's layers' props (a subzone's marker sets), at world positions
		if (too_late()) return false;
		try {
			layout_ = src_.layers ? src_.layers(group_) : nullptr;
		} catch (const LayoutPause &) {
			ms_layers += since(t0);
			return false;
		}
		in_layers_ = true;
		pos_ = {0, 0, 0}, rot_ = {0, 0, 0, 1};
		item_ = 0;
		if (!layout_ || (pieces_ && take_kept(nullptr))) next_group();
		else {
			stage_ = Stage::Ground;
			if (pieces_) begin_piece();
			shown_.clear();
			for (auto &in : layout_->instances) shown_.push_back(holds(in.condition));
		}
		ms_layers += since(t0);
		return true;
	case Stage::Join: {   // the parts in the order they would have been laid in
		if (!joining_) {
			joining_ = true;
			grid_ = std::make_unique<NavGrid>();
			size_t n = 0;
			for (auto &p : parts_) n += p->piece.keys.size();
			grid_->expect(n);
			item_ = joined_ = 0;
		}
		bool whole = true;
		if (item_ < parts_.size()) {
			whole = grid_->add_piece(parts_[item_]->piece, joined_, closed, enough);
			if (whole) ++item_, joined_ = 0;
		} else {
			pieces_->kept.clear();   // those of chunks that no longer stand go
			for (size_t i = 0; i < parts_.size(); ++i)
				if (keep_[i]) pieces_->kept.push_back(parts_[i]);
			parts_.clear();
			stage_ = Stage::Done;
		}
		ms_join += since(t0);
		return whole;
	}
	case Stage::Done: break;
	}
	return true;
}

// S9: the placed props' own collision (rocks, logs). Actors (doors and gates that open, people) are
// not fixed obstacles: their bodies are kept apart on their own.
bool NavBuild::props(const std::function<bool()> &enough, const std::function<bool()> &late, size_t &laid) {
	for (; item_ < layout_->instances.size(); ++item_) {
		if (!laying_on_) {
			auto &in = layout_->instances[item_];
			if (in.appearance <= 0 || (in.actor > 0 && !in.solid) || in.no_ways || (in_layers_ && !shown_[item_])) continue;
			if (enough && enough()) return false;
			const int32_t body = in.body > 0 ? in.body : in.appearance;   // W3t
			auto it = known_.find(body);
			if (it == known_.end()) {
				if (late && late()) return false;   // it may have to be read
				it = known_.emplace(body, &src_.collision(body)).first;
			}
			if (it->second->empty() || !grid_->begin_obstacles_placed(laying_, *it->second, in.position, in.rotation, in.scale, pos_, rot_)) continue;
			// (only another look than the first is asked about: it means reading the record)
			laying_.helper = in.look_index > 0 && src_.drawn && !src_.drawn(in.appearance, in.look_index);
			laying_.walked = in.nav == NAV_WALKED;
			laying_.yields = laying_.helper && nav_leaves_alone(in.nav);
			laying_on_ = true;
		}
		if (!grid_->lay(laying_, enough)) return false;
		laid += laying_.set;
		laying_on_ = false;
	}
	return true;
}

// W6v: a traversal as a link between two places, one whose conditions do not hold left out.
void NavBuild::traverse(const SceneTraversal &t) {
	if (!holds(t.condition)) return;
	NavLink l;
	l.kind = t.kind, l.actor = t.actor, l.radius = t.radius;
	// a chunk is turned about the upright alone (NavGrid::add refuses others)
	const float s = 2 * rot_[2] * rot_[3], c = 1 - 2 * rot_[2] * rot_[2];
	for (auto &p : t.way) l.way.push_back({c * p[0] - s * p[1] + pos_[0], s * p[0] + c * p[1] + pos_[1], p[2] + pos_[2]});
	grid_->add_link(l);
}

// W6r: a prop's own body (an invisible wall, a drift, a barricade) as an obstacle; one whose
// visibility condition does not hold is left out.
void NavBuild::blocker(const SceneBlocker &b) {
	if (!holds(b.condition)) return;
	std::vector<CollisionMesh> one(1);
	CollisionMesh &m = one[0];
	const int N = b.shape == 1 ? 16 : 4;
	float z0 = b.shape == 1 ? b.center[2] : b.center[2] - b.extent[2], z1 = b.center[2] + b.extent[2];
	for (int k = 0; k < N; ++k) {
		float a = (float(k) + 0.5f) * 6.2831853f / float(N);
		float x = b.shape == 1 ? std::cos(a) * b.extent[0] : (std::cos(a) > 0 ? b.extent[0] : -b.extent[0]);
		float y = b.shape == 1 ? std::sin(a) * b.extent[1] : (std::sin(a) > 0 ? b.extent[1] : -b.extent[1]);
		m.vertices.push_back({b.center[0] + x, b.center[1] + y, z0});
		m.vertices.push_back({b.center[0] + x, b.center[1] + y, z1});
	}
	for (int k = 0; k < N; ++k) {
		uint32_t i = uint32_t(k * 2), j = uint32_t(((k + 1) % N) * 2);
		m.triangles.push_back({i, j, j + 1});
		m.triangles.push_back({i, j + 1, i + 1});
	}
	m.game_flags.assign(m.triangles.size(), COLLISION_BLOCK);
	(in_layers_ ? layer_obstacles : obstacles) += grid_->add_obstacles_placed(one, b.position, b.rotation, b.scale, pos_, rot_) +
		grid_->fill_placed(b.shape, b.center, b.extent, b.position, b.rotation, b.scale, pos_, rot_);
	++blockers;
}

}  // namespace sw::game
