// Textures (docs/05_textures.md): a TextureDefinition record says the format, size and where each
// mip level lies in the SNO's payload parts; this module finds the levels and decodes them to
// 8-bit RGBA. Built by analogy with arpg-engine's d3/texture (parse, then decode one level).
#pragma once

#include <optional>
#include <string>
#include <vector>

#include "../bytes.h"
#include "../json.h"
#include "sno_store.h"

namespace sw::game {

// X1: the formats of eTexFormat.
struct TexFormat {
	enum class Kind { BC1, BC2, BC3, BC4, BC5, BC6H_UF16, BC6H_SF16, BC7, BGRA8, RGBA8, R8, A8, RGBA16F, RGBA32F, B5G6R5 };
	Kind kind;
	uint32_t block_dim;       // 4 for block-compressed formats, else 1
	uint32_t bytes_per_unit;  // bytes per block or per pixel
	bool srgb;
	const char *name;
};
std::optional<TexFormat> tex_format(uint32_t code);

struct TexFrame {
	uint32_t handle = 0;
	float u0 = 0, v0 = 0, u1 = 0, v1 = 0;
};

struct TexLevel {
	uint32_t level = 0, face = 0, width = 0, height = 0;
	Part part = Part::Payload;  // payload or paylow (X2)
	uint32_t offset = 0, size = 0;
};

struct Texture {
	int32_t id = 0;
	uint32_t format = 0;
	uint32_t width = 0, height = 0, depth = 1, faces = 1;
	uint32_t mip_min = 0, mip_max = 0;
	uint32_t record_flags = 0;  // record offset 4 (X2)
	std::vector<TexFrame> frames;
	std::vector<TexLevel> levels;  // every stored level of every face, payload part included

	// From a record as RecordReader gives it, and the record's raw bytes (for the flags).
	static Texture from_record(int32_t id, const json::Value &record, const Bytes &raw_record);  // throws FormatError
};

// Number of levels stored per face (X2).
uint32_t stored_mip_count(const TexFormat &f, uint32_t width, uint32_t height, uint32_t mip_min, uint32_t mip_max);

// Removes a 16-byte SNO header from a payload part when there is one (X2).
const uint8_t *payload_data(const Bytes &part, size_t &size);

// Formats whose values may lie outside 0..1 (BC6H, RGBA16F, RGBA32F).
bool is_hdr(const TexFormat &f);

// Decodes one level to RGBA8 (width * height * 4 bytes). `part` is the whole payload part the
// level lies in. HDR formats are clamped to 0..1, without tone mapping. Throws FormatError.
std::vector<uint8_t> decode_level(const Texture &t, const TexLevel &lv, const Bytes &part);

// One level of a block-compressed texture as the file holds it: its blocks row after row, without
// the padding between rows, which is what a graphics card reads as it is. Empty for a format
// that is not of blocks. `cut_out` (when given) says whether a BC1 level has a block that cuts
// pixels out (its three-colour form with the fourth index used): such a level is not the same
// picture when read as opaque BC1. Throws FormatError.
std::vector<uint8_t> level_blocks(const Texture &t, const TexLevel &lv, const Bytes &part, bool *cut_out = nullptr);

// Decodes one level to 32-bit float RGBA (width * height * 4 floats); 8-bit formats give n / 255.
std::vector<float> decode_level_float(const Texture &t, const TexLevel &lv, const Bytes &part);

}  // namespace sw::game
