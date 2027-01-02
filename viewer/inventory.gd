# What a hero wears and carries: the worn items by slot, the bag's tabs of cells, the currencies
# and the healing charges. The state only; the screen is ui_inventory.gd.
#
#   var inv := Inventory.new(storage, items, class_sno, level)   # items: viewer/items.gd (Items)
#   inv.fill_starting(seed)                 # the class's starting items (items.starting_items)
#
#   inv.slots() -> Array of String          the class's slots, in the paper doll's order
#   inv.equipped -> {slot: instance}        instance: what items.roll() gives (+ "count")
#   inv.can_equip(instance, slot := "")     "" = any slot of the class it fits
#   inv.why_not(instance, slot) -> String   "" | "slot" | "class" | "level"
#   inv.equip(instance, slot := "")         an instance from outside the bag; what it displaces goes
#                                           to the bag
#   inv.equip_from(tab, index, slot := "")  from a cell of the bag (swaps with the worn one)
#   inv.unequip(slot, to_index := -1)       to the bag
#   inv.add(instance, count := -1) -> int   into the bag (stacks first); returns how many did not fit
#   inv.remove(tab, index, count := -1) -> Dictionary   taken out (dropped, sold, used up)
#   inv.move(tab, from, to)                 within a tab: to a free cell, onto a stack, or a swap
#   inv.cells(tab) -> Array                 COLUMNS x ROWS cells, each {} or an instance
#   inv.tab_of(instance) -> int             TAB_*
#   inv.currencies -> {currency: amount}    CURRENCY_GOLD = 0
#   inv.add_currency(currency, amount), inv.spend(currency, amount) -> bool
#   inv.potions, inv.potions_max, inv.use_potion() -> bool, inv.add_potions(n) -> int
#   inv.weapon(slot := "") -> Dictionary    the worn weapon an attack uses ({} bare hands)
#   inv.weapon_damage() -> Vector2          its damage (min, max) for stats.gd, ZERO when none
#   inv.fight = stats                       viewer/stats.gd of the fight: the panel's numbers are its
#   inv.armor() -> int                      the worn items' armour
#   inv.attribute(name) -> float            the sum of an attribute over the worn items' affixes
#   inv.worn_things() -> Array              the worn things and what their gems give, for owner_numbers and wear
#   inv.why_not_gem(instance, gem), inv.put_gem(instance, tab, index), inv.take_gem(instance)   the sockets: gems, runes
#   inv.rune_words() -> Array               the worn runes' words {condition, effect, active} (runes.gd)
#   inv.worn_actors() -> Array of {slot, body, sno, actor}   for hero_body.gd
#
# Signals: changed (anything), slot_changed(slot, instance) ({} when emptied), bag_changed(tab),
# currency_changed(currency, amount), potions_changed(count, most), socketed(instance, gem, put).
#
# Item data comes from viewer/items.gd alone. Two fields of the item's TYPE record that its
# interface does not give are read here (see _type): ItemTypeDefinition.arBodySlots as numbers
# (items.gd folds 11..15 into "main_hand" / "off_hand", and the barbarian's and the rogue's slots
# need them apart) and ItemTypeDefinition.ePackSlot (the bag's tab). An instance that carries
# "body_slots" / "pack_slot" itself is believed first.
class_name Inventory
extends RefCounted

signal changed
signal slot_changed(slot: String, instance: Dictionary)
signal bag_changed(tab: int)
signal currency_changed(currency: int, amount: int)
signal potions_changed(count: int, most: int)
signal socketed(instance: Dictionary, gem: Dictionary, put: bool)

# ---- slots --------------------------------------------------------------------------------
# ItemTypeDefinition.arBodySlots, the game's enumeration (group 98, all 162 type records read).
# The numbers have no names in the files; their meaning is read from which types carry them
# and from the names of PlayerClassDefinition.arItemTiers' fields (snoHead, snoTorso, snoHands,
# snoLegs, snoFeet, snoMainHand, snoOffHand, snoTwoHandBlunt, snoTwoHandSlash, snoTwoHandRanged,
# snoOneHandMain, snoOneHandOff). HYPOTHESIS as a whole, the same reading as items.gd BODY_SLOTS:
#    7 Helm            8 ChestArmor      16 Gloves     17 Legs      18 Boots
#   19, 20 Ring (the type lists [20, 19])              21 Amulet
#   10 every weapon type (Mace, Sword, Axe, Staff, Wand, Bow, ...)
#    9 every weapon type too, and alone: Focus, OffHandTotem, FocusBookOffHand; with 15: Shield
#   11 Mace2H                                   (the tiers' snoTwoHandBlunt)
#   12 Sword2H, Axe2H, Polearm, Glaive, Quarterstaff    (snoTwoHandSlash)
#   13 Bow, Crossbow2H                          (snoTwoHandRanged)
#   14 Mace, Sword, Axe, Flail, Dagger          (snoOneHandMain)
#   15 the same and DaggerOffHand, Shield       (snoOneHandOff)
# Not worn by a hero here: 0 Treasure, 22 CosmeticBack, 23 HoradricSeal, 24..29 Charm,
# 30 HorseArmor / CatArmor, 31 Trophy.
# The slot names are ours; the first ten are items.gd's SLOT_* values.
const Rules = preload("res://viewer/rules.gd")
const Globals = preload("res://viewer/globals.gd")
const Runes = preload("res://viewer/runes.gd")
const BODY_SLOTS := {
	7: "helm", 8: "chest", 16: "gloves", 17: "legs", 18: "boots",
	21: "amulet", 19: "ring1", 20: "ring2",
	10: "main_hand", 9: "off_hand",
	11: "two_hand_blunt", 12: "two_hand_slash", 13: "two_hand_ranged",
	14: "one_hand_main", 15: "one_hand_off",
}
const BODY_MAIN_HAND := 10
const BODY_OFF_HAND := 9
# OURS: the body slots in which weapon() looks for the weapon that is counted, the first that
# holds one. No record read says which weapon the panel counts: a skill has its own
# (PowerDefinition -> ItemRequirementDefinition). The one-handed pair 14, 15 stands together,
# before the two-handed 11, 12, 13, so that with one of the pair off the other of the same kind
# is counted and not a bow or a two-handed axe.
const COUNTED_BODY := "10,14,15,11,12,13,9"
static var COUNTED: Array = _counted_order(Rules.text("inventory.counted_weapon", COUNTED_BODY))
# The order of the paper doll (InventoryGrid's paperdoll_leftCol, then paperdoll_rightCol).
const WORN_BODY := [7, 8, 16, 17, 18, 21, 19, 20]
# The slots of a class with an arsenal (the barbarian's four weapons, the rogue's three).
const ARSENAL_BODY := [11, 12, 13, 14, 15]
# PlayerClassDefinition.arItemTiers[]: the field of a look's weapon -> the body slot it is for.
const TIER_FIELDS := {
	"snoMainHand": 10, "snoOffHand": 9, "snoTwoHandBlunt": 11, "snoTwoHandSlash": 12,
	"snoTwoHandRanged": 13, "snoOneHandMain": 14, "snoOneHandOff": 15,
}
# ItemTypeDefinition.arItemLabels: 9 is "2-Hand" (items.gd LABEL_TWO_HAND; an instance's
# two_handed says the same).

# ---- the bag --------------------------------------------------------------------------------
# ItemTypeDefinition.ePackSlot -> the tab. Read from all the types (HYPOTHESIS for the names; they
# agree with InventoryGrid's bags and with the tabs' nRadioButtonValue 0 gear, 1 socketables,
# 2 consumables, 3 quest items):
#    0 gear and everything else (weapons, armour, caches, quest items' type "Quest" too)
#    1 Gem, Rune, ...            (bag_socketables)
#    2 Consumable, HealthPotion, Elixir, Scroll, Incense, ...   (bag_consumables)
#    4 DungeonKey*               (bag_dungeonkeys)
#    5 Charm, HoradricSeal       (bag_talisman)
#   -1 Gold, Currency, CraftingReagent, HealthPotionDosePickUp: never in a cell (a counter)
# No type has 3: what puts an item on the quest tab is not found in the type records
# (HYPOTHESIS: a flag of the item, or the game's code); here quest items stay on the gear tab.
const TAB_GEAR := 0
const TAB_SOCKETABLES := 1
const TAB_CONSUMABLES := 2
const TAB_QUEST := 3
const TAB_KEYS := 4
const TAB_TALISMAN := 5
const TAB_NONE := -1
const TABS := [TAB_GEAR, TAB_SOCKETABLES, TAB_CONSUMABLES, TAB_QUEST, TAB_KEYS, TAB_TALISMAN]
# The size of a tab. OURS: no record found gives the count of cells. 11 x 3
# is the game's bag as played, and the layout agrees with it: the cell template "inventory_item"
# is 90 x 135 with unk_3dc9f06 = 6, and the grid's container (Style_BagGridContainer, 30 off each
# side of the 780 wide panel, nHeight 270 on bag_gear) is 720 x 270 = 11 cells of 60 with ten
# gaps of 6 across, 3 cells of 90 down: the template at two thirds.
# Own rules (rules.gd: the values may be changed on the DevTools screen "Reguły własne").
static var COLUMNS: int = Rules.whole("inventory.bag_columns", 11)
static var ROWS: int = Rules.whole("inventory.bag_rows", 3)
# Every item takes one cell: no record has a size (items.gd: size 1 x 1).

# ---- currencies and potions ---------------------------------------------------------------
# ItemDefinition.eCurrencyType 0 is gold (items.gd "currency"). An item whose type has ePackSlot
# -1 is counted, not carried: the type named "Gold" into gold, any other by its item's SNO
# (OURS: the list of the player's currencies and their numbers is not found in the records).
const CURRENCY_GOLD := 0
const TYPE_GOLD := "Gold"                # the type record's name (group 98, 446846)
const TYPE_POTION_DOSE := "HealthPotionDosePickUp"   # group 98, 994702: one healing charge
# Healing charges. GlobalHealthPotionData (globals record "health_potions", 1307046) has one
# entry: snoPotionItem HealingVial, nRequiredLevel 0, the action bar's icons; it has no count
# of charges. OURS (no record read holds the count): a new hero's four.
static var POTIONS_START: int = Rules.whole("inventory.potions_start", 4)

var storage
var items                                # viewer/items.gd
var class_sno := 0
var level := 1

var equipped := {}                       # slot -> instance
var extra: Array = []                    # what gives lines without being worn (paragon.gd worn())
var currencies := {}                     # currency -> amount
var potions := POTIONS_START
var potions_max := POTIONS_START
## The hero's slot in the save (save_game.gd), told by who makes the inventory; "" when not told.
var hero_id := ""
var _purse: RefCounted = null             # the account's purse keeper (purse())

var _slots: Array = []                   # the class's slots, in order
var _body := {}                          # slot -> body slot number
var _type_names := {}                    # item type -> its record's name (add())
var _bags := {}                          # tab -> Array of COLUMNS * ROWS cells ({} = free)
var _types := {}                         # type sno -> its record


func _init(p_storage, p_items, p_class_sno: int, p_level := 1) -> void:
	storage = p_storage
	items = p_items
	class_sno = p_class_sno
	level = p_level
	for tab in TABS:
		var cells: Array = []
		cells.resize(COLUMNS * ROWS)
		cells.fill({})
		_bags[tab] = cells
	currencies[CURRENCY_GOLD] = 0
	_read_class()


# The class's slots. Every class wears the eight of WORN_BODY. Its weapon slots, HYPOTHESIS (no
# field says it outright): the arsenal slots (11..15) that
#   - PlayerClassDefinition.arItemTiers fills in any of its looks (TIER_FIELDS: the rogue's looks
#     have snoTwoHandRanged, snoOneHandMain, snoOneHandOff; the barbarian's snoOneHandOff), or
#   - the types of PlayerClassDefinition.tBarbData.arWeaponExpertiseData (snoItemType,
#     snoAdditionalItemType) carry in arBodySlots (the barbarian's Axe, Mace, Flail, Sword: 14, 15;
#     Mace2H: 11; Axe2H, Sword2H, Polearm: 12);
# a class with none of them has the two hands, 10 and 9. That gives: barbarian 11, 12, 14, 15
# (InventoryGrid's paperdoll_arsenal: twoHandBludgeoning, oneHandRight, oneHandLeft,
# twoHandSlicing), rogue 13, 14, 15 (paperdoll_arsenal_rogue), the others 10 and 9
# (paperdoll_armLeft, paperdoll_armRight).
func _read_class() -> void:
	var c := _json(class_sno)
	var special := {}
	for tier in c.get("arItemTiers", []):
		if not (tier is Dictionary):
			continue
		for f in TIER_FIELDS:
			if tier.get(f) != null and int(TIER_FIELDS[f]) in ARSENAL_BODY:
				special[int(TIER_FIELDS[f])] = true
	var barb = c.get("tBarbData")
	if barb is Dictionary:
		for e in barb.get("arWeaponExpertiseData", []):
			if not (e is Dictionary):
				continue
			for key in ["snoItemType", "snoAdditionalItemType"]:
				for b in _type(_ref(e.get(key))).get("arBodySlots", []):
					if int(b) in ARSENAL_BODY:
						special[int(b)] = true
	var bodies: Array = WORN_BODY.duplicate()
	if special.is_empty():
		bodies.append(BODY_MAIN_HAND)
		bodies.append(BODY_OFF_HAND)
	else:
		for b in ARSENAL_BODY:
			if special.has(b):
				bodies.append(b)
	_slots = []
	_body = {}
	for b in bodies:
		var s: String = BODY_SLOTS[b]
		_slots.append(s)
		_body[s] = int(b)


func slots() -> Array:
	return _slots.duplicate()


func has_slot(slot: String) -> bool:
	return _body.has(slot)


## The body slot number (ItemTypeDefinition.arBodySlots) of a slot of the class, -1 when none.
func slot_body(slot: String) -> int:
	return int(_body.get(slot, -1))


## Whether the class has the arsenal (its weapon slots are 11..15, not the two hands).
func has_arsenal() -> bool:
	return not _body.has(BODY_SLOTS[BODY_MAIN_HAND])


# ======================================================================================
# Wearing
# ======================================================================================

## The body slots of an item: ItemTypeDefinition.arBodySlots of ItemDefinition.snoItemType.
func body_slots(instance: Dictionary) -> Array:
	var out: Array = []
	# (the type's record is read only for a thing that does not say it: a default given to get() is worked out every time)
	var src: Array = instance.body_slots if instance.has("body_slots") else _type(int(instance.get("type", 0))).get("arBodySlots", [])
	for b in src:
		out.append(int(b))
	return out


## Why `instance` cannot go into `slot`: "" when it can.
##   "slot"   the class has no such slot, or the item's type does not list the slot's number in
##            arBodySlots. In the two hands: a type with 10 is held in the main hand only, and the
##            off hand takes the types with 9 and no 10 (Focus, OffHandTotem, Shield). HYPOTHESIS:
##            every weapon type lists 9 as well, and what that 9 allows is not known; as items.gd.
##   "class"  the hero's class is not among the instance's classes (fUsableByClass of the item
##            AND of its type, by ePlayerClass: items.gd).
##   "level"  ItemDefinition.nExplicitRequiredLevel (the instance's required_level) is above the
##            hero's. HYPOTHESIS: the game also asks a level by item power, in its code.
func why_not(instance: Dictionary, slot: String) -> String:
	if instance.is_empty() or not _body.has(slot):
		return "slot"
	var body := body_slots(instance)
	var b := int(_body[slot])
	if not body.has(b):
		return "slot"
	if b == BODY_OFF_HAND and body.has(BODY_MAIN_HAND):
		return "slot"
	var allowed := false
	for c in instance.get("classes", []):
		if int(c) == class_sno:
			allowed = true
	if not allowed:
		return "class"
	if int(instance.get("required_level", 0)) > level:
		return "level"
	return ""


## The class's slots the instance may go into, in the paper doll's order.
func slots_for(instance: Dictionary) -> Array:
	var out: Array = []
	for s in _slots:
		if why_not(instance, s) == "":
			out.append(s)
	return out


func can_equip(instance: Dictionary, slot := "") -> bool:
	if slot != "":
		return why_not(instance, slot) == ""
	return not slots_for(instance).is_empty()


# The slot an instance goes to when none is named: the first free one it fits (a second ring
# goes to the other finger, a second one-handed weapon to the other hand), else the first.
func _pick_slot(instance: Dictionary) -> String:
	var fit := slots_for(instance)
	for s in fit:
		if not equipped.has(s):
			return s
	return String(fit[0]) if not fit.is_empty() else ""


# The slots that wearing `instance` in `slot` empties: the slot itself and, in the two hands,
# the other hand when either item takes both (the label "2-Hand" of the type: two_handed).
# The arsenal's slots do not block one another: each holds its own weapon, and the skill picks.
func _displaced(instance: Dictionary, slot: String) -> Array:
	var out: Array = []
	if equipped.has(slot):
		out.append(slot)
	var b := int(_body.get(slot, -1))
	var main: String = BODY_SLOTS[BODY_MAIN_HAND]
	var off: String = BODY_SLOTS[BODY_OFF_HAND]
	if b == BODY_MAIN_HAND and bool(instance.get("two_handed", false)) and equipped.has(off):
		out.append(off)
	if b == BODY_OFF_HAND and equipped.has(main) and bool(equipped[main].get("two_handed", false)):
		out.append(main)
	return out


## Wears an instance that is not in the bag (a reward, a starting item). What it displaces goes
## to the bag; false, and nothing changes, when that has no room or the item cannot be worn.
func equip(instance: Dictionary, slot := "") -> bool:
	if slot == "":
		slot = _pick_slot(instance)
	if slot == "" or why_not(instance, slot) != "":
		return false
	var out := _displaced(instance, slot)
	if not _room_for(out, TAB_NONE, -1):
		return false
	for s in out:
		_to_bag(s, -1)
	_wear(slot, instance)
	changed.emit()
	return true


## Wears the item of a cell. The worn item it displaces takes that cell.
func equip_from(tab: int, index: int, slot := "") -> bool:
	var inst := cell(tab, index)
	if inst.is_empty():
		return false
	if slot == "":
		slot = _pick_slot(inst)
	if slot == "" or why_not(inst, slot) != "":
		return false
	var out := _displaced(inst, slot)
	if not _room_for(out, tab, index):
		return false
	_bags[tab][index] = {}
	var first := true
	for s in out:
		_to_bag(s, index if first and tab_of(equipped[s]) == tab else -1)
		first = false
	_wear(slot, inst)
	bag_changed.emit(tab)
	changed.emit()
	return true


## Takes a worn item off into the bag (`to_index`: a free cell of its tab, -1 the first free).
func unequip(slot: String, to_index := -1) -> bool:
	if not equipped.has(slot):
		return false
	var tab := tab_of(equipped[slot])
	if to_index >= 0 and not cell(tab, to_index).is_empty():
		to_index = -1
	if to_index < 0 and free_cells(tab) == 0:
		return false
	_to_bag(slot, to_index)
	changed.emit()
	return true


## Takes a worn item out of the inventory altogether (dropped, sold).
func take_off(slot: String) -> Dictionary:
	if not equipped.has(slot):
		return {}
	var inst: Dictionary = equipped[slot]
	equipped.erase(slot)
	slot_changed.emit(slot, {})
	changed.emit()
	return inst


func _wear(slot: String, instance: Dictionary) -> void:
	equipped[slot] = instance
	slot_changed.emit(slot, instance)


# Whether the worn items of `out` fit into the bag, the cell (tab, index) being freed first.
func _room_for(out: Array, tab: int, index: int) -> bool:
	var need := {}
	for s in out:
		var t := tab_of(equipped[s])
		need[t] = int(need.get(t, 0)) + 1
	for t in need:
		var free := free_cells(int(t)) + (1 if int(t) == tab and index >= 0 else 0)
		if free < int(need[t]):
			return false
	return true


func _to_bag(slot: String, index: int) -> void:
	var inst: Dictionary = equipped[slot]
	var tab := tab_of(inst)
	if index < 0 or not (_bags[tab][index] as Dictionary).is_empty():
		index = _first_free(tab)
	equipped.erase(slot)
	if index >= 0:
		_bags[tab][index] = inst
	slot_changed.emit(slot, {})
	bag_changed.emit(tab)


# ======================================================================================
# The bag
# ======================================================================================

## The tab an item is kept on: ItemTypeDefinition.ePackSlot (see TAB_*); TAB_NONE = a counter.
func tab_of(instance: Dictionary) -> int:
	var pack := int(instance.pack_slot if instance.has("pack_slot") else _type(int(instance.get("type", 0))).get("ePackSlot", 0))
	return pack if _bags.has(pack) else (TAB_NONE if pack < 0 else TAB_GEAR)


func cells(tab: int) -> Array:
	return _bags.get(tab, [])


func cell(tab: int, index: int) -> Dictionary:
	var c: Array = _bags.get(tab, [])
	return c[index] if index >= 0 and index < c.size() else {}


func free_cells(tab: int) -> int:
	var n := 0
	for c in _bags.get(tab, []):
		if (c as Dictionary).is_empty():
			n += 1
	return n


func _first_free(tab: int) -> int:
	var c: Array = _bags.get(tab, [])
	for i in c.size():
		if (c[i] as Dictionary).is_empty():
			return i
	return -1


# The most of an item in one cell: ItemDefinition.nMaxStackSize (the instance's "stack"; 0 in
# the record = it does not stack, 1 here).
func _stack_limit(instance: Dictionary) -> int:
	return maxi(1, int(instance.get("stack", 1)))


# Two instances that may share a cell: the same item, and it stacks. (Items that stack have no
# rolled affixes: the bag's consumables, gems, keys.)
func _stacks_with(a: Dictionary, b: Dictionary) -> bool:
	return not a.is_empty() and not b.is_empty() and int(a.get("sno", -1)) == int(b.get("sno", -2)) and _stack_limit(a) > 1


## Puts an instance into the bag (picked up, bought, a reward): first onto the stacks of the
## same item (up to nMaxStackSize each), then into free cells of its tab, row by row. Returns
## how many did not fit (0 = all taken). An item of a counted type (ePackSlot -1) raises its
## counter instead: gold, a healing charge (up to potions_max; the rest is not taken).
func add(instance: Dictionary, count := -1) -> int:
	if instance.is_empty():
		return 0
	var n := count if count >= 0 else maxi(1, int(instance.get("count", 1)))
	var tab := tab_of(instance)
	if tab == TAB_NONE:
		# kept by type: asked of the storage once (a thing picked up in play comes at any time,
		# and the storage is not to be read while the game's worker reads it)
		var type_sno := int(instance.get("type", 0))
		if not _type_names.has(type_sno):
			_type_names[type_sno] = String(storage.sno_info(type_sno).get("name", ""))
		var type_name: String = _type_names[type_sno]
		if type_name == TYPE_POTION_DOSE:
			return n - add_potions(n)
		add_currency(CURRENCY_GOLD if type_name == TYPE_GOLD else int(instance.get("sno", 0)), n)
		return 0
	var limit := _stack_limit(instance)
	var c: Array = _bags[tab]
	var before := n
	if limit > 1:
		for i in c.size():
			if n > 0 and _stacks_with(c[i], instance):
				var room := limit - int(c[i].get("count", 1))
				var put := mini(room, n)
				if put > 0:
					c[i]["count"] = int(c[i].get("count", 1)) + put
					n -= put
	while n > 0:
		var at := _first_free(tab)
		if at < 0:
			break
		var one: Dictionary = instance.duplicate()
		one["count"] = mini(limit, n)
		n -= int(one.count)
		c[at] = one
	if n != before:
		bag_changed.emit(tab)
		changed.emit()
	return n


## Takes `count` of a cell's item out of the inventory (-1: the whole cell): dropped, sold,
## used. Returns what was taken (with its "count"), {} when the cell is empty.
func remove(tab: int, index: int, count := -1) -> Dictionary:
	var inst := cell(tab, index)
	if inst.is_empty():
		return {}
	var have := maxi(1, int(inst.get("count", 1)))
	var n := have if count < 0 else mini(count, have)
	if n <= 0:
		return {}
	var out: Dictionary = inst.duplicate()
	out["count"] = n
	if n >= have:
		_bags[tab][index] = {}
	else:
		inst["count"] = have - n
	bag_changed.emit(tab)
	changed.emit()
	return out


## Moves a cell's item within its tab: into a free cell, onto a stack of the same item (what
## does not fit stays behind), else the two change places.
func move(tab: int, from: int, to: int) -> bool:
	var c: Array = _bags.get(tab, [])
	if from == to or from < 0 or to < 0 or from >= c.size() or to >= c.size():
		return false
	var a: Dictionary = c[from]
	var b: Dictionary = c[to]
	if a.is_empty():
		return false
	if _stacks_with(a, b):
		var put := mini(_stack_limit(b) - int(b.get("count", 1)), int(a.get("count", 1)))
		if put <= 0:
			c[from] = b
			c[to] = a
		else:
			b["count"] = int(b.get("count", 1)) + put
			a["count"] = int(a.get("count", 1)) - put
			if int(a.count) <= 0:
				c[from] = {}
	else:
		c[from] = b
		c[to] = a
	bag_changed.emit(tab)
	changed.emit()
	return true


## Puts the tab in order. OURS (the game's own order is in its code): worn kinds first by the
## paper doll's slot, then by quality from the best, then by name; stacks of an item joined.
func sort_tab(tab: int) -> void:
	var c: Array = _bags.get(tab, [])
	var held: Array = []
	for i in c.size():
		if not (c[i] as Dictionary).is_empty():
			held.append(c[i])
		c[i] = {}
	held.sort_custom(func(a, b):
		var ka := [_sort_place(a), -int(a.get("quality", 0)), String(a.get("name", "")), int(a.get("sno", 0))]
		var kb := [_sort_place(b), -int(b.get("quality", 0)), String(b.get("name", "")), int(b.get("sno", 0))]
		return ka < kb)
	for inst in held:
		add(inst)
	bag_changed.emit(tab)
	changed.emit()


func _sort_place(instance: Dictionary) -> int:
	var body := body_slots(instance)
	var order: Array = WORN_BODY + [BODY_MAIN_HAND, BODY_OFF_HAND] + ARSENAL_BODY
	for i in order.size():
		if body.has(int(order[i])):
			return i
	return order.size()


# ======================================================================================
# Currencies and healing charges
# ======================================================================================

func gold() -> int:
	return int(currencies.get(CURRENCY_GOLD, 0))


## The most of a currency he can hold: GlobalData.arCurrencyCaps, by the currency's number (gold 999,999,999,999; the gambler's
## counter, 3, 25,000). 0: none is given (HYPOTHESIS: then there is no limit).
func currency_cap(currency: int) -> int:
	var caps: Array = Globals.list(storage, "arCurrencyCaps")
	return int(caps[currency]) if currency >= 0 and currency < caps.size() else 0


func add_currency(currency: int, amount: int) -> void:
	var had := int(currencies.get(currency, 0))
	var now := maxi(0, had + amount)
	var most := currency_cap(currency)
	if most > 0 and amount > 0 and now > most:
		now = maxi(had, most)      # what an older save has above it stays his
	currencies[currency] = now
	currency_changed.emit(currency, int(currencies[currency]))
	changed.emit()


func spend(currency: int, amount: int) -> bool:
	if int(currencies.get(currency, 0)) < amount:
		return false
	add_currency(currency, -amount)
	return true


## Adds healing charges up to potions_max; returns how many were taken.
func add_potions(n: int) -> int:
	var took := clampi(n, 0, potions_max - potions)
	if took > 0:
		potions += took
		potions_changed.emit(potions, potions_max)
		changed.emit()
	return took


## Uses one healing charge; false when none is left. What it heals is the potion item's:
## items.item(GlobalHealthPotionData.arHealthPotions[0].snoPotionItem).base.use (items.gd).
func use_potion() -> bool:
	if potions <= 0:
		return false
	potions -= 1
	potions_changed.emit(potions, potions_max)
	changed.emit()
	return true


# ======================================================================================
# What the worn items give
# ======================================================================================

# The rule's text as body slots; a slot it leaves out comes after, in our own order.
static func _counted_order(text: String) -> Array:
	var out: Array = []
	for part in (text + "," + COUNTED_BODY).split(",", false):
		var b := int(part)
		if BODY_SLOTS.has(b) and not out.has(b):
			out.append(b)
	return out


## The worn weapon in `slot`, or with no slot the one that is counted (the panel, the fight's
## numbers, the hero's right hand): the first held in the order of COUNTED (OURS). A caller that
## knows the skill's weapon passes the slot.
func weapon(slot := "") -> Dictionary:
	if slot != "":
		return equipped.get(slot, {})
	for b in COUNTED:
		var s: String = BODY_SLOTS[b]
		if equipped.has(s) and (equipped[s].get("base", {}) as Dictionary).has("damage"):
			return equipped[s]
	return {}


## The damage of the weapon an attack uses as (min, max): the instance's base.damage_min /
## damage_max (items.gd: the weapon type's own affix, attribute Weapon_Damage_Min, spread by
## GlobalData.flDefaultDamageVariance; hypotheses of that file). ZERO with no weapon.
func weapon_damage(slot := "") -> Vector2:
	var base: Dictionary = weapon(slot).get("base", {})
	if not base.has("damage"):
		return Vector2.ZERO
	return Vector2(float(base.get("damage_min", base.damage)), float(base.get("damage_max", base.damage)))


## Attacks per second of that weapon (base.speed: ItemTypeDefinition.arInnateStatList), 1 bare.
func weapon_speed(slot := "") -> float:
	return float((weapon(slot).get("base", {}) as Dictionary).get("speed", 1.0))


## The worn items' armour: the sum of base.armor (items.gd's hypothesis for the number).
func armor() -> int:
	var n := 0
	for s in equipped:
		n += int((equipped[s].get("base", {}) as Dictionary).get("armor", 0))
	return n


# ---- gems ----
# The game's (items.gd): which of its three effects a gem gives a thing (ItemDefinition.ptSocketedEffects by
# eSocketTarget: weapon, armour, jewelry), the attributes, their parameters and values. A gem's lines have the
# shape of affixes, so whoever counts affixes (items.gd owner_numbers, stats.gd wear, attribute()) counts them.

## What the gem gives the thing, as one line {kind: "gem", attributes, values, params}; {} nothing.
func gem_line(instance: Dictionary, gem_sno: int) -> Dictionary:
	var target := int(instance.get("socket_target", -1))
	if gem_sno <= 0 or target < 0:
		return {}
	var it: Dictionary = items.item(gem_sno)
	var effects: Array = it.get("socket_effects", [])
	var records = (it.get("record", {}) as Dictionary).get("ptSocketedEffects", [])
	for i in effects.size():
		if int(effects[i].target) != target:
			continue
		var params: Array = []
		for at in records[i].get("ptAttributes", []):
			params.append(int(at.get("nParam", -1)))
		return {"kind": "gem", "attributes": effects[i].attributes, "values": effects[i]["values"], "params": params}
	return {}


## The worn things, and one thing more with the lines of all their gems when there are any.
func worn_things() -> Array:
	var out: Array = equipped.values()
	var lines: Array = []
	for thing in equipped.values():
		for g in thing.get("gems", []):
			var line := gem_line(thing, int(g))
			if not line.is_empty():
				lines.append(line)
	if not lines.is_empty():
		out.append({"affixes": lines})
	return out


## Why the gem or rune cannot go into the thing: "" when it can.
##   "no_gem"      it is nothing that goes into a socket, or has no effect for this kind of thing
##   "one_socket"  a rune, and the thing has not the two sockets a word needs
##   "no_socket"   the thing has no free socket (with `swap`: none at all)
##   "same"        the very same lies in the socket already
##   "level"       the gem's nExplicitRequiredLevel, or the level runes open at, is above the hero's
func why_not_gem(instance: Dictionary, gem: Dictionary, swap := false, want := -1) -> String:
	if instance.is_empty() or gem.is_empty():
		return "no_gem"
	var sno := int(gem.get("sno", 0))
	var rune: bool = Runes.part(items, sno) != ""
	if not rune and gem_line(instance, sno).is_empty():
		return "no_gem"
	var why: String = Runes.why_not(items, instance, level) if rune else ""
	if why == "one_socket":
		return why
	var at := socket_for(instance, sno, want)
	if at < 0:
		return "no_socket"
	if held(instance, at) == sno:
		return "same"
	if held(instance, at) > 0 and not swap:
		return "no_socket"
	return "level" if why != "" or int(gem.get("required_level", 0)) > level else ""


## What lies in the thing's socket `at`: an item's SNO, 0 nothing.
func held(instance: Dictionary, at: int) -> int:
	var gems: Array = instance.get("gems", [])
	return int(gems[at]) if at >= 0 and at < gems.size() else 0


## The socket a gem goes into: for a rune the one with a rune of its part (a thing takes one of each), else the
## one asked for, else the first free one, else the last; -1 the thing has none.
func socket_for(instance: Dictionary, sno: int, want := -1) -> int:
	var n := int(instance.get("sockets", 0))
	var part: String = Runes.part(items, sno)
	if part != "":
		for i in n:
			if Runes.part(items, held(instance, i)) == part:
				return i
	if want >= 0 and want < n:
		return want
	for i in n:
		if held(instance, i) == 0:
			return i
	return n - 1


func _hold(instance: Dictionary, at: int, sno: int) -> void:
	var gems: Array = instance.get("gems", [])
	while gems.size() <= at:
		gems.append(0)
	gems[at] = sno
	instance["gems"] = gems


## Puts one gem or rune of a bag's cell into the thing (socket_for). With `swap` a taken socket's own goes back to
## the bag (the game's "SocketSwap"). Returns why_not_gem's word, or "room" when the bag has none for it.
func put_gem(instance: Dictionary, tab: int, index: int, swap := false, want := -1) -> String:
	var gem := cell(tab, index)
	var why := why_not_gem(instance, gem, swap, want)
	if why != "":
		return why
	var one: Dictionary = gem.duplicate()
	one["count"] = 1
	var at := socket_for(instance, int(gem.sno), want)
	var before := held(instance, at)
	var out: Dictionary = items.roll(before, level, 0) if before > 0 else {}
	remove(tab, index, 1)
	if not out.is_empty() and add(out, 1) > 0:
		add(one, 1)
		return "room"
	_hold(instance, at, int(one.sno))
	socketed.emit(instance, one, true)
	changed.emit()                           # the bag told it before the thing held the gem
	return ""


## Takes a gem or rune out into the bag, the one in the socket `from` or the last: "" | "empty" | "room". OURS that
## it is done here (rule inventory.unsocket_in_bag); in the game it is the jeweller's work, whose recipe asks for
## nothing (vendors.gd).
func take_gem(instance: Dictionary, from := -1) -> String:
	var at := from
	if at < 0:
		at = (instance.get("gems", []) as Array).size() - 1
		while at >= 0 and held(instance, at) == 0:
			at -= 1
	if held(instance, at) == 0:
		return "empty"
	var gem: Dictionary = items.roll(held(instance, at), level, 0)
	if gem.is_empty():
		return "empty"
	if add(gem, 1) > 0:
		return "room"
	_hold(instance, at, 0)
	socketed.emit(instance, gem, false)
	changed.emit()
	return ""


## The words the worn things' runes make (runes.gd words), in the order of the slots.
func rune_words() -> Array:
	return Runes.words(items, slots().filter(func(s): return equipped.has(s)).map(func(s): return equipped[s]))


## The sum of an attribute (its name in the attribute table, e.g. "Strength") over the affixes
## of the worn items, their gems and of `extra`: each affix's `attributes` and `values` side by side (items.gd).
func attribute(attr: String) -> float:
	var sum := 0.0
	for thing in worn_things() + extra:
		for a in thing.get("affixes", []):
			var names: Array = a.get("attributes", [])
			var values: Array = a.get("values", [])
			for i in mini(names.size(), values.size()):
				if String(names[i]) == attr and values[i] != null:
					sum += float(values[i])
	return sum


# ---- the hero's numbers on the character panel --------------------------------------------
# The four core numbers, in the game's own order (the panel's tooltips 1519..1522 and
# PlayerClassCoreStatBenefitEntry.eContributingCoreStat: 0 strength, 1 intelligence,
# 2 willpower, 3 dexterity); the names are the attribute table's.
const CORE_STATS := ["Strength", "Intelligence", "Willpower", "Dexterity"]
# OURS (the server gives a hero his attributes; no record holds a class's starting numbers or
# what a level adds). A class's record does say which core number feeds
# what (arCoreStatBenefit: entry 1 its skill damage, entry 2 the next benefit), so: every core
# number starts at CORE_BASE, the one of entry 1 at CORE_MAIN, the one of entry 2 at
# CORE_SECOND, and each level after the first adds CORE_PER_LEVEL to all four. For the
# barbarian that is strength 10, dexterity 8, the others 7.
static var CORE_BASE: int = Rules.whole("inventory.core_base", 7)
static var CORE_MAIN: int = Rules.whole("inventory.core_main", 10)
static var CORE_SECOND: int = Rules.whole("inventory.core_second", 8)
static var CORE_PER_LEVEL: int = Rules.whole("inventory.core_per_level", 1)
# The least share of a hit that armour and the rest let through, in toughness(): our formula's
# guard against a division by nothing.
static var LEAST_HARM: float = Rules.num("inventory.toughness_least_harm", 0.01)
const LEVEL_SCALING := 206158            # the table stats.gd reads too


## The index (CORE_STATS) of the core number the class's benefit `entry` is fed by, or -1:
## PlayerClassDefinition.arCoreStatBenefit[entry].unk_8754bdb[0].eContributingCoreStat.
func core_stat_of_benefit(entry: int) -> int:
	var list = _kept_json(class_sno).get("arCoreStatBenefit", [])
	if not (list is Array) or entry < 0 or entry >= list.size() or not (list[entry] is Dictionary):
		return -1
	for k in list[entry]:
		var rows = list[entry][k]
		if rows is Array and not rows.is_empty() and rows[0] is Dictionary and rows[0].has("eContributingCoreStat"):
			return int(rows[0].eContributingCoreStat)
	return -1


## The hero's own core number at this level, without his things. OURS, not the game's (the rules
## inventory.core_*, above): no record gives it.
func core_own(attr: String) -> int:
	var i := CORE_STATS.find(attr)
	if i < 0:
		return 0
	var own := CORE_BASE
	if i == core_stat_of_benefit(1):
		own = CORE_MAIN
	elif i == core_stat_of_benefit(2):
		own = CORE_SECOND
	return own + CORE_PER_LEVEL * maxi(0, level - 1)


## The own ones of all four, for items.gd owner_numbers() (`core`).
func core_owns() -> Dictionary:
	var out := {}
	for k in CORE_STATS:
		out[k] = float(core_own(k))
	return out


## A core number (a name of CORE_STATS) as the panel shows it: "<name>_Total" by the attribute
## table's formula (items.gd owner_numbers: his own, ours, and all the worn lines give, those
## to all core numbers and the percentages too), the same number the powers' texts count with.
func core_stat(attr: String) -> int:
	if CORE_STATS.find(attr) < 0:
		return roundi(attribute(attr))
	var own := core_own(attr)
	var sums: Dictionary = items.owner_numbers(worn_things() + extra, {}, Vector2.ZERO, {attr: float(own)})
	return roundi(float(sums.get(attr + "_Total", own + attribute(attr))))


## The panel's "weapon damage": the swung weapon's damage a second, the middle of its spread
## times its attacks a second (OURS for the way they go together) and 1 + Main_Hand_Damage_Percent_Bonus, as
## the character window's own formula has it (stats.gd).
func weapon_dps(slot := "") -> float:
	var d := weapon_damage(slot)
	return (d.x + d.y) * 0.5 * weapon_speed(slot) * (1.0 + attribute("Main_Hand_Damage_Percent_Bonus"))


## viewer/stats.gd of the fight (what the things and the nodes give told to it by wear()): armour, resistance and
## life are then the very numbers a fight counts with. Null (a check, the menu): counted here, from
## the armour of the things alone.
var fight = null


## The hero's whole armour: Armor_Total of the attribute table in the fight's count.
func armor_total() -> float:
	var v = fight.attribute("Armor_Total", level) if fight != null else null
	return float(v) if v != null else float(armor())


## The share of a physical hit the worn armour takes away, from the level's row of LevelScaling:
## flArmorDamageReductionScalar (0.9: the most armour can take) and nArmorDampingFactor (the
## armour that takes half of that). OURS for the way they go together, scalar x armour /
## (armour + damping): the game's formula is in its code. The row's own nPlayerEstimatedArmor
## (157 at level 2, damping 126) gives 0.5 by it.
func armor_reduction() -> float:
	var row := _level_row()
	var a := armor_total()
	var damping := float(row.get("nArmorDampingFactor", 0))
	if a <= 0.0 or a + damping <= 0.0:
		return 0.0
	return clampf(float(row.get("flArmorDamageReductionScalar", 0.0)) * a / (a + damping), 0.0, float(fight.most_armor) if fight != null else 1.0)


## The panel's "toughness" for a hero of `life` (his own at this level when none is given): the
## harm it takes to fell him, the life over what is let through: in the fight's count (let_through) armour,
## resistance and the reductions. The statistics window's row "toughness" asks GetAverageToughness() and tells
## GetToughness(0) to (5) under it (hero_numbers.gd). HYPOTHESIS: the plain mean of those six.
func toughness(life := -1.0) -> float:
	return range(6).reduce(func(sum, kind): return sum + toughness_to(kind, life), 0.0) / 6.0


## The same against one kind of damage (eDamageType).
func toughness_to(kind: int, life := -1.0) -> float:
	var through: float = fight.let_through(level, kind) if fight != null else 1.0 - armor_reduction()
	return (life if life > 0.0 else whole_life()) / maxf(through, LEAST_HARM)


## The hero's life with what he wears and his nodes give.
func whole_life() -> float:
	return float(fight.hero_life(level)) if fight != null else base_life()


## A hero's life at this level with nothing worn, as stats.gd player_life has it: the globals'
## (1360) ptContent[0].flHealthBase times the level's flHPScalar.
const GLOBALS := 1360
func base_life() -> float:
	var content = _kept_json(GLOBALS).get("ptContent", [])
	var base := float(content[0].get("flHealthBase", 0.0)) if content is Array and not content.is_empty() and content[0] is Dictionary else 0.0
	return base * float(_level_row().get("flHPScalar", 1.0))


# The records the panel's numbers are read from, kept (the class, the globals).
var _kept := {}
func _kept_json(sno: int) -> Dictionary:
	if not _kept.has(sno):
		_kept[sno] = _json(sno)
	return _kept[sno]


var _level_rows := {}                    # nLevel -> the row of LevelScaling
func _level_row() -> Dictionary:
	if _level_rows.is_empty():
		var data = _json(LEVEL_SCALING).get("ptData", [])
		if data is Array and not data.is_empty() and data[0] is Dictionary:
			for r in data[0].get("tEntries", []):
				if r is Dictionary:
					_level_rows[int(r.get("nLevel", 0))] = r
	return _level_rows.get(level, {})


## The worn items a body shows: {slot, body, sno, actor}. actor is ItemDefinition.snoActor (the
## item's own actor: a weapon's model); armour is drawn by the class and body's look of that
## item (hero_body.gd / the wardrobe decide how), so its item SNO is given too.
func worn_actors() -> Array:
	var out: Array = []
	for s in _slots:
		if not equipped.has(s):
			continue
		var inst: Dictionary = equipped[s]
		var rec: Dictionary = inst.get("record", {})
		out.append({"slot": s, "body": int(_body[s]), "sno": int(inst.get("sno", 0)), "actor": _ref(rec.get("snoActor"))})
	return out


## The class's starting items (items.starting_items: {sno, slot}; that file's own rule, not in
## the client's records), made at the hero's level and worn; what cannot be worn goes to the bag.
func fill_starting(seed := 0) -> void:
	var t0 := Time.get_ticks_msec()
	var first: Array = items.starting_items(class_sno)
	var t1 := Time.get_ticks_msec()
	_fill_with(first, seed)
	print("inventory: a new hero's things: the list of them %d ms (items.gd starting_items), made and worn %d ms" % [t1 - t0, Time.get_ticks_msec() - t1])


func _fill_with(first: Array, seed: int) -> void:
	for e in first:
		var inst: Dictionary = items.roll(int(e.sno), level, seed)
		if inst.is_empty():
			continue
		inst["count"] = 1
		# the place the class's look names (the game's number of it: a barbarian's two axes go to
		# the two hands of his dual-wield place), else the slot by name, else the first that fits
		var slot := String(BODY_SLOTS.get(int(e.get("body", -1)), ""))
		if not _body.has(slot):
			slot = String(e.get("slot", ""))
		if not _body.has(slot):
			slot = ""
		if not equip(inst, slot) and not (slot != "" and equip(inst)):
			add(inst)


# ======================================================================================
# Records
# ======================================================================================

## The class of a hero's actor: the PlayerClassDefinition (group 74) whose snoActorMale or
## snoActorFemale is the actor (barbarianM 176832 -> Barbarian 169776). 0 when none.
static func class_of_actor(p_storage, actor: int) -> int:
	for en in p_storage.toc_entries(74):
		var text: String = p_storage.record_json(int(en.id))
		var r = JSON.parse_string(text) if text != "" else null
		if not (r is Dictionary):
			continue
		for key in ["snoActorMale", "snoActorFemale"]:
			var v = r.get(key)
			if v is Dictionary and int(v.get("sno", -1)) == actor:
				return int(en.id)
	return 0


func _json(sno: int) -> Dictionary:
	if sno <= 0:
		return {}
	var text: String = storage.record_json(sno)
	if text == "":
		return {}
	var r = JSON.parse_string(text)
	return r if r is Dictionary else {}


# The item type's record (ItemTypeDefinition), kept: only arBodySlots and ePackSlot are used.
func _type(sno: int) -> Dictionary:
	if sno <= 0:
		return {}
	if not _types.has(sno):
		_types[sno] = _json(sno)
	return _types[sno]


func _ref(v) -> int:
	if v is Dictionary:
		return int(v.get("sno", -1))
	if v is float or v is int:
		return int(v)
	return -1


# ======================================================================================
# Saving (save_game.gd's "bag" part; the currencies are the account's "purse")
# ======================================================================================

# OURS as a whole (the game keeps a hero's things on its servers; opisy/zapis_gry.md p. 2.3).
# The part:
#   level, potions, potions_max
#   worn      {slot: thing}             the slots by this file's names (BODY_SLOTS)
#   cells     [{tab, cell, item}]       the bag's taken cells, tab by tab
#   waiting   [thing]                   things a load found no cell for: kept, tried again at the
#                                       next load (absent when there are none)
#   purse     {currency: amount}        only while nobody has asked for purse(): with a purse
#                                       keeper the currencies are the account's and not written here
# A thing is items.to_save()'s. A thing the game has no more is passed over; a thing whose slot
# or cell is gone or taken goes to the first free cell of its tab.

var _waiting: Array = []                 # things a load found no cell for (instances)


func to_save() -> Dictionary:
	var worn := {}
	for slot in _slots:
		if equipped.has(slot):
			var t: Dictionary = items.to_save(equipped[slot])
			if not t.is_empty():
				worn[String(slot)] = t
	var held: Array = []
	for tab in TABS:
		var c: Array = _bags[tab]
		for i in c.size():
			if (c[i] as Dictionary).is_empty():
				continue
			var t: Dictionary = items.to_save(c[i])
			if not t.is_empty():
				held.append({"tab": int(tab), "cell": i, "item": t})
	var d := {"level": level, "potions": potions, "potions_max": potions_max, "worn": worn, "cells": held}
	var waiting: Array = []
	for inst in _waiting:
		var t: Dictionary = items.to_save(inst)
		if not t.is_empty():
			waiting.append(t)
	if not waiting.is_empty():
		d["waiting"] = waiting
	if _purse == null:
		d["purse"] = _currencies_to_save()
	return d


## Takes a saved part: everything worn and carried is the part's from now on. A field it lacks
## is the starting state (nothing worn, an empty bag, the charges full); the level stays.
func from_save(d: Dictionary) -> void:
	level = maxi(1, int(d.get("level", level)))
	potions_max = maxi(0, int(d.get("potions_max", POTIONS_START)))
	potions = clampi(int(d.get("potions", potions_max)), 0, potions_max)
	equipped = {}
	for tab in TABS:
		var fresh: Array = []
		for i in COLUMNS * ROWS:
			fresh.append({})   # (a Dictionary of its own for each cell)
		_bags[tab] = fresh
	_waiting = []
	var loose: Array = []                # things without a place of their own
	var worn = d.get("worn")
	if worn is Dictionary:
		for key in worn:
			var inst: Dictionary = items.from_save(worn[key]) if worn[key] is Dictionary else {}
			if inst.is_empty():
				continue
			var slot := str(key)
			if _body.has(slot) and not equipped.has(slot) and why_not(inst, slot) != "slot":
				equipped[slot] = inst
			else:
				loose.append(inst)
	var held = d.get("cells")
	if held is Array:
		for e in held:
			if not (e is Dictionary) or not (e.get("item") is Dictionary):
				continue
			var inst: Dictionary = items.from_save(e.item)
			if inst.is_empty():
				continue
			var tab := int(e.get("tab", TAB_NONE))
			var at := int(e.get("cell", -1))
			if _bags.has(tab) and at >= 0 and at < (_bags[tab] as Array).size() and (_bags[tab][at] as Dictionary).is_empty():
				_bags[tab][at] = inst
			else:
				loose.append(inst)
	var waiting = d.get("waiting")
	if waiting is Array:
		for w in waiting:
			var inst: Dictionary = items.from_save(w) if w is Dictionary else {}
			if not inst.is_empty():
				loose.append(inst)
	for inst in loose:
		var tab := tab_of(inst)
		if tab == TAB_NONE:
			tab = TAB_GEAR
		var at := _first_free(tab)
		if at >= 0:
			_bags[tab][at] = inst
		else:
			_waiting.append(inst)
	if not _waiting.is_empty():
		print("inventory: %d saved things found no free cell; they wait in the save" % _waiting.size())
	if _purse == null:
		_currencies_from_save(d.get("purse") if d.get("purse") is Dictionary else {}, false)
	for slot in _slots:
		slot_changed.emit(slot, equipped.get(slot, {}))
	for tab in TABS:
		bag_changed.emit(tab)
	potions_changed.emit(potions, potions_max)
	changed.emit()


# The currencies as a save holds them: {currency (its number as text): amount}, by number; gold
# always, another only when the hero has any.
func _currencies_to_save() -> Dictionary:
	var keys: Array = []
	for k in currencies:
		if int(k) != CURRENCY_GOLD and int(currencies[k]) > 0:
			keys.append(int(k))
	keys.sort()
	var out := {str(CURRENCY_GOLD): gold()}
	for k in keys:
		out[str(k)] = int(currencies[k])
	return out


func _currencies_from_save(d: Dictionary, tell := true) -> void:
	currencies = {CURRENCY_GOLD: 0}
	for k in d:
		if str(k).is_valid_int() and (d[k] is float or d[k] is int):
			currencies[int(str(k))] = maxi(0, int(d[k]))
	for c in currencies:
		currency_changed.emit(int(c), int(currencies[c]))
	if tell:
		changed.emit()


## The keeper of the currencies for the account's file (save_game.gd attach_account("purse", ...)):
## in the game they are the account's, one purse for all its heroes. Once it is asked for, the
## bag's own part no longer writes or reads them.
func purse() -> RefCounted:
	if _purse == null:
		_purse = Purse.new(self)
	return _purse


class Purse extends RefCounted:
	var _of: WeakRef                     # the inventory (not held: it holds this)

	func _init(inventory: RefCounted) -> void:
		_of = weakref(inventory)

	## {currency: amount}, as the bag's "purse" above.
	func to_save() -> Dictionary:
		var inv = _of.get_ref()
		return inv._currencies_to_save() if inv != null else {}

	## Takes the saved amounts and tells the panel (currency_changed, changed).
	func from_save(d: Dictionary) -> void:
		var inv = _of.get_ref()
		if inv != null:
			inv._currencies_from_save(d)
