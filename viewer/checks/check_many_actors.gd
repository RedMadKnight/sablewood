# A part of the world with thousands of things comes beside thousands that stand (ambient.gd add): he who went elsewhere and
# outlived his part is not put down a second time, and nobody else is looked through for it. No game files, no window.
#   Godot --headless --path <repo> res://viewer/checks/check_many_actors.tscn
extends Node3D

const Ambient = preload("res://viewer/ambient.gd")
const STAND := 3000
const COME := 2400
var bad := 0


class Store:
	func record_json(_id: int) -> String:
		return "null"
	func info() -> Dictionary:
		return {}
	func sno_info(_id: int) -> Dictionary:
		return {}
	func sno_name(id: int) -> String:
		return "thing%d" % (id % 7)
	func toc_entries(_group: int) -> Array:
		return []


class Hero extends Node3D:
	var talk_spots := []


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


func _items(holder: Node3D, n: int, x0: float) -> Array:
	var out := []
	for i in n:
		var node := Node3D.new()
		holder.add_child(node)
		node.position = Vector3(x0 + i % 60, i / 60, 0)
		out.append({"node": node, "holder": holder, "clips": {}, "actor": 500 + i})
	return out


func _holder() -> Node3D:
	var h := Node3D.new()
	add_child(h)
	return h


func _ready() -> void:
	preload("res://viewer/stats.gd")._attributes = {"": {}}      # (no table is looked for)
	var hero := Hero.new()
	add_child(hero)
	var amb = Ambient.new()
	add_child(amb)
	var one := _holder()
	amb.setup(Store.new(), _items(one, STAND, 0.0), null)
	amb.hero = hero
	var gone: Dictionary = amb.actors[7]       # led 30 m away, near the hero: he stays when his part goes
	gone["led_once"] = true
	gone.node.position += Vector3(0, 30, 0)
	var dead: Dictionary = amb.actors[8]       # the same, and dies later
	dead["led_once"] = true
	dead.node.position += Vector3(0, 30, 0)
	amb.actors[9]["led_once"] = true           # led, but he is back where he came
	amb.drop_holder(one)
	_say(amb.actors.size() == 2 and is_same(amb.actors[0], gone), "two of %d who went elsewhere outlive their part" % STAND)
	# the rest have no node in their entries at once, and their nodes go over the frames
	var waiting: int = amb._going.size()
	var frames := 0
	var hidden: bool = amb._going.all(func(n): return not n.visible)
	while not amb._going.is_empty() and frames < 100000:
		amb._free_going(0.001)
		frames += 1
	_say(waiting == STAND - 2 and hidden and frames > 100 and is_instance_valid(gone.node) and is_instance_valid(dead.node) and is_instance_valid(amb.actors[1].node),
		"the nodes of the other %d go a few at a time, hidden meanwhile, in %d turns" % [waiting, frames])
	dead["dead"] = true
	amb.add(_items(_holder(), STAND, 1000.0))
	var t := Time.get_ticks_usec()
	amb.add(_items(_holder(), COME, 0.0))
	print("check: %d come beside %d in %.0f ms" % [COME, STAND, (Time.get_ticks_usec() - t) / 1000.0])
	_say(amb.actors.size() == 2 + STAND + COME - 1, "his part comes again: all but him, the dead one's place is filled (%d)" % amb.actors.size())
	_say(amb.actors.filter(func(a): return a.actor == 507 and a.came_at == gone.came_at).size() == 1, "he stands there once")
	print("check: all well" if bad == 0 else "check: %d failed" % bad)
	get_tree().quit(0 if bad == 0 else 1)
