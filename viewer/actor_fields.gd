# What an actor's record (ActorDefinition) says of him besides his body, his fight and his voice; read once with the rest of it
# (stats.gd _actor, by the worker) and kept among his facts.
#   ptServerData[0].fInvulnerable (2,425 actors), fDisableDamage (804), fCannotDie (3,412), fCannotBeTargetedByAI (1,916): townspeople, those
#       who tell a quest, mounts, traps, and the unseen ones that only carry a power;
#   ptBrainData[0].tAIDisperseData.arTiers[]: where those who go with him stand round him: for each kind of them (sLayer, the hash of its
#       name) flDist m off, nSlots places spread evenly over tValidWindow [from, how wide] (radians from the way he faces; unk_2392c67 is the
#       step between two, wide / (nSlots - 1) in every tier looked at); flPositioningTolerance m is near enough;
#   dwFlagsEx bit 16 (984 actors, 945 of them named "..._Proximity") and unk_d2b5e35 (510 have a number of their own: 0.5 to 1.8 on heaps of
#       bones, 3.5 to 8 on crows and bolts, 1 on everything else): what falls apart, or flies off, when somebody comes that near;
#   ptMsgTriggeredEvents of message 25 (10,156 actors): what is heard as a falling piece of him strikes the ground; each with
#       tConditions.tImpactVelocityRange [from, how much more] m/s and eMaterial (1 metal, 2 and 11 wood, 3 bone, 4 flesh, 6 and 22 stone, by their
#       sounds' names), ptPhysData[0].eMaterial his own.
# HYPOTHESIS: fDisableDamage is that no damage is taken (the traps that have it do deal theirs; so have the sailors who fight beside the hero);
#   unk_d2b5e35 is metres; the eMaterial of a sound is the falling piece's, which the record does not tell apart: the one of his own
#   kind comes first, then the one for any (0), then the first.
# OURS: a flag is the record's as he is made; the game's server lifts some as a quest or a fight goes on. So one of the monsters who
#   has a rank and strikes back, and one the running quest waits for, can be struck and dies as others do (fight.flags_ranked).
# NOT USED, and why: docs/17_actor_marker_fields.md F7.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const MSG_IMPACT := 25
const NEAR_BREAKS := 16
const GROUP_SOUND := 40

## (a: an actor's entry) -> whether the running quests wait for him (prologue.gd sets it).
static var waits := Callable()


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary and v.get("sno") != null else -1


static func _first(r: Dictionary, k: String) -> Dictionary:
	var v = r.get(k)
	return v[0] if v is Array and not (v as Array).is_empty() and v[0] is Dictionary else {}


## What is kept of a record; only what it tells.
static func of(r: Dictionary) -> Dictionary:
	var out := {}
	var s := _first(r, "ptServerData")
	for k in [["unhurt", "fInvulnerable"], ["unhurt", "fDisableDamage"], ["undying", "fCannotDie"], ["unseen", "fCannotBeTargetedByAI"]]:
		if int(s.get(k[1], 0)) != 0:
			out[k[0]] = true
	var b = _first(r, "ptBrainData").get("tAIDisperseData")
	for t in (b.get("arTiers", []) if b is Dictionary and b.get("arTiers") is Array else []):
		var w = t.get("tValidWindow") if t is Dictionary else null
		if w is Array and w.size() == 2 and int(t.get("nSlots", 0)) > 0 and float(t.get("flDist", 0.0)) > 0.0:
			(out.get_or_add("around", {}) as Dictionary)[int(t.get("sLayer", 0)) & 0xFFFFFFFF] = {"far": float(t.flDist), "places": int(t.nSlots),
				"from": float(w[0]), "wide": float(w[1]), "slack": float(t.get("flPositioningTolerance", 0.0))}
	var near := float(r.get("unk_d2b5e35", 1.0))
	if int(r.get("dwFlagsEx", 0)) & NEAR_BREAKS or (near > 0.0 and absf(near - 1.0) > 0.001):
		out["breaks_near"] = near
	var heard := []
	for m in (r.get("ptMsgTriggeredEvents", []) if r.get("ptMsgTriggeredEvents") is Array else []):
		for e in (m.get("ptTriggerEvent", []) if m is Dictionary and int(m.get("dwMsgKey", -1)) == MSG_IMPACT else []):
			if not (e is Dictionary) or String(e.get("__type", "")) != "TriggerEventSpawnObject":
				continue
			var c: Dictionary = e.get("tConditions") if e.get("tConditions") is Dictionary else {}
			var v: Array = c.get("tImpactVelocityRange") if c.get("tImpactVelocityRange") is Array and (c.tImpactVelocityRange as Array).size() == 2 else [0.0, 0.0]
			var n: Dictionary = e.get("snoname") if e.get("snoname") is Dictionary else {}
			var sound := _sno(n) if int(n.get("group", -1)) == GROUP_SOUND else -1
			if sound > 0:
				heard.append({"sound": sound, "least": float(v[0]), "most": float(v[0]) + float(v[1]) if float(v[1]) > 0.0 else INF, "material": int(c.get("eMaterial", 0))})
	if not heard.is_empty():
		out["strikes_ground"] = {"material": int(_first(r, "ptPhysData").get("eMaterial", 0)), "sounds": heard}
	return out


## The sound of a piece that struck the ground at `speed` m/s, -1 for none.
static func ground_sound(strikes: Dictionary, speed: float) -> int:
	var fit: Array = strikes.get("sounds", []).filter(func(s): return speed >= float(s.least) and speed <= float(s.most))
	for m in [int(strikes.get("material", 0)), 0]:
		for s in fit:
			if int(s.material) == m:
				return int(s.sound)
	return int(fit[0].sound) if not fit.is_empty() else -1


## Whether a blow does nothing to the actor `a` with these facts.
static func unhurt(a: Dictionary, facts: Dictionary) -> bool:
	return facts.get("unhurt", false) and Rules.flag("fight.record_flags", true) and not (facts.get("foe", false) \
		and int(facts.get("rank", 0)) > 0 and not Rules.flag("fight.flags_ranked", false)) and not _waited(a)


## Whether his last life does not go.
static func undying(a: Dictionary, facts: Dictionary) -> bool:
	return facts.get("undying", false) and Rules.flag("fight.record_flags", true) and not (facts.get("foe", false) and a.has("fight") \
		and not Rules.flag("fight.flags_ranked", false)) and not _waited(a)


## Whether nobody led by the computer picks him as the one to strike.
static func unseen(facts: Dictionary) -> bool:
	return facts.get("unseen", false) and Rules.flag("fight.record_flags", true)


# Asked again once in a second: a phase begins and ends.
static func _waited(a: Dictionary) -> bool:
	var now := Time.get_ticks_msec()
	var last: Array = a.get("waited", [-2000, false])
	if now - int(last[0]) >= 1000:
		last = [now, waits.is_valid() and bool(waits.call(a))]
		a["waited"] = last
	return last[1]
