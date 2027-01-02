# What a look wears, and where an effect's textures begin: headless, on the game's records.
#   godot --headless --path . --script res://viewer/checks/check_worn_effects.gd -- <game dir> <definitions.json> [how many models]
extends SceneTree

const Worn = preload("res://viewer/worn_effects.gd")
const Igc = preload("res://viewer/igc_materials.gd")

var bad := 0


func _expect(what: String, ok: bool) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


func _initialize() -> void:
	await process_frame
	var a := OS.get_cmdline_user_args()
	var st = ClassDB.instantiate("SwStorage")
	if a.size() < 2 or st == null or not st.open(a[0]) or not st.load_definitions(a[1]):
		print("check_worn_effects: cannot open the game")
		quit(2)
		return
	_models(st, int(a[2]) if a.size() > 2 else 12)
	_near()
	_textures()
	print("check_worn_effects: %d failed" % bad)
	quit(1 if bad > 0 else 0)


# The model's file names what its record's first look does, and the group has something to play.
func _models(st, most: int) -> void:
	st.set_texture_max_size(16)
	var read := 0
	var same := 0
	var plays := 0
	var all: Array = st.toc_entries(9)
	for i in range(0, all.size(), 7):
		if read >= most:
			break
		var text: String = st.record_json(int(all[i].id))
		if not text.contains("\"snoEffectGroup\":{"):
			continue
		var rec = JSON.parse_string(text)
		if not (rec is Dictionary):
			continue
		var want := {}
		for m in rec.get("ptAppearanceMaterials", []):
			var soas: Array = m.get("ptSOAs", [])
			var g = soas[0].get("snoEffectGroup") if not soas.is_empty() else null
			if g is Dictionary and int(soas[0].dwFlags) & 1 and int(g.get("sno", -1)) > 0:
				want[int(g.sno)] = true
		if want.is_empty():
			continue
		var glb: PackedByteArray = st.model_glb(int(all[i].id), 0, 0)
		if glb.is_empty():
			continue
		read += 1
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		if doc.append_from_buffer(glb, "", state) != OK:
			continue
		var packed := PackedScene.new()
		var scene := Worn.sign(doc.generate_scene(state))
		packed.pack(scene)
		scene.free()
		scene = packed.instantiate()
		var those := ([scene] + scene.get_children()).filter(func(n): return n.is_in_group(Worn.GROUP))
		if those.size() == 1:
			var b := Worn.body_of(those[0])
			if (b[0].shows as Dictionary).keys().all(func(k): return want.has(int(String(k).trim_prefix("fx").get_slice("@", 0)))) and b[0].shows.size() == want.size() and int(b[2]) == -int(all[i].id):
				same += 1
		var items := []
		for g in want:
			load("res://viewer/state_looks.gd")._events(st, g, 0.0, -1, false, 0, 0, Transform3D.IDENTITY, false, items, -1, 0)
		plays += 1 if not items.is_empty() else 0
		scene.free()
	_expect("%d models read wear the effects of their records' look (%d)" % [read, same], read == most and same == read)
	_expect("most of them have something to play (%d)" % plays, plays * 2 > read)


func _near() -> void:
	var world := Node3D.new()
	var hero := Node3D.new()
	root.add_child(world)
	world.add_child(hero)
	for i in 20:
		var n := Node3D.new()
		n.set_meta("extras", {"worn_effects": [7.0], "appearance": 9.0})
		n.position.x = 40.0 - i * 2.0
		world.add_child(Worn.sign(n))
	var w := Worn.new()
	var got := w.bodies(world, hero, 1.0)
	_expect("the nearest eight are shown", got.size() == 8 and got.all(func(b): return b[1].position.x <= 16.0))
	_expect("the same bodies as before", is_same(w.bodies(world, hero, 1.0)[0][0], got[0][0]))
	var many := []
	for i in 300:
		many.append(world.get_child(1 + i % 20).duplicate())
		world.add_child(many.back())
	var t0 := Time.get_ticks_usec()
	w._choose(world, hero)
	print("  the choice among %d: %d us, twice a second" % [world.get_child_count() - 1, Time.get_ticks_usec() - t0])
	hero.position.x = 500.0
	_expect("none far away", w.bodies(world, hero, 1.0).is_empty())
	world.free()


func _textures() -> void:
	var t := {"ptTexAnim": [{"flUTransInitial": 1.25, "flVTransInitial": -0.25, "aRotationInitial": 1.5, "unk_e5b0c7f": [0.5]}]}
	_expect("a texture begins where its record says", Igc._slot_from(t).is_equal_approx(Vector4(0.25, 0.75, 1.5, 0.5)))
	_expect("one without a record of movement at the corner", Igc._slot_from({}) == Vector4.ZERO)
	_expect("nSortPri is the order", Igc.order_of({"tUberMaterial": {"mat": {"nSortPri": -5}}}) == -5 and Igc.order_of({}) == 0)
	for s in ["vfx_blend_unlit", "vfx_strip", "vfx_ball", "vfx_drift", "vfx_ghost", "vfx_swipe"]:
		var sh: Shader = load("res://viewer/%s.gdshader" % s)
		var names := sh.get_shader_uniform_list().map(func(u): return String(u.name))
		_expect("%s is read and knows the beginning" % s, names.any(func(n): return n.ends_with("_from") or n == "begin"))
