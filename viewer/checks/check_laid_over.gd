# A check of the materials laid over others (docs/07_appearances.md A7d, A9ah): what of them a model keeps, how much of the skin is left by
# and by, the clock of a body that puts such a look on, and the surfaces that were white. No window: nothing is seen here.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_laid_over.gd -- <game dir> <definitions.json>
extends SceneTree

const LaidOver = preload("res://viewer/laid_over.gd")
const BodyEvents = preload("res://viewer/body_events.gd")
const GlbBlocks = preload("res://viewer/glb_blocks.gd")
var failed := 0
var s


func ok(cond: bool, what: String) -> void:
	failed += 0 if cond else 1
	print("  ok    " if cond else "  FAIL  ", what)


func _initialize() -> void:
	create_timer(100.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	await process_frame
	var args := OS.get_cmdline_user_args()
	s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check_laid_over: cannot open the game")
		quit(2)
		return
	GLTFDocument.register_gltf_document_extension(GlbBlocks.new())
	ok(preload("res://viewer/laid_over.gdshader").get_shader_uniform_list().size() > 20, "the shader can be read")
	_holy()
	# the cultist's deaths: of fire 7, of shadow 8, of poison 9 (203314)
	_dies("shadow", 203314, 8, 1, true, 5.0, 0.0)
	_dies("poison", 203314, 9, 1, false, 4.0, 0.0)
	_dies("fire", 203314, 7, 2, false, 2.0, 0.35)
	_torn()
	_clock()
	_eyes()
	_white()
	print("check_laid_over: %d failed" % failed)
	quit(1 if failed > 0 else 0)


func _scene(app: int, look: int) -> Node3D:
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_buffer(s.model_glb(app, 2, look), "", st) != OK:
		return null
	return doc.generate_scene(st) as Node3D


# The laid over materials of a model: what each says of itself, and how its mesh is made.
func _overs(scene: Node) -> Array:
	var out := []
	for m in scene.find_children("*", "MeshInstance3D", true, false):
		for i in (m as MeshInstance3D).mesh.get_surface_count():
			var own := (m as MeshInstance3D).get_active_material(i) as BaseMaterial3D
			if own != null and own.has_meta(LaidOver.META):
				out.append({"o": own.get_meta(LaidOver.META), "own": own, "mesh": m, "arrays": (m as MeshInstance3D).mesh.surface_get_arrays(i)})
	return out


static func _at(o: Dictionary, row: int, k: int, part: float) -> float:
	var n := int(o.steps)
	return float(o.rows[(row * n + roundi(part * (n - 1))) * 4 + k])


static func _pixels(t) -> Image:
	var im := (t as Texture2D).get_image().duplicate() as Image
	if im.is_compressed():
		im.decompress()
	return im


# The share of the picture that is left at that part of the time, as the shader takes it (UVs of 0 to 1).
func _left(o: Dictionary, part: float) -> float:
	var mask := _pixels(o.mask_tex)
	var noise: Image = _pixels(o.noise_tex) if o.has("noise_tex") else null
	var kept := 0
	for y in 48:
		for x in 48:
			var uv := Vector2(x + 0.5, y + 0.5) / 48.0
			var v := _pixel(mask, uv * LaidOver._pair(o.mask_scale))
			if int(o.mask_srgb) != 0:
				v = Color(v, v, v).srgb_to_linear().r
			if int(o.dissolves) == 2:
				v = lerpf(_pixel(noise, uv * LaidOver._pair(o.noise_scale)), v, _at(o, 0, 1, part))
			kept += 1 if _at(o, 0, 0, part) >= 1.0 or v < _at(o, 0, 0, part) else 0
	return kept / (48.0 * 48.0)


static func _pixel(im: Image, uv: Vector2) -> float:
	return im.get_pixel(mini(int(fposmod(uv.x, 1.0) * im.get_width()), im.get_width() - 1), mini(int(fposmod(uv.y, 1.0) * im.get_height()), im.get_height() - 1)).r


func _dies(how: String, app: int, look: int, way: int, by_place: bool, seconds: float, at_end: float) -> void:
	var scene := _scene(app, look)
	var all := _overs(scene).filter(func(x): return int(x.o.dissolves) == way) if scene != null else []
	if all.is_empty():
		ok(false, "a death of %s dissolves something of %d" % [how, app])
		return
	var o: Dictionary = all[0].o
	var left := [0.0, 0.25, 0.5, 0.75, 1.0].map(func(p): return snappedf(_left(o, p), 0.01))
	var falls := range(1, left.size()).all(func(i): return left[i] <= left[i - 1] + 0.01)
	ok(falls and left[0] > 0.2 and absf(left[-1] - at_end) < 0.12, "a death of %s takes the skin by and by: %s is left" % [how, left])
	ok(is_equal_approx(float(o.seconds), seconds) and int(o.again) == 0, "it takes the %.0f s of its record, once" % seconds)
	ok(all[0].own.albedo_texture != null and all[0].own.normal_texture != null, "the picture of the skin is that of the material under it")
	ok((int(o.by_place) != 0) == by_place, "its picture lies %s" % ("by the place on the body" if by_place else "by the mesh's own UVs"))
	if by_place:
		var v: PackedVector3Array = all[0].arrays[Mesh.ARRAY_VERTEX]
		var xy = all[0].arrays[Mesh.ARRAY_TEX_UV2]
		var z = all[0].arrays[Mesh.ARRAY_CUSTOM0]
		ok(xy is PackedVector2Array and (xy as PackedVector2Array).size() == v.size() and z is PackedFloat32Array and (z as PackedFloat32Array).size() >= v.size() * 2,
			"each vertex says where it is on the body at rest (%d)" % v.size())
		if xy is PackedVector2Array and z is PackedFloat32Array and not v.is_empty():
			var per := (z as PackedFloat32Array).size() / v.size()
			ok(Vector3(xy[5].x, xy[5].y, z[5 * per]).distance_to(v[5]) < 0.001, "and it is that place: %s, %s, %s" % [xy[5], z[5 * per], v[5]])
	scene.free()


# Holy light: its picture is of an sRGB format, its time a quarter of a second (Goatman_melee 111885, look 22).
func _holy() -> void:
	var scene := _scene(111885, 22)
	var all := _overs(scene).filter(func(x): return int(x.o.dissolves) == 1)
	ok(not all.is_empty() and int(all[0].o.mask_srgb) == 1 and _left(all[0].o, 0.0) > 0.5 and _left(all[0].o, 1.0) < 0.02 and is_equal_approx(float(all[0].o.seconds), 0.24),
		"a death by holy light begins with %.2f of the skin" % (_left(all[0].o, 0.0) if not all.is_empty() else -1.0))
	ok(not all.is_empty() and _at(all[0].o, 0, 2, 0.0) > 3.0, "and its edge shines")
	scene.free()


func _named(title: String) -> int:
	for e in s.toc_entries(57):
		if String(e.name) == title:
			return int(e.id)
	return -1


# The blast that tears the fallen's chest and arm off: its picture is black but there, and what is black stays.
func _torn() -> void:
	var scene := _scene(262510, 5)
	var all := _overs(scene).filter(func(x): return int(x.o.dissolves) == 1 and String(x.own.resource_name).ends_with("_%d" % _named("fallen_lunatic_death_suicide")))
	var left := _left(all[0].o, 1.0) if not all.is_empty() else -1.0
	ok(left > 0.8 and left < 0.99, "the lunatic's blast tears a part of it off and leaves %.2f" % left)
	ok(not all.is_empty() and _at(all[0].o, 0, 2, 0.0) == 0.0 and _at(all[0].o, 3, 0, 0.0) > _at(all[0].o, 3, 1, 0.0), "the edge is blood, and blood does not shine")
	scene.free()


func _clock() -> void:
	var body := _scene(203314, 0)
	root.add_child(body)
	var worn: Node = BodyEvents.wear(root, {"kind": "look", "seconds": 0.0}, body, _scene(203314, 8))
	var clock := worn.get_node_or_null("laid_over") if worn != null else null
	ok(clock != null, "a body that puts the look on has its clock")
	if clock == null:
		return
	var m: MeshInstance3D = clock._meshes[0]
	ok(range(m.mesh.get_surface_count()).any(func(i): return m.get_active_material(i) is ShaderMaterial), "and the dissolving shader on its skin")
	clock.step(2.0)
	ok(is_equal_approx(float(m.get_instance_shader_parameter("age")), 2.0), "the clock tells the mesh its age: %s" % m.get_instance_shader_parameter("age"))
	clock.step(4.0)
	ok(clock.is_queued_for_deletion() and float(m.get_instance_shader_parameter("age")) >= 5.0, "it stops at the end, and what it ended with stays")
	BodyEvents.take_off(body)
	ok(body.find_children("*", "MeshInstance3D", true, false).any(func(x): return x.visible and not (x in clock._meshes)), "the look taken off, the body is whole again")
	body.free()


# The swarmer's light goes out within the 0.4 s of what its look 1 lays over it (1452970).
func _eyes() -> void:
	var scene := _scene(1452970, 1)
	var all := _overs(scene).filter(func(x): return int(x.o.dissolves) == 0)
	ok(not all.is_empty() and _at(all[0].o, 2, 0, 0.0) > 0.5 and _at(all[0].o, 2, 0, 1.0) < 0.01 and _at(all[0].o, 2, 1, 1.0) < 0.01, "the light of a swarmer goes out: %s" % [
		[0.0, 0.1, 0.3, 1.0].map(func(p): return snappedf(_at(all[0].o, 2, 1, p), 0.001)) if not all.is_empty() else []])
	scene.free()


func _white() -> void:
	var seed_ := _first(1606397, 0)
	ok(seed_ != null and seed_.albedo_color.get_luminance() < 0.5 and seed_.normal_enabled, "the swarmers' seed is dark and rough: %s" % (seed_.albedo_color if seed_ != null else null))
	var brute := _scene(1456778, 4)
	var bare := 0
	var n := 0
	for m in brute.find_children("*", "MeshInstance3D", true, false):
		for i in (m as MeshInstance3D).mesh.get_surface_count():
			var b := (m as MeshInstance3D).get_active_material(i) as BaseMaterial3D
			n += 1
			bare += 1 if b != null and b.albedo_texture == null and b.albedo_color == Color.WHITE else 0
	ok(n > 0 and bare == 0, "nothing of the dead hollow brute is white (%d surfaces)" % n)
	brute.free()
	for e in s.toc_entries(9):
		if String(e.name).to_lower() in ["waterfall", "waterfall_02"]:
			var w := _first(int(e.id), 0)
			ok(w != null and w.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED, "the falling water %s is seen through" % e.name)


func _first(app: int, look: int) -> BaseMaterial3D:
	var scene := _scene(app, look)
	for m in scene.find_children("*", "MeshInstance3D", true, false) if scene != null else []:
		if (m as MeshInstance3D).mesh.get_surface_count() > 0:
			var b := (m as MeshInstance3D).get_active_material(0) as BaseMaterial3D
			scene.queue_free()
			return b
	return null
