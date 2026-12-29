extends Node
# A ground field made in pieces is the field made whole: the same triangles with the same normals, tangents and
# UVs, its points shared, whatever the time given to a step.
# godot --headless --path . res://viewer/checks/check_ground.tscn
const Rules = preload("res://viewer/rules.gd")
var bad := 0


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


func _ready() -> void:
	var Scenes = load("res://viewer/scenes.gd")
	var view = Scenes.new()
	var n := Vector2i(97, 65)
	var raw := PackedFloat32Array()
	for j in n.y:
		for i in n.x:
			raw.append(sin(i * 0.7) * 3.0 + cos(j * 0.4 + i * 0.1) * 5.0)
	var tri := PackedInt32Array()   # with holes, in the game's order
	for j in n.y - 1:
		for i in n.x - 1:
			if (i * 7 + j * 3) % 11 != 0:
				var a := j * n.x + i
				tri.append_array([a, a + 1, a + n.x, a + 1, a + n.x + 1, a + n.x])
	Rules.num("world.ground_piece_m", 16.0)   # the file is read
	var whole := {"samples": n, "raw": raw, "density": 2.0, "unit": 0.1, "position": Vector3(3, 4, 5), "layers": PackedInt32Array()}
	var holed := whole.merged({"triangles": tri})
	for e in [["a whole field", whole, (n.x - 1) * (n.y - 1) * 2], ["one with holes", holed, tri.size() / 3], ["water", holed.merged({"water": true}), tri.size() / 3]]:
		if e[0] == "water" and Game.storage == null:
			continue
		Rules._own["world.ground_piece_m"] = 512.0
		var one: MeshInstance3D = view._terrain_mesh(e[1])
		Rules._own["world.ground_piece_m"] = 8.0
		var s := {}
		var steps := 1
		while not view._terrain_step(s, e[1], {}, Time.get_ticks_usec() + 200):
			steps += 1
		var many: MeshInstance3D = s.node
		var a := _corners(one)
		var b := _corners(many)
		_say(a.size() == e[2] and a == b, "%s: %d triangles, the same in %d pieces (%d steps)" % [e[0], a.size(), many.get_child_count() + 1, steps])
		_say(one.get_child_count() == 0 and many.get_child_count() + 1 == (1 if e[0] == "water" else 6 * 4), "%s: cut where the rule says" % e[0])
		var points := 0
		for mi in [many] + many.get_children():
			points += (mi.mesh as ArrayMesh).surface_get_array_len(0)
			if mi.material_override != many.material_override or mi.layers != many.layers or not mi.has_meta("terrain"):
				_say(false, "%s: a piece looks another way" % e[0])
		_say(points < e[2] * 3 / 2, "%s: %d points for %d triangles" % [e[0], points, e[2]])
		one.free()
		many.free()
	view.free()
	print("check_ground: %d failed" % bad)
	get_tree().quit(1 if bad > 0 else 0)


# Every triangle with all that its corners carry, in one order.
func _corners(first: MeshInstance3D) -> Array:
	var out := []
	for mi in [first] + first.get_children():
		var arr: Array = (mi.mesh as ArrayMesh).surface_get_arrays(0)
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for k in range(0, idx.size(), 3):
			var t := []
			for c in 3:
				var i := idx[k + c]
				t.append([arr[Mesh.ARRAY_VERTEX][i], arr[Mesh.ARRAY_NORMAL][i], arr[Mesh.ARRAY_TEX_UV][i], (arr[Mesh.ARRAY_TANGENT] as PackedFloat32Array).slice(i * 4, i * 4 + 4)])
			out.append(var_to_str(t))
	out.sort()
	return out
