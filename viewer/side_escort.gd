extends RefCounted
# QD4t (docs/11). A thing that goes a way of its own for a small quest, and the hero with it: the flame of Rathma's essence
# (2401328 phases 82, 186 and 222; the small quests 2418308, 2408281, 2418306). The phase goes on by event 9, an actor no marker
# places (QST_Skov_RathmasArchive_MovingLight) passing a named node ("END") of the spline linked to the quest's own marker;
# beside it stand events 52 about that same actor, each at a trigger that is linked to spawners.
# OURS, for the game's server does it: it is put down at the way's beginning as the phase begins, goes quests.escort_pace m/s
# while the hero is within the quest's flParticipationRadius of it, waits while he is not, and a trigger it passes has the
# spawners linked to it put out their first lot.

const PathWalk = preload("res://viewer/path_walk.gd")
const TriggerShape = preload("res://viewer/trigger_shape.gd")
const Rules = preload("res://viewer/rules.gd")
const PASSES := 9
const COMES_TO := 52
const MSG_MADE := 1000


## What it wears from the moment it is made, by its own record's message 1000 (the light's model is a bare point, and these are
## all there is to be seen of it): names for state_looks.gd, each at the hardpoint the event names.
static func shows_of(st, who: int) -> Dictionary:
	var rec = JSON.parse_string(st.record_json(who))
	var out := {}
	for m in (rec.get("ptMsgTriggeredEvents", []) if rec is Dictionary else []):
		for ev in (m.get("ptTriggerEvent", []) if int(m.get("dwMsgKey", -1)) == MSG_MADE else []):
			if String(ev.get("__type", "")) != "TriggerEventAddEffectGroup" or _sno(ev.get("snoEffectGroup")) <= 0:
				continue
			var at_point := 0
			if int(ev.get("fOverrideHardpoint", 0)) != 0 and ev.get("tHardpointLinks") is Array and not (ev.tHardpointLinks as Array).is_empty():
				at_point = int(ev.tHardpointLinks[0].get("tInfo", {}).get("dwHash", 0))
			out["fx%d@%d" % [_sno(ev.snoEffectGroup), at_point]] = true
	return out

var side = null               # the small quest (side_quests.gd Side)
var uid := -1                 # its phase
var ends: Dictionary = {}     # the callback the way's end has
var actor := -1
var names := []
var to_pass := {}             # trigger's marker -> {cb, spawners: [marker ids]}
var points := PackedVector3Array()
var next := 1
var at := Vector3.ZERO
var near := 12.0
var set_id := -1
var place := Transform3D.IDENTITY      # where the quest's marker set stands
var thing = null              # the actor's entry once it is put down
var goes := false


static func _filters(cb: Dictionary) -> Array:
	var out := []
	for f in cb.get("tScriptMessageMap", {}).get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			if pf is Dictionary:
				out.append(pf)
	return out


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else int(v) if v is float or v is int else -1


## What phase `phase` asks of such a thing: {cb, actor, names, passes: {marker key: callback}}; {} when nothing.
static func asked(phase: Dictionary) -> Dictionary:
	for cs in phase.get("arCallbackSets", []):
		if (cs.get("ptLink", []) as Array).is_empty():
			continue
		for cb in cs.get("arCallbacks", []):
			if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) != PASSES:
				continue
			var who := -1
			var to := []
			for pf in _filters(cb):
				if pf.has("snoActor"):
					who = _sno(pf.snoActor)
				if String(pf.get("szString", "")) != "":
					to.append(String(pf.szString))
			if who <= 0 or to.is_empty():
				continue
			var passes := {}
			for o in phase.get("arCallbackSets", []):
				for c in o.get("arCallbacks", []):
					var fs := _filters(c)
					if int(c.get("tScriptMessageMap", {}).get("eEventType", -1)) != COMES_TO or not fs.any(func(pf): return _sno(pf.get("snoActor")) == who):
						continue
					for pf in fs:
						var h = pf.get("tMarkerHandle")
						if h is Dictionary:
							passes["%d:%d" % [_sno(h.get("snoMarkerSet")), int(h.get("nID", -1))]] = c
			return {"cb": cb, "actor": who, "names": to, "passes": passes}
	return {}


## The spawners linked to marker `id` of the set's record.
static func linked(record, id: int) -> Array:
	for m in (record.get("tMarkerSet", []) if record is Dictionary else []):
		if m is Dictionary and int(m.get("nID", -1)) == id:
			return m.get("ptMarkerLinks", []).map(func(l): return int(l.get("nMarkerID", -1)))
	return []


## Where a set stands whose markers `a` and `b` (in its own space) are in the world at `to_a` and `to_b`: turned about the upright.
static func stands(a: Vector3, b: Vector3, to_a: Vector3, to_b: Vector3) -> Transform3D:
	var turn := Vector2(b.x - a.x, b.y - a.y).angle_to(Vector2(to_b.x - to_a.x, to_b.y - to_a.y))
	var basis := Basis(Vector3.BACK, turn)
	return Transform3D(basis, to_a - basis * a)


# Worker: all the records tell of it.
static func read(st, own: String, want: Dictionary, known: Dictionary) -> Dictionary:
	var ms := int(own.get_slice(":", 0))
	var id := int(own.get_slice(":", 1))
	var rec = JSON.parse_string(st.record_json(ms))
	var legs: Array = PathWalk.legs(rec, id, want.names)
	if legs.is_empty():
		return {}
	var mine := Vector3.ZERO
	var far := []      # [distance, place in the set, place in the world]
	for m in rec.get("tMarkerSet", []):
		if int(m.get("nID", -1)) == id:
			mine = PathWalk._v(m.transform.get("wp"))
	for m in rec.get("tMarkerSet", []):
		var k := "%d:%d" % [ms, int(m.get("nID", -1))]
		if known.has(k) and k != own:
			var p: Vector3 = PathWalk._v(m.transform.get("wp"))
			var d := Vector2(p.x - mine.x, p.y - mine.y).length()
			if far.is_empty() or d > far[0]:
				far = [d, p, known[k]]
	if far.is_empty() or far[0] < 1.0:
		return {}
	var spawners := {}
	for k in want.passes:
		if int(String(k).get_slice(":", 0)) == ms:
			spawners[k] = linked(rec, int(String(k).get_slice(":", 1)))
	var way := PackedVector3Array()
	for l in legs:
		way.append_array(l.points)
	return {"way": way, "place": stands(mine, far[1], known[own], far[2]), "spawners": spawners, "set": ms}


func begin(got: Dictionary, want: Dictionary) -> void:
	ends = want.cb
	actor = int(want.actor)
	names = want.names
	set_id = int(got.set)
	place = got.place
	for p in got.way:
		points.append(place * (p as Vector3))
	at = points[0]
	for k in want.passes:
		to_pass[k] = {"cb": want.passes[k], "spawners": got.spawners.get(k, [])}
	goes = true


# Along the way by `far` m; true once the end is had.
func forward(far: float) -> bool:
	while next < points.size():
		var left := at.distance_to(points[next])
		if left > far:
			at = at.move_toward(points[next], far)
			return false
		far -= left
		at = points[next]
		next += 1
	return true


## A frame. Returns what came about: {passed: [marker keys], end: bool}.
func tick(dt: float, hero_at: Vector3, markers: Dictionary) -> Dictionary:
	var out := {"passed": [], "end": false}
	if not goes:
		return out
	var flat := Vector2(hero_at.x - at.x, hero_at.y - at.y).length()
	if flat <= near:
		out.end = forward(Rules.num("quests.escort_pace", 3.0) * dt)
	if thing is Dictionary and is_instance_valid(thing.get("node")):
		(thing.node as Node3D).position = at
	for k in to_pass.keys():
		if markers.has(k) and TriggerShape.holds(markers[k], at, 4.0):
			out.passed.append(k)
	if out.end:
		goes = false
	return out
