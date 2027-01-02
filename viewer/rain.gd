extends RefCounted
# The rain on the ground in play (docs/14 "Rain"): the splashes about the hero, and whether the ground is wet.
#
# WHEN IT RAINS a weather's own record says (weather.gd read): hOptionalWeatherFields.eEffectType 0 rain, 1 snow, 2 and -1
# nothing (HYPOTHESIS by the names and particles of those that have each), pathWeatherIntensity how hard by the time of day.
# Which weather holds: the inside of a weather volume, the level area, the world (prologue.gd _weather_place). No record draws
# lots; the game's server may lay another weather or strength over a world (WorldSyncedData), which the files do not hold.
#
# THE FALLING DROPS are the weather's particles (weather.gd `vfx`). 90 of the 206 weathers that rain name none: caves,
# interiors, Hell, where the rain wets and does not fall to be seen. So none are made up.
#
# SPLASHES: ptRainSplashSurfaceParticles, three particles by the kind of ground: 0 hard, 1 water, 2 soft (by their names,
# g_rainImpact_hard, _water, _soft), in the box GlobalAVData.wpRainVolumeMin to wpRainVolumeMax (8 m each way, 10 m up),
# HYPOTHESIS about the hero.
#
# WET: fForceWetness 1: always (caves and jungles), 0: never (interiors); not said: while it rains, GlobalAVData
# .flWetnessTargetMultiplier times as wet as it rains hard, and flWetnessDecayRate less each second after (HYPOTHESIS: of
# the whole; 0.0025 dries in some seven minutes). Then a ground is its SurfaceDefinition.snoOverrideWhenWet (step_looks.gd).

const Rules = preload("res://viewer/rules.gd")
const Reading = preload("res://viewer/reading.gd")

enum { HARD, WATER, SOFT }
const SURFACES := 43
const GLOBALS := 21

static var _globals := {}      # {"low", "high", "decay", "most"}
static var _kinds := {}        # surface -> HARD, WATER, SOFT

var wetness := 0.0
var _w := {}
var _node: Node3D = null
var _emitters := []            # [kind, CPUParticles3D, its share of the ground's splashes at strength 1, by place]
var _key := ""
var _at := Vector3.INF
var _wait := 0.0
var _told := ""
var places := [0, 0, 0]        # how many places of each kind were found last


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


static func _vec(v, instead: Vector3) -> Vector3:
	return Vector3(float(v[0]), float(v[1]), float(v[2])) if v is Array and v.size() >= 3 else instead


## What the records say for all weathers, read once (where records may be read).
static func learn(st) -> void:
	if not _globals.is_empty() or st == null or not Reading.may():
		return
	var r := {}
	for x in st.toc_entries(GLOBALS):
		if String(x.name) == "av":
			var g = JSON.parse_string(st.record_json(int(x.id)))
			var of = g.get("ptContent") if g is Dictionary else null
			r = of[0] if of is Array and not (of as Array).is_empty() and of[0] is Dictionary else {}
	var all := {}
	for x in st.toc_entries(SURFACES):
		var s = JSON.parse_string(st.record_json(int(x.id)))
		if s is Dictionary:
			all[int(x.id)] = s
	for id in all:
		_kinds[id] = kind_of(all, id)
	_globals = {"low": _vec(r.get("wpRainVolumeMin"), Vector3(-8, -8, 0)), "high": _vec(r.get("wpRainVolumeMax"), Vector3(8, 8, 10)),
		"decay": float(r.get("flWetnessDecayRate", 0.0025)), "most": float(r.get("flWetnessTargetMultiplier", 1.25))}


## Hard, water or soft. HYPOTHESIS (no record says it for a surface): a liquid (fLiquid), or what splashes by itself (Mud's
## snoSplashParticle), is water; what is grass (fGrass) or turns to grass or mud when wet (snoOverrideWhenWet) is soft. The
## contexts' rain sounds sort them alike (AudioContextDefinition.arRainSounds: grass, vegetation and dirt; stone and wood; water and mud).
static func kind_of(all: Dictionary, id: int) -> int:
	var seen := {}
	var first := true
	while all.has(id) and not seen.has(id):
		seen[id] = true
		var s: Dictionary = all[id]
		if int(s.get("fLiquid", 0)) != 0:
			return WATER
		if _sno(s.get("snoSplashParticle")) > 0:
			return WATER if first else SOFT
		if int(s.get("fGrass", 0)) != 0:
			return SOFT
		first = false
		id = _sno(s.get("snoOverrideWhenWet"))
	return HARD


## The weather now, as weather.gd read() gives it ({}: none known).
func lay(view, w: Dictionary) -> void:
	_w = w
	var st = view.get_node("/root/Game").storage if view.is_inside_tree() and view.has_node("/root/Game") else null
	learn(st)
	var splash: Array = w.get("splash", [-1, -1, -1])
	# ours: where the weather lets no drops fall (its list of particles is empty: a house's inside), none splash
	var falls := float(w.get("rain", 0.0)) > 0.0 and not (w.get("vfx", []) as Array).is_empty() and splash.any(func(s): return int(s) > 0)
	var key := "%s %s" % [splash, snappedf(float(w.get("rain", 0.0)), 0.05)] if falls and Rules.flag("rain.splashes_on", true) else ""
	if key == _key and (key == "" or is_instance_valid(_node)):
		return
	_key = key
	_let_go()
	if key == "" or view.get("world") == null:
		return
	_node = Node3D.new()
	_node.name = "RainSplashes"
	(view.world as Node3D).add_child(_node)
	for kind in 3:
		var e := _emitter(view, int(splash[kind]))
		if e != null:
			_node.add_child(e)
			_emitters.append([kind, e])
	_at = Vector3.INF


func _let_go() -> void:
	if is_instance_valid(_node):
		_node.queue_free()
	_node = null
	_emitters = []


# The records' own number is none (pathSystemCount and pathSystemBurst 0 or empty): the rain gives it (spread).
static func _emitter(view, particle: int) -> CPUParticles3D:
	if particle <= 0:
		return null
	if not view.particle_defs.has(particle):
		view.particle_defs[particle] = view.get_node("/root/Game").storage.particle(particle)
	var e: CPUParticles3D = view._emitter({"particle": particle, "position": Vector3.ZERO, "rotation": Quaternion.IDENTITY, "scale": 1.0, "count": 1})
	if e == null:
		return null
	e.explosiveness = 0.0
	e.one_shot = false
	e.emission_shape = CPUParticles3D.EMISSION_SHAPE_POINTS
	e.emitting = false
	return e


## Every frame in play.
func tick(view, dt: float) -> void:
	soak(dt)
	if view.get("step_looks") != null:
		view.step_looks.wet = wet()
	if view.get("step_sound") != null and is_instance_valid(view.step_sound):
		view.step_sound.wet = wet()
	_wait -= dt
	if _emitters.is_empty() or not is_instance_valid(_node) or _wait > 0.0 or view.hero == null or not is_instance_valid(view.hero):
		return
	_wait = 0.25
	var at: Vector3 = (view.hero as Node3D).position
	if at.distance_to(_at) < Rules.num("rain.places_every", 3.0):
		return
	_at = at
	spread(find_places(view, at))
	if places == [0, 0, 0]:      # the walk grid may not stand yet, or he is under a roof: asked again in a second (ours)
		_at = Vector3.INF
		_wait = 1.0
	elif _told != _key:
		_told = _key
		print("rain: %.2f hard, places on hard ground, water, soft ground %s, splashes at once %s, wet %.2f" % [float(_w.get("rain", 0.0)), places,
			_emitters.map(func(x): return x[1].amount if x[1].emitting else 0), wetness])


## How wet the ground is after `dt` s more of this weather, 0 to 1.
func soak(dt: float) -> void:
	var force = _w.get("force_wet")
	var rain := float(_w.get("rain", 0.0))
	if force != null:
		wetness = 1.0 if int(force) != 0 else 0.0
	elif rain > 0.0:
		wetness = maxf(wetness, minf(rain * float(_globals.get("most", 1.25)), 1.0))
	else:
		wetness = maxf(wetness - float(_globals.get("decay", 0.0025)) * dt, 0.0)


## Ours (rule rain.wet_from): how wet a ground must be to be the wet kind.
func wet() -> bool:
	return wetness >= Rules.num("rain.wet_from", 0.2) and wetness > 0.0


## Where drops may fall about `at`: [[places on hard ground], [on water], [on soft]]. Ours: rain.places tries, evenly by chance;
## the grid's ground under each; none under a roof (a weather volume).
func find_places(view, at: Vector3) -> Array:
	var out := [PackedVector3Array(), PackedVector3Array(), PackedVector3Array()]
	var st = view.ground if view.get("ground") != null else view.get_node("/root/Game").storage      # (ground: a check's)
	var low: Vector3 = _globals.get("low", Vector3(-8, -8, 0))
	var high: Vector3 = _globals.get("high", Vector3(8, 8, 10))
	var sounds = view.get("area_sound")
	if st == null or not st.has_method("nav_ground") or sounds == null or not is_instance_valid(sounds):
		return out
	for i in Rules.whole("rain.places", 96):
		var p := at + Vector3(randf_range(low.x, high.x), randf_range(low.y, high.y), 0.5)
		var z = st.nav_ground(p)
		if z == null or sounds.weather_at(Vector3(p.x, p.y, float(z) + 0.5)) > 0:
			continue
		p.z = float(z) + Rules.num("rain.splash_up", 0.03)
		out[int(_kinds.get(int(sounds.surface_at(p)), HARD))].append(p)      # (no `as`: it would add to a copy)
	return out


## Puts the splashes on those places: rain.splashes a second and square metre at full strength (ours), as many on each kind of
## ground as it has places.
func spread(found: Array) -> void:
	var all := 0
	for k in 3:
		places[k] = (found[k] as PackedVector3Array).size()
		all += places[k]
	var size: Vector3 = _globals.get("high", Vector3(8, 8, 10)) - _globals.get("low", Vector3(-8, -8, 0))
	var tried := maxi(Rules.whole("rain.places", 96), 1)
	for x in _emitters:
		var e: CPUParticles3D = x[1]
		var n: int = places[x[0]]
		e.emitting = n > 0
		if n == 0:
			continue
		var each := Rules.num("rain.splashes", 2.0) * float(_w.get("rain", 0.0)) * size.x * size.y * float(n) / float(tried)
		var amount := clampi(ceili(each * e.lifetime), 1, Rules.whole("weather.most_particles", 2000))
		if absi(amount - e.amount) * 4 > e.amount:      # (a new amount begins them all anew)
			e.amount = amount
		e.emission_points = found[x[0]]
