# The boons of the druid's spirits (class_ways.gd) in the fight, each worn alone: what their sentences give (power_lines.gd) and that it
# happens: lucky hits of a power, cooldowns that run faster or are over, stacks, a Deadly Strike, a longer ultimate. On the made-up ground
# of check_summons.gd, with the real combat.gd and the game's records.
#   timeout 110 Godot --headless --path <repo> res://viewer/checks/check_boons.tscn -- <game dir> <definitions.json>
extends "res://viewer/checks/check_hero_states.gd"

const ClassWays = preload("res://viewer/class_ways.gd")

var by_name := {}      # the boons' names in the records -> SNO


func _boon(name: String) -> void:
	c.powers.clear(c.stats)
	c.stacks.clear()
	c.stats.wear([{"affixes": [], "powers": [by_name["Druid_Passive_" + name]]}] if name != "" else [], {}, cls, 60)
	c.worn_changed()
	c.forms.now(c)


func _gives(what: String, use := {}) -> Array:
	return c.stats._told_gives(what, use, {}, int(use.get("damage_type", 0)))


func _checks(ids: Dictionary, _args: PackedStringArray) -> void:
	for r in [["fight.forms", true], ["fight.berserking", true], ["fight.foe_crit", 0.0], ["fight.lucky_hits", true], ["fight.stacks", true], ["fight.timed_powers", true], ["fight.powers_count", true]]:
		Rules.for_now(r[0], r[1])
	var unread := []
	for e in c.storage.toc_entries(74):
		for b in ClassWays.boons(JSON.parse_string(c.storage.record_json(int(e.id)))).get("powers", []):
			var name := String(c.storage.sno_info(int(b.power)).name)
			by_name[name] = int(b.power)
			if not PowerLines.lines(c.storage).has(int(b.power)):
				unread.append(name)
	_say(by_name.size() == 16 and unread.is_empty(), "%d boons, not read: %s" % [by_name.size(), unread])
	var skills := ["Druid_Tornado", "Druid_Pulverize", "Druid_Shred_NEW", "Druid_CycloneArmor", "Druid_WolfPack", "Druid_GrizzlyRage", "Druid_Boulder"].map(func(n): return _skill(ids, "DruidM", n))
	_say(skills.all(func(u): return not u.is_empty()), "the druid's skills are there")
	var a := _new(skills)
	_boon("")
	_plain()
	_stacked(a, skills)
	_lucky(a, skills)
	_waits(skills)
	_longer(skills)


func _plain() -> void:
	var before: float = c.stats.dodge_chance(60)
	_boon("Deer_01")
	_say(_near(_gives("move")[0], 0.25) and _near(c.stats.dodge_chance(60), before + 0.25), "Deer 1: speed +%.2f, dodge %.2f" % [_gives("move")[0], c.stats.dodge_chance(60)])
	_boon("Deer_04")
	_say(_near(_gives("move")[0], 0.25) and _near(c.stats.deadly_factor({}, {}, 0.24), 2.0) and _near(c.stats.deadly_factor({}, {}, 0.26), 1.0), "Deer 4: a quarter of the blows are Deadly Strikes, twice as hard")
	_boon("Eagle_01")
	_say(_near(HeroEffects.chance(c.stats, {"lucky": 0.4}), 0.54) and _near(_gives("crit_chance")[0], 0.1), "Eagle 1: a lucky hit of 40 %% is one of %.0f %%" % (100.0 * HeroEffects.chance(c.stats, {"lucky": 0.4})))


func _stacked(a: Dictionary, skills: Array) -> void:
	_boon("Snake_01")
	c.used(skills[0])
	_say(c.stacks.count("overpower") == 0, "Snake 1: a storm skill gives no Overpower")
	c.used(skills[6])
	c.used(skills[6])
	c.forms.now(c)
	_say(c.stacks.count("overpower") == 2 and _near(_gives("damage", skills[6])[1], 1.1) and _near(_gives("damage", skills[0])[1], 1.0), "two earth skills give %d, earth skills strike x%.2f" % [c.stacks.count("overpower"), _gives("damage", skills[6])[1]])
	_boon("Snake_03")
	var was: float = _gives("damage", skills[2])[1]
	HeroStates.berserk(c)
	c.forms.now(c)
	_say(_near(was, 1.0) and _near(_gives("damage", skills[2])[1], 1.5) and _near(_gives("damage", skills[3])[1], 1.25), "Snake 3: Berserking, a wolf's skill strikes x%.2f, another x%.2f" % [_gives("damage", skills[2])[1], _gives("damage", skills[3])[1]])
	c.powers.end(c.stats, HeroStates.BERSERK_KEY)
	a.erase("states")


func _lucky(a: Dictionary, skills: Array) -> void:
	_boon("Snake_02")
	for i in 60:
		HeroEffects.hit(c, a, skills[1].merged({"lucky": 1.0}, true), false)
	_say(c.stacks.count("ferocity") == 0, "Snake 2: an earth skill's lucky hits give no Ferocity")
	var n := 0
	for i in 400:
		c.stacks.clear()
		HeroEffects.hit(c, a, skills[0].merged({"lucky": 0.5}, true), false)
		n += c.stacks.count("ferocity")
	_say(n > 20 and n < 65, "a storm skill's of a lucky chance of 50 %% give it %d times in 400 (20 %% of them: 40)" % n)
	_boon("Snake_02")
	var slow: float = _gives("speed", skills[0])[0]
	c.stacks.gain(c, "ferocity", 1)
	c.forms.now(c)
	_say(_near(_gives("speed", skills[0])[0] - _gives("speed", skills[1])[0], 0.15) and _near(slow, 0.0), "with Ferocity storm skills are faster by 0.15 than the others")
	_boon("Wolf_02")
	hero.resource_max = 100.0
	n = 0
	for i in 200:
		hero.resource = 0.0
		HeroEffects.hit(c, a, skills[1].merged({"lucky": 1.0}, true), false)
		n += 1 if _near(hero.resource, 15.0) else 0
	_say(n > 12 and n < 52, "Wolf 2: 15 of 100 Spirit came back %d times in 200 lucky hits (15 %%: 30)" % n)
	_boon("Snake_04")
	hero.skill_waits[5] = 1000.0
	hero.skill_waits[3] = 1000.0
	for i in 100:
		HeroEffects.hit(c, a, skills[6].merged({"lucky": 1.0}, true), false)
	n = roundi((1000.0 - float(hero.skill_waits[5])) / 4.0)
	_say(n > 14 and n < 48 and _near(float(hero.skill_waits[3]), 1000.0), "Snake 4: the ultimate's cooldown was cut by 4 s %d times in 100 lucky hits (30 %%), no other's" % n)
	hero.skill_waits.clear()


func _waits(skills: Array) -> void:
	_boon("Wolf_01")
	var n := 0
	for i in 200:
		hero.skill_waits[4] = 50.0
		hero.skill_waits[5] = 50.0
		c.used(skills[3])
		n += 1 if float(hero.skill_waits[4]) <= 0.0 else 0
	_say(n > 55 and n < 108 and _near(float(hero.skill_waits[5]), 50.0), "Wolf 1: after a skill with a cooldown the wolves' was over %d times in 200 (40 %%: 80), the ultimate's never" % n)
	c.used(skills[4])
	hero.skill_waits.clear()
	_boon("Wolf_03")
	_say(_near(c.stats.cooldown_rate(skills[3], skills), 1.0), "Wolf 3: nothing without Fortify")
	c.stacks.fort = float(hero.life_max)
	hero.life = float(hero.life_max)
	c.forms.now(c)
	_say(_near(c.stats.cooldown_rate(skills[3], skills), 1.4) and _near(c.stats.cooldown_rate(skills[3], skills + [skills[3]]), 1.2) and _near(c.stats.cooldown_rate(skills[0], skills), 1.0), "Fortified, a defensive skill's cooldown runs x%.2f, x%.2f each of two" % [c.stats.cooldown_rate(skills[3], skills), c.stats.cooldown_rate(skills[3], skills + [skills[3]])])
	c.stacks.clear()


func _longer(skills: Array) -> void:
	_boon("Wolf_04")
	_say(_near(c.stats.lasts_longer(skills[5]), 1.35) and _near(c.stats.lasts_longer(skills[3]), 1.0), "Wolf 4: an ultimate lasts x%.2f" % c.stats.lasts_longer(skills[5]))
	c.used(skills[5])
	var own: Array = skills[5].own.filter(func(l): return float(l.get("seconds", 0.0)) > 0.0)
	var left: float = float(c.stacks.heaps.get("own:%d" % int(skills[5].power), {}).get("left", 0.0))
	_say(not own.is_empty() and _near(left, 1.35 * float(skills[5].lasting)), "Grizzly Rage's own stacks last %.1f s of %.1f told" % [left, float(skills[5].lasting)])
	_boon("")
