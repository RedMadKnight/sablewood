# States of the hero that lines of his things ask for: the form he is in, Berserking, the powers he is under; the speed a skill, an evade
# or a dodge gives him; and what of his holds a foe (a trap, a curse). combat.gd calls it (`used`, `evaded`, `dodged`, `tick`, `into`).
#
# From the game:
#   the form a skill is used in    its tags Druid_Skill_Default_Shapeshift_Human, _Bear, _Wolf (PowerDefinition.arSkillTags; an upgrade may
#       change them, skill_remaps.gd); "Versatile Skills may be cast in any form" (string list SkillTags): those have none of the three;
#   their numbers                  the parameter "Shapeshift Form" of the lines: 0 on Damage_While_Human, 1 on the set seal's Damage_Werebear,
#       2 on its Damage_Werewolf (AffixDefinition);
#   what a form gives              the power Druid_Shapeshifting_Passive, ptScriptFormulas by their places (FORM_GIVES); which is which say
#       the texts Druid_Shapeshift_Tooltip_<form>_DynamicDescription;
#   Berserking                     the power Barbarian_Proc_Berserk: SF_0 how long, SF_1 the speed, SF_2 the damage (so the text
#       Keyword_Berserk_DynamicDescription); Barb_Berserking_* : what more it gives; the lines "Damage while Berserking" name that power;
#   "Damage while War Cry ..."     Damage_Percent_Bonus_While_Affected_By_Power#<power>;
#   "Damage to Trapped", "Cursed"  Damage_Percent_Bonus_To_Targets_Affected_By_Skill_Tag#<tag>, and Damage_Percent_Reduction_From_Targets_With_Skill_Tag;
#   the speed after something      the lines' texts (AttributeDescriptions): "Mobility Skills Grant +n% Movement Speed for 2 seconds" ...: the
#       seconds are the number in the text.
# HYPOTHESIS: he keeps a form until he uses a skill of another; one with such skills on his bar begins as a human; the wolf's attack speed is
#   SF_4 (0.2, as the plain text says; the other text names SF_0, 0.15); his life changes with the bear's by its share; a second Berserking
#   begins its time anew; a foe is under a skill's tag while its place or its curse holds it, and as long as what it laid there lasts.
# NOT COUNTED: the cast speed of Barb_Berserking_CastSpeed (no cast is told from an attack here), what single powers add to Berserking.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const States = preload("res://viewer/states.gd")
const GameText = preload("res://viewer/game_text.gd")
const HeroEffects = preload("res://viewer/hero_effects.gd")

const NO_FORM := -1
const HUMAN := 0
const BEAR := 1
const WOLF := 2
const FORM_TAGS := {"Druid_Skill_Default_Shapeshift_Human": HUMAN, "Druid_Skill_Default_Shapeshift_Bear": BEAR, "Druid_Skill_Default_Shapeshift_Wolf": WOLF}
const FORMS := "Druid_Shapeshifting_Passive"
# a form -> what it gives: [the sums' word, the place of its formula, whether a part]
const FORM_GIVES := {HUMAN: [["cooldown", 0, false], ["regen", 1, true]], WOLF: [["move", 3, false], ["speed", 4, false]], BEAR: [["reduction", 6, false], ["life", 7, true]]}
# a form -> the lines of his things that hold in it: [attribute, the sums' word, whether a part]
const FORM_LINES := {HUMAN: [["Druid_HumanForm_Armor", "armor", false], ["Druid_HumanForm_MovementSpeed", "move", false]],
	WOLF: [["Druid_Werewolf_MovementSpeed", "move", false], ["Werewolf_Armor_Percent", "armor", true]], BEAR: [["Werebear_Armor_Percent", "armor", true]]}
const FORM_KEY := "skill:form"           # ("skill:": power_events.gd keeps those when he changes his things)
const BERSERK := "Barbarian_Proc_Berserk"
const BERSERK_KEY := "skill:berserk"
const TRAP := "Skill_Trap"
const MOBILITY := "Skill_Mobility"
const DEFENSIVE := "Skill_Primary_Defensive"

var form := NO_FORM
var _told := []            # [form, worn_times] as its lines were begun
static var _tags := {}     # name -> hash


static func tag(name: String) -> int:
	if not _tags.has(name):
		_tags[name] = GameText.token_hash(name) & 0xFFFFFFFF
	return _tags[name]


static func has_tag(use: Dictionary, name: String) -> bool:
	return (use.get("tags", []) as Array).has(tag(name))


## The form a skill is used in; NO_FORM for one that asks for none.
static func form_of(use: Dictionary) -> int:
	for n in FORM_TAGS:
		if has_tag(use, n):
			return FORM_TAGS[n]
	return NO_FORM


func clear() -> void:
	form = NO_FORM
	_told = []


# ---- the form ---------------------------------------------------------------------------------

func tick(c) -> void:
	now(c)
	if c.hero == null or not ("skills" in c.hero) or not Rules.flag("fight.forms", true):
		if form != NO_FORM:
			_change(c, NO_FORM)
		return
	var any: bool = (c.hero.skills as Array).any(func(u): return u is Dictionary and form_of(u) != NO_FORM)
	if any != (form != NO_FORM):
		_change(c, HUMAN if any else NO_FORM)
	elif form != NO_FORM and (_told != [form, c.stats.worn_times] or not c.powers.runs(FORM_KEY)):
		_change(c, form)


## What holds of the hero himself, for the powers that ask "while ..." (stats.gd own_now). HYPOTHESIS: Fortified is he whose Fortify is at least
## his life, as for the thorns of one Fortified (hero_effects.gd).
func now(c) -> void:
	var out := {}
	if form != NO_FORM:
		out["own_form:%d" % form] = true
		if form != HUMAN:
			out["own_shapeshifted"] = true
	if c.powers.runs(BERSERK_KEY):
		out["own_berserk"] = true
	if c.hero != null and "life" in c.hero and float(c.stacks.fort) > 0.0 and float(c.stacks.fort) >= float(c.hero.life):
		out["own_fortified"] = true
	for id in c.stacks.heaps:
		if c.stacks.count(id) > 0:
			out["stack:" + String(id)] = c.stacks.count(id)
	for l in c.summons.lots if c.stats.way_acts.any(func(w): return w.has("while")) else []:      # who he called stands: "out:<a tag of the skill>"
		if (l.pets as Array).any(func(p): return p.state == "out"):
			for t in (l.use as Dictionary).get("tags", []):
				out["out:%d" % (int(t) & 0xFFFFFFFF)] = true
	c.stats.own_now = out


func _change(c, to: int) -> void:
	if to != form:
		print("combat: the hero's form is %d, was %d" % [to, form])
	form = to
	_told = [form, c.stats.worn_times]
	c.powers.end(c.stats, FORM_KEY)
	if form != NO_FORM:
		var lines := form_lines(c.stats, form)
		if lines.is_empty():      # (an empty one, so that it is seen to run)
			lines = [{"what": "form", "v": 0.0, "seconds": 0.0}]
		c.powers.begin(c.stats, FORM_KEY, lines)
	c.worn_changed()


static func form_lines(stats, of: int) -> Array:
	var out := []
	var put := func(what: String, v: float, part: bool) -> void:
		if v > 0.0:
			out.append({"what": what, "v": v, "percent": part, "seconds": 0.0})
	var p = _power(stats, FORMS)
	for g in FORM_GIVES.get(of, []) if p != null else []:
		var v = stats._bare_value(p, "SF_%d" % int(g[1]), 1)
		put.call(g[0], float(v) if v != null else 0.0, g[2])
	for l in FORM_LINES.get(of, []):
		put.call(l[1], stats._gives(l[0]), l[2])
	return out


static var _powers := {}      # name -> its record, null for none
static func _power(stats, name: String):
	if not _powers.has(name):
		var id: int = stats.power_named(name)
		if id <= 0:
			return null
		_powers[name] = stats.power_record(id)
	return _powers[name]


# ---- Berserking -------------------------------------------------------------------------------

## He is Berserking, for `seconds` (<= 0: as long as its record says).
static func berserk(c, seconds := 0.0) -> void:
	var p = _power(c.stats, BERSERK)
	if p == null or not Rules.flag("fight.berserking", true):
		return
	var known := {}
	for n in ["Barb_Berserking_MovementSpeed", "Barb_Berserking_Multiplicative_Damage"]:
		known[n] = c.stats._gives(n)
	var value := func(f: String) -> float:
		var v = c.stats._bare_value(p, f, 1, known)
		return float(v) if v != null else 0.0
	seconds = (seconds if seconds > 0.0 else value.call("SF_0")) * (1.0 + c.stats._gives("Per_Skill_Tag_Buff_Duration_Bonus_Percent", tag("Keyword_Berserk")))
	if seconds <= 0.0 or float(c.powers.left(BERSERK_KEY)) >= seconds:
		return
	var lines := [{"what": "damage", "v": value.call("SF_2"), "times": true, "seconds": seconds}, {"what": "move", "v": value.call("SF_1"), "seconds": seconds}]
	for l in [["Barb_Berserking_AttackSpeed", "speed"], ["Barb_Berserking_DamageReduction", "reduction"]]:
		if c.stats._gives(l[0]) > 0.0:
			lines.append({"what": l[1], "v": c.stats._gives(l[0]), "seconds": seconds})
	c.powers.begin(c.stats, BERSERK_KEY, lines)


# ---- speed after a skill, an evade, a dodge ---------------------------------------------------

func used(c, use: Dictionary) -> void:
	var now := form_of(use)
	if now != NO_FORM and now != form and Rules.flag("fight.forms", true):
		_change(c, now)
	if has_tag(use, MOBILITY):
		_after(c, "Mobility_Grants_MovementSpeed", "move")
	if has_tag(use, DEFENSIVE):
		_after(c, "Generic_AttackSpeed_After_Using_Defensive", "speed")


func evaded(c, seconds: float) -> void:
	_after(c, "Evade_Movement_Dodge_Chance", "move")      # (named for a dodge, its text says movement speed)
	_after(c, "Evade_Grants_AttackSpeed", "speed")
	_after(c, "Damage_Reduction_During_Evade", "reduction", seconds)
	var free: float = c.stats._gives("Generic_Evade_Unhindered")
	if free > 0.0 and Rules.flag("fight.speed_after", true):
		c.guard.states.get_or_add("unhindered", {})["evade"] = free


func dodged(c) -> void:
	_after(c, "Attack_Speed_Bonus_On_Dodge", "speed", c.stats._gives("Attack_Speed_Bonus_On_Dodge_Duration"))
	_after(c, "Damage_Bonus_Percent_On_Dodge", "damage", c.stats._gives("Damage_Bonus_Percent_On_Dodge_Duration"))


# `seconds` < 0: the number in the line's text.
func _after(c, line: String, what: String, seconds := -1.0) -> void:
	var v: float = c.stats._gives(line)
	if v <= 0.0 or not Rules.flag("fight.speed_after", true):
		return
	if seconds < 0.0:
		seconds = float(HeroEffects.said(c.stats.storage, line).get("plain", 0.0))
	if seconds > 0.0:
		c.powers.begin(c.stats, "worn:" + line, [{"what": what, "v": v, "seconds": seconds}])


# ---- what the lines of a blow ask (stats.gd damage_factor, let_through) -----------------------

## Puts into `state`: "form"; "affected": the powers the hero is under; "under": the tags of what of his holds `a`.
func into(c, state: Dictionary, a: Dictionary) -> void:
	now(c)
	state["form"] = form
	var by: Array = c.guard.running()
	if c.powers.runs(BERSERK_KEY):
		by.append(c.stats.power_named(BERSERK))
	if not by.is_empty():
		state["affected"] = by
	var under := under_of(a, c.powers.clock)
	if not under.is_empty():
		state["under"] = under


static func under_of(a: Dictionary, now: float) -> Array:
	var out := []
	for k in (a.get("cursed", {}) as Dictionary).values():
		for t in k.use.get("tags", []):
			if not out.has(t):
				out.append(t)
	for k in (a.get("under", {}) as Dictionary).values():
		if float(k.until) > now:
			for t in k.tags:
				if not out.has(t):
					out.append(t)
	return out


## A place of the hero's skill `use` has hold of `a`, for so many seconds.
static func holds(c, a: Dictionary, use: Dictionary, seconds: float) -> void:
	var tags: Array = use.get("tags", [])
	if not tags.is_empty() and seconds > 0.0:
		(a.get_or_add("under", {}) as Dictionary)[int(use.get("power", -1))] = {"tags": tags, "until": c.powers.clock + seconds}


## What the lines for a form, a power he is under and a foe held add to a blow: [added, times].
static func damage(stats, state: Dictionary) -> Array:
	var plain := 0.0
	var k := 1.0
	var of := int(state.get("form", NO_FORM))
	if of != NO_FORM:
		if of != HUMAN:
			plain += stats._gives("Damage_Percent_Bonus_While_Shapeshifted")
			k *= 1.0 + stats._gives("Multiplicative_Damage_Percent_Bonus_While_Shapeshifted")
		plain += stats._gives("Damage_Percent_Bonus_Per_Shapeshift_Form", of)
		k *= 1.0 + stats._gives("Multiplicative_Damage_Percent_Bonus_Per_Shapeshift_Form", of)
	for p in state.get("affected", []):
		plain += stats._gives("Damage_Percent_Bonus_While_Affected_By_Power", int(p))
	for t in state.get("under", []):
		plain += stats._gives("Damage_Percent_Bonus_To_Targets_Affected_By_Skill_Tag", int(t))
	return [plain, k]


## What such a foe's blow is multiplied by.
static func softens(stats, state: Dictionary) -> float:
	var k := 1.0
	for t in state.get("under", []):
		k *= clampf(1.0 - stats._gives("Damage_Percent_Reduction_From_Targets_With_Skill_Tag", int(t)), 0.0, 1.0)
	return k


# ---- a foe's resistance to being impaired -----------------------------------------------------

## "reduce enemies' Impairment Resistance by 50% for 5 seconds" (a mercenary's talent): how many times as long a control holds it then.
## HYPOTHESIS: the resistance is the part taken off a control's time (CC_Duration_Reduction, "Impairment Reduction"); no record read gives a
## foe any, so it goes below 0 and the control lasts longer by that part.
static func longer(state: Dictionary) -> float:
	var v := 1.0
	for l in state.get("felt", []):
		if l.what == "impaired":
			v += float(l.v)
	return v


static func weaken(c, a: Dictionary, key: String, v: float, seconds: float) -> void:
	c.powers.lay(a, key, [{"what": "impaired", "v": v, "seconds": seconds}])
	print("combat: %d withstands controls %.0f %% less for %.1f s" % [int(a.get("actor", -1)), 100.0 * v, seconds])


## The kinds "a Random Crowd Control Effect" may be. HYPOTHESIS: those that hold or slow one, as States knows them.
static func any_kind(rng: RandomNumberGenerator) -> int:
	var kinds := [States.SLOW, States.CHILL]
	for k in States.NO_STEP + States.NO_ACT:
		if not kinds.has(k):
			kinds.append(k)
	return kinds[rng.randi() % kinds.size()]
