# The sky behind the world, the glow, the factors of a weather that lies over another, wet steps and the marks' gloss: from the game's own records.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_sky.gd -- <game dir> <definitions.json>
extends SceneTree

const Weather = preload("res://viewer/weather.gd")
const SkyLook = preload("res://viewer/sky_look.gd")
const Bloom = preload("res://viewer/bloom.gd")
const Rules = preload("res://viewer/rules.gd")

class Seen extends Node3D:
	var env_node: WorldEnvironment
	var sun: DirectionalLight3D
	var world: Node3D
	var hero = null
	var ambient = null
	var area_sound = null

class Ground:
	func surface_at(_p) -> int:
		return 2708      # Stone

var _bad := 0
var _good := 0


func ok(cond: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	_good += 1 if cond else 0
	_bad += 0 if cond else 1


func _initialize() -> void:
	_run.call_deferred()


func _named(s, name: String) -> int:
	for e in s.toc_entries(47):
		if String(e.name) == name:
			return int(e.id)
	return -1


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
	var fogs := {}

	print("-- the sky behind the town of Temis")
	var temis := _named(s, "weather_Skov_Temis_Physical")
	var noon := Weather.read(s, temis, 0.5)
	var night := Weather.read(s, temis, 0.0)
	print("     ", noon.dome)
	ok(int(noon.dome.kind) == SkyLook.KIND.COLOURS and noon.dome.top != noon.dome.rim, "its colours are the weather's, one above and one at the horizon")
	ok(noon.dome.top.b > noon.dome.top.r and float(noon.dome.top_from) > float(noon.dome.rim_to), "blue above, and it is higher up")
	ok(not noon.dome.has("clouds"), "its clouds are off in the record")
	Weather.apply(v, noon, fogs)
	var me: MeshInstance3D = v.get_node_or_null("SkyLook")
	var m: ShaderMaterial = me.material_override if me != null else null
	ok(me != null and me.visible and m.render_priority < 0, "it stands behind the world, before the fog and the water")
	ok(bool(fogs[v].material_override.get_shader_parameter("sky_there")), "the fog leaves the empty places to it")
	var day := float(m.get_shader_parameter("light"))
	ok(absf(float(m.get_shader_parameter("haze")) - float(noon.dome.haze) * float(noon.dome.fog)) < 1e-5, "its haze is the record's (%.2f)" % float(noon.dome.haze))
	Weather.apply(v, night, fogs)
	print("     light: %.2f at noon, %.2f at midnight; sun %.1f, %.1f" % [day, float(m.get_shader_parameter("light")), noon.sun_intensity, night.sun_intensity])
	var dim := noon.duplicate()
	dim["sun_intensity"] = 10.0
	ok(absf(SkyLook.lit(dim, 20.0, 0.2) - 10.0 * float(noon.dome.by_sun) / 20.0) < 1e-4 and SkyLook.lit(dim.merged({"sun": false}, true), 20.0, 0.2) == 0.2, "as bright as the sun by the record's factor, never under the least")
	var half := Weather.mix(noon, night, 0.5)
	ok(half.dome.has("top") and half.dome.kind == noon.dome.kind, "two weathers go over into each other with it")
	Weather.apply(v, half, fogs)
	var under := noon.duplicate()
	under["underground"] = true
	Weather.apply(v, under, fogs)
	ok(not me.visible and not bool(fogs[v].material_override.get_shader_parameter("sky_there")), "none under the ground")
	_as("weather.sky", false, func():
		Weather.apply(v, noon, fogs)
		ok(not me.visible, "the rule turns it off"))

	print("-- every weather")
	var kinds := {}
	var clouds := 0
	var glow := 0
	var broken := []
	var t0 := Time.get_ticks_msec()
	var modified := {}
	for e in s.toc_entries(47):
		var w := Weather.read(s, int(e.id), 0.5)
		if w.is_empty():
			continue
		var d: Dictionary = w.dome
		var k := int(d.get("kind", 0))
		kinds[k] = int(kinds.get(k, 0)) + 1
		clouds += 1 if d.has("clouds") else 0
		glow += 1 if not (w.bloom as Dictionary).is_empty() else 0
		if k == SkyLook.KIND.PICTURE and Weather.WeatherSky._got(Weather.WeatherSky._pictures, int(d.picture)) == null:
			broken.append(e.name)
		for f in Weather._modifiers(Weather._merged(s, int(e.id))):
			modified[f] = int(modified.get(f, 0)) + 1
	print("     kinds %s, clouds %d, glow %d, factors %s; %d ms" % [kinds, clouds, glow, modified, Time.get_ticks_msec() - t0])
	ok(int(kinds.get(SkyLook.KIND.COLOURS, 0)) > 650 and int(kinds.get(SkyLook.KIND.FOG, 0)) > 150 and int(kinds.get(SkyLook.KIND.PICTURE, 0)) > 10, "most have a sky: of colours, of fog, of a picture")
	ok(broken.is_empty(), "every picture of a sky is there %s" % [broken])
	ok(clouds >= 50 and clouds < 110, "clouds only where the record turns them on")
	ok(int(modified.get("tFogExponent", 0)) == 10, "ten weathers make the fog thicker")

	print("-- a weather over another")
	var tide := _named(s, "weather_Helltide_FracturedPeaks")
	var snow := _named(s, "weather_FracturedPeaks_physical")
	var alone := Weather.read(s, snow, 0.5)
	var both := Weather.read(s, tide, 0.5, snow)
	var own := Weather.read(s, tide, 0.5)
	var by := float(both.fog_exponent) / maxf(float(alone.fog_exponent), 1e-9)
	print("     fog %.5f alone, %.5f under it (x%.2f); colour %s, %s; sun %.1f, %.1f" % [alone.fog_exponent, both.fog_exponent, by, alone.fog_color, both.fog_color, alone.sun_intensity, both.sun_intensity])
	ok(by >= 0.89 and by <= 1.51, "its factor is laid on the place's own fog")
	ok(is_equal_approx(float(both.sun_intensity), float(alone.sun_intensity)) and both.azimuth == alone.azimuth, "what it does not say is the place's: the sun")
	ok(both.fog_color != alone.fog_color and not own.is_empty(), "what it says is its own: the fog's colour")
	ok(Weather.read(s, snow, 0.5).fog_exponent == alone.fog_exponent, "the place's own is as it was")

	print("-- the glow")
	var env := Environment.new()
	Bloom.lay(env, noon.bloom)
	ok(not env.glow_enabled, "off as the rules come")
	_as("weather.bloom", 0.5, func(): Bloom.lay(env, noon.bloom))
	ok(env.glow_enabled and absf(env.get_glow_level(3) - 10.0 / 24.0) < 0.001, "the record's shares: the fourth has 10 of 24 (%.3f)" % env.get_glow_level(3))

	print("-- wet steps")
	var Steps = load("res://viewer/step_sound.gd")
	var st = Steps.new()
	st.data = Steps.read(s, 176832, {})
	ok((st.data.wet as Dictionary).size() == 16, "16 kinds of ground have a wet one")
	var dry: int = st.sound_for(st.table_of("run"), st.underfoot(2708))
	st.wet = true
	var wet: int = st.sound_for(st.table_of("run"), st.underfoot(2708))
	print("     stone: %s, wet: %s" % [s.sno_info(dry).name, s.sno_info(wet).name])
	ok(dry > 0 and wet > 0 and dry != wet, "stone sounds otherwise in the rain")
	st.free()

	print("-- the marks' gloss")
	var Decals = load("res://viewer/decals.gd")
	var found := 0
	var seen := 0
	Decals.ROUGH = true
	for e in s.toc_entries(57):
		if seen >= 40:
			break
		if not String(e.name).contains("Decal"):
			continue
		var p: Dictionary = Decals._pictures(s, int(e.id))
		if not p.has("albedo"):
			continue
		seen += 1
		if p.get("orm") != null:
			found += 1
	Decals.ROUGH = false
	ok(found > seen / 2, "%d of %d marks looked at say how rough they are" % [found, seen])

	print("-- the shaders")
	for path in ["res://viewer/sky_look.gdshader", "res://viewer/height_fog.gdshader", "res://viewer/decal_patch.gdshader"]:
		ok((load(path) as Shader).get_shader_uniform_list().size() > 5, path.get_file())
	print("check_sky: %d good, %d bad" % [_good, _bad])
	quit(1 if _bad > 0 else 0)


func _as(rule: String, value, what: Callable) -> void:
	Rules.for_now(rule, value)
	what.call()
	Rules._now.erase(rule)
