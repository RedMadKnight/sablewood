# The forces of blows, blasts and winds on fallen bodies and cloth (group 17, 341 records; docs/14_effects.md E6).
# From the game:
#   TriggerEventSpawnObject and ..AddObject whose snoname is of group 17 (1889 and 1138): where, vecScalar, tDuration;
#   ExplosionDefinition:
#     eType 0: away from its middle (all but one named "radial"); 1: along wvDirection, in the effect's own frame (all 47 "forward");
#     pathMagnitudePerSec (below 0 it draws inward: "..._aoe_inward", "..._attractionForce"), pathRadius (m) over its flDuration (0: one blow);
#     aHorizontalAngle, aVerticalAngle: of those along a direction, how far aside and up it reaches (pi: all around);
#     flFrequency: blows a second; flChance; wpOffsetMin to wpOffsetMax: its middle, drawn between;
#     flClothScaleFactor: its strength on cloth;
#     dwFlags 32: it goes on until let go (named "continuous", "persistent", "Wind").
# HYPOTHESIS:
#   the magnitude is kg m/s for a whole body: of 31 records named by their "kg" 26 have that very number; the middle one
#       of 102 bodies read weighs 119 kg here (ragdoll.gd), so 200 throw it by 1.7 m/s; of one that lasts it is what a second gives;
#   dwFlags 2 (261 of 286 events in groups of a death): the body it is set off on alone; that is here the nearest;
#   the two angles are halves, and say nothing where it goes all ways ("radial" ones have 50 and 30 degrees too);
#   vecScalar: the first a factor of the strength, the second of the radius; flChance is drawn at each blow; flFrequency 0: every frame.
# OURS: effects.forces (a factor, 0: off); effects.force_speed_most (m/s a blow gives at most); effects.force_waits: a single blow still
#   takes hold of a body that falls so many seconds after it, once, for the killing blow and the fall do not begin in the same frame;
#   effects.force_cloth_kg: the weight a cloth is taken to have.
# NOT READ: tHorizontalAngleRange, tVerticalAngleRange ([pi, pi] in nearly all: not known); flCutoffRadius (0.2 in just those with
#   dwFlags 8) and dwFlags 1, 4, 8, 16, 64: not known; flForceSimScaleFactor: no such simulation here yet.
#   flFoliageScaleFactor: plants.gd.
# DeathKit (group 160) has nothing to read: its only record is "Axe Bad Data", empty. The pieces of the dead are the effect groups'.
extends Node

const Rules = preload("res://viewer/rules.gd")
const Curves = preload("res://viewer/effect_curves.gd")
const Ragdoll = preload("res://viewer/ragdoll.gd")
const Cloth = preload("res://viewer/cloth_modifier.gd")
const GROUP := 17
const ALONG := 1
const OWN_BODY := 2
const GOES_ON := 32

static var _living: Array = []

var _d := {}
var _c := {}
var _places := Callable()
var _strong := 1.0
var _wide := 1.0
var _off := Vector3.ZERO
var _until := INF
var _age := 0.0
var _due := 0.0
var _met := {}                           # bodies a single blow has thrown
var _at := Transform3D.IDENTITY          # global
var _gives := 0.0                        # in this step of the physics, kg m/s
var _given := 0.0                        # since the last picture, and
var _on_cloth_now := 0.0                 # in the one before: the cloth moves with the pictures


static func read(st, sno: int) -> Dictionary:
	return from_record(Curves.record(st, sno), sno)


static func from_record(rec: Dictionary, sno: int) -> Dictionary:
	if String(rec.get("__type", "")) != "ExplosionDefinition":
		return {}
	return {"id": sno, "rec": rec, "curves": {"strong": Curves.of(rec, "pathMagnitudePerSec"), "wide": Curves.of(rec, "pathRadius")}}


## One of `d` (read) begun under `parent`. `e`: {strong, far, seconds}; `places`: () -> [Transform3D] in its parent's frame.
static func begin(parent: Node, d: Dictionary, e: Dictionary, places: Callable) -> Node:
	if d.is_empty() or parent == null or Rules.num("effects.forces", 1.0) <= 0.0:
		return null
	var f = load("res://viewer/forces.gd").new()
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	f._d = d
	f._c = Curves.drawn(d.curves, rng)
	f._places = places
	f._strong = float(e.get("strong", 1.0))
	f._wide = float(e.get("far", 1.0))
	var a := _v3(d.rec.get("wpOffsetMin"))
	var b := _v3(d.rec.get("wpOffsetMax"))
	f._off = Vector3(rng.randf_range(a.x, b.x), rng.randf_range(a.y, b.y), rng.randf_range(a.z, b.z))
	var lasts := float(d.rec.get("flDuration", 0.0))
	if f._goes_on():
		f._until = float(e.get("seconds", 0.0)) if float(e.get("seconds", 0.0)) > 0.0 else INF
	else:
		f._until = lasts if lasts > 0.0 else Rules.num("effects.force_waits", 0.15)
	f.name = "force%d" % int(d.id)
	parent.add_child(f)
	_living.append(f)
	Cloth.forces = _on_cloth
	return f


func _goes_on() -> bool:
	return int(_d.rec.get("dwFlags", 0)) & GOES_ON != 0


func _once() -> bool:
	return float(_d.rec.get("flDuration", 0.0)) <= 0.0 and not _goes_on()


func let_go() -> void:
	queue_free()


func _exit_tree() -> void:
	_living.erase(self)
	if _living.is_empty():
		Cloth.forces = Callable()


func _process(_dt: float) -> void:
	_on_cloth_now = _given
	_given = 0.0


func _physics_process(dt: float) -> void:
	step(dt)


func step(dt: float) -> void:
	_gives = 0.0
	if _age > _until:
		let_go()
		return
	var got: Array = _places.call() if _places.is_valid() else []
	if got.is_empty():
		if _goes_on():
			let_go()
			return
	elif _age == 0.0 or not _once():
		_at = (get_parent() as Node3D).global_transform * (got[0] as Transform3D) if get_parent() is Node3D and get_parent().is_inside_tree() else got[0]
		_at.origin = _at * _off
	if _once():
		_gives = _now("strong") if _age == 0.0 else 0.0
		_throw(_now("strong"), true)
	else:
		var a_second := float(_d.rec.get("flFrequency", 0.0))
		var every := 1.0 / a_second if a_second > 0.0 else dt
		_due += dt
		while _due >= every - 1e-6:
			_due -= every
			if randf() < float(_d.rec.get("flChance", 1.0)):
				_gives += _now("strong") * every
		if _gives != 0.0:
			_throw(_gives, false)
	_given += _gives
	_age += dt


func _now(what: String) -> float:
	var by := _strong * Rules.num("effects.forces", 1.0) if what == "strong" else _wide
	return float(Curves.now(_c[what], _age, maxf(0.001, float(_d.rec.get("flDuration", 0.0))), _goes_on())) * by


## The way it pushes what is at `p` (global), length 1; ZERO where it does not reach.
func way(p: Vector3) -> Vector3:
	var to := p - _at.origin
	if to.length() > _now("wide"):
		return Vector3.ZERO
	if int(_d.rec.get("eType", 0)) != ALONG:
		return to.normalized() if to.length() > 0.001 else _at.basis.z.normalized()
	var along := _v3(_d.rec.get("wvDirection"))
	along = (_at.basis.orthonormalized() * (along if along != Vector3.ZERO else Vector3(1, 0, 0))).normalized()
	var up := _at.basis.z.normalized()
	var flat := to - up * to.dot(up)
	var ahead := along - up * along.dot(up)
	if flat.length() > 0.001 and ahead.length() > 0.001 and flat.angle_to(ahead) > float(_d.rec.get("aHorizontalAngle", PI)):
		return Vector3.ZERO
	if to.length() > 0.001 and absf(PI / 2.0 - to.angle_to(up)) > float(_d.rec.get("aVerticalAngle", PI)):
		return Vector3.ZERO
	return along


func _throw(strong: float, once: bool) -> void:
	if not is_inside_tree():
		return
	var bodies := []
	for s in get_tree().get_nodes_in_group(Ragdoll.GROUP):
		if s.has_meta("still") or (once and _met.has(s.get_instance_id())):
			continue
		var bones := []
		var kg := 0.0
		var near := INF
		for b in s.get_children():
			if b is PhysicalBone3D:
				kg += (b as PhysicalBone3D).mass
				near = minf(near, (b as PhysicalBone3D).global_position.distance_to(_at.origin))
				var w := way((b as PhysicalBone3D).global_position)
				if w != Vector3.ZERO:
					bones.append([b, w])
		if not bones.is_empty():
			bodies.append([near, s, bones, kg])
	if int(_d.rec.get("dwFlags", 0)) & OWN_BODY and bodies.size() > 1:
		bodies.sort_custom(func(x, y): return x[0] < y[0])
		bodies.resize(1)
	for b in bodies:
		if once and randf() >= float(_d.rec.get("flChance", 1.0)):
			_met[b[1].get_instance_id()] = true
			continue
		var most := Rules.num("effects.force_speed_most", 12.0)
		var speed := clampf(strong / maxf(b[3], 0.05), -most, most)
		for x in b[2]:
			(x[0] as PhysicalBone3D).linear_velocity += (x[1] as Vector3) * speed
		if once:
			_met[b[1].get_instance_id()] = true


# What all of them give a cloth at `p` in this frame, m/s, global axes (cloth_modifier.gd asks).
# `hold`: its flExplosionFactor (docs/07 A10d; 0.02 on most: a force of 250 kg gives it 5 m/s), below 0 by the rule's weight.
static func _on_cloth(p: Vector3, hold := -1.0) -> Vector3:
	var out := Vector3.ZERO
	var most := Rules.num("effects.force_speed_most", 12.0)
	if hold < 0.0:
		hold = 1.0 / maxf(0.1, Rules.num("effects.force_cloth_kg", 80.0))
	for f in _living:
		if is_instance_valid(f) and f._on_cloth_now != 0.0:
			out += f.way(p) * (f._on_cloth_now * float(f._d.rec.get("flClothScaleFactor", 1.0)) * hold)
	return out.limit_length(most)


static func _v3(v) -> Vector3:
	return Vector3(float(v[0]), float(v[1]), float(v[2])) if v is Array and (v as Array).size() >= 3 else Vector3.ZERO
