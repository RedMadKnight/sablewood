# Checks when it rains and what it does (weather.gd, rain.gd): headless, on the game's records.
#   godot --headless --path . --script res://viewer/checks/check_rain.gd -- <game dir> <definitions.json>
extends SceneTree

var bad := 0


func _expect(what: String, ok: bool) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


func _initialize() -> void:
	_run.call_deferred()


func _curve(v) -> Dictionary:
	return {"ptArrayNodes": [{"tTime": 0.0, "tValueMin": v}]}


class Looks extends RefCounted:
	var wet := false


class Ground extends RefCounted:      # flat, half of it stone, half grass, a house in a corner
	var stone := -1
	var grass := -1
	func nav_ground(_p: Vector3):
		return 2.0
	func weather_at(p: Vector3) -> int:
		return 1 if p.x > 4.0 and p.y > 4.0 else -1
	func surface_at(p: Vector3) -> int:
		return stone if p.x < 0.0 else grass


class View extends Node3D:      # what rain.gd asks of scenes.gd
	var world := Node3D.new()
	var hero := Node3D.new()
	var particle_defs := {}
	var step_looks := Looks.new()
	var ground = null
	var area_sound = null
	var maker = load("res://viewer/scenes.gd").new()
	func _emitter(p: Dictionary) -> CPUParticles3D:
		maker.particle_defs = particle_defs
		return maker._emitter(p)      # the viewer's own: it makes none of a record that names no number


func _run() -> void:
	await process_frame
	var a := OS.get_cmdline_user_args()
	var st = ClassDB.instantiate("SwStorage")
	if a.size() < 2 or st == null or not st.open(a[0]) or not st.load_definitions(a[1]):
		print("check_rain: cannot open the game")
		quit(2)
		return
	var W = load("res://viewer/weather.gd")
	var Rain = load("res://viewer/rain.gd")
	for file in ["weather", "rain", "scenes", "prologue"]:
		var s = load("res://viewer/%s.gd" % file)
		_expect("%s.gd is read" % file, s != null and s.can_instantiate())
	# the way between the dry and the rainy fields
	_expect("half as hard, half the way", is_equal_approx(W._when(_curve(2.0), _curve(4.0), 0.5, 0.5, 0.0), 3.0))
	_expect("dry: the dry one", is_equal_approx(W._when(_curve(2.0), _curve(4.0), 0.0, 0.5, 0.0), 2.0))
	_expect("where one says nothing, the other's", is_equal_approx(W._when(null, _curve(4.0), 0.5, 0.5, 9.0), 4.0) and is_equal_approx(W._when(_curve(2.0), null, 1.0, 0.5, 9.0), 2.0) and W._when(null, null, 1.0, 0.5, 9.0) == 9.0)
	# every weather of the files
	var by := {"rain": 0, "snow": 0, "neither": 0}
	var named := {}
	var splashes := 0
	var drops := 0
	var none := 0
	for e in st.toc_entries(47):
		var w: Dictionary = W.read(st, int(e.id), 0.5)
		if w.is_empty():
			none += 1
			continue
		by["rain" if w.rain > 0.0 else "snow" if w.snow > 0.0 else "neither"] += 1
		named[String(e.name)] = w
		if w.rain > 0.0:
			splashes += 1 if w.splash.any(func(s): return s > 0) else 0
			drops += 0 if w.vfx.is_empty() else 1
	print("  %s, %d not read; of those that rain %d name splashes, %d have particles" % [by, none, splashes, drops])
	_expect("some rain, some snow, most neither", by.rain > 150 and by.snow > 30 and by.neither > by.rain * 3)
	var out: Dictionary = named.get("weather_scosglen_physical", {})
	var inside: Dictionary = named.get("weather_scosglen_physical_interior", {})
	print("  Scosglen: rain %s, splashes %s, forced %s; its inside: rain %s, forced %s, particles %s" % [out.get("rain"), out.get("splash"), out.get("force_wet"), inside.get("rain"), inside.get("force_wet"), inside.get("vfx")])
	_expect("it rains over Scosglen, with splashes on hard ground and water", float(out.get("rain", 0.0)) > 0.0 and int(out.splash[0]) > 0 and int(out.splash[1]) > 0)
	out = {}      # one that names all three
	for n in named:
		if out.is_empty() and named[n].rain > 0.0 and not named[n].vfx.is_empty() and named[n].splash.all(func(s): return s > 0):
			out = named[n]
			print("  all three: ", n)
	_expect("some name a splash for soft ground too", not out.is_empty())
	_expect("and in its houses the floor is dry", int(inside.get("force_wet", 1)) == 0 and inside.get("vfx", [1]).is_empty())
	# the grounds
	Rain.learn(st)
	var kinds := {}
	for e in st.toc_entries(43):
		(kinds.get_or_add(Rain._kinds.get(int(e.id)), []) as Array).append(String(e.name))
	print("  hard %s\n  water %s\n  soft %s\n  %s" % [kinds.get(Rain.HARD), kinds.get(Rain.WATER), kinds.get(Rain.SOFT), Rain._globals])
	_expect("stone and wood are hard, grass and dirt soft, water and mud water", "Stone" in kinds[Rain.HARD] and "Wood" in kinds[Rain.HARD]
		and "Grass" in kinds[Rain.SOFT] and "Dirt" in kinds[Rain.SOFT] and "Vegetation" in kinds[Rain.SOFT] and "Water" in kinds[Rain.WATER] and "Mud" in kinds[Rain.WATER])
	_expect("the box of the rain and how it dries are the record's", is_equal_approx(Rain._globals.high.z, 10.0) and is_equal_approx(Rain._globals.decay, 0.0025))
	# wet and dry
	var r = Rain.new()
	r._w = {"rain": 0.7}
	r.soak(0.1)
	_expect("the ground is wet when it rains", r.wet())
	r._w = {"rain": 0.0}
	r.soak(100.0)
	_expect("still wet a while after", r.wet())
	r.soak(300.0)
	_expect("then dry", not r.wet())
	r._w = {"rain": 0.0, "force_wet": 1.0}
	r.soak(0.1)
	_expect("a cave's is always wet", r.wet())
	r._w = {"rain": 0.7, "force_wet": 0.0}
	r.soak(0.1)
	_expect("a house's never", not r.wet())
	# the splashes: as many as the ground has places
	root.get_node("Game").storage = st      # (the emitter reads the record itself)
	var v := View.new()
	root.add_child(v)
	v.add_child(v.world)
	for s in out.splash:
		v.particle_defs[int(s)] = st.particle(int(s))
	r.lay(v, out)
	var got: Array = r._emitters.map(func(x): return x[0])
	_expect("an emitter for each kind of ground %s" % [got], got == [0, 1, 2])
	var some := PackedVector3Array()
	some.resize(48)
	r.spread([some, PackedVector3Array(), PackedVector3Array([Vector3.ONE])])
	print("  splashes at once: %s" % [r._emitters.map(func(x): return [x[1].amount, x[1].lifetime, x[1].emitting])])
	_expect("they fall where there is such ground, and only there", r._emitters[0][1].emitting and not r._emitters[1][1].emitting and r._emitters[2][1].emitting
		and r._emitters[0][1].amount > r._emitters[2][1].amount and r._emitters[0][1].emission_points.size() == 48)
	var flat := Ground.new()
	for e in st.toc_entries(43):
		flat.stone = int(e.id) if String(e.name) == "Stone" else flat.stone
		flat.grass = int(e.id) if String(e.name) == "Grass" else flat.grass
	v.ground = flat
	v.area_sound = flat
	var found: Array = r.find_places(v, Vector3.ZERO)
	print("  found about him: %s" % [found.map(func(x): return x.size())])
	_expect("places are found on the stone and on the grass, none in the house", found[0].size() > 20 and found[2].size() > 15 and found[1].is_empty()
		and Array(found[2]).all(func(p): return flat.weather_at(p) < 0 and p.z > 2.0))
	r.lay(v, inside)
	_expect("none in a house", r._emitters.is_empty())
	v.maker.free()
	v.queue_free()
	print("check_rain: %d failed" % bad)
	quit(1 if bad > 0 else 0)
