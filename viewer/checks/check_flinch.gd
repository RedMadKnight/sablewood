# A blow's wince lies over the clip that plays (viewer/flinch_modifier.gd): --script res://viewer/checks/check_flinch.gd
extends SceneTree

const Flinch = preload("res://viewer/flinch_modifier.gd")

var _bad := 0

func _say(good: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if good else "FAIL", what])
	if not good:
		_bad += 1


func _clip(turns: Array, length: float) -> Animation:
	var c := Animation.new()
	c.length = length
	var t := c.add_track(Animation.TYPE_ROTATION_3D)
	c.track_set_path(t, NodePath("Skeleton3D:arm"))
	for i in turns.size():
		c.rotation_track_insert_key(t, length * i / (turns.size() - 1), Quaternion(Vector3.RIGHT, turns[i]))
	return c


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var body := Node3D.new()
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	skel.add_bone("arm")
	skel.add_bone("still")
	body.add_child(skel)
	var player := AnimationPlayer.new()
	body.add_child(player)
	var lib := AnimationLibrary.new()
	lib.add_animation("attack", _clip([0.5, 0.5], 5.0))
	lib.add_animation("flinch", _clip([1.0, 1.4, 1.0], 0.6))      # (made in a stance of its own: 1.0)
	player.add_animation_library("", lib)
	root.add_child(body)
	var seen := [0.0]
	skel.skeleton_updated.connect(func(): seen[0] = skel.get_bone_pose_rotation(0).get_angle())
	player.play("attack")
	for i in 5:
		await process_frame
	_say(absf(skel.get_bone_pose_rotation(0).get_angle() - 0.5) < 0.01, "the clip that plays holds the arm at 0.5")
	_say(Flinch.wince(player), "it winces")
	var most := 0.0
	var least := 9.0
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 1000:
		await process_frame
		most = maxf(most, seen[0])
		least = minf(least, seen[0])
	_say(most > 0.75 and most < 0.91 and least > 0.49, "the arm goes to 0.9 and back, not to the wince's own stance: %.2f to %.2f" % [least, most])
	_say(player.current_animation == "attack", "the blow goes on meanwhile: %s" % player.current_animation)
	_say(not skel.get_node(String(Flinch.NAME)).active and absf(skel.get_bone_pose_rotation(0).get_angle() - 0.5) < 0.01, "after it the arm is as the clip has it, and nothing more is reckoned")
	var Ambient = load("res://viewer/ambient.gd")
	_say(is_equal_approx(Ambient.tempo_of(4.5, 4.14), 4.5 / 4.14) and is_equal_approx(Ambient.tempo_of(9.0, 4.0), 1.2) and Ambient.tempo_of(4.0, 0.0) == 1.0,
		"steps go as fast as the ground passes, within the clip's 0.1 to 1.2")
	# a death of two frames, the event at its start: its two frames give the bones' speed
	var Ragdoll = load("res://viewer/ragdoll.gd")
	var dies := Animation.new()
	dies.length = 1.0 / 30.0
	dies.add_track(Animation.TYPE_POSITION_3D)
	dies.track_set_path(0, NodePath("Skeleton3D:arm"))
	dies.position_track_insert_key(0, 0.0, Vector3.ZERO)
	dies.position_track_insert_key(0, 1.0 / 30.0, Vector3(0.1, 0, 0))
	var goes: Dictionary = Ragdoll._clip_speeds(skel, dies, 0.0)
	_say(goes.size() == 1 and (goes[0][0] as Vector3).is_equal_approx(Vector3(3, 0, 0)), "0.1 m in a frame is 3 m/s for the falling bone: %s" % str(goes))
	print("check: %s" % ["all well" if _bad == 0 else "%d FAILED" % _bad])
	quit(1 if _bad > 0 else 0)
