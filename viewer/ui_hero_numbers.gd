extends Control
# The hero's statistics beside the character's panel: the game's template Template_Stat_Flyout of InventoryGrid (157080), its groups and rows
# the templates CategoryItem and row of CharacterDetails (3953), as the list's hItemTemplate names them. The rows' values: hero_numbers.gd.
# It stands where the panel's Inventory_Info_Flyout has it (nRight 750 of the panel, centred, nTop 8) and is opened by the panel's button
# "statistics and materials" (MaterialsButton). docs/11_ui.md "The hero's statistics".
# OURS: every group is open at first and stays as it was left; the list scrolls in a container of ours.
# NOT DRAWN: the tab of the materials (Materials_Radio, Mats_Container) and the tabs with it, the effects that run (character_activeEffects).

signal told(c: Control, text: String)      # the mouse is over a row: its tooltip, "" when it left

const UiDialog = preload("res://viewer/ui_dialog.gd")
const HeroNumbers = preload("res://viewer/hero_numbers.gd")
const Guide = preload("res://viewer/ui_guide.gd")
const DIALOG := 157080
const ROWS := 3953
const TEMPLATE := "Template_Stat_Flyout"
const PLACE := "Inventory_Info_Flyout"      # the control of the panel that holds the template
const WITH_MATERIALS := ["Stat_Flyout_Tabs", "Mats_Container", "Flyout_Close_Prompt", "Flyout_InactiveOverlay", "Stat_Flyout_PanelOverlay", "statdetailswindow_text"]

var numbers: HeroNumbers
var _dlg: UiDialog
var _box: Control
var _list: VBoxContainer
var _shut := {}            # a group's title -> folded
var _stale := false


func setup(storage, ui, inventory) -> bool:
	visible = false
	mouse_filter = MOUSE_FILTER_IGNORE
	numbers = HeroNumbers.new(storage, inventory)
	_dlg = UiDialog.new(storage, ui)
	_dlg.linked = true
	_dlg.templates_by_hash = true
	_dlg.dialog = _dlg._dialog_of(DIALOG)
	_dlg.dialog_id = DIALOG
	_box = _dlg.instance_template(TEMPLATE)
	if _box == null:
		return false
	add_child(_box)
	_box.visible = true
	for n in WITH_MATERIALS:
		var c = _box.find_child(n, true, false)
		if c is Control:
			c.visible = false
	var b = _box.find_child("Flyout_Close_Button", true, false)
	if b is BaseButton:
		b.pressed.connect(close)
	_list = Guide._scroller(_box.find_child("Stats_Scrollbox", true, false))
	inventory.changed.connect(func():
		if visible and not _stale:
			_stale = true
			_fill.call_deferred())
	return _list != null


func is_open() -> bool:
	return visible


func close() -> void:
	visible = false
	told.emit(null, "")


## `panel`: the panel's size in the design's pixels; the place of PLACE in it is given by `at` (its style's numbers).
func open(panel: Vector2, at: Dictionary) -> void:
	if _list == null:
		return
	visible = true
	var s: Dictionary = _box.get_meta("ui_style")
	for k in ["nTop", "nRight", "eVerticalAnchoring", "eHorizontalAnchoring"]:
		if at.has(k):
			s.num[k] = at[k]
	_dlg._place(_box, {}, panel)
	_fill()


func _fill() -> void:
	_stale = false
	if not visible:
		return
	var sc := _list.get_parent() as ScrollContainer
	var was := sc.scroll_vertical
	Guide._empty(_list)
	var width := sc.size.x
	for g in numbers.groups():
		var c := _dlg.instance_template("CategoryItem", "", ROWS)
		if c == null:
			return
		c.visible = true
		_list.add_child(c)
		_dlg.rich_text(c.find_child("Category_Text", true, false), String(g.title))
		var stack := c.find_child("stackpanel", true, false) as Control
		for r in g.rows:
			stack.add_child(_row(r, width))
		stack.visible = not _shut.get(g.title, false)
		for n in ["CheckBox", "Expand_Button"]:
			var b = c.find_child(n, true, false)
			if b is BaseButton:
				b.toggle_mode = true
				b.set_pressed_no_signal(stack.visible)
				b.pressed.connect(func():
					_shut[g.title] = not _shut.get(g.title, false)
					_fill.call_deferred())
		var arrow = c.find_child("Expand_Button", true, false)
		if arrow is Button:      # its named style is a check box of the wardrobe with words of its own; its picture is square (120 x 120)
			arrow.text = ""
			var n: Dictionary = arrow.get_meta("ui_style").num
			n["eResizeToFit"] = 0
			n["nWidth"] = float(n.get("nHeight", 50.0))
		_enclose(c.find_child("CheckBox", true, false), width)
		c.custom_minimum_size = _dlg._place(c, {}, Vector2(width, 0.0))
	sc.set_deferred("scroll_vertical", was)


# A button as high as what it encloses (bEncloseChildren; the group's strip has no size of its own at all: HYPOTHESIS, the same there),
# which the dialogs' builder does for windows alone.
func _enclose(b: Control, width: float) -> void:
	var s: Dictionary = b.get_meta("ui_style")
	var high := 0.0
	for k in b.get_children():
		if k is Control and k.visible and k.has_meta("ui_style"):
			var ks: Dictionary = k.get_meta("ui_style")
			var n: Dictionary = ks.num
			var own := float(n.get("nHeight", 0.0))
			if own <= 0.0:
				own = _dlg._content_size(k, ks, Vector2(width - float(n.get("nLeft", 0.0)) - float(n.get("nRight", 0.0)), 0.0)).y
			high = maxf(high, own)
	s.num["nHeight"] = high


func _row(r: Dictionary, width: float) -> Control:
	var c := _dlg.instance_template("row", "", ROWS)
	c.visible = true
	_dlg.rich_text(c.find_child("name", true, false), String(r.name))
	var v := c.find_child("val", true, false) as Label
	if r.color != null:
		v.add_theme_color_override("font_color", r.color)
	_dlg.rich_text(v, String(r.value))
	var pin = c.find_child("Material_Pin", true, false)
	if pin is Control:
		pin.visible = false
	_enclose(c, width)
	c.mouse_filter = MOUSE_FILTER_PASS
	c.mouse_entered.connect(func(): told.emit(c, String(r.tip)))
	c.mouse_exited.connect(func(): told.emit(null, ""))
	return c
