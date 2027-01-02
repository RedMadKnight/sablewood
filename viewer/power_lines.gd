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
#   game here has not is left out. What it asks of the hero himself (Fortified, Berserking, his form, his stacks: OWN_STATE)
#   stats.gd knows by `own_now`, whatever foe is asked about. "Cast Speed" counts as attack speed for the skills named.
#   "x%" multiplies, "%" and "+%" add; "x%" on a chance to strike critically multiplies the chance.
# HYPOTHESIS: one power on two things counts once, the greater.
# The texts are read in English, whatever the player's language: once for a version of the game, kept in
# user://index/<version>/powers_r<REVISION>.json, as attribute_table.gd keeps its table.
extends RefCounted

const AttributeTable = preload("res://viewer/attribute_table.gd")
const GameText = preload("res://viewer/game_text.gd")
const Paragon = preload("res://viewer/paragon.gd")

const PLAYER_CLASSES := 74
const REVISION := 23                  # raised when this file reads more
const LANGUAGE := "enus"
const POWERS := 29
const KITS := 39
const TEXTS := 42
const AFFIXES := 104
const REQUIREMENTS := 116
const Caches = preload("res://viewer/caches.gd")
const Mercenaries = preload("res://viewer/mercenary_records.gd")
const TAGS := "SkillTags"

const ELEMENTS := {"physical": 0, "fire": 1, "lightning": 2, "cold": 3, "poison": 4, "shadow": 5}   # eDamageType
# What the words of a condition ask of the two in the fight (stats.gd fight_state; "|": either).
const WHEN := {"elites": "elite", "elite enemies": "elite", "injured enemies": "low", "healthy enemies": "high", "stunned enemies or bosses": "cc2|boss",
	"healthy and injured enemies": "low|high", "injured and healthy enemies": "low|high", "enemies that are not healthy": "not_high",
	"close enemies": "near", "nearby enemies": "near", "distant enemies": "far",
	"crowd controlled enemies": "cc", "slowed enemies": "cc0", "immobilized enemies": "cc1", "stunned enemies": "cc2", "dazed enemies": "cc7",
	"chilled enemies": "cc9", "frozen enemies": "cc10", "knocked down enemies": "cc11", "feared enemies": "cc13", "vulnerable enemies": "vulnerable",
	"crowd controlled or vulnerable enemies": "cc|vulnerable", "chilled or frozen enemies": "cc9|cc10", "frozen or stunned enemies": "cc10|cc2",
	"stunned or knocked down enemies": "cc2|cc11", "bleeding enemies": "dot0", "burning enemies": "dot1", "poisoned enemies": "dot4",
	"enemies affected by damage over time": "dot", "enemies affected by your damage over time effects": "dot", "enemies affected by your damage over time effect": "dot",
	"enemies afflicted with any damage over time effects": "dot"}
const KIND := {"damage": "damage", "critical strike damage": "crit_damage", "critical strike damage bonus": "crit_damage",
	"critical strike chance": "crit_chance", "critical hit chance": "crit_chance", "attack speed": "speed", "cast speed": "speed",
	"movement speed": "move", "lucky hit chance": "lucky", "deadly strike chance": "deadly", "cooldown reduction rate": "rate",
	"damage reduction": "reduction", "armor": "armor", "total armor": "armor", "maximum life": "life",
	"resistance to all elements": "resist", "all resistances": "resist", "all resistance": "resist", "dodge chance": "dodge",
	"block chance": "block", "all stats": "all_stats", "strength": "strength", "intelligence": "intelligence",
	"willpower": "willpower", "dexterity": "dexterity"}
# Damage over time, by the names the game has for each element's ("dot" lines: stats.gd damage_factor).
const DOTS := {"damage over time": [], "bleeding damage": [0], "burning damage": [1], "poisoning damage": [4], "corrupting damage": [5]}
const OF_SKILLS := ["damage", "crit_damage", "crit_chance", "speed", "gain", "cost", "cooldown", "wait", "on_kill", "dot", "lucky", "deadly", "rate", "longer"]     # what a line may give to some blows only
# The hero's own numbers, whatever he strikes: the attributes they go to, [a flat number, a percentage].
const PLAIN := {"armor": ["Armor_Bonus", "Armor_Percent"], "life": ["Hitpoints_Max_Bonus", "Hitpoints_Max_Percent_Bonus"],
	"resist": ["Resistance_All_Bonus", "Resistance_All_Bonus_Percent"], "dodge": ["Dodge_Chance_Bonus", "Dodge_Chance_Bonus"],
	"block": ["Block_Chance", "Block_Chance"], "all_stats": ["Plus_All_Stats", "All_Stats_Percent_Bonus"],
	"strength": ["Strength", "Strength_Percent_Bonus"], "intelligence": ["Intelligence", "Intelligence_Percent_Bonus"],
	"willpower": ["Willpower", "Willpower_Percent_Bonus"], "dexterity": ["Dexterity", "Dexterity_Percent_Bonus"],
	"most": ["Resource_All_Primary_Max_Bonus", "Resource_Max_Percent_Bonus"], "regen": ["Resource_Regen_Per_Second", "Resource_Regen_All_Primary_Bonus_Percent"]}
const RESIST_ONE := ["Resistance_Bonus", "Resistance_Bonus_Percent"]     # with an element
# Numbers the sums have no place for: understood and left out; a sentence of these alone gives nothing.
const NO_PLACE := "(?:dominance (?:regeneration|generation|cost reduction)|potion healing|thorns|life on hit)"
const EVENT := "\\b(?:when|while|if|after|each|every|per|for|to|against|chance|up|consecutive|consumes?|until|from|during|once|first|but|over)\\b"

var tags := {}       # shown name, small letters -> [the tags' hashes]
var names := {}      # a skill's shown name -> [power SNOs]
var needs := {}      # an ItemRequirement's name -> its SNO
var stacks := []     # the keywords that heap up, small letters ("ferocity")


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
		if made.is_empty() or (made.lines as Dictionary).is_empty():
			# a game installed without them: everything else goes on, and the next start asks again
			print("powers: this copy of the game has no English texts; what legendary powers give is NOT counted (%d ms)" % (Time.get_ticks_msec() - t0))
			push_warning("powers: no English texts of the game, what legendary powers give is not counted")
			file = ""
		elif not AttributeTable._write(file, JSON.stringify(made)):
			print("powers: %s cannot be written; what legendary powers give is NOT counted" % file)
			push_warning("powers: the file of what legendary powers give cannot be written")
			file = ""
		else:
			print("powers: what %d of %d descriptions give, read in %d ms: %s" % [(made.lines as Dictionary).size(), int(made.read), Time.get_ticks_msec() - t0, file])
	_lock.unlock()
	Mercenaries.path(storage, language)      # (their skills' English words, for the same reason)
	Caches.path(storage, language)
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
				for d in [l] + l.get("on", []):
					_whole_numbers(d)
			out[int(id)] = list
		_keep_rest(file, got if got is Dictionary else {})
		_lines[file] = out
	return _lines[file]


## {"lines": {SNO: [lines]}, "read": descriptions looked at, "gains", "runes", "lays"}, {} without English texts.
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
				lists.append([id, int(e.id), n.begins_with("Power_"), n.contains("Paragon")])
	with._read_names(storage, tag_list)
	if with.tags.is_empty():
		return {}
	with.stacks = with._stack_kinds(storage).keys()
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
			var whole := true
			for d in [g] + g.get("on", []):
				for k in ["f", "seconds", "most", "amount", "chance"]:
					if not d.has(k):
						continue
					if l[2]:
						var v = Paragon.value_of(String(d[k]), words if (l[3] as bool) else words.merged({"sLevel": 1.0}), r.get("ptScriptFormulas", []))      # (a power without ranks is of the first)
						whole = whole and v != null
						d[k] = v
					else:
						d[k] = _with_statics(String(d[k]), r.get("arStaticValues", []))
						# a number the text asks for by a name no affix has ("Affix Value 0"): not counted
						whole = whole and Paragon.value_of(d[k], {"Affix_Value_1": 1.0, "Affix_Value_2": 1.0}) != null
			if not whole:
				continue
			if l[2]:
				g["v"] = float(g.f)
				g.erase("f")
			kept.append(g)
		if not kept.is_empty():
			out[l[0]] = kept
	return {"lines": out, "read": looked, "gains": with._upgrade_gains(storage, with._gains(storage)), "held": with._held(storage), "points": with._points(storage), "from": with._from(storage), "runes": with._runes(storage), "lays": with._lays(storage), "own": with._own(storage), "told": with._told(storage)}


static func _labelled(texts: Dictionary, label: String) -> String:
	for k in texts:
		if String(k).to_lower() == label:
			return String(texts[k])
	return ""


# `Affix."Static Value 0"` (also written Static_Value_0) as its number.
static func _with_statics(f: String, statics: Array) -> String:
	for i in statics.size():      # written with quotes, without, or with the first alone
		f = _rx("Affix\\.\"?Static[ _]Value[ _]%d\\b\"?" % i).sub(f, "(%s)" % String.num(float(statics[i]), 9), true)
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
	var said := sentences(raw, numbers)
	for i in said.size():
		if _all("this rate is split amongst each equipped .+ skill\\.?", said[i]) != null:
			for l in out:
				if l.what == "rate":
					l["split"] = true
			continue
		var got := read(said[i])
		if got.is_empty():
			got = read_timed(said[i])
		var kept := []
		for l in got:
			var written := numbers[int(l.n)]
			var f := written.get_slice("|", 0).strip_edges()
			if _rx("SF_\\d|Affix_Value_\\d|Static[ _]Value").search(f) == null:
				kept = []        # an attribute by its name: a plain line, counted already
				break
			var shown := written.substr(f.length()) + ("%" if said[i].contains("<%d>%%" % int(l.n)) else "")
			l.erase("n")
			l["f"] = f
			l["times"] = shown.contains("x")
			l["percent"] = shown.contains("%")
			if l.what == "cooldown" and not l.percent:
				continue         # neither a share nor seconds
			if l.has("on"):
				l["s"] = i
				l["seconds"] = _written(l.seconds, numbers)
				if l.has("chance"):
					l["chance"] = _written(l.chance, numbers)
				if l.has("most"):
					l["most_total"] = l.most is int and numbers[l.most].get_slice("|", 1).contains("%")
					l["most"] = _written(l.most, numbers)
				for e in l.on:
					if e.has("amount"):
						e["amount"] = _written(e.amount, numbers)
			kept.append(l)
		out.append_array(kept)
	return out


static func _written(x, numbers: PackedStringArray) -> String:
	return numbers[x].get_slice("|", 0).strip_edges() if x is int else String(x)


## Small letters, without the marks, the numbers as <0>, <1> ..., what they say in `numbers`.
static func sentences(raw: String, numbers: PackedStringArray) -> PackedStringArray:
	var t := _rx("\\|4(\\w+):(\\w+);").sub(raw, "$2", true)      # "|4second:seconds;"
	t = _rx("\\{(SF_\\d+)(?:\\|\\d*\\|)?\\}").sub(t, "$1", true)
	t = _rx("(\\[[^\\]]*\\])|\\b(SF_\\d+)\\b").sub(t, "$1[$2]", true).replace("[]", "")      # one written bare is a number too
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
	var shorter := _shorter_wait(s)
	if not shorter.is_empty():
		return [shorter]
	var each := _all("each (?:stack of )?(\\w+)(?: stack)?(?: you have)? (increases .+)", s)
	if each == null:
		each = _all("()(.+) (?:per|for each) (?:stack of )?(\\w+)(?: stack)?(?: you have)?", s)
	if each != null:
		var of := each.get_string(1) + (each.get_string(3) if each.get_group_count() > 2 else "")
		var lines := _read_whole(each.get_string(2)) if stacks.has(of) else []
		if lines.any(func(l): return PLAIN.has(l.what)):
			return []
		for l in lines:
			l["per_stack"] = of
		return lines
	var state := _all("(berserking) (increases .+)", s)
	if state != null:
		s = "while berserking, " + state.get_string(2)
	state = _all("(?:extends?|increases?) the duration of (.+) by <(\\d+)>", s)
	if state != null:
		var of := _skills_named(state.get_string(1))
		return [of.merged({"what": "longer", "n": int(state.get_string(2))})] if not of.is_empty() else []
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
		m = _all("(?<s>.+?),? while (?<w>[a-z ]+)", s)
		if m == null:
			m = _all("while (?<w>[a-z ]+), (?<s>.+)", s)
		if m != null and _own_state(m.get_string("w")) != "":
			when.append(_own_state(m.get_string("w")))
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
		var of := _all("(?:the |your )?(.+) (?:of|with|for) (?:your )?(.+ skills)", num.get_string(1)) if k.is_empty() else null
		if of != null:
			k = _kind(of.get_string(1))
			var whose = _whose(of.get_string(2))
			if k.is_empty() or whose == null or (whose as Dictionary).is_empty() or not OF_SKILLS.has(k.what):
				return []
			k.merge(whose)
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
		var all := [k]
		if k.is_empty():      # one number of two things: "<0> dodge chance and movement speed"
			all = Array(_split(" and ", q.get_string(2))).map(func(w): return _kind(w))
			if all.size() < 2 or all.any(func(o): return o.is_empty()):
				return []
		for o in all:
			o["n"] = int(q.get_string(1))
		out.append_array(all)
	return _finish(out, who, when, also)


# A state of the hero by the words after "while": "own_..." of stats.gd `own_now`, or "stack:<keyword>"; "" when not known.
const OWN_STATE := {"fortified": "own_fortified", "berserking": "own_berserk", "berserk": "own_berserk", "shapeshifted": "own_shapeshifted",
	"human": "own_form:0", "werebear": "own_form:1", "werewolf": "own_form:2"}      # (hero_states.gd HUMAN, BEAR, WOLF)
func _own_state(t: String) -> String:
	t = _rx("^(?:you are |you're |you have |in |shapeshifted into an? |an? )+").sub(t, "")
	t = _rx(" form$").sub(t, "")
	if stacks.has(t):
		return "stack:" + t
	var out := PackedStringArray()
	for w in _split(" or (?:an? )?", t):
		if not OWN_STATE.has(w):
			return ""
		out.append(OWN_STATE[w])
	return "|".join(out)


static func _finish(out: Array, who: Dictionary, when: Array, also: Dictionary) -> Array:
	out = out.filter(func(l): return l.what != "none")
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
	if _all("(?:(?:increased|additional|bonus) )*" + NO_PLACE, t) != null:
		return {"what": "none"}
	t = _rx("^(?:(?:increased|additional|more|bonus|total|reduced) )+").sub(t, "")
	var of := _kind_of_resource(t)
	if not of.is_empty():
		return of
	if DOTS.has(t):
		return {"what": "dot"} if (DOTS[t] as Array).is_empty() else {"what": "dot", "elements": (DOTS[t] as Array).duplicate()}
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


# ---- bonuses that last some seconds after an event ---------------------------------------------
# "Casting an Ultimate Skill increases your damage by [n] for [t] seconds, stacking up to [m] times": the same
# lines, with besides
#   on       [{event: hit, crit, kill, dodge, block, cast, potion, hurt; whose blow or skill (tags, powers,
#            elements ...); when: what is asked of the foe; cooldown, cost: the skill has one; amount: the
#            resource to be spent}]
#   seconds  how long; 0: until the foe's death ("increases the damage they take from you by n, up to m")
#   most     the most stacks, or with most_total the most they give together; without it one alone
#   per      "element", "power": a stack for each different one
#   on_foe   it counts against that foe only
#   s        the sentence: its lines begin and end together
# HYPOTHESIS: "Basic Skills grant ..." is as they are cast; without "up to" a new event only starts the time anew.
# Left out: "Lucky Hit" and every other chance, and events the game here has not (a corpse, a form, a shield).
const FOES := {"an enemy": "", "enemies": "", "an elite": "elite", "elites": "elite", "an elite enemy": "elite", "elite enemies": "elite",
	"a healthy enemy": "high", "healthy enemies": "high", "an injured enemy": "low", "injured enemies": "low",
	"a close enemy": "near", "close enemies": "near", "a distant enemy": "far", "distant enemies": "far",
	"a crowd controlled enemy": "cc", "crowd controlled enemies": "cc", "a stunned enemy": "cc2", "a frozen enemy": "cc10", "a chilled enemy": "cc9",
	"a boss": "boss", "a vulnerable enemy": "vulnerable", "vulnerable enemies": "vulnerable", "a bleeding enemy": "dot0", "a burning enemy": "dot1", "a poisoned enemy": "dot4",
	"frozen enemies": "cc10", "stunned enemies": "cc2", "poisoned enemies": "dot4", "burning enemies": "dot1", "bleeding enemies": "dot0",
	"an enemy affected by a damage over time effect": "dot"}
# What lays a state on a foe: the events "control" (its kinds; none: any), "dotted" (damage over time begins), "dot" (it
# falls) and "vulnerable" (combat.gd _lay_on).
const LAYING := {"crowd control": [], "crowd controlling": [], "slow": [0], "slowing": [0], "immobilize": [1], "immobilizing": [1], "stun": [2], "stunning": [2],
	"daze": [7], "dazing": [7], "chill": [9], "chilling": [9], "freeze": [10], "freezing": [10], "knock down": [11], "knocking down": [11], "fear": [13], "fearing": [13]}
const DAMAGE_TAKEN := "(?:(?:all )?(?:the )?(?<of>\\S+ )?damage (?:an enemy takes|the enemy takes|enemies take|they take|it takes)(?: from you)?|(?:all )?(?:the )?damage you (?:do|deal) to them)"
const RESOURCES := "(?:mana|fury|spirit|energy|essence|vigor|faith|wrath|primary resource)"


# A number written "<2>" as its place in the list, one written "3" as its text.
static func _number_of(t: String):
	return int(t.trim_prefix("<").trim_suffix(">")) if t.begins_with("<") else t


# Whose skill or blow: like _whose, with "a", and "a skill", "attacks" for any.
func _whose_event(t: String):
	t = _rx("^(?:an?|your|the|any) ").sub(t, "")
	if t in ["skill", "skills", "attack", "attacks", "direct damage", "damage"]:
		return {}
	var w = _whose(t)
	return w if w != null and not (w as Dictionary).is_empty() else null


func _foe_event(name: String, foe: String, by: String) -> Dictionary:
	var e := {"event": name}
	if foe != "":
		if not FOES.has(foe):
			return {}
		if FOES[foe] != "":
			e["when"] = [FOES[foe]]
	if by != "":
		var w = _whose_event(by)
		if w == null:
			return {}
		e.merge(w)
	return e


func _event(t: String) -> Dictionary:
	t = _rx("^you ").sub(t, "")
	if _all("(?:dodge|dodging|successful dodges|dodges)(?: an attack| attacks)?", t) != null:
		return {"event": "dodge"}
	if _all("(?:block|blocking|blocks)(?: an attack| attacks)?", t) != null:
		return {"event": "block"}
	if _all("(?:using|use|drinking|drink) a healing potion|healing potions", t) != null:
		return {"event": "potion"}
	if _all("(?:dealing|deal) damage over time", t) != null:
		return {"event": "dot"}
	var begins := _all("(?:inflicting|inflict|applying|apply) (?:a )?damage over time(?: effects?)?(?: (?:on|to) (.+))?", t)
	if begins != null:
		return _foe_event("dotted", begins.get_string(1), "")
	begins = _all("(?:making|make) (.+) vulnerable", t)
	if begins != null:
		return _foe_event("vulnerable", begins.get_string(1), "")
	if _all("(?:inflicting|inflict) (?:a )?crowd control", t) != null:
		return {"event": "control"}
	begins = _all("([a-z ,]+?) (an enemy|enemies|an elite|elites|an elite enemy|elite enemies)", t)
	if begins != null:
		var kinds := []
		var known := true
		for w in _split(", or |, | or ", begins.get_string(1)):
			known = known and LAYING.has(w)
			kinds.append_array(LAYING.get(w, []))
		if known:
			var laid_on := _foe_event("control", begins.get_string(2), "")
			if not kinds.is_empty() and not laid_on.is_empty():
				laid_on["cc"] = kinds
			return laid_on
	if _all("(?:taking|take) (?:direct )?damage", t) != null:
		return {"event": "hurt"}
	if _all("(?:taking|take) (?:elemental|non-physical) damage", t) != null:
		return {"event": "hurt", "not_elements": [0]}
	var m := _all("spending (<\\d+>|\\d+) (?:of your )?" + RESOURCES, t)
	if m != null:
		return {"event": "cast", "cost": true, "amount": _number_of(m.get_string(1))}
	if _all("(?:using|use) a cooldown|(?:casting|cast) a skill with a cooldown", t) != null:
		return {"event": "cast", "cooldown": true}
	if _all("spending (?:your )?primary resource|(?:casting|cast|using|use) a skill with a primary resource cost", t) != null:
		return {"event": "cast", "cost": true}
	m = _all("(?:casting|cast|using|use) (.+)", t)
	if m != null:
		var w = _whose_event(m.get_string(1))
		if w == null:
			return {}
		var e: Dictionary = (w as Dictionary).duplicate()
		e["event"] = "cast"
		return e
	m = _all("(?:critical strikes|critically striking|critically strike)(?: ((?:an?|elite|close|distant|healthy|injured) ?\\w* ?\\w*|enemies))?(?: with (.+))?", t)
	if m != null:
		return _foe_event("crit", m.get_string(1), m.get_string(2))
	m = _all("(?:killing|kill|kills)(?: (.+?))?(?: with (.+))?", t)
	if m != null:
		return _foe_event("kill", m.get_string(1), m.get_string(2))
	m = _all("(?:hitting|hit|damaging|damage|dealing (?:direct )?damage to|deal (?:direct )?damage to)(?: (.+?))(?: with (.+))?", t)
	if m != null:
		return _foe_event("hit", m.get_string(1), m.get_string(2))
	m = _all("(?:dealing|deal) (?:direct )?damage(?: with (.+))?", t)
	if m != null:
		return _foe_event("hit", "", m.get_string(1))
	m = _all("(?:dealing |deal )?(.+) damage(?: to (.+))?", t)
	if m != null:
		var of := {"not_elements": [0]} if m.get_string(1) == "non-physical" else {"elements": _words(m.get_string(1), ELEMENTS)}
		var e := _foe_event("hit", m.get_string(2), "")
		if e.is_empty() or (of.has("elements") and (of.elements as Array).is_empty()):
			return {}
		e.merge(of)
		return e
	m = _all("(?:hits|attacks|damage) (?:with|from) (.+)", t)
	if m != null:
		return _foe_event("hit", "", m.get_string(1))
	m = _all("(?:your )?(.+ skills?)", t)
	if m != null:
		var w = _whose_event(m.get_string(1))
		if w != null and not (w as Dictionary).is_empty():
			var e: Dictionary = (w as Dictionary).duplicate()
			e["event"] = "cast"
			return e
	return {}


func _events(t: String) -> Array:
	t = t.lstrip(" ,").rstrip(" ,")
	var e := _event(t)
	if not e.is_empty():
		return [e]
	if _all("(?:you )?(?:dodge|dodging) or (?:block|blocking)(?: an attack| attacks)?", t) != null:
		return [{"event": "dodge"}, {"event": "block"}]
	return []


# [lines, whether on that foe alone], [] when not understood.
func _effect(t: String) -> Array:
	t = t.lstrip(" ,").rstrip(" ,")
	var foe := false
	var taken := _rx(DAMAGE_TAKEN).sub(t, "${of}damage", true)
	if taken != t:
		t = taken
		foe = true
	const THEY := "(?:they|that enemy|it|them to|enemies|the enemy) "
	var m := _all(THEY + "takes? (<\\d+> .+ damage)(?: from (you|your .+ skills))?", t)
	if m != null:
		t = "%s deal %s" % [m.get_string(2) if m.get_string(2) != "" else "you", m.get_string(1)]
		foe = true
	m = _all(THEY + "deals? (<\\d+>) (?:reduced|less) damage(?: to you)?", t)
	if m != null:
		t = "you take %s reduced damage" % m.get_string(1)
		foe = true
	const MORE := "increas(?:es|e|ing) (?:all )?(?:of )?(?:your |the )?(.+?) by (<\\d+>)"
	var pairs := []
	m = _all(MORE + " and (?:your |the )?(.+?) by (<\\d+>)", t)
	if m != null:
		pairs = [[m.get_string(1), m.get_string(2)], [m.get_string(3), m.get_string(4)]]
	else:
		m = _all(MORE, t)
		if m != null:
			var parts := PackedStringArray([m.get_string(1)]) if not _kind(m.get_string(1)).is_empty() else _split(" and (?:your |the )?", m.get_string(1))
			for p in parts:
				pairs.append([p, m.get_string(2)])
	var out := []
	if pairs.is_empty():
		out = _read_whole(_rx("^gaining ").sub(t, "gain "))
		return [out, foe] if not out.is_empty() else []
	for p in pairs:
		var k := _rx("^(?:your|the) ").sub(String(p[0]), "")
		var q := _all("(.+) (?:of|with|for) (?:your )?(.+ skills)", k)
		var l := _kind(q.get_string(1) if q != null else k)
		if l.is_empty():
			return []
		if q != null:
			var w = _whose(q.get_string(2))
			if w == null or (w as Dictionary).is_empty() or (w as Dictionary).keys().any(func(x): return l.has(x)):
				return []
			l.merge(w)
		l["n"] = _number_of(p[1])
		out.append(l)
	out = _finish(out, {}, [], {})
	return [out, foe] if not out.is_empty() else []


## As read(), for a sentence with an event.
func read_timed(s: String) -> Array:
	const TIME := ",? for (<\\d+>|\\d+) seconds?"
	const CAP := ",? (?:and )?(?:stacking |stacks )?(?:up )?to (?:a max(?:imum)? of )?(<\\d+>)(?: (times|stacks))?(?= ?(?:,|$| after| when))"
	const ONCE := ",? (?:stacking )?once per element$"
	s = _rx("^(?:additionally|also|in addition),? ").sub(s.lstrip(" .").rstrip(" ."), "")
	if s.begins_with("lucky hit: "):
		return _read_lucky(s.trim_prefix("lucky hit: "))
	var again := _all("(?:after|when|whenever) (.+), each other (.+ skills?) has an? <(\\d+)>%? chance to reset its cooldown", s)
	if again != null:
		var on := _events(again.get_string(1))
		var of := _skills_named(again.get_string(2))
		return [of.merged({"what": "reset", "n": int(again.get_string(3)), "on": on, "seconds": "0", "now": true})] if not on.is_empty() and not of.is_empty() else []
	var whole := s
	var times := _rx(TIME).search_all(s)
	if times.size() > 1:
		return []
	var seconds = _number_of(times[0].get_string(1)) if times.size() == 1 else null
	s = _rx(TIME).sub(s, " ").strip_edges()
	var per := ""
	if _rx(ONCE).search(s) != null:
		per = "element"
		s = _rx(ONCE).sub(s, "")
	var caps := _rx(CAP).search_all(s)
	if caps.size() > 1:
		return []
	var most = _number_of(caps[0].get_string(1)) if caps.size() == 1 else null
	s = _rx(CAP).sub(s, " ")
	s = _rx("\\s+").sub(s.replace(" ,", ","), " ", true).lstrip(" ,").rstrip(" ,")
	var tries := []        # [the event's words, the effect's]
	var m := _all("(.+?),? (?:after|when|whenever|each time) (.+)", s)
	if m != null:
		tries.append([m.get_string(2), m.get_string(1)])
	m = _all("(?:when|whenever|each time|every time|after) (.+?), (.+)", s)
	if m != null:
		tries.append([m.get_string(1), m.get_string(2)])
	m = _all("(?:when|whenever|each time|every time) (you .+?) ((?:you|they) .+)", s)
	if m != null:
		tries.append([m.get_string(1), m.get_string(2)])
	var b := _rx("^each different (.+ skill) you (?:use|cast) ").sub(s, "casting a $1 ")
	if b != s:
		per = "power"
	b = _rx("^(?:each time |every time |every )").sub(b, "")
	for v in _rx(" (grants?(?: you)?|increases?|gives you|causes?(?= them)) ").search_all(b):
		var verb := v.get_string(1)
		var rest := b.substr(v.get_end())
		if verb == "grants":
			rest = _rx("^(?:your )?([a-z ,]+ skills?) (<\\d+> )").sub(rest, "your $1 gain $2")
		if verb.begins_with("g") and _all("your .+ gain <.+", rest) == null:
			rest = "you gain " + rest
		elif verb.begins_with("i"):
			rest = "increases " + rest
		tries.append([b.left(v.get_start()), rest])
	m = _all("enemies (?:damaged|hit) by (.+?) (takes? .+|deals? .+)", b)
	if m != null:
		tries.append(["hitting enemies with " + m.get_string(1), "they " + m.get_string(2)])
	for t in tries:
		var on := _events(t[0])
		var got := _effect(t[1]) if not on.is_empty() else []
		if got.is_empty():
			continue
		var foe: bool = got[1]
		if foe and (on.any(func(e): return not e.event in ["hit", "crit"]) or (got[0] as Array).any(func(l): return not l.what in ["damage", "crit_damage", "crit_chance", "reduction"])):
			continue
		if (seconds == null and not foe) or (got[0] as Array).any(func(l): return l.what == "life"):
			continue          # without a time only what a foe keeps until its death
		for l in got[0]:
			l["on"] = on.duplicate(true)
			l["seconds"] = seconds if seconds != null else "0"
			if most != null:
				l["most"] = most
			if per != "":
				l["per"] = per
			if foe:
				l["on_foe"] = true
		return got[0]
	return _read_now(whole)


# ---- resource, costs and cooldowns; what an event gives at once ---------------------------------
# "Your maximum Fury is increased by [n]", "Teleport's cooldown is reduced by [n] seconds"; and with an event and no
# time: "Using a Cooldown restores [n] Energy", "Killing an Elite reduces Concealment's Cooldown by [n] seconds".
#   what     most, regen: the hero's own numbers; gain, cost, cooldown (shares), wait (seconds), on_kill: of some skills
#            or of all; with "now": restore (n, or with "share" that part of the most), hurry (seconds off the cooldowns
#            that run, of the tags or powers named)
const OF_RESOURCE := {"regeneration": "regen", "generation": "gain", "cost reduction": "cost"}
const ANY_RESOURCE := "(?:mana|fury|spirit|energy|essence|vigor|faith|wrath|primary resource|resource)"


func _kind_of_resource(t: String) -> Dictionary:
	var m := _all(ANY_RESOURCE + " (regeneration|generation|cost reduction)", t)
	if m != null:
		return {"what": OF_RESOURCE[m.get_string(1)]}
	if _all("maximum " + ANY_RESOURCE, t) != null:
		return {"what": "most"}
	if t == "cooldown reduction":
		return {"what": "cooldown"}
	if t == "primary resource on kill":
		return {"what": "on_kill"}
	m = _all("(.+?) skills? cooldown reduction", t)
	var l := _words(m.get_string(1), tags) if m != null else []
	return {"what": "cooldown", "tags": l} if not l.is_empty() else {}


# Skills by "teleport", "bone skills", "ultimate": {tags} or {powers}; {} when not known.
func _skills_named(t: String) -> Dictionary:
	for s in [t, t + " skills"]:
		var w = _whose(s)
		if w != null and not (w as Dictionary).is_empty():
			return (w as Dictionary).duplicate()
	return {}


func _shorter_wait(s: String) -> Dictionary:
	var m := _all("(?:your )?(.+?)(?:'s)? cooldowns? (?:is|are) reduced by <(\\d+)>( seconds?)?", s)
	var w := _skills_named(m.get_string(1)) if m != null else {}
	if w.is_empty():
		return {}
	w["what"] = "wait" if m.get_string(3) != "" else "cooldown"
	w["n"] = int(m.get_string(2))
	return w


# "Lucky Hit: Storm Skills have up to a <0>% chance to <what>": the events "lucky" and "lucky_crit" (a critical blow), by whose blow and on
# what foe, and "chance"; what it gives at once or for some seconds. hero_effects.gd hit() tells them with the chance of the skill itself.
func _read_lucky(s: String) -> Array:
	var m := _all("(?:(.+?) )?(?:(?:has|have) )?(?:up to )?an? <(\\d+)>%? chance to (.+)", s)
	if m == null:
		return []
	var by := m.get_string(1).trim_suffix("up to").strip_edges()
	var t := m.get_string(3)
	var on := [{"event": "hit"}] if by in ["", "you", "you have", "your damage", "your direct damage"] else _events(by)
	var foe := _all("(.+?) (?:when hitting|against) (.+)", t)
	if foe != null and by == "":
		on = [_foe_event("hit", foe.get_string(2), "")]
		t = foe.get_string(1)
	for e in on:
		if not e.get("event", "") in ["hit", "crit", "cast"]:
			return []
		e.event = "lucky_crit" if e.event == "crit" else "lucky"
	if on.is_empty():
		return []
	var out := []
	var l := _at_once(t)
	if not l.is_empty():
		out = [l.merged({"now": true, "seconds": "0"})]
	else:
		var timed := _all("(.+) for <(\\d+)> seconds?", t)
		var got := _effect("you " + timed.get_string(1)) if timed != null and t.begins_with("gain ") else []
		if got.is_empty() or got[1] or (got[0] as Array).any(func(x): return x.what == "life"):
			return []
		out = got[0]
		for x in out:
			x["seconds"] = int(timed.get_string(2))
	for x in out:
		x["on"] = on.duplicate(true)
		x["chance"] = int(m.get_string(2))
	return out


# At once besides: "reset" (a chance for each of the other skills named), "stack" (of: the keyword), "berserk" and "lay" (v: seconds; the control
# "cc" or "vulnerable"), "heal" (a share of his life).
func _at_once(t: String) -> Dictionary:
	t = t.lstrip(" ,").rstrip(" ,")
	var own := _all("(?:you )?(?:gains?|grants?)(?: you)? <(\\d+)>(?: additional)? stacks? of (\\w+)", t)
	if own != null:
		return {"what": "stack", "of": own.get_string(2), "n": int(own.get_string(1))} if stacks.has(own.get_string(2)) else {}
	own = _all("(?:you )?(?:gains?|grants?)(?: you)? berserking for <(\\d+)> seconds?", t)
	if own != null:
		return {"what": "berserk", "n": int(own.get_string(1))}
	own = _all("heals?(?: you)? for <(\\d+)> of your maximum life", t)
	if own != null:
		return {"what": "heal", "n": int(own.get_string(1))}
	own = _all("(?:make|apply) (?:them |enemies )?vulnerable for <(\\d+)> seconds?", t)
	if own != null:
		return {"what": "lay", "vulnerable": true, "n": int(own.get_string(1))}
	own = _all("(\\w+(?: down)?) (?:them|enemies|the target|the enemy|that enemy) for <(\\d+)> seconds?", t)
	if own != null and (LAYING.get(own.get_string(1), []) as Array).size() == 1 and not int(LAYING[own.get_string(1)][0]) in [0, 9]:      # (how much a slow or a chill is, it does not say)
		return {"what": "lay", "kind": int(LAYING[own.get_string(1)][0]), "n": int(own.get_string(2))}
	var m := _all("(?:you )?(?:gains?|restores?|generates?|regains?) (?:an additional )?<(\\d+)>( of your maximum| maximum)?(?: additional)? " + ANY_RESOURCE, t)
	if m != null:
		return {"what": "restore", "share": m.get_string(2) != "", "n": int(m.get_string(1))}
	m = _all("reduces? (?:all )?(?:of )?(?:your |the )?(.*?) ?cooldowns?(?: of (?:your )?(.+?))? by <(\\d+)> seconds?", t)
	if m == null:
		return {}
	var who := m.get_string(2) if m.get_string(2) != "" else m.get_string(1)
	who = _rx("^(?:active|all) ?|(?:'s)?(?: active)?$").sub(who, "", true).strip_edges()
	var w := {}
	if not who in ["", "skills", "your skills"]:
		w = _skills_named(who)
		if w.is_empty():
			return {}
	w["what"] = "hurry"
	w["n"] = int(m.get_string(3))
	return w


func _read_now(s: String) -> Array:
	if _rx("\\bfor (?:<\\d+>|\\d+) seconds?|up to").search(s) != null:
		return []
	var tries := []
	var m := _all("(.+?),? (?:after|when|whenever|each time) (.+)", s)
	if m != null:
		tries.append([m.get_string(2), m.get_string(1)])
	m = _all("(?:when|whenever|each time|every time|after) (.+?), (.+)", s)
	if m != null:
		tries.append([m.get_string(1), m.get_string(2)])
	var b := _rx("^(?:each time |every time |every )").sub(s, "")
	for v in _rx(" (generates?|restores?|grants?(?: you)?|reduces?) ").search_all(b):
		var verb := v.get_string(1)
		tries.append([b.left(v.get_start()), ("you gain " if verb.begins_with("gr") else verb + " ") + b.substr(v.get_end())])
	for t in tries:
		var on := _events(t[0])
		var l := _at_once(t[1]) if not on.is_empty() else {}
		if l.is_empty():
			continue
		l["on"] = on
		l["seconds"] = "0"
		l["now"] = true
		return [l]
	return []


# ---- what a skill gives back, by its own description ---------------------------------------------
# "{c_label}Generate Fury:{/c_label} {c_resource}{SF_0}{/c_resource} per enemy hit", "{if:Mod.Upgrade1}..." before it.
# The resource's kind by its name: from the skills that say "Fury Cost: {Resource Cost}", their arResourceCosts.eType.
const SECOND := -2      # a gain of "Combo Points"
func _gains(storage) -> Dictionary:
	var said := {}       # power SNO -> its description
	var types := {}      # "fury" -> {eType: how many skills}
	for n in names:
		for id in names[n]:
			var text := _labelled(storage.texts(id), "desc")
			if text == "":
				continue
			said[id] = text
			var m := _rx("\\{c_label\\}(\\w+) Cost:?\\s*\\{/c\\w*\\}\\s*\\{c_\\w+\\}\\{Resource Cost\\}").search(text)
			var r = JSON.parse_string(storage.record_json(id)) if m != null else null
			for c in r.get("arResourceCosts", []) if r is Dictionary and r.get("arResourceCosts") is Array else []:
				var by: Dictionary = types.get_or_add(m.get_string(1).to_lower(), {})
				by[int(c.eType)] = int(by.get(int(c.eType), 0)) + 1
	var out := {}
	for id in said:
		for m in _rx("(?:\\{if:([^}]*)\\})?\\{c_label\\}Generates? ([^:{]+):?\\s*\\{/c\\w*\\}\\s*\\{c_\\w+\\}(\\{[^}]*\\}|[^{]*)\\{/c\\w*\\}([^{\\r\\n]*)").search_all(said[id]):
			var by: Dictionary = types.get(m.get_string(2).strip_edges().to_lower(), {})
			var type := -1
			if by.is_empty():
				if _rx("(?i)^combo points?$").search(m.get_string(2).strip_edges()) == null:
					continue
				type = SECOND        # no cost names it: the class's second resource
			for t in by:
				if type < 0 or by[t] > by[type]:
					type = t
			var f := _rx("[{}]").sub(m.get_string(3), "", true).strip_edges().replace("Script Formula ", "SF_")
			var per := m.get_string(4)
			if not out.has(id):
				out[id] = []
			out[id].append({"type": type, "f": f, "if": m.get_string(1), "per": "foe" if per.contains("per enemy") else "second" if per.contains("per second") else ""})
	return out


# What an upgrade gives back, by a whole sentence of its description (Mod<dwModId>_Description, arMods[].szName the hash
# SkillTreeRewards buys it by): the same entries with "mod", and "every" (a formula) for "Every n times you hit enemies with ..".
# One whose formula the skill's own gain already asks for ("20 + (Mod.Upgrade2 ? SF_11 : 0)") is counted there.
# NOT COUNTED: what asks for more (the first enemy hit, a state of the foe, a kill, some seconds, a guard that stands).
const _UPGRADE_GIVES := [
	["", "(?:casting )?@S (?:now )?(?:generates|restores|grants) (?:an )?(?:additional )?@N (?:additional |more )?(\\w+)(?: and [^.]*)?\\.?"],
	["foe", "gain @N (\\w+) when @S (?:hits|damages) an enemy(?: and an additional [^.]*)?\\.?"],
	["foe", "@S (?:generates|restores) @N (\\w+) (?:for each enemy it hits|each time it hits an enemy)\\.?"],
	["every", "every @N times you hit enemies with @S you gain @N (\\w+)\\.?"]]
func _upgrade_gains(storage, out: Dictionary) -> Dictionary:
	var kinds := {}
	for type in RESOURCE_KINDS:
		kinds[String(RESOURCE_KINDS[type]).to_lower()] = type
	for n in names:
		for id in names[n]:
			var texts: Dictionary = storage.texts(id)
			var p = null
			var said := "\\Q%s\\E" % n
			for k in texts:
				var no := _rx("(?i)^Mod(\\d+)_Description$").search(String(k))
				if no == null or String(texts[k]).contains("{if:"):
					continue
				var text := _rx("\\{/?(?:c_\\w+|c|u|b)\\}|\\{/c\\w*\\}").sub(String(texts[k]), "", true)
				text = _rx("\\s+").sub(_rx("(?i)Script Formula (\\d+)").sub(text, "SF_$1", true), " ", true).strip_edges()
				for s in _split("(?<=\\.) ", text):
					for w in _UPGRADE_GIVES:
						var m := _all("(?i)" + String(w[1]).replace("@S", said).replace("@N", "[\\[{]+(SF_\\d+)[\\]}]+"), s.strip_edges())
						if m == null or not kinds.has(m.get_string(m.get_group_count()).to_lower()):
							continue
						if p == null:
							p = JSON.parse_string(storage.record_json(id))
						if not (p is Dictionary):
							break
						var f := m.get_string(m.get_group_count() - 1)
						var asked := {}
						for g in out.get(id, []):
							if not g.has("mod"):
								_asks(p, String(g.f), asked)
						if asked.has(f):
							break
						for mod in p.get("arMods", []):
							if mod is Dictionary and int(mod.get("dwModId", -1)) == int(no.get_string(1)):
								var one := {"type": kinds[m.get_string(m.get_group_count()).to_lower()], "f": f, "if": "", "per": "foe" if w[0] == "every" else w[0], "mod": int(mod.get("szName", 0)) & 0xFFFFFFFF}
								if w[0] == "every":
									one["every"] = m.get_string(1)
								if not out.has(id):
									out[id] = []
								out[id].append(one)
						break
	return out


# The script formulas a formula asks for, and those they ask for: {"SF_n": true}.
static func _asks(p: Dictionary, f: String, into: Dictionary) -> void:
	for m in _rx("SF_(\\d+)").search_all(f):
		if into.has(m.get_string()):
			continue
		into[m.get_string()] = true
		var all: Array = p.get("ptScriptFormulas", [])
		var k := int(m.get_string(1))
		if k < all.size() and all[k] is Dictionary:
			_asks(p, String(all[k].get("tFormula", {}).get("formula", "")), into)


# "Generated when using certain Skills or taking damage." (Fury), "... and over time" (Essence, Wrath), "... automatically
# regenerates" (Faith, Mana, Energy), "... and moving" (Vigor): the lists UIToolTips' ResourceDesc_<kind>.
const RESOURCE_WORDS := 4280
const RESOURCE_KINDS := {0: "Mana", 1: "Fury", 3: "Energy", 4: "ComboPoints", 5: "Spirit", 6: "Essence", 7: "Vigor", 9: "Faith", 10: "Wrath", 11: "Dominance"}      # eType, as the labels name it
func _from(storage) -> Dictionary:
	var out := {}
	for type in RESOURCE_KINDS:
		var t := String(storage.text(RESOURCE_WORDS, "ResourceDesc_" + String(RESOURCE_KINDS[type]))).to_lower()
		out[RESOURCE_KINDS[type]] = {"hurt": t.contains("taking damage"), "time": t.contains("over time") or t.contains("regenerat"), "moving": _rx("\\bmoving\\b").search(t) != null}
	return out


# "{if:SF_14} Combo Points increase damage ...: 1 Point: {payload:DAMAGE_TOOLTIP_1CP} damage ... 2 Points: ...": the payloads
# with the damage at each number of points, `first` the description's first payload, `if` the conditions they stand under.
# A power whose text says that skills now generate them is kept as true.
func _points(storage) -> Dictionary:
	var out := {}
	# what a class may be specialized in (PlayerClassDefinition's own data, arRogueSpecData[].snoSpecPower), besides the skills
	var ids := {}
	for n in names:
		for id in names[n]:
			ids[id] = true
	for e in storage.toc_entries(PLAYER_CLASSES):
		var c = JSON.parse_string(storage.record_json(int(e.id)))
		for part in c.values() if c is Dictionary else []:
			for list in (part as Dictionary).values() if part is Dictionary else []:
				for s in list if list is Array else []:
					if s is Dictionary and s.get("snoSpecPower") is Dictionary:
						ids[int(s.snoSpecPower.get("sno", -1))] = true
	for id in ids:
		var text := _labelled(storage.texts(id), "desc")
		if not text.contains("Combo Point"):
			continue
		if _rx("Skills?\\s*(?:\\{/c\\w*\\})?\\s*now generate").search(text) != null:
			out[id] = true
			continue
		var under := []
		var got := {"if": [], "first": "", "by": []}
		var next := false
		for m in _rx("\\{if:([^}]*)\\}|\\{else\\}|\\{/if\\}|\\{payload:(\\w+)\\}|\\b(\\d) Points?:").search_all(text):
			var w := m.get_string()
			if m.get_string(1) != "":
				under.append(m.get_string(1).replace("Script Formula ", "SF_"))
			elif w == "{else}" and not under.is_empty():
				under[-1] = "!(%s)" % under[-1]
			elif w == "{/if}":
				under.pop_back()        # (one text closes more than it opens)
			elif m.get_string(3) != "":
				next = int(m.get_string(3)) == (got.by as Array).size() + 1
			elif m.get_string(2) != "":
				if next:
					(got.by as Array).append(m.get_string(2))
					got["if"] = under.duplicate()
					next = false
				elif got.first == "":
					got.first = m.get_string(2)
		if not (got.by as Array).is_empty():
			out[id] = got
	return out


# A skill held down says its cost by the second: "Fury Cost: {Resource Cost} per second" (Whirlwind),
# "Mana Cost: [{Resource Cost}/SF_2] per second" (Incinerate: its cost is a beat's, SF_2 the beat's length).
func _held(storage) -> Dictionary:
	var out := {}
	for n in names:
		for id in names[n]:
			var m := _rx("\\{c_label\\}\\w+ Cost:?\\s*\\{/c\\w*\\}\\s*\\{c_\\w+\\}(\\[[^\\]|]*\\]|\\{[^}]*\\})\\s*(?:\\{/c\\w*\\})?\\s*per second").search(_labelled(storage.texts(id), "desc"))
			if m != null:
				out[id] = _rx("[\\[\\]{}]").sub(m.get_string(1).replace("{Resource Cost}", "RESOURCE_COST").replace("Script Formula ", "SF_"), "", true)
	return out


# ---- the runes -----------------------------------------------------------------------------------
# What a rune's description asks or gives, {part, amount, wait, name} (its record's) with
#   is      a condition's: {kind: event, on: [...], count, rest} | {kind: travel (m), spend, lose (% of the most),
#           still, unhurt, unspent (s in a fight), amount} | {kind: injured, rest} | {kind: store, amount (s), most, on}
#   lines   an effect's, as a power's timed lines, or "now" ones
#   why     the words of one that is not understood
const ITEMS := 73
const NUMBER := "(\\d+(?:\\.\\d+)?)"


static func rune_text(raw: String, value: float) -> String:
	var t := raw.replace("{s1}", String.num(snappedf(value, 0.0001)))
	t = _rx("\\|4\\s*(\\w+):(\\w+);").sub(t, "$2", true)
	t = _rx("\\{[^}]*[}\\]]").sub(t, "", true)
	return _rx("\\s+").sub(t, " ", true).strip_edges().to_lower().rstrip(". ")


func _runes(storage) -> Dictionary:
	var out := {}
	for e in storage.toc_entries(ITEMS):
		var part := "condition" if String(e.name).contains("Rune_Condition_") else "effect" if String(e.name).contains("Rune_Effect_") else ""
		var r = JSON.parse_string(storage.record_json(int(e.id))) if part != "" else null
		if not (r is Dictionary) or not (r.get("snoRunePower") is Dictionary):
			continue
		var text := rune_text(_labelled(storage.texts(int(e.id)), "runedescription"), float(r.get("flDynamicRuneValue", 0.0)))
		if text == "":
			continue
		var d := {"part": part, "name": String(e.name), "amount": int(r.get("dwRunicPowerAmount", 0)), "wait": float(r.get("flICDOverrideSeconds", 0.0))}
		var got = rune_condition(text) if part == "condition" else rune_effect(text)
		if got.is_empty():
			d["why"] = text
		else:
			d["is" if part == "condition" else "lines"] = got
		# damage over time falls without end: its rune gives once in the wait the record names
		if part == "condition" and d.has("is") and got.get("on", [{}])[0].get("event", "") == "dot":
			d["is"]["rest"] = d.wait
		if part == "effect":
			d["over"] = rune_over(_labelled(storage.texts(int(e.id)), "runeoverflowbehavior"))
		out[int(e.id)] = d
	return out


func rune_condition(s: String) -> Dictionary:
	for p in [["travel %s meters", "travel"], ["spend %s%% of your maximum resource", "spend"], ["lose %s%% of your maximum life", "lose"],
			["stand still while fighting for %s seconds?", "still"], ["avoid health damage while fighting for %s seconds?", "unhurt"],
			["avoid spending primary resource while fighting for %s seconds?", "unspent"]]:
		var q := _all(p[0] % NUMBER, s)
		if q != null:
			return {"kind": p[1], "amount": float(q.get_string(1))}
	var m := _all("become injured or crowd controlled\\. \\(cooldown: %s seconds\\)" % NUMBER, s)
	if m != null:
		return {"kind": "injured", "rest": float(m.get_string(1))}
	if _all("inflict a crowd control, gain double offering if it isn't a slow or chill", s) != null:
		return {"kind": "event", "on": [{"event": "control", "twice_but": [0, 9]}]}
	var out := {"kind": "event"}
	m = _all("stores offering every %s seconds?\\. cast an? (.+) to gain the stored offering\\. \\(up to (\\d+) offering\\)" % NUMBER, s)
	if m != null:
		out = {"kind": "store", "amount": float(m.get_string(1)), "most": float(m.get_string(3))}
		s = "cast a " + m.get_string(2)
	m = _all("(.+) then become exhausted for %s seconds" % NUMBER, s)
	if m != null:
		out["rest"] = float(m.get_string(2))
		s = m.get_string(1)
	m = _all("cast (\\d+) (.+)", s)
	if m != null:
		out["count"] = int(m.get_string(1))
		s = "cast " + m.get_string(2)
	s = _rx(" direct damage$").sub(s, " damage")
	var not_held := false
	m = _all("cast an? non-channeled (.+)", s)
	if m != null:
		not_held = true
		s = "cast a " + m.get_string(1)
	var e := _event(s)
	if e.is_empty():
		return {}
	if not_held:
		e["not_tags"] = (tags.get("channeled", []) as Array).duplicate()
	out["on"] = [e]
	return out


func rune_effect(s: String) -> Array:
	var values := []        # [the number, whether a percentage]
	s = _rx("^invoke [^,]+ skill, ").sub(s, "").replace(" damage dealt", " damage")
	var t := ""
	var from := 0
	for m in _rx("\\+?" + NUMBER + "(%?)").search_all(s):
		t += s.substr(from, m.get_start() - from) + "<%d>" % values.size()
		values.append([float(m.get_string(1)), m.get_string(2) != ""])
		from = m.get_end()
	t += s.substr(from)
	var l := _at_once(t)
	if not l.is_empty():
		l["v"] = values[int(l.n)][0] / (100.0 if values[int(l.n)][1] else 1.0)
		l["now"] = true
		return [l]
	var time := _rx(",? for <(\\d+)> seconds?").search(t)
	if time == null:
		return []
	t = t.left(time.get_start()) + t.substr(time.get_end())
	var cap := _rx(",? up to <(\\d+)>$").search(t)
	if cap != null:
		t = t.left(cap.get_start())
	var got := _effect(t)
	if got.is_empty() or got[1]:
		return []
	for x in got[0]:
		var n: Array = values[int(x.n)]
		x["percent"] = n[1]
		x["v"] = n[0] / (100.0 if n[1] else 1.0)
		x["seconds"] = values[int(time.get_string(1))][0]
		x["stacks"] = 1
		if cap != null:
			var total: Array = values[int(cap.get_string(1))]
			x["total"] = total[0] / (100.0 if total[1] else 1.0)
			x["stacks"] = maxi(1, ceili(float(x.total) / maxf(0.0001, absf(float(x.v))) - 0.001))
	return got[0]


static var _more := {}       # the file's path -> {gains: {power SNO: [...]}, runes: {item SNO: {...}}, types: [eType]}
static func _rest(storage) -> Dictionary:
	lines(storage)
	return _more.get("%s/powers_r%d.json" % [AttributeTable.folder(storage), REVISION], {})


## A power's SNO -> [{type, f, if, per}] (_gains).
static func gains(storage) -> Dictionary:
	return _rest(storage).get("gains", {})


## A power's SNO -> what a second of it costs, a formula in which RESOURCE_COST stands for the text's {Resource Cost} (_held).
static func held(storage) -> Dictionary:
	return _rest(storage).get("held", {})


## What the text of the resource `type` (eType) says it comes from: {hurt, time, moving}, each true or false.
static func comes_from(storage, type: int) -> Dictionary:
	return (_rest(storage).get("from", {}) as Dictionary).get(String(RESOURCE_KINDS.get(type, "")), {})


## A power's SNO -> {if: [conditions], first, by: [payload names for 1, 2, 3 points]} (_points).
static func points(storage) -> Dictionary:
	return _rest(storage).get("points", {})


## The most points a text speaks of, and the powers that give them to a class ("Your Basic Skills now generate Combo Points").
static func points_most(storage) -> int:
	return int(_rest(storage).get("points_most", 0))


static func points_by(storage) -> Array:
	return _rest(storage).get("points_by", [])


## A rune's item SNO -> _runes' entry.
static func rune_table(storage) -> Dictionary:
	return _rest(storage).get("runes", {})


## The resources some skill gives without a condition: [eType].
static func given_types(storage) -> Array:
	return _rest(storage).get("types", [])


static func _keep_rest(file: String, got: Dictionary) -> void:
	var out := {"gains": {}, "held": {}, "points": {}, "points_by": [], "points_most": 0, "from": got.get("from", {}), "runes": {}, "types": [], "lays": {}, "own": {}, "called": {}, "told": got.get("told", {})}
	for id in got.get("points", {}):
		var one = got.points[id]
		if one is Dictionary:
			out.points[int(id)] = one
			out.points_most = maxi(int(out.points_most), (one.by as Array).size())
		else:
			(out.points_by as Array).append(int(id))
	for id in got.get("held", {}):
		out.held[int(id)] = String(got.held[id])
	for id in got.get("gains", {}):
		out.gains[int(id)] = got.gains[id]
		for g in got.gains[id]:
			if g.has("mod"):
				g["mod"] = int(g.mod)      # JSON has fractions only
				continue
			if String(g["if"]) == "" and int(g.type) >= 0 and not out.types.has(int(g.type)):
				out.types.append(int(g.type))
	for id in got.get("lays", {}):
		out.lays[int(id)] = got.lays[id]
	for id in got.get("own", {}):
		for d in got.own[id].by:
			for l in d.lines:
				for k in ["s", "n", "type", "shield"]:
					if l.has(k):
						l[k] = int(l[k])
			for k in d.calls:
				for list in ["blows", "dots"]:
					k[list] = (k[list] as Array).map(func(x): return int(x))
			if not (d.triggers as Dictionary).is_empty():
				d.triggers.powers = (d.triggers.powers as Array).map(func(x): return int(x))
			for k in d.zones:
				for list in ["blows", "dots", "acts"]:
					k[list] = (k[list] as Array).map(func(x): return int(x))
		for m in got.own[id].get("mods", []):
			m.mod = int(m.mod)
			for l in m.lines:
				for k in ["s", "n", "type", "shield"]:
					if l.has(k):
						l[k] = int(l[k])
		for w in got.own[id].who:
			out.called[int(w.actor)] = int(id)
		out.own[int(id)] = got.own[id]
	for id in got.get("runes", {}):
		var d: Dictionary = got.runes[id]
		out.runes[int(id)] = d
		for l in d.get("lines", []) + (d.get("is", {}) as Dictionary).get("on", []):
			_whole_numbers(l)
	_more[file] = out


static func _whole_numbers(d: Dictionary) -> void:
	if d.has("tags_all"):
		d["tags_all"] = (d.tags_all as Array).map(func(x): return (x as Array).map(func(t): return int(t)))
	for k in ["tags", "not_tags", "powers", "elements", "not_elements", "weapons", "cc", "twice_but"]:
		if d.has(k):
			d[k] = (d[k] as Array).map(func(x): return int(x))      # JSON has fractions only


# ---- what a skill's blow leaves on a foe, by its own description ---------------------------------
# "dealing {payload:STOMP} damage and Stunning surrounding enemies for {buffduration:STUN} seconds": the words name
# the state, its numbers are the record's. A name in braces, hashed (GameText.token_hash), is the dwID of one of the
# record's arBuffs. A skill's entry:
#   cc          the kind of control (states.gd), with seconds and v (how much: a slow, a chill), formulas
#   dot         the dwID of the buff whose tDOT it is
#   vulnerable  with seconds, or without: the globals' time
#   chance, every   "with a [n|%|] chance", "Every [n]th"
# "@<dwID>" in place of a formula: that buff's tDuration.
# HYPOTHESIS: the blow that is counted lays all the description names at once ("over 5 seconds", "continually").
# Left out: "{if:...}" (the tree's upgrades), paragraphs "Passive:" and "Next, ...", sentences with a condition.
const LAID := [[0, "slow(?:s|ed|ing)?\\b(?! moves)"], [1, "immobiliz\\w+"], [2, "stun(?:s|ned|ning)?\\b"], [7, "daz(?:es?|ed|ing)\\b"],
	[9, "chill(?:s|ed|ing)?\\b"], [10, "fr(?:eez\\w+|ozen)\\b"], [11, "knock\\w* down"], [13, "fear(?:s|ed|ing)?\\b"]]
const SHOWN := "(\\[+[^\\]]*\\]+|\\{[^}]*\\})"
const HELD_BACK := "(?i)\\b(?:if|when|whenever|while(?! applying)|after|against|terrain)\\b|damage to (?:frozen|chilled|stunned|slowed)|\\bto (?:frozen|vulnerable) enemies"


func _lays(storage) -> Dictionary:
	var out := {}
	for n in names:
		for id in names[n]:
			var got := laid(_labelled(storage.texts(id), "desc")) if not out.has(id) else []
			if not got.is_empty():
				out[id] = got
	return out


# What each skill gives the hero himself (skill_gains.gd), and whether it does any damage: SNO -> {"if": the conditions its text
# asks ("{if:SF_33}": which shape of Bone Storm the upgrades bought make), "by": [{"lines", "harmless"}] by their answers, the
# first condition the lowest bit}. OURS: no more than ASKS_MOST conditions of a text; the rest count as not met.
# HYPOTHESIS: a skill whose description, without its upgrades, names no payload and no damage over time ("{payload:", "{dot:")
#   and no share of his damage does none: the payloads of its record are its upgrades' (War Cry, Challenging Shout, Ice Armor).
const SkillGains = preload("res://viewer/skill_gains.gd")
const SkillCalls = preload("res://viewer/skill_calls.gd")
const SkillZones = preload("res://viewer/skill_zones.gd")
const SkillStacks = preload("res://viewer/skill_stacks.gd")
const WayLines = preload("res://viewer/way_lines.gd")
const ASKS_MOST := 6
func _own(storage) -> Dictionary:
	var out := {}
	var types := {}
	for k in RESOURCE_KINDS:
		types[String(RESOURCE_KINDS[k]).to_lower()] = k
	var keywords: Dictionary = storage.texts(SkillGains.KEYWORDS)
	var heaps: Array = _stack_kinds(storage).keys()
	for n in names:
		for id in names[n]:
			var raw := _labelled(storage.texts(id), "desc") if not out.has(id) else ""
			if raw == "":
				continue
			var asks := []
			for m in _rx("\\{if:([^}]*)\\}").search_all(raw):
				if m.get_string(1) != "ADVANCED_TOOLTIP" and not asks.has(m.get_string(1)):
					asks.append(m.get_string(1))
			asks = asks.slice(0, ASKS_MOST)
			var by := []
			for bits in 1 << asks.size():
				var conds := {}
				for i in asks.size():
					conds[asks[i]] = bool(bits & (1 << i))
				var s := GameText._conditions(raw, {"conds": conds})
				var lines: Array = SkillGains.read(s, _shown, keywords, types)
				for i in lines.size():
					lines[i]["n"] = i
				by.append({"lines": lines, "harmless": _rx("(?i)\\{(?:payload|dot):|of your damage").search(s) == null, "calls": SkillCalls.read(s, _shown), "zones": SkillZones.read(s, _shown), "triggers": _set_off(storage, id, s), "stacks": SkillStacks.read(s, _shown, heaps, String(n))})
			var who := []
			if by.any(func(b): return b.calls.any(func(k): return not k.has("command"))):
				var p = JSON.parse_string(storage.record_json(id))
				who = SkillCalls.actors(storage, id, p, _of_class.bind(storage, id)) if p is Dictionary else []
			if who.is_empty():
				for b in by:
					b.calls = []
			var adds := _adds(storage, id, String(n), by, keywords, types, heaps)
			if by.any(func(b): return b.harmless or not b.lines.is_empty() or not b.calls.is_empty() or not b.zones.is_empty() or not b.triggers.is_empty() or _heaps(b.stacks)) or not adds.is_empty():
				out[id] = {"mods": adds, "if": asks, "by": by, "who": who, "looks": SkillZones.looks(storage, id).merged({"fence": SkillZones.fence(storage, id)} if by.any(func(b): return b.zones.any(func(z): return z.holds)) else {}) if by.any(func(b): return not b.zones.is_empty()) else {}}
	return out

static func _heaps(k: Dictionary) -> bool:
	return not (k.gives as Array).is_empty() or not (k.pays as Array).is_empty() or not (k.heap as Dictionary).is_empty() or not (k.more as Array).is_empty()


# What the upgrades of a skill add by their own texts: [{mod (the hash of its name), lines (skill_gains.gd), stacks (skill_stacks.gd)}]. A number
# that the record's blows, times or the skill's own lines ask for already counts there, by Mod.<name>, and is left out here.
func _adds(storage, id: int, name: String, by: Array, keywords: Dictionary, types: Dictionary, heaps: Array) -> Array:
	var out := []
	var texts: Dictionary = storage.texts(id)
	var p = null
	var asked := {}
	for k in texts:
		var no := _rx("(?i)^Mod(\\d+)_Description$").search(String(k))
		if no == null or String(texts[k]).contains("{if:"):
			continue
		var stacks := SkillStacks.read(String(texts[k]), _shown, heaps, name)
		var lines: Array = SkillGains.read(String(texts[k]), _shown, keywords, types, name)
		if lines.is_empty() and not _heaps(stacks):
			continue
		if p == null:
			p = JSON.parse_string(storage.record_json(id))
			if not (p is Dictionary):
				return []
			for b in by:
				for l in b.lines:
					_asks(p, String(l.get("f", "")), asked)
			for x in p.get("arPayloads", []):
				if x is Dictionary:
					_asks(p, String((x.get("tDamage", {}) as Dictionary).get("tHitpointScalar", {}).get("formula", "")), asked)
		var counted := func(f: String) -> bool:
			var own := {}
			for m in _rx("SF_\\d+").search_all(f):
				own[m.get_string()] = true
			return own.keys().any(func(x): return asked.has(x))
		lines = lines.filter(func(l): return not counted.call(String(l.get("f", ""))))
		for i in lines.size():
			lines[i]["n"] = 100 + int(no.get_string(1)) * 20 + i
		stacks.pays = (stacks.pays as Array).filter(func(x): return not counted.call(String(x.f)))
		if lines.is_empty() and not _heaps(stacks):
			continue
		for mod in p.get("arMods", []):
			if mod is Dictionary and int(mod.get("dwModId", -1)) == int(no.get_string(1)):
				out.append({"mod": int(mod.get("szName", 0)) & 0xFFFFFFFF, "lines": lines, "stacks": stacks})
	return out


# The keywords that heap up: name, small letters -> what a stack is (skill_stacks.gd kind) and the power whose numbers it takes. First the text of
# the buff of the power that bears the keyword's shown name, then the keyword's description made of a power's formulas (Keyword_<x>_DynamicDescription).
func _stack_kinds(storage) -> Dictionary:
	var out := {}
	var words := {}       # the shown name -> the key of its texts
	var powers := {}      # "Power_<name>", small letters -> its texts
	var tags_ := {}
	for e in storage.toc_entries(42):
		if String(e.name) == "SkillTags":
			tags_ = storage.texts(int(e.id))
		elif String(e.name).begins_with("Power_"):
			powers[String(e.name).trim_prefix("Power_").to_lower()] = int(e.id)
	var sno := {}
	for e in storage.toc_entries(29):
		sno[String(e.name).to_lower()] = int(e.id)
	for k in tags_:
		if String(k).begins_with("Keyword_") and String(k).ends_with("_TagName") and tags_.has(String(k).trim_suffix("TagName") + "Description"):
			words[GameText.plain(String(tags_[k]))] = String(k).trim_suffix("TagName")
	for name in powers:
		if not sno.has(name) or not (name.ends_with("_passive") or name.ends_with("_power") or name.ends_with("_actorpassive")):
			continue
		var texts: Dictionary = storage.texts(powers[name])
		var word := GameText.plain(_labelled(texts, "name"))
		if not words.has(word) or out.has(word.to_lower()):
			continue
		for t in texts:
			if _rx("^Buff\\d+_Description$").search(String(t)) != null:
				var got := SkillStacks.kind(String(texts[t]), _shown)
				if not got.is_empty():
					out[word.to_lower()] = got.merged({"power": sno[name]})
					break
	for word in words:      # a form he takes: what it is stands in the keyword's own text alone
		for end in ["DynamicDescription", "Description"]:
			if not out.has(word.to_lower()) and tags_.has(words[word] + end):
				var got := SkillStacks.form(String(tags_[words[word] + end]), _shown, tags)
				if not got.is_empty():
					out[word.to_lower()] = got.merged({"power": int(sno.get(String(got.of).to_lower(), 0))})
	for word in words:
		if out.has(word.to_lower()):
			continue
		var text := String(tags_.get(words[word] + "DynamicDescription", ""))
		var from := _rx("PowerTag\\.(\\w+)\\.").search(text)
		var got := SkillStacks.kind(text, _shown) if from != null and sno.has(from.get_string(1).to_lower()) else {}
		if not got.is_empty():
			out[word.to_lower()] = got.merged({"power": sno[from.get_string(1).to_lower()]})
	return out


# The powers a skill sets off (skill_calls.gd triggers), found by their shown names among its own class's.
func _set_off(storage, power: int, s: String) -> Dictionary:
	var got := SkillCalls.triggers(s, _shown)
	if got.is_empty():
		return {}
	var word := String(storage.sno_info(power).get("name", "")).get_slice("_", 0).to_lower() + "_"
	var powers := []
	for n in names:
		if String(n).to_lower() in got.names:
			for id in names[n]:
				if String(storage.sno_info(id).get("name", "")).to_lower().begins_with(word):
					powers.append(int(id))
					break
	return {"seconds": got.seconds, "powers": powers} if not powers.is_empty() else {}


# "Weakened enemies deal 15% reduced damage." (the string list SkillTags, Keyword_Weaken_Description)
func _told(storage) -> Dictionary:
	for e in storage.toc_entries(42):
		if String(e.name) == "SkillTags":
			var m := _rx("(?i)deal (\\d+(?:\\.\\d+)?)% reduced damage").search(String((storage.texts(int(e.id)) as Dictionary).get("Keyword_Weaken_Description", "")))
			return {"weakened": float(m.get_string(1)) / 100.0 if m != null else 0.0, "stacks": _stack_kinds(storage), "ways": WayLines.make(self, storage)}
	return {}

# The actors named after the class of a power (its name's first word): where those a skill calls are looked for.
var _class_actors := {}
func _of_class(storage, power: int) -> Array:
	var word := String(storage.sno_info(power).get("name", "")).get_slice("_", 0).to_lower() + "_"
	if not _class_actors.has(word):
		var got := []
		for e in storage.toc_entries(1):
			if String(e.name).to_lower().begins_with(word):
				got.append([int(e.id), String(e.name)])
		_class_actors[word] = got
	return _class_actors[word]


# The description of a skill with no upgrade.
static func bare(raw: String) -> String:
	const IN := "(?:(?!\\{if:|\\{/if\\}|\\{else\\}).)*"
	var was := ""
	while was != raw:
		was = raw
		raw = _rx("(?s)\\{if:[^{}]*\\}%s\\{else\\}(%s)\\{/if\\}" % [IN, IN]).sub(raw, "$1", true)
		raw = _rx("(?s)\\{if:[^{}]*\\}%s\\{/if\\}" % IN).sub(raw, "", true)
	return _rx("\\{if:[^}]*\\}|\\{else\\}|\\{/if\\}").sub(raw, "", true)


static func _shown(x: String) -> String:
	x = x.lstrip("[").rstrip("]")
	var f := x.get_slice("|", 0).strip_edges()
	var m := _all("(?i)\\{?\\s*buffduration:([^}]+)\\}?", f)
	if m != null:
		return "@%d" % GameText.token_hash(m.get_string(1))
	f = _rx("(?<!\")Script Formula ").sub(_rx("[{}]").sub(f, "", true), "SF_", true).strip_edges()      # (another power's is "PowerTag.<it>.\"Script Formula n\"": stats.gd)
	return "(%s) / 100" % f if x.contains("|") and x.get_slice("|", 1).contains("%") or x.get_slice("|", 2).contains("%") else f


static func laid(raw: String) -> Array:
	var out := []
	var s := _rx("\\{(?:/?[cub](?:_\\w+)?|c:\\w+)\\}").sub(bare(raw), "", true)
	s = _rx("\\|4[^;]*;").sub(s, "seconds", true)
	for q in _split("[\\r\\n]+", s):
		if _rx("(?i)^\\s*(?:\\{icon[^}]*\\}\\s*)?(?:passive|next)\\b").search(q) != null:
			continue
		for p in _split("(?<=[.!])\\s+", q):
			if _rx(HELD_BACK).search(p) != null:
				continue
			var also := {}
			var m := _rx("(?i)with an? %s chance" % SHOWN).search(p)
			if m != null:
				also["chance"] = _shown(m.get_string(1))
			m = _rx("(?i)every %sth " % SHOWN).search(p)
			if m != null:
				also["every"] = _shown(m.get_string(1))
			for d in _rx("(?i)\\{dot:([^}]+)\\}").search_all(p):
				out.append({"dot": GameText.token_hash(d.get_string(1))}.merged(also))
			for w in LAID:
				m = _rx("(?i)" + String(w[1])).search(p)
				if m == null:
					continue
				var rest := p.substr(m.get_end())
				var one := {"cc": w[0]}.merged(also)
				var time := _rx("\\bfor %s%s" % [SHOWN, "" if w[0] == 9 else " seconds?"]).search(rest)
				if time == null and w[0] != 9 and w[0] != 0:      # "for {n} seconds, Stunning them"
					time = _rx("\\bfor %s seconds?" % SHOWN).search(p.left(m.get_start()))
				if time == null:
					continue
				var number := _shown(time.get_string(1))
				if w[0] == 9:
					if not number.ends_with("/ 100"):
						continue
					one["v"] = number
				else:
					one["seconds"] = number
				if w[0] == 0:
					var much := _rx("\\bby %s" % SHOWN).search(rest)
					if much == null:
						continue
					one["v"] = _shown(much.get_string(1))
				out.append(one)
			m = _rx("(?i)\\bvulnerable\\b(?: for %s seconds?)?" % SHOWN).search(p)
			if m != null:
				var open := {"vulnerable": true}.merged(also)
				if m.get_string(1) != "":
					open["seconds"] = _shown(m.get_string(1))
				out.append(open)
	return out


## What the game's keywords tell in numbers alone: {"weakened": the share of its damage a weakened one deals less}.
static func told(storage) -> Dictionary:
	return _rest(storage).get("told", {})


## What the powers of the classes' own ways do (way_lines.gd make): {"of": {power SNO: ..}, "enchants": {class SNO: [[skill, enchantment]]}}.
static var _ways := {}      # the file's path -> it, with whole numbers
static func ways(storage) -> Dictionary:
	var from: Dictionary = told(storage).get("ways", {})
	if from.is_empty():
		return {"of": {}, "enchants": {}, "marks": {}}
	var file := "%s/powers_r%d.json" % [AttributeTable.folder(storage), REVISION]
	if not _ways.has(file):
		var out := {"of": {}, "enchants": {}, "marks": from.get("marks", {})}
		for id in from.of:
			for l in from.of[id].lines:
				for d in [l] + l.get("on", []):
					_whole_numbers(d)
			for a in from.of[id].acts:
				if a.get("cc") is float:
					a["cc"] = [int(a.cc)]
				_whole_numbers(a)
				for k in ["to", "as", "element", "skill"]:
					if a.get(k) is Array:
						a[k] = (a[k] as Array).map(func(x): return int(x))
					elif a.has(k):
						a[k] = int(a[k])
			out.of[int(id)] = from.of[id]
		for c in from.enchants:
			out.enchants[int(c)] = (from.enchants[c] as Array).map(func(e): return [int(e[0]), int(e[1])])
		_ways[file] = out
	return _ways[file]


## The actors skills call -> the skill (skill_calls.gd).
static func called(storage) -> Dictionary:
	return _rest(storage).get("called", {})


## A power's SNO -> what it gives the hero (_own).
static func own(storage) -> Dictionary:
	return _rest(storage).get("own", {})


## A power's SNO -> what its blow lays (_lays).
static func lays(storage) -> Dictionary:
	return _rest(storage).get("lays", {})


# How a rune's effect takes more offering than it asks for, by its own words ("RuneOverflowBehavior"): "Increased
# Duration", "Gain Multiple Stacks", "Store Excess Offering", "Increased Resource Restored"; "" when it says nothing.
static func rune_over(words: String) -> String:
	words = words.to_lower()
	for k in [["store", "store"], ["duration", "seconds"], ["multiple", "stacks"], ["increase", "amount"], ["further", "amount"], ["more", "amount"]]:
		if words.contains(k[0]):
			return k[1]
	return ""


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


static func _worth(x, words: Dictionary):
	return float(x) if x is float or x is int else Paragon.value_of(String(x), words)


static func _keep(best: Dictionary, id: int, from: Array, words: Dictionary) -> void:
	var list := []
	for l in from:
		var v = l.v if l.has("v") else Paragon.value_of(String(l.get("f", "")), words)
		if v == null:
			continue
		var d: Dictionary = l.duplicate(true)
		d["v"] = float(v) / 100.0 if l.get("percent", false) else float(v)
		if l.has("on"):
			var got := [_worth(l.seconds, words), _worth(l.get("most", 1.0), words)]
			for e in d.on:
				if e.has("amount"):
					e["amount"] = _worth(e.amount, words)
					got.append(e.amount)
			if l.has("chance"):
				d["chance"] = _worth(l.chance, words)
				got.append(d.chance)
			if got.has(null):
				continue
			if l.has("chance"):
				d.chance = float(d.chance) / 100.0      # (always written in hundredths)
			d["id"] = id
			d["seconds"] = float(got[0])
			var most := float(got[1])
			if l.get("most_total", false):
				d["total"] = most / 100.0
				most = ceilf(most / 100.0 / maxf(0.0001, absf(float(d.v))) - 0.001)      # the last stack fills what is left
			d["stacks"] = maxi(1, roundi(most))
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
