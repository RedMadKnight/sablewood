# The trails behind weapons, missiles and bodies (group 45, 1606 records; docs/10_actors.md).
# From the game:
#   TriggerEventAddTrail: snoTrail, trailBase.dwHash (the hardpoint it begins at), unk_526c582[] (further hardpoints: a weapon's
#       blade centre and tip), vecScalar [its width's factor, its length's], tDuration;
#   TrailDefinition:
#     eTrailSpawnType: 1 a piece is laid each so many metres ("..._Decal_Distance"), 2 each so many seconds ("..._Time");
#     tTrailLengthRange (m), tTrailDurationRange (s), nSegmentCount: how long it is and in how many pieces;
#     nTrailType: 2 a ribbon turned to the camera; 0 a ribbon lying across eNormalAxis of its source (0 X, 1 Y, 2 Z: the 89 laid on
#         the ground without further hardpoints have Z), or spanned between its hardpoints (all 34 with three have flBaseWidth 0);
#         3 a tube of nCircleSegmentCount sides (reins, ferroDrip);
#     flBaseWidth * pathScaleOverTime * pathScaleOverLength: its width; over the length 0 is at the source;
#     tSystemDurationRange: the time its "OverTime" curves and pathAlpha run in; dwTrailDefFlags bit 0: it goes on until it is let
#         go, staying in the curves' section; flOutroDuration: how long it takes to go out;
#     colour, its intensity and the two alphas over time and over length; fTextureRepeatCount; pathDistortionFactorOverLength;
#     path{World,Local}VelocityOver{Time,Length}: how what is laid drifts (m/s; local: in the source's axes as it was laid);
#     dwTrailDefFlags bit 4 (16): laid on the ground (nearly all of the 78 are named "decalTrail" or "ground").
# HYPOTHESIS:
#   nTrailType 1 (59, arrows' trails): two ribbons across each other;
#   eTrailSpawnType 1 ends at its length or its duration, whichever comes first (both are set in all): a weapon at rest has none;
#   the width swings: tSineAmplitudeRange [least, how much more] is what the sine of tSineFrequencyRange waves along it and
#       tSineSpeedRange waves a second runs through ([0.8, 0.2], [0.5, 0.5], [1, 0]: they mostly sum up to 1; the rope's own offset
#       [-0.1, 0.2] is even about 0), times pathSineMultiplierOver{Time,Length};
#   with further hardpoints pathScale... scales the span about its middle; a ribbon turned to the camera starts at their middle;
#   what the curves over the length say is drawn between its pieces too (as for ropes, where the records show it: ropes.gd);
#   dwMaxSystems: no more of the same trail at once, the oldest goes out.
# OURS: effects.trails (whether), effects.trails_most (how many at once); a trail laid on the ground lies LIFT over it.
# NOT READ, their meaning is not known: dwTrailDefFlags bits 1, 2, 5; unk_3a6dc3c and unk_5ddd86f (curves within 0 and 1 over the time
#   and the length); unk_e8edd27 (0 in 1487); unk_5a7f188 (2.5 in 1576; the depth of a decal?); tSystemDurationScalar,
#   tTrailDurationScalar, tTrailLengthScalar (functions 21, 12, 11, 1, 2, 24 of something not known).
extends "res://viewer/strips.gd"

const GOES_ON := 1
const ON_GROUND := 16
const LIFT := 0.05                       # ours: m
const BY_WAY := 1                        # eTrailSpawnType
const SPAN := 0                          # nTrailType
const CROSSED := 1
const TUBE := 3
const OVER_LENGTH := ["pathColorOverLength", "pathAlphaOverLength", "pathAlpha2OverLength", "pathDistortionFactorOverLength", "pathColorIntensityOverLength",
	"pathScaleOverLength"]
const CURVES := OVER_LENGTH + ["pathColorOverTime", "pathAlpha", "pathAlpha2OverTime", "pathColorIntensityOverTime", "pathScaleOverTime",
	"pathWorldVelocityOverTime", "pathWorldVelocityOverLength", "pathLocalVelocityOverTime", "pathLocalVelocityOverLength",
	"pathSineMultiplierOverLength", "pathSineMultiplierOverTime"]

static var _living: Array = []           # the trails that are out, the oldest first

var _d := {}
var _c := {}                             # the curves as this one drew them
var _places := Callable()                # () -> [Transform3D]: its source's hardpoints in its parent's frame, [] when the source is gone
var _floor := Callable()                 # (place) -> the ground's height there
var _way: float                          # m
var _width: float                        # m
var _lasts: float                        # s
var _seconds: float
var _sine: Array                         # [amplitude's least, how much more, waves, waves a second]
var _pieces: Array = []                  # [{pts, axes, born, metre}], the newest first
var _head: Array = []                    # where the source was last
var _gone := 0.0                         # metres the source has gone
var _since := 0.0                        # s since the last piece
var _age := 0.0
var _until := INF
var _going := -1.0                       # s since it was let go; below 0: it has not been
var _twin: MeshInstance3D = null         # the second ribbon of a crossed one


# ---- the records (the worker) ----

## The event of an effect group as this file takes it: {trail, points: [hashes], width, length, seconds}; {} for one that draws nothing.
static func of_event(ev: Dictionary) -> Dictionary:
	var sno := Curves.sno(ev.get("snoTrail"))
	var by := Curves.pair({"s": ev.get("vecScalar")}, "s", 1.0)
	var points := []
	for link in [ev.get("trailBase")] + (ev.get("unk_526c582") if ev.get("unk_526c582") is Array else []):
		var info = link.get("tInfo") if link is Dictionary else null
		points.append(int(info.get("dwHash", 0)) if info is Dictionary else 0)
	if sno <= 0 or by.y <= 0.0 or (by.x <= 0.0 and points.size() < 2):
		return {}
	return {"trail": sno, "points": points, "width": by.x, "length": by.y, "seconds": float(ev.get("tDuration", 0.0))}


## What the trail's record says, with its material's look; {} for one that cannot be read.
static func read(st, sno: int) -> Dictionary:
	var rec := Curves.record(st, sno)
	return from_record(rec, sno, read_look(st, Curves.sno(rec.get("snoMaterial"))))


static func from_record(rec: Dictionary, sno: int, look: Dictionary) -> Dictionary:
	if String(rec.get("__type", "")) != "TrailDefinition" or look.is_empty():
		return {}
	var curves := {}
	for k in CURVES:
		curves[k] = Curves.of(rec, k)
	return {"id": sno, "rec": rec, "look": look, "curves": curves}


# ---- in play ----

## A trail of `d` (read) begun by event `e` (of_event) under `parent`. `places` is called each frame; `floor_at` may be left out.
static func begin(parent: Node, d: Dictionary, e: Dictionary, places: Callable, floor_at := Callable(), scale_by := 1.0) -> MeshInstance3D:
	if d.is_empty() or parent == null or not Rules.flag("effects.trails", true):
		return null
	_living = _living.filter(func(t): return is_instance_valid(t))
	if _living.size() >= Rules.whole("effects.trails_most", 80):
		return null
	var same := _living.filter(func(t): return t._d.id == d.id and t._going < 0.0)
	var most := int(d.rec.get("dwMaxSystems", 0))
	if most > 0 and same.size() >= most:
		same[0].let_go()
	var t = load("res://viewer/trails.gd").new()
	t._start(d, e, places, floor_at, scale_by)
	parent.add_child(t)
	_living.append(t)
	return t


func _start(d: Dictionary, e: Dictionary, places: Callable, floor_at: Callable, scale_by: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	_d = d
	_places = places
	_floor = floor_at
	_c = Curves.drawn(d.curves, rng)
	_way = maxf(0.01, Curves.from_range(d.rec, "tTrailLengthRange", rng, 1.0) * float(e.get("length", 1.0)) * scale_by)
	_lasts = maxf(0.02, Curves.from_range(d.rec, "tTrailDurationRange", rng, 1.0) * (float(e.get("length", 1.0)) if int(d.rec.get("eTrailSpawnType", 2)) != BY_WAY else 1.0))
	_seconds = maxf(0.02, Curves.from_range(d.rec, "tSystemDurationRange", rng, 1.0))
	var swing := Curves.pair(d.rec, "tSineAmplitudeRange", 1.0)
	_sine = [swing.x, swing.y, Curves.from_range(d.rec, "tSineFrequencyRange", rng, 1.0), Curves.from_range(d.rec, "tSineSpeedRange", rng)]
	_until = float(e.get("seconds", 0.0)) if float(e.get("seconds", 0.0)) > 0.0 else INF
	if not (int(d.rec.get("dwTrailDefFlags", 0)) & GOES_ON):
		_until = minf(_until, _seconds)
	_width = float(d.rec.get("flBaseWidth", 1.0)) * float(e.get("width", 1.0)) * scale_by
	material_override = material_of(d.look)
	name = "trail%d" % int(d.id)
	if int(d.rec.get("nTrailType", 2)) == CROSSED:
		_twin = load("res://viewer/strips.gd").new()
		_twin.material_override = material_override
		add_child(_twin)


## It goes out within its flOutroDuration.
func let_go() -> void:
	if _going < 0.0:
		_going = 0.0


func _process(dt: float) -> void:
	step(dt)


## `dt` seconds on: what its source did since, what is laid drifts and ends, and the strip is drawn anew.
func step(dt: float) -> void:
	_age += dt
	if _going >= 0.0:
		_going += dt
		if _going >= float(_d.rec.get("flOutroDuration", 0.0)):
			queue_free()
			return
	elif _age >= _until:
		let_go()
	_drift(dt)
	var now: Array = _places.call() if _places.is_valid() else []
	if now.is_empty():
		_head = []
		let_go()
	else:
		_lay_from(now, dt)
	_pieces = _pieces.filter(func(p): return _part(p) <= 1.0 or is_same(p, _pieces[_kept()]))
	_draw_it()


# The first piece past the end is kept: the strip ends between it and the one before.
func _kept() -> int:
	for i in _pieces.size():
		if _part(_pieces[i]) > 1.0:
			return i
	return _pieces.size() - 1


# How far along the strip a piece is: 0 at the source, 1 at its end.
func _part(p: Dictionary) -> float:
	var by_time: float = (_age - float(p.born)) / _lasts
	return maxf(by_time, (_gone - float(p.metre)) / _way) if int(_d.rec.get("eTrailSpawnType", 2)) == BY_WAY else by_time


func _drift(dt: float) -> void:
	var world: Vector3 = _over_time("pathWorldVelocityOverTime", Vector3.ZERO)
	var local: Vector3 = _over_time("pathLocalVelocityOverTime", Vector3.ZERO)
	for p in _pieces:
		var u := clampf(_part(p), 0.0, 1.0)
		var by: Vector3 = world + Curves.at(_c.pathWorldVelocityOverLength, u, Vector3.ZERO) + (p.axes as Basis) * (local + Curves.at(_c.pathLocalVelocityOverLength, u, Vector3.ZERO))
		if by != Vector3.ZERO:
			for k in p.pts.size():
				p.pts[k] += by * dt


func _over_time(curve: String, without = 1.0):
	return Curves.now(_c[curve], _age, _seconds, int(_d.rec.get("dwTrailDefFlags", 0)) & GOES_ON != 0, without)


# Pieces on the way from where the source was to where it is.
func _lay_from(now: Array, dt: float) -> void:
	if _head.size() != now.size():
		_head = now
		_put(now, _age)
		return
	var went: float = _mid(_head).distance_to(_mid(now))
	var segments := maxi(1, int(_d.rec.get("nSegmentCount", 5)))
	var steps := 0
	var each: float
	var first: float
	if int(_d.rec.get("eTrailSpawnType", 2)) == BY_WAY:
		each = _way / segments
		first = each - (_gone - float(_pieces[0].metre) if not _pieces.is_empty() else each)
		if went > 0.0 and went >= first:
			steps = mini(segments, 1 + int((went - first) / each))
		for i in steps:
			var part := clampf((first + each * i) / went, 0.0, 1.0)
			_put(_between(_head, now, part), _age - dt * (1.0 - part), _gone + went * part)
	else:
		each = _lasts / segments
		first = each - _since
		if dt > 0.0 and dt >= first:
			steps = mini(segments, 1 + int((dt - first) / each))
		for i in steps:
			var part := clampf((first + each * i) / dt, 0.0, 1.0)
			_put(_between(_head, now, part), _age - dt * (1.0 - part), _gone + went * part)
		_since = fmod(_since + dt, each) if steps > 0 else _since + dt
	_gone += went
	_head = now


func _put(places: Array, born: float, metre := -1.0) -> void:
	_pieces.push_front({"pts": _points(places), "axes": (places[0] as Transform3D).basis.orthonormalized(), "born": born, "metre": metre if metre >= 0.0 else _gone})


static func _between(a: Array, b: Array, u: float) -> Array:
	var out := []
	for k in a.size():
		out.append((a[k] as Transform3D).interpolate_with(b[k], u))
	return out


static func _mid(places: Array) -> Vector3:
	var sum := Vector3.ZERO
	for p in places:
		sum += (p as Transform3D).origin
	return sum / places.size()


# The places of a source: all its hardpoints for a spanned ribbon, else their middle; on the ground for one laid there.
func _points(places: Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	if int(_d.rec.get("nTrailType", 2)) == SPAN:
		for p in places:
			out.append((p as Transform3D).origin)
	else:
		out.append(_mid(places))
	if int(_d.rec.get("dwTrailDefFlags", 0)) & ON_GROUND:
		for k in out.size():
			out[k].z = (float(_floor.call(out[k])) if _floor.is_valid() else out[k].z) + LIFT
	return out


func _draw_it() -> void:
	var line := []                       # [places, metre, part, axes]
	if not _head.is_empty():
		line.append([_points(_head), _gone, 0.0, (_head[0] as Transform3D).basis.orthonormalized()])
	for p in _pieces:
		var u := _part(p)
		if u > 1.0 and not line.is_empty():      # it ends between this one and the last
			var before: Array = line[-1]
			var cut := clampf((1.0 - float(before[2])) / maxf(1e-6, u - float(before[2])), 0.0, 1.0)
			var pts := PackedVector3Array()
			for k in p.pts.size():
				pts.append((before[0][k] as Vector3).lerp(p.pts[k], cut))
			line.append([pts, lerpf(before[1], p.metre, cut), 1.0, p.axes])
			break
		if u > 1.0:
			break
		line.append([p.pts, p.metre, u, p.axes])
	line = _with_keys(line)
	var eye_at := eye()
	var kind := int(_d.rec.get("nTrailType", 2))
	var ground := int(_d.rec.get("dwTrailDefFlags", 0)) & ON_GROUND != 0
	var axis: Vector3 = [Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)][clampi(int(_d.rec.get("eNormalAxis", 2)), 0, 2)]
	var paint: Color = _over_time("pathColorOverTime", Color.WHITE)
	var alpha := clampf(_over_time("pathAlpha"), 0.0, 1.0)
	if _going >= 0.0:
		alpha *= clampf(1.0 - _going / maxf(0.001, float(_d.rec.get("flOutroDuration", 0.0))), 0.0, 1.0)
	var alpha2: float = _over_time("pathAlpha2OverTime")
	var glow: float = _over_time("pathColorIntensityOverTime")
	var size: float = _over_time("pathScaleOverTime")
	var swing: float = _over_time("pathSineMultiplierOverTime")
	var repeats := float(_d.rec.get("fTextureRepeatCount", 1.0))
	var rows := []
	var second := []
	var side := Vector3(1, 0, 0)
	var up := Vector3(0, 0, 1)
	for i in line.size():
		var u: float = line[i][2]
		var pts: PackedVector3Array = line[i][0]
		var p: Vector3 = pts[0]
		var along: Vector3 = line[mini(i + 1, line.size() - 1)][0][0] - line[maxi(i - 1, 0)][0][0]
		var wave := 1.0
		if _sine[1] != 0.0 or _sine[0] != 1.0:
			var m: float = swing * float(Curves.at(_c.pathSineMultiplierOverLength, u))
			wave = lerpf(1.0, _sine[0] + _sine[1] * (0.5 + 0.5 * sin(TAU * (_sine[2] * u + _sine[3] * _age))), m)
		var by: float = size * float(Curves.at(_c.pathScaleOverLength, u)) * wave
		var half := maxf(0.0, _width * by * 0.5)
		var c: Color = paint * (Curves.at(_c.pathColorOverLength, u, Color.WHITE) as Color)
		c.a = clampf(alpha * clampf(Curves.at(_c.pathAlphaOverLength, u), 0.0, 1.0), 0.0, 1.0)
		var row := {"color": c, "glow": glow * float(Curves.at(_c.pathColorIntensityOverLength, u)), "left": alpha2 * float(Curves.at(_c.pathAlpha2OverLength, u)),
			"v": u * repeats, "metre": line[i][1], "bend": float(Curves.at(_c.pathDistortionFactorOverLength, u))}
		if pts.size() > 1:
			row["pts"] = _spanned(pts, by, half)
		else:
			var normal: Vector3 = Vector3(0, 0, 1) if ground else (line[i][3] as Basis) * axis if kind != 2 else eye_at - p
			var got: Array = ring(p, along, half, maxi(3, int(_d.rec.get("nCircleSegmentCount", 6))), side) if kind == TUBE else flat(p, along, normal, half, side)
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


# The strip with a row more wherever a curve over the length has a key.
func _with_keys(line: Array) -> Array:
	var keys := keys_between(_c, OVER_LENGTH)
	keys.sort()
	var out := []
	var k := 0
	for i in line.size():
		while k < keys.size() and keys[k] < float(line[i][2]):
			if i > 0 and keys[k] > float(line[i - 1][2]):
				var a: Array = line[i - 1]
				var part: float = (keys[k] - float(a[2])) / (float(line[i][2]) - float(a[2]))
				var pts := PackedVector3Array()
				for n in a[0].size():
					pts.append((a[0][n] as Vector3).lerp(line[i][0][n], part))
				out.append([pts, lerpf(a[1], line[i][1], part), keys[k], a[3]])
			k += 1
		out.append(line[i])
	return out


# A ribbon between hardpoints: their span times the scale, wider by flBaseWidth.
static func _spanned(pts: PackedVector3Array, by: float, half: float) -> PackedVector3Array:
	var mid := (pts[0] + pts[-1]) * 0.5
	var way := (pts[-1] - pts[0]).normalized()
	var out := PackedVector3Array()
	for k in pts.size():
		out.append(mid + (pts[k] - mid) * by + way * half * (-1.0 if k == 0 else 1.0 if k == pts.size() - 1 else 0.0))
	return out
