extends SceneTree
## Check of one_skeleton.gd: what generated people wear, hung on their own skeleton, stands where it stood on skeletons of its own.
##   Godot --headless --path <repo> --script res://viewer/checks/check_one_skeleton.gd -- <game dir> <definitions.json> [actor ...]
const One = preload("res://viewer/one_skeleton.gd")
const Follower = preload("res://viewer/pose_follower.gd")
const ClipAnim = preload("res://viewer/clip_anim.gd")
var failed := 0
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
	print("check_one_skeleton: %d people, %d failed" % [actors.size(), failed])
	quit(1 if failed > 0 or actors.is_empty() else 0)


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
			for i in before.size():
				var x: MeshInstance3D = before[i]
				var y: MeshInstance3D = after[i]
				for k in x.skin.get_bind_count():
					var bone := x.skin.get_bind_bone(k) if x.skin.get_bind_name(k) == &"" else (own[0] as Skeleton3D).find_bone(x.skin.get_bind_name(k))
					var p: Transform3D = x.global_transform * (own[0] as Skeleton3D).get_bone_global_pose(bone) * x.skin.get_bind_pose(k)
					var q: Transform3D = y.global_transform * skel.get_bone_global_pose(y.skin.get_bind_bone(k)) * y.skin.get_bind_pose(k)
					for v in [Vector3.ZERO, Vector3(0.3, 0.2, 1.7)]:
						worst = maxf(worst, (p * v).distance_to(q * v))
	if worst > 0.0005:
		failed += 1
	print("  %s %d %s: %d pieces on its own skeleton, %d keep theirs, farthest apart %.6f m" % ["ok  " if worst <= 0.0005 else "FAIL", act, st.sno_name(act), hung, kept, worst])
	body.free()
