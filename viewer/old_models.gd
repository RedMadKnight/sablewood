extends RefCounted
# Kept models of earlier versions (game.gd GLB_KEPT) are taken away: nothing reads them any more, and each new
# version of the exporter's models left the former ones on the disk. In play, by the worker, a portion at a time;
# looking through a folder is done in portions too (with the disk busy it takes minutes).
# Only in the folders the game makes in its cache ("<version>_r<number>", with mods "_m" and their 12 signs more),
# only files right in them that end in ".glbz" (the first version) or ".glb<number>z" with a number lower than the
# present one: a higher one belongs to a newer build of ours. All else there (films, answers) stays.
# Ours: when it begins, the portions and the pause between them (viewer/rules.gd "load.old_models_*").

const Rules = preload("res://viewer/rules.gd")
const CACHE := "user://cache"

var now := 0             # the present version's number
var files := 0           # taken away
var bytes := 0
var failed := 0
var looked := 0          # files looked at
var _in := ""            # the cache's folder
var _folders = null      # its folders still to look through
var _at: DirAccess = null
var _ended := RegEx.create_from_string("\\.glb([0-9]*)z$")
var _ours := RegEx.create_from_string("^.+_r[0-9]+(_m[0-9a-f]{12})?$")


func _init(kept: String, cache := CACHE) -> void:
	now = number(kept)
	_in = cache


# The version in a kept model's name or ending (".glb5z": 5, ".glbz": 1), -1 for any other file.
func number(name: String) -> int:
	var m := _ended.search(name)
	if m == null:
		return -1
	return int(m.get_string(1)) if m.get_string(1) != "" else 1


# Looks at files and takes the old ones away for about `ms` milliseconds (one at the least); true when all is done.
func portion(ms: float) -> bool:
	if now <= 1:
		return true
	var t := Time.get_ticks_usec()
	if _folders == null:
		_folders = []
		var top := DirAccess.open(_in)
		if top != null:
			for d in top.get_directories():
				if _ours.search(d) != null and not top.is_link(d):
					_folders.append(_in.path_join(d))
	while true:
		if _at == null:
			if _folders.is_empty():
				return true
			_at = DirAccess.open(_folders.pop_back())
			if _at == null:
				continue
			_at.list_dir_begin()
		var n := _at.get_next()
		if n == "":
			_at.list_dir_end()
			_at = null
			continue
		looked += 1
		var k := number(n)
		if k >= 0 and k < now and not _at.current_is_dir() and not _at.is_link(n):
			_take(_at.get_current_dir().path_join(n))
		if Time.get_ticks_usec() - t >= ms * 1000.0:
			return false
	return true


func _take(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	var size := f.get_length() if f != null else 0
	f = null   # closed: an open file is not taken away
	if DirAccess.remove_absolute(path) == OK:
		files += 1
		bytes += size
	else:
		failed += 1


func told() -> String:
	return "%d kept models of earlier versions taken away, %.0f MB, of %d files looked at%s" % [files, bytes / 1048576.0, looked, ", %d could not be" % failed if failed > 0 else ""]


# In play: from "load.old_models_after" seconds on, a portion each "load.old_models_every" seconds, when the
# worker is free and nobody waits for it. What the run did not come to goes in the next one.
func run(game: Node) -> void:
	await game.get_tree().create_timer(maxf(0.1, Rules.num("load.old_models_after", 60.0))).timeout
	while true:
		await game.get_tree().create_timer(maxf(0.1, Rules.num("load.old_models_every", 1.0))).timeout
		if not game.worker_free() or game.wanted:
			continue
		var whole := []
		if not game.run(func(): return portion(Rules.num("load.old_models_ms", 50.0)), func(r): whole.append(r)):
			continue
		while whole.is_empty():
			await game.get_tree().process_frame
		if whole[0]:
			if files + failed > 0:
				print("game: " + told())
			return
