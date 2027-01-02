#pragma once
// S7. A scene (group 33): its own appearance and the props its layers place (docs/09_world.md).

#include <chrono>
#include <map>
#include <memory>
#include <set>
#include <array>
#include <functional>
#include <cmath>
#include <cstdint>
#include <string>
#include <vector>

#include "../bytes.h"
#include "../json.h"

namespace sw::game {

class SnoStore;
class TypeDefs;

const int32_t SCENE_GROUP = 33, MARKER_SET_GROUP = 24, WORLD_GROUP = 48, ACTOR_MARKER_GROUP = 1, EFFECT_GROUP_GROUP = 14,
			  PARTICLE_GROUP = 27, LIGHT_GROUP = 23, CROWD_GROUP = 172;

// W2. One placed copy of an appearance, in scene space (Z up, metres).
constexpr int NAV_WALKED = 0;         // W6u2: an eNavBehavior (HYPOTHESIS: a thing one may walk on); also where the record says nothing
// W6z: an eNavBehavior of 3 or 4 (HYPOTHESIS: the thing has no say in the ways)
constexpr bool nav_leaves_alone(int nav) { return nav == 3 || nav == 4; }

// W3w. MarkerActorData.ptNPCActorData[0]: how a person placed here looks. `random` (fRandom): drawn; else the look of his actor's
// that is called `name` (sLookName), or the components named here, with these dyes, hair and skin (tColorSet).
struct ScenePerson {
	bool random = false;
	uint32_t name = 0;
	std::vector<uint32_t> components;     // by type: head, torso, legs, helm; empty: none named
	std::vector<int32_t> dyes;
	int hair = -1, skin = -1;
};
// W3x. ptRunTimeMaterialValues of a marker (of an actor, an effect, a decal) or of its tPrefabData: what its things' materials
// take in place of their own value of that name. By MaterialValue SNO (group 81, whose records are names and hold nothing).
struct LaidValue {
	bool vector = false;
	std::array<float, 4> value{0, 0, 0, 0};
	int group = 0;                        // eLightGroup: 0 none, 1 to 4: of the weather's lightGroup (W7i)
	std::vector<std::pair<float, std::array<float, 4>>> keys;   // its curve (nPathValGraphIndex): time 0-1, tValueMin
	bool by_day = false;                  // HYPOTHESIS: nScalarFunction 8 of the curve: the time is the day's
};
using LaidValues = std::map<int32_t, LaidValue>;

struct SceneInstance {
	int32_t appearance = -1;
	uint32_t look = 0;                    // szLookName (a look hash), 0 for the default
	// W2b. tPrefabData.szLookOverride of the marker it was put down by (its own, or its prefab's): the look it has where its
	// appearance knows one of that name, whatever its own says. 0: none.
	int variant = 0;                      // A7c: its actor's eVariantType
	uint32_t look_over = 0;
	std::shared_ptr<const LaidValues> laid;   // W3x, null: none
	int look_index = 0;                   // W2a: its index in the appearance's ptAppearanceLooks, or 0
	std::array<float, 3> position{};
	std::array<float, 4> rotation{0, 0, 0, 1};  // x, y, z, w
	std::array<float, 3> scale{1, 1, 1};
	int32_t layer = -1;                   // the marker set it came from
	int32_t actor = -1;                   // W3a: placed for this actor marker, else -1
	int32_t condition = -1;               // G8: the marker's snoPhasingVisibilityCondition, else -1
	// G7: the marker it was made from (InstanceGroupInstance.snoDebugMarkerSet, nDebugMarkerIndex)
	int32_t source_set = -1, source_index = -1;
	bool fade_baked = false;              // it says itself how it fades (unk_334eb2d), also "in no group"
	int fade_group = 0;                   // G7: its fade group, else that marker's tPrefabData.nFadeGroup (eFadeMethod 3 or 4), else 0
	int fade_method = 0;                  // that marker's tPrefabData.eFadeMethod (0 when there is none)
	int hide_group = 0;                   // tIGCHideSettings.nHideGroup
	bool open = false;                    // W6t: a door whose marker says it stands open (ptDoorGizmoData[0].fDoorOpen)
	int team = -1;                        // its marker's ptMonsterActorData[0].eTeamIndex, -1: none
	std::shared_ptr<const ScenePerson> person;   // W3w, null: none
	int nav = 0;                          // W6z: eNavBehavior of a baked instance (0 where the record says nothing)
	uint32_t group_flags = 0;             // W3o: dwFlags of its baked group (ptInstanceGroups[]), 0 for a marker's
	// HYPOTHESIS: bit 0x20 is "drawn". Without it: light blockers, the cylinders inside a ring of stones, a cave's roof
	bool drawn() const { return group_flags == 0 || (group_flags & 0x20u) != 0; }
	bool no_ways = false;                 // W6z: a helper of the walk grid that has no say in it here
	bool solid = false;                   // W3t: laid by the server and walked on: its collision is ground, an actor's too
	int32_t body = -1;                    // W3t: the appearance whose collision is this one's, -1: its own
};

// W3. A marker that names an actor or appearance (snoname), placed like an instance.
// W3c. dwMarkerFlags of a marker that places a terrain stamp: a set of one height field, pressed into the scene's own.
static const int64_t MARKER_STAMP = 4;
// W3u (HYPOTHESIS). dwMarkerFlags of a marker whose thing is not seen in play: of the 487 that have it 441 are the coloured balls and
// sheets that throw light into the baked light (reflectorSphere, reflectorQuad, reflectorTube, the Sun's), the others light
// blockers, domes of sky, pins, marker locations and "..._Invisible" beings.
static const int64_t MARKER_UNSEEN = 0x8000000;

// W3n. MarkerPrefabData.arPrefabCustomizations[] {snoPrefab, arCustomizedMarkers[].tMarker}: whole markers that stand in
// place of the prefab's own of the same nID, in the prefab's frame, for this one prefab put down here.
// One whose nID the prefab does not have (16,203 of 27,456) changes nothing: those were baked and taken out of the prefab.
using PrefabChanges = std::map<int32_t, std::map<int32_t, json::Value>>;   // prefab -> nID -> marker
// The set that holds the change may have the thing among its baked instances (ptChunks) at the changed place already: then
// it is not put down again. Ours: a baked instance of the model this near (m) is it.
static const float BAKED_NEAR = 0.03f;

struct SceneMarker {
	int32_t group = -1, sno = -1;
	int type = -1;                        // eType
	int32_t id = -1;                      // nID: the marker's number in its set (quests name markers by set and number)
	std::array<float, 3> position{};
	std::array<float, 4> rotation{0, 0, 0, 1};
	std::array<float, 3> scale{1, 1, 1};
	int32_t layer = -1;
	int32_t condition = -1;               // G8: ptBase[].ptServerData[].snoPhasingVisibilityCondition, else -1
	int32_t set_condition = -1;           // G8a: its marker set's snoCampaignEnableCondition, else -1
	int32_t without = -1;                 // of a marker set: the nID of its marker that is not placed (W3f: the foe is that one)
	uint32_t look = 0;                    // ptBase[].szLookName of an actor's marker (a look hash), 0 or all ones: none named
	uint32_t look_over = 0;               // W2b: as SceneInstance.look_over, for all it puts down
	std::shared_ptr<const LaidValues> laid;   // W3x: of the marker and of its tPrefabData, for all it puts down
	int traversal = -1;                   // W6v: ptTraversalInstanceData[0].eTraversalType of a marker of eGizmoType 30, else -1
	std::vector<int32_t> links;           // W6v: ptMarkerLinks[].nMarkerID of such a marker and of a monster's
	bool monster = false;                 // it has ptMonsterActorData
	int team = -1;                        // ptMonsterActorData[0].eTeamIndex: 19 the hero's foes, 0 and 1 nobody's, 2 at his side; -1: none
	int gizmo = -1;                       // ptBase[0].eGizmoType
	int trigger = 0;                      // of a trigger's marker: 1 a sphere (reach[0]: flRadius), 2 a box (reach: wvOBB, half-sizes); 0: none
	std::array<float, 3> reach{};         // ptActorGizmoData[0].ptTriggerProximityGizmoData[0].ptProxData[0]
	bool open = false;                    // W6t: ptBase[0].ptActorGizmoData[0].ptDoorGizmoData[0].fDoorOpen
	int32_t bundle = -1;                  // W3p: unk_c339f69, HYPOTHESIS: the nID of the group marker (eType 5) it was put down with
	bool barrier = false;                 // W3p: a door that stands by a condition of its own
	bool disabled = false;                // W3p: a door's ptActorGizmoData[0].ptMarkerBaseGizmoData[0].fGizmoStartsDisabled
	bool asks = false;                    // W3p: it names a ptGizmoConditionData[0].snoGizmoCondition
	bool decal = false;                   // W11: a ptBase entry is a MarkerDecalData; then
	int32_t sort = 0;                     // its nSortPriOffset
	float angle = 0;                      // its flAngleThreshold, as it stands in the record
	bool grouped = false;                 // ptBase[0].ptServerData[0].arActorGroups names a group: something calls it by that
	std::shared_ptr<const PrefabChanges> changes;   // W3n: of a marker of a prefab, null: none
	bool changed = false;                 // W3n: a changed marker, or one within a changed prefab
	bool unseen = false;                  // W3u: dwMarkerFlags has MARKER_UNSEEN
	bool solid = false;                   // W3t: as SceneInstance.solid, of all it places
	int32_t body = -1;                    // W3t: as SceneInstance.body, of an actor's marker
	std::shared_ptr<const ScenePerson> person;   // W3w
};

// A place where the game puts out monsters (a marker of eType 50, MarkerSpawnLocData): `kind` is the hash of a name of
// the balance record SpawnLocTypes ("World_Monster_Composition_02", "Dungeon_Monster"). What a kind holds in a zone is
// in no record: the game's server knows it. The sets are "<subzone> (Population...)" and "<scene> (Population...)".
struct SceneSpawnPlace {
	uint32_t kind = 0;
	std::array<float, 3> position{};
	std::array<float, 4> rotation{0, 0, 0, 1};
	int32_t layer = -1, id = -1;
	int32_t condition = -1;               // its marker set's snoCampaignEnableCondition, else -1
	std::vector<int32_t> links;           // ptMarkerLinks, of a boss's door alone
};
// W6v2. gbidSpawnLocType "OpenWorld_Boss_DoorClicky": where the server stands the door of a boss's hall. It is linked to a
// start location within, 1.6 to 6.3 m off.
constexpr uint32_t SPAWN_BOSS_DOOR = 0xc2cb6202u;

// S9 G6. A named locator: a marker of eType 10 with no actor, its dwHash the gbid_hash of its name
// ("pop_origin", "cpd_origin", "pop_origin_1010"). In-game cutscenes place their camera rig, actors
// and props at locators (szSpawnLocatorName); they stand in the scene's "(Cameras)" layer (docs/10 M18).
struct SceneLocator {
	uint32_t hash = 0;
	std::array<float, 3> position{};
	std::array<float, 4> rotation{0, 0, 0, 1};
	int32_t layer = -1;
	int32_t kind = 10;   // eType: 10 a place, 2 a camera (MarkerCameraData), 13 a path (MarkerBakedSplineData)
	float fov = 0;       // a camera's aFOV, radians
	struct Node {
		std::array<float, 3> position{};
		std::array<float, 4> rotation{0, 0, 0, 1};
	};
	std::vector<Node> nodes;   // a path's nodes, from the marker
};

// W4. A terrain height field (a MarkerHeightFieldData marker in the "(Terrain)" layer): a grid of
// samples over the marker's vecScale (x, y metres), `density` samples per metre, as raw heights
// (texel - 0x800000) / 256; metres = raw * unit. Sample (0, 0) is at the marker's position.
struct SceneTerrain {
	std::array<float, 3> position{};
	std::array<float, 4> rotation{0, 0, 0, 1};   // the marker's quaternion (x,y,z,w); W4: the grid is in its frame
	float size_x = 0, size_y = 0;
	int density = 0;
	int samples_x = 0, samples_y = 0;      // grid points (cells + 1)
	std::vector<float> raw;               // samples_y rows of samples_x
	int material = -1;                    // snoBaseMaterial
	bool water = false;                   // W4c: a marker of type 9, a water surface
	// W4e: the triangles the game draws, as indices into the samples (three a triangle); read only
	// when has_triangles (an empty list then means nothing is drawn)
	std::vector<uint32_t> triangles;
	bool has_triangles = false;
	bool nested = false;                  // W4d: a prefab's own field, placed by the prefab's marker (may be turned)
	int32_t condition = -1;               // W6w: a nested field's, as SceneInstance.condition: the prefab's marker's
	std::vector<int32_t> layers;          // W4b: every section's baked layers (materials), each once
	// W4b: per texel over the whole field, the four heaviest layers: their weights (RGBA8,
	// summing to 255) in mask and their indices into layers in mask_ids (RGBA8).
	int mask_w = 0, mask_h = 0;
	// W4g: what is strewn over the ground (arClutter): at each sample four of {layer << 2 | which of its material's
	// biomes}, then their four weights of 255; empty where no section has any.
	std::vector<uint8_t> clutter;
	std::vector<uint8_t> mask, mask_ids;  // W4c2: a water's mask is its foams' (RGBA8 of one picture), with no ids
	float raw_at(float x, float y) const; // bilinear, scene x, y (of a field that is not turned)
	// Whether its own marker turns or tilts it: a scene's field may be so without a prefab (the ramp and the walk before
	// Kyovashad's cathedral), and is then laid by its triangles as a prefab's is.
	// Whether the game draws something of every cell of it (W4e: two triangles a cell).
	bool drawn_whole() const { return !has_triangles || triangles.size() >= size_t(samples_x - 1) * size_t(samples_y - 1) * 6; }
	bool turned() const { return std::abs(rotation[0]) > 1e-3f || std::abs(rotation[1]) > 1e-3f || std::abs(rotation[2]) > 1e-3f; }
};

// W7. A light marker (MarkerLightData in ptBase; snoname in group 23): its first key of each
// curve in tInstanceData.tStateA. Spots shine along the marker's local +Z (W7a, HYPOTHESIS).
struct SceneLight {
	int32_t condition = -1;               // as SceneInstance.condition
	int type = 0;                          // 1 point, 2 spot
	std::array<float, 3> position{};
	std::array<float, 4> rotation{0, 0, 0, 1};
	std::array<float, 3> color{1, 1, 1};   // 0-1, from pathColor (0-255)
	float intensity = 0, radius = 0;
	float falloff = 0, hotspot = 0;        // spot cone angles, radians
	float exponent = 0;                    // pathLightFalloffExponent
	float bias = 0;                        // pathFalloffBias, m
	int32_t affects = 0;                   // eAffectsGeometry
	float fog = 1;                         // flIntensityForFog: how strongly it lights fog (W12)
	int32_t sno = -1;                      // the LightDefinition
	// W7b. The curves that change, empty where one value stands: a key's time (0-1) and its value. By day (dwFlags bit 0x1000)
	// the time is that of the day, from midnight; without the bit it is a share of `period` seconds, going round from
	// loop[0] to loop[1].
	bool by_day = false;
	float period = 0;                      // nSystemDuration
	std::array<float, 2> loop{0, 1};       // pathIntensity's tLoopPointStart, tLoopPointEnd
	std::vector<std::array<float, 2>> intensities;
	std::vector<std::array<float, 4>> colors;   // time, r, g, b (0-1)
	// W7f. Pairs: the least, and what chance adds to it at most (the second is often less than the first: [0.1, 0]).
	std::array<float, 2> flicker{0, 0}, flicker_delay{0, 0};   // tFlickerAmount (a share of the light), tFlickerDelay (s)
	float dance = 0;                       // flDanceRadius, m
	std::array<float, 2> dance_delay{0, 0};                    // tDanceDelay (s)
	int hours = 0;                         // W7h: unk_56127ed: 0 always, 1 by day, 2 by night (as SceneFogVolume.hours)
	std::vector<std::array<float, 2>> radii;   // W7h: pathRadius where it changes, as `intensities`
	bool by_definition = false;            // W7h: fUseLightSNOData: what the marker says of the light gives way to its definition
	bool of_thing = false;                 // W7h: brought by a placed actor's own record, not placed itself
	int group = 0;                         // W7i: eLightGroup, 1 to 4: what the weather says of that group is laid over it
	float width = 0;                       // pathWidth of a capsule (type 3), m: how long it is
};

// W8. A particle system placed by the scene: from a particle marker (group 27) or from an effect
// group marker (group 14) whose effect items add it (TriggerEventAddObject).
struct SceneParticle {
	int32_t particle = -1;                 // ParticleDefinition (group 27)
	std::shared_ptr<const LaidValues> laid;   // W3x
	int32_t effect_group = -1;             // the effect group it came from, or -1
	int32_t condition = -1;                // as SceneInstance.condition
	std::array<float, 3> position{};
	std::array<float, 4> rotation{0, 0, 0, 1};
	float scale = 1;
};

// W8b. A crowd placed by the scene (CrowdDefinition, group 172): an effect group marker's TriggerEventAddObject names it, as
// the followers about the hall of QST_Skov_Atanos_Finale_03 (markers of the world's own sets).
struct SceneCrowd {
	int32_t crowd = -1;
	int32_t effect_group = -1;
	int32_t condition = -1;                // as SceneInstance.condition
	std::array<float, 3> position{};
	std::array<float, 4> rotation{0, 0, 0, 1};
	float scale = 1;
};

// W12. A volume of fog (FogVolumeInstanceData): a marker's own (MarkerFogVolumeData), or a FogVolumeDefinition (group 76) an
// effect adds. `scale` is half its size: Sanctuary_Eastern_Continent_S27_W09 has one of 48 x 48 m at (48, 48) of its 96 m.
struct SceneFogVolume {
	int32_t condition = -1;                // as SceneInstance.condition
	int32_t sno = -1;                      // the FogVolumeDefinition
	std::array<float, 3> position{};
	std::array<float, 4> rotation{0, 0, 0, 1};
	std::array<float, 3> scale{1, 1, 1};
	int shape = 0;                         // eShape: 0 ball, 1 box
	int hours = 0;                         // unk_56127ed: 0 always, 1 by day, 2 by night
	int64_t flags = 0;                     // dwFogFlags, not understood
	bool mask = false;                     // bUseMask: by a mask not read
	float density = 1, height = 1, noise = 0, noise_uv = 1, noise_offset = 0, emissive = 0, scattering = 0.5f, absorption = 0.1f;
	float flow_speed = 1, flow_power = 1, inner = 0.9f, direct = 1, wind = 1;
	float unk_4d7c109 = 1, unk_29ac45 = 1;
	std::vector<std::array<float, 4>> colors;   // pathHeightColor: height (0-1), r, g, b (0-1)
};

// W6r. A placed prop's own collision body (ActorDefinition.ptCollData[0]): a server prop (eType 4
// or 5) with eNavBehavior 1 and eCollisionShape 1 (wcylCollision) or 2 (aabbCollision) stands in the
// way: invisible walls (InvisibleCollider_*), snow drifts closing a road, barricades. Triggers carry
// shape 0, doors that open are eType 2 (measured on the 60 actors of the prologue's start).
struct SceneBlocker {
	int32_t actor = -1, layer = -1;
	int32_t condition = -1;                // as SceneInstance.condition
	std::array<float, 3> position{};
	std::array<float, 4> rotation{0, 0, 0, 1};
	std::array<float, 3> scale{1, 1, 1};
	int shape = 0;                         // 1 cylinder, 2 box
	std::array<float, 3> center{};         // the cylinder's base (wpBase) or the box's middle (wp)
	std::array<float, 3> extent{};         // cylinder: radius, radius, height; box: half sizes (wvExt)
	bool box_holds(const std::array<float, 3> &point) const;   // a point of the scene inside the placed box
};

// W6s. A place the game's map does not show until one has been there (actor MapSecret_Volume, 533950): a box of one metre
// about its marker, times the marker's scale. The minimap mask leaves it out, but one walks there.
struct SceneSecret {
	std::array<float, 3> position{};
	std::array<float, 4> rotation{0, 0, 0, 1};
	std::array<float, 3> scale{1, 1, 1};
};

// W6v. A traversal: a way one crosses by a deed of one's own, not by walking (a heap to crawl under, a gap
// to jump, a cliff or a ladder to climb, a slope to slide down, a rope to go along by hand). A marker of
// eGizmoType 30 whose actor carries TraversalGizmoData; its ptMarkerLinks name markers of the same set: places
// on the way (none for a jump), and last the one whose actor has ptPropData[0].fIsTraversalExit. It leads one
// way only; one that goes both ways is two of them.
struct SceneTraversal {
	int32_t actor = -1, layer = -1;
	int32_t condition = -1;                // as SceneInstance.condition, with the gizmo's own snoGizmoCondition
	int kind = -1;                         // eTraversalType: 0 jump, 1 crawl, 2 climb up, 3 climb down, 4 hand over hand, 5 slide, 6 ladder up, 7 ladder down
	float radius = 0;                      // TraversalGizmoData.flOperationRadius
	std::vector<std::array<float, 3>> way; // the gizmo's place, those on the way, the exit
};

// W10. A fade volume (a marker of eType 3 with MarkerFadeVolumeData): while the hero stands in it,
// the props of fade group `group` (tPrefabData.nFadeGroup) are not drawn: the roof and walls over
// him. HYPOTHESIS: shape 0 is a box whose half sizes are the marker's vecScale (the only shape met);
// what eBehavior (met: 0, 1, 2) changes is not known.
struct SceneFadeVolume {
	std::array<float, 3> position{};
	std::array<float, 4> rotation{0, 0, 0, 1};
	std::array<float, 3> scale{1, 1, 1};
	int shape = 0, behavior = 0;
	int32_t group = 0, layer = -1, id = -1;
};

// W3f: a living being (eType 1) with no clips of its own that wears a prefab (snoPrefabAttachment) has its looks there alone;
// its own appearance is an empty mark (Frac_Cursed_Tumor_01_Corner_2x2_01_Multistage: MrHardpoint). HYPOTHESIS: the thing
// of that prefab at its middle that has clips stands for it (..._Core_01_Dyn), and where none stands there the nearest to it
// (the weak wall of Guulrahn's jail, Guulrahn_CrackedWall_Multistage: ten pieces). Its actor, or -1.
// `read`: a record by its SNO, null when it cannot be read. `mark`: its marker in the prefab (id, place, turn, size).
int32_t prefab_core(const json::Value &actor, const std::function<const json::Value *(int32_t)> &read, SceneMarker *mark = nullptr);

// Whether a place lies more than 2 m outside a tile of this size (load_scene: a labelled layer's prefabs).
inline bool prefab_beside_tile(const std::array<float, 3> &p, float tile_x, float tile_y) {
	const float over = 2;
	return p[0] < -over || p[1] < -over || p[0] > tile_x + over || p[1] > tile_y + over;
}

struct SceneLayer {
	int32_t marker_set = -1;
	std::string name;
	size_t markers = 0, instances = 0;
	size_t ways = 0;   // W3l: its markers that lead into a named world or hold a level area
};

struct SceneLayout {
	int32_t id = -1;
	std::string name;
	int32_t appearance = -1;              // snoAppearance, the scene's own mesh
	float tile_x = 0, tile_y = 0, grid = 0;
	std::array<float, 3> bounds_center{}, bounds_extent{};
	std::vector<SceneLayer> layers;
	std::vector<SceneInstance> instances;
	std::vector<SceneMarker> markers;
	std::vector<SceneLocator> locators;   // G6
	std::vector<SceneSpawnPlace> spawn_places;
	std::vector<SceneTerrain> terrains;
	std::vector<SceneLight> lights;
	std::vector<SceneParticle> particles;
	std::vector<SceneCrowd> crowds;
	std::vector<SceneFogVolume> fogs;      // W12
	std::vector<SceneSecret> secrets;
	std::vector<SceneBlocker> blockers;    // W6r
	std::vector<SceneFadeVolume> fade_volumes;   // W10
	// W6t: the bodies of doors (actors with DoorGizmoData and a box body): where one walks through
	// a wall. The grid opens a floor there (the door itself is kept out of the grid: it opens).
	std::vector<SceneBlocker> passages;
	std::vector<SceneTraversal> traversals;   // W6v
	size_t effect_groups = 0;              // W8: effect group markers expanded
	size_t nested = 0, actors_placed = 0, looks_over = 0, looks_varied = 0, sized = 0;  // W3a, W3b, W2b, W2c
	size_t laid = 0;                       // W3t: things of server_lays put down
	std::vector<std::array<int32_t, 2>> barriers;   // W3p: {marker set, marker}: what only a condition_stands of ours lifts
	size_t customized = 0;                 // W3n: markers of prefabs that stand changed
	size_t customized_things = 0;          // of those the actors and prefabs: what the ways may go by
};

// W4a. Border of each section's region in the height atlas (samples on each side), and the
// height unit (metres per raw step) - both measured, see docs/09.
extern int terrain_border;
extern float terrain_unit;
constexpr int TERRAIN_MASK_TEXELS = 4;   // W4b2: a layer mask's texels to a cell

// W4. The field of a MarkerHeightFieldData `hf` on its marker; `payload` holds its atlases.
SceneTerrain terrain_of(const json::Value &hf, const json::Value &marker, const Bytes &payload);

// W5. A world's fixed layout (WorldDefinition.ptServerData[].ptSceneChunks): scenes placed by a
// transform. Worlds built at run time (random dungeons) have none.
struct WorldChunk {
	int32_t scene = -1;
	std::array<float, 3> position{};
	std::array<float, 4> rotation{0, 0, 0, 1};
	int32_t level_area = -1;
};
struct WorldLayout {
	int32_t id = -1;
	std::string name;
	std::vector<WorldChunk> chunks;
};
WorldLayout world_from_record(int32_t id, const std::string &name, const json::Value &world);
WorldLayout load_world(SnoStore &store, const TypeDefs &defs, int32_t id);

// A scene's layers by label. A layer's marker set may carry a label (MarkerSetDefinition.nLabel,
// a row of the LabelsGlobal table: "Theme_Fire", "Lighting_Dark", a quest's own): the layers of
// one tile for every dungeon that uses it. The client's files do not say which labels a world
// turns on (the server does), so the caller does: while `on`, a scene's labelled layer is read
// only when its label is among `labels`. Off (as it begins): every layer is read. Layers
// without a label are always read. Not for extra marker sets (a world's own layers).
// One tile may stand twice in a dungeon with other layers on: a scene's number may carry a variant in its high byte
// (scene_variant), whose labels are on besides. No SNO of the game reaches that byte (the highest is under 2^22).
struct LayerLabels {
	bool on = false;
	std::set<uint32_t> labels;
	std::map<int, std::set<uint32_t>> variants;
	// marker sets made for a scene that its arLayers does not list: by the variant, or by the scene for one without
	std::map<int, std::vector<int32_t>> extra;
	std::set<int32_t> out;   // listed layers that have no place in this world (W3i2)
};
constexpr int SCENE_VARIANT_BITS = 24;
inline int32_t scene_variant(int32_t scene, int variant) { return scene | (variant << SCENE_VARIANT_BITS); }
inline int variant_of(int32_t scene) { return scene > 0 ? scene >> SCENE_VARIANT_BITS : 0; }
inline int32_t scene_sno(int32_t scene) { return scene > 0 ? scene & ((1 << SCENE_VARIANT_BITS) - 1) : scene; }
extern LayerLabels layer_labels;
// W2d: whether the things in a tile of a look variant wear the look that stands for theirs there
struct LookVariants {
	bool on = true;
};
extern LookVariants look_variants;

// W3t. OURS: what the game's server puts down at a prefab whose own markers are only names to it. The client's file of such
// a prefab holds a bare MarkerLocation, linked to markers that are not in it. By the prefab: the markers it gets besides, in
// its own frame (viewer/server_lays.json tells what each goes by). Set before any scene is read.
extern std::map<int32_t, std::vector<SceneMarker>> server_lays;

// From a SceneDefinition and its layers' MarkerSetDefinitions (already read).
SceneLayout scene_from_records(int32_t id, const std::string &name, const json::Value &scene,
							   const std::vector<std::pair<int32_t, json::Value>> &marker_sets);
struct LayoutReads;
void add_marker_set(SceneLayout &s, int32_t marker_set, const json::Value &ms, const Bytes *payload = nullptr, LayoutReads *so_far = nullptr,
					const PrefabChanges *changes = nullptr);
// W3n. The changes a prefab's marker holds, null: none; and those of a prefab with those of the one round it, which go before.
std::shared_ptr<const PrefabChanges> prefab_changes(const json::Value &marker);
std::shared_ptr<const PrefabChanges> join_changes(const PrefabChanges &own, const PrefabChanges &outer);
SceneLayout load_scene(SnoStore &store, const TypeDefs &defs, int32_t id);

// What a layout was made of so far, so that it can be made a stretch at a time: load_layout with
// one of these gives up (throws LayoutPause) before a read when `ms` have passed since begin().
// Called again with the same one, after another begin(), it goes the same way over what is kept
// here and reads on; the layout it returns in the end is the one it gives at once.
struct LayoutPause {};   // no std::exception: the catches of unreadable records let it through
struct LayoutReads {
	struct Read {
		std::shared_ptr<const json::Value> value;   // null: no record
		std::shared_ptr<const Bytes> payload;
		std::string error;                          // what the read threw, thrown again
	};
	std::map<std::pair<int, int32_t>, Read> reads;                       // by way of reading and SNO
	std::map<std::pair<int32_t, size_t>, SceneTerrain> terrains;         // by marker set and marker
	void begin(double stretch_ms) { ms = stretch_ms, from = std::chrono::steady_clock::now(), fresh = false; }
	// Before a piece of work not done yet: at least one is done in a stretch.
	void next() {
		if (ms > 0 && fresh && std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - from).count() >= ms) throw LayoutPause();
		fresh = true;
	}

private:
	double ms = 0;   // 0: to the end
	bool fresh = false;
	std::chrono::steady_clock::time_point from;
};
// A layout of marker sets alone (no scene record), their markers expanded as a scene's: a world's
// or subzone's own layers, whose positions are world positions (10 M17).
SceneLayout load_marker_sets(SnoStore &store, const TypeDefs &defs, const std::vector<int32_t> &marker_sets);
// Both: a scene (id > 0) with more marker sets on top.
SceneLayout load_layout(SnoStore &store, const TypeDefs &defs, int32_t id, const std::vector<int32_t> &extra_sets, LayoutReads *so_far = nullptr);

// W8a. A particle system's first keys (ParticleDefinition, group 27), enough for a billboard
// emitter. Each value is the first key of its curve; *_min/_max are that key's random range.
struct ParticleInfo {
	int32_t id = -1, material = -1;
	int32_t color_texture = -1;    // material slot 11: a colour gradient (HYPOTHESIS)
	int32_t mask_texture = -1;     // material slot 12: the sprite's shape and alpha
	// Material slots 14 (a second mask), 97 and 98 (noise): multiplied into the shape's alpha (a
	// snow wisp's smoke shape broken up by its noise), each with its ptTexAnim flUScale (our reading).
	std::vector<std::pair<int32_t, float>> alpha_layers;
	int32_t appearance = -1;       // a mesh particle (snoAppearance), else a billboard
	int32_t actor = -1;            // snoActor of eType 1 and 3: each particle is this actor's model (viewer/actor_particles.gd)
	float duration = 0;            // tSystemDuration, seconds
	float spawn_rate = 0;          // pathSystemSpawnRate: particles a second
	int count = 0;                 // pathSystemCount
	float lifetime = 1;            // pathParticleDuration, seconds
	float scale_min = 1, scale_max = 1;  // pathInitialScale
	float scale_start = 1, scale_end = 1; // pathParticleScale at the first and last key
	float alpha = 1;               // highest pathParticleAlpha key
	float intensity = 1;           // pathParticleColorIntensity
	std::array<float, 4> color{1, 1, 1, 1};  // pathParticleColor, 0-1, when there is one
	std::array<float, 3> velocity{}; // pathInitialWorldRelativeVelocity + source relative + pathMotionWorldVel, mean of the key's range
	std::array<float, 3> velocity_spread{}; // half the key's range, per axis
	float system_scale = 1;        // W8c: pathSystemScale, multiplies every particle's size
	std::array<float, 2> aspect{1, 1}; // W8c: unk_b92bb9a's first key (x, y): the sprite's width and height factors
	std::string emitter;           // the first ptEmitter's type, e.g. EmitterCylinderData
	float emitter_radius = 0, emitter_height = 0;
	float emitter_cone = 0;        // W8c: pathCone (radians) of a spherical-cap emitter
	float noise = 0;               // W8c: pathNoiseAmplitude, first key's max (metres?)
	// W8b. The mask texture's frame grid: TextureDefinition.ptFrame holds one UV rectangle per
	// frame; columns and rows are the distinct U0 and V0 values (1 x 1 for a plain sprite).
	int frames_x = 1, frames_y = 1, frames = 1;
};
ParticleInfo load_particle(SnoStore &store, const TypeDefs &defs, int32_t id);
// W2a. The index of `look_hash` in an appearance record's ptAppearanceLooks, or -1.
int look_index_of(const json::Value &appearance, uint32_t look_hash);

}  // namespace sw::game
