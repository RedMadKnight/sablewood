extends Control
# The notices at the screen's left edge: the game's dialog Panel_Notifications (592496), its template Panel_Notification_Template_Left
# (Header_Text, BodyText), under "NotificationContainer". One after another; how long each stands is OURS ("achievements.notice_seconds").

const UiDialog = preload("res://viewer/ui_dialog.gd")
const Rules = preload("res://viewer/rules.gd")
const DIALOG := 592496
const TEMPLATE := "Panel_Notification_Template_Left"

var storage
var ui
var waiting: Array = []
var showing: Control = null
var _dlg: UiDialog
var _root: Control
var _left := 0.0


func setup(p_storage, p_ui) -> void:
	storage = p_storage
	ui = p_ui
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func say(head: String, text: String) -> void:
	if waiting.size() < 20:
		waiting.append([head, text])


func _process(dt: float) -> void:
	if showing != null:
		_left -= dt
		showing.modulate.a = clampf(_left / 0.5, 0.0, 1.0)
		if _left > 0.0:
			return
		showing.queue_free()
		showing = null
	if waiting.is_empty() or Game.busy or not _build():
		return
	var w: Array = waiting.pop_front()
	var host: Control = _dlg.nodes.get("NotificationStackLeft")
	showing = _dlg.instance_template(TEMPLATE)
	if showing == null:
		return
	showing.visible = true
	host.add_child(showing)
	_dlg.rich_text(showing.find_child("Header_Text", true, false), String(w[0]))
	_dlg.rich_text(showing.find_child("BodyText", true, false), String(w[1]))
	var k := maxf(0.01, size.y / UiDialog.DESIGN.y)
	_root.scale = Vector2(k, k)
	_dlg.relayout(_root, Vector2(size.x / k, UiDialog.DESIGN.y))
	_left = Rules.num("achievements.notice_seconds", 6.0)


func _build() -> bool:
	if _root == null:
		_dlg = UiDialog.new(storage, ui)
		_dlg.linked = true
		_root = _dlg.build(DIALOG)
		_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_root)
	return _dlg.nodes.has("NotificationStackLeft")
