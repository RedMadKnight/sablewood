extends Control
# The map of the world: the game's dialog Map (4015), its template fullscreen_map_template, with what world_map.gd reads of the world.
# From the back: tile_background, the sheet's squares (static_map_art), the roads (road_layer), what lies over the undiscovered land
# (static_fog_layer), the lands' and towns' names (static_text), the waypoints the hero has, the quest's places, the hero (map_layer).
# Opened and shut by its key (rule panel.key_world_map), shut by Escape too; dragged by the mouse, the wheel goes from one step of the record's
# zoom to the next. Kept in the save ("world_map"): the veils he lifted, the last world with a map he was in and where.
#
# It is read by a thread of the pool (viewer/pool.gd) with a reader of its own, once the play scene has read what it needs first, or when it is opened:
# its record and the whole sheet as one picture (then it is seen), the marks, the squares' textures, the roads; each part is kept on the disk
# (Game.kept_as). The left button on a waypoint he has: the way there, once he says yes. The right one: a pin, or takes it away.
#
# From GlobalUIData: flMapZoomSpeed (HYPOTHESIS: how fast the zoom closes on its step, a part of the rest a second), flMapArrowSize,
#   flMapFogOfWarFadeDelay and ...FadeTime (an area discovered since the map was last open is uncovered before his eyes),
#   flMapMarkerTooltipDistance (how near the mouse a mark tells its name), flMapMarkerScaleBoost and ...ScaleZoomSpeed (HYPOTHESIS: the mark under the
#   mouse is so much larger, within so many seconds), tRoadProps and tPathProps (rgbaPathingMapColor, flPathingMapWidth), flPathFadeInTime,
#   tRegions (where the thing is to be looked for), tTerritoryRegion (HYPOTHESIS: the territory under the mouse, seen from afar: rgbaColor, flFadeInTime).
# What lies under a veil is not marked (fMinimapRespectsFoW is 1 on all of them). Marks of one kind at one place are one: the layers of a land repeat them.
# OURS: names and marks keep their size on the screen; the marks' sizes; the drawing of the hero's arrow; vendors, crafters and the rest of a town's
#   services are marked where he has seen them (no list of the game's says where they stand); a fight or a film forbids the way by a waypoint;
#   that a pin is set by the right button, and is gone when he is there.
# NOT DRAWN: events that do not run near him (no record says where they come: the server's), the pings (flMapMarkerPingSize,
#   flMapPingDuration, flMapMarkerMinimapPingDuration: the party's), the journal and the regions' tabs of the dialog.

const WorldMap = preload("res://viewer/world_map.gd")
const UiDialog = preload("res://viewer/ui_dialog.gd")
const Rules = preload("res://viewer/rules.gd")
const SaveGame = preload("res://viewer/save_game.gd")
const Pool = preload("res://viewer/pool.gd")
const GameText = preload("res://viewer/game_text.gd")
const FloorMap = preload("res://viewer/ui_floor_map.gd")
const Plates = preload("res://viewer/ui_map_plates.gd")
const DIALOG := 4015
const TEMPLATE := "fullscreen_map_template"
const SQUARE_MOST := 8            # the squares read in one job
const VEIL_SIDE := 1024           # OURS: the uncovered land's picture, a quarter of the sheet
const VEIL_SHADER := "shader_type canvas_item;
uniform sampler2D was : filter_linear;
uniform sampler2D now : filter_linear;
uniform float shown = 1.0;
uniform bool plain = false;
void fragment() {
	vec4 c = plain ? COLOR : texture(TEXTURE, UV);
	COLOR = vec4(c.rgb, c.a * (1.0 - mix(texture(was, UV).r, texture(now, UV).r, shown)));
}"

const MADE_BY := ["world_map.gd", "place_facts.gd"]     # (what is kept is made anew when one of them is changed)
const LANDS := "text_zone"

## The hero wants to go to this waypoint.
signal travel(mark: Dictionary)

var storage
var ui
var play = null
var hud = null
var holds := func(_condition: int) -> bool: return true
var knows := func(_level_area: int) -> bool: return false     # whether a waypoint is his
var used := func(_mark: Dictionary) -> bool: return false       # whether an altar was used
var won := func(_quests: Array) -> bool: return false           # whether a stronghold is his
var events := func() -> Array: return []                        # the small quests that run: [{at, name, regions}]
var refused := func() -> String: return ""                      # why he may not travel now

var map := {}              # world_map.gd read
var seen := {}             # fog of war -> true
var last := {"world": -1, "at": Vector2.ZERO}
var _mapped := -2          # the last world he was in that has a map
var _noted := 0            # ms
var step := 0
var _zoom := 1.0           # the screen's pixels for one of the sheet's, without the window's own size
var _middle := Vector2.ZERO     # the sheet's place in the window's middle
var pin = null             # Vector2 of the world last.world, or null
var people := {}           # "world:x:y" -> [world, x, y, actor]: services he has seen
var given := false         # a hero of an expansion has what the game gives him (world_map.gd read_gifts)
var _queue := []           # [work, done]
var _task := -1
var _out := []
var _done := Callable()
var _reader = null
var _now := []             # the marks as they stand, see marks()
var _now_at := -100000
var _net = null            # world_map.gd Net
var _net_wanted := false
var _way := PackedVector2Array()
var _way_of := []
var _way_from := 0
var _near := {}            # the mark under the mouse
var _grown := {}           # mark's key -> how much of its boost it has
var _territory := {}
var _territory_from := 0
var _pressed := Vector2.INF
var _ask: Control
var _ask_mark := {}
var _looked := 0
var _whole: TextureRect
var _over: Control         # regions and the way, under the names
var _t0 := 0
var _reading := false
var _waiting: Control      # what stands there while the map is read
var _dlg: UiDialog
var _back: Control
var _sheet: Control
var _art: Control
var _roads: Control
var _veil: TextureRect
var _marks: Control
var _plates: Plates        # the title, the legend, the filter (ui_map_plates.gd)
var _floor: FloorMap       # the map of a dungeon's floor (ui_floor_map.gd)
var on_floor := false      # that one is shown
var _plates_asked := false
var renown = null          # renown.gd
var _filter := {}          # the rows of the filter he turned off, kept in the save
var _names := []           # {c, at (the sheet's place), town}
var _squares := {}         # Vector2i -> {rect, level, picture}
var _asked := {}           # Vector2i -> the level asked for
var _jobs := 0             # squares on the way
var _veiled := []          # what the uncovered picture stands for
var _veil_open: Image = null    # that picture
var _veil_busy := false
var _veil_from := -1       # ms: when the newly uncovered began to show
var _drag := false
var _pictures := {}        # handle -> Texture2D or false


func setup(p_storage, p_ui, p_play) -> void:
	storage = p_storage
	ui = p_ui
	play = p_play
	hud = play.hud if play != null else null
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_waiting = ColorRect.new()
	_waiting.color = Color8(107, 101, 84)
	_waiting.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_waiting.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var l := Label.new()
	l.text = Rules.text("world_map.reading", "Wczytywanie mapy…")
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 28)
	l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_waiting.add_child(l)
	_waiting.visible = false
	add_child(_waiting)
	_floor = FloorMap.new()
	_floor.setup(storage, play, hud)
	_floor.picture = _picture
	_floor.visible = false
	_floor.draw.connect(func():
		var h := _here()
		if not h.is_empty():
			_draw_arrow(_floor.on_screen(h.at), float(UiDialog.ui_globals(storage).get("flMapArrowSize", 30.0)) * _unit(), _floor, {"world": h.world, "center": Vector2.ZERO, "scale": 1.0}))
	add_child(_floor)
	_floor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_plates = Plates.new()
	_plates.switched.connect(show_floor)
	_plates.off = _filter
	_plates.renown = renown
	add_child(_plates)
	_plates.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_plates.setup(storage, ui)
	_plates.filtered.connect(func():
		_now_at = -100000
		_marks.queue_redraw())
	SaveGame.attach("world_map", self)


func to_save() -> Dictionary:
	return {"seen": seen.keys(), "world": last.world, "at": [last.at.x, last.at.y], "pin": [pin.x, pin.y] if pin != null else [], "people": people.values(), "given": given, "filter": _filter.keys()}


# (a save of before the pin and the people has neither)
func from_save(d: Dictionary) -> void:
	seen = {}
	for id in d.get("seen", []):
		seen[int(id)] = true
	last = {"world": int(d.get("world", -1)), "at": _two(d.get("at"), Vector2.ZERO)}
	pin = _two(d.get("pin"), null)
	people = {}
	for p in (d.get("people") if d.get("people") is Array else []):
		if p is Array and p.size() == 4:
			_meet(int(p[0]), Vector2(p[1], p[2]), int(p[3]))
	given = bool(d.get("given", false))
	_filter.clear()
	for r in (d.get("filter") if d.get("filter") is Array else []):
		_filter[String(r)] = true


static func _two(v, otherwise):
	return Vector2(v[0], v[1]) if v is Array and v.size() == 2 else otherwise


func _meet(world: int, at: Vector2, actor: int) -> void:
	people["%d:%d:%d" % [world, roundi(at.x / 4.0), roundi(at.y / 4.0)]] = [world, snappedf(at.x, 0.1), snappedf(at.y, 0.1), actor]


## The hero came into an area with this veil.
func discover(fog: int) -> void:
	if fog > 0 and not _here().is_empty():      # (a world whose areas have veils has a map: his place in it is kept)
		_mapped = int(_here().world)
		_he_is(_here())
	if fog > 0 and not seen.has(fog):
		seen[fog] = true
		print("world map: the veil %d is lifted, %d now" % [fog, seen.size()])


func _he_is(here: Dictionary) -> void:
	if int(here.world) != int(last.world):
		pin = null      # (it was of the other land)
	last = here


func is_open() -> bool:
	return visible


func close() -> void:
	visible = false
	_drag = false
	_ask_no()


# The world he is in now, and where in it.
func _here() -> Dictionary:
	var hero = play.view.get("hero") if play != null and play.get("view") != null and is_instance_valid(play.view) else null
	return {"world": int(play.plan.get("world", -1)), "at": Vector2(hero.position.x, hero.position.y)} if hero is Node3D else {}


# ---- the reading ----

# The pool's thread does `work(reader)`, one after another; `done(what it gave)` on the main thread.
func _job(work: Callable, done: Callable) -> void:
	_queue.append([work, done])


func _jobs_go() -> void:
	if _task >= 0:
		if not Pool.ended(_task):
			return
		Pool.take(_task)
		_task = -1
		var f := _done
		_done = Callable()
		f.call(_out[0])
	if _task < 0 and not _queue.is_empty():
		if _reader == null:
			_reader = storage.beside() if storage.has_method("beside") else null
			if _reader == null:
				_reader = storage
		var j: Array = _queue.pop_front()
		_done = j[1]
		_out = [null]
		var out := _out
		var st = _reader
		var work: Callable = j[0]
		_task = Pool.add(func(): out[0] = work.call(st), "the map of the world")


# One part of world `world`'s map, kept on the disk.
func _kept(part: String, world: int, make: Callable):
	return Game.kept_as("world_map_%d_%s" % [world, part], Game.code_mark(MADE_BY), make)


## Opens the map of the world he is in; of a world without one (a dungeon), of the last that had one, where he left it.
func open() -> void:
	visible = true
	_ask_plates()
	var here := int(_here().get("world", -1))
	show_floor(_has_floor())
	if on_floor:
		var work := _floor.begin(here)
		if not work.is_empty():      # (before the land's pictures, which are not looked at now)
			_queue.push_front(work)
	if _reading:      # (opened again while it is read)
		_waiting.visible = not on_floor
		return
	if not _stands():
		_waiting.visible = not on_floor
		_waiting.move_to_front()
		_read()
		return
	_open_at()


# Whether the place he is in has no map of its own but scenes to make one of: known by the map read for it, else (HYPOTHESIS) by the world he
# was in last with a map (areas with veils).
func _has_floor() -> bool:
	var here := int(_here().get("world", -1))
	return here > 0 and here != int(map.get("world", -1)) and here != _mapped and not _floor.scenes().is_empty()


## The floor's map, or the land's.
func show_floor(on: bool) -> void:
	on_floor = on
	_floor.visible = on
	if not on and visible and _reading:
		_waiting.visible = true
	if on:
		_ask_no()
		_waiting.visible = false
		_near = {}
	if visible:
		_lay_plates()


func _ask_plates() -> void:
	if _plates_asked:
		return
	_plates_asked = true
	Game.run_soon(self, _plates.make, func(made):
		if made is Dictionary:
			_plates.take(made)
			if visible and (on_floor or not _reading):
				_lay_plates())


# The name of where he is, as it stands over the minimap.
func _floor_name() -> String:
	var l = hud.minimap.nodes.get("area_name") if hud != null and is_instance_valid(hud) and hud.get("minimap") != null else null
	return String(l.text) if l is Label else ""


## Reads the map before he asks for it.
func read_ahead() -> void:
	if not _reading and not _stands() and not _here().is_empty():
		_read()


func _stands() -> bool:
	var want := int(_here().get("world", -1))
	return not map.is_empty() and (int(map.world) == want or int(map.get("instead", -1)) == want)


func _read() -> void:
	_reading = true
	_t0 = Time.get_ticks_msec()
	var want := int(_here().get("world", -1))
	var other := int(last.world)
	var have := int(map.get("world", -1))
	var tongue := String(Game.locale)
	_job(func(st):
			var got: Dictionary = _kept("base_" + tongue, want, func(): return WorldMap.read(st, want))
			if got.is_empty() and other > 0 and other != want:
				got = _kept("base_" + tongue, other, func(): return WorldMap.read(st, other)) if other != have else {"kept": true}
				got["instead"] = want
			return [got, WorldMap.read_whole(st, got) if got.has("world") else null], func(r):
		var got: Dictionary = r[0]
		_reading = false
		_waiting.visible = false
		if got.has("kept"):
			map["instead"] = want
		elif not got.has("world"):
			print("world map: the world %d has none" % want)
			map = {}
			if not on_floor:
				close()
			return
		else:
			take(got, r[1])
			_read_more(got, tongue)
		if on_floor and not _has_floor():      # (the world has a map after all)
			show_floor(false)
		if visible and not map.is_empty():
			_open_at())


func _read_more(got: Dictionary, tongue: String) -> void:
	var world := int(got.world)
	_job(func(st): return _kept("marks_" + tongue, world, func(): return WorldMap.read_marks(st, world)), func(r):
		got.marks = r
		_now_at = -100000)
	_job(func(st): return _kept("squares", world, func(): return WorldMap.read_pictures(st, String(got.name))), func(r):
		got.pictures = r
		if is_same(got, map):
			_ask_squares())
	_job(func(st): return _kept("roads", world, func(): return WorldMap.read_roads(st, got)), func(r):
		got.roads = r
		print("world map: %d marks, %d roads, all read %d ms after the map was asked for" % [got.marks.size(), got.roads.size(), Time.get_ticks_msec() - _t0])
		if is_same(got, map):
			_net = null
			_roads.queue_redraw())


## The map as read stands in the window.
func take(got: Dictionary, whole: Image = null) -> void:
	map = got
	step = clampi(int(map.step), 0, maxi(0, map.steps.size() - 1))
	_zoom = WorldMap.zoom(map, step)
	_veiled = []
	_veil_open = null
	_veil_from = -1
	_now = []
	_now_at = -100000
	_net = null
	_way = PackedVector2Array()
	_way_of = []
	_near = {}
	_territory = {}
	_build()
	_ask_plates()
	if whole != null:
		_whole.texture = ImageTexture.create_from_image(whole)


func _open_at() -> void:
	_note()
	_middle = WorldMap.place(map, last.at) if int(last.world) == int(map.world) else map.center
	visible = true
	_net = null      # (a road may have been opened since)
	_way_of = []
	_roads.queue_redraw()
	_lay_plates()
	_lay()
	_uncover()


# What stands over it, from when the worker has made it.
func _lay_plates() -> void:
	if not _plates.stands():
		return
	_plates.size = size
	_plates.level(String(map.get("title", "")), _floor_name() if _has_floor() else "", on_floor)
	_plates.legend(false, false, on_floor)
	_plates.again()
	_plates.lay()
	_title()


# The title: what lies under the mouse; where he stands while the mouse is not in the window.
func _title() -> void:
	if not _plates.stands():
		return
	if on_floor:
		_plates.title(_floor_name(), "")
		return
	if map.is_empty():
		return
	var mouse := get_local_mouse_position()
	var at := on_sheet(mouse) if Rect2(Vector2.ZERO, size).has_point(mouse) else WorldMap.place(map, last.at)
	var t := WorldMap.territory(map, at)
	if t.is_empty():
		_plates.title(String(map.get("title", "")), "")
	else:
		_plates.title(String(t.get("land", "")), String(t.name) if _open_land(at) else _map_text("Unknown", "Nieodkryte"))


# Whether the veil is off this place of the sheet.
func _open_land(at: Vector2) -> bool:
	if _veil_open == null:
		return false
	var p := Vector2i(at * (VEIL_SIDE / WorldMap.SIDE))
	return Rect2i(0, 0, VEIL_SIDE, VEIL_SIDE).has_point(p) and _veil_open.get_pixelv(p).r > 0.5


# Where he is, when the world he is in is the map's.
func _note() -> void:
	var here := _here()
	if not here.is_empty() and not map.is_empty() and int(here.world) == int(map.world):
		_he_is(here)


func _build() -> void:
	for c in get_children():      # (out at once: their draw signals would still draw, on the new ones)
		if not (c in [_waiting, _plates, _floor]):
			remove_child(c)
			c.queue_free()
	_names.clear()
	_squares.clear()
	_asked.clear()
	_dlg = UiDialog.new(storage, ui)
	_dlg.linked = true
	_dlg.templates_by_hash = true
	_dlg.dialog = _dlg._dialog_of(DIALOG)
	_dlg.dialog_id = DIALOG
	var whole := {}
	for t in _dlg.dialog.get("templates", []):
		if String(t.name) == TEMPLATE:
			whole = t
	var back := _control(whole, "tile_background")
	_back = _dlg._make(back, {}) if not back.is_empty() else Control.new()
	_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_back)
	_back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sheet = Control.new()
	_sheet.size = Vector2(WorldMap.SIDE, WorldMap.SIDE)
	_sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_sheet)
	_whole = TextureRect.new()
	_whole.size = _sheet.size
	_whole.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_whole.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sheet.add_child(_whole)
	_art = Control.new()
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sheet.add_child(_art)
	_roads = Control.new()
	_roads.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_roads.draw.connect(_draw_roads)
	_sheet.add_child(_roads)
	_veil = TextureRect.new()
	_veil.size = _sheet.size
	_veil.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = VEIL_SHADER
	_veil.material = ShaderMaterial.new()
	_veil.material.shader = sh
	_veil.visible = false
	_sheet.add_child(_veil)
	_over = Control.new()
	_over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_over.draw.connect(_draw_over)
	_sheet.add_child(_over)
	_build_names(_control(whole, "text_" + String(map.name)))
	_marks = Control.new()
	_marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_marks.draw.connect(_draw_marks)
	add_child(_marks)
	_floor.move_to_front()
	_plates.move_to_front()


# A control of the dialog by its name, as the reader gives it; {} for none.
static func _control(of: Dictionary, name: String) -> Dictionary:
	if String(of.get("name", "")) == name:
		return of
	for c in of.get("children", []):
		var got := _control(c, name)
		if not got.is_empty():
			return got
	return {}


# The names the dialog writes on the sheet: the lands' (text_zone, with their signs) and the towns' (text_interior). Each is laid in the
# sheet by its record, and its middle there is where it stands at every zoom.
func _build_names(of: Dictionary) -> void:
	if of.is_empty():
		return
	var room := _dlg._make(of, {})
	room.visible = true
	add_child(room)
	_dlg._place(room, {}, Vector2(WorldMap.SIDE, WorldMap.SIDE))
	for group in room.get_children():
		if not (group is Control):
			continue
		for c in group.get_children():
			if not (c is Control) or not c.visible:
				continue
			var box := Rect2()
			for l in [c] + c.find_children("*", "Control", true, false):
				if not (l is Label and String(l.text) != "" or l.name == "LabelIcon"):
					continue
				var r := Rect2(_in(l, room), l.size)
				if l is Label:      # (the words alone, not the room they have)
					var words := _dlg.label_size(l, l.size.x)
					var free: float = l.size.x - words.x
					r = Rect2(r.position + Vector2({HORIZONTAL_ALIGNMENT_CENTER: free * 0.5, HORIZONTAL_ALIGNMENT_RIGHT: free}.get(l.horizontal_alignment, 0.0), 0), Vector2(words.x, l.size.y))
				box = r if box.size == Vector2.ZERO else box.merge(r)
			if box.size != Vector2.ZERO:
				_names.append({"c": c, "at": box.get_center(), "off": box.get_center() - _in(c, room), "town": String(group.name) != LANDS, "fog": int(map.labels.get(String(c.name), -1))})
	for n in _names:
		n.c.get_parent().remove_child(n.c)
		add_child(n.c)
	room.queue_free()


static func _in(c: Control, room: Control) -> Vector2:
	var at := Vector2.ZERO
	while c != room and c != null:
		at += c.position
		c = c.get_parent() as Control
	return at


func _unit() -> float:
	return size.y / UiDialog.DESIGN.y


## The sheet's place on the screen, and back.
func on_screen(s: Vector2) -> Vector2:
	return size * 0.5 + (s - _middle) * _zoom * _unit()


func on_sheet(p: Vector2) -> Vector2:
	return _middle + (p - size * 0.5) / (_zoom * _unit())


func _lay() -> void:
	if map.is_empty() or _sheet == null or size.y <= 0.0:
		return
	_middle = _middle.clamp(Vector2.ZERO, Vector2(WorldMap.SIDE, WorldMap.SIDE))
	_sheet.scale = Vector2.ONE * _zoom * _unit()
	_sheet.position = on_screen(Vector2.ZERO)
	var lands := WorldMap.part(map, step) < float(map.towns_from)
	for n in _names:
		n.c.visible = bool(n.town) != lands and (int(n.fog) <= 0 or seen.has(int(n.fog)))
		n.c.scale = Vector2.ONE * _unit()
		n.c.position = on_screen(n.at) - n.off * _unit()
	_marks.queue_redraw()
	_ask_squares()


# The squares in the window, each at the size it is seen at, the nearest to the middle first.
func _ask_squares() -> void:
	if _jobs > 0 or not visible or map.pictures.is_empty():
		return
	var one := Vector2(WorldMap.SIDE, WorldMap.SIDE) / Vector2(map.squares)
	var lo := Vector2i((on_sheet(Vector2.ZERO) / one).floor()).clamp(Vector2i.ZERO, map.squares - Vector2i.ONE)
	var hi := Vector2i((on_sheet(size) / one).floor()).clamp(Vector2i.ZERO, map.squares - Vector2i.ONE)
	var px := one.x * _zoom * _unit()
	var wanted := []
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var at := Vector2i(x, y)
			var id := WorldMap.picture(map, at, holds)
			if id > 0 and (float(_asked.get(at, [-1, 0.0])[1]) < px or int(_asked[at][0]) != id):
				wanted.append([at, id, px])
	if wanted.is_empty():
		return
	var mid := _middle / one - Vector2(0.5, 0.5)
	wanted.sort_custom(func(a, b): return (Vector2(a[0]) - mid).length_squared() < (Vector2(b[0]) - mid).length_squared())
	wanted = wanted.slice(0, SQUARE_MOST)
	_jobs += 1
	var of: int = map.world
	_job(func(st): return wanted.map(func(w): return [w[0], w[1], w[2], _read_square(st, w[1], w[2])]), func(got):
		_jobs -= 1
		if map.is_empty() or int(map.world) != of:
			return
		for g in (got if got is Array else []):
			# (what is as sharp as its picture can be is not asked for again)
			_asked[g[0]] = [g[1], INF if g[3] == null or g[3][1] else g[2]]
			if g[3] != null:
				_put_square(g[0], g[3][0])
		_ask_squares())


# [the picture, whether it is the sharpest there is], `px` wide at least where it can be.
static func _read_square(st, id: int, px: float):
	var level := 3
	var d: Dictionary = st.texture_image(id, level, false)
	if d.is_empty():
		level = 0
		d = st.texture_image(id, 0, false)
	if d.is_empty():
		return null
	while int(d.level) > 0 and float(d.width) < px:
		var finer: Dictionary = st.texture_image(id, int(d.level) - 1, false)
		if finer.is_empty() or int(finer.width) <= int(d.width):
			break
		d = finer
	return [Image.create_from_data(int(d.width), int(d.height), false, Image.FORMAT_RGBA8, d.rgba), int(d.level) == 0]


func _put_square(at: Vector2i, img: Image) -> void:
	var t: TextureRect = _squares.get(at)
	if t == null:
		t = TextureRect.new()
		var one := Vector2(WorldMap.SIDE, WorldMap.SIDE) / Vector2(map.squares)
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.position = Vector2(at) * one
		t.size = one
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_art.add_child(t)
		_squares[at] = t
	t.texture = ImageTexture.create_from_image(img)


# The undiscovered land's cover. What was discovered since it was last made goes away before his eyes.
func _uncover() -> void:
	var now: Array = seen.keys().filter(func(id): return map.veils.has(id))
	now.sort()
	if _veil_busy or _veil.visible and now == _veiled:
		return
	_veil_busy = true
	var first := not _veil.visible
	var of := map
	var had := _veil_open
	var more := now.filter(func(id): return not (id in _veiled))
	_job(func(st):
			var cover = null
			if first and int(of.overlay) > 0:
				var d: Dictionary = st.texture_image(int(of.overlay), 0, false)
				cover = Image.create_from_data(int(d.width), int(d.height), false, Image.FORMAT_RGBA8, d.rgba) if not d.is_empty() else null
			return [WorldMap.uncovered(st, of, more, VEIL_SIDE, had), cover], func(got):
		_veil_busy = false
		if not is_same(of, map) or not (got is Array):
			return
		var m: ShaderMaterial = _veil.material
		var tex := ImageTexture.create_from_image(got[0])
		if first:
			# HYPOTHESIS: a world that names no cover has the background's own colour over it
			m.set_shader_parameter("plain", got[1] == null)
			_veil.texture = ImageTexture.create_from_image(got[1] if got[1] != null else Image.create(1, 1, false, Image.FORMAT_RGBA8))
			_veil.modulate = Color.WHITE if got[1] != null else _plain_cover()
		m.set_shader_parameter("was", tex if first else m.get_shader_parameter("now"))
		m.set_shader_parameter("now", tex)
		m.set_shader_parameter("shown", 1.0 if first else 0.0)
		_veil_from = -1 if first else Time.get_ticks_msec()
		_veil.visible = true
		_veil_open = got[0]
		_veiled = now
		_now_at = -100000)


func _plain_cover() -> Color:
	var c: Array = (_back.get_meta("ui_style", {}) as Dictionary).get("colors", {}).get("rgbaTint", []) if _back.has_meta("ui_style") else []
	return Color8(int(c[0]), int(c[1]), int(c[2])) if c.size() >= 3 else Color8(107, 101, 84)


func _process(dt: float) -> void:
	if not visible and Time.get_ticks_msec() - _noted >= 1000:
		_noted = Time.get_ticks_msec()
		var here := _here()
		if int(here.get("world", -1)) == _mapped:
			_he_is(here)
	_jobs_go()
	_look_round()
	if visible and on_floor:
		_floor.tick(dt)
		_title()
		return
	if not visible or _reading or map.is_empty():
		return
	_note()
	_look_at_mouse(dt)
	_title()
	_plates.legend(String(_near.get("kind", "")) == "waypoint" and bool(_near.get("his", false)), String(_near.get("kind", "")) == "pin")
	_find_way()
	var g := UiDialog.ui_globals(storage)
	if _veil_from >= 0:
		var t := (Time.get_ticks_msec() - _veil_from) / 1000.0 - float(g.get("flMapFogOfWarFadeDelay", 0.4))
		var part := clampf(t / maxf(0.01, float(g.get("flMapFogOfWarFadeTime", 2.0))), 0.0, 1.0)
		_veil.material.set_shader_parameter("shown", part)
		if part >= 1.0:
			_veil_from = -1
			_uncover()
	var to := WorldMap.zoom(map, step)
	if not is_equal_approx(_zoom, to):
		var mouse := get_local_mouse_position()
		var under := on_sheet(mouse)
		_zoom = lerpf(_zoom, to, 1.0 - exp(-float(g.get("flMapZoomSpeed", 11.0)) * dt))
		if absf(_zoom - to) < 0.002:
			_zoom = to
		_middle += under - on_sheet(mouse)      # what is under the mouse stays there
		_lay()
	_marks.queue_redraw()


# The services round him, a few times a minute: where the map marks them from now on.
func _look_round() -> void:
	if Time.get_ticks_msec() - _looked < 2000 or play == null or play.get("vendors") == null or _here().is_empty():
		return
	_looked = Time.get_ticks_msec()
	var here := _here()
	if pin != null and int(here.world) == int(last.world) and here.at.distance_to(pin) < Rules.num("world_map.pin_reach", 8.0):
		pin = null
	var amb = play.view.hero.get("ambient")
	if amb == null or not is_instance_valid(amb) or int(here.world) != _mapped:
		return
	for a in amb.speakers_near(play.view.hero.position, Rules.num("world_map.seen_within", 40.0)):
		var actor := int(a.get("actor", -1))
		if is_instance_valid(a.get("node")) and (a.node as Node3D).visible and play.vendors.knows(actor) and play.vendors.category(actor) != "":
			_meet(int(here.world), Vector2(a.node.position.x, a.node.position.y), actor)


func _look_at_mouse(dt: float) -> void:
	var g := UiDialog.ui_globals(storage)
	var mouse := get_local_mouse_position()
	var k := _unit()
	_near = {}
	for m in marks():
		var far := on_screen(m.at).distance_to(mouse)
		if far < maxf(float(g.get("flMapMarkerTooltipDistance", 20.0)), m.px * 0.5) * k and (_near.is_empty() or far < float(_near.far)):
			_near = m.duplicate()
			_near["far"] = far
	var quick := dt / maxf(0.01, float(g.get("flMapMarkerScaleZoomSpeed", 0.2)))
	if not _near.is_empty() and not _grown.has(_near.key):
		_grown[_near.key] = 0.0
	for key in _grown.keys():
		_grown[key] = move_toward(float(_grown[key]), 1.0 if key == _near.get("key") else 0.0, quick)
		if float(_grown[key]) <= 0.0 and key != _near.get("key"):
			_grown.erase(key)
	var under := {}
	if _near.is_empty() and WorldMap.part(map, step) < float(map.towns_from):
		under = WorldMap.territory(map, on_sheet(mouse))
	if not is_same(under, _territory) and (under.is_empty() != _territory.is_empty() or under.get("territory") != _territory.get("territory")):
		_territory = under
		_territory_from = Time.get_ticks_msec()
	_over.queue_redraw()


# The way to the pin, or to the quest's place nearest to him.
func _find_way() -> void:
	var here := _here()
	if int(here.get("world", -2)) != int(map.world) or map.roads.is_empty():
		_way = PackedVector2Array()
		_way_of = []
		return
	var from: Vector2 = WorldMap.place(map, here.at)
	var to = WorldMap.place(map, pin) if pin != null else null
	if to == null:
		for m in marks():
			if m.kind == "quest" and (to == null or from.distance_to(m.at) < from.distance_to(to)):
				to = m.at
	if to == null:
		_way = PackedVector2Array()
		_way_of = []
		return
	if not _way_of.is_empty() and from.distance_to(_way_of[0]) < 4.0 and to.distance_to(_way_of[1]) < 1.0:
		return
	if _net_wanted:
		return
	_net_wanted = true
	var of := map
	var net = _net
	var roads: Array = map.roads
	var on := {}
	for r in roads:
		if int(r.if) > 0:
			on[int(r.if)] = bool(holds.call(int(r.if)))
	_job(func(_st):
			if net == null:
				net = WorldMap.Net.new()
				net.lay(roads, on)
			return [net, net.way(from, to)], func(r):
		_net_wanted = false
		if not is_same(of, map):
			return
		_net = r[0]
		if _way_of.is_empty() or (_way_of[1] as Vector2).distance_to(to) > 1.0:
			_way_from = Time.get_ticks_msec()
		_way = r[1]
		_way_of = [from, to])


func _gui_input(e: InputEvent) -> void:
	accept_event()
	if on_floor:
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
			_drag = e.pressed
		elif e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_floor.wheel(1 if e.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
		elif e is InputEventMouseMotion and _drag:
			_floor.dragged(e.relative)
		return
	if map.is_empty() or _reading:
		return
	if e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_LEFT:
			_drag = e.pressed
			if e.pressed:
				_pressed = e.position
			elif _pressed != Vector2.INF and _pressed.distance_to(e.position) < Rules.num("world_map.click_within", 6.0):
				_clicked()
		elif e.pressed and e.button_index == MOUSE_BUTTON_RIGHT:
			_pin_at(on_sheet(e.position))
		elif e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			step = clampi(step + (1 if e.button_index == MOUSE_BUTTON_WHEEL_UP else -1), 0, map.steps.size() - 1)
			_now_at = -100000
			_lay()
	elif e is InputEventMouseMotion and _drag:
		_middle -= e.relative / (_zoom * _unit())
		_lay()


func _clicked() -> void:
	_ask_no()
	if String(_near.get("kind", "")) == "waypoint" and bool(_near.get("his", false)):
		_ask_mark = _near
		_ask_yes_or_no(GameText.plain(_map_text("Waypoint_TravelConfirmation", "{s1}?").replace("{s1}", String(_near.name))))


func _pin_at(s: Vector2) -> void:
	if _here().is_empty() or int(_here().world) != int(map.world):
		return
	pin = null if String(_near.get("kind", "")) == "pin" else WorldMap.place_back(map, s)
	_now_at = -100000
	_way_of = []


func _map_text(key: String, otherwise: String) -> String:
	var t := String(storage.text(WorldMap.LIST_MAP, key)) if not Game.busy else ""
	return t if t != "" else otherwise


# OURS: the window of the question (its words are the game's).
func _ask_yes_or_no(words: String) -> void:
	var box := PanelContainer.new()
	var col := VBoxContainer.new()
	var l := Label.new()
	l.name = "Words"
	l.text = words
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", maxi(12, int(24 * _unit())))
	col.add_child(l)
	var why := String(refused.call())
	if why != "":
		l.text = why
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	for b in ([["Yes", Rules.text("world_map.yes", "Tak"), _ask_yes]] if why == "" else []) + [["No", Rules.text("world_map.no", "Nie") if why == "" else "OK", _ask_no]]:
		var n := Button.new()
		n.name = b[0]
		n.text = b[1]
		n.custom_minimum_size = Vector2(120, 40) * _unit()
		n.pressed.connect(b[2])
		row.add_child(n)
	col.add_child(row)
	box.add_child(col)
	add_child(box)
	box.size = box.get_combined_minimum_size()
	box.position = (size - box.size) * 0.5
	_ask = box


func _ask_yes() -> void:
	var m := _ask_mark
	_ask_no()
	if String(refused.call()) == "":
		close()
		travel.emit(m)


func _ask_no() -> void:
	_ask_mark = {}
	if _ask != null:
		_ask.queue_free()
		_ask = null


func _unhandled_input(e: InputEvent) -> void:
	if visible and e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_F and not on_floor and _plates.stands() and not _reading:
		_plates.open_filter(not _plates.filter_open())
		get_viewport().set_input_as_handled()
	elif visible and e is InputEventKey and e.pressed and not e.echo and e.keycode in [KEY_1, KEY_2] and _has_floor() and (e.keycode == KEY_1 or not map.is_empty() or _reading):
		show_floor(e.keycode == KEY_1)      # (the keys the dialog writes beside the two: switchinglevels_pathing_kbmkey, ..._world_kbmkey)
		get_viewport().set_input_as_handled()
	elif visible and e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
		if _ask != null:
			_ask_no()
		elif _plates.filter_open():
			_plates.open_filter(false)
		else:
			close()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and visible:
		if _plates != null and _plates.stands():
			_plates.lay()
		_lay()


func _draw_roads() -> void:
	var looks: Array = UiDialog.ui_globals(storage).get("tRoadProps", [])
	for r in map.get("roads", []):
		if int(r.type) >= looks.size() or int(r.if) > 0 and not bool(holds.call(int(r.if))):
			continue
		var c: Array = looks[int(r.type)].rgbaPathingMapColor
		if int(c[3]) > 0:
			_roads.draw_multiline(r.line, Color8(int(c[0]), int(c[1]), int(c[2]), int(c[3])), float(looks[int(r.type)].flPathingMapWidth))


func _picture(handle: int) -> Texture2D:
	if not _pictures.has(handle):
		if Game.busy:
			return null
		var t := _dlg.image(handle)
		_pictures[handle] = t if t != null else false
	return _pictures[handle] if _pictures[handle] is Texture2D else null


const UNDER := 2.0      # the sheet's pixels: marks of one kind nearer than this are one

func _lifted(m: Dictionary) -> bool:
	if int(m.fog) > 0 and map.veils.has(int(m.fog)):
		return seen.has(int(m.fog))
	return _open_land(WorldMap.place(map, Vector2(m.at.x, m.at.y)))      # (no veil is named: by what is uncovered there)


## What stands on the map now: [{key, kind, at (the sheet's place), picture, px, name, about, his}]; the hero's arrow apart. Looked up once a second.
func marks() -> Array:
	if Time.get_ticks_msec() - _now_at < 1000:
		return _now
	_now_at = Time.get_ticks_msec()
	var out := []
	var zoomed := WorldMap.part(map, step)
	var px := Rules.num("world_map.mark_px", 40.0)
	var there := {}
	for m in map.get("marks", []):
		if not _plates.shows(String(m.kind)) or zoomed + 0.0001 < float(map.classes.get(int(m.class), 0.0)):
			continue
		var his := false
		match String(m.kind):
			"waypoint": his = bool(knows.call(int(m.level_area)))
			"altar": his = bool(used.call(m))
			"camp": his = bool(won.call(m.quests))
		if not his and not _lifted(m) or m.kind == "altar" and not his:
			continue
		if not (m.if as Array).all(func(c): return bool(holds.call(int(c)))):
			continue
		var icon := int(m.icon_used) if his and int(m.icon_used) != 0 else int(m.icon)
		if int(m.get("locked_icon", 0)) != 0 and int(m.get("unlocked_if", -1)) > 0 and not bool(holds.call(int(m.unlocked_if))):
			icon = int(m.locked_icon)
		var at := WorldMap.place(map, Vector2(m.at.x, m.at.y))
		var key := "%s:%s" % [m.kind, Vector2i((at / UNDER).round())]
		if there.has(key):
			continue
		there[key] = true
		out.append({"key": key, "kind": m.kind, "at": at, "picture": _picture(icon), "px": Rules.num("world_map.waypoint_px", 44.0) if m.kind == "waypoint" else px,
			"name": m.name, "about": m.about, "his": his, "level_area": int(m.level_area), "place": m.at})
	for p in people.values():
		if int(p[0]) != int(map.get("world", -1)) or zoomed < float(map.towns_from) or play == null or play.get("vendors") == null or Game.busy and not play.vendors.knows(int(p[3])):
			continue
		if not _plates.shows(play.vendors.category(int(p[3]))):
			continue
		var say: Dictionary = play.vendors.mark(int(p[3]))
		var icon := int(say.get("locked_icon", 0)) if bool(say.get("locked", false)) and int(say.get("locked_icon", 0)) != 0 else int(say.get("icon", 0))
		if bool(say.get("visible", true)) and icon != 0:
			out.append({"key": "service:%s:%s" % [p[1], p[2]], "kind": "service", "at": WorldMap.place(map, Vector2(p[1], p[2])), "picture": _picture(icon),
				"px": Rules.num("world_map.service_px", 30.0), "name": String(storage.text(int(p[3]), "Name")) if not Game.busy else "", "about": ""})
	if int(_here().get("world", -2)) == int(map.get("world", -1)):
		for e in (events.call() if _plates.shows("event") else []):
			out.append({"key": "event:%s" % e.at, "kind": "event", "at": WorldMap.place(map, Vector2(e.at.x, e.at.y)), "picture": _picture(GameText.token_hash(WorldMap.EVENT, false)),
				"px": px, "name": e.name, "about": _map_text("IconTooltip_LocalEvent", "")})
		if hud != null and is_instance_valid(hud):
			var side = hud.get("side_play")
			for m in (side.places() if side != null and is_instance_valid(side) else []):
				out.append({"key": "offer:%d" % int(m.quest), "kind": "offer", "at": WorldMap.place(map, Vector2(m.at.x, m.at.y)), "picture": hud._quest_icon("hIconAvailable", int(m.prio)),
					"px": Rules.num("world_map.quest_px", 44.0), "name": String(storage.text(int(m.quest), "Name")) if not Game.busy else "", "about": ""})
			var tasks = side.get("whispers") if side != null and is_instance_valid(side) else null
			for w in (tasks.marks(int(map.world)) if tasks != null and _plates.shows("whisper") else []):
				out.append({"key": "whisper:%d" % int(w.quest), "kind": "whisper", "at": WorldMap.place(map, Vector2(w.at.x, w.at.y)), "picture": _picture(int(w.icon)),
					"px": px, "name": w.name, "about": w.about})
			var great = side.get("great") if side != null and is_instance_valid(side) else null
			for w in (great.marks(int(map.world)) if great != null else []):
				out.append({"key": "great:%s" % w.at, "kind": "event", "at": WorldMap.place(map, Vector2(w.at.x, w.at.y)), "picture": _picture(GameText.token_hash(WorldMap.EVENT, false)),
					"px": px, "name": w.name, "about": ""})
			var from = hud.goal_from
			for at in (from.indicators if from != null and is_instance_valid(from) else []):
				out.append({"key": "quest:%s" % at, "kind": "quest", "at": WorldMap.place(map, Vector2(at.x, at.y)), "picture": hud._quest_icon(), "px": Rules.num("world_map.quest_px", 44.0), "name": "", "about": ""})
	if pin != null and int(last.world) == int(map.get("world", -1)):
		out.append({"key": "pin", "kind": "pin", "at": WorldMap.place(map, pin), "picture": _picture(GameText.token_hash(WorldMap.PIN, false)), "px": px, "name": "", "about": ""})
	_now = out
	return out


# On the sheet: the territory under the mouse, where the quests' things are to be looked for, the way.
func _draw_over() -> void:
	var g := UiDialog.ui_globals(storage)
	var one := 1.0 / maxf(0.001, _zoom)      # a pixel of the design
	if not _territory.is_empty():
		var t: Dictionary = g.get("tTerritoryRegion", {})
		var c: Array = t.get("rgbaColor", [138, 124, 94, 255])
		var there := clampf((Time.get_ticks_msec() - _territory_from) / 1000.0 / maxf(0.01, float(t.get("flFadeInTime", 0.5))), 0.0, 1.0)
		var line: PackedVector2Array = _territory.line.duplicate()
		line.append(line[0])
		_over.draw_polyline(line, Color8(int(c[0]), int(c[1]), int(c[2]), int(c[3] * there)), 3.0 * one, true)
	if int(_here().get("world", -2)) != int(map.get("world", -1)):
		return
	var of := []
	var from = hud.goal_from if hud != null and is_instance_valid(hud) else null
	if from != null and is_instance_valid(from) and from.get("regions") is Array:
		of.append([from.regions, 1 if not hud.has_method("_quest_kind") or int(hud._quest_kind()) == 4 else 2, true])
	for e in events.call():
		of.append([e.regions, 0, false])
	for o in of:
		var look := WorldMap.region_look(g, o[1], o[2])
		for r in (o[0] if not look.is_empty() else []):
			var line := PackedVector2Array()
			for i in (r.points.size() if r.has("points") else 32):
				line.append(WorldMap.place(map, r.points[i] if r.has("points") else r.at + Vector2.from_angle(TAU * i / 32.0) * float(r.r)))
			if not Geometry2D.triangulate_polygon(line).is_empty():
				_over.draw_colored_polygon(line, look.inner)
			line.append(line[0])
			_over.draw_polyline(line, look.outer, float(look.wide) * one, true)
	if _way.size() > 1:
		var p: Dictionary = g.get("tPathProps", {})
		var c: Array = p.get("rgbaPathingMapColor", [98, 29, 6, 255])
		var there := clampf((Time.get_ticks_msec() - _way_from) / 1000.0 / maxf(0.01, float(g.get("flPathFadeInTime", 0.2))), 0.0, 1.0)
		_over.draw_polyline(_way, Color8(int(c[0]), int(c[1]), int(c[2]), int(c[3] * there)), maxf(float(p.get("flPathingMapWidth", 1.0)), Rules.num("world_map.way_px", 3.0) * one), true)


func _draw_marks() -> void:
	if map.is_empty():
		return
	var k := _unit()
	var g := UiDialog.ui_globals(storage)
	for m in marks():
		var p := on_screen(m.at)
		if not Rect2(Vector2.ZERO, size).grow(m.px * k).has_point(p):
			continue
		if m.picture != null:
			var s: Vector2 = Vector2.ONE * m.px * k * (1.0 + float(g.get("flMapMarkerScaleBoost", 0.3)) * float(_grown.get(m.key, 0.0)))
			_marks.draw_texture_rect(m.picture, Rect2(p - s * 0.5, s), false)
		else:
			_marks.draw_circle(p, 5.0 * k, Color(0.85, 0.7, 0.3))
	if int(last.world) == int(map.world):
		_draw_arrow(on_screen(WorldMap.place(map, last.at)), float(g.get("flMapArrowSize", 30.0)) * k)
	var lines := []
	var over := Vector2.ZERO
	if not _near.is_empty():
		lines = [String(_near.name), String(_near.about)].filter(func(w): return w != "")
		over = on_screen(_near.at) - Vector2(0, _near.px * 0.7 * k)
	elif not _territory.is_empty():
		lines = [String(_territory.name)]
		over = get_local_mouse_position() - Vector2(0, 20.0 * k)
	if lines.is_empty():
		return
	var font := _dlg.font(1300) if not Game.busy else get_theme_default_font()
	var px := maxi(10, int(Rules.num("world_map.name_px", 22.0) * k))
	for i in lines.size():
		var said := Game.shown_text(String(lines[i]))
		var at := over + Vector2(font.get_string_size(said, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x * -0.5, (i - lines.size() + 1) * px * 1.2)
		_marks.draw_string_outline(font, at, said, HORIZONTAL_ALIGNMENT_LEFT, -1, px, maxi(3, px / 4), Color(0, 0, 0, 0.9))
		_marks.draw_string(font, at, said, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color(0.95, 0.92, 0.85) if i == 0 else Color(0.75, 0.68, 0.55))


# The hero, turned as he stands; where he left the map's world, when he is in another.
func _draw_arrow(p: Vector2, tall: float, on: Control = _marks, of: Dictionary = map) -> void:
	var hero = play.view.get("hero") if play != null and play.get("view") != null and is_instance_valid(play.view) else null
	var turn: float = hero.rotation.z if hero is Node3D and int(_here().get("world", -2)) == int(of.world) else PI * 1.25
	var f := (WorldMap.place(of, Vector2.from_angle(turn)) - of.center as Vector2).normalized() * tall * 0.5
	var r := Vector2(-f.y, f.x) * 0.6
	on.draw_colored_polygon(PackedVector2Array([p + f, p - f * 0.7 + r, p - f * 0.35, p - f * 0.7 - r]), Color(0.97, 0.95, 0.9))
	on.draw_polyline(PackedVector2Array([p + f, p - f * 0.7 + r, p - f * 0.35, p - f * 0.7 - r, p + f]), Color(0.1, 0.08, 0.06), 2.0)
