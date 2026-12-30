extends RefCounted
## How far a trigger reaches, by its marker's own record: ptBase[0].ptActorGizmoData[0].ptTriggerProximityGizmoData[0]
## .ptProxData[0], a SphereProximityData (flRadius) or a BoxProximityData (wvOBB, half-sizes along the marker's own axes: the
## boxes of 1319 and 1931 of 764964 are 11.5 by 2 across a street of some 23 m), times the marker's vecScale.
## The name of the trigger's actor does not say it: of 577 spheres with a number in the name 79 have it as their radius; most
## of "Trigger_Sphere_8m" have 4, of "Trigger_Sphere_32m" 16.
## OURS: only the ground plan counts, not the height.


## {"radius": m} or {"half": Vector3} of a marker's record, {} of one that is no trigger.
static func of_record(m: Dictionary) -> Dictionary:
	for b in _list(m, "ptBase"):
		for g in _list(b, "ptActorGizmoData"):
			for t in _list(g, "ptTriggerProximityGizmoData"):
				for p in _list(t, "ptProxData"):
					var sc := _vec(m.get("vecScale"), Vector3.ONE).abs()
					if p.get("wvOBB") is Array:
						return {"half": _vec(p.wvOBB, Vector3.ZERO).abs() * sc}
					if float(p.get("flRadius", 0.0)) > 0.0:
						return {"radius": float(p.flRadius) * maxf(sc.x, sc.y)}
	return {}


## The same of a marker of the storage's layout.
static func of_layout(m: Dictionary) -> Dictionary:
	if m.has("trigger_half"):
		return {"half": (m.trigger_half as Vector3).abs() * (m.get("scale", Vector3.ONE) as Vector3).abs()}
	if m.has("trigger_radius"):
		var sc := (m.get("scale", Vector3.ONE) as Vector3).abs()
		return {"radius": float(m.trigger_radius) * maxf(sc.x, sc.y)}
	return {}


## The marker of the quests' lists `e` ({position, name...}) with its shape, turned as the marker is.
static func put(e: Dictionary, shape: Dictionary, turn: Quaternion) -> Dictionary:
	if not shape.is_empty():
		e.merge(shape, true)
		e["turn"] = turn
	return e


## Whether `at` is within the trigger `e`; `other` is the reach of a marker that is none.
static func holds(e: Dictionary, at: Vector3, other: float) -> bool:
	var d := at - (e.position as Vector3)
	if e.has("half"):
		var own: Vector3 = (e.get("turn", Quaternion.IDENTITY) as Quaternion).normalized().inverse() * Vector3(d.x, d.y, 0.0)
		return absf(own.x) <= e.half.x and absf(own.y) <= e.half.y
	return Vector2(d.x, d.y).length() <= float(e.get("radius", other))


const FASTEST := 25.0      # ours: m/s; who came farther than he could go at that pace was put there (a portal, a load)

## The longest step that is a way gone in `dt` s.
static func step_most(dt: float) -> float:
	return 1.0 + FASTEST * dt


## Whether the way from `from` to `at` went through it (one frame's step: 4 m of a 4 m wide trigger may lie between two long
## frames, and the quest would wait on). A step longer than `most` is a leap (a portal, a load): only where he is then counts.
static func passed(e: Dictionary, from: Vector3, at: Vector3, most: float, other: float) -> bool:
	if holds(e, at, other):
		return true
	if from == Vector3.INF or from.distance_to(at) > most:
		return false
	var mid: Vector3 = e.position
	var a := Vector3(from.x - mid.x, from.y - mid.y, 0.0)
	var b := Vector3(at.x - mid.x, at.y - mid.y, 0.0)
	if not e.has("half"):
		return Geometry2D.get_closest_point_to_segment(Vector2.ZERO, Vector2(a.x, a.y), Vector2(b.x, b.y)).length() <= float(e.get("radius", other))
	var turn: Quaternion = (e.get("turn", Quaternion.IDENTITY) as Quaternion).normalized().inverse()
	a = turn * a
	b = turn * b
	var lo := 0.0
	var hi := 1.0
	for i in 2:
		var way := b[i] - a[i]
		if absf(way) < 0.000001:
			if absf(a[i]) > e.half[i]:
				return false
			continue
		var t0: float = (-e.half[i] - a[i]) / way
		var t1: float = (e.half[i] - a[i]) / way
		lo = maxf(lo, minf(t0, t1))
		hi = minf(hi, maxf(t0, t1))
	return lo <= hi


## The least way from its middle to its edge.
static func least(e: Dictionary, other: float) -> float:
	return minf(e.half.x, e.half.y) if e.has("half") else float(e.get("radius", other))


static func _list(d, key: String) -> Array:
	var l = d.get(key) if d is Dictionary else null
	return (l as Array).filter(func(x): return x is Dictionary) if l is Array else []


static func _vec(v, other := Vector3.ZERO) -> Vector3:
	return Vector3(float(v[0]), float(v[1]), float(v[2])) if v is Array and v.size() == 3 else other
