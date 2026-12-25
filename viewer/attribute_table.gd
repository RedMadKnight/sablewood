# The table of the game's attributes (id, name, type, default, parameter kind, formula), made once
# from the installed game and kept in user://index/<the game's version>/attributes.md.
#
# Names and formulas come from the strings of the program's file, which SwStorage.attribute_strings
# gives in the order of their first use: names in the order of their ids, a formula after its
# attribute. attribute_numbers.json holds what those strings do not tell: types, parameter kinds
# and defaults by id, and the names whose string the program shares with something else. It goes
# with one build; when the count or a name does not fit, no table is made (path() gives "").
extends RefCounted

const NUMBERS := "res://viewer/attribute_numbers.json"
const PROGRAM := "Diablo IV.exe"
const REVISION := 1                  # raised when this file writes another table
# Names whose id the game's own records tell (docs/11_items.md IT4, IT8): a check of the order.
const KNOWN := {4: "Strength", 7: "Dexterity", 1174: "Affix_Value_1", 1175: "Affix_Value_2"}

static var _lock := Mutex.new()


## user://index/<version>: the folder of what is worked out once from this copy of the game.
static func folder(storage) -> String:
	var info: Dictionary = storage.info()
	var ver := String(info.get("Version", "unknown")).validate_filename()
	return "user://index/%s" % (ver if ver != "" else "unknown")


## The table's file, made when it is not there yet; "" when it cannot be made.
static func path(storage) -> String:
	_lock.lock()
	var file := "%s/attributes_r%d.md" % [folder(storage), REVISION]
	if not FileAccess.file_exists(file):
		var t0 := Time.get_ticks_msec()
		var text := make(storage)
		if text == "" or not _write(file, text):
			file = ""
		else:
			print("attributes: the table made from the game's program in %d ms: %s" % [Time.get_ticks_msec() - t0, file])
	_lock.unlock()
	return file


## Written beside and renamed, so a run cut short leaves no half of a file.
static func _write(file: String, text: String) -> bool:
	DirAccess.make_dir_recursive_absolute(file.get_base_dir())
	var f := FileAccess.open(file + ".part", FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	return DirAccess.rename_absolute(file + ".part", file) == OK


static func _ids(ranges: String) -> PackedInt32Array:
	var out := PackedInt32Array()
	for r in ranges.split(",", false):
		var a := r.split("-")
		for i in range(int(a[0]), int(a[a.size() - 1]) + 1):
			out.append(i)
	return out


## The table as text, or "" (a warning says why).
static func make(storage) -> String:
	var n = JSON.parse_string(FileAccess.get_file_as_string(NUMBERS))
	if not n is Dictionary:
		push_warning("attributes: %s cannot be read" % NUMBERS)
		return ""
	var strings: PackedStringArray = storage.attribute_strings(String(storage.info().get("game_dir", "")).path_join(PROGRAM))
	var count := int(n.count)
	var elsewhere: Dictionary = n.elsewhere
	var word := RegEx.create_from_string("^[A-Za-z][A-Za-z0-9_ ]*$")
	var names := PackedStringArray()
	var formulas := {}
	var kinds: Dictionary = n.param
	for s in strings:
		while elsewhere.has(str(names.size())):
			names.append(String(elsewhere[str(names.size())]))
		if names.size() >= count:
			break
		if word.search(s) == null:
			if s.contains("%") or not (s.contains("+") or s.contains("*") or s.contains("(")):
				continue             # a message of the program's: a formula joins its words
			formulas[names.size() - 1] = s
		elif s.ends_with(" "):       # a formula that is one attribute, written with a space
			formulas[names.size() - 1] = s
		elif not kinds.has(s):
			names.append(s)
	var fits := names.size() == count
	for id in KNOWN:
		fits = fits and id < names.size() and names[id] == KNOWN[id]
	if not fits:
		push_warning("attributes: the program's strings do not fit this build's numbers (%d names of %d)" % [names.size(), count])
		return ""
	for id in n.same_as:
		formulas[int(id)] = names[int(n.same_as[id])]
	var types := PackedStringArray()
	types.resize(count)
	types.fill("float")
	for i in _ids(n.int):
		types[i] = "int"
	var defaults := PackedStringArray()
	defaults.resize(count)
	defaults.fill("0")
	for v in n.default:
		for i in _ids(n.default[v]):
			defaults[i] = String(v)
	var params := PackedStringArray()
	params.resize(count)
	for k in kinds:
		for i in _ids(kinds[k]):
			params[i] = String(k)
	var spaces := RegEx.create_from_string("\\s+")
	for i in _ids(n.zero):
		formulas[i] = "0` / `" + String(formulas[i]) if formulas.has(i) else "0"
	var out := PackedStringArray(["| id | name | type | default | param | formula |", "|---:|---|---|---|---|---|"])
	for i in count:
		var fo := spaces.sub(String(formulas.get(i, "")), " ", true).strip_edges()
		out.append("| %d | `%s` | %s | %s | %s | %s |" % [i, names[i], types[i], defaults[i], params[i], "`%s`" % fo if fo != "" else ""])
	return "\n".join(out) + "\n"


## The index of the game's files (counts, sizes, example names, fields and links of every kind of
## record), made once beside the table: for reading, the engine does not need it. Some seconds.
static func file_index(storage) -> void:
	var file := "%s/files_r%d.md" % [folder(storage), REVISION]
	if FileAccess.file_exists(file):
		return
	var t0 := Time.get_ticks_msec()
	var text: String = storage.file_index(25)
	if text == "" or not _write(file, "# The game's files, version %s\n\n%s" % [storage.info().get("Version", "?"), text]):
		push_warning("file index: not made: " + String(storage.get_error()))
		return
	print("file index: made in %d ms: %s" % [Time.get_ticks_msec() - t0, file])
