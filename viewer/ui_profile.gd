extends "res://viewer/ui_guide.gd"
# The player's profile: his title, emblem, emotes and the lore he found. The game's own window (PlayerProfile_Overview, 1701991) shows
# them to other players and is changed in the shop's; OURS: here they stand in the game guide's window (1800352, ui_guide.gd), chapters
# on the left, entries on the right, with the profile's card (template Template_Overview_Header of 1701991) at the top.
# Words: PlayerProfile (726588), SocialWheel (252451).

const Collections = preload("res://viewer/collections.gd")
const Pips = preload("res://viewer/pips.gd")
const EDIT := 726377             # PlayerProfile: the tabs of titles and emblems and their entries, with their pips
const PIP_OF := {"title": ["Pip_Title_Any", "Template_Title_Entry"], "emblem": ["Pip_Emblem_Any", "Template_Emblem_Entry"]}
const PROFILE := 1701991
const PROFILE_TEXTS := 726588
const LADDERS := 1678236          # ChallengeRiftLeaderboards: its tabs <Class>Ladder show each class's sign
const WHEEL_TEXTS := 252451
const PAGES := ["title", "emblem", "emote", "lore"]
const LORE_TEXTS := 4135

signal play_emote(emote: int)

var book: Collections
var page := 0
var place := -1                  # the wheel's place an emote is chosen for
var hero_name := Callable()      # () -> {name, class}
var _read_lore := -1             # the lore whose words are unfolded
var _card: UiDialog
var _signs := {}                 # the beginning of a class's name -> its picture (class_signs)
var _marks := {}                 # kind -> [the tab's mark, the entry's] (Pips.in_record)


## With the guide's window the card's dialog and the marks' record.
func make_window() -> Array:
	var made := super()
	if not made.is_empty():
		_read_more()
	return made


func _read_more() -> void:
	if _marks.is_empty():
		var d: Dictionary = ui.dialog(storage, EDIT)
		var all := {}
		for k in PIP_OF:
			all[k] = PIP_OF[k].map(func(n): return Pips.in_record(storage, d, n))
		_marks = all
	if _signs.is_empty():
		_signs = class_signs(UiDialog.raw_record(storage, LADDERS))
	if _card == null:
		var c := UiDialog.new(storage, ui)
		c.linked = true
		c.templates_by_hash = true
		c.dialog = c._dialog_of(PROFILE)       # (built whole, for this one template, it took 9 s)
		c.dialog_id = PROFILE
		var one := c.instance_template("Template_Overview_Header")
		if one != null:
			one.free()
		_card = c


## Each class's sign, by the beginning of its name: the card's Class_Icon holds one of them (the druid's), and the only record that has them
## all by name is the ladders'. A tab's picture is its hImageFrameIcon, or the hImageFrame no other tab has.
static func class_signs(record: Dictionary) -> Dictionary:
	var of := {}
	var tabs := func(v, me: Callable) -> void:
		if v is Dictionary:
			var n := String(v.get("szName", ""))
			if n.ends_with("Ladder") and n != "Ladder":
				of[n.trim_suffix("Ladder")] = [_pictures(v, "hImageFrameIcon"), _pictures(v, "hImageFrame")]
				return
			for x in v.values():
				me.call(x, me)
		elif v is Array:
			for x in v:
				me.call(x, me)
	tabs.call(record, tabs)
	var out := {}
	for n in of:
		if not (of[n][0] as Array).is_empty():
			out[n] = of[n][0][0]
			continue
		for p in of[n][1]:
			if not of.keys().any(func(o): return o != n and p in of[o][1]):
				out[n] = p
				break
	return out


static func _pictures(v, field: String) -> Array:
	var out := []
	if v is Dictionary:
		for k in v:
			if k != field:
				out.append_array(_pictures(v[k], field))
				continue
			var at = v[k]
			while at is Dictionary:
				at = at.get("value", at.get("hImageHandle"))
			if (at is float or at is int) and int(at) != 0:
				out.append(int(at))
	elif v is Array:
		for x in v:
			out.append_array(_pictures(x, field))
	return out


func show_page(kind: String, for_place := -1) -> void:
	page = maxi(0, PAGES.find(kind))
	place = for_place
	open()


func open() -> void:
	if book == null or book.titles.is_empty() or not _build():
		return
	visible = true
	var k := maxf(0.01, size.y / UiDialog.DESIGN.y)
	_root.scale = Vector2(k, k)
	_dlg.relayout(_root, Vector2(size.x / k, UiDialog.DESIGN.y))
	_fill_left()
	_fill_right()


func close() -> void:
	visible = false
	place = -1


func _name_of(kind: String) -> String:
	match kind:
		"title": return _dlg._plain(String(storage.text(PROFILE_TEXTS, "Title")))
		"emblem": return _dlg._plain(String(storage.text(PROFILE_TEXTS, "Emblem")))
		"emote": return _dlg._plain(String(storage.text(WHEEL_TEXTS, "tab_emotes")))
	return _dlg._plain(String(storage.text(LORE_TEXTS, "Lorebook_Lore_Template")))


func _title() -> String:
	return String(storage.text(PROFILE_TEXTS, "PlayerProfile"))


func _count(kind: String) -> String:
	return "%d / %d" % ([book.known.size(), book.lore.size()] if kind == "lore" else [book.owned(kind).size(), {"title": book.titles, "emblem": book.emblems, "emote": book.emotes}[kind].size()])


func _fill_left() -> void:
	_empty(_left)
	var width := (_left.get_parent() as Control).size.x
	for i in PAGES.size():
		var row := _row(_left, "Main_Category_TreeFolder", width)
		if row == null:
			return
		_dlg.rich_text(row.find_child("Category_Header", true, false), "%s  %s" % [_name_of(PAGES[i]), _count(PAGES[i])])
		var b = row.find_child("CheckBox", true, false)
		if b is BaseButton:
			b.button_pressed = i == page
			b.pressed.connect(func():
				page = i
				place = -1
				_fill_left.call_deferred()
				_fill_right.call_deferred())
		_settle(row)
		if PIP_OF.has(PAGES[i]):
			_mark(row, PAGES[i], 0, -1)


func _shown(text: String) -> String:
	var female := bool((hero_name.call() if hero_name.is_valid() else {}).get("female", false))
	var out := GameText.plain(text, {"female": female, "form": "fs" if female else "ms"})
	return out if out != "" else GameText.plain(text)      # (1211793 has the form "ms" twice)


func _fill_right() -> void:
	_empty(_right)
	var width := (_right.get_parent() as Control).size.x
	_say_heading(_name_of(PAGES[page]))
	_header(width)
	match PAGES[page]:
		"title":
			var ids := book.owned("title")
			ids.sort_custom(func(x, y): return _shown(book.titles[x].name).naturalnocasecmp_to(_shown(book.titles[y].name)) < 0)
			for half in [false, true]:
				for id in ids:
					if book.titles[id].suffix == half:
						_line(_shown(book.titles[id].name), "", 0, id in [book.prefix, book.suffix], func(): book.wear("title", id), width, ["title", id])
		"emblem":
			for id in book.owned("emblem"):
				_line(_shown(book.emblems[id].name), "", int(book.emblems[id].large), id == book.worn_emblem(), func(): book.wear("emblem", id), width, ["emblem", id])
		"emote":
			for id in book.owned("emote"):
				_line(_shown(book.emotes[id].name), "", int(book.emotes[id].normal), place >= 0 and book.emote_at(place) == id, func():
					if place >= 0:
						book.put_emote(place, id)
					else:
						close()
						play_emote.emit(id), width)
		"lore":
			var ids := book.known.keys().filter(func(id): return book.lore.has(id))
			ids.sort_custom(func(x, y): return int(book.known[x]) > int(book.known[y]))
			for id in ids:
				_line(_shown(book.lore[id].name), Collections.words(storage, int(book.lore[id].conv)) if id == _read_lore else "", int(book.lore[id].icon) if id == _read_lore else 0,
					id == _read_lore, func(): _read_lore = -1 if _read_lore == id else id, width)


func _header(width: float) -> void:
	_read_more()
	var c := _card.instance_template("Template_Overview_Header")
	if c == null:
		return
	c.visible = true
	_right.add_child(c)
	var who: Dictionary = hero_name.call() if hero_name.is_valid() else {}
	for f in [["Class Name_Text", String(who.get("class", ""))], ["CharacterName", String(who.get("name", ""))], ["PlayerID", book.title(_shown)]]:
		var l = c.find_child(f[0], true, false)
		if l is Label:
			_card.rich_text(l, f[1])
			l.visible = f[1] != ""      # (PlayerID is off in the record until it has something to say)
	for n in ["MedalContainer", "Expansion_Logo_Container", "HeaderSocialCard", "HeaderEditButton", "PlayerIDs", "Class_Expansion1_Text", "Class_Expansion2_Text", "Player_GameMode_Icon", "CharacterName_Divider"]:
		var x = c.find_child(n, true, false)
		if x is Control:
			x.visible = false
	var sign = c.find_child("Class_Icon", true, false)
	if sign is Control:
		for p in sign.get_children():
			if p.has_meta("ui_piece"):
				p.visible = false      # (the record's own is the druid's)
		for n in _signs:
			if String(who.get("record", "")).begins_with(n):
				_picture(sign, _card.image(int(_signs[n])))
	var art = c.find_child("EmblemArt", true, false)
	var id := book.worn_emblem()
	var over = c.find_child("EmblemArt_Container", true, false)      # (off in the record until an emblem is worn)
	if over is Control:
		over.visible = id > 0
	if art is Control and id > 0:
		_picture(art, _card.image(int(book.emblems[id].large)))
	c.set_meta("row_width", width)
	c.custom_minimum_size = _card._place(c, {}, Vector2(width, 0.0))


func _picture(host: Control, tex: Texture2D) -> void:
	if tex == null:
		return
	var tr := TextureRect.new()
	tr.set_meta("ui_piece", true)
	tr.texture = tex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(tr)
	host.visible = true


# The mark of what was not looked at yet, at the row's right end (OURS: these rows are the guide's, and the record places its mark
# in the rows of the shop's own window); null when it is not lit. `which`: 0 the tab's, 1 the entry's.
func _mark(row: Control, kind: String, which: int, id: int) -> Control:
	_read_more()
	var m: Dictionary = _marks[kind][which]
	if m.is_empty() or not Pips.lit(m.criteria, book, id):
		return null
	var dot := TextureRect.new()
	dot.name = "Pip"
	dot.set_meta("ui_piece", true)
	dot.texture = _dlg.image(m.image)
	dot.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(dot)
	dot.size = m.size
	dot.position = Vector2(float(row.get_meta("row_width")) - m.size.x * 1.5, (row.custom_minimum_size.y - m.size.y) / 2.0)
	dot.add_child(UiDialog.Blink.new(m.least, m.speed, 0.0))
	return dot


# One entry: a button of the list's own template, with a picture and words under it when it has them.
func _line(name: String, text: String, image: int, on: bool, chosen: Callable, width: float, mark := []) -> void:
	var line := _row(_right, "Secondary_Category", width)
	if line == null:
		return
	var r = line.find_child("Secondary_Category_RadioButton", true, false)
	if r is Button:
		r.text = name
		r.button_pressed = on
		r.pressed.connect(func():
			if not mark.is_empty():
				book.look(mark[0], mark[1])
			chosen.call()
			if visible:
				_fill_left.call_deferred()
				_fill_right.call_deferred())
	_settle(line)
	var dot := _mark(line, mark[0], 1, mark[1]) if not mark.is_empty() else null      # (a row laid out again would stretch it)
	if dot != null and r is Button:
		r.mouse_entered.connect(func():
			book.look(mark[0], mark[1])
			dot.queue_free(), CONNECT_ONE_SHOT)
	if image == 0 and text == "":
		return
	var one := _row(_right, "Image_Text_Stack", width)
	if one == null:
		return
	var l = one.find_child("Instruction_Entry_Text", true, false)
	if l is Label:
		l.visible = text != ""
		_dlg.rich_text(l, text)
	var pic = one.find_child("Entry_Image", true, false)
	if pic is Control:
		pic.visible = image != 0
		if image != 0:
			_picture(pic, _dlg.image(image))
	_settle(one)
