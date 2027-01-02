# A check of what markers lay over materials (docs/09_world.md W3x; laid_values.gd) and of the weathers' groups of lights (W7i;
# weather.gd light_groups, lamps.gd). No window.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_laid_values.gd -- <game dir> <definitions.json>
extends SceneTree

const LaidValues = preload("res://viewer/laid_values.gd")
const Lamps = preload("res://viewer/lamps.gd")
const Weather = preload("res://viewer/weather.gd")
var failed := 0
var s


func ok(cond: bool, what: String) -> void:
	failed += 0 if cond else 1
	print("  ok    " if cond else "  FAIL  ", what)


func near(a: float, b: float) -> bool:
	return absf(a - b) < 0.005


func _initialize() -> void:
	create_timer(110.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	await process_frame
	_by_hand()
	_surfaces()
	_lights()
	var args := OS.get_cmdline_user_args()
	s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check_laid_values: cannot open the game")
		quit(2)
		return
	_records(args.slice(2))
	print("check_laid_values: %d failed" % failed)
	quit(1 if failed > 0 else 0)


func _by_hand() -> void:
	var by_day := {"_Alpha Brightness Global": {"value": 9.0, "times": PackedFloat32Array([0.0, 0.5]), "values": [0.2, 1.0], "by_day": true},
		"Color Global Tint": {"value": Vector4(1, 1, 1, 1), "group": 2}}
	ok(near(LaidValues.now(by_day, 0.25)["Alpha Brightness Global"], 0.6) and near(LaidValues.now(by_day, 0.75)["Alpha Brightness Global"], 0.6)
		and near(LaidValues.now(by_day)["Alpha Brightness Global"], 0.2), "a curve goes by the hour, there and back; without one its first key")
	var red: Vector4 = LaidValues.now(by_day, 0.0, {2: {"material": Color(1, 0, 0)}})["Color Global Tint"]
	ok(red == Vector4(1, 0, 0, 1) and LaidValues.now(by_day, 0.0, {3: {"material": Color(1, 0, 0)}})["Color Global Tint"] == Vector4.ONE, "a value of a light group takes the weather's colour of that group")
	ok(LaidValues.changes(by_day) and not LaidValues.changes({"a": {"value": 1.0}}), "what changes is told from what stays")
	var c := LaidValues.of_sprite({"Color Global Tint": [0.5, 0.5, 0.5, 1.0], ALPHA: 0.5}, {"Color Global Tint": Vector4(0.25, 0.0, 0.0, 1), ALPHA: 0.25, "Emissive": 3.0}, false)
	ok(near(c.r, 0.5) and c.g == 0.0 and near(c.a, 0.5), "a picture: the laid hue, half as bright and as dense as its own (%s)" % c)
	ok(near(LaidValues.of_sprite({}, {"Emissive": 3.0}, true).r, 3.0) and LaidValues.of_sprite({}, {"Emissive": 300.0}, true).r == LaidValues.MOST, "a glow counts where the picture adds, and has its limit")
	ok(LaidValues.of_sprite({}, {ALPHA: -22.0}, true).a == 0.0, "an alpha below nothing is nothing")
	var d := LaidValues.of_decal({"Alpha Multipler": 0.5, "HSV_Value": -0.25}, {"HSV_Value": 0.2, "color tint": Vector4(0.5, 1, 1, 1)}, Color(0.4, 0.2, 0.1))
	ok(near(d.a, 0.5) and near(d.r, 0.6) and near(d.g, 1.2), "a decal: the laid value, else the material's own (%s)" % d)
	var grey := LaidValues.turned(Vector3(0.4, 0.2, 0.1), 0.0, -1.0, 0.0) * Vector3(0.4, 0.2, 0.1)
	ok(near(grey.x, grey.y) and near(grey.y, grey.z), "a saturation of -1 makes the mean colour grey")
	var blue := LaidValues.turned(Vector3(0.5, 0.1, 0.1), 2.0 / 3.0, 0.0, 0.0) * Vector3(0.5, 0.1, 0.1)
	ok(near(blue.z, 0.5) and near(blue.x, 0.1), "two thirds of a turn take red to blue (%s)" % blue)
	var img := Image.create(64, 64, true, Image.FORMAT_RGBA8)
	img.fill(Color(1, 0, 0, 0.5))
	img.generate_mipmaps()
	ok(near(LaidValues.mean_of(img).r, 1.0) and near(LaidValues.mean_of(img).g, 0.0), "the mean of a picture")
	img.compress(Image.COMPRESS_S3TC)
	ok(not img.is_compressed() or near(LaidValues.mean_of(img).r, 1.0), "and of one in blocks")

const ALPHA := "Alpha Brightness Global"


func _surfaces() -> void:
	LaidValues._own[7] = {"own": {"Color Global Tint": [0.5, 0.5, 0.5, 1.0], "emissive multiplier": 2.0}, "shader": "environment_pbr"}
	LaidValues._own[8] = {"own": {ALPHA: 0.5}, "shader": "vfx_actor_blend_uber_unlit"}
	var plain := StandardMaterial3D.new()
	plain.resource_name = "material_7"
	plain.emission_enabled = true
	plain.albedo_color = Color(0.5, 0.5, 0.5).linear_to_srgb()
	var fx := StandardMaterial3D.new()
	fx.resource_name = "material_8"
	var mesh := ArrayMesh.new()
	for m in [plain, fx]:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, BoxMesh.new().get_mesh_arrays())
		mesh.surface_set_material(mesh.get_surface_count() - 1, m)
	var laid := {"Color Global Tint": {"value": Vector4(1, 0.25, 0.25, 1)}, "emissive multiplier": {"value": 4.0}, ALPHA: {"value": 1.0}}
	var v := LaidValues.new()
	var a := MeshInstance3D.new()
	a.mesh = mesh
	var b := MeshInstance3D.new()
	b.mesh = mesh
	var many := MultiMeshInstance3D.new()
	many.multimesh = MultiMesh.new()
	many.multimesh.mesh = mesh
	for n in [a, b, many]:
		root.add_child(n)
		v.add(n, laid)
	v.step(null, {7: 0, 8: 2})
	ok(v.count().waiting == 3 and a.get_surface_override_material(0) == null, "a thing waits till its effect has its own material")
	var glow := ShaderMaterial.new()
	glow.shader = preload("res://viewer/vfx_blend_unlit.gdshader")
	glow.resource_name = "material_8"
	glow.set_shader_parameter("tint", Vector4(0.5, 0.5, 0.5, 1))
	glow.set_shader_parameter("alpha_brightness", 0.5)
	for n in [a, b]:
		n.set_surface_override_material(1, glow)
	for k in 3:
		v.step(null, {7: 0, 8: 2})
	var got := a.get_surface_override_material(0) as StandardMaterial3D
	ok(got != null and near(got.albedo_color.srgb_to_linear().r, 1.0) and near(got.albedo_color.srgb_to_linear().g, 0.25) and near(got.emission_energy_multiplier, 2.0)
		and near(plain.albedo_color.srgb_to_linear().r, 0.5), "a surface gets the laid tint and glow for its own; the shared material stays")
	var shown := a.get_surface_override_material(1) as ShaderMaterial
	ok(shown != glow and near(shown.get_shader_parameter("alpha_brightness"), 1.0) and (shown.get_shader_parameter("tint") as Vector4).is_equal_approx(Vector4(1, 0.25, 0.25, 1)), "so does an effect's")
	ok(is_same(a.get_surface_override_material(0), b.get_surface_override_material(0)), "two things of one marker's values share the copy")
	ok(v.count().waiting == 1 and many.multimesh.mesh == mesh, "the many still wait")
	(many.multimesh.mesh as Mesh).surface_set_material(1, glow)
	v.step(null, {7: 0, 8: 2})
	ok(v.count().waiting == 0 and many.multimesh.mesh != mesh and is_same(many.multimesh.mesh.surface_get_material(0), got), "a batch gets a mesh of its own")
	# one that goes by the weather
	var c := MeshInstance3D.new()
	c.mesh = mesh
	root.add_child(c)
	v.add(c, {"Color Global Tint": {"value": Vector4.ONE, "group": 3}}, true)
	v.step(null, {})
	v.set_weather(0.5, {3: {"material": Color(0, 1, 0)}})
	v.step(null, {})
	ok((c.get_surface_override_material(0) as StandardMaterial3D).albedo_color.r < 0.01 and v.count().turning == 1, "the weather's colour comes over it")
	v.set_weather(0.5, {})
	v.step(null, {})
	ok((c.get_surface_override_material(0) as StandardMaterial3D).albedo_color.r > 0.9, "and goes with that weather")
	for n in [a, b, many, c]:
		n.free()
	_by_keys(mesh)


# A film's keys on an object: a glow from 2 to 4 in a second, a colour for one material alone.
func _by_keys(mesh: Mesh) -> void:
	var body := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	body.add_child(mi)
	root.add_child(body)
	var keys := LaidValues.keys_of([{"__type": "EffectGroupMaterialValueKeyData", "eEffectGroupKeyDataType": 0, "snoMaterialValue": {"sno": 138947, "name": "emissive multiplier"}, "snoMaterialFilter": null,
			"arKeyItems": [{"flTime": 0.0, "flValue": 2.0}, {"flTime": 1.0, "flValue": 4.0}]},
		{"__type": "EffectGroupMaterialValueKeyData", "eEffectGroupKeyDataType": 2, "snoMaterialValue": {"sno": 151905, "name": "Color Global Tint"}, "snoMaterialFilter": {"sno": 8},
			"arKeyItems": [{"flTime": 0.0, "flValue": 0.0, "rgbaColor": [255, 0, 0, 255]}]},
		{"__type": "EffectGroupPositionXKeyData", "arKeyItems": [{"flTime": 0.0, "flValue": 2.0}]}], 10.0)
	ok(keys.size() == 2, "the values among an object's keys")
	LaidValues.play_keys(null, body, keys, 10.0)
	var first := mi.get_surface_override_material(0)
	ok(first == null and mi.get_surface_override_material(1) != null, "its own glow: nothing to lay; the colour goes to the one material")
	LaidValues.play_keys(null, body, keys, 10.5)
	ok(near((mi.get_surface_override_material(0) as StandardMaterial3D).emission_energy_multiplier, 1.5), "halfway half as much more")
	ok(LaidValues.play_keys(null, body, keys, 12.0) > 0 and LaidValues.play_keys(null, body, keys, 13.0) == 0, "past the last key it holds, and nothing is made")
	LaidValues.end_keys(body)
	ok(mi.get_surface_override_material(0) == null and mi.get_surface_override_material(1) == null and not mi.has_meta("keyed_from"), "after the film all is as it was")
	body.free()


func _lights() -> void:
	var l := {"type": 1, "position": Vector3.ZERO, "rotation": Quaternion.IDENTITY, "color": Color.WHITE, "intensity": 100.0, "radius": 10.0,
		"falloff": 0.785, "hotspot": 0.26, "exponent": 8.0, "bias": 0.0, "affects": 0, "sno": 1, "condition": -1}
	var lamps := Lamps.new()
	var lone := lamps.world_light(l) as OmniLight3D
	var key := lamps.world_light(l.merged({"group": 1})) as OmniLight3D
	lamps.set_weather(0.0, 0.5)
	lamps.tick(0.1, Vector3.ZERO)
	var full := key.light_energy
	ok(near(full, lone.light_energy) and full > 0.0, "a light of a group is as another, where the weather says nothing")
	lamps.set_weather(0.0, 0.5, {1: {"scale": 0.0, "color": Color.RED, "fog": 2.0, "radius": 4.0}})
	lamps.tick(0.1, Vector3.ZERO)
	ok(key.light_energy == 0.0 and key.light_color == Color.RED and key.light_volumetric_fog_energy == 2.0 and key.omni_range == 4.0 and near(lone.light_energy, full), "the weather's scale, colour, fog and radius go to its group alone")
	lamps.set_weather(0.0, 0.5, {})
	lamps.tick(0.1, Vector3.ZERO)
	ok(near(key.light_energy, full) and key.light_color == Color.WHITE and key.omni_range == 10.0, "and leave it with that weather")
	lone.free()
	key.free()


# The records: a layout's markers, and the weathers' groups. Further arguments: marker sets to count in.
func _records(more: PackedStringArray) -> void:
	var sets := PackedInt32Array()
	for a in more:
		sets.append(int(a))
	if sets.is_empty():
		sets = PackedInt32Array([69112, 2301380, 2523551])      # (a hall's clouds, crystals with a tint, things with a brightness)
	var at := Time.get_ticks_msec()
	var l: Dictionary = s.marker_sets_layout(sets)
	var effects: Array = (l.get("particles", []) as Array).filter(func(p): return p.has("laid"))
	var decals: Array = (l.get("markers", []) as Array).filter(func(m): return m.has("laid"))
	var names := {}
	for list in [effects.map(func(p): return p.laid), decals.map(func(m): return m.laid), (l.get("instance_laid", {}) as Dictionary).values()]:
		for x: Dictionary in list:
			for k in x:
				names[k] = names.get(k, 0) + 1
	print("check: sets %s: %d of %d pictures, %d decals, %d of %d things have laid values, %d ms: %s" % [sets, effects.size(), (l.get("particles", []) as Array).size(), decals.size(),
		(l.get("instance_laid", {}) as Dictionary).size(), (l.get("instances", []) as PackedInt32Array).size(), Time.get_ticks_msec() - at, names])
	ok(not (effects.is_empty() and decals.is_empty() and (l.get("instance_laid", {}) as Dictionary).is_empty()), "the layout says what its markers lay over their effects")
	ok(effects.all(func(p): return (p.laid as Dictionary).values().all(func(x): return x.value is float or x.value is Vector4)), "each a number or four")
	_things(l)
	# 1752793: a weather whose groups 1 and 2 have a scale of a curve, 1 to 16
	var w: Dictionary = Weather.read(s, 1752793, 0.25)
	print("check: weather 1752793 groups ", w.get("groups"))
	ok((w.get("groups", {}) as Dictionary).has(1) and float(w.groups[1].get("scale", 0.0)) > 1.0, "a weather's word on a group of lights")


# The things of a layout that have laid values: their models are made and dressed as a scene does it.
func _things(l: Dictionary) -> void:
	var over: Dictionary = l.get("instance_laid", {})
	if over.is_empty():
		return
	GLTFDocument.register_gltf_document_extension(preload("res://viewer/glb_blocks.gd").new())
	var v := LaidValues.new()
	var done := {}
	var named := {}
	for i in over:
		var key := "%d:%d:%d" % [l.instances[i], l.looks[i], hash(over[i])]
		if done.has(key) or done.size() >= 12:
			continue
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_buffer(s.model_glb(l.instances[i], 2, l.looks[i]), "", st) != OK:
			continue
		var n := doc.generate_scene(st)
		root.add_child(n)
		var before := v.laid_on
		v.add(n, over[i], true)
		for k in 40:
			v.step(s, {})
		done[key] = v.laid_on - before
		for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
			for k in mi.get_surface_override_material_count():
				var now := mi.get_surface_override_material(k) as BaseMaterial3D
				if now != null:
					var was := mi.mesh.surface_get_material(k) as BaseMaterial3D
					named["%s: %s to %s" % [(over[i] as Dictionary).keys(), was.albedo_color.to_html(), now.albedo_color.to_html()]] = true
		n.free()
	print("check: %d kinds of things with laid values: %s; %s; %s" % [done.size(), done, v.count(), named.keys().slice(0, 8)])
	ok(v.count().waiting == 0 and v.laid_on > 0, "the things' surfaces take the laid values")
