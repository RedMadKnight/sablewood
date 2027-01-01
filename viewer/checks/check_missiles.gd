# Which missile a shooter sends (viewer/missiles.gd), read from the game's records, and its way through the air. No window.
#   Godot --headless --path <repo> res://viewer/checks/check_missiles.tscn -- <game dir> <definitions.json> [census]
# `census`: how many of the foes' and the followers' far blows have one.
extends Node

const Combat = preload("res://viewer/combat.gd")
const Missiles = preload("res://viewer/missiles.gd")
const Depends = preload("res://viewer/depends.gd")
const Rules = preload("res://viewer/rules.gd")
var _fails := 0


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check: FAIL <game dir> <definitions.json>")
		get_tree().quit(1)
		return
	var ids := {}
	for e in s.toc_entries(1):
		ids[String(e.name)] = int(e.id)
	var c := Combat.new(s)
	var t := Time.get_ticks_msec()
	Depends.actors_of(s, 187952)
	print("check: the table of what depends on what read in %d ms: %d powers with actors or powers" % [Time.get_ticks_msec() - t, (Depends._of.get(Depends.POWERS, {}) as Dictionary).size()])
	# whose shot is which: the archer's bolt, the goatman's spear, the shaman's ball in the colours of the three
	for e in [["skeleton_ranged_phys", "skeleton_ranged_bolt"], ["Goatman_ranged_phys", "goatmanRanged_spear"], ["fallen_shaman", "FallenShaman_Fireball_Projectile"],
			["fallen_shaman_cold", "fallen_shaman_projectile_cold"], ["fallen_shaman_lightning", "fallen_shaman_projectile_lightning"]]:
		var got := []
		for at in c.monster(int(ids.get(e[0], -1))).get("attacks", []):
			if not (at.missile as Dictionary).is_empty():
				got.append(String(s.sno_info(int(at.missile.actor)).get("name", "")))
				_say(not (at.missile.shows as Array).is_empty(), "%s: %s shows %s" % [e[0], at.name, at.missile.shows])
		_say(e[1] in got, "%s sends %s: %s" % [e[0], e[1], got])
	_say((c.monster(int(ids["skeleton_melee_phys"])).attack.missile as Dictionary).is_empty(), "who strikes with a sword sends none")
	# through the air: from him to one who walks, in the time of its flight
	var stage := Node3D.new()
	add_child(stage)
	var by := Node3D.new()
	var to := Node3D.new()
	stage.add_child(by)
	stage.add_child(to)
	to.position = Vector3(0, 10, 0)
	c.ambient = stage
	c.hero = to
	var shot: Dictionary = c.monster(int(ids["skeleton_ranged_phys"])).attacks.filter(func(a): return not (a.missile as Dictionary).is_empty())[0]
	var seconds: float = c.loose({"node": by}, shot, to, 10.0)
	var told := float(shot.missile.speed)      # (the power's own, by its formula)
	_say(is_equal_approx(seconds, 10.0 / (told if told > 0.0 else Rules.num("fight.projectile_speed", 20.0))) and c.missiles.bodies().size() == 1, "one is in the air for %.2f s" % seconds)
	var node: Node3D = c.missiles.bodies()[0][1]
	c.missiles.tick(seconds * 0.5)
	to.position = Vector3(10, 10, 0)
	_say(node.position.distance_to(Vector3(0, 5, Rules.num("fight.missile_height", 1.2))) < 0.01 and node.basis.x.distance_to(Vector3(0, 1, 0)) < 0.01, "halfway at %s, turned %s" % [node.position, node.basis.x])
	c.missiles.tick(seconds * 0.49)
	_say(node.position.distance_to(to.position) < 1.6, "it goes after one who walks on")
	c.missiles.tick(seconds * 0.1)
	_say(c.missiles.bodies().is_empty() and node.is_queued_for_deletion(), "it is gone when it is there")
	_say(is_zero_approx(c.loose({"node": by}, shot.merged({"reach": 2.0}, true), to, 1.0)) and c.missiles.bodies().is_empty(), "a blow by hand sends none")
	if "census" in args:
		_census(s, c, ids)
	print("check: %s" % ("all passed" if _fails == 0 else "%d FAILED" % _fails))
	get_tree().quit(1 if _fails > 0 else 0)


func _census(s, c, ids: Dictionary) -> void:
	var until := Time.get_ticks_msec() + 25000
	var names: Array = ids.keys()
	names.shuffle()
	var far := {}
	var with := {}
	var none := {}
	var foes := 0
	var several := 0
	var gives := 0
	var silent := {}
	for n in names:
		if Time.get_ticks_msec() > until:
			break
		var along: bool = String(n).contains("_Follower")
		if not along and not String(s.record_json(int(ids[n]))).contains("snoMonsterFamily"):
			continue
		var m: Dictionary = c.monster(int(ids[n]), along)
		if m.is_empty() or (m.attacks as Array).is_empty():
			continue
		foes += 1
		gives += int(m.gives)
		if not m.gives:
			silent[n] = true
		for at in m.attacks:
			if float(at.reach) >= Rules.num("fight.ranged_from", 3.0):
				far[at.name] = true
				if (at.missile as Dictionary).is_empty():
					none[at.name] = float(at.reach)
				else:
					with[at.name] = String(s.sno_info(int(at.missile.actor)).get("name", ""))
				if Depends.actors_of(s, int(at.power)).filter(func(x): return not (c._rec(x).get("ptProjData", []) as Array).is_empty()).size() > 1:
					several += 1
		if along:
			print("census: %s: %s" % [n, (m.attacks as Array).map(func(at): return [at.name, at.reach, s.sno_info(int(at.missile.get("actor", -1))).get("name", "")])])
	print("census: %d fighters; %d far blows, %d with a missile, %d without; %d times one of several; %d name a treasure class" % [foes, far.size(), with.size(), none.size(), several, gives])
	print("census: with: ", with.keys().slice(0, 14).map(func(k): return [k, with[k]]))
	print("census: without: ", none.keys().slice(0, 25).map(func(k): return [k, none[k]]))
	print("census: no treasure class: ", silent.keys().slice(0, 40))
