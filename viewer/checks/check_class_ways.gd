# What a class has of its own beside its skills (class_ways.gd, way_lines.gd, way_fight.gd): a paladin's oaths, a warlock's shards, a sorcerer's
# enchantments, a barbarian's expertise and technique, a necromancer's kinds of servant; chosen, counted, done in the fight, kept in a save. On the
# made-up ground of check_summons.gd, with the real combat.gd and the game's records.
#   timeout 110 Godot --headless --path <repo> res://viewer/checks/check_class_ways.tscn -- <game dir> <definitions.json>
extends "res://viewer/checks/check_hero_states.gd"

const ClassWays = preload("res://viewer/class_ways.gd")
const Skills = preload("res://viewer/skills.gd")
const UiWays = preload("res://viewer/ui_ways.gd")
const OwnBars = preload("res://viewer/own_bars.gd")

var classes := {}      # "Paladin" -> SNO
var record := {}
var who := ""
var ids_ := {}


func _id(name: String) -> int:
	return c.stats.power_named(name)


func _type(name: String) -> int:
	for e in c.storage.toc_entries(98):
		if String(e.name) == name:
			return int(e.id)
	return 0


# A hero of a class with these choices: {key: [the options' names or ids]}.
func _be(of: String, chosen: Dictionary, held := 0, hands := []) -> void:
	who = of
	record = JSON.parse_string(c.storage.record_json(int(classes[of])))
	ClassWays.picked = []
	ClassWays.ways = {}
	for k in chosen:
		ClassWays.ways[k] = (chosen[k] as Array).map(func(x): return _id(x) if x is String else int(x))
	ClassWays.hands = hands
	for x in [c.powers, c.way, c.stacks, c.guard]:
		if x == c.powers:
			x.clear(c.stats)
		else:
			x.clear()
	c.stats.wear([], {}, int(classes[of]), 60, held)
	c.worn_changed()
	c.forms.now(c)


func _use(name: String) -> Dictionary:
	return c.hero_skill(int(ids_[(who + "M").to_lower()]), _id(name)).merged({"learned": true, "spent": 0.0}, true)


func _told(what: String, use := {}, state := {}) -> Array:
	return c.stats._told_gives(what, use, state, int(use.get("damage_type", 0)))


func _acts(kind: String) -> Array:
	return c.stats.way_acts.filter(func(a): return a.act == kind)


func _checks(ids: Dictionary, _args: PackedStringArray) -> void:
	ids_ = ids
	for r in [["class.ways", true], ["class.expertise", true], ["fight.forms", true], ["fight.berserking", true], ["fight.foe_crit", 0.0], ["fight.lucky_hits", true], ["fight.stacks", true], ["fight.timed_powers", true],
			["fight.powers_count", true], ["fight.zones", true], ["fight.skill_gains", true]]:
		Rules.for_now(r[0], r[1])
	for e in c.storage.toc_entries(74):
		var r = JSON.parse_string(c.storage.record_json(int(e.id)))
		for n in ["Barbarian", "Sorcerer", "Necromancer", "Paladin", "Warlock", "Spiritborn", "Druid", "Rogue"]:
			if r is Dictionary and String(e.name) == n:
				classes[n] = int(e.id)
	_say(classes.size() == 8, "the classes: %s" % classes)
	_read()
	_barbarian()
	_paladin()
	_sorcerer()
	_necromancer()
	_warlock()
	_kept()
	_shown()


# The chooser over a page: a row for each thing to choose, a click chooses.
func _shown() -> void:
	for n in classes:
		var data := UiWays.read(null, c.storage, int(classes[n]))
		if data.is_empty():
			continue
		var skills = Skills.new()
		var page := Control.new()
		add_child(page)
		var of_skills: bool = n == "Sorcerer"
		UiWays.show(page, data, skills, 60, of_skills)
		var rows: Array = page.find_children("*", "Button", true, false)
		_say(not rows.is_empty() and rows.all(func(b): return not b.disabled and b.text != ""), "%s: %d buttons, %s" % [n, rows.size(), ", ".join(rows.map(func(b): return b.text)).left(260)])
		var held := ClassWays.groups(data.record, data.enchants, skills.ways).filter(func(g): return (g.key == "enchant") == of_skills)
		skills.pick_way(String(held[0].key), int(held[0].options[0].id), 1)
		UiWays.show(page, data, skills, 60, of_skills)
		_say(page.get_children().size() == 1 and page.find_children("*", "Label", true, false)[0].text.contains("(1/"), "%s: one chosen: %s" % [n, page.find_children("*", "Label", true, false)[0].text])
		UiWays.show(page, data, skills, 5, of_skills)
		_say(page.find_children("*", "Button", true, false).any(func(b): return b.disabled), "%s: closed at level 5" % n)
		page.queue_free()


func _read() -> void:
	var of: Dictionary = PowerLines.ways(c.storage).of
	var none := 0
	for id in of:
		none += 1 if of[id].lines.is_empty() and of[id].acts.is_empty() else 0
	_say(of.size() >= 90 and none <= 40, "%d powers of the classes' ways, %d give nothing that is counted" % [of.size(), none])
	for n in classes:
		var r = JSON.parse_string(c.storage.record_json(int(classes[n])))
		var groups := ClassWays.groups(r, PowerLines.ways(c.storage).enchants.get(classes[n], []))
		print("check: %s chooses: %s" % [n, groups.map(func(g): return "%s %s of %d" % [g.key, g.places, g.options.size()])])
		_say(groups.is_empty() == (n in ["Druid", "Rogue"]), "%s has %d things to choose" % [n, groups.size()])
		var ui := UiWays.read(null, c.storage, int(classes[n]))
		_say(ui.is_empty() == groups.is_empty() and groups.all(func(g): return g.options.all(func(o): return ui.names.get(int(o.id), "") != "")), "%s: the names: %s" % [n, ", ".join(ui.get("names", {}).values()).left(300)])


func _barbarian() -> void:
	var sword := _type("Sword")
	var sword2 := _type("Sword2H")
	var mace := _type("Mace")
	var mace2 := _type("Mace2H")
	var axe2 := _type("Axe2H")
	_say(sword > 0 and mace2 > 0, "item types %s" % [[sword, sword2, mace, mace2, axe2]])
	_be("Barbarian", {}, axe2, [axe2])
	var blow := _use("Barbarian_Bash")
	var one: float = _told("damage", blow, {"vulnerable": true})[1]
	_say(one > 1.05 and _near(_told("damage", blow)[1], 1.0), "with a two-handed axe x%.3f to a vulnerable foe, none to another" % one)
	_be("Barbarian", {"technique": ["Barbarian_WeaponExpertise_2HAxe"]}, axe2, [axe2])
	_say(_near(_told("damage", blow, {"vulnerable": true})[1] - 1.0, (one - 1.0) * 2.0), "the same kind as the technique: twice, x%.3f" % _told("damage", blow, {"vulnerable": true})[1])
	_be("Barbarian", {"technique": ["Barbarian_WeaponExpertise_2HAxe"]}, mace, [mace, mace])
	var two: float = _told("damage", blow, {"cc2": true})[1]
	_say(_near(_told("damage", blow, {"vulnerable": true})[1], one) and _near(two, _told("damage", blow, {"boss": true})[1]), "held two maces: to a stunned one and a boss x%.3f, the technique's axe x%.3f" % [two, one])
	_be("Barbarian", {}, mace, [mace])
	_say(_near(two - 1.0, 2.0 * (_told("damage", blow, {"cc2": true})[1] - 1.0)), "one mace: half of it, x%.3f" % _told("damage", blow, {"cc2": true})[1])
	_be("Barbarian", {}, sword2, [sword2])
	var a := _new([blow])
	var hit: float = c.strike(a, blow, 60)
	var dot: Dictionary = (a.states.dots as Dictionary).values()[0] if a.has("states") and not a.states.dots.is_empty() else {}
	var w: Dictionary = _acts("bleed")[0] if not _acts("bleed").is_empty() else {"v": 0.0, "seconds": 0.0}
	_say(float(w.v) > 0.0 and float(w.seconds) > 0.0, "a two-handed sword: %.0f %% of the blow as bleeding over %.0f s: %s of %.0f" % [100.0 * float(w.v), float(w.seconds), dot.get("each", 0.0), hit])
	_say(a.has("states") and a.states.dots.has("way:%d" % int(w.get("power", 0))) and _near(float(a.states.dots["way:%d" % int(w.power)].each) * float(w.seconds) / hit, float(w.v)), "the bleeding is that share of it")
	_be("Barbarian", {}, sword, [sword])
	var fury: Array = c.stats.timed.filter(func(l): return l.what == "restore")
	_say(fury.size() == 1, "a one-handed sword: %s" % [fury.map(func(l): return "%.0f %% for %.0f of Fury" % [100.0 * float(l.chance), float(l.v)])])


func _paladin() -> void:
	_be("Paladin", {"oath": ["Paladin_Oath_Zealot"]})
	var s: Dictionary = _acts("state")[0]
	var zeal := _use("Paladin_Advance_lunge").merged({"tags": s.tags}, true)
	_say((_use("Paladin_Trinity").tags as Array).any(func(t): return (s.tags as Array).has(t)), "a skill of the Zealot, Fervor %d at most for %.0f s" % [int(s.most), float(s.seconds)])
	var a := _new([zeal])
	for i in 5:
		c.used(zeal)
	_say(c.stacks.count("fervor") == int(s.most) and int(s.most) == 3, "five uses give %d of Fervor" % c.stacks.count("fervor"))
	c.way.tick(c, DT)
	_say(_told("reduction")[0] > 0.0 or _told("reduction")[1] != 1.0, "at the most of it he takes less: %s; Fortify %.0f" % [_told("reduction"), c.stacks.fort])
	var fort: float = c.stacks.fort
	_say(fort > 0.0, "and a use fortifies him")
	var life: float = a.life
	c.way.struck(c, a, zeal, 1000.0, true)
	_say(_near((life - float(a.life)) / 1000.0, 3.0 * float(_acts("echo")[0].v)), "a critical blow of 1000 echoes three times: %.0f" % (life - float(a.life)))
	c.way.struck(c, a, zeal, 1000.0, false)
	_say(_near((life - float(a.life)) / 1000.0, 3.0 * float(_acts("echo")[0].v)), "one that is not critical does not")
	_go(float(s.seconds) + 0.5)
	_say(c.stacks.count("fervor") == 0 and _told("reduction")[0] == 0.0, "after its time Fervor is gone and what it gave")
	_be("Paladin", {"oath": ["Paladin_Oath_Juggernaut"]})
	a = _new([])
	c.way.tick(c, DT)
	_say(c.stacks.count("resolve") == 1, "Juggernaut: at least %d of Resolve" % c.stacks.count("resolve"))
	c.stacks.gain(c, "resolve", 20)
	var most: int = c.stacks.count("resolve")
	c.stacks.event(c, "hurt", {})
	_say(c.stacks.count("resolve") == most, "a foe's blow takes none of %d" % most)
	var spend: Dictionary = _acts("spend")[0]
	var of: Dictionary = {}
	for n in ["Paladin_ShieldBash", "Paladin_BlessedShield", "Paladin_ShieldCharge"]:
		if _id(n) > 0 and of.is_empty() and WayHas(_use(n), spend.tags):
			of = _use(n)
	_say(not of.is_empty(), "a skill of the Juggernaut: %s" % of.get("name", ""))
	if most >= int(spend["take"]):
		c.used(of)
		_say(c.stacks.count("resolve") == most - int(spend["take"]) and _near(_told("damage", of)[1], 1.0 + float(spend.v)), "it spends %d of Resolve: x%.2f for %.0f s" % [int(spend["take"]), _told("damage", of)[1], float(spend.seconds)])
	else:
		_say(false, "only %d of Resolve, %d asked" % [most, int(spend["take"])])
	_be("Paladin", {"oath": ["Paladin_Oath_Judgement"]})
	var basic := _use("Paladin_HolyBolt") if _id("Paladin_HolyBolt") > 0 else {}
	for n in ["Paladin_HolyBolt", "Paladin_Advance", "Paladin_Brandish", "Paladin_Clash"]:
		if (basic.is_empty() or not WayHas(basic, _acts("mark")[0].tags)) and _id(n) > 0:
			basic = _use(n)
	_say(WayHas(basic, _acts("mark")[0].tags), "a basic skill of the Judicator: %s" % basic.get("name", ""))
	a = _new([basic])
	c.strike(a, basic, 60)
	_say(c.way._marked.size() == 1, "it marks whom it strikes")
	var felt: float = c.stats._told_gives("damage", {}, c.state_with(a), 0)[1]
	_say(felt > 1.5, "who is marked takes x%.2f until he dies" % felt)
	life = a.life
	_go(2.5)
	_say(c.way._marked.size() == 1 and a.life == life, "the mark holds 2.5 s")
	_go(1.0)
	_say(c.way._marked.is_empty() and float(a.life) < life, "and bursts for %.0f after 3" % (life - float(a.life)))
	_be("Paladin", {"oath": ["Paladin_Oath_Angel"]})
	s = _acts("state")[0]
	var slow: float = _told("move")[1]
	var wing := {"power": 1, "name": "one of the Disciple's", "learned": true, "tags": s.tags, "cooldown": 10.0, "spent": 0.0}
	c.used(wing.merged({"cooldown": 0.0}, true))
	_say(c.stacks.count("arbiter") == 0, "the Disciple: a skill without a cooldown does not change him")
	c.used(wing)
	c.forms.now(c)
	_say(c.stacks.count("arbiter") == 1 and _near(_told("move")[1] / slow, 1.15) and _told("damage", wing)[1] > 1.5, "one with it: an Arbiter for %.0f s, his pace x%.2f, his skills x%.2f" % [float(s.seconds), _told("move")[1], _told("damage", wing)[1]])


func WayHas(use: Dictionary, tags: Array) -> bool:
	return c.WayFight._has(use, tags)


func _sorcerer() -> void:
	var enchants: Array = PowerLines.ways(c.storage).enchants.get(classes.Sorcerer, [])
	_say(enchants.size() >= 20, "%d enchantments" % enchants.size())
	_be("Sorcerer", {"enchant": ["Sorcerer_Enchantment_Meteor", "Sorcerer_Enchantment_Hydra", "Sorcerer_Enchantment_FireBall"]})
	_say(_acts("cast").size() == 2, "two places at level 60: %d count" % _acts("cast").size())
	var bolt: Dictionary = c.hero_skill(int(ids_.sorcererm), int(enchants.filter(func(e): return int(e[1]) == _id("Sorcerer_Enchantment_Firebolt"))[0][0])).merged({"learned": true, "spent": 0.0}, true)
	_say(float(bolt.get("scalar", 0.0)) > 0.0, "the skill of an enchantment: %s" % bolt.get("name", ""))
	var a := _new([bolt])
	var meteor: Dictionary = _acts("cast").filter(func(w): return w.event == "lucky")[0]
	_say(float(meteor.chance) > 0.01 and float(meteor.chance) < 0.5, "Meteor: a chance of %.0f %%" % (100.0 * float(meteor.chance)))
	var n := 0
	for i in 400:
		var was: int = c.summons._late.size() + c.zones.out.size()
		HeroEffects.hit(c, a, bolt.merged({"lucky": 1.0}, true), false)
		n += 1 if c.summons._late.size() + c.zones.out.size() > was else 0
	_say(absf(n / 400.0 - float(meteor.chance)) < 0.05, "it falls %d times after 400 lucky hits" % n)
	var hydra: Dictionary = _acts("cast").filter(func(w): return w.event == "spent")[0]
	c.summons.clear()
	c.used(bolt.merged({"spent": float(hydra.amount) - 1.0}, true))
	_say(c.summons.lots.is_empty(), "Hydra: %.0f of mana spent call nobody" % (float(hydra.amount) - 1.0))
	c.used(bolt.merged({"spent": 2.0}, true))
	_say(c.summons.lots.size() == 1 and _near(float(c.summons.lots[0].left), float(hydra.seconds)), "the whole %.0f do, for %.0f s" % [float(hydra.amount), float(hydra.seconds)])
	_be("Sorcerer", {"enchant": ["Sorcerer_Enchantment_FlameShield", "Sorcerer_Enchantment_Frostbolt"]})
	a = _new([bolt])
	var lost: Dictionary = _acts("cast")[0]
	c._tell("hurt", {"part": float(lost.amount) * 0.6}, {}, a)
	_say(not c.guard.has("immune"), "Flame Shield: after %.0f %% of his life nothing" % (60.0 * float(lost.amount)))
	c._tell("hurt", {"part": float(lost.amount) * 0.6}, {}, a)
	_say(c.guard.has("immune"), "after as much again he is immune")
	c.guard.clear()
	c._tell("hurt", {"part": 1.0}, {}, a)
	_say(not c.guard.has("immune"), "and not again for %.0f s" % c.way._rest.values()[0])
	for i in 200:
		HeroEffects.hit(c, a, bolt.merged({"lucky": 1.0}, true), false)
	_say(a.has("states") and (a.states.kinds.has(States.CHILL) or a.states.kinds.has(States.FREEZE)), "Frostbolt: every blow chills")
	_be("Sorcerer", {"enchant": ["Sorcerer_Enchantment_IceArmor", "Sorcerer_Enchantment_FireBall"]})
	_say(c.WayFight.potion(c).get("full", false), "Ice Armor: a potion at full life")
	a = _new([bolt])
	var b: Dictionary = arena.add(foe, Vector3(9.5, 0.25, 0), CLIPS)
	arena.life_of(b)
	b.life_max = 1e9
	b.life = 1e9
	b["fight"] = {"state": "swing"}
	c._fighters_of = null
	c._tell("kill", bolt, {"dot": true}, a)
	_go(0.3)
	_say(float(b.life) < 1e9, "Fireball: who dies burning bursts on the one beside: %.0f" % (1e9 - float(b.life)))

	# every enchantment that brings a skill does
	var not_come := []
	for e in enchants:
		_be("Sorcerer", {"enchant": [int(e[1])]})
		for w in _acts("cast"):
			if w.event == "potion" or w.get("others", false):      # (Fireball asks for another foe beside: above)
				continue      # (the same way, by the event)
			a = _new([bolt])
			c.zones.out.clear()
			c.guard.clear()
			var came: bool = c.way._comes(c, w, a)
			_go(1.5)
			if not came:
				not_come.append(e)
	_say(not_come.is_empty(), "each skill of an enchantment comes: but for %s" % [not_come])


func _necromancer() -> void:
	var army: Array = record_of("Necromancer").tNecroData.arNecroArmyUnitTypes
	var kinds: Array = army[0].arSpecializations.map(func(k): return int(k.snoActor.sno))
	var raise := int(army[0].snoSkillBarPower.sno)
	var counted := func() -> Array:
		var use: Dictionary = c.hero_skill(int(ids_["necromancerm"]), raise)
		var k: Dictionary = (use.calls as Array).filter(func(x): return not x.command)[0]
		return [k.actors, maxi(int(k.count), int(k.most))]
	_be("Necromancer", {})
	var plain: Array = counted.call()
	_say(plain[0] == [kinds[0]], "nothing chosen: the first kind, %s" % [plain])
	_be("Necromancer", {"army0": [kinds[2]]})
	_say(counted.call()[0] == [kinds[2]], "the third kind chosen: %s" % [counted.call()])
	var up := ClassWays._list(army[0].arSpecializations[0].arUpgradeOptions).map(func(o): return int(o.snoUpgradePower.sno))
	_be("Necromancer", {"army0": [kinds[0]], "path0": [up[0]]})
	_say(counted.call()[1] == plain[1] + 2, "with the first upgrade %d instead of %d" % [counted.call()[1], plain[1]])
	_be("Necromancer", {"army0": [kinds[0]], "path0": [up[1]]})
	var a := _new([])
	c.way.struck(c, a, {"by_pet": {"unit": 0}, "tags": []}, 100.0, false)
	_say(a.has("states") and a.states.kinds.has(States.VULNERABLE), "with the second their blow makes vulnerable")
	a = _new([])
	c.way.struck(c, a, {"by_pet": {"unit": 1}, "tags": []}, 100.0, false)
	_say(not a.has("states"), "a mage's does not")
	_be("Necromancer", {"army0": [kinds[0]], "path0": [int(army[0].arSpecializations[0].tSacrifice.snoSacrificePower.sno)]})
	_say(_told("crit_chance")[0] > 0.0 and counted.call()[1] < plain[1], "sacrificed: critical chance +%.2f, %d of them" % [_told("crit_chance")[0], counted.call()[1]])
	var iron: Dictionary = army[2].arSpecializations[2]
	_be("Necromancer", {"army2": [int(iron.snoActor.sno)], "path2": [int(iron.tSacrifice.snoSacrificePower.sno)]})
	_say(c.stats.pet_times(2) < 0.9 and _told("crit_damage")[1] > 1.0, "the iron golem's: it deals x%.2f, his critical blows x%.2f" % [c.stats.pet_times(2), _told("crit_damage")[1]])
	# the bar over them
	var bar := OwnBars.read_servant(c.storage)
	_say(bar.size() == 1 and bar[0].fill != 0 and bar[0].wide > 0.0 and bar[0].high > 0.0, "the bar over a servant: %s" % [bar])
	_be("Necromancer", {})
	var use: Dictionary = c.hero_skill(int(ids_["necromancerm"]), raise)
	a = _new([use])
	c.used(use)
	_go(1.0)
	var bars: Array = c.summons.with_bars()
	_say(not bars.is_empty() and bars.all(func(p): return p.life == 1.0), "%d of %d raised have it" % [bars.size(), c.summons.shown().size()])
	for l in c.summons.lots:
		for p in l.pets:
			p.hurt = 0.25
	_say(c.summons.with_bars().all(func(p): return _near(p.life, 0.75)), "hurt: three quarters of it are left")


func record_of(n: String) -> Dictionary:
	return JSON.parse_string(c.storage.record_json(int(classes[n])))


func _warlock() -> void:
	_be("Warlock", {"shard": ["Warlock_ClassMechanic_Mastermind"], "fragment": ["Warlock_ClassMechanic_Mastermind_A"]})
	_say(int(c.stats.class_names.Warlock_Shard_Type) == 2 and int(c.stats.class_names.Warlock_Fragment_Index) == 0, "the formulas know the shard %d and its fragment %d" % [c.stats.class_names.Warlock_Shard_Type, c.stats.class_names.Warlock_Fragment_Index])
	var step := _use("Warlock_WraithStep")
	var a := _new([step])
	c.used(step)
	c.forms.now(c)
	_say(c.stacks.count("shadowform") > 0, "Nether Step gives %d of Shadowform" % c.stacks.count("shadowform"))
	var abyss := {"power": 1, "learned": true, "tags": _acts_tags("Warlock_ClassMechanic_Mastermind")}
	_say(_told("damage", abyss)[1] > 1.0 and _told("move")[0] > 0.0, "with it abyss skills x%.2f, his pace +%.2f" % [_told("damage", abyss)[1], _told("move")[0]])
	c.stacks.gain(c, "shadowform", 50)
	_say(c.stacks.count("shadowform") == int(c.stats.stack_kinds().shadowform.most) + c.WayFight.more_most(c.stats, "shadowform") and c.WayFight.more_most(c.stats, "shadowform") > 0, "the fragment raises the most of it to %d" % c.stacks.count("shadowform"))
	var had: int = c.stacks.count("shadowform")
	for i in 30:
		hero.position += Vector3(0.1, 0, 0)
		c.stacks.tick(c, DT)
	_say(c.stacks.count("shadowform") < had, "walking takes of it: %d left" % c.stacks.count("shadowform"))
	_be("Warlock", {"shard": ["Warlock_ClassMechanic_Legion"], "fragment": ["Warlock_ClassMechanic_Legion_B"]})
	a = _new([])
	c.way.tick(c, DT)
	_say(not c.guard.has("free"), "Legion: with no lesser demon he can be held")
	c.stats.own_now[_acts("free")[0]["while"]] = true
	c.way.tick(c, DT)
	_say(c.guard.has("free"), "with one he is unstoppable")
	_be("Warlock", {"shard": ["Warlock_ClassMechanic_Ritualist"]})
	c.stacks.gain(c, "overpower", 3)
	c.forms.now(c)
	_say(c.WayFight.more_most(c.stats, "overpower") > 0, "Ritualist: %d more of Overpower may be held" % c.WayFight.more_most(c.stats, "overpower"))
	var k: Dictionary = c.stats.stack_kinds().demonform
	_say(k.lines.size() == 2 and _near(k.lines[0].v, 0.2) and float(k.lasts) > 0.0, "Demonform: %s for %.0f s" % [k.lines, k.lasts])


func _acts_tags(power: String) -> Array:
	for l in PowerLines.ways(c.storage).of[_id(power)].lines:
		if l.has("tags"):
			return l.tags
	return []


func _kept() -> void:
	var s = Skills.new()
	s.pick_way("enchant", 11, 2)
	s.pick_way("enchant", 12, 2)
	s.pick_way("enchant", 13, 2)
	_say(s.ways == {"enchant": [12, 13]}, "a third choice in two places takes the first's: %s" % s.ways)
	s.pick_way("enchant", 12, 2)
	_say(s.ways == {"enchant": [13]}, "one chosen again is given up")
	s.pick_way("oath", 5)
	var saved = JSON.parse_string(JSON.stringify(s.to_save()))
	var t = Skills.new()
	t.from_save(saved)
	_say(t.ways == s.ways, "a save keeps them: %s" % t.ways)
