extends RefCounted
# The codex's filters over its list (ui_vendor.gd's window at the occultist): a field for a text and the keywords.
#
# FROM THE RECORDS
#   CodexOfPower_V2 (1805285) Template_HalfScreen_Content_Stack.FilterFocusGroup: FilterHeader_Container = Template_Filter_Container (the
#     plate FilterHeader_Background 68 high, TextSearch_Container with its magnifying glass and ClearButton), Search_Container =
#     Template_Keyword_Search_Container (300 wide, 15 from the right: Search_Default with its title "Search_Title" and the number of the
#     chosen "Search_Results"; Search_DropDown with the words, each Template_Keyword, in a Search_WrapPanel, and ClearAll_Button)
#   the keywords: AffixDefinition.arAffixSkillTags of the aspects, those of the table SkillTags (group 20, 1024995) whose dwTypes has the
#     bit 4 (the rows Search_*, Keyword_* and the kinds of skills; FILTER_* and the builds' have not), in the order of nDisplayPriority and then by name;
#     their names: the texts "<row>_TagName" of SkillTags (1311498)
# The half of the screen has no more: the filters "my class only", "new", "favourite", "seasonal" and "from a dungeon"
#   (Template_SpecialFilter_Container) stand in the whole codex's window alone.
# HYPOTHESIS: a text is looked for in an aspect's name and its line, whatever the letters' size.
# OURS: an aspect with any one of the chosen words stays (rule "vendors.codex_all_keywords": with all of them); the title "FILTERS" is left
#   out, as the field and the keywords fill the window's width; the height of a word's plate.

const DIALOG := 1805285
const TAGS := 1024995
const TAG_TEXTS := 1311498
const BOARD := 659576          # ParagonBoardUI: the texts of the keywords' box
const SEARCHED := 4            # the bit of dwTypes
const GameText = preload("res://viewer/game_text.gd")
const Rules = preload("res://viewer/rules.gd")
const WORD_HIGH := 34.0

static var _tags := {}         # hash of a row's name -> {name, priority}

signal changed()

var text := ""
var chosen := {}               # a word's hash -> true
var box: Control               # the strip over the list
var edit: LineEdit
var button: Button             # opens the words
var list: Control              # the words' box
var words := []                # [{"tag", "button"}]
var _results: Label


static func _hash(name: String) -> int:
	var h := 0
	for b in name.to_lower().to_utf8_buffer():
		h = (h * 33 + b) & 0xFFFFFFFF
	return h


## The table's words that are searched for: hash -> {name, priority}.
static func searched(st) -> Dictionary:
	if _tags.is_empty():
		var r = JSON.parse_string(st.record_json(TAGS))
		for t in r.get("ptData", []) if r is Dictionary else []:
			for e in t.get("tEntries", []):
				if int(e.get("dwTypes", 0)) & SEARCHED == 0:
					continue
				var n := String(e.tHeader.szName)
				var says := GameText.plain(String(st.text(TAG_TEXTS, n + "_TagName")))
				if says != "":
					_tags[_hash(n)] = {"name": says, "priority": int(e.get("nDisplayPriority", 0))}
	return _tags


## The words of an aspect's affix (its record).
static func of(st, affix: Dictionary) -> Array:
	var out := []
	var all := searched(st)
	for t in affix.get("arAffixSkillTags", []) if affix.get("arAffixSkillTags") is Array else []:
		var h: int = String(t).hex_to_int() if t is String else int(t) if t != null else 0
		if all.has(h) and not out.has(h):
			out.append(h)
	return out


## Whether an aspect is of the class (fAllowedForPlayerClass, by the class's place; none named: everyone's).
static func of_class(affix: Dictionary, at: int) -> bool:
	var of: Array = affix.get("fAllowedForPlayerClass", []) if affix.get("fAllowedForPlayerClass") is Array else []
	return at < 0 or at >= of.size() or not of.any(func(v): return int(v) != 0) or int(of[at]) != 0


## Whether a row stays: `says`: its name and line, `tags`: its words.
func passes(says: String, tags: Array) -> bool:
	if text.strip_edges() != "" and not says.to_lower().contains(text.strip_edges().to_lower()):
		return false
	if chosen.is_empty():
		return true
	# (two rows of the table may bear one name: "Core" the kind of skill and its copy for the search)
	var has := tags.map(func(t): return _tags[t].name)
	var met: Array = chosen.keys().filter(func(t): return _tags[t].name in has)
	return met.size() == chosen.size() if Rules.flag("vendors.codex_all_keywords", false) else not met.is_empty()


## The strip and the box of words, for a window `w` wide; `there`: the words of the aspects listed. `S`: ui_stash.gd, whose styles and buttons
## are used. `most`: how high the box of words may be; more of them scroll.
func make(S, storage, w: float, there: Array, most: float) -> Control:
	var band: Dictionary = S._s(DIALOG, "FilterHeader_Background")
	var high: float = S._num(band, "nHeight", 68.0)
	box = Control.new()
	box.name = "Filters"
	box.size = Vector2(w, high)
	S._plate(box, int(S._num(band, "snoTiledStyle", 1279259)))
	var at_all: Dictionary = S.raw_control(storage, DIALOG, "Template_HalfScreen_Content_Stack")
	var place: Dictionary = S.fields_of(storage, DIALOG, _control_in(at_all, "Search_Container"))
	var ks := Vector2(S._num(place, "nWidth", 300.0), S._num(place, "nHeight", 48.0))
	var kx: float = w - S._num(place, "nRight", 15.0) - ks.x
	var ky: float = S._num(place, "nTop", 9.0)
	var ts: Dictionary = S._s(DIALOG, "TextSearch_Container")
	var side: float = S._num(place, "nRight", 15.0)
	edit = S._text_field(ts, S._s(DIALOG, "SearchDialog_MagnifyingGlass"), Rect2(side, ky, kx - 2.0 * side, S._num(ts, "nHeight", 48.0)))
	edit.placeholder_text = GameText.plain(String(storage.text(BOARD, "Search_KBM"))) if edit.placeholder_text == "" else edit.placeholder_text
	edit.text_changed.connect(func(t: String):
		text = t
		changed.emit())
	box.add_child(edit)
	# the button of the words: its plate, the title, how many are chosen, the arrow
	button = Button.new()
	button.name = "Keywords"
	button.focus_mode = Control.FOCUS_NONE
	button.toggle_mode = true
	button.position = Vector2(kx, ky)
	button.size = ks
	var plate: StyleBox = S.tiled_box(int(S._num(S._s(DIALOG, "Search_Default"), "snoTiledStyle", 478945)))
	for st in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		button.add_theme_stylebox_override(st, plate if plate != null else StyleBoxEmpty.new())
	var tf: Dictionary = S._s(DIALOG, "Search_Title")
	var title: Label = S._label(int(S._num(tf, "snoFont", 1300)), int(S._num(tf, "dwFontSize", 18)), S._color(tf, "rgbaForeground", Color(0.69, 0.67, 0.62)))
	title.text = GameText.plain(String(storage.text(BOARD, "SearchTitle")))
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.position = Vector2(S._num(tf, "nLeft", 20.0), 0)
	title.size = Vector2(ks.x - title.position.x - 90.0, ks.y)
	title.clip_text = true
	button.add_child(title)
	var rf: Dictionary = S._s(DIALOG, "Search_Results")
	_results = S._label(int(S._num(rf, "snoFont", 1300)), int(S._num(rf, "dwFontSize", 18)), S._color(rf, "rgbaForeground", Color(0.86, 0.66, 0.39)))
	_results.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_results.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_results.position = Vector2(ks.x - 92.0, 0)
	_results.size = Vector2(36.0, ks.y)
	button.add_child(_results)
	var af: Dictionary = S._s(DIALOG, "Expand_Collapse_Button")
	var asz := Vector2(S._num(af, "nWidth", 52.0), S._num(af, "nHeight", 48.0))
	var shut: Texture2D = S._img(af, "hImageFrameUncheckedNormal")
	var open: Texture2D = S._img(af, "hImageFrameCheckedNormal")
	var arrow: TextureRect = S._picture(button, shut, Rect2(Vector2(ks.x - asz.x, (ks.y - asz.y) * 0.5), asz))
	S._sounds(button, af)
	box.add_child(button)
	_make_words(S, storage, w, high, there, most)
	button.toggled.connect(func(on):
		list.visible = on
		arrow.texture = open if on and open != null else shut)
	_count(storage)
	return box


func _make_words(S, storage, w: float, top: float, there: Array, most: float) -> void:
	list = Control.new()
	list.name = "Words"
	list.visible = false
	list.mouse_filter = Control.MOUSE_FILTER_STOP
	list.z_index = 1
	list.position = Vector2(0, top)
	box.add_child(list)
	S._plate(list, int(S._num(S._s(DIALOG, "Search_DropDown"), "snoTiledStyle", 1091642)))
	S._plate(list, int(S._num(S._s(DIALOG, "Search_Panel_BG"), "snoTiledStyle", 601764)))
	var wrap: Dictionary = S._s(DIALOG, "Search_WrapPanel")
	var left: float = S._num(wrap, "flLeft", 30.0)
	var right: float = w - S._num(wrap, "flRight", 20.0)
	var gap := Vector2(S._num(wrap, "nHorizontalSpacing", 8.0), S._num(wrap, "nVerticalSpacing", 8.0))
	var f: Dictionary = S._s(DIALOG, "Template_Keyword")
	var by_name := {}
	for t in there:
		var n := String(searched(storage)[t].name)
		if not by_name.has(n):
			by_name[n] = t
	var tags: Array = by_name.values()
	tags.sort_custom(func(a, b): return _tags[a].priority < _tags[b].priority if _tags[a].priority != _tags[b].priority else String(_tags[a].name).naturalnocasecmp_to(_tags[b].name) < 0)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.position.y = 20.0
	list.add_child(sc)
	var sheet := Control.new()
	sc.add_child(sheet)
	var at := Vector2(left, 0.0)
	for t in tags:
		var b: Button = S._text_button(f, String(_tags[t].name))
		S._dress(b, f, ["snoTiledStyleUncheckedNormal", "snoTiledStyleUncheckedMouseOver", "snoTiledStyleCheckedNormal", "snoTiledStyleUncheckedDisabled"], [])
		b.toggle_mode = true
		b.size = Vector2(S._text_width(b) + S._num(f, "flTextPaddingL", 12.0) + S._num(f, "flTextPaddingR", 12.0), WORD_HIGH)
		if at.x + b.size.x > right and at.x > left:
			at = Vector2(left, at.y + WORD_HIGH + gap.y)
		b.position = at
		at.x += b.size.x + gap.x
		b.toggled.connect(func(on):
			if on:
				chosen[t] = true
			else:
				chosen.erase(t)
			_count(storage)
			changed.emit())
		sheet.add_child(b)
		words.append({"tag": t, "button": b})
	var cf: Dictionary = S._s(DIALOG, "ClearAll_Button")
	var clear: Button = S._text_button(cf, GameText.plain(String(storage.text(BOARD, "SearchBarClearAll"))))
	clear.name = "ClearAll"
	clear.size = Vector2(clampf(S._text_width(clear) + S._num(cf, "flTextPaddingL", 25.0) + S._num(cf, "flTextPaddingR", 25.0), S._num(cf, "nMinWidth", 150.0), S._num(cf, "nMaxWidth", 350.0)), 40.0)
	var gaps: float = S._num(S._s(DIALOG, "Search_Panel_BG"), "nStackSpacing", 14.0)
	sheet.custom_minimum_size = Vector2(w - 20.0, at.y + WORD_HIGH)
	sc.size = Vector2(w - 6.0, minf(at.y + WORD_HIGH, most - sc.position.y - gaps - clear.size.y - 15.0))
	clear.position = Vector2((w - clear.size.x) * 0.5, sc.position.y + sc.size.y + gaps)
	clear.pressed.connect(func():
		for one in words:
			one.button.set_pressed_no_signal(false)
		chosen.clear()
		_count(storage)
		changed.emit())
	list.add_child(clear)
	list.size = Vector2(w, clear.position.y + clear.size.y + 15.0)


func _count(storage) -> void:
	_results.text = String(storage.text(BOARD, "Results")).replace("{s1}", str(chosen.size())) if not chosen.is_empty() else ""


static func _control_in(at: Dictionary, n: String) -> Dictionary:
	for c in at.get("arChildren", []):
		if String(c.get("szName", "")) == n:
			return c
		var got := _control_in(c, n)
		if not got.is_empty():
			return got
	return {}
