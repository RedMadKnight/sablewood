# A foe that is struck winces over what it is doing: its clip of the key AnimKey_Flinch_Forward (that power's
# eAnimationLayer is 12, GetHit's is 0), laid on the pose as how far each bone has turned from the clip's first key.
# HYPOTHESIS: the layer adds; the clips hold whole poses that begin and end in the stance they were made in (docs/10).
extends SkeletonModifier3D

const NAME := "Flinch"
const LEAST := 0.01        # rad: a bone that turns less in the whole clip is left out
const AGAIN := 0.3         # OURS: a blow in the first such share of the clip lets it run on, a later one begins it anew

static var _turning := {}  # clip (by instance id) -> [[bone name, track, inverse of its first key], ...]; {"of": the clip} keeps it

var _clip: Animation = null
var _bones := []           # [bone, track, inverse of its first key]
var _at := 0.0
var _frame := -1


## Struck now: `player` has the clip "flinch".
static func wince(player: AnimationPlayer) -> bool:
	var clip := player.get_animation("flinch")
	var root := player.get_node_or_null(player.root_node)
	if root == null:
		return false
	var m = null
	for skel in ([root] if root is Skeleton3D else []) + root.find_children("*", "Skeleton3D", true, false):
		m = skel.get_node_or_null(NAME)
		if m == null:
			m = new()
			m.name = NAME
			skel.add_child(m)
			skel.move_child(m, 0)      # (before the cloth, which hangs from the pose)
		if m._begin(skel, clip):
			return true
		m.active = false
	return false


func _begin(skel: Skeleton3D, clip: Animation) -> bool:
	if _clip != clip:
		_clip = clip
		_bones = []
		for t in _turns(clip):
			var b := skel.find_bone(t[0])
			if b >= 0:
				_bones.append([b, t[1], t[2]])
	elif active and _at < clip.length * AGAIN:
		return true
	_at = 0.0
	active = not _bones.is_empty()
	return active


static func _turns(clip: Animation) -> Array:
	var id := clip.get_instance_id()
	if not _turning.has(id):
		var out := []
		for t in clip.get_track_count():
			if clip.track_get_type(t) != Animation.TYPE_ROTATION_3D or clip.track_get_key_count(t) < 2:
				continue
			var first: Quaternion = clip.track_get_key_value(t, 0)
			var most := 0.0
			for k in clip.track_get_key_count(t):
				most = maxf(most, first.angle_to(clip.track_get_key_value(t, k)))
			if most > LEAST:
				out.append([String(clip.track_get_path(t).get_concatenated_subnames()), t, first.inverse()])
		_turning[id] = {"of": clip, "turns": out}
	return _turning[id].turns


func _process_modification_with_delta(_delta: float) -> void:
	var frame := Engine.get_process_frames()
	if frame != _frame:      # (`_delta` is 0 when a changed pose asks for it, and it may be asked for more than once a frame)
		_frame = frame
		_at += get_process_delta_time()
	if _clip == null or _at >= _clip.length:
		active = false
		return
	var skel := get_skeleton()
	for b in _bones:
		skel.set_bone_pose_rotation(b[0], skel.get_bone_pose_rotation(b[0]) * (b[2] * _clip.rotation_track_interpolate(b[1], _at)))
