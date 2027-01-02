# Plants in the wind and plants that bend (docs/09 W7j, W7k): what the records say, the numbers for the shader, a model's surfaces,
# the springs, and what a frame costs on this side of the card. No window: the picture itself is not seen here.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_plants.gd -- <game dir> <definitions.json> [appearance,...]
extends SceneTree

const Plants = preload("res://viewer/plants.gd")
const Cloth = preload("res://viewer/cloth_modifier.gd")
const Forces = preload("res://viewer/forces.gd")
const UnseenShadows = preload("res://viewer/unseen_shadows.gd")
const LaidValues = preload("res://viewer/laid_values.gd")
const PINE := 478761          # Frac_Foliage_Tree_Pine_A: SpeedTreeWind8
const OAK := 2112911          # Skov_Foliage_Tree_Oak_B: SpeedTreeWind9
const GRASS := 652038         # Frac_Foliage_Clutter_Geo_Grass_Tuft_A_Snowy
const STUMP := 121890         # ScosglenHU_Blacksmith_Tree_Stump_01: no SpeedTree
var failed := 0
var s


func ok(cond: bool, what: String) -> void:
	failed += 0 if cond else 1
	print("  ok    " if cond else "  FAIL  ", what)


func _initialize() -> void:
	create_timer(150.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	_run.call_deferred()


class Stand extends Node3D:       # a stand-in for scenes.gd: a hero, an ambient without people
	var hero: Node3D
	var ambient = null


class Man extends Node3D:
	var radius := 0.45
	var _swing := {}
	var _use := {}


func _run() -> void:
	var a := OS.get_cmdline_user_args()
	var game = root.get_node_or_null("Game")
	s = game.storage if game != null else null
	if s == null or a.size() < 2 or not s.open(a[0]) or not s.load_definitions(a[1]):
		print("  FAIL  storage")
		quit(1)
		return
	load("res://viewer/rules.gd").for_now("plants.bend", true)
	_shaders()
	var pine := Plants.read(s.record_json(PINE))
	var oak := Plants.read(s.record_json(OAK))
	var grass := Plants.read(s.record_json(GRASS))
	_records(pine, oak)
	_numbers(pine, oak, grass)
	_surfaces(a)
	_changes(pine)
	_springs()
	_bending(grass, pine)
	_in_scenes()
	_cost()
	print("check_plants: %d failed" % failed)
	quit(1 if failed > 0 else 0)


func _shaders() -> void:
	var bad := Shader.new()
	bad.code = "shader_type spatial;\nuniform float here;\nvoid fragment() { ALBEDO = vec3(here); }\n"
	var told := bad.get_shader_uniform_list().size() == 1      # (whether the engine reads shaders at all without a card)
	var wrong := Shader.new()
	wrong.code = bad.code.replace("vec3(here)", "vec3(there)")
	ok(wrong.get_shader_uniform_list().is_empty(), "the engine finds a fault in a shader without a card")
	var names := Plants.WIND_SHADER.get_shader_uniform_list().map(func(u): return u.name)
	ok(not told or ("plant_trunk" in names and "texture_albedo" in names and "plant_gust" in names), "the shader is read, with the wind's numbers (%d values%s)" % [names.size(), "" if told else "; not told without a card"])


func _records(pine: Dictionary, oak: Dictionary) -> void:
	ok(Plants.read(s.record_json(STUMP)).is_empty(), "a stump of the old kind is no plant of the wind's")
	ok(not pine.is_empty() and not pine.nine and pine.trunk.lean.size() == 20 and pine.leaf.turns.size() == 20 and not pine.has("twig"), "a pine: SpeedTreeWind8, curves of 20, one kind of branches")
	ok(not oak.is_empty() and oak.nine and oak.has("twig") and absf(oak.trunk.lean[19] - 2.094) < 0.001, "an oak: SpeedTreeWind9, two kinds, its lean in metres (%.3f)" % oak.trunk.lean[19])
	ok(pine.trunk.lean[0] == 0.0 and range(19).all(func(i): return pine.trunk.lean[i] <= pine.trunk.lean[i + 1]), "its curve begins at nothing and only rises")
	ok(pine.spring.swings == 1.0 and absf(pine.spring.loses - 0.3) < 0.001 and pine.spring.touch > 1.0, "its spring: %s" % [pine.spring])
	ok(absf(Plants.at(PackedFloat32Array([0, 1, 4]), 0.75) - 2.5) < 0.001 and Plants.at(PackedFloat32Array(), 1.0) == 0.0, "a curve between its points")


func _numbers(pine: Dictionary, oak: Dictionary, grass: Dictionary) -> void:
	var box := AABB(Vector3(-1, -1, 0), Vector3(2, 2, 5))
	var still := Plants.terms(pine, 0.0, true, box)
	ok(still.plant_trunk.x == 0.0 and still.plant_trunk.y == 0.0 and still.plant_branch.x == 0.0 and still.plant_leaf.y == 0.0 and still.plant_gust == Vector4.ZERO, "no wind, no move")
	for e in [[pine, "pine"], [oak, "oak"], [grass, "grass"]]:
		var last := -1.0
		var up := true
		for k in 11:
			var x: float = (Plants.terms(e[0], k / 10.0, true, box).plant_trunk as Vector4).x
			up = up and x >= last
			last = x
		var t := Plants.terms(e[0], 1.0, true, box)
		ok(up and last > 0.0 and last <= 0.5 * (t.plant_size as Vector4).x + 0.001, "%s: the more wind the more it leans, in full wind %.2f m at %.2f m" % [e[1], last, (t.plant_size as Vector4).x])
	var full := Plants.terms(pine, 1.0, true, box)
	ok(absf(full.plant_trunk.x - 0.1 * pine.tall) < 0.01, "the pine's lean is a share of its height (0.1 of %.2f m)" % pine.tall)
	ok(absf((Plants.terms(oak, 1.0, true, box).plant_trunk as Vector4).x - 2.094) < 0.001, "the oak's is as it stands in the record")
	ok((Plants.terms(pine, 1.0, false, box).plant_size as Vector4).w == 0.0, "what has no holes is no leaf")
	var mad := {"nine": false, "tall": 1.0, "trunk": {"lean": PackedFloat32Array([0, 50]), "sway": PackedFloat32Array([0, 50]), "turns": PackedFloat32Array([1, 1]), "late": PackedFloat32Array([0, 0]), "unlike": 1.0}, "gust": [0.0, 0.0, 0.0, 1.0, 1.0, 1.0]}
	ok((Plants.terms(mad, 1.0, true, box).plant_trunk as Vector4).x == 0.5, "a record that says 50 times its size: half of it")


func _model(app: int) -> Node3D:
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	return doc.generate_scene(st) as Node3D if doc.append_from_buffer(s.model_glb(app, 2, 0), "", st) == OK else null


func _surfaces(a: PackedStringArray) -> void:
	var tree := _model(PINE)
	var d := Plants.read(s.record_json(PINE))
	var mi: MeshInstance3D = tree.find_children("*", "MeshInstance3D", true, false)[0]
	var was: StandardMaterial3D = mi.mesh.surface_get_material(0)
	# (a layer of snow over it, as scenes.gd lays it)
	var snow := ShaderMaterial.new()
	snow.shader = load("res://viewer/layered_snow.gdshader")
	snow.set_shader_parameter("tiling", Vector2(3.0, 2.0))
	was.next_pass = snow
	var n := Plants.dress(tree, d)
	var now := mi.mesh.surface_get_material(0) as ShaderMaterial
	ok(n > 0 and now != null and now.resource_name == was.resource_name and now.get_shader_parameter("texture_albedo") == was.albedo_texture and now.get_shader_parameter("texture_normal") == was.normal_texture,
		"a model's surfaces (%d) go over, with their names and pictures" % n)
	ok(mi.mesh.get_aabb().size.x < (mi.mesh as ArrayMesh).custom_aabb.size.x, "the card is told where its points may come to")
	var over := now.next_pass as ShaderMaterial
	ok(over != null and over != snow and over.get_shader_parameter("tiling") == Vector2(3.0, 2.0) and over.shader.code.contains("plant_moved") and over.get_shader_parameter("plant_trunk") == now.get_shader_parameter("plant_trunk") and snow.shader.code.find("plant_moved") < 0,
		"the snow on it moves the same; the snow on a stone does not")
	var holed := 0
	for m in tree.find_children("*", "MeshInstance3D", true, false):
		for i in m.mesh.get_surface_count():
			if (m.mesh.surface_get_material(i) as ShaderMaterial).shader.code.contains("#define PLANT_HOLES"):
				holed += 1
	ok(holed > 0 and holed < n, "its needles have holes (%d), its trunk has none" % holed)
	ok(UnseenShadows._still(mi, mi.mesh), "its shadow may still be left out where none sees it")
	var laid := LaidValues.dressed(now, {"own": {}, "shader": ""}, {"color tint": Vector4(0.5, 1, 1, 1)})
	ok(laid is ShaderMaterial and laid.has_meta("plant") and (laid.get_shader_parameter("albedo") as Color).r < 0.8 and is_equal_approx((laid.get_shader_parameter("albedo") as Color).g, 1.0), "what a marker lays over it comes through")
	tree.free()
	# what the shader does not draw
	var odd := StandardMaterial3D.new()
	ok(Plants.can(odd), "a plain material can")
	odd.rim_enabled = true
	ok(not Plants.can(odd), "one with more than the shader draws stays as it is")
	# many plants: whether all their surfaces can
	var ids: Array = Array(a[2].split(",")).map(func(x): return int(x)) if a.size() > 2 else [149388, 652038, 451732, 1775130, 2174871, 628415, 375959, 1496151, 1694985, 1091528, 951305, 1670215, 2025720, 1051066,
		911860, 2355658, 485147, 1631642, 601836, 1255470, 2146342, 2264558, 2131809, 2163420, 2116118, 2241827, 2112420, 2229966, 1806516, 2231160]
	ok(Plants._shaders.values().all(func(x): return "plant_trunk" in x.get_shader_uniform_list().map(func(u): return u.name)), "each of the shaders made is read without a fault")
	var can := 0
	var not_ := []
	var t_read := 0
	for id in ids:
		var t0 := Time.get_ticks_usec()
		var of := Plants.read(s.record_json(id))
		t_read += Time.get_ticks_usec() - t0
		var m := _model(id)
		if m == null or of.is_empty():
			not_.append("%s: %s" % [s.sno_name(id), "no model" if m == null else "no wind"])
			continue
		var all := 0
		for x in m.find_children("*", "MeshInstance3D", true, false):
			all += x.mesh.get_surface_count()
		var got := Plants.dress(m, of)
		can += got
		if got < all:
			not_.append("%s: %d of %d" % [s.sno_name(id), got, all])
		m.free()
	print("check: %d plants, %d surfaces in %d shaders; %.1f ms to read a record, once; left: %s" % [ids.size(), can, Plants._shaders.size(), t_read / 1000.0 / ids.size(), not_])
	ok(can > 0 and not_.is_empty(), "every surface of the plants read moves")


func _changes(pine: Dictionary) -> void:
	var p := Plants.new()
	var ms := []
	for k in 40:
		ms.append(Plants.over(StandardMaterial3D.new(), pine, AABB(Vector3.ZERO, Vector3.ONE)))
	Cloth.blows = Vector3.ZERO
	p.wind(0.016)
	p.step(null, 0.016)
	Cloth.blows = Vector3(6, 0, 0)
	var frames := 0
	while frames < 200 and (frames == 0 or not p._given.is_empty()):
		p.wind(0.016)
		p.step(null, 0.016)
		frames += 1
	ok(ms.all(func(m): return (m.get_shader_parameter("plant_trunk") as Vector4).x > 0.0) and frames >= 3, "the wind gets up: all have its numbers after %d frames, some at a time" % frames)
	var had: int = p.told.given
	for k in 100:
		p.wind(0.016)
		p.step(null, 0.016)
	ok(p.told.given == had, "an even wind: no surface is touched in 100 frames")
	# the swing goes on where it is as its speed changes
	var m: ShaderMaterial = ms[0]
	var was := _turns(m)
	Cloth.blows = Vector3(9, 0, 0)
	for k in 120:
		p.wind(0.0)
		p.step(null, 0.0)
	var then := _turns(m)
	ok(was.distance_to(then) < 0.001 and (m.get_shader_parameter("plant_turns") as Vector4).x > 0.0, "more wind: no swing jumps")
	Cloth.blows = Vector3.ZERO
	for k in 120:
		p.wind(0.016)
		p.step(null, 0.016)
	ok(ms.all(func(x): return (x.get_shader_parameter("plant_trunk") as Vector4).x == 0.0), "it dies down: all stand")


func _turns(m: ShaderMaterial) -> Vector4:
	var v: Vector4 = m.get_shader_parameter("plant_at") + m.get_shader_parameter("plant_turns") * (Plants._since - float(m.get_shader_parameter("plant_since")))
	return Vector4(fposmod(v.x, 1.0), fposmod(v.y, 1.0), fposmod(v.z, 1.0), fposmod(v.w, 1.0))


func _springs() -> void:
	# let go at 0.3 m: one swing a second, and each way back e^(-2 pi z / sqrt(1 - z²)) of the one before
	var e := _spring(Vector3(0.3, 0, 0), Vector3.ZERO, Vector3.ZERO, TAU, 0.3, 1.0)
	var least := 0.0
	var at := 0.0
	for k in 120:
		e.sprung(1.0 / 120.0)
		if e.x.x < least:
			least = e.x.x
			at = (k + 1) / 120.0
	ok(least < -0.07 and least > -0.13 and absf(at - 0.52) < 0.05, "let go it swings through and back: %.3f m after %.2f s (by the formula %.3f after 0.52)" % [least, at, -0.3 * exp(-PI * 0.3 / sqrt(1.0 - 0.09))])
	for f in [[0.016, 5.0], [0.5, 0.0], [0.1, 1.0], [0.033, 0.3]]:
		var x := _spring(Vector3.ZERO, Vector3(12, 0, 0), Vector3(0.2, 0, 0), TAU * 1.5, f[1], 0.5)
		for k in 400:
			x.sprung(f[0])
		ok((x.x as Vector3).length() <= 0.5001 and (x.v as Vector3).is_finite(), "frames of %.3f s, loss %.1f: it does not run away" % [f[0], f[1]])


func _spring(x: Vector3, v: Vector3, to: Vector3, w: float, z: float, most: float) -> Plants.Bent:
	var e := Plants.Bent.new()
	e.x = x
	e.v = v
	e.to = to
	e.w = w
	e.z = z
	e.most = most
	return e


func _batch(d: Dictionary, places: Array, world: Node3D) -> MultiMeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.set_meta("plant", d)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.use_custom_data = Plants.bends(mesh)
	mm.instance_count = places.size()
	for k in places.size():
		mm.set_instance_transform(k, places[k])
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	world.add_child(node)
	return node


func _bending(grass: Dictionary, pine: Dictionary) -> void:
	var world := Stand.new()
	world.transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(5, 0, 7))      # (the game's axes laid in the engine's)
	root.add_child(world)
	var man := Man.new()
	world.hero = man
	world.add_child(man)
	var p := Plants.new()
	var places := [Transform3D(Basis.IDENTITY, Vector3(0.5, 0, 0)), Transform3D(Basis.IDENTITY, Vector3(-0.4, 0.3, 0)), Transform3D(Basis.IDENTITY, Vector3(9, 0, 0))]
	var bush := _batch(grass, places, world)
	var trees := _batch(pine, [Transform3D(Basis.IDENTITY, Vector3(0.6, 0, 0))], world)
	ok(bush.multimesh.use_custom_data and trees.multimesh.use_custom_data, "both may bend")
	var bed_of := [p.came(bush, places)]
	bed_of.append(p.came(trees, [Transform3D(Basis.IDENTITY, Vector3(0.6, 0, 0))]))
	for k in 60:
		p.wind(0.016)
		p.step(world, 0.016)
	var c: Array = range(3).map(func(k): return _push(p, bed_of[0], k))
	var away := world.basis * Vector3(1, 0, 0)
	ok(c[0].dot(away) > 0.05 and c[1].dot(away) < 0.0 and c[2] == Vector3.ZERO, "he stands in it: each leans away from him (%s, %s), the far one not" % [c[0], c[1]])
	ok(c[0].length() <= 0.4 * grass.top * grass.spring.gives + 0.001, "no farther than its record lets it")
	ok(_push(p, bed_of[1], 0) == Vector3.ZERO, "a tree does not give way to him")
	man.position = Vector3(50, 0, 0)
	var swings := 0
	var side := 1.0
	var frames := 0
	while (frames < 10 or p.told.bent > 0) and frames < 1000:
		p.wind(0.016)
		p.step(world, 0.016)
		frames += 1
		var now := _push(p, bed_of[0], 0).dot(away)
		if signf(now) == -side and absf(now) > 0.005:
			side = -side
			swings += 1
	ok(swings >= 1 and p.told.bent == 0, "he goes: it swings (%d times through), and after %.1f s nothing is reckoned any more" % [swings, frames * 0.016])
	# a blow
	man.position = Vector3.ZERO
	p.struck(man.global_position, away, 1.5)
	p.swing(0.016)
	ok(_push(p, bed_of[0], 0).dot(away) > 0.0 and _push(p, bed_of[0], 1) == Vector3.ZERO, "a blow shakes what is before him, not what is behind")
	while p.told.bent > 0:
		p.swing(0.05)
	# a blast
	var blast := Forces.from_record({"__type": "ExplosionDefinition", "eType": 0, "flFoliageScaleFactor": 1.0, "flDuration": 0.0, "pathRadius": {"tPathData": {"ptArrayNodes": [{"tTime": 0, "tValueMin": 4.0}]}}}, 1)
	var f := Forces.new()
	world.add_child(f)
	f._d = blast
	f._c = blast.curves
	f._at = Transform3D(Basis.IDENTITY, world.global_position)
	f._on_cloth_now = 200.0
	f.set_process(false)
	f.set_physics_process(false)
	Forces._living.append(f)
	p._blasts(Time.get_ticks_usec() + 100000)
	p.swing(0.016)
	ok(_push(p, bed_of[0], 0).dot(away) > 0.01 and _push(p, bed_of[0], 1).dot(away) < -0.005 and _push(p, bed_of[0], 2) == Vector3.ZERO, "a blast of 200 kg m/s, 4 m wide: away from it (%.3f m in the first frame), the far one not" % _push(p, bed_of[0], 0).length())
	blast.rec["flFoliageScaleFactor"] = 0.0
	p._bent = {}
	p._blasts(Time.get_ticks_usec() + 100000)
	ok(p._bent.is_empty(), "one whose record spares the plants (flFoliageScaleFactor 0)")
	Forces._living.erase(f)
	f.free()
	var many := PackedFloat32Array()
	many.resize(12 * 3000)
	var tw := Time.get_ticks_usec()
	Plants.wider(many, Plants.Bed.new())
	print("check: 3000 strewn plants given room, on the worker: %.1f ms" % ((Time.get_ticks_usec() - tw) / 1000.0))
	# strewn ones: twelve numbers made sixteen
	var bed := Plants.Bed.new()
	var w := Plants.wider(PackedFloat32Array([2, 0, 0, 10, 0, 2, 0, 20, 0, 0, 2, 30, 1, 0, 0, -1, 0, 1, 0, -2, 0, 0, 1, -3]), bed)
	ok(w.size() == 32 and w[3] == 10.0 and w[12] == 0.0 and w[16] == 1.0 and w[19] == -1.0 and bed.at == PackedVector3Array([Vector3(10, 20, 30), Vector3(-1, -2, -3)]) and bed.size[0] == 2.0, "strewn plants keep their places and get room for a push")
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.instance_count = 2
	mm.set_instance_custom_data(0, Color(0, 0, 0, 0))
	mm.buffer = w
	ok(mm.buffer.size() == 32, "the engine takes them so")
	world.free()


# (without a card a MultiMesh keeps nothing: what it was given is read here)
func _push(p: Plants, bed: Plants.Bed, k: int) -> Vector3:
	var e: Plants.Bent = p._bent.get(Vector2i(bed.number, k))
	return e.x if e != null else Vector3.ZERO


# The way a model goes in the viewer: read under its key, put down in a batch.
func _in_scenes() -> void:
	var sc = load("res://viewer/scenes.gd").new()
	root.get_node("Game").storage = s
	var key := "%d:0" % GRASS
	var m: Node3D = sc._model_scene(s.model_glb(GRASS, 2, 0), true, key)
	var mi: MeshInstance3D = m.find_children("*", "MeshInstance3D", true, false)[0]
	ok(Plants.is_plant(mi.mesh.surface_get_material(0)) and mi.mesh.has_meta("plant"), "scenes.gd reads a plant: its surfaces go by the wind")
	var stone: Node3D = sc._model_scene(s.model_glb(STUMP, 2, 0), true, "%d:0" % STUMP)
	ok(stone.find_children("*", "MeshInstance3D", true, false).all(func(x): return not Plants.is_plant(x.mesh.surface_get_material(0))), "what is no plant stays as it was")
	sc._stream_models[key] = m
	sc.world = Node3D.new()
	var holder := Node3D.new()
	sc.world.add_child(holder)
	root.add_child(sc.world)
	sc._place_many({"key": key, "holder": holder, "layout": {"nodes": [], "instance_nodes": {}}, "i": 0, "all": [Transform3D.IDENTITY, Transform3D(Basis.IDENTITY, Vector3(1, 0, 0))]})
	ok(holder.get_child_count() > 0 and holder.get_child(0).multimesh.use_custom_data and sc.plants.told.beds == holder.get_child_count(), "a batch of them has room for a push and is known to what bends")
	sc._stream_models = {}
	m.free()
	stone.free()
	sc.world.free()
	sc.world = null
	sc.free()


# A land as the woods of Athulua: 6000 batches, most of 1 to 20 plants, some of thousands; a hero who runs and strikes, 200 others about,
# blasts; and a part of the land that goes while another comes.
const LIMIT := 1000           # us a frame
func _land(p: Plants, world: Node3D, rec: Dictionary, rnd: RandomNumberGenerator, beds: int, big: int, mid: Vector3) -> Node3D:
	var holder := Node3D.new()
	world.add_child(holder)
	var longest := 0
	var all := 0
	for k in beds:
		var many := 3000 if k < big else rnd.randi_range(1, 20)
		var at := mid + Vector3(rnd.randf_range(-60, 60), rnd.randf_range(-60, 60), 0)
		var half := 16.0 if k < big else 8.0
		var places := range(many).map(func(_i): return Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * rnd.randf_range(0.8, 1.3)), at + Vector3(rnd.randf_range(-half, half), rnd.randf_range(-half, half), 0)))
		var node := _batch(rec, places, holder)
		if k < big:      # (strewn: made on the worker)
			var bed := Plants.Bed.new()
			bed.node = weakref(node)
			bed.d = rec
			for i in many:
				bed.add(places[i].origin, places[i].basis.x.length())
			p.came_bed(bed)
			continue
		var t := Time.get_ticks_usec()
		p.came(node, places)
		t = Time.get_ticks_usec() - t
		all += t
		longest = maxi(longest, t)
	print("check: %d batches come: %.1f us each, the longest %d" % [beds, all / float(beds - big), longest])
	return holder


class Crowd extends Node3D:
	var actors := []


func _cost() -> void:
	var grass := Plants.read(s.record_json(GRASS))
	var world := Stand.new()
	world.transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3.ZERO)
	root.add_child(world)
	world.hero = Man.new()
	world.add_child(world.hero)
	var crowd := Crowd.new()
	world.add_child(crowd)
	world.ambient = crowd
	var rnd := RandomNumberGenerator.new()
	rnd.seed = 1
	for k in 200:
		var n := Node3D.new()
		world.hero.add_child(n) if k < 6 else crowd.add_child(n)      # (six go with him)
		n.position = Vector3(rnd.randf_range(-6, 6), rnd.randf_range(-6, 6), 0) if k < 6 else Vector3(rnd.randf_range(-60, 60), rnd.randf_range(-60, 60), 0)
		crowd.actors.append({"node": n, "speed": 1.2, "radius": 0.5})
	var p := Plants.new()
	var old := _land(p, world, grass, rnd, 3000, 10, Vector3.ZERO)
	_land(p, world, grass, rnd, 3000, 10, Vector3.ZERO)
	var took := []
	var frame := func():
		var t := Time.get_ticks_usec()
		p.step(world, 0.016)
		took.append(Time.get_ticks_usec() - t)
	while (not p._waiting.is_empty() or not p._aside.is_empty()) and took.size() < 20000:
		frame.call()
	_told("they go onto the ground's squares (%d squares)" % p._ground.size(), took)
	var plants := 0
	for sq in p._ground.values():
		plants += sq.at.size()
	took.clear()
	var blast := Forces.from_record({"__type": "ExplosionDefinition", "eType": 0, "flFoliageScaleFactor": 1.0, "flDuration": 0.0, "pathRadius": {"tPathData": {"ptArrayNodes": [{"tTime": 0, "tValueMin": 6.0}]}}}, 1)
	var f := Forces.new()
	world.add_child(f)
	f._d = blast
	f._c = blast.curves
	f.set_process(false)
	f.set_physics_process(false)
	Forces._living.append(f)
	var walkers := 0
	p.told.rounds = 0
	for k in 1200:
		world.hero.position += Vector3(0.07, 0.04, 0) * (1.0 if k < 600 else -1.0)
		f._at = Transform3D(Basis.IDENTITY, world.hero.global_position + Vector3(3, 0, 0))
		f._on_cloth_now = 200.0 if k % 40 == 0 else 0.0
		if k % 50 == 0:
			world.hero._swing = {"t": 1.0}
			world.hero._use = {"hit_at": 0.1, "reach": 2.0}
		frame.call()
		walkers = maxi(walkers, p._by_him.size() + 1)
	_told("6000 batches (%d plants), %d walkers, blows and blasts, at most %d in motion" % [plants, walkers, p.told.most], took)
	print("check: all walkers gone by %d times in these %.0f s" % [p.told.rounds, 1200 * 0.016])
	ok(p.told.rounds >= 90, "five times a second at least")
	ok(walkers == 7 and p.told.most == 48, "all seven are gone by, and as many are in motion as may be")
	took.sort()
	ok(took[1187] < LIMIT, "99 frames of 100 stay under a millisecond")
	# the looks give what a look at every plant gives
	p._bent = {}
	var him: Vector3 = world.hero.global_position
	var near := 0
	for sq in p._ground.values():
		near += _touched(sq, him)
	var got := 0
	for sq in p._about(him, 0.45):
		got += _touched(sq, him)
	ok(near > 0 and got == near, "a look by the squares misses none of the %d plants he touches" % near)
	f._on_cloth_now = 0.0
	Forces._living.erase(f)
	# a part of the land goes, another comes
	old.free()
	var new := _land(p, world, grass, rnd, 1500, 5, Vector3(30, 0, 0))
	took.clear()
	for k in 3000:
		world.hero.position += Vector3(0.05, 0, 0) * (1.0 if k % 1000 < 500 else -1.0)
		frame.call()
	_told("a half of them goes, 1500 come", took)
	took.sort()
	ok(took[2970] < LIMIT, "99 frames of 100 stay under a millisecond there too")
	# (the work is measured out by the clock: a busy computer gets less of it done a frame)
	for k in 30000:
		if p._waiting.is_empty() and p._stale.is_empty():
			break
		frame.call()
	ok(p._waiting.is_empty() and p._stale.is_empty() and p._ground.values().all(func(sq): return sq.n.size() > 0 and sq.bed.all(func(x): return x.node.get_ref() != null)), "those gone have left the squares (%d beds wait, %d squares are to be put in order)" % [p._waiting.size(), p._stale.size()])
	new.free()
	world.free()


func _touched(sq: Plants.Square, him: Vector3) -> int:
	return range(sq.at.size()).filter(func(i): return Vector2(sq.at[i].x - him.x, sq.at[i].z - him.z).length() < sq.reach[i] + 0.45).size()


func _told(what: String, took: Array) -> void:
	var t := took.duplicate()
	t.sort()
	var all: int = t.reduce(func(x, y): return x + y, 0)
	print("check: %s: %d frames, %.3f ms each, half under %.3f, 99 of 100 under %.3f, 999 of 1000 under %.3f, the longest %.3f; %d over 1 ms" % [what, t.size(), all / 1000.0 / t.size(), t[t.size() / 2] / 1000.0,
		t[int(t.size() * 0.99)] / 1000.0, t[int(t.size() * 0.999)] / 1000.0, t[-1] / 1000.0, t.filter(func(x): return x > LIMIT).size()])
