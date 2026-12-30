extends SceneTree
## The second reader (SwStorage.beside), on a thread of its own while the first reads: the scenes' layouts and the ground's
## pictures are those one reader gives alone, and what it costs.
##   godot --headless --path . --script res://viewer/checks/check_beside.gd -- <game folder> <definitions.json>
const WORLD := 69068
const WATERS := [402938, 393384]      # scenes whose water has triangles of its own
var failed := 0


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	failed += 0 if ok else 1


func _mark(d: Dictionary) -> int:
	return hash(var_to_bytes_with_objects(d))


func _init() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var alone = ClassDB.instantiate("SwStorage")
	alone.open(args[0])
	alone.load_definitions(args[1])
	var near: Array = alone.world_layout(WORLD).get("chunks", []).filter(func(c): return Rect2(c.position.x, c.position.y, 96, 96).grow(150).has_point(Vector2(-2040, -870)))
	var ids := near.map(func(c): return int(c.scene)) + WATERS
	var want := {}
	var layers := {}
	var cut := 0
	for id in ids:
		var l: Dictionary = alone.scene_layout(id)
		want[id] = var_to_str(l).md5_text()
		if id in WATERS:
			for t in l.get("terrains", []):
				if t.get("water", false):
					cut += 1 if t.has("triangles") else 0
					print("check:      water of %d: %d indices" % [id, (t.get("triangles", PackedInt32Array()) as PackedInt32Array).size()])
		for t in l.get("terrains", []):
			for m in t.layers:
				layers[int(m)] = true
	_say(cut > 0, "%d waters with triangles of their own among them" % cut)
	var pictures := {}
	for m in layers.keys().slice(0, 12):
		var img: Image = alone.material_color(m)
		pictures[m] = hash(img.get_data()) if img != null else 0
	# models of those scenes, the same way: one reader alone, then both at once
	var apps := {}
	for id in ids.slice(0, 3):
		var l: Dictionary = alone.scene_layout(id)
		for i in range(0, l.instances.size(), maxi(1, l.instances.size() / 12)):
			apps["%d:%d" % [l.instances[i], l.looks[i]]] = true
	var glbs := {}
	alone.set_texture_max_size(256)
	for k: String in apps:
		glbs[k] = hash(alone.model_glb(int(k.get_slice(":", 0)), 0, int(k.get_slice(":", 1))))
	alone.set_texture_max_size(0)
	var st = ClassDB.instantiate("SwStorage")
	st.open(args[0])
	st.load_definitions(args[1])
	st.toc_entries(1)
	var t0 := Time.get_ticks_usec()
	var had := OS.get_static_memory_usage()
	var free_was: int = OS.get_memory_info().get("free", 0)
	var two = st.beside()
	_say(two != null and two.beside() == null, "a second reader, made in %.2f ms, %.1f MB less free" % [(Time.get_ticks_usec() - t0) / 1000.0, (free_was - int(OS.get_memory_info().get("free", 0))) / 1048576.0])
	var got := {}
	var seen := {}
	var models := {}
	var th := Thread.new()
	th.start(func():
		for id in ids:
			got[id] = var_to_str(two.scene_layout(id)).md5_text()
		two.set_texture_max_size(0)
		for m in pictures:
			var img: Image = two.material_color(m)
			seen[m] = hash(img.get_data()) if img != null else 0
		two.set_texture_max_size(256)
		for k: String in apps:
			models[k] = hash(two.model_glb(int(k.get_slice(":", 0)), 0, int(k.get_slice(":", 1))))
		two.set_texture_max_size(0))
	# the first meanwhile: the same scenes from the other end, pictures at another size, records
	st.set_texture_max_size(64)
	var also := {}
	var back := ids.duplicate()
	back.reverse()
	for id in back:
		also[id] = var_to_str(st.scene_layout(id)).md5_text()
	var n := 0
	while th.is_alive():
		st.material_color(layers.keys()[n % layers.size()])
		var other: String = apps.keys()[-1 - n % apps.size()]
		st.model_glb(int(other.get_slice(":", 0)), 0, int(other.get_slice(":", 1)))
		n += 1
	th.wait_to_finish()
	_say(ids.size() > 3 and got == want and also == want, "%d scenes read by both at once: the layouts of one alone" % ids.size())
	_say(seen == pictures and not seen.is_empty(), "%d ground pictures at their own size while the other thread asked for %d small ones" % [seen.size(), n])
	_say(models == glbs and models.size() > 10, "%d models read by the second while the first read others: those of one alone, byte for byte" % models.size())
	print("check_beside: %d failed" % failed)
	quit(1 if failed > 0 else 0)
