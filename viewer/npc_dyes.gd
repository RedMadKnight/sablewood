extends RefCounted
const Rules = preload("res://viewer/rules.gd")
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
##   tColorSet.nHairColor   a place in the same globals' arHairColorList: Black, Brown, Brunette, Red, Gray, Blonde, three rgbaColors each. Worn
##       by the npc_hair materials whose "Hair Color Source" is 1 (HYPOTHESIS: 60 of the 66 that have it have no root or tip colour of their
##       own). HYPOTHESIS: the three are root, tip and mid, as in a hero's HairColorDefinition.
##   MarkerActorData.ptNPCActorData   how one placed person looks (W3v): fRandom 1: drawn; else sLookName, a tGeneratedLooks[].sName of his actor's, or
##       ptComponents of his own, with his own tColorSet. OURS: a drawn one goes by the place it stands at, so that it is the same each time.


static func _looks(actor) -> Array:
	var npc = actor.get("ptNPCData") if actor is Dictionary else null
	var looks = npc[0].get("tGeneratedLooks") if npc is Array and not (npc as Array).is_empty() and npc[0] is Dictionary else null
	return looks if looks is Array else []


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
static var _hairs := []
static func skin_of(st, actor, look: int) -> Array:
	return skin_at(st, _color(actor, look, "nSkinColor"))


static func _color(actor, look: int, field: String) -> int:
	var looks := _looks(actor)
	return int(looks[look].tColorSet.get(field, -1)) if look >= 0 and look < looks.size() and looks[look].get("tColorSet") is Dictionary else -1


static func _globals_read(st) -> void:
	if _shades != null:
		return
	var all := []
	for e in st.toc_entries(GLOBALS):
		if String(e.name) == "npc_customization":
			var r = JSON.parse_string(st.record_json(int(e.id)))
			all = shades(r)
			_hairs = hairs(r)
	_shades = all


static func skin_at(st, at: int) -> Array:
	_globals_read(st)
	return [at] + _shades[at] if at >= 0 and at < _shades.size() and _shades[at] != [0.0, 0.0, 0.0, 1.0] else []


## Worker: [place in the list, root, mid and tip as 9 bytes] of a hair colour; [] for none.
static func hair_at(st, at: int) -> Array:
	_globals_read(st)
	return [at, _hairs[at]] if at >= 0 and at < _hairs.size() and (_hairs[at] as PackedByteArray).size() == 9 else []


const GLOBALS := 21
static func shades(r) -> Array:
	var c = r.get("ptContent") if r is Dictionary else null
	var all = c[0].get("arSkinColorList") if c is Array and not (c as Array).is_empty() else null
	return all.map(func(s): return [float(s.flHue), float(s.flSaturation), float(s.flValue), float(s.flDarken)]) if all is Array else []


const HAIR_STOPS := [0, 2, 1]      # root, mid, tip among rgbaColors (actor.h)
static func hairs(r) -> Array:
	var c = r.get("ptContent") if r is Dictionary else null
	var all = c[0].get("arHairColorList") if c is Array and not (c as Array).is_empty() else null
	return all.map(func(h):
		var out := PackedByteArray()
		var three = h.get("rgbaColors")
		if three is Array and three.size() == 3:
			for s in HAIR_STOPS:
				for k in 3:
					out.append(int(three[s][k]))
		return out) if all is Array else []


## Which of `n` looks a drawn one has, by where it stands.
static func drawn(at: Vector3, n: int) -> int:
	return posmod(hash(Vector3i((at * 10.0).round())), n) if n > 1 else 0


## Worker: a townsperson's parts, [{appearance, type, name, dye, skin, hair}]. `own`: what his marker says (scene layout "instance_people"), {}: nothing.
static func dress(st, act: int, look := 0, own := {}, at := Vector3.ZERO) -> Array:
	var rec = JSON.parse_string(st.record_json(act))
	var looks := _looks(rec)
	var body: Dictionary
	var dyes: Array
	var skin := -2
	var hair := -2
	if not own.is_empty() and bool(own.get("random", false)):
		look = drawn(at, looks.size())
	elif not own.is_empty():
		for i in looks.size():
			if int(own.get("name", 0)) != 0 and int(looks[i].get("sName", 0)) == int(own.name):
				look = i
		if not (own.get("components", PackedInt64Array()) as PackedInt64Array).is_empty():
			body = st.npc(act, 0, own.components)
		dyes = Array(own.get("dyes", PackedInt32Array()))
		skin = int(own.get("skin", -1))
		hair = int(own.get("hair", -1))
	if body.is_empty():
		body = st.npc(act, look)
	if skin == -2:
		dyes = of_look(rec, look)
		skin = _color(rec, look, "nSkinColor")
		hair = _color(rec, look, "nHairColor")
	if not Rules.flag("world.npc_dyes", true):
		dyes = []
		skin = -1
		hair = -1
	var out := []
	for p in body.get("parts", []):
		out.append({"appearance": int(p.appearance), "type": int(p.type), "name": p.name, "dye": of_part(dyes, int(p.type)), "skin": skin_at(st, skin), "hair": hair_at(st, hair)})
	return out


static func key_of(p: Dictionary) -> String:
	return key(int(p.dye), p.skin, p.hair)


static func model_of(st, p: Dictionary, lod: int) -> PackedByteArray:
	return model(st, int(p.appearance), lod, int(p.dye), p.skin, p.hair)


## What tells one person's part from another's of the same appearance, for the key its model is kept by.
static func key(dye: int, skin: Array, hair := []) -> String:
	return ("_d%d" % dye if dye > 0 else "") + ("_s%d" % int(skin[0]) if not skin.is_empty() else "") + ("_h%d" % int(hair[0]) if not hair.is_empty() else "")


## Worker: a part's model, dyed and of his shade. The storage keeps one of each at a time, so they are taken off again.
static func model(st, appearance: int, lod: int, dye: int, skin := [], hair := []) -> PackedByteArray:
	if dye <= 0 and skin.is_empty() and hair.is_empty():
		return st.model_glb(appearance, lod, 0)
	st.set_dye(maxi(dye, 0))
	st.set_person_skin(PackedFloat32Array(skin.slice(1)))
	if st.has_method("set_person_hair"):
		st.set_person_hair(hair[1] if not hair.is_empty() else PackedByteArray())
	var glb: PackedByteArray = st.model_glb(appearance, lod, 0)
	st.set_dye(0)
	st.set_person_skin(PackedFloat32Array())
	if st.has_method("set_person_hair"):
		st.set_person_hair(PackedByteArray())
	return glb
