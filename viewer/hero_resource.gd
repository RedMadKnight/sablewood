# The hero's resource (fury, mana ...), what a skill costs him, how long it is not to be used again, and what he
# wears makes of these. combat.gd and hero.gd ask here; the sums' source is stats.gd (given, told, running).
# From the game:
#   the attribute table's formulas Resource_Max_Total and Resource_Regen_Total;
#   PowerDefinition: arResourceCosts, tResourceCostReductionCoefficient, tCooldownTime, tRechargeTime, tMaxCharges,
#       tCooldownReductionCoefficient (stats.gd power_use);
#   what a skill gives back: the first lines of its description, "Generate Fury: {SF_0}" (power_lines.gd gains):
#       at once, per enemy hit or per second;
#   globals (1360): flCooldownReductionPercentageCap (the most a cooldown is shortened by shares), flResourceOnHitCooldown
#       (combat.gd _tell: what a blow gives by a line of its own comes no oftener).
# OURS (rules.gd): a class's most (fight.resource_max) and what comes by itself in a second. No record read holds
#   them: PlayerClassDefinition.tPrimaryResource has the kind alone, the attributes Resource_Max and
#   Resource_Regen_Per_Second are 0 in the table. A resource no skill of any class gives without a condition
#   (mana, energy) comes by itself, fight.resource_regen_self a second, and is full at the start
#   (fight.resource_start_self); the others by fight.resource_regen and fight.resource_start.
# HYPOTHESIS: reductions multiply what they leave, whichever their names; the lines of more gain add up; what a kill
#   or a blow gives by a line of its own is not made more by them; the "..._All_Primary" lines join the sums of the
#   hero's own resource.
# NOT COUNTED: lucky hits, evade's cooldown (no evade here), a class's second resource, seasons' kill streaks.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const PowerLines = preload("res://viewer/power_lines.gd")


## Whether the resource comes by itself, as no skill gives it.
static func by_itself(stats, type: int) -> bool:
	var given_by: Array = PowerLines.given_types(stats.storage)
	return type >= 0 and not given_by.is_empty() and not given_by.has(type)


static func most(stats, type: int, level: int) -> float:
	var got = stats.attribute("Resource_Max_Total", level, type)
	return maxf(0.0, float(got)) if got != null else Rules.num("fight.resource_max", 100.0)      # without the table


static func start(stats, type: int) -> float:
	return Rules.num("fight.resource_start_self", 1.0) if by_itself(stats, type) else Rules.num("fight.resource_start", 0.0)


## What a second gives. The lines of more gain do not count for it: the table's formula has names of its own.
static func regen(stats, type: int, level: int) -> float:
	var got = stats.attribute("Resource_Regen_Total", level, type)
	return maxf(0.0, float(got)) if got != null else own_regen(stats, type)


# Resource_Regen_Per_Second of a hero with nothing worn (stats.gd attribute).
static func own_regen(stats, type: int) -> float:
	return Rules.num("fight.resource_regen_self", 10.0) if by_itself(stats, type) else Rules.num("fight.resource_regen", 0.0)


static func _left(stats, names: Array) -> float:
	var k := 1.0
	for n in names:
		k *= clampf(1.0 - stats._gives(n[0], n[1]), 0.0, 1.0)
	return k


static func _tags_left(stats, name: String, use: Dictionary) -> float:
	var k := 1.0
	for t in use.get("tags", []):
		k *= clampf(1.0 - stats._gives(name, t), 0.0, 1.0)
	return k


static func _zero(stats, name: String, use: Dictionary) -> bool:
	return stats._gives(name + "_Per_Power", int(use.get("power", 0))) > 0.0 \
		or (use.get("tags", []) as Array).any(func(t): return stats._gives(name + "_Per_Skill_Tag", t) > 0.0)


## {cost, least} of a skill now.
static func cost(stats, use: Dictionary, type: int) -> Dictionary:
	var out := {"cost": 0.0, "least": 0.0}
	for c in use.get("costs", []):
		var of := int(c.get("type", -1))
		if of == type or of < 0:
			out.cost += float(c.get("cost", 0.0))
			out.least = maxf(out.least, float(c.get("least", 0.0)))
	if out.cost <= 0.0 and out.least <= 0.0:
		return out
	if _zero(stats, "Zero_Resource_Cost", use):
		return {"cost": 0.0, "least": 0.0}
	var power := int(use.get("power", 0))
	var flat: float = stats._gives("Resource_Cost_Reduction_Amount", type) + stats._gives("Power_Resource_Cost_Reduction_Amount", power)
	var k := _left(stats, [["Resource_Cost_Reduction_Percent", type], ["Resource_Cost_Reduction_Percent_All", -1],
		["Power_Resource_Cost_Reduction_Percent", power], ["Damage_Type_Resource_Cost_Reduction_Percent", int(use.get("damage_type", 0))]]) \
		* _tags_left(stats, "Skill_Tag_Resource_Cost_Reduction_Percent", use) * float(stats._told_gives("cost", use, {}, int(use.get("damage_type", 0)))[1])
	k = 1.0 - (1.0 - k) * float(use.get("cost_share", 1.0))
	out.cost = maxf(0.0, out.cost - flat) * k
	out.least = maxf(out.cost, maxf(0.0, out.least - flat) * k)
	return out


## The seconds of a skill's cooldown, or of one charge, now.
static func wait(stats, use: Dictionary, seconds: float) -> float:
	if seconds <= 0.0 or _zero(stats, "Zero_Cooldown", use):
		return 0.0
	var power := int(use.get("power", 0))
	var k := _left(stats, [["Power_Cooldown_Reduction_Percent_All", -1], ["S14_Mythic_CooldownReductionCDR", -1], ["Power_Cooldown_Reduction_Percent", power]]) \
		* _tags_left(stats, "Skill_Tag_Cooldown_Reduction_Percent", use) * float(stats._told_gives("cooldown", use, {}, int(use.get("damage_type", 0)))[1])
	k = maxf(1.0 - (1.0 - k) * float(use.get("wait_share", 1.0)), 1.0 - float(stats.most_less_wait))
	k *= (1.0 + stats._gives("Power_Cooldown_Increase_Percent", power)) * (1.0 + stats._gives("Power_Cooldown_Increase_Percent_All"))
	var less: float = stats._told_gives("wait", use, {}, int(use.get("damage_type", 0)))[0] - stats._gives("Power_Cooldown_Flat_Second_Increase_All")
	return maxf(stats._gives("Power_Cooldown_Min_Time"), seconds * k - less)


## What the skill itself gives back: {use, foe (each enemy hit), second}.
static func gain(stats, use: Dictionary, type: int) -> Dictionary:
	var out := {"use": 0.0, "foe": 0.0, "second": 0.0}
	for g in use.get("gives", []):
		if int(g.type) == type:
			out[g.per if g.per != "" else "use"] += float(g.v)
	var by_powers: Array = stats._told_gives("gain", use, {}, int(use.get("damage_type", 0)))
	var k: float = (1.0 + by_powers[0] + stats._gives("Resource_Gain_Bonus_Percent", type) + stats._gives("Resource_Gain_Bonus_Percent")
		+ stats._gives("Resource_Gain_Bonus_Percent_All_Primary") + stats._gives("Resource_Gain_And_Regen_Bonus_Percent", type)
		+ stats._gives("Resource_Gain_And_Regen_Bonus_Percent_All_Primary") + stats._gives("Generic_ResourceGain_And_ResourceMax_Combined")
		+ stats._gives("Resource_Gain_Bonus_Percent_Per_Power", int(use.get("power", 0))) + stats._tag_gives("Resource_Gain_Bonus_Percent_Per_Skill_Tag", use)
		+ stats._weapon_gives("Primary_Resource_Gain_Bonus_Percent_Per_Weapon_Requirement") - stats._gives("Resource_Gain_Reduction_Percent", type)) * by_powers[1]
	for g in out:
		out[g] = maxf(0.0, out[g] * k)
	return out


## What the lines worn give at an event of the fight (combat.gd _tell). "[Resource_On_Kill_Warlock * 10] every 10
## kills" (AttributeDescriptions) is counted as one tenth of it with each kill.
static func at(stats, event: String, basic: Dictionary, state: Dictionary, type: int, whole: float) -> float:
	match event:
		"kill":
			return stats._gives("Resource_On_Kill", type) + stats._gives("Resource_On_Kill_Warlock", type) + stats._gives("Global_Resource_On_Kill") \
				+ float(stats._told_gives("on_kill", basic, state, int(basic.get("damage_type", 0)))[0])
		"hit":
			return stats._gives("Resource_On_Hit", type) + stats._gives("UBERUNIQUE_Ahavarion_ResourceOnHit_AllClasses_Combined")
		"crit":
			return stats._gives("Resource_On_Crit", type)
		"cast":
			return stats._gives("Primary_Resource_On_Cast_Per_Power", int(basic.get("power", 0))) + stats._tag_gives("Primary_Resource_On_Cast_Per_Skill_Tag", basic)
		"hurt":
			return stats._gives("Resource_Gained_Per_Percent_Damage_Taken", type) * 100.0 * float(basic.get("part", 0.0))
		"potion":   # "While Injured, Your Potion Also Restores [{VALUE2}|%|] Resource": HYPOTHESIS, of the most
			return stats._gives("Potion_Use_Granted_Primary_Resource_Amount") / 100.0 * whole if state.get("own_low", false) else 0.0
	return 0.0
