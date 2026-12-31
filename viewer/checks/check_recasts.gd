# Skills of several uses (arRecastPowerSequence), one that sets off others, and the wall round a place, with the real combat.gd and the game's records on a
# made-up flat ground: no window, no world.
#   timeout 110 Godot --headless --path <repo> res://viewer/checks/check_recasts.tscn -- <game dir> <definitions.json>
# NOT CHECKED here: how they look; the wall's pieces (nobody is put down here).
extends "res://viewer/checks/check_zones.gd"


func _checks(ids: Dictionary, _args: PackedStringArray) -> void:
	var by := {}
	var more := []
	for cl in CLASSES:
		for sk in c.stats.skills(int(ids.get(String(cl).to_lower(), -1))).skills:
			var use: Dictionary = c.hero_skill(int(ids[String(cl).to_lower()]), int(sk.power))
			by[String(use.get("name", ""))] = use
			if use.has("then"):
				more.append("%s: %s, %.0f s" % [use.name, use.then.map(func(t): return "%s x%.2f clip %d" % [t.name, t.scalar, t.anim]), use.recast_for])
	print("check: further uses: %s" % [more])

	var use: Dictionary = by["Barbarian_IronMaelstrom"]
	var them := _three(use)
	for a in them:
		a["peace"] = true
	_say(use.then.size() == 2 and use.then.all(func(t): return int(t.anim) > 0) and int(use.anim) > 0, "Iron Maelstrom: three uses, each with a clip")
	var dealt := []
	var did := []
	for i in 3:
		var was: float = _lost(them)[0]
		did.append(hero.skill(0))
		_run(them, 2.5)
		dealt.append(roundi(_lost(them)[0] - was))
	_say(did == [true, true, true] and dealt.all(func(x): return x > 0) and dealt[0] > dealt[2], "all three strike: %s" % [dealt])
	_say(them[0].has("states"), "the second leaves him bleeding")
	_say(not hero.skill(0) and float(hero.skill_waits[0]) > float(use.cooldown) * 0.5, "then it waits, %.0f s left" % hero.skill_waits[0])
	them = _three(use)
	hero.skill(0)
	_say(hero.skill_next.has(0) and hero.skill_waits[0] == 0.0, "after one use the next is ready")
	_run(them, float(use.recast_for) + 0.5)
	_say(not hero.skill_next.has(0) and hero.skill_waits[0] > 0.0, "not used in %.0f s: it waits" % use.recast_for)

	use = by["Sorcerer_UnstableCurrents"]
	var bolt: Dictionary = by["Sorcerer_FireBolt"]
	them = _three(use)
	for a in them:
		a["peace"] = true
	_say((use.triggers as Array).size() == 4, "Unstable Currents: %s" % [use.triggers.map(func(t): return t.name)])
	c.used(use)
	_say(_lost(them)[0] == 0.0, "itself it strikes nobody")
	for i in 8:
		c.used(bolt)
		_run(them, 0.5)
	var got: float = _lost(them)[0]
	_say(got > 0.0, "8 casts set off %.0f" % got)
	_run(them, 12.0)
	got = _lost(them)[0]
	c.used(bolt)
	_run(them, 1.0)
	_say(_lost(them)[0] == got and c.guard.sets_off.is_empty(), "over after its time")

	use = by["Necromancer_BonePrison"]
	var z: Dictionary = use.zones[0]
	them = _three(use)
	for a in them:
		a["peace"] = true
	c.used(use)
	_go(float(use.get("hit_at", 0.0)) + 0.1)
	_go(0.1)
	var at: Vector3 = c.zones.out[0].at
	_say(not (z.fence as Dictionary).is_empty(), "Bone Prison: a wall of %s, ring of %.2f m for %.0f s" % [z.fence, z.radius, z.seconds])
	them[0].node.position = at + Vector3(6, 0, 0)
	them[2].node.position = at + Vector3(0, 4.0, 0)
	_go(DT)
	them[0].node.position = at + Vector3(6, 0, 0)
	them[2].node.position = at + Vector3(0, 1.0, 0)
	_go(DT)
	_say(Vector2(them[0].node.position.x - at.x, them[0].node.position.y - at.y).length() < z.radius, "who is in it stays in")
	_say(Vector2(them[2].node.position.x - at.x, them[2].node.position.y - at.y).length() > z.radius, "who is not stays out")
	_run(them, z.seconds + 0.2)
	them[0].node.position = at + Vector3(6, 0, 0)
	_go(DT)
	_say(c.zones.out.is_empty() and Vector2(them[0].node.position.x - at.x, them[0].node.position.y - at.y).length() > 5.0, "then it is gone")
