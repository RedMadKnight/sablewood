# The way of one who goes with the hero, looked for beside the play (ambient.gd lead_soon): the same way lead() gives, no
# frame held up by it, what has no way is looked for once, and one who has come or strikes meanwhile is not sent off.
# The ground is a stand-in. No game files, no window.
#   Godot --headless --path <repo> res://viewer/checks/check_lead_soon.tscn
extends Node

const Ambient = preload("res://viewer/ambient.gd")
const TOOK := 120      # ms a search lasts
var _fails := 0
var _said := 0


# Level ground; nothing leads to what lies beyond x = 10.
class Ground:
	var searches := 0
	var on_main := 0
	var version := 1
	func nav_version() -> int:
		return version
	func nav_floor(p: Vector3, _reach := 0):
		return Vector3(p.x, p.y, 0)
	func nav_straight(a: Vector3, b: Vector3) -> PackedVector3Array:
		return PackedVector3Array([a, b])
	func nav_search(a: Vector3, b: Vector3, _near := 0.0, _over := false, _most := 0) -> Dictionary:
		searches += 1
		if OS.get_thread_caller_id() == OS.get_main_thread_id():
			on_main += 1
		OS.delay_msec(TOOK)
		if b.x > 10.0:
			return {"path": PackedVector3Array(), "expanded": 24700, "reached": false, "cut": false, "error": "no path"}
		return {"path": PackedVector3Array([a, a.lerp(b, 0.5), b]), "expanded": 30, "reached": true, "cut": false, "error": "", "crossings": []}


func _say(good: bool, what: String) -> void:
	_said += 1
	print("check: %s %s" % ["ok  " if good else "FAIL", what])
	if not good:
		_fails += 1


func _ready() -> void:
	_run.call_deferred()


func _one(amb, at: Vector3) -> Dictionary:
	var node := Node3D.new()
	add_child(node)
	node.position = at
	return {"node": node, "player": null, "actor": 1, "path": PackedVector3Array(), "path_i": 0, "leading": false, "speed": 1.0, "held": false}


# Frames till his answer is there, asked for anew in each as the companions do; the longest call in ms.
func _wait(amb, a: Dictionary, to: Vector3, ask := true) -> float:
	var worst := 0.0
	for i in 400:
		var t := Time.get_ticks_usec()
		if ask and not a.leading:
			amb.lead_soon(a, to)
		amb._lead_tick()
		worst = maxf(worst, (Time.get_ticks_usec() - t) / 1000.0)
		if not a.has("way_asked"):
			break
		await get_tree().create_timer(0.005).timeout
	return worst


func _run() -> void:
	var amb = Ambient.new()
	var g := Ground.new()
	amb.storage = g
	add_child(amb)
	amb.set_process(false)
	var to := Vector3(6, 2, 0)
	var a := _one(amb, Vector3.ZERO)
	var b := _one(amb, Vector3.ZERO)
	_say(amb.lead(a, to), "the way is there at once by lead()")
	g.on_main = 0
	var t := Time.get_ticks_usec()
	var said: bool = amb.lead_soon(b, to)
	var first := (Time.get_ticks_usec() - t) / 1000.0
	_say(said and not b.leading, "asked for beside the play he does not set out yet")
	var worst := maxf(first, await _wait(amb, b, to))
	_say(b.leading and b.path == a.path and b.path_i == a.path_i, "the way is the same")
	_say(worst < TOOK * 0.5 and g.on_main == 0, "no frame waited for it: %.1f ms at most, a search takes %d" % [worst, TOOK])

	# nothing leads there: looked for once, whoever asks; again on another grid
	var far := Vector3(12, 0, 0)
	var c := _one(amb, Vector3.ZERO)
	_say(amb.lead_soon(c, far), "what has no way: being looked for")
	await _wait(amb, c, far, false)
	var n: int = g.searches
	_say(not amb.lead_soon(c, far) and not amb.lead(c, far + Vector3(0.3, 0, 0)) and g.searches == n and not c.leading, "then told at once, by lead() too, with no new search")
	g.version = 2
	_say(amb.lead_soon(c, far), "on another grid it is looked for again")
	await _wait(amb, c, far)
	c.node.position = Vector3(3, 0, 0)
	n = g.searches
	amb.lead_soon(c, far)
	await _wait(amb, c, far)
	_say(g.searches > n, "and from another place")

	# one who went when he asked, and has come meanwhile
	amb.lead_soon(a, to)
	a.leading = false
	await _wait(amb, a, to, false)
	_say(not a.leading, "one who has come meanwhile is not sent off")
	# one who stood when he asked and does not ask any more (he strikes)
	var d := _one(amb, Vector3.ZERO)
	amb.lead_soon(d, to)
	var was := Time.get_ticks_msec()
	var frames := Engine.get_process_frames()
	await get_tree().create_timer(0.7).timeout
	amb._lead_tick()
	_say(not d.leading and not d.has("way_asked"), "nor one who asks no more (%s, %d ms, %d frames)" % [d.leading, Time.get_ticks_msec() - was, Engine.get_process_frames() - frames])
	# one who went on by his old way: it is taken up from where he is
	var e := _one(amb, Vector3.ZERO)
	amb.lead(e, Vector3(1, 0, 0))
	amb.lead_soon(e, to)
	e.node.position = Vector3(1, 0, 0)
	await _wait(amb, e, to, false)
	_say(e.leading and e.path[0] == Vector3(1, 0, 0) and e.path[-1] == to, "taken up from where he has come to")
	amb.lead_soon(e, Vector3(2, 0, 0))
	amb.free()
	_say(true, "let go in the middle of a search")
	_say(_said == 12, "all of it was looked at (%d)" % _said)
	print("check: %s" % ("all well" if _fails == 0 else "%d FAILED" % _fails))
	get_tree().quit(1 if _fails else 0)
