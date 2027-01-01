# A body given to physics as it dies (a monster's corpse, a barrel's pieces), built from the
# game's records:
#   AppearanceDefinition.tStructure.ptBoneData[0].ptBoneStructure[] (in the record's payload part:
#   SwStorage.record_json_whole), one per bone, in the skeleton's order:
#     ptShapes[]      the bone's solid: eType 0 a ball (wp1, flRadius), 1 a capsule (wp1 to wp2,
#                     flRadius), 2 a convex solid (pPolytopeData[0].ptVertices, .polytopeDataMirror
#                     .m_volume); flDensityFactor, flVelocityFactor. In the bone's own space.
#     ptConstraint[]  the joint to another bone: nBone1 (the other), nBone2 (this one),
#                     localFrame2 (the joint in this bone's space), eType 0 with
#                     flRevoluteAngleLow / High, eType 1 with flRagdollConeAngle and
#                     flRagdollTwistLow / High (radians), flFriction, dwHash (the name an effect
#                     group's TriggerEventDisableConstraint lets go by).
#   ActorDefinition.ptPhysData[0].snoPhysics -> PhysicsDefinition: flFriction, flRestitution,
#       flLinearDamping, flAngularDamping, flGravityMultiplier (1879 "Ragdoll": 0.5, 0.25, 1, 2, 1.5).
#   The death clip's effect group (combat.gd death_effects): TriggerEventEnableRagdoll with
#       tRagdollParams.flRagdollVelocityFactor, and the constraints it lets go.
# Read on the prologue's warg (42 bones: 19 capsules, 18 joints), the people (15 solids, 14
# joints), the miniboss (34, 32) and the barrels (2 to 8 convex pieces).
#
# HYPOTHESIS, what the records do not say and the numbers suggest:
#   - eType 0 of a constraint is a hinge (it alone has the two revolute angles), eType 1 a cone
#     with a twist; the hinge turns about the joint frame's Z and the cone's twist is about its X
#     (Godot's own axes: the record names none but qTwistAxis, the same on every joint read);
#   - eType 4 (only on things that break, with flStrengthRange) holds two pieces together until
#     a force breaks it.
# OURS (rules.gd, section "ragdoll"): the weight of a solid (density x its volume x
# flDensityFactor), the speed a blow gives the body, the floor it falls on (a flat slab at the
# actor's feet: the scene has no solid ground for physics), how many bodies are simulated at once.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const Cloth = preload("res://viewer/cloth_modifier.gd")      # its `blows`: the weather's wind

const GROUP := "sw_ragdoll"
static var _slot := -1   # the floor layer last given out
static var joints := -1    # a check's own choice: 0 the record's joints, 1 pins, -1 by the rule
static var alternate := false   # a check: jointed bodies take the record's joints and pins in turn
static var _turn := 0
static var mass_ratio := -1.0   # a check's own ragdoll.mass_ratio_most; below 0 the rule decides
# a check's switch (the look run's --fight-look-hero-ragdoll, read as the script loads: the scene
# reads the hero before the check is made): the hero falls by physics whatever fight.hero_ragdoll says
static var hero_check := "--fight-look-hero-ragdoll" in OS.get_cmdline_user_args()
static var report := false      # a check: the prints of ragdoll.report, whatever the rule says


# Keeps a skeleton updating while physics holds its bones: a skeleton works its modifiers
# (the simulator among them) only when a pose of its own has changed, and a body whose clip is
# stopped changes none. OURS (ragdoll.nudge).
class Nudge extends Node:
	var skeleton: Skeleton3D
	func _process(_dt: float) -> void:
		if is_instance_valid(skeleton) and skeleton.get_bone_count() > 0:
			skeleton.set_bone_pose_position(0, skeleton.get_bone_pose_position(0))


# What the air does to the bodies whose physics record gives it a hold (pull): the engine's bodies know only their
# fall and their damping.
class Air extends Node:
	var bodies := []
	var draws := Callable()      # pull, with its terms
	func _physics_process(dt: float) -> void:
		for pb in bodies:
			if is_instance_valid(pb) and (pb as PhysicalBone3D).is_simulating_physics():
				var b: PhysicalBone3D = pb
				b.linear_velocity += (draws.call(b.linear_velocity, dt) as Vector3) * dt


## The solids and joints of an appearance's bones; {} when the appearance has none (a snow pile)
## or the storage cannot read the payload part. Reads a record: for the worker.
##   {"bones": [{index, shapes: [{type, a, b, radius, points, volume, density, velocity}],
##               joint: {type, other, frame, low, high, cone, twist_low, twist_high, friction, hash}}]}
static func read(storage, appearance: int) -> Dictionary:
	if storage == null or appearance <= 0 or not storage.has_method("record_json_whole"):
		return {}
	var text: String = storage.record_json_whole(appearance)
	var r = JSON.parse_string(text) if not text.is_empty() else null
	if not (r is Dictionary) or not (r.get("tStructure") is Dictionary):
		return {}
	var bd = r.tStructure.get("ptBoneData")
	if not (bd is Array) or bd.is_empty() or not (bd[0] is Dictionary) or not (bd[0].get("ptBoneStructure") is Array):
		return {}
	var out := []
	var all: Array = bd[0].ptBoneStructure
	for i in all.size():
		var b = all[i]
		if not (b is Dictionary):
			continue
		var shapes := []
		for s in (b.get("ptShapes") if b.get("ptShapes") is Array else []):
			if not (s is Dictionary):
				continue
			var sh := {"type": int(s.get("eType", -1)), "a": _v3(s.get("wp1")), "b": _v3(s.get("wp2")),
				"radius": float(s.get("flRadius", 0.0)), "density": float(s.get("flDensityFactor", 1.0)),
				"velocity": float(s.get("flVelocityFactor", 1.0)), "points": PackedVector3Array(), "volume": 0.0}
			var poly = s.get("pPolytopeData")
			if poly is Array and not poly.is_empty() and poly[0] is Dictionary:
				for p in (poly[0].get("ptVertices") if poly[0].get("ptVertices") is Array else []):
					sh.points.append(_v3(p))
				if poly[0].get("polytopeDataMirror") is Dictionary:
					sh.volume = float(poly[0].polytopeDataMirror.get("m_volume", 0.0))
			shapes.append(sh)
		var joint := {}
		for c in (b.get("ptConstraint") if b.get("ptConstraint") is Array else []):
			if c is Dictionary and joint.is_empty():
				joint = {"type": int(c.get("eType", -1)), "other": int(c.get("nBone1", -1)), "frame": _xf(c.get("localFrame2")), "frame1": _xf(c.get("localFrame1")),
					"low": float(c.get("flRevoluteAngleLow", 0.0)), "high": float(c.get("flRevoluteAngleHigh", 0.0)),
					"cone": float(c.get("flRagdollConeAngle", 0.0)), "twist_low": float(c.get("flRagdollTwistLow", 0.0)),
					"twist_high": float(c.get("flRagdollTwistHigh", 0.0)), "friction": float(c.get("flFriction", 0.0)),
					"hash": int(c.get("dwHash", 0))}
		if not shapes.is_empty():
			out.append({"index": i, "shapes": shapes, "joint": joint, "rest": _xf(b.get("transform"))})
	_welds(out)
	return {"bones": out} if not out.is_empty() else {}


# For each body without a joint but the first: the nearest of those it hangs together with in no way, and how far the two's
# solids are from each other at rest ("weld": [bone, metres], below 0 where they overlap). Things with no joint at all are
# pieces, which fall each by itself.
static func _welds(bones: Array) -> void:
	var at := {}      # bone -> its place in the list
	for i in bones.size():
		at[int(bones[i].index)] = i
	var of := range(bones.size())      # which bodies hang together: each names one of its own
	var joined := false
	for i in bones.size():
		var j: Dictionary = bones[i].joint
		if at.has(int(j.get("other", -1))):
			joined = true
			_together(of, i, at[int(j.other)])
	if not joined:
		return
	var first := true
	for i in bones.size():
		if not (bones[i].joint as Dictionary).is_empty():
			continue
		if first:
			first = false
			continue
		var best := [-1, INF]
		for k in bones.size():
			if of[k] != of[i]:
				var gap := _gap(bones[i], bones[k])
				if gap < float(best[1]):
					best = [int(bones[k].index), gap]
		if int(best[0]) >= 0:
			bones[i]["weld"] = best
			_together(of, i, at[int(best[0])])


static func _together(of: Array, a: int, b: int) -> void:
	var from: int = of[a]
	var to: int = of[b]
	for i in of.size():
		if of[i] == from:
			of[i] = to


# How far apart the solids of two bones are at rest: balls and capsules by their axes, a convex solid by its corners.
static func _gap(a: Dictionary, b: Dictionary) -> float:
	var least := INF
	for x in _axes(a):
		for y in _axes(b):
			var p := Geometry3D.get_closest_points_between_segments(x[0], x[1], y[0], y[1])
			least = minf(least, p[0].distance_to(p[1]) - float(x[2]) - float(y[2]))
	return least


static func _axes(b: Dictionary) -> Array:      # [from, to, radius] in the model's space
	var rest: Transform3D = b.rest
	var out := []
	for s in b.shapes:
		if int(s.type) == 2:
			var mid := Vector3.ZERO
			for p in s.points:
				mid += (p as Vector3) / (s.points as PackedVector3Array).size()
			for p in s.points:
				out.append([rest * mid, rest * (p as Vector3), 0.0])
		else:
			out.append([rest * (s.a as Vector3), rest * ((s.a if int(s.type) == 0 else s.b) as Vector3), float(s.radius)])
	return out


## The actor's physics record (ptPhysData[0].snoPhysics): {friction, bounce, linear_damp,
## angular_damp, gravity...: terms_of}; {} when it names none. Reads records: for the worker.
static func physics(storage, actor: int) -> Dictionary:
	var a = JSON.parse_string(storage.record_json(actor)) if actor > 0 else null
	if not (a is Dictionary) or not (a.get("ptPhysData") is Array) or a.ptPhysData.is_empty():
		return {}
	var link = a.ptPhysData[0].get("snoPhysics") if a.ptPhysData[0] is Dictionary else null
	if not (link is Dictionary) or int(link.get("sno", -1)) <= 0:
		return {}
	var p = JSON.parse_string(storage.record_json(int(link.sno)))
	return terms_of(p) if p is Dictionary else {}


# What a PhysicsDefinition (group 28, 270 records) says, as read from all of them side by side. HYPOTHESES, by the names of
# records that differ in one field:
#   dwFlags 0x4: it falls. 15 have it not, and all of those have flGravityMultiplier 0 (ghosts, rain, snow); 0x8: the wind
#     moves it (Ragdoll_Ambient 0x8001c, Ragdoll_Ambient_NoWind 0x80014; weatherVFX_ember and ..._ember_windAffected);
#   wCollisionMask: nothing in it but bits 14 and 15: it meets nothing, no floor either (Ragdoll_NoCollision 0x8000 beside Ragdoll
#     0x8071, RagdollPartial_NoCollision 0x4000 beside RagdollPartial 0x4030, Ragdoll_ghost 0).
#     Ours falls all the same where dwFlags has 0x2 (the "Partial" ones, ropes: a part hangs on a body that goes on by its clip):
#     we give the whole body to physics, and it would sink through the ground;
#   flAirBuoyancy: how it is borne up, taken for m/s2 (Ragdoll_ghost: 25, and a damping of 7, so it rises at 3.6 m/s);
#   flDragCoeff: the air's hold on it, by the square of its speed.
# Not used, for the engine has no such thing: flRollingResistance; bit 0x400000 with unk_7b327fe (6, 13, 16, 20; 0.3 on flails):
#   RagdollBreakable_NoSpeedLimit alone lacks the bit, but a corpse with a flail would then sink at 0.3 m/s, so it is rather how
#   fast two solids are parted that overlap, which our engine has one number for. flAccelerationMax, flSpeedMax and
#   tRandomAccelRange go together and are no such limits (sparks that fly have 0.01). 0x40000: it floats (..._Buoyant): our bodies
#   know no water. The rest of the flags and of the mask's bits are not known.
const FALLS := 0x4
const BLOWN := 0x8
const IN_PART := 0x2
const MEETS_NOTHING := 0xC000
static func terms_of(p: Dictionary) -> Dictionary:
	var flags := int(p.get("dwFlags", FALLS))
	return {"friction": float(p.get("flFriction", 0.5)), "bounce": float(p.get("flRestitution", 0.0)),
		"linear_damp": float(p.get("flLinearDamping", 0.0)), "angular_damp": float(p.get("flAngularDamping", 0.0)),
		"gravity": float(p.get("flGravityMultiplier", 1.0)) if flags & FALLS else 0.0,
		"blown": flags & BLOWN != 0, "rise": float(p.get("flAirBuoyancy", 0.0)), "drag": maxf(float(p.get("flDragCoeff", 0.0)), 0.0),
		"floor": int(p.get("wCollisionMask", 1)) & ~MEETS_NOTHING != 0 or flags & IN_PART != 0, "rounds": int(p.get("nMaxIterations", 0))}


## Whether the air has any hold on it.
static func airy(phys: Dictionary) -> bool:
	return Rules.flag("physics.air", true) and (float(phys.get("rise", 0.0)) != 0.0 or float(phys.get("drag", 0.0)) > 0.0 or bool(phys.get("blown", false)))


## What the air adds to the speed of a thing each second (m/s2), its fall aside. `v`, `wind`: m/s, `up`: which way is up, all in
## the same axes. OURS (physics.wind_pull): how hard the wind draws it, for most that it moves have no flDragCoeff at all.
static func pull(phys: Dictionary, v: Vector3, wind: Vector3, up: Vector3, dt: float) -> Vector3:
	if not airy(phys):
		return Vector3.ZERO
	var a := up * float(phys.get("rise", 0.0))
	if bool(phys.get("blown", false)):
		a += wind * Rules.num("physics.wind_pull", 0.3)
	# (never more than stops it within the step)
	return a - v * minf(float(phys.get("drag", 0.0)) * v.length(), 1.0 / maxf(dt, 0.001))


## Gives `skeleton` to physics. `data`: read(); `phys`: physics(); `push`: the blow's direction
## in the world (zero: none); `fx`: the death's effects (combat.gd death_effects: "velocity" the
## event's flRagdollVelocityFactor, "loose" the constraints it may let go, by the chance of each). `feet`: the actor's place
## in the world, where the floor is laid. `world` (optional): "ground", a Callable taking a
## place in the world and giving the walk grid's floor there (a Vector3, or null where there is
## none); "near", the things standing by: [{"xf": their place in the world, "data": read()}].
## Returns the bodies made (0: nothing was done).
##   "clip", "at": the death's Animation and the moment in it the event comes at: how fast each bone goes there (_clip_speeds);
##   "going": how the actor itself moved as it died, in the world.
static func start(skeleton: Skeleton3D, data: Dictionary, phys: Dictionary, push: Vector3, fx: Dictionary, feet: Vector3, world := {}) -> int:
	if skeleton == null or not skeleton.is_inside_tree() or not (data.get("bones") is Array) or not Rules.flag("ragdoll.on", true):
		if Rules.flag("ragdoll.report", false) or report:
			print("ragdoll: not started: skeleton %s, in tree %s, bones %s, rule %s" % [skeleton != null, skeleton != null and skeleton.is_inside_tree(),
				type_string(typeof(data.get("bones"))), Rules.flag("ragdoll.on", true)])
		return 0
	# a skeleton may carry a simulator of the engine's own making (found on every model read:
	# empty, no bones in it): that one is used; one that has bodies already is a ragdoll made before
	var sim: PhysicalBoneSimulator3D = null
	for had in skeleton.find_children("*", "PhysicalBoneSimulator3D", false, false):
		if not had.find_children("*", "PhysicalBone3D", false, false).is_empty():
			return 0
		if not Rules.flag("ragdoll.own_simulator", true):
			sim = had
	var tree := skeleton.get_tree()
	_keep_few(tree)
	var layer := 1 << clampi(Rules.whole("ragdoll.layer", 20) - 1, 0, 31)
	# each body has a floor of its own, on a layer of its own after the bodies' (as many layers
	# as bodies are simulated at once): a neighbour's slab, laid at another height, is not met
	var base := clampi(Rules.whole("ragdoll.layer", 20), 1, 30)
	var slots := clampi(Rules.whole("ragdoll.most", 12), 1, 32 - base)
	_slot = (_slot + 1) % slots
	var floor_layer := 1 << (base + _slot)
	var scale: float = absf(skeleton.global_transform.basis.get_scale().x)   # physics takes no scale: the sizes carry it
	if Rules.flag("ragdoll.report", false) or report:
		print("ragdoll: skeleton scale %s, determinant %.3f, %d bones with solids, first %s" % [str(skeleton.global_transform.basis.get_scale()),
			skeleton.global_transform.basis.determinant(), (data.bones as Array).size(), str((data.bones as Array)[0]).left(300)])
	var density := Rules.num("ragdoll.density", 1000.0)
	var loose: Dictionary = fx.get("loose", {})
	var own := sim == null
	if own:
		sim = PhysicalBoneSimulator3D.new()
		sim.name = "Ragdoll"
		skeleton.add_child(sim)
	sim.set_meta("own", own)
	sim.add_to_group(GROUP)
	sim.set_meta("born", Time.get_ticks_msec())
	var made := []
	# each joint the death may let go is drawn by its own chance (flChance: the adult spider's sixteen have 0.2 and 0.06)
	var gone := {}
	for h in loose:
		if randf() < float(loose[h]):
			gone[int(h)] = true
	sim.set_meta("loose", gone)
	var by_number := {}   # the number in a bone's name -> the bone
	for bi in skeleton.get_bone_count():
		var parts := skeleton.get_bone_name(bi).split("_")
		if parts.size() >= 3 and parts[0] == "bone" and parts[1].is_valid_int():
			by_number[int(parts[1])] = bi
	var moved := 0
	var jointed := false
	for b0 in data.bones:
		jointed = jointed or not (b0.joint as Dictionary).is_empty()
	if jointed:
		_turn += 1
	var turn := _turn
	if alternate and jointed:
		print("ragdoll: body %d of the check: %s" % [turn, "pins" if turn % 2 == 1 else "the record's joints"])
	# EnableRagdollParams' three factors. HYPOTHESIS, by their names: flRagdollVelocityFactor for the bones' own speed in the
	# clip, flRagdollMomentumFactor for what the blow gives (its size is OURS), flRagdollActorMomentumFactor for the actor's steps.
	var by_clip: bool = Rules.flag("ragdoll.speed_by_clip", true)
	var speed := Rules.num("ragdoll.hit_speed", 1.5) * float(fx.get("momentum" if by_clip else "velocity", 1.0))
	var lift := Rules.num("ragdoll.hit_lift", 0.5) * (float(fx.get("momentum", 1.0)) if by_clip else 1.0)
	var bone_speeds: Dictionary = _clip_speeds(skeleton, world.get("clip"), float(world.get("at", 0.0))) if by_clip else {}
	var own_factor := float(fx.get("velocity", 1.0))
	var going: Vector3 = (world.get("going", Vector3.ZERO) as Vector3) * float(fx.get("actor_momentum", 1.0)) if by_clip else Vector3.ZERO
	for b in data.bones:
		# the record's bone `index` is the number in the model's bone name ("bone_<index>_<hash>",
		# the exporter's); the engine orders a skeleton's bones its own way (the hero's left leg
		# stood elsewhere in his 318 bones), so the bone is found by that name
		var rec_idx := int(b.index)
		var idx: int = by_number.get(rec_idx, rec_idx if by_number.is_empty() else -1)
		if idx < 0 or idx >= skeleton.get_bone_count():
			if Rules.flag("ragdoll.report", false) or report:
				print("ragdoll: bone %d is not in the skeleton's %d" % [rec_idx, skeleton.get_bone_count()])
			continue
		if idx != rec_idx:
			moved += 1
		var pb := PhysicalBone3D.new()
		pb.name = "pb_%d" % rec_idx   # named by the record's number: a joint's "other" is one
		# OURS (ragdoll.self_collide): the solids of one body overlap at the joints and would
		# throw each other apart, so they meet the floor only
		pb.collision_layer = layer
		pb.collision_mask = (layer | floor_layer) if Rules.flag("ragdoll.self_collide", false) else floor_layer
		if not phys.get("floor", true):
			pb.collision_mask = 0
		var weight := 0.0
		var quick := 1.0
		for s in b.shapes:
			var cs := _shape(s, scale)
			if cs == null:
				continue
			pb.add_child(cs)
			weight += float(cs.get_meta("volume", 0.0)) * float(s.density) * density
			quick = float(s.velocity)
		if pb.get_child_count() == 0:
			if Rules.flag("ragdoll.report", false) or report:
				print("ragdoll: bone %d: none of its %d solids could be made (%s)" % [idx, (b.shapes as Array).size(), str(b.shapes).left(200)])
			pb.free()
			continue
		pb.mass = maxf(weight, Rules.num("ragdoll.mass_least", 0.05))
		pb.friction = float(phys.get("friction", 0.5))
		pb.bounce = float(phys.get("bounce", 0.0))
		pb.linear_damp = float(phys.get("linear_damp", 0.0))
		pb.angular_damp = float(phys.get("angular_damp", 0.0))
		pb.gravity_scale = float(phys.get("gravity", 1.0))
		var j: Dictionary = b.joint
		var jt := int(j.get("type", -1)) if not j.is_empty() and not gone.has(int(j.get("hash", 0))) else -1
		# OURS (ragdoll.joints_loose, off): every joint a plain pin, its limits from the record
		# left out (to compare with the record's cones and hinges; `joints`, when set, decides)
		var pins: bool = Rules.flag("ragdoll.joints_loose", false) if joints < 0 else joints == 1
		if alternate and not j.is_empty():
			pins = turn % 2 == 1
		if jt >= 0 and jt != 4 and pins:
			jt = 5
		if jt == 4 and Rules.flag("ragdoll.welds_break", true):
			jt = -1   # HYPOTHESIS + OURS: a weld between a thing's pieces, broken as the thing breaks
		if jt >= 0:
			var jf: Transform3D = j.frame
			jf.origin *= scale
			pb.joint_offset = jf
		# the joint itself is made as the simulation starts (_joint), from the bodies' places at
		# that moment: made now, a pose that changes before the start (the death clip's first
		# frame) would leave it outside its limits, and the engine throws such a body off
		pb.joint_type = PhysicalBone3D.JOINT_TYPE_NONE
		pb.set_meta("jt", jt)
		pb.set_meta("j", j)
		pb.set_meta("weld", b.get("weld", []))
		pb.set_meta("speeds", bone_speeds.get(idx, []))
		pb.bone_name = skeleton.get_bone_name(idx)   # before it enters the tree: its joint asks for the bone at once
		sim.add_child(pb)
		pb.set_meta("quick", quick)
		made.append(pb)
	if made.is_empty():
		if own:
			sim.queue_free()
		return 0
	if Rules.flag("ragdoll.report", false) or report:
		print("ragdoll: %d of %d bones stand at another number in the skeleton than in the record (%d names carry a number)" % [moved, made.size(), by_number.size()])
	# OURS (ragdoll.mass_ratio_most; 0 leaves the masses as they come): no body lighter than the
	# heaviest one divided by this. Joints between bodies of very unlike masses (the warg's:
	# 0.25 and 51 kg) are hard for the engine to hold. At 10 no joint
	# of the first two acts' foes opens by 0.1 m; without it a swarmer (205815) hung 2.6 m from its first body, a ball of 2 cm.
	var ratio: float = mass_ratio if mass_ratio >= 0.0 else Rules.num("ragdoll.mass_ratio_most", 10.0)
	if ratio > 0.0:
		var top := 0.0
		for pb in made:
			top = maxf(top, (pb as PhysicalBone3D).mass)
		for pb in made:
			(pb as PhysicalBone3D).mass = maxf((pb as PhysicalBone3D).mass, top / ratio)
	# The floor. OURS (ragdoll.floor_grid, ragdoll.floor_step, ragdoll.floor_size): a sheet laid
	# on the walk grid's heights about the actor's feet, sampled every floor_step m (where the
	# grid has no floor, the height of the feet); without a grid, a slab with its top at the feet.
	var floor_body := StaticBody3D.new()
	floor_body.name = "RagdollFloor"
	floor_body.collision_layer = floor_layer
	floor_body.collision_mask = 0
	var side := Rules.num("ragdoll.floor_size", 8.0)
	var step := maxf(Rules.num("ragdoll.floor_step", 0.5), 0.1)
	var ground = world.get("ground")
	var slab_node := CollisionShape3D.new()
	floor_body.add_child(slab_node)
	floor_body.top_level = true
	sim.add_child(floor_body)
	if ground is Callable and (ground as Callable).is_valid() and Rules.flag("ragdoll.floor_grid", true):
		var n := int(ceil(side / step))
		var heights := PackedFloat32Array()
		var found := 0
		var low := INF
		var high := -INF
		var walls := []
		var wall_tops := PackedFloat32Array()
		var walls_on := Rules.flag("ragdoll.walls", true)
		var wall_rise := Rules.num("ragdoll.wall_rise", 0.8)
		var wall_clear := Rules.num("ragdoll.wall_clear", 0.75)
		for iz in n + 1:
			for ix in n + 1:
				var at := feet + Vector3((ix - n * 0.5) * step, 0.0, (iz - n * 0.5) * step)
				var f = (ground as Callable).call(at)
				var h := feet.y
				# a floor far above or below the feet is another storey's, not this ground
				if f is Vector3 and absf((f as Vector3).y - feet.y) < side * 0.5:
					# OURS (ragdoll.floor_slope): no steeper than this (rise over run) from the
					# feet: a ledge or another storey beside the body (the grid's nearest floor
					# there) would put the sheet over the body, which then falls under it
					var most := Vector2((ix - n * 0.5) * step, (iz - n * 0.5) * step).length() * Rules.num("ragdoll.floor_slope", 0.5)
					h = feet.y + clampf((f as Vector3).y - feet.y, -most, most)
					found += 1
					# OURS (ragdoll.walls, ragdoll.wall_rise, ragdoll.wall_clear): a column whose
					# floor stands this much over the feet is a wall or a rock beside the body
					# (the walk grid holds the scene's steep collision triangles as solid
					# columns): a box from the sheet up to that floor. A column with no floor at
					# all gets none: the map's mask takes the floor from open ground too
					var rise := (f as Vector3).y - feet.y
					var away := Vector2((ix - n * 0.5) * step, (iz - n * 0.5) * step).length()
					if walls_on and rise > wall_rise and away > wall_clear:
						walls.append(Vector3((ix - n * 0.5) * step, h - feet.y, (iz - n * 0.5) * step))
						wall_tops.append(rise)
				heights.append(h)
				low = minf(low, h)
				high = maxf(high, h)
		for wi in walls.size():
			var wall := CollisionShape3D.new()
			var wall_box := BoxShape3D.new()
			var tall := maxf(wall_tops[wi] - (walls[wi] as Vector3).y, 0.1)
			wall_box.size = Vector3(step, tall, step)
			wall.shape = wall_box
			wall.position = (walls[wi] as Vector3) + Vector3(0, tall * 0.5, 0)
			floor_body.add_child(wall)
		if not walls.is_empty() and (Rules.flag("ragdoll.report", false) or report):
			var lo := INF
			var hi := -INF
			for t in wall_tops:
				lo = minf(lo, t)
				hi = maxf(hi, t)
			print("ragdoll: %d wall boxes from the walk grid's columns, their tops %.2f to %.2f m over the feet" % [walls.size(), lo, hi])
		var faces := PackedVector3Array()
		for iz in n:
			for ix in n:
				var x0 := (ix - n * 0.5) * step
				var z0 := (iz - n * 0.5) * step
				var p00 := Vector3(x0, heights[iz * (n + 1) + ix] - feet.y, z0)
				var p10 := Vector3(x0 + step, heights[iz * (n + 1) + ix + 1] - feet.y, z0)
				var p01 := Vector3(x0, heights[(iz + 1) * (n + 1) + ix] - feet.y, z0 + step)
				var p11 := Vector3(x0 + step, heights[(iz + 1) * (n + 1) + ix + 1] - feet.y, z0 + step)
				faces.append_array([p00, p10, p01, p10, p11, p01])
		var sheet := ConcavePolygonShape3D.new()
		sheet.backface_collision = true
		sheet.set_faces(faces)
		slab_node.shape = sheet
		floor_body.global_transform = Transform3D(Basis.IDENTITY, feet)
		# OURS: a slab under the sheet's lowest point, so nothing that gets under the sheet falls on
		var under := CollisionShape3D.new()
		var under_box := BoxShape3D.new()
		under_box.size = Vector3(side * 2.0, 1.0, side * 2.0)
		under.shape = under_box
		under.position = Vector3(0, low - feet.y - 0.55, 0)
		floor_body.add_child(under)
		if Rules.flag("ragdoll.report", false) or report:
			print("ragdoll: the floor from the walk grid: %d of %d points have a floor, heights %.2f to %.2f m about the feet" % [found, (n + 1) * (n + 1), low - feet.y, high - feet.y])
	else:
		var slab := BoxShape3D.new()
		slab.size = Vector3(side, 1.0, side)
		slab_node.shape = slab
		floor_body.global_transform = Transform3D(Basis.IDENTITY, feet - Vector3(0, 0.5, 0))
	# The things standing by: their solids (the same record's shapes, at their bones' places at
	# rest) stand still for this body alone (on its floor's layer) while it is simulated.
	# OURS: that they are there only for the falling body, and only while it falls.
	var stood := 0
	for other in (world.get("near", []) as Array):
		if not (other is Dictionary) or not ((other as Dictionary).get("data") is Dictionary) or not (other.data.get("bones") is Array):
			continue
		var oxf: Transform3D = other.xf
		var oscale := absf(oxf.basis.get_scale().x)
		var wall := StaticBody3D.new()
		wall.name = "RagdollNear"
		wall.collision_layer = floor_layer
		wall.collision_mask = 0
		for ob in other.data.bones:
			var rest: Transform3D = ob.get("rest", Transform3D.IDENTITY)
			for os in ob.shapes:
				var ocs := _shape(os, oscale)
				if ocs == null:
					continue
				ocs.transform = Transform3D(rest.basis, rest.origin * oscale) * ocs.transform
				wall.add_child(ocs)
		if wall.get_child_count() == 0:
			wall.free()
			continue
		wall.top_level = true
		sim.add_child(wall)
		wall.global_transform = oxf.orthonormalized()
		stood += 1
	if stood > 0 and (Rules.flag("ragdoll.report", false) or report):
		print("ragdoll: %d things standing by have their solids" % stood)
	# the simulation starts a frame later, once every body is in the tree and placed on its bone
	var dir := push
	dir.y = 0.0
	var say: bool = Rules.flag("ragdoll.report", false) or report
	if Rules.flag("ragdoll.nudge", true):
		var nudge := Nudge.new()
		nudge.skeleton = skeleton
		sim.add_child(nudge)
	if airy(phys):
		var blown := Air.new()
		blown.name = "Air"
		blown.bodies = made
		blown.draws = func(v: Vector3, dt: float) -> Vector3: return pull(phys, v, Cloth.blows, Vector3.UP, dt)
		sim.add_child(blown)
	var begin := func():
		if not is_instance_valid(sim):
			return
		sim.active = true
		sim.influence = 1.0
		sim.physical_bones_start_simulation()
		if not (made[0] as PhysicalBone3D).is_simulating_physics():
			# not taken at the first asking: stopped and asked again
			sim.physical_bones_stop_simulation()
			sim.physical_bones_start_simulation()
			if say:
				print("ragdoll: asked twice; simulated now %s" % (made[0] as PhysicalBone3D).is_simulating_physics())
		for pb in made:
			if is_instance_valid(pb):
				_joint(pb, int(pb.get_meta("jt", -1)), pb.get_meta("j", {}))
				_weld(pb, pb.get_meta("weld", []))
		if say:
			print("ragdoll: started %d ms after it was asked for" % (Time.get_ticks_msec() - int(sim.get_meta("born", 0))))
		for pb in made:
			if not is_instance_valid(pb):
				continue
			var v := going
			if dir.length() > 0.001:
				v += dir.normalized() * speed + Vector3(0, lift, 0)
			var in_clip: Array = pb.get_meta("speeds", [])
			if in_clip.size() == 2:
				v += (in_clip[0] as Vector3) * own_factor
				(pb as PhysicalBone3D).angular_velocity = (in_clip[1] as Vector3) * own_factor
			(pb as PhysicalBone3D).linear_velocity = v * float((pb as PhysicalBone3D).get_meta("quick", 1.0))
		if say:
			# one joint as it starts: the record's two frames (localFrame1 in the other bone's
			# space, localFrame2 in this one's) set on the two bodies' places now, and how far
			# apart they are: the joint's bend in the pose the body dies in
			var least := INF
			var most := 0.0
			for pb in made:
				least = minf(least, (pb as PhysicalBone3D).mass)
				most = maxf(most, (pb as PhysicalBone3D).mass)
			print("ragdoll: %d bodies, the lightest %.3f kg, the heaviest %.2f kg" % [made.size(), least, most])
			for pb in made:
				var jj: Dictionary = pb.get_meta("j", {})
				if jj.is_empty() or int(pb.get_meta("jt", -1)) < 0:
					continue
				var other: Node = sim.get_node_or_null("pb_%d" % int(jj.other))
				if other == null:
					print("ragdoll: joint of %s: the other bone %d has no body" % [pb.name, int(jj.other)])
					continue
				var f1: Transform3D = jj.frame1
				var f2: Transform3D = jj.frame
				var w1: Transform3D = (other as Node3D).global_transform.orthonormalized() * Transform3D(f1.basis, f1.origin * scale)
				var w2: Transform3D = (pb as Node3D).global_transform.orthonormalized() * Transform3D(f2.basis, f2.origin * scale)
				var bend := w1.basis.get_rotation_quaternion().angle_to(w2.basis.get_rotation_quaternion())
				print("ragdoll: joint of %s to %s (kind %d as made, record kind %d): the two frames %.3f m apart, %.1f degrees between them; the record's cone %.1f, twist %.1f to %.1f, hinge %.1f to %.1f degrees" % [
					pb.name, other.name, (pb as PhysicalBone3D).joint_type, int(jj.type), w1.origin.distance_to(w2.origin), rad_to_deg(bend),
					rad_to_deg(float(jj.cone)), rad_to_deg(float(jj.twist_low)), rad_to_deg(float(jj.twist_high)), rad_to_deg(float(jj.low)), rad_to_deg(float(jj.high))])
			var first: PhysicalBone3D = made[0]
			print("ragdoll: started: simulator %s (own %s), active %s, influence %.2f, simulating %s; first body %s bone %d, simulated %s, mass %.2f kg, joint %d, %d shapes, at %s, speed %s" % [
				sim.name, own, sim.active, sim.influence, sim.is_simulating_physics(), first.name, first.get_bone_id(), first.is_simulating_physics(),
				first.mass, first.joint_type, first.get_child_count(), str(first.global_position.snapped(Vector3.ONE * 0.01)), str(first.linear_velocity.snapped(Vector3.ONE * 0.01))])
			tree.create_timer(1.0).timeout.connect(func():
				if is_instance_valid(first):
					print("ragdoll: 1 s later: first body at %s, speed %s, simulated %s" % [str(first.global_position.snapped(Vector3.ONE * 0.01)),
						str(first.linear_velocity.snapped(Vector3.ONE * 0.01)), first.is_simulating_physics()]))
	tree.process_frame.connect(begin, CONNECT_ONE_SHOT)
	return made.size()


# A body with no joint in the record, held fast to the one it touches (read(): "weld"), as they lie now.
# OURS (ragdoll.weld, ragdoll.weld_gap): the record leaves out how the two halves of a trunk hang together (the spider's
# thorax and abdomen, the knight's hip and chest: their solids overlap, neither hangs on the other's bone). What stands
# farther off (the archer's quiver) falls by itself.
static func _weld(pb: PhysicalBone3D, weld: Array) -> void:
	if weld.is_empty() or not Rules.flag("ragdoll.weld", true) or float(weld[1]) > Rules.num("ragdoll.weld_gap", 0.05):
		return
	var other := pb.get_parent().get_node_or_null("pb_%d" % int(weld[0])) as PhysicalBone3D
	if other == null:
		return
	var hold := Generic6DOFJoint3D.new()      # as it is made every way and turn is locked
	hold.name = "Weld_%s" % pb.name
	hold.top_level = true
	pb.get_parent().add_child(hold)
	hold.global_position = pb.global_position
	hold.node_a = hold.get_path_to(other)
	hold.node_b = hold.get_path_to(pb)


# How fast each bone goes in `anim` at the moment `at`, in the world: {bone: [m/s, turn a second]}, {} where it stands still.
# Many deaths are a clip of a few frames with the ragdoll's event at its start: the drowned's bones go 5.4 m/s and the goatman
# brute's 3.8 from its first frame to its second and stand after it, so those two frames are there to give the speed. An event
# further on takes the frame before it. OURS: frames of a thirtieth of a second, and no more than ragdoll.clip_speed_most.
const FRAME := 1.0 / 30.0
static func _clip_speeds(skel: Skeleton3D, anim, at: float) -> Dictionary:
	if not (anim is Animation) or (anim as Animation).length < FRAME * 0.9:
		return {}
	var t0 := clampf(at - FRAME, 0.0, maxf((anim as Animation).length - FRAME, 0.0))
	var was := _bones_at(skel, anim, t0)
	var now := _bones_at(skel, anim, t0 + FRAME)
	var to_world := skel.global_transform.basis
	var turn := to_world.orthonormalized()
	var most := Rules.num("ragdoll.clip_speed_most", 12.0)
	var out := {}
	for i in now.size():
		var v := (to_world * (now[i].origin - was[i].origin) / FRAME).limit_length(most)
		var q := (now[i].basis.orthonormalized() * was[i].basis.orthonormalized().inverse()).get_rotation_quaternion()
		if q.w < 0.0:
			q = -q
		var w := (turn * (q.get_axis() * q.get_angle() / FRAME)).limit_length(most) if q.get_angle() > 1e-4 else Vector3.ZERO
		if v.length() > 0.01 or w.length() > 0.01:
			out[i] = [v, w]
	return out


# The skeleton's bones at a moment of a clip, in the skeleton's space.
static func _bones_at(skel: Skeleton3D, anim: Animation, time: float) -> Array[Transform3D]:
	var by := {}
	for t in anim.get_track_count():
		var path := anim.track_get_path(t)
		if path.get_subname_count() == 0 or anim.track_get_key_count(t) == 0:
			continue
		var one: Dictionary = by.get_or_add(String(path.get_subname(0)), {})
		match anim.track_get_type(t):
			Animation.TYPE_POSITION_3D:
				one["p"] = anim.position_track_interpolate(t, time)
			Animation.TYPE_ROTATION_3D:
				one["r"] = anim.rotation_track_interpolate(t, time)
	var out: Array[Transform3D] = []
	for i in skel.get_bone_count():
		var rest := skel.get_bone_rest(i)
		var k: Dictionary = by.get(String(skel.get_bone_name(i)), {})
		var x := Transform3D(Basis(k.r as Quaternion) if k.has("r") else rest.basis, k.get("p", rest.origin))
		var over := skel.get_bone_parent(i)
		out.append(out[over] * x if over >= 0 and over < i else x)
	return out


# A body's joint to the one before it, of the record's kind `jt` (0 a hinge, 1 or 3 a cone, 4 or 5 a
# pin; else none), made where the two bodies are now.
# HYPOTHESIS (the hinge): the record's two revolute angles come in either order and often do
# not hold 0 (10 and 45 degrees, 85 and 10), though its two frames meet in the pose at rest; so
# the range is taken from the lesser to the greater and widened to hold the angle at the start.
#
# The engine sets a joint's zero at the pose the two bodies have when it is made, not where the
# record's two frames meet (the pose at rest). The body dies in whatever pose it was in (the
# warg's death clips are 2 frames with the ragdoll event at their start), up to 90 degrees off
# the pose at rest. OURS (ragdoll.limit_widen): each range grows by that bend, so the engine's
# range about the pose of death holds the record's range about the pose at rest.
static func _joint(pb: PhysicalBone3D, jt: int, j: Dictionary) -> void:
	var bend := 0.0
	if jt in [0, 1, 3] and Rules.flag("ragdoll.limit_widen", true):
		var other := pb.get_parent().get_node_or_null("pb_%d" % int(j.other)) as Node3D
		if other != null:
			var f1: Transform3D = j.frame1
			var f2: Transform3D = j.frame
			bend = (other.global_transform.basis.orthonormalized() * f1.basis).get_rotation_quaternion().angle_to(
				(pb.global_transform.basis.orthonormalized() * f2.basis).get_rotation_quaternion())
	# HYPOTHESIS (kind 3: snakes' spines, tails): a cone with a spring in it, as it alone has flLinearFrequencyHz,
	# flAngularFrequencyHz and their damping; it has a cone angle of its own. The spring is not made
	if jt == 1 or jt == 3:
		pb.joint_type = PhysicalBone3D.JOINT_TYPE_CONE
		pb.set("joint_constraints/swing_span", minf(rad_to_deg(float(j.cone) + bend), 180.0))
		# OURS (ragdoll.twist_least, degrees): the least play of a cone's twist (0 on most joints)
		pb.set("joint_constraints/twist_span", minf(maxf(rad_to_deg(maxf(absf(float(j.twist_low)), absf(float(j.twist_high))) + bend), Rules.num("ragdoll.twist_least", 10.0)), 180.0))
	elif jt == 0:
		var lo := maxf(minf(minf(float(j.low), float(j.high)), 0.0) - bend, -PI)
		var hi := minf(maxf(maxf(float(j.low), float(j.high)), 0.0) + bend, PI)
		pb.joint_type = PhysicalBone3D.JOINT_TYPE_HINGE
		pb.set("joint_constraints/angular_limit_enabled", true)
		pb.set("joint_constraints/angular_limit_lower", rad_to_deg(lo))
		pb.set("joint_constraints/angular_limit_upper", rad_to_deg(hi))
	elif jt == 4 or jt == 5:
		pb.joint_type = PhysicalBone3D.JOINT_TYPE_PIN


## Whether a clip leaves the body on its feet: its highest bone at the last key still as high as ragdoll.stands of what it was
## at the first (OURS).
static func stands_after(anim: Animation, skeleton: Skeleton3D) -> bool:
	return height_at(anim, skeleton, anim.length) >= height_at(anim, skeleton, 0.0) * Rules.num("ragdoll.stands", 0.8)


# How high the highest bone is at a time of a clip, in the skeleton's space (Z up).
static func height_at(anim: Animation, skeleton: Skeleton3D, time: float) -> float:
	var poses := {}      # bone -> [place, turn, scale]
	for t in anim.get_track_count():
		var i := skeleton.find_bone(String(anim.track_get_path(t).get_concatenated_subnames()))
		if i < 0:
			continue
		var p: Array = poses.get_or_add(i, [skeleton.get_bone_pose_position(i), skeleton.get_bone_pose_rotation(i), skeleton.get_bone_pose_scale(i)])
		match anim.track_get_type(t):
			Animation.TYPE_POSITION_3D: p[0] = anim.position_track_interpolate(t, time)
			Animation.TYPE_ROTATION_3D: p[1] = anim.rotation_track_interpolate(t, time)
			Animation.TYPE_SCALE_3D: p[2] = anim.scale_track_interpolate(t, time)
	var all := []
	var top := 0.0
	for i in skeleton.get_bone_count():
		var own := skeleton.get_bone_pose(i)
		if poses.has(i):
			own = Transform3D(Basis((poses[i][1] as Quaternion).normalized()) * Basis.from_scale(poses[i][2]), poses[i][0])
		var up := skeleton.get_bone_parent(i)
		all.append((all[up] as Transform3D) * own if up >= 0 and up < i else own)
		top = maxf(top, (all[i] as Transform3D).origin.z)
	return top


## The physics of a body taken away (its node is hidden or freed).
static func clear(node: Node) -> void:
	if not is_instance_valid(node):
		return
	for s in node.find_children("*", "PhysicalBoneSimulator3D", true, false):
		if s.get_meta("own", false):
			s.queue_free()
		else:
			for c in s.get_children():   # the engine's own simulator stays, emptied
				if c is PhysicalBone3D or c is StaticBody3D:
					c.queue_free()


# OURS (ragdoll.most): no more bodies simulated at once than that; the oldest are made still
# where they lie.
static func _keep_few(tree: SceneTree) -> void:
	var live := []
	for s in tree.get_nodes_in_group(GROUP):
		if is_instance_valid(s) and not s.has_meta("still"):
			live.append(s)
	var most := Rules.whole("ragdoll.most", 12)
	live.sort_custom(func(x, y): return int(x.get_meta("born", 0)) < int(y.get_meta("born", 0)))
	while live.size() >= maxi(most, 1):
		var old: Node = live.pop_front()
		old.set_meta("still", true)
		for pb in old.get_children():
			if pb is PhysicalBone3D:
				PhysicsServer3D.body_set_mode((pb as PhysicalBone3D).get_rid(), PhysicsServer3D.BODY_MODE_STATIC)


# One solid as a collision shape in its bone's space, sizes times `scale`; its volume as meta.
static func _shape(s: Dictionary, scale: float) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	var r: float = float(s.radius) * scale
	var a: Vector3 = (s.a as Vector3) * scale
	var b: Vector3 = (s.b as Vector3) * scale
	match int(s.type):
		0:
			if r <= 0.0:
				cs.free()
				return null
			var ball := SphereShape3D.new()
			ball.radius = r
			cs.shape = ball
			cs.position = a
			cs.set_meta("volume", 4.0 / 3.0 * PI * r * r * r)
		1:
			if r <= 0.0:
				cs.free()
				return null
			var span := a.distance_to(b)
			if span < 0.001:
				var ball := SphereShape3D.new()
				ball.radius = r
				cs.shape = ball
			else:
				var cap := CapsuleShape3D.new()
				cap.radius = r
				cap.height = span + 2.0 * r
				cs.shape = cap
				var up := (b - a) / span
				cs.basis = Basis(Quaternion(Vector3.UP, up)) if absf(up.dot(Vector3.UP)) < 0.9999 else (Basis.IDENTITY if up.y > 0.0 else Basis(Vector3.RIGHT, PI))
			cs.position = (a + b) * 0.5
			cs.set_meta("volume", PI * r * r * span + 4.0 / 3.0 * PI * r * r * r)
		2:
			var pts: PackedVector3Array = s.points
			if pts.size() < 4:
				cs.free()
				return null
			var scaled := PackedVector3Array()
			for p in pts:
				scaled.append(p * scale)
			var hull := ConvexPolygonShape3D.new()
			hull.points = scaled
			cs.shape = hull
			cs.set_meta("volume", float(s.volume) * scale * scale * scale)
		_:
			cs.free()
			return null
	return cs


static func _v3(v) -> Vector3:
	return Vector3(float(v[0]), float(v[1]), float(v[2])) if v is Array and v.size() >= 3 else Vector3.ZERO


static func _xf(t) -> Transform3D:
	if not (t is Dictionary):
		return Transform3D.IDENTITY
	var q = t.get("q")
	var rot := Quaternion(float(q.get("x", 0.0)), float(q.get("y", 0.0)), float(q.get("z", 0.0)), float(q.get("w", 1.0))) if q is Dictionary else Quaternion.IDENTITY
	if rot.length() < 0.001:
		rot = Quaternion.IDENTITY
	return Transform3D(Basis(rot.normalized()), _v3(t.get("wp")))
