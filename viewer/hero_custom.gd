# S8 M12 (docs/10): the customization panel, as in the game's pictures: four tabs (face and body,
# hair, accessories, finalize), filled from the game's option lists for the class:
#   faces FaceDefinition (140), hair styles HairStyleDefinition (138), facial hair
#   FacialHairDefinition (139), eye colours EyeColorDefinition (131), makeup MakeupDefinition (132),
#   jewelry JewelryDefinition (119), markings MarkingShapeDefinition (115), marking colours
#   MarkingColorDefinition (133); skin colours from the player actor (arSkinColorChoices), hair
#   colours HairColorDefinition (134, native hair_colors). Skin: all 31 shown choices, the pale
#   "0-dead" first; the last entry (HairStylePreviewColor) is not a choice.
# An option is the class's when fUsableByClass[ePlayerClass] is 1, or its eClassRestriction is the
# class or none; store items (names with "_stor", "_lte", unnamed) are left out. Each list's
# empty record (named "Axe Bad Data" in the toc) is its "none" choice, first, as in the game. Names: the option's string list
# ("Name"; "male : female" texts give the gender's half).
# Shown on the hero (native set_hero_style, set_skin_color, set_hair_color): face, hair style, skin
# and hair colour, the beard (FacialHairDefinition unk_2ab2122: the hero's B## part, 0 none; the
# face's own shell keeps its stubble), the jewelry (JewelryDefinition dwSubObjectStyle: the
# appearance jwl<nn>_<prefix>), the eye colour, makeup, marking and marking colour (record ids for
# native set_hero_looks, baked into the eye, head and body textures), armour on or off.
extends VBoxContainer

signal changed          # the hero must be exported again
signal tab_changed(t: int)
signal start_game

const G_FACE := 140
const G_HAIR_STYLE := 138
const G_FACIAL := 139
const G_EYE := 131
const G_MAKEUP := 132
const G_JEWEL := 119
const G_MARK := 115
const G_MARK_COLOR := 133
const DEFAULT_HAIR := 1292299  # 002DarkBrown
const GameText = preload("res://viewer/game_text.gd")
const Rules = preload("res://viewer/rules.gd")
const UiDialog = preload("res://viewer/ui_dialog.gd")
const Caret = preload("res://viewer/caret.gd")
const CC_DIALOG := 479521   # FrontEnd_CharacterCreate_Overlay: the fonts of its texts are read from it
# ours (rules menu.swatch_px, menu.swatch_columns, menu.name_limit)
static var SWATCH: int:
	get: return Rules.whole("menu.swatch_px", 60)
static var COLUMNS: int:
	get: return Rules.whole("menu.swatch_columns", 7)
static var NAME_LIMIT: int:
	get: return Rules.whole("menu.name_limit", 12)

var storage
var texts: Callable            # (label, fallback) -> the game's text (FrontEnd_CharacterCreate)
var font: Font = null
var image: Callable            # (handle) -> Texture2D or null: UI images
var pclass := 0                # ePlayerClass
var female := false
var actor := -1
var lists := {}                # kind -> [{id, name, style, color, icon}]
var skins: Array = []          # native skin_colors(actor) without the "dead" choice
var hairs: Array = []          # native hair_colors(actor)
var tab := 0
var armour := false
var name_edit: LineEdit
var picks := {"face": 0, "hair_style": 0, "facial": 0, "eye": 0, "makeup": 0, "jewelry": 0, "marking": 0,
	"marking_color": 0, "skin": -1, "hair": DEFAULT_HAIR, "seasonal": true, "solo": false, "hardcore": false, "name": ""}
var _cache := {}               # "group:class:gender" -> list
var _body: VBoxContainer
var _buttons: HBoxContainer


func _init() -> void:
	add_theme_constant_override("separation", _ri("custom_gap", 12))
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", _ri("custom_gap", 12))
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_body)
	_buttons = HBoxContainer.new()
	add_child(_buttons)


# A record of the game. The storage serves one reader at a time: called on the main thread while
# the game's worker reads, it waits for the worker first (as ui_dialog.gd's reads do).
static func read(st, id: int) -> Dictionary:
	if OS.get_thread_caller_id() == OS.get_main_thread_id():
		var loop = Engine.get_main_loop()
		var g = (loop as SceneTree).root.get_node_or_null("Game") if loop is SceneTree else null
		if g != null and bool(g.get("busy")) and g.has_method("wait_worker"):
			g.wait_worker()
	var text: String = st.record_json(id)
	var v = JSON.parse_string(text) if text != "" else null
	return v if v is Dictionary else {}


# The option lists for a class and gender, the hero's skin and hair colours; keeps the picks that
# still exist (the same index in a list of the same length), else the first.
func setup(p_storage, p_class: int, p_actor: int, p_female: bool) -> void:
	storage = p_storage
	pclass = p_class
	actor = p_actor
	female = p_female
	for k in [["face", G_FACE], ["hair_style", G_HAIR_STYLE], ["facial", G_FACIAL], ["eye", G_EYE], ["makeup", G_MAKEUP],
			["jewelry", G_JEWEL], ["marking", G_MARK], ["marking_color", G_MARK_COLOR]]:
		lists[k[0]] = _options(k[1])
		if int(picks[k[0]]) >= (lists[k[0]] as Array).size():
			picks[k[0]] = 0
	skins = []
	var all_skins: Array = storage.skin_colors(actor)
	for c in all_skins:
		if not String(c.label).to_lower().contains("preview"):  # HairStylePreviewColor: not a skin
			skins.append(c)
	hairs = storage.hair_colors(actor)
	if not hairs.any(func(h): return int(h.id) == int(picks.hair)):
		picks.hair = DEFAULT_HAIR if hairs.any(func(h): return int(h.id) == DEFAULT_HAIR) else (int(hairs[0].id) if not hairs.is_empty() else DEFAULT_HAIR)
	if int(picks.skin) >= all_skins.size():
		picks.skin = -1


func _options(group: int) -> Array:
	var key := "%d:%d:%d" % [group, pclass, int(female)]
	if _cache.has(key):
		return _cache[key]
	var out := []
	var seen_bad := false
	var class_colors := _class_colors() if group == G_MARK_COLOR else {}
	var none := {}
	for e in storage.toc_entries(group):
		var n := String(e.name)
		if n == "Axe Bad Data":
			# each list's empty record (no mesh, mask or icon): the game's "none" choice; the eye
			# colours' is not offered (14 for the warlock, as in the game's pictures)
			seen_bad = true
			if group != G_EYE:
				var label: String = texts.call("NoneLabel", "Brak")
				if group == G_MARK:
					label = "Usuń: " + String(texts.call("AccessoriesMarkings", "Wzory"))
				none = {"id": int(e.id), "name": label, "style": -1, "sort": -1, "icon": 0, "color": Color(0.1, 0.1, 0.1)}
			continue
		var low := n.to_lower()
		if n.strip_edges() == "" or low.contains("_stor") or low.contains("_lte") or low.begins_with("death"):
			continue
		if group == G_MARK_COLOR and seen_bad and not class_colors.has(int(e.id)):
			continue
		var r := read(storage, int(e.id))
		if r.has("fUsableByClass"):
			var u: Array = r.fUsableByClass
			if pclass < u.size() and int(u[pclass]) == 0:
				continue
		if r.has("eClassRestriction"):
			var c := int(r.eClassRestriction)
			if c >= 0 and c != pclass and c != 255 and c != -1:
				continue
		var sub := int(r.get("unk_2ab2122", 0)) if group == G_FACIAL else int(r.get("dwSubObjectStyle", -1))
		var it := {"id": int(e.id), "name": _name(int(e.id), n), "style": sub,
			"sort": int(r.get("nSortOrder", r.get("dwSubObjectStyle", 0)))}
		var ui = r.get("rgbaUIDisplayColor")
		if ui is Array and ui.size() >= 3:
			it.color = Color8(int(ui[0]), int(ui[1]), int(ui[2]))
		var paint = r.get("arPaintColorSamples")
		if paint is Array and not paint.is_empty() and paint[0] is Array:
			it.color = Color(float(paint[0][0]), float(paint[0][1]), float(paint[0][2]))
		var icon := int(r.get("hIconImage", 0))
		var icons = r.get("tIcons")
		if icons is Array and pclass < icons.size():
			icon = int(icons[pclass].get("hFemaleImage" if female else "hDefaultImage", 0))
		it.icon = icon
		out.append(it)
	out.sort_custom(func(a, b): return a.sort < b.sort if a.sort != b.sort else a.id < b.id)
	if not none.is_empty():
		out.push_front(none)
	_cache[key] = out
	return out


# Marking colours: the base set (the toc's entries up to its placeholder) and the default colours
# of the class's own markings; the later ones are store colours.
func _class_colors() -> Dictionary:
	var d := {}
	for m in lists.get("marking", []):
		var c = read(storage, int(m.id)).get("snoDefaultColor")
		if c is Dictionary:
			d[int(c.sno)] = true
	return d


# "|5 Dzika broda : Dzikie piękno": the male and female names; markup dropped.
func _name(id: int, fallback: String) -> String:
	var t: String = storage.text(id, "Name")
	if t == "":
		return fallback
	t = GameText.plain(t, {"female": female})
	return t if t != "" else fallback


# The hero's look for export: face and hair style numbers, skin choice, hair colour, armour.
func style() -> Dictionary:
	var f: Array = lists.get("face", [])
	var h: Array = lists.get("hair_style", [])
	var b: Array = lists.get("facial", [])
	var j: Array = lists.get("jewelry", [])
	return {"face": int(f[picks.face].style) if not f.is_empty() else -1,
		"hair": int(h[picks.hair_style].style) if not h.is_empty() else -1,
		"beard": int(b[picks.facial].style) if not b.is_empty() else -1,
		"jewelry": int(j[picks.jewelry].style) if not j.is_empty() else -1,
		"eye": _pick_id("eye"), "makeup": _pick_id("makeup"), "marking": _pick_id("marking"),
		"marking_color": _pick_id("marking_color"),
		"skin": _skin_index(), "hair_color": int(picks.hair), "armour": armour}


# The record id of a list's pick (-1: none or no list).
func _pick_id(kind: String) -> int:
	var l: Array = lists.get(kind, [])
	var i := int(picks.get(kind, 0))
	# the "none" entry is the list's empty record: native reads nothing from it
	if i < 0 or i >= l.size():
		return -1
	return int(l[i].id)


func _skin_index() -> int:
	# picks.skin indexes `skins` (the shown ones); the exporter wants the actor's own index
	if int(picks.skin) < 0 or int(picks.skin) >= skins.size():
		return -1
	return int(skins[picks.skin].index)


# A template's look for the exporter without the panel: face and hair style are their records'
# dwSubObjectStyle, the skin and hair colour the template's own (what style() gives after
# apply_look, when the template's choices are in the lists).
static func look_style(st, look: Dictionary) -> Dictionary:
	var sub := func(sno) -> int:
		return int(read(st, int(sno.sno)).get("dwSubObjectStyle", -1)) if sno is Dictionary else -1
	var hc = look.get("snoHairColor")
	var fh = look.get("snoFacialHair")
	# the "none" jewelry record has style 0 too, but no icon
	var jw = look.get("snoJewelry")
	var jr: Dictionary = read(st, int(jw.sno)) if jw is Dictionary else {}
	return {"face": sub.call(look.get("snoFace")), "hair": sub.call(look.get("snoHairStyle")),
		"beard": int(read(st, int(fh.sno)).get("unk_2ab2122", 0)) if fh is Dictionary else -1,
		"jewelry": int(jr.get("dwSubObjectStyle", -1)) if int(jr.get("hIconImage", 0)) != 0 else -1,
		"eye": _sno(look.get("snoEyeColor")), "makeup": _sno(look.get("snoMakeup")),
		"marking": _sno(look.get("snoMarkingShape")), "marking_color": _sno(look.get("snoMarkingColor")),
		"skin": int(look.get("nSkinColorChoice", -1)), "hair_color": int(hc.sno) if hc is Dictionary else DEFAULT_HAIR}


static func _sno(v) -> int:
	return int(v.sno) if v is Dictionary and int(v.get("sno", -1)) > 0 else -1


# A template (PlayerClassDefinition tIconicLooks.arCompleteLooks[].tIconicLook): its options.
func apply_look(look: Dictionary) -> void:
	var by_id := func(kind: String, sno) -> void:
		if sno is Dictionary:
			var l: Array = lists.get(kind, [])
			for i in l.size():
				if int(l[i].id) == int(sno.sno):
					picks[kind] = i
	by_id.call("face", look.get("snoFace"))
	by_id.call("hair_style", look.get("snoHairStyle"))
	by_id.call("facial", look.get("snoFacialHair"))
	by_id.call("eye", look.get("snoEyeColor"))
	by_id.call("makeup", look.get("snoMakeup"))
	by_id.call("jewelry", look.get("snoJewelry"))
	by_id.call("marking", look.get("snoMarkingShape"))
	by_id.call("marking_color", look.get("snoMarkingColor"))
	var hc = look.get("snoHairColor")
	if hc is Dictionary:
		picks.hair = int(hc.sno)
	var sk := int(look.get("nSkinColorChoice", -1))
	picks.skin = -1
	for i in skins.size():
		if int(skins[i].index) == sk:
			picks.skin = i


# R: a random pick of everything.
func randomize_all() -> void:
	for k in ["face", "hair_style", "facial", "eye", "makeup", "jewelry", "marking", "marking_color"]:
		var n := (lists.get(k, []) as Array).size()
		picks[k] = randi() % n if n > 0 else 0
	picks.skin = randi() % skins.size() if not skins.is_empty() else -1
	if not hairs.is_empty():
		picks.hair = int(hairs[randi() % hairs.size()].id)
	show_tab(tab)
	changed.emit()


# ---- drawing ----

func show_tab(t: int) -> void:
	tab = t
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	for c in _buttons.get_children():
		_buttons.remove_child(c)
		c.queue_free()
	match t:
		0:
			_title(texts.call("FaceVariants", "Warianty twarzy"))
			_stepper("face", false)
			_title(texts.call("ColorSkinTone", "Kolory skóry"))
			var sk := []
			for i in skins.size():
				sk.append({"key": i, "color": skins[i].color, "tip": String(skins[i].label)})
			_swatches(sk, int(picks.skin), func(k): picks.skin = k)
			_title(texts.call("ColorEye", "Kolor oczu"))
			_swatches(_keyed("eye"), int(picks.eye), func(k): picks.eye = k)
		1:
			_title(texts.call("HairStyle", "Fryzura"))
			_stepper("hair_style", true)
			_title(texts.call("HairFacialTab", "Owłosienie"))
			_stepper("facial", true)
			_title(texts.call("ColorHair", "Kolor włosów"))
			var hs := []
			for h in hairs:
				hs.append({"key": int(h.id), "color": h.color, "tip": String(h.name)})
			_swatches(hs, int(picks.hair), func(k): picks.hair = k)
		2:
			_title(texts.call("AccessoriesMakeup", "Makijaż"))
			_stepper("makeup", true)
			_title(texts.call("AccessoriesJewelry", "Biżuteria"))
			_stepper("jewelry", true)
			_title(texts.call("AccessoriesMarkings", "Wzory"))
			_stepper("marking", true)
			_title(texts.call("ColorMarkings", "Kolor wzorów"))
			_swatches(_keyed("marking_color"), int(picks.marking_color), func(k): picks.marking_color = k)
		3:
			_finalize()
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if t > 0:
		_buttons.add_child(_red("◂ " + texts.call("Back", "Wróć"), func(): tab_changed.emit(tab - 1)))
	_buttons.add_child(gap)
	if t < 3:
		_buttons.add_child(_red(texts.call("TutorialAccept", "Dalej") + " ▸", func(): tab_changed.emit(tab + 1)))


func _keyed(kind: String) -> Array:
	var out := []
	var l: Array = lists.get(kind, [])
	for i in l.size():
		out.append({"key": i, "color": l[i].get("color", Color(0.5, 0.5, 0.5)), "tip": String(l[i].name)})
	return out


# ours: a layout number of the hand-built screens, by its rule's name (rules "menu.<name>")
static func _r(n: String, v: float) -> float:
	return Rules.num("menu." + n, v)
static func _ri(n: String, v: int) -> int:
	return Rules.whole("menu." + n, v)
# A number of the game's character creation dialog (record 479521).
func _rec(widget: String, field: String, fallback: float) -> float:
	return UiDialog.record_num(storage, CC_DIALOG, widget, field, fallback) if storage != null else fallback


func _font(c: Control, size: int) -> void:
	c.add_theme_font_size_override("font_size", size)
	if font != null:
		c.add_theme_font_override("font", font)


# A section's heading: a dark bar with a small mark and the title in capitals.
func _title(text: String) -> void:
	var l := Label.new()
	l.text = "❖  " + text
	l.uppercase = true
	_font(l, _ri("custom_title_font", 22))
	l.add_theme_color_override("font_color", Color(0.9, 0.87, 0.8))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.16, 0.17)
	sb.border_color = Color(0.32, 0.31, 0.3)
	sb.set_border_width_all(2)
	sb.content_margin_left = _ri("custom_title_pad_x", 18)
	sb.content_margin_top = _ri("custom_title_pad_y", 8)
	sb.content_margin_bottom = _ri("custom_title_pad_y", 8)
	l.add_theme_stylebox_override("normal", sb)
	_body.add_child(l)


# ◂ [icon] n/N name [▸]: steps through a list; `reload`: the pick shows on the hero.
func _stepper(kind: String, with_name: bool, reload := true) -> void:
	var l: Array = lists.get(kind, [])
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", _ri("custom_stepper_gap", 10))
	var mid := PanelContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.custom_minimum_size = Vector2(0, _r("custom_stepper_h", 62))
	var ms := StyleBoxFlat.new()
	ms.bg_color = Color(0.11, 0.11, 0.12)
	ms.border_color = Color(0.3, 0.3, 0.3)
	ms.set_border_width_all(2)
	mid.add_theme_stylebox_override("panel", ms)
	var inner := HBoxContainer.new()
	inner.alignment = BoxContainer.ALIGNMENT_CENTER
	inner.add_theme_constant_override("separation", _ri("custom_stepper_inner_gap", 14))
	mid.add_child(inner)
	var i := int(picks[kind])
	if with_name and not l.is_empty() and image.is_valid():
		var tex = image.call(int(l[i].icon))
		if tex != null:
			var tr := TextureRect.new()
			tr.texture = tex
			tr.custom_minimum_size = Vector2(_r("custom_stepper_icon", 48), _r("custom_stepper_icon", 48))
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			inner.add_child(tr)
	var lab := Label.new()
	lab.text = ("%d / %d" % [i + 1, l.size()]) if not with_name else ("%d/%d %s" % [i + 1, l.size(), l[i].name if not l.is_empty() else ""])
	_font(lab, _ri("custom_stepper_font", 22))
	lab.add_theme_color_override("font_color", Color(0.9, 0.82, 0.62) if not with_name else Color(0.88, 0.86, 0.82))
	inner.add_child(lab)
	var step := func(d: int) -> void:
		if l.is_empty():
			return
		picks[kind] = posmod(int(picks[kind]) + d, l.size())
		show_tab(tab)
		if reload:
			changed.emit()
	row.add_child(_arrow("◀", func(): step.call(-1)))
	row.add_child(mid)
	row.add_child(_arrow("▶", func(): step.call(1)))
	_body.add_child(row)


func _arrow(t: String, f: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(_r("custom_arrow_w", 32), _r("custom_stepper_h", 62))
	b.focus_mode = Control.FOCUS_NONE
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.2, 0.2, 0.21)
	s.border_color = Color(0.35, 0.34, 0.33)
	s.set_border_width_all(2)
	for st in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(st, s)
	b.pressed.connect(f)
	return b


# Round swatches, 7 a row; the chosen one gets a red ring.
func _swatches(items: Array, chosen: int, pick: Callable, reload := true) -> void:
	var g := GridContainer.new()
	g.columns = COLUMNS
	g.add_theme_constant_override("h_separation", _ri("custom_swatch_gap_x", 12))
	g.add_theme_constant_override("v_separation", _ri("custom_swatch_gap_y", 10))
	for it in items:
		var b := Button.new()
		b.custom_minimum_size = Vector2(SWATCH, SWATCH)
		b.tooltip_text = it.tip
		b.focus_mode = Control.FOCUS_NONE
		var sb := StyleBoxFlat.new()
		sb.bg_color = it.color
		sb.set_corner_radius_all(SWATCH / 2)
		sb.set_border_width_all(4)
		sb.border_color = Color(0.8, 0.12, 0.08) if int(it.key) == chosen else Color(0.32, 0.31, 0.3)
		for st in ["normal", "hover", "pressed", "focus"]:
			b.add_theme_stylebox_override(st, sb)
		var k: int = it.key
		b.pressed.connect(func():
			pick.call(k)
			show_tab(tab)
			if reload:
				changed.emit())
		g.add_child(b)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", _ri("custom_swatch_indent", 12))
	m.add_child(g)
	_body.add_child(m)


func _red(text: String, f: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	_font(b, _ri("custom_button_font", 26))
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.5, 0.07, 0.05)
	s.border_color = Color(0.7, 0.25, 0.2)
	s.set_border_width_all(2)
	s.content_margin_left = _ri("custom_button_pad", 20)
	s.content_margin_right = _ri("custom_button_pad", 20)
	for st in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(st, s)
	var off := s.duplicate() as StyleBoxFlat
	off.bg_color = Color(0.22, 0.08, 0.07)
	off.border_color = Color(0.35, 0.2, 0.18)
	b.add_theme_stylebox_override("disabled", off)
	b.add_theme_color_override("font_disabled_color", Color(0.5, 0.45, 0.42))
	b.pressed.connect(f)
	return b


# Finalize: where the campaign starts, the gameplay options, the hero's name and Start.
func _finalize() -> void:
	var box := PanelContainer.new()
	var bs := StyleBoxFlat.new()
	bs.bg_color = Color(0.07, 0.07, 0.08)
	bs.set_content_margin_all(Rules.whole("menu.start_panel_pad", 14))
	box.add_theme_stylebox_override("panel", bs)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(col)
	var rec := Label.new()
	rec.text = texts.call("Recommended", "Zalecane")
	rec.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_font(rec, int(_rec("RecommendedLabelText", "dwFontSize", 20)))
	col.add_child(rec)
	var camp := Label.new()
	camp.text = (texts.call("StartCampaignTitle_X2", "Rozpocznij dodatek Lord of Hatred:")).trim_suffix(":")
	camp.uppercase = true
	camp.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	camp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_font(camp, _ri("custom_campaign_font", 24))
	col.add_child(camp)
	_body.add_child(box)
	_title(texts.call("GameplayOptions", "Opcje rozgrywki"))
	for o in [["seasonal", "SeasonalCharacter", "Postać sezonowa"], ["solo", "SoloCharacter", "Wyzwanie solo"], ["hardcore", "Hardcore_NoIcon", "Hardkor"]]:
		var cb := CheckBox.new()
		cb.text = texts.call(o[1], o[2])
		cb.button_pressed = bool(picks[o[0]])
		cb.focus_mode = Control.FOCUS_NONE
		_font(cb, int(_rec("CharacterCreate_Tab_Confirm_Gameplay_Solo_CheckBox", "dwFontSize", 22)))
		var key: String = o[0]
		cb.toggled.connect(func(on): picks[key] = on)
		_body.add_child(cb)
	_title(texts.call("CharacterName", "Nazwa (wymagana)"))
	var row := HBoxContainer.new()
	name_edit = LineEdit.new()
	Caret.blink(name_edit, storage)
	name_edit.max_length = NAME_LIMIT
	name_edit.placeholder_text = GameText.plain(String(texts.call("CharacterNameLimit", "Limit znaków: {s1}")).replace("{s1}", str(NAME_LIMIT)))
	name_edit.text = String(picks.name)
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_font(name_edit, int(_rec("CharacterCreate_Tab_Confirm_CharacterName_Input", "dwFontSize", 22)))   # the record: 24
	row.add_child(name_edit)
	var start := _red(texts.call("StartGame", "Rozpocznij grę").to_upper(), func(): start_game.emit())
	start.disabled = String(picks.name) == ""
	name_edit.text_changed.connect(func(t):
		picks.name = t
		start.disabled = t.strip_edges() == "")
	row.add_child(_red("⟳", func():
		picks.name = random_name()
		name_edit.text = picks.name
		start.disabled = false))
	_body.add_child(row)
	var c := CenterContainer.new()
	c.add_child(start)
	_body.add_child(c)


# A name from the class's name lists (PlayerClassDefinition snoNamesMale / snoNamesFemale).
var name_lists := [-1, -1]


func random_name() -> String:
	var id: int = name_lists[1] if female else name_lists[0]
	if id <= 0:
		return ""
	var d: Dictionary = storage.texts(id)
	var v := d.values()
	for _k in 20:
		var n := String(v[randi() % v.size()]) if not v.is_empty() else ""
		if n != "" and n.length() <= NAME_LIMIT:
			return n
	return ""


# ---- saving (save_game.gd's "hero" part) ----
# Who the hero is: his actor (class and sex) and class record, the look as the exporter takes it
# (style(): record ids and the records' own style numbers, armour on), the name, the realm's
# flags. The panel's picks (places in its lists) are not kept: they are not stable.
func to_save() -> Dictionary:
	var st := style()
	st.armour = true
	return {"name": String(picks.name).strip_edges(), "actor": actor,
		"class_sno": int(load("res://viewer/inventory.gd").class_of_actor(storage, actor)) if storage != null else 0,
		"female": female, "style": st, "seasonal": bool(picks.seasonal), "hardcore": bool(picks.hardcore), "solo": bool(picks.solo)}


## The name and the flags of a saved hero; his look is style_of(d) (the panel does not open a
## made hero again).
func from_save(d: Dictionary) -> void:
	picks.name = String(d.get("name", picks.name))
	for k in ["seasonal", "hardcore", "solo"]:
		picks[k] = bool(d.get(k, picks[k]))


## A saved hero's look with every field the exporter reads; what the save lacks is "none" (-1),
## the default hair colour, armour on.
static func style_of(d: Dictionary) -> Dictionary:
	var st := {"face": -1, "hair": -1, "beard": -1, "jewelry": -1, "eye": -1, "makeup": -1, "marking": -1,
		"marking_color": -1, "skin": -1, "hair_color": DEFAULT_HAIR, "armour": true}
	var s = d.get("style")
	if s is Dictionary:
		for k in st:
			if s.has(k) and k != "armour":
				st[k] = int(s[k])
	return st


## The picks (places in the lists) for a saved hero's look (style_of(d)): each list's entry with
## the saved style number or record id; a look the lists do not hold keeps its pick. For the
## personalisation screen (wardrobe.gd), which opens a made hero's look again.
func picks_from_style(st: Dictionary) -> void:
	for k in [["face", "face", "style"], ["hair_style", "hair", "style"], ["facial", "beard", "style"], ["jewelry", "jewelry", "style"],
			["eye", "eye", "id"], ["makeup", "makeup", "id"], ["marking", "marking", "id"], ["marking_color", "marking_color", "id"]]:
		var l: Array = lists.get(k[0], [])
		for i in l.size():
			if int(l[i].get(k[2], -2)) == int(st.get(k[1], -1)):
				picks[k[0]] = i
				break
	if hairs.any(func(h): return int(h.id) == int(st.get("hair_color", -1))):
		picks.hair = int(st.hair_color)
	for i in skins.size():
		if int(skins[i].index) == int(st.get("skin", -1)):
			picks.skin = i
