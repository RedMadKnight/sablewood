extends RefCounted
# Kept models of earlier versions (game.gd GLB_KEPT) are taken away: nothing reads them any more, and each new
# version of the exporter's models left the former ones on the disk. In play, by the worker, a portion at a time.
# Only files right in the folders given whose name ends in ".glb<number>z" with a number lower than the present
# one: a higher one belongs to a newer build of ours, and all else there (films, answers, ".glbz") stays.
# Ours: the portions and the pause between them (viewer/rules.gd "load.old_models_*").

const Rules = preload("res://viewer/rules.gd")

var folders := []
var now := 0             # the present version's number
var files := 0           # taken away
var bytes := 0
var failed := 0
var _list = null         # paths still to go
var _ended := RegEx.create_from_string("\\.glb([0-9]+)z$")


# The number in a kept model's name or ending (".glb5z": 5), -1 for any other file.
func number(name: String) -> int:
	var m := _ended.search(name)
	return int(m.get_string(1)) if m != null else -1


func _init(p_folders: Array, kept: String) -> void:
	now = number(kept)
	for d: String in p_folders:
		if d.begins_with("user://cache/") and not ".." in d and not folders.has(d):
			folders.append(d)


# Takes files away for about `ms` milliseconds (one at the least); true when none is left.
func portion(ms: float) -> bool:
	if now < 0:
		return true
	var t := Time.get_ticks_usec()
	if _list == null:
		_list = []
		for d: String in folders:
			var at := DirAccess.open(d)
			if at == null:
				continue
			for n in at.get_files():
				var k := number(n)
				if k >= 0 and k < now and not at.is_link(n):
					_list.append(d.path_join(n))
		return _list.is_empty()
	while not _list.is_empty():
		var path: String = _list.pop_back()
		var f := FileAccess.open(path, FileAccess.READ)
		var size := f.get_length() if f != null else 0
		f = null   # closed: an open file is not taken away
		if DirAccess.remove_absolute(path) == OK:
			files += 1
			bytes += size
		else:
			failed += 1
		if Time.get_ticks_usec() - t >= ms * 1000.0:
			break
	return _list.is_empty()


func told() -> String:
	return "%d kept models of earlier versions taken away, %.0f MB%s" % [files, bytes / 1048576.0, ", %d could not be" % failed if failed > 0 else ""]


# In play: a portion each "load.old_models_every" seconds, when the worker is free and nobody waits for it.
func run(game: Node) -> void:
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
