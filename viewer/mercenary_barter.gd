# What the mercenaries' trader offers (a shop of eVendorType 13, paid in the currency 60: the pale marks).
#   Barter.goods(vendors, actor, level, class_sno, rng, upgrades) -> Array of instances      (vendors.gd stock(); reads records: the worker's)
#   Barter.upgrades(mercenaries) -> Array                                                 what the ranks of the rapport reached add to the offer
#
# From the records:
#   the goods        the items priced in the shop's own currency (ItemDefinition.eCurrencyType = VendorDefinition.eCurrency) that the class may use
#                    (fUsableByClass) at the level (nExplicitRequiredLevel); nBaseCostCurrency is the price, VendorDefinition.flPriceMarkup its factor
#   rare, legendary  eMagicType 0 and 1 of the Merc_Bartering_* things (one record of each for every kind of gear)
#   the caches       the two Mercenary_Bartering_Default_* and, for an upgrade of a class, his Mercenary_BarteringCache_<class>_*. HYPOTHESIS from their
#                    levels: only those that ask for the level the barter opens at (15, the condition Level15Plus of its ActorService) are sold now: two
#                    of each class, as many as he has upgrades. The others ask for level 1 and are priced ten times lower
#   the upgrades     ReputationDefinition.arReputationLevelList[].arRewards of eRewardType 6 (the ranks 5 and 8): snoUIItem Merc_Rapport_<class>_BarteringUpgrade_01/_02. Their
#                    texts: "an additional legendary item will be offered, with a chance of it being a cache of ..."; the greatest number of the text is
#                    the hero's level from which the chance holds (60 for the materials of masterworking and the keys of the lairs)
# HYPOTHESIS: which of a class's two caches an upgrade means, by the names: the one of aspects is the first's, the other the second's.
# OURS (the game's server draws the offer): how many things there are and the chances, the rules mercenaries.barter_*; which power a legendary thing has.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const TYPE := 13                                  # NPCServiceData.eVendorType of the trader
const NOT_MADE := 0x4                             # ItemDefinition.dwFlags. HYPOTHESIS: on the priced things without a text or a picture of their own
const WORN := ["weapon", "offhand", "armor", "jewelry"]
const PLAIN_CACHE := "Mercenary_Bartering_Default_"
const CLASS_CACHE := "Mercenary_BarteringCache_%s_"
const UPGRADE := "^Merc_Rapport_(.+)_BarteringUpgrade_(\\d+)$"
const REWARD_UPGRADE := 6


## Those of read() whose rank of the rapport is reached.
static func upgrades(mercenaries) -> Array:
	var out := []
	if mercenaries == null or mercenaries.book.is_empty():
		return out
	for i in mercenaries.book.classes.size():
		for u in (mercenaries.book.classes[i] as Dictionary).get("upgrades", []):
			if int(u.rank) <= int(mercenaries.level(i)):
				out.append(u)
	return out


## The upgrades of a class's Reputation record: [{rank, class: its name in the records, step: 1 or 2, level: the hero's least level for the cache,
## name, tracked}]. The reader's (mercenary_records.gd).
static func read(storage, record: Dictionary) -> Array:
	var out := []
	var is_it := RegEx.create_from_string(UPGRADE)
	var marks := RegEx.create_from_string("\\{[^}]*\\}")
	var number := RegEx.create_from_string("\\d+")
	var levels: Array = record.get("arReputationLevelList", [])
	for l in levels.size():
		for reward in levels[l].get("arRewards", []):
			var item := ref(reward.get("snoUIItem"))
			if int(reward.get("eRewardType", -1)) != REWARD_UPGRADE or item <= 0:
				continue
			var m := is_it.search(String(storage.sno_info(item).get("name", "")))
			if m == null:
				continue
			var words: Dictionary = storage.texts(item)
			var least := 1
			for n in number.search_all(marks.sub(String(words.get("Description", "")), "", true)):
				least = maxi(least, int(n.get_string()))
			out.append({"rank": l + 1, "class": m.get_string(1), "step": int(m.get_string(2)), "level": least, "name": String(words.get("Name", "")), "tracked": ref(reward.get("snoTrackedReward"))})
	return out


static func ref(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else int(v) if v != null else -1


static func goods(v, actor: int, level: int, class_sno: int, rng: RandomNumberGenerator, got: Array) -> Array:
	v._read_pools()
	var money: int = v.currency(actor)
	var at: int = v.items.class_index(class_sno) if class_sno > 0 else -1
	var gear := [{}, {}]                          # eMagicType 0 and 1: type -> its items
	var plain := []
	var named := {}                               # "<class>" -> his caches, those of aspects first
	for type in v._type_items:
		for sno in v._type_items[type]:
			var f: Array = v._item_facts.get(int(sno), [])
			if f.size() < 7 or int(f[4]) != money or int(f[3]) <= 0 or (int(f[0]) & NOT_MADE) != 0 or int(f[5]) > level or (at >= 0 and (int(f[2]) & (1 << at)) == 0):
				continue
			var n := String(v.storage.sno_info(int(sno)).get("name", ""))
			if n.begins_with(PLAIN_CACHE):
				plain.append(int(sno))
			elif n.begins_with("Mercenary_BarteringCache_") and int(f[5]) > 1:
				var who := n.get_slice("_", 2)
				(named.get_or_add(who, []) as Array).append([0 if n.contains("_Aspect_") else 1, int(sno)])
			elif int(f[1]) in [0, 1] and String(v.items.item(int(sno)).get("kind", "")) in WORN:
				(gear[int(f[1])].get_or_add(int(type), []) as Array).append(int(sno))
	plain.sort()
	var out := []
	for i in Rules.whole("mercenaries.barter_rare", 5):
		out.append(_gear(v, gear[0], 2, level, rng, out))
	for i in Rules.whole("mercenaries.barter_legendary", 2):
		out.append(_gear(v, gear[1], 3, level, rng, out))
	for c in plain:
		if rng.randf() < Rules.num("mercenaries.barter_plain_cache", 0.5):
			out.append(v.items.roll(c, level, _seed(rng)))
	for u in got:                                 # the last, so that a rank reached later changes nothing of the rest
		var his: Array = named.get(String(u["class"]), [])
		his.sort()
		var step := int(u.step) - 1
		if step < his.size() and level >= int(u.level) and rng.randf() < Rules.num("mercenaries.barter_upgrade_cache", 0.4):
			out.append(v.items.roll(int(his[step][1]), level, _seed(rng), 3))
		else:
			out.append(_gear(v, gear[1], 3, level, rng, out))
	out = out.filter(func(g): return not g.is_empty())
	for g in out:
		g["vendor"] = actor
		g["price"] = v.price_buy(g, actor)
		g["price_currency"] = money
	return out


static func _seed(rng: RandomNumberGenerator) -> int:
	return int(rng.randi() & 0x7fffffff)


# One thing of a type drawn evenly, another than those offered already while there is one.
static func _gear(v, of: Dictionary, quality: int, level: int, rng: RandomNumberGenerator, offered: Array) -> Dictionary:
	if of.is_empty():
		return {}
	var types := of.keys()
	types.sort()
	var sno := -1
	for tries in types.size() * 2:
		var its: Array = of[types[rng.randi_range(0, types.size() - 1)]]
		sno = int(its[rng.randi_range(0, its.size() - 1)])
		if not offered.any(func(o): return int(o.get("sno", 0)) == sno):
			break
	var thing: Dictionary = v.items.roll(sno, level, _seed(rng), quality)
	if quality >= 3:
		empower(v.items, thing, rng)
	return thing


## Gives a legendary thing a power that fits it, as items.gd drop() does; `category`: AffixDefinition.eCategory of the power (-1: any).
static func empower(items, thing: Dictionary, rng: RandomNumberGenerator, category := -1) -> bool:
	if thing.is_empty():
		return false
	var fit := []
	for a in items.aspects():
		if (category < 0 or int((items._aspect_affixes.get(int(a.affix), {}) as Dictionary).get("eCategory", -1)) == category) and items.aspect_fits(int(a.affix), thing):
			fit.append(int(a.affix))
	return not fit.is_empty() and items.imprint(thing, int(fit[rng.randi_range(0, fit.size() - 1)]), rng.randi())
