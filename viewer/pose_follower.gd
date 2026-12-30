# Makes an add-on's own skeleton follow the model's (docs/07 A12, A14): after the model's
# skeleton is posed, every bone with the same name takes the same local pose. Bones only the
# add-on has (cloth bones of a coat, say) keep their rest pose relative to their parent, so they
# move along with it.
extends Node

var source: Skeleton3D
var target: Skeleton3D
static var spent := 0     # microseconds spent following, all together (frame_report.gd tells it)
var _pairs := PackedInt32Array()  # source bone, target bone, ...
var _native = ClassDB.instantiate("SwPose") if ClassDB.class_exists("SwPose") else null   # sw_pose.h: the same loop, null with an older library


# Whether an add-on with bones of its own is moved by the model's: a flail's are its chain's, and the hero has none of them
# (45 of the 821 things the barbarian may hold); such a thing hangs at its hardpoint as one without bones.
static func shares(from: Skeleton3D, to: Skeleton3D) -> bool:
	for b in to.get_bone_count():
		if from.find_bone(to.get_bone_name(b)) >= 0:
			return true
	return false


func setup(from: Skeleton3D, to: Skeleton3D) -> int:
	source = from
	target = to
	var missing := 0
	for b in target.get_bone_count():
		var s := source.find_bone(target.get_bone_name(b))
		if s >= 0:
			_pairs.append(s)
			_pairs.append(b)
		else:
			missing += 1
	source.skeleton_updated.connect(_follow)
	_follow()
	return missing


func _follow() -> void:
	if not is_instance_valid(source) or not is_instance_valid(target):
		return
	var t0 := Time.get_ticks_usec()
	if _native != null:
		_native.follow(source, target, _pairs)
	else:
		for i in range(0, _pairs.size(), 2):
			var s := _pairs[i]
			var t := _pairs[i + 1]
			target.set_bone_pose_position(t, source.get_bone_pose_position(s))
			target.set_bone_pose_rotation(t, source.get_bone_pose_rotation(s))
			target.set_bone_pose_scale(t, source.get_bone_pose_scale(s))
	spent += Time.get_ticks_usec() - t0


# The model may be moved to another parent (a cutscene takes the hero onto its stage): leaving the
# tree drops the link, coming back makes it again, or the add-on stays in its last pose.
func _enter_tree() -> void:
	if is_instance_valid(source) and not source.skeleton_updated.is_connected(_follow):
		source.skeleton_updated.connect(_follow)
		_follow()


func _exit_tree() -> void:
	if is_instance_valid(source) and source.skeleton_updated.is_connected(_follow):
		source.skeleton_updated.disconnect(_follow)
