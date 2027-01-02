# What the things worn do besides the numbers of a blow: lucky hits, thorns, life won back, speed. combat.gd calls it at a blow
# dealt (`hit`), at all damage dealt (`dealt`), at a blow taken (`thorns`), at a kill (`kill`), and each frame (`tick`).
# docs/11_items.md "What things do in a fight". No scene of its own: the checks call it bare.
#
# From the game:
#   the chance of a lucky hit   PowerDefinition.tCombatEffectChance, in hundredths, and of a payload of its own
#       arPayloads[].tCombatEffectOverride where bHasCombatEffectOverride is set (stats.gd power_use "lucky");
#   "If a Skill has a Lucky Hit Chance of 50%, and an effect a 20% chance to Stun an enemy, then that Skill will Stun enemies on average
#       10% of the time" (LoadscreenTips TIP030); "If you have multiple Lucky Hit effects, their probabilities roll independently",
#       "This probability scales with the Skill used and your Lucky Hit Chance Bonus" (the statistics window, string list 1001140);
#   the chance of an effect     the line's own value, or GlobalData.flProcHitpointsOnHitChance and flProcResourceOnHitChance, or the number
#       written in the line's text (AttributeDescriptions 4080: "Up to a 40% Chance to Deal ...", "... for 2 Seconds");
#   how much a chill is         GlobalData.flChillProcAmount, in hundredths; weakened: the game's text (stats.gd numbers_of_states);
#   thorns                      the window's formula; "Deals damage to attackers when hit by direct attacks. Excludes attacks that are entirely
#       damage over time. Damage dealt is affected by the Skill damage increase from your Strength" (each class its own core number);
#   life on a hit               "every time you deal damage to an enemy. This applies to both direct damage and damage over time";
#   healing received            Bonus_Healing_Received_Percent + Core_Stat_Bonus_Healing_Received_Percent, "from all sources".
# HYPOTHESIS: the bonus multiplies the skill's own chance; damage over time is no lucky hit; the flat damage of a lucky hit is dealt as it
#   is told, no line makes more of it; thorns are of the physical kind, no critical blow, and a dodged blow wakes none; speed after a
#   kill adds to the speed of boots.
# OURS: which of the globals' three slows (tSlowAmountSettings: light, medium, heavy) a lucky one is (fight.lucky_slow), for no record tells; fight.lucky_hits, fight.thorns, fight.life_lines put them off.
# HYPOTHESIS: a lucky hit "to Knockback" throws the foe as a mercenary's push does (mercenaries.gd _shove, its distance OURS: no record tells it).
# What a class's own line gives while a form or a skill of its lasts: hero_states.gd.
# Those he called (pet_...): which lines there are and what they say is the game's. HYPOTHESIS: one has the part fight.summon_inherits of the
#   hero's life, armour and resistances, 0.3, the one number of this kind in the records: Necromancer_Golem_Passive SF_8, "0.3*SF_7", where SF_7 is the mean
#   of the hero's resistances; "Summons Inherit +n% of Your Stats" adds to it. Of his thorns only what the lines say.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const DungeonAffixes = preload("res://viewer/dungeon_affixes.gd")
const States = preload("res://viewer/states.gd")
const HeroResource = preload("res://viewer/hero_resource.gd")
const LINES := 4080              # string list AttributeDescriptions
const KINDS := 14                # GlobalData.arCrowdControlEffects
const ELEMENTS := 7


# ---- healing ----------------------------------------------------------------------------------

## What every healing of the hero is multiplied by.
static func healing(stats, level: int) -> float:
	if stats == null or not Rules.flag("fight.life_lines", true):
		return 1.0
	return maxf(0.0, 1.0 + stats._gives("Bonus_Healing_Received_Percent") + stats._number("Core_Stat_Bonus_Healing_Received_Percent", level)) \
		* clampf(1.0 - stats._gives("Reduced_Healing_Received_Percent"), 0.0, 1.0) * (1.0 + DungeonAffixes.more("healing"))


## `much` life given to the hero, with what makes more of it; what he got. A dead one gets none.
static func heal(stats, hero, much: float) -> float:
	if hero == null or much <= 0.0 or not ("life" in hero and "life_max" in hero) or float(hero.life) <= 0.0:
		return 0.0
	var had := float(hero.life)
	hero.life = maxf(had, minf(float(hero.life_max), had + much * healing(stats, int(hero.level) if "level" in hero else 1)))
	return float(hero.life) - had


## Life that comes back each second ("You recover n Life every second", whatever the attribute's name says).
static func regen(stats, level: int) -> float:
	return maxf(0.0, stats._number("Hitpoints_Regen_Per_Second_Total", level) + stats._gives("No_Damage_Taken_Flat_Hitpoints_Regen_Per_Second")
		+ stats._gives("No_Damage_Taken_Flat_Hitpoints_Regen_Per_Second_Unscaled_By_Player_Health"))


static func tick(c, dt: float) -> void:
	if c.hero == null or not Rules.flag("fight.life_lines", true) or not ("level" in c.hero):
		return
	var v := regen(c.stats, int(c.hero.level))
	if v > 0.0:
		heal(c.stats, c.hero, v * dt)


# ---- speed ------------------------------------------------------------------------------------

## What boots and the like add to the hero's speed: the attribute table's Movement_Bonus_Total.
static func speed(stats) -> float:
	return stats._gives("Movement_Bonus_Run_Speed") + stats._gives("Combined_Speed_Percent_Bonus") + DungeonAffixes.more("speed") if Rules.flag("hero.speed_of_things", true) else 0.0


## The hero's speed as a part of the plain one: Movement_Scalar_Capped_Total. `told`: [added, times] of the powers' lines; `slowed`: what a
## slow leaves. The cap's number is set by the program, no record has it: OURS (hero.speed_most).
static func pace(stats, told: Array, slowed := 1.0, most := -1.0) -> float:
	return minf(most if most > 0.0 else Rules.num("hero.speed_most", 2.0), maxf(0.0, 1.0 + speed(stats) + float(told[0])) * float(told[1]) * slowed)


# ---- lucky hits -------------------------------------------------------------------------------

## The chance (0..1) that a blow of the skill `use` is a lucky hit.
## `state`: what is known of the foe (combat.gd state_with); its "felt" may hold lines of "lucky" (a mercenary's talent, mercenaries.gd).
static func chance(stats, use: Dictionary, barrier := false, state := {}) -> float:
	var own := float(use.get("lucky", 0.0))
	if own <= 0.0 or use.has("dot"):
		return 0.0
	var more: float = stats._gives("Combat_Effect_Chance_Bonus") + stats._gives("Combat_Effect_Chance_Bonus_Per_Damage_Type", int(use.get("damage_type", 0))) \
		+ stats._tag_gives("Hit_Effect_Chance_Bonus_Per_Skill_Tag", use)
	if int(use.get("power", -1)) > 0:
		more += stats._gives("Combat_Effect_Chance_Bonus_Per_Skill", int(use.power))
	if barrier:
		more += stats._gives("Combat_Effect_Chance_Bonus_Barrier_Active")
	var told: Array = stats._told_gives("lucky", use, state, int(use.get("damage_type", 0)))
	return clampf(own * maxf(0.0, 1.0 + more + float(told[0])) * float(told[1]), 0.0, 1.0)


# The numbers written in the line's text outside its holes: {"share" ("40%"), "plain" ("2 Seconds")}; the same in every language.
static var _said := {}
static func said(storage, label: String) -> Dictionary:
	if not _said.has(label):
		var bare := RegEx.create_from_string("\\[[^\\]]*\\]|\\{[^}]*\\}").sub(String(storage.text(LINES, label)), " ", true)
		var out := {}
		for m in RegEx.create_from_string("(\\d+(?:[.,]\\d+)?)(\\s*%)?").search_all(bare):
			var v := float(m.get_string(1).replace(",", "."))
			var what := "share" if m.get_string(2) != "" else "plain"
			if not out.has(what):
				out[what] = v / 100.0 if what == "share" else v
		if bare.strip_edges() == "":
			return out      # no text read: asked again
		_said[label] = out
	return _said[label]


## What a lucky hit may do with what is worn: [{what, chance, ...}]. `crit`: the blow was a critical one.
static func effects(stats, type: int, crit := false) -> Array:
	var out := []
	if stats.given.is_empty() and stats.running_given.is_empty():
		return out
	for k in KINDS:
		var p: float = stats._gives("On_Hit_CC_Proc_Chance", k)
		if p > 0.0:
			out.append({"what": "lay", "chance": p, "lay": {"cc": k, "seconds": float(said(stats.storage, "On_Hit_CC_Proc_Chance").get("plain", 0.0))}})
		p = stats._gives("On_Crit_CC_Proc_Chance", k) if crit else 0.0
		if p > 0.0:
			out.append({"what": "lay", "chance": p, "lay": {"cc": k, "seconds": float(said(stats.storage, "On_Crit_CC_Proc_Chance").get("plain", 0.0))}})
	for e in out:
		_how_much(stats, e.lay)
	if stats._gives("Generic_LuckyHit_CC_Any") > 0.0:
		out.append({"what": "any", "chance": stats._gives("Generic_LuckyHit_CC_Any"), "seconds": float(said(stats.storage, "Generic_LuckyHit_CC_Any").get("plain", 0.0))})
	for n in ["On_Hit_Berserk_Proc_Chance", "Generic_LuckyHit_Berserking_Manual"]:
		if stats._gives(n) > 0.0:
			out.append({"what": "berserk", "chance": stats._gives(n)})
	if stats._gives("On_Hit_Knockback_Proc_Chance") > 0.0:
		out.append({"what": "throw", "chance": stats._gives("On_Hit_Knockback_Proc_Chance")})
	if stats._gives("On_Hit_Vulnerable_Proc_Chance") > 0.0:
		out.append({"what": "lay", "chance": stats._gives("On_Hit_Vulnerable_Proc_Chance"), "lay": {"vulnerable": true, "seconds": stats._gives("On_Hit_Vulnerable_Proc_Duration_Seconds")}})
	if stats._gives("On_Hit_Weakened_Proc_Chance") > 0.0:
		out.append({"what": "lay", "chance": stats._gives("On_Hit_Weakened_Proc_Chance"), "lay": {"cc": States.WEAKENED, "seconds": stats._gives("On_Hit_Weakened_Proc_Duration_Seconds"),
			"v": float(stats.numbers_of_states().get("weakened", 0.0))}})
	if stats._gives("On_Hit_Execute_Low_Health_Non_Elite_Chance") > 0.0:
		out.append({"what": "execute", "chance": stats._gives("On_Hit_Execute_Low_Health_Non_Elite_Chance")})
	var life: float = stats._gives("Proc_Flat_Hitpoints_On_Hit") + stats._gives("Proc_Flat_Hitpoints_On_Hit_Unscaled_By_Player_Health")
	if life > 0.0:
		out.append({"what": "heal", "chance": float(stats.lucky.life), "v": life})
	var flat: float = stats._gives("Proc_Resource_On_Hit_Flat_All_Primary") + stats._gives("Proc_Resource_On_Hit_Flat", type)
	if flat > 0.0:
		out.append({"what": "resource", "chance": float(stats.lucky.resource), "v": flat})
	var share: float = stats._gives("Proc_Resource_On_Hit_Percent_All_Primary") + stats._gives("Proc_Resource_On_Hit_Percent", type)
	if share > 0.0:
		out.append({"what": "resource", "chance": float(stats.lucky.resource), "share": share})
	for e in ELEMENTS:
		var v: float = stats._gives("Proc_Flat_Element_Damage_On_Hit", e)
		if v > 0.0:
			out.append({"what": "damage", "chance": float(said(stats.storage, "Proc_Flat_Element_Damage_On_Hit").get("share", 0.0)), "v": v, "damage_type": e})
	if stats._gives("Weapon_On_Hit_Percent_Bleed_Proc_Chance") > 0.0:
		out.append({"what": "bleed", "chance": stats._gives("Weapon_On_Hit_Percent_Bleed_Proc_Chance"), "v": stats._gives("Weapon_On_Hit_Percent_Bleed_Proc_Damage"),
			"seconds": stats._gives("Weapon_On_Hit_Percent_Bleed_Proc_Duration")})
	if stats._gives("On_Hit_Damage_Bonus_Proc_Chance") > 0.0:
		out.append({"what": "stronger", "chance": stats._gives("On_Hit_Damage_Bonus_Proc_Chance"), "v": stats._gives("On_Hit_Damage_Bonus_Percent"), "seconds": stats._gives("On_Hit_Damage_Bonus_Duration")})
	return out


# How strong a slow or a chill of a lucky hit is.
static func _how_much(stats, lay: Dictionary) -> void:
	if int(lay.cc) == States.CHILL:
		lay["v"] = float(stats.lucky.chill)
	elif int(lay.cc) == States.SLOW:
		lay["v"] = (stats.fight_numbers.slows as Array)[clampi(Rules.whole("fight.lucky_slow", 1), 0, 2)]


## A blow of the hero's or of one he called has struck `a` (combat.gd strike, lands). `times`: the part of a whole blow it is (one beat of
## a place that deals a skill's blow over its time).
static func hit(c, a: Dictionary, use: Dictionary, crit: bool, times := 1.0) -> void:
	if use.get("by_mercenary", false) or not Rules.flag("fight.lucky_hits", true):
		return
	var all := effects(c.stats, int(c.hero.get("resource_type")) if c.hero != null and "resource_type" in c.hero else -1, crit)
	var his: bool = c.mercenaries != null and c.mercenaries.waits_for_luck()      # (a talent of who goes with him: "Lucky Hit: ...")
	var told: bool = c.powers.lucky(c.stats)      # ("Lucky Hit: ..." of a power: power_lines.gd)
	var ways: bool = c.way.waits_for_luck(c)
	if all.is_empty() and not his and not told and not ways:
		return
	var state: Dictionary = c.state_with(a)
	var own := chance(c.stats, use, c.guard.barrier() > 0.0, state) * clampf(times, 0.0, 1.0)
	if his:
		c.mercenaries.lucky(c, a, own)
	if told and own > 0.0:
		c.powers.happened(c.stats, "lucky", use, state, a, own)
		if crit:
			c.powers.happened(c.stats, "lucky_crit", use, state, a, own)
	if ways and own > 0.0:
		c.way.event(c, "lucky", use, state, a, own)
		if crit:
			c.way.event(c, "lucky_crit", use, state, a, own)
	for e in all:
		if c.rng.randf() < own * float(e.chance):
			_does(c, a, use, e)


static func _does(c, a: Dictionary, use: Dictionary, e: Dictionary) -> void:
	var level := int(c.hero.level) if c.hero != null and "level" in c.hero else 1
	var of := {"power": int(use.get("power", -1)), "name": String(use.get("name", "")), "tags": use.get("tags", [])}
	var stands: bool = not a.get("dead", false) and is_instance_valid(a.get("node"))
	print("combat: a lucky hit of %s: %s" % [of.name, e])
	match String(e.what):
		"heal":
			heal(c.stats, c.hero, float(e.v))
		"resource":
			if c.hero.has_method("give_resource"):
				c.hero.give_resource(float(e.v) if e.has("v") else float(e.share) * float(c.hero.resource_max))
		"stronger":
			c.powers.begin(c.stats, "lucky:stronger", [{"what": "damage", "v": float(e.v), "seconds": float(e.seconds)}])
		"lay", "any":
			if stands and c.ambient.life_of(a) > 0.0:
				var lay: Dictionary = e.lay if e.has("lay") else {"cc": c.HeroStates.any_kind(c.rng), "seconds": float(e.seconds)}
				if not e.has("lay"):
					_how_much(c.stats, lay)
				c._lay_on(a, of.merged({"lays": [lay]}), level, c.state_with(a))
		"berserk":
			c.HeroStates.berserk(c)
		"throw":
			if stands and c.mercenaries != null and c.ambient.life_of(a) > 0.0:
				c.mercenaries._shove(c, a, (c.hero as Node3D).position, Rules.num("mercenaries.knock_back", 3.0))
		"bleed":
			if stands and c.ambient.life_of(a) > 0.0 and float(e.seconds) > 0.0:
				States.burn(a, "lucky:bleed", float(e.v) * c.stats.weapon_damage(level) / float(e.seconds), float(e.seconds), 0, 1, of.merged({"damage_type": 0, "dot": true}))
		"damage":
			if stands:
				c.deals(a, of.merged({"damage_type": int(e.damage_type)}), float(e.v), (c.hero as Node3D).position, {}, false)
		"execute":
			if stands and a.has("fight") and c.ambient.life_of(a) > 0.0:
				var state: Dictionary = c.state_with(a)
				if state.get("low", false) and not state.get("elite", false):
					c.deals(a, of.merged({"damage_type": int(use.get("damage_type", 0))}), float(a.life) * 100.0, (c.hero as Node3D).position, {}, false)


# ---- thorns, life on hits and kills -----------------------------------------------------------

## What one who strikes the hero takes. `fortified`: the hero's Fortify is no less than his life.
static func thorns_of(stats, level: int, fortified := false) -> float:
	var v: float = stats._number("Thorns_Flat_Total", level)
	return v * (1.0 + (stats._gives("Thorns_Percent_Bonus_While_Fortified") if fortified else 0.0)) * stats.core_times(level) if v > 0.0 else 0.0


## `a`'s blow has met the hero.
static func thorns(c, a: Dictionary) -> void:
	if not Rules.flag("fight.thorns", true) or a.get("dead", false) or not is_instance_valid(a.get("node")) or not ("level" in c.hero):
		return
	var v := thorns_of(c.stats, int(c.hero.level), "life" in c.hero and float(c.stacks.fort) > 0.0 and float(c.stacks.fort) >= float(c.hero.life))
	if v <= 0.0 or not c.ambient.harmable(a):
		return
	print("combat: thorns give %.1f to %d" % [v, int(a.get("actor", -1))])
	c.deals(a, {"damage_type": 0, "name": "thorns", "thorns": true}, v, (c.hero as Node3D).position, {}, false)


## Damage of the hero's has taken `taken` from a foe, over time or at once.
static func dealt(c, taken: float) -> void:
	if taken <= 0.0 or c.hero == null or not Rules.flag("fight.life_lines", true) or not ("level" in c.hero):
		return
	var level := int(c.hero.level)
	var v: float = c.stats._number("Hitpoints_On_Hit_Total", level) + c.stats._gives("Flat_Hitpoints_On_Hit_Unscaled_By_Player_Health") + taken * c.stats._gives("Steal_Health_Percent")
	if v > 0.0:
		heal(c.stats, c.hero, v)


## The hero has felled one. `elite`: a champion, an elite or a boss.
static func kill(c, elite: bool) -> void:
	if c.hero == null or not ("level" in c.hero):
		return
	if Rules.flag("fight.life_lines", true):
		var v: float = c.stats._number("Hitpoints_On_Kill_Total", int(c.hero.level))
		if v > 0.0:
			heal(c.stats, c.hero, v)
	if not Rules.flag("hero.speed_of_things", true):
		return
	var runs: float = c.stats._gives("Movement_Bonus_On_Elite_Kill") if elite else 0.0
	if runs > 0.0:
		_hurries(c, "elite", runs, c.stats._gives("Movement_Bonus_On_Elite_Kill_Duration"))
	runs = c.stats._gives("Generic_MovementSpeed_AfterKillAny")
	if runs > 0.0:
		_hurries(c, "kill", runs, float(said(c.stats.storage, "Generic_MovementSpeed_AfterKillAny").get("plain", 0.0)))


static func potion(c) -> void:
	var runs: float = c.stats._gives("Generic_Potion_GrantsMovementSpeed_AnyHP")
	if runs > 0.0 and Rules.flag("hero.speed_of_things", true):
		_hurries(c, "potion", runs, float(said(c.stats.storage, "Generic_Potion_GrantsMovementSpeed_AnyHP").get("plain", 0.0)))


static func _hurries(c, why: String, v: float, seconds: float) -> void:
	if seconds > 0.0:
		c.powers.begin(c.stats, "worn:" + why, [{"what": "move", "v": v, "seconds": seconds}])


# ---- those he called --------------------------------------------------------------------------

## What the lines for summoned ones make of a blow of theirs. `pet`: {"type" (PetType's gbid, -1), "unit" (of the necromancer's army: 0
## warriors, 1 mages, 2 the golem; -1: none)}.
static func pet_damage(stats, pet: Dictionary) -> float:
	var type := int(pet.get("type", -1))
	var unit := int(pet.get("unit", -1))
	var plain: float = stats._gives("Pet_Damage_Bonus_Percent")
	var k: float = 1.0 + stats._gives("Multiplicative_Damage_Percent_Bonus_Type_All_Pets")
	if type != -1:
		plain += stats._gives("Pet_Damage_Bonus_Percent_Per_Pet_Type", type)
	if unit >= 0:
		plain += stats._gives("NecroArmy_Pet_Type_Damage_Bonus_Pct", unit)
		k *= (1.0 + stats._gives("Multiplicative_NecroArmy_Pet_Type_Damage_Bonus_Pct", unit)) * stats.pet_times(unit)
	return maxf(0.0, 1.0 + plain) * k


## How many times as often such a one strikes, and as fast he goes.
static func pet_haste(stats, pet: Dictionary) -> float:
	var unit := int(pet.get("unit", -1))
	return maxf(0.1, 1.0 + stats._gives("Pet_Attack_Speed_Bonus_Percent") + (stats._gives("NecroArmy_Pet_Type_Attack_Speed_Bonus_Pct", unit) if unit >= 0 else 0.0))


static func pet_pace(stats) -> float:
	return maxf(0.1, 1.0 + stats._gives("Pet_Move_Speed_Bonus_Percent"))


static func _inherits(stats) -> float:
	return Rules.num("fight.summon_inherits", 0.3) + stats._gives("Pet_Inherit_Attrib_Bonus_Pct")


# The line `name` for the necromancer's army, of his unit alone.
static func _of_unit(stats, name: String, pet: Dictionary) -> float:
	return stats._gives(name, int(pet.unit)) if int(pet.get("unit", -1)) >= 0 else 0.0


## His whole life, of a hero with `life`. (Necromancer_Golem SF_1 multiplies the two: "(1 + Pet_Health_Bonus_Percent) * (1 + NecroArmy_Pet_Type_Health_Bonus_Pct#2)")
static func pet_life(stats, pet: Dictionary, life: float) -> float:
	return maxf(1.0, (life * _inherits(stats) + stats._gives("Pet_Flat_Health")) * (1.0 + stats._gives("Pet_Health_Bonus_Percent")) * (1.0 + _of_unit(stats, "NecroArmy_Pet_Type_Health_Bonus_Pct", pet)))


## What a foe's blow leaves of itself on him.
static func pet_through(stats, pet: Dictionary, level: int, damage_type: int) -> float:
	var part: float = _inherits(stats)
	var armor: float = stats.armor_share(level, part * (1.0 + stats._gives("Pet_Armor_Bonus_Percent") + _of_unit(stats, "NecroArmy_Pet_Type_Armor_Bonus_Pct", pet)))
	var resist: float = stats.resistance_share(level, damage_type, part * (1.0 + stats._gives("Pet_All_Resistance_Bonus_Percent") + _of_unit(stats, "NecroArmy_Pet_Type_All_Resist_Bonus_Pct", pet)))
	return (1.0 - armor) * (1.0 - resist) * clampf(1.0 - stats._gives("Pet_Damage_Reduction_Percent"), 0.0, 1.0)


## What one who strikes him takes.
static func pet_thorns(stats, pet: Dictionary, level: int) -> float:
	var part: float = _of_unit(stats, "NecroArmy_Pet_Type_Inherit_Thorns_Bonus_Pct", pet) + (stats._gives("NecroArmy_All_Pet_Types_Inherit_Thorns_Bonus_Pct") if int(pet.get("unit", -1)) >= 0 else 0.0)
	return thorns_of(stats, level) * part if part > 0.0 else 0.0
