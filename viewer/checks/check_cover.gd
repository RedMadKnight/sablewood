# What may hide the hero (scenes.gd _roof_begin, _roof_gather): what is near him is listed at once, the rest a few ms a frame,
# and in the end the lists hold what gathering all of it in one piece gives, with what was placed or went meanwhile.
# No game files, no window.
#   Godot --headless --path <repo> res://viewer/checks/check_cover.tscn
extends Node

const HOW_MANY := 8000
var bad := 0


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


func _mesh(v, mesh: Mesh, at: Vector3) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.position = at
	v.world.add_child(n)
	return n


# cell -> the keys listed there, in order
static func _keys(cells: Dictionary) -> Dictionary:
	var out := {}
	for c in cells:
		var l: Array = (cells[c] as Array).filter(func(e): return is_instance_valid(e.node)).map(func(e): return [e.key, e.xf, e.box])
		l.sort()
		if not l.is_empty():
			out[c] = l
	return out


# As it was gathered before, in one piece.
func _whole(v) -> void:
	v._roof_cells = {}
	var inv: Transform3D = v.world.global_transform.affine_inverse()
	for n in v.world.find_children("*", "MeshInstance3D", true, false):
		if n.mesh == null or v.hero.is_ancestor_of(n) or n.has_meta("terrain"):
			continue
		v._roof_cell(n, n.mesh, inv * n.global_transform)
	for mm in v.world.find_children("*", "MultiMeshInstance3D", true, false):
		v._roof_add_many(mm, inv)


func _ready() -> void:
	var v = load("res://viewer/scenes.gd").new()
	v.hero = load("res://viewer/hero.gd").new()
	v.hero.set_process(false)
	v.world = Node3D.new()
	v.world.position = Vector3(5, 7, 1)
	add_child(v.world)
	v.world.add_child(v.hero)
	v.hero.set_process(false)
	var box := BoxMesh.new()
	box.size = Vector3(3, 6, 4)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var all := []
	for i in HOW_MANY:
		all.append(_mesh(v, box, Vector3(rng.randf_range(-150, 150), rng.randf_range(-150, 150), 0)))
	for i in 20:
		all[i].set_meta("terrain", true)
	var own := MeshInstance3D.new()
	own.mesh = box
	v.hero.add_child(own)
	var mm := MultiMeshInstance3D.new()
	mm.multimesh = MultiMesh.new()
	mm.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	mm.multimesh.mesh = box
	var places := []
	for i in 500:
		places.append(Transform3D(Basis.IDENTITY, Vector3(rng.randf_range(-100, 100), rng.randf_range(-100, 100), 0)))
	mm.multimesh.instance_count = places.size()
	for i in places.size():
		mm.multimesh.set_instance_transform(i, places[i])
	mm.set_meta("places", places)
	v.world.add_child(mm)
	var inv: Transform3D = v.world.global_transform.affine_inverse()

	var t := Time.get_ticks_usec()
	_whole(v)
	var once := (Time.get_ticks_usec() - t) / 1000.0
	v._roof_cells = {}
	t = Time.get_ticks_usec()
	v._roof_begin(inv)
	var first := (Time.get_ticks_usec() - t) / 1000.0
	var near := all.slice(20).filter(func(n): return Vector2(n.position.x, n.position.y).length() < v.ROOF_FIRST)
	var had := {}
	for c in v._roof_cells:
		for e in v._roof_cells[c]:
			had[e.node] = true
	_say(near.all(func(n): return had.has(n)) and had.has(mm), "those near him are listed at once (%d of %d, and the one of many)" % [near.size(), all.size()])
	_say(first < once * 0.7, "the first look: %.0f ms, all in one piece %.0f" % [first, once])
	# meanwhile some go and some come
	for i in range(100, 200):
		all[i].free()
	var late := Node3D.new()
	v.world.add_child(late)
	for i in 50:
		var n := MeshInstance3D.new()
		n.mesh = box
		n.position = Vector3(i, 90, 0)
		late.add_child(n)
	v._roof_add(late)
	var longest := 0.0
	var frames := 0
	while not v._roof_left.is_empty():
		t = Time.get_ticks_usec()
		v._roof_gather(inv, Time.get_ticks_usec() + 6000)
		longest = maxf(longest, (Time.get_ticks_usec() - t) / 1000.0)
		frames += 1
	var got := _keys(v._roof_cells)
	_whole(v)
	var want := _keys(v._roof_cells)
	_say(got == want and want.size() > 500, "in the end the lists are the same (%d cells), %d frames, the longest %.1f ms" % [want.size(), frames, longest])
	_say(v._cut_changed, "and he is looked for behind them anew")
	v.world.free()
	v.free()
	print("check: %s" % ("all well" if bad == 0 else "%d FAILED" % bad))
	get_tree().quit(1 if bad > 0 else 0)
