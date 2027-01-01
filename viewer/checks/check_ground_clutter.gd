extends SceneTree
# What is strewn over the ground (docs/09 W4g): the field tells it, every slot with a weight is a layer of the field,
# what SwGround.strew lays stands on the ground, inside the field, the same twice, and a share of 0.5 lays about half.
# godot --headless --path . --script res://viewer/checks/check_ground_clutter.gd -- <game> <definitions.json>
var fails := 0

func ok(what: bool, text: String) -> void:
	print(("ok   " if what else "FAIL ") + text)
	if not what:
		fails += 1


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var st = ClassDB.instantiate("SwStorage")
	if not (st.open(args[0]) and st.load_definitions(args[1])):
		print("no storage"); quit(1); return
	_run.call_deferred(st)


func _run(st: Object) -> void:
	await process_frame
	var C = load("res://viewer/ground_clutter.gd")
	# tiles whose ground has grass: found by their names, a few of the steppe and of the coast
	var grown := 0
	for id in [381178, 381211, 411458, 444595]:
		var layout: Dictionary = st.scene_layout(id)
		for t: Dictionary in layout.get("terrains", []):
			if not t.has("clutter"):
				continue
			var n: Vector2i = t.samples
			var bytes: PackedByteArray = t.clutter
			ok(bytes.size() == n.x * n.y * 8, "%d: 8 bytes for each of %s samples" % [id, n])
			var bad := 0
			for k in range(0, n.x * n.y, 5):
				for e in 4:
					if bytes[k * 8 + 4 + e] > 0 and (bytes[k * 8 + e] >> 2) >= (t.layers as PackedInt32Array).size():
						bad += 1
			ok(bad == 0, "%d: every weight is a layer's (%d are not)" % [id, bad])
			var rows: PackedFloat32Array = C.kinds(t.layers, st)
			if rows.is_empty():
				continue
			var t0 := Time.get_ticks_usec()
			var made: Array = ClassDB.class_call_static("SwGround", "strew", t, rows, 64, 1.0, 7)
			var us := Time.get_ticks_usec() - t0
			var count := 0
			var off := 0
			var odd := 0
			var p: Vector3 = t.position
			for piece in made:
				for s in piece:
					count += int(s[2])
					var b: PackedFloat32Array = s[1]
					odd += int(b.size() != int(s[2]) * 12)
					for k in range(0, int(s[2]), 9):
						var at := Vector3(b[k * 12 + 3], b[k * 12 + 7], b[k * 12 + 11]) - p
						var i := clampi(int(at.x * t.density), 0, n.x - 2)
						var j := clampi(int(at.y * t.density), 0, n.y - 2)
						var hs := [j * n.x + i, j * n.x + i + 1, (j + 1) * n.x + i, (j + 1) * n.x + i + 1].map(func(x): return t.raw[x] * t.unit)
						if at.x < 0 or at.y < 0 or at.x > t.size.x + 0.01 or at.y > t.size.y + 0.01 or at.z < hs.min() - 0.25 or at.z > hs.max() + 0.25:
							off += 1
			ok(odd == 0 and off == 0, "%d: %d plants on %s m stand on the ground (%d do not), laid in %.1f ms, %d kinds, %d heaps" % [id, count, t.size, off, us / 1000.0, rows.size() / 25, made.map(func(x): return x.size()).reduce(func(a, b): return a + b, 0)])
			grown += count
			var again: Array = ClassDB.class_call_static("SwGround", "strew", t, rows, 64, 1.0, 7)
			ok(hash(made) == hash(again), "%d: the same twice" % id)
			var half := 0
			for piece in ClassDB.class_call_static("SwGround", "strew", t, rows, 64, 0.5, 7):
				for s in piece:
					half += int(s[2])
			ok(count < 50 or absf(half / float(count) - 0.5) < 0.08, "%d: half the share lays %d" % [id, half])
	ok(grown > 0, "%d plants in all" % grown)
	print("fail %d" % fails)
	quit(1 if fails else 0)
