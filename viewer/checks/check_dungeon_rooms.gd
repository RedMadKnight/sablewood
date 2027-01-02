extends SceneTree
## The rooms of the worlds of tiles that quests lead through (docs/11_dungeons.md): rooms that are parts of one place are put
## together, a named entrance tile is the way in or, where the quest has him leave by it, the far end; from the start a way leads
## to the quest's markers, to every way out and back; the far door comes out by its own place in the outer world. No window.
##   godot --headless --path . --script res://viewer/checks/check_dungeon_rooms.gd -- <game folder> <definitions.json> [<world>:<quest>,<quest>]...
const SEEDS := [1, 2, 3]
# world -> [quests, [the tile he comes in by, -1: any], [the tile he leaves by, -1: none], how many tiles at least]
const CASES := {
	522988: [[553271, 553237], 920739, -1, 3], 522993: [[532967], -1, 490265, 10], 480669: [[485695], 402971, -1, 5],
	551995: [[574680], 412822, -1, 5], 594267: [[605054], 142830, -1, 5], 587909: [[567862, 588362], 142830, -1, 5], 479002: [[480289], -1, -1, 5],
	600744: [[589546], 382281, -1, 9],
	600761: [[600410, 600412], 814010, -1, 15]}      # the three Echoes of the Temple of the Deathspeaker (814014:20, 1259677:1, 1259676:1)
# a world with several starts -> [the quests, the set and number of the start named 172 (world_gates.gd PLAIN_START)]
const NAMED := {585726: [[693947], 754296, 18], 536091: [[549147], -1, -1], 583825: [[577819], -1, -1]}
# world -> [the quest, a set no layer places, the tile it is put on (world_gates.gd small_arena), the actor a phase uses (-1: none to look for), its tile]
const SMALL := {600744: [589546, 810079, 382210, 808938, 382099], 2410909: [2420635, 2480287, 497734, -1, -1]}
var _fails := 0


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	_fails += int(not ok)


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var a := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if a.size() < 2 or not s.open(a[0]) or not s.load_definitions(a[1]):
		print("check: FAIL <game folder> <definitions.json>")
		quit(1)
		return
	root.get_node("Game").storage = s      # (scenes.gd reads the masks through it: without it the ways were looked for on no mask at all)
	var Gates = load("res://viewer/world_gates.gd")
	var HeroWay = load("res://viewer/hero_way.gd")
	var view = load("res://viewer/scenes.gd").new()
	# the streets of Temis, a quay and a canal at one edge: a way in leads to every tile (docs/11_dungeons.md, "Two floors at one exit")
	for seed in ([1, 2, 3, 456138024] if a.size() < 3 else []):
		var laid: Dictionary = Gates.read_tiles(s, 2387946, seed, 10)
		_say(laid.ok and float(laid.cut_off) < 0.001, "world 2387946, seed %d: %d tiles, %.0f%% of them not come to" % [seed, laid.chunks.size(), float(laid.cut_off) * 100.0])
	var cases := CASES
	if a.size() > 2:
		cases = {}
		for x in a.slice(2):
			cases[int(x.get_slice(":", 0))] = [Array(x.get_slice(":", 1).split(",")).map(func(q): return int(q)), -1, -1, 1]
	for w in cases:
		var ids: Array = cases[w][0]
		var rooms: Array = Gates.rooms(s, w, ids)
		var handles := {}
		for q in ids:
			Gates._handles(JSON.parse_string(s.record_json(q)), handles)
		for sd in SEEDS:
			var d: Dictionary = Gates.read_tiles(s, w, sd, 10, handles.keys(), rooms)
			var name := "world %d, seed %d" % [w, sd]
			_say(d.ok and d.chunks.size() >= int(cases[w][3]), "%s: %d tiles (%s)" % [name, d.chunks.size(), d.note])
			var first := -1      # the tile the start stands in
			for x in d.starts:
				if (x.position as Vector3).distance_to(d.start) < 0.01:
					first = int(x.scene) & 0xffffff
			_say(int(cases[w][1]) < 0 or first == int(cases[w][1]), "%s: he comes in at tile %d" % [name, first])
			var far: Array = d.portals.filter(func(p): return Gates.far_way(d, p)).map(func(p): return int(p.scene) & 0xffffff)
			_say(far == ([] if int(cases[w][2]) < 0 else [int(cases[w][2])]) and not (first in far), "%s: the way out on the far side: %s" % [name, far])
			var mine: Array = d.chunks.map(func(c): return (c as Dictionary).duplicate())
			view._walk_masks(mine, mine.map(func(c): var l: Dictionary = s.scene_layout(int(c.scene)); return {"name": l.get("name", ""), "tile": l.get("tile"), "grid": l.get("grid", 96.0), "chunk": c}))
			_say(mine.any(func(c): return c.get("mask") is PackedByteArray), "%s: the tiles have their masks" % name)
			s.nav_build(mine, PackedInt32Array())
			var goals := {}
			for k in d.markers:
				if (handles.get(int(String(k).get_slice(":", 0)), {}) as Dictionary).has(int(String(k).get_slice(":", 1))):
					goals[k] = d.markers[k].position
			for p in d.portals:
				if int(p.world_to_choose) == Gates.WORLD_CAME_FROM:
					goals["way out %d:%d" % [int(p.scene) & 0xffffff, int(p.id)]] = p.position
			var from = s.nav_stand(d.start, 12)
			var none := []
			for k in goals:
				# (to within 3 m of the place itself: the ground nearest to it may be the top of a wall; back from where that ends)
				var there: PackedVector3Array = HeroWay.search(s, from, goals[k], 3.0, true).path if from != null else PackedVector3Array()
				if there.is_empty() or there[-1].distance_to(goals[k]) > 4.0 or HeroWay.search(s, there[-1], from, 3.0, true).path.is_empty():
					none.append(k)
			_say(none.is_empty(), "%s: a way to the %d places and back%s" % [name, goals.size(), "" if none.is_empty() else ", none for %s" % [none]])
	view.free()
	if a.size() == 2:
		for w in NAMED:
			var ids: Array = NAMED[w][0]
			var handles := {}
			for q in ids:
				Gates._handles(JSON.parse_string(s.record_json(q)), handles)
			var d: Dictionary = Gates.read_tiles(s, w, 1, 10, handles.keys(), Gates.rooms(s, w, ids))
			var mine: Array = d.starts.filter(func(x): return (x.position as Vector3).distance_to(d.start) < 0.01)
			var hits := mine.filter(func(x): return int(x.entrance) == Gates.PLAIN_START and (int(NAMED[w][1]) < 0 or (int(x.set) == int(NAMED[w][1]) and int(x.id) == int(NAMED[w][2]))))
			_say(not hits.is_empty(), "world %d: he comes in at the start named %d (%s)" % [w, Gates.PLAIN_START, mine.map(func(x): return "%d:%d" % [int(x.set), int(x.id)])])
		for w in SMALL:
			var it: Array = SMALL[w]
			var d: Dictionary = Gates.read_tiles(s, w, 1, 10, [], Gates.rooms(s, w, [it[0]]))
			Gates.place_sets(s, d, [JSON.parse_string(s.record_json(it[0]))])
			var stands = d.get("set_places", {}).get(it[1])
			_say(stands is Transform3D and d.chunks.any(func(c): return int(c.scene) & 0xffffff == it[2] and AABB(c.position - Vector3(0, 0, 50), Vector3(32, 32, 100)).has_point(stands.origin)),
				"world %d: the set %d of a small quest stands on the tile %d (%s)" % [w, it[1], it[2], stands])
			if it[3] < 0:
				continue
			var used: Array = d.markers.values().filter(func(m): return int(m.get("sno", -1)) == it[3])
			_say(not used.is_empty(), "world %d: %d of the actor %d a phase uses stand" % [w, used.size(), it[3]])
		var ends: Dictionary = Gates.inner_ends(Gates.global_ways(s), 929413)
		_say(ends.size() == 1 and (ends.get(234762, Vector3.INF) as Vector3).distance_to(Vector3(-408, -199, -2.5)) < 2.0, "the portal of 929413 into itself comes out at %s" % ends)
		# (the set 531756 stands in the outer world, with the far door of 522993 as a prefab)
		var at: Vector3 = Gates.back_door(s, [531756], 522993, 69068, [], true)
		_say(at.distance_to(Vector3(-1401.7, -530.3, 74.7)) < 4.0, "the far door of 522993 comes out at %s" % at)
		_say(Gates.back_door(s, [531756], 522993, 69068, []) == Vector3.INF, "one who leaves by the front does not come out there")
	print("check: %s" % ("all passed" if _fails == 0 else "%d FAILED" % _fails))
	quit(1 if _fails > 0 else 0)
