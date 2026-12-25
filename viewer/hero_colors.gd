# S8 M11 (docs/10): the hero's skin and hair colour, as two blocks of swatches. M12: shown on the
# customization screen (menu.gd), one block per tab, round swatches as in the game's pictures.
# Skin: the player actor's arSkinColorChoices (native skin_colors / set_skin_color, our own
# reading of how a choice tints the skin). Hair: HairColorDefinition records usable by the class
# (native hair_colors / set_hair_color). A pick emits `changed`; the owner then re-exports the
# hero's GLBs, calling show_actor() first, which hands the picks to the exporter.
#   --menu-skin=<index> --menu-hair=<HairColorDefinition SNO>: start with these picks.
extends VBoxContainer

signal changed

const SWATCH := 60
const COLUMNS := 7
const DEFAULT_HAIR := 1292299  # 002DarkBrown, the exporter's default

var skin := -1            # index into the actor's choices; -1: the textures as they are
var hair := DEFAULT_HAIR  # HairColorDefinition SNO
var _actor := -1
var _skin_grid: GridContainer
var _hair_grid: GridContainer
var _cache := {}          # actor -> [skin choices, hair colours]
var _skin_title: Label
var _hair_title: Label


func _init() -> void:
	add_theme_constant_override("separation", 4)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--menu-skin="):
			skin = int(a.trim_prefix("--menu-skin="))
		elif a.begins_with("--menu-hair="):
			hair = int(a.trim_prefix("--menu-hair="))
	add_theme_constant_override("separation", 14)
	_skin_title = _title("Kolory skóry")
	_skin_grid = _grid()
	_hair_title = _title("Kolor włosów")
	_hair_grid = _grid()


# A section's heading: a dark bar with the title in capitals.
func _title(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.uppercase = true
	l.add_theme_font_size_override("font_size", 20)
	l.add_theme_color_override("font_color", Color(0.9, 0.87, 0.8))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.13, 0.14)
	sb.border_color = Color(0.3, 0.29, 0.28)
	sb.set_border_width_all(1)
	sb.content_margin_left = 40
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	l.add_theme_stylebox_override("normal", sb)
	add_child(l)
	return l


func _grid() -> GridContainer:
	var g := GridContainer.new()
	g.columns = COLUMNS
	g.add_theme_constant_override("h_separation", 20)
	g.add_theme_constant_override("v_separation", 20)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 16)
	m.add_theme_constant_override("margin_top", 8)
	m.add_child(g)
	add_child(m)
	return g


# The headings in the game's language.
func set_titles(skin_text: String, hair_text: String) -> void:
	if skin_text != "":
		_skin_title.text = skin_text
	if hair_text != "":
		_hair_title.text = hair_text


# `which`: "skin", "hair" or "" (both).
func show_only(which: String) -> void:
	_skin_title.visible = which != "hair"
	_skin_grid.get_parent().visible = which != "hair"
	_hair_title.visible = which != "skin"
	_hair_grid.get_parent().visible = which != "skin"


# Main thread, before the hero's GLBs are exported: fills the rows for `actor` and sets the
# exporter's skin and hair colour. A pick the new actor does not offer falls back to the default.
func show_actor(storage, actor: int) -> void:
	if not _cache.has(actor):
		_cache[actor] = [storage.skin_colors(actor), storage.hair_colors(actor)]
	var skins: Array = _cache[actor][0]
	var hairs: Array = _cache[actor][1]
	if skin >= skins.size():
		skin = -1
	var offered := func(id: int) -> bool: return hairs.any(func(h): return int(h.id) == id)
	if not hairs.is_empty() and not offered.call(hair):
		hair = DEFAULT_HAIR if offered.call(DEFAULT_HAIR) else int(hairs[0].id)
	if actor != _actor:
		_actor = actor
		_fill(_skin_grid, skins, func(c): return int(c.index), func(c): return String(c.label).strip_edges())
		_fill(_hair_grid, hairs, func(h): return int(h.id), func(h): return String(h.name))
	_mark()
	storage.set_skin_color(actor, skin)
	storage.set_hair_color(hair)


func _fill(grid: GridContainer, items: Array, key: Callable, tip: Callable) -> void:
	for c in grid.get_children():
		c.queue_free()
	for it in items:
		var b := Button.new()
		b.custom_minimum_size = Vector2(SWATCH, SWATCH)
		b.tooltip_text = tip.call(it)
		b.focus_mode = Control.FOCUS_NONE
		b.set_meta("key", key.call(it))
		b.set_meta("color", it.color)
		var k: int = key.call(it)
		b.pressed.connect(func(): _pick(grid, k))
		grid.add_child(b)


func _pick(grid: GridContainer, k: int) -> void:
	if grid == _skin_grid:
		skin = -1 if skin == k else k  # a second click goes back to the textures as they are
	else:
		hair = k
	_mark()
	changed.emit()


# Round swatches; the chosen one gets a red ring, as in the game's pictures.
func _mark() -> void:
	for pair in [[_skin_grid, skin], [_hair_grid, hair]]:
		for b: Button in (pair[0] as GridContainer).get_children():
			if b.is_queued_for_deletion():
				continue
			var on: bool = int(b.get_meta("key")) == int(pair[1])
			var sb := StyleBoxFlat.new()
			sb.bg_color = b.get_meta("color")
			sb.set_border_width_all(4)
			sb.set_corner_radius_all(SWATCH / 2)
			sb.border_color = Color(0.8, 0.12, 0.08) if on else Color(0.32, 0.31, 0.3)
			for st in ["normal", "hover", "pressed", "focus"]:
				b.add_theme_stylebox_override(st, sb)
