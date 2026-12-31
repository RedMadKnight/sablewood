extends SceneTree
## A clip laid by the library (native SwClip) is the one the script lays (clip_anim.gd build_by_script), key by key.
##   godot --headless --path . --script res://viewer/checks/check_clips.gd
const ClipAnim = preload("res://viewer/clip_anim.gd")
var failed := 0
var kept := 0      # keys the library laid
var of := 0        # of those the script did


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
		if a.track_get_type(t) != b.track_get_type(t) or a.track_get_path(t) != b.track_get_path(t) or a.track_get_key_count(t) < b.track_get_key_count(t):
			return "track %d: %s, %d and %d keys" % [t, a.track_get_path(t), a.track_get_key_count(t), b.track_get_key_count(t)]
		kept += b.track_get_key_count(t)
		of += a.track_get_key_count(t)
		if a.track_get_interpolation_type(t) != b.track_get_interpolation_type(t) or a.track_is_enabled(t) != b.track_is_enabled(t):
			return "how track %d is played" % t
		for k in a.track_get_key_count(t):      # (the library leaves out keys a line passes by: what is played is the same)
			var x = a.track_get_key_value(t, k)
			var at := a.track_get_key_time(t, k)
			var y
			match b.track_get_type(t):
				Animation.TYPE_POSITION_3D: y = b.position_track_interpolate(t, at)
				Animation.TYPE_ROTATION_3D: y = b.rotation_track_interpolate(t, at)
				Animation.TYPE_SCALE_3D: y = b.scale_track_interpolate(t, at)
				_: y = b.track_get_key_value(t, k)      # (the pieces' keep all theirs)
			var off: float = absf(x - y) if x is float else minf(((x as Quaternion) - y).length(), ((x as Quaternion) + y).length()) if x is Quaternion else (x as Vector3).distance_to(y)
			if off > 0.001:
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
	# bones that turn evenly, stand still, or move by leaps: fewer keys, the same motion; and the same from the clip as it is kept
	kept = 0
	of = 0
	var even := PackedFloat32Array()
	var stand := PackedFloat32Array()
	var leap := PackedFloat32Array()
	var ones := PackedFloat32Array()
	for k in 60:
		var q := Quaternion(Vector3.UP, k * 0.01)
		even.append_array([q.x, q.y, q.z, q.w])
		stand.append_array([0.1, 0.2, 0.3])
		leap.append_array([0.0, 1.0 if k in [20, 21, 40] else 0.0, 0.0])
		ones.append_array([1.0, 1.0, 1.0])
	var calm := {"fps": 30.0, "keys": 60, "length": 59 / 30.0, "loop": true, "tracks": [{"bone": "a", "rotation": even, "translation": stand, "scale": ones}, {"bone": "b", "rotation": even, "translation": leap, "scale": PackedFloat32Array()}]}
	var full: Animation = ClipAnim.build_by_script(calm, ^"S", {"a": true, "b": true})[0]
	var small := ClipAnim.compact(calm)
	var said := [_same(full, ClipAnim.build_for(calm, ^"S", {"a": true, "b": true})[0]), _same(full, ClipAnim.build_for(small, ^"S", {"a": true, "b": true})[0])]
	_say(said == ["", ""] and kept * 4 < of, "a calm clip: %d keys of %d kept %s" % [kept, of, said])
	kept = 0
	_say(_same(full, ClipAnim.build_by_script(small, ^"S", {"a": true, "b": true})[0]) == "", "the script lays the compact clip too")
	_say((small.tracks[0].translation as PackedFloat32Array).size() == 3 and (small.tracks[1].translation as PackedFloat32Array).size() == 180 and (calm.tracks[0].translation as PackedFloat32Array).size() == 180, "what stands still is said once")
	# M8: how long a clip takes to come in is its own, unless the one that goes says how long it takes to go
	var lib := AnimationLibrary.new()
	for c in [["still", 0.133, -1.0], ["blow", 0.05, 0.3], ["old", null, null]]:
		var of_it := calm.duplicate()
		if c[1] != null:
			of_it.merge({"blend": c[1], "blend_out": c[2]})
		lib.add_animation(c[0], ClipAnim.build_for(ClipAnim.compact(of_it), ^"S", {"a": true, "b": true})[0])
	var p := AnimationPlayer.new()
	root.add_child(p)
	p.add_animation_library("", lib)
	var into := [ClipAnim.blend(p, "blow", 0.9), ClipAnim.blend(p, "old", 0.9)]
	p.play("still")
	into.append(ClipAnim.blend(p, "blow", 0.9))
	p.play("blow")
	into.append(ClipAnim.blend(p, "still", 0.9))
	_say(into.size() == 4 and is_equal_approx(into[0], 0.05) and is_equal_approx(into[1], 0.9) and is_equal_approx(into[2], 0.05) and is_equal_approx(into[3], 0.3),
		"the seconds from one clip to the next are the records': %s" % [into])
	print("check: by the script %.1f ms, by the library %.1f ms" % ms)
	print("check_clips: %d failed" % failed)
	quit(1 if failed > 0 else 0)
