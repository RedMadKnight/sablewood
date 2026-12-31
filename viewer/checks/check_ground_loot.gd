# What a kill leaves lies on the ground, in the beam its quality has by the globals' record, till it is taken:
#   Godot --headless --path <repo> --script res://viewer/checks/check_ground_loot.gd -- <game folder> <definitions.json>
extends SceneTree

var _bad := 0


func _say(good: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if good else "FAIL", what])
	if not good:
		_bad += 1


class Amb extends Node3D:
	var actors := []
	var storage = null


class Bag:
	var room := true
	var has := []
	func add(item: Dictionary, _n := 1) -> int:
		if not room:
			return 1
		has.append(item)
		return 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var st = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not st.open(args[0]) or not st.load_definitions(args[1]):
		print("check: FAIL no storage")
		quit(1)
		return
	root.get_node("Game").storage = st
	var Ground = load("res://viewer/ground_loot.gd")
	var StateLooks = load("res://viewer/state_looks.gd")
	var data: Dictionary = Ground.read(st)
	_say(not data.is_empty() and data.radius == 0.5, "the globals' word is read")
	for q in 7:
		var says: Dictionary = Ground.of_quality(data, q, 0)
		var got := {"items": []}
		var taking := {"items": []}
		StateLooks._events(st, int(says.beam), 0.0, -1, false, 0, 0, Transform3D.IDENTITY, false, got.items)
		StateLooks._events(st, int(says.take), 0.0, -1, false, 0, 0, Transform3D.IDENTITY, false, taking.items)
		_say(int(says.beam) > 0 and not got.items.is_empty() and says.hang >= 0.5 and (int(says.land) > 0) == (q > 0),
			"quality %d: beam %d of %d parts, taking %d of %d, landing sound %d, flies %.2f s" % [q, says.beam, got.items.size(), says.take, taking.items.size(), says.land, says.hang])
	_say(Ground.of_quality(data, 3, 2).beam != Ground.of_quality(data, 3, 0).beam, "an ancestral legendary thing has a beam of its own: %d" % Ground.of_quality(data, 3, 2).beam)
	var amb := Amb.new()
	root.add_child(amb)
	var fight = load("res://viewer/combat.gd").new(st)
	fight.ambient = amb
	var ground = Ground.new()
	root.add_child(ground)
	var bag := Bag.new()
	ground.ambient = amb
	ground.combat = fight
	ground.inventory = bag
	ground._data = data
	var heard := []
	ground.taken.connect(func(what): heard.append(what))
	_say(ground.put({"sno": 1, "name": "a sword", "quality": 3}, 7, Vector3(5, 5, 1)) and ground.things().is_empty(), "a thing flies: nothing to take yet")
	for i in 40:
		ground.tick(0.02, null)
	_say(ground.things().size() == 1 and ground.bodies().size() == 1 and ground.bodies()[0][0].shows.has("fx155611"), "it lies in its beam: %s" % [ground.bodies().map(func(b): return b[0])])
	var a: Dictionary = ground.things()[0]
	bag.room = false
	_say(not ground.take(a) and ground.things().size() == 1, "with no room in the bag it stays")
	bag.room = true
	_say(ground.take(a) and bag.has.size() == 1 and ground.things().is_empty() and heard.size() == 1 and int(heard[0].actor) == 7, "taken, it is in the bag and told of")
	_say(not ground.take(a) and bag.has.size() == 1, "it cannot be taken twice")
	for i in 120:
		ground.tick(0.02, null)
	_say(ground.bodies().is_empty(), "the effect of the taking ends")
	ground.put({"sno": 1, "name": "a ring", "quality": 0}, 7, Vector3.ZERO)
	amb.get_child(amb.get_child_count() - 1).free()
	ground.tick(0.02, null)
	_say(bag.has.size() == 2 and ground._lie.is_empty(), "what a world left behind had is in the bag")
	print("check: all well" if _bad == 0 else "check: failed")
	quit(0 if _bad == 0 else 1)
