# DevTools: the stable (docs/10 M16). A mount (horse, cat or chimera, from the MountItem reins)
# with armour on its own skeleton (HorseArmor, CatArmor) and a trophy at its hp_trophy points,
# standing or moving in place at a chosen gait (walk, trot, canter, gallop), with a hero of a
# chosen class riding it (its class's riding clips for that kind of mount); or a companion (pet).
# At a gait the mount rides along the ground at the clip's own pace, the camera following it;
# The mount's and the rider's cloth (mane, tail, cape, skirts) is simulated (cloth_modifier.gd).
# A/D (or the arrows) swing the way it is to go; it turns after it at the game's mount turn
# speeds (DynamicMovementData MOUNT_UPDATED), with the gait's turning clips for mount and rider.
# Lists come from the items (native mount_gear).
#
# For checks without a person: -- [--mount=<actor>] [--armour=<appearance>] [--trophy=<appearance>]
#   [--pet=<actor>] [--rider=<class 0-7>] [--male] [--gait=<0-4>] [--still] [--ride-time=<seconds>]
#   [--turn=L|R]
#   [--yaw=<degrees>] [--shot=<file.png>]
extends Control

const HeroBody := preload("res://viewer/hero_body.gd")
const OrbitCameraScript := preload("res://viewer/orbit_camera.gd")
const BrowserScript := preload("res://viewer/browser.gd")
const PoseFollowerScript := preload("res://viewer/pose_follower.gd")
const ClipAnim := preload("res://viewer/clip_anim.gd")
const ClothModifierScript := preload("res://viewer/cloth_modifier.gd")
const Ragdoll := preload("res://viewer/ragdoll.gd")
const WardrobeScript := preload("res://viewer/wardrobe.gd")
const POSE_KEYS := ["AnimKey_Neutral", "AI_Idle", "AnimKey_Mount_ReinsDroppedIdle"]
# gaits: name, the mount's key, the rider's key (its class's riding set for that kind of mount, 10 M16)
const GAITS := [
	["postój", "AnimKey_Neutral", "AnimKey_Neutral_Mount"], ["stęp", "AnimKey_Walk", "AnimKey_Walk_Mount"],
	["kłus", "AnimKey_Trot", "AnimKey_Trot"], ["cwał", "AnimKey_Cantor", "AnimKey_Cantor"],
	["galop", "AnimKey_Gallop", "AnimKey_Gallop"],
]
const MOUNT_TYPES := {"horse": 0, "cat": 1, "chimera": 2}
const ROWS := ["Wierzchowiec", "Zbroja", "Trofeum", "Zwierzak"]
const SWEEP := PI / 2          # rad/s: how fast A/D swing the way to go (the viewer's own input)
const MOVEMENT_ROW := "MOUNT_UPDATED"

var status: Label
var picks: Array[OptionButton] = []
var rider_pick: OptionButton
var male_check: CheckBox
var gait_pick: OptionButton
var move_check: CheckBox
var ground: MeshInstance3D
var motion := {}              # "", "L", "R": {pace m/s, heading (local), turn rad/s}, from _motion
var feet_y := 0.0             # the lowest a foot gets over the cycle (the ground)
var steer := ""               # "", "L" or "R": the clips playing
var dyn := {}                 # the mount's DynamicMovementData row (turn speeds by facing error)
var target_yaw := 0.0         # the way to go (world yaw); the mount's own is shown.rotation.y
var turn_rate := 0.0          # rad/s, the last frame's
var auto_steer := ""          # --turn
var player_m: AnimationPlayer
var player_r: AnimationPlayer
var hps_now: Array = []       # the shown mount's hardpoints
var ride_time := 0.0          # --ride-time: seconds ridden before the shot
var viewport: SubViewport
var camera: OrbitCamera
var shown: Node3D
var gear: Array = []         # mount_gear(): 4 Arrays
var item_names := {}
var loading := false
var again := false
var shot_path := ""
var auto := [0, 0, 0, 0]     # --mount, --armour, --trophy, --pet
var auto_rider := -1


func _ready() -> void:
	_build_ui()
	for a in OS.get_cmdline_user_args() + Game.extra_args:
		for k in 4:
			var key: String = ["--mount=", "--armour=", "--trophy=", "--pet="][k]
			if a.begins_with(key):
				auto[k] = int(a.trim_prefix(key))
		if a.begins_with("--rider="):
			auto_rider = int(a.trim_prefix("--rider="))
		elif a == "--male":
			male_check.button_pressed = true
		elif a == "--still":
			move_check.button_pressed = false
		elif a.begins_with("--turn="):
			auto_steer = a.trim_prefix("--turn=").to_upper()
		elif a.begins_with("--ride-time="):
			ride_time = float(a.trim_prefix("--ride-time="))
		elif a.begins_with("--gait="):
			gait_pick.select(clampi(int(a.trim_prefix("--gait=")), 0, GAITS.size() - 1))
		elif a.begins_with("--shot="):
			shot_path = a.trim_prefix("--shot=")
		elif a.begins_with("--yaw="):
			camera.yaw = PI / 2 + deg_to_rad(float(a.trim_prefix("--yaw=")))
	if Game.native_missing():
		status.text = "The native module is not built: run setup.ps1 (or build native/ with CMake)."
		return
	Game.opened.connect(_on_opened)
	if Game.is_open:
		_on_opened(true, "")
	elif Game.game_dir != "":
		Game.open(Game.game_dir)
	else:
		status.text = "No game folder (--game= or SW_GAME_DIR)."


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	var top := HBoxContainer.new()
	root.add_child(top)
	var back := Button.new()
	back.text = "Menu"
	back.pressed.connect(func(): get_tree().change_scene_to_file("res://viewer/menu.tscn"))
	top.add_child(back)
	status = Label.new()
	status.text = "Otwieram grę..."
	status.clip_text = true
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(status)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(split)
	var panel := VBoxContainer.new()
	panel.custom_minimum_size = Vector2(360, 0)
	split.add_child(panel)
	var grid := GridContainer.new()
	grid.columns = 2
	panel.add_child(grid)
	for k in ROWS.size():
		var l := Label.new()
		l.text = ROWS[k]
		grid.add_child(l)
		var o := OptionButton.new()
		o.fit_to_longest_item = false
		o.custom_minimum_size.x = 220
		o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		o.item_selected.connect(func(_i): _on_pick(k))
		picks.append(o)
		grid.add_child(o)
	var l2 := Label.new()
	l2.text = "Jeździec"
	grid.add_child(l2)
	rider_pick = OptionButton.new()
	rider_pick.add_item("(brak)", -1)
	for i in WardrobeScript.CLASSES.size():
		rider_pick.add_item(WardrobeScript.CLASSES[i][0], i)
	rider_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rider_pick.item_selected.connect(func(_i): _show())
	grid.add_child(rider_pick)
	grid.add_child(Control.new())
	var checks := HBoxContainer.new()
	male_check = CheckBox.new()
	male_check.text = "mężczyzna"
	male_check.toggled.connect(func(_on): _show())
	checks.add_child(male_check)
	move_check = CheckBox.new()
	move_check.text = "jedzie"
	move_check.button_pressed = true
	move_check.tooltip_text = "Wierzchowiec przesuwa się w tempie swojego chodu; kamera jedzie za nim."
	move_check.toggled.connect(func(_on): _show())
	checks.add_child(move_check)
	grid.add_child(checks)
	var l3 := Label.new()
	l3.text = "Chód"
	grid.add_child(l3)
	gait_pick = OptionButton.new()
	for g in GAITS:
		gait_pick.add_item(g[0])
	gait_pick.item_selected.connect(func(_i): _show())
	grid.add_child(gait_pick)
	var note := Label.new()
	note.text = "Zbroja i trofeum dotyczą wierzchowca; wybrany zwierzak zastępuje go na scenie."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(note)

	var container := SubViewportContainer.new()
	container.stretch = true
	container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	container.gui_input.connect(func(e):
		if camera.handle(e):
			container.accept_event())
	split.add_child(container)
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
	sun.rotation_degrees = Vector3(-40, -25, 0)
	sun.light_energy = 1.2
	viewport.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, 150, 0)
	fill.light_energy = 0.35
	viewport.add_child(fill)
	camera = OrbitCameraScript.new()
	camera.yaw = PI / 2
	camera.pitch = -0.1
	viewport.add_child(camera)
	ground = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(80, 80)
	ground.mesh = plane
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	for y in 64:
		for x in 64:
			img.set_pixel(x, y, Color(0.30, 0.29, 0.26) if (x / 32 + y / 32) % 2 == 0 else Color(0.24, 0.23, 0.21))
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.uv1_scale = Vector3(40, 40, 1)  # 2 m squares
	mat.roughness = 1.0
	ground.material_override = mat
	ground.visible = false
	viewport.add_child(ground)


func _on_opened(ok: bool, message: String) -> void:
	if not ok:
		status.text = message
		return
	if not Game.has_definitions:
		status.text = "Stajnia potrzebuje tabeli definicji (--defs= lub SW_DEFS)."
		return
	status.text = "Czytam wierzchowce i zwierzaki..."
	var t0 := Time.get_ticks_msec()
	Game.run(func():
		var g: Array = Game.storage.mount_gear()
		var names := {}
		var re := RegEx.create_from_string("^\\[[a-z]+\\]")
		for list in g:
			for e in list:
				var n: String = BrowserScript._name_desc(Game.storage.texts(int(e.item)))[0]
				names[int(e.item)] = re.sub(n.strip_edges(), "").strip_edges()
		return [g, names],
		func(r):
			gear = r[0]
			item_names = r[1]
			var counts := []
			for k in ROWS.size():
				var list: Array = gear[k] if k < gear.size() else []
				counts.append(list.size())
			_fill(0, "")
			_fill(3, "")
			picks[3].select(0)
			for k in [0, 3]:
				var at := picks[k].get_item_index(int(auto[k]))
				if at >= 0:
					picks[k].select(at)
			if picks[3].selected <= 0 and picks[0].item_count > 1 and picks[0].selected <= 0:
				picks[0].select(1)
			_fill_for_mount()
			for k in [1, 2]:
				var at := picks[k].get_item_index(int(auto[k]))
				if at >= 0:
					picks[k].select(at)
			if auto_rider >= 0:
				rider_pick.select(rider_pick.get_item_index(auto_rider))
			status.text = "%d wierzchowców, %d zbroi, %d trofeów, %d zwierzaków (%d ms)" % (counts + [Time.get_ticks_msec() - t0])
			_show())


## Fills list k; with a body, only the entries for that body (armour fits one kind of mount).
func _fill(k: int, body: String) -> void:
	var o := picks[k]
	o.clear()
	o.add_item("(brak)", 0)
	var list: Array = gear[k] if k < gear.size() else []
	for e in list:
		if body != "" and String(e.body) != "" and String(e.body) != body:
			continue
		var n: String = item_names.get(int(e.item), "")
		o.add_item("%s  [%s]" % [n if n != "" else String(e.name), e.target_name], int(e.target))
		o.set_item_tooltip(o.item_count - 1, "%s (%s), przedmiot %d, cel %d" % [e.name, e.type, int(e.item), int(e.target)])


func _mount_body() -> String:
	var id := picks[0].get_selected_id()
	for e in (gear[0] if gear.size() > 0 else []):
		if int(e.target) == id:
			return String(e.body)
	return ""


func _fill_for_mount() -> void:
	var keep := [picks[1].get_selected_id(), picks[2].get_selected_id()]
	var body := _mount_body()
	_fill(1, body)
	_fill(2, "")
	for i in 2:
		var at := picks[i + 1].get_item_index(int(keep[i]))
		picks[i + 1].select(at if at >= 0 else 0)


func _on_pick(k: int) -> void:
	if k == 0:
		_fill_for_mount()
		picks[3].select(0)
	elif k == 3 and picks[3].get_selected_id() > 0:
		picks[0].select(0)
		_fill_for_mount()
	_show()


func _show() -> void:
	if loading:
		again = true
		return
	var pet := picks[3].get_selected_id()
	var actor := pet if pet > 0 else picks[0].get_selected_id()
	if actor <= 0:
		if shown:
			shown.queue_free()
			shown = null
		return
	loading = true
	var armour := picks[1].get_selected_id() if pet <= 0 else 0
	var trophy := picks[2].get_selected_id() if pet <= 0 else 0
	var rider_class := rider_pick.get_selected_id() if pet <= 0 else -1
	var rider := 0
	if rider_class >= 0:
		var c: Array = WardrobeScript.CLASSES[rider_class]
		rider = int(c[2] if male_check.button_pressed else c[1])
	var gait: Array = GAITS[gait_pick.selected] if pet <= 0 else GAITS[0]
	var gi: int = gait_pick.selected if pet <= 0 else 0
	motion = {}
	steer = ""
	player_m = null
	player_r = null
	ground.visible = false
	var mount_type: int = MOUNT_TYPES.get(_mount_body(), 0)
	status.text = "Wczytuję..."
	Game.run(func():
		var info: Dictionary = Game.storage.actor_animations(actor)
		var app := int(info.get("appearance", -1))
		var body: PackedByteArray = Game.storage.model_glb(app, 0, default_look(Game.storage, actor, app)) if app > 0 else PackedByteArray()
		var clip := {}
		var keys: Dictionary = info.get("animations", {})
		for k in [gait[1]] + POSE_KEYS:
			if keys.has(k):
				clip = Game.storage.animation_clip(int(keys[k]), app)
				if not clip.is_empty():
					break
		var clips := {"": clip}
		if pet <= 0 and not clip.is_empty():
			for side in ["L", "R"]:
				var k := _turn_key(gi, side, false)
				if keys.has(k):
					clips[side] = Game.storage.animation_clip(int(keys[k]), app)
		var minfo: Dictionary = Game.storage.model_info(app) if app > 0 else {}
		var hps: Array = minfo.get("hardpoints", [])
		var cloth := HeroBody.cloth_of(Game.storage, minfo)
		var extra := []
		for id in [armour, trophy]:
			extra.append(Game.storage.model_glb(id, 0, 0) if id > 0 else PackedByteArray())
		var seat := {}
		if rider > 0:
			var hinfo: Dictionary = Game.storage.actor_animations(rider)
			var hparts: Array = hinfo.get("hero_parts", [])
			var hclip := {}
			# the rider's clip for the gait the mount shows: the class's riding set for this kind of
			# mount, else the hero's own keys
			var keys_r: Dictionary = (Game.storage.rider_anims(rider, mount_type) as Dictionary).get("anims", {})
			var hkeys: Dictionary = hinfo.get("animations", {})
			var shown_gait := gait if keys.has(gait[1]) else GAITS[0]
			var happ := int(hinfo.get("appearance", -1))
			for want in [shown_gait[2], GAITS[0][2]]:
				var anim := int(keys_r.get(want, hkeys.get(want, -1)))
				if anim > 0:
					hclip = Game.storage.animation_clip(anim, happ)
				if not hclip.is_empty():
					break
			var hclips := {"": hclip}
			for side in ["L", "R"]:
				var anim := int(keys_r.get(_turn_key(gi if keys.has(gait[1]) else 0, side, true), -1))
				if anim > 0:
					hclips[side] = Game.storage.animation_clip(anim, happ)
			hinfo["cloth_parts"] = HeroBody.load_cloth(Game.storage, hparts)   # assemble() runs them
			seat = {"solids": Ragdoll.read(Game.storage, app), "info": hinfo, "glbs": HeroBody.load_glbs(Game.storage, hparts), "clips": hclips}
		var row := {}
		var parsed = JSON.parse_string(Game.storage.balance_row_json(MOVEMENT_ROW))
		if parsed is Dictionary:
			row = parsed
		return [info, body, clips, hps, extra, seat, row, cloth],
		func(r):
			loading = false
			if again:
				again = false
				_show()
				return
			if shown:
				shown.queue_free()
				shown = null
			var info: Dictionary = r[0]
			var scene := _scene(r[1])
			if scene == null:
				status.text = "Brak modelu dla %s" % info.get("name", actor)
				return
			shown = Node3D.new()
			shown.add_child(scene)
			viewport.add_child(shown)
			var skels := scene.find_children("*", "Skeleton3D", true, false)
			var skeleton: Skeleton3D = skels[0] if not skels.is_empty() else null
			var parts := [String(info.get("name", ""))]
			var clips: Dictionary = r[2]
			dyn = r[6]
			target_yaw = 0.0
			turn_rate = 0.0
			if skeleton and not (clips[""] as Dictionary).is_empty():
				player_m = _player(shown, skeleton, clips, "pose")
				parts.append("poza " + String(clips[""].get("name", "")))
				if pet <= 0 and move_check.button_pressed:
					for side in clips:
						if player_m.has_animation(_anim_name("pose", side)):
							motion[side] = _motion(player_m, skeleton, _anim_name("pose", side))
					player_m.play("pose")
					player_m.seek(0.0, true)
					if gi == 0:
						motion[""] = {"pace": 0.0, "heading": Vector3.ZERO, "turn": 0.0}
					var m: Dictionary = motion.get("", {})
					if not m.is_empty() and m.pace > 0.0:
						parts.append("%.1f m/s" % m.pace)
					if dyn.is_empty():
						parts.append("bez %s" % MOVEMENT_ROW)
			if skeleton:
				var pieces := _add_cloth(skeleton, r[7])
				if pieces > 0:
					parts.append("tkaniny %d" % pieces)
				hps_now = r[3]
				parts.append_array(_dress(skeleton, r[3], r[4]))
				if not (r[5] as Dictionary).is_empty():
					parts.append(_seat(r[5]))
			_frame()
			_lay_ground()
			if auto_steer != "":
				_set_steer(auto_steer)
			status.text = ", ".join(parts)
			if shot_path != "":
				_auto_shot())


func _scene(glb: PackedByteArray) -> Node3D:
	if glb.is_empty():
		return null
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_buffer(glb, "", state) != OK:
		return null
	var scene := doc.generate_scene(state) as Node3D
	if scene != null:
		HeroBody._soft_cutouts(scene)   # manes and tails dithered as a hero's hair (see hero_body.gd)
	return scene


## The armour follows the mount's skeleton by bone names; the trophy hangs at hp_trophy1 (the
## first of the mount's trophy points that has a bone).
func _dress(skeleton: Skeleton3D, hardpoints: Array, extra: Array) -> Array:
	var out := []
	var armour := _scene(extra[0])
	if armour:
		shown.add_child(armour)
		var own := armour.find_children("*", "Skeleton3D", true, false)
		if not own.is_empty():
			var follow = PoseFollowerScript.new()
			armour.add_child(follow)
			var missing: int = follow.setup(skeleton, own[0])
			out.append("zbroja (%d kości tylko w zbroi)" % missing)
	var trophy := _scene(extra[1])
	if trophy:
		var hp := {}
		for want in ["hp_trophy1", "hp_trophy2", "hp_trophy3"]:
			for h in hardpoints:
				if h.name == want and String(h.bone) != "" and hp.is_empty():
					hp = h
		var b := skeleton.find_bone(String(hp.get("bone", ""))) if not hp.is_empty() else -1
		if b >= 0:
			for c in trophy.get_children():
				if c is Node3D:
					(c as Node3D).transform = Transform3D.IDENTITY
			var att := BoneAttachment3D.new()
			att.bone_name = hp.bone
			skeleton.add_child(att)
			var inner := Node3D.new()
			inner.transform = skeleton.get_bone_global_rest(b).affine_inverse() * Transform3D(Basis(hp.rotation), hp.position)
			att.add_child(inner)
			inner.add_child(trophy)
			out.append("trofeum (%s)" % hp.name)
		else:
			trophy.queue_free()
			out.append("trofeum: brak punktu")
	return out


## The rider: the hero's body (default armour) with its _Mount clip. The rider clips are keyed for a
## hero standing at the mount's origin (the pelvis lands in the saddle, about 1.5 m up for a horse),
## so the hero shares the mount's frame, and the two clips of a gait run side by side.
func _seat(seat: Dictionary) -> String:
	var hero := HeroBody.assemble(seat.glbs, seat.info)
	# beside the mount's scene, in the same frame (each glTF turns its own Z-up root)
	shown.add_child(hero)
	var clips: Dictionary = seat.clips
	var clip: Dictionary = clips[""]
	var skels := hero.find_children("*", "Skeleton3D", true, false)
	if clip.is_empty() or skels.is_empty():
		return "jeździec %s (bez pozy)" % seat.info.get("name", "")
	player_r = _player(hero, skels[0], clips, "ride")
	var pieces := 0
	for m in hero.find_children("*", "SkeletonModifier3D", true, false):
		pieces += 1 if m.get_script() == ClothModifierScript else 0
	if pieces > 0:
		var solids := _solids(seat.get("solids", {}))
		if solids.is_empty():
			_back_capsule(hero)
		for m in hero.find_children("*", "SkeletonModifier3D", true, false):
			if m.get_script() == ClothModifierScript:
				m.extra_caps.append_array(solids)
		print("mounts: the rider's cloth meets %s" % ("%d of the mount's own solids" % solids.size() if not solids.is_empty() else "our capsule on the back: the mount's bones have no solids"))
		clip = clip.duplicate()
		clip["name"] = "%s, tkaniny %d" % [clip.get("name", ""), pieces]
	return "jeździec %s (%s)" % [seat.info.get("name", ""), clip.get("name", "")]


func _add_cloth(skeleton: Skeleton3D, pieces: Array) -> int:
	for pc in pieces:
		var m = ClothModifierScript.new()
		m.setup(pc[0], skeleton, pc[1])
		skeleton.add_child(m)
	return pieces.size()


## The solids of the mount's bones (ptBoneStructure[].ptShapes[], ragdoll.gd read) as the rider's cloth takes
## colliders: the balls and the capsules; convex solids are left out.
func _solids(data: Dictionary) -> Array:
	var out := []
	var skels := shown.get_child(0).find_children("*", "Skeleton3D", true, false)
	if skels.is_empty():
		return out
	var mount: Skeleton3D = skels[0]
	var by_number := {}   # the number in a bone's name ("bone_<index>_<hash>") -> the bone
	for b in mount.get_bone_count():
		var parts := mount.get_bone_name(b).split("_")
		if parts.size() >= 2 and parts[0] == "bone" and parts[1].is_valid_int():
			by_number[int(parts[1])] = b
	for b in data.get("bones", []):
		for s in b.shapes:
			if by_number.has(int(b.index)) and int(s.type) in [0, 1] and float(s.radius) > 0.0:
				out.append([mount, by_number[int(b.index)], s.a, s.b if int(s.type) == 1 else s.a, float(s.radius)])
	return out


## Where the mount's bones have no solids: the mount's back for the rider's cloth to rest on. The mount's own cloth collision is not read
## (its cloth piece `*_BDY_globalCapsule` is only a 4-particle quad), so this is the viewer's
## stand-in: a capsule along the mount's heading under the saddle (hp_attach), as wide as the
## mount's body there, 1.2 m long, on the saddle's bone.
func _back_capsule(hero: Node3D) -> void:
	var skels := shown.get_child(0).find_children("*", "Skeleton3D", true, false)
	if skels.is_empty():
		return
	var mount: Skeleton3D = skels[0]
	var hp := {}
	for h in hps_now:
		if h.name == "hp_attach" and String(h.bone) != "":
			hp = h
	var b := mount.find_bone(String(hp.get("bone", ""))) if not hp.is_empty() else -1
	if b < 0:
		return
	# the saddle point in shown space, and the body's half width from the mount's meshes
	var to_shown := shown.global_transform.affine_inverse() * mount.global_transform
	var saddle: Vector3 = to_shown * (hp.position as Vector3)   # hardpoints are in model space
	var box := AABB()
	var first := true
	for m in shown.get_child(0).find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		var bb := shown.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		box = bb if first else box.merge(bb)
		first = false
	var fwd: Vector3 = motion.get("", {}).get("heading", Vector3.RIGHT)
	if fwd.length() < 0.5:
		fwd = Vector3.RIGHT
	var side := fwd.cross(Vector3.UP).normalized()
	var r := clampf(absf(box.size.dot(side)) * 0.4, 0.15, 0.6)
	var mid := saddle - Vector3.UP * (r + 0.05)
	# into the saddle bone's space (rest pose), so it moves with the back
	var inv := (to_shown * mount.get_bone_global_rest(b)).affine_inverse()
	var cap := [mount, b, inv * (mid + fwd * 0.6), inv * (mid - fwd * 0.6), r]
	for m in hero.find_children("*", "", true, false):
		if m.get_script() == ClothModifierScript:
			m.extra_caps.append(cap)


## The turning clips' keys. The mount's: `AnimKey_<gait>_Left`/`_Right` (standing:
## `AnimKey_Neutral_TurnLeft`); the rider's: the same for trot, canter and gallop,
## `AnimKey_Walk_Left_Mount` at a walk, `AnimKey_Neutral_Mount_Left` standing.
static func _turn_key(gait: int, side: String, rider: bool) -> String:
	var word := "Left" if side == "L" else "Right"
	if gait == 0:
		return ("AnimKey_Neutral_Mount_" + word) if rider else ("AnimKey_Neutral_Turn" + word)
	if gait == 1 and rider:
		return "AnimKey_Walk_%s_Mount" % word
	return "%s_%s" % [GAITS[gait][1], word]


static func _anim_name(base: String, side: String) -> String:
	return base if side == "" else base + "_" + side


## A player on `owner` with the clips ("" straight, "L", "R") as base, base_L, base_R, looping.
func _player(owner: Node3D, skeleton: Skeleton3D, clips: Dictionary, base: String) -> AnimationPlayer:
	var player := AnimationPlayer.new()
	owner.add_child(player)
	var lib := AnimationLibrary.new()
	for side in clips:
		if (clips[side] as Dictionary).is_empty():
			continue
		var anim: Animation = ClipAnim.build(clips[side], owner, skeleton)[0]
		anim.loop_mode = Animation.LOOP_LINEAR
		lib.add_animation(_anim_name(base, side), anim)
	player.add_animation_library("", lib)
	player.play(base)
	player.advance(0)
	return player


## Switch mount and rider to the straight or a turning clip, at the same point of the cycle.
func _set_steer(side: String) -> void:
	if side == steer:
		return
	steer = side
	for pair in [[player_m, "pose"], [player_r, "ride"]]:
		var player: AnimationPlayer = pair[0]
		if player == null:
			continue
		var name := _anim_name(pair[1], side)
		if not player.has_animation(name):
			name = pair[1]
		if player.current_animation == name:
			continue
		var length := player.current_animation_length
		var f := player.current_animation_position / length if length > 0.0 else 0.0
		player.play(name, 0.25)
		player.seek(f * player.get_animation(name).length, true)


## The gait's pace and turn. The mount's gait clips run in place (no root motion; only jumps carry
## one), so they are read from the clip itself: a hoof on the ground stays where it is while the
## body moves over it, so under the body it moves back at the body's speed and, in a turn, swings
## round the other way. Over one cycle (64 samples) the lowest limb tip that moves (bones with no
## children, not the root; helpers and hardpoints stay put) is a planted foot where it stays the
## lowest and stands at the ground (within 5 cm of the lower quartile of those heights; a swinging
## claw may dip lower for a moment). For a body moving at (a, b) and turning at w about the up axis,
## a ground point at p moves under it at -(a, b) - w (p.z, -p.x); a least-squares fit over the
## planted feet gives the pace |(a, b)|, the heading and the turn w (rad/s, positive to the left).
func _motion(player: AnimationPlayer, skeleton: Skeleton3D, name: String) -> Dictionary:
	var none := {"pace": 0.0, "heading": Vector3.ZERO, "turn": 0.0}
	player.play(name)
	var length := player.get_animation(name).length
	var n := 64
	var dt := length / n
	var tips: Array[int] = []   # the bones at the ends of the limbs (no children; not the root)
	for b in skeleton.get_bone_count():
		if skeleton.get_bone_parent(b) >= 0 and skeleton.get_bone_children(b).is_empty():
			tips.append(b)
	var to_shown := shown.global_transform.affine_inverse() * skeleton.global_transform
	var at: Array = []          # per sample, the tips' positions in the mount's frame
	for i in n + 1:
		player.seek(dt * i, true)
		var row: Array[Vector3] = []
		for b in tips:
			row.append(to_shown * skeleton.get_bone_global_pose(b).origin)
		at.append(row)
	# only the tips that move over the cycle (helpers and hardpoints stay put)
	var moving: Array[int] = []
	for k in tips.size():
		var box := AABB(at[0][k], Vector3.ZERO)
		for row in at:
			box = box.expand(row[k])
		if box.size.length() > 0.1:
			moving.append(k)
	var low: Array = []   # [tip, position] per sample: the lowest moving tip
	var heights: Array[float] = []
	for i in n + 1:
		var best := -1
		var best_p := Vector3.ZERO
		for k in moving:
			var p: Vector3 = at[i][k]
			if best < 0 or p.y < best_p.y:
				best = k
				best_p = p
		low.append([best, best_p])
		heights.append(best_p.y)
	# the ground: a foot stands on it most of the cycle, so the lower quartile of the lowest tip's
	# heights (a swinging claw may dip below it for a moment)
	heights.sort()
	var floor_y: float = heights[heights.size() / 4]
	# normal equations of v.x = -a - w p.z, v.z = -b + w p.x
	var ata := [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]
	var atv := [0.0, 0.0, 0.0]
	var rows := 0
	for i in n:
		var a: Array = low[i]
		var b: Array = low[i + 1]
		if a[0] != b[0] or absf(a[1].y - floor_y) > 0.05 or absf(b[1].y - floor_y) > 0.05:
			continue
		var v: Vector3 = (b[1] - a[1]) / dt
		var p: Vector3 = (a[1] + b[1]) * 0.5
		for eq in [[[-1.0, 0.0, -p.z], v.x], [[0.0, -1.0, p.x], v.z]]:
			var r: Array = eq[0]
			for j in 3:
				for k in 3:
					ata[j][k] += r[j] * r[k]
				atv[j] += r[j] * float(eq[1])
		rows += 1
	if rows < 3:
		return none
	var m := Basis(Vector3(ata[0][0], ata[1][0], ata[2][0]), Vector3(ata[0][1], ata[1][1], ata[2][1]),
		Vector3(ata[0][2], ata[1][2], ata[2][2]))
	if absf(m.determinant()) < 1e-9:
		return none
	var x := m.inverse() * Vector3(atv[0], atv[1], atv[2])
	feet_y = floor_y
	var vel := Vector3(x.x, 0.0, x.y)
	return {"pace": vel.length(), "heading": vel.normalized() if vel.length() > 0.05 else Vector3.ZERO, "turn": x.z}


## The ground: a checkered floor under the feet (2 m squares), only while riding, so the pace shows.
func _lay_ground() -> void:
	if motion.is_empty() or shown == null:
		return
	# the soles: the lowest point of the meshes (feet_y is the foot bones, a little above)
	ground.position = Vector3(0, minf(_bounds().position.y, feet_y), 0)
	ground.visible = true


func _process(delta: float) -> void:
	if motion.is_empty() or shown == null:
		return
	var swing := 0.0
	if auto_steer != "":
		swing = 1.0 if auto_steer == "L" else -1.0
	else:
		if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
			swing += 1.0
		if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
			swing -= 1.0
	# the way to go swings while a key is held, at most a quarter turn ahead of the mount
	var yaw := shown.rotation.y
	target_yaw = yaw + clampf(angle_difference(yaw, target_yaw) + swing * SWEEP * delta, -PI / 2, PI / 2)
	var err := angle_difference(yaw, target_yaw)
	var turn := 0.0
	if not dyn.is_empty() and absf(err) > 0.001:
		turn = signf(err) * minf(absf(err) / delta, _turn_speed(absf(err)))
	turn_rate = turn
	_set_steer("L" if turn > 0.3 else ("R" if turn < -0.3 else ""))
	var m: Dictionary = motion.get(steer, motion.get("", {}))
	if m.is_empty():
		return
	shown.rotation.y += turn * delta
	camera.yaw += turn * delta
	var step: Vector3 = shown.basis * (m.heading * m.pace * delta)
	shown.position += step
	camera.target += step
	camera._apply()
	# the floor stays under the mount, moved by whole squares so its pattern stays put
	var at := shown.position
	ground.position.x = snappedf(at.x, 4.0)
	ground.position.z = snappedf(at.z, 4.0)


## The game's turn speed for a facing error (DynamicMovementData: `tDynamicTurnSpeeds` over
## `tDynamicFacingTolerances`, linear between them; MOUNT_UPDATED: 18.85 rad/s at 0, 0 at pi).
func _turn_speed(err: float) -> float:
	var tol: Array = dyn.get("tDynamicFacingTolerances", [0.0, PI])
	var spd: Array = dyn.get("tDynamicTurnSpeeds", [0.0, 0.0])
	var t0 := float(tol[0])
	var t1 := float(tol[1])
	if t1 <= t0:
		return float(spd[0])
	return lerpf(float(spd[0]), float(spd[1]), clampf((err - t0) / (t1 - t0), 0.0, 1.0))


func _bounds() -> AABB:
	var box := AABB()
	var first := true
	for m in shown.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi.mesh == null or not mi.visible:
			continue
		var b := mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _frame() -> void:
	var box := AABB()
	var first := true
	for m in shown.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi.mesh == null or not mi.visible:
			continue
		var b := mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if not first:
		camera.frame(box)


func _auto_shot() -> void:
	for i in 8:
		await get_tree().process_frame
	if ride_time > 0.0:
		await get_tree().create_timer(ride_time).timeout
		print("mounts: rode %.2f m, facing %+.0f°, turning %+.0f°/s" % [shown.position.length(), rad_to_deg(shown.rotation.y), rad_to_deg(turn_rate)])
	viewport.get_texture().get_image().save_png(shot_path)
	print("mounts: shot " + shot_path + " (" + status.text + ")")
	get_tree().quit()


# ---- for the personalisation screen (wardrobe.gd): a mount standing, without this viewer ----

## On the worker: the mount actor's model, standing clip (the first of `poses` it has), cloth,
## hardpoints, and the models of its armour and trophy (0: none).
static func read_standing(p_storage, actor: int, armour := 0, trophy := 0, poses: Array = POSE_KEYS) -> Dictionary:
	var info: Dictionary = p_storage.actor_animations(actor)
	var app := int(info.get("appearance", -1))
	var out := {"info": info, "glb": p_storage.model_glb(app, 0, default_look(p_storage, actor, app)) if app > 0 else PackedByteArray(), "clip": {}, "extra": []}
	var keys: Dictionary = info.get("animations", {})
	for k in poses:
		if keys.has(k) and (out.clip as Dictionary).is_empty():
			out.clip = p_storage.animation_clip(int(keys[k]), app)
	var minfo: Dictionary = p_storage.model_info(app) if app > 0 else {}
	out["hardpoints"] = minfo.get("hardpoints", [])
	out["cloth"] = HeroBody.cloth_of(p_storage, minfo)
	for id in [armour, trophy]:
		out.extra.append(p_storage.model_glb(id, 0, 0) if id > 0 else PackedByteArray())
	return out


## The look an actor wears of its appearance: the place, among the appearance's looks
## (ptAppearanceLooks[].szLookName, hashes), of the actor's tDefaultLook.dwLookHash. The horses
## share one appearance and differ by it (Mount_OldNell_Horse: the tenth look of mnt_base00_horse).
## 0 when the actor names none or the appearance has no such look. Reads records: worker only.
static func default_look(p_storage, actor: int, appearance: int) -> int:
	var a = JSON.parse_string(p_storage.record_json(actor)) if actor > 0 else null
	var dl = a.get("tDefaultLook") if a is Dictionary else null
	var want := (int(dl.get("dwLookHash", 0)) if dl is Dictionary else 0) & 0xFFFFFFFF
	if want == 0:
		return 0
	var app = JSON.parse_string(p_storage.record_json(appearance)) if appearance > 0 else null
	var looks = app.get("ptAppearanceLooks") if app is Dictionary else null
	if looks is Array:
		for i in looks.size():
			if looks[i] is Dictionary and (int(looks[i].get("szLookName", 0)) & 0xFFFFFFFF) == want:
				return i
	return 0


## The mount read by read_standing(): posed, its armour following its skeleton by bone names, its
## trophy at the first trophy point with a bone. null when the actor has no model.
static func make_standing(r: Dictionary) -> Node3D:
	var scene := _scene_of(r.get("glb", PackedByteArray()))
	if scene == null:
		return null
	var out := Node3D.new()
	out.add_child(scene)
	var skels := scene.find_children("*", "Skeleton3D", true, false)
	if skels.is_empty():
		return out
	var skeleton: Skeleton3D = skels[0]
	var clip: Dictionary = r.get("clip", {})
	if not clip.is_empty():
		var player := AnimationPlayer.new()
		out.add_child(player)
		var anim: Animation = ClipAnim.build(clip, out, skeleton)[0]
		anim.loop_mode = Animation.LOOP_LINEAR
		var lib := AnimationLibrary.new()
		lib.add_animation("pose", anim)
		player.add_animation_library("", lib)
		player.play("pose")
		player.advance(0)
	for pc in r.get("cloth", []):
		var m = ClothModifierScript.new()
		m.setup(pc[0], skeleton, pc[1])
		skeleton.add_child(m)
	var extra: Array = r.get("extra", [])
	var armour := _scene_of(extra[0]) if extra.size() > 0 else null
	if armour != null:
		out.add_child(armour)
		var own := armour.find_children("*", "Skeleton3D", true, false)
		if not own.is_empty():
			var follow = PoseFollowerScript.new()
			armour.add_child(follow)
			follow.setup(skeleton, own[0])
	var trophy := _scene_of(extra[1]) if extra.size() > 1 else null
	if trophy != null:
		var hp := {}
		for want in ["hp_trophy1", "hp_trophy2", "hp_trophy3"]:
			for h in r.get("hardpoints", []):
				if h.name == want and String(h.bone) != "" and hp.is_empty():
					hp = h
		var b := skeleton.find_bone(String(hp.get("bone", ""))) if not hp.is_empty() else -1
		if b < 0:
			trophy.queue_free()
		else:
			for c in trophy.get_children():
				if c is Node3D:
					(c as Node3D).transform = Transform3D.IDENTITY
			var att := BoneAttachment3D.new()
			att.bone_name = hp.bone
			skeleton.add_child(att)
			var inner := Node3D.new()
			inner.transform = skeleton.get_bone_global_rest(b).affine_inverse() * Transform3D(Basis(hp.rotation), hp.position)
			att.add_child(inner)
			inner.add_child(trophy)
	return out


static func _scene_of(glb: PackedByteArray) -> Node3D:
	if glb.is_empty():
		return null
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_buffer(glb, "", state) != OK:
		return null
	var scene := doc.generate_scene(state) as Node3D
	# the mane and tail are alpha-tested as a hero's hair is: dithered the same way, not cut hard
	if scene != null:
		HeroBody._soft_cutouts(scene)
	return scene
