# The missiles of those who shoot: which actor a power sends out, and that actor seen on its way (combat.gd _let_go).
# From the game:
#   base/DependencyTable.dat (docs/11_helper_tables.md DT): the actors a power depends on. No field of PowerDefinition that is
#       read names them: skeleton_ranged_attack (187952) depends on skeleton_ranged_bolt (298523);
#   ActorDefinition.ptProjData: which of those actors is a missile; its snoAppearance, and the effect groups its record puts on
#       it as it is made (ptMsgTriggeredEvents of message 1000), drawn by state_looks.gd;
#   ptProjData[0].fProjectileMatchYawToVelocity, fProjectileMatchPitchToVelocity: whether it turns the way it flies.
# HYPOTHESIS: of a power's several missiles (fallen_shaman_elementalbolt: fire, cold, lightning) one of the element the shooter's
#   own name says is his (fallen_shaman_cold), else of the power's eDamageType; the element is read from the missile's name.
# OURS: of several those with an effect on them come first, then the first of those left; how fast it flies (fight.projectile_speed) and how high (fight.missile_height); it flies
#   straight to whom it is meant for. A lobbed one flies straight too.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const MonsterCasts = preload("res://viewer/monster_casts.gd")
const TABLE := "base/DependencyTable.dat"
const GROUP_ACTORS := 1
const GROUP_POWERS := 29
const MSG_MADE := 1000
const ELEMENTS := ["physical", "fire", "lightning", "cold", "poison", "shadow", "holy"]      # by eDamageType

static var _sent := {}               # power -> [actors it depends on]
static var _sent_read := false
static var _lock := Mutex.new()

var _models := {}                    # "<actor>" -> what Thrown._read_one gave, {} without a model
var _reading := false
var _fly: Array = []                 # [{node, on (state_looks.gd "shows"), actor, from, to (the node it flies to), at, left, whole, yaw, pitch}]


# ---- reading (the worker) ----

## The actors a power depends on. The table (54 MB) is read once a run, and only for a foe whose record is not kept yet.
static func sent_by(storage, power: int) -> Array:
	_lock.lock()
	if not _sent_read:
		_sent_read = true
		_sent = _table(storage.read(TABLE))
	var out: Array = _sent.get(power, [])
	_lock.unlock()
	return out


# u32 N; N x {i32 group, i32 sno, u32 count, u32 first}; u32 M; M x {i32 group, i32 sno}
static func _table(b: PackedByteArray) -> Dictionary:
	var out := {}
	if b.size() < 8:
		return out
	var n := int(b.decode_u32(0))
	var refs := 4 + n * 16 + 4
	if refs > b.size():
		return out
	var rows := b.slice(4, 4 + n * 16).to_int32_array()
	for k in n:
		if rows[k * 4] != GROUP_POWERS:
			continue
		var first := rows[k * 4 + 3]
		for i in rows[k * 4 + 2]:
			var o := refs + (first + i) * 8
			if o + 8 <= b.size() and b.decode_s32(o) == GROUP_ACTORS:
				(out.get_or_add(rows[k * 4 + 1], []) as Array).append(b.decode_s32(o + 4))
	return out


## The missile of a power as the shooter `who` (his actor's name) sends it: {actor, shows: [names for state_looks.gd], yaw, pitch}; {}.
static func of_power(fight, power: int, who: String, damage_type: int) -> Dictionary:
	var can := []
	for actor in sent_by(fight.storage, power):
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
	return {"actor": actor, "shows": _shows(fight, actor), "yaw": int(rec.ptProjData[0].get("fProjectileMatchYawToVelocity", 0)) != 0,
		"pitch": int(rec.ptProjData[0].get("fProjectileMatchPitchToVelocity", 0)) != 0}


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
		node.add_child(model)
	var on := {}
	for s in m.shows:
		on[s] = true
	var up := Vector3(0, 0, Rules.num("fight.missile_height", 1.2))
	var f := {"node": node, "on": {"shows": on}, "actor": int(m.actor), "from": by.position + up, "to": to, "at": to.position + up,
		"left": seconds, "whole": seconds, "yaw": m.yaw, "pitch": m.pitch}
	_fly.append(f)
	_place(f)


func tick(dt: float) -> void:
	for f in _fly:
		f.left -= dt
		if is_instance_valid(f.node) and float(f.left) > 0.0:
			_place(f)
	for f in _fly:
		if float(f.left) <= 0.0 and is_instance_valid(f.node):
			(f.node as Node).queue_free()
	_fly = _fly.filter(func(f): return float(f.left) > 0.0 and is_instance_valid(f.node))


# The model's forward is +X, as every actor's.
static func _place(f: Dictionary) -> void:
	if is_instance_valid(f.to):
		f.at = (f.to as Node3D).position + Vector3(0, 0, Rules.num("fight.missile_height", 1.2))
	var node: Node3D = f.node
	node.position = (f.from as Vector3).lerp(f.at, clampf(1.0 - float(f.left) / float(f.whole), 0.0, 1.0))
	var way: Vector3 = f.at - f.from
	var flat := Vector2(way.x, way.y).length()
	if flat > 0.01:
		node.basis = Basis(Vector3(0, 0, 1), atan2(way.y, way.x) if f.yaw else 0.0) * Basis(Vector3(0, 1, 0), -atan2(way.z, flat) if f.pitch else 0.0)


## For state_looks.gd tick(): the missiles in the air as bodies.
func bodies() -> Array:
	return _fly.filter(func(f): return is_instance_valid(f.node)).map(func(f): return [f.on, f.node, f.actor, false, 0.2])


func clear() -> void:
	for f in _fly:
		if is_instance_valid(f.node):
			(f.node as Node).queue_free()
	_fly.clear()
