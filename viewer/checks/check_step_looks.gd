# What steps raise from each kind of ground (viewer/step_looks.gd):
#   Godot --headless --path <repo> --script res://viewer/checks/check_step_looks.gd -- <game folder> <definitions.json>
extends SceneTree

var _bad := 0


func _say(good: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if good else "FAIL", what])
	if not good:
		_bad += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var st = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not st.open(args[0]) or not st.load_definitions(args[1]):
		print("check: FAIL no storage")
		quit(1)
		return
	root.get_node("Game").storage = st
	var Steps = load("res://viewer/step_looks.gd")
	var StateLooks = load("res://viewer/state_looks.gd")
	var steps = Steps.new()
	var seen := 0
	var drawn := 0
	var dirty := []
	var all: Array = st.toc_entries(43)
	for e in all:
		var s: Dictionary = Steps.read_surface(st, int(e.id))
		steps._surfaces[int(e.id)] = s
		if int(s.rest_left) > 0:
			dirty.append(String(e.name))
		if int(s.left) > 0:
			seen += 1
			var items := []
			StateLooks._events(st, int(s.left), 0.0, -1, false, 0, 0, Transform3D.IDENTITY, false, items)
			drawn += 1 if items.any(func(i): return i.has("particle")) else 0
	_say(all.size() > 30 and seen > 15 and drawn > 15, "of %d kinds of ground %d raise something, %d with a particle; dirt goes on from %s" % [all.size(), seen, drawn, dirty])
	const DIRT := 2705
	const MUD := 48760
	_say(steps.groups_of(1, -1, 1, DIRT) == [146476] and steps.groups_of(1, -1, 2, DIRT) == [146479], "left and right on dirt: %s %s" % [steps.groups_of(1, -1, 1, DIRT), steps.groups_of(1, -1, 2, DIRT)])
	steps.wet = true
	_say(steps.groups_of(1, -1, 1, DIRT) == steps.groups_of(1, -1, 1, MUD), "dirt in the rain is mud: %s" % [steps.groups_of(1, -1, 1, DIRT)])
	steps.wet = false
	var after := []
	for i in 9:
		after.append(steps.groups_of(1, -1, 1 + i % 2, DIRT).size())
	_say(after == [2, 2, 2, 2, 2, 2, 1, 1, 1], "after mud six steps leave its print: %s" % [after])
	_say(steps.groups_of(1, -1, 1, -1).is_empty() and steps.groups_of(1, 555, 1, DIRT).is_empty() and steps._asked == [["actor", 555]], "an unknown ground gives nothing, an actor not read is asked for")
	var horse: Dictionary = Steps.read_table(st, 1624197)
	_say(horse.size() > 5 and int(horse.get(106798, 0)) == 1638979, "a table of one's own: %d kinds of ground" % horse.size())
	# a dungeon's tiles, each 32 m wide though its scene says 96: the ground under a point is its own tile's
	var Area = load("res://viewer/area_sound.gd")
	var sound = Area.new()
	var here := []
	for i in 3:
		var scene = JSON.parse_string(st.record_json([1590071, 1590030, 1590041][i]))
		var off := Transform3D(Basis.IDENTITY, Vector3(i * 32, 0, 0))
		sound.chunks.append({"grid_size": float(scene.flGridSize), "inv": off.affine_inverse(), "areas": {}, "contexts": {}, "surface": Area.surface_grid(st, int(scene.snoAppearance.sno))})
	for i in 3:
		var found: Dictionary = sound.locate(Vector3(i * 32 + 16, 16, 0))
		here.append([sound.chunks.find(found.get("chunk")), sound.surface_at(Vector3(i * 32 + 16, 16, 0))])
	_say(here.all(func(h): return h[0] == here.find(h) and h[1] > 0), "tiles side by side, each with its own ground: %s" % [here])
	sound.free()
	# a scene whose payload is another's (CoreTOCSharedPayloadsMapping)
	var shared: Dictionary = Area.surface_grid(st, 77231)
	_say(not shared.is_empty(), "the ground of a scene with a shared payload: %s rows" % shared.get("rows"))
	print("check: all well" if _bad == 0 else "check: failed")
	quit(0 if _bad == 0 else 1)
