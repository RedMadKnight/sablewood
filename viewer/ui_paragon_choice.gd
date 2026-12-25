extends Control
## The window that chooses a paragon board to attach at an unlocked gate, and the controls of the
## preview after it (turn, attach, cancel).
##
##   var w := UiParagonChoice.new()
##   w.build(storage, ui)                  # reads records: call it ON the worker, before it is in the tree
##   add_child(w); w.place(rect)           # design pixels
##   w.open(paragon, gate, pictures)       # paragon.gd, the gate's place, {handle: Texture2D}
##   w.row, w.told                         # the preview's buttons and its text: the caller places them
##
## The game's (records): the window is Board_Select_Template of the dialog ParagonBoardSelect
## (964599): its header, the board's picture between filigrees, two arrows with the name and the
## number between them, the list of what the board holds, Preview and Cancel. The preview's
## controls are ParagonBoard's (657304): KBM_Preview_Stack (Button_AttachBoard, Button_RotateBoard,
## Button_Cancel) and BoardPreview_Text_Container. The texts are ParagonBoardUI's (659576).
## HYPOTHESIS: Board_Render shows ParagonBoardDefinition.legendaryNodeIcon, the only picture a
##   board's record names (the control's own picture is a class's sign); the list holds the
##   legendary node with what it does and the names of the rare ones (LegendaryNodeHeader,
##   RareNodeHeader).
## OURS: that a click on an unlocked gate opens the window, its place over the boards, that the
##   boards come in the class record's order, that Cancel in the preview goes back to the window.
##   HYPOTHESIS: a rare node's line is NodeNamePH ("name: what it gives").
## NOT DONE: a legendary text's number that asks for the hero's own (his life, a glyph's multiplier)
##   stays "...", the small boards' carousel (off in the record), the window's slide and sounds.

signal previewed(board: int)
signal attach_asked
signal turn_asked
signal back_asked

const PanelKit = preload("res://viewer/ui_panel_kit.gd")
const GameText = preload("res://viewer/game_text.gd")
const Rules = preload("res://viewer/rules.gd")

const DIALOG := 964599
const WINDOW := "Board_Select_Template"
const BOARDS_DIALOG := 657304
const BOARDS_TEMPLATE := "Template_ParagonBoard"
const ROW := "KBM_Preview_Stack"
const TOLD := "BoardPreview_Text_Container"
const STRINGS := 659576
const HEADER := "Board_Select_Header"
const ARROWS := ["Left_Arrow", "Right_Arrow"]
const LIST := "Board_Info_Node_ScrollBox"
const LIST_TITLE := "Title"                  # Node_Info's: its font
const LIST_TEXT := "Board_Info_Text_Entry"

var kit: PanelKit
var row_kit: PanelKit
var window: Control
var row: Control
var told: Control
var paragon
var gate := Vector2i.ZERO
var boards: Array = []                       # the boards that can be chosen
var index := 0
var pictures := {}
var _texts := {}
var _numbers_text := ""
var _limit_text := ""
var _mode_text := ""
var _list: RichTextLabel
var _render: TextureRect
var _rect := Rect2()


func build(storage, ui) -> bool:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	kit = PanelKit.new(storage, ui, DIALOG, _clicked)
	row_kit = PanelKit.new(storage, ui, BOARDS_DIALOG, _clicked)
	if not kit.ok() or not row_kit.ok():
		return false
	window = kit.panel(WINDOW)
	row = _control(ROW)
	told = _control(TOLD)
	if window == null or row == null or told == null:
		return false
	window.visible = true
	window.mouse_filter = Control.MOUSE_FILTER_STOP      # OverlayEater's bWindowEatsClicks 1
	add_child(window)
	for n in window.find_children("OverlayEater", "Control", true, false):
		(n as Control).visible = false
	fix_header(kit, window, WINDOW, HEADER)
	for n in ARROWS:
		var b := window.find_child(n, true, false) as Button
		if b == null:
			continue
		b.text = ""
		if not b.has_theme_stylebox_override("normal"):
			for state in ["normal", "hover", "pressed", "focus", "disabled"]:
				b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		if b.get_node_or_null(PanelKit.ICON_NAME) == null:
			kit.add_icon(b, kit.raw_fields(WINDOW, n))
	for t in ["LegendaryNodeHeader", "RareNodeHeader", "BoardCapReached", "NodeNamePH"]:
		_texts[t] = String(storage.text(STRINGS, t))
	_numbers_text = _text_of(window, "Board_Carousel_Numbers")
	_limit_text = _text_of(told, "BoardLimit_Text")
	_mode_text = _text_of(told, "BoardPreview_Text")
	var pic := window.find_child("Board_Render", true, false) as Control
	if pic != null:
		for k in pic.get_children():
			if k is CanvasItem:
				(k as CanvasItem).visible = false        # the control's own picture, a class's sign
		if pic is TextureRect:
			(pic as TextureRect).texture = null
		_render = TextureRect.new()
		_render.name = "board_picture"
		_render.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_render.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_render.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.add_child(_render)
		_render.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box := window.find_child(LIST, true, false) as Control
	if box != null:
		for k in box.get_children():
			if k is CanvasItem:
				(k as CanvasItem).visible = false
		_list = RichTextLabel.new()
		_list.name = "board_nodes"
		_list.bbcode_enabled = false
		_list.scroll_active = true
		var f := _font_of(LIST_TEXT)
		if f.font != null:
			_list.add_theme_font_override("normal_font", f.font)
		_list.add_theme_font_size_override("normal_font_size", f.size)
		box.add_child(_list)
		_list.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	GameText.font_colors(storage)                        # read here: the list is filled off the worker
	return true


## The header of the style ModalHeader in a window of `in_template`, made as its record says.
static func fix_header(of: PanelKit, top: Control, in_template: String, n: String) -> void:
	# the header's plate goes flTextInsetY over and under its text, which the layout does not do
	var header := top.find_child(n, true, false) as Label
	if header != null and header.has_meta("ui_style"):
		var st: Dictionary = (header.get_meta("ui_style") as Dictionary).duplicate(true)
		st.num["nHeight"] = of.dlg.label_size(header, 0.0).y + 2.0 * float(st.num.get("flTextInsetY", 0.0))
		st.num["eResizeToFit"] = 0.0
		header.set_meta("ui_style", st)
		# black capitals on the light plate (its named style ModalHeader): the built text has neither
		var own := of.raw_fields(in_template, n)
		var ink = PanelKit._plain(own.get("rgbaForeground"))
		if ink is Array and ink.size() >= 4:
			header.add_theme_color_override("font_color", Color8(int(ink[0]), int(ink[1]), int(ink[2]), int(ink[3])))
		var capitals = PanelKit._plain(own.get("bTextAllCaps"))
		header.uppercase = capitals != null and int(capitals) != 0


## A tooltip's label, wrapped at the rule paragon.tooltip_width.
static func tooltip_label(text: String) -> Label:
	if text == "":
		return null
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = Rules.num("paragon.tooltip_width", 360)
	return l


# A control of the boards' dialog built alone (the record has it off at rest).
func _control(n: String) -> Control:
	var record := PanelKit._record_control(row_kit.template(BOARDS_DIALOG, PanelKit.UiDialog.name_hash(BOARDS_TEMPLATE)), n)
	if record.is_empty():
		return null
	var c := row_kit.dlg._make(record, {})
	c.set_meta(PanelKit.RECORD_META, record)
	row_kit.finish(c)
	c.visible = true
	return c


func _font_of(template_name: String) -> Dictionary:
	var fields = PanelKit._plain(kit.raw_fields(template_name, template_name, DIALOG).get("tFont"))
	var out := {"font": null, "size": 20}
	if fields is Dictionary:
		var ref = fields.get("snoFont")
		var id := int(ref.get("sno", 0)) if ref is Dictionary else (int(ref) if ref is float or ref is int else 0)
		if id > 0:
			out.font = kit.dlg.font(id)
		out.size = int(fields.get("dwFontSize", 20))
	return out


static func _text_of(top: Control, n: String) -> String:
	var l := top.find_child(n, true, false) as Label
	return l.text if l != null else ""


static func _write(top: Control, n: String, text: String) -> void:
	var l := top.find_child(n, true, false) as Label
	if l != null:
		l.text = text


func place(rect: Rect2) -> void:
	_rect = rect
	kit.place(window, rect)


## Opens the window for a gate; false when no board is left to attach.
func open(p_paragon, p_gate: Vector2i, p_pictures: Dictionary) -> bool:
	paragon = p_paragon
	gate = p_gate
	pictures = p_pictures
	var held: int = boards[index] if index < boards.size() else 0
	boards = paragon.choices()
	if boards.is_empty():
		return false
	index = maxi(boards.find(held), 0)
	visible = true
	window.visible = true
	refresh()
	return true


func refresh() -> void:
	if boards.is_empty():
		return
	var b: Dictionary = paragon.boards[boards[index]]
	_write(window, "BoardNameText", String(b.name))
	_write(window, "Board_Carousel_Numbers", _numbers_text.replace("{s1}", str(index + 1)).replace("{s2}", str(boards.size())))
	if _render != null:
		_render.texture = pictures.get(int(b.get("icon", 0)))
	if _list != null:
		GameText.fill(_list, nodes_text(paragon, int(b.id), _texts), {"values": nodes_values(paragon, int(b.id))})
		_list.scroll_to_line(0)
	if _rect.size != Vector2.ZERO:
		kit.place(window, _rect)             # the name's width changed


## What a board holds, with the game's markup: its legendary node and what it does, its rare nodes.
static func nodes_text(p, board: int, texts: Dictionary) -> String:
	var legendary: PackedStringArray = []
	var rare := {}
	for id in p.boards[board].cells:
		var n: Dictionary = p.nodes.get(int(id), {})
		if int(n.get("rarity", 0)) == 4 and String(n.name) != "":
			legendary.append(String(n.name) + ("\n" + String(n.desc) if String(n.get("desc", "")) != "" else ""))
		elif int(n.get("rarity", 0)) == 3 and String(n.name) != "":
			var gives: PackedStringArray = []
			for g in n.get("gives", []):
				if String(g.text) != "":
					gives.append(String(g.text))
			var line := String(n.name)
			if not gives.is_empty() and String(texts.get("NodeNamePH", "")) != "":
				line = String(texts.NodeNamePH).replace("{s1}", line).replace("{s2}", ", ".join(gives))
			rare[line] = int(rare.get(line, 0)) + 1
	var out: PackedStringArray = []
	if not legendary.is_empty():
		out.append(String(texts.get("LegendaryNodeHeader", "")) + "{/c}\n" + "\n".join(legendary))
	if not rare.is_empty():
		var names: PackedStringArray = []
		for r in rare:
			names.append(r if rare[r] == 1 else "%s (x%d)" % [r, rare[r]])
		out.append(String(texts.get("RareNodeHeader", "")) + "{/c}\n" + "\n".join(names))
	return "\n\n".join(out)


## The numbers of its legendary nodes' texts.
static func nodes_values(p, board: int) -> Dictionary:
	var out := {}
	for id in p.boards[board].cells:
		out.merge(p.nodes.get(int(id), {}).get("numbers", {}))
	return out


## The preview's text: the mode and how many boards of the limit there are, or that it is reached.
func tell_preview(why: String) -> void:
	_write(told, "BoardPreview_Text", GameText.plain(String(_texts.BoardCapReached)) if why == "limit" else _mode_text)
	_write(told, "BoardLimit_Text", _limit_text.replace("{s1}", str(paragon.attached.size())).replace("{s2}", str(Rules.whole("paragon.board_limit", 5))))
	var b := row.find_child("Button_AttachBoard", true, false) as Button
	if b != null:
		b.disabled = why != ""


func _clicked(control_name: String, _control_node) -> void:
	match control_name:
		"Left_Arrow", "Right_Arrow":
			if not boards.is_empty():
				index = posmod(index + (1 if control_name == "Right_Arrow" else -1), boards.size())
				refresh()
		"KBM_Button_Preview":
			if not boards.is_empty():
				previewed.emit(int(boards[index]))
		"KBM_Button_Cancel":
			visible = false
		"Button_AttachBoard":
			attach_asked.emit()
		"Button_RotateBoard":
			turn_asked.emit()
		"Button_Cancel":
			back_asked.emit()
