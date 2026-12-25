# What legendary powers give all the time, as lines for the sums of a fight (stats.gd): the powers of things
# (affixes with a text "Desc" of their own), of the legendary paragon nodes and of the glyphs.
#
# From the game:
#   the texts Power_<name> and Affix_<name>, label "Desc", with their numbers written as formulas:
#       "Your {u}Earth{/u} Skills deal [{SF_2}*100|x%|] increased Damage to Elites."
#   PowerDefinition.ptScriptFormulas (SF_n), AffixDefinition.arStaticValues (Affix."Static Value n") and the
#       attributes Affix_Value_1, Affix_Value_2 the affix rolls; GlobalData.arParagonPowerBudgetMultiplier;
#   the names: SkillTags "<tag>_TagName" (the hash of <tag> is the one in PowerDefinition.arSkillTags), the
#       names of the powers in the classes' skill kits (group 39), the records ItemRequirement (group 116).
# No field of a power's record names the attribute it changes or its condition: of the 74 nodes' and 140 glyphs'
# records only the numbers, the lengths and the stacks differ. The rest is the game's code; the description says it.
# HYPOTHESIS: the description is the rule. A sentence is read whole or not at all; one that asks for a state the
#   game here has not (vulnerable, stunned, fortified, "for 5 seconds after ...") is left out.
#   "x%" multiplies, "%" and "+%" add; "x%" on a chance to strike critically multiplies the chance.
# HYPOTHESIS: one power on two things counts once, the greater.
# The texts are read in English, whatever the player's language: once for a version of the game, kept in
# user://index/<version>/powers_r<REVISION>.json, as attribute_table.gd keeps its table.
extends RefCounted

const AttributeTable = preload("res://viewer/attribute_table.gd")
const GameText = preload("res://viewer/game_text.gd")
const Paragon = preload("res://viewer/paragon.gd")

const REVISION := 1                  # raised when this file reads more
const LANGUAGE := "enus"
const POWERS := 29
const KITS := 39
const TEXTS := 42
const AFFIXES := 104
const REQUIREMENTS := 116
const TAGS := "SkillTags"

const ELEMENTS := {"physical": 0, "fire": 1, "lightning": 2, "cold": 3, "poison": 4, "shadow": 5}   # eDamageType
# What the words of a condition ask of the two in the fight (stats.gd fight_state; "|": either).
const WHEN := {"elites": "elite", "elite enemies": "elite", "injured enemies": "low", "healthy enemies": "high",
	"healthy and injured enemies": "low|high", "injured and healthy enemies": "low|high", "enemies that are not healthy": "not_high",
	"close enemies": "near", "nearby enemies": "near", "distant enemies": "far"}
const KIND := {"damage": "damage", "critical strike damage": "crit_damage", "critical strike damage bonus": "crit_damage",
	"critical strike chance": "crit_chance", "critical hit chance": "crit_chance", "attack speed": "speed",
	"damage reduction": "reduction", "armor": "armor", "total armor": "armor", "maximum life": "life",
	"resistance to all elements": "resist", "all resistances": "resist", "all resistance": "resist", "dodge chance": "dodge",
	"block chance": "block", "all stats": "all_stats", "strength": "strength", "intelligence": "intelligence",
	"willpower": "willpower", "dexterity": "dexterity"}
const OF_SKILLS := ["damage", "crit_damage", "crit_chance", "speed"]     # what a line may give to some blows only
# The hero's own numbers, whatever he strikes: the attributes they go to, [a flat number, a percentage].
const PLAIN := {"armor": ["Armor_Bonus", "Armor_Percent"], "life": ["Hitpoints_Max_Bonus", "Hitpoints_Max_Percent_Bonus"],
	"resist": ["Resistance_All_Bonus", "Resistance_All_Bonus_Percent"], "dodge": ["Dodge_Chance_Bonus", "Dodge_Chance_Bonus"],
	"block": ["Block_Chance", "Block_Chance"], "all_stats": ["Plus_All_Stats", "All_Stats_Percent_Bonus"],
	"strength": ["Strength", "Strength_Percent_Bonus"], "intelligence": ["Intelligence", "Intelligence_Percent_Bonus"],
	"willpower": ["Willpower", "Willpower_Percent_Bonus"], "dexterity": ["Dexterity", "Dexterity_Percent_Bonus"]}
const RESIST_ONE := ["Resistance_Bonus", "Resistance_Bonus_Percent"]     # with an element
const EVENT := "\\b(?:when|while|if|after|each|every|per|for|to|against|chance|up|consecutive|consumes?|until|from|during|once|first|but|over)\\b"

var tags := {}       # shown name, small letters -> [the tags' hashes]
var names := {}      # a skill's shown name -> [power SNOs]
var needs := {}      # an ItemRequirement's name -> its SNO


# ---- the file ---------------------------------------------------------------------------------

static var _lock := Mutex.new()


## The file, made when it is not there yet; "" when it cannot be made. On the thread that opens the game: it
## asks the storage for English texts for a while and gives `language` back.
static func path(storage, language: String) -> String:
	_lock.lock()
	var file := "%s/powers_r%d.json" % [AttributeTable.folder(storage), REVISION]
	if not FileAccess.file_exists(file):
		var t0 := Time.get_ticks_msec()
		storage.set_locale(LANGUAGE)
		var made := make(storage)
		storage.set_locale(language)
		if made.is_empty() or not AttributeTable._write(file, JSON.stringify(made)):
			push_warning("powers: no English texts of the game, what legendary powers give is not counted")
			file = ""
		else:
			print("powers: what %d of %d descriptions give, read in %d ms: %s" % [(made.lines as Dictionary).size(), int(made.read), Time.get_ticks_msec() - t0, file])
	_lock.unlock()
	return file


static var _lines := {}      # the file's path -> its lines
## power or affix SNO -> [{what, when, tags, powers, elements, not_tags, not_elements, weapons, times, percent,
## v (the number, for a power) or f (its formula, for an affix)}]. Reads the file only.
static func lines(storage) -> Dictionary:
	var file := "%s/powers_r%d.json" % [AttributeTable.folder(storage), REVISION]
	if not _lines.has(file):
		if not FileAccess.file_exists(file):
			return {}            # not made yet: asked again
		var got = JSON.parse_string(FileAccess.get_file_as_string(file))
		var out := {}
		for id in got.get("lines", {}) if got is Dictionary else {}:
			var list: Array = got.lines[id]
			for l in list:
				for k in ["tags", "not_tags", "powers", "elements", "not_elements", "weapons"]:
					if l.has(k):
						l[k] = (l[k] as Array).map(func(x): return int(x))      # JSON has fractions only
			out[int(id)] = list
		_lines[file] = out
	return _lines[file]


## {"lines": {SNO: [lines]}, "read": descriptions looked at}, {} without English texts.
static func make(storage) -> Dictionary:
	var with := new()
	var ids := {"Power_": {}, "Affix_": {}}
	for e in storage.toc_entries(POWERS):
		ids["Power_"][String(e.name)] = int(e.id)
	for e in storage.toc_entries(AFFIXES):
		ids["Affix_"][String(e.name)] = int(e.id)
	var lists := []
	var tag_list := 0
	for e in storage.toc_entries(TEXTS):
		var n := String(e.name)
		if n == TAGS:
			tag_list = int(e.id)
		elif n.begins_with("Power_") or n.begins_with("Affix_"):
			var id := int((ids[n.left(6)] as Dictionary).get(n.substr(6), 0))
			if id > 0:
				lists.append([id, int(e.id), n.begins_with("Power_")])
	with._read_names(storage, tag_list)
	if with.tags.is_empty():
		return {}
	var globals = JSON.parse_string(storage.record_json(Paragon.GLOBALS))
	var words: Dictionary = {}
	if globals is Dictionary:
		var d = globals.get("ptContent")
		words = Paragon.budget_words(globals if not (d is Array and not d.is_empty() and d[0] is Dictionary) else d[0])
	var out := {}
	var looked := 0
	for l in lists:
		var text := _labelled(storage.texts(l[1]), "desc")
		if text == "":
			continue
		looked += 1
		var got := with.read_text(text)
		if got.is_empty():
			continue
		var r = JSON.parse_string(storage.record_json(l[0]))
		if not (r is Dictionary):
			continue
		var kept := []
		for g in got:
			if l[2]:
				var v = Paragon.value_of(String(g.f), words, r.get("ptScriptFormulas", []))
				if v == null:
					continue
				g.erase("f")
				g["v"] = float(v)
			else:
				g.f = _with_statics(String(g.f), r.get("arStaticValues", []))
			kept.append(g)
		if not kept.is_empty():
			out[l[0]] = kept
	return {"lines": out, "read": looked}


static func _labelled(texts: Dictionary, label: String) -> String:
	for k in texts:
		if String(k).to_lower() == label:
			return String(texts[k])
	return ""


# `Affix."Static Value 0"` (also written Static_Value_0) as its number.
static func _with_statics(f: String, statics: Array) -> String:
	for i in statics.size():
		for s in ["Affix.\"Static Value %d\"", "Affix.\"Static_Value_%d\""]:
			f = f.replace(s % i, "(%s)" % String.num(float(statics[i]), 9))
	return f


func _read_names(storage, tag_list: int) -> void:
	var t: Dictionary = storage.texts(tag_list) if tag_list > 0 else {}
	for k in t:
		if String(k).begins_with("Skill_") and String(k).ends_with("_TagName"):
			_add(tags, GameText.plain(String(t[k])), GameText.token_hash(String(k).trim_suffix("_TagName")))
	for e in storage.toc_entries(KITS):
		var kit = JSON.parse_string(storage.record_json(int(e.id)))
		for s in kit.get("arActiveSkillEntries", []) if kit is Dictionary else []:
			if s is Dictionary and s.get("snoPower") is Dictionary:
				var id := int(s.snoPower.get("sno", -1))
				_add(names, GameText.plain(_labelled(storage.texts(id), "name")), id)
	for e in storage.toc_entries(REQUIREMENTS):
		needs[String(e.name).to_lower()] = int(e.id)


static func _add(to: Dictionary, shown: String, id: int) -> void:
	shown = shown.strip_edges().to_lower()
	if shown == "":
		return
	if not to.has(shown):
		to[shown] = []
	if not to[shown].has(id):
		to[shown].append(id)


# ---- a description ----------------------------------------------------------------------------

static var _rxs := {}
static func _rx(p: String) -> RegEx:
	if not _rxs.has(p):
		_rxs[p] = RegEx.create_from_string(p)
	return _rxs[p]


# The match of the whole of `s`, or null.
static func _all(p: String, s: String) -> RegExMatch:
	return _rx("^(?:%s)$" % p).search(s)


static func _split(p: String, s: String) -> PackedStringArray:
	var out := PackedStringArray()
	var from := 0
	for m in _rx(p).search_all(s):
		out.append(s.substr(from, m.get_start() - from))
		from = m.get_end()
	out.append(s.substr(from))
	return out


## The lines a description gives, each with its number's formula "f".
func read_text(raw: String) -> Array:
	var numbers := PackedStringArray()
	var out := []
	for s in sentences(raw, numbers):
		var got := read(s)
		var kept := []
		for l in got:
			var written := numbers[int(l.n)]
			var f := written.get_slice("|", 0).strip_edges()
			if _rx("SF_\\d|Affix_Value_\\d|Static[ _]Value").search(f) == null:
				kept = []        # an attribute by its name: a plain line, counted already
				break
			var shown := written.substr(f.length())
			l.erase("n")
			l["f"] = f
			l["times"] = shown.contains("x")
			l["percent"] = shown.contains("%")
			kept.append(l)
		out.append_array(kept)
	return out


## Small letters, without the marks, the numbers as <0>, <1> ..., what they say in `numbers`.
static func sentences(raw: String, numbers: PackedStringArray) -> PackedStringArray:
	var t := _rx("\\{(SF_\\d+)(?:\\|\\d*\\|)?\\}").sub(raw, "$1", true)
	t = _rx("\\{[^}]*\\}").sub(t, "", true)
	var plain := ""
	var from := 0
	for m in _rx("\\[([^\\]]*)\\]").search_all(t):
		plain += t.substr(from, m.get_start() - from) + "<%d>" % numbers.size()
		numbers.append(m.get_string(1))
		from = m.get_end()
	plain = _rx("\\s+").sub(plain + t.substr(from), " ", true).strip_edges().to_lower()
	plain = _rx("(?<=[a-z]) (?=[+x]<\\d+>)").sub(plain, ". ", true)     # "+<0> armor +<1> all resistances"
	var out := PackedStringArray()
	for p in _split("(?<=[.!])\\s+(?=[a-z<+(])", plain):
		p = p.strip_edges()
		var m := _all("(.+?<\\d+>[^,]*), ((?:doubled|tripled|plus|increased by) .+)", p)     # the first part holds by itself
		if m != null:
			out.append(m.get_string(1))
			out.append(m.get_string(2))
		elif p != "":
			out.append(p)
	return out


## What a sentence gives: [{what, n (which number), ...}], [] when any of it is not understood.
func read(s: String) -> Array:
	s = _rx("^(?:additionally|also|in addition),? ").sub(s.lstrip(" .").rstrip(" ."), "")
	var got := _read_whole(s)
	return got if not got.is_empty() else _read_part(s)


# "X gains the Y variant for free and deals N increased damage", "X deals N increased damage and seeks enemies":
# the clause with the number, of the same subject, when no word of a condition stands in the sentence.
func _read_part(s: String) -> Array:
	const DEALS := "(deals? <\\d+> (?:increased|more|bonus) damage)"
	if _rx(EVENT).search(s.replace("for free", "")) != null or not s.contains(" and "):
		return []
	var m := _all("(.+?) " + DEALS + "(?:,| and) .+", s)
	if m != null:
		return _read_whole(m.get_string(1) + " " + m.get_string(2)) if not m.get_string(1).contains("<") else []
	m = _all("(.+) and " + DEALS + "(?:,? .+)?", s)
	if m != null:
		var w := m.get_string(1).split(" ")
		for n in range(w.size(), 0, -1):
			var who := " ".join(w.slice(0, n))
			var is_who = _whose(who)
			if is_who != null and not (is_who as Dictionary).is_empty():
				return _read_whole(who + " " + m.get_string(2))
	return []


func _read_whole(s: String) -> Array:
	var also := {}
	var when := []
	for i in 4:
		var m := _all("(?<s>.+?),? while wielding (?<w>.+)", s)
		if m == null:
			m = _all("while wielding (?<w>[^,]+), (?<s>.+)", s)
		if m != null:
			var w := _weapons(m.get_string("w"))
			if w.is_empty():
				return []
			also["weapons"] = w
			s = m.get_string("s")
			continue
		m = _all("(?<s>.+?),? while (?:you are )?(?<w>healthy|injured)", s)
		if m == null:
			m = _all("while (?:you are )?(?<w>healthy|injured),? (?<s>.+)", s)
		if m != null:
			when.append("own_high" if m.get_string("w") == "healthy" else "own_low")
			s = m.get_string("s")
			continue
		m = _all("(.+) with (.+ skills)", s)
		if m != null and m.get_string(1).contains("<"):
			var by = _whose(m.get_string(2))
			if by != null and (by as Dictionary).has("tags"):
				also.merge(by)
				s = m.get_string(1)
				continue
		m = _all("(.+) (?:to|against|from) (?:both )?([a-z ]+)", s)
		if m != null and WHEN.has(m.get_string(2)):
			when.append(WHEN[m.get_string(2)])
			s = m.get_string(1)
			continue
		break
	var num := _all("(.+?) (?:is|are) increased by <(\\d+)>", s)
	if num == null:
		num = _all("increases? (.+?) by <(\\d+)>", s)
	if num != null:
		var k := _kind(_rx("^(?:all )?your ").sub(num.get_string(1), ""))
		if k.is_empty():
			return []
		k["n"] = int(num.get_string(2))
		return _finish([k], {}, when, also)
	num = _all("(?:(.+?) )?(?:deals?|gains?|have|has|take) (?:an? )?(?:additional )?([+x]?<\\d+> .+)", s)
	if num == null:
		num = _all("()([+x]?<\\d+> .+)", s)
	if num == null:
		return []
	if num.get_string(1) == "critical strikes":
		var q := _all("<(\\d+)> (?:increased|more|bonus) damage", num.get_string(2))
		return _finish([{"what": "crit_damage", "n": int(q.get_string(1))}], {}, when, also) if q != null else []
	var who = _whose(num.get_string(1)) if num.get_string(1) != "" else {}
	if who == null:
		return []
	var out := []
	for part in _split("(?:, and |, | and | )(?:you )?(?:deal |gain |have |take )?(?:an? )?(?=[+x]?<\\d+> )", num.get_string(2)):
		var q := _all("[+x]?<(\\d+)> (.+)", part)
		if q == null:
			return []
		var k := {"what": "reduction"} if _all("(?:reduced|decreased|less) damage", q.get_string(2)) != null else _kind(q.get_string(2))
		if k.is_empty():
			return []
		k["n"] = int(q.get_string(1))
		out.append(k)
	return _finish(out, who, when, also)


static func _finish(out: Array, who: Dictionary, when: Array, also: Dictionary) -> Array:
	for r in out:
		if PLAIN.has(r.what):
			if not (who.is_empty() and when.is_empty() and also.is_empty()):
				return []        # the hero's own numbers have no "when" in the sums
		elif not OF_SKILLS.has(r.what) and not who.is_empty():
			return []
		for d in [who, also]:
			for k in d:
				if r.has(k):
					return []
				r[k] = d[k]
		if not when.is_empty():
			r["when"] = when.duplicate()
	return out


# "fire, cold, and poison" by the table `d`: the values, [] when one of the words is not in it.
static func _words(t: String, d: Dictionary) -> Array:
	var one := func(x): return (x as Array).duplicate() if x is Array else [x]
	if d.has(t):
		return one.call(d[t])
	var out := []
	for w in _split(", and |, or |, | and | or ", t):
		w = w.trim_prefix("your ")
		if not d.has(w):
			return []
		out.append_array(one.call(d[w]))
	return out


# Whose blows: {} every one, {tags}, {powers}, {elements} or {not_tags}; null when the words are not known.
func _whose(t: String):
	t = _rx("^(?:all of your|all your|your|all|the) ").sub(t, "")
	if t in ["you", "skills"]:
		return {}
	var m := _all("(.+) skills?", t)
	if m != null:
		var n := _all("non-(\\w+)(?: and non-(\\w+))?", m.get_string(1))
		var l := _words(m.get_string(1) if n == null else n.get_string(1) + (" and " + n.get_string(2) if n.get_string(2) != "" else ""), tags)
		return null if l.is_empty() else {("tags" if n == null else "not_tags"): l}
	var p := _words(t, names)
	if not p.is_empty():
		return {"powers": p}
	m = _all("(.+) damage", t)
	var e := _words(m.get_string(1), ELEMENTS) if m != null else []
	return null if e.is_empty() else {"elements": e}


# What a number is of: {what, and whose blows it is for}; {} when the words are not known.
func _kind(t: String) -> Dictionary:
	t = _rx("^(?:(?:increased|additional|more|bonus|total|reduced) )+").sub(t, "")
	if KIND.has(t):
		return {"what": KIND[t]}
	if t == "non-physical damage":
		return {"what": "damage", "not_elements": [0]}
	var m := _all("(.+) resistance", t)
	if m != null and not _words(m.get_string(1), ELEMENTS).is_empty():
		return {"what": "resist", "elements": _words(m.get_string(1), ELEMENTS)}
	for k in ["critical strike damage", "critical strike chance", "attack speed", "damage"]:
		m = _all("(.+?)(?: skills?)? " + k, t)
		if m == null:
			continue
		var l := _words(m.get_string(1), ELEMENTS)
		if not l.is_empty():
			return {"what": KIND[k], "elements": l}
		l = _words(m.get_string(1), tags)
		if not l.is_empty() and t.contains(" skill"):
			return {"what": KIND[k], "tags": l}
		l = _words(m.get_string(1), names)
		return {"what": KIND[k], "powers": l} if not l.is_empty() else {}
	return {}


func _weapons(t: String) -> Array:
	var out := []
	for w in _split(" or ", t):
		w = _rx(" ?weapons?$").sub(_rx("^an? ").sub(w, ""), "").replace("-", "").replace(" ", "")
		if not needs.has(w):
			return []
		out.append(needs[w])
	return out


# ---- worn -------------------------------------------------------------------------------------

## The lines of what `things` have, their numbers worked out ("v", a percentage as a share), out of `from`
## (lines()): things worn with {affixes: [{sno, attributes, values}]} and lists of powers {powers: [SNO]}.
static func worn(from: Dictionary, things: Array) -> Array:
	var best := {}
	for thing in things:
		if not (thing is Dictionary):
			continue
		for e in thing.get("affixes", []):
			var id := int(e.get("sno", 0))
			if from.has(id):
				var words := {}
				var values: Array = e.get("values", [])
				for i in mini((e.get("attributes", []) as Array).size(), values.size()):
					if values[i] != null:
						words[String(e.attributes[i])] = float(values[i])
				_keep(best, id, from[id], words)
		for p in thing.get("powers", []):
			if from.has(int(p)):
				_keep(best, int(p), from[int(p)], {})
	var out := []
	for id in best:
		out.append_array(best[id])
	return out


static func _keep(best: Dictionary, id: int, from: Array, words: Dictionary) -> void:
	var list := []
	for l in from:
		var v = l.v if l.has("v") else Paragon.value_of(String(l.get("f", "")), words)
		if v == null:
			continue
		var d: Dictionary = l.duplicate()
		d["v"] = float(v) / 100.0 if l.get("percent", false) else float(v)
		list.append(d)
	if not list.is_empty() and (not best.has(id) or float(list[0].v) > float(best[id][0].v)):
		best[id] = list


## The hero's own numbers among `told`, as a thing's lines for stats.gd gather().
static func plain(told: Array) -> Dictionary:
	var out := {"kind": "power", "attributes": [], "values": [], "params": []}
	for l in told:
		if not PLAIN.has(l.what):
			continue
		var at := 1 if l.get("percent", false) else 0
		for e in l.get("elements", [-1]):
			(out.attributes as Array).append(PLAIN[l.what][at] if int(e) < 0 else RESIST_ONE[at])
			(out.values as Array).append(l.v)
			(out.params as Array).append(int(e))
	return {"affixes": [out]}
