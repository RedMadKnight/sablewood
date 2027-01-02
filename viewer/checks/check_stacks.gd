# What the hero's skills heap up and spend, Fortify, and what the upgrades of the skill tree add (skill_stacks.gd, power_lines.gd _adds), with the real
# combat.gd and the game's records on a made-up flat ground: no window, no world.
#   timeout 110 Godot --headless --path <repo> res://viewer/checks/check_stacks.tscn -- <game dir> <definitions.json>
# NOT CHECKED here: the pictures and their numbers on the screen.
extends "res://viewer/checks/check_zones.gd"

var ids_ := {}


# The skill `name` with the upgrades whose shown names are `with`.
func _with(name: String, with := []) -> Dictionary:
	var by := {}
	for e in c.storage.toc_entries(29):
		if String(e.name) == name:
			by["power"] = int(e.id)
	for e in c.storage.toc_entries(42):
		if String(e.name) == "Power_" + name:
			by["texts"] = c.storage.texts(int(e.id))
	var p = c.stats.power_record(by.power)
	var got := {}
	for m in p.arMods:
		if String(by.texts.get("Mod%d_Name" % int(m.dwModId), "")) in with:
			got[int(m.szName) & 0xFFFFFFFF] = true
	_say(got.size() == with.size(), "%s: upgrades %s" % [name, with])
	c.stats.mods = {by.power: got}
	return c.hero_skill(int(ids_[name.get_slice("_", 0).to_lower().replace("x1", "barbarian") + "m"]), by.power)


func _hurt(times := 1) -> void:
	for i in times:
		c._tell("hurt", {"damage_type": 0, "part": 0.01})


func _checks(ids: Dictionary, _args: PackedStringArray) -> void:
	ids_ = ids
	var st = c.stacks
	var kinds: Dictionary = c.stats.stack_kinds()
	_say(kinds.size() == 6 and ["arbiter", "demonform", "shadowform"].all(func(k): return kinds.has(k)) and kinds.resolve.most == 8 and kinds.ferocity.most == 4 and kinds.overpower.most == 4, "the keywords' own numbers: %s" % [kinds.keys()])

	# Resolve: armor while there is one, a blow takes one
	var use := _with("Barbarian_IronSkin", ["Resolve"])
	var them := _three(use)
	for a in them:
		a["peace"] = true
	st.clear()
	c.powers.clear(c.stats)
	var bare: float = c.stats._told_gives("armor", {}, {}, 0)[0]
	c.used(use)
	var two: int = st.count("resolve")
	var up: float = c.stats._told_gives("armor", {}, {}, 0)[0] - bare
	_say(two == 2 and is_equal_approx(up, kinds.resolve.v), "Iron Skin: %d Resolve, armor +%.2f" % [two, up])
	_say(c.guard.shown().any(func(g): return int(g.get("n", 0)) == 2), "it is among the pictures")
	_go(6.0)
	_say(st.count("resolve") == 2, "it has no time of its own")
	_hurt()
	_say(st.count("resolve") == 1 and c.stats._told_gives("armor", {}, {}, 0)[0] > bare, "a blow takes one, the armor stays")
	_hurt(2)
	_say(st.count("resolve") == 0 and is_equal_approx(c.stats._told_gives("armor", {}, {}, 0)[0], bare), "the last one takes the armor")
	for i in 9:
		c.used(use)
	_say(st.count("resolve") == 8, "no more than 8")

	# Ferocity: by the stack, for its time
	use = _with("Barbarian_Frenzy", ["Ferocity"])
	them = _three(use)
	st.clear()
	c.powers.clear(c.stats)
	var slow: float = c.stats.attacks_per_second(use)
	c.used(use)
	c.used(use)
	_say(st.count("ferocity") == 2 and is_equal_approx(c.stats.attacks_per_second(use) - slow, 2.0 * kinds.ferocity.v * c.stats.held_speed), "Frenzy: 2 Ferocity, speed %.2f from %.2f" % [c.stats.attacks_per_second(use), slow])
	_go(float(kinds.ferocity.lasts) + 0.2)
	_say(st.count("ferocity") == 0 and is_equal_approx(c.stats.attacks_per_second(use), slow), "over after %.0f s" % kinds.ferocity.lasts)

	# Overpower: overfilled, spent for a greater blow
	use = _with("Sorcerer_Inferno", ["Overpower"])
	them = _three(use)
	st.clear()
	st.gain(c, "overpower", 4)
	c.used(use)
	_say(st.count("overpower") == 6, "Inferno overfills: %d" % st.count("overpower"))
	c.zones.clear()
	use = _with("Barbarian_Upheaval", ["Overpower"])
	them = _three(use)
	var had: int = st.count("overpower")
	c.used(use)
	_say(st.count("overpower") == had - 1 and is_equal_approx(float(use.points_times), 1.2), "Upheaval spends one, its blow x%.2f" % use.points_times)
	st.clear()
	c.powers.clear(c.stats)
	c.used(use)
	_say(is_equal_approx(float(use.points_times), 1.0), "with none to spend it is the plain blow")

	# what is spent counts for damage over time too
	use = _with("Sorcerer_Blizzard")
	var dot: Dictionary = use.zones[0].dots[0]
	_say(is_equal_approx(c.stats.dot_damage(dot, use.merged({"stack_times": 1.5}), 60, {}), 1.5 * c.stats.dot_damage(dot, use, 60, {})), "damage over time grows as the blow does")

	# Fortify
	use = _with("Barbarian_RallyingCry", ["Fortify"])
	_say((use.gives_stacks as Array).any(func(g): return g.kind == "fortify"), "Rallying Cry fortifies: %s" % [use.gives_stacks.map(func(g): return [g.kind, g.v])])
	them = _three(use)
	for a in them:
		a["peace"] = true
	st.clear()
	hero.life = hero.life_max * 0.5
	c.used(use)
	var held: float = st.fort / hero.life_max
	_go(1.0)
	var healed: float = hero.life / hero.life_max - 0.5
	_say(held > 0.0 and healed > 0.01 and healed < lerpf(0.01, 0.1, held) + 0.006 and is_equal_approx(st.fort / hero.life_max + healed, held), "%.2f of his life held, %.3f of it back in a second" % [held, healed])

	# Dark Shroud and its upgrades
	use = _with("Rogue_DarkShroud")
	them = _three(use)
	st.clear()
	c.powers.clear(c.stats)
	c.used(use)
	var id := "own:%d" % int(use.power)
	var gives := func(w: String) -> Array: return c.stats._told_gives(w, {}, {}, 0)
	_say(st.count(id) == 5 and is_equal_approx(gives.call("resist")[0], 5 * use.heap.v) and is_equal_approx(gives.call("reduction")[1], 1.0 - use.heap.full), "Dark Shroud: 5 shadows, resistance %.2f, blows x%.2f" % [gives.call("resist")[0], gives.call("reduction")[1]])
	_hurt()
	_say(st.count(id) == 4 and is_equal_approx(gives.call("resist")[0], 4 * use.heap.v) and gives.call("reduction")[1] == 1.0, "a blow takes one, and with it the reduction")
	_hurt(4)
	_say(not st.heaps.has(id) and gives.call("resist")[0] == 0.0, "then there are none")
	use = _with("Rogue_DarkShroud", ["Movement Speed", "Critical Strike", "Healing"])
	st.clear()
	c.powers.clear(c.stats)
	c.used(use)
	_say(is_equal_approx(gives.call("move")[0], 5 * 0.05) and is_equal_approx(gives.call("crit_chance")[0], 0.05), "its upgrades: movement by the shadow, critical strikes while there is one")
	hero.life = hero.life_max * 0.5
	_hurt()
	_say(is_equal_approx(hero.life / hero.life_max, 0.6), "and life for a shadow gone")

	# Grizzly Rage
	use = _with("Druid_GrizzlyRage")
	them = _three(use)
	st.clear()
	c.powers.clear(c.stats)
	c.used(use)
	id = "own:%d" % int(use.power)
	var first: float = gives.call("damage")[1]
	_hurt(3)
	_say(is_equal_approx(gives.call("damage")[1], first * (1.0 + 3 * use.heap.v)), "Grizzly Rage: three blows, damage x%.2f" % (gives.call("damage")[1] / first))
	_hurt(60)
	_say(st.count(id) == use.heap.most and is_equal_approx(gives.call("damage")[1] / first, 2.5), "no more than x%.2f" % (gives.call("damage")[1] / first))
	_go(float(use.heap.lasts) + 0.3)
	_say(not st.heaps.has(id) and gives.call("damage")[1] == 1.0, "over after %.0f s" % use.heap.lasts)
	_hurt()
	_say(not st.heaps.has(id), "and does not begin again by itself")

	# an upgrade's lasting line is the skill's own; each second of Fortress; a passive one on the bar
	use = _with("Barbarian_Rend", ["Cast Speed"])
	them = _three(use)
	c.powers.clear(c.stats)
	c.guard.clear()
	_go(0.2)
	_say(is_equal_approx(c.stats.attacks_per_second(use) - c.stats.attacks_per_second({}), 0.2 * c.stats.held_speed), "Rend's cast speed is Rend's alone")
	use = _with("Spiritborn_Gorilla_Defensive1")
	them = _three(use)
	for a in them:
		a["peace"] = true
	st.clear()
	_go(11.0)
	_say(st.count("resolve") == 2, "Armored Hide on the bar: %d Resolve in 11 s" % st.count("resolve"))
	use = _with("Paladin_Fortress")
	them = _three(use)
	for a in them:
		a["peace"] = true
	st.clear()
	c.used(use)
	_go(1.2)
	_say(st.count("resolve") == 4, "Fortress: %d in 1.2 s" % st.count("resolve"))
	c.attach(arena, hero)
	_say(st.heaps.is_empty() and st.fort == 0.0 and c.guard.shown().is_empty(), "another world: all is over")
	Rules.for_now("fight.stacks", false)
	c.used(use)
	_go(1.0)
	_say(st.heaps.is_empty(), "the rule switches it off")
	Rules.for_now("fight.stacks", true)
	c.stats.mods = {}
