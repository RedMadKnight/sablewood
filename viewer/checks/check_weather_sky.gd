# What a weather does beside its fog (weather_sky.gd): read from the game's own records through weather.gd, and laid on a small view.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_weather_sky.gd -- <game dir> <definitions.json>
extends SceneTree

const Weather = preload("res://viewer/weather.gd")
const WeatherSky = preload("res://viewer/weather_sky.gd")

class Seen extends Node3D:
	var env_node: WorldEnvironment
	var sun: DirectionalLight3D
	var world: Node3D
	var hero: Node3D
	var ambient = null
	var area_sound = null

var _bad := 0
var _good := 0


func ok(cond: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	_good += 1 if cond else 0
	_bad += 0 if cond else 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("usage: -- <game dir> <definitions.json>")
		quit(2)
		return
	var v := Seen.new()
	root.add_child(v)
	v.env_node = WorldEnvironment.new()
	v.env_node.environment = Environment.new()
	v.add_child(v.env_node)
	v.sun = DirectionalLight3D.new()
	v.add_child(v.sun)
	v.world = Node3D.new()
	v.world.rotation.x = -PI / 2
	v.add_child(v.world)
	v.hero = Node3D.new()
	v.hero.add_child(MeshInstance3D.new())
	v.world.add_child(v.hero)

	print("clouds")
	var peaks := 270563      # weather_FracturedPeaks_physical
	var world := 69068       # Sanctuary_Eastern_Continent
	WeatherSky.learn_world(s, world)
	# by the hour its curve is highest at
	var hour := 0
	for h in 24:
		if float(Weather.read(s, peaks, h / 24.0).sky.cloud) > float(Weather.read(s, peaks, hour / 24.0).sky.cloud):
			hour = h
	print("    most of them at %d o'clock" % hour)
	var w: Dictionary = Weather.read(s, peaks, hour / 24.0)
	w["world"] = world
	var of_world: Dictionary = WeatherSky._worlds.get(world, {})
	print("    the world's: ", of_world)
	print("    the weather's: cloud %s offset %s speed %s scale %s" % [w.sky.cloud, w.sky.cloud_offset, w.sky.cloud_speed, w.sky.cloud_scale])
	var c: Dictionary = WeatherSky.clouds(w.sky, world)
	ok(float(w.sky.cloud) > 0.0 and not c.is_empty() and float(c.scale) > 0.0, "the peaks' weather has clouds over the continent")
	ok(not c.is_empty() and WeatherSky._pictures.get(int(c.a.tex)) is ImageTexture, "their picture is read")
	ok(WeatherSky.clouds(w.sky, -1).is_empty() or not (w.sky.cloud_a as Dictionary).is_empty(), "no clouds where neither names a picture")
	var fogs := {}
	Weather.apply(v, w, fogs)
	var mat: ShaderMaterial = (fogs[v] as MeshInstance3D).material_override
	ok(float(mat.get_shader_parameter("cloud_share")) > 0.0 and mat.get_shader_parameter("cloud_a") != null, "the fog's shader gets them (share %.2f)" % float(mat.get_shader_parameter("cloud_share")))
	var inside := w.duplicate(true)
	inside["underground"] = true
	Weather.apply(v, inside, fogs)
	ok(float(mat.get_shader_parameter("cloud_share")) == 0.0, "none under the ground")
	var clear := w.duplicate(true)
	clear["fogged"] = false
	Weather.apply(v, clear, fogs)
	ok((fogs[v] as MeshInstance3D).visible and float(mat.get_shader_parameter("max_opacity")) == 0.0, "without a fog the clouds are laid alone")
	ok(is_equal_approx(WeatherSky.towards(0.0, 90.0).z, 1.0), "altitude 90 is overhead")

	print("the sun's shadow, the lights of their own")
	var strengths := {}
	var with_light := {}
	var stormy := {}
	var cubes := 0
	var n := 0
	for e in s.toc_entries(47):
		var id := int(e.id)
		if n >= 260:
			break
		var r: Dictionary = Weather.read(s, int(id), 0.5)
		if r.is_empty():
			continue
		n += 1
		strengths[snappedf(float(r.sky.shadow), 0.1)] = int(strengths.get(snappedf(float(r.sky.shadow), 0.1), 0)) + 1
		if float(r.sky.lights.Hero.intensity) > 0.0 and with_light.is_empty():
			with_light = r
		if r.sky.has("lightning") and stormy.is_empty():
			stormy = r
		cubes += 1 if int(r.sky.cube) > 0 else 0
	print("    of %d weathers: shadows %s, with a table of colours %d" % [n, strengths, cubes])
	ok(strengths.size() > 1, "the sun's shadows are not equally dark everywhere")
	Weather.apply(v, with_light, fogs)
	var me = v.get_node("WeatherSky")
	var l = me._lights.get("Hero")
	ok(l != null and l.visible and l.light_cull_mask == WeatherSky.HERO_BIT, "the hero's own light falls on him alone (%.3f)" % (l.light_energy if l != null else -1.0))
	await create_timer(1.3).timeout
	ok((v.hero.get_child(0) as MeshInstance3D).layers & WeatherSky.HERO_BIT != 0, "and he is marked for it")

	print("lightning")
	ok(not stormy.is_empty(), "a weather with lightning is found")
	if not stormy.is_empty():
		var f: Dictionary = WeatherSky._flashes.get(int(stormy.sky.lightning.light), {})
		print("    ", stormy.sky.lightning, " ", f)
		ok(not f.is_empty() and not f.keys.is_empty(), "its light is read")
		var most := 0.0
		for i in 101:
			most = maxf(most, WeatherSky.flash_at(f, float(f.seconds) * i / 100.0, PackedFloat32Array()))
		ok(most > 0.0 and WeatherSky.flash_at(f, float(f.seconds) + 0.1, PackedFloat32Array()) == 0.0, "it flashes (at most %.2f) and is over" % most)
		Weather.apply(v, stormy, fogs)
		me._next = 0.01
		await create_timer(0.2).timeout
		ok(me.flashed == 1, "one comes when its time is up")
		ok(me._next <= stormy.sky.lightning.wait.x + stormy.sky.lightning.wait.y and me._next >= stormy.sky.lightning.wait.x - 0.3, "the next after the record's wait (%.1f s)" % me._next)

	print("the table of colours")
	var d: PackedByteArray = s.colour_cube(309857, WeatherSky.CUBE)
	var side := WeatherSky.CUBE
	ok(d.size() == side * side * side * 4, "a cube is made")
	var off := 0
	if d.size() == side * side * side * 4:
		for z in range(0, side, 7):
			for y in range(0, side, 7):
				for x in range(0, side, 7):
					var o := (z * side * side + y * side + x) * 4
					for k in 3:
						off = maxi(off, absi(d[o + k] - roundi([x, y, z][k] * 255.0 / (side - 1))))
	ok(off <= 2, "the one that changes nothing changes nothing (at most %d of 255)" % off)
	var skov: PackedByteArray = s.colour_cube(2275389, side)      # postfx_Athulua_battleground_day_LUT
	var mid := (32 * side * side + 32 * side + 32) * 4
	ok(skov.size() == d.size() and skov[mid] > skov[mid + 2] + 5, "another warms the grey (%s from %s)" % [skov.slice(mid, mid + 3), d.slice(mid, mid + 3)])
	ok(int(Weather.read(s, 614032, 0.5).sky.cube) == 2077659, "a film's weather names its own")
	Weather.apply(v, Weather.read(s, 614032, 0.5), fogs)
	ok(v.env_node.environment.adjustment_enabled and v.env_node.environment.adjustment_color_correction is ImageTexture3D, "and the picture goes by it")
	WeatherSky.let_go(v)
	ok(not v.env_node.environment.adjustment_enabled and v.sun.shadow_opacity == 1.0 and me._storm.is_empty(), "nothing of it stays when it is let go")
	print("check_weather_sky: %d passed, %d failed" % [_good, _bad])
	quit(0 if _bad == 0 else 1)
