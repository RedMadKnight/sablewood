# What the affixes of a dungeon bring about while the hero is in it: gouts of flame, shades and a monolith that go after him, portals that
# pour out foes, a storm with a dome to hide under, hordes, one that stalks him, and what a slain monster leaves (a pulse, a blister, rage).
# docs/11_dungeons.md "Dungeon affixes". Owned by dungeon_keys.gd; it only calls combat.gd and its helpers.
#
# From the records:
#   base/DependencyTable.dat: affix -> its small quest (group 31) or its powers; the quest -> powers and actors; an actor -> its AI ->
#       states -> powers; a power -> the spawner's monsters (group 15 -> actors), its effect groups;
#   QuestDefinition (the event): arQuestPhases. A timer that leads on (eEventType 14, flTime: 10 s volcanoes, 24 s shades, 30 s portals) is
#       the wait; a repeated one (13, flTimeInterval: 10 s hordes, 20 s the stalker, 0.5 s what is always there); the word "...Spawned"
#       that leads to another phase: one at a time, and once for all when that phase ends the event;
#   PowerDefinition: payloads (share of a blow, kind, what they lay), buffs, formulas, tAutoChannelledDuration (monster_traits.gd _does);
#   ActorDefinition.ptMonsterData: nSummonMaxConcurrent, the archetype's speeds in its MonsterFamily (combat.gd monster);
#   the description: "Killing a monster has a chance to..." or plain "Killing a monster..." (dungeon_affixes.gd of_text "on_kill").
# HYPOTHESIS (scripts are not read):
#   the formulas 2, 169, 30*30, near, far of a power "..._Teleport": farther than 30 m it comes again, near to far m from him;
#   a power's first lasting buff that does no harm is the warning before the blow (1.35 s the volcano's, 1 s the shade's);
#   the first bare number from 2 to 12 among the formulas, not that of the delay, is how wide the place is (monolith 4, shade 3, storm's
#       dome 3.5, pulse 2, blister 8 after 7.5 s);
#   a harmful buff with damage over time beside a "persistent" effect is a field that stays so long (the shade's: 25 s, 2 % a second, dazed);
#   the first finite formula of a storm's watcher, 25, is the time between two storms; an avenger's first and third: 10 % a slain one, ten at most.
# OURS (rules.gd "dungeons.event_*"): the chance where the text says only "a chance", widths and delays no formula tells, how many a horde
#   has, how long a portal stays. Those a horde or portal sends leave nothing (as called ones, fight.cast_summons_give).
# NOT DONE: what the record does not let be told apart is left out with its name in the log (why): totems (their buffs are in a script),
#   trials, races against time, cultists lured, knowledge hoarded, seasonal rifts and bosses' own.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const Reach = preload("res://viewer/reach.gd")
const Depends = preload("res://viewer/depends.gd")
const Traits = preload("res://viewer/monster_traits.gd")
const MonsterCasts = preload("res://viewer/monster_casts.gd")
const Affixes = preload("res://viewer/dungeon_affixes.gd")

const ACTOR := 1
const AI := 3
const STATE := 4
const SPAWNER := 15
const POWER := 29
const QUEST := 31
const TIMER := 14
const EACH := 13
const SAID := 36
const PROXY := "Generic_Proxy"
const STARTS := 2                  # QuestPhase.dwFlags: the event begins with it
const ENDS := 4                    # it ends with it

static var _links := {}            # group -> {sno -> [[group, sno], ...]}
static var _lock := Mutex.new()

var list := []                     # what is in force: read(), each with its state
var combat = null
var rng := RandomNumberGenerator.new()
var told := {}                     # name -> how often it came, for the log and the checks
var _stand: Node3D = null          # a stand-in that monster_casts.gd _spot asks for a place


# ---- reading (the worker) ------------------------------------------------------------------------

static func _need(st) -> void:
	_lock.lock()
	if _links.is_empty():
		_links = table(st.read(Depends.TABLE))
	_lock.unlock()


# u32 N; N x {i32 group, i32 sno, u32 count, u32 first}; u32 M; M x {i32 group, i32 sno}
static func table(b: PackedByteArray) -> Dictionary:
	var wanted := {QUEST: [POWER, ACTOR], ACTOR: [AI], AI: [STATE, POWER], STATE: [POWER], POWER: [POWER, SPAWNER, ACTOR], SPAWNER: [ACTOR]}
	var out := {}
	for g in wanted:
		out[g] = {}
	if b.size() < 8:
		return out
	var n := int(b.decode_u32(0))
	var refs := 4 + n * 16 + 4
	if refs > b.size():
		return out
	var rows := b.slice(4, 4 + n * 16).to_int32_array()
	for k in n:
		var group := rows[k * 4]
		if not wanted.has(group):
			continue
		var got := []
		for j in rows[k * 4 + 2]:
			var at := refs + (rows[k * 4 + 3] + j) * 8
			if at + 8 <= b.size() and b.decode_s32(at) in wanted[group]:
				got.append([b.decode_s32(at), b.decode_s32(at + 4)])
		if not got.is_empty():
			out[group][rows[k * 4 + 1]] = got
	return out


static func _to(group: int, sno: int, wanted: int) -> Array:
	return ((_links.get(group, {}) as Dictionary).get(sno, []) as Array).filter(func(l): return l[0] == wanted).map(func(l): return l[1])


static func _name(st, sno: int) -> String:
	return String(st.sno_info(sno).get("name", ""))


## What the affixes `ids` bring about: [{id, name, form, when, wait, each, once, chance, power: _does, actor, ...}]; those that cannot be
## run have the form "" and "why". `fight`: a combat.gd.
static func read(fight, d: Dictionary, ids: Array) -> Array:
	_need(fight.storage)
	var out := []
	for id in ids:
		var a: Dictionary = (d.affixes as Dictionary).get(str(int(id)), {})
		var kill: Array = (a.get("does", []) as Array).filter(func(e): return e.what == "on_kill")
		if not kill.is_empty():
			out.append(_of_kill(fight, a, float(kill[0].v)).merged({"id": int(id)}))
			continue
		for q in a.get("events", []):
			out.append(of_event(fight, int(q), d).merged({"id": int(id)}))
	return out


static func _of_kill(fight, a: Dictionary, chance: float) -> Dictionary:
	var out := {"name": String(a.name), "form": "", "when": "kill", "chance": chance, "why": "its powers do nothing that is read"}
	var powers := _down((a.get("powers", []) as Array).map(func(p): return int(p)))
	for p in powers:
		var does := _does(fight, p)
		if not (does.blows as Array).is_empty():
			for o in powers:      # what swells there meanwhile: an actor with a mind
				for one in _to(POWER, o, ACTOR):
					if not _to(ACTOR, one, AI).is_empty():
						out["actor"] = one
			return out.merged({"form": "strike", "power": does}, true)
	for p in powers:
		var rec: Dictionary = fight._rec(p)
		var heaps: Array = (rec.get("arBuffs", []) as Array).filter(func(b): return int(_number(fight, rec, b, "tMaxStackCount")) > 1)
		var share := _formula(fight, rec, 0)
		if not heaps.is_empty() and share > 0.0 and share < 1.0:
			return out.merged({"form": "rage", "power": _does(fight, p), "share": share, "most": int(_number(fight, rec, heaps[0], "tMaxStackCount"))}, true)
	return out


# The powers and, two steps on, those they depend on.
static func _down(powers: Array) -> Array:
	var out := powers.duplicate()
	for step in 2:
		for p in out.duplicate():
			for o in _to(POWER, p, POWER):
				if not o in out:
					out.append(o)
	return out


## What an event is, by its small quest's record.
static func of_event(fight, quest: int, d := {}) -> Dictionary:
	_need(fight.storage)
	var st = fight.storage
	var out := {"name": _name(st, quest), "quest": quest, "form": "", "when": "fight"}
	out.merge(_times(fight._rec(quest)))
	if out.why != "":
		return out
	var powers := _to(QUEST, quest, POWER)
	var actors := _to(QUEST, quest, ACTOR).filter(func(a): return _name(st, a) != PROXY)
	for p in powers:      # where it comes, and from how far it comes anew
		var rec: Dictionary = fight._rec(p)
		if _name(st, p).ends_with("_Teleport") and (rec.get("ptScriptFormulas", []) as Array).size() >= 5:
			out["gone"] = sqrt(maxf(0.0, _formula(fight, rec, 2)))
			out["ring"] = [_formula(fight, rec, 3), _formula(fight, rec, 4)]
	# a dome: a power that hurts and has one
	for p in powers:
		for a in _to(POWER, p, ACTOR):
			if "dome" in _name(st, a).to_lower():
				var does := _does(fight, p)
				if not (does.blows as Array).is_empty():
					var watch := powers.filter(func(o): return o != p and "monitor" in _name(st, o).to_lower())
					var every := _formula(fight, fight._rec(watch[0]), 0) if not watch.is_empty() else 0.0
					return out.merged({"form": "storm", "power": does, "wait": every if every > 0.0 else Rules.num("dungeons.event_wait", 20.0),
						"actor": int(actors[0]) if not actors.is_empty() else -1, "barrier": _effect(st, p, "barrier"), "count": _effect(st, p, "countdown")}, true)
	# a portal: a power with spawners
	for p in powers:
		var whom := []
		for e in _to(POWER, p, SPAWNER):
			whom.append_array(_to(SPAWNER, e, ACTOR))
		whom = _foes(fight, whom)
		if not whom.is_empty() and not actors.is_empty() and float(out.wait) > 0.0:
			var md = fight._rec(int(actors[0])).get("ptMonsterData")
			return out.merged({"form": "portal", "actor": int(actors[0]), "whom": whom,
				"most": maxi(1, int(md[0].get("nSummonMaxConcurrent", 1))) if md is Array and not md.is_empty() else 1}, true)
	# what goes after him and hurts when it is near
	for a in actors:
		var minds := []      # the powers its AI leads to
		for b in _to(ACTOR, a, AI):
			minds.append_array(_to(AI, b, POWER))
			for s in _to(AI, b, STATE):
				minds.append_array(_to(STATE, s, POWER))
		for p in minds:
			var does := _does(fight, p)
			if not (does.blows as Array).is_empty() and (float(out.wait) > 0.0 or bool(out.always)):
				return out.merged({"form": "follows", "power": does, "actor": a, "speed": _speed(fight, a)}, true)
	# a blow where he stands
	for p in powers:
		var does := _does(fight, p)
		if not (does.blows as Array).is_empty() and float(out.wait) > 0.0 and actors.is_empty():
			return out.merged({"form": "strike", "power": does}, true)
	# foes, again and again or once
	var foes := _foes(fight, actors)
	if float(out.each) >= 1.0 and not foes.is_empty() and foes.size() * 2 >= actors.size():
		var life := 0.0      # a power of theirs that an affix of its own gives to all: its words say what it is
		for id in d.get("affixes", {}):
			var a: Dictionary = d.affixes[id]
			if (a.get("powers", []) as Array).any(func(p): return int(p) in powers):
				for e in a.does:
					if e.what == "life":
						life = float(e.v)
		return out.merged({"form": "once" if out.once else "horde", "whom": foes, "life": life}, true)
	out.why = "nothing of it can be told from its records"
	return out


# {wait, each, always, once, why} of the event's phases.
static func _times(rec: Dictionary) -> Dictionary:
	var out := {"wait": 0.0, "each": 0.0, "always": false, "once": false, "again": false, "why": ""}
	var ends := {}
	for ph in rec.get("arQuestPhases", []):
		if int(ph.get("dwFlags", 0)) & ENDS:
			ends[int(ph.get("dwUID", 0))] = true
	var linked := 0.0
	var loose := 0.0
	var all := []
	for ph in rec.get("arQuestPhases", []):
		for cs in ph.get("arCallbackSets", []):
			var on: Array = (cs.get("ptLink", []) as Array).map(func(l): return int(l.get("dwDestinationPhaseUID", 0)))
			for cb in cs.get("arCallbacks", []):
				if int(cb.get("nNeeded", 1)) > 1:
					out.why = "it has something to be counted"
				var said: Dictionary = cb.get("tScriptMessageMap", {})
				var of := {}
				for f in said.get("arEventFilters", []):
					for m in f.get("pMessageFilter", []):
						of.merge(m)
				if int(ph.get("dwFlags", 0)) & STARTS and of.has("snoLevelArea") and Affixes._sno(of.snoLevelArea) > 0:
					out.why = "it belongs to one place"
				match int(said.get("eEventType", -1)):
					TIMER:
						var t := float(of.get("flTime", 0.0))
						if not on.is_empty() and linked <= 0.0:
							linked = t
						elif on.is_empty() and loose <= 0.0:
							loose = t
					EACH:
						all.append(float(of.get("flTimeInterval", 0.0)))
					SAID:
						if String(of.get("szString", "")).ends_with("Spawned") and not on.is_empty():
							out.once = true
							out.again = not on.any(func(o): return ends.has(o))
	out.wait = linked if linked > 0.0 else loose
	var slow := all.filter(func(t): return t >= 1.0)
	if slow.size() > 1:
		out.why = "several things in turns"
	elif slow.size() == 1:
		out.each = slow[0]
	out.always = slow.is_empty() and not all.is_empty()
	return out


static func _foes(fight, actors: Array) -> Array:
	return actors.filter(func(a): return not (fight.monster(int(a)).get("attacks", []) as Array).is_empty())


# Its family's archetype, as combat.gd monster() reads a foe's.
static func _speed(fight, actor: int) -> float:
	var md = fight._rec(actor).get("ptMonsterData")
	if md is Array and not md.is_empty():
		for a in fight._rec(Affixes._sno(md[0].get("snoMonsterFamily"))).get("arArchetypes", []):
			if a is Dictionary and int(a.get("szArchetypeName", -1)) == int(md[0].get("szArchetype", -2)):
				for k in ["flSpeedRunning", "flSpeedWalking"]:
					if float(a.get(k, 0.0)) > 0.0:
						return float(a[k])
	return 0.0


static func _formula(fight, rec: Dictionary, n: int) -> float:
	var v = fight._cast_value("SF_%d" % n, rec) if n < (rec.get("ptScriptFormulas", []) as Array).size() else null
	return float(v) if v != null else 0.0


static func _number(fight, rec: Dictionary, of: Dictionary, key: String) -> float:
	var v = fight._cast_value(String((of.get(key, {}) as Dictionary).get("formula", "")), rec) if of.get(key) is Dictionary else null
	return float(v) if v != null else 0.0


static func _effect(st, power: int, word: String) -> int:
	for g in Depends.effects_of(st, power):
		if word in _name(st, int(g)).to_lower():
			return int(g)
	return 0


## What a power does, as one of a champion's (monster_traits.gd _does), and besides: "delay", "wide", "field".
static func _does(fight, power: int) -> Dictionary:
	var rec: Dictionary = fight._rec(power)
	var d: Dictionary = Traits._does(fight, power, true)
	d["dies"] = false
	var warns := 0.0
	var stays := 0.0
	for b in rec.get("arBuffs", []):
		var seconds := _number(fight, rec, b, "tDuration")
		if int(b.get("bHarmful", 0)) == 0:
			if warns <= 0.0 and int(b.get("bInfinite", 0)) == 0 and seconds >= 0.5:
				warns = seconds
		elif int(b.get("bDealsDOT", 0)) != 0:
			stays = seconds
	d["delay"] = maxf(warns, _number(fight, rec, rec, "tAutoChannelledDuration"))
	var bursts := 0
	for word in ["explosion", "burst", "aoe"]:      # (what the place shows, before what shows on him who is hit)
		if bursts <= 0:
			bursts = _effect(fight.storage, power, word)
	if bursts > 0:
		d.looks["hit"] = bursts
	if int(d.looks.warn) <= 0:
		d.looks["warn"] = int(d.looks.cast)
	if float(d.wide) <= 0.0:
		for f in rec.get("ptScriptFormulas", []):
			var t := String((f.get("tFormula", {}) as Dictionary).get("formula", "")) if f is Dictionary and f.get("tFormula") is Dictionary else ""
			if t.is_valid_float() and t.to_float() >= 2.0 and t.to_float() <= 12.0 and t.to_float() != float(d.delay):
				d["wide"] = t.to_float()
				break
	var lasting := _effect(fight.storage, power, "persistent")
	if lasting > 0 and stays > 0.0:
		d["field"] = {"fx": lasting, "seconds": stays, "lays": d.lays}
		d["lays"] = []
	return d


# ---- in the dungeon --------------------------------------------------------------------------------

## These are in force from now on; [] none.
func put(p_list: Array) -> void:
	for e in list:
		_end(e)
	list = []
	told = {}
	for e in p_list:
		if e.form == "":
			print("dungeon events: %s is not carried out: %s" % [e.name, e.why])
			continue
		list.append(e.merged({"left": _wait(e), "out": [], "thing": {}, "over": {}}, true))
		print("dungeon events: %s: %s%s" % [e.name, e.form, ", each %.1f s" % _wait(e) if e.when != "kill" else ""])


static func _wait(e: Dictionary) -> float:
	return float(e.get("each", 0.0)) if float(e.get("each", 0.0)) >= 1.0 else float(e.get("wait", 0.0))


## The fight of the scene in play; null: none.
func take(c) -> void:
	if is_same(c, combat):
		return
	for e in list:
		_end(e)
	if combat != null and combat.killed.is_connected(fell):
		combat.killed.disconnect(fell)
	combat = c
	if c != null:
		c.killed.connect(fell)


## Each frame.
func tick(dt: float) -> void:
	var c = combat
	if c == null or list.is_empty() or not Rules.flag("dungeons.events", true) or not is_instance_valid(c.ambient) or not is_instance_valid(c.hero):
		return
	var fights: bool = c.fighting()
	var up: bool = float(c.hero.life) > 0.0
	for e in list:
		_fields(c, e, dt)
		match String(e.form):
			"strike":
				if e.when != "kill" and up and _due(e, dt, fights):
					_strike(c, e, (c.hero as Node3D).position, {})
			"follows":
				_follows(c, e, dt, fights, up)
			"portal":
				_portal(c, e, dt, fights and up)
			"storm":
				_storm(c, e, dt, fights, up)
			"horde":
				_grown(e)
				if up and _due(e, dt, true):
					_send(c, e, mini(Rules.whole("dungeons.event_horde", 3), Rules.whole("dungeons.event_horde_most", 6) - _alive(e)), _round(c, e), true)
			"once":
				if e.again and e.get("came", false) and _alive(e) == 0 and not e.get("asked", false):
					e["came"] = false
				if up and not e.get("came", false) and _due(e, dt, true) and rng.randf() < Rules.num("dungeons.event_stalks", 0.1):
					e["came"] = _send(c, e, 1, _round(c, e), false)
			"rage":
				for w in (e.out as Array).duplicate():
					w.left -= dt
					if float(w.left) <= 0.0:
						e.out.erase(w)
						_rage(c, e, w.at)


# Whether its wait is over; it waits on only while `goes`.
func _due(e: Dictionary, dt: float, goes: bool) -> bool:
	if not goes:
		return false
	e.left = float(e.left) - dt
	if float(e.left) > 0.0:
		return false
	e.left = maxf(_wait(e), 0.1)
	return true


func _count(e: Dictionary) -> void:
	told[e.name] = int(told.get(e.name, 0)) + 1


# A place he could stand on, near to far m from him.
func _round(c, e: Dictionary) -> Vector3:
	var here: Vector3 = (c.hero as Node3D).position
	var ring: Array = e.get("ring", [Rules.num("dungeons.event_near", 8.0), Rules.num("dungeons.event_far", 12.0)])
	for i in 6:
		var to := here + Vector3(lerpf(float(ring[0]), float(ring[1]), rng.randf()), 0, 0).rotated(Vector3(0, 0, 1), rng.randf() * TAU)
		var f: Vector3 = c.summons._floor(c, to, here)
		if f.distance_to(here) >= 1.0 and absf(f.z - here.z) < 3.0:
			return f
	return here


# A thing of an event that is seen: it hangs in the list monster_traits.gd shows and ends.
func _thing(c, at: Vector3, actor: int, fx: Array, wide := 1.0) -> Dictionary:
	var node := Node3D.new()
	(c.hero as Node3D).get_parent().add_child(node)
	node.position = at
	var shows := {}
	for id in fx:
		if int(id) > 0:
			shows["fx%d" % int(id)] = {"left": INF, "clip": false}
	var w := {"a": {"actor": actor, "node": node, "radius": 0.0}, "actor": actor, "d": {"looks": {"hit": 0}, "blows": [], "lays": []}, "at": at, "left": INF, "node": node,
		"on": {"shows": shows}, "stays": 0.0, "wide": wide}
	c.traits.out.append(w)
	return w


static func _gone(c, w: Dictionary) -> void:
	if w.is_empty():
		return
	if c != null:
		c.traits.out = c.traits.out.filter(func(o): return not is_same(o, w))
	if is_instance_valid(w.get("node")):
		(w.node as Node).queue_free()


static func _wide(d: Dictionary) -> float:
	return float(d.wide) if float(d.wide) > 0.0 else Rules.num("dungeons.event_wide", 2.5)


static func _delay(d: Dictionary) -> float:
	return float(d.delay) if float(d.delay) > 0.0 else Rules.num("dungeons.event_delay", 1.5)


# It strikes at `at` after its warning; what stays there afterwards begins then.
func _strike(c, e: Dictionary, at: Vector3, a: Dictionary) -> void:
	var d: Dictionary = e.power
	var w := _thing(c, at, int(a.get("actor", -1)), [], _wide(d))
	if int(d.looks.warn) > 0:
		w.on["shows"] = {"fx%d@0" % int(d.looks.warn): {"left": INF, "clip": false}}
	w.d = d
	w.left = _delay(d)
	w.stays = Rules.num("fight.trait_seen", 1.5)
	if e.when == "kill" and int(e.get("actor", -1)) > 0:
		var body := _thing(c, at, int(e.actor), [e.actor])
		body.left = _delay(d)
		_body(c, int(e.actor), body.node)
	if d.has("field"):
		(e.out as Array).append({"field": d.field, "at": at, "after": _delay(d), "left": float(d.field.seconds), "beat": 0.0, "thing": {}})
	_count(e)


# What lies there harms him while he stands in it.
func _fields(c, e: Dictionary, dt: float) -> void:
	for f in (e.out as Array).filter(func(o): return o.has("field")):
		if float(f.after) > 0.0:
			f.after -= dt
			continue
		if f.thing.is_empty():
			f.thing = _thing(c, f.at, -1, [f.field.fx], _wide(e.power))
		f.left -= dt
		f.beat -= dt
		if float(f.left) <= 0.0 or not is_instance_valid(f.thing.node):
			_gone(c, f.thing)
			e.out.erase(f)
		elif float(f.beat) <= 0.0 and float(c.hero.life) > 0.0 and _within(c, f.at, _wide(e.power)):
			f.beat = 1.0
			var lays: Array = (f.field.lays as Array).map(func(l): return (l as Dictionary).merged({"seconds": 1.1}, true))
			c._blow(f.thing.a, {"cast": "curse", "power": e.power.power, "name": e.power.name, "reach": INF, "scalar": 0.0, "damage_type": 0, "lays": lays})


static func _within(c, at: Vector3, wide: float) -> bool:
	var his: float = float(c.hero.get("radius")) if "radius" in c.hero else 0.0
	return Reach.apart((c.hero as Node3D).position, at) - his <= wide


# It comes, goes after him and strikes when he is near. One with a wait is gone with its blow, the other goes on.
func _follows(c, e: Dictionary, dt: float, fights: bool, up: bool) -> void:
	var w: Dictionary = e.thing
	var waits := float(e.wait) > 0.0
	if w.is_empty() or not is_instance_valid(w.node):
		e.thing = {}
		if up and (not waits or _due(e, dt, fights)):
			w = _thing(c, _round(c, e), int(e.actor), [e.actor])
			e.thing = w
			e["busy"] = 0.0
			e["struck"] = false
			_body(c, int(e.actor), w.node)
			_count(e)
		return
	var node: Node3D = w.node
	var to: Vector3 = (c.hero as Node3D).position
	e.busy = float(e.busy) - dt
	if float(e.busy) > 0.0:
		return
	if not up or waits and (e.struck or node.position.distance_to(to) > float(e.get("gone", 30.0))):
		_gone(c, w)
		e.thing = {}
		return
	if node.position.distance_to(to) > float(e.get("gone", 30.0)):
		node.position = _round(c, e)
		return
	if _within(c, node.position, _wide(e.power) * (0.5 if waits else 1.0)):      # (a shade bursts on contact: half its width, OURS)
		_strike(c, e, node.position, w.a)
		e.busy = _delay(e.power)
		e.struck = true
		return
	var step: float = (float(e.speed) if float(e.speed) > 0.0 else Rules.num("dungeons.event_speed", 3.0)) * dt
	var next := node.position.move_toward(to, step)
	node.position = next
	if Vector2(to.x - next.x, to.y - next.y).length() > 0.1:
		node.rotation.z = atan2(to.y - next.y, to.x - next.x)


# The model of the actor, where it has one, under `node`.
func _body(c, actor: int, node: Node3D) -> void:
	if not c.casts.place.is_valid():
		return
	c.casts.place.call([{"actor": actor, "position": Vector3.ZERO, "rotation": Quaternion.IDENTITY, "under": node}], func(placed):
		for p in placed if is_instance_valid(c.ambient) else []:
			for o in c.ambient.actors.filter(func(x): return is_same(x.get("node"), p.node)):
				o["held"] = true)      # no foe to fight: nobody strikes it, it goes where its event has it go


func _portal(c, e: Dictionary, dt: float, goes: bool) -> void:
	var w: Dictionary = e.thing
	if w.is_empty() or not is_instance_valid(w.node):
		e.thing = {}
		if _due(e, dt, goes):
			w = _thing(c, _round(c, e), int(e.actor), [e.actor])
			_body(c, int(e.actor), w.node)
			e.thing = w
			e["stays"] = Rules.num("dungeons.event_portal", 20.0)
			e["next"] = Rules.num("dungeons.event_delay", 1.5)
			_count(e)
		return
	e.stays = float(e.stays) - dt
	e.next = float(e.next) - dt
	if float(e.stays) <= 0.0:
		_gone(c, w)
		e.thing = {}
	elif float(e.next) <= 0.0:
		e.next = Rules.num("dungeons.event_pours", 3.0)
		if _alive(e) < int(e.most):
			_send(c, e, 1, (w.node as Node3D).position, true)


func _storm(c, e: Dictionary, dt: float, fights: bool, up: bool) -> void:
	var w: Dictionary = e.thing
	if w.is_empty() or not is_instance_valid(w.node):
		_gone(c, e.over)
		e.over = {}
		e.thing = {}
		if up and _due(e, dt, fights):
			w = _thing(c, _round(c, {"ring": [_wide(e.power) * 1.5, _wide(e.power) * 2.5]}), int(e.actor), [e.actor, e.barrier], _wide(e.power))
			e.thing = w
			e.over = _thing(c, (c.hero as Node3D).position, -1, [e.count])
			e["stays"] = _delay(e.power)
			_count(e)
		return
	e.stays = float(e.stays) - dt
	if is_instance_valid(e.over.node):
		(e.over.node as Node3D).position = (c.hero as Node3D).position
	if float(e.stays) > 0.0 and up:
		return
	if up and not _within(c, (w.node as Node3D).position, _wide(e.power)):      # he did not reach the dome
		var hit := _thing(c, (c.hero as Node3D).position, int(e.actor), [], 1.0)
		hit.d = e.power
		hit.left = 0.0
		hit.stays = Rules.num("fight.trait_seen", 1.5)
	elif up:
		print("dungeon events: the dome kept the hero from %s" % e.name)
	_gone(c, w)
	_gone(c, e.over)
	e.over = {}
	e.thing = {}


# So many of those it has come at `at`. Whether they were asked for (the worker may be busy). `called`: they leave nothing, and go for him at once.
func _send(c, e: Dictionary, n: int, at: Vector3, called: bool) -> bool:
	if n <= 0 or not c.casts.place.is_valid():
		return false
	if _stand == null or not is_instance_valid(_stand):
		_stand = Node3D.new()
		(c.hero as Node3D).get_parent().add_child(_stand)
	_stand.position = at
	var items := []
	for i in n:
		items.append({"actor": int(e.whom[rng.randi() % (e.whom as Array).size()]), "position": c.casts._spot(c, {"node": _stand, "radius": 0.3}) if i > 0 else at,
			"rotation": Quaternion.IDENTITY, "enter": "called"})
	e["asked"] = true
	var went = c.casts.place.call(items, func(placed):
		e["asked"] = false
		for p in placed if is_instance_valid(c.ambient) else []:
			for o in c.ambient.actors.filter(func(x): return is_same(x.get("node"), p.node)):
				if called:
					o["summoned_by"] = -1
					o["rank"] = 0
				(e.out as Array).append({"a": o}))
	if went is bool and not went:
		e["asked"] = false
		e.left = minf(float(e.left), 1.0)      # (asked again)
		return false
	print("dungeon events: %s sends %d" % [e.name, n])
	if e.form != "portal":
		_count(e)
	return true


func _alive(e: Dictionary) -> int:
	e.out = (e.out as Array).filter(func(o): return not o.has("a") or is_instance_valid(o.a.get("node")) and not o.a.get("dead", false))
	return (e.out as Array).filter(func(o): return o.has("a")).size()


# "...and additionally gain 30% extra life": once the fight knows what they have.
func _grown(e: Dictionary) -> void:
	if float(e.get("life", 0.0)) <= 0.0:
		return
	for o in e.out:
		if o.has("a") and not o.has("grown") and float(o.a.get("life_max", 0.0)) > 0.0:
			o["grown"] = true
			o.a.life_max = float(o.a.life_max) * (1.0 + float(e.life))
			o.a.life = float(o.a.life) * (1.0 + float(e.life))


## A monster has fallen.
func fell(a: Dictionary) -> void:
	if combat == null or not is_instance_valid(a.get("node")) or not Rules.flag("dungeons.events", true):
		return
	for e in list:
		if e.when != "kill" or rng.randf() >= (float(e.chance) if float(e.chance) > 0.0 else Rules.num("dungeons.event_chance", 0.25)):
			continue
		var at: Vector3 = (a.node as Node3D).position
		if e.form == "strike":
			_strike(combat, e, at, {})
		else:
			(e.out as Array).append({"left": _delay(e.power), "at": at})


# Those near the slain one strike harder from now on, each time more.
func _rage(c, e: Dictionary, at: Vector3) -> void:
	var some := false
	for o in c.fighters():
		if o.get("dead", false) or not is_instance_valid(o.get("node")) or c.monster(int(o.get("actor", -1))).is_empty() \
				or Reach.apart((o.node as Node3D).position, at) > Rules.num("fight.trait_near", 12.0):
			continue
		var n := mini(int(o.get("avenges", 0)) + 1, int(e.most))
		o["avenges"] = n
		MonsterCasts._give(o, "avenges", {"left": INF, "blow": 1.0 + float(e.share) * n})
		some = true
	if some:
		_count(e)


func _end(e: Dictionary) -> void:
	_gone(combat, e.thing)
	_gone(combat, e.over)
	e.thing = {}
	e.over = {}
	for o in e.out:
		if o.has("thing"):
			_gone(combat, o.thing)
	e.out = []


## The play ends.
func clear() -> void:
	put([])
	take(null)
	if _stand != null and is_instance_valid(_stand):
		_stand.queue_free()
	_stand = null
