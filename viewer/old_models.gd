extends RefCounted
# Kept models of earlier versions (game.gd GLB_KEPT) are taken away: nothing reads them any more, and each new
# version of the exporter's models left the former ones on the disk. In play, on a thread of its own (it reads nothing
# of the game's files, and the worker is hardly ever free as the hero walks), a portion at a time;
# looking through a folder is done in portions too (with the disk busy it takes minutes).
# Only in the folders the game makes in its cache ("<version>_r<number>", with mods "_m" and their 12 signs more),
# only files right in them that end in ".glbz" (the first version) or ".glb<number>z" with a number lower than the
# present one: a higher one belongs to a newer build of ours. All else there (films, answers) stays.
# With them go the decals' pictures kept unpacked ("decal_<material>_<size>.varz"), while decals.gd keeps and reads
# blocks ("decalb_..."): with its rule off they are read, and stay.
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
var _decal := RegEx.create_from_string("^decal_[0-9]+_[0-9]+\\.varz$")
var decals := Rules.flag("memory.decal_blocks", true) and Rules.flag("memory.texture_blocks", true)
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
		var old := (k >= 0 and k < now) or (decals and _decal.search(n) != null)
		if old and not _at.current_is_dir() and not _at.is_link(n):
			_take(_at.get_current_dir().path_join(n))
		if Time.get_ticks_usec() - t >= ms * 1000.0:
			return false
	return true


func _take(path: String) -> void:
	var size := maxi(FileAccess.get_size(path), 0)   # (not opened: that took 6 ms a file, to take it away 0.4)
	if DirAccess.remove_absolute(path) == OK:
		files += 1
		bytes += size
	else:
		failed += 1


func told() -> String:
	return "%d kept models and decal pictures of earlier versions taken away, %.0f MB, of %d files looked at%s" % [files, bytes / 1048576.0, looked, ", %d could not be" % failed if failed > 0 else ""]


# In play: from "load.old_models_after" seconds on, a portion each "load.old_models_every" seconds. What the run
# did not come to goes in the next one.
var _task := -1


func _ended_task() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func run(game: Node) -> void:
	game.tree_exiting.connect(_ended_task)   # a portion under way ends before the game closes
	await game.get_tree().create_timer(maxf(0.1, Rules.num("load.old_models_after", 60.0))).timeout
	while true:
		await game.get_tree().create_timer(maxf(0.1, Rules.num("load.old_models_every", 1.0))).timeout
		var ms := Rules.num("load.old_models_ms", 50.0)
		var whole := []
		_task = WorkerThreadPool.add_task(func(): whole.append(portion(ms)), false, "old kept models")
		while not WorkerThreadPool.is_task_completed(_task):
			await game.get_tree().process_frame
		_ended_task()
		if whole[0]:
			if files + failed > 0:
				print("game: " + told())
			return
