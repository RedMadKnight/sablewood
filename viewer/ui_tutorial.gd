extends Control
# Shows the tutorials (tutorials.gd): a tip in the game's dialog Tutorial (4049, its template "tutorial_template", at the place of
# its "floating_tutorial_anchor"), a window with slides in ComplexTutorial (754229). One at a time; none during a cutscene, a
# loading picture or a talk. The window is closed by its button or Escape; left and right turn its slides.

signal shown(id: int)
signal closed(id: int)

const UiDialog = preload("res://viewer/ui_dialog.gd")
const Rules = preload("res://viewer/rules.gd")
const Tutorials = preload("res://viewer/tutorials.gd")
const GameText = preload("res://viewer/game_text.gd")
const TIP := 4049
const TIP_TEMPLATE := "tutorial_template"
const TIP_PLACE := "floating_tutorial_anchor"
const WINDOW := 754229
const BAR_WIDE := 560.0           # Nameplate's HealthBarFrame, nWidth
const ICON_UP := 13.0             # TopFrame nTop 3, its icon nTop -16
const TEXTS := 739124             # TutorialNotifications: "TutorialSlideValue" "{s1} / {s2}"

var tutorials: Tutorials
var storage
var ui
var held := Callable()            # () -> bool: nothing may be shown now
var find_anchor := Callable()     # (name) -> Control, or null: a control another window's record names
var taken := Callable()           # () -> float: the screen's top down to here is another's (the target's bar)
var current := -1
var slide := 0                    # the place among slides_of()
var _tip: UiDialog
var _tip_root: Control
var _tip_box: Control
var _win: UiDialog
var _win_root: Control
var _picture: TextureRect
var _left := 0.0
var _wait := 0.0


func setup(p_storage, p_ui, p_tutorials) -> void:
	storage = p_storage
	ui = p_ui
	tutorials = p_tutorials
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func pad() -> bool:
	return Input.get_connected_joypads().size() > 0 and Rules.flag("tutorials.pad_texts", false)


func _process(dt: float) -> void:
	if tutorials == null:
		return
	var stop: bool = held.is_valid() and bool(held.call())
	if current > 0:
		visible = not stop
		if stop:
			return
		if not tutorials.all[current].window:
			_left -= dt
			_make_way()
			var fade := Rules.num("tutorials.fade", 0.5)
			_tip_box.modulate.a = clampf(_left / maxf(0.01, fade), 0.0, 1.0) if _left < fade else 1.0
			if _left <= 0.0:
				close()
		return
	_wait -= dt
	if stop or _wait > 0.0:
		return
	var id := tutorials.next(pad())
	if id > 0:
		show_one(id)


func show_one(id: int) -> void:
	if not tutorials.all.has(id):
		return
	if current > 0:
		close()
	var f: Dictionary = tutorials.all[id]
	current = id
	slide = 0
	visible = true
	if f.window:
		if _build_window():
			_fill_window()
	elif _build_tip():
		_fill_tip()
	_left = float(f.seconds)
	tutorials.note_seen(id)
	print("tutorial: %d %s: %s, %s" % [id, f.name, "a window of %d slides" % tutorials.slides_of(id).size() if f.window else "a tip for %.0f s" % _left, f.title])
	shown.emit(id)


func close() -> void:
	var was := current
	current = -1
	_wait = Rules.num("tutorials.pause", 1.0)
	for r in [_tip_root, _win_root]:
		if r != null:
			r.visible = false
	if was > 0:
		closed.emit(was)


func _k() -> float:
	return maxf(0.01, size.y / UiDialog.DESIGN.y)


# ---- the tip ----

func _build_tip() -> bool:
	if _tip_root != null:
		return true
	_tip = UiDialog.new(storage, ui)
	_tip.linked = true
	_tip_root = _tip.build(TIP)
	add_child(_tip_root)
	_tip_box = _tip.instance_template(TIP_TEMPLATE)
	if _tip_box == null:
		current = -1
		return false
	_tip_root.add_child(_tip_box)
	_tip_box.visible = true
	var b = _under(_tip_box, "button_close")
	if b is BaseButton:
		b.pressed.connect(close)
	return true


func _fill_tip() -> void:
	var f: Dictionary = tutorials.all[current]
	var k := _k()
	var area := Vector2(size.x / k, UiDialog.DESIGN.y)
	_tip_root.scale = Vector2(k, k)
	_tip_root.visible = true
	_tip.relayout(_tip_root, area)
	_tip_box.modulate.a = 1.0
	_say(_tip, _under(_tip_box, "title"), f.title)
	_say(_tip, _under(_tip_box, "body"), tutorials.text_of(current, 0, pad()))
	var box := _tip._place(_tip_box, {}, area)
	var spot: Control = _tip.nodes.get(TIP_PLACE)
	var usual := Vector2((area.x - box.x) / 2.0, spot.position.y if spot != null else 90.0)
	var rect := Rect2(Vector2.ZERO, area)
	var over = find_anchor.call(f.anchor) if f.anchor != "" and find_anchor.is_valid() else null
	if over is Control and over.is_visible_in_tree():
		var r: Rect2 = over.get_global_rect()
		rect = Rect2(r.position / k, r.size / k)
	var at := Tutorials.place(f, box, rect, usual)
	_tip_box.position = at.clamp(Vector2.ZERO, (area - box).max(Vector2.ZERO))
	_make_way()


# OURS: a tip goes below the bar of the one fought (the dialogs Tutorial and Nameplate put both at the top's middle, 90 and 0 to 132
# down, and say nothing of the other). It stays there till it goes, for the bar comes and goes with each blow.
func _make_way() -> void:
	var low: float = float(taken.call()) / _k() if taken.is_valid() else 0.0
	if low <= 0.0 or not Rules.flag("tutorials.below_target", true):
		return
	var area := Vector2(size.x / _k(), UiDialog.DESIGN.y)
	var bar := Rect2(area.x * 0.5 - BAR_WIDE * 0.5, 0.0, BAR_WIDE, low)
	# (the icon and the frame reach above the box)
	if bar.intersects(Rect2(_tip_box.position - Vector2(0.0, ICON_UP), _tip_box.size + Vector2(0.0, ICON_UP))):
		_tip_box.position.y = minf(low + ICON_UP, area.y - _tip_box.size.y)


static func _under(top: Node, n: String) -> Node:
	return top.find_child(n, true, false) if top != null else null


func _say(d: UiDialog, l, text: String) -> void:
	if l is Label:
		d.rich_text(l, Tutorials.with_keys(text, storage, func(n): return d.image(GameText.token_hash(n, false)) != null))


# ---- the window ----

func _build_window() -> bool:
	if _win_root != null:
		return true
	_win = UiDialog.new(storage, ui)
	_win.linked = true
	_win.templates_by_hash = true
	_win_root = _win.build(WINDOW)
	add_child(_win_root)
	if _win.main == null:
		current = -1
		return false
	for pair in [["KBM_Left_Button", func(): turn(-1)], ["KBM_Right_Button", func(): turn(1)], ["Close_Button", close]]:
		var b = _win.nodes.get(pair[0])
		if b is BaseButton:
			b.pressed.connect(pair[1])
	for n in ["Left_Trigger", "Right_Trigger", "Console_Prompts", "complex_tutorial_cutscene_display"]:
		if _win.nodes.has(n):
			_win.nodes[n].visible = false
	var host: Control = _win.nodes.get("complex_tutorial_static_display")
	if host != null:
		_picture = TextureRect.new()
		_picture.set_meta("ui_piece", true)
		_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		host.add_child(_picture)
	return true


func turn(by: int) -> void:
	var n := tutorials.slides_of(current).size() if current > 0 else 0
	if n > 1:
		slide = clampi(slide + by, 0, n - 1)
		_fill_window()


func _fill_window() -> void:
	var f: Dictionary = tutorials.all[current]
	var shown_slides := tutorials.slides_of(current)
	var i: int = shown_slides[slide] if slide < shown_slides.size() else 0
	_say(_win, _win.nodes.get("complex_tutorial_header"), f.title)
	_say(_win, _win.nodes.get("complex_tutorial_bodytext"), tutorials.text_of(current, i, pad()))
	var count = _win.nodes.get("complex_tutorial_slide_value")
	if count is Label:
		count.text = String(storage.text(TEXTS, "TutorialSlideValue")).replace("{s1}", str(slide + 1)).replace("{s2}", str(shown_slides.size()))
		count.visible = shown_slides.size() > 1
	if _picture != null:
		_picture.texture = _win.image(int(f.slides[i].image)) if i < f.slides.size() and int(f.slides[i].image) != 0 else null
	for pair in [["KBM_Left_Button", slide > 0], ["KBM_Right_Button", slide < shown_slides.size() - 1]]:
		if _win.nodes.has(pair[0]):
			_win.nodes[pair[0]].visible = pair[1]
	var k := _k()
	_win_root.scale = Vector2(k, k)
	_win_root.visible = true
	_win.relayout(_win_root, Vector2(size.x / k, UiDialog.DESIGN.y))


func _input(e: InputEvent) -> void:
	if current <= 0 or not visible or not tutorials.all[current].window:
		return
	if e.is_action_pressed("ui_cancel"):
		close()
	elif e.is_action_pressed("ui_left"):
		turn(-1)
	elif e.is_action_pressed("ui_right"):
		turn(1)
	else:
		return
	get_viewport().set_input_as_handled()
