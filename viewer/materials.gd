extends RefCounted
# The crafting materials a hero has, by kinds: what the tab of materials beside the character's panel lists (ui_hero_numbers.gd).
#
# FROM THE RECORDS
#   Currencies (group 20, 1035269) tEntries[]: bIsCraftingMat, eCurrencyType, arItems[0].snoItem (its name, picture and tooltip),
#     gbidCategory -> the kind, by the hash of its name
#   CraftingMatCategories (group 20, 1035261) tEntries[].tHeader.szName: the kinds, in their order; their names: the texts of the same
#     name (1035256)
# HYPOTHESIS: a material whose row names no kind (the herbs, the fine leather and ore, the monsters' parts of older times) is not listed;
#   within a kind they stand as the table has them.
# HYPOTHESIS: a material is listed from the first of it on, also when he has spent them all: no field says which are shown.

const CURRENCIES := 1035269
const KINDS := 1035261
const TITLES := 1035256

static var _kinds := []      # [[name of the kind, [[item, currency]]]]


static func _entries(st, id: int) -> Array:
	var out := []
	var r = JSON.parse_string(st.record_json(id))
	for t in r.get("ptData", []) if r is Dictionary else []:
		out.append_array(t.get("tEntries", []))
	return out


static func _hash(name: String) -> int:
	var h := 0
	for b in name.to_lower().to_utf8_buffer():
		h = (h * 33 + b) & 0xFFFFFFFF
	return h


## Every material of a kind, by kinds: [[name, [[item, currency], ...]], ...].
static func kinds(st) -> Array:
	if _kinds.is_empty():
		var by := {}
		for e in _entries(st, CURRENCIES):
			var kind = e.get("gbidCategory")
			var of: Array = e.get("arItems", [])
			if int(e.get("bIsCraftingMat", 0)) == 0 or not kind is String or of.is_empty() or not of[0].get("snoItem") is Dictionary:
				continue
			(by.get_or_add(String(kind).hex_to_int(), []) as Array).append([int(of[0].snoItem.sno), int(e.get("eCurrencyType", -1))])
		for k in _entries(st, KINDS):
			var name := String(k.tHeader.szName)
			if by.has(_hash(name)):
				_kinds.append([name, by[_hash(name)]])
	return _kinds


## Whether he has or had any of it, and how many: -1 for never. (A picked up one is counted under its item, a given one under its currency:
## vendors.gd owned().)
static func count(purse: Dictionary, item: int, currency: int) -> int:
	if not purse.has(item) and not (currency > 0 and purse.has(currency)):
		return -1
	return int(purse.get(item, 0)) + (int(purse.get(currency, 0)) if currency > 0 else 0)


## What the tab lists: [{title, rows: [{item, name, count}]}].
static func groups(st, items, purse: Dictionary) -> Array:
	var out := []
	for k in kinds(st):
		var rows := []
		for m in k[1]:
			var n := count(purse, m[0], m[1])
			var it: Dictionary = items.item(m[0]) if n >= 0 else {}
			if not it.is_empty():
				rows.append({"item": m[0], "name": String(it.get("name", "")), "count": n})
		if not rows.is_empty():
			out.append({"title": String(st.text(TITLES, k[0])), "rows": rows})
	return out
