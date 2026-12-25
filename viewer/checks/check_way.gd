extends SceneTree
## Check of the hero's way found beside the play (hero.gd _ask_way, hero_way.gd): he sets out at once, takes the
## way up when it is found, a later click makes the earlier one void, and he arrives once.
##   godot --headless --path . --script res://viewer/checks/check_way.gd
const SEARCH_MS := 150
var _fails := 0
var _arrived := 0


# Level ground with a wall at x = 4, from y = -10 to 10; a search takes SEARCH_MS.
class Ground:
	var threads := {}     # the threads that searched
	var _lock := Mutex.new()

	func _shut(p: Vector3) -> bool:
		return absf(p.x - 4.0) < 0.5 and absf(p.y) < 10.0

	func nav_floor(p: Vector3, _reach := 0):
		return null if _shut(p) else Vector3(p.x, p.y, 0.0)

	func nav_straight(a: Vector3, b: Vector3) -> PackedVector3Array:
		var out := PackedVector3Array([a])
		var n := maxi(1, ceili(a.distance_to(b) / 0.25))
		for i in range(1, n + 1):
			var p := a.lerp(b, float(i) / n)
			if _shut(p):
				break
			out.append(p)
		return out

	func _way(a: Vector3, b: Vector3) -> PackedVector3Array:
		if nav_straight(a, b)[-1].distance_to(b) < 0.01:
			return nav_straight(a, b)
		var out := PackedVector3Array()
		var at := a
		for c: Vector3 in [Vector3(3, 11, 0), Vector3(5, 11, 0), b]:
			out.append_array(nav_straight(at, c))
			at = c
		return out

	func nav_search(a: Vector3, b: Vector3, _near := 0.0) -> Dictionary:
		_lock.lock()
		threads[OS.get_thread_caller_id()] = true
		_lock.unlock()
		OS.delay_msec(SEARCH_MS)
		return {"path": _way(a, b), "expanded": 1000, "reached": true, "error": ""}


# A library from before nav_search.
class OldGround:
	var _g := Ground.new()

	func nav_floor(p: Vector3, reach := 0):
		return _g.nav_floor(p, reach)

	func nav_path(a: Vector3, b: Vector3, _near := 0.0) -> PackedVector3Array:
		return _g._way(a, b)

	func nav_last() -> Array:
		return [1000, true]

	func get_error() -> String:
		return ""


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _initialize() -> void:
	_run.call_deferred()


func _hero(ground) -> Node3D:
	var h = load("res://viewer/hero.gd").new()   # not preloaded: hero.gd names the autoload Game, there only later
	h.storage = ground
	h.set_process(false)      # driven from here
	root.add_child(h)
	h.arrived.connect(func(): _arrived += 1)
	_arrived = 0
	return h


# Frames of 1/60 s until he has arrived or `most` of them went by; whether he ever stood in the wall.
func _walk(h, most: int) -> bool:
	var clear := true
	for i in most:
		h._process(1.0 / 60.0)
		clear = clear and not (h.storage as Object).call("nav_floor", h.position) == null
		if _arrived > 0:
			break
		await create_timer(0.005).timeout
	return clear


func _run() -> void:
	var ground := Ground.new()
	var h = _hero(ground)
	var far := Vector3(30, 0, 0)
	var t := Time.get_ticks_msec()
	h.go_to(far)
	_say(Time.get_ticks_msec() - t < SEARCH_MS / 2, "a far way does not hold the frame up")
	h._process(1.0 / 60.0)
	_say(h.position.x > 0.0, "he sets out at once")
	var clear: bool = await _walk(h, 6000)
	_say(clear, "he never stands in the wall")
	_say(_arrived == 1 and h.position.distance_to(far) < 0.05, "he arrives at the target, once (%d, %s)" % [_arrived, h.position])
	_say(not ground.threads.has(OS.get_main_thread_id()), "nothing was searched for on the main thread")
	h.free()

	# up to the wall and no further while nothing is found; no arrival there
	h = _hero(ground)
	h.position = Vector3(3, 0, 0)
	h.go_to(far)
	for i in 5:
		h._process(0.1)
	_say(h.position.x < 3.51 and _arrived == 0, "he waits at the wall without arriving (%s)" % h.position)

	# a later click makes the earlier void, also with more asked for than are searched for together
	var last := Vector3(0, -30, 0)
	for to: Vector3 in [Vector3(-30, 0, 0), Vector3(-30, 30, 0), Vector3(-30, -30, 0), last]:
		h.go_to(to)
	await _walk(h, 6000)
	_say(_arrived == 1 and h.position.distance_to(last) < 0.05, "only the last click counts (%d, %s)" % [_arrived, h.position])
	h.free()

	# what ends the walk ends the wait too
	h = _hero(ground)
	h.go_to(far)
	h._drop_way()
	await create_timer(SEARCH_MS * 0.002).timeout
	await _walk(h, 20)
	_say(h.position == Vector3.ZERO and _arrived == 0, "a way dropped is not taken up when found")

	# out of the tree in the middle of a search and back
	h.go_to(far)
	root.remove_child(h)
	root.add_child(h)
	await _walk(h, 6000)
	_say(_arrived == 1 and h.position.distance_to(far) < 0.05, "taken out of the tree and put back, he still arrives")
	h.free()

	# near, and with a library that has no nav_search: at once
	h = _hero(ground)
	h.go_to(Vector3(-5, 0, 0))
	_say(not h._way_waits and h.path.size() > 5, "a near way is found at once")
	h.free()
	h = _hero(OldGround.new())
	h.go_to(far)
	_say(not h._way_waits and h.path[-1].distance_to(far) < 0.01, "an older library: found at once")
	h.free()
	print("check: %s" % ("all well" if _fails == 0 else "%d FAILED" % _fails))
	quit(1 if _fails else 0)
