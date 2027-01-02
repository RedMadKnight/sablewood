# Plants in the wind, and plants that bend (docs/09_world.md W7j, W7k).
# From the game: AppearanceDefinition
#   .ptSpeedTreeWind (2,360 of 69,177 appearances: 2,060 of SpeedTreeWind8, 300 of SpeedTreeWind9; of the oldest, SpeedTreeWind, none).
#     What is in its numbers themselves:
#     - each "af..." is a curve of 20 points. Nearly all begin at 0 or little and only rise: the strength of the wind, from none to full.
#     - 8: the curves' ends are the same for a grass of 0.1 m and a tree of 9 m (bend 0.3 and 0.1): shares of the size. 9: they grow with the
#       plant (an oak 2.09 and 1.77, a small plant 0.03) and many are feet made metres (1.829, 3.048): lengths, in metres.
#     HYPOTHESIS, by the fields' names:
#     - sShared moves the whole plant, sBranch (9: sBranch1, sBranch2) what is out from the trunk, sRipple the leaves;
#     - afBend is the lean with the wind; afTurbulence (9: afOscillation) the sway about it; afFrequency, afTurbulenceFrequency (9: afSpeed)
#       turns a second; afFlexibility an angle (its commonest end is a twentieth of pi): how much later the top moves than the root;
#       afPlanar and afDirectional (9) the leaves' move along the wind and across it;
#     - fGlobalHeight: where the trunk's move is whole (it is the top of its box in most); fFullBranchMove: the same for a branch, from the trunk;
#     - f...Independence: how unlike each other two plants, branches, leaves move;
#     - fGust...: gusts a second, how strong, how long (s), how fast they rise and fall against fStrengthResponse (s).
#   .tFoliageSettings (only 11 appearances that are no SpeedTree's have other numbers than all the 66,419: it is for these plants)
#     HYPOTHESIS: a spring: flFrequency its swings a second, flDampingRatio what it loses (1: none back), flRadiusRatio how much of the radius of
#     its bounds a walker touches, flMaxOffsetFactor how far it gives way, flExplosionFactor how much of a blast it takes.
#   ExplosionDefinition.flFoliageScaleFactor: a blast's strength on plants (forces.gd).
# OURS, rules plants.*: wind_full (m/s: the wind at which the curves end: 95 of 100 weathers that have one have no stronger), gust_from, leaf_m,
#   lean_most, bend_share, bend_tall, bend_within, bend_walkers, bend_most, blast_kg, blow_speed, step, and the way the three moves are put together
#   (plant_wind.gdshaderinc), for the branches' own numbers stand in the vertices (formats 29 and 30), which are not read.
# NOT USED: fDirectionResponse (the weather turns slowly itself); fShimmer, fFullRipple, fRefreshSecondary, fBranchStretch, fIsGrass, unk_...,
#   afTurbulence of 9, fWindIndependence, bDo... (they do not lie where the definitions have them; where a part is off its curves are 0);
#   flMinimumImpactThreshold.
# Cost: no node does anything for the wind: the card moves the points. In a frame two numbers are set for all; a surface's own only when
#   the wind has changed by plants.step, some at a time. The shadows are drawn as before (the engine's TIME would have every lamp draw its own anew).
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const Cloth = preload("res://viewer/cloth_modifier.gd")
const Forces = preload("res://viewer/forces.gd")
const WIND_SHADER := preload("res://viewer/plant.gdshader")
const CELL := 2.0             # OURS, m: the squares in which a bed's plants are looked up
const LOOK := 0.1             # OURS, s: how often it is looked for who stands in what
const AGAIN := 8.0            # OURS, m: after how many the batches near him are chosen anew
const AT_ONCE := 16           # OURS: surfaces that get new numbers in a frame
const AFTER := 0.004          # OURS, m: a plant nearer than this to its place, and as slow, rests

static var _lock := Mutex.new()
static var _shaders := {}     # which variant -> Shader
static var _made := []        # surfaces that go by the wind: [WeakRef, terms, turns made, strength they were given]
static var _fresh := []       # of them, those no frame has seen yet
static var _blows := 0.0      # the wind now, m/s
static var _since := 0.0


static func on() -> bool:
	return Rules.flag("plants.wind", true) or Rules.flag("plants.bend", true)


# ---- the record

## What an appearance's record says: {} for all that are no such plant. For the worker.
static func read(text: String) -> Dictionary:
	var w = _part(text, "ptSpeedTreeWind")
	if not (w is Array) or (w as Array).is_empty() or not (w[0] is Dictionary) or not (w[0].get("tParams") is Dictionary):
		return {}
	var p: Dictionary = w[0].tParams
	var nine := String(w[0].get("__type", "")) == "SpeedTreeWind9"
	if not nine and not p.has("sBranch"):
		return {}
	var out := {"nine": nine}
	for k in {"trunk": "sShared", "branch": "sBranch1" if nine else "sBranch", "twig": "sBranch2", "leaf": "sRipple"}.keys():
		var g = p.get({"trunk": "sShared", "branch": "sBranch1" if nine else "sBranch", "twig": "sBranch2", "leaf": "sRipple"}[k])
		if not (g is Dictionary):
			continue
		var names: Array = ["afPlanar", "afDirectional", "afSpeed"] if nine and k == "leaf" else ["afBend", "afOscillation", "afSpeed"] if nine \
				else ["afBend", "afTurbulence", "afTurbulenceFrequency"] if k == "leaf" else ["afBend", "afTurbulence", "afFrequency"]
		out[k] = {"lean": _curve(g.get(names[0])), "sway": _curve(g.get(names[1])), "turns": _curve(g.get(names[2])), "late": _curve(g.get("afFlexibility")),
			"unlike": float(g.get("fIndependence" if nine else "fTurbulenceIndependence", 0.0))}
	var hi = p.get("vBoundingBoxMax")
	var lo = p.get("vBoundingBoxMin")
	if hi is Array and lo is Array and hi.size() == 3 and lo.size() == 3 and absf(float(hi[2])) < 1e6:
		out["top"] = maxf(float(hi[2]), -float(lo[2]))
		out["half"] = maxf(float(hi[0]) - float(lo[0]), float(hi[1]) - float(lo[1])) / 2.0
	if not nine:
		out["tall"] = float(p.get("fGlobalHeight", 0.0))
		out["reach"] = float(p.get("fFullBranchMove", 0.0))
	out["gust"] = [float(p.get("fGustFrequency", 0.0)), maxf(0.0, (float(p.get("fGustStrengthMin", 0.0)) + float(p.get("fGustStrengthMax", 0.0))) / 2.0),
		maxf(0.0, (maxf(0.0, float(p.get("fGustDurationMin", 0.0))) + float(p.get("fGustDurationMax", 0.0))) / 2.0),
		float(p.get("fGustRiseScalar", 1.0)), float(p.get("fGustFallScalar", 1.0)), maxf(0.01, float(p.get("fStrengthResponse", 1.0)))]
	var f = _part(text, "tFoliageSettings")
	var ball = _part(text, "wsBounds")
	if f is Dictionary and ball is Dictionary and ball.get("wpCenter") is Array:
		out["spring"] = {"blast": float(f.get("flExplosionFactor", 1.0)), "swings": float(f.get("flFrequency", 0.0)), "loses": float(f.get("flDampingRatio", 0.0)),
			"gives": float(f.get("flMaxOffsetFactor", 0.0)), "touch": float(f.get("flRadiusRatio", 0.0)) * float(ball.get("wdRadius", 0.0)),
			"middle": Vector3(ball.wpCenter[0], ball.wpCenter[1], ball.wpCenter[2])}
	return out


## The same for the disk: a record that could not be read gives {} and is not kept, one that is no plant says so.
static func kept(text: String) -> Dictionary:
	var d := read(text)
	return {"none": true} if d.is_empty() and not text.is_empty() else d


# One field of the record's text: a whole record is not taken apart for it.
static func _part(text: String, name: String):
	var i := text.find("\"%s\"" % name)
	if i < 0:
		return null
	i = text.find(":", i) + 1
	while i < text.length() and text[i] in " \r\n\t":
		i += 1
	if i >= text.length() or not text[i] in "{[":
		return null
	var open := text[i]
	var shut := "}" if open == "{" else "]"
	var deep := 1
	var j := i + 1
	while deep > 0:
		var a := text.find(shut, j)
		if a < 0:
			return null
		var b := text.find(open, j)
		deep += 1 if b >= 0 and b < a else -1
		j = (b if b >= 0 and b < a else a) + 1
	return JSON.parse_string(text.substr(i, j - i))


static func _curve(v) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if v is Array:
		for x in v:
			var f := float(x) if x != null else 0.0
			out.append(f if is_finite(f) and absf(f) < 1000.0 else 0.0)      # (the leaves' afFlexibility of some 9s holds rubbish)
	return out


## A curve at the wind's strength `s`, 0 to 1.
static func at(c: PackedFloat32Array, s: float) -> float:
	if c.is_empty():
		return 0.0
	var x := clampf(s, 0.0, 1.0) * (c.size() - 1)
	var i := mini(int(x), c.size() - 2) if c.size() > 1 else 0
	return lerpf(c[i], c[mini(i + 1, c.size() - 1)], x - i)


# ---- its numbers for the shader

## The terms at the strength `s`: {name of the uniform: Vector4}; `leaves`: a surface with holes. `lean_most`, `leaf_m`: the rules.
static func terms(d: Dictionary, s: float, leaves: bool, box: AABB) -> Dictionary:
	var top: float = maxf(0.01, float(d.get("top", maxf(box.end.z, -box.position.z))))
	var half: float = maxf(0.05, float(d.get("half", maxf(box.size.x, box.size.y) / 2.0)))
	var tall := maxf(float(d.get("tall", 0.0)), 0.01) if float(d.get("tall", 0.0)) > 0.0 else top
	var reach := maxf(0.05, float(d.get("reach", 0.0))) if float(d.get("reach", 0.0)) > 0.0 else half
	var nine: bool = d.nine
	var most := Rules.num("plants.lean_most", 0.5)
	# 8's are shares of the plant's size, 9's metres
	var unit := {"trunk": [1.0 if nine else tall, most * tall], "branch": [1.0 if nine else half, most * half], "twig": [1.0 if nine else half, most * half],
		"leaf": [1.0 if nine else minf(Rules.num("plants.leaf_m", 0.25), top), Rules.num("plants.leaf_m", 0.25)]}
	var out := {"plant_size": Vector4(tall, reach, top, 1.0 if leaves else 0.0)}
	var turns := Vector4.ZERO
	var n := 0
	for k in ["trunk", "branch", "twig", "leaf"]:
		var g: Dictionary = d.get(k, {})
		var v := Vector4.ZERO
		if not g.is_empty():
			v = Vector4(clampf(at(g.lean, s) * unit[k][0], -unit[k][1], unit[k][1]), clampf(at(g.sway, s) * unit[k][0], -unit[k][1], unit[k][1]),
				at(g.late, s), float(g.unlike))
			turns[n] = at(g.turns, s)
		out["plant_" + k] = v
		n += 1
	out["plant_turns"] = turns
	# A gust: as much more as the curve rises by what the gust adds. HYPOTHESIS: fStrengthResponse is in seconds: of a gust as long as it a
	# plant takes about two thirds.
	var g: Array = d.gust
	var gust := Vector4.ZERO
	if float(g[0]) > 0.0 and float(g[2]) > 0.0 and s > 0.0 and d.has("trunk"):
		var adds: float = float(g[1]) * (1.0 - exp(-float(g[2]) * float(g[3]) / float(g[5]))) * minf(1.0, s * Rules.num("plants.wind_full", 12.0) / maxf(0.1, Rules.num("plants.gust_from", 4.0)))
		var was := maxf(absf(at(d.trunk.lean, s)), absf(at(d.trunk.sway, s)))
		var then := maxf(absf(at(d.trunk.lean, s + adds)), absf(at(d.trunk.sway, s + adds)))
		gust = Vector4(clampf(then / was - 1.0, 0.0, 2.0) if was > 0.0 else 0.0, float(g[0]), minf(float(g[2]), 0.5 / float(g[0])), maxf(0.1, minf(float(g[5]) * float(g[4]), 0.5 / float(g[0]))))
	out["plant_gust"] = gust
	return out


static func strength() -> float:
	return clampf(_blows / maxf(0.1, Rules.num("plants.wind_full", 12.0)), 0.0, 1.0) if Rules.flag("plants.wind", true) else 0.0


# ---- a model's surfaces

const TAKEN := ["resource_name", "transparency", "alpha_scissor_threshold", "cull_mode", "albedo_color", "albedo_texture", "metallic", "metallic_specular", "metallic_texture",
	"metallic_texture_channel", "roughness", "roughness_texture", "roughness_texture_channel", "normal_enabled", "normal_scale", "normal_texture", "ao_enabled",
	"ao_light_affect", "ao_texture", "ao_texture_channel", "emission_enabled", "emission", "emission_energy_multiplier", "emission_operator", "emission_texture", "texture_filter",
	"next_pass"]
static var _plain: StandardMaterial3D = null

## Whether the shader draws all that this material has; else it stays as it is, and the plant still.
static func can(m: Material) -> bool:
	if not (m is StandardMaterial3D) or not (m as BaseMaterial3D).transparency in [BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR] \
			or not (m as BaseMaterial3D).texture_filter in [BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS, BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC]:
		return false
	if _plain == null:
		_plain = StandardMaterial3D.new()
	for p in _plain.get_property_list():
		if p.usage & PROPERTY_USAGE_STORAGE and not p.name in TAKEN and not String(p.name).begins_with("metadata/") and p.name != "script" and m.get(p.name) != _plain.get(p.name):
			return false
	return true


static func _shader(m: BaseMaterial3D) -> Shader:
	var lines := PackedStringArray()
	if m.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
		lines.append("#define PLANT_HOLES")
	if m.normal_enabled and m.normal_texture != null:
		lines.append("#define PLANT_RELIEF")
	if m.ao_enabled and m.ao_texture != null:
		lines.append("#define PLANT_SHADE")
	if m.emission_enabled:
		lines.append("#define PLANT_GLOW " + ("emission.rgb" if m.emission_texture == null else "(emission.rgb * g)" if m.emission_operator == BaseMaterial3D.EMISSION_OP_MULTIPLY else "(emission.rgb + g)"))
	if m.texture_filter == BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC:
		lines.append("#define PLANT_ANISOTROPIC")
	var cull: String = ["cull_back", "cull_front", "cull_disabled"][m.cull_mode]
	return _variant(cull + "\n" + "\n".join(lines), func(): return WIND_SHADER.code.replace("cull_back", cull).replace("// PLANT\n", "\n".join(lines) + "\n"))


static func _variant(key: String, code: Callable) -> Shader:
	_lock.lock()
	if not _shaders.has(key):
		var s := Shader.new()
		s.code = code.call()
		_shaders[key] = s
	var out: Shader = _shaders[key]
	_lock.unlock()
	return out


## The same surface in the shader that moves it.
static func over(m: BaseMaterial3D, d: Dictionary, box: AABB) -> ShaderMaterial:
	var out := ShaderMaterial.new()
	out.shader = _shader(m)
	out.resource_name = m.resource_name
	out.render_priority = m.render_priority
	out.set_shader_parameter("albedo", m.albedo_color)
	out.set_shader_parameter("roughness", m.roughness)
	out.set_shader_parameter("metallic", m.metallic)
	out.set_shader_parameter("specular", m.metallic_specular)
	for t in [["texture_albedo", m.albedo_texture], ["texture_roughness", m.roughness_texture], ["texture_metallic", m.metallic_texture]]:
		if t[1] != null:
			out.set_shader_parameter(t[0], t[1])
	out.set_shader_parameter("roughness_channel", _channel(m.roughness_texture_channel))
	out.set_shader_parameter("metallic_channel", _channel(m.metallic_texture_channel))
	if m.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
		out.set_shader_parameter("alpha_scissor_threshold", m.alpha_scissor_threshold)
	if m.normal_enabled and m.normal_texture != null:
		out.set_shader_parameter("texture_normal", m.normal_texture)
		out.set_shader_parameter("normal_scale", m.normal_scale)
	if m.ao_enabled and m.ao_texture != null:
		out.set_shader_parameter("texture_ao", m.ao_texture)
		out.set_shader_parameter("ao_channel", _channel(m.ao_texture_channel))
		out.set_shader_parameter("ao_light_affect", m.ao_light_affect)
	if m.emission_enabled:
		out.set_shader_parameter("emission", m.emission)
		out.set_shader_parameter("emission_energy", m.emission_energy_multiplier)
		if m.emission_texture != null:
			out.set_shader_parameter("texture_emission", m.emission_texture)
	out.set_meta("plant", [d, box])
	out.set_meta("plant_of", m)
	_by_wind(out, d, m.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, box)
	# what is laid over it (snow, moss) moves with it
	var next := m.next_pass
	if next is ShaderMaterial and (next as ShaderMaterial).shader != null:
		var code := (next as ShaderMaterial).shader.code
		if code.contains("void fragment()") and not code.contains("void vertex()"):
			var n := next.duplicate() as ShaderMaterial
			n.shader = _variant("over %d" % (next as ShaderMaterial).shader.get_instance_id(), func(): return code.replace("void fragment()",
				"#include \"res://viewer/plant_wind.gdshaderinc\"\nvoid vertex() {\n\tVERTEX = plant_moved(VERTEX, MODEL_MATRIX, INSTANCE_CUSTOM.xyz);\n}\n\nvoid fragment()"))
			_by_wind(n, d, m.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, box)
			next = n
	out.next_pass = next
	return out


static func _channel(c: int) -> Vector4:
	return [Vector4(1, 0, 0, 0), Vector4(0, 1, 0, 0), Vector4(0, 0, 1, 0), Vector4(0, 0, 0, 1), Vector4(1, 1, 1, 0) / 3.0][c]


static func _by_wind(m: ShaderMaterial, d: Dictionary, leaves: bool, box: AABB) -> void:
	var e := [weakref(m), d, leaves, box, Vector4.ZERO, 0.0, -1.0, Vector4.ZERO]      # (the last: turns a second it was given)
	_give(e, strength(), _since)
	_lock.lock()
	_fresh.append(e)
	_lock.unlock()


# A surface's numbers at the strength `s`; it goes on from where it is in its swing.
static func _give(e: Array, s: float, now: float) -> void:
	var m: ShaderMaterial = (e[0] as WeakRef).get_ref()
	if m == null:
		return
	var t := terms(e[1], s, e[2], e[3])
	var made: Vector4 = e[4] + (e[7] as Vector4) * (now - float(e[5]))
	e[4] = Vector4(fposmod(made.x, 10.0), fposmod(made.y, 10.0), fposmod(made.z, 10.0), fposmod(made.w, 10.0))      # (1.3, 2.3 and 1.7 times as many are whole as well)
	e[5] = now
	e[6] = s
	e[7] = t.plant_turns
	for k in t:
		m.set_shader_parameter(k, t[k])
	m.set_shader_parameter("plant_at", e[4])
	m.set_shader_parameter("plant_since", now)


## A model just made (scenes.gd _model_scene): the plant's surfaces go by the wind from now on. `d`: read(). How many.
static func dress(scene: Node, d: Dictionary) -> int:
	if d.is_empty() or d.has("none") or not on():
		return 0
	var n := 0
	for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or mi.skin != null:
			continue
		var box := mi.mesh.get_aabb()
		var had := n
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i)
			if can(m):
				mi.mesh.surface_set_material(i, over(m, d, box))
				n += 1
		if n > had and mi.mesh is ArrayMesh:
			mi.mesh.set_meta("plant", d)
			# where its points may come to: for what is left out of the picture
			var t := terms(d, 1.0, true, box)
			var far := 0.0
			for k in ["plant_trunk", "plant_branch", "plant_twig", "plant_leaf"]:
				far += (absf(t[k].x) + absf(t[k].y)) * (1.0 + t.plant_gust.x if k == "plant_trunk" else 1.0)
			far = maxf(far, Rules.num("plants.bend_share", 0.4) * (t.plant_size as Vector4).z)
			(mi.mesh as ArrayMesh).custom_aabb = box.grow(minf(far, box.size.length() * 0.5))
	return n


## Whether nothing but the wind moves this surface: its shadow falls about where it stands (unseen_shadows.gd).
static func is_plant(m: Material) -> bool:
	return m != null and m.has_meta("plant")


# ---- each frame (scenes.gd)

var _beds := []               # Bed: what may bend
var _near := []               # of them, those about the hero
var _near_at := Vector3.INF
var _new := false
var _count := 0
var _bent := {}               # "bed:number" -> {bed, n, x, v, to}
var _given := []              # what waits for new numbers
var _asked := -1.0
var _next_look := 0.0
var _swing = null
var _struck := true
var told := {"beds": 0, "bent": 0, "most": 0, "given": 0}      # for checks


func wind(dt: float) -> void:
	_since += dt
	RenderingServer.global_shader_parameter_set("plant_now", _since)
	var b := Cloth.blows if Rules.flag("plants.wind", true) else Vector3.ZERO
	var flat := Vector3(b.x, 0.0, b.z)
	_blows = flat.length()
	RenderingServer.global_shader_parameter_set("plant_wind", flat / _blows if _blows > 0.01 else Vector3.ZERO)
	_turn()


func step(view, dt: float) -> void:
	if not Rules.flag("plants.bend", true) or view == null or view.get("hero") == null or not is_instance_valid(view.hero) or not view.hero.is_inside_tree():
		return
	_next_look -= dt
	if _next_look <= 0.0:
		_next_look = LOOK
		look(_walkers(view))
	_blow(view.hero)
	_blasts()
	swing(dt)


# The surfaces get the numbers of the wind now, AT_ONCE a frame at most.
func _turn() -> void:
	if not _fresh.is_empty():
		_lock.lock()
		_made.append_array(_fresh)
		_fresh = []
		_lock.unlock()
	var s := strength()
	if _given.is_empty() and absf(s - _asked) >= Rules.num("plants.step", 0.005) or (s == 0.0) != (_asked == 0.0):
		_asked = s
		_made = _made.filter(func(e): return (e[0] as WeakRef).get_ref() != null)
		_given = _made.filter(func(e): return float(e[6]) != s)
	# (by the clock: with the wind never still, sixteen in every frame took up to 18 ms of it in the woods of Athulua)
	var until := Time.get_ticks_usec() + int(Rules.num("plants.turn_ms", 0.5) * 1000.0)
	for k in mini(AT_ONCE, _given.size()):
		if k > 0 and Time.get_ticks_usec() >= until:
			break
		_give(_given.pop_back(), s, _since)
		told.given += 1


# ---- what bends

## A batch of one plant's meshes: `places` in the node's own space.
class Bed extends RefCounted:
	var node: WeakRef
	var d := {}
	var at := PackedVector3Array()
	var size := PackedFloat32Array()
	var cells := {}              # Vector2i -> PackedInt32Array
	var box := AABB()
	var number := 0              # (given on the main thread: came_bed)

	func add(p: Vector3, s: float) -> void:
		box = AABB(p, Vector3.ZERO) if at.is_empty() else box.expand(p)
		var c := Vector2i(floori(p.x / CELL), floori(p.y / CELL))
		if not cells.has(c):
			cells[c] = PackedInt32Array()
		cells[c].append(at.size())
		at.append(p)
		size.append(s)


static func bends(mesh: Mesh) -> bool:
	return mesh != null and mesh.has_meta("plant") and (mesh.get_meta("plant") as Dictionary).has("spring") and Rules.flag("plants.bend", true) \
			and float(mesh.get_meta("plant").spring.swings) > 0.0 and float(mesh.get_meta("plant").spring.gives) > 0.0


## A batch put down (its multimesh has custom data: that is where its push stands).
func came(node: MultiMeshInstance3D, places: Array) -> void:
	var bed := Bed.new()
	bed.node = weakref(node)
	bed.d = node.multimesh.mesh.get_meta("plant")
	for p: Transform3D in places:
		bed.add(p.origin, p.basis.x.length())
	came_bed(bed)


## The same, its plants counted beforehand on the worker (ground_clutter.gd).
func came_bed(bed: Bed) -> void:
	_count += 1
	bed.number = _count
	_beds.append(bed)
	_new = true
	told.beds = _beds.size()


# 12 numbers a plant made 16: those of its push behind them. Worker.
static func wider(from: PackedFloat32Array, bed: Bed) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(from.size() / 12 * 16)
	var k := 0
	for i in range(0, from.size(), 12):
		for j in 12:
			out[k + j] = from[i + j]
		bed.add(Vector3(from[i + 3], from[i + 7], from[i + 11]), Vector3(from[i], from[i + 4], from[i + 8]).length())
		k += 16
	return out


# The hero and who is near him: [where (global), how wide].
func _walkers(view) -> Array:
	var h: Node3D = view.hero
	var out := [[h.global_position, float(h.get("radius")) if h.get("radius") != null else 0.5]]
	var amb = view.get("ambient")
	if amb != null and is_instance_valid(amb) and amb.has_method("near"):
		var up := (amb as Node3D).global_transform if amb is Node3D else Transform3D.IDENTITY
		for a in amb.near(h.position, Rules.num("plants.bend_within", 12.0)):
			if out.size() > Rules.whole("plants.bend_walkers", 6):
				break
			if is_instance_valid(a.get("node")) and a.node.is_inside_tree() and float(a.get("speed", 0.0)) > 0.0:
				out.append([(a.node as Node3D).global_position, float(a.get("radius", 0.5))])
	return out


## Who stands in what: those plants are to give way, the others to come back.
func look(walkers: Array) -> void:
	for k in _bent:
		_bent[k].to = Vector3.ZERO
	if walkers.is_empty():
		return
	_choose(walkers[0][0])
	for bed: Bed in _near:
		var node = bed.node.get_ref()
		if node == null or not node.is_inside_tree():
			continue
		var s: Dictionary = bed.d.spring
		for w in walkers:
			var l: Vector3 = _inverse(bed, node) * (w[0] as Vector3)
			var r := float(s.touch) * 2.0 + float(w[1])      # (for what stands larger than its model)
			if not bed.box.grow(r).has_point(Vector3(l.x, l.y, clampf(l.z, bed.box.position.z, bed.box.end.z))):
				continue
			for n in _about(bed, l, r):
				_touch(bed, node, n, l, float(w[1]))


# The batches within reach of `p` and of those who walk about it: looked for among all only as he has gone AGAIN metres or others came.
func _choose(p: Vector3) -> void:
	if not _new and p.distance_to(_near_at) < AGAIN:
		return
	_new = false
	_near_at = p
	_near = []
	_beds = _beds.filter(func(b): return b.node.get_ref() != null)
	told.beds = _beds.size()
	var far := AGAIN + Rules.num("plants.bend_within", 12.0)
	for bed: Bed in _beds:
		var node = bed.node.get_ref()
		if not node.is_inside_tree():
			_new = true
			continue
		var l: Vector3 = _inverse(bed, node) * p
		if bed.box.grow(far + float(bed.d.spring.touch) * 2.0).has_point(Vector3(l.x, l.y, clampf(l.z, bed.box.position.z, bed.box.end.z))):
			_near.append(bed)


static func _inverse(bed: Bed, node: Node3D) -> Transform3D:
	if not bed.has_meta("inv"):      # (batches stand)
		bed.set_meta("inv", node.global_transform.affine_inverse())
	return bed.get_meta("inv")


static func _about(bed: Bed, l: Vector3, r: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	for x in range(floori((l.x - r) / CELL), floori((l.x + r) / CELL) + 1):
		for y in range(floori((l.y - r) / CELL), floori((l.y + r) / CELL) + 1):
			if bed.cells.has(Vector2i(x, y)):
				out.append_array(bed.cells[Vector2i(x, y)])
	return out


func _touch(bed: Bed, node: Node3D, n: int, l: Vector3, wide: float) -> void:
	var s: Dictionary = bed.d.spring
	var k := bed.size[n]
	var tall := float(bed.d.get("top", s.middle.z)) * k
	if tall > Rules.num("plants.bend_tall", 3.0) or absf(bed.at[n].z - l.z) > 2.0:
		return
	var to := Vector2(bed.at[n].x - l.x, bed.at[n].y - l.y)
	var r := float(s.touch) * k
	var into := r + wide - to.length()
	if into <= 0.0:
		return
	var e := _one(bed, n)
	if e.is_empty():
		return
	var way := to.normalized() if to.length() > 0.01 else Vector2(1, 0)
	var far := minf(into, _most(bed, k))
	e.to += node.global_transform.basis * Vector3(way.x, way.y, 0.0) * far


# How far its top gives way, m.
static func _most(bed: Bed, k: float) -> float:
	return float(bed.d.spring.gives) * Rules.num("plants.bend_share", 0.4) * float(bed.d.get("top", bed.d.spring.middle.z)) * k


func _one(bed: Bed, n: int) -> Dictionary:
	var key := Vector2i(bed.number, n)
	if not _bent.has(key):
		if _bent.size() >= Rules.whole("plants.bend_most", 48):
			return {}
		_bent[key] = {"node": bed.node, "n": n, "x": Vector3.ZERO, "v": Vector3.ZERO, "to": Vector3.ZERO, "w": TAU * float(bed.d.spring.swings),
			"z": float(bed.d.spring.loses), "most": _most(bed, bed.size[n])}
	return _bent[key]


## A push of `speed` m/s (global) on a plant.
func push(bed: Bed, n: int, speed: Vector3) -> void:
	var e := _one(bed, n)
	if not e.is_empty():
		e.v += speed


# The hero's blow, as it lands (hero.gd _swing, _use): the plants before him within its reach.
func _blow(hero: Node3D) -> void:
	var s = hero.get("_swing")
	if not (s is Dictionary) or (s as Dictionary).is_empty():
		return
	if not is_same(s, _swing):
		_swing = s
		_struck = false
	var use = hero.get("_use")
	if _struck or not (use is Dictionary) or (use as Dictionary).is_empty() or float(s.get("t", 0.0)) * float(s.get("speed", 1.0)) < maxf(float(use.get("hit_at", 0.0)), 0.0):
		return
	_struck = true
	var reach := float(use.get("reach", 1.0))
	if use.get("harmless", false) or reach >= Rules.num("fight.ranged_from", 3.0):
		return
	struck(hero.global_position, hero.global_basis.x.normalized(), reach + (float(hero.get("radius")) if hero.get("radius") != null else 0.5))


## A blow from `p` along `way` (global), `reach` m far.
func struck(p: Vector3, way: Vector3, reach: float) -> void:
	_choose(p)
	for bed: Bed in _near:
		var node = bed.node.get_ref()
		if node == null or not node.is_inside_tree():
			continue
		var l: Vector3 = _inverse(bed, node) * p
		var to: Vector3 = _inverse(bed, node).basis * way
		if not bed.box.grow(reach).has_point(l):
			continue
		for n in _about(bed, l, reach):
			var d := Vector2(bed.at[n].x - l.x, bed.at[n].y - l.y)
			if d.length() <= reach and absf(bed.at[n].z - l.z) < 2.0 and (d.length() < 0.5 or d.normalized().dot(Vector2(to.x, to.y).normalized()) >= 0.5):
				push(bed, n, way * Rules.num("plants.blow_speed", 2.0))


# The blasts of this frame (forces.gd): each plant takes its flExplosionFactor of it.
func _blasts() -> void:
	for f in Forces._living:
		if not is_instance_valid(f) or f._on_cloth_now == 0.0:
			continue
		var wide: float = f._now("wide")
		var strong: float = f._on_cloth_now * float(f._d.rec.get("flFoliageScaleFactor", 1.0)) / maxf(0.1, Rules.num("plants.blast_kg", 80.0))
		if strong == 0.0 or wide <= 0.0:
			continue
		for bed: Bed in _near:
			var node = bed.node.get_ref()
			if node == null or not node.is_inside_tree() or float(bed.d.spring.blast) < 0.001:
				continue
			var l: Vector3 = _inverse(bed, node) * (f._at.origin as Vector3)
			if not bed.box.grow(wide).has_point(l):
				continue
			for n in _about(bed, l, wide):
				var way: Vector3 = f.way(node.global_transform * (bed.at[n] + Vector3(0, 0, 0.5)))
				if way != Vector3.ZERO:
					var tall := maxf(0.01, float(bed.d.get("top", 1.0)) * bed.size[n])      # (a tall one the less)
					push(bed, n, Vector3(way.x, 0.0, way.z) * clampf(strong * float(bed.d.spring.blast), -12.0, 12.0) * minf(1.0, Rules.num("plants.bend_tall", 3.0) / tall))


## The springs: each goes to where it is pushed, and back.
func swing(dt: float) -> void:
	told.most = maxi(told.most, _bent.size())
	for key in _bent.keys():
		var e: Dictionary = _bent[key]
		var node = (e.node as WeakRef).get_ref()
		if node == null:
			_bent.erase(key)
			continue
		if e.to == e.x and e.v == Vector3.ZERO:      # (held where it is)
			continue
		sprung(e, e.w, e.z, e.most, dt)
		var x: Vector3 = e.x
		if x.distance_to(e.to) < AFTER and (e.v as Vector3).length() < AFTER * 4.0:
			x = e.to
			e.x = x
			e.v = Vector3.ZERO
		if x == Vector3.ZERO:
			_bent.erase(key)
		(node as MultiMeshInstance3D).multimesh.set_instance_custom_data(e.n, Color(x.x, x.y, x.z, 0.0))
	told.bent = _bent.size()


# One spring over `dt`: `w` its turning a second (rad), `z` its damping ratio. By steps of its own, the loss reckoned ahead: none runs away.
static func sprung(e: Dictionary, w: float, z: float, most: float, dt: float) -> void:
	var n := clampi(ceili(dt * 60.0), 1, 8)
	var h := minf(dt, 0.133) / n
	var x: Vector3 = e.x
	var v: Vector3 = e.v
	var to: Vector3 = e.to
	for k in n:
		v = (v + (to - x) * (w * w * h)) / (1.0 + 2.0 * z * w * h)
		x += v * h
		if x.length_squared() > most * most:
			x = x.limit_length(most)
			v = Vector3.ZERO
	e.x = x
	e.v = v
