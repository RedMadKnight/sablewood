# Checks crowds.gd: headless, on the game's records.
#   godot --headless --path . --script res://viewer/checks/check_crowds.gd -- <game dir> <definitions.json>
extends SceneTree

var bad := 0


func _expect(what: String, ok: bool) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var a := OS.get_cmdline_user_args()
	var st = ClassDB.instantiate("SwStorage")
	if a.size() < 2 or st == null or not st.open(a[0]) or not st.load_definitions(a[1]):
		print("check_crowds: cannot open the game")
		quit(2)
		return
	var Crowds = load("res://viewer/crowds.gd")
	for file in ["crowds", "igc_player", "scenes"]:
		var s = load("res://viewer/%s.gd" % file)
		_expect("%s.gd is read" % file, s != null and s.can_instantiate())
	# every crowd of the files: its people stand, and each has a clip
	var all := 0
	var empty := []
	var no_clip := {}
	var best := [0, -1]
	for e in st.toc_entries(Crowds.GROUP):
		var l: Dictionary = Crowds.layout(st, int(e.id))
		if l.bodies.is_empty():
			empty.append(String(e.name))
			continue
		all += 1
		if l.bodies.size() > best[0]:
			best = [l.bodies.size(), int(e.id)]
		for b in l.bodies:
			var k: Dictionary = l.kinds[b[0]]
			if int(k.actor.sno) != 36 and Crowds.clip_of(st, k, false)[0] <= 0:      # (36: the file's bad one)
				no_clip["%s %s" % [k.actor, k.power]] = true
	print("  crowds with people: %d; without: %s; the largest: %s of %d" % [all, empty, best[1], best[0]])
	_expect("every crowd but the file's bad one has people", all >= 25 and empty.size() <= 1)
	_expect("every one of them has a clip %s" % [no_clip.keys()], no_clip.is_empty())
	# the largest one, with its real models
	st.set_texture_max_size(16)
	var made := {}
	var t := Time.get_ticks_msec()
	var data: Dictionary = Crowds.read(st, best[1], func(app: int, _part := {}) -> PackedByteArray:
		if not made.has(app):
			made[app] = st.model_glb(app, 0, 0)
		return made[app])
	print("  read in %d ms, %d models, %d kinds" % [Time.get_ticks_msec() - t, made.size(), data.kinds.size()])
	t = Time.get_ticks_msec()
	var c = Crowds.build(data)
	root.add_child(c)
	print("  made in %d ms" % (Time.get_ticks_msec() - t))
	_expect("all its bodies are made (%d of %d)" % [c.bodies, best[0]], c.bodies == best[0] and c.not_made == 0)
	await process_frame
	t = Time.get_ticks_msec()
	c.choose()
	print("  the nearest chosen in %d ms" % (Time.get_ticks_msec() - t))
	var most: int = load("res://viewer/rules.gd").whole("crowds.most_moving", 60)
	_expect("%d of them move" % c.moving, c.moving == mini(most, c.bodies))
	var drawn := 0
	var still := 0
	var places := {}
	var skinned := true
	for k in c.kinds:
		drawn += k.near.size()
		for set in k.near.values():
			for mi in set:
				skinned = skinned and (mi.skin == null or mi.get_node_or_null(mi.skeleton) is Skeleton3D)
		_expect("the still ones of a kind are instanced (%d meshes, %d bodies)" % [k.meshes.size(), k.bodies.size()], k.many.size() == k.meshes.size())
		if not k.many.is_empty():
			var mm: MultiMesh = k.many[0][0].multimesh
			for i in mm.instance_count:      # (without a picture the engine keeps no places: all are then the same)
				if mm.get_instance_transform(i).basis.determinant() > 0.5:
					still += 1
				places[mm.get_instance_transform(i)] = true
			var tall: AABB = k.meshes.map(func(m): return m[0].get_aabb()).reduce(func(x, y): return x.merge(y))
			print("    a body's box %s, still %s" % [tall, k.many.map(func(m): return m[0].multimesh.mesh.get_aabb()).reduce(func(x, y): return x.merge(y))])
	_expect("a body is drawn once: %d move, %d stand%s" % [drawn, still, "" if places.size() > 1 else " (places not kept here)"], drawn == c.moving and (places.size() <= 1 or drawn + still == c.bodies))
	_expect("the moving ones hang on their kind's skeleton", skinned)
	c.queue_free()
	await process_frame
	print("check_crowds: %d failed" % bad)
	quit(1 if bad > 0 else 0)
