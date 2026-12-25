// Actors (SNO group 1, ActorDefinition), the parts the model viewer uses (docs/07 A12): the
// appearance an actor shows and its add-on appearances, drawn on the same skeleton.
#pragma once

#include <cstdint>
#include <array>
#include <functional>
#include <map>
#include <string>
#include <vector>

#include "../json.h"
#include "model_export.h"  // SkinTint (10 M11)

namespace sw::game {

class SnoStore;
class TypeDefs;

const int32_t ACTOR_GROUP = 1;

struct ActorAddOn {
	uint32_t type = 0;       // gbidAddOnType
	int32_t appearance = -1;
};
// A13. A loadout of an NPC actor (ptNPCData[0].ptLoadOuts[]): items (group 73) in each hand.
struct ActorLoadout {
	int32_t main_hand = -1, off_hand = -1;
};
// A14. A look generated for an NPC: one component id per component type (head, torso, legs, helm).
struct NpcLook {
	uint32_t name = 0;
	std::vector<uint32_t> components;
};
struct ActorInfo {
	int32_t id = -1;
	int32_t npc_set = -1;             // ptNPCData[0].snoNPCComponentSet (group 2)
	std::vector<NpcLook> npc_looks;   // ptNPCData[0].tGeneratedLooks
	std::string name;
	int32_t appearance = -1;  // snoAppearance
	std::vector<ActorAddOn> addons;  // arActorAppearanceAddOnEntries
	std::vector<ActorLoadout> loadouts;
	std::vector<int32_t> anim_sets;  // 10 M5: arAnimSets (AnimSetDefinition SNOs), in order
	bool woman = false;               // ptMonsterData[0].eGender 1; a hero's is told by the appearance (is_woman)
};

// 10 M5. An AnimSetDefinition's ptPowerEntryList: (snoPower, snoAnim) pairs, in order. The
// powers named AnimKey_* are the movement and pose keys (AnimKey_Neutral, _Walk, _Run, ...).
// `woman`: an entry's snoFemaleOverrideAnim is taken before its snoAnim, when it has one.
std::vector<std::pair<int32_t, int32_t>> anim_set_entries(const json::Value &set, bool woman = false);
// Whether the actor moves by the women's clips: eGender 1, or a hero whose body is "<cls>F_base00".
bool is_woman(SnoStore &store, const ActorInfo &actor);
// An actor's animations by power name, over its anim sets in order: the first set that names a
// power wins.
std::map<std::string, int32_t> actor_animations(SnoStore &store, const TypeDefs &defs, const ActorInfo &actor, int weapon_class = 0);

// 10 M8. A player hero's body, by our own rule (the game keeps the look on the account): the
// class's base appearance ("<prefix>_base00", the actor's snoAppearance: the skeleton and bare
// body), then face P01, hair H01, the beard (B##, hero_style.beard, when chosen), the jewelry
// (jwl##_<prefix>, hero_style.jewelry, when chosen) and the starter armour
// base01 TRS, GLV, LEG, BTS. Parts missing from the TOC are left out. Group 9 names.
struct HeroPart {
	std::string name;
	int32_t appearance = -1;
};
// 10 M12: the face and hair style picked on the customization screen: FaceDefinition (group 140)
// and HairStyleDefinition (group 138) dwSubObjectStyle, read as the number of the hero's
// <prefix>_P<nn> and _H<nn> parts (our reading: warF_P00..P03 for 4 faces, warF_H00..H19 for 20
// hair styles). -1: the default part (P01, H01). armour false: the body without its armour set
// (the customization screen shows the hero so until E is pressed).
struct HeroStyle {
	int face = -1;
	int hair = -1;
	bool armour = true;
	// the beard: the B## part (FacialHairDefinition unk_2ab2122, 2 to 9); 0 or less, none
	int beard = -1;
	// the jewelry: JewelryDefinition (group 119) dwSubObjectStyle, the appearance
	// "jwl<nn>_<prefix>" (32 per class and body type; its sub-objects are of type 6 and 7, with
	// style nn); below 0, none
	int jewelry = -1;
	// 10 M15. The wardrobe: per ARMOUR_SLOTS slot, an item's dwComponentStyle, the number of the
	// part <prefix>_<family><nn>_<slot> (base02, sets51, stor150; the number alone picks it). 0: the
	// default set (no helm); below 0: nothing in that slot.
	std::array<int, 5> armour_style{0, 0, 0, 0, 0};
};
extern HeroStyle hero_style;
// 10 M8: the armour a hero starts with. HYPOTHESIS: it is the set named by the first appearance of
// the actor's first AppearanceSet (ActorDefinition.arAppearanceSets[0] -> AppearanceSetDefinition.
// arAppearances[0], group 152): "stor196" for BarbM_Armor (actor 176832 -> 1674011 ->
// barM_stor196_TRS). SorcF_Armor (1674035) and PalM_Armor (2108258) begin with a body part
// ("sorF_P00", "palM_p00"), which names no set. Empty: our own pick
extern std::string hero_start_set;

// 10 M15. The armour slots, as part name endings.
inline constexpr const char *ARMOUR_SLOTS[5] = {"_hlm", "_trs", "_glv", "_leg", "_bts"};
// The armour items a hero can wear, per slot: one per style (the first item with that style),
// those whose part this hero has.
struct WardrobeItem {
	int32_t item = -1, style = 0, appearance = -1;
	std::string item_name, part_name;
	std::vector<int32_t> dyes;  // ptInitialDyes, in order, the empty ones left out
};
std::array<std::vector<WardrobeItem>, 5> wardrobe(SnoStore &store, const TypeDefs &defs, const ActorInfo &hero);

// 10 M15. Held and worn items for a player class (fUsableByClass[class]), one per item actor:
// main hand (weapons), off hand (shields, foci, totems and one-handed weapons) and back
// (CosmeticBack trophies). `appearance` is left -1 (item_look gives it).
struct GearItem {
	int32_t item = -1;
	std::string item_name, actor_name, type_name;
};
std::array<std::vector<GearItem>, 3> wardrobe_gear(SnoStore &store, const TypeDefs &defs, int player_class);

// 10 M16. Mounts and companions from the items: [0] mounts (MountItem: target = its snoMount actor),
// [1] mount armour (HorseArmor, CatArmor) and [2] trophies (Trophy): target = the appearance named
// as the item's actor, a model on the mount's own skeleton or hung at its hp_trophy points;
// [3] companions (CompanionItem: target = its snoCompanion actor). body: "horse", "cat",
// "chimera" or "" (what a mount is, what an armour fits). One entry per target.
struct MountGearItem {
	int32_t item = -1, target = -1;
	std::string item_name, type_name, target_name, body;
};
std::array<std::vector<MountGearItem>, 4> mount_gear(SnoStore &store, const TypeDefs &defs);

// 10 M16. A hero's riding clips for a kind of mount (eActorMountType: 0 horse, 1 cat, 2 chimera):
// the class's "<cls>_mount..." AnimSetDefinition of that type, its power keys (AnimKey_Neutral_Mount,
// AnimKey_Walk_Mount, AnimKey_Trot, AnimKey_Cantor, AnimKey_Gallop, ...) to clips, the female
// override for a female hero. anim_set -1 when the class has none.
struct RiderAnims {
	int32_t anim_set = -1;
	std::string set_name;
	std::map<std::string, int32_t> anims;
};
RiderAnims rider_anims(SnoStore &store, const TypeDefs &defs, const ActorInfo &hero, int mount_type);

// 10 M15. The game's wardrobe pose for a hero holding `main` and `off` (item SNOs, 0 for none):
// the weapon class of the pair (the item types' eWeaponClass, combined as read from the
// AnimSetDefinitions' ptWeaponClasses), the class's "<cls>_<code>_ui_wardrobe" set (group 8) that
// lists it, and that set's ui_wardrobe_idle clip (snoFemaleOverrideAnim for a female hero). Its
// keys put the weapon bones in the hands. anim -1 when none fits.
const int32_t ANIM_SET_GROUP = 8;
struct WardrobePose {
	int weapon_class = 0;
	int32_t anim_set = -1, anim = -1;
	std::string set_name, anim_name;
};
WardrobePose wardrobe_pose(SnoStore &store, const TypeDefs &defs, const ActorInfo &hero, int32_t main, int32_t off);

std::vector<HeroPart> hero_body(SnoStore &store, const ActorInfo &actor);

// 10 M10. The skin of a hero's body. Some base bodies (Spiritborn, Paladin) carry a stand-in
// material whose colour texture is "black"; the skin itself is a hero_opaque_skin material with
// "_BOD_" textures that the face part (P##) carries on a 2-triangle quad. Our reading: the game
// puts the carrier's material on the stand-in's meshes. `carrier` -1 when there is none.
struct HeroSkin {
	int32_t carrier = -1;
	std::vector<int32_t> stand_ins;
};
HeroSkin hero_skin(SnoStore &store, const TypeDefs &defs, const std::vector<HeroPart> &parts);

// 10 M11. A player actor's look choices (ptPlayerData[0]): its class (ePlayerClass, the index into
// fUsableByClass), gender and skin colour choices (arSkinColorChoices: eBase, flHue, flSaturation,
// flValue, flDarken, rgbaUIDisplayColor, szLabel). `player_class` -1 for a non-player actor.
struct SkinColorChoice {
	SkinTint tint;            // with on = true
	std::array<uint8_t, 4> ui{};  // rgbaUIDisplayColor: the swatch
	std::string label;        // szLabel (a designer's label, not a game text)
};
struct PlayerLooks {
	int player_class = -1, gender = -1;
	std::vector<SkinColorChoice> skin;
};
PlayerLooks player_looks(SnoStore &store, const TypeDefs &defs, int32_t actor);

// 10 M11. HairColorDefinition records (group 134), by nSortOrder: rgbaColors as root, mid, tip and
// fUsableByClass. Records without three colours are left out.
const int32_t HAIR_COLOR_GROUP = 134;
// rgbaColors is stored dark, brightest, middle (10 M11): root, mid and tip are items 0, 2 and 1.
inline constexpr int HAIR_STOPS[3] = {0, 2, 1};
struct HairColor {
	int32_t id = -1;
	std::string name;
	int sort = 0;
	std::array<std::array<uint8_t, 3>, 3> colors{};
	std::array<bool, 8> usable{};
};
std::vector<HairColor> hair_colors(SnoStore &store, const TypeDefs &defs);

const int32_t ITEM_GROUP = 73;
const int32_t NPC_COMPONENT_SET_GROUP = 2;

// A14. An NPC's body from its component set (group 2): per component type (0 head "HED", 1 torso
// "TRS", 2 legs "LEG", 3 helm "HLM") one appearance on the actor's skeleton.
struct NpcPart {
	int type = -1;
	uint32_t component = 0;
	int style = -1;               // from arNPCComponentStylesPerType; -1 if the id is not in the set
	int32_t appearance = -1;
	std::string name;
	bool by_style = false;        // the appearance's _NN_ is the style (else the first of its type)
};
struct NpcBody {
	int32_t set = -1;
	std::vector<NpcPart> parts;
};
const char *npc_part_suffix(int type);  // "HED", "TRS", "LEG", "HLM", or ""
// `look`: an index into the actor's generated looks; past them (or none), each type's first component.
NpcBody npc_body(SnoStore &store, const TypeDefs &defs, const ActorInfo &actor, size_t look = 0);
NpcBody npc_body_from_set(const json::Value &set, int32_t set_id, const NpcLook *look);

// A13a. What an item looks like: its actor (ItemDefinition.snoActor) and that actor's appearance.
struct ItemLook {
	int32_t item = -1, actor = -1, appearance = -1, item_type = -1;
	std::string name;
};
ItemLook item_look(SnoStore &store, const TypeDefs &defs, int32_t item);

ActorInfo actor_from_record(int32_t id, const std::string &name, const json::Value &r);
ActorInfo load_actor(SnoStore &store, const TypeDefs &defs, int32_t id);
ItemLook item_from_record(int32_t id, const std::string &name, const json::Value &r);

// Every actor of group 1 by the appearance it shows (records without payloads).
std::map<int32_t, std::vector<ActorInfo>> actor_index(SnoStore &store, const TypeDefs &defs);

}  // namespace sw::game
