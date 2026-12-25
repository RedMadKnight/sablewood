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
#   A class's second resource: stats.gd second_of.
#   What else a resource comes from its own text says (power_lines.gd comes_from), and no record how much: the attribute
#   Resource_Gained_Per_Percent_Damage_Taken is 0 in the table, no class or global has a number. So, where the text says it:
#   taking damage (Fury): fight.resource_hurt for each hundredth of his life; over time besides the skills (Essence,
#   Faith, Wrath): fight.resource_regen_also a second; moving (Vigor): fight.resource_moving a metre.
# HYPOTHESIS: reductions multiply what they leave, whichever their names; the lines of more gain add up; what a kill
#   or a blow gives by a line of its own is not made more by them; the "..._All_Primary" lines join the sums of the
#   hero's own resource.
# NOT COUNTED: lucky hits, evade's cooldown (no evade here), seasons' kill streaks.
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


# Resource_Max of a hero with nothing worn (stats.gd attribute).
static func own_most(stats, type: int) -> float:
	var second: Dictionary = stats.seconds.get(type, {})
	if second.is_empty():
		return Rules.num("fight.resource_max", 100.0)
	return float(second.most) if second.points else Rules.num("fight.second_resource_max", 100.0)


## Whether the hero has his class's second resource (stats.gd second_of) at `level`.
static func has_second(second: Dictionary, level: int) -> bool:
	return not second.is_empty() and level >= int(second.level) and (not second.points or Rules.flag("fight.combo_points", true))


## How many points a skill gives at its use: whole, whatever makes more of the other resources.
static func points(use: Dictionary, type: int) -> int:
	var sum := 0.0
	for g in use.get("gives", []):
		if int(g.type) == type and String(g.per) == "":
			sum += float(g.v)
	return roundi(sum)


static func start(stats, type: int) -> float:
	if (stats.seconds.get(type, {}) as Dictionary).get("points", false):
		return 0.0
	return Rules.num("fight.resource_start_self", 1.0) if by_itself(stats, type) else Rules.num("fight.resource_start", 0.0)


## What a second gives. The lines of more gain do not count for it: the table's formula has names of its own.
static func regen(stats, type: int, level: int) -> float:
	var got = stats.attribute("Resource_Regen_Total", level, type)
	return maxf(0.0, float(got)) if got != null else own_regen(stats, type)


# Resource_Regen_Per_Second of a hero with nothing worn (stats.gd attribute).
static func own_regen(stats, type: int) -> float:
	var second: Dictionary = stats.seconds.get(type, {})
	if not second.is_empty():
		return 0.0 if second.points else Rules.num("fight.second_resource_regen", 3.0)
	if by_itself(stats, type):
		return Rules.num("fight.resource_regen_self", 10.0)
	return Rules.num("fight.resource_regen", 0.0) + (Rules.num("fight.resource_regen_also", 2.0) if PowerLines.comes_from(stats.storage, type).get("time", false) else 0.0)


## What a hundredth of his life taken gives, and what a metre walked does.
static func by_hurt(stats, type: int) -> float:
	return stats._gives("Resource_Gained_Per_Percent_Damage_Taken", type) \
		+ (Rules.num("fight.resource_hurt", 0.25) if PowerLines.comes_from(stats.storage, type).get("hurt", false) else 0.0)


static func by_metre(stats, type: int) -> float:
	return Rules.num("fight.resource_moving", 0.3) if PowerLines.comes_from(stats.storage, type).get("moving", false) else 0.0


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


## {cost, least, second} of a skill now: at its use, what he must have for it, and what each second of it takes.
## HYPOTHESIS: the lines of less cost count for a second's as for a use's.
static func cost(stats, use: Dictionary, type: int) -> Dictionary:
	var out := {"cost": 0.0, "least": 0.0, "second": 0.0}
	for c in use.get("costs", []):
		var of := int(c.get("type", -1))
		if of == type or of < 0:
			out.cost += float(c.get("cost", 0.0))
			out.least = maxf(out.least, float(c.get("least", 0.0)))
			out.second += float(c.get("second", 0.0))
	if out.cost <= 0.0 and out.least <= 0.0:
		return out
	if _zero(stats, "Zero_Resource_Cost", use):
		return {"cost": 0.0, "least": 0.0, "second": 0.0}
	var power := int(use.get("power", 0))
	var flat: float = stats._gives("Resource_Cost_Reduction_Amount", type) + stats._gives("Power_Resource_Cost_Reduction_Amount", power)
	var k := _left(stats, [["Resource_Cost_Reduction_Percent", type], ["Resource_Cost_Reduction_Percent_All", -1],
		["Power_Resource_Cost_Reduction_Percent", power], ["Damage_Type_Resource_Cost_Reduction_Percent", int(use.get("damage_type", 0))]]) \
		* _tags_left(stats, "Skill_Tag_Resource_Cost_Reduction_Percent", use) * float(stats._told_gives("cost", use, {}, int(use.get("damage_type", 0)))[1])
	k = 1.0 - (1.0 - k) * float(use.get("cost_share", 1.0))
	out.cost = maxf(0.0, out.cost - flat) * k
	out.second = maxf(0.0, out.second - flat) * k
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
		if int(g.type) == type and not g.has("every"):      # each so many hits: combat.gd _hits_give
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
			return by_hurt(stats, type) * 100.0 * float(basic.get("part", 0.0))
		"potion":   # "While Injured, Your Potion Also Restores [{VALUE2}|%|] Resource": HYPOTHESIS, of the most
			return stats._gives("Potion_Use_Granted_Primary_Resource_Amount") / 100.0 * whole if state.get("own_low", false) else 0.0
	return 0.0
