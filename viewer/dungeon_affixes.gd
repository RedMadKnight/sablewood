# The affixes of a dungeon: what they are, which dungeon has which, how a key's are drawn and what they give in a fight.
#
# From the game:
#   DungeonAffixDefinition (group 135): nWeight, eAffixCategory, gbidAffixFamily, snoCondition, snoReplacementAffix,
#       arValidTierRanges[].tTierRange, bHideFromUI, bIsHiddenAffix;
#   DungeonAffixFamilies (354836): szName, bIsUnique (at most one of the family at a time);
#   KeyedDungeonTypes (1723208): what a key opens: snoKeyedDungeonSigilItem, arDungeons, arValidDungeonAffixes,
#       snoKeyedDungeonTiers, tKeyedDungeonRareLevels, tKeyedDungeonLegendaryLevels, bShowActivationToast;
#   KeyedDungeonTiers...: rows by dwDifficultyTier: nTrialAffixCount, nMajorAffixCount, nMinor1..3AffixCount;
#   the DependencyTable: no field of an affix names what it does, but the table has its power (29), its event (a small
#       quest, 31) and its monster affix (107); and no field of a world names an affix, but the table has the worlds'
#       own (145 of them: the Pit, the lairs, the seasons' rifts);
#   the regions' sigils (DungeonSigil_FracturedPeaks...) are of the type, the use and the name of the one a kind names (357908).
#       NOT READ: their unk_75d565b, one number a region and the only thing that tells them apart: they open any region's dungeon;
#   the texts DungeonAffix_<name>: AffixName and AffixDesc, with the numbers written out.
# HYPOTHESIS:
#   the categories are the counts of a tier's row, in its order: 0 what is good for the hero (nTrialAffixCount), 1 major, 2, 3
#       and 4 the three kinds of minor ones (their names and families agree);
#   the description is the rule, as in power_lines.gd: of a power only its bare numbers are in the records. A sentence is
#       understood whole or not at all (`does` is empty then, and `untold` lists the affix);
#   "elite" is what ranks.gd counts as one; an affix whose condition does not hold gives way to its snoReplacementAffix.
# NOT DONE: events (volcanoes, shades, monoliths, shrines, chests), the affixes of elites, stacks after a blow, reflected
#   harm, damage dealt anew as another kind. They are named in the window all the same.
# The English texts are read once for a version of the game (power_lines.gd does so too): user://index/<version>/.
extends RefCounted

const Ranks = preload("res://viewer/ranks.gd")
const AttributeTable = preload("res://viewer/attribute_table.gd")
const Rules = preload("res://viewer/rules.gd")

const REVISION := 3
const AFFIXES := 135
const TEXTS := 42
const WORLDS := 48
const ITEMS := 73
const FAMILIES := 354836
const TYPES := 1723208
const LANGUAGE := "enus"
const BOSS := 4
const ELEMENTS := {"physical": 0, "fire": 1, "lightning": 2, "cold": 3, "frost": 3, "poison": 4, "shadow": 5}
const DOTS := {"bleeding": 0, "burning": 1, "poisoning": 4, "corrupting": 5}
const LINKS := {29: "powers", 31: "events", 107: "monster_affixes"}

static var _lock := Mutex.new()
static var _kept := {}
static var now := {}               # what the affixes in force give, added up (sum); {}: none
static var rank_of := Callable()   # an actor's entry -> its rank


# ---- the file ----------------------------------------------------------------------------------

## The file, made when it is not there yet; "" when it cannot be made. On the thread that opens the game, as power_lines.gd path().
static func path(st, language: String) -> String:
	_lock.lock()
	var file := "%s/dungeon_affixes_r%d.json" % [AttributeTable.folder(st), REVISION]
	if not FileAccess.file_exists(file):
		var t0 := Time.get_ticks_msec()
		st.set_locale(LANGUAGE)
		var made := make(st)
		st.set_locale(language)
		if (made.affixes as Dictionary).is_empty() or not AttributeTable._write(file, JSON.stringify(made)):
			print("dungeon affixes: they are NOT read: no file can be made")
			file = ""
		else:
			print("dungeon affixes: %d of them, %d worlds with their own, read in %d ms: %s" % [(made.affixes as Dictionary).size(),
				(made.worlds as Dictionary).size(), Time.get_ticks_msec() - t0, file])
	_lock.unlock()
	return file


## {affixes: {id: ...}, worlds: {world: [affix]}, kinds: [...]}; {} while there is no file.
static func data(st) -> Dictionary:
	_lock.lock()
	if _kept.is_empty() and st != null:
		var file := "%s/dungeon_affixes_r%d.json" % [AttributeTable.folder(st), REVISION]
		var got = JSON.parse_string(FileAccess.get_file_as_string(file)) if FileAccess.file_exists(file) else null
		if got is Dictionary:
			_kept = got
	_lock.unlock()
	return _kept


static func _sno(x) -> int:
	return int(x.get("sno", -1)) if x is Dictionary else -1


static func _snos(list) -> Array:
	return (list if list is Array else []).map(_sno).filter(func(i): return i > 0)


static func _hash(s: String) -> int:
	var h := 0
	for c in s.to_lower().to_utf8_buffer():
		h = (h * 33 + c) & 0xffffffff
	return h


static func _rows(st, id: int) -> Array:
	var r = JSON.parse_string(st.record_json(id)) if id > 0 else null
	var d: Array = r.get("ptData", []) if r is Dictionary and r.get("ptData") is Array else []
	return d[0].get("tEntries", []) if not d.is_empty() and d[0] is Dictionary else []


static func make(st) -> Dictionary:
	var families := {}
	for f in _rows(st, FAMILIES):
		var n := String(f.tHeader.szName)
		families[_hash(n)] = [n, int(f.get("bIsUnique", 0)) != 0]
	var said := {}
	for e in st.toc_entries(TEXTS):
		if String(e.name).begins_with("DungeonAffix_"):
			said[String(e.name).trim_prefix("DungeonAffix_")] = int(e.id)
	var links := _links(st.read("base/DependencyTable.dat"))
	var affixes := {}
	for e in st.toc_entries(AFFIXES):
		var r = JSON.parse_string(st.record_json(int(e.id)))
		if not (r is Dictionary):
			continue
		var g = r.get("gbidAffixFamily")
		var family: Array = families.get(String(g).hex_to_int() if g is String else -1, ["", false])
		var one := {"name": String(e.name), "text": int(said.get(String(e.name), -1)), "weight": int(r.get("nWeight", 0)), "category": int(r.get("eAffixCategory", 0)),
			"family": family[0], "unique": family[1], "hidden": int(r.get("bIsHiddenAffix", 0)) != 0 or int(r.get("bHideFromUI", 0)) != 0,
			"condition": _sno(r.get("snoCondition")), "instead": _sno(r.get("snoReplacementAffix")),
			"tiers": (r.get("arValidTierRanges") if r.get("arValidTierRanges") is Array else []).map(func(x): return [int(x.tTierRange[0]), int(x.tTierRange[1])])}
		one.merge((links.affixes as Dictionary).get(int(e.id), {}))
		one["does"] = of_text(String((st.texts(one.text) as Dictionary).get("AffixDesc", ""))) if one.text > 0 else []
		affixes[str(int(e.id))] = one
	var kinds := []
	for t in _rows(st, TYPES):
		kinds.append({"name": String(t.tHeader.szName), "item": _sno(t.get("snoKeyedDungeonSigilItem")), "dungeons": _snos(t.get("arDungeons")), "affixes": _snos(t.get("arValidDungeonAffixes")),
			"rare": t.get("tKeyedDungeonRareLevels", [0, 0]), "legendary": t.get("tKeyedDungeonLegendaryLevels", [0, 0]), "told": int(t.get("bShowActivationToast", 0)) != 0,
			"tiers": _rows(st, _sno(t.get("snoKeyedDungeonTiers"))).map(func(x): return {"tier": int(x.get("dwDifficultyTier", 0)),
				"counts": [int(x.get("nTrialAffixCount", 0)), int(x.get("nMajorAffixCount", 0)), int(x.get("nMinor1AffixCount", 0)), int(x.get("nMinor2AffixCount", 0)), int(x.get("nMinor3AffixCount", 0))]})})
	# the regions' own sigils, which no kind names: of the type, the use and the name of one that a kind does
	var like := {}
	var named := {}
	for k in kinds:
		if k.item > 0 and not named.has(k.item):
			named[k.item] = _as_key(st, k.item)
	for e in st.toc_entries(ITEMS):
		if named.has(int(e.id)) or not (String(e.name).contains("Sigil") or String(e.name).contains("DungeonKey")):
			continue
		var one := _as_key(st, int(e.id))
		for i in named:
			if not one.is_empty() and one == named[i]:
				like[str(int(e.id))] = i
				break
	return {"affixes": affixes, "worlds": links.worlds, "kinds": kinds, "like": like}


# What makes a thing a key: [its type, the power of its use, its name]; [] when it has no use.
static func _as_key(st, item: int) -> Array:
	var r = JSON.parse_string(st.record_json(item))
	if not (r is Dictionary) or _sno(r.get("snoPowerUpPower")) <= 0:
		return []
	return [_sno(r.get("snoItemType")), _sno(r.snoPowerUpPower), String((st.texts(item) as Dictionary).get("Name", ""))]


# From the DependencyTable (docs/11_helper_tables.md DT): what the affixes depend on, and the worlds that depend on affixes.
static func _links(b: PackedByteArray) -> Dictionary:
	var out := {"affixes": {}, "worlds": {}}
	var n := int(b.decode_u32(0)) if b.size() >= 8 else 0
	var refs := 4 + n * 16 + 4
	if n == 0 or refs > b.size():
		return out
	var rows := b.slice(4, 4 + n * 16).to_int32_array()
	for k in n:
		var group := rows[k * 4]
		if group != AFFIXES and group != WORLDS:
			continue
		var of := {}
		for i in rows[k * 4 + 2]:
			var o := refs + (rows[k * 4 + 3] + i) * 8
			var to := b.decode_s32(o)
			var kind: String = ("own" if to == AFFIXES else "") if group == WORLDS else String(LINKS.get(to, ""))
			if kind != "":
				(of.get_or_add(kind, []) as Array).append(b.decode_s32(o + 4))
		if group == WORLDS and of.has("own"):
			out.worlds[str(rows[k * 4 + 1])] = of.own
		elif group == AFFIXES:
			out.affixes[rows[k * 4 + 1]] = of
	return out


# ---- what a description says --------------------------------------------------------------------

const N := "(\\d*\\.?\\d+)%"

## [{what, v, elite, not_boss, element, dot}] of an affix's English description; [] when it is not understood.
static func of_text(raw: String) -> Array:
	var t := raw.strip_edges().trim_suffix(".").to_lower()
	var m := _is("^monsters gain %s extra life$" % N, t)
	if m:
		return [_one("life", m, 1)]
	m = _is("^monsters gain %s of their maximum life as a barrier$" % N, t)
	if m:
		return [_one("barrier", m, 1)]
	m = _is("^non-boss monsters regen %s maximum life per second$" % N, t)
	if m:
		return [_one("regen", m, 1, {"not_boss": true})]
	m = _is("^non-boss monsters gain %s life steal$" % N, t)
	if m:
		return [_one("steal", m, 1, {"not_boss": true})]
	m = _is("^monsters have unnatural speed here, moving and attacking %s faster$" % N, t)
	if m:
		return [_one("pace", m, 1)]
	m = _is("^elite monsters have the \"[^\"]+\" affix and deal %s more damage$" % N, t)
	if m:
		return [_one("blow", m, 1, {"elite": true})]
	m = _is("^monsters here are reckless, receiving %s and dealing %s more damage$" % [N, N], t)
	if m:
		return [_one("taken", m, 1), _one("blow", m, 2)]
	m = _is("^monsters take %s (?:less|reduced) (\\w+) damage$" % N, t)
	if m and (ELEMENTS.has(m.get_string(2)) or DOTS.has(m.get_string(2))):
		var word := m.get_string(2)
		var less := _one("taken", m, 1, {"element": DOTS.get(word, ELEMENTS.get(word)), "dot": DOTS.has(word)})
		less.v = -float(less.v)
		return [less]
	m = _is("^you deal %s more (\\w+) damage$" % N, t)
	if m and ELEMENTS.has(m.get_string(2)):
		return [_one("taken", m, 1, {"element": ELEMENTS[m.get_string(2)]})]
	m = _is("^your critical strike chance is increased by %s$" % N, t)
	if m:
		return [_one("crit", m, 1)]
	m = _is("^you find %s more gold$" % N, t)
	if m:
		return [_one("gold", m, 1)]
	m = _is("^you earn %s more experience while within this dungeon$" % N, t)
	if m:
		return [_one("experience", m, 1)]
	m = _is("^killing a monster (has a chance to|releases|enrages)", t)      # what then comes is its power's: dungeon_events.gd
	if m:
		return [{"what": "on_kill", "v": 0.0 if m.get_string(1).begins_with("has") else 1.0}]      # (0: no number said)
	return []


static func _is(pattern: String, t: String) -> RegExMatch:
	return RegEx.create_from_string(pattern).search(t)


static func _one(what: String, m: RegExMatch, at: int, more := {}) -> Dictionary:
	return {"what": what, "v": m.get_string(at).to_float() / 100.0}.merged(more)


# ---- which a dungeon has --------------------------------------------------------------------------

## What the key `item` opens; {} for a thing that opens nothing. HYPOTHESIS: of several kinds of one key (357908: the nightmare
## dungeons, the Undercity, a quest's) the one with the most dungeons.
static func kind_of(d: Dictionary, item: int) -> Dictionary:
	var as_item := int((d.get("like", {}) as Dictionary).get(str(item), item))
	var out := {}
	for k in d.get("kinds", []):
		if int(k.item) == as_item and item > 0 and (k.dungeons as Array).size() > (out.get("dungeons", []) as Array).size():
			out = k
	return out


## The affixes a world has of its own.
static func own_of(d: Dictionary, world: int, holds := Callable()) -> Array:
	return ((d.get("worlds", {}) as Dictionary).get(str(world), []) as Array).map(func(i): return int(i)).filter(func(i): return may(d, i, 0, holds))


static func may(d: Dictionary, id: int, tier: int, holds: Callable) -> bool:
	var a: Dictionary = (d.affixes as Dictionary).get(str(id), {})
	if a.is_empty() or (int(a.condition) > 0 and holds.is_valid() and not holds.call(int(a.condition))):
		return false
	return tier <= 0 or (a.tiers as Array).is_empty() or (a.tiers as Array).any(func(r): return tier >= int(r[0]) and tier <= int(r[1]))


## The affixes of a key of this kind at this tier: as many of each category as the tier's row says, by their weights.
static func draw(d: Dictionary, kind: Dictionary, tier: int, holds: Callable, rng: RandomNumberGenerator) -> Array:
	var counts := []
	for r in kind.tiers:      # (the greatest row not above it; two rows without a tier close the table)
		if int(r.tier) > 0 and (int(r.tier) <= tier or counts.is_empty()):
			counts = r.counts
	var out := []
	var families := {}
	for category in counts.size():
		for n in int(counts[category]):
			var from := []
			var all := 0
			for id in kind.affixes:
				var use := int(id)
				if not may(d, use, tier, holds):
					use = int((d.affixes as Dictionary).get(str(use), {}).get("instead", -1))
					if use <= 0 or not may(d, use, tier, holds):
						continue
				var a: Dictionary = d.affixes[str(use)]
				if int(a.category) != category or int(a.weight) <= 0 or use in out or (bool(a.unique) and families.has(a.family)):
					continue
				all += int(a.weight)
				from.append([all, use])
			if from.is_empty():
				break
			var at := rng.randi_range(1, all)
			for f in from:
				if at <= int(f[0]):
					out.append(int(f[1]))
					families[d.affixes[str(f[1])].family] = true
					break
	return out


## A key's own dungeon: {kind, world, tier, affixes}; {} for no key. The same seed gives the same.
static func of_key(d: Dictionary, item: int, legendary: bool, seed: int, holds: Callable) -> Dictionary:
	var k := kind_of(d, item)
	if k.is_empty():
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var range_of: Array = k.legendary if legendary else k.rare
	var tier := rng.randi_range(int(range_of[0]), maxi(int(range_of[0]), int(range_of[1])))
	return {"kind": k.name, "world": int(k.dungeons[rng.randi_range(0, (k.dungeons as Array).size() - 1)]), "tier": tier, "affixes": draw(d, k, tier, holds, rng)}


## Those the window lists: [name, description], in the game's own words.
static func shown(st, d: Dictionary, ids: Array) -> Array:
	var out := []
	for id in ids:
		var a: Dictionary = (d.affixes as Dictionary).get(str(int(id)), {})
		if a.is_empty() or bool(a.hidden) or int(a.text) <= 0:
			continue
		var t: Dictionary = st.texts(int(a.text))
		if String(t.get("AffixName", "")) != "":
			out.append([String(t.AffixName), String(t.get("AffixDesc", ""))])
	return out


## Of these, those whose description is not carried out here.
static func untold(d: Dictionary, ids: Array) -> Array:
	return ids.filter(func(i): return ((d.affixes as Dictionary).get(str(int(i)), {}).get("does", []) as Array).is_empty())


# ---- in a fight -------------------------------------------------------------------------------------

## The affixes in force from now on; [] none.
static func put(d: Dictionary, ids: Array) -> void:
	now = {}
	for id in ids:
		for e in (d.affixes as Dictionary).get(str(int(id)), {}).get("does", []):
			(now.get_or_add(String(e.what), []) as Array).append(e)


static func _sum(what: String, rank := 0, element := -1, dot := false) -> float:
	var v := 0.0
	for e in now.get(what, []):
		if (bool(e.get("elite", false)) and not Ranks.counts_as_elite(rank)) or (bool(e.get("not_boss", false)) and rank == BOSS):
			continue
		if e.has("element") and (int(e.element) != element or bool(e.get("dot", false)) and not dot):
			continue
		v += float(e.v)
	return v


## A foe's "life", "blow", "pace": how many times its own.
static func times(what: String, rank := 0) -> float:
	return 1.0 if now.is_empty() else maxf(0.0, 1.0 + _sum(what, rank))


## One met for the first time: his life here, and his barrier (a shield as his own casts give: monster_casts.gd).
static func meet(a: Dictionary) -> void:
	if now.is_empty() or float(a.life_max) <= 0.0:
		return
	a.life_max *= times("life", rank(a))
	var part := more("barrier", rank(a))
	if part > 0.0:
		(a.get_or_add("boons", {}) as Dictionary)["shield"] = {"left": INF, "life": part * float(a.life_max)}


static func times_of(a: Dictionary, what: String) -> float:
	return 1.0 if now.is_empty() else times(what, rank(a))


static func rank(a: Dictionary) -> int:
	var r := int(a.get("rank", 0))
	return r if r > 0 or not rank_of.is_valid() else int(rank_of.call(a))


## How many times the hero's blow of this kind harms here.
static func harm(element: int, dot := false) -> float:
	return 1.0 if now.is_empty() else maxf(0.0, 1.0 + _sum("taken", 0, element, dot))


## "crit", "gold", "experience", "barrier", "regen", "steal": what is added.
static func more(what: String, rank := 0) -> float:
	return 0.0 if now.is_empty() else _sum(what, rank)
