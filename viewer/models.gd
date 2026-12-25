# Model viewer (stage S5): the appearances of the game folder (SNO group 9), searchable by name,
# shown through the native module's GLB (SwStorage.model_glb) with an orbit camera, a choice of
# level of detail and look, and the skeleton drawn over the model. By analogy with arpg-engine's
# model view: list on the left, the model in the middle, its facts on the right.
#
# Hardpoints, cloth and add-ons (docs/07 A10-A12): named hardpoints drawn on their bones, a simple
# cloth simulation (cloth_modifier.gd) and an actor's add-on appearances on the same skeleton.
#
# For checks without a person: -- --model=<id> [--lod=N] [--look=N] --shot=<file.png> loads that
# model as soon as the folder is open, saves a screenshot and quits. Also --hardpoints, --cloth,
# --no-cloth, --npc=<actor> [--npc-look=N] (an NPC's body and weapons, A14), --addon=<appearance id>, --weapon=<item> / --offhand=<item> (docs/07 A13), --anim=<id>, --time=<s>, --wait=<s> (play that long first).
extends Control

const ClipAnim = preload("res://viewer/clip_anim.gd")

const APPEARANCE_GROUP := 9
const MATERIAL_GROUP := 57
const LIST_LIMIT := 3000

var entries: Array = []        # [{"id", "name"}] of group 9
var material_names := {}       # material SNO -> name
var current_id := -1
var model_root: Node3D = null
var bones_overlay: MeshInstance3D = null
var skeleton: Skeleton3D = null
var pending := {}              # a load asked while another runs
var shot_path := ""
var export_dir := "user://export"  # --export-dir=, as the data browser's
var auto_export := false  # --export: write the shown model as glTF (GLB) too
var last_glb := PackedByteArray()
var last_id := 0
var auto_model := -1

var dir_edit: LineEdit
var status: Label
var search: LineEdit
var list: ItemList
var count_label: Label
var viewport: SubViewport
const OrbitCameraScript := preload("res://viewer/orbit_camera.gd")
const ClothModifierScript := preload("res://viewer/cloth_modifier.gd")
const PoseFollowerScript := preload("res://viewer/pose_follower.gd")
var camera
var info: RichTextLabel
var lod_spin: SpinBox
var look_spin: SpinBox
var dye_pick: OptionButton  # 07 A15: a dye over materials with a dye mask; item 0 "none"
var auto_dye := 0  # --dye=<DyeDefinition SNO>
var bones_check: CheckBox
var pbr_check: CheckBox
# Animations (S6, docs/08).
var anim_list: ItemList
var anim_label: Label
var play_button: Button
var time_slider: HSlider
var perm_spin: SpinBox
var player: AnimationPlayer = null
var rm_base := Transform3D.IDENTITY  # M4: model_root's transform before the clip's root motion
var rm_offset: Array = []            # M4: root_offset (Vector3 per key) or empty
var rm_yaw: Array = []               # M4: facing_yaw (float per key) or empty
var rm_fps := 30.0                   # M4: the clip's fps, for sampling by time
var anims: Array = []          # [{"id", "name"}] of the current model
var current_anim := -1
var auto_anim := -1
var auto_time := -1.0
# Hardpoints, cloth, add-ons (docs/07 A10-A12).
var model_info := {}
var hardpoints_check: CheckBox
var cloth_check: CheckBox
var addon_list: ItemList
var addon_label: Label
var hardpoint_nodes: Array = []
var cloth_mods: Array = []
var addon_nodes := {}          # appearance -> [MeshInstance3D]
var auto_addons: Array = []
var auto_wait := 0.0           # --wait: seconds of playback before the screenshot
# Weapons (docs/07 A13): an item's model held at a hand hardpoint.
var weapon_edit: LineEdit
var weapon_nodes := {}         # "main" / "off" -> Node3D
var item_names := {}           # item SNO -> name (group 73), read on first use
var auto_weapons: Array = []   # [[hand, item]]
# NPC bodies (docs/07 A14): component appearances on the actor's skeleton.
var npc_parts: Array = []      # appearances drawn as the current NPC's body
var auto_npc := -1
var auto_npc_look := 0
var npc_pending := {}          # the NPC to dress once its skeleton model is shown


func _ready() -> void:
	_build_ui()
	Game.opened.connect(_on_opened)
	Game.busy_changed.connect(func(b): status.modulate = Color(1, 0.85, 0.4) if b else Color.WHITE)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--model="):
			auto_model = int(a.trim_prefix("--model="))
		elif a.begins_with("--lod="):
			lod_spin.value = int(a.trim_prefix("--lod="))
		elif a.begins_with("--dye="):
			auto_dye = int(a.trim_prefix("--dye="))
		elif a.begins_with("--look="):
			look_spin.value = int(a.trim_prefix("--look="))
		elif a == "--flat":
			pbr_check.button_pressed = false
		elif a == "--bones":
			bones_check.button_pressed = true
		elif a == "--hardpoints":
			hardpoints_check.button_pressed = true
		elif a == "--cloth":
			cloth_check.button_pressed = true
		elif a == "--no-cloth":
			cloth_check.button_pressed = false
		elif a.begins_with("--wait="):
			auto_wait = float(a.trim_prefix("--wait="))
		elif a.begins_with("--npc="):
			auto_npc = int(a.trim_prefix("--npc="))
		elif a.begins_with("--npc-look="):
			auto_npc_look = int(a.trim_prefix("--npc-look="))
		elif a.begins_with("--weapon="):
			auto_weapons.append(["main", int(a.trim_prefix("--weapon="))])
		elif a.begins_with("--offhand="):
			auto_weapons.append(["off", int(a.trim_prefix("--offhand="))])
		elif a.begins_with("--addon="):
			auto_addons.append(int(a.trim_prefix("--addon=")))
		elif a.begins_with("--anim="):
			auto_anim = int(a.trim_prefix("--anim="))
		elif a.begins_with("--time="):
			auto_time = float(a.trim_prefix("--time="))
		elif a.begins_with("--shot="):
			shot_path = a.trim_prefix("--shot=")
		elif a.begins_with("--export-dir="):
			export_dir = a.trim_prefix("--export-dir=")
		elif a == "--export":
			auto_export = true
	if shot_path != "":
		# A run for a screenshot ignores clicks in the list, so it shows the model it was asked for.
		list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if Game.native_missing():
		status.text = "The native module is not built: run setup.ps1 (or build native/ with CMake)."
		return
	dir_edit.text = Game.game_dir
	if Game.is_open:
		_on_opened(true, "")
	elif dir_edit.text != "":
		_open()


# ---- UI ----

func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)
	add_child(root)

	var top := HBoxContainer.new()
	root.add_child(top)
	dir_edit = LineEdit.new()
	dir_edit.placeholder_text = "Game folder (the one with .build.info)"
	dir_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(dir_edit)
	var open_b := Button.new()
	open_b.text = "Open"
	open_b.pressed.connect(_open)
	top.add_child(open_b)
	var browser_b := Button.new()
	browser_b.text = "Storage browser"
	browser_b.pressed.connect(func(): get_tree().change_scene_to_file("res://viewer/main.tscn"))
	top.add_child(browser_b)
	var export_b := Button.new()
	export_b.text = "Eksport glTF"
	export_b.pressed.connect(_export_glb)
	top.add_child(export_b)
	status = Label.new()
	status.text = "Open a game folder."
	status.clip_text = true
	root.add_child(status)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(split)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(320, 0)
	split.add_child(left)
	search = LineEdit.new()
	search.placeholder_text = "Search models by name (e.g. goatman, barrel, lilith)"
	search.text_changed.connect(func(_t): _fill_list())
	left.add_child(search)
	count_label = Label.new()
	left.add_child(count_label)
	list = ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.item_selected.connect(func(i): _load(int(list.get_item_metadata(i))))
	left.add_child(list)

	var right_split := HSplitContainer.new()
	split.add_child(right_split)

	var container := SubViewportContainer.new()
	container.stretch = true
	container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	container.custom_minimum_size = Vector2(400, 300)
	container.gui_input.connect(func(e):
		if camera.handle(e):
			container.accept_event())
	container.focus_mode = Control.FOCUS_CLICK
	right_split.add_child(container)
	viewport = SubViewport.new()
	viewport.msaa_3d = Viewport.MSAA_4X
	container.add_child(viewport)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.13, 0.14, 0.17)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.55, 0.6)
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	viewport.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.light_energy = 1.2
	viewport.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, 150, 0)
	fill.light_energy = 0.35
	viewport.add_child(fill)
	camera = OrbitCameraScript.new()
	viewport.add_child(camera)

	var panel := VBoxContainer.new()
	panel.custom_minimum_size = Vector2(300, 0)
	right_split.add_child(panel)
	var grid := GridContainer.new()
	grid.columns = 2
	panel.add_child(grid)
	var lod_l := Label.new()
	lod_l.text = "Level of detail"
	grid.add_child(lod_l)
	lod_spin = SpinBox.new()
	lod_spin.max_value = 10
	lod_spin.value_changed.connect(func(_v): _reload())
	grid.add_child(lod_spin)
	var look_l := Label.new()
	look_l.text = "Look"
	grid.add_child(look_l)
	look_spin = SpinBox.new()
	look_spin.max_value = 200
	look_spin.value_changed.connect(func(_v): _reload())
	grid.add_child(look_spin)
	var dye_l := Label.new()
	dye_l.text = "Dye"
	grid.add_child(dye_l)
	dye_pick = OptionButton.new()
	dye_pick.fit_to_longest_item = false
	dye_pick.custom_minimum_size.x = 120
	dye_pick.add_item("(as stored)", 0)
	dye_pick.item_selected.connect(func(_i): _reload())
	grid.add_child(dye_pick)
	bones_check = CheckBox.new()
	bones_check.text = "Show bones"
	bones_check.toggled.connect(func(_on): _update_bones())
	panel.add_child(bones_check)
	pbr_check = CheckBox.new()
	pbr_check.text = "Material maps (normal, roughness, metal, AO, emission)"
	pbr_check.button_pressed = true
	pbr_check.autowrap_mode = TextServer.AUTOWRAP_WORD
	pbr_check.toggled.connect(func(_on): _reload())
	panel.add_child(pbr_check)
	hardpoints_check = CheckBox.new()
	hardpoints_check.text = "Show hardpoints"
	hardpoints_check.toggled.connect(func(_on): _update_hardpoints())
	panel.add_child(hardpoints_check)
	cloth_check = CheckBox.new()
	cloth_check.text = "Simulate cloth"
	cloth_check.button_pressed = true
	cloth_check.toggled.connect(func(_on): _update_cloth())
	panel.add_child(cloth_check)
	var addon_row := HBoxContainer.new()
	panel.add_child(addon_row)
	var addon_b := Button.new()
	addon_b.text = "Find add-ons"
	addon_b.tooltip_text = "Actors showing this model and their add-on appearances. The first time reads every actor (about 40 s)."
	addon_b.pressed.connect(_find_addons)
	addon_row.add_child(addon_b)
	addon_label = Label.new()
	addon_label.clip_text = true
	addon_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	addon_row.add_child(addon_label)
	addon_list = ItemList.new()
	addon_list.custom_minimum_size = Vector2(0, 70)
	addon_list.select_mode = ItemList.SELECT_MULTI
	addon_list.multi_selected.connect(func(i, on): _pick_addon(addon_list.get_item_metadata(i), on))
	panel.add_child(addon_list)
	var weapon_row := HBoxContainer.new()
	panel.add_child(weapon_row)
	weapon_edit = LineEdit.new()
	weapon_edit.placeholder_text = "Weapon: item SNO or name"
	weapon_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	weapon_row.add_child(weapon_edit)
	for hand in ["main", "off"]:
		var b := Button.new()
		b.text = "Main hand" if hand == "main" else "Off hand"
		b.pressed.connect(func(): _weapon_from_edit(hand))
		weapon_row.add_child(b)
	var clear_b := Button.new()
	clear_b.text = "Clear"
	clear_b.pressed.connect(func():
		for h in weapon_nodes.keys():
			_drop_weapon(h))
	weapon_row.add_child(clear_b)
	var shot_b := Button.new()
	shot_b.text = "Save screenshot"
	shot_b.pressed.connect(func(): _screenshot("user://model_%d.png" % current_id))
	panel.add_child(shot_b)
	var anim_head := Label.new()
	anim_head.text = "Animations"
	panel.add_child(anim_head)
	anim_list = ItemList.new()
	anim_list.custom_minimum_size = Vector2(0, 180)
	anim_list.item_selected.connect(func(i): _load_anim(int(anim_list.get_item_metadata(i))))
	panel.add_child(anim_list)
	var row := HBoxContainer.new()
	panel.add_child(row)
	play_button = Button.new()
	play_button.text = "Pause"
	play_button.pressed.connect(_toggle_play)
	row.add_child(play_button)
	var perm_l := Label.new()
	perm_l.text = "Variant"
	row.add_child(perm_l)
	perm_spin = SpinBox.new()
	perm_spin.max_value = 0
	perm_spin.value_changed.connect(func(_v):
		if current_anim >= 0:
			_load_anim(current_anim))
	row.add_child(perm_spin)
	time_slider = HSlider.new()
	time_slider.step = 0.001
	time_slider.value_changed.connect(func(v):
		if player != null and not player.is_playing():
			player.seek(v, true)
			_apply_root_motion(v))
	panel.add_child(time_slider)
	anim_label = Label.new()
	anim_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	panel.add_child(anim_label)
	var help := Label.new()
	help.text = "Left drag: turn. Right drag: move. Wheel: zoom. F: frame."
	help.autowrap_mode = TextServer.AUTOWRAP_WORD
	help.modulate = Color(0.7, 0.7, 0.7)
	panel.add_child(help)
	info = RichTextLabel.new()
	info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	info.custom_minimum_size = Vector2(0, 120)
	info.selection_enabled = true
	info.bbcode_enabled = true
	panel.add_child(info)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and camera.handle(event):
		get_viewport().set_input_as_handled()


# ---- storage ----

func _open() -> void:
	if Game.busy:
		return
	status.text = "Opening %s (one to two minutes)..." % dir_edit.text
	Game.open(dir_edit.text)


func _on_opened(ok: bool, message: String) -> void:
	_trace("opened: %s %s" % [ok, message])
	if not ok:
		status.text = message
		return
	status.text = "Reading the list of models..." + ("  " + message if message != "" else "")
	Game.run(func():
		var models: Array = Game.storage.toc_entries(APPEARANCE_GROUP)
		# 388 names of group 9 are only spaces: shown as "(no name)", at the end.
		for e in models:
			e.name = String(e.name).strip_edges()
		var mats := {}
		for e in Game.storage.toc_entries(MATERIAL_GROUP):
			mats[e.id] = e.name
		models.sort_custom(func(a, b):
			if (a.name == "") != (b.name == ""):
				return b.name == ""
			return a.name.naturalnocasecmp_to(b.name) < 0)
		return [models, mats, Game.storage.dyes()],
		func(r):
			entries = r[0]
			material_names = r[1]
			_fill_dyes(r[2])
			status.text = "%d models. %s" % [entries.size(), message if message != "" else "Pick one on the left."]
			_fill_list()
			if auto_npc >= 0:
				_open_npc(auto_npc, auto_npc_look)
			elif auto_model >= 0:
				_load(auto_model))


func _fill_dyes(dyes: Array) -> void:
	dyes.sort_custom(func(a, b): return String(a.name).naturalnocasecmp_to(String(b.name)) < 0)
	for d in dyes:
		var img := Image.create(16, 16, false, Image.FORMAT_RGB8)
		var sw: Array = d.swatch
		for q in 4:  # the four wardrobe swatches as quarters
			img.fill_rect(Rect2i((q % 2) * 8, (q / 2) * 8, 8, 8), sw[q] if q < sw.size() else Color.BLACK)
		dye_pick.add_icon_item(ImageTexture.create_from_image(img), String(d.name) + (" (hidden)" if d.hidden else ""), int(d.id))
		if int(d.id) == auto_dye:
			dye_pick.select(dye_pick.item_count - 1)


func _fill_list() -> void:
	list.clear()
	var q := search.text.strip_edges().to_lower()
	var shown := 0
	var found := 0
	for e in entries:
		if q != "" and not String(e.name).to_lower().contains(q):
			continue
		found += 1
		if shown < LIST_LIMIT:
			var i := list.add_item("%s  (%d)" % [e.name if e.name != "" else "(no name)", e.id])
			list.set_item_metadata(i, e.id)
			shown += 1
	count_label.text = "%d found%s" % [found, (", first %d shown" % LIST_LIMIT) if found > LIST_LIMIT else ""]


# ---- model ----

func _reload() -> void:
	if current_id >= 0:
		_load(current_id)


func _load(id: int) -> void:
	if not Game.has_definitions:
		status.text = "Models need the definitions table (--defs= or SW_DEFS)."
		return
	var pbr := pbr_check.button_pressed
	var lod := int(lod_spin.value)
	var look := int(look_spin.value)
	var dye := dye_pick.get_selected_id() if dye_pick.selected >= 0 else 0
	if Game.busy:
		pending = {"id": id, "lod": lod, "look": look}
		return
	current_id = id
	status.text = "Loading model %d..." % id
	var t0 := Time.get_ticks_msec()
	Game.run(func():
		Game.storage.set_dye(dye)
		var glb: PackedByteArray = Game.storage.model_glb(id, lod, look, pbr)
		var err: String = Game.storage.get_error() if glb.is_empty() else ""
		return [glb, Game.storage.model_info(id), err],
		func(r): _show(id, r[0], r[1], r[2], Time.get_ticks_msec() - t0))


func _show(id: int, glb: PackedByteArray, minfo: Dictionary, err: String, ms: int) -> void:
	if model_root != null:
		model_root.queue_free()
		model_root = null
		skeleton = null
		bones_overlay = null
		player = null
	hardpoint_nodes = []
	cloth_mods = []
	addon_nodes = {}
	weapon_nodes = {}
	npc_parts = []
	addon_list.clear()
	addon_label.text = ""
	model_info = minfo
	_trace("model %d shown (%d bytes)" % [id, glb.size()])
	last_glb = glb
	last_id = id
	if auto_export and not glb.is_empty():
		_export_glb()
	if glb.is_empty():
		status.text = "Model %d: %s" % [id, err]
		info.text = ""
		if shot_path != "":
			printerr("model %d: %s" % [id, err])
			get_tree().quit(1)
		_next()
		return
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_buffer(glb, "", state) != OK:
		status.text = "Model %d: the GLB does not read" % id
		_next()
		return
	model_root = doc.generate_scene(state)
	viewport.add_child(model_root)
	var meshes := model_root.find_children("*", "MeshInstance3D", true, false)
	var skels := model_root.find_children("*", "Skeleton3D", true, false)
	skeleton = skels[0] if skels.size() > 0 else null
	var box := AABB()
	var first := true
	var verts := 0
	for m in meshes:
		var mi := m as MeshInstance3D
		var b := mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
		for s in mi.mesh.get_surface_count():
			verts += (mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	if not first:
		camera.frame(box)
	lod_spin.max_value = maxi(int(minfo.get("lods", 1)) - 1, 0)
	look_spin.max_value = maxi(int(minfo.get("looks", 1)) - 1, 0)
	var text := "[b]%s[/b]\nSNO %d, group 9\n\n" % [minfo.get("name", "?"), id]
	text += "Levels of detail: %d (shown %d)\nLooks: %d (shown %d)\nBones: %d\n" % [
		minfo.get("lods", 0), int(lod_spin.value), minfo.get("looks", 0), int(look_spin.value), minfo.get("bones", 0)]
	text += "Meshes drawn: %d, vertices %d\nSize: %.2f x %.2f x %.2f\n" % [meshes.size(), verts, box.size.x, box.size.z, box.size.y]
	text += "Loaded in %d ms\n\n[b]Materials[/b] (all looks)\n" % ms
	for mat in minfo.get("materials", []):
		text += "%d  %s\n" % [mat, material_names.get(mat, "")]
	var hps: Array = minfo.get("hardpoints", [])
	var named := 0
	for h in hps:
		named += 1 if h.name != "" else 0
	text += "\n[b]Hardpoints[/b]: %d (%d named)\n" % [hps.size(), named]
	for h in hps:
		text += "%s  on %s\n" % [h.name if h.name != "" else "%08x" % h.hash, h.bone if h.bone != "" else "the model"]
	var cl: Array = minfo.get("cloth", [])
	text += "\n[b]Cloth[/b]: %d pieces\n" % cl.size()
	for c in cl:
		var fol := 0
		for f in c.follower:
			fol += 1 if f >= 0 else 0
		text += "%s: LOD %d, %d particles (%d kinematic), %d constraints, %d bones follow, %d capsules, tuning %s\n" % [
			c.name, c.lod, c.vertices, c.kinematic, c.lengths.size(), fol, c.capsules.size(), Array(c.tuning)]
	info.text = text
	status.text = "Model %d: %s" % [id, minfo.get("name", "")]
	_update_bones()
	_update_hardpoints()
	_update_cloth()
	_list_anims(id)


# ---- animations ----

func _list_anims(id: int) -> void:
	anim_list.clear()
	anims = []
	anim_label.text = ""
	if skeleton == null:
		anim_label.text = "No skeleton: no animations."
		_after_model()
		return
	anim_label.text = "Finding animations (the first time indexes all of them)..."
	Game.run(func(): return Game.storage.model_animations(id),
		func(list):
			if id != current_id:
				return
			anims = list
			for a in anims:
				var i := anim_list.add_item(a.name)
				anim_list.set_item_metadata(i, a.id)
			anim_label.text = "%d animations. Pick one to play." % anims.size()
			_after_model())


func _after_model() -> void:
	_trace("after model; add-ons left %d, weapons left %d" % [auto_addons.size(), auto_weapons.size()])
	if not npc_pending.is_empty() and int(npc_pending.appearance) == current_id:
		var n := npc_pending
		npc_pending = {}
		_dress_npc(n, _after_model)
		return
	if not auto_weapons.is_empty():
		var w: Array = auto_weapons.pop_front()
		_attach_weapon(w[0], w[1], _after_model)
		return
	if not auto_addons.is_empty():
		var app: int = auto_addons.pop_front()
		var id := current_id
		var lod := int(lod_spin.value)
		var pbr := pbr_check.button_pressed
		Game.run(func(): return Game.storage.model_glb(app, lod, 0, pbr),
			func(glb):
				_attach_addon(id, app, glb)
				_after_model())
		return
	if auto_anim >= 0:
		var a := auto_anim
		auto_anim = -1
		_load_anim(a)
		return
	if shot_path != "":
		_auto_shot()
	_next()


func _load_anim(anim_id: int) -> void:
	if skeleton == null or model_root == null:
		return
	if anim_id != current_anim:
		perm_spin.set_value_no_signal(0)
	current_anim = anim_id
	var app := current_id
	var perm := int(perm_spin.value)
	anim_label.text = "Loading animation %d..." % anim_id
	if not Game.run(func(): return [Game.storage.animation_clip(anim_id, app, perm), Game.storage.get_error()],
			func(r): _play_clip(anim_id, app, r[0], r[1])):
		anim_label.text = "Busy; pick it again in a moment."


func _play_clip(anim_id: int, app: int, clip: Dictionary, err: String) -> void:
	if app != current_id or model_root == null or skeleton == null:
		return
	if clip.is_empty():
		anim_label.text = "Animation %d: %s" % [anim_id, err]
		_after_anim()
		return
	var keys: int = clip.keys
	var fps: float = clip.fps
	var built := ClipAnim.build(clip, model_root, skeleton)
	var anim: Animation = built[0]
	var bound: int = built[1]
	if player == null:
		player = AnimationPlayer.new()
		model_root.add_child(player)
	var lib := AnimationLibrary.new()
	lib.add_animation("clip", anim)
	if player.has_animation_library(""):
		player.remove_animation_library("")
	player.add_animation_library("", lib)
	player.play("clip")
	play_button.text = "Pause"
	rm_base = model_root.transform
	rm_offset = clip.get("root_offset", [])
	rm_yaw = clip.get("facing_yaw", [])
	rm_fps = maxf(float(clip.get("fps", 30.0)), 1.0)
	time_slider.max_value = anim.length
	perm_spin.max_value = maxi(int(clip.permutations) - 1, 0)
	anim_label.text = "%s\n%d keys at %.0f fps (%.2f s), %s; bones driven %d of %d; variant %d of %d" % [
		clip.name, keys, fps, anim.length, "loops" if clip.loop else "plays once", bound, skeleton.get_bone_count(),
		int(perm_spin.value) + 1, int(clip.permutations)]
	_after_anim()


func _after_anim() -> void:
	if shot_path == "":
		return
	if auto_wait > 0.0 and player != null:
		if auto_time >= 0.0:
			player.seek(auto_time, true)
		await get_tree().create_timer(auto_wait).timeout
		_trace("played %.1f s more, at %.2f s" % [auto_wait, player.current_animation_position])
		for m in cloth_mods:
			_trace("cloth %s" % m.stats())
	elif auto_time >= 0.0 and player != null:
		player.pause()
		player.seek(auto_time, true)
		time_slider.set_value_no_signal(auto_time)
		_apply_root_motion(auto_time)
	_auto_shot()


func _toggle_play() -> void:
	if player == null or not player.has_animation("clip"):
		return
	if player.is_playing():
		player.pause()
		play_button.text = "Play"
		time_slider.set_value_no_signal(player.current_animation_position)
	else:
		player.play("clip")
		play_button.text = "Pause"


func _root_f(t: float, count: int) -> float:
	var n := maxi(count - 1, 0)
	if n == 0:
		return 0.0
	return clampf(t * rm_fps, 0.0, float(n))


## M4: move/rotate the whole model by the clip's root motion at time t. The offset is in the
## model's local +X (forward); it is applied after rotating by facing_yaw, so it follows the turn.
func _apply_root_motion(t: float) -> void:
	if rm_offset.is_empty() and rm_yaw.is_empty():
		return
	model_root.transform = rm_base
	if not rm_yaw.is_empty():
		var f := _root_f(t, rm_yaw.size())
		var i := int(f)
		var j := mini(i + 1, rm_yaw.size() - 1)
		var a := f - float(i)
		model_root.rotate_y(lerpf(float(rm_yaw[i]), float(rm_yaw[j]), a))
	if not rm_offset.is_empty():
		var f := _root_f(t, rm_offset.size())
		var i := int(f)
		var j := mini(i + 1, rm_offset.size() - 1)
		var a := f - float(i)
		var off := (rm_offset[i] as Vector3).lerp(rm_offset[j] as Vector3, a)
		model_root.translate(off)


func _process(_delta: float) -> void:
	if player != null and player.is_playing():
		time_slider.set_value_no_signal(player.current_animation_position)
		_apply_root_motion(player.current_animation_position)
	if bones_overlay != null and player != null:
		_update_bones()


func _next() -> void:
	if pending.is_empty():
		return
	var p := pending
	pending = {}
	lod_spin.set_value_no_signal(p.lod)
	look_spin.set_value_no_signal(p.look)
	_load(p.id)


func _update_bones() -> void:
	if bones_overlay != null:
		bones_overlay.queue_free()
		bones_overlay = null
	if skeleton == null or not bones_check.button_pressed:
		return
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for b in skeleton.get_bone_count():
		var p := skeleton.get_bone_parent(b)
		if p < 0:
			continue
		im.surface_add_vertex(skeleton.get_bone_global_pose(p).origin)
		im.surface_add_vertex(skeleton.get_bone_global_pose(b).origin)
	im.surface_end()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.75, 0.2)
	mat.no_depth_test = true
	mat.render_priority = 10
	bones_overlay = MeshInstance3D.new()
	bones_overlay.mesh = im
	bones_overlay.material_override = mat
	skeleton.add_child(bones_overlay)


# ---- hardpoints, cloth, add-ons (docs/07 A10-A12) ----

func _update_hardpoints() -> void:
	for n in hardpoint_nodes:
		n.queue_free()
	hardpoint_nodes = []
	if skeleton == null or not hardpoints_check.button_pressed:
		return
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.3, 0.9, 1.0)
	mat.no_depth_test = true
	mat.render_priority = 11
	var dot := SphereMesh.new()
	dot.radius = 0.02
	dot.height = 0.04
	for h in model_info.get("hardpoints", []):
		# In model space at the bind pose: kept relative to its bone so that it follows the animation.
		var b := skeleton.find_bone(h.bone) if h.bone != "" else -1
		var at := Transform3D(Basis(h.rotation), h.position)
		var parent: Node3D = skeleton
		if b >= 0:
			var att := BoneAttachment3D.new()
			att.bone_name = h.bone
			skeleton.add_child(att)
			hardpoint_nodes.append(att)
			parent = att
			at = skeleton.get_bone_global_rest(b).affine_inverse() * at
		var marker := MeshInstance3D.new()
		marker.mesh = dot
		marker.material_override = mat
		marker.transform = at
		var label := Label3D.new()
		label.text = h.name.trim_prefix("hp_") if h.name != "" else "%08x" % h.hash
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.font_size = 18
		label.pixel_size = 0.0025
		label.modulate = Color(0.6, 0.95, 1.0)
		label.render_priority = 12
		label.position = Vector3(0, 0, 0.03)
		marker.add_child(label)
		parent.add_child(marker)
		if parent == skeleton:
			hardpoint_nodes.append(marker)


func _update_cloth() -> void:
	for m in cloth_mods:
		m.queue_free()
	cloth_mods = []
	if skeleton == null or not cloth_check.button_pressed:
		return
	var look := int(look_spin.value)
	for c in model_info.get("cloth", []):
		if int(c.lod) != int(lod_spin.value):
			continue
		var tuning := {}
		var tunings: PackedInt32Array = c.tuning
		var sno := tunings[look] if look < tunings.size() else (tunings[0] if tunings.size() > 0 else -1)
		if sno > 0:
			var rec = JSON.parse_string(Game.storage.record_json(sno))
			if rec is Dictionary and rec.has("tClothTuning"):
				tuning = rec.tClothTuning
		var m = ClothModifierScript.new()
		m.setup(c, skeleton, tuning)
		skeleton.add_child(m)
		cloth_mods.append(m)


func _find_addons() -> void:
	if current_id < 0:
		return
	var id := current_id
	addon_label.text = "Reading actors..."
	if not Game.run(func(): return Game.storage.model_actors(id),
			func(actors):
				if id != current_id:
					return
				addon_list.clear()
				var seen := {}
				var loadouts := 0
				for ac in actors:
					for o in ac.addons:
						if seen.has(o.appearance):
							continue
						seen[o.appearance] = true
						var i := addon_list.add_item("%s  (%d)" % [o.name, o.appearance])
						addon_list.set_item_metadata(i, {"addon": o.appearance})
					if int(ac.get("npc_set", -1)) > 0:
						for k in maxi(int(ac.npc_looks), 1):
							var i := addon_list.add_item("NPC %s%s" % [ac.name, (" look %d" % k) if int(ac.npc_looks) > 1 else ""])
							addon_list.set_item_metadata(i, {"npc": ac.id, "look": k})
					for l in ac.loadouts:
						var key := "%d/%d" % [l.main_hand, l.off_hand]
						if seen.has(key):
							continue
						seen[key] = true
						loadouts += 1
						var i := addon_list.add_item("Weapons of %s: %s + %s" % [ac.name, _item_name(l.main_hand), _item_name(l.off_hand)])
						addon_list.set_item_metadata(i, {"main": l.main_hand, "off": l.off_hand})
				addon_label.text = "%d actors, %d add-ons, %d loadouts" % [actors.size(), seen.size() - loadouts, loadouts]):
		addon_label.text = "Busy; try again in a moment."


func _pick_addon(meta: Dictionary, on: bool) -> void:
	if meta.has("npc"):
		_undress_npc()
		if on:
			var actor := int(meta.npc)
			var look := int(meta.look)
			if not Game.run(func(): return Game.storage.npc(actor, look), func(n): _dress_npc(n)):
				addon_label.text = "Busy; try again in a moment."
		return
	if meta.has("addon"):
		_toggle_addon(int(meta.addon), on)
		return
	for hand in ["main", "off"]:
		if not on or int(meta[hand]) <= 0:
			_drop_weapon(hand)
	if on:
		if int(meta.main) > 0:
			_attach_weapon("main", int(meta.main), func():
				if int(meta.off) > 0:
					_attach_weapon("off", int(meta.off)))
		elif int(meta.off) > 0:
			_attach_weapon("off", int(meta.off))


# --npc: the actor's own appearance is the skeleton (often npcM_base_invisible); its body is put on it.
func _open_npc(actor: int, look: int) -> void:
	Game.run(func(): return [Game.storage.npc(actor, look), Game.storage.get_error()],
		func(r):
			var n: Dictionary = r[0]
			if n.is_empty() or int(n.get("appearance", -1)) <= 0:
				status.text = "NPC %d: %s" % [actor, r[1]]
				if shot_path != "":
					printerr("npc %d: %s" % [actor, r[1]])
					get_tree().quit(1)
				return
			npc_pending = n
			_trace("npc %d %s: skeleton %d, %d parts" % [actor, n.name, n.appearance, n.parts.size()])
			_load(int(n.appearance)))


func _undress_npc() -> void:
	for app in npc_parts:
		if addon_nodes.has(app):
			for node in addon_nodes[app]:
				node.queue_free()
			addon_nodes.erase(app)
	npc_parts = []
	for h in weapon_nodes.keys():
		_drop_weapon(h)


# A14: each part's GLB is drawn on the skeleton (as an add-on), then the first loadout's weapons.
func _dress_npc(n: Dictionary, then: Callable = Callable()) -> void:
	var id := current_id
	var lod := int(lod_spin.value)
	var pbr := pbr_check.button_pressed
	var parts: Array = n.get("parts", [])
	var started := Game.run(func():
		var glbs := []
		for p in parts:
			glbs.append(Game.storage.model_glb(int(p.appearance), lod, 0, pbr))
		return glbs,
		func(glbs):
			if id != current_id:
				return
			var names := []
			for i in parts.size():
				var app := int(parts[i].appearance)
				_attach_addon(id, app, glbs[i])
				npc_parts.append(app)
				names.append("%s %s" % [parts[i].suffix, parts[i].name])
			addon_label.text = "NPC %s: %d parts" % [n.get("name", ""), parts.size()]
			_frame_all()
			_trace("npc body: %s" % ", ".join(names))
			var lo: Array = n.get("loadouts", [])
			var after := func():
				if then.is_valid():
					then.call()
			if lo.is_empty():
				after.call()
				return
			var main := int(lo[0].main_hand)
			var off := int(lo[0].off_hand)
			var do_off := func():
				if off > 0:
					_attach_weapon("off", off, after)
				else:
					after.call()
			if main > 0:
				_attach_weapon("main", main, do_off)
			else:
				do_off.call())
	if not started:
		addon_label.text = "Busy; try again in a moment."


func _item_name(item: int) -> String:
	if item <= 0:
		return "-"
	if item_names.is_empty():
		for e in Game.storage.toc_entries(73):
			item_names[int(e.id)] = String(e.name)
	return item_names.get(item, str(item))


func _weapon_from_edit(hand: String) -> void:
	var t := weapon_edit.text.strip_edges()
	if t == "":
		return
	var item := int(t) if t.is_valid_int() else -1
	if item < 0:
		_item_name(1)  # fills item_names
		for id in item_names:
			if String(item_names[id]).to_lower() == t.to_lower():
				item = id
				break
	if item < 0:
		addon_label.text = "No item named %s" % t
		return
	_attach_weapon(hand, item)


func _drop_weapon(hand: String) -> void:
	if weapon_nodes.has(hand):
		weapon_nodes[hand].queue_free()
		weapon_nodes.erase(hand)


# A13b: the hand's hardpoint; hp_shield is only a fallback for shields.
func _hand_hardpoint(hand: String, type_name: String) -> Dictionary:
	var order := ["hp_rightweapon", "hp_righthand"]
	if hand == "off":
		order = ["hp_leftweapon", "hp_lefthand"]
		if type_name.to_lower().contains("shield"):
			order.push_back("hp_shield")
	for want in order:
		for h in model_info.get("hardpoints", []):
			if h.name == want:
				return h
	return {}


func _attach_weapon(hand: String, item: int, then: Callable = Callable()) -> void:
	if skeleton == null:
		if then.is_valid():
			then.call()
		return
	var id := current_id
	var lod := int(lod_spin.value)
	var pbr := pbr_check.button_pressed
	var started := Game.run(func():
		var look: Dictionary = Game.storage.item_look(item)
		var glb := PackedByteArray()
		if int(look.get("appearance", -1)) > 0:
			glb = Game.storage.model_glb(int(look.appearance), mini(lod, 1), 0, pbr)
		return [look, glb, Game.storage.get_error()],
		func(r):
			_place_weapon(id, hand, item, r[0], r[1], r[2])
			if then.is_valid():
				then.call())
	if not started:
		addon_label.text = "Busy; try again in a moment."


# The weapon's model space has its grip at the origin and the blade along +X (A13b). It is held at
# the hardpoint: its root's turn from Z-up to Y-up is undone, so its axes are the skeleton's.
func _place_weapon(id: int, hand: String, item: int, look: Dictionary, glb: PackedByteArray, err: String) -> void:
	if id != current_id or skeleton == null:
		return
	_drop_weapon(hand)
	if glb.is_empty():
		addon_label.text = "Item %d: %s" % [item, err if err != "" else "no model"]
		return
	var hp := _hand_hardpoint(hand, String(look.get("type_name", "")))
	if hp.is_empty():
		addon_label.text = "This model has no hand hardpoint for %s" % look.get("name", item)
		return
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_buffer(glb, "", state) != OK:
		addon_label.text = "Item %d: the GLB does not read" % item
		return
	var scene := doc.generate_scene(state)
	for c in scene.get_children():
		if c is Node3D:
			(c as Node3D).transform = Transform3D.IDENTITY
	var at := Transform3D(Basis(hp.rotation), hp.position)
	var holder: Node3D
	var b := skeleton.find_bone(hp.bone) if hp.bone != "" else -1
	if b >= 0:
		var att := BoneAttachment3D.new()
		att.bone_name = hp.bone
		skeleton.add_child(att)
		var inner := Node3D.new()
		inner.transform = skeleton.get_bone_global_rest(b).affine_inverse() * at
		att.add_child(inner)
		inner.add_child(scene)
		holder = att
	else:
		var inner := Node3D.new()
		inner.transform = at
		skeleton.add_child(inner)
		inner.add_child(scene)
		holder = inner
	weapon_nodes[hand] = holder
	addon_label.text = "%s: %s (%s) at %s" % ["Main hand" if hand == "main" else "Off hand", look.get("name", item), look.get("type_name", ""), hp.name]
	_trace("weapon %s %d %s at %s" % [hand, item, look.get("name", ""), hp.name])


func _toggle_addon(app: int, on: bool) -> void:
	if addon_nodes.has(app):
		for n in addon_nodes[app]:
			n.queue_free()
		addon_nodes.erase(app)
	if not on or skeleton == null:
		return
	var id := current_id
	var lod := int(lod_spin.value)
	var pbr := pbr_check.button_pressed
	if not Game.run(func(): return Game.storage.model_glb(app, lod, 0, pbr),
			func(glb): _attach_addon(id, app, glb)):
		addon_label.text = "Busy; pick it again in a moment."


# An add-on appearance (or an NPC body part) keeps its own skeleton, which follows the model's
# bone by bone name (pose_follower.gd): skins bind by bone index, and a part may have bones the
# model lacks (a coat's cloth bones) or lack some it has.
func _attach_addon(id: int, app: int, glb: PackedByteArray) -> void:
	if id != current_id or skeleton == null or glb.is_empty():
		return
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_buffer(glb, "", state) != OK:
		addon_label.text = "Add-on %d does not read" % app
		return
	var scene := doc.generate_scene(state)
	model_root.add_child(scene)
	var missing := 0
	var meshes := scene.find_children("*", "MeshInstance3D", true, false).size()
	var other := scene.find_children("*", "Skeleton3D", true, false)
	if other.size() > 0:
		var follow = PoseFollowerScript.new()
		scene.add_child(follow)
		missing = follow.setup(skeleton, other[0])
	addon_nodes[app] = [scene]
	addon_label.text = "Add-on %d: %d meshes%s" % [app, meshes, (", %d bones of its own" % missing) if missing else ""]
	_trace("add-on %d: %d meshes, %d bones not on the model" % [app, meshes, missing])


# Frames the camera on every mesh of the model, add-ons and body parts included.
func _frame_all() -> void:
	if model_root == null:
		return
	var box := AABB()
	var first := true
	for m in model_root.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi.mesh == null:
			continue
		var b := mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if not first:
		camera.frame(box)


# Progress lines for command-line runs (--shot).
func _trace(what: String) -> void:
	if shot_path != "":
		print("[models %d ms] %s" % [Time.get_ticks_msec(), what])


func _screenshot(path: String) -> void:
	var img := viewport.get_texture().get_image()
	if img and img.save_png(path) == OK:
		status.text = "Saved " + ProjectSettings.globalize_path(path)


func _auto_shot() -> void:
	for i in 6:
		await get_tree().process_frame
	_screenshot(shot_path)
	var win := get_viewport().get_texture().get_image()
	win.save_png(shot_path.get_basename() + "_window.png")
	print("screenshot: " + shot_path)
	get_tree().quit()


## The shown model as glTF 2.0 (binary .glb: meshes, skeleton, materials and textures as the
## viewer gets them from SwStorage.model_glb) in <export dir>/models.
func _export_glb() -> void:
	if last_glb.is_empty():
		return
	var name := String(Game.storage.sno_info(last_id).get("name", str(last_id))).validate_filename()
	var dir := ProjectSettings.globalize_path(export_dir).path_join("models")
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join("%s_%d.glb" % [name, last_id])
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		status.text = "Cannot write " + path
		return
	f.store_buffer(last_glb)
	f.close()
	status.text = "Zapisano %s (%d KB)" % [path, last_glb.size() / 1024]
	print("models: exported ", path)
