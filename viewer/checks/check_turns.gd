extends Node
# Whose turn the worker is while the hero runs to ground that does not stand yet (scenes.gd: _ground_has_turn, _ahead_grid):
# the walk grid of what he comes to first is laid before any look is read, and cells and actors never have the worker twice
# running while the ground waits. The order is the real one (_reads_tick, on Game's worker); what is read is made up, each
# piece a sleep of about its length in play.
# godot --headless --path . res://viewer/checks/check_turns.tscn
const Rules = preload("res://viewer/rules.gd")
var bad := 0


class Hero extends Node3D:
	var far_target := Vector3.INF
	var far_ahead := Vector3.INF
	var speed := 4.5
	var talk_spots := []


# Stands where SwStorage does: the calls of the ground's work, each written down as it begins.
class Store extends RefCounted:
	var log: Array
	var on_disk := {}          # scene -> true
	var kept := {}             # scene -> its layout is read
	var under_way := -1        # the scene whose layout is half read
	var part := 0
	var begun_again := 0
	var grid := []
	var steps := 0
	func toc_entries(_g): return []
	func set_texture_max_size(_n): pass
	func get_error(): return ""
	func scene_layout_step(id: int, _ms: float) -> bool:
		if kept.has(id):
			return true
		if under_way != id:
			begun_again += 1 if under_way >= 0 else 0
			under_way = id
			part = 0
		log.append(["layout", id])
		OS.delay_msec(100)
		part += 1
		if part < 4:
			return false
		kept[id] = true
		under_way = -1
		return true
	func scene_layout(id: int) -> Dictionary:
		return {"name": "c%d" % id}
	func nav_store_in(_f): pass
	func nav_stored(c: Dictionary) -> bool:
		return on_disk.has(int(c.scene))
	func nav_store_one(): return 0
	func nav_store_trim(_n): return 0
	func nav_store_told(): return ""
	func nav_begin(chunks: Array) -> void:
		grid = chunks.map(func(c): return int(c.scene))
		steps = 0
	func nav_step(_ms: float) -> bool:
		log.append(["grid", grid])
		OS.delay_msec(100)
		steps += 1
		return steps >= 12
	func nav_swap() -> bool: return true
	func nav_let_go() -> void: pass


class View extends "res://viewer/scenes.gd":
	var log: Array
	func _models_read(keys: Array, _l: int, _tex: int, into: Dictionary, _bytes := false, until := 0) -> bool:
		log.append(["cells", keys.size()])
		for k in keys:
			OS.delay_msec(120)
			into[k] = null
			if Time.get_ticks_usec() >= until:
				return k == keys.back()
		return true
	func _late_read(units: Array, ms: float) -> void:
		units[0].key = "known"
		super(units.slice(0, 1), ms)
	func _late_put() -> void:
		_late_queue.clear()
	func _stream_units(_cells: Array) -> Array: return []
	func _chunk_far_look(_d: float, _p: Vector2) -> void: pass
	func _chunk_seen(_i: int) -> bool: return false
	func _models_let_go() -> void: _chunks_let_go = false
	func _chunk_parts_rest(job: Dictionary) -> Array:
		var out := []
		for k in 25:
			out.append(["look", func(_u):
				log.append(["look", int(job.chunk.scene)])
				OS.delay_msec(100)
				return true])
		return out
	func _chunk_place(job: Dictionary) -> void:
		_chunk_reading = false
		_chunks[job.index] = {"layout": job.layout}
		log.append(["stands", int(job.chunk.scene)])
		_early_there.erase(job.index)
		_early_new.erase(job.index)
		if not _grid_has.has(job.index):
			_grid_new[job.index] = true
			_grid_stale = true


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


# He starts at `from` in chunk 0 and runs by `way` (m/s) for `seconds`: what the worker did, in its order, with
# [kind, what, ms from the start, whether the ground waited]; `hold`: a cutscene keeps the chunks as they are.
func _run(from: Vector2, way: Vector2, seconds: float, disk := {}, hold := false) -> Dictionary:
	var log := []
	var store := Store.new()
	store.log = log
	store.on_disk = disk
	Game.storage = store
	var v := View.new()
	v.log = log
	v.no_ambient = true
	v.hero = Hero.new()
	v.hero.position = Vector3(from.x, from.y, 0)
	v.chunks_hold = hold
	v._head = way          # he runs already
	v._head_at = from
	v.world = Node3D.new()
	for y in 2:
		for x in 3:
			var c := {"scene": 100 + v.world_chunks.size(), "position": Vector3(x * 96.0, y * 96.0, 0), "rotation": Quaternion.IDENTITY}
			c["rect"] = Rect2(x * 96.0, y * 96.0, 96.0, 96.0)
			v.world_chunks.append(c)
	v._chunks[0] = {"layout": {}}
	v._grid_has = {0: true}
	v._stream_models["known"] = null
	var holder := Node3D.new()
	for k in 60:      # more than there is time for, close to him all the way
		v._late.append({"key": "a%d" % k, "holder": holder, "layout": {}, "all": [], "acts": {}, "at": [from + way * (k % 10)]})
	for k in 160:
		var at := from + way * seconds * k / 160.0
		v._stream_wait(Vector3(at.x, at.y, 0), {"key": "m%d" % k, "layout": {}, "holder": holder, "i": 0})
	for k in 50:      # their model is there already
		var at := from + way * seconds * k / 50.0
		v._stream_wait(Vector3(at.x, at.y, 0), {"key": "known", "layout": {}, "holder": holder, "i": 0})
	var t0 := Time.get_ticks_msec()
	var known_left := -1
	var walked := {}      # chunk -> ms when it could be walked
	var seen := 0
	var actors_job = null
	while Time.get_ticks_msec() - t0 < seconds * 1000.0:
		await get_tree().process_frame
		var t := Time.get_ticks_msec() - t0
		v.hero.position = Vector3(from.x + way.x * t / 1000.0, from.y + way.y * t / 1000.0, 0)
		v._reads_tick(get_process_delta_time())
		if known_left < 0 and t > 1000:
			known_left = v._stream_cells.values().reduce(func(n, list): return n + list.filter(func(e): return e.key == "known").size(), 0)
		if not v._late_job.is_empty() and not is_same(v._late_job, actors_job):
			actors_job = v._late_job
			log.append(["actors", 1])
		while seen < log.size():
			if log[seen].size() < 3:
				log[seen].append_array([t, v._ground_shares()])
			seen += 1
		for i in v.world_chunks.size():
			if not walked.has(i) and v._grid_holds(i):
				walked[i] = t
	Game.wait_worker()
	for k in 3:
		await get_tree().process_frame
	while seen < log.size():
		log[seen].append_array([int(seconds * 1000.0), false])
		seen += 1
	var r := {"log": log, "walked": walked, "stand": v._chunks.keys(), "again": store.begun_again, "known_left": known_left}
	holder.free()
	v.world.free()
	v.hero.free()
	v._stream_models = {}
	v.free()
	return r


# The kinds in their order, those that follow one another as one, from the first of the ground's to the last.
func _told(log: Array) -> String:
	var out := []
	for e in log:
		var one: String = e[0] if e[1] is Array or e[0] in ["cells", "actors"] else "%s %d" % [e[0], e[1]]
		if out.is_empty() or out.back()[0] != one:
			out.append([one, 0])
		out.back()[1] += 1
	return ", ".join(out.map(func(x): return "%s x%d" % x if x[1] > 1 else x[0]))


func _first(log: Array, kind: String, what = null) -> int:
	for k in log.size():
		if log[k][0] == kind and (what == null or log[k][1] == what):
			return k
	return log.size()


# The most jobs of cells and actors in a row while the ground waited.
func _in_a_row(log: Array) -> int:
	var most := 0
	var n := 0
	for e in log:
		n = n + 1 if e[0] in ["cells", "actors"] and e[3] else 0
		most = maxi(most, n)
	return most


# He is on a chunk that can be walked and does not stand yet: its look goes before the grid of the next.
func _later() -> void:
	var v := View.new()
	for x in 3:
		v.world_chunks.append({"rect": Rect2(x * 96.0, 0, 96.0, 96.0)})
	v._chunks[0] = {}
	v._early_asked = {1: true, 2: true}
	v._head = Vector2(7, 0)
	v._grid_has = {0: true, 1: true}
	v._ahead_look(Vector2(122, 48))
	_say(v._ahead_due == -1, "the look of the chunk he is on goes before the grid of one 9 s away")
	v._ahead_look(Vector2(160, 48))
	_say(v._ahead_due == -1 and v._look_urgent, "and before that of one 4 s away: he does not run on over nothing")
	v._chunks[1] = {}
	v._ahead_look(Vector2(122, 48))
	_say(v._ahead_due == 2, "and at once when what he is on stands")
	v._chunks = {0: {}}
	v._grid_has = {}
	v._early_asked = {}
	v._head = Vector2.ZERO
	v._ahead_look(Vector2(48, 48))
	_say(not v._grid_urgent, "a chunk that stood at the start is in the first grid")
	v._grid_new = {0: true}
	v._ahead_look(Vector2(48, 48))
	_say(v._grid_urgent and v._ahead_due == -1, "one that came since is in none yet: urgent, its build is coming")
	v.free()


func _rules(ahead: bool, turns: bool, bare := 0.0) -> void:
	Rules.flag("load.grid_ahead", true)
	Rules._own["load.grid_ahead"] = ahead
	Rules._own["load.ground_turns"] = turns
	Rules._own["load.bare_near"] = bare
	Rules._own["load.ground_alone_s"] = 4.0 if bare <= 0.0 else 0.0      # (kept for the ground, the cells have no turn: check_wait.gd)


func _ready() -> void:
	get_tree().create_timer(90.0).timeout.connect(func(): print("check: time limit, quitting"); get_tree().quit(3))
	Engine.max_fps = 30
	await get_tree().process_frame
	# towards chunk 1, 24 m away
	var from := Vector2(72, 40)
	var way := Vector2(4.5, 0)
	_rules(true, true)
	var on: Dictionary = await _run(from, way, 9.0)
	print("check: both rules: ", _told(on.log))
	_say(_first(on.log, "grid") < _first(on.log, "look"), "the grid is laid before the look")
	var g0 := _first(on.log, "layout")
	var g1 := g0
	while g1 < on.log.size() and on.log[g1][2] < int(on.walked.get(1, 0)):
		g1 += 1
	_say(g1 > g0 and on.log.slice(g0, g1).all(func(e): return e[0] in ["layout", "grid"]), "nobody else has the worker until he can walk there")
	_say(_in_a_row(on.log) <= 1, "after it the others have one job at a time (%d)" % _in_a_row(on.log))
	var look: Array = on.log.slice(g1)
	var up := _first(look, "stands")
	_say(look.slice(0, up).filter(func(e): return e[0] in ["cells", "actors"]).size() <= 1 and look.slice(up).any(func(e): return e[0] in ["cells", "actors"]), "cells and actors wait for the look, and go on once it stands")
	_say(on.stand.has(1) and on.log.filter(func(e): return e[0] == "layout" and e[1] == 101).size() == 4, "the chunk stands, its layout read once")
	_say(on.known_left == 0, "what needs no model read is placed without the worker (%d wait after 1 s)" % on.known_left)
	# with the ground bare around him the cells take one job in turn with the ground's, the actors still none
	_rules(true, true, 30.0)
	var near: Dictionary = await _run(from, way, 9.0)
	print("check: bare near him: ", _told(near.log))
	var before: Array = near.log.slice(0, _first(near.log, "stands"))
	_say(before.any(func(e): return e[0] == "cells") and _in_a_row(near.log) <= 1 and not before.any(func(e): return e[0] == "actors") and near.stand.has(1),
		"what is bare near him has one job in turn with the ground's")
	_rules(false, false)
	var off: Dictionary = await _run(from, way, 9.0)
	print("check: neither rule: ", _told(off.log))
	_say(_first(off.log, "look") < _first(off.log, "grid"), "without the rules the look comes first, as before")
	print("check: chunk 1 could be walked after %s ms, without the rules after %s ms" % [on.walked.get(1, "?"), off.walked.get(1, "more than 9000")])
	_say(on.walked.has(1) and (not off.walked.has(1) or on.walked[1] < off.walked[1]), "he can walk there sooner")
	_rules(false, true)
	var turns: Dictionary = await _run(from, way, 8.0)
	print("check: the turns alone: ", _told(turns.log))
	_say(_in_a_row(turns.log) <= 1 and _first(turns.log, "look") < _first(turns.log, "grid"), "the turns alone: one job at a time, the look first")
	# to the corner: chunk 3 (scene 103) at once, chunk 1 after it
	_rules(true, true)
	var two: Dictionary = await _run(Vector2(60, 84), Vector2(4.2, 1.6), 8.0)
	print("check: two on his way: ", _told(two.log), "; walked ", two.walked)
	_say(two.walked.has(3) and two.walked.has(1) and two.walked[3] < two.walked[1], "of two the one he comes to first is laid first")
	_say(two.again == 0, "no layout is begun twice")
	_say(_first(two.log, "look") > _first(two.log, "grid", [100, 103, 101]), "both before any look")
	var disk: Dictionary = await _run(from, way, 5.0, {101: true})
	print("check: on the disk: ", _told(disk.log))
	_say(_first(disk.log, "grid") < _first(disk.log, "layout"), "one on the disk needs no layout first")
	var held: Dictionary = await _run(from, way, 3.0, {}, true)
	print("check: held: ", _told(held.log))
	_say(held.log.filter(func(e): return e[0] == "cells").size() > 3 and held.log.any(func(e): return e[0] == "actors"), "while a cutscene holds the chunks the others are not kept back")
	_later()
	print("check_turns: %d failed" % bad)
	Game.storage = null
	get_tree().quit(1 if bad > 0 else 0)
