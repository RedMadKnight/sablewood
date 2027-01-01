extends SkeletonModifier3D
# The head (and the chest a little) turned to the one who is looked at, laid on whatever the body plays.
# From the game: AppearanceDefinition.tStructure.ptBoneData[].tLookAtData, filled in the people's own models and the heroes' (the models of
#   the cutscenes and of most crowds have none: they turn no head):
#   flRange                  m: nobody farther is looked at (5 to 12);
#   arBones[]                tHardpointLookAt: the hardpoint that is aimed (hp_lookat on the head, hp_chestfront on the chest); aYawMin, aYawMax,
#                            aPitchMin, aPitchMax, aPitchOffset: how far; aSpeed radians a second; flDelay s; bYawOnly (11 of 13: it only turns aside);
#   tHardpointLinkLookAtTarget  the hardpoint the others look at: the head.
# HYPOTHESIS: the angles are from where the body faces (+x; the heroes' are not the same to both sides, as they stand askew); the chest goes
#   first and the head does the rest; who is beyond the limit is looked at as far as it goes. OURS: eased over the animation by turning the
#   bones about the body's up, the animation's own nods stay.
# NOT USED: tDisabledInnerYaw, tDisabledInnerPitch and tCustomEnabledYaw (nought in nearly all), tSlopeBone (none), unk_5115351 (10 degrees).

const Rest = preload("res://viewer/skeleton_rest.gd")
const NAME := "TalkLook"
const DONE := 0.002        # rad

static var _models := {}   # appearance -> read_model()
static var _actors := {}   # actor -> its appearance's

var _of := {}
var _bones := []           # [bone, its entry]
var _turned := []          # [yaw, pitch] of each now
var _to = null             # Node3D looked at; null: nobody, the head goes back
var _to_high := 1.6        # how high over its place the eyes are, m
var _since := 0.0
var _frame := -1


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


## For the worker: how the actor's model looks at others, {} when it does not. Kept.
static func read(st, actor: int) -> Dictionary:
	if not _actors.has(actor):
		var app := int((st.actor_animations(actor) as Dictionary).get("appearance", -1))
		if not _models.has(app):
			_models[app] = read_model(JSON.parse_string(st.record_json(app)) if app > 0 else null, st.model_info(app) if app > 0 and st.has_method("model_info") else {})
		_actors[actor] = _models[app]
	return _actors[actor]


## What is known of the actor; null: not read yet.
static func known(actor: int):
	return _actors.get(actor)


## {"range", "high" (of the eyes, m; 0: not told), "bones": [{"bone", "at" (the hardpoint in the bone), "yaw", "pitch": [least, most], "aside", "offset", "speed",
## "delay"}], the chest before the head}.
static func read_model(r, info: Dictionary) -> Dictionary:
	var data = r.tStructure.get("ptBoneData") if r is Dictionary and r.get("tStructure") is Dictionary else null
	var l = data[0].get("tLookAtData") if data is Array and not data.is_empty() and data[0] is Dictionary else null
	if not (l is Dictionary):
		return {}
	var rests := {}
	var deep := {}
	for b in info.get("skeleton", []):
		rests[String(b.name)] = Transform3D(Basis((b.rotation as Quaternion).normalized()), b.position)
		deep[String(b.name)] = rests.size()      # (a bone stands after its parent)
	var points := {}
	for h in info.get("hardpoints", []):
		points[int(h.hash)] = h
	var out := {"range": float(l.get("flRange", 0.0)), "high": 0.0, "bones": []}
	var eyes = points.get(_hash(l.get("tHardpointLinkLookAtTarget")))
	if eyes != null:
		out.high = (eyes.position as Vector3).z
	for b in l.get("arBones", []):
		var h = points.get(_hash(b.get("tHardpointLookAt")))
		if h == null or not rests.has(String(h.bone)):
			continue
		out.bones.append({"bone": String(h.bone), "at": (rests[String(h.bone)] as Transform3D).affine_inverse() * (h.position as Vector3), "aside": int(b.get("bYawOnly", 1)) != 0,
			"yaw": [float(b.get("aYawMin", 0.0)), float(b.get("aYawMax", 0.0))], "pitch": [float(b.get("aPitchMin", 0.0)), float(b.get("aPitchMax", 0.0))],
			"offset": float(b.get("aPitchOffset", 0.0)), "speed": float(b.get("aSpeed", PI)), "delay": float(b.get("flDelay", 0.0))})
	(out.bones as Array).sort_custom(func(a, b): return deep[a.bone] < deep[b.bone])
	return out if not out.bones.is_empty() else {}


static func _hash(link) -> int:
	return int((link.get("tInfo", {}) as Dictionary).get("dwHash", 0)) if link is Dictionary else 0


## `who` (a person's node, or the hero's model) looks at `to` from now on; null: no more. `of`: read(). False when nothing of it can turn.
static func look(who: Node, of: Dictionary, to, high := 0.0) -> bool:
	var any := false
	if not is_instance_valid(who):
		return false
	for skel in ([who] if who is Skeleton3D else []) + who.find_children("*", "Skeleton3D", true, false):
		var m = skel.get_node_or_null(NAME)
		if m == null:
			if to == null or of.is_empty():
				continue
			m = new()
			m.name = NAME
			m.active = false
			skel.add_child(m)
			skel.move_child(m, 0)      # (before the cloth, which hangs from the pose)
		any = m._begin(skel, of if to != null else m._of, to, high) or any
	return any


func _begin(skel: Skeleton3D, of: Dictionary, to, high: float) -> bool:
	if not is_same(of, _of):
		_of = of
		_bones = []
		for e in of.get("bones", []):
			var b := skel.find_bone(e.bone)
			if b >= 0:
				_bones.append([b, e])
		_turned = _bones.map(func(_b): return [0.0, 0.0])
	if _bones.is_empty():
		return false
	if not is_same(_to, to):
		_since = 0.0
	_to = to
	_to_high = high if high > 0.0 else 1.6
	if not active and to != null:
		active = true
		Rest.settle(skel)
	return true


## How far about the body's up, and up or down, `to` lies from `from` (both in the body's own space).
static func angles(from: Vector3, to: Vector3) -> Vector2:
	var d := to - from
	return Vector2(atan2(d.y, d.x), atan2(d.z, Vector2(d.x, d.y).length()))


func _process_modification_with_delta(_delta: float) -> void:
	var skel := get_skeleton()
	var frame := Engine.get_process_frames()
	var dt := get_process_delta_time() if frame != _frame else 0.0      # (it may be asked for more than once a frame)
	_frame = frame
	_since += dt
	var at := Vector3.INF
	if is_instance_valid(_to) and (_to as Node3D).is_inside_tree():
		var node := _to as Node3D
		at = skel.global_transform.affine_inverse() * (node.global_transform * Vector3(0, 0, _to_high))
		var here := skel.global_transform.affine_inverse().basis.get_scale().x
		if Vector2(at.x, at.y).length() / maxf(here, 0.001) > float(_of.get("range", 0.0)):
			at = Vector3.INF
	else:
		_to = null
	var before := 0.0      # what those under it have turned already
	var still := true
	for i in _bones.size():
		var e: Dictionary = _bones[i][1]
		var b: int = _bones[i][0]
		var pose := skel.get_bone_global_pose(b)
		var want := Vector2.ZERO
		if at != Vector3.INF:
			var a := angles(pose * (e.at as Vector3), at)
			want.x = clampf(a.x - before, e.yaw[0], e.yaw[1])
			want.y = 0.0 if e.aside else clampf(a.y + float(e.offset), e.pitch[0], e.pitch[1])
		if _since >= float(e.delay):
			_turned[i][0] = move_toward(_turned[i][0], want.x, float(e.speed) * dt)
			_turned[i][1] = move_toward(_turned[i][1], want.y, float(e.speed) * dt)
		var yaw: float = _turned[i][0]
		var pitch: float = _turned[i][1]
		if absf(yaw) > DONE or absf(pitch) > DONE:
			still = false
			var front := Vector3(cos(before + yaw), sin(before + yaw), 0)
			var by := Basis(front.cross(Vector3(0, 0, 1)), pitch) * Basis(Vector3(0, 0, 1), yaw)
			var up := skel.get_bone_parent(b)
			var over := skel.get_bone_global_pose(up).basis.orthonormalized() if up >= 0 else Basis.IDENTITY
			skel.set_bone_pose_rotation(b, (over.inverse() * by * pose.basis.orthonormalized()).get_rotation_quaternion())
		before += yaw
	if _to == null and still:
		active = false
		Rest.settle.call_deferred(skel)
