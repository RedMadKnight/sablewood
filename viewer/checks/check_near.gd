extends SceneTree
## Check of the neighbours by cells (near.gd, ambient.gd _pushed and _separate): the same crowd is kept apart
## the old way, every actor looking at every other, and the new one; every place must come out the same to the
## last bit, frame after frame.
##   godot --headless --path . --script res://viewer/checks/check_near.gd
## against_all() asks the same of the actors of a world in play.
var _fails := 0


class Ground:
	func nav_floor(p: Vector3, _reach: int):
		return Vector3(p.x, p.y, 0.0) if absf(p.x) > 3.0 or absf(p.y) > 3.0 else null   # a hole in the middle


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _initialize() -> void:
	_run.call_deferred()


# The old way: the push of all the others on the actor `n`.
static func push_of_all(amb, n: int) -> Vector3:
	var a: Dictionary = amb.actors[n]
	var at: Vector3 = (a.node as Node3D).position
	var push := Vector3.ZERO
	for i in amb.actors.size():
		var b: Dictionary = amb.actors[i]
		if i != n and b.radius > 0.0 and is_instance_valid(b.node) and (b.node as Node3D).visible:      # (one with no body keeps nobody off)
			push += amb._push(at, (b.node as Node3D).position, a.radius + b.radius)
	return push


# The old _separate, word for word but for the look at all.
static func separate_old(amb, dt: float) -> void:
	var k := minf(1.0, dt * 8.0)
	for n in amb.actors.size():
		var a: Dictionary = amb.actors[n]
		if not a.walk or a.held or not (a.node as Node3D).visible:
			continue
		var node: Node3D = a.node
		var push := push_of_all(amb, n)
		if amb.hero != null and not a.get("leading", false):
			push += amb._push(node.position, amb.hero.position, a.radius + amb.HERO_RADIUS)
		if push.length() < 1e-3:
			continue
		var aim := node.position + push * k
		var f = amb.storage.nav_floor(aim + Vector3(0, 0, 0.25), 0)
		if f != null and absf((f as Vector3).z - node.position.z) <= amb.CLIMB:
			node.position = Vector3(aim.x, aim.y, (f as Vector3).z)


## {asked, pushed, other}: of all the actors, those pushed at all and those whom the two ways push otherwise.
static func against_all(amb) -> Dictionary:
	var out := {"asked": 0, "pushed": 0, "other": 0}
	amb._look_where()
	for n in amb.actors.size():
		if not is_instance_valid(amb.actors[n].node):
			continue
		var was := push_of_all(amb, n)
		out.asked += 1
		out.pushed += 1 if was != Vector3.ZERO else 0
		out.other += 1 if was != amb._pushed(n) else 0
	return out


func _crowd(Ambient, seed_: int, count: int, wide: float) -> Node:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var amb = Ambient.new()
	amb.storage = Ground.new()
	amb.hero = Node3D.new()
	amb.hero.position = Vector3(5, 5, 0)
	for i in count:
		var node := Node3D.new()
		node.position = Vector3(rng.randf_range(-wide, wide), rng.randf_range(-wide, wide), 0.0 if rng.randf() < 0.9 else 5.0)
		node.visible = rng.randf() < 0.9
		amb.actors.append({"node": node, "walk": rng.randf() < 0.3, "held": rng.randf() < 0.05, "actor": -1, "leading": rng.randf() < 0.02,
			"radius": 0.0 if rng.randf() < 0.1 else (rng.randf_range(2.5, 9.0) if rng.randf() < 0.01 else rng.randf_range(0.2, 1.9))})
	return amb


func _let_go(amb) -> void:
	for a in amb.actors:
		a.node.free()
	amb.hero.free()
	amb.free()


func _run() -> void:
	var Ambient = load("res://viewer/ambient.gd")
	# one who leads goes on among things, and still round people; one who does not lead is pushed by both
	var few = Ambient.new()
	few._things = {1: false, 2: true, 3: false}      # 1, 3 people; 2 a thing
	for e in [[0.0, 1, true], [0.4, 2, false]]:
		var node := Node3D.new()
		node.position = Vector3(5 + e[0], 0, 0)
		few.actors.append({"node": node, "walk": e[2], "held": false, "actor": e[1], "leading": e[2], "radius": 0.38})
	few._look_where()
	_say(few._pushed(0) == Vector3.ZERO, "a thing does not push one who leads")
	few.actors[1].actor = 3
	_say(few._pushed(0).length() > 0.1, "a person does")
	few.actors[1].actor = 2
	few.actors[0].leading = false
	_say(few._pushed(0).length() > 0.1, "a thing pushes one who does not lead")
	for a in few.actors:
		a.node.free()
	few.free()
	for c in [[1, 40, 6.0], [2, 300, 25.0], [3, 1200, 90.0], [4, 1200, 20.0]]:
		var old = _crowd(Ambient, c[0], c[1], c[2])
		var new = _crowd(Ambient, c[0], c[1], c[2])
		var rng := RandomNumberGenerator.new()
		rng.seed = 100 + c[0]
		var frames := 30
		var bad := 0
		var went := 0
		var us := [0, 0]
		var starts: Array = old.actors.map(func(a): return a.node.position)
		for f in frames:
			# between the frames some walk on, go out of sight, break (no body left) or come
			for i in 20:
				var n := rng.randi() % int(old.actors.size())
				var by := Vector3(rng.randf_range(-6, 6), rng.randf_range(-6, 6), 0)
				var seen := rng.randf() < 0.9
				var broke := rng.randf() < 0.1
				for amb in [old, new]:
					amb.actors[n].node.position += by
					amb.actors[n].node.visible = seen
					if broke:
						amb.actors[n].radius = 0.0
			if f % 10 == 5:
				var at := Vector3(rng.randf_range(-5, 5), 4, 0)
				for amb in [old, new]:
					var node := Node3D.new()
					node.position = at
					amb.actors.append({"node": node, "walk": true, "held": false, "actor": -1, "radius": 0.7})
			if f % 10 == 8:   # a chunk left behind: another list, shorter
				for amb in [old, new]:
					amb.actors[3].node.free()
					amb.actors = amb.actors.filter(func(a): return is_instance_valid(a.node))
			var t := Time.get_ticks_usec()
			separate_old(old, 0.05)
			us[0] += Time.get_ticks_usec() - t
			t = Time.get_ticks_usec()
			new._look_where()
			new._separate(0.05)
			us[1] += Time.get_ticks_usec() - t
			for n in old.actors.size():
				bad += 1 if old.actors[n].node.position != new.actors[n].node.position else 0
		for n in mini(starts.size(), old.actors.size()):
			went += 1 if old.actors[n].node.position != starts[n] else 0
		_say(bad == 0 and went > 0, "%d actors within %.0f m, %d frames: %d places otherwise, %d went on; %.2f ms a frame the old way, %.2f the new" % [c[1], c[2], frames, bad, went, us[0] / 1000.0 / frames, us[1] / 1000.0 / frames])
		var r := against_all(new)
		_say(r.other == 0 and r.pushed > 0, "the pushes on each: %s" % str(r))
		_let_go(old)
		_let_go(new)
	print("check: %s" % ("all as it was" if _fails == 0 else "%d FAILED" % _fails))
	quit(1 if _fails > 0 else 0)
