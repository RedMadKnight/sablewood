# Checks the native module from Godot (stages S3-S6) and renders one model to a PNG.
#
#   Godot --path <repo> --script res://viewer/checks/check_native.gd -- <game dir> <definitions.json> <out dir> [model id]
#
# Prints one line per check and "checks: N, failed: M" at the end; exits with 1 when any failed.
extends SceneTree

var checks := 0
var failed := 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failed += 1
	print(("ok      " if ok else "FAILED  ") + what)


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 3:
		push_error("usage: -- <game dir> <definitions.json> <out dir> [model id]")
		quit(2)
		return
	var model_id := int(args[3]) if args.size() > 3 else 111885
	var s := SwStorage.new()
	check(s.open(args[0]), "open the game folder")
	check(s.load_definitions(args[1]), "load definitions")
	s.set_locale("plpl")

	# S4: a texture.
	var tex: Dictionary = s.texture_image(2926, 0, false)
	check(tex.get("width", 0) == 400 and tex.get("height", 0) == 32, "texture 2926 is 400x32 (%s)" % [tex.get("format", s.get_error())])
	var img := Image.create_from_data(tex.width, tex.height, false, Image.FORMAT_RGBA8, tex.rgba)
	img.save_png(args[2].path_join("check_texture_2926.png"))

	# S3: texts, links.
	var name := s.text(941678, "Name")
	check(name.contains("Topór"), "text of item 941678: %s" % name)
	var links: Array = s.links(model_id)
	check(links.size() > 0, "links of model %d: %d" % [model_id, links.size()])
	check(s.balance_row_json("no such row") == "", "balance: a missing row gives nothing")

	# S5: a model through glTF.
	var info: Dictionary = s.model_info(model_id)
	check(info.get("bones", -1) >= 0, "model_info %d: %s" % [model_id, info])
	var glb: PackedByteArray = s.model_glb(model_id, 0, 0)
	check(glb.size() > 1000, "model_glb %d: %d bytes %s" % [model_id, glb.size(), s.get_error()])
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_buffer(glb, "", state)
	check(err == OK, "GLTFDocument reads the GLB (error %d)" % err)
	var scene := doc.generate_scene(state)
	check(scene != null, "a scene is generated")
	if scene == null:
		_finish()
		return
	var meshes := scene.find_children("*", "MeshInstance3D", true, false)
	var skeletons := scene.find_children("*", "Skeleton3D", true, false)
	check(meshes.size() > 0, "mesh instances: %d" % meshes.size())
	if info.get("bones", 0) > 0:
		check(skeletons.size() == 1 and skeletons[0].get_bone_count() == info.bones, "skeleton with %d bones" % info.bones)

	# S6: animations of the model, one clip.
	if info.get("bones", 0) > 0:
		var anims: Array = s.model_animations(model_id)
		check(anims.size() > 0, "model_animations %d: %d" % [model_id, anims.size()])
		if anims.size() > 0:
			var clip: Dictionary = s.animation_clip(anims[0].id, model_id, 0)
			var tracks: Array = clip.get("tracks", [])
			var named := 0
			for t in tracks:
				named += 1 if skeletons[0].find_bone(t.bone) >= 0 else 0
			check(tracks.size() > 0 and named == tracks.size(), "animation_clip %s: %d keys, %d tracks, all on skeleton bones" % [
				clip.get("name", s.get_error()), clip.get("keys", 0), tracks.size()])

	# S6: hardpoints and cloth (07 A10, A11).
	if info.get("bones", 0) > 0:
		var hps: Array = info.get("hardpoints", [])
		var on_bones := 0
		for h in hps:
			on_bones += 1 if h.bone == "" or skeletons[0].find_bone(h.bone) >= 0 else 0
		check(on_bones == hps.size(), "hardpoints %d, all on skeleton bones" % hps.size())
		for c in info.get("cloth", []):
			var ok: bool = (c.bind as PackedVector3Array).size() == c.vertices and (c.drivers as PackedInt32Array).size() == c.vertices * 4
			for f in c.follower:
				ok = ok and f < int(info.bones)
			check(ok, "cloth %s: %d particles, arrays match" % [c.name, c.vertices])

	# S6: a weapon item as a model (07 A13).
	var look: Dictionary = s.item_look(143278)
	check(int(look.get("appearance", -1)) > 0 and String(look.get("type_name", "")) == "Sword", "item_look 143278: %s %s" % [look, s.get_error()])

	# S6: an NPC body from components (07 A14): the Scosglen guard.
	var npc: Dictionary = s.npc(530389, 0)
	check(npc.get("parts", []).size() == 4 and int(npc.get("appearance", -1)) == 471505, "npc 530389: %d parts %s" % [npc.get("parts", []).size(), s.get_error()])
	var bare: PackedByteArray = s.model_glb(471505, 0, 0)
	var bare_state := GLTFState.new()
	var bare_ok := GLTFDocument.new().append_from_buffer(bare, "", bare_state) == OK
	check(bare_ok and bare_state.get_skeletons().size() == 1, "a model with only bones still reads, with its skeleton (A7a)")

	# Render it: camera from the front-left, above.
	var vp := SubViewport.new()
	vp.size = Vector2i(512, 512)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.transparent_bg = false
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.16, 0.17, 0.2)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.6, 0.6)
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	vp.add_child(scene)
	var aabb := AABB()
	var first := true
	for m in meshes:
		var b: AABB = m.global_transform * m.get_aabb() if m.is_inside_tree() else m.get_aabb()
		aabb = b if first else aabb.merge(b)
		first = false
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, -30, 0)
	vp.add_child(light)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	vp.add_child(cam)
	root.add_child(vp)
	await process_frame
	aabb = AABB()
	first = true
	for m in meshes:
		var b: AABB = m.global_transform * m.get_aabb()
		aabb = b if first else aabb.merge(b)
		first = false
	var c := aabb.get_center()
	var r := aabb.size.length()
	cam.size = r * 1.05
	# Game models face -Y in the game, which is +Z after the root's Z-up to Y-up turn.
	cam.look_at_from_position(c + Vector3(-0.6, 0.45, 1.0).normalized() * r * 2.0, c, Vector3.UP)
	for i in 4:
		await process_frame
	var shot := vp.get_texture().get_image()
	var out_png := args[2].path_join("check_model_%d.png" % model_id)
	check(shot != null and shot.save_png(out_png) == OK, "rendered to %s" % out_png)
	_finish()


func _finish() -> void:
	print("checks: %d, failed: %d" % [checks, failed])
	quit(1 if failed else 0)
