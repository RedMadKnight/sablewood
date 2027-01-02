extends Control
# The map of the world: the game's dialog Map (4015), its template fullscreen_map_template, with what world_map.gd reads of the world.
# From the back: tile_background, the sheet's squares (static_map_art), the roads (road_layer), what lies over the undiscovered land
# (static_fog_layer), the lands' and towns' names (static_text), the waypoints the hero has, the quest's places, the hero (map_layer).
# Opened and shut by its key (rule panel.key_world_map), shut by Escape too; dragged by the mouse, the wheel goes from one step of the record's
# zoom to the next. Kept in the save ("world_map"): the veils he lifted, the last world with a map he was in and where.
#
# From GlobalUIData: flMapZoomSpeed (HYPOTHESIS: how fast the zoom closes on its step, a part of the rest a second), flMapArrowSize,
#   flMapFogOfWarFadeDelay and ...FadeTime (an area discovered since the map was last open is uncovered before his eyes),
#   flMapMarkerTooltipDistance (how near the mouse a mark tells its name), tRoadProps (rgbaPathingMapColor, flPathingMapWidth).
# OURS: the lands' names stand at the two farthest steps and the towns' at the nearer ones (world_map.lands_to); names and marks keep their
#   size on the screen; the marks' sizes; a waypoint not found yet is not shown; the drawing of the hero's arrow.
# NOT DRAWN: dungeons, events, vendors and the other marks with their filter, the way to a pinned place (tPathProps), the travel by a click on a
#   waypoint, the journal and the regions' tabs of the dialog, floors of dungeons.

const WorldMap = preload("res://viewer/world_map.gd")
const UiDialog = preload("res://viewer/ui_dialog.gd")
const Rules = preload("res://viewer/rules.gd")
const SaveGame = preload("res://viewer/save_game.gd")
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

var storage
var ui
var play = null
var hud = null
var holds := func(_condition: int) -> bool: return true
var knows := func(_level_area: int) -> bool: return false     # whether a waypoint is his

var map := {}              # world_map.gd read
var seen := {}             # fog of war -> true
var last := {"world": -1, "at": Vector2.ZERO}
var _mapped := -2          # the last world he was in that has a map
var _noted := 0            # ms
var step := 0
var _zoom := 1.0           # the screen's pixels for one of the sheet's, without the window's own size
var _middle := Vector2.ZERO     # the sheet's place in the window's middle
var _reading := false
var _waiting: Control      # what stands there while the map is read
var _dlg: UiDialog
var _back: Control
var _sheet: Control
var _art: Control
var _roads: Control
var _veil: TextureRect
var _marks: Control
var _names := []           # {c, at (the sheet's place), town}
var _squares := {}         # Vector2i -> {rect, level, picture}
var _asked := {}           # Vector2i -> the level asked for
var _jobs := 0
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
	SaveGame.attach("world_map", self)


func to_save() -> Dictionary:
	return {"seen": seen.keys(), "world": last.world, "at": [last.at.x, last.at.y]}


func from_save(d: Dictionary) -> void:
	seen = {}
	for id in d.get("seen", []):
		seen[int(id)] = true
	var at = d.get("at", [])
	last = {"world": int(d.get("world", -1)), "at": Vector2(at[0], at[1]) if at is Array and at.size() == 2 else Vector2.ZERO}


## The hero came into an area with this veil.
func discover(fog: int) -> void:
	if fog > 0 and not _here().is_empty():      # (a world whose areas have veils has a map: his place in it is kept)
		_mapped = int(_here().world)
		last = _here()
	if fog > 0 and not seen.has(fog):
		seen[fog] = true
		print("world map: the veil %d is lifted, %d now" % [fog, seen.size()])


func is_open() -> bool:
	return visible


func close() -> void:
	visible = false
	_drag = false


# The world he is in now, and where in it.
func _here() -> Dictionary:
	var hero = play.view.get("hero") if play != null and play.get("view") != null and is_instance_valid(play.view) else null
	return {"world": int(play.plan.get("world", -1)), "at": Vector2(hero.position.x, hero.position.y)} if hero is Node3D else {}


## Opens the map of the world he is in; of a world without one (a dungeon), of the last that had one, where he left it.
func open() -> void:
	if _reading:      # (opened again while it is read)
		visible = true
		return
	var here := _here()
	var want := int(here.get("world", -1))
	if not map.is_empty() and (int(map.world) == want or map.get("instead", -1) == want):
		_open_at()
		return
	_reading = true
	_waiting.visible = true
	_waiting.move_to_front()
	visible = true
	var st = storage
	var dir := Game.cache_dir() if Game.game_dir != "" else ""
	var tongue := Game.locale
	var other := int(last.world)
	var have := int(map.get("world", -1))
	Game.run_soon(self, func():
			var got := WorldMap.read(st, want, dir, tongue)
			if got.is_empty() and other > 0 and other != want:
				got = WorldMap.read(st, other, dir, tongue) if other != have else {"kept": true}
				got["instead"] = want
			return got, func(got):
		_reading = false
		_waiting.visible = false
		if got is Dictionary and got.has("kept"):
			map["instead"] = want
			if visible:
				_open_at()
			return
		if not (got is Dictionary) or not got.has("world"):
			print("world map: the world %d has none" % want)
			close()
			return
		take(got)
		if visible:
			_open_at()
		Game.run_soon(self, func(): return WorldMap.read_roads(st, got, dir), func(roads):
			if roads is Array:
				got.roads = roads
				if is_same(got, map):
					_roads.queue_redraw()))


## The map as read stands in the window.
func take(got: Dictionary) -> void:
	map = got
	step = clampi(int(map.step), 0, maxi(0, map.steps.size() - 1))
	_zoom = WorldMap.zoom(map, step)
	_veiled = []
	_veil_open = null
	_veil_from = -1
	_build()


func _open_at() -> void:
	_note()
	_middle = WorldMap.place(map, last.at) if int(last.world) == int(map.world) else map.center
	visible = true
	_lay()
	_uncover()


# Where he is, when the world he is in is the map's.
func _note() -> void:
	var here := _here()
	if not here.is_empty() and not map.is_empty() and int(here.world) == int(map.world):
		last = here


func _build() -> void:
	for c in get_children():      # (out at once: their draw signals would still draw, on the new ones)
		if c != _waiting:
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
	_build_names(_control(whole, "text_" + String(map.name)))
	_marks = Control.new()
	_marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_marks.draw.connect(_draw_marks)
	add_child(_marks)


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
				_names.append({"c": c, "at": box.get_center(), "off": box.get_center() - _in(c, room), "town": String(group.name) != "text_zone"})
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
	var lands := step <= Rules.whole("world_map.lands_to", 1)
	for n in _names:
		n.c.visible = bool(n.town) != lands
		n.c.scale = Vector2.ONE * _unit()
		n.c.position = on_screen(n.at) - n.off * _unit()
	_marks.queue_redraw()
	_ask_squares()


# The squares in the window, each at the size it is seen at, the nearest to the middle first.
func _ask_squares() -> void:
	if _jobs > 0 or not visible:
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
	var st = storage
	var of: int = map.world
	Game.run_soon(self, func(): return wanted.map(func(w): return [w[0], w[1], w[2], _read_square(st, w[1], w[2])]), func(got):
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
	var st = storage
	var of := map
	var had := _veil_open
	var more := now.filter(func(id): return not (id in _veiled))
	Game.run_soon(self, func():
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
		_veiled = now)


func _plain_cover() -> Color:
	var c: Array = (_back.get_meta("ui_style", {}) as Dictionary).get("colors", {}).get("rgbaTint", []) if _back.has_meta("ui_style") else []
	return Color8(int(c[0]), int(c[1]), int(c[2])) if c.size() >= 3 else Color8(107, 101, 84)


func _process(dt: float) -> void:
	if not visible and Time.get_ticks_msec() - _noted >= 1000:
		_noted = Time.get_ticks_msec()
		var here := _here()
		if int(here.get("world", -1)) == _mapped:
			last = here
	if not visible or _reading or map.is_empty():
		return
	_note()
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


func _gui_input(e: InputEvent) -> void:
	accept_event()
	if e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_LEFT:
			_drag = e.pressed
		elif e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and not map.is_empty():
			step = clampi(step + (1 if e.button_index == MOUSE_BUTTON_WHEEL_UP else -1), 0, map.steps.size() - 1)
			_lay()
	elif e is InputEventMouseMotion and _drag and not map.is_empty():
		_middle -= e.relative / (_zoom * _unit())
		_lay()


func _unhandled_input(e: InputEvent) -> void:
	if visible and e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and visible:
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


## What stands on the map now: {at (the sheet's place), picture, px, name}; the hero's arrow apart.
func marks() -> Array:
	var out := []
	for w in map.get("waypoints", []):
		if knows.call(int(w.level_area)) and (w.if as Array).all(func(c): return bool(holds.call(int(c[0] if c is Array else c)))):
			out.append({"at": WorldMap.place(map, Vector2(w.at.x, w.at.y)), "picture": _picture(int(w.icon)), "px": Rules.num("world_map.waypoint_px", 44.0), "name": w.name, "kind": "waypoint"})
	if int(_here().get("world", -2)) == int(map.get("world", -1)) and hud != null and is_instance_valid(hud):
		var from = hud.goal_from
		for at in (from.indicators if from != null and is_instance_valid(from) else []):
			out.append({"at": WorldMap.place(map, Vector2(at.x, at.y)), "picture": hud._quest_icon(), "px": Rules.num("world_map.quest_px", 44.0), "name": "", "kind": "quest"})
	return out


func _draw_marks() -> void:
	if map.is_empty():
		return
	var k := _unit()
	var g := UiDialog.ui_globals(storage)
	var mouse := get_local_mouse_position()
	var near := {}
	var reach := float(g.get("flMapMarkerTooltipDistance", 20.0)) * k
	for m in marks():
		var p := on_screen(m.at)
		if not Rect2(Vector2.ZERO, size).grow(m.px * k).has_point(p):
			continue
		if m.picture != null:
			var s: Vector2 = Vector2.ONE * m.px * k
			_marks.draw_texture_rect(m.picture, Rect2(p - s * 0.5, s), false)
		else:
			_marks.draw_circle(p, 5.0 * k, Color(0.85, 0.7, 0.3))
		if m.name != "" and p.distance_to(mouse) < maxf(reach, m.px * 0.5 * k) and (near.is_empty() or p.distance_to(mouse) < near.far):
			near = {"far": p.distance_to(mouse), "name": Game.shown_text(m.name), "at": p, "px": m.px}
	if int(last.world) == int(map.world):
		_draw_arrow(on_screen(WorldMap.place(map, last.at)), float(g.get("flMapArrowSize", 30.0)) * k)
	if not near.is_empty():
		var font := _dlg.font(1300) if not Game.busy else get_theme_default_font()
		var px := maxi(10, int(Rules.num("world_map.name_px", 22.0) * k))
		var wide := font.get_string_size(near.name, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var at: Vector2 = near.at + Vector2(-wide * 0.5, -near.px * 0.6 * k)
		_marks.draw_string_outline(font, at, near.name, HORIZONTAL_ALIGNMENT_LEFT, -1, px, maxi(3, px / 4), Color(0, 0, 0, 0.9))
		_marks.draw_string(font, at, near.name, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color(0.95, 0.92, 0.85))


# The hero, turned as he stands; where he left the map's world, when he is in another.
func _draw_arrow(p: Vector2, tall: float) -> void:
	var hero = play.view.get("hero") if play != null and play.get("view") != null and is_instance_valid(play.view) else null
	var turn: float = hero.rotation.z if hero is Node3D and int(_here().get("world", -2)) == int(map.world) else PI * 1.25
	var f := (WorldMap.place(map, Vector2.from_angle(turn)) - map.center as Vector2).normalized() * tall * 0.5
	var r := Vector2(-f.y, f.x) * 0.6
	_marks.draw_colored_polygon(PackedVector2Array([p + f, p - f * 0.7 + r, p - f * 0.35, p - f * 0.7 - r]), Color(0.97, 0.95, 0.9))
	_marks.draw_polyline(PackedVector2Array([p + f, p - f * 0.7 + r, p - f * 0.35, p - f * 0.7 - r, p + f]), Color(0.1, 0.08, 0.06), 2.0)
