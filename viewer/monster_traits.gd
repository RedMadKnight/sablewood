# The special traits of champions and elites ("Fire Enchanted", "Waller"...): which one has, what they do in the fight.
# docs/10_actors.md "Traits of champions and elites" has the counts.
#
# From the records:
#   MonsterAffixDefinition (group 107): bShown, hIcon, snoSpawnPower (the power its bearer has from the start), snoDisabledCondition; its
#       name is the text "Name" of the list MonsterAffix_<record's name>;
#   base/DependencyTable.dat (depends.gd): that power -> AI states -> the powers its bearer casts (MonsterAffix_Frozen -> 179740 ->
#       MonsterAffix_Frozen_Cast); a power -> its actors (missiles) and effect groups;
#   those powers: arPayloads (damage share, kind, the buffs they lay), arBuffs (controls, damage over time, shield, tMaxStackCount), formulas;
#   ActorDefinition.ptMonsterData[0]: tFixedAffixData[4] {snoAffix, nMinLevelReq}, snoDisallowedAffixes, arForcedMonsterTags;
#   SpawnerGizmoData: snoSpawnFixedAffix[4], nSpawnAdditionalAffixCount, arDisallowedAffixes;
#   GameBalance MonsterTags (1441616): arForcedAffixes, arDisallowedAffixes of a tag; MonsterNames (44325): snoAffixEffect with
#       bSingleAffixElitePrefix, the name an elite gets for one trait; MonsterAffixCategories (2440465): how many of a category a rank may
#       have, by 16 places; DifficultyTiers (1973217): nMonsterIntensityLevel and three numbers without a name; monsterACD holds six.
# HYPOTHESIS:
#   a trait can be drawn when it is shown, its unk_84d27a is 0 and an elite can be named for it alone (bSingleAffixElitePrefix);
#   the three numbers of a difficulty tier (unk_44d698c 2 to 4, unk_5438619 1 to 3, unk_d0623fd 1 to 4) are how many traits an elite, a
#   champion and a super elite have; the places of arAllowedCount are nMonsterIntensityLevel; the fixed ones count among them;
#   no record says of which category a trait is: _category reads it off what its powers do;
#   a formula that is another's square ("SF_4 * SF_4") compares distances: the least such is how wide the place is (_wide).
#   When and how a power does it is in its script, which is not read: _form goes by the record (a missile: a shot; a cast without one: a
#   place under the hero; the bearer's own power: round itself), WORDS by the power's name where the record holds bare numbers.
# OURS (rules.gd, fight.trait_*): the waits, the time a place warns, widths where no formula tells; those of one spawner share theirs.
#   the summoner calls those its own record names (monster_casts.gd summons_of).
# NOT DONE (form "none", the name and picture alone): walls, totems, pillars, pulling, links between them, going unseen, what comes of loot.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const Reach = preload("res://viewer/reach.gd")
const States = preload("res://viewer/states.gd")
const Depends = preload("res://viewer/depends.gd")
const Missiles = preload("res://viewer/missiles.gd")
const GameText = preload("res://viewer/game_text.gd")
const MonsterCasts = preload("res://viewer/monster_casts.gd")

const GROUP := 107
const NAMES_TABLE := 44325
const TAGS_TABLE := 1441616
const CATEGORIES := 2440465
const TIERS := 1973217
const MOST := 6                     # monsterACD: snoMonsterAffixes[6]
const CHAMPION := 1
const ELITE := 2
const SUPER_ELITE := 3
const KEY := "AnimKey_MonsterAffix_Cast"      # the key of the clip in the anim sets; the casts depend on this power
const SLOT := "attack_trait"
const CONTROLS := 0x3FFF            # the 14 kinds of dwCCFlags
# not drawn, a reading of names (OURS): left overs, trials and what belongs to a season or an event
const NOT_DRAWN := "DEPRECATED|^Test_|^S\\d+_|^X\\d+_|^FYM_|^proto|^VFX_"
# what the bare numbers of a power mean, by a word of its name (HYPOTHESIS): [what, the formula that is its number, -1 none]
const WORDS := {"resist": ["resists", 0], "fleet": ["pace", 0], "commanding": ["firm", -1], "suppressor": ["suppress", -1],
	"teleporter": ["leaps", -1], "summoner": ["calls", 0], "splitter": ["calls", 0]}
const DYING := ["splitter", "martyrdom"]                        # it does it as it falls
const WITH_BLOWS := ["hitter", "breaker", "debilitate", "sapper"]      # its own blows carry it

static var _all = null      # sno -> trait
static var _limits := {}    # {"tiers": tier -> {place, elite, champion, super}, "allowed": category -> {rank -> [16]}, "tags": hash -> {fixed, not}}
static var _lock := Mutex.new()

var out := []               # what is on its way: {a, d, trait, at, left, node, on, stays}
var _lots := {}             # spawner -> [traits]: those of one spawner share them


# ---- reading (the worker) ----

## All traits: sno -> {sno, name, label, icon, shown, draw, category, disabled: [powers], does: [_does]}. `fight`: a combat.gd.
static func all(fight) -> Dictionary:
	_lock.lock()
	if _all == null:
		_all = _read(fight)
	var got: Dictionary = _all
	_lock.unlock()
	return got


## Whether they are read already: the frame does not wait for them.
static func ready() -> bool:
	return _all != null


static func _table(fight, sno: int) -> Array:
	var t = fight._rec(sno).get("ptData")
	return (t[0].get("tEntries", []) as Array).filter(func(e): return e is Dictionary) if t is Array and not t.is_empty() and t[0] is Dictionary else []


static func _read(fight) -> Dictionary:
	var st = fight.storage
	var alone := {}      # the traits an elite is named for
	for e in _table(fight, NAMES_TABLE):
		if int(e.get("bSingleAffixElitePrefix", 0)) != 0 and fight._sno(e.get("snoAffixEffect")) > 0:
			alone[fight._sno(e.snoAffixEffect)] = true
	var lists := {}
	for e in st.toc_entries(42):
		if String(e.name).begins_with("MonsterAffix_"):
			lists[String(e.name)] = int(e.id)
	var old := RegEx.create_from_string(NOT_DRAWN)
	var got := {}
	for e in st.toc_entries(GROUP):
		var r: Dictionary = fight._rec(int(e.id))
		var power: int = fight._sno(r.get("snoSpawnPower"))
		if power <= 0:
			continue
		var name := String(e.name)
		var t := {"sno": int(e.id), "name": name, "icon": int(r.get("hIcon", 0)), "shown": int(r.get("bShown", 0)) != 0, "label": "", "disabled": [], "does": []}
		if lists.has("MonsterAffix_" + name):
			t.label = String(st.texts(lists["MonsterAffix_" + name]).get("Name", ""))
		t["draw"] = t.shown and int(r.get("unk_84d27a", 0)) == 0 and alone.has(t.sno) and old.search(name) == null
		_buffs_of(fight._rec(fight._sno(r.get("snoDisabledCondition"))) if r.get("snoDisabledCondition") is Dictionary else {}, t.disabled)
		t.does.append(_does(fight, power, false))
		for cast in Depends.state_powers(st, power):
			t.does.append(_does(fight, cast, true))
		t["category"] = _category(t.does)
		got[t.sno] = t
	var tiers := {}
	for e in _table(fight, TIERS):
		tiers[int(e.nTier)] = {"place": int(e.nMonsterIntensityLevel), ELITE: int(e.get("unk_44d698c", 0)), CHAMPION: int(e.get("unk_5438619", 0)), SUPER_ELITE: int(e.get("unk_d0623fd", 0))}
	var allowed := {}
	for e in _table(fight, CATEGORIES):
		allowed[String(e.tHeader.szName)] = {ELITE: e.tEliteData.arAllowedCount, SUPER_ELITE: e.tSuperEliteData.arAllowedCount, CHAMPION: e.tChampionData.arAllowedCount}
	var tags := {}
	for e in _table(fight, TAGS_TABLE):      # (one with a condition is left out: they are asked by the game's server)
		var fixed := _snos(fight, e.get("arForcedAffixes"))
		var never := _snos(fight, e.get("arDisallowedAffixes"))
		if not (e.get("snoCondition") is Dictionary) and not (fixed.is_empty() and never.is_empty()):
			tags[GameText.token_hash(String(e.tHeader.szName))] = {"fixed": fixed, "never": never}
	_limits = {"tiers": tiers, "allowed": allowed, "tags": tags}
	return got


static func _snos(fight, list) -> Array:
	return (list as Array).map(func(x): return fight._sno(x)).filter(func(x): return x > 0) if list is Array else []


# The powers whose buff on the hero (eActorToEvaluate 1) a condition asks for.
static func _buffs_of(n, into: Array) -> void:
	if n is Dictionary:
		if String(n.get("__type", "")) == "BuffSubcondition" and n.get("snoBuffPower") is Dictionary and int(n.get("eActorToEvaluate", 0)) == 1 and int(n.get("bNegate", 0)) == 0:
			into.append(int(n.snoBuffPower.sno))
		for k in ["ptRootCondition", "arConditions"]:
			for x in n.get(k, []) if n.get(k) is Array else []:
				_buffs_of(x, into)


# What one of its powers does: {power, name, cast, form, blows [{scalar, damage_type, lays}], lays, missile, wide, shield, what, v, heaps, dies, looks}.
static func _does(fight, power: int, cast: bool) -> Dictionary:
	var p: Dictionary = fight._rec(power)
	var name := String(fight.storage.sno_info(power).get("name", ""))
	var words := MonsterCasts.words(name)
	var number := func(d, key: String) -> float:
		var v = fight._cast_value(String(d.get(key, {}).get("formula", "")), p) if d is Dictionary and d.get(key) is Dictionary else null
		return float(v) if v != null else 0.0
	var d := {"power": power, "name": name, "cast": cast, "form": "none", "blows": [], "lays": [], "shield": {}, "what": "", "v": 0.0, "heaps": 0,
		"wide": _wide(fight, p), "dies": DYING.any(func(w): return w in words), "looks": _looks(fight.storage, power)}
	var linked := {}
	for i in (p.get("arPayloads", []) as Array).size():
		var pl: Dictionary = p.arPayloads[i]
		var lays: Array = fight._attack_lays(p, i)
		if number.call(pl, "tApplyChillAmount") > 0.0:      # (of a hundred, as a skill's: stats.gd _lays_of)
			lays.append({"cc": States.CHILL, "seconds": 0.0, "v": number.call(pl, "tApplyChillAmount") / 100.0})
		for l in pl.get("arBuffsToApply", []):
			linked[int((l.get("tBuffToApply", {}) as Dictionary).get("dwBuffToUseDataID", 0))] = true
		var share: float = number.call(pl.get("tDamage", {}), "tHitpointScalar")
		var type := int(pl.get("eForcedDamageType", -1))
		if share > 0.0:
			d.blows.append({"scalar": share, "damage_type": type if type >= 0 else maxi(0, int(p.get("eDamageType", 0))), "lays": lays})
		else:
			d.lays.append_array(lays)
	# its harmful buffs that no payload lays: its script does (HYPOTHESIS: on whom it reaches)
	var free: Array = (p.get("arBuffs", []) as Array).filter(func(b): return b is Dictionary and not linked.has(int(b.get("dwID", 0))))
	d.lays.append_array(fight._attack_lays({"arBuffs": free, "arPayloads": [{"arBuffsToApply": free.map(func(b): return {"tBuffToApply": {"dwBuffToUseDataID": b.dwID}})}],
		"ptScriptFormulas": p.get("ptScriptFormulas", []), "eDamageType": p.get("eDamageType", 0), "__sno": power}))
	for b in p.get("arBuffs", []):
		if int(b.get("bHasDamageShield", 0)) != 0 and number.call(b.get("tDamageShield", {}), "tHitpointScalar") > 0.0:
			d.shield = {"share": number.call(b.tDamageShield, "tHitpointScalar"), "seconds": INF if int(b.get("bInfinite", 0)) != 0 else number.call(b, "tDuration")}
		if int(b.get("bHarmful", 0)) == 0:
			var most := int(number.call(b, "tMaxStackCount"))
			d.heaps = maxi(int(d.heaps), most if most > 1 else 0)
	var formula := func(n: int) -> float:
		var v = fight._cast_value("SF_%d" % n, p) if n >= 0 else null
		return float(v) if v != null else 0.0
	for w in WORDS:
		if w in words and (cast or int(WORDS[w][1]) < 0 or not (WORDS[w][0] in ["calls", "leaps"]) or d.dies):
			d.what = WORDS[w][0]
			d.v = formula.call(int(WORDS[w][1]))
	if d.what == "resists":
		d["kinds"] = _kinds_of(words)
	if int(d.heaps) > 0:
		d.v = formula.call(0)
	d["missile"] = Missiles.of_power(fight, power, "", int(p.get("eDamageType", 0))) if not d.blows.is_empty() or not d.lays.is_empty() else {}
	var hurts: bool = not d.blows.is_empty() or not d.lays.is_empty()
	if not d.shield.is_empty():
		d.form = "shield"
	elif d.what in ["calls", "leaps"]:
		d.form = d.what
	elif hurts:
		d.form = "with_blow" if WITH_BLOWS.any(func(w): return w in words) else "round" if not cast else "shot" if not d.missile.is_empty() else "place"
	elif int(d.heaps) > 0:
		d.form = "heaps"
	elif d.what != "":
		d.form = "own"
	return d


# The kinds of damage a word of the name stands for; "elemental": all but the plain one (eDamageType 0).
static func _kinds_of(words: Array) -> Array:
	if "elemental" in words:
		return range(1, Missiles.ELEMENTS.size())
	for i in Missiles.ELEMENTS.size():
		if Missiles.ELEMENTS[i] in words:
			return [i]
	return [0]


# How wide its place is: the least of the distances it compares squared; 0 when it compares none.
static func _wide(fight, p: Dictionary) -> float:
	var square := RegEx.create_from_string("(?i)^(\\(.+\\)|[^*()]+)\\*\\1$")
	var least := 0.0
	for f in p.get("ptScriptFormulas", []):
		var m := square.search(String(f.tFormula.formula).replace(" ", "")) if f is Dictionary and f.get("tFormula") is Dictionary else null
		var v = fight._cast_value(m.get_string(1), p) if m != null else null
		if v != null and float(v) >= 1.0 and (least <= 0.0 or float(v) < least):
			least = float(v)
	return least


# Its effect groups by what their names say: on the bearer always ("own") or as it casts ("cast"), the warning, what strikes. HYPOTHESIS.
static func _looks(storage, power: int) -> Dictionary:
	var got := {"own": 0, "cast": 0, "warn": 0, "hit": 0}
	for g in Depends.effects_of(storage, power):
		var n := String(storage.sno_info(int(g)).get("name", "")).to_lower()
		if n.begins_with("g_") or RegEx.create_from_string("sound|audio|nonelite|attractor|rope|impactscene|impactexpire").search(n) != null:
			continue
		for k in [["warn", "warning|indicator"], ["cast", "cast(?!.*(?:explosion|damage))"], ["own", "aura|ambient|_buff|attach"], ["hit", "explosion|burst|damage|strike|impact|aoe|detonate|payload|zombiehands"]]:
			if RegEx.create_from_string(k[1]).search(n) != null:
				if int(got[k[0]]) == 0:
					got[k[0]] = int(g)
				break
	return got


# Of which category it is: what holds the hero is of CrowdControl, what hurts him Offensive, what spares its bearer Defensive, the rest Passive.
static func _category(does: Array) -> String:
	if does.any(func(d): return d.lays.any(func(l): return l.has("cc")) or d.blows.any(func(b): return b.lays.any(func(l): return l.has("cc")))):
		return "CrowdControl"
	if does.any(func(d): return d.form != "shield" and (not d.blows.is_empty() or not d.lays.is_empty() or d.form == "calls")):
		return "Offensive"
	if does.any(func(d): return d.form == "shield" or d.what in ["resists", "suppress", "firm"]):
		return "Defensive"
	return "Offensive" if does.any(func(d): return d.cast) else "Passive"


# ---- whose they are ----

## The fixed ones of a monster's record: {fixed: [[sno, least level]], never: [sno], tags: [hash]} (combat.gd monster()).
static func of_record(fight, md: Dictionary) -> Dictionary:
	var got := {"fixed": [], "never": _snos(fight, md.get("snoDisallowedAffixes")), "tags": []}
	for f in md.get("tFixedAffixData", []):
		if f is Dictionary and fight._sno(f.get("snoAffix")) > 0:
			got.fixed.append([fight._sno(f.snoAffix), int(f.get("nMinLevelReq", 0))])
	for tag in md.get("arForcedMonsterTags", []):
		if tag != null:
			got.tags.append(String(tag).hex_to_int() if tag is String else int(tag))
	return got


# The same with what its tags fix and forbid (GameBalance MonsterTags).
static func _with_tags(own: Dictionary) -> Dictionary:
	var got := {"fixed": (own.get("fixed", []) as Array).duplicate(), "never": (own.get("never", []) as Array).duplicate()}
	for tag in own.get("tags", []):
		var t: Dictionary = _limits.tags.get(tag, {})
		got.never.append_array(t.get("never", []))
		for sno in t.get("fixed", []):
			got.fixed.append([sno, 0])
	return got


## What a spawner's record says of those it puts out: {} for nothing.
static func of_spawner(fight, inst: Dictionary) -> Dictionary:
	var got := {"fixed": _snos(fight, inst.get("snoSpawnFixedAffix")), "more": int(inst.get("nSpawnAdditionalAffixCount", 0)), "never": _snos(fight, inst.get("arDisallowedAffixes"))}
	return got if not got.fixed.is_empty() or got.more > 0 or not got.never.is_empty() else {}


## How many traits one of this rank has altogether, and the place in arAllowedCount.
static func number(rank: int) -> Array:
	var row: Dictionary = _limits.get("tiers", {}).get(Rules.whole("fight.difficulty_tier", 1), {})
	var told := Rules.whole("fight.traits_%s" % {CHAMPION: "champion", ELITE: "elite", SUPER_ELITE: "super"}.get(rank, "none"), -1)
	return [told if told >= 0 else int(row.get(rank, 0)), int(row.get("place", 0))]


## The traits of one with this rank: the fixed ones, then drawn ones up to its number. `off`: Callable(trait) -> whether it is not given now.
static func roll(rank: int, level: int, own: Dictionary, spawner: Dictionary, off: Callable, rng: RandomNumberGenerator) -> Array:
	var got := []
	for f in own.get("fixed", []) + (spawner.get("fixed", []) as Array).map(func(s): return [s, 0]):
		var t: Dictionary = _all.get(int(f[0]), {})
		if not t.is_empty() and level >= int(f[1]) and not got.has(t) and got.size() < MOST and not off.call(t):
			got.append(t)
	if not (rank in [CHAMPION, ELITE, SUPER_ELITE]) or not Rules.flag("fight.traits_drawn", true):
		return got
	var n := number(rank)
	var most := mini(MOST, maxi(int(n[0]), got.size()) + int(spawner.get("more", 0)))
	var never: Array = own.get("never", []) + spawner.get("never", [])
	var can: Array = _all.values().filter(func(t): return t.draw and not never.has(t.sno) and not off.call(t))
	while got.size() < most:
		can = can.filter(func(t): return not got.has(t) and got.filter(func(g): return g.category == t.category).size() < _may(t.category, rank, int(n[1])))
		if can.is_empty():
			break
		got.append(can[rng.randi() % can.size()])
	return got


static func _may(category: String, rank: int, place: int) -> int:
	var list: Array = _limits.allowed.get(category, {}).get(rank, [])
	return int(list[clampi(place, 0, list.size() - 1)]) if not list.is_empty() else MOST


## One of the fight gets its traits, once. False while they are not read yet.
func give(c, a: Dictionary) -> bool:
	if a.has("traits") or not Rules.flag("fight.traits", true):
		return true
	var m: Dictionary = c.monster(int(a.get("actor", -1)))
	if m.is_empty():
		return false
	if a.has("summoned_by"):
		return true
	if not ready():
		if c.job.is_valid() or not c.Stats.may_read():      # (the worker reads them: combat.gd meet_waiting)
			return false
		all(c)
	var own := _with_tags(m.get("traits", {}))
	var rank := int(a.get("rank", m.get("rarity", 0)))
	var spawner: Dictionary = a.get("said_traits", {})
	var off := func(t: Dictionary) -> bool: return t.disabled.any(func(p): return c.stats.told.any(func(l): return int(l.get("power", 0)) == p))
	var lot = [a.spawner, a.get("marker", []), rank, int(a.actor)] if a.has("spawner") and Rules.flag("fight.traits_shared", true) else null
	var got: Array = _lots[lot] if _lots.has(lot) else roll(rank, int(c.hero.level) if "level" in c.hero else 1, own, spawner, off, c.rng)
	if lot != null:
		_lots[lot] = got
	if got.is_empty():
		return true
	a["traits"] = got
	a["trait_waits"] = {}
	for t in got:
		for d in t.does:
			if int(d.looks.own) > 0 and d.form != "none":
				(a.get_or_add("shows", {}) as Dictionary)["fx%d@0" % int(d.looks.own)] = {"left": INF, "clip": false}
			if d.what == "pace":
				MonsterCasts._give(a, "trait%d" % int(d.power), {"left": INF, "pace": 1.0 + float(d.v)})
			elif d.what == "firm":
				a["firm"] = CONTROLS
	print("combat: %d of rank %d has %s" % [int(a.actor), rank, ", ".join(got.map(func(t): return t.name))])
	return true


# ---- in the fight ----

func clear() -> void:
	for w in out:
		if is_instance_valid(w.node):
			(w.node as Node).queue_free()
	out.clear()
	_lots.clear()


## For state_looks.gd tick(): the places as bodies.
func bodies() -> Array:
	return out.filter(func(w): return is_instance_valid(w.node) and w.on.has("shows")).map(func(w): return [w.on, w.node, w.actor, false, w.wide])


## The effects one with these traits will show.
static func names(a: Dictionary) -> Array:
	var got := []
	for t in a.get("traits", []):
		for d in t.does:
			for k in d.looks:
				if int(d.looks[k]) > 0:
					got.append("fx%d@0" % int(d.looks[k]))
	return got


static func _wide_of(d: Dictionary) -> float:
	return float(d.wide) if float(d.wide) > 0.0 else Rules.num("fight.trait_wide", 3.0)


## Which cast of a trait it begins now, as an attack of combat.gd's loop; {} for none.
func pick(c, a: Dictionary, f: Dictionary, m: Dictionary, gap: float, dt: float) -> Dictionary:
	if not a.has("traits") or float(f.get("rest", 0.0)) > dt or States.quiet(a) or gap > Rules.num("fight.trait_range", 20.0) or float(a.trait_waits.get("all", 0.0)) > 0.0:
		return {}
	var can := []
	for t in a.traits:
		for d in t.does:
			if not d.cast or d.dies or not (d.form in ["shot", "place", "shield", "calls", "leaps"]):
				continue
			if not a.trait_waits.has(d.power):      # OURS: the first within so many seconds of the fight's start
				a.trait_waits[d.power] = c.rng.randf() * Rules.num("fight.trait_first", 4.0)
			if float(a.trait_waits[d.power]) <= 0.0 and (d.form != "calls" or c.casts.place.is_valid() and int(a.get("trait_calls", 0)) < Rules.whole("fight.trait_calls_all", 6) and not _whom(c, a, d).is_empty()):
				can.append(d)
	if can.is_empty():
		return {}
	var d: Dictionary = can[c.rng.randi() % can.size()]
	a.trait_waits[d.power] = Rules.num("fight.trait_every", 8.0) * c.rng.randf_range(0.75, 1.25)
	a.trait_waits["all"] = Rules.num("fight.trait_gap", 3.0)
	var clip: Dictionary = m.get("trait_clip", {})
	if clip.is_empty() or a.get("player") == null or not (a.player as AnimationPlayer).has_animation(SLOT):
		cast(c, a, d)      # without the clip: at once, it goes on with what it does
		return {}
	return {"cast": "trait", "does": d, "power": d.power, "name": d.name, "slot": SLOT, "steps": [], "scalar": 0.0, "reach": INF, "cooldown": 0.0, "damage_type": 0, "shows": []}.merged(clip)


## The moment of the cast.
func cast(c, a: Dictionary, d: Dictionary) -> void:
	print("combat: %d uses %s (%s)" % [int(a.get("actor", -1)), d.name, d.form])
	if int(d.looks.cast) > 0:
		(a.get_or_add("shows", {}) as Dictionary)["fx%d@0" % int(d.looks.cast)] = {"left": Rules.num("fight.trait_seen", 1.5), "clip": false}
	var here: Vector3 = (a.node as Node3D).position
	match String(d.form):
		"shield":
			MonsterCasts._give(a, "shield", {"left": float(d.shield.seconds), "life": float(d.shield.share) * c.ambient.life_of(a)})
		"calls":
			_calls(c, a, d)
		"shot":
			var gap: float = c._gap(a, (c.hero as Node3D).position)
			var seconds := maxf(0.05, gap / maxf(1.0, Rules.num("fight.projectile_speed", 20.0)))
			c.missiles.send(c.ambient, d.missile, a.node, c.hero, seconds)
			_put(c, a, d, (c.hero as Node3D).position, seconds, false)
		"leaps":
			var at: Vector3 = (c.hero as Node3D).position
			var to: Vector3 = c.summons._floor(c, at + (here - at).normalized() * (float(a.get("radius", 0.5)) + 1.0), here)
			(a.node as Node3D).position = to
			a.path = PackedVector3Array()
			a.path_i = 0
			_put(c, a, d, to, Rules.num("fight.trait_delay", 1.2), true)
		_:
			_put(c, a, d, (c.hero as Node3D).position if not d.dies and d.cast else here, Rules.num("fight.trait_delay", 1.2), true)


# It will strike round `at` in `after` s; whoever has left that place by then is not hit.
func _put(c, a: Dictionary, d: Dictionary, at: Vector3, after: float, warns: bool) -> void:
	if d.blows.is_empty() and d.lays.is_empty():
		return
	var node := Node3D.new()
	(c.hero as Node3D).get_parent().add_child(node)
	node.position = at
	var w := {"a": a, "actor": int(a.get("actor", -1)), "d": d, "at": at, "left": after, "node": node, "on": {}, "stays": Rules.num("fight.trait_seen", 1.5), "wide": _wide_of(d)}
	if warns and int(d.looks.warn) > 0:
		w.on["shows"] = {"fx%d@0" % int(d.looks.warn): {"left": INF, "clip": false}}
	out.append(w)


# Whom the summoner calls: of those its own record names (ptMonsterData.arSummonActors, with their limits), [who, how many]; [] when it has
# them all. HYPOTHESIS: 2305 foes name some and few have a power for it. When it names none, and for one that splits: plain ones of its own
# kind, as many as the power's number says.
func _whom(c, a: Dictionary, d: Dictionary) -> Array:
	var m: Dictionary = c.monster(int(a.actor))
	if not d.dies and not (m.get("summons", {}).get("who", []) as Array).is_empty():
		var one: Dictionary = c.casts._call(c, a, m)
		return [int(one.actor), int(one.count)] if not one.is_empty() else []
	return [int(a.actor), int(d.v)]


func _calls(c, a: Dictionary, d: Dictionary) -> void:
	var whom := _whom(c, a, d)
	var n := clampi(int(whom[1]), 0, Rules.whole("fight.trait_calls_most", 4)) if not whom.is_empty() else 0
	if n <= 0 or not c.casts.place.is_valid() or int(a.get("trait_calls", 0)) >= Rules.whole("fight.trait_calls_all", 6):
		return
	var items := []
	for i in n:
		items.append({"actor": int(whom[0]), "position": c.casts._spot(c, a), "rotation": (a.node as Node3D).quaternion, "enter": "called", "rank": 0})
	a["trait_calls"] = int(a.get("trait_calls", 0)) + n
	if d.dies:      # (monster_casts.gd puts none down for one who has fallen)
		c.casts.place.call(items, func(placed):
			for e in placed if is_instance_valid(c.ambient) else []:
				for o in c.ambient.actors.filter(func(x): return is_same(x.get("node"), e.node)):
					o["summoned_by"] = -1
					o["rank"] = 0)
	else:
		c.casts._put(a, {"summons": {"seconds": 0.0}}, items, {})


func _strikes(c, a: Dictionary, d: Dictionary) -> void:
	var laid := false
	for b in d.blows:
		c._blow(a, {"power": d.power, "name": d.name, "reach": INF, "scalar": b.scalar, "damage_type": b.damage_type, "lays": b.lays + (d.lays if not laid else [])})
		laid = true
		if String(d.form) != "with_blow":      # HYPOTHESIS: its further payloads are for others, or for a later moment
			break
	if not laid and not d.lays.is_empty():
		c._blow(a, {"cast": "curse", "power": d.power, "name": d.name, "reach": INF, "scalar": 0.0, "damage_type": 0, "lays": d.lays})


## Each frame, once: what was let go comes down.
func fly(c, dt: float) -> void:
	for w in out.duplicate():
		w.left -= dt
		if float(w.left) > 0.0:
			continue
		if not w.has("done"):
			w["done"] = true
			w.on.erase("shows")
			if int(w.d.looks.hit) > 0:
				w.on["shows"] = {"fx%d@0" % int(w.d.looks.hit): {"left": INF, "clip": false}}
			var his: float = float(c.hero.get("radius")) if "radius" in c.hero else 0.0
			if is_instance_valid(w.a.get("node")) and float(c.hero.life) > 0.0 and Reach.apart((c.hero as Node3D).position, w.at) - his <= float(w.wide):
				_strikes(c, w.a, w.d)
		if float(w.left) <= -float(w.stays):
			if is_instance_valid(w.node):
				(w.node as Node).queue_free()
			out.erase(w)


## Each frame of one in a fight: its waits, and what goes out from it.
func tick(c, a: Dictionary, dt: float) -> void:
	if not a.has("traits") or not (a.get("fight") is Dictionary) or not (String(a.fight.state) in ["chase", "swing", "hit"]):
		return
	for k in a.trait_waits:
		a.trait_waits[k] = maxf(0.0, float(a.trait_waits[k]) - dt)
	for t in a.traits:
		for d in t.does:
			if d.form != "round" or d.dies:
				continue
			var key := "round%d" % int(d.power)
			if not a.trait_waits.has(key):
				a.trait_waits[key] = Rules.num("fight.trait_first", 4.0) * c.rng.randf()
			if float(a.trait_waits[key]) > 0.0 or c._gap(a, (c.hero as Node3D).position) > _wide_of(d) or States.quiet(a):
				continue
			if d.blows.is_empty():      # an aura: laid again and again while he is near
				a.trait_waits[key] = Rules.num("fight.trait_aura_every", 0.5)
				_strikes(c, a, d)
			else:
				a.trait_waits[key] = Rules.num("fight.trait_every", 8.0) * c.rng.randf_range(0.75, 1.25)
				_put(c, a, d, (a.node as Node3D).position, Rules.num("fight.trait_delay", 1.2), true)


## Its blow has landed on the hero: what comes with its blows, no more often than a cast.
func struck(c, a: Dictionary) -> void:
	for t in a.get("traits", []):
		for d in t.does:
			if d.form == "with_blow" and float(a.trait_waits.get(d.power, 0.0)) <= 0.0:
				a.trait_waits[d.power] = Rules.num("fight.trait_every", 8.0)
				c._lay_on_hero(a, {"power": d.power, "name": d.name, "lays": d.lays}, int(c.hero.level) if "level" in c.hero else 1, c.state_with(a))


## What is left of `damage` of this kind done to `a` from `from` (Vector3.INF: no blow, damage over time).
static func takes(a: Dictionary, damage: float, type: int, from := Vector3.INF) -> float:
	for t in a.get("traits", []):
		for d in t.does:
			if d.what == "resists" and type in d.kinds:
				damage *= clampf(1.0 - float(d.v), 0.0, 1.0)
			elif d.what == "suppress" and from != Vector3.INF and Reach.apart((a.node as Node3D).position, from) - float(a.get("radius", 0.0)) > Rules.num("fight.trait_suppress", 5.0):
				return 0.0
	return damage


## One has fallen: what it does as it falls, and those near who gain by it.
func died(c, a: Dictionary) -> void:
	for t in a.get("traits", []):
		for d in t.does:
			if d.dies:
				cast(c, a, d)
	for o in c.fighters() if is_instance_valid(a.get("node")) else []:
		if not o.has("traits") or o.get("dead", false) or is_same(o, a) or not is_instance_valid(o.get("node")) or (o.node as Node3D).position.distance_to((a.node as Node3D).position) > Rules.num("fight.trait_near", 12.0):
			continue
		for t in o.traits:
			for d in t.does:
				if d.form == "heaps" and float(d.v) > 0.0:
					var key := "trait%d" % int(d.power)
					var n := mini(int(d.heaps), int(MonsterCasts._boons(o).get(key, {}).get("n", 0)) + 1)
					MonsterCasts._give(o, key, {"left": INF, "blow": 1.0 + float(d.v) * n, "n": n})
					print("combat: %d gains by %s, %d of %d" % [int(o.actor), d.name, n, int(d.heaps)])
