// SwStorage: a game folder for GDScript, read through the core library.
//
//   var s := SwStorage.new()
//   if s.open("C:/Games/<game folder>"):
//       var paths := s.list("base/meta/", 100)
//       var bytes := s.read("base/CoreTOC.dat")
//       if s.load_definitions("C:/.../definitions.json"):
//           var rec = JSON.parse_string(s.record_json(86))
//           var tex := s.texture_image(2926, 0)
#pragma once

#include <map>
#include <set>
#include <memory>
#include <atomic>
#include <mutex>
#include <thread>

#include "game/pathfind.h"
#include "game/nav_build.h"
#include "game/nav_store.h"
#include "game/scene.h"
#include "game/condition.h"

#include <godot_cpp/classes/image.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/string.hpp>

#include "game/record.h"
#include "game/balance.h"
#include "game/links.h"
#include "game/model_export.h"
#include "game/actor.h"
#include "game/sno_store.h"
#include "game/text.h"
#include "game/texture.h"
#include "game/types.h"
#include "storage.h"

namespace godot {

// The last error's text, set and read by more than one thread (a String is not safe to assign from
// two at once). Whose error it is stays open when two threads work: the last one written. Its lock
// is the innermost: nothing is called with it held.
class ErrorText {
public:
	void operator=(const String &s) {
		std::lock_guard<std::mutex> lock(lock_);
		text_ = s;
	}
	operator String() const {
		std::lock_guard<std::mutex> lock(lock_);
		return text_;
	}

private:
	mutable std::mutex lock_;
	String text_;
};

class SwStorage : public RefCounted {
	GDCLASS(SwStorage, RefCounted)

public:
	bool open(const String &dir);
	// A mod's folder over the game's files (Storage::add_overlay): {files, unknown, replaced}, empty
	// with an error text when the folder cannot be read. After open(), before anything reads on the worker.
	Dictionary add_overlay(const String &dir);
	// A second reader for another thread: the same open archives, tables and definitions (they serve several threads) and
	// caches of its own. What it reads of a scene is kept with the first's; conditions are the first's. For scenes' layouts
	// and pictures. Null before a folder is open and its definitions are loaded. Asked on the main thread.
	Ref<SwStorage> beside();
	// Changes of single fields (docs/13_mods.md), all the patch files at once: [[who gives it, its
	// JSON text], ...] in order. Returns what cannot be done, a line each. After load_definitions()
	// and add_overlay(), which drop them.
	PackedStringArray set_patches(const Array &files);
	// The groups of the records the patches change, each once.
	PackedInt32Array patched_groups();
	bool is_open() const { return storage_ != nullptr; }
	String get_error() const { return error_; }
	Dictionary info() const;
	// The index of the game's files as Markdown, and the strings round the attribute names in the
	// program's file (core/src/game/survey.h). For the worker: the first takes a while.
	String file_index(int samples);
	PackedStringArray attribute_strings(const String &path);
	int file_count() const;
	PackedStringArray list(const String &prefix, int limit) const;
	bool has(const String &path) const;
	PackedByteArray read(const String &path);
	PackedByteArray payload(int id);  // a record's payload, its own or the shared one it stands for
	// CoreTOC: {group: count}, and the entries of one group as [{"id", "name"}]
	Dictionary toc_groups();
	Array toc_entries(int group);
	PackedInt32Array records_asked();  // the records read since the start (check: what of the files is in use)
	Dictionary sno_info(int id);   // its name and group, and its files' sizes: they are read for that
	String sno_name(int id);       // the name alone, from the table of contents
	// Records (docs/04): load a definitions table, then read a SNO's record as JSON text
	// (empty on error; see get_error). JSON.parse_string() turns it into a Dictionary.
	bool load_definitions(const String &path);
	void set_locale(const String &locale);
	String record_json(int id);
	Dictionary record(int id);          // JSON.parse_string(record_json(id)) without the text between; {} when it cannot be read
	Dictionary shader_defaults(int shader_map);  // {value name: number or array}, what a material leaves out
	String record_json_whole(int id);   // as record_json, with the arrays of the payload part
	// Textures (docs/05): the first stored level at or below `level`, decoded to RGBA8:
	// {"width", "height", "level", "format", "rgba": PackedByteArray, "full_width", "full_height",
	// "frames": the atlas pieces as [u0, v0, u1, v1]}; empty on error.
	// Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, rgba) makes an Image of it.
	// With hdr = true, "rgba" holds 32-bit floats instead (Image.FORMAT_RGBAF), for BC6H and
	// the float formats; "hdr" in the result says which it is.
	Dictionary texture_image(int id, int level, bool hdr);
	// The same level as the file holds it, for a texture of blocks (BC1, 2, 3, 4, 5, 7), which a
	// graphics card reads without unpacking: {"width", "height", "level", "kind": "BC1".."BC7",
	// "format", "srgb", "cut_out": a BC1 level with pixels cut out (not the same picture read as
	// opaque BC1), "mipmaps": the smaller levels follow in "data" (asked for with `mipmaps`, and
	// given only when all of them down to one pixel are stored), "data", "full_width",
	// "full_height"}; empty for another format or on error.
	Dictionary texture_blocks(int id, int level, bool mipmaps);
	// Texts (docs/06, T1-T2): {label: text} of a string list, or of the string list of any SNO;
	// and one text by label ("" when missing). The locale is set_locale's.
	Dictionary texts(int id);
	String text(int id, const String &label);
	// GameBalance (G1-G3): a row by name or by "0x..." GBID, as JSON text ("" when missing).
	// The tables are read on first use.
	String balance_row_json(const String &name_or_gbid);
	// Links (L1): [{"sno", "group", "name"}] for every SNO reference of a record, and
	// ["0x..."] for its balance references.
	Array links(int id);
	PackedStringArray balance_links(int id);
	// Appearances (docs/07): a model as GLB bytes (one LOD and look, colour textures, skeleton);
	// GLTFDocument.append_from_buffer() turns it into a scene. `pbr`: normal, roughness, metalness,
	// occlusion and emission maps too (A9), else colour only (faster). Empty on error.
	PackedByteArray model_glb(int id, int lod, int look, bool pbr);
	PackedByteArray form_glb(int id, int lod, int form);   // A7f: 1 the bear, 2 the wolf
	// {"name", "lods", "bones", "looks", "materials": [material SNO, ...], "hardpoints": [{"name"
	// ("" if unknown), "hash", "bone" (glTF bone name or ""), "position" Vector3, "rotation"
	// Quaternion, model space = the Skeleton3D's space}], "cloth": [{"name", "lod", "tuning" (ClothDefinition SNO
	// per look, -1 none), "vertices", "kinematic", "bind"
	// PackedVector3Array, "inv_mass" PackedFloat32Array, "drivers" (bone index, 4 per vertex,
	// -1 none), "weights", "follower" PackedInt32Array (bone or -1), "tangent" (vertex or -1), "roots" (kinematic root or -1), "tether" (path length to it),
	// "constraints" PackedInt32Array (pairs), "lengths", "capsules": [{"bone", "position",
	// "rotation", "radius1", "radius2", "height"}]}]} (docs/07 A10, A11); empty on error.
	Dictionary model_info(int id);
	// Actors showing appearance `id` (docs/07 A12, A13): [{"id", "name", "addons": [{"type",
	// "appearance", "name"}], "loadouts": [{"main_hand", "off_hand"} item SNOs or -1]}]. The first call indexes group 1 (about 40 s).
	Array model_actors(int id);
	// An item (group 73) as a model (docs/07 A13): {"item", "name", "actor", "appearance",
	// "item_type", "type_name"}; empty on error.
	Dictionary item_look(int item);
	// An NPC actor's body (docs/07 A14): {"actor", "name", "appearance" (its skeleton), "looks"
	// (generated looks), "parts": [{"type", "suffix", "appearance", "name", "style"}], "loadouts":
	// [{"main_hand", "off_hand"}]}. `look` past the generated ones: each type's first component.
	Dictionary npc(int actor, int look, PackedInt64Array components);
	// A scene's layout (docs/09 W1-W3): {"id", "name", "appearance", "tile": Vector2, "bounds":
	// [center, extent], "layers": [{"marker_set", "name", "instances", "markers"}], "instances":
	// PackedInt32Array of appearances, "looks": their look indices (W2a), "transforms": PackedFloat32Array, 10 per instance
	// (position xyz, rotation xyzw, scale xyz, scene space, Z up), "markers": [{"group", "sno",
	// "type", "position", "rotation", "scale"}], "terrains": [{"position", "size", "density",
	// "samples": Vector2i, "unit", "material", "raw": PackedFloat32Array}] (W4), "lights": [{"type"
	// (1 point, 2 spot), "position", "rotation", "color", "intensity", "radius", "falloff",
	// "hotspot", "exponent", "sno"}] (W7)}.
	Dictionary scene_layout(int id);
	bool scene_layout_step(int id, double ms);
	// 10 M17: marker sets alone laid out as a scene (world positions): a subzone's layers. Markers
	// carry "id" (nID) and "layer" (their set), as in scene_layout.
	Dictionary marker_sets_layout(const PackedInt32Array &marker_sets);
	// A world's fixed layout (docs/09 W5): {"id", "name", "chunks": [{"scene", "position",
	// "rotation", "level_area"}]}; empty chunks for worlds built at run time.
	Dictionary world_layout(int id);
	// A dungeon layout of our own generator (core/src/game/dungeon.h, docs/11_dungeons.md) over
	// world `id`'s tile pools: {"name", "ok", "note", "tiles", "chunks": [{"scene", "name", "role",
	// "mask", "position" (the tile's corner, metres), "rotation" (identity)}]}, the perimeter blocks
	// only with `perimeter`. `length` is the main path in cells. Empty on error.
	Dictionary dungeon_layout(int id, int seed, int length, bool perimeter, int mask_open = 77, float rise_min = 2.0f,
							  const PackedInt32Array &must = PackedInt32Array(), const PackedInt32Array &beside = PackedInt32Array(), bool sets_apart = true, const PackedFloat32Array &people = PackedFloat32Array(), int looks = 1);   // sets_apart: dungeon::Params.share_out; must: the rooms in order, each {scene, side in, side out, variant}
	// The largest texture side in GLBs and material colours from now on (a smaller mip is used);
	// 0 for no limit.
	void set_texture_max_size(int size);
	// A material's colour as drawn (docs/07 A9, A9g), or null.
	Ref<Image> material_color(int material);
	// W8a. A particle system's first keys: {"id", "material", "appearance", "duration",
	// "spawn_rate", "count", "lifetime", "scale_min", "scale_max", "scale_start", "scale_end",
	// "alpha", "intensity", "color": Color, "velocity": Vector3, "velocity_spread": Vector3, "system_scale",
	// "aspect": Vector2, "emitter_cone", "noise" (W8c), "emitter", "emitter_radius",
	// "emitter_height", "frames_x", "frames_y", "frames" (W8b), "sprite": Image}. The sprite is the mask's red channel as alpha, tinted by
	// the mean colour of the material's gradient (slot 11): our guess, not the game's shader.
	Dictionary particle(int id);
	// W9. An appearance's collision: {"meshes": [{"flags", "triangles", "vertices":
	// PackedVector3Array (three per triangle, unindexed, Z up), "colors": PackedColorArray (one per
	// vertex: ground green, a blocking wall red, other walls grey, faces pointing down dark)}],
	// "heightfields": [{"position", "rotation", "water", "size": Vector2i, "cell",
	// "heights": PackedFloat32Array (metres), "holes": PackedByteArray (1 = no ground)}] (W9b)}.
	Dictionary collision(int appearance);
	// W6h, W6j. A scene's navigation cells as voxel surfaces: [{"id", "x", "y", "level",
	// "origin": Vector3 (metres), "blocks", "blocks_skipped", "surfaces", "vertices":
	// PackedVector3Array (a small square per surface, two triangles, Z up), "colors": one per
	// vertex (green with 2 m or more of free space above, orange with less)}]. A surface is a
	// solid voxel with a free one right above it.
	Array navigation(int scene);
	// W6n. A path over scene `scene`'s navigation voxels between two points (metres, Z up): the
	// floor centre of each 0.5 m step, start and goal included; empty when there is none.
	PackedVector3Array find_path(int scene, Vector3 from, Vector3 to);
	// 10 M5. An actor's appearance and its animations by power name (AnimKey_Neutral, AnimKey_Run,
	// ...) from its anim sets: {"name", "appearance", "animations": {power name: animation SNO}}.
	Dictionary actor_animations(int actor);
	// Wwise .wem: a SoundDefinition's first media-bank .wem, converted to Ogg Vorbis (empty on error).
	PackedByteArray sound_ogg(int sound);
	Array media_oggs(int bank, const PackedInt64Array &media);
	// A conversation line's voice: plpl_speech/child/<bank>-<index> (.wem) to Ogg Vorbis.
	PackedByteArray speech_ogg(int bank, int index);
	PackedByteArray bank_file_ogg(int bank, int index);
	// A whole Ogg Vorbis sound (a film's, as speech_ogg gives it), its channels mixed to two: {"rate", "channels" (of the file),
	// "data": 16-bit samples, left and right by turns}, or {"error"}. Reads nothing of the storage: for any thread.
	Dictionary mix_ogg(const PackedByteArray &ogg) const;
	// 10 M10. The hero hair colour from a HairColorDefinition (group 134); later GLBs use it.
	void set_hair_color(int id);
	// 07 A15. Dyes (group 122): [{"id", "name", "hidden", "swatch": 4 Colors}], and the dye that
	// model_glb and the hero parts lay over materials with a dye mask (0: none, as stored).
	Array dyes();
	void set_dye(int id);
	// 10 M15. The wardrobe of a player actor: [5 Arrays, helm, chest, gloves, legs, boots] of
	// {"item", "style", "appearance", "name" (the item's), "part", "dyes": PackedInt32Array}; and
	// the style per slot that later hero parts use (0 the default set, below 0 nothing).
	Array wardrobe(int actor);
	void set_hero_armour(PackedInt32Array styles);
	// 10 M15. A player actor's main hand, off hand and back items: [3 Arrays] of {"item", "name",
	// "actor", "type"}, one per item actor.
	Array wardrobe_gear(int actor);
	// 10 M16: [mounts, armour, trophies, companions], each [{item, name, type, target, target_name, body}]
	Array mount_gear();
	// 10 M16: {anim_set, set_name, anims: {power key: anim SNO}} of a hero riding a mount type
	Dictionary rider_anims(int actor, int mount_type);
	// 10 M15. The wardrobe pose for `actor` holding `main` and `off` (item SNOs, 0 none):
	// {"weapon_class", "anim_set", "set_name", "anim", "anim_name"}; anim -1 when none fits.
	Dictionary wardrobe_pose(int actor, int main, int off);
	void set_hero_style(int face, int hair, bool armour = true, int beard = -1, int jewelry = -1);
	// 10 M12: the eye colour (131), makeup (132), marking (115) and marking colour (133) records;
	// -1 or an empty record: none (core HeroLooks).
	void set_hero_looks(int eye, int makeup, int marking, int marking_color);
	// 10 M11. Hair colours for the menu: [{"id", "name", "color": Color (the mid colour),
	// "root", "tip": Color}] in the game's sort order, those usable by `actor`'s class only
	// (fUsableByClass[ePlayerClass]); all of them for a non-player actor or -1.
	Array hair_colors(int actor);
	// 10 M11. A player actor's skin colour choices (arSkinColorChoices): [{"index", "label",
	// "color": Color (rgbaUIDisplayColor), "base", "hue", "saturation", "value", "darken"}].
	Array skin_colors(int actor);
	// 10 M11. The hero skin colour from `actor`'s choice `index` (HYPOTHESIS, docs/10 M11); index
	// -1 (or out of range): the skin textures as they are. Later GLBs use it.
	void set_skin_color(int actor, int index);
	// A generated person's shade for the models made from now on: [hue, saturation, value, darken] of a PersonaSkinColor; empty: none.
	void set_person_skin(PackedFloat32Array tint);
	PackedByteArray colour_cube(int id, int side);
	void set_person_hair(PackedByteArray colors);
	// W6o. The same over several placed scenes: chunks as world_layout gives them ({"scene",
	// "position", "rotation"}); points in world metres. Chunks turned other than by quarter turns
	// about Z are left out.
	PackedVector3Array find_path_chunks(Array chunks, Vector3 from, Vector3 to);
	// 10 M6. A navigation grid kept between calls, for play: nav_build reads the chunks' cells and
	// terrains once (returns the number of columns); nav_path finds and smooths a path on it;
	// nav_floor gives the floor in the column under `p` nearest to p.z (within `reach` columns
	// across), or null.
	// `marker_sets`: world layers whose props are obstacles too (S9), at world positions.
	// `in_group`: how many of them are one part of the grid (0: ours); the grid is the same (checks/check_nav_layers.gd).
	int64_t nav_build(Array chunks, const PackedInt32Array &marker_sets = PackedInt32Array(), int in_group = 0);
	int64_t set_server_lays(const godot::String &text, bool another = false);
	void set_look_variants(bool on);
	void set_layer_labels(bool on, const godot::PackedInt64Array &labels, const godot::Dictionary &variants = godot::Dictionary(),
						  const godot::Dictionary &extra = godot::Dictionary());
	godot::PackedInt32Array prefabs_naming(int sno, bool layers = false);
	godot::PackedInt32Array dungeon_tiles(int id);
	godot::PackedInt32Array dungeon_plan_sets(int id);   // [marker set, the plan's tile that lists it, ...] of a world that is one plan laid by hand
	godot::PackedInt32Array dungeon_pool_sets(int id);
	godot::PackedInt32Array area_sets(int area);
	godot::Dictionary renamed_layers();
	godot::Dictionary layers_naming(const godot::PackedInt64Array &numbers);
	godot::Dictionary nav_dark(godot::Vector3 from, godot::Vector3 to, float near_by, float dark);
	void nav_yield(const godot::PackedVector3Array &places, float radius);
	godot::PackedVector3Array nav_reach(godot::Vector3 from, godot::Vector3 to);
	godot::String nav_column(godot::Vector3 at, int below, int above);
	// For checks: what the process holds, in bytes, as the system counts it (working_set, private,
	// peak_working_set; none where the system is not asked), and what of it this storage knows of:
	// combined_cached (the combined record file held), scenes, prop_collisions, nav_cell_scenes.
	// `parts`: also what each table and cache of ours holds, found by copying it, and the process's
	// memory by kind (heap.h); some 100 ms, for reports, and only while the worker reads nothing.
	godot::Dictionary memory(bool parts = false);
	void watch_reads(const godot::Callable &report);
	void worker_reads(bool on);
	int64_t foreign_reads() const { return foreign_reads_.load(); }
	// `near_by`: with the goal closed, the way to the place nearest to it that can be reached, at
	// most so many metres from it (NavGrid::find_path). nav_last: [the places the last search went
	// through, whether it came to the goal itself].
	PackedVector3Array nav_path(Vector3 from, Vector3 to, float near_by = 0.0f);
	Array nav_last() const;
	// The same search for another thread: beside the play, beside nav_swap and others like it. It holds the
	// grid it began with. {path, expanded, reached, error}; nav_last and get_error are not told.
	// `links`: over traversals too (docs/09 W6v); "crossings" then tells which steps of the path go over one:
	// [{at (the step from path[at] to path[at + 1]), kind (eTraversalType), actor, radius, from, to, way}].
	// `most` places are gone through at the most (0: no such end); "cut" tells that the search ended so.
	// The way round bodies that stand so close that none of them has room round it (hero.gd _walk_round_heap): over places `step` m
	// apart no further than `reach` m from `from`, to within a step of `goal`; between two no more than `climb` m up or down, and
	// from `level` m on only where a way of no more than `places` of the grid's own leads there (not longer than three times the
	// straight one and 1.5 m). `bodies`: thirteen numbers each (hero.gd _flat_bodies), none nearer than `radius`.
	// {path (empty: there is none), places (looked at)}.
	Dictionary nav_round(Vector3 from, Vector3 goal, float step, float reach, float climb, float level, int64_t places, float radius, PackedFloat32Array bodies);
	Dictionary nav_search(Vector3 from, Vector3 to, float near_by = 0.0f, bool links = false, int64_t most = 0);
	// The traversals of the grid in use that lead somewhere, each as one of the crossings (no "at"), and a
	// number that is another whenever the grid is.
	Array nav_links() const;
	int64_t nav_version() const { return nav_version_; }
	// The straight walk from a floor point towards another, as far as the ground lets one go.
	PackedVector3Array nav_straight(Vector3 from, Vector3 to);
	// W6r: obstacles that come and go with the quest's progress: whether any changed, the grid built
	// again beside the one in use (on a worker, in parts), and the exchange of the two.
	bool nav_stale();
	void nav_begin(Array chunks = Array());
	void nav_more_layers(const PackedInt32Array &marker_sets);
	bool nav_step(double ms);
	void nav_let_go();
	// Ours: where the parts of chunks are stored between runs ("": nowhere), a folder of their own beside others like
	// it. nav_store_one, on the worker while nothing waits for it: writes one part laid since; the number still to
	// be written. nav_store_trim: the longest unused go until `most` bytes stay (NavStore::trim); how many stay.
	void nav_store_in(const String &folder);
	bool nav_stored(const Dictionary &chunk);   // whether that chunk's part is there (its mask with it)
	int64_t nav_store_one();
	String nav_store_told() const;              // for the log: the folder, what was written, what was refused and why
	int64_t nav_store_trim(int64_t most);
	bool nav_swap();
	// For checks, on the worker: whether the grid in use is the one laid whole for the same chunks.
	bool nav_as_whole();
	// For checks: one number of the grid in use (NavGrid::fingerprint).
	int64_t nav_fingerprint() const { return nav_ ? int64_t(nav_->fingerprint()) : 0; }
	// S9 G8: quest progress ({quest: [state, step uid]}, and "public" where the game is a public one) for markers' visibility conditions; layouts
	// leave out the actors whose condition does not hold. An empty dictionary turns this off.
	void set_quest_progress(Dictionary progress);
	void set_season(const String &name);   // the hero's season (SeasonDefinition's name), kept whatever the progress
	// A tile's minimap mask as the walk grid takes it (NavGrid::open_unmapped).
	PackedByteArray tile_mask(const PackedByteArray &mask, int w, int h, Vector2 size, int sides, int open_from) const;
	bool condition_holds(int condition);
	bool condition_now(int condition);   // the same, asked from beside's thread too
	// Whether a condition read so far asks how many events this callback of the quest has had.
	bool callback_watched(int quest, int callback) const;
	bool foe_watched(int marker_set, int marker) const;
	// Whether each of them would hold for another quest progress (as set_quest_progress takes it), which
	// is not set by this: condition -> bool. What the next phase shows is read ahead with it.
	void open_conditions(const godot::PackedInt32Array &conditions);
	godot::Dictionary conditions_with(const godot::PackedInt32Array &conditions, godot::Dictionary progress);
	Variant nav_ground(Vector3 p);   // the height of the ground itself there (NavGrid::ground_at), or null
	Variant nav_floor(Vector3 p, int reach = 0);
	// The same, of the places from which one can walk on (NavGrid::settle); null when there is none.
	Variant nav_stand(Vector3 p, int reach = 0);
	// Animations (docs/08): those naming appearance `id`, [{"id", "name"}] by name. The first call
	// indexes group 6 (a few seconds).
	Array model_animations(int id);
	// One animation's permutation sampled for appearance `appearance`: {"name", "fps", "loop",
	// "length", "keys", "permutations", "tracks": [{"bone": glTF bone name, "rotation":
	// PackedFloat32Array (x, y, z, w per key), "translation" (x, y, z), "scale" (or empty)}]}.
	// Keys sit at key / fps seconds. Empty on error.
	Dictionary animation_clip(int id, int appearance, int permutation);
	bool vat_moves(int appearance);
	// Whether a part of the model, in any of its looks, is only a mark round it or a rim in the ground's picture (A9h).
	bool has_mark_or_ground(int appearance);
	bool has_faded_surface(int appearance);
	bool has_named_glow(int appearance);
	bool has_day_glow(int appearance);
	int worn_look(int appearance, int look, int variant);
	bool has_shader_look(int appearance);
	Dictionary vat_tracks(int appearance, int look, float fps, int keys);  // docs/10_actors.md M18c

protected:
	static void _bind_methods();

private:
	Dictionary layout_of(int id, const std::vector<int32_t> &marker_sets);
	friend class SwUi;  // 10 M12: the UI reader (sw_ui.h) uses the same store and definitions
	sw::game::SnoStore *sno();
	// Reads beside the worker. The storage is not made for two threads at once (its caches, its
	// error text): the game reads on one worker (game.gd run) and nothing else may read while
	// that job runs. worker_reads(true) is called on the worker's thread when its job begins,
	// worker_reads(false) when it ends; a read from any other thread between the two is counted
	// (foreign_reads), and one from the thread that called watch_reads (the main thread) calls
	// `report`, so the game can say which script asked.
	std::atomic<bool> worker_on_{false};
	std::thread::id worker_thread_, main_thread_;
	std::atomic<int64_t> foreign_reads_{0};
	godot::Callable read_report_;
	bool reporting_ = false;
	Ref<SwStorage> first_;            // whose reader this is (beside), null: nobody's
	std::mutex labels_lock_;          // beside's reads of layouts against set_layer_labels
	std::shared_ptr<sw::Storage> storage_;
	std::shared_ptr<sw::game::SnoStore> sno_;
	std::shared_ptr<sw::game::NavGrid> nav_;       // changed on the main thread, under nav_next_lock_
	// The locks' order, from the outside in: condition_lock_ or text_lock_ (never both), SnoStore's,
	// LocalStorage's read lock; ErrorText's own is innermost. scene_cache_lock_ is not held over a read.
	std::map<int32_t, std::vector<sw::game::CollisionMesh>> prop_collision_;
	std::map<std::pair<int32_t, int>, bool> look_draws_;   // (appearance, look): whether it shows anything
	// Guards progress_, use_progress_, condition_cache_ and nav_conditions_: the main thread sets the
	// progress at a quest's phase while the worker builds the grid. Not recursive: condition_holds
	// takes it, so it is not called with it held.
	std::mutex condition_lock_;
	sw::game::QuestProgress progress_;
	bool use_progress_ = false;
	std::map<int32_t, bool> condition_cache_;
	std::set<int32_t> conditions_open_;   // held whatever they ask: open_conditions
	size_t drop_hidden(sw::game::SceneLayout &sc);  // appearance -> its collision meshes
	int64_t nav_version_ = 0;
	std::shared_ptr<sw::game::NavGrid> nav_old_;   // the one nav_swap took out of use, until nav_let_go
	std::unique_ptr<sw::game::NavGrid> nav_next_;   // the finished one, until nav_swap
	// Held for the hand-over alone: the next job may have started when the last one's nav_swap comes.
	std::mutex nav_next_lock_;
	Array nav_chunks_;                              // what nav_ was built from
	std::vector<int32_t> nav_layers_;
	// Scenes read once for the grid and the layout both (a chunk's scene was read twice, and again
	// at every rebuild); kept for the scenes of the grid's chunks, and the SCENE_KEEP (ours) others asked for last.
	std::map<int32_t, std::shared_ptr<const sw::game::SceneLayout>> scene_cache_;
	int64_t held_open_ = 0, held_tables_ = 0, held_defs_ = 0;   // bytes kept by opening, by CoreTOC, by the definitions
	std::vector<int32_t> scene_order_;     // those kept, the one asked for last at the end
	void scene_used(int32_t id);           // (with scene_cache_lock_ held)
	std::map<int32_t, bool> nav_scenes_;   // the scenes of the grid's chunks (under scene_cache_lock_)
	// The appearance the last clip was made for: a monster's clips are asked for one after another, and its record with
	// all its meshes was read again for each.
	std::shared_ptr<const sw::game::Appearance> clip_appearance(int id);
	std::shared_ptr<const sw::game::Appearance> clip_appearance_;
	std::mutex clip_appearance_lock_;   // held over the read: another thread's clip waits for it
	std::mutex scene_cache_lock_;   // layouts are asked for on the worker and on the main thread
	std::map<int32_t, std::vector<sw::game::NavCell>> nav_cells_cache_;
	std::shared_ptr<const sw::game::SceneLayout> scene_of(int32_t id);
	std::shared_ptr<const sw::game::SceneLayout> scene_kept(int32_t id, std::shared_ptr<const sw::game::SceneLayout> made);
	std::unique_ptr<sw::game::LayoutReads> layout_reads_;   // of the layout under way (scene_layout_step, the worker's alone)
	int32_t layout_reads_id_ = -1;
	bool nav_condition(int32_t id);
	std::map<int32_t, bool> nav_conditions_;        // the conditions that decided its obstacles
	// The world's layers in groups, each read once for the grid and a part of its own there (nav_build.h). Ours: how many
	// in one. Those put down later are groups of their own, so that the 160 there are neither read nor laid again (2 to 4 s).
	static const size_t NAV_LAYERS_IN_GROUP = 8;
	std::vector<std::vector<int32_t>> nav_layer_groups_;
	std::vector<std::shared_ptr<const sw::game::SceneLayout>> nav_layer_layouts_;   // by group; null: not read yet
	std::unique_ptr<sw::game::LayoutReads> nav_layer_reads_;            // records read for the groups of the build under way
	double nav_step_ms_ = 0;                                           // of the stretch under way, 0: to the end
	void nav_group(const std::vector<int32_t> &sets, size_t in_one);
	std::unique_ptr<sw::game::NavBuild> nav_making_;                   // the build under way: the worker's alone
	sw::game::NavPieces nav_pieces_;                                   // its parts, kept for the next one: the worker's alone
	uint64_t lays_as_ = 0;                                             // W3t: the user's own table of laid things, 0: ours
	void scenes_read_anew();
	sw::game::NavStore nav_store_;                                     // the worker's alone
	int64_t nav_store_wrote_ = 0, nav_store_failed_ = 0;               // parts
	std::map<std::string, int64_t> nav_store_refused_;                 // files, by the reason
	std::unique_ptr<sw::game::NavBuild> nav_of(const Array &chunks, bool layers, bool whole = false);
	int64_t nav_made();
	void nav_yielded(sw::game::NavGrid &g);
	std::vector<std::pair<std::vector<std::array<float, 2>>, float>> nav_yields_;   // W6s6: places, radius (under nav_next_lock_)
	std::string nav_told(const sw::game::NavBuild &b, const sw::game::NavGrid &g) const;
	const std::vector<sw::game::CollisionMesh> &collision_of(int32_t appearance);
	int64_t nav_grid_of(const Array &chunks, std::unique_ptr<sw::game::NavGrid> &out);
	String game_dir_;
	std::shared_ptr<sw::game::TypeDefs> defs_;
	std::mutex text_lock_;   // texts_ and balance_: made and filled at the first question for them
	std::unique_ptr<sw::game::Texts> texts_;
	std::unique_ptr<sw::game::Balance> balance_;
	std::unique_ptr<std::map<int32_t, std::vector<int32_t>>> anim_index_;
	std::unique_ptr<std::map<int32_t, std::vector<sw::game::ActorInfo>>> actor_index_;
	std::shared_ptr<std::map<int32_t, std::vector<int32_t>>> area_sets_;  // level area -> the sets its table of spawns names
	std::shared_ptr<void> dungeon_;  // the dependency edges and the scene tile cache (sw_storage.cpp)
	ErrorText error_;
};

}  // namespace godot
