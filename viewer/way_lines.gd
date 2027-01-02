# What the powers of a class's own ways do (class_ways.gd: a barbarian's expertise and technique, a paladin's oath, a warlock's shard and fragment,
# a sorcerer's enchantments, a necromancer's servants), read out of their texts, in English as power_lines.gd reads a legendary power's.
# From the game: Power_<name> "desc" with its marks "{if:SF_8}..{else}..{/if}"; the numbers are the record's ptScriptFormulas, kept here as
#   written and worked out when the hero changes something (worn), for they ask for the rank of an expertise, for what is chosen.
# Two kinds of thing come out: "lines", as power_lines.gd has them (the hero's sums, for always or after an event), and "acts", what way_fight.gd
#   does: a state given (Fervor, Arbiter), a blow's echo, what is spent, a mark that bursts, a skill that comes by itself.
# HYPOTHESIS: "double when using two ..." and the technique, by the formulas of the same records (SF_1 * GetItemTypeCountForPower(..), + (SF_1 * 2)
#   where the technique is of it): a part for each weapon held of the kind and for the technique two, one where the text doubles nothing; a
#   tenth rank's reward is doubled once.
# NOT COUNTED, no way here to do it: Crackling Energy (Spark's and Lightning Spear's enchantments), an evade that teleports, Hex, Eviscerate, Volatility that
#   comes at random, sizes, more missiles of a servant, its shock waves, splinters, corpses and blood orbs, the demons a shard's Archfiend skills call,
#   a next skill without cost after 200 fallen demons, the golem's gain by a legendary node; a wing strike, and an evade that leaps, of the Arbiter.
extends RefCounted

const ClassWays = preload("res://viewer/class_ways.gd")
const GameText = preload("res://viewer/game_text.gd")

static var _rxs := {}
static func _rx(p: String) -> RegEx:
	if not _rxs.has(p):
		_rxs[p] = RegEx.create_from_string(p)
	return _rxs[p]


static func _all(p: String, s: String) -> RegExMatch:
	return _rx("^(?:%s)$" % p).search(s)


## On the worker: {"of": {power SNO: {"lines", "acts"}}, "enchants": {class SNO: [[skill, enchantment]]}}. `with`: power_lines.gd with its names read.
static func make(with, storage) -> Dictionary:
	var out := {"of": {}, "enchants": {}, "marks": _marks(storage)}
	var had: Array = with.stacks
	with.stacks = had + _keywords(storage).filter(func(k): return not had.has(k) and with._own_state(k) == "")
	for e in storage.toc_entries(74):
		var c = JSON.parse_string(storage.record_json(int(e.id)))
		if not (c is Dictionary):
			continue
		var enchants := _enchants(storage, c) if c.get("tSorcererData") is Dictionary and not ClassWays._list(c.tSorcererData.get("arEnchantSlotUnlocks")).is_empty() else []
		if not enchants.is_empty():
			out.enchants[int(e.id)] = enchants
		var commands: Array = ClassWays._list(c.tWarlockData.get("arSoulShards")).map(func(s): return ClassWays._sno(s.get("snoCommandPower"))) if c.get("tWarlockData") is Dictionary else []
		for id in ClassWays.all_powers(c, enchants):
			if out.of.has(id):
				continue
			var text: String = with._labelled(storage.texts(id), "desc")
			if text == "":
				continue
			var got := read(with, text, {"main": ClassWays.whose(c, id).get("main", false), "command": id in commands})
			for x in enchants:
				if int(x[1]) == id:
					got.acts = got.acts.map(func(a): return a.merged({"skill": int(x[0])}) if a.act == "cast" else a)
			_most_of(text, got.acts)
			out.of[id] = got
	with.stacks = had
	return out


# "Judgement marks an enemy for 3 seconds, dealing 80% damage after it expires.": {the keyword: {seconds, v}}.
static func _marks(storage) -> Dictionary:
	var out := {}
	for e in storage.toc_entries(42):
		if String(e.name) == "SkillTags":
			var t: Dictionary = storage.texts(int(e.id))
			for k in t:
				if String(k).begins_with("Keyword_") and String(k).ends_with("_Description"):
					var m := _rx("(?i)^(\\w+) marks an enemy for \\[?(\\d+(?:\\.\\d+)?)(?:\\|[^\\]]*\\])? seconds?, dealing \\[?(\\d+)(?:\\|%\\|\\]|%) damage after it expires").search(_rx("\\{/?[a-z](?:_\\w+)?\\}").sub(String(t[k]), "", true))
					if m != null:
						out[m.get_string(1).to_lower()] = {"seconds": float(m.get_string(2)), "v": float(m.get_string(3)) / 100.0}
	return out


# How many of a state at most, where something happens "at maximum" of it. HYPOTHESIS: the record's first formula, when its text names it nowhere (a Zealot's
# Fervor: SF_0, "3 + .."; the buff that bears the time says 1).
static func _most_of(text: String, acts: Array) -> void:
	for a in acts:
		if a.act == "state" and not text.contains("SF_0") and acts.any(func(x): return x.act == "full" and x.of == a.of):
			a.n["most"] = "SF_0"


static func _keywords(storage) -> Array:
	var out := []
	for e in storage.toc_entries(42):
		if String(e.name) == "SkillTags":
			var t: Dictionary = storage.texts(int(e.id))
			for k in t:
				if String(k).begins_with("Keyword_") and String(k).ends_with("_TagName"):
					out.append(GameText.plain(String(t[k])).to_lower())
	return out


# The class's skills that have an enchantment, in the kit's order.
static func _enchants(storage, c: Dictionary) -> Array:
	var out := []
	var kit = JSON.parse_string(storage.record_json(ClassWays._sno(c.get("snoSkillKit")))) if ClassWays._sno(c.get("snoSkillKit")) > 0 else null
	for s in ClassWays._list(kit.get("arActiveSkillEntries")) if kit is Dictionary else []:
		var id := ClassWays._sno(s.get("snoPower"))
		var p = JSON.parse_string(storage.record_json(id)) if id > 0 else null
		if p is Dictionary and ClassWays._sno(p.get("snoEnchantmentPower")) > 0:
			out.append([id, ClassWays._sno(p.snoEnchantmentPower)])
	return out


## A description's parts with the conditions each stands under: [{"if": [formula], "text"}].
static func parts(raw: String) -> Array:
	var out := []
	var under := []
	var from := 0
	for m in _rx("\\{if:([^}]*)\\}|\\{else\\}|\\{/if\\}").search_all(raw):
		out.append({"if": under.duplicate(), "text": raw.substr(from, m.get_start() - from)})
		from = m.get_end()
		if m.get_string().begins_with("{if:"):
			under.append(m.get_string(1))
		elif m.get_string() == "{else}" and not under.is_empty():
			under[-1] = "!(%s)" % under[-1]
		elif not under.is_empty():
			under.pop_back()
	out.append({"if": under.duplicate(), "text": raw.substr(from)})
	return out.filter(func(p): return String(p.text).strip_edges() != "")


## `of`: {main: an expertise's own text, whose parts under a condition are its tenth rank's over again; command: a demon's command, of which only
## what it gives by being there counts}.
static func read(with, raw: String, of := {}) -> Dictionary:
	var out := {"lines": [], "acts": []}
	for part in parts(raw):
		if of.get("main", false) and not (part["if"] as Array).is_empty():
			continue
		var t: String = _rx("(?i)\\{buffduration:([^}]+)\\}").sub(part.text, "{BUFF:$1}", true)
		for m in _rx("\\{BUFF:([^}]+)\\}").search_all(t):
			t = t.replace(m.get_string(), "[@%d]" % (GameText.token_hash(m.get_string(1)) & 0xFFFFFFFF))
		t = _rx("\\s*\\(\\[[^\\[\\]]*\\]\\)").sub(t, "", true)      # "([PlayerHealthMax() * SF_0])": the same number told again
		t = _rx("(?m)^\\s*Lucky Hit Chance:.*$").sub(t, "", true)
		var numbers := PackedStringArray()
		for s in with.sentences(t, numbers):
			var one: String = _rx("\\s+").sub(String(s).lstrip(" ./").rstrip(" ./"), " ", true)
			if of.get("command", false):
				one = one.get_slice("passive: ", 1) if one.contains("passive: ") else ""
			if one != "":
				_sentence(with, one, numbers, part["if"], out)
	return out


# The number <i> as a formula, a percentage as a share of one.
static func _f(numbers: PackedStringArray, i: String, s := "") -> String:
	var n := numbers[int(i)]
	var f := _rx("[{}]").sub(n.get_slice("|", 0), "", true).strip_edges()
	return "(%s) / 100" % f if (n.contains("|") and n.substr(n.find("|")).contains("%")) or s.contains("<%s>%%" % i) else f


static func _tags(with, t: String) -> Array:
	return with.tags.get(t.strip_edges(), [])


const A_SKILL := "(?:an? |your )?(.+?) skills?"
static func _sentence(with, s: String, numbers: PackedStringArray, under: Array, out: Dictionary) -> void:
	var n := func(i: String) -> String: return _f(numbers, i, s)
	var act := func(kind: String, more: Dictionary, values := {}) -> void:
		out.acts.append(more.merged({"act": kind, "if": under, "n": values}))
	var m := _all("double (?:this|the) (.+?) when using two .+", s)
	if m != null:
		if not out.lines.is_empty():
			out.lines[-1]["twice"] = "chance" if m.get_string(1) == "chance" else "v"
		return
	m = _all("double the amount of \\w+ gained while (\\w+)", s)
	if m != null:
		if not out.lines.is_empty() and with._own_state(m.get_string(1)) != "":
			out.lines[-1]["double_when"] = [with._own_state(m.get_string(1))]
		return
	# -- the barbarian
	m = _all("<(\\d+)> of direct damage you deal is inflicted as bleeding damage over <(\\d+)> seconds", s)
	if m != null:
		act.call("bleed", {}, {"v": n.call(m.get_string(1)), "seconds": n.call(m.get_string(2))})
		return
	# -- a servant's
	m = _all("(.+?),? but your (?:\\w+) does <(\\d+)> less damage", s)
	if m != null:
		act.call("pet_less", {}, {"v": n.call(m.get_string(2))})
		s = m.get_string(1)
	s = _rx(", but the amount of .+ is reduced by <\\d+>$").sub(s, "")
	m = _all("[a-z ]+ deal <(\\d+)> increased damage and have a <(\\d+)> chance to stun enemies for <(\\d+)> seconds?", s)
	if m != null:
		act.call("pet_more", {}, {"v": n.call(m.get_string(1))})
		act.call("pet_lays", {"cc": 2}, {"chance": n.call(m.get_string(2)), "seconds": n.call(m.get_string(3))})
		return
	m = _all("[a-z ]+ enemies, making them vulnerable and slowing them by <(\\d+)> for <(\\d+)> seconds?", s)
	if m != null:
		act.call("pet_lays", {"vulnerable": true}, {"seconds": n.call(m.get_string(2))})
		act.call("pet_lays", {"cc": 0}, {"v": n.call(m.get_string(1)), "seconds": n.call(m.get_string(2))})
		return
	m = _all("enemies damaged by [a-z ]+ are (weakened|made vulnerable) for <(\\d+)> seconds?", s)
	if m != null:
		act.call("pet_lays", {"cc": 5} if m.get_string(1) == "weakened" else {"vulnerable": true}, {"seconds": n.call(m.get_string(2))})
		return
	m = _all("[a-z ]+' attacks fortify you for <(\\d+)> of your maximum life", s)
	if m != null:
		act.call("pet_fortifies", {}, {"v": n.call(m.get_string(1))})
		return
	m = _all("[a-z ]+' bolts grant you and the [a-z ]+ a barrier for <(\\d+)> of your maximum life for <(\\d+)> seconds, up to <(\\d+)>", s)
	if m != null:
		act.call("pet_shields", {}, {"v": n.call(m.get_string(1)), "seconds": n.call(m.get_string(2)), "most": n.call(m.get_string(3))})
		return
	# -- states that heap up or last
	m = _all("casting %s( with a cooldown)? grants (\\w+) for <(\\d+)> seconds" % A_SKILL, s)
	if m != null and with.stacks.has(m.get_string(3)) and not _tags(with, m.get_string(1)).is_empty():
		act.call("state", {"of": m.get_string(3), "tags": _tags(with, m.get_string(1)), "cooldown": m.get_string(2) != ""}, {"seconds": n.call(m.get_string(4))})
		return
	m = _all("critically striking with these skills echoes the attack for an additional <(\\d+)> of the damage, repeating for each stack of (\\w+)", s)
	if m != null and not out.acts.is_empty():
		act.call("echo", {"of": m.get_string(2), "tags": out.acts[-1].get("tags", [])}, {"v": n.call(m.get_string(1))})
		return
	m = _all("while at maximum (\\w+), gain <(\\d+)> damage reduction and (.+?) skill casts fortify for <(\\d+)> of your maximum life", s)
	if m != null:
		act.call("full", {"of": m.get_string(1), "what": "reduction", "tags": _tags(with, m.get_string(3))}, {"v": n.call(m.get_string(2)), "fortify": n.call(m.get_string(4))})
		return
	m = _all("when you have at least <(\\d+)> stacks of (\\w+), you are unstoppable and gain <(\\d+)> (armor)", s)
	if m != null:
		act.call("full", {"of": m.get_string(2), "what": "armor", "percent": true, "free": true}, {"least": n.call(m.get_string(1)), "v": n.call(m.get_string(3))})
		return
	m = _all("casting %s consumes <(\\d+)> stacks of (\\w+), giving your (.+?) skills <(\\d+)> increased damage and .+ for <(\\d+)> seconds" % A_SKILL, s)
	if m != null:
		act.call("spend", {"of": m.get_string(3), "tags": _tags(with, m.get_string(1)), "to": _tags(with, m.get_string(4))}, {"take": n.call(m.get_string(2)), "v": n.call(m.get_string(5)), "seconds": n.call(m.get_string(6))})
		return
	m = _all("your minimum (\\w+) is increased by <(\\d+)>( and is no longer consumed when getting hit)?", s)
	if m != null:
		act.call("least", {"of": m.get_string(1), "kept": m.get_string(3) != ""}, {"v": n.call(m.get_string(2))})
		return
	m = _all("(?:.+ (?:passively )?increases your )?maximum (\\w+)(?: increased)? by <(\\d+)>(?: and maximum (\\w+) by <(\\d+)>)?", s)
	if m != null and with.stacks.has(m.get_string(1)):
		act.call("most", {"of": m.get_string(1)}, {"v": n.call(m.get_string(2))})
		if m.get_string(3) != "":
			out.lines.append({"what": "most", "f": n.call(m.get_string(4)), "times": false, "percent": false, "if": under})
		return
	m = _all("maintaining (\\w+) grants you <(\\d+)> (\\w+) every <(\\d+)> seconds?", s)
	if m != null and with.stacks.has(m.get_string(1)):
		act.call("every", {"of": m.get_string(1), "gives": m.get_string(3)}, {"v": n.call(m.get_string(2)), "every": n.call(m.get_string(4))})
		return
	# -- a mark that bursts
	m = _all("your (.+) skills now apply (\\w+)", s)
	if m != null and with.stacks.has(m.get_string(2)):
		act.call("mark", {"of": m.get_string(2), "tags": _tags(with, m.get_string(1))})
		return
	m = _all("(\\w+) can now be detonated early by your (\\w+) (\\w+) skills, dealing <(\\d+)> weapon damage in a small area and gaining (\\w+) skill benefits", s)
	if m != null:
		act.call("burst", {"of": m.get_string(1), "tags_all": [_tags(with, m.get_string(2)), _tags(with, m.get_string(3))], "as": _tags(with, m.get_string(5))}, {"v": n.call(m.get_string(4))})
		return
	m = _all("if (\\w+) only hits one enemy, it deals <(\\d+)> increased damage", s)
	if m != null:
		act.call("alone", {"of": m.get_string(1)}, {"v": n.call(m.get_string(2))})
		return
	m = _all("judging an enemy, increase the damage they take from you by <(\\d+)> until they die", s)
	if m != null:
		act.call("marked", {}, {"v": n.call(m.get_string(1))})
		return
	# -- the warlock
	m = _all("casting %s increases (.+?) skill cast speed by <(\\d+)> and cooldown rate by <(\\d+)> for <(\\d+)> seconds" % A_SKILL, s)
	if m != null and not _tags(with, m.get_string(1)).is_empty():
		for w in [["speed", 3], ["rate", 4]]:
			out.lines.append({"what": w[0], "tags": _tags(with, m.get_string(2)), "f": n.call(m.get_string(w[1])), "times": false, "percent": false, "seconds": n.call(m.get_string(5)), "if": under,
				"on": [{"event": "cast", "tags": _tags(with, m.get_string(1))}], "s": out.lines.size() if w[0] == "speed" else out.lines.size() - 1})
		return
	m = _all("you are unstoppable and your (.+ skills deal <\\d+> increased damage) as long as you have active (.+) summons", s)
	if m != null and not _tags(with, m.get_string(2)).is_empty():
		var there := "out:%d" % (int(_tags(with, m.get_string(2))[0]) & 0xFFFFFFFF)
		act.call("free", {"while": there})
		_lines(with, m.get_string(1), numbers, under, out, {"when": [there]})
		return
	m = _all("your non-(\\w+) (\\w+) skills deal <(\\d+)> increased damage.*", s)
	if m != null and not _tags(with, m.get_string(1)).is_empty():
		_lines(with, "%s skills deal <%s> increased damage" % [m.get_string(2), m.get_string(3)], numbers, under, out, {"not_tags": _tags(with, m.get_string(1))})
		return
	m = _all("(\\w+) skills .+ have <(\\d+)> reduced resource costs and cooldowns", s)
	if m != null and not _tags(with, m.get_string(1)).is_empty():
		for w in ["cost", "cooldown"]:
			out.lines.append({"what": w, "tags": _tags(with, m.get_string(1)), "f": n.call(m.get_string(2)), "times": false, "percent": false, "if": under})
		return
	m = _all("(\\w+) increases the damage of (\\w+) (\\w+) skills by <(\\d+)> and .+", s)
	if m != null and with.stacks.has(m.get_string(1)):
		_lines(with, "%s skills deal <%s> increased damage" % [m.get_string(3), m.get_string(4)], numbers, under, out, {"when": ["stack:" + m.get_string(1)], "tags_all": [_tags(with, m.get_string(2))]})
		return
	m = _all("while you have (\\w+), (.+ skills deal <\\d+> increased damage), and you gain (<\\d+> increased movement speed) per stack", s)
	if m != null and with.stacks.has(m.get_string(1)):
		_lines(with, "while you have %s, %s" % [m.get_string(1), m.get_string(2)], numbers, under, out)
		_lines(with, "you gain " + m.get_string(3), numbers, under, out, {"per_stack": m.get_string(1)})
		return
	m = _all("(.+ skills deal <\\d+> increased damage) per <\\d+> stack of (\\w+) and gain .+", s)
	if m != null and with.stacks.has(m.get_string(2)):
		_lines(with, m.get_string(1), numbers, under, out, {"per_stack": m.get_string(2)})
		return
	if _comes(with, s, n, act):
		return
	# -- what a legendary power might say as well
	m = _all("(your .+ <\\d+>) and (your .+ <\\d+>)", s)
	if m != null:
		_lines(with, m.get_string(1), numbers, under, out)
		_lines(with, m.get_string(2), numbers, under, out)
		return
	m = _all("gain (.+) whenever you (.+) or (.+)", s)
	if m != null:
		for w in [2, 3]:
			_lines(with, "gain %s whenever you %s" % [m.get_string(1), m.get_string(w)], numbers, under, out)
		return
	s = _rx("\\bwhile you have a stack of ").sub(s, "while you have ")
	s = _rx("\\bup to <").sub(s, "up to a <")
	s = s.replace("chance to grant <", "chance to gain <").replace("when you hit ", "when hitting ").trim_suffix(" when hitting an enemy")
	m = _all("gain (<\\d+> vulnerable damage) and (<\\d+> critical strike chance)", s)
	if m != null:
		_lines(with, "you deal %s increased damage to vulnerable enemies" % m.get_string(1).get_slice(" ", 0), numbers, under, out)
		_lines(with, "you gain %s" % m.get_string(2), numbers, under, out)
		return
	_lines(with, s, numbers, under, out)


# "Lucky Hit: Up to a 15% chance to spawn 2 Firewalls for 3 seconds.": a skill that comes by itself, or what an enchantment does in its place.
# [the sentence, the event, what the groups are, more]; the event's words are combat.gd _tell's, "spent", "waits", "lost", "clock" way_fight.gd's own.
const COMES := [
	["lucky hit: up to (?:an? )?<(\\d+)>%? chance to (?:spawn|unleash) (\\d+|an?) [a-z ]+?(?: for <(\\d+)> seconds| after hitting an enemy)?", "lucky", ["chance", "times", "seconds"], {}],
	["lucky hit: critical strikes from cast skills have up to an? <(\\d+)>%? chance to spawn an? [a-z ]+", "lucky_crit", ["chance"], {}],
	["lucky hit: cast skill damage has up to an? <(\\d+)>%? drop an? [a-z ]+ on enemies", "lucky", ["chance"], {}],
	["casting an? skill has an? <(\\d+)>%? chance to launch an? [a-z ]+ at an? nearby enemy", "cast", ["chance"], {}],
	["each time you summon an? (?<by>\\w+) that isn't an? (?<not>\\w+), you have an? <(\\d+)>%? chance to summon an? [a-z ]+", "cast", ["", "", "chance"], {}],
	["after spending <(\\d+)> \\w+, an? <(\\d+)>-headed \\w+ spawns for <(\\d+)> seconds", "spent", ["amount", "count", "seconds"], {}],
	["[a-z ]+ forms automatically after spending <(\\d+)> \\w+", "spent", ["amount"], {}],
	["for every <(\\d+)> seconds in cooldowns you spend, you spawn an? [a-z ]+ on an? random enemy", "waits", ["amount"], {}],
	["when you stun an enemy, there's an? <(\\d+)>%? chance to release <(\\d+)> [a-z ]+ from them", "control", ["chance", "times"], {"cc": [2]}],
	["[a-z ]+ automatically conjure and fly towards incapacitated enemies", "control", [], {"cc": [2, 7, 10, 11]}],
	["dealing damage over time has an? <(\\d+)>%? chance to heal you for <(\\d+)> of your maximum life and unleash an? [a-z ]+ at an? nearby enemy", "dot", ["chance", "heal"], {}],
	["your damage over time effects cause slain enemies to explode in an? [a-z ]+ that deals <(\\d+)> of its damage", "kill", ["share"], {"dotted": true, "others": true}],
	["dealing (?<element>\\w+) damage <(\\d+)> times spawns an? \\w+ that [a-z ]+ for <(\\d+)> seconds", "dealt", ["", "amount", "seconds"], {}],
	["losing <(\\d+)> of your maximum life within <(\\d+)> seconds automatically activates [a-z ]+", "lost", ["amount", "within"], {}],
	["an? [a-z ]+ forms over you and follows you every (\\d+) seconds, down to every (\\d+(?:\\.\\d+)?) seconds based on the percentage of your maximum life you have as barrier", "clock", ["every", "least"], {}],
	["healing potions can be used at full life, apply [a-z ]+ and have an? <(\\d+)>%? chance to refund themselves", "potion", ["refund"], {}],
]
static func _comes(with, s: String, n: Callable, act: Callable) -> bool:
	var m := _all("can only happen once every <(\\d+)> seconds", s)
	if m != null:
		act.call("rests", {}, {"seconds": n.call(m.get_string(1))})
		return true
	m = _all("direct damage from skills applies up to <(\\d+)> chill", s)
	if m != null:
		act.call("lays", {"event": "lucky", "cc": 9}, {"v": n.call(m.get_string(1))})
		return true
	m = _all("when you use a cooldown, enemies around you are stunned for <(\\d+)> seconds", s)
	if m != null:
		act.call("lays", {"event": "cast", "cooldown": true, "around": true, "cc": 2}, {"seconds": n.call(m.get_string(1))})
		return true
	for c in COMES:
		m = _all(c[0], s)
		if m == null:
			continue
		var values := {}
		for i in (c[2] as Array).size():
			var w := m.get_string(i + 1)
			if c[2][i] != "" and w != "":
				values[c[2][i]] = w if w.is_valid_float() and not s.contains("<%s>" % w) else "1" if w.begins_with("a") else n.call(w)
		var more: Dictionary = (c[3] as Dictionary).duplicate()
		more["event"] = c[1]
		if m.names.has("by"):
			more["tags"] = _tags(with, m.get_string("by"))
			if (more.tags as Array).is_empty():
				return true
		if m.names.has("element"):
			more["element"] = {"burning": 1, "bleeding": 0, "poisoning": 4, "corrupting": 5}.get(m.get_string("element"), -1)
		act.call("cast", more, values)
		return true
	return false


static func _lines(with, s: String, numbers: PackedStringArray, under: Array, out: Dictionary, more := {}) -> void:
	var got: Array = with.read(s)
	if got.is_empty():
		got = with.read_timed(s)
	var at: int = out.lines.size()
	for l in got:
		l["f"] = _f(numbers, str(int(l.n)), s)
		l["times"] = String(numbers[int(l.n)]).contains("x")
		l["percent"] = String(l.f).ends_with("/ 100")      # ("f" is a share already; the sums of armour, life and resource ask which it is)
		l.erase("n")
		if l.has("on"):
			l["s"] = at
			l["seconds"] = _raw(l.seconds, numbers)
			for k in ["chance", "most"]:
				if l.has(k):
					l[k] = _raw(l[k], numbers)
			for e in l.on:
				if e.has("amount"):
					e["amount"] = _raw(e.amount, numbers)
		l["if"] = under
		l.merge(more.duplicate(true), true)
		out.lines.append(l)


static func _raw(x, numbers: PackedStringArray) -> String:
	return _rx("[{}]").sub(numbers[x].get_slice("|", 0), "", true).strip_edges() if x is int else String(x)


# ---- as he is now ------------------------------------------------------------------------------------------------------

## What the powers `ids` of a hero of the class `record` give now: {"lines": as power_lines.gd worn() has them, "acts": [{act, power, .. the
## numbers}]}. `from`: make()'s "of"; `value`: (the power's record, a formula) -> its number (stats.gd); `name_of`: an SNO -> its name.
static func worn(from: Dictionary, record: Dictionary, ids: Array, power_record: Callable, value: Callable, numbers: Dictionary, name_of: Callable) -> Dictionary:
	var out := {"lines": [], "acts": []}
	for id in ids:
		if not from.has(id):
			continue
		var p = power_record.call(id)
		if not (p is Dictionary):
			continue
		var whose := ClassWays.whose(record, id)
		var holds := func(under: Array) -> bool: return under.all(func(f): return float(value.call(p, String(f))) != 0.0)
		for l in from[id].lines:
			if not holds.call(l["if"]):
				continue
			var d: Dictionary = l.duplicate(true)
			var v := float(value.call(p, String(l.f)))
			if l.has("on"):
				d["id"] = id
				d["seconds"] = float(value.call(p, String(l.seconds)))
				d["stacks"] = maxi(1, roundi(float(value.call(p, String(l.most))))) if l.has("most") else 1
				if l.has("chance"):
					var c := String(l.chance)
					d["chance"] = float(value.call(p, c)) / 100.0
				for e in d.on:
					if e.has("amount"):
						e["amount"] = float(value.call(p, String(e.amount)))
			if whose.has("type"):      # (a barbarian's: how many times over)
				var type: String = name_of.call(int(whose.type))
				var count := int(numbers.get("GetItemTypeCountForPower(%s)" % type, 0))
				var always := int(numbers.get("TechniqueSlotIsItemType(%s)" % type, 0)) > 0
				var twice := String(l.get("twice", ""))
				var times := 1.0
				if whose.has("reward"):
					times = 2.0 if twice != "" and (always or count > 1) else 1.0
				elif twice != "":
					times = count + (2.0 if always else 0.0)
				else:
					times = minf(count, 1.0) + (1.0 if always else 0.0)
				if twice == "chance" or (twice == "" and d.has("chance")):
					d.chance = float(d.chance) * times
				else:
					v *= times
			d["v"] = v
			for k in ["f", "if", "twice", "most"]:
				d.erase(k)
			if v != 0.0:
				out.lines.append(d)
		for a in from[id].acts:
			if not holds.call(a["if"]):
				continue
			var d: Dictionary = a.duplicate(true)
			d["power"] = id
			d.erase("if")
			d.erase("n")
			for k in a.n:
				d[k] = float(value.call(p, String(a.n[k])))
			if whose.has("unit"):
				d["unit"] = whose.unit
			if a.act == "state":      # how many at most: the record's buff that holds more than one
				d["most"] = maxi(1, roundi(float(d.get("most", 1.0))))
				for b in p.get("arBuffs", []):
					if b is Dictionary:
						d.most = maxi(d.most, roundi(float(value.call(p, String((b.get("tMaxStackCount", {}) as Dictionary).get("formula", "0"))))))
			if a.act == "bleed" and whose.has("type"):
				var type: String = name_of.call(int(whose.type))
				d["v"] = float(d.v) * (mini(1, int(numbers.get("GetItemTypeCountForPower(%s)" % type, 0))) + int(numbers.get("TechniqueSlotIsItemType(%s)" % type, 0)))
			out.acts.append(d)
	return out
