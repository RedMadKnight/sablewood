# The game in progress, kept on disk: one file per character under user://saves/, and one for
# what all the characters share (the account).
#
#   const SaveGame = preload("res://viewer/save_game.gd")
#   SaveGame.list() -> Array            every character: {slot, name, actor, class_sno, female, style,
#                                       seasonal, hardcore, solo, level, quest, phase, world, started,
#                                       created, saved_at} (for the menu's character list)
#   SaveGame.create(hero) -> String     a new character's file (its "hero" part); the slot, "" on failure
#   SaveGame.load(slot) -> Dictionary   reads it and makes it the game in play; {} when it cannot be
#                                       read (last_error says why; nothing in play then)
#   SaveGame.save(slot := "", why := "") -> bool   writes the game in play ("" = the slot in play)
#   SaveGame.delete(slot) -> bool
#   SaveGame.close()                    nothing in play any more (nothing is saved after it)
#
# OURS as a whole (the game keeps its heroes on its servers; nothing in its files says how): the
# layout is our own, described in opisy/zapis_gry.md, and the field names are ours.
#
# A file is JSON: {"format": 2, "saves": <how many times it was written>, "parts": {name: {...}}}.
# Each system keeps its own part and says so itself:
#   SaveGame.attach("bag", inventory) -> bool
# The object gives its part with to_save() -> Dictionary and takes it with from_save(d). attach()
# hands the saved part over at once when the file has one (true), and from then on save() asks the
# object for it. A part whose object is gone, or whose to_save() gives {}, stays in the file as it
# was read: a save from the menu does not lose the bag, a save during a cutscene does not move the
# hero. Every from_save() reads each field with a default (a field the part lacks is the starting
# state) and makes whole numbers whole again (JSON gives every number back as a real one).
#
# A hero's parts (hero_<number>.save), each written by the file named:
#   hero    hero_custom.gd   who he is and how he looks; this file adds "created" (when the file
#                            was made), "played" (seconds played) and "mods" (the folders of the
#                            mods it was last played with, in order)
#   place   this file        "death": where the hero fell {world, x, y, z} (note_death)
#   bag     inventory.gd     worn things, the bag's cells, healing charges (a thing: items.gd)
#   shops   vendors.gd       what is left of each shop's goods, the buy-back row
#   skills, quests, renown, found, looks, world, hud: their own files' (opisy/zapis_gry.md p. 2)
# Parts still attached under the names they had before the description, by files that keep their
# to_save as it was: body (hero.gd: level, life, place, facing), campaign (prologue.gd), map
# (hud.gd), objects (ambient.gd). summary() reads the level, the quest and the world from them.
# Records are named by their ids (SNO) only: never by a name, never by a node's path.
#
# The account's parts (account.save), common to all heroes:
#   purse        inventory.gd   the currencies (inventory.purse())
#   stash, crafters, looks_known   vendors.gd (account_field())
#   hero_counts  this file      {hero's slot: the "saves" of his file when the two were last
#                               written together}
#   SaveGame.account() -> Dictionary                   the account's file as read ({format, saves, parts})
#   SaveGame.account_part(name) -> Dictionary          one part of it, made empty when it has none
#   SaveGame.attach_account(name, obj) -> bool         as attach(), for a part of the account
#   SaveGame.save_account(why := "") -> bool           (save() does it too)
#   SaveGame.partition() -> Dictionary                 the account's parts, for callers that keep a
#                                                      field of their own there without a keeper
#
# On disk the JSON stands after one line of its own check, {"bytes", "sha256"}: a file cut short
# or changed does not pass it and is not read. A file is written whole to "<slot>.save.tmp" and
# then renamed over the old one, which is kept as "<slot>.save.bak" and read when the newest file
# does not pass.
#
# A file of another format than FORMAT is not read (no older layout is brought up): its hero is
# not in the list and its file is left as it is.
extends RefCounted

const Mods = preload("res://viewer/mods.gd")
const FORMAT := 2                    # OURS: the layout of opisy/zapis_gry.md
const EXT := ".save"
const ACCOUNT_SLOT := "account"      # the account's file is account.save: no hero's slot has this name

const DEFAULT_DIR := "user://saves"
static var dir := DEFAULT_DIR     # the checks point it elsewhere
static var current := ""             # the slot in play ("": none, save() does nothing)
static var state := {}               # its file's content, as last read or written
static var last_error := ""
static var _givers := {}             # part -> WeakRef of the object with to_save / from_save
static var _played_from := 0         # the clock (msec) when the slot in play was loaded or last saved
static var _acct := {}               # the account, once read
static var _acct_dir := ""           # the folder it was read from
static var _acct_givers := {}        # account part -> WeakRef


static func path_of(slot: String) -> String:
	return dir.path_join(slot.validate_filename() + EXT)


# ---- the game in play ---------------------------------------------------------------------------

## Reads `slot` and makes it the game in play. {} when it cannot be read (last_error).
static func load(slot: String) -> Dictionary:
	close()
	var body := read(slot)
	if body.is_empty():
		return {}
	# A save that was cut between the hero's file and the account's (the account's hero_counts
	# holds the hero file's count it was last written with). The hero's file is then one save ahead
	# of the account: the file kept before it matches the account and is played, and the pair is
	# written at once, so no thing or gold is in both files or in neither.
	var paired = _hero_counts().get(slot)
	var torn: bool = paired != null and int(body.get("saves", 0)) == int(paired) + 1
	if torn:
		var keep := last_error
		var before := _read_file(path_of(slot) + ".bak")
		last_error = keep
		if not before.is_empty() and int(before.get("saves", 0)) == int(paired):
			print("save: %s: its last save was cut before the account was written; the save before it is played" % slot)
			body = before
		else:
			push_warning("save: %s is one save ahead of the account and the save before it does not match; played as it is" % slot)
			torn = false
	current = slot
	state = body
	_played_from = Time.get_ticks_msec()
	if torn:
		save(slot, "mended after a cut save")
	return body


static func close() -> void:
	current = ""
	state = {}
	_givers = {}
	_acct_givers = {}


## The saved part of that name of the game in play ({} when none).
static func part(name: String) -> Dictionary:
	var p = (state.get("parts", {}) as Dictionary).get(name) if state.get("parts") is Dictionary else null
	return p if p is Dictionary else {}


static func has_part(name: String) -> bool:
	return not part(name).is_empty()


## `obj` keeps the part `name`: it takes the saved one now (true when the file has it) and gives
## its own at every save. With no game in play nothing happens (false).
static func attach(name: String, obj: Object, restore := true) -> bool:
	if current == "" or obj == null:
		return false
	_givers[name] = weakref(obj)
	if restore and has_part(name) and obj.has_method("from_save"):
		obj.from_save(part(name).duplicate(true))
		return true
	return false


## Writes the game in play (or `slot`): each attached object's part, the others as they were.
static func save(slot := "", why := "") -> bool:
	last_error = ""
	if slot == "":
		slot = current
	if slot == "":
		last_error = "no game in play"
		return false
	var body: Dictionary = state if slot == current and not state.is_empty() else read(slot)
	if body.is_empty():
		body = _blank()
	if not (body.get("parts") is Dictionary):
		body["parts"] = {}
	var parts: Dictionary = body.parts
	# what this file itself keeps in two of the parts stays when their objects give them anew
	var own_hero := _own_fields(parts.get("hero"), ["created", "played"])
	var own_place := _own_fields(parts.get("place"), ["death"])
	var given := []
	if slot == current:
		for name in _givers:
			var obj = (_givers[name] as WeakRef).get_ref()
			if obj == null or not is_instance_valid(obj) or not obj.has_method("to_save"):
				continue
			var d = obj.to_save()
			if d is Dictionary and not d.is_empty():
				parts[name] = d
				given.append(name)
	_put_own(parts, "hero", own_hero)
	_put_own(parts, "place", own_place)
	if slot == current:
		_count_time(parts)
	body["format"] = FORMAT
	body["saves"] = int(body.get("saves", 0)) + 1
	if not _write(slot, body):
		return false
	if slot == current:
		state = body
	# the account is the second file of every hero's save: his file's count goes along (load())
	_hero_counts()[slot] = int(body.saves)
	save_account(why)
	print("save: %s written (%s): %s" % [slot, why if why != "" else "asked", ", ".join(given) if not given.is_empty() else "no part changed"])
	return true


# The fields `names` of a part, as they stand ({} when the part has none of them).
static func _own_fields(p, names: Array) -> Dictionary:
	var out := {}
	if p is Dictionary:
		for k in names:
			if p.has(k):
				out[k] = p[k]
	return out


# Puts them back into the part where it lacks them (the part is made when it is not there).
static func _put_own(parts: Dictionary, name: String, own: Dictionary) -> void:
	if own.is_empty():
		return
	if not (parts.get(name) is Dictionary):
		parts[name] = {}
	for k in own:
		if not (parts[name] as Dictionary).has(k):
			parts[name][k] = own[k]


# ---- what this file keeps itself ----------------------------------------------------------------

## Seconds this hero has been played ("played" of the hero part), the time since the last save included.
static func time_played() -> int:
	var t := int(part("hero").get("played", 0))
	return t + (maxi(0, Time.get_ticks_msec() - _played_from) / 1000 if current != "" else 0)


# The time since the last count goes into the hero part's "played".
static func _count_time(parts: Dictionary) -> void:
	if not (parts.get("hero") is Dictionary):
		parts["hero"] = {}
	var now := Time.get_ticks_msec()
	parts.hero["played"] = int(parts.hero.get("played", 0)) + maxi(0, now - _played_from) / 1000
	_played_from = now
	parts.hero["mods"] = Mods.on().duplicate()


## How the mods the game in play was last played with differ from this run's, "" when they do not
## or the file does not say (one written before mods were noted).
static func mods_differ() -> String:
	var was = part("hero").get("mods")
	return Mods.differ(was) if was is Array else ""


## Where and in which world the hero fell: the place part's "death" {world, x, y, z}, written at
## the next save. A world of 0 or less takes the note away (he is up again).
static func note_death(sno_world: int, at: Vector3) -> void:
	if current == "":
		return
	if not (state.get("parts") is Dictionary):
		state["parts"] = {}
	var parts: Dictionary = state.parts
	if not (parts.get("place") is Dictionary):
		parts["place"] = {}
	if sno_world <= 0:
		(parts.place as Dictionary).erase("death")
	else:
		parts.place["death"] = {"world": sno_world, "x": at.x, "y": at.y, "z": at.z}


# ---- the account --------------------------------------------------------------------------------

## The account's file as read: {format, saves, parts} (read once for a folder; a missing or
## unreadable file, or one of another format, gives a blank one).
static func account() -> Dictionary:
	if _acct.is_empty() or _acct_dir != dir:
		var keep := last_error
		_acct = {}
		for end in ["", ".bak"]:
			_acct = _read_file(path_of(ACCOUNT_SLOT) + end)
			if not _acct.is_empty():
				break
		last_error = keep
		if _acct.is_empty():
			_acct = {"format": FORMAT, "saves": 0, "parts": {}}
		_acct_dir = dir
		# the counts are whole numbers again (JSON gave them back as real ones)
		var counts = (_acct.get("parts", {}) as Dictionary).get("hero_counts") if _acct.get("parts") is Dictionary else null
		if counts is Dictionary:
			for k in counts:
				counts[k] = int(counts[k])
	if not (_acct.get("parts") is Dictionary):
		_acct["parts"] = {}
	return _acct


## One part of the account, made empty when the account has none of that name. What is put into
## it is written at the next save unless the part has a keeper (attach_account), whose own it is.
static func account_part(name: String) -> Dictionary:
	var parts: Dictionary = account().parts
	if not (parts.get(name) is Dictionary):
		parts[name] = {}
	return parts[name]


## The account's parts as one Dictionary ({name: part}). The account is one for all heroes: the
## argument is not used (callers written for an account in several shares still pass it).
static func partition(_id := -1) -> Dictionary:
	return account().parts


# hero's slot -> the "saves" of his file when it and the account were last written together.
static func _hero_counts() -> Dictionary:
	return account_part("hero_counts")


## `obj` keeps the account's part `name` (to_save / from_save, as attach()).
static func attach_account(name: String, obj: Object, restore := true) -> bool:
	if current == "" or obj == null:
		return false
	_acct_givers[name] = weakref(obj)
	var p = (account().parts as Dictionary).get(name)
	if restore and p is Dictionary and not (p as Dictionary).is_empty() and obj.has_method("from_save"):
		obj.from_save((p as Dictionary).duplicate(true))
		return true
	return false


static func save_account(_why := "") -> bool:
	var a := account()
	var parts: Dictionary = a.parts
	if current != "":
		for name in _acct_givers:
			var obj = (_acct_givers[name] as WeakRef).get_ref()
			if obj == null or not is_instance_valid(obj) or not obj.has_method("to_save"):
				continue
			var d = obj.to_save()
			if d is Dictionary and not d.is_empty():
				parts[name] = d
	a["format"] = FORMAT
	a["saves"] = int(a.get("saves", 0)) + 1
	return _write(ACCOUNT_SLOT, a)


# ---- the files ----------------------------------------------------------------------------------

## A new character: its file with the "hero" part (hero_custom.gd to_save). The slot, "" on failure.
static func create(hero: Dictionary) -> String:
	DirAccess.make_dir_recursive_absolute(dir)
	var n := 1
	while FileAccess.file_exists(path_of("hero_%04d" % n)) or FileAccess.file_exists(path_of("hero_%04d" % n) + ".bak"):
		n += 1
	var slot := "hero_%04d" % n
	var body := _blank()
	body.parts["hero"] = hero.duplicate(true)
	_stamp(body.parts.hero)
	body.parts.hero["mods"] = Mods.on().duplicate()
	return slot if _write(slot, body) else ""


# A new hero's "created" and "played", where his part has none.
static func _stamp(hero: Dictionary, at := -1) -> void:
	if not hero.has("created"):
		hero["created"] = at if at >= 0 else int(Time.get_unix_time_from_system())
	if not hero.has("played"):
		hero["played"] = 0


## Every character with a readable file, the oldest first.
static func list() -> Array:
	var out := []
	var keep := last_error
	for slot in slots():
		var body := read(slot)
		if body.is_empty():
			print("save: %s is left out of the list: %s" % [slot, last_error])
			continue
		out.append(summary(slot, body))
	last_error = keep
	out.sort_custom(func(a, b): return [int(a.created), String(a.slot)] < [int(b.created), String(b.slot)])
	return out


## The heroes' slots that have a file (the newest or the one kept before it).
static func slots() -> Array:
	var seen := {}
	var d := DirAccess.open(dir)
	if d != null:
		for f in d.get_files():
			for end in [EXT, EXT + ".bak"]:
				if f.ends_with(end) and f.trim_suffix(end) != ACCOUNT_SLOT:
					seen[f.trim_suffix(end)] = true
	var out := seen.keys()
	out.sort()
	return out


## What the character list shows of a save. The level, the quest and the world come from the
## parts that hold them today (body, campaign); "phase" is not told any more (-1: the quest
## book's layout is its own file's); "saved_at" is the file's own time.
static func summary(slot: String, body: Dictionary) -> Dictionary:
	var parts: Dictionary = body.get("parts", {})
	var hero: Dictionary = parts.get("hero", {}) if parts.get("hero") is Dictionary else {}
	var b: Dictionary = parts.get("body", {}) if parts.get("body") is Dictionary else {}
	var c: Dictionary = parts.get("campaign", {}) if parts.get("campaign") is Dictionary else {}
	return {"slot": slot, "name": String(hero.get("name", "")), "actor": int(hero.get("actor", -1)),
		"class_sno": int(hero.get("class_sno", 0)), "female": bool(hero.get("female", false)),
		"style": hero.get("style", {}) if hero.get("style") is Dictionary else {},
		"seasonal": bool(hero.get("seasonal", false)), "hardcore": bool(hero.get("hardcore", false)),
		"solo": bool(hero.get("solo", false)), "level": maxi(1, int(b.get("level", hero.get("level", 1)))),
		"quest": int(c.get("quest", -1)), "phase": -1, "world": int(c.get("world", -1)),
		"started": not c.is_empty(), "created": int(hero.get("created", 0)),
		"saved_at": int(FileAccess.get_modified_time(path_of(slot))) if FileAccess.file_exists(path_of(slot)) else 0}


static func delete(slot: String) -> bool:
	var had := false
	for end in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(path_of(slot) + end):
			had = DirAccess.remove_absolute(path_of(slot) + end) == OK or had
	if slot == current:
		close()
	if _hero_counts().erase(slot):
		save_account("a character deleted")
	return had


## The content of a slot's file, {} when neither it nor the one kept before it can be read
## (last_error names what is wrong with the newest). Changes nothing in play.
static func read(slot: String) -> Dictionary:
	last_error = ""
	var first := ""
	for end in ["", ".bak"]:
		var body := _read_file(path_of(slot) + end)
		if not body.is_empty():
			if end != "":
				print("save: %s: %s; the file kept before it is read" % [slot, first])
			last_error = ""
			return body
		if first == "":
			first = last_error
	last_error = first
	return {}


static func _blank() -> Dictionary:
	return {"format": FORMAT, "saves": 0, "parts": {}}


static func _parse(text: String):
	var j := JSON.new()   # (JSON.parse_string writes an error to the log; a bad file is no error of ours)
	return j.data if j.parse(text) == OK else null


static func _read_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		last_error = "no file"
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		last_error = "cannot open (%s)" % error_string(FileAccess.get_open_error())
		return {}
	var raw := f.get_buffer(f.get_length())
	f.close()
	var nl := raw.find(10)
	if nl < 0:
		last_error = "cut short: no body"
		return {}
	var head = _parse(raw.slice(0, nl).get_string_from_utf8())
	if not (head is Dictionary) or not head.has("bytes") or not head.has("sha256"):
		last_error = "not a save file"
		return {}
	var rest := raw.slice(nl + 1)
	if rest.size() != int(head.get("bytes", -1)):
		last_error = "cut short or changed: %d bytes of %d" % [rest.size(), int(head.get("bytes", -1))]
		return {}
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update(rest)
	if hc.finish().hex_encode() != String(head.get("sha256", "")):
		last_error = "changed: the body's checksum differs"
		return {}
	var body = _parse(rest.get_string_from_utf8())
	if not (body is Dictionary):
		last_error = "the body is not readable"
		return {}
	var format = body.get("format")
	if not (format is float or format is int) or int(format) != FORMAT:
		last_error = "another format (%s; this build reads %d only)" % [str(format), FORMAT]
		return {}
	body["format"] = FORMAT
	body["saves"] = int(body.get("saves", 0))
	if not (body.get("parts") is Dictionary):
		body["parts"] = {}
	return body


# The whole file beside the old one, then in its place; the old one is kept as .bak. Numbers are
# written with all their digits, so a real number is read back as it was.
static func _write(slot: String, body: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(dir)
	var path := path_of(slot)
	var text := JSON.stringify(body, "", true, true).to_utf8_buffer()
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update(text)
	var head := JSON.stringify({"bytes": text.size(), "sha256": hc.finish().hex_encode()})
	var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if f == null:
		last_error = "cannot write %s (%s)" % [path + ".tmp", error_string(FileAccess.get_open_error())]
		return false
	f.store_buffer((head + "\n").to_utf8_buffer())
	f.store_buffer(text)
	f.flush()
	var bad := f.get_error() != OK
	f.close()
	if bad:
		last_error = "writing %s failed" % (path + ".tmp")
		DirAccess.remove_absolute(path + ".tmp")
		return false
	if FileAccess.file_exists(path):
		if FileAccess.file_exists(path + ".bak"):
			DirAccess.remove_absolute(path + ".bak")
		DirAccess.rename_absolute(path, path + ".bak")
	if DirAccess.rename_absolute(path + ".tmp", path) != OK:
		last_error = "cannot put %s in place" % path
		return false
	return true


## The old character list (user://heroes.json, hero_select.gd) taken over once: each entry becomes
## a new character's file (its name, actor, look and flags the "hero" part, its level the "body"
## part's). The list itself is left as it is; a mark in the folder says it was read.
static func import_heroes(path: String) -> int:
	var mark := dir.path_join("heroes_imported")
	if FileAccess.file_exists(mark) or not FileAccess.file_exists(path):
		return 0
	var v = _parse(FileAccess.get_file_as_string(path))
	var n := 0
	if v is Array:
		for h in v:
			if not (h is Dictionary):
				continue
			var hero := {}
			for k in ["name", "actor", "female", "style", "seasonal", "hardcore", "solo"]:
				if h.has(k):
					hero[k] = h[k]
			_stamp(hero, int(Time.get_unix_time_from_system()) + n)   # the list's order kept
			var body := _blank()
			body.parts["hero"] = hero
			if h.has("level"):
				body.parts["body"] = {"level": int(h.level)}
			var i := 1
			while FileAccess.file_exists(path_of("hero_%04d" % i)) or FileAccess.file_exists(path_of("hero_%04d" % i) + ".bak"):
				i += 1
			if _write("hero_%04d" % i, body):
				n += 1
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(mark, FileAccess.WRITE)
	if f != null:
		f.store_string("%d heroes of %s\n" % [n, path])
	print("save: %d heroes taken over from %s" % [n, path])
	return n
