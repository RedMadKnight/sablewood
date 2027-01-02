extends RefCounted
# Gold and the other currencies as they lie on the ground: ground_loot.gd puts them down and takes them up.
#
# FROM THE RECORDS
#   Currencies (group 20, 1035269) tEntries[]
#     eCurrencyType, bIsAutoPickup      taken by walking near (all but the rarest: prisms, mythic shards, stones of the followers)
#     arItems[] {snoItem, uMinAmount}   what lies there by the amount: gold has four heaps, from 0, 300, 200 and 4000
#   the heap's item (group 73).snoActor, and of that actor (g_gold_25_count and its like):
#     tDefaultLook                      the coins as they scatter, a motion of the material's of about 2 s
#     ptMsgTriggeredEvents 1000         as it is made: TriggerEventChangeLook after 2 s to the coins that lie still, the glow, the cut grass
#     ptMsgTriggeredEvents 18           as it is taken: the effect g_gold_pickupPile
#     ptItemData[0]                     snoLootSpecialFlippyActor what flies before it lies, snoLootFlippyParticle what trails it,
#                                       snoFlippyLandingSound, snoPickupOverrideSound (item_sound.gd plays both)
#   GlobalFlippyData.tCurrencyConfiguration   as an item's: no beams and no landing sounds; snoPickupEffects[GOLD] g_gold_pickup
#   the attributes Gold_PickUp_Radius (0 without things that add to it) and No_AutoPickup
# HYPOTHESIS: of a currency's items the one with the greatest uMinAmount the amount reaches (gold's are not in order);
# the fifth place of the globals' lists is gold's (g_gold_pickup, g_Flippy stand there), other currencies take the first.
# OURS: how near is near (loot.currency_reach): the files hold only what things add to it.

const TABLE := 1035269
const GOLD_TYPE := 446846      # the item type "Gold" (group 98)
const GOLD := 4                # its place in the globals' lists
const MSG_MADE := 1000
const MSG_TAKEN := 18


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else int(v) if v is float or v is int else -1


static func _record(st, id: int) -> Dictionary:
	var r = JSON.parse_string(st.record_json(id)) if id > 0 else null
	return r if r is Dictionary else {}


## Worker: currency -> {auto, heaps: [[least amount, item]]}.
static func read(st) -> Dictionary:
	var out := {}
	for t in _record(st, TABLE).get("ptData", []):
		for row in t.get("tEntries", []):
			var heaps := []
			for i in row.get("arItems", []):
				if _sno(i.get("snoItem")) > 0:
					heaps.append([int(i.get("uMinAmount", 0)), _sno(i.snoItem)])
			if int(row.get("eCurrencyType", -1)) >= 0 and not heaps.is_empty():
				out[int(row.eCurrencyType)] = {"auto": int(row.get("bIsAutoPickup", 0)) != 0, "heaps": heaps}
	return out


## The item that lies there for `amount` of a currency, -1 when nothing does.
static func heap(all: Dictionary, currency: int, amount: int) -> int:
	var best := []
	for h in all.get(currency, {}).get("heaps", []):
		if amount >= int(h[0]) and (best.is_empty() or int(h[0]) > int(best[0])):
			best = h
	return int(best[1]) if not best.is_empty() else -1


## Worker: what an item's actor says of it as it falls, lies and is taken.
static func of_item(st, item: int) -> Dictionary:
	var it := _record(st, item)
	var actor := _sno(it.get("snoActor"))
	var rec := _record(st, actor)
	var data: Dictionary = rec.ptItemData[0] if rec.get("ptItemData") is Array and not (rec.ptItemData as Array).is_empty() else {}
	var out := {"actor": actor, "place": GOLD if _sno(it.get("snoItemType")) == GOLD_TYPE else 0, "flying": _sno(data.get("snoLootSpecialFlippyActor")),
		"trail": _sno(data.get("snoLootFlippyParticle")), "still": 0, "still_after": 0.0, "taken": [],
		"hover": _sno(data.get("snoFlippyMouseoverSound")), "flies": _sno(data.get("snoFlippySoundOverride")), "rises": float(data.get("flLootFlippyLandingHeight", 0.0))}
	for m in rec.get("ptMsgTriggeredEvents", []):
		var key := int(m.get("dwMsgKey", -1)) if m is Dictionary else -1
		for ev in m.get("ptTriggerEvent", []) if key in [MSG_MADE, MSG_TAKEN] else []:
			match String(ev.get("__type", "")):
				"TriggerEventChangeLook" when key == MSG_MADE:
					out.still = int(ev.tLookLink.get("dwLookHash", 0)) if ev.get("tLookLink") is Dictionary else 0
					out.still_after = float(ev.get("tConditions", {}).get("tDelay", 0.0))
				"TriggerEventAddEffectGroup" when key == MSG_TAKEN:
					out.taken.append(_sno(ev.get("snoEffectGroup")))
	return out
