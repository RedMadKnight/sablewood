# A strip drawn anew each frame, for trails (trails.gd) and ropes (ropes.gd): a ribbon or a tube along a line, with the picture of
# a material of the game's vfx_ropeOrTrail_... shaders (vfx_strip.gdshader, where its reading and what of it is a HYPOTHESIS stands).
# From the material (group 57): ptMatTexList[] slots 11 (colour), 12 (mask), 94 (dissolve mask), 97 and 98 (noises), 105 (UV
#   distortion), each with ptTexAnim[0]'s scale and scroll; the values named in VALUES below, those left out from the shader's own
#   record (storage.shader_defaults); mat.nSortPri: the order among see-through things.
# By the shader's name: "_lit_" takes the scene's light; "_gbuffer_" is solid, cut at "Alpha Test Threshold"; one of "motionblur"
#   alone (11 materials) has no picture and is not drawn.
# HYPOTHESIS: an empty slot 11 is white, the colour then the strip's own (TWB_1080_smokeRope: noises alone, a rope of smoke).
# OURS: a solid one is cut at effects.strip_cut at least ("Alpha Test Threshold" is 0 in nearly all of them).
# NOT READ: slots 14, 16 (motion blur), 47 (normal), 81, 86, 112 (occlusion, glow, roughness pictures), 88, 99, 108 (a few each), the
#   recolouring by dyes, "Alpha 2 Soft Distance", "Fresnel ... Color", ptTexAnim's frames and pins.
extends MeshInstance3D

const Rules = preload("res://viewer/rules.gd")
const IgcMaterials = preload("res://viewer/igc_materials.gd")
const Curves = preload("res://viewer/effect_curves.gd")
const SHADER := preload("res://viewer/vfx_strip.gdshader")
const PICTURES := {"gradient": 11, "mask": 12, "dissolve": 94, "noise1": 97, "noise2": 98, "distort": 105}
const VALUES := {"gradient_metre": "Per Meter UV - Color 1", "mask_metre": "Per Meter UV - Alpha1", "dissolve_metre": "Per Meter UV - Dissolve Mask",
	"noise1_metre": "Per Meter UV - Noise 1", "noise2_metre": "Per Meter UV - Noise 2", "distort_metre": "Per Meter UV - UV Distortion 1",
	"distort_colour": "UV Distortion Color Strength", "distort_shape": "UV Distortion Shape Strength", "distort_dissolve": "UV Distortion Dissolve Strength",
	"distort_noise1": "UV Distortion Noise1 Strength", "distort_noise2": "UV Distortion Noise2 Strength",
	"white1": "Noise 1 - Alpha lerp to white", "white2": "Noise 2 - Alpha lerp to white", "times1": "Noise 1 - Alpha Multiply", "times2": "Noise 2 - Alpha Multiply",
	"alpha_brightness": "Alpha Brightness Global", "alpha_noise": "Alpha Noise Multiplier", "shape_noise": "Alpha Shape-Noise Multiplier",
	"color_intensity": "Color Intensity", "saturation": "Color Saturation", "dissolve_power": "Alpha Dissolve Power Max", "dissolve_harsh": "Alpha Dissolve Harshness",
	"dissolve_colour": "Color Dissolve Influence", "soft": "Alpha Soft Distance", "edge_slope": "Fresnel Slope", "roughness": "Roughness",
	"metalness": "Metalness", "cut": "Alpha Test Threshold"}

static var _shaders := {}            # "<lit><solid>" -> Shader
static var _made := {}               # material -> ShaderMaterial (the main thread's)

var _mesh := ArrayMesh.new()


# ---- the material ----

## What material `id` says (the worker): {id, pictures: {name: Image}, values, lit, solid, order}; {} when it cannot be drawn.
static func read_look(st, id: int) -> Dictionary:
	var m := Curves.record(st, id)
	if not m.has("tUberMaterial"):
		return {}
	var shader := IgcMaterials._shader_name(m).to_lower()
	if shader.ends_with("_motionblur") and not shader.contains("uber"):
		return {}
	var pictures := {}
	var values := {}
	for p in PICTURES:
		var t := IgcMaterials._tex(m, PICTURES[p])
		var img = _picture(st, t)
		if img != null:
			pictures[p] = img
			values[p + "_xf"] = IgcMaterials._slot_xf(t)
			values[p + "_from"] = IgcMaterials._slot_from(t)
	if not ["gradient", "mask", "noise1", "noise2"].any(func(p): return pictures.has(p)):
		return {}
	var v := IgcMaterials.shader_defaults(st, m)
	v.merge(IgcMaterials._values(m), true)
	for k in VALUES:
		if v.has(VALUES[k]):
			values[k] = float(v[VALUES[k]])
	values["along"] = int(v.get("zSwitch RopeOrTrail Color Method", 0)) == 2
	values["has_distort"] = pictures.has("distort") and int(v.get("zSwitch RopeOrTrail Distortion Method", 0)) != 0
	values["distort_uv"] = float(v.get("UV Distortion Global Strength", 1.0)) * Vector2(float(v.get("UV Distortion 1 U Strength", 1.0)), float(v.get("UV Distortion 1 V Strength", 1.0)))
	values["cut"] = maxf(float(values.get("cut", 0.0)), Rules.num("effects.strip_cut", 0.33))
	if int(v.get("zSwitch RopeOrTrail Noise Method", 1)) != 2:
		pictures.erase("noise2")
	values["ev"] = [float(v.get("Low EV Alpha", 1.0)), float(v.get("High EV Alpha", 1.0))]
	values["edge_power"] = float(v.get("Fresnel Power", 1.0)) if int(v.get("zSwitch RopeOrTrail Fresnel Method", 0)) > 0 else 0.0
	values["edge_inverse"] = float(v.get("Fresnel Inverse", 0.0)) > 0.5
	var xf: Vector4 = values.get("mask_xf", Vector4(1, 1, 0, 0))
	values["mask_ends"] = xf == Vector4(1, 1, 0, 0) and float(values.get("mask_metre", 0.0)) == 0.0
	var mat = m.tUberMaterial.get("mat")
	return {"id": id, "pictures": pictures, "values": values, "lit": shader.contains("_lit"), "solid": shader.contains("gbuffer"),
		"order": int(mat.get("nSortPri", 0)) if mat is Dictionary else 0}


static func _picture(st, t: Dictionary) -> Image:
	var d: Dictionary = st.texture_image(Curves.sno(t.get("snoTex")), 0) if not t.is_empty() else {}
	if not d.has("rgba"):
		return null
	var img := Image.create_from_data(int(d.width), int(d.height), false, Image.FORMAT_RGBA8, d.rgba)
	img.generate_mipmaps()
	return img


## Its material (the main thread), one for all strips of the same record.
static func material_of(look: Dictionary) -> ShaderMaterial:
	if look.is_empty():
		return null
	if _made.has(look.id):
		return _made[look.id]
	var kind := "%s%s" % [look.lit, look.solid]
	if not _shaders.has(kind):
		var sh := Shader.new()
		sh.code = SHADER.code
		if look.lit:
			sh.code = sh.code.replace("cull_disabled, unshaded,", "cull_disabled,")
		if look.solid:
			sh.code = sh.code.replace("//SOLID ", "").replace("depth_draw_never", "depth_draw_opaque")
		_shaders[kind] = sh
	var m := ShaderMaterial.new()
	m.shader = _shaders[kind]
	for p in look.pictures:
		var t := ImageTexture.create_from_image(look.pictures[p])
		m.set_shader_parameter(p, t)
		if p in ["gradient", "mask"]:
			m.set_shader_parameter(p + "_edge", t)
	for k in look.values:
		if k != "ev":
			m.set_shader_parameter(k, look.values[k])
	m.set_shader_parameter("ev_alpha", lerpf(look.values.ev[0], look.values.ev[1], clampf(Rules.num("fight.state_exposure", 0.0), 0.0, 1.0)))
	m.render_priority = clampi(int(look.order), -100, 100)
	_made[look.id] = m
	return m


# ---- the mesh ----

func _init() -> void:
	mesh = _mesh
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 0.5


## Draws the strip through `rows`, from its beginning to its end: {pts: the places across it, color, glow, left (the second alpha), v
## (0 to 1 along it, times its repeats), metre, bend (the distortion's share)}. All rows have as many places as the first.
func lay(rows: Array) -> void:
	_mesh.clear_surfaces()
	if rows.size() < 2 or (rows[0].pts as PackedVector3Array).size() < 2:
		return
	var n: int = (rows[0].pts as PackedVector3Array).size()
	var at := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var colors := PackedColorArray()
	var more := PackedFloat32Array()
	var index := PackedInt32Array()
	for i in rows.size():
		var r: Dictionary = rows[i]
		var next: PackedVector3Array = rows[mini(i + 1, rows.size() - 1)].pts
		var last: PackedVector3Array = rows[maxi(i - 1, 0)].pts
		for k in n:
			at.append(r.pts[k])
			var across: Vector3 = r.pts[mini(k + 1, n - 1)] - r.pts[maxi(k - 1, 0)]
			var normal := across.cross(next[k] - last[k])
			normals.append(normal.normalized() if normal.length_squared() > 1e-12 else Vector3(0, 0, 1))
			uv.append(Vector2(float(k) / (n - 1), r.v))
			colors.append(r.color)
			more.append_array([r.glow, r.left, r.metre, r.bend])
			if i > 0 and k > 0:
				var a := (i - 1) * n + k - 1
				index.append_array([a, a + 1, a + n, a + 1, a + n + 1, a + n])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = at
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_CUSTOM0] = more
	arrays[Mesh.ARRAY_INDEX] = index
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)


## Where the camera stands in the frame this strip is laid in.
func eye() -> Vector3:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	return global_transform.affine_inverse() * cam.global_position if cam != null else Vector3(0, 0, 1000)


## The places across a ribbon at `p` whose line runs `along`: turned to the eye, or lying across `normal`.
static func flat(p: Vector3, along: Vector3, toward: Vector3, half: float, last_side: Vector3) -> Array:
	var side := toward.cross(along)
	side = side.normalized() if side.length_squared() > 1e-10 else last_side
	if side.dot(last_side) < 0.0:      # (a line that turns back on itself does not twist its ribbon)
		side = -side
	return [PackedVector3Array([p - side * half, p + side * half]), side]


## The ring round `p` of a tube of `sides` sides, closed.
static func ring(p: Vector3, along: Vector3, half: float, sides: int, last_side: Vector3) -> Array:
	var a := along.normalized() if along.length_squared() > 1e-10 else Vector3(0, 0, 1)
	var side := last_side - a * last_side.dot(a)
	if side.length_squared() < 1e-6:
		side = a.cross(Vector3(0, 0, 1) if absf(a.z) < 0.9 else Vector3(1, 0, 0))
	side = side.normalized()
	var out := PackedVector3Array()
	for k in sides + 1:
		out.append(p + side.rotated(a, TAU * (k % sides) / sides) * half)
	return [out, side]


## Where the curves `names` of `curves` have keys between the ends: a strip has a row there besides its own (ropes.gd says why).
static func keys_between(curves: Dictionary, names: Array) -> Array:
	var out := []
	for n in names:
		for k in (curves.get(n, {}) as Dictionary).get("keys", []):
			var u := snappedf(float(k[0]), 0.02)
			if u > 0.0 and u < 1.0 and not out.has(u):
				out.append(u)
	return out
