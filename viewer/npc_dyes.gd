extends RefCounted
## The colours a generated person's clothes are dyed in (docs/10_actors.md).
##
##   ActorDefinition.ptNPCData[0].tGeneratedLooks[look].tColorSet.arEquipmentDyes[4]   dyes (group 122: NPC_frac_A, NPC_scos_brownTown),
##       one for each type of component, in the order of arComponents: head, torso, legs, helm (npcF_frac_elenta: NPC_frac_C for
##       the head, NPC_frac_Elenta for body and legs, NPC_frac_ElentaHelm for the helm); null: as its textures are.
##   NPCComponentSetDefinition.arEquipmentDyes   the dyes such a look was drawn from, null first: the draw is done, so it is not asked.
##   tColorSet.nSkinColor   the shade of the skin, a place in GlobalNPCCustomizationData.arSkinColorList (group 21 "npc_customization"):
##       seven PersonaSkinColor {flHue, flSaturation, flValue, flDarken} from "-3 Darker" over "0 Default" (place 3) to "+3 Lighter". The
##       same four as of a hero's shade (hero_colors.gd), and put on the npc_*_skin materials the same way (HYPOTHESIS there as here).
##       arSkinColors and arHairColors of the set are what the look was drawn from.


static func of_look(actor, look: int) -> Array:
	var npc = actor.get("ptNPCData") if actor is Dictionary else null
	if not (npc is Array) or (npc as Array).is_empty() or not (npc[0] is Dictionary) or not (npc[0].get("tGeneratedLooks") is Array):
		return []
	var looks: Array = npc[0].tGeneratedLooks
	if look < 0 or look >= looks.size() or not (looks[look].get("tColorSet") is Dictionary) or not (looks[look].tColorSet.get("arEquipmentDyes") is Array):
		return []
	return looks[look].tColorSet.arEquipmentDyes.map(func(d): return int(d.sno) if d is Dictionary and d.get("sno") != null else -1)


static func of_part(dyes: Array, type: int) -> int:
	return int(dyes[type]) if type >= 0 and type < dyes.size() else -1


## Worker: [place in the list, hue, saturation, value, darken] of his skin; [] for the shade his textures have.
static var _shades = null
static func skin_of(st, actor, look: int) -> Array:
	var npc = actor.get("ptNPCData") if actor is Dictionary else null
	var looks = npc[0].get("tGeneratedLooks") if npc is Array and not (npc as Array).is_empty() and npc[0] is Dictionary else null
	if not (looks is Array) or look < 0 or look >= looks.size() or not (looks[look].get("tColorSet") is Dictionary):
		return []
	if _shades == null:
		_shades = []
		for e in st.toc_entries(GLOBALS):
			if String(e.name) == "npc_customization":
				var r = JSON.parse_string(st.record_json(int(e.id)))
				_shades = shades(r)
	var at := int(looks[look].tColorSet.get("nSkinColor", -1))
	return [at] + _shades[at] if at >= 0 and at < _shades.size() and _shades[at] != [0.0, 0.0, 0.0, 1.0] else []


const GLOBALS := 21
static func shades(r) -> Array:
	var c = r.get("ptContent") if r is Dictionary else null
	var all = c[0].get("arSkinColorList") if c is Array and not (c as Array).is_empty() else null
	return all.map(func(s): return [float(s.flHue), float(s.flSaturation), float(s.flValue), float(s.flDarken)]) if all is Array else []


## What tells one person's part from another's of the same appearance, for the key its model is kept by.
static func key(dye: int, skin: Array) -> String:
	return ("_d%d" % dye if dye > 0 else "") + ("_s%d" % int(skin[0]) if not skin.is_empty() else "")


## Worker: a part's model, dyed and of his shade. The storage keeps one of each at a time, so they are taken off again.
static func model(st, appearance: int, lod: int, dye: int, skin := []) -> PackedByteArray:
	if dye <= 0 and skin.is_empty():
		return st.model_glb(appearance, lod, 0)
	st.set_dye(maxi(dye, 0))
	st.set_person_skin(PackedFloat32Array(skin.slice(1)))
	var glb: PackedByteArray = st.model_glb(appearance, lod, 0)
	st.set_dye(0)
	st.set_person_skin(PackedFloat32Array())
	return glb
