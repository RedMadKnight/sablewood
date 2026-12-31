# The camera's shakes (group 38, 210 records) and the pad's rumble (group 68, 9 records); docs/14_effects.md E5.
# From the game:
#   TriggerEventSpawnObject and ..AddObject whose snoname is of these groups (906 and 340 shakes, 66 rumbles): where, vecScalar, tDuration;
#   ShakeDefinition: tSystemDuration, tOutroDuration; pathMinRange, pathMaxRange (m: whole within the first, nothing past the second);
#       pathCameraPositionAmplitude (m, three axes; the third alone in 130) and pathCameraPositionFrequency (a second) over the time;
#       dwShakeFlags 1: it goes on until let go (the 9 or so with it are named "persistent", "loop"); 2: its axes are the effect's own (all
#       9 with it are contacts and impacts, six of them named "directional");
#   VibrationDefinition: tSystemDuration, tOutroDuration, wdMinRange, wdMaxRange, flPriority; dwFlags 1: it goes on ("continuous").
# HYPOTHESIS:
#   the axes are the world's, the third up; each axis swings as a sine, its waves added up as its frequency changes;
#   vecScalar: the first a factor of the strength, the second of the ranges;
#   the distance is the hero's, not the camera's (many have 3 m, the camera is never so near);
#   unk_d131223 and unk_7bb3b91 (0 to 1 over the time) are the pad's two motors, the strong one and the weak one; of several rumbles the
#       one with the highest flPriority is felt.
# OURS: effects.shake and effects.rumble (factors, 0: off), effects.pad_seconds (how long one word to the pad lasts). In a film
#   (`film`) the distance is the camera's, and what names no place there (44 of 49) is felt whole. The camera's own offsets (Camera3D.h_offset, v_offset) are moved, so whoever
#   places the camera need not know; what goes straight at the picture is lost with that. Where nobody tells where the hero is, he is
#   taken to stand where the middle of the picture meets the height of the effect.
# NOT READ: VibrationDefinition.unk_b7a52c1 (1 in all), its dwFlags bit 2 (4 of 9).
extends Node

const Rules = preload("res://viewer/rules.gd")
const Curves = preload("res://viewer/effect_curves.gd")
const SHAKE := 38
const RUMBLE := 68
const GOES_ON := 1
const OWN_AXES := 2

static var hero_at := Callable()         # () -> the hero's place in the world (global), when somebody tells it
static var film := false                  # a cutscene plays (igc_player.gd)
static var _living: Array = []

var _d := {}
var _c := {}
var _places := Callable()
var _strong := 1.0
var _far := 1.0
var _seconds: float
var _until := INF
var _age := 0.0
var _going := -1.0
var _waves := Vector3.ZERO
var _at := Transform3D.IDENTITY
var now := Vector3.ZERO                  # the shake's present offset, m, global axes
var motors := Vector2.ZERO               # the rumble's


static func read(st, sno: int) -> Dictionary:
	return from_record(Curves.record(st, sno), sno)


static func from_record(rec: Dictionary, sno: int) -> Dictionary:
	var type := String(rec.get("__type", ""))
	if not (type in ["ShakeDefinition", "VibrationDefinition"]):
		return {}
	var curves := {}
	for k in ["pathMinRange", "pathMaxRange", "pathCameraPositionAmplitude", "pathCameraPositionFrequency", "unk_d131223", "unk_7bb3b91"]:
		curves[k] = Curves.of(rec, k)
	return {"id": sno, "rec": rec, "curves": curves, "shake": type == "ShakeDefinition"}


## One of `d` (read) begun under `parent`. `e`: {strong, far, seconds}; `places`: () -> [Transform3D] in its parent's frame.
static func begin(parent: Node, d: Dictionary, e: Dictionary, places: Callable) -> Node:
	if d.is_empty() or parent == null or Rules.num("effects.shake" if d.shake else "effects.rumble", 1.0) <= 0.0:
		return null
	var s = load("res://viewer/shakes.gd").new()
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	s._d = d if not e.get("everywhere", false) else d.merged({"everywhere": true})
	s._c = Curves.drawn(d.curves, rng)
	s._places = places
	s._strong = float(e.get("strong", 1.0))
	s._far = float(e.get("far", 1.0))
	s._seconds = maxf(0.01, float(d.rec.get("tSystemDuration", 1.0)))
	s._until = float(e.get("seconds", 0.0)) if float(e.get("seconds", 0.0)) > 0.0 else INF
	if not s._goes_on():
		s._until = minf(s._until, s._seconds)
	s.name = "shake%d" % int(d.id)
	parent.add_child(s)
	_living.append(s)
	return s


func _goes_on() -> bool:
	return int(_d.rec.get("dwShakeFlags" if _d.shake else "dwFlags", 0)) & GOES_ON != 0


## It goes out within its tOutroDuration.
func let_go() -> void:
	if _going < 0.0:
		_going = 0.0


func _process(dt: float) -> void:
	step(dt)
	if _living.is_empty() or is_same(_living[0], self):      # (one of them speaks for all)
		felt(get_viewport().get_camera_3d())


func _exit_tree() -> void:
	_living.erase(self)
	if _living.is_empty() and get_viewport() != null:
		felt(get_viewport().get_camera_3d())


func step(dt: float) -> void:
	_age += dt
	var left := 1.0
	if _going >= 0.0:
		_going += dt
		left = 1.0 - _going / maxf(0.001, float(_d.rec.get("tOutroDuration", 0.0)))
	elif _age >= _until:
		let_go()
	if left <= 0.0:
		now = Vector3.ZERO
		motors = Vector2.ZERO
		queue_free()
		return
	var got: Array = _places.call() if _places.is_valid() else []
	if not got.is_empty():
		_at = (get_parent() as Node3D).global_transform * (got[0] as Transform3D) if get_parent() is Node3D and get_parent().is_inside_tree() else got[0]
	var by := left * _strong * share(_hero().distance_to(_at.origin))
	if _d.shake:
		_waves += (_time("pathCameraPositionFrequency", Vector3.ZERO) as Vector3) * dt
		var most: Vector3 = _time("pathCameraPositionAmplitude", Vector3.ZERO)
		var off := Vector3(most.x * sin(TAU * _waves.x), most.y * sin(TAU * _waves.y), most.z * sin(TAU * _waves.z)) * by * Rules.num("effects.shake", 1.0)
		now = _axes() * off
	else:
		motors = Vector2(clampf(_time("unk_d131223", 0.0), 0.0, 1.0), clampf(_time("unk_7bb3b91", 0.0), 0.0, 1.0)) * by * Rules.num("effects.rumble", 1.0)


func _time(curve: String, without = 1.0):
	return Curves.now(_c[curve], _age, _seconds, _goes_on(), without)


# The game's axes in the world drawn here (its parent's frame has the game's), or the effect's own.
func _axes() -> Basis:
	if int(_d.rec.get("dwShakeFlags", 0)) & OWN_AXES:
		return _at.basis.orthonormalized()
	return (get_parent() as Node3D).global_basis.orthonormalized() if get_parent() is Node3D and get_parent().is_inside_tree() else Basis.IDENTITY


## How much of it is felt so many metres off.
func share(off: float) -> float:
	var least: float = (float(_time("pathMinRange")) if _d.shake else float(_d.rec.get("wdMinRange", 0.0))) * _far
	var most: float = (float(_time("pathMaxRange")) if _d.shake else float(_d.rec.get("wdMaxRange", 0.0))) * _far
	if off <= least:
		return 1.0
	return 1.0 - (off - least) / (most - least) if off < most else 0.0


func _hero() -> Vector3:
	if film:
		var eye := get_viewport().get_camera_3d() if is_inside_tree() else null
		return eye.global_position if eye != null and not _d.get("everywhere", false) else _at.origin
	if hero_at.is_valid():
		return hero_at.call()
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		return _at.origin
	var up := (get_parent() as Node3D).global_basis.z.normalized() if get_parent() is Node3D else Vector3.UP
	var hit = Plane(up, _at.origin).intersects_ray(cam.global_position, -cam.global_basis.z)
	return hit if hit is Vector3 else cam.global_position


## All shakes together on the camera, the strongest claim on the pad.
static func felt(cam: Camera3D) -> void:
	var off := Vector3.ZERO
	var rumble = null
	var some := false
	for s in _living:
		if not is_instance_valid(s):
			continue
		if s._d.shake:
			off += s.now
		else:
			some = true
			if s.motors != Vector2.ZERO and (rumble == null or float(s._d.rec.get("flPriority", 0.0)) > float(rumble._d.rec.get("flPriority", 0.0))):
				rumble = s
	if cam != null:
		cam.h_offset = off.dot(cam.global_basis.x)
		cam.v_offset = off.dot(cam.global_basis.y)
	if some:
		for pad in Input.get_connected_joypads():
			if rumble != null:
				Input.start_joy_vibration(pad, rumble.motors.y, rumble.motors.x, Rules.num("effects.pad_seconds", 0.1))
			else:
				Input.stop_joy_vibration(pad)
