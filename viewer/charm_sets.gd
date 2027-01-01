extends RefCounted
# The sets a charm of the talisman belongs to: SetItemBonusDefinition (group 109, 46 records, 45 of them with tiers).
#
#   ItemDefinition.snoSetItemBonus   the set of a thing; 213 charms have one, no piece of armour or weapon does
#   its string list, "Name"          the set's name
#   .ptTiers[] {nRequired, snoAffix} so many of them worn (2, 3, 5) give that affix, whose text is its list's "Desc"
# The words round them are the game's: UIToolTips SetPrefix "({s1}) Zestaw:".
# Shown with the thing (items.gd tooltip). The talisman's page, where charms are worn, is not built, so no tier works yet.

const TEXT_TOOLTIPS := 4280


## {"name", "tiers": [{"need", "affix", "markup"}]} of a thing's record; {} when it has no set.
static func of(items, record: Dictionary, power := 0) -> Dictionary:
	var id: int = items._ref(record.get("snoSetItemBonus"))
	var r: Dictionary = items._record(id) if id > 0 else {}
	if r.is_empty():
		return {}
	var out := {"sno": id, "name": String(items.storage.text(id, "Name")), "tiers": []}
	for t in r.get("ptTiers", []):
		var affix: int = items._ref(t.get("snoAffix"))
		var a: Dictionary = items._record(affix)
		if not a.is_empty():
			out.tiers.append({"need": int(t.get("nRequired", 0)), "affix": affix, "markup": String(items._affix_entry(a.merged({"sno": affix}), "set", power, null).markup)})
	return out


## The tooltip's lines, in the game's markup.
static func lines(items, thing: Dictionary) -> Array:
	var s := of(items, thing.get("record", {}), int(thing.get("power", 0)))
	if s.is_empty():
		return []
	var out := ["{c_important}%s{/c}" % s.name]
	var before := String(items._text(TEXT_TOOLTIPS, "SetPrefix"))
	for t in s.tiers:
		out.append("%s\n%s" % [before.replace("{s1}", str(t.need)), t.markup])
	return out
