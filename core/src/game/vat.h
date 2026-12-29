// Vertex animation textures (docs/10_actors.md M18c, M18d): gates that swing open and things that fall apart whose
// motion no bone of the model plays. Here each piece of a rigid one becomes a bone, each frame of a soft one a shape of
// the mesh, and the motion a clip's tracks, so that the material, the shadows and whatever plays clips stay what they are.
#pragma once

#include <array>
#include <functional>
#include <string>
#include <vector>

#include "appearance.h"
#include "sno_store.h"
#include "types.h"

namespace sw::game {

// Slots of the positions and the turns.
const int32_t SLOT_VAT_POS = 149, SLOT_VAT_ROT = 150;

// Gives each piece of the meshes drawn with such a material (in this look or another of the same part: a closed gate's
// may have a still twin of the shader) a bone at the end of `a.bones`, at its middle, and hangs its vertices on it.
// Triangles of no piece (two at the model's box's corners) are taken away. `shader_of`: a material's shader.
void vat_pieces(SnoStore &st, const TypeDefs &defs, Appearance &a, const Bytes &payload, size_t lod, size_t look, std::vector<Mesh> &meshes,
				const std::function<std::string(int32_t)> &shader_of);
// Whether a shader (its map's name) is of this kind, a still twin ("..._noAnim") among them.
bool is_vat_rigid(const std::string &shader);
bool is_vat_soft(const std::string &shader);

// The same for soft bodies: the meshes get their frames as shapes ("vat_<position texture>_<frame>"), those an even
// motion between their neighbours does not give. Only parts that stand still in some look: what moves in every one has no
// look to change to, and its motion is not played here.
void vat_shapes(SnoStore &st, const TypeDefs &defs, const Appearance &a, const Bytes &payload, size_t lod, size_t look, std::vector<Mesh> &meshes,
				const std::function<std::string(int32_t)> &shader_of);
// How many rows a frame of a soft body's positions takes (`texels`: 4 floats each, `w` a row, `h` rows): its first frame
// is all zeros, so their run ends where the vertices end. 0 when that does not fit the texture.
size_t vat_soft_rows(const float *texels, size_t w, size_t h);
// The normal a soft body's quaternion holds, in the model's axes.
std::array<float, 3> vat_normal(const float *q);

struct VatShapeTrack {
	std::string shape;
	std::vector<float> times, weights;
};
struct VatTrack {
	std::string bone;
	std::vector<float> rotation, translation;  // 4 and 3 a key
};
// Whether a material of the appearance, in any of its looks, moves its pieces so, or its vertices from a look in which they
// stand still.
bool has_vat(SnoStore &st, const TypeDefs &defs, const Appearance &a);

struct VatMotion {
	std::vector<VatTrack> tracks;  // one a piece
	std::vector<VatShapeTrack> shapes;
	size_t keys = 0, pieces = 0;
	std::vector<float> speed;      // per key: how far the piece or vertex that goes farthest went since the last, m
};
// The motion the materials of `look` play, `fps` keys a second, `keys` of them at the least. Empty when they play none.
VatMotion vat_motion(SnoStore &st, const TypeDefs &defs, const Appearance &a, size_t look, float fps, size_t keys);

// The turn a texel holds (x, y, z of its rgb, `part` the alpha of the same place's position), in the model's axes.
std::array<float, 4> vat_turn(const float *rgb, float part);

}  // namespace sw::game
