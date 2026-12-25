#include "toc.h"

#include <algorithm>

namespace sw::game {

SnoHeader SnoHeader::parse(const Bytes &data) {
	Reader r(data, "SNO header");
	SnoHeader h;
	h.signature = r.u32le();
	h.format_hash = r.u32le();
	h.unknown_08 = r.u32le();
	h.xml_hash = r.u32le();
	if (h.signature != SNO_SIGNATURE) r.fail("signature 0x" + to_hex(data.data(), 4) + " is not DEADBEEF", 0);
	return h;
}

CoreToc CoreToc::parse(const Bytes &data) {
	Reader r(data, "CoreTOC");
	CoreToc t;
	uint32_t first = r.u32le();
	// S2: a signature, then the group count; without the signature the first value is the count
	// (the previous game's form, which has no per-group value table).
	const bool signed_form = first == CORETOC_SIGNATURE;
	t.group_count_ = signed_form ? r.u32le() : first;
	if (t.group_count_ == 0 || t.group_count_ > 4096) r.fail("implausible group count " + std::to_string(t.group_count_), 0);
	const size_t n = t.group_count_;
	std::vector<uint32_t> count(n), offset(n), count2(n);
	for (auto &v : count) v = r.u32le();
	for (auto &v : offset) v = r.u32le();
	for (auto &v : count2) v = r.u32le();
	// S2: the signed form has the format hash of each group's record type, then one more u32.
	if (signed_form) {
		t.format_hashes_.resize(n);
		for (auto &v : t.format_hashes_) v = r.u32le();
	}
	t.trailing_ = r.u32le();
	const size_t base = r.pos();
	for (size_t g = 0; g < n; ++g) {
		if (count[g] == 0) continue;
		size_t block = base + offset[g];
		size_t names = block + size_t(count[g]) * 12;
		if (names > data.size()) r.fail("records of group " + std::to_string(g) + " run past the end", block);
		for (uint32_t i = 0; i < count[g]; ++i) {
			const uint8_t *p = data.data() + block + size_t(i) * 12;
			TocEntry e;
			e.group = int32_t(rd_u32le(p));
			e.id = int32_t(rd_u32le(p + 4));
			if (e.group != int32_t(g)) r.fail("record of group " + std::to_string(e.group) + " in the block of group " + std::to_string(g), block + size_t(i) * 12);
			size_t at = names + rd_u32le(p + 8);
			if (at >= data.size()) r.fail("name offset outside the file", block + size_t(i) * 12 + 8);
			const char *s = reinterpret_cast<const char *>(data.data() + at);
			size_t len = strnlen(s, data.size() - at);
			if (at + len >= data.size()) r.fail("name not terminated", at);
			e.name.assign(s, len);
			t.entries_.push_back(std::move(e));
		}
	}
	t.entries_.shrink_to_fit();
	// Of two records of one id, or of one name in a group, the first in the file is the one found
	// (as the maps' emplace kept it).
	const auto &es = t.entries_;
	t.by_id_.resize(es.size());
	for (uint32_t i = 0; i < es.size(); ++i) t.by_id_[i] = i;
	t.by_name_ = t.by_id_;
	std::sort(t.by_id_.begin(), t.by_id_.end(), [&](uint32_t a, uint32_t b) { return es[a].id != es[b].id ? es[a].id < es[b].id : a < b; });
	std::sort(t.by_name_.begin(), t.by_name_.end(), [&](uint32_t a, uint32_t b) {
		if (es[a].group != es[b].group) return es[a].group < es[b].group;
		int c = es[a].name.compare(es[b].name);
		return c != 0 ? c < 0 : a < b;
	});
	return t;
}

const TocEntry *CoreToc::by_id(int32_t id) const {
	auto it = std::lower_bound(by_id_.begin(), by_id_.end(), id, [&](uint32_t a, int32_t v) { return entries_[a].id < v; });
	return it == by_id_.end() || entries_[*it].id != id ? nullptr : &entries_[*it];
}

const TocEntry *CoreToc::by_name(int32_t group, const std::string &name) const {
	auto it = std::lower_bound(by_name_.begin(), by_name_.end(), 0, [&](uint32_t a, int) {
		const TocEntry &e = entries_[a];
		return e.group != group ? e.group < group : e.name.compare(name) < 0;
	});
	if (it == by_name_.end()) return nullptr;
	const TocEntry &e = entries_[*it];
	return e.group == group && e.name == name ? &e : nullptr;
}

std::map<int32_t, size_t> CoreToc::counts_per_group() const {
	std::map<int32_t, size_t> m;
	for (auto &e : entries_) m[e.group]++;
	return m;
}

SharedPayloads SharedPayloads::parse(const Bytes &data) {
	Reader r(data, "shared payload mapping");
	uint32_t sig = r.u32le();
	if (sig != SHARED_PAYLOAD_SIGNATURE) r.fail("signature is not ABBA0003", 0);
	uint32_t count = r.u32le();
	SharedPayloads s;
	s.map.reserve(count);
	for (uint32_t i = 0; i < count; ++i) {
		int32_t id = r.i32le();
		s.map[id] = r.i32le();
	}
	return s;
}

CombinedMeta CombinedMeta::parse(const Bytes &data) {
	Reader r(data, "combined meta");
	if (r.u32le() != COMBINED_META_SIGNATURE) r.fail("signature is not 44CF00F5", 0);
	uint32_t count = r.u32le();
	if (size_t(count) * 8 > r.left()) r.fail("entry count " + std::to_string(count) + " too large", 4);
	CombinedMeta m;
	m.entries.resize(count);
	for (auto &e : m.entries) {
		e.id = r.i32le();
		e.size = r.u32le();
	}
	// S6: each record starts at the next multiple of 8, in some groups after 8 more bytes. The
	// record starts with its SNO id, which decides between the two.
	size_t pos = r.pos();
	for (auto &e : m.entries) {
		size_t at = (pos + 7) & ~size_t(7);
		bool found = false;
		for (size_t skip : {size_t(0), size_t(8)}) {
			size_t p = at + skip;
			if (p + 4 <= data.size() && int32_t(rd_u32le(data.data() + p)) == e.id && p + e.size <= data.size()) {
				e.offset = uint32_t(p);
				m.prefixed += skip ? 1 : 0;
				found = true;
				break;
			}
		}
		if (!found) r.fail("record of SNO " + std::to_string(e.id) + " not found after its aligned start", at);
		pos = size_t(e.offset) + e.size;
	}
	return m;
}

}  // namespace sw::game
