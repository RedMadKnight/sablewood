// Appearances (docs/07_appearances.md, A1-A6): the models of SNO group 9. The record
// (AppearanceDefinition) describes chunks of vertex and index buffers, levels of detail made of
// sub-objects and segments, a skeleton and the materials of each look; the buffers lie in the
// payload. By analogy with arpg-engine's d3/appearance: parse, then build meshes for a renderer.
#pragma once

#include <array>
#include <cstdint>
#include <string>
#include <map>
#include <vector>

#include "../bytes.h"
#include "../json.h"

namespace sw::game {

const int32_t APPEARANCE_GROUP = 9;
const int32_t MATERIAL_GROUP = 57;

// A2: what a vertex element holds (eSemantic) and how (eFormat).
enum class VertexSemantic : uint32_t {
	Position = 0, Uv0 = 1, Uv1 = 2, Uv2 = 3, Uv3 = 4, Uv4 = 5, Uv5 = 6, Color0 = 7, Color1 = 8, Normal = 9, Tangent = 10,
	BlendIndices = 11, BlendWeights = 12
};
uint32_t vertex_format_size(uint32_t format);  // bytes, 0 when unknown
// One element widened to four floats: snorm and unorm normalised, integers as their values,
// missing components (0, 0, 0, 1). False when the format is unknown.
bool decode_vertex_element(const uint8_t *p, uint32_t format, float out[4]);

struct VertexElement {
	uint32_t semantic = 0, format = 0, offset = 0;
};
struct VertexBuffer {
	int32_t format = 0;  // eVBFormat
	uint32_t stride = 0;
	bool optional = false;
	std::vector<VertexElement> elements;
	uint32_t offset = 0, size = 0;  // in the payload (A1)
	const VertexElement *element(VertexSemantic s) const;
	uint32_t vertex_count() const { return stride ? size / stride : 0; }
};
struct IndexBuffer {
	bool optional = false;
	uint32_t offset = 0, size = 0;  // 16-bit indices in the payload
};
struct Segment {
	std::vector<int32_t> bones;  // palette: blend indices index it, it indexes the skeleton
	uint32_t vertex_count = 0, first_vertex = 0, index_count = 0, index_offset = 0;
};
struct SubObject {
	uint32_t flags = 0, hash = 0;
	int32_t material = 0;  // index into Appearance::materials
	int32_t vertex_buffer = 0, index_buffer = 0, bone_parent = -1;
	int32_t cloth = -1;  // index into Appearance::cloth when this sub-object is a cloth proxy (A10)
	std::vector<Segment> segments;
};
struct Lod {
	float distance = 0;
	std::vector<SubObject> sub_objects;
};
struct Chunk {
	std::vector<VertexBuffer> vertex_buffers;
	std::vector<IndexBuffer> index_buffers;
	std::vector<Lod> lods;
};

struct Transform {  // PRSTransform
	std::array<float, 4> q{0, 0, 0, 1};  // x, y, z, w
	std::array<float, 3> p{0, 0, 0}, s{1, 1, 1};
};
struct Bone {
	uint32_t hash = 0;
	int32_t parent = -1;
	Transform transform, parent_relative, skinning_inverse;
	std::string name;  // its own (a piece of a VAT model, vat.h), else empty
};

// A10e. arAnimClothOverrides: while one of `clips` plays, the piece goes by another ClothDefinition, blended over `blend` seconds.
struct ClipCloth {
	std::vector<int32_t> clips;
	int32_t cloth = -1;
	float blend = 0;
};

struct LookMaterial {
	uint32_t flags = 0;
	int32_t material = -1;  // SNO of group 57
	int32_t cloth = -1;     // snoCloth: a ClothDefinition (group 11) with the tuning, or -1
	int32_t cloth_fine = -1;              // A10e: snoHighQualityClothOverride
	std::vector<int32_t> cloth_mounted;   // A10e: arMountedClothOverrides, by the kind of the mount (-1: none of its own); empty when none has
	std::vector<ClipCloth> cloth_clips;   // A10e: arAnimClothOverrides
	int32_t over = -1;      // A7d: snoOverrideMaterial, laid over the material of this look, or -1
	// A7c: arVariantMaterials: the material an actor of each eVariantType has here instead (-1: none of its own); empty when none has.
	std::vector<int32_t> variants;
	int32_t effects = -1;   // A7e: snoEffectGroup, what plays about the model while it wears this look, or -1
	int32_t worn(size_t variant) const { return variant < variants.size() && variants[variant] > 0 ? variants[variant] : material; }
	bool visible() const { return flags & 1; }
};
// A7c: a look with the variant of the one that wears it: the look's place in the low 16 bits, ActorDefinition.eVariantType over them.
// What only asks which parts are there reads the low bits.
constexpr int LOOK_VARIANT_SHIFT = 16;
constexpr size_t look_place(size_t look) { return look & ((size_t(1) << LOOK_VARIANT_SHIFT) - 1); }
constexpr size_t look_variant(size_t look) { return look >> LOOK_VARIANT_SHIFT; }

struct AppearanceMaterial {
	uint32_t hash = 0;
	std::vector<LookMaterial> looks;  // one per look
};

// A11. A hardpoint: a named place on the model (hp_head, hp_weapon_r...), in model space, on a bone.
struct Hardpoint {
	uint32_t hash = 0;  // DJB2 of the lower-cased name
	int32_t bone = -1;
	Transform transform;  // model space (bind pose)
	bool ignore_parent_orientation = false;
};

// A10. A cloth proxy (`ptClothData`): particles that follow the skeleton (kinematic) or are
// simulated, constraints between them, collision capsules on bones, and the skeleton bones that
// follow particles (they skin the visible cloth).
// A10b. A capsule: a segment along its local X, `height` long, centred on `local.p`; radius1 at
// the -X end, radius2 at the +X end.
struct ClothCapsule {
	int32_t bone = -1;
	Transform local;  // relative to the bone
	float radius1 = 0, radius2 = 0, height = 0, friction = 0;
};
// A10d. A plane on a bone: the cloth stays on the side its local Z points to (the ground under a skirt).
struct ClothPlane {
	int32_t bone = -1;
	Transform local;
	float friction = 0;
};
struct Cloth {
	std::string name;
	uint32_t vertex_count = 0, kinematic_count = 0;
	std::vector<float> bind;      // 3 per vertex, model space
	std::vector<float> inv_mass;  // per vertex; 0: kinematic
	std::vector<int32_t> drivers; // 4 per vertex, skeleton bones (-1 none)
	std::vector<float> weights;   // 4 per vertex
	std::vector<int32_t> follower;  // per vertex: the skeleton bone that follows it, or -1
	std::vector<int32_t> tangent;   // per vertex: a neighbour giving the follower bone's direction
	std::vector<int32_t> parent;    // per vertex: the next particle towards its kinematic root, or -1
	std::vector<int32_t> root;      // per vertex: its kinematic root particle, or -1 (A10c)
	std::vector<float> tether;      // per vertex: the path length to the root along parents
	std::vector<uint32_t> constraints;  // pairs of vertices
	std::vector<float> lengths;         // per constraint
	std::vector<uint8_t> kinds;         // per constraint: 0 warp, 1 weft, 2 shear, 3 bend (ptWarpClusters...)
	std::vector<int32_t> levels;        // per vertex: steps to its kinematic root (ptLevels)
	std::vector<float> blend;           // per vertex: ptBlendWeights, how much the spring to the animation has of it
	std::vector<float> anim;            // per vertex: ptAnimBlendFractions, the animation's share of where it is
	std::vector<uint32_t> triangles;
	std::vector<ClothCapsule> capsules;
	std::vector<ClothPlane> planes;
};

struct Appearance {
	int32_t id = 0;
	std::string name;
	std::array<float, 3> center{0, 0, 0}, extent{0, 0, 0};  // aabbBounds
	std::vector<Chunk> chunks;
	std::vector<Bone> bones;
	std::vector<uint32_t> looks;  // name hashes
	std::vector<AppearanceMaterial> materials;
	std::vector<Hardpoint> hardpoints;
	std::vector<Cloth> cloth;

	// From a record read with the payload at hand (RecordReader::external). Throws FormatError.
	static Appearance from_record(int32_t id, const std::string &name, const json::Value &record);
	size_t lod_count() const;
};

// A drawable piece: one sub-object of one LOD, its segments joined.
struct Mesh {
	int32_t chunk = 0, sub_object = 0;
	int32_t material = -1;  // material SNO for the chosen look; -1 none
	int32_t over = -1;  // A7d: the material laid over it in this look, or -1
	bool visible = true;    // the sub-object is drawn in the chosen look
	std::vector<float> positions, normals, uv0;  // 3, 3 and 2 per vertex
	std::vector<float> tangents;                 // 4 per vertex (xyz unit, w = +-1), or empty
	std::vector<float> uv1, uv2, uv3;            // 2 per vertex, or empty: only when asked for (build_meshes)
	std::vector<uint8_t> colors;                 // 4 per vertex, or empty
	std::vector<uint16_t> joints;                // 4 per vertex, skeleton bone indices, or empty
	std::vector<float> weights;                  // 4 per vertex, summing to 1, or empty
	std::vector<uint32_t> indices;
	struct Shape {  // how far each vertex and its normal go when the shape is whole (vat.h)
		std::string name;
		std::vector<float> positions, normals;  // 3 per vertex; normals or empty
	};
	std::vector<Shape> shapes;
};

// A2b. How tangents run against the UVs, over triangles with a usable UV area: T along +U, and
// whether w * cross(N, T) runs along +V (glTF's convention) or -V.
struct TangentCheck {
	size_t triangles = 0, t_along_u = 0, b_along_v = 0, b_against_v = 0;
};
TangentCheck check_tangents(const Mesh &m);

struct MeshStats {
	size_t unknown_formats = 0, bad_ranges = 0, bad_indices = 0, bad_bones = 0;
	size_t effects = 0;                  // meshes left out as effect overlays (A9e, appearance_glb)
	size_t no_material = 0, hidden = 0;  // sub-objects not drawn: no material (A6a), hidden in the look
};

// Builds the meshes of one LOD (clamped to the chunk's last) for one look. Throws FormatError
// when a buffer lies outside the payload.
std::vector<Mesh> build_meshes(const Appearance &a, const Bytes &payload, size_t lod = 0, size_t look = 0, MeshStats *stats = nullptr,
							   bool more_uvs = false);

// A6: a material's textures by slot (eShaderTex), from a MaterialDefinition record.
struct MaterialTexture {
	int32_t slot = 0, texture = -1;  // texture SNO (group 44)
	float u_scale = 1, v_scale = 1;  // tMatTex.ptTexAnim[0].flUScale, flVScale: how often it repeats
	std::string name;
};
std::vector<MaterialTexture> material_textures(const json::Value &material_record);
// Slots measured from texture names (A6): 1 colour, 3 normal, 62 roughness, 63 metalness, 81 AO.
const int32_t SLOT_COLOR = 1, SLOT_NORMAL = 3, SLOT_LAYER1_COLOR = 11, SLOT_SHAPE_MASK = 12;
// A9n: an effect surface's two noises; 94 stands in for an empty 97.
const int32_t SLOT_EFFECT_NOISE1 = 97, SLOT_EFFECT_NOISE1B = 94, SLOT_EFFECT_NOISE2 = 98;

// A8. A material's shader and run-time values (tUberMaterial): the shader map SNO (group 56?) and
// named values, each a SNO of MaterialValue (the name says what it is): scalars and RGBA vectors.
const uint32_t MATERIAL_BY_DAY = 0x1000;   // A9w (HYPOTHESIS): MaterialDefinition.dwFlags, its curves are read at the time of day
struct MaterialParams {
	uint32_t flags = 0;
	int32_t shader = -1;
	std::string shader_name;  // filled when the reader names SNOs
	std::vector<MaterialTexture> textures;
	std::map<int32_t, float> scalars;                 // MaterialValue SNO -> value
	std::map<int32_t, std::array<float, 4>> vectors;  // MaterialValue SNO -> RGBA
	std::map<int32_t, std::string> value_names;       // MaterialValue SNO -> name, when named
	// A9w. The values that go by the time of day: MaterialValue SNO -> keys (time from midnight 0-1; value or RGBA).
	std::map<int32_t, std::vector<std::pair<float, std::array<float, 4>>>> by_day;
	MaterialParams at(float tod) const;               // the same with those values as they are at that time
	// A7d. The values that go by the material's own time: as by_day, over flDuration (`seconds`); dwFlags 0x800: it begins again.
	std::map<int32_t, std::vector<std::pair<float, std::array<float, 4>>>> by_time;
	float seconds = 0;
	MaterialParams when(float part) const;            // the same with those values as they are at that part of it, 0 to 1
	int32_t texture(int32_t slot) const;              // the texture SNO in `slot`, or -1
	const std::array<float, 4> *vector(int32_t value) const;
};
MaterialParams material_params(const json::Value &material_record);
// A7d (HYPOTHESIS). `over` laid over `base`: its shader, and each picture and value it names; what it leaves out is the base's.
MaterialParams laid_over(const MaterialParams &base, const MaterialParams &over);

// What a shader takes for a material value the material leaves out, by the value's name: one number
// or up to four. From ShaderDefinition.ptPasses[]: tUsedScalarMaterialValues,
// tUsedVectorMaterialValues and tUsedStaticBranchMaterialValues (snoMaterialValue, flDefaultValue or
// vDefaultValue); the first pass that names a value counts.
using ShaderDefaults = std::map<std::string, std::vector<float>>;
ShaderDefaults shader_defaults(const json::Value &shader_record);
// A9ac (HYPOTHESIS). A shader that draws solid surfaces (every pass of eRenderLayer 0, 14 or 34) and whose passes, but those of
// layer 34, name no texture slot (ptPerms[].tPrograms[].ptResourceSlot) and no material value: it has nothing to paint with.
// A9ae: neither has one whose passes only bend (layer 4) or blur (23) what is drawn already.
bool shader_paints_nothing(const json::Value &shader_record);
// The shader of a shader map: hOptionalShaderMapFields' snoHighDefault, else Med, else Min; or -1.
int32_t shader_of_map(const json::Value &shader_map_record);

// MaterialValue SNOs used by the viewer (names from the records, A8).
const int32_t MV_HAIR_ROOT = 312177, MV_HAIR_MID = 860736, MV_HAIR_TIP = 312178;
const int32_t SLOT_HAIR_ALPHA = 19, SLOT_HAIR_GRADIENT = 96, SLOT_ROUGHNESS = 62, SLOT_METALNESS = 63, SLOT_AO = 81, SLOT_EMISSIVE = 86, SLOT_EMISSIVE_GRADIENT = 89, SLOT_GLASS_MASK = 108;
const int32_t MV_COLOR_GLOBAL_TINT = 151905;
// A9i. A crystal material: its shader map's name says "crystal", or it lists the value "Crystal
// Mask Bias" (a cloth twin of a crystal material: druM_stor199_TRS_cloth_mat) under a shader that
// does not say "emissive" itself (SpiM_stor214_HLM_feather_mat keeps its light).
bool is_crystal_material(const MaterialParams &mp);
// 10 M10/M11. hero_opaque_skin slots: skin mask, a second (darker) colour, freckles, vitiligo.
const int32_t SLOT_SKIN_MASK = 145, SLOT_SKIN_COLOR2 = 234, SLOT_SKIN_FRECKLE = 235, SLOT_SKIN_VITILIGO = 236;

// A11a. A hardpoint's name from its hash, when known; else "".
const char *hardpoint_name(uint32_t hash);

}  // namespace sw::game
