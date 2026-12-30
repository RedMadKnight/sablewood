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
	print("check: %s" % ("all well" if _fails == 0 else "%d FAILED" % _fails))
	get_tree().quit(1 if _fails else 0)
