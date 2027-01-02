# What a marker lays over the materials of the thing it puts down (docs/09_world.md W3x): ptRunTimeMaterialValues of MarkerActorData,
# MarkerEffectGroupData, MarkerDecalData and of a prefab's tPrefabData. By the value's name (a MaterialValue, group 81, is a name and
# nothing else): a number or four, or a curve, and eLightGroup.
#
# HYPOTHESIS: a laid value stands in the place of the material's own of that name (the lists are of the very type the materials
# have); a curve of nScalarFunction 8 goes by the hour; and a value with an eLightGroup takes what the weather in force says of that
# group in pathMaterialOverrideColor (841 of the 989 that have a group are plain white, and the weathers' fields are named so).
#
# Of the names those are used whose part in the picture is known: the colours and brightnesses below. What the others do is in the
# shaders' compiled code.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const IgcMat = preload("res://viewer/igc_materials.gd")
const Reading = preload("res://viewer/reading.gd")
const Plants = preload("res://viewer/plants.gd")

static var ON: bool = Rules.flag("materials.laid_values", true)
# Ours (rule materials.laid_most): a laid value makes a thing no more than so many times brighter or denser than its own does:
# ours are drawn brighter than their records say where those are dark (scenes.gd _sprite_material).
static var MOST: float = Rules.num("materials.laid_most", 4.0)
const DAY_STEP := 0.002      # ours, of a day: as the lights' (lamps.gd)
const WAITS := 20.0          # ours, s: how long a thing waits for its own material to be known (scenes.gd _vat_step)
const STEP_US := 1000        # ours: what a frame has for it

const TINT := "Color Global Tint"
const ALPHA := "Alpha Brightness Global"
const GLOWS := ["emissive multiplier", "Emissive", "Emissive Texture Multiplier", "Env Emissive Multiplier"]


# Those of them that are drawn on a model (dressed): of the 3,600 markers of things 2,100 say nothing but a wetness.
const DRAWN := [TINT, ALPHA, "emissive multiplier", "Emissive", "Emissive Texture Multiplier", "Env Emissive Multiplier", "color", "color tint", "Color Intensity",
	"alpha multiplier", "Env Albedo Brightness", "HSV_HueShift", "HSV_Saturation", "HSV_Value", "Ghost_Color", "ramp_color_low", "ramp_color_hi",
	"NPC Ghost Hue Shift", "NPC Ghost Saturation Shift", "NPC Ghost Value Shift"]
static func drawn(laid: Dictionary) -> Dictionary:
	var out := {}
	for k in laid:
		if String(k).lstrip("_") in DRAWN:
			out[k] = laid[k]
	return out


# ---- the values now

# The laid ones as plain values, {name: float or Vector4}, at the hour `tod` (below 0: none) under the weather's `groups` (weather.gd).
static func now(laid: Dictionary, tod := -1.0, groups := {}) -> Dictionary:
	var out := {}
	for k in laid:
		var x: Dictionary = laid[k]
		var v = x.value
		if x.has("times"):
			v = _at(x.times, x["values"], _hour(x.times, tod) if x.get("by_day", false) and tod >= 0.0 else 0.0)
		var g: Dictionary = groups.get(int(x.get("group", 0)), {})
		if g.has("material") and v is Vector4:
			var c: Color = (g.material as Color).srgb_to_linear()
			v = Vector4(c.r, c.g, c.b, v.w)
		out[String(k).lstrip("_")] = v
	return out


static func changes(laid: Dictionary) -> bool:
	return laid.values().any(func(x): return x.get("by_day", false) and x.has("times") or int(x.get("group", 0)) > 0)


# As the lights' curves are read (lamps.gd day_time).
static func _hour(times: PackedFloat32Array, tod: float) -> float:
	return load("res://viewer/lamps.gd").day_time(times[-1], tod)


static func _at(times: PackedFloat32Array, values: Array, t: float):
	for i in times.size():
		if t <= times[i]:
			return values[0] if i == 0 else lerp(values[i - 1], values[i], (t - times[i - 1]) / maxf(times[i] - times[i - 1], 1e-5))
	return values[-1]


static func _rgb(v, other := Vector3.ONE) -> Vector3:
	if v is Vector4:
		return Vector3(v.x, v.y, v.z)
	return Vector3(float(v[0]), float(v[1]), float(v[2])) if v is Array and (v as Array).size() >= 3 else other


static func _top(v: Vector3) -> float:
	return maxf(v.x, maxf(v.y, v.z))


# How many times `name` is more than the material's own.
static func share(own: Dictionary, values: Dictionary, name: String) -> float:
	if not values.has(name) or not (values[name] is float):
		return 1.0
	var had = own.get(name, 1.0)
	return clampf(float(values[name]) / maxf(float(had) if had is float or had is int else 1.0, 0.001), 0.0, MOST)


# ---- a picture of an effect (a billboard: scenes.gd _emitter)

# What its colour is multiplied by. Its own "Color Global Tint" is not drawn there, its own brightness is ours to begin with: so the laid
# tint gives the hue, and is as much brighter or darker as it is than its own.
static func of_sprite(own: Dictionary, v: Dictionary, adds: bool) -> Color:
	var c := Vector3.ONE
	for name in [TINT, "color tint"]:
		if v.get(name) is Vector4:
			c *= _rgb(v[name]) / maxf(_top(_rgb(own.get(name))), 1.0 / MOST)
	c *= share(own, v, "Color Intensity")
	if adds:      # (one that covers has the sun's light besides, which its glow says nothing of)
		for name in GLOWS:
			c *= share(own, v, name)
	var a := share(own, v, ALPHA)
	# in the dark and in bright light: which, as state_looks.gd _tint
	var ev := clampf(Rules.num("fight.state_exposure", 0.0), 0.0, 1.0)
	a *= lerpf(share(own, v, "Low EV Alpha"), share(own, v, "High EV Alpha"), ev)
	return Color(minf(c.x, MOST), minf(c.y, MOST), minf(c.z, MOST), a)


# ---- a decal (decals.gd)

# What its picture, of the mean colour `mean`, is multiplied by: by the laid value, else the material's own. HSV_*: HYPOTHESIS: the hue goes
# so many turns on (-0.87 to 0.95), saturation and value by that share (-1: grey; -0.25: a quarter darker). OURS: they turn the mean
# colour, and the whole picture with it by one factor: a picture of its own for each would fill the engine's one atlas of decals.
# "Alpha Test Threshold" and "Alpha Test Softness" are not used: how they cut is in compiled code.
static func of_decal(own: Dictionary, v: Dictionary, mean: Color) -> Color:
	var all := own.merged(v, true)
	var c := _rgb(all.get("color tint")) * turned(Vector3(mean.r, mean.g, mean.b), _num(all, "HSV_HueShift"), _num(all, "HSV_Saturation"), _num(all, "HSV_Value"))
	return Color(clampf(c.x, 0.0, MOST), clampf(c.y, 0.0, MOST), clampf(c.z, 0.0, MOST), clampf(_num(all, "Alpha Multipler", 1.0), 0.0, MOST))


static func _num(v: Dictionary, name: String, other := 0.0) -> float:
	return float(v[name]) if v.get(name) is float or v.get(name) is int else other


# The factor of each channel that turns the colour `c` (linear) so far.
static func turned(c: Vector3, hue: float, saturation: float, value: float) -> Vector3:
	if hue == 0.0 and saturation == 0.0 and value == 0.0:
		return Vector3.ONE
	if _top(c) < 0.002:
		return Vector3.ONE * maxf(1.0 + value, 0.0)
	var from := Color(c.x, c.y, c.z)
	var to := Color.from_hsv(fposmod(from.h + hue, 1.0), clampf(from.s * (1.0 + saturation), 0.0, 1.0), from.v)
	return Vector3(to.r / maxf(c.x, 0.002), to.g / maxf(c.y, 0.002), to.b / maxf(c.z, 0.002)) * maxf(1.0 + value, 0.0)


# A picture whose longer side is `side` at most: one of its own smaller levels.
static func smaller(img: Image, side: int) -> Image:
	if img == null or maxi(img.get_width(), img.get_height()) <= side:
		return img
	if not img.has_mipmaps():
		img.generate_mipmaps()
	var k := 0
	while maxi(img.get_width() >> k, img.get_height() >> k) > side and mini(img.get_width() >> (k + 1), img.get_height() >> (k + 1)) >= 4:
		k += 1
	return img if k == 0 else Image.create_from_data(img.get_width() >> k, img.get_height() >> k, true, img.get_format(), img.get_data().slice(img.get_mipmap_offset(k)))


# The mean colour (linear) of what is seen of a picture: of a small level of it.
static func mean_of(img: Image) -> Color:
	if img == null:
		return Color.BLACK
	var small: Image = smaller(img, 16)
	if small.is_compressed():
		small = small.duplicate()
		if small.decompress() != OK:
			return Color.BLACK
	var sum := Vector3.ZERO
	var all := 0.0
	for y in range(0, small.get_height(), ceili(small.get_height() / 16.0)):
		for x in range(0, small.get_width(), ceili(small.get_width() / 16.0)):
			var p := small.get_pixel(x, y)
			var l := p.srgb_to_linear()
			sum += Vector3(l.r, l.g, l.b) * p.a
			all += p.a
	return Color(sum.x / all, sum.y / all, sum.z / all) if all > 0.01 else Color.BLACK


# ---- a model's surfaces

# The material `had` with the values over it: a copy; null where none of them is drawn on it.
static func dressed(had: Material, rec: Dictionary, v: Dictionary) -> Material:
	if had != null and had.has_meta("plant_of"):      # a plant's, in the shader of the wind: its own material with the values over it, and then that shader
		var laid := dressed(had.get_meta("plant_of"), rec, v)
		return Plants.over(laid, had.get_meta("plant")[0], had.get_meta("plant")[1]) if laid is BaseMaterial3D else null
	var own: Dictionary = rec.own
	var glow := 1.0
	for name in GLOWS:
		glow *= share(own, v, name)
	var tint := Vector3.ONE
	if v.get(TINT) is Vector4:      # (its own is in the model's colour)
		tint *= _over(_rgb(v[TINT]), _rgb(own.get(TINT)))
	if had is ShaderMaterial:
		var m := had.duplicate() as ShaderMaterial
		var n := 0
		for p in [["tint", TINT], ["ghost_color", "Ghost_Color"], ["low", "ramp_color_low"], ["high", "ramp_color_hi"]]:
			var was = m.get_shader_parameter(p[0])
			if was != null and v.get(p[1]) is Vector4:
				m.set_shader_parameter(p[0], v[p[1]] if was is Vector4 else _rgb(v[p[1]]))
				n += 1
		for p in [["alpha_brightness", share(own, v, ALPHA)], ["strength", share(own, v, ALPHA)], ["alpha_multiplier", share(own, v, "alpha multiplier")],
				["color_intensity", share(own, v, "Color Intensity")], ["intensity", share(own, v, "Color Intensity")], ["glow", glow], ["brightness", glow]]:
			var was = m.get_shader_parameter(p[0])
			if was is float and float(p[1]) != 1.0:
				m.set_shader_parameter(p[0], float(was) * float(p[1]))
				n += 1
		var turn := [_num(v, "NPC Ghost Hue Shift"), _num(v, "NPC Ghost Saturation Shift"), _num(v, "NPC Ghost Value Shift")]
		if turn.any(func(x): return x != 0.0):      # HYPOTHESIS: as HSV_*, on the ghost's three colours
			for p in ["ghost_color", "low", "high"]:
				var was = m.get_shader_parameter(p)
				if was is Vector4:
					var c := _rgb(was) * turned(_rgb(was), turn[0], turn[1], turn[2])
					m.set_shader_parameter(p, Vector4(c.x, c.y, c.z, was.w))
					n += 1
		return m if n > 0 else null
	if not (had is BaseMaterial3D):
		return null
	var b := had as BaseMaterial3D
	# "color" is the colour where there is no picture of one, and over a body's (model_export.cpp)
	if v.get("color") is Vector4 and (b.albedo_texture == null or String(rec.shader).begins_with("actor_")):
		tint *= _over(_rgb(v.color), _rgb(own.get("color")))
	if v.get("color tint") is Vector4:      # (this and the next are read for no model: the laid one stands for itself)
		tint *= _rgb(v["color tint"])
	tint *= maxf(_num(v, "Env Albedo Brightness", 1.0), 0.0)
	var hsv := [_num(v, "HSV_HueShift"), _num(v, "HSV_Saturation"), _num(v, "HSV_Value")]
	if hsv.any(func(x): return x != 0.0):
		var c := b.albedo_color.srgb_to_linear()
		if b.albedo_texture != null:
			if not b.albedo_texture.has_meta("mean"):
				b.albedo_texture.set_meta("mean", mean_of(b.albedo_texture.get_image()))
			var mean: Color = b.albedo_texture.get_meta("mean")
			c = Color(c.r * mean.r, c.g * mean.g, c.b * mean.b)
		tint *= turned(Vector3(c.r, c.g, c.b), hsv[0], hsv[1], hsv[2])
	var thin := share(own, v, ALPHA) if b.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA else 1.0
	if tint.is_equal_approx(Vector3.ONE) and thin == 1.0 and (glow == 1.0 or not b.emission_enabled):
		return null
	b = b.duplicate()
	var l := b.albedo_color.srgb_to_linear()
	var to := Color(minf(l.r * tint.x, MOST), minf(l.g * tint.y, MOST), minf(l.b * tint.z, MOST)).linear_to_srgb()
	b.albedo_color = Color(to.r, to.g, to.b, clampf(b.albedo_color.a * thin, 0.0, 1.0))
	if b.emission_enabled:
		b.emission_energy_multiplier *= glow
	return b


static func _over(a: Vector3, had: Vector3) -> Vector3:
	var out := Vector3.ONE
	for k in 3:
		out[k] = clampf(a[k] / maxf(had[k], 0.01), 0.0, MOST)
	return out


# The material's own values and its shader's name, kept; {} where it may not be read now.
static var _own := {}
static func own_of(storage, id: int) -> Dictionary:
	if not _own.has(id):
		if storage == null or not Reading.may():
			return {}
		var m := IgcMat._material(storage, id)
		var v := {}
		if not m.is_empty():
			v = IgcMat.shader_defaults(storage, m)
			v.merge(IgcMat._values(m), true)
		_own[id] = {"own": v, "shader": IgcMat._shader_name(m) if not m.is_empty() else ""}
	return _own[id]


# ---- those of a scene (scenes.gd)

var tod := -1.0
var groups := {}
var laid_on := 0             # surfaces (the check)
var _wait := []              # [{node, laid, since, ready}]
var _turning := []           # of those dressed, whose values change: [{node, laid, surfaces: the materials before}]
var _sprites := []           # [{node, laid, own, adds}] the same of the pictures
var _again := false


# A thing put down: `ready`: its materials are all there.
func add(node: Node, all: Dictionary, ready := false) -> void:
	var laid := drawn(all) if ON else {}
	if ON and not laid.is_empty():
		_wait.append({"node": node, "laid": laid, "since": Time.get_ticks_msec(), "ready": ready})
		node.set_meta("laid_again", _again_for.bind(node, laid))


# What an actor put on since (ambient.gd: its parts, a ghost's surfaces) has them as well.
func _again_for(node: Node, laid: Dictionary) -> void:
	for n in node.find_children("*", "GeometryInstance3D", true, false):
		n.remove_meta("laid")
	_wait.append({"node": node, "laid": laid, "since": Time.get_ticks_msec(), "ready": false})


func sprite(node: CPUParticles3D, laid: Dictionary, own: Dictionary, adds: bool) -> void:
	if not ON or laid.is_empty():
		return
	node.color = of_sprite(own, now(laid, tod, groups), adds)
	if changes(laid):
		_sprites.append({"node": node, "laid": laid, "own": own, "adds": adds})


# Weather.apply: the hour (below 0 in a film: as it was) and what the weather says of the light groups.
func set_weather(p_tod: float, p_groups: Dictionary) -> void:
	if p_tod < 0.0 or absf(p_tod - tod) < DAY_STEP and p_groups == groups:
		return
	tod = p_tod
	groups = p_groups
	_sprites = _sprites.filter(func(e): return is_instance_valid(e.node))
	for e in _sprites:
		(e.node as CPUParticles3D).color = of_sprite(e.own, now(e.laid, tod, groups), e.adds)
	_again = true


# Each frame: the surfaces of those that came, once what they wear is known (`known`: material -> its kind, scenes.gd _vat_ids).
func step(storage, known: Dictionary) -> void:
	if _again and _wait.is_empty():
		_again = false
		_turning = _turning.filter(func(e): return is_instance_valid(e.node))
		for e in _turning:
			_dress(storage, e.node, e.laid, e.surfaces, {}, true)
	var until := Time.get_ticks_usec() + STEP_US
	var left := []
	while not _wait.is_empty() and Time.get_ticks_usec() < until:
		var e: Dictionary = _wait.pop_back()
		if not is_instance_valid(e.node):
			continue
		var late: bool = e.ready or Time.get_ticks_msec() - int(e.since) > WAITS * 1000.0
		var meshes: Array = (e.node as Node).find_children("*", "GeometryInstance3D", true, false)
		meshes.append(e.node)
		var rest := []
		for n in meshes:
			if (n is MeshInstance3D or n is MultiMeshInstance3D) and not _dress(storage, n, e.laid, [], known, late):
				rest.append(n)
		if not rest.is_empty():
			left.append(e)
	_wait = left + _wait      # (the next frame begins with others)


static func _mesh(n: Node) -> Mesh:
	return (n as MeshInstance3D).mesh if n is MeshInstance3D else (n as MultiMeshInstance3D).multimesh.mesh if n is MultiMeshInstance3D and n.multimesh != null else null


# One mesh node; false: it waits.
func _dress(storage, n: GeometryInstance3D, laid: Dictionary, before: Array, known: Dictionary, late: bool) -> bool:
	var mesh := _mesh(n)
	if mesh == null or (before.is_empty() and n.has_meta("laid")):
		return true
	var own := []      # of each surface its material, and what its record says
	for i in mesh.get_surface_count():
		var had: Material = before[i] if not before.is_empty() else null
		if not before.is_empty() and had == null:
			own.append(null)
			continue
		if had == null and n is MeshInstance3D:
			had = (n as MeshInstance3D).get_surface_override_material(i)
		var plain := mesh.surface_get_material(i)
		var name := ""
		for m in [plain, had]:
			if m != null and m.resource_name.begins_with("material_"):
				name = m.resource_name
				break
		if name == "":
			own.append(null)
			continue
		if before.is_empty() and had != null and had.has_meta("laid_made"):
			own.append(null)
			continue
		var id := int(name.trim_prefix("material_"))
		if not late and (not known.has(id) or int(known[id]) > 0 and not (had is ShaderMaterial or plain is ShaderMaterial)):
			return false
		var rec := own_of(storage, id)
		if rec.is_empty():
			return false
		own.append([had if had != null else plain, rec])
	n.set_meta("laid", true)
	var v := now(laid, tod, groups)
	var key := hash(v)
	var copy: Mesh = null
	for i in own.size():
		if own[i] == null:
			continue
		var from: Material = own[i][0]
		var kept := "laid_%d" % key
		if not from.has_meta(kept):
			var made := dressed(from, own[i][1], v)
			if made != null:
				made.set_meta("laid_made", true)
			if not changes(laid):
				from.set_meta(kept, made if made != null else false)
			own[i].append(made)
		else:
			own[i].append(from.get_meta(kept) if from.get_meta(kept) is Material else null)
		var to: Material = own[i][2] if own[i][2] != null else (own[i][0] if not before.is_empty() else null)
		if to == null:
			continue
		laid_on += 1
		if n is MeshInstance3D:
			(n as MeshInstance3D).set_surface_override_material(i, to)
		else:
			if copy == null:
				copy = mesh.duplicate()
			copy.surface_set_material(i, to)
	if copy != null:
		(n as MultiMeshInstance3D).multimesh.mesh = copy
	if before.is_empty() and changes(laid):
		_turning.append({"node": n, "laid": laid, "surfaces": own.map(func(o): return o[0] if o != null else null)})
	return true


func count() -> Dictionary:
	return {"waiting": _wait.size(), "surfaces": laid_on, "turning": _turning.size(), "sprites": _sprites.size()}


# ---- values by keys, in a film (igc_player.gd)

# EffectGroupMaterialValueKeyData of TriggerEventObjectKeyFrame.arKeys: snoMaterialValue, snoMaterialFilter (that material alone; none in 686 of
# 739) and arKeyItems {flTime, flValue, or rgbaColor where eEffectGroupKeyDataType is 2}. `had`: those the object has already, which a later
# event of the same value takes the place of. HYPOTHESIS: the last key holds till the film ends, as with a place.
static func keys_of(arKeys: Array, t0: float, had := {}) -> Dictionary:
	for k in arKeys:
		if not (k is Dictionary) or not String(k.get("__type", "")).contains("MaterialValueKeyData") or not (k.get("snoMaterialValue") is Dictionary) or (k.get("arKeyItems", []) as Array).is_empty():
			continue
		var only := int(k.snoMaterialFilter.get("sno", 0)) if k.get("snoMaterialFilter") is Dictionary else 0
		var name := String(k.snoMaterialValue.get("name", "")).lstrip("_")
		var times := PackedFloat32Array()
		var all := []
		for i in k.arKeyItems:
			times.append(float(i.get("flTime", 0.0)))
			var c = i.get("rgbaColor")
			if int(k.get("eEffectGroupKeyDataType", 0)) == 2 and c is Array and (c as Array).size() >= 4:
				var l := Color8(int(c[0]), int(c[1]), int(c[2]), int(c[3])).srgb_to_linear()
				all.append(Vector4(l.r, l.g, l.b, l.a))
			else:
				all.append(float(i.get("flValue", 0.0)))
		had["%s:%d" % [name, only]] = {"name": name, "only": only, "t0": t0, "times": times, "values": all}
	return had


# The surfaces under `root` as those keys have them at `t`; how many were laid anew. Nothing is made while the values stand still.
static func play_keys(storage, root: Node, keys: Dictionary, t: float) -> int:
	var v := {}        # which material (0: all) -> its values
	for k in keys.values():
		var x = _at(k.times, k["values"], t - float(k.t0))
		(v.get_or_add(int(k.only), {}) as Dictionary)[k.name] = snappedf(x, 0.01) if x is float else (x as Vector4).snappedf(0.01)
	var is_now := hash(v)
	if not ON or v.is_empty() or root.get_meta("keyed", 0) == is_now:
		return 0
	var n := 0
	var all_known := true
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		if not mi.has_meta("keyed_from"):
			mi.set_meta("keyed_from", range(mi.mesh.get_surface_count()).map(func(i): return mi.get_surface_override_material(i)))
		var before: Array = mi.get_meta("keyed_from")
		for i in mini(before.size(), mi.mesh.get_surface_count()):
			var plain := mi.mesh.surface_get_material(i)
			if plain == null or not plain.resource_name.begins_with("material_"):
				continue
			var id := int(plain.resource_name.trim_prefix("material_"))
			var mine: Dictionary = (v.get(0, {}) as Dictionary).merged(v.get(id, {}), true)
			var rec := own_of(storage, id) if not mine.is_empty() else {}
			if rec.is_empty():
				all_known = all_known and mine.is_empty()
				continue
			var made := dressed(before[i] if before[i] != null else plain, rec, mine)
			mi.set_surface_override_material(i, made if made != null else before[i])
			n += 1 if made != null else 0
	if all_known:
		root.set_meta("keyed", is_now)
	return n


# The film is over: what its keys changed is as before.
static func end_keys(root: Node) -> void:
	root.remove_meta("keyed")
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.has_meta("keyed_from") and mi.mesh != null:
			var before: Array = mi.get_meta("keyed_from")
			for i in mini(before.size(), mi.mesh.get_surface_count()):
				mi.set_surface_override_material(i, before[i])
			mi.remove_meta("keyed_from")
