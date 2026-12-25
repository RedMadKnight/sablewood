// BLTE: the block container every file in the storage is wrapped in (docs/01_casc_storage.md, B1-B4).
#pragma once

#include "bytes.h"

namespace sw {

struct BlteInfo {
	size_t chunk_count = 0;
	std::string modes;  // one mode letter per chunk, e.g. "ZZN"
};

// Decodes a whole BLTE blob. Modes N, Z, 4 and F are handled; an E (encrypted) chunk throws
// EncryptedError with its key name. `expected_size` (0 = unknown) is checked when given.
Bytes blte_decode(const uint8_t *data, size_t size, size_t expected_size = 0, BlteInfo *info = nullptr);
inline Bytes blte_decode(const Bytes &b, size_t expected_size = 0, BlteInfo *info = nullptr) {
	return blte_decode(b.data(), b.size(), expected_size, info);
}

}  // namespace sw
