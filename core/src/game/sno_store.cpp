#include "sno_store.h"

#include <algorithm>

namespace sw::game {

const char *part_folder(Part p) {
	switch (p) {
	case Part::Meta: return "meta";
	case Part::Payload: return "payload";
	case Part::PayLow: return "paylow";
	case Part::PayMed: return "paymed";
	}
	return "";
}

SnoStore::SnoStore(Storage &s) : s_(s) {
	toc_ = CoreToc::parse(s_.read("base/CoreTOC.dat"));
	if (s_.exists("base/CoreTOCSharedPayloadsMapping.dat")) shared_ = SharedPayloads::parse(s_.read("base/CoreTOCSharedPayloadsMapping.dat"));
}

std::string SnoStore::path(Part p, int32_t id) { return std::string("base/") + part_folder(p) + "/" + std::to_string(id); }
std::string SnoStore::child_path(int32_t id, int sub) { return "base/child/" + std::to_string(id) + "-" + std::to_string(sub); }

std::optional<Bytes> SnoStore::try_read(Part p, int32_t id) {
	if (s_.exists(path(p, id))) {
		Bytes b = s_.read(path(p, id));
		if (!b.empty() || p == Part::Meta) return b;
	}
	if (p != Part::Meta) {
		auto it = shared_.map.find(id);
		if (it != shared_.map.end() && s_.exists(path(p, it->second))) return s_.read(path(p, it->second));
	}
	return std::nullopt;
}

void SnoStore::set_locale(const std::string &locale) {
	{
		std::lock_guard<std::mutex> lock(patched_lock_);
		patched_.clear();  // the texts of the language before
	}
	std::lock_guard<std::mutex> lock(combined_lock_);
	locale_ = Storage::normalize(locale);
	combined_indexed_ = false;
	combined_.clear();
	combined_paths_.clear();
	combined_sizes_.clear();
	kept_.clear();
}

void SnoStore::index_combined() {
	if (combined_indexed_) return;
	combined_indexed_ = true;
	// S6: base/<group>-<category>-<locale>.dat. Names with a fourth part (-0x<key>) are encrypted
	// content and are skipped.
	std::vector<std::string> paths;
	s_.for_each_path([&](const std::string &p, const TvfsFile &) {
		if (p.compare(0, 5, "base/") != 0 || p.find('/', 5) != std::string::npos) return;
		if (p.size() < 9 || p.compare(p.size() - 4, 4, ".dat") != 0) return;
		std::string stem = p.substr(5, p.size() - 9);
		size_t d1 = stem.find('-'), d2 = d1 == std::string::npos ? d1 : stem.find('-', d1 + 1);
		if (d2 == std::string::npos || stem.find('-', d2 + 1) != std::string::npos) return;
		std::string loc = stem.substr(d2 + 1);
		if (loc == "global" || loc == locale_) paths.push_back(p);
	});
	for (auto &p : paths) {
		Bytes b;
		try {
			b = s_.read(p);
		} catch (const std::exception &) {
			continue;  // not stored locally, or encrypted
		}
		if (b.size() < 8 || rd_u32le(b.data()) != COMBINED_META_SIGNATURE) continue;
		CombinedMeta m = CombinedMeta::parse(b);
		++combined_files_;
		combined_paths_.push_back(p);
		combined_sizes_.push_back(b.size());
		for (auto &e : m.entries) combined_[e.id] = Where{uint32_t(combined_paths_.size() - 1), e.offset, e.size};
	}
}

void SnoStore::set_patches(std::unordered_map<int32_t, std::vector<FieldPatch>> patches, const TypeDefs *defs) {
	patches_ = std::move(patches);
	patch_defs_ = defs;
	std::lock_guard<std::mutex> lock(patched_lock_);
	patched_.clear();
}

std::vector<std::string> SnoStore::check_patches() {
	std::vector<std::string> wrong;
	for (auto &p : patches_) {
		try {
			auto rec = own_record(p.first);
			if (rec) patch_record(*rec, record_format_hash(p.first), *patch_defs_, p.second, wrong);
			else wrong.push_back(p.second.front().from + ": no record for SNO " + std::to_string(p.first));
		} catch (const std::exception &e) {
			wrong.push_back(p.second.front().from + ": SNO " + std::to_string(p.first) + ": " + e.what());
		}
	}
	return wrong;
}

std::optional<Bytes> SnoStore::record(int32_t id) {
	if (id >= 0 && size_t(id) < ASKED_MOST) asked_[size_t(id)].store(1, std::memory_order_relaxed);
	auto it = patches_.find(id);
	if (it == patches_.end()) return own_record(id);
	{
		std::lock_guard<std::mutex> lock(patched_lock_);
		if (auto kept = patched_.find(id); kept != patched_.end()) return kept->second;
	}
	auto rec = own_record(id);
	if (!rec) return rec;
	std::vector<std::string> wrong;  // told by check_patches
	Bytes b = patch_record(*rec, record_format_hash(id), *patch_defs_, it->second, wrong);
	std::lock_guard<std::mutex> lock(patched_lock_);
	return patched_.insert_or_assign(id, std::move(b)).first->second;
}

std::optional<Bytes> SnoStore::own_record(int32_t id) {
	if (s_.exists(path(Part::Meta, id))) {
		Bytes b = s_.read(path(Part::Meta, id));
		if (b.size() < SNO_HEADER_SIZE) throw FormatError("meta of SNO " + std::to_string(id) + " is shorter than its header");
		SnoHeader::parse(b);
		return Bytes(b.begin() + SNO_HEADER_SIZE, b.end());
	}
	// held to the end: the bytes are copied out of a file kept, which another thread's record
	// might let go
	std::lock_guard<std::mutex> lock(combined_lock_);
	index_combined();
	auto it = combined_.find(id);
	if (it == combined_.end()) return std::nullopt;
	auto &w = it->second;
	auto k = std::find_if(kept_.begin(), kept_.end(), [&](const Kept &x) { return x.file == w.file; });
	if (k == kept_.end()) {
		// room first, by the size its last record says: the one not asked for the longest goes
		size_t held = combined_sizes_[w.file];
		for (auto &x : kept_) held += x.bytes.size();
		while (!kept_.empty() && held > COMBINED_KEPT) held -= kept_.back().bytes.size(), kept_.pop_back();
		Kept made{w.file, s_.read(combined_paths_[w.file])};
		kept_.insert(kept_.begin(), std::move(made));
	} else if (k != kept_.begin()) std::rotate(kept_.begin(), k, k + 1);
	auto &b = kept_.front().bytes;
	return Bytes(b.begin() + w.offset, b.begin() + w.offset + w.size);
}

uint32_t SnoStore::record_format_hash(int32_t id) {
	if (s_.exists(path(Part::Meta, id))) {
		Bytes b = s_.read(path(Part::Meta, id));
		uint32_t h = SnoHeader::parse(b).format_hash;
		if (h) return h;
	}
	auto e = toc_.by_id(id);
	return e ? toc_.format_hash(e->group) : 0;
}

Bytes SnoStore::read(Part p, int32_t id) {
	auto b = try_read(p, id);
	if (!b) throw NotFoundError("no " + std::string(part_folder(p)) + " for SNO " + std::to_string(id));
	return std::move(*b);
}

}  // namespace sw::game
