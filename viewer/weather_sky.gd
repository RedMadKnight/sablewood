extends Node
## What a weather (group 47) does beside its fog and its sun's direction: the shadows of clouds, how dark the sun's shadows are, the lights on
## the hero and on his foes alone, the glow of the fog towards the sun, the colours of the whole picture, lightning. docs/14_effects.md E12.
##
## Clouds. WeatherDefinition.hOptionalWeatherFields: pathCloudShadowIntensity (0 to 1), pathCloudShadowOffset, pathCloudSpeedScalar (0.1), pathCloudScale,
##     and, where fCloudShadowTexOverride is set, tMatTexCloud and tMatTexCloud2; else those of the world: WorldDefinition.tMatTexCloud (33 of 718),
##     tMatTexCloud2, flCloudScale. A TexAnimTranslation moves them: unk_803e8a7 and unk_42b1708 are [speed, spread] along U and V.
##     HYPOTHESIS: the scale is metres for one picture and the speed pictures a second. Speed times scale comes out alike in all (4.1 x 15, 1 x 40,
##     0.35 x 100: 35 to 61, by the scalar 0.1 a wind of 3.5 to 6 m/s). HYPOTHESIS: a picture that stands still takes the world's movement.
##     HYPOTHESIS: of the sun's light there is left 1 - intensity x (1 - picture - offset).
##     OURS: laid on by the shader of the fog, which knows where each point of the picture lies, by the sun's share of the light there: it
##     darkens a lamp's light under a cloud too, a little.
## Shadows. pathDirectionalShadowIntensity (0 in 168 indoors, 1 in most): the sun's shadow. flSunRadius (0.05 to 1; 0.275 is the real sun's
##     radius in degrees): HYPOTHESIS: in degrees: the softness of its edge.
## Lights. pathHeroDirectIntensity, pathHeroDirectColor, flHeroDirectAzimuth, flHeroDirectAltitude, and the same with a 2; pathMonsterDirect...
##     HYPOTHESIS: in the sun's own unit, on the hero or on his foes alone. Not read: their falloffs by distance and height.
## Fog. pathDirectionalFogColor, pathDirectionalFogExponent, ...IntensitySunFactor, ...IntensityBias, flDirectionalFogAltitude, ...AzimuthOffset: HYPOTHESIS: the
##     fog's colour where one looks towards the sun, by the cosine to that power. Where no exponent is given it is not drawn.
## Colours. tColorCorrection: snoTexCorrectionDay, snoTexCorrectionNight (a cube of 64 x 64 x 64; 674 of 794 change nothing).
##     It is made for the light of the scene; sw_storage.cpp colour_cube makes one of it for the finished picture, as the engine asks. OURS: night from 18:00 to 6:00, as the curves are folded.
## Lightning. snoLightning (a light with its curve), tLightningDelayRange, flLightningAzimuth, flLightningAltitude: [least, spread] (4 + 46, 4.5 + 25.5, 20 + 100;
##     [355, 0]), snoThunder, flThunderDelayMax. HYPOTHESIS: there is some while pathWeatherIntensity is at pathLightningThreshold or over.

const Rules = preload("res://viewer/rules.gd")
const Reading = preload("res://viewer/reading.gd")

const HERO_BIT := 1 << 14      # ours: the render layers their own lights fall on
const FOE_BIT := 1 << 15
const CUBE := 64               # the colours of the picture, steps a side
const LIGHTS := ["Hero", "Hero2", "Monster", "Monster2"]

static var _lock := Mutex.new()
static var _pictures := {}     # texture -> ImageTexture, ImageTexture3D or null
static var _worlds := {}       # world -> {scale, a, b: {tex, move}}
static var _flashes := {}      # light -> {seconds, keys: [[time, least, most]], color}
static var _seen := {}         # weather (its merged record) already learnt, by instance


# ---------------------------------------------------------------- reading
static func _sno(v) -> int:
	return int(v.sno) if v is Dictionary and v.get("sno") != null else -1


static func _have(of: Dictionary, id) -> bool:
	_lock.lock()
	var has := of.has(id)
	_lock.unlock()
	return has


static func _got(of: Dictionary, id):
	_lock.lock()
	var v = of.get(id)
	_lock.unlock()
	return v


static func _put(of: Dictionary, id, v) -> void:
	_lock.lock()
	of[id] = v
	_lock.unlock()


## A MatTex of clouds: {tex, move} or {} for none.
static func layer(m) -> Dictionary:
	if not (m is Dictionary) or _sno(m.get("snoTex")) <= 0:
		return {}
	var move := Vector2.ZERO
	var by := Vector2.ONE
	for a in m.get("ptTexAnim", []):
		if a is Dictionary:
			by = Vector2(float(a.get("flUScale", 1.0)), float(a.get("flVScale", 1.0)))
			if a.get("unk_803e8a7") is Array and a.get("unk_42b1708") is Array:
				move = Vector2(float(a.unk_803e8a7[0]), float(a.unk_42b1708[0]))
	return {"tex": _sno(m.snoTex), "move": move, "by": by}


static func clouds_of_world(r) -> Dictionary:
	if not (r is Dictionary):
		return {}
	return {"scale": float(r.get("flCloudScale", 0.0)), "a": layer(r.get("tMatTexCloud")), "b": layer(r.get("tMatTexCloud2"))}


## Worker: the clouds over world `id`.
static func learn_world(st, id: int) -> void:
	if id <= 0 or _have(_worlds, id) or not Reading.may():
		return
	var c := clouds_of_world(JSON.parse_string(st.record_json(id)))
	_put(_worlds, id, c)
	for k in ["a", "b"]:
		_picture(st, int((c.get(k, {}) as Dictionary).get("tex", -1)))


## Worker (or the main thread while nobody reads): the pictures and the light a weather's whole record names.
static func learn(st, id: int, r: Dictionary) -> void:
	if _have(_seen, id) or not Reading.may():
		return
	_put(_seen, id, true)
	var wf: Dictionary = r.get("hOptionalWeatherFields", {})
	for k in ["tMatTexCloud", "tMatTexCloud2"]:
		_picture(st, int(layer(wf.get(k)).get("tex", -1)))
	for t in cubes_of(r):
		_cube(st, int(t))
	var light := _sno(wf.get("snoLightning"))
	if light > 0 and not _have(_flashes, light):
		_put(_flashes, light, flash_of(JSON.parse_string(st.record_json(light))))


static func cubes_of(r: Dictionary) -> Array:
	var cc = r.get("tColorCorrection")
	var f = cc.get("hOptionalColorCorrectionParamsFields") if cc is Dictionary else null
	if not (f is Dictionary):
		return [-1, -1]
	return [f.get("snoTexCorrectionDay"), f.get("snoTexCorrectionNight")].map(func(t):
		return -1 if t is Dictionary and String(t.get("name", "")) == "postfx_identity_lut" else _sno(t))


static func _picture(st, tex: int) -> void:
	if tex <= 0 or _have(_pictures, tex):
		return
	var d: Dictionary = st.texture_image(tex, 0)
	var img := Image.create_from_data(int(d.width), int(d.height), false, Image.FORMAT_RGBA8, d.rgba) if not d.is_empty() else null
	if img != null:
		img.generate_mipmaps()
	_put(_pictures, tex, ImageTexture.create_from_image(img) if img != null else null)


static func _cube(st, tex: int) -> void:
	if tex <= 0 or _have(_pictures, tex) or not st.has_method("colour_cube"):
		return
	_put(_pictures, tex, cube(st.colour_cube(tex, CUBE)))


static func cube(rgba: PackedByteArray) -> ImageTexture3D:
	var one := CUBE * CUBE * 4
	if rgba.size() != CUBE * one:
		return null
	var all: Array[Image] = []
	for z in CUBE:
		all.append(Image.create_from_data(CUBE, CUBE, false, Image.FORMAT_RGBA8, rgba.slice(z * one, (z + 1) * one)))
	var t := ImageTexture3D.new()
	return t if t.create(Image.FORMAT_RGBA8, CUBE, CUBE, CUBE, false, all) == OK else null


static func flash_of(r) -> Dictionary:
	var d = r.get("tInstanceData") if r is Dictionary else null
	var a = d.get("tStateA") if d is Dictionary else null
	if not (a is Dictionary):
		return {}
	var keys := []
	for n in (a.get("pathIntensity", {}) as Dictionary).get("ptArrayNodes", []):
		keys.append([float(n.get("tTime", 0.0)), float(n.get("tValueMin", 0.0)), float(n.get("tValueMax", 0.0))])
	var c: Array = (a.get("pathColor", {}) as Dictionary).get("ptArrayNodes", [])
	var rgb = c[0].get("tValueMin") if not c.is_empty() else null
	return {"seconds": maxf(float(d.get("nSystemDuration", 1.0)), 0.05), "keys": keys,
		"color": Color8(int(rgb[0]), int(rgb[1]), int(rgb[2])) if rgb is Array and rgb.size() >= 3 else Color.WHITE}


## What weather.gd read() puts under "sky": `r` the whole record, `at` a field of its states by name, `sample` weather.gd's.
static func read(r: Dictionary, tod: float, at: Callable, sample: Callable) -> Dictionary:
	var wf: Dictionary = r.get("hOptionalWeatherFields", {})
	var own := int(wf.get("fCloudShadowTexOverride", 0)) != 0
	var out := {"shadow": clampf(float(sample.call(wf.get("pathDirectionalShadowIntensity"), tod, 1.0)), 0.0, 1.0),
		"radius": maxf(float(wf.flSunRadius), 0.0) if wf.get("flSunRadius") != null else 0.0,
		"cloud": clampf(float(sample.call(wf.get("pathCloudShadowIntensity"), tod, 0.0)), 0.0, 1.0),
		"cloud_offset": float(sample.call(wf.get("pathCloudShadowOffset"), tod, 0.0)),
		"cloud_speed": float(sample.call(wf.get("pathCloudSpeedScalar"), tod, 0.0)),
		"cloud_scale": float(sample.call(wf.get("pathCloudScale"), tod, 0.0)),
		"cloud_a": layer(wf.get("tMatTexCloud")) if own else {}, "cloud_b": layer(wf.get("tMatTexCloud2")) if own else {}}
	var cubes := cubes_of(r)
	out["cube"] = int(cubes[0 if tod < 0.0 or tod >= 0.25 and tod < 0.75 else 1])
	var lights := {}
	for k in LIGHTS:
		var n := String(k).trim_suffix("2")
		var two := "2" if String(k).ends_with("2") else ""
		var c = sample.call(wf.get("path%sDirectColor%s" % [n, two]), tod)
		lights[k] = {"intensity": maxf(float(sample.call(wf.get("path%sDirectIntensity%s" % [n, two]), tod, 0.0)), 0.0),
			"color": Color8(int(c[0]), int(c[1]), int(c[2])) if c is Array and c.size() >= 3 else Color.WHITE,
			"azimuth": float(wf.get("fl%sDirectAzimuth%s" % [n, two], 0.0)), "altitude": float(wf.get("fl%sDirectAltitude%s" % [n, two], 45.0))}
	out["lights"] = lights
	var beam = at.call("pathDirectionalFogColor")
	var power = at.call("pathDirectionalFogExponent")
	if beam is Array and beam.size() >= 3 and power != null and float(power) > 0.0:
		out["beam"] = {"color": Color8(int(beam[0]), int(beam[1]), int(beam[2])), "power": float(power), "by_sun": float(at.call("pathDirectionalFogIntensitySunFactor", 1.0)),
			"bias": float(at.call("pathDirectionalFogIntensityBias", 0.0)), "turn": float(wf.get("flDirectionalFogAzimuthOffset", 0.0)),
			"altitude": float(wf.flDirectionalFogAltitude) if wf.get("flDirectionalFogAltitude") != null else -1.0}
	var light := _sno(wf.get("snoLightning"))
	var wait = wf.get("tLightningDelayRange")
	if light > 0 and wait is Array and wait.size() == 2 and float(wait[0]) + float(wait[1]) > 0.0 \
			and float(sample.call(wf.get("pathWeatherIntensity"), tod, 0.0)) >= float(sample.call(wf.get("pathLightningThreshold"), tod, 0.0)):
		out["lightning"] = {"light": light, "wait": _pair(wait), "azimuth": _pair(wf.get("flLightningAzimuth")), "altitude": _pair(wf.get("flLightningAltitude"), Vector2(45, 0)),
			"thunder": _sno(wf.get("snoThunder")), "late": float(wf.get("flThunderDelayMax", 0.0))}
	return out


static func _pair(v, otherwise := Vector2.ZERO) -> Vector2:
	return Vector2(float(v[0]), float(v[1])) if v is Array and v.size() == 2 else otherwise


# ---------------------------------------------------------------- laying it on
## The light's way in the scene from an azimuth and an altitude in degrees, towards where it comes from (weather.gd aim_sun).
static func towards(azimuth: float, altitude: float) -> Vector3:
	var az := deg_to_rad(azimuth + 180.0)
	var alt := deg_to_rad(altitude)
	return Vector3(cos(alt) * cos(az), cos(alt) * sin(az), sin(alt))


## The clouds in force: {share, offset, scale, a, b: {tex, move}}, {} for none. `world`: whose own count where the weather names none.
static func clouds(sky: Dictionary, world: int) -> Dictionary:
	var of = _got(_worlds, world)
	var there: Dictionary = of if of is Dictionary else {}
	var a: Dictionary = sky.get("cloud_a", {})
	var b: Dictionary = sky.get("cloud_b", {})
	if a.is_empty():
		a = there.get("a", {})
		b = there.get("b", {})
	elif a.move == Vector2.ZERO and not (there.get("a", {}) as Dictionary).is_empty():
		a = (a as Dictionary).merged({"move": there.a.move}, true)
	var scale := float(sky.get("cloud_scale", 0.0))
	if scale <= 0.0:
		scale = float(there.get("scale", 0.0))
	if a.is_empty() or scale <= 0.0 or float(sky.get("cloud", 0.0)) <= 0.0 or not Rules.flag("weather.cloud_shadows", true):
		return {}
	return {"share": float(sky.cloud), "offset": float(sky.cloud_offset), "scale": scale, "speed": float(sky.cloud_speed), "a": a, "b": b}


## The sun's part of the light where it falls. OURS: beside the ambient light alone.
static func sun_part(sun_energy: float, sun_color: Color, ambient: Color) -> float:
	var s := maxf(sun_energy, 0.0) * sun_color.get_luminance()
	return s / maxf(s + ambient.get_luminance(), 1e-5)


## `quad`: the fog before the camera (weather.gd height_fog) or null; `per`: a light's energy for each unit of a weather's intensity; `full`: the sun at which the
## fog shows its whole colour.
static func lay(v, w: Dictionary, quad: MeshInstance3D, per: float, full: float) -> void:
	var sky: Dictionary = w.get("sky", {})
	var sun: DirectionalLight3D = v.sun
	sun.shadow_opacity = float(sky.get("shadow", 1.0)) if Rules.flag("weather.shadow_strength", true) else 1.0
	sun.light_angular_distance = 2.0 * float(sky.get("radius", 0.0)) if Rules.flag("weather.soft_sun", true) else 0.0
	var e: Environment = v.env_node.environment
	var cube = _got(_pictures, int(sky.get("cube", -1))) if Rules.flag("weather.colour_cube", true) else null
	e.adjustment_enabled = cube != null
	e.adjustment_color_correction = cube
	if quad != null and v.get("world") != null:
		if _fog(v, w, sky, quad.material_override, e, sun, full) > 0.0 and not bool(w.get("fogged", false)):
			quad.visible = true      # for the clouds alone
			(quad.material_override as ShaderMaterial).set_shader_parameter("max_opacity", 0.0)
	var room: Node = v.env_node.get_parent()
	var me = room.get_node_or_null("WeatherSky")
	if me == null:
		me = load("res://viewer/weather_sky.gd").new()
		me.name = "WeatherSky"
		room.add_child(me)
	me._lay(v, sky, per)


## A film's weather is over: nothing of it stays (igc_player.gd _restore_weather).
static func let_go(v) -> void:
	lay(v, {}, null, 0.0, 1.0)


static func _fog(v, w: Dictionary, sky: Dictionary, mat: ShaderMaterial, e: Environment, sun: DirectionalLight3D, full: float) -> float:
	var c := clouds(sky, int(w.get("world", -1))) if bool(w.get("sun", false)) and not bool(w.get("underground", false)) else {}
	var one = _got(_pictures, int((c.get("a", {}) as Dictionary).get("tex", -1)))
	var share := 0.0
	var to_sun := towards(float(w.get("azimuth", 0.0)), float(w.get("altitude", 45.0)))
	if not c.is_empty() and one != null and to_sun.z > 0.05:
		share = float(c.share) * sun_part(sun.light_energy, sun.light_color, e.ambient_light_color)
		var two = _got(_pictures, int((c.b as Dictionary).get("tex", -1)))
		mat.set_shader_parameter("cloud_a", one)
		mat.set_shader_parameter("cloud_b", two)
		mat.set_shader_parameter("cloud_two", two != null)
		mat.set_shader_parameter("cloud_offset", float(c.offset))
		mat.set_shader_parameter("cloud_scale", float(c.scale))
		mat.set_shader_parameter("cloud_move", Vector4(c.a.move.x, c.a.move.y, (c.b as Dictionary).get("move", Vector2.ZERO).x, (c.b as Dictionary).get("move", Vector2.ZERO).y) * float(c.speed))
		mat.set_shader_parameter("cloud_lean", Vector2(to_sun.x, to_sun.y) / to_sun.z)
		mat.set_shader_parameter("to_scene", Projection((v.world as Node3D).global_transform.affine_inverse()))
	mat.set_shader_parameter("cloud_share", share)
	var b: Dictionary = sky.get("beam", {}) if Rules.flag("weather.fog_to_sun", true) and bool(w.get("sun", false)) else {}
	mat.set_shader_parameter("beam", clampf((float(w.get("sun_intensity", 0.0)) * float(b.by_sun) + float(b.bias)) / full, 0.0, 1.0) if not b.is_empty() else 0.0)
	if not b.is_empty():
		mat.set_shader_parameter("beam_color", b.color)
		mat.set_shader_parameter("beam_power", float(b.power))
		mat.set_shader_parameter("beam_to", ((v.world as Node3D).global_transform.basis * towards(float(w.get("azimuth", 0.0)) + float(b.turn),
			float(b.altitude) if float(b.altitude) >= 0.0 else float(w.get("altitude", 45.0)))).normalized())
	return share


# ---------------------------------------------------------------- what goes on by itself
var _view = null
var _lights := {}            # of LIGHTS -> DirectionalLight3D
var _storm := {}
var _storm_by := 0.0         # the energy of one unit of its intensity
var _next := 0.0
var _since := -1.0           # s since the flash in progress began; -1: none
var _rolls := PackedFloat32Array()
var _thunder := -1.0         # s until it is heard; -1: none
var _flash: DirectionalLight3D = null
var _speaker: AudioStreamPlayer = null
var _look := 0.0
var flashed := 0             # how many so far


func _lay(v, sky: Dictionary, per: float) -> void:
	_view = v
	var on := Rules.flag("weather.own_lights", true)
	for k in LIGHTS:
		var of: Dictionary = (sky.get("lights", {}) as Dictionary).get(k, {})
		var energy := minf(per * float(of.get("intensity", 0.0)), Rules.num("weather.own_lights_most", 0.6)) if on else 0.0
		var l: DirectionalLight3D = _lights.get(k)
		if l == null:
			if energy <= 0.001:
				continue
			l = DirectionalLight3D.new()
			l.name = "Direct" + k
			l.shadow_enabled = false
			l.light_cull_mask = HERO_BIT if String(k).begins_with("Hero") else FOE_BIT
			l.light_specular = 0.0
			add_child(l)
			_lights[k] = l
		l.visible = energy > 0.001
		if l.visible:
			l.light_color = of.color
			l.light_energy = energy
			_aim(l, v, float(of.azimuth), float(of.altitude))
	var storm: Dictionary = sky.get("lightning", {}) if Rules.flag("weather.lightning", true) else {}
	if storm.is_empty() or _storm.is_empty() or int(storm.light) != int(_storm.light):
		_next = randf() * (float(storm.wait.x) + float(storm.wait.y)) if not storm.is_empty() else 0.0
	_storm = storm
	_storm_by = per


static func _aim(l: DirectionalLight3D, v, azimuth: float, altitude: float) -> void:
	var b: Basis = (v.world as Node3D).global_transform.basis if v.get("world") != null else Basis(Vector3.RIGHT, -PI / 2)
	var d := (b * towards(azimuth, altitude)).normalized()
	l.global_transform = Transform3D(Basis.looking_at(-d, Vector3.UP if absf(d.y) < 0.99 else Vector3.FORWARD), Vector3.ZERO)


func _process(dt: float) -> void:
	if _view == null or not is_instance_valid(_view):
		return
	_look -= dt
	if _look <= 0.0:
		_look = 1.0      # ours
		_mark()
	_storm_tick(dt)


# Whom the lights of their own fall on.
func _mark() -> void:
	if (_lights.get("Hero") != null or _lights.get("Hero2") != null) and _view.get("hero") is Node3D and is_instance_valid(_view.hero):
		_bit(_view.hero, HERO_BIT)
	if _lights.get("Monster") == null and _lights.get("Monster2") == null or _view.get("ambient") == null or not is_instance_valid(_view.ambient):
		return
	for a in _view.ambient.actors:
		if a.has("fight") and not a.has("lit_own") and is_instance_valid(a.get("node")):
			a["lit_own"] = true
			_bit(a.node, FOE_BIT)


static func _bit(root: Node, bit: int) -> void:
	for g: VisualInstance3D in root.find_children("*", "GeometryInstance3D", true, false):
		g.layers |= bit


## How bright a flash is `t` s after it began. `rolls`: one number of 0 to 1 for each of its keys.
static func flash_at(f: Dictionary, t: float, rolls: PackedFloat32Array) -> float:
	var x := t / float(f.seconds)
	var keys: Array = f.keys
	if x < 0.0 or x > 1.0 or keys.is_empty():
		return 0.0
	var was := 0.0
	var at := 0.0
	for i in keys.size():
		var v := lerpf(keys[i][1], keys[i][2], rolls[i] if i < rolls.size() else 0.5)
		if x <= float(keys[i][0]):
			return v if i == 0 else lerpf(was, v, (x - at) / maxf(float(keys[i][0]) - at, 1e-5))
		was = v
		at = float(keys[i][0])
	return was


func _storm_tick(dt: float) -> void:
	if _thunder >= 0.0:
		_thunder -= dt
		if _thunder < 0.0:
			_roll_thunder()
	if _since >= 0.0:
		var f = _got(_flashes, int(_storm.get("light", -1)))
		_since += dt
		if not (f is Dictionary) or f.is_empty() or _since >= float(f.seconds):
			_since = -1.0
			_flash.visible = false
		else:
			_flash.light_energy = minf(flash_at(f, _since, _rolls) * _storm_by, Rules.num("weather.lightning_most", 2.0))
		return
	if _storm.is_empty() or _view.get("world") == null:
		return
	_next -= dt
	if _next > 0.0:
		return
	_next = float(_storm.wait.x) + randf() * float(_storm.wait.y)
	var of = _got(_flashes, int(_storm.light))
	if not (of is Dictionary) or of.is_empty():
		return
	if _flash == null:
		_flash = DirectionalLight3D.new()
		_flash.name = "Lightning"
		_flash.shadow_enabled = false
		add_child(_flash)
	_flash.light_color = of.color
	_aim(_flash, _view, _storm.azimuth.x + randf() * _storm.azimuth.y, _storm.altitude.x + randf() * _storm.altitude.y)
	_flash.light_energy = 0.0
	_flash.visible = true
	_rolls = PackedFloat32Array()
	for k in of.keys.size():
		_rolls.append(randf())
	_since = 0.0
	flashed += 1
	_thunder = randf() * float(_storm.late)
	_sound()      # (asked for ahead: it is read by the worker)


func _sound():
	var s = _view.get("area_sound")
	return s._stream(int(_storm.get("thunder", -1)), false) if s != null and is_instance_valid(s) and int(_storm.get("thunder", -1)) > 0 else null


func _roll_thunder() -> void:
	var stream = _sound() if not _storm.is_empty() else null
	if stream == null:
		return
	if _speaker == null:
		_speaker = AudioStreamPlayer.new()
		_speaker.bus = _view.area_sound.world_bus()
		add_child(_speaker)
	_speaker.stream = stream
	_speaker.play()
