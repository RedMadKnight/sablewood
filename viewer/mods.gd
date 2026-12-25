# Mods: folders of changed files laid over the game's (docs/13_mods.md). The installed game is
# only read; a mod lies in user://mods/<folder>/ :
#   mod.json                 {"name", "version", "game", "text"}, each may be missing
#   files/base/meta/<id> ... read in place of the game's file of the same path
#   patches/*.json           changed fields and texts of records, by name (core/src/game/patch.h)
#   rules.json               {"<rule>": value}: values of our own rules (rules.gd)
# Which are on, and in what order (the last wins): user://mods/order.json, a list of folders; or
# for one run --mods=<folder>,<folder> (--mods= turns all off). A folder not listed is off.
extends RefCounted

const DIR := "user://mods"
const ORDER := "order.json"
const FILES := "files"
const PATCHES := "patches"
const RULES := "rules.json"

static var _on = null        # the folders that are on, in order; null: not asked yet
static var _print = null     # their fingerprint
static var _plain_models := false   # none of them can change a model or a film (lay)

# The groups of records no model and no film is made from: conversations, balance tables, powers,
# quests, skill kits, texts, dialogs, recipes, affixes, reputations, paragon's nodes, boards and
# glyphs. Any other group may tell in a model.
const NOT_IN_MODELS := [12, 20, 29, 31, 39, 42, 46, 49, 104, 105, 106, 108, 111, 112]


## Every mod there is: [{"folder", "name", "version", "game", "text", "on"}], those chosen for the
## next start (order.json) first, in order.
static func all() -> Array:
	var chosen := _there(_json(DIR.path_join(ORDER)))
	var folders := chosen.duplicate()
	for d in DirAccess.get_directories_at(DIR) if DirAccess.dir_exists_absolute(DIR) else PackedStringArray():
		if not folders.has(d):
			folders.append(d)
	var out := []
	for d in folders:
		var about = _json(DIR.path_join(d).path_join("mod.json"))
		var m := {"folder": d, "name": d, "version": "", "game": "", "text": "", "on": chosen.has(d)}
		if about is Dictionary:
			for k in ["name", "version", "game", "text"]:
				if about.has(k):
					m[k] = str(about[k])
		out.append(m)
	return out


## The folders of the mods this run has on, in the order they are laid.
static func on() -> Array:
	if _on != null:
		return _on
	var asked = null
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mods="):
			asked = Array(a.trim_prefix("--mods=").split(",", false))
	if asked == null:
		asked = _json(DIR.path_join(ORDER))
	_on = _there(asked)
	return _on


# The folders of a list that are there, each once.
static func _there(asked) -> Array:
	var out := []
	for d in asked if asked is Array else []:
		var folder := str(d)
		if folder != folder.validate_filename() or not DirAccess.dir_exists_absolute(DIR.path_join(folder)):
			push_warning("mods: no folder %s" % DIR.path_join(folder))
		elif not out.has(folder):
			out.append(folder)
	return out


## Keeps the choice; it holds from the next start (what was read stays as it was read).
static func keep(folders: Array) -> bool:
	DirAccess.make_dir_recursive_absolute(DIR)
	var f := FileAccess.open(DIR.path_join(ORDER), FileAccess.WRITE)
	return f != null and f.store_string(JSON.stringify(folders))


## The rules' values the mods that are on give: [[folder, {rule: value}]], in order.
static func rules() -> Array:
	var out := []
	for d in on():
		var path := DIR.path_join(d).path_join(RULES)
		if not FileAccess.file_exists(path):
			continue
		var r = _json(path)
		if r is Dictionary:
			out.append([d, r])
		else:
			push_warning("mods: %s: rules.json does not read" % d)
	return out


## How the mods of a saved game (its folders, in order) differ from this run's: "" when they do
## not, else what to tell the player.
static func differ(saved: Array) -> String:
	var now := on()
	var was := saved.map(func(m): return str(m))
	if was == now:
		return ""
	var gone := was.filter(func(m): return not now.has(m))
	var added := now.filter(func(m): return not was.has(m))
	var out := PackedStringArray()
	if not gone.is_empty():
		out.append("Brakuje modów: %s." % ", ".join(gone))
	if not added.is_empty():
		out.append("Doszły mody: %s." % ", ".join(added))
	if out.is_empty():
		out.append("Mody są w innej kolejności: było %s, jest %s." % [", ".join(was), ", ".join(now)])
	return " ".join(out)


## Lays the mods that are on over the opened game: all their files, then all their patches. Returns what went wrong, a line each.
static func lay(storage, locale := "enus") -> PackedStringArray:
	var wrong := PackedStringArray()
	var patches := []
	var laid := false
	for d in on():
		var given := DIR.path_join(d).path_join(PATCHES)
		if DirAccess.dir_exists_absolute(given):
			var names := Array(DirAccess.get_files_at(given))
			names.sort()
			for n in names:
				if n.get_extension().to_lower() == "json":
					patches.append(["%s/%s" % [d, n], FileAccess.get_file_as_string(given.path_join(n))])
		var files := DIR.path_join(d).path_join(FILES)
		if not DirAccess.dir_exists_absolute(files):
			continue
		laid = true
		var r: Dictionary = storage.add_overlay(ProjectSettings.globalize_path(files))
		if r.is_empty():
			wrong.append("%s: %s" % [d, storage.get_error()])
			continue
		print("mods: %s: %d files, %d the game does not have, %d taken over from a mod before" % [d, r.files, r.unknown.size(), r.replaced.size()])
		for p in r.unknown.slice(0, 10):
			print("mods: %s: the game has no %s" % [d, p])
	storage.set_locale(locale)   # the store of records starts anew over the mods' files
	if not patches.is_empty():
		var not_made: PackedStringArray = storage.set_patches(patches)
		print("mods: %d patch files, %d changes cannot be made" % [patches.size(), not_made.size()])
		wrong.append_array(not_made)
	_plain_models = not laid and Array(storage.patched_groups()).all(func(g): return NOT_IN_MODELS.has(g))
	return wrong


## True when the models and films made without mods hold with those that are on too (after lay()).
static func plain_models() -> bool:
	return on().is_empty() or _plain_models


## Of the folders kept for sets of mods in `dir` (their names have "_m" and a fingerprint), all but
## the `most` used last are taken away with what we worked out in them; `now` is marked as used.
static func drop_old_kept(dir: String, now: String, most: int) -> void:
	var f := FileAccess.open(dir.path_join(now).path_join("used"), FileAccess.WRITE)
	if f != null:
		f.store_string(str(int(Time.get_unix_time_from_system())))
		f.close()
	var name_of := RegEx.create_from_string("_r\\d+_m[0-9a-f]{12}$")
	var kept := []
	for d in DirAccess.get_directories_at(dir):
		if d != now and name_of.search(d) != null:
			var used := dir.path_join(d).path_join("used")
			kept.append([int(FileAccess.get_file_as_string(used)) if FileAccess.file_exists(used) else 0, d])
	kept.sort()
	while kept.size() > maxi(0, most - 1):
		var old := dir.path_join(kept.pop_front()[1])
		for n in DirAccess.get_files_at(old):
			DirAccess.remove_absolute(old.path_join(n))
		DirAccess.remove_absolute(old)
		print("mods: %s is no longer used, taken away" % old)


## Short text that changes with the mods on, their order and their files ("" with none): kept
## results of reading the game's files go by it, so none made with a mod is used without it.
static func fingerprint() -> String:
	if _print != null:
		return _print
	_print = ""
	var seen := PackedStringArray()
	for d in on():
		seen.append(d)
		_sizes(DIR.path_join(d), seen)
	if not seen.is_empty():
		_print = "\n".join(seen).sha256_text().left(12)
	return _print


static func _sizes(dir: String, seen: PackedStringArray) -> void:
	for n in DirAccess.get_files_at(dir):
		var p := dir.path_join(n)
		var f := FileAccess.open(p, FileAccess.READ)
		seen.append("%s %d %d" % [p, f.get_length() if f != null else -1, FileAccess.get_modified_time(p)])
	for n in DirAccess.get_directories_at(dir):
		_sizes(dir.path_join(n), seen)


static func _json(path: String):
	return JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
