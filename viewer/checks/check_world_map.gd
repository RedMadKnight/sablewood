# The map of the world (world_map.gd, ui_world_map.gd): where a place stands on it, its squares, veils, roads, names and marks, the zoom, the
# save, and a world without one.
#   timeout 110 Godot --headless --path <repo> res://viewer/checks/check_world_map.tscn -- <game dir> <definitions.json>
# NOT CHECKED here: how any of it looks.
extends Node

const WorldMap = preload("res://viewer/world_map.gd")
const UiWorldMap = preload("res://viewer/ui_world_map.gd")
const Renown = preload("res://viewer/renown.gd")
const SANCTUARY := 69068

var good := 0
var bad := 0


class Play extends Node:
	var view = null
	var hud = null
	var plan := {}


class View extends Node:
	var hero = null
	var devices = null


class Goal extends Node:
	var indicators := []


class Hud extends Control:
	var goal_from = null
	func _quest_icon(): return null


func _say(ok: bool, what: String) -> void:
	if ok:
		good += 1
	else:
		bad += 1
	print("check: %s %s" % ["ok:  " if ok else "FAIL:", what])


func _ready() -> void:
	await _all()
	print("check_world_map: %d ok, %d failed" % [good, bad])
	get_tree().quit(1 if bad > 0 else 0)


func _wait(until: Callable, seconds := 60.0) -> bool:
	var t := Time.get_ticks_msec()
	while not until.call() and Time.get_ticks_msec() - t < seconds * 1000.0:
		await get_tree().process_frame
	return until.call()


func _all() -> void:
	var args := OS.get_cmdline_user_args()
	var st := SwStorage.new()
	if not st.open(args[0]) or not st.load_definitions(args[1]):
		_say(false, "the game's files")
		return
	st.set_locale("plPL")
	Game.storage = st
	var from := Time.get_ticks_msec()
	var m: Dictionary = WorldMap.read(st, SANCTUARY)
	m.roads = WorldMap.read_roads(st, m)
	_say(m.roads.size() == 47 and not m.is_empty() and m.squares == Vector2i(64, 64) and m.pictures.size() == 4096, "the land's map read in %d ms: %d squares, %d with other pictures, %d veils, %d roads, %d waypoints" % [Time.get_ticks_msec() - from, m.pictures.size(), m.secret.size(), m.veils.size(), m.roads.size(), m.waypoints.size()])
	_say(is_equal_approx(float(m.scale), WorldMap.SIDE / (64 * 96.0)), "the scale is the sheet's side over the squares' metres")
	var p := Vector2(-843.0, -731.0)
	_say(WorldMap.place_back(m, WorldMap.place(m, p)).distance_to(p) < 0.01, "there and back")
	# each waypoint lies in the veil of its own area (that is what the 45 degrees were measured by)
	var inside := 0
	var of := 0
	var masks := {}
	for w in m.waypoints:
		var fog := Renown.fog_of(st, int(w.level_area))
		if not m.veils.has(fog):
			continue
		of += 1
		var u := WorldMap.place(m, Vector2(w.at.x, w.at.y)) / WorldMap.SIDE
		for v in m.veils[fog]:
			if (v.at as Rect2).has_point(u):
				inside += 1
				break
	_say(of >= 40 and inside == of, "%d of %d waypoints lie in their area's veil" % [inside, of])
	_say(m.waypoints.all(func(w): return w.name != "" and w.icon != 0), "every waypoint has a name and a picture")

	var some: Vector2i = m.secret.keys()[0]
	var s: Dictionary = m.secret[some][0]
	_say(WorldMap.picture(m, some, func(_c): return bool(s.if[0][1])) != m.pictures[some] and WorldMap.picture(m, some, func(_c): return not bool(s.if[0][1])) == m.pictures[some],
		"a square's other picture follows its condition")
	var blank := []
	for at in m.secret:
		for t in m.secret[at]:
			if UiWorldMap._read_square(st, int(t.picture), 64.0) == null:
				blank.append(t.picture)
	_say(blank.is_empty(), "every other picture can be read: %s" % [blank])
	var dir := OS.get_user_data_dir().path_join("check_world_map")
	DirAccess.make_dir_recursive_absolute(dir)
	from = Time.get_ticks_msec()
	WorldMap._keep(dir.path_join(WorldMap.KEPT % [SANCTUARY, "t"]), m)
	var again: Dictionary = WorldMap.read(st, SANCTUARY, dir, "t")
	_say(again == m, "kept on the disk and read again in %d ms" % (Time.get_ticks_msec() - from))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
	var steps: Array = range(m.steps.size()).map(func(i): return WorldMap.zoom(m, i))
	_say(is_equal_approx(steps[0], 0.7) and is_equal_approx(steps[-1], 8.0) and m.step == 1, "the steps of the zoom: %s" % [steps])

	var w0: Dictionary = m.waypoints.filter(func(w): return w.name == "Kiowosad")[0]
	var fog0 := Renown.fog_of(st, int(w0.level_area))
	from = Time.get_ticks_msec()
	var open := WorldMap.uncovered(st, m, [fog0], 1024)
	var at0 := Vector2i(WorldMap.place(m, Vector2(w0.at.x, w0.at.y)) / 4.0)
	_say(open.get_pixelv(at0).r > 0.5 and open.get_pixel(1000, 1000).r == 0.0, "its area is uncovered round %s: %.2f" % [w0.name, open.get_pixelv(at0).r])
	from = Time.get_ticks_msec()
	WorldMap.uncovered(st, m, m.veils.keys(), 1024)
	print("  all the veils together: %d ms on the worker" % (Time.get_ticks_msec() - from))
	_say(WorldMap.read(st, 0).is_empty(), "no world, no map")

	# the window
	var play := Play.new()
	play.view = View.new()
	play.view.hero = Node3D.new()
	play.hud = Hud.new()
	play.hud.goal_from = Goal.new()
	add_child(play)
	play.add_child(play.view)
	play.view.add_child(play.view.hero)
	play.add_child(play.hud)
	play.hud.add_child(play.hud.goal_from)
	play.plan = {"world": SANCTUARY}
	play.view.hero.position = Vector3(w0.at.x + 20.0, w0.at.y, 0)
	play.hud.goal_from.indicators = [Vector3(w0.at.x + 60.0, w0.at.y, 0)]
	var ui = ClassDB.instantiate("SwUi")
	await _wait(func(): return not Game.busy)
	if not ui.build_frames(st):
		_say(false, "the interface's pictures")
		return
	var win := UiWorldMap.new()
	var screen := Control.new()
	screen.size = Vector2(1920, 1200)
	add_child(screen)
	screen.add_child(win)
	win.setup(st, ui, play)
	win.size = screen.size
	win.holds = func(_c): return false
	win.knows = func(a): return a == int(w0.level_area)
	win.discover(fog0)
	win.open()
	_say(win.visible and win._waiting.visible, "the window is there at once, the map is read")
	_say(await _wait(func(): return not win._reading and not win._waiting.visible and win._sheet != null), "the map opens in the world he is in")
	var hero_at := win.on_screen(WorldMap.place(win.map, Vector2(w0.at.x + 20.0, w0.at.y)))
	_say(hero_at.distance_to(win.size * 0.5) < 1.0, "he is in its middle: %s" % hero_at)
	_say(win.on_sheet(win.on_screen(Vector2(123, 456))).distance_to(Vector2(123, 456)) < 0.01, "the screen's place and back")
	_say(await _wait(func(): return win._jobs == 0 and not win._squares.is_empty()), "%d squares are there, the middle one %s wide" % [win._squares.size(),
		win._squares.get(Vector2i((win._middle / 64.0).floor()), TextureRect.new()).texture.get_size() if win._squares.has(Vector2i((win._middle / 64.0).floor())) else "-"])
	_say(await _wait(func(): return win._veil.visible), "the undiscovered land is covered")
	var lands: Array = win._names.filter(func(n): return not n.town)
	var towns: Array = win._names.filter(func(n): return n.town)
	_say(lands.size() == 7 and towns.size() >= 7, "%d lands' names, %d towns'" % [lands.size(), towns.size()])
	for n in win._names:
		print("  ", n.c.name, " ", n.at, " ", n.c.find_children("*", "Label", true, false).map(func(l): return l.get_meta("rich").get_parsed_text() if l.has_meta("rich") else l.text) if not n.c is Label else n.c.text)
	_say(win._names.all(func(n): return Rect2(0, 0, 4096, 4096).has_point(n.at)), "each on the sheet")
	_say(lands.all(func(n): return n.c.visible) and not towns.any(func(n): return n.c.visible), "from afar the lands'")
	var marks: Array = win.marks()
	_say(marks.size() == 2 and marks[0].kind == "waypoint" and marks[0].name == w0.name and marks[0].picture != null and marks[1].kind == "quest", "the waypoint that is his and the quest's place: %s" % [marks.map(func(k): return [k.kind, k.name, k.at])])

	# the wheel
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_WHEEL_UP
	e.pressed = true
	win._gui_input(e)
	win._gui_input(e)
	_say(win.step == 3, "two turns of the wheel, two steps nearer")
	for i in 200:
		win._process(0.05)
	_say(is_equal_approx(win._zoom, WorldMap.zoom(win.map, 3)) and towns.all(func(n): return n.c.visible) and not lands.any(func(n): return n.c.visible), "near by the towns': %.2f" % win._zoom)
	await _wait(func(): return win._jobs == 0)
	var mid = win._squares.get(Vector2i((win._middle / 64.0).floor()))
	_say(mid != null and mid.texture.get_width() >= 256, "the squares are sharper: %s" % [mid.texture.get_size() if mid != null else null])
	e.button_index = MOUSE_BUTTON_LEFT
	win._gui_input(e)
	var was: Vector2 = win._middle
	var d := InputEventMouseMotion.new()
	d.relative = Vector2(-100, 0)
	win._gui_input(d)
	_say(win._middle.x > was.x and is_equal_approx(win._middle.y, was.y), "it is dragged")
	# an area found while the map is shut goes uncovered before his eyes
	win.close()
	var more: int = m.veils.keys().filter(func(id): return id != fog0)[0]
	win.discover(more)
	win.open()
	_say(await _wait(func(): return win._veiled.size() == 2) and win._veil_from >= 0 and win._veil_open.get_data() == WorldMap.uncovered(st, m, [more, fog0], 1024).get_data(), "another veil is added to the first and fades")
	_say(await _wait(func(): return win._veil_from < 0, 10.0) and is_equal_approx(float(win._veil.material.get_shader_parameter("shown")), 1.0), "and is gone")
	win.close()

	# as the play scene has it: an area he comes into is told to the map, and where he walks is kept while it is shut
	var progress = load("res://viewer/player_progress.gd").new()
	progress.process_mode = Node.PROCESS_MODE_DISABLED
	progress.play = play
	progress.world_map = win
	add_child(progress)
	var w1: Dictionary = m.waypoints.filter(func(w): return m.veils.has(Renown.fog_of(st, int(w.level_area))) and not win.seen.has(Renown.fog_of(st, int(w.level_area))))[0]
	play.view.hero.position = Vector3(w1.at.x, w1.at.y, 0)
	progress._lift(int(w1.level_area))
	_say(await _wait(func(): return win.seen.size() == 3) and win.seen.has(Renown.fog_of(st, int(w1.level_area))), "an area he comes into: %s" % w1.name)
	play.view.hero.position.x += 50.0
	win._noted = -5000
	win._process(0.01)
	_say(win.last.at.distance_to(Vector2(w1.at.x + 50.0, w1.at.y)) < 0.01, "his place is kept while the map is shut")

	# a dungeon: the map of the last world that had one, he where he left it
	play.plan = {"world": 1}
	win.open()
	_say(await _wait(func(): return win.visible and not win._reading) and int(win.map.world) == SANCTUARY and win.marks().size() == 1, "from a world without one the last is shown, without the quest's place")
	var saved: Dictionary = win.to_save()
	var two := UiWorldMap.new()
	two.from_save(JSON.parse_string(JSON.stringify(saved)))
	_say(two.seen == win.seen and int(two.last.world) == SANCTUARY and two.last.at.distance_to(win.last.at) < 0.01, "the save: %s" % [saved])
	two.free()
	win.close()
