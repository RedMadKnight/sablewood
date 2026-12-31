extends Node
# What the process holds, said to the log every `every` seconds (--mem-report=<s>, for checks;
# nothing here is part of the game's rules): Godot's own counters, then the textures the renderer
# found in the tree (materials, shader parameters, the interface's pictures), grouped by what
# uses them, size and format, the largest groups first. That walk over the tree holds a frame for 0.5
# to 1.2 s: with --mem-full-at=<s> it is done once, at that second of the run, and the other reports
# are the counters alone, so that one run tells the memory and the smoothness both.

var every := 10.0
var full_at := -1.0
var _left := 0.0
var _mats := {}
var reads_to := ""   # --reads-to=<folder>: the ids of the game's records read so far, a file for each run (what of the game's files is in use)
var _reads_file := ""
const GROUPS := 14   # lines of groups printed


func _process(delta: float) -> void:
	_left -= delta
	if _left > 0.0:
		return
	_left = every
	_tell_reads()
	var now := Time.get_ticks_msec() / 1000.0
	var full := full_at < 0.0
	if full_at > 0.0 and now >= full_at:
		full = true
		full_at = INF
	report("", full)


func _tell_reads() -> void:
	if reads_to == "" or Game.storage == null or not Game.storage.has_method("records_asked"):
		return
	if _reads_file == "":
		_reads_file = reads_to.path_join("reads_%s.txt" % Time.get_datetime_string_from_system().replace(":", "").replace("-", ""))
	var f := FileAccess.open(_reads_file, FileAccess.WRITE)
	if f != null:
		f.store_string(" ".join(Array(Game.storage.records_asked()).map(func(i): return str(i))))


func report(tag: String, full := true) -> void:
	var mb := 1048576.0
	print("mem report%s at %.0f s: static %.0f MB (peak %.0f), objects %d, nodes %d, orphan nodes %d, textures %.0f MB, buffers %.0f MB, video %.0f MB" % [
		(" (" + tag + ")") if tag != "" else "", Time.get_ticks_msec() / 1000.0,
		Performance.get_monitor(Performance.MEMORY_STATIC) / mb, Performance.get_monitor(Performance.MEMORY_STATIC_MAX) / mb,
		int(Performance.get_monitor(Performance.OBJECT_COUNT)), int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / mb, Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / mb,
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / mb])
	if Game.storage != null and Game.storage.has_method("memory"):
		var parted: bool = full and Game.storage.get_method_list().any(func(x): return x.name == "memory" and not (x.args as Array).is_empty())
		var m: Dictionary = Game.storage.memory(true) if parted else Game.storage.memory()
		print("mem report: process working set %.0f MB (peak %.0f), private %.0f MB; storage: combined file held %.0f MB, %d scenes, %d prop collisions (%.0f MB), %d scenes of nav cells, %d columns of the walk grid" % [
			int(m.get("working_set", 0)) / mb, int(m.get("peak_working_set", 0)) / mb, int(m.get("private", 0)) / mb,
			int(m.get("combined_cached", 0)) / mb, int(m.get("scenes", 0)), int(m.get("prop_collisions", 0)), int(m.get("prop_collision_bytes", 0)) / mb, int(m.get("nav_cell_scenes", 0)), int(m.get("nav_columns", 0))])
		if m.has("library"):
			# (the engine's counters, the library's and the pictures' are all part of what is private)
			print("mem report: our library holds %.0f MB (the most %.0f); private beside the engine's memory, ours and the video memory: %.0f MB" % [
				int(m.library) / mb, int(m.library_most) / mb,
				(int(m.get("private", 0)) - int(m.library) - Performance.get_monitor(Performance.MEMORY_STATIC) - Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / mb])
		if m.has("parts"):
			var by: Dictionary = m.parts
			var ks := by.keys()
			ks.sort_custom(func(x, y): return int(by[x]) > int(by[y]))
			print("mem report:   of the library: %s" % ", ".join(ks.map(func(k): return "%s %.0f MB" % [k, int(by[k]) / mb])))
			print("mem report:   the process: heaps %.0f MB given out of %.0f MB; private pages %.0f MB, in regions of 64 MB and more %.0f, 16 to 64 %.0f, 1 to 16 %.0f, smaller %.0f; images %.0f, mapped %.0f" % (
				["heaps", "heaps_committed", "private", "private_64mb", "private_16mb", "private_1mb", "private_small", "images", "mapped"].map(func(k): return int(m.get("process_" + k, 0)) / mb)))
	for v in get_tree().get_nodes_in_group("held_report"):
		print("mem report: %s: %s" % [v.name, v.held_report(full)])
	if not full:
		return
	# The renderer's own list of textures is not given to scripts: the textures are found by
	# walking the tree (materials of meshes, shader parameters, pictures of the interface).
	var seen := {}
	_mats = {}
	var groups := {}
	var total := 0
	# Nodes outside the tree (models kept to copy from, windows built ahead, what nobody freed):
	# their roots by script or class with the nodes under each, and their textures counted apart.
	var off := {}
	var stack: Array = [get_tree().root]
	if ClassDB.class_has_method("Node", "get_orphan_node_ids"):
		var kinds := {}
		for id in ClassDB.class_call_static("Node", "get_orphan_node_ids"):
			var o := instance_from_id(id) as Node
			if o == null or o.get_parent() != null:
				continue
			var sc: Script = o.get_script()
			var k := "%s %s" % [o.get_class(), sc.resource_path.get_file() if sc != null else ("\"%s\"" % String(o.name).rstrip("0123456789@_"))]
			var e: Array = kinds.get(k, [0, 0])
			e[0] += 1
			e[1] += _count(o)
			kinds[k] = e
			off[o] = true
		var ks := kinds.keys()
		ks.sort_custom(func(x, y): return int(kinds[x][1]) > int(kinds[y][1]))
		for i in mini(GROUPS, ks.size()):
			print("mem report:   outside the tree: %s: %d roots, %d nodes" % [ks[i], kinds[ks[i]][0], kinds[ks[i]][1]])
	# the tree's nodes first, then those outside it: a texture both use is counted with the tree's
	var roots: Array = [get_tree().root]
	roots.append_array(off.keys())
	for r in roots:
		var pre := "outside " if off.has(r) else ""
		stack = [r]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			stack.append_array(n.get_children())
			var mesh: Mesh = null
			if n is MeshInstance3D:
				mesh = (n as MeshInstance3D).mesh
				if mesh != null:
					for i in mesh.get_surface_count():
						_of_material((n as MeshInstance3D).get_surface_override_material(i), pre + "model", seen)
			elif n is MultiMeshInstance3D and (n as MultiMeshInstance3D).multimesh != null:
				mesh = (n as MultiMeshInstance3D).multimesh.mesh
			elif n is GPUParticles3D:
				_of_material((n as GPUParticles3D).process_material, pre + "effect", seen)
				for i in (n as GPUParticles3D).draw_passes:
					var dm := (n as GPUParticles3D).get_draw_pass_mesh(i)
					if dm != null:
						for k in dm.get_surface_count():
							_of_material(dm.surface_get_material(k), pre + "effect", seen)
			elif n is CPUParticles3D:
				mesh = (n as CPUParticles3D).mesh
			elif n is Decal:
				for k in [Decal.TEXTURE_ALBEDO, Decal.TEXTURE_NORMAL, Decal.TEXTURE_ORM, Decal.TEXTURE_EMISSION]:
					if (n as Decal).get_texture(k) != null:
						_note((n as Decal).get_texture(k), pre + "decal", seen)
			elif n is SpriteBase3D:
				var st = n.get("texture")
				if st is Texture:
					_note(st, pre + "sprite", seen)
			if mesh != null:
				for i in mesh.get_surface_count():
					_of_material(mesh.surface_get_material(i), pre + ("model" if not (n is CPUParticles3D) else "effect"), seen)
			if n is GeometryInstance3D:
				_of_material((n as GeometryInstance3D).material_override, pre + "model", seen)
				_of_material((n as GeometryInstance3D).material_overlay, pre + "model", seen)
			elif n is CanvasItem:
				for p in ["texture", "texture_normal", "texture_pressed", "texture_hover", "texture_under", "texture_progress", "texture_over", "icon"]:
					var v = n.get(p)
					if v is Texture:
						_note(v, pre + "ui", seen)
				_of_material((n as CanvasItem).material, pre + "ui", seen)
	for tx in seen:
		var b := _bytes(tx)
		var key := "%s %dx%d %s%s" % [seen[tx], tx.get_width(), tx.get_height(), _format(_fmt(tx)), " mips" if _mips(tx) else ""]
		var g: Array = groups.get(key, [0, 0])
		g[0] += b
		g[1] += 1
		groups[key] = g
		total += b
	var keys := groups.keys()
	keys.sort_custom(func(a, b): return int(groups[a][0]) > int(groups[b][0]))
	print("mem report: %d textures found in the tree, %.0f MB by their size and format" % [seen.size(), total / mb])
	for i in mini(GROUPS, keys.size()):
		var g: Array = groups[keys[i]]
		print("mem report:   %s: %d textures, %.0f MB" % [keys[i], g[1], g[0] / mb])


func _count(n: Node) -> int:
	var c := 1
	for ch in n.get_children():
		c += _count(ch)
	return c


func _of_material(m, kind: String, seen: Dictionary) -> void:
	if m == null or _mats.has(m):
		return
	_mats[m] = true
	if m is BaseMaterial3D:
		for slot in Game.TEXTURE_SLOTS + ["detail_albedo", "detail_normal", "heightmap_texture", "rim_texture", "subsurf_scatter_texture", "backlight_texture"]:
			var v = m.get(slot)
			if v is Texture:
				_note(v, kind, seen)
	elif m is ShaderMaterial and (m as ShaderMaterial).shader != null:
		for u in (m as ShaderMaterial).shader.get_shader_uniform_list():
			var v = (m as ShaderMaterial).get_shader_parameter(u.name)
			if v is Texture:
				_note(v, ("outside " if kind.begins_with("outside") else "") + ("terrain or shader arrays" if v is TextureLayered else "shader"), seen)
	if m is Material and (m as Material).next_pass != null:
		_of_material((m as Material).next_pass, kind, seen)


func _note(tx: Texture, kind: String, seen: Dictionary) -> void:
	if tx is AtlasTexture:
		tx = (tx as AtlasTexture).atlas
	if tx != null and not seen.has(tx):
		seen[tx] = kind


func _fmt(tx) -> int:
	if tx is ImageTexture:
		return (tx as ImageTexture).get_format()
	if tx is ImageTextureLayered:
		return (tx as ImageTextureLayered).get_format()
	return Image.FORMAT_RGBA8


func _mips(tx) -> bool:
	if tx is Texture2D or tx is TextureLayered:
		return tx.has_method("has_mipmaps") and tx.has_mipmaps()
	return false


func _bytes(tx) -> int:
	var px: int = tx.get_width() * tx.get_height()
	if tx is TextureLayered:
		px *= (tx as TextureLayered).get_layers()
	var per := 4.0
	match _fmt(tx):
		Image.FORMAT_L8, Image.FORMAT_R8: per = 1.0
		Image.FORMAT_RG8: per = 2.0
		Image.FORMAT_RGB8: per = 3.0
		Image.FORMAT_RGBAF: per = 16.0
		Image.FORMAT_RGBAH: per = 8.0
		Image.FORMAT_DXT1, Image.FORMAT_RGTC_R: per = 0.5
		Image.FORMAT_DXT3, Image.FORMAT_DXT5, Image.FORMAT_RGTC_RG, Image.FORMAT_BPTC_RGBA: per = 1.0
	return int(px * per * (1.3333 if _mips(tx) else 1.0))


static func _format(f: int) -> String:
	match f:
		Image.FORMAT_L8: return "L8"
		Image.FORMAT_R8: return "R8"
		Image.FORMAT_RG8: return "RG8"
		Image.FORMAT_RGB8: return "RGB8"
		Image.FORMAT_RGBA8: return "RGBA8"
		Image.FORMAT_RF: return "RF"
		Image.FORMAT_RGBAF: return "RGBAF"
		Image.FORMAT_RGBAH: return "RGBAH"
		Image.FORMAT_DXT1: return "DXT1"
		Image.FORMAT_DXT3: return "DXT3"
		Image.FORMAT_DXT5: return "DXT5"
		Image.FORMAT_RGTC_R: return "RGTC_R"
		Image.FORMAT_RGTC_RG: return "RGTC_RG"
		Image.FORMAT_BPTC_RGBA: return "BPTC"
	return "format %d" % f
