#include "sw_storage.h"

#include <cstdio>
#include <cstdlib>
#include <unordered_map>

#include <set>
#include <chrono>

#include "heap.h"
#include "game/survey.h"
#include "game/condition.h"

#include <cstdio>

#include "game/hash.h"
#include "game/scene.h"
#include "game/collision.h"
#include "game/navigation.h"
#include "game/pathfind.h"
#include "game/dungeon.h"
#include "game/vat.h"
#include "game/wem_vorbis.h"
#include "game/vorbis_pcm.h"
#include <map>

#include <algorithm>
#include <cstring>
#include <queue>

#ifdef _WIN32
// The process's memory as the system counts it, declared here: <windows.h> is not included in
// this file (its macros would rename what the module calls min, max and the like).
extern "C" {
struct SwProcessMemory {
	unsigned long cb, PageFaultCount;
	size_t PeakWorkingSetSize, WorkingSetSize, QuotaPeakPagedPoolUsage, QuotaPagedPoolUsage, QuotaPeakNonPagedPoolUsage, QuotaNonPagedPoolUsage,
			PagefileUsage, PeakPagefileUsage, PrivateUsage;
};
__declspec(dllimport) void *__stdcall GetCurrentProcess();
__declspec(dllimport) int __stdcall K32GetProcessMemoryInfo(void *process, SwProcessMemory *counters, unsigned long size);
}
#endif

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/classes/file_access.hpp>
#include <godot_cpp/classes/json.hpp>
#include <godot_cpp/variant/array.hpp>

using namespace godot;

static String S(const std::string &s) { return String::utf8(s.c_str(), int(s.size())); }
static std::string U(const String &s) {
	CharString c = s.utf8();
	return std::string(c.get_data(), size_t(c.length()));
}

bool SwStorage::open(const String &dir) {
	clip_appearance_.reset();
	storage_.reset();
	texts_.reset();
	balance_.reset();
	anim_index_.reset();
	actor_index_.reset();
	layout_reads_.reset();
	sno_.reset();
	error_ = "";
	try {
		const int64_t was = sw::heap::mine();
		storage_ = std::make_unique<sw::Storage>(U(dir));
		held_open_ = sw::heap::mine() - was;
		game_dir_ = dir;
		return true;
	} catch (const std::exception &e) {
		error_ = S(e.what());
		return false;
	}
}

Dictionary SwStorage::add_overlay(const String &dir) {
	Dictionary d;
	if (!storage_) return d;
	try {
		const sw::OverlayReport r = storage_->add_overlay(U(dir));
		// what was read without it is let go, as in open()
		clip_appearance_.reset();
		texts_.reset();
		balance_.reset();
		anim_index_.reset();
		actor_index_.reset();
		layout_reads_.reset();
		sno_.reset();
		PackedStringArray unknown, replaced;
		for (auto &p : r.unknown) unknown.push_back(S(p));
		for (auto &p : r.replaced) replaced.push_back(S(p));
		d["files"] = int64_t(r.files);
		d["unknown"] = unknown;
		d["replaced"] = replaced;
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return d;
}

Ref<SwStorage> SwStorage::beside() {
	Ref<SwStorage> r;
	if (first_.is_valid() || !sno() || !defs_) return r;
	r.instantiate();
	r->first_ = Ref<SwStorage>(this);
	r->storage_ = storage_;
	r->sno_ = sno_;
	r->defs_ = defs_;
	return r;
}

PackedInt32Array SwStorage::patched_groups() {
	std::set<int32_t> groups;
	if (auto *s = sno())
		for (int32_t id : s->patched_ids())
			if (auto e = s->toc().by_id(id)) groups.insert(e->group);
	PackedInt32Array out;
	for (int32_t g : groups) out.push_back(g);
	return out;
}

PackedStringArray SwStorage::set_patches(const Array &files) {
	PackedStringArray out;
	auto *s = sno();
	if (!s || !defs_) {
		out.push_back("open a game folder and load definitions first");
		return out;
	}
	sw::game::PatchMap patches;
	std::vector<std::string> wrong;
	for (int64_t i = 0; i < files.size(); ++i) {
		const Array f = files[i];
		if (f.size() < 2) continue;
		const std::string from = U(f[0]), text = U(f[1]);
		try {
			sw::game::read_patches(sw::json::parse(text.data(), text.size()), from, s->toc(), *defs_, patches, wrong);
		} catch (const std::exception &e) {
			wrong.push_back(from + ": " + e.what());
		}
	}
	texts_.reset();
	balance_.reset();
	anim_index_.reset();
	actor_index_.reset();
	clip_appearance_.reset();
	s->set_patches(std::move(patches), defs_.get());
	for (auto &w : s->check_patches()) wrong.push_back(w);
	for (auto &w : wrong) out.push_back(S(w));
	return out;
}

Dictionary SwStorage::info() const {
	Dictionary d;
	if (!storage_) return d;
	for (auto &kv : storage_->build_row()) d[S(kv.first)] = S(kv.second);
	d["files"] = int64_t(storage_->file_count());
	d["game_dir"] = game_dir_;
	d["index_entries"] = int64_t(storage_->local().entry_count());
	d["nested_manifests"] = int64_t(storage_->nested_manifests());
	return d;
}

String SwStorage::file_index(int samples) {
	auto *s = sno();
	if (!s || !defs_) return String();
	try {
		return S(sw::game::file_index(*storage_, *s, *defs_, size_t(std::max(1, samples))));
	} catch (const std::exception &e) {
		error_ = S(e.what());
		return String();
	}
}

PackedStringArray SwStorage::attribute_strings(const String &path) {
	PackedStringArray out;
	try {
		for (auto &s : sw::game::attribute_strings(U(path))) out.push_back(S(s));
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return out;
}

int SwStorage::file_count() const { return storage_ ? int(storage_->file_count()) : 0; }

PackedStringArray SwStorage::list(const String &prefix, int limit) const {
	PackedStringArray out;
	if (!storage_) return out;
	std::string p = sw::Storage::normalize(U(prefix));
	std::vector<std::string> v;
	storage_->for_each_path([&](const std::string &k, const sw::TvfsFile &) {
		if (k.compare(0, p.size(), p) == 0) v.push_back(k);
	});
	std::sort(v.begin(), v.end());
	for (size_t i = 0; i < v.size() && (limit <= 0 || int(i) < limit); ++i) out.push_back(S(v[i]));
	return out;
}

bool SwStorage::has(const String &path) const { return storage_ && storage_->exists(U(path)); }

PackedByteArray SwStorage::payload(int id) {
	PackedByteArray out;
	if (!storage_ || !sno()) return out;
	try {
		if (auto b = sno()->try_read(sw::game::Part::Payload, id)) {
			out.resize(int64_t(b->size()));
			std::copy(b->begin(), b->end(), out.ptrw());
		}
		error_ = "";
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return out;
}

PackedByteArray SwStorage::read(const String &path) {
	PackedByteArray out;
	if (!storage_) return out;
	try {
		sw::Bytes b = storage_->read(U(path));
		out.resize(int64_t(b.size()));
		std::copy(b.begin(), b.end(), out.ptrw());
		error_ = "";
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return out;
}

// W2d: whether a tile's look variant counts for the scenes read from here on.
void SwStorage::set_look_variants(bool on) { sw::game::look_variants.on = on; }

// Which labelled layers the scenes read from here on carry (sw::game::LayerLabels): `on` false
// reads every layer. The scenes kept are let go, so the next read follows the new choice.
// `variants`: {a scene's variant (scene.h scene_variant): the labels on in it besides}.
void SwStorage::set_layer_labels(bool on, const PackedInt64Array &labels, const Dictionary &variants, const Dictionary &extra) {
	std::lock_guard<std::mutex> beside_lock(labels_lock_);
	std::lock_guard<std::mutex> lock(scene_cache_lock_);
	sw::game::layer_labels.on = on;
	sw::game::layer_labels.labels.clear();
	for (int64_t i = 0; i < labels.size(); ++i) sw::game::layer_labels.labels.insert(uint32_t(labels[i]));
	sw::game::layer_labels.variants.clear();
	Array which = variants.keys();
	for (int64_t v = 0; v < which.size(); ++v) {
		PackedInt64Array of = variants[which[v]];
		for (int64_t i = 0; i < of.size(); ++i) sw::game::layer_labels.variants[int(which[v])].insert(uint32_t(of[i]));
	}
	sw::game::layer_labels.extra.clear();
	sw::game::layer_labels.out.clear();
	which = extra.keys();
	for (int64_t v = 0; v < which.size(); ++v) {
		PackedInt32Array of = extra[which[v]];
		if (int(which[v]) == 0) {   // those that are left out (W3i2)
			for (int64_t i = 0; i < of.size(); ++i) sw::game::layer_labels.out.insert(of[i]);
			continue;
		}
		for (int64_t i = 0; i < of.size(); ++i) sw::game::layer_labels.extra[int(which[v])].push_back(of[i]);
	}
	{
		std::vector<uint32_t> of(sw::game::layer_labels.labels.begin(), sw::game::layer_labels.labels.end());
		std::sort(of.begin(), of.end());
		uint64_t h = on ? 14695981039346656037ull : 0;
		if (on)
			for (uint32_t l : of) h = (h ^ l) * 1099511628211ull;
		if (on)
			for (auto &v : sw::game::layer_labels.variants) {
				h = (h ^ uint32_t(v.first)) * 1099511628211ull;
				for (uint32_t l : v.second) h = (h ^ l) * 1099511628211ull;
			}
		if (on)
			for (auto &v : sw::game::layer_labels.extra) {
				h = (h ^ uint32_t(v.first)) * 1099511628211ull;
				for (int32_t l : v.second) h = (h ^ uint32_t(l)) * 1099511628211ull;
			}
		if (on)
			for (int32_t l : sw::game::layer_labels.out) h = (h ^ uint32_t(l)) * 1099511628211ull;
		nav_store_.scenes_as = h ^ lays_as_;
	}
	scenes_read_anew();
}

// The scenes read otherwise from now on: what was made of them is let go (under scene_cache_lock_).
void SwStorage::scenes_read_anew() {
	scene_cache_.clear();
	scene_order_.clear();
	nav_making_.reset();   // it holds what the caches hold
	nav_layer_layouts_.assign(nav_layer_groups_.size(), nullptr);
	nav_layer_reads_.reset();
	nav_cells_cache_.clear();
	nav_pieces_.clear();
}

// The marker sets that stand on their own (prefabs: not a scene's or a subzone's layer, whose
// names end in "(layer)") and whose record holds the number `sno` (an actor a quest waits for
// that no layer places: the server puts its prefab down, and no record points to the prefab).
// The records' bytes are searched as they are, so the caller reads the sets found to be sure.
PackedInt32Array SwStorage::prefabs_naming(int sno_id, bool layers) {
	PackedInt32Array out;
	auto s = sno();
	if (!s) return out;
	const uint32_t want = uint32_t(sno_id);
	for (auto &e : s->toc().entries()) {
		if (e.group != sw::game::MARKER_SET_GROUP || (e.name.find('(') != std::string::npos) != layers) continue;
		try {
			auto b = s->try_read(sw::game::Part::Meta, e.id);
			if (!b) continue;
			const auto &d = *b;
			for (size_t i = 0; i + 4 <= d.size(); i += 4) {
				uint32_t v = uint32_t(d[i]) | uint32_t(d[i + 1]) << 8 | uint32_t(d[i + 2]) << 16 | uint32_t(d[i + 3]) << 24;
				if (v == want) {
					out.push_back(e.id);
					break;
				}
			}
		} catch (const std::exception &) {
		}
	}
	return out;
}

// The scenes' layers made for one place or quest ("<scene> (<kind>_<name>)": the tag has a "_") whose records hold any of
// `numbers`: {number: marker sets}. One pass over them however many numbers are asked for.
Dictionary SwStorage::layers_naming(const PackedInt64Array &numbers) {
	Dictionary out;
	auto s = sno();
	if (!s || numbers.is_empty()) return out;
	std::map<uint32_t, PackedInt32Array> found;
	for (int64_t i = 0; i < numbers.size(); ++i) found[uint32_t(numbers[i])];
	for (auto &e : s->toc().entries()) {
		if (e.group != sw::game::MARKER_SET_GROUP) continue;
		size_t open = e.name.rfind('(');
		if (open == std::string::npos || e.name.find('_', open) == std::string::npos) continue;
		try {
			auto b = s->try_read(sw::game::Part::Meta, e.id);
			if (!b) continue;
			const auto &d = *b;
			for (size_t i = 0; i + 4 <= d.size(); i += 4) {
				auto it = found.find(uint32_t(d[i]) | uint32_t(d[i + 1]) << 8 | uint32_t(d[i + 2]) << 16 | uint32_t(d[i + 3]) << 24);
				if (it != found.end() && (it->second.is_empty() || it->second[it->second.size() - 1] != e.id)) it->second.push_back(e.id);
			}
		} catch (const std::exception &) {
		}
	}
	for (auto &f : found)
		if (!f.second.is_empty()) out[int64_t(f.first)] = f.second;
	return out;
}

void SwStorage::watch_reads(const Callable &report) {
	main_thread_ = std::this_thread::get_id();
	read_report_ = report;
}

void SwStorage::worker_reads(bool on) {
	if (on) worker_thread_ = std::this_thread::get_id();
	worker_on_.store(on);
}

sw::game::SnoStore *SwStorage::sno() {
	if (worker_on_.load(std::memory_order_relaxed)) {
		auto me = std::this_thread::get_id();
		if (me != worker_thread_) {
			++foreign_reads_;
			if (me == main_thread_ && read_report_.is_valid() && !reporting_) {
				reporting_ = true;
				read_report_.call();
				reporting_ = false;
			}
		}
	}
	if (!storage_) return nullptr;
	if (!sno_) {
		try {
			const int64_t was = sw::heap::mine();
			sno_ = std::make_unique<sw::game::SnoStore>(*storage_);
			held_tables_ = sw::heap::mine() - was;
		} catch (const std::exception &e) {
			error_ = S(e.what());
		}
	}
	return sno_.get();
}

Dictionary SwStorage::toc_groups() {
	Dictionary d;
	if (auto s = sno())
		for (auto &kv : s->toc().counts_per_group()) d[kv.first] = int64_t(kv.second);
	return d;
}

PackedInt32Array SwStorage::records_asked() {
	PackedInt32Array a;
	if (auto s = sno())
		for (int32_t id : s->asked()) a.push_back(id);
	return a;
}

Array SwStorage::toc_entries(int group) {
	Array a;
	if (auto s = sno())
		for (auto &e : s->toc().entries())
			if (e.group == group) {
				Dictionary d;
				d["id"] = e.id;
				d["name"] = S(e.name);
				a.push_back(d);
			}
	return a;
}

String SwStorage::sno_name(int id) {
	auto s = sno();
	auto e = s ? s->toc().by_id(sw::game::scene_sno(id)) : nullptr;
	return e ? S(e->name) : String();
}

Dictionary SwStorage::sno_info(int id) {
	id = sw::game::scene_sno(id);
	Dictionary d;
	auto s = sno();
	if (!s) return d;
	if (auto e = s->toc().by_id(id)) d["group"] = e->group, d["name"] = S(e->name);
	try {
		for (auto p : {sw::game::Part::Meta, sw::game::Part::Payload, sw::game::Part::PayLow, sw::game::Part::PayMed}) {
			auto b = s->try_read(p, id);
			d[String(sw::game::part_folder(p))] = b ? int64_t(b->size()) : int64_t(-1);
			if (p == sw::game::Part::Meta && b && b->size() >= sw::game::SNO_HEADER_SIZE) {
				auto h = sw::game::SnoHeader::parse(*b);
				d["format_hash"] = int64_t(h.format_hash);
			}
		}
	} catch (const std::exception &e) {
		d["error"] = S(e.what());
	}
	return d;
}

bool SwStorage::load_definitions(const String &path) {
	try {
		clip_appearance_.reset();
		texts_.reset();
		balance_.reset();
		anim_index_.reset();
		actor_index_.reset();
		if (sno_) sno_->set_patches({}, nullptr);  // they hold the definitions
		const int64_t was = sw::heap::mine();
		defs_ = std::make_unique<sw::game::TypeDefs>(sw::game::TypeDefs::load(sw::read_file(path.utf8().get_data())));
		held_defs_ = sw::heap::mine() - was;
		// W3t: the user's own table, else ours
		const String own = "user://server_lays.json", ours = "res://viewer/server_lays.json";
		const bool users = FileAccess::file_exists(own);
		if (users || FileAccess::file_exists(ours)) set_server_lays(FileAccess::get_file_as_string(users ? own : ours), users);
		return true;
	} catch (const std::exception &e) {
		error_ = S(e.what());
		defs_.reset();
		return false;
	}
}

// W3t. The table of what the server puts down (viewer/server_lays.json, its text; empty: nothing). `another`: it is not the
// one of this version, so the walk grid's stored parts are not those laid with ours. The things put down; -1: not such a file.
int64_t SwStorage::set_server_lays(const String &text, bool another) {
	std::map<int32_t, std::vector<sw::game::SceneMarker>> all;
	int64_t n = 0;
	if (!text.is_empty()) {
		const Variant v = JSON::parse_string(text);
		if (v.get_type() != Variant::DICTIONARY || Dictionary(v).get("prefabs", Variant()).get_type() != Variant::DICTIONARY) {
			error_ = "server_lays.json cannot be read";
			return -1;
		}
		const Dictionary prefabs = Dictionary(v)["prefabs"];
		const Array of = prefabs.keys();
		for (int64_t i = 0; i < of.size(); ++i) {
			const Dictionary p = prefabs[of[i]];
			const Array lays = p.get("lays", Array());
			for (int64_t k = 0; k < lays.size(); ++k) {
				const Dictionary l = lays[k];
				const Array at = l.get("position", Array());
				sw::game::SceneMarker m;
				m.group = int32_t(int64_t(l.get("group", 0))), m.sno = int32_t(int64_t(l.get("sno", 0)));
				if (m.sno <= 0 || at.size() != 3) continue;
				for (int a = 0; a < 3; ++a) m.position[size_t(a)] = float(double(at[a]));
				const double half = double(l.get("turn", 0.0)) * 3.14159265358979 / 360.0;
				m.rotation = {0, 0, float(std::sin(half)), float(std::cos(half))};
				m.solid = bool(l.get("solid", false));
				m.body = int32_t(int64_t(l.get("collision", -1)));
				all[int32_t(String(of[i]).to_int())].push_back(std::move(m));
				++n;
			}
		}
	}
	uint64_t h = 0;
	if (another) {
		h = 14695981039346656037ull;
		const PackedByteArray b = text.to_utf8_buffer();
		for (int64_t i = 0; i < b.size(); ++i) h = (h ^ b[i]) * 1099511628211ull;
	}
	std::lock_guard<std::mutex> beside_lock(labels_lock_);
	std::lock_guard<std::mutex> lock(scene_cache_lock_);
	sw::game::server_lays = std::move(all);
	nav_store_.scenes_as ^= lays_as_ ^ h;
	lays_as_ = h;
	scenes_read_anew();
	return n;
}

void SwStorage::set_locale(const String &locale) {
	std::lock_guard<std::mutex> lock(text_lock_);
	texts_.reset();  // texts of the old locale
	balance_.reset();
	if (auto s = sno()) s->set_locale(locale.utf8().get_data());
}

String SwStorage::record_json(int id) {
	id = sw::game::scene_sno(id);   // (a tile's may carry a variant)
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return String();
	}
	try {
		auto rec = s->record(id);
		if (!rec) {
			error_ = "no record for SNO " + String::num_int64(id);
			return String();
		}
		sw::game::RecordReader rr(*defs_);
		rr.sno_name = [s](int32_t ref) {
			auto e = s->toc().by_id(ref);
			return e ? e->name : std::string();
		};
		std::string out;
		sw::json::write(out, rr.read_record(*rec, s->record_format_hash(id)), -1);
		return String::utf8(out.c_str(), int64_t(out.size()));
	} catch (const std::exception &e) {
		error_ = S(e.what());
		return String();
	}
}

// A record's value as Godot has it after JSON.parse_string of record_json: every number a float, the ones with a fraction by the
// nine digits the text gives. `names`: the fields' names met so far, each made once.
static Variant variant_of(const sw::json::Value &v, std::unordered_map<std::string, Variant> &names) {
	using Kind = sw::json::Value::Kind;
	switch (v.kind) {
		case Kind::Bool: return v.b;
		case Kind::Number: {
			if (double(v.integer) == v.num) return double(v.integer);
			char buf[40];
			std::snprintf(buf, sizeof buf, "%.9g", v.num);
			return std::strtod(buf, nullptr);
		}
		case Kind::String: return String::utf8(v.str.c_str(), int64_t(v.str.size()));
		case Kind::Array: {
			Array out;
			out.resize(int64_t(v.items.size()));
			for (size_t i = 0; i < v.items.size(); ++i) out[int64_t(i)] = variant_of(v.items[i], names);
			return out;
		}
		case Kind::Object: {
			Dictionary out;
			for (auto &f : v.fields) {
				auto it = names.find(f.first);
				if (it == names.end()) it = names.emplace(f.first, String::utf8(f.first.c_str(), int64_t(f.first.size()))).first;
				Variant value = variant_of(f.second, names);
				out[it->second] = value;
			}
			return out;
		}
		default: return Variant();
	}
}

Dictionary SwStorage::record(int id) {
	id = sw::game::scene_sno(id);
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return Dictionary();
	}
	try {
		auto rec = s->record(id);
		if (!rec) {
			error_ = "no record for SNO " + String::num_int64(id);
			return Dictionary();
		}
		sw::game::RecordReader rr(*defs_);
		rr.sno_name = [s](int32_t ref) {
			auto e = s->toc().by_id(ref);
			return e ? e->name : std::string();
		};
		std::unordered_map<std::string, Variant> names;
		return variant_of(rr.read_record(*rec, s->record_format_hash(id)), names);
	} catch (const std::exception &e) {
		error_ = S(e.what());
		return Dictionary();
	}
}

Dictionary SwStorage::shader_defaults(int shader_map) {
	Dictionary out;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return out;
	}
	for (auto &kv : sw::game::map_defaults(*s, *defs_, shader_map)) {
		auto &v = kv.second;
		if (v.size() == 1) out[S(kv.first)] = v[0];
		else {
			Array a;
			for (float x : v) a.push_back(x);
			out[S(kv.first)] = a;
		}
	}
	return out;
}

String SwStorage::record_json_whole(int id) {
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return String();
	}
	try {
		auto rec = s->record(id);
		if (!rec) {
			error_ = "no record for SNO " + String::num_int64(id);
			return String();
		}
		sw::game::RecordReader rr(*defs_);
		rr.sno_name = [s](int32_t ref) {
			auto e = s->toc().by_id(ref);
			return e ? e->name : std::string();
		};
		// The arrays a record keeps in its payload part (a look's bones with their shapes and
		// joints) are read too.
		std::optional<sw::Bytes> payload = s->try_read(sw::game::Part::Payload, id);
		if (payload) rr.external = &*payload;
		std::string out;
		sw::json::write(out, rr.read_record(*rec, s->record_format_hash(id)), -1);
		return String::utf8(out.c_str(), int64_t(out.size()));
	} catch (const std::exception &e) {
		error_ = S(e.what());
		return String();
	}
}

Dictionary SwStorage::texture_image(int id, int level, bool hdr) {
	Dictionary d;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return d;
	}
	try {
		auto rec = s->record(id);
		if (!rec) {
			error_ = "no record for SNO " + String::num_int64(id);
			return d;
		}
		sw::game::RecordReader rr(*defs_);
		auto t = sw::game::Texture::from_record(id, rr.read_record(*rec, s->record_format_hash(id)), *rec);
		for (auto &lv : t.levels) {
			if (lv.face != 0 || int(lv.level) < level) continue;
			std::optional<sw::Bytes> part;
			try {
				part = s->try_read(lv.part, id);
			} catch (const sw::NotFoundError &) {
				continue;  // listed, not stored locally: try a smaller level
			}
			if (!part) continue;
			PackedByteArray px;
			if (hdr) {
				auto f = sw::game::decode_level_float(t, lv, *part);
				px.resize(int64_t(f.size() * sizeof(float)));
				std::memcpy(px.ptrw(), f.data(), f.size() * sizeof(float));
			} else {
				auto rgba = sw::game::decode_level(t, lv, *part);
				px.resize(int64_t(rgba.size()));
				std::copy(rgba.begin(), rgba.end(), px.ptrw());
			}
			d["hdr"] = hdr;
			d["width"] = int64_t(lv.width);
			d["height"] = int64_t(lv.height);
			d["level"] = int64_t(lv.level);
			d["format"] = S(sw::game::tex_format(t.format)->name);
			d["rgba"] = px;
			d["full_width"] = int64_t(t.width);
			d["full_height"] = int64_t(t.height);
			Array frames;  // atlas pieces: [u0, v0, u1, v1] each
			for (auto &f : t.frames) frames.push_back(PackedFloat32Array({f.u0, f.v0, f.u1, f.v1}));
			d["frames"] = frames;
			return d;
		}
		error_ = "texture " + String::num_int64(id) + " has no stored level from " + String::num_int64(level);
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return d;
}

Dictionary SwStorage::texture_blocks(int id, int level, bool mipmaps) {
	Dictionary d;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return d;
	}
	try {
		auto rec = s->record(id);
		if (!rec) {
			error_ = "no record for SNO " + String::num_int64(id);
			return d;
		}
		sw::game::RecordReader rr(*defs_);
		auto t = sw::game::Texture::from_record(id, rr.read_record(*rec, s->record_format_hash(id)), *rec);
		auto fmt = sw::game::tex_format(t.format);
		if (!fmt || fmt->block_dim <= 1 || t.faces != 1) return d;
		using K = sw::game::TexFormat::Kind;
		const char *kind = fmt->kind == K::BC1 ? "BC1" : fmt->kind == K::BC2 ? "BC2" : fmt->kind == K::BC3 ? "BC3" : fmt->kind == K::BC4 ? "BC4" :
						   fmt->kind == K::BC5 ? "BC5" : fmt->kind == K::BC7 ? "BC7" : nullptr;
		if (!kind) return d;
		std::map<sw::game::Part, sw::Bytes> parts;
		auto part_of = [&](sw::game::Part p) -> const sw::Bytes * {
			auto it = parts.find(p);
			if (it != parts.end()) return it->second.empty() ? nullptr : &it->second;
			std::optional<sw::Bytes> b;
			try {
				b = s->try_read(p, id);
			} catch (const sw::NotFoundError &) {
			}
			auto &slot = parts[p];
			if (b) slot = std::move(*b);
			return slot.empty() ? nullptr : &slot;
		};
		for (size_t i = 0; i < t.levels.size(); ++i) {
			const auto &lv = t.levels[i];
			if (lv.face != 0 || int(lv.level) < level) continue;
			const sw::Bytes *part = part_of(lv.part);
			if (!part) continue;  // listed, not stored locally: a smaller level
			bool cut = false;
			std::vector<uint8_t> all = sw::game::level_blocks(t, lv, *part, &cut);
			if (all.empty()) return d;
			// The smaller levels after it, when all of them down to one pixel are stored (what a
			// picture with mipmaps is to the engine); else the level alone.
			bool with_mips = false;
			if (mipmaps) {
				std::vector<uint8_t> chain = all;
				uint32_t w = lv.width, h = lv.height, next = lv.level + 1;
				bool whole = true;
				while (w > 1 || h > 1) {
					w = std::max(1u, w >> 1), h = std::max(1u, h >> 1);
					const sw::game::TexLevel *found = nullptr;
					for (auto &o : t.levels)
						if (o.face == 0 && o.level == next) found = &o;
					const sw::Bytes *op = found && found->width == w && found->height == h ? part_of(found->part) : nullptr;
					if (!op) {
						whole = false;
						break;
					}
					std::vector<uint8_t> b = sw::game::level_blocks(t, *found, *op);
					chain.insert(chain.end(), b.begin(), b.end());
					++next;
				}
				if (whole) all.swap(chain), with_mips = true;
			}
			PackedByteArray px;
			px.resize(int64_t(all.size()));
			std::memcpy(px.ptrw(), all.data(), all.size());
			d["width"] = int64_t(lv.width);
			d["height"] = int64_t(lv.height);
			d["level"] = int64_t(lv.level);
			d["kind"] = S(kind);
			d["format"] = S(fmt->name);
			d["srgb"] = fmt->srgb;
			d["cut_out"] = cut;
			d["mipmaps"] = with_mips;
			d["data"] = px;
			d["full_width"] = int64_t(t.width);
			d["full_height"] = int64_t(t.height);
			return d;
		}
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return d;
}

Dictionary SwStorage::texts(int id) {
	Dictionary d;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return d;
	}
	try {
		std::lock_guard<std::mutex> lock(text_lock_);   // to the end: the table is texts_' own
		if (!texts_) texts_ = std::make_unique<sw::game::Texts>(*s, *defs_);
		auto e = s->toc().by_id(id);
		const sw::game::StringTable *t = e && e->group == sw::game::STRING_LIST_GROUP ? texts_->list(id) : texts_->list_for(id);
		if (!t) {
			error_ = "no string list for SNO " + String::num_int64(id);
			return d;
		}
		for (auto &x : t->entries)
			if (!d.has(S(x.label))) d[S(x.label)] = S(x.text);
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return d;
}

String SwStorage::text(int id, const String &label) {
	Dictionary d = texts(id);
	Array keys = d.keys();
	uint32_t h = sw::game::label_hash(label.utf8().get_data());
	for (int64_t i = 0; i < keys.size(); ++i)
		if (sw::game::label_hash(String(keys[i]).utf8().get_data()) == h) return d[keys[i]];
	return String();
}

String SwStorage::balance_row_json(const String &q) {
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return String();
	}
	try {
		std::lock_guard<std::mutex> lock(text_lock_);
		if (!balance_) {
			auto made = std::make_unique<sw::game::Balance>();
			made->load(*s, *defs_);
			balance_ = std::move(made);   // whole or not at all
		}
		std::string k = q.utf8().get_data();
		uint32_t gbid = k.rfind("0x", 0) == 0 ? uint32_t(std::stoul(k, nullptr, 16)) : sw::game::gbid_hash(k);
		auto r = balance_->row(gbid);
		if (!r) {
			error_ = "no balance row " + q;
			return String();
		}
		std::string out;
		sw::json::write(out, balance_->row_value(*r), -1);
		return S(out);
	} catch (const std::exception &e) {
		error_ = S(e.what());
		return String();
	}
}

Array SwStorage::links(int id) {
	Array a;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return a;
	}
	try {
		auto rec = s->record(id);
		if (!rec) {
			error_ = "no record for SNO " + String::num_int64(id);
			return a;
		}
		auto l = sw::game::collect_links(*defs_, *rec, s->record_format_hash(id));
		for (auto &x : l.snos) {
			Dictionary d;
			d["sno"] = x.id;
			auto e = s->toc().by_id(x.id);
			d["group"] = e ? e->group : x.group;
			d["name"] = e ? S(e->name) : String();
			a.push_back(d);
		}
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return a;
}

PackedStringArray SwStorage::balance_links(int id) {
	PackedStringArray a;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return a;
	}
	try {
		auto rec = s->record(id);
		if (!rec) {
			error_ = "no record for SNO " + String::num_int64(id);
			return a;
		}
		char b[12];
		for (auto &g : sw::game::collect_links(*defs_, *rec, s->record_format_hash(id)).gbids) {
			std::snprintf(b, sizeof b, "0x%08x", g.gbid);
			a.push_back(String(b));
		}
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return a;
}

PackedByteArray SwStorage::model_glb(int id, int lod, int look, bool pbr) {
	PackedByteArray out;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return out;
	}
	try {
		sw::Bytes glb = sw::game::appearance_glb(*s, *defs_, id, size_t(std::max(0, lod)), size_t(std::max(0, look)), nullptr, pbr);
		out.resize(int64_t(glb.size()));
		std::memcpy(out.ptrw(), glb.data(), glb.size());
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return out;
}

// A7f: the parts of a druid's base model that are his animal form, on its whole skeleton; empty when it has none.
PackedByteArray SwStorage::form_glb(int id, int lod, int form) {
	PackedByteArray out;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return out;
	}
	try {
		sw::game::MeshStats none;
		const uint32_t bit = form == 1 ? sw::game::PART_OF_BEAR : sw::game::PART_OF_WOLF;
		sw::Bytes payload;
		auto a = sw::game::load_appearance(*s, *defs_, id, payload);
		bool any = false;
		for (auto &m : a.materials) any |= !m.looks.empty() && (m.looks[0].flags & bit) && m.looks[0].visible() && !(m.looks[0].flags & sw::game::PART_OF_DEATH);
		if (!any) return out;
		sw::Bytes glb = sw::game::appearance_glb(*s, *defs_, id, size_t(std::max(0, lod)), 0, &none, true, {}, bit);
		out.resize(int64_t(glb.size()));
		std::memcpy(out.ptrw(), glb.data(), glb.size());
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return out;
}

Dictionary SwStorage::model_info(int id) {
	Dictionary d;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return d;
	}
	try {
		sw::Bytes payload;
		auto a = sw::game::load_appearance(*s, *defs_, id, payload);
		d["name"] = S(a.name);
		d["lods"] = int64_t(a.lod_count());
		d["bones"] = int64_t(a.bones.size());
		d["looks"] = int64_t(a.looks.size());
		Array mats;
		for (auto &m : a.materials)
			for (auto &l : m.looks)
				if (l.material > 0 && !mats.has(l.material)) mats.push_back(l.material);
		d["materials"] = mats;
		// In the model's own axes (Z up), which are the Skeleton3D's: export_glb turns the root node only.
		auto vec = [](float x, float y, float z) { return Vector3(x, y, z); };
		auto quat = [](const std::array<float, 4> &q) { return Quaternion(q[0], q[1], q[2], q[3]); };
		Array hps;
		for (auto &h : a.hardpoints) {
			Dictionary e;
			e["name"] = S(sw::game::hardpoint_name(h.hash));
			e["hash"] = int64_t(h.hash);
			e["bone"] = h.bone >= 0 ? S(sw::game::bone_name(a.bones[size_t(h.bone)], size_t(h.bone))) : String();
			e["position"] = vec(h.transform.p[0], h.transform.p[1], h.transform.p[2]);
			e["rotation"] = quat(h.transform.q);
			hps.push_back(e);
		}
		d["hardpoints"] = hps;
		// S9 G6: the bones at the bind pose (model space), for models whose GLB carries no skeleton
		// (the camera rig: its one mesh is hidden)
		Array skel;
		for (size_t bi = 0; bi < a.bones.size(); ++bi) {
			auto &b = a.bones[bi];
			Dictionary e;
			e["name"] = S(sw::game::bone_name(b, bi));
			e["parent"] = b.parent;
			e["position"] = vec(b.transform.p[0], b.transform.p[1], b.transform.p[2]);
			e["rotation"] = quat(b.transform.q);
			skel.push_back(e);
		}
		d["skeleton"] = skel;
		Array cloth;
		for (size_t ci = 0; ci < a.cloth.size(); ++ci) {
			auto &c = a.cloth[ci];
			Dictionary e;
			// Which LOD carries it, and the ClothDefinition (tuning) per look, from its sub-object's material.
			PackedInt32Array tunings;
			int64_t lod_of = -1;
			for (auto &ch : a.chunks)
				for (size_t li = 0; li < ch.lods.size(); ++li)
					for (auto &so : ch.lods[li].sub_objects)
						if (so.cloth == int32_t(ci)) {
							lod_of = int64_t(li);
							e["piece"] = int64_t(so.hash);   // what ChangeClothParameters.szSubObjectName names
							if (so.material >= 0 && size_t(so.material) < a.materials.size())
								for (auto &lk : a.materials[size_t(so.material)].looks) {
									tunings.push_back(lk.cloth);
									if (tunings.size() > 1) continue;
									// A10e: the other terms of its first look
									if (lk.cloth_fine > 0) e["fine"] = lk.cloth_fine;
									if (!lk.cloth_mounted.empty()) {
										PackedInt32Array ms;
										for (int32_t x : lk.cloth_mounted) ms.push_back(x);
										e["mounted"] = ms;
									}
									Array by;
									for (auto &cc : lk.cloth_clips) {
										Dictionary o;
										PackedInt32Array clips;
										for (int32_t x : cc.clips) clips.push_back(x);
										o["clips"] = clips, o["cloth"] = cc.cloth, o["blend"] = cc.blend;
										by.push_back(o);
									}
									if (!by.is_empty()) e["by_clip"] = by;
								}
						}
			e["lod"] = lod_of;
			e["tuning"] = tunings;
			e["name"] = S(c.name);
			e["vertices"] = int64_t(c.vertex_count);
			e["kinematic"] = int64_t(c.kinematic_count);
			PackedVector3Array bind;
			for (size_t v = 0; v < c.vertex_count; ++v) bind.push_back(vec(c.bind[v * 3], c.bind[v * 3 + 1], c.bind[v * 3 + 2]));
			e["bind"] = bind;
			PackedFloat32Array im, w, len;
			for (float x : c.inv_mass) im.push_back(x);
			for (float x : c.weights) w.push_back(x);
			for (float x : c.lengths) len.push_back(x);
			e["inv_mass"] = im, e["weights"] = w, e["lengths"] = len;
			PackedInt32Array roots;
			PackedFloat32Array tether;
			for (int32_t x : c.root) roots.push_back(x);
			for (float x : c.tether) tether.push_back(x);
			e["roots"] = roots, e["tether"] = tether;
			PackedInt32Array dr, fo, ta, co;
			for (int32_t x : c.drivers) dr.push_back(x);
			for (int32_t x : c.follower) fo.push_back(x);
			for (int32_t x : c.tangent) ta.push_back(x);
			for (uint32_t x : c.constraints) co.push_back(int32_t(x));
			e["drivers"] = dr, e["follower"] = fo, e["tangent"] = ta, e["constraints"] = co;
			Array caps;
			for (auto &k : c.capsules) {
				Dictionary cd;
				cd["bone"] = k.bone;
				cd["position"] = vec(k.local.p[0], k.local.p[1], k.local.p[2]);
				cd["rotation"] = quat(k.local.q);
				cd["radius1"] = k.radius1, cd["radius2"] = k.radius2, cd["height"] = k.height, cd["friction"] = k.friction;
				caps.push_back(cd);
			}
			e["capsules"] = caps;
			Array planes;
			for (auto &k : c.planes) {
				Dictionary pd;
				pd["bone"] = k.bone, pd["friction"] = k.friction;
				pd["position"] = vec(k.local.p[0], k.local.p[1], k.local.p[2]);
				pd["rotation"] = quat(k.local.q);
				planes.push_back(pd);
			}
			e["planes"] = planes;
			PackedInt32Array kinds, levels, tris;
			PackedFloat32Array blend, anim;
			for (uint8_t x : c.kinds) kinds.push_back(x);
			for (int32_t x : c.levels) levels.push_back(x);
			for (uint32_t x : c.triangles) tris.push_back(int32_t(x));
			for (float x : c.blend) blend.push_back(x);
			for (float x : c.anim) anim.push_back(x);
			e["kinds"] = kinds, e["levels"] = levels, e["triangles"] = tris, e["blend"] = blend, e["anim"] = anim;
			cloth.push_back(e);
		}
		d["cloth"] = cloth;
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return d;
}

Array SwStorage::model_actors(int id) {
	Array out;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return out;
	}
	try {
		if (!actor_index_) actor_index_ = std::make_unique<std::map<int32_t, std::vector<sw::game::ActorInfo>>>(sw::game::actor_index(*s, *defs_));
		auto it = actor_index_->find(id);
		if (it == actor_index_->end()) return out;
		for (auto &a : it->second) {
			Dictionary d;
			d["id"] = a.id;
			d["name"] = S(a.name);
			Array addons;
			for (auto &o : a.addons) {
				Dictionary e;
				e["type"] = int64_t(o.type);
				e["appearance"] = o.appearance;
				auto te = s->toc().by_id(o.appearance);
				e["name"] = S(te ? te->name : std::string());
				addons.push_back(e);
			}
			d["addons"] = addons;
			Array loadouts;
			for (auto &l : a.loadouts) {
				Dictionary e;
				e["main_hand"] = l.main_hand;
				e["off_hand"] = l.off_hand;
				loadouts.push_back(e);
			}
			d["loadouts"] = loadouts;
			d["npc_set"] = a.npc_set;
			d["npc_looks"] = int64_t(a.npc_looks.size());
			out.push_back(d);
		}
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return out;
}

Dictionary SwStorage::item_look(int item) {
	Dictionary d;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return d;
	}
	try {
		auto l = sw::game::item_look(*s, *defs_, item);
		d["item"] = l.item;
		d["name"] = S(l.name);
		d["actor"] = l.actor;
		d["appearance"] = l.appearance;
		d["item_type"] = l.item_type;
		auto te = s->toc().by_id(l.item_type);
		d["type_name"] = S(te ? te->name : std::string());
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return d;
}

Dictionary SwStorage::actor_animations(int actor) {
	Dictionary d;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return d;
	}
	try {
		auto a = sw::game::load_actor(*s, *defs_, actor);
		d["name"] = S(a.name);
		{   // W3f: a foe that is a mark wearing a prefab: the looks and clips of what stands in the prefab's middle
			sw::game::RecordReader rr(*defs_);
			std::map<int32_t, sw::json::Value> had;
			auto read = [&](int32_t id) -> const sw::json::Value * {
				auto it = had.find(id);
				if (it != had.end()) return &it->second;
				auto rec = s->record(id);
				return rec ? &had.emplace(id, rr.read_record(*rec, s->record_format_hash(id))).first->second : nullptr;
			};
			sw::game::SceneMarker mark;
			if (auto ar = read(actor))
				if (int32_t core = sw::game::prefab_core(*ar, read, &mark); core > 0) {
					const auto &p = mark.position;
					const auto &q = mark.rotation;
					const auto &z = mark.scale;
					d["core_at"] = Transform3D(Basis(Quaternion(q[0], q[1], q[2], q[3]).normalized()).scaled_local(Vector3(z[0], z[1], z[2])), Vector3(p[0], p[1], p[2]));
					a = sw::game::load_actor(*s, *defs_, core);
					d["core"] = core;
				}
		}
		d["appearance"] = a.appearance;
		Dictionary an;
		for (auto &kv : sw::game::actor_animations(*s, *defs_, a)) an[S(kv.first)] = kv.second;
		d["animations"] = an;
		// 10 M8: a player's body parts (empty unless the appearance is "<prefix>_base00"), in the
		// armour set it starts with (HYPOTHESIS, see hero_start_set): arAppearanceSets[0] ->
		// arAppearances[0], "<prefix>_<set>_<slot>" (actor 176832 -> 1674011 -> barM_stor196_TRS)
		sw::game::hero_start_set.clear();
		try {
			sw::game::RecordReader rr(*defs_);
			auto read = [&](int id) -> std::optional<sw::json::Value> {
				auto rec = id > 0 ? s->record(id) : std::nullopt;
				if (!rec) return std::nullopt;
				return rr.read_record(*rec, s->record_format_hash(id));
			};
			auto sno_of = [](const sw::json::Value &v) -> int32_t {
				if (auto n = v.find("sno")) return int32_t(n->as_int(-1));
				return int32_t(v.as_int(-1));
			};
			auto ar = read(actor);
			auto sets = ar ? ar->find("arAppearanceSets") : nullptr;
			if (sets && sets->is_array() && !sets->items.empty()) {
				auto set = read(sno_of(sets->items[0]));
				auto apps = set ? set->find("arAppearances") : nullptr;
				if (apps && apps->is_array() && !apps->items.empty()) {
					auto te = s->toc().by_id(sno_of(apps->items[0]));
					std::string n = te ? te->name : std::string();
					auto a1 = n.find('_'), a2 = n.rfind('_');
					if (a1 != std::string::npos && a2 > a1) sw::game::hero_start_set = n.substr(a1 + 1, a2 - a1 - 1);
				}
			}
		} catch (const std::exception &e) {
			error_ = S(e.what());
		}
		Array parts;
		for (auto &p : sw::game::hero_body(*s, a)) {
			Dictionary e;
			e["name"] = S(p.name);
			e["appearance"] = p.appearance;
			parts.push_back(e);
		}
		d["hero_parts"] = parts;
		// 10 M10: the skin carrier and the stand-in materials it replaces
		std::vector<sw::game::HeroPart> hp;
		for (auto &p : sw::game::hero_body(*s, a)) hp.push_back(p);
		auto skin = sw::game::hero_skin(*s, *defs_, hp);
		d["skin_carrier"] = skin.carrier;
		Array stand;
		for (int32_t m : skin.stand_ins) stand.push_back(m);
		d["skin_stand_ins"] = stand;
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return d;
}

Dictionary SwStorage::npc(int actor, int look, PackedInt64Array components) {
	Dictionary d;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return d;
	}
	try {
		auto a = sw::game::load_actor(*s, *defs_, actor);
		d["actor"] = a.id;
		d["name"] = S(a.name);
		d["appearance"] = a.appearance;
		d["looks"] = int64_t(a.npc_looks.size());
		if (components.size() > 0) {   // W3w: those a placed person's marker names
			sw::game::NpcLook own;
			for (int64_t c : components) own.components.push_back(uint32_t(c));
			a.npc_looks.assign(1, own), look = 0;
		}
		Array parts;
		for (auto &p : sw::game::npc_body(*s, *defs_, a, size_t(std::max(0, look))).parts) {
			Dictionary e;
			e["type"] = p.type;
			e["suffix"] = S(sw::game::npc_part_suffix(p.type));
			e["appearance"] = p.appearance;
			e["name"] = S(p.name);
			e["style"] = p.style;
			parts.push_back(e);
		}
		d["parts"] = parts;
		Array loadouts;
		for (auto &l : a.loadouts) {
			Dictionary e;
			e["main_hand"] = l.main_hand;
			e["off_hand"] = l.off_hand;
			loadouts.push_back(e);
		}
		d["loadouts"] = loadouts;
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return d;
}

Dictionary SwStorage::scene_layout(int id) { return layout_of(id, {}); }

// A scene's layout read for about `ms`, on the worker; true once it is whole and kept (or cannot be
// read: scene_layout then says why). Another scene's, not finished, is let go.
bool SwStorage::scene_layout_step(int id, double ms) {
	auto s = sno();
	if (!s || !defs_ || id <= 0) return true;
	std::unique_lock<std::mutex> labels;
	if (first_.is_valid()) labels = std::unique_lock<std::mutex>(first_->labels_lock_);
	{
		SwStorage &of = first_.is_valid() ? **first_ : *this;
		std::lock_guard<std::mutex> lock(of.scene_cache_lock_);
		if (of.scene_cache_.count(id)) return true;
	}
	if (!layout_reads_ || layout_reads_id_ != id) layout_reads_ = std::make_unique<sw::game::LayoutReads>();
	layout_reads_id_ = id;
	try {
		layout_reads_->begin(ms);
		scene_kept(id, std::make_shared<const sw::game::SceneLayout>(sw::game::load_layout(*s, *defs_, id, {}, layout_reads_.get())));
	} catch (const sw::game::LayoutPause &) {
		return false;
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	layout_reads_.reset();
	return true;
}

Dictionary SwStorage::marker_sets_layout(const PackedInt32Array &marker_sets) {
	std::vector<int32_t> ids;
	for (int64_t i = 0; i < marker_sets.size(); ++i) ids.push_back(marker_sets[i]);
	return layout_of(-1, ids);
}

Dictionary SwStorage::layout_of(int id, const std::vector<int32_t> &marker_sets) {
	Dictionary d;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return d;
	}
	try {
		auto sc = marker_sets.empty() && id > 0 ? *scene_of(id) : sw::game::load_layout(*s, *defs_, id, marker_sets);
		{
			// G8: every instance stays; its condition goes with it and the caller hides it
			// (condition_holds), so that a quest phase can show it later
			PackedInt32Array conds;
			int64_t failing = 0;
			for (auto &in : sc.instances) {
				conds.push_back(in.condition);
				if (in.condition > 0 && !condition_holds(in.condition)) ++failing;
			}
			d["instance_conditions"] = conds;
			d["hidden_by_condition"] = failing;
		}
		d["id"] = sc.id;
		d["name"] = S(sc.name);
		d["grid"] = sc.grid > 0 ? sc.grid : 96.0f;   // flGridSize: metres across the scene (W6s)
		d["appearance"] = sc.appearance;
		d["tile"] = Vector2(sc.tile_x, sc.tile_y);
		d["nested"] = int64_t(sc.nested);
		d["actors"] = int64_t(sc.actors_placed);
		d["looks_over"] = int64_t(sc.looks_over);   // W2b
		d["looks_varied"] = int64_t(sc.looks_varied);   // W2d
		d["sized"] = int64_t(sc.sized);   // W2c
		Array bounds;
		bounds.push_back(Vector3(sc.bounds_center[0], sc.bounds_center[1], sc.bounds_center[2]));
		bounds.push_back(Vector3(sc.bounds_extent[0], sc.bounds_extent[1], sc.bounds_extent[2]));
		d["bounds"] = bounds;
		Array layers;
		for (auto &l : sc.layers) {
			Dictionary e;
			e["marker_set"] = l.marker_set;
			e["name"] = S(l.name);
			e["instances"] = int64_t(l.instances);
			e["markers"] = int64_t(l.markers);
			e["ways"] = int64_t(l.ways);
			layers.push_back(e);
		}
		d["layers"] = layers;
		PackedInt32Array apps, looks, actors;
		PackedFloat32Array xf;
		for (auto &i : sc.instances) {
			apps.push_back(i.drawn() ? i.appearance : -1);   // W3o
			actors.push_back(i.actor);
			looks.push_back(i.look_index);
			for (float v : i.position) xf.push_back(v);
			for (float v : i.rotation) xf.push_back(v);
			for (float v : i.scale) xf.push_back(v);
		}
		{
			PackedByteArray nav;   // W6z
			for (auto &i : sc.instances) nav.push_back(uint8_t(i.nav));
			d["instance_nav"] = nav;
			PackedInt32Array open;   // W6t: the doors that stand open from the start
			for (size_t i = 0; i < sc.instances.size(); ++i)
				if (sc.instances[i].open) open.push_back(int32_t(i));
			d["instances_open"] = open;
			Dictionary teams;   // instance -> the side its marker gives it, where it is not the foes' (19)
			for (size_t i = 0; i < sc.instances.size(); ++i)
				if (sc.instances[i].team >= 0 && sc.instances[i].team != 19) teams[int64_t(i)] = sc.instances[i].team;
			d["instance_teams"] = teams;
			Dictionary people;   // W3w: instance -> what its marker says of the person's look
			for (size_t i = 0; i < sc.instances.size(); ++i)
				if (auto &n = sc.instances[i].person) {
					Dictionary e;
					e["random"] = n->random;
					e["name"] = int64_t(n->name);
					PackedInt64Array cs;
					for (auto c : n->components) cs.push_back(int64_t(c));
					e["components"] = cs;
					PackedInt32Array ds;
					for (auto y : n->dyes) ds.push_back(y);
					e["dyes"] = ds;
					e["hair"] = n->hair;
					e["skin"] = n->skin;
					people[int64_t(i)] = e;
				}
			d["instance_people"] = people;
			PackedInt32Array flags;   // W3o
			for (auto &i : sc.instances) flags.push_back(int32_t(i.group_flags));
			d["instance_group_flags"] = flags;
		}
		d["instances"] = apps;
		d["looks"] = looks;
		d["instance_actors"] = actors;  // W3a: the actor an instance was placed for, else -1
		{
			PackedInt32Array fades, hides, methods, sources;  // G7: fade group and IGC hide group per instance (0: none)
			for (auto &i : sc.instances)
				fades.push_back(i.fade_group), hides.push_back(i.hide_group), methods.push_back(i.fade_method),
					sources.push_back(i.source_set), sources.push_back(i.source_index);
			d["instance_fades"] = fades;
			d["instance_fade_methods"] = methods;  // the source marker's tPrefabData.eFadeMethod
			d["instance_sources"] = sources;       // (snoDebugMarkerSet, nDebugMarkerIndex) per instance
			d["instance_hides"] = hides;
		}
		// W3x: what markers lay over the materials, by the value's name; of many that share a list one dictionary
		std::map<const sw::game::LaidValues *, Dictionary> laid_as;
		auto laid_of = [&](const std::shared_ptr<const sw::game::LaidValues> &laid) {
			auto it = laid_as.find(laid.get());
			if (it != laid_as.end()) return it->second;
			Dictionary all;
			auto as = [](const sw::game::LaidValue &x, const std::array<float, 4> &v) -> Variant {
				if (!x.vector) return v[0];
				return Vector4(v[0], v[1], v[2], v[3]);
			};
			for (auto &kv : *laid) {
				auto named = s->toc().by_id(kv.first);
				Dictionary one;
				one["value"] = as(kv.second, kv.second.value);
				if (kv.second.group != 0) one["group"] = kv.second.group;
				if (!kv.second.keys.empty()) {
					PackedFloat32Array times;
					Array values;
					for (auto &k : kv.second.keys) times.push_back(k.first), values.push_back(as(kv.second, k.second));
					one["times"] = times, one["values"] = values, one["by_day"] = kv.second.by_day;
				}
				all[named ? S(named->name) : String::num_int64(kv.first)] = one;
			}
			laid_as[laid.get()] = all;
			return all;
		};
		{
			Dictionary laid;   // instance -> its values
			for (size_t i = 0; i < sc.instances.size(); ++i)
				if (sc.instances[i].laid) laid[int64_t(i)] = laid_of(sc.instances[i].laid);
			d["instance_laid"] = laid;
		}
		d["transforms"] = xf;
		Array markers;
		for (auto &m : sc.markers) {
			Dictionary e;
			e["group"] = m.group;
			e["sno"] = m.sno;
			e["type"] = m.type;
			e["id"] = m.id;
			e["layer"] = m.layer;
			e["position"] = Vector3(m.position[0], m.position[1], m.position[2]);
			e["rotation"] = Quaternion(m.rotation[0], m.rotation[1], m.rotation[2], m.rotation[3]);
			e["scale"] = Vector3(m.scale[0], m.scale[1], m.scale[2]);
			if (m.decal) e["sort"] = m.sort, e["angle"] = m.angle;   // W11: MarkerDecalData's nSortPriOffset and flAngleThreshold
			if (m.laid && m.decal) e["laid"] = laid_of(m.laid);
			if (m.trigger == 1) e["trigger_radius"] = m.reach[0];
			if (m.trigger == 2) e["trigger_half"] = Vector3(m.reach[0], m.reach[1], m.reach[2]);
			markers.push_back(e);
		}
		d["markers"] = markers;
		Array fvols;  // W10: fade volumes (the hero inside hides the fade group)
		for (auto &f : sc.fade_volumes) {
			Dictionary e;
			e["position"] = Vector3(f.position[0], f.position[1], f.position[2]);
			e["rotation"] = Quaternion(f.rotation[0], f.rotation[1], f.rotation[2], f.rotation[3]);
			e["scale"] = Vector3(f.scale[0], f.scale[1], f.scale[2]);
			e["shape"] = f.shape;
			e["behavior"] = f.behavior;
			e["group"] = f.group;
			e["layer"] = f.layer;
			e["id"] = f.id;
			fvols.push_back(e);
		}
		d["fade_volumes"] = fvols;
		Array locators;  // S9 G6: named locators (cutscene origins)
		for (auto &l : sc.locators) {
			Dictionary e;
			e["hash"] = int64_t(l.hash);
			e["layer"] = l.layer;
			e["position"] = Vector3(l.position[0], l.position[1], l.position[2]);
			e["rotation"] = Quaternion(l.rotation[0], l.rotation[1], l.rotation[2], l.rotation[3]);
			e["kind"] = l.kind;
			e["fov"] = l.fov;
			Array nodes;
			for (auto &k : l.nodes)
				nodes.push_back(Transform3D(Basis(Quaternion(k.rotation[0], k.rotation[1], k.rotation[2], k.rotation[3])), Vector3(k.position[0], k.position[1], k.position[2])));
			e["nodes"] = nodes;
			locators.push_back(e);
		}
		d["locators"] = locators;
		if (!sc.spawn_places.empty()) {   // the places of the monsters: kinds, set and marker numbers, x y z and the turn about z
			PackedInt64Array kinds;
			PackedInt32Array from;
			PackedFloat32Array at;
			for (auto &p : sc.spawn_places) {
				kinds.push_back(p.kind);
				from.push_back(p.layer), from.push_back(p.id), from.push_back(p.condition);
				for (float v : p.position) at.push_back(v);
				at.push_back(2.0f * std::atan2(p.rotation[2], p.rotation[3]));
			}
			d["spawn_kinds"] = kinds;
			d["spawn_from"] = from;
			d["spawn_at"] = at;
		}
		Array terrains;
		for (auto &t : sc.terrains) {
			Dictionary e;
			e["position"] = Vector3(t.position[0], t.position[1], t.position[2]);
			e["rotation"] = Quaternion(t.rotation[0], t.rotation[1], t.rotation[2], t.rotation[3]);
			e["size"] = Vector2(t.size_x, t.size_y);
			e["density"] = t.density;
			e["nested"] = t.nested;
			e["condition"] = t.condition;
			if (t.has_triangles) {
				PackedInt32Array tri;
				tri.resize(int64_t(t.triangles.size()));
				for (size_t k = 0; k < t.triangles.size(); ++k) tri[int64_t(k)] = int32_t(t.triangles[k]);
				e["triangles"] = tri;
			}
			e["samples"] = Vector2i(t.samples_x, t.samples_y);
			e["unit"] = sw::game::terrain_unit;
			e["material"] = t.material;
			e["water"] = t.water;
			PackedFloat32Array raw;
			raw.resize(int64_t(t.raw.size()));
			std::memcpy(raw.ptrw(), t.raw.data(), t.raw.size() * sizeof(float));
			e["raw"] = raw;
			PackedInt32Array layers;
			for (int32_t l : t.layers) layers.push_back(l);
			e["layers"] = layers;
			if (!t.mask.empty()) {
				PackedByteArray px;
				px.resize(int64_t(t.mask.size()));
				std::memcpy(px.ptrw(), t.mask.data(), t.mask.size());
				e["mask"] = Image::create_from_data(t.mask_w, t.mask_h, false, Image::FORMAT_RGBA8, px);
			}
			if (!t.clutter.empty()) {
				PackedByteArray strewn;
				strewn.resize(int64_t(t.clutter.size()));
				std::memcpy(strewn.ptrw(), t.clutter.data(), t.clutter.size());
				e["clutter"] = strewn;
			}
			if (!t.mask_ids.empty()) {
				PackedByteArray ids;
				ids.resize(int64_t(t.mask_ids.size()));
				std::memcpy(ids.ptrw(), t.mask_ids.data(), t.mask_ids.size());
				e["mask_ids"] = Image::create_from_data(t.mask_w, t.mask_h, false, Image::FORMAT_RGBA8, ids);
			}
			terrains.push_back(e);
		}
		d["terrains"] = terrains;
		Array lights;
		for (auto &l : sc.lights) {
			Dictionary e;
			e["type"] = l.type;
			e["position"] = Vector3(l.position[0], l.position[1], l.position[2]);
			e["rotation"] = Quaternion(l.rotation[0], l.rotation[1], l.rotation[2], l.rotation[3]);
			e["color"] = Color(l.color[0], l.color[1], l.color[2]);
			e["intensity"] = l.intensity;
			e["radius"] = l.radius;
			e["falloff"] = l.falloff;
			e["hotspot"] = l.hotspot;
			e["exponent"] = l.exponent;
			e["bias"] = l.bias;
			e["affects"] = l.affects;
			if (l.fog != 1) e["fog"] = l.fog;
			if (l.hours) e["hours"] = l.hours;   // W7h
			if (l.of_thing) e["of_thing"] = true;
			if (!l.radii.empty()) {
				PackedVector2Array rs;
				for (auto &k : l.radii) rs.push_back(Vector2(k[0], k[1]));
				e["radii"] = rs;
			}
			if (!l.intensities.empty() || !l.colors.empty() || !l.radii.empty()) {   // W7b: only of a light that changes
				e["by_day"] = l.by_day;
				e["period"] = l.period;
				e["loop"] = Vector2(l.loop[0], l.loop[1]);
				PackedVector2Array is;
				for (auto &k : l.intensities) is.push_back(Vector2(k[0], k[1]));
				e["intensities"] = is;
				PackedFloat32Array ts;
				PackedColorArray cs;
				for (auto &k : l.colors) ts.push_back(k[0]), cs.push_back(Color(k[1], k[2], k[3]));
				e["color_times"] = ts;
				e["colors"] = cs;
			}
			if (l.flicker[0] > 0 || l.flicker[1] > 0) {   // W7f
				e["flicker"] = Vector2(l.flicker[0], l.flicker[1]);
				e["flicker_delay"] = Vector2(l.flicker_delay[0], l.flicker_delay[1]);
			}
			if (l.dance > 0) {
				e["dance"] = l.dance;
				e["dance_delay"] = Vector2(l.dance_delay[0], l.dance_delay[1]);
			}
			if (l.width > 0) e["width"] = l.width;
			if (l.group != 0) e["group"] = l.group;   // W7i
			e["sno"] = l.sno;
			e["condition"] = l.condition;
			lights.push_back(e);
		}
		d["lights"] = lights;
		Array particles;
		for (auto &p : sc.particles) {
			Dictionary e;
			e["particle"] = p.particle;
			if (p.laid) e["laid"] = laid_of(p.laid);
			e["effect_group"] = p.effect_group;
			e["position"] = Vector3(p.position[0], p.position[1], p.position[2]);
			e["rotation"] = Quaternion(p.rotation[0], p.rotation[1], p.rotation[2], p.rotation[3]);
			e["scale"] = p.scale;
			e["condition"] = p.condition;
			particles.push_back(e);
		}
		d["particles"] = particles;
		Array crowds;
		for (auto &p : sc.crowds) {
			Dictionary e;
			e["crowd"] = p.crowd;
			e["effect_group"] = p.effect_group;
			e["position"] = Vector3(p.position[0], p.position[1], p.position[2]);
			e["rotation"] = Quaternion(p.rotation[0], p.rotation[1], p.rotation[2], p.rotation[3]);
			e["scale"] = p.scale;
			e["condition"] = p.condition;
			crowds.push_back(e);
		}
		d["crowds"] = crowds;
		Array fogs;   // W12
		for (auto &f : sc.fogs) {
			Dictionary e;
			e["position"] = Vector3(f.position[0], f.position[1], f.position[2]);
			e["rotation"] = Quaternion(f.rotation[0], f.rotation[1], f.rotation[2], f.rotation[3]);
			e["half"] = Vector3(f.scale[0], f.scale[1], f.scale[2]);
			e["sno"] = f.sno, e["condition"] = f.condition, e["shape"] = f.shape, e["hours"] = f.hours, e["flags"] = f.flags, e["mask"] = f.mask;
			e["density"] = f.density, e["height"] = f.height, e["emissive"] = f.emissive;
			e["noise"] = f.noise, e["noise_uv"] = f.noise_uv, e["noise_offset"] = f.noise_offset;
			e["scattering"] = f.scattering, e["absorption"] = f.absorption;
			e["flow_speed"] = f.flow_speed, e["flow_power"] = f.flow_power, e["inner"] = f.inner, e["direct"] = f.direct, e["wind"] = f.wind;
			e["unk_4d7c109"] = f.unk_4d7c109, e["unk_29ac45"] = f.unk_29ac45;
			PackedFloat32Array ts;
			PackedColorArray cs;
			for (auto &k : f.colors) ts.push_back(k[0]), cs.push_back(Color(k[1], k[2], k[3]));
			e["color_times"] = ts, e["colors"] = cs;
			fogs.push_back(e);
		}
		d["fogs"] = fogs;
		d["effect_groups"] = int64_t(sc.effect_groups);
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return d;
}

void SwStorage::set_hero_style(int face, int hair, bool armour, int beard, int jewelry) {
	sw::game::hero_style = {face, hair, armour, beard, jewelry};
}

void SwStorage::set_hero_looks(int eye, int makeup, int marking, int marking_color) {
	sw::game::HeroLooks l;
	auto s = sno();
	if (s && defs_) {
		sw::game::RecordReader rr(*defs_);
		auto read = [&](int id) -> std::optional<sw::json::Value> {
			if (id <= 0) return std::nullopt;
			try {
				auto rec = s->record(id);
				if (rec) return rr.read_record(*rec, s->record_format_hash(id));
			} catch (const std::exception &e) {
				error_ = S(e.what());
			}
			return std::nullopt;
		};
		auto sno_of = [](const sw::json::Value &v, const char *k) -> int32_t {
			auto f = v.find(k);
			if (!f) return -1;
			if (auto n = f->find("sno")) return int32_t(n->as_int(-1));  // {"sno", "name"} when named
			return int32_t(f->as_int(-1));
		};
		auto rgb = [](const sw::json::Value *a, std::array<float, 3> &out) {
			if (!a || !a->is_array() || a->items.size() < 3) return false;
			for (int k = 0; k < 3; ++k) out[k] = float(a->items[k].num) / 255.f;
			return true;
		};
		if (auto v = read(eye)) l.eye = rgb(v->find("rgbaIrisInner"), l.iris_inner) && rgb(v->find("rgbaIrisOuter"), l.iris_outer);
		if (auto v = read(makeup)) {
			l.makeup = sno_of(*v, "snoMakeup");
			if (auto f = v->find("flIntensity")) l.makeup_intensity = float(f->num);
		}
		int32_t color = marking_color;
		if (auto v = read(marking)) {
			l.mark_face = sno_of(*v, "snoMaskFace"), l.mark_body = sno_of(*v, "snoMaskBody");
			if (color <= 0) color = sno_of(*v, "snoDefaultColor");
		}
		bool paint = false;
		if (auto v = read(color))
			if (auto a = v->find("arPaintColorSamples"); a && a->is_array() && a->items.size() >= 3) {
				paint = true;
				for (int i = 0; i < 3; ++i)
					for (int k = 0; k < 3; ++k) l.mark_paint[i][k] = float(a->items[i].items[k].num);
			}
		if (!paint) l.mark_face = l.mark_body = -1;
	}
	sw::game::hero_looks = l;
}

void SwStorage::set_texture_max_size(int size) { sw::game::texture_max_size = uint32_t(std::max(0, size)); }

Array SwStorage::dyes() {
	Array out;
	auto s = sno();
	if (!s || !defs_) return out;
	for (auto &d : sw::game::all_dyes(*s, *defs_)) {
		Dictionary e;
		e["id"] = d.id;
		e["name"] = S(d.name);
		e["hidden"] = d.hidden;
		Array sw;
		for (auto &c : d.swatch) sw.push_back(Color(c[0] / 255.0f, c[1] / 255.0f, c[2] / 255.0f));
		e["swatch"] = sw;
		out.push_back(e);
	}
	return out;
}

Array SwStorage::wardrobe(int actor) {
	Array out;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return out;
	}
	try {
		auto a = sw::game::load_actor(*s, *defs_, actor);
		for (auto &slot : sw::game::wardrobe(*s, *defs_, a)) {
			Array list;
			for (auto &w : slot) {
				Dictionary e;
				e["item"] = w.item;
				e["style"] = w.style;
				e["appearance"] = w.appearance;
				e["name"] = S(w.item_name);
				e["part"] = S(w.part_name);
				PackedInt32Array d;
				for (int32_t x : w.dyes) d.push_back(x);
				e["dyes"] = d;
				list.push_back(e);
			}
			out.push_back(list);
		}
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return out;
}

Array SwStorage::wardrobe_gear(int actor) {
	Array out;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return out;
	}
	try {
		int cls = sw::game::player_looks(*s, *defs_, actor).player_class;
		for (auto &slot : sw::game::wardrobe_gear(*s, *defs_, cls)) {
			Array list;
			for (auto &g : slot) {
				Dictionary e;
				e["item"] = g.item;
				e["name"] = S(g.item_name);
				e["actor"] = S(g.actor_name);
				e["type"] = S(g.type_name);
				list.push_back(e);
			}
			out.push_back(list);
		}
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return out;
}

Dictionary SwStorage::rider_anims(int actor, int mount_type) {
	Dictionary d;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return d;
	}
	try {
		auto a = sw::game::load_actor(*s, *defs_, actor);
		auto r = sw::game::rider_anims(*s, *defs_, a, mount_type);
		d["anim_set"] = r.anim_set;
		d["set_name"] = S(r.set_name);
		Dictionary anims;
		for (auto &[k, v] : r.anims) anims[S(k)] = v;
		d["anims"] = anims;
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return d;
}

Array SwStorage::mount_gear() {
	Array out;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return out;
	}
	try {
		for (auto &list : sw::game::mount_gear(*s, *defs_)) {
			Array a;
			for (auto &m : list) {
				Dictionary e;
				e["item"] = m.item;
				e["name"] = S(m.item_name);
				e["type"] = S(m.type_name);
				e["target"] = m.target;
				e["target_name"] = S(m.target_name);
				e["body"] = S(m.body);
				a.push_back(e);
			}
			out.push_back(a);
		}
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return out;
}

Dictionary SwStorage::wardrobe_pose(int actor, int main, int off) {
	Dictionary d;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return d;
	}
	try {
		auto p = sw::game::wardrobe_pose(*s, *defs_, sw::game::load_actor(*s, *defs_, actor), main, off);
		d["weapon_class"] = p.weapon_class;
		d["anim_set"] = p.anim_set;
		d["set_name"] = S(p.set_name);
		d["anim"] = p.anim;
		d["anim_name"] = S(p.anim_name);
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return d;
}

void SwStorage::set_hero_armour(PackedInt32Array styles) {
	for (int k = 0; k < 5; ++k) sw::game::hero_style.armour_style[size_t(k)] = k < styles.size() ? styles[k] : 0;
}

void SwStorage::set_dye(int id) {
	auto s = sno();
	sw::game::chosen_dye = sw::game::Dye{};
	if (!s || !defs_ || id <= 0) return;
	if (auto d = sw::game::read_dye(*s, *defs_, id)) sw::game::chosen_dye = *d;
}

void SwStorage::set_hair_color(int id) {
	// 10 M10: a HairColorDefinition (group 134): rgbaColors items 0, 2, 1 as root, mid, tip (M11)
	auto s = sno();
	if (!s || !defs_) return;
	try {
		auto rec = s->record(id);
		if (!rec) return;
		sw::game::RecordReader rr(*defs_);
		auto v = rr.read_record(*rec, s->record_format_hash(id));
		auto c = v.find("rgbaColors");
		if (!c || !c->is_array() || c->items.size() < 3) return;
		for (int i = 0; i < 3; ++i)
			for (int k = 0; k < 3; ++k) sw::game::hero_hair_color[i][k] = uint8_t(c->items[sw::game::HAIR_STOPS[i]].items[k].as_int());
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
}

static Color color8(const uint8_t *c, uint8_t a = 255) { return Color(c[0] / 255.0f, c[1] / 255.0f, c[2] / 255.0f, a / 255.0f); }

Array SwStorage::hair_colors(int actor) {
	Array out;
	auto s = sno();
	if (!s || !defs_) return out;
	try {
		int cls = -1;
		if (actor > 0) cls = sw::game::player_looks(*s, *defs_, actor).player_class;
		for (auto &h : sw::game::hair_colors(*s, *defs_)) {
			if (cls >= 0 && cls < 8 && !h.usable[cls]) continue;
			Dictionary d;
			d["id"] = h.id;
			d["name"] = S(h.name);
			d["root"] = color8(h.colors[0].data());
			d["color"] = color8(h.colors[1].data());
			d["tip"] = color8(h.colors[2].data());
			out.push_back(d);
		}
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return out;
}

Array SwStorage::skin_colors(int actor) {
	Array out;
	auto s = sno();
	if (!s || !defs_) return out;
	try {
		auto looks = sw::game::player_looks(*s, *defs_, actor);
		for (size_t i = 0; i < looks.skin.size(); ++i) {
			auto &c = looks.skin[i];
			Dictionary d;
			d["index"] = int64_t(i);
			d["label"] = S(c.label);
			d["color"] = color8(c.ui.data(), c.ui[3]);
			d["base"] = c.tint.base;
			d["hue"] = c.tint.hue;
			d["saturation"] = c.tint.saturation;
			d["value"] = c.tint.value;
			d["darken"] = c.tint.darken;
			out.push_back(d);
		}
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return out;
}

void SwStorage::set_person_skin(PackedFloat32Array tint) {
	auto &t = sw::game::person_skin_tint;
	t = {};
	if (tint.size() < 4) return;
	t.on = true;
	t.hue = tint[0], t.saturation = tint[1], t.value = tint[2], t.darken = tint[3];
}

// A weather's table of colours (TextureDefinition.dwDepth 64, eTexFormat 25: four halves a texel, its slices one after another), made anew for the
// engine, which lays one on the finished picture: a cube of `side` a side in RGBA8, red along x, green along y, blue along z.
// What the record's table takes, by the one that changes nothing (postfx_identity_lut: 0, 0.00024 ... 1.11 at 32, 1024 at 63): the light of the scene before
// the tone curve, i = log2(light * 1024 + 1) * 63 / 20. So each colour of the picture is led back through sRGB and the engine's filmic curve
// (tonemap.glsl, white 1), through the table, and forth again.
PackedByteArray SwStorage::colour_cube(int id, int side) {
	PackedByteArray out;
	auto s = sno();
	if (!s || !defs_ || side < 2 || side > 64) return out;
	try {
		auto rec = s->record(id);
		if (!rec) return out;
		sw::game::RecordReader rr(*defs_);
		auto r = rr.read_record(*rec, s->record_format_hash(id));
		auto num = [&](const char *k) { auto v = r.find(k); return v ? int64_t(v->as_int(0)) : int64_t(0); };
		const int n = int(num("dwWidth"));
		if (n < 2 || n > 64 || num("dwHeight") != n || num("dwDepth") != n || num("eTexFormat") != 25) return out;
		PackedByteArray raw = payload(id);
		if (raw.size() < int64_t(n) * n * n * 8) return out;
		const uint8_t *px = raw.ptr();
		auto half = [&](int x, int y, int z, int c) {
			const int64_t o = ((int64_t(z) * n + y) * n + x) * 8 + c * 2;
			const int h = px[o] | px[o + 1] << 8, e = h >> 10 & 31, m = h & 1023;
			const double v = e == 0 ? std::ldexp(double(m), -24) : std::ldexp(double(1024 + m), (e == 31 ? 30 : e) - 25);
			return h & 0x8000 ? -v : v;
		};
		const double A = 0.88, B = 0.6, CB = 0.06, DE = 0.002, DF = 0.06, EF = 0.01 / 0.3;
		auto curve = [&](double c) { return (c * (A * c + CB) + DE) / (c * (A * c + B) + DF) - EF; };
		const double white = curve(1.0);
		auto forth = [&](double c) {
			const double y = std::clamp(curve(std::max(c, 0.0)) / white, 0.0, 1.0);
			return y <= 0.0031308 ? y * 12.92 : 1.055 * std::pow(y, 1.0 / 2.4) - 0.055;
		};
		std::vector<double> at(size_t(side), 0.0);      // where in the table each step of the picture lies
		for (int i = 0; i < side; ++i) {
			const double d = double(i) / (side - 1);
			const double lin = d <= 0.04045 ? d / 12.92 : std::pow((d + 0.055) / 1.055, 2.4);
			double lo = 0.0, hi = 1.0;      // (the curve rises throughout)
			for (int k = 0; k < 40; ++k) {
				const double mid = (lo + hi) / 2;
				(curve(mid) / white < lin ? lo : hi) = mid;
			}
			at[size_t(i)] = std::min(std::log2((lo + hi) / 2 * 1024.0 + 1.0) * (n - 1) / 20.0, n - 1.0001);
		}
		out.resize(int64_t(side) * side * side * 4);
		uint8_t *w = out.ptrw();
		for (int z = 0; z < side; ++z)
			for (int y = 0; y < side; ++y)
				for (int x = 0; x < side; ++x) {
					const double p[3] = {at[size_t(x)], at[size_t(y)], at[size_t(z)]};
					const int b[3] = {int(p[0]), int(p[1]), int(p[2])};
					for (int c = 0; c < 3; ++c) {
						double v = 0.0;
						for (int k = 0; k < 8; ++k) {
							double part = 1.0;
							for (int q = 0; q < 3; ++q) part *= k >> q & 1 ? p[q] - b[q] : 1.0 - (p[q] - b[q]);
							if (part > 0.0) v += part * half(b[0] + (k & 1), b[1] + (k >> 1 & 1), b[2] + (k >> 2 & 1), c);
						}
						*w++ = uint8_t(std::lround(forth(v) * 255.0));
					}
					*w++ = 255;
				}
	} catch (const std::exception &e) {
		error_ = S(e.what());
		out.clear();
	}
	return out;
}

// Root, mid and tip, three bytes each; anything shorter: each material's own.
void SwStorage::set_person_hair(PackedByteArray colors) {
	auto &h = sw::game::person_hair;
	h.on = colors.size() >= 9;
	for (int i = 0; h.on && i < 9; ++i) h.color[size_t(i / 3)][size_t(i % 3)] = colors[i];
}

void SwStorage::set_skin_color(int actor, int index) {
	// 10 M11 (HYPOTHESIS): see SkinTint in core/src/game/model_export.h
	sw::game::hero_skin_tint = {};
	auto s = sno();
	if (!s || !defs_ || index < 0) return;
	try {
		auto looks = sw::game::player_looks(*s, *defs_, actor);
		if (size_t(index) < looks.skin.size()) sw::game::hero_skin_tint = looks.skin[size_t(index)].tint;
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
}

Dictionary SwStorage::world_layout(int id) {
	Dictionary d;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return d;
	}
	try {
		auto w = sw::game::load_world(*s, *defs_, id);
		d["id"] = w.id;
		d["name"] = S(w.name);
		Array chunks;
		for (auto &c : w.chunks) {
			Dictionary e;
			e["scene"] = c.scene;
			e["position"] = Vector3(c.position[0], c.position[1], c.position[2]);
			e["rotation"] = Quaternion(c.rotation[0], c.rotation[1], c.rotation[2], c.rotation[3]);
			e["level_area"] = c.level_area;
			chunks.push_back(e);
		}
		d["chunks"] = chunks;
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return d;
}

namespace {
struct DungeonCache {
	std::multimap<int32_t, sw::tables::SnoRef> edges;
	std::unique_ptr<sw::dungeon::SceneTileCache> tiles;
	// scene -> the floor's height (m) at its exit on each side (x-, x+, y-, y+), NAN where none
	std::map<int32_t, std::array<float, 4>> exit_z;
	uint64_t exits_as = 0;   // (the labels they were measured under: nav_store_.scenes_as)
	std::map<int32_t, std::array<std::set<std::pair<int, int>>, 4>> exit_floors;   // every floor at each exit's edge: how far along it, how high, in half metres
	// The same by the parts of a tile one walks between: what each has at the exits' edges, and whether it is no scrap. At a side the
	// map shows nothing of (loose) no part is known.
	struct Parts {
		std::vector<std::array<std::set<std::pair<int, int>>, 4>> on;
		std::vector<char> large;
		std::array<char, 4> loose{1, 1, 1, 1};
	};
	std::map<int32_t, Parts> exit_parts;
	std::map<std::array<int, 4>, std::vector<std::pair<int, int>>> exit_links;   // tile, side, the tile behind it, how much higher -> the parts that go on
};
}  // namespace

// `must`: the quest's rooms in order, each {scene, side in (16 added: one comes there by a portal alone), side out, variant}.
// The scenes of the tile pools of world `id`.
PackedInt32Array SwStorage::dungeon_tiles(int id) {
	PackedInt32Array out;
	auto s = sno();
	if (!s || !defs_ || !storage_) return out;
	try {
		if (!dungeon_) {
			auto c = std::make_shared<DungeonCache>();
			c->edges = sw::dungeon::dungeon_edges(*storage_);
			c->tiles = std::make_unique<sw::dungeon::SceneTileCache>(*s, *defs_);
			dungeon_ = c;
		}
		auto &c = *static_cast<DungeonCache *>(dungeon_.get());
		for (auto &t : sw::dungeon::dungeon_pools(id, c.edges, *c.tiles).tiles) out.push_back(t.id);
	} catch (const std::exception &e) {
		error_ = e.what();
	}
	return out;
}

PackedInt32Array SwStorage::dungeon_plan_sets(int id) {
	PackedInt32Array out;
	auto s = sno();
	if (!s || !defs_ || !storage_) return out;
	try {
		if (!dungeon_) {
			auto c = std::make_shared<DungeonCache>();
			c->edges = sw::dungeon::dungeon_edges(*storage_);
			c->tiles = std::make_unique<sw::dungeon::SceneTileCache>(*s, *defs_);
			dungeon_ = c;
		}
		auto &c = *static_cast<DungeonCache *>(dungeon_.get());
		for (auto &t : sw::dungeon::dungeon_pools(id, c.edges, *c.tiles).plan_sets) out.push_back(t.first), out.push_back(t.second);
	} catch (const std::exception &e) {
		error_ = e.what();
	}
	return out;
}

// The marker sets the pools of tiles of world `id` name (its parts laid by hand, "..._BPMS"); of every world with 0.
PackedInt32Array SwStorage::dungeon_pool_sets(int id) {
	PackedInt32Array out;
	auto s = sno();
	if (!s || !defs_ || !storage_) return out;
	try {
		if (!dungeon_) {
			auto c = std::make_shared<DungeonCache>();
			c->edges = sw::dungeon::dungeon_edges(*storage_);
			c->tiles = std::make_unique<sw::dungeon::SceneTileCache>(*s, *defs_);
			dungeon_ = c;
		}
		auto &c = *static_cast<DungeonCache *>(dungeon_.get());
		std::set<int32_t> all;
		auto take = [&](int32_t from, const sw::tables::SnoRef &to) {
			if (to.group == 24 && !s->toc().by_id(from)) all.insert(to.id);   // (a pool is in no table of names, a scene or a world is)
		};
		if (id <= 0)
			for (auto &kv : c.edges) take(kv.first, kv.second);
		else
			for (int32_t p : sw::dungeon::dungeon_pools(id, c.edges, *c.tiles).pools) {
				auto of = c.edges.equal_range(p);
				for (auto it = of.first; it != of.second; ++it) take(p, it->second);
			}
		for (int32_t x : all) out.push_back(x);
	} catch (const std::exception &e) {
		error_ = e.what();
	}
	return out;
}

// The marker sets the table of spawns of level area `area` names (sw::dungeon::area_sets), read once.
PackedInt32Array SwStorage::area_sets(int area) {
	PackedInt32Array out;
	if (!storage_) return out;
	try {
		if (!area_sets_)
			area_sets_ = std::make_shared<std::map<int32_t, std::vector<int32_t>>>(
					sw::dungeon::area_sets(sw::tables::DependencyTable::parse(storage_->read("base/DependencyTable.dat"))));
		auto it = area_sets_->find(area);
		if (it != area_sets_->end())
			for (int32_t x : it->second) out.push_back(x);
	} catch (const std::exception &e) {
		error_ = e.what();
	}
	return out;
}

// Layers of the pools' scenes that do not bear their scene's name: TT_Step_City_to_Protodun_Jail_NSEW_01 lists
// "TT_StepCity_ProtoDunJail_NSEW_01 (Merged)". {the name before " (", or a marker set's id: the scene}; a name that is
// a scene's is left out. A set of a name of its own that more scenes list has them all, in a PackedInt32Array.
Dictionary SwStorage::renamed_layers() {
	Dictionary d;
	auto s = sno();
	if (!s || !defs_ || !storage_) return d;
	try {
		if (!dungeon_) {
			auto c = std::make_shared<DungeonCache>();
			c->edges = sw::dungeon::dungeon_edges(*storage_);
			c->tiles = std::make_unique<sw::dungeon::SceneTileCache>(*s, *defs_);
			dungeon_ = c;
		}
		auto &c = *static_cast<DungeonCache *>(dungeon_.get());
		std::map<int32_t, std::set<int32_t>> by_set;
		std::map<std::string, std::map<int32_t, std::set<int32_t>>> by_name;
		for (auto &kv : c.edges) {
			if (kv.second.group != 24) continue;
			auto scene = s->toc().by_id(kv.first), layer = s->toc().by_id(kv.second.id);
			if (!scene || scene->group != 33 || !layer) continue;
			by_set[kv.second.id].insert(kv.first);
			size_t cut = layer->name.rfind(" (");
			if (cut != std::string::npos && cut > 0) by_name[layer->name.substr(0, cut)][kv.first].insert(kv.second.id);
		}
		for (auto &kv : by_name) {
			if (s->toc().by_name(33, kv.first)) continue;
			int32_t best = 0;
			size_t most = 0;
			for (auto &o : kv.second)
				if (o.second.size() > most) best = o.first, most = o.second.size();
			d[S(kv.first)] = best;
		}
		for (auto &kv : by_set) {
			if (kv.second.size() != 1) {
				auto layer = s->toc().by_id(kv.first);
				if (layer->name.find(" (") != std::string::npos) continue;
				PackedInt32Array all;   // (a name of its own, as the "..._BPMS" have: the world's tiles tell which)
				for (int32_t x : kv.second) all.push_back(x);
				d[kv.first] = all;
				continue;
			}
			auto scene = s->toc().by_id(*kv.second.begin()), layer = s->toc().by_id(kv.first);
			size_t cut = layer->name.rfind(" (");
			std::string base = cut == std::string::npos ? layer->name : layer->name.substr(0, cut);
			if (base != scene->name && !s->toc().by_name(33, base)) d[kv.first] = scene->id;
		}
	} catch (const std::exception &e) {
		error_ = e.what();
	}
	return d;
}

Dictionary SwStorage::dungeon_layout(int id, int seed, int length, bool perimeter, int mask_open, float rise_min, const PackedInt32Array &must, const PackedInt32Array &beside, bool sets_apart, const PackedFloat32Array &people, int looks) {
	Dictionary d;
	auto s = sno();
	if (!s || !defs_ || !storage_) {
		error_ = "open a game folder and load definitions first";
		return d;
	}
	try {
		if (!dungeon_) {
			auto c = std::make_shared<DungeonCache>();
			c->edges = sw::dungeon::dungeon_edges(*storage_);
			c->tiles = std::make_unique<sw::dungeon::SceneTileCache>(*s, *defs_);
			dungeon_ = c;
		}
		auto &c = *static_cast<DungeonCache *>(dungeon_.get());
		if (c.exits_as != nav_store_.scenes_as) c.exit_z.clear(), c.exit_floors.clear(), c.exit_parts.clear(), c.exit_links.clear(), c.exits_as = nav_store_.scenes_as;
		auto pools = sw::dungeon::dungeon_pools(id, c.edges, *c.tiles);
		if (pools.tiles.empty()) {
			error_ = "no dungeon tile pools for this world";
			return d;
		}
		sw::dungeon::Params p;
		std::vector<int32_t> need;
		for (int64_t i = 0; i + 3 < must.size(); i += 4) {
			p.rooms.push_back({must[i], must[i + 1] & 15, must[i + 2], must[i + 3], (must[i + 1] & 16) != 0, {}, (must[i + 1] & 32) != 0});
			need.push_back(must[i]);
		}
		for (int64_t i = 0; i + 2 < beside.size(); i += 3)   // [variant, cell x, cell y]
			for (auto &r : p.rooms)
				if (r.variant == beside[i]) r.beside.push_back({beside[i + 1], beside[i + 2]});
		sw::dungeon::need_tiles(pools.tiles, need);
		if (length > 0) p.main_length = length;
		p.share_out = sets_apart;
		// a tile's navigation grid alone, closed where the game's map shows no way; `map`: the map as it is, what of the tile it shows
		auto grid_of = [&](const sw::dungeon::Tile &t, std::unique_ptr<sw::game::NavGrid> &g, PackedByteArray &map, int &map_w, int &map_h, bool &map_shows) {
			Array one;
			Dictionary ch;
			ch["scene"] = t.id;
			ch["position"] = Vector3();
			ch["rotation"] = Quaternion();
			// the tile's minimap mask closes what the game's map shows as no way (wall tops), as in
			// play (scenes.gd _walk_masks)
			if (auto me = s->toc().by_name(44, "mmap_" + t.name)) {
				Dictionary img = texture_image(me->id, 0, false);
				if (!img.is_empty()) {
					PackedByteArray rgba = img["rgba"], m;
					int mw = int(img["width"]), mh = int(img["height"]);
					m.resize(int64_t(mw) * mh);
					for (int64_t k = 0; k < m.size(); ++k) m[k] = rgba[k * 4];
					map = m, map_w = mw, map_h = mh;
					for (int64_t k = 0; k < m.size() && !map_shows; ++k) map_shows = m[k] >= mask_open;
					m = tile_mask(m, mw, mh, Vector2(32.0f * float(t.w), 32.0f * float(t.h)), t.mask, mask_open);
					ch["mask"] = m, ch["mask_w"] = mw, ch["mask_h"] = mh;
					ch["mask_size"] = 32.0 * double(t.w), ch["mask_size_y"] = 32.0 * double(t.h);
					ch["mask_open"] = mask_open;
				}
			}
			one.push_back(ch);
			nav_grid_of(one, g);
		};
		// How many of these (half metres from a cell's corner) have a place to stand on a tile laid `h` half metres high.
		auto standing = [](const sw::game::NavGrid &g, const std::vector<std::array<int, 3>> &who, int h) {
			const int N = int(32.0f / sw::game::NavGrid::STEP);
			int on = 0;
			for (auto &q : who) {
				bool stands = false;
				for (int a = -1; a <= 1 && !stands; ++a)
					for (int b = -1; b <= 1 && !stands; ++b)
						stands = a * b == 0 && q[0] + a >= 0 && q[1] + b >= 0 && q[0] + a < N && q[1] + b < N && g.standable(q[0] + a, q[1] + b, q[2] - h);
				on += stands;
			}
			return on;
		};
		// The people beside the plan's room, by the cell of 32 m they stand in: those with eight or more (ours).
		auto people_in = [&](const sw::dungeon::Tile &room) {
			std::map<std::pair<int, int>, std::vector<std::array<int, 3>>> in;
			const float st = sw::game::NavGrid::STEP;
			for (int64_t k = 0; k + 3 < people.size(); k += 4) {
				if (int32_t(people[k]) != room.id) continue;
				const float x = people[k + 1], y = people[k + 2];
				const int i = int(std::floor(x / 32.0f)), j = int(std::floor(y / 32.0f));
				if (i >= 0 && j >= 0 && i < room.w && j < room.h) continue;
				in[{i, j}].push_back({int((x - float(i) * 32.0f) / st), int((y - float(j) * 32.0f) / st), int(std::lround(people[k + 3] / st))});
			}
			for (auto it = in.begin(); it != in.end();) it = it->second.size() < 8 ? in.erase(it) : std::next(it);
			return in;
		};
		// `people`: [the room's scene, x, y, z, ...], who stands beside a plan's room, from the room's corner. Each tile of the
		// room's set is tried in each cell with eight of them or more (ours), at every height within 10 m.
		if (people.size() >= 4)
			p.told = [&]() {
				sw::dungeon::Told told;
				const int32_t scene = int32_t(people[0]);
				const auto &ts = pools.tiles;
				while (told.room < ts.size() && !(ts[told.room].id == scene && ts[told.room].plan)) ++told.room;
				if (told.room >= ts.size()) return told;
				const auto &room = ts[told.room];
				const auto in = people_in(room);
				const float st = sw::game::NavGrid::STEP;
				if (in.empty()) return told;
				std::vector<sw::dungeon::Stands> all;
				const int H = int(10.0f / st);
				std::map<int32_t, size_t> had;
				for (size_t k = 0; k < ts.size(); ++k) {
					const auto &t = ts[k];
					if (t.w > 1 || t.h > 1 || t.joins || t.role == sw::dungeon::Role::Perimeter || (room.set && t.set != room.set)) continue;
					if (had.count(t.id)) {   // (one tile in two pools: as the plan's own, if it is)
						if (t.plan)
							for (auto &s : all)
								if (ts[s.tile].id == t.id) s.tile = k;
						continue;
					}
					had[t.id] = k;
					std::unique_ptr<sw::game::NavGrid> g;
					PackedByteArray map;
					int mw = 0, mh = 0;
					bool shows = false;
					grid_of(t, g, map, mw, mh, shows);
					if (!g) continue;
					for (auto &c : in)
						for (int h = -H; h <= H; ++h) {
							const int on = standing(*g, c.second, h);
							if (on) all.push_back({c.first.first, c.first.second, k, float(h) * st, float(on) / float(c.second.size())});
						}
				}
				told.tiles = sw::dungeon::Generator::told_by(all, ts);
				return told;
			};
		// The tiles' heights. A dungeon's tiles stand at one height in their records, and a
		// transition tile ("TR8") is left 8 m higher than it is entered: the first tile stands at 0,
		// each next one so that the floors of the joined exits meet; a tile no exit leads to stays
		// at 0. An exit's floor: the tile's navigation grid alone (cells, ground, collision, props),
		// its standing places joined into regions (4-way, a step of one voxel up or down); of the
		// regions that touch the tile's exits, the one nearest to the tile's zero (then touching the most exits, then the largest)
		// gives each exit the median height of its places along that edge.
		// Beside that: every floor at each exit's edge. A street of Temis has a quay at 1 m and a canal at -3.5 m
		// along the same edge, in every tile of the set: one number a side lifted a tile whose quay met the next one's canal.
		auto floors_in = [&](const sw::dungeon::Tile &t, const sw::game::NavGrid &g, int sd, int deep) {
			const int per = int(32.0f / sw::game::NavGrid::STEP), seg = t.exit_seg[size_t(sd)];
			std::set<std::pair<int, int>> out;
			for (int a = 0; a < deep; ++a)
				for (int b = seg * per; b < (seg + 1) * per; ++b) {
					const int x = sd == sw::dungeon::XM ? a : sd == sw::dungeon::XP ? t.w * per - 1 - a : b;
					const int y = sd == sw::dungeon::YM ? a : sd == sw::dungeon::YP ? t.h * per - 1 - a : b;
					for (int z = -80; z < 160; ++z)
						if (g.standable(x, y, z)) out.insert({b - seg * per, z});
				}
			return out;
		};
		auto exit_z_of = [&](const sw::dungeon::Tile &t) -> std::array<float, 4> {
			auto it = c.exit_z.find(t.id);
			if (it != c.exit_z.end()) return it->second;
			std::array<float, 4> out{NAN, NAN, NAN, NAN};
			PackedByteArray map;
			int map_w = 0, map_h = 0;
			bool map_shows = false;
			std::unique_ptr<sw::game::NavGrid> g;
			grid_of(t, g, map, map_w, map_h, map_shows);
			if (g) {
				using namespace sw::dungeon;
				const float st = sw::game::NavGrid::STEP;
				const int per = int(32.0f / st), nx = t.w * per, ny = t.h * per, Z0 = -80, Z1 = 160, nz = Z1 - Z0;
				std::vector<int32_t> reg(size_t(nx) * ny * nz, -2);  // -2 no standing place, -1 not visited
				auto at = [&](int x, int y, int z) -> int32_t & { return reg[(size_t(y) * nx + x) * nz + size_t(z - Z0)]; };
				for (int y = 0; y < ny; ++y)
					for (int x = 0; x < nx; ++x)
						for (int z = Z0; z < Z1; ++z)
							if (g->standable(x, y, z)) at(x, y, z) = -1;
				// an exit's strip along its edge: 1 m deep, or deeper (2, 4, 8 m) where the map's mask
				// or a door's sill leaves no standing place in the first metre
				std::array<int, 4> deep{2, 2, 2, 2};
				auto side_in = [&](int x, int y, int sd, int dp) {
					int seg = t.exit_seg[size_t(sd)];
					if (sd == XM) return x < dp && y / per == seg;
					if (sd == XP) return x >= nx - dp && y / per == seg;
					if (sd == YM) return y < dp && x / per == seg;
					return y >= ny - dp && x / per == seg;
				};
				for (int sd = 0; sd < 4; ++sd) {
					if (!(t.mask & bit_of_side(sd))) continue;
					for (int dp = 2; dp <= 16; dp *= 2) {
						bool any = false;
						for (int y = 0; y < ny && !any; ++y)
							for (int x = 0; x < nx && !any; ++x) {
								if (!side_in(x, y, sd, dp)) continue;
								for (int z = Z0; z < Z1 && !any; ++z) any = at(x, y, z) == -1;
							}
						deep[size_t(sd)] = dp;
						if (any) break;
					}
				}
				auto side_of = [&](int x, int y, int sd) { return side_in(x, y, sd, deep[size_t(sd)]); };
				// a region counts by its places where the map shows the tile: past the 97 m it shows of the Monastery's
				// 128 m hallway there is nothing but a backdrop, 23 m down
				auto shown = [&](int x, int y) {
					if (!map_shows) return true;
					const int row = std::min(map_h - 1, int((float(x) + 0.5f) / float(nx) * float(map_h))), col = std::min(map_w - 1, int((float(y) + 0.5f) / float(ny) * float(map_w)));
					return map[int64_t(row) * map_w + col] >= mask_open;
				};
				struct Region {
					size_t n = 0;
					std::array<std::vector<int>, 4> z;
					std::array<std::set<std::pair<int, int>>, 4> on;   // (how far along the exit, how high)
				};
				std::vector<Region> regions;
				std::vector<std::array<int, 3>> stack;
				for (int y = 0; y < ny; ++y)
					for (int x = 0; x < nx; ++x)
						for (int z = Z0; z < Z1; ++z) {
							if (at(x, y, z) != -1) continue;
							bool edge = false;
							for (int sd = 0; sd < 4; ++sd) edge = edge || ((t.mask & bit_of_side(sd)) && side_of(x, y, sd));
							if (!edge) continue;  // regions are grown from the exits only
							int32_t id = int32_t(regions.size());
							regions.emplace_back();
							at(x, y, z) = id;
							stack.push_back({x, y, z});
							while (!stack.empty()) {
								auto k = stack.back();
								stack.pop_back();
								auto &r = regions[size_t(id)];
								r.n += shown(k[0], k[1]);
								for (int sd = 0; sd < 4; ++sd)
									if ((t.mask & bit_of_side(sd)) && side_of(k[0], k[1], sd)) r.z[size_t(sd)].push_back(k[2]), r.on[size_t(sd)].insert({(sd == XM || sd == XP ? k[1] : k[0]) % per, k[2]});
								for (int q = 0; q < 4; ++q) {
									int qx = k[0] + DI[q], qy = k[1] + DJ[q];
									if (qx < 0 || qy < 0 || qx >= nx || qy >= ny) continue;
									for (int dz = -1; dz <= 1; ++dz) {
										int qz = k[2] + dz;
										if (qz < Z0 || qz >= Z1 || at(qx, qy, qz) != -1) continue;
										at(qx, qy, qz) = id;
										stack.push_back({qx, qy, qz});
									}
								}
							}
						}
				// How far from the tile's own zero a region's exits lie, in voxels; nearer than 4 m is all one. The tiles are
				// built with their exits at 0 (a transition's one 8 m off): a hall of the Monastery has a backdrop 15 to
				// 23 m under it, a hall of Kor Valar a walkable roof 8 m over it, each larger than the floor. (HYPOTHESIS)
				auto middle = [](std::vector<int> v) {
					std::nth_element(v.begin(), v.begin() + long(v.size() / 2), v.end());
					return v[v.size() / 2];
				};
				auto far_off = [&](const Region &r, int side) {
					int off = 1 << 20;
					for (int sd = 0; sd < 4; ++sd)
						if (!r.z[size_t(sd)].empty() && (side < 0 || sd == side)) off = std::min(off, std::abs(middle(r.z[size_t(sd)])));
					return off * st < 4.0f ? 0 : off;
				};
				// (the floor a transition is left by, where it is not joined with the one it is entered by: 8 m up or down)
				auto other_off = [&](const Region &r, int side) {
					if (t.role != Role::Transition) return far_off(r, side);
					return std::abs(std::abs(middle(r.z[size_t(side)])) - int(8.0f / st));
				};
				int best = -1, best_sides = 0, best_off = 0;
				size_t most = 0;
				for (auto &r : regions) most = std::max(most, r.n);
				for (size_t k = 0; k < regions.size(); ++k) {
					if (regions[k].n * 10 < most) continue;   // (ours: scraps)
					int sides = 0;
					for (int sd = 0; sd < 4; ++sd) sides += regions[k].z[size_t(sd)].empty() ? 0 : 1;
					if (sides == 0) continue;
					const int off = far_off(regions[k], -1);
					if (best < 0 || off < best_off || (off == best_off && (sides > best_sides || (sides == best_sides && regions[k].n > regions[size_t(best)].n))))
						best = int(k), best_sides = sides, best_off = off;
				}
				// Beside that one number: every floor at the exit's edge, of regions that are no scraps
				auto &floors = c.exit_floors[t.id];
				auto &parts = c.exit_parts[t.id];
				for (auto &r : regions) parts.on.push_back(r.on), parts.large.push_back(r.n * 10 >= most);
				std::unique_ptr<sw::game::NavGrid> bare;
				for (int sd = 0; sd < 4; ++sd) {
					if (!(t.mask & bit_of_side(sd))) continue;
					if (deep[size_t(sd)] <= 2) {
						for (int scraps = 0; scraps < 2 && floors[size_t(sd)].empty(); ++scraps)   // (a strip of quay at the way in: there is nothing else)
							for (auto &r : regions)
								if (scraps || r.n * 10 >= most) floors[size_t(sd)].insert(r.on[size_t(sd)].begin(), r.on[size_t(sd)].end());
					}
					parts.loose[size_t(sd)] = floors[size_t(sd)].empty();
					if (!floors[size_t(sd)].empty()) continue;
					if (!bare) {   // (the map shows nothing of the way at the edge itself: what stands there without it)
						Array one;
						Dictionary ch;
						ch["scene"] = t.id, ch["position"] = Vector3(), ch["rotation"] = Quaternion();
						one.push_back(ch);
						nav_grid_of(one, bare);
					}
					if (bare) floors[size_t(sd)] = floors_in(t, *bare, sd, 2);
				}
				if (best >= 0)
					for (int sd = 0; sd < 4; ++sd) {
						// (a side the region does not touch is of another floor, a climb away: the nearest to 0 there; or of the
						// same one behind a closed door: the porch of the Monastery's sermon hall, 6 by 5 m, a scrap beside the
						// backdrop 15 m under it. Ours: at least 2 m of the exit's edge)
						int by = best;
						auto porch = [&](const Region &r) {
							return t.role != Role::Transition && r.z[size_t(sd)].size() >= size_t(4 * deep[size_t(sd)]) && far_off(r, sd) == 0;
						};
						// A gallery above the tile's zero goes before such a porch, and before what lies below: the middle hall of the
						// Necropolis is entered at 0 from one side and at 8 and 13 m from the others, over a hollow 4 m down.
						auto rank = [&](const Region &r) {
							const bool scrap = r.n * 10 < most;
							if (t.role == Role::Transition || (!scrap && far_off(r, sd) == 0)) return 0;
							return scrap ? 2 : middle(r.z[size_t(sd)]) > 0 ? 1 : 3;
						};
						if (regions[size_t(best)].z[size_t(sd)].empty()) {
							for (size_t k = 0; k < regions.size(); ++k) {
								if (!(regions[k].n * 10 >= most || porch(regions[k])) || regions[k].z[size_t(sd)].empty()) continue;
								const int a = rank(regions[k]), b = by == best ? 9 : rank(regions[size_t(by)]);
								if (a < b || (a == b && other_off(regions[k], sd) < other_off(regions[size_t(by)], sd))) by = int(k);
							}
						}
						const auto &v = regions[size_t(by)].z[size_t(sd)];
						if (!v.empty()) out[size_t(sd)] = float(middle(v)) * st;
					}
				// an exit with no standing place along its edge (a boss room's door, closed in the
				// map's mask): the standing place nearest to the middle of the exit (of the region chosen, if any), the lowest there
				for (int sd = 0; sd < 4; ++sd) {
					if (!(t.mask & bit_of_side(sd)) || !std::isnan(out[size_t(sd)])) continue;
					int seg = t.exit_seg[size_t(sd)], mx, my;
					if (sd == XM) mx = 0, my = seg * per + per / 2;
					else if (sd == XP) mx = nx - 1, my = seg * per + per / 2;
					else if (sd == YM) mx = seg * per + per / 2, my = 0;
					else mx = seg * per + per / 2, my = ny - 1;
					long best_d = -1;
					for (int y = 0; y < ny; ++y)
						for (int x = 0; x < nx; ++x) {
							long dd = long(x - mx) * (x - mx) + long(y - my) * (y - my);
							if (best_d >= 0 && dd >= best_d) continue;
							for (int z = Z0; z < Z1; ++z)
								if (best >= 0 ? at(x, y, z) == best : at(x, y, z) != -2) {
									best_d = dd, out[size_t(sd)] = float(z) * st;
									break;
								}
						}
				}
			}
			c.exit_z[t.id] = out;
			return out;
		};
		// Whether the floors of two exits that face each other go on, the second's tile `h` half metres over the first's: at a metre and
		// a half of the edge or more (OURS, as is half a metre of a step) both have one at the same place.
		auto floors_go_on = [](const std::set<std::pair<int, int>> &a, const std::set<std::pair<int, int>> &b, int h) {
			std::set<int> at;
			for (auto &f : a)
				for (int d = -1; d <= 1; ++d)
					if (b.count({f.first, f.second - h + d})) at.insert(f.first);
			return at.size() >= 3;
		};
		// How high each tile of a layout lies.
		auto heights_of = [&](const sw::dungeon::Layout &l) {
			std::vector<float> tile_z(l.placed.size(), 0.0f);
			{
				using namespace sw::dungeon;
				std::vector<char> known(l.placed.size(), 0);
				std::vector<size_t> todo;
				for (size_t k = 0; k < l.placed.size(); ++k)
					if (pools.tiles[l.placed[k].tile].role == Role::Entrance) {
						known[k] = 1, todo.push_back(k);
						break;
					}
				if (!l.height.empty()) todo.clear();   // (a plan told by who stands on it: its heights with it)
				if (!l.height.empty() && !p.halls.empty()) std::fill(known.begin(), known.end(), char(0));      // (the way in goes by what it leads to)
				for (auto &h : l.height) tile_z[h.first] = std::fabs(h.second) < rise_min ? 0.0f : std::round(h.second), known[h.first] = 1, todo.push_back(h.first);
				if (!p.halls.empty() && !l.height.empty()) std::reverse(todo.begin(), todo.end());   // (the quest's room first: what lies by it goes by its floor)
				if (todo.empty() && !l.placed.empty()) known[0] = 1, todo.push_back(0);
				for (size_t next = 0;;) {
					if (todo.empty()) {
						// (what no way joins to the entrance, a room behind a portal and its ends: heights of its own, from 0)
						while (next < l.placed.size() && (known[next] || pools.tiles[l.placed[next].tile].role == Role::Perimeter)) ++next;
						if (next >= l.placed.size()) break;
						known[next] = 1, todo.push_back(next);
					}
					size_t k = todo.back();
					todo.pop_back();
					const auto &pl = l.placed[k];
					const auto &t = pools.tiles[pl.tile];
					auto h = exit_z_of(t);
					for (int sd = 0; sd < 4; ++sd) {
						if (!(t.mask & bit_of_side(sd)) || std::isnan(h[size_t(sd)])) continue;
						int seg = t.exit_seg[size_t(sd)], in_i, in_j;
						if (sd == XM) in_i = pl.i, in_j = pl.j + seg;
						else if (sd == XP) in_i = pl.i + t.w - 1, in_j = pl.j + seg;
						else if (sd == YM) in_i = pl.i + seg, in_j = pl.j;
						else in_i = pl.i + seg, in_j = pl.j + t.h - 1;
						auto ow = l.cell_owner.find({in_i + DI[sd], in_j + DJ[sd]});
						if (ow == l.cell_owner.end() || ow->second < 0 || size_t(ow->second) >= l.placed.size() || known[size_t(ow->second)]) continue;
						size_t q = size_t(ow->second);
						const auto &tq = pools.tiles[l.placed[q].tile];
						if (tq.role == Role::Perimeter) continue;
						auto hq = exit_z_of(tq);
						int os = opposite(sd);
						if (std::isnan(hq[size_t(os)])) continue;
						// Ours (world.tile_rise_min): floors that differ by less than this are one floor
						// (a sill, a voxel's rounding) and the tile keeps its neighbour's height; a
						// greater difference is a storey, taken in whole metres.
						// And floors that go on at the same height (within half a metre) in both: no rise either, whatever the two numbers say.
						float rise = h[size_t(sd)] - hq[size_t(os)];
						if (std::fabs(rise) >= rise_min && t.role != Role::Transition && tq.role != Role::Transition) {
							if (floors_go_on(c.exit_floors[t.id][size_t(sd)], c.exit_floors[tq.id][size_t(os)], 0)) rise = 0;
						}
						tile_z[q] = tile_z[k] + (std::fabs(rise) < rise_min ? 0.0f : std::round(rise));
						known[q] = 1, todo.push_back(q);
					}
				}
			}
			return tile_z;
		};
		// The parts of two tiles whose floors go on into one another at a joined exit, the second tile lying `up` metres over the first:
		// [part of the first, part of the second], -1 any.
		auto links_of = [&](const sw::dungeon::Tile &t, int sd, const sw::dungeon::Tile &q, float up) -> const std::vector<std::pair<int, int>> & {
			const int h = int(std::lround(up / sw::game::NavGrid::STEP));
			auto had = c.exit_links.find({t.id, sd, q.id, h});
			if (had != c.exit_links.end()) return had->second;
			auto &out = c.exit_links[{t.id, sd, q.id, h}];
			const size_t sa = size_t(sd), sb = size_t(sw::dungeon::opposite(sd));
			const float a = exit_z_of(t)[sa], b = exit_z_of(q)[sb];
			const auto &ft = c.exit_floors[t.id][sa], &fq = c.exit_floors[q.id][sb];
			if (ft.empty() || fq.empty()) {
				if (std::isnan(a) || std::isnan(b) || std::fabs(a - b - up) <= 1.0f) out.push_back({-1, -1});
				return out;
			}
			const auto &pt = c.exit_parts[t.id], &pq = c.exit_parts[q.id];
			for (int i = pt.loose[sa] ? -1 : 0; i < (pt.loose[sa] ? 0 : int(pt.on.size())); ++i)
				for (int j = pq.loose[sb] ? -1 : 0; j < (pq.loose[sb] ? 0 : int(pq.on.size())); ++j)
					if (floors_go_on(i < 0 ? ft : pt.on[size_t(i)][sa], j < 0 ? fq : pq.on[size_t(j)][sb], h)) out.push_back({i, j});
			return out;
		};
		// The tile behind side `sd` of a placed one that opens towards it, or -1.
		auto behind = [&](const sw::dungeon::Layout &l, const sw::dungeon::Placed &pl, const sw::dungeon::Tile &t, int sd) -> int {
			using namespace sw::dungeon;
			if (!(t.mask & bit_of_side(sd))) return -1;
			const int seg = t.exit_seg[size_t(sd)];
			const int i = sd == XM ? pl.i : sd == XP ? pl.i + t.w - 1 : pl.i + seg, j = sd == YM ? pl.j : sd == YP ? pl.j + t.h - 1 : pl.j + seg;
			auto ow = l.cell_owner.find({i + DI[sd], j + DJ[sd]});
			if (ow == l.cell_owner.end() || ow->second < 0 || size_t(ow->second) >= l.placed.size()) return -1;
			const auto &q = pools.tiles[l.placed[size_t(ow->second)].tile];
			return q.role == Role::Perimeter || !(q.mask & bit_of_side(opposite(sd))) ? -1 : ow->second;
		};
		// OURS: the share of its tiles a way in does not lead to by openings whose floors go on, through parts of the tiles one walks
		// between (the quay and the canal of one tile may have no way from one to the other); of several ways in the worst.
		auto cut_off = [&](const sw::dungeon::Layout &l, const std::vector<float> &z, std::vector<char> *reached = nullptr) {
			using namespace sw::dungeon;
			float worst = 0;
			size_t all = 0;
			for (auto &pl : l.placed) all += pools.tiles[pl.tile].role != Role::Perimeter;
			for (size_t from = 0; from < l.placed.size(); ++from) {
				if (pools.tiles[l.placed[from].tile].role != Role::Entrance) continue;
				std::vector<std::vector<char>> met(l.placed.size());
				for (size_t k = 0; k < l.placed.size(); ++k) exit_z_of(pools.tiles[l.placed[k].tile]), met[k].assign(c.exit_parts[pools.tiles[l.placed[k].tile].id].on.size() + 1, 0);
				std::fill(met[from].begin(), met[from].end(), char(1));
				std::vector<size_t> todo{from};
				while (!todo.empty()) {
					const size_t k = todo.back();
					todo.pop_back();
					const auto &t = pools.tiles[l.placed[k].tile];
					for (int sd = 0; sd < 4; ++sd) {
						const int q = behind(l, l.placed[k], t, sd);
						if (q < 0) continue;
						// (two corridor tiles meet as they are: one sunk till its quay met a canal led nowhere)
						const auto &o = pools.tiles[l.placed[size_t(q)].tile];
						const bool plain = t.role == Role::Filler && o.role == Role::Filler && t.w * t.h * o.w * o.h == 1;
						auto &its = met[size_t(q)];
						bool more = false;
						for (auto &w : links_of(t, sd, o, plain ? 0.0f : z[size_t(q)] - z[k])) {
							if (w.first >= 0 && !met[k][size_t(w.first)]) continue;
							for (size_t i = w.second < 0 ? 0 : size_t(w.second); i < (w.second < 0 ? its.size() : size_t(w.second) + 1); ++i) more |= !its[i], its[i] = 1;
						}
						if (more) todo.push_back(size_t(q));
					}
				}
				size_t got = 0;
				std::vector<char> come(l.placed.size(), 0);
				for (size_t k = 0; k < l.placed.size(); ++k) {
					const auto &t = pools.tiles[l.placed[k].tile];
					const auto &large = c.exit_parts[t.id].large;
					bool in = met[k].back();   // (by a side no part is known of: all of it)
					for (size_t i = 0; i < large.size(); ++i) in |= met[k][i] && large[i];
					come[k] = in, got += in && t.role != Role::Perimeter;
				}
				const float cut = 1.0f - float(got) / float(all);
				if (cut > worst || (reached && reached->empty())) {
					worst = std::max(worst, cut);
					if (reached) *reached = come;
				}
			}
			return worst;
		};
		// A tile of the streets of Temis may open on the quay alone, on the canal alone (CN03_01, CN06_01) or on both with steps between;
		// no record says which goes beside which. OURS: where that cuts tiles off, a corridor tile at the edge of what is come to gives its
		// place to another of its set with the same openings, by lot, as long as no less is come to; kept only where more is in the end.
		p.mend = [&](sw::dungeon::Layout &l) {
			using namespace sw::dungeon;
			if (!l.height.empty()) return;
			auto plain = [](const Tile &t) { return t.role == Role::Filler && t.w == 1 && t.h == 1 && !t.must && !t.plan && !t.joins; };
			const auto z = heights_of(l);
			std::vector<char> come;
			const float before = cut_off(l, z, &come);
			if (before <= 0.0f) return;
			const auto was = l.placed;
			float now = before;
			Rng rng(uint64_t(seed) * 31 + l.placed.size());
			for (int pass = 0; pass < 40 && now > 0.0f; ++pass)
				for (size_t k = 0; k < l.placed.size() && now > 0.0f; ++k) {
					const Tile &t = pools.tiles[l.placed[k].tile];
					if (!plain(t) || l.placed[k].variant) continue;
					bool edge = false;
					for (int sd = 0; sd < 4 && !edge; ++sd) {
						const int q = behind(l, l.placed[k], t, sd);
						edge = q >= 0 && (!come[k] || !come[size_t(q)]);
					}
					if (!edge) continue;
					std::vector<size_t> others;
					for (size_t o = 0; o < pools.tiles.size(); ++o) {
						const Tile &x = pools.tiles[o];
						if (plain(x) && x.mask == t.mask && x.set == t.set && x.id != t.id) others.push_back(o);
					}
					if (others.empty()) continue;
					const size_t old = l.placed[k].tile;
					l.placed[k].tile = others[size_t(rng.below(int(others.size())))];
					std::vector<char> then;
					const float cut = cut_off(l, z, &then);
					if (cut <= now) now = cut, come = then;
					else l.placed[k].tile = old;
				}
			if (now >= before) l.placed = was;
		};
		// Of a world that is no single plan: how many of them have a place to stand within 1 m, in the tiles that lie there.
		std::map<int32_t, std::shared_ptr<sw::game::NavGrid>> grids;
		if (people.size() >= 4 && std::none_of(pools.tiles.begin(), pools.tiles.end(), [](auto &t) { return t.plan; })) {
			p.looks = looks;
			const float st = sw::game::NavGrid::STEP;
			const int per = int(32.0f / st);
			auto grid = [&](const sw::dungeon::Tile &t) -> const sw::game::NavGrid * {
				auto it = grids.find(t.id);
				if (it == grids.end()) {
					std::unique_ptr<sw::game::NavGrid> made;
					PackedByteArray map;
					int mw = 0, mh = 0;
					bool shows = false;
					grid_of(t, made, map, mw, mh, shows);
					it = grids.emplace(t.id, std::shared_ptr<sw::game::NavGrid>(std::move(made))).first;
				}
				return it->second.get();
			};
			auto floor_at = [&](const sw::game::NavGrid &g, const sw::dungeon::Tile &t, int x, int y, int z) {
				if (x < 0 || y < 0 || x >= t.w * per || y >= t.h * per) return false;
				for (int c = -2; c <= 2; ++c)
					if (g.standable(x, y, z + c)) return true;
				return false;
			};
			auto stands_near = [&](const sw::game::NavGrid &g, const sw::dungeon::Tile &t, int x, int y, int z) {
				for (int a = -2; a <= 2; ++a)
					for (int b = -2; b <= 2; ++b)
						if (floor_at(g, t, x + a, y + b, z)) return true;
				return false;
			};
			// The big rooms that lie where the things of a room's layer all stand on their floor: four of them or more, in two cells
			// or more; of several places the one under the most of them, then the one with the most floor round them (within 4 m); such a room goes
			// before one that fits at another height. OURS.
			// One that fits so nowhere: where, at a height within 16 m, eight of them or more and eight in ten of those within it stand
			// (the hall of the Durance in 2152924: 34 of 39, 8 m under the room); the most of them, then the nearest to their own heights. OURS.
			for (auto &r : p.rooms) {
				if (!p.halls.empty() || int32_t(people[0]) != r.tile) continue;
				const sw::dungeon::Tile *room = nullptr;
				for (auto &t : pools.tiles)
					if (t.id == r.tile) room = &t;
				if (!room) continue;
				std::vector<std::array<int, 3>> who;
				std::pair<int, int> lo{0, 0}, hi{0, 0};
				for (int64_t k = 0; k + 3 < people.size(); k += 4) {
					if (int32_t(people[k]) != r.tile) continue;
					who.push_back({int(std::floor(people[k + 1] / st)), int(std::floor(people[k + 2] / st)), int(std::lround(people[k + 3] / st))});
					const int i = int(std::floor(people[k + 1] / 32.0f)), j = int(std::floor(people[k + 2] / 32.0f));
					lo = {std::min(lo.first, i), std::min(lo.second, j)}, hi = {std::max(hi.first, i), std::max(hi.second, j)};
				}
				if (hi.first - lo.first > 40 || hi.second - lo.second > 40) continue;
				std::set<int32_t> seen;
				for (size_t k = 0; k < pools.tiles.size(); ++k) {
					const auto &t = pools.tiles[k];
					if ((t.w < 2 && t.h < 2) || t.joins || t.role == sw::dungeon::Role::Perimeter || t.id == r.tile || (room->set && t.set && t.set != room->set) || !seen.insert(t.id).second) continue;
					const auto *g = grid(t);
					if (!g) continue;
					sw::dungeon::Stands best, off;
					size_t off_on = 0;
					int off_by = 0;
					for (int i = lo.first - t.w + 1; i <= hi.first; ++i)
						for (int j = lo.second - t.h + 1; j <= hi.second; ++j) {
							if (i < room->w && i + t.w > 0 && j < room->h && j + t.h > 0) continue;
							for (int up = -32; up <= 32; up += 2) {
							std::set<std::pair<int, int>> cells;
							size_t n = 0, on_all = 0;
							int by = 0;
							float round = 0;
							for (auto &q : who) {
								const int x = q[0] - i * per, y = q[1] - j * per;
								if (x < 0 || y < 0 || x >= t.w * per || y >= t.h * per) continue;
								++n;
								if (!stands_near(*g, t, x, y, q[2] - up)) continue;
								++on_all, cells.insert({x / per, y / per});
								if (up || on_all < n) {   // (how far from its own height)
									int d = 0;
									while (d < 2 && !g->standable(x, y, q[2] - up + d) && !g->standable(x, y, q[2] - up - d)) ++d;
									by += d;
								}
								int on = 0;
								for (int a = -8; a <= 8; a += 4)
									for (int b = -8; b <= 8; b += 4) on += floor_at(*g, t, x + a, y + b, q[2] - up);
								round += float(on) / 25.0f;
							}
							if (on_all < 4 || cells.size() < 2) continue;
							if (on_all < n || up) {
								if (on_all >= 8 && on_all * 10 >= n * 8 && (on_all > off_on || (on_all == off_on && by < off_by)))
									off = {i, j, k, float(up) * st, float(on_all) / float(n)}, off_on = on_all, off_by = by;
								continue;
							}
							round = float(n) + round / float(n);
							if (round > best.share) best = {i, j, k, 0, round};
							}
						}
					if (best.share <= 0) best = off;
					if (best.share > 0) p.halls.push_back(best), p.halls_of = r.variant;
				}
				std::sort(p.halls.begin(), p.halls.end(), [](auto &a, auto &b) { return a.share > b.share; });
				// Another room of the quest may have things of its own far beside it that stand in this one: the place a portal of the Pools
				// of Creation leads to, with who waits there, lies in the prison of Inarius (2419237:10 and :11, 2152924). OURS: with big rooms
				// laid so, it is laid where two of them or more, and two in three of those within this room, stand on its floor.
				const auto *under = p.halls.empty() ? nullptr : grid(*room);
				for (auto &o : p.rooms) {
					if (!under || o.tile == r.tile || std::any_of(p.halls.begin(), p.halls.end(), [&](auto &h) { return pools.tiles[h.tile].id == o.tile; })) continue;
					for (size_t k = 0; k < pools.tiles.size(); ++k) {
						const auto &t = pools.tiles[k];
						if (t.id != o.tile || t.role == sw::dungeon::Role::Perimeter) continue;
						sw::dungeon::Stands best;
						size_t most = 1;
						std::vector<std::array<int, 3>> its;
						for (int64_t n = 0; n + 3 < people.size(); n += 4)
							if (int32_t(people[n]) == o.tile) its.push_back({int(std::floor(people[n + 1] / st)), int(std::floor(people[n + 2] / st)), int(std::lround(people[n + 3] / st))});
						std::set<std::pair<int, int>> tried;
						for (auto &a : its)
							for (int i = 0; i < room->w; ++i)
								for (int j = 0; j < room->h; ++j) {   // (the cell of the room that one of them falls into)
									const int di = i - int(std::floor(float(a[0]) / float(per))), dj = j - int(std::floor(float(a[1]) / float(per)));
									if (!tried.insert({di, dj}).second || (di < room->w && di + t.w > 0 && dj < room->h && dj + t.h > 0)) continue;
									size_t within = 0, on = 0;
									for (auto &q : its) {
										const int x = q[0] + di * per, y = q[1] + dj * per;
										if (x < 0 || y < 0 || x >= room->w * per || y >= room->h * per) continue;
										++within, on += stands_near(*under, *room, x, y, q[2]);
									}
									if (on > most && on * 3 >= within * 2) most = on, best = {di, dj, k, 0, float(on) / float(within)};
								}
						if (best.share > 0) p.halls.push_back(best);
						break;
					}
				}
			}
			p.goes_on = [&](const sw::dungeon::Tile &t, int sd, const sw::dungeon::Tile &u, int cell, float up) {
				const auto *a = grid(t), *b = grid(u);
				if (!a || !b) return false;
				auto there = u;
				const int os = sw::dungeon::opposite(sd);
				there.exit_seg[size_t(os)] = cell;
				return floors_go_on(floors_in(t, *a, sd, 2), floors_in(there, *b, os, 2), int(std::lround(up / st)));
			};
			p.liked = [&](const sw::dungeon::Layout &l) {
				int of = 0, on = 0;
				const auto z_of = heights_of(l);
				for (auto &q : l.placed)
					for (int64_t k = 0; k + 3 < people.size(); k += 4) {
						if (int32_t(people[k]) != pools.tiles[q.tile].id) continue;
						const int x = int(std::floor(people[k + 1] / st)) + q.i * per, y = int(std::floor(people[k + 2] / st)) + q.j * per, z = int(std::lround(people[k + 3] / st));
						++of;
						auto it = l.cell_owner.find({int(std::floor(float(x) / float(per))), int(std::floor(float(y) / float(per)))});
						if (it == l.cell_owner.end() || it->second < 0) continue;
						const auto &under = l.placed[size_t(it->second)];
						const auto &t = pools.tiles[under.tile];
						if (t.role == sw::dungeon::Role::Perimeter) continue;
						const auto *g = grid(t);
						if (!g) continue;
						on += stands_near(*g, t, x - under.i * per, y - under.j * per, z - int(std::lround((z_of[size_t(it->second)] - z_of[size_t(&q - &l.placed[0])]) / st)));
					}
				const float cut = cut_off(l, z_of);   // (OURS: a place nobody comes to weighs more than people with no floor)
				return (of ? float(on) / float(of) : 1.0f) - 2.0f * cut;
			};
		}
		// Nobody to tell by: the first lot a way in leads all through is taken, or the best of a dozen (OURS).
		if (!p.liked && !p.told && std::none_of(pools.tiles.begin(), pools.tiles.end(), [](auto &t) { return t.plan; })) {
			p.looks = 12;
			p.liked = [&](const sw::dungeon::Layout &l) { return 1.0f - 2.0f * cut_off(l, heights_of(l)); };
		}
		auto l = sw::dungeon::Generator(pools.tiles, p).run(uint64_t(seed));
		auto e = s->toc().by_id(id);
		d["name"] = S(e ? e->name : std::to_string(id));
		d["ok"] = l.ok;
		std::string note = std::to_string(l.placed.size()) + " tiles placed, " + std::to_string(l.joints) + " joints, " +
						   std::to_string(l.bad_joints) + " bad, " + std::to_string(l.open_exits) + " open exits";
		for (auto &n : l.notes) note += "; " + n;
		d["cut_off"] = cut_off(l, heights_of(l));   // (the share of the tiles a way in does not lead to)
		d["note"] = S(note);
		// A plan whose tiles are known, with people of its set standing on them: they say how high each lies from its room
		// (the third smugglers' run: all 100 beside the plaza stand 4 m under its zero, where the exits' floors said 5 m over it).
		if (l.height.empty() && people.size() >= 4) {
			const float st = sw::game::NavGrid::STEP;
			size_t room = 0;
			while (room < l.placed.size() && !(pools.tiles[l.placed[room].tile].id == int32_t(people[0]) && pools.tiles[l.placed[room].tile].plan)) ++room;
			if (room < l.placed.size()) {
				const int H = int(10.0f / st);
				std::map<size_t, std::map<int, int>> by;   // tile -> height -> how many stand
				std::map<size_t, size_t> all;
				for (auto &c : people_in(pools.tiles[l.placed[room].tile])) {
					auto ow = l.cell_owner.find({l.placed[room].i + c.first.first, l.placed[room].j + c.first.second});
					if (ow == l.cell_owner.end() || ow->second < 0 || size_t(ow->second) >= l.placed.size() || size_t(ow->second) == room) continue;
					const auto &t = pools.tiles[l.placed[size_t(ow->second)].tile];
					if (t.w > 1 || t.h > 1 || t.role == sw::dungeon::Role::Perimeter) continue;
					std::unique_ptr<sw::game::NavGrid> g;
					PackedByteArray map;
					int mw = 0, mh = 0;
					bool shows = false;
					grid_of(t, g, map, mw, mh, shows);
					if (!g) continue;
					for (int h = -H; h <= H; ++h) by[size_t(ow->second)][h] = standing(*g, c.second, h);
					all[size_t(ow->second)] = c.second.size();
				}
				for (auto &t : by) {
					std::pair<int, int> best{0, 0};   // (of two as good, the one nearer to the room's own height)
					for (auto &h : t.second)
						if (h.second > best.second || (h.second == best.second && std::abs(h.first) < std::abs(best.first))) best = h;
					if (float(best.second) < 0.4f * float(all[t.first])) continue;   // ours, as for the told ones
					l.height[t.first] = float(best.first) * st, l.height[room] = 0;
				}
			}
		}
		const std::vector<float> tile_z = heights_of(l);
		Array chunks;
		for (auto &pl : l.placed) {
			const auto &t = pools.tiles[pl.tile];
			if (t.role == sw::dungeon::Role::Perimeter && !perimeter) continue;
			Dictionary ch;
			ch["scene"] = sw::game::scene_variant(t.id, pl.variant);
			ch["name"] = S(t.name);
			// (an entrance tile that is the far end is no way in: world_gates.gd entry)
			const bool far = &pl != &l.placed[0] && std::any_of(p.rooms.begin(), p.rooms.end(), [&](auto &r) { return r.far && r.variant == pl.variant; });
			ch["role"] = S(far && t.role == sw::dungeon::Role::Entrance ? "exit" : sw::dungeon::role_name(t.role));
			ch["mask"] = t.mask;
			ch["cells"] = Vector2i(t.w, t.h);
			ch["position"] = Vector3(float(pl.i * 32), float(pl.j * 32), tile_z[size_t(&pl - &l.placed[0])]);
			ch["rotation"] = Quaternion();
			{
				// the floor's height at each side's exit (x-, x+, y-, y+), NAN where there is none
				auto h = exit_z_of(t);
				PackedFloat32Array ez;
				for (int sd = 0; sd < 4; ++sd) ez.push_back(h[size_t(sd)]);
				ch["exit_z"] = ez;
			}
			chunks.push_back(ch);
		}
		d["tiles"] = int64_t(l.placed.size());
		d["chunks"] = chunks;
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return d;
}

Dictionary SwStorage::collision(int appearance) {
	Dictionary res;
	Array out, fields;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return res;
	}
	try {
		auto all = sw::game::load_collision_all(*s, *defs_, appearance);
		for (auto &f : all.heightfields) {
			Dictionary d;
			d["position"] = Vector3(f.position[0], f.position[1], f.position[2]);
			d["rotation"] = Quaternion(f.rotation[0], f.rotation[1], f.rotation[2], f.rotation[3]);
			d["water"] = f.water;
			d["size"] = Vector2i(f.count_x, f.count_y);
			d["cell"] = f.cell;
			PackedFloat32Array h;
			PackedByteArray holes;
			h.resize(int64_t(f.heights.size()));
			holes.resize(int64_t(f.heights.size()));
			for (size_t i = 0; i < f.heights.size(); ++i) h[int64_t(i)] = f.heights[i], holes[int64_t(i)] = f.hole(i) ? 1 : 0;
			d["heights"] = h;
			d["holes"] = holes;
			fields.push_back(d);
		}
		for (auto &m : all.meshes) {
			PackedVector3Array v;
			PackedColorArray c;
			v.resize(int64_t(m.triangles.size() * 3));
			c.resize(int64_t(m.triangles.size() * 3));
			for (size_t t = 0; t < m.triangles.size(); ++t) {
				float z = sw::game::collision_normal_z(m, t);
				uint16_t f = m.game_flags[t];
				Color col = z > 0.7f ? Color(0.2f, 0.9f, 0.3f, 0.45f)
						  : z < -0.7f ? Color(0.1f, 0.1f, 0.1f, 0.3f)
						  : (f & sw::game::COLLISION_BLOCK) ? Color(0.95f, 0.2f, 0.15f, 0.45f)
															: Color(0.6f, 0.6f, 0.6f, 0.35f);
				for (int k = 0; k < 3; ++k) {
					auto &p = m.vertices[m.triangles[t][size_t(k)]];
					v[int64_t(t * 3 + size_t(k))] = Vector3(p[0], p[1], p[2]);
					c[int64_t(t * 3 + size_t(k))] = col;
				}
			}
			Dictionary d;
			d["flags"] = int64_t(m.flags);
			d["triangles"] = int64_t(m.triangles.size());
			d["vertices"] = v;
			d["colors"] = c;
			out.push_back(d);
		}
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	res["meshes"] = out;
	res["heightfields"] = fields;
	return res;
}

Array SwStorage::navigation(int scene) {
	Array out;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return out;
	}
	try {
		for (auto &c : sw::game::load_navigation(*s, *defs_, scene)) {
			const int N = sw::game::NavCell::SIZE;
			const float h = sw::game::NavCell::STEP * 0.45f;
			PackedVector3Array v;
			PackedColorArray col;
			int64_t surfaces = 0;
			for (int y = 0; y < N; ++y)
				for (int x = 0; x < N; ++x) {
					size_t i = size_t(y * N + x);
					uint64_t f = c.free[i], k = c.known[i];
					for (int z = 1; z < 64; ++z) {
						if (!((k >> (z - 1)) & 1) || !((k >> z) & 1) || ((f >> (z - 1)) & 1) || !((f >> z) & 1)) continue;
						// headroom: free voxels above the surface (the column's end counts as free)
						int room = 0;
						while (z + room < 64 && (!((k >> (z + room)) & 1) || ((f >> (z + room)) & 1))) ++room;
						Color cl = room >= 4 ? Color(0.2f, 0.85f, 0.35f, 0.55f) : Color(0.95f, 0.55f, 0.1f, 0.55f);
						float cx = c.origin[0] + (float(x) + 0.5f) * sw::game::NavCell::STEP, cy = c.origin[1] + (float(y) + 0.5f) * sw::game::NavCell::STEP;
						float cz = c.origin[2] + float(z) * sw::game::NavCell::STEP;
						Vector3 p[4] = {Vector3(cx - h, cy - h, cz), Vector3(cx + h, cy - h, cz), Vector3(cx - h, cy + h, cz), Vector3(cx + h, cy + h, cz)};
						for (int q : {0, 1, 2, 1, 3, 2}) v.push_back(p[q]), col.push_back(cl);
						++surfaces;
					}
				}
			Dictionary d;
			d["id"] = int64_t(c.id);
			d["x"] = c.x;
			d["y"] = c.y;
			d["level"] = c.level;
			d["origin"] = Vector3(c.origin[0], c.origin[1], c.origin[2]);
			d["blocks"] = c.blocks;
			d["blocks_skipped"] = c.blocks_skipped;
			d["surfaces"] = surfaces;
			d["vertices"] = v;
			d["colors"] = col;
			out.push_back(d);
		}
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return out;
}

PackedVector3Array SwStorage::find_path(int scene, Vector3 from, Vector3 to) {
	PackedVector3Array out;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return out;
	}
	try {
		sw::game::NavGrid g(sw::game::load_navigation(*s, *defs_, scene));
		for (auto &p : g.smooth(g.find_path({float(from.x), float(from.y), float(from.z)}, {float(to.x), float(to.y), float(to.z)})))
			out.push_back(Vector3(p[0], p[1], p[2]));
		if (out.is_empty()) error_ = "no path";
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return out;
}

// `marker_sets`: world layers (a subzone's marker sets, at world positions), whose props and blockers
// are obstacles too (S9); a grid built again keeps them.
void SwStorage::nav_group(const std::vector<int32_t> &sets, size_t in_one) {
	for (size_t i = 0; i < sets.size(); i += in_one) {
		nav_layer_groups_.emplace_back(sets.begin() + std::ptrdiff_t(i), sets.begin() + std::ptrdiff_t(std::min(sets.size(), i + in_one)));
		nav_layer_layouts_.push_back(nullptr);
	}
}

int64_t SwStorage::nav_build(Array chunks, const PackedInt32Array &marker_sets, int in_group) {
	nav_layers_.assign(marker_sets.ptr(), marker_sets.ptr() + marker_sets.size());
	nav_layer_groups_.clear();
	nav_layer_layouts_.clear();   // read anew: the scenes' labels may be others now
	nav_layer_reads_.reset();
	{
		std::lock_guard<std::mutex> lock(nav_next_lock_);
		nav_yields_.clear();   // W6s6: another ground
	}
	nav_group(nav_layers_, in_group > 0 ? size_t(in_group) : NAV_LAYERS_IN_GROUP);
	nav_making_.reset();
	nav_pieces_.clear();
	nav_begin(chunks);
	if (!nav_making_) return 0;
	nav_making_->step();
	int64_t n = nav_made();
	std::lock_guard<std::mutex> lock(nav_next_lock_);
	if (nav_next_) nav_ = std::move(nav_next_), ++nav_version_;
	return n;
}

// World layers put down in play (the next quest's): the next build of the grid takes them too. Call on the worker, as nav_begin.
void SwStorage::nav_more_layers(const PackedInt32Array &marker_sets) {
	std::vector<int32_t> fresh;
	for (int64_t i = 0; i < marker_sets.size(); ++i)
		if (std::find(nav_layers_.begin(), nav_layers_.end(), marker_sets[i]) == nav_layers_.end()) {
			nav_layers_.push_back(marker_sets[i]);
			fresh.push_back(marker_sets[i]);
		}
	nav_group(fresh, NAV_LAYERS_IN_GROUP);   // (a build under way goes on without them)
}

// W6r: whether a condition that decided an obstacle now holds otherwise.
bool SwStorage::nav_stale() {
	std::map<int32_t, bool> decided;   // a copy: the worker may be writing them, and condition_holds locks
	{
		std::lock_guard<std::mutex> lock(condition_lock_);
		decided = nav_conditions_;
	}
	for (auto &kv : decided)
		if (condition_holds(kv.first) != kv.second) return true;
	return false;
}

// The grid built again beside the one in use, in parts, on a worker: nav_begin says for which chunks
// (none: those of the last time) and drops a build not finished; nav_step goes on with it for about
// `ms` ms (0: to the end) and is true once the grid waits for nav_swap, which puts it in its place
// (call where paths are asked for).
void SwStorage::nav_begin(Array chunks) {
	auto s = sno();
	nav_making_.reset();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return;
	}
	if (!chunks.is_empty()) nav_chunks_ = chunks.duplicate();
	{
		// before the build: what the build itself decides is what nav_stale asks about
		std::lock_guard<std::mutex> lock(condition_lock_);
		nav_conditions_.clear();
	}
	nav_making_ = nav_of(nav_chunks_, true);
}

bool SwStorage::nav_step(double ms) {
	if (!nav_making_) return true;
	nav_step_ms_ = ms;
	const bool whole = nav_making_->step(ms);
	nav_step_ms_ = 0;
	if (!whole) return false;
	nav_made();
	return true;
}

// The finished build's grid is handed over; what it took is told in the error text.
int64_t SwStorage::nav_made() {
	auto g = nav_making_->take();
	nav_yielded(*g);
	g->stand_all();   // so that nav_search may ask it from other threads
	int64_t n = int64_t(g->columns());
	error_ = S(nav_told(*nav_making_, *g));
	nav_making_.reset();
	nav_layer_reads_.reset();
	std::lock_guard<std::mutex> lock(nav_next_lock_);
	nav_next_ = std::move(g);
	return n;
}

std::string SwStorage::nav_told(const sw::game::NavBuild &b, const sw::game::NavGrid &g) const {
	auto n = [](auto v) { return std::to_string(int64_t(v)); };
	std::string f;
	for (auto &kv : g.obstacle_flags) f += " " + n(kv.first >> 16) + "/" + n(kv.first & 0xffff) + ":" + n(kv.second);
	return n(g.columns()) + " columns, not turned by quarter turns " + n(b.skipped) + ", unreadable " + n(b.failed) + ", obstacle voxels " + n(b.obstacles) +
		   " and " + n(b.layer_obstacles) + " from " + n(nav_layers_.size()) + " world layers, columns closed by minimap masks " + n(b.closed) +
		   "; ms: cells read " + n(b.ms_cells) + ", scenes read " + n(b.ms_scene) + ", cells and ground added " + n(b.ms_add) + ", scene collision " +
		   n(b.ms_collision) + ", props and blockers " + n(b.ms_props) + ", world layers " + n(b.ms_layers) + ", joined " + n(b.ms_join) + "; parts laid " + n(b.pieces_laid) + ", kept from before " +
		   n(b.pieces_kept) + ", read from the disk " + n(b.pieces_read) + ", there but conditions are others now " + n(b.stored_otherwise) + ", in " + n(b.ms_stored) + " ms, " + n(nav_pieces_.bytes() >> 20) + " MB; " + n(b.steps) + " steps, the longest " +
		   n(b.longest) + " ms (" + b.longest_in + "); blocking bodies " + n(b.blockers) + "; door columns opened " + n(b.passages) + "; traversals " + n(g.links().size()) + "; floor samples " +
		   n(g.floor_voxels) + "; obstacle triangles by mesh flags/game flags:" + f;
}

bool SwStorage::nav_as_whole() {
	std::shared_ptr<sw::game::NavGrid> now;
	{
		std::lock_guard<std::mutex> lock(nav_next_lock_);
		now = nav_;
	}
	if (!now || !sno() || !defs_) return false;
	auto b = nav_of(nav_chunks_, true, true);
	b->step();
	auto g = b->take();
	nav_yielded(*g);
	return g->same(*now);
}

bool SwStorage::nav_swap() {
	std::lock_guard<std::mutex> lock(nav_next_lock_);
	if (!nav_next_) return false;
	nav_old_ = std::move(nav_);
	nav_ = std::move(nav_next_);
	++nav_version_;
	return true;
}

// A chunk as the viewer has it: {scene, position, rotation}, with its mask {mask, mask_w, mask_h, mask_size, mask_open} or none.
static sw::game::NavChunk nav_chunk(const Dictionary &c) {
	sw::game::NavChunk n;
	n.scene = int(c["scene"]);
	Vector3 p = c["position"];
	Quaternion q = c["rotation"];
	n.position = {float(p.x), float(p.y), float(p.z)};
	n.rotation = {float(q.x), float(q.y), float(q.z), float(q.w)};
	// W6s: the scene's minimap mask (scenes.gd passes it with the chunk)
	if (c.has("mask")) {
		PackedByteArray m = c["mask"];
		n.mask.assign(m.ptr(), m.ptr() + m.size());
		n.mask_w = int(c["mask_w"]), n.mask_h = int(c["mask_h"]);
		n.mask_size = float(double(c["mask_size"]));
		if (c.has("mask_size_y")) n.mask_size_y = float(double(c["mask_size_y"]));
		n.mask_open = uint8_t(int(c["mask_open"]));
		n.tile = bool(c.get("tile", false));
	}
	return n;
}

void SwStorage::nav_store_in(const String &folder) {
	nav_store_.folder = folder.utf8().get_data();
	nav_pieces_.store = !nav_store_.folder.empty();
	nav_store_.pack = [](const std::vector<uint8_t> &b) {
		PackedByteArray a;
		a.resize(int64_t(b.size()));
		std::copy(b.begin(), b.end(), a.ptrw());
		a = a.compress(FileAccess::COMPRESSION_ZSTD);
		return std::vector<uint8_t>(a.ptr(), a.ptr() + a.size());
	};
	nav_store_.stands_as_before = [this](int32_t scene) {   // W3t (the scene is kept, so its parts' own reading has it)
		try {
			auto l = scene_of(scene);
			return l && l->laid == 0;
		} catch (const std::exception &) {
			return false;
		}
	};
	nav_store_.unpack = [](const uint8_t *p, size_t n, size_t whole) {
		PackedByteArray a;
		a.resize(int64_t(n));
		std::copy(p, p + n, a.ptrw());
		a = a.decompress(int64_t(whole), FileAccess::COMPRESSION_ZSTD);
		return std::vector<uint8_t>(a.ptr(), a.ptr() + a.size());
	};
}

bool SwStorage::nav_stored(const Dictionary &chunk) { return nav_store_.has(nav_chunk(chunk)); }

int64_t SwStorage::nav_store_one() {
	auto &made = nav_pieces_.made;
	if (made.empty()) return 0;
	auto k = std::move(made.back());
	made.pop_back();
	// one that cannot be written is laid again the next time
	++(nav_store_.write(*k) ? nav_store_wrote_ : nav_store_failed_);
	return int64_t(made.size());
}

String SwStorage::nav_store_told() const {
	std::string s = std::to_string(nav_store_wrote_) + " written, " + std::to_string(nav_store_failed_) + " could not be written, refused:";
	for (auto &r : nav_store_refused_) s += " " + r.first + " " + std::to_string(r.second) + ",";
	if (nav_store_refused_.empty()) s += " none,";
	return S(s + " in " + nav_store_.folder);
}

int64_t SwStorage::nav_store_trim(int64_t most) { return int64_t(nav_store_.trim(uint64_t(std::max<int64_t>(most, 0)))); }

// The grid that nav_swap took out of use is freed (on a worker: it takes a while).
void SwStorage::nav_let_go() {
	std::shared_ptr<sw::game::NavGrid> old;
	{
		std::lock_guard<std::mutex> lock(nav_next_lock_);
		old.swap(nav_old_);
	}
}

void SwStorage::scene_used(int32_t id) {
	scene_order_.erase(std::remove(scene_order_.begin(), scene_order_.end(), id), scene_order_.end());
	scene_order_.push_back(id);
}

// A scene's layout, read once (ours: beside those of the grid SCENE_KEEP are kept, some 6 MB each; the one not asked for the longest goes first).
std::shared_ptr<const sw::game::SceneLayout> SwStorage::scene_of(int32_t id) {
	SwStorage &of = first_.is_valid() ? **first_ : *this;
	std::unique_lock<std::mutex> labels;
	if (first_.is_valid()) labels = std::unique_lock<std::mutex>(of.labels_lock_);
	{
		std::lock_guard<std::mutex> lock(of.scene_cache_lock_);
		auto it = of.scene_cache_.find(id);
		if (it != of.scene_cache_.end()) {
			of.scene_used(id);
			return it->second;
		}
	}
	// read outside the lock (a second reader of the same scene reads it too; the first kept wins)
	return scene_kept(id, std::make_shared<const sw::game::SceneLayout>(sw::game::load_scene(*sno(), *defs_, id)));
}

// Puts a scene's layout among those kept; gives back the one kept (the first).
std::shared_ptr<const sw::game::SceneLayout> SwStorage::scene_kept(int32_t id, std::shared_ptr<const sw::game::SceneLayout> made) {
	if (first_.is_valid()) return first_->scene_kept(id, made);
	const size_t SCENE_KEEP = 6;
	std::lock_guard<std::mutex> lock(scene_cache_lock_);
	auto it = scene_cache_.find(id);
	if (it != scene_cache_.end()) return it->second;
	scene_cache_.emplace(id, made);
	scene_used(id);
	// not one the grid is built from: it would be read again at every build
	size_t beside = 0;
	for (int32_t k : scene_order_) beside += nav_scenes_.count(k) ? 0 : 1;
	for (size_t i = 0; i < scene_order_.size() && beside > SCENE_KEEP;) {
		const int32_t k = scene_order_[i];
		if (nav_scenes_.count(k)) {
			++i;
			continue;
		}
		scene_cache_.erase(k);
		scene_order_.erase(scene_order_.begin() + int64_t(i));
		--beside;
	}
	return made;
}

// The grid of `chunks` alone, at once (find_path_chunks, dungeon tiles).
int64_t SwStorage::nav_grid_of(const Array &chunks, std::unique_ptr<sw::game::NavGrid> &out) {
	if (!sno() || !defs_) {
		error_ = "open a game folder and load definitions first";
		return 0;
	}
	auto b = nav_of(chunks, false);
	b->step();
	out = b->take();
	return int64_t(out->columns());
}

// A build of `chunks` (with the world's layers when `layers`), its reads kept as before.
std::unique_ptr<sw::game::NavBuild> SwStorage::nav_of(const Array &chunks, bool layers, bool whole) {
	std::vector<sw::game::NavChunk> list;
	std::map<int32_t, bool> used;
	for (int64_t i = 0; i < chunks.size(); ++i) {
		sw::game::NavChunk n = nav_chunk(chunks[i]);
		used[n.scene] = true;
		list.push_back(std::move(n));
	}
	// the cells of scenes no longer among the chunks are let go
	auto &cache = nav_cells_cache_;
	for (auto it = cache.begin(); it != cache.end();) it = used.count(it->first) ? std::next(it) : cache.erase(it);
	if (layers) {
		std::lock_guard<std::mutex> lock(scene_cache_lock_);
		nav_scenes_ = used;
	}
	sw::game::NavSources src;
	src.cells = [this](int32_t scene) -> const std::vector<sw::game::NavCell> * {
		auto it = nav_cells_cache_.find(scene);
		if (it == nav_cells_cache_.end()) {
			try {
				it = nav_cells_cache_.emplace(scene, sw::game::load_navigation(*sno(), *defs_, sw::game::scene_sno(scene))).first;
			} catch (const std::exception &) {
				return nullptr;
			}
		}
		return &it->second;
	};
	src.scene = [this](int32_t scene) -> std::shared_ptr<const sw::game::SceneLayout> {
		try {
			return scene_of(scene);
		} catch (const std::exception &) {
			return nullptr;
		}
	};
	src.collision = [this](int32_t appearance) -> const std::vector<sw::game::CollisionMesh> & { return collision_of(appearance); };
	src.drawn = [this](int32_t appearance, int look) {
		auto key = std::make_pair(appearance, look);
		auto it = look_draws_.find(key);
		if (it == look_draws_.end()) {
			bool d = true;
			try {
				d = sw::game::look_draws(*sno(), *defs_, appearance, look);
			} catch (const std::exception &) {
			}
			it = look_draws_.emplace(key, d).first;
		}
		return it->second;
	};
	src.condition = [this](int32_t id) { return nav_condition(id); };
	src.layer_groups = nav_layer_groups_.size();
	if (layers && !nav_layer_groups_.empty())
		src.layers = [this](size_t group) -> std::shared_ptr<const sw::game::SceneLayout> {
			auto &l = nav_layer_layouts_[group];
			if (!l) {
				if (!nav_layer_reads_) nav_layer_reads_ = std::make_unique<sw::game::LayoutReads>();
				nav_layer_reads_->begin(nav_step_ms_);
				try {
					l = std::make_shared<const sw::game::SceneLayout>(sw::game::load_layout(*sno(), *defs_, -1, nav_layer_groups_[group], nav_layer_reads_.get()));
				} catch (const std::exception &) {   // (a LayoutPause goes on to the build)
				}
			}
			return l;
		};
	if (nav_pieces_.store) src.stored = [this](const sw::game::NavChunk &c) {
		std::string why;
		auto k = nav_store_.read(c, &why);
		if (!why.empty()) ++nav_store_refused_[why];
		return k;
	};   // (asked with parts alone)
	return std::make_unique<sw::game::NavBuild>(std::move(list), std::move(src), layers && !whole ? &nav_pieces_ : nullptr);
}

// An appearance's collision meshes, read once (none when it has none, or cannot be read).
const std::vector<sw::game::CollisionMesh> &SwStorage::collision_of(int32_t appearance) {
	auto it = prop_collision_.find(appearance);
	if (it == prop_collision_.end()) {
		std::vector<sw::game::CollisionMesh> m;
		try {
			m = sw::game::load_collision(*sno(), *defs_, appearance);
		} catch (const std::exception &) {
		}
		it = prop_collision_.emplace(appearance, std::move(m)).first;
	}
	return it->second;
}

// S9 G8: quest progress for markers' visibility conditions: {quest: [state, step uid]}. Empty
// turns the check off (every actor shows, as in the viewers). A key "public", whatever it holds: the game is a public one.
static sw::game::QuestProgress progress_of(const Dictionary &progress) {
	sw::game::QuestProgress next;
	Array keys = progress.keys();
	for (int64_t i = 0; i < keys.size(); ++i) {
		if (keys[i].get_type() == Variant::STRING) {
			if (String(keys[i]) == "public") next.open_to_all = true;
			continue;
		}
		Array v = progress[keys[i]];
		next.quests[int32_t(int64_t(keys[i]))] = {v.size() > 0 ? int(v[0]) : 0, v.size() > 1 ? int(v[1]) : -1};
		if (v.size() > 2) {
			Dictionary had = v[2];   // callback of the present step -> events had
			Array callbacks = had.keys();
			for (int64_t j = 0; j < callbacks.size(); ++j) next.counts[int32_t(int64_t(keys[i]))][int(callbacks[j])] = int(had[callbacks[j]]);
		}
	}
	return next;
}

void SwStorage::set_quest_progress(Dictionary progress) {
	sw::game::QuestProgress next = progress_of(progress);
	std::lock_guard<std::mutex> lock(condition_lock_);
	next.season = progress_.season;
	progress_ = std::move(next);
	progress_.open = conditions_open_;
	condition_cache_.clear();
	use_progress_ = !progress_.quests.empty();
}

// The season the hero plays in, by its record's name (group 137), for SeasonSubcondition; one not found: not known.
void SwStorage::set_season(const String &name) {
	auto s = sno();
	auto e = s ? s->toc().by_name(137, std::string(name.utf8().get_data())) : nullptr;
	std::lock_guard<std::mutex> lock(condition_lock_);
	progress_.season = e ? e->id : 0;
	condition_cache_.clear();
}

bool SwStorage::callback_watched(int quest, int callback) const {
	return sw::game::callback_watched(quest, callback);
}

bool SwStorage::foe_watched(int marker_set, int marker) const { return sw::game::foe_watched(marker_set, marker); }

PackedByteArray SwStorage::tile_mask(const PackedByteArray &mask, int w, int h, Vector2 size, int sides, int open_from) const {
	std::vector<uint8_t> m(mask.ptr(), mask.ptr() + mask.size());
	sw::game::NavGrid::open_unmapped(m, w, h, float(size.x), float(size.y), sides, uint8_t(open_from));
	PackedByteArray out;
	out.resize(int64_t(m.size()));
	std::copy(m.begin(), m.end(), out.ptrw());
	return out;
}

// Whether a condition holds for the quest progress set; true when none is set.
bool SwStorage::condition_holds(int id) {
	if (first_.is_valid()) return first_->condition_now(id);
	return id <= 0 || !sno() || condition_now(id);
}

bool SwStorage::condition_now(int id) {
	if (id <= 0 || !sno_ || !defs_) return true;
	// held over the reading too, so that an answer for the old progress is not kept for the new
	std::lock_guard<std::mutex> lock(condition_lock_);
	if (!use_progress_ || conditions_open_.count(id)) return true;
	auto it = condition_cache_.find(id);
	if (it == condition_cache_.end()) it = condition_cache_.emplace(id, sw::game::condition_holds(*sno_, *defs_, id, progress_)).first;
	return it->second;
}

// These conditions hold from now on whatever they ask (in place of those named before): what the game's server sets as the
// play goes on, a variable the records only read, is not known here.
void SwStorage::open_conditions(const PackedInt32Array &conditions) {
	std::lock_guard<std::mutex> lock(condition_lock_);
	conditions_open_ = std::set<int32_t>(conditions.ptr(), conditions.ptr() + conditions.size());
	progress_.open = conditions_open_;
	condition_cache_.clear();   // (one put together of two may hold now)
}

Dictionary SwStorage::conditions_with(const PackedInt32Array &conditions, Dictionary progress) {
	Dictionary out;
	sw::game::QuestProgress with = progress_of(progress);
	std::set<int32_t> open;
	{
		std::lock_guard<std::mutex> lock(condition_lock_);
		open = with.open = conditions_open_;
		with.season = progress_.season;
	}
	for (int64_t i = 0; i < conditions.size(); ++i) {
		const int32_t id = conditions[i];
		out[id] = id <= 0 || open.count(id) || !sno() || !defs_ || with.quests.empty() || sw::game::condition_holds(*sno(), *defs_, id, with);
	}
	return out;
}

// The same for an obstacle of the grid being built, kept for nav_stale. The first answer stays: when
// the progress changes in the middle of a build, the part built before it makes the grid stale.
bool SwStorage::nav_condition(int32_t id) {
	bool holds = condition_holds(id);
	if (id > 0) {
		std::lock_guard<std::mutex> lock(condition_lock_);
		nav_conditions_.emplace(id, holds);
	}
	return holds;
}

// Removes the instances whose marker's visibility condition does not hold; returns how many.
size_t SwStorage::drop_hidden(sw::game::SceneLayout &sc) {
	{
		std::lock_guard<std::mutex> lock(condition_lock_);
		if (!use_progress_) return 0;
	}
	size_t before = sc.instances.size();
	std::vector<sw::game::SceneInstance> keep;
	for (auto &in : sc.instances) {
		if (!condition_holds(in.condition)) continue;
		keep.push_back(in);
	}
	sc.instances = std::move(keep);
	return before - sc.instances.size();
}

// For checks: every standing place the search from `from` towards `to` reached (metres), to see
// where a way that is not found ends.
PackedVector3Array SwStorage::nav_reach(Vector3 from, Vector3 to) {
	PackedVector3Array out;
	if (!nav_) return out;
	std::vector<std::array<int, 3>> reached;
	nav_->reached_out = &reached;
	nav_->find_path({float(from.x), float(from.y), float(from.z)}, {float(to.x), float(to.y), float(to.z)});
	nav_->reached_out = nullptr;
	const float st = sw::game::NavGrid::STEP;
	for (auto &r : reached) out.push_back(Vector3((float(r[0]) + 0.5f) * st, (float(r[1]) + 0.5f) * st, float(r[2]) * st));
	return out;
}

// For checks: the voxels of the column at (at.x, at.y), from `below` voxels under at.z to `above`
// over it, bottom first: '#' solid, '.' free, 's' free and a standing place, '?' unknown.
// The bytes a copy of a thing takes: what the thing itself holds.
template <class T>
static int64_t held_by(const T &x) {
	const int64_t was = sw::heap::mine();
	const T copy(x);
	return sw::heap::mine() - was;
}

Dictionary SwStorage::memory(bool parts) {
	Dictionary d;
#ifdef _WIN32
	SwProcessMemory pm{};
	pm.cb = sizeof pm;
	if (K32GetProcessMemoryInfo(GetCurrentProcess(), &pm, sizeof pm)) {
		d["working_set"] = int64_t(pm.WorkingSetSize);
		d["peak_working_set"] = int64_t(pm.PeakWorkingSetSize);
		d["private"] = int64_t(pm.PrivateUsage);
	}
#endif
	d["combined_cached"] = int64_t(sno_ ? sno_->cached_size() : 0);
	{
		std::lock_guard<std::mutex> lock(scene_cache_lock_);
		d["scenes"] = int64_t(scene_cache_.size());
	}
	d["prop_collisions"] = int64_t(prop_collision_.size());
	size_t cb = 0;
	for (auto &kv : prop_collision_)
		for (auto &m : kv.second)
			cb += m.vertices.capacity() * 12 + m.triangles.capacity() * 12 + (m.game_flags.capacity() + m.material.capacity() + m.include_mask.capacity()) * 2;
	d["prop_collision_bytes"] = int64_t(cb);
	d["nav_columns"] = int64_t(nav_ ? nav_->columns() : 0);
	d["nav_cell_scenes"] = int64_t(nav_cells_cache_.size());
	d["library"] = sw::heap::held();
	d["library_most"] = sw::heap::most();
	if (!parts || worker_on_.load()) return d;
	for (auto &kv : sw::heap::process()) d[S("process_" + kv.first)] = kv.second;
	Dictionary by;
	by["archives' index and path table"] = held_open_;
	by["CoreTOC"] = held_tables_;
	by["definitions"] = held_defs_;
	int64_t scenes = 0;
	{
		std::lock_guard<std::mutex> lock(scene_cache_lock_);
		for (auto &kv : scene_cache_) scenes += held_by(*kv.second);
	}
	by["scenes' layouts"] = scenes;
	int64_t layers = 0;
	for (auto &l : nav_layer_layouts_)
		if (l) layers += held_by(*l);
	if (layers > 0) by["the world's layers' layout"] = layers;
	by["props' collisions"] = held_by(prop_collision_);
	by["scenes' walk cells"] = held_by(nav_cells_cache_);
	by["walk grid's parts"] = int64_t(nav_pieces_.bytes());
	if (nav_) by["walk grid"] = held_by(*nav_);
	if (anim_index_) by["animations' list"] = held_by(*anim_index_);
	if (actor_index_) by["actors' list"] = held_by(*actor_index_);
	d["parts"] = by;
	return d;
}

String SwStorage::nav_column(Vector3 at, int below, int above) {
	if (!nav_) return String();
	const float st = sw::game::NavGrid::STEP;
	int x = int(std::floor(at.x / st)), y = int(std::floor(at.y / st)), z0 = int(std::floor(at.z / st));
	std::string out;
	for (int z = z0 - below; z <= z0 + above; ++z)
		out += nav_->standable(x, y, z) ? 's' : nav_->solid(x, y, z) ? '#' : nav_->free(x, y, z) ? '.' : '?';
	return S(out);
}

PackedVector3Array SwStorage::nav_path(Vector3 from, Vector3 to, float near_by) {
	PackedVector3Array out;
	if (!nav_) {
		error_ = "no navigation grid (nav_build first)";
		return out;
	}
	for (auto &p : nav_->smooth(nav_->find_path({float(from.x), float(from.y), float(from.z)}, {float(to.x), float(to.y), float(to.z)}, 2000000, near_by)))
		out.push_back(Vector3(p[0], p[1], p[2]));
	if (out.is_empty()) {
		std::array<int, 3> a{}, b{};
		bool sa = nav_->snap({float(from.x), float(from.y), float(from.z)}, a), sb = nav_->snap({float(to.x), float(to.y), float(to.z)}, b);
		error_ = S("no path: start " + std::string(sa ? "snaps" : "has no standing place") + ", goal " +
				   (sb ? "snaps to " + std::to_string(b[0]) + "," + std::to_string(b[1]) + "," + std::to_string(b[2]) : std::string("has no standing place")) +
				   ", expanded " + std::to_string(nav_->last_expanded));
	}
	return out;
}

namespace {
// A traversal for the scripts; false when it leads nowhere.
bool link_told(const sw::game::NavGrid &g, const sw::game::NavLink &l, Dictionary &d) {
	std::array<int, 3> a{}, b{};
	if (!g.link_ends(l, a, b)) return false;
	auto v = [](const std::array<float, 3> &p) { return Vector3(p[0], p[1], p[2]); };
	PackedVector3Array way;
	for (auto &p : l.way) way.push_back(v(p));
	d["kind"] = l.kind;
	d["actor"] = l.actor;
	d["radius"] = l.radius;
	d["from"] = v(g.place(a));
	d["to"] = v(g.place(b));
	d["way"] = way;
	return true;
}
}  // namespace

Array SwStorage::nav_links() const {
	Array out;
	if (!nav_) return out;
	for (auto &l : nav_->links()) {
		Dictionary d;
		if (link_told(*nav_, l, d)) out.push_back(d);
	}
	return out;
}

Dictionary SwStorage::nav_round(Vector3 from, Vector3 goal, float step, float reach, float climb, float level, int64_t places, float radius, PackedFloat32Array bodies) {
	Dictionary out;
	out["path"] = PackedVector3Array();
	out["places"] = int64_t(0);
	std::shared_ptr<const sw::game::NavGrid> grid;
	{
		std::lock_guard<std::mutex> lock(nav_next_lock_);
		grid = nav_;
	}
	if (!grid || !(step > 0)) return out;
	const float *b = bodies.ptr();
	const int64_t many = bodies.size() / 13;
	auto free = [&](const Vector3 &p) {
		for (int64_t i = 0; i < many; ++i) {
			const float *a = b + i * 13;
			const float dx = float(p.x) - a[0], dy = float(p.y) - a[1], r = a[3] + radius;
			if (std::abs(float(p.z) - a[2]) > 2.0f || std::abs(dx) > r + 1 || std::abs(dy) > r + 1) continue;
			if (a[4] == 0) {
				if (dx * dx + dy * dy < r * r) return false;
				continue;
			}
			const float ex = float(p.x) - a[5], ey = float(p.y) - a[6];
			const float ox = std::abs(ex * a[7] + ey * a[8]) - a[11], oy = std::abs(ex * a[9] + ey * a[10]) - a[12];
			const float gx = std::max(ox, 0.0f), gy = std::max(oy, 0.0f);
			if (gx * gx + gy * gy < radius * radius) return false;   // (inside: 0)
		}
		return true;
	};
	auto looked_for = [&](const Vector3 &p, const Vector3 &q) {
		sw::game::NavGrid::Found found;
		auto way = grid->smooth(grid->find_path({float(p.x), float(p.y), float(p.z)}, {float(q.x), float(q.y), float(q.z)}, size_t(std::min<int64_t>(places, 200)), 0.0f, &found, nullptr), nullptr);
		if (way.size() < 2 || std::abs(way[0][2] - float(p.z)) > 1.0f) return false;   // (hero_way.gd START_RISE)
		float l = 0;
		for (size_t i = 1; i < way.size(); ++i)
			l += std::sqrt((way[i][0] - way[i - 1][0]) * (way[i][0] - way[i - 1][0]) + (way[i][1] - way[i - 1][1]) * (way[i][1] - way[i - 1][1]) +
						   (way[i][2] - way[i - 1][2]) * (way[i][2] - way[i - 1][2]));
		return l <= float(p.distance_to(q)) * 3.0f + 1.5f;
	};
	// Across a corner a path steps only where both columns beside it have a place at about its height (NavGrid::find_path).
	auto across = [&](const std::array<int, 3> &a, const std::array<int, 3> &z) {
		auto stands = [&](int x, int y) {
			return grid->standable(x, y, a[2] - 1) || grid->standable(x, y, a[2]) || grid->standable(x, y, a[2] + 1);
		};
		if (std::abs(a[0] - z[0]) != 1 || std::abs(a[1] - z[1]) != 1 || std::abs(a[2] - z[2]) > 1) return false;
		for (int k = a[2] - 1; k < z[2]; ++k)   // (a path goes to the lowest place of the column)
			if (grid->standable(z[0], z[1], k)) return false;
		return stands(z[0], a[1]) && stands(a[0], z[1]);
	};
	// Each pair of the grid's places is asked about once. Side by side with a step between them: that is the way. Else it is
	// looked for, among as few places as a way short enough can need: 200 (at most some 4 m of it, 8 places of 0.5 m, ours).
	std::map<std::array<int, 6>, bool> told;
	auto short_way = [&](const Vector3 &p, const Vector3 &q) {
		std::array<int, 3> a, z;
		if (!grid->snap({float(p.x), float(p.y), float(p.z)}, a, 0) || !grid->snap({float(q.x), float(q.y), float(q.z)}, z, 0)) return false;
		if (std::abs(a[0] - z[0]) + std::abs(a[1] - z[1]) <= 1 && grid->steps(a[0], a[1], a[2], z[0], z[1], z[2])) return true;
		if (across(a, z)) return true;
		auto known = told.emplace(std::array<int, 6>{a[0], a[1], a[2], z[0], z[1], z[2]}, false);
		if (!known.second) return known.first->second;
		return known.first->second = looked_for(p, q);
	};
	struct Place { Vector3 at; std::pair<int, int> came; float cost; bool done; };
	std::map<std::pair<int, int>, Place> seen;
	typedef std::pair<float, std::pair<int, int>> Next;
	std::priority_queue<Next, std::vector<Next>, std::greater<Next>> open;
	const std::pair<int, int> here{0, 0};
	seen[here] = {from, here, 0.0f, false};
	open.push({float(from.distance_to(goal)), here});
	while (!open.empty()) {
		const auto c = open.top().second;
		open.pop();
		Place &now = seen[c];
		if (now.done) continue;
		now.done = true;
		const Vector3 p = now.at;
		const float cost = now.cost;
		if (std::hypot(float(goal.x - p.x), float(goal.y - p.y)) <= step && std::abs(float(goal.z - p.z)) <= climb) {
			PackedVector3Array way;
			for (auto k = c; k != here; k = seen[k].came) way.push_back(seen[k].at);
			way.reverse();
			if (way.is_empty()) way.push_back(from);
			out["path"] = way;
			break;
		}
		for (int x = -1; x <= 1; ++x)
			for (int y = -1; y <= 1; ++y) {
				const std::pair<int, int> n{c.first + x, c.second + y};
				if ((!x && !y) || std::hypot(float(n.first), float(n.second)) * step > reach) continue;
				const float l = cost + std::hypot(float(x), float(y)) * step;
				auto old = seen.find(n);
				if (old != seen.end() && (old->second.done || old->second.cost <= l)) continue;
				std::array<int, 3> s;
				if (!grid->snap({float(from.x) + n.first * step, float(from.y) + n.second * step, float(p.z) + 0.25f}, s, 0)) continue;
				const Vector3 q(from.x + n.first * step, from.y + n.second * step, float(s[2]) * sw::game::NavGrid::STEP);
				const float rise = std::abs(float(q.z - p.z));
				if (rise > climb || !free(q) || (rise >= level && !short_way(p, q))) continue;
				seen[n] = {q, c, l, false};
				open.push({l + std::hypot(float(goal.x - q.x), float(goal.y - q.y)), n});
			}
	}
	out["places"] = int64_t(seen.size());
	return out;
}
Dictionary SwStorage::nav_search(Vector3 from, Vector3 to, float near_by, bool links, int64_t most) {
	Dictionary out;
	PackedVector3Array way;
	Array crossings;
	sw::game::NavGrid::Found found;
	String why;
	std::shared_ptr<const sw::game::NavGrid> grid;
	{
		std::lock_guard<std::mutex> lock(nav_next_lock_);
		grid = nav_;
	}
	if (!grid || !grid->stands_all()) {
		why = "no navigation grid (nav_build first)";
	} else {
		const std::array<float, 3> a{float(from.x), float(from.y), float(from.z)}, b{float(to.x), float(to.y), float(to.z)};
		std::vector<sw::game::NavGrid::Crossing> over;
		for (auto &p : grid->smooth(grid->find_path(a, b, most > 0 ? size_t(most) : 2000000, near_by, &found, links ? &over : nullptr), &over))
			way.push_back(Vector3(p[0], p[1], p[2]));
		for (auto &c : over) {
			Dictionary d;
			if (!link_told(*grid, grid->links()[c.link], d)) continue;
			d["at"] = int64_t(c.at);
			crossings.push_back(d);
		}
		if (way.is_empty()) {
			std::array<int, 3> c{};
			why = S(std::string("no path: start ") + (grid->snap(a, c) ? "snaps" : "has no standing place") + ", goal " +
					(grid->snap(b, c) ? "snaps" : "has no standing place") + ", expanded " + std::to_string(found.expanded));
		}
	}
	out["path"] = way;
	out["expanded"] = int64_t(found.expanded);
	out["reached"] = found.reached;
	out["cut"] = found.cut;
	out["error"] = why;
	out["crossings"] = crossings;
	return out;
}
// The way that crosses the fewest of the columns the minimap's mask closes, each step on one `dark` steps dearer:
// {path (a point a step), dark: the middles of those it crosses}.
Dictionary SwStorage::nav_dark(Vector3 from, Vector3 to, float near_by, float dark) {
	Dictionary out;
	PackedVector3Array way, crossed;
	std::shared_ptr<const sw::game::NavGrid> grid;
	{
		std::lock_guard<std::mutex> lock(nav_next_lock_);
		grid = nav_;
	}
	if (grid && grid->stands_all()) {
		sw::game::NavGrid::Found found;
		std::vector<sw::game::NavGrid::Crossing> over;
		const auto path = grid->find_path({float(from.x), float(from.y), float(from.z)}, {float(to.x), float(to.y), float(to.z)}, 4000000, near_by, &found, &over, dark);
		for (auto &p : path) way.push_back(Vector3(p[0], p[1], p[2]));
		const float st = sw::game::NavGrid::STEP;
		for (auto &c : grid->dark_of(path)) crossed.push_back(Vector3((float(c[0]) + 0.5f) * st, (float(c[1]) + 0.5f) * st, 0));
	}
	out["path"] = way;
	out["dark"] = crossed;
	return out;
}

// W6s6: from the next build on the mask closes nothing within `radius` of these places, until nav_build lays another ground.
void SwStorage::nav_yield(const PackedVector3Array &places, float radius) {
	std::vector<std::array<float, 2>> at;
	for (int64_t i = 0; i < places.size(); ++i) at.push_back({float(places[i].x), float(places[i].y)});
	std::lock_guard<std::mutex> lock(nav_next_lock_);
	nav_yields_.emplace_back(std::move(at), radius);
}

void SwStorage::nav_yielded(sw::game::NavGrid &g) {
	std::vector<std::pair<std::vector<std::array<float, 2>>, float>> all;
	{
		std::lock_guard<std::mutex> lock(nav_next_lock_);
		all = nav_yields_;
	}
	for (auto &y : all) g.open_round(y.first, y.second);
}

PackedVector3Array SwStorage::nav_straight(Vector3 from, Vector3 to) {
	PackedVector3Array out;
	if (!nav_) return out;
	for (auto &p : nav_->straight({float(from.x), float(from.y), float(from.z)}, {float(to.x), float(to.y), float(to.z)}))
		out.push_back(Vector3(p[0], p[1], p[2]));
	return out;
}
Array SwStorage::nav_last() const {
	Array out;
	out.push_back(nav_ ? int64_t(nav_->last_expanded) : int64_t(0));
	out.push_back(nav_ && nav_->last_reached);
	return out;
}

Variant SwStorage::nav_ground(Vector3 p) {
	float z = 0;
	if (!nav_ || !nav_->ground_at({float(p.x), float(p.y), float(p.z)}, z)) return Variant();
	return z;
}

Variant SwStorage::nav_floor(Vector3 p, int reach) {
	std::array<int, 3> c;
	if (!nav_ || !nav_->snap({float(p.x), float(p.y), float(p.z)}, c, reach)) return Variant();
	const float S5 = sw::game::NavGrid::STEP;
	return Vector3((float(c[0]) + 0.5f) * S5, (float(c[1]) + 0.5f) * S5, float(c[2]) * S5);
}

Variant SwStorage::nav_stand(Vector3 p, int reach) {
	std::array<int, 3> c;
	if (!nav_ || !nav_->settle({float(p.x), float(p.y), float(p.z)}, c, reach)) return Variant();
	const float S5 = sw::game::NavGrid::STEP;
	return Vector3((float(c[0]) + 0.5f) * S5, (float(c[1]) + 0.5f) * S5, float(c[2]) * S5);
}

PackedVector3Array SwStorage::find_path_chunks(Array chunks, Vector3 from, Vector3 to) {
	PackedVector3Array out;
	if (nav_build(chunks) == 0) return out;
	String info = error_;
	out = nav_path(from, to);
	error_ = info + (out.is_empty() ? ", no path" : "");
	return out;
}

Dictionary SwStorage::particle(int id) {
	Dictionary d;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return d;
	}
	try {
		auto p = sw::game::load_particle(*s, *defs_, id);
		d["id"] = p.id;
		d["material"] = p.material;
		d["appearance"] = p.appearance;
		d["actor"] = p.actor;
		d["duration"] = p.duration;
		d["spawn_rate"] = p.spawn_rate;
		d["count"] = p.count;
		d["lifetime"] = p.lifetime;
		d["scale_min"] = p.scale_min;
		d["scale_max"] = p.scale_max;
		d["scale_start"] = p.scale_start;
		d["scale_end"] = p.scale_end;
		d["alpha"] = p.alpha;
		d["intensity"] = p.intensity;
		d["color"] = Color(p.color[0], p.color[1], p.color[2], p.color[3]);
		d["velocity"] = Vector3(p.velocity[0], p.velocity[1], p.velocity[2]);
		d["velocity_spread"] = Vector3(p.velocity_spread[0], p.velocity_spread[1], p.velocity_spread[2]);
		d["system_scale"] = p.system_scale;
		d["emitter_cone"] = p.emitter_cone;
		d["noise"] = p.noise;
		d["aspect"] = Vector2(p.aspect[0], p.aspect[1]);
		d["emitter"] = S(p.emitter);
		d["emitter_radius"] = p.emitter_radius;
		d["emitter_height"] = p.emitter_height;
		d["frames_x"] = p.frames_x;
		d["frames_y"] = p.frames_y;
		d["frames"] = p.frames;
		float tint[3] = {p.color[0], p.color[1], p.color[2]};
		// cGrad shaders: the colour texture is a gradient, looked up by the mask's value (a fire's
		// hot core and cooler edge); its middle row, 256 steps. Without a mask: its mean, as before.
		std::vector<std::array<float, 3>> grad;
		if (p.color_texture > 0)
			if (auto g = sw::game::texture_rgba(*s, *defs_, p.color_texture); g && !g->rgba.empty()) {
				double sum[3] = {0, 0, 0};
				size_t n = g->rgba.size() / 4;
				for (size_t i = 0; i < n; ++i)
					for (int k = 0; k < 3; ++k) sum[k] += g->rgba[i * 4 + size_t(k)];
				for (int k = 0; k < 3; ++k) tint[k] = float(sum[k] / double(n) / 255.0);
				if (p.mask_texture > 0 && g->width > 1) {
					size_t row = size_t(g->height / 2) * size_t(g->width);
					grad.resize(256);
					for (int v = 0; v < 256; ++v) {
						size_t x = std::min(size_t(g->width) - 1, size_t(v) * size_t(g->width) / 256);
						for (int k = 0; k < 3; ++k) grad[size_t(v)][size_t(k)] = g->rgba[(row + x) * 4 + size_t(k)] / 255.0f;
					}
				}
			}
		int32_t shape = p.mask_texture > 0 ? p.mask_texture : p.color_texture;
		if (shape > 0)
			if (auto m = sw::game::texture_rgba(*s, *defs_, shape); m && !m->rgba.empty()) {
				PackedByteArray px;
				px.resize(int64_t(m->rgba.size()));
				uint8_t *o = px.ptrw();
				std::vector<std::pair<sw::game::RgbaImage, float>> layers;
				for (auto &al : p.alpha_layers)
					if (auto li = sw::game::texture_rgba(*s, *defs_, al.first); li && !li->rgba.empty()) layers.push_back({std::move(*li), al.second});
				for (size_t i = 0; i < m->rgba.size() / 4; ++i) {
					uint8_t a = p.mask_texture > 0 ? m->rgba[i * 4] : m->rgba[i * 4 + 3];
					if (!layers.empty()) {
						float fa = a / 255.0f;
						size_t x = i % m->width, y = i / m->width;
						for (auto &l : layers) {
							// the layer's red channel at this pixel's UV times its U scale (wrapping)
							size_t lx = size_t(double(x) / m->width * l.second * l.first.width) % l.first.width;
							size_t ly = size_t(double(y) / m->height * l.second * l.first.height) % l.first.height;
							fa *= l.first.rgba[(ly * l.first.width + lx) * 4] / 255.0f;
						}
						a = uint8_t(std::clamp(fa * 255.0f, 0.0f, 255.0f));
					}
					const float *c = grad.empty() ? tint : grad[a].data();
					for (int k = 0; k < 3; ++k) o[i * 4 + size_t(k)] = uint8_t(std::min(255.0f, c[k] * 255.0f));
					o[i * 4 + 3] = a;
				}
				d["sprite"] = Image::create_from_data(int(m->width), int(m->height), false, Image::FORMAT_RGBA8, px);
			}
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return d;
}

Ref<Image> SwStorage::material_color(int material) {
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return Ref<Image>();
	}
	try {
		auto d = sw::game::draw_material(*s, *defs_, material, true);
		if (d.color.rgba.empty()) return Ref<Image>();
		PackedByteArray px;
		px.resize(int64_t(d.color.rgba.size()));
		std::memcpy(px.ptrw(), d.color.rgba.data(), d.color.rgba.size());
		return Image::create_from_data(int(d.color.width), int(d.color.height), false, Image::FORMAT_RGBA8, px);
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return Ref<Image>();
}

Array SwStorage::model_animations(int id) {
	Array out;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return out;
	}
	try {
		if (!anim_index_) anim_index_ = std::make_unique<std::map<int32_t, std::vector<int32_t>>>(sw::game::animation_index(*s, *defs_));
		auto it = anim_index_->find(id);
		if (it == anim_index_->end()) return out;
		std::vector<std::pair<std::string, int32_t>> named;
		for (int32_t a : it->second) {
			auto e = s->toc().by_id(a);
			named.push_back({e ? e->name : std::string(), a});
		}
		std::sort(named.begin(), named.end());
		for (auto &n : named) {
			Dictionary d;
			d["id"] = n.second;
			d["name"] = S(n.first);
			out.push_back(d);
		}
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return out;
}

std::shared_ptr<const sw::game::Appearance> SwStorage::clip_appearance(int id) {
	std::lock_guard<std::mutex> lock(clip_appearance_lock_);
	if (!clip_appearance_ || clip_appearance_->id != id) {
		clip_appearance_.reset();
		sw::Bytes payload;
		clip_appearance_ = std::make_shared<const sw::game::Appearance>(sw::game::load_appearance(*sno(), *defs_, id, payload));
	}
	return clip_appearance_;
}

Dictionary SwStorage::animation_clip(int id, int appearance, int permutation) {
	Dictionary d;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return d;
	}
	try {
		auto held = clip_appearance(appearance);
		const sw::game::Appearance &app = *held;
		auto anim = sw::game::load_animation(*s, *defs_, id);
		auto clip = sw::game::make_clip(anim, size_t(std::max(0, permutation)), app);
		d["name"] = S(clip.name);
		d["sno"] = id;
		d["fps"] = clip.fps;
		d["loop"] = clip.loop;
		d["blend"] = clip.blend;
		d["blend_out"] = clip.blend_out;
		d["keys"] = int64_t(clip.times.size());
		d["length"] = clip.times.empty() ? 0.0 : double(clip.times.back());
		d["permutations"] = int64_t(anim.permutations.size());
		// S8 M2: wvAvgVel (clips play in place; this is how fast the actor moves); M4: root motion
		d["velocity"] = Vector3(clip.velocity[0], clip.velocity[1], clip.velocity[2]);
		PackedVector3Array ro;
		for (auto &o : clip.root_offset) ro.push_back(Vector3(o[0], o[1], o[2]));
		d["root_offset"] = ro;
		PackedFloat32Array fy;
		for (float y : clip.facing_yaw) fy.push_back(y);
		d["facing_yaw"] = fy;
		PackedFloat32Array fv;   // a camera rig's clip: the field of view by key
		for (float v : clip.fov) fv.push_back(v);
		d["fov"] = fv;
		auto floats = [](const std::vector<float> &v) {
			PackedFloat32Array a;
			a.resize(int64_t(v.size()));
			if (!v.empty()) std::memcpy(a.ptrw(), v.data(), v.size() * sizeof(float));
			return a;
		};
		Array tracks;
		for (auto &t : clip.tracks) {
			Dictionary td;
			td["bone"] = S(sw::game::bone_name(app.bones[size_t(t.bone)], size_t(t.bone)));
			td["rotation"] = floats(t.rotation);
			td["translation"] = floats(t.translation);
			td["scale"] = floats(t.scale);
			tracks.push_back(td);
		}
		d["tracks"] = tracks;
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return d;
}

bool SwStorage::vat_moves(int appearance) {
	auto s = sno();
	if (!s || !defs_) return false;
	try {
		auto rec = s->record(appearance);
		if (!rec) return false;
		sw::game::RecordReader rr(*defs_);
		return sw::game::has_vat(*s, *defs_, sw::game::Appearance::from_record(appearance, "", rr.read_record(*rec, s->record_format_hash(appearance))));
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return false;
}

bool SwStorage::has_mark_or_ground(int appearance) {
	auto s = sno();
	if (!s || !defs_) return false;
	try {
		auto rec = s->record(appearance);
		if (!rec) return false;
		sw::game::RecordReader rr(*defs_);
		return sw::game::has_mark_or_ground(*s, *defs_, sw::game::Appearance::from_record(appearance, "", rr.read_record(*rec, s->record_format_hash(appearance))));
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return false;
}

bool SwStorage::has_faded_surface(int appearance) {
	auto s = sno();
	if (!s || !defs_) return false;
	try {
		return sw::game::has_faded_surface(*s, *defs_, appearance);
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return false;
}

bool SwStorage::has_named_glow(int appearance) {
	auto s = sno();
	if (!s || !defs_) return false;
	try {
		return sw::game::has_named_glow(*s, *defs_, appearance);
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return false;
}

bool SwStorage::has_day_glow(int appearance) {
	auto s = sno();
	if (!s || !defs_) return false;
	try {
		return sw::game::has_day_glow(*s, *defs_, appearance);
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return false;
}

// A7c: the look with the variant in it, for model_glb, where an actor of that eVariantType has materials of its own; else the look.
int SwStorage::worn_look(int appearance, int look, int variant) {
	if (variant <= 0 || look < 0) return look;
	try {
		if (auto s = sno()) return int(sw::game::worn_look(*s, *defs_, appearance, size_t(look), size_t(variant)));
	} catch (const std::exception &) {
	}
	return look;
}

bool SwStorage::has_shader_look(int appearance) {
	auto s = sno();
	if (!s || !defs_) return false;
	try {
		return sw::game::has_shader_look(*s, *defs_, appearance);
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return false;
}

Dictionary SwStorage::vat_tracks(int appearance, int look, float fps, int keys) {
	Dictionary d;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return d;
	}
	try {
		auto held = clip_appearance(appearance);
		auto m = sw::game::vat_motion(*s, *defs_, *held, size_t(std::max(0, look)), fps, size_t(std::max(0, keys)));
		if (m.tracks.empty() && m.shapes.empty()) return d;
		Array tracks;
		for (auto &t : m.tracks) {
			Dictionary td;
			PackedFloat32Array r, p;
			r.resize(int64_t(t.rotation.size()));
			std::memcpy(r.ptrw(), t.rotation.data(), t.rotation.size() * sizeof(float));
			p.resize(int64_t(t.translation.size()));
			std::memcpy(p.ptrw(), t.translation.data(), t.translation.size() * sizeof(float));
			td["bone"] = S(t.bone);
			td["rotation"] = r;
			td["translation"] = p;
			td["scale"] = PackedFloat32Array();
			tracks.push_back(td);
		}
		for (auto &t : m.shapes) {
			Dictionary td;
			PackedFloat32Array at, w;
			for (float v : t.times) at.push_back(v);
			for (float v : t.weights) w.push_back(v);
			td["shape"] = S(t.shape);
			td["times"] = at;
			td["weights"] = w;
			tracks.push_back(td);
		}
		d["tracks"] = tracks;
		d["keys"] = int64_t(m.keys);
		d["pieces"] = int64_t(m.pieces);
		PackedFloat32Array speed;
		for (float v : m.speed) speed.push_back(v);
		d["speed"] = speed;
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return d;
}

PackedByteArray SwStorage::sound_ogg(int sound) {
	PackedByteArray out;
	auto s = sno();
	if (!s || !defs_) {
		error_ = "open a game folder and load definitions first";
		return out;
	}
	try {
		sw::game::RecordReader rr(*defs_);
		auto read = [&](int id) -> std::optional<sw::json::Value> {
			auto rec = id > 0 ? s->record(id) : std::nullopt;
			if (!rec) return std::nullopt;
			return rr.read_record(*rec, s->record_format_hash(id));
		};
		auto sno_of = [](const sw::json::Value &v) -> int32_t {
			if (auto n = v.find("sno")) return int32_t(n->as_int(-1));
			return int32_t(v.as_int(-1));
		};
		// SoundDefinition (group 40) -> snoSoundBankMedia (the media bank with the .wem)
		auto sd = read(sound);
		// The full (streamed) .wem lives in the metadata bank's child files; try that first.
		auto meta = sd ? sd->find("snoSoundBankMetaData") : nullptr;
		int meta_sno = meta ? sno_of(*meta) : -1;
		// (a sound with no streamed file, a footstep, has only the media bank: read() would throw)
		if (meta_sno > 0 && s->storage().exists(sw::game::SnoStore::child_path(meta_sno, 0))) {
			std::string cerr;
			auto child = s->storage().read(sw::game::SnoStore::child_path(meta_sno, 0));
			if (!child.empty()) {
				auto ogg = sw::game::wem_to_ogg_default(child.data(), child.size(), cerr);
				if (!ogg.empty()) {
					out.resize(ogg.size());
					if (ogg.size()) memcpy(out.ptrw(), ogg.data(), ogg.size());
					return out;
				}
			}
		}
		auto media = sd ? sd->find("snoSoundBankMedia") : nullptr;
		int media_sno = media ? sno_of(*media) : -1;
		if (media_sno <= 0) { error_ = "sound has no media bank"; return out; }
		// The media bank's payload holds the .bnk at ptWWiseBank.external_offset/size.
		auto pl = s->try_read(sw::game::Part::Payload, media_sno);
		if (!pl) { error_ = "no payload for media bank"; return out; }
		auto bank = read(media_sno);
		auto pc = bank ? bank->find("ptContent") : nullptr;
		if (!pc || !pc->is_array() || pc->items.empty()) { error_ = "bank has no ptContent"; return out; }
		auto wb = pc->items[0].find("ptWWiseBank");
		if (!wb) { error_ = "bank has no ptWWiseBank"; return out; }
		auto eo = wb->find("external_offset"), es = wb->find("external_size");
		int ext_off = eo ? int(eo->as_int(0)) : 0;
		int ext_size = es ? int(es->as_int(0)) : 0;
		if (ext_off < 0 || ext_size <= 0 || ext_off + ext_size > int(pl->size())) { error_ = "bank external out of range"; return out; }
		// The .bnk -> the first .wem -> Ogg Vorbis.
		std::string err;
		auto wem = sw::game::bank_first_wem(pl->data() + ext_off, ext_size, err);
		if (wem.empty()) { error_ = S(err); return out; }
		auto ogg = sw::game::wem_to_ogg_default(wem.data(), wem.size(), err);
		if (ogg.empty()) { error_ = S(err); return out; }
		out.resize(ogg.size());
		if (ogg.size()) memcpy(out.ptrw(), ogg.data(), ogg.size());
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return out;
}

// The short sounds inside a media bank (SoundDefinition.snoSoundBankMedia), by their media ids: an Ogg for each, empty
// for one that the bank does not hold. The bank is read once for all of them.
Array SwStorage::media_oggs(int bank, const PackedInt64Array &media) {
	Array out;
	for (int i = 0; i < media.size(); ++i) out.push_back(PackedByteArray());
	auto s = sno();
	if (!s || !defs_) { error_ = "open a game folder and load definitions first"; return out; }
	try {
		auto rec = s->record(bank);
		auto pl = rec ? s->try_read(sw::game::Part::Payload, bank) : std::nullopt;
		if (!pl) { error_ = "no payload for media bank"; return out; }
		sw::game::RecordReader rr(*defs_);
		auto r = rr.read_record(*rec, s->record_format_hash(bank));
		auto pc = r.find("ptContent");
		auto wb = pc && pc->is_array() && !pc->items.empty() ? pc->items[0].find("ptWWiseBank") : nullptr;
		auto eo = wb ? wb->find("external_offset") : nullptr, es = wb ? wb->find("external_size") : nullptr;
		int64_t off = eo ? eo->as_int(0) : 0, size = es ? es->as_int(0) : 0;
		if (off < 0 || size <= 0 || off + size > int64_t(pl->size())) { error_ = "bank external out of range"; return out; }
		for (int i = 0; i < media.size(); ++i) {
			std::string err;
			auto wem = sw::game::bank_first_wem(pl->data() + off, size_t(size), err, uint32_t(media[i]));
			auto ogg = wem.empty() ? std::vector<uint8_t>() : sw::game::wem_to_ogg_default(wem.data(), wem.size(), err);
			if (ogg.empty()) { error_ = S(err); continue; }
			PackedByteArray one;
			one.resize(ogg.size());
			memcpy(one.ptrw(), ogg.data(), ogg.size());
			out[i] = one;
		}
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return out;
}

PackedByteArray SwStorage::speech_ogg(int bank, int index) {
	PackedByteArray out;
	auto s = sno();
	if (!s) { error_ = "open a game folder first"; return out; }
	try {
		std::string path = "plpl_speech/child/" + std::to_string(bank) + "-" + std::to_string(index);
		auto child = s->storage().read(path);
		if (child.empty()) { error_ = S("no file " + path); return out; }
		std::string err;
		auto ogg = sw::game::wem_to_ogg_default(child.data(), child.size(), err);
		if (ogg.empty()) { error_ = S(err); return out; }
		out.resize(ogg.size());
		if (ogg.size()) memcpy(out.ptrw(), ogg.data(), ogg.size());
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return out;
}

Dictionary SwStorage::mix_ogg(const PackedByteArray &ogg) const {
	Dictionary out;
	sw::game::StereoPcm pcm;
	std::string err;
	if (!sw::game::vorbis_to_stereo(ogg.ptr(), size_t(ogg.size()), pcm, err)) { out["error"] = S(err); return out; }
	PackedByteArray data;
	data.resize(int64_t(pcm.samples.size() * 2));
	if (!pcm.samples.empty()) memcpy(data.ptrw(), pcm.samples.data(), pcm.samples.size() * 2);
	out["rate"] = pcm.rate;
	out["channels"] = pcm.channels;
	out["data"] = data;
	return out;
}

// One streamed file of a metadata bank as Ogg: base/child/<bank>-<index>, where index is the place of the
// sound in WwiseMetaDataSoundBank.ptStreamedSounds (the caller picks it: viewer/wwise_music.gd).
PackedByteArray SwStorage::bank_file_ogg(int bank, int index) {
	PackedByteArray out;
	auto s = sno();
	if (!s) { error_ = "open a game folder first"; return out; }
	try {
		std::string path = sw::game::SnoStore::child_path(bank, index);
		if (!s->storage().exists(path)) { error_ = S("no file " + path); return out; }
		auto child = s->storage().read(path);
		if (child.empty()) { error_ = S("no file " + path); return out; }
		std::string err;
		auto ogg = sw::game::wem_to_ogg_default(child.data(), child.size(), err);
		if (ogg.empty()) { error_ = S(err); return out; }
		out.resize(ogg.size());
		if (ogg.size()) memcpy(out.ptrw(), ogg.data(), ogg.size());
	} catch (const std::exception &e) {
		error_ = S(e.what());
	}
	return out;
}

void SwStorage::_bind_methods() {
	ClassDB::bind_method(D_METHOD("open", "dir"), &SwStorage::open);
	ClassDB::bind_method(D_METHOD("add_overlay", "dir"), &SwStorage::add_overlay);
	ClassDB::bind_method(D_METHOD("set_patches", "files"), &SwStorage::set_patches);
	ClassDB::bind_method(D_METHOD("patched_groups"), &SwStorage::patched_groups);
	ClassDB::bind_method(D_METHOD("is_open"), &SwStorage::is_open);
	ClassDB::bind_method(D_METHOD("get_error"), &SwStorage::get_error);
	ClassDB::bind_method(D_METHOD("info"), &SwStorage::info);
	ClassDB::bind_method(D_METHOD("file_index", "samples"), &SwStorage::file_index);
	ClassDB::bind_method(D_METHOD("attribute_strings", "path"), &SwStorage::attribute_strings);
	ClassDB::bind_method(D_METHOD("file_count"), &SwStorage::file_count);
	ClassDB::bind_method(D_METHOD("list", "prefix", "limit"), &SwStorage::list);
	ClassDB::bind_method(D_METHOD("has", "path"), &SwStorage::has);
	ClassDB::bind_method(D_METHOD("read", "path"), &SwStorage::read);
	ClassDB::bind_method(D_METHOD("payload", "id"), &SwStorage::payload);
	ClassDB::bind_method(D_METHOD("toc_groups"), &SwStorage::toc_groups);
	ClassDB::bind_method(D_METHOD("toc_entries", "group"), &SwStorage::toc_entries);
	ClassDB::bind_method(D_METHOD("records_asked"), &SwStorage::records_asked);
	ClassDB::bind_method(D_METHOD("sno_info", "id"), &SwStorage::sno_info);
	ClassDB::bind_method(D_METHOD("sno_name", "id"), &SwStorage::sno_name);
	ClassDB::bind_method(D_METHOD("load_definitions", "path"), &SwStorage::load_definitions);
	ClassDB::bind_method(D_METHOD("set_locale", "locale"), &SwStorage::set_locale);
	ClassDB::bind_method(D_METHOD("record_json", "id"), &SwStorage::record_json);
	ClassDB::bind_method(D_METHOD("record", "id"), &SwStorage::record);
	ClassDB::bind_method(D_METHOD("shader_defaults", "shader_map"), &SwStorage::shader_defaults);
	ClassDB::bind_method(D_METHOD("record_json_whole", "id"), &SwStorage::record_json_whole);
	ClassDB::bind_method(D_METHOD("model_glb", "id", "lod", "look", "pbr"), &SwStorage::model_glb, DEFVAL(0), DEFVAL(0), DEFVAL(true));
	ClassDB::bind_method(D_METHOD("form_glb", "id", "lod", "form"), &SwStorage::form_glb);
	ClassDB::bind_method(D_METHOD("model_info", "id"), &SwStorage::model_info);
	ClassDB::bind_method(D_METHOD("model_animations", "id"), &SwStorage::model_animations);
	ClassDB::bind_method(D_METHOD("model_actors", "id"), &SwStorage::model_actors);
	ClassDB::bind_method(D_METHOD("item_look", "item"), &SwStorage::item_look);
	ClassDB::bind_method(D_METHOD("mount_gear"), &SwStorage::mount_gear);
	ClassDB::bind_method(D_METHOD("rider_anims", "actor", "mount_type"), &SwStorage::rider_anims);
	ClassDB::bind_method(D_METHOD("npc", "actor", "look", "components"), &SwStorage::npc, DEFVAL(0), DEFVAL(PackedInt64Array()));
	ClassDB::bind_method(D_METHOD("scene_layout", "id"), &SwStorage::scene_layout);
	ClassDB::bind_method(D_METHOD("scene_layout_step", "id", "ms"), &SwStorage::scene_layout_step);
	ClassDB::bind_method(D_METHOD("marker_sets_layout", "marker_sets"), &SwStorage::marker_sets_layout);
	ClassDB::bind_method(D_METHOD("material_color", "material"), &SwStorage::material_color);
	ClassDB::bind_method(D_METHOD("particle", "id"), &SwStorage::particle);
	ClassDB::bind_method(D_METHOD("collision", "appearance"), &SwStorage::collision);
	ClassDB::bind_method(D_METHOD("navigation", "scene"), &SwStorage::navigation);
	ClassDB::bind_method(D_METHOD("find_path", "scene", "from", "to"), &SwStorage::find_path);
	ClassDB::bind_method(D_METHOD("actor_animations", "actor"), &SwStorage::actor_animations);
	ClassDB::bind_method(D_METHOD("sound_ogg", "sound"), &SwStorage::sound_ogg);
	ClassDB::bind_method(D_METHOD("media_oggs", "bank", "media"), &SwStorage::media_oggs);
	ClassDB::bind_method(D_METHOD("speech_ogg", "bank", "index"), &SwStorage::speech_ogg);
	ClassDB::bind_method(D_METHOD("mix_ogg", "ogg"), &SwStorage::mix_ogg);
	ClassDB::bind_method(D_METHOD("bank_file_ogg", "bank", "index"), &SwStorage::bank_file_ogg);
	ClassDB::bind_method(D_METHOD("find_path_chunks", "chunks", "from", "to"), &SwStorage::find_path_chunks);
	ClassDB::bind_method(D_METHOD("nav_build", "chunks", "marker_sets", "in_group"), &SwStorage::nav_build, DEFVAL(PackedInt32Array()), DEFVAL(0));
	ClassDB::bind_method(D_METHOD("nav_path", "from", "to", "near_by"), &SwStorage::nav_path, DEFVAL(0.0f));
	ClassDB::bind_method(D_METHOD("nav_last"), &SwStorage::nav_last);
	ClassDB::bind_method(D_METHOD("nav_round", "from", "goal", "step", "reach", "climb", "level", "places", "radius", "bodies"), &SwStorage::nav_round);
	ClassDB::bind_method(D_METHOD("nav_search", "from", "to", "near_by", "links", "most"), &SwStorage::nav_search, DEFVAL(0.0f), DEFVAL(false), DEFVAL(0));
	ClassDB::bind_method(D_METHOD("nav_links"), &SwStorage::nav_links);
	ClassDB::bind_method(D_METHOD("nav_version"), &SwStorage::nav_version);
	ClassDB::bind_method(D_METHOD("nav_straight", "from", "to"), &SwStorage::nav_straight);
	ClassDB::bind_method(D_METHOD("nav_stale"), &SwStorage::nav_stale);
	ClassDB::bind_method(D_METHOD("beside"), &SwStorage::beside);
	ClassDB::bind_method(D_METHOD("nav_more_layers", "marker_sets"), &SwStorage::nav_more_layers);
	ClassDB::bind_method(D_METHOD("nav_begin", "chunks"), &SwStorage::nav_begin, DEFVAL(Array()));
	ClassDB::bind_method(D_METHOD("nav_let_go"), &SwStorage::nav_let_go);
	ClassDB::bind_method(D_METHOD("nav_step", "ms"), &SwStorage::nav_step);
	ClassDB::bind_method(D_METHOD("nav_fingerprint"), &SwStorage::nav_fingerprint);
	ClassDB::bind_method(D_METHOD("nav_swap"), &SwStorage::nav_swap);
	ClassDB::bind_method(D_METHOD("nav_as_whole"), &SwStorage::nav_as_whole);
	ClassDB::bind_method(D_METHOD("set_quest_progress", "progress"), &SwStorage::set_quest_progress);
	ClassDB::bind_method(D_METHOD("set_season", "name"), &SwStorage::set_season);
	ClassDB::bind_method(D_METHOD("condition_holds", "condition"), &SwStorage::condition_holds);
	ClassDB::bind_method(D_METHOD("open_conditions", "conditions"), &SwStorage::open_conditions);
	ClassDB::bind_method(D_METHOD("foe_watched", "marker_set", "marker"), &SwStorage::foe_watched);
	ClassDB::bind_method(D_METHOD("tile_mask", "mask", "w", "h", "size", "sides", "open_from"), &SwStorage::tile_mask);
	ClassDB::bind_method(D_METHOD("callback_watched", "quest", "callback"), &SwStorage::callback_watched);
	ClassDB::bind_method(D_METHOD("conditions_with", "conditions", "progress"), &SwStorage::conditions_with);
	ClassDB::bind_method(D_METHOD("nav_store_in", "folder"), &SwStorage::nav_store_in);
	ClassDB::bind_method(D_METHOD("nav_stored", "chunk"), &SwStorage::nav_stored);
	ClassDB::bind_method(D_METHOD("nav_store_one"), &SwStorage::nav_store_one);
	ClassDB::bind_method(D_METHOD("nav_store_told"), &SwStorage::nav_store_told);
	ClassDB::bind_method(D_METHOD("nav_store_trim", "most"), &SwStorage::nav_store_trim);
	ClassDB::bind_method(D_METHOD("nav_ground", "p"), &SwStorage::nav_ground);
	ClassDB::bind_method(D_METHOD("nav_floor", "p", "reach"), &SwStorage::nav_floor, DEFVAL(0));
	ClassDB::bind_method(D_METHOD("nav_stand", "p", "reach"), &SwStorage::nav_stand, DEFVAL(0));
	ClassDB::bind_method(D_METHOD("watch_reads", "report"), &SwStorage::watch_reads);
	ClassDB::bind_method(D_METHOD("dungeon_tiles", "id"), &SwStorage::dungeon_tiles);
	ClassDB::bind_method(D_METHOD("dungeon_plan_sets", "id"), &SwStorage::dungeon_plan_sets);
	ClassDB::bind_method(D_METHOD("dungeon_pool_sets", "id"), &SwStorage::dungeon_pool_sets);
	ClassDB::bind_method(D_METHOD("area_sets", "area"), &SwStorage::area_sets);
	ClassDB::bind_method(D_METHOD("renamed_layers"), &SwStorage::renamed_layers);
	ClassDB::bind_method(D_METHOD("layers_naming", "numbers"), &SwStorage::layers_naming);
	ClassDB::bind_method(D_METHOD("prefabs_naming", "sno", "layers"), &SwStorage::prefabs_naming, DEFVAL(false));
	ClassDB::bind_method(D_METHOD("nav_dark", "from", "to", "near_by", "dark"), &SwStorage::nav_dark);
	ClassDB::bind_method(D_METHOD("nav_yield", "places", "radius"), &SwStorage::nav_yield);
	ClassDB::bind_method(D_METHOD("nav_reach", "from", "to"), &SwStorage::nav_reach);
	ClassDB::bind_method(D_METHOD("nav_column", "at", "below", "above"), &SwStorage::nav_column);
	ClassDB::bind_method(D_METHOD("memory", "parts"), &SwStorage::memory, DEFVAL(false));
	ClassDB::bind_method(D_METHOD("set_server_lays", "text", "another"), &SwStorage::set_server_lays, DEFVAL(false));
	ClassDB::bind_method(D_METHOD("set_look_variants", "on"), &SwStorage::set_look_variants);
	ClassDB::bind_method(D_METHOD("set_layer_labels", "on", "labels", "variants", "extra"), &SwStorage::set_layer_labels, DEFVAL(Dictionary()), DEFVAL(Dictionary()));
	ClassDB::bind_method(D_METHOD("worker_reads", "on"), &SwStorage::worker_reads);
	ClassDB::bind_method(D_METHOD("foreign_reads"), &SwStorage::foreign_reads);
	ClassDB::bind_method(D_METHOD("world_layout", "id"), &SwStorage::world_layout);
	ClassDB::bind_method(D_METHOD("dungeon_layout", "id", "seed", "length", "perimeter", "mask_open", "rise_min", "must", "beside", "sets_apart", "people", "looks"), &SwStorage::dungeon_layout, DEFVAL(77), DEFVAL(2.0f), DEFVAL(PackedInt32Array()), DEFVAL(PackedInt32Array()), DEFVAL(true), DEFVAL(PackedFloat32Array()), DEFVAL(1));
	ClassDB::bind_method(D_METHOD("set_texture_max_size", "size"), &SwStorage::set_texture_max_size);
	ClassDB::bind_method(D_METHOD("set_hair_color", "id"), &SwStorage::set_hair_color);
	ClassDB::bind_method(D_METHOD("dyes"), &SwStorage::dyes);
	ClassDB::bind_method(D_METHOD("set_dye", "id"), &SwStorage::set_dye);
	ClassDB::bind_method(D_METHOD("wardrobe", "actor"), &SwStorage::wardrobe);
	ClassDB::bind_method(D_METHOD("set_hero_armour", "styles"), &SwStorage::set_hero_armour);
	ClassDB::bind_method(D_METHOD("wardrobe_gear", "actor"), &SwStorage::wardrobe_gear);
	ClassDB::bind_method(D_METHOD("wardrobe_pose", "actor", "main", "off"), &SwStorage::wardrobe_pose);
	ClassDB::bind_method(D_METHOD("set_hero_looks", "eye", "makeup", "marking", "marking_color"), &SwStorage::set_hero_looks);
	ClassDB::bind_method(D_METHOD("set_hero_style", "face", "hair", "armour", "beard", "jewelry"), &SwStorage::set_hero_style, DEFVAL(true),
						 DEFVAL(-1), DEFVAL(-1));
	ClassDB::bind_method(D_METHOD("hair_colors", "actor"), &SwStorage::hair_colors);
	ClassDB::bind_method(D_METHOD("skin_colors", "actor"), &SwStorage::skin_colors);
	ClassDB::bind_method(D_METHOD("set_person_skin", "tint"), &SwStorage::set_person_skin);
	ClassDB::bind_method(D_METHOD("set_person_hair", "colors"), &SwStorage::set_person_hair);
	ClassDB::bind_method(D_METHOD("colour_cube", "id", "side"), &SwStorage::colour_cube);
	ClassDB::bind_method(D_METHOD("set_skin_color", "actor", "index"), &SwStorage::set_skin_color);
	ClassDB::bind_method(D_METHOD("vat_moves", "appearance"), &SwStorage::vat_moves);
	ClassDB::bind_method(D_METHOD("has_mark_or_ground", "appearance"), &SwStorage::has_mark_or_ground);
	ClassDB::bind_method(D_METHOD("has_faded_surface", "appearance"), &SwStorage::has_faded_surface);
	ClassDB::bind_method(D_METHOD("has_named_glow", "appearance"), &SwStorage::has_named_glow);
	ClassDB::bind_method(D_METHOD("has_day_glow", "appearance"), &SwStorage::has_day_glow);
	ClassDB::bind_method(D_METHOD("worn_look", "appearance", "look", "variant"), &SwStorage::worn_look);
	ClassDB::bind_method(D_METHOD("has_shader_look", "appearance"), &SwStorage::has_shader_look);
	ClassDB::bind_method(D_METHOD("vat_tracks", "appearance", "look", "fps", "keys"), &SwStorage::vat_tracks);
	ClassDB::bind_method(D_METHOD("animation_clip", "id", "appearance", "permutation"), &SwStorage::animation_clip, DEFVAL(0));
	ClassDB::bind_method(D_METHOD("texts", "id"), &SwStorage::texts);
	ClassDB::bind_method(D_METHOD("text", "id", "label"), &SwStorage::text);
	ClassDB::bind_method(D_METHOD("balance_row_json", "name_or_gbid"), &SwStorage::balance_row_json);
	ClassDB::bind_method(D_METHOD("links", "id"), &SwStorage::links);
	ClassDB::bind_method(D_METHOD("balance_links", "id"), &SwStorage::balance_links);
	ClassDB::bind_method(D_METHOD("texture_image", "id", "level", "hdr"), &SwStorage::texture_image, DEFVAL(0), DEFVAL(false));
	ClassDB::bind_method(D_METHOD("texture_blocks", "id", "level", "mipmaps"), &SwStorage::texture_blocks, DEFVAL(0), DEFVAL(false));
}
