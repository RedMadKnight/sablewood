# A thing in one's hand whose bone some of his clips leave lying (docs/10 "Things in their hands"): the shield of
# skeleton_melee_shield is at his arm as he strikes and on the ground as he stands and walks, for those clips are the
# plain skeleton's. OURS: it is then kept to the hand in every clip as the clip has it that brings it nearest.

const Rules = preload("res://viewer/rules.gd")
const HANDS := {3636304447: 1970829808, 1970829808: 1970829808,      # hp_rightweapon, hp_righthand -> hp_righthand
	4036545548: 760403069, 760403069: 760403069, 3883837147: 760403069, 1410210544: 760403069}      # hp_leftweapon, hp_leftshield, hp_shield -> hp_lefthand


## {"bone", "xf"}: the hand's bone and the thing's place on it, {} when its own bone will do. `info`: model_info of the
## body; `place`: the thing's hardpoint of it; `clips`: animation_clip results.
static func to_hand(info: Dictionary, place: Dictionary, clips: Array) -> Dictionary:
	var hand := {}
	for p in info.get("hardpoints", []):
		if int(p.hash) == int(HANDS.get(int(place.hash), -1)):
			hand = p
	var bones: Array = info.get("skeleton", [])
	var by := {}
	for i in bones.size():
		by[String(bones[i].name)] = i
	if hand.is_empty() or not by.has(String(hand.bone)) or not by.has(String(place.bone)):
		return {}
	var on := _rest(bones[by[String(place.bone)]]).affine_inverse() * _rest(place)      # the thing on its own bone
	var palm := _rest(bones[by[String(hand.bone)]]).affine_inverse() * _rest(hand)
	var near := INF
	var far := 0.0
	var best := Transform3D.IDENTITY
	for clip in clips:
		var tracks := {}
		for t in clip.get("tracks", []):
			tracks[String(t.bone)] = t
		if tracks.is_empty():
			continue
		var h := _at(bones, by, tracks, String(hand.bone))
		var rel := h.affine_inverse() * _at(bones, by, tracks, String(place.bone)) * on
		var d := rel.origin.distance_to(palm.origin)
		far = maxf(far, d)
		if d < near:
			near = d
			best = rel
	if near > Rules.num("play.held_near", 0.35) or far - near < Rules.num("play.held_loose", 0.5):
		return {}
	return {"bone": String(hand.bone), "xf": best}


static func _rest(p: Dictionary) -> Transform3D:
	return Transform3D(Basis((p.rotation as Quaternion).normalized()), p.position as Vector3)


# Where a bone is at a clip's first key; a bone the clip does not key stands as in the bind pose.
static func _at(bones: Array, by: Dictionary, tracks: Dictionary, bone: String) -> Transform3D:
	var out := Transform3D.IDENTITY
	var i: int = by[bone]
	while i >= 0:
		var b: Dictionary = bones[i]
		var up := int(b.parent)
		var t: Dictionary = tracks.get(String(b.name), {})
		var own: Transform3D
		if not t.is_empty() and (t.rotation as PackedFloat32Array).size() >= 4 and (t.translation as PackedFloat32Array).size() >= 3:
			own = Transform3D(Basis(Quaternion(t.rotation[0], t.rotation[1], t.rotation[2], t.rotation[3]).normalized()), Vector3(t.translation[0], t.translation[1], t.translation[2]))
		else:
			own = _rest(b) if up < 0 else _rest(bones[up]).affine_inverse() * _rest(b)
		out = own * out
		i = up
	return out
