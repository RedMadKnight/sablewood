#pragma once
// S7. Collision meshes (docs/09_world.md W9): an appearance's tStructure.ptCollisionMeshes. A
// scene's own appearance carries the collision of the whole scene (ground, walls, buildings).

#include <array>
#include <cstdint>
#include <vector>

#include "../json.h"

namespace sw::game {

class SnoStore;
class TypeDefs;

// W9. One CollisionMesh: vertices in the appearance's space (Z up, metres) and triangles.
struct CollisionMesh {
	uint32_t flags = 0;                          // uFlags (measured: 64, 96, 320, 352)
	std::vector<std::array<float, 3>> vertices;  // ptDominoVertices (x, y, z; w is 0)
	std::vector<std::array<uint32_t, 3>> triangles;  // i1, i2, i3
	std::vector<uint16_t> game_flags;            // dwGameFlags per triangle (W9a)
	std::vector<uint16_t> material;              // dwMaterialId per triangle
	std::vector<uint16_t> include_mask;          // dwIncludeMask per triangle
};

// W9a, HYPOTHESIS: a triangle is ground you can stand on when its normal points up (z > 0.7)
// and its game flags carry bit 64; bit 8 alone marks a wall that only blocks movement.
const uint16_t COLLISION_SOLID = 64, COLLISION_BLOCK = 8;

// W9b. A collision height field (tStructure.ptSceneData[].ptCollisionHeightFields): the ground.
// Sample (i, j) lies at transform * (i * cell, j * cell, height * scale); i runs along x.
struct CollisionHeightField {
	std::array<float, 3> position{};
	std::array<float, 4> rotation{0, 0, 0, 1};
	bool water = false, landscape = false;
	int count_x = 0, count_y = 0;
	float cell = 0.5f, scale = 0.01f;
	std::vector<float> heights;       // metres (height * scale), count_x * count_y, row by row (j)
	std::vector<uint8_t> game_flags;  // gameFlags per sample (measured: 0, 4, 16)
	std::vector<uint8_t> sample_flags; // unk_38adf8e per sample (measured: 4, 68, 132, 196)
	// W9b, HYPOTHESIS: bit 128 of sample_flags marks a hole (no ground). On a water field 32,523
	// of 37,249 samples carry it, which leaves the river's shape.
	bool hole(size_t i) const { return (sample_flags[i] & 128) != 0; }
};

std::vector<CollisionMesh> collision_from_record(const json::Value &appearance);
std::vector<CollisionHeightField> heightfields_from_record(const json::Value &appearance);
struct Collision {
	std::vector<CollisionMesh> meshes;
	std::vector<CollisionHeightField> heightfields;
};
Collision load_collision_all(SnoStore &store, const TypeDefs &defs, int32_t appearance);
// Reads the appearance record with its external arrays (the payload). Throws FormatError when the
// record is not stored here.
// Whether an appearance shows anything in look `look`: some material of it drawn (dwFlags bit 0) with a material set.
bool look_draws(SnoStore &store, const TypeDefs &defs, int32_t appearance, int look);
// A7c: `look` with the variant in it (appearance.h LOOK_VARIANT_SHIFT) when some part of that look has a material of its own for
// actors of that eVariantType (ptSOAs[].arVariantMaterials[eVariantType]); else `look` as it is.
size_t worn_look(SnoStore &store, const TypeDefs &defs, int32_t appearance, size_t look, size_t variant);
std::vector<CollisionMesh> load_collision(SnoStore &store, const TypeDefs &defs, int32_t appearance);
// The unit normal's z of triangle t (0 for a degenerate triangle).
float collision_normal_z(const CollisionMesh &m, size_t t);

}  // namespace sw::game
