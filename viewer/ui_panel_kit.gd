# A panel of one of the game's UI dialogs built whole: ui_dialog.gd draws a dialog's own tree,
# this adds what it leaves out, for any dialog (ui_inventory.gd does the same for the character
# panel alone and has the measurements behind each rule in its comments):
#   - templates of OTHER dialogs (a host control with hTemplate of StyleWindows, StyleButtons,
#     ...) are instanced in the host's place, with the host's overrides;
#   - parent styles (hParentStyle: a named style of a dialog's ptStyles, by the hash of its
#     name) give every field the control does not set itself, and their pictures are drawn;
#   - buttons get their tiled plates per state (snoBtnTiledStyle*), radio buttons also the
#     chosen state's (snoBtnTiledStyleSelected*), and their picture (tIcon), which the native
#     reader does not hand over and is read from the record itself;
#   - a control the record has off (bActive 0) is hidden.
#
#   const PanelKit = preload("res://viewer/ui_panel_kit.gd")
#   var kit := PanelKit.new(storage, ui, 142317, _clicked)   # reads the record: not beside the worker
#   var panel := kit.panel("Template_MenuPanel", "MenuPanel_PlayerRight")
#   kit.place(panel, Rect2(...))        # or kit.dlg._place(panel, {}, area) for the record's own place
#
# The layout hypotheses are ui_inventory.gd's (see there): a stack's children keep no offsets
# along the stack unless the stack has unk_f89660f 1; a control centred vertically is offset by
# nTop alone; eTextJustify 1 left, 2 middle, 3 right with flTextPaddingL / R.
extends RefCounted

const UiDialog = preload("res://viewer/ui_dialog.gd")

const STACK_TYPES := ["StackPanel", "WrapPanel"]
const STACK_MARGINS := "unk_f89660f"
const RECORD_META := "kit_record"            # on an instanced template's root: the record it was made of
const OVERRIDES_META := "kit_overrides"      # on an instance's root: {control name: style} it writes over its template
const DONE_META := "kit_done"                # on a host whose template was looked for
const ICON_NAME := "KitIcon"                 # a button's picture (tIcon), our node
const BUTTON_STATES := [
	["normal", "hImageFrame", "snoBtnTiledStyleNormal"], ["hover", "hImageFrameMouseOver", "snoBtnTiledStyleMouseOver"],
	["pressed", "hImageFramePressed", "snoBtnTiledStylePressed"], ["disabled", "hImageFrameDisable", "snoBtnTiledStyleDisabled"],
]
# a radio button that is the chosen one of its group: its own plates and pictures
const SELECTED_STATES := [
	["normal", "hImageFrameSelected", "snoBtnTiledStyleSelectedNormal"], ["hover", "hImageFrameSelectedMouseOver", "snoBtnTiledStyleSelectedMouseOver"],
	["pressed", "hImageFrameSelectedPressed", "snoBtnTiledStyleSelectedPressed"],
]

# Kept for every kit: a dialog's record as the native reader gives it, and the pictures, fonts
# and tiled styles ui_dialog.gd makes of the game's files (each kit's UiDialogs share them), so
# a second panel does not read StyleWindows or StyleButtons again. Kits are made one at a time
# (at set-up on the main thread, later on the game's single worker).
static var RECORDS := {}
static var TILED := {}
static var READ_LOG: Array = []              # "dialog id, ms" of every record read (for the build's trace)

var storage
var ui
var id := -1
## Names of host controls whose templates are not to be built (the caller's pages not shown).
var skip := {}
var dlg: UiDialog
var on_click: Callable
var _dialogs := {}                           # dialog id -> UiDialog (its record, its templates)
var _styles := {}                            # dialog id -> {style name hash: style}
var _raw := {}                               # dialog id -> the record as JSON (for tIcon and the ids)
var _template_name := ""
var _templates := {}                         # dialog id -> {template name hash: template}


func _init(p_storage, p_ui, p_id: int, p_click := Callable()) -> void:
	storage = p_storage
	ui = p_ui
	id = p_id
	on_click = p_click
	dlg = dialog_of(id)


func ok() -> bool:
	return dlg != null and not dlg.dialog.is_empty()


## A dialog's record held by a UiDialog of its own (so its templates are built by it).
func dialog_of(p_id: int) -> UiDialog:
	if not _dialogs.has(p_id):
		var d := UiDialog.new(storage, ui)
		d.templates_by_hash = true
		d.on_click = _pressed
		d.for_list = true   # the panel's own: its sheets of pictures are read ahead next run (ui_dialog.gd)
		if not RECORDS.has(p_id):
			var from := Time.get_ticks_msec()
			RECORDS[p_id] = ui.dialog(storage, p_id)
			READ_LOG.append("%d %d ms" % [p_id, Time.get_ticks_msec() - from])
		d.dialog = RECORDS[p_id]
		d.dialog_id = p_id
		d._tiled = TILED
		_dialogs[p_id] = d
	return _dialogs[p_id]


func _pressed(control_name: String, control) -> void:
	if on_click.is_valid():
		on_click.call(control_name, control)


## The template `template_name` of the dialog as a control named `new_name`, built whole.
## `fields` are our own numbers over the template root's ({field: number}). Null when the dialog
## has no such template.
func panel(template_name: String, new_name := "", fields := {}) -> Control:
	var record := template(id, UiDialog.name_hash(template_name))
	if record.is_empty():
		return null
	_template_name = template_name
	var name := new_name if new_name != "" else template_name
	if not fields.is_empty():
		dlg.patch[name] = fields
	var p := dlg.instance_template(template_name, name)
	if p == null:
		return null
	p.set_meta(RECORD_META, record)
	finish(p)
	return p


## The dialog's own instance of its panel: the child of the dialog's root whose name ends with
## `ends_with` ("Right": NecroPanel_PlayerRight, Abilities_Right), built whole with what that
## instance writes over its template (the close button on, the legend off, ...). The record has
## such an instance off at rest (the game turns it on when the screen opens); it comes back on.
## Null when the dialog has none.
func root_instance(ends_with: String, p_skip := []) -> Control:
	for n in p_skip:
		skip[String(n)] = true
	var root_record: Dictionary = dlg.dialog.get("root", {})
	for ch in root_record.get("children", []):
		if not String(ch.name).ends_with(ends_with):
			continue
		var tmpl := template(int(ch.style.get("template_ui", -1)), int(ch.style.get("template_hash", 0)))
		if tmpl.is_empty() or int(ch.style.get("template_ui", -1)) != id:
			continue
		var ov := {}
		for o in ch.get("overrides", []):
			ov[String(o.path)] = o.style
		var p := dlg._make(ch, {})
		p.set_meta(RECORD_META, tmpl)
		p.set_meta(OVERRIDES_META, ov)
		finish(p)
		p.visible = true
		return p
	return null


## What panel() does after the tree is made; for a tree made elsewhere (a dialog's own root).
func finish(p: Control) -> void:
	var t := [Time.get_ticks_msec()]
	_instance_foreign(p)
	t.append(Time.get_ticks_msec())
	_apply_parent_styles(p)
	t.append(Time.get_ticks_msec())
	_drop_stack_offsets(p)
	_centre_by_top(p)
	_justify_texts(p)
	_buttons(p)
	t.append(Time.get_ticks_msec())
	_apply_states(p)
	READ_LOG.append("finish %s: templates %d, parent styles %d, buttons %d ms" % [p.name, t[1] - t[0], t[2] - t[1], t[3] - t[2]])


## On the worker: reads one dialog's record ahead (kept for every kit, as dialog_of keeps it)
## and gives the other dialogs it names (its templates' and parent styles' own), so that a
## caller can read those next, one a job. A page built later finds them read.
static func read_ahead(p_storage, p_ui, p_id: int) -> Array:
	if p_id <= 0:
		return []
	if not RECORDS.has(p_id):
		var from := Time.get_ticks_msec()
		RECORDS[p_id] = p_ui.dialog(p_storage, p_id)
		READ_LOG.append("ahead %d %d ms" % [p_id, Time.get_ticks_msec() - from])
	var named := {}
	_named(RECORDS[p_id], named)
	named.erase(p_id)
	return named.keys()


static func _named(v, out: Dictionary) -> void:
	if v is Dictionary:
		for k in v:
			var x = v[k]
			if (k == "template_ui" or k == "parent_ui") and (x is int or x is float):
				if int(x) > 0:
					out[int(x)] = true
			elif x is Dictionary or x is Array:
				_named(x, out)
	elif v is Array:
		for x in v:
			_named(x, out)


## A template of a dialog by the hash of its name ({} when it has none).
func template(p_id: int, name_hash: int) -> Dictionary:
	if name_hash == 0:
		return {}
	# the names are hashed once a dialog (a page asks for a template per host: hundreds of times)
	if not _templates.has(p_id):
		var by_hash := {}
		for t in dialog_of(p_id).dialog.get("templates", []):
			var h := UiDialog.name_hash(String(t.name))
			if not by_hash.has(h):
				by_hash[h] = t
		_templates[p_id] = by_hash
	return (_templates[p_id] as Dictionary).get(name_hash, {})


## Places `p` at `rect` (design pixels) and lays its children out by the record's rules.
func place(p: Control, rect: Rect2) -> void:
	p.position = rect.position
	p.size = rect.size
	dlg._layout_children(p, p.get_meta("ui_style"))


## A control of the built panel by its name (the first of that name), or null.
func node(n: String) -> Control:
	for d in _dialogs.values():
		var c = (d as UiDialog).nodes.get(n)
		if c != null and is_instance_valid(c):
			return c
	return null


# ---- templates of other dialogs ----

static func _record_control(c: Dictionary, n: String) -> Dictionary:
	if String(c.get("name", "")) == n:
		return c
	for ch in c.get("children", []):
		var r := _record_control(ch, n)
		if not r.is_empty():
			return r
	return {}


# The record the tree a node stands in was made of (the nearest instanced template above it).
func _record_above(n: Node) -> Dictionary:
	var at := n
	while at != null:
		if at.has_meta(RECORD_META):
			return at.get_meta(RECORD_META)
		at = at.get_parent()
	return {}


# Each empty host with a template of another dialog is replaced by that template's tree, built
# by that dialog's UiDialog with the host's overrides and the host's own fields over the
# template root's. A template may hold hosts of its own, so this goes round until none is left.
func _instance_foreign(top: Control) -> void:
	for turn in 4:
		var changed := false
		for n in top.find_children("*", "Control", true, false):
			if not is_instance_valid(n) or n.is_queued_for_deletion() or n.has_meta(DONE_META):
				continue
			if n.has_meta("ui_style") and _has_controls(n):
				_root_fields(n)
				continue
			if not n.has_meta("ui_style") or n.get_child_count() > 0:
				continue
			var s: Dictionary = n.get_meta("ui_style")
			var from := int(s.get("template_ui", -1))
			if from <= 0:
				continue
			n.set_meta(DONE_META, true)
			if skip.has(String(n.name)):
				(n as Control).visible = false
				continue
			var tmpl := template(from, int(s.get("template_hash", 0)))
			if tmpl.is_empty():
				continue
			var fd := dialog_of(from)
			# what the host writes over the template, then what the instances above write
			# (the nearest first, so the outermost has the last word)
			var ov := {}
			for o in _record_control(_record_above(n), String(n.name)).get("overrides", []):
				ov[String(o.path)] = o.style
			var above: Node = n.get_parent()
			while above != null:
				if above.has_meta(OVERRIDES_META):
					var more: Dictionary = above.get_meta(OVERRIDES_META)
					for k in more:
						ov[k] = more[k]
				above = above.get_parent()
			var d: Dictionary = tmpl.duplicate(true)
			d.name = String(n.name)
			for k in s.num:
				d.style.num[k] = s.num[k]
			var inst: Control = fd._make(d, ov)
			inst.set_meta(RECORD_META, tmpl)
			inst.set_meta(OVERRIDES_META, ov)
			inst.set_meta(DONE_META, true)
			var host_parent := n.get_parent()
			var at := n.get_index()
			host_parent.remove_child(n)
			n.queue_free()
			host_parent.add_child(inst)
			host_parent.move_child(inst, at)
			dlg.nodes[String(inst.name)] = inst
			changed = true
		if not changed:
			break


static func _has_controls(n: Node) -> bool:
	for k in n.get_children():
		if k.has_meta("ui_style") and not k.has_meta("ui_piece"):
			return true
	return false


# A host that names a template of ANOTHER dialog and has children of its own (the skill tree's
# Legend: ButtonLegend's template "Legend" with the page's own buttons in it). HYPOTHESIS: the
# host stands for the template's root, its children in place of the template's: it takes the
# root's place, size and plate where it has none of its own (the legend's place at the foot:
# nTop 1024, anchored below; left out, the buttons lay at the panel's top). The root's bActive
# is not taken (what shows is the host's own matter).
func _root_fields(n: Control) -> void:
	n.set_meta(DONE_META, true)
	var s: Dictionary = n.get_meta("ui_style")
	var from := int(s.get("template_ui", -1))
	if from <= 0 or from == id:
		return
	var tmpl := template(from, int(s.get("template_hash", 0)))
	if tmpl.is_empty() or not (tmpl.get("style") is Dictionary):
		return
	dialog_of(from)
	var added := {"type": String(s.get("type", "")), "num": {}, "images": {}, "snos": {}, "colors": {}}
	for part in ["num", "images", "snos", "colors"]:
		var theirs = tmpl.style.get(part, {})
		if not (theirs is Dictionary) or not (s.get(part) is Dictionary):
			continue
		for k in theirs:
			if k != "bActive" and not s[part].has(k):
				s[part][k] = theirs[k]
				added[part][k] = theirs[k]
	if not (n is Button) and (added.images.has("hImageFrame") or added.snos.has("snoTiledStyle")):
		dlg._background(n, added)


# ---- parent styles ----

func _styles_of(p_id: int) -> Dictionary:
	if not _styles.has(p_id):
		var by_hash := {}
		for st in dialog_of(p_id).dialog.get("styles", []):
			by_hash[UiDialog.name_hash(String(st.name))] = st.style
		_styles[p_id] = by_hash
	return _styles[p_id]


func _apply_parent_styles(top: Control) -> void:
	var all: Array = [top]
	all.append_array(top.find_children("*", "Control", true, false))
	for n in all:
		if not n.has_meta("ui_style"):
			continue
		var s: Dictionary = n.get_meta("ui_style")
		var added := {"type": String(s.get("type", "")), "num": {}, "images": {}, "snos": {}, "colors": {}}
		var from: Dictionary = s
		for depth in 4:
			var pid := int(from.get("parent_ui", -1))
			var ph := int(from.get("parent_hash", 0))
			if ph == 0:
				break
			var p = _styles_of(pid if pid > 0 else id).get(ph)
			if not (p is Dictionary):
				break
			for part in ["num", "images", "snos", "colors"]:
				for k in p[part]:
					if not s[part].has(k):
						s[part][k] = p[part][k]
						added[part][k] = p[part][k]
			from = p
		if not (n is Button) and (added.images.has("hImageFrame") or added.snos.has("snoTiledStyle")):
			dlg._background(n, added)


# ---- layout corrections (ui_inventory.gd has the measurements) ----

func _drop_stack_offsets(top: Control) -> void:
	var all: Array = [top]
	all.append_array(top.find_children("*", "Control", true, false))
	for n in all:
		if not n.has_meta("ui_style"):
			continue
		var s: Dictionary = n.get_meta("ui_style")
		var num: Dictionary = s.get("num", {})
		if not String(s.get("type", "")) in STACK_TYPES or float(num.get(STACK_MARGINS, 0)) != 0.0:
			continue
		var along := ["nLeft", "nRight"] if float(num.get("bHorizontal", 0)) != 0.0 else ["nTop", "nBottom"]
		for k in n.get_children():
			if k.has_meta("ui_style") and not k.has_meta("ui_piece"):
				for f in along:
					((k.get_meta("ui_style") as Dictionary).get("num", {}) as Dictionary).erase(f)


func _centre_by_top(top: Control) -> void:
	for n in top.find_children("*", "Control", true, false):
		if not n.has_meta("ui_style"):
			continue
		var num: Dictionary = (n.get_meta("ui_style") as Dictionary).get("num", {})
		if int(num.get("eVerticalAnchoring", 0)) == 1 and float(num.get("nBottom", 0)) > 0.0:
			num.erase("nBottom")


func _justify_texts(top: Control) -> void:
	for n in top.find_children("*", "Label", true, false):
		if not n.has_meta("ui_style"):
			continue
		var num: Dictionary = (n.get_meta("ui_style") as Dictionary).get("num", {})
		match int(num.get("eTextJustify", 2)):
			1: (n as Label).horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			3: (n as Label).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var left := float(num.get("flTextPaddingL", 0))
		var right := float(num.get("flTextPaddingR", 0))
		if left > 0.0 or right > 0.0:
			var pad := StyleBoxEmpty.new()
			pad.content_margin_left = maxf(left, 0.0)
			pad.content_margin_right = maxf(right, 0.0)
			(n as Label).add_theme_stylebox_override("normal", pad)


# ---- which controls are on ----

func _apply_states(top: Control) -> void:
	for n in top.find_children("*", "Control", true, false):
		if not n.has_meta("ui_style"):
			continue
		var num: Dictionary = (n.get_meta("ui_style") as Dictionary).get("num", {})
		if num.has("bActive") and int(num.bActive) == 0:
			(n as Control).visible = false


# ---- buttons ----

# A button's plates per state, from every field its style has after the parent styles (ui_dialog.gd
# draws only a button's own hImageFrame), kept on the button for chosen() to swap.
func _buttons(top: Control) -> void:
	for n in top.find_children("*", "Button", true, false):
		if not n.has_meta("ui_style"):
			continue
		var b := n as Button
		var s: Dictionary = b.get_meta("ui_style")
		var plain := _boxes(s, BUTTON_STATES)
		var picked := _boxes(s, SELECTED_STATES)
		if plain.is_empty() and picked.is_empty():
			continue
		b.set_meta("kit_plain", plain)
		b.set_meta("kit_picked", picked)
		_dress(b, false)


func _boxes(s: Dictionary, states: Array) -> Dictionary:
	var out := {}
	for st in states:
		var sb: StyleBox = null
		if s.images.has(st[1]) and int(s.images[st[1]]) != 0:
			var tex: Texture2D = dlg.image(int(s.images[st[1]]))
			if tex != null:
				var t := StyleBoxTexture.new()
				t.texture = tex
				sb = t
		elif s.snos.has(st[2]) and int(s.snos[st[2]]) > 0:
			sb = _tiled_box(int(s.snos[st[2]]))
		if sb != null:
			out[st[0]] = sb
	return out


# A tiled style's plate, made once for every kit: ui_dialog.gd's tiled_stylebox reads the
# picture back, cuts and scales it and makes a texture of it at every call, and a page asks
# for the same few styles for each state of each of its buttons. The kit's buttons share the
# box (none of them changes it: _dress only sets it as an override).
static var TILED_BOXES := {}
func _tiled_box(tiled: int) -> StyleBox:
	if not TILED_BOXES.has(tiled):
		var sb: StyleBox = dlg.tiled_stylebox(tiled)
		if sb == null:
			sb = _pieces_box(tiled)
		TILED_BOXES[tiled] = sb
	return TILED_BOXES[tiled]


# A plate of three pictures side by side (HorizontalTiledWindowPieces: left, middle, right, drawn
# at flImageScale), which ui_dialog.gd's tiled_stylebox does not make (it makes NSlice ones): one
# picture of the three, the middle one stretched between the ends. The main tabs' plates are such
# (BtnMainNavOptm_*).
static var PIECE_BOXES := {}
func _pieces_box(tiled: int) -> StyleBox:
	if PIECE_BOXES.has(tiled):
		return PIECE_BOXES[tiled]
	var out: StyleBoxTexture = null
	if not TILED.has(tiled):
		TILED[tiled] = ui.tiled_style(storage, tiled)
	var t: Dictionary = TILED[tiled]
	if not t.is_empty() and String(t.get("type", "")) == "HorizontalTiledWindowPieces":
		var parts: Array = []
		for k in ["hPieceLeft", "hPieceMiddle", "hPieceRight"]:
			var tex: Texture2D = dlg.image(int((t.images as Dictionary).get(k, 0)))
			var img: Image = Game.pixels(tex)
			parts.append(img)
		if parts[1] != null:
			var scale := float(t.get("scale", 1.0))
			var w := 0
			var h := 0
			for img in parts:
				if img != null:
					if scale > 0.0 and scale != 1.0:
						img.resize(maxi(1, int(img.get_width() * scale)), maxi(1, int(img.get_height() * scale)), Image.INTERPOLATE_LANCZOS)
					w += img.get_width()
					h = maxi(h, img.get_height())
			var whole := Image.create(w, h, false, Image.FORMAT_RGBA8)
			var x := 0
			for img in parts:
				if img != null:
					whole.blit_rect(img, Rect2i(0, 0, img.get_width(), img.get_height()), Vector2i(x, 0))
					x += img.get_width()
			out = StyleBoxTexture.new()
			out.texture = ImageTexture.create_from_image(whole)
			out.texture_margin_left = (parts[0] as Image).get_width() if parts[0] != null else 0
			out.texture_margin_right = (parts[2] as Image).get_width() if parts[2] != null else 0
	PIECE_BOXES[tiled] = out
	return out


func _dress(b: Button, picked: bool) -> void:
	var plain: Dictionary = b.get_meta("kit_plain", {})
	var chosen_boxes: Dictionary = b.get_meta("kit_picked", {})
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "disabled"]:
		var sb: StyleBox = plain.get(state, plain.get("normal", empty))
		if picked:
			sb = chosen_boxes.get(state, chosen_boxes.get("normal", sb))
		b.add_theme_stylebox_override(state, sb)
		if state == "normal":
			b.add_theme_stylebox_override("focus", sb)
		elif state == "pressed":
			b.add_theme_stylebox_override("hover_pressed", sb)


## Marks a radio button as the chosen one of its group (or not): its plates and its picture.
func chosen(b: Button, on: bool) -> void:
	if b == null:
		return
	b.set_meta("kit_chosen", on)
	_dress(b, on)
	var icon := b.get_node_or_null(ICON_NAME) as TextureRect
	if icon != null:
		var key := "kit_picked" if on else "kit_plain"
		if icon.has_meta(key) and icon.get_meta(key) != null:
			icon.texture = icon.get_meta(key)


# ---- the record itself: pictures of buttons, ids ----

# Kept for every kit (a record's text is parsed once: StyleWindows and StyleButtons are large).
static var RAW := {}
func raw(p_id: int) -> Dictionary:
	if not RAW.has(p_id):
		var from := Time.get_ticks_msec()
		var j = JSON.parse_string(storage.record_json(p_id))
		RAW[p_id] = j if j is Dictionary else {}
		READ_LOG.append("raw %d %d ms" % [p_id, Time.get_ticks_msec() - from])
	return RAW[p_id]


## A named style of a dialog (ptStyles, by the hash of its name) as the record has it, flat.
func raw_style(p_id: int, key: int) -> Dictionary:
	var out := {}
	for st in raw(p_id).get("ptStyles", []):
		if st is Dictionary and int(st.get("nKey", 0)) == key:
			for part in st.get("ptStyle", []):
				if part is Dictionary:
					_flat(part, out)
			break
	return out


static func _raw_control(c: Dictionary, n: String) -> Dictionary:
	if String(c.get("szName", "")) == n:
		return c
	for ch in c.get("arChildren", []):
		if ch is Dictionary:
			var r := _raw_control(ch, n)
			if not r.is_empty():
				return r
	return {}


## A template of a dialog as the record has it, by the hash of its name.
static var RAW_TEMPLATES := {}               # dialog id -> {template name hash: template}
func raw_template(p_id: int, name_hash: int) -> Dictionary:
	if not RAW_TEMPLATES.has(p_id):
		var by_hash := {}
		for t in raw(p_id).get("tTemplates", []):
			if t is Dictionary:
				var h := UiDialog.name_hash(String(t.get("szName", "")))
				if not by_hash.has(h):
					by_hash[h] = t
		RAW_TEMPLATES[p_id] = by_hash
	return (RAW_TEMPLATES[p_id] as Dictionary).get(name_hash, {})


# Every optional field of a style, flat: {field name: value}; a bound value ({value: ...}) is
# unwrapped, a picture ({hImageHandle}) becomes its handle, a record ({sno, name}) its number.
static func _flat(style: Dictionary, out: Dictionary) -> void:
	for k in style:
		var v = style[k]
		if not (v is Dictionary):
			continue
		if String(k).begins_with("hOptional"):
			for f in v:
				out[f] = _plain(v[f])
		elif String(k).begins_with("t"):
			_flat(v, out)


static func _plain(v):
	if v is Dictionary and v.has("value") and v.has("data_store"):
		v = v.value
	if v is Dictionary and v.has("hImageHandle"):
		return int(v.hImageHandle)
	if v is Dictionary and v.has("sno") and v.has("name"):
		return int(v.sno)
	return v


## The fields of a control of a template as the record has them, flat (see _flat): the fields
## of the template the control instances (and that one's own template) first, then what the
## template `in_template` writes over them for this control (tStyleOverrides of a host above
## are NOT followed), then the control's own.
## `in_template` "" is the dialog's own root; `p_id` another dialog than the kit's.
func raw_fields(in_template: String, control_name: String, p_id := -1) -> Dictionary:
	var out := {}
	var of := p_id if p_id > 0 else id
	var top = raw_template(of, UiDialog.name_hash(in_template)) if in_template != "" else raw(of).get("tUIRoot", {})
	var c := _raw_control(top if top is Dictionary else {}, control_name)
	if c.is_empty():
		return out
	var chain: Array = [c]
	var at := c
	for depth in 4:
		var own := {}
		for st in at.get("ptInlineStyle", []):
			if st is Dictionary:
				_flat(st, own)
		var t = own.get("hTemplate")
		if not (t is Dictionary) or int(t.get("szControlName", 0)) == 0:
			break
		var from = t.get("snoUI")
		var next := raw_template(int(from.sno) if from is Dictionary else (int(from) if from is float or from is int else of), int(t.szControlName))
		if next.is_empty():
			break
		chain.push_front(next)
		at = next
	# under them all: the named style the control's own style stands on (hParentStyle)
	for st in c.get("ptInlineStyle", []):
		var parent = st.get("hParentStyle") if st is Dictionary else null
		if parent is Dictionary and int(parent.get("szControlName", 0)) != 0:
			var from = parent.get("snoUI")
			out = raw_style(int(from.sno) if from is Dictionary else of, int(parent.szControlName))
			break
	for link in chain:
		for st in link.get("ptInlineStyle", []):
			if st is Dictionary:
				_flat(st, out)
	return out


## Gives a button the plates its record fields name and its built style lacks (a template's own
## fields under the one the control instances: the main tabs' chosen plate is written two
## templates down), per state of BUTTON_STATES and SELECTED_STATES.
func add_plates(b: Button, fields: Dictionary) -> void:
	if b == null:
		return
	for pair in [["kit_plain", BUTTON_STATES], ["kit_picked", SELECTED_STATES]]:
		var have: Dictionary = b.get_meta(pair[0], {})
		for st in pair[1]:
			if have.has(st[0]):
				continue
			var sb: StyleBox = null
			var pic = fields.get(st[1], 0)
			var tiled = fields.get(st[2], 0)
			if (pic is float or pic is int) and int(pic) != 0:
				var tex: Texture2D = dlg.image(int(pic))
				if tex != null:
					sb = StyleBoxTexture.new()
					(sb as StyleBoxTexture).texture = tex
			elif (tiled is float or tiled is int) and int(tiled) > 0:
				sb = _tiled_box(int(tiled))
			if sb != null:
				have[st[0]] = sb
		b.set_meta(pair[0], have)
	_dress(b, bool(b.get_meta("kit_chosen", false)))


## Puts a button's picture on it from its record fields (raw_fields): hImageFrameIcon in a box
## nButtonIconWidth x nButtonIconHeight, in the middle (eButtonIconAlignment 2: the only one
## met; HYPOTHESIS for the others: the same), and the chosen state's hImageFrameIconSelected.
func add_icon(b: Button, fields: Dictionary) -> void:
	if b == null or int(fields.get("hImageFrameIcon", 0)) == 0:
		return
	var tex: Texture2D = dlg.image(int(fields.hImageFrameIcon))
	if tex == null:
		return
	var icon := TextureRect.new()
	icon.name = ICON_NAME
	icon.texture = tex
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var w := float(fields.get("nButtonIconWidth", tex.get_width()))
	var h := float(fields.get("nButtonIconHeight", tex.get_height()))
	icon.set_anchors_preset(Control.PRESET_CENTER)
	icon.offset_left = -w / 2.0
	icon.offset_right = w / 2.0
	icon.offset_top = -h / 2.0
	icon.offset_bottom = h / 2.0
	icon.set_meta("kit_plain", tex)
	var picked := int(fields.get("hImageFrameIconSelected", 0))
	if picked != 0:
		var ptex: Texture2D = dlg.image(picked)
		if ptex != null:
			icon.set_meta("kit_picked", ptex)
	b.add_child(icon)
