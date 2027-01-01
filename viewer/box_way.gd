# A way led round walls the walk grid does not know of: those a foe's trait has put down (monster_traits.gd boxes, from the record's aabbCollision).
# The way asked of the grid is kept; only its part from before the first wall it crosses to behind the last one is laid anew, by the corners of the
# walls. OURS throughout: the grid is not rebuilt for walls that stand some seconds.
# A box as barriers.gd box_of gives it: {at, x, y, half} seen from above.
extends RefCounted

const PAST := 0.1      # m: how far a corner is passed beyond the body's own width


static func grown(box: Dictionary, by: float) -> Dictionary:
	return box.merged({"half": (box.half as Vector2) + Vector2.ONE * by}, true)


static func within(box: Dictionary, p: Vector3) -> bool:
	var d := Vector2(p.x, p.y) - (box.at as Vector2)
	return absf(d.dot(box.x)) < box.half.x and absf(d.dot(box.y)) < box.half.y


static func crosses(box: Dictionary, from: Vector3, to: Vector3) -> bool:
	var a := Vector2(from.x, from.y) - (box.at as Vector2)
	var b := Vector2(to.x, to.y) - (box.at as Vector2)
	var half: Vector2 = box.half
	return AABB(Vector3(-half.x, -half.y, -1.0), Vector3(half.x * 2.0, half.y * 2.0, 2.0)).intersects_segment(
		Vector3(a.dot(box.x), a.dot(box.y), 0.0), Vector3(b.dot(box.x), b.dot(box.y), 0.0)) != null


# Whether a body `wide` m round meets a wall between the two. One that leans on a wall already is held by the wall itself alone.
static func _meets(boxes: Array, wide: float, from: Vector3, to: Vector3) -> bool:
	for b in boxes:
		var g := grown(b, wide)
		if crosses(b if within(g, from) or within(g, to) else g, from, to):
			return true
	return false


## `path` round `boxes` for a body `wide` m round: {path, whole}; not whole: no way leads round, it ends before the wall.
## `free`: Callable(from, to) -> whether the ground between them can be walked.
static func around(path: PackedVector3Array, boxes: Array, wide: float, free := Callable()) -> Dictionary:
	var first := -1
	var last := -1
	for i in path.size() - 1:
		if _meets(boxes, wide, path[i], path[i + 1]):
			first = i if first < 0 else first
			last = i
	if first < 0:
		return {"path": path, "whole": true}
	var from := path[first]
	var to := path[last + 1]
	var at := [from, to]
	for b in boxes:
		var half: Vector2 = (b.half as Vector2) + Vector2.ONE * (wide + PAST)
		for s in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1), Vector2(-1, 1)]:
			var c: Vector2 = (b.at as Vector2) + (b.x as Vector2) * half.x * s.x + (b.y as Vector2) * half.y * s.y
			at.append(Vector3(c.x, c.y, from.z))
	var way := _shortest(at, boxes, wide, free)
	var out := path.slice(0, first + 1)
	if way.is_empty():
		var end := from
		for i in range(1, 41):
			var p := path[first].lerp(path[first + 1], i / 40.0)
			if _meets(boxes, wide, from, p):
				break
			end = p
		out.append(end)
		return {"path": out, "whole": false}
	for k in way:
		out.append(at[k])
	out.append_array(path.slice(last + 2))
	return {"path": out, "whole": true}


# The places (their numbers) from 0 to 1, 1 the last; [] when none lead there.
static func _shortest(at: Array, boxes: Array, wide: float, free: Callable) -> Array:
	var far := []
	var by := []
	var done := []
	for i in at.size():
		far.append(0.0 if i == 0 else INF)
		by.append(-1)
		done.append(false)
	while true:
		var k := -1
		for i in at.size():
			if not done[i] and far[i] < INF and (k < 0 or far[i] < far[k]):
				k = i
		if k < 0:
			return []
		if k == 1:
			break
		done[k] = true
		for i in at.size():
			var d: float = far[k] + (at[k] as Vector3).distance_to(at[i])
			if not done[i] and d < far[i] and not _meets(boxes, wide, at[k], at[i]) and (not free.is_valid() or free.call(at[k], at[i])):
				far[i] = d
				by[i] = k
	var out := []
	var i := 1
	while i > 0:
		out.push_front(i)
		i = by[i]
	return out
