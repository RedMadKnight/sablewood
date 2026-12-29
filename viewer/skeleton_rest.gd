extends RefCounted
# A skeleton is worked out anew when its pose changes, not in every frame. The engine gives each Skeleton3D in the tree a
# PhysicalBoneSimulator3D, a modifier, and one with a modifier is worked out each frame whether it moves or not: 900 of them
# at Meshif's, nearly all standing still, took 8 to 10 ms of each. A pose set by a clip or a script counts as before.
# Those that something of ours moves by itself (cloth_modifier.gd, ragdoll.gd) are worked out each frame while it does.

const Rules = preload("res://viewer/rules.gd")
const REST := Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
const WORK := Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_IDLE


## Every skeleton that comes into the tree from now on (game.gd).
static func watch(tree: SceneTree) -> void:
	tree.node_added.connect(_came)


static func _came(n: Node) -> void:
	if n is Skeleton3D:
		settle(n)
	elif n is PhysicalBone3D and n.get_parent() is PhysicalBoneSimulator3D:      # a body falls by physics (ragdoll.gd)
		settle(n.get_parent().get_parent() as Skeleton3D)


## Whether the skeleton works each frame, by what hangs on it now: asked when a modifier of ours begins or stops.
static func settle(skel: Skeleton3D) -> void:
	if skel == null or skel.modifier_callback_mode_process == Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_PHYSICS:
		return
	var works := not Rules.flag("actors.skeletons_rest", true)
	if not works:
		for c in skel.get_children(true):
			if c is SkeletonModifier3D and (c as SkeletonModifier3D).active and (c.get_script() != null or not c is PhysicalBoneSimulator3D or c.get_child_count() > 0):
				works = true
				break
	skel.modifier_callback_mode_process = WORK if works else REST
