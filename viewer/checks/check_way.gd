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


# Level ground on which he is shut in within 0.3 m of the origin, and nothing leads onto what lies beyond x = 10. A search
# takes TOOK ms, and one that finds nothing goes over WIDE places at 0.01 ms each, as the library's does till `most`.
class Shut:
	const TOOK := 2
	const WIDE := 20000
	var on_main := 0        # searches on the main thread
	var all := 0

	func nav_floor(p: Vector3, _reach := 0):
		return Vector3(p.x, p.y, 0.0)

	func nav_straight(a: Vector3, b: Vector3) -> PackedVector3Array:
		return PackedVector3Array([a, b]) if not _in(a) and b.x < 10.0 else PackedVector3Array([a])

	func _in(p: Vector3) -> bool:
		return Vector2(p.x, p.y).length() < 0.6 and p.y > -0.3

	func nav_search(a: Vector3, b: Vector3, near := 0.0, _over := false, most := 0) -> Dictionary:
		all += 1
		if OS.get_thread_caller_id() == OS.get_main_thread_id():
			on_main += 1
		OS.delay_msec(TOOK)
		if Vector2(a.x - b.x, a.y - b.y).length() < 0.3:
			return {"path": PackedVector3Array([b]), "expanded": 0, "reached": true, "cut": false, "error": ""}
		if _in(a):
			return {"path": PackedVector3Array(), "expanded": 3, "reached": false, "cut": false, "error": "shut in"}
		if b.x < 10.0:
			return {"path": PackedVector3Array([a, b]), "expanded": 30, "reached": true, "cut": false, "error": ""}
		var went := mini(WIDE, most) if most > 0 else WIDE
		OS.delay_usec(went * 10)
		var cut := went < WIDE
		return {"path": PackedVector3Array([a, Vector3(10, b.y, 0)]) if near > 0.0 and not cut else PackedVector3Array(), "expanded": went, "reached": false, "cut": cut, "error": ""}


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

	await _held()
	print("check: %s" % ("all well" if _fails == 0 else "%d FAILED" % _fails))
	quit(1 if _fails else 0)


# Near targets: what is looked for at once is held to a budget, and what comes of it is what an unheld search gives.
func _held() -> void:
	var W = load("res://viewer/hero_way.gd")
	for c in [["shut in", Vector3.ZERO, Vector3(5, 0, 0)], ["a target nothing leads to", Vector3(3, 0, 0), Vector3(12, 0, 0)]]:
		var g := Shut.new()
		var h = _hero(g)
		h.position = c[1]
		var whole: Dictionary = W.find(g, {"from": c[1], "targets": [c[2]], "near_by": h._as_near(c[2])})
		var searches := g.all
		g.on_main = 0
		var t := Time.get_ticks_usec()
		h.go_to(c[2])
		var took := (Time.get_ticks_usec() - t) / 1000.0
		_say(took < 30.0 and h._way_waits, "%s: go_to took %.1f ms, %d of %d searches at once, the rest beside the play" % [c[0], took, g.on_main, searches])
		_say(h.position == c[1], "%s: he has not been moved by it" % c[0])
		# the way is taken as found while he stands
		h.path = PackedVector3Array()
		for i in 400:
			h._way_tick()
			if not h._way_waits:
				break
			await create_timer(0.005).timeout
		_say(not h._way_waits and h.path == whole.path and h.path.size() >= 2, "%s: the way is the same as one looked for without an end" % c[0])
		h.free()
	var g2 := Shut.new()
	var h2 = _hero(g2)
	h2.position = Vector3(5, 5, 0)
	h2.go_to(Vector3(5.1, 5, 0))
	_say(g2.all == 1 and not h2._way_waits and h2.path.size() == 2 and h2.path[1] == Vector3(5.1, 5, 0), "sent to the place he stands on: one search (%d)" % g2.all)
	for i in 5:
		h2._process(0.1)
		await process_frame
	_say(_arrived == 1, "and he is there, once (%d)" % _arrived)
	h2.free()
