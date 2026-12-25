extends Control
## The window of the glyphs, for one unlocked socket of the paragon boards.
##
##   var w := UiParagonGlyph.new()
##   w.build(storage, ui)                  # reads records: call it ON the worker, before it is in the tree
##   add_child(w); w.place(rect)           # design pixels
##   w.open(paragon, socket, look)         # paragon.gd, the socket's place, ui_paragon_board.gd's look
##
## The game's (records): Glyph_Window of the dialog ParagonBoard (657304), 430 x 570, its header and
## frame; the cells are Template_Glyph_GridItem (76 x 76), Glyph_WrapPanel gives their spacing (8);
## the pictures ParagonGlyphDefinition.arIcons, the texts ParagonBoardUI's (659576).
## OURS: a left click puts the glyph into the socket, or takes it out when it is in; a glyph in another
## socket moves; the glyphs not held yet are shown dark; the tooltip's order.
## NOT DONE: dragging a glyph, Locate, the search, the window's sliding, the legendary upgrade's price.

const PanelKit = preload("res://viewer/ui_panel_kit.gd")
const UiDialog = preload("res://viewer/ui_dialog.gd")
const UiParagonChoice = preload("res://viewer/ui_paragon_choice.gd")
const GameText = preload("res://viewer/game_text.gd")
const Rules = preload("res://viewer/rules.gd")

const DIALOG := 657304
const TEMPLATE := "Template_ParagonBoard"
const WINDOW := "Glyph_Window"
const HEADER := "Glyph_Title"
const BACK := "Glyph_BG"
const GRID := "Glyph_Grid"
const WRAP := "Glyph_WrapPanel"
const CELL := "Template_Glyph_GridItem"
const LAYERS := ["Glyph_GridItem_BG", "Glyph_GridItem_Image", "Glyph_GridItem_Equipped", "Glyph_GridItem_Highlight"]
const DARK := Color(0.3, 0.3, 0.3)           # ours: a glyph not held

var kit: PanelKit
var window: Control
var grid: Grid
var paragon
var look := {}
var socket := Vector2i.ZERO
var side := 0.0
var gap := Vector2.ZERO
var layers := {}
var _scroll: ScrollContainer


func build(storage, ui) -> bool:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	kit = PanelKit.new(storage, ui, DIALOG, func(_name, _node): pass)
	if not kit.ok():
		return false
	var record := PanelKit._record_control(kit.template(DIALOG, UiDialog.name_hash(TEMPLATE)), WINDOW)
	side = float(kit.raw_fields(CELL, CELL, DIALOG).get("nWidth", 0))
	if record.is_empty() or side <= 0.0:
		return false
	var spacing := kit.raw_fields(TEMPLATE, WRAP, DIALOG)
	gap = Vector2(float(spacing.get("nHorizontalSpacing", 0)), float(spacing.get("nVerticalSpacing", 0)))
	for n in LAYERS:
		layers[n] = _layer(kit.raw_fields(CELL, n, DIALOG))
	window = kit.dlg._make(record, {})
	window.set_meta(PanelKit.RECORD_META, record)
	kit.finish(window)
	window.visible = true
	window.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(window)
	UiParagonChoice.fix_header(kit, window, TEMPLATE, HEADER)
	# the ground's plate (HellGothicChill) has borders of 824 x 824, more than the window: it cannot be made as
	# small as its place. OURS: cut off there.
	var back := window.find_child(BACK, true, false) as Control
	for k in back.get_children() if back != null else []:
		if k is Control and k.has_meta("ui_piece"):
			(k as Control).clip_contents = true
	var host := window.find_child(GRID, true, false) as Control
	if host == null:
		return false
	for k in host.get_children():
		if k is CanvasItem:
			(k as CanvasItem).visible = false
	grid = Grid.new()
	grid.name = "glyph_cells"
	grid.of = self
	_scroll = ScrollContainer.new()
	_scroll.name = "glyph_scroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.add_child(grid)
	host.add_child(_scroll)
	_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return true


func _layer(f: Dictionary) -> Dictionary:
	return load("res://viewer/ui_paragon_board.gd")._layer(kit, f, side)


## The window's own size (the record's).
func own_size() -> Vector2:
	var f := kit.raw_fields(TEMPLATE, WINDOW, DIALOG)
	return Vector2(float(f.get("nWidth", 0)), float(f.get("nHeight", 0)))


func place(rect: Rect2) -> void:
	kit.place(window, rect)
	grid.lay()


func open(p_paragon, p_socket: Vector2i, p_look: Dictionary) -> void:
	if paragon != p_paragon:
		paragon = p_paragon
		paragon.changed.connect(refresh)
	socket = p_socket
	look = p_look
	visible = true
	refresh()


func refresh() -> void:
	if not visible or paragon == null:
		return
	if not paragon.free_socket(socket) and paragon.glyph_at(socket) == 0:
		visible = false                      # the node was given back
		return
	grid.lay()


## A glyph told in full for a socket: its name, rarity, level, reach and each of its parts.
static func tell(p, id: int, place: Vector2i, texts: Dictionary) -> String:
	var g: Dictionary = p.glyphs.get(id, {})
	if g.is_empty():
		return ""
	var out: PackedStringArray = [String(g.name)]
	var rarity: int = p.glyph_rarity(id)
	out.append(String(texts.get("glyph_legendary" if rarity >= 2 else "glyph_rare", "")))
	out.append(String(texts.get("glyph_level", "")).replace("{s1}", str(p.glyph_level(id))))
	out.append(String(texts.get("glyph_reach", "")).replace("{s1}", str(p.glyph_radius(id))))
	if not p.has_glyph(id):
		out.append(String(texts.get("glyph_locked", "")))
	for a in g.affixes:
		if int(a.rarity) > 1:
			out.append(String(texts.get("glyph_bonus", "")))
			if int(a.rarity) > rarity:
				out.append(String(texts.get("glyph_upgrade", "")).replace("{s1}", String(texts.get("glyph_legendary", "")))
					.replace("{s2}", str(p.legendary_level())))
		out.append(GameText.plain(String(a.desc), {"values": p.affix_numbers(id, a)}))
		for n in a.needs:
			var have: float = p.points_in_reach(place, id, n.attribute)
			out.append(String(texts.get("reach_met" if have >= float(n.need) else "reach_unmet", ""))
				.replace("{s1}", str(int(have))).replace("{s2}", GameText.plain(String(n.text), {"values": {"VALUE": n.need}})))
	var lines: PackedStringArray = []
	for l in out:
		if l.strip_edges() != "":
			lines.append(l)
	return "\n".join(lines)


class Grid extends Control:
	var of = null
	var ids: Array = []
	var columns := 1
	var _over := -1

	func lay() -> void:
		if of.paragon == null:
			return
		ids = of.paragon.glyph_order
		var wide: float = of._scroll.size.x - 12.0            # ours: room for the scroll bar
		columns = maxi(1, int(floorf((wide + of.gap.x) / (of.side + of.gap.x))))
		var rows := ceili(float(ids.size()) / columns)
		custom_minimum_size = Vector2(columns * (of.side + of.gap.x), rows * (of.side + of.gap.y))
		queue_redraw()

	func rect_of(i: int) -> Rect2:
		return Rect2(Vector2(i % columns, i / columns) * (Vector2(of.side, of.side) + of.gap), Vector2(of.side, of.side))

	func index_at(at: Vector2) -> int:
		for i in ids.size():
			if rect_of(i).has_point(at):
				return i
		return -1

	func _put(n: String, box: Rect2, tex: Texture2D = null, shade := Color.WHITE) -> void:
		var l: Dictionary = of.layers[n]
		var picture: Texture2D = tex if tex != null else l.tex
		if picture != null:
			draw_texture_rect(picture, Rect2(box.position + l.rect.position, l.rect.size), false, l.tint * shade)

	func _draw() -> void:
		if of.paragon == null:
			return
		for i in ids.size():
			var id := int(ids[i])
			var box := rect_of(i)
			_put("Glyph_GridItem_BG", box)
			var icon: Texture2D = of.look.ICONS.get(of.paragon.glyph_icon(id))
			if icon != null:
				_put("Glyph_GridItem_Image", box, icon, Color.WHITE if of.paragon.has_glyph(id) else DARK)
			if of.paragon.socket_of(id) != null:
				_put("Glyph_GridItem_Equipped", box)
			if i == _over or of.paragon.glyph_at(of.socket) == id:
				_put("Glyph_GridItem_Highlight", box)

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseMotion:
			var over := index_at((e as InputEventMouseMotion).position)
			if over != _over:
				_over = over
				queue_redraw()
		elif e is InputEventMouseButton and (e as InputEventMouseButton).pressed and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			var i := index_at((e as InputEventMouseButton).position)
			if i >= 0:
				if of.paragon.glyph_at(of.socket) == int(ids[i]):
					of.paragon.take_glyph(of.socket)
				else:
					of.paragon.put_glyph(of.socket, int(ids[i]))
				accept_event()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_EXIT and _over >= 0:
			_over = -1
			queue_redraw()

	func _get_tooltip(at: Vector2) -> String:
		var i := index_at(at)
		return of.tell(of.paragon, int(ids[i]), of.socket, of.look.TEXTS) if i >= 0 else ""

	func _make_custom_tooltip(text: String) -> Object:
		return UiParagonChoice.tooltip_label(text)
