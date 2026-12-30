# The way round a heap of bodies (hero.gd _walk_round_heap) over the game's own ground: the library's search (SwStorage.nav_round)
# finds one where the script's does, as long, and takes a small share of its time. No window.
#   Godot --headless --path <repo> res://viewer/checks/check_round_native.tscn -- <game dir> <definitions.json> [world=69068] [at=<x>,<y>] [radius=80]
extends Node

const Ambient = preload("res://viewer/ambient.gd")
const Bodies = preload("res://viewer/bodies.gd")


# The storage without nav_round: the hero searches by script.
class Slow:
	var s
	func nav_floor(p: Vector3, reach := 0):
		return s.nav_floor(p, reach)
	func nav_straight(a: Vector3, b: Vector3) -> PackedVector3Array:
		return s.nav_straight(a, b)
	func nav_search(a: Vector3, b: Vector3, near := 0.0, over := false, most := 0) -> Dictionary:
		return s.nav_search(a, b, near, over, most)


func _length(p: PackedVector3Array) -> float:
	var l := 0.0
	for i in range(1, p.size()):
		l += Vector2(p[i].x - p[i - 1].x, p[i].y - p[i - 1].y).length()
	return l


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check: FAIL <game dir> <definitions.json>")
		get_tree().quit(1)
		return
	var world := 69068
	var at := Vector2.INF
	var radius := 80.0
	for a in args:
		if a.begins_with("world="):
			world = int(a.substr(6))
		elif a.begins_with("at="):
			at = Vector2(float(a.substr(3).get_slice(",", 0)), float(a.substr(3).get_slice(",", 1)))
		elif a.begins_with("radius="):
			radius = float(a.substr(7))
	var all: Array = s.world_layout(world).chunks
	if at == Vector2.INF:
		var c: Vector3 = all[all.size() / 2].position
		at = Vector2(c.x + 48.0, c.y + 48.0)
	var chunks := all.filter(func(c): return Vector2(c.position.x + 48.0, c.position.y + 48.0).distance_to(at) < radius)
	print("check: %d chunks round %s, %d columns" % [chunks.size(), at, s.nav_build(chunks)])
	var ambient = Ambient.new()
	add_child(ambient)
	var holder := Node3D.new()
	add_child(holder)
	var slow := Slow.new()
	slow.s = s
	var h = load("res://viewer/hero.gd").new()
	h.set_process(false)
	add_child(h)
	h.ambient = ambient
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var tried := 0
	var other := 0
	var both := 0
	var worse := 0.0
	var us := [0, 0]
	var most := [0, 0]
	var steep := 0
	for i in 4000:
		if tried >= 60:
			break
		var spot := Vector3(at.x + rng.randf_range(-48, 48), at.y + rng.randf_range(-48, 48), 0)
		var from = null
		for z in range(-20, 160, 4):      # (which height the ground has there is not known)
			from = s.nav_stand(Vector3(spot.x, spot.y, z), 1)
			if from != null:
				break
		if from == null:
			continue
		var to = s.nav_stand(from + Vector3(6.5, 0, 0).rotated(Vector3(0, 0, 1), rng.randf() * TAU), 2)
		if to == null:
			continue
		var way: PackedVector3Array = s.nav_search(from, to, 0.0, false, 4000).path
		if way.size() < 10 or _length(way) > 9.0:
			continue
		var bodies = Bodies.new()
		bodies.ambient = ambient
		var nodes := []
		var mid := way[way.size() / 2]
		var wide := 1.0 if tried % 3 > 0 else 3.5      # (every third shuts the way or nearly)
		for k in 30:
			var node := Node3D.new()
			holder.add_child(node)
			nodes.append(node)
			var off := Vector2.RIGHT.rotated(k * 2.39996) * wide * sqrt((k + 0.5) / 30.0)
			node.position = mid + Vector3(off.x, off.y, 0)
			var b := {"node": node, "player": null, "at": node.position, "radius": 0.38, "actor": 0, "holder": holder.get_instance_id(), "destroyable": false, "tall": 1.5}
			if k % 2 == 0:
				var x := Vector2.RIGHT.rotated(k)
				b["box"] = {"at": Vector2(node.position.x, node.position.y), "x": x, "y": x.orthogonal(), "half": Vector2(0.34, 0.12)}
			bodies.put(b)
		h.bodies = bodies
		var got := []
		for k in 2:
			h.storage = slow if k == 0 else s
			h.position = from
			h.path = way
			h.path_i = 0
			h._rounds = 0
			var t := Time.get_ticks_usec()
			var ok: bool = h._walk_round_heap()
			t = Time.get_ticks_usec() - t
			us[k] += t
			most[k] = maxi(most[k], t)
			got.append(_length(h.path) if ok else -1.0)
		tried += 1
		steep += int(absf(to.z - from.z) >= 1.0)
		if (got[0] < 0.0) != (got[1] < 0.0):
			other += 1
			print("check: at %s: by script %.1f m, by the library %.1f m" % [from, got[0], got[1]])
		elif got[0] >= 0.0:
			both += 1
			worse = maxf(worse, absf(got[1] - got[0]))
		for n in nodes:
			n.free()
		bodies.free()
	print("check: %d heaps (%d on slopes), %d walked round by both, %d by one only; lengths differ by %.2f m at most" % [tried, steep, both, other, worse])
	print("check: by script %.1f ms each, %.1f at most; by the library %.2f ms each, %.2f at most" % [us[0] / 1000.0 / maxi(tried, 1), most[0] / 1000.0, us[1] / 1000.0 / maxi(tried, 1), most[1] / 1000.0])
	var well: bool = tried >= 30 and both > 0 and both < tried and other == 0 and worse < 0.5 and us[1] * 5 < us[0]
	print("check: %s" % ("all passed" if well else "FAILED"))
	h.free()
	get_tree().quit(0 if well else 1)
