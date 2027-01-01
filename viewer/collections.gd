extends RefCounted
# What the hero collects and shows of himself: the lore he found (LoreDefinition, group 59), his emotes (118) and their places on the
# action wheel, his title's two parts (PlayerTitleDefinition, 120) and his emblem (121).
#
#   var d := Collections.read(storage)      on the worker
#   var c := Collections.new(); c.take(d); c.rewards = rewards      (player_rewards.gd: titles and emblems that were earned)
#   c.learn(lore) -> bool                    true when it is new; c.lore_of_talk(conversation) -> its lore or -1
#   c.owned("title" | "emblem" | "emote") -> [sno, ...]
#
# FROM THE RECORDS. A lore's text and voice are its snoConversation; its name stands in the list "Lore" under the record's name; it is
# there in the seasons of tRequirementsToBeActive (none: always). A book is a sign (SignGizmoData.snoLore). GlobalEmotes.arInitialEmotes
# and GlobalEmblems.arInitialEmblems are everyone's from the start. GlobalUIData.tSocialWheelSlotDefault_<wheel>_<place>: three wheels of
# eight, actionType 2 an emote (each such slot names one); the others are party, trade, chat, pets of the shop: not here.
# OURS: what is collected is kept in the hero's save (the game's server does it); one emblem and two halves of a title are worn at once.

signal changed

const Rules = preload("res://viewer/rules.gd")
const LORE := 59
const EMOTES := 118
const TITLES := 120
const EMBLEMS := 121
const GLOBALS := 21
const WHEELS := 3
const PLACES := 8
const SLOT_EMOTE := 2

var lore := {}            # sno -> {key, name, conv, icon}
var emotes := {}          # sno -> {name, power, normal, hover, disabled}
var titles := {}          # sno -> {name, suffix, seasonal, prestige}
var emblems := {}         # sno -> {name, small, large}
var first_emotes: Array = []
var first_emblems: Array = []
var wheel_first := {}     # wheel * PLACES + place -> emote
var _by_talk := {}
var rewards = null

var known := {}           # lore -> the time it was found
var wheel := {}           # place -> emote, as the player set it
var prefix := -1
var suffix := -1
var emblem := -1
var more := {"title": {}, "emblem": {}, "emote": {}}      # what came by other ways than the achievements

var seen := {"title": {}, "emblem": {}}      # those looked at already (pips.gd)
var _seen_from := false                      # whether `seen` was ever begun: what was owned before counts as seen


static func read(st) -> Dictionary:
	var out := {"lore": {}, "emotes": {}, "titles": {}, "emblems": {}, "first_emotes": [], "first_emblems": [], "wheel": {}}
	var season := Rules.text("vendors.season", "Eternal")
	var names := {}
	for e in st.toc_entries(42):
		if String(e.name) == "Lore":
			names = st.texts(int(e.id))
			break
	for e in st.toc_entries(LORE):
		var r = _record(st, int(e.id))
		if not (r is Dictionary) or _sno(r.get("snoConversation")) <= 0 or not names.has(String(e.name)):
			continue
		var when: Array = (r.get("tRequirementsToBeActive") as Dictionary).get("arSeasons", []) if r.get("tRequirementsToBeActive") is Dictionary else []
		if not when.is_empty() and not when.any(func(s): return s is Dictionary and String(s.get("name", "")) == season):
			continue
		out.lore[int(e.id)] = {"key": String(e.name), "name": String(names[String(e.name)]), "conv": _sno(r.snoConversation), "icon": int(r.get("hLoreIcon", 0))}
	for e in st.toc_entries(EMOTES):
		var r = _record(st, int(e.id))
		if r is Dictionary and _sno(r.get("snoPower")) > 0:
			out.emotes[int(e.id)] = {"name": String(st.text(int(e.id), "Name")), "power": _sno(r.snoPower), "normal": int(r.get("hImageNormal", 0)),
				"hover": int(r.get("hImageHover", 0)), "disabled": int(r.get("hImageDisabled", 0))}
	for e in st.toc_entries(TITLES):
		var name := String(st.text(int(e.id), "Name"))
		if name == "":
			continue
		var r = _record(st, int(e.id))
		if r is Dictionary:
			out.titles[int(e.id)] = {"name": name, "suffix": String(e.name).begins_with("suffix"), "seasonal": int(r.get("bIsSeasonal", 0)) != 0, "prestige": int(r.get("bIsPrestigeTitle", 0)) != 0}
	for e in st.toc_entries(EMBLEMS):
		var r = _record(st, int(e.id))
		if r is Dictionary and int(r.get("hLargeIcon", 0)) != 0:
			out.emblems[int(e.id)] = {"name": String(st.text(int(e.id), "Name")), "small": int(r.get("hSmallIcon", 0)), "large": int(r.hLargeIcon)}
	for e in st.toc_entries(GLOBALS):
		if not (String(e.name) in ["emotes", "emblems", "ui"]):
			continue
		var g = _record(st, int(e.id))
		for p in (g.get("ptContent", []) if g is Dictionary else []):
			for x in p.get("arInitialEmotes", []):
				out.first_emotes.append(_sno(x))
			for x in p.get("arInitialEmblems", []):
				out.first_emblems.append(_sno(x))
			_slots(p, out.wheel)
	return out


static func _slots(v, into: Dictionary) -> void:
	if v is Dictionary:
		for k in v:
			if String(k).begins_with("tSocialWheelSlotDefault_") and v[k] is Dictionary:
				var at := String(k).trim_prefix("tSocialWheelSlotDefault_").split("_")
				if int(v[k].get("actionType", 0)) == SLOT_EMOTE and _sno(v[k].get("snoEmote")) > 0:
					into[int(at[0]) * PLACES + int(at[1])] = _sno(v[k].snoEmote)
			else:
				_slots(v[k], into)
	elif v is Array:
		for x in v:
			_slots(x, into)


## The lore a thing of the world gives, -1 for none. On the worker.
static func lore_of_actor(st, actor: int) -> int:
	var r = _record(st, actor)
	for g in (r.get("ptGizmoData", []) if r is Dictionary and r.get("ptGizmoData") is Array else []):
		if g is Dictionary and _sno(g.get("snoLore")) > 0:
			return _sno(g.snoLore)
	return -1


## What a product of the shop is: {"emote": sno, "emblem": sno}, those it has. On the worker.
static func of_product(st, product: int) -> Dictionary:
	var out := {}
	var r = _record(st, product)
	if r is Dictionary:
		for f in [["emote", "snoEmote"], ["emblem", "snoEmblem"], ["title", "snoPlayerTitle"]]:
			if _sno(r.get(f[1])) > 0:
				out[f[0]] = _sno(r.get(f[1]))
	return out


## The lines of a lore's conversation, in the order of their numbers (HYPOTHESIS: they are said in it).
static func words(st, conv: int) -> String:
	var t = st.texts(conv)
	var by := {}
	for k in (t if t is Dictionary else {}):
		if String(k).begins_with("Line"):
			var n := int(String(k).trim_prefix("Line").get_slice(".", 0))
			if not by.has(n) or String(k).length() < String(by[n][0]).length():
				by[n] = [k, t[k]]
	var order := by.keys()
	order.sort()
	return "\n\n".join(order.map(func(n): return String(by[n][1])))


# null for a record the files do not hold (some emotes and emblems stand in the list alone).
static func _record(st, id: int):
	var j := String(st.record_json(id)) if id > 0 else ""
	return JSON.parse_string(j) if j != "" else null


static func _sno(v) -> int:
	if v is Dictionary:
		return int(v.get("sno", -1))
	return int(v) if v is float or v is int else -1


func take(d: Dictionary) -> void:
	lore = d.lore
	emotes = d.emotes
	titles = d.titles
	emblems = d.emblems
	first_emotes = d.first_emotes
	first_emblems = d.first_emblems
	wheel_first = d.wheel
	for id in lore:
		_by_talk[int(lore[id].conv)] = id
	_begin_seen()


func lore_of_talk(conv: int) -> int:
	return int(_by_talk.get(conv, -1))


func learn(id: int) -> bool:
	if not lore.has(id) or known.has(id):
		return false
	known[id] = int(Time.get_unix_time_from_system())
	changed.emit()
	return true


func _begin_seen() -> void:
	if _seen_from or titles.is_empty():
		return
	_seen_from = true
	for kind in seen:
		for sno in owned(kind):
			seen[kind][sno] = true


## What the hero owns and has not looked at.
func fresh(kind: String) -> Array:
	return owned(kind).filter(func(s): return not seen[kind].has(s)) if _seen_from and seen.has(kind) else []


func is_new(kind: String, sno: int) -> bool:
	return _seen_from and seen.has(kind) and not seen[kind].has(sno) and owned(kind).has(sno)


func look(kind: String, sno: int) -> void:
	if is_new(kind, sno):
		seen[kind][sno] = true
		changed.emit()


func gain(kind: String, sno: int) -> void:
	if more.has(kind):
		more[kind][sno] = true
		changed.emit()


func owned(kind: String) -> Array:
	var all: Dictionary = {"title": titles, "emblem": emblems, "emote": emotes}[kind]
	if Rules.flag("collections.all", false):
		return all.keys()
	var out: Array = {"title": [], "emblem": first_emblems, "emote": first_emotes}[kind].duplicate()
	for sno in (rewards.of(kind) if rewards != null else []) + (more[kind] as Dictionary).keys():
		if not out.has(sno):
			out.append(sno)
	return out.filter(func(s): return all.has(s))


## Wears a title's half, or an emblem; the one worn already is taken off (an emblem stays till another is chosen).
func wear(kind: String, sno: int) -> void:
	if not owned(kind).has(sno):
		return
	if kind == "emblem":
		emblem = sno
	elif kind == "title":
		if titles[sno].suffix:
			suffix = -1 if suffix == sno else sno
		else:
			prefix = -1 if prefix == sno else sno
	changed.emit()


## The hero's whole title, the halves as the records name them.
func title(shown: Callable) -> String:
	var out := []
	for s in [prefix, suffix]:
		if titles.has(s):
			out.append(shown.call(String(titles[s].name)))
	return " ".join(out)


func worn_emblem() -> int:
	return emblem if emblems.has(emblem) else (int(first_emblems[0]) if not first_emblems.is_empty() else -1)


func emote_at(place: int) -> int:
	return int(wheel.get(place, wheel_first.get(place, -1)))


func put_emote(place: int, sno: int) -> void:
	if place >= 0 and place < WHEELS * PLACES and (sno < 0 or owned("emote").has(sno)):
		wheel[place] = sno
		changed.emit()


func to_save() -> Dictionary:
	var out := {"known": {}, "wheel": {}, "prefix": prefix, "suffix": suffix, "emblem": emblem, "more": {}}
	if _seen_from:
		out["seen"] = {"title": seen.title.keys(), "emblem": seen.emblem.keys()}
	for k in known:
		out.known[str(k)] = known[k]
	for k in wheel:
		out.wheel[str(k)] = wheel[k]
	for k in more:
		out.more[k] = (more[k] as Dictionary).keys()
	return out


func from_save(d: Dictionary) -> void:
	known = {}
	wheel = {}
	for k in (d.get("known") if d.get("known") is Dictionary else {}):
		known[int(k)] = int(d.known[k])
	for k in (d.get("wheel") if d.get("wheel") is Dictionary else {}):
		wheel[int(k)] = int(d.wheel[k])
	prefix = int(d.get("prefix", -1))
	suffix = int(d.get("suffix", -1))
	emblem = int(d.get("emblem", -1))
	for k in more:
		more[k] = {}
		for s in (d.more.get(k, []) if d.get("more") is Dictionary else []):
			more[k][int(s)] = true
	_seen_from = d.get("seen") is Dictionary
	for k in seen:
		seen[k] = {}
		for s in (d.seen.get(k, []) if _seen_from else []):
			seen[k][int(s)] = true
	_begin_seen()
