# What the hero's skills heap up and spend: Resolve, Ferocity, Overpower; Fortify; the shadows of Dark Shroud, the growing rage of Grizzly Rage
# (docs/11_powers.md "What a skill heaps up and spends"); and what the upgrades of the skill tree add to their skills, as far as their own texts say it.
# From the game:
#   the keywords (string list SkillTags, Keyword_<x>_TagName) and the power that bears the same shown name: its Buff<n>_Description tells what a
#       stack does, "Damage increased by [{SF_0}*100|+%|] per stack. Stacks up to {SF_3} times.", "Armor increased by ... while active. Direct
#       damage consumes a charge. Stores up to {SF_1} charges."; or Keyword_<x>_DynamicDescription, which names a power's formulas; how long: the tDuration of its buff that stacks (arBuffs[].tMaxStackCount);
#   the skills' descriptions and those of their upgrades (Mod<n>_Description, n = arMods[].dwModId): "Fire Bolt grants [SF_33] stack of Overpower",
#       "consumes {SF_50} of your Overpower stacks to deal [..x%] increased damage", "Fortifies you for [..%] of your Maximum Life".
# HYPOTHESIS: a new stack begins the time of all anew (one buff holds them); "grants Resolve" without a number is one; one that takes direct damage
#   to lose has no time of its own; Fortify holds no more than his whole life.
# How fast Fortify heals (the text: "drained to heal you over time"): GlobalData.flFortifiedHealthDrainPerSecondMin 0.01 to
#   ...Max 0.1 of his whole life a second. HYPOTHESIS: the more he holds the faster, the most at a whole life held.
# The least and the greatest number raised by a class's own ways: way_fight.gd. Forms (Demonform, Shadowform, Arbiter): form().
# NOT COUNTED: Volatility; sentences that wait for what is not told here (a freeze, a
#   block, an evade through a foe); the upgrades' other words: new shapes of a skill, sizes, more missiles.
extends RefCounted

const WayFight = preload("res://viewer/way_fight.gd")
const Rules = preload("res://viewer/rules.gd")
const HeroEffects = preload("res://viewer/hero_effects.gd")
const Globals = preload("res://viewer/globals.gd")
const SkillCalls = preload("res://viewer/skill_calls.gd")
const FORTIFY := "fortify"
const OVERPOWER := "overpower"


static func _rx(p: String) -> RegEx:
	return SkillCalls._rx(p)


static func _plain(raw: String) -> Array:
	return SkillCalls.plain_of(_rx("\\|4\\w+:(\\w+);").sub(raw, "$1", true))


## What a stack of a keyword is, by its own description or by the text of its power's buff: {what, f, times, each (by the stack, else as long as
## there is one), most, lasts ("": the text does not say), lost (a direct blow takes one)}; {} for no such text.
static func kind(text: String, shown: Callable) -> Dictionary:
	var got := _plain(text)
	var s := _rx("\\s+").sub(got[0], " ", true)
	var m := _rx("\\b(?:(attack speed|armor|damage) increased|increases your (attack speed|armor|damage)) by <(\\d+)> (per stack|while active)").search(s)
	var most := _rx("(?:stacks|stores) up to (<\\d+>|\\d+)").search(s)
	if m == null or most == null:
		return {}
	var said := func(x: String) -> String: return String(shown.call(got[1][int(x)]))
	var lasts := _rx("each lasts for (<\\d+>|\\d+) seconds?").search(s)
	var what := m.get_string(1) + m.get_string(2)
	return {"what": {"attack speed": "speed"}.get(what, what), "f": said.call(m.get_string(3)), "times": String(got[1][int(m.get_string(3))]).contains("x"), "each": m.get_string(4) == "per stack",
		"most": _n(most.get_string(1), said), "lasts": _n(lasts.get_string(1), said) if lasts != null else "", "lost": s.contains("direct damage consumes") or s.contains("direct damage removes")}


## A form he takes, by its keyword's text: "Demonform increases your Maximum Life by [..] and Demonology Skill damage by [..]", "Shadowform .. Can hold up to
## [..] stacks", "Arbiter form grants [15|x%|] increased Movement Speed". `tags`: a skill tag's shown name -> its hashes. {of (the power its numbers are
## of, "": none), most, lines: [{what, f, times, tags}], ..as kind()}, {} when it is none.
static func form(text: String, shown: Callable, tags: Dictionary) -> Dictionary:
	var got := _plain(text)
	var s := _rx("\\s+").sub(got[0], " ", true)
	var said := func(x: String) -> String: return String(shown.call(got[1][int(x)]))
	var times := func(x: String) -> bool: return String(got[1][int(x)]).contains("x%")
	var lines := []
	var m := _rx("^\\w+ increases your maximum life by <(\\d+)> and (\\w+) skill damage by <(\\d+)>").search(s)
	if m != null and tags.has(m.get_string(2)):
		lines = [{"what": "life", "f": said.call(m.get_string(1)), "times": times.call(m.get_string(1))},
			{"what": "damage", "f": said.call(m.get_string(3)), "times": times.call(m.get_string(3)), "tags": tags[m.get_string(2)]}]
	m = _rx("^\\w+ form grants <(\\d+)> increased movement speed").search(s)
	if m != null:
		lines = [{"what": "move", "f": said.call(m.get_string(1)), "times": times.call(m.get_string(1))}]
	m = _rx("^\\w+ grants .*\\bcan hold up to (<\\d+>|\\d+) stacks").search(s)
	if lines.is_empty() and m == null:
		return {}
	var of := _rx("PowerTag\\.(\\w+)\\.").search(text)
	return {"of": of.get_string(1) if of != null else "", "what": "none", "f": "0", "times": false, "each": false, "lost": false, "lasts": "", "most": _n(m.get_string(1), said) if m != null else "1", "lines": lines}


## `raw`: a description or an upgrade's; `kinds`: the keywords' names, small letters; `name`: the skill's shown name.
## {gives: [{kind, n or f, at (cast, hit, crit, kill, second), every (formula), nth, chance, over, passive}], pays: [{kind ("": none asked), take (formula, "all", ""),
## f, each, most}], heap: {f, what, n (all at once) or most (a sum), full: {f}, lost, on}}
static func read(raw: String, shown: Callable, kinds: Array, name: String) -> Dictionary:
	var out := {"gives": [], "pays": [], "heap": {}, "more": []}
	var got := _plain(raw)
	var numbers: Array = got[1]
	var said := func(x: String) -> String: return String(shown.call(numbers[int(x)])) if x.is_valid_int() and int(x) < numbers.size() else ""
	var word := "(%s)" % ("|".join(kinds) if not kinds.is_empty() else "(?!)")
	for p in String(got[0]).split("\n"):
		var line := p.strip_edges()
		if line == "" or _rx("^[a-z ]+:\\s*<\\d+>").search(line) != null:
			continue
		var passive := line.begins_with("passive")
		line = _rx("^(?:passive|active)\\s*:\\s*").sub(line, "")
		var becomes := _rx("(?:\\btransforms you into|\\bto enter|\\bas an?) %s(?: for <(\\d+)> seconds?)?" % word).search(line)
		if becomes != null and not line.contains("th attack"):      # (a form of the class's: form())
			out.gives.append({"at": "cast", "every": "", "nth": "", "chance": "", "over": false, "kind": becomes.get_string(1), "f": "1", "passive": passive, "lasts": said.call(becomes.get_string(2)) if becomes.get_string(2) != "" else ""})
		elif _rx("^\\W*%s\\W*$" % word).search(line) != null:      # (in the list of what it gives while it lasts)
			out.gives.append({"at": "second", "every": "1", "nth": "", "chance": "", "over": false, "kind": line.lstrip(" *-.").rstrip(" ."), "f": "1", "passive": false})
		if line.contains("channel"):
			continue
		_heap(line, said, out)
		for q in _rx("(?<=[.!])(?<!max\\.)\\s+").sub(line, "\u0001", true).split("\u0001"):
			if _more(q, said, out.more):
				continue
			var pays: Dictionary = _pay(q, said, word, name.to_lower())
			if not pays.is_empty():
				out.pays.append(pays)
				continue
			for one in _gives(q, said, word):
				out.gives.append(one.merged({"passive": passive}))
	return out


# "Surround yourself with up to {5} protective shadows. Gain [8%] Resistance to All Elements per active shadow. If you have the maximum amount of shadows,
# direct damage is reduced by [20%]. Each time you take direct damage, a shadow is consumed." and "Your damage is increased by [5%] (max. [150%])
# each time you take or deal damage with a skill while Grizzly Rage is active."
static func _heap(line: String, said: Callable, out: Dictionary) -> void:
	var many := _rx("\\byourself with up to <(\\d+)>[a-z ]* (\\w+?)s\\. gain <(\\d+)> (resistance to all elements|armor|damage reduction|movement speed) per active \\2").search(line)
	if many != null:
		var full := _rx("maximum amount of %ss, direct damage is reduced by <(\\d+)>" % many.get_string(2)).search(line)
		out.heap = {"n": said.call(many.get_string(1)), "f": said.call(many.get_string(3)), "what": {"resistance to all elements": "resist", "armor": "armor", "damage reduction": "reduction", "movement speed": "move"}[many.get_string(4)],
			"full": said.call(full.get_string(1)) if full != null else "", "lost": line.contains("each time you take direct damage, a %s is consumed" % many.get_string(2)), "times": false, "on": []}
	var grows := _rx("\\byour damage is increased by <(\\d+)> \\(max\\. <(\\d+)>\\) each time you (take or deal|take|deal) damage").search(line)
	if grows != null:
		out.heap = {"f": said.call(grows.get_string(1)), "most": said.call(grows.get_string(2)), "what": "damage", "full": "", "lost": false, "times": true,
			"on": (["hurt"] if grows.get_string(3).contains("take") else []) + (["hit"] if grows.get_string(3).contains("deal") else [])}


const OF_STACKS := {"movement speed": "move", "critical strike chance": "crit_chance", "dodge chance": "dodge", "armor": "armor", "damage reduction": "reduction"}
# An upgrade of a skill that heaps up its own: [{what, f, least (so many must be there, given once; "": by each)}, {what: "keeps", f: a chance},
# {what: "heals", f: a share of his life}]. "Each active Dark Shroud shadow grants you <n> Movement Speed"; "While you have at least <1> active shadow from
# Dark Shroud, gain <n> Critical Strike Chance"; "... shadows have a <n> chance to not be consumed"; "You Heal for <n> of your Maximum Life when a ... is consumed".
static func _more(q: String, said: Callable, out: Array) -> bool:
	var kinds := "|".join(OF_STACKS.keys())
	var m := _rx("^each active [a-z ]+ grants you <(\\d+)> (%s)" % kinds).search(q)
	if m != null:
		out.append({"what": OF_STACKS[m.get_string(2)], "f": said.call(m.get_string(1)), "least": ""})
		return true
	m = _rx("\\bwhile you have at least <(\\d+)> active \\w+ from [a-z ]+, gain <(\\d+)> (%s)" % kinds).search(q)
	if m != null:
		out.append({"what": OF_STACKS[m.get_string(3)], "f": said.call(m.get_string(2)), "least": said.call(m.get_string(1))})
		return true
	m = _rx("<(\\d+)> chance to not be consumed").search(q)
	if m != null:
		out.append({"what": "keeps", "f": said.call(m.get_string(1)), "least": ""})
		return true
	m = _rx("\\bheal for <(\\d+)> of your maximum life when an? [a-z ]+ is consumed").search(q)
	if m != null:
		out.append({"what": "heals", "f": said.call(m.get_string(1)), "least": ""})
	return m != null


static func _pay(q: String, said: Callable, word: String, name: String) -> Dictionary:
	var v := _rx("<(\\d+)> (?:increased|bonus) damage\\b(?! to\\b)|(?<!critical strike )\\bdamage (?:bonus )?(?:is |are )?(?:also )?(?:further )?(?:increased )?by <(\\d+)>").search(q)
	if v == null:
		return {}
	var f: String = said.call(v.get_string(1) + v.get_string(2))
	var takes := _rx("\\b(?:consumes?|spends?) (?:up to )?(?:(one|all|a|<\\d+>|\\d+) )?(?:of your )?(?:(?:stacks?|charges?) of )?%s\\b" % word).search(q)
	var up := _rx(",? up to (?:a maximum of )?<(\\d+)>").search(q, v.get_end())
	var most: String = said.call(up.get_string(1)) if up != null and not q.substr(up.get_end()).begins_with(" stack") else ""
	if takes != null:
		var n := takes.get_string(1)
		return {"kind": takes.get_string(2), "take": "all" if n == "all" else said.call(n.trim_prefix("<").trim_suffix(">")) if n.begins_with("<") else n if n.is_valid_int() else "1",
			"f": f, "each": _rx("\\b(?:per|for each|for every|each)\\b").search(q) != null, "most": most}
	var each := _rx("\\b(?:per|for each|for every) (?:active )?(?:stack of )?%s\\b" % word).search(q)
	var has := _rx("\\b(?:while|if|whenever) you have (?:a stack of )?%s\\b" % word).search(q)
	if each != null or has != null:
		return {"kind": (each if each != null else has).get_string(1), "take": "", "f": f, "each": each != null, "most": most}
	# the skill's own blow, and nothing asked: "Clash deals [..x%] increased damage"
	var plain := _rx("^\\Q%s\\E(?:'s?)?(?: now)? (?:deals? <\\d+> increased damage|damage is increased by <\\d+>)(?=\\s*(?:\\.|$)|,? but\\b|,? and (?:will|has|its)\\b)" % name).search(q) if name != "" else null
	return {"kind": "", "take": "", "f": f, "each": false, "most": ""} if plain != null else {}


static func _gives(q: String, said: Callable, word: String) -> Array:
	var out := []
	var chance := _rx("<(\\d+)> chance").search(q)
	var also := {"at": "cast", "every": "", "nth": "", "chance": said.call(chance.get_string(1)) if chance != null else "", "over": false}
	var beat := _rx("\\b(?:once )?(?:every|per) <(\\d+)> seconds?\\b").search(q)
	var nth := _rx("\\bevery <(\\d+)>(?:st|nd|rd|th) \\w+").search(q)
	if beat != null or _rx("\\b(?:every|each|per) second\\b").search(q) != null:
		also.at = "second"
		also.every = said.call(beat.get_string(1)) if beat != null else "1"
	elif nth != null:
		also.nth = said.call(nth.get_string(1))
	elif _rx("\\d(?:st|nd|rd|th) attack|\\bfreez|\\bblock|\\binjured|\\bwhile (?!active)|\\bafflicted|\\bas long as|\\bexpire|\\bbreaking|\\bmove through|\\blucky hit|\\bbased on|\\bdistance|\\bmeter").search(q) != null:
		return []
	elif _rx("\\bcritically str").search(q) != null:
		also.at = "crit"
	elif _rx("\\bkills?\\b|\\bkilling\\b|\\bdies\\b").search(q) != null:
		also.at = "kill"
	elif _rx("\\bhits?\\b|\\bhitting\\b|\\bstrik(?:e|es|ing)\\b|\\bclobbering\\b|\\bimpale\\b|\\bdealing damage\\b|\\bimpact damage\\b|\\bdamages\\b").search(q) != null:
		also.at = "hit"
	elif _rx("\\b(?:when|whenever|if|after|each time|every time|until|for each|for every)\\b(?! cast\\b| you cast\\b| you use\\b)").search(q) != null:
		return []
	var many := _rx("\\boverfills? your %s by (<\\d+>|\\d+)" % word).search(q)
	if many != null:
		out.append(also.merged({"kind": many.get_string(1), "f": _n(many.get_string(2), said), "over": true}, true))
		return out
	if _rx("\\b(?:grant\\w*|gain\\w*|generat\\w+|giv\\w+)\\b").search(q) != null and not q.contains("instead"):
		for m in _rx("(<\\d+>|\\d+|\\ba) (?:additional )?(?:(?:stacks?|charges?) of )?%s\\b" % word).search_all(q):
			out.append(also.merged({"kind": m.get_string(2), "f": _n(m.get_string(1), said)}, true))
		if out.is_empty():
			for m in _rx("\\b(?:grants|generates) %s\\b" % word).search_all(q):
				out.append(also.merged({"kind": m.get_string(1), "f": "1"}, true))
	for form in ["\\bfortif(?:y|ies|ied)(?: you)?(?: and your allies)?(?: for)? <(\\d+)>(%?)", "<(\\d+)>(%?) (?:of )?(?:your )?maximum life(?: \\([^)]*\\))? as fortify", "\\bgrants (?:you )?<(\\d+)>(%?) fortify"]:
		var m := _rx(form).search(q)
		if m != null:
			var f: String = said.call(m.get_string(1))
			var spread := _rx("\\bover (?:<(\\d+)> seconds|its duration)").search(q)
			out.append(also.merged({"kind": FORTIFY, "f": "(%s) / 100" % f if m.get_string(2) == "%" else f, "spread": (said.call(spread.get_string(1)) if spread.get_string(1) != "" else "@its") if spread != null else ""}, true))
			break
	return out


static func _n(x: String, said: Callable) -> String:
	return "1" if x == "a" else said.call(x.trim_prefix("<").trim_suffix(">")) if x.begins_with("<") else x


# ---- in the fight ----------------------------------------------------------------------------------------------------
var heaps := {}        # keyword or "own:<power>" -> {n, left, k (what a stack of it is)}
var fort := 0.0        # life held by Fortify
var _beats := []       # [{left, wait, every, give, use}]: "every second for the duration"
var _uses := {}        # power -> times used, for "every 3rd"
var _bar := {}         # "<power>:<n>" -> s to the next, for "Passive: ... every n seconds"
var _drips := []       # [{left, rate}]: Fortify "over n seconds"
var _steps := 0.0      # s he has moved since a stack went by it
const SHADOWS := "shadowform"
var _at := Vector3.ZERO


func clear() -> void:
	heaps = {}
	fort = 0.0
	_steps = 0.0
	_beats = []
	_bar = {}
	_drips = []


func count(id: String) -> int:
	return int(heaps[id].n) if heaps.has(id) else 0


func gain(c, id: String, n: int, over := false, k := {}) -> void:
	if k.is_empty():
		k = c.stats.stack_kinds().get(id, {})
		if not k.is_empty():
			k = k.merged({"most": int(k.most) + WayFight.more_most(c.stats, id)}, true)
	if k.is_empty() or n <= 0:
		return
	var was := count(id)
	var now := was + n if over else maxi(was, mini(was + n, int(k.most)))
	heaps[id] = {"n": now, "left": float(k.lasts) if float(k.lasts) > 0.0 else INF, "k": k}
	if now != was:
		print("combat: the hero has %d of %s" % [now, id])
		_count(c, id)


func spend(c, id: String, n: int) -> int:
	var took := mini(n, count(id))
	if took > 0:
		heaps[id].n -= took
		_count(c, id)
	return took


# What its stacks give now goes into the sums (stats.gd, as the lines of hero_guard.gd).
func _count(c, id: String) -> void:
	var n := count(id)
	c.powers.end(c.stats, "stack:%s" % id)
	c.guard.counted.erase(id)
	if n <= 0:
		if (heaps[id].k.get("on", []) as Array).is_empty() or float(heaps[id].left) <= 0.0:
			heaps.erase(id)
		return
	var k: Dictionary = heaps[id].k
	if int(k.get("icon", 0)) != 0:
		var of: float = float(k.lasts) if float(k.lasts) > 0.0 else 1.0
		c.guard.counted[id] = {"icon": int(k.icon), "left": minf(of, float(heaps[id].left)), "of": of, "n": n}
	var base := {"id": int(k.get("power", 0)), "seconds": 0.0, "passive": true, "stacks": 1, "s": 0, "n": 0, "percent": true}
	var lines := [base.merged({"what": k.what, "v": float(k.v) * (n if k.each else 1), "times": k.times}, true)]
	if float(k.get("full", 0.0)) > 0.0 and n >= int(k.most):
		lines.append(base.merged({"what": "reduction", "v": float(k.full), "times": false, "n": 1}, true))
	for m in k.get("more", []):
		if m.what not in ["keeps", "heals"] and n >= int(m.least):
			lines.append(base.merged({"what": m.what, "v": float(m.v) * (n if int(m.least) == 0 else 1), "times": false, "n": 1 + lines.size()}, true))
	for m in k.get("lines", []):
		lines.append(base.merged(m, true).merged({"n": 1 + lines.size()}, true))
	lines = lines.filter(func(l): return l.what != "none")
	if not lines.is_empty():
		c.powers.begin(c.stats, "stack:%s" % id, lines)


## A skill is used: what it spends makes its blow greater.
func used(c, use: Dictionary) -> void:
	if not Rules.flag("fight.stacks", true):
		return
	_uses[int(use.get("power", -1))] = int(_uses.get(int(use.get("power", -1)), 0)) + 1
	var times := 1.0
	use.erase("overpowers")
	for p in use.get("pays", []):
		var n := count(p.kind) if p.kind != "" else 1
		if int(p.take) > 0:
			n = spend(c, p.kind, int(p.take)) if n > 0 else 0
		if n > 0:
			if p.kind == OVERPOWER:
				use["overpowers"] = true      # (its numbers' colour, fight_numbers.gd)
			var v: float = float(p.v) * (n if p.each else 1)
			times *= 1.0 + (minf(v, float(p.most)) if float(p.most) > 0.0 else v)
	if times != 1.0 or use.has("stack_times"):
		use["points_times"] = float(use.get("points_times", 1.0)) / float(use.get("stack_times", 1.0)) * times
		use["stack_times"] = times
	var h: Dictionary = use.get("heap", {})
	if not h.is_empty():
		h = h.merged({"lasts": float(h.lasts) * float(use.get("longer", 1.0))}, true)
		var id := "own:%d" % int(use.power)
		heaps.erase(id)
		if (h.on as Array).is_empty():
			gain(c, id, int(h.most), false, h)
		else:
			heaps[id] = {"n": 0, "left": float(h.lasts), "k": h}
	for g in use.get("gives_stacks", []):
		if g.at == "second" and not g.passive and float(use.get("lasting", 0.0)) > 0.0:
			_beats = _beats.filter(func(b): return not is_same(b.give, g))
			_beats.append({"left": float(use.lasting) * float(use.get("longer", 1.0)), "wait": float(g.every), "give": g, "use": use})


## An event of the fight (combat.gd _tell).
func event(c, what: String, use: Dictionary) -> void:
	if not Rules.flag("fight.stacks", true):
		return
	for g in use.get("gives_stacks", []) if what != "hurt" else []:
		if g.at == what and not g.passive and (int(g.nth) < 2 or int(_uses.get(int(use.get("power", -1)), 0)) % int(g.nth) == 0):
			_give(c, g)
	for id in heaps.keys():
		var k: Dictionary = heaps[id].k
		if what == "hurt" and k.lost and not WayFight.keeps(c.stats, id):
			var more: Array = k.get("more", [])
			if not more.any(func(m): return m.what == "keeps" and c.rng.randf() < float(m.v)) and spend(c, id, 1) > 0:
				for m in more:
					if m.what == "heals" and "life" in c.hero and float(c.hero.life) > 0.0:
						HeroEffects.heal(c.stats, c.hero, float(m.v) * float(c.hero.life_max))
		elif what in k.get("on", []) and (what == "hurt" or use.get("learned", false)) and count(id) < int(k.most):
			heaps[id].n += 1
			_count(c, id)


func _give(c, g: Dictionary) -> void:
	if float(g.chance) > 0.0 and c.rng.randf() >= float(g.chance):
		return
	if g.kind != FORTIFY:
		gain(c, g.kind, roundi(float(g.v)), g.over)
		if float(g.get("lasts", 0.0)) > 0.0 and heaps.has(g.kind):
			heaps[g.kind].left = float(g.lasts)
	elif "life_max" in c.hero:
		if float(g.spread) > 0.0:
			_drips.append({"left": float(g.spread), "rate": float(g.v) / float(g.spread)})
		else:
			_fortify(c, float(g.v))


## The share of his whole life Fortify gives back a second while `held` (a share of it too) is his.
static func fortify_drain(st, held: float) -> float:
	return lerpf(Globals.num(st, "flFortifiedHealthDrainPerSecondMin", 0.01), Globals.num(st, "flFortifiedHealthDrainPerSecondMax", 0.1), clampf(held, 0.0, 1.0))


func _fortify(c, share: float) -> void:
	fort = minf(float(c.hero.life_max), fort + share * float(c.hero.life_max))


func tick(c, dt: float) -> void:
	if c.hero == null or not Rules.flag("fight.stacks", true):
		return
	for id in heaps.keys():
		heaps[id].left -= dt
		if c.guard.counted.has(id) and float(heaps[id].k.lasts) > 0.0:
			c.guard.counted[id].left = float(heaps[id].left)
		if float(heaps[id].left) <= 0.0:
			heaps[id].n = 0
			_count(c, id)
	if count(SHADOWS) > 0:      # "any movement .. consumes stacks"; OURS, for no text tells how fast: class.shadow_seconds of moving for each
		if not c.guard.states.has("unhindered"):
			c.guard.states["unhindered"] = {}
		c.guard.states.unhindered[SHADOWS] = 0.25
		var at: Vector3 = (c.hero as Node3D).position if c.hero is Node3D else Vector3.ZERO
		if at != _at:
			_steps += dt
		_at = at
		if _steps >= Rules.num("class.shadow_seconds", 1.0):
			_steps = 0.0
			spend(c, SHADOWS, 1)
	for b in _beats.duplicate():
		b.left -= dt
		b.wait -= dt
		if float(b.wait) <= 0.0:
			b.wait += maxf(0.1, float(b.give.every))
			_give(c, b.give)
		if float(b.left) <= 0.0:
			_beats.erase(b)
	for d in _drips.duplicate():
		_fortify(c, float(d.rate) * minf(dt, float(d.left)))
		d.left -= dt
		if float(d.left) <= 0.0:
			_drips.erase(d)
	var now := {}
	for u in c.hero.skills if "skills" in c.hero else []:
		if u is Dictionary and int(u.get("level", 0)) <= int(c.hero.level):
			for i in (u.get("gives_stacks", []) as Array).size():
				var g: Dictionary = u.gives_stacks[i]
				if g.passive and g.at == "second":
					var key := "%d:%d" % [int(u.power), i]
					now[key] = float(_bar.get(key, g.every)) - dt
					if float(now[key]) <= 0.0:
						now[key] += maxf(0.1, float(g.every))
						_give(c, g)
	_bar = now
	if fort > 0.0 and "life" in c.hero and float(c.hero.life) > 0.0 and float(c.hero.life) < float(c.hero.life_max):
		var heals := minf(minf(fort, float(c.hero.life_max) * fortify_drain(c.stats.storage, fort / maxf(float(c.hero.life_max), 1.0)) * dt), float(c.hero.life_max) - float(c.hero.life))
		fort -= heals
		HeroEffects.heal(c.stats, c.hero, heals)      # ("healing received from all sources": HYPOTHESIS, this one too)
