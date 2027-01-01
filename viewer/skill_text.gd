# A skill's description with its numbers, for its tooltip (ui_skill_tip.gd).
#
# From the game: the text list Power_<name> with the labels
#   name, desc                 the skill, its cost, cooldown and charges written in the text itself
#   rankup_desc                what the next rank gives
#   Mod<dwModId>_Name, _Description   an upgrade (PowerDefinition.arMods: szName is SkillTreeRewards.szPowerMod)
# and the marks in it, each found in the power's record by the hash of its name (dwID):
#   {payload:X}        arPayloads: its damage            {dot:X}            arBuffs: its tDOT, over the whole time
#   {buffduration:X}   arBuffs: tDuration                {SF_n}, {Script Formula n}, [formula|format|]
#   {Cooldown Time}, {Recharge Time}, {Resource Cost}    tCooldownTime, tRechargeTime, arResourceCosts
#   {Combat Effect Chance}   tCombatEffectChance         {if:formula} .. {else} .. {/if}
# Every number comes out of the functions the fight counts with (stats.gd power_use, hit_damage, dot_damage,
# state_seconds, formula_value; hero_resource.gd cost, wait, gain), so what is told is what is done.
# HYPOTHESIS: "{dot:X}" is the damage of the whole time ("Bleeding damage over n seconds").
# OURS: a blow's damage is told from its least to its most, against a foe with nothing to it and with no critical blow;
#   the upgrades ("Mod.") count when they are bought, as in the fight; {if:ADVANCED_TOOLTIP} by the rule skills.tip_advanced.
# What the fight does not count (a barrier, a pet's life) has no number: GameText's sign for a missing one.
extends RefCounted

const GameText = preload("res://viewer/game_text.gd")
const Rules = preload("res://viewer/rules.gd")
const HeroResource = preload("res://viewer/hero_resource.gd")
const PowerLines = preload("res://viewer/power_lines.gd")

static var _rxs := {}
static func _rx(p: String) -> RegEx:
	if not _rxs.has(p):
		_rxs[p] = RegEx.create_from_string(p)
	return _rxs[p]


# A power's text. Its list is found by name; one power writes its own in other letters (Druid_landslide, the list
# Power_Druid_Landslide), so where none is found the names are compared without regard to that.
const TEXT_LISTS := 42
static var _lists := {}      # the lists' names in small letters -> id; for the one who reads (the worker)
static func _text(storage, power: int, label: String) -> String:
	if not (storage.texts(power) as Dictionary).is_empty():
		return String(storage.text(power, label))
	if _lists.is_empty():
		for e in storage.toc_entries(TEXT_LISTS):
			_lists[String(e.name).to_lower()] = int(e.id)
	var id := int(_lists.get("power_" + String(storage.sno_info(power).get("name", "")).to_lower(), 0))
	return String(storage.text(id, label)) if id > 0 else ""


## What an ItemRequirement (group 116) asks to be held, in words ("Two-Handed Slashing Weapons"):
## hSkillRequirementLabel, the hash of a label of the list ItemRequirements; where it is 0, the
## text under the record's own name (HYPOTHESIS). "" when there is neither.
const REQUIREMENT_TEXTS := 955540
static func requirement(storage, sno: int) -> String:
	var r = JSON.parse_string(storage.record_json(sno)) if sno > 0 else null
	if not (r is Dictionary):
		return ""
	var h := int(r.get("hSkillRequirementLabel", 0))
	var texts: Dictionary = storage.texts(REQUIREMENT_TEXTS)
	for label in texts:
		if h != 0 and GameText.token_hash(String(label)) == h:
			return String(texts[label])
	return String(texts.get(String(storage.sno_info(sno).get("name", "")), ""))


## All of a skill's tooltip for the hero `actor` of `level`: `bought` ranks of `most`, `mod` (an upgrade's hash) or 0.
## {name, rank (what the fight counts at), bought, most, more (ranks the things give), body, next ("" at the most or
## before the first), missing: [marks without a number], use, icon, requires (the weapons it asks, in words)}; {} when it cannot be read. Reads records.
static func read(st, actor: int, power: int, level: int, bought := 0, most := 0, mod := 0) -> Dictionary:
	var p = st.power_record(power)
	var use: Dictionary = st.power_use(actor, power)
	use["points_on"] = (use.get("second", {}) as Dictionary).get("points", false) and HeroResource.has_second(use.second, level)
	if not (p is Dictionary) or use.is_empty():
		return {}
	var type := int(st.skills(actor).get("resource", -1))
	var out := {"power": power, "name": String(_text(st.storage, power, "name")), "rank": int(use.rank), "bought": bought, "most": most,
		"more": maxi(0, int(use.rank) - maxi(1, bought)), "next": "", "missing": [], "use": use, "icon": int(use.icon), "of": "",
		"requires": requirement(st.storage, int(p.snoSkillRequirement.get("sno", -1)) if p.get("snoSkillRequirement") is Dictionary else -1)}
	if mod != 0:
		for m in p.get("arMods", []):
			if m is Dictionary and (int(m.get("szName", 0)) & 0xFFFFFFFF) == (mod & 0xFFFFFFFF):
				var n := int(m.get("dwModId", -1))
				out.of = out.name
				out.name = String(_text(st.storage, power, "Mod%d_Name" % n))
				out["body"] = fill(st, p, use, String(_text(st.storage, power, "Mod%d_Description" % n)), level, type, out.missing)
		return out if out.has("body") else {}
	var desc := String(_text(st.storage, power, "desc"))
	out["body"] = fill(st, p, use, desc, level, type, out.missing)
	if bought > 0 and bought < most:
		var then: Dictionary = st.power_use(actor, power, int(use.rank) + 1)
		then["points_on"] = use.points_on
		var told := fill(st, p, then, String(_text(st.storage, power, "rankup_desc")), level, type, out.missing)
		# a cost, a cooldown or charges that change with the rank, which that text does not say: the description's own lines
		for line in _conditioned(st, p, then, desc).split("\n"):
			if _rx("(?i)\\{(?:resource cost|cooldown time|recharge time)\\}|charges").search(line) != null:
				var was := fill(st, p, use, line, level, type, [])
				var will := fill(st, p, then, line, level, type, [])
				if was != will:
					told += "\n" + will
		out.next = told.strip_edges()
	return out


# The text with its conditions decided.
static func _conditioned(st, p: Dictionary, use: Dictionary, raw: String) -> String:
	raw = raw.replace("\r\n", "\n").replace("\r", "\n")
	raw = _rx("(?i)Script Formula (\\d+)").sub(raw, "SF_$1", true)
	var conds := {}
	for m in _rx("\\{if:([^}]*)\\}").search_all(raw):
		var c := m.get_string(1)
		var v = st.formula_value(p, c, 0, int(use.rank), {"attributes": 0.0, st.POINTS_ON: 1.0 if use.get("points_on", false) else 0.0}) if c != "ADVANCED_TOOLTIP" else null
		conds[c] = Rules.flag("skills.tip_advanced", false) if c == "ADVANCED_TOOLTIP" else v != null and float(v) != 0.0
	return GameText._conditions(raw, {"conds": conds})


## `raw` with its numbers written in; the colours, icons and |4 forms stay for GameText. What has none goes to `missing`.
static func fill(st, p: Dictionary, use: Dictionary, raw: String, level: int, type: int, missing: Array) -> String:
	var s := _conditioned(st, p, use, raw)
	var known := RegEx.create_from_string("(?i)^(?:SF_\\d+|payload:|dot:|buffduration:|shield:|fortified:|pet_health:|cooldown time|recharge time|resource cost|combat effect chance|combat_effect_chance_)")
	# [formula|format|]
	var out := ""
	var at := 0
	for m in _rx("\\[([^\\[\\]|]*)(?:\\|([^\\[\\]]*))?\\]").search_all(s):
		var inner := m.get_string(1)
		if inner.contains("{c") or inner.contains("{/") or (m.get_start(2) < 0 and _rx("SF_|\\{|\\(").search(inner) == null):
			continue
		var tail := m.get_string(2).split("|")
		var more := "|".join(tail.slice(1)).strip_edges()
		var x := inner
		var whole := true
		for q in _rx("\\{([^{}]*)\\}").search_all(inner):
			var v = _number(st, p, use, q.get_string(1), level, type)
			whole = whole and v != null
			x = x.replace(q.get_string(), "(%s)" % String.num(float(v), 6) if v != null else "0")
		x = x.replace("PlayerHealthMax()", "(%s)" % String.num(st.hero_life(level), 3))
		var got = st.formula_value(p, x if more == "" else "(%s)%s" % [x, more], 0, int(use.rank), st.AT_ONE if whole and inner.to_lower().contains("{resource cost}") else {}) if whole else null
		if got == null and whole:       # a bonus named in it (an attribute) is nothing; a number of that alone is not known
			got = st.formula_value(p, x if more == "" else "(%s)%s" % [x, more], 0, int(use.rank), {"attributes": 0.0})
			got = got if got != null and float(got) != 0.0 else null
		if got == null:
			missing.append(m.get_string())
		out += s.substr(at, m.get_start() - at) + (GameText.format_value(float(got), tail[0]) if got != null else GameText.MISSING)
		at = m.get_end()
	s = out + s.substr(at)
	# {mark}
	out = ""
	at = 0
	for m in _rx("\\{([^{}]*)\\}").search_all(s):
		var k := m.get_string(1).strip_edges()
		if known.search(k) == null:
			continue
		out += s.substr(at, m.get_start() - at)
		at = m.get_end()
		var name := k.get_slice("|", 0)
		var v = _number(st, p, use, name, level, type)
		if v == null:
			missing.append(m.get_string())
			out += GameText.MISSING
		elif name.to_lower().begins_with("payload:"):
			var b: Dictionary = _blow(st, p, use, name.substr(8))
			var least := _damage(st.hit_damage(b, level, 0.0))
			var greatest := _damage(st.hit_damage(b, level, 1.0))
			out += least if least == greatest else "%s–%s" % [least, greatest]
		elif name.to_lower().begins_with("dot:"):
			out += _damage(float(v))
		else:
			out += GameText.format_value(float(v), k.get_slice("|", 1) if k.contains("|") else "")
	return (out + s.substr(at)).strip_edges()


# OURS: a damage of ten and more in whole numbers.
static func _damage(v: float) -> String:
	return GameText.format_value(v, "0" if v >= 10.0 else "1")


# The use of a payload's blow: the one the fight counts is the skill's own.
static func _blow(st, p: Dictionary, use: Dictionary, name: String) -> Dictionary:
	var id := GameText.token_hash(name.strip_edges())
	var first := true
	# "1 Point: ... damage": the skill's own blow with so many points, as the fight has it
	var at: int = (PowerLines.points(st.storage).get(int(use.power), {}) as Dictionary).get("by", []).find(name.strip_edges())
	if at >= 0 and at < (use.get("by_points", []) as Array).size():
		return use.merged({"points": at + 1, "points_times": use.by_points[at]}, true)
	for pl in p.get("arPayloads", []):
		if not (pl is Dictionary):
			continue
		var d = pl.get("tDamage")
		var s = st.formula_value(p, String((d.get("tHitpointScalar", {}) as Dictionary).get("formula", "")), 0, int(use.rank)) if d is Dictionary else null
		var counts: bool = s != null and float(s) > 0.0
		if (int(pl.get("dwID", 0)) & 0xFFFFFFFF) == id:
			if counts and first:
				return use
			if s == null:
				return {}
			var spread = st.formula_value(p, String((pl.get("tDamageVariance", {}) as Dictionary).get("formula", "0")), 0, int(use.rank))
			var kind := int(pl.get("eForcedDamageType", -1))
			return use.merged({"scalar": float(s), "class_scalar": int(pl.get("eClassBaseDamageScalar", 0)), "variance": float(spread) if spread != null else 0.0,
				"damage_type": kind if kind > 0 else int(use.damage_type)}, true)
		if counts:
			first = false
	return {}


static func _number(st, p: Dictionary, use: Dictionary, name: String, level: int, type: int):
	var rank := int(use.rank)
	var low := name.strip_edges().to_lower()
	var id := GameText.token_hash(low.get_slice(":", 1).strip_edges()) if low.contains(":") else 0
	if low.begins_with("sf_"):
		# what it gives back of the resource, with what the things add to that
		for g in PowerLines.gains(st.storage).get(int(use.power), []):
			if g.has("mod"):
				continue
			if _rx("[{}()\\s]").sub(String(g.f), "", true).to_lower() == low:
				var own = st.formula_value(p, String(g.f), 0, rank, {"PowerFinalizedAttackSpeed": 1.0})
				if own != null and int(g.type) == type:
					var per := String(g.per) if String(g.per) != "" else "use"
					return HeroResource.gain(st, use.merged({"gives": [{"type": type, "v": float(own), "per": String(g.per)}]}, true), type)[per]
		var v = st.formula_value(p, name.strip_edges().to_upper(), 0, rank)
		return v if v != null else st.formula_value(p, name.strip_edges().to_upper(), 0, rank, {"attributes": 0.0})
	if low.begins_with("payload:"):
		var b := _blow(st, p, use, name.strip_edges().substr(8))
		return st.hit_damage(b, level, 0.5) if not b.is_empty() else null
	if low.begins_with("dot:"):
		var l: Array = st._lays_of(p, [{"dot": id}], rank)
		return st.dot_damage(l[0], use, level) * float(l[0].seconds) if not l.is_empty() else null
	if low.begins_with("buffduration:"):
		var l: Array = st._lays_of(p, [{"vulnerable": true, "seconds": "@%d" % id}], rank)
		if l.is_empty():
			return null
		for of in PowerLines.lays(st.storage).get(int(use.power), []):      # a state's time as it is laid
			if of.has("cc") and String(of.get("seconds", "")) == "@%d" % id:
				return st.state_seconds(int(of.cc), use, float(l[0].seconds))
		return float(l[0].seconds)
	match low:
		"cooldown time": return HeroResource.wait(st, use, float(use.cooldown))
		"recharge time": return HeroResource.wait(st, use, float(use.recharge))
		"resource cost":
			var costs: Array = use.costs
			var of := type if costs.is_empty() or costs.any(func(c): return int(c.type) == type or int(c.type) < 0) else int(costs[0].type)
			var asks: Dictionary = HeroResource.cost(st, use, of)
			return asks.cost if float(asks.cost) > 0.0 else asks.least      # a skill held down: stats.gd power_use, "costs"
		"combat effect chance": return st.formula_value(p, String((p.get("tCombatEffectChance", {}) as Dictionary).get("formula", "")), 0, rank)
	if low.begins_with("combat_effect_chance_script_formula_override:"):
		return st.formula_value(p, "SF_%d" % int(low.get_slice(":", 1)), 0, rank)
	return null
