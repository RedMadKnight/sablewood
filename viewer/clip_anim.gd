# S6/S8. An Animation from a clip as SwStorage.animation_clip gives it, driving the bones of
# `skeleton` (a node under `root`). Shared by the model viewer and the scene viewer.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const AnimTree = preload("res://viewer/anim_tree.gd")

# Marks of what is kept on disk (game.gd kept_as) by all who read clips and the keys of an actor's clips:
const CLIP_FORM := "4"      # raised when SwStorage.animation_clip gives a clip another way
const KEYS_FORM := "4"      # raised when SwStorage.actor_animations gives an actor other clips (2: a prefab foe with nothing at its middle)


# Returns [Animation, bones driven].
static func build(clip: Dictionary, root: Node, skeleton: Skeleton3D) -> Array:
	var tracks: Array = clip.tracks
	var shaped: bool = not tracks.is_empty() and (tracks[-1] as Dictionary).has("shape")
	return build_for(clip, root.get_path_to(skeleton), bones_of(skeleton), shapes_of(root) if shaped else {})


# The names of a skeleton's bones, as build_for asks for them.
static func bones_of(skeleton: Skeleton3D) -> Dictionary:
	var out := {}
	for i in skeleton.get_bone_count():
		out[skeleton.get_bone_name(i)] = true
	return out


# The meshes under a root by the names of the shapes they have (scenes.gd _with_vat): name -> [path under the root].
static func shapes_of(root: Node) -> Dictionary:
	var out := {}
	for m in root.find_children("*", "MeshInstance3D", true, false):
		var mesh := (m as MeshInstance3D).mesh as ArrayMesh
		for i in (mesh.get_blend_shape_count() if mesh != null else 0):
			(out.get_or_add(String(mesh.get_blend_shape_name(i)), []) as Array).append(root.get_path_to(m))
	return out


# build() without the nodes, for the worker: the skeleton's path under the root and its bones' names.
# SwClip (native) lays them a track at a time; the script does where the library has no such class (check_clips.gd holds
# the two against each other).
static var native := ClassDB.class_exists("SwClip")
static func build_for(clip: Dictionary, skel_path: NodePath, bones: Dictionary, shapes := {}) -> Array:
	var out: Array = ClassDB.class_call_static("SwClip", "animation", clip, skel_path, bones, shapes) if native else build_by_script(clip, skel_path, bones, shapes)
	if clip.has("sno"):
		(out[0] as Animation).set_meta("sno", int(clip.sno))      # (cloth_modifier.gd: a clip with cloth terms of its own)
	if clip.has("blend"):
		(out[0] as Animation).set_meta("blend", Vector2(clip.blend, clip.get("blend_out", -1.0)))
	return out


# How long the clip `name` takes to come in over the one that plays (docs/08 M8): AnimPermutation.dwBlendTime of the one that
# comes. HYPOTHESIS: a flBlendOutOverrideTime over 0 of the one that goes stands before it. `other`: where the record is not known.
# HYPOTHESIS: between standing and the gaits, and back to them from a power or a blow taken, the actor's animation tree says it
# (anim_tree.gd, the player's "tree"): those clips stand in it by themselves, a power's is put into it.
static func blend(player: AnimationPlayer, name: String, other: float) -> float:
	if not Rules.flag("anim.blend_by_files", true) or not player.has_animation(name):
		return other
	var now := player.current_animation
	if now != "" and now != name and player.has_animation(now):
		var goes: Vector2 = player.get_animation(now).get_meta("blend", Vector2(-1, -1))
		if goes.y > 0.0:
			return goes.y
		if player.has_meta("tree") and Rules.flag("anim.blend_by_tree", true):
			var told := AnimTree.seconds(player.get_meta("tree"), now, name)
			if told >= 0.0:
				return told
	var comes: Vector2 = player.get_animation(name).get_meta("blend", Vector2(-1, -1))
	return comes.x if comes.x >= 0.0 else other


# A clip as it is kept in memory: what stands still in it said once (sw_clip.h compact), which build_for takes too.
static var _compacts := native and ClassDB.class_has_method("SwClip", "compact")
static func compact(clip: Dictionary) -> Dictionary:
	return ClassDB.class_call_static("SwClip", "compact", clip) if _compacts else clip


static func build_by_script(clip: Dictionary, skel_path: NodePath, bones: Dictionary, shapes := {}) -> Array:
	var fps: float = clip.fps
	var keys: int = clip.keys
	var anim := Animation.new()
	anim.length = maxf(clip.length, 1.0 / fps)
	anim.loop_mode = Animation.LOOP_LINEAR if clip.loop else Animation.LOOP_NONE
	var bound := 0
	for t in clip.tracks:
		if t.has("shape"):
			for p in shapes.get(String(t.shape), []):
				var bi := anim.add_track(Animation.TYPE_BLEND_SHAPE)
				anim.track_set_path(bi, NodePath("%s:%s" % [p, t.shape]))
				for k in (t.times as PackedFloat32Array).size():
					anim.blend_shape_track_insert_key(bi, t.times[k], t.weights[k])
				bound += 1
			continue
		if not bones.has(String(t.bone)):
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
		if scl.size() == keys * 3 or (scl.size() == 3 and keys > 0):
			si = anim.add_track(Animation.TYPE_SCALE_3D)
			anim.track_set_path(si, path)
		for k in keys:
			var time := k / fps
			if k * 4 < rot.size():      # (what stands still is said once: compact)
				anim.rotation_track_insert_key(ri, time, Quaternion(rot[k * 4], rot[k * 4 + 1], rot[k * 4 + 2], rot[k * 4 + 3]))
			if k * 3 < pos.size():
				anim.position_track_insert_key(pi, time, Vector3(pos[k * 3], pos[k * 3 + 1], pos[k * 3 + 2]))
			if si >= 0 and k * 3 < scl.size():
				anim.scale_track_insert_key(si, time, Vector3(scl[k * 3], scl[k * 3 + 1], scl[k * 3 + 2]))
	return [anim, bound]
