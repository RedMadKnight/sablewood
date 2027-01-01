# What a foe does with the things about it while nobody fights it: it eats of a corpse, prays at a shrine, rummages in a chest.
# The behaviour's power is AI_ActivateAIProp (196970), which the AI of 2403 actors names (depends.gd ai_names); which prop, and how, is the prop's:
#   ActorDefinition.ptAIData[0].arAIPropPowerPairings[] {snoPowerActivator: the power the one who comes plays, flDefaultActivateRange: from how
#       near (corpses 0.25 m, shrines 1, people 1.5), snoPowerSelf: what the prop plays meanwhile}. 234 kinds of townsfolk have it for a talk;
#       153 corpses name AISMP_Eat (503 actors have a clip for it: wargs, bears, werewolves), 108 shrines and wells AISMP_Generic_Use_Standing,
#       59 chests AISMP_Generic_Use_Crouching;
#   ptAIData[0].unk_af0baa5: HYPOTHESIS: how many may use it at once (3 on corpses, 2 on wagons, 1 on most).
# The powers named AISMP_... are made for this alone: their clips are loaded with the foe's others (slots).
# OURS: when it goes (fight.prop_every), how far it looks (fight.prop_near), that it keeps at it for some rounds of its clip and then walks back.
# NOT DONE: townsfolk who walk up to one another (the routines of a town are not in the files: townsfolk.gd); a corpse without a
#   body to walk into is not in the list of things that is looked through here (bodies.gd), so not every corpse is found.
extends RefCounted

const Depends = preload("res://viewer/depends.gd")
const Rules = preload("res://viewer/rules.gd")
const Stats = preload("res://viewer/stats.gd")

const POWER := 196970           # AI_ActivateAIProp
const MADE_FOR_IT := "AISMP_"
const SLOT := "way_prop"
const MOST := 2                 # OURS: clips of this kind a foe has at the most
const STAYS := 6.0              # OURS: s it keeps at it at the least

var _rng := RandomNumberGenerator.new()
var _pairs := {}                # actor -> [[power, range]], what may be done with it
var _room := {}                 # actor -> how many at once


## Of a foe: {power: slot} of what it can do with things; `clips`: power -> animation of its sets. {} when its AI does not name the power.
static func read(c, md: Dictionary, clips: Dictionary) -> Dictionary:
	var can := clips.keys().filter(func(p): return String(c.storage.sno_info(int(p)).get("name", "")).begins_with(MADE_FOR_IT))
	if can.is_empty():
		return {}
	var ai: Array = (md.get("arAIBehaviors", []) as Array).filter(func(b): return b != null).map(func(b): return int(b.get("sno", -1)) if b is Dictionary else int(b))
	if not Depends.ai_names(c.storage, ai).has(POWER):
		return {}
	var out := {}
	for p in can.slice(0, MOST):
		out[int(p)] = SLOT + str(out.size())
	return out


static func slots(c, m: Dictionary) -> Array:
	var out := []
	for p in m.get("props", {}):
		out.append([String(m.props[p]), String(c.storage.sno_info(int(p)).get("name", ""))])
	return out if Rules.num("fight.prop_near", 8.0) > 0.0 else []


## What may be done with the actor `id`: [[power, range]].
static func pairs_of(c, id: int) -> Array:
	var ai = c._rec(id).get("ptAIData")
	var out := []
	for p in ai[0].get("arAIPropPowerPairings", []) if ai is Array and not ai.is_empty() and ai[0] is Dictionary else []:
		var does := int(p.snoPowerActivator.get("sno", -1)) if p is Dictionary and p.get("snoPowerActivator") is Dictionary else -1
		if does > 0:
			out.append([does, float(p.get("flDefaultActivateRange", 0.0))])
	return out


## A frame of one that nobody fights. True while it is at a thing, or on its way.
func idle(c, a: Dictionary, f: Dictionary, m: Dictionary, dt: float) -> bool:
	var can: Dictionary = m.get("props", {})
	if can.is_empty() or a.has("arena") or a.has("idle_own"):
		return false
	if f.has("prop"):
		return _goes_on(c, a, f, m, dt)
	if not f.has("prop_in"):
		f["prop_in"] = Rules.num("fight.prop_every", 20.0) * _rng.randf_range(0.1, 1.0)
	f.prop_in = float(f.prop_in) - dt
	if float(f.prop_in) > 0.0 or a.get("player") == null:
		return false
	f.prop_in = Rules.num("fight.prop_every", 20.0) * _rng.randf_range(0.5, 1.5)
	var found := _find(c, a, can)
	if found.is_empty():
		return false
	f["prop"] = found
	a.walk = false
	_go(c, a, m, found.at)
	return true


func _find(c, a: Dictionary, can: Dictionary) -> Dictionary:
	var here: Vector3 = (a.node as Node3D).position
	var far := Rules.num("fight.prop_near", 8.0)
	var things := []
	if c.ambient.has_method("near"):
		things.append_array(c.ambient.near(here, far))
	if "bodies" in c.hero and c.hero.bodies != null and is_instance_valid(c.hero.bodies):
		things.append_array(c.hero.bodies.within(here, far))
	var best := {}
	var nearest := far
	for t in things:
		var id := int(t.get("actor", -1))
		if is_same(t, a) or id <= 0 or not is_instance_valid(t.get("node")) or t.get("dead", false):
			continue
		if not _pairs.has(id):
			if not Stats.may_read():
				continue      # the worker reads: the next time
			_pairs[id] = pairs_of(c, id)
			var ai = c._rec(id).get("ptAIData")
			_room[id] = maxi(1, int(ai[0].get("unk_af0baa5", 1))) if ai is Array and not ai.is_empty() and ai[0] is Dictionary else 1
		for p in _pairs[id]:
			if not can.has(int(p[0])) or not (a.player as AnimationPlayer).has_animation(String(can[int(p[0])])):
				continue
			var at: Vector3 = t.at if t.get("at") is Vector3 else (t.node as Node3D).position
			var d := Vector2(at.x - here.x, at.y - here.y).length()
			if d >= nearest or absf(at.z - here.z) > 2.0 or _busy(c, a, t.node) >= int(_room[id]):
				continue
			nearest = d
			best = {"node": t.node, "at": at, "actor": id, "slot": String(can[int(p[0])]), "within": float(p[1]) + float(t.get("radius", 0.0)) + float(a.get("radius", 0.0)), "left": -1.0, "walks": 20.0}
	return best


static func _busy(c, a: Dictionary, node) -> int:
	var n := 0
	for o in c.fighters():
		if not is_same(o, a) and o.get("fight") is Dictionary and o.fight.get("prop") is Dictionary and is_same(o.fight.prop.get("node"), node):
			n += 1
	return n


static func _go(c, a: Dictionary, m: Dictionary, to: Vector3) -> void:
	a.speed = float(m.walk) if float(m.walk) > 0.0 else float(a.fight.was_speed)
	a.path = PackedVector3Array()
	a.path_i = 0
	c._way(a, to)
	c.ambient._play(a, "walk")


func _goes_on(c, a: Dictionary, f: Dictionary, m: Dictionary, dt: float) -> bool:
	var p: Dictionary = f.prop
	var here: Vector3 = (a.node as Node3D).position
	if float(p.left) >= 0.0:
		p.left = float(p.left) - dt
		if float(p.left) >= 0.0:
			return true
		p["back"] = true
		p.left = -1.0
		p.walks = 20.0
		_go(c, a, m, f.home)
		return true
	p.walks = float(p.walks) - dt
	var gone: bool = not p.get("back", false) and not is_instance_valid(p.node)
	if not p.get("back", false) and not gone and Vector2(p.at.x - here.x, p.at.y - here.y).length() <= float(p.within):
		c.ambient._face(a, Vector3(p.at.x - here.x, p.at.y - here.y, 0).normalized() if Vector2(p.at.x - here.x, p.at.y - here.y).length() > 1e-3 else Vector3.RIGHT)
		var player: AnimationPlayer = a.player
		var clip := player.get_animation(String(p.slot))
		clip.loop_mode = Animation.LOOP_LINEAR
		c.ambient._play(a, String(p.slot))
		p.left = clip.length * maxf(1.0, ceilf(STAYS / maxf(0.1, clip.length)))
		print("combat: %d is at the thing %d for %.1f s (%s)" % [int(a.get("actor", -1)), int(p.actor), float(p.left), String(p.slot)])
		return true
	if not gone and float(p.walks) > 0.0 and a.path_i < (a.path as PackedVector3Array).size():
		c.ambient._step(a, dt)
		return true
	ends(c, a, f)
	return false


## It lets it be: it is called to a fight, or is back.
static func ends(c, a: Dictionary, f: Dictionary) -> void:
	if not f.has("prop"):
		return
	f.erase("prop")
	a.path = PackedVector3Array()
	a.path_i = 0
	if String(f.state) == "idle":
		a.walk = f.was_walk
		a.speed = f.was_speed
		c.ambient._play(a, "idle")
