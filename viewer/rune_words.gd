# The words two runes make (runes.gd words), at work in the fight: what the hero does gathers the offering of a
# word's condition, and when there is as much as its effect asks for, the effect comes.
# From the game: dwRunicPowerAmount (what a condition gives, what an effect asks for), flICDOverrideSeconds (the
#   effect's wait), and the runes' descriptions, read by power_lines.gd rune_table(): no field of a rune or of its
#   power names the event or the effect.
#   The effect comes once in its wait. What more offering than it asks for does is said by the effect's own words
#   (label RuneOverflowBehavior: "Increased Resource Restored", "Increased Duration", "Gain Multiple Stacks"; and of one
#   alone "Store Excess Offering"): power_lines.gd rune_over.
# HYPOTHESIS: the effect takes all the offering there is (that it is stored is said of one alone), and is stronger by as
#   many times as there is of what it asks for; stacks by whole times; "while fighting" is while some monster is after
#   him; the first fall below "injured" is the event, not every blow after it.
# OURS: the excess of an effect with no such words is lost.
# OURS: the offering is not saved, and is lost with the hero's fall and in another world.
# NOT COUNTED: words with a rune the table does not understand (rune_table's "why": calls of another class's skill,
#   summons, movement, ranks of skills, lucky hits).
extends RefCounted

const PowerLines = preload("res://viewer/power_lines.gd")

var words: Array = []        # [{name, condition, effect (of the table), have, wait, rest, count, sum, store, low}]
var _last := Vector3.INF     # where the hero stood
var _t := {"still": 0.0, "unhurt": 0.0, "unspent": 0.0}


## `made`: inventory.rune_words(). A word worn already keeps its offering.
func wear(made: Array, fight) -> void:
	var table: Dictionary = PowerLines.rune_table(fight.stats.storage) if not made.is_empty() else {}
	var old := words
	words = []
	for w in made:
		if not w.get("active", false):
			continue
		var c: Dictionary = table.get(int(w.condition.sno), {})
		var e: Dictionary = table.get(int(w.effect.sno), {})
		if not c.has("is") or not e.has("lines"):
			continue
		var id := "%d:%d" % [int(w.condition.sno), int(w.effect.sno)]
		var kept: Array = old.filter(func(o): return o.id == id)
		if kept.is_empty():
			print("combat: a word of runes: %s gives %d, %s asks for %d" % [w.condition.name, int(c.amount), w.effect.name, int(e.amount)])
		words.append(kept[0] if not kept.is_empty() else {"id": id, "name": "%s %s" % [w.condition.name, w.effect.name], "condition": c, "effect": e, "key": "rune:%d" % int(w.effect.sno),
			"have": 0.0, "wait": 0.0, "rest": 0.0, "count": 0, "sum": 0.0, "store": 0.0, "low": false})
	for o in old:
		if not words.any(func(w): return w.key == o.key):
			fight.powers.end(fight.stats, o.key)


func clear() -> void:
	_last = Vector3.INF
	for k in _t:
		_t[k] = 0.0
	for w in words:
		w.merge({"have": 0.0, "wait": 0.0, "rest": 0.0, "count": 0, "sum": 0.0, "store": 0.0, "low": false}, true)


## `basic`: the blow or the skill, with "spent" (the resource it took) of a cast and "part" (of his life) of a hurt.
func happened(fight, event: String, basic := {}, state := {}) -> void:
	if event == "hurt":
		_t.unhurt = 0.0
	elif event == "cast" and float(basic.get("spent", 0.0)) > 0.0:
		_t.unspent = 0.0
	for w in words:
		var c: Dictionary = w.condition["is"]
		match c.kind:
			"injured":
				if event == "controlled" and float(w.rest) <= 0.0:
					w.rest = float(c.rest)
					w.have += float(w.condition.amount)
			"event", "store":
				if float(w.rest) > 0.0 or not (c.on as Array).any(func(e): return e.event == event and fight.powers.fits(fight.stats, e, basic, state)):
					continue
				w.count += 1
				if int(w.count) < int(c.get("count", 1)):
					continue
				w.count = 0
				w.rest = float(c.get("rest", 0.0))
				if c.kind == "store":
					w.have += float(w.store)
					w.store = 0.0
				else:
					var but: Array = c.on[0].get("twice_but", [])      # "double offering if it isn't a slow or chill"
					w.have += float(w.condition.amount) * (2.0 if not but.is_empty() and not but.has(int(basic.get("cc", -1))) else 1.0)
			"spend":
				if event == "cast" and fight.hero != null and "resource_max" in fight.hero and float(fight.hero.resource_max) > 0.0:
					_sum(w, 100.0 * float(basic.get("spent", 0.0)) / float(fight.hero.resource_max))
			"lose":
				if event == "hurt":
					_sum(w, 100.0 * float(basic.get("part", 0.0)))


# So much more towards the condition's measure: an offering for each whole one.
func _sum(w: Dictionary, more: float) -> void:
	var each := maxf(0.001, float(w.condition["is"].amount))
	w.sum += more
	var n := floorf(float(w.sum) / each + 0.0001)
	w.sum = maxf(0.0, float(w.sum) - n * each)
	w.have += n * float(w.condition.amount)


func tick(fight, dt: float) -> void:
	if words.is_empty():
		return
	var hero = fight.hero
	var here: Vector3 = hero.position if hero is Node3D else Vector3.ZERO
	var gone := here.distance_to(_last) if _last != Vector3.INF else 0.0
	_last = here
	var fighting: bool = fight.fighting()
	for k in _t:
		_t[k] = _t[k] + dt if fighting and not (k == "still" and gone > 0.0001) else 0.0
	var part := 1.0
	if hero != null and "life_max" in hero and float(hero.life_max) > 0.0:
		part = float(hero.life) / float(hero.life_max)
	for w in words:
		w.wait = maxf(0.0, float(w.wait) - dt)
		w.rest = maxf(0.0, float(w.rest) - dt)
		var c: Dictionary = w.condition["is"]
		match c.kind:
			"travel":
				if gone < 5.0:   # ours: a longer step is no walk (he was set down elsewhere)
					_sum(w, gone)
			"still", "unhurt", "unspent":
				if float(_t[c.kind]) >= float(c.amount) - 0.0001:
					w.sum += dt
					if float(w.sum) >= float(c.amount):
						w.sum = 0.0
						w.have += float(w.condition.amount)
				else:
					w.sum = float(c.amount)   # the first comes as soon as the time is full
			"store":
				w.sum += dt
				if float(w.sum) >= float(c.amount):
					w.sum -= float(c.amount)
					w.store = minf(float(c.most), float(w.store) + float(w.condition.amount))
			"injured":
				var low: bool = part > 0.0 and fight.stats.fight_state(0.0, 0, 1.0, part).own_low
				if low and not w.low and float(w.rest) <= 0.0:
					w.rest = float(c.rest)
					w.have += float(w.condition.amount)
				w.low = low
		var asked := maxf(1.0, float(w.effect.amount))
		if float(w.have) >= asked and float(w.wait) <= 0.0:
			var over := String(w.effect.get("over", ""))
			var much := float(w.have) / asked if over in ["amount", "seconds", "stacks"] else 1.0
			w.have = float(w.have) - asked if over == "store" else 0.0
			w.wait = float(w.effect.wait)
			print("combat: the runes %s, x%.2f (%s): %s" % [w.name, much, over, ", ".join(PackedStringArray((w.effect.lines as Array).map(func(l): return "%s %.3f" % [l.what, float(l.v)])))])
			fight.powers.begin(fight.stats, w.key, w.effect.lines, much, over)
