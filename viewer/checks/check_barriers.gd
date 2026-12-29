# The barrier across the doorway of a boss's hall (viewer/barriers.gd): those the game's marker sets put down, and one raised and
# let down round a fight. No window.
#   Godot --headless --path <repo> res://viewer/checks/check_barriers.tscn -- <game dir> <definitions.json> [sets=<word>]
# `sets`: the marker sets whose names hold this word are looked through (without it those with "Boss"), for 40 s at most.
extends Node

const Devices = preload("res://viewer/devices.gd")
const Barriers = preload("res://viewer/barriers.gd")
const Bodies = preload("res://viewer/bodies.gd")
var _fails := 0


class Hero extends Node3D:
	var radius := 0.4


class Fight extends RefCounted:
	func monster(actor: int) -> Dictionary: return {"rarity": 4 if actor == 1 else 0}


class Stage extends Node:
	var actors := []


class View extends RefCounted:
	var ambient
	var hero
	var combat := Fight.new()
	var world: Node3D
	var bodies
	func bodies_here(): return bodies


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
	var word := "Boss"
	for a in args:
		if a.begins_with("sets="):
			word = a.substr(5)
	var until := Time.get_ticks_msec() + 40000
	var found := []
	var sets := 0
	var in_sets := {}
	for e in s.toc_entries(24):
		if not String(e.name).contains(word):
			continue
		if Time.get_ticks_msec() > until:
			break
		sets += 1
		var out: Array = Devices.read(s, [{"layers": [{"marker_set": int(e.id)}]}]).barriers
		for w in out:
			in_sets[String(e.name)] = String(s.sno_info(int(w.actor)).get("name", ""))
		found.append_array(out)
	print("check: %d barriers of a group in %d marker sets: %s" % [found.size(), sets, in_sets])
	_say(not found.is_empty(), "the marker sets put barriers down")
	for w in found.slice(0, 1):
		_play(w)
	# the wall of fog in the crypts of 567862: a door by its record
	var fog: Array = Devices.read(s, [{"layers": [{"marker_set": 674294}]}]).barriers
	_say(fog.size() == 1 and int(fog[0].actor) == 1009019 and fog[0].door, "a door of a boss's fight is a barrier: %d" % fog.size())
	for w in fog:
		_door(w)
		_play(w)
	print("check: %s" % ("all passed" if _fails == 0 else "%d FAILED" % _fails))
	get_tree().quit(1 if _fails > 0 else 0)


# The door the scene put down there stops nobody.
func _door(w: Dictionary) -> void:
	var v := View.new()
	v.world = Node3D.new()
	add_child(v.world)
	v.ambient = Stage.new()
	v.world.add_child(v.ambient)
	var d := {"actor": int(w.actor), "door": true, "opened": false, "radius": 3.0, "node": Node3D.new()}
	var other := {"actor": int(w.actor), "door": true, "opened": false, "radius": 3.0, "node": Node3D.new()}
	for a in [d, other]:
		v.world.add_child(a.node)
	d.node.position = w.position
	other.node.position = w.position + Vector3(9, 0, 0)
	v.ambient.actors = [d, other]
	var b := Barriers.new()
	b.add([w])
	b.tick(v, 1.0, func(_c): return true)
	_say(d.opened and d.radius == 0.0 and not d.node.visible, "the door put down for it is put away")
	_say(not other.opened and other.node.visible, "another door is let be")


func _play(w: Dictionary) -> void:
	print("check: %s" % w)
	var v := View.new()
	v.world = Node3D.new()
	add_child(v.world)
	v.ambient = Stage.new()
	v.bodies = Bodies.new()
	v.hero = Hero.new()
	for n in [v.ambient, v.bodies, v.hero]:
		v.world.add_child(n)
	var b := Barriers.new()
	b.add([w])
	b.add([w])
	_say(b.walls.size() == 1, "a layer read twice puts it down once")
	var box: Dictionary = Barriers.box_of(w)
	var across: Vector2 = box.x if box.half.x <= box.half.y else box.y
	var z: float = w.position.z
	var at := func(far: float) -> Vector3: return Vector3(box.at.x + across.x * far, box.at.y + across.y * far, z)
	var boss := {"actor": 1, "node": Node3D.new(), "fight": {"state": "idle"}}
	v.world.add_child(boss.node)
	boss.node.position = at.call(15.0)
	v.ambient.actors = [boss]
	var held := [true]
	var stands := func() -> bool:
		b.tick(v, 1.0, func(_c): return held[0])
		return b.bodies().size() == 1
	v.hero.position = at.call(8.0)
	_say(not stands.call(), "it is down while the boss sleeps")
	boss.fight.state = "chase"
	v.hero.position = at.call(-8.0)
	_say(not stands.call(), "and while the hero is still outside")
	v.hero.position = at.call(0.5)
	_say(not stands.call(), "and in the doorway")
	v.hero.position = at.call(8.0)
	boss.actor = 2
	_say(not stands.call(), "and for one who is no boss")
	boss.actor = 1
	_say(stands.call(), "it stands once he is inside and the boss fights")
	var here: Array = v.bodies.near(Vector3(box.at.x, box.at.y, z))
	_say(here.size() == 1 and here[0].get("barrier", false), "and is a body in the hero's way")
	boss.fight.state = "swing"
	v.hero.position = at.call(-3.0)
	_say(stands.call(), "it goes on standing while he fights")
	boss["dead"] = true
	_say(not stands.call() and v.bodies.near(Vector3(box.at.x, box.at.y, z)).is_empty(), "it is let down when the boss has fallen")
	boss.dead = false
	v.hero.position = at.call(8.0)
	_say(stands.call(), "it stands in the next fight")
	boss.fight.state = "home"
	_say(not stands.call(), "and is let down when he goes home, as when the hero has fallen")
	boss.fight.state = "chase"
	held[0] = false
	_say(not stands.call() or (w.shown_if as Array).is_empty(), "a condition that does not hold keeps it down")
