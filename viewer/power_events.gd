# What the powers of things, nodes and glyphs give for some seconds after an event (power_lines.gd "on"): which
# of them run now, how many times over, for the hero himself and on each foe. combat.gd tells the events and the
# time; the sums are stats.gd's (run_lines, and the foe's own by the state's "felt").
# Kept by the fight's own object, never saved: it ends by its time, with the hero's fall and with the world.
# HYPOTHESIS: a new event starts the time of all the stacks anew; stacks add up, also those of an "x%" line; a
# blow's own event counts for the next blow, a skill's use for that skill's own blow too.
extends RefCounted

var clock := 0.0
var does := Callable()      # combat.gd: does(line, how many times over), for what is given at once
var rng := RandomNumberGenerator.new()      # (combat.gd gives its own)
var _own := {}         # "<power>:<sentence>" -> {until, stacks, marks, lines, by}
var _by := [get_instance_id(), 0]   # this fight, and how many times all has ended: what a foe keeps of another is over
var _spent := {}       # the same key -> resource spent towards the next time
var _worn := -1        # stats.worn_times as the hero's were counted


## `basic`: the blow or the skill (stats.power_use); `state`: stats.fight_state of the hero and `foe` (combat.gd's
## entry of an actor, which keeps what is on it under "felt").
## `luck`: what the chance of each is multiplied by ("Lucky Hit": that of the skill); HYPOTHESIS: each power draws for itself.
func happened(stats, event: String, basic := {}, state := {}, foe := {}, luck := 1.0) -> void:
	if stats == null or stats.timed.is_empty():
		return
	var groups := {}
	for l in stats.timed:
		var key := "%d:%d" % [int(l.id), int(l.s)]
		if not groups.has(key):
			groups[key] = []
		groups[key].append(l)
	var changed := false
	for key in groups:
		var first: Dictionary = groups[key][0]
		if not _asked(stats, key, first.on, event, basic, state):
			continue
		var on_foe: bool = first.get("on_foe", false)
		if on_foe and (foe.is_empty() or foe.get("dead", false)):
			continue
		if first.has("chance") and rng.randf() >= float(first.chance) * luck:
			continue
		if on_foe and not foe.has("felt"):
			foe["felt"] = {}
		if first.get("now", false):
			for l in groups[key]:
				if does.is_valid():
					var twice: bool = l.has("double_when") and stats._fits({"when": l.double_when}, {}, state, 0)      # ("Double the amount ... while Berserking")
					does.call((l as Dictionary).merged({"by": int(basic.get("power", -1)), "foe": foe}), 2 if twice else 1)
			continue
		if _start(foe.felt if on_foe else _own, key, groups[key], 1, basic, "power %d after a %s" % [int(first.id), event], on_foe):
			changed = changed or not on_foe
	if changed:
		_tell(stats)


## Lines begin that no power of a thing holds (rune_words.gd), under a `key` of their own ("rune:..."): they last
## their time whatever is worn, or until end(). `much` times as strong, in what `over` says (power_lines.gd
## rune_over): "seconds", "stacks" (whole ones) or "amount"; what is given at once, in its amount.
func begin(stats, key: String, lines: Array, much := 1.0, over := "") -> void:
	var lasting := []
	for l in lines:
		if not l.get("now", false):
			lasting.append(l)
		elif does.is_valid():
			does.call(l, much)
	if over == "seconds":
		for i in lasting.size():
			lasting[i] = (lasting[i] as Dictionary).merged({"seconds": float(lasting[i].seconds) * much}, true)
	elif over == "amount":
		for i in lasting.size():
			var v := float(lasting[i].v) * much
			lasting[i] = (lasting[i] as Dictionary).merged({"v": minf(v, float(lasting[i].total)) if lasting[i].has("total") else v}, true)
	if not lasting.is_empty() and _start(_own, key, lasting, int(much) if over == "stacks" else 1, {}, key, false):
		_tell(stats)


## Lines laid on a foe from elsewhere (mercenaries.gd): what the hero's blows find on it.
func lay(foe: Dictionary, key: String, lines: Array, times := 1) -> void:
	if not foe.has("felt"):
		foe["felt"] = {}
	_start(foe.felt, key, lines, times, {}, key, true)


## Whether any of the lines worn waits for a lucky hit.
func lucky(stats) -> bool:
	return stats.timed.any(func(l): return l.has("chance"))


## Whether lines begun under `key` still hold.
func runs(key: String) -> bool:
	return _own.has(key) and _lasts(_own[key])


## s left of them, 0 when they do not run.
func left(key: String) -> float:
	return float(_own[key].until) - clock if runs(key) else 0.0


func end(stats, key: String) -> void:
	if _own.erase(key):
		_tell(stats)


## All whose key begins so (hero_guard.gd: "skill:<power>:").
func end_all(stats, start: String) -> void:
	var gone := _own.keys().filter(func(k): return String(k).begins_with(start))
	for k in gone:
		_own.erase(k)
	if not gone.is_empty():
		_tell(stats)


# True when the stacks are not what they were.
func _start(to: Dictionary, key: String, lines: Array, times: int, basic: Dictionary, why: String, on_foe: bool) -> bool:
	var first: Dictionary = lines[0]
	var now: Dictionary = to.get(key, {})
	if now.is_empty() or not _lasts(now):
		now = {"stacks": 0, "marks": {}}
	var had := int(now.stacks)
	var same: bool = now.get("lines", lines) == lines
	if first.has("per"):
		now.marks[int(basic.get("damage_type" if first.per == "element" else "power", 0))] = true
		now.stacks = (now.marks as Dictionary).size()
	else:
		now.stacks = mini(had + times, int(first.get("stacks", 1)))
	now["until"] = clock + float(first.seconds) if float(first.seconds) > 0.0 else INF
	now["lines"] = lines
	now["by"] = _by.duplicate()
	to[key] = now
	if int(now.stacks) != had:
		print("combat: %s: %s x%d for %.1f s%s" % [why, ", ".join(PackedStringArray(lines.map(func(l): return "%s %.3f" % [l.what, float(l.v)]))),
			int(now.stacks), float(first.seconds), " on the foe" if on_foe else ""])
	return int(now.stacks) != had or not same


## Whether an event's words fit the blow or the skill: whose it is, the state, a cooldown, a cost.
func fits(stats, e: Dictionary, basic: Dictionary, state: Dictionary) -> bool:
	return _asked(stats, "", [e], e.event, basic, state)


func _asked(stats, key: String, on: Array, event: String, basic: Dictionary, state: Dictionary) -> bool:
	for e in on:
		if e.has("cc") and not (e.cc as Array).has(int(basic.get("cc", -1))):
			continue
		if e.event != event or not stats._fits(e, basic, state, int(basic.get("damage_type", 0))):
			continue
		if e.get("cooldown", false) and float(basic.get("cooldown", 0.0)) <= 0.0 and int(basic.get("charges", 0)) <= 0:
			continue
		if e.get("cost", false):
			var cost := float(basic.get("spent", 0.0))      # what it took of his resource (hero.gd skill)
			for c in basic.get("costs", []) if not basic.has("spent") else []:
				cost += float(c.cost)
			if cost <= 0.0:
				continue
			if e.has("amount"):
				_spent[key] = float(_spent.get(key, 0.0)) + cost
				if float(_spent[key]) < float(e.amount):
					continue
				_spent[key] = fmod(float(_spent[key]), maxf(0.001, float(e.amount)))
		return true
	return false


## Time goes on: what has run out ends, and so does what the hero has taken off.
func tick(stats, dt: float) -> void:
	clock += dt
	var changed := false
	if _worn != stats.worn_times:
		_worn = stats.worn_times
		var worn := {}
		for l in stats.timed:
			worn["%d:%d" % [int(l.id), int(l.s)]] = true
		for key in _own.keys():
			if not worn.has(key) and not String(key).begins_with("rune:") and not String(key).begins_with("skill:"):
				_own.erase(key)
				changed = true
	for key in _own.keys():
		if float(_own[key].until) <= clock:
			_own.erase(key)
			changed = true
	if changed:
		_tell(stats)


func _lasts(now: Dictionary) -> bool:
	return float(now.until) > clock and now.by == _by


## Everything ends, on the hero and on the foes (he falls, another world).
func clear(stats) -> void:
	_own.clear()
	_spent.clear()
	_by[1] += 1
	if stats != null:
		_tell(stats)


## What is on a foe now, as lines.
func felt(foe: Dictionary) -> Array:
	return _lines(foe.felt) if foe.has("felt") else []


func _tell(stats) -> void:
	stats.run_lines(_lines(_own))


func _lines(from: Dictionary) -> Array:
	var out := []
	for key in from:
		if not _lasts(from[key]):
			continue
		for l in from[key].lines:
			var d: Dictionary = l.duplicate()
			d["v"] = float(l.v) * int(from[key].stacks)
			if l.has("total"):
				d["v"] = minf(float(d.v), float(l.total))
			out.append(d)
	return out
