# A check of the see-through surfaces that fade by their vertices (docs/07_appearances.md A9q): a steam's sheet is read as
# the scenes read it, with the alpha of its vertices and the share its record names, and without them by the rules.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_fades.gd -- <game dir> <definitions.json> [appearance ...]
extends SceneTree

const Rules = preload("res://viewer/rules.gd")
const FADED := [217314]       # Step_Steam_A: the steam about Clocheen
const PLAIN := [336534]        # a solid thing: nothing of this is asked of it
var failed := 0


func ok(cond: bool, what: String) -> void:
	failed += 0 if cond else 1
	print("  ok    " if cond else "  FAIL  ", what)


func _initialize() -> void:
	create_timer(50.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	await process_frame
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check_fades: cannot open the game")
		quit(2)
		return
	var asked: Array = Array(args.slice(2)).map(func(a): return int(a)) if args.size() > 2 else FADED
	for app in asked:
		ok(s.has_faded_surface(app), "%d has a surface kept before that is not right" % app)
		var glb: PackedByteArray = s.model_glb(app, 0, 0, true)
		var seen := 0
		for on in [true, false]:
			Rules.flag("effects.vertex_fade", true)
			Rules.flag("effects.fog_alpha", true)
			Rules._own["effects.vertex_fade"] = on
			Rules._own["effects.fog_alpha"] = on
			for part in _parts(glb):
				seen += 1
				var m: BaseMaterial3D = part[1]
				var at: Array = part[2]
				ok(m.vertex_color_use_as_albedo == on, "%d: its vertices are %s" % [app, "asked" if on else "not asked, by the rule"])
				if on:
					print("        ", part[0], ": alpha at the vertices ", at[0], " to ", at[1], ", colour the least ", at[2], ", at the sheet's edges ", at[3], ", of the picture ", snappedf(m.albedo_color.a, 0.001))
					ok(at[0] < 0.01 and at[1] > 0.99 and at[2] > 0.99, "%d: it goes from nothing to whole, and stays white" % app)
					ok(at[3] < 0.01, "%d: nothing of it shows at its edges" % app)
					ok(m.albedo_color.a < 1.0, "%d: its record's share of the picture" % app)
				else:
					ok(is_equal_approx(m.albedo_color.a, 1.0), "%d: the whole picture with the rule off" % app)
		ok(seen >= 2, "%d has such a surface" % app)
	Rules._own.erase("effects.vertex_fade")
	Rules._own.erase("effects.fog_alpha")
	for app in PLAIN:
		var glb: PackedByteArray = s.model_glb(app, 1, 0, true)
		if not glb.is_empty():
			ok(not s.has_faded_surface(app) and _parts(glb).is_empty(), "%d, a solid thing, stays as it was" % app)
	print("check_fades: %s" % ("all passed" if failed == 0 else "%d FAILED" % failed))
	quit(1 if failed > 0 else 0)


# The surfaces with colours at their vertices: [name, material, [least alpha, most alpha, least colour, most alpha at an edge]].
func _parts(glb: PackedByteArray) -> Array:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var out := []
	if doc.append_from_buffer(glb, "", state) != OK:
		return out
	var top := doc.generate_scene(state)
	for mi: MeshInstance3D in top.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var a: Array = mi.mesh.surface_get_arrays(i)
			if a[Mesh.ARRAY_COLOR] == null:
				continue
			var c: PackedColorArray = a[Mesh.ARRAY_COLOR]
			var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
			var told := [1.0, 0.0, 1.0, 0.0]
			for k in c:
				told[0] = minf(told[0], k.a)
				told[1] = maxf(told[1], k.a)
				told[2] = minf(told[2], minf(k.r, minf(k.g, k.b)))
			var lines := {}   # a side of one place in space only is the sheet's edge (counted once for each way round)
			for t in range(0, idx.size(), 3):
				var done := {}
				for k in 3:
					var p := v[idx[t + k]].snapped(Vector3.ONE * 0.001)
					var q := v[idx[t + (k + 1) % 3]].snapped(Vector3.ONE * 0.001)
					var key := [p, q] if p < q else [q, p]
					if not done.has(key):
						done[key] = true
						if not lines.has(key):
							lines[key] = {}
						lines[key][v[idx[t + (k + 2) % 3]].snapped(Vector3.ONE * 0.001)] = [idx[t + k], idx[t + (k + 1) % 3]]
			for key in lines:
				if (lines[key] as Dictionary).size() == 1:
					for j in (lines[key] as Dictionary).values()[0]:
						told[3] = maxf(told[3], c[j].a)
			out.append([mi.name, mi.mesh.surface_get_material(i), told])
	top.free()
	return out
