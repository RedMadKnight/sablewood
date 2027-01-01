# Checks the volumes of fog (fog_volumes.gd, docs/09 W12): headless, on the game's records. What they look like is not seen here.
#   godot --headless --path . --script res://viewer/checks/check_fog_volumes.gd -- <game dir> <definitions.json>
extends SceneTree

const SCENE_GROUP := 33
const TILE := "Sanctuary_Eastern_Continent_S27_W09"      # a fog over the whole of its 96 m
const Lamps := "res://viewer/lamps.gd"

var bad := 0


func _expect(what: String, ok: bool) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var Fogs = load("res://viewer/fog_volumes.gd")
	var a := OS.get_cmdline_user_args()
	var st = ClassDB.instantiate("SwStorage")
	st.open(a[0])
	st.load_definitions(a[1])
	# the records
	var read := 0
	var wrong := []
	var named := {"day": 0, "night": 0, "against": 0}
	for e in st.toc_entries(Fogs.GROUP):
		var f: Dictionary = Fogs.of_record(JSON.parse_string(st.record_json(int(e.id))))
		if f.is_empty() or (f.half as Vector3).length() <= 0.0:
			wrong.append(e.name)
			continue
		read += 1
		var n := String(e.name).to_lower()
		if n.contains("day"):
			named.day += 1
			named.against += 1 if int(f.hours) == Fogs.NIGHT else 0
		elif n.contains("night") and not n.contains("knight"):
			named.night += 1
			named.against += 1 if int(f.hours) != Fogs.NIGHT else 0
	_expect("%d fog records read, none wrong %s" % [read, wrong], read >= 65 and wrong.is_empty())
	_expect("the hours agree with the names (%s)" % named, named.day > 0 and named.night > 0 and named.against == 0)
	_expect("the shader is sound (one that is not has no parameters)", Fogs.FogShader.get_shader_uniform_list().size() >= 14)
	# the hours
	_expect("a fog of the day stands at noon, not at midnight, and in a film", Fogs.holds(Fogs.DAY, 0.5) and not Fogs.holds(Fogs.DAY, 0.0) and Fogs.holds(Fogs.DAY, -1.0))
	_expect("a fog of the night the other way", Fogs.holds(Fogs.NIGHT, 0.9) and not Fogs.holds(Fogs.NIGHT, 0.5))
	# how thick it is
	var plain := {"shape": Fogs.BOX, "inner": 0.5, "height": 1.0, "noise": 0.0, "noise_offset": 0.0, "density": 1.0, "scattering": 0.5, "absorption": 0.1}
	var ball := plain.merged({"shape": 0}, true)
	_expect("thickest within, nothing at the edge", Fogs.density_at(plain, Vector3(0.5, 0.5, 0.5)) > 0.0 and Fogs.density_at(plain, Vector3(1.0, 0.5, 0.5)) == 0.0)
	_expect("a ball has no corners, a box has", Fogs.density_at(ball, Vector3(0.9, 0.9, 0.5)) == 0.0 and Fogs.density_at(plain, Vector3(0.9, 0.9, 0.5)) > 0.0)
	_expect("it thins upwards, slower with a greater flHeightScale", Fogs.density_at(plain, Vector3(0.5, 0.5, 0.7)) < Fogs.density_at(plain, Vector3(0.5, 0.5, 0.3))
		and Fogs.density_at(plain.merged({"height": 6.0}, true), Vector3(0.5, 0.5, 0.7)) > Fogs.density_at(plain, Vector3(0.5, 0.5, 0.7)))
	_expect("without a share of noise its offset does nothing", Fogs.density_at(plain.merged({"noise_offset": -1.0}, true), Vector3(0.5, 0.5, 0.5)) == Fogs.density_at(plain, Vector3(0.5, 0.5, 0.5)))
	# a scene's own
	var id := -1
	for e in st.toc_entries(SCENE_GROUP):
		if String(e.name) == TILE:
			id = int(e.id)
	var layout: Dictionary = st.scene_layout(id)
	var fogs: Array = layout.get("fogs", [])
	_expect("%s lists its fogs (%d)" % [TILE, fogs.size()], not fogs.is_empty())
	var wide := fogs.filter(func(f): return (f.half as Vector3).x >= 47.9)
	_expect("one is half the tile wide each way from its middle (%s)" % [wide.map(func(f): return [f.position, f.half])],
		wide.any(func(f): return absf((f.position as Vector3).x - 48.0) < 0.5 and absf((f.half as Vector3).x - 48.0) < 0.5))
	var as_json: Dictionary = Fogs.of_record(JSON.parse_string(st.record_json(55638)))
	_expect("a layout's fog and a record's have the same fields", fogs.is_empty() or as_json.keys().all(func(k): return (fogs[0] as Dictionary).has(k)))
	# an actor's own: the brazier 697659 is made with 695657 (or its like) two metres up; the set 686573 stands it
	var with: Dictionary = st.marker_sets_layout(PackedInt32Array([686573]))
	var braziers: Array = (with.get("markers", []) as Array).filter(func(m): return int(m.get("sno", -1)) in [697659, 676552])
	_expect("a brazier's own fog stands over each of its markers (%d, %d fogs)" % [braziers.size(), (with.get("fogs", []) as Array).size()], not braziers.is_empty()
		and braziers.all(func(m): return (with.fogs as Array).any(func(f): return (f.position as Vector3).distance_to(m.position) < 3.0)))
	# standing in a world
	var view := SubViewport.new()
	view.own_world_3d = true
	root.add_child(view)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	view.add_child(env)
	var cam := Camera3D.new()
	view.add_child(cam)
	cam.current = true
	var world := Node3D.new()
	world.transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2), Vector3.ZERO)
	view.add_child(world)
	Fogs.set_weather(Vector3(1, 2, 0), 0.5, 1.0)
	var lay := func(at: Vector3, hours: int) -> Node3D:
		var f: Dictionary = as_json.duplicate()
		f.position = at
		f.hours = hours
		f.noise = 0.5
		var p: Node3D = Fogs.make(f)
		world.add_child(p)
		return p
	var near: Node3D = lay.call(Vector3(0, 10, 0), Fogs.ALWAYS)
	var far: Node3D = lay.call(Vector3(0, 1000, 0), Fogs.ALWAYS)
	var dark: Node3D = lay.call(Vector3(0, 10, 0), Fogs.NIGHT)
	await process_frame
	Fogs.look()
	_expect("the near one is drawn, the far one and that of the night are not", near.shown and not far.shown and not dark.shown)
	_expect("its volume is twice the marker's scale", near.volume != null and (near.volume.size as Vector3).is_equal_approx(Vector3(8, 8, 8)))
	_expect("the far ones have made nothing", far.volume == null and dark.volume == null)
	_expect("the engine's fog is on, with none of its own", env.environment.volumetric_fog_enabled and env.environment.volumetric_fog_density == 0.0)
	Fogs.set_weather(Vector3.ZERO, 0.0, 0.0)
	Fogs.look()
	_expect("at midnight that of the night is drawn", dark.shown)
	near.visible = false
	dark.visible = false
	Fogs.look()
	_expect("hidden by their conditions, the engine's fog goes off", not near.shown and not env.environment.volumetric_fog_enabled)
	near.visible = true
	Fogs.look()
	var on_again: bool = env.environment.volumetric_fog_enabled
	for p in [near, far, dark]:
		p.free()
	_expect("when the last has gone it is off", on_again and not env.environment.volumetric_fog_enabled)
	# one on a body
	var held: Node3D = Fogs.make(as_json)
	var at := [Transform3D(Basis.IDENTITY, Vector3(3, 0, 0))]
	held.follow = func(): return at[0]
	world.add_child(held)
	await process_frame
	await process_frame
	_expect("one on a body goes with it", held.position.is_equal_approx(Vector3(3, 0, 0)))
	at[0] = null
	await process_frame
	await process_frame
	_expect("and goes when the body has gone", not is_instance_valid(held))
	# the lights for the fog alone
	var lamps = load(Lamps).new()
	var lamp: Light3D = lamps.world_light({"type": 1, "affects": 6, "intensity": 100.0, "radius": 5.0, "bias": 0.0, "falloff": 0.0, "hotspot": 0.0,
		"color": Color.WHITE, "position": Vector3.ZERO, "rotation": Quaternion.IDENTITY, "fog": 2.0})
	_expect("a light for the fog alone lights no thing", lamp != null and lamp.light_cull_mask == 0 and lamp.light_volumetric_fog_energy == 2.0)
	if lamp != null:
		lamp.free()
	print("check_fog_volumes: %d failed" % bad)
	quit(1 if bad > 0 else 0)
