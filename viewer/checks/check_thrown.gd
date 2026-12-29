# A check of what a death or an opening puts out in the actor's place (docs/10_actors.md "What a death puts out", thrown.gd) and of the models made
# ready before it: read as the scene's worker reads them, struck down and looked at.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_thrown.gd -- <game dir> <definitions.json> [actor ...]
extends SceneTree

const Thrown = preload("res://viewer/thrown.gd")
# two walls of vines whose last look has nothing to draw, vines at a tree's knot; the sac of Kor Dragan puts out nothing
const ACTORS := [1929300, 1979192, 1756127, 688557]
const EMPTY := [1929300, 1979192, 1756127]

var failed := 0
var game = null


func ok(cond: bool, what: String) -> void:
	failed += 0 if cond else 1
	print("  ok    " if cond else "  FAIL  ", what)


func _initialize() -> void:
	create_timer(100.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	await process_frame
	game = root.get_node("Game")
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check_thrown: cannot open the game")
		quit(2)
		return
	game.storage = s
	game.game_dir = args[0]
	var scenes = load("res://viewer/scenes.gd").new()
	var fight = load("res://viewer/combat.gd").new(s)
	for act in Array(args.slice(2)).map(func(a): return int(a)) if args.size() > 2 else ACTORS:
		await _one(scenes, fight, act)
	print("check_thrown: %d failed" % failed)
	scenes.free()
	quit(1 if failed > 0 else 0)


func _one(scenes, fight, act: int) -> void:
	var r: Array = scenes._actors_read([act], {}, {}, 0, 64)
	var e: Dictionary = r[1].get(act, {})
	print("%d (%s)" % [act, game.storage.sno_name(act)])
	if r[0].is_empty() or not e.has("deaths"):
		ok(false, "it has a death")
		return
	var list: Array = (e.deaths[-1] as Dictionary).get("thrown", [])
	print("        puts out %s" % [list.map(func(t): return [game.storage.sno_name(int(t.actor)), "after", t.delay, "life", t.life, "at", t.at.origin])])
	var t := Time.get_ticks_usec()
	var got := []
	game.run(func(): return Thrown.read(scenes, game, fight, e.deaths, e.get("open_thrown", []), 0, 64), func(v): got.append(v))      # as in play: on the worker
	while got.is_empty():
		await process_frame
	var ready = got[0]
	if not (ready is Thrown):
		ok(false, "made ready on the worker")
		return
	print("        made ready in %.0f ms: %d looks, %d things" % [(Time.get_ticks_usec() - t) / 1000.0, ready.looks.size(), ready.things.size()])
	if act in EMPTY:
		ok(ready.things.values().all(func(x): return x.has("anim") and range(x.anim.get_track_count()).any(func(i): return x.anim.track_get_type(i) == Animation.TYPE_BLEND_SHAPE)), "what it puts out moves by its material")
	for k in ready.things:
		var th: Dictionary = ready.things[k]
		ok(th.has("made"), "%s has a model; its clip: %s, fades after %s s over %s s, falls by physics: %s" % [k,
			"%d tracks, %.2f s" % [(th.anim as Animation).get_track_count(), th.anim.length] if th.has("anim") else "none", th.get("fx", {}).get("fade_delay"), th.get("fx", {}).get("fade"), th.has("ragdoll")])
	var holder := Node3D.new()
	root.add_child(holder)
	var node: Node3D = r[0].values()[0].duplicate()
	holder.add_child(node)
	var amb = load("res://viewer/ambient.gd").new()
	root.add_child(amb)
	amb.setup(game.storage, [{"node": node, "holder": holder, "clips": e, "actor": act}], null)
	var a: Dictionary = amb.actors[0]
	ok(a.has("apart"), "it is known to need something made ready")
	a["ready"] = ready
	t = Time.get_ticks_usec()
	amb._come_apart(a, 0, Vector3.INF)
	print("        came apart in %.1f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
	var seen := node.find_children("*", "MeshInstance3D", true, false).filter(func(m): return m.visible).size()
	ok((seen == 0) == (act in EMPTY), "of its own meshes %d are seen" % seen)
	var out := get_nodes_in_group("thrown")
	ok(out.size() == list.filter(func(x): return float(x.delay) <= 0.0).size(), "%d things lie in its place" % out.size())
	for o in out:
		ok((o as Node3D).position.distance_to(node.position) < 5.0 and not o.find_children("*", "MeshInstance3D", true, false).is_empty(), "one at %s, with meshes" % (o as Node3D).position)
	var longest: float = list.reduce(func(m, x): return maxf(m, float(x.life)), 0.0)
	if longest > 0.0 and longest < 5.0:
		await create_timer(longest + 0.4).timeout
		ok(get_nodes_in_group("thrown").is_empty(), "%.1f s later they are gone" % (longest + 0.4))
	# many at once: no more than the rule lets lie, and none outlives its world
	if not list.is_empty():
		var late: Dictionary = (list[0] as Dictionary).duplicate()
		late.delay = 0.3
		for i in 60:
			ready.show(amb, node, list, Vector3.INF, {})
		ready.show(amb, node, [late], Vector3.INF, {})
		await process_frame
		await process_frame
		var most: int = load("res://viewer/rules.gd").whole("world.thrown_most", 24)
		ok(get_nodes_in_group("thrown").size() == most, "of 60 at once %d lie" % get_nodes_in_group("thrown").size())
		amb.free()
		await create_timer(0.5).timeout
		ok(get_nodes_in_group("thrown").is_empty(), "with their world they are gone, one that was still to come too")
	else:
		amb.free()
	holder.free()
	for m in r[0].values():
		if m != null:
			m.free()
