# The look an actor wears of its appearance (docs/07_appearances.md A7c, 09_world.md W2a). Reads records: for the worker.


## The look with the actor's variant in it (docs/07_appearances.md A7c): ActorDefinition.eVariantType is a place in each part's
## ptSOAs[].arVariantMaterials, the materials of its kind: the cold skeleton, the goatman of Hawezar. The look as it is where the
## appearance has none for it. Reads records: worker only.
static func worn_look(p_storage, actor: int, appearance: int, look: int, rec = null) -> int:
	if look < 0 or actor <= 0:
		return look
	var a = rec if rec is Dictionary else JSON.parse_string(p_storage.record_json(actor))
	var variant := int(a.get("eVariantType", 0)) if a is Dictionary else 0
	return p_storage.worn_look(appearance, look, variant) if variant > 0 else look


## The look an actor wears of its appearance: the place, among the appearance's looks
## (ptAppearanceLooks[].szLookName, hashes), of the actor's tDefaultLook.dwLookHash. The horses
## share one appearance and differ by it (Mount_OldNell_Horse: the tenth look of mnt_base00_horse).
## With its variant (worn_look). The first when the actor names none or the appearance has no such look. Reads records: worker only.
static func default_look(p_storage, actor: int, appearance: int) -> int:
	var a = JSON.parse_string(p_storage.record_json(actor)) if actor > 0 else null
	var dl = a.get("tDefaultLook") if a is Dictionary else null
	var want := (int(dl.get("dwLookHash", 0)) if dl is Dictionary else 0) & 0xFFFFFFFF
	if want == 0:
		return worn_look(p_storage, actor, appearance, 0, a)
	var app = JSON.parse_string(p_storage.record_json(appearance)) if appearance > 0 else null
	var looks = app.get("ptAppearanceLooks") if app is Dictionary else null
	if looks is Array:
		for i in looks.size():
			if looks[i] is Dictionary and (int(looks[i].get("szLookName", 0)) & 0xFFFFFFFF) == want:
				return worn_look(p_storage, actor, appearance, i, a)
	return worn_look(p_storage, actor, appearance, 0, a)
