# Life of the hero and of the scene's actors, from the game's records.
#   globals (1360) ptContent[0].flHealthBase                  the base life (50)
#   LevelScaling (206158) rows by nLevel: flHPScalar           a player's life at that level
#                                         flMonsterHPScalar    a monster's
#   ActorDefinition.ptMonsterData[0].flHPScalarOverride        read but not applied: the prologue's
#                                                              warg and Vani both carry 4.75
#                                                              (HYPOTHESIS: a default, used only
#                                                              when something else asks for it)
#                                    .fIsNPC                   a person, not to be hurt
# Ours: how they go together (base x the level's scalar): the game's
# formula is in its code; rarity and difficulty are not counted yet; a
# monster's level taken as the hero's (HYPOTHESIS: the game reads it from MonsterLevelCurves by the player's);
# NPCs taking no harm.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const Paragon = preload("res://viewer/paragon.gd")
const GLOBALS := 1360
const LEVEL_SCALING := 206158
const EXPERIENCE := 1309   # the balance table "ExperienceTable"

var storage
var health_base := 0.0
var _rows := {}      # nLevel -> row
var _actors := {}    # actor SNO -> {npc, scalar, monster}


func _init(p_storage) -> void:
	storage = p_storage
	var g = JSON.parse_string(storage.record_json(GLOBALS))
	if g is Dictionary and g.get("ptContent") is Array and not (g.ptContent as Array).is_empty():
		health_base = float(g.ptContent[0].get("flHealthBase", 0.0))
		damage_variance = float(g.ptContent[0].get("flDefaultDamageVariance", 0.0))
		crit_damage = float(g.ptContent[0].get("flPlayerCritDamageScalar", 0.0))
		most_armor = float(g.ptContent[0].get("flMaxArmorReduction", 0.0))
		most_resistance = float(g.ptContent[0].get("flMaxResistanceReduction", 0.0))
	var t = JSON.parse_string(storage.record_json(LEVEL_SCALING))
	if t is Dictionary and t.get("ptData") is Array and not (t.ptData as Array).is_empty():
		for r in t.ptData[0].get("tEntries", []):
			_rows[int(r.get("nLevel", 0))] = r
	var x = JSON.parse_string(storage.record_json(EXPERIENCE))
	if x is Dictionary and x.get("ptData") is Array and not (x.ptData as Array).is_empty():
		for r in x.ptData[0].get("tEntries", []):
			_xp.append(int(r.get("nDeltaXP", 0)) if r is Dictionary else 0)
	paragon_xp = Paragon.read_experience(storage)
	print("stats: base life %s, %d levels" % [health_base, _rows.size()])


# Experience and levels, from
#   ExperienceTable (1309) ptData[0].tEntries[level - 1].nDeltaXP   what a hero of that level
#       needs for the next one (300 at level 1, 2250 at 2, 5000 at 3 ...); 0 on the row of the
#       last level (100), so the table itself says where levelling ends;
#   LevelScaling row flXPScalar: read, not applied (nDeltaXP / flXPScalar is a smooth curve,
#       353, 6353, 9353 ...; HYPOTHESIS: it scales what a level needs, not what a kill gives).
# Ours: what a kill gives. No experience stands on a monster's record, its family or the
# globals (only the rarities' scalars: flEliteMonsterXPScalar 6, flChampionMonsterXPScalar 3,
# flMinionMonsterXPScalar 2, not applied: the scene's monsters are all plain), and the award is
# the server's; so a plain monster of the hero's level gives the KILLS_FOR_LEVEL-th part of what
# that level needs. Quests name no experience either (their tFirstTimeReward.snoTrackedReward is
# empty in the prologue), so they give none here.
# ours (rules.gd fight.kills_for_level): kills of plain monsters that fill one level
var _xp: Array[int] = []        # by level - 1: nDeltaXP
func xp_to_next(level: int) -> int:
	return _xp[level - 1] if level >= 1 and level <= _xp.size() else 0


# The last level: the first whose row asks for nothing more, or the rule fight.level_cap when that
# comes first. HYPOTHESIS: 70. GlobalData holds an unnamed 70 beside the paragon points' number,
# and from row 70 on every level needs the same.
func level_cap() -> int:
	var last := maxi(1, _xp.size())
	for i in _xp.size():
		if _xp[i] <= 0:
			last = i + 1
			break
	return mini(last, Rules.whole("fight.level_cap", 70))


# From the last level on, experience counts towards paragon levels (paragon.gd earn).
var paragon_xp := PackedInt64Array()
func paragon_to_next(paragon_level: int) -> int:
	return Paragon.needed(paragon_level, paragon_xp)


func kill_xp(level: int) -> int:
	return int(ceil(float(xp_to_next(mini(level, level_cap()))) / Rules.num("fight.kills_for_level", 10.0)))


func player_life(level: int) -> float:
	return health_base * float(_rows.get(level, {}).get("flHPScalar", 1.0))


func _actor(actor: int) -> Dictionary:
	if not _actors.has(actor):
		var e := {"npc": false, "scalar": 1.0, "monster": false}
		var r = JSON.parse_string(storage.record_json(actor)) if actor > 0 else null
		if actor > 0 and not (r is Dictionary):
			return e   # not read this time (the loading thread held the storage): asked again later
		var md = r.get("ptMonsterData") if r is Dictionary else null
		if md is Array and not md.is_empty() and md[0] is Dictionary:
			e.monster = true
			e.npc = int(md[0].get("fIsNPC", 0)) != 0
			var s := float(md[0].get("flHPScalarOverride", 0.0))
			if s > 0.0:
				e.scalar = s
		_actors[actor] = e
	return _actors[actor]


# A scene actor's life at `level`: 0 for a person (no harm comes to him), -1 for a thing that is
# no monster (a barrel, a snow pile: it breaks at the first hit).
func actor_life(actor: int, level: int) -> float:
	var e := _actor(actor)
	if not e.monster:
		return -1.0
	if e.npc:
		return 0.0
	return health_base * float(_rows.get(level, {}).get("flMonsterHPScalar", 1.0))


# The damage a weapon hit is scaled from. Ours, until the hero's weapon is read from the items:
# the life of a monster of that level, so a basic attack's scalar (0.45 to 0.75 of the weapon's
# damage by class) fells one in two or three hits (OURS: the number of hits aimed at).
# Not in the client's records: which items a class starts with (PlayerClassDefinition names
# none; items.gd starting_items holds our stand-in rule). The weapon's own damage is an affix
# of its type by item power (items.gd: Weapon_Damage_Min, 1 at power 10), far too little to be
# the whole of it against a monster's 20 life at level 1: what else the game multiplies in
# (attributes, the level) is in its code, so the stand-in below stays until that is known.
# With fight.weapon_damage_from_item (rules.gd) and a weapon held, it is the weapon's own:
# the middle of items.gd weapon_hit (the type's damage affix x GlobalData.flHealthBase: that
# file's hypothesis), which the play scene keeps in `weapon_hit` (prologue.gd).
static var weapon_hit := Vector2.ZERO   # (least, most) of the weapon held; ZERO: none
func weapon_damage(level: int) -> float:
	if weapon_hit.y > 0.0 and Rules.flag("fight.weapon_damage_from_item", true):
		return (weapon_hit.x + weapon_hit.y) * 0.5
	return Rules.num("fight.weapon_damage_share", 1.0) * health_base * float(_rows.get(level, {}).get("flMonsterHPScalar", 1.0))   # the share: ours (rules.gd)


# What one hit of a power deals (combat.gd), from
#   the power's payload: tDamage.tHitpointScalar           the share of the weapon's damage
#                        eClassBaseDamageScalar            an index into the level's row below
#                        tDamageVariance                   its own spread, 0 on every basic attack
#   LevelScaling row:    flClassBaseDamageScalar[8]        1 for every index at every level read
#   globals (1360):      flDefaultDamageVariance (0.1)     the spread when the payload gives none
# Ours: how they go together (weapon x share x class scalar x (1 +- spread)): the formula is in
# the game's code; what the hero wears comes in by damage_factor (below); a critical blow is
# combat.gd's to draw (crit_chance, crit_factor); a monster's armour is not counted.
# `roll` in 0..1 picks the place in the spread (0.5: the middle).
var damage_variance := 0.0
func hit_damage(basic: Dictionary, level: int, roll := 0.5) -> float:
	var row: Dictionary = _rows.get(level, {})
	var cs: Array = row.get("flClassBaseDamageScalar", [])
	var i := int(basic.get("class_scalar", 0))
	var k := float(cs[i]) if i >= 0 and i < cs.size() else 1.0
	var v := float(basic.get("variance", 0.0))
	if v <= 0.0:
		v = damage_variance
	return float(basic.get("scalar", 1.0)) * weapon_damage(level) * k * (1.0 + v * (2.0 * clampf(roll, 0.0, 1.0) - 1.0)) * damage_factor(basic, level)


# ---- the hero's attributes: what the things he wears give in a fight ------------------------
# From the game:
#   the attribute table (attribute_table.gd: names, defaults and formulas). Worked out here as it
#       is written there: <core>_Total, Armor_Total, Resistance_Total#<element>, Default_HP_Max_Total;
#   the character window's own formulas (UI globals, arEntries[].arValues[].tFormula):
#       (1 + Damage_Percent_All_From_Skills) * (1 + Multiplicative_Damage_Percent_All_From_Skills) - 1
#       (1 + Damage_Type_Percent_Bonus#Fire + NonPhysical_Damage_Percent_Bonus) * (1 + Multiplicative_...#Fire) - 1
#       (1 + Crit_Damage_Percent) * (1 + Multiplicative_Crit_Damage_Percent) * (1 + 0.5) - 1
#       (Effective_Weapon_Damage_Min + ..._Delta / 2) * (1 + Main_Hand_Damage_Percent_Bonus)
#       1 - (1 - ComputeResistanceDamageReduction(element)) * (1 - ComputeArmorDamageReduction()),
#       for the physical element too: armour and resistance both stand against every hit;
#   globals (1360): flPlayerCritDamageScalar (that 0.5), flMaxArmorReduction, flMaxResistanceReduction;
#   LevelScaling row: flArmorDamageReductionScalar, nArmorDampingFactor and the two of resistance;
#   the class's arCoreStatBenefit[1]: the core number behind its damage and flContributionScalar.
# HYPOTHESIS:
#   - the share armour takes is scalar x armour / (armour + damping), resistance the same: with the
#     row's own nPlayerEstimatedArmor it is 0.50 on every row from 1 to 70, with nPlayerIdealArmor
#     and nPlayerIdealResistance 0.51 to 0.52;
#   - the plain damage lines add up in one group, whichever they are; every "Multiplicative_" name is a
#     factor of its own, and several lines of one such name multiply; "Bucketed_" ones add in theirs;
#   - several Damage_Reduction lines multiply what they let through;
#   - TableHealthFromFlat(x, level) is x: the lines' flat life is in shown life points (1 to 4 at item
#     power 1 against a hero's 50, 1226 to 1450 at 900 against 1526 at level 70);
#   - a blow of the bar or the basic attack is a "skill" for Damage_Percent_All_From_Skills.
# OURS (rules.gd): fight.core_damage_per_point, what a point of the core number adds (times the class's
#   scalar), counted against the hero's own number, so a hero with nothing worn hits as before;
#   fight.crit_base (Crit_Percent_Base: 0 in the table); fight.core_armor_per_point and
#   fight.core_resistance_per_point (Core_Stat_Minor_Benefit_Scalar_...: 0 in the table).
# NOT COUNTED: lines for a skill's tag, a weapon kind, the target's state (elite, vulnerable, near ...),
#   gems, legendary powers, dodge, block, attack speed, and szFlatAttribLevelFormula (as in items.gd).
# Kept for every Stats alike, as `weapon_hit` is: the scene and the play make their own.
static var given := {}          # "<name>" or "<name>#<parameter>" -> what the things give of it
static var core := {}           # core name -> the hero's own number, without things
static var core_main := ""      # the core number behind his class's damage
static var core_scalar := 0.0   # its flContributionScalar
const AttributeTable = preload("res://viewer/attribute_table.gd")
const CORE_NAMES := ["Strength", "Intelligence", "Willpower", "Dexterity"]   # eContributingCoreStat's order


# What `things` give (worn items, or anything of their shape: {base: {armor}, affixes: [{attributes,
# values, params}]}, as the paragon nodes' sum), `own` core numbers and the class SNO. To be called
# when any of them changes. A line without `params` is taken as one without a parameter.
func wear(things: Array, own := {}, class_sno := -1) -> void:
	given = gather(things) if Rules.flag("fight.gear_counts", true) else {}
	core = own.duplicate()
	core_main = ""
	core_scalar = 0.0
	var b := _core_benefit(class_sno)
	if not b.is_empty():
		core_main = b.name
		core_scalar = b.scalar


var _benefits := {}   # class SNO -> {name, scalar}
func _core_benefit(class_sno: int) -> Dictionary:
	if class_sno <= 0 or _benefits.has(class_sno):
		return _benefits.get(class_sno, {})
	var r = JSON.parse_string(storage.record_json(class_sno))
	if not (r is Dictionary):
		return {}   # not read this time: asked again
	var out := {}
	var list = r.get("arCoreStatBenefit", [])
	if list is Array and list.size() > 1 and list[1] is Dictionary:
		for k in list[1]:
			var rows = list[1][k]
			if rows is Array and not rows.is_empty() and rows[0] is Dictionary and rows[0].has("eContributingCoreStat"):
				var i := int(rows[0].eContributingCoreStat)
				if i >= 0 and i < CORE_NAMES.size():
					out = {"name": CORE_NAMES[i], "scalar": float(rows[0].get("flContributionScalar", 0.0))}
	_benefits[class_sno] = out
	return out


static func gather(things: Array) -> Dictionary:
	var out := {}
	for thing in things:
		if not (thing is Dictionary):
			continue
		var armor := float((thing.get("base", {}) as Dictionary).get("armor", 0.0))
		if armor > 0.0:
			_join(out, "Armor", armor)
		for e in thing.get("affixes", []):
			var names: Array = e.get("attributes", [])
			var values: Array = e.get("values", [])
			var params: Array = e.get("params", [])
			for i in mini(names.size(), values.size()):
				if String(names[i]) == "" or values[i] == null:
					continue
				var p := int(params[i]) if i < params.size() else -1
				_join(out, String(names[i]) if p == -1 else "%s#%d" % [names[i], p], float(values[i]))
	return out


static func _join(out: Dictionary, key: String, v: float) -> void:
	if not out.has(key):
		out[key] = v
	elif key.begins_with("Multiplicative_"):
		out[key] = (1.0 + float(out[key])) * (1.0 + v) - 1.0
	elif key.begins_with("Damage_Reduction"):
		out[key] = 1.0 - (1.0 - float(out[key])) * (1.0 - v)
	else:
		out[key] = float(out[key]) + v


static func _gives(name: String, param := -1) -> float:
	return float(given.get(name if param == -1 else "%s#%d" % [name, param], 0.0))


# The attribute table: name -> {default, param, formula}. A file of the player's own, no record.
static var _attributes := {}
func _attribute_row(name: String) -> Dictionary:
	if _attributes.is_empty():
		var path: String = AttributeTable.path(storage)
		var f := FileAccess.open(path, FileAccess.READ) if path != "" else null
		while f != null and not f.eof_reached():
			var c := f.get_line().split("|")
			if c.size() < 7 or not c[1].strip_edges().is_valid_int():
				continue
			_attributes[c[2].strip_edges().trim_prefix("`").trim_suffix("`")] = {"default": c[4].strip_edges(),
				"param": c[5].strip_edges(), "formula": c[6].strip_edges().trim_prefix("`").trim_suffix("`")}
		if _attributes.is_empty():
			push_warning("stats: no table of attributes, what the things give is not counted")
			_attributes[""] = {}
	return _attributes.get(name, {})


# The hero's number of an attribute at `level`: by the table's formula when it has one, else what the
# things give and his own, else the table's default. `asked` may carry a parameter as the formulas
# write it ("Resistance_All#NONE"); one that takes a parameter and names none has the caller's.
# null for what is not known.
func attribute(asked: String, level: int, param := -1, depth := 0):
	var name := asked.get_slice("#", 0)
	if name == "Level":
		return float(level)
	var row := _attribute_row(name)
	if row.is_empty() or depth > 8:
		return null
	if asked.contains("#"):
		var written := asked.get_slice("#", 1)
		param = int(written) if written.is_valid_int() else -1
	match name:
		"Hitpoints_Max": return player_life(level)
		"Item_Durability_Effectiveness": return 1.0   # ours, as in items.gd: things do not wear out here
		"Core_Stat_Minor_Benefit_Scalar_Strength": return Rules.num("fight.core_armor_per_point", 0.0)
		"Core_Stat_Minor_Benefit_Scalar_Intelligence": return Rules.num("fight.core_resistance_per_point", 0.0)
	if String(row.formula) != "":
		var toks := _formula_tokens(String(row.formula))
		if toks.is_empty():
			return null
		var st := {"t": toks, "i": 0, "p": {}, "depth": 0, "rank": 1, "bad": false,
			"attribute": func(n: String): return attribute(n, level, param, depth + 1)}
		var v = _f_ternary(st)
		return null if st.bad or int(st.i) < toks.size() else v
	var key := name if param == -1 or String(row.param) == "" else "%s#%d" % [name, param]
	var from: float = float(row.default) if String(row.default).is_valid_float() else 0.0
	return float(given.get(key, from)) + float(core.get(name, 0.0))


func _number(asked: String, level: int, param := -1) -> float:
	var v = attribute(asked, level, param)
	return float(v) if v != null else 0.0


# The hero's whole life at `level` with what he wears; player_life with nothing worn.
func hero_life(level: int) -> float:
	var most := _number("Default_HP_Max_Total", level) if not given.is_empty() else 0.0
	return most if most > 0.0 else player_life(level)


# What the attributes make of a blow: 1 with nothing worn.
func damage_factor(basic: Dictionary, level: int) -> float:
	if given.is_empty():
		return 1.0
	var t := int(basic.get("damage_type", 0))
	var power := int(basic.get("power", -1))
	var plain := _gives("Damage_Percent_All_From_Skills") + _gives("Damage_Type_Percent_Bonus", t)
	var k := (1.0 + _gives("Main_Hand_Damage_Percent_Bonus")) * (1.0 + _gives("Multiplicative_Damage_Percent_All_From_Skills")) \
		* (1.0 + _gives("Multiplicative_Damage_Type_Percent_Bonus", t)) * (1.0 + _gives("Multiplicative_Direct_Damage_Percent_Bonus")) \
		* (1.0 + _gives("Bucketed_Multiplicative_Damage")) * (1.0 + _gives("Bucketed_Multiplicative_Damage_Type", t))
	if t != 0:
		plain += _gives("NonPhysical_Damage_Percent_Bonus")
		k *= 1.0 + _gives("Multiplicative_Nonphysical_Damage_Percent_Bonus")
	if power > 0:
		plain += _gives("Power_Damage_Percent_Bonus", power)
		k *= 1.0 + _gives("Multiplicative_Power_Damage_Percent_Bonus", power)
	if core_main != "":
		var per := core_scalar * Rules.num("fight.core_damage_per_point", 0.001)
		var total = attribute(core_main + "_Total", level)
		if total != null:
			k *= (1.0 + per * float(total)) / (1.0 + per * float(core.get(core_main, 0.0)))
	return maxf(0.0, (1.0 + plain) * k)


# The chance (0..1) that a blow is a critical one, and what it is multiplied by then.
var crit_damage := 0.0   # flPlayerCritDamageScalar
func crit_chance(basic: Dictionary) -> float:
	return clampf(Rules.num("fight.crit_base", 0.0) + _gives("Crit_Percent_Bonus")
		+ _gives("Damage_Type_Crit_Percent_Bonus", int(basic.get("damage_type", 0))), 0.0, 1.0)


func crit_factor(basic: Dictionary) -> float:
	var t := int(basic.get("damage_type", 0))
	var k := (1.0 + _gives("Crit_Damage_Percent")) * (1.0 + _gives("Multiplicative_Crit_Damage_Percent")) * (1.0 + crit_damage) \
		* (1.0 + _gives("Damage_Type_Crit_Damage_Percent_Bonus", t)) * (1.0 + _gives("Bucketed_Multiplicative_Crit_Damage"))
	return k * (1.0 + _gives("Non_Physical_Crit_Damage_Percent_Bonus")) if t != 0 else k


# The share of a hit of the kind `damage_type` that armour, resistance and the damage reduction
# worn let through at `level`: 1 with nothing worn.
var most_armor := 0.0        # flMaxArmorReduction
var most_resistance := 0.0   # flMaxResistanceReduction
func let_through(level: int, damage_type := 0) -> float:
	if given.is_empty():
		return 1.0
	var row: Dictionary = _rows.get(level, {})
	var a := _taken(_number("Armor_Total", level), float(row.get("nArmorDampingFactor", 0)), float(row.get("flArmorDamageReductionScalar", 0.0)), most_armor)
	var r := _taken(_number("Resistance_Total", level, damage_type), float(row.get("nResistanceDampingFactor", 0)), float(row.get("flResistanceDamageReductionScalar", 0.0)), most_resistance)
	return (1.0 - a) * (1.0 - r) * clampf(1.0 - _gives("Damage_Reduction"), 0.0, 1.0)


static func _taken(have: float, damping: float, scalar: float, most: float) -> float:
	return clampf(scalar * have / (have + damping), 0.0, most) if have > 0.0 and have + damping > 0.0 else 0.0


# What a monster's power deals to the hero, from
#   the monster power's payload tDamage.tHitpointScalar    (0.02 the warg's bite, 0.04 a skeleton's blow)
#   LevelScaling row flMonsterDamageScalar                 the level's scalar (0.935 at level 1)
# Ours: what the share is a share of. No base for a monster's damage was found in the records
# (its "weapon" is the item type Natural, with no damage of its own), so MONSTER_DAMAGE_BASE
# times the hero's whole life at that level stands in for it; flDamageScalarOverride of
# ptMonsterData (1.33 on the warg and on the skeleton alike) is read but not applied, as
# flHPScalarOverride is not. Before armour and resistances: combat.gd takes let_through of it.
# ours (rules.gd fight.monster_damage_base, 2: a bite of 0.02 takes 4 % of the hero's life)
func monster_damage(scalar: float, level: int) -> float:
	return scalar * Rules.num("fight.monster_damage_base", 2.0) * player_life(level) * float(_rows.get(level, {}).get("flMonsterDamageScalar", 1.0))


# A class's basic attack, from its records: PlayerClass (group 74) whose snoActorMale or
# snoActorFemale is `actor` names snoDefaultBasicAttack; that power gives the share of the weapon's
# damage a hit deals (its payload's tDamage.tHitpointScalar, "SF_0": ptScriptFormulas[0]), its
# reach (tAttackRadius, a number or a script formula) and the effect on the one hit
# (snoTargetImpactEffectGroup). The power's name is the key of its animation in the actor's anim
# sets (Barbarian_WeaponAttack -> barM_DW_attk_weaponAttack in bar_skills_DW).
# {} when the actor is no player class. A reach may be a formula (formula_value): the warlock's
# "SF_2" is the number 1 (melee), the sorcerer's "SF_2" names another power's formula (15 m).
# Ours: a reach whose formula does not come to a number taken as RANGED_REACH.
# The clip a monster dies with: the entry of its anim sets named for the kind of damage that killed
# it, by eDamageType; then the plain physical one; then "Death" (things, and actors with no set of
# deaths). The order of the kinds is that of ActorDefinition.ptDeathData[0].arDeathEffectGroups
# (the warg's: none, fire, lightning, none, poison, shadow, holy); HYPOTHESIS: index 3 is cold.
# Not done: the overkill deaths (gib, cut in half, decapitate, lower body) and the choice among
# the "_muscle" / "_skeleton" forms.
const DEATH_KEYS := ["death_physical_default", "Death_Fire", "Death_Lightning", "Death_Frozen", "Death_Poison", "Death_Shadow", "Death_Holy"]
static func death_key(animations: Dictionary, damage_type: int) -> String:
	var tries := []
	if damage_type >= 0 and damage_type < DEATH_KEYS.size():
		tries.append(DEATH_KEYS[damage_type])
	tries.append(DEATH_KEYS[0])
	tries.append("Death")
	for k in tries:
		if animations.has(k):
			return k
	return ""


const PLAYER_CLASSES := 74
# ours (rules.gd fight.ranged_reach): m an aimed power reaches when its record gives no radius
var RANGED_REACH: float:
	get: return Rules.num("fight.ranged_reach", 12.0)
func basic_attack(actor: int) -> Dictionary:
	var c := class_of(actor)
	if c.is_empty() or not (c.record.get("snoDefaultBasicAttack") is Dictionary):
		return {}
	return power_use(actor, int(c.record.snoDefaultBasicAttack.get("sno", -1)))


# The PlayerClass (group 74) whose snoActorMale or snoActorFemale is `actor`:
# {id, record, female}; {} when the actor is no player class.
var _classes := {}
func class_of(actor: int) -> Dictionary:
	if not _classes.has(actor):
		_classes[actor] = {}
		for e in storage.toc_entries(PLAYER_CLASSES):
			var c = JSON.parse_string(storage.record_json(int(e.id)))
			if not (c is Dictionary):
				continue
			for k in ["snoActorMale", "snoActorFemale"]:
				if c.get(k) is Dictionary and int(c[k].get("sno", -1)) == actor:
					_classes[actor] = {"id": int(e.id), "record": c, "female": k == "snoActorFemale"}
			if not (_classes[actor] as Dictionary).is_empty():
				break
	return _classes[actor]


# What using a power (group 29) means for the hero `actor`, at the skill's `rank` (sLevel in its
# formulas): the basic attack and every skill alike. {} when the actor is no player class or
# the power cannot be read.
#   "scalar"        the share of the weapon's damage one hit deals: tDamage.tHitpointScalar of the
#                   first of arPayloads that deals damage (Bash: "SF_1" = 0.9 x SkillRankBonus)
#   "class_scalar", "variance", "impact"   that payload's eClassBaseDamageScalar, tDamageVariance,
#                   snoTargetImpactEffectGroup (else snoNormalHitEffectGroup)
#   "reach"         tAttackRadius; "ranged": ePowerTargetingType not 0 (9 on the sorcerer's basic
#                   attack, 0 on the seven others'), or a reach that does not come to a number
#                   (ours: RANGED_REACH then)
#   "cooldown"      tCooldownTime, s; "charges": tMaxCharges, "recharge": tRechargeTime
#   "costs"         arResourceCosts as [{type (eType: the resource, as the class's
#                   tPrimaryResource.eType), cost (tInitialCost), least (tMinRequired)}], those
#                   that come to more than 0
#   "cast"          snoCastingEffectGroup; "damage_type": eDamageType; "learned": bMustBeLearned
#   "female"        the actor is the class's snoActorFemale (an anim set's entry may name another
#                   clip for her, snoFemaleOverrideAnim); "class": the class record
# Not read: what a skill gives back (a basic skill's resource gain is in its buffs' formulas),
# the other payloads (a second hit, fortify), the buffs it lays, its channelling.
func power_use(actor: int, sno: int, rank := 1) -> Dictionary:
	var c := class_of(actor)
	var p = JSON.parse_string(storage.record_json(sno)) if sno > 0 and not c.is_empty() else null
	if not (p is Dictionary):
		return {}
	var out := {"icon": int(p.get("hIconNormal", 0)), "power": sno, "name": String(storage.sno_info(sno).get("name", "")), "rank": rank, "scalar": 1.0, "reach": 1.0, "impact": -1, "ranged": false,
		"damage_type": int(p.get("eDamageType", 0)), "female": bool(c.female), "class_scalar": 0, "variance": 0.0, "cast": -1, "class": int(c.id),
		"cooldown": 0.0, "charges": 0, "recharge": 0.0, "costs": [], "learned": int(p.get("bMustBeLearned", 0)) != 0}
	if p.get("snoCastingEffectGroup") is Dictionary:
		out.cast = int(p.snoCastingEffectGroup.get("sno", -1))
	var value := func(d, key: String):   # the number of a formula field, or null
		return formula_value(p, String(d.get(key, {}).get("formula", "")), 0, rank) if d is Dictionary and d.get(key) is Dictionary else null
	out.scalar = 0.0
	for pl in p.get("arPayloads", []):
		if not (pl is Dictionary):
			continue
		var s = value.call(pl.get("tDamage", {}), "tHitpointScalar")
		if s == null or float(s) <= 0.0:
			continue
		out.scalar = s
		for k in ["snoTargetImpactEffectGroup", "snoNormalHitEffectGroup"]:
			if pl.get(k) is Dictionary and int(out.impact) <= 0:
				out.impact = int(pl[k].get("sno", -1))
		out.class_scalar = int(pl.get("eClassBaseDamageScalar", 0))
		var dv = value.call(pl, "tDamageVariance")
		if dv != null:
			out.variance = dv
		break
	var r = value.call(p, "tAttackRadius")
	if r != null:
		out.reach = r
	else:
		out.reach = RANGED_REACH
		out.ranged = true
	if int(p.get("ePowerTargetingType", 0)) != 0:
		out.ranged = true
		# Ours: an aimed power whose tAttackRadius is 0 (a bolt, a shout: Sorcerer_FrostBolt,
		# Rogue_Heartseeker) reaches RANGED_REACH; how far its missile or its ring goes is in
		# the actors and buffs it makes, not read here.
		if float(out.reach) <= 0.0:
			out.reach = RANGED_REACH
	for k in [["cooldown", "tCooldownTime"], ["recharge", "tRechargeTime"], ["charges", "tMaxCharges"]]:
		var v = value.call(p, k[1])
		if v != null:
			out[k[0]] = int(v) if k[0] == "charges" else float(v)
	for rc in p.get("arResourceCosts", []):
		if not (rc is Dictionary):
			continue
		var cost = value.call(rc, "tInitialCost")
		var least = value.call(rc, "tMinRequired")
		if cost != null and float(cost) > 0.0:
			(out.costs as Array).append({"type": int(rc.get("eType", -1)), "cost": float(cost), "least": float(least) if least != null else float(cost)})
	return out


# A class's skills, from its skill kit (PlayerClassDefinition.snoSkillKit, group 39):
#   "skills"    arActiveSkillEntries as [{power, name, level (nLevelReq)}]
#   "loadout"   arDefaultSkillLoadout: the powers a new hero's bar starts with (Barbarian_Bash,
#               Sorcerer_FrostBolt: one basic skill)
#   "resource"  the class's tPrimaryResource.eType (0 the sorcerer's, 1 the barbarian's)
# {} when the actor is no player class. Not read: the tree itself (arNodes: the points a node
# asks for, dwNodeRequiredPlayerLevel, the SkillTreeRewards rows its gbidReward names), so which
# of them a hero has learned is not decided here.
func skills(actor: int) -> Dictionary:
	var c := class_of(actor)
	if c.is_empty() or not (c.record.get("snoSkillKit") is Dictionary):
		return {}
	var kit = JSON.parse_string(storage.record_json(int(c.record.snoSkillKit.get("sno", -1))))
	if not (kit is Dictionary):
		return {}
	var out := {"kit": int(c.record.snoSkillKit.sno), "skills": [], "loadout": [], "resource": int(c.record.get("tPrimaryResource", {}).get("eType", -1))}
	# The level a skill opens at: the kit's tree (arNodes) has a node per reward, with
	# dwNodeRequiredPlayerLevel and gbidReward, a row of the balance table SkillTreeRewards;
	# the row of eType 0 naming the power (snoPower) is the skill's unlock. nLevelReq of the
	# kit's entry (0 or 1 on nearly all) is kept where the tree has no such node.
	# Not counted: the points the game asks to be spent in the tree first.
	var opens := {}
	for n in kit.get("arNodes", []):
		if not (n is Dictionary) or not (n.get("gbidReward") is String):
			continue
		var row = JSON.parse_string(storage.balance_row_json(String(n.gbidReward)))
		if row is Dictionary and int(row.get("eType", -1)) == 0 and row.get("snoPower") != null:
			var rp = row.snoPower   # a number, or {sno, name}
			var pw := int(rp.get("sno", -1)) if rp is Dictionary else int(rp)
			var need := int(n.get("dwNodeRequiredPlayerLevel", 0))
			if not opens.has(pw) or need < int(opens[pw]):
				opens[pw] = need
	for e in kit.get("arActiveSkillEntries", []):
		if e is Dictionary and e.get("snoPower") is Dictionary:
			var pw := int(e.snoPower.get("sno", -1))
			(out.skills as Array).append({"power": pw, "name": String(e.snoPower.get("name", "")),
				"level": int(opens.get(pw, int(e.get("nLevelReq", 0)))), "in_tree": opens.has(pw)})
	for e in kit.get("arDefaultSkillLoadout", []):
		if e is Dictionary:
			(out.loadout as Array).append(int(e.get("sno", -1)))
	return out


# A power's number given as text, worked out from the records:
#   a number; "SF_n": the power's own ptScriptFormulas[n].tFormula.formula;
#   `PowerTag.<power>."Script Formula n"`: formula n of the power of that name (group 29; the
#       sorcerer's reach is SystemsTuningGlobals' formula 0 = its formula 1 = 15 m);
#   "Table(t, i)": PowerFormulaTables (1342) ptData[0].tEntries[t].flValue[i] (table 34 is
#       SkillRankBonus: 1 at rank 1, 1.1 at rank 2 ...); "sLevel": the skill's rank (`rank`);
#   + - * /, brackets, comparisons, && || !, "c ? a : b", Min, Max, Floor, Ceil, Abs.
# Ours: "Mod.<name>" (an upgrade of the skill tree), "Affix..." and "AffixIsEquipped(...)" (a
# legendary affix) and "Talent..." count as 0: the hero has learned and wears none of them yet.
# null for anything that asks for what is not known here (an attribute of the hero in play,
# e.g. "Attacks_Per_Second_Total", or a function of the game's code).
const POWERS := 29
const FORMULA_TABLES := 1342
const NOT_HELD := ["Mod.", "Affix", "Talent"]   # ours: names that count as 0 (above)
var _power_names := {}
var _tables = null
func formula_value(p: Dictionary, text: String, depth := 0, rank := 1):
	text = text.strip_edges()
	if text.is_valid_float():
		return float(text)
	if depth > 8 or text == "":
		return null
	var toks := _formula_tokens(text)
	if toks.is_empty():
		return null
	var st := {"t": toks, "i": 0, "p": p, "depth": depth, "rank": rank, "bad": false}
	var v = _f_ternary(st)
	if st.bad or int(st.i) < toks.size():
		return null
	return v


func _formula_tokens(text: String) -> Array:
	var out := []
	var i := 0
	var n := text.length()
	while i < n:
		var c := text[i]
		if c == " " or c == "\t" or c == "\n" or c == "\r":
			i += 1
		elif (c >= "0" and c <= "9") or (c == "." and i + 1 < n and text[i + 1] >= "0" and text[i + 1] <= "9"):
			var j := i
			while j < n and ((text[j] >= "0" and text[j] <= "9") or text[j] == "."):
				j += 1
			out.append(["n", float(text.substr(i, j - i))])
			i = j
		elif (c >= "A" and c <= "Z") or (c >= "a" and c <= "z") or c == "_":
			# a name: letters, digits, _ . # and "quoted parts" (PowerTag.X."Script Formula 0")
			var j := i
			while j < n:
				var d := text[j]
				if (d >= "A" and d <= "Z") or (d >= "a" and d <= "z") or (d >= "0" and d <= "9") or d == "_" or d == "." or d == "#":
					j += 1
				elif d == "\"":
					var e := text.find("\"", j + 1)
					if e < 0:
						return []
					j = e + 1
				else:
					break
			out.append(["id", text.substr(i, j - i)])
			i = j
		else:
			var two := text.substr(i, 2)
			if two in [">=", "<=", "==", "!=", "&&", "||"]:
				out.append(["o", two])
				i += 2
			elif c in ["+", "-", "*", "/", "(", ")", "?", ":", ",", ">", "<", "!"]:
				out.append(["o", c])
				i += 1
			else:
				return []
	return out


func _f_is(st: Dictionary, op: String) -> bool:
	var t: Array = st.t
	if int(st.i) < t.size() and t[st.i][0] == "o" and t[st.i][1] == op:
		st.i += 1
		return true
	return false


func _f_ternary(st: Dictionary):
	var c = _f_binary(st, 0)
	if _f_is(st, "?"):
		var a = _f_ternary(st)
		if not _f_is(st, ":"):
			st.bad = true
			return null
		var b = _f_ternary(st)
		if c == null:
			return null
		return a if float(c) != 0.0 else b
	return c


const _F_LEVELS := [["||"], ["&&"], [">", "<", ">=", "<=", "==", "!="], ["+", "-"], ["*", "/"]]
func _f_binary(st: Dictionary, level: int):
	if level >= _F_LEVELS.size():
		return _f_unary(st)
	var a = _f_binary(st, level + 1)
	while true:
		var op := ""
		for o in _F_LEVELS[level]:
			if _f_is(st, o):
				op = o
				break
		if op == "":
			return a
		var b = _f_binary(st, level + 1)
		if a == null or b == null:
			# "0 && x" and "x * 0" are known whatever x is
			if (op == "&&" or op == "*") and ((a != null and float(a) == 0.0) or (b != null and float(b) == 0.0)):
				a = 0.0
			else:
				a = null
			continue
		var x := float(a)
		var y := float(b)
		match op:
			"||": a = 1.0 if (x != 0.0 or y != 0.0) else 0.0
			"&&": a = 1.0 if (x != 0.0 and y != 0.0) else 0.0
			">": a = 1.0 if x > y else 0.0
			"<": a = 1.0 if x < y else 0.0
			">=": a = 1.0 if x >= y else 0.0
			"<=": a = 1.0 if x <= y else 0.0
			"==": a = 1.0 if x == y else 0.0
			"!=": a = 1.0 if x != y else 0.0
			"+": a = x + y
			"-": a = x - y
			"*": a = x * y
			"/": a = (x / y) if y != 0.0 else null
	return a


func _f_unary(st: Dictionary):
	if _f_is(st, "-"):
		var v = _f_unary(st)
		return -float(v) if v != null else null
	if _f_is(st, "!"):
		var v = _f_unary(st)
		return (1.0 if float(v) == 0.0 else 0.0) if v != null else null
	var t: Array = st.t
	if int(st.i) >= t.size():
		st.bad = true
		return null
	if _f_is(st, "("):
		var v = _f_ternary(st)
		if not _f_is(st, ")"):
			st.bad = true
		return v
	var tok: Array = t[st.i]
	st.i += 1
	if tok[0] == "n":
		return tok[1]
	if tok[0] != "id":
		st.bad = true
		return null
	var name := String(tok[1])
	var args = null
	if _f_is(st, "("):
		args = []
		if not _f_is(st, ")"):
			while true:
				(args as Array).append(_f_ternary(st))
				if _f_is(st, ")"):
					break
				if not _f_is(st, ","):
					st.bad = true
					return null
	for h in NOT_HELD:
		if name.begins_with(h):
			return 0.0
	var p: Dictionary = st.p
	if args == null:
		if st.has("attribute"):   # an attribute's formula (attribute())
			return st.attribute.call(name)
		if name == "sLevel":
			return float(st.rank)
		if name.begins_with("SF_") and name.substr(3).is_valid_int():
			var sf: Array = p.get("ptScriptFormulas", [])
			var k := int(name.substr(3))
			if k >= 0 and k < sf.size() and sf[k] is Dictionary:
				return formula_value(p, String(sf[k].get("tFormula", {}).get("formula", "")), int(st.depth) + 1, int(st.rank))
			return null
		const TAG := "PowerTag."
		const SCRIPT := ".\"Script Formula "
		if name.begins_with(TAG) and name.ends_with("\"") and name.contains(SCRIPT):
			var other_name := name.substr(TAG.length(), name.find(SCRIPT) - TAG.length())
			var k2 := name.substr(name.find(SCRIPT) + SCRIPT.length()).trim_suffix("\"")
			if not k2.is_valid_int():
				return null
			if _power_names.is_empty():
				for e in storage.toc_entries(POWERS):
					_power_names[String(e.name)] = int(e.id)
			var other = JSON.parse_string(storage.record_json(int(_power_names.get(other_name, -1)))) if _power_names.has(other_name) else null
			if other is Dictionary:
				return formula_value(other, "SF_" + k2, int(st.depth) + 1, int(st.rank))
		return null
	var a: Array = args
	for v in a:
		if v == null:
			return null
	match name:
		"Table":
			if a.size() != 2:
				return null
			if _tables == null:
				_tables = []
				var t2 = JSON.parse_string(storage.record_json(FORMULA_TABLES))
				if t2 is Dictionary and t2.get("ptData") is Array and not (t2.ptData as Array).is_empty():
					_tables = t2.ptData[0].get("tEntries", [])
			var ti := int(a[0])
			if ti < 0 or ti >= (_tables as Array).size():
				return null
			var row: Array = _tables[ti].get("flValue", [])
			return float(row[clampi(int(a[1]), 0, row.size() - 1)]) if not row.is_empty() else null
		"Min":
			return minf(float(a[0]), float(a[1])) if a.size() == 2 else null
		"Max":
			return maxf(float(a[0]), float(a[1])) if a.size() == 2 else null
		"Floor":
			return floorf(float(a[0])) if a.size() == 1 else null
		"Ceil":
			return ceilf(float(a[0])) if a.size() == 1 else null
		"Abs":
			return absf(float(a[0])) if a.size() == 1 else null
		"Round":
			return roundf(float(a[0])) if a.size() == 1 else null
		"TableHealthFromFlat":   # (flat life, level): HYPOTHESIS, the flat life itself
			return float(a[0]) if a.size() == 2 else null
	return null
