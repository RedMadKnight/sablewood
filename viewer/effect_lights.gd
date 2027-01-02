# The lights an effect group brings (docs/14_effects.md E12, 09 W7h): an Add- or SpawnObject event of a LightDefinition (group 23), or with the
# light in the event itself (ptLightInstanceData). Of the record:
#   tInstanceData: what lamps.gd takes of a placed light, its curves of strength, colour, radius, cone and fall all played over
#       nSystemDuration seconds; tStateA's loop of the strength's curve; tFlickerAmount.., flDanceRadius..; flOutroDuration: how long it
#       takes to go out; flIntensityForFog, eAffectsGeometry 6 (the fog alone);
#   the event's tDuration, or nSystemDuration for one whose strength ends at nothing (2,498 of 3,889, the blows and bursts) and for one of an
#       effect that is over by itself; the others shine until what brought them ends (HYPOTHESIS; dwFlags bit 0 does not say it: the lights
#       of buffs, portals and missiles are without it as often as with it); dwMaxInstances: no more of it at once (the oldest goes); nPriority: which one goes when
#       there are too many lights (rule lights.effects_most, OURS).
# The strength is a placed light's: by the weather's exposure, and no thing beside it burns (lamps.gd world_fall).
# NOT USED: dwFlags, unk_383f1ce, unk_b9c2829, tSystemDurationScalar, the projected picture (Godot projects only from lights with shadows), shadows
#   (an effect's light is there for a moment and each costs the scene drawn again).
extends Node3D

const Curves = preload("res://viewer/effect_curves.gd")
const Lamps = preload("res://viewer/lamps.gd")
const Weather = preload("res://viewer/weather.gd")
const Rules = preload("res://viewer/rules.gd")
const GROUP := 23
const DARK := 0.05                   # ours: the share of its brightest a curve that "ends at nothing" ends under

static var _living := []             # all of them, the oldest first
static var spent := 0                # microseconds (the check)

var sno := 0
var priority := 0.0
var _d := {}
var _where: Callable
var _age := 0.0
var _until := INF
var _out := -1.0                     # since when it goes out, s of its age; below 0: it does not
var _was := Transform3D(Basis.IDENTITY, Vector3.INF)
var _node: Light3D = null
var _lamp: Lamps.Lamp = null         # its flicker and dance
var _strong := 1.0
var _far := 1.0


## The curves of a light's tInstanceData: {name -> [[time, value]..]}, and its plain fields; {} when it never shines or is of no kind drawn.
static func of_instance(li) -> Dictionary:
	if not (li is Dictionary) or not (li.get("tStateA") is Dictionary):
		return {}
	var a: Dictionary = li.tStateA
	var out := {"type": int(li.get("eType", 1)), "period": maxf(float(li.get("nSystemDuration", 1.0)), 0.05), "outro": maxf(0.0, float(li.get("flOutroDuration", 0.0))),
		"fog": maxf(0.0, float(a.get("flIntensityForFog", 1.0))), "affects": int(li.get("eAffectsGeometry", 0)), "flags": int(li.get("dwFlags", 0)),
		"flicker": _pair(li.get("tFlickerAmount")), "flicker_delay": _pair(li.get("tFlickerDelay")),
		"dance": maxf(0.0, float(li.get("flDanceRadius", 0.0))), "dance_delay": _pair(li.get("tDanceDelay")), "loop": Vector2(0, 1)}
	for k in [["strength", "pathIntensity"], ["radius", "pathRadius"], ["bias", "pathFalloffBias"], ["cone", "pathFalloff"], ["hotspot", "pathHotspot"], ["width", "pathWidth"]]:
		out[k[0]] = _keys(a.get(k[1]))
	var h = a.pathIntensity.get("tHeader") if a.get("pathIntensity") is Dictionary else null
	if h is Dictionary:
		out.loop = Vector2(float(h.get("tLoopPointStart", 0.0)), float(h.get("tLoopPointEnd", 1.0)))
	var times := PackedFloat32Array()
	var colors := PackedColorArray()
	for nd in a.pathColor.get("ptArrayNodes", []) if a.get("pathColor") is Dictionary else []:
		var c = nd.get("tValueMin")
		if c is Array and (c as Array).size() >= 3:
			times.append(float(nd.get("tTime", 0.0)))
			colors.append(Color8(int(c[0]), int(c[1]), int(c[2])))
	out["times"] = times
	out["colors"] = colors
	var top := 0.0
	for k in out.strength:
		top = maxf(top, k.y)
	out["top"] = top
	out["flash"] = (out.strength as PackedVector2Array).size() > 1 and out.strength[-1].y <= DARK * top
	return out if top > 0.0 and out.type in [Lamps.POINT, Lamps.SPOT, Lamps.CAPSULE] else {}


static func _pair(v) -> Vector2:
	return Vector2(float(v[0]), float(v[1])) if v is Array and (v as Array).size() >= 2 else Vector2.ZERO


# (A key's value is a range; of the 3,889 definitions' it is one number in nearly all: its middle.)
static func _keys(path) -> PackedVector2Array:
	var out := PackedVector2Array()
	for nd in path.get("ptArrayNodes", []) if path is Dictionary else []:
		out.append(Vector2(float(nd.get("tTime", 0.0)), 0.5 * (float(nd.get("tValueMin", 0.0)) + float(nd.get("tValueMax", nd.get("tValueMin", 0.0))))))
	return out


## The event's light; {} when it brings none.
static func of_event(ev: Dictionary) -> Dictionary:
	var what = ev.get("snoname")
	var inline = ev.get("ptLightInstanceData")
	var named: bool = what is Dictionary and int(what.get("group", 0) if what.get("group") != null else 0) == GROUP
	var own: bool = inline is Array and not (inline as Array).is_empty()
	if not named and not own:
		return {}
	return {"id": maxi(Curves.sno(what), 0) if named else 0, "own": inline[0] if own else {}}


static func read(st, m: Dictionary) -> Dictionary:
	var rec := Curves.record(st, int(m.id)) if int(m.id) > 0 else {}
	# HYPOTHESIS: the event's own data is the definition's as it was changed for it, so it stands before it
	var d := of_instance(m.own if not (m.get("own", {}) as Dictionary).is_empty() else rec.get("tInstanceData"))
	if d.is_empty():
		return {}
	d["most"] = int(rec.get("dwMaxInstances", 0))
	d["priority"] = float(rec.get("nPriority", 0.0))
	return d


## Begun at `where` (-> [Transform3D in the parent's frame] or []), or null: too many shine already.
static func begin(parent: Node, d: Dictionary, m: Dictionary, where: Callable, scale_by := 1.0) -> Node:
	if parent == null or not Rules.flag("lights.effects", true) or (d.affects == Lamps.AFFECTS_FOG and not Rules.flag("weather.fog_volumes", true)):
		return null
	_living = _living.filter(func(x): return is_instance_valid(x) and not x.is_queued_for_deletion())
	var id := int(m.id)
	if int(d.most) > 0 and id > 0:
		var same := _living.filter(func(x): return x.sno == id)
		if same.size() >= int(d.most):
			_away(same[0])
	if _living.size() >= Rules.whole("lights.effects_most", 12):
		var least = _living[0]
		for x in _living:
			if x.priority < least.priority:
				least = x
		if least.priority > float(d.priority):
			return null
		_away(least)
	var l = load("res://viewer/effect_lights.gd").new()
	if not l._start(d, m, where, scale_by):
		l.free()
		return null
	parent.add_child(l)
	_living.append(l)
	l.step(0.0)
	return l


static func _away(x) -> void:
	_living.erase(x)
	x.queue_free()


func _start(d: Dictionary, m: Dictionary, where: Callable, scale_by: float) -> bool:
	_d = d
	_where = where
	sno = int(m.id)
	priority = float(d.priority)
	_strong = float(m.get("strong", 1.0))
	_far = float(m.get("far", 1.0)) * scale_by
	if float(m.get("seconds", 0.0)) > 0.0:
		_until = float(m.seconds)
	elif m.get("once", false) or d.flash:
		_until = float(d.period)
	# (a capsule: one point light, its length added to its reach; it is seen for a moment: lamps.gd has the row of them)
	_node = Lamps.make(Lamps.POINT if d.type == Lamps.CAPSULE else int(d.type), _at(d.radius, 0.0, 5.0), _at(d.cone, 0.0, 0.785), _at(d.hotspot, 0.0, 0.26),
		_at(d.bias, 0.0, 0.0), d.colors[0] if not (d.colors as PackedColorArray).is_empty() else Color.WHITE)
	if _node == null:
		return false
	_node.light_specular = Lamps.SPECULAR
	_node.light_volumetric_fog_energy = float(d.fog)
	_node.light_cull_mask = Lamps.lit_by(int(d.affects))
	name = "light%d" % sno
	_moves = ["radius", "bias", "cone", "width"].any(func(k): return (d[k] as PackedVector2Array).size() > 1)
	add_child(_node)
	if Rules.flag("lights.flicker", true) and (d.flicker != Vector2.ZERO or d.dance > 0.0):
		_lamp = lamp_of(d)
	return true


## What lamps.gd asks of a light that flickers and dances (flicker_at, dance_at).
static func lamp_of(d: Dictionary) -> Lamps.Lamp:
	var l := Lamps.Lamp.new()
	l.flicker = d.flicker
	l.flicker_delay = d.flicker_delay
	l.dance = d.dance
	l.dance_delay = d.dance_delay
	return l


static func _at(keys: PackedVector2Array, ph: float, other: float) -> float:
	return other if keys.is_empty() else Lamps.value_at(keys, ph) if keys.size() > 1 else keys[0].y


func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	step(dt)
	spent += Time.get_ticks_usec() - t0


func step(dt: float) -> void:
	_age += dt
	if _out < 0.0 and _age >= _until:
		let_go()
	var left := 1.0
	if _out >= 0.0:
		left = 1.0 - (_age - _out) / float(_d.outro) if float(_d.outro) > 0.0 else 0.0
		if left <= 0.0:
			queue_free()
			return
	var places: Array = _where.call()
	if not places.is_empty() and places[0] is Transform3D:      # (what it hung on is gone: it goes out where it was)
		var at: Transform3D = places[0]
		if at != _was:
			_was = at
			transform = Transform3D(at.basis.orthonormalized(), at.origin)
	elif _out < 0.0:
		let_go()
	var ph := Lamps.turn_time(_age, _d.period, _d.loop)
	if _fall == Vector2.ZERO or _moves or _lit_for != Lamps.exposure_now:
		_shape(ph)
	var now := maxf(_at(_d.strength, ph, 0.0), 0.0)
	if _lamp != null:
		if _lamp.flicker != Vector2.ZERO:
			now *= Lamps.flicker_at(_lamp, _age)
		if _lamp.dance > 0.0:
			_node.position = Lamps.dance_at(_lamp, _age)
	_node.light_energy = now * _unit * _fall.x * left
	if (_d.colors as PackedColorArray).size() > 1:
		_node.light_color = Lamps.color_at(_d.times, _d.colors, ph)


var _fall := Vector2.ZERO
var _unit := 0.0
var _lit_for := 0.0                  # the exposure they were worked out for
var _moves := false                  # its reach, its cone or its fall change

func _shape(ph: float) -> void:
	_lit_for = Lamps.exposure_now
	var radius := maxf(_at(_d.radius, ph, 5.0) * _far + (0.5 * _at(_d.width, ph, 0.0) if _d.type == Lamps.CAPSULE else 0.0), 0.1)
	_unit = Weather.LIGHT_UNIT * Weather.LAMP_SHARE * Lamps.WORLD_SHARE * pow(2.0, Lamps.exposure_now) * _strong
	_fall = Lamps.world_fall(radius, _at(_d.bias, ph, 0.0), float(_d.top) * _unit)
	if _node is OmniLight3D:
		(_node as OmniLight3D).omni_range = radius
		(_node as OmniLight3D).omni_attenuation = _fall.y
	else:
		(_node as SpotLight3D).spot_range = radius
		(_node as SpotLight3D).spot_attenuation = _fall.y
		if (_d.cone as PackedVector2Array).size() > 1:
			(_node as SpotLight3D).spot_angle = rad_to_deg(clampf(_at(_d.cone, ph, 0.785), 0.02, 1.553))


## It goes out, over its own outro.
func let_go() -> void:
	if _out < 0.0:
		_out = _age


static func living() -> int:
	return _living.filter(func(x): return is_instance_valid(x) and not x.is_queued_for_deletion()).size()
