# The body of a thing or a being as its record gives it (docs/17_actor_marker_fields.md F1): ActorDefinition.ptCollData[0], the standing one's.
#
#   eCollisionShape 1   wcylCollision {wpBase, wdRadius, wdHeight}: a cylinder
#                   2   aabbCollision {wp, wvExt}: a box, its middle and half sides
#                   0   none: nothing is held up by it (collision_flags.gd)
# Both stand in the actor's own frame, and need not stand at its marker: 996 things have their cylinder beside it, the planks
# out of a ship's hold (2447361) a box six metres on.
extends RefCounted

# OURS: the play knows circles round an actor's place and boxes anywhere. A cylinder further than this (m) from its actor's
# place is a box: the square of the same area.
const BESIDE := 0.1
const SQUARE := 0.8862269      # half the root of pi


static func _first(rec: Dictionary) -> Dictionary:
	var all = rec.get("ptCollData")
	return all[0] if all is Array and not (all as Array).is_empty() and all[0] is Dictionary else {}


## Whether the record says that it has no body at all.
static func none(rec: Dictionary) -> bool:
	var c := _first(rec)
	return not c.is_empty() and int(c.get("eCollisionShape", 0)) == 0


## {"at": its middle seen from above, "radius", "half": a box's half sides, "tall": how high it reaches (0: not said)}; {} where
## the record gives no shape with a size.
static func of(rec: Dictionary) -> Dictionary:
	var c := _first(rec)
	match int(c.get("eCollisionShape", 0)):
		1:
			var w: Dictionary = c.wcylCollision
			var r := float(w.get("wdRadius", 0.0))
			if r > 0.0:
				return {"at": Vector2(w.wpBase[0], w.wpBase[1]), "radius": r, "tall": 0.0}
		2:
			var at: Array = c.aabbCollision.wp
			var half: Array = c.aabbCollision.wvExt
			if half[0] > 0.0 and half[1] > 0.0:
				return {"at": Vector2(at[0], at[1]), "half": Vector2(half[0], half[1]), "tall": float(at[2]) + float(half[2])}
	return {}


## The same as a box [middle, half sides] in the actor's frame; [] for a cylinder round its place, and for none.
static func box_of(shape: Dictionary) -> Array:
	if shape.has("half"):
		return [shape.at, shape.half]
	if shape.has("radius") and (shape.at as Vector2).length() > BESIDE:
		return [shape.at, Vector2.ONE * float(shape.radius) * SQUARE]
	return []


## How a box ({at, x, y, half} in the world, seen from above) pushes one of radius `r` at `p` out of itself.
static func push_out(box: Dictionary, p: Vector3, r: float) -> Vector3:
	var to: Vector2 = Vector2(p.x, p.y) - box.at
	var q := Vector2(to.dot(box.x), to.dot(box.y))
	var over: Vector2 = q.abs() - box.half
	var out := Vector2(maxf(over.x, 0.0), maxf(over.y, 0.0))
	var gap := out.length()
	if gap < 1e-4:      # inside: by the nearest side
		gap = maxf(over.x, over.y)
		out = Vector2(1, 0) if over.x > over.y else Vector2(0, 1)
	else:
		out /= gap
	if gap >= r:
		return Vector3.ZERO
	var w: Vector2 = box.x * (out.x if q.x >= 0.0 else -out.x) + box.y * (out.y if q.y >= 0.0 else -out.y)
	return Vector3(w.x, w.y, 0) * (r - gap)
