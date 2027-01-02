extends RefCounted
# W11: ground decals. A marker that names a material (group 57) with MarkerDecalData in its base is
# a decal: the material projected down the marker's local Z onto what lies in its box (wagon ruts
# and mud on roads, footprints, stains and torn ground on floors).
#
# From the files: the marker's place, turn and scale; the material's shader and textures: colour
# with the opacity in its alpha (slot 1) and normal X and Y (slot 3), or for the "colorPick" shader
# an opacity picture (slot 19) and a picture whose red and green pick between the material's values
# "color" and "color2" (slot 108). With the rule decals.rough how rough the mark is (slot 62) and how closed in (slot 81).
#
# Ours (not in the files, marked below): the box is BOX m a side per unit of scale (measured: of 174
# decals of Sanctuary_Eastern_Continent_N11_E02 the deepest lies 0.94 of its scale under the ground);
# the decals fall on the ground fields only; they fade out past FAR m; pictures over TEX_MAX are
# made smaller; how red and green mix the two colours.

const Rules = preload("res://viewer/rules.gd")
const LaidValues = preload("res://viewer/laid_values.gd")
const MATERIAL_GROUP := 57
static var BOX: float = Rules.num("decals.box", 2.0)            # ours (rule decals.box): metres a side per unit of the marker's scale
static var FAR: float = Rules.num("decals.far", 45.0)           # ours (rule decals.far): a decal starts to fade at this distance from the camera
static var FAR_FADE: float = Rules.num("decals.far_fade", 10.0)      # ours (rule decals.far_fade)
static var TEX_MAX: int = Rules.whole("decals.tex_max", 512)        # ours (rule decals.tex_max)
static var PX_PER_M: float = Rules.num("decals.px_per_m", 64.0)   # ours (rule decals.px_per_m; 0: as the files have them): _side
static var BLOCKS: bool = Rules.flag("memory.decal_blocks", true) and Rules.flag("memory.texture_blocks", true)   # ours: pictures kept in the game's own blocks (_blocks)
# Ours (rule decals.patches, off until the two are held side by side): a decal is drawn as a patch of the ground's own triangles
# (decal_patch.gdshader), not as the engine's Decal, whose pictures lie in one atlas made again for each new one: 0.7 s at 230.
static var PATCHES: bool = Rules.flag("decals.patches", false) and ClassDB.class_exists("SwGround") and ClassDB.class_has_method("SwGround", "patches")
const GROUND_LAYER := 2     # ours: the render layer the ground fields carry, the one decals fall on
const SLOT_COLOR := 1
const SLOT_NORMAL := 3
const SLOT_PICK_ALPHA := 19
const SLOT_PICK := 108
const SLOT_ROUGH := 62
const SLOT_CLOSED := 81
# Ours (rule decals.rough, off until its cost has been measured): a third picture for each mark, a quarter of the first one's points, in the same atlas.
static var ROUGH: bool = Rules.flag("decals.rough", false)


# Worker: the pictures of every decal material the layout's markers name and whose textures `made` does not hold, into `into` (material ->
# {"albedo": Image, "normal": Image or null}, or {} when it has none).
static func read(storage, layout: Dictionary, into: Dictionary, made := {}) -> void:
	var sides := _sides(layout)
	for m in layout.get("markers", []):
		if int(m.get("group", -1)) != MATERIAL_GROUP or has(layout, int(m.sno), into, made, sides[int(m.sno)]) or (into.get(int(m.sno), {}) as Dictionary).get("albedo") != null:
			continue
		# kept on the disk once worked out (a load's decal pictures took 6 to 9 s)
		var id := int(m.sno)
		var kept: Dictionary = Game.kept_var((("decalb3_%d_%d" if BLOCKS else "decal3_%d_%d") % [id, TEX_MAX]) + ("_r" if ROUGH else ""), func():
			var p := _pictures(storage, id)
			return {"orm": Game.img_pack(p.get("orm")), "albedo": Game.img_pack(p.get("albedo")), "normal": Game.img_pack(p.get("normal")), "bare": p.get("bare", false)})
		var pic := {}
		for k in ["albedo", "normal", "orm"]:
			var img: Image = Game.img_unpack(kept.get(k))
			if img != null:
				pic[k] = img
		if kept.get("bare", false):
			pic["bare"] = true
		pic["own"] = _own(storage, id)
		into[id] = pic


# What the material itself says of the values that are drawn of a decal (laid_values.gd of_decal), kept on the disk.
static func _own(storage, id: int) -> Dictionary:
	if not LaidValues.ON:
		return {}
	return Game.kept_var("decal_own_%d" % id, func():
		var m := LaidValues.IgcMat._material(storage, id)
		var all := LaidValues.IgcMat._values(m) if not m.is_empty() else {}
		var out := {}
		for k in ["color tint", "Alpha Multipler", "HSV_HueShift", "HSV_Saturation", "HSV_Value"]:
			if all.has(k):
				out[k] = all[k]
		return out)


# What a decal's picture is multiplied by (linear).
static func _tint(m: Dictionary, made: Array) -> Color:
	return LaidValues.of_decal(made[5], LaidValues.now(m.get("laid", {})), made[4]) if LaidValues.ON else Color.WHITE


const BLOCK_FORMATS := {"BC1": Image.FORMAT_DXT1, "BC2": Image.FORMAT_DXT3, "BC3": Image.FORMAT_DXT5, "BC5": Image.FORMAT_RGTC_RG, "BC7": Image.FORMAT_BPTC_RGBA}
const BLOCK_BYTES := {"BC1": 8, "BC2": 16, "BC3": 16, "BC5": 16, "BC7": 16}


# Texture `tex` as the file's own blocks with the file's own smaller levels: a quarter of the memory of the same
# picture unpacked (an eighth for BC1), nothing lost. Null when it cannot be: another format, BC1 with pixels cut out
# (the engine reads BC1 as opaque), a side that is not whole blocks, a level missing on the way.
# The files' levels end at 4 x 4 pixels (docs/05 X2) and the engine wants them down to 1 x 1: those after the last
# are blocks of the last again (ours; they are drawn only where the whole picture is a pixel or two).
static func _blocks(storage, tex: int) -> Image:
	if not storage.has_method("texture_blocks"):
		return null
	var first: Dictionary = storage.texture_blocks(tex, 0, false)
	while not first.is_empty() and maxi(int(first.width), int(first.height)) > TEX_MAX:
		var next: Dictionary = storage.texture_blocks(tex, int(first.level) + 1, false)
		first = next if not next.is_empty() and int(next.level) > int(first.level) else {}
	if first.is_empty() or not BLOCK_FORMATS.has(String(first.kind)) or int(first.width) % 4 != 0 or int(first.height) % 4 != 0:
		return null
	var size: int = BLOCK_BYTES[String(first.kind)]
	var data := PackedByteArray()
	var level := first
	var w := int(first.width)
	var h := int(first.height)
	var last := PackedByteArray()   # the level before, and its blocks a row and rows
	var lw := 0
	var lh := 0
	while true:
		var bw := maxi(1, (w + 3) / 4)
		var bh := maxi(1, (h + 3) / 4)
		var bytes := PackedByteArray()
		if not level.is_empty():
			if bool(level.cut_out) or int(level.width) != w or int(level.height) != h or (level.data as PackedByteArray).size() != bw * bh * size:
				return null
			bytes = level.data
		elif mini(w, h) >= 4:
			return null
		else:
			for y in bh:
				for x in bw:
					var at := (y * lh / bh * lw + x * lw / bw) * size
					bytes.append_array(last.slice(at, at + size))
		data.append_array(bytes)
		if w == 1 and h == 1:
			break
		last = bytes
		lw = bw
		lh = bh
		w = maxi(1, w >> 1)
		h = maxi(1, h >> 1)
		if not level.is_empty():
			var n := int(level.level) + 1
			level = storage.texture_blocks(tex, n, false)
			if not level.is_empty() and int(level.level) != n:
				level = {}
	return Image.create_from_data(int(first.width), int(first.height), true, BLOCK_FORMATS[String(first.kind)], data)


static func _image(storage, tex: int) -> Image:
	var d: Dictionary = storage.texture_image(tex, 0)
	if d.is_empty():
		return null
	var img := Image.create_from_data(int(d.width), int(d.height), false, Image.FORMAT_RGBA8, d.rgba)
	if img.get_width() > TEX_MAX or img.get_height() > TEX_MAX:
		var k := float(TEX_MAX) / maxf(img.get_width(), img.get_height())
		img.resize(maxi(1, int(img.get_width() * k)), maxi(1, int(img.get_height() * k)), Image.INTERPOLATE_BILINEAR)
	return img


# Whether a decal only shapes the ground and lends it no colour. HYPOTHESIS, by the shaders' names: normalRough(AO), normalBlend
# and normalRoughBlend_decal_pbr beside normalColorRough(AO)_decal_pbr; their picture in slot 1 is there for its alpha. Painted
# on, the pale sand of a rut (Generic_Decal_Hatred_Trails_Rut) and of footprints lay white on the ground.
static func _colourless(shader: String) -> bool:
	return shader.begins_with("normal") and not shader.contains("Color")


# Whether a decal material's shape lies in a picture of its own (slot 19) and not in its colour's alpha: its value "Use
# External Alpha Texture" is on, or its shader is of the kind named for it (normalColorRoughAlpha_decal_pbr). Drawn by the
# colour alone such a decal covers its whole box (Hatred_Prop_Corruption_Sliding_Sludge, Kehj_Decal_Sliding_Sand).
static func _own_shape(um: Dictionary, shader: String) -> bool:
	if shader.contains("RoughAlpha_"):
		return true
	for rv in um.get("ptRunTimeMaterialValues", []):
		for v in rv.get("arMaterialScalarValues", []):
			var tv: Dictionary = v.get("tValue", {})
			if tv.get("snoMaterialValue") is Dictionary and String(tv.snoMaterialValue.get("name", "")) == "Use External Alpha Texture":
				return float(tv.get("value", 0.0)) > 0.5
	return false


# The colour with the shape's red as its alpha.
static func _shaped(colour: Image, shape: Image) -> Image:
	if shape == null:
		return colour
	if shape.get_size() != colour.get_size():
		shape.resize(colour.get_width(), colour.get_height(), Image.INTERPOLATE_BILINEAR)
	var cb := colour.get_data()
	var sb := shape.get_data()
	for i in cb.size() / 4:
		cb[i * 4 + 3] = sb[i * 4]
	return Image.create_from_data(colour.get_width(), colour.get_height(), false, Image.FORMAT_RGBA8, cb)


static func _pictures(storage, material: int) -> Dictionary:
	var r = JSON.parse_string(storage.record_json(material))
	if not (r is Dictionary) or not (r.get("tUberMaterial") is Dictionary):
		return {}
	var um: Dictionary = r.tUberMaterial
	var shader := String(um.snoShaderMap.get("name", "")) if um.get("snoShaderMap") is Dictionary else ""
	if not shader.contains("decal"):
		return {}
	var tex := {}
	for t in um.get("ptMatTexList", []):
		if t.tMatTex.get("snoTex") is Dictionary:
			tex[int(t.eShaderTex)] = int(t.tMatTex.snoTex.sno)
	var out := {}
	if tex.has(SLOT_COLOR):
		var cut := int(tex.get(SLOT_PICK_ALPHA, 0)) if _own_shape(um, shader) else 0
		var c := _blocks(storage, int(tex[SLOT_COLOR])) if BLOCKS and cut == 0 else null
		if c == null:
			c = _image(storage, int(tex[SLOT_COLOR]))
		if c != null and cut != 0:
			c = _shaped(c, _image(storage, cut))
		if c != null:
			out["albedo"] = c
	elif tex.has(SLOT_PICK) and tex.has(SLOT_PICK_ALPHA):
		var pick := _image(storage, int(tex[SLOT_PICK]))
		var alpha := _image(storage, int(tex[SLOT_PICK_ALPHA]))
		if pick != null and alpha != null:
			if alpha.get_size() != pick.get_size():
				alpha.resize(pick.get_width(), pick.get_height(), Image.INTERPOLATE_BILINEAR)
			var cols := [Color.WHITE, Color.WHITE]
			for rv in um.get("ptRunTimeMaterialValues", []):
				for v in rv.get("arMaterialVectorValues", []):
					var tv: Dictionary = v.get("tValue", {})
					if not (tv.get("snoMaterialValue") is Dictionary):
						continue
					var at := ["color", "color2"].find(String(tv.snoMaterialValue.name))
					if at >= 0:
						cols[at] = Color(float(tv.value[0]), float(tv.value[1]), float(tv.value[2]))
			var pb := pick.get_data()
			var ab := alpha.get_data()
			# ours: red weighs "color", green "color2"; where neither speaks, "color"
			for i in pb.size() / 4:
				var wr := float(pb[i * 4]) + 1.0
				var wg := float(pb[i * 4 + 1])
				var c: Color = (cols[0] * wr + cols[1] * wg) / (wr + wg)
				c = c.linear_to_srgb()
				pb[i * 4] = int(clampf(c.r, 0, 1) * 255.0)
				pb[i * 4 + 1] = int(clampf(c.g, 0, 1) * 255.0)
				pb[i * 4 + 2] = int(clampf(c.b, 0, 1) * 255.0)
				pb[i * 4 + 3] = ab[i * 4]
			out["albedo"] = Image.create_from_data(pick.get_width(), pick.get_height(), false, Image.FORMAT_RGBA8, pb)
	if out.has("albedo") and tex.has(SLOT_NORMAL):
		var n := _blocks(storage, int(tex[SLOT_NORMAL])) if BLOCKS else null
		if n == null:
			n = _image(storage, int(tex[SLOT_NORMAL]))
		if n != null:
			# BC5: X and Y; the engine's decals make Z from them
			out["normal"] = n
			out["bare"] = _colourless(shader)
	if ROUGH and out.has("albedo") and tex.has(SLOT_ROUGH):
		out["orm"] = _orm(_image(storage, int(tex[SLOT_ROUGH])), _image(storage, int(tex[SLOT_CLOSED])) if tex.has(SLOT_CLOSED) else null)
	return out


# The engine's one picture of three: how open (red), how rough (green), metal (blue: none).
static func _orm(rough: Image, open: Image) -> Image:
	if rough == null:
		return null
	rough.resize(maxi(4, rough.get_width() / 2), maxi(4, rough.get_height() / 2), Image.INTERPOLATE_BILINEAR)
	if open != null:
		open.resize(rough.get_width(), rough.get_height(), Image.INTERPOLATE_BILINEAR)
	var r := rough.get_data()
	var o := open.get_data() if open != null else PackedByteArray()
	var out := PackedByteArray()
	out.resize(r.size() / 4 * 3)
	for i in r.size() / 4:
		out[i * 3] = o[i * 4] if open != null else 255
		out[i * 3 + 1] = r[i * 4]
	return Image.create_from_data(rough.get_width(), rough.get_height(), false, Image.FORMAT_RGB8, out)


# The side a material's pictures need: PX_PER_M for each metre of the largest box of the layout's markers that names it,
# up to a power of two. The camera of play (17.8 m, 35 degrees) shows a metre of the ground on 54 pixels of a picture 602
# high, on 96 of one of 1080; the files' 512 on a stain of 2.4 m (the middle one of a walk) are 213. All the pictures in use lie in one atlas, which the engine makes anew
# whenever one comes: half a second of a standing picture each time on that walk. Ours.
static func _side(layout: Dictionary, id: int) -> int:
	return _sides(layout).get(id, _side_for(0.0))


# The same of every material of the layout: material -> side. (Asked for one by one, each decal went through all the markers.)
static func _sides(layout: Dictionary) -> Dictionary:
	var out := {}
	for m in layout.get("markers", []):
		if int(m.get("group", -1)) == MATERIAL_GROUP:
			var sc: Vector3 = m.get("scale", Vector3.ONE)
			out[int(m.sno)] = maxf(out.get(int(m.sno), 0.0), maxf(absf(sc.x), absf(sc.y)) * BOX)
	for id in out:
		out[id] = _side_for(out[id])
	return out


static func _side_for(most: float) -> int:
	return TEX_MAX if PX_PER_M <= 0.0 else clampi(nearest_po2(ceili(most * PX_PER_M)), 32, TEX_MAX)


# Whether the material's textures are there, large enough for the layout's markers (`side`: _sides() of it, when known).
static func has(layout: Dictionary, id: int, pictures: Dictionary, made: Dictionary, side := -1) -> bool:
	if not pictures.has(id):
		return false
	if not (pictures[id] as Dictionary).has("albedo"):
		return true      # it has none
	return made.has(id) and int(made[id][2]) >= (side if side >= 0 else _side(layout, id))


# A picture whose longer side is `side` at most: one of its own smaller levels.
static func _smaller(img: Image, side: int) -> Image:
	return LaidValues.smaller(img, side)


# Worker: the textures of the layout's decal pictures into `made` (material -> [albedo, normal]),
# so that build only places nodes (making them on the main thread held a frame for 0.6 s). Of the
# pictures only the mark that they were read stays: the textures hold their own copy.
static func textures(layout: Dictionary, pictures: Dictionary, made: Dictionary) -> void:
	var sides := _sides(layout)
	for m in layout.get("markers", []):
		if int(m.get("group", -1)) != MATERIAL_GROUP:
			continue
		var id := int(m.sno)
		var pic: Dictionary = pictures.get(id, {})
		if pic.get("albedo") == null:
			continue
		_make(id, pictures, made, sides[id])


static func _make(id: int, pictures: Dictionary, made: Dictionary, side: int) -> void:
	var pic: Dictionary = pictures[id]
	made[id] = [_texture(_smaller(pic.albedo, side), made), _texture(_smaller(pic.get("normal"), side), made), side, bool(pic.get("bare", false)), LaidValues.mean_of(pic.albedo), pic.get("own", {}),
		_texture(_smaller(pic.get("orm"), maxi(side / 2, 16)), made)]
	pictures[id] = {"albedo": null}


# A picture's texture, one for all the materials whose picture is the same: of the 755 pictures of
# 459 decal materials 222 repeat another. The engine draws every decal texture in use into one atlas,
# whose sides are powers of two: 384 MB for a walk's decals, and two of them while it is made again.
static func _texture(img: Image, made: Dictionary) -> Texture2D:
	if img == null:
		return null
	if not made.has("shared"):
		made["shared"] = {}
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(img.get_data())
	var key := "%dx%d:%s" % [img.get_width(), img.get_height(), h.finish().hex_encode()]
	var ref: WeakRef = made.shared.get(key)
	var held: Texture2D = ref.get_ref() if ref != null else null
	if held != null:
		return held
	if not img.has_mipmaps():
		img.generate_mipmaps()
	held = ImageTexture.create_from_image(img)
	made.shared[key] = weakref(held)
	return held


# The textures and marks of the materials not in `used` (material -> true) are let go; how many.
static func let_go(used: Dictionary, pictures: Dictionary, made: Dictionary) -> int:
	var n := 0
	for id in pictures.keys():
		if not used.has(id):
			pictures.erase(id)
			made.erase(id)
			(made.get("looks", {}) as Dictionary).erase(id)
			n += 1
	return n


# A decal's place in its layout: the engine's decal lies on its local X and Z and falls down its Y: the marker's Z.
static func _place_of(m: Dictionary) -> Transform3D:
	return Transform3D(Basis(m.get("rotation", Quaternion.IDENTITY)) * Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0)), m.position)


static func _size_of(m: Dictionary) -> Vector3:
	var sc: Vector3 = m.get("scale", Vector3.ONE)
	return Vector3(absf(sc.x), absf(sc.z), absf(sc.y)) * BOX


# Worker, with PATCHES: the patches of the layout's decals into its "decal_patches", [[material, mesh, the field's number]], in the
# markers' order field by field. Before the fields' samples are let go.
static func lay(layout: Dictionary, storage = null) -> void:
	var marks: Array = (layout.get("markers", []) as Array).filter(func(m): return int(m.get("group", -1)) == MATERIAL_GROUP)
	var out := []
	var orders := _orders(marks, _pris(storage, marks))
	var fields: Array = layout.get("terrains", [])
	for k in fields.size() if not marks.is_empty() else 0:
		if fields[k].get("water", false):
			continue
		var got: Array = ClassDB.class_call_static("SwGround", "patches", fields[k], marks.map(func(m): return [_place_of(m), _size_of(m), _least_cosine(m)]))
		for i in got.size():
			if not (got[i] as Array).is_empty():
				var mesh := ArrayMesh.new()
				mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, got[i])
				out.append([int(marks[i].sno), mesh, k, orders[i], marks[i]])
	layout["decal_patches"] = out


# Which patch lies over which, for the marks of one layout: the higher the later drawn. By the material's nSortPri with the
# marker's nSortPriOffset added; HYPOTHESIS: the two are added, and the higher lies on top
# (roads, mud and gravel hold -1 in their materials, blood and dirt 0; cobbles and puddles are put at -50 by their markers). OURS: those of one priority lie in
# the order of their markers (the engine sorts by the distance, and two that overlap changed places as the camera went).
static func _orders(marks: Array, pris: Dictionary) -> PackedFloat32Array:
	var keys := {}
	var of := []
	for m in marks:
		of.append(int(pris.get(int(m.sno), 0)) + int(m.get("sort", 0)))
		keys[of.back()] = true
	var by := range(marks.size())
	by.sort_custom(func(a, b): return of[a] < of[b] if of[a] != of[b] else a < b)
	var out := PackedFloat32Array()
	out.resize(marks.size())
	for place in by.size():
		out[by[place]] = (of[by[place]] * SORT_KEYS + minf(place, SORT_KEYS - 1.0)) * SORT_STEP
	return out


# The least cosine between the ground's normal and the decal's own up at which it is drawn; -2: always. flAngleThreshold is in
# radians: of 12718 markers 12392 hold pi, the others 0.37 to 2.94, most often 0.785 (45 degrees). HYPOTHESIS: the angle is that
# between these two.
static func _least_cosine(m: Dictionary) -> float:
	var angle := float(m.get("angle", PI))
	return cos(angle) if angle > 0.0 and angle < PI - 0.001 else -2.0


# Ours: metres of a mesh's sorting_offset between two patches, more than the camera sees at once, and the patches of a layout
# between two priorities.
const SORT_STEP := 256.0
const SORT_KEYS := 4096.0


# Worker: the materials' nSortPri (tUberMaterial.mat), kept on the disk once read.
static func _pris(storage, marks: Array) -> Dictionary:
	var out := {}
	for m in marks if storage != null else []:
		var id := int(m.sno)
		if not out.has(id):
			out[id] = int(Game.kept_var("decal_pri_%d" % id, func():
				var r = JSON.parse_string(storage.record_json(id))
				var mat = r.tUberMaterial.get("mat") if r is Dictionary and r.get("tUberMaterial") is Dictionary else null
				return {"pri": int(mat.get("nSortPri", 0)) if mat is Dictionary else 0}).get("pri", 0))
	return out


static var _patch_shader: Shader = null
static func _patch_look(id: int, made: Dictionary) -> ShaderMaterial:
	if not made.has("looks"):
		made["looks"] = {}
	var held: Array = made.looks.get(id, [])      # [the look, of which pictures]
	if not held.is_empty() and is_same(held[1], made[id]):
		return held[0]
	if _patch_shader == null:
		_patch_shader = load("res://viewer/decal_patch.gdshader")
	var m := ShaderMaterial.new()
	m.shader = _patch_shader
	m.render_priority = -100      # (before all else that is seen through: water, dust)
	m.set_shader_parameter("albedo_tex", made[id][0])
	m.set_shader_parameter("normal_tex", made[id][1])
	m.set_shader_parameter("has_normal", 1.0 if made[id][1] != null else 0.0)
	m.set_shader_parameter("orm_tex", made[id][6])
	m.set_shader_parameter("has_orm", 1.0 if made[id][6] != null else 0.0)
	m.set_shader_parameter("far", FAR)
	m.set_shader_parameter("far_fade", FAR_FADE)
	made.looks[id] = [m, made[id]]
	return m


# Main thread: lay()'s patches under `holder`; `shown` is told each with its field's condition. How many.
static func build_patches(holder: Node3D, layout: Dictionary, pictures: Dictionary, made: Dictionary, shown: Callable) -> int:
	var n := 0
	for p in layout.decal_patches:
		var id: int = p[0]
		if not (pictures.get(id, {}) as Dictionary).has("albedo"):
			continue
		if not made.has(id):
			_make(id, pictures, made, _side(layout, id))
		var mi := MeshInstance3D.new()
		mi.mesh = p[1]
		mi.material_override = _patch_look(id, made)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = FAR + FAR_FADE + mi.mesh.get_aabb().size.length() * 0.5
		mi.set_meta("terrain", true)   # never hidden as an occluder (scenes.gd _cut_begin)
		mi.sorting_offset = p[3]
		var by := _tint(p[4], made[id])
		if not by.is_equal_approx(Color.WHITE):
			mi.set_instance_shader_parameter("laid", Vector4(by.r, by.g, by.b, by.a))
		holder.add_child(mi)
		shown.call(mi, int(layout.terrains[p[2]].get("condition", -1)))
		n += 1
	layout.erase("decal_patches")
	return n


# Main thread: the layout's decals under `holder` (the layout's place in the world). `pictures` is
# read()'s; `made` keeps a load's textures (material -> [albedo, normal]). Returns how many.
static func build(holder: Node3D, layout: Dictionary, pictures: Dictionary, made: Dictionary) -> int:
	var n := 0
	for m in layout.get("markers", []):
		if int(m.get("group", -1)) != MATERIAL_GROUP:
			continue
		var id := int(m.sno)
		var pic: Dictionary = pictures.get(id, {})
		if not pic.has("albedo"):
			continue
		if not made.has(id):
			_make(id, pictures, made, _side(layout, id))
		var d := Decal.new()
		d.transform = _place_of(m)
		d.size = _size_of(m)
		d.texture_albedo = made[id][0]
		if made[id][1] != null:
			d.texture_normal = made[id][1]
		if made[id][6] != null:
			d.texture_orm = made[id][6]
		if made[id][3]:
			d.albedo_mix = 0.0
		var by := _tint(m, made[id])
		if not by.is_equal_approx(Color.WHITE):
			d.modulate = by.linear_to_srgb()      # (the engine turns it back)
		d.cull_mask = 1 << (GROUND_LAYER - 1)
		d.distance_fade_enabled = true
		d.distance_fade_begin = FAR
		d.distance_fade_length = FAR_FADE
		d.upper_fade = 0.0001
		d.lower_fade = 0.0001
		holder.add_child(d)
		n += 1
	return n
