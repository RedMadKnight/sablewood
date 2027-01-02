// Exports of appearances for checking and for importing elsewhere (docs/07_appearances.md, A7):
// a binary glTF (GLB) with meshes, colour textures and the skeleton as a skin, and a software
// render to RGBA for previews. By analogy with arpg-engine's d3/gltf.
#pragma once

#include <array>
#include <functional>
#include <map>
#include <optional>
#include <vector>

#include "../bytes.h"
#include "animation.h"
#include "appearance.h"
#include "sno_store.h"
#include "types.h"

namespace sw::game {

struct RgbaImage {
	uint32_t width = 0, height = 0;
	std::vector<uint8_t> rgba;
	// The same level as the game's file holds it, when it is of blocks a graphics card reads
	// (texture_rgba): block_kind 1, 2, 3, 4, 5 or 7 for BC1..BC7 (0: none), and what `rgba` summed to
	// when it was read. export_glb writes the blocks instead of a PNG while the sum still holds,
	// that is while nothing was baked into the pixels (blocks_stand).
	std::vector<uint8_t> blocks;
	std::vector<uint8_t> smaller;  // the file's levels after it, down to 1 x 1 (smaller_levels); empty: not all there
	uint8_t block_kind = 0;
	bool srgb = false;       // the file's format says so (docs/05): a shader of the game reads it brought to linear
	uint64_t rgba_sum = 0;
};
uint64_t pixel_sum(const std::vector<uint8_t> &rgba);
bool blocks_stand(const RgbaImage &img);
// The levels of blocks after one of w x h, `block` bytes a block: `next` gives the file's own, one after another
// (empty when there is none). The files end at 4 x 4 pixels (docs/05 X2) and an engine wants them down to 1 x 1: those
// after the file's last are blocks of the last again (OURS). Empty when one is missing before that.
std::vector<uint8_t> smaller_levels(uint32_t w, uint32_t h, size_t block, const std::vector<uint8_t> &first,
									const std::function<std::vector<uint8_t>(uint32_t w, uint32_t h)> &next);
// The MIME type export_glb gives an image of blocks, and its bytes: "SWBC", the kind (1 byte), 1 when the
// smaller levels follow (1 byte), two zero bytes, width and height (u32 little-endian), then the blocks.
extern const char *const BLOCKS_MIME;

// 4x4 column-major matrices.
using Mat4 = std::array<float, 16>;
Mat4 transform_matrix(const Transform &t);
Mat4 mat_mul(const Mat4 &a, const Mat4 &b);
Mat4 mat_inverse(const Mat4 &m);  // general inverse; identity when singular

// The bind pose: each bone's model-space matrix from parent_relative, parent first (A5).
std::vector<Mat4> bone_world_matrices(const Appearance &a);

// A9. A material made ready for drawing: its images (RGBA8, empty when missing) and how it draws.
enum class AlphaMode { Opaque, Mask, Blend };
struct DrawMaterial {
	std::string shader;      // shader map name, from the material record (A8)
	std::string name;        // the material's own name, when the TOC has it
	bool own_color = false;  // A9e: slot 1 holds a texture (`color` may be slot 11 standing in, A9g)
	bool shaped = false;     // A9e: slot 12 holds a shape mask
	bool effect = false;     // A9e: an effect's surface: a "vfx_" shader, or an effect's own values
	bool painted = false;    // A9n: `color` is the effect's mask, noises and gradient put together
	RgbaImage color;         // slot 1; hair shaders: tinted by the gradient (A9b); alpha as stored
	RgbaImage normal;        // slot 3; BC5 X, Y with Z rebuilt (A9c)
	// Ambient occlusion (81), roughness (62) and metalness (63), each as the file's own one-channel blocks, or a
	// number when it is even (`apart`); else packed as glTF does it: R, G and B of `orm`.
	bool apart = false;
	RgbaImage ao, rough, metal;
	float rough_even = 0.8f, metal_even = 0;
	RgbaImage orm;
	RgbaImage emissive;      // slot 86
	std::array<float, 3> emissive_factor{1, 1, 1};  // A9k: the light's strength and colour, linear
	std::array<float, 4> tint{1, 1, 1, 1};  // Color Global Tint, when set
	AlphaMode alpha = AlphaMode::Opaque;
	float cutoff = 0.5f;
	bool double_sided = false, unlit = false;
	bool never_drawn = false;  // A9h: bit 8 of the record's dwFlags
	bool paints_nothing = false;   // A9ac: its shader reads neither a picture nor a value
	bool stuff = false;      // A9ad: a gem or a liquid: `tint` its colour, `behind` the one with the light behind it
	std::array<float, 3> behind{0, 0, 0};
	float rough_scale = 1;   // A9ad: times the roughness picture
	bool even_rough = false; // A9ad: the roughness is `rough_even`, whatever picture is named
	bool bare = false;       // A9j: the record names no texture in any slot
	float uv_scale = 1;      // A9g: tiling of the colour texture (KHR_texture_transform), 1 for none
	std::vector<float> by_day;   // A9w: emissive_factor at each hour from midnight, 24 times three; empty when it stays
	float soft_near = 0;     // A9p: metres over what lies under it in which it fades out, 0 for none
	bool by_vertex = false;  // A9q: see-through as an effect or a fog is, whose vertices say how much of it shows
	float shown = -1;        // A9q: a fog's "Alpha Brightness Global", -1 where the record names none
	// A7d. A material laid over the one of the look, worn from the moment the look is: how it changes over `seconds`, as OVER_ROWS rows of
	// four numbers for each of `steps` moments: the threshold, the swipe, the strength of the edge's light; the three bands' widths; the
	// light's colour (linear); the colour of each band (linear). Empty: nothing of it changes and nothing dissolves.
	struct LaidOver {
		int32_t material = -1;
		int dissolves = 0;       // 0 no, 1 by one picture and with bands of colour, 2 by two pictures the swipe mixes
		bool by_place = false;   // its picture lies by the place on the body at rest, not by the mesh's own UVs
		bool again = false;      // it begins again after `seconds`
		float seconds = 0;
		int steps = 0;
		std::vector<float> rows;
		RgbaImage mask, noise;   // slots 94 and 46
		float mask_scale[2] = {1, 1}, noise_scale[2] = {1, 1}, light_scale[2] = {1, 1};
	} over;
};
const int OVER_ROWS = 6;
const int32_t SLOT_DISSOLVE = 94, SLOT_DISSOLVE_NOISE = 46;

// A9f. A shadow proxy ("shadowProxy..." shader): a rough hull the game draws only into shadow
// maps. World props carry one next to their real mesh; it is never drawn here.
bool is_hero_skin_shader(const std::string &shader);
bool is_shadow_proxy(const DrawMaterial &m);
// A9h. Level helpers the game never shows: a material named "..._Invisible" (e.g.
// UberKit_WallABlue_Invisible, the look scenes ask of UberKit_Cube_4m), or one with bit 8 in its dwFlags;
// A9ac: or one whose shader has nothing to paint with ("fxMesh", "DoNotRender", "invisibleWithShadows").
bool is_invisible(const DrawMaterial &m);
// A9h. A mesh with no picture of its own that the game draws another way: the light round a thing pointed at
// ("..._highlight_only"), or a rim in the ground's own picture ("..._global_vtex_..."). Ours came out white.
bool is_mark_or_ground(const DrawMaterial &m);
// A9ac (HYPOTHESIS). A see-through surface with no colour of its own that we cannot draw yet: the faint light where a quest's thing is
// to be put ("..._Keyhole": "Alpha Brightness Global" 0.05, "Color Intensity" 0) and the dark in the films ("Obscurer"). Came out white.
bool is_veil(const DrawMaterial &m);
// Whether a material of the appearance, in any of its looks, is such a one: its model kept by an earlier version is not right.
bool has_mark_or_ground(SnoStore &st, const TypeDefs &defs, const Appearance &a);
// A9q. Whether the alpha of the mesh's vertex colours is anything but whole: a fog's sheet is 0 at its edges.
bool fades_by_vertex(const Mesh &m);
// A9q (HYPOTHESIS). The share of its picture's alpha a fog shows, "Alpha Brightness Global"; -1 for any other surface.
float shown_of(const MaterialParams &mp);
// Whether a model has a see-through surface that A9q may draw another way than an earlier version did.
bool has_faded_surface(SnoStore &st, const TypeDefs &defs, int32_t id);
// Whether a model has a glow whose strength stands under the scenery's name (A9k), which an earlier version did not read.
bool has_named_glow(SnoStore &st, const TypeDefs &defs, int32_t id);
// A9w: whether a surface's light goes by the time of day, or is a window's with a mask of its panes.
bool has_day_glow(SnoStore &st, const TypeDefs &defs, int32_t id);
// A9h. A whole appearance that only blocks light ("ShadowBlocker_...", "Ambient_Light_Blocker...").
bool is_shadow_blocker(const std::string &appearance_name);

// A9e. An effect overlay: a "vfx_" shader without a colour texture (e.g. vfx_actor_weaponShell,
// an enchantment shell around a weapon). The game draws it only while its effect runs; we leave it
// out when the model also has ordinary meshes.
bool is_effect_overlay(const DrawMaterial &m);
bool is_shape_form(const DrawMaterial &m);
// A9j. An empty shell: a "..._hollow" hero shader with no texture in any slot. The rogue's heads
// (rogM_P00 to P03) carry one, lambert1_skin, over the cheeks, chin and neck, the same mesh other
// heads draw as stubble with hero_hair. Drawn plain it was a white mask over the face.
bool is_empty_shell(const DrawMaterial &m);
// A9i. A picture with no colour in it: a mask, whatever format holds it.
bool is_grey(const RgbaImage &img);
// A9k (HYPOTHESIS). The light's factor over slot 86: "emissive multiplier", the scenery's "Env Emissive Multiplier" (1 when not listed)
// times "emissive color" (white when not listed), whatever "emissive color lerp" says, within
// glTF's 0 to 1; also times "Emissive Texture Multiplier" (1 when not listed); A9l: a glass's own "color".
// A9ab: `through`, the colour the surface lets through, when its shader has one.
std::array<float, 3> emissive_factor(const MaterialParams &mp, const std::array<float, 3> *through = nullptr);
// A9ab. "Translucency Color" of a surface whose shader lists it and no "emissive color": the colour of the light in slot 86.
// (The same window stands twice in the files, Frac_Buildings_Glass_Window_A and _B, with the same pictures and the same colour:
// A's shader has "emissive color", B's has not, and B has the colour here.)
std::optional<std::array<float, 3>> color_let_through(const MaterialParams &mp, const ShaderDefaults &defaults);
// A9ac (HYPOTHESIS). Whether a shader, by its own record, has nothing to paint with (see shader_paints_nothing). Kept; false when unreadable.
bool paints_nothing(SnoStore &store, const TypeDefs &defs, int32_t shader_map);
// Whether a model has a material that A9ab, A9ac or A9ad draws another way than an earlier version did.
bool has_shader_look(SnoStore &st, const TypeDefs &defs, int32_t id);
// A9l (HYPOTHESIS). "Emissive Color Source" 1 with a texture in slot 11: that texture is the
// light's colour, slot 86 only how strong it is.
bool has_emissive_source(const MaterialParams &mp);
// A9l. `mask` coloured by `color`, repeated u_scale by v_scale times over it.
void color_emissive(RgbaImage &mask, const RgbaImage &color, float u_scale, float v_scale);
// A9m. A material's named value: a scalar, or `other`; a colour, or null.
float named_scalar(const MaterialParams &mp, const char *name, float other);
// The defaults of a shader map's shader, read once each and kept (safe from any thread that may read
// the store). Empty when there is none.
const ShaderDefaults &map_defaults(SnoStore &store, const TypeDefs &defs, int32_t shader_map);
const std::array<float, 4> *named_vector(const MaterialParams &mp, const char *name);
// A9m (HYPOTHESIS). `mask` coloured by a gradient: its brightness picks the column, `row` (0 the
// top, 1 the bottom) the row.
void gradient_emissive(RgbaImage &mask, const RgbaImage &gradient, float row);
// A9n (HYPOTHESIS). An effect surface's picture: alpha is the mask times two noises, the colour comes
// from the gradient along that product (or, without `along`, from `color` as a picture).
struct EffectNoise {
	const RgbaImage *image = nullptr;
	float u_scale = 1, v_scale = 1, to_white = 0;
};
struct EffectPaint {
	const RgbaImage *mask = nullptr, *color = nullptr;
	float mask_u = 1, mask_v = 1;
	EffectNoise noise[2];
	bool along = false;
	float row = 0, alpha = 1, intensity = 1;
	float gain = 1;  // times the level: it moves the colour along the gradient and the opacity
};
RgbaImage effect_picture(const EffectPaint &e);
// A9o (HYPOTHESIS). A "multimat" mask: zone 0 where it is black, 1 to 4 where red, green, blue and
// alpha are; each is laid over the ones before it. The zones' colours (linear) in one picture, and
// one number a zone as grey.
RgbaImage zone_colors(const RgbaImage &mask, const std::array<std::array<float, 3>, 5> &colors);
RgbaImage zone_values(const RgbaImage &mask, const std::array<float, 5> &values);
// Every row of the gradient is the same, so its row need not be known.
bool rows_alike(const RgbaImage &gradient);
// The shader's gradient colours its light: an emissive shader, and not one whose gradient serves a
// dissolve's edge, an iridescent sheen or a colour noise.
bool is_gradient_light(const std::string &shader);

// GLB bytes. `materials` maps a material SNO to how it draws (images become PNGs); a material
// not in it is plain grey. The model is rotated from the game's Z-up to glTF's Y-up at the root.
// `clips` become glTF animations on the skeleton's bone nodes (skinned models only).
Bytes export_glb(const Appearance &a, const std::vector<Mesh> &meshes, const std::map<int32_t, DrawMaterial> &materials,
				 const std::vector<Clip> &clips = {}, size_t look = 0);

// The glTF node name of skeleton bone `i` ("bone_<i>_<hash>"); Godot keeps it as the bone name.
std::string bone_name(const Bone &b, size_t i);

// A7a: whether a colour texture cuts out (more than 0.5% of its pixels below alpha 128).
bool is_cutout(const RgbaImage &img);
// A9a: how a shader map's name says to draw (alpha, sides, lighting).
void shader_draw_mode(const std::string &shader, DrawMaterial &m);

// An orthographic render looking from the front-left, above (Z up), lit from the camera's
// side. `color` maps a material SNO to its colour texture; meshes without one are grey.
RgbaImage render_preview(const std::vector<Mesh> &meshes, const std::map<int32_t, RgbaImage> &color, uint32_t size = 512);

// Loading: an appearance with its payload (throws NotFoundError when the record or payload is
// not stored here, FormatError on bad data), and a material's colour texture at its largest level
// stored here (nullopt when there is none).
Appearance load_appearance(SnoStore &store, const TypeDefs &defs, int32_t id, Bytes &payload);
std::optional<RgbaImage> material_color(SnoStore &store, const TypeDefs &defs, int32_t material);
// The whole material (A9). `pbr` false: the colour image only, for speed.
// `over`: the material laid over it (A7d), or -1.
DrawMaterial draw_material(SnoStore &store, const TypeDefs &defs, int32_t material, bool pbr = true, int32_t over = -1);
// A9p: a material laid softly on what is under it ("gsoft" shaders; those that dissolve use the slot otherwise), and its
// colour given the mask's red as alpha.
bool lies_softly(const std::string &shader);
void soft_sheet(DrawMaterial &d, const RgbaImage &mask);
float soft_distance(float distance, float power);
// Largest texture side texture_rgba returns (a smaller mip is taken), 0 for no limit. For views
// with many models (scenes), to keep GPU memory down.
extern thread_local uint32_t texture_max_size;   // of the thread that asks: two read beside each other
// 10 M10. A hero's hair colour: a HairColorDefinition's (group 134) rgbaColors, read as root, mid
// and tip in sRGB (our reading). Used for hair materials with no colour texture and no root or
// tip values of their own (the hero_hair shaders). Default: 002DarkBrown (1292299).
extern std::array<std::array<uint8_t, 3>, 3> hero_hair_color;
// 10 M11. A hero's skin colour: one of a player actor's arSkinColorChoices (HYPOTHESIS, our own
// reading). `base` picks the hero_opaque_skin colour texture: 0 slot 1, 1 slot 234 (the darker
// body), 2 slot 235 (freckles), 3 slot 236 (vitiligo); a missing one falls back to slot 1. Each
// texel's HSV (sRGB) is shifted: hue + `hue` turns, saturation + `saturation`, value + `value`
// (clamped); then the linear colour is multiplied by `darken`. The skin mask (slot 145, red)
// blends the shifted colour over the base texture. `on` false: the textures are left as they are.
struct SkinTint {
	bool on = false;
	int base = 0;
	float hue = 0, saturation = 0, value = 0, darken = 1;
};
extern SkinTint hero_skin_tint;
// 10 A14. A generated person's own shade (GlobalNPCCustomizationData.arSkinColorList[nSkinColor]) on the npc_*_skin shaders; off: as stored.
extern SkinTint person_skin_tint;
// A townsperson's hair colour (tColorSet.nHairColor of his look: a place in the globals' arHairColorList), root, mid, tip.
struct PersonHair {
	bool on = false;
	std::array<std::array<uint8_t, 3>, 3> color{};
};
extern PersonHair person_hair;
// 10 M12. A hero's eye colour, makeup and markings, baked into its textures (our own reading of the
// records; the game's shaders are not followed).
// - Hero_Eye materials: the iris (slot 1, its alpha the disc, scaled to EYE_IRIS_SCALE around the
//   UVs' middle) is laid over the sclera (slot 11),
//   always; with `eye` the iris's grey is coloured from iris_inner (by the pupil) to iris_outer by
//   base_eyes_irisMask (white at the rim). EyeColorDefinition rgbaIrisInner, rgbaIrisOuter (sRGB).
// - hero_opaque_skin "_HED_" materials: the makeup colour texture (MakeupDefinition snoMakeup, in
//   the head's UVs) over the colour by its alpha times makeup_intensity (flIntensity); then the
//   face marking mask.
// - hero_opaque_skin "_BOD_" materials: the body marking mask.
// A marking mask (MarkingShapeDefinition snoMaskFace, snoMaskBody) is read in red; the paint is
// MarkingColorDefinition arPaintColorSamples (linear), taken along the mask's value.
struct HeroLooks {
	bool eye = false;
	std::array<float, 3> iris_inner{}, iris_outer{};
	int32_t makeup = -1;
	float makeup_intensity = 1;
	int32_t mark_face = -1, mark_body = -1;
	std::array<std::array<float, 3>, 3> mark_paint{};
};
extern HeroLooks hero_looks;

// 07 A15. A dye (DyeDefinition, group 122) for materials with a dye mask (slot 54) and ramp (slot
// 56): arColorSamples as 10 zones of (dark, mid, bright), linear. The mask's value times 10 picks
// the zone (0: not dyed, the colour texture stays); the ramp is the place along the zone's three
// colours. id <= 0: no dye, the colour textures as they are.
const int32_t DYE_GROUP = 122, SLOT_DYE_MASK = 54, SLOT_DYE_RAMP = 56;
struct Dye {
	int32_t id = -1;
	std::string name;
	bool hidden = false;                          // fHiddenFromUI
	std::array<std::array<float, 3>, 30> samples{};
	std::array<std::array<uint8_t, 3>, 4> swatch{};  // rgbaWardrobeColorSwatch, for a picker
};
std::optional<Dye> read_dye(SnoStore &st, const TypeDefs &defs, int32_t id);
std::vector<Dye> all_dyes(SnoStore &st, const TypeDefs &defs);
extern Dye chosen_dye;
// The base_eyes_irisMask texture (named, as no material carries it).
const int32_t EYE_IRIS_MASK = 392603;
// base_eyes_irisColor and base_eyes_sclera: for Hero_Eye materials without textures of their own
// (global_eyeball_mat, 677171).
const int32_t EYE_IRIS = 390551, EYE_SCLERA = 390548;
// The iris texture's share of the eyeball's UVs (our own figure: drawn 1:1, its pupil filled the
// whole eye opening).
const float EYE_IRIS_SCALE = 0.4f;
// A texture's largest level stored here, as RGBA8; nullopt when none.
std::optional<RgbaImage> texture_rgba(SnoStore &store, const TypeDefs &defs, int32_t texture);
// A7f: the bits of ptAppearanceMaterials[].ptSOAs[].dwFlags that say in which body a part of a player's base model is seen: the druid's
// animal forms, and the shells of his death (HYPOTHESIS, by the 38 materials of druM_base00 and druF_base00: every werebear_... has the
// first, every werewolf_... the second, every ..._deathMesh the third beside its form's).
const uint32_t PART_OF_BEAR = 0x40000, PART_OF_WOLF = 0x80000, PART_OF_DEATH = 0x100000;
// The GLB of one LOD and look, colour textures included. `form`: only the parts with that bit (PART_OF_...), 0: the model as it stands.
Bytes appearance_glb(SnoStore &store, const TypeDefs &defs, int32_t id, size_t lod = 0, size_t look = 0, MeshStats *stats = nullptr,
					 bool pbr = true, const std::vector<int32_t> &animations = {}, uint32_t form = 0);

}  // namespace sw::game
