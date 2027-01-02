# The killed stay killed for their time (viewer/felled.gd, ambient.gd, population.gd): a part of the world left and read again, a
# save, a quest that asks for the death. No game files, no window.
#   Godot --headless --path <repo> res://viewer/checks/check_felled.tscn
extends Node

const Felled = preload("res://viewer/felled.gd")
const Rules = preload("res://viewer/rules.gd")
const Ambient = preload("res://viewer/ambient.gd")
const Population = preload("res://viewer/population.gd")
const SaveGame = preload("res://viewer/save_game.gd")
var _fails := 0


class Store:
	func nav_floor(p: Vector3, _r := 0): return p
	func info() -> Dictionary: return {"Version": "check_felled"}
	func attribute_strings(_program: String) -> PackedStringArray: return PackedStringArray()
	func sno_name(_id: int) -> String: return ""
	func record_json(_id: int) -> String: return "{}"
	func texts(_id: int) -> Dictionary: return {}


class View extends Node:
	var world: Node3D
	var ambient
	var bodies = null
	var hero


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_kept()
	_parts()
	_away()
	_groups()
	print("check: %s" % ("all passed" if _fails == 0 else "%d FAILED" % _fails))
	get_tree().quit(1 if _fails > 0 else 0)


func _kept() -> void:
	var f := Felled.new()
	var t := Felled.now()
	f.note(5, Vector3(1.02, 2, 0), "foe")
	f.note(6, Vector3(1, 2, 0), "foe", t - Rules.num("world.foes_back_after", 600.0) - 1.0)
	_say(f.lies(5, Vector3(0.98, 2, 0)) and not f.lies(5, Vector3(3, 2, 0)) and not f.lies(7, Vector3(1, 2, 0)), "one is known by its record and its place")
	_say(not f.lies(6, Vector3(1, 2, 0)), "one whose time is over is back")
	f.note(8, Vector3(9, 9, 0), "boss", t - 700.0)
	_say(f.lies(8, Vector3(9, 9, 0)), "a boss stays longer")
	var g := Felled.new()
	g.take(JSON.parse_string(JSON.stringify(f.list())))
	_say(g.lies(5, Vector3(1, 2, 0)) and g.lies(8, Vector3(9, 9, 0)) and g.list().size() == 2, "a save keeps them")
	g.take([[11, 4, 4, 0]])
	_say(g.lies(11, Vector3(4, 4, 0)), "one of an older save, without a time, counts from now")
	_say(not g.lies(5, Vector3(1, 2, 0), func(who, _when): return who == 5) and not g.lies(5, Vector3(1, 2, 0)), "one the quest wants alive is back")
	g.note(9, Vector3(7, 7, 0), "foe", t - Rules.num("world.foes_back_after", 600.0) - 1.0)
	g.note(9, Vector3(7, 7, 0), "foe", t)
	_say(g.lies(9, Vector3(7, 7, 0)), "one that had come back and fell again lies there anew")


# A part of the world as scenes.gd hands it over and takes it away.
func _part(amb, actors: Array, more := {}) -> Node3D:
	var holder := Node3D.new()
	add_child(holder)
	var items := []
	for i in actors.size():
		var n := Node3D.new()
		holder.add_child(n)
		n.position = Vector3(i * 5.0, 100.0, 0)
		items.append({"node": n, "holder": holder, "clips": {}, "actor": actors[i]}.merged(more))
	amb.add(items)
	return holder


func _parts() -> void:
	var amb = Ambient.new()
	add_child(amb)
	amb.set_process(false)
	amb.setup(Store.new(), [], null)
	var kill := func(i: int):
		var a: Dictionary = amb.actors[i]
		a["life_max"] = 10.0
		a["life"] = 10.0
		amb.hurt(a, 20.0)
	var part := _part(amb, [21, 22, 23])
	kill.call(1)
	amb.drop_holder(part)
	_say(amb.actors.is_empty(), "the part is left, its three with it")
	part = _part(amb, [21, 22, 23])
	_say(amb.actors.map(func(a): return a.get("dead", false)) == [false, true, false] and not amb.actors[1].node.visible and amb.actors[1].radius == 0.0, "read again: the killed one alone is not there")
	amb.save_world = 77
	var saved: Dictionary = JSON.parse_string(JSON.stringify(amb.to_save()))
	amb.drop_holder(part)
	_say(amb.to_save().worlds["77"].dead.size() == 1, "a save far from there still has it")
	var other = Ambient.new()
	add_child(other)
	other.set_process(false)
	other.setup(Store.new(), [], null)
	other.save_world = 77
	other.from_save(saved)
	_part(other, [21, 22, 23])
	_say(other.actors.map(func(a): return a.get("dead", false)) == [false, true, false], "the same after that save")
	amb.brings_back = func(who: int, _when: float): return who == 22
	part = _part(amb, [21, 22, 23])
	_say(not amb.actors[1].get("dead", false), "the quest asks for its death: it stands again")
	amb.brings_back = Callable()
	amb.drop_holder(part)
	part = _part(amb, [31], {"position": Vector3.ZERO})
	kill.call(0)
	amb.drop_holder(part)
	_part(amb, [31], {"position": Vector3.ZERO})
	_say(not amb.actors[0].get("dead", false), "one a spawner or a quest puts there is not held back")


# One led from his place stays when that place's part of the world is left, and is not put down a second time.
func _away() -> void:
	var amb = Ambient.new()
	add_child(amb)
	amb.set_process(false)
	var hero := Node3D.new()
	add_child(hero)
	hero.position = Vector3(80, 100, 0)
	amb.setup(Store.new(), [], hero)
	var part := _part(amb, [41, 42])
	amb.actors[0]["led_once"] = true
	amb.actors[0].node.position = Vector3(78, 100, 0)
	amb.drop_holder(part)
	_say(amb.actors.map(func(a): return a.actor) == [41], "who went with the hero stays, the other goes with the part")
	part = _part(amb, [41, 42])
	_say(amb.actors.map(func(a): return a.actor) == [41, 42] and amb.actors[0].node.position.x == 78.0, "the part comes again: no second one of him")
	hero.position = Vector3(300, 100, 0)
	amb.drop_holder(part)
	_say(amb.actors.is_empty(), "the hero is far: he goes too")
	_part(amb, [41, 42])
	_say(amb.actors.size() == 2 and is_equal_approx(amb.actors[0].node.position.x, 0.0), "and stands at his own place when the part is read again")


func _groups() -> void:
	var v := View.new()
	add_child(v)
	v.world = Node3D.new()
	v.add_child(v.world)
	v.ambient = Ambient.new()
	v.add_child(v.ambient)
	v.ambient.set_process(false)
	v.ambient.save_world = 5
	var of := func(): return {"kind": "pack", "number": 3, "zone": "Z", "at": Vector3(10, 10, 0), "holder": null, "entries": [], "until": 0.0, "tries": 0,
		"places": [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO], "turns": [0, 0, 0], "dead": [false, false, false]}
	var pop = Population.new()
	add_child(pop)
	pop.set_process(false)
	pop.view = v
	pop.world_id = v.world.get_instance_id()
	var p: Dictionary = of.call()
	p.holder = Node3D.new()
	v.world.add_child(p.holder)
	p.entries = [[0, {"dead": true}], [1, {"dead": false}], [2, {"dead": true}]]
	pop.packs = [p]
	pop._leave(Vector3(500, 0, 0))
	_say(p.dead == [true, false, true] and p.holder == null, "two of a group of three killed, and it is left")
	_say(pop._whole_again(p) and p.dead == [true, false, true], "it comes with the one that lives")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(pop.to_save()))
	var again: Dictionary = of.call()
	pop._recall(again)
	_say(again.dead == [true, false, true], "the world is another and this one again: the same two are missing")
	var pop2 = Population.new()
	add_child(pop2)
	pop2.set_process(false)
	pop2.view = v
	pop2.from_save(saved)
	again = of.call()
	pop2._recall(again)
	_say(again.dead == [true, false, true], "and after a save")
	v.ambient.save_world = 6
	again = of.call()
	pop2._recall(again)
	_say(again.dead == [false, false, false], "another world's group is whole")
	v.ambient.save_world = 5
	p.dead = [true, true, true]
	_say(not pop._whole_again(p), "a group killed off does not come")
	p.until = Felled.now() - 1.0
	_say(pop._whole_again(p) and p.dead == [false, false, false], "after its time it is whole again")
	again = of.call()
	pop._recall(again)
	_say(again.dead == [false, false, false], "and nothing of it is kept")
