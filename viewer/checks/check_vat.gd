# A check of the motion kept in textures (docs/10_actors.md M18c, M18d, scenes.gd _with_vat): the gates that open by it are read
# as the scene's worker reads them, put down, opened and looked at.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_vat.gd -- <game dir> <definitions.json> [actor ...]
extends SceneTree

# a gate of each model whose door the records name: south, crypt, jail, flooded halls, mine, city; then a soft one (M18d),
# the sac of Kor Dragan, which bursts as it opens and as it dies
const ACTORS := [1247424, 1247713, 1083210, 1926502, 1083215, 1247519, 688557]

var failed := 0
var game = null
var scenes = null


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
		print("check_vat: cannot open the game")
		quit(2)
		return
	game.storage = s
	game.game_dir = args[0]
	scenes = load("res://viewer/scenes.gd").new()
	var actors: Array = Array(args.slice(2)).map(func(a): return int(a)) if args.size() > 2 else ACTORS
	for act in actors:
		_gate(act)
	print("check_vat: %d failed" % failed)
	scenes.free()
	quit(1 if failed > 0 else 0)


func _gate(act: int) -> void:
	var t := Time.get_ticks_usec()
	var r: Array = scenes._actors_read([act], {}, {}, 0, 64)
	var e: Dictionary = r[1].get(act, {})
	print("%d (%s): read in %.0f ms" % [act, game.storage.sno_name(int(e.get("app", -1))), (Time.get_ticks_usec() - t) / 1000.0])
	if not e.has("open"):
		ok(false, "it has a clip of its opening")
		return
	var clip: Dictionary = e.open
	if (clip.tracks as Array).any(func(x): return x.has("shape")):
		_soft(act, r, e)
		return
	var pieces: Array = (clip.tracks as Array).filter(func(x): return String(x.bone).begins_with("vat_"))
	var model: Node3D = r[0].values()[0]
	var skel: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	ok(pieces.size() > 0 and clip.has("passes"), "%d pieces move, %d keys in %.2f s, free to pass after %.2f s" % [pieces.size(), int(clip.keys), float(clip.length), float(clip.get("passes", 0.0))])
	ok(pieces.all(func(x): return skel.find_bone(String(x.bone)) >= 0), "each has a bone in the model (%d bones)" % skel.get_bone_count())
	ok(e.has("anims") and (e.anims.made as Dictionary).has("open"), "its clips are animations already")
	# put down and opened, as ambient.gd does
	var holder := Node3D.new()
	root.add_child(holder)
	var node: Node3D = model.duplicate()
	holder.add_child(node)
	var amb = load("res://viewer/ambient.gd").new()
	root.add_child(amb)
	t = Time.get_ticks_usec()
	amb.setup(game.storage, [{"node": node, "holder": holder, "clips": e, "actor": act}], null)
	print("        put down in %.1f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
	var a: Dictionary = amb.actors[0]
	var sk: Skeleton3D = (a.node as Node3D).find_children("*", "Skeleton3D", true, false)[0]
	var body := float(a.radius)
	ok(amb._open(a) and a.get("opening", false) and not a.get("opened", false) and float(a.radius) == body, "it opens, and nobody passes yet")
	ok(not amb._open(a), "it does not open twice")
	var player: AnimationPlayer = a.player
	player.seek(0.0, true)
	var off := 0.0
	for x in pieces:
		var b := sk.find_bone(String(x.bone))
		off = maxf(off, (sk.get_bone_global_pose(b).origin - sk.get_bone_global_rest(b).origin).length())
		off = maxf(off, sk.get_bone_global_pose(b).basis.get_rotation_quaternion().angle_to(Quaternion.IDENTITY))
	ok(off < 0.02, "at its first moment it is as it stood closed (the most off: %.4f)" % off)
	amb.open_already(a)
	ok(a.get("opened", false) and not a.get("opening", false) and float(a.radius) == 0.0, "open, one passes")
	# where the pieces lie, and how clear the way through its middle is
	var low := INF
	var moved := 0
	for x in pieces:
		var b := sk.find_bone(String(x.bone))
		var g := sk.get_bone_global_pose(b).origin
		low = minf(low, g.z)
		moved += 1 if g.distance_to(sk.get_bone_global_rest(b).origin) > 0.1 else 0
	ok(moved > 0 and low > -1.0, "%d pieces lie elsewhere, the lowest %.2f m" % [moved, low])
	amb.free()
	holder.free()
	for m in r[0].values():
		if m != null:
			m.free()


# A soft body: its meshes have the frames as shapes, and the clip's weights are those of one frame or of two neighbours.
func _soft(act: int, r: Array, e: Dictionary) -> void:
	var clip: Dictionary = e.open
	var shapes: Array = (clip.tracks as Array).filter(func(x): return x.has("shape"))
	var model: Node3D = r[0].values()[0]
	var have: Dictionary = load("res://viewer/clip_anim.gd").shapes_of(model)
	ok(shapes.all(func(x): return have.has(String(x.shape))), "%d shapes, each in the model (%d there), %d keys, free to pass after %.2f s" % [shapes.size(), have.size(), int(clip.keys), float(clip.get("passes", 0.0))])
	var holder := Node3D.new()
	root.add_child(holder)
	var node: Node3D = model.duplicate()
	holder.add_child(node)
	var amb = load("res://viewer/ambient.gd").new()
	root.add_child(amb)
	amb.setup(game.storage, [{"node": node, "holder": holder, "clips": e, "actor": act}], null)
	var a: Dictionary = amb.actors[0]
	ok(amb._open(a) and a.get("opening", false) and float(a.get("passes", 0.0)) > 0.0, "it opens by its motion, and nobody passes yet")
	var most := 0.0
	var last := 0.0
	var player: AnimationPlayer = a.player
	for i in 41:
		player.seek(player.current_animation_length * i / 40.0, true)
		last = _weights(node)
		most = maxf(most, last)
		if i == 0:
			ok(last < 0.001, "at its first moment it is as it stood")
	ok(absf(most - 1.0) < 0.01 and absf(last - 1.0) < 0.01, "its weights are never more than one shape's (%.3f), at the end one is whole (%.3f)" % [most, last])
	# the death puts another look's meshes in place of these: the clip finds them
	if e.get("deaths", {}).has(-1) or not (e.get("deaths", {}) as Dictionary).is_empty():
		amb._come_apart(a, 0, Vector3.INF)
		player.seek(player.get_animation("death").length, true)
		var shown := 0.0
		for m in node.find_children("*", "MeshInstance3D", true, false):
			if (m as MeshInstance3D).visible:
				for i in (m as MeshInstance3D).get_blend_shape_count():
					shown += (m as MeshInstance3D).get_blend_shape_value(i)
		ok(shown > 0.99, "as it dies the meshes that are seen move (%.3f)" % shown)
	amb.free()
	holder.free()
	for m in r[0].values():
		if m != null:
			m.free()


# The sum of the shapes' weights of the mesh with the most.
func _weights(node: Node) -> float:
	var most := 0.0
	for m in node.find_children("*", "MeshInstance3D", true, false):
		var sum := 0.0
		for i in (m as MeshInstance3D).get_blend_shape_count():
			sum += (m as MeshInstance3D).get_blend_shape_value(i)
		most = maxf(most, sum)
	return most
