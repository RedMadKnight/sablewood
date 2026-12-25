# S6/S8. An Animation from a clip as SwStorage.animation_clip gives it, driving the bones of
# `skeleton` (a node under `root`). Shared by the model viewer and the scene viewer.
extends RefCounted


# Returns [Animation, bones driven].
static func build(clip: Dictionary, root: Node, skeleton: Skeleton3D) -> Array:
	var fps: float = clip.fps
	var keys: int = clip.keys
	var anim := Animation.new()
	anim.length = maxf(clip.length, 1.0 / fps)
	anim.loop_mode = Animation.LOOP_LINEAR if clip.loop else Animation.LOOP_NONE
	var skel_path := root.get_path_to(skeleton)
	var bound := 0
	for t in clip.tracks:
		if skeleton.find_bone(t.bone) < 0:
			continue
		bound += 1
		var path := NodePath("%s:%s" % [skel_path, t.bone])
		var rot: PackedFloat32Array = t.rotation
		var pos: PackedFloat32Array = t.translation
		var scl: PackedFloat32Array = t.scale
		var ri := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(ri, path)
		var pi := anim.add_track(Animation.TYPE_POSITION_3D)
		anim.track_set_path(pi, path)
		var si := -1
		if scl.size() == keys * 3:
			si = anim.add_track(Animation.TYPE_SCALE_3D)
			anim.track_set_path(si, path)
		for k in keys:
			var time := k / fps
			anim.rotation_track_insert_key(ri, time, Quaternion(rot[k * 4], rot[k * 4 + 1], rot[k * 4 + 2], rot[k * 4 + 3]))
			anim.position_track_insert_key(pi, time, Vector3(pos[k * 3], pos[k * 3 + 1], pos[k * 3 + 2]))
			if si >= 0:
				anim.scale_track_insert_key(si, time, Vector3(scl[k * 3], scl[k * 3 + 1], scl[k * 3 + 2]))
	return [anim, bound]
