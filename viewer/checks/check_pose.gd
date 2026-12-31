extends SceneTree
## Check of what was moved out of the scripts' frame: poses followed and cloth by the native module against the
## same in script, the clips of actors out of the picture, and the lists of what is to be drawn.
##   godot --headless --path . --script res://viewer/checks/check_pose.gd
const Follower = preload("res://viewer/pose_follower.gd")
const Cloth = preload("res://viewer/cloth_modifier.gd")
const DrawList = preload("res://viewer/draw_list.gd")
const UnseenRest = preload("res://viewer/unseen_rest.gd")
const Rules = preload("res://viewer/rules.gd")
const ROWS := 12
const COLS := 8
var _fails := 0


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _initialize() -> void:
	_run.call_deferred()


# A root bone, one above it, and a bone for each particle of the cloth.
func _skeleton() -> Skeleton3D:
	var s := Skeleton3D.new()
	for b in 2 + ROWS * COLS:
		s.add_bone("bone_%d" % b)
		if b > 0:
			s.set_bone_parent(b, 0 if b == 1 or b >= 2 else -1)
		var at := Vector3(0, 0, 1.0) if b == 1 else (_place(b - 2) if b >= 2 else Vector3.ZERO)
		s.set_bone_rest(b, Transform3D(Basis(Vector3(0, 0, 1), 0.1 * b), at))
	s.reset_bone_poses()
	root.add_child(s)
	return s


func _place(v: int) -> Vector3:
	return Vector3((v % COLS) * 0.08 - 0.28, 0.2, 1.4 - (v / COLS) * 0.08)


func _cloth() -> Dictionary:
	var n := ROWS * COLS
	var c := {"name": "sheet", "vertices": n, "bind": PackedVector3Array(), "inv_mass": PackedFloat32Array(), "weights": PackedFloat32Array(), "drivers": PackedInt32Array(),
		"follower": PackedInt32Array(), "tangent": PackedInt32Array(), "constraints": PackedInt32Array(), "lengths": PackedFloat32Array(),
		"roots": PackedInt32Array(), "tether": PackedFloat32Array(),
		"capsules": [{"bone": 1, "rotation": Quaternion(Vector3(0, 1, 0), 0.4), "position": Vector3(0, 0.1, 0), "height": 0.5, "radius1": 0.16, "radius2": 0.22}]}
	for v in n:
		c.bind.append(_place(v))
		c.inv_mass.append(0.0 if v < COLS else 1.0)
		c.weights.append_array([0.7, 0.3, 0.0, 0.0])
		c.drivers.append_array([1, 0, 0, 0])
		c.follower.append(v + 2)
		c.tangent.append(v + COLS if v + COLS < n else v - COLS)
		c.roots.append(-1 if v < COLS else v % COLS)
		c.tether.append((v / COLS) * 0.08 * 1.02)
		for o in [1 if v % COLS < COLS - 1 else 0, COLS if v + COLS < n else 0]:
			if o > 0:
				c.constraints.append_array([v, v + o])
				c.lengths.append(0.08)
	return c


func _run() -> void:
	_say(ClassDB.class_exists("SwPose"), "the library has SwPose")
	await _cloths()
	_follows()
	await _skeletons()
	await _rests()
	var l := DrawList.new()
	l.begin()
	l.draw_rect(Rect2(1, 2, 3, 4), Color.RED)
	_say(l.changed(), "a first mark is drawn")
	l.begin()
	l.draw_rect(Rect2(1, 2, 3, 4), Color.RED)
	_say(not l.changed(), "the same again is not")
	l.begin()
	l.draw_rect(Rect2(1, 2, 3, 5), Color.RED)
	_say(l.changed(), "a moved one is")
	l.begin()
	_say(l.changed() and not l.changed(), "one gone is, once")
	print("check: %s" % ("all well" if _fails == 0 else "%d FAILED" % _fails))
	quit(1 if _fails else 0)


func _cloths() -> void:
	var c := _cloth()
	var tuning := {"vGravity": [0, 0, -9.8], "flDragFactor": 0.3, "flActorTrackingFactor": 0.4, "nIterations": 2}
	var both := []
	for native in [false, true]:
		var s := _skeleton()
		var m = Cloth.new()
		m.setup(c, s, tuning)
		if not native:
			m._native = false
		m.extra_caps.append([s, 0, Vector3(-0.3, 0.3, 0.8), Vector3(0.3, 0.3, 0.8), 0.07])
		s.add_child(m)
		both.append([s, m])
	var worst := 0.0
	var worst_bone := 0.0
	var hits := 0
	var moved := 0.0
	var took := [0, 0]
	for i in 240:
		await process_frame
		for k in 2:
			var s: Skeleton3D = both[k][0]
			s.position = Vector3(sin(i * 0.05), 0.4 * cos(i * 0.03), 0)
			s.rotation.z = i * 0.02
			s.set_bone_pose_rotation(1, Quaternion(Vector3(1, 0, 0), 0.5 * sin(i * 0.1)))
		# one after the other from the same pose, by hand: the engine's own steps come between frames
		for k in 2:
			var t0 := Time.get_ticks_usec()
			both[k][1]._process_modification()
			took[k] += Time.get_ticks_usec() - t0
		var a: PackedVector3Array = both[0][1].particles()
		var b: PackedVector3Array = both[1][1].particles()
		hits += both[1][1].hits
		if a.size() != b.size():
			worst = INF
			break
		for v in a.size():
			worst = maxf(worst, a[v].distance_to(b[v]))
			moved = maxf(moved, a[v].distance_to(_place(v)))
		for bone in both[0][0].get_bone_count():
			var x: Transform3D = both[0][0].get_bone_global_pose(bone)
			var y: Transform3D = both[1][0].get_bone_global_pose(bone)
			worst_bone = maxf(worst_bone, x.origin.distance_to(y.origin) + (x.basis.x - y.basis.x).length() + (x.basis.y - y.basis.y).length())
	_say(both[1][1]._native is Object, "the piece is the module's")
	_say(moved > 0.05 and hits > 0, "the cloth moves (%.2f m) and meets the capsules (%d times)" % [moved, hits])
	_say(worst < 0.002 and worst_bone < 0.02, "both ways the same: particles %.6f m apart at most, bones %.6f; %.2f ms a step in script, %.3f in the module" % [worst, worst_bone, took[0] / 240000.0, took[1] / 240000.0])
	both[1][0].visible = false
	both[1][1]._process_modification()
	_say(not both[1][1]._started, "hidden, it rests, and will start anew")
	for p in both:
		p[0].free()


func _follows() -> void:
	var from := _skeleton()
	var ends := []
	for native in [false, true]:
		var to := _skeleton()
		var f = Follower.new()
		if not native:
			f._native = null
		to.add_child(f)
		f.setup(from, to)
		ends.append(to)
	for b in from.get_bone_count():
		from.set_bone_pose_position(b, Vector3(b, 0.5, -b))
		from.set_bone_pose_rotation(b, Quaternion(Vector3(0, 1, 0), 0.01 * b))
		from.set_bone_pose_scale(b, Vector3.ONE * (1.0 + 0.01 * b))
	from.skeleton_updated.emit()
	var same := true
	for b in from.get_bone_count():
		for to in ends:
			same = same and to.get_bone_pose(b).is_equal_approx(from.get_bone_pose(b))
	_say(same, "both followers take every bone's pose")
	for s in ends + [from]:
		s.free()


# A skeleton is worked out when its pose changes, and each frame only while its cloth moves (skeleton_rest.gd).
func _skeletons() -> void:
	var skel := _skeleton()
	var to := _skeleton()
	var follow = Follower.new()
	root.add_child(follow)
	follow.setup(skel, to)
	var worked := [0]
	skel.skeleton_updated.connect(func(): worked[0] += 1)
	for i in 3:
		await process_frame
	_say(not skel.is_processing_internal() and skel.modifier_callback_mode_process == Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL, "a skeleton nothing of ours moves is not worked out each frame")
	worked[0] = 0
	skel.set_bone_pose_position(1, Vector3(0, 0, 1.5))
	for i in 3:
		await process_frame
	_say(worked[0] == 1 and to.get_bone_pose_position(1).is_equal_approx(Vector3(0, 0, 1.5)), "a pose set is taken over all the same (%d times)" % worked[0])
	var m = Cloth.new()
	m.setup(_cloth(), skel, {"flDampingFactor": 0.2, "flDragFactor": 0.2, "nIterations": 1})
	m.active = false
	skel.add_child(m)
	_say(skel.modifier_callback_mode_process == Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL, "nor one whose cloth rests")
	m.move(true)
	var before: Vector3 = skel.get_bone_global_pose(40).origin
	for i in 20:
		await process_frame
	var points: PackedVector3Array = m.particles()
	_say(skel.modifier_callback_mode_process == Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_IDLE and points.size() == ROWS * COLS and points[38].distance_to(before) > 0.001, "its cloth moves once it is to")
	m.move(false)
	_say(skel.modifier_callback_mode_process == Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL, "and it rests again")
	root.remove_child(skel)
	m.active = true
	root.add_child(skel)
	_say(skel.modifier_callback_mode_process == Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_IDLE, "one that comes with moving cloth works at once")
	var sim := PhysicalBoneSimulator3D.new()
	to.add_child(sim)
	var was: int = to.modifier_callback_mode_process
	sim.add_child(PhysicalBone3D.new())
	_say(was == Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL and to.modifier_callback_mode_process == Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_IDLE, "one that falls by physics works each frame")
	for s in [follow, skel, to]:
		s.free()


# Two actors with one clip: one in the picture, one far behind the camera.
func _rests() -> void:
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.make_current()
	var actors := []
	for at in [Vector3(0, 0, -10), Vector3(0, 0, 60)]:
		var node := Node3D.new()
		root.add_child(node)
		node.position = at
		var player := AnimationPlayer.new()
		node.add_child(player)
		var clip := Animation.new()
		clip.length = 100.0
		clip.loop_mode = Animation.LOOP_LINEAR
		clip.track_set_path(clip.add_track(Animation.TYPE_VALUE), NodePath(".:scale"))
		clip.track_insert_key(0, 0.0, Vector3.ONE)
		clip.track_insert_key(0, 100.0, Vector3.ONE * 2.0)
		var lib := AnimationLibrary.new()
		lib.add_animation("idle", clip)
		player.add_animation_library("", lib)
		player.play("idle")
		actors.append({"node": node, "player": player, "radius": 0.5})
	var rest := UnseenRest.new()
	Rules.flag("actors.unseen_wait", true)
	Rules._own["actors.unseen_wait"] = false
	var leaps := 0
	var was := 0.0
	for i in 90:
		await process_frame
		rest.tick(actors, root, root.get_process_delta_time())
		var now: float = actors[1].player.current_animation_position
		leaps += 1 if now != was else 0
		was = now
	_say(rest.of == 2 and rest.resting == 1, "one of two rests (%d of %d)" % [rest.resting, rest.of])
	_say(leaps < 60, "its clip went on in %d frames of 90" % leaps)
	# frozen (combat.gd: speed_scale 0) and stunned (a short clip that goes round) out of the picture
	var far: AnimationPlayer = actors[1].player
	for step in [[0.0, "idle"], [1.0, "stunned"]]:
		if step[1] == "stunned":
			var short: Animation = far.get_animation("idle").duplicate()
			short.length = 0.5
			short.loop_mode = Animation.LOOP_LINEAR
			far.get_animation_library("").add_animation("stunned", short)
			far.play("stunned")
		await process_frame
		far.speed_scale = step[0]
		rest.tick(actors, root, 0.0)      # what it was owed until now goes by at the speed it had
		var began: float = far.current_animation_position
		var round := 0
		var before := began
		var t0 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < 1500:
			await process_frame
			rest.tick(actors, root, root.get_process_delta_time())
			round += 1 if far.current_animation_position < before else 0
			before = far.current_animation_position
		if step[0] == 0.0:
			_say(before == began and rest.resting == 1, "frozen, its clip stands still")
		else:
			_say(far.is_playing() and round >= 2, "stunned, its clip goes round (%d times)" % round)
	# one who stands waits with his clip until he may be seen; a fight's clip goes on, and the time waited is not put on it
	Rules._own["actors.unseen_wait"] = true
	far.play("idle")
	for i in 3:
		await process_frame
		rest.tick(actors, root, root.get_process_delta_time())
	var stood: float = far.current_animation_position
	var from := Time.get_ticks_msec()
	while Time.get_ticks_msec() - from < 1200:
		await process_frame
		rest.tick(actors, root, root.get_process_delta_time())
	_say(far.current_animation_position == stood, "one who stands out of the picture waits")
	var blow: Animation = far.get_animation("idle").duplicate()
	blow.length = 1.0
	blow.loop_mode = Animation.LOOP_NONE
	far.get_animation_library("").add_animation("attack", blow)
	actors[1]["fight"] = {"state": "swing"}
	far.play("attack")
	from = Time.get_ticks_msec()
	while Time.get_ticks_msec() - from < 1200 and far.current_animation_position <= 0.0:      # (his turn comes when it comes)
		await process_frame
		rest.tick(actors, root, root.get_process_delta_time())
	_say(far.current_animation == "attack" and far.current_animation_position > 0.0 and far.current_animation_position < 0.55, "his blow begins at its start (%.3f s)" % far.current_animation_position)
	# a cast's part that goes round (ambient.gd: a clip "..._loop") does not wait either while he fights
	var turns: Animation = far.get_animation("idle").duplicate()
	turns.length = 0.5
	far.get_animation_library("").add_animation("attack_cast0_1_loop", load("res://viewer/ambient.gd").looped(turns, "attack_cast0_1_loop"))
	far.play("attack_cast0_1_loop")
	var rounds := 0
	var last := 0.0
	from = Time.get_ticks_msec()
	while Time.get_ticks_msec() - from < 1600:
		await process_frame
		rest.tick(actors, root, root.get_process_delta_time())
		rounds += 1 if far.current_animation_position < last else 0
		last = far.current_animation_position
	_say(turns.loop_mode == Animation.LOOP_LINEAR and rounds >= 2 and not rest._all[far].waits, "his cast that goes round goes on (%d times)" % rounds)
	actors[1].fight.state = "idle"
	from = Time.get_ticks_msec()
	while Time.get_ticks_msec() - from < 600:
		await process_frame
		rest.tick(actors, root, root.get_process_delta_time())
	_say(not rest._all[far].waits, "whatever his state is called")
	# hidden, then shown in the picture: he goes on in that very frame
	actors[1].erase("fight")
	far.play("idle")
	far.seek(0.0, true)
	(actors[1].node as Node3D).visible = false
	(actors[1].node as Node3D).position = Vector3(1, 0, -10)
	for i in 3:
		await process_frame
		rest.tick(actors, root, 0.01)
	(actors[1].node as Node3D).visible = true
	rest.tick(actors, root, 0.01)
	_say(rest.resting == 0 and far.current_animation_position > 0.0 and far.current_animation_position < 0.2, "one shown in the picture goes on at once (%.3f s)" % far.current_animation_position)
	(actors[1].node as Node3D).position = Vector3(0, 0, 60)
	far.play("idle")
	far.seek(actors[0].player.current_animation_position, true)
	from = Time.get_ticks_msec()
	while Time.get_ticks_msec() - from < 700:
		await process_frame
		rest.tick(actors, root, root.get_process_delta_time())
	(actors[1].node as Node3D).position = Vector3(1, 0, -10)
	from = Time.get_ticks_msec()
	while Time.get_ticks_msec() - from < 300:      # (actors.unseen_look)
		await process_frame
		rest.tick(actors, root, root.get_process_delta_time())
	await process_frame
	var apart: float = absf(actors[0].player.current_animation_position - actors[1].player.current_animation_position)
	_say(rest.resting == 0 and apart < 0.15, "back in the picture it goes on as the other does (%.3f s apart)" % apart)
	for a in actors:
		a.node.free()
	cam.free()
