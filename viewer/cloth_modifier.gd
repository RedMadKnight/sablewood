# A simple cloth simulation for the model viewer (docs/07 A10). One modifier per cloth piece,
# a child of the Skeleton3D, run after the animation:
#  - kinematic particles (inverse mass 0) follow their driver bones, skinned from the bind pose;
#  - when the actor moves or turns in the world, the simulated particles keep only the tuning's
#    share of that move (flActorTrackingFactor; 1 moves them with it, 0 leaves them behind);
#  - the others fall under gravity (Verlet), damped, and keep the cloth's distance constraints;
#  - each simulated particle stays within its tether (path length to its kinematic root, A10c);
#  - simulated particles are pushed out of the collision capsules on the bones (07 A10b);
#  - the skeleton bones that follow particles are moved onto them and turned towards the
#    particle's tangent neighbour, so the visible cloth, skinned to those bones, moves.
# By the ClothDefinition's own terms (docs/07 A10d; rule cloth.by_record) besides: how firm each kind of thread is, how fast the
# animation draws the cloth back, how much of a bone's way it goes along, the lift of the air, its own wind, rubbing, planes.
# Not the game's solver: its choice of one (eSolverOverride, eBendModel), fFlatten and the impulses are not used.
# The step is done by the native module (sw_pose.h) where the library has it: the script below took most of
# what the skeletons cost in a frame. The script stays for an older library, and check_pose.gd compares the two.
# The cloth of a model that is not shown rests, and starts anew from the pose when it is shown again.
extends SkeletonModifier3D

const Rules = preload("res://viewer/rules.gd")
const SkeletonRest = preload("res://viewer/skeleton_rest.gd")

var cloth: Dictionary
var gravity := Vector3(0, 0, -9.8)  # skeleton space: the model's own axes, Z up
var drag := 0.2                     # share of velocity lost per second (setup: by share())
var lost := 0.2                     # the speed lost in a second, as a rate: flDampingFactor + flDragFactor
var wind := 0.0                     # flWindFactor: how much the air takes hold of it
static var blows := Vector3.ZERO    # the weather's wind, m/s in the engine's axes (weather.gd)
static var forces := Callable()       # (a place, global) -> the speed the blasts give there in this frame (forces.gd)
var terms := {}                     # by the record (_terms); empty: as the rules alone say
var own_wind := Vector3.ZERO        # vSelfWind, m/s in the model's axes
var gusts := [Vector2.ZERO, Vector2.ZERO]     # tSelfWindAmplitudeRange (m/s), tSelfWindFrequencyRange (a second)
var world_wind := 1.0               # flWorldWindStrength: its share of the weather's
var light := 1.0                    # how much more the air has of it than of the commonest cloth (flDensity 2)
var lift := 0.0                     # flLiftFactor
var blast := -1.0                   # flExplosionFactor; below 0: by the rule's weight
var _gust := Vector3.ZERO           # how strong the gust is, how often, where it is in its swing (0 to 1)
var iterations := 4
var stiffness := 1.0
var actor_tracking := 1.0          # share of the skeleton's world move the free particles take
# More colliders on another skeleton (a rider's cloth on the mount's back): [skeleton, bone,
# from, to (bone space), radius]
var extra_caps: Array = []

var _bone_of := {}                  # appearance bone index -> Skeleton3D bone
var _rest_inv := {}                 # Skeleton3D bone -> inverse global rest
var _pos := PackedVector3Array()
var _prev := PackedVector3Array()
var _started := false
static var spent := 0               # microseconds, all pieces together (frame_report.gd tells it)
var _native = null                  # SwPose, once the piece is given to it; false: the script does it
var _last_dt := 1.0 / 60.0
var _last_xf := Transform3D.IDENTITY   # the skeleton's world transform last step


## The terms of a ClothDefinition: its tClothTuning with the wind's fields, which stand beside it.
static func tuning_of(rec) -> Dictionary:
	if not (rec is Dictionary) or not (rec.get("tClothTuning") is Dictionary):
		return {}
	var out: Dictionary = (rec.tClothTuning as Dictionary).duplicate()
	for k in ["flWorldWindStrength", "tSelfWindAmplitudeRange", "tSelfWindFrequencyRange"]:
		if rec.has(k):
			out[k] = rec[k]
	return out


func setup(c: Dictionary, skel: Skeleton3D, tuning: Dictionary) -> void:
	cloth = c
	for b in skel.get_bone_count():
		var parts := skel.get_bone_name(b).split("_")
		if parts.size() >= 2 and parts[0] == "bone":
			_bone_of[int(parts[1])] = b
	_base = tuning
	_now = tuning
	_take(tuning)


func _take(tuning: Dictionary) -> void:
	if tuning.has("vGravity"):
		var g: Array = tuning.vGravity
		gravity = Vector3(g[0], g[1], g[2])
	# HYPOTHESIS: flDampingFactor and flDragFactor are rates a second (a horse's mane has 2.5 and 2.0: no shares);
	# still air holds a cloth that goes through it by its flWindFactor (the horse's tail 0.8, a skirt 0.1, a pouch 0).
	# How hard is not in the record. OURS: rule cloth.air. Its drag alone, 0, let the tail swing on for seconds.
	lost = maxf(0.0, float(tuning.get("flDampingFactor", 0.0))) + maxf(0.0, float(tuning.get("flDragFactor", lost)))
	wind = maxf(0.0, float(tuning.get("flWindFactor", 0.0)))
	drag = share(Rules.num("cloth.air", 10.0))
	actor_tracking = clampf(float(tuning.get("flActorTrackingFactor", 1.0)), 0.0, 1.0)
	iterations = clampi(int(tuning.get("nIterations", 1)) * 4, 4, 16)
	# The game's stiffness (often 0.2-0.7) belongs to its own solver; with ours it lets the
	# cloth stretch far under the game's strong gravity, so the distance constraints stay hard
	# (rule cloth.stiffness).
	stiffness = Rules.num("cloth.stiffness", 1.0)
	terms = _terms(tuning) if Rules.flag("cloth.by_record", true) and tuning.has("flStretchingStiffness") and cloth.has("kinds") else {}
	if terms.is_empty():
		return
	# HYPOTHESIS: metres a second in the model's axes (-2 along X on most, which is behind him); the gusts come on top along the
	# same way, as strong and as often as their two ranges say. OURS: along -X where there is no such wind, a new gust each swing.
	own_wind = _v3(tuning.get("vSelfWind"))
	gusts = [_v2(tuning.get("tSelfWindAmplitudeRange")), _v2(tuning.get("tSelfWindFrequencyRange"))]
	world_wind = float(tuning.get("flWorldWindStrength", 1.0))
	# HYPOTHESIS: of a cloth twice as heavy the air has half the hold. OURS: cloth.air is meant for the commonest, 2.
	light = 2.0 / maxf(float(tuning.get("flDensity", 2.0)), 0.1)
	wind *= light
	drag = share(Rules.num("cloth.air", 10.0))
	lift = maxf(0.0, float(tuning.get("flLiftFactor", 0.0)))
	blast = maxf(0.0, float(tuning.get("flExplosionFactor", 0.0)))


# A10e. Other terms for a time. Its own: those of its look (or, for a figure held up to the eye and on a mount, the look's other ones:
# hero_body.gd). While a clip plays that its look names (arAnimClothOverrides) it goes by that one's; else by what an event told last
# (body_events.gd), until an event without terms gives it its own back. From one to the other its numbers go evenly over the time given.
var _base := {}
var _told = null                    # null: nothing
var _now := {}                      # as it moves now
var _from := {}
var _to = null                      # null: no change under way
var _part := 1.0
var _turns := 0.0                   # s
var _clip := ""                     # the clip that plays, and
var _by = null                      # what its look says of it: {tuning, blend}
var _player = null                  # null: not looked for; false: there is none
var retunes := 0                    # for checks


## An event's terms over `seconds`; null: its own again. `over`: numbers that stand in them in place of the record's.
func tell(tuning, seconds: float, over := {}) -> void:
	var had: Dictionary = _told if _told != null else _base
	_told = null if tuning == null and over.is_empty() else (had if tuning == null else tuning as Dictionary).merged(over, true)
	if _by == null:
		_change(_told if _told != null else _base, seconds)


func _change(to: Dictionary, seconds: float) -> void:
	if is_same(to, _now) or to == _now:
		_to = null
		return
	_from = _now
	_to = to
	_turns = seconds
	_part = 0.0


func _retune(skel: Skeleton3D) -> void:
	if cloth.get("by_clip") is Dictionary and not (_player is bool):
		if not is_instance_valid(_player):
			_player = _player_of(skel)
		var clip: String = (_player as AnimationPlayer).current_animation if _player is AnimationPlayer else ""
		if clip != _clip:
			_clip = clip
			var sno := int((_player as AnimationPlayer).get_animation(clip).get_meta("sno", 0)) if clip != "" else 0
			var by = cloth.by_clip.get(sno)
			if not is_same(by, _by):
				var seconds := float((by if by != null else _by).blend)
				_by = by
				_change(by.tuning if by != null else _told if _told != null else _base, seconds)
	if _to == null:
		return
	_part = minf(_part + _seconds() / _turns, 1.0) if _turns > 0.0 else 1.0
	_now = _to if _part >= 1.0 or not _from.has("flStretchingStiffness") or not _to.has("flStretchingStiffness") else between(_from, _to, _part)
	if is_same(_now, _to):
		_to = null
	_take(_now)
	retunes += 1
	if _native is Object:
		if terms.is_empty() or not _native.cloth_tune(terms, _planes_on()):
			_native = null      # (given to it anew: it has no way back to none)
			_started = false


## Terms on the way from `a` to `b`: its numbers and ranges; what is one thing or another (f..., n..., e..., sno...) is b's at once.
static func between(a: Dictionary, b: Dictionary, part: float) -> Dictionary:
	var out := b.duplicate()
	for k: String in b:
		if k.begins_with("fl") and a.get(k) is float and b[k] is float:
			out[k] = lerpf(a[k], b[k], part)
		elif b[k] is Array and a.get(k) is Array and (a[k] as Array).size() == (b[k] as Array).size() and (b[k] as Array).all(func(x): return x is float):
			out[k] = range((b[k] as Array).size()).map(func(i): return lerpf(a[k][i], b[k][i], part))
	return out


# The player of the body whose clips move `skel`: the nearest above it.
static func _player_of(skel: Skeleton3D):
	var n: Node = skel
	while n != null and not n is Window:
		for c in n.get_children():
			if c is AnimationPlayer:
				return c
		n = n.get_parent()
	return false


## TriggerEventRelaxCloth: so many steps at once from the pose it has, with nothing moving it (docs/07 A10e).
func relax(steps: int) -> void:
	var skel := get_skeleton()
	if skel == null or not active or not skel.is_visible_in_tree():
		return
	_rests = clampi(steps, 0, Rules.whole("cloth.relax_most", 300))
	_rests_new = _rests > 0


var _rests := 0                     # steps still to go
var _rests_new := false
static var _rest_frame := -1
static var _rest_spent := 0         # microseconds in this frame


# HYPOTHESIS, by the fields' names and how they go together over 17,052 records: a stiffness is the share of an error mended in a
# step of a sixtieth of a second (OURS: no thread grows by more than cloth.stretch_most); flBlendHertz and flBlendDampingRatio a spring to the animated place, flBlendHertzAdd what it has
# more at the particles next to the held ones, none at the farthest; flAnimBlendFraction the animation's share of where it ends;
# flSkinStiffness pulls back what is over flSkinOffset (less near the held ones by flSkinExponent) from the animated place.
func _terms(t: Dictionary) -> Dictionary:
	var n: int = cloth.vertices
	var levels: PackedInt32Array = cloth.get("levels", PackedInt32Array())
	var blend: PackedFloat32Array = cloth.get("blend", PackedFloat32Array())
	var drawn: PackedFloat32Array = cloth.get("anim", PackedFloat32Array())
	var top := 1
	for l in levels:
		top = maxi(top, l)
	var hertz := PackedFloat32Array()
	var far := PackedFloat32Array()
	var anim := PackedFloat32Array()
	var still := int(t.get("fIsStatic", 0)) != 0
	for v in n:
		var l := levels[v] if v < levels.size() else 1
		var near := 1.0 - float(l - 1) / (top - 1) if top > 1 else 1.0
		hertz.append((maxf(0.0, float(t.get("flBlendHertz", 0.0))) + maxf(0.0, float(t.get("flBlendHertzAdd", 0.0))) * clampf(near, 0.0, 1.0)) * (blend[v] if v < blend.size() else 1.0))
		far.append(maxf(0.0, float(t.get("flSkinOffset", 0.0))) * pow(float(l) / top, maxf(0.0, float(t.get("flSkinExponent", 0.0)))))
		anim.append(1.0 if still else clampf(maxf(float(t.get("flAnimBlendFraction", 0.0)), drawn[v] if v < drawn.size() else 0.0), 0.0, 1.0))
	return {"warp": float(t.get("flStretchingStiffness", 1.0)), "weft": float(t.get("flHorizontalStiffness", 1.0)), "shear": float(t.get("flShearStiffness", 1.0)),
		"bend": float(t.get("flBendingStiffness", 1.0)), "attach": float(t.get("flAttachmentStiffness", 1.0)), "stretch": maxf(1.0, Rules.num("cloth.stretch_most", 1.1)),
		"bone_tracking": clampf(float(t.get("flBoneTrackingFactor", 0.0)), 0.0, 1.0), "ratio": maxf(0.0, float(t.get("flBlendDampingRatio", 0.0))),
		"skin_share": float(t.get("flSkinStiffness", 0.0)), "friction": maxf(0.0, float(t.get("flFrictionScale", 1.0))), "shapes": int(t.get("fUseShapeCollision", 1)) != 0,
		"hertz": hertz, "skin_far": far, "anim": anim, "kinds": cloth.kinds, "triangles": cloth.get("triangles", PackedInt32Array()), "planes": cloth.get("planes", [])}


static func _v3(v) -> Vector3:
	return Vector3(float(v[0]), float(v[1]), float(v[2])) if v is Array and (v as Array).size() >= 3 else Vector3.ZERO


static func _v2(v) -> Vector2:
	return Vector2(float(v[0]), float(v[1])) if v is Array and (v as Array).size() >= 2 else Vector2.ZERO


# How the air about it moves now, m/s in the skeleton's axes: the weather's, and its own.
func air(skel: Skeleton3D) -> Vector3:
	var w := Vector3.ZERO
	if blows != Vector3.ZERO:
		w = skel.global_transform.basis.orthonormalized().inverse() * blows * (Rules.num("cloth.wind", 1.0) * world_wind)
	if terms.is_empty():
		return w
	w += own_wind
	if gusts[0] != Vector2.ZERO:
		_gust.z += _seconds() * _gust.y
		if _gust.y <= 0.0 or _gust.z >= 1.0:
			_gust = Vector3(randf_range(gusts[0].x, gusts[0].y), maxf(randf_range(gusts[1].x, gusts[1].y), 0.05), fposmod(_gust.z, 1.0))
		w += (own_wind.normalized() if own_wind != Vector3.ZERO else Vector3.LEFT) * (_gust.x * sin(TAU * _gust.z))
	return w


# The step's length: the frame's, for the way the particles go on by themselves must match the way the actor went.
# (The fall alone is held to a twentieth of a second, in the step.)
static var seconds := 0.0           # a check's own step; 0: the frame's
func _seconds() -> float:
	return seconds if seconds > 0.0 else clampf(get_process_delta_time(), 0.001, 0.25)


func reset() -> void:
	_started = false


func _enter_tree() -> void:
	if active:
		SkeletonRest.settle(get_parent() as Skeleton3D)


## Moves from now on, or rests: its skeleton is worked out each frame only while it moves (skeleton_rest.gd).
func move(on: bool) -> void:
	active = on
	SkeletonRest.settle(get_parent() as Skeleton3D)


# The share of its speed the cloth loses in a second, the air's hold being `air`.
func share(air: float) -> float:
	return minf(1.0 - exp(-lost - wind * air), 1.0 - 1e-12)


# What pulls it: its fall, and the wind's hold. A cloth that loses k = wind * air of its speed a second in still air loses that
# of its speed against the air where the air moves by W, which is a pull of k * W besides.
func pull(skel: Skeleton3D, moves := Vector3.INF) -> Vector3:
	var all := gravity
	if forces.is_valid() and not (cloth.drivers as PackedInt32Array).is_empty():
		var b := _bone(cloth.drivers[0])
		var given: Vector3 = forces.call(skel.global_transform * (skel.get_bone_global_pose(b).origin if b >= 0 else Vector3.ZERO), blast)
		if given != Vector3.ZERO:
			all += skel.global_transform.basis.orthonormalized().inverse() * given / minf(_seconds(), 1.0 / 20.0)
	return all + (air(skel) if moves == Vector3.INF else moves) * (wind * Rules.num("cloth.air", 10.0))


func _bone(i: int) -> int:
	return _bone_of.get(i, -1)


func _skinned(skel: Skeleton3D, v: int) -> Vector3:
	var bind: Vector3 = cloth.bind[v]
	var drivers: PackedInt32Array = cloth.drivers
	var weights: PackedFloat32Array = cloth.weights
	var out := Vector3.ZERO
	var total := 0.0
	for k in 4:
		var w := weights[v * 4 + k]
		var b := _bone(drivers[v * 4 + k])
		if w <= 0.0 or b < 0:
			continue
		if not _rest_inv.has(b):
			_rest_inv[b] = skel.get_bone_global_rest(b).affine_inverse()
		out += w * (skel.get_bone_global_pose(b) * (_rest_inv[b] * bind))
		total += w
	return out / total if total > 0.0 else bind


func _process_modification() -> void:
	var skel := get_skeleton()
	if skel == null or cloth.is_empty():
		return
	if not skel.is_visible_in_tree():
		_started = false
		return
	var t0 := Time.get_ticks_usec()
	_retune(skel)
	if _native == null:
		_native = _given(skel)
	if _rests > 0:
		var was := seconds
		seconds = 1.0 / 60.0
		if _rests_new:
			_rests_new = false
			_started = false
		var now := Engine.get_process_frames()
		if _rest_frame != now:
			_rest_frame = now
			_rest_spent = 0
		# (every piece of every body together: what is over goes on in the next frame)
		var most := 1000.0 * Rules.num("cloth.relax_ms", 8.0)
		while _rests > 0 and _rest_spent < most:
			var t1 := Time.get_ticks_usec()
			_go(skel)
			_rests -= 1
			_rest_spent += Time.get_ticks_usec() - t1
		seconds = was
	_go(skel)
	spent += Time.get_ticks_usec() - t0


func _go(skel: Skeleton3D) -> void:
	if _native is Object:
		var moves := air(skel)
		if not terms.is_empty():
			_native.cloth_air(moves, lift * wind * Rules.num("cloth.air", 10.0))
		hits = _native.cloth_step(skel, _seconds(), pull(skel, moves), drag, iterations, stiffness, actor_tracking, _extra(skel), not _started)
		_started = true
	else:
		_step(skel)


func _planes_on() -> PackedInt32Array:
	var out := PackedInt32Array()
	for c in terms.planes:
		out.append(_bone(int(c.bone)))
	return out


# The piece given to the native module; false when the library has none, or does not take it.
func _given(skel: Skeleton3D):
	if not ClassDB.class_exists("SwPose"):
		return false
	var made = ClassDB.instantiate("SwPose")
	var of := func(list) -> PackedInt32Array:
		var out := PackedInt32Array()
		for b in list:
			out.append(_bone(int(b)))
		return out
	if not made.cloth_setup(cloth, of.call(cloth.drivers), of.call(cloth.follower), of.call((cloth.get("capsules", []) as Array).map(func(c): return c.bone))):
		return false
	if not terms.is_empty() and not (made.has_method("cloth_tune") and made.cloth_tune(terms, _planes_on())):
		return false
	return made


# extra_caps where they are now, skeleton space: 7 numbers each.
func _extra(skel: Skeleton3D) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if extra_caps.is_empty():
		return out
	var to_here := skel.global_transform.affine_inverse()
	for e in extra_caps:
		if not is_instance_valid(e[0]):
			continue
		var at: Transform3D = to_here * (e[0] as Skeleton3D).global_transform * (e[0] as Skeleton3D).get_bone_global_pose(int(e[1]))
		var a: Vector3 = at * (e[2] as Vector3)
		var b: Vector3 = at * (e[3] as Vector3)
		out.append_array([a.x, a.y, a.z, b.x, b.y, b.z, float(e[4])])
	return out


func _step(skel: Skeleton3D) -> void:
	var n: int = cloth.vertices
	var inv_mass: PackedFloat32Array = cloth.inv_mass
	var dt := _seconds()
	if not _started:
		_pos.resize(n)
		_prev.resize(n)
		for v in n:
			_pos[v] = _skinned(skel, v)
			_prev[v] = _pos[v]
		_started = true
		_last_dt = dt
		_last_xf = skel.global_transform
		_caps_were = []
		_skin_was = PackedVector3Array()
	# the actor's move in the world since the last step: the free particles stay where they were in
	# the world but for the tracked share, so they trail behind and swing out in a turn
	var xf := skel.global_transform
	if actor_tracking < 1.0 and not xf.is_equal_approx(_last_xf):
		var carry := xf.affine_inverse() * _last_xf
		for v in n:
			if inv_mass[v] > 0.0:
				_pos[v] = (carry * _pos[v]).lerp(_pos[v], actor_tracking)
				_prev[v] = (carry * _prev[v]).lerp(_prev[v], actor_tracking)
	_last_xf = xf
	_place_capsules(skel)
	hits = 0
	var keep := pow(1.0 - drag, dt) * clampf(dt / _last_dt, 0.2, 5.0)
	var fell := minf(dt, 1.0 / 20.0)
	var tuned := not terms.is_empty()
	var moves := air(skel)
	if tuned:
		_place_planes(skel)
		if _caps_were.size() != _caps.size():
			_caps_were = _caps.duplicate()
		_skin.resize(n)
		for v in n:
			_skin[v] = _skinned(skel, v)
		if _skin_was.size() != n:
			_skin_was = _skin.duplicate()
		_lifts(moves, _last_dt, inv_mass)
	_last_dt = dt
	var fall := pull(skel, moves) * (fell * fell)
	for v in n:
		if tuned:
			if inv_mass[v] <= 0.0:
				_prev[v] = _pos[v]
				_pos[v] = _skin[v]
				continue
			# the bones' share of their way is its own; to the animation's place a spring of that many swings a second draws it
			var went := _skin[v] - _skin_was[v]
			var carried := went * float(terms.bone_tracking)
			var at := _pos[v] + carried
			var w: float = terms.hertz[v] * TAU * fell
			var held := 2.0 * float(terms.ratio) * w
			var drawn := w * w
			var d := (_pos[v] - _prev[v]) * keep + fall + _lifted[v] * (fell * fell)
			_pos[v] = at + (d + (_skin[v] - at) * drawn + (went - carried) * held) / (1.0 + held + drawn)
			_prev[v] = at
		elif inv_mass[v] <= 0.0:
			_prev[v] = _pos[v]
			_pos[v] = _skinned(skel, v)
		else:
			var p := _pos[v]
			_pos[v] = p + (p - _prev[v]) * keep + fall
			_prev[v] = p
	var cons: PackedInt32Array = cloth.constraints
	var lengths: PackedFloat32Array = cloth.lengths
	# the record's shares are of a step of a sixtieth of a second (HYPOTHESIS), here spread over ours
	var turns := dt * 60.0 / iterations
	var firm := [stiffness]
	var tied := 1.0
	var to_skin := 0.0
	if tuned:
		firm = [terms.warp, terms.weft, terms.shear, terms.bend].map(func(k): return _of_turn(k, turns))
		tied = _of_turn(terms.attach, turns)
		to_skin = _of_turn(terms.skin_share, turns)
	for it in iterations:
		for c in lengths.size():
			var a := cons[c * 2]
			var b := cons[c * 2 + 1]
			var wa := inv_mass[a]
			var wb := inv_mass[b]
			if wa + wb <= 0.0:
				continue
			var d := _pos[b] - _pos[a]
			var len := d.length()
			if len < 1e-6:
				continue
			var k: int = terms.kinds[c] if tuned else 0
			var off: float = (len - lengths[c]) * float(firm[k])
			if tuned and k < 2:      # a thread longer than it may become is mended at once down to that
				off += maxf(len - lengths[c] * float(terms.stretch), 0.0) * (1.0 - float(firm[k]))
			var corr: Vector3 = d * (off / (len * (wa + wb)))
			_pos[a] += corr * wa
			_pos[b] -= corr * wb
		_tether(inv_mass, tied)
		if to_skin > 0.0:
			for v in n:
				var d := _pos[v] - _skin[v]
				var len := d.length()
				if inv_mass[v] > 0.0 and len > terms.skin_far[v] and len > 1e-6:
					_pos[v] -= d * ((1.0 - terms.skin_far[v] / len) * to_skin)
		_collide(inv_mass)
	_out = _pos
	if tuned:
		_out = _pos.duplicate()
		for v in n:
			if terms.anim[v] > 0.0:
				_out[v] = _pos[v].lerp(_skin[v], minf(terms.anim[v], 1.0))
		_caps_were = _caps.duplicate()
		_skin_was = _skin.duplicate()
	_move_followers(skel)


static func _of_turn(k: float, turns: float) -> float:
	return 1.0 if k >= 1.0 else 1.0 - pow(1.0 - maxf(k, 0.0), turns)


var _skin := PackedVector3Array()          # where the animation has each particle now, and in the last step
var _skin_was := PackedVector3Array()
var _out := PackedVector3Array()           # where the bones are put
var _lifted := PackedVector3Array()
var _caps_were := []
var _planes := []                          # [a place on it, its way out, how it moved, its friction]

# What the air passing it gives each particle in a second: across the air's way, towards the side the cloth's face leans to.
func _lifts(moves: Vector3, dt: float, inv_mass: PackedFloat32Array) -> void:
	_lifted.resize(_pos.size())
	_lifted.fill(Vector3.ZERO)
	var strong := lift * wind * Rules.num("cloth.air", 10.0)
	var tris: PackedInt32Array = terms.triangles
	if strong <= 0.0 or tris.is_empty():
		return
	var normal := PackedVector3Array()
	normal.resize(_pos.size())
	for i in range(0, tris.size() - 2, 3):
		var f := (_pos[tris[i + 1]] - _pos[tris[i]]).cross(_pos[tris[i + 2]] - _pos[tris[i]])
		for k in 3:
			normal[tris[i + k]] += f
	for v in _pos.size():
		var wind_on := moves - (_pos[v] - _prev[v]) / dt
		var fast := wind_on.length()
		if inv_mass[v] <= 0.0 or normal[v].length() < 1e-12 or fast < 1e-6:
			continue
		var out := normal[v] / normal[v].length()
		var u := wind_on / fast
		var across := out.dot(u)
		_lifted[v] = (out - u * across) * (across * fast * strong)


# The planes of the record (ptPlaneDefs), their way out the local Z: the ground under a skirt, on the first bone.
func _place_planes(skel: Skeleton3D) -> void:
	var was := _planes
	_planes = []
	for c in terms.planes:
		var b := _bone(int(c.bone))
		if b < 0:
			continue
		var at: Transform3D = skel.get_bone_global_pose(b) * Transform3D(Basis(c.rotation), c.position)
		_planes.append([at.origin, at.basis.z.normalized(), Vector3.ZERO if _skin_was.is_empty() else at.origin - was[_planes.size()][0], float(c.get("friction", 0.0))])


# What rubs on it (moved by `went` in this step) holds back the part of its way along the face, as far as it was pressed.
func _rub(v: int, p: Vector3, out: Vector3, went: Vector3, most: float) -> Vector3:
	var way := p - _prev[v] - went
	var along := way - out * way.dot(out)
	var len := along.length()
	return p - along * minf(most / len, 1.0) if most > 0.0 and len > 1e-9 else p


func _tether(inv_mass: PackedFloat32Array, tied := 1.0) -> void:
	var roots: PackedInt32Array = cloth.get("roots", PackedInt32Array())
	var tether: PackedFloat32Array = cloth.get("tether", PackedFloat32Array())
	for v in roots.size():
		var r := roots[v]
		if r < 0 or inv_mass[v] <= 0.0:
			continue
		var d := _pos[v] - _pos[r]
		var len := d.length()
		if len > tether[v] and len > 1e-6:
			_pos[v] = _pos[r] + d * (1.0 - (1.0 - tether[v] / len) * tied)


# Capsules this frame, skeleton space: [end -X, end +X, radius1, radius2, friction].
var _caps: Array = []

func _place_capsules(skel: Skeleton3D) -> void:
	_caps.clear()
	for c in cloth.get("capsules", []) if terms.get("shapes", true) else []:
		var b := _bone(int(c.bone))
		if b < 0:
			continue
		var at: Transform3D = skel.get_bone_global_pose(b) * Transform3D(Basis(c.rotation), c.position)
		var half: Vector3 = at.basis.x.normalized() * (float(c.height) * 0.5)
		_caps.append([at.origin - half, at.origin + half, float(c.radius1), float(c.radius2), float(c.get("friction", 0.0))])
	var to_here := skel.global_transform.affine_inverse()
	for e in extra_caps:
		var other: Skeleton3D = e[0]
		if not is_instance_valid(other):
			continue
		var at: Transform3D = to_here * other.global_transform * other.get_bone_global_pose(int(e[1]))
		_caps.append([at * (e[2] as Vector3), at * (e[3] as Vector3), float(e[4]), float(e[4]), 0.1])


func _collide(inv_mass: PackedFloat32Array) -> void:
	for v in _pos.size():
		if inv_mass[v] <= 0.0:
			continue
		var p := _pos[v]
		for ci in _caps.size():
			var cap: Array = _caps[ci]
			var a: Vector3 = cap[0]
			var ab: Vector3 = cap[1] - a
			var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-8), 0.0, 1.0)
			var q := a + ab * t
			var r := lerpf(cap[2], cap[3], t)
			var d := p - q
			var len := d.length()
			if len < r:
				hits += 1
				var out := d / len if len > 1e-6 else Vector3.UP
				p = q + out * r
				if not terms.is_empty():
					p = _rub(v, p, out, (a - (_caps_were[ci][0] as Vector3)).lerp(cap[1] - (_caps_were[ci][1] as Vector3), t), float(cap[4]) * float(terms.friction) * (r - len))
		for pl in _planes:
			var under := (p - (pl[0] as Vector3)).dot(pl[1])
			if under < 0.0:
				hits += 1
				p = _rub(v, p - (pl[1] as Vector3) * under, pl[1], pl[2], -float(pl[3]) * float(terms.friction) * under)
		_pos[v] = p


func _move_followers(skel: Skeleton3D) -> void:
	var follower: PackedInt32Array = cloth.follower
	var tangent: PackedInt32Array = cloth.tangent
	for v in follower.size():
		var b := _bone(follower[v])
		if b < 0:
			continue
		var rest := skel.get_bone_global_rest(b)
		var basis := rest.basis
		var t := tangent[v]
		if t >= 0:
			var was: Vector3 = cloth.bind[t] - cloth.bind[v]
			var now := _out[t] - _out[v]
			if was.length() > 1e-6 and now.length() > 1e-6:
				basis = Basis(Quaternion(was.normalized(), now.normalized())) * basis
		skel.set_bone_global_pose(b, Transform3D(basis, _out[v]))


# Where the particles are now (skeleton space), for drawing.
func particles() -> PackedVector3Array:
	return _native.cloth_particles() if _native is Object else _pos


# For checks: how far the simulated particles are from their skinned place, and how many were
# inside a capsule in the last step (before being pushed out).
var hits := 0

func stats() -> Dictionary:
	var skel := get_skeleton()
	var far := 0.0
	var dyn := 0
	if skel != null and _started:
		var inv_mass: PackedFloat32Array = cloth.inv_mass
		var at := particles()
		for v in at.size():
			if inv_mass[v] > 0.0:
				dyn += 1
				far = maxf(far, at[v].distance_to(_skinned(skel, v)))
	return {"name": cloth.name, "particles": particles().size(), "simulated": dyn, "farthest": far,
		"capsules": _native.cloth_capsules() if _native is Object else _caps.size(), "hits": hits}
