extends SceneTree
## The place a hero goes towards while the scene his target stands in is not read: the map the far way is drawn on knows no
## heights, so each place is looked for at the height of the one before (hero.gd _far_place). A ramp with a floor beneath it, as
## before the Temple of Courage (quest 1933088), must lead up, not under. And how far a chunk goes: its square, and its
## scene's bounds where they go well beyond it. No game files.


class Ground:
	# a court at 0 m to x 10, then a ramp of 1 in 3 up to 10 m, and from x 10 on a floor at 0 m beneath it
	func nav_floor(p: Vector3, reach: float):
		var at: Array = [0.0] if p.x < 10.0 else [0.0, (p.x - 10.0) / 3.0]
		at = at.filter(func(z): return absf(z - p.z) <= reach)
		at.sort_custom(func(a, b): return absf(a - p.z) < absf(b - p.z))
		if at.is_empty():
			return null
		# (where the two floors part the upper one is taken: the lower begins under a wall)
		return Vector3(p.x, p.y, (p.x - 10.0) / 3.0 if p.x >= 10.0 and p.x < 13.0 else at[0])


class Chunks:
	var world_chunks := []
	func chunk_missing_at(p: Vector3) -> bool:
		return p.x > 40.0


func _init() -> void:
	await process_frame
	var hero = load("res://viewer/hero.gd").new()
	hero.storage = Ground.new()
	hero.chunks = Chunks.new()
	var target := Vector3(60, 0, 16)
	var way := PackedVector2Array()
	for i in 40:
		way.append(Vector2(1.5 * i, 0))
	hero._far_way.to = target
	hero._far_way.ready = true
	hero._far_way.route = way
	var bad := 0
	for from in [0.0, 1.5, 21.0]:
		hero.position = Vector3(from, 0, maxf(0.0, (from - 10.0) / 3.0))
		var f = hero._far_place(target)
		var good: bool = f is Vector3 and absf(f.z - (f.x - 10.0) / 3.0) < 0.01 and f.x > 30.0
		print("  %s: from x %.1f he goes towards %s" % ["ok" if good else "FAIL", from, f])
		bad += 0 if good else 1
	hero.free()
	# what a chunk takes up: the numbers of scene 89357's aabbBounds (0..160 by 0..129 over a square of 96), and of one that hardly leaves its own
	var scenes = load("res://viewer/scenes.gd")
	for c in [[Quaternion.IDENTITY, [0.0, 0.0, 160.0, 129.3], Rect2(1000, 500, 160, 129.3)], [Quaternion.IDENTITY, [-15.0, -6.4, 106.4, 99.3], Rect2(1000, 500, 96, 96)],
			[Quaternion(Vector3(0, 0, 1), PI / 2), [0.0, 0.0, 160.0, 96.0], Rect2(904, 500, 96, 160)], [Quaternion.IDENTITY, [], Rect2(1000, 500, 96, 96)]]:
		var r: Rect2 = scenes.chunk_reach({"position": Vector3(1000, 500, 0), "rotation": c[0]}, 96.0, c[1], 24.0)
		var as_told: bool = r.position.distance_to((c[2] as Rect2).position) < 0.01 and r.size.distance_to((c[2] as Rect2).size) < 0.01
		print("  %s: of %s the chunk takes up %s" % ["ok" if as_told else "FAIL", c[1], r])
		bad += 0 if as_told else 1
	print("check_way_heights: %d failed" % bad)
	quit(1 if bad > 0 else 0)
