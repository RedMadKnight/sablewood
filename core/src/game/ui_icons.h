// Reader for base/misc/2d_table.dat: an index from a UI image handle to a texture
// (SNO group 33) and a frame within its atlas. docs/12_ui_icons.md.
#pragma once

#include <cstdint>
#include <map>
#include <vector>

#include "../bytes.h"

namespace sw::tables {

// The file is: u32 magic 0xBBCC0005, then N entries of 12 bytes each:
//   { u32 hImageHandle, i32 snoTexture, i32 frameIndex }
// Entries are sorted by snoTexture, but the reader does not rely on that.
struct IconIndex {
	struct Entry {
		uint32_t handle = 0;  // hImageHandle (UI, items, powers use it)
		int32_t texture = -1; // snoTexture: group 33 TextureDefinition
		int32_t frame = -1;   // frameIndex into that texture's ptFrame atlas
	};

	std::vector<Entry> entries;           // in file order (by texture)
	std::map<uint32_t, size_t> by_handle; // handle -> index into entries

	// Throws FormatError on a wrong magic or a size that is not 4 + 12 * N.
	static IconIndex parse(const Bytes &b);
	const Entry *find(uint32_t handle) const;
};

}  // namespace sw::tables
