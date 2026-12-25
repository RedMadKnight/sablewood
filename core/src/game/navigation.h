#pragma once
// S7. Navigation grids (docs/09_world.md W6, W6h): a scene's ptAIPathData cells. Each cell is a
// 32 x 32 m square; its blob holds a three-level tree of 4 x 4 sample tiles at 0.5 m.

#include <cstdint>
#include <vector>

#include "../json.h"

namespace sw::game {

class SnoStore;
class TypeDefs;

// W6h, W6j. One decoded cell: a voxel volume, 64 x 64 x 64 voxels of 0.5 m (32 m each way).
// Columns are row by row (y), x fastest. Bit v of a column is voxel v counted up from the cell's
// floor: 1 = free space, 0 = solid (W6j: the solid shell around collision, about 1 m thick).
// W6k. The 26 neighbour directions of an 8 m block, in the bit order of section 14's masks
// (x, y, z in blocks).
extern const int NAV_DIRECTIONS[26][3];

// W6k, W6m. A free region of an 8 m block (section 14). Every list holds 26-bit direction
// masks (bit k = NAV_DIRECTIONS[k]); word j of a list is tagged j in bits 26-31 and means "to
// region j of the neighbour block in those directions".
struct NavRegion {
	int block = 0;     // section 10 index of the block: bits 0-1 layer, 2-3 x, 4-5 y
	int index = 0;     // 0 for the block's own record (section 10 records 0-63); 1.. for later ones
	bool header = false;  // the record started with a header (else with a word count)
	std::vector<uint32_t> links;   // to regions of neighbour blocks in this cell
	std::vector<uint32_t> exits;   // header records: first exit list (out of the cell)
	std::vector<uint32_t> exits2;  // header records: second list (equal to the first in most blocks)
};

struct NavCell {
	uint32_t id = 0;     // m_cellId
	int x = 0, y = 0;    // the cell's place in the scene: bits 12-15 and 0-7 of the id
	int level = 0;       // the id's top byte: 0x80 is the cell from 0 to 32 m, 0x7f the one below
	float origin[3]{};   // metres in the scene: x * 32, y * 32, (level - 0x80) * 32
	std::vector<uint64_t> free;   // per column: 1 bits are free voxels
	std::vector<uint64_t> known;  // per column: 1 bits are voxels that some tile covers
	int blocks = 0, blocks_skipped = 0;  // 8 m blocks read / not read
	int blocks_plain = 0;                // W6q: blocks with no voxel tree (record bits 36-63 zero)
	std::vector<uint64_t> block_records; // section 10 records 0-63, as stored
	std::vector<uint32_t> section14;     // section 14 as u32 words
	std::vector<NavRegion> regions;      // W6k, W6m
	bool links_parsed = false;           // section 14 split into records without a remainder
	static const int SIZE = 64;
	static constexpr float STEP = 0.5f;
	// The heights (metres in the scene) where a solid voxel has a free one right above it: the
	// tops of surfaces you could stand on. Lowest first.
	std::vector<float> surfaces(size_t column) const;
};

// Decodes one m_cellBytes blob. Returns false when its 17 section offsets are not valid.
bool decode_nav_cell(const std::vector<uint8_t> &blob, uint32_t id, NavCell &out);
std::vector<NavCell> navigation_from_record(const json::Value &scene);
// Reads the scene record with its external arrays (the payload). Throws FormatError when the
// record is not stored here.
std::vector<NavCell> load_navigation(SnoStore &store, const TypeDefs &defs, int32_t scene);

}  // namespace sw::game
