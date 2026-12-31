extends RefCounted
# The game's tutorials (group 63, TutorialDefinition; docs/11_progress.md): what each says, when it is shown and what the player has seen.
# The window is ui_tutorial.gd's, what happens in play is told by player_events.gd.
#
# FROM THE RECORD
#   eType                0 a tip that goes by itself, 1 a window with slides, closed by the player
#   arSlides[]           {dwID, hImage, snoMovie}: a slide's text is "<dwID>_instruction" of the string list "Tutorial_<name>"
#   flTimeBeforeFading   s a tip stays
#   eAlignHorizontal, eAlignVertical, vecOffset, szAnchorControl   where it stands (place())
#   eVisibilityCondition 0: with a mouse and keyboard only (as the dialogs' controls have it, docs/11 UI)
#   hGameGuideCategory   its page of the game guide (89 records); every one of them has the bit 2 of dwFlags, and 13 more have the bit
#                        without a page (HYPOTHESIS: "may be in the guide"; the guide itself goes by its own list, GlobalGameGuideData)
#   hIconOverride, hIconFrameOverride, snoBannerTiledStyleOverride   the header's looks (none of the 209 sets them)
#   dwFlags bit 1        HYPOTHESIS: seen once for all the account's heroes (143 records: windows of the world's activities, the evade,
#                        the mount); without it each hero sees it (skill points, the first fight, the class's own)
#   dwNextID             the editor's next free slide number (always above every dwID): not a next tutorial, nothing to show
# WHEN. Eight fields of the whole game name a tutorial. Three of them tell a moment, and are read:
#   Currencies.snoTutorialOnPickup (with snoConditionToBeActive)    the first of that currency
#   VendorDefinition.snoTutorial                                    his window opens
#   QuestDefinition.snoOnCompleteTutorial (with snoDisplayOnCompleteTutorialCondition)   the quest is done
#   (the guide's list and the seasons' two fields say no moment; PlayerHasSeenTutorialSubcondition asks seen())
# The other moments are in the game's program, not in its files: OURS, the rules "tutorials.on_<event>", names of records, by the
# events of player_events.gd. A tip that names a key for something this game does not have yet is not shown (OURS).

const Rules = preload("res://viewer/rules.gd")
const GameText = preload("res://viewer/game_text.gd")
const MainTabs = preload("res://viewer/ui_main_tabs.gd")
const UiControls = preload("res://viewer/ui_controls.gd")
const Controls = preload("res://viewer/controls.gd")

const GROUP := 63
const GROUP_GLOBALS := 21
const GROUP_TABLES := 20
const KEY_NAMES := 4132     # the string list KeyNames
const FLAG_ACCOUNT := 1
const FLAG_GUIDE := 2
const PLACE := {0: 0.5, 1: 0.0, 2: 1.0}       # HYPOTHESIS, see place()
# the texts' names of keys and what they are here
const KEYS := {"use_item": "potion", "primary": "primary", "interact": "primary", "skills": "abilities", "options": "game_guide"}

var all := {}               # record -> its facts
var by_name := {}           # lower-case name -> record
var guide := []             # [{name, parts: [{name, entries: [record]}]}] the guide's own order
var on_currency := {}       # currency -> [record, condition]
var on_vendor := {}         # vendor's record -> record
var holds := Callable()     # (condition) -> bool
var waiting := []           # records to show, the oldest first
var account := Seen.new()
var seen_by_hero := {}      # record -> times


class Seen extends RefCounted:
	var seen := {}

	func to_save() -> Dictionary:
		return {"seen": seen.duplicate()} if not seen.is_empty() else {}

	func from_save(d: Dictionary) -> void:
		seen = whole(d.get("seen"))

	static func whole(d) -> Dictionary:
		var out := {}
		for k in d if d is Dictionary else {}:
			if int(k) > 0:
				out[int(k)] = int(d[k])
		return out


func to_save() -> Dictionary:
	return {"seen": seen_by_hero.duplicate()} if not seen_by_hero.is_empty() else {}


func from_save(d: Dictionary) -> void:
	seen_by_hero = Seen.whole(d.get("seen"))


static func _sno(v) -> int:
	return int(v.sno) if v is Dictionary and v.get("sno") != null else -1


static func _gbid(v) -> int:
	return (v as String).hex_to_int() if v is String else (int(v) if v != null else 0)


# ---- reading ----

## Worker: everything about the tutorials; take() on the main thread.
static func read(storage) -> Dictionary:
	var out := {"all": {}, "guide": [], "on_currency": {}, "on_vendor": {}}
	for e in storage.toc_entries(GROUP):
		var r = JSON.parse_string(storage.record_json(int(e.id)))
		if not (r is Dictionary):
			continue
		var f := facts_of(r, String(e.name))
		f["title"] = String(storage.text(int(e.id), "title"))
		for label in ["simple_instruction", "simple_instruction_controller", "simple_instruction_gameguide", "simple_instruction_controller_gameguide"]:
			f.texts[label] = String(storage.text(int(e.id), label))
		for s in f.slides:
			s["text"] = String(storage.text(int(e.id), "%d_instruction" % int(s.id)))
			s["text_pad"] = String(storage.text(int(e.id), "%d_instruction_controller" % int(s.id)))
		out.all[int(e.id)] = f
	var rows := {}               # a category's hash -> its shown name
	for e in storage.toc_entries(GROUP_TABLES):
		var n := String(e.name)
		if n.begins_with("GameGuideCategory"):
			for row in _rows(storage, int(e.id)):
				var name := String((row.get("tHeader", {}) as Dictionary).get("szName", ""))
				rows[GameText.token_hash(name)] = {"key": name, "flags": int(row.get("uFlags", 0))}
		elif n == "Currencies":
			for row in _rows(storage, int(e.id)):
				if _sno(row.get("snoTutorialOnPickup")) > 0:
					out.on_currency[int(row.get("eCurrencyType", -1))] = [_sno(row.snoTutorialOnPickup), _sno(row.get("snoConditionToBeActive"))]
	var names := {}
	for e in storage.toc_entries(42):
		if String(e.name) == "GameGuide_Category":
			var list = JSON.parse_string(storage.record_json(int(e.id)))
			for x in (list.get("arStrings", []) if list is Dictionary else []):
				names[String(x.szLabel)] = String(x.szText)
	for e in storage.toc_entries(GROUP_GLOBALS):
		if String(e.name) != "gameguide":
			continue
		var g = JSON.parse_string(storage.record_json(int(e.id)))
		for c in (g.ptContent[0].get("arGameGuideCategories", []) if g is Dictionary and g.get("ptContent") is Array and not g.ptContent.is_empty() else []):
			var top := {"name": _category(c.get("gbidParentCategory"), rows, names), "parts": []}
			for s in c.get("arSubCategories", []):
				var ids := []
				for x in s.get("arEntries", []):
					if _sno(x.get("snoTutorial")) > 0:
						ids.append(_sno(x.snoTutorial))
				if not ids.is_empty():
					top.parts.append({"name": _category(s.get("gbidCategory"), rows, names), "entries": ids})
			if not top.parts.is_empty():
				out.guide.append(top)
	for e in storage.toc_entries(169):
		var v = JSON.parse_string(storage.record_json(int(e.id)))
		if v is Dictionary and _sno(v.get("snoTutorial")) > 0:
			out.on_vendor[int(e.id)] = _sno(v.snoTutorial)
	return out


static func _rows(storage, id: int) -> Array:
	var r = JSON.parse_string(storage.record_json(id))
	var out := []
	for t in (r.get("ptData", []) if r is Dictionary else []):
		out.append_array(t.get("tEntries", []))
	return out


static func _category(hash, rows: Dictionary, names: Dictionary) -> String:
	var row: Dictionary = rows.get(_gbid(hash), {})
	return String(names.get(String(row.get("key", "")) + "_Name", row.get("key", "")))


## What a record says, without its texts.
static func facts_of(r: Dictionary, name: String) -> Dictionary:
	var slides := []
	for s in r.get("arSlides", []) if r.get("arSlides") is Array else []:
		slides.append({"id": int(s.get("dwID", 0)), "image": int(s.get("hImage", 0)), "movie": _sno(s.get("snoMovie"))})
	var off = r.get("vecOffset")
	return {"name": name, "window": int(r.get("eType", 0)) == 1, "flags": int(r.get("dwFlags", 0)), "slides": slides, "texts": {}, "title": "",
		"category": _gbid(r.get("hGameGuideCategory")), "keyboard_only": int(r.get("eVisibilityCondition", -1)) == 0,
		"seconds": float(r.get("flTimeBeforeFading", 0.0)), "across": int(r.get("eAlignHorizontal", -1)), "down": int(r.get("eAlignVertical", -1)),
		"offset": Vector2(float(off[0]), float(off[1])) if off is Array and off.size() == 2 else Vector2.ZERO,
		"anchor": String(r.get("szAnchorControl", "")), "icon": int(r.get("hIconOverride", 0)), "icon_frame": int(r.get("hIconFrameOverride", 0)),
		"banner": _sno(r.get("snoBannerTiledStyleOverride"))}


func take(d: Dictionary) -> void:
	all = d.all
	guide = d.guide
	on_currency = d.on_currency
	on_vendor = d.on_vendor
	by_name = {}
	for id in all:
		by_name[String(all[id].name).to_lower()] = id


# ---- when ----

## Something happened (player_events.gd). `more` are the tutorials a record names for this very thing.
func hear(what: String, more := []) -> void:
	for id in more:
		ask(int(id))
	for name in Rules.text("tutorials.on_" + what, "").split(",", false):
		ask(int(by_name.get(String(name).strip_edges().to_lower(), -1)))


func on_gained(currency: int) -> void:
	var t: Array = on_currency.get(currency, [])
	if not t.is_empty() and (int(t[1]) <= 0 or not holds.is_valid() or bool(holds.call(int(t[1])))):
		ask(int(t[0]))


## A tutorial is to be shown when its turn comes; not one seen already, nor one twice.
func ask(id: int) -> bool:
	if not all.has(id) or was_seen(id) or waiting.has(id) or not Rules.flag("tutorials.on", true) or not can_tell(id):
		return false
	waiting.append(id)
	return true


func was_seen(id: int) -> bool:
	return int(seen_by_hero.get(id, 0)) > 0 or (all.has(id) and int(all[id].flags) & FLAG_ACCOUNT and int(account.seen.get(id, 0)) > 0)


func note_seen(id: int) -> void:
	waiting.erase(id)
	seen_by_hero[id] = int(seen_by_hero.get(id, 0)) + 1
	account.seen[id] = int(account.seen.get(id, 0)) + 1


## A hero saved before his tutorials were kept: those whose moment his level is past count as seen, and so do those of the
## currencies he holds. OURS, the rule "tutorials.passed": "event:level, ..."; a hero with a quest behind him counts as one of level 2.
## Gives how many.
func pass_by(level: int, quests_done: int, currencies: Dictionary) -> int:
	var gone := {}
	if quests_done > 0:
		level = maxi(level, 2)
	for pair in Rules.text("tutorials.passed", "").split(",", false):
		if level >= int(pair.get_slice(":", 1)):
			for name in Rules.text("tutorials.on_" + pair.get_slice(":", 0).strip_edges(), "").split(",", false):
				gone[int(by_name.get(String(name).strip_edges().to_lower(), -1))] = true
	for c in on_currency:
		if int(currencies.get(c, 0)) > 0:
			gone[int(on_currency[c][0])] = true
	gone.erase(-1)
	for id in gone:
		if not was_seen(id):
			note_seen(id)
	return gone.size()


## All that was seen is new again (the player's wish).
func forget() -> void:
	seen_by_hero = {}
	account.seen = {}


## The next one to show, -1 without: a tip for the keyboard is let go with a pad in hand.
func next(pad := false) -> int:
	while not waiting.is_empty():
		var id: int = waiting[0]
		if pad and bool(all[id].keyboard_only):
			waiting.pop_front()
			continue
		return id
	return -1


# ---- what it says ----

## The words of a tip, or of a window's slide `i`; for the guide its own words where it has them.
func text_of(id: int, i := 0, pad := false, in_guide := false) -> String:
	var f: Dictionary = all.get(id, {})
	if f.is_empty():
		return ""
	if not f.slides.is_empty():
		var s: Dictionary = f.slides[clampi(i, 0, f.slides.size() - 1)]
		return String(s.text_pad) if pad and s.text_pad != "" else String(s.text)
	var order := ["simple_instruction"]
	if pad:
		order.push_front("simple_instruction_controller")
	if in_guide:
		order.push_front("simple_instruction_gameguide")
		if pad:
			order.push_front("simple_instruction_controller_gameguide")
	for label in order:
		if String(f.texts.get(label, "")) != "":
			return f.texts[label]
	return ""


## The slides that say or show something, their places in the record's list. OURS: one that names a key this game does not have
## is left out (the map's, the mount's).
func slides_of(id: int) -> Array:
	var out := []
	var f: Dictionary = all.get(id, {})
	for i in (f.slides as Array).size() if not f.is_empty() else 0:
		if (String(f.slides[i].text) != "" or int(f.slides[i].image) != 0) and _keys_known(f.slides[i].text):
			out.append(i)
	return out


## The text with its keys as the action bar shows them: the picture KeyNames names ("{icon:lmb, 2.0}") where `has_picture`
## (name) -> bool says the files read have it, else the binding in words (ui_controls.gd).
static func with_keys(text: String, storage, has_picture: Callable) -> String:
	var slots := keys_in(text)
	for slot in slots:
		var key := String(slots[slot])
		if key == "":
			continue
		var named := String(storage.text(KEY_NAMES, Controls.game_key(key))) if Controls.game_key(key) != "" else ""
		var shown := UiControls.shown(key)
		if named.begins_with("{icon:"):
			if bool(has_picture.call(named.trim_prefix("{icon:").get_slice(",", 0).trim_suffix("}").strip_edges())):
				shown = named
		elif named != "":
			shown = named
		text = text.replace("{%s}" % slot, shown)
	return text


## {name as written in the texts: the key}.
static func keys_in(text: String) -> Dictionary:
	var out := {}
	var from := text.find("{hotkey:")
	while from >= 0:
		var to := text.find("}", from)
		if to < 0:
			break
		var slot := text.substr(from + 1, to - from - 1)
		out[slot] = key_of(slot.trim_prefix("hotkey:"))
		from = text.find("{hotkey:", to)
	return out


static func key_of(hotkey: String) -> String:
	return MainTabs.key_text(String(KEYS.get(hotkey.to_lower(), hotkey)))


# Whether every key a text names does something here.
static func _keys_known(text: String) -> bool:
	return not keys_in(text).values().has("")


func can_tell(id: int) -> bool:
	var f: Dictionary = all[id]
	if f.title == "":
		return false
	if f.window:
		return not slides_of(id).is_empty()
	return text_of(id) != "" and _keys_known(text_of(id))


## Where a window of `size` stands in `area` (the screen's, or the anchor control's); `usual` is the dialog's own place.
## HYPOTHESIS, the one reading that puts every record that says something on the screen: -1 the usual place, 0 the middle,
## 1 the left or the top, 2 the right or the bottom, vecOffset inwards from there (3 and 4, in three records: the usual place).
static func place(f: Dictionary, size: Vector2, area: Rect2, usual: Vector2) -> Vector2:
	var at := usual + f.offset as Vector2
	var side := [int(f.across), int(f.down)]
	for i in 2:
		if PLACE.has(side[i]):
			var part: float = PLACE[side[i]]
			at[i] = area.position[i] + (area.size[i] - size[i]) * part + (-f.offset[i] if part == 1.0 else f.offset[i])
	return at
