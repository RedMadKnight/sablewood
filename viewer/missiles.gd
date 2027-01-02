# The missiles of those who shoot: which actor a power sends out, and that actor seen on its way (combat.gd _let_go).
# From the game:
#   base/DependencyTable.dat (docs/11_helper_tables.md DT): the actors a power depends on. No field of PowerDefinition that is
#       read names them: skeleton_ranged_attack (187952) depends on skeleton_ranged_bolt (298523);
#   ActorDefinition.ptProjData: which of those actors is a missile; its snoAppearance, and the effect groups its record puts on
#       it as it is made (ptMsgTriggeredEvents of message 1000), drawn by state_looks.gd;
#   ptProjData[0].fProjectileMatchYawToVelocity, fProjectileMatchPitchToVelocity: whether it turns the way it flies.
#   ptProjData[0].fHugsGround (161 of 746): it goes along the ground (charged bolts, tornadoes); flGravityMultiplier (95 have one, most of them
#       "..._lobbed"): it falls so many times as a stone does, so it is thrown in an arc; fIgnoreSceneCollision (201): walls do not stop it;
#       bDeleteOnOwnerDeath (2): it ends with the one who sent it. HYPOTHESIS: the multiplier is of 9.8 m/s2.
# NOT USED of it: eSeekingBehavior, bReSeek, dwSeekingUpdateRate, flDefaultSeekRange, flFallbackSeekRange (ours always flies to whom it is meant for), fDestroyOnImpact,
#   bIgnoreActorCollision (it meets nobody on its way), bBouncesOffNavMesh (12, all of the heroes' skills), fProjectileCanBeReflected, fProjectileCanBeSlowed.
# HYPOTHESIS: of a power's several missiles (fallen_shaman_elementalbolt: fire, cold, lightning) one of the element the shooter's
#   own name says is his (fallen_shaman_cold), else of the power's eDamageType; the element is read from the missile's name.
#   PowerDefinition.ptScriptFormulas: "30 * NonTrackingProjectileSpeedMultiplier" is how fast it flies, m/s (or TrackingProjectile...);
#   PowerDefinition.arProjectileOverrides[]: for the missile tOverrideName names (the hash of an element, "cold") what is seen on the one it strikes
#       (tHitTargetEffect), at the wall it meets (tHitSceneEffect) and where it ends without either (tExpiredEffect): snoEffect, flEffectDuration.
# HYPOTHESIS: no record holds the multiplier's value, it is 1; of several such formulas of one power the greatest is the speed (the others start it).
# OURS: of several those with an effect on them come first, then the first of those left; how fast it flies where no formula tells (fight.projectile_speed)
#   and how high (fight.missile_height); it flies straight to whom it is meant for.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const MonsterCasts = preload("res://viewer/monster_casts.gd")
const ActorSize = preload("res://viewer/actor_size.gd")
const Depends = preload("res://viewer/depends.gd")
const GameText = preload("res://viewer/game_text.gd")
const MSG_MADE := 1000
const ELEMENTS := ["physical", "fire", "lightning", "cold", "poison", "shadow", "holy"]      # by eDamageType

var _models := {}                    # "<actor>" -> what Thrown._read_one gave, {} without a model
var _reading := false
var _marks: Array = []               # what is seen where one ended: [{node, on, actor, left}]
var _fly: Array = []                 # [{node, on (state_looks.gd "shows"), actor, from, to (the node it flies to), at, left, whole, yaw, pitch}]


# ---- reading (the worker) ----

## The missile of a power as the shooter `who` (his actor's name) sends it: {actor, shows: [names for state_looks.gd], yaw, pitch}; {}.
static func of_power(fight, power: int, who: String, damage_type: int) -> Dictionary:
	var can := []
	for actor in Depends.actors_of(fight.storage, power):
		var proj = fight._rec(actor).get("ptProjData")
		if proj is Array and not (proj as Array).is_empty() and proj[0] is Dictionary:
			can.append(actor)
	if can.is_empty():
		return {}
	var seen := can.filter(func(x): return not _shows(fight, x).is_empty())      # (some are marks of a place alone: "..._sourceEmitter")
	if not seen.is_empty():
		can = seen
	var actor: int = can[0]
	if can.size() > 1:
		var own := element_of(who)
		var want: String = own if own != "" else ELEMENTS[damage_type] if damage_type > 0 and damage_type < ELEMENTS.size() else ""
		for c in can:
			if element_of(String(fight.storage.sno_info(c).get("name", ""))) == want:
				actor = c
				break
	var rec: Dictionary = fight._rec(actor)
	var p: Dictionary = fight._rec(power)
	return {"actor": actor, "speed": speed_of(fight, p), "hits": hits_of(fight, p, element_of(String(fight.storage.sno_info(actor).get("name", "")))), "shows": _shows(fight, actor), "yaw": int(rec.ptProjData[0].get("fProjectileMatchYawToVelocity", 0)) != 0,
		"pitch": int(rec.ptProjData[0].get("fProjectileMatchPitchToVelocity", 0)) != 0}.merged(way_of(rec.ptProjData[0]))


## How it goes by its record: {low, falls (times 9.8 m/s2), through, his (ends with its owner)}.
static func way_of(proj: Dictionary) -> Dictionary:
	return {"low": int(proj.get("fHugsGround", 0)) != 0, "falls": maxf(0.0, float(proj.get("flGravityMultiplier", 0.0))),
		"through": int(proj.get("fIgnoreSceneCollision", 0)) != 0, "his": int(proj.get("bDeleteOnOwnerDeath", 0)) != 0}


## How fast a power's missile flies by its formulas, m/s; 0: they do not tell.
static func speed_of(fight, p: Dictionary) -> float:
	var most := 0.0
	var word := RegEx.create_from_string("(?i)(Non)?TrackingProjectileSpeedMultiplier")
	for f in p.get("ptScriptFormulas", []):
		var text := String((f.get("tFormula", {}) as Dictionary).get("formula", "")) if f is Dictionary else ""
		if word.search(text) != null:
			var v = fight._cast_value(word.sub(text, "1", true), p)
			most = maxf(most, float(v) if v != null else 0.0)
	return most


## What the power shows where its missile of this element ends: {target, scene, expired: effect groups, -1 for none, seconds}; {} when it tells none.
static func hits_of(fight, p: Dictionary, element: String) -> Dictionary:
	var all: Array = (p.get("arProjectileOverrides", []) as Array).filter(func(o): return o is Dictionary) if p.get("arProjectileOverrides") is Array else []
	if all.is_empty():
		return {}
	var of: Array = all.filter(func(o): return element != "" and int(o.get("tOverrideName", 0)) & 0xFFFFFFFF == GameText.token_hash(element))
	var o: Dictionary = of[0] if not of.is_empty() else all[0]
	var got := {"seconds": 0.0}
	for k in [["target", "HitTargetEffect"], ["scene", "HitSceneEffect"], ["expired", "ExpiredEffect"]]:
		var e: Dictionary = o.get("t" + k[1]) if o.get("t" + k[1]) is Dictionary else {}
		got[k[0]] = fight._sno(e.get("snoEffect")) if int(o.get("bOverride" + k[1], 0)) != 0 else -1
		got.seconds = maxf(got.seconds, float(e.get("flEffectDuration", 0.0)))
	return got if got.target > 0 or got.scene > 0 or got.expired > 0 else {}


# The effect groups its record puts on it as it is made.
static func _shows(fight, actor: int) -> Array:
	var shows := []
	for m in fight._rec(actor).get("ptMsgTriggeredEvents", []):
		for ev in (m.get("ptTriggerEvent", []) if m is Dictionary and int(m.get("dwMsgKey", -1)) == MSG_MADE else []):
			if ev is Dictionary and String(ev.get("__type", "")) == "TriggerEventAddEffectGroup" and fight._sno(ev.get("snoEffectGroup")) > 0:
				shows.append("fx%d@0" % fight._sno(ev.snoEffectGroup))
	return shows


## The element a name has among its words ("fallen_shaman_cold": "cold"), "" for none.
static func element_of(name: String) -> String:
	for w in MonsterCasts.words(name):
		if w in ELEMENTS and w != ELEMENTS[0]:
			return w
	return ""


# ---- in play ----

## What will be needed of a missile is read before the first shot: its effects by `looks` (state_looks.gd), its model by the worker.
func expect(ambient, looks, m: Dictionary) -> void:
	if m.is_empty():
		return
	looks.expect(m.shows, int(m.actor), false)
	looks.expect(["scene", "expired"].filter(func(k): return int(m.get("hits", {}).get(k, -1)) > 0).map(func(k): return "fx%d@0" % int(m.hits[k])), int(m.actor), false)
	var view: Node = ambient._view() if ambient.has_method("_view") else null
	var game: Node = ambient._game() if ambient.has_method("_game") else null
	var key := int(m.actor)
	if _models.has(key) or _reading or view == null or game == null or game.busy:
		return
	var tex: int = game.scene_texture_size() if int(view.tex_max) < 0 else int(view.tex_max)
	var l := int(view.lod)
	_reading = game.run(func(): return load("res://viewer/thrown.gd")._read_one(view, game, load("res://viewer/combat.gd").new(game.storage), {"actor": key, "look": 0}, l, tex),
		func(r):
			_reading = false
			_models[key] = r if r is Dictionary else {})


## One is sent from `by` to `to` (nodes in ambient's frame) and is there in `seconds`.
func send(ambient, m: Dictionary, by: Node3D, to: Node3D, seconds: float) -> void:
	if m.is_empty() or not (ambient is Node) or not Rules.flag("fight.missiles", true) or seconds <= 0.0:
		return
	var node := Node3D.new()
	(ambient as Node).add_child(node)
	var made: Dictionary = _models.get(int(m.actor), {})
	if made.get("made") is PackedScene:
		var model := (made.made as PackedScene).instantiate() as Node3D
		for c in model.get_children():      # (the GLB's Y-up turn undone, as thrown.gd _put)
			if c is Node3D:
				(c as Node3D).transform = Transform3D.IDENTITY
		model.scale = Vector3.ONE * ActorSize.pick(made.get("size", Vector2(1, 0)))      # (the model's alone: its effects keep theirs)
		node.add_child(model)
	var on := {}
	for s in m.shows:
		on[s] = true
	var up := Vector3(0, 0, 0.0 if m.get("low", false) else Rules.num("fight.missile_height", 1.2))
	var f := {"low": m.get("low", false), "falls": float(m.get("falls", 0.0)), "by": by, "his": m.get("his", false), "node": node, "on": {"shows": on}, "actor": int(m.actor), "from": by.position + up, "to": to, "at": to.position + up,
		"left": seconds, "whole": seconds, "yaw": m.yaw, "pitch": m.pitch}
	_fly.append(f)
	_place(f)


## It ended at `at` with nobody struck: against a wall ("scene") or in the open ("expired").
func ended(ambient, m: Dictionary, at: Vector3, how: String) -> void:
	var group := int((m.get("hits", {}) as Dictionary).get(how, -1))
	if group <= 0 or not (ambient is Node) or not Rules.flag("fight.missiles", true):
		return
	var node := Node3D.new()
	(ambient as Node).add_child(node)
	node.position = at + Vector3(0, 0, Rules.num("fight.missile_height", 1.2)) * (0.0 if how == "scene" else 1.0)      # (hollow_spitter's is the ground's)
	_marks.append({"node": node, "on": {"shows": {"fx%d@0" % group: {"left": INF, "clip": false}}}, "actor": int(m.actor), "left": maxf(0.1, float(m.hits.seconds))})


func tick(dt: float) -> void:
	for k in _marks:
		k.left -= dt
		if float(k.left) <= 0.0 and is_instance_valid(k.node):
			(k.node as Node).queue_free()
	_marks = _marks.filter(func(k): return float(k.left) > 0.0 and is_instance_valid(k.node))
	for f in _fly:
		f.left -= dt
		if f.get("his", false) and not is_instance_valid(f.by):
			f.left = 0.0
		if is_instance_valid(f.node) and float(f.left) > 0.0:
			_place(f)
	for f in _fly:
		if float(f.left) <= 0.0 and is_instance_valid(f.node):
			(f.node as Node).queue_free()
	_fly = _fly.filter(func(f): return float(f.left) > 0.0 and is_instance_valid(f.node))


# The model's forward is +X, as every actor's.
static func _place(f: Dictionary) -> void:
	if is_instance_valid(f.to):
		f.at = (f.to as Node3D).position + Vector3(0, 0, 0.0 if f.get("low", false) else Rules.num("fight.missile_height", 1.2))
	var node: Node3D = f.node
	var gone := clampf(float(f.whole) - float(f.left), 0.0, float(f.whole))
	var pull := 9.8 * float(f.get("falls", 0.0))
	node.position = (f.from as Vector3).lerp(f.at, gone / float(f.whole)) + Vector3(0, 0, 0.5 * pull * gone * (float(f.whole) - gone))
	var way: Vector3 = f.at - f.from + Vector3(0, 0, pull * (float(f.whole) * 0.5 - gone) * float(f.whole))      # (where it heads now)
	var flat := Vector2(way.x, way.y).length()
	if flat > 0.01:
		node.basis = Basis(Vector3(0, 0, 1), atan2(way.y, way.x) if f.yaw else 0.0) * Basis(Vector3(0, 1, 0), -atan2(way.z, flat) if f.pitch else 0.0)


## For state_looks.gd tick(): the missiles in the air as bodies.
func bodies() -> Array:
	return (_fly + _marks).filter(func(f): return is_instance_valid(f.node)).map(func(f): return [f.on, f.node, f.actor, false, 0.2])


func clear() -> void:
	for f in _fly + _marks:
		if is_instance_valid(f.node):
			(f.node as Node).queue_free()
	_marks.clear()
	_fly.clear()
