# A check of the actors read with the world (scenes.gd _read_ambient): what is kept on the disk gives the same as the
# game's files, and how long each way takes. The kept ones go into a folder of the check's own, emptied first.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_actor_reads.gd -- <game dir> <definitions.json> [actor ...]
extends SceneTree

# the monsters, a person, a door and a barrel in the layers of quest 449860 in the prologue's village
const ACTORS := [450126, 1056443, 1056445, 1252106, 268566, 219028, 219026, 219030, 187941, 187966, 187942, 174767, 174769, 408773, 408772, 174771,
	512015, 512091, 512089, 512090, 1070201]
const DIR := "user://cache/check_actor_reads"

var failed := 0
var game = null
var scenes = null


func ok(cond: bool, what: String) -> void:
	failed += 0 if cond else 1
	print("  ok    " if cond else "  FAIL  ", what)


# One pass over the actors as at a start of the program: nothing known. The entries, their sounds told by size.
func read(actors: Array, title: String) -> Dictionary:
	scenes.Combat._known.clear()
	scenes.Stats._names.clear()
	scenes.HeroBody._cloth_cache.clear()
	scenes._rag_read.clear()
	scenes._shots.clear()
	scenes._worn_parts.clear()
	scenes._fx_actors = {"ids": {}, "mats": {}}
	game._prof.clear()
	var amb := {}
	var t := Time.get_ticks_msec()
	scenes._read_ambient([{"instance_actors": PackedInt32Array(actors), "world_layers": true}], {}, amb, 0, 256, true)
	print("%s: %d actors in %d ms" % [title, amb.size(), Time.get_ticks_msec() - t])
	game.prof_dump("scene worker: actors'")
	for a in amb:
		var e: Dictionary = amb[a]
		e.erase("clip_streams_note")
		for k in ["parts_made", "break_made"]:      # (models of their own at each read)
			e.erase(k)
		for h in e.get("held", []):
			h.erase("made")
		if e.has("clip_streams"):
			var sizes := {}
			for s in e.clip_streams:
				sizes[s] = [e.clip_streams[s].get_class(), snappedf(e.clip_streams[s].get_length(), 0.001)]
			e.clip_streams = sizes
	return amb


func same(x: Dictionary, y: Dictionary, what: String) -> void:
	ok(x.keys() == y.keys(), "%s: the same actors" % what)
	for a in x:
		if var_to_bytes(x[a]) == var_to_bytes(y.get(a)):
			continue
		var other := []
		for k in x[a]:
			if var_to_bytes(x[a][k]) != var_to_bytes(y[a].get(k)):
				other.append(k)
		ok(false, "%s: actor %d differs in %s" % [what, a, other])
	ok(true, "%s: compared %d actors" % [what, x.size()])


func _initialize() -> void:
	create_timer(400.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	await process_frame
	game = root.get_node("Game")
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check_actor_reads: cannot open the game")
		quit(2)
		return
	game.storage = s
	game.game_dir = args[0]
	game.cache_dir()             # (the models stay in the game's own folder)
	game._cache_dir = DIR
	DirAccess.make_dir_recursive_absolute(DIR)
	for f in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR.path_join(f))
	scenes = load("res://viewer/scenes.gd").new()
	s.set_texture_max_size(256)
	var actors: Array = Array(args.slice(2)).map(func(a): return int(a)) if args.size() > 2 else ACTORS
	var own: Dictionary = scenes.Rules._own
	scenes.Rules.flag("load.actors_kept", true)          # (the rules are read)
	own = scenes.Rules._own
	var had: Dictionary = own.duplicate()
	own["load.actors_kept"] = false                        # in memory alone
	own["load.actor_clips_kept"] = false
	read(actors, "from the files, the models' first read")
	var files := read(actors, "from the files")
	own["load.actors_kept"] = true
	own["load.actor_clips_kept"] = true
	var made := read(actors, "made and kept")
	var kept := read(actors, "from what is kept")
	own["load.actor_clips_kept"] = false
	var part := read(actors, "kept but for the clips")
	own.clear()
	own.merge(had)
	same(files, made, "files and made")
	same(files, kept, "files and kept")
	same(files, part, "files and kept but for the clips")
	var bytes := {}
	for f in DirAccess.get_files_at(DIR):
		var kind := f.get_slice("_", 0)
		var at := FileAccess.open(DIR.path_join(f), FileAccess.READ)
		var b: Array = bytes.get(kind, [0, 0])
		bytes[kind] = [b[0] + 1, b[1] + at.get_length()]
	print("kept, by kind [files, bytes]: ", bytes)
	scenes.free()
	print("check_actor_reads: %d failed" % failed)
	quit(1 if failed > 0 else 0)
