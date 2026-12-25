# A UI window's VFX material (shader map vfx_ui_glow) as our shader viewer/ui_glow.gdshader:
# reads the MaterialDefinition's textures (by shader slot), their UV motion and its values.
class_name UiGlow
extends RefCounted

const SLOTS := {108: "shape1", 109: "shape2", 97: "noise1", 98: "noise2", 105: "dist1", 106: "dist2", 19: "mask"}

static var _textures := {}  # texture SNO -> [ImageTexture, has alpha]


# A ColorRect filling its parent, drawing material `id`; null when it cannot be read.
static func make(storage, id: int) -> ColorRect:
	var rec = JSON.parse_string(storage.record_json(id))
	if not (rec is Dictionary) or not rec.has("tUberMaterial"):
		return null
	var um: Dictionary = rec.tUberMaterial
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://viewer/ui_glow.gdshader")
	var shape_alpha := Vector2.ONE
	var rot := Vector2.ZERO
	for t in um.get("ptMatTexList", []):
		var slot := int(t.eShaderTex)
		if not SLOTS.has(slot) or t.tMatTex.snoTex == null:
			continue
		var tex := _texture(storage, int(t.tMatTex.snoTex.sno))
		if tex.is_empty():
			continue
		var uname: String = SLOTS[slot]
		mat.set_shader_parameter(uname, tex[0])
		if uname == "mask":
			mat.set_shader_parameter("has_mask", true)
		elif uname.begins_with("shape"):
			shape_alpha[int(uname[-1]) - 1] = 1.0 if tex[1] else 0.0
		else:
			var a: Dictionary = t.tMatTex.ptTexAnim[0]
			var vu = a.get("unk_803e8a7", [0, 0])
			var vv = a.get("unk_42b1708", [0, 0])
			var xf := Vector4(float(a.get("flUScale", 1)), float(a.get("flVScale", 1)), float(vu[0]), float(vv[0]))
			mat.set_shader_parameter(("noise_xf" if uname.begins_with("noise") else "dist_xf") + uname[-1], xf)
			if uname.begins_with("noise"):
				rot[int(uname[-1]) - 1] = float(a.get("aRotationInitial", 0))
	mat.set_shader_parameter("shape_alpha", shape_alpha)
	mat.set_shader_parameter("noise_rot", rot)
	var vals := {}
	for rv in um.get("ptRunTimeMaterialValues", []):
		for k in rv:
			if rv[k] is Array:
				for e in rv[k]:
					var tv: Dictionary = e.get("tValue", {})
					if tv.get("snoMaterialValue") is Dictionary:
						vals[String(tv.snoMaterialValue.name).lstrip("_")] = tv.value
	var two := func(a: String, b: String, d: float) -> Vector2:
		return Vector2(float(vals.get(a, d)), float(vals.get(b, d)))
	mat.set_shader_parameter("layer2", int(vals.get("Layer 2", 0)) == 1)
	mat.set_shader_parameter("uv_scale", two.call("Scale UV 1", "Scale UV 2", 1.0))
	mat.set_shader_parameter("alpha", two.call("Alpha 1", "Alpha 2", 1.0))
	mat.set_shader_parameter("dist_global", two.call("Distortion Map 1 Global Mul", "Distortion Map 2 Global Mul", 0.0))
	mat.set_shader_parameter("dist_noise", two.call("Distortion Map Noise Mul 1", "Distortion Map Noise Mul 2", 0.0))
	mat.set_shader_parameter("dist_mask", two.call("Distortion Map Mask Mul 1", "Distortion Map Mask Mul 2", 0.0))
	mat.set_shader_parameter("noise_color", two.call("Noise Color Contribution 1", "Noise Color Contribution 2", 1.0))
	mat.set_shader_parameter("noise_alpha", two.call("Noise Alpha Contribution 1", "Noise Alpha Contribution 2", 1.0))
	mat.set_shader_parameter("mid_pos", two.call("Gradient Color Mid Pos 1", "Gradient Color Mid Pos 2", 0.5))
	mat.set_shader_parameter("mask_range", two.call("Mask 1 Min", "Mask 1 Max", 0.0) if vals.has("Mask 1 Min") else Vector2(0, 1))
	for n in ["1", "2"]:
		for part in [["bottom", "Gradient Color Bottom "], ["mid", "Gradient Color Mid "], ["top", "Gradient Color Top "]]:
			var c = vals.get(part[1] + n, [1, 1, 1, 1])
			mat.set_shader_parameter(part[0] + n, Vector3(float(c[0]), float(c[1]), float(c[2])))
	var cr := ColorRect.new()
	cr.set_anchors_preset(Control.PRESET_FULL_RECT)
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cr.material = mat
	return cr


# Our own life for the gates loading picture (still in the game): water, the crack, mist
# (viewer/loading_fx.gdshader), with noise textures from the game's files.
static func loading_fx(storage, aspect: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://viewer/loading_fx.gdshader")
	m.set_shader_parameter("aspect", aspect)
	for pair in [["ripple", 440728], ["mist", 40617]]:
		var tx: Array = _texture(storage, int(pair[1]))
		if not tx.is_empty():
			m.set_shader_parameter(pair[0], tx[0])
	return m


static func _texture(storage, id: int) -> Array:
	if _textures.has(id):
		return _textures[id]
	var d: Dictionary = storage.texture_image(id, 0)
	var out := []
	if not d.is_empty():
		var img := Image.create_from_data(int(d.width), int(d.height), false, Image.FORMAT_RGBA8, d.rgba)
		out = [ImageTexture.create_from_image(img), img.detect_alpha() != Image.ALPHA_NONE]
	_textures[id] = out
	return out
