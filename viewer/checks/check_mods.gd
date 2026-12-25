# Headless check of mods (mods.gd, Storage::add_overlay) on the installed game: a made-up mod
# gives record A the file of record B and texture A the payload of texture B; the A's must then
# change, the B's not, and without the mod the A's are themselves. The mod is made in user://mods, from this machine's own files, and
# removed at the end; which mods are on is not changed.
#   godot --headless --path . --script res://viewer/checks/check_mods.gd -- <game dir> <definitions>
extends SceneTree

const Mods = preload("res://viewer/mods.gd")
const FOLDER := "_check_mods"
const TEXTURE := 44
const STRINGS := 42
const POWER := 29

var bad := 0


func ok(c: bool, what: String) -> void:
	bad += 0 if c else 1
	print("  %s %s" % ["ok  " if c else "FAIL", what])


func _opened(a: PackedStringArray):
	var s = ClassDB.instantiate("SwStorage")
	return s if s != null and s.open(a[0]) and s.load_definitions(a[1]) else null


func _put(path: String, b: PackedByteArray) -> bool:
	var p := Mods.DIR.path_join(FOLDER).path_join(Mods.FILES).path_join(path)
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var f := FileAccess.open(p, FileAccess.WRITE)
	return f != null and f.store_buffer(b)


func _remove(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for n in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(n))
	for n in DirAccess.get_directories_at(dir):
		_remove(dir.path_join(n))
	DirAccess.remove_absolute(dir)


# Changed fields (core/src/game/patch.h) of the installed game's records: a text of a combined
# file, a number, a name in a table of rows; what is wrong is told and the rest is made.
func _patches(s, was) -> void:
	var list := -1
	var label := ""
	for e in s.toc_entries(STRINGS).slice(0, 50):
		var rec = JSON.parse_string(s.record_json(int(e.id)))
		if rec is Dictionary and rec.get("arStrings") is Array and rec.arStrings.size() > 1 and String(rec.arStrings[1].szLabel) != "":
			list = int(e.id)
			label = rec.arStrings[1].szLabel
			break
	ok(list > 0, "a list of texts: %d, %s" % [list, label])
	var words := "A longer text than the one before it, zażółć gęślą jaźń"
	var patch := {"records": [
		{"sno": list, "set": {"arStrings[szLabel=%s].szText" % label: words}},
		{"sno": list, "set": {"arStrings[9999].szText": "x"}},
		{"group": "Power", "name": "no such power", "set": {}},
	]}
	var wrong: PackedStringArray = s.set_patches([["check", JSON.stringify(patch)], ["broken", "{"]])
	for w in wrong:
		print("       told: %s" % w)
	ok(wrong.size() == 3, "the three wrong ones are told")
	ok(s.text(list, label) == words, "the text is the mod's: %s" % s.text(list, label))
	var now = JSON.parse_string(s.record_json(list))
	var old = JSON.parse_string(was.record_json(list))
	old.arStrings[1].szText = words
	ok(str(now) == str(old), "the list's other texts are as before")
	_elements(s, was, list, label)
	s.set_patches([["check", JSON.stringify(patch)]])
	s.set_locale("enus")
	ok(s.text(list, label) == words, "and still after the language is set again")
	var example := "res://examples/mods/example/patches/texts.json"
	var told: PackedStringArray = s.set_patches([["example", FileAccess.get_file_as_string(example)]])
	ok(told.is_empty(), "the example mod's changes are made %s" % str(told))
	ok(Array(s.patched_groups()) == [STRINGS], "its records are of group %s" % str(s.patched_groups()))
	# every number of one power that stands alone in the record, one after another
	var power := -1
	for e in s.toc_entries(POWER).slice(0, 20):
		if s.record_json(int(e.id)) != "":
			power = int(e.id)
			break
	var before: Dictionary = JSON.parse_string(was.record_json(power))
	var tried := 0
	var right := 0
	for k in before:
		if before[k] is float:
			var want := 1.0 if before[k] != 1.0 else 0.0
			var out: PackedStringArray = s.set_patches([["check", JSON.stringify({"records": [{"sno": power, "set": {k: want}}]})]])
			var got: Dictionary = JSON.parse_string(s.record_json(power))
			var same := got.duplicate()
			same[k] = before[k]
			tried += 1
			right += 1 if out.is_empty() and got[k] == want and str(same) == str(before) else 0
	ok(tried > 0 and right == tried, "power %d: %d of %d numbers changed one by one, the rest as before" % [power, right, tried])


# Elements of lists: a text added as a copy of another and one taken out; then, over the records of
# several groups, an element of every list that has any is added and taken out again.
func _elements(s, was, list: int, label: String) -> void:
	var told: PackedStringArray = s.set_patches([["check", JSON.stringify({"records": [{"sno": list,
		"add": [{"like": "arStrings[0]", "set": {"szLabel": "ADDED_BY_CHECK", "szText": "A new text"}}],
		"remove": ["arStrings[szLabel=%s]" % label]}]})]])
	var now = JSON.parse_string(s.record_json(list))
	var old = JSON.parse_string(was.record_json(list))
	var last: Dictionary = now.arStrings.pop_back()
	old.arStrings.remove_at(1)
	ok(told.is_empty() and last.szLabel == "ADDED_BY_CHECK" and last.szText == "A new text" and str(now) == str(old),
		"a text is added and one taken out, the rest as before %s" % str(told))
	var tried := 0
	var right := 0
	var poly := 0
	var refused := {}
	for group in [29, 73, 20, 1, 46, 57, 67, 104]:
		var n := 0
		for e in s.toc_entries(group):
			if n >= 6:
				break
			var text: String = was.record_json(int(e.id))
			if text == "" or text.length() > 200000:
				continue
			var rec = JSON.parse_string(text)
			if not (rec is Dictionary):
				continue
			n += 1
			var lists := []
			_lists(rec, "", lists)
			for l in lists.slice(0, 12):
				var size: int = l[1]
				var add := {"sno": int(e.id), "add": [{"like": "%s[%d]" % [l[0], size - 1]}]}
				told = s.set_patches([["check", JSON.stringify({"records": [add]})]])
				if not told.is_empty():
					var why: String = told[0].get_slice(": ", told[0].get_slice_count(": ") - 1)
					refused[why.right(48)] = int(refused.get(why.right(48), 0)) + 1
					continue
				tried += 1
				var want = JSON.parse_string(text)
				var at: Array = _at(want, l[0])
				at.append(at[size - 1].duplicate(true) if at[size - 1] is Dictionary or at[size - 1] is Array else at[size - 1])
				var good: bool = s.record_json(int(e.id)) == s.record_json(int(e.id)) and str(JSON.parse_string(s.record_json(int(e.id)))) == str(want)
				add["remove"] = ["%s[%d]" % [l[0], size]]
				told = s.set_patches([["check", JSON.stringify({"records": [add]})]])
				good = good and told.is_empty() and str(JSON.parse_string(s.record_json(int(e.id)))) == str(rec)
				poly += 1 if at[0] is Dictionary and at[0].has("__type") else 0
				right += 1 if good else 0
				if not good:
					print("       not as it should be: %d %s %s" % [int(e.id), l[0], str(told)])
	ok(tried > 20 and right == tried, "%d of %d lists (%d of mixed kinds) take an element and give it back; refused: %s" % [right, tried, poly, str(refused)])


# The lists with elements under `v`: [path, how many].
func _lists(v, path: String, out: Array) -> void:
	if v is Dictionary:
		for k in v:
			_lists(v[k], k if path == "" else path + "." + k, out)
	elif v is Array and not v.is_empty():
		out.append([path, v.size()])
		_lists(v[0], path + "[0]", out)


func _at(v, path: String):
	for step in path.replace("[", ".[").split("."):
		v = v[int(step.trim_prefix("[").trim_suffix("]"))] if step.begins_with("[") else v[step]
	return v


func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var s = _opened(a) if a.size() >= 2 else null
	if s == null:
		print("check_mods: <game dir> <definitions>")
		quit(1)
		return
	# two records with files of their own, of one kind; two textures with payloads of one size
	var recs := []
	for g in s.toc_groups():
		recs.clear()
		for e in s.toc_entries(int(g)).slice(0, 200):
			if s.has("base/meta/%d" % int(e.id)) and (recs.is_empty() or s.record_json(int(e.id)) != s.record_json(recs[0])):
				recs.append(int(e.id))
			if recs.size() == 2:
				break
		if recs.size() == 2 and s.record_json(recs[0]) != "" and s.record_json(recs[1]) != "":
			break
	var pics := []
	var sizes := {}
	for e in s.toc_entries(TEXTURE).slice(0, 3000):
		var id := int(e.id)
		var path := "base/payload/%d" % id
		if not s.has(path):
			continue
		var b: PackedByteArray = s.read(path)
		if sizes.has(b.size()) and sizes[b.size()][1] != b and str(s.texture_blocks(id, 0, false)) != "{}":
			pics = [id, sizes[b.size()][0]]
			break
		sizes[b.size()] = [id, b]
	sizes.clear()
	ok(recs.size() == 2, "two records to swap: %s" % str(recs))
	ok(pics.size() == 2, "two textures to swap: %s" % str(pics))
	if recs.size() < 2 or pics.size() < 2:
		quit(1)
		return
	var picture := func(st, id: int) -> int: return hash(var_to_bytes_with_objects(st.texture_blocks(id, 0, false)))
	var rec_a: String = s.record_json(recs[0])
	var rec_b: String = s.record_json(recs[1])
	var pic_a: int = picture.call(s, pics[0])
	var pic_b: int = picture.call(s, pics[1])
	_remove(Mods.DIR.path_join(FOLDER))
	var made := _put("base/meta/%d" % recs[0], s.read("base/meta/%d" % recs[1]))
	made = _put("base/payload/%d" % pics[0], s.read("base/payload/%d" % pics[1])) and made
	ok(made, "the mod is written")
	Mods._on = []
	Mods._print = null
	var none: String = Mods.fingerprint()
	Mods._on = [FOLDER]
	Mods._print = null
	ok(none == "" and Mods.fingerprint() != "", "the kept files' folder is another with the mod (%s)" % Mods.fingerprint())
	var wrong: PackedStringArray = Mods.lay(s)
	ok(wrong.is_empty(), "the mod is laid %s" % str(wrong))
	ok(s.record_json(recs[0]) == rec_b, "record A is B's")
	ok(s.record_json(recs[1]) == rec_b, "record B is as before")
	ok(s.read("base/payload/%d" % pics[0]) == s.read("base/payload/%d" % pics[1]), "texture A has B's payload")
	ok(picture.call(s, pics[0]) != pic_a, "texture A shows another picture")
	ok(picture.call(s, pics[1]) == pic_b, "texture B is as before")
	_patches(_opened(a), _opened(a))
	var clean = _opened(a)
	ok(clean.record_json(recs[0]) == rec_a and picture.call(clean, pics[0]) == pic_a, "without the mod both are themselves again")
	_remove(Mods.DIR.path_join(FOLDER))
	ok(not DirAccess.dir_exists_absolute(Mods.DIR.path_join(FOLDER)), "the made-up mod is removed")
	print("check_mods: %s" % ("all well" if bad == 0 else "%d FAILED" % bad))
	quit(1 if bad > 0 else 0)
