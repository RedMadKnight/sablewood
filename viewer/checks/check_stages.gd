# A check of things that go to pieces by and by (docs/10_actors.md "Going to pieces by and by"; combat.gd stages, ambient.gd _stage): read as
# the scene's worker reads them, struck down to each of the shares their records give.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_stages.gd -- <game dir> <definitions.json> [actor ...]
extends SceneTree

const Thrown = preload("res://viewer/thrown.gd")
const ACTORS := [1859517, 669977, 1783763]      # a cauldron of the Dregs, a mine's pillar, tubes that shut a way

var failed := 0
var game = null


func ok(cond: bool, what: String) -> void:
	failed += 0 if cond else 1
	print("  ok    " if cond else "  FAIL  ", what)


func _initialize() -> void:
	create_timer(110.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	await process_frame
	game = root.get_node("Game")
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check_stages: cannot open the game")
		quit(2)
		return
	game.storage = s
	game.game_dir = args[0]
	var scenes = load("res://viewer/scenes.gd").new()
	var fight = load("res://viewer/combat.gd").new(s)
	for act in Array(args.slice(2)).map(func(a): return int(a)) if args.size() > 2 else ACTORS:
		await _one(scenes, fight, act)
	print("check_stages: %d failed" % failed)
	scenes.free()
	quit(1 if failed > 0 else 0)


func _one(scenes, fight, act: int) -> void:
	var r: Array = scenes._actors_read([act], {}, {}, 0, 64)
	var e: Dictionary = r[1].get(act, {})
	var stages: Array = e.get("stages", [])
	print("%d (%s): %s" % [act, game.storage.sno_name(act), stages.map(func(s): return [s.share, game.storage.sno_name(int(s.group)), "look %d" % int(s.look), "%d things" % (s.thrown as Array).size()])])
	ok(not stages.is_empty(), "its stages are read")
	if stages.is_empty() or r[0].is_empty():
		return
	var holder := Node3D.new()
	root.add_child(holder)
	var node: Node3D = r[0].values()[0].duplicate()
	holder.add_child(node)
	var amb = load("res://viewer/ambient.gd").new()
	root.add_child(amb)
	amb.setup(game.storage, [{"node": node, "holder": holder, "clips": e, "actor": act}], null)
	var a: Dictionary = amb.actors[0]
	ok(a.has("apart"), "it is known to need something made ready")
	var got := []
	var deaths := {}
	for i in stages.size():
		deaths["stage%d" % i] = stages[i]
	game.run(func():
		var made = Thrown.read(scenes, game, fight, deaths, [], 0, 64)
		made.shows = load("res://viewer/ambient.gd").stage_shows(game.storage, scenes, stages, fight.topology_of(act))
		return made, func(v): got.append(v))
	while got.is_empty():
		await process_frame
	ok(got[0] is Thrown and got[0].shows.size() > 0, "made ready on the worker: %d looks, %d things; sounds and particles %s" % [got[0].looks.size(), got[0].things.size(),
		got[0].shows.values().map(func(v): return [(v.sounds as Array).size(), (v.particles as Array).size()])])
	a["ready"] = got[0]
	a["life"] = 1000.0
	a["life_max"] = 1000.0
	var seen := func() -> Array: return node.find_children("*", "MeshInstance3D", true, false).filter(func(m): return m.visible)
	for i in stages.size():
		var had: Array = seen.call()
		var beside: int = holder.get_child_count() + amb.get_child_count()
		amb.hurt(a, float(a.life) - 1000.0 * float(stages[i].share) - 1.0)
		ok((a.stages as Array).size() == stages.size() - i, "at the share itself nothing comes") if i == 0 else null
		amb.hurt(a, 2.0)
		await process_frame
		ok((a.stages as Array).size() == stages.size() - i - 1, "under %.2f the stage comes" % float(stages[i].share))
		if int(stages[i].look) >= 0:
			var now: Array = seen.call()
			ok(now != had, "it takes the look %d: %d meshes were seen, %d are" % [int(stages[i].look), had.size(), now.size()])
		if not (stages[i].thrown as Array).is_empty():
			ok(holder.get_child_count() + amb.get_child_count() > beside or (stages[i].thrown as Array).all(func(t): return got[0].things[Thrown._key(t)].is_empty()), "what it puts out is there")
	ok(not a.get("dead", false), "it stands still, with %.0f of its life" % float(a.life))
	amb.free()
	holder.free()
