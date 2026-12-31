extends RefCounted
# The darkened rim of the picture, by the weather: tColorCorrection.hOptionalColorCorrectionParamsFields has pathVignetteIntensity
# (0 to 3, mostly 1 to 2), pathVignetteColor, pathVignetteSmoothness (0.5 to 5, mostly 2.5; curves by the time of day),
# vecVignetteCenter and vecVignetteAspectRatioScale. HYPOTHESIS, how they go together (vignette.gdshader): what is left of the
# picture is (1 - r2) ^ smoothness, r the distance from the centre in shares of the picture x the scale x the intensity: the two
# ranges are those of the vignette many engines share. FracturedPeaks_physical (centre 0.5, 0.3, scale 0.5, 1.95 by night, 1.4 by
# day) then keeps 0.2 of the picture at the middle of the lower rim by night and 0.5 by day.
# OURS: smoothness 1 where no record of the weather or its parents gives one, and the rule picture.vignette, the share laid on.

const Rules = preload("res://viewer/rules.gd")
const Shade = preload("res://viewer/vignette.gdshader")


# What a weather's whole record says at `tod`; {} for none. `sample` is weather.gd's.
static func read(r: Dictionary, tod: float, sample: Callable) -> Dictionary:
	var cc = r.get("tColorCorrection")
	var f = cc.get("hOptionalColorCorrectionParamsFields") if cc is Dictionary else null
	if not (f is Dictionary):
		return {}
	var i := float(sample.call(f.get("pathVignetteIntensity"), tod, 0.0))
	if i <= 0.0:
		return {}
	var c = sample.call(f.get("pathVignetteColor"), tod)
	return {"intensity": i, "smoothness": float(sample.call(f.get("pathVignetteSmoothness"), tod, 1.0)),
		"tint": Color8(int(c[0]), int(c[1]), int(c[2])) if c is Array and c.size() >= 3 else Color.BLACK,
		"centre": _two(f.get("vecVignetteCenter"), Vector2(0.5, 0.5)), "shape": _two(f.get("vecVignetteAspectRatioScale"), Vector2.ONE)}


static func _two(v, instead: Vector2) -> Vector2:
	return Vector2(float(v[0]), float(v[1])) if v is Array and v.size() >= 2 else instead


# Lays it over the picture of `viewport`, under whatever else is drawn there; {} takes it off.
static func lay(viewport: Node, w: Dictionary) -> void:
	if viewport == null or not is_instance_valid(viewport):
		return
	var share := Rules.num("picture.vignette", 1.0)
	var layer: CanvasLayer = viewport.get_node_or_null("Vignette")
	if w.is_empty() or share <= 0.0:
		if layer != null:
			layer.visible = false
		return
	if layer == null:
		layer = CanvasLayer.new()
		layer.name = "Vignette"
		layer.layer = -100
		var rect := ColorRect.new()
		rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.material = ShaderMaterial.new()
		(rect.material as ShaderMaterial).shader = Shade
		layer.add_child(rect)
		viewport.add_child(layer)
	layer.visible = true
	var m: ShaderMaterial = (layer.get_child(0) as ColorRect).material
	m.set_shader_parameter("share", share)
	m.set_shader_parameter("tint", Vector3(w.tint.r, w.tint.g, w.tint.b))
	for k in ["intensity", "smoothness", "centre", "shape"]:
		m.set_shader_parameter(k, w[k])
