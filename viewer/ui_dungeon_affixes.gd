extends Control
# The affixes of the dungeon the hero is in, as the game's map lists them: the Map dialog (4015), its stack Dungeon_Affixes filled
# with one Dungeon_Affix (title, bullet, details) for each. The place, the width and the spacing are the stack's own.
# OURS: there is no map here, so the list stands by itself: for rules "dungeons.list_seconds" after he enters, and by the key
# "panel.key_dungeon_affixes".

const UiDialog = preload("res://viewer/ui_dialog.gd")
const Rules = preload("res://viewer/rules.gd")
const DIALOG := 4015
const STACK := "Dungeon_Affixes"
const TEMPLATE := "Dungeon_Affix"

var storage
var ui
var lines := []                    # [name, description]
var _dlg: UiDialog
var _root: Control
var _spot := Rect2(40, 114, 600, 0)
var _gap := 8.0
var _left := 0.0


func setup(p_storage, p_ui) -> void:
	storage = p_storage
	ui = p_ui
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func is_open() -> bool:
	return visible


func close() -> void:
	visible = false
	_left = 0.0


## Another dungeon's list; shown for a while.
func tell(p_lines: Array) -> void:
	lines = p_lines
	close()
	_left = Rules.num("dungeons.list_seconds", 12.0) if not lines.is_empty() else 0.0


func open() -> void:
	if not lines.is_empty() and _fill():
		visible = true
		_left = INF


func _process(dt: float) -> void:
	if _left <= 0.0:
		return
	if not visible:
		if Game.busy or not _fill():      # (the worker reads: the records may not be asked now)
			return
		visible = true
	_left -= dt
	if _left <= 0.0:
		close()


func _build() -> bool:
	if _root != null:
		return true
	_dlg = UiDialog.new(storage, ui)
	_dlg.linked = true
	_dlg.templates_by_hash = true
	_dlg.dialog = _dlg._dialog_of(DIALOG)       # the whole map is not built for it
	_dlg.dialog_id = DIALOG
	var one := _dlg.instance_template(TEMPLATE)
	if one == null:
		return false
	one.queue_free()
	_spot = Rect2(UiDialog.record_num(storage, DIALOG, STACK, "nLeft", _spot.position.x), UiDialog.record_num(storage, DIALOG, STACK, "nTop", _spot.position.y),
		UiDialog.record_num(storage, DIALOG, STACK, "nWidth", _spot.size.x), 0)
	_gap = UiDialog.record_num(storage, DIALOG, STACK, "nStackSpacing", _gap)
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	return true


func _fill() -> bool:
	if not _build():
		return false
	for c in _root.get_children():
		_root.remove_child(c)
		c.queue_free()
	var k := maxf(0.01, size.y / UiDialog.DESIGN.y)
	_root.scale = Vector2(k, k)
	var y := _spot.position.y
	for l in lines:
		var one := _dlg.instance_template(TEMPLATE)
		_root.add_child(one)
		one.visible = true
		_dlg.rich_text(one.find_child("Dungeon_Affix_Title", true, false), String(l[0]))
		_dlg.rich_text(one.find_child("Dungeon_Affix_Details", true, false), String(l[1]))
		_dlg._place(one, {}, Vector2(_spot.size.x, UiDialog.DESIGN.y))
		one.position = Vector2(_spot.position.x, y)
		y += one.size.y + _gap
	return true
