extends RefCounted
## What the craftsmen do to a thing beyond the plain making: tempering and masterworking at the
## smith's, the works of the Horadric Cube, and the makings whose result is drawn. Everything by
## the recipes' records (RecipeDefinition, group 49); vendors.gd reads them (_recipe) and pays.
##
## The fields read here:
##   arIngredients[].eIngredientType 1 + tItemDescription    any thing that fits the description
##       {arItemLabels, tRequirements, hItemDescriptionText -> a text of the list
##       RecipeIngredientDescriptions 2358050 "3x {c_rare}Rare{/c} ..."}
##   tItemModificationDescription   the cube's work on a thing: tHostItemDescription (which things),
##       eItemModificationAction (what is done), tHostItemAffixSelector (which of its lines),
##       tTargetItemAffixSelector (which lines may come), eAffixModificationScope 1 (all of them),
##       eItemQualityModifier (the modifier given)
##   arTransfigureActions, flChanceToMakeUnmodifiable        the work drawn by weight
##   tItemRecycleDescription {dwQuantity, tItemRequirements} the same unique thing so many times
##   arBundledRecipes               a bundle's recipes: a work is named by its bundle
##   snoItem                        where it only stands for a draw (drawn())
##   temperingData.eTemperingRecipeRarity                    the tier of a tempering
## and of GlobalData: tMasterworkData's recipes, arIQMSpecifiers[].arAdditionalAffixes.
##
## HYPOTHESIS, from the recipes' names and texts:
##   eItemModificationAction 0 a line more, 1 a line for another, 2 a line made greater, 6 a
##     line's values drawn again, 7 a line less, 8 transfigured, 9 made legendary, 10 given the
##     modifier; eAction of arTransfigureActions 0 and 3 a line more, 1 for another, 2 greater,
##     4 and 5 leave the lines as they are (not known: 5 stands with the weight 0 at the lesser).
##   eAffixSelectorType 0 any, 1 AffixDefinition.eCategory, 2 gbidAffixFamily, 4 arAffixSkillTags,
##     5 arAffixTags.
##   dwExcludedAffixTypes, a bit per kind of line, set: left out. Of a thing's lines bit 1 the
##     rolled ones, 5 the tempered, 10 the power, 13 what a transfiguration gave; of those that
##     may come bit 1 the lines any thing may roll, 4 the legendary powers, 0 those only named
##     by a tag or a family.
## OURS: the draws (the server's in the game), which things of the bag go besides the chosen one
## (the cheapest first), that every tempering is known (rule "vendors.temper_tier": which tier is
## offered; in the game each is taught by a manual, ItemDefinition.snoRecipe).

const Rules = preload("res://viewer/rules.gd")
const Runes = preload("res://viewer/runes.gd")
const GameText = preload("res://viewer/game_text.gd")

const INGREDIENT_TEXTS := 2358050        # the string list RecipeIngredientDescriptions
const CRAFT_TEXTS := 270735              # the string list Crafting

const TYPE_TEMPER := 11
const TYPE_TEMPER_RESET := 12
const TYPE_MAKE := 16
const TYPE_MODIFY := 18
const TYPE_RECYCLE := 20
const TYPE_BUNDLE := 21

const ADD := 0
const CHANGE := 1
const GREATER := 2
const REROLL := 6
const REMOVE := 7
const TRANSFIGURE := 8
const TO_LEGENDARY := 9
const MODIFIER := 10

const ROLLED_LINES := 1 << 1
const TEMPERED_LINES := 1 << 5
const POWER_LINE := 1 << 10
const GIVEN_LINES := 1 << 13

# The items that stand for "any of that quality" as a recipe's snoItem (Icon_Item_Common ...:
# only a picture and a name). HYPOTHESIS, read from their names; the records say eMagicType 0.
const ICONS := {2597562: 0, 2597570: 1, 2597572: 2, 2597574: 3, 2597577: 4}

var storage
var items
var _held_by: WeakRef                # vendors.gd holds this file's object: not the other way round too
var vendors:
	get: return _held_by.get_ref()


func _init(p_vendors) -> void:
	_held_by = weakref(p_vendors)
	storage = vendors.storage
	items = vendors.items


# ---- descriptions of things -------------------------------------------------------------------

## What vendors.gd keeps of a recipe's record beyond its price (_recipe).
func fields(r: Dictionary) -> Dictionary:
	var out := {}
	match int(r.get("eRecipeType", 0)):
		TYPE_MODIFY:
			out["work"] = r.get("tItemModificationDescription", {})
			if int((out.work as Dictionary).get("eItemModificationAction", 0)) == TRANSFIGURE:
				out["draws"] = r.get("arTransfigureActions", [])
				out["fixes"] = float(r.get("flChanceToMakeUnmodifiable", 0.0))
		TYPE_RECYCLE:
			out["recycle"] = r.get("tItemRecycleDescription", {})
		TYPE_BUNDLE:
			out["bundle"] = vendors._refs(r.get("arBundledRecipes"))
	return out


## Whether `thing` fits a description (tItemDescription, tHostItemDescription): all its
## arItemLabels are among the thing's (HYPOTHESIS: all; [8, 1] is the one-handed axe, [54, 14] worn armour), and its
## requirements hold.
func describes(d: Dictionary, thing: Dictionary) -> bool:
	if thing.is_empty():
		return false
	for l in d.get("arItemLabels", []):
		if not items._has(thing.get("labels", []), int(l)):
			return false
	return meets(d.get("tRequirements", {}), thing)


## Whether the thing holds ItemRequirements: each span counts only when its bDefine... is set;
## the item power when a number is given.
func meets(r: Dictionary, thing: Dictionary) -> bool:
	var level: int = items._quality_level(thing)
	if int(r.get("bDefineItemQualityLevelRequirement", 0)) != 0 and (level < int(r.get("eMinItemQualityLevel", 0)) or level > int(r.get("eMaxItemQualityLevel", 8))):
		return false
	if int(r.get("bDefineItemDisplayedQualityLevelRequirement", 0)) != 0 and (level < int(r.get("eMinItemDisplayedQualityLevel", 0)) or level > int(r.get("eMaxItemDisplayedQualityLevel", 8))):
		return false
	if int(r.get("bDefineItemQualityModifierRequirement", 0)) != 0 and int(thing.get("quality_modifier", 0)) != int(r.get("eItemQualityModifierRequirement", 0)):
		return false
	if int(r.get("bDefineRuneRarityRequirement", 0)) != 0:
		var rec: Dictionary = thing.get("record", {})
		var rarity := int(rec.get("eRuneRarity", -1))
		if rec.get("snoRunePower") == null or rarity < int(r.get("eMinRuneRarity", 0)) or rarity > int(r.get("eMaxRuneRarity", 3)):
			return false
	var power := int(thing.get("power", 0))
	if int(r.get("nMinItemPower", 0)) > 0 and power < int(r.nMinItemPower):
		return false
	return int(r.get("nMaxItemPower", 0)) <= 0 or power <= int(r.nMaxItemPower)


## The text a description has ("1x Common, Magic, Rare or Legendary item"), "" without one.
func words(d: Dictionary) -> String:
	return GameText.plain(items._text_by_hash(INGREDIENT_TEXTS, int(d.get("hItemDescriptionText", 0))))


## Nothing may be changed on it any more (the attribute Item_Unmodifiable).
static func is_fixed(thing: Dictionary) -> bool:
	return bool(thing.get("unmodifiable", false))


# ---- the things a recipe takes ----------------------------------------------------------------

## The things of the bag an ingredient that is a description takes, `count` of them: [[tab,
## index, how many]], null when there are not enough. `first`: the thing chosen, which goes
## before the others; the rest by their worth, the cheapest first (OURS). `held` holds what
## other ingredients took already ("tab:index" -> how many); `spare` is not taken.
func takes(ing: Dictionary, count: int, inventory, first: Dictionary = {}, held := {}, spare = null):
	var fit: Array = []
	for tab in inventory.TABS:
		var cells: Array = inventory.cells(tab)
		for i in cells.size():
			var c: Dictionary = cells[i]
			if c.is_empty() or is_same(c, spare) or not _suits(ing, c):
				continue
			fit.append([0 if is_same(c, first) else 1, int(c.get("value", 0)), tab, i, maxi(1, int(c.get("count", 1))) - int(held.get("%d:%d" % [tab, i], 0))])
	fit.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and (a[1] < b[1] or (a[1] == b[1] and [a[2], a[3]] < [b[2], b[3]]))))
	var out: Array = []
	for f in fit:
		if count <= 0:
			break
		var n := mini(count, int(f[4]))
		if n > 0:
			out.append([f[2], f[3], n])
			count -= n
	if count > 0:
		return null
	for o in out:
		var k := "%d:%d" % [o[0], o[1]]
		held[k] = int(held.get(k, 0)) + int(o[2])
	return out


# Whether a thing may go as the ingredient: what it describes, or the item it names.
func _suits(ing: Dictionary, thing: Dictionary) -> bool:
	if ing.has("things"):
		return describes(ing.things, thing)
	return int(ing.get("item", -1)) == int(thing.get("sno", 0)) and (int(ing.get("condition", -1)) <= 0 or items.item_condition(int(ing.condition), thing))


## How many things of the bag an ingredient that is a description has.
func has(ing: Dictionary, inventory) -> int:
	var n := 0
	for tab in inventory.TABS:
		for c in inventory.cells(tab):
			if not (c as Dictionary).is_empty() and describes(ing.get("things", {}), c):
				n += maxi(1, int(c.get("count", 1)))
	return n


# Every thing a recipe's descriptions take: [[tab, index, n]], or null when one is short. (An
# ingredient that names its item is taken by vendors._pay.) The chosen thing goes first;
# `keep`: it is worked on and stays.
func all_taken(recipe: Dictionary, thing: Dictionary, inventory, keep := false):
	var out: Array = []
	var held := {}
	var used := keep or thing.is_empty()
	for pass_own in [true, false]:                       # the chosen thing's own ingredient first
		for ing in recipe.get("ingredients", []):
			if not ing.has("things") or (not thing.is_empty() and describes(ing.things, thing)) != pass_own:
				continue
			var got = takes(ing, int(ing.get("count", 1)), inventory, thing if not used else {}, held, thing if keep else null)
			if got == null:
				return null
			used = true
			out.append_array(got)
	return out


func remove_taken(taken: Array, inventory) -> void:
	for t in taken:
		inventory.remove(int(t[0]), int(t[1]), int(t[2]))


# ---- the works a thing may have ---------------------------------------------------------------

## What may be done to `thing` at a service: [{recipe, name, kind, why}], kind: "temper",
## "temper_reset", "refine", "perfect", "recapstone", "modify", "recycle", "make"; why: "" or what is
## short (vendors._affords, or "materials" for things of the bag).
func works(svc: Dictionary, inventory, thing: Dictionary) -> Array:
	if thing.is_empty() or is_fixed(thing):
		return []
	match String(svc.get("kind", "")):
		"temper": return _tempers(inventory, thing)
		"masterwork": return _masterworks(inventory, thing)
		"cube": return _cube_works(svc, inventory, thing)
	return []


## Whether the service has anything to do with the thing at all, without listing it.
func takes_in(svc: Dictionary, thing: Dictionary) -> bool:
	if thing.is_empty() or is_fixed(thing) or (thing.get("slots", []) as Array).is_empty() or not thing.has("seed"):
		return false
	match String(svc.get("kind", "")):
		"temper": return can_temper(thing)
		"masterwork": return can_refine(thing)
	return true


func _work(recipe: Dictionary, name: String, kind: String, inventory, thing: Dictionary) -> Dictionary:
	return {"recipe": recipe, "name": name, "kind": kind, "why": vendors._affords(recipe, inventory, int(thing.get("power", 0)), thing)}


# The temperings of the tier offered, without the nine zLEGACY_ ones (dwFlags bit 0 is on all the
# others), and the records of their lines, read `budget_usec` at a time (< 0: all; the worker
# does it ahead, vendors.prime); true when whole.
var _temperings: Array = []
var _temper_at := 0
var _temper_lock := Mutex.new()
func read_ahead(budget_usec: int) -> bool:
	_temper_lock.lock()
	var all: Array = vendors.recipes_of(TYPE_TEMPER)
	var t0 := Time.get_ticks_usec()
	while _temper_at < all.size():
		var sno := int(all[_temper_at])
		_temper_at += 1
		var text: String = storage.record_json(sno)
		if (vendors._cut(text, "\"dwFlags\":") & 1) != 0:
			var rank: int = vendors._cut(text, "\"eTemperingRecipeRarity\":")
			var family := text.substr(text.find("\"gbidRecipeFamily\":") + 19, 12)
			if rank == Rules.whole("vendors.temper_tier", 2):
				_take_temper(sno)
				_families[family] = 0
			elif not _families.has(family) or _families[family] is Array and int(_families[family][0]) > rank:
				_families[family] = [rank, sno]
		if budget_usec >= 0 and Time.get_ticks_usec() - t0 >= budget_usec:
			break
	var done := _temper_at >= all.size()
	if done:      # (a family without a recipe of that rank: 9 have no lowest one)
		for family in _families:
			if _families[family] is Array:
				_take_temper(int(_families[family][1]))
				_families[family] = 0
	_temper_lock.unlock()
	return done


# gbidRecipeFamily: the ranks of one tempering. -> [rank, recipe] of its lowest, or 0 once one of it is offered.
var _families := {}
func _take_temper(sno: int) -> void:
	for ref in (items._record(sno).get("temperingData", {}) as Dictionary).get("arTemperedAffixes", []):
		items._record(items._ref(ref.get("snoAffix")))
	_temperings.append(sno)
	_tempering(sno)                              # 0.13 s for the fifty a thing may have


# A tempering's recipe, read once; one that hangs on a condition is asked every time.
var _tempering_of := {}
func _tempering(sno: int) -> Dictionary:
	if not _tempering_of.has(sno):
		var recipe: Dictionary = vendors._recipe(sno)
		if vendors._ref(items._record(sno).get("snoActiveCondition")) > 0:
			return recipe
		_tempering_of[sno] = recipe
	return _tempering_of[sno]


## "Only Rare and Legendary items can be Tempered" (Errors, Temper_UnsupportedItemQuality), with
## a tempered line to change or room for one.
func can_temper(thing: Dictionary) -> bool:
	if not (int(thing.get("quality", 0)) in [items.QUALITY_RARE, items.QUALITY_LEGENDARY]):
		return false
	var lines := 0
	var tempered := 0
	for e in thing.get("affixes", []):
		tempered += 1 if String(e.get("kind", "")) == "tempered" else 0
		lines += 1 if String(e.get("kind", "")) in ["rolled", "forced", "tempered"] else 0
	var most := int(items.temper_limits(thing).affixes)
	return most > 0 and (tempered >= most or lines < items._affix_count(int(thing.get("rolled_quality", thing.get("quality", 0)))))


# Tempering: the recipes of eRecipeType 11 of the tier offered whose lines this thing may take
# (items.temper_choices: temperingData.gbidItemLabelGroup, arTemperedAffixes, usableByClass);
# with no tempering left, the recipe that gives them back (type 12).
func _tempers(inventory, thing: Dictionary) -> Array:
	var out: Array = []
	if not can_temper(thing):
		return out
	var left: bool = int(thing.get("temper_count", 0)) < int(items.temper_limits(thing).uses)
	if left:
		while not read_ahead(-1):
			pass
		for sno in _temperings:
			if items.temper_choices(thing, sno).is_empty():
				continue
			var recipe: Dictionary = _tempering(sno)
			if bool(recipe.active) and not bool(recipe.hidden):
				out.append(_work(recipe, String(recipe.name), "temper", inventory, thing))
		out.sort_custom(func(a, b): return String(a.name).naturalnocasecmp_to(String(b.name)) < 0)
	if int(thing.get("temper_count", 0)) > 0:
		for sno in vendors.recipes_of(TYPE_TEMPER_RESET):
			out.append(_work(vendors._recipe(sno), _craft_text("Tempering_Reset"), "temper_reset", inventory, thing))
	return out


## Masterworking as GlobalData.tMasterworkData has it: of eMinIQL (rare) or better.
func can_refine(thing: Dictionary) -> bool:
	return thing.has("seed") and not (thing.get("slots", []) as Array).is_empty() \
		and items._quality_level(thing) >= int((items._content.get("tMasterworkData", {}) as Dictionary).get("eMinIQL", 0))


# snoRefinementRecipe raises the quality up to nRefinementCap; snoEnhancementRecipe ("Upgrade
# once more to Masterwork a random affix") then gives one line the capstone; snoRerollRecipe
# ("Reroll for a different Masterwork Affix") moves it. The older twelve ranks
# (GlobalData.arMasterworkRanks, items.masterwork) are not offered: the smith's texts speak of
# the quality only.
func _masterworks(inventory, thing: Dictionary) -> Array:
	if not can_refine(thing):
		return []
	var m: Dictionary = items._content.get("tMasterworkData", {})
	var at := int(thing.get("item_refinement", 0))
	var cap := int(m.get("nRefinementCap", 0))
	var field := "snoRefinementRecipe"
	var name := GameText.plain(String(storage.text(CRAFT_TEXTS, "Masterwork_QualityCounter_Progress")).replace("{s1}", str(at)).replace("{s2}", str(cap)))
	var kind := "refine"
	if at >= cap:
		var done := _capstone(thing) >= 0
		field = "snoRerollRecipe" if done else "snoEnhancementRecipe"
		name = _craft_text("Masterwork_Reroll" if done else "Masterwork_New")
		kind = "recapstone" if done else "perfect"
		if _lines(thing, _picker(ROLLED_LINES | TEMPERED_LINES)).is_empty():
			return []
	var recipe: Dictionary = vendors._recipe(vendors._ref(m.get(field)))
	return [] if recipe.is_empty() else [_work(recipe, name, kind, inventory, thing)]


func _capstone(thing: Dictionary) -> int:
	var lines: Array = thing.get("affixes", [])
	for i in lines.size():
		if int(lines[i].get("masterwork_rank", 0)) > 0:
			return i
	return -1


func _craft_text(label: String) -> String:
	return GameText.plain(String(storage.text(CRAFT_TEXTS, label))).replace("\n", " ").replace("\r", "").strip_edges()


# ---- the cube ---------------------------------------------------------------------------------

var _bundle_of := {}               # crafter -> {recipe -> its bundle}

# The bundle that names a recipe ("Add Affix", "3 to 1 Transmutation"), the outermost shown.
func _bundles(crafter: int) -> Dictionary:
	if not _bundle_of.has(crafter):
		var up := {}
		for r in vendors._crafter_recipes(crafter):
			for m in r.get("bundle", []):
				up[int(m)] = r
		_bundle_of[crafter] = up
	return _bundle_of[crafter]


# The recipe's own name, else that of the nearest bundle that has one; "" when it is in a bundle
# that is hidden (bRecipeIsHidden: the runewords, found by trying).
func _cube_name(crafter: int, recipe: Dictionary) -> String:
	var up := _bundles(crafter)
	var r := recipe
	var name := ""
	for i in 8:
		if bool(r.get("hidden", false)) or not bool(r.get("active", true)):
			return ""
		if name == "":
			name = GameText.plain(String(storage.text(int(r.sno), "Name")))
		if not up.has(int(r.sno)):
			break
		r = up[int(r.sno)]
	return name


func _cube_works(svc: Dictionary, inventory, thing: Dictionary) -> Array:
	var out: Array = []
	var crafter := int(svc.get("crafter", -1))
	_offer = vendors.imprint_choices(thing)
	_offer_to = thing
	_offer_pool = null
	for r in vendors._crafter_recipes(crafter):
		var kind := ""
		match int(r.type):
			TYPE_MODIFY:
				if not can_modify(r, thing):
					continue
				kind = "modify"
			TYPE_RECYCLE:
				if not meets((r.recycle as Dictionary).get("tItemRequirements", {}), thing):
					continue
				kind = "recycle"
			TYPE_MAKE, 0:
				if not (r.ingredients as Array).any(func(ing): return (ing.has("things") or int(ing.item) == int(thing.get("sno", 0))) and _suits(ing, thing)):
					continue
				if makes(r).is_empty():
					continue
				kind = "make"
			_:
				continue
		var name := _cube_name(crafter, r)
		if name == "":
			continue
		var w := _work(r, name, kind, inventory, thing)
		if w.why == "" and _spent(r, kind, thing, inventory) == null:
			w.why = "materials"
		out.append(w)
	_offer_to = null
	_offer_pool = null
	return out


func _spent(recipe: Dictionary, kind: String, thing: Dictionary, inventory):
	if kind == "recycle":
		return takes({"item": int(thing.get("sno", 0)), "things": {"tRequirements": (recipe.recycle as Dictionary).get("tItemRequirements", {})}, "same": true},
			int((recipe.recycle as Dictionary).get("dwQuantity", 3)), _only(inventory, int(thing.get("sno", 0))), thing)
	return all_taken(recipe, thing, inventory, not (kind in ["make", "recycle"]))


# The bag as takes() asks it, with only the things of one item in it.
func _only(inventory, sno: int):
	return OneItem.new(inventory, sno)


class OneItem:
	var bag
	var sno: int
	var TABS: Array
	func _init(p_bag, p_sno: int) -> void:
		bag = p_bag
		sno = p_sno
		for t in p_bag.TABS:
			TABS.append(t)
	func cells(tab: int) -> Array:
		return bag.cells(tab).map(func(c): return c if int((c as Dictionary).get("sno", 0)) == sno else {})


## Whether a cube's work may be done to the thing: it is the described one, and there is a line
## for it to work on or to come.
func can_modify(recipe: Dictionary, thing: Dictionary) -> bool:
	var w: Dictionary = recipe.get("work", {})
	if is_fixed(thing) or not thing.has("seed") or not describes(w.get("tHostItemDescription", {}), thing):
		return false
	var host: Dictionary = w.get("tHostItemAffixSelector", {})
	var target: Dictionary = w.get("tTargetItemAffixSelector", {})
	match int(w.get("eItemModificationAction", 0)):
		ADD:
			return not _room_quality(thing).is_empty() and not _coming(thing, target).is_empty()
		CHANGE:
			return not _lines(thing, host).is_empty() and not _coming(thing, target).is_empty()
		GREATER:
			return _lines(thing, host).any(func(i): return not bool(thing.affixes[i].get("is_greater_affix", false)))
		REROLL, REMOVE:
			return not _lines(thing, host).is_empty()
		TRANSFIGURE:
			return (recipe.get("draws", []) as Array).any(func(a): return _may_draw(a, thing))
		TO_LEGENDARY:
			return not _powers(thing, target).is_empty()
		MODIFIER:
			return int(thing.get("quality_modifier", 0)) != int(w.get("eItemQualityModifier", 0))
	return false


# The quality at which one line more has room: {quality} its own when a line is free, else the
# next above it (a normal thing becomes magic, a magic one rare). OURS: the recipe takes a
# common thing too, which has no line at all (arAffixCountPerQuality); rule "vendors.cube_raises".
func _room_quality(thing: Dictionary) -> Dictionary:
	var lines := 0
	for e in thing.get("affixes", []):
		if String(e.get("kind", "")) in ["rolled", "forced", "tempered"]:
			lines += 1
	var q := int(thing.get("quality", 0))
	if lines < items._affix_count(int(thing.get("rolled_quality", q))):
		return {"quality": q}
	if q < items.QUALITY_RARE and Rules.flag("vendors.cube_raises", true):
		for next in range(q + 1, items.QUALITY_RARE + 1):
			if lines < items._affix_count(next):
				return {"quality": next}
	return {}


func _picker(kinds: int) -> Dictionary:
	return {"dwExcludedAffixTypes": ~kinds}


# The places of the thing's lines a selector names.
func _lines(thing: Dictionary, sel: Dictionary) -> Array:
	var let := ~int(sel.get("dwExcludedAffixTypes", 0))
	var out: Array = []
	var lines: Array = thing.get("affixes", [])
	for i in lines.size():
		var bit := 0
		match String(lines[i].get("kind", "")):
			"rolled", "forced": bit = ROLLED_LINES
			"tempered": bit = TEMPERED_LINES
			"aspect": bit = POWER_LINE
			"given": bit = GIVEN_LINES
		if (let & bit) != 0 and chosen(sel, items._record(int(lines[i].sno))):
			out.append(i)
	return out


## Whether a line's record is one the selector names.
func chosen(sel: Dictionary, a: Dictionary) -> bool:
	match int(sel.get("eAffixSelectorType", 0)):
		1: return int(a.get("eCategory", -1)) == int(sel.get("eAffixCategory", 0))
		2: return a.get("gbidAffixFamily") == sel.get("gbidAffixFamily")
		4: return (a.get("arAffixSkillTags", []) as Array).has(sel.get("gbidAffixSkillTag"))
		5: return (a.get("arAffixTags", []) as Array).has(sel.get("gbidAffixTag"))
	return true


# The records that may come on the thing: of the lines any thing may roll those the selector
# names, without what the thing has (`but`: a line that goes, whose place is free); where the
# selector leaves those out, the ones that carry its tag or family.
func _coming(thing: Dictionary, sel: Dictionary, but := -1) -> Array:
	var t: Dictionary = items._record(int(thing.get("type", 0)))
	var taken := {}
	var lines: Array = thing.get("affixes", [])
	for i in lines.size():
		taken[int(lines[i].sno)] = true                  # the line that goes does not come back either
		if i != but:
			taken[lines[i].get("key", "")] = true
			items._take_family(taken, items._record(int(lines[i].sno)))
	var power: int = items._power_of(thing)
	if (~int(sel.get("dwExcludedAffixTypes", 0)) & ROLLED_LINES) != 0:
		var q := int(_room_quality(thing).get("quality", thing.get("quality", 0))) if but < 0 else int(thing.get("quality", 0))
		var pool: Array
		if but < 0 and is_same(thing, _offer_to):
			if _offer_pool == null:                      # the same for every recipe of the list
				_offer_pool = items._fit_affixes(thing.get("record", {}), t, power, q, taken)
			pool = _offer_pool
		else:
			pool = items._fit_affixes(thing.get("record", {}), t, power, q, taken)
		return pool.filter(func(a): return chosen(sel, a))
	var out: Array = []
	var bits: int = items._class_bits(thing.get("record", {}), t)
	for a in _named_by(sel):
		if taken.has(int(a.sno)) or not ((a.get("arAllowedItemLabels", []) as Array).is_empty() or items._fits(a, t)) or not items._in_power(a, power):
			continue
		if (items._bits(a.get("fAllowedForPlayerClass", [])) & bits) != 0:
			out.append(a)
	return out


var _named := {}                   # a tag's or a family's gbid -> the records that carry it

func _named_by(sel: Dictionary) -> Array:
	var key = sel.get("gbidAffixTag") if int(sel.get("eAffixSelectorType", 0)) == 5 else (sel.get("gbidAffixFamily") if int(sel.get("eAffixSelectorType", 0)) == 2 else null)
	if key == null:
		return []
	if not _named.has(key):
		var out: Array = []
		items._read_pool()
		for sno in items._order:                         # the records GlobalAffixData names
			if String(storage.record_json(int(sno))).contains("\"%s\"" % key):
				var a: Dictionary = items._record(int(sno))
				if chosen(sel, a) and float(a.get("nWeight", 0)) > 0.0:
					out.append(a)
		_named[key] = out
	return _named[key]


# The legendary powers that fit the thing and the selector. While the cube's works are listed those
# of the thing are asked once (_cube_works).
var _offer: Array = []
var _offer_to = null
var _offer_pool = null             # and the lines that may come on it (_coming): 0.18 s of a list's 0.23 when asked per recipe
func _powers(thing: Dictionary, sel: Dictionary) -> Array:
	var all: Array = _offer if is_same(thing, _offer_to) else vendors.imprint_choices(thing)
	return all.filter(func(a): return chosen(sel, items._record(int(a.affix))))


func _may_draw(a: Dictionary, thing: Dictionary) -> bool:
	if int(a.get("dwWeight", 0)) <= 0:
		return false
	var cond: int = vendors._ref(a.get("snoCondition"))
	if cond > 0 and not items.item_condition(cond, thing):
		return false
	match int(a.get("eAction", 0)):
		0: return not _coming(thing, a.get("tTargetAffixSelector", {}), -1).is_empty()
		1: return not _lines(thing, a.get("tHostAffixSelector", {})).is_empty() and not _coming(thing, a.get("tTargetAffixSelector", {})).is_empty()
		2: return not _lines(thing, a.get("tHostAffixSelector", {})).is_empty()
		3: return not _extra_powers(thing, a.get("tTargetAffixSelector", {})).is_empty()
	return true


# A second power beside the thing's own (eAction 3).
func _extra_powers(thing: Dictionary, sel: Dictionary) -> Array:
	return _powers(thing, sel).filter(func(a): return not (thing.get("affixes", []) as Array).any(func(e): return int(e.sno) == int(a.affix)))


# ---- doing a work -----------------------------------------------------------------------------

## Does a work of works() and pays for it: {error} or {thing: the changed or the new thing,
## changed: whether it is the chosen one, left}. `seed`: the draw (OURS).
func do(work: Dictionary, inventory, thing: Dictionary, level: int, seed: int) -> Dictionary:
	var recipe: Dictionary = work.recipe
	var kind := String(work.kind)
	if is_fixed(thing):
		return {"error": "unfit"}
	var power := int(thing.get("power", 0))
	var why: String = vendors._affords(recipe, inventory, power, thing)
	if why != "":
		return {"error": why}
	if kind in ["make", "recycle"]:
		var gone = _spent(recipe, kind, thing, inventory)
		if gone == null:
			return {"error": "materials"}
		var made: Dictionary = items.roll(int(thing.sno), level, seed, int(thing.get("quality", -1))) if kind == "recycle" else made_by(recipe, level, seed, thing)
		if made.is_empty():
			return {"error": "undoable"}
		remove_taken(gone, inventory)
		vendors._pay(recipe, inventory, power, thing)
		return {"thing": made, "changed": false, "left": int(inventory.add(made, int(recipe.get("amount", 1))))}
	var spent = _spent(recipe, kind, thing, inventory)
	if spent == null:
		return {"error": "materials"}
	var did := false
	match kind:
		"temper": did = items.temper(thing, int(recipe.sno), seed)
		"temper_reset":
			items.temper_reset(thing)
			did = true
		"refine":
			did = can_refine(thing) and items.refine(thing, seed)
			if did:
				items._apply_bonuses(thing)
		"perfect", "recapstone": did = _give_capstone(thing, seed)
		"modify": did = modify(recipe, thing, seed)
	if not did:
		return {"error": "unfit"}
	remove_taken(spent, inventory)
	vendors._pay(recipe, inventory, power, thing)
	return {"thing": thing, "changed": true, "left": 0}


# One line gets the capstone (its own masterwork_rank 1: tMasterworkData.flCapstoneBonus,
# items._apply_bonuses); another than the one that has it.
func _give_capstone(thing: Dictionary, seed: int) -> bool:
	var had := _capstone(thing)
	var may := _lines(thing, _picker(ROLLED_LINES | TEMPERED_LINES)).filter(func(i): return i != had)
	if may.is_empty():
		return false
	if had >= 0:
		thing.affixes[had].erase("masterwork_rank")
	thing.affixes[may[_rng(thing, seed).randi_range(0, may.size() - 1)]]["masterwork_rank"] = 1
	items._apply_bonuses(thing)
	return true


func _rng(thing: Dictionary, seed: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(thing.get("seed", 0)), seed])
	return rng


## The cube's work on the thing, in place. False when there was nothing to do it to.
func modify(recipe: Dictionary, thing: Dictionary, seed: int) -> bool:
	if not can_modify(recipe, thing):
		return false
	var w: Dictionary = recipe.work
	var rng := _rng(thing, seed)
	var did := _alter(int(w.get("eItemModificationAction", 0)), w.get("tHostItemAffixSelector", {}), w.get("tTargetItemAffixSelector", {}),
		int(w.get("eAffixModificationScope", 0)) == 1, thing, rng)
	match int(w.get("eItemModificationAction", 0)):
		TRANSFIGURE:
			did = _transfigure(recipe, thing, rng)
		TO_LEGENDARY:
			var may := _powers(thing, w.get("tTargetItemAffixSelector", {}))
			did = items.imprint(thing, int(may[rng.randi_range(0, may.size() - 1)].affix), rng.randi())
		MODIFIER:
			thing["quality_modifier"] = int(w.eItemQualityModifier)
			_modifier_lines(thing, rng)
			did = true
	if did:
		items._apply_bonuses(thing)
	return did


# What a modifier brings with it: a line of each family of GlobalData.arIQMSpecifiers[modifier]
# .arAdditionalAffixes ("adding a random Horadric affix"); none of the family fits: nothing.
func _modifier_lines(thing: Dictionary, rng: RandomNumberGenerator) -> void:
	var rows: Array = items._content.get("arIQMSpecifiers", [])
	var at := int(thing.quality_modifier)
	if at >= rows.size():
		return
	for fam in rows[at].get("arAdditionalAffixes", []):
		var may := _coming(thing, {"eAffixSelectorType": 2, "gbidAffixFamily": fam, "dwExcludedAffixTypes": ROLLED_LINES})
		if not may.is_empty():
			thing.affixes.append(_line(_pick(may, rng), "given", thing, rng))


func _transfigure(recipe: Dictionary, thing: Dictionary, rng: RandomNumberGenerator) -> bool:
	var may: Array = (recipe.get("draws", []) as Array).filter(func(a): return _may_draw(a, thing))
	var total := 0
	for a in may:
		total += int(a.dwWeight)
	var at := rng.randi_range(0, total - 1)
	for a in may:
		at -= int(a.dwWeight)
		if at < 0:
			var target: Dictionary = a.get("tTargetAffixSelector", {})
			match int(a.get("eAction", 0)):
				0: _alter(ADD, {}, target, false, thing, rng)
				1: _alter(CHANGE, a.get("tHostAffixSelector", {}), target, false, thing, rng)
				2: _alter(GREATER, a.get("tHostAffixSelector", {}), target, false, thing, rng)
				3:
					var powers := _extra_powers(thing, target)
					thing.affixes.append(_line(items._record(int(powers[rng.randi_range(0, powers.size() - 1)].affix)), "given", thing, rng))
			break
	thing["transfigured"] = int(thing.get("transfigured", 0)) + 1
	if rng.randf() < float(recipe.get("fixes", 0.0)):
		thing["unmodifiable"] = true
	return true


# One of the plain works: on one line of those named, drawn, or on all.
func _alter(action: int, host: Dictionary, target: Dictionary, all: bool, thing: Dictionary, rng: RandomNumberGenerator) -> bool:
	var given := (~int(target.get("dwExcludedAffixTypes", 0)) & ROLLED_LINES) == 0
	if action == ADD:
		var may := _coming(thing, target)
		if may.is_empty():
			return false
		var room := _room_quality(thing)
		thing.affixes.append(_line(_pick(may, rng), "given" if given else "rolled", thing, rng))
		if not given and int(room.get("quality", thing.quality)) != int(thing.quality):
			_raise(thing, int(room.quality), rng)
		return true
	if not (action in [CHANGE, GREATER, REROLL, REMOVE]):
		return false
	var at := _lines(thing, host)
	if action == GREATER:
		at = at.filter(func(i): return not bool(thing.affixes[i].get("is_greater_affix", false)))
	if at.is_empty():
		return false
	if not all:
		at = [at[rng.randi_range(0, at.size() - 1)]]
	var did := false
	for i in at:
		var old: Dictionary = thing.affixes[i]
		match action:
			GREATER:
				old["is_greater_affix"] = true
				did = true
			REROLL:
				thing.affixes[i] = _like(old, _line(items._record(int(old.sno)), String(old.kind), thing, rng))
				did = true
			CHANGE:
				var may := _coming(thing, target, i)
				if may.is_empty():
					continue
				thing.affixes[i] = _like(old, _line(_pick(may, rng), "given" if given else "rolled", thing, rng))
				did = true
			REMOVE:
				thing.affixes.remove_at(i)
				did = true
	if int((thing.get("aspect", {}) as Dictionary).get("sno", 0)) > 0:
		for e in thing.affixes:                          # the power shown apart is its line
			if int(e.sno) == int(thing.aspect.sno):
				thing.aspect["text"] = e.text
				thing.aspect["markup"] = e.markup
	return did


# A new line in an old one's place: a greater one stays greater, the capstone stays (OURS).
func _like(old: Dictionary, fresh: Dictionary) -> Dictionary:
	for k in ["is_greater_affix", "masterwork_rank"]:
		if old.has(k):
			fresh[k] = old[k]
	return fresh


func _line(a: Dictionary, kind: String, thing: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	return items._seeded_entry(a, kind, items._power_of(thing), int(rng.randi() & 0x7fffffff))


# By AffixDefinition.nWeight, as items.gd draws.
func _pick(may: Array, rng: RandomNumberGenerator) -> Dictionary:
	var total := 0.0
	for a in may:
		total += maxf(0.0, float(a.get("nWeight", 0)))
	var at := rng.randf() * total
	for a in may:
		at -= maxf(0.0, float(a.get("nWeight", 0)))
		if at < 0.0:
			return a
	return may[-1]


# The thing of a higher quality for the line it got, named as one of that quality is.
func _raise(thing: Dictionary, q: int, rng: RandomNumberGenerator) -> void:
	thing["quality"] = q
	thing.erase("rolled_quality")
	thing["quality_name"] = items.quality_name(q, String(thing.get("type_form", "")))
	var rolled: Array = (thing.affixes as Array).filter(func(e): return String(e.kind) == "rolled")
	var parts: Dictionary = {"prefix": {"affix": int(rolled[0].sno)}} if q == items.QUALITY_MAGIC else items._rare_parts(thing.record, rolled, rng)
	var name: String = items._name_of_parts(String(items.item(int(thing.sno)).name), parts, String(thing.get("name_form", "")))
	if name != "":
		thing["name"] = name
		thing["name_parts"] = parts


# ---- what a making gives ----------------------------------------------------------------------

## The items one of which a recipe gives: the item its record names, or, where that one only
## stands for a draw, those it stands for (the draw itself, snoTreasureClass, is not in the
## client's files):
##   a rune without a rune's power (RuneCrafting_RandomRareRune): the runes of its eRuneRarity;
##   an item with snoRandomItemTreasureClass (Helm_Random_Mythic_UI): those of its type and eMagicType;
##     a type without slots (GearItem): of every worn type;
##   no item, or the picture of a quality (ICONS): things of the labels the recipe takes, of that
##     quality, else of the quality taken ("3 of the same into a random new one of that type");
##     a description of runes (bDefineRuneRarityRequirement): runes of that rarity, of the next one
##     where the recipe is a ..._Combine_Rune_... (HYPOTHESIS, from the name: 5 rare runes);
##   nothing named but what goes in, and that is a rune or a charm of a set: another rune of
##     its kind and rarity (3 of one rune), another charm of its set (ItemDefinition.snoSetItemBonus);
##   a charm's recipe names nothing at all: HYPOTHESIS, the item named at the end of the
##     recipe's own name (..._CraftCharm_Talisman_Charm_Unique_..., "_Ancestral" left off).
## [] when there is none.
func makes(recipe: Dictionary) -> Array:
	var sno := int(recipe.get("result", -1))
	if sno > 0 and not ICONS.has(sno):
		var it: Dictionary = items.item(sno)
		var r: Dictionary = it.get("record", {})
		if r.has("eRuneRarity") and r.get("snoRunePower") == null and _is_rune_type(int(it.type)):
			return _runes_of(int(r.eRuneRarity))
		if r.get("snoRandomItemTreasureClass") != null:
			return _pool(func(t): return (it.slots as Array).is_empty() or int(t) == int(it.type), int(r.get("eMagicType", 0)))
		return [sno]
	if int(recipe.get("type", -1)) != TYPE_MAKE:
		return []
	var name := String(storage.sno_info(int(recipe.sno)).get("name", ""))
	if name.contains("_CraftCharm_"):
		return _named_item(name.get_slice("_CraftCharm_", 1).trim_suffix("_Ancestral"))
	for ing in recipe.get("ingredients", []):
		if not ing.has("things"):
			continue
		var d: Dictionary = ing.things
		var labels: Array = d.get("arItemLabels", [])
		var asked: Dictionary = d.get("tRequirements", {})
		if int(asked.get("bDefineRuneRarityRequirement", 0)) != 0:
			return _runes_of(int(asked.get("eMinRuneRarity", 0)) + (1 if name.contains("_Combine_Rune_") else 0)).filter(
				func(x): return labels.all(func(l): return items._has(items.item(int(x)).labels, int(l))))
		var q := int(ICONS.get(sno, -1))
		if q < 0:
			q = int(items.IQL_QUALITY.get(int((d.get("tRequirements", {}) as Dictionary).get("eMinItemQualityLevel", 0)), 0))
		if labels.is_empty():
			return []
		var fits := func(t): return labels.all(func(l): return items._has(_labels(int(t)), int(l)))
		var out := _pool(fits, 2 if q == items.QUALITY_UNIQUE else 0)
		return out if not out.is_empty() else _listed(fits, q)
	return _others(recipe)


# Another thing of the kind that goes in (makes()): a rune's, a set charm's; [] for the rest.
func _others(recipe: Dictionary) -> Array:
	for ing in recipe.get("ingredients", []):
		var sno := int(ing.get("item", -1))
		var it: Dictionary = items.item(sno) if sno > 0 else {}
		if it.is_empty():
			continue
		var r: Dictionary = it.record
		if r.get("snoRunePower") != null and _is_rune_type(int(it.type)):
			return _runes_of(int(r.get("eRuneRarity", 0))).filter(func(x): return int(x) != sno and int(items.item(int(x)).type) == int(it.type))
		var of_set: int = vendors._ref(r.get("snoSetItemBonus"))
		if of_set > 0:
			return _set_things(of_set).filter(func(x): return int(x) != sno)
	return []


var _sets := {}                    # an item set's SNO -> its things
func _set_things(of_set: int) -> Array:
	if _sets.is_empty():
		items.index_step(-1)
		for e in items._index:
			if int(e[3]) == 3 and (int(e[2]) & int(items.UNIQUE_FLAGS_NOT_FOUND)) == 0:
				var s: int = vendors._ref(items.item(int(e[0])).get("record", {}).get("snoSetItemBonus"))
				if not _sets.has(s):
					_sets[s] = []
				_sets[s].append(int(e[0]))
	return _sets.get(of_set, [])


# Things no monster leaves (charms, seals): of the list of all items, those of the types `fits` takes
# that may be of the quality, have a price and are of no season.
func _listed(fits: Callable, q: int) -> Array:
	items.index_step(-1)
	var magic: int = {items.QUALITY_UNIQUE: 2, items.QUALITY_SET: 3, items.QUALITY_MYTHIC: 4}.get(q, 0)
	var out: Array = []
	for e in items._index:
		if int(e[3]) != magic or (int(e[2]) & int(items.UNIQUE_FLAGS_NOT_FOUND)) != 0 or int(e[8]) <= 0 or not fits.call(int(e[1])):
			continue
		var text: String = storage.record_json(int(e[0]))
		if text.contains("\"snoRandomItemTreasureClass\":null") and text.contains("\"arSeasons\":[]") \
				and (magic != 0 or (items.item(int(e[0])).get("qualities", []) as Array).has(items.QUALITY_RARE if q == items.QUALITY_LEGENDARY else q)):
			out.append(int(e[0]))
	return out


## One of makes(), made: the quality taken (3 to 1), or the picture's.
func made_by(recipe: Dictionary, level: int, seed: int, thing: Dictionary = {}) -> Dictionary:
	var may := makes(recipe)
	if may.is_empty():
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(recipe.sno), seed])
	var mine: Array = may.filter(_of_class)              # OURS: for the hero's class when any is
	may = mine if not mine.is_empty() else may
	var sno := int(may[rng.randi_range(0, may.size() - 1)])
	var q := int(ICONS.get(int(recipe.get("result", -1)), -1))
	if q < 0 and not thing.is_empty() and may.size() > 1:
		q = int(thing.get("quality", -1))
	var made: Dictionary = items.roll(sno, level, rng.randi(), q if q != items.QUALITY_LEGENDARY else items.QUALITY_RARE)
	# OURS: of the modifier the things taken had to have (three ancestral ones give an ancestral)
	if may.size() > 1 or int(recipe.get("result", -1)) <= 0:
		for ing in recipe.get("ingredients", []):
			var asked: Dictionary = (ing.get("things", {}) as Dictionary).get("tRequirements", {})
			if not made.is_empty() and int(asked.get("bDefineItemQualityModifierRequirement", 0)) != 0:
				made["quality_modifier"] = int(asked.get("eItemQualityModifierRequirement", 0))
	if made.is_empty() or q != items.QUALITY_LEGENDARY:
		return made
	# a legendary is a rare thing with a power, as items.drop() makes one
	var powers := _powers(made, {})
	if powers.is_empty() or not items.imprint(made, int(powers[rng.randi_range(0, powers.size() - 1)].affix), rng.randi()):
		return {}
	return made


func _of_class(sno) -> bool:
	var at: int = items.class_index(int(vendors.hero_class)) if int(vendors.hero_class) > 0 else -1
	if at < 0:
		return true
	var it: Dictionary = items.item(int(sno))
	return (items._class_bits(it.get("record", {}), items._record(int(it.get("type", 0)))) & (1 << at)) != 0


func _labels(type_sno: int) -> Array:
	return items._record(type_sno).get("arItemLabels", [])


func _is_rune_type(type_sno: int) -> bool:
	return Runes.PARTS.has(String(storage.sno_info(type_sno).get("name", "")))


func _runes_of(rarity: int) -> Array:
	var out: Array = []
	items.index_step(-1)
	for sno in Runes.all(items):
		if int(Runes.info(items, int(sno)).get("rarity", -1)) == rarity:
			out.append(int(sno))
	return out


# The items a monster may leave (items._read_drop_pool) of the types `fits` takes; magic 2 the
# unique ones; 4 the mythic ones, which that pool leaves out (they have a power of their own):
# of the list of all items, without those that stand for a draw and those not found in play.
func _pool(fits: Callable, magic: int) -> Array:
	var out: Array = []
	items.index_step(-1)
	if magic == 4:
		for e in items._index:
			if int(e[3]) != 4 or (int(e[2]) & int(items.UNIQUE_FLAGS_NOT_FOUND)) != 0 or int(e[8]) <= 0 or not fits.call(int(e[1])):
				continue
			if items._type_kind(items._record(int(e[1]))) == "" or not String(storage.record_json(int(e[0]))).contains("\"snoRandomItemTreasureClass\":null"):
				continue
			out.append(int(e[0]))
		return out
	var from: Dictionary = items._unique_pool if magic == 2 else items._drop_pool
	for kind in from:
		for t in from[kind]:
			if fits.call(t):
				for e in from[kind][t]:
					out.append(int(e[0]))
	return out


var _item_names = null             # the items' names -> their SNO
func _named_item(name: String) -> Array:
	if _item_names == null:
		_item_names = {}
		for e in storage.toc_entries(items.GROUP_ITEMS):
			_item_names[String(e.name)] = int(e.id)
	return [_item_names[name]] if _item_names.has(name) else []
