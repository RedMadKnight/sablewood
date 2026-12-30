extends RefCounted
# Our own rules: every value the game's data does not give (marked "ours" in the code) is read
# here by name, so it can be changed without touching the code.
#
#   const Rules = preload("res://viewer/rules.gd")   (in the file that asks)
#   Rules.num("loot.gold_chance", 0.6)      a number
#   Rules.flag("loot.items_to_bag", true)   a yes/no
#   Rules.text("save.folder", "saves")      a text
#
# The value is, in this order: the user's own (user://rules.json, written by the DevTools screen
# "Reguły własne"), that of a mod that is on (mods.gd: rules.json; the last mod wins), the project's (res://viewer/rules_default.json: value, description, bounds),
# then the default the caller passes. A name the project's file does not list yet is still
# shown in DevTools once it has been asked for (with the caller's default), so a rule can be
# added in the code first and described in the file after.
#
# Names are "<section>.<rule>"; the section groups the rules on the screen.

const Mods = preload("res://viewer/mods.gd")
const DEFAULTS := "res://viewer/rules_default.json"
const USER := "user://rules.json"

static var _loaded := false
static var _known := {}     # name -> {value, text, min, max, step}
static var _own := {}       # name -> the user's value
static var _asked := {}     # name -> default, for names not in the project's file
static var _now := {}       # name -> value for this run alone (for_now), before all others
static var _lock := Mutex.new()


static func _load() -> void:
	_lock.lock()
	if not _loaded:
		_loaded = true
		var d = JSON.parse_string(FileAccess.get_file_as_string(DEFAULTS)) if FileAccess.file_exists(DEFAULTS) else null
		if d is Dictionary:
			for k in d:
				if d[k] is Dictionary and d[k].has("value"):
					_known[String(k)] = d[k]
		for m in Mods.rules():
			_take(m[0], m[1])
		var u = JSON.parse_string(FileAccess.get_file_as_string(USER)) if FileAccess.file_exists(USER) else null
		if u is Dictionary:
			_own = u
	_lock.unlock()


# A mod's values stand in place of the project's: {name: value}, of the same kind; others are told.
static func _take(mod: String, values: Dictionary) -> void:
	for k in values:
		if not _known.has(k):
			push_warning("mods: %s: rules.json: no rule %s" % [mod, k])
		elif typeof(values[k]) != typeof(_known[k].value):
			push_warning("mods: %s: rules.json: %s is to be a %s" % [mod, k, type_string(typeof(_known[k].value))])
		else:
			_known[k].value = values[k]
			_known[k]["text"] = "[mod: %s] %s" % [mod, _known[k].get("text", "")]


static func value(name: String, default):
	if not _loaded:
		_load()
	if _now.has(name):
		return _now[name]
	if _own.has(name) and typeof(_own[name]) == typeof(_shape(name, default)):
		return _own[name]
	if _known.has(name):
		return _known[name].value
	if not _asked.has(name):
		_lock.lock()
		_asked[name] = default
		_lock.unlock()
	return default


# The kind a rule's value must have: the project's value's, else the caller's default's (a whole
# number counts as a number: JSON has one kind).
static func _shape(name: String, default):
	var v = _known[name].value if _known.has(name) else default
	return float(v) if v is int else v


static func num(name: String, default: float) -> float:
	return float(value(name, default))


static func whole(name: String, default: int) -> int:
	return int(round(float(value(name, float(default)))))


static func flag(name: String, default: bool) -> bool:
	return bool(value(name, default))


static func text(name: String, default: String) -> String:
	return String(value(name, default))


# --- for the DevTools screen ---------------------------------------------------------------

## Every rule known: [{name, value, default, own, text, min, max, step}], by name.
static func all() -> Array:
	if not _loaded:
		_load()
	var out := []
	var names := {}
	for k in _known:
		names[k] = true
	for k in _asked:
		names[k] = true
	for k in _own:
		names[k] = true
	var sorted := names.keys()
	sorted.sort()
	for k in sorted:
		var info: Dictionary = _known.get(k, {})
		var def = info.get("value", _asked.get(k, _own.get(k)))
		out.append({"name": k, "default": def, "value": _own.get(k, def), "own": _own.has(k),
			"text": String(info.get("text", "")), "min": info.get("min"), "max": info.get("max"), "step": info.get("step")})
	return out


## Sets the user's value of a rule and writes the file. null takes the user's value away.
static func put(name: String, v) -> bool:
	if not _loaded:
		_load()
	if v == null:
		_own.erase(name)
	else:
		_own[name] = float(v) if v is int else v
	return _write()


## A rule's value for this run alone: nothing is written, the user's own stays as it is (the bot's godmode). null ends it.
static func for_now(name: String, v) -> void:
	if v == null:
		_now.erase(name)
	else:
		_now[name] = float(v) if v is int else v


static func reset_all() -> bool:
	_own = {}
	return _write()


static func _write() -> bool:
	var f := FileAccess.open(USER + ".tmp", FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(_own, "\t"))
	f.close()
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(USER + ".tmp"), ProjectSettings.globalize_path(USER)) == OK
