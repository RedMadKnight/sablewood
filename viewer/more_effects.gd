# The events of an effect group that are neither particles nor sounds, for whoever plays such groups (state_looks.gd, missiles,
# cutscenes): one call to know an event, one to read what it names, one to begin it.
#
#   var m := MoreEffects.of_event(ev)                  what the event asks for; {} when it is none of these kinds
#   (of the Add- and SpawnObject events only those of a shake, a rumble or a force are; one of them that was spawned stays where it began)
#   var d := MoreEffects.read(st, m)                   its record (the worker); {} when it cannot be played
#   var node = MoreEffects.begin(parent, d, m, place)  begun; it goes by itself, or out by node.let_go()
#
# `place`: (hash of a hardpoint) -> Transform3D in `parent`'s frame, or null once the body is gone; hash 0: the body itself.
# `target`: the same for the body the effect goes to (a rope's other end); left out: the rope stays on the one body.
# `find`: ({hash, type, actor, locator}) -> Transform3D or null: a rope's end at an object or a locator of a cutscene.
# A weapon's own hardpoints (hp_bladebase, hp_bladetip ...): whoever puts one into a hand marks the node it hangs on with WEAPON_POINTS,
# {hash: its place in the weapon's model}; `weapon_place` finds it. A trail between several hardpoints is drawn only when all are there;
# anything else whose hardpoint the body has not stands at the body, but for a blade's (BLADE): from the feet it would be nonsense.
# What a rope brings with it: d.along, events as an effect group's; their hardpoints are the rope's: node.parts_of(hash).
extends RefCounted

const Curves = preload("res://viewer/effect_curves.gd")
const Trails = preload("res://viewer/trails.gd")
const Ropes = preload("res://viewer/ropes.gd")
const Shakes = preload("res://viewer/shakes.gd")
const Forces = preload("res://viewer/forces.gd")
const Observers = preload("res://viewer/observers.gd")
const BodyEvents = preload("res://viewer/body_events.gd")
const Lights = preload("res://viewer/effect_lights.gd")
const Cloth = preload("res://viewer/cloth_modifier.gd")
const WEAPON_POINTS := "weapon_points"
const BLADE := [439492682, 1909880016, 13337820]      # hp_bladebase, hp_bladecenter, hp_bladetip
const OBJECTS := {38: "shake", 68: "rumble", 17: "force"}      # the groups an Add- or SpawnObject may name that are played here


static func of_event(ev: Dictionary) -> Dictionary:
	match String(ev.get("__type", "")):
		"TriggerEventAddTrail":
			var e := Trails.of_event(ev)
			return {} if e.is_empty() else e.merged({"kind": "trail", "id": e.trail})
		"TriggerEventAddRope":
			var e := Ropes.of_event(ev)
			return {} if e.is_empty() else e.merged({"kind": "rope", "id": e.rope})
		"TriggerEventAddObject", "TriggerEventSpawnObject":
			var lit := Lights.of_event(ev)
			if not lit.is_empty():
				return _object(ev).merged(lit, true).merged({"kind": "light"})
			var what = ev.get("snoname")
			if what is Dictionary and OBJECTS.has(int(what.get("group", 0) if what.get("group") != null else 0)) and Curves.sno(what) > 0:
				return _object(ev).merged({"kind": OBJECTS[int(what.group)], "id": Curves.sno(what)})
		"TriggerEventCameraTransitionToObserver":
			return Observers.of_event(ev)
	return BodyEvents.of_event(ev)


# What all such objects have of their event.
static func _object(ev: Dictionary) -> Dictionary:
	var by := Curves.pair({"s": ev.get("vecScalar")}, "s", 1.0)
	var links = ev.get("tHardpointLinks")
	var info = links[0].get("tInfo") if links is Array and not (links as Array).is_empty() and links[0] is Dictionary else null
	return {"strong": by.x, "far": by.y, "seconds": float(ev.get("tDuration", 0.0)), "hash": int(info.get("dwHash", 0)) if info is Dictionary else 0,
		"stays": int(ev.get("fDoNotParent", 0)) != 0 or String(ev.__type) == "TriggerEventSpawnObject"}


## The name what `read` gives is kept under.
static func key(m: Dictionary) -> String:
	return "%s%d" % [m.kind, int(m.id)] + ("_%d" % hash(m.own) if m.has("own") and not (m.own as Dictionary).is_empty() else "")


## `appearance`: the body's, for a look.
static func read(st, m: Dictionary, appearance := 0) -> Dictionary:
	match m.get("kind", ""):
		"trail":
			return Trails.read(st, int(m.id))
		"rope":
			return Ropes.read(st, int(m.id))
		"shake", "rumble":
			return Shakes.read(st, int(m.id))
		"light":
			return Lights.read(st, m)
		"force":
			return Forces.read(st, int(m.id))
		"look":
			return BodyEvents.read_look(st, m, appearance)
		"camera":
			return Observers.read(st, int(m.id)) if int(m.id) > 0 else {"nothing": true}
		"fade", "screen", "end", "relax":
			return {"nothing": true}
		"cloth":
			var terms := Cloth.tuning_of(Curves.record(st, int(m.id))) if int(m.id) > 0 else {}
			return {"tuning": terms} if not terms.is_empty() else {"nothing": true} if int(m.id) <= 0 else {}
	return {}


## `body`: the body it is played on, for a fade or a look; `look`: the model made of d.glb. An "end" ({id, at_once}) is for whoever keeps the
## effects by their events' dwID.
## `point`: the hardpoint to stand at where the event names none; `offset`: the event's transform; `floor_at`: (place) -> the ground's height.
static func begin(parent: Node, d: Dictionary, m: Dictionary, place: Callable, point := 0, offset := Transform3D.IDENTITY, floor_at := Callable(), scale_by := 1.0,
		target := Callable(), find := Callable(), body: Node3D = null, look: Node = null):
	if d.is_empty():
		return null
	match m.get("kind", ""):
		"trail":
			var points: Array = (m.points as Array).map(func(h): return h if int(h) != 0 else point)
			return Trails.begin(parent, d, m, func(): return _all(place, points, offset), floor_at, scale_by)
		"rope":
			return Ropes.begin(parent, d, m, func(): return _ends(m.ends, place, target, find, point), scale_by)
		"shake", "rumble", "force", "light":
			var at := [_all(place, [int(m.hash) if int(m.hash) != 0 else point], offset)]
			var where := func():
				if not m.stays:
					at[0] = _all(place, [int(m.hash) if int(m.hash) != 0 else point], offset)
				return at[0]
			if m.kind == "light":
				return Lights.begin(parent, d, m, where, scale_by)
			return Forces.begin(parent, d, m, where) if m.kind == "force" else Shakes.begin(parent, d, m, where)
		"camera":
			return Observers.begin(parent, m, d)
		"fade", "screen":
			return BodyEvents.begin(parent, m, body)
		"cloth", "relax":
			BodyEvents.to_cloth(body, m, d)      # (nothing stays of it that could end)
		"look":
			if body != null and m.cancel:
				BodyEvents.take_off(body)
			elif body != null and look != null:
				return BodyEvents.wear(parent, m, body, look)
	return null


static func _ends(ends: Array, place: Callable, target: Callable, find: Callable, point: int) -> Array:
	var out := []
	for i in ends.size():
		var e: Dictionary = ends[i]
		var t = find.call(e) if int(e.type) != 2 and find.is_valid() else null
		if not (t is Transform3D):
			var who := target if i == ends.size() - 1 and target.is_valid() else place
			t = _one(who, int(e.hash) if int(e.hash) != 0 else point if i == 0 else 0)
		if not (t is Transform3D):
			return []
		out.append(t * (e.offset as Transform3D))
	return out


static func _all(place: Callable, points: Array, offset: Transform3D) -> Array:
	var out := []
	for h in points if place.is_valid() else []:
		var t = _one(place, int(h)) if points.size() == 1 else place.call(int(h))
		if not (t is Transform3D):
			return []
		out.append(t * offset)
	return out


static func _one(place: Callable, hash: int):
	if not place.is_valid():
		return null
	var t = place.call(hash)
	return t if t is Transform3D or hash == 0 or hash in BLADE else place.call(0)


## The weapon under `body` that has the hardpoint: [the node it hangs on, its place there]; [] without one.
static func weapon_place(body: Node, hash: int) -> Array:
	for n in body.find_children("*", "Node3D", true, false):
		if n.has_meta(WEAPON_POINTS) and (n.get_meta(WEAPON_POINTS) as Dictionary).has(hash):
			return [n, n.get_meta(WEAPON_POINTS)[hash]]
	return []


## The hardpoints of a model's record (SwStorage.model_info) as WEAPON_POINTS has them.
static func points_of(info: Dictionary) -> Dictionary:
	var out := {}
	for p in info.get("hardpoints", []):
		out[int(p.hash)] = Transform3D(Basis((p.rotation as Quaternion).normalized()), p.position as Vector3)
	return out
