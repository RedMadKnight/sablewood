extends Control
# The hero's statistics beside the character's panel: the game's template Template_Stat_Flyout of InventoryGrid (157080), its groups and rows
# the templates CategoryItem and row of CharacterDetails (3953), as the list's hItemTemplate names them. The rows' values: hero_numbers.gd.
# It stands where the panel's Inventory_Info_Flyout has it (nRight 750 of the panel, centred, nTop 8) and is opened by the panel's button
# "statistics and materials" (MaterialsButton). docs/11_ui.md "The hero's statistics".
# OURS: every group is open at first and stays as it was left; the list scrolls in a container of ours.
# The other of its two tabs (Flyout_Tabs_Stack: Stats_Radio, Materials_Radio) is the list of the materials he has, by kinds: materials.gd,
# drawn with the templates Template_Material_Category_Header and Template_Material_Entry. OURS: a material blinks as new (Materials_New_Icon,
# and the tab's new_icon_materials) when it came since the tab was last looked at, as long as the game runs.
# NOT DRAWN: the effects that run (character_activeEffects).

signal showed(c: Control, item: int)       # the mouse is over a material
signal told(c: Control, text: String)      # the mouse is over a row: its tooltip, "" when it left

const UiDialog = preload("res://viewer/ui_dialog.gd")
const HeroNumbers = preload("res://viewer/hero_numbers.gd")
const Materials = preload("res://viewer/materials.gd")
const Guide = preload("res://viewer/ui_guide.gd")
const DIALOG := 157080
const ROWS := 3953
const TEMPLATE := "Template_Stat_Flyout"
const PLACE := "Inventory_Info_Flyout"      # the control of the panel that holds the template
const NOT_DRAWN := ["Flyout_Close_Prompt", "Flyout_InactiveOverlay", "Stat_Flyout_PanelOverlay", "statdetailswindow_text"]

var numbers: HeroNumbers
var _dlg: UiDialog
var _box: Control
var _list: VBoxContainer
var _shut := {}            # a group's title -> folded
var _stale := false
var materials := false     # which tab is shown
var _mats: VBoxContainer
var _looked := {}          # the materials that were there when their tab was last looked at: item -> true
var _new := {}             # those that came since
var _storage


func setup(storage, ui, inventory) -> bool:
	visible = false
	mouse_filter = MOUSE_FILTER_IGNORE
	_storage = storage
	numbers = HeroNumbers.new(storage, inventory)
	for m in _held():
		_looked[m] = true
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
	for n in NOT_DRAWN:
		var c = _box.find_child(n, true, false)
		if c is Control:
			c.visible = false
	var b = _box.find_child("Flyout_Close_Button", true, false)
	if b is BaseButton:
		b.pressed.connect(close)
	_list = Guide._scroller(_box.find_child("Stats_Scrollbox", true, false))
	_mats = Guide._scroller(_box.find_child("Mats_Scrollbox", true, false))
	for t in [["Stats_Radio", false], ["Materials_Radio", true]]:
		var tab = _box.find_child(t[0], true, false)
		if tab is BaseButton:
			tab.pressed.connect(turn.bind(t[1]))
	inventory.changed.connect(func():
		if visible and not _stale:
			_stale = true
			_fill.call_deferred())
	return _list != null and _mats != null


## Shows the statistics or the materials.
func turn(to_materials: bool) -> void:
	if materials and not to_materials:
		_new.clear()
	materials = to_materials
	told.emit(null, "")
	_fill()


func _held() -> Array:
	var out := []
	for k in Materials.kinds(_storage):
		for m in k[1]:
			if Materials.count(numbers.inventory.currencies, m[0], m[1]) > 0:
				out.append(m[0])
	return out


func is_open() -> bool:
	return visible


func close() -> void:
	visible = false
	if materials:
		_new.clear()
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
	for m in _held():
		if not _looked.has(m):
			_looked[m] = true
			_new[m] = true
	for t in [["Stats_Radio", "Stats_Container", not materials], ["Materials_Radio", "Mats_Container", materials]]:
		var tab = _box.find_child(t[0], true, false)
		if tab is BaseButton:
			tab.set_pressed_no_signal(t[2])
	(_list.get_parent().get_parent() as Control).visible = not materials
	(_box.find_child("Mats_Container", true, false) as Control).visible = materials
	var mark = _box.find_child("new_icon_materials", true, false)
	if mark is Control:
		mark.visible = not _new.is_empty() and not materials
	if materials:
		_fill_materials()
		return
	var sc := _list.get_parent() as ScrollContainer
	var was := sc.scroll_vertical
	Guide._empty(_list)
	var width := sc.size.x
	for g in numbers.groups():
		_group(_list, "CategoryItem", ROWS, String(g.title), g.rows.map(func(r): return _row(r, width)), width)
	sc.set_deferred("scroll_vertical", was)


# A strip with a title that folds, and its rows below it.
func _group(list: VBoxContainer, template: String, dialog: int, title: String, rows: Array, width: float) -> void:
	var c := _dlg.instance_template(template, "", dialog)
	if c == null:
		return
	c.visible = true
	list.add_child(c)
	_dlg.rich_text(c.find_child("Category_Text", true, false), title)
	var stack := c.find_child("stackpanel", true, false) as Control
	for r in rows:
		stack.add_child(r)
	stack.visible = not _shut.get(title, false)
	for n in ["CheckBox", "Expand_Button"]:
		var b = c.find_child(n, true, false)
		if b is BaseButton:
			b.toggle_mode = true
			b.set_pressed_no_signal(stack.visible)
			b.pressed.connect(func():
				_shut[title] = not _shut.get(title, false)
				_fill.call_deferred())
	var arrow = c.find_child("Expand_Button", true, false)
	if arrow is Button:      # its named style is a check box of the wardrobe with words of its own; its picture is square (120 x 120)
		arrow.text = ""
		var n: Dictionary = arrow.get_meta("ui_style").num
		n["eResizeToFit"] = 0
		n["nWidth"] = float(n.get("nHeight", 50.0))
	_enclose(c.find_child("CheckBox", true, false), width)
	c.custom_minimum_size = _dlg._place(c, {}, Vector2(width, 0.0))


func _fill_materials() -> void:
	if not Game.worker_free():      # names and pictures are read here
		get_tree().process_frame.connect(_fill, CONNECT_ONE_SHOT)
		return
	var sc := _mats.get_parent() as ScrollContainer
	var was := sc.scroll_vertical
	Guide._empty(_mats)
	var width := sc.size.x
	var items = numbers.inventory.items
	for g in Materials.groups(_storage, items, numbers.inventory.currencies):
		_group(_mats, "Template_Material_Category_Header", DIALOG, String(g.title), g.rows.map(func(r): return _material(r, items, width)), width)
	sc.set_deferred("scroll_vertical", was)


func _material(r: Dictionary, items, width: float) -> Control:
	var c := _dlg.instance_template("Template_Material_Entry", "", DIALOG)
	c.visible = true
	_dlg.rich_text(c.find_child("Material_Name", true, false), String(r.name))
	_dlg.rich_text(c.find_child("Material_Value", true, false), HeroNumbers.written(r.count, 0, false, true))
	var icon := c.find_child("Material_Icon", true, false) as Control
	var tex: Texture2D = items.icon_texture(items.icon_for(r.item, numbers.inventory.class_sno))
	if icon != null and tex != null:
		for k in icon.get_children():
			if k.has_meta("ui_piece") or k is TextureRect:
				k.visible = false
		var at := TextureRect.new()
		at.texture = tex
		at.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		at.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		at.mouse_filter = MOUSE_FILTER_IGNORE
		at.set_meta("ui_piece", true)
		icon.add_child(at)
	var fresh = c.find_child("Materials_New_Icon", true, false)
	if fresh is Control:
		fresh.visible = _new.has(r.item)
	var back := c.find_child("Material_Entry_BG", true, false) as Control
	_enclose(back, width)
	var s: Dictionary = (back.get_meta("ui_style") as Dictionary).num
	s["nHeight"] = maxf(float(s.nHeight), float(s.get("nMinHeight", 0.0)))
	_enclose(c, width)
	for k in c.find_children("*", "Control", true, false):
		k.mouse_filter = MOUSE_FILTER_PASS if k == back else MOUSE_FILTER_IGNORE
	back.mouse_entered.connect(func(): showed.emit(c, int(r.item)))
	back.mouse_exited.connect(func(): told.emit(null, ""))
	return c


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
