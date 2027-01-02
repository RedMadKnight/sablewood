extends RefCounted
# The sections of the Codex of Power: the dialog CodexOfPower_V2 (1805285) has five, in this order, each Template_HalfScreen_CollapsibleContentList
# with its name from the list CodexOfPower (1197664). An aspect's is its affix's eCategory (AffixDefinition): 0 offensive, 1 defensive, 2 utility,
# 3 resource, 4 mobility. The numbers are told by what each may be put on (arAllowedItemLabels), the same in nearly all of a category: 0 weapons,
# gloves, amulets and rings; 1 helms, armour, legs, amulets and shields; 3 rings and amulets; 4 boots and amulets. Of 607 aspects 304 are
# offensive, 86 defensive, 125 utility, 61 resource, 31 mobility.
# A section's row of pictures (EquipmentTypeStack): what its aspects may be put on, by the labels' names in the list ItemLabels (1659064).
# HYPOTHESIS: the things that more than half of the section's aspects name (a few offensive ones name a shield).
const ORDER := [1, 0, 3, 2, 4]
const NAMES := {0: "Tab_Offensive", 1: "Tab_Defensive", 2: "Tab_Utility", 3: "Tab_Resource", 4: "Tab_Mobility"}
const LIST := 1197664
const LABELS := 1659064
const PICTURES := [["Shield", "Icon_Shield"], ["Helm", "Icon_Helm"], ["ChestArmor", "Icon_Chest"], ["Legs", "Icon_Pants"], ["Amulet", "Icon_Amulet"],
	["Weapon", "Icon_Weapon"], ["Gloves", "Icon_Gloves"], ["Ring", "Icon_Ring"], ["Boots", "Icon_Boots"]]

static var _labels := []


static func label_names(st) -> Array:
	if _labels.is_empty():
		var r = JSON.parse_string(st.record_json(LABELS))
		_labels = (r.get("arStrings", []) as Array).map(func(x): return String(x.szLabel)) if r is Dictionary else []
	return _labels


## [{category, title, pictures: [names of the dialog's controls], aspects}], those that have any. `affix_of`: Callable(affix) -> its record.
static func of(st, aspects: Array, affix_of: Callable) -> Array:
	var by := {}
	var on := {}
	for a in aspects:
		var r: Dictionary = affix_of.call(int(a.affix))
		var c := int(r.get("eCategory", 0))
		if not (c in ORDER):
			c = 0
		if not by.has(c):
			by[c] = []
			on[c] = {}
		by[c].append(a)
		for l in (r.get("arAllowedItemLabels") if r.get("arAllowedItemLabels") is Array else []):
			on[c][int(l)] = int(on[c].get(int(l), 0)) + 1
	var names := label_names(st)
	var out := []
	for c in ORDER:
		if by.has(c):
			var has: Array = on[c].keys().filter(func(l): return l >= 0 and l < names.size() and on[c][l] * 2 > by[c].size()).map(func(l): return names[l])
			out.append({"category": c, "title": String(st.text(LIST, NAMES[c])), "aspects": by[c], "pictures": PICTURES.filter(func(p): return p[0] in has).map(func(p): return p[1])})
	return out
