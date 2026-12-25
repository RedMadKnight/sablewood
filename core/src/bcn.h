// Block-compressed texture decoding to 8-bit RGBA (docs/05_textures.md, X3): BC1, BC2, BC3,
// BC4, BC5 and BC7; BC6H to 32-bit float RGBA. Written from the public format specifications.
#pragma once

#include <cstddef>
#include <cstdint>

namespace sw::bcn {

enum class Kind { BC1, BC2, BC3, BC4, BC5, BC7 };

size_t block_bytes(Kind k);  // 8 or 16

// Decodes one 4x4 block into 16 RGBA pixels (64 bytes, row by row).
// BC4 gives grey (R=G=B), BC5 gives R and G with B=0; both with A=255.
void decode_block(Kind k, const uint8_t *block, uint8_t out[64]);

// Decodes a whole image whose blocks lie row by row with `pitch` bytes per block row.
// `rgba` receives width * height * 4 bytes.
void decode_image(Kind k, const uint8_t *data, size_t pitch, uint32_t width, uint32_t height, uint8_t *rgba);

// BC6H: one 4x4 block into 16 RGBA float pixels (A = 1). Bad blocks give black.
void decode_bc6h_block(const uint8_t *block, bool is_signed, float out[64]);
void decode_bc6h_image(const uint8_t *data, size_t pitch, uint32_t width, uint32_t height, bool is_signed, float *rgba);

// IEEE half to float.
float half_to_float(uint16_t h);

}  // namespace sw::bcn
