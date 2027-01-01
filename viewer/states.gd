# What a blow leaves on a body, a monster's or the hero's: crowd control, chill, vulnerability and damage over time.
# One mechanism for both: the states stand in the body's own dictionary under "states" (ambient.gd's entry of an
# actor; combat.gd's `on_hero` for the hero). combat.gd lays them, tells the time and asks what they forbid.
# From the game:
#   the kinds are the bits of PowerDefinition.arBuffs[].tCrowdControl.dwCCFlags; the same number is the place in
#       globals (1360) arCrowdControlEffects and the "CC Type" of the attributes (Damage_Percent_Bonus_Vs_CC_Target#2);
#   globals: flMinChillSlowAmount, flMaxChillSlowAmount, flChillDuration, flFrozenDuration, flVulnerableDamageBonus,
#       flVulnerableDurationSeconds; the most a body is slowed: the attribute table's Movement_Scalar_Reduction_Total;
#   ActorDefinition.ptMonsterData.dwCCImmunityFlags: the kinds a monster takes no harm of;
#   what each kind does: the game's PowerKeywords ("Dazed enemies cannot attack or use Skills but are still able to
#       move", "Repeatedly Chilling an enemy will Freeze it", "Frozen enemies cannot move or attack").
#   PowerDefinition.arCCInfo, one entry for each kind by its number (14, as arCrowdControlEffects): tUsableDuringCC, the skill can be
#       used while it holds him; tBreaksCC, it goes when the skill is used; tImmuneToCCDuring, it does not take hold while he does it.
# HYPOTHESIS: chill adds up to 1 and then freezes; between, it slows from the least to the most by its amount; of
#   several slows the greatest counts; the longer of two states of one kind stays; a frozen body is no longer chilled.
# OURS: fight.dot_tick, how often damage over time falls; a feared one stands without attacking (it does not flee).
# A boss is not held by them: they fill his stagger (stagger.gd).
# NOT COUNTED: knock back and pulls, tether.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")

const SLOW := 0
const TAUNT := 4                      # it goes for the one who laid it (combat.gd _foe_of); only a mercenary's are laid on him (mercenaries.gd)
const WEAKENED := 5
const CHILL := 9
const FREEZE := 10
const VULNERABLE := 100               # no kind of the game's: a place of its own
const NAMES := {0: "slowed", 1: "immobilized", 2: "stunned", 4: "taunted", 5: "weakened", 7: "dazed", 9: "chilled", 10: "frozen", 11: "knocked down", 13: "feared"}
const NO_STEP := [1, 2, 10, 11, 13]
const NO_ACT := [2, 7, 10, 11, 13]


## What a power says of the controls: {"usable", "breaks", "immune"}, each the bits of the kinds. `value`: text -> number or null.
static func words_of(power: Dictionary, value: Callable) -> Dictionary:
	var out := {"usable": 0, "breaks": 0, "immune": 0}
	var by: Array = power.get("arCCInfo", []) if power.get("arCCInfo") is Array else []
	for kind in by.size():
		if not (by[kind] is Dictionary):
			continue
		for w in [["usable", "tUsableDuringCC"], ["breaks", "tBreaksCC"], ["immune", "tImmuneToCCDuring"]]:
			var f = by[kind].get(w[1])
			var text := String(f.get("formula", "")).strip_edges() if f is Dictionary else ""
			if text in ["", "0"]:
				continue
			var v = 1.0 if text == "1" else value.call(text)
			if v != null and float(v) != 0.0:
				out[w[0]] |= 1 << kind
	return out


## Whether a power with these words can be used by one so held.
static func lets(on: Dictionary, words: Dictionary) -> bool:
	return not words.is_empty() and on.has("states") and (on.states.kinds as Dictionary).keys().all(func(k): return int(k) >= 32 or int(words.usable) & (1 << int(k)))


## Whether a monster may begin this blow or cast as it is held: by the power's words (fight.cc_by_power); without words by NO_ACT.
static func may_use(on: Dictionary, words: Dictionary) -> bool:
	if not on.has("states"):
		return true
	if int(words.get("usable", 0)) == 0 or not Rules.flag("fight.cc_by_power", true):
		return not quiet(on)
	return lets(on, words)


## The kinds of `mask` go from him; which went.
static func shake_off(on: Dictionary, mask: int) -> Array:
	var gone: Array = (on.states.kinds as Dictionary).keys().filter(func(k): return int(k) < 32 and mask & (1 << int(k))) if on.has("states") else []
	for k in gone:
		on.states.kinds.erase(k)
	return gone


static func _has(on: Dictionary, kind: int) -> bool:
	return on.has("states") and on.states.kinds.has(kind)


static func _any(on: Dictionary, kinds: Array) -> bool:
	return on.has("states") and kinds.any(func(k): return on.states.kinds.has(k))


static func held(on: Dictionary) -> bool:
	return _any(on, NO_STEP)


static func quiet(on: Dictionary) -> bool:
	return _any(on, NO_ACT)


static func stunned(on: Dictionary) -> bool:
	return _has(on, 2)


## The damage that those over time will still do.
static func owed(on: Dictionary) -> float:
	var out := 0.0
	if on.has("states"):
		for key in on.states.dots:
			var d: Dictionary = on.states.dots[key]
			out += float(d.owed) + float(d.each) * int(d.stacks) * maxf(0.0, float(d.left))
	return out


static func taunted(on: Dictionary) -> bool:
	return _has(on, TAUNT)


static func frozen(on: Dictionary) -> bool:
	return _has(on, FREEZE)


## The share of its speed a body keeps.
static func pace(on: Dictionary, numbers: Dictionary) -> float:
	if not on.has("states"):
		return 1.0
	var less := 0.0
	if _has(on, SLOW):
		less = float(on.states.kinds[SLOW].v)
	if _has(on, CHILL):
		less = maxf(less, lerpf(float(numbers.chill_least), float(numbers.chill_most), clampf(float(on.states.kinds[CHILL].v), 0.0, 1.0)))
	return 1.0 - clampf(less, 0.0, float(numbers.slow_most))


## What the lines of powers and affixes may ask of the body (stats.gd _is): "cc" any control, "cc<kind>", "dot" any
## damage over time, "dot<element>", "vulnerable".
static func of(on: Dictionary) -> Dictionary:
	var out := {}
	if not on.has("states"):
		return out
	for k in on.states.kinds:
		if int(k) == VULNERABLE:
			out["vulnerable"] = true
		else:
			out["cc%d" % int(k)] = true
			out["cc"] = true
	for key in on.states.dots:
		out["dot"] = true
		out["dot%d" % int(on.states.dots[key].type)] = true
	return out


static func _room(on: Dictionary) -> Dictionary:
	if not on.has("states"):
		on["states"] = {"kinds": {}, "dots": {}}
	return on.states


## A state of `kind` for `seconds`; `v`: how much, for a slow and a chill. The kinds it has laid (a chill that
## fills lays a freeze), [] when the body is immune.
static func lay(on: Dictionary, kind: int, seconds: float, v: float, immune: int, numbers: Dictionary) -> Array:
	if seconds <= 0.0 or (kind < 32 and immune & (1 << kind)):
		return []
	if kind == CHILL and _has(on, FREEZE):
		return []
	var to := _room(on)
	var now: Dictionary = to.kinds.get(kind, {"left": 0.0, "v": 0.0})
	now.left = maxf(float(now.left), seconds)
	now.v = float(now.v) + v if kind == CHILL else maxf(float(now.v), v)
	to.kinds[kind] = now
	if kind == CHILL and float(now.v) >= 0.9999:
		if not (immune & (1 << FREEZE)):
			to.kinds.erase(CHILL)
			return [CHILL] + lay(on, FREEZE, float(numbers.freeze_seconds), 0.0, immune, numbers)
		now.v = 1.0
	if kind == FREEZE:
		to.kinds.erase(CHILL)
	return [kind]


## Damage over time: `each` a second for `seconds`, of the element `type`. The same `key` again begins its time anew,
## with one stack more up to `most`.
static func burn(on: Dictionary, key: String, each: float, seconds: float, type: int, most: int, source := {}) -> void:
	if each <= 0.0 or seconds <= 0.0:
		return
	var to := _room(on)
	var now: Dictionary = to.dots.get(key, {"stacks": 0, "owed": 0.0, "next": maxf(0.05, Rules.num("fight.dot_tick", 0.5))})
	now.merge({"each": each, "left": seconds, "type": type, "stacks": mini(int(now.stacks) + 1, maxi(1, most)), "source": source}, true)
	to.dots[key] = now


## Time goes on. The damage that falls now: [{damage, type, source}].
static func tick(on: Dictionary, dt: float) -> Array:
	var out := []
	if not on.has("states"):
		return out
	for k in on.states.kinds.keys():
		on.states.kinds[k].left -= dt
		if float(on.states.kinds[k].left) <= 0.0:
			on.states.kinds.erase(k)
	for key in on.states.dots.keys():
		var d: Dictionary = on.states.dots[key]
		var lasts := minf(dt, float(d.left))
		d.left -= dt
		d.next -= dt
		d.owed += float(d.each) * int(d.stacks) * lasts
		if float(d.left) <= 0.0:
			on.states.dots.erase(key)
		if float(d.next) <= 0.0 or float(d.left) <= 0.0:
			out.append({"damage": float(d.owed), "type": int(d.type), "source": d.source})
			d.owed = 0.0
			d.next = maxf(0.05, Rules.num("fight.dot_tick", 0.5))
	if on.states.kinds.is_empty() and on.states.dots.is_empty():
		on.erase("states")
	return out


## What part of its damage one still deals.
static func weakened(on: Dictionary) -> float:
	return 1.0 - clampf(float(on.states.kinds[WEAKENED].v), 0.0, 1.0) if _has(on, WEAKENED) else 1.0


static func clear(on: Dictionary) -> void:
	on.erase("states")
