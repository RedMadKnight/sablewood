# A sign one can read: a gizmo of type 98 (SignGizmoData) shows its own text "NoticeSignText" (string list of the actor)
# in the game's window Signs (dialog 522411). It closes by its button, by Escape, and when the hero walks off (OURS).
extends Control

const UiDialog = preload("res://viewer/ui_dialog.gd")
const GameText = preload("res://viewer/game_text.gd")
const Rules = preload("res://viewer/rules.gd")
const SIGNS := 522411
const FILLED_BY_PLAY := ["CustomImage", "AudioIndicator"]   # a picture and a voice, which few signs have

var hero = null
var _dialog = null
var _root: Control = null
var _at = null          # the sign's node


## The text of a sign, "" for an actor that is none. Reads the records: not beside the worker.
static func text_of(storage, actor: int) -> String:
	return GameText.plain(String(storage.text(actor, "NoticeSignText"))) if actor > 0 else ""


func show_sign(storage, ui, node: Node3D, text: String) -> void:
	if _root == null:
		_dialog = UiDialog.new(storage, ui)
		for n in FILLED_BY_PLAY:
			_dialog.hidden[n] = true
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root = _dialog.build(SIGNS)
		if _root == null:
			return
		add_child(_root)
		var b = _dialog.nodes.get("CloseButton")
		if b is BaseButton:
			b.pressed.connect(close)
	var l = _dialog.nodes.get("TextDescription")
	if l is Label:
		l.text = text
	_at = node
	var k := size.y / UiDialog.DESIGN.y
	_root.scale = Vector2(k, k)
	_dialog.relayout(_root, Vector2(size.x / k, UiDialog.DESIGN.y))
	_root.visible = true


func is_open() -> bool:
	return _root != null and _root.visible


func close() -> void:
	_at = null
	if _root != null:
		_root.visible = false


func _process(_dt: float) -> void:
	if is_open() and (hero == null or not is_instance_valid(hero) or not is_instance_valid(_at)
			or hero.position.distance_to((_at as Node3D).position) > Rules.num("world.sign_leaves", 6.0)):
		close()


func _input(e: InputEvent) -> void:
	if is_open() and e.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
