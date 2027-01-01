extends RefCounted
# QD4r (docs/11). A person who leads along paths of their own marker: its ptMarkerLinks name splines (eType 14, ptBase[0].
# arBakedSplineNodes[], places from the spline's own marker) in the order they are gone along (nMarkerIndex does not tell
# it). Some nodes have a name of their own: szName is the hash of it. Event 9 asks for one passed: the person's marker and
# that name (553247 phase 84: "Wolf_Wait_001" to "_003" and "End Point" of Nafain's wolf, 555284:102).

const SPLINE := 14


# The hash the records keep of a name: small letters, h * 33 + c.
static func hash_of(text: String) -> int:
	var h := 0
	for c in text.to_lower().to_utf8_buffer():
		h = (h * 33 + c) & 0xffffffff
	return h


static func _v(a) -> Vector3:
	return Vector3(a[0], a[1], a[2]) if a is Array and a.size() == 3 else Vector3.ZERO


## The way of marker `id` in the record of its set, in stretches that each end at one of `names`: [{to, points}], in the
## set's own space. What lies past the last of them is left out; [] when it has no such way.
static func legs(record, id: int, names: Array) -> Array:
	var by := {}
	for m in (record.get("tMarkerSet", []) if record is Dictionary else []):
		if m is Dictionary:
			by[int(m.get("nID", -1))] = m
	var links = by[id].get("ptMarkerLinks") if by.has(id) else null
	var wanted := {}
	for n in names:
		wanted[hash_of(n)] = n
	var out := []
	var points := PackedVector3Array()
	for l in (links if links is Array else []):
		var m: Dictionary = by.get(int(l.get("nMarkerID", -1)), {})
		var base = m.get("ptBase")
		if int(m.get("eType", -1)) != SPLINE or not base is Array or base.is_empty() or not base[0].get("arBakedSplineNodes") is Array:
			continue
		var t: Dictionary = m.get("transform", {})
		var q: Dictionary = t.get("q", {})
		var turn := Quaternion(float(q.get("x", 0.0)), float(q.get("y", 0.0)), float(q.get("z", 0.0)), float(q.get("w", 1.0)))
		turn = turn.normalized() if turn.length_squared() > 0.0 else Quaternion.IDENTITY
		var size := _v(m.get("vecScale", [1, 1, 1]))
		for node in base[0].arBakedSplineNodes:
			points.append(_v(t.get("wp")) + turn * (_v(node.get("transform", {}).get("wp")) * size))
			var named := int(node.get("szName", 0)) & 0xffffffff
			if wanted.has(named):
				out.append({"to": wanted[named], "points": points})
				points = PackedVector3Array()
				wanted.erase(named)
	return out


## The places ("MarkerLocation") linked to marker `id`, in the order the links name them: Lorath's walk through the crowd
## (2282531 phase 83: 2268287:2 to 38, 138, 135, 143, 37 and 168).
static func places(record, id: int) -> Array:
	var by := {}
	for m in (record.get("tMarkerSet", []) if record is Dictionary else []):
		if m is Dictionary:
			by[int(m.get("nID", -1))] = m
	var links = by[id].get("ptMarkerLinks") if by.has(id) else null
	var out := []
	for l in (links if links is Array else []):
		var n = by.get(int(l.get("nMarkerID", -1)), {}).get("snoname")
		if n is Dictionary and String(n.get("name", "")) == "MarkerLocation":
			out.append(int(l.nMarkerID))
	return out


## The same way for one who stands at `at` already: what lies behind them is left out.
static func from_here(way: Array, at: Vector3) -> Array:
	var best := INF
	var where := [0, 0]
	for i in way.size():
		for k in way[i].points.size():
			var d: float = (way[i].points[k] as Vector3).distance_to(at)
			if d < best:
				best = d
				where = [i, k]
	var out := []
	for i in range(where[0], way.size()):
		out.append({"to": way[i].to, "points": way[i].points.slice(where[1]) if i == where[0] else way[i].points})
	return out
