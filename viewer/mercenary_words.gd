# What a mercenary's skills and talents do, read from their English descriptions with the numbers worked out from their records
# (docs/11_mercenaries.md). One reading for all: a sentence is known by its words, never by whose it is.
#
# skill():  {"cooldown", "hits": [{scalar, type, times, every (s), after (s), most (foes, 0: all near), crit}], "dots": [{scalar (a second), seconds,
#            type, at (the buff), chance}], "lays": [{cc | vulnerable, seconds, v, chance}], "zone": {seconds, every}, "weakens": {v, seconds},
#            "gives": [lines for the hero], "self": [what he gives himself], "left": [sentences not understood]}
# basic():  the same of the sentence that tells of his basic attack, which a core skill's text holds, with "name" and "fate"
# talent(): {"rules": [...], "left"}; each rule has "kind":
#   hero {lines}: as long as he is hired   aura {lays}: on the foes round him   foe {of, what, v, seconds}: what a foe his skill `of`
#   struck (or holds: "cc", "dot") suffers more   more {of, lays, dots, last, pierces, after}: that skill does this besides   iconic {less, lays, heal,
#   casts}: his iconic skill waits less, does this besides   at {event, ...}: something happens when the event comes, no sooner than `gap`
# From the game: every number, by the formulas the text names; the payload or the buff a {payload:...}, {dot:...} or {buffduration:...}
#   names (its token's hash is the dwID); the time between two ticks where the formula of a whole divides by it ("SF_2 / SF_4").
# HYPOTHESIS: a buff the text times but does not name as its damage ("{dot:BASIC_BLEED_TOOLTIP} ... over {buffduration:BLEED_BUFF}") is
#   the one that deals it, where it has damage of its own; "Languishing" and the like are those the skill with that word in its name holds.
# Besides in "more": size (its blows reach so much farther round), farther (he uses it from so much farther off), pull_every (it draws the foes to
#   him every so many seconds); in "iconic": knock (those near are thrown back), next.free (the hero's next skills cost nothing); "at" explodes
#   {of, chance, potions}, lucky {of, chance, lays}: a lucky hit of the hero on a foe that one holds. A skill's "pull": it draws those it struck.
#   A "foe" rule of "lucky": the hero's chance of a lucky hit on those ("15%[x]": it multiplies).
# "reduce enemies' Impairment Resistance by n% for m seconds" goes to what is laid on the foe: {"impair", "seconds"} (hero_states.gd longer).
extends RefCounted
const GameText = preload("res://viewer/game_text.gd")
const States = preload("res://viewer/states.gd")

const ELEMENTS := {"physical": 0, "bleeding": 0, "fire": 1, "burning": 1, "lightning": 2, "cold": 3, "poison": 4, "shadow": 5, "holy": 6}
const TAUNT := 4
# a control by its words -> its kind
const CONTROLS := [["\\btaunt(?:s|ing)?\\b", 4], ["\\bstun(?:s|ning|ned)?\\b", 2], ["\\bknock(?:s|ing)?(?: enemies| them)? down\\b", 11], ["\\bimmobiliz(?:es|ing|e)\\b", 1],
	["\\bdaz(?:es|ing|e)\\b", 7], ["\\bslow(?:s|ing)?\\b", 0], ["\\bfreez(?:es|ing|e)\\b", 10]]
# what the hero is given by the words of it -> stats.gd's name for it and whether the number is a part
const KINDS := [["damage reduction", "reduction"], ["resistance to all elements", "resist"], ["armor", "armor"], ["attack speed", "speed"], ["movement speed", "move"],
	["critical strike chance", "crit_chance"]]
const N := "([\\d.]+)"

static var _marks := {}
static func _re(text: String) -> RegEx:
	if not _marks.has(text):
		_marks[text] = RegEx.create_from_string(text)
	return _marks[text]


## The text of power `p` with its numbers worked out: "Slows enemies by 30% for 11 seconds", "dealing <P0> Physical damage" (the payload
## at place 0), "<D2>" (the damage over time of the buff at place 2).
static func plain(stats, p: Dictionary, desc: String) -> String:
	var t := _re("\\{/?(c_[a-z_]+|c|u)\\}").sub(desc.replace("\r", ""), "", true)
	t = _re("(?s)\\{if:[^}]*\\}(.*?)(\\{else\\}.*?)?\\{/if\\}").sub(t, "$1", true)
	t = _re("\\|4([^;|]*);[^ .,;)]*").sub(t, "$1", true)
	for m in _re("\\{dot:([^}]+)\\}([^.{]*?)\\{buffduration:([^}]+)\\}").search_all(t):
		for b in p.get("arBuffs", []):
			if int(b.get("dwID", 0)) & 0xFFFFFFFF == GameText.token_hash(m.get_string(3)) and String(((b.get("tDOT", {}) as Dictionary).get("tDamage", {}) as Dictionary).get("tHitpointScalar", {}).get("formula", "0")) != "0":
				t = t.replace(m.get_string(), "{dot:%s}%s{buffduration:%s}" % [m.get_string(3), m.get_string(2), m.get_string(3)])
	for m in _re("\\{(payload|dot|buffduration):([^}]+)\\}").search_all(t):
		var id := GameText.token_hash(m.get_string(2))
		var list: Array = p.get("arPayloads" if m.get_string(1) == "payload" else "arBuffs", [])
		var at := -1
		for i in list.size():
			if int(list[i].get("dwID", 0)) & 0xFFFFFFFF == id & 0xFFFFFFFF:
				at = i
		var put := "<%s%d>" % ["P" if m.get_string(1) == "payload" else "D", at]
		if m.get_string(1) == "buffduration":
			put = "{%s}" % String(list[at].get("tDuration", {}).get("formula", "0")) if at >= 0 else "?"
		t = t.replace(m.get_string(), put)
	t = t.replace("{Cooldown Time}", "{%s}" % String(p.get("tCooldownTime", {}).get("formula", "0")))
	for m in _re("\\[([^\\]|]*)(\\|([^\\]]*?)\\|?)?\\]").search_all(t):
		var v = stats.formula_value(p, m.get_string(1).replace("{", "(").replace("}", ")"), 0, 1)
		if v != null:
			t = t.replace(m.get_string(), _shown(float(v)) + ("%" if m.get_string(3).contains("%") else ""))
		else:
			t = t.replace(m.get_string(), m.get_string(1))
	for m in _re("\\{([^}]*)\\}").search_all(t):
		var v = stats.formula_value(p, m.get_string(1), 0, 1)
		t = t.replace(m.get_string(), _shown(float(v)) if v != null else "?")
	return t.replace("’", "'")


static func _shown(v: float) -> String:
	return str(snappedf(v, 0.001))


static func _sentences(t: String) -> Array:
	var out := []
	for line in t.split("\n", false):
		for m in _re("(.+?)(?:\\.(?=\\s|$)|$)").search_all(line.strip_edges()):
			if m.get_string(1).strip_edges() != "":
				out.append(m.get_string(1).strip_edges())
	return out


static func _num(s: String, mark: String, else_be := 0.0) -> float:
	var m := _re("(?i)" + mark).search(s)
	return float(m.get_string(1)) if m != null else else_be


static func _has(s: String, mark: String) -> bool:
	return _re("(?i)" + mark).search(s) != null


# The controls and the weakness a sentence names. `p`: its record, for a time the words leave out.
static func _lays(s: String, p: Dictionary, stats) -> Array:
	var out := []
	var chance := _num(s, N + "% chance", 100.0) / 100.0
	for c in CONTROLS:
		var m := _re("(?i)" + c[0]).search(s)
		if m == null:
			continue
		var l := {"cc": c[1], "v": 0.0}
		if c[1] == States.SLOW:
			l.v = _num(s.substr(m.get_start()), "by " + N + "%") / 100.0
			if l.v <= 0.0:
				continue
		l["seconds"] = _num(s.substr(m.get_start()), "for " + N + " second")
		if l.seconds <= 0.0:
			for b in p.get("arBuffs", []):
				if int((b.get("tCrowdControl", {}) as Dictionary).get("dwCCFlags", 0)) & (1 << int(c[1])):
					var v = stats.formula_value(p, String(b.get("tDuration", {}).get("formula", "0")), 0, 1)
					l.seconds = float(v) if v != null else 0.0
					break
		if chance < 1.0:
			l["chance"] = chance
		out.append(l)
	if _has(s, "vulnerable") and not _has(s, "vulnerable enem"):
		var l := {"vulnerable": true, "seconds": _num(s.substr(s.findn("vulnerable")), "for " + N + " second")}
		if chance < 1.0:
			l["chance"] = chance
		out.append(l)
	return out


static func _share(stats, p: Dictionary, m: RegExMatch, s: String) -> Dictionary:
	var blow := m.get_string(1) == "P"
	var list: Array = p.get("arPayloads" if blow else "arBuffs", [])
	var i := int(m.get_string(2))
	if i < 0 or i >= list.size():
		return {}
	var from: Dictionary = list[i] if blow else list[i].get("tDOT", {})
	var text := String((from.get("tDamage", {}) as Dictionary).get("tHitpointScalar", {}).get("formula", "0"))
	var v = stats.formula_value(p, text, 0, 1)
	if v == null or float(v) <= 0.0:
		return {}
	var word := _re("(?i)^\\s*(?:more )?([a-z]+) damage").search(s.substr(m.get_end()))
	var said: String = word.get_string(1).to_lower() if word != null else ""
	var type := int(ELEMENTS.get(said, -1))
	if type < 0:
		type = maxi(0, int(from.get("eForcedDamageType", from.get("eDamageType", -1))))
		type = type if type > 0 else maxi(0, int(p.get("eDamageType", 0)))
	var own := _re("^SF_(\\d+)$").search(text.strip_edges())
	if own != null:      # (one formula alone: what it says itself)
		text = String(((p.get("ptScriptFormulas", []) as Array)[int(own.get_string(1))].get("tFormula", {}) as Dictionary).get("formula", ""))
	var out := {"scalar": float(v), "type": type, "class_scalar": int(from.get("eClassBaseDamageScalar", -1)), "at": i}
	# "SF_2/SF_0*SF_1": a whole, its seconds over the time of a tick
	var d := _re("(SF_\\d+) ?/ ?(SF_\\d+)").search(text) if blow else null
	if d != null:
		var long = stats.formula_value(p, d.get_string(1), 0, 1)
		var tick = stats.formula_value(p, d.get_string(2), 0, 1)
		if long != null and tick != null and float(tick) > 0.0 and float(long) > float(tick):
			out["ticks"] = [roundi(float(long) / float(tick)), float(tick)]
	return out


static func _reads(stats, p: Dictionary, sentences: Array, lasts: float) -> Dictionary:
	var out := {"hits": [], "dots": [], "lays": [], "zone": {}, "gives": [], "self": [], "left": []}
	if sentences.any(func(o): return _has(o, "pull(?:s|ing) in")):
		out["pull"] = true
	var after := 0.0
	var count := 1
	var spread := false
	var most := 0
	for s in sentences:
		var known := false
		if _has(s, "^Cooldown:"):
			out["cooldown"] = _num(s, "^Cooldown: ?" + N)
			continue
		var wait := _num(s, "(?:arms?|explodes?) after " + N + " second")
		if wait > 0.0:
			after = wait
			known = true
		var n := _num(s, "(?:scatters|fires|launches|emits) " + N)
		if n > 1.0:
			count = int(n)
			spread = not _has(s, "at an enemy")
			known = true
		n = _num(s, "chains up to " + N)
		if n > 0.0:
			most = int(n)
			known = true
		n = _num(s, "bounces up to " + N + " times")
		if n > 0.0 and not out.hits.is_empty():
			out.hits[-1]["most"] = int(n) + 1
			out.hits[-1]["bounces"] = true
			known = true
		var zone := _num(s, "(?:an area for|on the ground for|for the next) " + N + " second")
		if zone > 0.0:
			out.zone = {"seconds": zone, "every": 1.0 if sentences.any(func(o): return _has(o, "every second")) else 0.0}
			known = true
		var within: bool = not (out.zone as Dictionary).is_empty() and _has(s, "within")
		var end := _has(s, "when the (?:chains?|tether)[a-z ]* expire")
		for m in _re("<([PD])(-?\\d+)>").search_all(s):
			var h := _share(stats, p, m, s)
			if h.is_empty():
				continue
			known = true
			var over := _num(s.substr(m.get_end()), "over " + N + " second")
			if m.get_string(1) == "D":
				h["seconds"] = over if over > 0.0 else lasts
				h["chance"] = _num(s.left(m.get_start()), N + "% chance", 100.0) / 100.0
				h["zone"] = within
				h["most"] = most if most > 0 else count if count > 1 else 0
				out.dots.append(h)
				if end == false and most > 0:
					after = h.seconds      # (what comes "when the chains expire")
				continue
			h.merge({"times": 1, "every": 0.0, "after": after, "most": most}, true)
			var each := _num(s, N + " times")
			if _has(s, "^the final .*more"):      # the last of the blows before it, besides
				if not out.hits.is_empty():
					out.hits[-1]["last"] = h.scalar
				continue
			if h.has("ticks"):
				h.times = h.ticks[0]
				h.every = h.ticks[1]
				h.scalar = h.scalar / h.times
				h.erase("ticks")
			elif each > 1.0:
				h.times = int(each)
			elif _has(s, "repeatedly deal"):
				h["lasts"] = lasts      # its beat is not told
			elif count > 1:
				h.times = count
				h["spread"] = spread
			elif _has(s, "burst of"):
				h["burst"] = true      # how many is not told
			h["one"] = _has(s, "at an enemy") and not _has(s, "explodes? .*<")
			h["crit"] = _num(s, N + "% increased critical strike chance") / 100.0
			out.hits.append(h)
		# what it gives the hero and himself
		var gives := []
		var red := _re("(?i)you gain " + N + "% damage reduction for each target, up to " + N + "%").search(s)
		if red != null:
			var t := 0.0
			for l in out.lays:
				t = maxf(t, float(l.get("seconds", 0.0)))
			gives.append({"what": "reduction", "v": float(red.get_string(1)) / 100.0, "total": float(red.get_string(2)) / 100.0, "each": true, "seconds": t})
		var away := _num(s, "redirecting " + N + "% of the damage")
		if away > 0.0:
			gives.append({"what": "reduction", "v": away / 100.0, "seconds": _num(s, "for " + N + " second")})
		if _has(s, "unstoppable"):
			var l := {"what": "free", "v": 1.0, "seconds": _num(s.substr(s.findn("unstoppable")), "for " + N + " second")}
			if _has(s, "allies|you "):
				gives.append(l)
			else:
				out.self.append(l)
			known = true
		if _has(s, "gaining .*for " + N + " second"):
			for k in KINDS:
				var v := _num(s, N + "% " + k[0])
				if v > 0.0:
					out.self.append({"what": k[1], "v": v / 100.0, "seconds": _num(s, "for " + N + " second")})
					known = true
		var same := _re("(?i)grants " + N + "% ([a-z ]+?) to you for the same duration").search(s)
		if same != null:
			for k in KINDS:
				if k[0] == same.get_string(2).to_lower():
					gives.append({"what": k[1], "v": float(same.get_string(1)) / 100.0, "seconds": float(out.self[0].seconds) if not out.self.is_empty() else lasts})
		var heal := _re("(?i)every " + N + " swings, \\w+ heals you for " + N + "%").search(s)
		if heal != null:
			out["heal_every"] = [int(float(heal.get_string(1))), float(heal.get_string(2)) / 100.0]
			known = true
		var fort := _num(s, "fortifying you for " + N + "%")
		if fort > 0.0:
			gives.append({"what": "fortify", "v": fort / 100.0, "seconds": 0.0})
		out.gives.append_array(gives)
		known = known or not gives.is_empty()
		var less := _num(s, "reducing their damage dealt by " + N + "%")
		if less > 0.0:
			out["weakens"] = {"v": less / 100.0, "seconds": out.zone.get("seconds", _num(s, "for " + N + " second", lasts))}
			known = true
		if not _has(s, "instead$"):
			for l in _lays(s, p, stats):
				l["zone"] = within and _has(s, "enemies within")
				l["last"] = _has(s, "^the final ")
				l["one"] = _has(s, "at an enemy")
				l["after"] = end
				out.lays.append(l)
				known = true
		if not known:
			out.left.append(s)
	return out


const CORE := "(?i)mercenary core skill alters"

## A skill of his: `desc` its English text, `lasts` how long a reinforcement stays for it (MercenaryClass flPowerDuration).
static func skill(stats, p: Dictionary, desc: String, lasts: float) -> Dictionary:
	var said := []
	for s in _sentences(plain(stats, p, desc)):
		if _re(CORE).search(s) != null:
			break
		said.append(s)
	var out := _reads(stats, p, said, lasts)
	if not out.has("cooldown"):
		out["cooldown"] = 0.0
	return out


## His basic attack as the text of the core skill that goes with it tells it; {} for a skill that is no core skill.
static func basic(stats, p: Dictionary, desc: String) -> Dictionary:
	var said := []
	var on := false
	var name := ""
	var fate := ""
	for s in _sentences(plain(stats, p, desc)):
		if _re(CORE).search(s) != null:
			on = true
		elif on and s.begins_with("Basic Attack:"):
			name = s.trim_prefix("Basic Attack:").strip_edges()
		elif on and s.begins_with("Fate:"):
			fate = s.trim_prefix("Fate:").strip_edges()
		elif on and not s.begins_with("Weapon:"):
			said.append(s)
	if not on:
		return {}
	var out := _reads(stats, p, said, 0.0)
	out["name"] = name
	out["fate"] = fate
	return out


# ---- talents ---------------------------------------------------------------------------------------------------------

static func _stems(text: String) -> Array:
	var out := []
	for m in _re("[A-Za-z]+").search_all(text):
		var w := m.get_string().to_lower()
		if not (w in ["of", "the", "s"]):
			out.append(w.trim_suffix("s").left(5))
	return out


## The powers a sentence names. `names`: the shown name of each of his -> its power.
static func named(s: String, names: Dictionary) -> Array:
	var out := []
	var words := _stems(s)
	for n in names:
		var want := _stems(n)
		want.sort()
		for i in words.size() - want.size() + 1:
			var here := words.slice(i, i + want.size())
			here.sort()
			if here == want:
				if not out.has(names[n]):
					out.append(names[n])
				break
	if not out.is_empty():
		return out
	# one word of a name that no other has ("Languishing", "a chained target")
	for n in names:
		for w in _stems(n):
			if w.length() >= 5 and words.has(w) and names.keys().filter(func(o): return _stems(o).has(w)).size() == 1 and not out.has(names[n]):
				out.append(names[n])
	return out


## A talent of his, or his iconic skill. `iconic`: the shown name of that, `me`: this one is it.
static func talent(stats, p: Dictionary, desc: String, names: Dictionary, iconic: String, me := false) -> Dictionary:
	var rules := []
	var left := []
	var all := _sentences(plain(stats, p, desc))
	var steps := []
	for s in all:
		var step := _re("(?i)^" + N + " stacks *: " + N + "% movement speed").search(s)
		if step != null:
			steps.append([int(float(step.get_string(1))), float(step.get_string(2)) / 100.0])
	for s in all:
		var of := named(s, names)
		var had := rules.size()
		var t := _num(s, "(?:for|within|last) " + N + " second")
		var gap := 0.0
		for o in all:
			gap = maxf(gap, _num(o, "once every " + N + " second"))
		if _has(s, "^cooldown:"):
			rules.append({"kind": "wait", "seconds": _num(s, N)})
		elif _has(s, "once every " + N + " second"):
			continue
		# ---- the iconic skill and what belongs to it
		elif _has(s, iconic + "(?:'s)? cooldown is reduced by " + N + "%"):
			rules.append({"kind": "iconic", "less": _num(s, "by " + N + "%") / 100.0})
		elif _has(s, "^when \\w+'s " + iconic + " is triggered"):
			var r := {"kind": "iconic", "lays": _lays(s, {}, stats), "heal": _num(s, "heals you for " + N + "%") / 100.0, "casts": of if _has(s, "casts") else []}
			var next := _re("(?i)your next " + N + " core skills within " + N + " seconds deal " + N + "%").search(s)
			if next != null:
				r["next"] = {"n": int(float(next.get_string(1))), "seconds": float(next.get_string(2)), "v": float(next.get_string(3)) / 100.0, "free": _has(s, "cost no resource")}
			if _has(s, "knocks? back close"):
				r["knock"] = true
			if not (r.lays as Array).is_empty() or r.heal > 0.0 or not (r.casts as Array).is_empty() or r.has("next") or r.has("knock"):
				rules.append(r)
		elif me and _has(s, "damaged for at least " + N + "%"):
			rules.append({"kind": "saves", "from": _num(s, "at least " + N + "%") / 100.0, "lays": _lays(s, {}, stats), "free": _num(s, "unstoppable for " + N + " second")})
		elif me and not steps.is_empty():
			if _has(s, "resets after " + N):
				rules.append({"kind": "stacks", "steps": steps, "seconds": _num(s, "resets after " + N)})
		elif me and _has(s, "marking them for " + N):
			rules.append({"kind": "marks", "seconds": _num(s, "marking them for " + N)})
		elif me and _has(s, "killing a marked enemy restores " + N):
			rules.append({"kind": "marked", "restore": _num(s, "restores " + N), "less": _num(s, "cooldown by " + N)})
		elif me and _has(s, "into a ferocious demon for " + N):
			rules.append({"kind": "form", "seconds": _num(s, "demon for " + N)})
		elif me and _has(s, "^curse of \\w+:"):
			var c := {"kind": "curse", "name": _re("(?i)^curse of (\\w+):").search(s).get_string(1).to_lower(), "lays": _lays(s, {}, stats), "dots": []}
			for m in _re("<(D)(-?\\d+)>").search_all(s):
				var d := _share(stats, p, m, s)
				if not d.is_empty():
					d["seconds"] = _num(s, "over " + N + " second")
					c.dots.append(d)
			rules.append(c)
		# ---- what something that happens sets off
		elif _has(s, "^when you use a healing potion"):
			rules.append({"kind": "at", "event": "potion", "gap": gap, "lays": _lays(s, {}, stats), "where": "self"})
		elif _has(s, "^if you become crowd controlled"):
			var hit := {}
			for m in _re("<(P)(-?\\d+)>").search_all(s):
				hit = _share(stats, p, m, s)
			rules.append({"kind": "at", "event": "controlled", "gap": gap, "lays": _lays(s, {}, stats), "hit": hit, "where": "foe"})
		elif _has(s, "^when you or \\w+ deal direct damage to an enemy inflicted with .*bleeding"):
			rules.append({"kind": "at", "event": "hits_dot", "gap": 0.0, "heal": _num(s, "heal for " + N + "%") / 100.0})
		elif _has(s, "^direct damage to an elite grants you"):
			rules.append({"kind": "at", "event": "hits_elite", "gap": 0.0, "gives": [{"what": "move", "v": _num(s, N + "% movement speed") / 100.0, "seconds": t}]})
		elif _has(s, "cooldown resets when you cast an ultimate"):
			rules.append({"kind": "at", "event": "ultimate", "gap": 0.0, "ready": of})
		elif _has(s, "cooldown is reduced by " + N + " seconds when"):
			rules.append({"kind": "at", "event": "dies_of", "gap": 0.0, "of": of, "less": _num(s, "reduced by " + N)})
		elif _has(s, "^your active cooldowns are reduced by " + N):
			rules.append({"kind": "at", "event": "hits_of", "gap": 0.0, "of": of, "hurry": _num(s, "reduced by " + N)})
		elif _has(s, "killed within .* explode"):
			for m in _re("<(P)(-?\\d+)>").search_all(s):
				rules.append({"kind": "at", "event": "dies_in", "gap": 0.0, "of": of, "hit": _share(stats, p, m, s), "where": "foe"})
		elif _has(s, "^damaging an? .* detonates"):
			for m in _re("<(P)(-?\\d+)>").search_all(s):
				rules.append({"kind": "at", "event": "hits_held", "gap": 0.0, "of": of, "hit": _share(stats, p, m, s), "where": "foe"})
		elif _has(s, "^you restore " + N + " resource per second while inside"):
			rules.append({"kind": "inside", "of": of, "give": _num(s, "restore " + N)})
		elif _has(s, "^you instantly kill .* with less than " + N + "% life"):
			rules.append({"kind": "ends", "of": of, "below": _num(s, "less than " + N + "%") / 100.0, "elites": not all.any(func(o): return _has(o, "not work on elites"))})
		elif _has(s, "^directly damaging an? \\w+ enemy heals you for"):
			if not rules.is_empty() and rules[-1].kind == "holds":
				rules[-1]["heal"] = _num(s, "heals you for " + N + "%") / 100.0
				had = -1
		elif _has(s, "consecrates enemies for " + N):
			rules.append({"kind": "holds", "of": of, "seconds": t, "heal": 0.0})
		elif _has(s, "^if \\w+'s .* hits the target .* explodes on them") and of.size() == 2:
			rules.append({"kind": "then", "of": [of[0] if s.find(_name_of(of[0], names)) < s.find(_name_of(of[1], names)) else of[1]],
				"casts": [of[1] if s.find(_name_of(of[0], names)) < s.find(_name_of(of[1], names)) else of[0]]})
		elif _has(s, "^when one of .* explodes, it has a " + N + "% chance to drop an? healing potion"):
			rules.append({"kind": "at", "event": "explodes", "gap": 0.0, "of": of, "chance": _num(s, "has a " + N + "%") / 100.0, "potions": 1})
		elif _has(s, "^lucky hit: attacks against .* up to an? " + N + "% chance") and not of.is_empty():
			var l := _lays(s, {}, stats)
			for one in l:
				one.erase("chance")      # (it is rolled once, with the skill's own)
			if not l.is_empty():
				rules.append({"kind": "at", "event": "lucky", "gap": 0.0, "of": of, "chance": _num(s, "up to an? " + N + "%") / 100.0, "lays": l})
		# ---- what the foes he struck or holds suffer
		elif _has(s, "you gain " + N + "% lucky hit chance against") and all.any(func(o): return not named(o, names).is_empty()):
			# ("During this time ... against those targets": whose and for how long stands in the sentence before)
			var of_it := of
			for o in all:
				if of_it.is_empty():
					of_it = named(o, names)
				if t <= 0.0:
					t = _num(o, "(?:for|within|last) " + N + " second")
			rules.append({"kind": "foe", "of": of_it, "what": "lucky", "v": _num(s, "you gain " + N + "%") / 100.0, "times": true, "seconds": t})
		elif _has(s, "causing your next hit against them"):
			rules.append({"kind": "foe", "of": of, "what": "damage", "v": _num(s, "deal " + N + "%") / 100.0, "times": true, "seconds": t, "once": true, "gap": gap})
		elif _has(s, N + "% increased damage per .* stuck"):
			rules.append({"kind": "foe", "of": of, "what": "damage", "v": _num(s, N + "% increased damage") / 100.0, "times": true, "seconds": 0.0, "stacks": true})
		elif _has(s, N + "% increased (?:damage|critical strike damage)") and not _has(s, "^\\w+'s final") and not _has(s, "^allies"):
			var r := {"kind": "foe", "what": "dot" if _has(s, "increased damage over time") else "crit_damage" if _has(s, "increased critical strike damage") else "damage",
				"v": _num(s, N + "% increased") / 100.0, "times": not _has(s, "increased critical"), "seconds": t}
			if _has(s, "to enemies taunted"):
				r["cc"] = [TAUNT]
			elif _has(s, "crowd control effects"):
				r["cc"] = []
			elif not of.is_empty():
				r["of"] = of
			if r.has("cc") or r.has("of"):
				rules.append(r)
		elif _has(s, "^allies gain " + N + "% critical strike chance against enemies affected"):
			rules.append({"kind": "foe", "of": of, "what": "crit_chance", "v": _num(s, N + "%") / 100.0, "times": false, "seconds": 0.0})
		elif _has(s, "^allies affected by .* deal " + N + "% increased damage"):
			rules.append({"kind": "more", "of": of, "gives": [{"what": "damage", "v": _num(s, "deal " + N + "%") / 100.0, "times": true, "seconds": 0.0}]})
		elif _has(s, "^while \\w+ has .* enemies around .* deal " + N + "% reduced damage"):
			rules.append({"kind": "more", "of": of, "weakens": _num(s, "deal " + N + "%") / 100.0})
		# ---- what his skills do besides
		elif _has(s, "further increases your attack speed by " + N + "%"):
			rules.append({"kind": "more", "of": of, "gives": [{"what": "speed", "v": _num(s, "by " + N + "%") / 100.0, "seconds": 0.0}]})
		elif _has(s, "now pierces"):
			rules.append({"kind": "more", "of": of, "pierces": true})
		elif _has(s, "now detonate after only " + N):
			rules.append({"kind": "more", "of": of, "after": _num(s, "after only " + N)})
		elif _has(s, "you and \\w+ gain " + N + "% crowd control duration"):
			rules.append({"kind": "holds_longer", "v": _num(s, "gain " + N + "%") / 100.0})
		elif _has(s, "^\\w+ grants you " + N + "%|^you gain " + N + "% attack speed for .* whenever"):
			for k in KINDS:
				if _has(s, N + "% " + k[0]):
					var l := {"what": k[1], "v": _num(s, N + "%") / 100.0, "percent": true, "seconds": t}
					if _has(s, "whenever \\w+ damages an enemy"):
						l["total"] = _num(s, "up to " + N + "%") / 100.0
						l["stacks"] = maxi(1, roundi(l.total / maxf(l.v, 0.0001)))
						rules.append({"kind": "at", "event": "he_hits", "gap": 0.0, "gives": [l]})
					else:
						rules.append({"kind": "hero", "lines": [l]})
					break
		elif _has(s, "slows surrounding enemies"):
			rules.append({"kind": "aura", "lays": _lays(s, {}, stats)})
		elif _has(s, "^when \\w+ deals damage to an enemy"):
			rules.append({"kind": "more", "of": [], "lays": _lays(s, {}, stats)})
		elif _has(s, "^\\w+'s \\w+ damage has a " + N + "% chance"):
			rules.append({"kind": "more", "of": [], "element": int(ELEMENTS.get(_re("^\\w+'s (\\w+) damage").search(s).get_string(1).to_lower(), -1)), "lays": _lays(s, {}, stats)})
		elif not of.is_empty() and not _has(s, "lucky hit"):
			var r := {"kind": "more", "of": of, "lays": _lays(s, {}, stats), "dots": []}
			if _has(s, "^\\w+'s final .* deals " + N + "% increased damage"):
				r["last"] = _num(s, "deals " + N + "%") / 100.0
			if _has(s, "gains? " + N + "% size"):
				r["size"] = _num(s, "gains? " + N + "% size") / 100.0
			if _has(s, "travel " + N + "% farther"):
				r["farther"] = _num(s, "travel " + N + "%") / 100.0
			if _has(s, "pulls in enemies every " + N + " second"):
				r["pull_every"] = _num(s, "enemies every " + N)
			if _has(s, "reduce.* impairment resistance by " + N + "% for " + N + " second"):
				r["lays"] = (r.lays as Array) + [{"impair": _num(s, "impairment resistance by " + N + "%") / 100.0, "seconds": _num(s, "impairment resistance by [\\d.]+% for " + N)}]
			elif _has(s, "impairment resistance"):
				left.append("Impairment Resistance")
			for m in _re("<(D)(-?\\d+)>").search_all(s):
				var d := _share(stats, p, m, s)
				if not d.is_empty():
					d["seconds"] = _num(s, "over " + N + " second")
					r.dots.append(d)
			if not (r.lays as Array).is_empty() or not (r.dots as Array).is_empty() or ["last", "size", "farther", "pull_every"].any(func(k): return r.has(k)):
				rules.append(r)
		if rules.size() == had and steps.is_empty():
			left.append(s)
		if _has(s, "^does not work on elites$|are determined by his mercenary core skill$"):      # (said of the rule before; counted)
			left.erase(s)
		for lack in [["Knocks? Back", "knock"], ["Pull(?:s|ing) In", "pull_every"], ["farther", "farther"]]:
			if rules.size() != had and _has(s, lack[0]) and not (rules[-1] as Dictionary).has(lack[1]):
				left.append(_re("(?i)" + lack[0]).search(s).get_string())
	return {"rules": rules, "left": left}


static func _name_of(power: int, names: Dictionary) -> String:
	for n in names:
		if int(names[n]) == power:
			return n
	return ""
