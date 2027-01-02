# Cutscene materials read from the game's records:
# - an appearance's materials (ptAppearanceMaterials[].ptSOAs[].snoMaterial, as in
#   AppearanceDefinition 471726 and 1703738);
# - the drifting snow cards (shader vfx_actor_blend_uber_lit_pbr_vertexAnim, e.g.
#   environmentVFX_igc_snow_planeDrift_lrg 434067) as viewer/vfx_drift.gdshader.

extends RefCounted

const Rules = preload("res://viewer/rules.gd")

static func appearance_materials(storage, app: int) -> Array:
	var out := []
	var r = JSON.parse_string(storage.record_json(app)) if app > 0 else null
	if r is Dictionary:
		for m in r.get("ptAppearanceMaterials", []):
			for soa in m.get("ptSOAs", []):
				if soa.get("snoMaterial") is Dictionary:
					out.append(int(soa.snoMaterial.sno))
	return out


static func _material(storage, id: int) -> Dictionary:
	var r = JSON.parse_string(storage.record_json(id))
	return r if r is Dictionary and r.has("tUberMaterial") else {}


static func _shader_name(m: Dictionary) -> String:
	var sm = m.get("snoShaderMap", m.tUberMaterial.get("snoShaderMap"))
	return String(sm.get("name", "")) if sm is Dictionary else ""


static func _tex(m: Dictionary, slot: int) -> Dictionary:
	for t in m.tUberMaterial.get("ptMatTexList", []):
		if int(t.eShaderTex) == slot and t.tMatTex.get("snoTex") is Dictionary:
			return t.tMatTex
	return {}


static func _values(m: Dictionary) -> Dictionary:
	var vals := {}
	for rv in m.tUberMaterial.get("ptRunTimeMaterialValues", []):
		for k in rv:
			if rv[k] is Array:
				for e in rv[k]:
					var tv: Dictionary = e.get("tValue", {})
					if tv.get("snoMaterialValue") is Dictionary:
						vals[String(tv.snoMaterialValue.name).lstrip("_")] = tv.value
	return vals


# What a material's record leaves out: {value name: default} of its shader (A9n), from the shader's
# own record, read once for a shader by the storage. Call it where the material itself is read.
static func shader_defaults(storage, m: Dictionary) -> Dictionary:
	var sm = m.get("snoShaderMap", m.tUberMaterial.get("snoShaderMap"))
	var id := int(sm.get("sno", -1)) if sm is Dictionary else -1
	var out := {}
	if id > 0 and storage.has_method("shader_defaults"):
		var known: Dictionary = storage.shader_defaults(id)
		for k in known:
			out[String(k).lstrip("_")] = known[k]
	return out


# A drifting snow card's material from material record `id`, or null when its shader is not
# vfx_actor_blend_uber* or its noise texture does not read.
static func drift_material(storage, id: int) -> ShaderMaterial:
	var m := _material(storage, id)
	if m.is_empty() or not _shader_name(m).contains("vfx_actor_blend_uber"):
		return null
	var noise := _tex(m, 97)   # environmentVFX_snow_planeDrift_Noise
	if noise.is_empty():
		return null
	var d: Dictionary = storage.texture_image(int(noise.snoTex.sno), 0)
	if d.is_empty():
		return null
	var img := Image.create_from_data(int(d.width), int(d.height), false, Image.FORMAT_RGBA8, d.rgba)
	img.generate_mipmaps()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://viewer/vfx_drift.gdshader")
	mat.render_priority = order_of(m)
	mat.set_shader_parameter("noise", ImageTexture.create_from_image(img))
	var a: Dictionary = (noise.get("ptTexAnim", [{}]) as Array)[0]
	var vu = a.get("unk_803e8a7", [0, 0])
	var vv = a.get("unk_42b1708", [0, 0])
	mat.set_shader_parameter("noise_xf", Vector4(float(a.get("flUScale", 1)), float(a.get("flVScale", 1)),
		float(vu[0]) if vu is Array else 0.0, float(vv[0]) if vv is Array else 0.0))
	mat.set_shader_parameter("noise_from", _slot_from(noise))
	var v := _values(m)
	var tint = v.get("Color Global Tint", [1, 1, 1, 1])
	# a Vector3, not a Color: Godot takes a Color as sRGB and makes it linear, and the material's
	# value is linear already (as a Color the snow came out dark blue)
	mat.set_shader_parameter("tint", Vector3(float(tint[0]), float(tint[1]), float(tint[2])))
	for p in [["color_intensity", "Color Intensity", 1.0], ["emissive", "emissive multiplier", 1.0],
			["alpha_brightness", "Alpha Brightness Global", 1.0], ["alpha_noise", "Alpha Noise Multiplier", 1.0],
			["alpha_dissolve", "Alpha Dissolve", 0.0], ["soft_distance", "Alpha Soft Distance", 0.0],
			["noise_contrast", "Noise Multiply Contrast", 1.0], ["fresnel_inverse", "Fresnel Inverse", 0.0]]:
		mat.set_shader_parameter(p[0], float(v.get(p[1], p[2])))
	return mat


# A vertex animation texture effect's material (viewer/vfx_vat.gdshader) from material record `id`
# drawn on a mesh of `vertices` vertices, or null when the material has no VAT lookup (slot 97)
# with positions (slot 149) or its textures do not read. Seen: the opening's torch fires.
static func is_vat(storage, id: int) -> bool:
	var m := _material(storage, id)
	return not m.is_empty() and not _tex(m, 97).is_empty() and not _tex(m, 149).is_empty() \
		and _values(m).has("Vert Anim VAT Use Auto Playback")


static func vat_material(storage, id: int, vertices: int, top_v := -1.0) -> ShaderMaterial:
	if not is_vat(storage, id) or vertices <= 0:
		return null
	var m := _material(storage, id)
	var v := _values(m)
	var lookup := _tex(m, 97)
	var pos := _tex(m, 149)
	var col := _tex(m, 17)
	var lk: Dictionary = storage.texture_image(int(lookup.snoTex.sno), 0)
	var pd: Dictionary = storage.texture_image(int(pos.snoTex.sno), 0, true)
	var cd: Dictionary = storage.texture_image(int(col.snoTex.sno), 0, true) if not col.is_empty() else {}
	if lk.is_empty() or pd.is_empty() or int(lk.width) <= 0:
		return null
	# A frame's rows: down to the lowest row the mesh's own UVs point at (`top_v`). The vertex
	# count alone was wrong for IGC_POP_6560_vatFire_optimize_gen8: its vertices use rows 0-3 of a
	# 2048-wide lookup with gaps, and read as 2 rows a frame the flame fell apart into shards.
	var rows := ceili(float(vertices) / float(lk.width))
	if top_v >= 0.0:
		rows = maxi(rows, floori(top_v * float(lk.height)) + 1)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://viewer/vfx_vat.gdshader")
	mat.set_shader_parameter("lookup", ImageTexture.create_from_image(Image.create_from_data(int(lk.width), int(lk.height), false, Image.FORMAT_RGBA8, lk.rgba)))
	mat.set_shader_parameter("pos_tex", ImageTexture.create_from_image(Image.create_from_data(int(pd.width), int(pd.height), false, Image.FORMAT_RGBAF, pd.rgba)))
	if not cd.is_empty():
		mat.set_shader_parameter("col_tex", ImageTexture.create_from_image(Image.create_from_data(int(cd.width), int(cd.height), false, Image.FORMAT_RGBAF, cd.rgba)))
	mat.set_shader_parameter("lookup_size", Vector2i(int(lk.width), int(lk.height)))
	mat.set_shader_parameter("data_size", Vector2i(int(pd.width), int(pd.height)))
	mat.set_shader_parameter("rows_per_frame", rows)
	# unk_ce6fe3b: its frames, unk_93ea20a: how many a second. HYPOTHESIS, by the materials that say them: all are of vertex animations
	# and simulations, and the piles of obols "_25 count", "_60_count" run at 45 a second, the splashes of blood at 90, the rest at 30.
	var all := maxi(int(lk.height) / maxi(rows, 1), 1)
	var told := int(m.get("unk_ce6fe3b", 0))
	mat.set_shader_parameter("frames", mini(told, all) if told > 1 else all)
	if float(m.get("unk_93ea20a", 30.0)) > 1.0:
		mat.set_shader_parameter("fps", float(m.get("unk_93ea20a", 30.0)))
	mat.set_shader_parameter("start_frame", float(v.get("Vert Anim VAT Start Frame", 1.0)))
	mat.set_shader_parameter("brightness", float(v.get("emissive multiplier", 80.0)) * Rules.num("cutscene.vat_brightness", 0.001))   # ours (rule cutscene.vat_brightness): tuned by eye, the layers add up
	return mat

# An unlit material's values (shader name holding "_unlit"), or {} for any other: {shader, colour}.
# The record's: Color Global Tint, "color lerp" (how far the texture's colour goes to the tint) and
# Color Intensity. How they combine is ours (the game's shader is not read): the texture is
# multiplied by mix(1, tint, color lerp) * intensity * rule cutscene.unlit_gain, and the emissive
# multiplier (40 on the sky card: bloom in the game) is left out.
static func unlit_values(storage, id: int) -> Dictionary:
	var m := _material(storage, id)
	if m.is_empty() or not _shader_name(m).contains("_unlit"):
		return {}
	var v := _values(m)
	var tint = v.get("Color Global Tint", [1, 1, 1, 1])
	var t := Vector3(float(tint[0]), float(tint[1]), float(tint[2])) if tint is Array and (tint as Array).size() >= 3 else Vector3.ONE
	var c := Vector3.ONE.lerp(t, clampf(float(v.get("color lerp", 0.0)), 0.0, 1.0))
	c *= float(v.get("Color Intensity", 1.0)) * Rules.num("cutscene.unlit_gain", 1.0)
	return {"shader": _shader_name(m), "colour": c}


# Vertex animation texture effects under `root` (the torch fires of the cutscenes, the fire
# columns of the class lairs) get their animated material: every surface whose material record
# is a VAT one (is_vat). `ids` and `mats` are the caller's caches. Reads the storage: call it
# when the worker is idle.
# With `known_only` nothing is read: only the glowing blend surfaces whose kind and material are
# in the caches already get dressed (a scene's worker read them ahead: scenes.gd).
static func vat_pass(storage, root: Node, _vat_ids: Dictionary, _vat_mats: Dictionary, known_only := false) -> int:
	var n := 0
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		n += vat_one(storage, mi, _vat_ids, _vat_mats, known_only)
	return n


# The same for many of one mesh drawn together (scenes.gd _place_many): such a node has no materials of its own, so the group
# gets a copy of the mesh that holds them, one for all groups of that mesh.
static func vat_many(storage, node: MultiMeshInstance3D, _vat_ids: Dictionary, _vat_mats: Dictionary) -> int:
	var mesh := node.multimesh.mesh if node.multimesh != null else null
	if mesh == null:
		return 0
	if not mesh.has_meta("dressed"):
		var stand := MeshInstance3D.new()
		stand.mesh = mesh
		var own: Mesh = null
		if vat_one(storage, stand, _vat_ids, _vat_mats) > 0:
			own = stand.mesh.duplicate()
			for i in own.get_surface_count():
				if stand.get_surface_override_material(i) != null:
					own.surface_set_material(i, stand.get_surface_override_material(i))
		stand.free()
		mesh.set_meta("dressed", own if own != null else false)      # (null would take the mark away again)
	var dressed = mesh.get_meta("dressed")
	if not (dressed is Mesh):
		return 0
	node.multimesh.mesh = dressed
	node.extra_cull_margin = Rules.num("cutscene.vat_cull_margin", 2.0)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return 1


# The same for one mesh node: how many of its surfaces were dressed.
static func vat_one(storage, mi: MeshInstance3D, _vat_ids: Dictionary, _vat_mats: Dictionary, known_only := false) -> int:
	var n := 0
	if mi.mesh != null:
		for i in mi.mesh.get_surface_count():
			var sm := mi.mesh.surface_get_material(i)
			if sm == null or not sm.resource_name.begins_with("material_"):
				continue
			var id := int(sm.resource_name.trim_prefix("material_"))
			if known_only and (int(_vat_ids.get(id, 0)) != 2 or not _vat_mats.has("b%d" % id)):
				continue
			if not _vat_ids.has(id):
				_vat_ids[id] = effect_kind(storage, id)
			if not _vat_ids[id]:
				continue
			if int(_vat_ids[id]) == 2:
				# a glowing blend surface: its own material, unless another pass gave it one already
				if mi.get_surface_override_material(i) is ShaderMaterial:
					continue
				var bkey := "b%d" % id
				if not _vat_mats.has(bkey):
					_vat_mats[bkey] = surface_material(storage, id)
				if _vat_mats[bkey] != null:
					mi.set_surface_override_material(i, _vat_mats[bkey])
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					n += 1
				continue
			# the vertices the lookup holds: not the box's corners at UV (0, 1) (e.g. IGC_POP5530's
			# lookup is 1284 wide for 1290 vertices)
			var verts := 0
			var top_v := -1.0   # the lowest lookup row the mesh's UVs reach, as a share of the lookup's height
			# (kept with the mesh: reading its arrays waits for the graphics card, some 40 ms of a frame each time)
			var told := "vat_rows_%d" % i
			if mi.mesh.has_meta(told):
				verts = int(mi.mesh.get_meta(told)[0])
				top_v = float(mi.mesh.get_meta(told)[1])
			else:
				var uvs = (mi.mesh as ArrayMesh).surface_get_arrays(i)[Mesh.ARRAY_TEX_UV] if mi.mesh is ArrayMesh else null
				if uvs is PackedVector2Array:
					for uv in uvs:
						if uv.y < 0.9999:
							verts += 1
							top_v = maxf(top_v, uv.y)
				mi.mesh.set_meta(told, [verts, top_v])
			var key := "%d:%d:%.5f" % [id, verts, top_v]
			if not _vat_mats.has(key):
				_vat_mats[key] = vat_material(storage, id, verts, top_v)
			if _vat_mats[key] != null:
				if mi.mesh is ArrayMesh and not mi.has_meta("vat_corners"):
					if not mi.mesh.has_meta("vat_corners"):
						mi.mesh.set_meta("vat_corners", _vat_corners(mi.mesh as ArrayMesh))
					mi.mesh = mi.mesh.get_meta("vat_corners")
					mi.set_meta("vat_corners", true)
				mi.set_surface_override_material(i, _vat_mats[key])
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mi.extra_cull_margin = Rules.num("cutscene.vat_cull_margin", 2.0)
				n += 1
	return n


# The mesh again with each triangle's corners apart, each carrying in CUSTOM0 the UVs of the
# other two (vfx_vat.gdshader drops a triangle that a frame stretches into a spike).
static func _vat_corners(src: ArrayMesh) -> ArrayMesh:
	var out := ArrayMesh.new()
	for s in src.get_surface_count():
		var a := src.surface_get_arrays(s)
		var pos: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV] if a[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if uv.size() != pos.size():
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
			out.surface_set_material(s, src.surface_get_material(s))
			continue
		if idx.is_empty():
			idx.resize(pos.size())
			for k in pos.size():
				idx[k] = k
		var np := PackedVector3Array()
		var nu := PackedVector2Array()
		var nc := PackedFloat32Array()
		np.resize(idx.size())
		nu.resize(idx.size())
		nc.resize(idx.size() * 4)
		for k in range(0, idx.size() - 2, 3):
			for c in 3:
				var me := idx[k + c]
				var o1 := uv[idx[k + (c + 1) % 3]]
				var o2 := uv[idx[k + (c + 2) % 3]]
				np[k + c] = pos[me]
				nu[k + c] = uv[me]
				nc[(k + c) * 4] = o1.x
				nc[(k + c) * 4 + 1] = o1.y
				nc[(k + c) * 4 + 2] = o2.x
				nc[(k + c) * 4 + 3] = o2.y
		var b := []
		b.resize(Mesh.ARRAY_MAX)
		b[Mesh.ARRAY_VERTEX] = np
		b[Mesh.ARRAY_TEX_UV] = nu
		b[Mesh.ARRAY_CUSTOM0] = nc
		var fmt := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, b, [], {}, fmt)
		out.surface_set_material(s, src.surface_get_material(s))
	return out


# What kind of effect surface material record `id` is: 1 a vertex animation texture effect
# (is_vat), 2 a glowing blend surface (shader vfx_actor_blend_uber_unlit*, some with a word before it: the wings of
# Inarius' ghost) or a ghost's body, 0 neither.
static func effect_kind(storage, id: int) -> int:
	var m := _material(storage, id)
	if m.is_empty():
		return 0
	if not _tex(m, 97).is_empty() and not _tex(m, 149).is_empty():
		return 1
	if _shader_name(m).contains("vfx_actor_blend_uber_unlit") and not _tex(m, 11).is_empty() and not _tex(m, 12).is_empty():
		# one with a colour texture of its own (slot 1) keeps the model's material, as A9n does
		return 2 if _tex(m, 1).is_empty() or not Rules.flag("effects.blend_unlit_by_mask", true) else 0
	return 2 if is_ghost(m) or by_nearness(m) or is_liquid(m) or is_ball(storage, m) else 0


# An effect surface that shows only near the player (docs/07 A9x): walls of light round a house. Those with a power over 0
# (doors, bubbles) stay as they were: which way theirs goes is not settled.
static func by_nearness(m: Dictionary) -> bool:
	return float(_values(m).get("Player Proximity Alpha Power", 0.0)) < 0.0 and float(_values(m).get("Player Proximity Distance", 0.0)) > 0.0 \
		and _shader_name(m).begins_with("vfx_actor") and _tex(m, 1).is_empty() and not _tex(m, 11).is_empty() and not _tex(m, 12).is_empty() \
		and Rules.flag("effects.by_nearness", true)


# The body of a ghost: a ghost shader whose record gives the ghost's colour.
static func is_ghost(m: Dictionary) -> bool:
	return _shader_name(m).contains("ghost") and _values(m).has("Ghost_Color") and Rules.flag("effects.ghosts", true)


# A ball (a wave, a bubble) that bends what is behind it and has a colour besides (docs/07 A9ae): its shader knows a strength at the
# edge for both. Five shaders; those that only bend paint nothing at all (model_export.cpp, A9ae).
static func is_ball(storage, m: Dictionary) -> bool:
	if not Rules.flag("effects.balls_fade", true) or m.is_empty():
		return false
	var v := shader_defaults(storage, m)
	return v.has("Fresnel Color Power") and v.has("Fresnel Distortion Power")


static func ball_material(storage, m: Dictionary) -> ShaderMaterial:
	var v := shader_defaults(storage, m)
	v.merge(_values(m), true)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://viewer/vfx_ball.gdshader")
	mat.render_priority = order_of(m)
	var picture := _slot_texture(storage, _tex(m, 1))
	if picture != null:
		mat.set_shader_parameter("picture", picture)
		mat.set_shader_parameter("picture_xf", _slot_xf(_tex(m, 1)))
		mat.set_shader_parameter("picture_from", _slot_from(_tex(m, 1)))
	mat.set_shader_parameter("tint", _four(v.get("Color Global Tint"), Vector4.ONE))
	mat.set_shader_parameter("intensity", float(v.get("Color Intensity", 1.0)))
	mat.set_shader_parameter("glow", float(v.get("Emissive", 1.0)) * float(v.get("emissive multiplier", 1.0)))
	mat.set_shader_parameter("lit", 1.0 if _shader_name(m).ends_with("_lit") else 0.0)
	# (without a picture there is no colour to lay: it only bends)
	mat.set_shader_parameter("strength", float(v.get("color pass alpha multiplier", 1.0)) * float(v.get("alpha multiplier", 1.0)) * float(v.get("Alpha Brightness Global", 1.0)) if picture != null else 0.0)
	mat.set_shader_parameter("power", float(v.get("Fresnel Color Power", 1.0)))
	mat.set_shader_parameter("inverse", float(v.get("Fresnel Inverse", 0.0)) > 0.5)
	return mat


# The liquid in a bowl or a vat (docs/07 A9y).
static func is_liquid(m: Dictionary) -> bool:
	return _shader_name(m).contains("worldSpaceLiquid") and Rules.flag("water.in_bowls", true)


static func liquid_material(storage, id: int) -> ShaderMaterial:
	var m := _material(storage, id)
	var v := shader_defaults(storage, m)
	v.merge(_values(m), true)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://viewer/liquid.gdshader")
	mat.render_priority = order_of(m)
	for s in [["colour", 1], ["mask", 19], ["bumps_a", 47], ["bumps_b", 48]]:
		var tex := _slot_texture(storage, _tex(m, s[1]))
		if tex != null:
			mat.set_shader_parameter(s[0], tex)
			mat.set_shader_parameter({"bumps_a": "a_xf", "bumps_b": "b_xf"}.get(s[0], "%s_xf" % s[0]), _slot_xf(_tex(m, s[1])))
	mat.set_shader_parameter("through", _three(v.get("water translucency"), Vector3(0.6, 0.6, 0.6)))
	mat.set_shader_parameter("tint", _three(v.get("Color Global Tint"), Vector3.ONE))
	for p in [["metres", "water depth override", 1.0], ["opacity", "Water Color Opacity", 1.0], ["glow", "Emissive", 0.0], ["world_scale", "World Space Texture Scale", 1.0],
			["shine", "Specular Reflectance", 0.15], ["edge", "Env Soft Alpha Distance", 0.2], ["edge_power", "Env Soft Alpha Power", 1.0]]:
		mat.set_shader_parameter(p[0], float(v.get(p[1], p[2])))
	mat.set_shader_parameter("colour_by_uv", float(v.get("Color UV Type", 0.0)) > 0.5)
	mat.set_shader_parameter("mask_by_uv", float(v.get("Alpha 1 UV Type", 0.0)) > 0.5)
	mat.set_shader_parameter("bump", Rules.num("water.bump", 0.35))
	mat.set_shader_parameter("rough", maxf(float(v.get("Roughness", 0.0)), Rules.num("water.roughness", 0.12)))
	return mat


# The material of an effect surface of kind 2.
static func surface_material(storage, id: int) -> ShaderMaterial:
	var m := _material(storage, id)
	if not m.is_empty() and is_liquid(m):
		return liquid_material(storage, id)
	if is_ball(storage, m):
		return ball_material(storage, m)
	return ghost_material(storage, m) if not m.is_empty() and is_ghost(m) else blend_unlit_material(storage, id)


static func _four(v, d: Vector4) -> Vector4:
	return Vector4(float(v[0]), float(v[1]), float(v[2]), float(v[3])) if v is Array and (v as Array).size() >= 4 else d


static func ghost_material(storage, m: Dictionary, of_shader := {}) -> ShaderMaterial:
	var v: Dictionary = of_shader.merged(_values(m), true)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://viewer/vfx_ghost.gdshader")
	mat.render_priority = order_of(m)
	var picture := _slot_texture(storage, _tex(m, 1))
	mat.set_shader_parameter("has_picture", picture != null)
	if picture != null:
		mat.set_shader_parameter("picture", picture)
	var bumps := _slot_texture(storage, _tex(m, 3))
	if bumps != null:
		mat.set_shader_parameter("bumps", bumps)
		mat.set_shader_parameter("has_bumps", true)
	var noise := _slot_texture(storage, _tex(m, 97))
	if noise != null:
		mat.set_shader_parameter("noise", noise)
		mat.set_shader_parameter("noise_xf", _slot_xf(_tex(m, 97)))
		mat.set_shader_parameter("noise_from", _slot_from(_tex(m, 97)))
	mat.set_shader_parameter("ghost_color", _four(v.get("Ghost_Color"), Vector4(0.6, 0.8, 0.9, 1.0)))
	mat.set_shader_parameter("low", _four(v.get("ramp_color_low"), Vector4(0.4, 0.6, 0.7, 1.0)))
	mat.set_shader_parameter("high", _four(v.get("ramp_color_hi"), Vector4(0.2, 0.3, 0.4, 1.0)))
	mat.set_shader_parameter("middle", float(v.get("ramp_color_mid_pos", 0.5)))
	mat.set_shader_parameter("alpha_power", float(v.get("Ghost Alpha Fresnel Power", 0.25)))
	mat.set_shader_parameter("alpha_scalar", float(v.get("Ghost Alpha Scalar", 1.0)))
	mat.set_shader_parameter("glow_power", float(v.get("Ghost Emissive Fresnel Power", 4.0)))
	mat.set_shader_parameter("glow", float(v.get("Ghost Emissive Intensity", 1.0)) * float(v.get("emissive multiplier", 1.0)))
	mat.set_shader_parameter("light_gain", Rules.num("effects.ghost_light", 0.8))
	mat.set_shader_parameter("most", Rules.num("effects.ghost_alpha", 0.6))
	return mat


# A thing's surfaces in another shader than their own, by a number (docs/07 A9ai): ActorDefinition.dwDefaultShaderMapOverride names
# one of ShaderMapDefinition.arShaderOverrides (dwShaderMapOverride), which 1 map in 3 has: 1,446 maps, 47 numbers. What a number
# means its shaders' names say: 0 GLOBAL_frozen, 4 player_ghost, 7 GLOBAL_Stealth, 8 GLOBAL_ShadowEnchanted, 17 npc_ghost, 47
# Chr_Charmed, 63 ShaderFX_X1_Golden, 70 X1_SpiritRealm, 18 and 33 to 42 the weapons by their element.
# Of them we draw the ghosts (the lost souls stood as the living) and DoNotRender; a map without the number keeps its own shader,
# and so does one whose shader is another of the list: how those look is in compiled code.
const NOT_DRAWN := "DoNotRender"
static func overrides_of(storage, map: int) -> Dictionary:      # number -> the shader {"sno", "name"}
	var out := {}
	var r = JSON.parse_string(storage.record_json(map)) if map > 0 else null
	if r is Dictionary:
		for o in r.get("arShaderOverrides", []):
			for k in ["snoHighDefault", "snoMedDefault", "snoMinDefault"]:
				if o.get(k) is Dictionary and int(o[k].get("sno", -1)) > 0:
					out[int(o.dwShaderMapOverride)] = o[k]
					break
	return out


# Worker: {material record: the material it gets} for the override `number`, of those of `ids` that get one.
static func overridden(storage, ids: Array, number: int) -> Dictionary:
	var out := {}
	if number < 0 or not Rules.flag("effects.shader_overrides", true):
		return out
	for id in ids:
		var m := _material(storage, id)
		if m.is_empty() or is_ghost(m):
			continue
		var sm = m.get("snoShaderMap", m.tUberMaterial.get("snoShaderMap"))
		var to: Dictionary = overrides_of(storage, int(sm.get("sno", -1)) if sm is Dictionary else -1).get(number, {})
		var called := String(to.get("name", ""))
		if called == NOT_DRAWN:
			out[id] = _not_drawn()
		elif called.contains("ghost") and Rules.flag("effects.ghosts", true):
			out[id] = ghost_material(storage, m, _values_of_shader(storage, int(to.sno)))
	return out


static func _not_drawn() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = "shader_type spatial;\nrender_mode unshaded, shadows_disabled;\nvoid fragment() {\n\tdiscard;\n}\n"
	return mat


# What a ShaderDefinition's passes give the values they use (as storage.shader_defaults does for a map's own shader).
static func _values_of_shader(storage, shader: int) -> Dictionary:
	var out := {}
	var r = JSON.parse_string(storage.record_json(shader)) if shader > 0 else null
	for pass_of in (r.get("ptPasses", []) if r is Dictionary else []):
		for list in ["tUsedScalarMaterialValues", "tUsedVectorMaterialValues", "tUsedStaticBranchMaterialValues"]:
			for e in pass_of.get(list, []):
				var given = e.get("flDefaultValue", e.get("vDefaultValue"))
				if e.get("snoMaterialValue") is Dictionary and given != null:
					var called := String(e.snoMaterialValue.get("name", "")).lstrip("_")
					if not out.has(called):
						out[called] = given
	return out


# Main thread: those materials put on a model's surfaces.
static func wear(node: Node, worn: Dictionary) -> int:
	var n := 0
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var sm: Material = mi.mesh.surface_get_material(i)
			if sm != null and sm.resource_name.begins_with("material_") and worn.has(int(sm.resource_name.trim_prefix("material_"))):
				mi.set_surface_override_material(i, worn[int(sm.resource_name.trim_prefix("material_"))])
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF      # (their snoCookie: shadowCookie_noShadow)
				n += 1
	return n


static func _slot_texture(storage, t: Dictionary, mips := true) -> ImageTexture:
	if t.is_empty():
		return null
	var d: Dictionary = storage.texture_image(int(t.snoTex.sno), 0)
	if d.is_empty():
		return null
	var img := Image.create_from_data(int(d.width), int(d.height), false, Image.FORMAT_RGBA8, d.rgba)
	if mips:
		img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# Where a see-through thing stands in the drawing: tUberMaterial.mat.nSortPri, the higher the later (19,245 of 104,630 materials say one,
# nearly all of effects, -5 to 11). Costs nothing.
static func order_of(m: Dictionary) -> int:
	var mat = (m.get("tUberMaterial", {}) as Dictionary).get("mat")
	return clampi(int(mat.get("nSortPri", 0)), -100, 100) if mat is Dictionary and Rules.flag("effects.order", true) else 0


# A texture slot's scale and scroll (ptTexAnim[0]): u scale, v scale, u speed, v speed.
static func _slot_xf(t: Dictionary) -> Vector4:
	var anims = t.get("ptTexAnim", [])
	var a: Dictionary = anims[0] if anims is Array and not (anims as Array).is_empty() and anims[0] is Dictionary else {}
	var vu = a.get("unk_803e8a7", [0, 0])
	var vv = a.get("unk_42b1708", [0, 0])
	return Vector4(float(a.get("flUScale", 1)), float(a.get("flVScale", 1)),
		float(vu[0]) if vu is Array and not (vu as Array).is_empty() else 0.0,
		float(vv[0]) if vv is Array and not (vv as Array).is_empty() else 0.0)


# The rest of the same record: where the picture begins along u and v, its turn and how fast that grows (radians; the shaders' put).
# Not used: dwURandomSeed, dwVRandomSeed, dwRotationRandomSeed (one material is one for all that wear it), fXOffset and fYOffset
# (0.5 in all but 97 of 35,060: taken for the middle it turns about), ePinTranslation, eOrderOperation, the scalars of speed and scale.
static func _slot_from(t: Dictionary) -> Vector4:
	var anims = t.get("ptTexAnim", [])
	var a = anims[0] if anims is Array and not (anims as Array).is_empty() else null
	if not (a is Dictionary) or not a.has("aRotationInitial") or not Rules.flag("effects.texture_begin", true):
		return Vector4.ZERO
	var spin = a.get("unk_e5b0c7f", [0.0])
	return Vector4(fposmod(float(a.get("flUTransInitial", 0.0)), 1.0), fposmod(float(a.get("flVTransInitial", 0.0)), 1.0),
		float(a.aRotationInitial), float(spin[0]) if spin is Array and not (spin as Array).is_empty() else 0.0)


# A glowing blend surface's material (viewer/vfx_blend_unlit.gdshader) from material record `id`:
# the colour gradient (slot 11), the shape mask (12), noise 1 (97, else 94), noise 2 (98) and the
# UV distortion (105), each with its scroll, and the record's values. Null when the gradient or
# the mask does not read.
static func blend_unlit_material(storage, id: int) -> ShaderMaterial:
	var m := _material(storage, id)
	if m.is_empty():
		return null
	var grad := _slot_texture(storage, _tex(m, 11))
	var mask := _slot_texture(storage, _tex(m, 12))
	if grad == null or mask == null:
		return null
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://viewer/vfx_blend_unlit.gdshader")
	mat.render_priority = order_of(m)
	mat.set_shader_parameter("gradient", grad)
	mat.set_shader_parameter("mask", mask)
	mat.set_shader_parameter("gradient_edge", grad)
	mat.set_shader_parameter("mask_edge", mask)
	mat.set_shader_parameter("mask_xf", _slot_xf(_tex(m, 12)))
	mat.set_shader_parameter("mask_from", _slot_from(_tex(m, 12)))
	var n1 := _tex(m, 97) if not _tex(m, 97).is_empty() else _tex(m, 94)
	var t1 := _slot_texture(storage, n1)
	if t1 != null:
		mat.set_shader_parameter("noise1", t1)
		mat.set_shader_parameter("noise1_xf", _slot_xf(n1))
		mat.set_shader_parameter("noise1_from", _slot_from(n1))
	else:
		mat.set_shader_parameter("noise1", mask)
		mat.set_shader_parameter("white1", 1.0)
	var t2 := _slot_texture(storage, _tex(m, 98))
	if t2 != null:
		mat.set_shader_parameter("noise2", t2)
		mat.set_shader_parameter("noise2_xf", _slot_xf(_tex(m, 98)))
		mat.set_shader_parameter("noise2_from", _slot_from(_tex(m, 98)))
		mat.set_shader_parameter("has_noise2", true)
	var td := _slot_texture(storage, _tex(m, 105))
	if td != null:
		mat.set_shader_parameter("distort", td)
		mat.set_shader_parameter("distort_xf", _slot_xf(_tex(m, 105)))
		mat.set_shader_parameter("distort_from", _slot_from(_tex(m, 105)))
		mat.set_shader_parameter("has_distort", true)
	var v := _values(m)
	# a value the record leaves out is the shader's default (rule effects.blend_unlit_noise_gain);
	# the UV distortion's on a rule of its own: it moves surfaces that stood still
	var gain := Rules.flag("effects.blend_unlit_noise_gain", true)
	var sway := Rules.flag("effects.blend_unlit_distort_default", false)
	if gain or sway:
		var known := shader_defaults(storage, m)
		for k in known:
			if not v.has(k) and (sway if String(k).begins_with("UV Distortion") else gain):
				v[k] = known[k]
	# a wall that shows by nearness: its two factors would put the whole of it past the gradient's end, one flat red (docs/07 A9x)
	mat.set_shader_parameter("noise_gain", gain and not by_nearness(m))
	mat.set_shader_parameter("shape_noise", float(v.get("Alpha Shape-Noise Multiplier", 1.0)))
	var sway_all := float(v.get("UV Distortion Global Strength", 1.0)) if sway else 1.0
	mat.set_shader_parameter("distort_noise2", float(v.get("UV Distortion Noise2 Strength", 1.0)) if sway else 1.0)
	mat.set_shader_parameter("distort_uv", sway_all * Vector2(float(v.get("UV Distortion 1 U Strength", 0.0)), float(v.get("UV Distortion 1 V Strength", 0.0))))
	mat.set_shader_parameter("distort_shape", float(v.get("UV Distortion Shape Strength", 0.0)))
	mat.set_shader_parameter("distort_noise1", float(v.get("UV Distortion Noise1 Strength", 0.0)))
	if t1 != null:
		mat.set_shader_parameter("white1", float(v.get("Noise 1 - Alpha lerp to white", 0.0)))
	mat.set_shader_parameter("white2", float(v.get("Noise 2 - Alpha lerp to white", 0.0)))
	mat.set_shader_parameter("alpha_brightness", float(v.get("Alpha Brightness Global", 1.0)))
	mat.set_shader_parameter("color_intensity", float(v.get("Color Intensity", 1.0)))
	mat.set_shader_parameter("alpha_noise", float(v.get("Alpha Noise Multiplier", 1.0)))
	if Rules.flag("effects.blend_unlit_alpha_multiplier", true):
		mat.set_shader_parameter("alpha_multiplier", float(v.get("alpha multiplier", 1.0)))
	var tint = v.get("Color Global Tint", [1, 1, 1, 1])   # a Vector4, not a Color: linear already
	if tint is Array and (tint as Array).size() >= 4:
		mat.set_shader_parameter("tint", Vector4(float(tint[0]), float(tint[1]), float(tint[2]), float(tint[3])))
	mat.set_shader_parameter("along", int(v.get("zSwitch Actor Color Method", 0)) == 2)
	mat.set_shader_parameter("row", float(v.get("Color Gradient V", 0.0)))
	mat.set_shader_parameter("by_mask", Rules.flag("effects.blend_unlit_by_mask", true))
	mat.set_shader_parameter("vertex_fade", Rules.flag("effects.vertex_fade", true))
	mat.set_shader_parameter("motion", Rules.num("effects.blend_unlit_motion", 1.0))
	mat.set_shader_parameter("distort_gain", Rules.num("effects.blend_unlit_distort", 1.0))
	mat.set_shader_parameter("alpha_gain", Rules.num("effects.blend_unlit_alpha", 4.0))
	mat.set_shader_parameter("colour_gain", Rules.num("effects.blend_unlit_colour", 1.0))
	if int(v.get("zSwitch Actor Fresnel Alpha Method", 0)) > 0 and Rules.flag("effects.edge_fade", true):
		mat.set_shader_parameter("edge_power", float(v.get("Fresnel Power", 1.0)))
		mat.set_shader_parameter("edge_slope", float(v.get("Fresnel Slope", 1.0)))
		mat.set_shader_parameter("edge_inverse", float(v.get("Fresnel Inverse", 0.0)) > 0.5)
	if by_nearness(m):
		mat.set_shader_parameter("near_distance", float(v.get("Player Proximity Distance", 0.0)))
		mat.set_shader_parameter("near_power", float(v.get("Player Proximity Alpha Power", 0.0)))
	return mat


# The material records a model file names ("material_<id>" in the GLB's JSON chunk).
static func glb_materials(glb: PackedByteArray) -> Array:
	var out := []
	if glb.size() < 20:
		return out
	var n := glb.decode_u32(12)
	if n <= 0 or 20 + n > glb.size():
		return out
	var text := glb.slice(20, 20 + n).get_string_from_utf8()
	var seen := {}
	var at := text.find("material_")
	while at >= 0:
		var e := at + 9
		while e < text.length() and text.unicode_at(e) >= 48 and text.unicode_at(e) <= 57:
			e += 1
		var id := int(text.substr(at + 9, e - at - 9))
		if id > 0 and not seen.has(id):
			seen[id] = true
			out.append(id)
		at = text.find("material_", e)
	return out


# The surface of a liquid (a height field of a marker of type 9; water.gdshader): its material's colours, depths and waves.
# `kept`: a load's made materials ("water:<id>"). Null when the material is not one of a liquid. Runs on the worker.
static func water_material(storage, id: int, kept: Dictionary) -> ShaderMaterial:
	var key := "water:%d" % id
	if kept.has(key):
		return kept[key]
	var m := _material(storage, id) if id > 0 and Rules.flag("water.by_material", true) else {}
	if m.is_empty() or not _shader_name(m).contains("water"):
		kept[key] = null
		return null
	var v := shader_defaults(storage, m)
	v.merge(_values(m), true)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://viewer/water.gdshader")
	for pair in [["bumps_a", 3], ["bumps_b", 47]]:
		var tex := _slot_texture(storage, _tex(m, pair[1]))
		if tex != null:
			mat.set_shader_parameter(pair[0], tex)
	var all := _three(v.get("water translucency"), Vector3(0.6, 0.6, 0.6))
	mat.set_shader_parameter("shallow_through", _three(v.get("Water Albedo - Shallow Water Translucency"), all))
	mat.set_shader_parameter("deep_through", _three(v.get("Water Albedo - Deep Water Translucency"), all))
	# (the plain water shader has no colours of its own: then nothing covers what lies under it)
	if v.has("Water Albedo - Deep Color Override"):
		mat.set_shader_parameter("shallow_color", _three(v.get("Water Albedo - Shallow Color Override"), Vector3.ZERO))
		mat.set_shader_parameter("deep_color", _three(v.get("Water Albedo - Deep Color Override"), Vector3.ZERO))
		mat.set_shader_parameter("shallow_blend", clampf(float(v.get("Water Albedo - Shallow Blend", 0.0)), 0.0, 1.0))
		mat.set_shader_parameter("deep_blend", clampf(float(v.get("Water Albedo - Deep Blend", 0.0)), 0.0, 1.0))
		mat.set_shader_parameter("shallow_depth", float(v.get("Water Albedo - Shallow Depth", 0.0)))
		mat.set_shader_parameter("deep_depth", float(v.get("Water Albedo - Deep Depth", 1.0)))
	mat.set_shader_parameter("edge", float(v.get("Env Soft Alpha Distance", 0.33)))
	mat.set_shader_parameter("edge_power", float(v.get("Env Soft Alpha Power", 1.0)))
	var speed := float(v.get("flow speed", 0.05))
	mat.set_shader_parameter("speed_a", speed)
	mat.set_shader_parameter("speed_b", speed * float(v.get("normal 1 speed multiplier", 1.0)))
	mat.set_shader_parameter("repeat_m", Rules.num("water.repeat", 4.0))
	mat.set_shader_parameter("bump", Rules.num("water.bump", 0.35))
	mat.set_shader_parameter("rough", Rules.num("water.roughness", 0.12))
	# its own picture of roughness (slot 115): with the one value the sun and the sky's light stood as two hard spots on the bog
	var rough_tex: ImageTexture = _slot_texture(storage, _tex(m, 115)) if float(v.get("Env Static Use Roughness Texture", 0.0)) > 0.5 else null
	if rough_tex != null:
		mat.set_shader_parameter("rough_tex", rough_tex)
		mat.set_shader_parameter("rough_by_tex", true)
	mat.set_shader_parameter("color_gain", Rules.num("water.color", 0.45))
	for pair in [["foam_a", 1], ["foam_b", 11], ["foam_a_rough", 62], ["foam_b_rough", 112]]:
		var tex := _slot_texture(storage, _tex(m, pair[1]))
		if tex != null:
			mat.set_shader_parameter(pair[0], tex)
	mat.set_shader_parameter("foam_gain", Rules.num("water.foam", 1.0))
	if float(v.get("Env Use Foam Spec Reflectance", 0.0)) > 0.5:
		mat.set_shader_parameter("foam_shine", Vector2(float(v.get("Env Water Foam 1 Spec Reflectance", 1.0)), float(v.get("Env Water Foam 2 Spec Reflectance", 1.0))))
	kept[key] = mat
	return mat


# A block of haze (vfx_volume.gdshader): what its material says, {} when it is no such material. Plain values, to be kept
# on the disk. Without it the mage halls stood full of solid grey boxes.
static func volume_data(storage, id: int) -> Dictionary:
	var m := _material(storage, id)
	if m.is_empty() or not _shader_name(m).contains("volumetric_gradient_mesh"):
		return {}
	var v := shader_defaults(storage, m)
	v.merge(_values(m), true)
	var two := func(part: String, power: String) -> Vector2:
		return Vector2(float(v.get(part + " Contribution", 0.0)), float(v.get(power, 1.0)))
	return {"color": _three(v.get("color"), Vector3.ONE), "glow": float(v.get("emissive multiplier", 1.0)),
		"brightness": float(v.get("Alpha Brightness Global", 1.0)), "soft_distance": float(v.get("Alpha Soft Distance", 1.0)),
		"depth_fade": two.call("Depth-Fade", "Depth-Fade Power"), "fresnel": two.call("Fresnel", "Fresnel-Power"),
		"along_x": two.call("X-Alpha", "X-Alpha Power"), "along_y": two.call("Y-Alpha", "Y-Alpha Power"),
		"along_z": two.call("Z-Alpha", "Z-Alpha Power")}


static func volume_material(data: Dictionary, box: AABB) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://viewer/vfx_volume.gdshader")
	for k in data:
		mat.set_shader_parameter(k, data[k])
	mat.set_shader_parameter("low", box.position)
	mat.set_shader_parameter("size", box.size)
	mat.set_shader_parameter("gain", Rules.num("effects.volume_alpha", 1.0))
	return mat


static func _three(v, d: Vector3) -> Vector3:
	return Vector3(float(v[0]), float(v[1]), float(v[2])) if v is Array and (v as Array).size() >= 3 else d
