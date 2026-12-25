extends Control
## The paragon boards drawn: the attached boards of paragon.gd, their nodes, connectors and
## grounds; dragged with the left button, zoomed with the wheel ("Drag and zoom for better
## visibility"). A left click unlocks a node, a right click gives it back.
##
##   var look := UiParagonBoard.read_look(kit, part)    # on the worker (records and pictures)
##   var view := UiParagonBoard.new(paragon, look)
##
## The look is the ParagonBoard dialog's (657304), in its own pixels:
##   PITCH: the step from node to node. No field names it; it follows from the node's template
##     (Template_Node_Common), 100 wide and high: its connectors are centred on its edges
##     (Connector_Top from -15 to 15, Connector_Right from 85 to 115), so with a step of 100 those
##     of two neighbours lie on each other, half in each; and the tile of a glyph's reach
##     (Template_GlyphAura_Tile), which covers the board place by place, is 100 as well. So
##     the step is read as the template's nWidth. A board is 21 of them, 2100, across.
##   HYPOTHESIS: the ground (Template_Board_Background_Center, 1200 in the record) is stretched over
##     the board: at 1200 its 21 places would be 57 wide, under nodes of 100.
##   The kinds' templates: Magic, Rare, Legendary by eRarityOverride, Socketable by bHasSocket.
##     HYPOTHESIS by their pictures: Starter the start node, Quest (a diamond with an arrow to each
##     corner) the gate; the other one is Common.
##   HYPOTHESIS by the controls' names, which part shows when: Node_IconBase on a locked node,
##     Node_Purchased on an unlocked one, NodeAvailableGlow on one that can be unlocked now;
##     a connector between two unlocked neighbours; an arrow from an unlocked node to a neighbour
##     that can be unlocked.
## OURS: the first zoom and its bounds (paragon.zoom*), that the view opens at the start node; the
## glow stands still (the game's blinks). OURS: a left click on an unlocked gate with no board behind
## it asks for one (gate_chosen: ui_paragon_choice.gd), a right click on the gate an empty board hangs
## on takes that board off, the tooltip's order and width. A left click on an unlocked socket asks for
## its glyphs (socket_chosen: ui_paragon_glyph.gd), a right click takes the glyph out first. HYPOTHESIS: the reach of a
## glyph in a socket is always shown (Template_GlyphAura_Tile, place by place). NOT DONE: the dialog's own
## tooltip, the glow of the nodes in reach,
## the boards' four edge pictures (their handles are in no picture table), the dialog's Vignette.
##   ContentBG (2300 x 1200, in the middle) is the ground behind the boards: it stands still while
##   the boards are dragged (it lies beside ParagonNodes, not in it).

signal gate_chosen(place: Vector2i)
signal socket_chosen(place: Vector2i)

const PanelKit = preload("res://viewer/ui_panel_kit.gd")
const UiDialog = preload("res://viewer/ui_dialog.gd")
const GameText = preload("res://viewer/game_text.gd")
const UiParagonChoice = preload("res://viewer/ui_paragon_choice.gd")
const UiParagonGlyph = preload("res://viewer/ui_paragon_glyph.gd")
const Rules = preload("res://viewer/rules.gd")

const DIALOG := 657304
const STRINGS := 659576                      # ParagonBoardUI
const COMMON := "Template_Node_Common"
const GROUND := "Template_Board_Background_Center"
const WINDOW := "Template_ParagonBoard"
const BACK := "ContentBG"
const AURA := "Template_GlyphAura_Tile"
const KINDS := {"normal": COMMON, "magic": "Template_Node_Magic", "rare": "Template_Node_Rare",
	"legendary": "Template_Node_Legendary", "socket": "Template_Node_Socketable", "start": "Template_Node_Starter",
	"gate": "Template_Node_Quest"}
const RARITY_KINDS := {2: "magic", 3: "rare", 4: "legendary"}      # eRarityOverride
const GROUNDS := ["Common_Node_BG_Black", "Common_Node_Revealed"]
const LOCKED := "Node_IconBase"
const UNLOCKED := "Node_Purchased"
const GLOW := "NodeAvailableGlow"
const SIGN := "Node_Icon"
# in the order of paragon.gd's SIDES
const CONNECTORS := ["Connector_Top", "Connector_Right", "Connector_Bottom", "Connector_Left"]
const ARROWS := ["Arrow_Top", "Arrow_Right", "Arrow_Bottom", "Arrow_Left"]
const TEXTS := {"normal": "NodeTypeNormal", "magic": "NodeTypeMagic", "rare": "NodeTypeRare", "legendary": "NodeTypeLegendary",
	"buy": "Node_Purchase", "link": "Node_Locked_For_Purchase", "points": "Node_Insufficient_Points_To_Purchase",
	"bonus": "ThresholdBonusAttribute", "needs": "ThresholdRequirementsHeader", "met": "RequirementListThresholdMet",
	"unmet": "RequirementListThresholdNotMet", "reach_met": "RequirementListThresholdMetInRange",
	"reach_unmet": "RequirementListThresholdNotMetInRange", "glyph_socket": "GlyphSocket", "glyph_in": "GlyphSocketed",
	"glyph_rare": "GlyphRarity_Rare", "glyph_legendary": "GlyphRarity_Legendary", "glyph_level": "GlyphLevel", "glyph_reach": "GlyphSizeName",
	"glyph_locked": "GlyphLocked", "glyph_bonus": "LegendaryGlyphBonus", "glyph_upgrade": "RarityRequirement",
	"title": "ParagonPoints", "refund_all": "RefundAll"}
const CLICK_SLACK := 6.0                     # ours: a press that moved less is a click

static var ZOOM: float = Rules.num("paragon.zoom", 0.5)
static var ZOOM_MIN: float = Rules.num("paragon.zoom_min", 0.15)
static var ZOOM_MAX: float = Rules.num("paragon.zoom_max", 1.0)
static var ZOOM_STEP: float = Rules.num("panel.tree_zoom_step", 1.15)

var paragon
var look := {}
var zoom := 0.5
var middle := Vector2.ZERO                   # the point of the boards at the view's middle, in the dialog's pixels
## A board shown where it would be attached: {board, slot, turn}, {} none.
var preview := {}:
	set(v):
		preview = v
		queue_redraw()
## The socket whose glyphs are being chosen, null none: its reach is shown also while it is empty.
var chosen = null:
	set(v):
		chosen = v
		queue_redraw()
var _dragging := false
var _pressed_at := Vector2.INF


## On the worker: the parts of each kind of node, the ground and the texts. `part` gives a control's
## fields in a template with another's overrides (ui_panel_page.gd _part).
static func read_look(storage, kit: PanelKit, part: Callable) -> Dictionary:
	var base := kit.raw_template(DIALOG, UiDialog.name_hash(COMMON))
	if base.is_empty():
		return {}
	var side := float(kit.raw_fields(COMMON, COMMON, DIALOG).get("nWidth", 0))
	if side <= 0.0:
		return {}
	var out := {"PITCH": side, "KINDS": {}, "TEXTS": {}, "GROUND": null, "ICONS": {}}
	for kind in KINDS:
		var over := kit.raw_template(DIALOG, UiDialog.name_hash(String(KINDS[kind])))
		if over.is_empty():
			over = base
		var parts := {}
		for n in GROUNDS + [LOCKED, UNLOCKED, GLOW, SIGN] + CONNECTORS + ARROWS:
			parts[n] = _layer(kit, part.call(base, over, String(n)), side)
		out.KINDS[kind] = parts
	var ground = kit.raw_fields(GROUND, GROUND, DIALOG).get("hImageFrame")
	if ground is int or ground is float:
		out.GROUND = kit.dlg.image(int(ground))
	var back := kit.raw_fields(WINDOW, BACK, DIALOG)
	var back_picture = back.get("hImageFrame")
	out["BACK"] = kit.dlg.image(int(back_picture)) if back_picture is int or back_picture is float else null
	out["BACK_SIZE"] = Vector2(float(back.get("nWidth", 0)), float(back.get("nHeight", 0)))
	out["AURA"] = _layer(kit, kit.raw_fields(AURA, AURA, DIALOG), side)
	for t in TEXTS:
		out.TEXTS[t] = UiDialog._plain(String(storage.text(STRINGS, TEXTS[t])))
	return out


# A part's picture, its place in the node and whether the record has it on at rest.
static func _layer(kit: PanelKit, f: Dictionary, side: float) -> Dictionary:
	var handle = f.get("hImageFrame", 0)
	var tint := Color.WHITE
	var c = f.get("rgbaTint")
	if c is Array and c.size() >= 4:
		tint = Color(float(c[0]) / 255.0, float(c[1]) / 255.0, float(c[2]) / 255.0, float(c[3]) / 255.0)
	tint.a *= float(f.get("dwAlpha", 255)) / 255.0
	var x := _span(int(f.get("eHorizontalAnchoring", 0)), float(f.get("nLeft", 0)), float(f.get("nRight", 0)), float(f.get("nWidth", 0)), side)
	var y := _span(int(f.get("eVerticalAnchoring", 0)), float(f.get("nTop", 0)), float(f.get("nBottom", 0)), float(f.get("nHeight", 0)), side)
	return {"tex": kit.dlg.image(int(handle)) if (handle is int or handle is float) and int(handle) != 0 else null,
		"rect": Rect2(x.x, y.x, x.y, y.y), "tint": tint, "on": int(f.get("bActive", 1)) != 0}


# Start and length on one axis by the anchoring: 0 the near edge, 1 the middle, 2 the far edge,
# 3 stretched between both offsets.
static func _span(anchoring: int, near: float, far: float, length: float, side: float) -> Vector2:
	match anchoring:
		1:
			return Vector2((side - length) / 2.0 + near, length)
		2:
			return Vector2(side - far - length, length)
		3:
			return Vector2(near, side - near - far)
	return Vector2(near, length)


## On the worker: the pictures of the nodes a class's boards use, into the look.
static func read_icons(kit: PanelKit, p_look: Dictionary, nodes: Dictionary, glyphs := {}) -> void:
	for id in glyphs:
		for h in glyphs[id].icons:
			if int(h) != 0 and not p_look.ICONS.has(int(h)):
				p_look.ICONS[int(h)] = kit.dlg.image(int(h))
	for id in nodes:
		var h := int(nodes[id].icon)
		if h != 0 and not p_look.ICONS.has(h):
			p_look.ICONS[h] = kit.dlg.image(h)


static func kind_of(n: Dictionary) -> String:
	if bool(n.start):
		return "start"
	if bool(n.gate):
		return "gate"
	if bool(n.socket):
		return "socket"
	return String(RARITY_KINDS.get(int(n.rarity), "normal"))


func _init(p_paragon, p_look: Dictionary) -> void:
	name = "ParagonBoardView"
	paragon = p_paragon
	look = p_look
	zoom = ZOOM
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	centre_on(paragon.start_place())
	paragon.changed.connect(queue_redraw)


func centre_on(place: Vector2i) -> void:
	middle = (Vector2(place) + Vector2(0.5, 0.5)) * float(look.PITCH)
	queue_redraw()


## A place's node on the view.
func rect_of(place: Vector2i) -> Rect2:
	var side := float(look.PITCH)
	return Rect2(size / 2.0 + (Vector2(place) * side - middle) * zoom, Vector2(side, side) * zoom)


func place_under(at: Vector2) -> Vector2i:
	return Vector2i((((at - size / 2.0) / zoom + middle) / float(look.PITCH)).floor())


func _put(part: Dictionary, box: Rect2, tex: Texture2D = null) -> void:
	var picture: Texture2D = tex if tex != null else part.tex
	if picture == null:
		return
	var r: Rect2 = part.rect
	draw_texture_rect(picture, Rect2(box.position + r.position * zoom, r.size * zoom), false, part.tint)


func _draw() -> void:
	if not paragon.ready():
		return
	var view := Rect2(Vector2.ZERO, size)
	var wide := int(paragon.width)
	if look.get("BACK") != null:
		draw_texture_rect(look.BACK, Rect2((size - look.BACK_SIZE) / 2.0, look.BACK_SIZE), false)
	var shown: Array = paragon.attached if preview.is_empty() else paragon.attached + [preview]
	for e in shown:
		var first := rect_of((e.slot as Vector2i) * wide)
		var board := Rect2(first.position, first.size * wide)
		if look.GROUND != null and view.intersects(board):
			draw_texture_rect(look.GROUND, board, false)
	var reaches: Dictionary = paragon.sockets.duplicate()
	if chosen != null and not reaches.has(chosen):
		reaches[chosen] = 0
	for socket in reaches:
		for q in paragon.places_in_reach(socket, paragon.glyph_radius(int(reaches[socket]))):
			if view.intersects(rect_of(q)):
				_put(look.AURA, rect_of(q))
	var links: Array = []                    # drawn over all nodes: a connector lies half on its neighbour
	for e in shown:
		var cells: PackedInt32Array = paragon.boards[e.board].cells
		for cell in cells.size():
			if cells[cell] == 0:
				continue
			var place: Vector2i = paragon.place_of(e, cell)
			var box := rect_of(place)
			if not view.intersects(box.grow(box.size.x)):
				continue
			var n: Dictionary = paragon.nodes[cells[cell]]
			var parts: Dictionary = look.KINDS[kind_of(n)]
			var has: bool = paragon.owned.has(place)
			for g in GROUNDS:
				if bool(parts[g].on):
					_put(parts[g], box)
			if has:
				_put(parts[UNLOCKED], box)
			elif bool(parts[LOCKED].on):
				_put(parts[LOCKED], box)
			if not has and paragon.can_buy(place) == "":
				_put(parts[GLOW], box)
			if bool(parts[SIGN].on):
				_put(parts[SIGN], box, look.ICONS.get(int(n.icon)))
			var glyph: int = paragon.glyph_at(place)
			if glyph != 0 and look.ICONS.get(paragon.glyph_icon(glyph)) != null:
				# Node_Glyph has no size of its own (0 x 0): the picture as large as it is, within the node
				var pic: Texture2D = look.ICONS[paragon.glyph_icon(glyph)]
				var big := pic.get_size() * minf(1.0, float(look.PITCH) / maxf(pic.get_width(), pic.get_height())) * zoom
				draw_texture_rect(pic, Rect2(box.get_center() - big / 2.0, big), false)
			if has:
				links.append([place, box, parts])
	for l in links:
		var beside: Array = paragon.joined(l[0])
		for i in 4:
			var q: Vector2i = l[0] + paragon.SIDES[i]
			if not beside.has(q):
				continue
			if paragon.owned.has(q):
				_put(l[2][CONNECTORS[i]], l[1])
			elif paragon.can_buy(q) == "":
				_put(l[2][ARROWS[i]], l[1])


func _get_tooltip(at: Vector2) -> String:
	var place := place_under(at)
	var n: Dictionary = paragon.node_at(place)
	if n.is_empty():
		return ""
	var lines: PackedStringArray = []
	var kind := kind_of(n)
	for t in [String(n.name), String(look.TEXTS.get(kind, ""))]:
		if t != "":
			lines.append(t)
	if bool(n.socket):
		lines.append(String(look.TEXTS.glyph_socket))
		if paragon.glyph_at(place) != 0:
			lines.append(String(look.TEXTS.glyph_in))
			lines.append(UiParagonGlyph.tell(paragon, paragon.glyph_at(place), place, look.TEXTS))
	if String(n.desc) != "":
		lines.append(GameText.plain(String(n.desc), {"values": n.numbers}))
	var more: PackedStringArray = []
	for i in n.gives.size():
		if String(n.gives[i].text) != "":
			lines.append(String(n.gives[i].text))
			for k in n.bonus.count(i):
				more.append(String(n.gives[i].text))
	var needs: Array = paragon.needs_at(place)
	if not more.is_empty() and not needs.is_empty():
		lines.append(String(look.TEXTS.bonus).replace("{s1}", ", ".join(more)))
		lines.append(String(look.TEXTS.needs))
		for a in needs:
			if a.need != null:
				# which core number: its attribute's own text with what is asked for ("+230 ...")
				var asked := GameText.plain(String(a.text), {"values": {"VALUE": a.need}})
				lines.append(String(look.TEXTS.met if float(a.have) >= float(a.need) else look.TEXTS.unmet)
					.replace("{s1}", str(int(a.have))).replace("{s2}", asked if asked != "" else str(int(a.need))))
	var why: String = paragon.can_buy(place)
	var told := String(look.TEXTS.get("buy" if why == "" else why, ""))
	if told != "":
		lines.append(told)
	return "\n".join(lines)


func _make_custom_tooltip(text: String) -> Object:
	return UiParagonChoice.tooltip_label(text)


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		var b := e as InputEventMouseButton
		if b.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			if b.button_index == MOUSE_BUTTON_LEFT:
				_dragging = b.pressed
			if b.pressed:
				_pressed_at = b.position
			elif _pressed_at != Vector2.INF:
				if _pressed_at.distance_to(b.position) < CLICK_SLACK and preview.is_empty():
					var place := place_under(b.position)
					if b.button_index == MOUSE_BUTTON_LEFT:
						if paragon.free_gate(place):
							gate_chosen.emit(place)
						elif paragon.owned.has(place) and bool(paragon.node_at(place).get("socket", false)):
							socket_chosen.emit(place)
						else:
							paragon.buy(place)
					elif not paragon.take_glyph(place) and not paragon.refund(place) and paragon.can_refund(place) == "board":
						paragon.detach(paragon.slot_behind(place))
				_pressed_at = Vector2.INF
			accept_event()
		elif b.pressed and b.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			# the point under the mouse stays under it
			var held := (b.position - size / 2.0) / zoom + middle
			zoom = clampf(zoom * (ZOOM_STEP if b.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / ZOOM_STEP), ZOOM_MIN, ZOOM_MAX)
			middle = held - (b.position - size / 2.0) / zoom
			queue_redraw()
			accept_event()
	elif e is InputEventMouseMotion and _dragging:
		middle -= (e as InputEventMouseMotion).relative / zoom
		queue_redraw()
