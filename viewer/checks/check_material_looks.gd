# A check of surfaces drawn by what their shader's own record says (docs/07_appearances.md A9ab, A9ac, A9ad, A9ae; docs/09_world.md W3u):
# a lamp's glass lit in its own colour, a part whose shader paints nothing left out, a gem and a liquid in their colours,
# and the balls of the baked light not seen in a scene.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_material_looks.gd -- <game dir> <definitions.json>
extends SceneTree

const ORANGE := Vector3(1.0, 0.47, 0.17)
const RED := Vector3(1.0, 0.02, 0.0)
const KYOV := Vector3(1.0, 0.354, 0.138)
# the glass's material and its number, a model that has it, the light's colour
const GLASS := [["SoDun_Glass_Orange_Dyn", 688420, 584492, ORANGE], ["SoDun_Glass_Red_Dyn", 665637, 665700, RED],
	# the same window as _A, whose shader has "emissive color": 0.4098, 0.1450, 0.0564 (by the hour of the day, A9w: the hue is asked)
	["Frac_Buildings_Glass_Window_B", 800927, 502517, KYOV]]
const NOTHING := [["fxMesh_mat_default", 201815, 985797], ["DoNotRender", 1066967, 1215881], ["invisibleWithShadows", 1057773, 416250]]
# what only bends or blurs the picture: the shader, the material, a model that wears it
const BENDS := [["vfx_actor_distortionSphere_singlePass", 1737839, 1737795]]
const BALL := ["barbarian_bash_cast_distortionSphere", 219121, 219120]   # the wave of a blow: bends, and has a dim colour besides
const GEM := ["VendorGem_Amethyst_mat", 301454, 300611]
const LIQUID := ["offHandFocus_stor050_LiquidFill_mat", 2134764, 2042936]
const VEIL := 1696220         # Obscurer_Sphere
const BONES := 471505            # npcM_base_invisible
const PLAIN := 336534          # a solid thing of ordinary shaders
const HALL := 412669           # ProtoDun_South_NS_01: lit by reflectorSphere and reflectorQuad
const BALLS := [211666]
var failed := 0


func ok(cond: bool, what: String) -> void:
	failed += 0 if cond else 1
	print("  ok    " if cond else "  FAIL  ", what)


func _initialize() -> void:
	create_timer(100.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	await process_frame
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check_material_looks: cannot open the game")
		quit(2)
		return
	for g in GLASS:
		var m := _material(s, g[2], g[1])
		var f: Array = m.get("emissiveFactor", [])
		print("        ", g[0], " light ", f)
		var c := Vector3(f[0], f[1], f[2]) if f.size() == 3 else Vector3.ZERO
		ok((c / maxf(c[c.max_axis_index()], 0.001)).distance_to(g[3]) < 0.03, "%s gives light of its own colour" % g[0])
		ok(m.has("emissiveTexture"), "%s: through its panes" % g[0])
	ok(s.has_shader_look(584492), "a lamp kept before is made anew")
	for n in NOTHING:
		var look := _look(s, n[2], n[1])
		var names := _materials(s, n[2], look).map(func(m): return m.get("name", ""))
		ok(not _materials(s, n[2]).is_empty() and not names.has("material_%d" % n[1]), "%d: %s paints nothing and is left out, %d others stay" % [n[2], n[0], names.size()])
		ok(look >= 0, "%d wears it in its look %d" % [n[2], look])
		ok(s.has_shader_look(n[2]), "%d kept before is made anew" % n[2])
	for n in BENDS:
		ok(_materials(s, n[2]).is_empty() and s.has_shader_look(n[2]), "%d: %s only bends the picture and paints nothing" % [n[2], n[0]])
	var Look = load("res://viewer/igc_materials.gd")
	ok(Look.effect_kind(s, BALL[1]) == 2, "%s is an effect's surface, not a solid white ball" % BALL[0])
	var ball = Look.surface_material(s, BALL[1])
	ok(ball is ShaderMaterial and ball.shader.resource_path.ends_with("vfx_ball.gdshader"), "it is drawn as a ball that fades")
	if ball is ShaderMaterial:
		ok(ball.get_shader_parameter("picture") != null and absf(ball.get_shader_parameter("glow") - 0.3) < 0.01 and ball.get_shader_parameter("lit") == 1.0, "in its own picture's colour, 0.3 of it by itself")
		ok(ball.get_shader_parameter("power") == 3.0 and ball.get_shader_parameter("inverse") and ball.get_shader_parameter("strength") == 4.0, "with the edge its record gives")
	ok(Look.effect_kind(s, GLASS[0][1]) == 0, "a lamp's glass is no such ball")
	var bare := _json(s, BONES)
	ok((bare.get("meshes", []) as Array).is_empty() and (bare.get("nodes", []) as Array).size() > 20, "%d, people's bare bones, has no white part and keeps its %d nodes" % [BONES, (bare.get("nodes", []) as Array).size()])
	ok(s.has_shader_look(VEIL) and _materials(s, VEIL).is_empty(), "%d, a dark of the films we cannot draw, is not a white ball" % VEIL)
	for g in [GEM, LIQUID]:
		var m := _material(s, g[2], g[1])
		var c: Array = m.get("pbrMetallicRoughness", {}).get("baseColorFactor", [])
		var e = m.get("extras", {})
		print("        ", g[0], " colour ", c, " with the light behind it ", e.get("sw_behind"))
		ok(c.size() == 4 and maxf(c[0], maxf(c[1], c[2])) < 0.2 and maxf(c[0], maxf(c[1], c[2])) > 0.0, "%s has its own colour, not white" % g[0])
		ok(not (m.get("pbrMetallicRoughness", {}) as Dictionary).has("baseColorTexture"), "%s: no picture stands for its colour" % g[0])
		ok(e.get("sw_behind") is Array and float(e.sw_behind.max()) > 0.3, "%s lets light through" % g[0])
	ok(not s.has_shader_look(PLAIN), "a solid thing stays as it was")
	var placed := Array(s.scene_layout(HALL).get("instances", PackedInt32Array()))
	ok(placed.size() > 20, "the hall has its %d things" % placed.size())
	ok(placed.filter(func(x): return int(x) in BALLS).is_empty(), "and none of the balls of the baked light")
	print("check_material_looks: %s" % ("all passed" if failed == 0 else "%d FAILED" % failed))
	quit(1 if failed > 0 else 0)


func _material(s, app: int, material: int) -> Dictionary:
	for m in _materials(s, app, maxi(_look(s, app, material), 0)):
		if m.get("name", "") == "material_%d" % material:
			return m
	return {}


# The look of a model in which a part wears the material; -1: none.
func _look(s, app: int, material: int) -> int:
	for part in s.record(app).get("ptAppearanceMaterials", []):
		var looks: Array = part.get("ptSOAs", [])
		for i in looks.size():
			if str(looks[i]).contains(str(material)):
				return i
	return -1


# The materials of a model as the scenes get it: the JSON of its GLB.
func _materials(s, app: int, look := 0) -> Array:
	return _json(s, app, look).get("materials", [])


func _json(s, app: int, look := 0) -> Dictionary:
	var glb: PackedByteArray = s.model_glb(app, 0, look, true)
	if glb.size() < 20:
		return {}
	var j = JSON.parse_string(glb.slice(20, 20 + glb.decode_u32(12)).get_string_from_utf8())
	return j if j is Dictionary else {}
