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
	var world_chunks := []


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


# A dungeon's floor of two tiles: shown in place of the land, which stands behind the key 2.
func _floors(st, win: UiWorldMap, play) -> void:
	win.close()
	var tiles := []
	for e in st.toc_entries(WorldMap.GROUP_TEXTURES):
		if String(e.name).begins_with("mmap_Protodun_") and tiles.size() < 2 and int(st.texture_image(int(e.id), 0, false).get("width", 0)) >= 16:      # (a few are a blank of 4 pixels)
			for c in st.toc_entries(33):
				if String(c.name) == String(e.name).trim_prefix("mmap_"):
					tiles.append({"scene": int(c.id), "position": Vector3(64.0 * tiles.size(), 0, 0)})
					break
	play.plan.world = 999999
	play.view.world_chunks = tiles
	play.view.hero.position = Vector3(64, 20, 0)
	win._floor.hud = preload("res://viewer/hud.gd").new()
	win.open()
	_say(win.on_floor and win._floor.visible and not win._waiting.visible, "  in a dungeon its floor is shown, of %d tiles" % tiles.size())
	_say(await _wait(func(): return win._floor.tiles.size() == 2), "  its tiles are read: %s" % str(win._floor.tiles.values().map(func(t): return [t[0].get_size(), t[1], t[2]])))
	var f = win._floor
	_say(f.on_screen(Vector2(64, 20)).distance_to(f.size * 0.5) < 0.01, "  he is in its middle")
	var turn: Vector2 = (f.on_screen(Vector2(74, 20)) - f.size * 0.5).normalized()
	var land: Vector2 = (WorldMap.place(win.map, Vector2(10, 0)) - win.map.center).normalized()
	_say(turn.distance_to(land) < 0.001, "  it is turned as the land's map: %s" % turn)
	_say(await _wait(func(): return win._plates.stands()), "  what stands over it is made")
	win._lay_plates()
	var p = win._plates
	_say(p.node("switchinglevels_zone_button").is_visible_in_tree() and p.node("switchinglevels_undiscovered").button_pressed == true, "  both maps are offered: %s" % str([p.node("switchinglevels_zone_button").text, p.node("switchinglevels_zone_button").get_global_rect()]))
	var wide: float = f.zoom
	f.wheel(-10)
	for i in 120:
		f.tick(0.05)
	_say(f.zoom < wide * 0.25, "  the wheel takes it away: %.1f to %.1f pixels a metre" % [wide, f.zoom])
	var e := InputEventKey.new()
	e.keycode = KEY_2
	e.pressed = true
	win._unhandled_input(e)
	_say(not win.on_floor and not f.visible and win._sheet.visible, "  the key 2: the land")
	e.keycode = KEY_1
	win._unhandled_input(e)
	_say(win.on_floor, "  the key 1: the floor")
	win.close()
	win._floor.hud.free()
	win._floor.hud = null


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
	var ms := []
	var m: Dictionary = WorldMap.read(st, SANCTUARY)
	ms.append(Time.get_ticks_msec() - from)
	for part in [["marks", func(): m.marks = WorldMap.read_marks(st, SANCTUARY)], ["pictures", func(): m.pictures = WorldMap.read_pictures(st, m.name)],
			["roads", func(): m.roads = WorldMap.read_roads(st, m)]]:
		from = Time.get_ticks_msec()
		part[1].call()
		ms.append(Time.get_ticks_msec() - from)
	_say(m.roads.size() == 47 and m.squares == Vector2i(64, 64) and m.pictures.size() == 4096, "the land's map read: its record %d ms, marks %d, squares %d, roads %d: %d squares, %d with other pictures, %d veils, %d roads" % (ms + [m.pictures.size(), m.secret.size(), m.veils.size(), m.roads.size()]))
	var ways: Array = m.marks.filter(func(k): return k.kind == "waypoint")
	var kinds := {}
	for k in m.marks:
		kinds[k.kind] = int(kinds.get(k.kind, 0)) + 1
	_say(ways.size() == 50 and int(kinds.get("portal", 0)) > 400 and int(kinds.get("altar", 0)) == 220 and int(kinds.get("camp", 0)) >= 18, "the marks: %s" % kinds)
	var doors: Array = m.marks.filter(func(k): return k.kind == "portal")
	var said := {}
	for k in doors:
		said[k.about] = int(said.get(k.about, 0)) + 1
	_say(said.has("Podziemie") and said.has("Piwnica") and doors.all(func(k): return k.icon != 0), "what the doors are called: %s" % said)
	_say(doors.filter(func(k): return k.name == "").size() < doors.size() / 10, "%d doors without the name of what is behind them" % doors.filter(func(k): return k.name == "").size())
	_say(m.labels.size() == 7 and m.veils.has(m.labels.values()[0]), "7 towns' names are under their veils: %s" % [m.labels])
	var fogs := {}
	for e in st.toc_entries(123):
		fogs[int(e.id)] = true
	_say(fogs.size() == 469 and m.veils.keys().all(func(f): return fogs.has(f)) and m.marks.all(func(k): return k.fog <= 0 or fogs.has(k.fog)), "every veil and every mark's is one of the %d records" % fogs.size())
	var whole := WorldMap.read_whole(st, m)
	_say(whole != null and whole.get_width() >= 400 and whole.get_pixel(whole.get_width() / 2, whole.get_width() / 2) != whole.get_pixel(2, 2), "the whole sheet as one picture: %s" % [whole.get_size() if whole != null else null])
	from = Time.get_ticks_msec()
	var net := WorldMap.Net.new()
	var all_on := {}
	for r in m.roads:
		all_on[int(r.if)] = true
	net.lay(m.roads, all_on)
	var laid := Time.get_ticks_msec() - from
	var two: Array = ways.filter(func(w): return w.name in ["Kiowosad", "Kerigar"])
	from = Time.get_ticks_msec()
	var path := net.way(WorldMap.place(m, Vector2(two[0].at.x, two[0].at.y)), WorldMap.place(m, Vector2(two[1].at.x, two[1].at.y)))
	var long := 0.0
	for i in range(1, path.size()):
		long += path[i].distance_to(path[i - 1])
	_say(path.size() > 100 and long > path[0].distance_to(path[-1]) and long < 4.0 * path[0].distance_to(path[-1]), "a way along the roads from %s to %s: %d points, %.0f of the sheet's pixels for %.0f straight; the net laid in %d ms, the way in %d" % [two[0].name, two[1].name, path.size(), long, path[0].distance_to(path[-1]), laid, Time.get_ticks_msec() - from])
	var gifts := WorldMap.read_gifts(st)
	_say(gifts.size() == 2 and gifts[1478527].fogs.size() == 33 and gifts[1931517].fogs.size() == 39 and gifts[1478527].waypoints.size() > 5, "what one has who begins with an expansion: %s" % [gifts.keys().map(func(q): return [q, gifts[q].fogs.size(), gifts[q].waypoints.size()])])
	_say(is_equal_approx(float(m.scale), WorldMap.SIDE / (64 * 96.0)), "the scale is the sheet's side over the squares' metres")
	var p := Vector2(-843.0, -731.0)
	_say(WorldMap.place_back(m, WorldMap.place(m, p)).distance_to(p) < 0.01, "there and back")
	# each waypoint lies in the veil of its own area (that is what the 45 degrees were measured by)
	var inside := 0
	var of := 0
	var masks := {}
	for w in ways:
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
	_say(ways.all(func(w): return w.name != "" and w.icon != 0), "every waypoint has a name and a picture")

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
	var steps: Array = range(m.steps.size()).map(func(i): return WorldMap.zoom(m, i))
	_say(is_equal_approx(steps[0], 0.7) and is_equal_approx(steps[-1], 8.0) and m.step == 1, "the steps of the zoom: %s" % [steps])

	var w0: Dictionary = ways.filter(func(w): return w.name == "Kiowosad")[0]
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
	var went := []
	win.travel.connect(func(k): went.append(k))
	from = Time.get_ticks_msec()
	win.open()
	_say(win.visible and win._waiting.visible, "the window is there at once, the map is read")
	_say(await _wait(func(): return not win._reading and not win._waiting.visible and win._sheet != null), "the map opens in the world he is in, after %d ms" % (Time.get_ticks_msec() - from))
	_say(await _wait(func(): return not win.map.roads.is_empty()) and win._whole.texture != null, "all of it is read after %d ms" % (Time.get_ticks_msec() - from))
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
	var at_kyo: Vector2 = WorldMap.place(win.map, Vector2(w0.at.x, w0.at.y))
	await _wait(func(): return win._veil_open != null)
	win._now_at = -100000
	var marks: Array = win.marks()
	var mine: Array = marks.filter(func(k): return k.kind == "waypoint" and k.at.distance_to(at_kyo) < 1.0)
	_say(mine.size() == 1 and mine[0].his and mine[0].name == "Kiowosad" and mine[0].picture != null, "the waypoint that is his: %s" % [mine])
	_say(marks.filter(func(k): return k.kind == "quest").size() == 1, "the quest's place")
	_say(marks.all(func(k): return k.kind != "portal"), "from afar no doors")
	_say(marks.size() < 20, "nothing of what lies under the other veils: %s" % [marks.map(func(k): return [k.kind, k.name])])
	_say(await _wait(func(): return win._way.size() > 1), "the way to the quest's place: %d points" % win._way.size())
	win.holds = func(_c): return true
	await _wait(func(): return not win._net_wanted)
	win._net = null
	win.pin = Vector2(two[1].at.x, two[1].at.y)
	win._now_at = -100000
	_say(await _wait(func(): return win._way.size() > 100) and win.marks().any(func(k): return k.kind == "pin" and k.picture != null), "a pin, and the way to it: %d points" % win._way.size())
	win.holds = func(_c): return false
	# a click on a waypoint asks, and yes goes there
	win._near = mine[0]
	win._clicked()
	_say(win._ask != null and "Kiowosad" in (win._ask.find_child("Words", true, false) as Label).text, "a click asks: %s" % (win._ask.find_child("Words", true, false) as Label).text)
	win._ask_no()
	_say(went.is_empty() and win._ask == null, "no: he stays")
	win._near = mine[0].duplicate()
	win._near.his = false
	win._clicked()
	_say(win._ask == null, "one that is not his does not ask")
	win.refused = func(): return "a fight"
	win._near = mine[0]
	win._clicked()
	_say(win._ask != null and win._ask.find_child("Yes", true, false) == null, "in a fight he is told so")
	win.refused = func(): return ""
	win._clicked()
	win._ask_yes()
	_say(went.size() == 1 and int(went[0].level_area) == int(w0.level_area) and went[0].place == w0.at and not win.visible, "yes: he goes")
	win.open()

	# the wheel
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_WHEEL_UP
	e.pressed = true
	win._gui_input(e)
	win._gui_input(e)
	_say(win.step == 3, "two turns of the wheel, two steps nearer")
	for i in 200:
		win._process(0.05)
	_say(is_equal_approx(win._zoom, WorldMap.zoom(win.map, 3)) and towns.all(func(n): return n.c.visible == (n.c.name == "text_kyovashad")) and not lands.any(func(n): return n.c.visible), "near by the towns', of those whose veil is lifted: %.2f" % win._zoom)
	win._now_at = -100000
	win.seen = {}
	for f in win.map.veils:
		win.seen[f] = true
	var near: Array = win.marks()
	var held := near.filter(func(k): return k.kind == "portal")
	_say(held.size() > 200 and held.all(func(k): return k.picture != null), "near by, with every veil lifted: %d doors, each with a picture; no condition holds" % held.size())
	_say(near.filter(func(k): return k.kind == "camp").all(func(k): return k.picture != null and not k.his), "the strongholds not won have their sign")
	win.seen = {fog0: true}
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
	var w1: Dictionary = ways.filter(func(w): return m.veils.has(Renown.fog_of(st, int(w.level_area))) and not win.seen.has(Renown.fog_of(st, int(w.level_area))))[0]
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
	_say(await _wait(func(): return win.visible and not win._reading) and int(win.map.world) == SANCTUARY and win.marks().all(func(k): return k.kind != "quest"), "from a world without one the last is shown, without the quest's place")
	var saved: Dictionary = win.to_save()
	var other := UiWorldMap.new()
	other.from_save(JSON.parse_string(JSON.stringify(saved)))
	_say(other.seen == win.seen and int(other.last.world) == SANCTUARY and other.last.at.distance_to(win.last.at) < 0.01 and other.pin.distance_to(win.pin) < 0.01, "the save: %s" % [saved])
	other.from_save({"seen": [1003892.0], "world": 69068.0, "at": [1.0, 2.0]})
	_say(other.seen == {1003892: true} and other.pin == null and other.people.is_empty(), "a save of before the pin")
	other.free()
	await _floors(st, win, play)
	for f in DirAccess.get_files_at(Game.cache_dir()):
		if f.begins_with("world_map_") and Game.game_dir == "":
			DirAccess.remove_absolute(Game.cache_dir().path_join(f))
	win.close()
