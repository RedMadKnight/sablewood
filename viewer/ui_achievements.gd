extends Control
# The achievements' window: the game's dialog Achievements (519973). On the left the summary and the categories (template
# Category_Container_Tree_Folder, their parts Secondary_Category), on the right the summary (points, the last earned) or a
# category's list (Template_AchievementContainer). Texts: AchievementsUI (520076). The lists scroll in containers of ours, at the
# places of the record's boxes; the filter is a button of ours with the game's words.

const UiDialog = preload("res://viewer/ui_dialog.gd")
const Rules = preload("res://viewer/rules.gd")
const Guide = preload("res://viewer/ui_guide.gd")
const Achievements = preload("res://viewer/achievements.gd")
const DIALOG := 519973
const TEXTS := 520076
const FILTERS := ["LegendFilterAll", "LegendFilterCompleted", "LegendFilterInProgress", "LegendFilterNotStarted"]
const REWARD_WORDS := {"title": "REWARD_TYPE_PLAYER_TITLE", "item": "REWARD_TYPE_ITEM_CACHE", "currency": "REWARD_TYPE_ITEM_CURRENCY",
	"product": "REWARD_TYPE_COSMETIC", "emblem": "REWARD_TYPE_EMBLEM"}

var book: Achievements
var storage
var ui
var part := Vector2i(-1, -1)      # category, its part; (-1, -1): the summary
var filter := 0
var _open := -1
var _wide := {}                   # achievements whose conditions are unfolded
var _dlg: UiDialog
var _root: Control
var _made := []                  # make_window's, until the window is built of it
var _left: VBoxContainer
var _list: VBoxContainer
var _recent: VBoxContainer


static func said(st, label: String, values: Array) -> String:
	var t := String(st.text(TEXTS, label))
	for i in values.size():
		t = t.replace("{s%d}" % (i + 1), str(values[i]))
	return t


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
	if book.tree.is_empty() or not _build():
		return
	visible = true
	var k := maxf(0.01, size.y / UiDialog.DESIGN.y)
	_root.scale = Vector2(k, k)
	for n in ["Summary_Content", "Achievement_Lists"]:      # both are laid out, one is shown
		_dlg.nodes[n].visible = true
	_dlg.relayout(_root, Vector2(size.x / k, UiDialog.DESIGN.y))
	_fill()


## The window read and made out of the tree: seconds, so player_progress.gd asks the worker for it. [] when it stands already.
func make_window() -> Array:
	if _root != null:
		return []
	var d := UiDialog.new(storage, ui)
	d.linked = true
	d.templates_by_hash = true
	d.grows = true      # (a card is as high as its rewards and conditions: bEncloseChildren beside an nHeight of 242)
	return [d, d.build(DIALOG)]


func take_window(made: Array) -> void:
	if _root == null and _made.is_empty():
		_made = made
	else:
		made[1].free()


func _build() -> bool:
	if _root != null:
		return _left != null and _list != null and _recent != null
	if _made.is_empty():
		_made = make_window()
	_dlg = _made[0]
	_root = _made[1]
	_dlg.wire_sounds()
	add_child(_root)
	if _dlg.main == null:
		return false
	for n in ["Filter_DropDown_New", "Filter_DropdownBox", "Achievements_Scrollbar", "SummaryButton", "Categories_StackPanel"]:
		if _dlg.nodes.has(n):
			_dlg.nodes[n].visible = false
	_left = Guide._scroller(_dlg.nodes.get("Categories_ScrollBox"))
	_list = Guide._scroller(_dlg.nodes.get("Achievements_List"))
	_recent = Guide._scroller(_dlg.nodes.get("Recent_Achievements_List"))
	var head = _dlg.nodes.get("Content_Header_BG")
	if head is Control:
		var b := Button.new()
		b.name = "Filter"
		b.set_meta("ui_piece", true)
		b.pressed.connect(func():
			filter = (filter + 1) % FILTERS.size()
			_fill.call_deferred())
		_dlg.nodes.get("Achievement_Lists").add_child(b)
	return _left != null and _list != null and _recent != null


func _fill() -> void:
	_fill_left()
	var summary := part.x < 0
	_dlg.nodes["Summary_Content"].visible = summary
	_dlg.nodes["Achievement_Lists"].visible = not summary
	var box := _recent if summary else _list
	Guide._empty(box)
	(box.get_parent() as ScrollContainer).scroll_vertical = 0
	var ids: Array
	if summary:
		var p := book.points()
		_dlg.rich_text(_dlg.nodes["Currency_Value"], said(storage, "AchievementCurrency", [p.x, p.y]))
		var many := Rules.whole("achievements.recent", 0)
		ids = book.recent(many if many > 0 else int(UiDialog.ui_globals(storage).get("nMaxRecentAchievements", 10)))
	else:
		var c: Dictionary = book.tree[part.x]
		var own: Dictionary = c.parts[part.y] if part.y >= 0 else c
		_dlg.rich_text(_dlg.nodes["Achievement_List_Header"], String(own.name))
		ids = book.listed(own, int(c.flags)).filter(_passes)
		var b: Button = _dlg.nodes["Achievement_Lists"].get_node_or_null("Filter")
		if b != null:
			b.text = _dlg._plain(String(storage.text(TEXTS, FILTERS[filter])))
			var at: Control = _dlg.nodes["Content_Header_BG"]
			b.size = Vector2(350, 44)
			b.position = Vector2(at.position.x + at.size.x - 380.0, at.position.y + 8.0)
	var width := (box.get_parent() as Control).size.x
	for id in ids:
		_entry(box, int(id), width)


func _passes(id: int) -> bool:
	match filter:
		1: return book.when.has(id)
		2: return not book.when.has(id) and int(book.progress(id).done) > 0
		3: return not book.when.has(id) and int(book.progress(id).done) == 0
	return true


func _row(box: Container, template: String, width: float) -> Control:
	var c := _dlg.instance_template(template)
	if c == null:
		return null
	c.visible = true
	box.add_child(c)
	c.set_meta("row_width", width)
	return c


func _settle(c: Control) -> void:
	c.custom_minimum_size = _dlg._place(c, {}, Vector2(float(c.get_meta("row_width")), 0.0))


func _folder(title: String, ids: Array, pressed: bool, chosen: Callable, width: float) -> void:
	var row := _row(_left, "Category_Container_Tree_Folder", width)
	if row == null:
		return
	_dlg.rich_text(row.find_child("Category_Header", true, false), title)
	var got := ids.filter(func(id): return book.when.has(id)).size()
	var words = row.find_child("Percentage", true, false)
	if words is Label:
		_dlg.rich_text(words, "%d%%" % (100 * got / maxi(1, ids.size())))
	for n in ["New_Icon", "Expand_Button"]:
		var x = row.find_child(n, true, false)
		if x is Control:
			x.visible = false
	var b = row.find_child("CheckBox", true, false)
	if b is BaseButton:
		b.button_pressed = pressed
		b.pressed.connect(chosen)
	_settle(row)
	_bar(row.find_child("Category_ProgressBar", true, false), float(got) / maxf(1.0, ids.size()))


# A UIProgressBarStyle's fill: hProgressForegroundImage cut from the left, as hud.gd's experience bar.
func _bar(bar, share: float) -> void:
	if not (bar is Control):
		return
	var rec = _fill_image(String(bar.name))
	var clip := Control.new()
	clip.set_meta("ui_piece", true)
	clip.clip_contents = true
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(clip)
	clip.size = Vector2(bar.size.x * clampf(share, 0.0, 1.0), bar.size.y)
	var tr := TextureRect.new()
	tr.texture = _dlg.image(int(rec)) if int(rec) != 0 else null
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.size = bar.size
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip.add_child(tr)


var _fills := {}
var _record = null
func _fill_image(name: String) -> int:
	if _fills.has(name):
		return int(_fills[name])
	if _record == null:
		_record = JSON.parse_string(storage.record_json(DIALOG))
	_fills[name] = _fill_of(_record, name)
	return int(_fills[name])


static func _fill_of(v, name: String) -> int:
	if v is Dictionary:
		if String(v.get("szName", "")) == name and v.get("ptInlineStyle") is Array:
			for s in v.ptInlineStyle:
				var base = s.get("tProgressBarBase") if s is Dictionary else null
				var f = base.get("hOptionalUIProgressBarBaseFields", {}).get("hProgressForegroundImage") if base is Dictionary else null
				if f is Dictionary and int(f.get("hImageHandle", 0)) != 0:
					return int(f.hImageHandle)
		for x in v.values():
			var r := _fill_of(x, name)
			if r != 0:
				return r
	elif v is Array:
		for x in v:
			var r := _fill_of(x, name)
			if r != 0:
				return r
	return 0


func _fill_left() -> void:
	Guide._empty(_left)
	var width := (_left.get_parent() as Control).size.x
	var every := []
	for c in book.tree:
		every.append_array(book.listed(c))
	_folder(said(storage, "Summary", []), every, part.x < 0, func():
		part = Vector2i(-1, -1)
		_fill.call_deferred(), width)
	for i in book.tree.size():
		var c: Dictionary = book.tree[i]
		var ids := book.listed(c)
		if ids.is_empty():
			continue
		_folder(String(c.name), ids, part.x == i, func():
			_open = -1 if _open == i else i
			part = Vector2i(i, 0 if not (c.parts as Array).is_empty() else -1)
			_fill.call_deferred(), width)
		if _open != i:
			continue
		for j in (c.parts as Array).size():
			if book.listed(c.parts[j], int(c.flags)).is_empty():
				continue
			var line := _row(_left, "Secondary_Category", width)
			var r = line.find_child("Secondary_Category_RadioButton", true, false)
			if r is Button:
				r.text = _dlg._plain(String(c.parts[j].name))
				r.button_pressed = part == Vector2i(i, j)
				r.pressed.connect(func():
					part = Vector2i(i, j)
					_fill.call_deferred())
			_settle(line)


func _entry(box: Container, id: int, width: float) -> void:
	var a: Dictionary = book.all[id]
	var p := book.progress(id)
	var done := book.when.has(id)
	var row := _row(box, "Template_AchievementContainer", width)
	if row == null:
		return
	var at := func(n: String) -> Control: return row.find_child(n, true, false) as Control
	var see := func(n: String, on: bool) -> void:
		var c = row.find_child(n, true, false)
		if c is Control:
			c.visible = on
	_dlg.rich_text(at.call("Achievement_Name"), String(a.title))
	see.call("Achievement_Unlocked", done)
	if done:
		var d := Time.get_datetime_dict_from_unix_time(int(book.when[id]) + int(Time.get_time_zone_from_system().bias) * 60)
		_dlg.rich_text(at.call("Achievement_Unlocked"), said(storage, "AchievementUnlocked", ["%02d.%02d.%d" % [d.day, d.month, d.year]]))
	_dlg.rich_text(at.call("Achievement_Description"), String(a.desc) if String(a.desc) != "" else String(a.short))
	var counts: bool = not done and int(p.need) > 1
	see.call("Progress_Bar_Stack", counts)
	if counts:
		_dlg.rich_text(at.call("Value"), said(storage, "ProgressBarCount", [p.done, p.need]))
	var unfolded := _wide.has(id) and not (p.parts as Array).is_empty()
	see.call("Extension_WrapPanel", unfolded)
	if unfolded:
		for c in p.parts:
			var one := _dlg.instance_template("Achievements_Condition_States")
			one.visible = true
			at.call("Extension_WrapPanel").add_child(one)
			one.find_child("Condition_Status_Icon_Default", true, false).visible = not c.done
			one.find_child("Condition_Status_Icon_Complete", true, false).visible = c.done
			_dlg.rich_text(one.find_child("Condition_Text", true, false),
				said(storage, "CriteriaFormat", [c.text, c.have, c.need]) if int(c.need) > 1 else String(c.text))
	var stack: Control = at.call("Achievement_Rewards")
	for w in a.rewards:
		var l := _dlg.instance_template("Achievement_Condition")
		if l is Label and stack != null:
			l.visible = true
			stack.add_child(l)
			var name := String(w.name)
			if String(w.kind) == "currency":
				name = str(int(w.count))
			_dlg.rich_text(l, said(storage, "AchievementReward", [name, String(storage.text(TEXTS, REWARD_WORDS[w.kind]))]))
	see.call("Achievement_Rewards", not (a.rewards as Array).is_empty())
	for n in ["Achievement_Description_Long", "ShowHide_Info", "Achievement_Reward", "New_Icon", "newAchievementVFXtrigger", "Banner", "EntitlementMessageContainer",
			"EntitlementMessageContainer_X2"]:
		see.call(n, false)
	var more = at.call("Dropdown_Checkbox")
	if more != null:
		more.visible = not (p.parts as Array).is_empty()
		if more is Button:
			more.text = _dlg._plain(String(storage.text(TEXTS, "ShowLessInfo" if unfolded else "ShowMoreInfo")).replace("{icon:expand_arrow_clicked, 1}", "").replace("{icon:expand_arrow_default, 1}", "").strip_edges())
			more.pressed.connect(func():
				if _wide.has(id):
					_wide.erase(id)
				else:
					_wide[id] = true
				_fill.call_deferred())
	see.call("Achievement_Icon_Panel", not done)
	see.call("Achievement_Icon_Complete_Panel", done)
	for i in 3:
		see.call("Achievement_Tier_%d" % (i + 1), int(a.points) > i)      # HYPOTHESIS: its points, 1 to 3, are its pips
	see.call("X1_Logo", int(a.group) == 1)
	see.call("X2_Logo", int(a.group) == 2)
	if int(a.image) != 0:
		for n in ["Achievement_Icon_Panel", "Achievement_Icon_Complete_Panel"]:
			var host = at.call(n)
			var tex := _dlg.image(int(a.image))
			if host != null and tex != null:
				var tr := TextureRect.new()
				tr.set_meta("ui_piece", true)
				tr.texture = tex
				tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
				host.add_child(tr)
	_settle(row)
	if counts:
		_bar(at.call("ProgressBar"), float(p.done) / maxf(1.0, float(p.need)))


func _input(e: InputEvent) -> void:
	if visible and e.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
