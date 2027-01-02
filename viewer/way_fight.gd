# What the powers of a class's own ways do in the fight beside the sums (way_lines.gd "acts"): a paladin's oath, a warlock's shard, a sorcerer's
# enchantments, a barbarian's bleeding, what a necromancer's servants lay on foes. One of a fight (combat.gd `way`).
# The numbers are the powers' own formulas (stats.gd way_acts). The mark of Judgement: its keyword's text ("marks an enemy for 3 seconds, dealing 80%
# damage after it expires").
# HYPOTHESIS: a skill that comes by itself strikes as one learned at its rank would (the first when it is not learned), at the foe its event is about, else
#   at the nearest; it costs nothing and sets off no other. It strikes one foe, as the hero's blows do here; what it leaves on the ground and whom it calls are its own.
# HYPOTHESIS: the stacks a blow's echo counts are those he has as it lands; a mark is one on a foe, a new one starts its time anew.
# HYPOTHESIS: "damage they take from you until they die" begins with the mark; cooldowns are "spent" in full as the skill is used.
# HYPOTHESIS: "the percentage of your maximum life you have as barrier" shortens the clock evenly, from the longest to the shortest.
# OURS: how near to one who is struck the others stand whom a burst reaches (class.burst_near), and how far "around" the hero goes (class.around_near).
# HYPOTHESIS: a mark's burst reaches 1.5 m (class.mark_near): a number of the mark's record that has no name.
# NOT COUNTED: a mark's burst growing with the rank of the skill that laid it; what other skills do with marks; the time of Shadowform's Stealth.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const States = preload("res://viewer/states.gd")
const HeroEffects = preload("res://viewer/hero_effects.gd")

var _rest := {}        # power -> s till its skill may come again
var _sum := {}         # power -> spent or dealt towards the next time
var _clock := {}       # power -> s to the next
var _lost := []        # [[s ago, share of his life]]
var _marked := []      # the foes with a mark: [{a, left, v, use}]
var _full := {}        # "<power>:<what>" that holds now
var _uses := {}        # skill -> its use, as read for `_key`
var _key := []
var _read := {}        # skill -> true: asked of the worker


func clear() -> void:
	_rest = {}
	_sum = {}
	_clock = {}
	_lost = []
	_marked = []
	_full = {}


static func _acts(c, kind: String) -> Array:
	return c.stats.way_acts.filter(func(a): return a.act == kind) if c.stats != null and not c.stats.way_acts.is_empty() else []


static func _has(use: Dictionary, tags: Array) -> bool:
	var of: Array = use.get("tags", [])
	return tags.any(func(t): return of.has(t))


static func _by_hand(use: Dictionary) -> bool:
	return use.get("learned", false) and not use.get("comes", false) and not use.has("by_pet")


## Whether a lucky hit matters to what he has.
static func waits_for_luck(c) -> bool:
	return c.stats.way_acts.any(func(a): return String(a.get("event", "")).begins_with("lucky"))


## An event of the fight (combat.gd _tell; hero_effects.gd hit for the lucky ones, with the chance `luck`).
func event(c, what: String, use: Dictionary, state := {}, a := {}, luck := 1.0) -> void:
	if c.hero == null or c.stats == null or c.stats.way_acts.is_empty() or use.get("comes", false) or use.get("by_mercenary", false):
		return
	match what:
		"cast":
			_cast(c, use)
		"hurt":
			_lost.append([0.0, float(use.get("part", 0.0))])
			for w in c.stats.way_acts:
				if w.get("event") == "lost" and _gone(float(w.within)) >= float(w.amount) and _comes(c, w, {}):
					_lost.clear()
	for w in c.stats.way_acts:
		if w.get("event") != what:
			continue
		if w.has("tags") and (not _has(use, w.tags) or int(use.get("power", -1)) == int(w.get("skill", -2))):
			continue
		if w.has("cc") and w.act == "cast" and not (w.cc as Array).has(int(use.get("cc", -1))):
			continue
		if what in ["cast", "lucky_crit"] and not _by_hand(use) or w.get("cooldown", false) and _waits(c, use) <= 0.0:
			continue
		if what == "lucky" and use.has("by_pet") or w.get("dotted", false) and not state.get("dot", false) and not use.has("dot"):
			continue
		var chance := (float(w.chance) if w.has("chance") else 1.0) * luck
		if chance < 1.0 and c.rng.randf() >= chance:
			continue
		if w.act == "cast":
			_comes(c, w, a)
		elif w.act == "lays":
			for o in (near(c, c.hero, Rules.num("class.around_near", 5.0)) if w.get("around", false) else [a]):
				c._lay_on(o, {"power": int(w.power), "name": "", "tags": [], "comes": true, "lays": [{"cc": int(w.cc[0]), "seconds": float(w.get("seconds", 0.0)), "v": float(w.get("v", 0.0))}]}, int(c.hero.level), c.state_with(o))


static func _waits(c, use: Dictionary) -> float:
	return maxf(float(use.get("cooldown", 0.0)), float(use.get("recharge", 0.0)))


func _gone(within: float) -> float:
	var sum := 0.0
	for l in _lost:
		if float(l[0]) <= within:
			sum += float(l[1])
	return sum


# A skill of his is used.
func _cast(c, use: Dictionary) -> void:
	for w in c.stats.way_acts:
		match w.act:
			"state":
				if _by_hand(use) and _has(use, w.tags) and (not w.cooldown or _waits(c, use) > 0.0):
					_gain(c, String(w.of), 1, int(w.most), float(w.seconds))
			"full":
				if w.has("fortify") and _by_hand(use) and _has(use, w.tags) and _is_full(c, w):
					c.stacks._fortify(c, float(w.fortify))
			"spend":
				if _by_hand(use) and _has(use, w.tags) and c.stacks.count(String(w.of)) >= int(w["take"]):
					c.stacks.spend(c, String(w.of), int(w["take"]))
					c.powers.begin(c.stats, "skill:way:%d" % int(w.power), [{"id": int(w.power), "s": 0, "what": "damage", "tags": w.to, "v": float(w.v), "times": true, "percent": true, "seconds": float(w.seconds), "stacks": 1}])
			"cast":
				if w.event in ["spent", "waits"]:
					_add(c, w, float(use.get("spent", 0.0)) if w.event == "spent" else _waits(c, use))


# Something heaps up towards the next time.
func _add(c, w: Dictionary, much: float) -> void:
	var id := int(w.power)
	_sum[id] = float(_sum.get(id, 0.0)) + much
	while float(w.amount) > 0.0 and float(_sum[id]) >= float(w.amount):
		_sum[id] -= float(w.amount)
		_comes(c, w, {})


func _gain(c, id: String, n: int, most: int, lasts: float) -> void:
	var k: Dictionary = c.stats.stack_kinds().get(id, {"power": 0, "icon": 0, "what": "none", "v": 0.0, "times": false, "each": false, "lost": false})
	c.stacks.gain(c, id, n, false, k.merged({"most": maxi(most, int(k.get("most", 1))) + more_most(c.stats, id), "lasts": lasts}, true))


## By how many the most of a keyword's stacks is raised.
static func more_most(stats, id: String) -> int:
	var sum := 0
	for w in stats.way_acts:
		if w.act == "most" and w.of == id:
			sum += roundi(float(w.v))
	return sum


## Whether a foe's blow takes no stack of it ("is no longer consumed when getting hit").
static func keeps(stats, id: String) -> bool:
	return stats.way_acts.any(func(w): return w.act == "least" and w.of == id and w.kept)


func _is_full(c, w: Dictionary) -> bool:
	var n: int = c.stacks.count(String(w.of))
	return n > 0 and n >= (int(w.least) if w.has("least") else int(c.stacks.heaps[w.of].k.most))


## The foes within `reach` of `node`, the nearest first.
static func near(c, node: Node3D, reach: float) -> Array:
	var out: Array = c.fighters().filter(func(o): return not o.get("dead", false) and is_instance_valid(o.get("node")) and not o.get("peace", false) and c.ambient.harmable(o) \
		and (o.node as Node3D).visible and (o.node as Node3D).position.distance_to(node.position) - float(o.get("radius", 0.0)) <= reach)
	out.sort_custom(func(x, y): return (x.node as Node3D).position.distance_squared_to(node.position) < (y.node as Node3D).position.distance_squared_to(node.position))
	return out


# ---- a skill that comes by itself -------------------------------------------------------------------------------------
# A skill as he would use it: off his bar, else read for this (on the worker when there is one: then it comes from the next time on).
func _use_of(c, skill: int) -> Dictionary:
	for u in c.hero.skills if "skills" in c.hero else []:
		if u is Dictionary and int(u.get("power", -1)) == skill:
			return u
	var now := [c.stats.rank_key, c.hero.level]
	if _key != now:
		_key = now
		_uses = {}
		_read = {}
	if _uses.has(skill) or _read.has(skill):
		return _uses.get(skill, {})
	var actor := -1
	for u in [c.hero.basic_attack] + c.hero.skills:
		actor = maxi(actor, int(u.get("actor", -1)) if u is Dictionary else -1)
	if actor <= 0:
		return {}
	if c.job.is_valid():
		var from = c.storage
		_read[skill] = c.job.call(func(): return c.Stats.new(from).power_use(actor, skill), _taken.bind(skill, now))
		if not _read[skill]:
			_read.erase(skill)      # the worker is at something else: asked again the next time
		return {}
	_taken(c.stats.power_use(actor, skill), skill, now)
	return _uses[skill]


func _taken(got, skill: int, at: Array) -> void:
	if at == _key and got is Dictionary:
		_uses[skill] = got


# The skill of `w` comes at `a` (none: the nearest). False: it rests, or has nobody to strike.
func _comes(c, w: Dictionary, a: Dictionary) -> bool:
	var id := int(w.power)
	if float(_rest.get(id, 0.0)) > 0.0 or not Rules.flag("class.ways", true):
		return false
	var hero = c.hero
	if w.has("heal") and "life_max" in hero:
		HeroEffects.heal(c.stats, hero, float(w.heal) * float(hero.life_max))
	var of := _use_of(c, int(w.get("skill", -1)))
	if of.is_empty():
		return false
	var at: Node3D = a.node if is_instance_valid(a.get("node")) else hero
	var who := near(c, at, Rules.num("class.burst_near", 3.0) if w.get("others", false) else maxf(float(of.get("reach", 0.0)), 1.0) + 0.5)
	if w.get("others", false):
		who = who.filter(func(o): return not is_same(o, a))
	elif a.is_empty() or a.get("dead", false):
		who = who.slice(0, 1)
	else:
		who = [a]
	for r in _acts(c, "rests"):
		if int(r.power) == id:
			_rest[id] = float(r.seconds)
	var use: Dictionary = of.merged({"comes": true, "set_off": true, "spent": 0.0, "gives": [], "level": 0, "points": 0, "points_times": 1.0}, true)
	if w.has("seconds"):      # ("for 3 seconds": whom it calls and what it leaves last so long)
		for k in ["calls", "zones"]:
			use[k] = (use.get(k, []) as Array).map(func(x): return x.merged({"seconds": float(w.seconds)}, true) if float(x.get("seconds", 0.0)) > 0.0 or k == "calls" else x)
	var first: Dictionary = who[0] if not who.is_empty() else {}
	if first.is_empty() and not use.get("harmless", false) and (use.get("calls", []) as Array).is_empty():
		return false
	print("combat: %s comes by itself (power %d)" % [String(use.get("name", "")), id])
	c.guard.begin(c, use)
	c.summons.used(c, use)
	for n in maxi(1, roundi(float(w.get("times", 1.0)))):
		for z in use.get("zones", []):
			c.zones._begin(c, use, z, 0.0, first)
	if use.get("harmless", false) or float(use.get("scalar", 0.0)) <= 0.0 or not (use.get("calls", []) as Array).is_empty() or (use.get("zones", []) as Array).any(func(z): return z.alone):
		return true
	c.MonsterCasts.impact(c.on_hero, int(use.get("auto_effect", -1)), float(use.get("auto_seconds", 0.0)))
	var from: Vector3 = (hero as Node3D).position
	c.summons.later(maxf(0.0, float(use.get("hit_at", 0.0))) if not w.get("others", false) else 0.0, func():
		for o in who:
			for n in maxi(1, roundi(float(w.get("times", 1.0)))):
				if not o.get("dead", false) and is_instance_valid(o.get("node")):
					print("combat: %s for %.0f" % [String(use.get("name", "")), c.lands(o, use, {}, from, float(w.get("share", 1.0)))])
			if not o.get("dead", false) and is_instance_valid(o.get("node")):
				c._lay_on(o, use, int(hero.level), c.state_with(o)))
	return true


# ---- a blow has struck -------------------------------------------------------------------------------------------------
## `damage` of a blow of the hero's or one he called at `a` (combat.gd strike and lands).
func struck(c, a: Dictionary, use: Dictionary, damage: float, crit: bool) -> void:
	if c.stats.way_acts.is_empty() or damage <= 0.0 or use.get("by_mercenary", false):
		return
	if use.has("by_pet"):
		_pet_struck(c, a, use)
		return
	var from: Vector3 = (c.hero as Node3D).position
	for w in c.stats.way_acts:
		match w.act:
			"bleed":
				if not a.get("dead", false):
					_bleeds(a, w, damage)
			"echo":
				if crit and _has(use, w.tags) and not use.get("comes", false):
					for n in c.stacks.count(String(w.of)):
						c.deals(a, use.merged({"comes": true, "crit": false}, true), damage * float(w.v), from)
			"mark":
				if _has(use, w.tags) and not use.get("comes", false) and not a.get("dead", false):
					mark(c, a, String(w.of))
			"burst":
				if not use.get("comes", false) and (w.tags_all as Array).all(func(t): return _has(use, t)):
					for m in _marked.filter(func(m): return is_same(m.a, a)):
						_bursts(c, m, w)


# The share of a blow goes on as bleeding: what is left of the older is added to the new, over the whole time anew.
func _bleeds(a: Dictionary, w: Dictionary, damage: float) -> void:
	var key := "way:%d" % int(w.power)
	var left := 0.0
	if a.has("states") and a.states.dots.has(key):
		left = float(a.states.dots[key].each) * maxf(0.0, float(a.states.dots[key].left))
	States.burn(a, key, (left + damage * float(w.v)) / maxf(0.1, float(w.seconds)), float(w.seconds), 0, 1, {"power": int(w.power), "name": "bleeding", "tags": [], "damage_type": 0, "dot": int(w.power)})


## A mark is laid on `a`.
func mark(c, a: Dictionary, of: String) -> void:
	var k: Dictionary = c.stats.marks().get(of, {})
	if k.is_empty():
		return
	_marked = _marked.filter(func(m): return not is_same(m.a, a))
	_marked.append({"a": a, "left": float(k.seconds), "v": float(k.v)})
	print("combat: %d is marked: %s" % [int(a.get("actor", -1)), of])
	for w in _acts(c, "marked"):
		c.powers.lay(a, "way:%d" % int(w.power), [{"id": int(w.power), "s": 0, "what": "damage", "v": float(w.v), "times": true, "percent": true, "seconds": INF, "stacks": 1}])


# A mark bursts: by its time ({}), or by a blow (`w`, "burst").
func _bursts(c, m: Dictionary, w: Dictionary) -> void:
	_marked = _marked.filter(func(o): return not is_same(o, m))
	if not is_instance_valid(m.a.get("node")):
		return
	var who := near(c, m.a.node, Rules.num("class.mark_near", 1.5))
	var v := float(w.v) if not w.is_empty() else float(m.v)
	var times := 1.0
	if who.size() == 1:
		for x in _acts(c, "alone"):
			times *= 1.0 + float(x.v)
	var basic: Dictionary = c.hero.basic_attack if "basic_attack" in c.hero else {}
	var use := {"name": "mark", "power": int(w.get("power", -1)), "comes": true, "tags": w.get("as", []), "scalar": v, "class_scalar": int(basic.get("class_scalar", 0)), "damage_type": int(basic.get("damage_type", 0)), "chance": 0.0}
	for o in who:
		print("combat: a mark bursts on %d for %.0f" % [int(o.get("actor", -1)), c.lands(o, use, {}, (m.a.node as Node3D).position, times)])


# One of his servants has struck `a`: what it lays, what it gives him.
func _pet_struck(c, a: Dictionary, use: Dictionary) -> void:
	var unit := int((use.by_pet as Dictionary).get("unit", -1))
	var lays := []
	for w in c.stats.way_acts:
		if int(w.get("unit", -2)) != unit:
			continue
		match w.act:
			"pet_lays":
				var l := {"seconds": float(w.seconds)}
				if w.has("vulnerable"):
					l["vulnerable"] = true
				else:
					l["cc"] = int(w.cc[0])
					l["v"] = float(w.get("v", c.stats.told_weakened() if int(w.cc[0]) == States.WEAKENED else 0.0))
				if w.has("chance"):
					l["chance"] = float(w.chance)
				lays.append(l)
			"pet_fortifies":
				c.stacks._fortify(c, float(w.v))
			"pet_shields":      # "up to n of your maximum life": all those of this kind together
				var of: Array = c.guard.barriers.filter(func(b): return b.power == int(w.power))
				var has := 0.0
				for b in of:
					has += float(b.v)
				var room := float(w.most) - has / maxf(1.0, float(c.hero.life_max))
				if room > 0.0:
					c.guard._give(c, int(w.power), "a servant", "barrier", minf(room, float(w.v)), float(w.seconds), -1, true)
	if not lays.is_empty() and not a.get("dead", false):
		c._lay_on(a, {"power": -2 - unit, "name": "a servant", "tags": [], "comes": true, "lays": lays}, int(c.hero.level), c.state_with(a))


# ---- time ---------------------------------------------------------------------------------------------------------------
func tick(c, dt: float) -> void:
	for id in _rest.keys():
		_rest[id] = float(_rest[id]) - dt
		if float(_rest[id]) <= 0.0:
			_rest.erase(id)
	for l in _lost:
		l[0] += dt
	_lost = _lost.filter(func(l): return float(l[0]) < 30.0)
	for m in _marked.duplicate():
		m.left -= dt
		if m.a.get("dead", false) or not is_instance_valid(m.a.get("node")):
			_marked = _marked.filter(func(o): return not is_same(o, m))
		elif float(m.left) <= 0.0:
			_bursts(c, m, {})
	if c.hero == null or c.stats == null or float(c.hero.get("life") if "life" in c.hero else 1.0) <= 0.0:
		return
	var holds := {}
	for w in c.stats.way_acts:
		var id := int(w.power)
		match w.act:
			"least":
				if c.stacks.count(String(w.of)) < roundi(float(w.v)):
					c.stacks.gain(c, String(w.of), roundi(float(w.v)) - c.stacks.count(String(w.of)))
			"full":
				if _is_full(c, w):
					holds["%d:full" % id] = {"id": id, "s": 0, "what": w.what, "v": float(w.v), "times": false, "percent": w.get("percent", false), "seconds": 0.0, "passive": true, "stacks": 1}
					if w.get("free", false):
						_free(c, id)
			"free":
				if c.stats.own_now.has(w["while"]):
					_free(c, id)
			"every":
				if c.stacks.count(String(w.of)) > 0:
					_clock[id] = float(_clock.get(id, float(w.every))) - dt
					if float(_clock[id]) <= 0.0:
						_clock[id] = float(w.every)
						if "second_kind" in c.hero and not (c.hero.second_kind as Dictionary).is_empty():      # (the class has no other second resource)
							c.guard._give(c, id, "", "give", float(w.v), 0.0, int(c.hero.second_kind.type), true)
			"cast":
				if w.event == "clock" and c.fighting():
					var part := clampf(c.guard.barrier() / maxf(1.0, float(c.hero.get("life_max")) if "life_max" in c.hero else 1.0), 0.0, 1.0)
					_clock[id] = minf(float(_clock.get(id, INF)), lerpf(float(w.every), float(w.least), part)) - dt
					if float(_clock[id]) <= 0.0:
						_clock.erase(id)
						_comes(c, w, {})
	if holds.keys() != _full.keys():
		for k in _full:
			if not holds.has(k):
				c.powers.end(c.stats, "skill:way:" + k)
		for k in holds:
			if not _full.has(k):
				c.powers.begin(c.stats, "skill:way:" + k, [holds[k]])
		_full = holds


static func _free(c, id: int) -> void:
	if not c.guard.states.has("free"):
		c.guard.states["free"] = {}
	if not c.guard.has("free") and not States.shake_off(c.on_hero, 0xFFFFFFFF).is_empty():
		c._bind_hero()
	c.guard.states.free[-id] = 0.25


## Damage that falls over time ("Dealing Burning damage 50 times").
func fell(c, type: int, source: Dictionary) -> void:
	if not source.get("by_mercenary", false):
		for w in c.stats.way_acts:
			if w.get("event") == "dealt" and int(w.element) == type:
				_add(c, w, 1.0)


## What his potion gives back: whether the charge is not spent, and whether it may be drunk at full life.
static func potion(c) -> Dictionary:
	for w in _acts(c, "cast"):
		if w.event == "potion":
			return {"full": true, "refund": c.rng.randf() < float(w.refund)}
	return {}
