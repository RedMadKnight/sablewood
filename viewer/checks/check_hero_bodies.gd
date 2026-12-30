extends Node
## Check of whom the hero looks at for a body in his way (hero.gd _out_of_bodies, _body_at): the few near him give what all the
## actors would, to the last bit, walking and evading; and what an evade's frame costs in a crowd.
##   godot --headless --path . res://viewer/checks/check_hero_bodies.tscn
var _fails := 0


class Ground:
	func nav_floor(p: Vector3, _reach: int):
		return Vector3(p.x, p.y, 0.0)


# All the actors, however far: the old way.
class All extends "res://viewer/hero.gd":
	func _actors_by(_p: Vector3, _r: float) -> Array:
		return ambient.actors


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	_fails += 0 if ok else 1


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for c in [[60, 8.0], [800, 60.0], [800, 15.0]]:
		var amb = load("res://viewer/ambient.gd").new()
		amb.storage = Ground.new()
		for i in int(c[0]):
			var node := Node3D.new()
			node.position = Vector3(rng.randf_range(-c[1], c[1]), rng.randf_range(-c[1], c[1]), 0.0 if rng.randf() < 0.9 else 5.0)
			node.visible = rng.randf() < 0.9
			amb.actors.append({"node": node, "player": null, "walk": false, "held": false, "actor": -1,
				"radius": 0.0 if rng.randf() < 0.1 else (rng.randf_range(2.5, 6.0) if rng.randf() < 0.01 else rng.randf_range(0.2, 1.9))})
		var both := [All.new(), load("res://viewer/hero.gd").new()]
		for h in both:
			h.ambient = amb
			h.storage = amb.storage
		var asked := 0
		var other := 0
		var held := 0
		for turn in 400:
			var p := Vector3(rng.randf_range(-c[1], c[1]), rng.randf_range(-c[1], c[1]), 0.0)
			var slack := rng.randf_range(0.0, 1.0)
			var got := []
			for h in both:
				h.position = p
				h.evading = 1.0 if turn % 2 == 1 else 0.0
				got.append([h._out_of_bodies(p), h._body_at(p, slack)])
			asked += 1
			held += 1 if got[0][0] != p else 0
			other += 1 if got[0][0] != got[1][0] or not is_same(got[0][1], got[1][1]) else 0
		_say(other == 0 and held > 0, "%d actors within %.0f m: %d places, %d of them in a body, %d answered otherwise" % [c[0], c[1], asked, held, other])
		# an evade over a long frame: 3 m, in steps of 0.2
		var took := []
		var ends := []
		for h in both:
			h.position = Vector3.ZERO
			h.evading = 1.0
			var t := Time.get_ticks_usec()
			for k in 15:
				h._slide(Vector3(0.2, 0.0, 0.0))
			took.append((Time.get_ticks_usec() - t) / 1000.0)
			ends.append(h.position)
		_say(ends[0] == ends[1], "  an evade of 3 m in one frame: %.1f ms by all, %.1f by those near" % took)
		for a in amb.actors:
			a.node.free()
		for h in both:
			h.free()
		amb.free()
	print("check: %s" % ("all as it was" if _fails == 0 else "%d FAILED" % _fails))
	get_tree().quit(1 if _fails > 0 else 0)
