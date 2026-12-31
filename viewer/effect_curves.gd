# The curves of the game's effect records (InterpolationPath) and their ranges, as the trails, ropes, shakes and forces of
# viewer/trails.gd, ropes.gd, shakes.gd and forces.gd read them.
# From the records:
#   InterpolationPath.ptArrayNodes[] {tTime, tValueMin, tValueMax}: a number, a place [x, y, z] or a colour [r, g, b, a];
#   InterpolationPath.tHeader.tLoopPointStart, tLoopPointEnd: the section a system that goes on stays in;
#   a "...Range" [a, b]: the least and how much more there may be ([-0.1, 0.2], [0.8, 0.2]: never the least and the most).
# Nodes later than 1 (1.099, 3.4e38) are left out: all curves run from 0 to 1.
# HYPOTHESIS: a node with a least and a most: one place between them for the whole curve and the whole life of the effect,
#   evenly drawn (tHeader.nDistributionFunction, 0 nearly everywhere, is not read).
extends RefCounted


## {keys: [[time, least, most]], from, to, pick}; {} without a key.
static func of(rec: Dictionary, name: String) -> Dictionary:
	var p = rec.get(name)
	if p is Array:
		p = p[0] if not (p as Array).is_empty() else null
	if not (p is Dictionary):
		return {}
	p = p.get("tPathData", p)
	var keys := []
	for n in p.get("ptArrayNodes", []) if p is Dictionary else []:
		var t := float(n.get("tTime", 0.0))
		if t <= 1.0 and n.has("tValueMin"):
			keys.append([t, _value(n.tValueMin), _value(n.get("tValueMax", n.tValueMin))])
	if keys.is_empty():
		return {}
	var h: Dictionary = p.get("tHeader") if p.get("tHeader") is Dictionary else {}
	return {"keys": keys, "from": float(h.get("tLoopPointStart", 0.0)), "to": float(h.get("tLoopPointEnd", 1.0)), "pick": 0.5}


# A colour is stored as the screen shows it; reckoned with as light.
static func _value(v):
	if v is Array and (v as Array).size() == 4:
		return Color(float(v[0]) / 255.0, float(v[1]) / 255.0, float(v[2]) / 255.0, float(v[3]) / 255.0).srgb_to_linear()
	if v is Array and (v as Array).size() == 3:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	return float(v) if v is float or v is int else 0.0


## The same curves for one playing of the effect: each with its own place between its least and its most.
static func drawn(curves: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var out := {}
	for k in curves:
		out[k] = (curves[k] as Dictionary).duplicate()
		if not (out[k] as Dictionary).is_empty():
			out[k].pick = rng.randf()
	return out


## The curve's value at `u` (0 to 1), `without` when the record has none.
static func at(c: Dictionary, u: float, without = 1.0):
	if c.is_empty():
		return without
	var keys: Array = c.keys
	var i := 0
	while i < keys.size() and float(keys[i][0]) < u:
		i += 1
	if i == 0:
		return lerp(keys[0][1], keys[0][2], c.pick)
	if i == keys.size():
		return lerp(keys[-1][1], keys[-1][2], c.pick)
	var a = lerp(keys[i - 1][1], keys[i - 1][2], c.pick)
	var b = lerp(keys[i][1], keys[i][2], c.pick)
	return lerp(a, b, (u - float(keys[i - 1][0])) / maxf(1e-6, float(keys[i][0]) - float(keys[i - 1][0])))


## The value `age` seconds into a system of `seconds`; one that goes on stays in the curve's section.
static func now(c: Dictionary, age: float, seconds: float, goes_on: bool, without = 1.0):
	if c.is_empty():
		return without
	var u := age / maxf(1e-3, seconds)
	if goes_on and u > float(c.to):
		var section: float = float(c.to) - float(c.from)
		u = float(c.from) + fmod(u - float(c.from), section) if section > 0.01 else float(c.to)
	return at(c, clampf(u, 0.0, 1.0), without)


## A value of a range [least, how much more].
static func from_range(rec: Dictionary, name: String, rng: RandomNumberGenerator, without := 0.0) -> float:
	var r := pair(rec, name, without)
	return r.x + r.y * rng.randf()


static func pair(rec: Dictionary, name: String, without := 0.0) -> Vector2:
	var r = rec.get(name)
	if r is Array and (r as Array).size() >= 2:
		return Vector2(float(r[0]), float(r[1]))
	return Vector2(float(r), 0.0) if r is float or r is int else Vector2(without, 0.0)


## A record of the game, {} when it cannot be read; and the number of what a field names, -1 for none.
static func record(st, id: int) -> Dictionary:
	var text := String(st.record_json(id)) if id > 0 else ""
	var r = JSON.parse_string(text) if text != "" else null
	return r if r is Dictionary else {}


static func sno(v) -> int:
	if v is Dictionary:
		return int(v.get("sno", -1))
	return int(v) if v is float or v is int else -1


## A PRTransform {q, wp} of a record.
static func transform(t) -> Transform3D:
	if not (t is Dictionary):
		return Transform3D.IDENTITY
	var q: Dictionary = t.get("q") if t.get("q") is Dictionary else {}
	var w = t.get("wp")
	var turn := Quaternion(float(q.get("x", 0.0)), float(q.get("y", 0.0)), float(q.get("z", 0.0)), float(q.get("w", 1.0)))
	return Transform3D(Basis(turn.normalized() if turn.length() > 0.01 else Quaternion.IDENTITY),
		Vector3(float(w[0]), float(w[1]), float(w[2])) if w is Array and (w as Array).size() >= 3 else Vector3.ZERO)
