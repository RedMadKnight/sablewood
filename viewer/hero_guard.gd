# What the hero's skills give him while it lasts: barriers, times in which nothing harms him, no control holds him or no foe
# finds him, healing, resource. One of a fight (combat.gd `guard`); the numbers of a skill are its use's "own" (stats.gd
# _own_of, read by skill_gains.gd). The lines for the sums (damage, armour, speed ...) go to power_events.gd under "skill:<power>:<n>".
# From the game: skill_gains.gd says which fields and words.
# HYPOTHESIS: a barrier takes the damage before his life does, that which ends first before the others; barriers of several skills
#   stand side by side, the same skill's new one takes the old one's place, but for one given again and again. One who is hidden
#   uses a skill that strikes: all that this skill gave him ends ("will break Concealment").
# HYPOTHESIS: a pace "which decays over" its time grows less evenly.
# OURS: healing over a time comes evenly; one given by the second, each full second.
# NOT COUNTED: that taking damage ends a plain stealth (no skill of a class gives one here, only "advanced" ones).
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const HeroEffects = preload("res://viewer/hero_effects.gd")
const HeroResource = preload("res://viewer/hero_resource.gd")
const States = preload("res://viewer/states.gd")
const HeroStates = preload("res://viewer/hero_states.gd")
const LINES := ["damage", "armor", "reduction", "block", "dodge", "speed", "crit_chance", "resist", "move", "regen", "life"]      # what the sums take
const STATES := ["immune", "free", "unhindered", "hidden", "undying"]

var barriers := []        # [{power, left, of, v (life it still takes), again}]
var states := {}          # a state -> {power: s left}
var _fading := {}         # power -> {v, left, of}: a pace that grows less
var _given := []          # what comes again and again: {power, what, v, every, wait, left, type}
var _shown := {}          # power -> {icon, left, of}: the pictures of what runs
var sets_off := {}         # power -> {left, uses}: what a use of a skill sets off
var _bar := []            # the skills whose passive part holds: ["<power>:<rank key>"]


## The skill `use` is used: what it gives begins.
func begin(combat, use: Dictionary) -> void:
	var own: Array = use.get("own", [])
	if not Rules.flag("fight.skill_gains", true) or combat.hero == null:
		return
	_sets_off(combat, use)
	var strikes: bool = not use.get("harmless", false)
	if strikes and has("hidden"):
		for pw in (states.hidden as Dictionary).keys():
			if pw != int(use.get("power", -1)):
				end(combat, pw)
	for l in own:
		if not l.get("passive", false) and not l.has("on"):
			_begin(combat, use, l)
	event(combat, "spend", use)


## "Whenever you Cast, trigger a random Skill" (skill_calls.gd triggers): one of them strikes the nearest foe as its own blow would, after its
## own time to the blow. HYPOTHESIS: any skill he has learned sets it off, his plain attack does not. Seen by the blow and, where the
## record has one, by the effect of a cast that comes by itself.
func _sets_off(combat, use: Dictionary) -> void:
	for power in sets_off if bool(use.get("learned", false)) and not use.has("set_off") else {}:
		var uses: Array = sets_off[power].uses
		if uses.is_empty() or int(use.get("power", -1)) == power:
			continue
		var one: Dictionary = uses[combat.rng.randi() % uses.size()]
		combat.MonsterCasts.impact(combat.on_hero, int(one.get("auto_effect", -1)), float(one.get("auto_seconds", 0.0)))      # (its snoAutoCastingEffectGroup)
		combat.summons.later(maxf(0.0, float(one.get("hit_at", 0.0))), func():
			var hero = combat.hero
			var foe: Dictionary = combat.ambient.target_near(hero.position, float(one.reach) + 0.5, combat.barred) if hero != null and combat.ambient != null else {}
			if not foe.is_empty():
				var did: float = combat.lands(foe, one, {}, hero.position)
				print("combat: %s sets off %s: %.0f" % [String(use.get("name", "")), String(one.name), did])
				if not foe.get("dead", false):
					combat._lay_on(foe, one, int(hero.level), combat.state_with(foe)))


## Something its lines wait for: "hit" (a foe is struck with it), "spend" (it took of his resource).
func event(combat, what: String, use: Dictionary) -> void:
	if not Rules.flag("fight.skill_gains", true) or (what == "spend" and float(use.get("spent", 0.0)) <= 0.0):
		return
	for u in ([use] if what == "hit" else _with_passives(combat)):
		for l in u.get("own", []):
			if String(l.get("on", "")) == what and (what == "hit") == not l.get("passive", false):
				_begin(combat, u, l)


func _with_passives(combat) -> Array:
	if combat.hero == null or not ("skills" in combat.hero):
		return []
	return combat.hero.skills.filter(func(u): return u is Dictionary and int(u.get("level", 0)) <= int(combat.hero.level) and (u.get("own", []) as Array).any(func(l): return l.get("passive", false)))


func _begin(combat, use: Dictionary, l: Dictionary) -> void:
	var hero = combat.hero
	var power := int(use.get("power", -1))
	var name := String(use.get("name", ""))
	var seconds := float(l.get("seconds", 0.0)) * float(use.get("longer", 1.0))
	if l.get("held", false):
		seconds = float(hero.swing_time(use, "")) if hero.has_method("swing_time") else 1.0
	if String(l.get("word", "")).begins_with("berserk") and seconds > 0.0:      # (one state, whoever gives it)
		HeroStates.berserk(combat, seconds)
	elif l.what == "move" and l.get("fades", false) and seconds > 0.0:
		_fading[power] = {"v": float(l.v), "left": seconds, "of": seconds}
		combat._bind_hero()
	elif l.what in LINES:
		if seconds > 0.0 or l.get("passive", false):
			var one: Dictionary = l.merged({"id": power, "seconds": seconds}, true)
			if l.get("own", false):
				one["powers"] = [power]
			one.erase("on")
			combat.powers.begin(combat.stats, "skill:%d:%d" % [power, int(l.n)], [one])
	elif l.what == "triggers":
		sets_off[power] = {"left": seconds, "uses": use.get("triggers", [])}
	elif l.what in STATES:
		if not states.has(l.what):
			states[l.what] = {}
		states[l.what][power] = maxf(seconds, float(states[l.what].get(power, 0.0)))
		if l.what in ["immune", "free"] and not States.shake_off(combat.on_hero, 0xFFFFFFFF).is_empty():
			combat._bind_hero()
		print("combat: %s: the hero is %s for %.1f s" % [name, l.what, seconds])
	elif l.has("every") or l.get("spread", false):
		_given = _given.filter(func(g): return g.power != power or g.n != int(l.n))
		_given.append({"power": power, "n": int(l.n), "what": l.what, "v": float(l.v) * (1.0 if l.has("every") else 1.0 / maxf(0.01, seconds)), "every": float(l.get("every", 0.0)),
			"wait": float(l.get("every", 0.0)), "left": seconds, "type": int(l.get("type", -1)), "name": name})
	else:
		_give(combat, power, name, l.what, float(l.v), seconds, int(l.get("type", -1)), false)
	if seconds > 0.0 and not l.get("held", false) and int(use.get("sign", use.get("icon", 0))) != 0:
		_shown[power] = {"icon": int(use.get("sign", use.get("icon", 0))), "left": maxf(seconds, float(_shown.get(power, {}).get("left", 0.0))), "of": seconds}


func _give(combat, power: int, name: String, what: String, v: float, seconds: float, type: int, again: bool) -> void:
	var hero = combat.hero
	match what:
		"barrier":
			if not ("life_max" in hero) or v <= 0.0:
				return
			if not again:
				barriers = barriers.filter(func(b): return b.power != power)
			barriers.append({"power": power, "left": seconds, "of": seconds, "v": v * float(hero.life_max)})
			print("combat: %s: a barrier of %.0f for %.1f s" % [name, v * float(hero.life_max), seconds])
		"heal":
			if "life" in hero and float(hero.life) > 0.0:
				HeroEffects.heal(combat.stats, hero, v * float(hero.life_max))
		"give":
			if hero.has_method("give_resource") and type == int(hero.resource_type):
				hero.give_resource(v)
			elif "second_kind" in hero and float(hero.second_max) > 0.0 and int(hero.second_kind.type) == type:
				hero.second = minf(float(hero.second_max), float(hero.second) + v)


## What a pace that grows less makes of his now.
func pace() -> float:
	var k := 1.0
	for f in _fading.values():
		k *= 1.0 + float(f.v) * float(f.left) / float(f.of)
	return k


## Time goes on; what is only on the bar begins and ends with it.
func tick(combat, dt: float) -> void:
	_follow_bar(combat)
	for pw in sets_off.keys():
		sets_off[pw].left -= dt
		if float(sets_off[pw].left) <= 0.0:
			sets_off.erase(pw)
	for b in barriers:
		b.left -= dt
	barriers = barriers.filter(func(b): return float(b.left) > 0.0 and float(b.v) > 0.0)
	for s in states.keys():
		for pw in states[s].keys():
			states[s][pw] -= dt
			if float(states[s][pw]) <= 0.0:
				states[s].erase(pw)
		if (states[s] as Dictionary).is_empty():
			states.erase(s)
	if not _fading.is_empty():
		for pw in _fading.keys():
			_fading[pw].left -= dt
			if float(_fading[pw].left) <= 0.0:
				_fading.erase(pw)
		combat._bind_hero()
	for pw in _shown.keys():
		_shown[pw].left -= dt
		if float(_shown[pw].left) <= 0.0:
			_shown.erase(pw)
	for g in _given:
		var step := minf(dt, float(g.left))
		g.left -= dt
		if float(g.every) <= 0.0:
			_give(combat, g.power, g.name, g.what, float(g.v) * step, 0.0, g.type, true)
			continue
		g.wait -= step
		if float(g.wait) <= 1e-4:
			g.wait += float(g.every)
			_give(combat, g.power, g.name, g.what, float(g.v), maxf(float(g.left), float(g.every)), g.type, true)
	_given = _given.filter(func(g): return float(g.left) > 1e-4)
	if has("unhindered") and "ghost" in combat.hero:      # no foe's body stands in his way (hero.gd)
		combat.hero.ghost = maxf(float(combat.hero.ghost), dt * 2.0)


func _follow_bar(combat) -> void:
	var now := []
	var uses := _with_passives(combat) if Rules.flag("fight.skill_gains", true) else []
	for u in uses:
		now.append("%d:%d" % [int(u.power), int(u.get("rank_key", 0))])
	if now == _bar:
		return
	for was in _bar:
		if not now.has(was):
			combat.powers.end_all(combat.stats, "skill:%s:" % String(was).get_slice(":", 0))
	for i in uses.size():
		if not _bar.has(now[i]):
			for l in uses[i].own:
				if l.get("passive", false) and not l.has("on"):
					_begin(combat, uses[i], l)
	_bar = now


func has(state: String) -> bool:
	return states.has(state)


## What is left of `damage` for his life.
func takes(damage: float) -> float:
	if has("immune"):
		return 0.0
	barriers.sort_custom(func(a, b): return float(a.left) < float(b.left))
	for b in barriers:
		var part := minf(damage, float(b.v))
		b.v -= part
		damage -= part
	return damage


func barrier() -> float:
	var sum := 0.0
	for b in barriers:
		sum += float(b.v)
	return sum


## The powers whose time runs on him.
func running() -> Array:
	return _shown.keys()


## The pictures of what runs: [{icon, left, of}].
func shown() -> Array:
	return _shown.values() + counted.values()


var counted := {}      # what heaps up (skill_stacks.gd): the same, with "n", how many


## All that the skill `power` gave ends.
func end(combat, power: int) -> void:
	barriers = barriers.filter(func(b): return b.power != power)
	_given = _given.filter(func(g): return g.power != power)
	for s in states.keys():
		states[s].erase(power)
		if (states[s] as Dictionary).is_empty():
			states.erase(s)
	_shown.erase(power)
	sets_off.erase(power)
	if _fading.erase(power):
		combat._bind_hero()
	combat.powers.end_all(combat.stats, "skill:%d:" % power)


## He falls, or another world: everything ends; what is on the bar begins anew with the next tick.
func clear() -> void:
	counted = {}
	_fading = {}
	barriers = []
	states = {}
	_given = []
	_shown = {}
	sets_off = {}
	_bar = []
