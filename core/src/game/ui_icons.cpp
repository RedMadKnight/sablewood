#include "ui_icons.h"

#include "helper_tables.h"  // u32_at / i32_at

namespace sw::tables {

IconIndex IconIndex::parse(const Bytes &b) {
	IconIndex t;
	if (b.size() < 4) throw FormatError("2d_table: file too short");
	if (u32_at(b, 0) != 0xBBCC0005u) throw FormatError("2d_table: bad magic");
	size_t n = (b.size() - 4) / 12;
	if (4 + n * 12 != b.size()) throw FormatError("2d_table: size is not 4 + 12 * N");
	t.entries.resize(n);
	for (size_t k = 0; k < n; ++k) {
		size_t o = 4 + k * 12;
		Entry e{u32_at(b, o), i32_at(b, o + 4), i32_at(b, o + 8)};
		t.entries[k] = e;
		t.by_handle.emplace(e.handle, k);
	}
	return t;
}

const IconIndex::Entry *IconIndex::find(uint32_t handle) const {
	auto it = by_handle.find(handle);
	return it == by_handle.end() ? nullptr : &entries[it->second];
}

}  // namespace sw::tables
