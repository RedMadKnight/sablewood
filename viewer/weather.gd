extends RefCounted
# A weather (WeatherDefinition, group 47) read at a time of day and put on a scene viewer: fog, sun,
# ambient light, the light that follows the hero. Used by the cutscene player (a shot's weather,
# igc_player.gd) and by play (the level area's snoWeather, prologue.gd).
#
# Read from the record (a field the weather leaves out comes from its snoParentWeather, up the chain):
#   tParamsNotRaining.hOptionalWeatherStateParamsFields: fIsFogged, pathFogColor (RGBA 0-255),
#     pathFogStart (m), pathFogExponent (per m), pathFogMaxOpacity, pathHeightFogStart (m);
#   tParamsWhenRaining: the same fields for when it rains or snows as hard as it can; between, by pathWeatherIntensity (read);
#   hOptionalWeatherFields: fSunEnabled, flSunAzimuth, flSunAltitude (degrees), pathSunColor,
#     pathSunIntensity, pathHeroPointColor, pathHeroPointIntensity.
# A path is a curve of (tTime, tValueMin) nodes over the time of day, 0 = midnight.
#
# HYPOTHESIS (ours): the curves hold half a day; the time is folded (t and 1 - t read the same).
# The Fractured Peaks weathers change everything at 0.25 (6:00) and stop before 0.5; one weather
# (477784) that runs the whole day changes again at 0.75 (18:00), mirrored. So night is 18:00-6:00.
# Between nodes the value is interpolated; before the first and after the last it holds.

const Surroundings = preload("res://viewer/surroundings.gd")
const Vignette = preload("res://viewer/vignette.gd")
const HeightFogShader = preload("res://viewer/height_fog.gdshader")
const FogVolumes = preload("res://viewer/fog_volumes.gd")
const Rules = preload("res://viewer/rules.gd")
const DayGlow = preload("res://viewer/day_glow.gd")
const Reading = preload("res://viewer/reading.gd")
const Cloth = preload("res://viewer/cloth_modifier.gd")
const WeatherSky = preload("res://viewer/weather_sky.gd")
const SkyLook = preload("res://viewer/sky_look.gd")
const Bloom = preload("res://viewer/bloom.gd")
static var HEIGHT_FOG_FALLOFF: float = Rules.num("weather.height_fog_falloff", 100.0)   # ours (rule weather.height_fog_falloff): m over which the fog thins to 1/e (the weather has no such value)
# Ours (tuned by eye on frames of the game's own cutscene, 2026-12-20): sun energy = 0.6 * intensity / 150
# (rule weather.sun_energy_at_150).
static var SUN_PER_INTENSITY: float = Rules.num("weather.sun_energy_at_150", 0.6) / 150.0
# A cutscene weather's exposure (hOptionalWeatherFields.unk_71a7d61, in stops; HYPOTHESIS, by reading:
# the prologue's day shots have a sun of 70-175 at -3.5 to -2, its night shots 0.2-0.7 at none, and the
# areas' weathers rise to 4 at night as their sun falls). A light's energy = intensity * 2^exposure *
# LIGHT_UNIT, the sun's, a torch's and a rig's alike (lamps at LAMP_SHARE of it). Both factors are
# ours: 0.5 for the day sun (150 at -3.5) by the game's frame of the shadow shot (IGC_POP_3012); the
# lamps by its frames of the statue (IGC_POP_5540): dark at first, then lit to half the face.
# Ours: play's weathers (tod >= 0) stay on SUN_PER_INTENSITY, tuned against the game's pictures;
# their values come from read() already in stops of the exposure.
# Rules weather.light_energy_at_150 (the 0.5) and weather.lamp_share.
static var LIGHT_UNIT: float = Rules.num("weather.light_energy_at_150", 0.5) / 150.0 * 11.3137
static var LAMP_SHARE: float = Rules.num("weather.lamp_share", 0.5)
# Ours: the hero's light, energy = intensity * this, reaching HERO_LIGHT_RANGE m, HERO_LIGHT_HEIGHT m up
# (rules weather.hero_light_divisor, weather.hero_light_range, weather.hero_light_height).
static var HERO_LIGHT_PER_INTENSITY: float = 1.0 / Rules.num("weather.hero_light_divisor", 1500.0)   # by the game's pictures of the prologue at night (at 2.5 m height 3000; twice as high, half of that lights the ground alike)
static var HERO_LIGHT_RANGE: float = Rules.num("weather.hero_light_range", 9.0)
static var HERO_LIGHT_MOST: float = Rules.num("weather.hero_light_most", 6.0)   # ours (rule weather.hero_light_most): the most energy the hero's light takes
static var FOG_SUN_FULL: float = Rules.num("weather.fog_sun_full", 20.0)   # ours (rule weather.fog_sun_full): the sun (in stops of the exposure) at which the fog shows its whole colour
static var NIGHT_FLOOR: float = Rules.num("weather.night_floor", 0.2)     # ours (rule weather.night_floor): the least share of the fog's colour, under no sun
static var SUN_SHADOW_MIN: float = Rules.num("weather.sun_shadow_min", 0.05)   # ours (rule weather.sun_shadow_min): the sun's energy below which its shadow is not drawn
static var SKY_UNDER_FOG: float = Rules.num("weather.sky_under_fog", 0.25)   # ours (rule weather.sky_under_fog): the undrawn sky's brightness, as a share of the fog colour
static var UNDERGROUND_EMPTY: float = Rules.num("weather.underground_empty", 0.15)   # ours (rule weather.underground_empty)
static var HERO_LIGHT_SPECULAR: float = Rules.num("weather.hero_light_specular", 0.0)   # ours: no lamp hangs over him, so wet ground (the blood of 522988) shows no white image of one
static var HERO_LIGHT_HEIGHT: float = Rules.num("weather.hero_light_height", 5.0)   # (at 2.5 m his head, 0.7 m under it, burnt white)
# ours (rule weather.hero_light_decay): how the light falls with the distance (0: only toward its range's end; 1: as a lamp's, by
# which a wall 0.5 m from it, as high as it hangs, burnt white). The ground under him is lit alike with any value.
static var HERO_LIGHT_DECAY: float = Rules.num("weather.hero_light_decay", 0.0)
static var AMBIENT_SHARE: float = Rules.num("weather.ambient_share", 0.35)   # ours (rule weather.ambient_share): the ambient light, as a share of the fog colour


# The time of day now, 0-1 from midnight. Ours: the computer's clock (the game's own picture of the
# prologue at 2:06 by its clock is a night); --time-of-day=<0-1> sets it.
static func time_of_day() -> float:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--time-of-day="):
			return fposmod(float(a.trim_prefix("--time-of-day=")), 1.0)
	var t := Time.get_time_dict_from_system()
	return (float(t.hour) + float(t.minute) / 60.0 + float(t.second) / 3600.0) / 24.0


# A curve's value at `tod` (folded, see above); tod < 0: its first node's value.
static func sample(c, tod: float, default = null):
	if not (c is Dictionary):
		return default
	var nodes: Array = c.get("ptArrayNodes", [])
	if nodes.is_empty():
		return default
	if tod < 0.0 or nodes.size() == 1:
		return nodes[0].get("tValueMin", default)
	var t := tod if tod <= 0.5 else 1.0 - tod
	if t <= float(nodes[0].get("tTime", 0.0)):
		return nodes[0].get("tValueMin", default)
	for i in range(1, nodes.size()):
		var t1 := float(nodes[i].get("tTime", 0.0))
		if t <= t1:
			var t0 := float(nodes[i - 1].get("tTime", 0.0))
			var w := 0.0 if t1 - t0 < 1e-6 else (t - t0) / (t1 - t0)
			return _lerp(nodes[i - 1].get("tValueMin", default), nodes[i].get("tValueMin", default), w)
	return nodes[nodes.size() - 1].get("tValueMin", default)


static func _lerp(a, b, w: float):
	if a is Array and b is Array and a.size() == b.size():
		var out := []
		for i in a.size():
			out.append(lerpf(float(a[i]), float(b[i]), w))
		return out
	if (a is float or a is int) and (b is float or b is int):
		return lerpf(float(a), float(b), w)
	return a if w < 0.5 else b


# The record with its parents' fields filled in where it has none (null counts as none). Kept: a weather is read once, by
# the worker (prologue.gd _weather_learn, area_sound.gd learn); on the main thread beside its job nothing is read, and
# {} is for one not known yet (knows). What is given is the kept one: not to be changed.
static var _whole := {}
static var _white := {}      # skybox actor -> _sky_is_white
static var _lock := Mutex.new()


static func _kept(of: Dictionary, id: int):
	_lock.lock()
	var v = of.get(id)
	_lock.unlock()
	return v


static func _keep(of: Dictionary, id: int, v):
	_lock.lock()
	of[id] = v
	_lock.unlock()
	return v


static func knows(sno: int) -> bool:
	return _kept(_whole, sno) != null


static func _merged(p_storage, sno: int, depth := 0) -> Dictionary:
	var had = _kept(_whole, sno)
	if had != null:
		return had
	if not Reading.may():
		return {}
	var j: String = p_storage.record_json(sno)
	var r = JSON.parse_string(j) if j != "" else null
	if not (r is Dictionary):
		return _keep(_whole, sno, {})
	var parent = r.get("snoParentWeather")
	if parent is Dictionary and int(parent.get("sno", -1)) > 0:
		if depth >= 6:
			return r      # (not whole: not kept)
		r = _fill(r, _merged(p_storage, int(parent.sno), depth + 1))
	return _keep(_whole, sno, r)


static func _fill(child: Dictionary, parent: Dictionary) -> Dictionary:
	var out := child.duplicate()
	for k in parent:
		if not out.has(k) or out[k] == null:
			out[k] = parent[k]
		elif (k == "ptRainSplashSurfaceParticles" or k == "lightGroup") and out[k] is Array and parent[k] is Array and (out[k] as Array).size() == (parent[k] as Array).size():
			var each := []      # (three of them, five groups of lights, empty where the weather says nothing)
			for i in (out[k] as Array).size():
				each.append(_fill(out[k][i], parent[k][i]) if out[k][i] is Dictionary and parent[k][i] is Dictionary else out[k][i])
			out[k] = each
		elif out[k] is Dictionary and parent[k] is Dictionary and not (out[k] as Dictionary).has("ptArrayNodes"):
			out[k] = _fill(out[k], parent[k])
	return out


# tModifiers.hOptionalModifiersFields {bModulate, path}: 23 weathers fill any. With bModulate 1 (the 9 of the Helltide, 2082998, 2049849, 2592021) the
# value is a factor: HYPOTHESIS, of the weather that lies under it, where one does, else of its own. With 0 (11, all tVignetteIntensity 1 beside an
# intensity of their own of 1 or 1.5) HYPOTHESIS: nothing is changed. unk_3649568 (1 in both that have it) is not known.
const MODIFIED := {
	"tFogExponent": [["tParamsNotRaining", "hOptionalWeatherStateParamsFields", "pathFogExponent"], ["tParamsWhenRaining", "hOptionalWeatherStateParamsFields", "pathFogExponent"]],
	"tSunIntensity": [["hOptionalWeatherFields", "pathSunIntensity"]], "tHeroPointIntensity": [["hOptionalWeatherFields", "pathHeroPointIntensity"]],
	"tCloudShadowIntensity": [["hOptionalWeatherFields", "pathCloudShadowIntensity"]],
	"tVignetteIntensity": [["tColorCorrection", "hOptionalColorCorrectionParamsFields", "pathVignetteIntensity"]],
}


# Weather `sno` lying over the weather `under` of the place (SubzoneModifierTags' arWeatherOverrides, weather_over.gd). HYPOTHESIS: what it says counts, what it
# leaves out is the place's: the Helltide's weathers have no parent, and no sun, no hour of the day and no vignette's shape of their own.
static func _over(p_storage, sno: int, under: int) -> Dictionary:
	var own := _merged(p_storage, sno)
	if under <= 0 or under == sno or own.is_empty():
		return own
	var key := (sno << 32) | under
	var had = _kept(_whole, key)
	if had != null:
		return had
	var below := _merged(p_storage, under)
	if below.is_empty():
		return own
	var out := _fill(own, below)
	var mods := _modifiers(own)
	for k in mods:
		for way in MODIFIED[k]:
			var c = _at(below, way)
			if c != null:
				_set_at(out, way, c)
	return _keep(_whole, key, out)


static func _modifiers(r: Dictionary) -> Dictionary:
	var out := {}
	var f = (r.get("tModifiers") as Dictionary).get("hOptionalModifiersFields") if r.get("tModifiers") is Dictionary else null
	for k in f if f is Dictionary else {}:
		if MODIFIED.has(k) and f[k] is Dictionary and int(f[k].get("bModulate", 0)) != 0 and f[k].get("path") is Dictionary:
			out[k] = f[k].path
	return out


static func _at(r: Dictionary, way: Array):
	var v = r
	for k in way:
		v = v.get(k) if v is Dictionary else null
	return v


static func _set_at(r: Dictionary, way: Array, v) -> void:
	var d := r
	for i in way.size() - 1:      # (each step is a copy of its own: the kept records are others' too)
		d[way[i]] = (d[way[i]] as Dictionary).duplicate() if d.get(way[i]) is Dictionary else {}
		d = d[way[i]]
	d[way[-1]] = v


# The weather `sno` at `tod` (< 0: each curve's first value, as a cutscene's own weather is read), lying over `under` if one is given.
static func read(p_storage, sno: int, tod := -1.0, under := -1) -> Dictionary:
	var r := _over(p_storage, sno, under)
	if r.is_empty():
		return {}   # two unnamed weathers in IGC_POP_Main do not read
	for id in [sno, under] if under > 0 else [sno]:
		WeatherSky.learn(p_storage, id, _merged(p_storage, id))
	SkyLook.learn(p_storage, r)
	var by := {}
	for k in MODIFIED:
		by[k] = 1.0
	if Rules.flag("weather.modifiers", true):
		var mods := _modifiers(r)
		for k in mods:
			by[k] = float(sample(mods[k], tod, 1.0))
	var st: Dictionary = r.get("tParamsNotRaining", {}).get("hOptionalWeatherStateParamsFields", {})
	var wf: Dictionary = r.get("hOptionalWeatherFields", {})
	# What falls, and how hard. eEffectType 0: rain, 1: snow, 2 and -1: nothing. HYPOTHESIS by the names and particles of those
	# that have each (0: weatherVFX_rain_* and the thunder, 1: weatherVFX_snow_*). pathWeatherIntensity goes by the time of day
	# (dwFlags 4; two films' blizzards alone run by flWeatherDuration: they are read at their start). No curve: none falls.
	# HYPOTHESIS: tParamsWhenRaining holds at the intensity 1, for snow as well, and between 0 and 1 the two are mixed. (Of the
	# 118 weathers with rain or snow at 1, 67 fill the rainy fields fuller than the dry ones, 8 the dry ones; of the 431 that
	# have neither it is 58 and 282.)
	var effect := int(wf.get("eEffectType", -1))
	var hard := clampf(float(sample(wf.get("pathWeatherIntensity"), tod, 0.0)), 0.0, 1.0) if effect == 0 or effect == 1 else 0.0
	var share := hard if Rules.flag("weather.when_raining", true) else 0.0
	var wet: Dictionary = r.get("tParamsWhenRaining", {}).get("hOptionalWeatherStateParamsFields", {})
	var at := func(k: String, default = null, inner := ""):
		return _when(st.get(k), wet.get(k), share, tod, default, inner)
	var w := {"fogged": int((wet if share >= 0.5 and wet.has("fIsFogged") else st).get("fIsFogged", 0)) != 0, "sun": int(wf.get("fSunEnabled", 0)) != 0,
		"azimuth": float(wf.get("flSunAzimuth", 0.0)), "altitude": float(wf.get("flSunAltitude", 45.0)), "tod": tod}
	# a place of the sun for the shadows alone (IGC_POP_Weather_3012: 202 degrees, the sun 157: the
	# rider's and the oak's shadows then fall into the picture). Ours: the whole sun moves there, our
	# renderer has one direction for both; what the record leaves out is weather_default's 355, 60.
	if int(wf.get("fOverrideSunShadowPosition", 0)) != 0:
		w.azimuth = float(wf.get("flSunShadowAzimuth", 355.0))
		w.altitude = float(wf.get("flSunShadowAltitude", 60.0))
	var turn = wf.get("flBlendApproachSpeed")
	w.approach = float(turn) if turn != null and float(turn) > 0.0 else APPROACH
	w.sky_white = _sky_is_white(p_storage, wf.get("snoSkyboxActor"))
	w.rain = hard if effect == 0 else 0.0
	w.snow = hard if effect == 1 else 0.0
	w.force_wet = wf.get("fForceWetness")      # 1: the ground is wet, 0: it is not, null: as it rains (rain.gd)
	w.splash = [-1, -1, -1]                    # hard ground, water, soft ground
	var ps = r.get("ptRainSplashSurfaceParticles")
	for i in mini((ps as Array).size(), 3) if ps is Array else 0:
		var pf = ps[i].get("hOptionalRainSplashSurfaceParticleFields") if ps[i] is Dictionary else null
		var pt = pf.get("snoParticle") if pf is Dictionary else null
		w.splash[i] = int(pt.get("sno", -1)) if pt is Dictionary else -1
	var fc = at.call("pathFogColor")
	if fc is Array and fc.size() >= 3:
		w.fog_color = Color8(int(fc[0]), int(fc[1]), int(fc[2]))
	w.fog_start = float(at.call("pathFogStart", 0.0))
	w.fog_exponent = float(at.call("pathFogExponent", 0.0)) * float(by.tFogExponent)
	w.fog_max = float(at.call("pathFogMaxOpacity", 1.0))
	w.height_fog_start = float(at.call("pathHeightFogStart", 0.0))
	var sc = sample(wf.get("pathSunColor"), tod)
	if sc is Array and sc.size() >= 3:
		w.sun_color = Color8(int(sc[0]), int(sc[1]), int(sc[2]))
	w.exposure = float(sample(wf.get("unk_71a7d61"), tod, 0.0))
	w.sun_intensity = float(sample(wf.get("pathSunIntensity"), tod, 150.0)) * float(by.tSunIntensity)
	var hc = sample(wf.get("pathHeroPointColor"), tod)
	if hc is Array and hc.size() >= 3:
		w.hero_color = Color8(int(hc[0]), int(hc[1]), int(hc[2]))
	w.hero_intensity = float(sample(wf.get("pathHeroPointIntensity"), tod, 0.0)) * float(by.tHeroPointIntensity)
	w.hero_radius = float(sample(wf.get("pathHeroPointRadius"), tod, 0.0))
	# The weather's own effects (hOptionalWeatherFields.unk_6a3ef4: particles, e.g. a blizzard's
	# flakes) and its wind (pathWind; HYPOTHESIS: a vector in m/s in the world's axes).
	w.vfx = []
	for v in wf.get("unk_6a3ef4", []) if wf.get("unk_6a3ef4") is Array else []:
		if v is Dictionary and int(v.get("sno", -1)) > 0:
			w.vfx.append(int(v.sno))
	w.groups = light_groups(r, tod)
	w.vignette = Vignette.read(r, tod, sample)
	if not w.vignette.is_empty():
		w.vignette.intensity = float(w.vignette.intensity) * float(by.tVignetteIntensity)
	w.sky = WeatherSky.read(r, tod, at, sample)
	w.sky.cloud = clampf(float(w.sky.cloud) * float(by.tCloudShadowIntensity), 0.0, 1.0)
	w.dome = SkyLook.read(r, tod, sample)
	w.bloom = Bloom.read(r, tod, sample)
	w.wind = Vector3.ZERO
	var wv = at.call("pathWind", null, "tPathData")
	if wv is Array and wv.size() >= 3:
		w.wind = Vector3(float(wv[0]), float(wv[1]), float(wv[2]))
	if tod >= 0.0:
		# Play. The lights' values count in stops of the exposure: weather_FracturedPeaks_prologue
		# holds the sun at 0.02, the hero's light at 175 and the exposure at 4 by night, and 0.32,
		# 2800 and 0 by day: 16 times each, one picture at every hour.
		var k := pow(2.0, float(w.exposure))
		w.sun_intensity *= k
		w.hero_intensity *= k
		# The fog is lit by the sun (pathFogIntensitySunFactor, pathFogIntensityBias). Ours: full
		# at a sun of FOG_SUN_FULL, never under NIGHT_FLOOR of its colour (the sky's own light, not
		# read); both by the game's pictures of the prologue's village at night.
		if w.has("fog_color"):
			var lit := float(w.sun_intensity) * float(at.call("pathFogIntensitySunFactor", 1.0)) + float(at.call("pathFogIntensityBias", 0.0))
			var f := clampf(lit / FOG_SUN_FULL, NIGHT_FLOOR, 1.0)
			var c: Color = w.fog_color
			w.fog_color = Color(c.r * f, c.g * f, c.b * f)
			w.fog_light = f
	return w


# W7i. What the weather says of each group of lights (eLightGroup 1 to 4; lightGroup has five, the first empty in all 1,333): {group: {field:
# value}}, only what is said. By the definitions that are of each: 1 the key lights, 3 the ambient ones, 4 the bleed and the fill.
# `material`: for the materials' values of that group (laid_values.gd).
static func light_groups(r: Dictionary, tod: float) -> Dictionary:
	var out := {}
	var all = r.get("lightGroup")
	for g in (all as Array).size() if all is Array else 0:
		var f = all[g].get("hOptionalLightGroupSettingsFields") if all[g] is Dictionary else null
		if not (f is Dictionary) or (f as Dictionary).is_empty():
			continue
		var one := {}
		for k in [["color", "pathColor"], ["material", "pathMaterialOverrideColor"]]:
			var c = sample(f.get(k[1]), tod)
			if c is Array and (c as Array).size() >= 3:
				one[k[0]] = Color8(int(c[0]), int(c[1]), int(c[2]))
		for k in [["intensity", "pathIntensity"], ["scale", "pathIntensityScaler"], ["radius", "pathRadius"]]:
			var x = sample(f.get(k[1]), tod)
			if x is float or x is int:
				one[k[0]] = float(x)
		if f.get("flFogIntensityScale") is float or f.get("flFogIntensityScale") is int:
			one["fog"] = float(f.flFogIntensityScale)
		for k in [["flicker", "tFlickerAmount"], ["flicker_delay", "tFlickerDelay"]]:
			var x = f.get(k[1])
			if x is Array and (x as Array).size() >= 2:
				one[k[0]] = Vector2(float(x[0]), float(x[1]))
		if not one.is_empty():
			out[g] = one
	return out


# A field of the dry weather and of the rainy one, `share` of the way over; where one has none, the other's.
static func _when(dry, wet, share: float, tod: float, default, inner := ""):
	if inner != "":
		dry = dry.get(inner) if dry is Dictionary and dry.has(inner) else dry
		wet = wet.get(inner) if wet is Dictionary and wet.has(inner) else wet
	if share <= 0.0:
		return sample(dry, tod, default)
	var b = sample(wet, tod)
	var a = sample(dry, tod)
	if a == null or b == null:
		return default if a == null and b == null else (b if a == null else a)
	return _lerp(a, b, share)


# How a weather comes over the last one: flBlendApproachSpeed, 0.0005 to 1 (1 on 431 of the 1091 that have it, 100 on two of
# films). By the names of those that have it (Skov_Celestia_Physical_LongerTransition 0.15, x1_prologue_noblend 0.995, the
# open lands 0.2 to 0.3, houses and caves 0.5 to 0.9) HYPOTHESIS: the share of what is left that goes in a second.
# Where no parent gives one, weather_default's.
const APPROACH := 0.1
const TURN_ENDS := 0.01      # ours: what is left of the last one when the next has it all

# The share of the next weather `seconds` after it began to come; 1 once it has it all.
static func turned(approach: float, seconds: float) -> float:
	var left := pow(1.0 - clampf(approach, 0.0, 1.0), maxf(seconds, 0.0))
	return 1.0 if left <= TURN_ENDS or approach >= 1.0 else 1.0 - left


# Two weathers as read() gives them, `share` (0 to 1) of the way from the one to the other: numbers, colours and places go
# over evenly, the sun by the shorter way round, a sun or a fog only one of them has from or to nothing. What cannot stand
# between (the particles, whether it is under the ground) is the second's from the start. The exposure, by which all the
# placed lights are set anew, goes by quarters of a stop (OURS).
static func mix(a: Dictionary, b: Dictionary, share: float) -> Dictionary:
	if a.is_empty() or b.is_empty() or share >= 1.0:
		return b
	var out := {}
	for k in b:
		out[k] = _between(a.get(k), b[k], share)
	for k in ["azimuth", "altitude"]:
		out[k] = rad_to_deg(lerp_angle(deg_to_rad(float(a.get(k, b[k]))), deg_to_rad(float(b[k])), share))
	out.sun = bool(a.get("sun", false)) or bool(b.sun)
	out.sun_intensity = lerpf(float(a.sun_intensity) if a.get("sun", false) else 0.0, float(b.sun_intensity) if b.sun else 0.0, share)
	out.fogged = bool(a.get("fogged", false)) or bool(b.fogged)
	out.fog_max = lerpf(float(a.fog_max) if a.get("fogged", false) else 0.0, float(b.fog_max) if b.fogged else 0.0, share)
	out.exposure = snappedf(lerpf(float(a.get("exposure", 0.0)), float(b.exposure), share), 0.25)
	for k in ["cloud_speed", "cloud_scale", "lights"]:      # (a cloud does not race while the weather turns; the lights are the next one's at once)
		if (out.get("sky", {}) as Dictionary).has(k):
			out.sky[k] = b.sky[k]
	out.vfx_wind = b.get("wind", Vector3.ZERO)      # (its rain comes with its own wind: made anew at each step it never fell)
	return out


static func _between(a, b, share: float):
	if a is Color and b is Color:
		return (a as Color).lerp(b, share)
	if a is Vector2 and b is Vector2 or a is Vector3 and b is Vector3:
		return a.lerp(b, share)
	if a is float and b is float:
		return lerpf(a, b, share)
	if a is Dictionary and b is Dictionary and not (b as Dictionary).is_empty():
		var out := {}
		for k in b:
			out[k] = _between(a.get(k), b[k], share)
		return out
	return b


# Whether the weather's sky (snoSkyboxActor) is one plain white: no material of its model names a
# texture or a value (SkyBox_goldenimage_white). The shade under it is then grey, not the fog's blue.
static func _sky_is_white(p_storage, actor) -> bool:
	if not (actor is Dictionary) or int(actor.get("sno", -1)) <= 0:
		return false
	var had = _kept(_white, int(actor.sno))
	if had != null:
		return had
	if not Reading.may():
		return false
	return _keep(_white, int(actor.sno), _read_white(p_storage, actor))


static func _read_white(p_storage, actor: Dictionary) -> bool:
	var a = JSON.parse_string(p_storage.record_json(int(actor.sno)))
	var app = a.get("snoAppearance") if a is Dictionary else null
	if not (app is Dictionary) or int(app.get("sno", -1)) <= 0:
		return false
	var mats := {}
	_group_refs(JSON.parse_string(p_storage.record_json(int(app.sno))), 57, mats, p_storage)
	for m in mats:
		var used := {}
		var j: String = p_storage.record_json(m)
		_group_refs(JSON.parse_string(j), 44, used, p_storage)   # textures
		if not used.is_empty() or j.contains("\"snoMaterialValue\""):
			return false
	return not mats.is_empty()


# Every SNO of `group` named anywhere in a record, into `out`.
static func _group_refs(v, group: int, out: Dictionary, p_storage) -> void:
	if v is Dictionary:
		var s := int(v.get("sno", -1)) if v.get("sno") is float or v.get("sno") is int else -1
		if s > 0 and int(p_storage.sno_info(s).get("group", -1)) == group:
			out[s] = true
		for k in v:
			_group_refs(v[k], group, out, p_storage)
	elif v is Array:
		for x in v:
			_group_refs(x, group, out, p_storage)


# The weather's own particles (play's weathers), whose records are read as they are made: not beside the worker's job.
# False: they wait, the caller asks again once that job has ended.
# Its wind blows on the cloths at once (cloth_modifier.gd); in a film's room, which has its own light, none does.
static func particles(v, w: Dictionary) -> bool:
	var room = v.get("world") if v != null else null
	Cloth.blows = (room as Node3D).global_transform.basis * (w.get("wind", Vector3.ZERO) as Vector3) if float(w.get("tod", -1.0)) >= 0.0 and room is Node3D and is_instance_valid(room) and room.is_inside_tree() else Vector3.ZERO
	if v == null or not v.has_method("weather_particles") or float(w.get("tod", -1.0)) < 0.0:
		return true
	if not Reading.may():
		return false
	v.weather_particles(w.get("vfx", []), w.get("vfx_wind", w.get("wind", Vector3.ZERO)))
	if v.get("rain") != null:
		v.rain.lay(v, w)
	return true


# Puts `w` on a scene viewer `v` (its env_node, sun and world): the ambient light in the fog's
# colour (ours: at 35 %), the background black under the fog and the sky (sky_look.gd), the height fog
# (height_fog.gdshader), the sun. `fogs` keeps each viewer's fog quad.
# The azimuth runs from the world's +X towards +Y and says where the light goes, not where the sun
# stands (aim_sun): of eight directions tried only that one gave the game's own shadows in three
# shots at once (IGC_POP_1010's slopes, 3010's flecks on the snow, 3012's branches and rider).
static func apply(v, w: Dictionary, fogs: Dictionary) -> void:
	if w.is_empty() or v == null or v.get("env_node") == null or v.get("sun") == null:
		return
	var e: Environment = v.env_node.environment
	var sun: DirectionalLight3D = v.sun
	if w.has("fog_color"):
		var fc: Color = w.fog_color
		e.background_mode = Environment.BG_COLOR
		e.background_color = fc
		e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		var amb := fc
		if bool(w.get("sky_white", false)):
			var lum := fc.get_luminance()
			amb = Color(lum, lum, lum)
		e.ambient_light_color = amb * AMBIENT_SHARE
		e.fog_enabled = false
		if v.get("world") != null:
			# Nothing stands behind the scene, and the fog quad already lays the fog over empty
			# sky up to pathFogMaxOpacity: a background in the full fog colour ignored that limit
			# (IGC_POP_Weather_5540 has 0.08, and the sky behind the statue was a bright blue-grey).
			# Ours: not black but SKY_UNDER_FOG of the fog colour, where no sky is drawn
			# (picked by eye from 0, 0.2, 0.35 and 0.5 against the game's statue shot).
			e.background_color = Color.BLACK if bool(w.get("underground", false)) else fc * SKY_UNDER_FOG
			Surroundings.lay(e, w)
			height_fog(v, w, fogs)
		else:
			e.fog_enabled = bool(w.fogged)
			e.fog_mode = Environment.FOG_MODE_EXPONENTIAL
			e.fog_light_color = fc
			e.fog_density = clampf(float(w.fog_exponent), 0.0005, 0.1)
	particles(v, w)
	if v.has_method("set_particle_light"):
		# play's values are already in stops of the exposure (read)
		v.set_particle_light(0.0 if float(w.get("tod", -1.0)) >= 0.0 else float(w.get("exposure", 0.0)), float(w.sun_intensity))
	DayGlow.set_time(float(w.get("tod", -1.0)))
	FogVolumes.set_weather(w.get("wind", Vector3.ZERO), float(w.get("tod", -1.0)), float(w.sun_intensity) / FOG_SUN_FULL if bool(w.sun) else 0.0)
	Vignette.lay((v.env_node as Node).get_parent(), w.get("vignette", {}))
	if v.get("lamps") != null:   # the lights placed in the world
		v.lamps.set_weather(float(w.get("exposure", 0.0)), float(w.get("tod", -1.0)), w.get("groups", {}))
	if v.get("laid") != null:
		v.laid.set_weather(float(w.get("tod", -1.0)), w.get("groups", {}))
	sun.visible = bool(w.sun)
	sun.light_color = w.get("sun_color", Color.WHITE)
	var per := SUN_PER_INTENSITY if float(w.get("tod", -1.0)) >= 0.0 else per_intensity(w)
	sun.light_energy = clampf(per * float(w.sun_intensity), 0.003, 2.0)
	# a shadow nobody can see still costs its passes over the whole forest (at night the opening's
	# torch shots ran at 13-18 frames a second): none below SUN_SHADOW_MIN
	sun.shadow_enabled = sun.light_energy >= SUN_SHADOW_MIN
	aim_sun(v, float(w.azimuth), float(w.altitude))
	sun.set_meta("azimuth", float(w.azimuth))
	sun.set_meta("altitude", float(w.altitude))
	WeatherSky.lay(v, w, fogs.get(v), per_intensity(w), FOG_SUN_FULL)
	SkyLook.lay(v, w, fogs.get(v), FOG_SUN_FULL, NIGHT_FLOOR, SKY_UNDER_FOG)
	Bloom.lay(e, w.get("bloom", {}))


# A light's energy for each unit of a weather's intensity. (Play's own, sun_intensity and hero_intensity, have the exposure in them already: read.)
static func per_intensity(w: Dictionary) -> float:
	return (SUN_PER_INTENSITY if float(w.get("tod", -1.0)) >= 0.0 else LIGHT_UNIT) * pow(2.0, float(w.get("exposure", 0.0)))


static func aim_sun(v, azimuth: float, altitude: float) -> void:
	var sun: DirectionalLight3D = v.sun
	var az := deg_to_rad(azimuth + 180.0)   # to the sun: against the light's way
	var alt := deg_to_rad(altitude)
	var to_sun := Vector3(cos(alt) * cos(az), cos(alt) * sin(az), sin(alt))   # game space, Z up
	var world_basis: Basis = (v.world as Node3D).global_transform.basis if v.get("world") != null else Basis(Vector3.RIGHT, -PI / 2)
	var d := (world_basis * to_sun).normalized()
	sun.global_transform = Transform3D(Basis.looking_at(-d, Vector3.UP if absf(d.y) < 0.99 else Vector3.FORWARD), sun.global_position)


static func height_fog(v, w: Dictionary, fogs: Dictionary) -> void:
	var q: MeshInstance3D = fogs.get(v)
	if q == null or not is_instance_valid(q):
		q = MeshInstance3D.new()
		q.mesh = QuadMesh.new()
		q.extra_cull_margin = 16384.0
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m := ShaderMaterial.new()
		m.shader = HeightFogShader
		q.material_override = m
		(v.world as Node3D).get_parent().add_child(q)
		fogs[v] = q
	var mat: ShaderMaterial = q.material_override
	var world: Node3D = v.world
	var up := (world.global_transform.basis * Vector3(0, 0, 1)).normalized()
	mat.set_shader_parameter("fog_color", w.fog_color)
	mat.set_shader_parameter("density", float(w.fog_exponent))
	mat.set_shader_parameter("start", float(w.get("fog_start", 0.0)))
	mat.set_shader_parameter("max_opacity", float(w.get("fog_max", 1.0)))
	# under the ground there is no sky behind the last wall: the dark, not a wall of fog
	mat.set_shader_parameter("empty_share", UNDERGROUND_EMPTY if bool(w.get("underground", false)) else 1.0)
	mat.set_shader_parameter("up", up)
	mat.set_shader_parameter("base_h", up.dot(world.global_position) + float(w.get("height_fog_start", 0.0)))
	mat.set_shader_parameter("falloff", HEIGHT_FOG_FALLOFF)
	q.visible = bool(w.fogged)


## The observer's flFogStartScalar and flFogExponentScalar (observers.gd) on the fog of `v`.
static func fog_seen(v, fogs: Dictionary, start_by: float, exponent_by: float) -> void:
	var q = fogs.get(v)
	if q == null or not is_instance_valid(q):
		return
	var mat: ShaderMaterial = (q as MeshInstance3D).material_override
	if mat.get_shader_parameter("start_by") != start_by:
		mat.set_shader_parameter("start_by", start_by)
	if mat.get_shader_parameter("density_by") != exponent_by:
		mat.set_shader_parameter("density_by", exponent_by)


# The light that follows the hero (pathHeroPointColor / -Intensity), made or updated under `hero`.
static func hero_light(hero: Node3D, w: Dictionary) -> void:
	if hero == null or w.is_empty():
		return
	var l: OmniLight3D = hero.get_node_or_null("WeatherHeroLight")
	if l == null:
		l = OmniLight3D.new()
		l.name = "WeatherHeroLight"
		l.position = Vector3(0, 0, HERO_LIGHT_HEIGHT)   # the hero's space is the game's, Z up
		l.shadow_enabled = false
		l.light_specular = HERO_LIGHT_SPECULAR
		hero.add_child(l)
	l.light_color = w.get("hero_color", Color.WHITE)
	l.light_energy = minf(float(w.get("hero_intensity", 0.0)) * HERO_LIGHT_PER_INTENSITY, HERO_LIGHT_MOST) * pow(HERO_LIGHT_HEIGHT, HERO_LIGHT_DECAY - 1.0)
	l.omni_attenuation = HERO_LIGHT_DECAY
	l.omni_range = maxf(float(w.get("hero_radius", 0.0)), HERO_LIGHT_RANGE)   # (the record's, 15 m in the dungeons)
	l.visible = l.light_energy > 0.0
