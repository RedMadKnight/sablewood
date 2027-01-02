extends RefCounted
## The sky of a weather (group 47), seen where the world ends. docs/14_effects.md E13.
##
## Which. hOptionalWeatherFields.snoSkyboxActor -> the actor's snoAppearance -> the material of its first look whose shader is a sky's. Of 1,333
##     weathers, with their parents' fields, 1,126 name one of 26 actors, 828 of them Skybox_Generic. By the shader of that material:
##     - sky_bg (and its kin: sky, IGC_sla_sky_bg, sky_blizzcon2019): a ball with no picture; its colours are the weather's own, tSkyColorSettings;
##     - sky_bg_fogged (Skybox_Generic_Fogged, 170): the fog alone. HYPOTHESIS by the name and its values, all 0;
##     - lighting_lookdev_HDRI_01_ShadMap: a ball with a picture of the whole sky. Measured on all four such models: u is the azimuth / 360 degrees + 0.7,
##       v goes from the top to the bottom with the altitude;
##     - sky_goldenimage_color: plain white.
##     The material's values: "Env Distance Fog Effect" (0, 0.26, 1): HYPOTHESIS: times the haze, 1 where it is not named; "Sky Color Final
##     Multiplier" (0.32 in one): times the colours.
## Colours. tSkyColorSettings.hOptionalSkyColorSettingsFields. HYPOTHESIS: unk_1030fe1 is the colour above and unk_73771e7 the one at the horizon (in
##     the lands by the sea the first is the blue and the second nearly the sun's colour); unk_cb0e626 (0 to 90, mostly 90) and unk_d4fb023 (-20 to 8,
##     mostly 8) the degrees over the horizon where the first is whole and the second ends; pathSunIntensityFactor (0 to 10) how the sun's strength
##     lights them, as pathFogIntensitySunFactor does for the fog; pathHaze (0 to 1) the fog's share of them.
##     fOverrideSunDiskPosition with flSunDiskAzimuth, flSunDiskAltitude: where the disk stands, else where the light comes from. Its size: flSunRadius in
##     degrees, 0.275 (the real sun's) where none is given. Not known: unk_467a561 (0 to 1), unk_f811b71 (0 to 0.1).
## Stars. tStarsSettings: flStarsBrightness, flStarsDensity, flStarsScale. OURS: how they are strewn, and that the light of the day drowns them.
## Clouds. tVolumetricCloudSettings, only where bEnabled is 1 (109 weathers: 80 of films, the others far views, talks and menus). OURS: one thin
##     sheet in place of a volume: on a ball of flCloudShellInnerRadius, flCloudStartingHeight over it; snoTexWeatherData covers all of it that is seen
##     (HYPOTHESIS), pathCoverageBias more of it, pathExtinction how thick, flCloudIntensity how bright, snoTexCirrus with flCirrusCloudIntensity over it,
##     moved by vCloudWind x flWindIntensityScale and the two offsets.
## OURS: rules weather.sky (off: the plain colour there was before), weather.sky_stars, weather.sky_clouds, weather.sky_edge; no sky under the ground.

const Rules = preload("res://viewer/rules.gd")
const Reading = preload("res://viewer/reading.gd")
const WeatherSky = preload("res://viewer/weather_sky.gd")
const Shade = preload("res://viewer/sky_look.gdshader")

enum KIND { NONE, COLOURS, FOG, PICTURE, WHITE }

const FAR := 5000.0              # height_fog.gdshader sky_distance
const PICTURE_TURN := 0.7        # measured, see above
const SUN_RADIUS := 0.275
const CLOUD_THICK := 4.0         # ours: how much one of pathExtinction hides where the cover is whole

static var _lock := Mutex.new()
static var _balls := {}          # skybox actor -> {kind, picture, fog, bright}


static func _sno(v) -> int:
	return int(v.sno) if v is Dictionary and v.get("sno") != null else -1


static func _fields(r: Dictionary, of: String, inner: String) -> Dictionary:
	var a = r.get(of)
	var f = a.get(inner) if a is Dictionary else null
	return f if f is Dictionary else {}


static func _known(actor: int):
	_lock.lock()
	var had = _balls.get(actor)
	_lock.unlock()
	return had


## Worker (or the main thread while nobody reads): the ball and the pictures a weather's whole record names.
static func learn(st, r: Dictionary) -> void:
	if not Reading.may():
		return
	var actor := _sno((r.get("hOptionalWeatherFields", {}) as Dictionary).get("snoSkyboxActor"))
	if actor > 0 and _known(actor) == null:
		var b := ball(st, actor)
		WeatherSky._picture(st, int(b.picture))
		_lock.lock()
		_balls[actor] = b
		_lock.unlock()
	var c := _fields(r, "tVolumetricCloudSettings", "hOptionalVolumetricCloudSettingsFields")
	if int(c.get("bEnabled", 0)) == 1:
		for k in ["snoTexWeatherData", "snoTexCirrus"]:
			WeatherSky._picture(st, _sno(c.get(k)))


## What the actor of a sky is drawn with: {kind, picture, fog, bright}.
static func ball(st, actor: int) -> Dictionary:
	var out := {"kind": KIND.NONE, "picture": -1, "fog": 1.0, "bright": 1.0}
	var a = JSON.parse_string(st.record_json(actor))
	var app = JSON.parse_string(st.record_json(_sno(a.get("snoAppearance")))) if a is Dictionary and _sno(a.get("snoAppearance")) > 0 else null
	if not (app is Dictionary):
		return out
	for m in app.get("ptAppearanceMaterials", []):
		var looks: Array = m.get("ptSOAs", []) if m is Dictionary else []
		var mat := _sno(looks[0].get("snoMaterial")) if not looks.is_empty() and looks[0] is Dictionary else -1
		var rec = JSON.parse_string(st.record_json(mat)) if mat > 0 else null
		var u = rec.get("tUberMaterial") if rec is Dictionary else null
		if not (u is Dictionary) or not (u.get("snoShaderMap") is Dictionary):
			continue
		var shader := String(u.snoShaderMap.get("name", "")).to_lower()
		var picture := -1
		for t in u.get("ptMatTexList", []) if u.get("ptMatTexList") is Array else []:
			if picture < 0 and t is Dictionary and t.get("tMatTex") is Dictionary:
				picture = _sno(t.tMatTex.get("snoTex"))
		if shader.contains("sky_bg_fogged"):
			out.kind = KIND.FOG
		elif shader.contains("goldenimage_color"):
			out.kind = KIND.WHITE
		elif shader.contains("hdri") and picture > 0:
			out.kind = KIND.PICTURE
			out.picture = picture
		elif shader.contains("sky"):
			out.kind = KIND.COLOURS
		else:
			continue
		for g in u.get("ptRunTimeMaterialValues", []) if u.get("ptRunTimeMaterialValues") is Array else []:
			for s in g.get("arMaterialScalarValues", []) if g is Dictionary and g.get("arMaterialScalarValues") is Array else []:
				var val = s.get("tValue") if s is Dictionary else null
				var n := String(val.snoMaterialValue.get("name", "")) if val is Dictionary and val.get("snoMaterialValue") is Dictionary else ""
				if n == "Env Distance Fog Effect":
					out.fog = clampf(float(val.get("value", 1.0)), 0.0, 1.0)
				elif n == "Sky Color Final Multiplier":
					out.bright = maxf(float(val.get("value", 1.0)), 0.0)
		break
	return out


## What weather.gd read() puts under "dome": `r` the whole record, `sample` weather.gd's. {}: the weather names no sky.
static func read(r: Dictionary, tod: float, sample: Callable) -> Dictionary:
	var wf: Dictionary = r.get("hOptionalWeatherFields", {})
	var b = _known(_sno(wf.get("snoSkyboxActor")))
	if not (b is Dictionary) or int(b.kind) == KIND.NONE:
		return {}
	var s := _fields(r, "tSkyColorSettings", "hOptionalSkyColorSettingsFields")
	var above = sample.call(s.get("unk_1030fe1"), tod)
	var rim = sample.call(s.get("unk_73771e7"), tod)
	if not (above is Array):
		above = rim
	if not (rim is Array):
		rim = above
	if int(b.kind) == KIND.COLOURS and not (above is Array):
		return {}
	var out := {"kind": int(b.kind), "picture": int(b.picture), "fog": float(b.fog), "bright": float(b.bright),
		"top": _color(above), "rim": _color(rim),
		"top_from": float(s.unk_cb0e626) if s.get("unk_cb0e626") != null else 90.0, "rim_to": float(s.unk_d4fb023) if s.get("unk_d4fb023") != null else 8.0,
		"by_sun": maxf(float(sample.call(s.get("pathSunIntensityFactor"), tod, 1.0)), 0.0), "haze": clampf(float(sample.call(s.get("pathHaze"), tod, 0.0)), 0.0, 1.0),
		"radius": float(wf.flSunRadius) if wf.get("flSunRadius") != null and float(wf.flSunRadius) > 0.0 else SUN_RADIUS}
	if int(s.get("fOverrideSunDiskPosition", 0)) != 0:
		out["disk"] = Vector2(float(s.get("flSunDiskAzimuth", 0.0)), float(s.get("flSunDiskAltitude", 45.0)))
	var t := _fields(r, "tStarsSettings", "hOptionalStarsSettingsFields")
	out["stars"] = maxf(float(t.get("flStarsBrightness", 0.0)), 0.0)
	out["stars_density"] = clampf(float(t.get("flStarsDensity", 0.0)), 0.0, 1.0)
	out["stars_scale"] = maxf(float(t.get("flStarsScale", 1.0)), 0.1)
	var c := _fields(r, "tVolumetricCloudSettings", "hOptionalVolumetricCloudSettingsFields")
	if int(c.get("bEnabled", 0)) == 1:
		var wind := _three(c.get("vCloudWind")) * float(c.get("flWindIntensityScale", 1.0))
		out["clouds"] = {"cover": _sno(c.get("snoTexWeatherData")), "cirrus": _sno(c.get("snoTexCirrus")), "bright": maxf(float(c.get("flCloudIntensity", 1.0)), 0.0),
			"more": float(sample.call(c.get("pathCoverageBias"), tod, 0.0)), "thick": maxf(float(sample.call(c.get("pathExtinction"), tod, 0.4)), 0.0),
			"cirrus_share": maxf(float(c.get("flCirrusCloudIntensity", 0.0)), 0.0), "shell": maxf(float(c.get("flCloudShellInnerRadius", 3000.0)), 1.0),
			"height": maxf(float(c.get("flCloudStartingHeight", 100.0)), 1.0), "drift": Vector2(wind.x, wind.y),
			"moved": _pair(c.get("vecWeatherDataOffset")), "cirrus_moved": _pair(c.get("vecCirrusOffset"))}
	return out


static func _color(c) -> Color:
	return Color8(int(c[0]), int(c[1]), int(c[2])) if c is Array and c.size() >= 3 else Color.WHITE


static func _pair(v) -> Vector2:
	return Vector2(float(v[0]), float(v[1])) if v is Array and v.size() == 2 else Vector2.ZERO


static func _three(v) -> Vector3:
	return Vector3(float(v[0]), float(v[1]), float(v[2])) if v is Array and v.size() == 3 else Vector3.ZERO


static func on(w: Dictionary) -> bool:
	return Rules.flag("weather.sky", true) and not (w.get("dome", {}) as Dictionary).is_empty() and not bool(w.get("underground", false))


## How bright the sky's colours are: the sun's strength, in stops of the exposure, by the record's factor, against the strength at which the fog shows its
## whole colour (`full`); never under `least`, as the fog.
static func lit(w: Dictionary, full: float, least: float) -> float:
	var sun := float(w.get("sun_intensity", 0.0)) if bool(w.get("sun", false)) else 0.0
	if float(w.get("tod", -1.0)) < 0.0:      # (play's values have the exposure in them already: weather.gd read)
		sun *= pow(2.0, float(w.get("exposure", 0.0)))
	return clampf(sun * float(w.dome.get("by_sun", 1.0)) / maxf(full, 0.001), least, 1.0)


## Under the horizon: the fog as far as it is thought to go (height_fog.gdshader), over what stood there before. `under`: weather.gd SKY_UNDER_FOG.
static func depth_color(w: Dictionary, under: float) -> Color:
	var fog: Color = w.get("fog_color", Color.BLACK)
	var share := float(w.get("fog_max", 1.0)) * (1.0 - exp(-maxf(FAR - float(w.get("fog_start", 0.0)), 0.0) * float(w.get("fog_exponent", 0.0)))) if bool(w.get("fogged", false)) else 0.0
	return (fog * under).lerp(fog, clampf(share, 0.0, 1.0))


## Puts the sky of `w` behind the world of `v`; `quad`: the fog before the camera, which leaves the empty places to it.
static func lay(v, w: Dictionary, quad: MeshInstance3D, full: float, least: float, under: float) -> void:
	if v == null or v.get("world") == null:
		return
	var room: Node = (v.world as Node3D).get_parent()
	var me: MeshInstance3D = room.get_node_or_null("SkyLook")
	var there := on(w)
	if quad != null and is_instance_valid(quad):
		(quad.material_override as ShaderMaterial).set_shader_parameter("sky_there", there)
	if not there:
		if me != null:
			me.visible = false
		return
	if me == null:
		me = MeshInstance3D.new()
		me.name = "SkyLook"
		me.mesh = QuadMesh.new()
		me.extra_cull_margin = 16384.0
		me.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var fresh := ShaderMaterial.new()
		fresh.shader = Shade
		fresh.render_priority = Material.RENDER_PRIORITY_MIN      # before the fog and all that is seen through
		me.material_override = fresh
		room.add_child(me)
	me.visible = true
	var d: Dictionary = w.dome
	var m: ShaderMaterial = me.material_override
	var fog: Color = w.get("fog_color", Color.BLACK)
	var light := lit(w, full, least) * float(d.bright)
	var kind := int(d.kind)
	var colours := kind == KIND.COLOURS
	m.set_shader_parameter("to_scene", Projection((v.world as Node3D).global_transform.affine_inverse()))
	m.set_shader_parameter("top", d.top if colours else Color.WHITE)
	m.set_shader_parameter("rim", d.rim if colours else Color.WHITE)
	m.set_shader_parameter("top_from", float(d.top_from))
	m.set_shader_parameter("rim_to", float(d.rim_to))
	m.set_shader_parameter("light", light if kind != KIND.WHITE else 1.0)
	m.set_shader_parameter("haze", 1.0 if kind == KIND.FOG else (float(d.haze) * float(d.fog) if colours and bool(w.get("fogged", false)) else 0.0))
	m.set_shader_parameter("fog_color", fog)
	m.set_shader_parameter("deep", depth_color(w, under))
	m.set_shader_parameter("edge", maxf(Rules.num("weather.sky_edge", 4.0), 0.01))
	var picture = WeatherSky._got(WeatherSky._pictures, int(d.picture)) if kind == KIND.PICTURE else null
	m.set_shader_parameter("panorama", picture)
	m.set_shader_parameter("panorama_share", 1.0 if picture != null else 0.0)
	m.set_shader_parameter("panorama_turn", PICTURE_TURN)
	var disk: Vector2 = d.get("disk", Vector2(float(w.get("azimuth", 0.0)), float(w.get("altitude", 45.0))))
	var clear := 1.0 - float(d.haze)
	m.set_shader_parameter("to_sun", WeatherSky.towards(disk.x, disk.y))
	m.set_shader_parameter("sun_color", w.get("sun_color", Color.WHITE))
	m.set_shader_parameter("sun_light", 4.0 * light * clear if colours and bool(w.get("sun", false)) else 0.0)      # ours: 4, over what the picture can show
	m.set_shader_parameter("sun_radius", float(d.radius))
	m.set_shader_parameter("stars", float(d.stars) * clear * maxf(1.0 - 2.5 * light, 0.0) if colours and Rules.flag("weather.sky_stars", true) else 0.0)      # ours: none from 0.4 of the day's light on
	m.set_shader_parameter("stars_density", float(d.stars_density))
	m.set_shader_parameter("stars_scale", float(d.stars_scale))
	var c: Dictionary = d.get("clouds", {}) if colours and Rules.flag("weather.sky_clouds", true) else {}
	m.set_shader_parameter("cloud", float(c.get("bright", 0.0)))
	if not c.is_empty():
		m.set_shader_parameter("cover_map", WeatherSky._got(WeatherSky._pictures, int(c.cover)))
		m.set_shader_parameter("cirrus_map", WeatherSky._got(WeatherSky._pictures, int(c.cirrus)))
		m.set_shader_parameter("cover_more", float(c.more))
		m.set_shader_parameter("thick", float(c.thick) * CLOUD_THICK)
		m.set_shader_parameter("cirrus", float(c.cirrus_share))
		m.set_shader_parameter("shell", float(c.shell))
		m.set_shader_parameter("height", float(c.height))
		m.set_shader_parameter("drift", c.drift)
		m.set_shader_parameter("map_moved", Vector4(c.moved.x, c.moved.y, c.cirrus_moved.x, c.cirrus_moved.y))


## A film's weather is over (igc_player.gd _restore_weather).
static func let_go(v) -> void:
	lay(v, {}, null, 1.0, 0.0, 0.0)
