# The rows of the hero's statistics window: what each shows, reckoned with the numbers the fight here uses.
# No drawing: ui_hero_numbers.gd shows them. docs/11_ui.md "The hero's statistics".
#
# THE RECORD (GlobalUIData 53816 arHeroDetailsEntries: 7 groups, 306 rows, in the order they are shown):
#   arEntries[] {dwID, fIsShownForClass[8] (by ePlayerClass), bHideWhenZero, bQuantityBreakup (thousands apart),
#     eCurrency and bShowLimit (the purse's rows: GlobalData.arCurrencyCaps), arValues[]}
#   arValues[] {tFormula (the words of the attribute table's formulas, and functions of the game's program),
#     bUseThresholdValueColor, tThresholdFormula, rgbaThresholdColor}
#   the texts: string list 1001140 "<dwID>_name", "<dwID>_tooltip", {s1}.. in the order of arValues; the groups'
#     and the window's names: string list 4123 HeroDetails.
# HYPOTHESIS: the row's number is its first value; unk_d55170 is the count of decimals (0, 1, 2; 1 on what is a
#   percentage, 2 on a speed), unk_62967bd "a percentage" (1 on every share); the groups are named by the labels
#   CoreStats, Offensive, Defensive, Utility, PvP, Currencies, Resistances, in this order, by what they hold;
#   a row's value takes rgbaThresholdColor when it reaches the threshold.
# LEFT OUT: a row whose first value asks for nothing the fight here reads (COUNTED, MORE, _call), and a line of a
#   tooltip with such a number in it. An attribute the fight does not read counts as nothing beside one it reads.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const UiDialog = preload("res://viewer/ui_dialog.gd")
const HeroEffects = preload("res://viewer/hero_effects.gd")
const HeroResource = preload("res://viewer/hero_resource.gd")
const TEXTS := 1001140
const TITLES := 4123
const TOOLTIPS := 4280
const GROUPS := ["CoreStats", "Offensive", "Defensive", "Utility", "PvP", "Currencies", "Resistances"]
const PURSE := 5      # the group of the currencies
const RESOURCES := {0: "Mana", 1: "Fury", 3: "Energy", 4: "ComboPoints", 5: "Spirit", 6: "Essence", 7: "Vigor", 9: "Faith", 10: "Wrath", 11: "Dominance"}
# GlobalData.arCrowdControlEffects' places (states.gd) by the names the formulas use
const CONTROLS := {"Slow": 0, "Immobilize": 1, "Stun": 2, "Disabled": 7, "Chill": 9, "Frozen": 10, "Knockdown": 11}
const CORE := ["Strength", "Intelligence", "Willpower", "Dexterity"]
const GROUP_NEED := 116

# The attributes of these formulas that stats.gd, hero_resource.gd, combat.gd and their like read by name
# (checks/check_hero_numbers.gd looks each up in them). "Multiplicative_<name>" of a state's line is made there.
const COUNTED := ["Level", "Armor", "Armor_Bonus", "Armor_Percent", "Armor_Total", "Core_Stat_Armor_Bonus", "Resistance", "Resistance_All", "Resistance_Bonus",
	"Resistance_All_Bonus", "Resistance_Bonus_Percent", "Resistance_All_Bonus_Percent", "Resistance_All_Core_Stat_Bonus", "Resistance_Total",
	"Strength_Total", "Intelligence_Total", "Willpower_Total", "Dexterity_Total", "Core_Stat_Dodge_Chance_Bonus", "Hitpoints_Max",
	"Attack_Speed_Percent_Bonus", "Attack_Speed_Percent_Reduction", "Block_Chance", "Cannot_Dodge", "Dodge_Chance_Bonus", "Dodge_Chance_Bonus_Additive",
	"Dodge_Chance_Bonus_Melee", "Dodge_Chance_Bonus_Ranged", "Dodge_Chance_Reduction_Percent", "CC_Duration_Bonus_Percent", "CC_Duration_Reduction",
	"CC_Duration_Reduction_Per_Type", "Chill_Bonus_Percent", "Crit_Damage_Percent", "Multiplicative_Crit_Damage_Percent", "Crit_Damage_Percent_Bonus_To_Vulnerable",
	"Crit_Damage_Percent_Bonus_Vs_CC_Target_Any", "Crit_Damage_Percent_Per_Skill_Tag", "Multiplicative_Crit_Damage_Percent_Per_Skill_Tag",
	"Crit_Damage_Percent_Per_Weapon_Requirement", "Crit_Percent_Bonus_To_Low_Health", "Damage_Type_Crit_Damage_Percent_Bonus",
	"Non_Physical_Crit_Damage_Percent_Bonus", "DOT_DPS_Bonus_Percent", "DOT_DPS_Bonus_Percent_Per_Damage_Type", "Multiplicative_DOT_DPS_Bonus_Percent_Per_Damage_Type",
	"DOT_DPS_Reduction_Percent", "Main_Hand_Damage_Percent_Bonus", "Damage_Percent_All_From_Skills", "Multiplicative_Damage_Percent_All_From_Skills",
	"Damage_Type_Percent_Bonus", "Multiplicative_Damage_Type_Percent_Bonus", "NonPhysical_Damage_Percent_Bonus", "Power_Damage_Percent_Bonus",
	"Multiplicative_Power_Damage_Percent_Bonus", "Damage_Percent_Bonus_Per_Skill_Tag", "Multiplicative_Damage_Percent_Bonus_Per_Skill_Tag",
	"Damage_Percent_Bonus_Per_Weapon_Requirement", "Damage_Percent_Bonus_Vs_Elites", "Multiplicative_Damage_Percent_Bonus_Vs_Elites",
	"Damage_Bonus_To_Near", "Multiplicative_Damage_Bonus_To_Near", "Damage_Bonus_To_Far", "Multiplicative_Damage_Bonus_To_Far",
	"Damage_Bonus_To_Low_Health", "Multiplicative_Damage_Bonus_To_Low_Health", "Damage_Bonus_To_High_Health", "Multiplicative_Damage_Bonus_To_High_Health",
	"Damage_Bonus_At_High_Health", "Multiplicative_Damage_Bonus_At_High_Health", "Damage_Percent_Bonus_Vs_CC_All", "Multiplicative_Damage_Percent_Bonus_Vs_CC_All",
	"Damage_Percent_Bonus_Vs_CC_Target", "Multiplicative_Damage_Percent_Bonus_Vs_CC_Target", "Damage_Percent_Bonus_Against_Dot_Type",
	"Vulnerable_Health_Damage_Bonus", "Multiplicative_Vulnerable_Health_Damage_Bonus", "Damage_Reduction", "Damage_Reduction_From_Near", "Damage_Reduction_From_Far",
	"Damage_Increase_From_Near", "Damage_Increase_From_Far", "Damage_Percent_Reduction_From_Elites", "Damage_Reduction_At_High_Health", "Damage_Reduction_At_Low_Health",
	"Damage_Percent_Reduction_From_CCed_Target", "Damage_Percent_Reduction_From_Dotted_Enemy", "Damage_Percent_Reduction_From_Vulnerable_Target",
	"Power_Cooldown_Reduction_Percent_All", "Skill_Tag_Cooldown_Reduction_Percent", "Resource_Regen_Total", "Resource_Regen_Bonus_Percent",
	"Resource_Regen_All_Primary_Bonus_Percent", "Resource_Gain_Bonus_Percent", "Resource_Gain_Bonus_Percent_All_Primary",
	"Resource_Gain_And_Regen_Bonus_Percent", "Resource_Gain_And_Regen_Bonus_Percent_All_Primary", "Resource_On_Kill",
	# hero_effects.gd
	"Thorns_Flat_Total", "Thorns_Percent_Bonus_While_Fortified", "Bonus_Healing_Received_Percent", "Core_Stat_Bonus_Healing_Received_Percent", "Potion_Bonus_Heal_Percent",
	"Proc_Flat_Hitpoints_On_Hit", "Flat_Hitpoints_On_Hit_Unscaled_By_Player_Health", "Hitpoints_On_Kill_Total",
	"No_Damage_Taken_Flat_Hitpoints_Regen_Per_Second_Unscaled_By_Player_Health", "Movement_Bonus_On_Elite_Kill", "Movement_Bonus_On_Elite_Kill_Duration",
	"Combat_Effect_Chance_Bonus", "Combat_Effect_Chance_Bonus_Barrier_Active", "Proc_Resource_On_Hit_Percent_All_Primary", "On_Hit_Vulnerable_Proc_Chance",
	"On_Hit_CC_Proc_Chance", "On_Crit_CC_Proc_Chance", "On_Hit_Execute_Low_Health_Non_Elite_Chance", "Pet_Damage_Bonus_Percent", "Pet_Attack_Speed_Bonus_Percent",
	"NecroArmy_Damage_Bonus_With_Active_Pet_Type", "NecroArmy_Armor_Percent_Bonus_With_Active_Pet_Type", "Pet_Health_Bonus_Percent", "Pet_Armor_Bonus_Percent",
	"Pet_Damage_Reduction_Percent", "NecroArmy_Pet_Type_Health_Bonus_Pct", "NecroArmy_Pet_Type_Armor_Bonus_Pct", "NecroArmy_Pet_Type_Inherit_Thorns_Bonus_Pct",
	"NecroArmy_All_Pet_Types_Inherit_Thorns_Bonus_Pct",
	# hero_states.gd
	"Werebear_Armor_Percent", "Werewolf_Armor_Percent", "Damage_Percent_Bonus_While_Shapeshifted", "Damage_Percent_Bonus_Per_Shapeshift_Form",
	"Multiplicative_Damage_Percent_Bonus_Per_Shapeshift_Form", "Damage_Percent_Bonus_While_Affected_By_Power", "Damage_Percent_Bonus_To_Targets_Affected_By_Skill_Tag",
	"Damage_Percent_Reduction_From_Targets_With_Skill_Tag", "Attack_Speed_Bonus_On_Dodge", "Attack_Speed_Bonus_On_Dodge_Duration", "Damage_Bonus_Percent_On_Dodge",
	"Damage_Bonus_Percent_On_Dodge_Duration",
	# skill_zones.gd, stats.gd
	"Trap_Arm_Time_Reduction_Seconds", "Power_Duration_Bonus_Pct"]
# What the fight reckons by another way than by the attribute's name: _more.
const MORE := ["Strength_Core", "Intelligence_Core", "Willpower_Core", "Dexterity_Core", "Hitpoints_Max_Total", "Block_Damage_Percent_Total",
	"Effective_Weapon_Damage_Min", "Effective_Weapon_Damage_Delta", "Weapon_Speed_Percent_Bonus", "Movement_Scalar_Total", "Movement_Scalar_Subtotal", "Movement_Scalar_Cap", "Hitpoints_Cur",
	"Potion_Max_Doses_Total", "Potion_Max_Doses_Base", "Potion_Max_Doses_Bonus", "Thorns_Flat"]
# Which weapons the functions of a class with an arsenal ask for (inventory.gd BODY_SLOTS). HYPOTHESIS: the pair's numbers are added, by the
# text of the row of a plain weapon ("for a one-handed weapon the sum of its basic attacks").
const ARSENAL := {"2HRangedWeapon": ["two_hand_ranged"], "2HBludgeonWeapon": ["two_hand_blunt"], "2HSlashingWeapon": ["two_hand_slash"],
	"DualWieldWeapon": ["one_hand_main", "one_hand_off"]}
const ANY := {"damage_type": -1}      # a blow of no kind and no tags: what stands for every blow

var inventory            # inventory.gd: what is worn, the purse; its `fight` is stats.gd of the fight
var storage
var stats
var _tags := {}          # a name -> its number, by the kind of parameter
var _class := {}


func _init(p_storage, p_inventory) -> void:
	storage = p_storage
	inventory = p_inventory
	stats = inventory.fight


static func entries(st) -> Array:
	return UiDialog.ui_globals(st).get("arHeroDetailsEntries", [])


## The groups in the record's order: [{title, rows: [{id, name, value, color (null: the template's), tip}]}], those without a row left out.
## `whole`: a row hidden at nothing (bHideWhenZero) is given too.
func groups(whole := false) -> Array:
	stats = inventory.fight
	var out := []
	var all := entries(storage)
	for i in all.size():
		var rows := []
		for e in all[i].get("arEntries", []):
			var r := row(e, i, whole)
			if not r.is_empty():
				rows.append(r)
		if not rows.is_empty():
			out.append({"title": String(storage.text(TITLES, GROUPS[i])) if i < GROUPS.size() else "", "rows": rows})
	return out


func row(e: Dictionary, group: int, whole := false) -> Dictionary:
	var classes: Array = e.get("fIsShownForClass", [])
	var at := int(inventory.items.class_index(inventory.class_sno))
	if at >= 0 and at < classes.size() and int(classes[at]) == 0:
		return {}
	var id := _id(e)
	var name := String(storage.text(TEXTS, "%d_name" % id))
	if name == "":
		return {}
	var said := []
	var color = null
	var first := 0.0
	if group == PURSE:
		var has := int(inventory.currencies.get(int(e.get("eCurrency", -1)), 0))
		var most := int(inventory.currency_cap(int(e.get("eCurrency", -1))))
		first = has
		said.append(written(has, 0, false, bool(e.get("bQuantityBreakup", 0))) + ("/" + written(most, 0, false, bool(e.get("bQuantityBreakup", 0))) if int(e.get("bShowLimit", 0)) != 0 and most > 0 else ""))
	else:
		var values: Array = e.get("arValues", [])
		for i in values.size():
			var v = value(String(values[i].get("tFormula", {}).get("formula", "")))
			if i == 0 and (v == null or String(values[i].get("tFormula", {}).get("formula", "")).is_valid_float()):
				return {}
			said.append(null if v == null else written(float(v), int(values[i].get("unk_d55170", 0)), int(values[i].get("unk_62967bd", 0)) != 0, bool(e.get("bQuantityBreakup", 0))))
			if i == 0:
				first = float(v)
				color = _threshold(values[i], first)
		if said.is_empty():
			return {}
	if not whole and int(e.get("bHideWhenZero", 0)) != 0 and absf(first) < 1e-6:
		return {}
	return {"id": id, "name": _filled(name, []), "value": said[0], "number": first, "color": color,
		"tip": _filled(String(storage.text(TEXTS, "%d_tooltip" % id)), said)}


static func _id(e: Dictionary) -> int:
	return int(e.get("dwID", 0)) & 0xFFFFFFFF


# ---- a value's look -----------------------------------------------------------------------------

## OURS: a narrow gap between thousands; the decimal mark is the rule text.decimal_mark.
static func written(v: float, decimals: int, percent: bool, thousands := false) -> String:
	var t := String.num(v * (100.0 if percent else 1.0), decimals)
	if decimals > 0 and not t.contains("."):
		t += "."
	if decimals > 0:
		t = t.rpad(t.find(".") + 1 + decimals, "0")
	else:
		t = t.get_slice(".", 0)
	if t.trim_prefix("-").replace("0", "").replace(".", "") == "":
		t = t.trim_prefix("-")
	if thousands:
		var whole := t.get_slice(".", 0)
		var rest := t.substr(whole.length())
		var k := whole.length() - 3
		while k > (1 if whole.begins_with("-") else 0):
			whole = whole.insert(k, "\u00a0")
			k -= 3
		t = whole + rest
	return t.replace(".", Rules.text("text.decimal_mark", ",")) + ("%" if percent else "")


func _threshold(v: Dictionary, first: float):
	if int(v.get("bUseThresholdValueColor", 0)) == 0:
		return null
	var most = value(String(v.get("tThresholdFormula", {}).get("formula", "")))
	var c: Array = v.get("rgbaThresholdColor", []) if v.get("rgbaThresholdColor") is Array else []
	return Color8(int(c[0]), int(c[1]), int(c[2]), int(c[3])) if most != null and first >= float(most) and float(most) > 0.0 and c.size() == 4 else null


# A text with the values in: {s1} .., the resources' and the core numbers' own words. A line that asks for a number not reckoned goes.
func _filled(text: String, said: Array) -> String:
	for core in [["{STR_BENEFIT}", 0], ["{INT_BENEFIT}", 1], ["{WILL_BENEFIT}", 2], ["{DEX_BENEFIT}", 3]]:
		if text.contains(core[0]):
			text = text.replace(core[0], _benefit(core[1]))
	text = text.replace("{PRIMARY_RESOURCE}", _resource_name("tPrimaryResource")).replace("{SECONDARY_RESOURCE}", _resource_name("tSecondaryResource"))
	var lines := []
	for l in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
		var known := true
		for i in range(said.size(), 0, -1):
			if l.contains("{s%d}" % i):
				known = known and said[i - 1] != null
				l = l.replace("{s%d}" % i, str(said[i - 1]))
		if known:
			lines.append(l)
	return "\n".join(lines)


# What a core number does for the class: PlayerClassDefinition.arCoreStatBenefit, entry 1 its skills' damage (stats.gd damage_factor), told in
# the words of HeroDetails. The entries 2 and 3 (the critical chance, the gain of resources) have no number in the files, and the fight counts none.
func _benefit(core: int) -> String:
	if stats == null or stats.core_main != CORE[core]:
		return ""
	var per: float = stats.core_scalar * Rules.num("fight.core_damage_per_point", 0.001)
	var now: float = (1.0 + per * stats._number(CORE[core] + "_Total", inventory.level)) / (1.0 + per * float(stats.core.get(CORE[core], 0.0))) - 1.0
	return "\n" + String(storage.text(TITLES, "TipCoreStatBenefitMultiplicative")).replace("{s1}", written(now, 1, true)).replace("{s2}", String(storage.text(TITLES, "TipCoreStatSkillDamage")))


func _resource(field: String) -> int:
	if _class.is_empty():
		var r = JSON.parse_string(storage.record_json(inventory.class_sno))
		_class = r if r is Dictionary else {"none": true}
	var of = _class.get(field)
	return int(of.get("eType", -1)) if of is Dictionary else -1


func _resource_name(field: String) -> String:
	return String(storage.text(TOOLTIPS, "Resource_Type_" + String(RESOURCES.get(_resource(field), ""))))


# ---- a value ------------------------------------------------------------------------------------

## The number of one of the record's formulas; null when it asks for nothing the fight here reads.
static var _functions := RegEx.create_from_string("([A-Z][A-Za-z0-9]+)\\((\\d*)\\)")
func value(text: String):
	if stats == null or text == "":
		return null
	if text.is_valid_float():
		return float(text)
	# the program's functions first: each becomes its number, the formulas' engine knows none of them. TableHealthToFlat is the
	# life itself, as stats.gd has TableHealthFromFlat
	var seen := {"known": false, "text": text}
	text = text.replace("TableHealthToFlat", "TableHealthFromFlat")
	for m in _functions.search_all(text):
		var v = _call(m.get_string(1), int(m.get_string(2)) if m.get_string(2) != "" else -1)
		if v == null:
			return null
		seen.known = true
		text = text.replace(m.get_string(), "(%.9f)" % float(v))
	var toks: Array = stats._formula_tokens(text)
	if toks.is_empty():
		return null
	var st := {"t": toks, "i": 0, "p": {}, "depth": 0, "rank": 1, "bad": false, "attribute": func(n: String): return _attribute(n, seen)}
	var got = stats._f_ternary(st)
	return float(got) if got != null and not st.bad and int(st.i) == toks.size() and seen.known else null


func _call(name: String, arg: int):
	var level: int = inventory.level
	match name:
		"PlayerHealthMax": return stats.hero_life(level)
		"ComputeCritChance": return stats.crit_chance(ANY)
		"ComputeArmorDamageReduction": return stats.armor_share(level)
		"ComputeResistanceDamageReduction": return stats.resistance_share(level, arg)
		"GetToughness": return inventory.toughness_to(arg)
		"GetAverageToughness": return inventory.toughness()
		"IdealArmor": return float(stats._rows.get(level, {}).get("nPlayerIdealArmor", 0))
		"IdealResistance": return float(stats._rows.get(level, {}).get("nPlayerIdealResistance", 0))
		"UIPrimaryResourceMax", "UISecondaryResourceMax":
			var type := _resource("tPrimaryResource" if name.begins_with("UIP") else "tSecondaryResource")
			return HeroResource.most(stats, type, level) if type >= 0 else null
		"UIPrimaryResourceCostReductionPercent", "UISecondaryResourceCostReductionPercent":
			var type := _resource("tPrimaryResource" if name.begins_with("UIP") else "tSecondaryResource")
			const MUCH := 1e9      # a cost so great that what a line takes off it in points is nothing
			return 1.0 - HeroResource.cost(stats, {"costs": [{"type": type, "cost": MUCH}], "damage_type": -1}, type).cost / MUCH if type >= 0 else null
	if name.begins_with("ComputeArsenal"):
		var which := name.trim_prefix("ComputeArsenal").trim_suffix("MinAttack").trim_suffix("MaxAttack")
		var sum := Vector2.ZERO
		for slot in ARSENAL.get(which, []):
			sum += inventory.weapon_damage(slot)
		return (sum.x if name.ends_with("MinAttack") else sum.y) if ARSENAL.has(which) else null
	return null


func _attribute(asked: String, seen: Dictionary) -> float:
	var name := asked.get_slice("#", 0)
	if not (COUNTED.has(name) or MORE.has(name)):
		return 0.0
	seen.known = true
	var param := _param(name, asked.get_slice("#", 1)) if asked.contains("#") and not asked.ends_with("#NONE") else -1
	if asked.contains("#") and param < 0 and not asked.ends_with("#NONE"):
		return 0.0
	# the resource's gain and what comes by itself: the fight adds every line of it in one sum (hero_resource.gd), the formulas name them apart
	var text := String(seen.text)
	if text.contains("Resource_Regen_Total") and name != "Resource_Regen_Total":
		return 0.0
	if text.contains("Resource_Gain_Bonus_Percent#"):
		return HeroResource.gain(stats, {"gives": [{"type": param, "per": "", "v": 1.0}], "damage_type": -1}, param).use - 1.0 if name == "Resource_Gain_Bonus_Percent" else 0.0
	var v = _more(name) if MORE.has(name) else stats.attribute(name, inventory.level, param)
	return (float(v) if v != null else 0.0) if not TOLD.has(name) else _with_told(name, float(v) if v != null else 0.0)


# What the powers worn say of every blow (stats.gd told) goes into the same sums as these names' lines: [the sums' name, added or times].
const TOLD := {"Damage_Percent_All_From_Skills": ["damage", false], "Multiplicative_Damage_Percent_All_From_Skills": ["damage", true],
	"Crit_Damage_Percent": ["crit_damage", false], "Multiplicative_Crit_Damage_Percent": ["crit_damage", true], "Damage_Reduction": ["reduction", true]}
func _with_told(name: String, v: float) -> float:
	var t: Array = stats._told_gives(TOLD[name][0], ANY, {}, -1)
	if name == "Damage_Reduction":
		return 1.0 - (1.0 - v) * float(t[1])
	return (1.0 + v) * float(t[1]) - 1.0 if TOLD[name][1] else v + float(t[0])


func _more(name: String) -> float:
	match name:
		"Hitpoints_Max_Total": return stats.hero_life(inventory.level)
		"Block_Damage_Percent_Total": return stats.block_share(inventory.level)
		"Effective_Weapon_Damage_Min": return inventory.weapon_damage().x
		"Effective_Weapon_Damage_Delta": return inventory.weapon_damage().y - inventory.weapon_damage().x
		"Weapon_Speed_Percent_Bonus": return stats.held_speed - 1.0
		"Movement_Scalar_Total": return HeroEffects.pace(stats, stats._told_gives("move", {}, {}, 0))      # combat.gd hero.pace
		"Movement_Scalar_Subtotal": return HeroEffects.pace(stats, stats._told_gives("move", {}, {}, 0), 1.0, INF)
		"Movement_Scalar_Cap": return Rules.num("hero.speed_most", 2.0)
		"Hitpoints_Cur": return stats.hero_life(inventory.level)
		"Thorns_Flat": return HeroEffects.thorns_of(stats, inventory.level)      # (the rows add Thorns_Flat_Unscaled... to it: in this sum)
		"Potion_Max_Doses_Total": return float(inventory.potions_max)
		"Potion_Max_Doses_Base": return float(inventory.POTIONS_START)
		"Potion_Max_Doses_Bonus": return float(inventory.potions_max - inventory.POTIONS_START)
	return float(stats.core.get(name.trim_suffix("_Core"), 0.0))      # his own, without the things


# The number of a parameter written as a name, by the kind the attribute table gives the attribute; -1: not known.
func _param(name: String, said: String) -> int:
	if said.is_valid_int():
		return int(said)
	var kind := String(stats._attribute_row(name).get("param", ""))
	match kind:
		"Element": return stats.ELEMENT_NAMES.find(said)
		"Resource": return _place(RESOURCES, said)
		"CC Type": return int(CONTROLS.get(said, -1))
		"Skill Tag": return UiDialog.name_hash(said)
		"Item Requirement": return _named(GROUP_NEED, said)
		"Skill": return stats.power_named(said)
	return -1


static func _place(of: Dictionary, said: String) -> int:
	var k = of.find_key(said)
	return int(k) if k != null else -1


func _named(group: int, said: String) -> int:
	if not _tags.has(group):
		_tags[group] = {}
		for e in storage.toc_entries(group):
			_tags[group][String(e.name)] = int(e.id)
	return int(_tags[group].get(said, -1))
