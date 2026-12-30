# The clips of actors nobody sees (unseen_rest.gd): while the camera goes along over a crowd, nobody in the picture is ever
# left asleep, nor anyone after a jump or a turn of it; the look at those who wait is spread over frames. No game files, no window.
#   Godot --headless --path <repo> res://viewer/checks/check_unseen.tscn
extends Node3D

const UnseenRest = preload("res://viewer/unseen_rest.gd")
const HOW_MANY := 400
var _fails := 0


func _say(good: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if good else "FAIL", what])
	if not good:
		_fails += 1


func _ready() -> void:
	_run.call_deferred()


# The clips of those behind the camera are where they would be had each been moved in every frame, those that end have ended,
# and one who is shown has the pose of his clip in that frame.
func _clips(rest, view: Viewport) -> void:
	var actors := []
	var beside := []      # the same, moved in every frame
	for i in 12:
		for who in 2:
			var n := Node3D.new()
			add_child(n)
			n.position = Vector3(-500, i, 0)
			var sk := Skeleton3D.new()
			sk.name = "S"
			n.add_child(sk)
			sk.add_bone("b")
			var clip := Animation.new()
			clip.length = 1.0 + i * 0.1
			clip.loop_mode = [Animation.LOOP_LINEAR, Animation.LOOP_NONE, Animation.LOOP_PINGPONG][i % 3]
			clip.add_track(Animation.TYPE_POSITION_3D)
			clip.track_set_path(0, "S:b")
			clip.position_track_insert_key(0, 0.0, Vector3.ZERO)
			clip.position_track_insert_key(0, clip.length, Vector3(clip.length, 0, 0))
			var lib := AnimationLibrary.new()
			lib.add_animation("walk", clip)
			var p := AnimationPlayer.new()
			n.add_child(p)
			p.add_animation_library("", lib)
			p.play("walk", -1, 0.7 + 0.05 * i)
			if who == 0:
				actors.append({"node": n, "player": p, "radius": 0.5, "fight": {"state": "chase"}})
			else:
				p.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
				p.advance(0.0)
				beside.append(p)
	rest._look = -10.0
	rest.tick(actors, view, 0.0)
	var off := 0.0
	var ended := 0
	for k in 100:
		for p in beside:
			p.advance(0.03)
		if k == 40:
			actors[0].player.speed_scale = 0.0
			beside[0].speed_scale = 0.0
		elif k == 60:
			actors[0].player.speed_scale = 1.0
			beside[0].speed_scale = 1.0
		rest.tick(actors, view, 0.03)
	(view.get_camera_3d() as Camera3D).look_at_from_position(Vector3(-500, -20, 30), Vector3(-500, 0, 0), Vector3(0, 0, 1))
	rest.tick(actors, view, 0.0)
	for i in actors.size():
		var p: AnimationPlayer = actors[i].player
		if p.is_playing() != beside[i].is_playing():
			ended += 1
		var here: Vector3 = (actors[i].node.get_node("S") as Skeleton3D).get_bone_pose_position(0)
		var there: Vector3 = (beside[i].get_parent().get_node("S") as Skeleton3D).get_bone_pose_position(0)
		off = maxf(off, here.distance_to(there))
	_say(ended == 0 and off < 0.05, "12 clips unseen for 3 s, then shown: %d ended otherwise, the poses %.3f off at most" % [ended, off])


func _run() -> void:
	var clip := Animation.new()
	clip.length = 1.0
	clip.loop_mode = Animation.LOOP_LINEAR
	var lib := AnimationLibrary.new()
	lib.add_animation("idle", clip)
	var actors := []
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in HOW_MANY:
		var n := Node3D.new()
		add_child(n)
		n.position = Vector3(rng.randf_range(-20, 180), rng.randf_range(-40, 40), 0)
		var p := AnimationPlayer.new()
		n.add_child(p)
		p.add_animation_library("", lib)
		p.play("idle")
		actors.append({"node": n, "player": p, "radius": 0.5})
	var cam := Camera3D.new()
	add_child(cam)
	cam.fov = 30.0
	cam.far = 300.0
	cam.look_at_from_position(Vector3(0, -20, 30), Vector3.ZERO, Vector3(0, 0, 1))
	cam.make_current()
	await get_tree().process_frame
	var rest = UnseenRest.new()
	var view := get_viewport()
	rest.tick(actors, view, 0.02)
	rest.tick(actors, view, 0.02)
	_say(rest.resting > HOW_MANY / 2, "most of them rest (%d of %d)" % [rest.resting, HOW_MANY])
	var asleep := 0
	var woke := 0
	var most := 0
	var times := []
	for step in [[0.09, 0.02], [0.45, 0.1], [1.4, 0.3]]:      # m and s a frame: 4.5 m/s at 50, 10 and 3 frames a second
		cam.position.x = 0.0
		for i in int(100.0 / step[0]):
			cam.position.x += step[0]
			var was: int = rest.resting
			var t := Time.get_ticks_usec()
			rest.tick(actors, view, step[1])
			times.append(Time.get_ticks_usec() - t)
			woke += maxi(0, was - rest.resting)
			var planes := cam.get_frustum()
			for a in actors:
				if UnseenRest._in(planes, (a.node as Node3D).global_position, 0.0) and rest.unseen(a):
					asleep += 1
			most = maxi(most, rest._round_part)
	times.sort()
	_say(asleep == 0 and woke > 50, "the camera goes 100 m over them at three paces: %d in the picture asleep, %d awoken" % [asleep, woke])
	_say(most > 0 and most <= ceili(HOW_MANY / 4.0), "no more than %d of those who wait looked at in one frame" % most)
	print("check: a look takes %.2f ms in the middle, %.2f at the 95th of a hundred, %.2f at most" % [times[times.size() / 2] / 1000.0, times[times.size() * 95 / 100] / 1000.0, times[-1] / 1000.0])
	var bad := 0
	for i in 40:
		cam.position.x = rng.randf_range(0, 150)
		if i % 2:
			cam.rotate_z(0.3)
		rest.tick(actors, view, 0.02)
		var planes := cam.get_frustum()
		for a in actors:
			if UnseenRest._in(planes, (a.node as Node3D).global_position, 0.0) and rest.unseen(a):
				bad += 1
	_say(bad == 0, "jumps and turns of the camera: %d asleep in the picture in the same frame" % bad)
	await _clips(rest, view)
	print("check: %s" % ("all well" if _fails == 0 else "%d FAILED" % _fails))
	get_tree().quit(1 if _fails else 0)
