# How big an actor is beside its model (docs/17_actor_marker_fields.md F2): ActorDefinition.tScaleRange [the least, what chance adds to it].
# 3,404 of 61,821 actors have another than [1, 0]. Its bounds do not know it: of 1,482 with the model of an actor of size 1 all
# have that one's sphere, to the last digit. Its body (body_shape.gd) is in the model's measure too and grows with it.
# The scene's own things get theirs in the library (core/src/game/scene.cpp W2c); this is for those put out in play.
extends RefCounted


static func of(rec) -> Vector2:
	var v = rec.get("tScaleRange") if rec is Dictionary else null
	return Vector2(v[0], maxf(v[1], 0.0)) if v is Array and (v as Array).size() >= 2 and float(v[0]) > 0.0 else Vector2(1, 0)


static func pick(size: Vector2) -> float:
	return size.x + randf() * size.y
