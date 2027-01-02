# What an actor's death or opening puts out in its place (docs/10_actors.md "What a death puts out"): the vines that fall off a wall struck down,
# the pieces of a rack or a mast. The clip's effect group (AnimationDefinition.ptPermutations[].snoEffectGroup, and the
# groups it adds) has a TriggerEventSpawnObject or TriggerEventAddObject whose snoname is an actor (group 1). A living being
# (ActorDefinition.eType 1) is not put out so: who comes into the world is the spawners' matter.
# Read on the worker only when it is about to be needed (ambient.gd _apart_tick), shown by show().
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const ClipAnim = preload("res://viewer/clip_anim.gd")
const ActorSize = preload("res://viewer/actor_size.gd")
const LaidOver = preload("res://viewer/laid_over.gd")
const Ragdoll = preload("res://viewer/ragdoll.gd")
const ActorFields = preload("res://viewer/actor_fields.gd")
const GroundSounds = preload("res://viewer/ground_sounds.gd")
const GROUP_ACTOR := 1
const LIVING := 1            # eType of monsters and people
const DEPTH := 6

var looks := {}      # look's index -> PackedScene: the models of the looks the actor's deaths change it to
var shows := {}      # effect group of a stage -> its sounds and particles (ambient.gd stage_show)
var things := {}     # thrown actor's key (_key) -> what read_one gave


# Worker: [{actor, delay, life, scale, chance, at (Transform3D, in the owner's frame), hardpoint (hash, 0: its middle), look (hash)}]
# of a clip. `fight`: combat.gd, its records kept. "life" is dwSpawnedActorLife. HYPOTHESIS: seconds till it is taken away:
# 1 on the vines (1930966) that by their own record fade from 0.25 s for 0.75 s.
static func of_clip(fight, anim: int, topology: int) -> Array:
	var out := []
	for perm in fight._rec(anim).get("ptPermutations", []):
		if perm is Dictionary and fight._sno(perm.get("snoEffectGroup")) > 0:
			_group(fight, fight._sno(perm.snoEffectGroup), 0.0, Transform3D.IDENTITY, topology, 0, out)
			break
	return out


# The same of an effect group by itself (the stage of a thing half broken: combat.gd stages).
static func of_group(fight, group: int, topology: int) -> Array:
	var out := []
	_group(fight, group, 0.0, Transform3D.IDENTITY, topology, 0, out)
	return out


static func _group(fight, group: int, t0: float, at: Transform3D, topology: int, depth: int, out: Array) -> void:
	if depth > DEPTH:
		return
	for fx in fight._rec(group).get("ptEffects", []):
		if not (fx is Dictionary) or not (fx.get("tMsgTriggeredEvents") is Dictionary):
			continue
		# (one for other weapons, archetypes, variants does not count: as clip_sound.gd _group_events)
		if ["arWeaponItemTypes", "arMonsterArchetypes", "arActorVariantTypes"].any(func(k): return fx.get(k) is Array and not (fx[k] as Array).is_empty()):
			continue
		var tops = fx.get("arTopology")
		if topology >= 0 and tops is Array and not tops.is_empty() and not tops.any(func(x): return int(x) == topology):
			continue
		var events = fx.tMsgTriggeredEvents.get("ptTriggerEvent", [])
		for ev in events if events is Array else []:
			if not (ev is Dictionary):
				continue
			var c: Dictionary = ev.get("tConditions") if ev.get("tConditions") is Dictionary else {}
			var t := t0 + _num(c.get("tDelay"), 0.0)
			match String(ev.get("__type", "")):
				"TriggerEventAddEffectGroup":
					_group(fight, fight._sno(ev.get("snoEffectGroup")), t, at * _place(ev), topology, depth + 1, out)
				"TriggerEventSpawnObject", "TriggerEventAddObject":
					if not (ev.get("snoname") is Dictionary) or int(ev.snoname.get("group", -1)) != GROUP_ACTOR:
						continue
					var actor: int = fight._sno(ev.snoname)
					var rec: Dictionary = fight._rec(actor)
					if rec.is_empty() or int(rec.get("eType", -1)) == LIVING or fight._sno(rec.get("snoAppearance")) <= 0:
						continue
					var links = ev.get("tHardpointLinks")
					var info = links[0].get("tInfo") if links is Array and not links.is_empty() and links[0] is Dictionary else null
					out.append({"actor": actor, "delay": t, "life": _num(ev.get("dwSpawnedActorLife"), 0.0), "scale": _num(ev.get("flScale"), 1.0),
						"chance": _num(c.get("flChance"), 1.0), "at": at * _place(ev), "hardpoint": int(info.get("dwHash", 0)) if info is Dictionary else 0,
						"look": int(ev.tLookLink.get("dwLookHash", 0)) if ev.get("tLookLink") is Dictionary else 0})


static func _num(v, otherwise: float) -> float:
	return float(v) if v is float or v is int else otherwise


static func _place(ev: Dictionary) -> Transform3D:
	var t: Dictionary = ev.transform if ev.get("transform") is Dictionary else {}
	var q: Dictionary = t.q if t.get("q") is Dictionary else {}
	var p = t.get("wp")
	var turn := Quaternion(q.get("x", 0.0), q.get("y", 0.0), q.get("z", 0.0), q.get("w", 0.0))
	return Transform3D(Basis(turn.normalized() if turn.length_squared() > 0.0001 else Quaternion.IDENTITY),
		Vector3(p[0], p[1], p[2]) if p is Array and p.size() >= 3 else Vector3.ZERO)


static func _key(t: Dictionary) -> String:
	return "%d:%d" % [int(t.actor), int(t.look)]


# Whether one has something to be made ready before it dies or opens. `clips`: what scenes.gd read of the actor.
static func has_any(deaths: Dictionary, opens: Array) -> bool:
	return not opens.is_empty() or deaths.values().any(func(d): return d.has("look_glb") or not (d.get("thrown", []) as Array).is_empty())


# Worker: everything one kind of actor needs to come apart or to open. `game`: game.gd, found by the caller on the main thread
# (on the worker the tree gives no node).
static func read(view: Node, game: Node, fight, deaths: Dictionary, opens: Array, l: int, tex: int):
	var out = load("res://viewer/thrown.gd").new()
	var lists := [opens]
	for d in deaths.values():
		if d.has("look_glb") and not out.looks.has(int(d.look)):
			out.looks[int(d.look)] = view._packed(d.look_glb)
		lists.append(d.get("thrown", []))
	for list in lists:
		for t in list:
			if not out.things.has(_key(t)):
				out.things[_key(t)] = _read_one(view, game, fight, t, l, tex)
	return out


# Worker: {made (PackedScene), anim, fx (what its own record does to it as it is made: combat.gd made_effects), ragdoll,
# physics, places (its owner's hardpoints are looked up in show)}; {} when it has no model.
static func _read_one(view: Node, game: Node, fight, t: Dictionary, l: int, tex: int) -> Dictionary:
	var act := int(t.actor)
	var app: int = fight._sno(fight._rec(act).get("snoAppearance"))
	var look: int = maxi(0, fight.look_index(app, int(t.look))) if int(t.look) != 0 else view._own_look(act, app)
	var made: PackedScene = view._packed(game.glb_cached("s_%d_%d_%d_%d" % [app, look, l, tex], func(): return game.storage.model_glb(app, l, look)))
	if made == null:
		return {}
	var out := {"size": ActorSize.of(fight._rec(act)), "made": made, "fx": fight.made_effects(act), "clip_length": 0.0}
	var keys: Dictionary = game.storage.actor_animations(act).get("animations", {})
	var clip: Dictionary = view._clip_of(int(keys["AnimKey_Neutral"]), app) if keys.has("AnimKey_Neutral") else {}
	if clip.is_empty():      # its material alone may move it
		clip = {"fps": 30.0, "keys": 1, "length": 0.0, "loop": false, "tracks": []}
	clip = view._with_vat(clip, app, look)
	var scene := made.instantiate()
	var skels := scene.find_children("*", "Skeleton3D", true, false)
	if not skels.is_empty() and not (clip.tracks as Array).is_empty():
		var anim: Animation = ClipAnim.build_for(clip, scene.get_path_to(skels[0]), ClipAnim.bones_of(skels[0]), ClipAnim.shapes_of(scene))[0]
		anim.loop_mode = Animation.LOOP_NONE
		out["anim"] = anim
	scene.free()
	if bool(out.fx.get("ragdoll", false)):
		out["ragdoll"] = Ragdoll.read(game.storage, app)
		out["physics"] = Ragdoll.physics(game.storage, act)
		out["strikes_ground"] = ActorFields.of(fight._rec(act)).get("strikes_ground", {})
	return out


# Puts out the things of `list` round `node` (an actor's, under `under`), each at its time. `from`: where the blow came from
# (the scene's frame; INF: unknown). `places`: hardpoint hash -> [bone, its place on the bone]. Returns how many.
func show(under: Node3D, node: Node3D, list: Array, from: Vector3, places: Dictionary) -> int:
	var n := 0
	for t in list:
		var thing: Dictionary = things.get(_key(t), {})
		if thing.is_empty() or randf() > float(t.chance):
			continue
		var xf := node.transform * _spot(node, places, int(t.hardpoint)) * (t.at as Transform3D)
		xf.basis = xf.basis * Basis.from_scale(Vector3.ONE * maxf(0.01, float(t.scale) * ActorSize.pick(thing.get("size", Vector2(1, 0)))))
		n += 1
		if float(t.delay) > 0.0:
			var tw := under.create_tween()      # (it ends with the world `under` is of)
			tw.tween_interval(float(t.delay))
			tw.tween_callback(_put.bind(under, thing, t, xf, from))
		else:
			_put(under, thing, t, xf, from)
	return n


# Where a hardpoint of the actor is now, in its node's frame; the node's own place when it has none such.
static func _spot(node: Node3D, places: Dictionary, hardpoint: int) -> Transform3D:
	var p: Array = places.get(hardpoint, [])
	var skels := node.find_children("*", "Skeleton3D", true, false)
	if p.is_empty() or skels.is_empty():
		return Transform3D.IDENTITY
	var skel: Skeleton3D = skels[0]
	var b := skel.find_bone(String(p[0]))
	if b < 0:
		return Transform3D.IDENTITY
	var up := Transform3D.IDENTITY
	var at: Node = skel
	while at != null and at != node:
		if at is Node3D:
			up = (at as Node3D).transform * up
		at = at.get_parent()
	return up * skel.get_bone_global_pose(b) * skel.get_bone_global_rest(b).affine_inverse() * (p[1] as Transform3D)


# OURS: one with no life of its own given stays world.thrown_life s, none longer than world.thrown_longest (20.5 is the most
# read); no more than world.thrown_most lie about, the oldest go. They are children of `under`: they go with their world.
static func _put(under: Node3D, thing: Dictionary, t: Dictionary, xf: Transform3D, from: Vector3) -> void:
	var scene := (thing.made as PackedScene).instantiate() as Node3D
	if scene == null:
		return
	for c in scene.get_children():      # (the GLB's Y-up turn undone, as ambient.gd _break)
		if c is Node3D:
			(c as Node3D).transform = Transform3D.IDENTITY
	var tree := under.get_tree()
	var lying := tree.get_nodes_in_group("thrown")
	for i in lying.size() - maxi(1, Rules.whole("world.thrown_most", 24)) + 1:
		lying[i].queue_free()
	under.add_child(scene)
	scene.transform = xf
	scene.add_to_group("thrown")
	LaidOver.begin(scene, scene.find_children("*", "MeshInstance3D", true, false))
	if thing.has("anim"):
		var player := AnimationPlayer.new()
		scene.add_child(player)
		var lib := AnimationLibrary.new()
		lib.add_animation("fall", thing.anim)
		player.add_animation_library("", lib)
		player.play("fall")
	var fx: Dictionary = thing.fx
	var skels := scene.find_children("*", "Skeleton3D", true, false)
	if thing.has("ragdoll") and not (thing.ragdoll as Dictionary).is_empty() and not skels.is_empty():
		var push := under.global_transform.basis * (xf.origin - from) if from != Vector3.INF else Vector3.ZERO
		if Ragdoll.start(skels[0], thing.ragdoll, thing.get("physics", {}), push, fx, scene.global_position) > 0:
			GroundSounds.listen(skels[0], thing.get("strikes_ground", {}), under)
	var life := float(t.life) if float(t.life) > 0.0 else Rules.num("world.thrown_life", 10.0)
	if float(fx.get("fade", 0.0)) > 0.0:
		var tw := scene.create_tween()
		tw.tween_interval(maxf(0.001, float(fx.get("fade_delay", 0.0))))
		tw.tween_method(func(k: float):
			for m in scene.find_children("*", "GeometryInstance3D", true, false):
				(m as GeometryInstance3D).transparency = k, 0.0, 1.0, float(fx.fade))
		life = minf(life, float(fx.get("fade_delay", 0.0)) + float(fx.fade)) if float(t.life) <= 0.0 else life
	var last := scene.create_tween()
	last.tween_interval(clampf(life, 0.05, maxf(0.05, Rules.num("world.thrown_longest", 30.0))))
	last.tween_callback(func():
		Ragdoll.clear(scene)
		scene.queue_free())
