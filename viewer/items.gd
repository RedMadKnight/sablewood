# Items of the game, described from its records. INTERFACE (stable; internals below):
#
#   var items := Items.new(storage)          # storage: the opened SwStorage with definitions loaded
#                                            # (optional 2nd argument: a SwUi whose frames are built,
#                                            #  to share the icon index; else one is made on first use)
#
#   items.item(sno) -> Dictionary            the item as its records describe it, {} when unknown:
#     sno, name            the item and its shown name (texts of the item: "Name")
#     type, type_name      the item type's SNO and its shown name (texts of the type: "Name")
#     slot                 where it is worn, one of SLOT_* below ("" when it is not worn)
#     slots                every body slot it fits (Array of String; a ring: ring1, ring2)
#     two_handed           true when it takes both hands
#     body_slots           the type's arBodySlots as the game numbers them (Array of int)
#     pack_slot            the type's ePackSlot: the bag's tab (0 gear, 1 gems, 2 consumables, ...)
#     classes              Array of player class SNOs that may use it (item and type both allow)
#     quality              0 normal, 1 magic, 2 rare, 3 legendary, 4 unique, 5 mythic (QUALITY_*)
#     quality_name         its shown name
#     icon                 {texture: SNO, frame: int, uv: Rect2} or {} (use items.icon_texture(d))
#     size                 Vector2i, cells in the bag
#     stack                the most in one stack (1 when it does not stack)
#     base                 {damage_min, damage_max, damage_weight, damage_spread, speed, dps, armor,
#                          ...}: only the keys it has,
#                          at power 0 / level 1; roll() gives them at the instance's power
#     affixes              Array of {sno, name, kind ("inherent" | "forced" | "rolled"), text, value,
#                          min, max, values: Array}: the affixes the record names, value = the middle
#     aspect               {sno, name, text} when a forced affix is a legendary or unique power, else {}
#     value                what a vendor pays for it (gold), buy_value what it costs
#     required_level       0 when none
#     socket_target        which of a gem's three effects this item takes: 0 weapon, 1 armour,
#                          2 jewelry; -1 when it has no place for a gem
#     socket_effects       a gem (or another thing put in a socket): Array of {target, kind
#                          ("weapon" | "armor" | "jewelry"), name, text, markup, attributes, values}
#     flavor               the flavour text ("" when none)
#     kind                 "weapon" | "armor" | "jewelry" | "offhand" | "potion" | "consumable" |
#                          "quest" | "gem" | "currency" | "other"
#
#   items.roll(sno, level, seed, quality := -1) -> Dictionary
#     an instance: everything item() gives, plus level, power (item power), seed, rolled quality,
#     base at that power, and affixes with rolled values (the record's own, then as many rolled
#     ones as the quality carries). The same (sno, level, seed, quality) always gives the same one.
#
#   items.starting_items(class_sno) -> Array of {sno, slot}     what a new hero of the class wears
#   items.tooltip(instance) -> Array of {text, kind, markup}    the lines in the game's order
#     (... flavour; required level, class, durability, the price); kind:
#     "name" | "type" | "power" | "base" | "inherent" | "affix" | "aspect" | "use" | "flavor" |
#     "requirement" | "value" | "separator"; text is plain, markup keeps the game's colour tags
#     (values filled in): GameText.fill(label, line.markup) draws it coloured
#   items.tooltip_lines(instance) -> PackedStringArray          the plain texts only
#   items.tooltip_text(instance) -> String                      the same joined by newlines
#   items.icon_texture(item_or_instance) -> Texture2D           the icon cut from its sheet, or null
#   items.class_index(class_sno) -> int                         the place of a class in the 8 flags
#   items.items_of_type(type_sno) -> Array of SNO               every item of that type
#   items.sell_value(instance) -> int, items.buy_value(instance) -> int
#   items.weapon_hit(instance) -> Vector2                       a weapon's damage in life points
#     (least, most): what a hit's share (the power's tHitpointScalar) is a share of; ZERO when
#     it is no weapon. The same numbers are base.hit_min / base.hit_max.
#   items.max_sockets(item) -> int, items.add_socket(instance) -> bool,
#   items.set_gem(instance, index, gem_sno) -> bool, items.take_gem(instance, index) -> int,
#   items.gem_effect(gem_sno, target) -> Dictionary             sockets: instance.sockets (how
#     many) and instance.gems (Array of gem SNOs, 0 = empty); the save keeps both
#   An instance may carry "durability" (0..1, vendors.gd); the save keeps it.
#   items.aspects() -> Array of {sno, affix, icon}              the powers a craftsman can imprint
#   items.aspect_fits(affix_sno, item) -> bool, items.imprint(instance, affix_sno, seed) -> bool
#   items.drop(level, monster := {}, class_sno := -1, seed := -1) -> Dictionary
#     an instance a monster of that level leaves ({} when nothing fits); items.drop_class is the
#     class it is made for when class_sno is not given. Needs the list of all items:
#     items.index_step() -> bool reads it a slice a call (true when whole), else drop() reads it;
#     items.index_job() the same in longer slices for the game's worker, items.index_ready().
#   items.is_item_condition(condition_sno) -> bool, items.item_condition(condition_sno, instance)
#     -> bool: a recipe ingredient's snoCondition, judged for the item the recipe changes
#   item() also gives labels (the type's arItemLabels) and quality_modifier (the forced "IQM").
#   drop() leaves unique things too (their affixes are the record's own; rules
#     "items.drop_quality_unique", "items.drop_unique_level").
#   items.potions() -> Array of item SNOs, the healing potions by tier (place = the tier, as
#     RecipeDefinition.nPotionTier counts it); items.potion(tier) -> Dictionary the item() of a
#     tier (its stack = the charges carried, required_level, base.use). Both need the item list.
#   items.owner_level, items.owner_class: the hero who reads a tooltip (0 / -1 = unknown): a
#     level or class he lacks is shown in red.
#   tooltip() kinds besides those above: "socket", "durability".
#
#   items.to_save(instance) -> Dictionary, items.from_save(d) -> Dictionary
#     a thing as a save keeps it and the thing made again from that ({} when the game has no
#     such item); the same thing always saves as the same text. The fields stand at to_save().
#   items.durability_loss() -> float (a death's), items.low_durability() -> float
#   items.max_upgrades(instance), items.upgrade(instance) -> bool          the blacksmith
#   items.can_masterwork(instance), items.masterwork(instance, seed) -> bool,
#     items.masterwork_ranks(), items.masterwork_reset(instance), items.refine(instance, seed)
#   items.temper_limits(instance) -> {affixes, uses}, items.temper_choices(instance, recipe_sno),
#     items.temper(instance, recipe_sno, seed) -> bool, items.temper_reset(instance)
#   items.enchant_cost(instance) -> int, items.enchant(instance, affix_index, seed) -> bool
#   The craftsmen's counters stand on the instance: item_upgrades_used, masterwork_rank,
#   masterwork_attempts, item_refinement, temper_count, enchant_count (absent = 0).
#   An affix may be of kind "tempered" and carry seed, is_greater_affix, masterwork_rank,
#   enchanted; its values then hold the bonuses, rolled_values what was rolled.
#   roll() takes two more arguments: roll_version (ROLL_VERSION) and power_at (a power the
#   thing has come to by upgrades).
#
# Our own rules (values the records do not give) are read from rules.gd, section "items".
#
# The rules, each with the record fields it comes from, stand as comments at the code below.
class_name Items
extends RefCounted

const GameText = preload("res://viewer/game_text.gd")
const Rules = preload("res://viewer/rules.gd")
const Globals = preload("res://viewer/globals.gd")
const Runes = preload("res://viewer/runes.gd")
const CharmSets = preload("res://viewer/charm_sets.gd")
const Gems = preload("res://viewer/gems.gd")

const SLOT_HELM := "helm"
const SLOT_CHEST := "chest"
const SLOT_GLOVES := "gloves"
const SLOT_LEGS := "legs"
const SLOT_BOOTS := "boots"
const SLOT_MAIN_HAND := "main_hand"
const SLOT_OFF_HAND := "off_hand"
const SLOT_RING_1 := "ring1"
const SLOT_RING_2 := "ring2"
const SLOT_AMULET := "amulet"

const QUALITY_NORMAL := 0
const QUALITY_MAGIC := 1
const QUALITY_RARE := 2
const QUALITY_LEGENDARY := 3
const QUALITY_UNIQUE := 4
const QUALITY_MYTHIC := 5
const QUALITY_SET := 6

# ---- where the records are (groups and well-known records of the game's files) ----
const GROUP_GLOBALS := 21
const GROUP_ITEMS := 73
const GROUP_CLASSES := 74
const GROUP_ASPECTS := 128
const GLOBALS := 1360                    # "globals": ptContent[0] is GlobalData
const GLOBAL_AFFIXES := "affixes"        # the globals' record of that name (GlobalAffixData)
const GLOBAL_POTIONS := "health_potions" # GlobalHealthPotionData
const LEVEL_SCALING := 206158            # balance table, rows by nLevel
const DATA_ATTRIBUTES := 1907204         # balance table: the attributes kept as data
const TEXT_ATTRIBUTES := 4080            # string list AttributeDescriptions
const TEXT_QUALITY := 4128               # string list ItemQuality
const TEXT_REQUIRED := 4272              # string list RequiredAttributes: "Level"
const TEXT_SLOTS := 4130                 # string list ItemSlots
const TEXT_TOOLTIPS := 4280              # string list UIToolTips
const TEXT_GENERAL := 4118               # string list General: "PlayerClass<class record's name>"
const TEXT_SKILL_TAGS := 1311498         # string list SkillTags: "<SkillTag row name>_TagName"
const TEXT_LABELS := 1659064             # string list ItemLabels: "Weapon", "Armor", "Jewelry", ...
# The attribute enumeration (id -> name, type, parameter kind): a table made once from the
# installed game (attribute_table.gd).
const AttributeTable = preload("res://viewer/attribute_table.gd")

# ItemTypeDefinition.arBodySlots, the game's enumeration -> [our slot, the key of its name in the
# string list ItemSlots]. HYPOTHESIS for the meaning of each number: read from which types carry
# it (Helm 7, ChestArmor 8, Gloves 16, Legs 17, Boots 18, Ring 19 and 20, Amulet 21; every
# weapon 10; the two-handed ones 11 blunt, 12 slashing, 13 ranged; the one-handed ones 14 and 15,
# the two hands of a dual wielder; a shield 9 and 15; a focus or totem 9 alone).
const BODY_SLOTS := {
	7: [SLOT_HELM, "Head"], 8: [SLOT_CHEST, "Chest"], 9: [SLOT_OFF_HAND, "OffHand"],
	10: [SLOT_MAIN_HAND, "1Hand"], 11: [SLOT_MAIN_HAND, "2HandBlunt"], 12: [SLOT_MAIN_HAND, "2HandSlash"],
	13: [SLOT_MAIN_HAND, "2HandRanged"], 14: [SLOT_MAIN_HAND, "1HandMain"], 15: [SLOT_OFF_HAND, "1HandOff"],
	16: [SLOT_GLOVES, "Hands"], 17: [SLOT_LEGS, "Legs"], 18: [SLOT_BOOTS, "Feet"],
	19: [SLOT_RING_1, "Finger"], 20: [SLOT_RING_2, "Finger"], 21: [SLOT_AMULET, "Neck"],
}
const BODY_MAIN_HAND := 10
const BODY_OFF_HAND := 9
const BODY_DUAL_OFF := 15
# ItemTypeDefinition.arItemLabels / AffixDefinition.arAllowedItemLabels: the place of a label in
# the string list ItemLabels as the file stores it (checked: Axe = [1 Axe, 8 1-Hand, 0 Weapon,
# 54 PlayerEquippable, 5 Slash]).
const LABEL_WEAPON := 0
const LABEL_TWO_HAND := 9
const LABEL_ARMOR := 14
const LABEL_JEWELRY := 18
# ItemDefinition.ptSocketedEffects[].eSocketTarget: which kind of item the effect is for.
# HYPOTHESIS from what the 64 gems give by it (a ruby: 0 a damage multiplier, 1 Strength, 2 fire
# resistance; as the game's gems do in a weapon, in armour, in jewelry). The second name is the
# key of the kind's shown name in the string list ItemLabels.
const SOCKET_TARGETS := {0: ["weapon", "Weapon"], 1: ["armor", "Armor"], 2: ["jewelry", "Jewelry"]}
# The quality levels ("IQL", 0..8) of GlobalData.arAffixCountPerQuality, tIQLPowerRanges,
# AffixDefinition.dwAllowedQualityLevels (a bit each) and eRequiredQualityLevel, by our quality.
# HYPOTHESIS read from ItemDefinition.eDisplayedQualityLevel against the items' names: 0 on the
# plain ones, 1 on *_Magic_*, 3 on *_Rare_*, 5 on *_Legendary_*, 6 on *_Unique_* (and the
# "Ancestral" ones), 8 on *_Mythic_*; 4 holds the two *_Set_* shown so. It fits the rest: the
# stash asks 5..8 (legendary and better), masterworking eMinIQL 3 (rare and better), the pool's
# affixes allow 127 (0..6: all but the mythic's).
const QUALITY_IQL := {QUALITY_NORMAL: 0, QUALITY_MAGIC: 1, QUALITY_RARE: 3, QUALITY_LEGENDARY: 5,
	QUALITY_UNIQUE: 6, QUALITY_MYTHIC: 8, QUALITY_SET: 4}
const IQL_QUALITY := {0: QUALITY_NORMAL, 1: QUALITY_MAGIC, 2: QUALITY_MAGIC, 3: QUALITY_RARE, 4: QUALITY_RARE,
	5: QUALITY_LEGENDARY, 6: QUALITY_UNIQUE, 7: QUALITY_UNIQUE, 8: QUALITY_MYTHIC}
# AttributeSpecifier.nParam by the attribute's parameter kind: the key of the shown name in
# UIToolTips. The numbers are the game's enumerations, read from the affix records
# (S04_Resistance_Single_Fire has nParam 1, S04_Resource_On_Kill_Fury has nParam 1, ...).
const ELEMENTS := {0: "Physical", 1: "Fire", 2: "Lightning", 3: "Cold", 4: "Poison", 5: "Shadow", 6: "Holy"}
const ELEMENT_KEY := "Damage_%s"
const RESOURCES := {0: "Mana", 1: "Fury", 3: "Energy", 5: "Spirit", 6: "Essence", 7: "Vigor", 9: "Faith", 10: "Wrath"}
const RESOURCE_KEY := "Resource_Type_%s"
# ItemDefinition.dwFlags, HYPOTHESIS (the bits follow the names: *_Normal_* 0xC00, *_Magic_*
# 0x1400, *_Rare_* 0x2400, "any" 0x3C00): the qualities an item with eMagicType 0 may have.
const ITEM_FLAG_NORMAL := 0x800
const ITEM_FLAG_MAGIC := 0x1000
const ITEM_FLAG_RARE := 0x2000
const ITEM_FLAGS_NOT_FOUND := 0x6        # HYPOTHESIS: npc_*, zzOLD_*, *_Test items carry 0x2 or 0x4
# HYPOTHESIS, read from the names of the 1,201 unique items (eMagicType 2): the ones the world
# gives carry neither 0x2 (TEST_*, QA_*, Runeword_*, *_NoPowers, the class sets *_95..99) nor
# 0x8 (the seasons' S10_*, S12_*, S14_* copies with a fixed power); 0x4 alone is on plain ones.
const UNIQUE_FLAGS_NOT_FOUND := 0xA
# ItemDefinition.unk_75d565b: the handle of the item's own picture in the game's table of images
# (base/misc/2d_table.dat). Counted over all 12,501 items: 3,531 carry it, 3,529 of those are
# handles of the table (the two that are not are *_Icon reputation caches), and none of them has
# a picture in tInvImages as well. HYPOTHESIS (not counted here): a handle is the hash of the
# picture's name, so names that end in 1..9 give nine numbers in a row (the healing potions).
const FIELD_IMAGE_HANDLE := "unk_75d565b"
# OURS: how a thing's rolled affixes get their values. 1: from the thing's own draw, one after
# another; 2: every rolled affix has a seed of its own and its values come from that seed alone.
const ROLL_VERSION := 2
# AffixDefinition.dwFlags, HYPOTHESIS from the whole set of 6,392: the affixes an item may roll
# today carry 0x1 and 0x2 and neither 0x80 nor 0x4 (332 of them, all with dwAllowedQualityLevels
# 127); 0x40 says the type must carry ALL of arAllowedItemLabels (else ANY), and such an affix
# is the type's own (the 19 weapon damage affixes, one per weapon type).
# 0x4 among the plain affixes with 0x1 and 0x2 (32 records, dwAllowedQualityLevels 63 or 0): the
# 26 of a season's own things (S12_KillStreak_*: its "Feast", "Hunger" and "Rampage" items),
# the "all stats" lines only uniques and runewords name as forced, a test and a unique's line.
# None is a line a plain drop shows, so with 0x4 an affix is given by what names it and never
# drawn. (Ours besides: no season runs here, so a season's affixes come from nowhere else;
# the rule "items.roll_given_affixes" lets them be drawn all the same.)
# DataAttributes.eAttribParamType -> what the attribute's parameter is, in the words of the
# attribute table's "param" column. HYPOTHESIS read from the 35 rows that have one: all 8 named
# *_Per_Skill_Tag have 32, the *_Per_Power ones 5, the two resource ones 7, and 0 is on
# Bucketed_Multiplicative_Damage_Type, whose affixes are named by element (X2_DamageType_Cold
# has nParam 3). The other numbers (1, 2, 4, 25, 34, 37) are left unnamed.
const DATA_PARAM_KINDS := {0: "Element", 5: "Skill", 7: "Resource", 32: "Skill Tag"}
const AFFIX_FLAGS_ROLLED := 0x3
const AFFIX_FLAG_OFF := 0x80
const AFFIX_FLAG_GIVEN := 0x4
const AFFIX_FLAG_ALL_LABELS := 0x40
# drop(): the kinds a monster leaves and their weights (ours; rules "items.drop_weight_<kind>").
const DROP_KIND_WEIGHTS := {"weapon": 25.0, "offhand": 5.0, "armor": 55.0, "jewelry": 15.0}
# The parts of a condition that speak of an item (item_condition).
const CONDITION_ITEM_PARTS := ["ItemQualityModifierSubcondition", "ItemPowerSubcondition",
	"ItemQualitySubcondition", "UpgradedItemLabelSubcondition", "ItemLabelSubcondition"]

var storage
## The attributes of the hero who looks at a tooltip, by the attribute table's names
## ("Weapon_Damage_Min_Total": 12.0): what a text's "Owner.<attribute>" stands for. Set by the
## game when the hero's numbers change. Without one, a weapon answers with its own damage.
var owner := {}
var ui                                   # SwUi with its frames built (made on first icon)

var _items := {}         # sno -> item() result
var _records := {}       # sno -> parsed record (types, affixes, actors' item data)
var _texts := {}         # string list sno -> {label: text}
var _levels := {}        # nLevel -> LevelScaling row
var _content := {}       # GlobalData
var _attributes := {}    # attribute id -> {name, type, param}
var _attribute_ids := {} # attribute name -> id
var _attribute_lower := {}   # the name in small letters -> id (a formula's "Owner.<name>")
var _class_index := {}   # class sno -> ePlayerClass
var _class_at := {}      # ePlayerClass -> class sno
var _pool: Array = []    # the affixes an item may roll
var _own: Array = []     # the types' own affixes (weapon damage)
var _order := {}         # affix sno -> its place in the tooltip
var _pool_ready := false
var _index: Array = []   # every item (the forced quality modifier is the 11th): [sno, type, flags, magic, class bits, has affixes,
                         # required level, fixed power, price, currency]
var _index_ready := false     # the list, the drop pools and the powers are all read (index_step)
var _list_ready := false      # the list of all items is whole
var _index_lock := Mutex.new()   # the worker reads the list while the game may ask for it
var _aspect_list = null       # aspects()
var _aspect_affixes := {}     # affix sno -> its record, of the powers (read with the list)
var _index_entries = null    # the item records still to read (index_step)
var _index_at := 0
var _drop_pool := {}         # kind -> {type sno -> Array of index entries}
var _drop_pool_ready := false
## The hero's class, for drop() (set by who makes the hero; -1: things of any class).
var drop_class := -1
var _unique_pool := {}       # kind -> {type sno -> Array of index entries} (eMagicType 2)
## The hero who reads a tooltip: his level (0 = unknown) and class SNO (<= 0 = drop_class).
var owner_level := 0
var owner_class := -1
## The reader's gender: a class's name has a form for each ("|5male:female;").
var owner_female := false
var _potion_item := 0        # GlobalHealthPotionData.arHealthPotions[0].snoPotionItem
var _potions = null          # the potions by tier (potions())
var _potion_types := {}
var _icons := {}         # actor sno -> icon handle
var _formulas := {}      # formula text -> tokens
var _ev := {}            # the evaluator's state


# What was read is asked by the picture's thread (a tooltip) and kept by the worker's (a kill's things, loot.gd): each look
# into these memories and each change of them is made under one lock. The reading itself is not: nobody waits for the files.
var _kept_lock := Mutex.new()


func _kept(from: Dictionary, key):                     # null when it was not read yet
	_kept_lock.lock()
	var v = from.get(key)
	_kept_lock.unlock()
	return v


# Keeps it and gives what is kept: the first one read, when both threads read the same.
func _keep(into: Dictionary, key, v):
	_kept_lock.lock()
	if into.has(key):
		v = into[key]
	else:
		into[key] = v
	_kept_lock.unlock()
	return v


# What read_ahead() left for the next Items made on the same storage: an Items whose reads are
# done (no pictures: it has no SwUi). Taken once.
static var _ahead = null
static var _ahead_lock := Mutex.new()
# The fields a new Items takes from the one read ahead: all that is read from the game's files
# and does not depend on who reads (the reader's level, class and gender stay the new one's).
const AHEAD_KEPT := ["_items", "_records", "_texts", "_levels", "_content", "_attributes", "_attribute_ids",
	"_attribute_lower", "_class_index", "_class_at", "_pool", "_own", "_order", "_pool_ready", "_index", "_index_ready", "_list_ready",
	"_aspect_list", "_aspect_affixes", "_index_entries", "_index_at", "_drop_pool", "_drop_pool_ready", "_unique_pool",
	"_potion_item", "_potions", "_potion_types", "_icons", "_formulas", "_image_table", "_starting"]
var _starting := {}      # "<class sno>|<the rules it goes by>" -> starting_items() result


## The module's one-off reads done ahead on a worker thread, under the loading screen: what
## _init reads, the affix pool and one affix whole (warm_up), the list of all items and, with a
## class, its starting items. Nothing of the scene is touched and no pictures are read (the
## game's SwUi is given later). The next Items.new() on the same storage takes the result, and
## its warm_up() and starting_items() find their reads done; without this call they read as
## before. Measured on the main thread before: warm_up 0.6-0.8 s, starting_items 1.6-2.2 s.
static func read_ahead(p_storage, class_sno := 0) -> void:
	var it = new(p_storage, null, false)
	it._read_pool()
	if not it._own.is_empty():
		it._affix_entry(it._own[0], "base", it.level_power(1), null)
	it._read_index()
	if class_sno > 0:
		it.starting_items(class_sno)
	_ahead_lock.lock()
	_ahead = it
	_ahead_lock.unlock()


# `take`: whether what read_ahead() left for this storage is taken (false for the one it makes).
func _init(p_storage, p_ui = null, take := true) -> void:
	storage = p_storage
	ui = p_ui
	if take:
		_ahead_lock.lock()
		var from = _ahead
		if from != null and from.storage == p_storage:
			_ahead = null
		else:
			from = null
		_ahead_lock.unlock()
		if from != null:
			for k in AHEAD_KEPT:
				set(k, from.get(k))
			return
	var g = _json(GLOBALS)
	if g.get("ptContent") is Array and not (g.ptContent as Array).is_empty():
		_content = g.ptContent[0]
	var t = _json(LEVEL_SCALING)
	if t.get("ptData") is Array and not (t.ptData as Array).is_empty():
		for r in t.ptData[0].get("tEntries", []):
			_levels[int(r.get("nLevel", 0))] = r
	_read_attributes()
	_read_classes()
	# A potion is an item of the type of GlobalHealthPotionData.arHealthPotions[].snoPotionItem.
	var hp = _global(GLOBAL_POTIONS)
	for p in hp.get("arHealthPotions", []):
		var it = _json(_ref(p.get("snoPotionItem")))
		if not it.is_empty():
			if _potion_item <= 0:
				_potion_item = _ref(p.get("snoPotionItem"))
			_potion_types[_ref(it.get("snoItemType"))] = true


# ======================================================================================
# The item
# ======================================================================================

## What a list names of an item, without making it (item() takes some 40 KB and 2 ms, and a
## craftsman's lists name hundreds): {name, type, currency}, the same values as item()'s; {}
## when `sno` is no item.
var _briefs := {}
func brief(sno: int) -> Dictionary:
	var had = _kept(_briefs, sno)
	if had != null:
		return had
	var whole = _kept(_items, sno)
	if whole != null:
		return whole
	var text: String = storage.record_json(sno) if sno > 0 else ""
	if text.find("\"__type\":\"ItemDefinition\"") < 0:
		return {}
	var name := _shown(storage.text(sno, "Name"))
	if name == "":
		name = String(storage.sno_info(sno).get("name", ""))
	return _keep(_briefs, sno, {"name": name, "type": _cut_int(text, "\"snoItemType\":{\"sno\":"),
		"currency": maxi(0, _cut_int(text, "\"eCurrencyType\":"))})


func item(sno: int) -> Dictionary:
	var had = _kept(_items, sno)
	if had != null:
		return had
	var r := _json(sno)
	if r.get("__type", "") != "ItemDefinition":
		return {}
	# ItemDefinition.snoItemType -> ItemTypeDefinition: the slots, the labels, the classes.
	var type_sno := _ref(r.get("snoItemType"))
	var t := _record(type_sno)
	var d := {"sno": sno, "type": type_sno, "record": r}
	d["name"] = _shown(storage.text(sno, "Name"))
	# the grammatical marks of the type's name and of the item's own (_form_of), for the
	# adjectives beside them: "[fs]broń drzewcowa" -> "fs"; "" in a language without marks
	d["type_form"] = _form_of(storage.text(type_sno, "Name")) if type_sno > 0 else ""
	d["name_form"] = _form_of(storage.text(sno, "Name"))
	if d.name_form == "":
		d["name_form"] = d.type_form
	if d.name == "":
		d.name = String(storage.sno_info(sno).get("name", ""))
	d["type_name"] = _shown(storage.text(type_sno, "Name")) if type_sno > 0 else ""
	d["flavor"] = _shown(storage.text(sno, "Flavor"))
	# Slots: ItemTypeDefinition.arBodySlots (BODY_SLOTS). A weapon fits the main hand (10); the
	# off hand too when its type has 15 (the dual wielder's second hand); a type with 9 and no 10
	# (shield, focus, totem) is held in the off hand only. Two hands: the label "2-Hand".
	var body: Array = t.get("arBodySlots", [])
	var labels: Array = t.get("arItemLabels", [])
	var slots: Array = []
	var held := _has(body, BODY_MAIN_HAND)
	for b in body:
		var bi := int(b)
		if not BODY_SLOTS.has(bi):
			continue
		if held and bi == BODY_OFF_HAND:
			continue
		var s: String = BODY_SLOTS[bi][0]
		if not slots.has(s):
			slots.append(s)
	d["slots"] = slots
	var numbers: Array = []
	for b in body:
		numbers.append(int(b))
	d["body_slots"] = numbers
	d["pack_slot"] = int(t.get("ePackSlot", 0))
	d["slot"] = slots[0] if not slots.is_empty() else ""
	d["two_handed"] = held and _has(labels, LABEL_TWO_HAND)
	d["slot_name"] = ""
	if not body.is_empty():
		var key := ""
		for b in body:               # the most telling name: a two-handed slot's before "1Hand"
			if BODY_SLOTS.has(int(b)) and (key == "" or int(b) in [11, 12, 13]):
				key = BODY_SLOTS[int(b)][1]
		d.slot_name = _shown(_text(TEXT_SLOTS, key))
	# Classes: fUsableByClass[ePlayerClass] of the item AND of its type.
	var classes: Array = []
	var iu: Array = r.get("fUsableByClass", [])
	var tu: Array = t.get("fUsableByClass", [])
	for i in iu.size():
		if int(iu[i]) != 0 and (i >= tu.size() or int(tu[i]) != 0) and _class_at.has(i):
			classes.append(_class_at[i])
	d["classes"] = classes
	d["all_classes"] = classes.size() >= _class_at.size()
	# Kind: by the slots; a potion by the globals; the rest by ItemTypeDefinition.ePackSlot (the
	# bag's tab: 0 gear, 1 gems, 2 consumables, 4 keys, -1 currency; HYPOTHESIS from the types).
	var pack := int(t.get("ePackSlot", 0))
	var kind := "other"
	if held:
		kind = "weapon"
	elif slots.has(SLOT_OFF_HAND):
		kind = "offhand"
	elif slots.has(SLOT_RING_1) or slots.has(SLOT_AMULET):
		kind = "jewelry"
	elif not slots.is_empty():
		kind = "armor"
	elif _potion_types.has(type_sno):
		kind = "potion"
	elif pack == 2:
		kind = "consumable"
	elif pack == 1:
		kind = "gem"
	elif pack == -1:
		kind = "currency"
	d["kind"] = kind
	# Quality: ItemDefinition.eMagicType 1 legendary, 2 unique, 3 set, 4 mythic (checked on the
	# names of all 12,501 items). With 0 the quality is given when the item is made; dwFlags says
	# which it may be (ITEM_FLAG_*, hypothesis) and item() shows the lowest.
	d["qualities"] = _qualities(r)
	d["quality"] = d.qualities[0]
	d["quality_name"] = quality_name(d.quality, d.type_form)
	# Stack: nMaxStackSize (0 = one). Size: no record has a size; every item takes one cell of
	# the bag, as in the game (ours: rules "items.bag_cells_wide" / "items.bag_cells_high").
	d["stack"] = maxi(1, int(r.get("nMaxStackSize", 0)))
	d["size"] = Vector2i(Rules.whole("items.bag_cells_wide", 1), Rules.whole("items.bag_cells_high", 1))
	d["required_level"] = int(r.get("nExplicitRequiredLevel", 0))
	# The quality modifier ("IQM": GlobalData.arIQMSpecifiers by index; 2 is the "ancestral" one
	# by the conditions' names, 5 the mythic's) is given by the server when a thing drops; a
	# record may force one (eForcedItemQualityModifier, 0 on 11,944 of 12,501).
	# GlobalData.nMinimumIQMRequiredLevel [0, 60, 65, 70, 60, 60, 25] looks like the least
	# required level by modifier, but it does not agree with the rest (modifier 2 would ask 65
	# while its specifier's dwRequiredLevel is 70, and the mythic uniques, modifier 2 or 5, name
	# 35 themselves), so it is applied only under our rule "items.required_level_by_modifier"
	# (off), and only where the record names no level.
	var iqm := int(r.get("eForcedItemQualityModifier", 0))
	d["quality_modifier"] = iqm
	if d.required_level <= 0 and iqm > 0 and Rules.flag("items.required_level_by_modifier", false):
		var floors: Array = _content.get("nMinimumIQMRequiredLevel", [])
		if iqm < floors.size():
			d.required_level = int(floors[iqm])
	var label_list: Array = []
	for l in labels:
		label_list.append(int(l))
	d["labels"] = label_list
	# Sockets. What a gem does is its own record's (ptSocketedEffects, one effect per kind of
	# item). Which of them an item takes: its type's labels (Weapon, Armor, Jewelry), or the
	# item's eSocketTargetOverride when bOverrideSocketType is set. How many sockets a thing
	# may have is in no record (the attribute Sockets is given by the server): max_sockets().
	var target := -1
	if not slots.is_empty():
		if int(r.get("bOverrideSocketType", 0)) != 0:
			target = int(r.get("eSocketTargetOverride", 0))
		elif _has(labels, LABEL_WEAPON):
			target = 0
		elif _has(labels, LABEL_ARMOR):
			target = 1
		elif _has(labels, LABEL_JEWELRY):
			target = 2
		else:                            # ours: a focus or a totem takes what a weapon takes
			target = 0 if kind == "offhand" else (2 if kind == "jewelry" else 1)
	d["socket_target"] = target
	d["fixed_power"] = int(r.get("nFixedIPowerLevel", 0))
	# Price: nBaseCostCurrency of eCurrencyType (0 = gold); a vendor pays nSellCostOverride when
	# it is set, else GlobalData.flSellPricePercent of the price (ours: never below "items.sell_min"). HYPOTHESIS:
	# the game scales the price by item power and quality in code; that scale is not in the files.
	d["buy_value"] = int(r.get("nBaseCostCurrency", 0))
	d["currency"] = int(r.get("eCurrencyType", 0))
	var over := int(r.get("nSellCostOverride", 0))
	d["value"] = over if over > 0 else maxi(Rules.whole("items.sell_min", 1), int(floor(d.buy_value * float(_content.get("flSellPricePercent", 0.0)))))
	d["icon"] = _icon(r, 0, false)
	# What it is at the lowest power (level 1), values in the middle of their ranges.
	var power: int = d.fixed_power if d.fixed_power > 0 else level_power(1)
	_describe(d, r, t, 1, power, null)
	d["socket_effects"] = _socket_effects(r, power)
	return _keep(_items, sno, d)


func _qualities(r: Dictionary) -> Array:
	match int(r.get("eMagicType", 0)):
		1: return [QUALITY_LEGENDARY]
		2: return [QUALITY_UNIQUE]
		3: return [QUALITY_SET]
		4: return [QUALITY_MYTHIC]
	var f := int(r.get("dwFlags", 0))
	var out: Array = []
	if f & ITEM_FLAG_NORMAL: out.append(QUALITY_NORMAL)
	if f & ITEM_FLAG_MAGIC: out.append(QUALITY_MAGIC)
	if f & ITEM_FLAG_RARE: out.append(QUALITY_RARE)
	if out.is_empty():
		out.append(QUALITY_NORMAL)
	# ItemDefinition.eDisplayedQualityLevel (-1 on most): the quality level the item is shown
	# with (QUALITY_IQL), so that one comes first; 1,417 items of eMagicType 0 name one.
	var shown := int(r.get("eDisplayedQualityLevel", -1))
	if IQL_QUALITY.has(shown):
		var sq := int(IQL_QUALITY[shown])
		out.erase(sq)
		out.push_front(sq)
		return out
	if not Rules.flag("items.quality_by_forced_affixes", true):
		return out
	# Ours: a record with more forced affixes than its lowest quality holds
	# (GlobalData.arAffixCountPerQuality) is of the first quality that holds them: a quest's
	# amulet with one fixed line and only the "common" bit is shown as magic.
	var forced := (r.get("arForcedAffixes", []) as Array).size()
	var low := int(out[0])
	while low < QUALITY_RARE and _affix_count(low) - _temper_slots(low) < forced:
		low += 1
	if low != int(out[0]):
		var raised: Array = [low]
		for q in out:
			if int(q) > low:
				raised.append(q)
		out = raised
	return out


## The shown name of a quality: the string list ItemQuality. `form`: the mark of the noun it
## stands beside (item().type_form): the list has a text per form ("[ms]magiczny[fs]magiczna
## [ns]magiczne[p]magiczne"); without one, or one the text lacks, its first.
func quality_name(quality: int, form := "") -> String:
	var keys := ["Normal", "Magic", "Rare", "Legendary", "Unique", "Mythic", "Set"]
	return _shown(_text(TEXT_QUALITY, keys[clampi(quality, 0, keys.size() - 1)]), form)


## Item power of a thing made at `level`: LevelScaling.nRealItemPower of the row nLevel.
## HYPOTHESIS: the row also has nBaseItemPower (10 x level) and nLootItemPower (50 at level 1,
## 750 at 60); which of the three a drop takes is decided in code, so the field's name is our
## rule "items.power_field". (A lead, not applied: GlobalData.tIQLPowerRanges[quality level]
## .tDropRange is -40..40 for a plain thing, and nLootItemPower - 40 is nBaseItemPower at
## level 1 and nRealItemPower at level 2: a drop's power may be the loot power moved by a draw
## from that range, the draw's four parts weighted by nWeights.)
func level_power(level: int) -> int:
	if _levels.is_empty():
		return 0
	var keys := _levels.keys()
	keys.sort()
	return int(_levels[clampi(level, int(keys[0]), int(keys[-1]))].get(Rules.text("items.power_field", "nRealItemPower"), 0))


# The base numbers and the affixes of `d` at `power`. rng null: values in the middle.
func _describe(d: Dictionary, r: Dictionary, t: Dictionary, level: int, power: int, rng) -> void:
	var base := {}
	var affixes: Array = []
	var aspect := {}
	# Attack speed: ItemTypeDefinition.arInnateStatList {eAttribute, flBonus}; the attribute
	# Attacks_Per_Second_Total is 1 + Weapon_Speed_Percent_Bonus - Weapon_Speed_Percent_Reduction
	# (the table's own formula). Axe: bonus 0.1 -> 1.1; two-handed axe: reduction 0.1 -> 0.9.
	if d.kind == "weapon" or d.kind == "offhand":
		var up := 0.0
		var down := 0.0
		for st in t.get("arInnateStatList", []):
			var an := _attribute_name(int(st.get("eAttribute", -1)))
			if an == "Weapon_Speed_Percent_Bonus":
				up += float(st.get("flBonus", 0.0))
			elif an == "Weapon_Speed_Percent_Reduction":
				down += float(st.get("flBonus", 0.0))
		if d.kind == "weapon" or up != 0.0 or down != 0.0:
			base["speed"] = 1.0 + up - down
			# ours: one step of the "(Fast)" / "(Slow)" tags
			base["speed_step"] = int(round((up - down) / maxf(0.001, Rules.num("items.speed_step", 0.1))))
	# Armour. For a type with the label "Armor", ItemTypeDefinition.unk_cc5ef53 is its share of
	# a hero's armour: read on all 162 types it is chest 0.35, legs 0.25, helm 0.2, boots 0.1,
	# gloves 0.1 (1.0 in all), every shield 0.15. HYPOTHESIS for the other factor (the formula is in the game's code):
	# LevelScaling.nPlayerEstimatedArmor, the armour a hero of that level is expected to have.
	# (Types that are not armour carry the field's default 0.1: potions, class staves.)
	# The same holds for unk_c863a13 (ring 0.3, ring 0.3, amulet 0.4: 1.0) and
	# nPlayerEstimatedResistance; not applied here, a ring's resistance is its inherent affix.
	var share := float(t.get("unk_cc5ef53", 0.0))
	if share > 0.0 and _levels.has(level) and _has(t.get("arItemLabels", []), LABEL_ARMOR):
		base["armor"] = int(round(share * float(_levels[level].get("nPlayerEstimatedArmor", 0))))
	# The type's own affix (weapon damage): the affix of the pool whose flags ask for ALL its
	# labels and whose labels the type all carries. This build has no damage range or speed in
	# the item's record: "+N Weapon Damage" is the attribute Weapon_Damage_Min of that affix.
	# HYPOTHESIS: it is on every such item whatever its quality, beside the counted affixes.
	_read_pool()
	for a in _own:
		if _fits(a, t) and _in_power(a, power):
			var e := _affix_entry(a, "base", power, rng)
			affixes.append(e)
			for i in e.attributes.size():
				if e.attributes[i] == "Weapon_Damage_Min" and e.values[i] != null:
					# The type's unk_b2500f1 is its weight of damage per hit: on all 19 weapon
					# types weight x attacks per second is 0.45 for one hand and 0.9 for two
					# (axe 0.409 x 1.1, dagger 0.375 x 1.2, two-handed mace 1.0 x 0.9, bow
					# 0.818 x 1.1). unk_4811bbe is 0.2 on every type. HYPOTHESIS for both
					# (damage weight; spread of min and max): the first is borne out by that
					# product, the second is not (min = 0.8, max = 1.2 of the hit, the
					# 1 : 1.5 the game's weapons show). The curve the weight multiplies is in
					# the game's code, not in the records, so the weight is given as it is and
					# the damage stays the affix's own number. Without the type's spread:
					# GlobalData.flDefaultDamageVariance.
					var spread := float(t.get("unk_4811bbe", 0.0))
					if spread <= 0.0:
						spread = float(_content.get("flDefaultDamageVariance", 0.0))
					base["damage_weight"] = float(t.get("unk_b2500f1", 0.0))
					base["damage_spread"] = spread
					base["damage"] = float(e.values[i])
					base["damage_min"] = base.damage * (1.0 - spread)
					base["damage_max"] = base.damage * (1.0 + spread)
					if base.has("speed"):
						base["dps"] = base.damage * float(base.speed)
					# In life points. HYPOTHESIS, borne out over the whole of LevelScaling: the
					# affix's number is in the unit the level rows use for life, where 1 is
					# GlobalData.flHealthBase (a hero's life is flHPScalar of it, a monster's
					# flMonsterHPScalar). The weapon of each level's item power against that
					# level's flMonsterHPScalar: 1.0 against 0.4 at level 1, 2.0-3.3 against
					# 2.3 at 15, 5.3-8.8 against 10.4 at 30, 49-82 against 171 at 60, 104-173
					# against 414 at 100: the same order at every level, and a power's share
					# of it is called tHitpointScalar. So a hit of share 1 takes damage x
					# flHealthBase life (50 at level 1 against a monster's 20).
					var unit := float(_content.get("flHealthBase", 0.0))
					base["hit_min"] = float(base.damage_min) * unit
					base["hit_max"] = float(base.damage_max) * unit
	# The record's own affixes: arInherentAffixes (always there: a ring's resistance, a shield's
	# block) and arForcedAffixes (a unique's whole list, a legendary's power, a quest reward's
	# fixed line). A forced affix with AffixDefinition.eMagicType 1, 2, 4 is the item's power.
	for ref in r.get("arInherentAffixes", []):
		var a := _record(_ref(ref))
		if not a.is_empty():
			affixes.append(_affix_entry(a, "inherent", power, rng))
	for ref in r.get("arForcedAffixes", []):
		var a := _record(_ref(ref))
		if a.is_empty():
			continue
		var e := _affix_entry(a, "forced", power, rng, -1.0, _aspect_times(a, d))
		if int(a.get("eMagicType", 0)) != 0 and aspect.is_empty():
			e.kind = "aspect"
			aspect = {"sno": e.sno, "name": e.name, "text": e.text, "markup": e.markup}
		affixes.append(e)
	# A potion's numbers: ItemDefinition.ptAttributes {eAttribute, szAttributeFormula (a share of
	# life), szFlatAttribLevelFormula (a flat amount)}.
	for at in r.get("ptAttributes", []):
		var an := _attribute_name(int(at.get("eAttribute", -1)))
		if an == "":
			continue
		var v = _eval(String(at.get("szAttributeFormula", {}).get("formula", "")), power, _middle(), null)
		var fl = _eval(String(at.get("szFlatAttribLevelFormula", {}).get("formula", "")), power, _middle(), null)
		if not base.has("use"):
			base["use"] = {}
		base.use[an] = {"share": v, "flat": fl}
	d["base"] = base
	d["affixes"] = affixes
	d["aspect"] = aspect
	d["power"] = power
	# A text may count with the hero's numbers ("[(Owner.Weapon_Damage_Min_Total +
	# Owner.Weapon_Damage_Delta_Total) * 1.5] damage"): the plain text is written with them
	# here; the markup keeps the expression, for tooltip() to fill with the numbers of its day.
	var vars := _owner_vars(d)
	for e in affixes:
		if String(e.markup).contains("Owner."):
			e["text"] = GameText.plain(_fill(String(e.markup), vars))
	if not aspect.is_empty() and String(aspect.markup).contains("Owner."):
		aspect["text"] = GameText.plain(_fill(String(aspect.markup), vars))


## The hero's numbers the texts ask for as "Owner.<attribute>", for `owner`:
##   Weapon_Damage_Min_Total, Weapon_Damage_Delta_Total   the weapon held, in life points
##       (weapon_hit: base.hit_min and what hit_max adds). The attribute table's formulas:
##       Weapon_Damage_Min x Item_Durability_Effectiveness; OURS: things do not wear out here,
##       the effectiveness is 1. With no weapon held: `bare` (least, most), the caller's stand-in.
##   every plain attribute (no parameter) of the lines of the things worn, added up by its
##       name (HYPOTHESIS: the lines of several things add; "Main_Hand_Damage_Percent_Bonus").
##   "<name>_Total" of every name in `core` ({"Strength": 12.0, ...}: what the hero has of it
##       himself, without his things), by the attribute table's own formula: Strength_Total =
##       (Strength + Strength_Core + Plus_All_Stats + Core_Stats_Bonus_Strength) * (1 +
##       Strength_Percent_Bonus + All_Stats_Percent_Bonus), each from the lines worn.
##       The game's records do not say what a hero has of them: the class record
##       (PlayerClassDefinition) says only what each serves (arCoreStatBenefit), the level rows
##       have none, GlobalData.arWorldTiers[].ptPlayerAttributes are empty. So the caller gives
##       it, and without it the totals stay unknown.
## Not counted: attributes with a parameter ("Bonus_Percent_Per_Power#<power>"), those the game
## counts by a formula of its own ("Global_DeadlyStrikeChance") and what skills, paragon and
## buffs give.
func owner_numbers(worn: Array, weapon: Dictionary, bare := Vector2.ZERO, core := {}) -> Dictionary:
	var out := {}
	for thing in worn:
		if not (thing is Dictionary):
			continue
		for e in thing.get("affixes", []):
			var names: Array = e.get("attributes", [])
			var values: Array = e.get("values", [])
			for i in mini(names.size(), values.size()):
				var an := String(names[i])
				var known: Dictionary = _attributes.get(_attribute_ids.get(an, -0x10000000000), {})
				if an == "" or values[i] == null or String(known.get("param", "")) != "" or String(known.get("formula", "")) != "":
					continue
				out[an] = float(out.get(an, 0.0)) + float(values[i])
	var hit := weapon_hit(weapon)
	if hit.y <= 0.0:
		hit = bare
	out["Weapon_Damage_Min_Total"] = hit.x
	out["Weapon_Damage_Delta_Total"] = maxf(0.0, hit.y - hit.x)
	for k in core:
		var total = _attribute_total(String(k), float(core[k]), out)
		if total != null:
			out[String(k) + "_Total"] = total
	return out


# "<name>_Total" by its formula in the attribute table, `own` added to the lines' sum of the
# name itself; an attribute of the formula that no line gives is the table's default. Null when
# the table has no such formula or it asks for something not known here.
func _attribute_total(name: String, own: float, sums: Dictionary):
	var formula := String(_attributes.get(_attribute_ids.get(name + "_Total", -0x10000000000), {}).get("formula", "")).replace("`", "")
	if formula == "":
		return null
	var vars := {}
	for m in _rx("identifier", "[A-Za-z_][A-Za-z_0-9]*").search_all(formula):
		var an := m.get_string()
		if sums.has(an):
			vars[an.to_lower()] = float(sums[an])
		elif _attribute_ids.has(an):
			var def := String(_attributes[_attribute_ids[an]].get("default", ""))
			if def.is_valid_float():
				vars[an.to_lower()] = float(def)
	vars[name.to_lower()] = float(vars.get(name.to_lower(), 0.0)) + own
	return _eval(formula, 0, _middle(), null, vars)


# What "Owner.<attribute>" is for the texts of `d`: `owner`, and where it says nothing of the
# weapon's damage, the damage of `d` itself when it is a weapon (ours: the hero who would hold
# it). Weapon_Damage_Min_Total is the least of a hit and Weapon_Damage_Delta_Total what the
# most adds to it (the attribute table's formulas of those names).
func _owner_vars(d: Dictionary) -> Dictionary:
	var vars := {}
	var base: Dictionary = d.get("base", {})
	if base.has("damage_min") and base.has("damage_max") and Rules.flag("items.owner_is_weapon", true):
		vars["owner.weapon_damage_min_total"] = float(base.damage_min)
		vars["owner.weapon_damage_delta_total"] = float(base.damage_max) - float(base.damage_min)
	for k in owner:
		vars["owner." + String(k).to_lower()] = float(owner[k])
	return vars


# ======================================================================================
# An instance
# ======================================================================================

func roll(sno: int, level: int, seed: int, quality := -1, roll_version := ROLL_VERSION, power_at := 0) -> Dictionary:
	var it := item(sno)
	if it.is_empty():
		return {}
	var d: Dictionary = it.duplicate(true)
	var r: Dictionary = it.record
	var t := _record(int(it.type))
	d["record"] = r
	# The quality asked for, when the item may have it (item().qualities), else its lowest.
	var q: int = int(it.qualities[0])
	if quality >= 0 and it.qualities.has(quality):
		q = quality
	d["quality"] = q
	d["quality_name"] = quality_name(q, String(d.get("type_form", "")))
	d["level"] = level
	d["seed"] = seed
	# Power: ItemDefinition.nFixedIPowerLevel when set, else the level's (level_power).
	# `power_at` > 0: the power the thing has come to (upgrades).
	var power: int = int(it.fixed_power) if int(it.fixed_power) > 0 else level_power(level)
	if power_at > 0:
		power = power_at
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([sno, level, seed, q])
	_describe(d, r, t, level, power, rng)
	d["roll_version"] = roll_version
	# How many affixes: GlobalData.arAffixCountPerQuality by quality level: nine numbers
	# [0, 1, 2, 3, 4, 5, 5, 5, 5], as many as GlobalData.tIQLPowerRanges, and the same numbering
	# as eRequiredQualityLevel (the stash asks 5..8) and tMasterworkData.eMinIQL (3); the names
	# of the levels are in the game's code.
	# HYPOTHESIS that 0..3 are normal, magic, rare, legendary (eMinIQL 3 fits: legendary and
	# better can be masterworked) and that our unique and mythic take 4 and 5. The
	# record's forced plain affixes count among them; ItemDefinition.nForcedMaxAffixCount >= 0
	# caps the number. Uniques, sets and mythics have their whole list forced: nothing is rolled.
	# Corrected by the items' eDisplayedQualityLevel (QUALITY_IQL): magic is level 1, rare 3,
	# legendary 5, so the numbers are 1, 3 and 5: all the lines a thing may come to hold. Ours:
	# how many of them are left for the craftsman's tempering and so not rolled (rules
	# "items.temper_slots_*": 1 of a rare's 3, 2 of a legendary's 5; the game's own 2 and 3).
	var want := _affix_count(q) - _temper_slots(q)
	var cap := int(r.get("nForcedMaxAffixCount", -1))
	if cap >= 0:
		want = mini(want, cap)
	if q in [QUALITY_UNIQUE, QUALITY_SET, QUALITY_MYTHIC] or it.slots.is_empty():
		want = 0
	var have := 0
	var taken := {}
	for e in d.affixes:
		if e.kind == "forced":
			have += 1
		taken[e.sno] = true
		taken[e.key] = true
		_take_family(taken, _record(int(e.sno)))
	# Which: the pool's affixes (AFFIX_FLAGS_ROLLED, AffixDefinition.eMagicType 0, not
	# bIsTemperedAffix) that fit the type (arAllowedItemLabels against the type's arItemLabels),
	# whose nItemPowerMin..nItemPowerMax holds the power, whose dwAllowedQualityLevels has the
	# quality's bit (0 = any), and that some class able to use the item may have
	# (fAllowedForPlayerClass). Drawn by nWeight.
	# No two of one family: AffixDefinition.gbidAffixFamily (a row of the table AffixFamilyList).
	# HYPOTHESIS from the field's name and what the families hold among the pool: the four core
	# stats and their greater forms are one family, the damage of each element another, the
	# single resistances another, every "+ranks to a skill" line another (224 affixes); 43
	# affixes have no family. Ours besides: no two with the same first attribute and parameter
	# (a plain line and its greater form have no family in the records but are one line).
	var rolled: Array = []
	while have + rolled.size() < want:
		var pick := _pick_affix(r, t, power, q, taken, rng)
		if pick.is_empty():
			break
		# ROLL_VERSION 1: the values come from the item's own draw. 2: every rolled affix has a
		# seed of its own, its values come from that seed alone, and it may be a greater one.
		var e: Dictionary
		if roll_version >= 2:
			e = _seeded_entry(pick, "rolled", power, int(rng.randi() & 0x7fffffff))
			if _greater_allowed(power, q) and rng.randf() < Rules.num("items.greater_affix_chance", 0.1):
				e["is_greater_affix"] = true
		else:
			e = _affix_entry(pick, "rolled", power, rng)
		taken[e.sno] = true
		taken[e.key] = true
		_take_family(taken, pick)
		rolled.append(e)
	# In the tooltip's order: GlobalAffixData.arSortedAffixGroups, group by group.
	rolled.sort_custom(func(a, b): return int(a.order) < int(b.order))
	d.affixes.append_array(rolled)
	# The name. Magic: the affixes' Name_Prefix / Name_Suffix around the item's name; rare: two
	# texts, one of the item's lists and one of its affixes' (_rare_parts).
	# Ours: the order "prefix name suffix" (rule "items.magic_name") and the choice by the seed
	# (the game's are in code).
	# What the name was put together from stands on the thing as "name_parts" (OURS), so that a
	# save can name it again without the draw (to_save).
	if q == QUALITY_MAGIC and not rolled.is_empty():
		d["name"] = _magic_name(String(it.name), rolled, String(it.get("name_form", "")))
		d["name_parts"] = {"prefix": {"affix": int(rolled[0].sno)}}
		if rolled.size() > 1:
			d.name_parts["suffix"] = {"affix": int(rolled[-1].sno)}
	elif q == QUALITY_RARE:
		var both := _rare_parts(r, rolled, rng)
		var shown := _rare_name(both.prefix, both.suffix, String(it.get("name_form", "")))
		if shown != "":
			d["name"] = shown
			d["name_parts"] = both
	_apply_bonuses(d)
	return d


# The two texts of a rare thing's name, drawn: {prefix, suffix}, each {list, label}.
# ItemDefinition and AffixDefinition both have snoRareNamePrefixStringList and
# snoRareNameSuffixStringList. The item's two (one pair per kind of thing) hold nouns with one
# grammatical mark each ("[fs]Kopuła", "[ms]Rycerz"); the affixes' two (one pair for all) hold
# adjectives with a text per form ("[ms]Krwawy[fs]Krwawa...") and nouns in the genitive without
# a mark ("Uderzenia").
# HYPOTHESIS from those texts: a name has one noun of the item's and one text of an affix's:
# the affix's prefix before the item's suffix ("Krwawa Kopuła") or the item's prefix before the
# affix's suffix ("Rycerz Uderzenia"). Two of the item's stand side by side undeclined.
# Ours: how often the first of the two (rule "items.rare_name_adjective") and which affix gives
# its list (the first for the prefix, the last for the suffix, as for a magic thing). With no
# such affix both texts are the item's.
func _rare_parts(r: Dictionary, rolled: Array, rng: RandomNumberGenerator) -> Dictionary:
	var pre_list := _ref(r.get("snoRareNamePrefixStringList"))
	var suf_list := _ref(r.get("snoRareNameSuffixStringList"))
	var affix_pre := 0
	var affix_suf := 0
	for e in rolled:
		var a := _record(int(e.sno))
		if affix_pre <= 0:
			affix_pre = _ref(a.get("snoRareNamePrefixStringList"))
		var own := _ref(a.get("snoRareNameSuffixStringList"))
		if own > 0:
			affix_suf = own
	var adjective := rng.randf() < Rules.num("items.rare_name_adjective", 0.5)
	if affix_pre > 0 and suf_list > 0 and (adjective or affix_suf <= 0 or pre_list <= 0):
		pre_list = affix_pre
	elif affix_suf > 0 and pre_list > 0:
		suf_list = affix_suf
	return {"prefix": {"list": pre_list, "label": _one_label(pre_list, rng)},
		"suffix": {"list": suf_list, "label": _one_label(suf_list, rng)}}


# A rare thing's name from its two texts. The first takes the form of the noun it stands before,
# the second text's own mark; `form` (the thing's) when that has none.
func _rare_name(pre: Dictionary, suf: Dictionary, form := "") -> String:
	var a = _text(int(pre.get("list", 0)), String(pre.get("label", ""))) if pre.has("list") else ""
	var b = _text(int(suf.get("list", 0)), String(suf.get("label", ""))) if suf.has("list") else ""
	var noun := _form_of(b)
	return (_shown(a, noun if noun != "" else form) + " " + _shown(b)).strip_edges()


# A magic thing's name from its rolled lines ("" when it has none).
func _magic_name(plain: String, affixes: Array, form := "") -> String:
	var rolled: Array = []
	for e in affixes:
		if String(e.get("kind", "")) == "rolled":
			rolled.append(e)
	if rolled.is_empty():
		return ""
	var pre := _shown(storage.text(int(rolled[0].sno), "Name_Prefix"), form)
	var suf := _shown(storage.text(int(rolled[-1].sno), "Name_Suffix")) if rolled.size() > 1 else ""
	return Rules.text("items.magic_name", "{prefix} {name} {suffix}").replace("{prefix}", pre).replace("{name}", plain).replace("{suffix}", suf).strip_edges().replace("  ", " ")


# One affix for the thing, drawn by nWeight among the pool's that fit (the rules stand at roll());
# {} when none is left. `taken`: the records, lines and families the thing already has.
func _pick_affix(r: Dictionary, t: Dictionary, power: int, q: int, taken: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var cands := _fit_affixes(r, t, power, q, taken)
	var total := 0.0
	for a in cands:
		total += maxf(0.0, float(a.get("nWeight", 0)))
	if cands.is_empty() or total <= 0.0:
		return {}
	var at := rng.randf() * total
	var pick: Dictionary = cands[-1]
	for a in cands:
		at -= maxf(0.0, float(a.get("nWeight", 0)))
		if at < 0.0:
			pick = a
			break
	return pick


# The pool's affixes the thing may get now, in the pool's order (the one list _pick_affix draws
# from and enchant_choices shows).
func _fit_affixes(r: Dictionary, t: Dictionary, power: int, q: int, taken: Dictionary) -> Array:
	_read_pool()
	var bits := _class_bits(r, t)
	var one_line := Rules.flag("items.one_line_per_attribute", true)
	var textless := Rules.flag("items.roll_without_text", false)
	var iql := int(QUALITY_IQL.get(q, q))
	var cands: Array = []
	for a in _pool:
		if taken.has(int(a.sno)) or (one_line and taken.has(_affix_key(a))):
			continue
		if a.get("gbidAffixFamily") != null and taken.has("f:" + String(a.gbidAffixFamily)):
			continue
		if not _fits(a, t) or not _in_power(a, power):
			continue
		var mask := int(a.get("dwAllowedQualityLevels", 0))
		if mask != 0 and (mask & (1 << iql)) == 0:
			continue
		if (_bits(a.get("fAllowedForPlayerClass", [])) & bits) == 0:
			continue
		if not textless and not _has_text(a):   # ours: a line the tooltip cannot show is not rolled
			continue
		cands.append(a)
	return cands


# An affix whose values come from its own seed (OURS): the same seed and power give the same
# values.
func _seeded_entry(a: Dictionary, kind: String, power: int, aseed: int) -> Dictionary:
	var arng := RandomNumberGenerator.new()
	arng.seed = aseed
	var e := _affix_entry(a, kind, power, arng)
	e["seed"] = aseed
	return e


# GlobalData.arAffixCountPerQuality at the quality's level (QUALITY_IQL).
func _affix_count(q: int) -> int:
	var counts: Array = _content.get("arAffixCountPerQuality", [])
	var i := int(QUALITY_IQL.get(q, q))
	return int(counts[i]) if i >= 0 and i < counts.size() else 0


func _temper_slots(q: int) -> int:
	match q:
		QUALITY_MAGIC: return Rules.whole("items.temper_slots_magic", 0)
		QUALITY_RARE: return Rules.whole("items.temper_slots_rare", 1)
		QUALITY_LEGENDARY: return Rules.whole("items.temper_slots_legendary", 2)
	return 0


# Where a value shown without a roll stands in its range (ours: the middle).
func _middle() -> float:
	return clampf(Rules.num("items.shown_roll", 0.5), 0.0, 1.0)


func _take_family(taken: Dictionary, a: Dictionary) -> void:
	if a.get("gbidAffixFamily") != null:
		taken["f:" + String(a.gbidAffixFamily)] = true


# The label of one text of a string list, drawn.
func _one_label(list: int, rng: RandomNumberGenerator) -> String:
	if list <= 0:
		return ""
	var tx := _list(list)
	if tx.is_empty():
		return ""
	var keys := tx.keys()
	keys.sort()
	return String(keys[rng.randi_range(0, keys.size() - 1)])


func sell_value(instance: Dictionary) -> int:
	return int(instance.get("value", 0))


func buy_value(instance: Dictionary) -> int:
	return int(instance.get("buy_value", 0))


## A weapon's damage in life points, (least, most): base.hit_min / hit_max (see _describe).
func weapon_hit(instance: Dictionary) -> Vector2:
	var base: Dictionary = instance.get("base", {})
	if not base.has("hit_min"):
		return Vector2.ZERO
	return Vector2(float(base.hit_min), float(base.hit_max))


# ======================================================================================
# Sockets and gems
# ======================================================================================

# The effects of a thing put in a socket: ItemDefinition.ptSocketedEffects[] {eSocketTarget,
# ptAttributes[] {eAttribute, nParam, szAttributeFormula}, tStringLabel}. The line's text is
# the entry of the string list AttributeDescriptions whose label hashes to tStringLabel (a
# ruby's: "Gem_DamageType_HolyFire_Bonus", "Strength", "Resistance#Fire_Gem"), {VALUE} the
# formula's value.
func _socket_effects(r: Dictionary, power: int) -> Array:
	var out: Array = []
	for se in r.get("ptSocketedEffects", []):
		var names: Array = []
		var values: Array = []
		for at in se.get("ptAttributes", []):
			names.append(_attribute_name(int(at.get("eAttribute", -1))))
			values.append(_eval(String(at.get("szAttributeFormula", {}).get("formula", "")), power, _middle(), null))
		var tx := _text_by_hash(TEXT_ATTRIBUTES, int(se.get("tStringLabel", 0)))
		if tx == "" and not names.is_empty() and String(names[0]) != "":
			tx = _attribute_text(String(names[0]), "")
		if not values.is_empty():
			for m in _rx("value", "(?i)\\{value(\\d?)\\}").search_all(tx):
				tx = tx.replace(m.get_string(), _num(values[0]))
		var target := int(se.get("eSocketTarget", -1))
		var names_of: Array = SOCKET_TARGETS.get(target, ["", ""])
		var markup := _fill(tx)
		out.append({"target": target, "kind": String(names_of[0]), "name": _shown(_text(TEXT_LABELS, String(names_of[1]))),
			"attributes": names, "values": values, "markup": markup, "text": GameText.plain(markup)})
	return out


# The text of a string list by its label's hash (the game's GBID hash of the lower-cased label).
func _text_by_hash(list: int, h: int) -> String:
	if h == 0:
		return ""
	var key := "hash:%d" % list
	var by = _kept(_records, key)
	if by == null:
		by = {}
		for label in _list(list):
			by[GameText.token_hash(String(label))] = label
		by = _keep(_records, key, by)
	return _text(list, String((by as Dictionary).get(h & 0xFFFFFFFF, "")))


## What a gem gives an item of the kind `target` (item().socket_target), {} when nothing.
func gem_effect(gem_sno: int, target: int) -> Dictionary:
	for ef in item(gem_sno).get("socket_effects", []):
		if int(ef.target) == target:
			return ef
	return {}


## The most sockets an item may have. NOT IN THE RECORDS (no field of the item or its type
## holds it; the attribute Sockets is the server's). OURS, rules "items.sockets_*": the game's
## own numbers as remembered: 1 on a helm, a one-handed weapon, an off-hand thing and jewelry,
## 2 on chest armour, legs and a two-handed weapon, none on gloves and boots.
func max_sockets(it: Dictionary) -> int:
	if int(it.get("socket_target", -1)) < 0:
		return 0
	match String(it.get("slot", "")):
		SLOT_HELM: return Rules.whole("items.sockets_helm", 1)
		SLOT_CHEST: return Rules.whole("items.sockets_chest", 2)
		SLOT_LEGS: return Rules.whole("items.sockets_legs", 2)
		SLOT_GLOVES: return Rules.whole("items.sockets_gloves", 0)
		SLOT_BOOTS: return Rules.whole("items.sockets_boots", 0)
		SLOT_MAIN_HAND: return Rules.whole("items.sockets_two_handed", 2) if bool(it.get("two_handed", false)) else Rules.whole("items.sockets_weapon", 1)
		SLOT_OFF_HAND: return Rules.whole("items.sockets_off_hand", 1)
	return Rules.whole("items.sockets_jewelry", 1)


## One more socket on the instance (the jeweler's work); false when it holds its most.
func add_socket(instance: Dictionary) -> bool:
	var n := int(instance.get("sockets", 0))
	if n >= max_sockets(instance):
		return false
	instance["sockets"] = n + 1
	var gems: Array = instance.get("gems", [])
	while gems.size() < n + 1:
		gems.append(0)
	instance["gems"] = gems
	return true


## Puts a gem in the socket `index`; false when there is no such free socket or the thing has
## no effect for this kind of item.
func set_gem(instance: Dictionary, index: int, gem_sno: int) -> bool:
	var gems: Array = instance.get("gems", [])
	while gems.size() < int(instance.get("sockets", 0)):
		gems.append(0)
	if index < 0 or index >= int(instance.get("sockets", 0)) or int(gems[index]) != 0:
		return false
	if gem_effect(gem_sno, int(instance.get("socket_target", -1))).is_empty():
		return false
	gems[index] = gem_sno
	instance["gems"] = gems
	return true


## Takes the gem out of the socket `index`: its SNO, 0 when the socket was empty.
func take_gem(instance: Dictionary, index: int) -> int:
	var gems: Array = instance.get("gems", [])
	if index < 0 or index >= gems.size():
		return 0
	var g := int(gems[index])
	gems[index] = 0
	return g


# ======================================================================================
# Aspects (legendary powers put on a thing by a craftsman)
# ======================================================================================

## Every aspect: AspectDefinition {snoAffix: the legendary affix it puts on a thing,
## hIconOverride: its picture's handle}. 608 records.
func aspects() -> Array:
	if _aspect_list == null:
		_read_aspects()
	return _aspect_list


# The powers and their affixes' records, kept apart from the other records so that the worker
# may read them (index_step) while the game uses the rest.
func _read_aspects() -> void:
	_index_lock.lock()
	if _aspect_list == null:
		var out: Array = []
		var affixes := {}
		for en in storage.toc_entries(GROUP_ASPECTS):
			var text: String = storage.record_json(int(en.id))
			var a := _cut_int(text, "\"snoAffix\":{\"sno\":")
			if a > 0:
				out.append({"sno": int(en.id), "affix": a, "icon": _cut_int(text, "\"hIconOverride\":")})
				var r := _json(a)
				if not r.is_empty():
					r["sno"] = a
					r["name"] = String(storage.sno_info(a).get("name", ""))
					affixes[a] = r
		_aspect_affixes = affixes
		_aspect_list = out
	_index_lock.unlock()


## Whether the power may be put on the item, by the affix's own fields as for any affix:
## arAllowedItemLabels against the type's labels, fAllowedForPlayerClass against who may use
## the item, nItemPowerMin..nItemPowerMax against an instance's power (legendary_barb_001: a
## weapon, gloves, a ring or an amulet of a barbarian, from power 391).
func aspect_fits(affix_sno: int, it: Dictionary) -> bool:
	var a: Dictionary = _aspect_affixes[affix_sno] if _aspect_affixes.has(affix_sno) else _record(affix_sno)
	if a.is_empty() or int(a.get("eMagicType", 0)) == 0 or (it.get("slots", []) as Array).is_empty():
		return false
	var t := _record(int(it.get("type", 0)))
	if not _fits(a, t) or (_bits(a.get("fAllowedForPlayerClass", [])) & _class_bits(it.get("record", {}), t)) == 0:
		return false
	return not it.has("seed") or _in_power(a, int(it.get("power", 0)))


## Puts the power on the instance in place of the one it has; the thing becomes legendary (the
## affix's dwAllowedQualityLevels is that level's bit). False when it does not fit or the
## thing's powers are its record's own (unique, set, mythic). The save keeps it.
func imprint(instance: Dictionary, affix_sno: int, seed: int) -> bool:
	if int(instance.get("quality", 0)) in [QUALITY_UNIQUE, QUALITY_SET, QUALITY_MYTHIC] or not aspect_fits(affix_sno, instance):
		return false
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([affix_sno, seed])
	var a := _record(affix_sno)
	var e := _affix_entry(a, "aspect", int(instance.get("power", 0)), rng, -1.0, _aspect_times(a, instance))
	var list: Array = []
	for old in instance.get("affixes", []):
		if String(old.kind) != "aspect":
			list.append(old)
	list.append(e)
	instance["affixes"] = list
	_set_aspect(instance, e)
	return true


var _rank_asked := -1    # aspect_ranks(): the rank CurrentLegendaryRank() gives while it counts

## A power's line by its rank, for the codex of powers: AffixDefinition.arMaxLegendaryRanks and
## the line counted by the same code as on a thing (_affix_entry), with the formulas'
## CurrentLegendaryRank() at rank 1 and at the highest rank. `thing`: an instance or an item()
## (its power counts where a formula asks for it, else `power`). The result, in the shape of
## enchant_choices():
##   sno, name            the affix record and its name
##   ranks                arMaxLegendaryRanks as written (seven numbers)
##   max_rank, max_rank_by   the highest rank taken and how: "quality_modifier" (HYPOTHESIS: the
##                        list is counted by the thing's quality modifier, as the only lists of
##                        seven among the globals are, GlobalData.nMinimumIQMRequiredLevel and
##                        snoItemButtonOverlay; rule "items.max_rank_by_quality_modifier") or
##                        "greatest" (the list's greatest number: no thing given, the rule off,
##                        or the thing's place holds 0)
##   by_rank              whether any value asks for the rank (else every rank reads the same)
##   text_min, text_max   the line at rank 1 and at max_rank; markup_min, markup_max with the
##                        game's colour tags
##   text, markup         one line with the range (_range_line, rule "items.range_format")
##   min, max; lows, highs   the first value's and every value's numbers at the two ranks
##   attributes           the attributes' names
##   codex_text, codex_markup, codex_text_min, codex_text_max, codex_markup_min,
##   codex_markup_max     the same lines in the codex's wording (the affix's text "CodexDesc");
##                        codex_own false: the power has none and these equal the plain ones
## OURS, rule "items.codex_roll" (0): the part between a random value's ends the codex shows.
## {} when the record is not a power's (eMagicType 0).
func aspect_ranks(affix_sno: int, thing := {}, power := 0) -> Dictionary:
	var a: Dictionary = _aspect_affixes[affix_sno] if _aspect_affixes.has(affix_sno) else _record(affix_sno)
	if a.is_empty() or int(a.get("eMagicType", 0)) == 0:
		return {}
	var ranks: Array = []
	var top := 0
	for n in a.get("arMaxLegendaryRanks", []):
		ranks.append(int(n))
		top = maxi(top, int(n))
	var by := "greatest"
	var qm := int(thing.get("quality_modifier", -1))
	if Rules.flag("items.max_rank_by_quality_modifier", true) and qm >= 0 and qm < ranks.size() and int(ranks[qm]) > 0:
		top = int(ranks[qm])
		by = "quality_modifier"
	top = maxi(top, 1)
	if thing.has("power") or thing.has("level"):
		power = _power_of(thing)
	if power <= 0:
		power = level_power(1)
	var at := clampf(Rules.num("items.codex_roll", 0.0), 0.0, 1.0)
	var times := _aspect_times(a, thing)
	_rank_asked = 1
	var lo := _affix_entry(a, "aspect", power, null, at, times)
	_rank_asked = top
	var hi := _affix_entry(a, "aspect", power, null, at, times)
	_rank_asked = -1
	var asks := false
	for ia in a.get("ptItemAffixAttributes", []):
		var s: Dictionary = ia.get("tAttribute", {})
		if String(s.get("szAttributeFormula", {}).get("formula", "")).to_lower().contains("currentlegendaryrank"):
			asks = true
		for rg in _formula_row(s.get("gbidFormula")).get("arRanges", []):
			if String(rg.get("tFormula", {}).get("formula", "")).to_lower().contains("currentlegendaryrank"):
				asks = true
	# A power's text may count with the hero's numbers ("[(Owner.Weapon_Damage_Min_Total +
	# Owner.Weapon_Damage_Delta_Total) * Affix_Value_1] damage"): filled as on a thing, with
	# `owner` and the thing's own damage when it is a weapon (_owner_vars); what is not known
	# stays as written, and such a line reads the same at every rank.
	var vars := _owner_vars(thing)
	var m_lo := _fill(String(lo.markup), vars)
	var m_hi := _fill(String(hi.markup), vars)
	var t_lo := GameText.plain(m_lo)
	var t_hi := GameText.plain(m_hi)
	var out := {"sno": affix_sno, "name": lo.name, "ranks": ranks.duplicate(), "max_rank": top, "max_rank_by": by, "by_rank": asks,
		"min": lo.value, "max": hi.value, "lows": lo.values, "highs": hi.values, "attributes": lo.attributes,
		"text_min": t_lo, "text_max": t_hi, "markup_min": m_lo, "markup_max": m_hi,
		"text": _range_line(t_lo, t_hi), "markup": _range_line(m_lo, m_hi)}
	# the codex's own wording (the affix's text "CodexDesc") with the same values; a power
	# without one reads in the codex as on a thing
	var c_lo := m_lo
	var c_hi := m_hi
	out["codex_own"] = String(storage.text(affix_sno, "CodexDesc")) != ""
	if out.codex_own:
		var params: Array = []
		for ia in a.get("ptItemAffixAttributes", []):
			params.append(int((ia.get("tAttribute", {}) as Dictionary).get("nParam", -1)))
		c_lo = _fill(_affix_markup(a, lo.attributes, params, lo.values, "CodexDesc"), vars)
		c_hi = _fill(_affix_markup(a, hi.attributes, params, hi.values, "CodexDesc"), vars)
	out["codex_markup_min"] = c_lo
	out["codex_markup_max"] = c_hi
	out["codex_text_min"] = GameText.plain(c_lo)
	out["codex_text_max"] = GameText.plain(c_hi)
	out["codex_markup"] = _range_line(c_lo, c_hi)
	out["codex_text"] = _range_line(String(out.codex_text_min), String(out.codex_text_max))
	return out


func _set_aspect(instance: Dictionary, e: Dictionary) -> void:
	if not instance.has("rolled_quality"):
		instance["rolled_quality"] = int(instance.get("quality", 0))
	instance["imprinted"] = int(e.sno)
	instance["aspect"] = {"sno": e.sno, "name": e.name, "text": e.text, "markup": e.markup}
	instance["quality"] = QUALITY_LEGENDARY
	instance["quality_name"] = quality_name(QUALITY_LEGENDARY, String(instance.get("type_form", "")))


# ======================================================================================
# Affixes
# ======================================================================================

# The affixes an item may roll and the types' own ones, read once: only the 2,084 records named
# by GlobalAffixData.arSortedAffixGroups[].arSortedAffixes (the tooltip's order) are looked at;
# all affixes with the pool's flags are among them (checked on the whole group 104).
## The one-off reads done ahead, for a loading screen; without it the first item() pays them
## (measured: the storage's first text of a record 1.0 s, the picture frames 1.1 s when no SwUi
## was given, the first formula row 0.4 s, the affix pool 0.2 s). With `index` also the list of
## all items (the first starting_items() and items_of_type() need it; several seconds).
func warm_up(index := false) -> void:
	_read_pool()
	_frames()
	if not _own.is_empty():              # one affix whole: its texts and its formula's row
		_affix_entry(_own[0], "base", level_power(1), null)
	if index:
		_read_index()


# The picture frames (SwUi), made when the game gave none.
func _frames():
	if ui == null and ClassDB.class_exists("SwUi"):
		var made = ClassDB.instantiate("SwUi")
		made.build_frames(storage)
		ui = made                            # whole, for the other thread
	return ui


func _read_pool() -> void:
	if _pool_ready:
		return
	_pool_lock.lock()
	if not _pool_ready:
		_read_pool_records()
		_pool_ready = true
	_pool_lock.unlock()


var _pool_lock := Mutex.new()
func _read_pool_records() -> void:
	var off := AFFIX_FLAG_OFF | (0 if Rules.flag("items.roll_given_affixes", false) else AFFIX_FLAG_GIVEN)
	var n := 0
	for g in _global(GLOBAL_AFFIXES).get("arSortedAffixGroups", []):
		for ref in g.get("arSortedAffixes", []):
			var sno := _ref(ref)
			if sno <= 0 or _order.has(sno):
				continue
			_order[sno] = n
			n += 1
			# The fields that decide are cut from the record's text; only the few hundred of
			# the pool are parsed whole (parsing all 2,084 held the first item() for seconds).
			var text: String = storage.record_json(sno)
			if text == "" or _cut_int(text, "\"eMagicType\":") != 0 or _cut_int(text, "\"bIsTemperedAffix\":") != 0:
				continue
			var f := _cut_int(text, "\"dwFlags\":")
			if f < 0 or (f & AFFIX_FLAGS_ROLLED) != AFFIX_FLAGS_ROLLED or (f & off) != 0:
				continue
			var a := _record(sno)
			if a.is_empty():
				continue
			if f & AFFIX_FLAG_ALL_LABELS:
				_own.append(a)
			else:
				_pool.append(a)


# Label rule (checked on the whole set): an affix fits a type when ANY of its arAllowedItemLabels
# is among the type's arItemLabels; with AFFIX_FLAG_ALL_LABELS the type must carry ALL of them
# ([8, 1] = 1-Hand and Axe: the one-handed axe's own damage affix and no other type's).
func _fits(a: Dictionary, t: Dictionary) -> bool:
	var want: Array = a.get("arAllowedItemLabels", [])
	var got: Array = t.get("arItemLabels", [])
	if want.is_empty():
		return false
	var all := (int(a.get("dwFlags", 0)) & AFFIX_FLAG_ALL_LABELS) != 0
	for l in want:
		var there := _has(got, int(l))
		if there and not all:
			return true
		if not there and all:
			return false
	return all


# Whether the affix has a text of its own or one of its attributes has a description.
func _has_text(a: Dictionary) -> bool:
	if not a.has("has_text"):
		var yes := String(storage.text(int(a.sno), "Desc")) != ""
		for ia in a.get("ptItemAffixAttributes", []):
			var an := _attribute_name(int(ia.get("tAttribute", {}).get("eAttribute", -1)))
			if an != "" and _attribute_text(an, "") != "":
				yes = true
		a["has_text"] = yes
	return bool(a.has_text)


func _in_power(a: Dictionary, power: int) -> bool:
	return power >= int(a.get("nItemPowerMin", 0)) and power <= int(a.get("nItemPowerMax", 1 << 30))


func _affix_key(a: Dictionary) -> String:
	var at: Array = a.get("ptItemAffixAttributes", [])
	if at.is_empty():
		return "a%d" % int(a.sno)
	var s: Dictionary = at[0].get("tAttribute", {})
	return "%d:%d" % [int(s.get("eAttribute", -1)), int(s.get("nParam", -1))]


# One affix on an item of `power`: {sno, name, kind, text, markup, value, min, max, values,
# attributes, order, key}. Each of AffixDefinition.ptItemAffixAttributes[].tAttribute gives one
# value: gbidFormula names a row of the balance table AttributeFormulas, whose arRanges entry
# with the greatest nItemPowerRangeStart <= power gives tFormula (and tValueRange, its bounds);
# with no gbidFormula the value is szAttributeFormula. min and max are the formula with its
# random parts at their ends; value is the roll (rng) or the middle (no rng).
# How many times an aspect's numbers count on a thing: GlobalData.flLegendaryAffixTwoHandBonus 1 (twice) on a two-handed
# weapon, flLegendaryAffixAmuletBonus 0.5 (half more) on an amulet. Of a legendary power alone (AffixDefinition.eMagicType
# 1): a unique's stands on its own thing. HYPOTHESIS: of its rolled numbers, not of arStaticValues.
func _aspect_times(a: Dictionary, thing: Dictionary) -> float:
	if int(a.get("eMagicType", 0)) != 1:
		return 1.0
	if bool(thing.get("two_handed", false)):
		return 1.0 + float(_content.get("flLegendaryAffixTwoHandBonus", 0.0))
	if (thing.get("slots", []) as Array).has(SLOT_AMULET):
		return 1.0 + float(_content.get("flLegendaryAffixAmuletBonus", 0.0))
	return 1.0


func _affix_entry(a: Dictionary, kind: String, power: int, rng, at := -1.0, times := 1.0) -> Dictionary:
	var sno := int(a.sno)
	var e := {"sno": sno, "kind": kind, "order": int(_order.get(sno, 1 << 20)), "key": _affix_key(a)}
	e["name"] = _shown(storage.text(sno, "Name"))
	if e.name == "":
		e.name = String(a.get("name", ""))
	var values: Array = []
	var lows: Array = []
	var highs: Array = []
	var names: Array = []
	var params: Array = []
	var flats: Array = []
	var any_flat := false
	var shared: float = rng.randf() if rng != null else (at if at >= 0.0 else _middle())
	for ia in a.get("ptItemAffixAttributes", []):
		var s: Dictionary = ia.get("tAttribute", {})
		var formula := String(s.get("szAttributeFormula", {}).get("formula", ""))
		var bounds: Array = []
		var row := _formula_row(s.get("gbidFormula"))
		var best := -1
		for rg in row.get("arRanges", []):
			var from := int(rg.get("nItemPowerRangeStart", 0))
			if from <= power and from >= best:
				best = from
				formula = String(rg.get("tFormula", {}).get("formula", ""))
				bounds = rg.get("tValueRange", [])
		var lo = _eval(formula, power, 0.0, null)
		var hi = _eval(formula, power, 1.0, null)
		var v = _eval(formula, power, shared, rng)   # no rng: the step in the middle
		if lo != null and hi != null:
			if lo > hi:
				var sw = lo
				lo = hi
				hi = sw
			if v == null:
				v = (lo + hi) * 0.5
				if _attributes.get(int(s.get("eAttribute", -1)), {}).get("type", "") == "int":
					v = round(v)
			if bounds.size() == 2 and float(bounds[1]) > float(bounds[0]):
				lo = clampf(lo, float(bounds[0]), float(bounds[1]))
				hi = clampf(hi, float(bounds[0]), float(bounds[1]))
				v = clampf(v, float(bounds[0]), float(bounds[1]))
		if times != 1.0:
			v = v * times if v != null else null
			lo = lo * times if lo != null else null
			hi = hi * times if hi != null else null
		values.append(v)
		lows.append(lo)
		highs.append(hi)
		names.append(_attribute_name(int(s.get("eAttribute", -1))))
		params.append(int(s.get("nParam", -1)))
		var flat := String(s.get("szFlatAttribLevelFormula", {}).get("formula", ""))
		flats.append("" if flat == "0" else flat)
		any_flat = any_flat or (flat != "" and flat != "0")
	# tAttribute.szFlatAttribLevelFormula ("78", "55", "Min(78,ExpectedLevelForIPower())": 310
	# attribute lines of the affixes carry one; their values are small shares, 0.1 for plain
	# Life, 0.22 for a tempered heal). Kept as written, one per value ("" = none). HYPOTHESIS,
	# not applied: the shown number is the value times an amount of the level the formula gives.
	if any_flat:
		e["flat_levels"] = flats
	e["values"] = values
	e["attributes"] = names
	e["params"] = params   # beside them: an element, a skill, ... (-1: none)
	e["value"] = values[0] if not values.is_empty() else null
	e["min"] = lows[0] if not lows.is_empty() else null
	e["max"] = highs[0] if not highs.is_empty() else null
	e["markup"] = _affix_markup(a, names, params, values)
	e["text"] = GameText.plain(e.markup)
	return e


# The text of an affix, values filled in, the game's colour tags kept.
#   A power (legendary, unique): the affix's own text "Desc" (string list Affix_<name>), where
#   Affix_Value_1 / Affix_Value_2 are its attributes of those names and Affix."Static Value N"
#   is AffixDefinition.arStaticValues[N].
#   A plain affix: one line per attribute, the text of the string list AttributeDescriptions
#   whose label is the attribute's name, or "<name>#<parameter>" when there is one for that
#   parameter (an element, a skill). {VALUE} is the value; with a parameter {VALUE1} is the
#   parameter's shown name and {VALUE2} the value.
# `label`: the affix's text taken ("Desc"; a power has "CodexDesc" too, the codex's wording).
func _affix_markup(a: Dictionary, names: Array, params: Array, values: Array, label := "Desc") -> String:
	var sno := int(a.sno)
	var desc := String(storage.text(sno, label))
	if desc != "":
		var by_name := {}
		for i in names.size():
			by_name[String(names[i]).to_lower()] = values[i]
		var statics: Array = a.get("arStaticValues", [])
		for m in _rx("static", "Affix\\.\"Static Value\\s+(\\d+)\\s*\"?").search_all(desc):
			var k := int(m.get_string(1))
			desc = desc.replace(m.get_string(), _num(statics[k]) if k < statics.size() else "?")
		# the affix's own values by their attributes' names: Affix_Value_1, Affix_Value_2 and the
		# flat ones (Affix_Flat_Value_1, ..._Unscaled_By_Player_Health: attributes 1176-1179)
		for m in _rx("affix_value", "(?i)Affix_(?:Flat_)?Value_\\d+(?:_Unscaled_By_Player_Health)?").search_all(desc):
			desc = desc.replace(m.get_string(), _num(by_name.get(m.get_string().to_lower())))
		return _fill(desc)
	var lines := PackedStringArray()
	for i in names.size():
		var an := String(names[i])
		if an == "":
			continue
		var shown := ""
		var pkey := ""
		var p := int(params[i])
		var kind := String(_attributes.get(_attribute_ids.get(an, -1), {}).get("param", ""))
		if p != -1 and kind != "":
			if kind.begins_with("Skill Tag") or kind.begins_with("GBID"):
				# a balance row by its GBID (a record writes it as a signed number): a row of
				# the table SkillTags. Its shown name: the string list SkillTags, label
				# "<row name>_TagName" (Skill_Primary_Core -> "Core", Skill_Divine ->
				# "Judicator"; 337 such labels). Ours: the row's name when the list has none.
				pkey = String(_formula_row("0x%08x" % (p & 0xFFFFFFFF)).get("tHeader", {}).get("szName", ""))
				shown = _shown(_text(TEXT_SKILL_TAGS, pkey + "_TagName"))
				if shown == "":
					shown = pkey
			elif kind.begins_with("Element") or kind.begins_with("Damage"):
				pkey = String(ELEMENTS.get(p, ""))
				shown = _shown(_text(TEXT_TOOLTIPS, ELEMENT_KEY % pkey))
			elif kind.begins_with("Resource"):
				pkey = String(RESOURCES.get(p, ""))
				shown = _shown(_text(TEXT_TOOLTIPS, RESOURCE_KEY % pkey))
			else:                        # a record: a skill's power, a class, ...
				pkey = String(storage.sno_info(p).get("name", ""))
				shown = _shown(storage.text(p, "name"))
				if shown == "":
					shown = _shown(storage.text(p, "Name"))
		var tx := _attribute_text(an, pkey)
		if tx == "":
			continue
		for m in _rx("value", "(?i)\\{value(\\d?)\\}").search_all(tx):
			var which := m.get_string(1)
			# {VALUE1} is the parameter's name only where there is a parameter: a text of an
			# attribute without one writes its value so ("[{VALUE1}*100|1%|] Cooldown Reduction")
			tx = tx.replace(m.get_string(), shown if which == "1" and pkey != "" else _num(values[i]))
		# a closing brace too many in the text itself ("[{VALUE}*100}|1%|]", the Polish
		# Overpower_Damage_Bonus_Per_Stack) goes
		tx = _rx("odd_brace", "(\\[[^\\[\\]{}|]*)\\}(\\|)").sub(tx, "$1$2", true)
		lines.append(tx)
	return _fill("\n".join(lines))


# The game's [expression|format|] and [expression] written out, when the expression is all
# numbers by now (GameText fills only the first form, and writes whole numbers as "17,0").
# The format: a digit is the count of decimals, "%" is written after, "x" before; "+" and "~"
# give the sign and "~" a whole number. HYPOTHESIS from the texts ("[{VALUE}|~|] Strength" is
# the game's "+17 Strength"). Ours: with no digit up to two decimals; the decimal comma.
# The text of an attribute: AttributeDescriptions "<name>#<parameter>", else "<name>". Ours,
# for an attribute with no text of its own: the text of the attribute whose name is this one's
# beginning (Flat_Hitpoints_On_Hit_Unscaled_By_Player_Health has none and is shown as
# Flat_Hitpoints_On_Hit, "+N Life On Hit"; so are the 7 such affixes of the pool).
func _attribute_text(an: String, pkey: String) -> String:
	var tx := ""
	if pkey != "":
		tx = _text(TEXT_ATTRIBUTES, an + "#" + pkey)
	if tx == "":
		tx = _text(TEXT_ATTRIBUTES, an)
	var short := an
	while tx == "" and short.contains("_") and Rules.flag("items.text_of_shorter_attribute", true):
		short = short.substr(0, short.rfind("_"))
		if _attribute_ids.has(short):
			tx = _text(TEXT_ATTRIBUTES, short)
	return tx


func _fill(markup: String, vars := {}) -> String:
	var out := markup
	var decimals := Rules.whole("items.text_decimals", 2)
	var mark := Rules.text("items.decimal_mark", ",")
	for m in _rx("bracket", "\\[([^\\[\\]|{}]+)(?:\\|([^|\\[\\]]*)\\|)?\\]").search_all(markup):
		var v = _eval(m.get_string(1), 0, _middle(), null, vars)
		if v == null:
			continue
		var fmt := m.get_string(2)
		var digit := _rx("digit", "\\d").search(fmt)
		var txt := ""
		if fmt.contains("~"):
			txt = str(int(round(v)))
		else:
			txt = String.num(v, int(digit.get_string()) if digit != null else decimals)
			if txt.contains("."):
				txt = txt.rstrip("0").rstrip(".")
		txt = txt.replace(".", mark)
		if (fmt.contains("+") or fmt.contains("~")) and v >= 0.0:
			txt = "+" + txt
		if fmt.contains("x"):
			txt = "x" + txt
		if fmt.contains("%"):
			txt += "%"
		out = out.replace(m.get_string(), txt)
	return out


func _num(v) -> String:
	if v == null:
		return "?"
	var f := float(v)
	return str(int(f)) if f == floor(f) and absf(f) < 1e9 else String.num(f, 6).rstrip("0").rstrip(".")


func _formula_row(gbid) -> Dictionary:
	if gbid == null:
		return {}
	var key := String(gbid) if gbid is String else "0x%08x" % int(gbid)
	if key == "" or key == "0x00000000" or key == "0xffffffff":
		return {}
	var had = _kept(_records, key)
	if had != null:
		return had
	var text: String = storage.balance_row_json(key)
	var row = JSON.parse_string(text) if text != "" else null
	return _keep(_records, key, row if row is Dictionary else {})


# ======================================================================================
# Formulas
# ======================================================================================

# The value of a formula of the game for an item of `power`. `at` in 0..1 places every random
# part between its ends (0 lowest, 1 highest) when there is no rng. Null when the formula names
# something not known here (a power's script formula, the world tier, a paragon glyph).
#   IPower(), BaseIPower()                    the item's power
#   RandomInt(a, b), RandomFloat(a, b)        a whole / any number in a..b
#   FloatRandomRangeWithInterval(n, a, b)     HYPOTHESIS: a + k (b - a) / n, k a whole number 0..n
#   FloatRangeWithInterval(r, n, a, b)        the same with k = round(r n); SharedRandomFloat()
#                                             is one draw shared by the affix's attributes
#   ...UniqueAffixPityBonus(...)              as the plain one (ours: no pity bonus)
#   CurrentLegendaryRank()                    0 (ours, "items.legendary_rank": a power not yet upgraded)
#   GetTotalAffixBonus()                      1 (ours, "items.total_affix_bonus": no bonus from
#                                             tempering or greater affixes)
#   ROUND, FLOOR, Min, Max, Pin(x, lo, hi), Pow, Abs; + - * /, comparisons, c ? a : b
#   Owner.<attribute>                         `vars` (lower case), else the text is left as it is
# One at a time: its state is one for the whole list, and the worker (a shop's recipes) and the picture's
# thread (the hero's numbers) both ask.
var _ev_lock := Mutex.new()
func _eval(formula: String, power: int, at: float, rng, vars := {}):
	_ev_lock.lock()
	var v = _eval_alone(formula, power, at, rng, vars)
	_ev_lock.unlock()
	return v


func _eval_alone(formula: String, power: int, at: float, rng, vars: Dictionary):
	if formula.strip_edges() == "":
		return null
	if not _formulas.has(formula):
		_formulas[formula] = _tokens(formula)
	_ev = {"t": _formulas[formula], "i": 0, "ok": true, "power": power, "at": at, "rng": rng, "shared": at, "vars": vars}
	if _ev.t.is_empty():
		return null
	var v := _e_ternary()
	if not _ev.ok or _ev.i != _ev.t.size() or is_nan(v) or is_inf(v):
		return null
	return v


func _tokens(s: String) -> Array:
	var out: Array = []
	var i := 0
	var n := s.length()
	while i < n:
		var c := s[i]
		if c == " " or c == "\t" or c == "\n" or c == "\r":
			i += 1
		elif (c >= "0" and c <= "9") or (c == "." and i + 1 < n and s[i + 1] >= "0" and s[i + 1] <= "9"):
			var j := i
			while j < n and ((s[j] >= "0" and s[j] <= "9") or s[j] == "."):
				j += 1
			out.append(float(s.substr(i, j - i)))
			i = j
		elif (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or c == "_":
			var j := i
			while j < n and ((s[j] >= "a" and s[j] <= "z") or (s[j] >= "A" and s[j] <= "Z") or (s[j] >= "0" and s[j] <= "9") or s[j] == "_" or s[j] == "."):
				j += 1
			out.append("@" + s.substr(i, j - i).to_lower())
			i = j
		elif i + 1 < n and s.substr(i, 2) in [">=", "<=", "==", "!="]:
			out.append(s.substr(i, 2))
			i += 2
		elif c in "+-*/(),?:<>":
			out.append(c)
			i += 1
		else:
			return []                    # a quoted name, a bracket: not a formula we read
	return out


func _e_peek():
	return _ev.t[_ev.i] if _ev.i < _ev.t.size() else null


func _e_take(tok: String) -> bool:
	var p = _e_peek()
	if p is String and p == tok:
		_ev.i += 1
		return true
	return false


func _e_ternary() -> float:
	var c := _e_compare()
	if _e_take("?"):
		var a := _e_ternary()
		if not _e_take(":"):
			_ev.ok = false
		var b := _e_ternary()
		return a if c != 0.0 else b
	return c


func _e_compare() -> float:
	var a := _e_sum()
	for op in [">=", "<=", "==", "!=", ">", "<"]:
		if _e_take(op):
			var b := _e_sum()
			match op:
				">=": return 1.0 if a >= b else 0.0
				"<=": return 1.0 if a <= b else 0.0
				"==": return 1.0 if a == b else 0.0
				"!=": return 1.0 if a != b else 0.0
				">": return 1.0 if a > b else 0.0
				"<": return 1.0 if a < b else 0.0
	return a


func _e_sum() -> float:
	var a := _e_product()
	while true:
		if _e_take("+"):
			a += _e_product()
		elif _e_take("-"):
			a -= _e_product()
		else:
			return a
	return a


func _e_product() -> float:
	var a := _e_unary()
	while true:
		if _e_take("*"):
			a *= _e_unary()
		elif _e_take("/"):
			var b := _e_unary()
			if b == 0.0:
				_ev.ok = false
				return 0.0
			a /= b
		else:
			return a
	return a


func _e_unary() -> float:
	if _e_take("-"):
		return -_e_unary()
	if _e_take("+"):
		return _e_unary()
	var p = _e_peek()
	if p is float:
		_ev.i += 1
		return p
	if _e_take("("):
		var v := _e_ternary()
		if not _e_take(")"):
			_ev.ok = false
		return v
	if p is String and p.begins_with("@"):
		_ev.i += 1
		var args: Array = []
		if _e_take("("):
			if not _e_take(")"):
				while true:
					args.append(_e_ternary())
					if _e_take(")"):
						break
					if not _e_take(","):
						_ev.ok = false
						return 0.0
			return _e_call(p.substr(1), args)
		if (_ev.vars as Dictionary).has(p.substr(1)):
			return float(_ev.vars[p.substr(1)])
		# "Owner.<attribute>" nobody gave: the attribute table's default, for an attribute kept
		# as a plain number (no parameter, no formula of its own). OURS, rule
		# "items.owner_defaults": a hero with none of it from elsewhere than his gear. Not for
		# a "..._Base" one (Crit_Percent_Base): what a hero starts with, which no record gives
		# (the table's default is 0, no affix carries it); its text stays unfilled.
		var asked := String(p.substr(1))
		if asked.begins_with("owner.") and not (_ev.vars as Dictionary).is_empty() and Rules.flag("items.owner_defaults", true):
			var known: Dictionary = _attributes.get(_attribute_lower.get(asked.trim_prefix("owner."), -0x10000000000), {})
			if not asked.ends_with("_base") and not known.is_empty() and String(known.get("param", "")) == "" and String(known.get("formula", "")) == "" and String(known.get("default", "")).is_valid_float():
				return float(String(known.default))
	_ev.ok = false
	return 0.0


func _e_between(a: float, b: float, steps: int) -> float:
	var rng = _ev.rng
	if steps <= 0:
		return a + (b - a) * (rng.randf() if rng != null else float(_ev.at))
	var k: int = rng.randi_range(0, steps) if rng != null else int(round(float(_ev.at) * steps))
	return a + (b - a) * float(k) / float(steps)


func _e_call(f: String, a: Array) -> float:
	var n := a.size()
	match f:
		"ipower", "baseipower":
			return float(_ev.power)
		"round":
			if n == 1: return round(a[0])
		"floor":
			if n == 1: return floor(a[0])
		"ceil":
			if n == 1: return ceil(a[0])
		"abs":
			if n == 1: return absf(a[0])
		"min":
			if n == 2: return minf(a[0], a[1])
		"max":
			if n == 2: return maxf(a[0], a[1])
		"pin":
			if n == 3: return clampf(a[0], a[1], a[2])
		"pow":
			if n == 2: return pow(a[0], a[1])
		"randomint":
			if n == 2: return _e_between(a[0], a[1], int(round(absf(a[1] - a[0]))))
		"randomfloat":
			if n == 2: return _e_between(a[0], a[1], 0)
		"floatrandomrangewithinterval", "floatrandomrangewithintervaluniqueaffixpitybonus":
			if n == 3: return _e_between(a[1], a[2], int(a[0]))
		"sharedrandomfloat":
			return float(_ev.shared)
		"floatrangewithinterval", "floatrangewithintervaluniqueaffixpitybonus":
			if n == 4 and a[1] > 0.0: return a[2] + (a[3] - a[2]) * round(a[0] * a[1]) / a[1]
		"currentlegendaryrank":
			return float(_rank_asked) if _rank_asked >= 0 else Rules.num("items.legendary_rank", 0.0)
		"gettotalaffixbonus":
			return Rules.num("items.total_affix_bonus", 1.0)
	_ev.ok = false
	return 0.0


# ======================================================================================
# Starting items
# ======================================================================================

## What a new hero of the class holds: [{sno, slot, body}] (body: the game's number of the
## place, BODY_SLOTS). No record names a class's first items (searched: the class record, the
## items' names, the prologue's quest items); the server gives them. What the records do have is
## how the class is shown with weapons in hand:
##   PlayerClassDefinition.arItemTiers[] {snoOneHandMain, snoOneHandOff, snoMainHand, snoOffHand,
##   snoTwoHandBlunt, snoTwoHandSlash, snoTwoHandRanged, ...}: looks; the first that names a
##   weapon is, for six classes, the look of the creation screen (barbarian: a one-handed axe as
##   snoOneHandOff; rogue: a dagger in each hand and a bow; sorcerer and druid: a staff;
##   spiritborn: a glaive; necromancer: a scythe and a shield). A class with none there
##   (paladin) has them in tIconicLooks.arCompleteLooks[].tItemTier (a sword and a shield).
## OURS, by those records: for each weapon of that look, the plain item of the same item type
## (eMagicType 0, common only by dwFlags, no ITEM_FLAGS_NOT_FOUND) the class may use, in the
## same place. Of several: one with no affixes of its own before one with them (every plain
## shield has its block as one), then the one the wardrobe shows as the type's first look
## (ItemDefinition.bIsTransmog), then the one fewest classes use, then the lowest SNO.
## OURS, rule "items.starting_pair": a look that names a one-handed weapon for the second hand
## alone (the barbarian's) gives the same weapon to the first hand too.
## A class whose looks name no weapon (the warlock) keeps the older stand-in (_starting_guess).
func starting_items(class_sno: int) -> Array:
	# kept by class and by the rules the answer goes by (a rule changed in play gives a new answer)
	var key := "%d|%s|%s" % [class_sno, str(Rules.flag("items.starting_pair", true)), str(Rules.flag("items.starting_off_hand", true))]
	var had = _kept(_starting, key)
	if had == null:
		had = _keep(_starting, key, _read_starting(class_sno))
	return (had as Array).duplicate(true)


func _read_starting(class_sno: int) -> Array:
	var ci := class_index(class_sno)
	if ci < 0:
		return []
	var c := _json(class_sno)
	var look := {}
	for tier in c.get("arItemTiers", []):
		if tier is Dictionary and _names_weapon(tier):
			look = tier
			break
	if look.is_empty():
		for l in (c.get("tIconicLooks", {}) as Dictionary).get("arCompleteLooks", []):
			var tier = (l as Dictionary).get("tItemTier")
			if tier is Dictionary and _names_weapon(tier):
				look = tier
				break
	if look.is_empty():
		return _starting_guess(ci)
	_read_index()
	var out: Array = []
	for f in LOOK_WEAPONS:
		var shown := _ref(look.get(f[0]))
		if shown <= 0:
			continue
		var sno := _plain_of_type(_ref(_json(shown).get("snoItemType")), ci)
		if sno > 0:
			out.append({"sno": sno, "slot": f[1], "body": f[2]})
	if Rules.flag("items.starting_pair", true):
		var main := false
		var off := {}
		for e in out:
			if String(e.slot) == SLOT_MAIN_HAND and int(e.body) in [BODY_MAIN_HAND, BODY_DUAL_MAIN]:
				main = true
			elif int(e.body) == BODY_DUAL_OFF:
				off = e
		if not main and not off.is_empty():
			out.push_front({"sno": int(off.sno), "slot": SLOT_MAIN_HAND, "body": BODY_DUAL_MAIN})
	return out if not out.is_empty() else _starting_guess(ci)


# The weapon fields of a look (PlayerClassDefinition.arItemTiers[]) -> [field, our slot, the
# game's number of the place (BODY_SLOTS)], the hands first.
const BODY_DUAL_MAIN := 14
const LOOK_WEAPONS := [["snoOneHandMain", SLOT_MAIN_HAND, 14], ["snoMainHand", SLOT_MAIN_HAND, 10],
	["snoOneHandOff", SLOT_OFF_HAND, 15], ["snoOffHand", SLOT_OFF_HAND, 9],
	["snoTwoHandBlunt", SLOT_MAIN_HAND, 11], ["snoTwoHandSlash", SLOT_MAIN_HAND, 12],
	["snoTwoHandRanged", SLOT_MAIN_HAND, 13]]


func _names_weapon(tier: Dictionary) -> bool:
	for f in LOOK_WEAPONS:
		if _ref(tier.get(f[0])) > 0:
			return true
	return false


# The plain item of an item type a class may use (the rules stand at starting_items()); 0 when
# there is none.
func _plain_of_type(type_sno: int, ci: int) -> int:
	var best: Array = []
	for e in _index:
		if int(e[1]) != type_sno or int(e[3]) != 0 or (int(e[4]) & (1 << ci)) == 0:
			continue
		var f := int(e[2])
		if (f & (ITEM_FLAG_NORMAL | ITEM_FLAG_MAGIC | ITEM_FLAG_RARE)) != ITEM_FLAG_NORMAL or (f & ITEM_FLAGS_NOT_FOUND) != 0:
			continue
		var rank := [1 if e[5] else 0, 0 if int(_json(int(e[0])).get("bIsTransmog", 0)) != 0 else 1, _count_bits(int(e[4])), int(e[0])]
		if best.is_empty() or rank < best:
			best = rank
	return int(best[3]) if not best.is_empty() else 0


# OURS, a stand-in where the class's looks name no weapon: among the plain worn items the class
# may use, the main-hand weapon usable by the fewest classes (lowest SNO at a tie); when it
# leaves a hand free, the off-hand item chosen the same way (rule "items.starting_off_hand").
func _starting_guess(ci: int) -> Array:
	_read_index()
	var best := {}       # slot -> [classes, sno]
	for e in _index:
		if int(e[3]) != 0 or e[5] or (int(e[4]) & (1 << ci)) == 0:
			continue
		var f := int(e[2])
		if (f & (ITEM_FLAG_NORMAL | ITEM_FLAG_MAGIC | ITEM_FLAG_RARE)) != ITEM_FLAG_NORMAL or (f & ITEM_FLAGS_NOT_FOUND) != 0:
			continue
		var t := _record(int(e[1]))
		var body: Array = t.get("arBodySlots", [])
		var slot := ""
		if _has(body, BODY_MAIN_HAND) and _has(t.get("arItemLabels", []), LABEL_WEAPON):
			slot = SLOT_MAIN_HAND
		elif _has(body, BODY_OFF_HAND):
			slot = SLOT_OFF_HAND
		else:
			continue
		var rank := [_count_bits(int(e[4])), int(e[0])]
		if not best.has(slot) or rank < best[slot]:
			best[slot] = rank
	var out: Array = []
	if best.has(SLOT_MAIN_HAND):
		var main := int(best[SLOT_MAIN_HAND][1])
		out.append({"sno": main, "slot": SLOT_MAIN_HAND, "body": BODY_MAIN_HAND})
		if not bool(item(main).get("two_handed", false)) and best.has(SLOT_OFF_HAND) and Rules.flag("items.starting_off_hand", true):
			out.append({"sno": int(best[SLOT_OFF_HAND][1]), "slot": SLOT_OFF_HAND, "body": BODY_OFF_HAND})
	return out


## Every item of a type (reads all the item records once: seconds).
func items_of_type(type_sno: int) -> Array:
	_read_index()
	var out: Array = []
	for e in _index:
		if int(e[1]) == type_sno:
			out.append(int(e[0]))
	return out


func _read_index() -> void:
	_index_lock.lock()
	while not _list_ready:
		_index_part(-1)
	_index_lock.unlock()


## What drop() needs, read a slice at a time (one call a frame, or a job of the game's worker
## after another: the lock lets the game ask meanwhile): the list of all items, then the drop
## pools, then the powers a legendary thing may get. True once all is read. `budget_usec` < 0
## reads all at once; 0 takes our rule "items.index_usec". starting_items(), items_of_type() and
## potions() finish the list themselves when it is not whole; drop() finishes all.
## Measured on this laptop (items_check_drop.gd): 1.8 s in all, 36 jobs of the worker (the
## longest 0.13 s: the powers, read in one piece) or 370 slices of a frame; the first drop() after
## it and after warm_up() 1 ms. One piece on the main thread would stop the picture for 1.8 s.
func index_step(budget_usec := 0) -> bool:
	if _index_ready:
		return true
	if budget_usec == 0:
		budget_usec = Rules.whole("items.index_usec", 4000)
	_index_lock.lock()
	while not _index_ready:
		if not _list_ready:
			_index_part(budget_usec)
		elif not _drop_pool_ready:
			_read_drop_pool()
		elif _aspect_list == null:
			_read_aspects()
		_index_ready = _list_ready and _drop_pool_ready and _aspect_list != null
		if _index_ready:
			# what a kill may leave besides: its first draw finds them read
			Gems.kinds(self)
			Runes.all(self)
			Runes.unlock_level(self)
		if budget_usec >= 0:
			break
	_index_lock.unlock()
	return _index_ready


## index_step() for a job of the game's worker: a longer slice (our rule "items.index_job_usec"),
## so that other jobs get their turn between two of them.
func index_job() -> bool:
	return index_step(Rules.whole("items.index_job_usec", 50000))


## Whether drop() has all it needs read (else it reads the rest when called).
func index_ready() -> bool:
	return _index_ready


func _index_part(budget_usec: int) -> void:
	if _index_entries == null:
		_index_entries = storage.toc_entries(GROUP_ITEMS)
	var until := Time.get_ticks_usec() + budget_usec
	# The few fields wanted are cut from each record's text: parsing 12,501 whole records takes
	# half a minute.
	while _index_at < _index_entries.size():
		var en = _index_entries[_index_at]
		_index_at += 1
		var text: String = storage.record_json(int(en.id))
		if text != "":
			var fixed := _cut_int(text, "\"nFixedIPowerLevel\":")
			var own: bool = not text.contains("\"arForcedAffixes\":[]") or not text.contains("\"arInherentAffixes\":[]") or fixed > 0
			var bits := 0
			var at := text.find("\"fUsableByClass\":[")
			if at >= 0:
				at += 18
				var flags := text.substr(at, text.find("]", at) - at).split(",")
				for i in flags.size():
					if int(flags[i]) != 0:
						bits |= 1 << i
			_index.append([int(en.id), _cut_int(text, "\"snoItemType\":{\"sno\":"), _cut_int(text, "\"dwFlags\":"), _cut_int(text, "\"eMagicType\":"), bits, own,
				_cut_int(text, "\"nExplicitRequiredLevel\":"), fixed, _cut_int(text, "\"nBaseCostCurrency\":"), _cut_int(text, "\"eCurrencyType\":"),
					_cut_int(text, "\"eForcedItemQualityModifier\":")])
		if budget_usec >= 0 and Time.get_ticks_usec() >= until and _index_at < _index_entries.size():
			return
	_list_ready = true
	_index_entries = null


# ======================================================================================
# What a monster leaves
# ======================================================================================

## A thing a monster of `level` leaves, made for the hero: an instance (roll), {} when nothing
## fits. OURS throughout, with the game's own items: the game's server draws the loot from the
## monster's treasure class (ActorDefinition ptMonsterData[].snoTreasureClass, group 52), and the
## client's files hold neither those records (group 52 is not in its table of contents; the
## items' own snoSalvageTreasureClass* point at absent records too) nor a chance of a quality.
## What the records do decide here:
##   - which items: eMagicType 0 (a quality given when made), no nFixedIPowerLevel, dwFlags
##     without ITEM_FLAGS_NOT_FOUND, a price in gold (nBaseCostCurrency of eCurrencyType 0: the
##     quest's and the shop-only things have none), nExplicitRequiredLevel <= level, worn
##     (ItemTypeDefinition.arBodySlots), usable by the class (fUsableByClass of item and type);
##   - which qualities the item may have (dwFlags: ITEM_FLAG_*), the affixes by roll();
##   - a legendary: a rare thing with one of the aspects (group 128) that fit it (aspect_fits).
## Ours (rules "items.drop_*"): the kind's weight (weapon, off hand, armour, jewelry), the
## quality's weight, how often the thing is for the hero's own class, the level legendaries
## start at, how plain things grow rarer with the level, and how a monster's rank raises the better qualities: `monster` may carry "rarity"
## (0 a common monster; each step multiplies the weights of magic and better).
## `class_sno` <= 0 takes `drop_class` (set it to the hero's class); `seed` < 0 draws anew.
func drop(level: int, monster := {}, class_sno := -1, seed := -1) -> Dictionary:
	index_step(-1)
	level = maxi(1, level)
	var rng := RandomNumberGenerator.new()
	if seed < 0:
		rng.randomize()
	else:
		rng.seed = hash([level, seed])
	if class_sno <= 0:
		class_sno = drop_class
	var ci := class_index(class_sno) if class_sno > 0 else -1
	if ci >= 0 and rng.randf() >= Rules.num("items.drop_own_class", 0.85):
		ci = -1
	var rank := 0
	if monster is Dictionary:
		# (OURS: 5 as 2, both have the same life in LevelScaling.flMonsterRarityHPScalar; 3, 6 and 7, who go with others, as none)
		rank = {1: 1, 2: 2, 4: 4, 5: 2}.get(int(monster.get("rarity", 0)), 0)
	# the kind by its weight
	var kinds: Array = []
	var total := 0.0
	for k in _drop_pool:
		var w := maxf(0.0, Rules.num("items.drop_weight_" + String(k), float(DROP_KIND_WEIGHTS.get(k, 0.0))))
		if w > 0.0:
			kinds.append([k, w])
			total += w
	if kinds.is_empty():
		return {}
	var at := rng.randf() * total
	var kind: String = kinds[-1][0]
	for kw in kinds:
		at -= float(kw[1])
		if at < 0.0:
			kind = kw[0]
			break
	# (a cache with things for one part of the body, whispers.gd: "slot", "two_handed")
	var wanted_slot := String(monster.get("slot", "")) if monster is Dictionary else ""
	if wanted_slot != "":
		kind = {SLOT_MAIN_HAND: "weapon", SLOT_OFF_HAND: "offhand", SLOT_RING_1: "jewelry", SLOT_AMULET: "jewelry"}.get(wanted_slot, "armor")
	# the quality by its weight (most items are a record per quality: dwFlags has one bit)
	var better := 1.0 + Rules.num("items.drop_rarity_bonus", 1.0) * rank
	# plain things give way to better ones as the levels go: a hero of level 40 had met eight blows a foe with what fell
	var plain := maxf(Rules.num("items.drop_normal_least", 0.1), 1.0 - float(level - 1) / maxf(1.0, Rules.num("items.drop_normal_until", 40.0)))
	var quals: Array = [[QUALITY_NORMAL, Rules.num("items.drop_quality_normal", 60.0) * plain],
		[QUALITY_MAGIC, Rules.num("items.drop_quality_magic", 30.0) * better],
		[QUALITY_RARE, Rules.num("items.drop_quality_rare", 9.0) * better]]
	if level >= Rules.whole("items.drop_legendary_level", 10):
		quals.append([QUALITY_LEGENDARY, Rules.num("items.drop_quality_legendary", 1.0) * better])
	if level >= Rules.whole("items.drop_unique_level", 20) and not _unique_pool.is_empty():
		quals.append([QUALITY_UNIQUE, Rules.num("items.drop_quality_unique", 0.3) * better])
	var qtotal := 0.0
	for qw in quals:
		qtotal += maxf(0.0, float(qw[1]))
	if qtotal <= 0.0:
		return {}
	at = rng.randf() * qtotal
	var quality: int = quals[-1][0]
	for qw in quals:
		at -= maxf(0.0, float(qw[1]))
		if at < 0.0:
			quality = qw[0]
			break
	# the items of the kind that may be of the quality at the level, by type; for the class when
	# it has any (else for any class), then a type, then an item of the type. A unique thing is
	# a record of its own (eMagicType 2: _unique_pool); when the kind has none for the level, a
	# legendary thing is left instead.
	var by_type := {}
	var found: Array = []
	if quality == QUALITY_UNIQUE:
		found = _drop_candidates(_for_slot(_unique_pool.get(kind, {}), wanted_slot, monster), 0, level, ci)
		if (found[0] as Dictionary).is_empty():
			quality = QUALITY_LEGENDARY
	var made := QUALITY_RARE if quality == QUALITY_LEGENDARY else quality
	if quality != QUALITY_UNIQUE:
		var bit: int = {QUALITY_NORMAL: ITEM_FLAG_NORMAL, QUALITY_MAGIC: ITEM_FLAG_MAGIC, QUALITY_RARE: ITEM_FLAG_RARE}[made]
		found = _drop_candidates(_for_slot(_drop_pool.get(kind, {}), wanted_slot, monster), bit, level, ci)
	by_type = found[0]
	ci = int(found[1])
	if by_type.is_empty():
		return {}
	var type_keys := by_type.keys()
	var tries := Rules.whole("items.drop_tries", 60)
	while tries > 0:
		tries -= 1
		var of_type: Array = by_type[type_keys[rng.randi_range(0, type_keys.size() - 1)]]
		var e: Array = of_type[rng.randi_range(0, of_type.size() - 1)]
		var it := item(int(e[0]))
		if it.is_empty() or String(it.get("name", "")) == "" or (it.get("icon", {}) as Dictionary).is_empty():
			continue
		if ci >= 0 and not (it.get("classes", []) as Array).has(class_sno):
			continue
		if not (it.qualities as Array).has(made):
			continue
		var inst := roll(int(e[0]), level, rng.randi(), made)
		if inst.is_empty():
			continue
		if quality == QUALITY_LEGENDARY:
			var fit: Array = []
			for a in aspects():
				if aspect_fits(int(a.affix), inst):
					fit.append(int(a.affix))
			if not fit.is_empty():
				imprint(inst, int(fit[rng.randi_range(0, fit.size() - 1)]), rng.randi())
		return inst
	return {}


# Those of `types` worn in `slot` ("": all of them); `want.two_handed`, where it is given, as well.
func _for_slot(types: Dictionary, slot: String, want) -> Dictionary:
	if slot == "":
		return types
	var out := {}
	for ts in types:
		var t := _json(ts)
		if not (t.get("arBodySlots", []) as Array).any(func(b): return String(BODY_SLOTS.get(int(b), [""])[0]) == slot):
			continue
		if want.has("two_handed") and bool(want.two_handed) != _has(t.get("arItemLabels", []), LABEL_TWO_HAND):
			continue
		out[ts] = types[ts]
	return out


# The index entries of `types` ({type sno -> Array}) a monster of `level` may leave: with the
# quality's flag `bit` (0 = any), nExplicitRequiredLevel <= level, for the class of place `ci`
# when it has any, else for any class. Gives [{type sno -> Array of entries}, the class used].
func _drop_candidates(types: Dictionary, bit: int, level: int, ci: int) -> Array:
	var by_type := {}
	for pass_class in ([ci, -1] if ci >= 0 else [-1]):
		for ts in types:
			for e in types[ts]:
				if (bit != 0 and (int(e[2]) & bit) == 0) or int(e[6]) > level or (pass_class >= 0 and (int(e[4]) & (1 << pass_class)) == 0):
					continue
				if not by_type.has(ts):
					by_type[ts] = []
				by_type[ts].append(e)
		if not by_type.is_empty():
			return [by_type, pass_class]
	return [by_type, -1]


# The items a monster may leave, by kind and type: kind -> {type sno -> Array of index entries}.
# The unique ones apart (_unique_pool): eMagicType 2, worn, a price in gold, no nFixedIPowerLevel
# and no eForcedItemQualityModifier (the seasons' and the "ancestral" copies name them), dwFlags
# without UNIQUE_FLAGS_NOT_FOUND.
func _read_drop_pool() -> void:
	if _drop_pool_ready:
		return
	# (the types' records are read here apart from the kept ones: this may run on the worker)
	var kind_of := {}
	var plain := {}
	var unique := {}
	for e in _index:
		if int(e[7]) > 0 or int(e[8]) <= 0 or int(e[9]) != 0:
			continue
		var f := int(e[2])
		var into := plain
		if int(e[3]) == 2:
			if (f & UNIQUE_FLAGS_NOT_FOUND) != 0 or (e.size() > 10 and int(e[10]) != 0):
				continue
			into = unique
		elif int(e[3]) != 0 or (f & ITEM_FLAGS_NOT_FOUND) != 0 or (f & (ITEM_FLAG_NORMAL | ITEM_FLAG_MAGIC | ITEM_FLAG_RARE)) == 0:
			continue
		var ts := int(e[1])
		if not kind_of.has(ts):
			kind_of[ts] = _type_kind(_json(ts))
		var kind: String = kind_of[ts]
		if kind == "":
			continue
		if not into.has(kind):
			into[kind] = {}
		if not into[kind].has(ts):
			into[kind][ts] = []
		into[kind][ts].append(e)
	_drop_pool = plain
	_unique_pool = unique
	_drop_pool_ready = true


# ======================================================================================
# Healing potions by tier
# ======================================================================================

## The healing potions, the item SNO of each tier in order (place 0 = the first tier; the
## alchemist's recipes count the same way: RecipeDefinition.nPotionTier 0..8, nine potions).
## No record names "the item of tier N": the globals (GlobalHealthPotionData.arHealthPotions)
## name one potion item only, and the recipe gives the tier as a number. What ties them:
##   - the potions are the items of that item's type (ItemDefinition.snoItemType) that carry its
##     dwFlags (the type holds a scroll and the charge pick-up too, with other flags);
##   - ItemDefinition.unk_75d565b (FIELD_IMAGE_HANDLE, the item's picture) counts up by one from
##     tier to tier (nine numbers in a row, frames of one sheet of pictures),
##     and the globals' item carries the picture of one of them. HYPOTHESIS: the order of the
##     pictures is the order of the tiers; it agrees with the rest
##     of each record: nExplicitRequiredLevel 0, 10, 20, 30, 40, 50, 60, 60, 60, nMaxStackSize
##     (the charges carried) 5..10, the level the heal's flat part is counted at
##     (ptAttributes[].szFlatAttribLevelFormula) 9, 19, 29, 44, 59, 69, 79, 89, 100.
## Of two items with one key the lower SNO is taken (ours; the other is the globals' copy or a
## test item). Needs the list of all items (index_step).
func potions() -> Array:
	if _potions == null:
		_potions = _read_potions()            # whole, for the other thread
	return _potions


func _read_potions() -> Array:
	var out: Array = []
	var base := _json(_potion_item)
	if base.is_empty():
		return out
	var flags := int(base.get("dwFlags", 0))
	var by_key := {}
	for sno in items_of_type(_ref(base.get("snoItemType"))):
		var r := _json(int(sno))
		var key := int(r.get(FIELD_IMAGE_HANDLE, 0))
		if key == 0 or int(r.get("dwFlags", 0)) != flags:
			continue
		if not by_key.has(key) or int(sno) < int(by_key[key]):
			by_key[key] = int(sno)
	var keys := by_key.keys()
	keys.sort()
	# only the run of keys in a row that holds the globals' own item
	var own := int(base.get(FIELD_IMAGE_HANDLE, 0))
	var at := keys.find(own)
	if at < 0:
		out.append(_potion_item)
		return out
	var first := at
	while first > 0 and int(keys[first - 1]) == int(keys[first]) - 1:
		first -= 1
	var last := at
	while last + 1 < keys.size() and int(keys[last + 1]) == int(keys[last]) + 1:
		last += 1
	for i in range(first, last + 1):
		out.append(int(by_key[keys[i]]))
	return out


## The item() of the potion of `tier` (the nearest tier there is; {} when there is no potion).
func potion(tier: int) -> Dictionary:
	var all := potions()
	if all.is_empty():
		return {}
	return item(int(all[clampi(tier, 0, all.size() - 1)]))


# The kind of a worn item by its type's record, as item() names it ("" when it is not worn).
func _type_kind(t: Dictionary) -> String:
	var body: Array = t.get("arBodySlots", [])
	if _has(body, BODY_MAIN_HAND):
		return "weapon"
	var worn := false
	for b in body:
		var s := String(BODY_SLOTS.get(int(b), [""])[0])
		if s == SLOT_OFF_HAND:
			return "offhand"
		if s == SLOT_RING_1 or s == SLOT_AMULET:
			return "jewelry"
		worn = worn or s != ""
	return "armor" if worn else ""


# ======================================================================================
# Conditions about an item (a recipe's ingredient asked only of some items)
# ======================================================================================

## Whether a condition record speaks of the item worked on and of nothing else: every leaf of
## ConditionDefinition.ptRootCondition is one of CONDITION_ITEM_PARTS (under AnyLogic / AllLogic
## groups). All 33 conditions the recipes' ingredients name (RecipeDefinition.arIngredients[]
## .snoCondition, 840 of the 2,413 recipes) are such: Item_Is_Ancestral, Item_Is_NonAncestral_
## And_LT800, Item_Upgrade_ArmorOnly, Item_Is_Rare_3, ... So an ingredient with a condition is
## asked only when the condition holds for the item the recipe changes.
func is_item_condition(condition_sno: int) -> bool:
	var root = _record(condition_sno).get("ptRootCondition", [])
	if not (root is Array) or root.is_empty():
		return false
	for c in root:
		if not _about_item(c):
			return false
	return true


func _about_item(c) -> bool:
	if not (c is Dictionary):
		return false
	var t := String(c.get("__type", ""))
	if t == "AnyLogicSubcondition" or t == "AllLogicSubcondition":
		var subs = c.get("arConditions", [])
		if not (subs is Array) or subs.is_empty():
			return false
		for s in subs:
			if not _about_item(s):
				return false
		return true
	return CONDITION_ITEM_PARTS.has(t)


## Whether such a condition holds for an item or an instance. The parts (each may be turned
## round by bNegate):
##   ItemQualityModifierSubcondition  eItemQualityModifier against the thing's quality modifier
##                                    (item().quality_modifier; 2 is "ancestral" by the names)
##   ItemPowerSubcondition            nIPower against the instance's item power
##   ItemQualitySubcondition          eItemQualityLevel against its quality level (QUALITY_IQL)
##   UpgradedItemLabelSubcondition, ItemLabelSubcondition
##                                    the type has the label (ItemTypeDefinition.arItemLabels)
## eComparisonOp, HYPOTHESIS from the conditions' names: 0 equal ("Is_Rare_3": level = 3),
## 1 not equal, 2 less ("LT800"), 4 less or equal ("Normal_to_Rare": level <= 4), 5 greater or
## equal ("GTE800"); 3, used by none of them, is taken as greater. A part that is not about
## the item counts as holding (it is the caller's to judge).
func item_condition(condition_sno: int, instance: Dictionary) -> bool:
	var root = _record(condition_sno).get("ptRootCondition", [])
	if not (root is Array):
		return true
	for c in root:
		if not _item_part(c, instance):
			return false
	return true


func _item_part(c, inst: Dictionary) -> bool:
	if not (c is Dictionary):
		return true
	var ok := true
	var op := int(c.get("eComparisonOp", 0))
	match String(c.get("__type", "")):
		"AnyLogicSubcondition":
			ok = false
			for s in c.get("arConditions", []):
				if _item_part(s, inst):
					ok = true
					break
		"AllLogicSubcondition":
			for s in c.get("arConditions", []):
				if not _item_part(s, inst):
					ok = false
					break
		"ItemQualityModifierSubcondition":
			ok = _compare(int(inst.get("quality_modifier", 0)), op, int(c.get("eItemQualityModifier", 0)))
		"ItemPowerSubcondition":
			ok = _compare(int(inst.get("power", 0)), op, int(c.get("nIPower", 0)))
		"ItemQualitySubcondition":
			var q := int(inst.get("quality", 0))
			ok = _compare(int(QUALITY_IQL.get(q, q)), op, int(c.get("eItemQualityLevel", 0)))
		"UpgradedItemLabelSubcondition":
			ok = _has(inst.get("labels", []), int(c.get("eItemLabel", -1)))
		"ItemLabelSubcondition":
			ok = _has(inst.get("labels", []), int(c.get("nItemLabel", -1)))
		_:
			return true
	return ok != (int(c.get("bNegate", 0)) != 0)


static func _compare(a: int, op: int, b: int) -> bool:
	match op:
		0: return a == b
		1: return a != b
		2: return a < b
		3: return a > b
		4: return a <= b
		5: return a >= b
	return true


# The whole number written after `key` in a record's text (-1 when the key is not there).
func _cut_int(text: String, key: String) -> int:
	var at := text.find(key)
	if at < 0:
		return -1
	at += key.length()
	var to := at
	while to < text.length() and (text[to] == "-" or (text[to] >= "0" and text[to] <= "9")):
		to += 1
	return int(text.substr(at, to - at)) if to > at else -1


# ======================================================================================
# Tooltip
# ======================================================================================

# The lines in the game's order: name; quality and type; item power; the base numbers and the
# record's inherent affixes; the affixes in GlobalAffixData.arSortedAffixGroups order; the
# power; what using it does; flavour; who may use it; the price. The texts are the game's
# (string lists ItemQuality, UIToolTips, AttributeDescriptions, the item's and affixes' own).
# Ours: the order of the blocks is the game's tooltip as remembered, not read from its UI
# records; the price line's wording (the game shows a coin picture).
func tooltip(instance: Dictionary) -> Array:
	var out: Array = []
	if instance.is_empty():
		return out
	var d := instance
	var vars := _owner_vars(d)
	_line(out, "name", String(d.get("name", "")))
	var fmt := _text(TEXT_QUALITY, "FormatString")
	var tn := String(d.get("type_name", ""))
	if not d.slots.is_empty() and fmt != "":
		_line(out, "type", fmt.replace("{s1}", String(d.get("quality_name", ""))).replace("{s2}", tn))
	elif tn != "":
		_line(out, "type", tn)
	if not d.slots.is_empty() and int(d.get("power", 0)) > 0:
		_line(out, "power", _text(TEXT_TOOLTIPS, "ItemPower").replace("{s1}", str(int(d.power))))
	var base: Dictionary = d.get("base", {})
	var block: Array = []
	if base.has("armor"):
		# HYPOTHESIS: shown with the attribute Armor_Bonus's text
		_line(block, "base", _text(TEXT_ATTRIBUTES, "Armor_Bonus").replace("{VALUE}", str(int(base.armor))))
	for e in d.get("affixes", []):
		if e.kind == "base" and e.markup != "":
			var tag := ""
			var step := int(base.get("speed_step", 0))
			if step != 0:
				# UIToolTips WeaponSpeed_Fast1, _Fast2, _Slow1, _Slow2: "(Fast)", "(Very Fast)", ...
				tag = _text(TEXT_TOOLTIPS, "WeaponSpeed_%s%d" % ["Fast" if step > 0 else "Slow", absi(step)])
			_line(block, "base", (e.markup + " " + tag).strip_edges())
	for e in d.get("affixes", []):
		if e.kind == "inherent" and e.markup != "":
			_line(block, "inherent", e.markup, vars)
	_block(out, block)
	block = []
	for e in d.get("affixes", []):
		if e.kind in ["forced", "rolled", "tempered", "given"] and e.markup != "":
			_line(block, "affix", e.markup, vars)
	_block(out, block)
	block = []
	for e in d.get("affixes", []):
		if e.kind == "aspect" and e.markup != "":
			_line(block, "aspect", e.markup, vars)
	_block(out, block)
	block = []
	# Sockets: what each gem gives this kind of item, UIToolTips "EmptySocket" for a free one.
	var gems: Array = d.get("gems", [])
	for i in int(d.get("sockets", 0)):
		var g := int(gems[i]) if i < gems.size() else 0
		if Runes.part(self, g) != "":
			continue
		var ef := gem_effect(g, int(d.get("socket_target", -1))) if g > 0 else {}
		_line(block, "socket", String(ef.get("markup", "")) if not ef.is_empty() else _text(TEXT_TOOLTIPS, "EmptySocket"))
	# and the word its runes make
	for m in Runes.lines(self, d):
		_line(block, "socket", m)
	_block(out, block)
	block = []
	# The set a charm belongs to (charm_sets.gd).
	for m in CharmSets.lines(self, d):
		_line(block, "aspect", m, vars)
	_block(out, block)
	block = []
	# A rune by itself.
	for m in Runes.own_lines(self, int(d.get("sno", 0))):
		_line(block, "use", m)
	_block(out, block)
	block = []
	# A gem: one line per kind of item, UIToolTips "SocketableEffectFormat" ("{s1}: {s2}"), the
	# kind's name from the string list ItemLabels; then UIToolTips "Socketable".
	for ef in d.get("socket_effects", []):
		if String(ef.markup) != "":
			var f2 := _text(TEXT_TOOLTIPS, "SocketableEffectFormat")
			_line(block, "socket", f2.replace("{s1}", String(ef.name)).replace("{s2}", String(ef.markup)) if f2 != "" and String(ef.name) != "" else String(ef.markup))
	if not block.is_empty() and d.slots.is_empty():
		_line(block, "use", _text(TEXT_TOOLTIPS, "Socketable"))
	_block(out, block)
	block = []
	# A potion: the UIToolTips text named as the item's type ("HealthPotion": "Heals for {s1}
	# Life instantly and {s2} Maximum Life over {s3} seconds."). HYPOTHESIS for the slots: {s1}
	# the flat part of Flat_Hitpoints_Granted, {s2} the share of the *_Over_Time_Granted
	# attribute, {s3} Hitpoints_Over_Time_Granted_Duration.
	if base.has("use"):
		var tx := _text(TEXT_TOOLTIPS, String(storage.sno_info(int(d.type)).get("name", "")))
		if tx != "":
			var use: Dictionary = base.use
			var s1 := "?"
			var s2 := "?"
			var s3 := "?"
			for an in use:
				var u: Dictionary = use[an]
				if an == "Flat_Hitpoints_Granted":
					s1 = _num(u.flat) if u.flat != null and float(u.flat) > 0.0 else GameText.format_value(float(u.share) * 100.0, "0%")
				elif String(an).contains("Over_Time_Granted") and not String(an).contains("Duration"):
					s2 = GameText.format_value(float(u.share) * 100.0, "0%") if u.share != null else "?"
				elif String(an).ends_with("Duration"):
					s3 = _num(u.share)
			_line(block, "use", tx.replace("{s1}", s1).replace("{s2}", s2).replace("{s3}", s3))
	_block(out, block)
	block = []
	if String(d.get("flavor", "")) != "":
		_line(block, "flavor", String(d.flavor))
	_block(out, block)
	block = []
	# The level asked: the string list RequiredAttributes "Level" ("Requires Level {VALUE}"),
	# ItemDefinition.nExplicitRequiredLevel. Ours: red (the game's {c_red}) when the reader's
	# level (owner_level) is lower.
	var need := int(d.get("required_level", 0))
	if need > 0:
		var lt := _text(TEXT_REQUIRED, "Level").replace("{VALUE}", str(need))
		if lt != "":
			_line(block, "requirement", "{c_red}%s{/c}" % lt if owner_level > 0 and owner_level < need else lt)
	var reader := owner_class if owner_class > 0 else drop_class
	if not bool(d.get("all_classes", true)) and not (d.classes as Array).is_empty():
		var names := PackedStringArray()
		for c in d.classes:
			names.append(class_name_of(int(c)))
		# UIToolTips ClassRestrictionIconText: "{s1} Only"
		_line(block, "requirement", _text(TEXT_TOOLTIPS, "ClassRestrictionIconText").replace("{s1}", ", ".join(names)))
	# UIToolTips NotUseableByClass ("Not usable by your Class", red in the text itself)
	if reader > 0 and not (d.get("classes", []) as Array).is_empty() and not (d.classes as Array).has(reader):
		_line(block, "requirement", _text(TEXT_TOOLTIPS, "NotUseableByClass"))
	# Durability of a worn thing: UIToolTips "Durability" ("Durability: {s1}/100"),
	# "Durability_Caution" and "Durability_Broken"; the instance's "durability" 0..1 (vendors.gd;
	# absent = whole). From which part the caution text is used: GlobalData.flLowDurabilityThreshold
	# (0.25), our rule "items.durability_caution" only when the record has none.
	if not (d.get("slots", []) as Array).is_empty() and d.has("level"):
		var whole := int(round(clampf(float(d.get("durability", 1.0)), 0.0, 1.0) * 100.0))
		var dk := "Durability"
		if whole <= 0:
			dk = "Durability_Broken"
		elif whole <= int(round(low_durability() * 100.0)):
			dk = "Durability_Caution"
		_line(block, "durability", _text(TEXT_TOOLTIPS, dk).replace("{s1}", str(whole)))
	if int(d.get("value", 0)) > 0 and int(d.get("currency", 0)) == 0:
		# ours: the line's wording (rule "items.price_line")
		_line(block, "value", Rules.text("items.price_line", "{label}: {value} {gold}").replace("{label}", _text(TEXT_TOOLTIPS, "QuickSell")).replace("{value}", str(int(d.value))).replace("{gold}", _text(TEXT_TOOLTIPS, "CurrencyGold")))
	_block(out, block)
	return out


func tooltip_lines(instance: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for l in tooltip(instance):
		out.append(String(l.text))
	return out


func tooltip_text(instance: Dictionary) -> String:
	return "\n".join(tooltip_lines(instance))


func _line(out: Array, kind: String, markup: String, vars := {}) -> void:
	for part in _fill(markup, vars).split("\n"):
		if part.strip_edges() != "":
			out.append({"kind": kind, "markup": part, "text": GameText.plain(part)})


func _block(out: Array, block: Array) -> void:
	if block.is_empty():
		return
	if not out.is_empty():
		out.append({"kind": "separator", "markup": "", "text": ""})
	out.append_array(block)


# ======================================================================================
# Icons
# ======================================================================================

# ItemDefinition.tInvImages[ePlayerClass] {hDefaultImage, hFemaleImage} when set (armour: one
# picture per class and body); else the item's own picture (FIELD_IMAGE_HANDLE: mounts, trophies,
# potions, materials); else the item's actor (snoActor): ActorDefinition.ptItemData[0]
# .hDefaultImage (weapons, jewelry, potions). The handle is a frame of the 2D* texture sheets
# (SwUi.frame: {texture, frame, uv}); a handle that index does not hold is looked up in the
# game's table of images (_table_frame).
func _icon(r: Dictionary, class_idx: int, female: bool) -> Dictionary:
	var handle := 0
	var imgs: Array = r.get("tInvImages", [])
	var order: Array = [class_idx]
	for i in imgs.size():
		order.append(i)
	for i in order:
		if i >= 0 and i < imgs.size() and imgs[i] is Dictionary:
			var h := int(imgs[i].get("hFemaleImage" if female else "hDefaultImage", 0))
			if h == 0:
				h = int(imgs[i].get("hDefaultImage", 0))
			if h != 0:
				handle = h
				break
	if handle == 0:
		# the item's own picture, where no class has one (mounts, trophies, potions, materials)
		handle = int(r.get(FIELD_IMAGE_HANDLE, 0))
	if handle == 0:
		var actor := _ref(r.get("snoActor"))
		if actor > 0:
			var known = _kept(_icons, actor)
			if known == null:
				var idata = _json(actor).get("ptItemData")
				known = _keep(_icons, actor, int(idata[0].get("hDefaultImage", 0)) if idata is Array and not idata.is_empty() and idata[0] is Dictionary else 0)
			handle = int(known)
	if handle == 0:
		return {}
	_frames()
	var f: Dictionary = ui.frame(handle) if ui != null else {}
	if f.is_empty():
		f = _table_frame(handle)
	if f.is_empty():
		return {"handle": handle}
	return {"handle": handle, "texture": int(f.texture), "frame": int(f.frame), "uv": f.uv}


# A handle's frame by the game's own table of images (base/misc/2d_table.dat: 0xBBCC0005, then
# 12 bytes per image: handle, texture, frame). SwUi's index goes by the hImageHandle written in
# each texture's frames; the textures of one picture are not in it (counted: the seven handles
# of items' own pictures it lacks all stand in the table with a texture of one entry, frame 0).
# The frame's place is the texture record's ptFrame[frame] {flU0, flV0, flU1, flV1}.
var _image_table = null              # handle -> [texture, frame]
func _table_frame(handle: int) -> Dictionary:
	if _image_table == null:
		var table := {}
		var b: PackedByteArray = storage.read("base/misc/2d_table.dat")
		if b.size() >= 4 and b.decode_u32(0) == 0xBBCC0005:
			for o in range(4, b.size() - 11, 12):
				var h := b.decode_u32(o)
				if not table.has(h):
					table[h] = [b.decode_s32(o + 4), b.decode_s32(o + 8)]
		_image_table = table                 # whole, for the other thread
	var e = _image_table.get(handle & 0xFFFFFFFF)
	if e == null:
		return {}
	var frames = _json(int(e[0])).get("ptFrame")
	var i := int(e[1])
	if not (frames is Array) or i < 0 or i >= frames.size() or not (frames[i] is Dictionary):
		return {}
	var fr: Dictionary = frames[i]
	var u0 := float(fr.get("flU0", 0.0))
	var v0 := float(fr.get("flV0", 0.0))
	return {"texture": int(e[0]), "frame": i, "uv": Rect2(u0, v0, float(fr.get("flU1", 1.0)) - u0, float(fr.get("flV1", 1.0)) - v0)}


## The icon's place for a hero of a class and body (armour has one picture per class and sex).
func icon_for(sno: int, class_sno: int, female := false) -> Dictionary:
	var r := _json(sno)
	return _icon(r, class_index(class_sno), female) if not r.is_empty() else {}


## The icon cut from its sheet (as ui_dialog.gd image()), or null.
func icon_texture(d: Dictionary) -> Texture2D:
	var ic: Dictionary = d.get("icon", d)
	if not ic.has("texture"):
		return null
	# the sheet's one texture for every icon cut from it (each icon made its own of the whole sheet)
	var base := Game.sheet_texture(storage, int(ic.texture))
	if base == null:
		return null
	var at := AtlasTexture.new()
	at.atlas = base
	var uv: Rect2 = ic.uv
	var sz := Vector2(base.get_width(), base.get_height())
	at.region = Rect2(uv.position * sz, uv.size * sz)
	return at


# ======================================================================================
# Classes, attributes, records
# ======================================================================================

# The place of a class in every fUsableByClass / fAllowedForPlayerClass / tInvImages:
# PlayerClassDefinition.snoActorMale -> ActorDefinition.ptPlayerData[0].ePlayerClass
# (0 sorcerer, 1 druid, 2 barbarian, 3 rogue, 4 necromancer, 5 spiritborn, 6 paladin, 7 warlock).
func _read_classes() -> void:
	for en in storage.toc_entries(GROUP_CLASSES):
		var c := _json(int(en.id))
		if c.is_empty():
			continue
		var pd = _json(_ref(c.get("snoActorMale"))).get("ptPlayerData")
		if pd is Array and not pd.is_empty() and pd[0] is Dictionary:
			var idx := int(pd[0].get("ePlayerClass", -1))
			if idx >= 0 and not _class_at.has(idx):
				_class_at[idx] = int(en.id)
				_class_index[int(en.id)] = idx


func class_index(class_sno: int) -> int:
	return int(_class_index.get(class_sno, -1))


# A class's shown name in the game's language: the General list's "PlayerClass" + the class
# record's name ("PlayerClassBarbarian"), a text with a form per gender. The class record has no
# text of its own under "Name"; when the list has no such label the record's name is shown.
func class_name_of(class_sno: int, female = null) -> String:
	var rec := String(storage.sno_info(class_sno).get("name", ""))
	var t := _text(TEXT_GENERAL, "PlayerClass" + rec)
	if t == "":
		t = String(storage.text(class_sno, "Name"))
	if t == "":
		return rec
	var n := GameText.plain(t, {"female": owner_female if female == null else bool(female)})
	return n if n != "" else rec


func _class_bits(r: Dictionary, t: Dictionary) -> int:
	var b := _bits(r.get("fUsableByClass", []))
	var tb := _bits(t.get("fUsableByClass", []))
	return (b & tb) if tb != 0 else b


# Attribute names: the table attribute_table.gd keeps (| id | `name` | type | default |
# param | formula |), and the balance table DataAttributes for the attributes kept as data
# (nDataAttribKey from 0x80000000; a record writes them as negative numbers).
func _read_attributes() -> void:
	var path: String = AttributeTable.path(storage)
	var f := FileAccess.open(path, FileAccess.READ) if path != "" else null
	if f != null:
		while not f.eof_reached():
			var line := f.get_line()
			if not line.begins_with("|"):
				continue
			var c := line.split("|")
			if c.size() < 6 or not c[1].strip_edges().is_valid_int():
				continue
			var id := int(c[1].strip_edges())
			var name := c[2].strip_edges().trim_prefix("`").trim_suffix("`")
			_attributes[id] = {"name": name, "type": c[3].strip_edges(), "param": c[5].strip_edges(),
				"default": c[4].strip_edges(), "formula": c[6].strip_edges() if c.size() > 6 else ""}
			_attribute_ids[name] = id
			_attribute_lower[name.to_lower()] = id
	else:
		push_warning("items: no table of attributes, affix lines will have no text")
	var t := _json(DATA_ATTRIBUTES)
	if t.get("ptData") is Array and not (t.ptData as Array).is_empty():
		for row in t.ptData[0].get("tEntries", []):
			var key := int(row.get("nDataAttribKey", 0))
			if key >= 0x80000000:
				key -= 0x100000000
			var name := String(row.get("szName", ""))
			_attributes[key] = {"name": name, "type": "int" if int(row.get("eAttribType", 0)) == 1 else "float",
				"param": String(DATA_PARAM_KINDS.get(int(row.get("eAttribParamType", -1)), ""))}
			_attribute_ids[name] = key


func _attribute_name(id: int) -> String:
	return String(_attributes.get(id, {}).get("name", ""))


func _json(sno: int) -> Dictionary:
	if sno <= 0:
		return {}
	var text: String = storage.record_json(sno)
	if text == "":                       # a record the definitions cannot read
		return {}
	var r = JSON.parse_string(text)
	return r if r is Dictionary else {}


# A record kept after the first read (types, affixes), with its SNO and name added.
func _record(sno: int) -> Dictionary:
	if sno <= 0:
		return {}
	var had = _kept(_records, sno)
	if had != null:
		return had
	var r := _json(sno)
	if not r.is_empty():
		r["sno"] = sno
		r["name"] = String(storage.sno_info(sno).get("name", ""))
	return _keep(_records, sno, r)


# The first content of the globals' record of that name.
func _global(name: String) -> Dictionary:
	for en in storage.toc_entries(GROUP_GLOBALS):
		if String(en.name) == name:
			var g := _json(int(en.id))
			if g.get("ptContent") is Array and not (g.ptContent as Array).is_empty():
				return g.ptContent[0]
	return {}


func _list(sno: int) -> Dictionary:
	var had = _kept(_texts, sno)
	return had if had != null else _keep(_texts, sno, storage.texts(sno))


func _text(list: int, label: String) -> String:
	return String(_list(list).get(label, ""))


# A record reference as the storage writes it: {"sno", "name"}, or null.
func _ref(v) -> int:
	if v is Dictionary:
		return int(v.get("sno", -1))
	if v is float or v is int:
		return int(v)
	return -1


func _has(list: Array, n: int) -> bool:
	for v in list:
		if int(v) == n:
			return true
	return false


func _bits(flags) -> int:
	var b := 0
	if flags is Array:
		for i in flags.size():
			if int(flags[i]) != 0:
				b |= 1 << i
	return b


func _count_bits(b: int) -> int:
	var n := 0
	while b != 0:
		n += b & 1
		b >>= 1
	return n


# `form`: which of a text's grammatical forms ("ms", "fs", ...: game_text.gd GRAMMAR).
func _shown(s, form := "") -> String:
	return GameText.plain(String(s), {"form": form} if form != "" else {}) if s != null and String(s) != "" else ""


# The one grammatical mark a noun's text carries ("[fs]tarcza" -> "fs"), "" for none or for a
# text that has several forms itself.
func _form_of(s) -> String:
	if s == null:
		return ""
	var marks := _rx("grammar", "\\[(" + "|".join(GameText.GRAMMAR) + ")\\]").search_all(String(s))
	return marks[0].get_string(1) if marks.size() == 1 else ""


func _rx(key: String, pattern: String) -> RegEx:
	var had = _kept(_records, "rx:" + key)
	return had if had != null else _keep(_records, "rx:" + key, RegEx.create_from_string(pattern))


# ======================================================================================
# What happens to a thing after it is made: wear and the craftsmen
# ======================================================================================

# The thing's power now (its record's or its level's, plus the blacksmith's upgrades).
func _power_of(instance: Dictionary) -> int:
	return int(instance.get("power", 0))


# The number of the thing's shown quality (QUALITY_IQL; ItemDefinition.eDisplayedQualityLevel).
func _quality_level(instance: Dictionary) -> int:
	return int(QUALITY_IQL.get(int(instance.get("quality", 0)), 0))


## What a death takes of a worn thing's durability: GlobalData.flDurabilityLossPercent (0.1).
func durability_loss() -> float:
	return float(_content.get("flDurabilityLossPercent", 0.0))


## From which share down a thing is shown as worn: GlobalData.flLowDurabilityThreshold (0.25).
func low_durability() -> float:
	if _content.has("flLowDurabilityThreshold"):
		return float(_content.flLowDurabilityThreshold)
	return Rules.num("items.durability_caution", 0.25)


# ---- greater affixes and the values' bonuses --------------------------------------------

# GlobalData.tGreaterAffixSpecifier {dwMinimumItemPower 850, dwAllowedRarities 510 (the bits of
# the quality levels 1..8), flAffixPowerBonus 0.25}: from which power and on which qualities an
# affix may be a greater one, and what it adds to the affix's values. How often: not in the
# records, ours (rule "items.greater_affix_chance").
func _greater_allowed(power: int, q: int) -> bool:
	var g: Dictionary = _content.get("tGreaterAffixSpecifier", {})
	if g.is_empty() or power < int(g.get("dwMinimumItemPower", 1 << 30)):
		return false
	return (int(g.get("dwAllowedRarities", 0)) & (1 << int(QUALITY_IQL.get(q, 0)))) != 0


# The affixes' values with what the thing has earned: each is its rolled value ("rolled_values")
# times 1 + the sum of
#   - tGreaterAffixSpecifier.flAffixPowerBonus when the affix is a greater one,
#   - the thing's masterwork_rank times our rule "items.masterwork_rank_bonus" (0.05; the records
#     have no named number for a rank; GlobalData.unk_bdaa07 = 0.05 stands beside the masterwork
#     data, a lead only),
#   - the affix's own masterwork_rank times tMasterworkData.flCapstoneBonus (0.5). HYPOTHESIS:
#     that the "capstone" is what a milestone rank (arMasterworkRanks[].bIsMilestone) gives one
#     affix.
#   - the thing's quality (item_refinement) times GlobalData.flBonusPerRefinement (0.01): the
#     smith's texts say what it raises (Crafting, Masterwork_QualityInfo: "increases the base stat
#     and affix values of an item"), so it counts for the type's own line, the armour and the
#     weapon's damage too (base; its plain numbers are kept in base.plain).
# Not touched: the record's inherent lines (ours), and an attribute with
# ptItemAffixAttributes[].bIgnoreAffixBonuses. Ours: that the parts add up.
func _apply_bonuses(inst: Dictionary) -> void:
	var rank := int(inst.get("masterwork_rank", 0))
	var per_rank := Rules.num("items.masterwork_rank_bonus", 0.05)
	var capstone := float((_content.get("tMasterworkData", {}) as Dictionary).get("flCapstoneBonus", 0.0))
	var greater := float((_content.get("tGreaterAffixSpecifier", {}) as Dictionary).get("flAffixPowerBonus", 0.0))
	var refined := int(inst.get("item_refinement", 0)) * float(_content.get("flBonusPerRefinement", 0.0))
	var base: Dictionary = inst.get("base", {})
	if refined > 0.0 or base.has("plain"):
		if not base.has("plain"):
			base = base.duplicate(true)                      # the frame's numbers may be another thing's too
			inst["base"] = base
			var plain := {}
			for k in ["armor", "damage", "damage_min", "damage_max", "dps", "hit_min", "hit_max"]:
				if base.has(k):
					plain[k] = base[k]
			base["plain"] = plain
		for k in base.plain:
			base[k] = float(base.plain[k]) * (1.0 + refined)
			if k == "armor":
				base[k] = int(round(base[k]))
	for e in inst.get("affixes", []):
		var kind := String(e.get("kind", ""))
		var f := 1.0 if kind == "inherent" else 1.0 + refined
		if kind != "base" and kind != "inherent":
			f += rank * per_rank + int(e.get("masterwork_rank", 0)) * capstone
			if bool(e.get("is_greater_affix", false)):
				f += greater
		if is_equal_approx(f, float(e.get("bonus", 1.0))):
			continue
		if not e.has("rolled_values"):
			e["rolled_values"] = (e.get("values", []) as Array).duplicate()
		var specs: Array = _record(int(e.sno)).get("ptItemAffixAttributes", [])
		var vals: Array = []
		for i in (e.rolled_values as Array).size():
			var v = e.rolled_values[i]
			if v != null and i < specs.size() and int(specs[i].get("bIgnoreAffixBonuses", 0)) == 0:
				v = float(v) * f
				if _attributes.get(int((specs[i].get("tAttribute", {}) as Dictionary).get("eAttribute", -1)), {}).get("type", "") == "int":
					v = round(v)
			vals.append(v)
		e["bonus"] = f
		_set_affix_values(e, vals)
		if kind == "aspect" and int((inst.get("aspect", {}) as Dictionary).get("sno", 0)) == int(e.sno):
			inst.aspect["text"] = e.text
			inst.aspect["markup"] = e.markup


# The thing made again at another power, in place: its record's numbers and its affixes' values
# follow the new power; what happened to it since it was made stays (count, wear, sockets and
# gems, name, the craftsmen's counters, the lines a craftsman put on it and their marks).
# An affix with a seed of its own is made again from that seed; one without takes the new
# roll's entry of the same record, or stays as it is when the new roll has none (an imprinted
# power).
func _at_power(instance: Dictionary, power: int) -> void:
	var q := int(instance.get("rolled_quality", instance.get("quality", -1)))
	var made := roll(int(instance.get("sno", 0)), maxi(1, int(instance.get("level", 1))), int(instance.get("seed", 0)),
		q, int(instance.get("roll_version", 1)), power)
	if made.is_empty():
		return
	var by := {}
	for e in made.get("affixes", []):
		by[int(e.sno)] = e
	var list: Array = []
	for old in instance.get("affixes", []):
		var e: Dictionary = old
		var a := _record(int(old.sno))
		if int(old.get("seed", 0)) > 0 and a.has("ptItemAffixAttributes"):
			e = _seeded_entry(a, String(old.get("kind", "rolled")), power, int(old.seed))
		elif by.has(int(old.sno)) and String(old.get("kind", "")) != "aspect":
			e = by[int(old.sno)]
			e.erase("bonus")
			if e.has("rolled_values"):
				_set_affix_values(e, e.rolled_values)
				e.erase("rolled_values")
		if not is_same(e, old):
			e.erase("is_greater_affix")
			for k in ["is_greater_affix", "masterwork_rank", "enchanted"]:
				if old.has(k):
					e[k] = old[k]
		list.append(e)
	for k in made:
		if not (k in ["affixes", "aspect", "name", "name_parts", "count", "sockets", "gems", "durability", "quality", "quality_name"]):
			instance[k] = made[k]
	instance["affixes"] = list
	_apply_bonuses(instance)


# ---- the blacksmith's upgrades ----------------------------------------------------------

## How many upgrades a thing of that quality takes: GlobalData.nItemUpgradesMaxCommon (1),
## ...Magic (2), ...Rare (3), ...Legendary (4). Ours: a unique, set or mythic thing as a
## legendary one (nItemUpgradesMaxSacred, 5, is not used: what "sacred" is the records do not say).
func max_upgrades(instance: Dictionary) -> int:
	if (instance.get("slots", []) as Array).is_empty() or not instance.has("seed"):
		return 0
	match int(instance.get("rolled_quality", instance.get("quality", 0))):
		QUALITY_NORMAL: return int(_content.get("nItemUpgradesMaxCommon", 0))
		QUALITY_MAGIC: return int(_content.get("nItemUpgradesMaxMagic", 0))
		QUALITY_RARE: return int(_content.get("nItemUpgradesMaxRare", 0))
	return int(_content.get("nItemUpgradesMaxLegendary", 0))


## One upgrade: the thing's power rises by GlobalData.arItemUpgradeWeaponPowerLevels /
## ...ArmorPowerLevels / ...JewelryPowerLevels [upgrades used] (5 each) and its numbers follow
## the new power. False when it has had its most or its power is its record's own.
## Not applied: GlobalData.flItemUpgradeAttributeBonus (0.1): what it multiplies is in code.
func upgrade(instance: Dictionary) -> bool:
	var used := int(instance.get("item_upgrades_used", 0))
	if used >= max_upgrades(instance) or int(instance.get("fixed_power", 0)) > 0:
		return false
	var field := "arItemUpgradeArmorPowerLevels"
	match String(instance.get("kind", "")):
		"weapon", "offhand": field = "arItemUpgradeWeaponPowerLevels"   # ours: an off-hand thing as a weapon
		"jewelry": field = "arItemUpgradeJewelryPowerLevels"
	var steps: Array = _content.get(field, [])
	var more := int(steps[mini(used, steps.size() - 1)]) if not steps.is_empty() else 0
	instance["item_upgrades_used"] = used + 1
	_at_power(instance, _power_of(instance) + more)
	return true


# ---- masterworking ----------------------------------------------------------------------

## The ranks: GlobalData.arMasterworkRanks[] {snoRankRecipe, snoCleanseRecipe, bIsMilestone,
## flSuccessChance, flPityBonus, eMinIQM} (12 rows; the craftsman's price is the recipe's).
func masterwork_ranks() -> Array:
	return _content.get("arMasterworkRanks", [])


## Whether the thing can take its next rank: worn, of quality level tMasterworkData.eMinIQL (3,
## rare) or better, ranks left, and its quality modifier at least the rank's eMinIQM (the last
## four ranks ask modifier 2).
func can_masterwork(instance: Dictionary) -> bool:
	var ranks := masterwork_ranks()
	var n := int(instance.get("masterwork_rank", 0))
	if (instance.get("slots", []) as Array).is_empty() or not instance.has("seed") or n >= ranks.size():
		return false
	if _quality_level(instance) < int((_content.get("tMasterworkData", {}) as Dictionary).get("eMinIQL", 0)):
		return false
	return int(instance.get("quality_modifier", 0)) >= int(ranks[n].get("eMinIQM", 0))


## One try at the next rank; true when it took. The chance is the rank's flSuccessChance plus
## flPityBonus for each failed try before it (HYPOTHESIS for what the pity counts; every rank's
## chance is 1 in this build). masterwork_attempts: the failed tries at this rank (ours).
## A milestone rank raises one affix's own masterwork_rank, drawn by the seed.
func masterwork(instance: Dictionary, seed: int) -> bool:
	if not can_masterwork(instance):
		return false
	var n := int(instance.get("masterwork_rank", 0))
	var row: Dictionary = masterwork_ranks()[n]
	var tries := int(instance.get("masterwork_attempts", 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(instance.get("seed", 0)), n, tries, seed])
	if rng.randf() >= float(row.get("flSuccessChance", 1.0)) + float(row.get("flPityBonus", 0.0)) * tries:
		instance["masterwork_attempts"] = tries + 1
		return false
	instance["masterwork_rank"] = n + 1
	instance["masterwork_attempts"] = 0
	if int(row.get("bIsMilestone", 0)) != 0:
		var lines: Array = []
		for e in instance.get("affixes", []):
			if String(e.get("kind", "")) in ["rolled", "forced", "tempered"]:
				lines.append(e)
		if not lines.is_empty():
			var hit: Dictionary = lines[rng.randi_range(0, lines.size() - 1)]
			hit["masterwork_rank"] = int(hit.get("masterwork_rank", 0)) + 1
	_apply_bonuses(instance)
	return true


## The ranks taken off again (the cleanse recipes of arMasterworkRanks). Ours: all of them at once.
func masterwork_reset(instance: Dictionary) -> void:
	instance["masterwork_rank"] = 0
	instance["masterwork_attempts"] = 0
	for e in instance.get("affixes", []):
		e.erase("masterwork_rank")
	_apply_bonuses(instance)


## One refinement: item_refinement rises by a draw from tMasterworkData.tRefinementRange
## (1..2) up to nRefinementCap (25); what it gives: _apply_bonuses.
func refine(instance: Dictionary, seed: int) -> bool:
	var m: Dictionary = _content.get("tMasterworkData", {})
	var cap := int(m.get("nRefinementCap", 0))
	var have := int(instance.get("item_refinement", 0))
	if have >= cap or (instance.get("slots", []) as Array).is_empty():
		return false
	var span: Array = m.get("tRefinementRange", [1, 1])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(instance.get("seed", 0)), have, seed])
	instance["item_refinement"] = mini(cap, have + rng.randi_range(int(span[0]), int(span[-1])))
	_apply_bonuses(instance)
	return true


# ---- tempering --------------------------------------------------------------------------

## How a thing may be tempered: {affixes: how many tempered lines it holds, uses: how many
## temperings it takes}: GlobalData.tTemperData.tDefaultLimit {nMaxAffixes 1, nTemperDurability
## 1}, or the tLimits of the arLimits row that fits, plus nPerGreaterAffixDurabilityBonus for
## each greater affix. HYPOTHESIS for a row {eLimitCondition, eItemQualityLevel,
## eItemQualityModifier}: condition 1 asks the thing's modifier to be at least the row's,
## condition 0 its quality level to be at least the row's.
func temper_limits(instance: Dictionary) -> Dictionary:
	var td: Dictionary = _content.get("tTemperData", {})
	var lim: Dictionary = td.get("tDefaultLimit", {})
	for row in td.get("arLimits", []):
		var fits := false
		if int(row.get("eLimitCondition", 0)) == 1:
			fits = int(instance.get("quality_modifier", 0)) >= int(row.get("eItemQualityModifier", 0))
		else:
			fits = _quality_level(instance) >= int(row.get("eItemQualityLevel", 0))
		if fits:
			lim = row.get("tLimits", lim)
	var greater := 0
	for e in instance.get("affixes", []):
		if bool(e.get("is_greater_affix", false)):
			greater += 1
	return {"affixes": int(lim.get("nMaxAffixes", 0)),
		"uses": int(lim.get("nTemperDurability", 0)) + greater * int(td.get("nPerGreaterAffixDurabilityBonus", 0))}


## The affixes a tempering recipe may give this thing: RecipeDefinition.temperingData
## .arTemperedAffixes[].snoAffix (AffixDefinition.bIsTemperedAffix), when the recipe is for
## the thing's type; those whose nItemPowerMin..Max holds the thing's power and that the hero's
## class may have (AffixDefinition.fAllowedForPlayerClass: one class each in the class recipes).
## The hero: owner_class, else drop_class; when neither is set, any class able to use the thing.
## temperingData.usableByClass: all zeros in 435 of the 552 recipes (no limit); where it names
## classes, the hero's must be one of them.
func temper_choices(instance: Dictionary, recipe_sno: int) -> Array:
	var out: Array = []
	var td: Dictionary = _record(recipe_sno).get("temperingData", {})
	var t := _record(int(instance.get("type", 0)))
	var bits := _class_bits(instance.get("record", {}), t)
	var hero := class_index(owner_class if owner_class > 0 else drop_class)
	if hero >= 0:
		bits = 1 << hero
		var named: Array = td.get("usableByClass", [])
		if _bits(named) != 0 and (hero >= named.size() or int(named[hero]) == 0):
			return out
	# Which things a recipe is for: temperingData.gbidItemLabelGroup, a row of the balance table
	# TemperedItemLabelGroups (six rows: Weapons, Offensive, Defensive, Utility, Resource,
	# Mobility), whose arAllowedItemLabels are set against the type's arItemLabels. HYPOTHESIS:
	# one label in common is enough. Of the 1,714 affixes the recipes name, 1,711 have no
	# arAllowedItemLabels of their own; the three that have must fit as well.
	var group: Array = _formula_row(td.get("gbidItemLabelGroup")).get("arAllowedItemLabels", [])
	var got: Array = t.get("arItemLabels", [])
	var for_type := false
	for l in group:
		if _has(got, int(l)):
			for_type = true
			break
	if not for_type:
		return out
	for ref in td.get("arTemperedAffixes", []):
		var a := _record(_ref((ref as Dictionary).get("snoAffix")))
		if a.is_empty() or int(a.get("bIsTemperedAffix", 0)) == 0:
			continue
		if not (a.get("arAllowedItemLabels", []) as Array).is_empty() and not _fits(a, t):
			continue
		# nItemPowerMin..nItemPowerMax: of the 1,714 affixes the tempering recipes name, 1,690 are
		# 1..2000, 21 are 625..2000 and 3 are 780..2000
		if not _in_power(a, _power_of(instance)):
			continue
		if (_bits(a.get("fAllowedForPlayerClass", [])) & bits) != 0:
			out.append(a)
	return out


## One tempering with a recipe: one of temper_choices() drawn by the seed becomes a line of the
## thing (kind "tempered"), in place of its tempered line when it holds its most; temper_count
## rises. False when the thing has no tempering left, no free line, or the recipe gives it
## nothing.
func temper(instance: Dictionary, recipe_sno: int, seed: int) -> bool:
	if (instance.get("slots", []) as Array).is_empty() or not instance.has("seed"):
		return false
	var lim := temper_limits(instance)
	var used := int(instance.get("temper_count", 0))
	var cands := temper_choices(instance, recipe_sno)
	if used >= int(lim.uses) or int(lim.affixes) <= 0 or cands.is_empty():
		return false
	var affixes: Array = instance.get("affixes", [])
	var tempered: Array = []
	var lines := 0
	for i in affixes.size():
		var kind := String(affixes[i].get("kind", ""))
		if kind == "tempered":
			tempered.append(i)
		if kind in ["rolled", "forced", "tempered"]:
			lines += 1
	var q := int(instance.get("rolled_quality", instance.get("quality", 0)))
	if tempered.size() < int(lim.affixes) and lines >= _affix_count(q):
		return false
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(instance.get("seed", 0)), recipe_sno, used, seed])
	var pick: Dictionary = cands[rng.randi_range(0, cands.size() - 1)]
	var e := _seeded_entry(pick, "tempered", _power_of(instance), int(rng.randi() & 0x7fffffff))
	if tempered.size() >= int(lim.affixes):
		affixes[tempered[0]] = e
	else:
		affixes.append(e)
	instance["affixes"] = affixes
	instance["temper_count"] = used + 1
	_apply_bonuses(instance)
	return true


## The lines a tempering recipe may give this thing, with the colour tags and each value's range.
func temper_lines(instance: Dictionary, recipe_sno: int) -> Array:
	var power := _power_of(instance)
	return temper_choices(instance, recipe_sno).map(func(a): return _range_line(
		String(_affix_entry(a, "tempered", power, null, 0.0).markup), String(_affix_entry(a, "tempered", power, null, 1.0).markup)))


## The temperings given back (the game's reset scroll): temper_count 0.
func temper_reset(instance: Dictionary) -> void:
	instance["temper_count"] = 0


# ---- enchanting -------------------------------------------------------------------------

## What the occultist asks for changing a line, before the recipe's own scaling:
## GlobalData.tEnchantementCostFormula ("0.05*Pow(BaseIPower(), 1.75)") at the thing's power
## without its upgrades.
func enchant_cost(instance: Dictionary) -> int:
	var power := _power_of(instance)
	var used := int(instance.get("item_upgrades_used", 0))
	if used > 0 and instance.has("level") and int(instance.get("fixed_power", 0)) <= 0:
		power = level_power(int(instance.level))
	var v = _eval(String((_content.get("tEnchantementCostFormula", {}) as Dictionary).get("formula", "")), power, _middle(), null)
	return int(round(float(v))) if v != null else 0


## The rolled line `index` (a place in instance.affixes) changed for another the thing may roll,
## drawn by the seed as roll() draws; enchant_count rises. False when the line is not a rolled
## one, nothing else fits, or another line was changed before (ours, the game's own rule as
## remembered: only one line of a thing is ever changed). A greater line stays greater (ours).
func enchant(instance: Dictionary, index: int, seed: int) -> bool:
	var affixes: Array = instance.get("affixes", [])
	if index < 0 or index >= affixes.size() or not instance.has("seed"):
		return false
	var old: Dictionary = affixes[index]
	var held = _enchant_taken(instance, index)
	if held == null:
		return false
	var taken: Dictionary = held
	var used := int(instance.get("enchant_count", 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(instance.get("seed", 0)), int(old.sno), used, seed])
	var q := int(instance.get("rolled_quality", instance.get("quality", 0)))
	var pick := _pick_affix(instance.get("record", {}), _record(int(instance.get("type", 0))), _power_of(instance), q, taken, rng)
	if pick.is_empty():
		return false
	var fresh := _seeded_entry(pick, "rolled", _power_of(instance), int(rng.randi() & 0x7fffffff))
	fresh["enchanted"] = true
	if bool(old.get("is_greater_affix", false)):
		fresh["is_greater_affix"] = true
	affixes[index] = fresh
	instance["enchant_count"] = used + 1
	_apply_bonuses(instance)
	return true


# What the thing holds besides the line `index`, as _pick_affix wants it (the records, the lines
# and the families taken; the old line's own record too: it is not drawn again), or null when
# the line may not be changed: not a rolled one, or another line was changed before.
func _enchant_taken(instance: Dictionary, index: int):
	var affixes: Array = instance.get("affixes", [])
	if index < 0 or index >= affixes.size():
		return null
	var old: Dictionary = affixes[index]
	if String(old.get("kind", "")) != "rolled":
		return null
	var taken := {int(old.sno): true}
	for i in affixes.size():
		var e: Dictionary = affixes[i]
		if i != index and bool(e.get("enchanted", false)):
			return null
		if i != index:
			taken[int(e.sno)] = true
			taken[e.get("key", "")] = true
			_take_family(taken, _record(int(e.sno)))
	return taken


## The lines the occultist may give in place of the rolled line `index` (a place in
## instance.affixes): the very list enchant() draws from, nothing drawn. Empty when enchant()
## would refuse the line. Each:
##   sno, name, key      the affix record, its name, its line's key (attribute:parameter)
##   weight, chance      AffixDefinition.nWeight and its share of the list's weights (enchant()
##                       draws by it)
##   min, max            the first value's ends at the thing's power; lows, highs: every value's
##   text_min, text_max  the line with its values at their lowest and at their highest
##   markup_min, markup_max   the same with the game's colour tags (GameText.fill)
##   text, markup        one line with the range: where the two differ only in numbers, each
##                       differing number as "[low - high]" (OURS, rule "items.range_format");
##                       else the two lines joined by " / "
##   attributes          the attributes' names
## A greater line stays greater when changed (enchant): the texts here are the plain line's.
func enchant_choices(instance: Dictionary, index: int) -> Array:
	var out: Array = []
	var held = _enchant_taken(instance, index)
	if held == null or not instance.has("seed"):
		return out
	var power := _power_of(instance)
	var q := int(instance.get("rolled_quality", instance.get("quality", 0)))
	var cands := _fit_affixes(instance.get("record", {}), _record(int(instance.get("type", 0))), power, q, held)
	var total := 0.0
	for a in cands:
		total += maxf(0.0, float(a.get("nWeight", 0)))
	if total <= 0.0:
		return out
	for a in cands:
		var lo := _affix_entry(a, "rolled", power, null, 0.0)
		var hi := _affix_entry(a, "rolled", power, null, 1.0)
		var w := maxf(0.0, float(a.get("nWeight", 0)))
		var lows: Array = []
		var highs: Array = []
		for i in (lo.values as Array).size():
			var x = lo.values[i]
			var y = hi.values[i]
			var swap: bool = x != null and y != null and x > y
			lows.append(y if swap else x)
			highs.append(x if swap else y)
		out.append({"sno": int(a.sno), "name": lo.name, "key": lo.key, "weight": w, "chance": w / total,
			"min": lows[0] if not lows.is_empty() else null, "max": highs[0] if not highs.is_empty() else null,
			"lows": lows, "highs": highs, "attributes": lo.attributes,
			"text_min": lo.text, "text_max": hi.text, "markup_min": lo.markup, "markup_max": hi.markup,
			"text": _range_line(String(lo.text), String(hi.text)), "markup": _range_line(String(lo.markup), String(hi.markup))})
	return out


# Two fillings of one line as one: the numbers that differ written as a range.
func _range_line(a: String, b: String) -> String:
	if a == b:
		return a
	var rx := _rx("number", "\\d+(?:[.,]\\d+)?")
	var na := rx.search_all(a)
	var nb := rx.search_all(b)
	if na.size() == nb.size() and rx.sub(a, "#", true) == rx.sub(b, "#", true):
		var form := Rules.text("items.range_format", "[{low} - {high}]")
		var s := ""
		var at := 0
		for i in na.size():
			var x := na[i].get_string()
			var y := nb[i].get_string()
			s += a.substr(at, na[i].get_start() - at) + (x if x == y else form.replace("{low}", x).replace("{high}", y))
			at = na[i].get_end()
		return s + a.substr(at)
	return a + " / " + b


# ======================================================================================
# Saving (save_game.gd: an item is part of the inventory's and the vendors' parts)
# ======================================================================================

# OURS as a whole (the game keeps a hero's things on its servers; the field names are our own,
# opisy/zapis_gry.md p. 4). A saved thing holds what was drawn for it, so it is made again
# without drawing anew:
#   item         the item's record (SNO)
#   seed, made   the seed it was drawn from and the version of our draw (roll_version); a thing
#                that was never drawn (item() itself: a potion, a gem) has neither, nor the next two
#   level        the level it was made at (the armour of a thing is its level's)
#   rolls        every line it holds, in its order: {affix (the record), values (as drawn, before
#                what the thing has earned is added), kind ("base" | "inherent" | "forced" |
#                "rolled" | "enchanted" | "tempered" | "aspect"), rank (the line's own masterwork
#                rank), seed (the line's own, when it has one), greater (true on a greater one)}
#   quality      QUALITY_*; drawn_quality besides when an imprinted power has changed it
#   power, need_level, count
#   wear         0 whole .. 1 worn out (1 - "durability"); absent on a whole thing
#   name_parts   what the name was put together from (roll()): a rare thing's {prefix, suffix},
#                each {list (the string list's record), label}; a magic thing's {prefix {affix},
#                suffix {affix}}
#   sockets      {count, held: one entry a socket, {} free or {item} the thing in it}
#   craft        the craftsmen's counters above 0 (SAVE_CRAFT)
#   imprint      the record of the power a craftsman put on it
#   bound        "account" | "hero" when the thing carries "bound"
# Numbers are written as whole or as real ones by what they are, always the same way, and read
# back as such (JSON gives every number back as a real one).

# The craftsmen's counters: the save's name -> the instance's.
const SAVE_CRAFT := {"enchants": "enchant_count", "forge_rank": "masterwork_rank", "forge_tries": "masterwork_attempts",
	"refines": "item_refinement", "tempers": "temper_count", "upgrades": "item_upgrades_used",
	"transfigures": "transfigured", "fixed": "unmodifiable"}
const SAVE_BOUND := ["account", "hero"]


## The thing as a save keeps it; {} when the game has no such item. The same thing gives the
## same Dictionary every time (other files compare things by its text).
func to_save(instance: Dictionary) -> Dictionary:
	var sno := int(instance.get("sno", 0))
	if sno <= 0 or item(sno).is_empty():
		return {}
	var d := {"item": sno, "quality": int(instance.get("quality", 0)), "power": _power_of(instance),
		"need_level": int(instance.get("required_level", 0)), "count": maxi(1, int(instance.get("count", 1)))}
	if instance.has("seed"):
		d["seed"] = int(instance.seed)
		d["made"] = int(instance.get("roll_version", 1))
		d["level"] = maxi(1, int(instance.get("level", 1)))
		var rolls: Array = []
		for e in instance.get("affixes", []):
			var vals: Array = []
			for v in (e.get("rolled_values", e.get("values", [])) as Array):
				# The number as the file gives it back: a value written and read once more may differ in
				# its last digit, and the same thing must always save as the same text.
				vals.append(null if v == null else float(JSON.parse_string(JSON.stringify(float(v), "", true, true))))
			var kind := String(e.get("kind", ""))
			if kind == "rolled" and bool(e.get("enchanted", false)):
				kind = "enchanted"
			var one := {"affix": int(e.get("sno", 0)), "values": vals, "kind": kind, "rank": int(e.get("masterwork_rank", 0))}
			if int(e.get("seed", 0)) > 0:
				one["seed"] = int(e.seed)
			if bool(e.get("is_greater_affix", false)):
				one["greater"] = true
			rolls.append(one)
		d["rolls"] = rolls
	if instance.has("rolled_quality") and int(instance.rolled_quality) != int(d.quality):
		d["drawn_quality"] = int(instance.rolled_quality)
	var wear := _save_wear(instance)
	if wear > 0.0:
		d["wear"] = wear
	var parts = instance.get("name_parts")
	if parts is Dictionary and not (parts as Dictionary).is_empty():
		d["name_parts"] = _save_name_parts(parts)
	var n := int(instance.get("sockets", 0))
	if n > 0:
		var gems: Array = instance.get("gems", [])
		var held: Array = []
		for i in n:
			var g := int(gems[i]) if i < gems.size() else 0
			held.append({"item": g} if g > 0 else {})
		d["sockets"] = {"count": n, "held": held}
	var craft := {}
	for k in SAVE_CRAFT:
		if int(instance.get(SAVE_CRAFT[k], 0)) > 0:
			craft[k] = int(instance[SAVE_CRAFT[k]])
	if not craft.is_empty():
		d["craft"] = craft
	if instance.has("seed") and int(instance.get("quality_modifier", 0)) != int(item(sno).get("quality_modifier", 0)):
		d["modifier"] = int(instance.quality_modifier)
	if int(instance.get("imprinted", 0)) > 0:
		d["imprint"] = int(instance.imprinted)
	if String(instance.get("bound", "")) in SAVE_BOUND:
		d["bound"] = String(instance.bound)
	return d


## The thing of a save, ready for use; {} when the game has no such item any more. A field the
## save lacks leaves what the item's record and its draw give.
func from_save(d: Dictionary) -> Dictionary:
	var sno := int(d.get("item", 0))
	var it := item(sno)
	if it.is_empty():
		return {}
	var inst: Dictionary
	if d.has("seed"):
		# the frame of the thing (its record's numbers at its level and power, its name) is made
		# as roll() makes it; the lines are then the save's own, not the draw's
		inst = roll(sno, maxi(1, int(d.get("level", 1))), int(d.seed), int(d.get("drawn_quality", d.get("quality", -1))),
			int(d.get("made", 1)), maxi(0, int(d.get("power", 0))))
		if inst.is_empty():
			return {}
		# a quality the item's record does not have by itself (the cube raised it: crafting.gd)
		if not d.has("drawn_quality") and d.has("quality") and int(d.quality) != int(inst.get("quality", 0)):
			inst["quality"] = int(d.quality)
			inst["quality_name"] = quality_name(int(d.quality), String(inst.get("type_form", "")))
		if d.get("rolls") is Array:
			_saved_rolls(inst, d.rolls, int(d.get("imprint", 0)))
	else:
		inst = it.duplicate(true)
		inst["record"] = it.record
	var parts = d.get("name_parts")
	if parts is Dictionary:
		var shown := _name_of_parts(String(it.name), parts, String(it.get("name_form", "")))
		if shown != "":
			inst["name"] = shown
			inst["name_parts"] = _save_name_parts(parts)
	if d.has("need_level"):
		inst["required_level"] = int(d.need_level)
	inst["count"] = maxi(1, int(d.get("count", 1)))
	var wear := clampf(float(d.get("wear", 0.0)), 0.0, 1.0)
	if wear > 0.0:
		inst["durability"] = 1.0 - wear
	var so = d.get("sockets")
	if so is Dictionary and int(so.get("count", 0)) > 0:
		var held = so.get("held")
		var gems: Array = []
		for i in int(so.count):
			var g := 0
			if held is Array and i < held.size() and held[i] is Dictionary:
				g = int(held[i].get("item", 0))
			gems.append(g if g > 0 and not item(g).is_empty() else 0)   # a gem the game has no more: the socket is free
		inst["sockets"] = gems.size()
		inst["gems"] = gems
	var craft = d.get("craft")
	if craft is Dictionary:
		for k in SAVE_CRAFT:
			if int(craft.get(k, 0)) > 0:
				inst[SAVE_CRAFT[k]] = int(craft[k])
	if d.has("modifier"):
		inst["quality_modifier"] = int(d.modifier)
	if String(d.get("bound", "")) in SAVE_BOUND:
		inst["bound"] = String(d.bound)
	_apply_bonuses(inst)
	return inst


# The thing's wear for a save: 1 - "durability", in steps of our rule "items.save_wear_step"
# (OURS: a step keeps the number the same through any count of saves and loads).
func _save_wear(instance: Dictionary) -> float:
	if not instance.has("durability"):
		return 0.0
	var step := maxf(0.000001, Rules.num("items.save_wear_step", 0.0001))
	return snappedf(clampf(1.0 - float(instance.durability), 0.0, 1.0), step)


# "name_parts" with its numbers whole (as roll() writes it and as a save holds it).
func _save_name_parts(parts: Dictionary) -> Dictionary:
	var out := {}
	for side in ["prefix", "suffix"]:
		var p = parts.get(side)
		if not (p is Dictionary):
			continue
		if p.has("affix"):
			out[side] = {"affix": int(p.affix)}
		elif p.has("list"):
			out[side] = {"list": int(p.list), "label": String(p.get("label", ""))}
	return out


# The name "name_parts" stands for, in the texts of today ("" when they give none): a rare
# thing's two texts of its string lists, a magic thing's affixes' Name_Prefix and Name_Suffix
# around the item's own name (as roll() and _magic_name() put them together).
func _name_of_parts(plain: String, parts: Dictionary, form := "") -> String:
	var pre: Dictionary = parts.get("prefix") if parts.get("prefix") is Dictionary else {}
	var suf: Dictionary = parts.get("suffix") if parts.get("suffix") is Dictionary else {}
	if pre.has("affix") or suf.has("affix"):
		var p := _shown(storage.text(int(pre.affix), "Name_Prefix"), form) if pre.has("affix") else ""
		var s := _shown(storage.text(int(suf.affix), "Name_Suffix")) if suf.has("affix") else ""
		return Rules.text("items.magic_name", "{prefix} {name} {suffix}").replace("{prefix}", p).replace("{name}", plain).replace("{suffix}", s).strip_edges().replace("  ", " ")
	return _rare_name(pre, suf, form)


# The lines of a save put on the thing roll() has made, in place of the draw's: each is the
# affix's entry at the thing's power with the saved values. A line whose record the game has no
# more is left out. `imprint`: the record of the power a craftsman put on the thing (0: none).
func _saved_rolls(inst: Dictionary, rolls: Array, imprint: int) -> void:
	var power := _power_of(inst)
	var vars := _owner_vars(inst)
	var list: Array = []
	var own_power := {}        # the record's own power: the first line of kind "aspect"
	var put_power := {}        # the imprinted one
	for s in rolls:
		if not (s is Dictionary):
			continue
		var a := _record(int(s.get("affix", 0)))
		if a.is_empty():
			continue
		var kind := String(s.get("kind", "rolled"))
		var enchanted := kind == "enchanted"
		if enchanted:
			kind = "rolled"
		var e := _affix_entry(a, kind, power, null, -1.0, _aspect_times(a, inst))
		var saved = s.get("values")
		if saved is Array and saved.size() == (e.values as Array).size():
			var vals: Array = []
			for v in saved:
				vals.append(null if v == null else float(v))
			_set_affix_values(e, vals)
		if int(s.get("seed", 0)) > 0:
			e["seed"] = int(s.seed)
		if bool(s.get("greater", false)):
			e["is_greater_affix"] = true
		if int(s.get("rank", 0)) > 0:
			e["masterwork_rank"] = int(s.rank)
		if enchanted:
			e["enchanted"] = true
		if kind == "aspect" and imprint > 0 and int(e.sno) == imprint:
			put_power = e
		else:
			# as _describe() writes the plain text of a record's own line that counts with the
			# hero's numbers
			if kind in ["base", "inherent", "forced", "aspect"] and String(e.markup).contains("Owner."):
				e["text"] = GameText.plain(_fill(String(e.markup), vars))
			if kind == "aspect" and own_power.is_empty():
				own_power = e
		list.append(e)
	inst["affixes"] = list
	if not put_power.is_empty():
		_set_aspect(inst, put_power)
	elif not own_power.is_empty():
		inst["aspect"] = {"sno": own_power.sno, "name": own_power.name, "text": own_power.text, "markup": own_power.markup}
	else:
		inst["aspect"] = {}


static func _same_values(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if (a[i] == null) != (b[i] == null):
			return false
		if a[i] != null and not is_equal_approx(float(a[i]), float(b[i])):
			return false
	return true


# An affix entry with other values than it was made with: its texts written again.
func _set_affix_values(e: Dictionary, vals: Array) -> void:
	var a := _record(int(e.sno))
	var params: Array = []
	for ia in a.get("ptItemAffixAttributes", []):
		params.append(int((ia.get("tAttribute", {}) as Dictionary).get("nParam", -1)))
	e["values"] = vals.duplicate()
	e["value"] = vals[0] if not vals.is_empty() else null
	e["markup"] = _affix_markup(a, e.get("attributes", []), params, e.values)
	e["text"] = GameText.plain(e.markup)
