# The places the hero's skills take (skill_zones.gd): curses, blizzards, defiled ground, a roar, with the real combat.gd and the game's records, on
# a made-up flat ground: no window, no world.
#   timeout 110 Godot --headless --path <repo> res://viewer/checks/check_zones.tscn -- <game dir> <definitions.json> [list]
# NOT CHECKED here: how they look.
extends "res://viewer/checks/check_summons.gd"

const States = preload("res://viewer/states.gd")


func _foe(at: Vector3) -> Dictionary:
	var a: Dictionary = arena.add(foe, at, CLIPS)
	arena.life_of(a)
	a.life_max = 1e9
	a.life = 1e9
	a["held_still"] = true
	c._fighters_of = null
	return a


# Two foes by each other and one far off; each stays where it is.
func _three(use: Dictionary) -> Array:
	c.zones.clear()
	arena.take_out(_new([use]))
	return [_foe(Vector3(2.0, 0.25, 0)), _foe(Vector3(2.0, 1.75, 0)), _foe(Vector3(2.0, 25.25, 0))]


func _run(them: Array, seconds: float) -> void:
	var at: Array = them.map(func(a): return a.node.position)
	var t := 0.0
	while t < seconds:
		_go(DT)
		for i in them.size():
			them[i].node.position = at[i]
		t += DT


func _lost(them: Array) -> Array:
	return them.map(func(a): return 1e9 - float(a.life))


func _checks(ids: Dictionary, args: PackedStringArray) -> void:
	var by := {}
	for cl in CLASSES:
		for sk in c.stats.skills(int(ids.get(String(cl).to_lower(), -1))).skills:
			var use: Dictionary = c.hero_skill(int(ids[String(cl).to_lower()]), int(sk.power))
			if not (use.get("zones", []) as Array).is_empty():
				by[String(use.name)] = use
	_say(by.size() >= 25, "%d skills take a place" % by.size())
	var bad := []
	for n in by:
		var use: Dictionary = by[n]
		var z: Dictionary = use.zones[0]
		if not z.alone or z.holds:      # (a wall hurts nobody: check_recasts.gd)
			continue
		var them := _three(use)
		if n == "Rogue_PoisonTrap" or n == "Rogue_DeathTrap" or not hero.skill(0):
			c.used(use)
		_run(them, float(use.get("hit_at", 0.0)) + 0.3 + (0.0 if z.laid else float(z.arms) + minf(float(z.seconds), 3.0)))
		var lost := _lost(them)
		var marked: Array = them.map(func(a): return a.has("states") or a.has("cursed"))
		if args.has("list"):
			print("  %s: %s %s" % [n, lost.map(func(x): return roundi(x)), marked])
		var both: bool = lost[0] > 0.0 and lost[1] > 0.0 or marked[0] and marked[1]
		if not (both or z.burst and lost[0] + lost[1] > 0.0) or lost[2] > 0.0 or marked[2]:
			bad.append("%s %s %s" % [n, lost, marked])
	_say(bad.is_empty(), "each takes those near, and not the one 25 m off %s" % [bad])

	# a curse
	var use: Dictionary = by["Necromancer_Decrepify"]
	var them := _three(use)
	c.used(use)
	_run(them, float(use.get("hit_at", 0.0)) + 0.2)
	var told: float = c.stats.numbers_of_states().weakened
	_say(told > 0.0 and is_equal_approx(States.weakened(them[0]), 1.0 - told) and States.weakened(them[2]) == 1.0, "Decrepify: the cursed deal %.0f %% less, the far one does not" % (told * 100.0))
	_say(States.pace(them[0], c.stats.numbers_of_states()) < 1.0 and float(them[0].states.kinds[States.WEAKENED].left) > float(use.zones[0].weak_for) - 1.0, "and go slower, for %.0f s" % float(use.zones[0].weak_for))
	use = by["Necromancer_IronMaiden"]
	them = _three(use)
	for a in them:
		a["peace"] = true      # no blow of theirs: the curse alone
	c.used(use)
	_run(them, float(use.get("hit_at", 0.0)) + 0.2)
	var was := _lost(them)
	_run(them, float(use.zones[0].every) + 0.2)
	_say(was[0] == 0.0 and _lost(them)[0] > 0.0, "Iron Maiden: %.0f after %.0f s" % [_lost(them)[0], use.zones[0].every])
	was = _lost(them)
	c.zones.acts(c, them[0])
	_say(_lost(them)[0] > was[0] and _lost(them)[1] == was[1], "and %.0f as the cursed one strikes" % (_lost(them)[0] - was[0]))
	_run(them, float(use.zones[0].seconds))
	_say(not them[0].has("cursed") and not them[0].has("shows"), "over after %.0f s" % use.zones[0].seconds)

	# damage over time in a place
	use = by["Sorcerer_Blizzard"]
	var z: Dictionary = use.zones[0]
	them = _three(use)
	c.used(use)
	_run(them, float(use.get("hit_at", 0.0)) + float(z.seconds) + 0.5)
	var one: float = c.stats.dot_damage(z.dots[0], use, 60, {})
	var got: float = _lost(them)[0] / one
	_say(absf(got - float(z.seconds)) < 1.2, "Blizzard: %.1f s' worth of damage in its %.1f s" % [got, z.seconds])
	was = _lost(them)
	_run(them, 1.0)
	_say(_lost(them) == was and c.zones.out.is_empty(), "then no more")
	use = by["Necromancer_Blight"]
	them = _three(use)
	c.strike(them[0], use, 60)
	was = _lost(them)
	_run(them, 2.0)
	_say(was[0] > 0.0 and was[1] == 0.0 and _lost(them)[1] > 0.0 and _lost(them)[0] > was[0], "Blight: the blow takes one, its defiled area both")
	c.zones.clear()
