# How a monster moves in a fight and what it does between its blows: it turns at its own speed, runs and sprints by its table, steps
# back, goes round its foe, taunts, slips aside, calls those beside it. combat.gd monster() reads it with read() ("ways"), its loop
# asks these at four places: noticed, acts, ready, run. docs/11_behaviours.md has the counts and every field.
#
# What decides in the game are AI behaviours and states (groups 3 and 4), which the client holds no records of. What is left of them:
#   base/DependencyTable.dat (depends.gd ai_names): the powers a behaviour and its states name. Those of moving are powers of their own:
#       eMovementStyleOverride 3: round the target (AI_CircleStrafe, AI_Circle); eFacingStyleOverride 1: it faces it meanwhile;
#       "backpedal" in the name: a step back (no field tells it from a plain approach but the facing); ptScriptFormulas: their numbers.
#   MonsterFamilyDefinition.arArchetypes[]: flSpeedStrafing, tFacingData {flTurnSpeed, flRunTurnSpeed, flDefaultAttackTurnSpeed} rad/s,
#       gbidInCombatDynamicMovementData, gbidDefaultDynamicMovementData -> a row of the balance table DynamicMovementData
#       {tDynamicFacingTolerances, tDynamicTurnSpeeds, tDynamicRunSpeeds, tDynamicSprintDistances [least, spread], flDynamicSprintSpeed,
#       flDynamicSprintTurnSpeed}. The second number is a spread: 12 and 987, 20 and 979 make 999.
#   PowerDefinition.tMovementPowerData.aFacingAngleThreshold; arFacingWindows[] {nFrameStart, nFrameEnd, flMaxYawSpeed degrees/s}.
# HYPOTHESIS: the run goes at its full speed with an error of facing within the first tolerance and at its least past the whole of it, the
#   turning the other way round; it sprints while its foe is so far as tDynamicSprintDistances tells.
# HYPOTHESIS: flDynamicAccelerationSpeed (0 to 15) is how many m/s it gains a second, from the least of its tDynamicRunSpeeds on; 0: at once (the
#   goblin runs off at 0, the heavy spitter of 0.5 to 5 m/s has 1). flDynamicDecelerationSpeed and -Distance are not used: they are of the
#   end of a way, and one that fights is at its foe before its way ends.
# HYPOTHESIS: a blow begins once the error of facing is within aFacingAngleThreshold; in a window of 0 degrees/s it turns at
#   flDefaultAttackTurnSpeed (of 995 powers with a window most have 0), and outside the windows not at all.
# HYPOTHESIS: of AI_Backpedal's numbers (2, 1) the first is how many metres; of the circles' (6, 10, 9, 25) the first two are from
#   and to how far off; the others are not used. AI_Circle's ring is kept by those alone who strike from as far.
# OURS (rules.gd, fight.way_*): when it does which, how often, and how far it slips aside. No record the client holds says it.
extends RefCounted

const Depends = preload("res://viewer/depends.gd")
const PowerFields = preload("res://viewer/power_fields.gd")
const Rules = preload("res://viewer/rules.gd")
const States = preload("res://viewer/states.gd")

const ROUND := 3      # eMovementStyleOverride
const FACES := 1      # eFacingStyleOverride
# the clips, as the scene names them on the actor (ambient.gd is_clip: "way_...")
const BACK := "way_back_loop"
const LEFT := "way_left_loop"
const RIGHT := "way_right_loop"
const TURN_LEFT := "way_turn_left_loop"
const TURN_RIGHT := "way_turn_right_loop"
const TAUNT := "way_taunt"
const NOTICE := "way_notice"
const EVADE := "way_evade"
const SPRINT := "sprint"

var _rng := RandomNumberGenerator.new()


# ---- from the records ----

static var _rows := {}      # gbid -> the row of DynamicMovementData
static var _rows_lock := Mutex.new()


static func _row(storage, gbid) -> Dictionary:
	if not (gbid is String) or gbid == "" or not storage.has_method("balance_row_json"):
		return {}
	_rows_lock.lock()
	var kept = _rows.get(gbid)
	_rows_lock.unlock()
	if kept != null:
		return kept
	var r = JSON.parse_string(storage.balance_row_json(gbid))
	var out := {}
	if r is Dictionary and r.get("tDynamicRunSpeeds") is Array:
		out = {"within": _pair(r, "tDynamicFacingTolerances"), "turn": _pair(r, "tDynamicTurnSpeeds"), "run": _pair(r, "tDynamicRunSpeeds"),
			"sprint_from": _pair(r, "tDynamicSprintDistances"), "sprint": float(r.get("flDynamicSprintSpeed", 0.0)), "sprint_turn": float(r.get("flDynamicSprintTurnSpeed", 0.0)),
			"gathers": float(r.get("flDynamicAccelerationSpeed", 0.0))}
	_rows_lock.lock()
	_rows[gbid] = out
	_rows_lock.unlock()
	return out


static func _pair(r: Dictionary, key: String) -> Vector2:      # (from, to)
	var v = r.get(key)
	return Vector2(float(v[0]), float(v[0]) + maxf(0.0, float(v[1]))) if v is Array and v.size() > 1 else Vector2.ZERO


## `c`: combat.gd; `md`: the actor's ptMonsterData[0]; `arch`: its archetype; `words`: Callable(power's name) -> its words.
static func read(c, md: Dictionary, arch: Dictionary, clips: Dictionary, words: Callable) -> Dictionary:
	var facing: Dictionary = arch.get("tFacingData", {}) if arch.get("tFacingData") is Dictionary else {}
	var out := {"turn": float(facing.get("flTurnSpeed", 0.0)), "run_turn": float(facing.get("flRunTurnSpeed", 0.0)), "attack_turn": float(facing.get("flDefaultAttackTurnSpeed", 0.0)),
		"strafe": float(arch.get("flSpeedStrafing", 0.0)), "move": {}, "back": 0.0, "round": {}, "taunt": {}, "notice": {}, "evades": []}
	for k in ["gbidInCombatDynamicMovementData", "gbidDefaultDynamicMovementData"]:
		if (out.move as Dictionary).is_empty():
			out.move = _row(c.storage, arch.get(k))
	var ai: Array = (md.get("arAIBehaviors", []) as Array).filter(func(b): return b != null).map(func(b): return int(b.get("sno", -1)) if b is Dictionary else int(b))
	for power in Depends.ai_names(c.storage, ai):
		var name := String(c.storage.sno_info(int(power)).get("name", ""))
		var w: Array = words.call(name)
		var moving := "backpedal" in w or "circle" in w or "strafe" in w
		var jumps := ("teleport" in w or "blink" in w) and not STORY.any(func(x): return x in w)
		var still := "taunt" in w or "aggro" in w or "evade" in w or jumps
		if not moving and not still:
			continue
		var p: Dictionary = c._rec(int(power))
		if c._first_blow(p) >= 0:      # (a blow struck while it backs off or goes round is a blow: combat.gd "attacks")
			continue
		if moving:
			var n := func(i: int) -> float:
				var v = c._value(p, "SF_%d" % i) if (p.get("ptScriptFormulas", []) as Array).size() > i else null
				return float(v) if v != null else 0.0
			if int(p.get("eMovementStyleOverride", 0)) == ROUND:
				if (out.round as Dictionary).is_empty() or int(p.get("eFacingStyleOverride", 0)) == FACES:
					out.round = {"faces": int(p.get("eFacingStyleOverride", 0)) == FACES or int(p.get("bSetLookAtTarget", 0)) != 0, "from": n.call(0), "to": n.call(1)}
			elif "backpedal" in w:
				out.back = maxf(float(out.back), n.call(0) if n.call(0) > 0.0 else Rules.num("fight.way_back_far", 2.0))
			continue
		var anim := int(clips.get(int(power), -1))
		if anim <= 0:
			continue
		var one := {"power": int(power), "name": name, "anim": anim, "length": float(c.clip_timing(anim).length)}
		if "taunt" in w:
			if (out.taunt as Dictionary).is_empty():
				out.taunt = one
		elif "aggro" in w:
			if (out.notice as Dictionary).is_empty():
				out.notice = one
		elif (out.evades as Array).size() < 2:
			one["slot"] = EVADE + str((out.evades as Array).size())
			one["side"] = side_of(name, w)
			if jumps:      # HYPOTHESIS: how far is the first of its own numbers (ghost_teleport 20), or its reach
				var far = c._value(p, "SF_0") if not (p.get("ptScriptFormulas", []) as Array).is_empty() else null
				var own := far_of(c, p)
				one["jump"] = own if own > 0.0 else float(far) if far != null and float(far) > 1.0 else Rules.num("fight.way_teleport", 10.0)
			(out.evades as Array).append(one)
	return out


## Where to a slip goes by its name (no field of it tells): 1 to its left, -1 to its right, 0 back.
static func side_of(name: String, w: Array) -> int:
	if "left" in w or name.ends_with("L"):
		return 1
	return -1 if "right" in w or name.ends_with("R") else 0


# Words of powers that belong to a scene and not to the fight between two blows.
const STORY := ["spawn", "ambush", "intro", "out", "in", "setup", "set", "summoned", "despawn", "qst", "player", "npc", "death", "tether"]
const RUSH := ["charge", "leap", "dash", "pounce", "lunge"]


## tMovementPowerData.unk_b1f0f4e: how far it carries (hero_moves.gd), m; 0 when the record has none.
static func far_of(c, p: Dictionary) -> float:
	var t = p.get("tMovementPowerData")
	var v = c._value(p, String(t.unk_b1f0f4e.get("formula", ""))) if t is Dictionary and t.get("unk_b1f0f4e") is Dictionary else null
	return float(v) if v != null else 0.0


## A blow that carries its body to the foe (a charge, a leap; HYPOTHESIS: by the words of its name, and the record says how far:
## the movement's own number or the attack's radius). It is no plain blow: it is struck from farther off than those (rush), and lands as near
## as they do. One that would not be among the `most` whose clips are read takes the last place of them.
static func find_rush(c, m: Dictionary, most: int) -> void:
	var w: Dictionary = m.get("ways", {})
	if w.is_empty() or not Rules.flag("fight.ways", true):
		return
	var all: Array = m.attacks
	var near := float(m.attack.reach)
	if near >= Rules.num("fight.ranged_from", 3.0):
		return
	for i in range(1, all.size()):
		var words: Array = Array(String(all[i].name).to_lower().split("_"))
		if not RUSH.any(func(x): return x in words) or STORY.any(func(x): return x in words) or all[i].get("enraged", false):
			continue
		var far := maxf(far_of(c, c._rec(int(all[i].power))), float(all[i].reach))
		if far <= near + 1.0:
			continue
		if i >= most and most > 1:
			var slot: String = all[i].slot
			all[i].slot = all[most - 1].slot
			all[most - 1].slot = slot
			var other = all[most - 1]
			all[most - 1] = all[i]
			all[i] = other
			i = most - 1
		var at: Dictionary = all[i]
		at["lands"] = at.merged({"reach": near + Rules.num("fight.way_rush_wide", 1.0)}, true)
		at["near"] = near
		at["reach"] = far
		w["rush"] = at
		return


## What its power does for it while it uses it (bUntargetableDuring, bInvulnerableDuring, bCannotDieDuring, bInterruptOnDamage).
static func keeps_of(p: Dictionary) -> Dictionary:
	var out := {}
	if int(p.get("bInvulnerableDuring", 0)) != 0 or int(p.get("bUntargetableDuring", 0)) != 0:
		out["whole"] = true
	if int(p.get("bCannotDieDuring", 0)) != 0:
		out["lives"] = true
	if int(p.get("bInterruptOnDamage", 0)) != 0:
		out["breaks"] = true
	return out


## What of a blow's damage reaches it while it uses such a power.
static func let_in(a: Dictionary, damage: float) -> float:
	var f = a.get("fight")
	if not (f is Dictionary) or String(f.get("state", "")) != "swing":
		return damage
	var k = (f.get("atk", {}) as Dictionary).get("keeps")
	if not (k is Dictionary) or k.is_empty():
		return damage
	if k.get("whole", false):
		return 0.0
	return minf(damage, maxf(0.0, float(a.life) - 1.0)) if k.get("lives", false) and a.has("life") else damage


## When in a blow's clip it turns and how fast: [[from s, to s, rad/s (0: its own)]], [] when the record has no window.
static func windows(p: Dictionary, fps: float) -> Array:
	var out := []
	for w in p.get("arFacingWindows", []):
		if w is Dictionary and fps > 0.0:
			out.append([float(w.get("nFrameStart", 0)) / fps, float(w.nFrameEnd) / fps if int(w.get("nFrameEnd", -1)) >= 0 else INF, deg_to_rad(float(w.get("flMaxYawSpeed", 0.0)))])
	return out


## How it comes near for this blow (power_fields.gd approach), with the movement table's row it names: "move".
static func comes_of(c, p: Dictionary) -> Dictionary:
	var out := PowerFields.approach(p)
	out["move"] = _row(c.storage, out.row) if out.row != "" else {}
	return out


static func faces_within(p: Dictionary) -> float:
	var m = p.get("tMovementPowerData")
	var v := float(m.get("aFacingAngleThreshold", 0.0)) if m is Dictionary else 0.0
	return v if v > 0.0 else PI


## The clips a scene loads for it, as combat.gd clip_slots writes them.
static func slots(m: Dictionary) -> Array:
	var w: Dictionary = m.get("ways", {})
	if w.is_empty() or not Rules.flag("fight.ways", true):
		return []
	var out := []
	if float(w.back) > 0.0:
		out.append([BACK, "AnimKey_Backpedal"])
	if not (w.round as Dictionary).is_empty() and w.round.faces:
		out.append([LEFT, "AnimKey_Walk_Strafe_Left"])
		out.append([RIGHT, "AnimKey_Walk_Strafe_Right"])
	if float(w.turn) > 0.0 and float(w.turn) < Rules.num("fight.way_turn_seen", 3.2):      # OURS: a quick one's turn is over before its clip is seen
		out.append([TURN_LEFT, "AnimKey_Neutral_TurnLeft"])
		out.append([TURN_RIGHT, "AnimKey_Neutral_TurnRight"])
	var sprints: bool = (m.get("attacks", []) as Array).any(func(at): return int((at.get("comes", {}) as Dictionary).get("rate", -1)) == PowerFields.SPRINT)
	if sprints or not (w.move as Dictionary).is_empty() and (w.move.sprint_from as Vector2).x < Rules.num("fight.aggro", 12.0) * 2.0:
		out.append([SPRINT, "AnimKey_Sprint"])
	for k in [[TAUNT, w.taunt], [NOTICE, w.notice]] + (w.evades as Array).map(func(e): return [e.slot, e]):
		if not (k[1] as Dictionary).is_empty():
			out.append([k[0], String(k[1].name)])
	return out


# ---- turning ----

static func yaw(node: Node3D) -> float:
	return atan2(node.basis.x.y, node.basis.x.x)      # the model's forward is +X


## Turns it from `from` towards the way `to` (flat), at most `speed` rad/s (0: at once); what is left of the turn.
static func turn(a: Dictionary, from: float, to: Vector3, speed: float, dt: float) -> float:
	if to.x * to.x + to.y * to.y < 1e-6:
		return 0.0
	var off := angle_difference(from, atan2(to.y, to.x))
	var by := off if speed <= 0.0 else clampf(off, -speed * dt, speed * dt)
	(a.node as Node3D).basis = Basis(Vector3(0, 0, 1), from + by).scaled(a.get("scale", Vector3.ONE))
	return absf(off - by)


# ---- in the fight ----

static func _has(a: Dictionary, clip: String) -> bool:
	return a.get("player") != null and (a.player as AnimationPlayer).has_animation(clip)


static func _once(a: Dictionary, clip: String) -> float:      # plays it from its beginning: its length
	var p: AnimationPlayer = a.player
	p.play(clip, 0.1)
	p.seek(0.0, true)
	return p.get_animation(clip).length


## Whether it may begin the blow `atk` now: it has turned far enough to its foe. Turns it else.
func ready(c, a: Dictionary, m: Dictionary, atk: Dictionary, at: Vector3, dt: float) -> bool:
	var w: Dictionary = m.get("ways", {})
	if w.is_empty() or not atk.has("faces_within") or not Rules.flag("fight.ways", true):
		return true
	var node: Node3D = a.node
	var from := yaw(node)
	var to := at - node.position
	var off := angle_difference(from, atan2(to.y, to.x))
	if absf(off) <= float(atk.faces_within) or float(w.turn) <= 0.0 or Vector2(to.x, to.y).length() > float((atk.get("comes", {}) as Dictionary).get("faces_from", INF)):
		return true
	turn(a, from, to, float(w.turn), dt)
	var clip := TURN_LEFT if off > 0.0 else TURN_RIGHT
	c.ambient._play(a, clip if _has(a, clip) else "idle")
	return false


## In a blow: it turns after its foe in the record's windows. False when the record has none (combat.gd turned it as the blow began).
static func turns_in_blow(a: Dictionary, f: Dictionary, m: Dictionary, atk: Dictionary, at: Vector3, dt: float) -> void:
	for w in atk.get("windows", []):
		if float(f.get("since", 0.0)) >= float(w[0]) and float(f.since) <= float(w[1]):
			turn(a, yaw(a.node), at - (a.node as Node3D).position, float(w[2]) if float(w[2]) > 0.0 else float((m.ways as Dictionary).attack_turn), dt)
			return


## One step of the run along its path: its speed by its table, its body turning as fast as it can. `times`: what states and boons make of it.
static func run(c, a: Dictionary, f: Dictionary, m: Dictionary, gap: float, times: float, dt: float, atk := {}) -> void:
	var w: Dictionary = m.get("ways", {})
	var comes: Dictionary = atk.get("comes", {}) if Rules.flag("fight.way_by_blow", true) else {}
	var speed := float(m.run) if float(m.run) > 0.0 else float(f.was_speed)
	var clip := "run" if _has(a, "run") else "walk"
	if w.is_empty() or not Rules.flag("fight.ways", true):
		a.speed = speed * times
		c.ambient._step(a, dt)
		c.ambient._play(a, clip)
		return
	var turns := float(w.run_turn)
	var move: Dictionary = comes.get("move", {}) if not (comes.get("move", {}) as Dictionary).is_empty() else w.move
	var rate := int(comes.get("rate", -1))
	if not move.is_empty():
		var off := float(f.get("off", 0.0))
		var k := clampf((off - (move.within as Vector2).x) / maxf(1e-3, (move.within as Vector2).y - (move.within as Vector2).x), 0.0, 1.0)
		turns = lerpf((move.turn as Vector2).x, (move.turn as Vector2).y, k)
		if k <= 0.0 and float(move.sprint) > 0.0 and gap > (move.sprint_from as Vector2).x and gap <= (move.sprint_from as Vector2).y:
			speed = float(move.sprint)
			turns = float(move.sprint_turn)
			if _has(a, SPRINT):
				clip = SPRINT
		elif (move.run as Vector2).y > 0.0:
			speed = lerpf((move.run as Vector2).y, (move.run as Vector2).x, k)
	# the blow's own rate: how it comes for this one
	if rate == PowerFields.WALK and float(m.walk) > 0.0 or comes.get("key", "") == "AnimKey_Walk":
		speed = float(m.walk) if float(m.walk) > 0.0 else speed
		clip = "walk"
	elif (rate == PowerFields.SPRINT or comes.get("key", "") == "AnimKey_Sprint") and maxf(float(m.sprint), float(move.get("sprint", 0.0))) > 0.0:
		speed = maxf(speed, float(m.sprint) if float(m.sprint) > 0.0 else float(move.sprint))
		clip = SPRINT if _has(a, SPRINT) else clip
	if float(move.get("gathers", 0.0)) > 0.0 and Rules.flag("fight.way_gathers", true):      # (combat.gd takes "pace" away where it stands or strikes)
		speed = minf(speed, float(f.get("pace", maxf((move.run as Vector2).x, float(m.walk)))) + float(move.gathers) * dt)
		f["pace"] = speed
	a.speed = speed * float(comes.get("times", 1.0)) * times
	var node: Node3D = a.node
	var was := node.position
	var from := yaw(node)
	c.ambient._step(a, dt)
	f["off"] = turn(a, from, node.position - was, turns, dt)
	c.ambient._play(a, clip)


## It has seen its foe: it may show it first, and those who stand near it come too.
func noticed(c, a: Dictionary, f: Dictionary, m: Dictionary, gap: float) -> void:
	if not Rules.flag("fight.ways", true):
		return
	f["rouse_in"] = ROUSE_IN
	f["rouse_at"] = (a.node as Node3D).position
	var w: Dictionary = m.get("ways", {})
	if w.is_empty() or gap < Rules.num("fight.way_notice_from", 5.0):
		return
	if not (w.notice as Dictionary).is_empty() and _has(a, NOTICE):
		f["way"] = {"do": NOTICE, "left": _once(a, NOTICE)}
	elif not (w.taunt as Dictionary).is_empty() and _has(a, TAUNT) and _rng.randf() < Rules.num("fight.way_taunt_seen", 0.25):
		f["way"] = {"do": TAUNT, "left": _once(a, TAUNT)}


# OURS: no field read says that one calls the others to a fight; without it those of one pack woke one after another. Those it
# wakes wake no others.
const ROUSE_IN := 0.3
func _rouse(c, a: Dictionary, from: Vector3) -> void:
	var near := Rules.num("fight.way_rouse", 6.0)
	for o in c.fighters() if near > 0.0 else []:
		if is_same(o, a) or not (o.get("fight") is Dictionary) or String(o.fight.state) != "idle" or o.has("arena") or o.get("dead", false) or o.get("held", false) or o.get("peace", false):
			continue
		if (o.node as Node3D).position.distance_to(from) <= near and c.ambient.life_of(o) > 0.0 and not c.barred(a, (o.node as Node3D).position):
			o.fight.state = "chase"
			o.fight.repath = 0.0


## It was struck: one that can slips aside (acts, in the next frame).
func struck(a: Dictionary, m: Dictionary) -> void:
	var f = a.get("fight")
	if not (f is Dictionary) or ((m.get("ways", {}) as Dictionary).get("evades", []) as Array).is_empty() or String(f.state) != "chase" or float(f.get("evade_in", 0.0)) > 0.0:
		return
	f["evade_in"] = Rules.num("fight.way_evade_every", 8.0)
	if _rng.randf() < Rules.num("fight.way_evade", 0.3):
		f["evades"] = true


static func stops(f: Dictionary) -> void:
	if f.has("way"):
		f.erase("way")
		f.repath = 0.0


## What it does while it chases and cannot strike yet: true when this frame was spent so.
func acts(c, a: Dictionary, f: Dictionary, m: Dictionary, atk: Dictionary, gap: float, at: Vector3, dt: float) -> bool:
	var w: Dictionary = m.get("ways", {})
	if w.is_empty() or not Rules.flag("fight.ways", true):
		return false
	f["evade_in"] = float(f.get("evade_in", 0.0)) - dt
	f["taunt_in"] = float(f.get("taunt_in", 0.0)) - dt
	if f.has("rouse_in"):
		f.rouse_in = float(f.rouse_in) - dt
		if float(f.rouse_in) <= 0.0:
			f.erase("rouse_in")
			_rouse(c, a, f.rouse_at)
	if States.held(a):
		stops(f)
		return false
	if f.get("evades", false):
		f.erase("evades")
		f["reaches"] = float(atk.reach)
		_slips(c, a, f, w, at)
	if not f.has("way"):
		if float(f.rest) <= 0.0:
			f.erase("way_asked")
			return false
		if f.has("way_asked") or gap > float(atk.reach):
			return false
		f["way_asked"] = true      # once a rest
		_choose(c, a, f, w, atk, gap, at)
		if not f.has("way"):
			return false
	return _goes_on(c, a, f, m, at, dt)


# OURS throughout: which of the ways its AI names it takes after a blow.
func _choose(c, a: Dictionary, f: Dictionary, w: Dictionary, atk: Dictionary, gap: float, at: Vector3) -> void:
	var shoots := float(atk.reach) >= Rules.num("fight.ranged_from", 3.0)
	var back: bool = float(w.back) > 0.0 and _has(a, BACK)
	if shoots and back and gap < float(atk.reach) * Rules.num("fight.way_near", 0.5) and _goes_back(c, a, f, w, at, BACK, 0):
		return
	var can := [["", Rules.num("fight.way_stand", 3.0)]]
	if back and not shoots and gap < float(w.back):
		can.append([BACK, Rules.num("fight.way_back", 1.0)])
	if not (w.round as Dictionary).is_empty() and float(w.strafe) > 0.0:
		can.append([LEFT, Rules.num("fight.way_round", 3.0)])
	if not (w.taunt as Dictionary).is_empty() and _has(a, TAUNT) and float(f.taunt_in) <= 0.0:
		can.append([TAUNT, Rules.num("fight.way_taunt", 0.5)])
	var total := 0.0
	for k in can:
		total += float(k[1])
	var draw := _rng.randf() * total
	for k in can:
		draw -= float(k[1])
		if draw < 0.0:
			match String(k[0]):
				BACK:
					_goes_back(c, a, f, w, at, BACK, 0)
				LEFT:
					_goes_round(c, a, f, w, shoots, at)
				TAUNT:
					f.taunt_in = Rules.num("fight.way_taunt_every", 12.0)
					f["way"] = {"do": TAUNT, "left": _once(a, TAUNT)}
			return


# ---- a blow that carries ----

## The blow it goes for with its foe beyond its plain one's reach: its charge, now and then (OURS: how often), else the plain one.
func rush(c, a: Dictionary, f: Dictionary, m: Dictionary, gap: float) -> Dictionary:
	var at: Dictionary = (m.get("ways", {}) as Dictionary).get("rush", {})
	if at.is_empty() or gap > float(at.reach) or gap < float(at.near) + 1.5 or not Rules.flag("fight.ways", true) or Time.get_ticks_msec() < int(f.get("rush_after", 0)) \
			or float((f.get("cool", {}) as Dictionary).get(int(at.power), 0.0)) > 0.0 or not States.may_use(a, at.get("controls", {})) or not _has(a, c.step_slot(String(at.slot), at.get("steps", []), 0)):
		return m.attack
	f["rush_after"] = Time.get_ticks_msec() + int(Rules.num("fight.way_rush_every", 6.0) * 1000.0)
	if _rng.randf() >= Rules.num("fight.way_rush", 0.5):
		return m.attack
	f["next"] = at
	return at


## A blow begins: one that carries sets off on its way, to stand before its foe when it lands. Without a straight way it stays.
func begins(c, a: Dictionary, f: Dictionary, atk: Dictionary, at: Vector3) -> void:
	f.erase("rush")
	if not atk.has("lands"):
		return
	var from: Vector3 = (a.node as Node3D).position
	var off := Vector3(at.x - from.x, at.y - from.y, 0.0)
	var far := off.length() - float(a.get("radius", 0.0)) - float(atk.near) * 0.5
	if far <= 0.1 or not _way_to(c, a, from + off.normalized() * far):
		return
	var hit := float(atk.hit_at) if float(atk.hit_at) >= 0.0 else float(atk.clip_length) * Rules.num("fight.blow_at", 0.5)
	f["rush"] = far / maxf(0.15, hit)


static func rushes(c, a: Dictionary, f: Dictionary, dt: float) -> void:
	if a.path_i >= (a.path as PackedVector3Array).size() or States.held(a):
		f.erase("rush")
		return
	a.speed = float(f.rush)
	c.ambient._step(a, dt)


# A straight way to `to` over the walk grid; false when there is none. (A scene without a grid: as the crow flies.)
func _way_to(c, a: Dictionary, to: Vector3) -> bool:
	var from: Vector3 = (a.node as Node3D).position
	var store = c.ambient.get("storage")
	var way := PackedVector3Array([from, to])
	if store != null and store.has_method("nav_straight"):
		way = store.nav_straight(from, to)
	if way.size() < 2:
		return false
	a.path = way
	a.path_i = 1
	return true


func _goes_back(c, a: Dictionary, f: Dictionary, w: Dictionary, at: Vector3, clip: String, side: int, far := -1.0, speed := 0.0) -> bool:
	var from: Vector3 = (a.node as Node3D).position
	var off := Vector3(from.x - at.x, from.y - at.y, 0.0)
	if off.length() < 1e-3:
		return false
	off = off.normalized()
	if side != 0:      # aside: to its left it is +90 degrees from the way to its foe
		off = Vector3(off.y, -off.x, 0.0) * float(side)
	if not _way_to(c, a, from + off * (far if far > 0.0 else float(w.back))):
		return false
	f["way"] = {"do": clip, "left": INF, "faces": true, "speed": speed}
	return true


func _goes_round(c, a: Dictionary, f: Dictionary, w: Dictionary, shoots: bool, at: Vector3) -> void:
	var from: Vector3 = (a.node as Node3D).position
	var off := Vector3(from.x - at.x, from.y - at.y, 0.0)
	var r := off.length()
	if r < 0.5:
		return
	var keeps := r
	if shoots and float(w.round.to) > float(w.round.from):
		keeps = clampf(r, float(w.round.from), float(w.round.to))
	var side := 1 if _rng.randf() < 0.5 else -1
	var arc := float(w.strafe) * maxf(0.3, float(f.rest))
	for s in [side, -side]:
		var to := at + off.rotated(Vector3(0, 0, 1), -float(s) * minf(1.0, arc / r)) * (lerpf(r, keeps, 0.5) / r)
		if _way_to(c, a, Vector3(to.x, to.y, from.z)):
			var clip := LEFT if s > 0 else RIGHT
			f["way"] = {"do": clip if w.round.faces and _has(a, clip) else "walk", "left": float(f.rest), "faces": w.round.faces, "speed": float(w.strafe)}
			return


func _slips(c, a: Dictionary, f: Dictionary, w: Dictionary, at: Vector3) -> void:
	var can := (w.evades as Array).filter(func(e): return _has(a, e.slot))
	if can.is_empty():
		return
	var e: Dictionary = can[_rng.randi() % can.size()]
	var seconds := maxf(0.2, float(e.length))
	if e.has("jump"):
		_jumps(c, a, f, e, at)
		return
	var own := float((a.get("clip_pace", {}) as Dictionary).get(e.slot, 0.0))      # m/s its clip itself goes
	var far := own * seconds if own > 0.1 else Rules.num("fight.way_evade_far", 3.0)
	if _goes_back(c, a, f, w, at, e.slot, int(e.side), far, far / seconds):
		f.way.left = _once(a, e.slot)


# It is gone from here and stands elsewhere, as far from its foe as it strikes from (OURS), once half its clip is over (OURS).
func _jumps(c, a: Dictionary, f: Dictionary, e: Dictionary, at: Vector3) -> void:
	var from: Vector3 = (a.node as Node3D).position
	var off := Vector3(from.x - at.x, from.y - at.y, 0.0)
	var r := clampf(float((f.get("reaches", 0.0))) * 0.8, 1.5, float(e.jump))
	for i in 4:
		var to := at + (off.normalized() if off.length() > 1e-3 else Vector3.RIGHT).rotated(Vector3(0, 0, 1), _rng.randf_range(-PI, PI)) * r
		to.z = from.z
		if from.distance_to(to) > 1.5 and from.distance_to(to) <= float(e.jump) and _way_to(c, a, to):
			var end: Vector3 = (a.path as PackedVector3Array)[-1]
			a.path = PackedVector3Array()
			a.path_i = 0
			var length := _once(a, e.slot)
			f["way"] = {"do": e.slot, "left": length, "to": end, "there": length * 0.5}
			return


func _goes_on(c, a: Dictionary, f: Dictionary, m: Dictionary, at: Vector3, dt: float) -> bool:
	var way: Dictionary = f.way
	var w: Dictionary = m.ways
	var node: Node3D = a.node
	way.left = float(way.left) - dt
	var goes: bool = way.has("faces")
	if float(way.left) <= 0.0 or goes and a.path_i >= (a.path as PackedVector3Array).size():
		stops(f)
		return false
	var from := yaw(node)
	if way.has("to") and float(way.left) <= float(way.there):
		node.position = way.to
		way.erase("to")
	if not goes:      # a taunt, a start: on its feet, turning to its foe
		turn(a, from, at - node.position, float(w.turn), dt)
		return true
	var speed := float(way.speed) if float(way.speed) > 0.0 else float(m.walk) if float(m.walk) > 0.0 else float(f.was_speed)
	a.speed = speed * States.pace(a, c.stats.numbers_of_states())
	var was := node.position
	c.ambient._step(a, dt)
	turn(a, from, at - node.position if way.faces else node.position - was, float(w.turn), dt)
	if not String(way.do).begins_with(EVADE):
		c.ambient._play(a, String(way.do) if _has(a, String(way.do)) else "walk")
	return true
