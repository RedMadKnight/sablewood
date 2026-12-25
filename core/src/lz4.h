// LZ4 block decoder (the public LZ4 block format: sequences of token, literals, offset, match).
#pragma once

#include "bytes.h"

namespace sw {

// Decodes one LZ4 block of `size` input bytes, appending to `out`. Matches may reach back into
// bytes already in `out` (so consecutive dependent blocks work). Stops at the end of input or
// when `out` reaches `limit` bytes. Throws FormatError on a bad offset or a cut sequence.
void lz4_decode_block(const uint8_t *data, size_t size, Bytes &out, size_t limit);

}  // namespace sw
