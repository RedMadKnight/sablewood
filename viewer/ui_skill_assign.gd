# The window of the skills to put on the bar: Skill_Assignment of the dialog ActionBar (48932).
#
#   var w := UiSkillAssign.new()
#   w.build(storage, ui, kit_sno)           # reads records: call it ON the worker, before it is in the tree
#   add_child(w); w.place(right, bottom)    # design pixels: where its right edge and its foot stand
#   w.show_skills(skills, pictures)         # skills.gd, {power: Texture2D}
#
# The game's (the record): the frame, the header, six rows Template_Skill_Row of six entries
# each (Skill_Entry_1..6), their sizes and gaps; the texts (SkillsUI ShowLockedSkills,
# HideLockedSkills, NoSkills).
# What fills the rows: the class's skill kit has six hubs (eRootNodeType 1), and the reward
# nodes joined straight to a hub are its skills: 24 of 24 of the barbarian's active skills
# (SkillKitDefinition.arActiveSkillEntries), 25 of 25 of the sorceress's, six at most to a hub.
# HYPOTHESIS, from those counts: a row is a hub.
# HYPOTHESIS: an active skill at no hub (the warlock's four demon commands) stands in the row of
# Warlock_Demons: its record has four entries on (Skill_Entry_5 and _6 are off), no record names
# the powers. OURS: their order there, that of the kit's arActiveSkillEntries.
# A cell (Template_OptionsListItem of the dialog Skills): the button SkillEntry with the pictures
# of three states, Skill_Unselected, Skill_Selected (Equipped_Default, SkillEntry_CheckMark) and
# Skill_Enchanted, each with a lock (SkillEntry_Locked, LockedLevel).
# HYPOTHESIS: Skill_Selected is the state of a skill on the bar; a cell is as wide as its button
# with the button's insets (bEncloseChildren 1), not the 50 its row writes, and the window grows
# with its rows (bEncloseChildren 1).
# OURS (no record read says it): the rows' order (by the hub's dwNodeRequiredPlayerLevel), that
# skills not learned are left out at first, that a number key gives the picked skill its slot,
# the picked skill's frame, where the window stands on the page.
# NOT DONE: a row's own sign (the template's picture stands in every row), the enchantments and
# minions under the rows, dragging, the window's slide and sounds.
extends Control

const PanelKit = preload("res://viewer/ui_panel_kit.gd")
const Rules = preload("res://viewer/rules.gd")
const DIALOG := 48932
const HOLDER := "Template_ActionBar"
const WINDOW := "Skill_Assignment"
const FRAME := "Skill_Assignment_Frame"
const CLOSE := "Close_Button"
const ROW := "Skill_Category_Row_"
const ENTRY := "Skill_Entry_"
const ROWS := 6
const ENTRIES := 6
const NO_SKILLS := "NoSkills_Text"
const LOCKED_STACK := "LockedSkills_Stack"
const EXTRAS := ["Skill_Enchants", "Necro_Minions"]   # not filled here
const DEMONS := "Warlock_Demons"
const DEMONS_ROW := "WarlockDemons_Category_Row"
const CONTENT := "Skills_Content_Stack"
const CELL_BUTTON := "SkillEntry"
const PLAIN_STATE := "Skill_Unselected"
const BAR_STATE := "Skill_Selected"
const ENCHANTED_STATE := "Skill_Enchanted"
const TEXTS := 4276                          # SkillsUI
static var PICK_COLOR: Color = Color.html(Rules.text("panel.assign_pick_color", "e8c46a"))
static var LOCKED_DIM: float = Rules.num("panel.assign_locked_dim", 0.35)

var kit: PanelKit
var window: Control
var skills = null
var pictures := {}
var picked := 0                              # the power picked (0 none)
var with_locked := false
var others: Array = []                       # the kit's active skills at no hub (read by build)
var _others_pictures := {}
var _foot := Vector2.ZERO                    # the window's right bottom corner
var _least := Vector2.ZERO                   # the record's own size of the frame
var _toggle: Button
var _text_show := ""
var _text_hide := ""


## The kit's skills by the hub they hang on: [{level, powers: [power SNO]}], the hub of the
## lowest level first. `nodes` are skills.gd's.
static func rows_of(nodes: Array) -> Array:
	var out: Array = []
	for e in nodes:
		if int(e.root) != 1:
			continue
		var powers: Array = []
		for j in e.links:
			var r: Dictionary = nodes[int(j)].reward
			if int(r.get("type", -1)) == 0 and int(r.power) > 0 and not powers.has(int(r.power)):
				powers.append(int(r.power))
		out.append({"level": int(e.level), "powers": powers})
	out.sort_custom(func(a, b): return int(a.level) < int(b.level))
	return out


## The kit's active skills (arActiveSkillEntries) that hang on no hub. Reads a record: on the worker.
static func others_of(storage, kit_sno: int, nodes: Array) -> Array:
	var had := {}
	for row in rows_of(nodes):
		for p in row.powers:
			had[int(p)] = true
	var out: Array = []
	var rec = JSON.parse_string(storage.record_json(kit_sno)) if kit_sno > 0 else null
	for e in (rec.get("arActiveSkillEntries", []) if rec is Dictionary else []):
		if e is Dictionary and e.get("snoPower") is Dictionary and not had.has(int(e.snoPower.sno)):
			out.append(int(e.snoPower.sno))
	return out


func build(storage, ui, kit_sno: int, nodes: Array) -> bool:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	kit = PanelKit.new(storage, ui, DIALOG, _clicked)
	if not kit.ok():
		return false
	var record := PanelKit._record_control(kit.template(DIALOG, PanelKit.UiDialog.name_hash(HOLDER)), WINDOW)
	if record.is_empty():
		return false
	window = kit.dlg._make(record, {})
	window.set_meta(PanelKit.RECORD_META, record)
	kit.finish(window)
	window.visible = true                    # off at rest in the record (bActive 0)
	window.mouse_filter = Control.MOUSE_FILTER_STOP   # eWindowEatsClicks 1
	add_child(window)
	for n in EXTRAS:
		for c in window.find_children(n, "Control", true, false):
			(c as Control).visible = false
	others = others_of(storage, kit_sno, nodes)
	for p in others:
		var power = JSON.parse_string(storage.record_json(int(p)))
		if power is Dictionary and int(power.get("hIconNormal", 0)) != 0:
			_others_pictures[int(p)] = kit.dlg.image(int(power.hIconNormal))
	for b in window.find_children(CELL_BUTTON, "Button", true, false):
		_dress_cell(b)
	# the plates of the window and of its Depth_Prepass have borders larger than they are: cut
	for n in window.find_children("*", "NinePatchRect", true, false):
		(n.get_parent() as Control).clip_contents = true
	_text_show = String(storage.text(TEXTS, "ShowLockedSkills"))
	_text_hide = String(storage.text(TEXTS, "HideLockedSkills"))
	# the record's check box is not a control the kit builds: a plain button in its place
	var stack := window.find_child(LOCKED_STACK, true, false) as Control
	if stack != null:
		stack.visible = false
		_toggle = Button.new()
		_toggle.flat = true
		_toggle.focus_mode = Control.FOCUS_NONE
		_toggle.pressed.connect(func():
			with_locked = not with_locked
			refresh())
		stack.get_parent().add_child(_toggle)
		_toggle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return true


## Stands the window with its right edge at `right` and its foot at `bottom`, at the size of the
## record's frame, or larger when its rows need it.
func place(right: float, bottom: float) -> void:
	_foot = Vector2(right, bottom)
	_fit()


static func _num_of(c: Control) -> Dictionary:
	return (c.get_meta("ui_style") as Dictionary).get("num", {}) if c != null and c.has_meta("ui_style") else {}


# other numbers over a control's own style (its own copy of it)
static func _write(c: Control, fields: Dictionary) -> void:
	var st: Dictionary = (c.get_meta("ui_style") as Dictionary).duplicate(true)
	for k in fields:
		st.num[k] = fields[k]
	c.set_meta("ui_style", st)


func _fit() -> void:
	var f := window.find_child(FRAME, true, false) as Control if window != null else null
	if f == null or _foot == Vector2.ZERO:
		return
	if _least == Vector2.ZERO:
		_least = Vector2(float(_num_of(f).get("nWidth", 520)), float(_num_of(f).get("nHeight", 610)))
	var want := _least
	# the content is centred in the frame (eHorizontalAnchoring, eVerticalAnchoring 1): what runs
	# over one edge needs twice as much room
	for turn in 6:
		_write(f, {"nWidth": want.x, "nHeight": want.y})
		kit.place(window, Rect2(_foot - want, want))
		var over := Vector2.ZERO
		for n in window.find_children("*", "Control", true, false):
			var c := n as Control
			var row := String(c.name).begins_with(ROW)
			if not (row or c.name in [CONTENT, DEMONS]) or not _on(c):
				continue
			var from := Vector2.ZERO
			var up: Node = c
			while up != window:
				from += (up as Control).position
				up = up.get_parent()
			var edge := Vector2(20.0, 0.0) if row else Vector2.ZERO   # the stack's side margins
			over = over.max(from + c.size + edge - want).max(Vector2(edge.x - from.x, 0.0))
		if over.x < 0.5 and over.y < 0.5:
			break
		want += over * 2.0
	_align()


func _on(c: Control) -> bool:
	var up: Node = c
	while up != window:
		if up == null or not (up as Control).visible:
			return false
		up = up.get_parent()
	return true


func show_skills(p_skills, p_pictures: Dictionary) -> void:
	skills = p_skills
	pictures = p_pictures.duplicate()
	pictures.merge(_others_pictures)
	picked = 0
	refresh()


func _held(power: int) -> bool:
	return skills.power_rank(power) > 0 or skills.granted_powers.has(power)


func refresh() -> void:
	if window == null or skills == null:
		return
	var rows := rows_of(skills.nodes)
	var shown := 0
	for i in ROWS:
		shown += _fill_row(window.find_child(ROW + str(i + 1), true, false) as Control,
			rows[i].powers if i < rows.size() else [], int(rows[i].level) if i < rows.size() else 0)
	var demons := window.find_child(DEMONS, true, false) as Control
	if demons != null:
		var n := _fill_row(demons.find_child(DEMONS_ROW, true, false) as Control, others, 0)
		demons.visible = n > 0
		shown += n
	for c in window.find_children(NO_SKILLS, "Control", true, false):
		(c as Control).visible = shown == 0
	if _toggle != null:
		_toggle.text = _text_hide if with_locked else _text_show
	_fit()


# Fills a row's entries with the powers shown of those given; the row goes off when it has none.
func _fill_row(row: Control, given: Array, level: int) -> int:
	if row == null:
		return 0
	var powers := given.filter(func(p): return with_locked or _held(int(p)))
	row.visible = not powers.is_empty()
	for k in ENTRIES:
		var cell := row.find_child(ENTRY + str(k + 1), true, false) as Control
		if cell == null:
			continue
		cell.visible = k < powers.size()
		if cell.visible:
			_fill(cell, int(powers[k]), level)
	return powers.size()


# Once for each cell: its size, the picked frame, and that its pictures let the mouse through.
func _dress_cell(b: Button) -> void:
	var cell := b.get_parent() as Control
	var s := _num_of(b)
	_write(cell, {"nWidth": float(s.get("nWidth", 80)) + float(s.get("nRight", 0)),
		"nHeight": float(s.get("nHeight", 80)) + float(s.get("nBottom", 0))})
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(state, StyleBoxEmpty.new())   # its record names no plate
	for n in b.find_children("*", "Control", true, false):
		(n as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for n in b.find_children("SkillEntry_New", "Control", true, false):
		(n as Control).visible = false       # the "new" mark: nothing here keeps what was seen
	var edge := ReferenceRect.new()          # ours: the picked skill's frame
	edge.name = "edge"
	edge.editor_only = false
	edge.border_width = 2.0
	edge.border_color = PICK_COLOR
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	edge.visible = false
	b.add_child(edge)
	edge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _fill(cell: Control, power: int, level: int) -> void:
	var b := cell.find_child(CELL_BUTTON, true, false) as Button
	if b == null:
		return
	b.set_meta("power", power)
	var slot: int = skills.bar().find(power)
	var held := _held(power)
	for state in [PLAIN_STATE, BAR_STATE, ENCHANTED_STATE]:
		var st := b.get_node_or_null(state) as Control
		if st == null:
			continue
		st.visible = state == (BAR_STATE if slot >= 0 else PLAIN_STATE)
		for n in st.find_children("SkillEntry_Icon", "Control", true, false):
			var pic := n.get_node_or_null("assign_icon") as TextureRect
			if pic == null:
				pic = TextureRect.new()
				pic.name = "assign_icon"
				pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
				n.add_child(pic)
				pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			pic.texture = pictures.get(power)
			pic.modulate = Color.WHITE if held else Color(LOCKED_DIM, LOCKED_DIM, LOCKED_DIM)
		for n in st.find_children("SkillEntry_Locked", "Control", true, false):
			(n as Control).visible = not held
		for n in st.find_children("LockedLevel", "Label", true, false):
			(n as Label).text = str(level) if level > int(skills.level) else ""
		for n in st.find_children("SkillEntry_BindingText", "Label", true, false):
			(n as Label).text = str(slot + 1) if slot >= 0 else ""   # the number keys (hero.gd)
	(b.get_node("edge") as Control).visible = power == picked


# OURS: the states' pictures over one another. Their insets differ (nRight 5, -19) and our
# layout stands them 24 apart, so a skill would jump aside when put on the bar.
func _align() -> void:
	for b in window.find_children(CELL_BUTTON, "Button", true, false):
		var plain := b.get_node_or_null(PLAIN_STATE) as Control
		var on_bar := b.get_node_or_null(BAR_STATE) as Control
		if plain != null and on_bar != null:
			on_bar.position = ((b as Control).size - on_bar.size) / 2.0
			plain.position = ((b as Control).size - plain.size) / 2.0


func _pick(power: int) -> void:
	picked = power if picked != power and _held(power) else 0
	refresh()


## Puts the picked skill on a slot of the bar (from 0). False when none is picked or skills.gd refuses.
func put(slot: int) -> bool:
	if picked <= 0 or skills == null or not skills.assign(picked, slot):
		return false
	picked = 0
	refresh()
	return true


# the number keys the bar's slots have (hero.gd), while a skill is picked
func _input(e: InputEvent) -> void:
	var k := e as InputEventKey
	if not is_visible_in_tree() or picked <= 0 or k == null or not k.pressed or k.echo or k.keycode < KEY_1 or k.keycode > KEY_9:
		return
	if put(int(k.keycode - KEY_1)):
		get_viewport().set_input_as_handled()


func _clicked(control_name: String, control) -> void:
	if control_name == CLOSE:
		visible = false
	elif control_name == CELL_BUTTON and control is Node and control.has_meta("power"):
		_pick(int(control.get_meta("power")))
