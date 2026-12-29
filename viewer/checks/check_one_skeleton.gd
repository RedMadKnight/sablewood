extends SceneTree
## Check of one_skeleton.gd: what generated people wear, hung on their own skeleton, stands where it stood on skeletons of its own.
##   Godot --headless --path <repo> --script res://viewer/checks/check_one_skeleton.gd -- <game dir> <definitions.json> [actor ...]
const One = preload("res://viewer/one_skeleton.gd")
const Follower = preload("res://viewer/pose_follower.gd")
const Folk = preload("res://viewer/townsfolk.gd")
const ClipAnim = preload("res://viewer/clip_anim.gd")
var failed := 0
var looks := 0      # bodies with meshes of their own that took a death's look
var st


func _initialize() -> void:
	_run.call_deferred()


func _scene(glb: PackedByteArray) -> Node3D:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if glb.is_empty() or doc.append_from_buffer(glb, "", state) != OK:
		return null
	return doc.generate_scene(state) as Node3D


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	st = ClassDB.instantiate("SwStorage")
	if not st.open(args[0]) or not st.load_definitions(args[1]):
		print("FAIL the game does not open")
		quit(1)
		return
	var actors := []
	for a in args.slice(2):
		actors.append(int(a))
	if actors.is_empty():      # six of the people the game puts together from parts
		var all: Array = st.toc_entries(1)
		for i in range(0, all.size(), 7):
			if String(all[i].name).begins_with("NPC_") and st.sno_name(int(st.actor_animations(int(all[i].id)).get("appearance", -1))).ends_with("_invisible"):
				actors.append(int(all[i].id))
				if actors.size() == 6:
					break
	for act in actors:
		_one(act)
	print("check_one_skeleton: %d people, %d bodies took a look, %d failed" % [actors.size(), looks, failed])
	quit(1 if failed > 0 or actors.is_empty() else 0)


# How far apart the two sets of meshes stand: each bind's bone moves three points.
func _apart(before: Array, own: Skeleton3D, after: Array, skel: Skeleton3D) -> float:
	var worst := 0.0
	for i in before.size():
		var x: MeshInstance3D = before[i]
		var y: MeshInstance3D = after[i]
		for k in x.skin.get_bind_count():
			var bone := x.skin.get_bind_bone(k) if x.skin.get_bind_name(k) == &"" else own.find_bone(x.skin.get_bind_name(k))
			var p: Transform3D = x.global_transform * own.get_bone_global_pose(bone) * x.skin.get_bind_pose(k)
			var q: Transform3D = y.global_transform * skel.get_bone_global_pose(y.skin.get_bind_bone(k)) * y.skin.get_bind_pose(k)
			for v in [Vector3.ZERO, Vector3(0.3, 0.2, 1.7)]:
				worst = maxf(worst, (p * v).distance_to(q * v))
	return worst


func _one(act: int) -> void:
	var info: Dictionary = st.actor_animations(act)
	var app := int(info.appearance)
	var body := _scene(st.model_glb(app, 0, 0))
	root.add_child(body)
	var skel: Skeleton3D = body.find_children("*", "Skeleton3D", true, false)[0]
	var clip: Animation = ClipAnim.build(st.animation_clip(int(info.animations.AnimKey_Neutral), app), body, skel)[0]
	var player := AnimationPlayer.new()
	body.add_child(player)
	var lib := AnimationLibrary.new()
	lib.add_animation("idle", clip)
	player.add_animation_library("", lib)
	player.play("idle")
	var hung := 0
	var kept := 0
	var worst := 0.0
	var pairs := []
	for part in (st.npc(act, 0) as Dictionary).get("parts", []):
		var glb: PackedByteArray = st.model_glb(int(part.appearance), 0, 0)
		var a := _scene(glb)
		var b := _scene(glb)
		var own: Array = a.find_children("*", "Skeleton3D", true, false) if a != null else []
		if own.is_empty():
			continue
		body.add_child(a)
		body.add_child(b)
		var before: Array = a.find_children("*", "MeshInstance3D", true, false)
		var follow = Follower.new()
		a.add_child(follow)
		follow.setup(skel, own[0])
		if not One.hang(skel, b, b.find_children("*", "Skeleton3D", true, false)[0], str(act)):
			kept += 1
			continue
		hung += 1
		var after: Array = b.find_children("*", "MeshInstance3D", true, false)
		if after.size() != before.size():
			failed += 1
			print("  FAIL %d: %d meshes of %d" % [act, after.size(), before.size()])
			continue
		for t in [0.0, 0.37, 0.81]:
			player.seek(clip.length * t, true)
			follow._follow()
			worst = maxf(worst, _apart(before, own[0], after, skel))
		pairs.append([before, own[0], after, follow])
	# he rises from his marker's stance to talk and settles in it again (townsfolk.gd): the clothes go with him
	if hung > 0 and info.animations.has("AnimKey_Walk"):
		var other: Animation = ClipAnim.build(st.animation_clip(int(info.animations.AnimKey_Walk), app), body, skel)[0]
		var a := {"actor": act, "node": body, "player": player, "idle_own": other}
		for step in ["rise", "settle"]:
			var was := skel.get_bone_global_pose(mini(20, skel.get_bone_count() - 1)).origin
			if step == "rise":
				Folk.rise(a)
			else:
				Folk.settle(a)
			player.advance(0.9)
			var went: float = was.distance_to(skel.get_bone_global_pose(mini(20, skel.get_bone_count() - 1)).origin)
			var is_on := player.current_animation == ("own_idle" if step == "rise" else "idle")
			for p in pairs:
				p[3]._follow()
				worst = maxf(worst, _apart(p[0], p[1], p[2], skel))
			if not is_on or went < 1e-5:
				failed += 1
				print("  FAIL %d: %s: plays %s, a bone went %.4f m" % [act, step, player.current_animation, went])
	# the look his death gives his body leaves his clothes alone (ambient.gd _dead_look)
	if hung > 0:
		var amb = load("res://viewer/ambient.gd").new()
		root.add_child(amb)
		var bare := body.find_children("*", "MeshInstance3D", true, false).filter(func(m): return m.visible and m.get_node_or_null(m.skeleton) == skel and not m.has_meta(One.WORN))
		# one with nothing to draw (the body's own look, never drawn), then one with meshes for the same bones: a piece's
		amb._dead_look({"node": body, "actor": act}, st.model_glb(app, 0, 0), 0)
		var stays := pairs.all(func(p): return (p[0] + p[2]).all(func(m): return m.visible))
		if not stays:
			failed += 1
			print("  FAIL %d: a death's look with nothing to draw takes the clothes" % act)
		for part in st.npc(act, 0).parts:
			var glb: PackedByteArray = st.model_glb(int(part.appearance), 0, 0)
			var like := _scene(glb)
			var fits: bool = like != null and (like.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D).get_bone_count() == skel.get_bone_count()
			if like != null:
				like.free()
			if fits:
				var had := skel.get_child_count()
				amb._dead_look({"node": body, "actor": act}, glb, 0)
				looks += 1 if skel.get_child_count() > had else 0
				break
		var worn_seen := pairs.all(func(p): return p[2].all(func(m): return is_instance_valid(m) and m.visible))
		if not worn_seen or bare.any(func(m): return m.visible):
			failed += 1
			print("  FAIL %d: a death's look: clothes seen %s, of the body's %d meshes %d stay" % [act, worn_seen, bare.size(), bare.filter(func(m): return m.visible).size()])
		amb.free()
	if worst > 0.0005:
		failed += 1
	print("  %s %d %s: %d pieces on its own skeleton, %d keep theirs, farthest apart %.6f m" % ["ok  " if worst <= 0.0005 else "FAIL", act, st.sno_name(act), hung, kept, worst])
	body.free()
