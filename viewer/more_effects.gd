# The events of an effect group that are neither particles nor sounds, for whoever plays such groups (state_looks.gd, missiles,
# cutscenes): one call to know an event, one to read what it names, one to begin it.
#
#   var m := MoreEffects.of_event(ev)                  what the event asks for; {} when it is none of these kinds
#   var d := MoreEffects.read(st, m)                   its record (the worker); {} when it cannot be played
#   var node = MoreEffects.begin(parent, d, m, place)  begun; it goes by itself, or out by node.let_go()
#
# `place`: (hash of a hardpoint) -> Transform3D in `parent`'s frame, or null once the body is gone; hash 0: the body itself.
extends RefCounted

const Trails = preload("res://viewer/trails.gd")


static func of_event(ev: Dictionary) -> Dictionary:
	match String(ev.get("__type", "")):
		"TriggerEventAddTrail":
			var e := Trails.of_event(ev)
			return {} if e.is_empty() else e.merged({"kind": "trail", "id": e.trail})
	return {}


## The name what `read` gives is kept under.
static func key(m: Dictionary) -> String:
	return "%s%d" % [m.kind, int(m.id)]


static func read(st, m: Dictionary) -> Dictionary:
	match m.get("kind", ""):
		"trail":
			return Trails.read(st, int(m.id))
	return {}


## `point`: the hardpoint to stand at where the event names none; `offset`: from it; `floor_at`: (place) -> the ground's height.
static func begin(parent: Node, d: Dictionary, m: Dictionary, place: Callable, point := 0, offset := Transform3D.IDENTITY, floor_at := Callable(), scale_by := 1.0):
	if d.is_empty():
		return null
	match m.get("kind", ""):
		"trail":
			var points: Array = (m.points as Array).map(func(h): return h if int(h) != 0 else point)
			return Trails.begin(parent, d, m, func(): return _all(place, points, offset), floor_at, scale_by)
	return null


static func _all(place: Callable, points: Array, offset: Transform3D) -> Array:
	var out := []
	for h in points if place.is_valid() else []:
		var t = place.call(int(h))
		if not (t is Transform3D):
			return []
		out.append(t * offset)
	return out
