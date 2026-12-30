# A decal's patch (native SwGround.patches, decals.gd lay): the ground's own triangles, all that touch the box, none that lie off
# it, each point with its true place in the box; the script's nodes go with their field's condition. A made-up hill. No game files.
#   Godot --headless --path <repo> res://viewer/checks/check_decal_patches.tscn
extends Node3D

const Decals = preload("res://viewer/decals.gd")
var bad := 0


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


func _ready() -> void:
	if not (ClassDB.class_exists("SwGround") and ClassDB.class_has_method("SwGround", "patches")):
		print("check: failed: the library has no SwGround.patches")
		get_tree().quit(1)
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var n := Vector2i(97, 65)
	var raw := PackedFloat32Array()
	for j in n.y:
		for i in n.x:
			raw.append(sin(i * 0.2) * 1.5 + cos(j * 0.15) * 2.0)
	var field := {"samples": n, "raw": raw, "density": 2.0, "unit": 1.0, "position": Vector3(10, 20, 3), "rotation": Quaternion.IDENTITY, "condition": 7}
	var marks := []
	for k in 60:
		marks.append({"group": Decals.MATERIAL_GROUP, "sno": 5, "position": Vector3(rng.randf_range(5, 63), rng.randf_range(15, 57), rng.randf_range(0, 6)),
			"rotation": Quaternion(Vector3(0, 0, 1), rng.randf() * TAU) * Quaternion(Vector3(1, 0, 0), rng.randf_range(-0.3, 0.3)), "scale": Vector3(rng.randf_range(0.3, 5), rng.randf_range(0.3, 5), rng.randf_range(0.5, 3))})
	var whole: Array = ClassDB.class_call_static("SwGround", "pieces", field, 0)[0]
	var v: PackedVector3Array = whole[Mesh.ARRAY_VERTEX]
	var ix: PackedInt32Array = whole[Mesh.ARRAY_INDEX]
	var t0 := Time.get_ticks_usec()
	var got: Array = ClassDB.class_call_static("SwGround", "patches", field, marks.map(func(m): return [Decals._place_of(m), Decals._size_of(m)]))
	print("check: %d boxes on %d triangles in %.1f ms" % [marks.size(), ix.size() / 3, (Time.get_ticks_usec() - t0) / 1000.0])
	var wrong := [0, 0]
	var some := 0
	for b in marks.size():
		var into := Decals._place_of(marks[b]).affine_inverse()
		var size := Decals._size_of(marks[b])
		# the triangles whose three points, as the box sees them, are not all beyond one of its sides
		# how far each triangle reaches into the box where it reaches least: along the box's own axes, and along the world's
		# too. One off the box on any axis does not touch it; the library may keep one that only the world's axes tell off.
		var want := {}
		var surely := {}
		var at := Decals._place_of(marks[b])
		var reach := at.basis.x.abs() * size.x * 0.5 + at.basis.y.abs() * size.y * 0.5 + at.basis.z.abs() * size.z * 0.5
		for t in range(0, ix.size(), 3):
			var p := [into * v[ix[t]] / size, into * v[ix[t + 1]] / size, into * v[ix[t + 2]] / size]
			var into_it := INF
			for a in 3:
				into_it = minf(into_it, minf(0.5 - minf(minf(p[0][a], p[1][a]), p[2][a]), maxf(maxf(p[0][a], p[1][a]), p[2][a]) + 0.5))
			var key := [v[ix[t]], v[ix[t + 1]], v[ix[t + 2]]]
			want[key] = into_it
			for a in 3:
				into_it = minf(into_it, minf(at.origin[a] + reach[a] - minf(minf(key[0][a], key[1][a]), key[2][a]), maxf(maxf(key[0][a], key[1][a]), key[2][a]) - at.origin[a] + reach[a]))
			surely[key] = into_it
		var have := {}
		if not (got[b] as Array).is_empty():
			some += 1
			var pv: PackedVector3Array = got[b][Mesh.ARRAY_VERTEX]
			var pi: PackedInt32Array = got[b][Mesh.ARRAY_INDEX]
			for t in range(0, pi.size(), 3):
				have[[pv[pi[t]], pv[pi[t + 1]], pv[pi[t + 2]]]] = true
			for k in pv.size():
				var q := into * pv[k] / size + Vector3(0.5, 0.5, 0.5)
				var uv: Vector2 = got[b][Mesh.ARRAY_TEX_UV][k]
				if not Vector3(uv.x, got[b][Mesh.ARRAY_TEX_UV2][k].x, uv.y).is_equal_approx(q) and Vector3(uv.x, got[b][Mesh.ARRAY_TEX_UV2][k].x, uv.y).distance_to(q) > 0.001:
					wrong[1] += 1
		# (those that only just touch a side may be counted either way: the two reckon with other roundings)
		var worst := 0.0
		for t in want:
			if have.has(t):
				worst = maxf(worst, -want[t])
			else:
				worst = maxf(worst, surely[t])
		if worst > 0.0:
			print("check: box %d: triangles told otherwise lie %.7f of the box from its side at most" % [b, worst])
		if worst > 0.00001 or not want.has_all(have.keys()):
			wrong[0] += 1
	_say(wrong[0] == 0 and some > 20, "%d of %d boxes have other triangles than a look at all gives (%d touch the ground)" % [wrong[0], marks.size(), some])
	_say(wrong[1] == 0, "%d points have another place in their box" % wrong[1])

	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color.RED)
	var layout := {"markers": marks, "terrains": [field]}
	var made := {}
	var told := []
	Decals.lay(layout)
	var count := Decals.build_patches(self, layout, {5: {"albedo": img, "normal": null}}, made, func(node, cond): told.append([node, cond]))
	var looks := {}
	for c in get_children():
		looks[(c as MeshInstance3D).material_override] = true
	_say(count == some and told.size() == some and told[0][1] == 7 and looks.size() == 1, "%d patches of one look go with their field's condition" % count)
	# the order: the material's priority with the marker's own added, then the markers' order
	var m3 := [{"sno": 1, "sort": 0}, {"sno": 2, "sort": 0}, {"sno": 1, "sort": 5}, {"sno": 1, "sort": -1}, {"sno": 2}, {"sno": 1, "sort": 0}]
	var o := Decals._orders(m3, {1: 10, 2: 12})
	var by := range(m3.size())
	by.sort_custom(func(a, b): return o[a] < o[b])
	_say(by == [3, 0, 5, 1, 4, 2], "the order in which they are drawn: %s" % [by])
	var other := Decals._orders([{"sno": 2, "sort": 0}], {2: 11})
	_say(other[0] > o[5] and other[0] < o[1], "a layout's lie between those of another by the priority alone")
	print("check: all well" if bad == 0 else "check: failed")
	get_tree().quit(0 if bad == 0 else 1)
