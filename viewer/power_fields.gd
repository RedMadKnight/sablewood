# What a power's record says besides its damage: the noise of its blow, how its user comes near for it, whether the blow opens the one
# hit to more damage, the pictures a skill has on the bar, whether it is used with the weapons put away. docs/11_behaviours.md BV6.
#   PowerDefinition.bPlayNormalHitSound (1 on nearly all): the weapon's own noise is heard; eHitSound: a row of the hit-by table (149368:
#       2 mace, 5 fire, 10 bite ...), on 378 powers, 349 of them with bPlayNormalHitSound 0: it is heard instead, and with a 1 beside it;
#   PowerDefinition.onHitSounds, payload's tOnHitSoundsPayload {sno1P, sno3PEnemy, sno3PFriendly}: noises of its own; the payload's
#       bPlayNormalHitSoundPayload stands for the power's where the payload has such noises;
#   tMovementPowerData {eMoveRateOverride, flSpeedMultiplier, gbidDynamicMovementDataOverride, snoAnimKeyOverride, flFacingDistanceThreshold};
#   arPayloads[].bApplyVulnerableDebuff, tVulnerableDurationSecondsOverride ("0" on 104 of them: the globals' seconds);
#   arPayloads[].bHasCustomDamageVariance: tDamageVariance holds (it is 0 on all 812), not the globals' flDefaultDamageVariance;
#   hIconInactive, arMods[].hIconNormalOverride, hIconInactiveOverride; bForceSheath; bRequiresActorTarget; snoClassRequirement.
# HYPOTHESIS: eMoveRateOverride 0 walks, 1 runs, 2 sprints (the "running" and "enraged" blows have 1, wolves' and the swift ones' 2, heavy
#   ones' 0), and it holds for the way to the foe; of its clip, AnimKey_Sprint and AnimKey_Walk alone are followed.
# HYPOTHESIS: aFacingAngleThreshold is asked within flFacingDistanceThreshold m only (0 on taunts, roars and dashes, whose angle is half a turn).
extends RefCounted

const WALK := 0
const RUN := 1
const SPRINT := 2


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else int(v) if v is float or v is int else -1


static func _three(v) -> Array:
	return [_sno(v.get("sno1P")), _sno(v.get("sno3PEnemy")), _sno(v.get("sno3PFriendly"))] if v is Dictionary else [-1, -1, -1]


## The noise of a blow: {"normal": the weapon's own is heard, "row": the hit-by table's row beside or instead of it (0 none),
## "own": [the striker's own, an enemy's, a friend's]}.
static func sounds(p: Dictionary, payload: Dictionary) -> Dictionary:
	var own := _three(payload.get("tOnHitSoundsPayload"))
	var normal := int(payload.get("bPlayNormalHitSoundPayload", 1)) != 0
	if not own.any(func(s): return s > 0):
		own = _three(p.get("onHitSounds"))
		normal = int(p.get("bPlayNormalHitSound", 1)) != 0
	return {"normal": normal, "row": int(p.get("eHitSound", 0)), "own": own}


## Which of the three is heard: `mine`: the hero strikes; `enemy`: he is the one hit. 0 for none; the enemy's may be missing.
static func own_sound(said: Dictionary, mine: bool, enemy: bool) -> int:
	var own: Array = said.get("own", [-1, -1, -1])
	for s in [own[0]] if mine else [own[1], own[0]] if enemy else [own[2], own[0]]:
		if int(s) > 0:
			return int(s)
	return 0


## How one comes near for it: {"rate" (-1: as it does), "times", "row" (DynamicMovementData's gbid, "" none), "key" (the clip's), "faces_from" (m)}.
static func approach(p: Dictionary) -> Dictionary:
	var m = p.get("tMovementPowerData")
	if not (m is Dictionary):
		return {"rate": -1, "times": 1.0, "row": "", "key": "", "faces_from": INF}
	var key = m.get("snoAnimKeyOverride")
	var times := float(m.get("flSpeedMultiplier", 1.0))
	return {"rate": int(m.get("eMoveRateOverride", -1)), "times": times if times > 0.05 else 1.0,      # (0 and less: 7 powers that do not go to anyone)
		"row": String(m.gbidDynamicMovementDataOverride) if m.get("gbidDynamicMovementDataOverride") is String else "",
		"key": String(key.get("name", "")) if key is Dictionary else "", "faces_from": float(m.get("flFacingDistanceThreshold", INF))}


## What of a payload opens the one hit to more damage: {"vulnerable", "seconds" (0: the globals')}; {} for none. `value`: formula -> number or null.
static func vulnerable(payload: Dictionary, value: Callable) -> Dictionary:
	if int(payload.get("bApplyVulnerableDebuff", 0)) == 0:
		return {}
	var v = value.call(String((payload.get("tVulnerableDurationSecondsOverride", {}) as Dictionary).get("formula", ""))) if payload.get("tVulnerableDurationSecondsOverride") is Dictionary else null
	return {"vulnerable": true, "seconds": maxf(0.0, float(v)) if v != null else 0.0}


## The spread of a payload's damage: its own where it has one (0 is one too), else -1, the globals'.
static func spread(payload: Dictionary, value: Callable) -> float:
	if int(payload.get("bHasCustomDamageVariance", 0)) == 0 or not (payload.get("tDamageVariance") is Dictionary):
		return -1.0
	var v = value.call(String(payload.tDamageVariance.get("formula", "")))
	return maxf(0.0, float(v)) if v != null else -1.0


## A skill's pictures with the upgrades `bought` ({hash of a name: true}): [as it can be used, as it cannot (0: none)].
## HYPOTHESIS: of several the last in the record that has another picture than the skill's own: those in the record's second half are
## the ones that change the skill.
static func icons(p: Dictionary, bought: Dictionary) -> Array:
	var out := [int(p.get("hIconNormal", 0)), int(p.get("hIconInactive", 0))]
	for m in p.get("arMods", []) if not bought.is_empty() else []:
		if m is Dictionary and bought.has(int(m.get("szName", 0))) and int(m.get("hIconNormalOverride", 0)) != 0 and int(m.hIconNormalOverride) != int(p.get("hIconNormal", 0)):
			out = [int(m.hIconNormalOverride), int(m.get("hIconInactiveOverride", 0))]
	return out
