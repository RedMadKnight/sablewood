# The play camera by ObserverDefinition (group 26, 166 records read whole): which one is in force, and the way from one to the next.
# docs/14_effects.md E10.
# From the game:
#   wvCameraOffsetVector times flCameraOffsetScalar: where the camera stands from what it looks at; wvLookAtOffsetVector: what it looks
#       at, from the hero's place; aFOV, flZFar; flFogStartScalar (0.78 to 2, grows with how far off it stands): times the weather's
#       pathFogStart; flFogExponentScalar: times its pathFogExponent.
#   Who names one: MarkerObserverVolumeData.snoObserver (70 volumes: eObserverVolumeShape, vecScale, snoActivationCondition),
#       LevelAreaDefinition.snoObserverOverride (10), TriggerEventCameraTransitionToObserver.snoObserver (talks, films, powers; none: the play
#       camera again) with tDuration and eBlendEasing, a monster's snoBossObserver (boss_camera.gd).
# HYPOTHESIS:
#   unk_c9a32ec and unk_3ac51ed (-1 in 130) are the seconds in and out of one that has its own, else unk_f4da6b2 and unk_483b79 (1.2 and
#       1.5 in 155): only those of volumes and areas differ ("Hell_Gate_Observer" 3 and 4, a boss's death 0.01 and 7);
#   eObserverVolumeShape 1 is a ball of its first size ([13, 1, 1] occurs), 0 a box of half sizes, as other volumes;
#   flFollowMaxLag (0.66 m, in two 0) and flFollowSpeed (1, in those two 5): the camera stays so far behind a running hero at the most,
#       and makes up that share of the way each second;
#   eBlendEasing: by threes in, out, in and out (a ship's swaying begins with 20, goes to and fro by 21 and ends with 19).
# OURS: which goes before which (RANK), the shape of the easings, that the smallest volume counts.
# NOT PLAYED: the volumes of 11 baked marker sets (area_sound.gd), the observers 77 powers of bosses hold with no field that says when, the
#   three views' (ptPOICameraInstanceData).
# NOT READ: snoObserverMount (nobody rides in play), flFocalPlane, flFStop (none in 157) and the blur they make, the ear's place
#   (wvListenerOffsetVector, 1 m), flMaximumCameraOffsetScalar (the wheel is free here), fOrthographic (four of the makers' tools), the
#   velocity camera (one record), flHeight and other fields with one value in all.
extends RefCounted

enum RANK { AREA, VOLUME, EVENT, TALK }

const Records = preload("res://viewer/records.gd")
const Rules = preload("res://viewer/rules.gd")
const QuestConditions = preload("res://viewer/quest_conditions.gd")

static var shown = null      # the hero's (hero.gd): whom an effect group's event speaks to

var own := {}                # the play camera's own
var held := 0.0              # 0: the play camera's own is shown, 1: another
var _claims := {}            # key -> {o, rank, order, easing}
var _order := 0
var _on := ""                # the claim in force
var _now := {}
var _from := {}
var _from_held := 0.0
var _since := 0
var _long := 0.0
var _easing := 0


## What is used of an ObserverDefinition; {} when it is none.
static func of(rec, id := 0) -> Dictionary:
	if not (rec is Dictionary) or not (rec.get("wvCameraOffsetVector") is Array) or (rec.wvCameraOffsetVector as Array).size() != 3:
		return {}
	var v: Array = rec.wvCameraOffsetVector
	var at := Vector3(v[0], v[1], v[2]) * float(rec.get("flCameraOffsetScalar", 1.0))
	if at.length() < 0.01:
		return {}
	var l: Array = rec.get("wvLookAtOffsetVector", [0, 0, 0])
	var into := float(rec.get("unk_c9a32ec", -1.0))
	var back := float(rec.get("unk_3ac51ed", -1.0))
	return {"id": id, "length": at.length(), "turn": atan2(at.y, at.x), "rise": asin(clampf(at.z / at.length(), -1.0, 1.0)), "look": Vector3(l[0], l[1], l[2]),
		"fov": float(rec.get("aFOV", 0.610865)), "far": float(rec.get("flZFar", 200.0)),
		"fog_start": float(rec.get("flFogStartScalar", 1.0)), "fog_exponent": float(rec.get("flFogExponentScalar", 1.0)),
		"ear": Vector3(rec.wvListenerOffsetVector[0], rec.wvListenerOffsetVector[1], rec.wvListenerOffsetVector[2]) if int(rec.get("fOverrideListenerOffsetVector", 0)) != 0 and rec.get("wvListenerOffsetVector") is Array and rec.wvListenerOffsetVector.size() == 3 else Vector3.ZERO,
		"lag": float(rec.get("flFollowMaxLag", 0.0)), "follow": float(rec.get("flFollowSpeed", 1.0)),
		"in": into if into >= 0.0 else float(rec.get("unk_f4da6b2", 1.2)), "out": back if back >= 0.0 else float(rec.get("unk_483b79", 1.5))}


## Where the sounds of the world are heard from, as an offset from the hero: wvListenerOffsetVector where fOverrideListenerOffsetVector is set (20
## records; (1, 1, 0) of the play camera: a little towards it). HYPOTHESIS: in metres, along the world's axes.
static func ear() -> Vector3:
	if shown == null or not Rules.flag("sound.camera_ear", true):
		return Vector3.ZERO
	var e = (shown._now if not shown._now.is_empty() else shown.own).get("ear")
	return e if e is Vector3 else Vector3.ZERO


static func read(st, id: int) -> Dictionary:
	return of(Records.of(st, id), id) if id > 0 else {}


## Where the camera of `o` stands and looks, in the game's space, when he stands at `p`.
static func pose(o: Dictionary, p: Vector3) -> Transform3D:
	var off := Vector3(cos(o.rise) * cos(o.turn), cos(o.rise) * sin(o.turn), sin(o.rise))
	var right := (-off).cross(Vector3(0, 0, 1)).normalized()
	return Transform3D(Basis(right, off.cross(right), off), p + (o.look as Vector3) + off * float(o.length))


## eBlendEasing at `t` (0 to 1).
static func eased(easing: int, t: float) -> float:
	if easing <= 0:
		return t
	match easing % 3:
		1: return t * t
		2: return 1.0 - (1.0 - t) * (1.0 - t)
	return smoothstep(0.0, 1.0, t)


const SMOOTH := 3      # in and out

static var _read := {}       # observer -> of(); level area -> its override (0: none)
static var _lock := Mutex.new()


## The worker: an observer and the condition of its volume are read, for known() and at().
static func know(st, id: int, condition := 0) -> void:
	QuestConditions.know(st, condition)
	if id > 0 and known(id).is_empty():
		var o := of(Records.of(st, id), id)
		_lock.lock()
		_read[id] = o
		_lock.unlock()


static func known(id: int) -> Dictionary:
	_lock.lock()
	var o = _read.get(id)
	_lock.unlock()
	return o if o is Dictionary else {}


## The worker: LevelAreaDefinition.snoObserverOverride of an area, whose record is `rec`.
static func know_area(st, area: int, rec: Dictionary) -> void:
	var id := QuestConditions._sno(rec.get("snoObserverOverride"))
	know(st, id)
	_lock.lock()
	_read[area] = maxi(id, 0)
	_lock.unlock()


## The first override among the areas the hero stands in: an observer, 0 for none, -1 when an area is not read.
static func of_areas(areas: Array) -> int:
	var out := 0
	_lock.lock()
	for a in areas:
		var id = _read.get(int(a), -1)
		if int(id) > 0:
			out = int(id)
			break
		if int(id) < 0:
			out = -1
	_lock.unlock()
	return out


## Another play camera (a world entered): nothing of the last is owed any more.
func start(o: Dictionary) -> void:
	own = o
	_claims.clear()
	_on = ""
	_now = o.duplicate()
	_from = {}
	held = 0.0
	_long = 0.0


## `o` is asked for under the name `key`. `seconds` < 0: its own.
func claim(key: String, o: Dictionary, rank: int, seconds := -1.0, easing := SMOOTH) -> void:
	if o.is_empty() or own.is_empty():
		return
	if _claims.has(key) and int(_claims[key].o.id) == int(o.id) and is_equal_approx(float(_claims[key].o.length), float(o.length)):
		return
	step()
	_order += 1
	_claims[key] = {"o": o, "rank": rank, "order": _order}
	_pick(key, seconds if seconds >= 0.0 else float(o["in"]), easing)


func let_go(key: String, seconds := -1.0, easing := SMOOTH) -> void:
	if not _claims.has(key):
		return
	step()
	var was: Dictionary = _claims[key].o
	_claims.erase(key)
	_pick(key, seconds if seconds >= 0.0 else float(was["out"]), easing)


func claims(key: String) -> bool:
	return _claims.has(key)


func _pick(changed: String, seconds: float, easing: int) -> void:
	var best := ""
	for k in _claims:
		if best == "" or [int(_claims[k].rank), int(_claims[k].order)] > [int(_claims[best].rank), int(_claims[best].order)]:
			best = k
	if best == _on and best != changed:
		return
	_on = best
	_from = _now.duplicate()
	_from_held = held
	_since = Time.get_ticks_msec()
	_long = seconds
	_easing = easing


## How far off the camera of the place stands (the area's or the play camera's own): what a boss's distance is told against.
func place_length() -> float:
	return float(_claims.area.o.length) if _claims.has("area") else float(own.get("length", 0.0))


## The present camera: {length, turn, rise, look, fov, far, fog_start, fog_exponent, lag, follow}.
func step() -> Dictionary:
	if own.is_empty():
		return {}
	var goal: Dictionary = _claims[_on].o if _claims.has(_on) else own
	if _from.is_empty():
		if int(_now.get("id", -1)) != int(goal.id) or float(_now.length) != float(goal.length):
			_now = goal.duplicate()
		return _now
	var t := clampf((Time.get_ticks_msec() - _since) * 0.001 / _long, 0.0, 1.0) if _long > 0.0 else 1.0
	var by := eased(_easing, t)
	for k in ["length", "rise", "fov", "fog_start", "fog_exponent", "lag", "follow"]:
		_now[k] = lerpf(_from[k], goal[k], by)
	_now.turn = lerp_angle(_from.turn, goal.turn, by)
	_now.look = (_from.look as Vector3).lerp(goal.look, by)
	_now.far = maxf(_from.far, goal.far) if t < 1.0 else float(goal.far)
	held = lerpf(_from_held, 1.0 if _claims.has(_on) and int(_claims[_on].rank) > RANK.AREA else 0.0, by)
	if t >= 1.0:
		_from = {}
		_now = goal.duplicate()
	return _now


## Whether `p` lies in the volume `v` {inv, half, shape}.
static func inside(v: Dictionary, p: Vector3) -> bool:
	var l: Vector3 = (v.inv as Transform3D) * p
	var h: Vector3 = (v.half as Vector3).abs()
	return l.length() <= h.x if int(v.shape) == 1 else absf(l.x) <= h.x and absf(l.y) <= h.y and absf(l.z) <= h.z


## The observer of the smallest volume `p` lies in, 0 for none. `layer`: (a condition its marker sets stand under) -> bool; `active`: (its own) -> true,
## false or null, where nobody can tell: OURS, it is not in force then.
static func at(volumes: Array, p: Vector3, layer: Callable, active: Callable) -> int:
	var best := 0
	var least := INF
	for v in volumes:
		if float(v.size) >= least or not inside(v, p):
			continue
		if (v.layers_if as Array).any(func(c): return not bool(layer.call(c))) or int(v.active_if) > 0 and active.call(int(v.active_if)) != true:
			continue
		best = int(v.observer)
		least = float(v.size)
	return best


## TriggerEventCameraTransitionToObserver of an effect group, for more_effects.gd: {} for another event.
static func of_event(ev: Dictionary) -> Dictionary:
	if String(ev.get("__type", "")) != "TriggerEventCameraTransitionToObserver":
		return {}
	var o = ev.get("snoObserver")
	return {"kind": "camera", "id": int(o.sno) if o is Dictionary and o.get("sno") != null else 0, "seconds": float(ev.get("tDuration", 0.0)),
		"easing": int(ev.get("eBlendEasing", 0))}


## Such an event begun: the camera goes there, or back; whoever let it begin lets it go.
static func begin(parent: Node, m: Dictionary, o: Dictionary) -> Node:
	if shown == null:
		return null
	if int(m.id) <= 0:
		shown.let_go("event", float(m.seconds), int(m.easing))
		return null
	shown.claim("event", o, RANK.EVENT, float(m.seconds), int(m.easing))
	var n := Claim.new()
	n.of = shown
	n.id = int(m.id)
	parent.add_child(n)
	return n


class Claim extends Node:
	var of = null
	var id := 0
	func let_go() -> void:
		queue_free()
	func _exit_tree() -> void:
		if of != null and of._claims.has("event") and int(of._claims.event.o.id) == id:
			of.let_go("event")
