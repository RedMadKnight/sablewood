# What a class has of its own beside its skills (PlayerClassDefinition.t<Class>Data): which of its passive powers the hero has, by the
# record's levels. Their numbers come out of their texts as those of legendary powers do (power_lines.gd), so only powers whose text it
# can read count: all 16 of the druid's boons and 4 of the barbarian's 7 tenth ranks.
#   tDruidData {dwUnlockLevel 15, tPassiveData.arPowers[] {snoPassivePower, tUnlockCondition .. {snoReputation, nValue 1 to 4}}}: the boons of the
#       four spirits, those of one spirit together;
#   tBarbData {dwUnlockLevel 5, arWeaponExpertiseData[] {snoItemType, snoAdditionalItemType, snoPassivePower, arRankRewards[] {nRequiredRank,
#       snoPassivePower}}}: what he has with the kind of weapon he holds.
# Which of the boons he has is chosen on the class's page (ui_boons.gd, kept by skills.gd): `picked`.
# OURS, for it is earned on the server: a druid has offered nothing for them (class.boons_open); a barbarian's rank with each kind of weapon goes up by one a level after the record's.
# NOT USED, their texts hold nothing that is read: the sorcerer's tSorcererData (enchantment slots at 15 and 30), tNecroData (the
#   units' kinds, upgrades and sacrifices), tSpiritbornData, tPaladinData.arOathData, tWarlockData.arSoulShards; the rogue's tRogueData gives the combo
#   points (stats.gd second_of), which stand for a choice of the three.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")


static var picked := []      # the boons chosen: [power SNO]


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


## The passive powers of the class `record` at the hero's `level` with a weapon of the ItemType `held` (0: none): [SNO].
static func powers(record: Dictionary, level: int, held: int) -> Array:
	var out := []
	var of := boons(record) if not picked.is_empty() and Rules.flag("class.boons_open", true) else {}
	if not of.is_empty() and level >= int(of.level):
		for b in of.powers:
			if int(b.power) in picked:
				out.append(int(b.power))
	var barb = record.get("tBarbData")
	if barb is Dictionary and held > 0 and Rules.flag("class.expertise", true) and level >= int(barb.get("dwUnlockLevel", 0)):
		var rank := level - int(barb.dwUnlockLevel)
		for e in barb.get("arWeaponExpertiseData", []):
			if not (e is Dictionary) or not (held in [_sno(e.get("snoItemType")), _sno(e.get("snoAdditionalItemType"))]):
				continue
			if _sno(e.get("snoPassivePower")) > 0:
				out.append(_sno(e.snoPassivePower))
			for r in e.get("arRankRewards", []):
				if r is Dictionary and rank >= int(r.get("nRequiredRank", 0)) and _sno(r.get("snoPassivePower")) > 0:
					out.append(_sno(r.snoPassivePower))
	return out


# The standing a boon asks of its spirit: {snoReputation, nValue}, {} when it asks none.
static func _standing(when) -> Dictionary:
	for c in when.get("ptInlineCondition", []) if when is Dictionary and when.get("ptInlineCondition") is Array else []:
		if c is Dictionary and c.get("tPair") is Dictionary and c.tPair.get("snoReputation") is Dictionary:
			return c.tPair
	return {}
