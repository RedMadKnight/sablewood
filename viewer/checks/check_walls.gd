# A wall between two of a fight (combat.gd _walled): no blow goes through it, and none is seen where one can walk straight on.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_walls.gd -- <game dir> <definitions.json>
extends SceneTree

const WORLD := 69068
const AT := Vector2(-420, -67)      # the penitents' camp in Kehjistan

var _bad := 0


# A wall 1 m thick at x = 5, `high` voxels of 0.5 m from the ground up.
class Made extends RefCounted:
	var high := 10
	func nav_column(p: Vector3, _below: int, above: int) -> String:
		var out := ""
		for z in range(int(floor(p.z / 0.5)), int(floor(p.z / 0.5)) + above + 1):
			out += "#" if p.x >= 5.0 and p.x < 6.0 and z < high else "."
		return out


class Around extends RefCounted:
	var storage
	var actors := []


func ok(cond: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	_bad += 0 if cond else 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("usage: -- <game dir> <definitions.json>")
		quit(2)
		return
	var c = load(OS.get_environment("SW_COMBAT") if OS.has_environment("SW_COMBAT") else "res://viewer/combat.gd").new(s)
	var made := Made.new()
	c.ambient = Around.new()
	c.ambient.storage = made
	var one := func(p: Vector3, more := {}) -> Dictionary:
		var n := Node3D.new()
		n.position = p
		root.add_child(n)
		return {"node": n}.merged(more)
	ok(c.barred(one.call(Vector3(2, 0, 0)), Vector3(9, 0, 0)), "a wall between them")
	ok(not c.barred(one.call(Vector3(2, 0, 0)), Vector3(4, 0, 0)), "both on one side of it")
	ok(not c.barred(one.call(Vector3(2, 0, 0), {"box": true}), Vector3(9, 0, 0)), "a barricade is a wall itself: it is struck")
	ok(not c.barred(one.call(Vector3(4, 0, 0), {"radius": 3.0}), Vector3(9, 0, 0)), "a big one leaning into it is struck")
	made.high = 3
	ok(not c.barred(one.call(Vector3(2, 0, 0)), Vector3(9, 0, 0)), "a wall of 1.5 m is struck over")

	# a closed door is as thick as its plate, not as the circle that holds its width
	made.high = 0
	var gate: Dictionary = one.call(Vector3(20, 0, 0), {"door": true, "radius": 4.03, "box": {"at": Vector2(20, 0), "x": Vector2(1, 0), "y": Vector2(0, 1), "half": Vector2(0.5, 4.0)}})
	c.ambient.actors = [gate]
	c._doors_at = -1000.0
	ok(c.barred(one.call(Vector3(18, 0, 0)), Vector3(22, 1, 0)), "a closed gate between them")
	ok(not c.barred(one.call(Vector3(18, 2, 0)), Vector3(18, -2, 0)), "both before it, 2 m from its middle")
	ok(not c.barred(one.call(Vector3(18, 5, 0)), Vector3(22, 5, 0)), "beside it")
	gate.box = {"at": Vector2(20, 0), "x": Vector2(0, 1), "y": Vector2(-1, 0), "half": Vector2(0.5, 4.0)}
	ok(not c.barred(one.call(Vector3(18, 1, 0)), Vector3(22, 1, 0)) and c.barred(one.call(Vector3(18, 1, 0)), Vector3(18, -1, 0)), "a gate turned by a quarter")
	c.ambient.actors = []
	c._doors_at = -1000.0

	c.ambient.storage = s
	var near: Array = s.world_layout(WORLD).get("chunks", []).filter(func(k): return Rect2(k.position.x, k.position.y, 96, 96).grow(4).has_point(AT))
	var t0 := Time.get_ticks_msec()
	s.nav_build(near)
	print("  %d chunks built in %d ms" % [near.size(), Time.get_ticks_msec() - t0])
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var straight := [0, 0]
	var other := [0, 0]
	var asked := 0
	for i in 1500:
		var p = s.nav_floor(Vector3(AT.x + rng.randf_range(-30, 30), AT.y + rng.randf_range(-30, 30), 21), 30)
		if p == null:
			continue
		var q = s.nav_floor(p + Vector3(rng.randf_range(-10, 10), rng.randf_range(-10, 10), 0), 4)
		if q == null or (p as Vector3).distance_to(q) < 2.0:
			continue
		var a: Dictionary = {"node": Node3D.new()}
		a.node.position = p
		var t := Time.get_ticks_usec()
		var w: bool = c._walled(a, q)
		asked += Time.get_ticks_usec() - t
		var on: PackedVector3Array = s.nav_straight(p, q)
		var of: Array = straight if not on.is_empty() and on[-1].distance_to(q) < 1.0 else other
		of[0] += 1
		of[1] += 1 if w else 0
		a.node.free()
	print("  %d pairs with a straight way, a wall seen in %d; %d without, in %d; %.0f us each" % [straight[0], straight[1], other[0], other[1], float(asked) / maxi(1, straight[0] + other[0])])
	ok(straight[0] > 100 and straight[1] <= straight[0] / 100, "no wall where one walks straight on")
	ok(other[1] > 20, "walls of the real ground are seen")
	print("check_walls: %d failed" % _bad)
	quit(1 if _bad > 0 else 0)
