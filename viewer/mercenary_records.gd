# The mercenaries as the game's records tell of them (docs/15 and docs/11_mercenaries.md).
#
# From the game:
#   GlobalDefinition (group 21) with GlobalMercenaryData: the classes in their order (arMercenaryClassData; the number of one
#       is eMercenaryClass everywhere else), dwMercenaryMaxLevel, snoMercFeatureUnlockedCondition and the nine opportunities
#       a reinforcement may wait for (arMercOpportunityStringsForTooltips, their words in the list MercenaryUI);
#   MercenaryClassDefinition (141): the actor, the quest that brings him, his skill kit, his rapport (snoReputation), the two
#       weapons he may hold, the power he always has (unk_7135d14, the "Iconic Skill"), the actor that comes as a
#       reinforcement with the powers it comes and goes by, and for each weapon three powers with the time it stays;
#   GenericSkillTreeDefinition (170): that the tree is his and not the hero's, and what taking a point back costs (nothing);
#   ReputationDefinition (105): the points of each rank and what it gives: eRewardType 5 is a point for his tree;
#   MercenaryLevelScaling (1522012): his life, damage and how much less he suffers, by his level;
#   LevelScaling (206158): flMercXPScalar, flMercXPKillScalar_* and flMercDamageCoefficient, by the hero's level;
#   Power_<name> "desc" (42): what his skills and talents do (mercenary_words.gd), read in English as power_lines.gd does.
# HYPOTHESIS: his level is his rank (both end at 10, MercenaryUI "{s1} | Rank {s2}").
extends RefCounted

const Barter = preload("res://viewer/mercenary_barter.gd")
const AttributeTable = preload("res://viewer/attribute_table.gd")
const GameText = preload("res://viewer/game_text.gd")
const ClipAnim = preload("res://viewer/clip_anim.gd")
const Words = preload("res://viewer/mercenary_words.gd")
const SkillsScript = preload("res://viewer/skills.gd")

const REVISION := 2
const LANGUAGE := "enus"
const GLOBALS := 21
const TEXTS := 42
const OWN_SCALING := 1522012
const SCALING := 206158
const WORDS := 1620001            # MercenaryUI
const REWARD_CURRENCY := 0        # ReputationDefinition eRewardType
const REWARD_POINT := 5
const PASSIVE := 2                # SkillTreeRewards.eType: a talent

static var _lock := Mutex.new()


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


static func _rec(storage, id: int) -> Dictionary:
	var r = JSON.parse_string(storage.record_json(id)) if id > 0 else null
	return r if r is Dictionary else {}


# ---- the texts -----------------------------------------------------------------------------------------------------------

static func _file(storage) -> String:
	return "%s/mercenaries_r%d.json" % [AttributeTable.folder(storage), REVISION]


## The file of the English words, made when it is not there yet. On the thread that opens the game (power_lines.gd path).
static func path(storage, language: String) -> String:
	_lock.lock()
	var file := _file(storage)
	if not FileAccess.file_exists(file):
		var t0 := Time.get_ticks_msec()
		storage.set_locale(LANGUAGE)
		var made := _texts(storage)
		storage.set_locale(language)
		if made.is_empty() or not AttributeTable._write(file, JSON.stringify(made)):
			print("mercenaries: their skills' words are NOT read: no English texts, or no file can be made")
			file = ""
		else:
			print("mercenaries: the words of %d powers, read in %d ms: %s" % [made.size(), Time.get_ticks_msec() - t0, file])
	_lock.unlock()
	return file


## power -> {"name", "desc"} in English; {} while there is no file.
static func words(storage) -> Dictionary:
	var file := _file(storage)
	var got = JSON.parse_string(FileAccess.get_file_as_string(file)) if FileAccess.file_exists(file) else null
	var out := {}
	for k in got if got is Dictionary else {}:
		out[int(k)] = got[k]      # (0: the skill tags' names -> their hashes)
	return out


static func _texts(storage) -> Dictionary:
	var out := {}
	var lists := {}
	for e in storage.toc_entries(TEXTS):
		lists[String(e.name).to_lower()] = int(e.id)
	for c in classes_of(storage, globals(storage)):
		for p in powers_of(storage, c):
			var t: Dictionary = storage.texts(int(lists.get("power_" + String(storage.sno_info(p).get("name", "")).to_lower(), 0)))
			if t.has("desc") and not out.has(p):
				out[p] = {"name": String(t.get("name", "")), "desc": String(t.desc)}
	var tags := {}
	var said: Dictionary = storage.texts(int(lists.get("skilltags", 0)))
	for label in said:
		if String(label).ends_with("_TagName"):
			(tags.get_or_add(String(said[label]).to_lower(), []) as Array).append(GameText.token_hash(String(label).trim_suffix("_TagName")))
	if not out.is_empty():
		out[0] = tags
	return out


# ---- the records ---------------------------------------------------------------------------------------------------------

static func globals(storage) -> Dictionary:
	for e in storage.toc_entries(GLOBALS):
		for c in _rec(storage, int(e.id)).get("ptContent", []):
			if c is Dictionary and String(c.get("__type", "")) == "GlobalMercenaryData":
				return c
	return {}


## The classes' records in their order, each with "__sno".
static func classes_of(storage, of: Dictionary) -> Array:
	var out := []
	for e in of.get("arMercenaryClassData", []):
		var id := _sno(e.get("snoMercenaryClass")) if e is Dictionary else -1
		var r := _rec(storage, id)
		r["__sno"] = id
		out.append(r)
	return out


## All the powers of a class: of his kit, his own and those of a reinforcement.
static func powers_of(storage, c: Dictionary) -> Array:
	var out := {}
	for n in SkillsScript.read_tree(storage, _sno(c.get("snoSkillKit"))).get("nodes", []):
		if int(n.reward.get("power", -1)) > 0:
			out[int(n.reward.power)] = true
	for p in [c.get("unk_7135d14")] + c.get("arGlobalPassivePowers", []):
		if _sno(p) > 0:
			out[_sno(p)] = true
	for k in ["arWeapon1Powers", "arWeapon2Powers"]:
		for p in c.get(k, []):
			if _sno(p.get("snoPower")) > 0:
				out[_sno(p.snoPower)] = true
	return out.keys()


static func _name_of(storage, actor: int) -> String:      # the list Actor_<name> of the actor has his "Name"
	var list := "Actor_" + String(storage.sno_info(actor).get("name", ""))
	for e in storage.toc_entries(TEXTS):
		if String(e.name) == list:
			return String(storage.text(int(e.id), "Name"))
	return ""


static func _weapon(c: Dictionary, n: int) -> Dictionary:
	var held: Dictionary = c.get("snoWeapon%d" % n, {})
	var powers := []
	for p in c.get("arWeapon%dPowers" % n, []):
		powers.append({"power": _sno(p.get("snoPower")), "seconds": float(p.get("flPowerDuration", 0.0))})
	return {"main": _sno(held.get("snoWeaponMain")), "off": _sno(held.get("snoWeaponOffhand")), "intro": _sno(c.get("snoReinforcementWeapon%dIntroPower" % n)),
		"outro": _sno(c.get("snoReinforcementWeapon%dOutroPower" % n)), "powers": powers}


# The power a core skill's formulas name that is no part of his kit: his basic attack with it (PowerTag.<name>."Script Formula n").
static func _basic_of(p: Dictionary, kit: Dictionary, by_name: Dictionary) -> int:
	for f in p.get("ptScriptFormulas", []):
		for m in RegEx.create_from_string("PowerTag\\.(\\w+)\\.").search_all(String((f.get("tFormula", {}) as Dictionary).get("formula", ""))):
			var id := int(by_name.get(m.get_string(1).to_lower(), -1))
			if id > 0 and not kit.has(id):
				return id
	return -1


static func _table(storage, id: int) -> Array:
	var d = _rec(storage, id).get("ptData")
	return d[0].get("tEntries", []) if d is Array and not d.is_empty() and d[0] is Dictionary else []


## Everything but what the skills do: {"most" (the last level), "feature" (condition), "opportunities": [{"title", "text"}], "own": level ->
## {life, damage, less}, "hero": level -> {xp, normal, elite, boss, damage}, "classes": [{"index", "sno", "actor", "helper", "quest",
## "feature", "iconic", "always": [powers], "tree" (skills.gd read_tree), "free" (taking a point back costs nothing), "reputation", "record"
## (the reputation's), "person" (who stands in the Den), "weapons": [2], "shown" (the weapon held before a skill is chosen: 0 or 1)}]}.
## Reads records: on the worker. {} without the globals.
static func read(storage) -> Dictionary:
	var g := globals(storage)
	if g.is_empty():
		return {}
	var out := {"most": int(g.get("dwMercenaryMaxLevel", 0)), "feature": _sno(g.get("snoMercFeatureUnlockedCondition")), "opportunities": [], "own": {}, "hero": {}, "classes": []}
	var said: Dictionary = storage.texts(WORDS)
	for o in g.get("arMercOpportunityStringsForTooltips", []):
		out.opportunities.append({"label": String(o.get("szTitle", "")), "title": String(said.get(String(o.get("szTitle", "")), "")), "text": String(said.get(String(o.get("szDescription", "")), ""))})
	for e in _table(storage, OWN_SCALING):
		out.own[int(e.nLevel)] = {"life": float(e.flHPScalar), "damage": float(e.flDamageScalar), "less": float(e.flDamageReduction)}
	for e in _table(storage, SCALING):
		out.hero[int(e.nLevel)] = {"xp": float(e.flMercXPScalar), "normal": float(e.flMercXPKillScalar_Normal), "elite": float(e.flMercXPKillScalar_Elite),
			"boss": float(e.flMercXPKillScalar_Boss), "damage": float(e.flMercDamageCoefficient)}
	var i := 0
	for c in classes_of(storage, g):
		var tree: Dictionary = _rec(storage, _sno(c.get("snoGenericSkillTree"))).get("tGenericSkillTree", {})
		var one := {"index": i, "sno": int(c.__sno), "actor": _sno(c.get("snoActor")), "helper": _sno(c.get("snoReinforcementActor")), "quest": _sno(c.get("snoUnlockQuest")),
			"iconic": _sno(c.get("unk_7135d14")), "always": (c.get("arGlobalPassivePowers", []) as Array).map(func(p): return _sno(p)), "person": _sno(c.get("snoCrafterActor")),
			"tree": SkillsScript.read_tree(storage, _sno(c.get("snoSkillKit"))), "generic_tree": _sno(c.get("snoGenericSkillTree")),
			"free": int(tree.get("eRefundCostCurrencyType", -1)) < 0 or int(tree.get("nRefundCostBaseAmount", 0)) <= 0,
			"reputation": _sno(c.get("snoReputation")), "record": _rec(storage, _sno(c.get("snoReputation"))), "weapons": [_weapon(c, 1), _weapon(c, 2)], "shown": 0}
		var first: Dictionary = c.get("unk_826d3de", {})
		for w in 2:
			if _sno(first.get("snoWeaponMain")) > 0 and int(one.weapons[w].main) == _sno(first.get("snoWeaponMain")):
				one.shown = w
				break
		one["upgrades"] = Barter.read(storage, one.record)
		one["portrait"] = int((c.get("hPortrait", {}) as Dictionary).get("hImageHandle", 0)) if c.get("hPortrait") is Dictionary else int(c.get("hPortrait", 0))
		one["name"] = GameText.plain(_name_of(storage, int(one.actor)))
		if one.name == "":
			one.name = String(storage.sno_info(int(c.__sno)).get("name", ""))
		out.classes.append(one)
		i += 1
	return out


## The points for his tree his ranks have given: the rewards of type 5 that name that tree, up to `level`.
static func points(one: Dictionary, level: int) -> int:
	var n := 0
	for l in (one.record.get("arReputationLevelList", []) as Array).slice(0, maxi(0, level)):
		for r in l.get("arRewards", []):
			if int(r.get("eRewardType", -1)) == REWARD_POINT and _sno(r.get("snoGenericSkillTree")) == int(one.generic_tree):
				n += int(r.get("dwAmount", 0))
	return n


## The money of one rank: {currency: amount}.
static func money(one: Dictionary, level: int) -> Dictionary:
	var out := {}
	var levels: Array = one.record.get("arReputationLevelList", [])
	for r in levels[level - 1].get("arRewards", []) if level >= 1 and level <= levels.size() else []:
		if int(r.get("eRewardType", -1)) == REWARD_CURRENCY and int(r.get("eCurrencyType", -1)) >= 0:
			out[int(r.eCurrencyType)] = int(out.get(int(r.eCurrencyType), 0)) + int(r.get("dwAmount", 0))
	return out


const REWARD_ITEM := 3

## What comes again and again after the last rank (ReputationDefinition.tRepeatableReward): {"from": the last rank's points, "every", "money": {currency: amount}}.
static func repeats(one: Dictionary) -> Dictionary:
	var levels: Array = one.record.get("arReputationLevelList", [])
	var r = one.record.get("tRepeatableReward")
	var out := {"from": int(levels[-1].get("dwReputationRequired", 0)) if not levels.is_empty() else 0, "every": 0, "money": {}}
	if r is Dictionary and r.get("tReward") is Dictionary:
		out.every = int(r.get("dwReputationRequired", 0))
		if int(r.tReward.get("eRewardType", -1)) == REWARD_CURRENCY:
			out.money[int(r.tReward.get("eCurrencyType", 0))] = int(r.tReward.get("dwAmount", 0))
	return out


## The things the ranks up to `level` give (the caches: eRewardType 3, snoUIItem): [[rank, item SNO], ...].
static func things(one: Dictionary, level: int) -> Array:
	var out := []
	var levels: Array = one.record.get("arReputationLevelList", [])
	for l in mini(level, levels.size()):
		for r in levels[l].get("arRewards", []):
			if int(r.get("eRewardType", -1)) == REWARD_ITEM and _sno(r.get("snoUIItem")) > 0:
				out.append([l + 1, _sno(r.get("snoUIItem"))])
	return out


const POWERS := 29

## What the powers of the classes do (mercenary_words.gd), put into the classes of read(): "skills": power -> {name, weapon (0, 1), core, seconds (a
## reinforcement stays), does}; "basics": core skill -> {power, name, does}; "talents": power -> {name, rules, left}; "own": his iconic skill's;
## "names": shown name -> power (a basic attack: its core skill's, negative); "tags": the skill tags' names -> hashes. Reads records.
static func understand(storage, stats, out: Dictionary) -> void:
	var said := words(storage)
	out["tags"] = said.get(0, {})
	var by_name := {}
	for e in storage.toc_entries(POWERS):
		by_name[String(e.name).to_lower()] = int(e.id)
	for c in out.classes:
		c.merge({"skills": {}, "basics": {}, "talents": {}, "own": {}, "names": {}}, true)
		var kit := {}
		for n in c.tree.get("nodes", []):
			if not (n.reward as Dictionary).is_empty():
				kit[int(n.reward.power)] = int(n.reward.type)
		for w in c.weapons.size():
			for e in c.weapons[w].powers:
				var power := int(e.power)
				if not said.has(power):
					continue
				var p = stats.power_record(power)
				var b := Words.basic(stats, p, said[power].desc)
				c.skills[power] = {"power": power, "name": said[power].name, "weapon": w, "core": not b.is_empty(), "seconds": float(e.seconds), "does": Words.skill(stats, p, said[power].desc, float(e.seconds))}
				c.names[said[power].name] = power
				if b.is_empty():
					continue
				var id := _basic_of(p, kit, by_name)
				c.names[b.name] = -power
				c.basics[power] = {"power": id, "name": b.name, "does": b}
				# (its bleeding: the basic attack's own record has it, the core skill's text shows a number of its own)
				var q = stats.power_record(id)
				for d in b.dots:
					for buff in q.get("arBuffs", []):
						var v = stats.formula_value(q, String(((buff.get("tDOT", {}) as Dictionary).get("tDamage", {}) as Dictionary).get("tHitpointScalar", {}).get("formula", "0")), 0, 1)
						if v != null and float(v) > 0.0:
							d.scalar = float(v)
							break
		var iconic := String((said.get(int(c.iconic), {}) as Dictionary).get("name", ""))
		for power in kit:
			if kit[power] == PASSIVE and said.has(power):
				c.talents[power] = {"name": said[power].name}
				c.talents[power].merge(Words.talent(stats, stats.power_record(power), said[power].desc, c.names, iconic))
		if said.has(int(c.iconic)):
			c.own = {"name": iconic}
			c.own.merge(Words.talent(stats, stats.power_record(int(c.iconic)), said[int(c.iconic)].desc, c.names, iconic, true))


## Of actor `actor` with the weapons of class `c`, what the blows `powers` need to be seen: {"clips": slot -> clip, "blows": power -> combat.gd's attack,
## "weapons": [what ambient.gd _in_hand takes]}. On the worker. `fight`: a combat.gd of its own. `model`: (appearance, look) -> [glb, its scene].
static func looks(storage, fight, actor: int, c: Dictionary, weapon: int, powers: Array, model := Callable()) -> Dictionary:
	var out := {"clips": {}, "blows": {}, "weapons": [], "gaits": fight.gaits(actor)}
	var all: Dictionary = storage.actor_animations(actor)
	var app := int(all.get("appearance", -1))
	var m: Dictionary = fight.monster(actor, true)
	for b in m.get("attacks", []) + m.get("casts", []):
		out.blows[int(b.power)] = (b as Dictionary).merged({"slot": "merc_%d" % int(b.power)}, true)
	for power in powers:
		var name := String(storage.sno_info(int(power)).get("name", ""))
		var anim := int((all.get("animations", {}) as Dictionary).get(name, -1))
		if anim <= 0:
			continue
		var t: Dictionary = fight.clip_timing(anim)
		if not out.blows.has(int(power)):
			out.blows[int(power)] = {"power": int(power), "name": name, "slot": "merc_%d" % int(power), "hit_at": t.hit_at, "recover": t.recover, "clip_length": t.length, "reach": 0.0, "shows": [], "missile": {}}
		var clip: Dictionary = storage.animation_clip(anim, app, 0)
		if not clip.is_empty():
			out.clips["merc_%d" % int(power)] = ClipAnim.compact(clip)
	if model.is_valid():
		var places: Array = storage.model_info(app).get("hardpoints", [])
		for g in fight.carried_of([int(c.weapons[weapon].main), int(c.weapons[weapon].off)]):
			for p in places:
				if int(p.hash) == int(g.hardpoint):
					var made: Array = model.call(int(g.app), int(g.look))
					out.weapons.append({"glb": made[0], "made": made[1], "place": p, "at": g.at})
					break
	return out
