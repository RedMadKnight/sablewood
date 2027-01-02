# What a class has of its own beside its skills (PlayerClassDefinition.t<Class>Data): which of its passive powers the hero has, by the
# record's levels and by what he chose, and the numbers a formula asks for by the class's own names. What those powers do is read out of
# their texts (way_lines.gd) and done in the fight (way_fight.gd); the druid's boons are read as legendary powers are (power_lines.gd).
#   tDruidData {dwUnlockLevel 15, tPassiveData.arPowers[] {snoPassivePower, tUnlockCondition .. {snoReputation, nValue 1 to 4}}}: the boons of the
#       four spirits, those of one spirit together;
#   tBarbData {dwUnlockLevel 5, dwTechniqueUnlockLevel 15, arWeaponExpertiseData[] {snoItemType, snoAdditionalItemType, snoPassivePower,
#       arRankRewards[] {nRequiredRank, snoPassivePower}}}: what he has with the kind of weapon he holds, and the one kind he has always (the technique);
#   tSorcererData.arEnchantSlotUnlocks[] (levels 15 and 30): the places for enchantments; PowerDefinition.snoEnchantmentPower: a skill's;
#   tNecroData.arNecroArmyUnitTypes[] {nUnlockLevel, arSpecializations[] {snoActor, tUnlockCondition, arUpgradeOptions[], tSacrifice}}: each
#       kind of servant, who it is, and one of its two upgrades or its sacrifice;
#   tPaladinData {dwUnlockLevel 15, arOathData[]}; tWarlockData {nUnlockLevel 15, nFragmentUnlockLevel 30, arSoulShards[] {.., arShardFragments[]}};
#   tSpiritbornData {arSpiritTypeInfo[] (levels 15 and 30), arSpiritInfo[].arTypeSpecificData[]}: a first and a second spirit.
# The boons are chosen on the druid's page (ui_boons.gd), the rest on the class's own (ui_ways.gd); both are kept by skills.gd: `picked`, `ways`.
# OURS, for it is earned on the server: a druid has offered nothing for his boons (class.boons_open); a barbarian's rank with each kind of weapon
#   goes up by one a level after the record's, to the last that gives something (10); the quests that open a shard, a golem, the slots are not asked.
# HYPOTHESIS: a necromancer who chose nothing has the first kind of each servant; of one spirit both parts may be chosen.
# The rogue's tRogueData gives the combo points (stats.gd second_of), which stand for a choice of the three.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")


static var picked := []      # the boons chosen: [power SNO]
static var ways := {}        # what else is chosen: a group's key (groups) -> [the options' ids]
static var hands := []       # the item types of the weapons he wears (prologue.gd)


## The boons of a class: {"level": from which on, "powers": [{power, spirit (the reputation's SNO), name (its name), step}]}; {} when it has none.
static func boons(record: Dictionary) -> Dictionary:
	var druid = record.get("tDruidData")
	if not (druid is Dictionary) or not (druid.get("tPassiveData") is Dictionary):
		return {}
	var out := {"level": int(druid.get("dwUnlockLevel", 0)), "powers": []}
	for b in druid.tPassiveData.get("arPowers", []):
		if b is Dictionary and _sno(b.get("snoPassivePower")) > 0:
			var of := _standing(b.get("tUnlockCondition"))
			if not of.is_empty():
				out.powers.append({"power": _sno(b.snoPassivePower), "spirit": _sno(of.snoReputation), "name": String(of.snoReputation.get("name", "")), "step": int(of.get("nValue", 0))})
	return out if not (out.powers as Array).is_empty() else {}


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


## What a hero of the class `record` chooses among: [{key, level (from which on), places: [the level of each], options: [{id, level, power (what
## it gives, -1: nothing of its own)}]}]. `enchants`: [[skill, its enchantment]] of the class (way_lines.gd). `chosen`: what the later groups hang on.
static func groups(record: Dictionary, enchants := [], chosen := ways) -> Array:
	var out := []
	var put := func(key: String, places: Array, options: Array) -> void:
		if not places.is_empty() and not options.is_empty():
			out.append({"key": key, "level": int(places.min()), "places": places, "options": options})
	var plain := func(ids: Array) -> Array: return ids.filter(func(i): return int(i) > 0).map(func(i): return {"id": int(i), "level": 0, "power": int(i)})
	var d = record.get("tSorcererData")
	if d is Dictionary:
		put.call("enchant", _list(d.get("arEnchantSlotUnlocks")).map(func(e): return _level_of(e.get("tUnlockCondition"))), plain.call(enchants.map(func(e): return e[1])))
	d = record.get("tBarbData")
	if d is Dictionary and not _list(d.get("arWeaponExpertiseData")).is_empty():
		put.call("technique", [int(d.get("dwTechniqueUnlockLevel", 0))], plain.call(_list(d.arWeaponExpertiseData).map(func(e): return _sno(e.get("snoPassivePower")))))
	d = record.get("tPaladinData")
	if d is Dictionary:
		put.call("oath", [int(d.get("dwUnlockLevel", 0))], plain.call(_list(d.get("arOathData")).map(func(e): return _sno(e.get("snoOathPassivePower")))))
	d = record.get("tWarlockData")
	if d is Dictionary:
		var shards := _list(d.get("arSoulShards"))
		put.call("shard", [int(d.get("nUnlockLevel", 0))], plain.call(shards.map(func(e): return _sno(e.get("snoPassivePower")))))
		for e in shards:
			if _sno(e.get("snoPassivePower")) in chosen.get("shard", []):
				put.call("fragment", [int(d.get("nFragmentUnlockLevel", 0))], plain.call(_list(e.get("arShardFragments")).map(func(f): return _sno(f.get("snoPassivePower")))))
	d = record.get("tNecroData")
	var units := _list(d.get("arNecroArmyUnitTypes")) if d is Dictionary else []
	for u in units.size():
		var kinds := _list(units[u].get("arSpecializations")).filter(func(k): return _sno(k.get("snoActor")) > 0)      # (every class's record has the lists, empty)
		var from := maxi(1, int(units[u].get("nUnlockLevel", 0)))
		put.call("army%d" % u, [from], kinds.map(func(k): return {"id": _sno(k.get("snoActor")), "level": _level_of(k.get("tUnlockCondition")), "power": -1}))
		if not kinds.is_empty():
			var who: Array = chosen.get("army%d" % u, [])
			var kind: Dictionary = kinds[0]
			for k in kinds:
				if _sno(k.get("snoActor")) in who:
					kind = k
			var ids := _list(kind.get("arUpgradeOptions")).map(func(o): return _sno(o.get("snoUpgradePower")))
			ids.append(_sno((kind.get("tSacrifice") as Dictionary).get("snoSacrificePower")) if kind.get("tSacrifice") is Dictionary else -1)
			put.call("path%d" % u, [from], plain.call(ids))
	d = record.get("tSpiritbornData")
	if d is Dictionary:
		var types := _list(d.get("arSpiritTypeInfo"))
		for t in types.size():
			put.call("spirit%d" % t, [int(types[t].get("nUnlockLevel", 0))], plain.call(_list(d.get("arSpiritInfo")).map(func(i):
				var of := _list(i.get("arTypeSpecificData"))
				return _sno(of[t].get("snoPassivePower")) if t < of.size() else -1)))
	return out


static func _list(v) -> Array:
	return v.filter(func(e): return e is Dictionary) if v is Array else []


# The level a condition asks for (nLevel), 0 when it asks none.
static func _level_of(when) -> int:
	for c in when.get("ptInlineCondition", []) if when is Dictionary and when.get("ptInlineCondition") is Array else []:
		if c is Dictionary and int(c.get("nLevel", 0)) > 0:
			return int(c.nLevel)
	return 0


## What of a group is chosen and open at `level`: [the options]. A necromancer's kind of servant is always one of them.
static func chosen_of(group: Dictionary, level: int) -> Array:
	var room: int = (group.places as Array).filter(func(l): return level >= int(l)).size()
	var open: Array = (group.options as Array).filter(func(o): return level >= int(o.level))
	var out := []
	for id in ways.get(group.key, []):
		out.append_array(open.filter(func(o): return int(o.id) == int(id)))
	if out.is_empty() and String(group.key).begins_with("army"):
		out = open
	return out.slice(0, mini(room, out.size()))


# The barbarian's kinds of weapon that count: [{data, rank, held, technique}].
static func _expertise(record: Dictionary, level: int, held: int) -> Array:
	var barb = record.get("tBarbData")
	if not (barb is Dictionary) or not Rules.flag("class.expertise", true) or level < int(barb.get("dwUnlockLevel", 0)):
		return []
	var out := []
	for e in _list(barb.get("arWeaponExpertiseData")):
		var last := 0
		for r in _list(e.get("arRankRewards")):
			last = maxi(last, int(r.get("nRequiredRank", 0)))
		var holds: bool = held > 0 and held in [_sno(e.get("snoItemType")), _sno(e.get("snoAdditionalItemType"))]
		var technique: bool = level >= int(barb.get("dwTechniqueUnlockLevel", 0)) and _sno(e.get("snoPassivePower")) in ways.get("technique", [])
		var rank := level - int(barb.dwUnlockLevel)
		out.append({"data": e, "rank": mini(rank, last) if last > 0 else rank, "held": holds, "technique": technique})
	return out


## The passive powers of the class `record` at the hero's `level` with a weapon of the ItemType `held` (0: none): [SNO].
static func powers(record: Dictionary, level: int, held: int, enchants := []) -> Array:
	var out := []
	var of := boons(record) if not picked.is_empty() and Rules.flag("class.boons_open", true) else {}
	if not of.is_empty() and level >= int(of.level):
		for b in of.powers:
			if int(b.power) in picked:
				out.append(int(b.power))
	for e in _expertise(record, level, held):
		if not (e.held or e.technique):
			continue
		if _sno(e.data.get("snoPassivePower")) > 0:
			out.append(_sno(e.data.snoPassivePower))
		for r in _list(e.data.get("arRankRewards")):
			if int(e.rank) >= int(r.get("nRequiredRank", 0)) and _sno(r.get("snoPassivePower")) > 0:
				out.append(_sno(r.snoPassivePower))
	if Rules.flag("class.ways", true):
		for g in groups(record, enchants):
			for o in chosen_of(g, level) if g.key != "technique" else []:
				if int(o.power) > 0:
					out.append(int(o.power))
	# what the demon of the chosen shard gives by being called is said by its command (its text's "Passive:")
	var w = record.get("tWarlockData")
	for s in _list(w.get("arSoulShards")) if w is Dictionary else []:
		if _sno(s.get("snoPassivePower")) in out and _sno(s.get("snoCommandPower")) > 0:
			out.append(_sno(s.snoCommandPower))
	return out


## The numbers the records' formulas ask for by the class's own names, as written there: {name: number}; `name_of`: an SNO -> its record's name.
## Weapon_Expertise_Level#<item type>; GetItemTypeCountForPower(<type>), TechniqueSlotIsItemType(<type>); NecroArmy_Spec_For_Pet_Type#<unit>, the place of
## its kind in the list; NecroPetPassiveIsActive(<power>); Warlock_Shard_Type and Warlock_Fragment_Index, the same, -1 for none.
static func numbers(record: Dictionary, level: int, held: int, name_of: Callable) -> Dictionary:
	var out := {}
	for e in _expertise(record, level, held):
		var type: String = name_of.call(_sno(e.data.get("snoItemType")))
		out["Weapon_Expertise_Level#" + type] = e.rank
		var also := _sno(e.data.get("snoAdditionalItemType"))
		out["GetItemTypeCountForPower(%s)" % type] = clampi(hands.filter(func(t): return int(t) in [_sno(e.data.get("snoItemType")), also]).size(), 1, 2) if e.held else 0
		out["TechniqueSlotIsItemType(%s)" % type] = 1 if e.technique else 0
	if not Rules.flag("class.ways", true):
		return out
	for g in groups(record):
		var key := String(g.key)
		if not (key in ["shard", "fragment"] or key.begins_with("army") or key.begins_with("path")):
			continue
		var at := -1
		for o in chosen_of(g, level):
			at = (g.options as Array).find(o)
			if key.begins_with("path"):
				out["NecroPetPassiveIsActive(%s)" % name_of.call(int(o.id))] = 1
		if key.begins_with("army"):
			out["NecroArmy_Spec_For_Pet_Type#" + key.trim_prefix("army")] = maxi(0, at)
		elif key == "shard":
			out["Warlock_Shard_Type"] = at
			out["Warlock_Fragment_Index"] = out.get("Warlock_Fragment_Index", -1)
		elif key == "fragment":
			out["Warlock_Fragment_Index"] = at
	return out


## Who a necromancer's skill raises: the skill -> the actor of the kind chosen.
static func servants(record: Dictionary, level: int) -> Dictionary:
	var out := {}
	var d = record.get("tNecroData")
	var units := _list(d.get("arNecroArmyUnitTypes")) if d is Dictionary and Rules.flag("class.ways", true) else []
	for g in groups(record) if not units.is_empty() else []:
		if String(g.key).begins_with("army"):
			var of := chosen_of(g, level)
			if not of.is_empty():
				out[_sno(units[int(String(g.key).trim_prefix("army"))].get("snoSkillBarPower"))] = int(of[0].id)
	return out


## For a power of `record`: whose it is, as its lines are counted (way_lines.gd worn): {unit: a servant's number} for a necromancer's, {reward:
## true} for a tenth rank's, {main: true} for an expertise, {type: the name's SNO} beside both.
static func whose(record: Dictionary, power: int) -> Dictionary:
	var barb = record.get("tBarbData")
	for e in _list(barb.get("arWeaponExpertiseData")) if barb is Dictionary else []:
		if _sno(e.get("snoPassivePower")) == power:
			return {"main": true, "type": _sno(e.get("snoItemType"))}
		if _list(e.get("arRankRewards")).any(func(r): return _sno(r.get("snoPassivePower")) == power):
			return {"reward": true, "type": _sno(e.get("snoItemType"))}
	var d = record.get("tNecroData")
	var units := _list(d.get("arNecroArmyUnitTypes")) if d is Dictionary else []
	for u in units.size():
		for k in _list(units[u].get("arSpecializations")):
			if _list(k.get("arUpgradeOptions")).any(func(o): return _sno(o.get("snoUpgradePower")) == power) or (k.get("tSacrifice") is Dictionary and _sno(k.tSacrifice.get("snoSacrificePower")) == power):
				return {"unit": u}
	return {}


## Every power a class's ways can give, whatever is chosen, for the reader of their texts: [SNO].
static func all_powers(record: Dictionary, enchants := []) -> Array:
	var out := []
	var barb = record.get("tBarbData")
	for e in _list(barb.get("arWeaponExpertiseData")) if barb is Dictionary else []:
		out.append(_sno(e.get("snoPassivePower")))
		for r in _list(e.get("arRankRewards")):
			out.append(_sno(r.get("snoPassivePower")))
	for g in groups(record, enchants, {}):
		if not g.key in ["technique"] and not String(g.key).begins_with("army") and not String(g.key).begins_with("path"):
			out.append_array((g.options as Array).map(func(o): return int(o.power)))
	var w = record.get("tWarlockData")
	for s in _list(w.get("arSoulShards")) if w is Dictionary else []:
		out.append(_sno(s.get("snoCommandPower")))
		out.append_array(_list(s.get("arShardFragments")).map(func(f): return _sno(f.get("snoPassivePower"))))
	var d = record.get("tNecroData")
	for u in _list(d.get("arNecroArmyUnitTypes")) if d is Dictionary else []:
		for k in _list(u.get("arSpecializations")):
			out.append_array(_list(k.get("arUpgradeOptions")).map(func(o): return _sno(o.get("snoUpgradePower"))))
			if k.get("tSacrifice") is Dictionary:
				out.append(_sno(k.tSacrifice.get("snoSacrificePower")))
	return out.filter(func(i): return int(i) > 0)


# The standing a boon asks of its spirit: {snoReputation, nValue}, {} when it asks none.
static func _standing(when) -> Dictionary:
	for c in when.get("ptInlineCondition", []) if when is Dictionary and when.get("ptInlineCondition") is Array else []:
		if c is Dictionary and c.get("tPair") is Dictionary and c.tPair.get("snoReputation") is Dictionary:
			return c.tPair
	return {}
