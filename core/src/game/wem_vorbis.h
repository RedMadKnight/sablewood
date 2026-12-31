// Wwise RIFF/RIFX Vorbis (.wem) to standard Ogg Vorbis, after ww2ogg's
// algorithm (BSD-3-Clause, see THIRD_PARTY.md) and the Vorbis/OGG specification. The Vorbis codebooks Wwise strips are
// supplied by the caller (packed_codebooks_aoTuV_603.bin); they are data, not code from the game.
#pragma once
#include <cstdint>
#include <cstddef>
#include <string>
#include <vector>

namespace sw::game {

// Converts one Wwise .wem (Vorbis) to an Ogg Vorbis stream. Returns empty on error (message in err).
std::vector<uint8_t> wem_to_ogg(const uint8_t *wem, size_t wem_len,
	const uint8_t *codebooks, size_t codebooks_len, std::string &err);

// As wem_to_ogg, with the embedded aoTuV 6.03 codebooks.
std::vector<uint8_t> wem_to_ogg_default(const uint8_t *wem, size_t wem_len, std::string &err);

// Extracts an embedded .wem (RIFF) from a Wwise sound bank (.bnk: BKHD/DIDX/DATA) by its media id, 0: the first; or empty.
std::vector<uint8_t> bank_first_wem(const uint8_t *bnk, size_t len, std::string &err, uint32_t media = 0);

}
