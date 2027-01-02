# The material of a swipe, the mesh that a blow leaves behind it: the shaders vfx_actor_weaponTrail..., 949 materials (docs/14
# "Swipes"). Drawn by vfx_swipe.gdshader.
# From the records:
#   MaterialDefinition.tUberMaterial.snoShaderMap -> ShaderMapDefinition.hOptionalShaderMapFields -> ShaderDefinition.ptPasses, the
#     one of eRenderLayer 1: ptPerms[].tPrograms[].ptResourceSlot, the slots it looks at (a material keeps others, of shaders it had
#     before), and tDefaultTextures, what stands in a slot the material leaves empty;
#   ptMatTexList[] {eShaderTex, tMatTex.ptTexAnim[0]}: flUScale, flVScale; TexAnimTranslation: unk_803e8a7 and unk_42b1708, the u and
#     v speed [least, more], aRotationInitial, dwAnimFlags 1 and 2 (HYPOTHESIS: it begins anywhere along u, v); TexAnimTranslationCurve:
#     pathU, pathV, the offset over the material's time;
#   ptRunTimeMaterialValues: a value with nPathValGraphIndex goes by that curve (arMaterialScalarGraphs, arMaterialVectorGraphs), which
#     stands in the value's place;
#   flDuration, dwFlags. HYPOTHESIS: 0x10, its time is the life of the particle it is on (162 of the 180 without a duration but for the
#     looping have it, 2 without either flag have none); 0x800, it begins again (half of the curves without 0x10 end where they began).
# Not read: unk_e5b0c7f (a turning, 0 in all), pictures of frames ("TexAnimFrameByFrame", 10), the scalars of a curve (arInterpScalar), slot 47's bumps, slot 201, "emissive multiplier" and the light of the
#   scene on those that are not "_unlit" (all are drawn as they are), the motion blur (pass of layer 23), the moved vertices ("vertexAnim").
extends RefCounted

const IgcMat = preload("res://viewer/igc_materials.gd")
const Curves = preload("res://viewer/effect_curves.gd")
const Rules = preload("res://viewer/rules.gd")
const SwipeShader = preload("res://viewer/vfx_swipe.gdshader")
const NAMES := ["shape", "runs", "over", "noise", "dissolve", "bend_a", "bend_b", "picture"]     # the shader's, in the order of its rows
const SLOTS := [12, 14, 16, 97, 94, 105, 106, 11]     # (97: 42 in the shaders without it)
const VALUES := [["Color Intensity", 1.0], ["Alpha Brightness Global", 1.0], ["Alpha Noise Multiplier", 1.0], ["Alpha Shape-Noise Multiplier", 1.0],
	["Color Gradient V", 0.0], ["Noise 1 - Alpha lerp to white", 0.0], ["Alpha Dissolve", 1.0], ["Swipe Scroll-Shape V Offset", 0.0],
	["UV Distortion Shape Strength", 1.0], ["Alpha Dissolve Power Max", 1.0], ["Color Gradient U Brightness", 1.0], ["Color Saturation", 1.0]]
const STEPS := 128               # parts of the time the curves are laid out in
const BY_LIFE := 0x10
const AGAIN := 0x800
const LAYER := 1                 # ShaderPass.eRenderLayer: the one that is seen

static var _passes := {}         # shader map -> {slots: {slot: true}, defaults: {slot: texture}}
static var _lock := Mutex.new()


static func is_swipe(m: Material) -> bool:
	return m is ShaderMaterial and (m as ShaderMaterial).shader == SwipeShader


## The material of record `rec`, null when neither shape of it can be read.
static func material_of(st, rec: Dictionary) -> ShaderMaterial:
	var sees := _pass_of(st, rec)
	var noise := 97 if (sees.slots as Dictionary).is_empty() and not IgcMat._tex(rec, 97).is_empty() or sees.slots.has(97) else 42
	var mat := ShaderMaterial.new()
	mat.shader = SwipeShader
	var anims := []
	var lay := PackedVector4Array()
	var turn := PackedVector4Array()
	var begin := PackedVector4Array()
	var has := {}
	for i in SLOTS.size():
		var slot: int = noise if SLOTS[i] == 97 else SLOTS[i]
		var t := IgcMat._tex(rec, slot) if (sees.slots as Dictionary).is_empty() or sees.slots.has(slot) else {}
		var tex := IgcMat._slot_texture(st, t)
		has[NAMES[i]] = tex != null
		if tex == null and sees.defaults.has(slot):
			tex = IgcMat._slot_texture(st, {"snoTex": {"sno": sees.defaults[slot]}})
		mat.set_shader_parameter(NAMES[i], tex if tex != null else _white())
		var list = t.get("ptTexAnim", [])
		var a: Dictionary = list[0] if list is Array and not (list as Array).is_empty() and list[0] is Dictionary else {}
		anims.append(a)
		lay.append(IgcMat._slot_xf(t))
		var from := IgcMat._slot_from(t)
		begin.append(Vector4(from.x, from.y, from.w, 0.0))
		var angle := float(a.get("aRotationInitial", 0.0))
		var flags := int(a.get("dwAnimFlags", 0))
		turn.append(Vector4(cos(angle), sin(angle), 1.0 if flags & 1 else 0.0, 1.0 if flags & 2 else 0.0))
	if not has.shape and not has.runs:
		return null
	mat.set_shader_parameter("lay", lay)
	mat.set_shader_parameter("turn", turn)
	mat.set_shader_parameter("begin", begin)
	var colours := IgcMat._slot_texture(st, IgcMat._tex(rec, 89)) if (sees.slots as Dictionary).is_empty() or sees.slots.has(89) else null
	mat.set_shader_parameter("along", colours != null or not has.picture)
	mat.set_shader_parameter("gradient", colours if colours != null else _white())
	# the one that runs goes over the mesh once and is gone, but in the shaders of a "scrollingShapeWrap"; a shape that flows on goes round
	var wraps := IgcMat._shader_name(rec).to_lower().contains("shapewrap")
	mat.set_shader_parameter("ends", Vector4(1.0 if lay[0].z == 0.0 else 0.0, 1.0 if lay[0].w == 0.0 else 0.0, 0.0 if wraps else 1.0, 0.0 if wraps else 1.0))
	var v := IgcMat.shader_defaults(st, rec)
	v.merge(IgcMat._values(rec), true)
	mat.set_shader_parameter("clock", _clock(rec, anims, v))
	var every := float(v.get("UV Distortion Global Strength", 1.0)) * Rules.num("effects.blend_unlit_distort", 1.0)
	for b in [["bend_a", "1"], ["bend_b", "2"]]:
		mat.set_shader_parameter("has_" + b[0], has[b[0]])
		mat.set_shader_parameter(b[0] + "_uv", every * Vector2(float(v.get("UV Distortion %s U Strength" % b[1], 1.0)), float(v.get("UV Distortion %s V Strength" % b[1], 1.0))))
	var flags := int(rec.get("dwFlags", 0))
	mat.set_shader_parameter("seconds", float(rec.get("flDuration", 0.0)))
	mat.set_shader_parameter("by_life", flags & BY_LIFE != 0)
	mat.set_shader_parameter("again", flags & AGAIN != 0)
	mat.set_shader_parameter("soft", float(v.get("Alpha Soft Distance", 0.0)) if float(v.get("Invert Soft Alpha", 0.0)) < 0.5 else 0.0)
	mat.set_shader_parameter("ev_alpha", lerpf(float(v.get("Low EV Alpha", 1.0)), float(v.get("High EV Alpha", 1.0)), clampf(Rules.num("fight.state_exposure", 0.0), 0.0, 1.0)))
	mat.set_shader_parameter("edge_power", float(v.get("Fresnel Power", 1.0)) if int(v.get("zSwitch Actor Fresnel Alpha Method", 0)) > 0 else 0.0)
	mat.set_shader_parameter("edge_slope", float(v.get("Fresnel Slope", 1.0)))
	mat.set_shader_parameter("edge_inverse", float(v.get("Fresnel Inverse", 0.0)) > 0.5)
	mat.set_meta("own_alpha", float(v.get("Use Vertex Alpha", 0.0)) > 0.5)
	mat.set_meta("own_colour", float(v.get("Use Vertex Color", 0.0)) > 0.5)
	return mat


## The mesh as a swipe's material takes it: its vertices' colour and alpha only where the record says that they count ("Use Vertex Color",
## "Use Vertex Alpha": 0 in most), for the body's own come by the same way.
static func plain(mesh: Mesh) -> Mesh:
	if not range(mesh.get_surface_count()).any(func(i): return is_swipe(mesh.surface_get_material(i))) or not mesh is ArrayMesh:
		return mesh
	var out := ArrayMesh.new()
	for i in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(i)
		var m := mesh.surface_get_material(i)
		var colors = arrays[Mesh.ARRAY_COLOR]
		if is_swipe(m) and colors is PackedColorArray and not (colors as PackedColorArray).is_empty():
			for k in (colors as PackedColorArray).size():
				var c: Color = colors[k]
				colors[k] = Color(c if m.get_meta("own_colour", false) else Color.WHITE, c.a if m.get_meta("own_alpha", false) else 1.0)
			arrays[Mesh.ARRAY_COLOR] = colors
		out.add_surface_from_arrays((mesh as ArrayMesh).surface_get_primitive_type(i), arrays, [], {}, mesh.surface_get_format(i) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
		out.surface_set_material(i, m)
	return out


## What the shader is told of one body: its age and life (s, 0: it stays), its second alpha, its own draw and how much it is bent.
static func body(age: float, life: float, left: float, pick: float, bend: float) -> Color:
	# (the engine keeps them as halves: eleven bits)
	return Color(age, life, clampf(left, 0.0, 1.0), floorf(clampf(pick, 0.0, 0.999) * 8.0) + clampf(bend, 0.0, 1.0) * 0.99)


static func _pass_of(st, rec: Dictionary) -> Dictionary:
	var id := Curves.sno(rec.tUberMaterial.get("snoShaderMap"))
	_lock.lock()
	if not _passes.has(id):
		var out := {"slots": {}, "defaults": {}}
		var maps = Curves.record(st, id).get("hOptionalShaderMapFields", {})
		for k in ["snoHighDefault", "snoMedDefault", "snoMinDefault"]:
			var shader := Curves.sno(maps.get(k)) if maps is Dictionary else -1
			if shader <= 0 or not (out.slots as Dictionary).is_empty():
				continue
			for p in Curves.record(st, shader).get("ptPasses", []):
				if int(p.get("eRenderLayer", -1)) != LAYER:
					continue
				for t in p.get("tDefaultTextures", []):
					if Curves.sno(t.get("snoTexture")) > 0:
						out.defaults[int(t.eShaderTex)] = Curves.sno(t.snoTexture)
				for one in p.get("ptPerms", []):
					for g in one.get("tPrograms", []):
						for s in g.get("ptResourceSlot", []):
							out.slots[int(s)] = true
		_passes[id] = out
	var got: Dictionary = _passes[id]
	_lock.unlock()
	return got


static func _clock(rec: Dictionary, anims: Array, v: Dictionary) -> ImageTexture:
	var rows := []
	for a: Dictionary in anims:
		rows.append([Curves.of(a, "pathU"), Curves.of(a, "pathV")])
	var graphs := {}
	var tints := []
	for rt in rec.tUberMaterial.get("ptRunTimeMaterialValues", []):
		for pair in [["arMaterialScalarValues", "arMaterialScalarGraphs"], ["arMaterialVectorValues", "arMaterialVectorGraphs"]]:
			for e in rt.get(pair[0], []):
				var tv: Dictionary = e.get("tValue", {})
				var n := int(tv.get("nPathValGraphIndex", -1))
				var all = rt.get(pair[1], [])
				if n < 0 or n >= (all as Array).size() or not tv.get("snoMaterialValue") is Dictionary:
					continue
				var name := String(tv.snoMaterialValue.name).lstrip("_")
				if pair[1] == "arMaterialScalarGraphs":
					graphs[name] = Curves.of(all[n], "pathValGraph")
				elif name == "Color Global Tint":
					tints = (all[n].get("pathValGraph", {}) as Dictionary).get("ptArrayNodes", [])
	var still = v.get("Color Global Tint", [1.0, 1.0, 1.0, 1.0])
	var img := Image.create_empty(STEPS, 13, false, Image.FORMAT_RGBAF)
	for x in STEPS:
		var u := float(x) / (STEPS - 1)
		for y in rows.size():
			var at_u := _ends(rows[y][0], u)
			var at_v := _ends(rows[y][1], u)
			img.set_pixel(x, y, Color(at_u.x, at_v.x, at_u.y, at_v.y))
		var vals := []
		for one in VALUES:
			var c: Dictionary = graphs.get(one[0], {})
			vals.append(float(Curves.at(c, u)) if not c.is_empty() else float(v.get(one[0], one[1])))
		for k in 3:
			img.set_pixel(x, 8 + k, Color(vals[k * 4], vals[k * 4 + 1], vals[k * 4 + 2], vals[k * 4 + 3]))
		img.set_pixel(x, 11, _tint(tints, still, u))
		img.set_pixel(x, 12, Color(float(v.get("Color Dissolve Influence", 1.0)), 0.0, 0.0, 0.0))
	return ImageTexture.create_from_image(img)


static func _ends(c: Dictionary, u: float) -> Vector2:
	if c.is_empty():
		return Vector2.ZERO
	var lo := c.duplicate()
	lo.pick = 0.0
	var hi := c.duplicate()
	hi.pick = 1.0
	return Vector2(float(Curves.at(lo, u)), float(Curves.at(hi, u)))


# (a material's colour is stored as light, 0 to 1, unlike a particle's)
static func _tint(nodes: Array, still, u: float) -> Color:
	var of := func(a): return Color(float(a[0]), float(a[1]), float(a[2]), float(a[3])) if a is Array and (a as Array).size() >= 4 else Color.WHITE
	if nodes.is_empty():
		return of.call(still)
	var last: Dictionary = nodes[0]
	for n in nodes:
		if float(n.tTime) >= u:
			var part := (u - float(last.tTime)) / maxf(1e-6, float(n.tTime) - float(last.tTime))
			return (of.call(last.tValueMin) as Color).lerp(of.call(n.tValueMin), clampf(part, 0.0, 1.0))
		last = n
	return of.call(last.tValueMin)


static func _white() -> ImageTexture:
	var img := Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	return ImageTexture.create_from_image(img)
