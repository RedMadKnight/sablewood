extends Control
# The game guide: the game's window GameGuide (1800352) with the tutorials that have a page in it, by GlobalGameGuideData's
# chapters (docs/11_progress.md). On the left the chapters (template Main_Category_TreeFolder) and their parts
# (Secondary_Category), on the right each tutorial of the part (ListItem_Entry): its header, its words, its slides' pictures
# (Image_Text_Stack). The lists scroll in containers of ours, at the places the record gives its boxes.

const UiDialog = preload("res://viewer/ui_dialog.gd")
const Rules = preload("res://viewer/rules.gd")
const Tutorials = preload("res://viewer/tutorials.gd")
const GameText = preload("res://viewer/game_text.gd")
const DIALOG := 1800352
const TEXTS := 1805296

var tutorials: Tutorials
var storage
var ui
var part := Vector2i(-1, -1)      # chapter, part shown
var _dlg: UiDialog
var _root: Control
var _left: VBoxContainer
var _right: VBoxContainer
var _open_chapter := 0
var _made := []                  # make_window's, until the window is built of it


func setup(p_storage, p_ui, p_tutorials) -> void:
	storage = p_storage
	ui = p_ui
	tutorials = p_tutorials
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func is_open() -> bool:
	return visible


func open() -> void:
	if tutorials.guide.is_empty() or not _build():
		return
	visible = true
	var k := size.y / UiDialog.DESIGN.y
	_root.scale = Vector2(k, k)
	_dlg.relayout(_root, Vector2(size.x / k, UiDialog.DESIGN.y))
	if part.x < 0:
		part = Vector2i.ZERO
	_fill_left()
	_fill_right()


func close() -> void:
	visible = false


## The window read and made out of the tree: seconds, so player_progress.gd asks the worker for it. [] when it stands already.
func make_window() -> Array:
	if _root != null:
		return []
	var d := UiDialog.new(storage, ui)
	d.linked = true
	d.templates_by_hash = true
	d.grows = true
	# a tutorial is as wide as its list and as high as its words (HYPOTHESIS: bEncloseChildren stands beside a size of 1200 by 300, the
	# list is 920 wide, and words and pictures go on below 300)
	d.patch = {"ListItem_Entry": {"eHorizontalAnchoring": 3.0, "nHeight": 0.0}}
	var all := d.build(DIALOG)
	for t in ["Main_Category_TreeFolder", "Secondary_Category", "ListItem_Entry", "Image_Text_Stack"]:      # (their pictures are read now)
		var one := d.instance_template(t)
		if one != null:
			one.free()
	return [d, all]


func take_window(made: Array) -> void:
	if _root == null and _made.is_empty():
		_made = made
	else:
		made[1].free()


func _build() -> bool:
	if _root != null:
		return true
	if _made.is_empty():
		_made = make_window()
	_dlg = _made[0]
	_root = _made[1]
	_dlg.wire_sounds()
	add_child(_root)
	if _dlg.main == null:
		return false
	for n in ["Content_Info", "Filter_DropdownBox", "Filter_DropDown_New", "Scrollbar", "TopCategory", "Hotkey_Escape"]:
		if _dlg.nodes.has(n):
			_dlg.nodes[n].visible = false
	_say_title(_dlg.nodes.get("NavBar"), _title())
	_left = _scroller(_dlg.nodes.get("Categories_ScrollBox"))
	_right = _scroller(_dlg.nodes.get("Content_List"))
	return _left != null and _right != null


# The window's title (NavBar's ListTitle_Text, which the record gives the guide's own name).
func _title() -> String:
	return String(storage.text(TEXTS, "GameGuide"))


# The line over the list on the right (Content_Header_BG: its ListTitle_Text is on, and has no text of its own): what was chosen on the left.
func _say_heading(text: String) -> void:
	_say_title(_dlg.nodes.get("Content_Header_BG"), text)


func _say_title(under, text: String) -> void:
	var l = under.find_child("ListTitle_Text", true, false) if under is Control else null
	if l is Label:
		_dlg.rich_text(l, text)
		_dlg.relayout(_root, _root.size)


static func _scroller(host) -> VBoxContainer:
	if not (host is Control):
		return null
	host.visible = true
	var sc := ScrollContainer.new()
	sc.set_meta("ui_piece", true)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	host.add_child(sc)
	sc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(box)
	return box


static func _empty(box: Container) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()


# A template of the dialog laid out `width` wide, as a row of a list.
func _row(box: Container, template: String, width: float) -> Control:
	var c := _dlg.instance_template(template)
	if c == null:
		return null
	c.visible = true
	box.add_child(c)
	c.set_meta("row_width", width)
	return c


func _settle(c: Control) -> void:
	var s := _dlg._place(c, {}, Vector2(float(c.get_meta("row_width")), 0.0))
	c.custom_minimum_size = s


func _fill_left() -> void:
	_empty(_left)
	var width := (_left.get_parent() as Control).size.x
	for i in tutorials.guide.size():
		var c: Dictionary = tutorials.guide[i]
		var row := _row(_left, "Main_Category_TreeFolder", width)
		if row == null:
			return
		_dlg.rich_text(row.find_child("Category_Header", true, false), c.name)
		var b = row.find_child("CheckBox", true, false)
		if b is BaseButton:
			b.button_pressed = i == _open_chapter
			b.pressed.connect(func():
				_open_chapter = -1 if _open_chapter == i else i
				_fill_left.call_deferred())
		_settle(row)
		if i != _open_chapter:
			continue
		for j in c.parts.size():
			var line := _row(_left, "Secondary_Category", width)
			var r = line.find_child("Secondary_Category_RadioButton", true, false)
			if r is Button:
				r.text = _dlg._plain(String(c.parts[j].name))
				r.button_pressed = part == Vector2i(i, j)
				r.pressed.connect(func():
					part = Vector2i(i, j)
					_fill_left.call_deferred()
					_fill_right.call_deferred())
			_settle(line)


func _fill_right() -> void:
	_empty(_right)
	(_right.get_parent() as ScrollContainer).scroll_vertical = 0
	var width := (_right.get_parent() as Control).size.x
	_say_heading(String(tutorials.guide[part.x].parts[part.y].name))
	for id in tutorials.guide[part.x].parts[part.y].entries:
		if tutorials.all.has(id):
			_entry(int(id), width)


func _entry(id: int, width: float) -> void:
	var f: Dictionary = tutorials.all[id]
	var row := _row(_right, "ListItem_Entry", width)
	if row == null:
		return
	_dlg.rich_text(row.find_child("Header", true, false), f.title)
	var stack: Control = row.find_child("EntriesStack", true, false)
	var said: Array = tutorials.slides_of(id) if f.window else [-1]
	for i in said:
		var text := tutorials.text_of(id, maxi(0, i), false, true)
		var one := _dlg.instance_template("Image_Text_Stack")
		one.visible = true
		stack.add_child(one)
		var l = one.find_child("Instruction_Entry_Text", true, false)
		if l is Label:
			_dlg.rich_text(l, Tutorials.with_keys(text, _dlg.storage, func(n): return _dlg.image(GameText.token_hash(n, false)) != null))
		var pic: Control = one.find_child("Entry_Image", true, false)
		if pic != null and i >= 0 and int(f.slides[i].image) != 0:
			var tr := TextureRect.new()
			tr.set_meta("ui_piece", true)
			tr.texture = _dlg.image(int(f.slides[i].image))
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			pic.add_child(tr)      # (a "ui_piece" is laid over its parent by ui_dialog.gd)
			pic.visible = true
	_settle(row)


func _input(e: InputEvent) -> void:
	if visible and e.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
