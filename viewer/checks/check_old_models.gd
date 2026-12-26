extends SceneTree
## Check of old_models.gd on a folder made for it: only kept models of lower versions and unpacked decal pictures go, a portion at a time.
##   godot --headless --path . --script res://viewer/checks/check_old_models.gd
const OldModels = preload("res://viewer/old_models.gd")
const AT := "user://check_old_models"
var _fails := 0


func ok(good: bool, what: String) -> void:
	print("%s: %s" % ["ok" if good else "FAILED", what])
	_fails += 0 if good else 1


func put(path: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("0123456789")
	f.close()


func names(d: String) -> Array:
	var a := Array(DirAccess.get_files_at(d))
	a.sort()
	return a


func clear(d: String) -> void:
	assert(d.begins_with(AT))
	for n in DirAccess.get_directories_at(d):
		clear(d.path_join(n))
	for n in DirAccess.get_files_at(d):
		DirAccess.remove_absolute(d.path_join(n))
	DirAccess.remove_absolute(d)


func _init() -> void:
	if DirAccess.dir_exists_absolute(AT):
		clear(AT)
	var go := ["1_0.glbz", "1_0.glb2z", "1_0.glb3z", "2_0.glb4z", "a.glb4z.glb3z", "decal_12_512.varz"]
	var stay := ["1_0.glb5z", "1_0.glb6z", "1_0.glb12z", "1_0.glb", "1_0.varz", "film.swm", "answers.json", "glb2z", "glbz", "1_0.glb2z.tmp", "1_0.glb2zx", "used", "decalb_12_512.varz", "decal_x_512.varz"]
	stay.sort()
	var ours := ["3.3.1.1_r4", "3.3.1.1_r4_me58a3b2d8f4d", "unknown_r4", "3.3.0.9_r3"]
	var others := ["", "saves", "3.3.1.1", "3.3.1.1_r4_m12", "3.3.1.1_r4_copy", "3.3.1.1_r4/inner", "3.3.1.1_r4/deep_r4"]
	for d in ours + others:
		for n in go + stay:
			put(AT.path_join(d).path_join(n))
	var o = OldModels.new(".glb5z", AT)
	ok(not o.portion(0.0) and o.looked == 1 and o.files <= 1, "a portion with no time looks at one file")
	var turns := 1
	while not o.portion(0.0) and turns < 1000:
		turns += 1
	ok(o.files == go.size() * ours.size() and o.bytes == 10 * o.files and o.failed == 0, "%s, in %d portions" % [o.told(), turns])
	var good := true
	for d in ours:
		good = good and names(AT.path_join(d)) == stay
	ok(good, "in the cache's own folders all else stays: %s" % [names(AT.path_join(ours[0]))])
	var all: Array = go + stay
	all.sort()
	good = true
	for d in others:
		good = good and names(AT.path_join(d)) == all
	ok(good, "folders of other names, and those within, stay whole")
	o = OldModels.new(".glb5z", AT)
	ok(o.portion(10000.0) and o.files == 0, "a second time there is nothing to take")
	ok(OldModels.new(".glb", AT).portion(0.0), "a present ending without a number: nothing is done")
	ok(OldModels.new(".glb5z", AT + "_none").portion(0.0), "a cache that is not there: nothing is done")
	clear(AT)   # what this check made
	print("check_old_models: %s" % ("all well" if _fails == 0 else "%d FAILED" % _fails))
	quit(1 if _fails > 0 else 0)
