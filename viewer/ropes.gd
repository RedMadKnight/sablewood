# The ropes, chains, beams and arcs between two places (group 32, 976 records; docs/14_effects.md E4).
# From the game:
#   TriggerEventAddRope: snoRope, tDefaultRopeAttachPoints[2] (from, to) and arAdditionalAttachPoints[] (between them: hp_bladebase,
#       hp_bladetip and hp_bladecenter; hp_lefthand, hp_lookat and hp_leftelbow, hp_leftshoulder), each {tHardpointLink, eTargetType,
#       dwAttachedActorID, tTargetLocatorName, transformLocalOffset}; vecScalar [the width's factor, the length's], tDuration;
#   RopeDefinition:
#     dwRopeFlags bit 3 (8): it goes on until it is let go (88 of 100 named "persistent", 1 of 100 named "burst"); bit 5 (32): as many
#         knots as flKnotsPerMeter gives (98 of 100 with it have a value of their own there, 35 without it), else nWidth of them;
#     pathWidthOverTime * pathWidthOverLength: its width in metres (fishing line 0.01, ropes to swing on 0.03, chains 0.05 to 0.1, the
#         portal's scroll 0.22; times nWidth the scroll would be wider than long);
#     nRopeType: 2 turned to the camera (816), 3 a tube of nCircleSegmentCount sides (the ropes to swing on), 0 and 1 below;
#     tSystemDurationRange, flOutroDuration, colours, intensity and alphas, the distortion, fTextureRepeatCount: as a trail's (trails.gd);
#     pathTangentSourceOverTime, pathTangentDestinationOverTime ([along it, aside, up]): how it leaves each end: 88 of the 101 named
#         "arcing" have (0.1, 0, 1) and (-0.1, 0, 1), and rise from both; "...World": in the world's axes;
#     path{Source,Dest}Point{WorldUp,AlongRope,Perpendicular}Motion: how its ends move, m;
#     snoPhysics: it hangs (flGravityMultiplier), flLength long.
# HYPOTHESIS:
#   both tangents (1, 1, 1), as in the record "Axe Bad Data" everything else starts from: none set; the tangents are metres;
#   what the curves over the length say is drawn between the knots too: 26 ropes of two knots have an alpha of 0 at both;
#   nRopeType 0 (the scrolls): a flat strip across its first hardpoint's Z; 1: two ribbons across each other;
#   eTargetType 2: a body of the effect's own, the second end on its target when there is one ("..._actorToActor"); 1 an object of the
#       cutscene (dwAttachedActorID), 0 a locator: both by who plays it (`find`), else as 2;
#   the width swings between tSineWidthAmplitudeRange's least and most, the rope sways aside between tSineOffsetAmplitudeRange's
#       ([-0.1, 0.2] is even about 0), each by its waves over the length and a second, times its two multipliers;
#   pathXAmpOverLength and pathYAmpOverLength (m) wind it: aside and up, a quarter of a wave apart, pathFreqOverTime waves over its length,
#       pathPhaseSpeedOverTime waves a second; unk_14d71e7 and unk_3e97148, which stand by them and are 1 or a draw from -1 to 1 fading
#       to 0 ("lightning_totalArc"), are their factors over the time;
#   unk_fd2b7ac (0 to 1 within the first tenth of beams and thrown chains): how far towards its end it has come;
#   pathNoiseRangeOverLength: how far (m) each knot is off, drawn once;
#   ptMsgTriggeredEvents: message 4000 (all but a few): what begins with it, particles, lights and sounds, at the hardpoints
#       hp_ropehead (its first end), hp_ropetail (its last), hp_ropeknots (one of its knots), hp_ropeallknots (each): parts_of.
# OURS: effects.ropes (whether), effects.ropes_most (at once), effects.rope_knots_most; a hanging rope's knots are pulled together
#   effects.rope_rounds times a frame, and lose effects.rope_drag of their speed a second.
# NOT READ: what is not known: dwRopeFlags' other bits, unk_daaa964, unk_ac6c29b, unk_e590d3c, unk_24547d4, unk_b1810a4, unk_5af7863,
#   unk_3a6dc3c, unk_5ddd86f, pathSeparation (1 in 907); nNoiseFrequency, tNoiseRateRange (0 in nearly all); nTraversalWidth (the hero
#   does not swing on ropes yet); tSystemDurationScalar. What makes no difference to a rope held at both ends that hits nothing: flMass,
#   flMassEnd, flMassTaperFactor, fCollisionRadius. flStiffness, flWindFactor: its physics are ours and have neither.
# STILL TO BE PLAYED: messages 4001, 25 and 1153 of ptMsgTriggeredEvents (18, 28 and 31 events).
extends "res://viewer/strips.gd"

const GOES_ON := 8
const BY_METRE := 32
const FLAT := 0                          # nRopeType
const CROSSED := 1
const TUBE := 3
const HEAD := 3471337311
const TAIL := 3471764471
const A_KNOT := 2888878652
const ALL_KNOTS := 283867573
const MSG_BEGUN := 4000
const GRAVITY := 9.81
const Ragdoll = preload("res://viewer/ragdoll.gd")      # what a PhysicsDefinition says
const OVER_LENGTH := ["pathColorOverLength", "pathAlphaOverLength", "pathAlpha2OverLength", "pathColorIntensityOverLength", "pathDistortionFactorOverLength",
	"pathWidthOverLength"]
const CURVES := OVER_LENGTH + ["pathColorOverTime", "pathAlpha", "pathAlpha2OverTime", "pathColorIntensityOverTime", "pathDistortionFactorOverTime", "pathWidthOverTime",
	"pathSourcePointWorldUpMotion", "pathSourcePointAlongRopeMotion", "pathSourcePointPerpendicularMotion", "pathDestPointWorldUpMotion",
	"pathDestPointAlongRopeMotion", "pathDestPointPerpendicularMotion", "unk_fd2b7ac", "pathXAmpOverLength", "pathYAmpOverLength", "unk_14d71e7",
	"unk_3e97148", "pathFreqOverTime", "pathPhaseSpeedOverTime", "pathSineWidthMultiplierOverLength", "pathSineWidthMultiplierOverTime",
	"pathSineOffsetMultiplierOverLength", "pathSineOffsetMultiplierOverTime", "pathNoiseRangeOverLength", "pathTangentSourceOverTime",
	"pathTangentDestinationOverTime", "pathTangentSourceOverTimeWorld", "pathTangentDestinationOverTimeWorld"]

static var _living: Array = []

var _d := {}
var _c := {}
var _places := Callable()                # () -> [Transform3D]: from, between, to, in its parent's frame; [] when one is gone
var _by := 1.0                           # the event's factor of the width
var _long := 1.0                         # and of the length
var _seconds: float
var _swing: Array                        # the width's [least, how much more, waves, waves a second]
var _sway: Array                         # the offset's
var _seed := 0
var _phase := 0.0
var _age := 0.0
var _until := INF
var _going := -1.0
var _at: Array = []                      # where its ends were last
var _hung := PackedVector3Array()        # a hanging rope's knots
var _was := PackedVector3Array()
var _twin: MeshInstance3D = null
var _knots := PackedVector3Array()       # as last drawn


# ---- the records (the worker) ----

## The event of an effect group as this file takes it: {rope, ends: [{hash, type, actor, locator, offset}], width, length, seconds};
## {} for one that draws nothing.
static func of_event(ev: Dictionary) -> Dictionary:
	var sno := Curves.sno(ev.get("snoRope"))
	var by := Curves.pair({"s": ev.get("vecScalar")}, "s", 1.0)
	var two = ev.get("tDefaultRopeAttachPoints")
	if sno <= 0 or by.x <= 0.0 or not (two is Array) or (two as Array).size() < 2:
		return {}
	var more = ev.get("arAdditionalAttachPoints")
	var ends := []
	for p in [two[0]] + (more if more is Array else []) + [two[1]]:
		var link = p.get("tHardpointLink") if p is Dictionary else null
		var info = link.get("tInfo") if link is Dictionary else null
		ends.append({"hash": int(info.get("dwHash", 0)) if info is Dictionary else 0, "type": int(p.get("eTargetType", 2)), "actor": int(p.get("dwAttachedActorID", 0)),
			"locator": int(p.get("tTargetLocatorName", 0)), "offset": Curves.transform(p.get("transformLocalOffset"))})
	return {"rope": sno, "ends": ends, "width": by.x, "length": by.y, "seconds": float(ev.get("tDuration", 0.0))}


static func read(st, sno: int) -> Dictionary:
	var rec := Curves.record(st, sno)
	return from_record(rec, sno, read_look(st, Curves.sno(rec.get("snoMaterial"))), Curves.record(st, Curves.sno(rec.get("snoPhysics"))))


static func from_record(rec: Dictionary, sno: int, look: Dictionary, physics := {}) -> Dictionary:
	if String(rec.get("__type", "")) != "RopeDefinition" or look.is_empty():
		return {}
	var curves := {}
	for k in CURVES:
		curves[k] = Curves.of(rec, k)
	var along := []
	for m in rec.get("ptMsgTriggeredEvents", []):
		if m is Dictionary and int(m.get("dwMsgKey", 0)) == MSG_BEGUN:
			along.append_array(m.get("ptTriggerEvent", []))
	return {"id": sno, "rec": rec, "look": look, "curves": curves, "physics": physics, "along": along}


# ---- in play ----

## A rope of `d` (read) begun by event `e` (of_event) under `parent`; `places` is called each frame.
static func begin(parent: Node, d: Dictionary, e: Dictionary, places: Callable, scale_by := 1.0) -> MeshInstance3D:
	if d.is_empty() or parent == null or not Rules.flag("effects.ropes", true):
		return null
	_living = _living.filter(func(t): return is_instance_valid(t))
	if _living.size() >= Rules.whole("effects.ropes_most", 80):
		return null
	var same := _living.filter(func(t): return t._d.id == d.id and t._going < 0.0)
	var most := int(d.rec.get("dwMaxSystems", 0))
	if most > 0 and same.size() >= most:
		same[0].let_go()
	var t = load("res://viewer/ropes.gd").new()
	t._start(d, e, places, scale_by)
	parent.add_child(t)
	_living.append(t)
	return t


func _start(d: Dictionary, e: Dictionary, places: Callable, scale_by: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	_seed = rng.randi()
	_d = d
	_places = places
	_c = Curves.drawn(d.curves, rng)
	_by = float(e.get("width", 1.0)) * scale_by
	_long = float(e.get("length", 1.0)) * scale_by
	_seconds = maxf(0.02, Curves.from_range(d.rec, "tSystemDurationRange", rng, 1.0))
	var a := Curves.pair(d.rec, "tSineWidthAmplitudeRange", 1.0)
	_swing = [a.x, a.y, Curves.from_range(d.rec, "tSineWidthFrequencyRange", rng, 1.0), Curves.from_range(d.rec, "tSineWidthSpeedRange", rng)]
	a = Curves.pair(d.rec, "tSineOffsetAmplitudeRange", 0.0)
	_sway = [a.x, a.y, Curves.from_range(d.rec, "tSineOffsetFrequencyRange", rng, 1.0), Curves.from_range(d.rec, "tSineOffsetSpeedRange", rng)]
	_until = float(e.get("seconds", 0.0)) if float(e.get("seconds", 0.0)) > 0.0 else INF
	if not _goes_on():
		_until = minf(_until, _seconds)
	material_override = material_of(d.look)
	name = "rope%d" % int(d.id)
	if int(d.rec.get("nRopeType", 2)) == CROSSED:
		_twin = load("res://viewer/strips.gd").new()
		_twin.material_override = material_override
		add_child(_twin)


func _goes_on() -> bool:
	return int(_d.rec.get("dwRopeFlags", 0)) & GOES_ON != 0


## It goes out within its flOutroDuration.
func let_go() -> void:
	if _going < 0.0:
		_going = 0.0


## Where a hardpoint of the rope itself is, in its parent's frame, x along it: one place, all its knots, or [] for another name.
func parts_of(hash: int) -> Array:
	var n := _knots.size()
	if n < 2 or not (hash in [HEAD, TAIL, A_KNOT, ALL_KNOTS]):
		return []
	var which := [0] if hash == HEAD else [n - 1] if hash == TAIL else [randi() % n] if hash == A_KNOT else range(n)
	return which.map(func(k): return Transform3D(_frame(_knots[mini(k + 1, n - 1)] - _knots[maxi(k - 1, 0)]), _knots[k]))


func _process(dt: float) -> void:
	step(dt)


func step(dt: float) -> void:
	_age += dt
	if _going >= 0.0:
		_going += dt
		if _going >= float(_d.rec.get("flOutroDuration", 0.0)):
			queue_free()
			return
	elif _age >= _until:
		let_go()
	var now: Array = _places.call() if _places.is_valid() else []
	if now.size() >= 2:
		_at = now
	else:
		let_go()
	if _at.size() < 2:
		return
	_phase += _time("pathPhaseSpeedOverTime", 0.0) * dt
	_knots = _line(dt)
	_draw_along(_knots)


func _time(curve: String, without = 1.0):
	return Curves.now(_c[curve], _age, _seconds, _goes_on(), without)


# Its knots from end to end.
func _line(dt: float) -> PackedVector3Array:
	var a: Vector3 = (_at[0] as Transform3D).origin
	var b: Vector3 = (_at[-1] as Transform3D).origin
	var frame := _frame(b - a)
	var up := Vector3(0, 0, 1)
	a += up * float(_time("pathSourcePointWorldUpMotion", 0.0)) + frame.x * float(_time("pathSourcePointAlongRopeMotion", 0.0)) + frame.y * float(_time("pathSourcePointPerpendicularMotion", 0.0))
	b += up * float(_time("pathDestPointWorldUpMotion", 0.0)) + frame.x * float(_time("pathDestPointAlongRopeMotion", 0.0)) + frame.y * float(_time("pathDestPointPerpendicularMotion", 0.0))
	var through := PackedVector3Array([a])
	for k in range(1, _at.size() - 1):
		through.append((_at[k] as Transform3D).origin)
	through.append(b)
	var length := 0.0
	for k in range(1, through.size()):
		length += through[k].distance_to(through[k - 1])
	var n := int(_d.rec.get("nWidth", 2))
	if int(_d.rec.get("dwRopeFlags", 0)) & BY_METRE:
		n = ceili(length * float(_d.rec.get("flKnotsPerMeter", 1.0))) + 1
	n = clampi(n, maxi(2, through.size()), maxi(2, Rules.whole("effects.rope_knots_most", 64)))
	if not (_d.physics as Dictionary).is_empty() and through.size() == 2:
		return _hang(a, b, n, dt)
	var reach := clampf(_time("unk_fd2b7ac"), 0.0, 1.0)
	var from: Vector3 = _time("pathTangentSourceOverTime", Vector3.ZERO)
	var to: Vector3 = _time("pathTangentDestinationOverTime", Vector3.ZERO)
	if from == Vector3.ONE and to == Vector3.ONE:
		from = Vector3.ZERO
		to = Vector3.ZERO
	from = frame * from + _time("pathTangentSourceOverTimeWorld", Vector3.ZERO)
	to = frame * to + _time("pathTangentDestinationOverTimeWorld", Vector3.ZERO)
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed
	var x_by: float = _time("unk_14d71e7")
	var y_by: float = _time("unk_3e97148")
	var waves: float = _time("pathFreqOverTime")
	var sway: float = _time("pathSineOffsetMultiplierOverTime")
	var out := PackedVector3Array()
	for k in n:
		var u := float(k) / (n - 1)
		var p := _through(through, u * reach) + from * 3.0 * u * (1.0 - u) * (1.0 - u) + to * 3.0 * u * u * (1.0 - u)
		var turn := TAU * (waves * u + _phase)
		p += frame.y * float(Curves.at(_c.pathXAmpOverLength, u, 0.0)) * x_by * cos(turn) + frame.z * float(Curves.at(_c.pathYAmpOverLength, u, 0.0)) * y_by * sin(turn)
		p += frame.y * _wave(_sway, u) * sway * float(Curves.at(_c.pathSineOffsetMultiplierOverLength, u))
		p += _jitter(rng, u, frame)
		out.append(p)
	return out


# x along it, y aside (level), z up from it.
static func _frame(way: Vector3) -> Basis:
	var x := way.normalized() if way.length_squared() > 1e-10 else Vector3(1, 0, 0)
	var y := Vector3(0, 0, 1).cross(x)
	y = y.normalized() if y.length_squared() > 1e-6 else Vector3(0, 1, 0)
	return Basis(x, y, x.cross(y))


# The place `u` of the way along the line through all its points.
static func _through(points: PackedVector3Array, u: float) -> Vector3:
	if points.size() == 2:
		return points[0].lerp(points[1], u)
	var at := clampf(u, 0.0, 1.0) * (points.size() - 1)
	var i := mini(int(at), points.size() - 2)
	return points[i].cubic_interpolate(points[i + 1], points[maxi(i - 1, 0)], points[mini(i + 2, points.size() - 1)], at - i)


func _wave(w: Array, u: float) -> float:
	return w[0] + w[1] * (0.5 + 0.5 * sin(TAU * (w[2] * u + w[3] * _age)))


func _jitter(rng: RandomNumberGenerator, u: float, frame: Basis) -> Vector3:
	var c: Dictionary = _c.pathNoiseRangeOverLength
	if c.is_empty():
		return Vector3.ZERO
	var lo: float = Curves.at(c.merged({"pick": 0.0}, true), u, 0.0)
	var hi: float = Curves.at(c.merged({"pick": 1.0}, true), u, 0.0)
	if lo == hi:
		lo = -hi
	return frame.y * rng.randf_range(lo, hi) + frame.z * rng.randf_range(lo, hi) if hi != 0.0 or lo != 0.0 else Vector3.ZERO


# A rope that hangs: its knots fall and are pulled together again; its ends are held.
func _hang(a: Vector3, b: Vector3, n: int, dt: float) -> PackedVector3Array:
	if _hung.size() != n:
		_hung = PackedVector3Array()
		for k in n:
			_hung.append(a.lerp(b, float(k) / (n - 1)))
		_was = _hung.duplicate()
	var each := maxf(0.001, float(_d.rec.get("flLength", 1.0)) * _long / (n - 1))
	var t := minf(dt, 1.0 / 20.0)
	# its PhysicsDefinition, as the bodies' (ragdoll.gd): whether it falls, its damping, the air; nMaxIterations 8 on ropes of
	# the game's (3 on a body): HYPOTHESIS: the rounds of its solver, so ours go by it
	var phys: Dictionary = Ragdoll.terms_of(_d.physics)
	var fall := Vector3(0, 0, -GRAVITY * float(phys.gravity))
	var wind: Vector3 = global_basis.orthonormalized().inverse() * Ragdoll.Cloth.blows if is_inside_tree() else Vector3.ZERO
	var slows: float = Rules.num("effects.rope_drag", 1.5) + float(phys.linear_damp)
	for k in range(1, n - 1):
		var went := (_hung[k] - _was[k]) * maxf(0.0, 1.0 - slows * t)
		_was[k] = _hung[k]
		_hung[k] += went + (fall + Ragdoll.pull(phys, went / maxf(t, 0.001), wind, Vector3(0, 0, 1), t)) * t * t
	for i in clampi(roundi(Rules.whole("effects.rope_rounds", 12) * (float(phys.rounds) / 8.0 if int(phys.rounds) > 0 else 1.0)), 1, 60):
		_hung[0] = a
		_hung[n - 1] = b
		for k in n - 1:
			var way := _hung[k + 1] - _hung[k]
			var far := way.length()
			if far > each:                   # (a rope is not pushed apart)
				var by := way * (0.5 * (far - each) / far)
				_hung[k] += by
				_hung[k + 1] -= by
	_hung[0] = a
	_hung[n - 1] = b
	return _hung


# The strip along its knots, with a row more wherever a curve over the length has a key.
func _draw_along(knots: PackedVector3Array) -> void:
	var metres := PackedFloat32Array([0.0])
	for k in range(1, knots.size()):
		metres.append(metres[-1] + knots[k].distance_to(knots[k - 1]))
	var parts := {}
	for k in knots.size():
		parts[float(k) / (knots.size() - 1)] = true
	for u in keys_between(_c, OVER_LENGTH):
		parts[u] = true
	var us := parts.keys()
	us.sort()
	var rec: Dictionary = _d.rec
	var paint: Color = _time("pathColorOverTime", Color.WHITE)
	var alpha := clampf(_time("pathAlpha"), 0.0, 1.0)
	if _going >= 0.0:
		alpha *= clampf(1.0 - _going / maxf(0.001, float(rec.get("flOutroDuration", 0.0))), 0.0, 1.0)
	var alpha2: float = _time("pathAlpha2OverTime")
	var glow: float = _time("pathColorIntensityOverTime")
	var bend: float = _time("pathDistortionFactorOverTime")
	var wide: float = float(_time("pathWidthOverTime")) * _by
	var swing: float = _time("pathSineWidthMultiplierOverTime")
	var repeats := float(rec.get("fTextureRepeatCount", 1.0))
	var kind := int(rec.get("nRopeType", 2))
	var eye_at := eye()
	var rows := []
	var second := []
	var side := Vector3(1, 0, 0)
	var up := Vector3(0, 0, 1)
	for u in us:
		var at: float = u * (knots.size() - 1)
		var i := mini(int(at), knots.size() - 2)
		var p := knots[i].lerp(knots[i + 1], at - i)
		var along := knots[mini(i + 2, knots.size() - 1)] - knots[i] if at - i > 0.5 else knots[i + 1] - knots[maxi(i - 1, 0)]
		var half := maxf(0.0, 0.5 * wide * float(Curves.at(_c.pathWidthOverLength, u)) * lerpf(1.0, _wave(_swing, u), swing * float(Curves.at(_c.pathSineWidthMultiplierOverLength, u))))
		var c: Color = paint * (Curves.at(_c.pathColorOverLength, u, Color.WHITE) as Color)
		c.a = clampf(alpha * clampf(Curves.at(_c.pathAlphaOverLength, u), 0.0, 1.0), 0.0, 1.0)
		var row := {"color": c, "glow": glow * float(Curves.at(_c.pathColorIntensityOverLength, u)), "left": alpha2 * float(Curves.at(_c.pathAlpha2OverLength, u)),
			"v": u * repeats, "metre": lerpf(metres[i], metres[i + 1], at - i), "bend": bend * float(Curves.at(_c.pathDistortionFactorOverLength, u))}
		var normal: Vector3 = (_at[0] as Transform3D).basis.z if kind == FLAT else eye_at - p
		var got: Array = ring(p, along, half, maxi(3, int(rec.get("nCircleSegmentCount", 6))), side) if kind == TUBE else flat(p, along, normal, half, side)
		row["pts"] = got[0]
		side = got[1]
		if _twin != null:
			var other: Array = flat(p, along, along.cross(normal), half, up)
			up = other[1]
			second.append(row.merged({"pts": other[0]}, true))
		rows.append(row)
	lay(rows)
	if _twin != null:
		_twin.lay(second)
