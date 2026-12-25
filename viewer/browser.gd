# DevTools data browser: the game's files (CoreTOC groups and records), string lists in every
# locale, textures (with their atlas pieces), the world map backgrounds and the challenges, each
# with an export. Exports go to --export-dir=<dir>, else user://export (the path is shown).
#
# For checks: --tab=files|texts|textures|map|challenges, --select=<sno> (or a map name on the map
# tab), --export (export the selection), --shot=<png> (a picture after loading, then quit).
extends Control

const TEXT_GROUP := 42
const TEXTURE_GROUP := 44
const CHALLENGE_GROUP := 114
const LOCALES := ["plpl", "enus", "dede", "eses", "esmx", "frfr", "itit", "jajp", "kokr", "ptbr", "ruru", "trtr", "zhcn", "zhtw"]
const TABS := ["files", "texts", "textures", "map", "challenges", "catalog", "bulk"]
# The catalog tab: groups listed with their texts (name, description) in the chosen locale.
const CATALOG := [["Moce", 29], ["Aspekty", 128], ["Afiksy", 104], ["Przedmioty", 73], ["Typy przedmiotów", 98],
	["Questy", 31], ["Łańcuchy questów", 96], ["Aktorzy", 1], ["Rodziny potworów", 82], ["Afiksy potworów", 107],
	["Receptury", 49], ["Osiągnięcia", 99], ["Tytuły gracza", 120], ["Węzły Paragonu", 106], ["Tablice Paragonu", 108],
	["Glify Paragonu", 111], ["Emotki", 118], ["Sezony", 137], ["Zestawy umiejętności", 39],
	["Sklep: produkty", 110], ["Barwniki", 122], ["Emblematy", 121], ["Znamiona", 115], ["Kolory znamion", 133],
	["Makijaż", 132], ["Biżuteria", 119], ["Kolory oczu", 131], ["Kolory włosów", 134], ["Fryzury", 138],
	["Zarost", 139], ["Twarze", 140], ["Profile wierzchowców", 143]]
const CATALOG_TEXTS := 3000  # entries whose texts are read at once (the filter narrows the rest)
const LIST_LIMIT := 5000
const MAP_LEVELS := [[4, "32 px"], [3, "64 px"], [2, "128 px"], [1, "256 px"]]

var export_dir := "user://export"
var status: Label
var tabs: TabContainer
var auto_tab := ""
var auto_select := ""
var auto_export := false
var shot_path := ""
var bulk_auto := ""  # --bulk=<group>[:<filter>]: export matching models headlessly

# files
var groups := {}  # group -> count
var group_pick: OptionButton
var file_filter: LineEdit
var file_list: ItemList
var file_text: TextEdit
var file_entries := []
var group_types := {}  # group -> record type name, filled as groups are opened

# texts
var text_entries := []
var text_filter: LineEdit
var text_list: ItemList
var text_search: LineEdit
var text_tree: Tree
var locale_pick: OptionButton
var text_current := {}  # label -> text
var text_sno := 0

# textures
var tex_entries := []
var tex_filter: LineEdit
var tex_list: ItemList
var tex_view: TextureRect
var tex_info: Label
var tex_level: SpinBox
var tex_image: Image = null
var tex_frames := []
var tex_sno := 0
var tex_format := ""
var tex_channel: OptionButton
var tex_rebuild_z: CheckBox

# map
var map_names := {}  # map name -> {Vector2i: sno}
var map_pick: OptionButton
var map_level: OptionButton
var map_canvas: Control
var map_layer: Control
var map_tiles := {}  # Vector2i -> Image
var map_cells := Vector2i.ZERO
var map_tile_px := 32
var map_loading := false
var _drag := false

# challenges
var ch_entries := []
var ch_list: ItemList
var ch_tree: Tree

# catalog
var cat_pick: OptionButton
var cat_filter: LineEdit
var cat_tree: Tree
var cat_text: TextEdit
var cat_entries := []
var cat_rows := []  # [id, sno name, name, description] of the listed entries
var _cat_job := 0


func _ready() -> void:
	_build_ui()
	for a in OS.get_cmdline_user_args() + Game.extra_args:
		if a.begins_with("--export-dir="):
			export_dir = a.trim_prefix("--export-dir=")
		elif a.begins_with("--tab="):
			auto_tab = a.trim_prefix("--tab=")
		elif a.begins_with("--select="):
			auto_select = a.trim_prefix("--select=")
		elif a == "--export":
			auto_export = true
		elif a.begins_with("--shot="):
			shot_path = a.trim_prefix("--shot=")
		elif a.begins_with("--bulk="):
			bulk_auto = a.trim_prefix("--bulk=")
	if auto_tab in TABS:
		tabs.current_tab = TABS.find(auto_tab)
	if Game.native_missing():
		status.text = "The native module is not built: run setup.ps1 (or build native/ with CMake)."
		return
	Game.opened.connect(_on_opened)
	if Game.is_open:
		_on_opened(true, "")
	elif Game.game_dir != "":
		Game.open(Game.game_dir)
	else:
		status.text = "No game folder (--game= or SW_GAME_DIR)."


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	var top := HBoxContainer.new()
	root.add_child(top)
	var back := Button.new()
	back.text = "Menu"
	back.pressed.connect(func(): get_tree().change_scene_to_file("res://viewer/menu.tscn"))
	top.add_child(back)
	status = Label.new()
	status.text = "Opening the game..."
	status.clip_text = true
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(status)
	var open_dir := Button.new()
	open_dir.text = "Folder eksportu"
	open_dir.pressed.connect(func():
		DirAccess.make_dir_recursive_absolute(_export_abs())
		OS.shell_open(_export_abs()))
	top.add_child(open_dir)
	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(tabs)
	_build_files()
	_build_texts()
	_build_textures()
	_build_map()
	_build_challenges()
	_build_catalog()
	_build_bulk()
	for i in TABS.size():
		tabs.set_tab_title(i, ["Pliki", "Teksty", "Tekstury", "Mapa świata", "Wyzwania", "Katalog", "Eksport zbiorczy"][i])


func _pane(title: String) -> Array:
	var h := HSplitContainer.new()
	h.name = title
	tabs.add_child(h)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 360
	h.add_child(left)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(right)
	return [left, right]


func _button(parent: Control, text: String, f: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(f)
	parent.add_child(b)
	return b


func _list(parent: Control) -> ItemList:
	var l := ItemList.new()
	l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(l)
	return l


func _filter(parent: Control, hint: String, f: Callable) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = hint
	e.text_changed.connect(func(_t): f.call())
	parent.add_child(e)
	return e


# --- files -------------------------------------------------------------------------------

func _build_files() -> void:
	var p := _pane("files")
	group_pick = OptionButton.new()
	group_pick.item_selected.connect(func(i): _open_group(group_pick.get_item_id(i)))
	p[0].add_child(group_pick)
	file_filter = _filter(p[0], "Filtr nazw (np. 2DUI*)", _fill_files)
	file_list = _list(p[0])
	file_list.item_selected.connect(func(i): _show_record(int(file_list.get_item_metadata(i))))
	var bar := HBoxContainer.new()
	p[1].add_child(bar)
	_button(bar, "Eksport rekordu (JSON)", func(): _export_record(_selected(file_list)))
	_button(bar, "Eksport listy (JSON)", _export_file_list)
	file_text = TextEdit.new()
	file_text.editable = false
	file_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	p[1].add_child(file_text)


func _fill_groups() -> void:
	group_pick.clear()
	var keys := groups.keys()
	keys.sort()
	for g in keys:
		group_pick.add_item("Grupa %d (%d)" % [g, groups[g]], int(g))


func _open_group(g: int) -> void:
	Game.run(func():
		var e: Array = Game.storage.toc_entries(g)
		e.sort_custom(_by_name)
		var type := ""
		for x in e.slice(0, 4):
			var j = JSON.parse_string(Game.storage.record_json(int(x.id)))
			if j is Dictionary and j.has("__type"):
				type = j.__type
				break
		return [e, type],
		func(r):
			file_entries = r[0]
			group_types[g] = r[1]
			var i := group_pick.get_item_index(g)
			if i >= 0 and r[1] != "":
				group_pick.set_item_text(i, "Grupa %d %s (%d)" % [g, r[1], groups.get(g, 0)])
			_fill_files())


func _matches(name: String, f: String) -> bool:
	if f == "":
		return true
	if f.contains("*") or f.contains("?"):
		return name.matchn(f)
	return name.findn(f) >= 0


func _fill_files() -> void:
	_fill_list(file_list, file_entries, file_filter.text)


func _fill_list(l: ItemList, entries: Array, f: String) -> void:
	l.clear()
	var n := 0
	for e in entries:
		if not _matches(String(e.name), f):
			continue
		if n >= LIST_LIMIT:
			l.add_item("… (zawęź filtr)")
			l.set_item_disabled(l.item_count - 1, true)
			break
		l.add_item("%s  [%d]" % [String(e.name).strip_edges() if String(e.name).strip_edges() != "" else "(bez nazwy)", e.id])
		l.set_item_metadata(l.item_count - 1, int(e.id))
		n += 1


## Names first, then the unnamed (empty or blank: listed, shipped without a name).
static func _by_name(a, b) -> bool:
	var na := String(a.name).strip_edges()
	var nb := String(b.name).strip_edges()
	if (na == "") != (nb == ""):
		return nb == ""
	return na < nb


func _filtered(entries: Array, f: String) -> Array:
	return entries.filter(func(e): return _matches(String(e.name), f))


func _selected(l: ItemList) -> int:
	var s := l.get_selected_items()
	return int(l.get_item_metadata(s[0])) if not s.is_empty() else 0


func _show_record(id: int) -> void:
	var j: String = Game.storage.record_json(id)
	file_text.text = j if j != "" else Game.storage.get_error()
	var info: Dictionary = Game.storage.sno_info(id)
	status.text = "SNO %d %s, grupa %s" % [id, info.get("name", ""), info.get("group", "?")]


func _export_record(id: int) -> void:
	if id == 0:
		return
	var info: Dictionary = Game.storage.sno_info(id)
	var path := _out("records/%s_%d.json" % [String(info.get("name", "")).validate_filename(), id])
	_save_text(path, Game.storage.record_json(id))
	status.text = "Zapisano " + path


func _export_file_list() -> void:
	var list := _filtered(file_entries, file_filter.text)
	if list.is_empty():
		return
	var g := group_pick.get_selected_id()
	var dir := _out("records/group_%d" % g)
	Game.run(func():
		var n := 0
		for e in list:
			var j: String = Game.storage.record_json(int(e.id))
			if j != "":
				_save_text(dir.path_join("%s_%d.json" % [String(e.name).validate_filename(), e.id]), j)
				n += 1
		return n,
		func(n): status.text = "Zapisano %d rekordów w %s" % [n, dir])


# --- texts -------------------------------------------------------------------------------

func _build_texts() -> void:
	var p := _pane("texts")
	locale_pick = OptionButton.new()
	for l in LOCALES:
		locale_pick.add_item(l)
	locale_pick.item_selected.connect(func(i):
		Game.locale = LOCALES[i]
		Game.storage.set_locale(Game.locale)
		if text_sno != 0:
			_show_texts(text_sno))
	p[0].add_child(locale_pick)
	text_filter = _filter(p[0], "Filtr list tekstów", func(): _fill_list(text_list, text_entries, text_filter.text))
	text_list = _list(p[0])
	text_list.item_selected.connect(func(i): _show_texts(int(text_list.get_item_metadata(i))))
	var bar := HBoxContainer.new()
	p[1].add_child(bar)
	text_search = _filter(bar, "Szukaj w etykietach i tekstach", _fill_text_tree)
	text_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(bar, "Eksport listy (TSV)", _export_texts)
	_button(bar, "Eksport wszystkich (TSV)", _export_all_texts)
	text_tree = Tree.new()
	text_tree.columns = 2
	text_tree.hide_root = true
	text_tree.column_titles_visible = true
	text_tree.set_column_title(0, "Etykieta")
	text_tree.set_column_title(1, "Tekst")
	text_tree.set_column_expand_ratio(1, 3)
	text_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	p[1].add_child(text_tree)


func _show_texts(id: int) -> void:
	text_sno = id
	text_current = Game.storage.texts(id)
	_fill_text_tree()
	status.text = "Lista %d: %d tekstów (%s)" % [id, text_current.size(), Game.locale]


func _fill_text_tree() -> void:
	text_tree.clear()
	var root := text_tree.create_item()
	var f := text_search.text
	for k in text_current:
		var v := String(text_current[k])
		if f != "" and String(k).findn(f) < 0 and v.findn(f) < 0:
			continue
		var it := text_tree.create_item(root)
		it.set_text(0, String(k))
		it.set_text(1, v)


func _tsv(id: int, name: String, d: Dictionary) -> String:
	var out := ""
	for k in d:
		out += "%d\t%s\t%s\t%s\n" % [id, name, k, String(d[k]).replace("\t", " ").replace("\n", "\\n")]
	return out


func _export_texts() -> void:
	if text_sno == 0:
		return
	var info: Dictionary = Game.storage.sno_info(text_sno)
	var path := _out("texts/%s/%s.tsv" % [Game.locale, String(info.get("name", text_sno)).validate_filename()])
	_save_text(path, "sno\tlist\tlabel\ttext\n" + _tsv(text_sno, String(info.get("name", "")), text_current))
	status.text = "Zapisano " + path


func _export_all_texts() -> void:
	var list := text_entries.duplicate()
	var path := _out("texts/all_%s.tsv" % Game.locale)
	status.text = "Zapisuję %d list tekstów..." % list.size()
	Game.run(func():
		var out := "sno\tlist\tlabel\ttext\n"
		var n := 0
		for e in list:
			var d: Dictionary = Game.storage.texts(int(e.id))
			n += d.size()
			out += _tsv(int(e.id), String(e.name), d)
		_save_text(path, out)
		return n,
		func(n): status.text = "Zapisano %d tekstów w %s" % [n, path])


# --- textures ----------------------------------------------------------------------------

func _build_textures() -> void:
	var p := _pane("textures")
	tex_filter = _filter(p[0], "Filtr nazw (np. 2DUI*)", func(): _fill_list(tex_list, tex_entries, tex_filter.text))
	tex_list = _list(p[0])
	tex_list.item_selected.connect(func(i): _show_texture(int(tex_list.get_item_metadata(i))))
	var bar := HBoxContainer.new()
	p[1].add_child(bar)
	var lv := Label.new()
	lv.text = "Poziom mip"
	bar.add_child(lv)
	tex_level = SpinBox.new()
	tex_level.max_value = 12
	tex_level.value_changed.connect(func(_v):
		if tex_sno != 0:
			_show_texture(tex_sno))
	bar.add_child(tex_level)
	tex_channel = OptionButton.new()
	for c in ["RGBA", "RGB", "R", "G", "B", "A"]:
		tex_channel.add_item(c)
	tex_channel.item_selected.connect(func(_i): _update_tex_view())
	bar.add_child(tex_channel)
	tex_rebuild_z = CheckBox.new()
	tex_rebuild_z.text = "BC5: odtwórz Z"
	tex_rebuild_z.tooltip_text = "Mapy normalnych BC5 mają tylko X i Y; Z = sqrt(1 - X² - Y²). Tylko dla tekstur *normal*."
	tex_rebuild_z.button_pressed = true
	tex_rebuild_z.toggled.connect(func(_b): _update_tex_view())
	bar.add_child(tex_rebuild_z)
	_button(bar, "Eksport PNG", _export_texture)
	_button(bar, "Eksport kawałków atlasu", _export_frames)
	_button(bar, "Eksport listy (PNG)", _export_texture_list)
	tex_info = Label.new()
	p[1].add_child(tex_info)
	var bg := ColorRect.new()
	bg.color = Color(0.12, 0.12, 0.14)
	bg.size_flags_vertical = Control.SIZE_EXPAND_FILL
	p[1].add_child(bg)
	tex_view = TextureRect.new()
	tex_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	tex_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	bg.add_child(tex_view)


func _texture(id: int, level: int) -> Array:
	var d: Dictionary = Game.storage.texture_image(id, level, false)
	if d.is_empty():
		return [null, d, Game.storage.get_error()]
	return [Image.create_from_data(int(d.width), int(d.height), false, Image.FORMAT_RGBA8, d.rgba), d, ""]


func _show_texture(id: int) -> void:
	tex_sno = id
	var r := _texture(id, int(tex_level.value))
	tex_image = r[0]
	if tex_image == null:
		tex_view.texture = null
		tex_info.text = "Tekstura %d: %s" % [id, r[2]]
		return
	var d: Dictionary = r[1]
	tex_frames = d.get("frames", [])
	tex_format = String(d.format)
	_update_tex_view()
	tex_info.text = "Tekstura %d: %s, pełny rozmiar %dx%d, pokazany poziom %d (%dx%d), kawałków atlasu: %d" % [
		id, d.format, d.full_width, d.full_height, d.level, d.width, d.height, tex_frames.size()]


## The texture as exported: a BC5 normal map (by its format and name) gets its Z back.
func _tex_out(img: Image, format: String, name: String) -> Image:
	if not (tex_rebuild_z.button_pressed and format == "BC5" and name.to_lower().contains("normal")):
		return img
	var o := img.duplicate() as Image
	for y in o.get_height():
		for x in o.get_width():
			var c := o.get_pixel(x, y)
			var nx := c.r * 2.0 - 1.0
			var ny := c.g * 2.0 - 1.0
			c.b = sqrt(maxf(0.0, 1.0 - nx * nx - ny * ny)) * 0.5 + 0.5
			c.a = 1.0
			o.set_pixel(x, y, c)
	return o


func _update_tex_view() -> void:
	if tex_image == null:
		return
	var img := _tex_out(tex_image, tex_format, _tex_name(tex_sno))
	var ch := tex_channel.selected
	if ch > 0:
		img = img.duplicate() as Image
		for y in img.get_height():
			for x in img.get_width():
				var c := img.get_pixel(x, y)
				var v: float = [0.0, c.r, c.g, c.b, c.a][ch - 1] if ch > 1 else 0.0
				img.set_pixel(x, y, Color(c.r, c.g, c.b, 1.0) if ch == 1 else Color(v, v, v, 1.0))
	tex_view.texture = ImageTexture.create_from_image(img)


func _tex_name(id: int) -> String:
	return String(Game.storage.sno_info(id).get("name", str(id))).validate_filename()


func _export_texture() -> void:
	if tex_image == null:
		return
	var path := _out("textures/%s.png" % _tex_name(tex_sno))
	_mkdir(path)
	_tex_out(tex_image, tex_format, _tex_name(tex_sno)).save_png(path)
	status.text = "Zapisano " + path


func _frame_images(img: Image, frames: Array) -> Array:
	var out := []
	var w := img.get_width()
	var h := img.get_height()
	for f in frames:
		var r := Rect2i(int(round(f[0] * w)), int(round(f[1] * h)), 0, 0)
		r.end = Vector2i(int(round(f[2] * w)), int(round(f[3] * h)))
		r = r.abs().intersection(Rect2i(0, 0, w, h))
		out.append(img.get_region(r) if r.size.x > 0 and r.size.y > 0 else null)
	return out


func _export_frames() -> void:
	if tex_image == null or tex_frames.size() < 2:
		status.text = "Ta tekstura nie jest atlasem."
		return
	var dir := _out("textures/%s" % _tex_name(tex_sno))
	DirAccess.make_dir_recursive_absolute(dir)
	var n := 0
	var ims := _frame_images(tex_image, tex_frames)
	for i in ims.size():
		var im = ims[i]
		if im != null:
			im.save_png(dir.path_join("%03d.png" % i))
			n += 1
	status.text = "Zapisano %d kawałków w %s" % [n, dir]


func _export_texture_list() -> void:
	var list := _filtered(tex_entries, tex_filter.text)
	if list.is_empty():
		return
	var level := int(tex_level.value)
	var dir := _out("textures")
	DirAccess.make_dir_recursive_absolute(dir)
	status.text = "Zapisuję %d tekstur..." % list.size()
	Game.run(func():
		var ok := 0
		var bad := 0
		for e in list:
			var r := _texture(int(e.id), level)
			if r[0] == null:
				bad += 1
				continue
			_tex_out(r[0], String(r[1].format), String(e.name)).save_png(dir.path_join(String(e.name).validate_filename() + ".png"))
			ok += 1
		return [ok, bad],
		func(r): status.text = "Zapisano %d tekstur w %s (%d bez zapisanego poziomu)" % [r[0], dir, r[1]])


# --- map ---------------------------------------------------------------------------------

func _build_map() -> void:
	var v := VBoxContainer.new()
	v.name = "map"
	tabs.add_child(v)
	var bar := HBoxContainer.new()
	v.add_child(bar)
	map_pick = OptionButton.new()
	bar.add_child(map_pick)
	map_level = OptionButton.new()
	for m in MAP_LEVELS:
		map_level.add_item("Kafelek " + m[1])
	bar.add_child(map_level)
	_button(bar, "Wczytaj", _load_map)
	_button(bar, "Eksport PNG", _export_map)
	var hint := Label.new()
	hint.text = "kółko: zoom, przeciąganie: przesuwanie"
	bar.add_child(hint)
	map_canvas = ColorRect.new()
	(map_canvas as ColorRect).color = Color(0.05, 0.05, 0.06)
	map_canvas.clip_contents = true
	map_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_canvas.gui_input.connect(_map_input)
	v.add_child(map_canvas)
	map_layer = Control.new()
	map_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_canvas.add_child(map_layer)


func _index_maps(entries: Array) -> void:
	# zmap_<map>_<x>_<y>, and zmap_<map>_<x>_<y>_<condition> for tiles a condition swaps in
	var re := RegEx.create_from_string("^zmap_(.+)_(-?\\d+)_(-?\\d+)$")
	map_names = {}
	for e in entries:
		var m := re.search(String(e.name))
		if m == null:
			continue
		var n := m.get_string(1)
		if not map_names.has(n):
			map_names[n] = {}
		map_names[n][Vector2i(int(m.get_string(2)), int(m.get_string(3)))] = int(e.id)
	map_pick.clear()
	var keys := map_names.keys()
	keys.sort_custom(func(a, b): return map_names[a].size() > map_names[b].size())
	for k in keys:
		map_pick.add_item("%s (%d)" % [k, map_names[k].size()])
		map_pick.set_item_metadata(map_pick.item_count - 1, k)


func _load_map() -> void:
	if map_loading or map_pick.item_count == 0:
		return
	var name := String(map_pick.get_item_metadata(map_pick.selected))
	var cells: Dictionary = map_names[name]
	var level: int = MAP_LEVELS[map_level.selected][0]
	for c in map_layer.get_children():
		c.queue_free()
	map_tiles = {}
	var lo := Vector2i(1 << 30, 1 << 30)
	var hi := -lo
	for c in cells:
		lo = lo.min(c)
		hi = hi.max(c)
	map_cells = hi - lo + Vector2i.ONE
	map_tile_px = 512 >> level
	map_layer.set_meta("lo", lo)
	map_layer.scale = Vector2.ONE * minf(map_canvas.size.x / (map_cells.x * map_tile_px), map_canvas.size.y / (map_cells.y * map_tile_px))
	map_layer.position = (map_canvas.size - Vector2(map_cells * map_tile_px) * map_layer.scale) / 2
	map_loading = true
	_load_tiles(cells.keys(), cells, level, lo, 0, name)


func _load_tiles(keys: Array, cells: Dictionary, level: int, lo: Vector2i, from: int, name: String) -> void:
	var part := keys.slice(from, from + 128)
	status.text = "Mapa %s: %d / %d kafelków" % [name, from, keys.size()]
	Game.run(func():
		var out := []
		for c in part:
			out.append([c, _texture(int(cells[c]), level)[0]])
		return out,
		func(out):
			for x in out:
				if x[1] == null:
					continue
				var c: Vector2i = x[0]
				map_tiles[c] = x[1]
				var t := TextureRect.new()
				t.texture = ImageTexture.create_from_image(x[1])
				t.position = Vector2((c - lo) * map_tile_px)
				t.size = Vector2.ONE * map_tile_px
				t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				t.mouse_filter = Control.MOUSE_FILTER_IGNORE
				map_layer.add_child(t)
			if from + 128 < keys.size():
				_load_tiles(keys, cells, level, lo, from + 128, name)
				return
			map_loading = false
			status.text = "Mapa %s: %d kafelków, siatka %dx%d" % [name, map_tiles.size(), map_cells.x, map_cells.y]
			_map_loaded())


func _map_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_LEFT:
			_drag = e.pressed
		elif e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var k := 1.25 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8
			map_layer.position = e.position - (e.position - map_layer.position) * k
			map_layer.scale *= k
	elif e is InputEventMouseMotion and _drag:
		map_layer.position += e.relative


func _export_map() -> void:
	if map_tiles.is_empty():
		return
	var name := String(map_pick.get_item_metadata(map_pick.selected))
	var lo: Vector2i = map_layer.get_meta("lo")
	var img := Image.create_empty(map_cells.x * map_tile_px, map_cells.y * map_tile_px, false, Image.FORMAT_RGBA8)
	for c in map_tiles:
		var t: Image = map_tiles[c]
		img.blit_rect(t, Rect2i(Vector2i.ZERO, t.get_size()), (c - lo) * map_tile_px)
	var path := _out("maps/%s_%dpx.png" % [name.validate_filename(), map_tile_px])
	_mkdir(path)
	img.save_png(path)
	status.text = "Zapisano %s (%dx%d)" % [path, img.get_width(), img.get_height()]


# --- challenges --------------------------------------------------------------------------

func _build_challenges() -> void:
	var p := _pane("challenges")
	ch_list = _list(p[0])
	ch_list.item_selected.connect(func(i): _show_challenge(int(ch_list.get_item_metadata(i))))
	var bar := HBoxContainer.new()
	p[1].add_child(bar)
	_button(bar, "Eksport (JSON)", func(): _export_record(_selected(ch_list)))
	ch_tree = Tree.new()
	ch_tree.columns = 2
	ch_tree.hide_root = true
	ch_tree.column_titles_visible = true
	ch_tree.set_column_title(0, "Kategoria / osiągnięcie")
	ch_tree.set_column_title(1, "Opis")
	ch_tree.set_column_expand_ratio(1, 2)
	ch_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	p[1].add_child(ch_tree)


func _show_challenge(id: int) -> void:
	var r = JSON.parse_string(Game.storage.record_json(id))
	ch_tree.clear()
	if not r is Dictionary:
		status.text = "Wyzwanie %d: %s" % [id, Game.storage.get_error()]
		return
	var labels: Dictionary = Game.storage.texts(id)
	var root := ch_tree.create_item()
	var counts := [0, 0]
	_add_categories(root, r.get("arCategories", []), labels, counts)
	status.text = "Wyzwanie %d: %d kategorii, %d osiągnięć" % [id, counts[0], counts[1]]


func _add_categories(parent: TreeItem, cats: Array, labels: Dictionary, counts: Array) -> void:
	for c in cats:
		counts[0] += 1
		var it := ch_tree.create_item(parent)
		var cid := str(int(c.get("dwID", 0)))
		var title := String(labels.get("Challenge_Category_" + cid, ""))  # the challenge's own string list
		it.set_text(0, title if title != "" else "Kategoria " + cid)
		it.set_tooltip_text(0, "Kategoria " + cid)
		var world = c.get("snoDungeonWorld")
		if world is Dictionary:
			it.set_text(1, "loch: " + String(world.get("name", "")))
		for a in c.get("arAchievementSnos", []):
			if not a is Dictionary:
				continue
			counts[1] += 1
			var ai := ch_tree.create_item(it)
			var t: Dictionary = Game.storage.texts(int(a.get("sno", 0)))
			ai.set_text(0, String(t.get("Name", a.get("name", ""))))
			ai.set_text(1, String(t.get("Description", t.get("Desc", ""))))
			ai.set_tooltip_text(0, "%s [%d]" % [a.get("name", ""), int(a.get("sno", 0))])
		_add_categories(it, c.get("arCategories", []), labels, counts)


# --- catalog ----------------------------------------------------------------------------

func _build_catalog() -> void:
	var v := VBoxContainer.new()
	v.name = "catalog"
	tabs.add_child(v)
	var bar := HBoxContainer.new()
	v.add_child(bar)
	cat_pick = OptionButton.new()
	for c in CATALOG:
		cat_pick.add_item("%s (grupa %d)" % [c[0], c[1]], c[1])
	cat_pick.item_selected.connect(func(_i): _open_catalog())
	bar.add_child(cat_pick)
	cat_filter = _filter(bar, "Filtr nazw plików, nazw i opisów", _fill_catalog)
	cat_filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(bar, "Eksport listy (TSV)", _export_catalog)
	var h := VSplitContainer.new()
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(h)
	cat_tree = Tree.new()
	cat_tree.columns = 3
	cat_tree.hide_root = true
	cat_tree.column_titles_visible = true
	for i in 3:
		cat_tree.set_column_title(i, ["Plik [SNO]", "Nazwa", "Opis"][i])
	cat_tree.set_column_expand_ratio(2, 3)
	cat_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cat_tree.item_selected.connect(func(): _show_catalog_entry(int(cat_tree.get_selected().get_metadata(0))))
	h.add_child(cat_tree)
	cat_text = TextEdit.new()
	cat_text.editable = false
	cat_text.custom_minimum_size.y = 220
	h.add_child(cat_text)


## The texts a list shows for one SNO: its name and description, whatever the labels are called.
static func _name_desc(t: Dictionary) -> Array:
	var name := ""
	var desc := ""
	for k in ["Name", "name", "Title", "QuestName", "DisplayName", "Label"]:
		if t.has(k) and String(t[k]) != "":
			name = String(t[k])
			break
	for k in ["Desc", "Description", "description", "Tooltip", "Summary", "Flavor", "FlavorText"]:
		if t.has(k) and String(t[k]) != "":
			desc = String(t[k])
			break
	if name == "" and not t.is_empty():
		name = String(t.values()[0])
	return [name, desc]


## A SNO's name and description; when it has no texts of its own (an aspect, say), those of the
## first SNO its record names in a field such as snoAffix or snoPower.
func _catalog_texts(id: int) -> Array:
	var nd := _name_desc(Game.storage.texts(id))
	if nd[0] != "":
		return nd
	var r = JSON.parse_string(Game.storage.record_json(id))
	if not r is Dictionary:
		return nd
	for k in ["snoAffix", "snoPower", "snoItem", "snoActor", "snoQuest", "snoSkill", "snoPlayerTitle"]:
		var v = r.get(k)
		if v is Dictionary and int(v.get("sno", -1)) > 0:
			var linked := _name_desc(Game.storage.texts(int(v.sno)))
			if linked[0] != "":
				return linked
	return nd


func _open_catalog() -> void:
	var g := cat_pick.get_selected_id()
	var job := _cat_job + 1
	_cat_job = job
	status.text = "Katalog: czytam grupę %d..." % g
	Game.run(func():
		var e: Array = Game.storage.toc_entries(g)
		e = e.filter(func(x): return String(x.name).strip_edges() != "")
		e.sort_custom(func(a, b): return String(a.name) < String(b.name))
		var rows := []
		for x in e:
			var nd := ["", ""]
			if rows.size() < CATALOG_TEXTS or e.size() <= CATALOG_TEXTS * 4:
				nd = _catalog_texts(int(x.id))
			rows.append([int(x.id), String(x.name), nd[0], nd[1]])
		return rows,
		func(rows):
			if job != _cat_job:
				return
			cat_rows = rows
			_fill_catalog()
			var named: int = rows.filter(func(r): return r[2] != "").size()
			status.text = "Katalog %s: %d plików, %d z nazwą (%s)" % [cat_pick.get_item_text(cat_pick.selected), rows.size(), named, Game.locale])


func _fill_catalog() -> void:
	cat_tree.clear()
	var root := cat_tree.create_item()
	var f := cat_filter.text
	var n := 0
	for r in cat_rows:
		if f != "" and not (_matches(r[1], f) or String(r[2]).findn(f) >= 0 or String(r[3]).findn(f) >= 0):
			continue
		if n >= LIST_LIMIT:
			break
		var it := cat_tree.create_item(root)
		it.set_text(0, "%s [%d]" % [r[1], r[0]])
		it.set_metadata(0, r[0])
		it.set_text(1, r[2])
		it.set_text(2, r[3])
		n += 1


func _show_catalog_entry(id: int) -> void:
	var t: Dictionary = Game.storage.texts(id)
	var out := ""
	for k in t:
		out += "%s: %s\n" % [k, t[k]]
	cat_text.text = out + "\n" + Game.storage.record_json(id)


func _export_catalog() -> void:
	if cat_rows.is_empty():
		return
	var f := cat_filter.text
	var g := cat_pick.get_selected_id()
	var path := _out("catalog/%s_group%d_%s.tsv" % [CATALOG[cat_pick.selected][0].validate_filename(), g, Game.locale])
	var out := "sno\tfile\tname\tdescription\n"
	var n := 0
	for r in cat_rows:
		if f != "" and not (_matches(r[1], f) or String(r[2]).findn(f) >= 0 or String(r[3]).findn(f) >= 0):
			continue
		out += "%d\t%s\t%s\t%s\n" % [r[0], r[1], String(r[2]).replace("\t", " ").replace("\n", "\\n"), String(r[3]).replace("\t", " ").replace("\n", "\\n")]
		n += 1
	_save_text(path, out)
	status.text = "Zapisano %d wierszy w %s" % [n, path]


# --- loading, exports, checks ------------------------------------------------------------

func _on_opened(ok: bool, message: String) -> void:
	if not ok or not Game.has_definitions:
		status.text = message if message != "" else "Records need the definitions table (--defs= or SW_DEFS)."
		if not ok:
			return
	locale_pick.select(maxi(0, LOCALES.find(Game.locale)))
	status.text = "Czytam spis plików..."
	Game.run(func():
		return [Game.storage.toc_groups(), Game.storage.toc_entries(TEXT_GROUP), Game.storage.toc_entries(TEXTURE_GROUP),
			Game.storage.toc_entries(CHALLENGE_GROUP)],
		func(r):
			groups = {}
			for g in r[0]:
				groups[int(g)] = int(r[0][g])
			_fill_groups()
			text_entries = r[1]
			text_entries.sort_custom(_by_name)
			tex_entries = r[2]
			tex_entries.sort_custom(_by_name)
			ch_entries = r[3]
			ch_entries.sort_custom(_by_name)
			_fill_list(text_list, text_entries, "")
			_fill_list(tex_list, tex_entries, "")
			_fill_list(ch_list, ch_entries, "")
			_index_maps(tex_entries)
			status.text = "%d plików w %d grupach, %d list tekstów, %d tekstur, %d map, %d wyzwań; eksport: %s" % [
				_sum(groups), groups.size(), text_entries.size(), tex_entries.size(), map_names.size(), ch_entries.size(), _export_abs()]
			_auto())


func _sum(d: Dictionary) -> int:
	var n := 0
	for k in d:
		n += int(d[k])
	return n


## The command-line check: select, export, take a picture.
func _auto() -> void:
	if bulk_auto != "":
		var q := bulk_auto.split(":")
		bulk_group.select(bulk_group.get_item_index(int(q[0])))
		bulk_filter.text = q[1] if q.size() > 1 else ""
		_run_bulk()
		await _wait_bulk()
		print("browser bulk: ", bulk_status.text)
		get_tree().quit()
		return
	if auto_tab == "" and shot_path == "":
		return
	var id := int(auto_select)
	match auto_tab:
		"files":
			if id:
				var g := int(Game.storage.sno_info(id).get("group", 0))
				group_pick.select(group_pick.get_item_index(g))
				_show_record(id)
				if auto_export:
					_export_record(id)
		"texts":
			if id:
				_show_texts(id)
				if auto_export:
					_export_texts()
		"textures":
			if id:
				_show_texture(id)
				if auto_export:
					_export_texture()
					_export_frames()
		"challenges":
			if id:
				_show_challenge(id)
				var it := ch_tree.get_root().get_first_child() if ch_tree.get_root() else null
				while it != null:
					it.collapsed = false
					it = it.get_next_in_tree()
		"catalog":
			for i in cat_pick.item_count:
				if str(cat_pick.get_item_id(i)) == auto_select:
					cat_pick.select(i)
			_open_catalog()
			_wait_catalog()
			return
		"map":
			for i in map_pick.item_count:
				if String(map_pick.get_item_metadata(i)) == auto_select:
					map_pick.select(i)
			_load_map()
			return  # _map_loaded continues
	_finish_auto()


func _wait_catalog() -> void:
	while Game.busy:
		await get_tree().process_frame
	if auto_export:
		_export_catalog()
	_finish_auto()


func _map_loaded() -> void:
	if auto_tab == "map":
		if auto_export:
			_export_map()
		_finish_auto()


func _finish_auto() -> void:
	print("browser: ", status.text)
	if shot_path == "":
		return
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shot_path)
	print("browser: picture ", shot_path)
	get_tree().quit()


func _export_abs() -> String:
	return ProjectSettings.globalize_path(export_dir)


func _out(rel: String) -> String:
	return _export_abs().path_join(rel)


func _mkdir(path: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())


func _save_text(path: String, text: String) -> void:
	_mkdir(path)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)


func _save_bytes(path: String, bytes: PackedByteArray) -> void:
	_mkdir(path)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_buffer(bytes)


# --- bulk export -------------------------------------------------------------------------
# A group + name filter, exported to glTF (.glb) + a TSV list, in the background.
var bulk_group: OptionButton
var bulk_filter: LineEdit
var bulk_progress: ProgressBar
var bulk_status: Label
var bulk_cancel := false
var bulk_running := false
var bulk_done := 0


func _build_bulk() -> void:
	var v := VBoxContainer.new()
	v.name = "bulk"
	tabs.add_child(v)
	var bar := HBoxContainer.new()
	v.add_child(bar)
	bulk_group = OptionButton.new()
	bulk_group.add_item("Appearance (modele, grupa 9)", 9)
	bulk_group.add_item("ItemDefinition (przedmioty, grupa 73)", 73)
	bar.add_child(bulk_group)
	bulk_filter = _filter(bar, "Filtr nazw (np. mnt_, cmp_)", func(): pass)
	bulk_filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(bar, "Eksportuj modele (glTF + TSV)", _run_bulk)
	var stop := Button.new()
	stop.text = "Stop"
	stop.pressed.connect(func(): bulk_cancel = true)
	bar.add_child(stop)
	bulk_progress = ProgressBar.new()
	bulk_progress.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(bulk_progress)
	bulk_status = Label.new()
	v.add_child(bulk_status)


func _run_bulk() -> void:
	if bulk_running:
		return
	var g := int(bulk_group.get_selected_id())
	var f := bulk_filter.text.strip_edges().to_lower()
	var entries := []
	for e in Game.storage.toc_entries(g):
		if f == "" or String(e.name).to_lower().contains(f):
			entries.append(e)
	if entries.is_empty():
		bulk_status.text = "Brak wpisów dla grupy %d i filtra '%s'" % [g, f]
		return
	bulk_running = true
	bulk_cancel = false
	bulk_done = 0
	bulk_progress.max_value = entries.size()
	bulk_progress.value = 0
	var dir := _out("bulk/group_%d%s" % [g, ("_" + f.validate_filename()) if f != "" else ""])
	bulk_status.text = "Eksport %d modeli do %s..." % [entries.size(), dir]
	Game.run(func():
		var tsv := "sno\tname\tglb_bytes\terror\n"
		for e in entries:
			if bulk_cancel:
				break
			var app := int(e.id)
			if g == 73:
				var look: Dictionary = Game.storage.item_look(int(e.id))
				app = int(look.get("appearance", -1))
				if app < 0:
					tsv += "%d\t%s\t0\tno appearance\n" % [int(e.id), String(e.name).replace("\t", " ")]
					bulk_done += 1
					call_deferred("_bulk_tick", bulk_done)
					continue
			var glb: PackedByteArray = Game.storage.model_glb(app, 0, 0, false)
			var err: String = Game.storage.get_error() if glb.is_empty() else ""
			if not glb.is_empty():
				_save_bytes(dir.path_join("%s_%d.glb" % [String(e.name).validate_filename(), int(e.id)]), glb)
			tsv += "%d\t%s\t%d\t%s\n" % [int(e.id), String(e.name).replace("\t", " "), glb.size(), err.replace("\t", " ").replace("\n", "\\n")]
			bulk_done += 1
			call_deferred("_bulk_tick", bulk_done)
		_save_text(dir.path_join("list.tsv"), tsv)
		return [bulk_done, entries.size(), dir],
		func(r):
			bulk_running = false
			bulk_progress.value = r[0]
			bulk_status.text = "Zapisano %d/%d modeli w %s%s" % [r[0], r[1], r[2], " (przerwano)" if bulk_cancel else ""])


func _bulk_tick(done: int) -> void:
	bulk_progress.value = done
	bulk_status.text = "Eksport... %d" % done


func _wait_bulk() -> void:
	while bulk_running:
		await get_tree().process_frame
