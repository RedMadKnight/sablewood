# Lights as Godot draws them, from the fields of LightInstanceData (docs/09_world.md W7): the cutscenes' (igc_player.gd)
# and those placed in the world (scenes.gd), by one make and one fall with the distance. Of the world's lights the few that
# change are kept in lists of their own here, so that a frame asks nothing of the others.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const Weather = preload("res://viewer/weather.gd")

const POINT := 1
const SPOT := 2
const CAPSULE := 3
const AFFECTS_FOG := 6      # eAffectsGeometry: the fog alone (igc_player.gd, HYPOTHESIS)

# Ours (rule lights.world_share): a placed light's energy beside that of a cutscene's lamp of the same intensity under the
# same exposure. 1 by two scales tuned apart: the hero's light, by the game's pictures of play, gives 25 / 1500 = 0.0167 for
# each unit of intensity at a metre, a cutscene's lamp 0.0189.
static var WORLD_SHARE: float = Rules.num("lights.world_share", 1.0)
# Ours (rule lights.brightest): no light of the world lights a thing beside it more than this; far from it, it falls as the
# record says (world_fall).
static var BRIGHTEST: float = Rules.num("lights.brightest", 2.0)
static var NEAREST: float = Rules.num("lights.nearest", 0.3)              # ours, m from the light: where that is measured
# Ours (rule lights.no_weather_exposure): in stops, where no weather is put on: what the game's weathers have by night and in
# most dungeons, and those of its dressing rooms (weather_paperDoll_*).
static var NO_WEATHER: float = Rules.num("lights.no_weather_exposure", 4.0)
static var SPECULAR: float = Rules.num("lights.specular", 0.5)            # ours: as the cutscenes' (cutscene.light_specular)
static var NEAR: float = Rules.num("lights.moving_near", 60.0)            # ours, m: a light flickers while its reach comes so near the camera
static var MOVED: int = Rules.whole("lights.moved_per_frame", 40)         # ours: how many of the near ones flicker in a frame, in turns
static var PER_FRAME: int = Rules.whole("lights.turned_per_frame", 40)    # ours: how many lights take a new exposure in a frame, or their first
static var CAPSULE_PARTS: int = Rules.whole("lights.capsule_parts", 3)    # ours: a capsule is a row of point lights, of this many at most
const LOOK_EVERY := 0.5      # ours, s: how often the near ones are looked for
const EXPOSURE_STEP := 0.05  # ours, stops: a smaller change of the weather is not put on
const DAY_STEP := 0.002      # ours, of a day (3 minutes): how far the clock goes before the lights by day follow

# W7h. Whom a light lights: eAffectsGeometry. HYPOTHESIS, by the definitions that say it in their names: 1 the heroes ("playerOnly",
# "ManualHeroDirect", the glow on a caster's face), 2 the monsters ("..heal_light_monsters_loop"), 3 and 5 what is no living thing
# ("..spawn_environment", "..heal_light_environment_loop", the blows on the ground); 4 (65 placed, 47 definitions) is not known: as 0, all.
# OURS: the living stand on render layers of their own in place of the first, so that a light can leave them out or take them alone.
const HEROES := 1 << 18
const LIVING := 1 << 17
const EVERYTHING := 0xFFFFF
static func lit_by(affects: int) -> int:
	if affects == AFFECTS_FOG:
		return 0
	if not Rules.flag("lights.by_kind", true):
		return EVERYTHING
	return {1: HEROES, 2: LIVING, 3: EVERYTHING & ~(HEROES | LIVING), 5: EVERYTHING & ~(HEROES | LIVING)}.get(affects, EVERYTHING)


## The drawn parts of a hero or of another living one put on their layer.
static func mark(body: Node, layer: int) -> void:
	for n in body.find_children("*", "GeometryInstance3D", true, false):
		if (n as GeometryInstance3D).layers & 1:
			(n as GeometryInstance3D).layers = (n as GeometryInstance3D).layers & ~1 | layer


# A light placed in the world: its node and the fields its energy is worked out of.
class Lamp:
	var node: Light3D
	var intensity: float
	var top: float                   # the curve's brightest
	var radius: float
	var bias: float
	var keys: PackedVector2Array      # the intensity's: time, value
	var times: PackedFloat32Array     # the colour's
	var colors: PackedColorArray
	var radii: PackedVector2Array     # the radius's
	var hours := 0                    # W7h: HourLit
	var group := 0                    # W7i: eLightGroup
	var color := Color.WHITE          # the record's, and its fog, and its flicker, for those of a group
	var fog := 1.0
	var own_flicker := [Vector2.ZERO, Vector2.ZERO]
	var period: float
	var loop := Vector2(0, 1)
	var by_day := false
	var scale := 0.0                  # the energy of one unit of intensity now
	var at := Vector3.INF             # where it stands, once it is in the tree (they stay)
	var base := 0.0                   # its energy now without the flicker
	var flicker := Vector2.ZERO       # W7f: tFlickerAmount, tFlickerDelay, flDanceRadius, tDanceDelay
	var flicker_delay := Vector2.ZERO
	var dance := 0.0
	var dance_delay := Vector2.ZERO
	var level := Vector4(1, 1, 0, 0)  # the flicker's last share and next one, since when and till when (s)
	var home := Vector3.ZERO          # its place by the record, and the dance's last step and next one from it
	var step_from := Vector3.ZERO
	var step_to := Vector3.ZERO
	var step_time := Vector2.ZERO
	var along: Array[Light3D] = []    # W7g: the other lights of a capsule

	func shine(energy: float) -> void:
		node.light_energy = energy
		for n in along:
			n.light_energy = energy

	func tint(c: Color) -> void:
		node.light_color = c
		for n in along:
			n.light_color = c

# W7h. unk_56127ed of a light: 0 always, 1 by day, 2 by night. HYPOTHESIS: as the same field of a volume of fog, whose records are named so
# (fog_volumes.gd holds). Put out it costs nothing.
const FogVolumes = preload("res://viewer/fog_volumes.gd")
var _by_hour := []

# W7i. What the weather in force says of a group of lights (weather.gd light_groups) is laid over the group's own. HYPOTHESIS, by the
# fields' names: pathColor, pathIntensity, pathRadius and the flicker stand in place of the light's, pathIntensityScaler and
# flFogIntensityScale multiply. Not used: pathShadowIntensity (8 weathers; the lamps throw no shadow), pathFalloff (2).
var groups := {}
var _grouped := []           # the lights of a group

static var exposure_now := NO_WEATHER      # the last weather's (effect_lights.gd)
var exposure := NO_WEATHER
var day := 0.0               # the time of day, 0-1 from midnight
var asked := 0               # curves worked out in the last tick (the check)
var _all := []               # the world's lights
var _by_day := []            # those whose curves run over the day
var _moving := []            # those that go round by the seconds
var _near := []              # of _moving, those near the camera
var _to_turn := []           # waiting for the new exposure or hour
var _look := 0.0
var _turn := 0
var _t := 0.0


# A cutscene's light: its fall by the record alone. Its energy is the caller's: the meta "unit" is what a light of
# intensity 1 has.
static func make(kind: int, radius: float, half_angle: float, hotspot: float, bias: float, color: Color) -> Light3D:
	var node := _shape(kind, maxf(radius, 0.1), half_angle, hotspot)
	if node == null:
		return null
	var f := falloff(maxf(radius, 0.1), bias)
	node.set(&"omni_attenuation" if kind == POINT else &"spot_attenuation", f.y)
	node.set_meta("unit", f.x)
	node.light_color = color
	return node


# A point (1) or spot (2) light in the game's terms, turned so that it shines along the parent's +Z (W7a). Other types
# (0 directional) are not drawn: null; a capsule (3) is made of points (world_light).
static func _shape(kind: int, radius: float, half_angle: float, hotspot: float) -> Light3D:
	var node: Light3D
	if kind == POINT:
		var o := OmniLight3D.new()
		o.omni_range = radius
		node = o
	elif kind == SPOT:
		var s := SpotLight3D.new()
		s.spot_range = radius
		var ang := clampf(half_angle, 0.02, 1.553)
		s.spot_angle = rad_to_deg(ang)
		# full inside the hotspot, 0 at the edge: Godot's one exponent, set so that the light is
		# half as strong midway between the two
		var rim := (1.0 - cos((minf(maxf(hotspot, 0.0), ang) + ang) * 0.5)) / (1.0 - cos(ang))
		s.spot_angle_attenuation = clampf(log(0.5) / log(clampf(rim, 0.01, 0.95)), 0.2, 12.0)
		s.transform = Transform3D(Basis(Vector3.RIGHT, PI), Vector3.ZERO)
		node = s
	else:
		return null
	node.shadow_enabled = false
	return node


# x: the energy of a light of intensity 1, y: Godot's distance exponent, for 1 / (d^2 + bias^2).
# HYPOTHESIS: pathFalloffBias softens the light near its source so (IGC_POP_8550's 7500 with a
# bias of 5.5 stands 4 m from the hero). Godot has a plain power of d, so the power that agrees at
# half the bias and at half the radius (or the bias, if larger) is taken; without a bias, 1 / d^2.
static func falloff(radius: float, bias: float) -> Vector2:
	if bias <= 0.01:
		return Vector2(1.0, 2.0)
	var d1 := bias * 0.5
	var d2 := maxf(radius * 0.5, bias)
	var f1 := 1.0 / (d1 * d1 + bias * bias)
	var f2 := 1.0 / (d2 * d2 + bias * bias)
	var p := log(f1 / f2) / log(d2 / d1)
	return Vector2(f1 * pow(d1, p), p)


# The same for a light of the world, whose energy at a metre is `most` at its brightest, so that nothing beside it gets more
# than BRIGHTEST: most / (d^2 + bias^2 + most / BRIGHTEST), the light and that limit together as two resistances are; far away
# it is most / d^2 as before. Godot's power of d grows without end near the source (40 instead of 2 at 0.1 m), so the power is
# no more than what gives BRIGHTEST at NEAREST; the price is up to half of the light in the middle of a long reach.
static func world_fall(radius: float, bias: float, most: float) -> Vector2:
	var b2 := bias * bias + maxf(most, 0.0) / maxf(BRIGHTEST, 0.01)
	var b := sqrt(b2)
	var d1 := clampf(b * 0.5, minf(0.05, radius * 0.1), radius * 0.25)
	var d2 := clampf(b, radius * 0.5, radius * 0.75)
	var f2 := 1.0 / (d2 * d2 + b2)
	var p := log((d2 * d2 + b2) / (d1 * d1 + b2)) / log(d2 / d1)
	if most > 0.0:
		p = clampf(log(BRIGHTEST / (most * f2)) / log(d2 / minf(NEAREST, radius * 0.25)), 0.0, p)
	return Vector2(f2 * pow(d2, p), p)


# A curve's place at `ph`: [the key before, the key after, the share between]. The ends hold.
static func _between(times: PackedFloat32Array, ph: float) -> Vector3:
	var n := times.size()
	for i in n:
		if ph <= times[i]:
			if i == 0:
				return Vector3.ZERO
			return Vector3(i - 1, i, clampf((ph - times[i - 1]) / maxf(times[i] - times[i - 1], 1e-4), 0.0, 1.0))
	return Vector3(n - 1, n - 1, 0.0)


static func value_at(keys: PackedVector2Array, ph: float) -> float:
	var before := keys[0]
	if ph <= before.x:
		return before.y
	for key in keys:
		if ph <= key.x:
			return lerpf(before.y, key.y, clampf((ph - before.x) / maxf(key.x - before.x, 1e-4), 0.0, 1.0))
		before = key
	return before.y


static func color_at(times: PackedFloat32Array, colors: PackedColorArray, ph: float) -> Color:
	var b := _between(times, ph)
	return colors[int(b.x)].lerp(colors[int(b.y)], b.z)


# Where the day's curve is read at `tod`. One whose last key stands before the evening goes back in the afternoon the way it
# came in the morning, as the weathers' do (weather.gd sample; 6,351 of 10,460 such curves end by noon); the others say the whole
# day (their last key 0.7-1.0, and 4,019 of 4,109 end at the value they began with).
const WHOLE_DAY := 0.6       # ours: between the two kinds (no curve's last key stands from 0.55 to 0.65)
static func day_time(last_key: float, tod: float) -> float:
	return 1.0 - tod if tod > 0.5 and last_key < WHOLE_DAY else tod


# Where in its curve a light that goes round is after `t` seconds: `period` (nSystemDuration) is the whole curve's; from
# `loop`.y it goes back to `loop`.x. A loop of no length (1 to 1) stays at its end.
static func turn_time(t: float, period: float, loop: Vector2) -> float:
	var ph := t / maxf(period, 0.05)
	if ph <= loop.y:
		return ph
	var l := loop.y - loop.x
	return loop.y if l <= 1e-4 else loop.x + fposmod(ph - loop.x, l)


# A light of a layout (SwStorage's "lights"), or null for one that is not drawn: a type not known, or never lit. One for the
# fog alone lights the volumes of fog (fog_volumes.gd) and nothing else; how strongly each does is its flIntensityForFog.
func world_light(l: Dictionary) -> Node3D:
	if l.get("of_thing", false) and not Rules.flag("lights.of_things", true):
		return null
	var fog_only := int(l.get("affects", 0)) == AFFECTS_FOG
	if fog_only and not Rules.flag("weather.fog_volumes", true):
		return null
	var e := Lamp.new()
	e.intensity = l.intensity
	e.top = e.intensity
	if l.has("period"):   # one that changes
		e.keys = l.get("intensities", PackedVector2Array())
		e.times = l.get("color_times", PackedFloat32Array())
		e.colors = l.get("colors", PackedColorArray())
		e.period = l.period
		e.loop = l.get("loop", Vector2(0, 1))
		e.by_day = l.get("by_day", false)
		e.radii = l.get("radii", PackedVector2Array())
		for k in e.keys:
			e.top = maxf(e.top, k.y)
	if e.top <= 0.0:
		return null
	e.radius = maxf(float(l.radius), 0.1)
	e.bias = l.bias
	var capsule := int(l.type) == CAPSULE
	var node := _shape(POINT if capsule else int(l.type), e.radius, float(l.falloff), float(l.hotspot))
	if capsule:
		var at := capsule_places(float(l.get("width", 0.0)), e.radius, CAPSULE_PARTS)
		if at.is_empty():
			node.free()
			return null
		node.set(&"omni_range", e.radius + 0.5 * float(l.get("width", 0.0)) / at.size())
		node.position = at[0]
		for i in range(1, at.size()):
			var other := node.duplicate() as Light3D
			other.position = at[i] - at[0]
			e.along.append(other)
		for n in e.along:
			node.add_child(n)
	if node == null:
		return null
	node.light_color = l.color
	node.light_specular = SPECULAR
	node.light_volumetric_fog_energy = maxf(float(l.get("fog", 1.0)), 0.0)
	node.light_cull_mask = lit_by(int(l.get("affects", 0)))      # (the engine's fog does not ask it)
	for n in e.along:
		for what in [&"light_color", &"light_specular", &"light_volumetric_fog_energy", &"light_cull_mask"]:
			n.set(what, node.get(what))
		n.light_energy = 0.0
	node.transform = Transform3D(Basis(l.rotation), l.position) * node.transform
	e.node = node
	e.color = l.color
	e.fog = node.light_volumetric_fog_energy
	e.group = int(l.get("group", 0)) if Rules.flag("lights.by_group", true) else 0
	_all.append(e)
	if e.group > 0:
		_grouped.append(e)
	if not e.keys.is_empty() or not e.times.is_empty() or not e.radii.is_empty():
		(_by_day if e.by_day else _moving).append(e)
	if Rules.flag("lights.flicker", true):
		e.flicker = l.get("flicker", Vector2.ZERO)
		e.flicker_delay = l.get("flicker_delay", Vector2.ZERO)
		e.dance = float(l.get("dance", 0.0))
		e.dance_delay = l.get("dance_delay", Vector2.ZERO)
		e.home = node.position
		e.own_flicker = [e.flicker, e.flicker_delay]
		if (e.group > 0 or e.flicker != Vector2.ZERO or e.dance > 0.0) and (_moving.is_empty() or _moving[-1] != e):
			_moving.append(e)
	node.light_energy = 0.0      # until its turn (tick): a piece of the world brings up to 300 at once
	_to_turn.append(e)
	e.hours = int(l.get("hours", 0))
	if e.hours != FogVolumes.ALWAYS and Rules.flag("lights.hours", true):
		var at := Node3D.new()      # (whether it is there at all is another's to say: scenes.gd _by_condition)
		at.add_child(node)
		node.visible = FogVolumes.holds(e.hours, day)
		_by_hour.append(e)
		return at
	return node


# Weather.apply: the weather's exposure (stops), and the time of day, or less than 0 in a cutscene (the clock stays).
func set_weather(stops: float, tod: float, p_groups := {}) -> void:
	if tod >= 0.0 and p_groups != groups:
		groups = p_groups
		_to_turn.append_array(_grouped)
	if absf(stops - exposure) > EXPOSURE_STEP:
		exposure = stops
		exposure_now = stops
		if tod >= 0.0:
			day = tod
		_to_turn = _all.duplicate()
	elif tod >= 0.0 and absf(tod - day) > DAY_STEP:
		day = tod
		_to_turn.append_array(_by_day)
	if tod >= 0.0:
		for e: Lamp in _by_hour:
			if _stands(e):
				var on := FogVolumes.holds(e.hours, tod)
				if e.node.visible != on:
					e.node.visible = on


# A light's energy, fall and colour for the exposure and the hour there are.
func _set_light(e: Lamp) -> void:
	var unit := Weather.LIGHT_UNIT * Weather.LAMP_SHARE * WORLD_SHARE * pow(2.0, exposure)
	var g: Dictionary = groups.get(e.group, {})
	var now: float = g.get("intensity", e.intensity)
	var most: float = maxf(e.top, now)
	if e.by_day:
		if not e.keys.is_empty() and not g.has("intensity"):
			now = value_at(e.keys, day_time(e.keys[-1].x, day))
		most = now
		if not e.times.is_empty():
			e.tint(color_at(e.times, e.colors, day_time(e.times[-1], day)))
		if not e.radii.is_empty():
			_reach_to(e, value_at(e.radii, day_time(e.radii[-1].x, day)))
	if e.group > 0:
		unit *= maxf(float(g.get("scale", 1.0)), 0.0)
		if g.has("color") or e.times.is_empty():
			e.tint(g.get("color", e.color))
		for n in [e.node] + e.along:
			n.light_volumetric_fog_energy = e.fog * maxf(float(g.get("fog", 1.0)), 0.0)
		if g.has("radius"):
			_reach_to(e, float(g.radius))
		elif e.radii.is_empty():
			_reach_to(e, e.radius)
		if Rules.flag("lights.flicker", true):
			e.flicker = g.get("flicker", e.own_flicker[0])
			e.flicker_delay = g.get("flicker_delay", e.own_flicker[1])
			e.level = Vector4(1, 1, 0, 0) if e.flicker == Vector2.ZERO else e.level
	var f := world_fall(e.radius, e.bias, most * unit)
	e.node.set(&"omni_attenuation" if e.node is OmniLight3D else &"spot_attenuation", f.y)
	for n in e.along:
		n.set(&"omni_attenuation", f.y)
	e.scale = unit * f.x / (e.along.size() + 1)
	e.base = maxf(now, 0.0) * e.scale
	e.shine(e.base * e.level.x)


# A light whose radius changes (175 of 72,178; its fall stays that of its first).
static func _reach_to(e: Lamp, radius: float) -> void:
	for n in [e.node] + e.along:
		n.set(&"omni_range" if n is OmniLight3D else &"spot_range", maxf(radius, 0.1))


# W7g. Where the point lights of a capsule of this length stand along its X. HYPOTHESIS: X: of the capsules with another one by
# them 70 have it along their X, 48 along Y, 28 along Z. OURS: as many as it is times longer than it reaches.
static func capsule_places(width: float, radius: float, most: int) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var n := clampi(ceili(width / maxf(radius, 0.5)), mini(1, most), most)
	for i in n:
		out.append(Vector3(((i + 0.5) / n - 0.5) * width, 0, 0))
	return out


# W7f. A pair of the record: the least, and what chance adds to it at most.
static func _chance(pair: Vector2) -> float:
	return pair.x + randf() * pair.y


# The share of its light a lamp that flickers gives at `t`. HYPOTHESIS: tFlickerAmount is the share taken from it (none is over
# 0.7), a new one each tFlickerDelay seconds. OURS: it goes from one to the next evenly, and lasts SOONEST at least.
const SOONEST := 0.02     # ours, s: some delays are 0
static func flicker_at(e: Lamp, t: float) -> float:
	if t >= e.level.w:
		e.level = Vector4(e.level.y, clampf(1.0 - _chance(e.flicker), 0.0, 1.0), t, t + maxf(_chance(e.flicker_delay), SOONEST))
	return lerpf(e.level.x, e.level.y, clampf((t - e.level.z) / (e.level.w - e.level.z), 0.0, 1.0))


# How far from its place a light that dances stands at `t`: HYPOTHESIS: each tDanceDelay seconds at another point no further
# off than flDanceRadius. OURS: it goes there evenly.
static func dance_at(e: Lamp, t: float) -> Vector3:
	if t >= e.step_time.y:
		e.step_from = e.step_to
		e.step_to = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).limit_length(1.0) * e.dance
		e.step_time = Vector2(t, t + maxf(_chance(e.dance_delay), SOONEST))
	return e.step_from.lerp(e.step_to, clampf((t - e.step_time.x) / (e.step_time.y - e.step_time.x), 0.0, 1.0))


static func _stands(e: Lamp) -> bool:
	return is_instance_valid(e.node)


# Each frame: some of those that wait for a new exposure, and those near the camera that flicker (MOVED of them, in turns).
func tick(delta: float, camera: Vector3) -> void:
	asked = 0
	_t += delta
	if not _to_turn.is_empty():
		var from := maxi(_to_turn.size() - PER_FRAME, 0)
		for i in range(from, _to_turn.size()):
			if _stands(_to_turn[i]):
				_set_light(_to_turn[i])
		_to_turn.resize(from)
	_look -= delta
	if _look <= 0.0:
		_look = LOOK_EVERY
		_look_near(camera)
	for i in mini(MOVED, _near.size()):
		_turn = (_turn + 1) % _near.size()
		var e: Lamp = _near[_turn]
		if not is_instance_valid(e.node):
			continue
		asked += 1
		var ph := turn_time(_t, e.period, e.loop)
		var g: Dictionary = groups.get(e.group, {})
		if not e.by_day and not e.keys.is_empty() and not g.has("intensity"):
			e.base = maxf(value_at(e.keys, ph), 0.0) * e.scale
			e.shine(e.base)
		if not e.by_day and not e.times.is_empty() and not g.has("color"):
			e.tint(color_at(e.times, e.colors, ph))
		if not e.by_day and not e.radii.is_empty():
			_reach_to(e, value_at(e.radii, ph))
		if e.flicker != Vector2.ZERO:
			e.shine(e.base * flicker_at(e, _t))
		if e.dance > 0.0:
			e.node.position = e.home + dance_at(e, _t)


func _look_near(camera: Vector3) -> void:
	_moving = _moving.filter(_stands)   # those of the chunks left behind are gone with them
	_near.clear()
	for e: Lamp in _moving:
		if e.at == Vector3.INF:
			if not e.node.is_inside_tree():
				continue
			e.at = e.node.global_position
		if e.at.distance_to(camera) < NEAR + e.radius and e.node.is_visible_in_tree():
			_near.append(e)


# When a piece of the world has gone (or before many come): the lists without what went.
func tidy() -> void:
	_all = _all.filter(_stands)
	_by_day = _by_day.filter(_stands)
	_grouped = _grouped.filter(_stands)
	_by_hour = _by_hour.filter(_stands)


func count() -> Dictionary:
	return {"all": _all.size(), "by_day": _by_day.size(), "moving": _moving.size(), "near": _near.size(), "waiting": _to_turn.size(), "by_hour": _by_hour.size()}
