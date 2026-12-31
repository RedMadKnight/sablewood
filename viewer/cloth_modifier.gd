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
# Not the game's solver: no bending clusters or planes yet.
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


func setup(c: Dictionary, skel: Skeleton3D, tuning: Dictionary) -> void:
	cloth = c
	for b in skel.get_bone_count():
		var parts := skel.get_bone_name(b).split("_")
		if parts.size() >= 2 and parts[0] == "bone":
			_bone_of[int(parts[1])] = b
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


# The step's length: the frame's, for the way the particles go on by themselves must match the way the actor went.
# (The fall alone is held to a twentieth of a second, in the step.)
func _seconds() -> float:
	return clampf(get_process_delta_time(), 0.001, 0.25)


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
func pull(skel: Skeleton3D) -> Vector3:
	var all := gravity
	if forces.is_valid() and not (cloth.drivers as PackedInt32Array).is_empty():
		var b := _bone(cloth.drivers[0])
		var given: Vector3 = forces.call(skel.global_transform * (skel.get_bone_global_pose(b).origin if b >= 0 else Vector3.ZERO))
		if given != Vector3.ZERO:
			all += skel.global_transform.basis.orthonormalized().inverse() * given / minf(_seconds(), 1.0 / 20.0)
	if blows == Vector3.ZERO or wind <= 0.0:
		return all
	return all + skel.global_transform.basis.orthonormalized().inverse() * blows * (wind * Rules.num("cloth.air", 10.0) * Rules.num("cloth.wind", 1.0))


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
	if _native == null:
		_native = _given(skel)
	if _native is Object:
		hits = _native.cloth_step(skel, _seconds(), pull(skel), drag, iterations, stiffness, actor_tracking, _extra(skel), not _started)
		_started = true
	else:
		_step(skel)
	spent += Time.get_ticks_usec() - t0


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
	return made if made.cloth_setup(cloth, of.call(cloth.drivers), of.call(cloth.follower), of.call((cloth.get("capsules", []) as Array).map(func(c): return c.bone))) else false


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
	_last_dt = dt
	var fall := pull(skel) * pow(minf(dt, 1.0 / 20.0), 2.0)
	for v in n:
		if inv_mass[v] <= 0.0:
			_prev[v] = _pos[v]
			_pos[v] = _skinned(skel, v)
		else:
			var p := _pos[v]
			_pos[v] = p + (p - _prev[v]) * keep + fall
			_prev[v] = p
	var cons: PackedInt32Array = cloth.constraints
	var lengths: PackedFloat32Array = cloth.lengths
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
			var corr := d * ((len - lengths[c]) / (len * (wa + wb)) * stiffness)
			_pos[a] += corr * wa
			_pos[b] -= corr * wb
		_tether(inv_mass)
		_collide(inv_mass)
	_move_followers(skel)


func _tether(inv_mass: PackedFloat32Array) -> void:
	var roots: PackedInt32Array = cloth.get("roots", PackedInt32Array())
	var tether: PackedFloat32Array = cloth.get("tether", PackedFloat32Array())
	for v in roots.size():
		var r := roots[v]
		if r < 0 or inv_mass[v] <= 0.0:
			continue
		var d := _pos[v] - _pos[r]
		var len := d.length()
		if len > tether[v] and len > 1e-6:
			_pos[v] = _pos[r] + d * (tether[v] / len)


# Capsules this frame, skeleton space: [end -X, end +X, radius1, radius2].
var _caps: Array = []

func _place_capsules(skel: Skeleton3D) -> void:
	_caps.clear()
	for c in cloth.get("capsules", []):
		var b := _bone(int(c.bone))
		if b < 0:
			continue
		var at: Transform3D = skel.get_bone_global_pose(b) * Transform3D(Basis(c.rotation), c.position)
		var half: Vector3 = at.basis.x.normalized() * (float(c.height) * 0.5)
		_caps.append([at.origin - half, at.origin + half, float(c.radius1), float(c.radius2)])
	var to_here := skel.global_transform.affine_inverse()
	for e in extra_caps:
		var other: Skeleton3D = e[0]
		if not is_instance_valid(other):
			continue
		var at: Transform3D = to_here * other.global_transform * other.get_bone_global_pose(int(e[1]))
		_caps.append([at * (e[2] as Vector3), at * (e[3] as Vector3), float(e[4]), float(e[4])])


func _collide(inv_mass: PackedFloat32Array) -> void:
	for v in _pos.size():
		if inv_mass[v] <= 0.0:
			continue
		var p := _pos[v]
		for cap in _caps:
			var a: Vector3 = cap[0]
			var ab: Vector3 = cap[1] - a
			var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-8), 0.0, 1.0)
			var q := a + ab * t
			var r := lerpf(cap[2], cap[3], t)
			var d := p - q
			var len := d.length()
			if len < r:
				hits += 1
				p = q + (d / len if len > 1e-6 else Vector3.UP) * r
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
			var now := _pos[t] - _pos[v]
			if was.length() > 1e-6 and now.length() > 1e-6:
				basis = Basis(Quaternion(was.normalized(), now.normalized())) * basis
		skel.set_bone_global_pose(b, Transform3D(basis, _pos[v]))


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
