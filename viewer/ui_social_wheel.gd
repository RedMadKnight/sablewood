extends Control
# The action wheel with the emotes: the game's dialog SocialWheel (249227), its templates Wheel_<n>_Template (three wheels) and
# Wheel_Input_<1..8>_Template (the places, "Wheel_Input_Emote" with the emote's pictures). The mouse wheel turns to the next one; a click
# plays the emote, the right button asks for another one there (OURS: the game has a window of its own for it, 487986).

signal chosen(emote: int)
signal asked(place: int)

const UiDialog = preload("res://viewer/ui_dialog.gd")
const Collections = preload("res://viewer/collections.gd")
const DIALOG := 249227

var book: Collections
var storage
var ui
var at := 0
var _dlg: UiDialog
var _root: Control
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


func _build() -> bool:
	if _root == null:
		_dlg = UiDialog.new(storage, ui)
		_dlg.linked = true
		_dlg.templates_by_hash = true
		_root = _dlg.build(DIALOG)
		add_child(_root)
		var eater = _dlg.nodes.get("ClickEater")
		if eater is BaseButton:
			eater.pressed.connect(close)
	return _dlg.nodes.get("NewSocialWheel_Main") is Control


func _fill() -> void:
	var host: Control = _dlg.nodes["NewSocialWheel_Main"]
	if _wheel != null:
		host.remove_child(_wheel)
		_wheel.queue_free()
	_wheel = _dlg.instance_template("Wheel_%d_Template" % (at + 1))
	if _wheel == null:
		return
	_wheel.visible = true
	host.visible = true
	host.add_child(_wheel)
	var ring: Control = _wheel.find_child("Wheel_%d_Container" % (at + 1), true, false)
	for i in Collections.PLACES:
		var one := _dlg.instance_template("Wheel_Input_%d_Template" % (i + 1))
		if one == null or ring == null:
			continue
		one.visible = true
		ring.add_child(one)
		for c in one.get_children():
			if c is Control and not c.has_meta("ui_piece"):
				c.visible = c.name == "Wheel_Input_Emote"
		_place(one.find_child("Wheel_Input_Emote", true, false), at * Collections.PLACES + i)
	var k := maxf(0.01, size.y / UiDialog.DESIGN.y)
	_root.scale = Vector2(k, k)
	_dlg.relayout(_root, Vector2(size.x / k, UiDialog.DESIGN.y))


func _place(b, place: int) -> void:
	if not (b is BaseButton):
		return
	var mark = b.find_child("Player2Player_Interact", true, false)
	if mark is Control:
		mark.visible = false
	var id := book.emote_at(place)
	var e: Dictionary = book.emotes.get(id, {})
	var tr := TextureRect.new()
	tr.set_meta("ui_piece", true)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(tr)
	b.tooltip_text = String(e.get("name", storage.text(252451, "Empty")))
	if not e.is_empty():
		tr.texture = _dlg.image(int(e.normal))
		b.mouse_entered.connect(func(): tr.texture = _dlg.image(int(e.hover)))
		b.mouse_exited.connect(func(): tr.texture = _dlg.image(int(e.normal)))
	b.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed:
			if ev.button_index == MOUSE_BUTTON_LEFT and not e.is_empty():
				close()
				chosen.emit(id)
			elif ev.button_index == MOUSE_BUTTON_RIGHT:
				close()
				asked.emit(place))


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
