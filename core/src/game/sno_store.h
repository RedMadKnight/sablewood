// Game files by SNO id: base/meta/<id>, base/payload/<id> and the others (docs/03, P1-P3).
#pragma once

#include <atomic>
#include <memory>
#include <mutex>
#include <optional>
#include <unordered_map>

#include "../storage.h"
#include "patch.h"
#include "toc.h"

namespace sw::game {

enum class Part { Meta, Payload, PayLow, PayMed };
const char *part_folder(Part p);  // "meta", "payload", ...

class SnoStore {
public:
	explicit SnoStore(Storage &s);  // reads CoreTOC and the shared payload mapping

	Storage &storage() { return s_; }
	const CoreToc &toc() const { return toc_; }
	const SharedPayloads &shared() const { return shared_; }

	static std::string path(Part p, int32_t id);
	static std::string child_path(int32_t id, int sub);

	bool has(Part p, int32_t id) const { return s_.exists(path(p, id)); }
	Bytes read(Part p, int32_t id);  // payload parts fall back to the shared payload (P2)
	std::optional<Bytes> try_read(Part p, int32_t id);  // nullopt when missing

	// The record of a SNO without its 16-byte header: from base/meta/<id>, or else from a combined
	// meta file (S6) of the chosen locale or "global". nullopt when neither has it.
	// With the changes of set_patches made.
	std::optional<Bytes> record(int32_t id);
	// Which records have been asked for since the start (any thread): what of the game's files is in use.
	std::vector<int32_t> asked() const {
		std::vector<int32_t> ids;
		for (size_t i = 0; i < ASKED_MOST; ++i)
			if (asked_[i].load(std::memory_order_relaxed)) ids.push_back(int32_t(i));
		return ids;
	}
	// Changes of single fields, by SNO (docs/13_mods.md), made when a record is read; a changed
	// record is kept. `defs` must outlive this. Called before other threads read.
	void set_patches(std::unordered_map<int32_t, std::vector<FieldPatch>> patches, const TypeDefs *defs);
	std::vector<int32_t> patched_ids() const {
		std::vector<int32_t> ids;
		for (auto &p : patches_) ids.push_back(p.first);
		return ids;
	}
	// Makes them all, and tells which cannot be made.
	std::vector<std::string> check_patches();
	// The format hash to read a record with: the meta header's, or the group's from CoreTOC.
	uint32_t record_format_hash(int32_t id);
	void set_locale(const std::string &locale);  // e.g. "plpl", "enus"; default "enus"
	size_t combined_files_read() const { return combined_files_; }
	size_t cached_size() {
		std::lock_guard<std::mutex> lock(combined_lock_);
		size_t n = 0;
		for (auto &x : kept_) n += x.bytes.size();
		return n;
	}  // bytes of the combined files held

private:
	std::optional<Bytes> own_record(int32_t id);
	static constexpr size_t ASKED_MOST = size_t(1) << 22;  // the ids go to about 2.6 million
	std::unique_ptr<std::atomic<uint8_t>[]> asked_{new std::atomic<uint8_t>[ASKED_MOST]()};
	std::unordered_map<int32_t, std::vector<FieldPatch>> patches_;
	const TypeDefs *patch_defs_ = nullptr;
	std::mutex patched_lock_;  // patched_ alone; not held over a read
	std::unordered_map<int32_t, Bytes> patched_;
	void index_combined();  // with combined_lock_ held

	Storage &s_;
	CoreToc toc_;
	SharedPayloads shared_;
	std::string locale_ = "enus";
	bool combined_indexed_ = false;
	size_t combined_files_ = 0;
	struct Where {
		uint32_t file = 0;  // place in combined_paths_ (a path's text per record took its memory)
		uint32_t offset = 0, size = 0;
	};
	std::vector<std::string> combined_paths_;
	// Guards what follows and the locale: two threads ask for records at once. The order of the
	// locks, from the outside in: a caller's own (SwStorage: conditions, texts; actor.cpp's item
	// rows), this one, LocalStorage's read lock. Nothing here calls back outwards.
	std::mutex combined_lock_;
	std::unordered_map<int32_t, Where> combined_;
	std::vector<size_t> combined_sizes_;  // by the same place
	// The combined files held, the last asked for first. With one alone, a thread that reads texts
	// (24 MB, 0.25 s) and one that reads textures' records (34 MB, 0.2 s) took the file from each
	// other at every record: twelve texts asked for beside such a thread took 4.8 s, with both held 0.4 s.
	// OURS: how many bytes of them are held; the four of a language are 68 MB.
	static constexpr size_t COMBINED_KEPT = size_t(72) << 20;
	struct Kept {
		uint32_t file;
		Bytes bytes;
	};
	std::vector<Kept> kept_;
};

}  // namespace sw::game
