extends SceneTree
## A clip laid by the library (native SwClip) is the one the script lays (clip_anim.gd build_by_script), key by key.
##   godot --headless --path . --script res://viewer/checks/check_clips.gd
const ClipAnim = preload("res://viewer/clip_anim.gd")
var failed := 0


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	failed += 0 if ok else 1


func _floats(n: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in n:
		out.append(randf_range(-2.0, 2.0))
	return out


func _turns(n: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in n:
		var q := Quaternion(Vector3(randf(), randf(), 1.0).normalized(), randf() * 3.0)
		out.append_array([q.x, q.y, q.z, q.w])
	return out


func _same(a: Animation, b: Animation) -> String:
	if a.length != b.length or a.loop_mode != b.loop_mode or a.get_track_count() != b.get_track_count():
		return "length %.9f and %.9f, loop %d and %d, tracks %d and %d" % [a.length, b.length, a.loop_mode, b.loop_mode, a.get_track_count(), b.get_track_count()]
	for t in a.get_track_count():
		if a.track_get_type(t) != b.track_get_type(t) or a.track_get_path(t) != b.track_get_path(t) or a.track_get_key_count(t) != b.track_get_key_count(t):
			return "track %d: %s, %d and %d keys" % [t, a.track_get_path(t), a.track_get_key_count(t), b.track_get_key_count(t)]
		if a.track_get_interpolation_type(t) != b.track_get_interpolation_type(t) or a.track_is_enabled(t) != b.track_is_enabled(t):
			return "how track %d is played" % t
		for k in a.track_get_key_count(t):
			var x = a.track_get_key_value(t, k)
			var y = b.track_get_key_value(t, k)
			if absf(a.track_get_key_time(t, k) - b.track_get_key_time(t, k)) > 0.0001 or a.track_get_key_transition(t, k) != b.track_get_key_transition(t, k) \
					or not (is_equal_approx(x, y) if x is float else x.is_equal_approx(y)):
				return "key %d of track %d: %s and %s" % [k, t, x, y]
	return ""


func _init() -> void:
	seed(7)
	_say(ClassDB.class_exists("SwClip"), "the library has the class")
	var ms := [0.0, 0.0]
	for keys in [1, 2, 60]:
		var tracks := []
		for b in 40:
			tracks.append({"bone": "bone %d" % b, "rotation": _turns(keys), "translation": _floats(keys * 3), "scale": _floats(keys * 3) if b % 3 == 0 else PackedFloat32Array()})
		for s in 5:
			var times := PackedFloat32Array()
			for k in keys:
				times.append(k * 0.04)
			tracks.append({"shape": "piece %d" % s, "times": times, "weights": _floats(keys)})
		var clip := {"fps": 30.0, "keys": keys, "length": (keys - 1) / 30.0, "loop": keys == 2, "tracks": tracks}
		var bones := {}
		for b in 30:      # (ten tracks have no bone)
			bones["bone %d" % b] = true
		var shapes := {"piece 0": [NodePath("Body/A"), NodePath("Body/B")], "piece 3": [NodePath("Body/A")]}
		var t := Time.get_ticks_usec()
		var x := ClipAnim.build_by_script(clip, ^"Body/Skeleton3D", bones, shapes)
		ms[0] += (Time.get_ticks_usec() - t) / 1000.0
		t = Time.get_ticks_usec()
		var y := ClipAnim.build_for(clip, ^"Body/Skeleton3D", bones, shapes)
		ms[1] += (Time.get_ticks_usec() - t) / 1000.0
		var why := _same(x[0], y[0])
		_say(why == "" and x[1] == y[1] and x[1] == 33, "%d keys: the same animation, %d and %d tracks bound%s" % [keys, x[1], y[1], "" if why == "" else ": " + why])
	print("check: by the script %.1f ms, by the library %.1f ms" % ms)
	print("check_clips: %d failed" % failed)
	quit(1 if failed > 0 else 0)
