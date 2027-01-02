extends Control
# The action wheel with the emotes: the game's dialog SocialWheel (249227), its three wheels (Wheel_1 to Wheel_3 of WheelSet_PageRoot) with
# the places Wheel_Input_1 to 8 ("Wheel_Input_Emote", the emote's picture where its tIcon stands). The mouse wheel turns to the next one; a
# click plays the emote, the right button asks for another one there, the button under the wheel for the first place's (OURS: the game has a
# window of its own for it, 487986).

signal chosen(emote: int)
signal asked(place: int)

const UiDialog = preload("res://viewer/ui_dialog.gd")
const Collections = preload("res://viewer/collections.gd")
const DIALOG := 249227
const TEXTS := 252451

var book: Collections
var storage
var ui
var at := 0
var _dlg: UiDialog
var _root: Control
var _made := []                  # make_window's, until the window is built of it
var _wheel: Control


func setup(p_storage, p_ui, p_book) -> void:
	storage = p_storage
	ui = p_ui
	book = p_book
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func is_open() -> bool:
	return visible


func close() -> void:
	visible = false


func open() -> void:
	if book.emotes.is_empty() or not _build():
		return
	visible = true
	_fill()

## The window read and made out of the tree: seconds, so player_progress.gd asks the worker for it. [] when it stands already.
func make_window() -> Array:
	if _root != null:
		return []
	var d := UiDialog.new(storage, ui)
	d.linked = true
	d.templates_by_hash = true
	d.points = {"Wheel_Inputs": true}
	# HYPOTHESIS: leftovers: an nBottom of 28 in a row 34 high (the left one has 0), an nRight of 200 in a row 200 wide
	d.patch = {"SocialWheel_Nav-Right_Text": {"nBottom": 0.0}, "SocialWheel_Nav-Right_MKB-Input": {"nRight": 0.0, "nBottom": 0.0},
		"SocialWheel_Nav-Left_MKB-Input": {"nRight": 0.0, "nBottom": 0.0}}
	return [d, d.build(DIALOG)]


func take_window(made: Array) -> void:
	if _root == null and _made.is_empty():
		_made = made
	else:
		made[1].free()


func _build() -> bool:
	if _root == null:
		if _made.is_empty():
			_made = make_window()
		_dlg = _made[0]
		_root = _made[1]
		_dlg.wire_sounds()
		add_child(_root)
		var eater = _dlg.nodes.get("ClickEater")
		if eater is BaseButton:
			eater.pressed.connect(close)
		for w in Collections.WHEELS:
			_ready_wheel(w)
	return _at_wheel(0) != null


# The dialog's own wheel of that number (WheelSet_PageRoot's Wheel_1 to Wheel_3); all but one of them are off.
func _at_wheel(w: int) -> Control:
	var host = _dlg.nodes.get("NewSocialWheel_Main")
	return host.find_child("Wheel_%d" % (w + 1), true, false) as Control if host is Control else null


func _ready_wheel(w: int) -> void:
	var one := _at_wheel(w)
	if one == null:
		return
	for i in Collections.PLACES:
		var place := one.find_child("Wheel_Input_%d" % (i + 1), true, false)
		for c in place.get_children() if place != null else []:
			if c is Control and not c.has_meta("ui_piece"):
				c.visible = c.name == "Wheel_Input_Emote"
		var b = place.find_child("Wheel_Input_Emote", true, false) if place != null else null
		if b is BaseButton:
			b.gui_input.connect(_pressed.bind(w * Collections.PLACES + i))
			var mark = b.find_child("Player2Player_Interact", true, false)
			if mark is Control:
				mark.visible = false
	for side in ["Left", "Right"]:      # the mouse wheel's picture beside the name of the wheel it turns to
		for l in one.find_children("SocialWheel_Nav-%s_MKB-Input" % side, "Label", true, false):
			_dlg.rich_text(l, String(storage.text(TEXTS, "KBMScrollDown" if side == "Right" else "KBMScrollUp")))
			l.visible = l.has_meta("rich")
	for b in one.find_children("SocialWheel_Nav_Edit_Instructions_KBM", "BaseButton", true, false):
		b.pressed.connect(func():
			close()
			asked.emit(at * Collections.PLACES))
	for b in one.find_children("Wheel_CloseButton", "BaseButton", true, false):
		b.pressed.connect(close)


func _fill() -> void:
	_dlg.nodes["NewSocialWheel_Main"].visible = true
	_wheel = _at_wheel(at)
	for w in Collections.WHEELS:
		var one := _at_wheel(w)
		if one != null:
			one.visible = w == at
	for i in Collections.PLACES:
		var place := _wheel.find_child("Wheel_Input_%d" % (i + 1), true, false)
		var b = place.find_child("Wheel_Input_Emote", true, false) if place != null else null
		if b is BaseButton:
			var e: Dictionary = book.emotes.get(book.emote_at(at * Collections.PLACES + i), {})
			b.tooltip_text = String(e.get("name", storage.text(TEXTS, "Empty")))
			_picture(b, at * Collections.PLACES + i)
	var k := maxf(0.01, size.y / UiDialog.DESIGN.y)
	_root.scale = Vector2(k, k)
	_dlg.relayout(_root, Vector2(size.x / k, UiDialog.DESIGN.y))


# The emote's pictures (hImageNormal, hImageHover, hImageDisabled) where the button's record has its own (tIcon: nButtonIconWidth and
# nButtonIconHeight, in the slice's middle): its faces, for the button puts the one of its state there each time it is drawn.
func _picture(b: BaseButton, place: int) -> void:
	var e: Dictionary = book.emotes.get(book.emote_at(place), {})
	var icon = b.get_node_or_null("Icon")
	if not (icon is TextureRect) or not icon.has_meta("faces"):
		return
	var look := func(k: String) -> Texture2D: return _dlg.image(int(e[k])) if int(e.get(k, 0)) != 0 else null
	var faces: Dictionary = icon.get_meta("faces")
	faces[BaseButton.DRAW_NORMAL] = look.call("normal")
	faces[BaseButton.DRAW_DISABLED] = look.call("disabled")
	for m in [BaseButton.DRAW_HOVER, BaseButton.DRAW_PRESSED, BaseButton.DRAW_HOVER_PRESSED]:
		faces[m] = look.call("hover")
	icon.texture = faces[b.get_draw_mode()]
	b.queue_redraw()


func _pressed(ev: InputEvent, place: int) -> void:
	if not (ev is InputEventMouseButton) or not ev.pressed:
		return
	var id := book.emote_at(place)
	if ev.button_index == MOUSE_BUTTON_LEFT and book.emotes.has(id):
		close()
		chosen.emit(id)
	elif ev.button_index == MOUSE_BUTTON_RIGHT:
		close()
		asked.emit(place)


func _input(e: InputEvent) -> void:
	if not visible:
		return
	if e.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
	elif e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_UP]:
		at = posmod(at + (1 if e.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1), Collections.WHEELS)
		_fill()
		get_viewport().set_input_as_handled()
