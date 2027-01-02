# What a blow shows on the one it strikes, besides what its power names: blood, bones, sparks, the flash of the body. From the game:
#   globals (1360) ptDefaultHitEffectData[0], ActorEffectData: arNormalHitEffectGroups and arDirectionalHitEffectGroups, a group for
#       each kind of damage (physical, fire, lightning, cold, poison, shadow, holy); arDOTEffectGroups, arDOTApplicationEffectGroups
#       (state_looks.gd "dot"); the 1,043 actors with a ptEffectData[0] of their own have that in its place, and nothing where it names
#       nothing: a tent, a wagon, a cage and the hero's skeletons name none for a physical blow;
#   each payload of a power: ePayloadDefaultHitEffectType which of the two, snoNormalHitEffectGroup a group of its own in the normal
#       one's place, snoItemTypeMainHandEffectsOverride the weapon it counts as, flHitFlashDurationScalar how long the flash is,
#       eForcedDamageType the kind of damage;
#   the groups themselves: by the body (nEffectWeightMethod 12, arTopology), by the striker's weapon (18, arWeaponItemTypes: an axe
#       slashes, a bow pierces), by the body's variant (21);
#   ActorDefinition.flHitFlashMultiplier: how strong the flash is on this body (0.5 on 22,418 actors); flHitFlashPower (2 on 24,868, 3 on
#       77, 4 on 14, 1 on the rest): HYPOTHESIS, the power of its edge (state_looks.gd).
# HYPOTHESIS:
#   ePayloadDefaultHitEffectType 0 the normal group, 1 none, 2 the directional one. 1 stands on what has nothing to strike with or
#       ticks (mining, a health drain, a mount's dismounting, Consecration, buffs), 0 on what has no one side to come from (a sandstorm,
#       an aura, lightning from above, a petrifying look, a bolt with its own impact), 2 on 5,785 of 6,229, every plain blow among them;
#   a power's own snoNormalHitEffectGroup is shown in the normal group's place, and the directional one besides it under 2;
#   the hardpoint 2051394495 (IMPACT), which the bodies looked at do not have, is the place the blow struck; its X axis goes the way the
#       blow does: bones, sparks and the blood of a cut fly along +X at up to 8 m/s, an arrow's is turned half round and spurts
#       back to the archer. What names no hardpoint stands there too (a skeleton's bones), and what stands at one goes the same way.
# OURS: fight.hit_looks (whether), the place struck is the body's hp_chest, else hp_center, else fight.hit_height over its feet
#   (the client is told the place by the server), a mark on the ground lies at the feet; fight.impact_seen, for how long.
# NOT USED: snoShieldBlockEffectGroup of the globals (empty),
#   fDoesntCauseCriticalBloodEffect, nHardpointIndexForRope (docs/14_effects.md "What a blow shows").
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const IMPACT := 2051394495
const CHEST := [2366464462, 780682296]      # hp_chest, hp_center
const DEEPER := 3                            # the choices by body and weapon that such a group goes through before its effects
const NORMAL := 0
const NONE := 1
const DIRECTIONAL := 2
const KINDS := ["arNormalHitEffectGroups", "", "arDirectionalHitEffectGroups"]
const DOTS := "arDOTEffectGroups"
const DOTS_BEGIN := "arDOTApplicationEffectGroups"


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary and v.get("sno") != null else -1


## What a payload says of it: {"default", "own", "weapon", "flash", "element" (-1: the power's)}.
static func of_payload(pl: Dictionary) -> Dictionary:
	return {"default": int(pl.get("ePayloadDefaultHitEffectType", NONE)), "own": _sno(pl.get("snoNormalHitEffectGroup")),
		"weapon": maxi(0, _sno(pl.get("snoItemTypeMainHandEffectsOverride"))), "flash": float(pl.get("flHitFlashDurationScalar", 1.0)),
		"element": int(pl.get("eForcedDamageType", -1))}


## The names (state_looks.gd) of what a blow shows: "hit<which>_<kind of damage>_<item type of the weapon, 0>", "fx<group>@0".
## `blow`: {"hit": of_payload, "damage_type", "impact" (shown already)}; `weapon`: the striker's.
static func names(blow: Dictionary, weapon := 0) -> Array:
	var hit: Dictionary = blow.get("hit", {})
	if hit.is_empty() or not Rules.flag("fight.hit_looks", true):
		return []
	var out := []
	var which: int = hit.default
	if int(hit.own) > 0:
		if int(hit.own) != int(blow.get("impact", -1)):
			out.append("fx%d@0" % int(hit.own))
		if which == NORMAL:
			which = NONE
	if which in [NORMAL, DIRECTIONAL]:
		var element: int = blow.get("damage_type", -1)
		if element < 0 or (blow.has("reach") and blow.has("slot") and int(hit.element) >= 0):      # (a monster's blow has its power's kind)
			element = hit.element
		out.append("hit%d_%d_%d" % [which, maxi(0, element), int(hit.weapon) if int(hit.weapon) > 0 else weapon])
	return out


## Put on the one struck. `from`: where the blow came from (Vector3.INF: not told).
static func put(a: Dictionary, blow: Dictionary, from: Vector3, at: Vector3, weapon := 0) -> void:
	for name in names(blow, weapon):
		var s := {"name": name, "at": 0.0, "seconds": Rules.num("fight.impact_seen", 1.0), "clip": false, "hit": true, "flash": float(blow.hit.flash)}
		var way := Vector3(at.x - from.x, at.y - from.y, 0.0) if from.is_finite() else Vector3.ZERO
		if way.length() > 0.01:
			s["along"] = atan2(way.y, way.x)
		(a.get_or_add("to_show", []) as Array).append(s)


## The group a name "hit..." stands for on a body, by its own record if it has one, else by the globals.
static func group_of(name: String, own: Dictionary, globals: Dictionary) -> int:
	var p := name.trim_prefix("hit").split("_")
	return of(KINDS[int(p[0])], int(p[1]), own, globals)


static func of(kind: String, element: int, own: Dictionary, globals: Dictionary) -> int:
	var list = (globals if own.is_empty() else own).get(kind)
	return _sno(list[element]) if list is Array and element >= 0 and element < (list as Array).size() else -1


static func weapon_of(name: String) -> int:
	return int(name.get_slice("_", 2))


## Whether what stands at the hardpoint `point` stands where the body was struck.
static func is_there(point: int, blow: bool) -> bool:
	return point == IMPACT or (blow and point == 0)


## The point a body is struck at, of its hardpoints (hash -> point).
static func struck_at(points: Dictionary) -> Dictionary:
	for h in CHEST:
		if points.has(h):
			return points[h]
	return {"bone": "", "position": Vector3(0, 0, Rules.num("fight.hit_height", 1.0)), "rotation": Quaternion.IDENTITY}
