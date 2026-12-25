extends SceneTree
## Check of old_models.gd on a folder made for it: only kept models of lower versions go, a portion at a time.
##   godot --headless --path . --script res://viewer/checks/check_old_models.gd
const OldModels = preload("res://viewer/old_models.gd")
const AT := "user://cache/check_old_models"
var _fails := 0


func ok(good: bool, what: String) -> void:
	print("%s: %s" % ["ok" if good else "FAILED", what])
	_fails += 0 if good else 1


func put(path: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("0123456789")
	f.close()


func _init() -> void:
	var go := ["1_0.glb2z", "1_0.glb3z", "2_0.glb4z", "a.glb4z.glb3z"]
	var stay := ["1_0.glb5z", "1_0.glb6z", "1_0.glb12z", "1_0.glbz", "1_0.glb", "1_0.varz", "film.swm", "answers.json", "glb2z", "1_0.glb2z.tmp", "1_0.glb2zx", "used"]
	for n in go + stay:
		put(AT.path_join(n))
	put(AT.path_join("inner/1_0.glb2z"))
	put("user://check_old_models_beside/1_0.glb2z")
	var o = OldModels.new([AT, AT, "user://check_old_models_beside", "user://cache/../check_old_models_beside", "user://saves"], ".glb5z")
	ok(o.folders == [AT], "only the folder within the cache is taken, once")
	ok(not o.portion(0.0) and o.files == 0, "the first portion lists them")
	ok(not o.portion(0.0) and o.files == 1, "a portion with no time takes one")
	var turns := 0
	while not o.portion(0.0) and turns < 50:
		turns += 1
	ok(o.files == go.size() and o.bytes == 10 * go.size() and o.failed == 0, o.told())
	var left := Array(DirAccess.get_files_at(AT))
	left.sort()
	stay.sort()
	ok(left == stay, "all else stays: %s" % [left])
	ok(FileAccess.file_exists(AT.path_join("inner/1_0.glb2z")) and FileAccess.file_exists("user://check_old_models_beside/1_0.glb2z"), "a folder within it and one beside the cache stay")
	ok(OldModels.new([AT], ".glb").portion(0.0), "a present ending without a number: nothing is done")
	ok(OldModels.new([AT + "_none"], ".glb5z").portion(0.0), "a folder that is not there: nothing is done")
	# what this check made, and nothing else
	for n in stay:
		DirAccess.remove_absolute(AT.path_join(n))
	DirAccess.remove_absolute(AT.path_join("inner/1_0.glb2z"))
	DirAccess.remove_absolute(AT.path_join("inner"))
	DirAccess.remove_absolute(AT)
	DirAccess.remove_absolute("user://check_old_models_beside/1_0.glb2z")
	DirAccess.remove_absolute("user://check_old_models_beside")
	print("check_old_models: %s" % ("all well" if _fails == 0 else "%d FAILED" % _fails))
	quit(1 if _fails > 0 else 0)
