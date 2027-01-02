# The phases of a foe's fight by what is left of its life, and its running away. combat.gd monster() reads them with read() ("phases"),
# its loop asks tick() and pick(). docs/11_behaviours.md BV3 lists who has what.
#
# What the client's records tell:
#   a power its AI names (ptMonsterData[0].arAIBehaviors, depends.gd) whose ptScriptFormulas hold shares of life. Two do:
#       EGB_Universal_HealthThresholdShield (2399813, 12 bosses): 10, 5, 0.1, 0.66, 0.66, 0.33, 7; its buff with bHasDamageShield lasts
#       SF_1 s and is worth tDamageShield.tHitpointScalar SF_3; QST_Hawe_Verge_npcF_Valtha_Boss_updateBossPhase (1091375, 2 bosses): 75 and 40;
#   PowerConditionHasHealth {flHealthPercent, bInverse, eSubject} on the jumps of a power's phases: clip_phases.gd choices, stagger.gd;
#   a quest's event 8 (a life comes within a range): quest_runner.gd and side_quests.gd hold the foe there ("life_floor").
# HYPOTHESIS: in a power named for a threshold of health or for the boss's phase, the shares are the longest falling run of those formulas no
#   field of the record asks for (the rest is its script's): 0.66, 0.33 and 75, 40. Above 1 they are hundredths.
# HYPOTHESIS: a power with the word phase or transition in its name, or P2, P3, which the actor's own name has not, is used when a new phase
#   begins (EGB_Duriel_Burrow_Phase, WeirdChimera_Transition, EGB_Urivar_P2_Start) and not before; those of one word ("RagePhase") together.
#   One of a transition, a start or a setup is used that once; any other is drawn from then on like the rest.
# OURS (fight.phases): where nothing tells the shares, as many equal parts of the life as it has such phases. At each turn the casts that
#   wait are ready at once (fight.phase_casts): what a turn without a power of its own does is the server's.
# HYPOTHESIS: "RunAway" is used where the quest's event 8 stops the fight: the Curator's quest (2188186) waits for her life at 2 per cent and
#   then for that very power. What becomes of the foe after it is the quest's. NOT DONE: Urivar's two have no clip in his set (1924245) and
#   their way is their script's.
extends RefCounted

const Depends = preload("res://viewer/depends.gd")
const MonsterCasts = preload("res://viewer/monster_casts.gd")
const MonsterWays = preload("res://viewer/monster_ways.gd")
const Rules = preload("res://viewer/rules.gd")

const KIND := "turn"      # the "cast" of a power that is only seen
const NOT_THESE := ["phased", "death", "kill", "stagger", "approach", "cleanup", "camera", "manager"]
const ONCE := ["transition", "start", "setup", "intro"]
const FLEES := "runaway"


# ---- from the records ----

static var _token: RegEx = null
static var _own_lock := Mutex.new()

## The word that says which phase a power is of ("ragephase", "p2", "transition"), "" for none.
static func token_of(name: String, actor_name: String) -> String:
	if MonsterCasts.words(name).any(func(w): return NOT_THESE.any(func(n): return String(w).begins_with(n))):
		return ""
	_own_lock.lock()
	if _token == null:
		_token = RegEx.create_from_string("(?:^|_)(P[2-9])(?=_|$)|([A-Z]?[a-z]*[Pp]hase)(?![a-z]*d)|(?i:(transition))")
	var m := _token.search(name)
	_own_lock.unlock()
	if m == null:
		return ""
	var out := m.get_string().trim_prefix("_").to_lower()
	return "" if ("_" + actor_name.to_lower() + "_").contains("_" + out + "_") else out


## The shares of life a power's formulas tell, falling; [] for none. `value`: Callable(text) -> a number or null.
static func shares_of(name: String, p: Dictionary, value: Callable) -> Array:
	var low := name.to_lower()
	if not (low.contains("health") and low.contains("threshold") or low.contains("bossphase")):
		return []
	var bare := p.duplicate()
	bare.erase("ptScriptFormulas")
	var asked := JSON.stringify(bare)
	var best := []
	var run := []
	for i in (p.get("ptScriptFormulas", []) as Array).size():
		var v = value.call("SF_%d" % i) if RegEx.create_from_string("SF_%d(?!\\d)" % i).search(asked) == null else null
		var share := 0.0 if v == null else float(v) / 100.0 if float(v) > 1.0 else float(v)
		if share <= 0.0 or share >= 1.0:
			run = []
			continue
		run = run + [share] if run.is_empty() or share < float(run[-1]) else [share]
		if run.size() > best.size():
			best = run
	return best if best.size() > 1 else []


## `out`: what monster() has read so far; its blows of a phase get "turn", its clips that are no blow join its casts. {} for one without phases:
## {"at" [shares of life], "from" (the power that tells them, "" ours), "shield" {share, seconds}, "turns" [[powers] of each], "flees" [powers]}.
static func read(c, actor: int, md: Dictionary, clips: Dictionary, out: Dictionary) -> Dictionary:
	if not Rules.flag("fight.phases", true):
		return {}
	var own := String(c.storage.sno_info(actor).get("name", ""))
	var at := []
	var from := ""
	var shield := {}
	var flees := []
	var groups := {}      # token -> [powers]
	var ai: Dictionary = MonsterCasts.named_by_ai(c.storage, md.get("arAIBehaviors", []))
	for power in ai:
		var name := String(c.storage.sno_info(int(power)).get("name", ""))
		var low := name.to_lower()
		if low.contains("threshold") or low.contains("bossphase"):
			var p: Dictionary = c._rec(int(power))
			var told := shares_of(name, p, c._cast_value.bind(p))
			var guards := {}
			if not told.is_empty():
				for b in p.get("arBuffs", []):
					if b is Dictionary and int(b.get("bHasDamageShield", 0)) != 0:
						var v = c._cast_value(String((b.get("tDamageShield", {}) as Dictionary).get("tHitpointScalar", {}).get("formula", "")), p)
						var s = c._cast_value(String((b.get("tDuration", {}) as Dictionary).get("formula", "")), p)
						if v != null and float(v) > 0.0 and s != null and float(s) > 0.0:
							guards = {"share": float(v), "seconds": float(s), "name": name}
			if told.size() > at.size():
				at = told
				from = name
				shield = guards
		if not clips.has(int(power)):
			continue
		if token_of(name, own) != "":
			(groups.get_or_add(token_of(name, own), []) as Array).append(int(power))
	for power in clips:
		if String(c.storage.sno_info(int(power)).get("name", "")).to_lower().replace("_", "").contains(FLEES):
			flees.append(int(power))
	flees.sort()
	# (the first blow stays what it strikes with, whatever its name)
	var plain: Array = (out.attacks as Array).filter(func(o): return not groups.values().any(func(g): return g.has(int(o.power))))
	if plain.is_empty() and not (out.attacks as Array).is_empty():
		groups = {}
	if at.is_empty() and groups.is_empty() and flees.is_empty():
		return {}
	# HYPOTHESIS: a transition leads into the phase the other powers of one name are of (the lacuni's, the chimera's): one turn
	var unnumbered := groups.keys().filter(func(k): return String(k).length() > 2 and not String(k).contains("final") and k != "transition")
	if groups.has("transition") and unnumbered.size() == 1:
		(groups[unnumbered[0]] as Array).append_array(groups.transition)
		groups.erase("transition")
	var keys := groups.keys()
	var late := func(k: String) -> int: return 9 if k.contains("final") else int(k.substr(1)) if k.length() == 2 else 5
	keys.sort_custom(func(a, b): return late.call(a) < late.call(b) if late.call(a) != late.call(b) else a < b)
	if at.is_empty():
		for i in keys.size():
			at.append(float(keys.size() - i) / float(keys.size() + 1))
	var turns := []
	for k in keys:
		var g: Array = groups[k]
		g.sort_custom(func(a, b): return int(_once(c, a)) > int(_once(c, b)) if _once(c, a) != _once(c, b) else a < b)
		turns.append(g)
	for g in turns + [flees]:
		for power in g:
			var blow := false
			for o in (out.attacks as Array) + (out.casts as Array):
				if int(o.power) == int(power):
					blow = true
					o["turn"] = true
					o["once"] = _once(c, power) or g == flees
			if not blow:
				(out.casts as Array).append(_seen(c, int(power), int(clips[power]), (out.casts as Array).size()))
	return {"at": at, "from": from, "shield": shield, "turns": turns, "flees": flees}


static func _once(c, power: int) -> bool:
	return MonsterCasts.words(String(c.storage.sno_info(power).get("name", ""))).any(func(w): return w in ONCE)


# A power that is no blow and no cast known: its clip with what it shows.
static func _seen(c, power: int, anim: int, nth: int) -> Dictionary:
	var p: Dictionary = c._rec(power)
	var t: Dictionary = c.phased_timing(p, anim)
	var steps: Array = t.get("steps", [])
	return {"cast": KIND, "turn": true, "once": true, "share": 0.0, "seconds": 0.0, "all": false, "lays": [], "radius": 0.0, "cooldown": 0.0, "steps": steps,
		"shows": MonsterCasts.shows_of(p, steps if not steps.is_empty() else [{"at": 0.0, "seconds": t.length, "effect": t.effect}], float(t.length)),
		"power": power, "name": String(c.storage.sno_info(power).get("name", "")), "set": "", "slot": MonsterCasts.SLOT + str(nth), "scalar": 0.0, "reach": INF, "anim": anim,
		"hit_at": t.hit_at, "recover": t.recover, "clip_length": t.length, "damage_type": int(p.get("eDamageType", 0)), "controls": {}, "keeps": MonsterWays.keeps_of(p),
		"firm": int(p.get("bCannotBeInterruptedDuring", 0)) != 0}


## Below which share of its life a foe's powers called "enraged" and "enrage" are used: the last its records tell, else ours.
static func enraged_below(m: Dictionary) -> float:
	var g: Dictionary = m.get("phases", {})
	return float(g.at[-1]) if String(g.get("from", "")) != "" else Rules.num("fight.enraged_below", 0.5)


# ---- in the fight ----

## Whether a power of a phase may be drawn: its phase has begun and it is not one of the turn alone.
static func may(a: Dictionary, o: Dictionary) -> bool:
	return not o.get("turn", false) or not o.get("once", false) and (a.get("phases_had", {}) as Dictionary).has(int(o.power))


## A turn that has come: what belongs to it waits in the fight's "turning".
static func tick(c, a: Dictionary, m: Dictionary, f: Dictionary, dt: float) -> void:
	var g: Dictionary = m.get("phases", {})
	if g.is_empty() or a.get("dead", false) or a.has("staggered"):
		return
	var whole: float = c.ambient.life_of(a)
	if whole <= 0.0:
		return
	var life := float(a.get("life", whole))
	if life >= whole and a.has("phase"):      # OURS: healed wholly (it went home), it begins anew
		a.erase("phase")
		a.erase("phases_had")
	if f.has("turning"):
		f.turning_left = float(f.get("turning_left", 0.0)) - dt
		if (f.turning as Array).is_empty() or float(f.turning_left) <= 0.0:      # (one that never comes near enough)
			f.erase("turning")
		return
	# (the quest takes the floor away the moment it is reached: it is remembered)
	if float(a.get("life_floor", 0.0)) > 0.0:
		f["floor"] = float(a.life_floor)
	if f.has("floor") and life <= float(f.floor) + 0.01:
		f.erase("floor")
		if int(a.get("fled", 0)) < (g.flees as Array).size():
			a["fled"] = int(a.get("fled", 0)) + 1
			_begin(f, [g.flees[int(a.fled) - 1]])
			print("combat: %d runs away at %.0f of its %.0f life" % [int(a.get("actor", -1)), life, whole])
			return
	var nth := int(a.get("phase", 0))
	if nth >= (g.at as Array).size() or life > float(g.at[nth]) * whole:
		return
	a["phase"] = nth + 1
	print("combat: %d: phase %d, at %.0f of its %.0f life (%.2f%s)" % [int(a.get("actor", -1)), nth + 2, life, whole, float(g.at[nth]), "" if g.from != "" else ", OURS"])
	if not (g.shield as Dictionary).is_empty():
		MonsterCasts._give(a, "shield", {"left": float(g.shield.seconds), "life": float(g.shield.share) * Rules.num("fight.cast_shield_scale", 1.0) * whole})
		print("combat: %d shields itself with %s, %.1f" % [int(a.get("actor", -1)), g.shield.name, float(a.boons.shield.life)])
	if not (g.turns as Array).is_empty():      # OURS: more turns than powers: the last again
		var now: Array = g.turns[mini(nth, (g.turns as Array).size() - 1)]
		for p in now:
			(a.get_or_add("phases_had", {}) as Dictionary)[int(p)] = true
		_begin(f, now.duplicate())
	if Rules.flag("fight.phase_casts", true) and f.has("cool"):
		for k in m.casts:
			f.cool[int(k.power)] = 0.0


static func _begin(f: Dictionary, powers: Array) -> void:
	f["turning"] = powers
	f["turning_left"] = Rules.num("fight.phase_wait", 12.0)
	f.erase("next")


## The power of the turn it is at, {} for none. One whose clip the scene has not loaded is passed over.
static func pick(c, a: Dictionary, m: Dictionary, f: Dictionary) -> Dictionary:
	while f.has("turning") and not (f.turning as Array).is_empty():
		for o in (m.attacks as Array) + (m.casts as Array):
			if int(o.power) == int(f.turning[0]) and a.get("player") != null and (a.player as AnimationPlayer).has_animation(c.step_slot(String(o.slot), o.get("steps", []), 0)):
				return o
		f.turning.pop_front()
	return {}


## It has begun `atk`.
static func begun(f: Dictionary, atk: Dictionary) -> void:
	if f.has("turning") and not (f.turning as Array).is_empty() and int(f.turning[0]) == int(atk.get("power", -1)):
		f.turning.pop_front()
