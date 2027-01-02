extends Control
# What stands over the map of the world (ui_world_map.gd): the dialog Map (4015), its root map_dialog_mainPage, of it
#   vignette               the darkened edges
#   map_info_stack         the title: Zone_Text and LevelArea_Text, what lies under the mouse (the plate is named CursorLocation_Details): the
#                          land and the territory, its words "undiscovered" under a veil; HYPOTHESIS: beside them the land's renown
#                          (RegionProgress_Container: how many of each kind, by its icon) while he has a region with one
#   BottomLeftContent      switchinglevels_key: which map it is ("Mapa świata", the world's name; "Mapa podziemi", the floor's)
#   Legend                 the line of keys at the foot; its words from the list ButtonLegend. The dialog has a text for a controller alone:
#                          the line of the mouse and the keys is laid in its place (HYPOTHESIS: as the other screens' with both)
#   Filter                 the marks' filter: its rows name the kinds and have their pictures; its key is the record's Hotkey_Filter_KBM, 32:
#                          the keys go in the order of the list KeyNames (0 escape, 1 to 10 the digits, 15 Q, 29 A, 32 F)
# NOT DRAWN: the event timers, the whispers' and the citadel's counters, the seasons' rank, the war plans (the server's, or a season's).
# OURS: what the legend says and in which order.

const UiDialog = preload("res://viewer/ui_dialog.gd")
const GameText = preload("res://viewer/game_text.gd")
const Renown = preload("res://viewer/renown.gd")
const PARTS := ["vignette", "map_info_stack", "BottomLeftContent", "Legend", "Filter"]
const DIALOG := 4015
const LEGEND_TEXTS := 53324
const KEY_TEXTS := 4132
# the filter's rows -> the kinds of ui_world_map.gd marks() (a service's: its category)
const FILTERS := {"Dungeons_Filter": ["portal"], "Camps_Filter": ["camp"], "Events_Filter": ["event"], "Bounties_Filter": ["whisper"], "HiddenCaches_Filter": ["altar"],
	"Crafters_Filter": ["crafter"], "Vendors_Filter": ["vendor", "stable"], "StorageAndWardrobe_Filter": ["stash", "wardrobe"]}
# the picture of a counter -> what it counts: as the tiles of the dialog's own Region_Overlay have them (RegionProgress_Icon_Overlay and its name)
const COUNTERS := {"Column1_Icon1": "waypoints", "Column1_Icon2": "camps", "Column1_Icon3": "quests", "Column2_Icon1": "areas", "Column2_Icon2": "dungeons", "Column2_Icon3": "caches"}

signal filtered
signal switched(to_floor: bool)

var storage
var _ui
var off := {}              # a filter's row -> true: its marks are not shown
var renown: Renown = null
var _dlg: UiDialog
var _root: Control
var _said := {}            # control -> the words it has
var _records := {}         # part -> its record
var _parts := {}           # part -> what was made of it
var _nodes := {}
var _rows := {}            # a filter's row -> its box


func setup(p_storage, p_ui) -> void:
	storage = p_storage
	_ui = p_ui
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _read_record() -> void:
	_dlg = UiDialog.new(storage, _ui)
	_dlg.linked = true
	_dlg.grows = true
	_dlg.templates_by_hash = true
	# HYPOTHESIS: leftovers of the editor: the title's plate is as large as its words, and counted with the 1920 to its right it stood off the
	# middle; the filter's rows are as wide as its window, and measured in the 8 of nWidth their words stood a letter to a line
	_dlg.patch = {"CursorLocation_Details": {"nRight": 0, "nBottom": 0}, "FilterRows_Stack": {"nWidth": 390},
		# (and the legend's words, 56 over the middle of a bar of 67, stood above it)
		"ControllerStack": {"nRight": 0, "nBottom": 0}}
	var record := _dlg._dialog_of(DIALOG)
	_dlg.dialog = record
	_dlg.dialog_id = DIALOG
	for c in (record.root.children if record.get("root") is Dictionary else []):
		if String(c.name) in PARTS:
			_records[String(c.name)] = c


## The parts made out of the tree, on the worker: two thirds of a second. Each by itself: a word of the title changed lays the title alone.
func make() -> Dictionary:
	_read_record()
	_texts(LEGEND_TEXTS)
	_texts(KEY_TEXTS)
	var made := {}
	for p in PARTS:
		if _records.has(p):
			made[p] = _make_part(p)
	return made


## They are put over the map.
func take(made: Dictionary) -> void:
	_dlg.wire_sounds()
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	for p in made:
		_parts[p] = made[p]
		_root.add_child(made[p])
	_wire_filter()
	for p in [["switchinglevels_zone_button", false], ["switchinglevels_undiscovered", true]]:
		if node(p[0]) is BaseButton:
			node(p[0]).pressed.connect(func(): switched.emit(p[1]))


func stands() -> bool:
	return _root != null


func _make_part(part: String) -> Control:
	var of: Dictionary = _records[part]
	if part == "BottomLeftContent":      # (the war plans beside it are a season's)
		of = of.duplicate()
		of.children = of.children.filter(func(c): return String(c.name) == "switchinglevels_key")
	var made := _dlg._make(of, {})
	for c in [made] + made.find_children("*", "Control", true, false):
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made


func _wire_filter() -> void:
	var box := node("Filter")
	if box == null:
		return
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	box.visible = false
	for r in FILTERS:
		var row = box.find_child(r, true, false)
		var b = row.find_child("Filter_CheckBox", true, false) if row != null else null
		if b is BaseButton:
			_rows[r] = b
			b.mouse_filter = Control.MOUSE_FILTER_STOP
			b.toggle_mode = true
			b.set_pressed_no_signal(not off.has(r))
			b.toggled.connect(_toggled.bind(r))
	var reset = box.find_child("Overlay_Reset", true, false)
	if reset is BaseButton:
		reset.mouse_filter = Control.MOUSE_FILTER_STOP
		reset.pressed.connect(show_all)


func node(n: String) -> Control:
	if not _nodes.has(n) and _root != null:
		_nodes[n] = _root.find_child(n, true, false)
	return _nodes.get(n) as Control


## The window's size was changed (no part named), or a part's words.
func lay(part := "") -> void:
	if _root == null or size.y <= 0.0:
		return
	var k := size.y / UiDialog.DESIGN.y
	_root.scale = Vector2(k, k)
	_root.size = Vector2(size.x / k, UiDialog.DESIGN.y)
	for p in _parts:
		if p == part or part == "" and _parts[p].visible:
			_dlg._place(_parts[p], _records[p], _root.size)


# ---- the filter ----

func _toggled(on: bool, row: String) -> void:
	if on:
		off.erase(row)
	else:
		off[row] = true
	filtered.emit()


func show_all() -> void:
	off.clear()
	for r in _rows:
		_rows[r].button_pressed = true
	filtered.emit()


## Whether marks of this kind are shown.
func shows(kind: String) -> bool:
	return not off.keys().any(func(r): return kind in FILTERS.get(r, []))


func filter_open() -> bool:
	return _parts.has("Filter") and _parts.Filter.visible


func open_filter(on: bool) -> void:
	if on == filter_open():
		return
	if not _parts.has("Filter"):
		return
	_parts.Filter.visible = on
	if _legend_of.size() > 1:
		legend(_legend_of[0], _legend_of[1], _legend_of[3])
	if on:
		lay("Filter")


# ---- the words ----

func _say(n: String, words: String, rich := false) -> bool:
	var l := node(n)
	if not (l is Label) or String(_said.get(n, "\n")) == words:
		return false
	_said[n] = words
	if rich:
		_dlg.rich_text(l, words)
	else:
		l.text = words
	return true


## The title: the land and the territory under the mouse. No land: no title.
func title(zone: String, area: String) -> void:
	var plate := node("CursorLocation_Details")
	if plate == null:
		return
	# (as the record's bTextAllCaps asks: the dialog's maker does it for its own words alone)
	var changed := _say("Zone_Text", Game.shown_text(zone).to_upper())
	changed = _say("LevelArea_Text", Game.shown_text(area)) or changed
	if plate.visible != (zone != ""):
		plate.visible = zone != ""
		changed = true
	if changed:
		node("LevelArea_Text").visible = area != ""
		_progress(zone)
		lay("map_info_stack")


## The map is opened: what the title counts may have grown.
func again() -> void:
	_said.erase("Zone_Text")


# The renown of the land of this name.
func _progress(zone: String) -> void:
	var box := node("RegionProgress_Container")
	var at := -1
	for i in (renown.regions.size() if renown != null else 0):
		if String(renown.regions[i].title) == zone:
			at = i
	if box == null:
		return
	box.visible = at >= 0
	if at < 0:
		return
	_say("Completion_Text", String(renown.words.get("RegionProgress_Overall_Progress", "{s1}/{s2}")).replace("{s1}", str(renown.points(at))).replace("{s2}", str(renown.most(at))), true)
	for c in COUNTERS:
		var one := node(c)
		var l = one.find_child("RegionProgress_Count", true, false) if one != null else null
		if l is Label:
			var n := renown.count(at, COUNTERS[c])
			_dlg.rich_text(l, String(renown.words.get("RegionProgress_Complete_Icons_Finished" if n.x >= n.y else "RegionProgress_Complete_Icons", "{s1}/{s2}")).replace("{s1}", str(n.x)).replace("{s2}", str(n.y)))


## Which maps there are: the world's (its name, "" for none), the floor's of a dungeon (its name, "" when he is not in one), and which is shown.
func level(world: String, floor_name: String, on_floor: bool) -> void:
	for p in [["switchinglevels_zone", "switchinglevels_zone_button", world, not on_floor], ["switchinglevels_pathing", "switchinglevels_undiscovered", floor_name, on_floor]]:
		if node(p[0]) != null:
			node(p[0]).visible = p[2] != ""
		var b := node(p[1])
		if b is BaseButton:      # HYPOTHESIS: the floor's button is made as the one the dialog has there, "undiscovered"
			b.visible = true
			b.disabled = false
			b.toggle_mode = true
			b.mouse_filter = Control.MOUSE_FILTER_STOP
			b.text = Game.shown_text(p[2])
			b.set_pressed_no_signal(p[3])
	lay("BottomLeftContent")


var _legend_of := []
## The line of keys. `on_way`: the mouse is on a waypoint he can go to; `on_pin`: on his own pin.
func legend(on_way: bool, on_pin: bool, on_floor := false) -> void:
	var of := [on_way, on_pin, filter_open(), on_floor]
	var l := node("Controller")
	if l == null or of == _legend_of:
		return
	_legend_of = of
	var t: Dictionary = _texts(LEGEND_TEXTS)
	var keys: Dictionary = _texts(KEY_TEXTS)
	var said := []
	if on_way:
		said.append(String(t.get("Waypoint_Travel_KBM", "")))
	if not on_floor:
		said.append("{icon:rmb, 2.0} " + String(t.get("Remove Pin_Keyboard" if on_pin else "Add Pin_Keyboard", "")))
	said.append("{icon:KeyPrompt_ScrollWheel, 2.0} " + String(t.get("Zoom", "")))
	if not on_floor:
		said.append(String(keys.get("F", "F")) + " " + String(t.get("CloseFilter" if of[2] else "MapFilter", "")))
	said.append(String(t.get("Prompt_Close_Keyboard", "")).replace("{hotkey:Escape}", String(keys.get("ESCAPE", "Esc"))))
	for c in [node("ControllerStack"), l]:
		if c != null:
			c.visible = true
	if _say("Controller", "     ".join(said), true):
		lay("Legend")


var _lists := {}
func _texts(id: int) -> Dictionary:
	if not _lists.has(id):
		_lists[id] = storage.texts(id)
	return _lists[id]
