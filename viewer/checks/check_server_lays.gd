extends SceneTree
## What the game's server puts down at a prefab's bare mark (docs/09_world.md W3t, viewer/server_lays.json): the upper floor of
## the last arena stands, is walked on, and joins the steps that lead to it. No window.
##   godot --headless --path . --script res://viewer/checks/check_server_lays.gd -- <game folder> <definitions.json> [map]
const WORLD := 585726
const SCENE := 683702
const QUEST := 693947
const START := [754296, 18]               # the start by the door of the hall
const NEYRELLE := Vector3(26.3, 25.6, 4.8)      # 754296:1, phase 26
const OUT := Vector3(146.6, 146.4, -0.8)        # the way out, phase 40
const NEAR := 3.0
const MIDDLE := 739231                    # the model of the floor's middle
const RIM := 1043103
var _fails := 0
var st


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	_fails += int(not ok)


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var a := OS.get_cmdline_user_args()
	st = ClassDB.instantiate("SwStorage")
	if a.size() < 2 or not st.open(a[0]) or not st.load_definitions(a[1]):
		print("check: FAIL <game folder> <definitions.json>")
		quit(1)
		return
	root.get_node("Game").storage = st
	var Gates = load("res://viewer/world_gates.gd")
	var view = load("res://viewer/scenes.gd").new()
	st.set_quest_progress({QUEST: [2, 26]})
	var d: Dictionary = Gates.read_tiles(st, WORLD, 1, 10, [], Gates.rooms(st, WORLD, [QUEST]))
	var start: Vector3 = d.markers["%d:%d" % START].position if d.markers.has("%d:%d" % START) else d.start
	print("check: the world: ", d.note, "; ", d.chunks.map(func(c): return [int(c.scene) & 0xffffff, c.position]), " start ", start)
	var text := FileAccess.get_file_as_string("res://viewer/server_lays.json")

	# without the table: as the client's files have it
	st.set_server_lays("", true)
	_grid(d.chunks, view)
	_say(st.scene_layout(SCENE).instances.count(MIDDLE) == 0, "the client's files alone put no floor there")
	_say(not _way(start, NEYRELLE), "and nobody gets to Neyrelle")
	if a.size() > 2: _map()

	_say(st.set_server_lays("[]") == -1, "a file that is no table is refused")
	_say(st.set_server_lays(text) == 2, "the table is read")
	var l: Dictionary = st.scene_layout(SCENE)
	_say(l.instances.count(MIDDLE) == 1, "the middle stands once")
	var i: int = l.instances.find(MIDDLE)
	print("check: the middle at ", Array(l.transforms.slice(i * 10, i * 10 + 10)), ", of actor ", l.instance_actors[i])
	var rim: int = st.marker_sets_layout(PackedInt32Array([RIM])).instances.size()
	var had: int = 0
	st.set_server_lays("", true)
	had = st.scene_layout(SCENE).instances.size()
	st.set_server_lays(text)
	_say(st.scene_layout(SCENE).instances.size() == had + rim + 1, "and all of the rim with it, nothing twice (%d and %d things)" % [rim, had])
	_grid(d.chunks, view)
	print("check: grid: ", st.get_error().left(400))
	if a.size() > 2: _map()
	for p in [NEYRELLE, Vector3(23.65, 23.48, 4.98), Vector3(28.87, 29.78, 4.88)]:
		var f = st.nav_floor(p, 0)
		_say(f != null and absf(_z(f) - p.z) < 0.6, "the floor under %s: %s" % [p, f])
	var foot = st.nav_ground(NEYRELLE + Vector3(0, 0, 0.25))
	_say(foot != null and absf(foot - 4.84) < 0.1, "her feet and the hero's stand on its face: %s" % [foot])
	var amb := {}
	view._read_ambient([{"instance_actors": PackedInt32Array([739237]), "world_layers": true}], {}, amb, 0, 256, true)
	_say((amb.get(739237, {}) as Dictionary).is_empty(), "it neither moves nor falls by itself: %s" % [str(amb).left(200)])
	_say(_way(start, NEYRELLE), "from the door of the hall one walks to Neyrelle")
	_say(_way(NEYRELLE, OUT), "and from her to the way out")
	_say(_way(Vector3(35, 40, 4.8), OUT), "and from the edge of the floor, where the fight ended")
	view.free()
	print("check: %s" % ("all ok" if _fails == 0 else "%d failed" % _fails))
	quit(1 if _fails > 0 else 0)


func _z(f) -> float:
	return f.z if f is Vector3 else float(f)


func _grid(chunks: Array, view) -> void:
	var mine: Array = chunks.map(func(c): return (c as Dictionary).duplicate())
	view._walk_masks(mine, mine.map(func(c):
		var l: Dictionary = st.scene_layout(int(c.scene))
		return {"name": l.get("name", ""), "tile": l.get("tile"), "grid": l.get("grid", 96.0), "chunk": c}))
	st.nav_build(mine, PackedInt32Array())


func _way(from: Vector3, to: Vector3) -> bool:
	var at = st.nav_stand(from, 12)
	if at == null:
		print("check: no ground at ", from)
		return false
	var p: PackedVector3Array = st.nav_search(at, to, NEAR, true).path
	print("check: from %s to %s: %s" % [at, to, "no way" if p.is_empty() else "%d points, ends at %s" % [p.size(), p[-1]]])
	return not p.is_empty() and p[-1].distance_to(to) < NEAR + 1.5


# the floor's height round the hall, a letter two metres: digits are metres, "." none
func _map() -> void:
	for y in range(62, -8, -2):
		var l := ""
		for x in range(-8, 66, 2):
			var f = st.nav_floor(Vector3(x, y, 5.0), 0)
			l += "%4s" % ("." if f == null or absf(_z(f)) > 900 else "%.1f" % _z(f))
		print("%3d %s" % [y, l])
