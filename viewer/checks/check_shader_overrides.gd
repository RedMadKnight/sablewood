# A check of the actors whose record has them in another shader (igc_materials.gd overridden, wear; docs/07 A9ai): the lost souls are
# ghosts, their surfaces get the ghost's material, and what has no such number stays. No window.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_shader_overrides.gd -- <game dir> <definitions.json>
extends SceneTree

const IgcMat = preload("res://viewer/igc_materials.gd")
const SOULS := [336193, 564636]      # DE_WanderingSoul_Standard_Ghost_F, LE_LostSoul_NPC_M
var failed := 0


func ok(cond: bool, what: String) -> void:
	failed += 0 if cond else 1
	print("  ok    " if cond else "  FAIL  ", what)


func _initialize() -> void:
	create_timer(110.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	await process_frame
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check_shader_overrides: cannot open the game")
		quit(2)
		return
	var maps := 0
	var numbers := {}
	for e in s.toc_entries(36):
		var by: Dictionary = IgcMat.overrides_of(s, int(e.id))
		maps += int(not by.is_empty())
		for n in by:
			numbers.get_or_add(n, {})[String(by[n].name)] = true
	ok(maps > 400 and numbers.size() > 30, "%d shader maps have others for %d numbers" % [maps, numbers.size()])
	ok(numbers.has(17) and numbers[17].has("npc_ghost") and numbers[0].has("GLOBAL_frozen"), "17 is the ghosts', 0 the frozen's")
	for act in SOULS:
		var rec = JSON.parse_string(s.record_json(act))
		var number := int(rec.get("dwDefaultShaderMapOverride", -1))
		var called := String(s.sno_info(act).name)
		ok(number == 17, "%s has the number 17 (%d)" % [called, number])
		var app := int(s.actor_animations(act).get("appearance", -1))
		var glbs: Array = s.npc(act, 0).get("parts", []).map(func(p): return s.model_glb(int(p.appearance), 0, 0))
		if glbs.is_empty():
			glbs = [s.model_glb(app, 0, 0)]
		var ids: Array = IgcMat.appearance_materials(s, app)
		for g in glbs:
			ids.append_array(IgcMat.glb_materials(g))
		var worn: Dictionary = IgcMat.overridden(s, ids, number)
		var put := 0
		var all := 0
		for g in glbs:
			var doc := GLTFDocument.new()
			var state := GLTFState.new()
			if doc.append_from_buffer(g, "", state) != OK:
				continue
			var node := doc.generate_scene(state)
			for mi in node.find_children("*", "MeshInstance3D", true, false):
				all += mi.mesh.get_surface_count()
			put += IgcMat.wear(node, worn)
			node.free()
		ok(put > 0 and put == all, "%s: %d of %d surfaces are the ghost's" % [called, put, all])
		for id in worn:
			var c: Vector4 = worn[id].get_shader_parameter("ghost_color") if worn[id].get_shader_parameter("ghost_color") != null else Vector4.ZERO
			print("        material %d: ghost colour %s, glow %s, alpha %s" % [id, c, worn[id].get_shader_parameter("glow"), worn[id].get_shader_parameter("alpha_scalar")])
			break
		ok(IgcMat.overridden(s, ids, 5).is_empty() and IgcMat.overridden(s, ids, 0xFFFFFFFF).is_empty(), "without a number for a ghost they stay as they are")
	print("check_shader_overrides: %d failed" % failed)
	quit(1 if failed > 0 else 0)
