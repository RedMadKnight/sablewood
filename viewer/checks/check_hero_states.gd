# The druid's forms, Berserking, traps and curses, the speed after a skill or an evade, the life of those he called, a foe's resistance
# to being impaired (hero_states.gd, summons.gd, hero_effects.gd pet_...), with the real combat.gd and the game's records on the made-up
# ground of check_summons.gd.
#   timeout 110 Godot --headless --path <repo> res://viewer/checks/check_hero_states.tscn -- <game dir> <definitions.json>
extends "res://viewer/checks/check_summons.gd"

const HeroStates = preload("res://viewer/hero_states.gd")
const HeroEffects = preload("res://viewer/hero_effects.gd")
const States = preload("res://viewer/states.gd")

var cls := -1


func _wear(lines: Dictionary) -> void:
	var affixes := []
	for k in lines:
		affixes.append({"kind": "power", "attributes": [k[0] if k is Array else k], "values": [lines[k]], "params": [k[1] if k is Array else -1]})
	c.stats.wear([{"affixes": affixes}] if not affixes.is_empty() else [], {}, cls, 60)
	c.worn_changed()


func _skill(ids: Dictionary, who: String, name: String) -> Dictionary:
	var actor := int(ids[who.to_lower()])
	cls = actor
	return c.hero_skill(actor, c.stats.power_named(name))


func _factor(a: Dictionary, lines: Dictionary) -> float:
	_wear({})
	var bare: float = c.stats.damage_factor({"damage_type": 0}, 60, c.state_with(a))
	_wear(lines)
	return c.stats.damage_factor({"damage_type": 0}, 60, c.state_with(a)) / bare


func _near(got: float, want: float) -> bool:
	return absf(got - want) < 0.005


func _checks(ids: Dictionary, _args: PackedStringArray) -> void:
	for r in [["fight.forms", true], ["fight.berserking", true], ["fight.speed_after", true], ["fight.summon_hurt", true], ["fight.summon_inherits", 0.3], ["fight.summon_down", 2.0],
			["fight.foe_crit", 0.0], ["fight.thorns", true], ["fight.lucky_hits", true]]:
		Rules.for_now(r[0], r[1])
	_forms(ids)
	_berserk(ids)
	_held(ids)
	_after(ids)
	_pets(ids)


func _forms(ids: Dictionary) -> void:
	var skills := ["Druid_Tornado", "Druid_Pulverize", "Druid_Shred_NEW", "Druid_CycloneArmor"].map(func(n): return _skill(ids, "DruidM", n))
	_say(skills.map(func(u): return HeroStates.form_of(u)) == [0, 1, 2, -1], "a tornado is a human's, Pulverize a bear's, Shred a wolf's, Cyclone Armor anyone's")
	var a := _new(skills)
	_wear({})
	hero.life_max = c.stats.hero_life(60)
	hero.life = hero.life_max * 0.5
	_go(0.2)
	var whole := float(hero.life_max)
	_say(c.forms.form == HeroStates.HUMAN and _near(c.stats._told_gives("cooldown", {}, {}, 0)[1], 0.85), "he begins as a human: cooldowns x%.2f" % c.stats._told_gives("cooldown", {}, {}, 0)[1])
	c.used(skills[1])
	_say(c.forms.form == HeroStates.BEAR and _near(float(hero.life_max) / whole, 1.2) and _near(float(hero.life) / float(hero.life_max), 0.5)
		and _near(c.stats.let_through(60, 0, {}), 0.85 * (1.0 - c.stats.armor_share(60)) * (1.0 - c.stats.resistance_share(60, 0))), "as a bear: life x%.2f, the same part of it left, a blow x%.2f" % [float(hero.life_max) / whole, c.stats._told_gives("reduction", {}, {}, 0)[1]])
	c.used(skills[3])
	_say(c.forms.form == HeroStates.BEAR, "Cyclone Armor leaves him a bear")
	_say(_near(_factor(a, {"Damage_Percent_Bonus_While_Shapeshifted": 0.2, ["Damage_Percent_Bonus_Per_Shapeshift_Form", 1]: 0.3}), 1.5), "lines for one shapeshifted and for the bear add up")
	_say(_near(_factor(a, {["Multiplicative_Damage_Percent_Bonus_Per_Shapeshift_Form", 2]: 0.5}), 1.0), "a wolf's line gives a bear nothing")
	_wear({})
	c.used(skills[2])
	_go(0.1)
	_say(c.forms.form == HeroStates.WOLF and _near(float(hero.life_max), whole) and _near(c.stats._told_gives("move", {}, {}, 0)[0], 0.15) and _near(c.stats._told_gives("speed", {}, {}, 0)[0], 0.2),
		"as a wolf: his own life again, speed +%.2f, attacks +%.2f" % [c.stats._told_gives("move", {}, {}, 0)[0], c.stats._told_gives("speed", {}, {}, 0)[0]])
	_wear({"Druid_Werewolf_MovementSpeed": 0.1})
	_go(0.1)
	_say(_near(c.stats._told_gives("move", {}, {}, 0)[0], 0.25), "a thing for the wolf put on: speed +%.2f" % c.stats._told_gives("move", {}, {}, 0)[0])
	_wear({})
	hero.set_skills([_skill(ids, "BarbarianM", "Barbarian_Bash")], {})
	_go(0.1)
	_say(c.forms.form == HeroStates.NO_FORM and c.stats._told_gives("move", {}, {}, 0)[0] == 0.0, "no such skill on the bar: no form")


func _berserk(ids: Dictionary) -> void:
	var bash := _skill(ids, "BarbarianM", "Barbarian_Bash")
	var a := _new([bash])
	_wear({"On_Hit_Berserk_Proc_Chance": 1.0})
	HeroEffects.hit(c, a, bash.merged({"lucky": 1.0}, true), false)
	_say(c.powers.runs(HeroStates.BERSERK_KEY) and _near(c.powers.left(HeroStates.BERSERK_KEY), 5.0), "a lucky hit makes him Berserking for %.1f s" % c.powers.left(HeroStates.BERSERK_KEY))
	_say(_near(c.stats._told_gives("damage", {}, {}, 0)[1], 1.25) and _near(c.stats._told_gives("move", {}, {}, 0)[0], 0.15), "damage x%.2f, speed +%.2f" % [c.stats._told_gives("damage", {}, {}, 0)[1], c.stats._told_gives("move", {}, {}, 0)[0]])
	_say(_near(_factor(a, {["Damage_Percent_Bonus_While_Affected_By_Power", c.stats.power_named(HeroStates.BERSERK)]: 0.4}), 1.4), "\"Damage while Berserking\" counts")
	_go(5.2)
	_say(not c.powers.runs(HeroStates.BERSERK_KEY) and _near(_factor(a, {["Damage_Percent_Bonus_While_Affected_By_Power", c.stats.power_named(HeroStates.BERSERK)]: 0.4}), 1.0), "and is over with it")
	_wear({"Barb_Berserking_MovementSpeed": 0.1, "Barb_Berserking_AttackSpeed": 0.2})
	HeroStates.berserk(c)
	_say(_near(c.stats._told_gives("move", {}, {}, 0)[0], 0.25) and _near(c.stats._told_gives("speed", {}, {}, 0)[0], 0.2), "things add to it: speed +%.2f, attacks +%.2f" % [c.stats._told_gives("move", {}, {}, 0)[0], c.stats._told_gives("speed", {}, {}, 0)[0]])
	c.powers.end(c.stats, HeroStates.BERSERK_KEY)
	_wear({"Generic_LuckyHit_CC_Any": 1.0})
	var got := {}
	for i in 40:
		a.erase("states")
		HeroEffects.hit(c, a, bash.merged({"lucky": 1.0}, true), false)
		for k in (a.get("states", {}) as Dictionary).get("kinds", {}):
			got[k] = true
	_say(got.size() >= 4, "\"a Random Crowd Control Effect\": %s in 40 hits" % ", ".join(got.keys().map(func(k): return String(States.NAMES.get(k, str(k))))))
	a.erase("states")
	_wear({})


func _held(ids: Dictionary) -> void:
	var trap := _skill(ids, "RogueM", "Rogue_PoisonTrap")
	_say(HeroStates.has_tag(trap, HeroStates.TRAP), "the poison trap has the trap's tag")
	var a := _new([trap])
	var line := {["Damage_Percent_Bonus_To_Targets_Affected_By_Skill_Tag", -465950571]: 0.5}      # (as Damage_to_Trapped has it)
	_say(_near(_factor(a, line), 1.0), "a foe no trap holds: nothing")
	HeroStates.holds(c, a, trap, 1.0)
	_say(_near(_factor(a, line), 1.5), "a trapped one takes x%.2f" % _factor(a, line))
	_wear({["Damage_Percent_Reduction_From_Targets_With_Skill_Tag", -465950571]: 0.2})
	_say(_near(c.stats.let_through(60, 0, c.state_with(a)) / c.stats.let_through(60, 0, {}), 0.8), "its blow does x%.2f" % (c.stats.let_through(60, 0, c.state_with(a)) / c.stats.let_through(60, 0, {})))
	_wear({})
	_go(1.2)
	_say(_near(_factor(a, line), 1.0), "and is free a second later")
	_wear({})
	a.node.position = Vector3(2, 0.25, 0)
	hero.skill(0)
	var held := false
	for i in 80:
		_go(DT)
		held = held or (c.state_with(a).get("under", []) as Array).has(HeroStates.tag(HeroStates.TRAP))
	_say(held, "one that stands in a real one is trapped")
	# a talent that lowers a foe's resistance to controls
	c.zones.clear()
	a.erase("states")
	a.erase("felt")
	var stun := {"power": 1, "name": "ours", "lays": [{"cc": 2, "seconds": 2.0}]}
	c._lay_on(a, stun, 60, c.state_with(a))
	var plain := float(a.states.kinds[2].left)
	a.erase("states")
	c._lay_on(a, {"power": 2, "name": "ours", "lays": [{"impair": 0.5, "seconds": 5.0}]}, 60, c.state_with(a))
	c._lay_on(a, stun, 60, c.state_with(a))
	_say(_near(plain, 2.0) and _near(float(a.states.kinds[2].left), 3.0), "half its resistance to controls gone: a stun of %.1f s lasts %.1f" % [plain, float(a.states.kinds[2].left)])


func _after(ids: Dictionary) -> void:
	var bash := _skill(ids, "BarbarianM", "Barbarian_Bash")
	_new([bash])
	_wear({"Mobility_Grants_MovementSpeed": 0.3, "Generic_AttackSpeed_After_Using_Defensive": 0.2, "Evade_Grants_AttackSpeed": 0.1, "Attack_Speed_Bonus_On_Dodge": 0.05, "Attack_Speed_Bonus_On_Dodge_Duration": 4.0})
	_go(0.1)
	c.used(bash)
	_say(c.stats._told_gives("move", {}, {}, 0)[0] == 0.0, "Bash gives no speed")
	c.used(_skill(ids, "BarbarianM", "Barbarian_Leap"))
	_say(_near(c.stats._told_gives("move", {}, {}, 0)[0], 0.3), "a leap does: +%.2f" % c.stats._told_gives("move", {}, {}, 0)[0])
	_go(2.2)
	_say(c.stats._told_gives("move", {}, {}, 0)[0] == 0.0, "for 2 s")
	c.forms.evaded(c, 0.4)
	_say(_near(c.stats._told_gives("speed", {}, {}, 0)[0], 0.1) and _near(c.powers.left("worn:Evade_Grants_AttackSpeed"), 3.0), "an evade: attacks +%.2f for %.1f s" % [c.stats._told_gives("speed", {}, {}, 0)[0], c.powers.left("worn:Evade_Grants_AttackSpeed")])
	c._tell("dodge")
	_say(_near(c.stats._told_gives("speed", {}, {}, 0)[0], 0.15), "a dodge: +%.2f" % c.stats._told_gives("speed", {}, {}, 0)[0])
	_wear({})


func _pets(ids: Dictionary) -> void:
	_say(["Druid_WolfPack", "Necromancer_Golem"].all(func(n): return _skill(ids, "DruidM" if n.begins_with("Druid") else "NecromancerM", n).pet.bar)
		and not _skill(ids, "SorcererM", "Sorcerer_Hydra").pet.bar, "wolves and the golem have a bar of life, the hydra none")
	var pack := _skill(ids, "DruidM", "Druid_WolfPack")
	var a := _new([pack])
	_wear({})
	a.node.position = Vector3(300, 0.25, 0)      # (its own blows are not asked here, and one of them may fell him at once)
	_go(0.5)
	hero.life_max = 1e5
	hero.life = 1e5
	var wolf: Dictionary = c.summons.shown()[0].a
	_say(c._stands_by(wolf), "a foe may go for a wolf")
	_say(_near(HeroEffects.pet_life(c.stats, pack.pet, 10000.0), 3000.0), "a wolf has %.0f of the hero's 10000" % HeroEffects.pet_life(c.stats, pack.pet, 10000.0))
	var golem := _skill(ids, "NecromancerM", "Necromancer_Golem")
	_wear({"Pet_Health_Bonus_Percent": 0.5, ["NecroArmy_Pet_Type_Health_Bonus_Pct", 2]: 1.0, "Pet_Damage_Reduction_Percent": 0.25, "Thorns_Flat": 100.0, ["NecroArmy_Pet_Type_Inherit_Thorns_Bonus_Pct", 2]: 0.5})
	_say(_near(HeroEffects.pet_life(c.stats, golem.pet, 10000.0) / 9000.0, 1.0), "the golem with lines for his life: %.0f" % HeroEffects.pet_life(c.stats, golem.pet, 10000.0))
	_say(HeroEffects.pet_through(c.stats, golem.pet, 60, 0) <= 0.75 and HeroEffects.pet_through(c.stats, golem.pet, 60, 0) > 0.3, "a blow leaves %.2f of itself on him" % HeroEffects.pet_through(c.stats, golem.pet, 60, 0))
	_say(_near(HeroEffects.pet_thorns(c.stats, golem.pet, 60) / HeroEffects.thorns_of(c.stats, 60), 0.5) and HeroEffects.pet_thorns(c.stats, pack.pet, 60) == 0.0, "half the hero's thorns, a wolf none")
	_wear({})
	a["struck_ally_with"] = {"scalar": 0.01, "damage_type": 0}
	c.ally_struck.emit(wolf, a)
	var of: Dictionary = c.summons.lots[0].pets[0]
	_say(float(of.hurt) > 0.0 and float(of.hurt) < 1.0 and of.state == "out", "a light blow takes %.1f %% of his life" % (100.0 * float(of.hurt)))
	a["struck_ally_with"] = {"scalar": 100.0, "damage_type": 0}
	c.ally_struck.emit(wolf, a)
	_say(of.state == "down" and of.a == null and not c._stands_by(wolf), "a great one fells him")
	_go(1.0)
	_say(c.summons.shown().filter(func(x): return x.a != null).size() == 1, "the other stays")
	_go(1.6)
	_say(of.state == "out" and of.a != null and float(of.hurt) == 0.0, "two seconds after, he is back whole")
	var mage := _skill(ids, "NecromancerM", "Necromancer_SkeletonMage")
	a = _new([mage])
	c.summons.used(c, mage)
	_go(0.5)
	a.node.position = Vector3(300, 0.25, 0)
	hero.life_max = 1e5
	hero.life = 1e5
	a["struck_ally_with"] = {"scalar": 100.0, "damage_type": 0}
	c.ally_struck.emit(c.summons.shown()[0].a, a)
	_go(3.0)
	_say(c.summons.shown().is_empty(), "a skeletal mage who falls is gone")
