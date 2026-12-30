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
		_native(view, e)
		_say(points < e[2] * 3 / 2, "%s: %d points for %d triangles" % [e[0], points, e[2]])
		one.free()
		many.free()
	if Game.storage != null:
		_beside(view, whole, holed)
		_objects(view)
	view.free()
	print("check_ground: %d failed" % bad)
	get_tree().quit(1 if bad > 0 else 0)


# What the ground's reader left to the worker (a water between two fields) keeps its field's place in the list.
func _beside(view, dry: Dictionary, wet: Dictionary) -> void:
	var there := [view._terrain_mesh(dry), null, view._terrain_mesh(dry)]
	var fields := [dry.duplicate(), wet.merged({"water": true}), dry.duplicate()]
	var job := {"layout": {"markers": [], "terrains": fields, "instances": PackedInt32Array(), "looks": PackedInt32Array(), "appearance": 0},
		"colors": {}, "lod": 0, "tex": 0, "made": there, "chunk": {}, "keys": {}, "known": {}, "models": {}}
	for part in view._chunk_parts_rest(job):
		if part[0] == "ground fields":
			while not part[1].call(Time.get_ticks_usec() + 1000000):
				pass
	var nodes: Array = job.layout.terrain_nodes
	_say(nodes.size() == 3 and nodes[0] == null and nodes[1] is MeshInstance3D and nodes[2] == null, "a water between two fields made beside the worker stands in its own place: %s" % str(nodes))
	for n in nodes + there:
		if n != null:
			n.free()


# The objects handed over with the ground wait each once in its cell, under the ground's node, the actors left to the chunk's
# rest, which adds none of them again; let go with the ground, none is left.
func _objects(view) -> void:
	var xf := PackedFloat32Array()
	for i in 40:
		xf.append_array([i * 2.0, i * 1.5, 0, 0, 0, 0, 1, 1, 1, 1])
	var apps := PackedInt32Array()
	apps.resize(40)
	apps.fill(7)
	var acts := PackedInt32Array()
	acts.resize(40)
	acts[3] = 5
	acts[30] = 5
	var chunk := {"scene": 1, "position": Vector3(96, 192, 0), "rotation": Quaternion.IDENTITY, "rect": Rect2(96, 192, 96, 96)}
	var layout := {"chunk": chunk, "instances": apps, "looks": apps, "instance_actors": acts, "transforms": xf, "appearance": 0,
		"bounds": [Vector3.ZERO, Vector3.ONE], "markers": [], "layers": []}
	var was = view.world
	view.world = Node3D.new()
	var holder := Node3D.new()
	holder.position = chunk.position
	view.world.add_child(holder)
	var g := {"layout": layout, "nodes": [], "holder": holder, "stands": true, "cells": view._objects_by_cell(layout, holder), "handed": false}
	view._ground_objects(g)
	var late := []
	for with in [true, false]:
		if with:
			layout["holder"] = holder
			var st: Dictionary = view._new_stats()
			var stands: Node3D = view._build_layout(layout, {}, {}, st, true, false, true)
			_say(stands == holder, "the chunk's rest stands under the ground's node")
			late = st.late.map(func(u): return u.i)
		var seen := {}
		var misplaced := 0
		for cell: Vector2i in view._stream_cells:
			for e in view._stream_cells[cell]:
				seen[e.i] = int(seen.get(e.i, 0)) + 1
				var at: Vector2 = Vector2(96 + e.i * 2.0, 192 + e.i * 1.5) / view.STREAM_CELL
				misplaced += 0 if e.holder == holder and Vector2i(at.floor()) == cell else 1
		if with:
			_say(seen.size() == 38 and seen.values().max() == 1 and misplaced == 0 and view._stream_count == 38 and late == [3, 30],
				"38 objects wait once each in their cells, 2 actors come late: %d, %d misplaced, %s" % [seen.size(), misplaced, str(late)])
			view._objects_let_go(holder)
		else:
			_say(seen.is_empty() and view._stream_count == 0, "let go with their chunk: %d left" % seen.size())
	view._dying.clear()
	view._chunks.clear()
	view.world.free()
	view.world = was


# The library's field (sw_ground.cpp) against the script's: the same pieces, their triangles with the same corners.
func _native(view, e: Array) -> void:
	if not ClassDB.class_exists("SwGround"):
		_say(false, "the library has no SwGround")
		return
	var took := []
	var made := []
	for native in [false, true]:
		view.ground_native = native
		var t0 := Time.get_ticks_usec()
		made.append(view._terrain_mesh(e[1]))
		took.append((Time.get_ticks_usec() - t0) / 1000.0)
	var far := [0.0, 0.0, 0.0, 0.0]   # the farthest apart: place, normal, UV, tangent
	var other := 0
	var a := _by_place(made[0])
	var b := _by_place(made[1])
	for k in a:
		if not b.has(k):
			other += 1
			continue
		for c in 3:
			for w in 4:
				far[w] = maxf(far[w], (a[k][c][w] - b[k][c][w]).length())
	_say(a.size() == b.size() and other == 0 and made[0].get_child_count() == made[1].get_child_count(), "%s: the library's %d triangles are the script's" % [e[0], b.size()])
	_say(far[0] < 1e-4 and far[1] < 1e-4 and far[2] < 1e-5 and far[3] < 2e-3, "%s: place, normal, UV and tangent within %s; %.1f ms, not %.1f" % [e[0], str(far), took[1], took[0]])
	for m in made:
		m.free()


# Triangle (the UVs of its corners in their order from the least) -> its corners: [place, normal, UV, tangent].
func _by_place(first: MeshInstance3D) -> Dictionary:
	var out := {}
	for mi in [first] + first.get_children():
		var arr: Array = (mi.mesh as ArrayMesh).surface_get_arrays(0)
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var ta: PackedFloat32Array = arr[Mesh.ARRAY_TANGENT]
		for k in range(0, idx.size(), 3):
			var t := []
			for c in 3:
				var i := idx[k + c]
				var uv: Vector2 = arr[Mesh.ARRAY_TEX_UV][i]
				t.append([arr[Mesh.ARRAY_VERTEX][i], arr[Mesh.ARRAY_NORMAL][i], uv, Vector4(ta[i * 4], ta[i * 4 + 1], ta[i * 4 + 2], ta[i * 4 + 3])])
			var from := 0
			for c in 3:
				if t[c][2] < t[from][2]:
					from = c
			t = [t[from], t[(from + 1) % 3], t[(from + 2) % 3]]
			out[str(t.map(func(x): return (x[2] * 10000.0).round()))] = t
	return out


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
