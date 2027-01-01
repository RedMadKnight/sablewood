extends RefCounted
# The small glowing marks on what the player has not looked at yet: PipDefinition (group 181, 14 records), named by a UIPipStyle's
# snoPip in a dialog.
#
# arPipEvaluationCriteria: the mark is lit when one of them holds.
#   eOption      1 a title not seen (Pip_Unseen_Title_*), 2 an emblem not seen (Pip_Unseen_Emblem_Any), 3 a look of the wardrobe's
#                arSlots not seen, 4 a new product of the shop, 5 a letter, 0 the campaign's own state, 6 none (a record of a test)
#   bIsSpecific  1: of the one entry the mark stands on; 0: of any
# Here 1 and 2 are asked. The shop, its letters and the campaign's sale have no use offline; the wardrobe is not in play yet, so no look is
# new. NOT READ: eModifier (1 everywhere but at the wardrobe's button), bCheckUnlocked and bCheckStoreBought (1 in all).
# OURS: when a thing counts as seen: once the pointer was on its entry, or it was chosen. What an old save owns counts as seen.

const TITLE := 1
const EMBLEM := 2
const KINDS := {TITLE: "title", EMBLEM: "emblem"}


## [{option, specific}] of a record; [] when there is none.
static func read(st, pip: int) -> Array:
	var r = JSON.parse_string(st.record_json(pip)) if pip > 0 else null
	return ((r.get("arPipEvaluationCriteria", []) as Array) if r is Dictionary else []).map(func(c): return {"option": int(c.get("eOption", -1)), "specific": int(c.get("bIsSpecific", 0)) != 0})


## Whether the mark is lit; `book` is collections.gd, `id` the title or emblem of the entry it stands on (-1: on none).
static func lit(criteria: Array, book, id := -1) -> bool:
	for c in criteria:
		var kind: String = KINDS.get(c.option, "")
		if kind != "" and (book.is_new(kind, id) if c.specific else not book.fresh(kind).is_empty()):
			return true
	return false


## The marks of a built dialog: [[control, criteria]], of those whose control has a pip (ui_dialog.gd keeps the style with it).
static func of_dialog(st, root: Node) -> Array:
	var out := []
	for n in root.find_children("*", "Control", true, false):
		if n.has_meta("ui_style"):
			var pip := int((n.get_meta("ui_style") as Dictionary).get("snos", {}).get("snoPip", -1))
			if pip > 0:
				out.append([n, read(st, pip)])
	return out


static func show(marks: Array, book) -> void:
	for m in marks:
		if is_instance_valid(m[0]):
			m[0].visible = lit(m[1], book)


## The marks a dialog's record has under the control (or template) `under`, unbuilt: {criteria, image, size, least, speed}; {} without.
static func in_record(st, dialog: Dictionary, under: String) -> Dictionary:
	var at = _named(dialog, under)
	var ctl = _with_pip(at) if at != null else null
	if ctl == null:
		return {}
	var s: Dictionary = ctl.style
	var num: Dictionary = s.get("num", {})
	var image := 0
	for k in s.get("images", {}):
		if int(s.images[k]) > 0:
			image = int(s.images[k])
			break
	return {"criteria": read(st, int(s.snos.snoPip)), "image": image, "size": Vector2(float(num.get("nWidth", 0)), float(num.get("nHeight", 0))),
		"least": float(num.get("flBlinkerMinAlpha", 1.0)) if int(num.get("bBlinkForever", 0)) != 0 else 1.0, "speed": float(num.get("flBlinkerAlphaSpeed", 0.0))}


static func _named(v, name: String):
	for x in (v.values() if v is Dictionary else v if v is Array else []):
		if x is Dictionary and String(x.get("name", "")) == name and x.get("style") is Dictionary:
			return x
		var got = _named(x, name) if x is Dictionary or x is Array else null
		if got != null:
			return got
	return null


static func _with_pip(v):
	if v is Dictionary and v.get("style") is Dictionary and int((v.style.get("snos", {}) as Dictionary).get("snoPip", -1)) > 0:
		return v
	for x in (v.values() if v is Dictionary else v if v is Array else []):
		var got = _with_pip(x) if x is Dictionary or x is Array else null
		if got != null:
			return got
	return null
