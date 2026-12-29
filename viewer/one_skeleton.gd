extends RefCounted
# What a person wears hangs on the person's own skeleton where that gives the same picture: a coat, trousers, gloves and hair,
# each with a skeleton of its own that took the same pose bone by bone (pose_follower.gd), made 1107 skeletons of 352 actors.
# A worn piece's bone of the same name under the same parents stands where the wearer's stands; one only the piece has keeps
# its rest pose to its parent (as pose_follower.gd leaves it), so its bind goes to that parent, moved by that rest.
# Not for a piece whose own bones move by themselves (cloth_modifier.gd), nor one where that does not hold: it keeps its skeleton.

const WORN := "worn"      # a mark on such a mesh: it is no part of the body itself (ambient.gd _dead_look)
static var _skins := {}   # "kind of wearer|its bones|skin" -> WeakRef of the skin for the wearer's bones, false when it cannot be


## Hangs the meshes of `scene` (a child of `wearer`'s model, its skeleton `own`) on `wearer`; whether it did. `kind`: what
## the wearers with the same skeleton have in common (their actor), for the skins made once for all of them.
static func hang(wearer: Skeleton3D, scene: Node, own: Skeleton3D, kind: String) -> bool:
	var meshes := []
	for n in scene.find_children("*", "", true, false):
		if n is MeshInstance3D and (n as MeshInstance3D).skin != null and n.get_child_count() == 0 and n.get_node_or_null((n as MeshInstance3D).skeleton) == own:
			meshes.append(n)
		elif n is PhysicalBoneSimulator3D and n.get_child_count() == 0:      # (the engine gives one to every skeleton in the tree)
			continue
		elif n is VisualInstance3D or n is Skeleton3D and n != own or n is BoneAttachment3D or n is SkeletonModifier3D or n is AnimationPlayer:
			return false
	var skins := []
	var places := {}
	for m: MeshInstance3D in meshes:
		var key := "%s|%d|%d" % [kind, wearer.get_bone_count(), m.skin.get_instance_id()]
		var had = _skins.get(key)
		if had is WeakRef:
			had = had.get_ref()
		if had == null:
			had = skin_for(wearer, own, m.skin, places)
			_skins[key] = weakref(had) if had != null else false
		if not had is Skin:
			return false
		skins.append(had)
	for i in meshes.size():
		var m: MeshInstance3D = meshes[i]
		var at := m.transform
		var up := m.get_parent()
		while up != scene:
			if up is Node3D:
				at = (up as Node3D).transform * at
			up = up.get_parent()
		m.get_parent().remove_child(m)
		m.owner = null
		scene.add_child(m)
		m.transform = at
		m.skin = skins[i]
		m.skeleton = m.get_path_to(wearer)
		m.set_meta(WORN, true)
	own.get_parent().remove_child(own)
	own.free()
	return true


## The skin `skin` of `own` for the bones of `wearer`; null when a bone it needs does not stand by one of the wearer's.
static func skin_for(wearer: Skeleton3D, own: Skeleton3D, skin: Skin, places := {}) -> Skin:
	var out := Skin.new()
	for i in skin.get_bind_count():
		var b := own.find_bone(skin.get_bind_name(i)) if skin.get_bind_name(i) != &"" else skin.get_bind_bone(i)
		var p := _place(wearer, own, b, places) if b >= 0 else []
		if p.is_empty():
			return null
		out.add_bind(p[0], (p[1] as Transform3D) * skin.get_bind_pose(i) if p[1] != null else skin.get_bind_pose(i))
	return out


# Where a bone of the piece stands: [the wearer's bone, its place from it (null: the same)]; [] where that cannot be said.
static func _place(wearer: Skeleton3D, own: Skeleton3D, b: int, places: Dictionary) -> Array:
	if places.has(b):
		return places[b]
	var out := []
	var over := own.get_bone_parent(b)
	var up := _place(wearer, own, over, places) if over >= 0 else []
	var s := wearer.find_bone(own.get_bone_name(b))
	if s >= 0:
		if wearer.get_bone_parent(s) < 0 and over < 0 or not up.is_empty() and up[1] == null and up[0] == wearer.get_bone_parent(s):
			out = [s, null]
	elif not up.is_empty():
		out = [up[0], own.get_bone_rest(b) if up[1] == null else (up[1] as Transform3D) * own.get_bone_rest(b)]
	places[b] = out
	return out
