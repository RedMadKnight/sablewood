extends Node3D
# A volume of fog standing in the world (docs/09 W12): 76, FogVolumeDefinition. A marker carries the values itself
# (MarkerFogVolumeData.tInstanceData and the marker's vecScale, half the size); an effect (TriggerEventAddObject) names the
# record. SwStorage's layouts list both as "fogs"; of_record gives the same of a record read as JSON (films, effects).
#
# Read: eShape, flDensity, flHeightScale, flInnerScale, flNoiseScale, flNoiseUVScale, flNoiseOffset, flEmissive,
# flScatteringCoeff, flAbsorptionCoeff, flFlowSpeed, flWindSpeedFactor, flLightDirectIntensityScale, pathHeightColor,
# unk_56127ed (the hours: 0 always, 1 by day, 2 by night; the records named ..._Day have 1 or 0, those named ..._Night 2).
# NOT READ: bUseMask's mask (which it is, no field says: the volume stands whole), dwFogFlags, flFlowPower, unk_4d7c109,
# unk_29ac45 (two more factors near flLightDirectIntensityScale in the record).
# The engine's volumetric fog draws them, and is on only while one is near: OURS, as are its reach and its cells (rules
# weather.fog_*). How the values combine: fog_volume.gdshader.

const Rules = preload("res://viewer/rules.gd")
const FogShader = preload("res://viewer/fog_volume.gdshader")
const Places = preload("res://viewer/fog_volumes.gd")
const GROUP := 76
const ALWAYS := 0
const DAY := 1
const NIGHT := 2
const BOX := 1
const DAWN := 0.25            # weather.gd: the weathers' curves turn at 6:00 and 18:00
const DUSK := 0.75
const MOST_KEYS := 8          # of pathHeightColor in the shader (the records have up to 3, the markers few more)
const LOOK_MS := 250

static var _all: Array = []
static var _next := 0
static var _noise: NoiseTexture3D
static var _wind := Vector3.ZERO
static var _sunny := 1.0      # how much of the light is the sun's, 0-1
static var _tod := -1.0       # the time of day, or less than 0 in a film
static var _told := false

var data := {}
var volume: FogVolume         # made when first near
var shown := false
var follow := Callable()      # of an effect on a body: where it is now, null once that is gone
var left := INF               # s


## A layout's fog, standing at its place under the chunk; null where the rule is off or nothing would show.
static func make(f: Dictionary) -> Node3D:
	if not Rules.flag("weather.fog_volumes", true) or float(f.get("density", 0.0)) <= 0.0 or float(f.scattering) + float(f.absorption) <= 0.0:
		return null
	var p := Places.new()
	p.data = f
	p.transform = Transform3D(Basis((f.rotation as Quaternion).normalized()), f.position)
	return p


## A record of group 76 (JSON) as a layout's fog, at the origin, `size` times as large.
static func of_record(r, size := 1.0) -> Dictionary:
	var t = r.get("tInstanceData") if r is Dictionary else null
	if not (t is Dictionary):
		return {}
	var half = r.get("vecScale")
	var times := PackedFloat32Array()
	var colors := PackedColorArray()
	var path = t.get("pathHeightColor")
	for k in path.get("ptArrayNodes", []) if path is Dictionary else []:
		var c = k.get("tValueMin")
		if c is Array and c.size() >= 3:
			times.append(float(k.get("tTime", 0.0)))
			colors.append(Color(float(c[0]) / 255.0, float(c[1]) / 255.0, float(c[2]) / 255.0))
	return {"position": Vector3.ZERO, "rotation": Quaternion.IDENTITY, "condition": -1,
		"half": (Vector3(float(half[0]), float(half[1]), float(half[2])) if half is Array and half.size() >= 3 else Vector3.ONE) * size,
		"shape": int(t.get("eShape", 0)), "hours": int(t.get("unk_56127ed", 0)), "flags": int(t.get("dwFogFlags", 0)), "mask": int(t.get("bUseMask", 0)) != 0,
		"density": float(t.get("flDensity", 1.0)), "height": float(t.get("flHeightScale", 1.0)), "emissive": float(t.get("flEmissive", 0.0)),
		"noise": float(t.get("flNoiseScale", 0.0)), "noise_uv": float(t.get("flNoiseUVScale", 1.0)), "noise_offset": float(t.get("flNoiseOffset", 0.0)),
		"scattering": float(t.get("flScatteringCoeff", 0.5)), "absorption": float(t.get("flAbsorptionCoeff", 0.1)),
		"flow_speed": float(t.get("flFlowSpeed", 1.0)), "flow_power": float(t.get("flFlowPower", 1.0)), "inner": float(t.get("flInnerScale", 0.9)),
		"direct": float(t.get("flLightDirectIntensityScale", 1.0)), "wind": float(t.get("flWindSpeedFactor", 1.0)),
		"color_times": times, "colors": colors}


## weather.gd apply: the wind, the hour and how far the sun lights the place (1: full day).
static func set_weather(wind: Vector3, tod: float, sunny: float) -> void:
	_wind = wind
	_tod = tod
	_sunny = clampf(sunny, 0.0, 1.0)
	for p in _all:
		if p.volume != null:
			p._by_weather()
	_next = 0


static func holds(hours: int, tod: float) -> bool:
	if hours == ALWAYS or tod < 0.0:
		return true
	return (hours == DAY) == (tod >= DAWN and tod < DUSK)


## What is taken from the light on a metre at `uvw` (0-1 in the volume, z up), with the noise at `n` (0-1): fog_volume.gdshader.
static func density_at(f: Dictionary, uvw: Vector3, n := 1.0) -> float:
	var q := uvw * 2.0 - Vector3.ONE
	var r := maxf(absf(q.x), maxf(absf(q.y), absf(q.z))) if int(f.shape) == BOX else q.length()
	var d := 1.0 - smoothstep(minf(float(f.inner), 0.99), 1.0, r)
	d *= exp(-uvw.z / maxf(float(f.height), 0.001))
	d *= lerpf(1.0, clampf(n + float(f.noise_offset), 0.0, 1.0), clampf(float(f.noise), 0.0, 1.0))
	return d * thickness(f)


static func thickness(f: Dictionary) -> float:
	return float(f.density) * (float(f.scattering) + float(f.absorption)) * Rules.num("weather.fog_volume_density", 0.25)


func _ready() -> void:
	set_process(follow.is_valid())


func _process(delta: float) -> void:
	left -= delta
	var at = follow.call()
	if at == null or left <= 0.0:
		let_go()
	else:
		transform = at


func let_go() -> void:
	set_process(false)
	queue_free()


func _enter_tree() -> void:
	_all.append(self)
	var tree := get_tree()
	if not tree.process_frame.is_connected(Places._tick):
		tree.process_frame.connect(Places._tick)
	_next = 0


func _exit_tree() -> void:
	_all.erase(self)
	shown = false
	if volume != null:
		volume.visible = false
	if _all.is_empty():
		var tree := get_tree()
		if tree.process_frame.is_connected(Places._tick):
			tree.process_frame.disconnect(Places._tick)
		var w := get_world_3d()
		if w != null and w.environment != null:
			w.environment.volumetric_fog_enabled = false


static func _tick() -> void:
	if Time.get_ticks_msec() < _next:
		return
	_next = Time.get_ticks_msec() + LOOK_MS
	look()


## Which stand in the picture's reach: the nearest, of each world; its environment's fog goes on and off with them.
static func look() -> void:
	var worlds := {}
	for p in _all:
		var w: World3D = p.get_world_3d()
		if w == null or w.environment == null:
			continue
		if not worlds.has(w):
			worlds[w] = []
		var cam: Camera3D = p.get_viewport().get_camera_3d()
		if cam == null or not p.is_visible_in_tree() or not holds(int(p.data.hours), _tod):
			p._show(false)
			continue
		var half: Vector3 = p.data.half
		var off: Vector3 = (p.global_transform.affine_inverse() * cam.global_position).abs() - half
		var gap := Vector3(maxf(off.x, 0.0), maxf(off.y, 0.0), maxf(off.z, 0.0)).length()
		if gap > reach_of(cam):
			p._show(false)
			continue
		worlds[w].append([gap, p, cam])
	var most := int(Rules.num("weather.fog_most", 32))
	for w in worlds:
		var near: Array = worlds[w]
		near.sort_custom(func(a, b): return a[0] < b[0])
		for i in near.size():
			near[i][1]._show(i < most)
		_air(w.environment, near[0][2] if not near.is_empty() and most > 0 else null)


# OURS: as far behind what the camera looks at as rule weather.fog_reach says.
static func reach_of(cam: Camera3D) -> float:
	var d = cam.get("distance")
	return (float(d) if d != null else 0.0) + Rules.num("weather.fog_reach", 40.0)


static func _air(e: Environment, cam: Camera3D) -> void:
	if e.volumetric_fog_enabled == (cam != null):
		if cam != null:
			e.volumetric_fog_length = reach_of(cam)
		return
	if cam == null:
		e.volumetric_fog_enabled = false
		return
	# nothing of its own: the far fog is the weather's (height_fog.gdshader)
	e.volumetric_fog_density = 0.0
	e.volumetric_fog_albedo = Color.WHITE
	e.volumetric_fog_emission = Color.BLACK
	e.volumetric_fog_gi_inject = 0.0
	e.volumetric_fog_ambient_inject = Rules.num("weather.fog_ambient", 1.0)
	e.volumetric_fog_anisotropy = 0.0
	e.volumetric_fog_sky_affect = 1.0
	e.volumetric_fog_length = reach_of(cam)
	var cells := int(Rules.num("weather.fog_cells", 64))
	RenderingServer.environment_set_volumetric_fog_volume_size(cells, cells)
	e.volumetric_fog_enabled = true


func _show(on: bool) -> void:
	if on and volume == null:
		_make_volume()
	shown = on
	if volume != null and volume.visible != on:
		volume.visible = on


func _make_volume() -> void:
	volume = FogVolume.new()
	volume.size = (data.half as Vector3).abs() * 2.0
	volume.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX if int(data.shape) == BOX else RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
	var m := ShaderMaterial.new()
	m.shader = FogShader
	m.set_shader_parameter("density", thickness(data))
	m.set_shader_parameter("emissive", float(data.emissive))
	m.set_shader_parameter("box", int(data.shape) == BOX)
	m.set_shader_parameter("inner", float(data.inner))
	m.set_shader_parameter("height_scale", float(data.height))
	m.set_shader_parameter("noise_share", float(data.noise))
	m.set_shader_parameter("noise_offset", float(data.noise_offset))
	m.set_shader_parameter("noise_per_m", float(data.noise_uv) / maxf(Rules.num("weather.fog_noise_m", 12.0), 0.1))
	m.set_shader_parameter("churn", float(data.flow_speed) * Rules.num("weather.fog_flow", 0.02))
	if float(data.noise) > 0.0:
		m.set_shader_parameter("noise_tex", _noise_picture())
	volume.material = m
	_by_weather()
	add_child(volume)
	if not _told:
		_told = true
		print("fog volumes: drawn (the engine's volumetric fog)")


func _by_weather() -> void:
	var m: ShaderMaterial = volume.material
	# the game's Z stands for the engine's Y
	m.set_shader_parameter("drift", Vector3(_wind.x, _wind.z, -_wind.y) * float(data.wind))
	var times: PackedFloat32Array = data.color_times
	var n := mini(times.size(), MOST_KEYS)
	var at := PackedFloat32Array()
	var cs := PackedVector3Array()
	at.resize(MOST_KEYS)
	cs.resize(MOST_KEYS)
	for i in n:
		var c := tint(data, i, _sunny)
		at[i] = times[i]
		cs[i] = Vector3(c.r, c.g, c.b)
	if n == 0:
		var c := tint(data, -1, _sunny)
		cs[0] = Vector3(c.r, c.g, c.b)
	m.set_shader_parameter("color_at", at)
	m.set_shader_parameter("colors", cs)
	m.set_shader_parameter("color_count", maxi(n, 1))


## The light the fog gives back: its colour at key `i`, linear, by the scattering's share; less of it where the sun does most of
## the lighting and flLightDirectIntensityScale keeps the sun's light down (OURS: the engine has one share for all lights).
static func tint(f: Dictionary, i: int, sunny: float) -> Color:
	var c: Color = (f.colors as PackedColorArray)[i].srgb_to_linear() if i >= 0 else Color.WHITE
	var s := float(f.scattering) / maxf(float(f.scattering) + float(f.absorption), 1e-4) * lerpf(1.0, clampf(float(f.direct), 0.0, 1.0), sunny)
	return Color(c.r * s, c.g * s, c.b * s)


static func _noise_picture() -> NoiseTexture3D:
	if _noise == null:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 0.06
		n.fractal_octaves = 3
		_noise = NoiseTexture3D.new()
		_noise.width = 48
		_noise.height = 48
		_noise.depth = 48
		_noise.seamless = true
		_noise.noise = n
	return _noise
