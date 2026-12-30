# The hero and a heap of things that break, each a body of its own and none with room round it (the barricades of a yard in
# world 69068, some thirty planks and ropes at one spot): on open ground he walks round the whole of it without a stop; where it
# shuts a passage he stops at it, as at one such thing. hero.gd and bodies.gd; the ground is a stand-in. No game files, no window.
#   Godot --headless --path <repo> res://viewer/checks/check_round_heap.tscn
extends Node

const Ambient = preload("res://viewer/ambient.gd")
const Bodies = preload("res://viewer/bodies.gd")
const GOAL := Vector3(20, 0, 0)
const AT := Vector3(8, 0, 0)
var _fails := 0
var _said := 0


class Ground:
	var half := 1.0      # m, half the passage's width
	func nav_floor(p: Vector3, _reach := 0):
		return Vector3(p.x, p.y, 0) if absf(p.y) <= half else null
	func nav_straight(a: Vector3, b: Vector3) -> PackedVector3Array:
		var out := PackedVector3Array([a])
		for i in range(1, 81):
			out.append(a.lerp(b, i / 80.0))
		return out
	func nav_search(a: Vector3, b: Vector3, _near := 0.0) -> Dictionary:
		return {"path": nav_straight(a, b), "expanded": 1, "reached": true, "error": ""}
	func nav_version() -> int:
		return 1
	func sno_info(_id: int) -> Dictionary:
		return {}


func _say(ok: bool, what: String) -> void:
	_said += 1
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	await _one("on open ground", 30.0, true)
	await _one("across a passage", 1.2, false)
	_say(_said == 3, "all of it was looked at")
	print("check: %s" % ("all passed" if _fails == 0 else "%d FAILED" % _fails))
	get_tree().quit(1 if _fails > 0 else 0)


func _one(what: String, half: float, round_it: bool) -> void:
	var ambient = Ambient.new()
	add_child(ambient)
	var holder := Node3D.new()
	add_child(holder)
	var bodies = Bodies.new()
	bodies.ambient = ambient
	var things := []
	for i in 30:      # within 1.1 m of the middle, by the golden angle: as thick everywhere
		var node := Node3D.new()
		holder.add_child(node)
		var off := Vector2.RIGHT.rotated(i * 2.39996) * 1.1 * sqrt((i + 0.5) / 30.0)
		node.position = AT + Vector3(off.x, off.y, 0.03 * i)
		things.append(node.position)
		bodies.put({"node": node, "player": null, "at": node.position, "radius": 0.38, "actor": 0, "holder": holder.get_instance_id(), "destroyable": false, "tall": 1.5})
	var ground := Ground.new()
	ground.half = half
	var h = load("res://viewer/hero.gd").new()
	h.storage = ground
	h.set_process(false)
	add_child(h)
	h.ambient = ambient
	h.bodies = bodies
	h.controlled = true
	h.can_move = true
	h.go_to(GOAL)
	var ghost := false
	var inside := INF
	var t := 0.0
	while t < 12.0 and not ghost and h.position.distance_to(GOAL) > 1.0:
		h._process(0.02)
		ghost = ghost or h.ghost > 0.0
		if not ghost:
			for p in things:
				inside = minf(inside, Vector2(p.x - h.position.x, p.y - h.position.y).length() - 0.38 - h.radius)
		t += 0.02
		if int(t * 50) % 10 == 0:
			await get_tree().process_frame
	if round_it:
		_say(h.position.distance_to(GOAL) <= 1.0 and not ghost and t < 8.0, "%s: he comes to the goal, not let through the heap, after %.1f s of walking (20 m)" % [what, t])
		_say(inside > -0.05, "%s: he keeps out of the things, by %.2f m at the least" % [what, inside])
	else:
		_say(h.position.x < AT.x, "%s: he is held at it (%s)" % [what, h.position.snapped(Vector3.ONE * 0.1)])
	h.free()
	bodies.free()
	ambient.free()
	holder.free()
