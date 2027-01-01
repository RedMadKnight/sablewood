extends RefCounted
# The game's loading pictures: every zone (ZoneDefinition, group 158) names its own
# (tZoneSpecificStaticLoadingImages.arExteriorImages): its region's and some of the seasons'
# (Fractured Peaks: five and five). Ours: the picture is drawn from all the zones' together, each
# picture once, never the last one again (rule loading.never_twice): with one zone's list every
# second screen was a season's.

const Rules = preload("res://viewer/rules.gd")
const ZONES := 158   # the group of the ZoneDefinitions
static var _pics := PackedInt32Array()   # image SNOs, read once
static var _last := -1


static func all(p_storage) -> PackedInt32Array:
	if _pics.is_empty():
		for z in p_storage.toc_entries(ZONES):
			var id := int(z.get("id", z.get("sno", -1))) if z is Dictionary else int(z)
			var j: String = p_storage.record_json(id)
			var r = JSON.parse_string(j) if j != "" else null
			var im = r.get("tZoneSpecificStaticLoadingImages") if r is Dictionary else null
			if not (im is Dictionary) or not (im.get("arExteriorImages") is Array):
				continue
			for x in im.arExteriorImages:
				var s := int(x.get("sno", -1)) if x is Dictionary else -1
				if s > 0 and not _pics.has(s):
					_pics.append(s)
		print("loading pictures: %d in the game's zones" % _pics.size())
	return _pics


# One at random, -1 when none is read. `own`: those of the place he goes to, in place of the zones' (game_kind.gd places).
static func pick(p_storage, own := []) -> int:
	var pics := all(p_storage) if own.is_empty() else PackedInt32Array(own)
	if pics.is_empty():
		return -1
	var at := randi() % pics.size()
	if pics[at] == _last and pics.size() > 1 and Rules.flag("loading.never_twice", true):
		at = (at + 1 + randi() % (pics.size() - 1)) % pics.size()
	_last = pics[at]
	return _last
