# The hero's skills that carry him (a leap, a charge, a dash, a step through the shadow) and the clips of his skills played by
# their phases. hero.gd attack() asks for a plan, _attack_tick goes by it. docs/10_actors.md "Skills that carry the hero".
#
# From the records:
#   PowerDefinition.ePowerTargetingType   4: to a place (Barbarian_Leap, Sorcerer_Teleport); 5 (Rogue_Dash) and 11 (Druid_Trample):
#       a way. HYPOTHESIS for 11: Druid_Boulder and Druid_Tornado, thrown along a line, have it too;
#   .tMovementPowerData.unk_b1f0f4e       how far, m (a formula). Many plain blows have one, so both are asked for;
#   .bUnlockedFromNavmeshDuring           he goes over what lies between; .bPassabilityDuringEnabled: through foes;
#   .bCannotBeInterruptedDuring, .bAutoTargetingEnabled, .bRequiresPathToTarget: as their names say;
#   .arEndingPreplayed, .arPhases, .ptPhaseInitialization and the clip's permutations (clip_phases.gd): what is played;
#   the clip's own way (root_offset) in each phase: how his going is spread over the time, and how high he is;
#   the permutations' arContactFrames and arInterruptFrames (combat.gd clip_timing).
# HYPOTHESIS:
#   - a clip whose phases have steps of their own is stretched to the way asked for (Rogue_Dash's has just its 8 m); a phase
#     that goes on (Barbarian_Charge) runs at its own speed for what the others leave of it;
#   - one without any steps that passes through foes (Teleport, ShadowStep, WraithStep) has him there at its first contact frame;
#     without that word too (Warlock_DemonicSlash not upgraded) he strikes where he stands;
#   - the blow of one that carries him lands at the plan's last contact frame;
#   - arEndingPreplayed comes before the first phase (Barbarian_Leap: 0.07 s of crouching);
#   - of a jump's conditions an upgrade bought (PowerConditionHasModPoints) is known; a buff or a thing worn does not hold.
# OURS: how he is stopped (below), where a blow after the way lands (fight.move_blow_radius), a loop that only the player's
#   letting go ends is played once.
extends RefCounted

const ClipPhases = preload("res://viewer/clip_phases.gd")
const HeroWay = preload("res://viewer/hero_way.gd")
const Rules = preload("res://viewer/rules.gd")
const Reach = preload("res://viewer/reach.gd")

const TO_PLACE := 4
const ALONG := [5, 11]
const STEP := 0.25       # OURS, m: how finely the way is looked at
const STEPS_OWN := 0.5   # OURS, m: a clip that goes less far has no way of its own
const SEARCHES := 6     # OURS: strides at the most from the end of the way back, for a place that a way of the grid leads to


# ---- the records (on the worker) ----

## What a power's record says of his going: {} for one that does not carry him, else {"range", "along", "over", "through",
## "held", "aims", "way"}. `value`: text -> number or null.
static func read(p: Dictionary, value: Callable) -> Dictionary:
	var type := int(p.get("ePowerTargetingType", 0))
	var far = p.get("tMovementPowerData")
	if not (type == TO_PLACE or type in ALONG) or not (far is Dictionary) or not (far.get("unk_b1f0f4e") is Dictionary):
		return {}
	var m = value.call(String(far.unk_b1f0f4e.get("formula", "")))
	if m == null or float(m) <= 0.0:
		return {}
	var is_on := func(k: String) -> bool: return int(p.get(k, 0)) != 0
	return {"range": float(m), "along": type in ALONG, "over": is_on.call("bUnlockedFromNavmeshDuring"), "through": is_on.call("bPassabilityDuringEnabled"),
		"held": is_on.call("bCannotBeInterruptedDuring"), "aims": is_on.call("bAutoTargetingEnabled"), "way": is_on.call("bRequiresPathToTarget")}


## The clips of the power's phases for hero.gd: {"power": its record's phases alone, "names": [{tPhaseName}], "clips":
## {permutation: {"clip", "seconds", "hits", "recover", "cancel", "go" (PackedVector3Array), "fps", "sounds" (clip_sound.gd clip_events)}},
## "tables": the sound tables those name}; {} for a clip of one piece that carries nobody. `c`: combat.gd.
static func clips(c, p: Dictionary, anim: int, actor: int, appearance: int, moves: bool) -> Dictionary:
	var perms: Array = c._rec(anim).get("ptPermutations", [])
	var phases: Array = _phases_of(p)
	if perms.is_empty() or (phases.is_empty() and not moves) or not Rules.flag("fight.skill_phases", true):
		return {}
	var out := {"power": {"arPhases": p.get("arPhases", []), "arEndingPreplayed": p.get("arEndingPreplayed", []), "ptPhaseInitialization": p.get("ptPhaseInitialization", [])},
		"names": perms.map(func(x): return {"tPhaseName": int(x.get("tPhaseName", 0))}), "clips": {}, "tables": {}}
	var sound = load("res://viewer/clip_sound.gd")      # (it preloads stats.gd, which preloads this)
	var topology := int(c._rec(actor).get("eTopology", -1))
	var wanted := {}
	for ph in phases:
		var i := _permutation(out.names, int(ph.get("tPhaseName", 0)))
		if i >= 0:
			wanted[i] = true
	if wanted.is_empty():
		if not moves:
			return {}
		wanted[0] = true
	for i in wanted:
		var clip: Dictionary = c.storage.animation_clip(anim, appearance, i)
		if clip.is_empty():
			return {}
		var t: Dictionary = c.clip_timing(anim, i)
		out.clips[i] = {"clip": clip, "seconds": float(clip.length), "hits": t.hits, "recover": t.recover, "cancel": t.cancel, "effect": t.effect,
			"go": clip.get("root_offset", PackedVector3Array()), "fps": float(clip.get("fps", 30.0)), "sounds": sound.clip_events(c.storage, anim, i, topology)}
		for e in out.clips[i].sounds:
			sound.read_table(c.storage, int(e.table), out.tables)
	return out


static func _phases_of(p: Dictionary) -> Array:
	var out := []
	for k in ["arEndingPreplayed", "arPhases"]:
		if p.get(k) is Array:
			out.append_array((p[k] as Array).filter(func(x): return x is Dictionary and int(x.get("tPhaseName", 0)) != 0))
	return out


static func _permutation(names: Array, phase: int) -> int:
	for i in names.size():
		if int(names[i].tPhaseName) == phase:
			return i
	return -1


# ---- the plan ----

## Whether a jump's condition holds. `mods`: stats.gd's upgrades bought.
static func holds(cond: Dictionary, mods: Dictionary) -> bool:
	var is_so := false
	if String(cond.get("__type", "")) == "PowerConditionHasModPoints":
		var of = cond.get("snoPower")
		var bought: Dictionary = mods.get(int(of.get("sno", -1)) if of is Dictionary else -1, {})
		is_so = bought.has(int(cond.get("szPowerMod", 0)))
	return is_so != (int(cond.get("bInverse", 0)) != 0)


## The phases as they come: [{"permutation", "loop", "seconds"}], at the least one.
static func steps(phased: Dictionary, mods: Dictionary) -> Array:
	var of: Dictionary = phased.clips
	var lengths := range((phased.names as Array).size()).map(func(i): return float(of[i].seconds) if of.has(i) else 0.0)
	var out: Array = ClipPhases.chain(phased.power, phased.names, lengths, -1.0, func(c): return holds(c, mods))
	out = out.filter(func(s): return of.has(int(s.permutation)))
	for ph in phased.power.arEndingPreplayed if phased.power.get("arEndingPreplayed") is Array else []:
		var i := _permutation(phased.names, int(ph.get("tPhaseName", 0)))
		if of.has(i) and not out.is_empty() and not out.any(func(s): return int(s.permutation) == i):
			out.push_front({"phase": int(ph.tPhaseName), "permutation": i, "loop": false, "seconds": lengths[i]})
	if out.is_empty():
		var first: int = of.keys()[0]
		out = [{"phase": 0, "permutation": first, "loop": false, "seconds": float(of[first].seconds)}]
	return out


static func _flat(v: Vector3) -> float:
	return Vector2(v.x, v.y).length()


## How far the clip of a step goes by itself, m.
static func _own(k: Dictionary) -> float:
	var go: PackedVector3Array = k.go
	return _flat(go[go.size() - 1] - go[0]) if go.size() > 1 else 0.0


## Whether these steps carry him at all.
static func carries(phased: Dictionary, chain: Array, move: Dictionary) -> bool:
	return not move.is_empty() and (bool(move.through) or chain.any(func(s): return _own(phased.clips[int(s.permutation)]) >= STEPS_OWN))


## The whole of it in the clip's time: {"steps" [{"permutation", "loop", "at", "seconds", "from", "to" (m of the way)}], "length",
## "hit", "recover", "cancel", "jump" (s, when he is there at once; -1), "far", "there" (s, when he has come)}.
## `far`: metres of the way, below 0 for one that goes nowhere.
static func plan(phased: Dictionary, chain: Array, far: float) -> Dictionary:
	var out := {"steps": [], "length": 0.0, "hit": -1.0, "recover": -1.0, "cancel": -1.0, "jump": -1.0, "far": maxf(far, 0.0), "there": 0.0}
	chain = chain.map(func(s): return _once(s, phased.clips[int(s.permutation)]))
	var own: Array = chain.map(func(s): return _own(phased.clips[int(s.permutation)]))
	var fixed := 0.0
	for i in chain.size():
		if not chain[i].loop:
			fixed += own[i]
	var goes := far >= 0.0
	var loops: bool = goes and chain.any(func(s): return s.loop)
	var once: bool = goes and not loops and fixed < STEPS_OWN
	var scale := 0.0
	if goes and not once and fixed > 0.0:
		scale = minf(1.0, far / fixed) if loops else far / fixed
	var rest := maxf(0.0, far - fixed * scale) if loops else 0.0
	var been := 0.0
	var hits := []
	for i in chain.size():
		var s: Dictionary = chain[i]
		var k: Dictionary = phased.clips[int(s.permutation)]
		var seconds := float(s.seconds)
		var by := 0.0
		if goes and s.loop:
			if own[i] >= STEPS_OWN:      # at its own speed, no longer than its record lets it
				var speed: float = own[i] / maxf(0.01, float(k.seconds))
				seconds = minf(rest / speed, maxf(seconds, float(k.seconds)))
				by = speed * seconds
			else:
				by = rest
			rest = maxf(0.0, rest - by)
			if seconds <= 0.0:
				continue
		elif goes:
			by = own[i] * scale
		var at: float = out.length
		for h in k.hits:
			if float(h) <= seconds:
				hits.append(at + float(h))
		out.recover = at + float(k.recover) if float(k.recover) > 0.0 and float(k.recover) <= seconds and not s.loop else -1.0
		out.cancel = at + maxf(0.0, float(k.cancel)) if not s.loop else -1.0
		(out.steps as Array).append({"permutation": int(s.permutation), "loop": bool(s.loop), "at": at, "seconds": seconds, "from": been, "to": been + by})
		been += by
		out.length += seconds
		if by > 0.0:
			out.there = at + _there(k, seconds, bool(s.loop))
	hits.sort()
	if not hits.is_empty():
		out.hit = hits[-1] if goes else hits[0]
	if once:
		out.jump = hits[0] if not hits.is_empty() else 0.0
		out.there = out.jump
	else:
		out.far = been if goes else 0.0
	if goes:
		out.hit = maxf(out.hit, float(out.there)) if out.hit < 0.0 else out.hit
	return out


# A phase that goes on till he has come there, with a clip whose own way is done long before its end (Spiritborn_Eagle_Focus2: a
# leap of 0.5 s and 2.5 s of standing), is that way once: its end is what the record's PhaseJumpDestinationReached waits for.
static func _once(s: Dictionary, k: Dictionary) -> Dictionary:
	if not s.loop or _own(k) < STEPS_OWN:
		return s
	var there := _there(k, float(k.seconds), false)
	return s if there > 0.9 * float(k.seconds) else {"phase": s.phase, "permutation": s.permutation, "loop": false, "seconds": there}


# When in the step his way is done.
static func _there(k: Dictionary, seconds: float, loop: bool) -> float:
	if loop:
		return seconds
	var all := _own(k)
	for i in (k.go as PackedVector3Array).size():
		if _flat(k.go[i] - k.go[0]) >= all - 0.01:
			return minf(seconds, i / float(k.fps))
	return seconds


## [m of the way, m over it] after `t` s of the plan.
static func place(phased: Dictionary, p: Dictionary, t: float) -> Array:
	if float(p.jump) >= 0.0:
		return [float(p.far) if t >= float(p.jump) else 0.0, 0.0]
	var at := [0.0, 0.0]
	for s in p.steps:
		if t < float(s.at):
			break
		var by := float(s.to) - float(s.from)
		var into := minf(t - float(s.at), float(s.seconds))
		if by <= 0.0:
			at = [float(s.to), 0.0]
			continue
		if s.loop:
			at = [float(s.from) + by * into / float(s.seconds), 0.0]
			continue
		var k: Dictionary = phased.clips[int(s.permutation)]
		var go: PackedVector3Array = k.go
		var f := clampf(into * float(k.fps), 0.0, go.size() - 1.0)
		var o := go[int(f)].lerp(go[mini(int(f) + 1, go.size() - 1)], f - floorf(f)) - go[0]
		var end := go[go.size() - 1] - go[0]
		var part := clampf(_flat(o) / _flat(end), 0.0, 1.0)
		# (some clips are made to come down lower than they began: the ground tells that here)
		at = [float(s.from) + by * part, maxf(0.0, o.z - end.z * part)]
	return at


# ---- where he comes to ----

## What stands at `p` and lets him not by: a closed door, a wall of light, a thing or a person; a foe where he does not pass
## through them. Who stops him is by `coll`, the power's own flags (collision_flags.gd), where it has them. With `over` only what nobody gets over: the door, the wall of light, a living barricade.
static func stops(h, p: Vector3, through: bool, over: bool, coll = null) -> bool:
	if h.ambient != null:
		for a in h._actors_by(p, h.radius):
			if float(a.get("radius", 0.0)) <= 0.0 or not (a.node as Node3D).visible or absf((a.node as Node3D).position.z - p.z) > 2.0:
				continue
			var shut: bool = a.get("door", false) and not a.get("opened", false) or a.get("barrier", false)
			var foe: bool = not shut and h.ambient.has_method("life_of") and h.ambient.harmable(a) and float(h.ambient.life_of(a)) > 0.0
			if not shut and not (foe and a.has("box")) and not h.held_by(a, coll):
				continue
			if coll == null and over and not shut and not (foe and a.has("box")):
				continue
			if coll == null and through and foe and not a.has("box"):
				continue
			if _nears(h, a, p):
				return true
	if h.bodies != null:
		for b in h.bodies.near(p):
			if (not over or b.get("barrier", false)) and h.held_by(b, coll) and _nears(h, b, p):
				return true
	return false


# Within his body's width of it, and not merely on the way out of it.
static func _nears(h, a: Dictionary, p: Vector3) -> bool:
	var gap: float = h._edge(a, p).z
	return gap < h.radius and gap < h._edge(a, h.position).z


static func _floor(h, p: Vector3):
	return h.storage.nav_floor(p + Vector3(0, 0, 0.25), 0)


static func _wall(h, p: Vector3) -> bool:
	return h.storage.has_method("nav_column") and h.storage.nav_column(p + Vector3(0, 0, 1.0), 0, 2) == "###"


## Where he comes to when he sets out for `to` (scene space). On the ground: straight on over the walk grid until something
## stops him. Over it (`over`: a leap, or one who is there at once): the farthest place of the way where he can stand, not
## behind a wall, a closed door or a wall of light, that a way of the grid leads to (fight.move_way_places places of it at the most).
static func end_of(h, to: Vector3, move: Dictionary, over: bool) -> Vector3:
	var from: Vector3 = h.position
	var dir := Vector3(to.x - from.x, to.y - from.y, 0)
	var far := minf(dir.length(), float(move.range))
	if far < 0.05 or h.storage == null:
		return from
	dir = dir.normalized()
	var n := ceili(far / STEP)
	var at := from
	var seen := []      # the places come by, each on its floor or null
	for i in range(1, n + 1):
		var q := from + dir * minf(far, i * STEP)
		q.z = at.z
		if stops(h, q, bool(move.through), over, move.get("coll")):
			break
		var f = _floor(h, q)
		var on := Vector3(q.x, q.y, (f as Vector3).z) if f != null else q
		var near: bool = f != null and absf(on.z - at.z) <= h.CLIMB
		if not over:
			if not near or (absf(on.z - at.z) >= h.LEVEL_STEP and not h._short_way(at, on)):
				break
			at = on
			continue
		if _wall(h, on if near else q):
			break
		seen.append(on if f != null and absf(on.z - at.z) <= Rules.num("fight.move_rise", 4.0) else null)
		if near:
			at = on
	if not over:
		return at
	var fits := func(i: int) -> bool:
		return seen[i] != null and not _taken(h, seen[i]) and (not bool(move.way) or bool(HeroWay.search(h.storage, from, seen[i], 0.0, false, Rules.whole("fight.move_way_places", 2000)).get("reached", false)))
	# from the farthest back in strides, then on from the one that fits to the next stride
	var stride := maxi(2, ceili(float(seen.size()) / SEARCHES))
	var i := seen.size() - 1
	while i >= 0:
		if fits.call(i):
			for k in range(mini(seen.size(), i + stride) - 1, i, -2):
				if fits.call(k):
					return seen[k]
			return seen[i]
		i -= stride
	return from


# Whether a body fills the place he would come down on (foes step aside: hero.gd _out_of_bodies).
static func _taken(h, p: Vector3) -> bool:
	return stops(h, p, true, false)


## Where the player means it to go, scene space.
##   the pad: where the stick is pushed; one with bAutoTargetingEnabled to the foe in front of him; else the way he faces;
##   the mouse: the ground under the cursor; one who fights by himself (hold_attack: a scripted run): his foe.
## To a foe he goes up to its body. One that goes along a way goes all of its range.
static func aim(h, move: Dictionary) -> Vector3:
	var way := Vector3.ZERO
	var foe := {}
	if h.move_to != Vector3.INF:
		way = h.move_to - h.position
	elif h._by_pad:
		if bool(move.aims):
			foe = h._aimed(float(move.range) + h.radius)
		if foe.is_empty():
			way = h._evade_aim(true).limit_length(1.0).normalized() * float(move.range)
	elif h.hold_attack:
		foe = h.attack_target if h.attack_target != null else h.ambient.target_near(h.position, float(move.range) + h.radius)
	else:
		way = h._evade_aim(false)
	if not foe.is_empty():
		way = (foe.node as Node3D).position - h.position
		way.z = 0.0
		way = way.normalized() * maxf(0.0, way.length() - float(foe.radius) - h.radius)
	way.z = 0.0
	if way.length() < 0.05:
		if not foe.is_empty() and not bool(move.along):
			return h.position      # he stands at it
		way = Vector3(cos(h.rotation.z), sin(h.rotation.z), 0) * float(move.range)
	return h.position + (way.normalized() * float(move.range) if bool(move.along) else way.limit_length(float(move.range)))


## The foe its blow lands on: the nearest to where he came to, for one on the ground to all of his way; {} for none.
static func struck(h, from: Vector3, over: bool) -> Dictionary:
	var best := {}
	var best_d := Rules.num("fight.move_blow_radius", 3.0)
	var a2 := Vector2(h.position.x, h.position.y)
	var b2 := a2 if over else Vector2(from.x, from.y)
	for a in h._actors_by(h.position, best_d + (0.0 if over else from.distance_to(h.position))):
		if a.get("dead", false) or not is_instance_valid(a.get("node")) or not h.ambient.harmable(a) or absf((a.node as Node3D).position.z - h.position.z) > 3.0:
			continue
		var at := Vector2((a.node as Node3D).position.x, (a.node as Node3D).position.y)
		var d := Geometry2D.get_closest_point_to_segment(at, a2, b2).distance_to(at) - float(a.radius) + (100.0 if float(h.ambient.life_of(a)) <= 0.0 else 0.0)
		if d - (100.0 if d > 90.0 else 0.0) <= Rules.num("fight.move_blow_radius", 3.0) and (best.is_empty() or d < best_d) and not h._barred(a):
			best = a
			best_d = d
	return best
