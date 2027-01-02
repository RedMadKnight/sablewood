# Vendors, craftsmen and the other persons of service, described from the game's records.
#
#   const Vendors = preload("res://viewer/vendors.gd")
#   var vendors := Vendors.new(storage, items)       # items: viewer/items.gd (Items)
#
#   vendors.service(actor_sno) -> Dictionary    what the actor's records say ({} = no service)
#   vendors.kind(actor_sno) -> String           "" | "vendor_weapons" | "vendor_armor" | "healer" |
#                                               "crafter_blacksmith" | "stash" | ... (the name of the
#                                               actor's ActorService record, lower case)
#   vendors.category(actor_sno) -> String       "" | "vendor" | "crafter" | "healer" | "stable" |
#                                               "stash" | "wardrobe" | "mailbox" | "other"
#   vendors.shown_name(actor_sno) -> String     the service's shown name
#   vendors.mark(actor_sno) -> Dictionary       {icon, locked_icon, visible, locked}: the picture
#                                               handles of the mark (ui_dialog.gd image())
#   vendors.unlocked(actor_sno) -> bool
#   vendors.stock(actor_sno, level, class_sno, seed) -> Array    instances (items.roll) + "price",
#                                               "price_currency", "vendor"
#   vendors.price_buy(instance, actor_sno := -1) -> int
#   vendors.price_sell(instance) -> int
#   vendors.currency(actor_sno) -> int          what the vendor is paid in (0 = gold)
#   vendors.buy(actor_sno, instance, inventory) -> String        "" done, else why not
#   vendors.sell(actor_sno, inventory, tab, index) -> String
#   vendors.buyback -> Array of {instance, price}; vendors.buy_back(index, inventory) -> String
#   vendors.heal(actor_sno, inventory) -> Dictionary             a healer's doing
#   vendors.services(actor_sno) -> Array of Dictionary           what can be done there
#   vendors.recipes(service) -> Array of Dictionary              the recipes of one service
#   vendors.recipe_cost(recipe, power) -> int ; vendors.can_craft(recipe, inventory, level) -> String
#   vendors.craft(recipe, inventory, level, seed) -> Dictionary
#
# Item data comes from viewer/items.gd alone, the bag and the money from viewer/inventory.gd.
# The rules stand at the code that applies them, each with the record fields it comes from.
# "ours" marks what the game's files do not hold. THE BIG ONE: a vendor's stock is not in the
# client's files (VendorDefinition has no list of goods; the loot tables are empty at the client).
# stock() is our stand-in (OURS).
extends RefCounted

const GameText = preload("res://viewer/game_text.gd")
const Rules = preload("res://viewer/rules.gd")   # our own rules: rules_default.json, edited on the DevTools screen

# ---- where the records are -------------------------------------------------------------------
const GROUP_ITEM_TYPES := 98
const GROUP_CRAFTERS := 100       # CrafterDefinition (13 records: Blacksmith, Alchemist, Jeweler, ...)
const GROUP_GLOBALS := 21
const GLOBAL_SERVICES := "service_npcs"   # the globals' record 973657: GlobalServiceNPCData

# ActorDefinition.ptMonsterData[0].tNPCServiceData.eServiceType. The numbers have no names in the
# files; read from the actors that carry them (HYPOTHESIS for 3 and 6 by the actors' names and
# their ActorService records; 2, 4, 5 not met):
#   0  NPC_Frac_Prologue_Vendor_Weapons 511812, TWN_Frac_Nostrava_Vendor_Weapons 562041,
#      TWN_Step_Onyx_Vendor_Armor 664677: snoVendor set, eVendorType set           -> a shop
#   1  TWN_Frac_Nostrava_Crafter_Blacksmith 737095: eCrafterType 0                 -> a craftsman
#   3  NPC_Frac_Prologue_Vendor_Potions 511725, TWN_Frac_Nostrava_Service_Healer 608559,
#      both with the ActorService "Healer" 2024252                                 -> a healer
#   6  TWN_Frac_Nostrava_Service_StableMaster 547526                               -> a stable master
const SERVICE_VENDOR := 0
const SERVICE_CRAFTER := 1
const SERVICE_HEALER := 3
const SERVICE_STABLE := 6
const SERVICE_MERCENARY := 5      # one of the Den who belongs to a mercenary (eMercenaryClass)
const Barter = preload("res://viewer/mercenary_barter.gd")
const SERVICE_CATEGORY := {0: "vendor", 1: "crafter", 3: "healer", 6: "stable"}

# ActorDefinition.eActorGizmoType of the Stash actor 139493 (its service is the ActorService
# "Stash" 2024208, which has no flag of its own). HYPOTHESIS that 25 means a stash.
const GIZMO_STASH := 25

# OURS (the stand-in for the server's stock): what a shop of an eVendorType sells, as items.gd
# kinds. 0 and 1 are read from the actors above (their VendorDefinition records are named
# Legacy_Weapon_Vendor 2195192 and Legacy_Armor_Vendor 2193329); 2 is a HYPOTHESIS from the next
# record's name, Legacy_Jewelry_Vendor 2195198. The other types (gambler, PvP, seasonal: they
# take other currencies) get no stand-in stock.
# 5 is the gambler's (TWN_Scos_Cerrigar_Vendor_Gambler 869116 -> Legacy_Gambling_Vendor 2195230,
# eCurrency 3): OURS that it offers every kind of worn thing (the game sells a kind unseen and
# rolls the thing on its server).
const VENDOR_STOCK := {0: ["weapon", "offhand"], 1: ["armor"], 2: ["jewelry"], 5: ["weapon", "offhand", "armor", "jewelry"]}
# ours, rules "vendors.stock_count" (12: how many goods; the game's list scrolls: Shop_list) and
# "vendors.stock_tries" (60: draws per wanted item before giving up)
# ours: how often each quality is offered, among those the item may have (items.gd qualities):
# rules "vendors.stock_weight_normal" 2, "_magic" 5, "_rare" 3; other qualities are not offered
func _stock_weight(quality: int) -> float:
	match quality:
		0: return Rules.num("vendors.stock_weight_normal", 2.0)
		1: return Rules.num("vendors.stock_weight_magic", 5.0)
		2: return Rules.num("vendors.stock_weight_rare", 3.0)
	return 0.0
# ours: the most things kept for buying back. The game's row (Shop 4038, buybackBag) is 614 wide
# and a cell of it (Shop_Item_Window) 90: six fit.
# rule "vendors.buyback_max" (6)

# CrafterTabDefinition.eTabType -> our name of what the tab does. HYPOTHESIS, read from the names
# of the 32 tab records that carry each number:
#   0 CraftGems, CraftElixirs, RefineResources, ForgeEquipment, ...  1 EnchantItems
#   2 ImprintAspects   3 RepairItems   4 SalvageItems, SalvageGems, SalvageSigils, ...
#   7 AddSockets   8 Unsocket   9 TemperItems   13 CraftPitKeys   14 MasterworkItems
#   16 CraftUndercityKeys   18 Horadric_Cube_Main   19 CraftLootFocusDungeon
const TAB_KINDS := {0: "craft", 1: "enchant", 2: "imprint", 3: "repair", 4: "salvage", 7: "add_socket",
	8: "unsocket", 9: "temper", 13: "craft_key", 14: "masterwork", 16: "tribute", 18: "cube", 19: "loot_focus"}
# RecipeDefinition.eRecipeType -> our name. HYPOTHESIS, read from recipes that carry each number:
#   0 Recipe_GemFromFragment_*, recipe_Elixir_* (a named item is made)   3 Recipe_AddSocket
#   4 Recipe_Unsocket   6 Recipe_Upgrade_Potion_N   7 Recipe_Item_Upgrade_*   8 Recipe_Enchant
#   9 EGD_MSWK_Recipe_Tier_* (a dungeon key)
# 16: the blacksmith's recipes of making gear (recipe_Blacksmith_CraftMagic_1HAxe 2602277:
# snoItem = the piece shown, snoTreasureClass = the table the made piece is drawn from, which the
# client does not hold, so craft() rolls snoItem itself (ours); snoActiveCondition e.g.
# PlayerUses1HAxes). HYPOTHESIS for the name of the type.
const RECIPE_KINDS := {0: "craft", 3: "add_socket", 4: "unsocket", 6: "potion", 7: "upgrade", 8: "enchant", 9: "craft_key", 16: "craft"}
# Which recipes a tab that makes nothing itself works by (tab kind -> recipe kind). HYPOTHESIS.
const TAB_RECIPES := {"enchant": "enchant", "add_socket": "add_socket", "unsocket": "unsocket", "craft_key": "craft_key"}
# What this file can carry out; the other services are listed and shown, not done:
#   craft, craft_key   by the recipe's records (craft())
#   potion             by the recipe's records; ours what the tier does (upgrade_potion())
#   repair, salvage    ours as rules, the records name only the tabs ("Durability and repair",
#                      "Salvage" below)
#   add_socket, unsocket   the jeweller's: the cost by the tab's recipe (Recipe_AddSocket,
#                      Recipe_Unsocket), the doing by items.gd ("Sockets and gems" below)
#   imprint            the occultist's: the cost by CrafterDefinition.arImprintRecipesFromAspects,
#                      the doing by items.gd ("Aspects" below)
#   enchant            the occultist's: the cost by the tab's recipe and GlobalData's formula,
#                      the doing by items.gd ("Enchanting" below; the draw of the new line is
#                      the server's, OURS there)
#   temper, masterwork, cube   the works of crafting.gd (crafting.works, crafting.do)
const DOABLE := ["craft", "craft_key", "potion", "repair", "salvage", "add_socket", "unsocket", "imprint", "enchant", "temper", "masterwork", "cube"]

const Crafting = preload("res://viewer/crafting.gd")

var storage
var items                          # viewer/items.gd
var crafting                       # viewer/crafting.gd: what is done to a thing, drawn results
## Called with a condition's SNO, returns whether it holds; unset: storage.condition_holds.
var condition_check: Callable
var buyback: Array = []            # {instance, price, currency}, newest first

var _services := {}                # actor sno -> service()
var _records := {}                 # sno -> record
var _crafters = null               # eCrafterType -> CrafterDefinition sno
var _globals = null                # GlobalServiceNPCData
var _pools := {}                   # items.gd kind -> Array of item type SNOs
var _pools_ready := false
var _stocks := {}                  # [actor, level, class, seed] -> Array


func _init(p_storage, p_items) -> void:
	storage = p_storage
	items = p_items
	crafting = Crafting.new(self)


# ======================================================================================
# Who offers what
# ======================================================================================

## What makes an actor a person of service:
##   ActorDefinition.ptMonsterData[0].tNPCServiceData (NPCServiceData):
##     eServiceType     what the person does (SERVICE_*)
##     eVendorType      a shop's kind; snoVendor -> VendorDefinition (group 169): its currency,
##                      price markup, buy-back, restock and the talks said at its events
##     eCrafterType     a craftsman's kind -> the CrafterDefinition (group 100) with the same
##                      eCrafterType (no field points at the record; the 13 are read and matched)
##     flPriceMarkup, eCurrencyType    the person's own price factor and currency
##   ActorDefinition.snoActorService -> ActorServiceDefinition (group 167): the service's name,
##     its mark (hIconImage, hLockedIconImage), snoVisibleCondition, arLockConditions, and the
##     flags fIsWardrobe, fIsStablemaster, fIsMailbox. An actor that is no monster (the Stash, a
##     gizmo) has only this.
##   ActorDefinition.ptMonsterData[0].flNPCInteractDistance: from how far it is used.
## Whether everything service(), category() and mark() tell of the actor is already read (they
## then touch no record: safe on the main thread beside a job of the worker).
func knows(actor_sno: int) -> bool:
	return _services.has(actor_sno) and ((_services[actor_sno] as Dictionary).is_empty() or _marked.has(actor_sno))


## The same for service() and category() alone.
func knows_service(actor_sno: int) -> bool:
	return _services.has(actor_sno)


var _marked := {}                  # actors mark() was read for once (its records and conditions are kept)


func service(actor_sno: int) -> Dictionary:
	if _services.has(actor_sno):
		return _services[actor_sno]
	var out := {}
	var a := _read_record(actor_sno)          # asked of every actor met: what it says is kept, not the record
	if a.get("__type", "") == "ActorDefinition":
		var sd := {}
		var reach := 0.0
		var md = a.get("ptMonsterData")
		if md is Array and not (md as Array).is_empty() and md[0] is Dictionary:
			if md[0].get("tNPCServiceData") is Dictionary:
				sd = md[0].tNPCServiceData
			reach = float(md[0].get("flNPCInteractDistance", 0.0))
		var stype := int(sd.get("eServiceType", -1))
		var svc_sno := _ref(a.get("snoActorService"))
		var svc := _record(svc_sno)
		if stype >= 0 or not svc.is_empty():
			var cat := String(SERVICE_CATEGORY.get(stype, "other"))
			if stype < 0:
				# no service data of its own: by the ActorService record's flags
				if int(svc.get("fIsWardrobe", 0)) != 0:
					cat = "wardrobe"
				elif int(svc.get("fIsStablemaster", 0)) != 0:
					cat = "stable"
				elif int(svc.get("fIsMailbox", 0)) != 0:
					cat = "mailbox"
				elif int(a.get("eActorGizmoType", -1)) == GIZMO_STASH:
					cat = "stash"
			var vendor_sno := _ref(sd.get("snoVendor"))
			var crafter_type := int(sd.get("eCrafterType", -1))
			out = {
				"actor": actor_sno,
				"category": cat,
				"service_type": stype,
				"vendor_type": int(sd.get("eVendorType", -1)),
				"vendor": vendor_sno if cat == "vendor" else -1,
				"crafter_type": crafter_type if cat == "crafter" else -1,
				"crafter": _crafter_of(crafter_type) if cat == "crafter" else -1,
				"markup": float(sd.get("flPriceMarkup", 1.0)),
				"npc_currency": int(sd.get("eCurrencyType", 0)),
				"reach": reach,
				"mercenary": int(sd.get("eMercenaryClass", -1)) if stype == SERVICE_MERCENARY else -1,      # mercenary_play.gd
				"actor_service": svc_sno,
				"kind": String(svc.get("name", "")).to_lower() if not svc.is_empty() else cat,
			}
	_services[actor_sno] = out
	if not out.is_empty():
		_names_todo.append(actor_sno)
	return out


## The actor's kind: the name of its ActorService record in lower case ("vendor_weapons",
## "vendor_armor", "vendor_jeweler", "healer", "vendor_stablemaster", "crafter_blacksmith",
## "crafter_alchemist", "crafter_occultist", "crafter_jeweler", "stash", "wardrobe", ...: 69
## records in group 167); the category when the actor names none; "" when it offers nothing.
func kind(actor_sno: int) -> String:
	return String(service(actor_sno).get("kind", ""))


func category(actor_sno: int) -> String:
	return String(service(actor_sno).get("category", ""))


## The service's shown name: the text "Name" of the ActorService record, else of the craftsman's
## record, else the actor's own name.
func shown_name(actor_sno: int) -> String:
	return String(_names_of(actor_sno)[0])


## The actor's own name (the text "Name" of its record), "" when it has none.
func own_name(actor_sno: int) -> String:
	return String(_names_of(actor_sno)[1])


# [the service's shown name, the actor's own name], read once: the first text of a record costs
# most of a second (measured: 0.7 s for a person's name when the window opens), so the play
# reads them ahead on the worker (read_names) for every actor of service it has met.
var _names := {}                   # actor -> [shown name, own name]
var _names_todo: Array = []        # actors of service whose names are not read yet
func _names_of(actor_sno: int) -> Array:
	if _names.has(actor_sno):
		return _names[actor_sno]
	var sv := service(actor_sno)
	if sv.is_empty():
		return ["", ""]
	var own := _shown(storage.text(actor_sno, "Name"))
	var shown := ""
	for sno in [int(sv.actor_service), int(sv.crafter)]:
		if sno > 0 and shown == "":
			shown = _shown(storage.text(sno, "Name"))
	if shown == "":
		shown = own if own != "" else String(storage.sno_info(actor_sno).get("name", ""))
	_names[actor_sno] = [shown, own]
	return _names[actor_sno]


## How many actors of service wait for their names to be read.
func names_todo() -> int:
	return _names_todo.size()


## Reads those names (for the worker's thread; the main one asks for no new actor meanwhile).
func read_names() -> void:
	while not _names_todo.is_empty():
		_names_of(int(_names_todo.pop_back()))


## The mark of the service, for the minimap and over the head:
##   ActorServiceDefinition.hIconImage, hLockedIconImage (picture handles; ui_dialog.gd image()).
##   visible: snoVisibleCondition holds; locked: see unlocked().
## Checked: the persons of service have ActorDefinition.ptUIData[0].hMinimapIcon 0 (only the
## Stash has its own, the same handle as its service's hIconImage, 523040772), so the service's
## picture is the only one the records give. HYPOTHESIS (not verified on a
## screen of the game): the same picture stands on the minimap and over the head.
func mark(actor_sno: int) -> Dictionary:
	var sv := service(actor_sno)
	if sv.is_empty():
		return {}
	var svc := _record(int(sv.actor_service))
	_marked[actor_sno] = true
	return {
		"icon": int(svc.get("hIconImage", 0)),
		"locked_icon": int(svc.get("hLockedIconImage", 0)),
		"visible": _holds(_ref(svc.get("snoVisibleCondition"))),
		"locked": not unlocked(actor_sno),
		"hide_name": int(svc.get("fHideServiceName", 0)) != 0,
	}


## Whether the service is open to the hero now: every ActorServiceDefinition.arLockConditions[]
## .snoCondition holds (Crafter_Occultist: CrafterOccultistUnlock 1324638 = level 25 or a quest;
## Crafter_Jeweler: CrafterJewelerUnlock 1325409 = level 1; the shops and the healer have none),
## and for a craftsman every CrafterDefinition.arCrafterInteractConditions[].snoCondition.
## HYPOTHESIS: that a lock condition opens the service when it HOLDS (the records' names say
## "...Unlock").
func unlocked(actor_sno: int) -> bool:
	var sv := service(actor_sno)
	if sv.is_empty():
		return false
	for l in _array(_record(int(sv.actor_service)).get("arLockConditions")):
		if l is Dictionary and not _holds(_ref(l.get("snoCondition"))):
			return false
	if int(sv.crafter) > 0:
		for c in _array(_record(int(sv.crafter)).get("arCrafterInteractConditions")):
			if c is Dictionary and not _holds(_ref(c.get("snoCondition"))):
				return false
	return true


## Whether unlocked() can be answered from what is kept, without a read.
func knows_unlocked(actor_sno: int) -> bool:
	if not _services.has(actor_sno):
		return false
	var sv := service(actor_sno)
	for ask in [["actor_service", "arLockConditions"], ["crafter", "arCrafterInteractConditions"]]:
		var sno := int(sv.get(ask[0], -1))
		if sno <= 0:
			continue
		if not _records.has(sno):
			return false
		for c in _array(_record(sno).get(ask[1])):
			if c is Dictionary and _ref(c.get("snoCondition")) > 0 and not condition_check.is_valid() and _held.get(_ref(c.snoCondition)) == null:
				return false
	return true


## The shop's record (VendorDefinition) as plain values, {} when the actor is no shop:
##   eCurrency -> currency, flPriceMarkup -> markup, fSupportsBuyback -> buyback,
##   snoRestockWorldState -> restock_state (Global_Vendor_WorldState 207020 for most; the record
##   is empty at the client: when the goods change is the server's), fShowRestockTimer -> timer,
##   fSupportsManualRestock / uManualRestockCost / eManualRestockCurrency -> a paid restock,
##   hLogoImage -> logo (0: GlobalServiceNPCData.hDefaultVendorLogo), snoPortraitWorld -> the
##   world the vendor's portrait is shot in, arEventConversations[5] -> talks (see talk()).
func vendor(actor_sno: int) -> Dictionary:
	var sv := service(actor_sno)
	if sv.is_empty() or int(sv.vendor) <= 0:
		return {}
	var v := _record(int(sv.vendor))
	if v.is_empty():
		return {}
	var logo := int(v.get("hLogoImage", 0))
	return {
		"sno": int(sv.vendor),
		"currency": int(v.get("eCurrency", 0)),
		"markup": float(v.get("flPriceMarkup", 1.0)),
		"buyback": int(v.get("fSupportsBuyback", 0)) != 0,
		"restock_state": _ref(v.get("snoRestockWorldState")),
		"timer": int(v.get("fShowRestockTimer", 0)) != 0,
		"manual_restock": int(v.get("fSupportsManualRestock", 0)) != 0,
		"manual_restock_cost": int(v.get("uManualRestockCost", 0)),
		"manual_restock_currency": int(v.get("eManualRestockCurrency", -1)),
		"logo": logo if logo != 0 else int(_service_globals().get("hDefaultVendorLogo", 0)),
		"portrait_world": _ref(v.get("snoPortraitWorld")),
	}


## The talk a person of service says at an event, or -1. `event`: "greeting", "goodbye",
## "bought", "sold", "buyback" for a shop; "greeting", "goodbye", "crafted", "salvaged" for a
## craftsman; "greeting" for a healer.
##   a shop:      VendorDefinition.arEventConversations[0..4]; when all five are empty,
##                GlobalServiceNPCData.arVendors[eVendorType].snoConversations[0..4]
##                (NPC_Greeting 1013487, NPC_Goodbye 1014503, NPC_ItemBought 1015594,
##                NPC_ItemSold 1015944, NPC_Buyback 1016445)
##   a craftsman: GlobalServiceNPCData.arCrafters[eCrafterType].snoConversations[0..3]
##                (NPC_Greeting, NPC_Goodbye, NPC_CritCraft 1016926, NPC_Disassemble 1016828);
##                HYPOTHESIS for which place is which event beyond the first two (by the names)
##   a healer:    GlobalServiceNPCData.tHealerEvents.snoConversations[0]
func talk(actor_sno: int, event: String) -> int:
	var sv := service(actor_sno)
	if sv.is_empty():
		return -1
	var g := _service_globals()
	var list: Array = []
	var at := -1
	match String(sv.category):
		"vendor":
			at = ["greeting", "goodbye", "bought", "sold", "buyback"].find(event)
			list = _array(_record(int(sv.vendor)).get("arEventConversations"))
			var any := false
			for c in list:
				if _ref(c) > 0:
					any = true
			if not any:
				var all := _array(g.get("arVendors"))
				var vt := int(sv.vendor_type)
				list = _array(all[vt].get("snoConversations")) if vt >= 0 and vt < all.size() and all[vt] is Dictionary else []
		"crafter":
			at = ["greeting", "goodbye", "crafted", "salvaged"].find(event)
			var all := _array(g.get("arCrafters"))
			var ct := int(sv.crafter_type)
			list = _array(all[ct].get("snoConversations")) if ct >= 0 and ct < all.size() and all[ct] is Dictionary else []
		"healer":
			at = 0 if event == "greeting" else -1
			var he = g.get("tHealerEvents")
			list = _array(he.get("snoConversations")) if he is Dictionary else []
	return _ref(list[at]) if at >= 0 and at < list.size() else -1


# ======================================================================================
# A shop's goods
# ======================================================================================

## What the shop offers a hero of `level` and `class_sno`; the same arguments always give the
## same goods, and another `seed` is a restock (the caller counts the restocks: the game's
## period is not in the files, see vendor().restock_state).
## OURS throughout, the stand-in for the server's draw (see the file's head):
##   - the kinds of things by the shop's eVendorType (VENDOR_STOCK);
##   - STOCK_COUNT different items drawn evenly over the item types of those kinds, among the
##     items a shop may plausibly hold: ItemDefinition.eMagicType 0 (no legendary, unique, set or
##     mythic), none of items.gd ITEM_FLAGS_NOT_FOUND, no nFixedIPowerLevel, a price
##     (nBaseCostCurrency > 0) in the shop's currency (eCurrencyType = VendorDefinition.eCurrency),
##     usable by the class (items.gd classes), nExplicitRequiredLevel <= level, with a name and
##     a picture;
##   - the quality among those the item may have (items.gd qualities) by STOCK_QUALITY_WEIGHT;
##   - made at the hero's level (items.roll).
## Each instance also carries "price", "price_currency" and "vendor" (the actor).
## A healer, a stable master and a craftsman sell nothing: [].
func stock(actor_sno: int, level: int, class_sno: int, seed: int) -> Array:
	var key := [actor_sno, level, class_sno, seed]
	if _stocks.has(key):
		return _stocks[key]
	var out: Array = []
	var sv := service(actor_sno)
	var kinds: Array = VENDOR_STOCK.get(int(sv.get("vendor_type", -1)), []) if String(sv.get("category", "")) == "vendor" else []
	if not kinds.is_empty():
		_read_pools()
		var types: Array = []
		for k in kinds:
			types.append_array(_pools.get(k, []))
		var shop_currency := currency(actor_sno)
		# the goods are the things the records price in the shop's own counter; no worn thing is
		# priced in the gambler's (eCurrency 3), so OURS: such a shop offers the gold-priced
		# things for its own price (price_buy)
		var goods_currency := shop_currency
		if shop_currency != 0 and int(sv.get("vendor_type", -1)) == 5:
			goods_currency = 0
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([int(sv.vendor), int(sv.vendor_type), level, class_sno, seed])
		# only the items whose few cut fields (warm()) allow them: reading a whole item record is
		# what takes long (the first draw took 6 s of tries on items of other classes)
		var class_at: int = items.class_index(class_sno) if class_sno > 0 else -1
		var per_type := {}
		for t in types:
			var may: Array = []
			for sno in _type_items.get(int(t), []):
				var f: Array = _item_facts.get(int(sno), [])
				if f.size() < 7 or int(f[1]) != 0 or (int(f[0]) & int(items.ITEM_FLAGS_NOT_FOUND)) != 0 or int(f[3]) <= 0 or int(f[4]) != goods_currency:
					continue
				if int(f[5]) > level or int(f[6]) > 0 or (class_at >= 0 and (int(f[2]) & (1 << class_at)) == 0):
					continue
				may.append(int(sno))
			if not may.is_empty():
				per_type[int(t)] = may
		types = per_type.keys()
		var taken := {}
		var count := Rules.whole("vendors.stock_count", 12)
		var tries := count * Rules.whole("vendors.stock_tries", 60)
		while out.size() < count and tries > 0 and not types.is_empty():
			tries -= 1
			var of_type: Array = per_type[int(types[rng.randi_range(0, types.size() - 1)])]
			var sno := int(of_type[rng.randi_range(0, of_type.size() - 1)])
			if taken.has(sno):
				continue
			var d: Dictionary = items.item(sno)
			if not _sellable(d, kinds, level, class_sno, goods_currency):
				continue
			taken[sno] = true
			var inst: Dictionary = items.roll(sno, level, rng.randi(), _stock_quality(d, rng))
			if inst.is_empty():
				continue
			inst["vendor"] = actor_sno
			inst["price"] = price_buy(inst, actor_sno)
			inst["price_currency"] = shop_currency
			out.append(inst)
		# ours: the order of the list, by kind of slot then by name (the game's order is the server's)
		out.sort_custom(func(a, b): return [String(a.get("slot", "")), String(a.get("name", ""))] < [String(b.get("slot", "")), String(b.get("name", ""))])
	elif int(sv.get("vendor_type", -1)) == Barter.TYPE and String(sv.category) == "vendor":
		var dice := RandomNumberGenerator.new()
		dice.seed = hash([int(sv.vendor), int(sv.vendor_type), level, class_sno, seed])
		out = Barter.goods(self, actor_sno, level, class_sno, dice, barter_upgrades.call() if barter_upgrades.is_valid() else [])
	_left_only(key, out)   # a save's: what was bought stays bought
	_stocks[key] = out
	return out


## When a shop's goods change. The records say only that they do (VendorDefinition.
## snoRestockWorldState, a world state the server turns; fShowRestockTimer: the screen counts
## down to it); the period is the server's. OURS: every RESTOCK_SECONDS of play (tick(), kept in
## a save), the same moment for every shop; the number of the period is the seed of stock().
## A shop with no restock state keeps the goods of seed 0.
# rule "vendors.restock_seconds" (1800)
func _restock_seconds() -> float:
	return maxf(1.0, Rules.num("vendors.restock_seconds", 1800.0))

var play_seconds := 0.0


func tick(dt: float) -> void:
	play_seconds += dt


var barter_upgrades := Callable()     # what the mercenaries' ranks add to the barter (mercenary_barter.gd upgrades)
var _restocks := {}                   # the shop's actor -> how many times new goods were paid for
const PAID := 1000000                 # (ours: a paid restock's share in the seed, above every period's number)

func restock_seed(actor_sno: int) -> int:
	var paid := PAID * int(_restocks.get(actor_sno, 0))
	if int(vendor(actor_sno).get("restock_state", -1)) <= 0:
		return paid
	return paid + int(floor(play_seconds / _restock_seconds()))


## New goods at once for a price: VendorDefinition.fSupportsManualRestock, uManualRestockCost of eManualRestockCurrency. "" done,
## "no_shop" (this one has none), "locked", "money".
func restock_now(actor_sno: int, inventory) -> String:
	var v := vendor(actor_sno)
	if not v.get("manual_restock", false):
		return "no_shop"
	if not unlocked(actor_sno):
		return "locked"
	if not inventory.spend(int(v.manual_restock_currency), int(v.manual_restock_cost)):
		return "money"
	_restocks[actor_sno] = int(_restocks.get(actor_sno, 0)) + 1
	return ""


## Seconds of play until the goods change (-1: this shop's never do).
func restock_left(actor_sno: int) -> float:
	if int(vendor(actor_sno).get("restock_state", -1)) <= 0:
		return -1.0
	return _restock_seconds() - fmod(play_seconds, _restock_seconds())


func _sellable(d: Dictionary, kinds: Array, level: int, class_sno: int, shop_currency: int) -> bool:
	if d.is_empty() or not kinds.has(String(d.get("kind", ""))):
		return false
	var r: Dictionary = d.get("record", {})
	if int(r.get("eMagicType", 0)) != 0 or (int(r.get("dwFlags", 0)) & int(items.ITEM_FLAGS_NOT_FOUND)) != 0:
		return false
	if int(d.get("fixed_power", 0)) > 0 or int(d.get("buy_value", 0)) <= 0 or int(d.get("currency", 0)) != shop_currency:
		return false
	if class_sno > 0 and not (d.get("classes", []) as Array).has(class_sno):
		return false
	if int(d.get("required_level", 0)) > level:
		return false
	return String(d.get("name", "")) != "" and not (d.get("icon", {}) as Dictionary).is_empty()


func _stock_quality(d: Dictionary, rng: RandomNumberGenerator) -> int:
	var qs: Array = d.get("qualities", [0])
	var total := 0.0
	for q in qs:
		total += _stock_weight(int(q))
	if total <= 0.0:
		return int(qs[0])
	var at := rng.randf() * total
	for q in qs:
		at -= _stock_weight(int(q))
		if at < 0.0:
			return int(q)
	return int(qs[-1])


# The item types of each items.gd kind (weapon, offhand, armor, jewelry, ...): every type record
# (group 98) that has items, by the kind items.gd gives its first item. Rests on the list of
# every item by its type (warm()); what warm() has not read yet is read here at once.
func _read_pools() -> void:
	if _pools_ready:
		return
	while not warm(1000000):
		pass


# One more item type put into its kind's pool; true when all are (the second part of warm()).
var _pool_entries = null
var _pool_at := 0
func _pool_step() -> bool:
	if _pools_ready:
		return true
	if _pool_entries == null:
		_pool_entries = storage.toc_entries(GROUP_ITEM_TYPES)
	if _pool_at >= _pool_entries.size():
		_pools_ready = true
		_pool_entries = null
		return true
	var id := int(_pool_entries[_pool_at].id)
	_pool_at += 1
	var of_type: Array = _type_items.get(id, [])
	if not of_type.is_empty():
		var k := String(items.item(int(of_type[0])).get("kind", ""))
		if k != "":
			if not _pools.has(k):
				_pools[k] = []
			_pools[k].append(id)
	return false


## Reads the list of every item by its type (ItemDefinition.snoItemType of the 12,501 item
## records: some 14 s of reading in all), a part per call: at most `budget_usec` of work, true
## once the list is whole. The play calls it every frame from the start, so the first shop
## opens without a stop; a shop opened earlier reads the rest at once (_read_pools).
## Ours: the list is kept on the disk at `cache_path` when one is set (our own derived file,
## with the number of item records and a hash of their ids, so another version of the game
## reads it anew).
var cache_path := ""
var _type_items := {}              # item type sno -> Array of item snos
# item sno -> [dwFlags, eMagicType, fUsableByClass as bits, nBaseCostCurrency, eCurrencyType,
# nExplicitRequiredLevel, nFixedIPowerLevel]: the fields stock() sifts by, cut from the record's text
var _item_facts := {}
const CACHE_FORMAT := 2
var _warm_entries = null           # the item records still to read (toc entries)
var _warm_at := 0
var _warm_done := false
const WARM_KEY := "\"snoItemType\":{\"sno\":"


func warm(budget_usec := -1) -> bool:
	if budget_usec < 0:
		budget_usec = Rules.whole("vendors.warm_usec", 5000)   # ours: the work of one frame
	if _warm_done:
		var stop := Time.get_ticks_usec() + budget_usec
		while not _pool_step():
			if Time.get_ticks_usec() >= stop:
				return false
		return true
	if _warm_entries == null:
		_warm_entries = storage.toc_entries(int(items.GROUP_ITEMS))
		if _warm_from_disk():
			_warm_done = true
			_warm_entries = null       # 12,501 entries with their names: 10 MB nobody asks for again
			return _pools_ready
	var until := Time.get_ticks_usec() + budget_usec
	while _warm_at < _warm_entries.size():
		var id := int(_warm_entries[_warm_at].id)
		_warm_at += 1
		var text: String = storage.record_json(id)
		var at := text.find(WARM_KEY)
		if at >= 0:
			var t := _cut(text, WARM_KEY)
			if not _type_items.has(t):
				_type_items[t] = []
			_type_items[t].append(id)
			var bits := 0
			var ca := text.find("\"fUsableByClass\":[")
			if ca >= 0:
				ca += 18
				var flags := text.substr(ca, text.find("]", ca) - ca).split(",")
				for i in flags.size():
					if int(flags[i]) != 0:
						bits |= 1 << i
			_item_facts[id] = [_cut(text, "\"dwFlags\":"), _cut(text, "\"eMagicType\":"), bits, _cut(text, "\"nBaseCostCurrency\":"),
				_cut(text, "\"eCurrencyType\":"), _cut(text, "\"nExplicitRequiredLevel\":"), _cut(text, "\"nFixedIPowerLevel\":")]
		if Time.get_ticks_usec() >= until:
			return false
	_warm_done = true
	_warm_to_disk()
	_warm_entries = null
	return _pools_ready


# The whole number written after `key` in a record's text (0 when the key is not there).
func _cut(text: String, key: String) -> int:
	var at := text.find(key)
	if at < 0:
		return 0
	at += key.length()
	var to := at
	while to < text.length() and (text[to] == "-" or (text[to] >= "0" and text[to] <= "9")):
		to += 1
	return int(text.substr(at, to - at)) if to > at else 0


## What the first shop would otherwise read when it opens, read ahead (after warm() is whole):
## a thing of each kind of shop drawn and described for the hero's level and class, which makes
## items.gd read the affixes, the texts and the formulas a magic or rare thing needs. For the
## worker (the play runs warm() and this there, never on the main thread while a job runs).
## A part per call (about `budget_usec`, a whole part at least); true when all is read:
##   0  the shops' things (above)
##   1  the recipes' type numbers (service_recipe: the jeweller's socket recipes)
##   2  the craftsmen's records by eCrafterType
##   3+ one craftsman per call: its tabs' records and its recipes with their items (what
##      services() and recipes() of any actor of that craft then find kept)
##   last  the temperings and their lines (crafting.read_ahead)
var _prime_at := 0
var _prime_crafters: Array = []
## `crafters`: false reads the shops' part alone (0) and is true then; the rest waits for a call with true.
func prime(level: int, class_sno: int, budget_usec := 40000, crafters := true) -> bool:
	if _prime_at == 0:
		_read_pools()
		var rng := RandomNumberGenerator.new()
		rng.seed = 1
		for vt in VENDOR_STOCK:
			for i in 3:
				var inst := draw(VENDOR_STOCK[vt], level, class_sno, rng)
				if not inst.is_empty():
					items.tooltip_lines(inst)
		_prime_at = 1
		return not crafters
	if not crafters:
		return true
	if _prime_at == 1:
		if _read_typed(budget_usec):
			_prime_at = 2
		return false
	if _prime_at == 2:
		_crafter_of(0)
		_prime_crafters = _crafters.values()
		# the string list the tabs' names come from (_tab_label): a list's first text costs most of a second
		storage.text(CRAFT_TEXTS, "RepairAll")
		_prime_at = 3
		return false
	var i := _prime_at - 3
	if i >= _prime_crafters.size():
		return crafting.read_ahead(budget_usec)
	var c := _record(int(_prime_crafters[i]))
	for t in _array(c.get("arCrafterTabs")):
		if t is Dictionary:
			_record(_ref(t.get("snoTab")))
			_tab_name(_ref(t.get("snoTab")))
			_holds(_ref(t.get("snoCraftUnlockCondition")))
			_holds(_ref(t.get("snoCraftActiveTabCondition")))
	_crafter_recipes(int(_prime_crafters[i]))
	_prime_at += 1
	return false


# A tab's own text "Name", read once (the first text of a kind of record costs most of a second:
# prime() reads the tabs' on the worker).
var _tab_names := {}
func _tab_name(tab_sno: int) -> String:
	if not _tab_names.has(tab_sno):
		# the tab's own string list (CrafterTab_<name>) has one text, "TabName"
		# (JewelryCrafting 2153110: "Wytwarzanie klejnotów")
		var shown := ""
		for label in ["TabName", "Name"]:
			if tab_sno > 0 and shown == "":
				shown = _shown(storage.text(tab_sno, label))
		_tab_names[tab_sno] = shown
	return _tab_names[tab_sno]


## The picture handles of the craftsmen's tabs (CrafterTabDefinition.hTabIcon, the craftsman's
## own hCrafterIcon), of the craftsmen prime() has read: for reading their sheets ahead.
func tab_pictures() -> Array:
	var out := {}
	for sno in _prime_crafters:
		var c := _record(int(sno))
		if int(c.get("hCrafterIcon", 0)) != 0:
			out[int(c.get("hCrafterIcon", 0))] = true
		for t in _array(c.get("arCrafterTabs")):
			if t is Dictionary:
				var icon = _record(_ref(t.get("snoTab"))).get("hTabIcon")
				if icon is Dictionary and int(icon.get("hImageHandle", 0)) != 0:
					out[int(icon.hImageHandle)] = true
	return out.keys()


## The dialogs the tab panels of the craftsmen to prime come from (CrafterTabDefinition.
## hPanelTemplate.snoUI), for reading ahead (UiStash.read_panels).
func tab_panels() -> Array:
	var out := {}
	for sno in _prime_crafters:
		for t in _array(_record(int(sno)).get("arCrafterTabs")):
			if t is Dictionary:
				var panel = _record(_ref(t.get("snoTab"))).get("hPanelTemplate")
				if panel is Dictionary and _ref(panel.get("snoUI")) > 0:
					out[_ref(panel.get("snoUI"))] = true
	return out.keys()


## What one craftsman's window asks for first, read when it is opened before prime() came to it: his
## names, the services with their recipes. Gives {dialogs: the first open tab's panel, pictures: the
## tabs' handles} for UiStash.read_panels. For the worker's thread.
func read_crafter(actor_sno: int) -> Dictionary:
	_names_of(actor_sno)
	var out := {"dialogs": [], "pictures": []}
	for s in services(actor_sno):
		if not bool(s.get("active", true)):
			continue
		if int(s.get("icon", 0)) != 0:
			out.pictures.append(int(s.icon))
		if (out.dialogs as Array).is_empty() and bool(s.get("unlocked", true)):
			out.dialogs.append(int(s.get("panel_ui", -1)))
	out.dialogs = (out.dialogs as Array).filter(func(id): return int(id) > 0)
	return out


## The goods a shop will show a hero of this level and class now, made ahead (they are kept: stock),
## and the sheets of their pictures. For the worker's thread.
func read_goods(actor_sno: int, level: int, class_sno: int, female: bool, seed: int) -> Array:
	var sheets := {}
	for inst in stock(actor_sno, level, class_sno, seed):
		var ic: Dictionary = items.icon_for(int(inst.get("sno", 0)), class_sno, female)
		if not ic.has("texture"):
			ic = inst.get("icon", {})
		if ic.has("texture"):
			sheets[int(ic.texture)] = true
	return sheets.keys()


func _warm_stamp() -> Array:
	var ids: Array = []
	for en in _warm_entries:
		ids.append(int(en.id))
	return [ids.size(), hash(ids)]


func _warm_from_disk() -> bool:
	if cache_path == "" or not FileAccess.file_exists(cache_path):
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string(cache_path))
	if not (d is Dictionary) or not (d.get("types") is Dictionary) or not (d.get("facts") is Dictionary) or int(d.get("format", 0)) != CACHE_FORMAT:
		return false
	var stamp := _warm_stamp()
	if int(d.get("count", -1)) != int(stamp[0]) or int(d.get("hash", -1)) != int(stamp[1]):
		return false
	_type_items = {}
	for k in d.types:
		var of_type: Array = []
		for v in d.types[k]:
			of_type.append(int(v))
		_type_items[int(k)] = of_type
	_item_facts = {}
	for k in d.facts:
		var f: Array = []
		for v in d.facts[k]:
			f.append(int(v))
		_item_facts[int(k)] = f
	return true


func _warm_to_disk() -> void:
	if cache_path == "":
		return
	var f := FileAccess.open(cache_path, FileAccess.WRITE)
	if f == null:
		return
	var stamp := _warm_stamp()
	var types := {}
	for k in _type_items:
		types[str(k)] = _type_items[k]
	var facts := {}
	for k in _item_facts:
		facts[str(k)] = _item_facts[k]
	f.store_string(JSON.stringify({"format": CACHE_FORMAT, "count": stamp[0], "hash": stamp[1], "types": types, "facts": facts}))


# ======================================================================================
# Prices
# ======================================================================================

## What the shop is paid in: VendorDefinition.eCurrency (0 = gold: Legacy_Weapon / Armor /
## Jewelry_Vendor; 3 the gambler's, 2 the PvP shops', ...). The numbers are the same enumeration
## as ItemDefinition.eCurrencyType and inventory.gd's currencies.
func currency(actor_sno: int) -> int:
	return int(vendor(actor_sno).get("currency", 0))


## What a thing is worth in gold before a shop's factors. From the records only
## ItemDefinition.nBaseCostCurrency (items.buy_value; 10 for 7,429 of the 12,501 items); the
## game scales it by the thing's power and quality on its server (no table or formula of the
## client's holds a price: the GameBalance tables AttributeFormulas, SimpleScalarFormulas and
## PowerFormulaTables have none). OURS, the whole
## scaling:
##     nBaseCostCurrency x PRICE_QUALITY[quality] x (item power / PRICE_POWER_UNIT) ^ PRICE_POWER_EXP
## never below the bare nBaseCostCurrency. A thing with no power (a potion, a material, a key)
## is worth its nBaseCostCurrency.
# All ours, rules "vendors.price_quality_<normal|magic|rare|legendary|unique|mythic|set>"
# (1, 1.5, 2.5, 6, 10, 25, 10), "vendors.price_power_unit" (2), "vendors.price_power_exp" (1.5).
const PRICE_QUALITY_RULES := ["normal", "magic", "rare", "legendary", "unique", "mythic", "set"]
const PRICE_QUALITY_DEFAULT := [1.0, 1.5, 2.5, 6.0, 10.0, 25.0, 10.0]
func _price_quality(quality: int) -> float:
	if quality < 0 or quality >= PRICE_QUALITY_RULES.size():
		return 1.0
	return Rules.num("vendors.price_quality_" + String(PRICE_QUALITY_RULES[quality]), float(PRICE_QUALITY_DEFAULT[quality]))


func worth(instance: Dictionary) -> float:
	var base := float(items.buy_value(instance))
	if int(instance.get("currency", 0)) != 0 and String(instance.get("kind", "")) in Barter.WORN:
		base = Rules.num("vendors.worth_of_bartered", 10.0)      # OURS: a worn thing priced in another counter is worth in gold what most are
	var power := float(instance.get("power", 0))
	if base <= 0.0 or power <= 0.0:
		return base
	var f := _price_quality(int(instance.get("quality", 0))) * pow(power / maxf(0.001, Rules.num("vendors.price_power_unit", 2.0)), Rules.num("vendors.price_power_exp", 1.5))
	return base * maxf(1.0, f)


# What the running quest wants bought: {shopkeeper's actor SNO: [item SNOs]} (quest_runner.gd _goods_asked).
var quest_wants := {}
var _quest_things := {}   # item SNO -> its instance


## The goods a shop has only for the running quest, first in its list; the ones the hero has are left out.
func quest_goods(actor_sno: int, level: int, inventory) -> Array:
	var out := []
	for sno in quest_wants.get(actor_sno, []):
		if inventory.TABS.any(func(tab): return inventory.cells(tab).any(func(c): return c is Dictionary and int(c.get("sno", 0)) == int(sno))):
			continue
		if not _quest_things.has(sno):
			_quest_things[sno] = items.roll(int(sno), level, hash([actor_sno, int(sno)]))
		var inst: Dictionary = _quest_things[sno]
		if not inst.is_empty():
			inst["price"] = price_buy(inst, actor_sno)
			out.append(inst)
	return out


## What one of the instance costs at a shop:
##     worth(instance)
##   x VendorDefinition.flPriceMarkup of the shop (0.1 at the weapon, armour and jewelry shops,
##     1 at most others, 50 at Warplans_Undercity_SocketableVendor)
##   x NPCServiceData.flPriceMarkup of the person (1 at every actor read)
## rounded up, never below 1 (ours). The shop is `actor_sno`, else the instance's own "vendor"
## (stock() writes it); with neither, the bare worth.
## HYPOTHESIS: that the two factors of the records multiply the worth.
func price_buy(instance: Dictionary, actor_sno := -1) -> int:
	var base := worth(instance)
	var who := actor_sno if actor_sno > 0 else int(instance.get("vendor", -1))
	if who > 0 and currency(who) != 0 and int(instance.get("currency", 0)) == currency(who):      # the record's own price in the shop's counter
		return maxi(1, int(ceil(float(items.buy_value(instance)) * float(vendor(who).get("markup", 1.0)) * float(service(who).get("markup", 1.0)) - 0.0001)))
	if who > 0 and currency(who) != 0:
		# a shop paid in another counter than gold (the gambler's eCurrency 3): no record holds
		# its prices and the gold worth says nothing of them. OURS: one price for every thing,
		# rule "vendors.other_currency_price" (40), times the records' two factors.
		return maxi(1, int(ceil(Rules.num("vendors.other_currency_price", 40.0) * float(vendor(who).get("markup", 1.0)) * float(service(who).get("markup", 1.0)) - 0.0001)))
	if who > 0:
		var sv := service(who)
		base *= float(vendor(who).get("markup", 1.0)) * float(sv.get("markup", 1.0))
	return maxi(1, int(ceil(base - 0.0001)))


## What a shop pays for one of the instance, in gold: ItemDefinition.nSellCostOverride when set
## (items.gd keeps it as "value"), else GlobalData.flSellPricePercent (0.02) of worth(instance),
## rounded down, never below 1 (ours). 0 = it cannot be sold. Ours: a thing priced in another
## currency than gold (ItemDefinition.eCurrencyType: crafting materials are counters of their
## own) and a quest's item are not bought.
func price_sell(instance: Dictionary) -> int:
	if instance.is_empty() or int(instance.get("currency", 0)) != 0 and not String(instance.get("kind", "")) in Barter.WORN or String(instance.get("kind", "")) in ["quest", "currency"]:
		return 0
	var r: Dictionary = instance.get("record", {})
	if int(r.get("nSellCostOverride", 0)) > 0 or int(items.buy_value(instance)) <= 0:
		return maxi(0, int(items.sell_value(instance)))
	return maxi(1, int(floor(worth(instance) * _sell_percent())))


# GlobalData.flSellPricePercent, from the record items.gd holds (its _content: it has no call for
# the bare number).
var _sell_pct := -1.0
func _sell_percent() -> float:
	if _sell_pct < 0.0:
		var c = items.get("_content")
		_sell_pct = float(c.get("flSellPricePercent", 0.0)) if c is Dictionary else 0.0
	return _sell_pct


# ======================================================================================
# Buying and selling
# ======================================================================================

## Buys one piece of goods (an instance of stock()): pays price_buy in the shop's currency,
## puts it into the bag (inventory.add). Returns "" when done, else "locked" | "money" | "room".
## The bought thing leaves the stock (ours: one of each).
func buy(actor_sno: int, instance: Dictionary, inventory) -> String:
	if not unlocked(actor_sno):
		return "locked"
	var price := price_buy(instance, actor_sno)
	var cur := currency(actor_sno)
	if int(inventory.currencies.get(cur, 0)) < price:
		return "money"
	var mine: Dictionary = instance.duplicate(true)
	for k in ["vendor", "price", "price_currency", "id"]:   # a copy has no name of its own yet (inventory.gd item_id: one per thing)
		mine.erase(k)
	# room first: add() takes what fits and tells how many did not
	if inventory.tab_of(mine) >= 0 and inventory.free_cells(inventory.tab_of(mine)) <= 0 and int(mine.get("stack", 1)) <= 1:
		return "room"
	if int(inventory.add(mine, 1)) > 0:
		return "room"
	inventory.spend(cur, price)
	for key in _stocks:
		if int(key[0]) == actor_sno:
			(_stocks[key] as Array).erase(instance)
	# the gambler's shop is VendorDefinition's type 5 (see stock())
	_bought(mine, false, int(service(actor_sno).get("vendor_type", -1)) == 5)
	return ""


## Sells the whole cell `index` of the bag's `tab` to the shop: the hero gets price_sell for
## each piece in gold, the thing goes to the buy-back row when the shop has one
## (VendorDefinition.fSupportsBuyback; ours: BUYBACK_MAX things, the oldest falls out, the row is
## one for all shops, as the hero's own). Returns "" | "locked" | "no_shop" | "empty" | "unsellable".
func sell(actor_sno: int, inventory, tab: int, index: int) -> String:
	if category(actor_sno) != "vendor":
		return "no_shop"
	if not unlocked(actor_sno):
		return "locked"
	var inst: Dictionary = inventory.cell(tab, index)
	if inst.is_empty():
		return "empty"
	var each := price_sell(inst)
	if each <= 0:
		return "unsellable"
	var sold: Dictionary = inventory.remove(tab, index)
	if sold.is_empty():
		return "empty"
	var total := each * maxi(1, int(sold.get("count", 1)))
	inventory.add_currency(0, total)
	if bool(vendor(actor_sno).get("buyback", false)):
		buyback.push_front({"instance": sold, "price": total, "currency": 0})
		while buyback.size() > Rules.whole("vendors.buyback_max", 6):
			buyback.pop_back()
	return ""


## Takes a sold thing back for what the shop paid (HYPOTHESIS: the game's buy-back price is the
## selling price). Returns "" | "empty" | "money" | "room".
func buy_back(index: int, inventory) -> String:
	if index < 0 or index >= buyback.size():
		return "empty"
	var e: Dictionary = buyback[index]
	if int(inventory.currencies.get(int(e.currency), 0)) < int(e.price):
		return "money"
	var inst: Dictionary = e.instance
	var count := maxi(1, int(inst.get("count", 1)))
	var left := int(inventory.add(inst, count))
	if left >= count:
		return "room"
	inventory.spend(int(e.currency), int(e.price))
	buyback.remove_at(index)
	_bought(inst, true, false)
	return ""


## A buying is told to whoever listens: the thing, whether it came back from the buy-back row,
## whether it was bought at the gambler's.
var has_earned := Callable()          # (achievement) -> bool: player_progress.gd
var has_tracked := Callable()         # (tracked reward) -> bool: player_progress.gd
signal bought(results: Dictionary)
func _bought(instance: Dictionary, was_buyback: bool, was_gamble: bool) -> void:
	bought.emit({"instance": instance, "was_buyback": was_buyback, "was_gamble": was_gamble})


# ======================================================================================
# A healer
# ======================================================================================

## What a healer does when used (no screen): GlobalServiceNPCData.snoHealerVendorNPCPower (the
## power Vendor_Healer_FullHeal 1271192) with fHealerVendorNPCPowerCooldown (1.5 s) between uses.
## Returns {power, cooldown, life (the part of life restored: 1.0), potions (charges given)}, {}
## when the actor is no healer or is locked. HYPOTHESIS, from the power's name:
## it restores all life and fills the healing charges; the
## caller sets the hero's life. Ours: the charges are filled here (inventory.add_potions).
var _healed_at := -1.0
func heal(actor_sno: int, inventory = null) -> Dictionary:
	if category(actor_sno) != "healer" or not unlocked(actor_sno):
		return {}
	var g := _service_globals()
	# fHealerVendorNPCPowerCooldown: not again sooner (by the clock of tick())
	if _healed_at >= 0.0 and play_seconds - _healed_at < float(g.get("fHealerVendorNPCPowerCooldown", 0.0)) and play_seconds > _healed_at:
		return {}
	_healed_at = play_seconds
	var given := 0
	if inventory != null:
		given = int(inventory.add_potions(int(inventory.potions_max) - int(inventory.potions)))
	return {
		"power": _ref(g.get("snoHealerVendorNPCPower")),
		"cooldown": float(g.get("fHealerVendorNPCPowerCooldown", 0.0)),
		"life": Rules.num("vendors.heal_life", 1.0),
		"potions": given,
	}


# ======================================================================================
# Durability and repair
# ======================================================================================

## The records hold of durability only two numbers of GlobalData (the globals' record 1360):
##   flDurabilityLossPercent (0.1)    what a worn thing loses when the hero dies
##   flLowDurabilityThreshold (0.25)  from where the game warns that a thing is worn out
## and the craftsman's tab of eTabType 3 ("repair", TAB_KINDS) with the text Shop.Repair_Cost.
## No record gives a thing's durability as a number of points or the price of a repair (both
## the server's). OURS: a thing's durability is a part of whole, 0..1, kept on the instance
## as "durability" (absent = whole); a repair costs REPAIR_SHARE of the thing's worth for the
## whole of it, the lost part of that for a part, never below 1; a thing at 0 still works
## (the game's stops giving its numbers: not done here).
## HYPOTHESIS: that the loss is taken off the whole (10 deaths wear a thing out), and that only
## worn things lose it.
# rule "vendors.repair_share" (0.05)


func durability(instance: Dictionary) -> float:
	return clampf(float(instance.get("durability", 1.0)), 0.0, 1.0)


func durability_low(instance: Dictionary) -> bool:
	return has_durability(instance) and durability(instance) <= float(_global("flLowDurabilityThreshold", 0.0))


## Ours: what can wear is what is worn in a slot of the body (items.gd "slot").
func has_durability(instance: Dictionary) -> bool:
	return not instance.is_empty() and String(instance.get("slot", "")) != ""


## The hero died: every worn thing loses GlobalData.flDurabilityLossPercent. Returns how many did.
## (Called by whoever handles the hero's death; nothing here calls it.)
func wear(inventory) -> int:
	if Rules.whole("fight.godmode", 0) == 2:      # DevTools' whole godmode: his things do not wear
		return 0
	var loss := float(_global("flDurabilityLossPercent", 0.0))
	var n := 0
	for slot in inventory.equipped:
		var inst = inventory.equipped[slot]
		if inst is Dictionary and has_durability(inst) and loss > 0.0:
			inst["durability"] = maxf(0.0, durability(inst) - loss)
			n += 1
	return n


## The things of the hero that want a repair, the worn ones first, then the bag's.
func repairable(inventory) -> Array:
	var out: Array = []
	for slot in inventory.equipped:
		var inst = inventory.equipped[slot]
		if inst is Dictionary and has_durability(inst) and durability(inst) < 1.0:
			out.append(inst)
	for inst in inventory.cells(int(inventory.TAB_GEAR)):
		if inst is Dictionary and has_durability(inst) and durability(inst) < 1.0:
			out.append(inst)
	return out


func repair_cost(instance: Dictionary) -> int:
	if not has_durability(instance) or durability(instance) >= 1.0:
		return 0
	return maxi(1, int(ceil(worth(instance) * Rules.num("vendors.repair_share", 0.05) * (1.0 - durability(instance)) - 0.0001)))


func repair_all_cost(inventory) -> int:
	var total := 0
	for inst in repairable(inventory):
		total += repair_cost(inst)
	return total


## Repairs one thing for gold: "" | "whole" | "money".
func repair(inventory, instance: Dictionary) -> String:
	var cost := repair_cost(instance)
	if cost <= 0:
		return "whole"
	if not inventory.spend(0, cost):
		return "money"
	instance.erase("durability")
	return ""


## Repairs everything for gold, all or nothing: "" | "whole" | "money".
func repair_all(inventory) -> String:
	var list := repairable(inventory)
	var cost := repair_all_cost(inventory)
	if list.is_empty():
		return "whole"
	if not inventory.spend(0, cost):
		return "money"
	for inst in list:
		inst.erase("durability")
	return ""


# A number of GlobalData, from the record items.gd holds (its _content).
func _global(field: String, otherwise):
	var c = items.get("_content")
	return c.get(field, otherwise) if c is Dictionary else otherwise


# ======================================================================================
# Services and recipes
# ======================================================================================

## What can be done at the actor, in the order of its screen. Each: {kind, name, actor, doable,
## unlocked, active, ...}.
##   a shop:      "buy", "sell", and "buyback" when VendorDefinition.fSupportsBuyback
##   a healer:    "heal"
##   a craftsman: one per CrafterDefinition.arCrafterTabs[]: snoTab -> CrafterTabDefinition
##                (group 145): eTabType -> kind (TAB_KINDS), hTabIcon.hImageHandle -> icon,
##                arCraftableItemTypes -> item_types (what the tab makes), snoSalvageableItemType,
##                bShowInventory, hPanelTemplate {snoUI, szControlName} -> panel (the game's
##                layout of the tab: a template of another UI dialog);
##                unlocked: arCrafterTabs[].snoCraftUnlockCondition holds (TemperItems:
##                TemperTabUnlock 1953616 = a quest done or level 15); active:
##                snoCraftActiveTabCondition holds (a tab not active is not shown at all:
##                the jeweller's seasonal tab).
##                Then, OURS, one more service per kind of recipe in the craftsman's tiers that
##                no tab claims (the alchemist's Recipe_Upgrade_Potion_N, eRecipeType 6: no tab
##                record lists them; the game upgrades the healing potion from its own panel).
##                No record gives such a service a picture: OURS, the craftsman's own
##                CrafterDefinition.hCrafterIcon.
##   the others (stable master, stash, wardrobe, mailbox): one service of the category's name.
func services(actor_sno: int) -> Array:
	var sv := service(actor_sno)
	if sv.is_empty():
		return []
	var open := unlocked(actor_sno)
	var out: Array = []
	match String(sv.category):
		"vendor":
			for k in ["buy", "sell"]:
				out.append({"kind": k, "name": k, "actor": actor_sno, "doable": true, "unlocked": open, "active": true})
			if bool(vendor(actor_sno).get("buyback", false)):
				out.append({"kind": "buyback", "name": "buyback", "actor": actor_sno, "doable": true, "unlocked": open, "active": true})
		"healer":
			out.append({"kind": "heal", "name": "heal", "actor": actor_sno, "doable": true, "unlocked": open, "active": true})
		"crafter":
			var c := _record(int(sv.crafter))
			var claimed := {}
			for t in _array(c.get("arCrafterTabs")):
				if not (t is Dictionary):
					continue
				var tab_sno := _ref(t.get("snoTab"))
				var tab := _record(tab_sno)
				if tab.is_empty():
					continue
				var k := String(TAB_KINDS.get(int(tab.get("eTabType", -1)), "tab_%d" % int(tab.get("eTabType", -1))))
				var name := _tab_name(tab_sno)
				if name == "":
					name = _tab_label(String(tab.get("name", "")), kind(actor_sno).trim_prefix("crafter_"))
				if name == "" and k == "cube":                # its tab has no text of its own: the screen's title
					name = _shown(storage.text(CUBE_TEXTS, "HoradricCubeTitle"))
				var panel = tab.get("hPanelTemplate")
				var icon = tab.get("hTabIcon")
				var s := {
					"kind": k,
					"name": name if name != "" else String(tab.get("name", k)),
					"actor": actor_sno,
					"crafter": int(sv.crafter),
					"tab": tab_sno,
					"doable": k in DOABLE,
					"unlocked": open and _holds(_ref(t.get("snoCraftUnlockCondition"))),
					"active": _holds(_ref(t.get("snoCraftActiveTabCondition"))),
					"icon": int(icon.get("hImageHandle", 0)) if icon is Dictionary else 0,
					"item_types": _refs(tab.get("arCraftableItemTypes")),
					"salvage_type": _ref(tab.get("snoSalvageableItemType")),
					"show_header": int(t.get("bShowHeader", 1)) != 0,
					"show_inventory": int(tab.get("bShowInventory", 1)) != 0,
					"panel_ui": _ref(panel.get("snoUI")) if panel is Dictionary else -1,
					"panel_control": int(panel.get("szControlName", 0)) if panel is Dictionary else 0,
				}
				out.append(s)
				claimed[String(TAB_RECIPES.get(k, k))] = true
			var extra := {}
			for r in _crafter_recipes(int(sv.crafter)):
				var rk := String(r.kind)
				if not claimed.has(rk) and not extra.has(rk) and not claimed.has("cube"):   # the cube has one tab for all its works
					extra[rk] = true
					var shown_rk := _tab_label(rk, kind(actor_sno).trim_prefix("crafter_"))   # "potion": Ulepsz miksturę, by the rule vendors.tab_labels
					out.append({"kind": rk, "name": shown_rk if shown_rk != "" else rk, "actor": actor_sno, "crafter": int(sv.crafter), "tab": -1,
						"doable": rk in DOABLE, "unlocked": open, "active": true, "icon": int(c.get("hCrafterIcon", 0)), "item_types": [],
						"salvage_type": -1, "show_inventory": true, "panel_ui": -1, "panel_control": 0})
		_:
			out.append({"kind": String(sv.category), "name": String(sv.category), "actor": actor_sno, "doable": false, "unlocked": open, "active": true})
	return out


## The recipes of one service of a craftsman (services()), in the tiers' order:
##   CrafterDefinition.arRecipeTiers[]: nRequiredLevel, nGoldCost (HYPOTHESIS: what opening the
##   tier costs), arRecipes[] -> RecipeDefinition (group 49).
##   Which tab a recipe belongs to is in no field; it is matched:
##     a tab that makes things ("craft"): the recipes of kind "craft" whose made item's type
##       (items.brief(result).type) is in the tab's arCraftableItemTypes, and the tab's own
##       arRecipesToDisplay;
##     the tabs of TAB_RECIPES: the recipes of that kind (EnchantItems: Recipe_Enchant, ...);
##     a service without a tab: the recipes of its kind.
##   HYPOTHESIS for the matching as a whole.
## Each recipe: {sno, name, kind, type, result, amount, potion_tier, cost, cost_formula,
## ingredients: [{item, name, count, currency, condition, formula, fixed}], required_level,
## tier_cost, hidden, active, crafter}. See _recipe for the fields.
func recipes(svc: Dictionary) -> Array:
	var crafter := int(svc.get("crafter", -1))
	if crafter <= 0:
		return []
	var k := String(svc.get("kind", ""))
	var want := String(TAB_RECIPES.get(k, k))
	var types: Array = svc.get("item_types", [])
	var shown := _refs(_record(int(svc.get("tab", -1))).get("arRecipesToDisplay"))
	var out: Array = []
	for r in _crafter_recipes(crafter):
		var fits := false
		if shown.has(int(r.sno)):
			fits = true
		elif String(r.kind) != want:
			fits = false
		elif k == "craft" and int(svc.get("tab", -1)) > 0:
			var result := int(r.result)
			fits = result > 0 and types.has(int(items.brief(result).get("type", -1)))
		else:
			fits = true
		if fits:
			out.append(r)
	return out


# Every recipe of a craftsman's tiers, described, with its tier's level and cost. Kept; only
# whether each is active is asked again for another class or level (_recipes_asked).
var _recipe_lists := {}
var _recipes_asked := {}                 # the craftsmen whose recipes' "active" is of this class and level
func _crafter_recipes(crafter: int) -> Array:
	if _recipe_lists.has(crafter):
		if not _recipes_asked.has(crafter):
			for r in _recipe_lists[crafter]:
				r["active"] = _holds(int(r.active_if)) and _in_season(r.seasons)
			_recipes_asked[crafter] = true
		return _recipe_lists[crafter]
	var out: Array = []
	var tier_at := -1
	for tier in _array(_record(crafter).get("arRecipeTiers")):
		tier_at += 1
		if not (tier is Dictionary):
			continue
		for ref in _array(tier.get("arRecipes")):
			var r := _recipe(_ref(ref))
			if r.is_empty():
				continue
			r["required_level"] = int(tier.get("nRequiredLevel", 0))
			r["tier_cost"] = int(tier.get("nGoldCost", 0))
			r["tier"] = tier_at
			r["crafter"] = crafter
			out.append(r)
	_recipe_lists[crafter] = out
	_recipes_asked[crafter] = true
	return out


# One RecipeDefinition as plain values:
#   eRecipeType -> type and kind (RECIPE_KINDS); eCrafterType
#   tSpecificItem.snoItemToDrop, else snoItem -> result (the item made; none for a recipe that
#     changes an item); dwAmount -> amount (0 = one); nPotionTier -> potion_tier
#   nCost -> cost in gold, gbidCostScalingFormula -> cost_formula (see recipe_cost)
#   arIngredients[]: snoItem -> item, nQuantity -> count, snoCondition -> condition (the
#     ingredient is asked only of an item for which it holds: Recipe_Enchant asks 5 of
#     CraftingMaterial_Salvage_Rare under Item_Is_NonAncestral_And_LT800 and 10 above),
#     bIgnoreScaling -> fixed, gbidIngredientScalingFormula -> formula;
#     currency: the ingredient item's ItemDefinition.eCurrencyType (a crafting material is a
#     counter: CraftingMaterial_Herb_Common 401891 is currency 4, CraftingMaterial_Ore_Common
#     442084 is 14)
#   bRecipeIsHidden -> hidden; snoActiveCondition holds -> active (Eternal_Only, a season)
#     (active_if: that condition)
#   name: the made item's name, else the recipe's own text "Name", else the record's name.
# The record itself is not kept: of its 235 values these are the ones used, and the 1,555
# recipes of the craftsmen took 81 MB whole. Nor are the items it names made (items.brief).
func _recipe(sno: int) -> Dictionary:
	var r := _read_record(sno)
	if r.get("__type", "") != "RecipeDefinition":
		return {}
	var result := -1
	var spec = r.get("tSpecificItem")
	if spec is Dictionary:
		result = _ref(spec.get("snoItemToDrop"))
	if result <= 0:
		result = _ref(r.get("snoItem"))
	var name := ""
	if result > 0:
		name = String(items.brief(result).get("name", ""))
	if name == "":
		name = _shown(storage.text(sno, "Name"))
	if name == "":
		name = String(r.get("name", ""))
	var ingredients: Array = []
	for ing in _array(r.get("arIngredients")):
		if not (ing is Dictionary):
			continue
		var item_sno := _ref(ing.get("snoItem"))
		var it: Dictionary = items.brief(item_sno) if item_sno > 0 else {}
		ingredients.append({
			"item": item_sno,
			"name": String(it.get("name", "")),
			"count": int(ing.get("nQuantity", 0)),
			"currency": int(it.get("currency", 0)),
			"condition": _ref(ing.get("snoCondition")),
			"formula": ing.get("gbidIngredientScalingFormula"),
			"fixed": int(ing.get("bIgnoreScaling", 0)) != 0,
		})
		if int(ing.get("eIngredientType", 0)) == 1:     # any thing that fits the description (crafting.gd)
			ingredients[-1]["things"] = ing.get("tItemDescription", {})
			ingredients[-1]["name"] = crafting.words(ingredients[-1].things)
	var type := int(r.get("eRecipeType", 0))
	# tRequirementsToBeActive.arSeasons: the recipe is of these seasons only
	var seasons := _refs((r.get("tRequirementsToBeActive") as Dictionary).get("arSeasons")) if r.get("tRequirementsToBeActive") is Dictionary else []
	var out := {
		"sno": sno,
		"name": name,
		"type": type,
		"kind": String(RECIPE_KINDS.get(type, "recipe_%d" % type)),
		"result": result,
		"amount": maxi(1, int(r.get("dwAmount", 0))),
		"potion_tier": int(r.get("nPotionTier", 0)),
		"cost": int(r.get("nCost", 0)),
		"cost_formula": r.get("gbidCostScalingFormula"),
		"ingredients": ingredients,
		"hidden": int(r.get("bRecipeIsHidden", 0)) != 0,
		"active": _holds(_ref(r.get("snoActiveCondition"))) and _in_season(seasons),
		"seasons": seasons,
		"active_if": _ref(r.get("snoActiveCondition")),
	}
	out.merge(crafting.fields(r))
	return out


func _in_season(seasons: Array) -> bool:
	return seasons.is_empty() or seasons.any(func(s): return String(storage.sno_info(int(s)).get("name", "")) == Rules.text("vendors.season", "Eternal"))


## The gold a recipe costs for an item of `power` (the made item's, or the changed one's):
##   RecipeDefinition.nCost x the factor of gbidCostScalingFormula, a row of the balance table
##   AttributeFormulas (201912): of its arRanges[] the one with the largest nItemPowerRangeStart
##   <= power, its tFormula.formula (a number: CraftingScalingGold 0xe4e747d5 is 0.1 from power
##   0, 5 from 30, 10 from 70, ...; CraftingScalingGoldItemUpgrade 0x3001802c is 1, 1.2 from 240,
##   ...). Without a formula the cost is nCost.
## HYPOTHESIS: that the formula's value multiplies nCost, and that the row is chosen by item power
## (the rule itself is not in the records).
func recipe_cost(recipe: Dictionary, power := 0) -> int:
	return int(ceil(float(recipe.get("cost", 0)) * _scale(recipe.get("cost_formula"), power) - 0.0001))


## How many of an ingredient a recipe asks for an item of `power`: nQuantity, times the factor of
## gbidIngredientScalingFormula unless bIgnoreScaling (the same reading as recipe_cost; HYPOTHESIS).
func ingredient_count(ingredient: Dictionary, power := 0) -> int:
	var n := float(ingredient.get("count", 0))
	if not bool(ingredient.get("fixed", false)):
		n *= _scale(ingredient.get("formula"), power)
	return int(ceil(n - 0.0001))


## How many of an ingredient the hero has. A crafting material is a counter, not a thing in a
## cell: inventory.gd counts a picked-up one in `currencies` under the item's SNO; the game's
## own number for it is ItemDefinition.eCurrencyType. Both are looked at, and the bag's cells.
func owned(ingredient: Dictionary, inventory) -> int:
	if ingredient.has("things"):
		return crafting.has(ingredient, inventory)
	var sno := int(ingredient.get("item", -1))
	var n := int(inventory.currencies.get(sno, 0))
	var cur := int(ingredient.get("currency", 0))
	if cur > 0:
		n += int(inventory.currencies.get(cur, 0))
	for tab in inventory.TABS:
		for c in inventory.cells(tab):
			if not (c as Dictionary).is_empty() and int(c.get("sno", -1)) == sno:
				n += maxi(1, int(c.get("count", 1)))
	return n


## Why a recipe cannot be made now: "" (it can) | "inactive" | "level" | "undoable" | "money" |
## "materials" | "room". Asked: the recipe's snoActiveCondition, the tier's nRequiredLevel against
## the hero's level (HYPOTHESIS: CrafterDefinition.bUsePlayerLevel is 0 at every craftsman, which
## reads as "the craftsman's own level", a thing the game no longer has), the gold of recipe_cost
## and every unconditional ingredient (an ingredient under a condition is asked of the item being
## changed, which the recipes done here do not have).
func can_craft(recipe: Dictionary, inventory, level: int) -> String:
	if not bool(recipe.get("active", true)):
		return "inactive"
	if int(recipe.get("required_level", 0)) > level:
		return "level"
	var rk := String(recipe.get("kind", ""))
	if rk == "potion":
		if int(recipe.get("potion_tier", 0)) != potion_tier + 1:
			return "tier"          # the tiers are bought in their order
	elif not (rk in ["craft", "craft_key"]) or int(recipe.get("result", -1)) <= 0:
		return "undoable"
	var power := int(items.level_power(level))
	if int(inventory.gold()) < recipe_cost(recipe, power) + crafter_tier_cost(recipe):
		return "money"
	for ing in recipe.get("ingredients", []):
		if int(ing.condition) > 0:
			continue
		if owned(ing, inventory) < ingredient_count(ing, power):
			return "materials"
	return ""


## Makes a recipe: takes the gold and the ingredients, puts `amount` of the made item into the
## bag (items.roll at the hero's level; ours: by `seed`). Returns {made: instance, cost, left
## (how many did not fit)} or {error: why}.
func craft(recipe: Dictionary, inventory, level: int, seed: int) -> Dictionary:
	var why := can_craft(recipe, inventory, level)
	if why != "":
		return {"error": why}
	if String(recipe.get("kind", "")) == "potion":
		return upgrade_potion(recipe, inventory, level)
	var power := int(items.level_power(level))
	# the item named, or one of those it stands for (crafting.makes)
	var inst: Dictionary = items.roll(int(recipe.result), level, seed) if crafting.makes(recipe) == [int(recipe.result)] else crafting.made_by(recipe, level, seed)
	if inst.is_empty():
		return {"error": "undoable"}
	var things = crafting.all_taken(recipe, {}, inventory)
	if things == null:
		return {"error": "materials"}
	crafting.remove_taken(things, inventory)
	var cost := recipe_cost(recipe, power) + crafter_tier_cost(recipe)
	inventory.spend(0, cost)
	crafter_learn_tier(recipe)
	for ing in recipe.get("ingredients", []):
		if int(ing.condition) <= 0:
			_take(ing, ingredient_count(ing, power), inventory)
	var left := int(inventory.add(inst, int(recipe.amount)))
	return {"made": inst, "cost": cost, "left": left}


## The alchemist's upgrade of the healing potion: the recipes of eRecipeType 6
## (Recipe_Upgrade_Potion_N) carry RecipeDefinition.nPotionTier, nCost and arIngredients like any
## recipe; no tab record lists them (services() adds them as a service of their own).
## Takes the gold and the ingredients and raises potion_tier (kept in a save) to the recipe's.
## OURS: that the tiers go one by one. What a tier heals is not in the recipe (the potion's own
## item and power give it); nothing reads potion_tier yet.
var potion_tier := 0


func upgrade_potion(recipe: Dictionary, inventory, level: int) -> Dictionary:
	var why := can_craft(recipe, inventory, level)
	if why != "":
		return {"error": why}
	var power := int(items.level_power(level))
	var cost := recipe_cost(recipe, power)
	inventory.spend(0, cost)
	for ing in recipe.get("ingredients", []):
		if int(ing.condition) <= 0:
			_take(ing, ingredient_count(ing, power), inventory)
	potion_tier = int(recipe.get("potion_tier", potion_tier))
	return {"potion_tier": potion_tier, "cost": cost, "made": {}}


# ======================================================================================
# The stash
# ======================================================================================

## The hero's chest (the actor Stash 139493, eActorGizmoType of a stash; the game keeps its
## contents on the server). OURS as a whole, kept in the save: tabs of cells, as the game's window
## shows them (the dialog Stash 4044: Stash_tab_1..10 and the button that buys one more).
##   a tab: {"name": its own name ("" = the game's "Skrzynia n"), "cells": Array ({} = a free cell)}
##   cells per tab: rule "vendors.stash_cells" (50: the window's grid, 10 across by "vendors.stash_columns")
##   tabs at the start: rule "vendors.stash_tabs_start" (1); one more is bought for
##   GlobalData.nStashTabCost[how many were bought] (100 000, 200 000, 300 000, 400 000), so the
##   most is the start's count and the list's length.
var stash_tabs: Array = []
var stash_tab := 0                 # the tab the window stands on


func _stash_ready() -> void:
	var cells := maxi(1, Rules.whole("vendors.stash_cells", 50))
	while stash_tabs.size() < maxi(1, Rules.whole("vendors.stash_tabs_start", 1)):
		stash_tabs.append({"name": "", "cells": []})
	for t in stash_tabs:
		var list: Array = t.cells
		while list.size() < cells:
			list.append({})
	stash_tab = clampi(stash_tab, 0, stash_tabs.size() - 1)


func stash_tab_count() -> int:
	_stash_ready()
	return stash_tabs.size()


func stash_columns() -> int:
	return maxi(1, Rules.whole("vendors.stash_columns", 10))


## The cells of a tab (-1: the shown one); {} is a free cell.
func stash_cells(tab := -1) -> Array:
	_stash_ready()
	var t := stash_tab if tab < 0 else tab
	return stash_tabs[t].cells if t < stash_tabs.size() else []


func stash_cell(tab: int, index: int) -> Dictionary:
	var list := stash_cells(tab)
	return list[index] if index >= 0 and index < list.size() else {}


## How many cells of a tab hold a thing.
func stash_count(tab := -1) -> int:
	var n := 0
	for c in stash_cells(tab):
		if not (c as Dictionary).is_empty():
			n += 1
	return n


func stash_room(tab := -1) -> int:
	return stash_cells(tab).size() - stash_count(tab)


func stash_tab_name(tab: int) -> String:
	_stash_ready()
	return String(stash_tabs[tab].get("name", "")) if tab >= 0 and tab < stash_tabs.size() else ""


## The number of the tab's picture (ui_stash.gd tab_icons: the sheet's order, the chest first).
## Ours: a tab not given one carries the rule's (vendors.stash_tab_icon); in the game the
## player's choice is kept by the server.
func stash_tab_icon(tab: int) -> int:
	_stash_ready()
	var def := Rules.whole("vendors.stash_tab_icon", 0)
	return int(stash_tabs[tab].get("icon", def)) if tab >= 0 and tab < stash_tabs.size() else def


func stash_set_icon(tab: int, icon: int) -> void:
	_stash_ready()
	if tab >= 0 and tab < stash_tabs.size() and icon >= 0:
		stash_tabs[tab]["icon"] = icon


func stash_rename(tab: int, new_name: String) -> void:
	_stash_ready()
	if tab >= 0 and tab < stash_tabs.size():
		stash_tabs[tab]["name"] = new_name.strip_edges()


## What the next tab costs (GlobalData.nStashTabCost by how many were bought), -1 when no more can be.
func stash_tab_price() -> int:
	_stash_ready()
	var costs = _global("nStashTabCost", [])
	var bought := stash_tabs.size() - maxi(1, Rules.whole("vendors.stash_tabs_start", 1))
	if not (costs is Array) or bought < 0 or bought >= (costs as Array).size():
		return -1
	return int(costs[bought])


## Buys one more tab for the hero's gold: "" | "most" | "gold".
func stash_buy_tab(inventory) -> String:
	var price := stash_tab_price()
	if price < 0:
		return "most"
	if int(inventory.gold()) < price or not inventory.spend(0, price):
		return "gold"
	stash_tabs.append({"name": "", "cells": []})
	_stash_ready()
	return ""


## Moves the whole cell `index` of the bag's `bag_tab` into the chest's tab (-1: the shown one),
## into `cell` when it is free, else the tab's first free one: "" | "empty" | "full".
func stash_put(inventory, bag_tab: int, index: int, tab := -1, cell := -1) -> String:
	if (inventory.cell(bag_tab, index) as Dictionary).is_empty():
		return "empty"
	var list := stash_cells(tab)
	var at := cell if cell >= 0 and cell < list.size() and (list[cell] as Dictionary).is_empty() else -1
	if at < 0:
		for i in list.size():
			if (list[i] as Dictionary).is_empty():
				at = i
				break
	if at < 0:
		return "full"
	var inst: Dictionary = inventory.remove(bag_tab, index)
	if inst.is_empty():
		return "empty"
	list[at] = inst
	return ""


## Moves the chest's thing back into the bag: "" | "empty" | "room" (what did not fit stays).
func stash_take(tab: int, index: int, inventory) -> String:
	var list := stash_cells(tab)
	if index < 0 or index >= list.size() or (list[index] as Dictionary).is_empty():
		return "empty"
	var inst: Dictionary = list[index]
	var n := maxi(1, int(inst.get("count", 1)))
	var left := int(inventory.add(inst, n))
	if left >= n:
		return "room"
	if left > 0:
		inst["count"] = left
		return "room"
	list[index] = {}
	return ""


## Moves a thing between two cells of the chest (of one tab or two); the things change places
## when the other cell is taken. `to` -1: the first free cell of `to_tab`. False when nothing moved.
func stash_move(tab: int, from: int, to_tab: int, to := -1) -> bool:
	var a := stash_cells(tab)
	var b := stash_cells(to_tab)
	if from < 0 or from >= a.size() or (a[from] as Dictionary).is_empty():
		return false
	if to < 0:
		for i in b.size():
			if (b[i] as Dictionary).is_empty():
				to = i
				break
	if to < 0 or to >= b.size() or (tab == to_tab and from == to):
		return false
	var other: Dictionary = b[to]
	b[to] = a[from]
	a[from] = other
	return true


## Puts a tab's things in order from its first cell. OURS: the order (the kind of thing, the
## better quality first, the higher power first, the name).
func stash_sort(tab := -1) -> void:
	var list := stash_cells(tab)
	var things: Array = []
	for c in list:
		if not (c as Dictionary).is_empty():
			things.append(c)
	things.sort_custom(func(x, y):
		var kx := [stash_type(x), -int(x.get("quality", 0)), -int(x.get("power", 0)), String(x.get("name", ""))]
		var ky := [stash_type(y), -int(y.get("quality", 0)), -int(y.get("power", 0)), String(y.get("name", ""))]
		return kx < ky)
	for i in list.size():
		list[i] = things[i] if i < things.size() else {}


## The window's filter group a thing belongs to, by the order of the record's filter buttons
## (StashShared, Filter_Buttons: szIDGeneric01 0 weapons, 1 armour, 2 jewellery, 3 things set in
## sockets, 4 consumables, 5 dungeon keys), 6 for the rest. OURS: how a thing is told apart: the
## kind items.gd gives gear, else the bag's tab of its type (ItemTypeDefinition.ePackSlot:
## 1 socketables, 2 consumables, 4 keys).
func stash_type(inst: Dictionary) -> int:
	match String(inst.get("kind", "")):
		"weapon", "offhand":
			return 0
		"armor":
			return 1
		"jewelry":
			return 2
	match int(inst.get("pack_slot", 0)):
		1:
			return 3
		2:
			return 4
		4:
			return 5
	if String(inst.get("kind", "")) in ["potion", "consumable"]:
		return 4
	return 6


## Whether a thing passes the window's filters. `filter`: {"types": {group: true}, "rarities":
## {quality: true}, "modifiers": {quality modifier: true}, "text": String}; a part with nothing
## chosen lets everything through. The rarity buttons count as the record numbers them (0 common,
## 1 magic, 2 rare, 3 legendary, 4 unique, 5 mythic: items.gd's quality), the last row as the
## item's quality modifier (1 sacred, 2 ancestral). The text is looked for in the thing's name and
## in the lines of its tooltip, letter case aside. OURS: the whole rule (the game's is in its code).
func stash_matches(inst: Dictionary, filter: Dictionary) -> bool:
	if inst.is_empty():
		return false
	var types: Dictionary = filter.get("types", {})
	if not types.is_empty() and not types.has(stash_type(inst)):
		return false
	var rar: Dictionary = filter.get("rarities", {})
	if not rar.is_empty() and not rar.has(int(inst.get("quality", 0))):
		return false
	var mods: Dictionary = filter.get("modifiers", {})
	if not mods.is_empty() and not mods.has(int(inst.get("quality_modifier", 0))):
		return false
	var text := String(filter.get("text", "")).strip_edges().to_lower()
	if text != "":
		if String(inst.get("name", "")).to_lower().contains(text):
			return true
		for line in items.tooltip_lines(inst):
			if String(line).to_lower().contains(text):
				return true
		return false
	return true


## How many things of a tab pass the filters.
func stash_matching(tab: int, filter: Dictionary) -> int:
	var n := 0
	for c in stash_cells(tab):
		if not (c as Dictionary).is_empty() and stash_matches(c, filter):
			n += 1
	return n


# ======================================================================================
# The account's part
# ======================================================================================
#
# In the game the chest, the craftsmen's state and the unlocked looks are the account's, one for
# all its heroes. What the play holds of them: stash_tabs (the chest), crafter_saved (the
# recipes a craftsman has learnt), unlocked_transmogs (the looks).
#
# Their keeping (OURS as a whole: the game keeps them on its servers; opisy/zapis_gry.md p. 3)
# is three parts of the account's file (save_game.gd attach_account), each with a keeper of its
# own (account_field):
#   stash        {tabs: [{name, icon (when the player chose one)}],
#                 cells: [{tab, cell, item}] (the taken cells; item: items.to_save()),
#                 waiting: [item] (things a load found no free cell for; absent when none)}
#   crafters     {craftsman's record: {recipes: [recipe records]}} (a craftsman who has learnt
#                nothing is not written; his level is the hero's and he has no cooldowns here)
#   looks_known  {looks: [item records]} (the unlocked looks; which pets and mounts the account
#                has is not held here)
var crafter_saved := {}            # craftsman's record -> {recipes: the recipes he has learnt}
var unlocked_transmogs: Array = [] # item SNOs
var stash_waiting: Array = []      # things of the chest a load found no free cell for (instances)
const ACCOUNT_FIELDS := ["stash", "crafters", "looks_known"]
var _account_keepers := {}         # part -> AccountPart (held here: save_game.gd holds them weakly)


## The account's parts as a save keeps them: {stash, crafters, looks_known}.
func account_to_save() -> Dictionary:
	_stash_ready()
	var tabs: Array = []
	var cells: Array = []
	for t in stash_tabs.size():
		var tab: Dictionary = stash_tabs[t]
		var head := {"name": String(tab.get("name", ""))}
		if tab.has("icon"):
			head["icon"] = int(tab.icon)
		tabs.append(head)
		var list: Array = tab.cells
		for i in list.size():
			if (list[i] as Dictionary).is_empty():
				continue
			var thing: Dictionary = items.to_save(list[i])
			if not thing.is_empty():
				cells.append({"tab": t, "cell": i, "item": thing})
	var stash := {"tabs": tabs, "cells": cells}
	var waiting: Array = []
	for inst in stash_waiting:
		var thing: Dictionary = items.to_save(inst)
		if not thing.is_empty():
			waiting.append(thing)
	if not waiting.is_empty():
		stash["waiting"] = waiting
	var who: Array = []
	for c in crafter_saved:
		if not (crafter_saved[c].get("recipes", []) as Array).is_empty():
			who.append(int(c))
	who.sort()
	var crafters := {}
	for c in who:
		var known: Array = []
		for r in crafter_saved[c].recipes:
			known.append(int(r))
		crafters[str(c)] = {"recipes": known}
	var looks: Array = []
	for sno in unlocked_transmogs:
		looks.append(int(sno))
	return {"stash": stash, "crafters": crafters, "looks_known": {"looks": looks}}


## Takes the account's parts `d` holds (a part it does not hold is left as it is). A thing the
## game has no more is passed over; a thing whose cell is gone or taken goes to the first free
## cell of the chest, and waits (stash_waiting) when there is none.
func account_from_save(d: Dictionary) -> void:
	var st = d.get("stash")
	if st is Dictionary:
		stash_tabs = []
		var heads = st.get("tabs")
		if heads is Array:
			for h in heads:
				var tab := {"name": "", "cells": []}
				if h is Dictionary:
					tab.name = String(h.get("name", ""))
					if h.has("icon"):
						tab["icon"] = int(h.icon)
				stash_tabs.append(tab)
		_stash_ready()
		var loose: Array = []
		var held = st.get("cells")
		if held is Array:
			for e in held:
				if not (e is Dictionary) or not (e.get("item") is Dictionary):
					continue
				var inst: Dictionary = items.from_save(e.item)
				if inst.is_empty():
					continue
				var t := int(e.get("tab", -1))
				var at := int(e.get("cell", -1))
				if t >= 0 and t < stash_tabs.size() and at >= 0 and at < (stash_tabs[t].cells as Array).size() and (stash_tabs[t].cells[at] as Dictionary).is_empty():
					stash_tabs[t].cells[at] = inst
				else:
					loose.append(inst)
		var waiting = st.get("waiting")
		if waiting is Array:
			for w in waiting:
				var inst: Dictionary = items.from_save(w) if w is Dictionary else {}
				if not inst.is_empty():
					loose.append(inst)
		stash_waiting = []
		for inst in loose:
			var put := false
			for tab in stash_tabs:
				var list: Array = tab.cells
				for i in list.size():
					if (list[i] as Dictionary).is_empty():
						list[i] = inst
						put = true
						break
				if put:
					break
			if not put:
				stash_waiting.append(inst)
		if not stash_waiting.is_empty():
			print("vendors: %d saved things of the chest found no free cell; they wait in the save" % stash_waiting.size())
	var cr = d.get("crafters")
	if cr is Dictionary:
		crafter_saved = {}
		for c in cr:
			if not str(c).is_valid_int() or not (cr[c] is Dictionary):
				continue
			var known: Array = []
			var saved = cr[c].get("recipes")
			if saved is Array:
				for r in saved:
					if not known.has(int(r)):
						known.append(int(r))
			crafter_saved[int(str(c))] = {"recipes": known}
	var lk = d.get("looks_known")
	if lk is Dictionary:
		unlocked_transmogs = []
		var looks = lk.get("looks")
		if looks is Array:
			for sno in looks:
				if not unlocked_transmogs.has(int(sno)):
					unlocked_transmogs.append(int(sno))


## The keeper of one of the account's parts (ACCOUNT_FIELDS) for save_game.gd attach_account():
## its to_save() gives that part of account_to_save(), its from_save() takes it.
func account_field(name: String) -> RefCounted:
	if not (name in ACCOUNT_FIELDS):
		return null
	if not _account_keepers.has(name):
		_account_keepers[name] = AccountPart.new(self, name)
	return _account_keepers[name]


class AccountPart extends RefCounted:
	var _of: WeakRef                   # the vendors (not held: they hold this)
	var _name := ""

	func _init(vendors: RefCounted, name: String) -> void:
		_of = weakref(vendors)
		_name = name

	func to_save() -> Dictionary:
		var v = _of.get_ref()
		return v.account_to_save().get(_name, {}) if v != null else {}

	func from_save(d: Dictionary) -> void:
		var v = _of.get_ref()
		if v != null:
			v.account_from_save({_name: d})


# ---- the craftsmen's state ----

## A craftsman's saved state, made empty the first time it is asked for.
func crafter_data(crafter: int) -> Dictionary:
	if not crafter_saved.has(crafter):
		crafter_saved[crafter] = {"recipes": []}
	return crafter_saved[crafter]


## Whether the craftsman has learnt the recipe.
func crafter_knows(crafter: int, recipe_sno: int) -> bool:
	return crafter_saved.has(crafter) and (crafter_saved[crafter].recipes as Array).has(recipe_sno)


## The craftsman's level. CrafterDefinition.bUsePlayerLevel is 0 at every craftsman and no
## record gives a craftsman a level of his own, so OURS: it is the hero's (the recipes' tiers open by
## arRecipeTiers[].nRequiredLevel against it, see can_craft).
func crafter_level(_crafter: int, hero_level: int) -> int:
	return hero_level


## The craftsman's tiers (CrafterDefinition.arRecipeTiers) for a hero of `hero_level`:
## [{tier, required_level, cost (nGoldCost), recipes: SNOs, open (the level is reached),
## learnt (a tier without a price, or its recipes are among the learnt ones)}].
func crafter_tiers(crafter: int, hero_level: int) -> Array:
	var by_tier := {}
	for r in _crafter_recipes(crafter):
		var t := int(r.get("tier", 0))
		if not by_tier.has(t):
			by_tier[t] = {"tier": t, "required_level": int(r.required_level), "cost": int(r.tier_cost), "recipes": []}
		(by_tier[t].recipes as Array).append(int(r.sno))
	var out: Array = []
	var keys := by_tier.keys()
	keys.sort()
	for t in keys:
		var e: Dictionary = by_tier[t]
		e["open"] = int(e.required_level) <= crafter_level(crafter, hero_level)
		e["learnt"] = int(e.cost) <= 0 or crafter_knows(crafter, int((e.recipes as Array)[0]))
		out.append(e)
	return out


## The gold still owed for the recipe's tier (arRecipeTiers[].nGoldCost): 0 once the craftsman
## has learnt it. OURS: the tier's price is paid with the first thing made from it (the game's
## own step of buying a tier is the server's and no window of the records shows it); the rule
## vendors.crafter_tiers_paid turns the price off.
func crafter_tier_cost(recipe: Dictionary) -> int:
	var cost := int(recipe.get("tier_cost", 0))
	if cost <= 0 or not Rules.flag("vendors.crafter_tiers_paid", true):
		return 0
	return 0 if crafter_knows(int(recipe.get("crafter", -1)), int(recipe.get("sno", 0))) else cost


## Writes the recipes of the recipe's tier among the craftsman's learnt ones (a tier with
## a price only: the others need no memory).
func crafter_learn_tier(recipe: Dictionary) -> void:
	if int(recipe.get("tier_cost", 0)) <= 0:
		return
	var crafter := int(recipe.get("crafter", -1))
	var known: Array = crafter_data(crafter).recipes
	for r in _crafter_recipes(crafter):
		if int(r.get("tier", -1)) == int(recipe.get("tier", -2)) and not known.has(int(r.sno)):
			known.append(int(r.sno))


# ---- the unlocked looks ----

## Whether the look of the item is unlocked for the wardrobe.
func transmog_unlocked(item_sno: int) -> bool:
	return unlocked_transmogs.has(item_sno)


## Unlocks the look of an item (the blacksmith's salvage does, as in the game); true when it is
## new. Only a thing that is worn has a look: weapons, off-hands, armour.
signal transmog_unlocked_now(item_sno: int)
func transmog_unlock(item_sno: int) -> bool:
	if item_sno <= 0 or unlocked_transmogs.has(item_sno):
		return false
	var kind := String(items.item(item_sno).get("kind", ""))
	if not (kind in ["weapon", "offhand", "armor"]):
		return false
	unlocked_transmogs.append(item_sno)
	transmog_unlocked_now.emit(item_sno)
	return true


# ======================================================================================
# Sockets and gems (the jeweller)
# ======================================================================================

# Whether the hero has a recipe's gold and ingredients for a thing of `power`: "" | "money" |
# "materials"; and the paying. The same reading as craft(): RecipeDefinition.nCost and
# arIngredients, each scaled by its formula at the thing's item power.
func _affords(recipe: Dictionary, inventory, power: int, thing: Dictionary = {}) -> String:
	if recipe.is_empty():
		return ""
	if int(inventory.gold()) < recipe_cost(recipe, power):
		return "money"
	for ing in recipe.get("ingredients", []):
		if asks(ing, thing) and owned(ing, inventory) < ingredient_count(ing, power):
			return "materials"
	return ""


func _pay(recipe: Dictionary, inventory, power: int, thing: Dictionary = {}) -> void:
	if recipe.is_empty():
		return
	inventory.spend(0, recipe_cost(recipe, power))
	for ing in recipe.get("ingredients", []):
		if asks(ing, thing):
			_take(ing, ingredient_count(ing, power), inventory)


## Whether a recipe asks this ingredient for `thing` (the item the recipe changes). An ingredient
## with snoCondition is asked only of an item for which the condition holds: all 33 conditions
## the recipes use speak of that item (its quality modifier, item power under or from 800, its
## type's label), read by items.item_condition. Without a thing (a recipe that makes a new item)
## an ingredient under a condition is not asked.
func asks(ing: Dictionary, thing: Dictionary = {}) -> bool:
	if int(ing.get("condition", -1)) <= 0:
		return true
	return not thing.is_empty() and items.has_method("item_condition") and bool(items.item_condition(int(ing.condition), thing))


## What a recipe asks for `thing`, for a screen: [{item, name, need, have}] of the ingredients
## asked (asks()), at the thing's item power.
func needs(recipe: Dictionary, inventory, power: int, thing: Dictionary = {}) -> Array:
	var out: Array = []
	for ing in recipe.get("ingredients", []):
		if asks(ing, thing):
			out.append({"item": int(ing.item), "name": String(ing.get("name", "")), "need": ingredient_count(ing, power), "have": owned(ing, inventory)})
	return out


## The recipe a service of the kind "add_socket" or "unsocket" is paid by: the first the tab
## shows (recipes()), else the recipe record (group 49) of the craftsman's eCrafterType and the
## service's eRecipeType. The jeweller's tiers and tabs name neither Recipe_AddSocket 746073
## (eRecipeType 3, eCrafterType 3, nCost 150, 4 ingredients) nor Recipe_Unsocket 693329 (type 4,
## no cost): HYPOTHESIS that the game finds them by those two numbers, as is done here.
## {} when the records give none (then the work is free).
const GROUP_RECIPES := 49
var _typed_recipes = null          # [eCrafterType, eRecipeType] -> the first recipe sno with them
# Reads the recipes' two type numbers (every record of the group, 2,413: what made the first
# socket tab open a second late), `budget_usec` at a time (< 0: all); true when whole.
var _typed_list = null
var _typed_at := 0
var _typed_done := false
func _read_typed(budget_usec: int) -> bool:
	if _typed_done:
		return true
	if _typed_list == null:
		_typed_list = storage.toc_entries(GROUP_RECIPES)
		_typed_recipes = {}
	var t0 := Time.get_ticks_usec()
	while _typed_at < _typed_list.size():
		var id := int(_typed_list[_typed_at].id)
		var text: String = storage.record_json(id)
		var key := [_cut(text, "\"eCrafterType\":"), _cut(text, "\"eRecipeType\":")]
		if not _typed_recipes.has(key):
			_typed_recipes[key] = id
		if not _by_type.has(key[1]):
			_by_type[key[1]] = []
		_by_type[key[1]].append(id)
		_typed_at += 1
		if budget_usec >= 0 and Time.get_ticks_usec() - t0 >= budget_usec:
			break
	_typed_done = _typed_at >= _typed_list.size()
	if _typed_done:
		_typed_list = null
	return _typed_done


## Every recipe of an eRecipeType (the tempering ones, which no craftsman's tier lists).
var _by_type := {}
func recipes_of(type: int) -> Array:
	while not _read_typed(-1):
		pass
	return _by_type.get(type, [])


func service_recipe(svc: Dictionary) -> Dictionary:
	var list := recipes(svc)
	if not list.is_empty():
		return list[0]
	var want := -1
	for t in RECIPE_KINDS:
		if String(RECIPE_KINDS[t]) == String(svc.get("kind", "")):
			want = int(t)
	var crafter_type := int(_record(int(svc.get("crafter", -1))).get("eCrafterType", -1))
	if want < 0 or crafter_type < 0:
		return {}
	while not _read_typed(-1):
		pass
	var sno := int(_typed_recipes.get([crafter_type, want], -1))
	return _recipe(sno) if sno > 0 else {}


## One more socket on a thing of the hero (items.add_socket; how many a thing may hold is
## items.max_sockets, rules "items.sockets_*"). "" | "full" | "money" | "materials".
func can_add_socket(svc: Dictionary, inventory, instance: Dictionary) -> String:
	if instance.is_empty() or int(instance.get("sockets", 0)) >= int(items.max_sockets(instance)):
		return "full"
	return _affords(service_recipe(svc), inventory, int(instance.get("power", 0)), instance)


func add_socket(svc: Dictionary, inventory, instance: Dictionary) -> String:
	var why := can_add_socket(svc, inventory, instance)
	if why != "":
		return why
	if not items.add_socket(instance):
		return "full"
	_pay(service_recipe(svc), inventory, int(instance.get("power", 0)), instance)
	return ""


## Takes the gem of socket `index` out at the jeweller's price; the gem goes back to the bag
## (an instance made of its item). "" | "empty" | "money" | "materials" | "room".
func unsocket(svc: Dictionary, inventory, instance: Dictionary, index: int, level: int) -> String:
	var gems: Array = instance.get("gems", [])
	if index < 0 or index >= gems.size() or int(gems[index]) <= 0:
		return "empty"
	var why := _affords(service_recipe(svc), inventory, int(instance.get("power", 0)), instance)
	if why != "":
		return why
	var gem: Dictionary = items.roll(int(gems[index]), level, 0)
	if gem.is_empty() or int(inventory.add(gem, 1)) > 0:
		return "room"
	items.take_gem(instance, index)
	_pay(service_recipe(svc), inventory, int(instance.get("power", 0)), instance)
	return ""


## Sets the gem lying in the bag's cell into the thing's first free socket that takes it
## (items.set_gem: the gem must have an effect for this kind of thing). Free: the game does it
## in the bag itself, no record prices it. "" | "no_gem" | "no_socket".
func set_gem(inventory, instance: Dictionary, tab: int, index: int) -> String:
	var gem: Dictionary = inventory.cell(tab, index)
	if gem.is_empty() or (gem.get("socket_effects", []) as Array).is_empty():
		return "no_gem"
	for i in int(instance.get("sockets", 0)):
		if items.set_gem(instance, i, int(gem.sno)):
			inventory.remove(tab, index, 1)
			return ""
	return "no_socket"


# ======================================================================================
# Aspects (the occultist)
# ======================================================================================

## The recipe an imprint on the thing is paid by: CrafterDefinition.arImprintRecipesFromAspects[]
## {eTargetItemLabel, eItemQualityModifier, eAspectQualityModifier, snoRecipe} of the service's
## craftsman (the occultist 1192536: Recipe_Imprint_NonAncestral 2466452 for the modifiers 0, 4
## and 6, Recipe_Imprint_Ancestral 2466462 for 2; the rows repeat for eTargetItemLabel 0 and 14).
## HYPOTHESIS: a thing made here has no such modifier (ancestral and the like are the server's
## marks), so the first row with eItemQualityModifier 0 is taken; what eTargetItemLabel 14 names
## is not known and both rows give the same recipe.
func imprint_recipe(svc: Dictionary) -> Dictionary:
	var crafter := _record(int(svc.get("crafter", -1)))
	for e in _array(crafter.get("arImprintRecipesFromAspects")):
		if e is Dictionary and int(e.get("eItemQualityModifier", -1)) == 0 and _ref(e.get("snoRecipe")) > 0:
			return _recipe(_ref(e.get("snoRecipe")))
	return {}


## The aspects that may be put on the thing (items.aspects() that items.aspect_fits).
## OURS: every aspect is on offer; the game offers those the hero has in his codex or carries
## as items, which is kept by the server.
func imprint_choices(instance: Dictionary) -> Array:
	var out: Array = []
	if instance.is_empty():
		return out
	for a in items.aspects():
		if items.aspect_fits(int(a.affix), instance):
			out.append(a)
	return out


## Puts the aspect's power on the thing (items.imprint) for the recipe's gold and ingredients.
## "" | "unfit" | "money" | "materials".
func imprint(svc: Dictionary, inventory, instance: Dictionary, affix_sno: int, seed: int) -> String:
	if instance.is_empty() or not items.aspect_fits(affix_sno, instance):
		return "unfit"
	var recipe := imprint_recipe(svc)
	var power := int(instance.get("power", 0))
	var why := _affords(recipe, inventory, power, instance)
	if why != "":
		return why
	if not items.imprint(instance, affix_sno, seed):
		return "unfit"
	_pay(recipe, inventory, power, instance)
	return ""


# ======================================================================================
# Enchanting
# ======================================================================================

## The lines of a thing the occultist may change: [{index (the place in instance.affixes), text}].
## The rolled lines; once one was changed, only that one (items.enchant keeps the rule).
func enchant_choices(instance: Dictionary) -> Array:
	var out: Array = []
	var affixes: Array = instance.get("affixes", [])
	var changed := -1
	for i in affixes.size():
		if bool((affixes[i] as Dictionary).get("enchanted", false)):
			changed = i
	for i in affixes.size():
		var e: Dictionary = affixes[i]
		if String(e.get("kind", "")) == "rolled" and (changed < 0 or changed == i):
			out.append({"index": i, "text": String(e.get("text", e.get("name", "")))})
	return out


## The tab's recipe with the gold a change of this thing costs. The recipe's own nCost when it
## has one; else HYPOTHESIS: GlobalData.tEnchantementCostFormula at the thing's power
## (items.enchant_cost), times the recipe's scaling as every recipe's gold is scaled.
func enchant_recipe(svc: Dictionary, instance: Dictionary) -> Dictionary:
	var recipe := service_recipe(svc).duplicate()
	var power := int(instance.get("power", 0))
	if int(recipe.get("cost", 0)) <= 0:
		recipe["cost"] = int(ceil(float(items.enchant_cost(instance)) * _scale(recipe.get("cost_formula"), power) - 0.0001))
	else:
		recipe["cost"] = recipe_cost(recipe, power)
	recipe["cost"] = int(ceil(int(recipe.cost) * enchant_scale(int(recipe.get("sno", -1)), int(instance.get("enchant_count", 0))) - 0.0001))
	recipe["cost_formula"] = null
	if not recipe.has("ingredients"):
		recipe["ingredients"] = []
	return recipe


## What the gold of a change is multiplied by once the thing was changed `done` times:
## RecipeDefinition.arEnchantCostScalarDeltas[] {nEnchantCountMin, flDelta} (from 0: 2, from 5: 1,
## from 10: 0.5). HYPOTHESIS: 1, and for every change before the delta of the last row it reached.
func enchant_scale(recipe_sno: int, done: int) -> float:
	var out := 1.0
	var rows := _array(_record(recipe_sno).get("arEnchantCostScalarDeltas"))
	for i in done:
		var add := 0.0
		for row in rows:
			if i >= int(row.get("nEnchantCountMin", 0)):
				add = float(row.get("flDelta", 0.0))
		out += add
	return out


## Changes the line for another, for the recipe's price: "" | "unfit" | what _affords says.
func enchant(svc: Dictionary, inventory, instance: Dictionary, index: int, seed: int) -> String:
	var fits := false
	for c in enchant_choices(instance):
		fits = fits or int(c.index) == index
	if instance.is_empty() or not fits:
		return "unfit"
	var recipe := enchant_recipe(svc, instance)
	var power := int(instance.get("power", 0))
	var why := _affords(recipe, inventory, power, instance)
	if why != "":
		return why
	if not items.enchant(instance, index, seed):
		return "unfit"
	_pay(recipe, inventory, power, instance)
	return ""


# ======================================================================================
# Salvage
# ======================================================================================

## What taking a thing apart gives. The records point at a loot table per quality
## (ItemDefinition.snoSalvageTreasureClass<Quality>, else the table ItemSalvageLevels 311532:
## Normal 312329, Magic 312426, Rare 312428, Legendary 312438, Unique 1869888, Mythic 1865357),
## but no loot table is in the client's files (those SNOs are not in its list at all): the
## draw is the server's. OURS, the whole yield, by the thing's kind and quality, with the
## materials named in rules by their item records' names:
##   the kind's plain material ("vendors.salvage_weapon" CraftingMaterial_Ore_Common for a weapon,
##     an off-hand and jewelry, "vendors.salvage_armor" CraftingMaterial_Leather_Common for armour),
##     "vendors.salvage_count_<quality>" pieces (1, 2, 3, 4 from legendary up);
##   from rare up one "vendors.salvage_rare" (CraftingMaterial_Salvage_Rare);
##   from legendary up one "vendors.salvage_legendary_<weapon|armor|jewelry>"
##     (CraftingMaterial_Salvage_Legendary_Weapon / _Armor / _Jewelry).
## Each: {item (sno), name, count}. [] for a thing that is not gear.
func salvage_yield(instance: Dictionary) -> Array:
	var kind := String(instance.get("kind", ""))
	if not instance.is_empty() and gem_step(instance) > 0:
		return gem_salvage_yield(instance)
	if not instance.is_empty() and is_sigil(instance):
		return sigil_salvage_yield(instance)
	if instance.is_empty() or not (kind in ["weapon", "offhand", "armor", "jewelry"]):
		return []
	var q := int(instance.get("quality", 0))
	var out: Array = []
	var plain := Rules.text("vendors.salvage_armor", "CraftingMaterial_Leather_Common") if kind == "armor" else Rules.text("vendors.salvage_weapon", "CraftingMaterial_Ore_Common")
	var counts := [Rules.whole("vendors.salvage_count_normal", 1), Rules.whole("vendors.salvage_count_magic", 2), Rules.whole("vendors.salvage_count_rare", 3), Rules.whole("vendors.salvage_count_legendary", 4)]
	_yield(out, plain, int(counts[clampi(q, 0, 3)]))
	if q >= 2:
		# ours: how many of the rare material a rare and a legendary thing give (the game's
		# number is its server's). A socket asks 25 (Recipe_AddSocket): five rare things.
		_yield(out, Rules.text("vendors.salvage_rare", "CraftingMaterial_Salvage_Rare"), Rules.whole("vendors.salvage_rare_count_rare", 5) if q == 2 else Rules.whole("vendors.salvage_rare_count_legendary", 8))
	if q >= 3:
		match kind:
			"armor": _yield(out, Rules.text("vendors.salvage_legendary_armor", "CraftingMaterial_Salvage_Legendary_Armor"), 1)
			"jewelry": _yield(out, Rules.text("vendors.salvage_legendary_jewelry", "CraftingMaterial_Salvage_Legendary_Jewelry"), 1)
			_: _yield(out, Rules.text("vendors.salvage_legendary_weapon", "CraftingMaterial_Salvage_Legendary_Weapon"), 1)
	return out


func _yield(out: Array, record_name: String, count: int) -> void:
	var sno := _item_named(record_name)
	if sno > 0 and count > 0:
		out.append({"item": sno, "name": String(items.item(sno).get("name", record_name)), "count": count})


# An item record by its name in the game's list (-1: none).
var _item_names = null
func _item_named(record_name: String) -> int:
	if _item_names == null:
		_item_names = {}
		for en in storage.toc_entries(int(items.GROUP_ITEMS)):
			_item_names[String(en.name)] = int(en.id)
	return int(_item_names.get(record_name, -1))


## A gem's step: the number its record's name ends with (Gem_Amethyst_02 -> 2), when its type is
## the gems' (ItemDefinition.snoItemType "Gem"); 0 for any other thing. The jeweller's buttons
## speak of steps by name (Salvage_Chipped_Button, _Standard_, _Flawless_), no record gives a
## gem its step as a number: the name's own number is what there is.
func gem_step(instance: Dictionary) -> int:
	var sno := int(instance.get("sno", 0))
	if sno <= 0:
		return 0
	var it: Dictionary = items.item(sno)
	if String(storage.sno_info(int(it.get("type", -1))).get("name", "")) != "Gem":
		return 0
	var tail := String(storage.sno_info(sno).get("name", "")).get_slice("_", String(storage.sno_info(sno).get("name", "")).get_slice_count("_") - 1)
	return int(tail) if tail.is_valid_int() else 0


# The recipe that makes an item, of any craftsman ({} when none makes it).
var _makers = null
func _maker_of(item_sno: int) -> Dictionary:
	if _makers == null:
		_makers = {}
		_crafter_of(0)
		for c in _crafters.values():
			for r in _crafter_recipes(int(c)):
				if int(r.get("result", -1)) > 0 and not _makers.has(int(r.result)):
					_makers[int(r.result)] = r
	return _makers.get(item_sno, {})


## What a gem gives when taken apart, for the whole stack of the cell. The gem's own table
## (ItemDefinition.snoSalvageTreasureClassNormal) is not in the client's files: the yield is
## the server's. OURS: the fragments its making asks (the recipe that makes it:
## Recipe_GemFromFragment_Amethyst_02 asks 10 GemMaterial_Amethyst), times the rule
## "vendors.gem_salvage_share"; a gem no recipe makes (the first step) gives
## "vendors.gem_salvage_crude" fragments of the kind the next step is made of.
func gem_salvage_yield(instance: Dictionary) -> Array:
	var step := gem_step(instance)
	if step <= 0:
		return []
	var sno := int(instance.get("sno", 0))
	var stack := maxi(1, int(instance.get("count", 1)))
	var out: Array = []
	var maker := _maker_of(sno)
	if not maker.is_empty():
		for ing in maker.ingredients:
			var n := int(floor(float(ing.count) * Rules.num("vendors.gem_salvage_share", 0.5))) * stack
			if int(ing.item) > 0 and n > 0:
				out.append({"item": int(ing.item), "name": String(ing.name), "count": n})
		return out
	# no recipe makes it: the fragment of the next step of the same gem
	var name := String(storage.sno_info(sno).get("name", ""))
	var next := _item_named("%s%02d" % [name.substr(0, name.length() - 2), step + 1])
	var above := _maker_of(next) if next > 0 else {}
	if not above.is_empty() and not (above.ingredients as Array).is_empty():
		var ing: Dictionary = above.ingredients[0]
		var n := Rules.whole("vendors.gem_salvage_crude", 1) * stack
		if int(ing.item) > 0 and n > 0:
			out.append({"item": int(ing.item), "name": String(ing.name), "count": n})
	return out


## Whether the thing is a dungeon sigil: "Sigil" in its item record's name or its type's
## (DungeonSigil_FracturedPeaks). HYPOTHESIS, by the names alone.
func is_sigil(instance: Dictionary) -> bool:
	var sno := int(instance.get("sno", 0))
	if sno <= 0:
		return false
	var type_name := String(storage.sno_info(int(items.item(sno).get("type", -1))).get("name", ""))
	return String(storage.sno_info(sno).get("name", "")).contains("Sigil") or type_name.contains("Sigil")


## What a sigil gives when taken apart. OURS as the gems' yield is (the draw is the server's):
## what the recipe that makes it asks, times "vendors.sigil_salvage_share"; a sigil no recipe
## makes gives "vendors.sigil_salvage_crude" of the material named by
## "vendors.sigil_salvage_material" (the powder the sigils' recipes ask).
func sigil_salvage_yield(instance: Dictionary) -> Array:
	var out: Array = []
	var stack := maxi(1, int(instance.get("count", 1)))
	var maker := _maker_of(int(instance.get("sno", 0)))
	if not maker.is_empty():
		for ing in maker.ingredients:
			var n := int(floor(float(ing.count) * Rules.num("vendors.sigil_salvage_share", 0.5))) * stack
			if int(ing.item) > 0 and n > 0:
				out.append({"item": int(ing.item), "name": String(ing.name), "count": n})
		return out
	_yield(out, Rules.text("vendors.sigil_salvage_material", "CraftingMaterial_Salvage_Nightmare_Sigil_Powder"), Rules.whole("vendors.sigil_salvage_crude", 10) * stack)
	return out


## Takes the thing in the bag's cell apart: it is gone, its yield is counted to the hero
## (materials are counters by their item). {given: salvage_yield} | {error: "empty" | "nothing"}.
func salvage(inventory, tab: int, index: int) -> Dictionary:
	var inst: Dictionary = inventory.cell(tab, index)
	if inst.is_empty():
		return {"error": "empty"}
	var given := salvage_yield(inst)
	if given.is_empty():
		return {"error": "nothing"}
	inventory.remove(tab, index)
	for g in given:
		inventory.add_currency(int(g.item), int(g.count))
	var look := transmog_unlock(int(inst.get("sno", 0))) if Rules.flag("vendors.salvage_unlocks_look", true) else false
	return {"given": given, "look": look}


func _take(ingredient: Dictionary, n: int, inventory) -> void:
	if ingredient.has("things"):
		return                                           # crafting.all_taken, crafting.remove_taken
	var sno := int(ingredient.get("item", -1))
	var cur := int(ingredient.get("currency", 0))
	for key in [sno, cur]:
		if n > 0 and key > 0:
			var have := mini(n, int(inventory.currencies.get(key, 0)))
			if have > 0 and inventory.spend(key, have):
				n -= have
	for tab in inventory.TABS:
		var cells: Array = inventory.cells(tab)
		for i in cells.size():
			if n > 0 and not (cells[i] as Dictionary).is_empty() and int(cells[i].get("sno", -1)) == sno:
				var take := mini(n, maxi(1, int(cells[i].get("count", 1))))
				inventory.remove(tab, i, take)
				n -= take


## What salvaging an instance gives, as far as the files say: the loot table of its quality,
## ItemDefinition.snoSalvageTreasureClass{Normal, Magic, Rare, Legendary, Unique, Mythic, SetItem}
## (-1 when none). The table's contents are not at the client, so nothing is handed out here.
func salvage_table(instance: Dictionary) -> int:
	var names := ["Normal", "Magic", "Rare", "Legendary", "Unique", "Mythic", "SetItem"]
	var q := clampi(int(instance.get("quality", 0)), 0, names.size() - 1)
	var r: Dictionary = instance.get("record", {})
	return _ref(r.get("snoSalvageTreasureClass" + names[q]))


# ======================================================================================
# Records
# ======================================================================================

# The factor of a scaling formula at `power` (see recipe_cost); 1 when there is none.
func _scale(gbid, power: int) -> float:
	if gbid == null:
		return 1.0
	var key := String(gbid) if gbid is String else "0x%08x" % int(gbid)
	if key == "" or key == "0x00000000" or key == "0xffffffff":
		return 1.0
	if not _records.has(key):
		var text: String = storage.balance_row_json(key) if storage.has_method("balance_row_json") else ""
		var row = JSON.parse_string(text) if text != "" else null
		_records[key] = row if row is Dictionary else {}
	var best_start := -1
	var formula := ""
	for rg in _array((_records[key] as Dictionary).get("arRanges")):
		if not (rg is Dictionary):
			continue
		var start := int(rg.get("nItemPowerRangeStart", 0))
		if start <= power and start > best_start and rg.get("tFormula") is Dictionary:
			best_start = start
			formula = String(rg.tFormula.get("formula", ""))
	formula = formula.strip_edges()
	if formula == "":
		return 1.0
	if formula.is_valid_float():
		return formula.to_float()
	# a formula that is not a plain number: items.gd's evaluator (its own, not part of its interface)
	if items != null and items.has_method("_eval"):
		var v = items._eval(formula, power, 0.5, null)
		if v != null:
			return float(v)
	return 1.0


# The CrafterDefinition with an eCrafterType (0 Blacksmith 470222, 1 Alchemist 479254,
# 2 Occultist 1192536, 3 Jeweler 704100, ...): all the records of the group are read once.
func _crafter_of(crafter_type: int) -> int:
	if _crafters == null:
		_crafters = {}
		for en in storage.toc_entries(GROUP_CRAFTERS):
			var c := _record(int(en.id))
			var t := int(c.get("eCrafterType", -1))
			if t >= 0 and not _crafters.has(t):
				_crafters[t] = int(en.id)
	return int(_crafters.get(crafter_type, -1))


# GlobalServiceNPCData: the first content of the globals' record "service_npcs".
func _service_globals() -> Dictionary:
	if _globals == null:
		_globals = {}
		for en in storage.toc_entries(GROUP_GLOBALS):
			if String(en.name) == GLOBAL_SERVICES:
				var g := _record(int(en.id))
				if g.get("ptContent") is Array and not (g.ptContent as Array).is_empty() and g.ptContent[0] is Dictionary:
					_globals = g.ptContent[0]
	return _globals


# A condition of a recipe or a tab. The native condition_holds answers the quest's conditions
# and counts every other kind as false, so a recipe that asks for the season (Eternal_Only,
# Season_Active_Eternal: SeasonSubcondition snoSeason Eternal) or for a seasonal talent
# (S16_..._Not_1A: PlayerTalentRankSubcondition, rank 0) never showed. Ours, for a tree made only
# of the logic nodes and these two kinds (any other kind in it: the native answer):
#   SeasonSubcondition          the season the hero plays in is the server's; here the rule
#                               "vendors.season" names it by its record's name (Eternal)
#   PlayerTalentRankSubcondition a seasonal talent's rank is the server's; here every such rank
#                               is the rule "vendors.season_talent_rank" (0: none bought)
#   PlayerClassSubcondition, PlayerLevelSubcondition, WorldTierSubcondition,
#   PlayerHasContentLicenseSubcondition, PlayerOwnsExpansionSubcondition,
#   PlayerVariableIsSetSubcondition, PlayerVariableValueSubcondition,
#   PlayerHasEarnedAchievementSubcondition: at their lines in _own_condition
#   eComparisonOp as _compares reads it.
var _held := {}
## The hero's class (its record), for the conditions that ask it; the window sets it.
var hero_class := -1:
	set(v):
		if v != hero_class:
			hero_class = v
			_held = {}
			_recipes_asked = {}                              # their "active" was answered for another class
## The hero's level, for the conditions that ask it; the window sets it.
var hero_level := 0:
	set(v):
		if v != hero_level:
			hero_level = v
			_held = {}
			_recipes_asked = {}
func _holds(condition: int) -> bool:
	if condition <= 0:
		return true
	if condition_check.is_valid():
		return bool(condition_check.call(condition))
	if not _held.has(condition):
		var root = _record(condition).get("ptRootCondition")
		var ours := root is Array and not (root as Array).is_empty()
		var all := true
		if ours:
			for c in root:
				var r := _own_condition(c)
				if r < 0:
					ours = false
					break
				all = all and r == 1
		_held[condition] = all if ours else null
	if _held[condition] != null:
		return bool(_held[condition])
	if storage.has_method("condition_holds"):
		return bool(storage.condition_holds(condition))
	return true


# A subcondition's eComparisonOp: whether `have` stands to `asked` as the op says. The values,
# read from conditions whose names say the direction:
#   0 equal             Eternal_Only (2516890): season is Eternal; WorldTier_IsWorldTierEqualLessThan_2
#                       (999369): the tier is 1, or is 0
#   2 less              PlayerHealthLessThanFull (138566): health, 100
#   3 greater           Level30Plus (232680): level, 29
#   4 less or equal     Level21to30 (124526): level, 30; Level9OrLower (219507): level, 9
#   5 greater or equal  Level21to30: level, 21; Level15Plus (216874): level, 15;
#                       WorldTier_AtLeastWorldTier_3 (849323)
#   1 HYPOTHESIS: not equal (the one gap in 0..5; no record seen with it)
# The same field with these values stands in the season's, the level's, the health's, the world
# tier's and the difficulty tier's subconditions.
func _compares(have: int, op: int, asked: int) -> bool:
	match op:
		0: return have == asked
		1: return have != asked
		2: return have < asked
		3: return have > asked
		4: return have <= asked
		5: return have >= asked
	return false


# 1 holds, 0 does not, -1 a kind that is not ours to answer (see _holds).
func _own_condition(c) -> int:
	if not (c is Dictionary):
		return -1
	var t := String(c.get("__type", ""))
	var r := -1
	if t == "AnyLogicSubcondition" or t == "AllLogicSubcondition" or t == "NotLogicSubcondition":
		var subs = c.get("arConditions")
		if not (subs is Array) or (subs as Array).is_empty():
			return -1
		# a part that is not ours leaves the answer open only where it could change it: "any" with
		# a part that holds holds, "all" with a part that does not hold does not (the occultist's
		# CrafterOccultistUnlock 1324638: level >= 25, or a quest, or the codex)
		var every := true
		var some := false
		var open := false
		for sub in subs:
			var x := _own_condition(sub)
			if x < 0:
				open = true
				continue
			every = every and x == 1
			some = some or x == 1
		if open and not (some if t != "AllLogicSubcondition" else not every):
			return -1
		r = 1 if (every if t == "AllLogicSubcondition" else (some if t == "AnyLogicSubcondition" else not some)) else 0
	elif t == "SeasonSubcondition":
		var season = c.get("snoSeason")
		var same: bool = season is Dictionary and String(season.get("name", "")) == Rules.text("vendors.season", "Eternal")
		var op := int(c.get("eComparisonOp", 0))
		if op > 1:                                           # a season is the same or another: no order to compare by
			return 0
		r = 1 if same == (op == 0) else 0
	elif t == "PlayerClassSubcondition":
		# fPlayerClass: a flag per class, in the classes' order (items.class_index); the smith's
		# weapon recipes ask it (PlayerUses2HSwords 216463, ...). Without a hero's class: holds.
		var flags = c.get("fPlayerClass")
		var at: int = items.class_index(hero_class) if hero_class > 0 else -1
		r = 1 if at < 0 or not (flags is Array) or (at < (flags as Array).size() and int(flags[at]) != 0) else 0
	elif t == "WorldTierSubcondition":
		# OURS: the world's tier is the server's; here the rule "vendors.world_tier"
		# (WorldTier_AnyTorment 1968151 asks tier >= 4)
		r = 1 if _compares(Rules.whole("vendors.world_tier", 0), int(c.get("eComparisonOp", 0)), int(c.get("eWorldTier", 0))) else 0
	elif t == "PlayerHasContentLicenseSubcondition":
		# OURS: which expansions the account owns is the server's; here the rule
		# "vendors.content_owned" answers for every licence (eContentLicenseId)
		r = 1 if Rules.flag("vendors.content_owned", true) else 0
	elif t == "PlayerLevelSubcondition":
		# the hero's level (RunesUnlocked 2088842 asks level >= 20). Without a hero's level: holds.
		r = 1 if hero_level <= 0 or _compares(hero_level, int(c.get("eComparisonOp", 0)), int(c.get("nLevel", 0))) else 0
	elif t == "PlayerOwnsExpansionSubcondition":
		r = 1 if Rules.flag("vendors.content_owned", true) else 0   # OURS, as the licence above
	elif t == "PlayerVariableIsSetSubcondition":
		# OURS: the designers' variables of a player (gbidDesignerVariable) are kept by the server;
		# here none is set. The jeweller's tabs ask one: S07_IsNotSeasonalCrafter (2177736) is
		# "not set" and holds, S07_IsSeasonalCrafter (2177670) does not.
		r = 0
	elif t == "PlayerVariableValueSubcondition":
		# OURS: a variable not set is worth 0 (Lootee_TalismanUnlocked 2326179: not equal 0)
		r = 1 if _compares(0, int(c.get("eComparisonOp", 0)), int(c.get("nValue", 0))) else 0
	elif t == "PlayerHasEarnedAchievementSubcondition":
		r = 1 if has_earned.is_valid() and bool(has_earned.call(_ref(c.get("snoAchievement")))) else 0      # (achievements.gd)
	elif t == "PlayerTrackedRewardSubcondition":
		r = 1 if has_tracked.is_valid() and bool(has_tracked.call(_ref(c.get("snoTrackedReward")))) else 0      # (renown.gd)
	elif t == "PlayerTalentRankSubcondition":
		r = 1 if _compares(Rules.whole("vendors.season_talent_rank", 0), int(c.get("eComparisonOp", 0)), int(c.get("dwTalentRank", 0))) else 0
	else:
		return -1
	return (1 - r) if int(c.get("bNegate", 0)) != 0 else r


func _record(sno: int) -> Dictionary:
	if sno <= 0:
		return {}
	if not _records.has(sno):
		_records[sno] = _read_record(sno)
	return _records[sno]


# A record read and not kept.
func _read_record(sno: int) -> Dictionary:
	var text: String = storage.record_json(sno) if sno > 0 else ""
	var r = JSON.parse_string(text) if text != "" else null
	if not (r is Dictionary):
		return {}
	r["name"] = String(storage.sno_info(sno).get("name", ""))
	return r


func _ref(v) -> int:
	if v is Dictionary:
		return int(v.get("sno", -1))
	if v is float or v is int:
		return int(v)
	return -1


func _refs(v) -> Array:
	var out: Array = []
	for e in _array(v):
		var s := _ref(e)
		if s > 0:
			out.append(s)
	return out


func _array(v) -> Array:
	return v if v is Array else []


# A craftsman tab's shown name. No field of CrafterTabDefinition names its label, and the tab's
# panel template holds only the panel's inner texts: the names stand in the string list Crafting
# 270735 under keys the game's code picks ("tab_blacksmith_Repair" Naprawa, "tab_jeweler_AddSocket"
# Dodaj gniazdo, "CraftGems"). OURS: the key is guessed from the tab record's name (as it is,
# without "Items", without the last "s", each alone and after "tab_<craftsman>_"); a tab whose
# key does not follow that is named in the rule vendors.tab_labels ("Record=Key;..."). "" when
# nothing is found (the caller then shows the record's name).
const CRAFT_TEXTS := 270735
const CUBE_TEXTS := 2317129                   # the list HoradricCube
const SALVAGE_TEXTS := 4273                   # the list Salvage: the questions before a taking apart
func _tab_label(tab_name: String, crafter_word: String) -> String:
	if tab_name == "":
		return ""
	var tries: Array = []
	for pair in Rules.text("vendors.tab_labels", "ImprintAspects=tab_occultist_EssenceImbue;TemperItems=TemperingOverlayTitle;MasterworkItems=Overlay_ItemMasterwork;potion=tab_alchemist_UpgradePotion;RefineResources=tab_alchemist_ResourceRefining;CraftElixirs=tab_alchemist_BrewElixirs;CraftIncense=tab_alchemist_Incense;ForgeEquipment=tab_Recipes;SalvageGems=SalvageGrid;SalvageCharms=SalvageGrid;SalvageSeals=SalvageGrid;craft_key=DungeonKey").split(";", false):
		var kv := pair.split("=")
		if kv.size() == 2 and kv[0].strip_edges() == tab_name:
			tries.append(kv[1].strip_edges())
	for stem in [tab_name, tab_name.trim_suffix("Items"), tab_name.trim_suffix("s")]:
		tries.append("tab_%s_%s" % [crafter_word, stem])
		tries.append(stem)
	for key in tries:
		var t := _shown(storage.text(CRAFT_TEXTS, String(key)))
		if t != "":
			return t.strip_edges()
	return ""


func _shown(s) -> String:
	if s == null or String(s) == "":
		return ""
	return GameText.plain(String(s))


# ======================================================================================
# Saving (save_game.gd's "shops" part)
# ======================================================================================

# For every shop whose goods were drawn a save names what is left of them (the draw is the same
# again from its key, stock()); a shop not opened since the load keeps its list (_saved_left)
# until stock() draws it.
var _saved_left := {}              # "actor:level:class:seed" -> Array of [item sno, seed]

# OURS as a whole (the game keeps this on its servers; opisy/zapis_gry.md p. 2.9). The part:
#   stock         {vendor's actor: [{level, class, seed, left: [[item, seed], ...]}]}: for each
#                 draw of a shop's goods (stock()'s key: the hero's level and class, the number
#                 of the restock period) the goods not bought yet
#   buyback       [{item (items.to_save()), price, currency}], the newest first
#   play_seconds  the clock the restock periods are counted by (tick())
#   potion_tier   the alchemist's upgrades of the healing potion
#   stash_tab     the tab the chest's window stands on
#   restocks      [[vendor's actor, how many times new goods were paid for]]
# The chest itself, the craftsmen and the looks are the account's (account_to_save()).


func to_save() -> Dictionary:
	var left := {}                     # the key's four numbers -> Array of [item, seed]
	for k in _saved_left:
		var key: Array = []
		for part in String(k).split(":"):
			key.append(int(part))
		if key.size() == 4:
			left[key] = _pairs(_saved_left[k])
	for key in _stocks:
		var goods: Array = []
		for g in _stocks[key]:
			goods.append([int(g.get("sno", 0)), int(g.get("seed", 0))])
		left[[int(key[0]), int(key[1]), int(key[2]), int(key[3])]] = goods
	var keys: Array = left.keys()
	keys.sort()
	var stock_out := {}
	for key in keys:
		var actor := str(int(key[0]))
		if not stock_out.has(actor):
			stock_out[actor] = []
		(stock_out[actor] as Array).append({"level": int(key[1]), "class": int(key[2]), "seed": int(key[3]), "left": left[key]})
	var row: Array = []
	for e in buyback:
		var thing: Dictionary = items.to_save(e.get("instance", {}))
		if not thing.is_empty():
			row.append({"item": thing, "price": int(e.get("price", 0)), "currency": int(e.get("currency", 0))})
	return {"stock": stock_out, "buyback": row, "play_seconds": float(play_seconds), "potion_tier": int(potion_tier), "stash_tab": int(stash_tab),
		"restocks": _restocks.keys().map(func(a): return [int(a), int(_restocks[a])])}


## Takes a saved part; a field it lacks is the starting state (fresh shops, an empty buy-back
## row, the clock at 0). A thing of the row the game has no more is passed over.
func from_save(d: Dictionary) -> void:
	_stocks = {}
	_saved_left = {}
	var saved = d.get("stock")
	if saved is Dictionary:
		for actor in saved:
			if not str(actor).is_valid_int() or not (saved[actor] is Array):
				continue
			for e in saved[actor]:
				if e is Dictionary and e.get("left") is Array:
					_saved_left["%d:%d:%d:%d" % [int(str(actor)), int(e.get("level", 0)), int(e.get("class", 0)), int(e.get("seed", 0))]] = _pairs(e.left)
	buyback = []
	var row = d.get("buyback")
	if row is Array:
		for e in row:
			if not (e is Dictionary) or not (e.get("item") is Dictionary):
				continue
			var inst: Dictionary = items.from_save(e.item)
			if not inst.is_empty():
				buyback.append({"instance": inst, "price": int(e.get("price", 0)), "currency": int(e.get("currency", 0))})
	play_seconds = maxf(0.0, float(d.get("play_seconds", 0.0)))
	_restocks = {}
	for e in _pairs(d.get("restocks")):
		_restocks[e[0]] = maxi(0, e[1])
	potion_tier = maxi(0, int(d.get("potion_tier", 0)))
	stash_tab = maxi(0, int(d.get("stash_tab", 0)))
	_healed_at = -1.0


# A list of [item, seed] pairs with whole numbers (JSON gives every number back as a real one).
func _pairs(list) -> Array:
	var out: Array = []
	if list is Array:
		for e in list:
			if e is Array and e.size() >= 2:
				out.append([int(e[0]), int(e[1])])
	return out


# A shop's fresh draw without the things a save says were bought.
func _left_only(key: Array, goods: Array) -> void:
	var k := "%d:%d:%d:%d" % [int(key[0]), int(key[1]), int(key[2]), int(key[3])]
	if not _saved_left.has(k):
		return
	var left := {}
	for e in _saved_left[k]:
		if e is Array and e.size() >= 2:
			left["%d:%d" % [int(e[0]), int(e[1])]] = true
	for i in range(goods.size() - 1, -1, -1):
		if not left.has("%d:%d" % [int(goods[i].get("sno", 0)), int(goods[i].get("seed", 0))]):
			goods.remove_at(i)
	_saved_left.erase(k)


## One item drawn as a shop's goods are (stock(), above), for another stand-in of the server's
## draws (loot.gd: what a kill leaves): an item of the items.gd `kinds` that passes the same
## tests (eMagicType 0, found in play, no fixed power, a gold price, usable by the class, its
## required level reached, a name and a picture), its quality by STOCK_QUALITY_WEIGHT, made at
## `level`. {} when the tries run out. OURS, as stock() is.
func draw(kinds: Array, level: int, class_sno: int, rng: RandomNumberGenerator) -> Dictionary:
	_read_pools()
	var types: Array = []
	for k in kinds:
		types.append_array(_pools.get(k, []))
	var class_at: int = items.class_index(class_sno) if class_sno > 0 else -1
	var gold := 0   # inventory.gd CURRENCY_GOLD: ItemDefinition.eCurrencyType 0
	var tries := Rules.whole("vendors.stock_tries", 60)
	while tries > 0 and not types.is_empty():
		tries -= 1
		var may: Array = _type_items.get(int(types[rng.randi_range(0, types.size() - 1)]), [])
		if may.is_empty():
			continue
		var sno := int(may[rng.randi_range(0, may.size() - 1)])
		var f: Array = _item_facts.get(sno, [])
		if f.size() < 7 or int(f[1]) != 0 or (int(f[0]) & int(items.ITEM_FLAGS_NOT_FOUND)) != 0 or int(f[3]) <= 0 or int(f[4]) != gold:
			continue
		if int(f[5]) > level or int(f[6]) > 0 or (class_at >= 0 and (int(f[2]) & (1 << class_at)) == 0):
			continue
		var d: Dictionary = items.item(sno)
		if not _sellable(d, kinds, level, class_sno, gold):
			continue
		var inst: Dictionary = items.roll(sno, level, rng.randi(), _stock_quality(d, rng))
		if not inst.is_empty():
			return inst
	return {}
