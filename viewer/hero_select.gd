# S8 M12 (docs/10): the character select screen, as in the game's pictures: the top bar (Graj,
# Sklep, Gra), on the left the logo, "Stwórz nową postać", the slots used and the hero list; the
# chosen hero's name and details at the bottom middle, Graj at the bottom right, the legend.
# The game keeps heroes on its servers; ours are our own, kept in user://heroes.json (made by the
# customization's Start). Drawn in 1920 x 1200 design pixels; the owner scales it.
extends Control

signal create
signal play(i: int)
signal chosen(i: int)
signal delete(i: int)

static var save_path := "user://heroes.json"  # --menu-heroes=<file> for pictures
const GameText = preload("res://viewer/game_text.gd")
const Rules = preload("res://viewer/rules.gd")
const UiDialog = preload("res://viewer/ui_dialog.gd")
const SELECT_DIALOG := 477785   # the game's character select (FrontEnd): the fonts of its texts are read from it
# ours (rules menu.hero_slots, menu.color_red, menu.color_gold)
static var SLOTS: int:
	get: return Rules.whole("menu.hero_slots", 16)
static var RED: Color:
	get: return Color(Rules.text("menu.color_red", "9e140f"))
static var GOLD: Color:
	get: return Color(Rules.text("menu.color_gold", "dba863"))

var heroes: Array = []         # [{name, class, female, actor, style, seasonal, hardcore, solo, level}]
var current := 0
var texts: Callable            # (list, label, fallback) -> the game's text
var class_name_of: Callable    # (class, female) -> the class's name for the gender
var font: Font = null
var logo: Texture2D = null
var _list: VBoxContainer
var _slots: Label
var _details: VBoxContainer
var _play: Button
var _menu: Control
var _left: Control
var _logo_rect: TextureRect
var _legend: HBoxContainer
var _empty: Label
var _built := false


static func load_heroes() -> Array:
	if not FileAccess.file_exists(save_path):
		return []
	var v = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	return v if v is Array else []


static func save_heroes(list: Array) -> void:
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(list, " "))


# ours: a layout number of the hand-built screens, by its rule's name (rules "menu.<name>")
static func _r(n: String, v: float) -> float:
	return Rules.num("menu." + n, v)
static func _ri(n: String, v: int) -> int:
	return Rules.whole("menu." + n, v)
# A number of the game's character select dialog (record 477785), e.g. CharacterName.dwFontSize.
static func _rec(widget: String, field: String, fallback: float) -> float:
	var loop = Engine.get_main_loop()
	var g = (loop as SceneTree).root.get_node_or_null("Game") if loop is SceneTree else null
	return UiDialog.record_num(g.storage, SELECT_DIALOG, widget, field, fallback) if g != null and bool(g.get("is_open")) else fallback


func _t(list: int, label: String, fallback: String) -> String:
	return texts.call(list, label, fallback) if texts.is_valid() else fallback


func _f(c: Control, size: int) -> void:
	c.add_theme_font_size_override("font_size", size)
	if c is Label:
		c.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		c.add_theme_constant_override("outline_size", _ri("select_outline", 8))
	if font != null:
		c.add_theme_font_override("font", font)


func _box(bg: Color, border: Color, w := 2) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(w)
	return s


func build() -> void:
	if _built:
		return
	_built = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = UiDialog.DESIGN
	# the top bar
	var top := Panel.new()
	top.name = "Top"
	top.add_theme_stylebox_override("panel", _box(Color(0.07, 0.065, 0.065, 0.97), Color(0.25, 0.22, 0.2), 0))
	top.size = Vector2(UiDialog.DESIGN.x, _r("select_top_h", 66))
	add_child(top)
	var nav := HBoxContainer.new()
	nav.name = "Nav"
	nav.add_theme_constant_override("separation", _ri("select_nav_gap", 36))
	top.add_child(nav)
	for n in [["NavCharacterSelect", "Graj", true], ["NavShop", "Sklep", false], ["NavGame", "Gra", false]]:
		var b := Button.new()
		b.text = _t(477790, n[0], n[1]).to_upper()
		b.focus_mode = Control.FOCUS_NONE
		_f(b, _ri("select_nav_font", 24))
		var on := _box(RED, Color(0.8, 0.3, 0.25))
		on.content_margin_left = _ri("select_nav_pad", 14)
		on.content_margin_right = _ri("select_nav_pad", 14)
		var off := _box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0)
		off.content_margin_left = _ri("select_nav_pad", 14)
		off.content_margin_right = _ri("select_nav_pad", 14)
		for st in ["normal", "hover", "pressed", "focus", "disabled"]:
			b.add_theme_stylebox_override(st, on if n[2] else off)
		b.add_theme_color_override("font_color", Color(0.96, 0.92, 0.85) if n[2] else Color(0.78, 0.74, 0.68))
		b.add_theme_color_override("font_disabled_color", Color(0.55, 0.52, 0.48))
		b.disabled = n[0] == "NavShop"   # no store here
		if n[0] == "NavGame":
			b.pressed.connect(func(): _menu.visible = true)
		nav.add_child(b)
	# the left panel
	_left = PanelContainer.new()
	_left.add_theme_stylebox_override("panel", _box(Color(0.08, 0.075, 0.075, 0.94), Color(0.3, 0.27, 0.25), 3))
	_left.position = Vector2(_r("select_list_x", 64), _r("select_list_y", 250))
	_left.custom_minimum_size = Vector2(_r("select_list_w", 460), 0)
	add_child(_left)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", _ri("select_col_gap", 14))
	_left.add_child(col)
	_logo_rect = TextureRect.new()
	_logo_rect.custom_minimum_size = Vector2(_r("select_logo_w", 440), _r("select_logo_h", 230))
	_logo_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	col.add_child(_logo_rect)
	var mk := Button.new()
	mk.text = _t(477790, "CreateNewCharacter", "Stwórz nową postać").to_upper()
	mk.focus_mode = Control.FOCUS_NONE
	mk.custom_minimum_size = Vector2(0, _r("select_create_h", 70))
	_f(mk, _ri("select_create_font", 26))
	for st in ["normal", "hover", "pressed", "focus"]:
		mk.add_theme_stylebox_override(st, _box(Color(0.66, 0.07, 0.06), Color(0.85, 0.3, 0.25), 3))
	mk.pressed.connect(func(): create.emit())
	col.add_child(mk)
	_slots = Label.new()
	_slots.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_slots.uppercase = true
	_f(_slots, _ri("select_slots_font", 20))
	_slots.add_theme_color_override("font_color", Color(0.75, 0.72, 0.68))
	col.add_child(_slots)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, _r("select_scroll_h", 260))
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", _ri("select_row_gap", 6))
	scroll.add_child(_list)
	# the chosen hero, bottom middle
	_details = VBoxContainer.new()
	_details.alignment = BoxContainer.ALIGNMENT_CENTER
	_details.add_theme_constant_override("separation", _ri("select_row_gap", 6))
	_details.custom_minimum_size = Vector2(_r("select_details_w", 1100), 0)
	_details.position = Vector2(_r("select_details_x", 510), _r("select_details_y", 800))
	add_child(_details)
	_empty = Label.new()
	_empty.text = _t(477790, "NoCharactersCreated", "Aby zagrać, stwórz postać.").strip_edges()
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.position = Vector2(_r("select_empty_x", 560), _r("select_empty_y", 860))
	_empty.size = Vector2(_r("select_empty_w", 800), _r("select_empty_h", 40))
	_f(_empty, _ri("select_empty_font", 30))
	_empty.add_theme_color_override("font_color", Color(0.85, 0.82, 0.76))
	add_child(_empty)
	# Graj, bottom right
	_play = Button.new()
	_play.text = _t(477790, "StartGame", "Graj").to_upper()
	_play.focus_mode = Control.FOCUS_NONE
	_play.position = Vector2(UiDialog.DESIGN.x - _r("select_play_right", 424), _r("select_play_y", 882))
	_play.size = Vector2(_r("select_play_w", 364), _r("select_play_h", 88))
	_f(_play, int(_rec("StartGame_Button", "dwFontSize", 38)))   # the record: 36
	for st in ["normal", "hover", "pressed", "focus"]:
		_play.add_theme_stylebox_override(st, _box(Color(0.66, 0.07, 0.06), Color(0.55, 0.45, 0.42), 4))
	_play.add_theme_stylebox_override("disabled", _box(Color(0.25, 0.08, 0.07), Color(0.35, 0.3, 0.28), 4))
	_play.pressed.connect(func(): play.emit(current))
	add_child(_play)
	# the legend
	var bar := Panel.new()
	bar.add_theme_stylebox_override("panel", _box(Color(0.07, 0.065, 0.065, 0.97), Color(0.25, 0.22, 0.2), 0))
	bar.position = Vector2(0, UiDialog.DESIGN.y - _r("select_bar_h", 60))
	bar.size = Vector2(UiDialog.DESIGN.x, _r("select_bar_h", 60))
	add_child(bar)
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	bar.add_child(c)
	_legend = HBoxContainer.new()
	_legend.add_theme_constant_override("separation", _ri("select_legend_gap", 10))
	c.add_child(_legend)
	for it in [["D", _t(477790, "DeleteCharacter", "Usuń postać")], ["S", _t(477790, "SkipCampaign", "Zmień status kampanii")],
			["C", "Zmień poziom trudności"]]:
		var k := Label.new()
		k.text = it[0]
		var ks := _box(Color(0.2, 0.2, 0.2), Color(0.35, 0.35, 0.35), 1)
		ks.content_margin_left = _ri("select_key_pad", 6)
		ks.content_margin_right = _ri("select_key_pad", 6)
		k.add_theme_stylebox_override("normal", ks)
		_f(k, _ri("select_key_font", 18))
		_legend.add_child(k)
		var l := Label.new()
		l.text = it[1] + "      "
		_f(l, _ri("select_legend_font", 24))
		l.add_theme_color_override("font_color", Color(0.85, 0.82, 0.76))
		_legend.add_child(l)
	_build_menu()


# Gra: the game menu (Wróć do gry, Opcje, Wyjdź z Diablo IV, Autorzy), as in the game's pictures.
func _build_menu() -> void:
	_menu = ColorRect.new()
	(_menu as ColorRect).color = Color(0, 0, 0, 0.7)
	_menu.size = UiDialog.DESIGN
	_menu.visible = false
	add_child(_menu)
	var p := PanelContainer.new()
	var ps := _box(Color(0.12, 0.115, 0.115), Color(0.35, 0.32, 0.3), 4)
	ps.set_content_margin_all(Rules.whole("menu.game_panel_pad", 40))
	p.add_theme_stylebox_override("panel", ps)
	p.position = Vector2(_r("select_menu_x", 740), _r("select_menu_y", 110))
	p.custom_minimum_size = Vector2(_r("select_menu_w", 440), _r("select_menu_h", 860))
	_menu.add_child(p)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", _ri("select_col_gap", 14))
	p.add_child(col)
	var lg := TextureRect.new()
	lg.name = "Logo"
	lg.custom_minimum_size = Vector2(_r("select_menu_logo_w", 360), _r("select_menu_logo_h", 300))
	lg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	lg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	col.add_child(lg)
	for b in [["Wróć do gry", func(): _menu.visible = false, false], ["Opcje", null, true],
			["Wyjdź z Diablo IV", func(): get_tree().quit(), false]]:
		var btn := Button.new()
		btn.text = String(b[0]).to_upper()
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(0, _r("select_menu_button_h", 58))
		btn.disabled = b[2]
		_f(btn, _ri("select_menu_button_font", 22))
		for st in ["normal", "hover", "pressed", "focus", "disabled"]:
			btn.add_theme_stylebox_override(st, _box(Color(0.2, 0.19, 0.19), Color(0.45, 0.42, 0.4), 2))
		btn.add_theme_color_override("font_disabled_color", Color(0.5, 0.48, 0.45))
		if b[1] != null:
			btn.pressed.connect(b[1])
		col.add_child(btn)


# The design is 1200 high and `w` wide: the bars span it, Graj keeps to the right, the middle
# parts to the middle.
func layout(w: float) -> void:
	build()
	size = Vector2(w, UiDialog.DESIGN.y)
	var top: Control = get_node("Top")
	top.size = Vector2(w, _r("select_top_h", 66))
	var nav: Control = top.get_node("Nav")
	nav.size = nav.get_combined_minimum_size()
	nav.position = Vector2((w - nav.size.x) / 2, _r("select_nav_top", 12))
	_play.position = Vector2(w - _r("select_play_right", 424), _r("select_play_y", 882))
	_legend.get_parent().get_parent().size = Vector2(w, _r("select_bar_h", 60))
	_details.position = Vector2((w - _r("select_details_w", 1100)) / 2, _r("select_details_y", 800))
	_details.size = Vector2(_r("select_details_w", 1100), 0)
	_empty.position = Vector2((w - _r("select_empty_w", 800)) / 2, _r("select_empty_y", 860))
	_menu.size = Vector2(w, UiDialog.DESIGN.y)
	(_menu.get_child(0) as Control).position = Vector2((w - 440) / 2, 110)


# Fills the list and the chosen hero's details.
func refresh() -> void:
	build()
	_logo_rect.texture = logo
	(_menu.find_child("Logo", true, false) as TextureRect).texture = logo
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	_slots.text = "—  " + GameText.plain(_t(477790, "CharacterListSlots", "Wykorzystane miejsca: {s1}/{s2}"), {"values": {"s1": str(heroes.size()), "s2": str(SLOTS)}}) + "  —"
	current = clampi(current, 0, max(heroes.size() - 1, 0))
	for i in heroes.size():
		var h: Dictionary = heroes[i]
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(_r("select_row_w", 420), _r("select_row_h", 84))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.text = "  %d   %s\n        %s" % [int(h.get("level", 1)), String(h.name), _realm(h)]
		_f(b, _ri("select_row_font", 22))
		var on := _box(Color(0.6, 0.06, 0.05), Color(0.85, 0.3, 0.25), 3)
		var off := _box(Color(0.15, 0.145, 0.145), Color(0.35, 0.33, 0.31), 3)
		for st in ["normal", "hover", "pressed", "focus"]:
			b.add_theme_stylebox_override(st, on if i == current else off)
		var k := i
		b.pressed.connect(func():
			current = k
			refresh()
			chosen.emit(k))
		_list.add_child(b)
	for c in _details.get_children():
		_details.remove_child(c)
		c.queue_free()
	_empty.visible = heroes.is_empty()
	_play.disabled = heroes.is_empty()
	if heroes.is_empty():
		return
	var h: Dictionary = heroes[current]
	var nm := Label.new()
	nm.text = String(h.name).to_upper()
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.custom_minimum_size = Vector2(_r("select_details_w", 1100), 0)
	_f(nm, int(_rec("CharacterName", "dwFontSize", 44)))   # the record: 40
	nm.add_theme_color_override("font_color", Color(0.95, 0.92, 0.86))
	_details.add_child(nm)
	var line := ColorRect.new()
	line.color = Color(0.45, 0.42, 0.4)
	line.custom_minimum_size = Vector2(_r("select_line_w", 390), _r("select_line_h", 2))
	line.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_details.add_child(line)
	for t in ["%s   |   %s" % [_realm(h), _t(479540, "CampaignTitle_X2", "Lord of Hatred")],
			"%s   |   %s   |   %s" % [class_name_of.call(int(h["class"]), bool(h.female)), GameText.plain(_t(477790, "Level", "Poziom {s1}"), {"values": {"s1": str(int(h.get("level", 1)))}}),
				_t(479540, "DifficultyNormal", "Normalny")]]:
		var l := Label.new()
		l.text = t
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.custom_minimum_size = Vector2(_r("select_details_w", 1100), 0)
		# the record: the realm line 28 (EternalRealmLabel), the class and level line 24 (CharacterClass)
		_f(l, int(_rec("EternalRealmLabel" if t.begins_with(_realm(h)) else "CharacterClass", "dwFontSize", 28)))
		l.add_theme_color_override("font_color", Color(0.85, 0.82, 0.76))
		_details.add_child(l)


func _realm(h: Dictionary) -> String:
	var hc := bool(h.get("hardcore", false))
	if bool(h.get("seasonal", false)):
		return _t(477790, "SeasonalHardcore" if hc else "Seasonal", "Postać sezonowa")
	return _t(477790, "Hardcore" if hc else "Eternal", "Wieczność")


static func _plain(t: String) -> String:
	return GameText.plain(t, {"keep_slots": true})


func _unhandled_key_input(e: InputEvent) -> void:
	if not visible or not e.is_pressed():
		return
	var k := (e as InputEventKey).keycode
	if k == KEY_ESCAPE:
		_menu.visible = not _menu.visible
		get_viewport().set_input_as_handled()
	elif k == KEY_D and not heroes.is_empty() and not _menu.visible:
		delete.emit(current)
		get_viewport().set_input_as_handled()
