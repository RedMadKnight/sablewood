# Whom a skill calls to the hero's side: how many, for how long, how many at most, with what they strike.
# From the game:
#   the skill's description (Power_<name>, "desc"): "Summon [SF_53] Ancients ... for {SF_0} seconds", "Passive: Raise a Golem that
#       attacks for {payload:TOOLTIP_MELEE} damage", "up to a maximum of {SF_3} mages"; the name of a payload is its dwID's word;
#   the actors: the game's list of dependencies (depends.gd) has them under the skill or its linked passive power
#       (PowerDefinition.arLinkedPassivePowers), each with ptMonsterData and a side that is not a foe's; the wolves and the skeletal
#       warriors are found the other way: their AI names the skill, or their anim sets have a power the skill depends on.
# HYPOTHESIS: what stands under the passive power goes with him while the skill is on the bar, what stands under the skill itself comes
#   when it is used; several actors under one skill are its shapes, but when the text calls as many as there are (the three Ancients).
#   An actor named "..._UpgradeC" is the shape with that upgrade.
# NOT COUNTED: one that charges and bursts at once (no time told), those a kill calls ("Killing <n> enemies ... to summon"), "Casting
#   <this> summons an additional ..." (the Warlock's Vanguard).
extends RefCounted

const GameText = preload("res://viewer/game_text.gd")
const Depends = preload("res://viewer/depends.gd")
const VERBS := "\\b(?:summon|raise|conjure|spew|spirit emerges)\\b"
const SHAPE := "(?i)_(upgrade[a-z0-9])$"

static var _made := {}
static func _rx(p: String) -> RegEx:
	if not _made.has(p):
		_made[p] = RegEx.create_from_string(p)
	return _made[p]


## A description in small letters, its numbers as "<0>", "<1>" ...: [text, [the numbers as written]].
static func plain_of(raw: String) -> Array:
	var numbers := []
	var s := _rx("\\{(?:/?[cub](?:_\\w+)?|c:\\w+|icon[^}]*)\\}").sub(raw, "", true).replace("\r", "")
	s = _rx("\\s*\\n\\s*(?=seconds)").sub(s, " ", true)
	var plain := ""
	var from := 0
	for m in _rx("\\[+[^\\]]*\\]+|\\{[^}]*\\}").search_all(s):
		plain += s.substr(from, m.get_start() - from) + "<%d>" % numbers.size()
		numbers.append(m.get_string())
		from = m.get_end()
	return [(plain + s.substr(from)).to_lower(), numbers]


## `raw`: a skill's English description with its conditions answered; `shown`: a number as written -> its formula (power_lines.gd _shown).
## [{passive, count, seconds, most, every (formulas, "" when not told), grows (s, one more each), blows: [payload dwIDs], dots: [buff dwIDs],
##   mimic (formula: a share of the hero's own blows), command (true: it calls nobody, those there are sent at a foe)}]
static func read(raw: String, shown: Callable) -> Array:
	var out := []
	var got_of := plain_of(raw)
	var plain: String = got_of[0]
	var numbers: Array = got_of[1]
	var said := func(m: RegExMatch) -> String: return String(shown.call(numbers[int(m.get_string(1))])) if m != null else ""
	var named := func(text: String, kind: String) -> Array:
		var got := []
		for m in _rx("<(\\d+)>").search_all(text):
			var n := _rx("(?i)\\{%s:([^}]+)\\}" % kind).search(numbers[int(m.get_string(1))])
			if n != null:
				got.append(GameText.token_hash(n.get_string(1)))
		return got
	var most: String = said.call(_rx("up to (?:a maximum of )?<(\\d+)>").search(plain))
	for paragraph in plain.split("\n"):
		var p := paragraph.strip_edges()
		if _rx("^(?:casting|killing)\\b").search(p) != null or _rx("^[a-z ]+:\\s*<\\d+>").search(p) != null:
			continue
		var passive := p.begins_with("passive")
		var verb := _rx(VERBS).search(p)
		if verb == null or p.contains("to summon"):
			if _rx("\\bcommand (?:your|\\w+'?\\w*)\\b").search(p) != null and not passive:
				out.append({"command": true, "blows": named.call(p, "payload"), "dots": []})
			elif passive:
				out.append({"passive": true, "unsaid": true, "count": "", "seconds": "", "most": "", "every": "", "blows": named.call(p, "payload"), "dots": named.call(p, "dot")})
			continue
		var one := {"passive": passive, "blows": named.call(p, "payload"), "dots": named.call(p, "dot"), "most": most, "label": " ".join(numbers.filter(func(n): return n.contains("payload:"))).to_lower()}
		one["count"] = said.call(_rx("\\b(?:summon|raise|conjure|spew) (?:an? )?<(\\d+)>").search(p))
		var lasts := _rx("\\blasts? for <(\\d+)>\\s+seconds").search(p)
		one["seconds"] = said.call(lasts if lasts != null else _rx("\\bfor <(\\d+)>\\s+seconds").search(p)) if not passive else ""
		one["every"] = said.call(_rx("\\bevery <(\\d+)> seconds?").search(p))
		var grows := _rx("\\bevery (\\d+) seconds?").search(p)
		if grows != null and most != "":
			one["grows"] = float(grows.get_string(1))
		one["mimic"] = said.call(_rx("mimics your actions.*?deals <(\\d+)> of your damage").search(p))
		if passive or one.seconds != "" or most != "":
			out.append(one)
	var calls := out.filter(func(o): return not o.has("command") and not o.has("unsaid"))
	if calls.size() == 1 and not calls[0].passive:      # (the Ancients' blows are told below, a line for each)
		calls[0].blows = named.call(plain, "payload")
	return out


## The actors a skill may call: [{actor, name, passive (under its linked passive power), ai}]. `near`: Callable() -> the actors of its class
## [[actor, name]], asked for when the list of dependencies names none.
## "for {buffduration:X} seconds. Whenever you Cast, trigger a random Skill:" and a list of names: {seconds, names (small letters)}; {} for none.
static func triggers(raw: String, shown: Callable) -> Dictionary:
	var got := plain_of(raw)
	var m := _rx("for <(\\d+)>\\s*(?:\\|4second:seconds;|seconds?)\\.\\s*whenever you cast, trigger a random skill:([\\s\\S]*)").search(got[0])
	if m == null:
		return {}
	var names := []
	for line in m.get_string(2).split("\n"):
		var name := _rx("<\\d+>").sub(line, "", true).strip_edges()
		if name == "":
			if not names.is_empty():
				break
			continue
		names.append(name)
	return {"seconds": String(shown.call(got[1][int(m.get_string(1))])), "names": names} if not names.is_empty() else {}


static func actors(storage, sno: int, p: Dictionary, near: Callable) -> Array:
	var out := []
	var linked := []
	for l in p.get("arLinkedPassivePowers", []):
		if l is Dictionary:
			linked.append(int(l.get("sno", -1)))
	for f in [sno] + linked:
		for a in Depends.actors_of(storage, f):
			var one := _one(storage, a)
			if not one.is_empty():
				out.append(one.merged({"passive": f != sno}))
	if not out.is_empty():
		return out
	var asks: Array = Depends.powers_of(storage, sno)
	for a in near.call():
		var one := _one(storage, int(a[0]))
		if one.is_empty():
			continue
		var by_ai: Dictionary = Depends.ai_powers(storage, one.ai)
		if by_ai.has(sno) or linked.any(func(l): return by_ai.has(l)) or _sets_have(storage, one.sets, asks):
			out.append(one.merged({"passive": false, "guessed": true}))
	return out


static func _sets_have(storage, sets: Array, powers: Array) -> bool:
	for id in sets:
		var r = JSON.parse_string(storage.record_json(id))
		for e in r.get("ptPowerEntryList", []) if r is Dictionary else []:
			if e is Dictionary and e.get("snoPower") is Dictionary and int(e.snoPower.get("sno", -1)) in powers:
				# (GetHit, Death and the like are in everyone's sets: a power of the skill's own has the actor's name in it)
				if String(e.snoPower.get("name", "")).to_lower().begins_with(String(storage.sno_info(int(id)).get("name", "?")).to_lower()):
					return true
	return false


# {} for what is no fighter: without monster data, a thing without a body and without a will (Warlock_Demon_Proxy), a player's look.
static func _one(storage, actor: int) -> Dictionary:
	var r = JSON.parse_string(storage.record_json(actor)) if actor > 0 else null
	var md = r.get("ptMonsterData") if r is Dictionary else null
	if not (md is Array) or md.is_empty() or not (md[0] is Dictionary) or (md[0].get("arForcedMonsterTags", []) as Array).is_empty():
		return {}
	var ai: Array = (md[0].get("arAIBehaviors", []) as Array).filter(func(b): return b != null).map(func(b): return int(b))
	var app := String(r.snoAppearance.get("name", "")) if r.get("snoAppearance") is Dictionary else ""
	if ai.is_empty() and app == "Emitter":
		return {}
	return {"actor": actor, "name": String(storage.sno_info(actor).get("name", "")), "ai": ai, "bare": app in ["Emitter", "MrHardpoint"],
		"sets": (r.get("arAnimSets", []) as Array).filter(func(x): return x is Dictionary).map(func(x): return int(x.get("sno", -1)))}


## Which of `who` come for one entry: actor SNOs, each once. `count`: how many it calls; `has`: Callable(name of an upgrade) -> bool;
## `label`: the words of the payloads its text names ("tooltip_shadow").
static func chosen(who: Array, passive: bool, count: int, has: Callable, label: String) -> Array:
	var of := who.filter(func(w): return bool(w.passive) == passive)
	if passive and of.is_empty():
		of = who
	var plain := []
	for w in of:
		var m := _rx(SHAPE).search(w.name)
		if m == null:
			plain.append(w)
		elif has.call(m.get_string(1)):
			return [int(w.actor)]
	if plain.is_empty():
		return []
	if count > 1 and plain.size() == count and not plain[0].has("guessed"):
		return plain.map(func(w): return int(w.actor))
	for w in plain:
		var word := String(w.name).to_lower().get_slice("_", String(w.name).count("_"))
		if word.length() > 3 and label.contains(word):
			return [int(w.actor)]
	return [int(plain[0].actor)]
