# A body that puts on a look with a material laid over its own (ptAppearanceMaterials[].ptSOAs[].snoOverrideMaterial, docs/07_appearances.md
# A7d): the skin that is burnt, eaten or torn off it as it dies, the light that goes out in its eyes, a beast that fades in or out.
#
# The model's material says what is laid over it (model_export.cpp: its extras "sw_over", kept by glb_blocks.gd as the meta below). begin()
# gives those meshes laid_over.gdshader in place of it, and this node counts their time from then on: it ends when nothing changes any more.
# HYPOTHESIS: the material's time is flDuration from the moment the look is put on, and what it ends with stays (dwFlags 0x800: again).
# What dissolves needs no second model: the same look switches on the flesh or the bones that lie under it.
extends Node

const Rules = preload("res://viewer/rules.gd")
const META := "sw_over"
const ROWS := 6
const CHANNELS := [Vector4(1, 0, 0, 0), Vector4(0, 1, 0, 0), Vector4(0, 0, 1, 0), Vector4(0, 0, 0, 1)]

static var _two_sided: Shader = null

var _meshes: Array[MeshInstance3D] = []
var _age := 0.0
var _ends := 0.0       # s: INF while one goes round


## The time of the materials laid over the meshes of `meshes` begins now; `parent` keeps the count. Null when there are none.
static func begin(parent: Node, meshes: Array) -> Node:
	if parent == null or not Rules.flag("effects.laid_over", true):
		return null
	var mine: Array[MeshInstance3D] = []
	var ends := 0.0
	for m in meshes:
		var mi := m as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var has := false
		for i in mi.mesh.get_surface_count():
			var own := mi.get_active_material(i) as BaseMaterial3D
			if own == null or not own.has_meta(META):
				continue
			var o: Dictionary = own.get_meta(META)
			mi.set_surface_override_material(i, _material(own, o))
			has = true
			ends = INF if int(o.again) != 0 and int(o.steps) > 2 else maxf(ends, float(o.seconds))
		if has:
			mine.append(mi)
	if mine.is_empty():
		return null
	var n = load("res://viewer/laid_over.gd").new()
	n.name = "laid_over"
	n._meshes = mine
	n._ends = ends
	parent.add_child(n)
	n.step(0.0)
	return n


func _process(dt: float) -> void:
	step(dt)


func step(dt: float) -> void:
	_age += dt
	var any := false
	for m in _meshes:
		if is_instance_valid(m):
			any = true
			m.set_instance_shader_parameter("age", _age)
	if not any or _age >= _ends:
		queue_free()


# The shader's material that stands for `own`: one for all that wear it.
static func _material(own: BaseMaterial3D, o: Dictionary) -> ShaderMaterial:
	if own.has_meta(META + "_made"):
		return own.get_meta(META + "_made")
	var m := ShaderMaterial.new()
	m.shader = preload("res://viewer/laid_over.gdshader")
	if own.cull_mode == BaseMaterial3D.CULL_DISABLED:
		if _two_sided == null:
			_two_sided = Shader.new()
			_two_sided.code = m.shader.code.replace("cull_back", "cull_disabled")
		m.shader = _two_sided
	var put := func(n: String, v) -> void:
		if v != null:
			m.set_shader_parameter(n, v)
	put.call("albedo", own.albedo_color)
	put.call("albedo_tex", own.albedo_texture)
	put.call("albedo_scale", Vector2(own.uv1_scale.x, own.uv1_scale.y))
	put.call("cut", own.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR)
	put.call("cut_at", own.alpha_scissor_threshold)
	put.call("has_normal", own.normal_enabled and own.normal_texture != null)
	put.call("normal_tex", own.normal_texture)
	put.call("normal_depth", own.normal_scale)
	put.call("rough", own.roughness)
	put.call("rough_tex", own.roughness_texture)
	put.call("rough_channel", CHANNELS[mini(int(own.roughness_texture_channel), 3)])
	put.call("metal", own.metallic)
	put.call("metal_tex", own.metallic_texture)
	put.call("metal_channel", CHANNELS[mini(int(own.metallic_texture_channel), 3)])
	put.call("ao_tex", own.ao_texture if own.ao_enabled else null)
	put.call("has_light", own.emission_enabled and own.emission_texture != null)
	put.call("light_tex", own.emission_texture)
	put.call("light_energy", own.emission_energy_multiplier)
	put.call("light_scale", _pair(o.get("light_scale")))
	var steps := int(o.steps)
	put.call("curves", ImageTexture.create_from_image(Image.create_from_data(steps, ROWS, false, Image.FORMAT_RGBAF, PackedFloat32Array(o.rows).to_byte_array())))
	put.call("steps", float(steps))
	put.call("seconds", float(o.seconds))
	put.call("again", int(o.again) != 0)
	put.call("dissolves", int(o.dissolves))
	put.call("by_place", int(o.by_place) != 0)
	put.call("place_repeats", Rules.num("effects.laid_over_repeats", 1.0))
	put.call("mask_tex", o.get("mask_tex"))
	put.call("mask_scale", _pair(o.get("mask_scale")))
	put.call("mask_srgb", int(o.get("mask_srgb", 0)) != 0)
	put.call("noise_srgb", int(o.get("noise_srgb", 0)) != 0)
	put.call("noise_tex", o.get("noise_tex"))
	put.call("noise_scale", _pair(o.get("noise_scale")))
	own.set_meta(META + "_made", m)
	return m


static func _pair(v) -> Vector2:
	return Vector2(float(v[0]), float(v[1])) if v is Array and (v as Array).size() >= 2 else Vector2.ONE
