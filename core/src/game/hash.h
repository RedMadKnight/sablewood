// Name hashes used by the game's data (docs/03_game_layout.md, H1).
#pragma once

#include <cctype>
#include <cstdint>
#include <string>

namespace sw::game {

// DJB2 with seed 0 (not 5381): h = h * 33 + byte, 32-bit.
inline uint32_t djb2_0(const std::string &s) {
	uint32_t h = 0;
	for (unsigned char c : s) h = h * 33 + c;
	return h;
}

inline uint32_t type_hash(const std::string &name) { return djb2_0(name); }
inline uint32_t field_hash(const std::string &name) { return djb2_0(name) & 0x0FFFFFFFu; }
inline uint32_t gbid_hash(const std::string &name) {
	std::string l = name;
	for (auto &c : l) c = char(std::tolower(static_cast<unsigned char>(c)));
	return djb2_0(l);
}

}  // namespace sw::game
