# A boss's stagger: the bar under his life, what fills it, the time he is out of the fight, his getting up. combat.gd
# monster() reads it (`read`), a control the hero lays is told with `control`, each frame `tick`. docs/10_actors.md "A boss's stagger".
#
# From the records:
#   ActorDefinition.ptMonsterData[0].snoStaggerPower   the power he plays while he is staggered. 553 of the 3653 foes have one: 535 of
#       the 538 of a boss's rank and 18 others. Only these can be staggered (HYPOTHESIS);
#   ...snoStaggerSettings   every actor with a monster's data names one (7,481 of 7,707 "Boss_Default"), and nothing else names them; but
#       the client holds no data of them: StaggerDefinition has no fields, the 80 records (group 130) are empty. HYPOTHESIS, by its name
#       alone: "Boss_No_Stagger" is never staggered. The attribute table knows a threshold and a loss a second (Stagger_Threshold_*,
#       Stagger_Decay_Rate_*), all 0 there, and no record sets them;
#   the power's arPhases and its clip's permutations: falling, a phase that only the server ends (it goes on), getting up;
#   the power's arBuffs[]: one that ends and stuns or throws down (dwCCFlags) on 146 of the 553, mostly 7 s (6 to 30).
#       HYPOTHESIS: the stagger lasts as long. (It may be for those he called: "Generic_Stagger_Stun_Summons".)
#   PowerDefinition.arBuffs[].tCrowdControl.tStaggerMultiplier of the hero's power (stats.gd _lays_of): times what it gives;
#   the dialog Nameplate (57449), "StunContainer": the bar's pictures and sizes, two halves that grow from the middle, a sign
#       between them, other pictures while he is staggered; its storyboard Boss_Stagger names the sound.
# From the game's texts:
#   "After fully Staggering a Boss, they are considered affected by all Crowd Control types ... for the Staggered duration"
#       (HeroDetailsEntries): so before that no control takes hold of him, and `of` gives all kinds meanwhile;
#   "When you Crowd Control an enemy or apply any Stagger to a Boss" (Affix_legendary_spiritborn_002_x1): controls fill the bar.
# HYPOTHESIS: his dwCCImmunityFlags keep no control from filling the bar: most bosses have all bits set and a stagger power as well;
#   a staggered one's bar does not fill; nothing else fills it; the time runs from his falling, the getting up comes after it.
# OURS, as no record tells: how much fills it (fight.stagger_full), what a second of a control gives (fight.stagger_second; a slow and a
#   chill by their strength), what it loses a second (fight.stagger_fades), the time where the power has none
#   (fight.stagger_seconds: 7, the records' commonest). The first three stand in the proportions of the one stagger bar the client
#   does describe, the warlock's own (Warlock_ArchDemon, SF_22 to SF_24: 100, 10 for each time he would be held, 1 a second).
extends RefCounted

const ClipPhases = preload("res://viewer/clip_phases.gd")
const Rules = preload("res://viewer/rules.gd")
const States = preload("res://viewer/states.gd")

const SLOT := "attack_stagger"       # its clips' names on the actor (ambient.gd takes those that begin with "attack")
const ONE_SHOT := "PowerPhaseOneShot"
const KINDS := 14                    # GlobalData.arCrowdControlEffects
const NAMEPLATE := 57449
const LOOK := "fx186161@0"           # global_state_actorIsStaggered. HYPOTHESIS: by its name, no record read points to it


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


## What the records say of it: {"power", "name", "anim", "seconds" (-1: not told), "steps" [{permutation, loop, at, seconds,
## effect}]}; {} for one who cannot be staggered. `c`: combat.gd; `md`: his ptMonsterData[0].
static func read(c, actor: int, md: Dictionary) -> Dictionary:
	var power := _sno(md.get("snoStaggerPower"))
	if power <= 0:
		return {}
	var settings := String(md.snoStaggerSettings.get("name", "")).to_lower() if md.get("snoStaggerSettings") is Dictionary else ""
	if settings.contains("no_stagger"):
		return {}
	var p: Dictionary = c._rec(power)
	var out := {"power": power, "name": String(md.snoStaggerPower.get("name", "")), "anim": -1, "seconds": -1.0, "steps": []}
	for b in p.get("arBuffs", []):
		if b is Dictionary and int(b.get("bInfinite", 0)) == 0 and int((b.get("tCrowdControl", {}) as Dictionary).get("dwCCFlags", 0)) != 0:
			var v = c._cast_value(String((b.get("tDuration", {}) as Dictionary).get("formula", "")), p)
			if v != null and float(v) > 0.0:
				out.seconds = float(v)
				break
	var clip: Dictionary = c.power_clip(actor, power)
	if clip.is_empty():
		return out
	out.anim = int(clip.anim)
	var goes_on := {}
	for ph in p.get("arPhases", []):
		goes_on[int(ph.get("tPhaseName", 0))] = String(ph.get("__type", "")) != ONE_SHOT
	var perms: Array = c._rec(out.anim).get("ptPermutations", [])
	var lengths := range(perms.size()).map(func(i): return c.clip_timing(out.anim, i).length)
	out.steps = _steps(c, out.anim, goes_on, lengths, ClipPhases.chain(p, perms, lengths, 0.01))
	# other clips by his life (the Harbinger's two, above and below the half)
	for d in ClipPhases.choices(p, func(text): return c._cast_value(text, p)):
		if (d[1] as Array).all(func(k): return k[0] == "health"):
			(out.get_or_add("others", []) as Array).append([d[1], _steps(c, out.anim, goes_on, lengths, ClipPhases.chain(p, perms, lengths, 0.01, Callable(), int(d[0])))])
	return out


static func _steps(c, anim: int, goes_on: Dictionary, lengths: Array, chain: Array) -> Array:
	var steps := []
	for s in chain:
		if goes_on.get(int(s.phase), false):
			if steps.any(func(x): return x.loop):
				continue      # (the first of several: "broken", left and right)
			s.loop = true
			s.seconds = lengths[int(s.permutation)]
		s["effect"] = c.clip_timing(anim, int(s.permutation)).effect
		steps.append(s)
	return steps


## The clips a scene loads for it, as combat.gd clip_slots writes them.
static func slots(m: Dictionary) -> Array:
	var g: Dictionary = m.get("stagger", {})
	if g.is_empty() or int(g.anim) <= 0:
		return []
	if (g.steps as Array).is_empty():
		return [[SLOT, String(g.name)]]
	var out := range((g.steps as Array).size()).map(func(i): return [_slot(g.steps, i), String(g.name), int(g.steps[i].permutation)])
	for k in (g.get("others", []) as Array).size():
		var steps: Array = g.others[k][1]
		out.append_array(range(steps.size()).map(func(i): return [_slot(steps, i, k + 1), String(g.name), int(steps[i].permutation)]))
	return out


static func _slot(steps: Array, n: int, other := 0) -> String:      # (combat.gd step_slot)
	return SLOT if steps.is_empty() else SLOT + ("_or%d" % other if other > 0 else "") + ("_%d" % n if n > 0 else "") + ("_loop" if steps[n].loop else "")


## The effects seen while it lasts, for state_looks.gd to read ahead.
static func looks_of(m: Dictionary) -> Array:
	var g: Dictionary = m.get("stagger", {})
	var all: Array = g.get("steps", []).duplicate()
	for o in g.get("others", []):
		all.append_array(o[1])
	return [] if g.is_empty() else [LOOK] + all.filter(func(s): return int(s.effect) > 0).map(func(s): return "clip%d" % int(s.effect))


# ---- in the fight ----

## Whether the controls laid on such a one fill his bar and do not take hold.
static func can(m: Dictionary) -> bool:
	return not (m.get("stagger", {}) as Dictionary).is_empty() and Rules.flag("fight.stagger", true)


static func is_on(a: Dictionary) -> bool:
	return a.has("staggered")


static func full() -> float:
	return maxf(1.0, Rules.num("fight.stagger_full", 100.0))


## How full the bar is, 0 to 1; while he is staggered what is left of his time.
static func part(a: Dictionary) -> float:
	if a.has("staggered"):
		return clampf(float(a.staggered.left) / maxf(0.001, float(a.staggered.whole)), 0.0, 1.0)
	return clampf(float(a.get("stagger", 0.0)) / full(), 0.0, 1.0)


## What the lines of powers and affixes may ask of him (stats.gd _is), beside states.gd of.
static func of(a: Dictionary) -> Dictionary:
	if not a.has("staggered"):
		return {}
	var out := {"cc": true, "staggered": true}
	for k in KINDS:
		out["cc%d" % k] = true
	return out


## A control of `kind` for `seconds` laid on him (`v`: how much, of a slow and a chill; `times`: the power's own
## tStaggerMultiplier). True when it staggers him.
static func control(c, a: Dictionary, m: Dictionary, kind: int, seconds: float, v: float, times := 1.0) -> bool:
	if a.has("staggered") or seconds <= 0.0 or a.get("dead", false):
		return false
	var gives := seconds * Rules.num("fight.stagger_second", 10.0) * times * (clampf(v, 0.0, 1.0) if kind in [States.SLOW, States.CHILL] else 1.0)
	a["stagger"] = minf(full(), float(a.get("stagger", 0.0)) + gives)
	print("combat: %d: %s for %.1f s gives %.1f to the stagger, %.0f of %.0f" % [int(a.get("actor", -1)), States.NAMES.get(kind, str(kind)), seconds, gives, float(a.stagger), full()])
	if float(a.stagger) < full():
		return false
	begin(c, a, m)
	return true


## The bar is full: whatever he was at is broken off, and he is out of the fight.
static func begin(c, a: Dictionary, m: Dictionary) -> void:
	var f: Dictionary = c._fight(a)
	if f.is_empty():
		return
	var g: Dictionary = m.stagger
	var whole := float(g.seconds) if float(g.seconds) > 0.0 else maxf(0.1, Rules.num("fight.stagger_seconds", 7.0))
	# when each step begins: those before the one that goes on, that one, and what comes once the time is over
	var plan := []
	var shows := [{"name": LOOK, "at": 0.0, "seconds": whole}]
	var at := 0.0
	var after := 0.0
	var ends := false
	var steps: Array = g.steps
	var other := 0
	for k in (g.get("others", []) as Array).size():
		if other == 0 and not (g.others[k][1] as Array).is_empty() and ClipPhases.holds_now(g.others[k][0], 0.0, 0.0, func(): return 1.0, float(a.get("life", 1.0)) / maxf(1e-3, float(a.get("life_max", 1.0)))):
			other = k + 1
			steps = g.others[k][1]
	for i in steps.size():
		var s: Dictionary = steps[i]
		if ends:
			at = whole + after
			after += float(s.seconds)
		plan.append([at, _slot(steps, i, other)])
		var lasts := maxf(0.0, whole - at) if s.loop else float(s.seconds)
		if int(s.effect) > 0:
			shows.append({"name": "clip%d" % int(s.effect), "at": at, "seconds": lasts})
		if s.loop:
			ends = true
		elif not ends:
			at += lasts
	if (g.steps as Array).is_empty():
		plan.append([0.0, SLOT])
	a["staggered"] = {"left": whole, "whole": whole, "t": 0.0, "plan": plan}
	a.erase("stagger")
	for k in (a.states.kinds as Dictionary).keys() if a.has("states") else []:
		if int(k) < KINDS:
			a.states.kinds.erase(k)
	f.state = "hit"      # the state of one that is not free
	f.t = whole + after
	f.blow = -1.0
	f.erase("later")
	f["steps"] = []
	f.erase("next")
	a["walk"] = false
	c.casts.show(a, shows, false)
	_play(c, a)
	print("combat: %d is staggered for %.1f s, up again after %.1f s" % [int(a.get("actor", -1)), whole, whole + after])


# The clip whose time has come; one without any stands stunned, or still.
static func _play(c, a: Dictionary) -> void:
	var s: Dictionary = a.staggered
	var player: AnimationPlayer = a.get("player")
	while not (s.plan as Array).is_empty() and float(s.t) >= float(s.plan[0][0]):
		var slot: String = s.plan.pop_front()[1]
		if player != null and player.has_animation(slot):
			player.play(slot, 0.08)
			player.seek(0.0, true)
			s["clip"] = slot
	if player != null and (not s.has("clip") or not player.is_playing()) and float(s.left) > 0.0:
		c.ambient._play(a, "stunned" if player.has_animation("stunned") else "idle")


static func tick(c, a: Dictionary, dt: float) -> void:
	if not a.has("staggered"):
		if a.has("stagger"):
			a.stagger = maxf(0.0, float(a.stagger) - Rules.num("fight.stagger_fades", 1.0) * dt)
			if float(a.stagger) <= 0.0:
				a.erase("stagger")
		return
	a.staggered.t += dt
	a.staggered.left -= dt
	_play(c, a)
	if float(a.staggered.left) <= 0.0 and (a.staggered.plan as Array).is_empty():
		a.erase("staggered")
		print("combat: %d gets over the stagger" % int(a.get("actor", -1)))


static func clear(a: Dictionary) -> void:
	a.erase("stagger")
	a.erase("staggered")


# ---- the bar ----

static var _bar = null

## The bar as the dialog Nameplate has it: {"life" (the life's width there), "wide", "high" (of one half), "box", "sign": [w, h],
## "fill", "lasts", "back", "sign_off", "sign_on" (pictures' handles), "sound"}; {} when it is not there. Read once.
static func bar(storage) -> Dictionary:
	if _bar == null:
		var n = JSON.parse_string(storage.record_json(NAMEPLATE))
		_bar = {}
		if n is Dictionary:
			var root := _named(n, "Nameplate_Boss")
			var one := _named(root, "StunContainer")
			var size := {}
			for st in n.get("ptStyles", []):
				if String(st.get("szStyleName", "")) == "BossStagger_ProgressSize":
					size = st
			if not one.is_empty():
				var story := _sno(_field(_named(one, "Storyboard_StunIntro"), "snoStoryboard"))
				var plays = JSON.parse_string(storage.record_json(story)) if story > 0 else null
				_bar = {"life": _number(_named(root, "HealthBarContainer"), "nWidth"), "wide": _number(size, "nWidth"), "high": _number(size, "nHeight"),
					"box": _number(_named(one, "StunProgress"), "nWidth"), "sign": [_number(_named(one, "StunIndicator"), "nWidth"), _number(_named(one, "StunIndicator"), "nHeight")],
					"fill": _picture(_named(one, "ProgressRight")), "lasts": _picture(_named(one, "DurationRight")), "back": _picture(_named(one, "StunContainerBacking")),
					"sign_off": _picture(_named(one, "StunIndicator")), "sign_on": _picture(_named(one, "StunIndicatorActive")), "sound": _sno(_field(plays, "snoSound"))}
	return _bar


static func _named(x, control: String) -> Dictionary:
	if x is Dictionary and String(x.get("szName", "")) == control:
		return x
	for y in (x.values() if x is Dictionary else x if x is Array else []):
		if y is Dictionary or y is Array:
			var got := _named(y, control)
			if not got.is_empty():
				return got
	return {}


# The first field of that name in a control, its style before its children.
static func _field(x, name: String):
	if x is Dictionary and x.has(name):
		return x[name]
	var within: Array = []
	if x is Dictionary:
		within = (x as Dictionary).keys().filter(func(k): return k != "arChildren").map(func(k): return x[k])
	elif x is Array:
		within = x
	for y in within:
		if y is Dictionary or y is Array:
			var got = _field(y, name)
			if got != null:
				return got
	return null


static func _number(x, name: String) -> float:
	var v = _field(x, name)
	return float(v.get("value", 0.0)) if v is Dictionary else float(v) if v is float or v is int else 0.0


static func _picture(x: Dictionary) -> int:
	var v = _field(x, "hImageHandle")
	return int(v) if v != null else 0
