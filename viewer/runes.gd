extends RefCounted
## Runes and the words two of them make in one thing's sockets.
##
##   Runes.part(items, sno) -> String           "condition" | "effect" | "" (no rune)
##   Runes.info(items, sno) -> Dictionary       {sno, part, name, text, phrase, overflow, amount, value, wait, rarity, power}
##   Runes.word(items, thing) -> Dictionary     {condition, effect} of the thing's runes ({} each when it has none)
##   Runes.words(items, things) -> Array        the finished words of the worn things: [{condition, effect, active}]
##   Runes.why_not(items, thing, level)         "" | "one_socket" | "level"
##   Runes.lines(items, thing), Runes.own_lines(items, sno)   the description's lines, of the thing and of the rune
##   Runes.draw(items, level, rng)              a rune a kill leaves, {} when none
##
## From the records: a rune is an item of the type ConditionRune or EffectRune (group 98). dwRunicPowerAmount is
## the offering a condition gives and an effect asks for (UIToolTips RuneUnsocketedCondition, RuneUnsocketedEffect),
## snoRunePower the power, eRuneRarity its rarity, flICDOverrideSeconds the effect's wait. The pair has to lie in one
## thing with two sockets and two words at most work at once (UIToolTips SocketableConditionRune); of each rune one
## may be worn (ArmoryRuneLoadError). The level runes open at is the condition RunesUnlocked's.
## HYPOTHESIS: {s1} of a rune's text is flDynamicRuneValue; the two numbers of a word's name are the offering given
## and asked for; a thing takes one rune of each part.

const Rules = preload("res://viewer/rules.gd")
const GameText = preload("res://viewer/game_text.gd")
const GROUP_ITEM_TYPES := 98
const TEXT_TOOLTIPS := 4280                  # string list UIToolTips
const PARTS := {"ConditionRune": "condition", "EffectRune": "effect"}
const UNLOCKED := 2088842                    # condition RunesUnlocked: PlayerLevelSubcondition.nLevel
const ACTIVE_WORDS := 2                      # said by the text SocketableConditionRune, in no field
const ADVANCED := {"{if:ADVANCED_TOOLTIP}": "", "{/if}": ""}   # OURS: what the game keeps for its longer tooltip is always shown

static var _lock := Mutex.new()              # the worker draws a kill's rune while a tooltip asks
static var _infos := {}                      # item SNO -> info(), {} for no rune
static var _all: Array = []                  # every rune's item SNO
static var _level := -1


static func part(items, sno: int) -> String:
	return String(info(items, sno).get("part", ""))


static func info(items, sno: int) -> Dictionary:
	if sno <= 0:
		return {}
	_lock.lock()
	var known = _infos.get(sno)
	_lock.unlock()
	if known == null:
		var it: Dictionary = items.item(sno)
		var kind := String(items._record(int(it.get("type", 0))).get("name", "")) if not it.is_empty() else ""   # (kept since item())
		var d := {}
		var r: Dictionary = it.get("record", {})
		# "a random rune" (what a cache gives) has the type and no power
		if PARTS.has(kind) and int(items._ref(r.get("snoRunePower"))) > 0:
			var condition: bool = PARTS[kind] == "condition"
			var value := float(r.get("flDynamicRuneValue", 0.0))
			d = {"sno": sno, "part": PARTS[kind], "name": String(it.name), "amount": int(r.get("dwRunicPowerAmount", 0)),
				"value": value, "wait": float(r.get("flICDOverrideSeconds", 0.0)), "rarity": int(r.get("eRuneRarity", 0)),
				"season": not ((r.get("tRequirementsToBeActive", {}) as Dictionary).get("arSeasons", []) as Array).is_empty(),
				"power": int(items._ref(r.get("snoRunePower"))),
				"text": String(items.storage.text(sno, "RuneDescription")).replace("{s1}", _num(items, value)),
				"phrase": String(items.storage.text(sno, "RunewordPhrasePrefix" if condition else "RunewordPhraseSuffix")),
				"overflow": "" if condition else String(items.storage.text(sno, "RuneOverflowBehavior"))}
		_lock.lock()
		_infos[sno] = d
		_lock.unlock()
		known = d
	return known


static func _num(items, v: float) -> String:
	return String(items._num(snappedf(v, 0.01))).replace(".", Rules.text("items.decimal_mark", ","))


# A word's name is the effect's noun and the condition's word beside it: an adjective ("[ms]..[fs]..") takes the
# noun's form, named by the noun's own mark; a noun without one takes the first.
static func _phrases(c: Dictionary, e: Dictionary) -> Array:
	var form := ""
	if String(e.phrase).begins_with("[") and String(e.phrase).contains("]"):
		form = String(e.phrase).get_slice("]", 0).substr(1)
	return [GameText.plain(c.phrase, {"form": form} if form != "" else {}), GameText.plain(e.phrase)]


static func unlock_level(items) -> int:
	if _level < 0:
		_level = maxi(0, _find_level(items._record(UNLOCKED)))
	return _level


static func _find_level(v) -> int:
	if v is Dictionary:
		if v.has("nLevel"):
			return int(v.nLevel)
		v = v.values()
	if v is Array:
		for x in v:
			var n := _find_level(x)
			if n >= 0:
				return n
	return -1


static func why_not(items, thing: Dictionary, level: int) -> String:
	if int(thing.get("sockets", 0)) < 2:
		return "one_socket"
	return "level" if level < unlock_level(items) else ""


static func word(items, thing: Dictionary) -> Dictionary:
	var out := {"condition": {}, "effect": {}}
	for g in thing.get("gems", []):
		var d := info(items, int(g))
		if not d.is_empty() and (out[d.part] as Dictionary).is_empty():
			out[d.part] = d
	return out


## The words of the things, in their order. Not active: past the second, or with a rune an earlier one has.
static func words(items, things: Array) -> Array:
	var out: Array = []
	var seen := {}
	var active := 0
	for thing in things:
		var w := word(items, thing)
		if w.condition.is_empty() or w.effect.is_empty():
			continue
		w["active"] = active < ACTIVE_WORDS and not seen.has(w.condition.sno) and not seen.has(w.effect.sno)
		if w.active:
			active += 1
			seen[w.condition.sno] = true
			seen[w.effect.sno] = true
		out.append(w)
	return out


static func _tip(items, label: String, values := {}) -> String:
	var s := String(items._text(TEXT_TOOLTIPS, label))
	for k in ADVANCED:
		s = s.replace(k, ADVANCED[k])
	for k in values:
		s = s.replace(k, str(values[k]))
	return s


## The runes in a thing: the word's name and what its two runes say, or a lone rune and what it lacks.
static func lines(items, thing: Dictionary) -> Array:
	var w := word(items, thing)
	var c: Dictionary = w.condition
	var e: Dictionary = w.effect
	if c.is_empty() and e.is_empty():
		return []
	if c.is_empty():
		return [_tip(items, "RuneMissing_Condition", {"{s1}": e.name}), e.text]
	if e.is_empty():
		return [_tip(items, "RuneMissing_Effect", {"{s1}": c.name}), c.text]
	var said := _phrases(c, e)
	var out: Array = [_tip(items, "RunewordNameWithPhrases", {"{s1}": c.name, "{s2}": e.name, "{s3}": c.amount, "{s4}": e.amount, "{s5}": said[0], "{s6}": said[1]}), c.text, e.text]
	if e.overflow != "":
		out.append(_tip(items, "RuneOverflowDescription", {"{s1}": e.overflow}).strip_edges())
	return out


## The rune by itself: what it does, its offering, the wait, where it goes.
static func own_lines(items, sno: int) -> Array:
	var d := info(items, sno)
	if d.is_empty():
		return []
	var effect: bool = d.part == "effect"
	var out: Array = [d.text, _tip(items, "RuneUnsocketedEffect" if effect else "RuneUnsocketedCondition", {"[RunicPowerDataValue()]": d.amount})]
	if effect and d.wait > 0.0:
		out.append(_tip(items, "RuneInternalCooldown", {"{s1}": _num(items, d.wait)}))
	out.append(_tip(items, "SocketableEffectRune" if effect else "SocketableConditionRune"))
	return out


## Every rune's item, once the list of all items is there (items.index_ready()).
static func all(items) -> Array:
	if _all.is_empty() and items.index_ready():
		var types := {}
		for t in items.storage.toc_entries(GROUP_ITEM_TYPES):
			if PARTS.has(String(t.name)):
				types[int(t.id)] = true
		var made: Array = []
		for e in items._index:
			if types.has(int(e[1])) and part(items, int(e[0])) != "":
				made.append(int(e[0]))
		made.sort()
		_all = made                              # whole, for the other thread
	return _all


## OURS (the server's in the game): how often a kill leaves a rune, and how much rarer each rarity is.
static func draw(items, level: int, rng: RandomNumberGenerator) -> Dictionary:
	if rng.randf() >= Rules.num("loot.rune_chance", 0.03) or level < unlock_level(items) or all(items).is_empty():
		return {}
	var share := Rules.num("loot.rune_rarity_share", 0.35)
	for attempt in 100:
		var sno := int(_all[rng.randi_range(0, _all.size() - 1)])
		# a season's runes (tRequirementsToBeActive.arSeasons) are left out: no season runs here, as in items.gd
		if not info(items, sno).season and rng.randf() <= pow(share, int(info(items, sno).rarity)):
			return items.roll(sno, level, 0)
	return {}
