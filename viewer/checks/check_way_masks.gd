extends Node
## The map's masks a far way is looked for over (far_way.gd read), kept on the disk: read back as they were made, made again for
## another "world.mask_open", none of them kept when nothing could be read.
##   godot --headless --path . res://viewer/checks/check_way_masks.tscn -- <game folder> <definitions.json>
const FarWay = preload("res://viewer/far_way.gd")
const Rules = preload("res://viewer/rules.gd")
const WORLD := 69068
const DIR := "user://cache/check_way_masks"
var failed := 0


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	failed += 0 if ok else 1


func _ready() -> void:
	_run.call_deferred()


func _clear() -> void:
	for f in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR.path_join(f))


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	Game.storage = ClassDB.instantiate("SwStorage")
	Game.storage.open(args[0])
	Game.storage.load_definitions(args[1])
	DirAccess.make_dir_recursive_absolute(DIR)
	Game._cache_dir = DIR
	_clear()
	var near: Array = Game.storage.world_layout(WORLD).get("chunks", []).filter(func(c): return Rect2(c.position.x, c.position.y, 96, 96).grow(300).has_point(Vector2(-1620, -733)))
	var ids := near.map(func(c): return int(c.scene))
	var none = ClassDB.instantiate("SwStorage")
	FarWay.read(Game, none, ids.slice(0, 2), {})
	_say(DirAccess.get_files_at(DIR).is_empty(), "nothing is kept of what a reader without files gives")
	var names := {}
	var t := Time.get_ticks_msec()
	var first: Dictionary = FarWay.read(Game, Game.storage, ids, names)
	var made := Time.get_ticks_msec() - t
	var asked := {}
	t = Time.get_ticks_msec()
	var again: Dictionary = FarWay.read(Game, none, ids, asked)      # (a reader without files: from the disk alone)
	t = Time.get_ticks_msec() - t
	var open := 0
	var shut := 0
	for m: PackedByteArray in first.values():
		open += m.count(1)
		shut += m.count(0)
	_say(ids.size() > 20 and first == again and asked.is_empty(), "%d masks, the same from the disk: %d ms, made in %d" % [ids.size(), t, made])
	_say(open > 1000 and shut > 1000, "%d places open, %d dark" % [open, shut])
	Rules.whole("world.mask_open", 77)
	Rules._own["world.mask_open"] = 256.0
	var dark: Dictionary = FarWay.read(Game, Game.storage, ids.slice(0, 4), names)
	_say(dark.values().all(func(m): return m.count(1) == 0), "made again for another brightness")
	_clear()
	DirAccess.remove_absolute(DIR)
	print("check_way_masks: %d failed" % failed)
	get_tree().quit(1 if failed > 0 else 0)
