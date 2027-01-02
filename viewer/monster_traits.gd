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
#   A cast that depends on an actor of a monster's make without a missile's data (the wall of Waller 716038, the totem 751658, the orb of
#       Earthquake 2445778) puts it down (_stands_of): for the longest time a buff of the cast tells, with the effects its record puts on it
#       as it is made, shutting the way by its box where eNavBehavior is 1; it strikes with the power its AI leads to, else with the cast's.
#       One whose striking effect is called an explosion strikes once, as its time ends (FireOrbs); the others again and again.
#   vortex pulls the hero, shielded keeps harm from its bearer and those with it, a life link shares it out among them, a fountain heals
#       them (WORDS; the numbers are formulas of the power).
# OURS of these: how many walls and where, how often a totem or an orb strikes, how long one stands whose cast has no time.
#   Ropes between bodies (the effect group of a power whose events add a rope): from a life link's bearer to those that share, from a shielded one's
#       to those it covers, and between those who bear chains, which strike who stands in them. HYPOTHESIS: of the chains' bare numbers 25, 20,
#       15 the last is how near two must be for one to begin and the first how far it holds; 0.3 s is how often it strikes.
#   Tags (arForcedMonsterTags, a spawner's arMonsterTagOverride in their place): flHealthBonus and flDamageBonus are added as shares (0.5: half as
#       much again); those with a condition are the server's.
# NOT DONE (form "none", the name and picture alone): going unseen, what comes of loot.
extends RefCounted

const Ranks = preload("res://viewer/ranks.gd")
const Rules = preload("res://viewer/rules.gd")
const DungeonAffixes = preload("res://viewer/dungeon_affixes.gd")
const Reach = preload("res://viewer/reach.gd")
const States = preload("res://viewer/states.gd")
const Depends = preload("res://viewer/depends.gd")
const Missiles = preload("res://viewer/missiles.gd")
const Barriers = preload("res://viewer/barriers.gd")
const HeroMoves = preload("res://viewer/hero_moves.gd")
const GameText = preload("res://viewer/game_text.gd")
const MonsterCasts = preload("res://viewer/monster_casts.gd")
const HitLooks = preload("res://viewer/hit_looks.gd")
const MoreEffects = preload("res://viewer/more_effects.gd")
const KEEP := 0.25                  # s a rope outlives the last frame that asked for it

const GROUP := 107
const NAMES_TABLE := 44325
const TAGS_TABLE := 1441616
const CATEGORIES := 2440465
const TIERS := 1973217
const MOST := 6                     # monsterACD: snoMonsterAffixes[6]
const CHAMPION := Ranks.CHAMPION
const ELITE := Ranks.ELITE
const SUPER_ELITE := Ranks.SUPER_ELITE
const KEY := "AnimKey_MonsterAffix_Cast"      # the key of the clip in the anim sets; the casts depend on this power
const SLOT := "attack_trait"
const CONTROLS := 0x3FFF            # the 14 kinds of dwCCFlags
# not drawn, a reading of names (OURS): left overs, trials and what belongs to a season or an event
const NOT_DRAWN := "DEPRECATED|^Test_|^S\\d+_|^X\\d+_|^FYM_|^proto|^VFX_"
# what the bare numbers of a power mean, by a word of its name (HYPOTHESIS): [what, the formula that is its number, -1 none]
const WORDS := {"resist": ["resists", 0], "fleet": ["pace", 0], "commanding": ["firm", -1], "suppressor": ["suppress", -1],
	"teleporter": ["leaps", -1], "summoner": ["calls", 0], "splitter": ["calls", 0], "vortex": ["pulls", 1], "shielded": ["covers", 1], "link": ["links", 1], "fountain": ["heals", 2], "breaker": ["breaks", -1], "chains": ["chains", 6]}
const NEAR := {"covers": 4, "links": 1, "heals": 0, "pulls": 0, "chains": 8}      # the formula that is how far it reaches (HYPOTHESIS)
const DYING := ["splitter", "martyrdom"]                        # it does it as it falls
const WITH_BLOWS := ["hitter", "breaker", "debilitate", "sapper"]      # its own blows carry it

static var _all = null      # sno -> trait
static var _limits := {}    # {"tiers": tier -> {place, elite, champion, super}, "allowed": category -> {rank -> [16]}, "tags": hash -> {fixed, not}}
static var _lock := Mutex.new()

var out := []               # what is on its way: {a, d, trait, at, left, node, on, stays}
var _lots := {}             # spawner -> [traits]: those of one spawner share them
var _ties := {}             # "<body> <body> <power>" -> {a, o, d, left, ropes}: the ropes between bodies
var walls_no := 0           # raised with each wall that is put down or goes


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
		var more := [float(e.get("flHealthBonus", 0.0)), float(e.get("flDamageBonus", 0.0))]
		if not (e.get("snoCondition") is Dictionary) and not (fixed.is_empty() and never.is_empty() and more == [0.0, 0.0]):
			tags[GameText.token_hash(String(e.tHeader.szName))] = {"fixed": fixed, "never": never, "life": more[0], "blow": more[1]}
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
static func _does(fight, power: int, cast: bool, stood := false) -> Dictionary:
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
			d.blows.append({"scalar": share, "damage_type": type if type >= 0 else maxi(0, int(p.get("eDamageType", 0))), "lays": lays, "hit": HitLooks.of_payload(pl)})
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
	if NEAR.has(d.what):
		d["near"] = formula.call(int(NEAR[d.what]))
		if d.what == "heals":
			d["every"] = formula.call(1)
		elif d.what == "pulls":
			d["seconds"] = formula.call(3)
		elif d.what == "chains":
			d["every"] = formula.call(0)
	d["ropes"] = _ropes(fight.storage, int(d.looks.rope)) if int(d.looks.rope) > 0 else []
	if d.what == "chains" and (cast or d.ropes.is_empty()):
		d.what = ""
	d["stands"] = _stands_of(fight, p, power, number) if cast and not stood else {}
	if not d.stands.is_empty():
		var hit := int((d.stands.does if not d.stands.does.is_empty() else d).looks.hit)
		d.stands["bursts"] = String(fight.storage.sno_info(hit).get("name", "")).to_lower().contains("explo") if hit > 0 else false
	if int(d.heaps) > 0:
		d.v = formula.call(0)
	d["missile"] = Missiles.of_power(fight, power, "", int(p.get("eDamageType", 0))) if not d.blows.is_empty() or not d.lays.is_empty() else {}
	var hurts: bool = not d.blows.is_empty() or not d.lays.is_empty()
	if not d.shield.is_empty():
		d.form = "shield"
	elif not d.stands.is_empty():
		d.form = "stands"
	elif d.what in ["calls", "leaps"] or d.what == "pulls" and cast:
		d.form = d.what
	elif d.what == "chains":
		d.form = "own"
	elif hurts:
		d.form = "with_blow" if WITH_BLOWS.any(func(w): return w in words) else "round" if not cast else "shot" if not d.missile.is_empty() else "place"
	elif int(d.heaps) > 0:
		d.form = "heaps"
	elif d.what != "":
		d.form = "own"
	return d


# What a cast puts down: {actor, seconds, shows, box: {mid, half} or {}, does}; {} for nothing.
static func _stands_of(fight, p: Dictionary, power: int, number: Callable) -> Dictionary:
	for id in Depends.actors_of(fight.storage, power):
		var r: Dictionary = fight._rec(int(id))
		var md = r.get("ptMonsterData")
		if not (md is Array) or md.is_empty() or r.get("ptProjData") is Array and not r.ptProjData.is_empty():
			continue
		var out := {"actor": int(id), "seconds": 0.0, "shows": Missiles._shows(fight, int(id)), "box": {}, "does": {}}
		for b in p.get("arBuffs", []):
			if int(b.get("bHarmful", 0)) == 0 and int(b.get("bInfinite", 0)) == 0:
				out.seconds = maxf(out.seconds, number.call(b, "tDuration"))
		out.seconds = out.seconds if out.seconds > 1.0 else 0.0      # (1: the record's own beginning, nothing told)
		var coll = r.get("ptCollData")
		if coll is Array and not coll.is_empty() and int(coll[0].get("eCollisionShape", 0)) == Barriers.SHAPE_BOX and int(coll[0].get("eNavBehavior", 0)) == Barriers.SHUTS:
			var half: Array = coll[0].aabbCollision.wvExt
			var mid: Array = coll[0].aabbCollision.wp
			if float(half[0]) > 0.0 and float(half[1]) > 0.0:
				out.box = {"mid": Vector3(mid[0], mid[1], mid[2]), "half": Vector3(half[0], half[1], half[2])}
		for pw in MonsterCasts.named_by_ai(fight.storage, md[0].get("arAIBehaviors", [])):
			var its := _does(fight, int(pw), false, true)
			if out.does.is_empty() and not its.blows.is_empty():
				out.does = its
		return out
	return {}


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
	var got := {"own": 0, "cast": 0, "warn": 0, "hit": 0, "rope": 0}
	for g in Depends.effects_of(storage, power):
		var n := String(storage.sno_info(int(g)).get("name", "")).to_lower()
		if int(got.rope) == 0 and String(storage.record_json(int(g))).contains("TriggerEventAddRope"):
			got.rope = int(g)
			continue
		if n.begins_with("g_") or RegEx.create_from_string("sound|audio|nonelite|attractor|rope|impactscene|impactexpire").search(n) != null:
			continue
		for k in [["warn", "warning|indicator"], ["cast", "cast(?!.*(?:explosion|damage))"], ["own", "aura|ambient|_buff|attach|invul"], ["hit", "gainedhealth|explosion|burst|damage|strike|impact|aoe|detonate|payload|zombiehands"]]:
			if RegEx.create_from_string(k[1]).search(n) != null:
				if int(got[k[0]]) == 0:
					got[k[0]] = int(g)
				break
	return got


# The ropes an effect group adds, read: [{m (more_effects.gd of_event), d (read), point, xf}].
static func _ropes(storage, group: int) -> Array:
	var events := []
	load("res://viewer/state_looks.gd")._events(storage, group, 0.0, -1, false, 0, 0, Transform3D.IDENTITY, false, events)
	return events.filter(func(e): return e.has("more") and e.more.kind == "rope").map(func(e): return {"m": e.more, "d": MoreEffects.read(storage, e.more), "point": int(e.point), "xf": e.xf}) \
		.filter(func(e): return not (e.d as Dictionary).is_empty())


# Of which category it is: what holds the hero is of CrowdControl, what hurts him Offensive, what spares its bearer Defensive, the rest Passive.
static func _category(does: Array) -> String:
	if does.any(func(d): return d.form == "pulls" or not d.stands.get("box", {}).is_empty()) or does.any(func(d): return d.lays.any(func(l): return l.has("cc")) or d.blows.any(func(b): return b.lays.any(func(l): return l.has("cc")))):
		return "CrowdControl"
	if does.any(func(d): return d.form != "shield" and (not d.blows.is_empty() or not d.lays.is_empty() or d.form == "calls")):
		return "Offensive"
	if does.any(func(d): return d.form == "shield" or d.what in ["resists", "suppress", "firm", "covers", "links", "heals"]):      # (chains: Offensive, by their blow)
		return "Defensive"
	return "Offensive" if does.any(func(d): return d.cast) else "Passive"


# ---- whose they are ----

## The fixed ones of a monster's record: {fixed: [[sno, least level]], never: [sno], tags: [hash]} (combat.gd monster()).
static func of_record(fight, md: Dictionary) -> Dictionary:
	var got := {"fixed": [], "never": _snos(fight, md.get("snoDisallowedAffixes")), "tags": []}
	for f in md.get("tFixedAffixData", []):
		if f is Dictionary and fight._sno(f.get("snoAffix")) > 0:
			got.fixed.append([fight._sno(f.snoAffix), int(f.get("nMinLevelReq", 0))])
	got.tags = tags_of(md.get("arForcedMonsterTags", []))
	return got


## Tags as the records write them, as numbers.
static func tags_of(list: Array) -> Array:
	return list.filter(func(t): return t != null).map(func(t): return String(t).hex_to_int() if t is String else int(t)).filter(func(t): return t != 0 and t != -1 and t != 0xFFFFFFFF)


## What its tags add to its life and its blows; once, when its traits are given. `m`: what combat.gd monster() gives of it.
static func tagged(a: Dictionary, m: Dictionary) -> void:
	if not Rules.flag("fight.tag_bonuses", true) or a.has("tagged"):
		return
	a["tagged"] = true
	var life := 0.0
	var blow := 0.0
	for tag in a.get("said_tags", m.get("traits", {}).get("tags", [])):
		var t: Dictionary = _limits.get("tags", {}).get(tag, {})
		life += float(t.get("life", 0.0))
		blow += float(t.get("blow", 0.0))
	if life != 0.0 and a.has("life_max"):
		a.life_max *= 1.0 + life
		a.life *= 1.0 + life
	if blow != 0.0:
		MonsterCasts._give(a, "tags", {"left": INF, "blow": 1.0 + blow})
	if life != 0.0 or blow != 0.0:
		print("combat: the tags of %d: life x%.2f, blows x%.2f" % [int(a.get("actor", -1)), 1.0 + life, 1.0 + blow])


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
	if rank == Ranks.UNIQUE:      # HYPOTHESIS: the tables have no numbers of a unique elite's own: an elite's
		rank = ELITE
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
	var own := _with_tags(m.get("traits", {}).merged({"tags": a.said_tags}, true) if a.has("said_tags") else m.get("traits", {}))
	var rank := int(a.get("rank", m.get("rarity", 0)))
	var of_place := DungeonAffixes.traits(rank)      # (the dungeon's: "Elites always have the ... affix")
	if not of_place.is_empty():
		own = own.merged({"fixed": (own.get("fixed", []) as Array) + of_place.map(func(t): return [t, 0])}, true)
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
			if int(d.looks.own) > 0 and d.form != "none" and d.what != "covers":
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
		_gone(w)
	out.clear()
	walls_no += 1
	for t in _ties.values():
		_let_go(t)
	_ties.clear()
	_pull = {}
	_lots.clear()


## For state_looks.gd tick(): the places as bodies.
func bodies() -> Array:
	return out.filter(func(w): return is_instance_valid(w.node) and w.on.has("shows")).map(func(w): return [w.on, w.node, w.actor, false, w.wide])


## The walls that stand: [{box (barriers.gd box_of), at}].
func boxes() -> Array:
	return out.filter(func(w): return w.has("box")).map(func(w): return {"box": w.box, "at": w.at})


# ---- ropes between bodies ----

# One between two for `seconds` more; begun when there is none yet.
func _tie(c, a: Dictionary, o: Dictionary, d: Dictionary, seconds: float) -> void:
	if (d.get("ropes", []) as Array).is_empty() or not (c.ambient is Node):
		return
	var ids := [(a.node as Node).get_instance_id(), (o.node as Node).get_instance_id()]
	ids.sort()      # (two who both have it are tied once)
	var key := "%d %d %d" % [ids[0], ids[1], int(d.power)]
	if _ties.has(key):
		_ties[key].left = maxf(float(_ties[key].left), seconds)
		return
	var t := {"a": a, "o": o, "d": d, "left": seconds, "ropes": []}
	for e in d.ropes:
		var made = MoreEffects.begin(c.ambient, e.d, e.m, _end_on(c, a, int(d.looks.rope)), int(e.point), e.xf, Callable(), 1.0, _end_on(c, o, int(d.looks.rope)))
		if made != null:
			t.ropes.append(made)
	_ties[key] = t


# Where a rope holds on a body: Callable(hardpoint) -> place. The hardpoints are read with the effect (state_looks.gd); until then, and on a body
# without that one, OURS: fight.rope_height m up.
static func _end_on(c, a: Dictionary, group: int) -> Callable:
	var body := {"node": a.node, "skel": null}
	for s in (a.node as Node).find_children("*", "Skeleton3D", true, false):
		body.skel = s
		break
	var name := "fx%d@0" % group
	var actor := int(a.get("actor", -1))
	return func(hash: int):
		if not is_instance_valid(body.node) or a.get("dead", false):
			return null
		var points: Dictionary = c.looks._kind(name, actor, false).get("points", {}) if c.looks.ambient != null else {}
		if points.has(hash):
			return c.looks._place(body, points[hash])
		return (body.node as Node3D).transform.translated(Vector3(0, 0, Rules.num("fight.rope_height", 1.0)))


static func _let_go(t: Dictionary) -> void:
	for r in t.ropes:
		if is_instance_valid(r):
			r.let_go()


func _ties_tick(dt: float) -> void:
	for key in _ties.keys():
		var t: Dictionary = _ties[key]
		t.left -= dt
		if float(t.left) <= 0.0 or [t.a, t.o].any(func(x): return x.get("dead", false) or not is_instance_valid(x.get("node"))):
			_let_go(t)
			_ties.erase(key)


# Chains between its bearer and the others near who bear them too; they strike the hero who stands in one.
func _chains(c, a: Dictionary, d: Dictionary) -> void:
	var mine: int = (a.node as Node).get_instance_id()
	var held: Array = a.get("chained", [])
	var now := []
	for o in _with(c, a, maxf(float(d.v), float(d.near))):
		if (o.node as Node).get_instance_id() > mine and o.get("traits", []).any(func(t): return t.does.any(func(x): return int(x.power) == int(d.power))) \
				and (held.any(func(h): return is_same(h, o)) or (o.node as Node3D).position.distance_to((a.node as Node3D).position) <= float(d.near)):
			now.append(o)
	a["chained"] = now
	var at: Vector3 = (c.hero as Node3D).position
	var wide := Rules.num("fight.chain_wide", 0.5) + (float(c.hero.radius) if "radius" in c.hero else 0.45)
	var struck := false
	for o in a.chained:
		_tie(c, a, o, d, KEEP)
		struck = struck or Geometry3D.get_closest_point_to_segment(at, (a.node as Node3D).position, (o.node as Node3D).position).distance_to(at) <= wide
	var key := "side%d" % int(d.power)
	if struck and float(a.trait_waits[key]) <= 0.0:
		a.trait_waits[key] = maxf(0.1, float(d.every))
		_strikes(c, a, d)


## The effects one with these traits will show.
static func names(a: Dictionary) -> Array:
	var got := []
	for t in a.get("traits", []):
		for d in t.does:
			for k in d.looks:
				if int(d.looks[k]) > 0:
					got.append("fx%d@0" % int(d.looks[k]))
	return got


## What those put down will show, by their own actor: [[actor, names]].
static func stood_names(a: Dictionary) -> Array:
	var got := []
	for t in a.get("traits", []):
		for d in t.does:
			if not d.stands.is_empty():
				var its: Array = d.stands.shows.duplicate()
				if int(d.stands.does.get("looks", {}).get("hit", 0)) > 0:
					its.append("fx%d@0" % int(d.stands.does.looks.hit))
				got.append([int(d.stands.actor), its])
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
			if not d.cast or d.dies or not (d.form in ["shot", "place", "shield", "calls", "leaps", "stands", "pulls"]) or d.form == "pulls" and gap > float(d.near):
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
		"stands":
			_stand(c, a, d)
		"pulls":
			_pull = {"a": a, "wait": Rules.num("fight.trait_delay", 1.2), "left": maxf(0.05, float(d.seconds)), "d": d}
		"shot":
			var gap: float = c._gap(a, (c.hero as Node3D).position)
			var told := float(d.missile.get("speed", 0.0))
			var seconds := maxf(0.05, gap / maxf(1.0, told if told > 0.0 else Rules.num("fight.projectile_speed", 20.0)))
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


# Puts down what the cast names round the hero: one that shuts the way as sides of a square about him, the last one open (OURS: three,
# fight.trait_walls), any other where he stands.
func _stand(c, a: Dictionary, d: Dictionary) -> void:
	var s: Dictionary = d.stands
	var mid: Vector3 = (c.hero as Node3D).position
	var turn: float = c.rng.randi() % 4 * PI / 2.0 + (a.node as Node3D).rotation.z
	var items := []
	var lot := []
	for i in Rules.whole("fight.trait_walls", 3) if not s.box.is_empty() else 1:
		var turned := Quaternion(Vector3(0, 0, 1), turn + i * PI / 2.0)
		var at := mid
		if not s.box.is_empty():      # a wall's thin side is its x; they meet at the corners
			at = c.summons._floor(c, mid + turned * Vector3(float(s.box.half.y) - float(s.box.half.x), 0, 0), mid)
			at.z = at.z if absf(at.z - mid.z) < 1.5 else mid.z
		var node := Node3D.new()
		(c.hero as Node3D).get_parent().add_child(node)
		node.transform = Transform3D(Basis(turned), at)
		walls_no += 1
		var w := {"a": a, "actor": int(s.actor), "d": s.does if not s.does.is_empty() else d, "at": at, "node": node, "on": {}, "wide": _wide_of(d), "stands": true, "bodies": c.hero.bodies if "bodies" in c.hero else null,
			"left": float(s.seconds) if float(s.seconds) > 0.0 else Rules.num("fight.trait_stands", 6.0), "next": Rules.num("fight.trait_stand_every", 2.0), "bursts": s.bursts, "model": {}, "body": {}, "flash": 0.0}
		if not s.shows.is_empty():
			w.on["shows"] = {}
			for n in s.shows:
				w.on.shows[n] = {"left": INF, "clip": false}
		var box: Dictionary = Barriers.box_of({"rotation": turned, "scale": Vector3.ONE, "position": at, "mid": s.box.mid, "half": s.box.half}) if not s.box.is_empty() else {}
		if not box.is_empty():      # (it stops the foes too: combat.gd barred, _way)
			w["box"] = box
		if not box.is_empty() and "bodies" in c.hero and c.hero.bodies != null:
			w.body = {"node": node, "player": null, "at": Vector3(box.at.x, box.at.y, at.z), "radius": (box.half as Vector2).length(), "actor": int(s.actor),
				"holder": node.get_instance_id(), "destroyable": false, "tall": float(s.box.half.z) * 2.0, "box": box, "barrier": true}
			c.hero.bodies.put(w.body)
		out.append(w)
		lot.append(w)
		items.append({"actor": int(s.actor), "position": at, "rotation": turned, "enter": "called", "rank": 0, "peace": true})
	if c.casts.place.is_valid():      # its model with its clips (an empty mark has none: the effects are all there is)
		c.casts.place.call(items, _stood.bind(weakref(c), lot))


# Each of those put down belongs to one that stands; one that came too late goes again.
func _stood(placed: Array, whose: WeakRef, lot: Array) -> void:
	var c = whose.get_ref()
	if c == null or not is_instance_valid(c.ambient):
		return
	for e in placed:
		for o in c.ambient.actors.filter(func(x): return is_same(x.get("node"), e.node)):
			o["peace"] = true
			o["rank"] = 0
			o["radius"] = 0.0
			o["traits_of"] = true
			var mine := lot.filter(func(w): return (w.model as Dictionary).is_empty() and (w.at as Vector3).distance_to(e.position) < 0.1 and out.any(func(x): return is_same(x, w)))
			if mine.is_empty():
				c.ambient.take_out(o)
				continue
			mine[0].model = {"entry": o, "ambient": c.ambient}
			if o.get("player") != null and (o.player as AnimationPlayer).has_animation("enter"):
				(o.player as AnimationPlayer).play("enter")


static func _gone(w: Dictionary, stays := false) -> void:      # (`stays`: its place alone)
	var m: Dictionary = w.get("model", {})
	if not m.is_empty() and is_instance_valid(m.ambient) and is_instance_valid(m.entry.get("node")):
		m.ambient.take_out(m.entry)
	w["model"] = {}
	if not (w.get("body", {}) as Dictionary).is_empty() and is_instance_valid(w.bodies):
		w.bodies.drop(w.body)
	w["body"] = {}
	if not stays and is_instance_valid(w.node):
		(w.node as Node).queue_free()


# One that stands: it strikes those near in its time, and goes.
func _stand_tick(c, w: Dictionary, dt: float) -> void:
	w.left -= dt
	w.next -= dt
	w.flash -= dt
	if w.bursts:
		w.next = INF
		if float(w.left) <= 0.0:      # it goes off, and its burst is seen a while
			w.bursts = false
			w.left = Rules.num("fight.trait_seen", 1.5)
			w.next = 0.0
			_gone(w, true)
	if float(w.flash) <= 0.0 and w.on.has("flash"):
		w.on.shows.erase(w.on.flash)
		w.on.erase("flash")
	if float(w.left) <= 0.0 or not is_instance_valid(w.a.get("node")) and not w.d.blows.is_empty():
		walls_no += 1
		_gone(w)
		out.erase(w)
	elif float(w.next) <= 0.0 and not w.d.blows.is_empty():
		w.next = Rules.num("fight.trait_stand_every", 2.0)
		if int(w.d.looks.hit) > 0:
			w.on["flash"] = "fx%d@0" % int(w.d.looks.hit)
			(w.on.get_or_add("shows", {}) as Dictionary)[w.on.flash] = {"left": INF, "clip": false}
			w.flash = float(w.next) * 0.75
		if _reaches(c, w):
			_strikes(c, w.a, w.d)


static func _reaches(c, w: Dictionary) -> bool:
	var his: float = float(c.hero.get("radius")) if "radius" in c.hero else 0.0
	return is_instance_valid(w.a.get("node")) and float(c.hero.life) > 0.0 and Reach.apart((c.hero as Node3D).position, w.at) - his <= float(w.wide)


# The hero is drawn to the bearer over the walk grid, as far as he could go himself, up to d.v m from its body.
var _pull := {}
func _pull_tick(c, dt: float) -> void:
	if _pull.is_empty():
		return
	_pull.wait -= dt
	if float(_pull.wait) > 0.0:
		return
	if not is_instance_valid(_pull.a.get("node")) or _pull.a.get("dead", false) or float(c.hero.life) <= 0.0:
		_pull = {}
		return
	if not _pull.has("to"):
		var at: Vector3 = (_pull.a.node as Node3D).position
		var from: Vector3 = (c.hero as Node3D).position
		var gap: float = c._gap(_pull.a, from)
		if gap > float(_pull.d.near) or gap <= float(_pull.d.v) or c.guard.has("free") or c.guard.has("immune"):
			_pull = {}
			return
		var want := from + Vector3(at.x - from.x, at.y - from.y, 0).normalized() * (gap - float(_pull.d.v))
		_pull["from"] = from
		_pull["to"] = HeroMoves.end_of(c.hero, want, {"range": gap, "through": true, "way": false}, false)
		_pull["whole"] = float(_pull.left)
		print("combat: %d pulls the hero %.1f m" % [int(_pull.a.get("actor", -1)), from.distance_to(_pull.to)])
	_pull.left -= dt
	(c.hero as Node3D).position = (_pull.from as Vector3).lerp(_pull.to, clampf(1.0 - float(_pull.left) / float(_pull.whole), 0.0, 1.0))
	if float(_pull.left) <= 0.0:
		_pull = {}


# Those of its side that fight within `near` m of it, itself left out.
static func _with(c, a: Dictionary, near: float) -> Array:
	return c.fighters().filter(func(o): return not is_same(o, a) and o.has("fight") and not o.get("dead", false) and not o.get("peace", false) and is_instance_valid(o.get("node")) \
		and (o.node as Node3D).position.distance_to((a.node as Node3D).position) <= near)


# What its own power does for its side, as its time comes.
func _sides(c, a: Dictionary, d: Dictionary, dt: float) -> void:
	var key := "side%d" % int(d.power)
	if not a.trait_waits.has(key):
		a.trait_waits[key] = Rules.num("fight.trait_first", 4.0) * c.rng.randf()
	match String(d.what):
		"covers":
			if float(a.trait_waits[key]) > 0.0:
				return
			a.trait_waits[key] = float(d.v) + Rules.num("fight.trait_every", 8.0)
			for o in [a] + _with(c, a, float(d.near)):
				o["covered"] = float(d.v)
				if not is_same(o, a):
					_tie(c, a, o, d, float(d.v))
				for g in [int(d.looks.own)] if int(d.looks.own) > 0 else []:
					(o.get_or_add("shows", {}) as Dictionary)["fx%d@0" % g] = {"left": float(d.v), "clip": false}
			print("combat: %d covers its side for %.1f s" % [int(a.actor), float(d.v)])
		"heals":
			if float(a.trait_waits[key]) > 0.0:
				return
			a.trait_waits[key] = maxf(0.5, float(d.every))
			for o in [a] + _with(c, a, float(d.near)):
				if float(o.get("life", 0.0)) > 0.0 and float(o.life) < float(o.life_max):
					o.life = minf(float(o.life_max), float(o.life) + float(d.v) * float(o.life_max))
					MonsterCasts.impact(o, int(d.looks.hit))
		"links":
			_pays(c, a)
			a["linked"] = _with(c, a, float(d.v))
			for o in a.linked:
				_tie(c, a, o, d, KEEP)
		"chains":
			_chains(c, a, d)


# The others of a life link bear their share of what struck `a` (it is not shared out again).
static func _pays(c, a: Dictionary) -> void:
	if not a.has("link_owes"):
		return
	var owes: Array = a.link_owes
	a.erase("link_owes")
	for o in a.get("linked", []):
		if o.get("dead", false) or o.has("covered") or not is_instance_valid(o.get("node")):
			continue
		c.ambient.hurt(o, c.casts.through(o, float(owes[0])), int(owes[1]), (c.hero as Node3D).position)
		if o.get("dead", false):
			c._died(o)


# What is left of `damage` to the one struck after the link's shares.
static func _shared(a: Dictionary, damage: float, type: int) -> float:
	var n: int = a.get("linked", []).size()
	if n == 0:
		return damage
	var part := damage / (n + 1)
	a["link_owes"] = [float(a.get("link_owes", [0.0])[0]) + part, type]
	return part


## How many times over its blow counts against his barriers.
static func breaks(a: Dictionary) -> float:
	return Rules.num("fight.trait_breaks", 2.0) if a.get("traits", []).any(func(t): return t.does.any(func(d): return d.what == "breaks")) else 1.0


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
		c._blow(a, {"power": d.power, "name": d.name, "reach": INF, "scalar": b.scalar, "damage_type": b.damage_type, "lays": b.lays + (d.lays if not laid else []), "missile": d.get("missile", {}), "hit": b.get("hit", {})})
		laid = true
		if String(d.form) != "with_blow":      # HYPOTHESIS: its further payloads are for others, or for a later moment
			break
	if not laid and not d.lays.is_empty():
		c._blow(a, {"cast": "curse", "power": d.power, "name": d.name, "reach": INF, "scalar": 0.0, "damage_type": 0, "lays": d.lays})


## Each frame, once: what was let go comes down.
func fly(c, dt: float) -> void:
	_pull_tick(c, dt)
	_ties_tick(dt)
	for w in out.duplicate():
		if w.has("stands"):
			_stand_tick(c, w, dt)
			continue
		w.left -= dt
		if float(w.left) > 0.0:
			continue
		if not w.has("done"):
			w["done"] = true
			w.on.erase("shows")
			if int(w.d.looks.hit) > 0:
				w.on["shows"] = {"fx%d@0" % int(w.d.looks.hit): {"left": INF, "clip": false}}
			if _reaches(c, w):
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
			if d.what in ["covers", "heals", "links", "chains"]:
				_sides(c, a, d, dt)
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
	if a.has("covered"):
		return 0.0
	for t in a.get("traits", []):
		for d in t.does:
			if d.what == "resists" and type in d.kinds:
				damage *= clampf(1.0 - float(d.v), 0.0, 1.0)
			elif d.what == "suppress" and from != Vector3.INF and Reach.apart((a.node as Node3D).position, from) - float(a.get("radius", 0.0)) > Rules.num("fight.trait_suppress", 5.0):
				return 0.0
			elif d.what == "links":
				damage = _shared(a, damage, type)
	return damage


## The time of what another's trait gave one of its side.
static func covered(a: Dictionary, dt: float) -> void:
	if a.has("covered"):
		a.covered -= dt
		if float(a.covered) <= 0.0:
			a.erase("covered")


## One has fallen: what it does as it falls, and those near who gain by it.
func died(c, a: Dictionary) -> void:
	_pays(c, a)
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
