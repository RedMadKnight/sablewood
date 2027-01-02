# Scene viewer (stage S7, docs/09): the scenes of the game folder (SNO group 33), searchable by
# name. A scene is drawn from its own appearance and the appearance instances its marker-set
# layers place (W1-W2), through the native module's GLB (SwStorage.model_glb), each distinct
# appearance read once and copied for every instance.
#
# For checks without a person: -- --scene=<id> [--lod=N] --shot=<file.png> [--view=top] loads that
# scene as soon as the folder is open, saves a screenshot and quits. --world=<id> [--around=x,y
# --radius=m] loads a world's fixed layout (W5), or the scenes within the radius. --path=x,y,z:x,y,z
# finds and draws a path (09 W6n-q); --walker=<appearance>[:<clip name part>] runs a model along it
# (S8), --walk-time=<s> poses it at that time for the screenshot and aims the camera at it.
# --dungeon=<world>[,seed[,length]] draws a layout of our dungeon generator (docs/11_dungeons.md,
# SwStorage.dungeon_layout), its chunks like a world's (W5), the perimeter blocks left out unless
# --dungeon-perimeter; --dungeon-file=<txt> draws a list saved from `swsurvey ... dungeon` instead.
extends Control

const ClipAnim = preload("res://viewer/clip_anim.gd")
const HeroScript = preload("res://viewer/hero.gd")
const AmbientScript = preload("res://viewer/ambient.gd")
const ThrownScript = preload("res://viewer/thrown.gd")
const MoreEffects = preload("res://viewer/more_effects.gd")
const Shakes = preload("res://viewer/shakes.gd")
const TownsfolkScript = preload("res://viewer/townsfolk.gd")
const AreaSound = preload("res://viewer/area_sound.gd")
const Devices = preload("res://viewer/devices.gd")
const ClipSound = preload("res://viewer/clip_sound.gd")
const StepSound = preload("res://viewer/step_sound.gd")
const AMBIENT_MAX := 60        # distinct marker actors read for play (M13)
const HeroBody = preload("res://viewer/hero_body.gd")

const SCENE_GROUP := 33
const LIST_LIMIT := 3000
const OrbitCameraScript := preload("res://viewer/orbit_camera.gd")

var entries: Array = []
var current_id := -1
var shot_path := ""
var auto_scene := -1
var auto_world := -1
var auto_dungeon := []           # [world, seed, length] (--dungeon=)
var dungeon_file := ""
var dungeon_perimeter := false
var dungeon_chunks := []         # the tiles of auto_dungeon, when the caller has built them already (prologue.gd: world_gates.gd read_tiles)
var spawn_ahead := []            # the monsters the loaded layers' spawners put out (warm_spawners)
var around := Vector2.ZERO
var route := []                  # --route=x1,y1,x2,y2: with --radius, the chunks within it of this way
# ours: the points of the way tried against each chunk
var ROUTE_STEPS: int:
	get: return Rules.whole("load.route_steps", 16)
var radius := 0.0
var top_view := false
var night := false            # --night: dim the sun and ambient light so scene lights show (W7)
var sun: DirectionalLight3D
var particle_defs := {}       # W8a: particle id -> SwStorage.particle()
var no_effects := false       # --no-effects: skip particles
var walker_app := -1           # --walker=<appearance>[:<animation name part>]: a model that runs the path (S8)
var walker_anim := "run"
var walker_actor := -1         # --actor=<ActorDefinition>[:<AnimKey_...>] (10 M5)
var walker_keys := {}          # the actor's animations by key
var walk_time := -1.0          # --walk-time=<s>: with --shot, the walker's time when the picture is taken
var walker: Node3D = null
var walker_player: AnimationPlayer = null
var walker_pts := PackedVector3Array()
var walker_len := PackedFloat32Array()  # distance along the path at each point
var walker_t := 0.0
var walker_root := {}          # M4: the clip's root motion, when it has any: {"offset", "yaw", "fps", "length"}
var walk_speed := 0.0          # --walk-speed=<m/s>; 0: the clip's wvAvgVel (10 M2)
var path_ends: Array = []  # --path=x,y,z:x,y,z: find and draw a path in the scene (W6n)
var play := false             # --play[=x,y]: steer a hero (10 M6): left click to run there, WASD
var play_at := Vector2.INF
var play_z := 1.0              # --play=x,y,z: the start floor nearest this height
var play_actor := 176832       # the hero's actor (--actor= with --play): barbarianM by default (10 M8)
var play_hold := ""            # --hold=<w|a|s|d...>:<s>: scripted keys for checks
var play_hold_time := 0.0
var play_goto := Vector3.INF   # --goto=x,y,z: scripted click target for checks
var layer_sets := PackedInt32Array()  # --layers=<marker set>,...: a world's own layers (a subzone's), placed in world space (10 M17)
var play_experience := 0       # --experience=<n>: for checks, the experience the hero starts the play with
var play_attack := 0.0         # --attack=<s>: for checks, the hero's basic attack pressed every <s> seconds
var play_time := 3.0           # --play-time=<s>: with --shot, how long to play before the picture
var hero: Node3D = null
var devices = null             # devices.gd: chests, shrines, wells, waypoints; the play scene gives it the hero and his bag
var area_sound = null          # area_sound.gd: music and ambience where the hero stands
var clip_sound = null          # clip_sound.gd: the voices, foley and blows of the clips that play
var step_sound = null          # step_sound.gd: the hero's footsteps
var ambient: Node3D = null     # M13: the markers' actors, idle and wandering (play only)
var no_ambient := false        # --no-ambient: leave them as still models
var show_navigation := false  # --navigation: draw the navigation voxels' surfaces over it (W6j)
var show_collision := false  # --collision: draw the scene's collision meshes over it (W9)
var only_particle := -1       # --only-particle=<id>: draw this particle system alone (for checks)
var env_node: WorldEnvironment
var zoom := 1.0               # --zoom=F: the camera's distance after framing, times F
var aim := Vector3.INF        # --aim=x,y,z: look at this scene-space point (Z up) instead of the middle
var yaw := INF                # --yaw=radians
var level_area := -1          # --level-area=<LevelAreaDefinition>: its snoObserverOverride, if any, is the play camera
# The play camera is an ObserverDefinition: the camera stands at the hero + wvCameraOffsetVector *
# flCameraOffsetScalar (world axes, so its turn is the same everywhere), looks at the hero +
# wvLookAtOffsetVector, with aFOV and flZFar. A level area may name its own (snoObserverOverride).
# Ours: the default is the observer named "observer" (1526: offset (9.56, 9.56, 14.5) * 0.9,
# 35 degrees); no record found that names the default.
const DEFAULT_OBSERVER := 1526
const Observers = preload("res://viewer/observers.gd")
var lod := 1
var tex_max := -1     # largest texture side for scenes (GPU memory): Game.scene_texture_size(); --tex=N, 0 for full size

var dir_edit: LineEdit
var status: Label
var search: LineEdit
var list: ItemList
var count_label: Label
var info: RichTextLabel
var viewport: SubViewport
var camera
var world: Node3D = null       # scene space (Z up) turned to Godot's Y up
var camera_markers := {}       # named camera markers: hash -> {"at": Transform3D (X forward, Z up), "fov": radians}
var camera_paths := {}         # named paths: hash -> [Transform3D]
var locators := {}             # S9 G6: named locator hash -> Transform3D in scene space (cutscene origins)
# G7 (Claude): placed props by fade group and by IGC hide group (layout instance_fades /
# instance_hides), for cutscenes' TriggerEventFadeGroup (igc_player.gd)
var fade_nodes := {}
var hide_nodes := {}
# G8 (Claude): placed props and actors by their marker's visibility condition (instance_conditions);
# hidden while Game.storage.condition_holds() is false, shown again by show_conditions()
var cond_nodes := {}
# 10 M12: the menu's backdrop: {"scene": id, "camera": [x, y, z, qx, qy, qz, qw] (a camera
# marker, scene space), "fov": degrees, "skip": appearances not to place}. Set before the node enters the tree; the viewer's own
# controls are hidden and `backdrop_ready(world)` is sent once the scene is shown.
var backdrop := {}
signal backdrop_ready(world: Node3D)
# --game-view (the menu's Play): only the 3D view, full size, no lists or panels; `world_shown`
# once the world and the hero stand (the menu's loading screen waits for it).
var game_view := false
signal world_shown
var cmdline_args := true       # false: Game.extra_args only (a second viewer: a cutscene's stage, 10 M18)


func _ready() -> void:
	add_to_group("held_report")   # mem_report.gd
	get_tree().node_added.connect(func(n):
		if n is MeshInstance3D or n is MultiMeshInstance3D:
			_vat_fresh.append(n))
	_build_ui()
	if not backdrop.is_empty():
		_backdrop_ready()
		return
	Game.opened.connect(_on_opened)
	Game.busy_changed.connect(func(b): status.modulate = Color(1, 0.85, 0.4) if b else Color.WHITE)
	Game.first_turn.connect(_asked_turn)
	Game.first_turn.connect(_late_turn)
	for a in (OS.get_cmdline_user_args() if cmdline_args else PackedStringArray()) + Game.extra_args:
		if a.begins_with("--scene="):
			auto_scene = int(a.trim_prefix("--scene="))
		elif a.begins_with("--world="):
			auto_world = int(a.trim_prefix("--world="))
		elif a.begins_with("--dungeon="):
			var q := a.trim_prefix("--dungeon=").split(",")
			auto_dungeon = [int(q[0]), int(q[1]) if q.size() > 1 else 1, int(q[2]) if q.size() > 2 else 10]
		elif a.begins_with("--dungeon-file="):
			dungeon_file = a.trim_prefix("--dungeon-file=")
		elif a == "--dungeon-perimeter":
			dungeon_perimeter = true
		elif a == "--game-view":
			game_view = true
		elif a.begins_with("--around="):
			var p := a.trim_prefix("--around=").split(",")
			around = Vector2(float(p[0]), float(p[1]))
		elif a.begins_with("--route="):
			var p := a.trim_prefix("--route=").split(",")
			if p.size() >= 4:
				route = [Vector2(float(p[0]), float(p[1])), Vector2(float(p[2]), float(p[3]))]
		elif a.begins_with("--radius="):
			radius = float(a.trim_prefix("--radius="))
		elif a.begins_with("--tex="):
			tex_max = int(a.trim_prefix("--tex="))
		elif a.begins_with("--lod="):
			lod = int(a.trim_prefix("--lod="))
		elif a.begins_with("--zoom="):
			zoom = float(a.trim_prefix("--zoom="))
		elif a.begins_with("--level-area="):
			level_area = int(a.trim_prefix("--level-area="))
		elif a.begins_with("--yaw="):
			yaw = float(a.trim_prefix("--yaw="))
		elif a.begins_with("--aim="):
			var q := a.trim_prefix("--aim=").split(",")
			aim = Vector3(float(q[0]), float(q[1]), float(q[2]))
		elif a.begins_with("--only-particle="):
			only_particle = int(a.trim_prefix("--only-particle="))
		elif a == "--collision":
			show_collision = true
		elif a == "--navigation":
			show_navigation = true
		elif a == "--play" or a.begins_with("--play="):
			play = true
			if a.begins_with("--play="):
				var q := a.trim_prefix("--play=").split(",")
				play_at = Vector2(float(q[0]), float(q[1]))
				if q.size() > 2:
					play_z = float(q[2])
		elif a.begins_with("--hold="):
			var h := a.trim_prefix("--hold=").split(":")
			play_hold = h[0]
			play_hold_time = float(h[1]) if h.size() > 1 else 1.0
		elif a.begins_with("--goto="):
			var q := a.trim_prefix("--goto=").split(",")
			play_goto = Vector3(float(q[0]), float(q[1]), float(q[2]))
		elif a.begins_with("--attack="):
			play_attack = float(a.trim_prefix("--attack="))
		elif a.begins_with("--experience="):
			play_experience = int(a.trim_prefix("--experience="))
		elif a.begins_with("--play-time="):
			play_time = float(a.trim_prefix("--play-time="))
		elif a.begins_with("--layers="):
			for q in a.trim_prefix("--layers=").split(","):
				layer_sets.append(int(q))
		elif a == "--check-hold-chunks":
			chunks_hold = true          # for checks: the chunks of the start stay, none comes or goes
		elif a == "--check-keep-chunks":
			_check_keep_chunks = true   # for checks: chunks come, none is let go
		elif a == "--check-keep-models":
			_check_keep_models = true   # for checks: chunks are let go, their models are kept
		elif a == "--check-models-on-worker":
			_check_models_on_worker = true   # for checks: no model's nodes made on the main thread
		elif a == "--no-ambient":
			no_ambient = true
		elif a.begins_with("--actor="):
			# M5: an actor: its appearance, and its clip by anim set key (default AnimKey_Run)
			var w := a.trim_prefix("--actor=").split(":")
			walker_actor = int(w[0])
			walker_anim = "AnimKey_Run" if w.size() < 2 else w[1]
		elif a.begins_with("--walker="):
			var w := a.trim_prefix("--walker=").split(":")
			walker_app = int(w[0])
			if w.size() > 1:
				walker_anim = w[1]
		elif a.begins_with("--walk-speed="):
			walk_speed = float(a.trim_prefix("--walk-speed="))
		elif a.begins_with("--walk-time="):
			walk_time = float(a.trim_prefix("--walk-time="))
		elif a.begins_with("--path="):
			for e in a.trim_prefix("--path=").split(":"):
				var q: PackedStringArray = e.split(",")
				path_ends.append(Vector3(float(q[0]), float(q[1]), float(q[2])))
		elif a == "--no-effects":
			no_effects = true
		elif a == "--night":
			night = true
		elif a == "--view=top":
			top_view = true
		elif a.begins_with("--shot="):
			shot_path = a.trim_prefix("--shot=")
	if shot_path != "":
		list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if game_view:
		_full_view()
	if Game.native_missing():
		status.text = "The native module is not built: run setup.ps1 (or build native/ with CMake)."
		return
	dir_edit.text = Game.game_dir
	if Game.is_open:
		_on_opened(true, "")
	elif dir_edit.text != "":
		Game.open(dir_edit.text)


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)
	add_child(root)
	var top := HBoxContainer.new()
	root.add_child(top)
	var back := Button.new()
	back.text = "Back"
	back.pressed.connect(func(): get_tree().change_scene_to_file("res://viewer/main.tscn"))
	top.add_child(back)
	dir_edit = LineEdit.new()
	dir_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dir_edit.placeholder_text = "Game folder"
	top.add_child(dir_edit)
	var open := Button.new()
	open.text = "Open"
	open.pressed.connect(func(): Game.open(dir_edit.text))
	top.add_child(open)
	status = Label.new()
	root.add_child(status)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(split)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 300
	split.add_child(left)
	search = LineEdit.new()
	search.placeholder_text = "Search scenes"
	search.text_changed.connect(func(_t): _fill_list())
	left.add_child(search)
	count_label = Label.new()
	left.add_child(count_label)
	list = ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.item_selected.connect(func(i): _load(int(list.get_item_metadata(i))))
	left.add_child(list)

	var mid := HSplitContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(mid)
	var vpc := SubViewportContainer.new()
	vpc.stretch = true
	vpc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vpc.gui_input.connect(func(e):
		# play: the mouse's buttons do what they are bound to (controls.gd); the camera keeps the wheel and what is left
		if hero != null and e is InputEventMouseButton:
			var b := e as InputEventMouseButton
			var action := Controls.action_of(Controls.read(b))
			if action == "primary":
				hero.click(b.position)
			if action == "primary" or (action != "" and hero.act(action)) or (not b.pressed and b.button_index == MOUSE_BUTTON_LEFT):
				vpc.accept_event()
				return
		if camera and camera.handle(e):
			vpc.accept_event())
	mid.add_child(vpc)
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	var hw: Dictionary = Game.check_hardware()   # the drawing fitted to the machine (game.gd)
	viewport.scaling_3d_scale = float(hw.get("render_scale", 1.0))
	RenderingServer.directional_shadow_atlas_set_size(int(hw.get("sun_atlas", 4096)), true)
	vpc.add_child(viewport)
	Game.Steps.watch_view(viewport, "the world")
	var env := WorldEnvironment.new()
	env_node = env
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.16, 0.17, 0.2)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.55, 0.57, 0.6)
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	viewport.add_child(env)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 200.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if int(hw.get("sun_splits", 4)) <= 2 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	viewport.add_child(sun)
	camera = OrbitCameraScript.new()
	viewport.add_child(camera)
	camera.current = true
	info = RichTextLabel.new()
	info.custom_minimum_size.x = 280
	info.bbcode_enabled = true
	mid.add_child(info)


func _on_opened(ok: bool, message: String) -> void:
	if not ok:
		status.text = message
		return
	status.text = "Reading the list of scenes..."
	Game.run_soon(self, func():
		var s: Array = Game.storage.toc_entries(SCENE_GROUP)
		s.sort_custom(func(a, b): return String(a.name).naturalnocasecmp_to(String(b.name)) < 0)
		return s,
		func(s):
			entries = s
			status.text = "%d scenes. %s" % [entries.size(), message if message != "" else "Pick one on the left."]
			_fill_list()
			if not auto_dungeon.is_empty() or dungeon_file != "":
				_load_dungeon()
			elif auto_world >= 0:
				_load_world(auto_world, around, radius)
			elif auto_scene >= 0:
				_load(auto_scene))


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
			var i := list.add_item("%s  (%d)" % [e.name, e.id])
			list.set_item_metadata(i, e.id)
			shown += 1
	count_label.text = "%d found%s" % [found, (", first %d shown" % LIST_LIMIT) if found > LIST_LIMIT else ""]


func _trace(what: String) -> void:
	if shot_path != "":
		print("[scenes %d ms] %s" % [Time.get_ticks_msec(), what])


func _fail(what: String) -> void:
	status.text = what
	if shot_path != "":
		printerr(what)
		get_tree().quit(1)


func _load(id: int) -> void:
	_load_many(id, [{"scene": id, "position": Vector3.ZERO, "rotation": Quaternion.IDENTITY}], "")


# W5: a world's fixed layout, all of it or the chunks within `radius` of `around` (scene space).
func _load_world(world: int, around: Vector2, radius: float) -> void:
	if not Game.has_definitions:
		status.text = "Worlds need the definitions table (--defs= or SW_DEFS)."
		return
	status.text = "Reading world %d..." % world
	Game.run_soon(self, func(): return [Game.storage.world_layout(world), Game.storage.get_error()],
		func(r):
			var w: Dictionary = r[0]
			if w.is_empty() or w.chunks.is_empty():
				_fail("World %d: %s" % [world, r[1] if r[1] != "" else "no fixed layout (built at run time)"])
				return
			# A chunk is picked by its whole square, not by its corner (its position): the square
			# from its position, as wide as the world's chunks stand apart (the least step between
			# their positions: 96 m in Sanctuary). With --route the reach is counted from the way
			# start - objective, not from one point: a chunk whose corner lay far, but whose ground
			# began 6 m from the way, was left out and the ground ended in a straight edge.
			var cell := INF
			for c in w.chunks:
				for o in w.chunks:
					for d in [absf(c.position.x - o.position.x), absf(c.position.y - o.position.y)]:
						if d > 1.0 and d < cell:
							cell = d
				if cell < INF:
					break
			if cell < INF:
				for c in w.chunks:
					c["by_grid"] = true   # they stand on the world's grid (_walk_masks)
			var picked := []
			# in play the world comes by chunks as the hero nears them (_chunk_stream): at the start
			# only those within CHUNK_FIRST of him, whatever --around and --radius say
			var by_reach := play and play_at != Vector2.INF and backdrop.is_empty()
			if by_reach:
				_ground_end()      # (its chunks are told by their places in this list)
				world_chunks = w.chunks
				chunk_size = _chunk_step(world_chunks)
				var bounds := _chunk_bounds(world)
				for i in world_chunks.size():
					world_chunks[i]["index"] = i
					world_chunks[i]["rect"] = _chunk_rect(world_chunks[i])
					world_chunks[i]["reach"] = chunk_reach(world_chunks[i], chunk_size, bounds.get(int(world_chunks[i].scene), []), Rules.num("world.chunk_reach_from", 24.0))
			for c in w.chunks:
				var p: Vector3 = c.position
				if by_reach:
					if _chunk_dist(c, play_at) <= CHUNK_FIRST:
						picked.append(c)
					continue
				var near := true
				if radius > 0 and cell < INF:
					var lo := Vector2(p.x, p.y)
					var hi := lo + Vector2(cell, cell)
					if route.size() == 2:
						near = false
						for k in ROUTE_STEPS + 1:
							var q: Vector2 = (route[0] as Vector2).lerp(route[1], float(k) / ROUTE_STEPS)
							if q.clamp(lo, hi).distance_to(q) <= radius:
								near = true
								break
					else:
						near = around.clamp(lo, hi).distance_to(around) <= radius
				elif radius > 0:
					near = Vector2(p.x, p.y).distance_to(around) <= radius
				if near:
					picked.append(c)
			_trace("world %d %s: %d chunks, %d picked" % [world, w.name, w.chunks.size(), picked.size()])
			if picked.is_empty():
				_fail("World %s: no chunks within %.0f m of %s" % [w.name, radius, around])
				return
			_load_many(-world, picked, "%s: %d of %d scenes" % [w.name, picked.size(), w.chunks.size()]))


# W6s: where one walks is the game's own map: each scene's minimap mask (texture mmap_<scene name>,
# white where the way is open; the HUD draws the same, hud.gd) goes with its chunk to the path grid,
# which gives no standing place under its dark pixels (cliffs, roofs, ground behind fences). A scene
# without a mask is left as its cells and terrain say.
const MASK_GROUP := 44          # textures
# ours: a mask byte from this up is open way (0.3; its edges are soft)
var MASK_OPEN: int:
	get: return Rules.whole("world.mask_open", 77)
static var _mask_ids := {}
func _walk_masks(chunks: Array, layouts: Array) -> void:
	if _mask_ids.is_empty():
		for e in Game.storage.toc_entries(MASK_GROUP):
			var n := String(e.name)
			if n.begins_with("mmap_"):
				_mask_ids[n.trim_prefix("mmap_")] = int(e.id)
	var by_scene := {}
	for layout in layouts:
		if layout.has("chunk"):
			by_scene[int(layout.chunk.scene)] = layout
	var n := 0
	for c in chunks:
		var layout: Dictionary = by_scene.get(int(c.scene), {})
		var sno := int(_mask_ids.get(String(layout.get("name", "")), -1))
		if sno <= 0:
			continue
		var d: Dictionary = Game.storage.texture_image(sno, 0)
		if d.is_empty():
			continue
		var rgba: PackedByteArray = d.rgba
		var m := PackedByteArray()
		m.resize(int(d.width) * int(d.height))
		for i in m.size():
			m[i] = rgba[i * 4]
		var sides := int(c.mask) if c.get("mask") is int else 0   # a dungeon tile's exits, till the map takes the place
		c["mask"] = m
		c["mask_w"] = int(d.width)
		c["mask_h"] = int(d.height)
		# the mask covers the scene's own square: a dungeon tile's (SceneLayout tile, 32 or 64 m),
		# else the world's grid. Laid over the grid's 96 m, a tile's mask closed the floor the
		# hero was to stand on (no hero in the dungeon). A chunk of a world laid out on its grid
		# (WorldDefinition ptSceneChunks, more than one) covers SceneDefinition.flGridSize, 96 m: its flTileX
		# is 32 there too, but means nothing. Laid over those 32 m, the mask closed wrong places in the
		# chunk's corner and none in the rest: he walked onto rocks and stood in pockets without a way out.
		var tile = null if c.get("by_grid", false) else layout.get("tile")
		var side := float(tile.x) if (tile is Vector2 or tile is Vector3) and float(tile.x) > 0.0 else 0.0
		c["mask_size"] = side if side > 0.0 else float(layout.get("grid", 96.0))
		# (a tile of 64 x 32 m has a mask of 64 x 128 pixels, its rows along x)
		c["mask_size_y"] = float(tile.y) if side > 0.0 and float(tile.y) > 0.0 else float(c.mask_size)
		c["mask_open"] = MASK_OPEN
		c["tile"] = sides > 0 and side > 0.0   # what of it lies outside its own rectangle is not in the way of other tiles
		if side > 0.0:
			c["mask"] = Game.storage.tile_mask(m, int(d.width), int(d.height), Vector2(c.mask_size, c.mask_size_y), sides, MASK_OPEN)
		n += 1
	var strips := Gates.join_masks(chunks, Rules.num("world.mask_seam_depth", 4.0))
	print("scenes: %d of %d scenes with a minimap mask for the path grid%s" % [n, chunks.size(), ", %d seams opened between ways that do not face each other" % strips if strips > 0 else ""])


# A generated dungeon: the chunk lines of `swsurvey <game> dungeon <world> <defs> <seed> <length>`
# ("scene  name  role  mask  x y z", after the line "chunks (scene, ..."), each tile's corner at
# (x, y), not turned.
func _load_dungeon() -> void:
	status.text = "Generating the dungeon..."
	var file := dungeon_file
	var args: Array = auto_dungeon
	var perimeter := dungeon_perimeter
	var given := dungeon_chunks
	Game.run_soon(self, func():
		if not given.is_empty():
			return [given, "", "seed %d: tiles given" % int(args[1])]
		if file == "":
			var dl: Dictionary = Game.storage.dungeon_layout(int(args[0]), int(args[1]), int(args[2]), perimeter, MASK_OPEN, Rules.num("world.tile_rise_min", 2.0))
			if dl.is_empty() or (dl.chunks as Array).is_empty():
				return [[], Game.storage.get_error() if Game.storage.get_error() != "" else "no tiles", ""]
			return [dl.chunks, "", "seed %d: %s, %s" % [int(args[1]), "ok" if dl.ok else "FAILED", dl.note]]
		var text := FileAccess.get_file_as_string(file)
		var chunks := []
		var head := ""
		var on := false
		for line in text.split("\n"):
			if line.begins_with("seed ") and head == "":
				head = line.strip_edges()
			if line.begins_with("chunks (scene"):
				on = true
				continue
			if not on:
				continue
			var f := line.strip_edges().split("\t")
			if f.size() < 5:
				continue
			if f[2] == "perimeter" and not perimeter:
				continue
			var p := f[4].split(" ")
			chunks.append({"scene": int(f[0]), "position": Vector3(float(p[0]), float(p[1]), float(p[2]) if p.size() > 2 else 0.0),
				"rotation": Quaternion.IDENTITY, "role": f[2], "name": f[1]})
		return [chunks, "" if not chunks.is_empty() else "no chunks in the generator's output", head],
		func(r):
			if (r[0] as Array).is_empty():
				_fail("Dungeon: " + String(r[1]))
				return
			_trace("dungeon %s: %d tiles (%s)" % [str(args), (r[0] as Array).size(), r[2]])
			_load_many(-(int(args[0]) if not args.is_empty() else 1), r[0], "Dungeon %s: %d tiles, %s" % [
				str(args[0]) if not args.is_empty() else file.get_file(), (r[0] as Array).size(), r[2]]))


# The view goes: what a load still reads is for nobody, and _exit_tree waits for the worker. The load looks at this between
# two reads and ends (a world's took minutes on a cold disk: the game, closed meanwhile, stood all that time).
var _leaving := false


func _load_many(id: int, chunks: Array, title: String) -> void:
	if not Game.has_definitions:
		status.text = "Scenes need the definitions table (--defs= or SW_DEFS)."
		return
	current_id = id
	status.text = "Reading %d scene(s)..." % chunks.size()
	var l := lod
	var tex := tex_max if tex_max >= 0 else Game.scene_texture_size()
	if _t_asked == 0:
		_t_asked = Time.get_ticks_msec()
	# Where a loading screen stands (not a menu's backdrop, which comes behind a live screen) the
	# models' nodes are made on the main thread from the bytes the worker read:
	# every render resource a worker makes waits for the main loop's next turn, and 900 models took
	# 33 s to parse there against 6 s here. Chunks and cells that come in play stay on the worker.
	var on_main: bool = backdrop.is_empty() and not _check_models_on_worker
	var early := {"todo": {}, "made": {}}
	var started := Game.run(func():
		var t_work := Time.get_ticks_msec()
		Game.storage.set_texture_max_size(tex)
		var layouts := []
		var keys := {}
		var colors := {}
		var errors := []
		var tp := Time.get_ticks_usec()
		for c in chunks:
			if _leaving:
				return [[], {}, colors, errors, {}]
			var layout: Dictionary = Game.storage.scene_layout(int(c.scene))
			if layout.is_empty():
				errors.append("%d: %s" % [int(c.scene), Game.storage.get_error()])
				continue
			layout["chunk"] = c
			layouts.append(layout)
		Game.prof("scene worker: scene layouts", tp)
		tp = Time.get_ticks_usec()
		if not layer_sets.is_empty():
			# M17: the world's layers: their markers are world positions (a chunk at the origin)
			var ll: Dictionary = Game.storage.marker_sets_layout(layer_sets)
			if ll.is_empty():
				errors.append("layers: %s" % Game.storage.get_error())
			else:
				ll["chunk"] = {"scene": -1, "position": Vector3.ZERO, "rotation": Quaternion.IDENTITY}
				ll["world_layers"] = true
				layouts.append(ll)
		Game.prof("scene worker: world layers' layout", tp)
		for layout in layouts:
			# One GLB per appearance and look (W2a), keyed "appearance:look".
			if int(layout.appearance) > 0:
				keys["%d:0" % int(layout.appearance)] = true
			var ia: PackedInt32Array = layout.instances
			var il: PackedInt32Array = layout.looks
			var own_keys := {}   # every model the layout names (what a chunk left behind lets go of)
			var later := _later_actors(layout)
			layout["later_actors"] = later
			for i in ia.size():
				var key := "%d:%d" % [ia[i], il[i]]
				own_keys[key] = true
				if _stream_later(layout, i) or later.has(i):
					continue
				keys[key] = true
			layout["keys"] = own_keys
			if _leaving:
				return [[], {}, colors, errors, {}]
			_read_pictures(layout, colors)
		# the models first: the main thread makes their nodes while the rest is read (_early_come)
		var glbs := {}   # "appearance:look" -> the model's nodes (null: unreadable)
		if on_main:
			tp = Time.get_ticks_usec()
			_models_read(keys.keys(), l, tex, glbs, true)
			Game.prof("scene worker: models (%d)" % keys.size(), tp)
			_early_come.call_deferred(early, glbs.duplicate())
		if _leaving:
			return [[], glbs, colors, errors, {}]
		# the ground fields' meshes and materials, off the main thread (every layer is known by now:
		# one set of layer arrays for the load)
		tp = Time.get_ticks_usec()
		for layout in layouts:
			layout["terrain_nodes"] = (layout.get("terrains", []) as Array).map(func(t): return _terrain_mesh(t, colors))
			layout["strewn"] = (layout.get("terrains", []) as Array).map(func(t): return GroundClutter.nodes(t, Game.storage, _strewn_model.bind(l, tex)))
			if Decals.PATCHES:
				Decals.lay(layout, Game.storage)
		Game.prof("scene worker: ground fields", tp)
		if show_collision:
			for layout in layouts:
				if int(layout.appearance) > 0:
					layout["collision"] = Game.storage.collision(int(layout.appearance))
		if show_navigation:
			for layout in layouts:
				layout["navigation"] = Game.storage.navigation(int(layout.id))
		if _leaving:
			return [layouts, glbs, colors, errors, {}]
		if play and layouts.size() > 0:
			var t0 := Time.get_ticks_msec()
			tp = Time.get_ticks_usec()
			_walk_masks(chunks, layouts)
			Game.prof("scene worker: walk masks", tp)
			tp = Time.get_ticks_usec()
			_grids_kept_in()
			if _leaving:
				return [layouts, glbs, colors, errors, {}]
			var cols: int = Game.storage.nav_build(chunks, layer_sets)   # the world's layers' props block the paths too (docs/09 W6q)
			print("scenes: walk grid at the start: %d columns (%s)" % [cols, Game.storage.get_error()])
			Game.prof("scene worker: path grid", tp)
			if _leaving:
				return [layouts, glbs, colors, errors, {}]
			tp = Time.get_ticks_usec()
			if walker_actor > 0:
				play_actor = walker_actor
			var info: Dictionary = Game.storage.actor_animations(play_actor)
			var keys_of: Dictionary = info.get("animations", {})
			var app := int(info.get("appearance", -1))
			var clips := {}
			var th := Time.get_ticks_usec()
			for k in [["idle", "AnimKey_Neutral"], ["run", "AnimKey_Run"], ["stunned", Combat.KEY_STUNNED]]:
				clips[k[0]] = Game.storage.animation_clip(int(keys_of[k[1]]), app) if keys_of.has(k[1]) else {}
			# the hero's fall (combat.gd _hero_falls): the death clip of his own anim sets
			var fall := Stats.death_key(keys_of, 0)
			if fall != "":
				clips["death"] = Game.storage.animation_clip(int(keys_of[fall]), app)
			# A player's "Death" is one frame (0.03 s: the game lets the body fall by physics,
			# which is not made here), so he would stay standing. Ours (fight.fall_by_knockdown):
			# such a clip, shorter than fight.fall_clip_least s, gives way to the knockdown clip of
			# his sets (KEY_KNOCKDOWN), which lays him down and holds its last frame.
			# The same death's effects and his bones' solids (combat.gd deaths, ragdoll.gd): where
			# his death clip's effect group hands the body to physics (TriggerEventEnableRagdoll)
			# and his appearance has solids, he falls by them, as the game's player does, and the
			# knockdown clip is not needed. OURS (fight.hero_ragdoll): whether he does.
			_hero_fall = {}
			Game.prof("scene worker: hero's: first clips", th)
			th = Time.get_ticks_usec()
			var fight := Combat.new(Game.storage)
			Game.prof("scene worker: hero's: the fight's records", th)
			th = Time.get_ticks_usec()
			var hero_deaths: Dictionary = fight.deaths(keys_of, fight.topology_of(play_actor))
			var hero_fx: Dictionary = (hero_deaths.get(-1, {}) as Dictionary).get("fx", {})
			if (Rules.flag("fight.hero_ragdoll", true) or Ragdoll.hero_check) and hero_fx.get("ragdoll", false):
				var solids: Dictionary = Ragdoll.read(Game.storage, app)
				if not solids.is_empty():
					_hero_fall = {"ragdoll": solids, "physics": Ragdoll.physics(Game.storage, play_actor), "fx": hero_fx}
			if _hero_fall.is_empty() and Rules.flag("fight.fall_by_knockdown", true) and keys_of.has(Combat.KEY_KNOCKDOWN) \
					and float((clips.get("death", {}) as Dictionary).get("length", 0.0)) < Rules.num("fight.fall_clip_least", 0.2):
				clips["death"] = Game.storage.animation_clip(int(keys_of[Combat.KEY_KNOCKDOWN]), app)
			# the class's basic attack (combat.gd hero_attack): its clip is the entry of the actor's
			# anim sets under the power, the female's own where the set names one; the clip's
			# contact frame goes along as "hit_at"
			Game.prof("scene worker: hero's: his deaths", th)
			th = Time.get_ticks_usec()
			var basic: Dictionary = fight.hero_attack(play_actor)
			fight.potion_part()   # read here, on the worker (combat.gd drink)
			if int(basic.get("anim", -1)) > 0:
				clips["attack"] = Game.storage.animation_clip(int(basic.anim), app)
			var evade: Dictionary = fight.hero_evade(play_actor, app)      # with its power's numbers under "use" (hero.gd setup)
			if not evade.is_empty():
				clips["evade"] = evade
			_hero_basic = basic
			_hero_app = app
			# the skill of the bar's first slot: the first power of the class kit's default
			# loadout (stats.gd skills: SkillKitDefinition.arDefaultSkillLoadout), its clip as "skill"
			# and the rest of the bar (hero.gd skills): the loadout's other powers, then the kit's
			# skills in the order of their nLevelReq, fight.bar_skills in all (ours: the game's bar
			# holds what the player put there). A skill's clip is "skill<slot>".
			_hero_skill = {}
			_hero_skills = []
			var kit: Dictionary = fight.stats.skills(play_actor)
			_hero_resource = int(kit.get("resource", -1))
			var wanted: Array = []
			var req := {}
			for sk in kit.get("skills", []):
				req[int(sk.power)] = int(sk.level)
			for pw in kit.get("loadout", []):
				if int(pw) > 0 and not wanted.has(int(pw)):
					wanted.append(int(pw))
			var by_level: Array = (kit.get("skills", []) as Array).duplicate()
			by_level.sort_custom(func(x, y): return int(x.level) < int(y.level))
			for sk in by_level:
				if not wanted.has(int(sk.power)) and int(sk.power) != int(basic.get("power", -1)):
					wanted.append(int(sk.power))
			for pw in wanted:
				if _hero_skills.size() >= Rules.whole("fight.bar_skills", 4):
					break
				var use: Dictionary = fight.hero_skill(play_actor, int(pw))
				# a place on the bar for what the scene can show and count
				if Combat.unusable(use) != "":
					continue
				use["level"] = int(req.get(int(pw), 0))
				var slot := _hero_skills.size()
				if int(use.get("anim", -1)) > 0:
					clips["skill" if slot == 0 else "skill%d" % slot] = Game.storage.animation_clip(int(use.anim), app)
				_hero_skills.append(use)
				print("play: bar slot %d: %s from level %d, share %.2f, reach %.1f, cooldown %.1f, costs %s" % [slot, use.get("name", "?"),
					int(use.level), float(use.scalar), float(use.get("reach", 0.0)), float(use.get("cooldown", 0.0)), use.get("costs", [])])
			if not _hero_skills.is_empty():
				_hero_skill = _hero_skills[0]
			print("play: basic attack %s, clip %s" % [basic, clips.has("attack") and not (clips.attack as Dictionary).is_empty()])
			if app > 0:
				keys["%d:0" % app] = true
			_trace("play: grid %d columns (%s), actor %d %s, appearance %d, %d ms" % [cols, Game.storage.get_error(), play_actor,
				info.get("name", "?"), app, Time.get_ticks_msec() - t0])
			Game.prof("scene worker: hero's: attack and skills", th)
			th = Time.get_ticks_usec()
			# M8: a player's body from its parts; other actors use their appearance alone
			var hero_parts: Array = info.get("hero_parts", [])
			var hero_glbs := HeroBody.load_glbs(Game.storage, hero_parts) if hero_parts.size() > 1 else []
			if not hero_glbs.is_empty():
				_cloth_ahead(hero_parts.map(func(q): return int(q.appearance)))
				info["cloth_parts"] = HeroBody.load_cloth(Game.storage, hero_parts)
			if not hero_glbs.is_empty():
				_trace("play: hero body %s" % ", ".join(hero_parts.map(func(q): return String(q.name))))
			Game.prof("scene worker: hero's: body", th)
			th = Time.get_ticks_usec()
			if _leaving:
				return [layouts, glbs, colors, errors, {}]
			layouts[0]["hero"] = {"app": app, "clips": clips, "glbs": hero_glbs, "info": info}
			# sound (area_sound.gd, step_sound.gd): what the records say, read here on the worker
			layouts[0]["area_sound"] = AreaSound.read(Game.storage, layouts, -id if id < 0 else -1)
			for li in layouts.size():
				layouts[0].area_sound.chunks[li]["foliage"] = FoliageSound.read(Game.storage, layouts[li], Game.kept_var)
			Game.prof("scene worker: hero's: the world's sounds", th)
			th = Time.get_ticks_usec()
			layouts[0]["devices"] = Devices.read(Game.storage, layouts, -id if id < 0 else -1)
			Game.prof("scene worker: hero's: the world's devices", th)
			th = Time.get_ticks_usec()
			layouts[0]["step_sound"] = StepSound.read(Game.storage, play_actor, {"idle": int(keys_of.get("AnimKey_Neutral", -1)), "run": int(keys_of.get("AnimKey_Run", -1)), "attack": int(basic.get("anim", -1))})
			# the sounds of the hero's own clips and their files, as the monsters' in _read_ambient
			# (his steps are step_sound.gd's)
			if play_actor > 0:
				var t_hs := Time.get_ticks_msec()
				var hero_snd_anims := {}
				for cn in layouts[0].step_sound.get("clips", {}):
					hero_snd_anims[cn] = int(layouts[0].step_sound.clips[cn].anim)
				var hero_snd: Dictionary = ClipSound.read(Game.storage, play_actor, hero_snd_anims)
				var hero_streams := {}
				for snd in ClipSound.sounds_ahead(hero_snd, 0, true)[0]:
					var got: Array = AreaSound.read_shot(Game.storage, int(snd))
					if got[0] != null:
						hero_streams[int(snd)] = got[0]
				layouts[0]["hero_clip_sound"] = {"actor": play_actor, "data": hero_snd, "streams": hero_streams, "ms": Time.get_ticks_msec() - t_hs}
			Game.prof("scene worker: hero's: his sounds", th)
			Game.prof("scene worker: hero", tp)
			if _leaving:
				return [layouts, glbs, colors, errors, {}]
			# M13: the markers' actors: their idle and walk clips, for those placed as their own
			# appearance (an "Arrangement" actor places other models)
			if not no_ambient:
				var t1 := Time.get_ticks_msec()
				var amb := {}
				_read_ambient(layouts, {}, amb, l, tex)
				layouts[0]["ambient"] = amb
				for layout in layouts:
					layout["dressed"] = _people_dressed(layout, null, l, tex)
				if _leaving:
					return [layouts, glbs, colors, errors, {}]
				# the monsters the layers' spawners put out later, for warm_spawners
				var sets := Array(layer_sets)
				for layout in layouts:
					for la in layout.get("layers", []):
						if int(la.get("instances", 0)) == 0:
							sets.append(int(la.get("marker_set", -1)))
				var ts := Time.get_ticks_usec()
				layouts[0]["spawn_ahead"] = _spawner_actors(sets)
				Game.prof("scene worker: marker actors: the spawners'", ts)
				Game.prof("scene worker: marker actors", t1 * 1000)
				_trace("ambient: %d marker actors read, %d with an idle clip, %d ms" % [amb.size(),
					amb.values().filter(func(v): return not v.is_empty()).size(), Time.get_ticks_msec() - t1])
		if path_ends.size() == 2 and layouts.size() > 0:
			var t0 := Time.get_ticks_msec()
			var pts: PackedVector3Array = Game.storage.find_path_chunks(chunks, path_ends[0], path_ends[1])
			var length := 0.0
			for i in range(1, pts.size()):
				length += pts[i].distance_to(pts[i - 1])
			_trace("path: %d steps, %.1f m, %d ms (%s)" % [pts.size(), length, Time.get_ticks_msec() - t0, Game.storage.get_error()])
			layouts[0]["path"] = pts
			if walker_actor > 0:
				var info: Dictionary = Game.storage.actor_animations(walker_actor)
				walker_app = int(info.get("appearance", -1))
				walker_keys = info.get("animations", {})
				_trace("actor %d %s: appearance %d, %d animation keys" % [walker_actor, info.get("name", "?"), walker_app, walker_keys.size()])
			if walker_app > 0 and pts.size() > 1:
				keys["%d:0" % walker_app] = true
				# the clip whose name has the asked part as a whole word ("_run" not "_attk_run" first:
				# fewest other words), else any that contains it
				var pick := -1
				var pick_name := ""
				var pick_score := 1 << 20
				var names := []
				for an in Game.storage.model_animations(walker_app):
					var nm := String(an.name).to_lower()
					if not nm.contains(walker_anim.to_lower()):
						continue
					names.append(nm)
					var score := nm.split("_").size() * 100 + nm.length()
					for bad in ["attk", "attack", "stunned", "injured", "spawn", "death"]:
						if nm.contains(bad):
							score += 10000
					if score < pick_score:
						pick = int(an.id)
						pick_name = nm
						pick_score = score
				_trace("walker candidates: %s" % ", ".join(names))
				if walker_keys.has(walker_anim):
					pick = int(walker_keys[walker_anim])
					pick_name = "%s (key %s)" % [pick, walker_anim]
				var clip: Dictionary = Game.storage.animation_clip(pick, walker_app) if pick >= 0 else {}
				_trace("walker %d: animation %s (%d)" % [walker_app, pick_name, pick])
				layouts[0]["walker"] = {"app": walker_app, "clip": clip}
				if walk_speed <= 0.0:
					# M2: clips play in place; wvAvgVel is how fast the actor moves (along +X)
					var v: Vector3 = clip.get("velocity", Vector3.ZERO)
					walk_speed = v.length() if v.length() > 0.1 else (5.0 if pick_name.contains("run") else 2.0)
		tp = Time.get_ticks_usec()
		var parts := {}
		if not no_effects:
			for layout in layouts:
				for p in layout.get("particles", []):
					if not parts.has(int(p.particle)):
						parts[int(p.particle)] = Game.storage.particle(int(p.particle))
		Game.prof("scene worker: particles", tp)
		tp = Time.get_ticks_usec()
		if _leaving:
			return [layouts, glbs, colors, errors, parts]
		_models_read(keys.keys().filter(func(k): return not glbs.has(k)), l, tex, glbs, on_main)
		Game.save_flags()
		Game.prof("scene worker: models (%d)" % keys.size(), tp)
		Game.storage.set_texture_max_size(0)
		_t_work = [t_work, Time.get_ticks_msec()]
		return [layouts, glbs, colors, errors, parts],
		func(r):
			if is_same(early, _early):
				_early = {}
			(r[1] as Dictionary).merge(early.made, true)
			if id != current_id or r[0].is_empty() or _leaving:
				for t in (r[1] as Dictionary).values():
					if t is Node:
						t.free()
			if id != current_id or _leaving:
				return
			if r[0].is_empty():
				_fail("Scene %d: %s" % [id, ", ".join(r[3])])
				return
			if on_main:
				var tm := Time.get_ticks_usec()
				Game.storage.set_texture_max_size(tex)   # as on the worker: the second layers' pictures
				var models: Dictionary = r[1]
				for k in models:
					if models[k] is PackedByteArray:
						models[k] = _model_scene(models[k], false, String(k))
				var ts := Time.get_ticks_usec()
				for k in models:
					if models[k] != null:
						_models_snowy += _layered_snow(models[k], _model_up.basis)
				Game.prof("scene main: snow layers", ts)
				Game.storage.set_texture_max_size(0)
				Game.save_flags()
				Game.prof("scene main: models' nodes (%d)" % models.size(), tm)
			particle_defs = r[4]
			_show(r[0], r[1], r[2], title))
	if started:
		_early = early
	if started and not _chunk_job.is_empty():
		_chunk_let_be()   # a chunk of the world before, between two stretches of its read
	if not started:
		if not backdrop.is_empty() or game_view:
			# a menu backdrop or the menu's world waits its turn (the menu reads ahead)
			Game.ask_again(self, func(): _load_many(id, chunks, title))
			return
		status.text = "Busy; try again in a moment."


# The marker actors of the layouts in the order they are read in, and which of them are people.
func _ambient_order(layouts: Array) -> Array:
	# the world's layers first (M17: the quest's people), then the scenes' own
	# (the layers' people, actors whose record says a person (stats.gd is_person), before their props and past the limit: by
	# the name "NPC_..." alone the guard of Kyovashad's gate, Frac_Prologue_NewGuard, was never put there)
	var order := []
	var people := {}
	var asked := {}
	for layout in layouts.filter(func(x): return x.get("world_layers", false)):
		var theirs: PackedInt32Array = layout.get("instance_actors", PackedInt32Array())
		var not_yet: Dictionary = layout.get("later_actors", {})
		for i in theirs.size():
			var act := theirs[i]
			if act > 0 and not asked.has(act) and not not_yet.has(i):
				asked[act] = true
				var kind := _who_is(act)
				if bool(kind.get("npc", false)) or Game.storage.sno_name(act).begins_with("NPC_"):
					people[act] = true
	order.append_array(people.keys())
	for layout in layouts.filter(func(x): return x.get("world_layers", false)) + layouts.filter(func(x): return not x.get("world_layers", false)):
		var acts: PackedInt32Array = layout.get("instance_actors", PackedInt32Array())
		var later: Dictionary = layout.get("later_actors", {})
		for i in acts.size():
			if not later.has(i):
				order.append(acts[i])
	return [order, people]


# Worker: the clips (idle, walk, death, a door's opening) and a generated NPC's parts of the layouts'
# marker actors, into `amb` (actor -> its entry, {} for one with nothing to play); those in `known`
# were read before.
var _beside := {}      # actor -> true: a marker puts one of his kind on the hero's side (eTeamIndex 2), whatever team his own record names
func _note_beside(layout: Dictionary) -> void:
	var teams: Dictionary = layout.get("instance_teams", {})
	for i in teams:
		if int(teams[i]) == Stats.TEAM_ALLIES:
			_beside[int(layout.instance_actors[i])] = true


func _read_ambient(layouts: Array, known: Dictionary, amb: Dictionary, l: int, tex: int, no_cap := false) -> void:
	for lay in layouts:
		_note_beside(lay)
	var fight := Combat.new(Game.storage)
	var tw := Time.get_ticks_usec()
	var whom := _ambient_order(layouts)
	Game.prof("scene worker: actors': who they are", tw)
	for act in whom[0]:
		if _leaving:
			return
		var tp := Time.get_ticks_usec()
		_read_ambient_one(int(act), fight, whom[1], known, amb, l, tex, no_cap)
		if Time.get_ticks_usec() - tp > 300000:   # ours: worth a line of its own
			print("scenes: actor %d read in %d ms" % [int(act), (Time.get_ticks_usec() - tp) / 1000])


# Worker: what stats.gd knows of an actor (a person, a foe): those who come with a chunk or a layer in play are not
# in _ambient_order's list, and past the limit they stood without their clips, so that nobody could talk to them.
var _who: Stats = null
func _who_is(act: int) -> Dictionary:
	if _who == null:
		_who = Stats.new(Game.storage)
	return _who.facts(act)


# What the records say of an actor is worked out once and kept on the disk (game.gd kept_as): 17 kinds of monsters in the
# layers of a quest took 23 s at each start. Kept anew when a script that works it out changes. OURS (load.actors_kept): whether.
const Held = preload("res://viewer/held.gd")
const ACTOR_CODE := ["held", "thrown", "combat", "monster_casts", "stagger", "clip_phases", "missiles", "stats", "states", "clip_sound", "ragdoll", "hero_body"]
const CLIP_FORM := ClipAnim.CLIP_FORM
const KEYS_FORM := ClipAnim.KEYS_FORM
const BodyShape = preload("res://viewer/body_shape.gd")
const BOX_FORM := "c"      # raised when _box_of_foe gives another box
# `by`: the scripts that work this value out, where it is not the fight's: a change to any of ACTOR_CODE had everything read
# again, some 30 s of a load for what those scripts have no part in.
func _actor_kept(key: String, make: Callable, also := "", by := ACTOR_CODE):
	if not Rules.flag("load.actors_kept", true):
		return make.call()
	return Game.kept_as(key, (Game.code_mark(by) if not by.is_empty() else "") + also, make)


# Worker: a clip for an appearance.
func _clip_of(anim: int, app: int, permutation := 0) -> Dictionary:
	var tp := Time.get_ticks_usec()
	var make := func(): return Game.storage.animation_clip(anim, app, permutation)
	var c: Dictionary = Game.kept_as("clip_%d_%d" % [anim, app] + ("_%d" % permutation if permutation > 0 else ""), CLIP_FORM, make) if Rules.flag("load.actor_clips_kept", true) else make.call()
	Game.prof("scene worker: actors': clips", tp)
	return ClipAnim.compact(c)


# Worker: the clip with the motion the materials of the look it changes to play (docs/10_actors.md M18c, M18d): the pieces' tracks
# beside the bones' own, and "passes", the second from which the pieces lie still enough to be walked through. The clip
# itself when that look plays none. OURS (world.vat_still): how slow is still.
const VAT_FORM := "5"      # raised when SwStorage.vat_tracks gives a motion another way
func _with_vat(clip: Dictionary, app: int, look: int) -> Dictionary:
	if look < 0 or clip.is_empty() or not Rules.flag("world.vat_pieces", true):
		return clip
	var fps := float(clip.fps)
	var vat: Dictionary = Game.kept_as("vat_%d_%d_%s_%d" % [app, look, str(fps), int(clip.keys)], VAT_FORM, func():
		var got: Dictionary = Game.storage.vat_tracks(app, look, fps, int(clip.keys))
		return got if not got.is_empty() else {"keys": 0})
	if int(vat.keys) <= 0:
		return clip
	var out: Dictionary = clip.duplicate()
	var more := int(vat.keys) - int(clip.keys)
	out["tracks"] = (clip.tracks as Array).map(func(t):
		if more <= 0:
			return t
		var longer: Dictionary = (t as Dictionary).duplicate()      # the bones stay as the clip leaves them
		for part in [["rotation", 4], ["translation", 3], ["scale", 3]]:
			var v: PackedFloat32Array = t[part[0]]
			if v.size() == int(clip.keys) * int(part[1]):
				v = v.duplicate()
				var last := v.slice(v.size() - int(part[1]))
				for i in more:
					v.append_array(last)
				longer[part[0]] = v
		return longer) + (vat.tracks as Array)
	out["keys"] = int(vat.keys)
	out["length"] = (int(vat.keys) - 1) / fps
	var still := Rules.num("world.vat_still", 0.5) / fps
	var speed: PackedFloat32Array = vat.speed
	var k := speed.size() - 1
	while k > 0 and speed[k] <= still:
		k -= 1
	out["passes"] = k / fps
	return out


# Worker: the look an actor wears of its appearance (own_look.gd default_look): the seasonal goblin, the white rabbit.
func _own_look(act: int, app: int) -> int:
	return int((_actor_kept("own_look_%d" % act, func(): return {"look": OwnLook.default_look(Game.storage, act, app)}, "", ["own_look"]) as Dictionary).get("look", 0))


# Worker: another look of it (a death's, a break's) with the actor's variant in it (own_look.gd worn_look).
func _worn_look(act: int, app: int, look: int) -> int:
	return int((_actor_kept("worn_%d_%d_%d" % [act, app, look], func(): return {"look": OwnLook.worn_look(Game.storage, act, app, look)}, "", ["own_look"]) as Dictionary).get("look", look)) if look >= 0 else look


# The key of the model of an actor put down in play, from what the worker read of it (_read_ambient_one).
static func _body_key(ac: Dictionary) -> String:
	return "%d:%d" % [int(ac.get("app", -1)), int(ac.get("look", 0))]


# Worker: the cloth of appearances, known to HeroBody.load_cloth from here on.
func _cloth_ahead(apps: Array) -> void:
	for app in apps:
		HeroBody._cloth_lock.lock()
		var known: bool = HeroBody._cloth_cache.has(int(app))
		HeroBody._cloth_lock.unlock()
		if known:
			continue
		var kept: Array = _actor_kept("cloth_%d" % int(app), func():
			var info: Dictionary = Game.storage.model_info(int(app))
			return [HeroBody.cloth_of(Game.storage, info)] if not info.is_empty() else [], "", ["hero_body"])
		if not kept.is_empty():
			HeroBody._cloth_lock.lock()
			HeroBody._cloth_cache[int(app)] = kept[0]
			HeroBody._cloth_lock.unlock()


# Worker: a sound's file as a stream (area_sound.gd read_shot): one read for all the actors that have it, while it is held.
var _shots := {}         # sound -> WeakRef
func _shot(sound: int) -> AudioStream:
	var had: WeakRef = _shots.get(sound)
	var s: AudioStream = had.get_ref() if had != null else null
	if s == null:
		s = AreaSound.read_shot(Game.storage, sound)[0]
		if s != null:
			_shots[sound] = weakref(s)
	return s


# Worker: a monster's fighting data, known to every Combat from here on (combat.gd know).
func _know(fight, act: int) -> void:
	if act <= 0 or Combat._known_of(act) != null:
		return
	var k: Dictionary = _actor_kept("foe_%d" % act, func():
		fight.know(act)
		var got = Combat._known_of(act)
		return got if got is Dictionary and not (got.monster as Dictionary).is_empty() else {},
		str([Rules.num("fight.execution_from", 30.0), Rules.num("fight.cast_every", 15.0), Rules.num("fight.phase_loop", 2.0), Rules.flag("fight.clip_phases", true)]))
	if not k.is_empty() and Combat._known_of(act) == null and fight.stats.knows(act):
		Combat._known_lock.lock()
		Combat._known[act] = k
		Combat._known_lock.unlock()


# Whether the player uses an actor: it carries gizmo data of any kind but those that work by themselves or are only struck.
const NOT_USED := ["DestroyableObjectGizmoData", "TriggerGizmoData", "SpawnerGizmoData"]
static var _gizmo_type := RegEx.create_from_string("\"__type\"\\s*:\\s*\"(\\w+GizmoData)\"")
func _is_used(act: int) -> bool:
	for m in _gizmo_type.search_all(Game.storage.record_json(act)):
		if not (m.get_string(1) in NOT_USED):
			return true
	return false


# Worker: one marker actor's clips, sounds, deaths and looks, into `amb`.
func _read_ambient_one(act: int, fight, people: Dictionary, known: Dictionary, amb: Dictionary, l: int, tex: int, no_cap := false) -> void:
	if act <= 0 or amb.has(act) or known.has(act):
		return
	_hangs(act)
	var tp := Time.get_ticks_usec()
	_know(fight, act)
	Game.prof("scene worker: actors': their fight", tp)
	# past the cap only people, monsters (a quest wants them dead: the villagers of quest 449860) and things one uses (doors, the
	# hero's way through walls; the altars of quest 449510, which stood as bodies alone after a long walk) are still read
	if not no_cap and amb.size() + known.size() >= AMBIENT_MAX and not people.has(act) and fight.monster(act).is_empty() \
			and not bool(_who_is(act).get("npc", false)) and not _is_used(act):
		amb[act] = _body_alone(act)
		return
	tp = Time.get_ticks_usec()
	var ai: Dictionary = _actor_kept("keys_%d" % act, func():
		var all: Dictionary = Game.storage.actor_animations(act)
		return {"appearance": all.appearance, "animations": all.animations, "box": _box_of_foe(act), "core": int(all.get("core", act)), "core_at": all.get("core_at", Transform3D.IDENTITY)} if all.has("animations") else {"box": _box_of_foe(act)}, KEYS_FORM + BOX_FORM, [])
	var an: Dictionary = ai.get("animations", {})
	var aapp := int(ai.get("appearance", -1))
	var e := {"app": aapp, "look": _own_look(act, aapp)}
	if not (ai.get("box", []) as Array).is_empty():
		e["box"] = ai.box
	if int(ai.get("core", act)) != act:
		e["core_at"] = ai.get("core_at", Transform3D.IDENTITY)
	Game.prof("scene worker: actors': keys of their clips", tp)
	tp = Time.get_ticks_usec()
	_fx_of_actor(aapp)
	Game.prof("scene worker: actors': glowing surfaces", tp)
	var sound_anims := {}   # slot -> animation, for the monster's clip sounds below
	# a monster's own clips beside them (combat.gd clip_slots: its hit reaction, its run, its attack)
	for k in [["idle", "AnimKey_Neutral"], ["walk", "AnimKey_Walk"], ["death", Stats.death_key(an, int(_hero_basic.get("damage_type", 0)))]] + fight.clip_slots(act, an):
		if an.has(k[1]):
			var part := int(k[2]) if k.size() > 2 else 0      # a phase of the power's clip
			sound_anims[k[0]] = int(an[k[1]]) if part == 0 else [int(an[k[1]]), part]
			var c := _clip_of(int(an[k[1]]), aapp, part)
			if not c.is_empty():
				e[k[0]] = c
	# how a person speaks (townsfolk.gd TALK), or his first line waited for it
	if an.has("AnimKey_Talk") and Rules.flag("talks.clip_with_person", true) and bool(_who_is(act).get("npc", false)):
		TownsfolkScript.keeper = Game
		var tc := TownsfolkScript.lasting_clip(Game.storage, int(an["AnimKey_Talk"]), aapp)
		if not tc.is_empty():
			e["talk"] = tc
	# a monster's clips' sounds (clip_sound.gd take): read here with the world, once for the kind
	# of actor; in play the worker is busy with the world and they came after his first step
	if not fight.monster(act).is_empty():
		sound_anims.merge(ClipSound.death_anims(an))   # every death he has a clip for (ambient.gd plays the blow's kind)
		tp = Time.get_ticks_usec()
		e["clip_sound"] = _actor_kept("clipsound_%d" % act, func(): return ClipSound.read(Game.storage, act, sound_anims),
			var_to_str([sound_anims, ClipSound.GROUP_DEPTH, ClipSound.FALLBACK_DEPTH]).md5_text(), ["clip_sound", "stats"])
		Game.prof("scene worker: actors': clips' sound events", tp)
		# and those sounds' files (area_sound.gd read_shot), so that none waits for the worker in
		# play. OURS (sound.clip_ahead_step_sounds): how many of the steps' grounds at most.
		var t_snd := Time.get_ticks_msec()
		var ahead: Array = ClipSound.sounds_ahead(e.clip_sound, Rules.whole("sound.clip_ahead_step_sounds", 24))
		var streams := {}
		for snd in ahead[0]:
			var got := _shot(int(snd))
			if got != null:   # (one not read is left to the play's own reading, which says why)
				streams[int(snd)] = got
		Game.prof("scene worker: actors': sound files", t_snd * 1000)
		e["clip_streams"] = streams
		e["clip_streams_note"] = "%d sound files (%d of them steps' grounds) in %d ms" % [streams.size(), int(ahead[1]), Time.get_ticks_msec() - t_snd]
	# a weapon in its hands (combat.gd carried), for those who fight: the foes, and one who goes with the hero
	var goes_along: bool = Game.storage.sno_name(act).contains("_Follower") or bool((_actor_kept("side_%d" % act, func():
			var rec = JSON.parse_string(Game.storage.record_json(act))
			return {"his": rec is Dictionary and int(rec.get("eDefaultTeam", 0)) == Stats.TEAM_ALLIES}) as Dictionary).get("his", false))
	if goes_along or _beside.has(act):      # (Prava leads an escort: 0.9 m/s walking, 5 running by her archetype; her own team is 1)
		var gaits: Dictionary = _actor_kept("gaits_%d" % act, func(): return fight.gaits(act))
		var kept_gaits := {"walk": {"speed": float(gaits.get("walk", 0.0)), "clip": 0.0}}
		for k in [["run", "AnimKey_Run"], ["sprint", "AnimKey_Sprint"]]:
			if float(gaits.get(k[0], 0.0)) > 0.0 and an.has(k[1]):
				var gc := _clip_of(int(an[k[1]]), aapp)
				if not gc.is_empty():
					e[k[0]] = gc
					var gv := (gc.get("velocity", Vector3.ZERO) as Vector3).length()
					kept_gaits[k[0]] = {"speed": float(gaits[k[0]]), "clip": gv if gv > 0.1 else float(gaits[k[0]])}
		e["gaits"] = kept_gaits
	if goes_along:
		# his blows (combat.gd monster, as an ally): those his sets have a clip for
		var fighter: Dictionary = _actor_kept("ally_%d" % act, func(): return fight.monster(act, true))
		if not fighter.is_empty():
			var blows := []
			for at in (fighter.attacks as Array).slice(0, maxi(1, Rules.whole("fight.monster_attacks_most", 4))):
				var bc := _clip_of(int(at.anim), aapp)
				if not bc.is_empty():
					e[String(at.slot)] = bc
					blows.append(at)
			if an.has(Combat.KEY_READY):
				var rc := _clip_of(int(an[Combat.KEY_READY]), aapp)
				if not rc.is_empty():
					e["ready"] = rc
			e["ally"] = {"blows": blows, "damage_scalar": float(fighter.damage_scalar)}
	if goes_along or not fight.monster(act).is_empty():
		tp = Time.get_ticks_usec()
		var held := []
		var poses := e.keys().filter(func(k): return k in ["idle", "walk", "run"] or String(k).begins_with("attack"))
		for h in _actor_kept("carried_%d_%d" % [act, aapp], func():
				var got: Array = fight.carried(act)
				var places: Array = Game.storage.model_info(aapp).get("hardpoints", []) if not got.is_empty() else []
				for g in got:
					for p in places:
						if int(p.hash) == int(g.hardpoint):
							g["place"] = p
							break
				got = got.filter(func(g): return g.has("place"))
				if not goes_along:
					var info: Dictionary = Game.storage.model_info(aapp) if not got.is_empty() else {}
					for g in got:
						g["hand"] = Held.to_hand(info, g.place, poses.map(func(k): return e[k]))
				for g in got:
					g["points"] = MoreEffects.points_of(Game.storage.model_info(int(g.app)))
				return got, var_to_str(poses) + "points"):
			var glb: PackedByteArray = Game.glb_cached("s_%d_%d_%d_%d" % [int(h.app), int(h.look), l, tex], func(): return Game.storage.model_glb(int(h.app), l, int(h.look)))
			if not glb.is_empty():
				held.append({"glb": glb, "made": _packed(glb), "place": h.place, "at": h.at, "hand": h.get("hand", {}), "points": h.get("points", {})})
		if not held.is_empty():
			e["held"] = held
		Game.prof("scene worker: actors': weapons", tp)
	# the deaths by the kind of damage that kills (combat.gd deaths: each kind's own clip and
	# what its effect group does to the body), and, where a death hands the body to physics,
	# the solids and joints of its bones (ragdoll.gd)
	tp = Time.get_ticks_usec()
	var dd: Dictionary = _actor_kept("deaths_%d" % act, func(): return fight.deaths(an, fight.topology_of(act), act), "2:" + var_to_str(an).md5_text())
	Game.prof("scene worker: actors': deaths", tp)
	if not dd.is_empty():
		var kinds := {}
		var falls := false
		for kind in dd:
			var dc: Dictionary = e["death"] if e.has("death") and int(an.get(Stats.death_key(an, int(_hero_basic.get("damage_type", 0))), -1)) == int(dd[kind].anim) \
				else _clip_of(int(dd[kind].anim), aapp)
			if not dc.is_empty():
				kinds[kind] = {"clip": dc, "fx": dd[kind].fx, "key": dd[kind].key, "thrown": dd[kind].get("thrown", [])}
				falls = falls or bool((dd[kind].fx as Dictionary).get("ragdoll", false)) or (dd[kind].fx as Dictionary).has("falls")
		# the look a death changes the body to (its effect group's TriggerEventChangeLook: the
		# warg's "Death" names a look of its appearance): that look's model, for ambient.gd
		# to put on the body's bones as it dies. OURS (fight.dead_look): whether it is read.
		tp = Time.get_ticks_usec()
		var look_glbs := {}      # (several deaths change to one look)
		if Rules.flag("fight.dead_look", true):
			for kind in kinds:
				var want := int((kinds[kind].fx as Dictionary).get("look", -1))
				var dead: int = _actor_kept("look_%d_%d" % [aapp, want], func(): return fight.look_index(aapp, want)) if want >= 0 else -1
				dead = _worn_look(act, aapp, dead)
				if dead >= 0:
					var dapp := aapp
					kinds[kind]["look"] = dead
					kinds[kind]["clip"] = _with_vat(kinds[kind].clip, aapp, dead)
					if not look_glbs.has(dead):
						look_glbs[dead] = Game.glb_cached("s_%d_%d_%d_%d" % [dapp, dead, l, tex], func(): return Game.storage.model_glb(dapp, l, dead))
					kinds[kind]["look_glb"] = look_glbs[dead]
		Game.prof("scene worker: actors': looks of the dead", tp)
		e["deaths"] = kinds
		tp = Time.get_ticks_usec()
		if falls:
			if not _rag_read.has(aapp):
				_rag_read[aapp] = _actor_kept("solids_%d" % aapp, func(): return Ragdoll.read(Game.storage, aapp), "", ["ragdoll"])
			if not (_rag_read[aapp] as Dictionary).is_empty():
				e["ragdoll"] = _rag_read[aapp]
				e["physics"] = _actor_kept("physics_%d" % act, func(): return Ragdoll.physics(Game.storage, act), "", ["ragdoll"])
		Game.prof("scene worker: actors': solids of their bones", tp)
	# a thing that breaks into another look (combat.gd break_look: a barrel's pieces are a
	# skinned mesh its placed look hides): that look's model, for ambient.gd to show as the
	# death plays on it
	tp = Time.get_ticks_usec()
	if e.has("death"):
		var core := int(ai.get("core", act))   # W3f: the thing of its prefab whose looks and clips it has
		var broken: int = _actor_kept("breaks_%d_%d" % [core, aapp], func(): return fight.break_look(core, aapp))
		broken = _worn_look(core, aapp, broken)
		if broken >= 0:
			var bapp := aapp
			e["break_look"] = broken
			e["death"] = _with_vat(e.death, aapp, broken)
			e["corpse"] = fight.corpse_times(act)   # how long its pieces lie and fade
			e["break_glb"] = Game.glb_cached("s_%d_%d_%d_%d" % [bapp, broken, l, tex], func(): return Game.storage.model_glb(bapp, l, broken))
			e["break_made"] = _packed(e.break_glb)
	# one that goes to pieces by and by: the look of each stage (combat.gd stages)
	if e.has("death") and Rules.flag("fight.stages", true):
		var told: Array = _actor_kept("stages_%d_%d" % [act, aapp], func(): return fight.stages(act, aapp))
		if not told.is_empty():
			var sapp := aapp
			e["stages"] = told.map(func(s):
				var one: Dictionary = (s as Dictionary).duplicate()
				one["look"] = _worn_look(act, sapp, int(one.look))
				if int(one.look) >= 0:
					one["look_glb"] = Game.glb_cached("s_%d_%d_%d_%d" % [sapp, int(one.look), l, tex], func(): return Game.storage.model_glb(sapp, l, int(one.look)))
				return one)
	Game.prof("scene worker: actors': looks of the broken", tp)
	# a door (DoorGizmoData actor): its AnimKey_Opening clip plays when the hero interacts. A living being may have the
	# clip too (bandit_melee_bomb_phys, 200605: it was opened, not struck)
	if an.has("AnimKey_Opening") and fight.monster(act).is_empty():
		var c := _clip_of(int(an["AnimKey_Opening"]), aapp)
		if not c.is_empty():
			var opens := int(an["AnimKey_Opening"])
			var look: Dictionary = _actor_kept("open_look_%d_%d" % [opens, aapp], func():
				return {"look": fight.look_index(aapp, int(fight.clip_death_effects(opens, fight.topology_of(act)).get("look", -1))),
					"thrown": ThrownScript.of_clip(fight, opens, fight.topology_of(act))})
			e["open"] = _with_vat(c, aapp, int(look.look))
			if not (look.thrown as Array).is_empty():
				e["open_thrown"] = look.thrown
			e["door"] = true
			e["actor"] = act
	# M17: a generated NPC (its appearance an invisible base body): its parts'
	# models, worn on the base's skeleton (docs/07 A14)
	tp = Time.get_ticks_usec()
	if Game.storage.sno_name(aapp).ends_with("_invisible"):
		e.merge(_dressed(NpcDyes.dress(Game.storage, act), l, tex), true)
		Game.prof("scene worker: actors': what they are made of", tp)
	var tree: Dictionary = _actor_kept("tree_%d" % act, func(): return AnimTree.of_actor(Game.storage, act), "", ["anim_tree"])
	if not tree.is_empty():
		e["tree"] = tree
	# one whose record has all its surfaces in another shader (a lost soul: a ghost)
	var number: int = _actor_kept("shader_override_%d" % act, func():
		var rec = JSON.parse_string(Game.storage.record_json(act))
		return int(rec.get("dwDefaultShaderMapOverride", -1)) if rec is Dictionary else -1, "", [])
	if number > 0 and number != 0xFFFFFFFF:
		var all := IgcMat.appearance_materials(Game.storage, aapp)
		for g in e.get("parts", []):
			all.append_array(IgcMat.glb_materials(g))
		var worn := IgcMat.overridden(Game.storage, all, number)
		if not worn.is_empty():
			e["worn"] = worn
	tp = Time.get_ticks_usec()
	# its own cloth (docs/07 A10: a mane, a loincloth), for ambient.gd to run on its bones
	if Rules.flag("world.cloth", true) and aapp > 0:
		_cloth_ahead([aapp])
		e["cloth"] = HeroBody.load_cloth(Game.storage, [{"appearance": aapp}])[0]
	Game.prof("scene worker: actors': cloth", tp)
	# where on it the things its death or opening puts out begin (thrown.gd)
	var out_at := {}
	for t in e.get("open_thrown", []) + ((e.get("deaths", {}) as Dictionary).values() + e.get("stages", [])).reduce(func(all, d): return all + d.get("thrown", []), []):
		if int(t.hardpoint) != 0:
			out_at[int(t.hardpoint)] = []
	if not out_at.is_empty():
		e["thrown_at"] = _actor_kept("thrown_at_%d_%d" % [act, aapp], func():
			for p in Game.storage.model_info(aapp).get("hardpoints", []):
				if out_at.has(int(p.hash)):
					out_at[int(p.hash)] = [String(p.bone), Transform3D(Basis((p.rotation as Quaternion).normalized()), p.position as Vector3)]
			return out_at, var_to_str(out_at.keys()).md5_text(), [])
	amb[act] = e if e.has("idle") or e.has("open") or not (e.get("parts", []) as Array).is_empty() else _body_alone(act)
	if is_same(amb[act], e) and Rules.flag("world.breaks_near", true):
		var near: float = _actor_kept("breaks_near_%d" % act, func(): return float(ActorFields.of(fight._rec(act)).get("breaks_near", -1.0)), "", ["actor_fields"])
		if near > 0.0:
			e["near"] = near


# Worker: whether it is a thing that hangs and sways (hanging.gd), and its cloth.
func _hangs(act: int) -> void:
	if not Rules.flag("world.sway", true) or not Hanging.of(act).is_empty():
		return
	var d: Dictionary = (_actor_kept("hangs_%d" % act, func(): return {"is": Hanging.read(Game.storage, act)}, "", ["hanging", "ragdoll"]) as Dictionary).is
	if not d.is_empty():
		_cloth_ahead([int(d.appearance)])
	Hanging.know(act, d)


# Worker: a gizmo with no clips read (past AMBIENT_MAX, or it has none) whose record stands in the
# way as the walk grid's blockers do (docs/09 W6r: ptCollData eNavBehavior 1, a cylinder or a box;
# those of eType 4 and 5 are in the grid): its body alone (bodies.gd), so that it is not walked through
# (a barricade), and whether a blow destroys it (DestroyableObjectGizmoData, BreakableContainerGizmoData). {} for any other; a door
# whose clip is not read stays open, or it would close its doorway for good.
func _body_alone(act: int) -> Dictionary:
	if not Rules.flag("play.bodies_from_record", true):
		return {}
	var rec = JSON.parse_string(Game.storage.record_json(act))
	if not rec is Dictionary or not rec.get("snoAppearance") is Dictionary:
		return {}
	if int(rec.get("eType", -1)) != 2:
		return _falls_near(act, rec)
	var coll = rec.get("ptCollData")
	var shape := BodyShape.of(rec)
	if shape.is_empty() or int(coll[0].get("eNavBehavior", 0)) != 1:
		return _falls_near(act, rec)
	var breaks := false
	for g in rec.get("ptGizmoData", []):
		if g is Dictionary and String(g.get("__type", "")) == "DoorGizmoData":
			return {}
		breaks = breaks or (g is Dictionary and String(g.get("__type", "")) in ["DestroyableObjectGizmoData", "BreakableContainerGizmoData"])
	var e := {"app": int(rec.snoAppearance.get("sno", -1)), "destroyable": breaks}
	e["look"] = _own_look(act, int(e.app))
	if shape.has("radius"):
		e["body"] = float(shape.radius)
		e["at"] = shape.at      # (beside its marker in 996 of 13,666)
	else:
		# seen from above: the box's middle and half sides, and the circle round the actor that holds it
		e["box"] = BodyShape.box_of(shape)
		e["tall"] = float(shape.tall)
		e["body"] = (shape.at as Vector2).length() + (shape.half as Vector2).length()
	return e.merged(_falls_near(act, rec).merged({"destroyable": breaks}, true) if breaks else {})


# Worker: what stands in nobody's way and falls apart, or flies off, as somebody comes near (actor_fields.gd "breaks_near").
func _falls_near(act: int, rec: Dictionary) -> Dictionary:
	var said := ActorFields.of(rec)
	if not said.has("breaks_near") or not Rules.flag("world.breaks_near", true):
		return {}
	var app := int(rec.snoAppearance.get("sno", -1))
	return {"app": app, "look": _own_look(act, app), "destroyable": true, "body": 0.0, "near": float(said.breaks_near)}


# Worker: a living being whose body is a box that shuts the way (the weak wall of Guulrahn's jail, 976098): the box seen from
# above, its middle and half sides; [] for all others, who are kept off by their radius. So is a door: a plate (0.25 by 1.5 m half
# its sides) in 59 of 61 doors looked at, whose circle (wcylBounds, 1.1 to 4.2 m) holds the whole width and kept him as far off.
static func _is_door(rec: Dictionary) -> bool:
	return rec.get("ptGizmoData") is Array and (rec.ptGizmoData as Array).any(func(g): return g is Dictionary and String(g.get("__type", "")) == "DoorGizmoData")


func _box_of_foe(act: int) -> Array:
	var rec = JSON.parse_string(Game.storage.record_json(act))
	var shape := BodyShape.of(rec) if rec is Dictionary else {}
	if shape.is_empty():
		return []
	# ... and so is any other thing but a portal, which one walks into: a chest is no circle, and 296 stand beside their marker
	if int(rec.get("eType", -1)) == 2 and not _is_door(rec) and Rules.flag("play.things_boxes", true):
		return [] if _is_portal(rec) else BodyShape.box_of(shape)
	if int(rec.get("eType", -1)) != 1 and not _is_door(rec) or int(rec.ptCollData[0].get("eNavBehavior", 0)) != 1 or not shape.has("half"):
		return []
	return BodyShape.box_of(shape)


static func _is_portal(rec: Dictionary) -> bool:
	return rec.get("ptGizmoData") is Array and (rec.ptGizmoData as Array).any(func(g): return g is Dictionary and String(g.get("__type", "")) == "PortalGizmoData")


# Worker: a ground layer's pictures (its material `m`), into `colors`.
func _read_layer(m: int, colors: Dictionary, tex: int, from = null) -> void:
	var st = from if from != null else Game.storage
	if colors.has(m):
		return
	# kept on the disk once worked out (a load's layers took 10 to 14 s), the normal and
	# AO pictures at the size the layer arrays take them (_layer_image makes them so anyway)
	var kept: Dictionary = Game.kept_var("layer_%d_%d_%d" % [m, tex, LAYER_SIZE], func():
		var li := _layer_info(m, st)
		return {"color": Game.img_pack(st.material_color(m)), "normal": Game.img_pack(_layer_fit(li.get("normal"))),
			"ao": Game.img_pack(_layer_fit(li.get("ao"))), "uv": li.get("uv")})
	colors[m] = Game.img_unpack(kept.get("color"))
	var info := {}
	if kept.get("uv") != null:
		info["uv"] = kept.uv
	for k in ["normal", "ao"]:
		var img: Image = Game.img_unpack(kept.get(k))
		if img != null:
			img.convert(Image.FORMAT_RG8 if k == "normal" else Image.FORMAT_R8)   # all the arrays take of it (_layer_set_step)
			info[k] = img
	colors["info:%d" % m] = info


# Worker: a layout's pictures into the load's `colors`: its ground decals' (W11) and its terrain
# layers' colours, once per material (W4b).
func _read_pictures(layout: Dictionary, colors: Dictionary) -> void:
	if not colors.has("decals"):
		colors["decals"] = {}
	var tp := Time.get_ticks_usec()
	if not colors.has("decals_made"):
		colors["decals_made"] = {}
	Decals.read(Game.storage, layout, colors["decals"], colors["decals_made"])
	Decals.textures(layout, colors["decals"], colors["decals_made"])
	Game.prof("scene worker: decal pictures", tp)
	tp = Time.get_ticks_usec()
	var tex := tex_max if tex_max >= 0 else Game.scene_texture_size()
	for t in layout.get("terrains", []):
		for m in t.layers:
			_read_layer(int(m), colors, tex)
	Game.prof("scene worker: terrain layer pictures", tp)


# Worker: a model's nodes from its GLB, or null when it cannot be read. The GLB turns the model's Z
# up into glTF's Y up on its root children; the whole scene is turned once, on `world` (_model_up),
# so each model goes back to model space. Its layered materials get their second layer, its small
# and huge meshes cast no shadow, and one without a skeleton is marked "still" (placed in batches).
# ours: kept models read together (their bytes are held until parsed)
var MODELS_AT_ONCE: int:
	get: return Rules.whole("load.models_at_once", 48)
# `until` (Time.get_ticks_usec, 0: none): it stops then, after one model at least, and gives false when
# some are left.
func _models_read(keys: Array, l: int, tex: int, into: Dictionary, bytes := false, until := 0) -> bool:
	# (few at once when it may stop: the kept ones of a part it stops in are read again)
	var at_once := mini(MODELS_AT_ONCE, 8) if until > 0 else MODELS_AT_ONCE
	for from in range(0, keys.size(), at_once):
		if _leaving:
			return false
		var part: Array = keys.slice(from, from + at_once)
		var names: Array = part.map(func(k):
			var p: PackedStringArray = String(k).split(":")
			return "s_%d_%d_%d_%d" % [int(p[0]), int(p[1]), l, tex])
		var kept: Array = Game.glbs_kept(names)
		for j in part.size():
			var glb: PackedByteArray = kept[j]
			if glb.is_empty():
				var p: PackedStringArray = String(part[j]).split(":")
				var app := int(p[0]); var look := int(p[1])
				glb = Game.glb_cached(names[j], func(): return Game.storage.model_glb(app, l, look))
			if not backdrop.is_empty():
				_fx_read_ahead(glb)
			into[part[j]] = glb if bytes else _model_scene(glb, true, String(part[j]))
			if until > 0 and Time.get_ticks_usec() >= until and from + j + 1 < keys.size():
				return false
	return true


# A load's models as the worker hands them over: their nodes are made here, EARLY_MS a frame, while it reads
# the rest (the walk grid, the hero, the actors: some 20 s in which this thread had nothing to do).
# Ours; little enough for the worker's own meshes and pictures, which wait for this thread's next frame.
const EARLY_MS := 12.0
var _early := {}   # {todo: key -> bytes, made: key -> node}
func _early_come(early: Dictionary, glbs: Dictionary) -> void:
	early.todo = glbs


func _early_tick() -> void:
	if _early.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	var todo: Dictionary = _early.todo
	for k in todo.keys():
		if Time.get_ticks_usec() - t0 >= EARLY_MS * 1000.0:
			break
		_early.made[k] = _model_scene(todo[k], false, String(k))
		todo.erase(k)
	Game.part("a load's models", t0)


var _model_up := Transform3D.IDENTITY
var _have_up := false
var _models_snowy := 0
var _models_small := 0
# Without `snow`: the second layers (_layered_snow, which reads the game's files) are left to the caller.
# `key` ("appearance:look"): what its skeleton is called is kept for _anims_ahead.
func _model_scene(glb: PackedByteArray, snow := true, key := "") -> Node3D:
	if glb.is_empty():
		return null
	var tp := Time.get_ticks_usec()
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_buffer(glb, "", state) != OK:
		print("scenes: the model %s cannot be read (%d bytes, its header says %d)" % [key, glb.size(), glb.decode_u32(8) if glb.size() > 12 else 0])
		return null
	Game.prof("scene worker: models parsed", tp)
	tp = Time.get_ticks_usec()
	var scene := WornEffects.sign(doc.generate_scene(state)) as Node3D
	Game.prof("scene worker: models' nodes made", tp)
	if scene == null:
		return null
	tp = Time.get_ticks_usec()
	_keep_shapes(state)
	Game.prof("scene worker: models' shapes kept", tp)
	Game.made_node(scene)
	scene.set_meta("app", int(key.get_slice(":", 0)))      # (plants.gd, _layered_snow)
	if key != "":
		var skels := scene.find_children("*", "Skeleton3D", true, false)
		if not skels.is_empty():
			_rigs_lock.lock()
			_rigs[key] = [scene.get_path_to(skels[0]), ClipAnim.bones_of(skels[0]), ClipAnim.shapes_of(scene)]
			_rigs_lock.unlock()
	tp = Time.get_ticks_usec()
	Game.share_textures(scene)
	Game.prof("scene worker: textures shared", tp)
	tp = Time.get_ticks_usec()
	for c in scene.get_children():
		if c is Node3D:
			if not _have_up:
				_model_up = (c as Node3D).transform
				_have_up = true
			(c as Node3D).transform = Transform3D.IDENTITY
	if snow:
		_models_snowy += _layered_snow(scene, _model_up.basis)
	Game.prof("scene worker: snow layers", tp)
	tp = Time.get_ticks_usec()
	_models_small += _no_small_shadows(scene)
	if _is_still(scene):
		scene.set_meta("still", true)
	Game.prof("scene worker: shadow flags", tp)
	return scene


# Worker: the clips of actors just read as animations, ready for ambient.gd. Made on the main thread as the actors were
# put down (some ten a kind, 3 to 16 ms each) they held the picture for 100 to 400 ms. Those whose model is made
# elsewhere, with a load, are made there as before.
var _rigs := {}                # "appearance:look" -> [the skeleton's path in the model, its bones' names, its meshes by their shapes]
var _rigs_lock := Mutex.new()
func _anims_ahead(amb: Dictionary) -> void:
	var tp := Time.get_ticks_usec()
	for act in amb:
		if _leaving:
			return
		var e: Dictionary = amb[act]
		if e.has("body") or e.has("anims"):
			continue
		_rigs_lock.lock()
		var rig: Array = _rigs.get(_body_key(e), [])
		_rigs_lock.unlock()
		if rig.is_empty():
			continue
		var made := {}
		for k in e:
			if AmbientScript.is_clip(String(k)) and e[k] is Dictionary and not (e[k] as Dictionary).is_empty():
				made[k] = AmbientScript.looped(ClipAnim.build_for(e[k], rig[0], rig[1], rig[2])[0], String(k))
		var deaths := {}      # those with pieces moved by textures, which are many; the others are made as he dies
		for kind in e.get("deaths", {}):
			if (e.deaths[kind].clip as Dictionary).has("passes"):
				deaths[kind] = AmbientScript.looped(ClipAnim.build_for(e.deaths[kind].clip, rig[0], rig[1], rig[2])[0], "death")
		e["anims"] = {"path": rig[0], "bones": (rig[1] as Dictionary).size(), "made": made, "deaths": deaths}
	Game.prof("scene worker: actors': clips as animations", tp)


# Worker: a model worn or held by an actor as a scene to make copies of (ambient.gd _made_of): read from its bytes on
# the main thread each body put down waited for it.
func _packed(glb: PackedByteArray) -> PackedScene:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if glb.is_empty() or doc.append_from_buffer(glb, "", state) != OK:
		return null
	var scene := WornEffects.sign(doc.generate_scene(state))
	if scene == null:
		return null
	Game.share_textures(scene)
	var out := PackedScene.new()
	var ok := out.pack(scene) == OK
	scene.free()
	return out if ok else null


# Worker: a part people are made of (a head, a robe): [its bytes, its scene], one for all the kinds of people that wear
# it, while one of them is held. Each kind read and made its own: most of the time a town's people took.
var _worn_parts := {}      # name -> [WeakRef to the scene, which has its bytes with it]
func _dressed(parts: Array, l: int, tex: int) -> Dictionary:
	var out := {"parts": [], "parts_made": []}
	for part in parts:
		var had: Array = _worn_part("s_%d_0_%d_%d" % [int(part.appearance), l, tex] + NpcDyes.key_of(part), func(): return NpcDyes.model_of(Game.storage, part, l))
		out.parts.append(had[0])
		out.parts_made.append(had[1])
	if Rules.flag("world.cloth", true):
		_cloth_ahead(parts.map(func(q): return int(q.appearance)))
		out["parts_cloth"] = HeroBody.load_cloth(Game.storage, parts)
	return out


# Worker: the clothes of those of `who` (places in the layout; null: all) whose markers say how they look (npc_dyes.gd, W3w): place -> as _dressed.
func _people_dressed(layout: Dictionary, who, l: int, tex: int) -> Dictionary:
	var out := {}
	var people: Dictionary = layout.get("instance_people", {})
	if people.is_empty() or not Rules.flag("world.placed_looks", true):
		return out
	for i in people:
		if who != null and not (int(i) in who) or (layout.get("later_actors", {}) as Dictionary).has(i) and who == null:
			continue
		if _leaving:
			break
		var act := int(layout.instance_actors[i])
		if act <= 0 or not Game.storage.sno_name(int(layout.instances[i])).ends_with("_invisible"):
			continue
		var at: Vector3 = _instance_transform(layout, int(i)).origin
		var parts := NpcDyes.dress(Game.storage, act, 0, people[i], at)
		if not parts.is_empty():
			out[int(i)] = _dressed(parts, l, tex)
	return out


func _worn_part(name: String, make: Callable) -> Array:
	var had: Array = _worn_parts.get(name, [])
	var scene: PackedScene = had[0].get_ref() if not had.is_empty() else null
	if scene == null:
		var glb: PackedByteArray = Game.glb_cached(name, make)
		scene = _packed(glb)
		if scene == null:
			return [glb, null]
		scene.set_meta("glb", glb)
		_worn_parts[name] = [weakref(scene)]
	return [scene.get_meta("glb"), scene]


# The triangles of a model's meshes, kept with each mesh as it is made (its points and their indices): what stands before
# the hero is looked for by them (_triangles_of). Read back from the mesh in play they came from the graphics card, and each
# mesh met first held the frame for 25 to 500 ms. OURS: a mesh under SHAPE_LEAST m hides nobody and keeps none.
const SHAPE_LEAST := 0.5
func _keep_shapes(state: GLTFState) -> void:
	for g: GLTFMesh in state.get_meshes():
		var im := g.mesh
		if im == null:
			continue
		var am := im.get_mesh()
		if am == null or am.has_meta("shape"):
			continue
		var parts := []
		if am.get_aabb().get_longest_axis_size() >= SHAPE_LEAST:
			for i in im.get_surface_count():
				if im.get_surface_primitive_type(i) == Mesh.PRIMITIVE_TRIANGLES:
					var arr: Array = im.get_surface_arrays(i)
					parts.append([arr[Mesh.ARRAY_VERTEX], arr[Mesh.ARRAY_INDEX]])
		am.set_meta("shape", parts)


# A mesh's triangles for the line to the camera; null for one that hides nobody.
func _triangles_of(mesh: Mesh) -> TriangleMesh:
	if not mesh.has_meta("shape"):   # (made elsewhere than _model_scene)
		return mesh.generate_triangle_mesh()
	var faces := PackedVector3Array()
	for part in mesh.get_meta("shape"):
		var v: PackedVector3Array = part[0]
		if part[1] == null:
			faces.append_array(v)
			continue
		var idx: PackedInt32Array = part[1]
		var at := faces.size()
		faces.resize(at + idx.size())
		for k in idx.size():
			faces[at + k] = v[idx[k]]
	if faces.is_empty():
		return null
	var out := TriangleMesh.new()
	return out if out.create_from_faces(faces) else null


# W4: the height field as a grid mesh in scene space: sample (i, j) at position + (i, j) / density,
# height position.z + raw * unit. Drawn from above only (cull_back): seen from below, as by the
# opening cutscene's camera standing under IGC_POP_Temp's ground, its underside showed as a white
# sheet crossed by black lines.
const TERRAIN_SHADER := """
shader_type spatial;
render_mode cull_back;
// W4b: the field's layers as texture arrays (colour with height in alpha, normal X and Y, AO);
// per texel the four heaviest layers: weights in mask, their indices in ids
uniform sampler2D mask : filter_nearest, repeat_disable;
uniform sampler2D ids : filter_nearest, repeat_disable;
uniform sampler2DArray colors : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2DArray normals : filter_linear_mipmap, repeat_enable;
uniform sampler2DArray aos : filter_linear_mipmap, repeat_enable;
uniform int slot[32];        // each layer's place in the arrays (shared by the fields of a load)
uniform vec2 uv_scale[32];   // each layer's repeats per tile_m (its colour's flU/VScale x "scale")
uniform vec2 size_m = vec2(32.0);
uniform float tile_m = 4.0;
uniform float height_blend = 0.25;   // ours: how far a layer's height (colour alpha) wins the blend
const int MOST = 6;                  // ours: layers met by one point (the four texels round it name four each)
void fragment() {
	// The four texels round the point, each with its own order of layers: a layer's weights are added up over them.
	// (The weights alone, filtered by the card, mixed one layer's with another's: every border went in squares.)
	ivec2 most = textureSize(mask, 0) - 1;
	vec2 p = UV * vec2(textureSize(mask, 0)) - 0.5;
	vec2 f = fract(p);
	ivec2 at = ivec2(floor(p));
	int lay[6] = {0, 0, 0, 0, 0, 0};
	float w[6] = {0.0, 0.0, 0.0, 0.0, 0.0, 0.0};
	int met = 0;
	for (int q = 0; q < 4; q++) {
		ivec2 d = ivec2(q & 1, q >> 1);
		float share = (d.x == 1 ? f.x : 1.0 - f.x) * (d.y == 1 ? f.y : 1.0 - f.y);
		ivec2 e = clamp(at + d, ivec2(0), most);
		vec4 tw = texelFetch(mask, e, 0) * share;
		vec4 ti = floor(texelFetch(ids, e, 0) * 255.0 + 0.5);
		for (int k = 0; k < 4; k++) {
			if (tw[k] <= 0.0) {
				continue;
			}
			int l = int(ti[k]);
			int j = 0;
			while (j < met && lay[j] != l) {
				j++;
			}
			if (j < MOST) {
				if (j == met) {
					lay[j] = l;
					met++;
				}
				w[j] += tw[k];
			}
		}
	}
	vec2 t = UV * size_m / tile_m;
	vec2 tx = dFdx(t);
	vec2 ty = dFdy(t);
	vec4 c[6];
	float h[6];
	float top = 0.0;
	float heaviest = max(max(max(w[0], w[1]), max(w[2], w[3])), max(w[4], w[5]));
	for (int k = 0; k < met; k++) {
		// one that could not show through though it stood highest in its own map is not looked up
		h[k] = 0.0;
		if (w[k] + height_blend * min(w[k] * 8.0, 1.0) <= heaviest - height_blend) {
			continue;
		}
		vec2 r = uv_scale[lay[k]];
		c[k] = textureGrad(colors, vec3(t * r, float(slot[lay[k]])), tx * r, ty * r);
		// height blend (ours): the layer standing higher in its own height map shows through
		h[k] = w[k] + c[k].a * height_blend * min(w[k] * 8.0, 1.0);
		top = max(top, h[k]);
	}
	vec3 colour = vec3(0.0);
	vec2 bump = vec2(0.0);
	float shade = 0.0;
	float all = 0.0;
	for (int k = 0; k < met; k++) {
		float b = max(h[k] - (top - height_blend), 0.0);
		if (b <= 0.0) {
			continue;
		}
		vec2 r = uv_scale[lay[k]];
		vec3 uvw = vec3(t * r, float(slot[lay[k]]));
		colour += c[k].rgb * b;
		bump += textureGrad(normals, uvw, tx * r, ty * r).rg * b;
		shade += textureGrad(aos, uvw, tx * r, ty * r).r * b;
		all += b;
	}
	all = max(all, 0.0001);
	ALBEDO = colour / all;
	// normal maps: BC5 X and Y (model_export A9c), Z made here
	vec2 xy = bump / all * 2.0 - 1.0;
	NORMAL_MAP = vec3(xy, sqrt(max(0.0, 1.0 - dot(xy, xy)))) * 0.5 + 0.5;
	AO = shade / all;
	ROUGHNESS = 0.9;
}
"""


func _terrain_material(t: Dictionary, colors: Dictionary) -> Material:
	var layers: PackedInt32Array = t.get("layers", PackedInt32Array())
	if t.get("water", false):
		var own := IgcMat.water_material(Game.storage, int(t.get("material", 0)), colors)
		if own != null and t.get("mask") is Image:      # where this sheet's foams lie (W4c2): the rest it shares with the others
			var its: ShaderMaterial = own.duplicate()
			its.set_shader_parameter("foam_mask", ImageTexture.create_from_image(t.mask))
			its.set_shader_parameter("sheet_m", t.size)
			return its
		if own != null:
			return own
		var w := StandardMaterial3D.new()
		w.albedo_color = Color(0.12, 0.22, 0.28, 0.75)
		w.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		w.roughness = 0.1
		w.cull_mode = BaseMaterial3D.CULL_DISABLED
		return w
	if not t.has("mask") or not t.has("mask_ids") or layers.is_empty():
		var plain := StandardMaterial3D.new()
		plain.albedo_color = Color(0.36, 0.33, 0.25)
		plain.roughness = 0.95
		plain.cull_mode = BaseMaterial3D.CULL_DISABLED
		return plain
	var m := ShaderMaterial.new()
	m.shader = _terrain_shader()
	m.set_shader_parameter("mask", ImageTexture.create_from_image(t.mask))
	m.set_shader_parameter("ids", ImageTexture.create_from_image(t.mask_ids))
	m.set_shader_parameter("size_m", t.size)
	# The layers' pictures as three arrays shared by all the fields of a load: every layer once, and
	# each field's own list of slots into them. Each field made its own arrays before (up to 32
	# layers of 512 x 512 three times, ~100 MB a field: 2 GB over the opening's 19 fields, whose
	# layer lists differ in 18, and the machine ran out of memory).
	m.set_meta("layers", layers)
	_layers_of(m, _layer_set(colors, layers), colors)
	return m


# A ground field's material takes its layers from the set `lset`: the arrays and its slots in them.
func _layers_of(m: ShaderMaterial, lset: Dictionary, colors: Dictionary) -> void:
	var layers: PackedInt32Array = m.get_meta("layers")
	var slots := PackedInt32Array()
	var uvs := PackedVector2Array()
	for k in mini(layers.size(), 32):
		slots.append(int((lset.index as Dictionary).get(layers[k], 0)))
		uvs.append((colors.get("info:%d" % layers[k], {}) as Dictionary).get("uv", Vector2.ONE))
	slots.resize(32)
	uvs.resize(32)
	m.set_shader_parameter("slot", slots)
	m.set_shader_parameter("uv_scale", uvs)
	m.set_shader_parameter("colors", lset.tex[0])
	m.set_shader_parameter("normals", lset.tex[1])
	m.set_shader_parameter("aos", lset.tex[2])


# Main thread, a chunk just placed: the ground fields that stand take their layers from the set made
# last, which holds theirs too. Each chunk that brought a new layer left the set before it held by the
# fields made with it: four sets, some 500 MB, after eight chunks of a walk.
func _layer_sets_join(colors: Dictionary) -> void:
	var lset: Dictionary = colors.get("layer_set", {})
	if lset.is_empty() or world == null:
		return
	var moved := 0
	for f in get_tree().get_nodes_in_group("ground_fields"):
		var m := (f as MeshInstance3D).material_override as ShaderMaterial
		if m == null or not m.has_meta("layers") or not world.is_ancestor_of(f) or m.get_shader_parameter("colors") == lset.tex[0]:
			continue
		_layers_of(m, lset, colors)
		moved += 1
	if moved > 0:
		print("scenes: %d ground fields take their layers from set %d; the set before is let go" % [moved, layer_sets_made])


# The arrays of a load's layers (kept in its `colors` under "layer_set"): slot 0 a plain layer for
# those without a picture, then every layer read, then room for others (rule world.ground_layers_room, ours): a new layer
# is written into a free slot of the arrays that stand. Made anew for each new one, of all the layers read, they took 0.3
# to 1.4 s of a chunk's read. Only when the room is used up are they made again, larger, and the fields that stand are
# moved to them (_layer_sets_join). The shader takes a normal's X and Y
# and the AO's one number: the arrays hold no more (7 bytes a texel in all, not 12).
var layer_sets_made := 0
var decals_placed := 0   # W11
func _layer_set(colors: Dictionary, layers: PackedInt32Array) -> Dictionary:
	if _layer_set_whole(colors, layers):
		return colors["layer_set"]
	var made := {}
	while not _layer_set_step(made, colors, FOREVER):
		pass
	return colors["layer_set"]


const FOREVER := 1 << 62   # a time (Time.get_ticks_usec) no part of a read stops at


# Whether the set made last holds every layer of `layers` that has a picture.
func _layer_set_whole(colors: Dictionary, layers: PackedInt32Array) -> bool:
	var lset: Dictionary = colors.get("layer_set", {})
	if lset.is_empty():
		return false
	for k in mini(layers.size(), 32):
		if colors.get(layers[k]) != null and not (lset.index as Dictionary).has(layers[k]):
			return false
	return true


# The layers read that the set lacks are put into it, or a new set is made of all, until `until`: a layer's three pictures
# or an array at a time; `s` holds what is made so far. True once colors["layer_set"] holds them.
func _layer_set_step(s: Dictionary, colors: Dictionary, until: int) -> bool:
	var lset: Dictionary = colors.get("layer_set", {})
	if s.is_empty():
		var ids := colors.keys().filter(func(id): return id is int and colors[id] != null)
		var taken := {}
		for id in lset.get("index", {}):
			taken[lset.index[id]] = true
		var lack := ids.filter(func(id): return not (lset.get("index", {}) as Dictionary).has(id))
		var free := []
		for k in range(1, int(lset.get("room", 0))):
			if not taken.has(k):
				free.append(k)
		if lack.size() <= free.size():
			s.merge({"ids": lack, "at": 0, "free": free})
		else:
			var plain := [_layer_image(null, Color(0.36, 0.33, 0.25)), _layer_image(null, Color(0.5, 0.5, 1.0), Image.FORMAT_RG8), _layer_image(null, Color.WHITE, Image.FORMAT_R8)]
			s.merge({"ids": ids, "at": 0, "index": {}, "plain": plain, "imgs": plain.map(func(p): return [p]), "tex": []})
	while int(s.at) < (s.ids as Array).size():
		if Time.get_ticks_usec() >= until:
			return false
		var id: int = s.ids[s.at]
		s.at += 1
		var info: Dictionary = colors.get("info:%d" % id, {})
		var three := [_layer_image(colors[id], Color(0.36, 0.33, 0.25)), _layer_image(info.get("normal"), Color(0.5, 0.5, 1.0), Image.FORMAT_RG8),
			_layer_image(info.get("ao"), Color.WHITE, Image.FORMAT_R8)]
		if s.has("free"):
			var k: int = (s.free as Array).pop_front()
			for a in 3:
				(lset.tex[a] as Texture2DArray).update_layer(three[a], k)
			lset.index[id] = k
			continue
		s.index[id] = (s.imgs[0] as Array).size()
		for a in 3:
			s.imgs[a].append(three[a])
	if s.has("free"):
		return true
	var step := maxi(1, Rules.whole("world.ground_layers_room", 32))
	var room := ceili((s.index.size() + 1) / float(step)) * step
	while (s.tex as Array).size() < 3:
		if Time.get_ticks_usec() >= until:
			return false
		var a: int = (s.tex as Array).size()
		while (s.imgs[a] as Array).size() < room:
			s.imgs[a].append(s.plain[a])
		var arr := Texture2DArray.new()
		arr.create_from_images(s.imgs[a])
		(s.imgs[a] as Array).clear()   # the array has its own copy
		s.tex.append(arr)
	colors["layer_set"] = {"index": s.index, "tex": s.tex, "room": room}
	layer_sets_made += 1
	print("scenes: terrain layer set %d: %d layers in 3 arrays of %d x %d, room for %d" % [layer_sets_made, (s.index as Dictionary).size() + 1, LAYER_SIZE, LAYER_SIZE, room])
	return true


func layer_stats() -> Array:
	return [layer_sets_made, 0]


static var _shader: Shader


static func _terrain_shader() -> Shader:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = TERRAIN_SHADER
	return _shader


const LAYER_SIZE := 512   # ours: a texture array needs one size; layers are read at most 512 anyway


# A layer texture at LAYER_SIZE with mipmaps (a texture array needs one size and format), or a
# plain one of `fill` when the layer has none.
static func _layer_image(src: Image, fill: Color, format := Image.FORMAT_RGBA8) -> Image:
	var img: Image
	if src == null:
		img = Image.create(LAYER_SIZE, LAYER_SIZE, false, Image.FORMAT_RGBA8)
		img.fill(fill)
	else:
		img = src.duplicate()
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGBA8)
		img.clear_mipmaps()
		if img.get_width() != LAYER_SIZE or img.get_height() != LAYER_SIZE:
			img.resize(LAYER_SIZE, LAYER_SIZE, Image.INTERPOLATE_BILINEAR)
	img.convert(format)
	img.generate_mipmaps()
	return img


# A layer's picture at the arrays' size, as _layer_image turns it (the same steps, without the mipmaps).
static func _layer_fit(src: Image) -> Image:
	if src == null:
		return null
	var img: Image = src.duplicate()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	img.clear_mipmaps()
	if img.get_width() != LAYER_SIZE or img.get_height() != LAYER_SIZE:
		img.resize(LAYER_SIZE, LAYER_SIZE, Image.INTERPOLATE_BILINEAR)
	return img


static var _layer_cache := {}   # layer material -> _layer_info
static var _layer_lock := Mutex.new()   # the ground's reader and the worker both ask


# The ground layers whose normal and AO pictures are kept, and those not in `keep` let go (a
# cutscene's stage's, once it is over; read again when asked). Not while the worker reads.
static func layers_kept() -> Dictionary:
	var ids := {}
	_layer_lock.lock()
	for id in _layer_cache:
		ids[id] = true
	_layer_lock.unlock()
	return ids


static func forget_layers(keep: Dictionary) -> int:
	var n := 0
	_layer_lock.lock()
	for id in _layer_cache.keys():
		if not keep.has(id):
			_layer_cache.erase(id)
			n += 1
	_layer_lock.unlock()
	return n


# W4b: a terrain layer material's (shader terrain_pbr) normal map (slot 3: BC5 X and Y; Z is made
# in the shader, green not flipped, as model_export A9c), its AO (slot 81) and its repeats: the colour's
# flUScale, flVScale times the material's "scale" value (our reading of them).
static func _layer_info(id: int, st) -> Dictionary:
	_layer_lock.lock()
	var had = _layer_cache.get(id)
	_layer_lock.unlock()
	if had != null:
		return had
	var out := {}
	var r = JSON.parse_string(st.record_json(id))
	if r is Dictionary and r.has("tUberMaterial"):
		var um: Dictionary = r.tUberMaterial
		var sc := 1.0
		for rv in um.get("ptRunTimeMaterialValues", []):
			for k in rv:
				if rv[k] is Array:
					for e in rv[k]:
						var tv: Dictionary = e.get("tValue", {})
						if tv.get("snoMaterialValue") is Dictionary and String(tv.snoMaterialValue.name) == "scale":
							sc = float(tv.value)
		for tx in um.get("ptMatTexList", []):
			var slot := int(tx.eShaderTex)
			if not (tx.tMatTex.get("snoTex") is Dictionary):
				continue
			var an: Array = tx.tMatTex.get("ptTexAnim", [])
			if slot == 1 and not an.is_empty():
				out.uv = Vector2(float(an[0].get("flUScale", 1)), float(an[0].get("flVScale", 1))) * sc
			if slot != 3 and slot != 81:
				continue
			var d: Dictionary = st.texture_image(int(tx.tMatTex.snoTex.sno), 0)
			if d.is_empty():
				continue
			out["normal" if slot == 3 else "ao"] = Image.create_from_data(int(d.width), int(d.height), false, Image.FORMAT_RGBA8, d.rgba)
	_layer_lock.lock()
	_layer_cache[id] = out
	_layer_lock.unlock()
	return out


# W9: a collision mesh, one colour per triangle (from SwStorage.collision), drawn see-through and
# unshaded, lifted 2 cm so it shows over the ground it matches.
func _collision_mesh(cm: Dictionary) -> MeshInstance3D:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = cm.vertices
	arrays[Mesh.ARRAY_COLOR] = cm.colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = false
	mesh.surface_set_material(0, m)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = Vector3(0, 0, 0.02)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


# W9b: a collision height field as a grid, cells with a hole corner left out; ground green-yellow,
# water blue.
func _collision_field(hf: Dictionary) -> MeshInstance3D:
	var size: Vector2i = hf.size
	var h: PackedFloat32Array = hf.heights
	var holes: PackedByteArray = hf.holes
	var c := float(hf.cell)
	var col := Color(0.2, 0.5, 1.0, 0.45) if hf.water else Color(0.75, 0.9, 0.2, 0.35)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(col)
	for j in size.y - 1:
		for i in size.x - 1:
			var a := j * size.x + i
			var idx := [a, a + 1, a + size.x, a + size.x + 1]
			if holes[idx[0]] or holes[idx[1]] or holes[idx[2]] or holes[idx[3]]:
				continue
			var p := [Vector3(i * c, j * c, h[idx[0]]), Vector3((i + 1) * c, j * c, h[idx[1]]),
				Vector3(i * c, (j + 1) * c, h[idx[2]]), Vector3((i + 1) * c, (j + 1) * c, h[idx[3]])]
			for k in [0, 1, 2, 1, 3, 2]:
				st.add_vertex(p[k])
	var mesh := st.commit()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if mesh.get_surface_count() > 0:
		mesh.surface_set_material(0, m)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.transform = Transform3D(Basis(hf.rotation), hf.position + Vector3(0, 0, 0.03))
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


# W6h, W6j: a navigation cell's voxel surfaces, a small square each at its own height (green
# with 2 m of free space above, orange with less), drawn see-through.
func _navigation_cell(nc: Dictionary) -> MeshInstance3D:
	var v: PackedVector3Array = nc.vertices
	var node := MeshInstance3D.new()
	if v.is_empty():
		return node
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_COLOR] = nc.colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, m)
	node.mesh = mesh
	node.position = Vector3(0, 0, 0.05)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


# nav_stand weighs height little: from an entrance on a balcony (11440, -737.5, -4.6, 59.1, the window of Elias' palace) it
# answers with the roof 5 m over it, from which no way leads. OURS: a floor more than 2.5 m above the asked height is taken
# only when round it (6 m) there is none at that height, nor one below.
func _not_above(p: Vector3, f):
	if f == null or f.z - p.z <= 2.5:
		return f
	for fall in [0.0, 5.0, 10.0, 15.0]:
		for r in [0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0]:
			for k in (1 if r == 0.0 else 16):
				var q := p + Vector3(r, 0, 0).rotated(Vector3(0, 0, 1), TAU * k / 16.0) - Vector3(0, 0, fall)
				var g = Game.storage.nav_stand(q, 1)
				if g != null and g.z - p.z <= 1.0 and absf(g.z - q.z) <= 2.5:
					print("play: the floor at %s, not the one above it at %s, for %s" % [g, f, p])
					return g
	return f


# M6: the hero at --play=x,y (else the middle of what was loaded), on the floor there.
func _make_hero(node: Node3D, clips: Dictionary, box: AABB, p_up: Transform3D) -> void:
	var at := play_at
	if at == Vector2.INF:
		var c := p_up.affine_inverse() * box.get_center()
		at = Vector2(c.x, c.y)
	var f = _not_above(Vector3(at.x, at.y, play_z), Game.storage.nav_stand(Vector3(at.x, at.y, play_z), 12))
	if f == null:
		f = Game.storage.nav_floor(Vector3(at.x, at.y, play_z), 12)
	if f == null:
		_trace("play: no floor near %s" % at)
		return
	hero = HeroScript.new()
	world.add_child(hero)
	hero.setup(Game.storage, node, clips, f, camera, p_up)
	Lamps.mark(node, Lamps.HEROES)
	if not _hero_fall.is_empty():
		hero.set_meta("fall", _hero_fall)   # combat.gd _hero_falls: his body goes to physics
	Shakes.hero_at = func() -> Vector3: return hero.global_position if is_instance_valid(hero) and hero.is_inside_tree() else Vector3.INF
	hero.basic_attack = _hero_basic
	hero.skills = _hero_skills
	hero.skill_use = _hero_skill
	if _hero_resource >= 0:
		hero.set_resource(_hero_resource)
	hero.experience = play_experience
	if not world_chunks.is_empty():
		hero.chunks = self
		grid_changed.connect(hero._on_grid_changed)
	_trace("play: hero at %s, speed %.2f m/s" % [f, hero.speed])


# For checks without a person: scripted keys or a scripted click, play, then the picture.
func _play_check() -> void:
	if play_goto != Vector3.INF:
		hero.go_to(play_goto)
	if play_hold != "":
		var d := Vector2.ZERO
		for ch in play_hold:
			d += {"w": Vector2(0, 1), "s": Vector2(0, -1), "a": Vector2(-1, 0), "d": Vector2(1, 0)}.get(ch, Vector2.ZERO)
		hero.held = d
		get_tree().create_timer(play_hold_time).timeout.connect(func(): hero.held = Vector2.ZERO)
	var start: Vector3 = hero.position
	if play_attack > 0.0:
		var presses := Timer.new()
		presses.wait_time = play_attack
		# every other press is the bar's skill, when the hero has one he can use
		var press_n := [0]
		presses.timeout.connect(func():
			press_n[0] += 1
			# the bar's slots in turn, the first that can be used
			if press_n[0] % 2 == 0:
				for sl in hero.skills.size():
					if hero.skill((press_n[0] / 2 + sl) % hero.skills.size()):
						return
			hero.attack())
		add_child(presses)
		presses.start()
	await get_tree().create_timer(play_time).timeout
	_trace("play: after %.1f s the hero is at %s (%.1f m from the start), %s" % [play_time, hero.position,
		hero.position.distance_to(start), "running" if hero.moving else "standing"])
	if ambient != null:
		_trace("ambient: " + ambient.report())
	await RenderingServer.frame_post_draw
	# the game view: the whole window (subtitles, a cutscene's stage over this view)
	(get_viewport() if game_view else viewport).get_texture().get_image().save_png(shot_path)
	print("screenshot: ", shot_path)
	get_tree().quit()


# S8: a model running along the path at walk_speed, its clip looping, turned to face the way.
func _make_walker(node: Node3D, clip: Dictionary, pts: PackedVector3Array) -> void:
	walker = node
	world.add_child(walker)
	walker_pts = pts
	walker_len = PackedFloat32Array([0.0])
	for i in range(1, pts.size()):
		walker_len.append(walker_len[i - 1] + pts[i].distance_to(pts[i - 1]))
	walker_t = 0.0
	var ro: PackedVector3Array = clip.get("root_offset", PackedVector3Array())
	var fy: PackedFloat32Array = clip.get("facing_yaw", PackedFloat32Array())
	if ro.size() > 1 or fy.size() > 1:
		walker_root = {"offset": ro, "yaw": fy, "fps": float(clip.fps), "length": float(clip.length)}
		_trace("walker: root motion over %.2f s: offset %s, yaw %.3f rad" % [clip.length,
			ro[ro.size() - 1] if ro.size() > 0 else Vector3.ZERO, fy[fy.size() - 1] if fy.size() > 0 else 0.0])
	var skel: Skeleton3D = walker.find_children("*", "Skeleton3D", true, false).front() if not walker.find_children("*", "Skeleton3D", true, false).is_empty() else null
	if skel != null and not clip.is_empty():
		var built := ClipAnim.build(clip, walker, skel)
		var anim: Animation = built[0]
		anim.loop_mode = Animation.LOOP_LINEAR
		walker_player = AnimationPlayer.new()
		walker.add_child(walker_player)
		var lib := AnimationLibrary.new()
		lib.add_animation("walk", anim)
		walker_player.add_animation_library("", lib)
		walker_player.play("walk")
		_trace("walker: %d bones driven, clip %.2f s" % [built[1], anim.length])
		_trace("walker: clip velocity %s" % [clip.get("velocity", Vector3.ZERO)])
	_walk(0.0)


func _walk(dt: float) -> void:
	if walker == null or walker_pts.size() < 2:
		return
	walker_t += dt
	if not walker_root.is_empty():
		_root_walk()
		return
	var total: float = walker_len[walker_len.size() - 1]
	var d := fmod(walker_t * walk_speed, total)
	var p := _along(d)
	# M3: face a point a little ahead, so the turn at a corner is spread over it
	var ahead := _along(minf(d + 0.75, total)) - p
	if Vector2(ahead.x, ahead.y).length() < 0.05:
		ahead = p - _along(maxf(d - 0.75, 0.0))
	walker.transform = Transform3D(Basis(Vector3(0, 0, 1), atan2(ahead.y, ahead.x) + WALKER_FACING), p)


# M4: a clip that moves by itself plays from the path's start, facing along the path's first
# step: the clip's offsets (model space, from the start) and facing yaw are added on top.
func _root_walk() -> void:
	var length: float = walker_root.length
	var t := fmod(walker_t, length + 0.5)  # a short pause at the end before it starts again
	var f := clampf(t, 0.0, length) * float(walker_root.fps)
	var i := int(floor(f))
	var w := f - i
	var ro: PackedVector3Array = walker_root.offset
	var fy: PackedFloat32Array = walker_root.yaw
	var off := Vector3.ZERO
	if ro.size() > 0:
		off = ro[mini(i, ro.size() - 1)].lerp(ro[mini(i + 1, ro.size() - 1)], w)
	var yaw := 0.0
	if fy.size() > 0:
		yaw = lerpf(fy[mini(i, fy.size() - 1)], fy[mini(i + 1, fy.size() - 1)], w)
	var dir := walker_pts[1] - walker_pts[0]
	var base := atan2(dir.y, dir.x) + WALKER_FACING
	var start := Transform3D(Basis(Vector3(0, 0, 1), base), walker_pts[0])
	walker.transform = start * Transform3D(Basis(Vector3(0, 0, 1), yaw), off)


func _along(d: float) -> Vector3:
	var i := clampi(walker_len.bsearch(d), 1, walker_pts.size() - 1)
	var seg := maxf(walker_len[i] - walker_len[i - 1], 1e-4)
	return walker_pts[i - 1].lerp(walker_pts[i], clampf((d - walker_len[i - 1]) / seg, 0.0, 1.0))


const WALKER_FACING := 0.0     # the model's forward is +X (S8, checked by eye)


# Vertex animation texture effects (a fire column, a torch flame: a mesh whose material record has
# a VAT lookup) drawn with their animated material, as the cutscenes do (igc_materials.gd
# vat_pass); without it they stood as still, faceted shapes (the class lairs of the character
# select). The material records are read by the worker while it is idle, a stretch at a time (ours: rule
# world.vat_reads_ms); asked again whenever the world shows or a chunk comes. In a world of
# chunks its nodes are gone through a few ms a frame (ours: rule world.vat_look_ms): tens of
# thousands of them at once held a frame for 0.3 s and more, twice for every chunk that came.
# Only nodes that came into the tree since the last look are gone through: the search for all the mesh nodes of the
# world alone (find_children) took some 40 ms of every frame in which anything was put down.
const IgcMat = preload("res://viewer/igc_materials.gd")
var _vat_ids := {}
var _vat_mats := {}
var _vat_todo: Array = []
var _vat_scan := false
var _vat_fresh := []       # mesh nodes that came into the tree since the last look
var _vat_apply := false
var _vat_list := []        # the look under way: the world's mesh nodes, and how far it is
var _vat_at := 0
var _vat_asked := {}       # materials it met whose record is not read yet
var _vat_wait := []        # nodes with such a material, or with one known to be an effect
var _vat_of_mesh := {}     # a mesh's instance id -> its material SNOs

# A menu scene's glowing blend surfaces are read with its models, on the worker, so the scene
# shows with them (waiting for an idle worker left the still shapes up while the menu read its
# other scenes). Ours: only menu scenes (backdrops); the open world's thousands of materials would
# add their records to every load, so the world keeps the idle-time pass below.
var _fx_found := {"ids": {}, "mats": {}}

func _fx_read_ahead(glb: PackedByteArray) -> void:
	for id in IgcMat.glb_materials(glb):
		if (_fx_found.ids as Dictionary).has(id):
			continue
		var k := IgcMat.effect_kind(Game.storage, id)
		if k == 2:
			_fx_found.mats["b%d" % id] = IgcMat.surface_material(Game.storage, id)
		_fx_found.ids[id] = k


# Worker: the effect surfaces of an actor's model, read with the actor: a ghost stood for half a minute as a solid body
# with bright green wings, until the worker was idle. The main thread takes them in _fx_take.
var _fx_actors := {"ids": {}, "mats": {}}
var _fx_lock := Mutex.new()
func _fx_of_actor(app: int) -> void:
	_fx_read(IgcMat.appearance_materials(Game.storage, app))


# Worker: what kind each of these materials is, taken off the list as it is known; `until` (µs): what is left then stays on it.
func _fx_read(ids: Array, until := FOREVER) -> void:
	while not ids.is_empty() and Time.get_ticks_usec() < until:
		var id = ids.pop_back()
		_fx_lock.lock()
		var had: bool = (_fx_actors.ids as Dictionary).has(id)
		_fx_lock.unlock()
		if had:
			continue
		var k := IgcMat.effect_kind(Game.storage, id)
		var mat = IgcMat.surface_material(Game.storage, id) if k == 2 else null
		_fx_lock.lock()
		_fx_actors.ids[id] = k
		if mat != null:
			_fx_actors.mats["b%d" % id] = mat
		_fx_lock.unlock()


# Main thread: what the worker has read of the actors' surfaces so far.
func _fx_take() -> void:
	if _fx_lock.try_lock():
		_vat_ids.merge(_fx_actors.ids)
		_vat_mats.merge(_fx_actors.mats)
		(_fx_actors.mats as Dictionary).clear()
		_fx_lock.unlock()


# On the main thread once the worker is done: what it read, onto the world's surfaces.
func _fx_apply_found() -> void:
	if (_fx_found.ids as Dictionary).is_empty() or world == null:
		return
	_vat_ids.merge(_fx_found.ids, true)
	_vat_mats.merge(_fx_found.mats, true)
	_fx_found = {"ids": {}, "mats": {}}
	var n := IgcMat.vat_pass(null, world, _vat_ids, _vat_mats, true)
	if n > 0:
		print("scenes: %d glowing blend surfaces dressed as the scene shows" % n)


func _vat_step() -> void:
	if world == null or not is_instance_valid(world):
		return
	var until := FOREVER if world_chunks.is_empty() else Time.get_ticks_usec() + int(Rules.num("world.vat_look_ms", 2.0) * 1000.0)
	_fx_take()
	if _vat_scan and _vat_list.is_empty() and not _vat_apply:
		_vat_scan = false
		_vat_list = _vat_fresh
		_vat_fresh = []
		_vat_at = 0
		_vat_asked = {}
		_vat_wait = []
	while _vat_at < _vat_list.size() and Time.get_ticks_usec() < until:
		var n = _vat_list[_vat_at]
		_vat_at += 1
		if not is_instance_valid(n) or (n as Node).has_meta("vat_done"):
			continue
		if _mesh_of(n) == null:
			_vat_fresh.append(n)   # (it may get one yet)
			continue
		if not n.is_inside_tree() or not world.is_ancestor_of(n):
			continue
		var effect := false
		for id in _vat_materials(_mesh_of(n)):
			if not _vat_ids.has(id):
				_vat_asked[id] = true
				effect = true
			elif int(_vat_ids[id]) > 0:
				effect = true
		if effect:
			if n is MeshInstance3D:
				IgcMat.vat_one(null, n, _vat_ids, _vat_mats, true)   # (what is read already is put on at once)
			_vat_wait.append(n)
	if not _vat_list.is_empty() and _vat_at >= _vat_list.size():
		_vat_list = []
		_vat_at = 0
		_vat_todo = _vat_asked.keys()
		_vat_apply = not _vat_wait.is_empty()   # else the worker is not asked for (Game.busy)
	if not _vat_apply or Game.busy or Game.storage == null:
		return
	_vat_todo = _vat_todo.filter(func(id): return not _vat_ids.has(id))
	if not _vat_todo.is_empty():
		# on the worker: four records a frame on the main thread took 50 to 80 ms of each frame for seconds on end
		var here := world
		var ids := _vat_todo
		_vat_todo = []
		Game.run(func():
			_fx_read(ids, Time.get_ticks_usec() + int(Rules.num("world.vat_reads_ms", 60.0) * 1000.0))
			return ids, func(left):
			if is_instance_valid(here) and world == here:
				_vat_todo.append_array(left))
		return
	var dressed := 0
	while not _vat_wait.is_empty():
		var n = _vat_wait.pop_back()
		if is_instance_valid(n) and _vat_materials(_mesh_of(n)).any(func(id): return int(_vat_ids.get(id, 0)) > 0):
			var k := IgcMat.vat_one(Game.storage, n, _vat_ids, _vat_mats) if n is MeshInstance3D else IgcMat.vat_many(Game.storage, n, _vat_ids, _vat_mats)
			if k > 0:
				(n as Node).set_meta("vat_done", true)
				_shadows().moves(n)
				dressed += k
		if Time.get_ticks_usec() >= until:
			break
	if dressed > 0:
		print("scenes: %d effect surfaces animated (vertex animation textures, glowing blend surfaces)" % dressed)
	_vat_apply = not _vat_wait.is_empty()


# The mesh of a node, or of a group drawn together; null while it has none.
static func _mesh_of(n) -> Mesh:
	if n is MultiMeshInstance3D:
		return (n as MultiMeshInstance3D).multimesh.mesh if (n as MultiMeshInstance3D).multimesh != null else null
	return (n as MeshInstance3D).mesh


# The material SNOs a mesh's surfaces name.
func _vat_materials(mesh: Mesh) -> Array:
	var key := mesh.get_instance_id()
	if not _vat_of_mesh.has(key):
		var out := []
		for i in mesh.get_surface_count():
			var sm := mesh.surface_get_material(i)
			if sm != null and sm.resource_name.begins_with("material_"):
				var id := int(sm.resource_name.trim_prefix("material_"))
				if id > 0 and not out.has(id):
					out.append(id)
		_vat_of_mesh[key] = out
	return _vat_of_mesh[key]


func _process(delta: float) -> void:
	var tf := Time.get_ticks_usec()
	_early_tick()
	_asked_tick()
	_spawn_tick(delta)
	tf = Game.part("those who come", tf)
	_vat_step()
	laid.step(Game.storage, _vat_ids)
	tf = Game.part("effect surfaces looked for", tf)
	plants.wind(delta)
	tf = Game.part("plants in the wind", tf)
	plants.step(self, delta)
	tf = Game.part("plants pushed aside", tf)
	if hero is Node3D and is_instance_valid(hero) and hero.is_inside_tree():
		RenderingServer.global_shader_parameter_set("hero_at", (hero as Node3D).global_position)      # (vfx_blend_unlit.gdshader)
	Game.part("effect surfaces looked for", tf)
	tf = Time.get_ticks_usec()
	var eye: Camera3D = camera as Camera3D if camera is Camera3D else viewport.get_camera_3d()      # (a backdrop's own: without it its lamps were never lit)
	if eye != null:
		lamps.tick(delta, eye.global_position)
	Game.part("lights that change", tf)
	if _weather_vfx != null and is_instance_valid(_weather_vfx) and world != null:
		# each effect is born flDistanceFromCamera before the camera
		var cam: Camera3D = camera as Camera3D if camera is Camera3D else get_viewport().get_camera_3d()
		if cam != null:
			for e in _weather_vfx.get_children():
				(e as Node3D).global_position = cam.global_position - cam.global_basis.z * float(e.get_meta("before_camera", 0.0)) \
						+ world.global_basis * (e.get_meta("born_before", Vector3.ZERO) as Vector3)
	tf = Time.get_ticks_usec()
	_walk(delta)
	if combat != null and hero != null and is_instance_valid(ambient):
		combat.tick(delta)
		if devices != null:
			devices.barriers.tick(self, delta, func(c): return Game.storage.condition_holds(c))
			own_shows = own_shows.filter(func(b): return is_instance_valid(b[1]))
			combat.also_seen = devices.barriers.bodies() + own_shows
	if combat != null and is_instance_valid(ambient):
		rain.tick(self, delta)
		step_looks.tick(Game, delta)
		combat.steps_seen = step_looks.bodies() + worn.bodies(world, hero, delta)
	tf = Game.part("the walk and the fight", tf)
	if hero != null and world != null:
		_cut_tick(delta)
		tf = Game.part("what hides the hero", tf)
		_reads_tick(delta)


# ---- the ground of a chunk before all the rest, by a reader of its own ----
# A chunk's ground (its layout, its fields, their layers) is half a second of some three it takes to read, and it was shown
# only with the rest, after waiting between jobs of others on the one worker: for up to 25 s the hero ran over nothing. So
# the ground of every chunk within CHUNK_NEAR is read on a thread of the pool by a second reader over the same open archives
# (SwStorage.beside: no second index in the memory) and stands at once; the rest of the chunk takes it over when it comes
# (_chunk_place). Water, and a floor under a condition, are placed with the rest. Ours.
var GROUND_READER: bool:
	get: return Rules.flag("load.ground_reader", true) and Game.storage != null and Game.storage.has_method("beside")
var _ground_store = null       # the second reader
var _ground_of = null          # whose it is
var _ground_task := -1
var _ground_job := {}          # {index, chunk, layout, nodes, colors, ms, t0}
var _grounds := {}             # chunk -> {layout, nodes: [a field's mesh or null], holder}: those whose rest has not come
# The objects of a chunk are named in the layout its ground is read from: they wait in their cells from then on (_stream), under
# the node the ground stands under, and come as the hero nears them. They came only once the chunk's rest was read, which
# waits for the worker (its pictures of decals, sounds, devices): for a third of a run some of those within 15 m. Ours.
var OBJECTS_EARLY: bool:
	get: return Rules.flag("load.objects_with_ground", true)
var _rest := {}                # what the worker writes of the pictures while the ground's reader has the layers


func _ground_tick() -> void:
	if _ground_task >= 0:
		if not Pool.ended(_ground_task):
			return
		Pool.take(_ground_task)
		_ground_task = -1
		var tk := Time.get_ticks_usec()
		_ground_take()
		Game.part("the ground: what was read put down", tk)
	if world == null or hero == null or world_chunks.is_empty() or chunks_hold or not GROUND_READER:
		return
	var p := Vector2(hero.position.x, hero.position.y)
	for i in _grounds.keys():
		if _chunk_dist(world_chunks[i], p) > CHUNK_FAR and not (_chunk_reading and int(_chunk_job.get("index", -1)) == i):
			var tg := Time.get_ticks_usec()
			_ground_free(i)
			Game.part("the ground: one left behind", tg)
		elif not _grounds[i].handed and OBJECTS_EARLY and backdrop.is_empty() and _chunk_wanted(i, p):
			var th := Time.get_ticks_usec()
			_ground_objects(_grounds[i])
			Game.part("the ground: its objects handed over", th)
	var best := -1
	var best_t := INF
	for i in _chunks_near(p):
		if _chunks.has(i) or _grounds.has(i) or _chunk_bad.has(i):
			continue
		var d := _chunk_dist(world_chunks[i], p)
		if d > CHUNK_NEAR or (_chunk_reading and int(_chunk_job.get("index", -1)) == i):
			continue
		var t := _arrival(world_chunks[i], p)
		if t < best_t:
			best = i
			best_t = t
	if best < 0:
		return
	if _ground_of != Game.storage:
		_ground_of = Game.storage
		_ground_store = _ground_of.beside()
	if _ground_store == null:
		return
	_terrain_shader()      # (made once, here)
	var colors := _colors.duplicate()
	if colors.has("layer_set"):
		colors.layer_set = (colors.layer_set as Dictionary).merged({"index": (colors.layer_set.index as Dictionary).duplicate()}, true)
	var holder := Node3D.new()
	holder.transform = Transform3D(Basis(world_chunks[best].rotation), world_chunks[best].position)
	_ground_job = {"index": best, "chunk": world_chunks[best], "of": world_chunks, "world": world, "layout": {}, "nodes": [], "colors": colors, "error": "", "t0": Time.get_ticks_msec(), "ms": 0, "holder": holder, "cells": {}}
	_ground_task = Pool.add(_ground_read.bind(_ground_job, int(world_chunks[best].scene), tex_max if tex_max >= 0 else Game.scene_texture_size()), "ground")


# The pool's thread.
func _ground_read(job: Dictionary, scene: int, tex: int) -> void:
	var t0 := Time.get_ticks_usec()
	var st = _ground_store
	st.set_texture_max_size(tex)
	var layout: Dictionary = st.scene_layout(scene)
	Game.prof("ground's reader: layout", t0)
	if layout.is_empty():
		job.error = str(st.get_error())
	var tp := Time.get_ticks_usec()
	for t in layout.get("terrains", []):
		for m in t.layers:
			if _leaving:
				break
			_read_layer(int(m), job.colors, tex, st)
	Game.prof("ground's reader: layers' pictures", tp)
	tp = Time.get_ticks_usec()
	for t in layout.get("terrains", []):
		job.nodes.append(null if _leaving or t.get("water", false) else _terrain_mesh(t, job.colors))
	Game.prof("ground's reader: fields", tp)
	st.set_texture_max_size(0)
	if not layout.is_empty():
		tp = Time.get_ticks_usec()
		job.cells = _objects_by_cell(layout, job.holder)
		Game.prof("ground's reader: objects by cell", tp)
	job.layout = layout
	job.ms = (Time.get_ticks_usec() - t0) / 1000


# A layout's objects but its actors, by the cells they wait in (_stream_wait), and the models it names (its "keys").
func _objects_by_cell(layout: Dictionary, holder: Node3D) -> Dictionary:
	var out := {}
	var named := {}
	var apps: PackedInt32Array = layout.instances
	var looks: PackedInt32Array = layout.looks
	var acts: PackedInt32Array = layout.get("instance_actors", PackedInt32Array())
	var xf: PackedFloat32Array = layout.transforms
	var tr := holder.transform
	for i in apps.size():
		var key := "%d:%d" % [apps[i], looks[i]]
		named[key] = true
		if i < acts.size() and acts[i] > 0:
			continue
		var at := tr * Vector3(xf[i * 10], xf[i * 10 + 1], xf[i * 10 + 2])
		var cell := Vector2i(floori(at.x / STREAM_CELL), floori(at.y / STREAM_CELL))
		if not out.has(cell):
			out[cell] = []
		out[cell].append({"key": key, "layout": layout, "holder": holder, "i": i})
	layout["keys"] = named
	return out


func _ground_objects(g: Dictionary) -> void:
	g.handed = true
	for cell in g.cells:
		_stream_cells[cell] = (_stream_cells.get(cell, []) as Array) + g.cells[cell]
		_stream_count += (g.cells[cell] as Array).size()
	g.cells = {}
	_conditions_ahead(g.layout)


func _ground_take() -> void:
	var job := _ground_job
	_ground_job = {}
	if world == null or job.world != world or not is_same(job.of, world_chunks):
		_ground_drop(job.nodes)
		job.holder.free()
		return
	for k in job.colors:
		if not _colors.has(k):
			_colors[k] = job.colors[k]
	if job.colors.has("layer_set"):
		_colors["layer_set"] = job.colors.layer_set
	var i: int = job.index
	if (job.layout as Dictionary).is_empty():
		_ground_drop(job.nodes)
		job.holder.free()
		_chunk_bad[i] = true
		print("scenes: chunk %d cannot be read: %s" % [int(job.chunk.scene), job.error])
		return
	job.layout["chunk"] = job.chunk
	var holder: Node3D = job.holder
	world.add_child(holder)
	var stand := 0
	for k in (job.nodes as Array).size():
		var n = job.nodes[k]
		if n != null and int(job.layout.terrains[k].get("condition", -1)) <= 0:
			holder.add_child(n)
			stand += 1
	_grounds[i] = {"layout": job.layout, "nodes": job.nodes, "holder": holder, "stands": stand > 0, "cells": job.cells, "handed": false}
	_layer_sets_join(_colors)
	print("scenes: the ground of chunk %s stands: %d fields, read beside the worker in %d ms, %d ms after it was begun, %.0f m from the hero" % [
		String(job.layout.get("name", "")), stand, job.ms, Time.get_ticks_msec() - int(job.t0), _chunk_dist(job.chunk, Vector2(hero.position.x, hero.position.y))])


# Whether something of a chunk's ground is to be seen, though the rest of it has not come.
func _ground_stands(i: int) -> bool:
	return _grounds.has(i) and _grounds[i].stands


func _ground_drop(nodes: Array) -> void:
	for n in nodes:
		if n != null and is_instance_valid(n):
			n.free()


func _ground_free(i: int, ends := false) -> void:      # `ends`: with the world
	var g: Dictionary = _grounds[i]
	_grounds.erase(i)
	_ground_drop(g.nodes)
	if is_instance_valid(g.holder):
		if g.handed:
			_objects_let_go(g.holder)
		if ends or not g.handed:
			_dying.erase(g.holder)
			g.holder.queue_free()
	_chunks_let_go = true


# The world goes, or the view: the reader is waited for.
func _ground_end() -> void:
	if _ground_task >= 0:
		Pool.take(_ground_task)
		_ground_task = -1
	_ground_drop(_ground_job.get("nodes", []))
	if is_instance_valid(_ground_job.get("holder")):
		_ground_job.holder.free()
	_ground_job = {}
	for i in _grounds.keys():
		_ground_free(i, true)


# The pictures the worker reads and writes in play: the decals' and the water's; the layers are the ground's reader's.
func _rest_colors() -> Dictionary:
	if not GROUND_READER:
		return _colors
	for k in ["decals", "decals_made"]:
		if not _colors.has(k):
			_colors[k] = {}
	if not is_same(_rest.get("decals"), _colors.decals):
		_rest = {"decals": _colors.decals, "decals_made": _colors.decals_made}
	return _rest


# What is read in play, each frame, in the order in which they ask for the worker.
func _reads_tick(delta: float) -> void:
	var tf := Time.get_ticks_usec()
	_ground_tick()
	tf = Game.part("the ground", tf)
	var actors_first := _cells_last and _ground_shares()   # (the cells had it last)
	if actors_first:
		_late_tick(delta)
		tf = Game.part("the actors to come", tf)
	_stream(delta)
	_stream_tick()
	tf = Game.part("objects placed", tf)
	Game.keep_for_ground(_ground_near and _ground_shares() and not chunks_hold)
	Game.ground_asks = true
	_chunk_stream(delta)
	Game.ground_asks = false
	tf = Game.part("the chunks to come and to go", tf)
	if not actors_first:
		_late_tick(delta)
		tf = Game.part("the actors to come", tf)
	_layer_tick(delta)
	tf = Game.part("the actors left behind", tf)
	Game.ground_asks = true
	_chunk_tick()
	_grid_tick()   # after the others: they ask for the worker first
	Game.ground_asks = false
	_store_tick()
	Game.part("chunks", tf)


# In play the world's meshes between the camera and the hero are hidden (a rock in front, a cave's
# mouth, a roof), as the game fades what hides its hero; shown again once they no longer do.
# Ours: which of the game's rules fades them (eFadeMethod, a mesh flag) is not read yet; this hides
# a mesh whose triangles cross the line from the camera to the hero's feet, waist or head.
# ours: heights over the hero's feet the lines start from (m)
var OCCLUDE_RISE: Array:
	get: return [Rules.num("world.occlude_rise_low", 0.3), Rules.num("world.occlude_rise_mid", 1.0), Rules.num("world.occlude_rise_high", 1.8)]
const Decals = preload("res://viewer/decals.gd")
const Lamps = preload("res://viewer/lamps.gd")
const HeroForm = preload("res://viewer/hero_form.gd")
var lamps := Lamps.new()      # the lights placed in the world (W7)
const LaidValues = preload("res://viewer/laid_values.gd")
var laid := LaidValues.new()  # what the markers lay over the materials (W3x)
const Plants = preload("res://viewer/plants.gd")
var plants := Plants.new()    # those that bend, and the wind in all of them (W7j, W7k)
const PLANT_KEPT := "plant1_%d"      # raise the number when Plants.kept gives something else
const Stats = preload("res://viewer/stats.gd")
const GroundMark = preload("res://viewer/ground_mark.gd")
const Rules = preload("res://viewer/rules.gd")
const NpcDyes = preload("res://viewer/npc_dyes.gd")
const Records = preload("res://viewer/records.gd")
const Controls = preload("res://viewer/controls.gd")
const Reading = preload("res://viewer/reading.gd")   # whether the records may be read here and now
const Combat = preload("res://viewer/combat.gd")
const Ragdoll = preload("res://viewer/ragdoll.gd")
const AnimTree = preload("res://viewer/anim_tree.gd")      # how long its clips take to go over into one another
const Bodies = preload("res://viewer/bodies.gd")
const ActorFields = preload("res://viewer/actor_fields.gd")
const Hanging = preload("res://viewer/hanging.gd")      # lanterns, chimes, banners: what hangs and sways
var _hanging: Node = null
var bodies: Node = null     # the things that only stand in the way (bodies.gd), looked through by the hero alone
var _hero_fall := {}   # the hero's {ragdoll, physics, fx} when his death hands him to physics
var _rag_read := {}   # appearance -> ragdoll.gd read(): the worker's, kept for the session
var combat: Combat = null   # the scene's fights (made with the ambient actors, play only)
var _hero_app := -1         # the play actor's appearance (the bar's clips are read with it)

# -- the bar in play ---------------------------------------------------------------------------
# The load fills the bar once with the class's set (above: the kit's default loadout, then its
# skills by level). In play the bar is what the hero's skills say (skills.gd bar()):
# set_bar() reads the powers' uses and clips on the worker and gives them to
# the hero (hero.gd set_skills); the HUD draws the pictures anew when hero.skills changes.

## The powers on the bar by slot, 0 for an empty one.
func bar_powers() -> Array:
	var out: Array = []
	if hero != null:
		for u in hero.skills:
			out.append(int(u.get("power", 0)) if u is Dictionary else 0)
	return out


## Sets the bar to `powers` by slot (0: an empty slot). A power the scene cannot play (no clip
## in the sets held) or count (no share of the weapon's damage) keeps its slot and picture; its
## use does nothing and says so (hero.gd skill_block "unusable").
var _bar_wanted = null   # the powers asked for, until the worker takes them
func set_bar(powers: Array) -> void:
	if hero == null:
		return
	var now := bar_powers()
	while now.size() < powers.size():
		now.append(0)
	if now == powers and _bar_wanted == null:
		return
	_bar_wanted = powers.duplicate()
	if not Game.busy_changed.is_connected(_bar_try):
		Game.busy_changed.connect(_bar_try)
	_bar_try(Game.busy)


func _bar_try(is_busy: bool) -> void:
	if is_busy or _bar_wanted == null or hero == null:
		return
	var powers: Array = _bar_wanted
	if Game.run(func(): return _bar_read(powers), func(got): _bar_apply(powers, got)):
		_bar_wanted = null


## What he holds now, by weapon class (main hand, off hand): his gait, his stand, his blow, his evade and the bar's skills are
## those of the anim sets made for it. Without this he ran with the bare hands' clips whatever he held.
var _hero_hands := [0]
var _hands_wanted = null
func take_in_hand(classes: Array) -> void:
	var want := Combat.hand_classes(int(classes[0]) if classes.size() > 0 else 0, int(classes[1]) if classes.size() > 1 else 0)
	if hero == null or not Rules.flag("look.clips_by_weapon", true) or (want == _hero_hands and _hands_wanted == null):
		return
	_hands_wanted = want
	if not Game.busy_changed.is_connected(_hands_try):
		Game.busy_changed.connect(_hands_try)
	_hands_try(Game.busy)


func _hands_try(is_busy: bool) -> void:
	if is_busy or _hands_wanted == null or hero == null:
		return
	var want: Array = _hands_wanted
	var powers := bar_powers()
	if Game.run(func(): return _hands_read(want, powers), func(got): _hands_apply(want, powers, got)):
		_hands_wanted = null


# On the worker.
func _hands_read(want: Array, powers: Array) -> Dictionary:
	var fight := Combat.new(Game.storage)
	var clips := {}
	var basic: Dictionary = fight.hero_attack(play_actor, want)
	var woman := bool(basic.get("female", false))
	var by_key := {"AnimKey_Neutral": "idle", "AnimKey_Run": "run", Combat.KEY_STUNNED: "stunned"}
	var of: Dictionary = fight.held_clips(play_actor, by_key.keys(), want, woman)
	for key in of:
		clips[by_key[key]] = Game.storage.animation_clip(int(of[key]), _hero_app)
	if int(basic.get("anim", -1)) > 0:
		clips["attack"] = Game.storage.animation_clip(int(basic.anim), _hero_app)
	var evade: Dictionary = fight.hero_evade(play_actor, _hero_app, want)
	if not evade.is_empty():
		clips["evade"] = evade
	_hero_hands = want      # (before the bar: _bar_read asks for it)
	return {"clips": clips, "basic": basic, "bar": _bar_read(powers), "names": of}


func _hands_apply(want: Array, powers: Array, got) -> void:
	if hero == null or not (got is Dictionary):
		return
	hero.set_clips(got.clips)
	if not (got.basic as Dictionary).is_empty():
		_hero_basic = got.basic
		hero.basic_attack = got.basic
	if bar_powers() == powers:
		_bar_apply(powers, got.bar)
	print("play: in his hands the classes %s: clips %s, speed %.2f" % [want, got.names, hero.speed])


# On the worker: the uses and clips of the powers, by slot.
func _bar_read(powers: Array) -> Dictionary:
	var fight := Combat.new(Game.storage)
	var req := {}
	for sk in (fight.stats.skills(play_actor) as Dictionary).get("skills", []):
		req[int(sk.power)] = int(sk.level)
	var uses: Array = []
	var clips := {}
	for slot in powers.size():
		var pw := int(powers[slot])
		if pw <= 0:
			uses.append({})
			continue
		var use: Dictionary = fight.hero_skill(play_actor, pw, 0, _hero_hands)
		var why: String = Combat.unusable(use)
		if use.is_empty():
			use = {"power": pw, "name": String(Game.storage.sno_info(pw).get("name", str(pw)))}
		if why != "":
			use["unusable"] = why
		elif int(use.get("anim", -1)) > 0:
			clips["skill" if slot == 0 else "skill%d" % slot] = Game.storage.animation_clip(int(use.anim), _hero_app)
		use["power"] = pw
		use["level"] = int(req.get(pw, 0))
		uses.append(use)
	return {"uses": uses, "clips": clips}


func _bar_apply(powers: Array, got) -> void:
	if hero == null or not (got is Dictionary):
		return
	hero.set_skills(got.uses, got.clips)
	_hero_skills = got.uses
	for slot in (got.uses as Array).size():
		var u: Dictionary = got.uses[slot]
		if not u.is_empty():
			print("play: bar slot %d now %s%s" % [slot, u.get("name", "?"), (" (unusable: %s)" % u.unusable) if u.has("unusable") else ""])
	print("play: the bar is %s" % [powers])
	if _bar_wanted != null:
		_bar_try(Game.busy)
var _hero_basic := {}   # the play actor's basic attack (stats.gd), given to the hero
func _combat_meets(is_busy: bool) -> void:
	if not is_busy and combat != null:
		combat.meet_waiting()


var _hero_skills: Array = []   # the bar's skills (hero.gd skills)
var _hero_resource := -1       # the class's resource (PlayerClassDefinition.tPrimaryResource.eType)
var _hero_skill := {}   # the first skill of its kit's default loadout (stats.gd skills)
var roof_debug := OS.get_cmdline_user_args().has("--roof-debug")
# ours, as igc_player.gd CUT_HEIGHT
var ROOF_CUT_HEIGHT: float:
	get: return Rules.num("cutscene.roof_cut_height", 2.2)
# ours
var ROOF_MID_HEIGHT: float:
	get: return Rules.num("world.roof_mid_height", 2.6)
# ours: a roof's overhang past the room (m)
var ROOF_MARGIN: float:
	get: return Rules.num("world.roof_margin", 3.0)
var _roof_cells := {}      # 8 m cell -> the entries of _roof_cell
var _roof_hidden := {}      # what is hidden now: key -> its entry
var _tri_meshes := {}      # Mesh -> TriangleMesh


# W10: the game's own roofs. Props of one fade group (tPrefabData.nFadeGroup, eFadeMethod 4, kept
# in fade_nodes) go out together: a building's roof and walls. A group goes
#  - while the hero stands in a fade volume that names it (a marker with MarkerFadeVolumeData, a
#    box whose half sizes are its scale), and
#  - while one of its props hides the hero from the camera (_cut_tick's test). Ours: in the
#    prologue's inn (group 10) no volume names the group; a cutscene's TriggerEventFadeGroup does.
# They come back when neither holds. At once, not faded (ours).
# Ours: group numbers repeat from scene to scene, so only the group's props within FADE_NEAR m of
# the hero go; the hero's point tested against a volume is FADE_RISE over his feet.
# HYPOTHESIS: method 3 is that of what fades for the camera, 4 that of a building with a volume: of 3427 grouped things of
# method 3 in 16 scenes most are walls, pillars and roots at the near side of the temples of Kurast. One of those goes before it
# covers the hero himself (one without a group goes alone: the pillars of the broken walls of Kurast, 1.5 m before the camera): when it stands before a point of a ring round him (OURS: world.occlude_ring m, 0: never).
const FADE_BEFORE_HIM := 3
# Group 0 is a group too ("none" is 0x7fff in the baked things): the throne room of Kurast (prefab 1669967) has a volume that names it
# (9814, eBehavior 2) and 271 parts of method 4 with it, the vault over the room. The core gives 0 for both, so what is of method 4
# without another group is kept under ZERO_GROUP, and only a volume that names none calls for it, only for what stands within
# world.fade_zero_margin m of itself (OURS: 4; the room's parts end 3.1 m past the volume, the next things with 0 begin 20 m past it).
const FADE_BUILDING := 4
const FADE_OUT_INSIDE := 2      # eBehavior of 225 of the 285 volumes in 98 scenes
const ZERO_GROUP := 0x10000
const RING_POINTS := 8
const FADE_NEAR := 48.0
const FADE_RISE := 0.5
var fade_volumes := []
var _inside_volumes := []   # the fade volumes the hero stands in (from the last tick)
var _fade_out := {}   # group -> the nodes hidden for it by their ids
var _fade_seen := {}  # group -> [where he was, how many props it had] when it was last gone through
const FADE_HOLD := 1500   # ours
var _fade_held := {}  # group -> when one of its props stood before the hero last
const FADE_MOVED := 1.0   # ours, m: what comes within FADE_NEAR is looked for again after so much
func _fade_by_volumes() -> void:
	var p: Vector3 = hero.position
	var want := {}
	var inside := []
	for v in fade_volumes:
		var l: Vector3 = (v.inv as Transform3D) * (p + Vector3(0, 0, FADE_RISE))
		var h: Vector3 = v.half
		# HYPOTHESIS: eFadeVolumeShape 1 is a ball (its three sizes are one number)
		var within: bool = l.length() <= h.x if int(v.get("shape", 0)) == 1 else absf(l.x) <= h.x and absf(l.y) <= h.y and absf(l.z) <= h.z
		if within:
			if int(v.group) != 0:
				want[int(v.group)] = "volume %d" % int(v.id)
			elif int(v.get("behavior", 0)) == FADE_OUT_INSIDE:
				want[ZERO_GROUP] = "volume %d" % int(v.id)
			inside.append(v)
	_inside_volumes = inside
	for k in _roof_hidden:
		var n = _roof_hidden[k].node
		if is_instance_valid(n) and (n as Node).has_meta("fade_group"):
			want[int((n as Node).get_meta("fade_group"))] = "a prop before the hero"
		elif is_instance_valid(n) and Rules.whole("world.hide_mode", 1) < 2 and _fade_group_of(n) != 0:
			want[_fade_group_of(n)] = "a prop before the hero"
	# (one that stood before him stays out FADE_HOLD ms longer: at its edge it went and came with every step)
	var now := Time.get_ticks_msec()
	for g in want:
		if want[g] == "a prop before the hero":
			_fade_held[g] = now
	for g in _fade_out:
		if not want.has(g) and now - int(_fade_held.get(g, -FADE_HOLD)) < FADE_HOLD:
			want[g] = "held"
	for g in want:
		# every tick: props that streamed in since, and those the line-of-sight cut showed again
		# (out: a look-up by the props, not a list searched for each of them: the 2663 of a volume in Caldeum took 250 ms a look)
		var out: Dictionary = _fade_out.get(g, {})
		var fresh := not _fade_out.has(g)
		var last: Array = _fade_seen.get(g, [Vector3.INF, -1])
		var many: int = (fade_nodes.get(g, []) as Array).size()
		if not fresh and int(last[1]) == many and (last[0] as Vector3).distance_to(p) < FADE_MOVED:
			continue
		_fade_seen[g] = [p, many]
		for n in fade_nodes.get(g, []):
			if is_instance_valid(n) and ((n as Node3D).get_meta("fade_at", p) as Vector3).distance_to(p) <= FADE_NEAR and (g != ZERO_GROUP or _by_zero_volume(n)):
				(n as Node3D).visible = false
				out[(n as Node).get_instance_id()] = n
		_fade_out[g] = out
		if fresh:
			print("scenes: fade group %d out (%s): %d props" % [g, want[g], out.size()])
	for g in _fade_out.keys():
		if want.has(g):
			continue
		for n in (_fade_out[g] as Dictionary).values():
			if is_instance_valid(n) and not _roof_hidden.has(Vector2i((n as Node).get_instance_id() % 2147483647, -1)):
				(n as Node3D).visible = true
		print("scenes: fade group %d back: %d props" % [g, (_fade_out[g] as Dictionary).size()])
		_fade_out.erase(g)
		_fade_seen = {}      # (one of them may be of another group's too)


# Whether a thing of group 0 stands by a volume he is in that calls for that group.
func _by_zero_volume(n: Node3D) -> bool:
	var at: Vector3 = n.get_meta("fade_at", Vector3.INF)
	for v in _inside_volumes:
		if int(v.group) == 0 and int(v.get("behavior", 0)) == FADE_OUT_INSIDE \
				and at.distance_to(v.at) <= maxf(v.half.x, maxf(v.half.y, v.half.z)) + Rules.num("world.fade_zero_margin", 4.0):
			return true
	return false


# Every frame: looked at anew at most every CUT_TICK, when the hero or the camera went CUT_MOVED or the
# meshes round him are others, and else every CUT_AGAIN seconds (a door between them opens); CUT_MS a
# frame. In one piece five times a second it held the frame for 50 to 75 ms each time. Ours, all four.
const CUT_TICK := 0.2
const CUT_MOVED := 0.05
const CUT_AGAIN := 1.0
var CUT_MS: float:
	get: return Rules.num("world.cut_ms", 2.0)
var _cut := {}              # the look under way: {p, cam, inv, lists, at, seen, over}
var _cut_changed := true    # objects were placed or volumes came since the last look began
var _cut_since := 0.0
var _cut_p := Vector3.INF
var _cut_cam := Vector3.INF
func _cut_tick(delta: float) -> void:
	_cut_since += delta
	if _cut.is_empty():
		if _cut_since < CUT_TICK:
			return
		var cam: Vector3 = camera.global_position
		if not _cut_changed and _cut_since < CUT_AGAIN and _cut_p.distance_to(hero.position) < CUT_MOVED and _cut_cam.distance_to(cam) < CUT_MOVED:
			return
		_cut_changed = false
		_cut_since = 0.0
		_cut_p = hero.position
		_cut_cam = cam
		_cut_begin()
	if _cut_step(Time.get_ticks_usec() + int(CUT_MS * 1000.0)):
		_cut_done()
		_fade_by_volumes()


func _cut_begin() -> void:
	var inv := world.global_transform.affine_inverse()
	if _roof_cells.is_empty():
		for n in world.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			if mi.mesh == null or hero.is_ancestor_of(mi) or mi.has_meta("terrain"):
				continue
			_roof_cell(mi, mi.mesh, inv * mi.global_transform)
		for mm: MultiMeshInstance3D in world.find_children("*", "MultiMeshInstance3D", true, false):
			_roof_add_many(mm, inv)
	var p: Vector3 = hero.position
	var cam: Vector3 = inv * camera.global_position
	var ring := []
	var far := Rules.num("world.occlude_ring", 4.0)
	for i in RING_POINTS if far > 0.0 else 0:
		ring.append(p + Vector3(cos(TAU * i / RING_POINTS) * far, sin(TAU * i / RING_POINTS) * far, OCCLUDE_RISE[1]))
	_cut = {"p": p, "cam": cam, "inv": inv, "lists": [], "at": 0, "seen": {}, "over": {}, "ring": ring}
	# the cells the line from the hero to the camera goes over: a mesh it meets is listed in one of them
	var a := Vector2i(floori((minf(p.x, cam.x) - far) / 8.0), floori((minf(p.y, cam.y) - far) / 8.0))
	var b := Vector2i(floori((maxf(p.x, cam.x) + far) / 8.0), floori((maxf(p.y, cam.y) + far) / 8.0))
	for cx in range(a.x, b.x + 1):
		for cy in range(a.y, b.y + 1):
			var cell := AABB(Vector3(cx * 8.0 - 0.1, cy * 8.0 - 0.1, -1.0), Vector3(8.2, 8.2, 2.0)).grow(far)
			if _roof_cells.has(Vector2i(cx, cy)) and cell.intersects_segment(Vector3(p.x, p.y, 0), Vector3(cam.x, cam.y, 0)):
				_cut.lists.append(_roof_cells[Vector2i(cx, cy)])


# The look goes on until `until`; true once every mesh near the line was looked at.
func _cut_step(until: int) -> bool:
	var seen: Dictionary = _cut.seen
	while not (_cut.lists as Array).is_empty():
		var list: Array = _cut.lists[-1]
		while int(_cut.at) < list.size():
			if Time.get_ticks_usec() >= until:
				return false
			var e: Dictionary = list[_cut.at]
			_cut.at += 1
			if not is_instance_valid(e.node) or seen.has(e.key):
				continue
			seen[e.key] = true
			if _hides_hero(e, _cut.p, _cut.cam, _cut.inv) or (not (_cut.ring as Array).is_empty() and _fades_ahead(e) and _hides_ring(e)):
				_cut.over[e.key] = e
		_cut.lists.pop_back()
		_cut.at = 0
	return true


# What was found is hidden, and what hides him no longer is shown.
func _cut_done() -> void:
	var p: Vector3 = _cut.p
	var over: Dictionary = _cut.over   # [node, instance or -1] -> its entry
	var mode := Rules.whole("world.hide_mode", 1)
	if mode < 2:
		over = _by_records(over, mode)
	_cut = {}
	# Indoors: the hero stands in a fade volume (a building's inside, _fade_by_volumes). The volume's
	# fade group goes there; here goes what stands over him and is in no group (in the prologue's
	# shed the roof's boards: only the snow on it carries the group): every mesh that starts
	# ROOF_CUT_HEIGHT m over his feet and whose middle lies over the volume's box grown by
	# ROOF_MARGIN m. Ours: the heights and the margin (the cutscene player cuts the same way,
	# igc_player.gd CUT_HEIGHT); what hides those pieces in the game is not found in the data.
	for v in _inside_volumes if mode >= 2 or Rules.flag("world.hide_over_volumes", false) else []:
		var h: Vector3 = v.half
		var reach := maxf(h.x, h.y) + ROOF_MARGIN
		var at: Vector3 = v.at
		for cx in range(floori((at.x - reach) / 8.0), floori((at.x + reach) / 8.0) + 1):
			for cy in range(floori((at.y - reach) / 8.0), floori((at.y + reach) / 8.0) + 1):
				for e in _roof_cells.get(Vector2i(cx, cy), []):
					if over.has(e.key) or not is_instance_valid(e.node):
						continue
					var b: AABB = e.box
					# a roof's slope comes down to the wall's top: it counts by its middle's height
					# (ROOF_MID_HEIGHT), a flat piece by where it starts
					if b.position.z < p.z + ROOF_CUT_HEIGHT and b.get_center().z < p.z + ROOF_MID_HEIGHT:
						continue
					# over the volume: the piece's box reaches the volume's box grown by the margin
					# (a long roof side has its middle outside it)
					var l: Vector3 = (v.inv as Transform3D) * b.get_center()
					var half := maxf(b.size.x, b.size.y) * 0.5
					if absf(l.x) <= h.x + ROOF_MARGIN + half and absf(l.y) <= h.y + ROOF_MARGIN + half:
						over[e.key] = e
	if roof_debug and not _inside_volumes.is_empty() and over.size() != _roof_hidden.size():
		for v in _inside_volumes:
			var h2: Vector3 = v.half
			print("roofdbg: volume at %s half %s, hero %s, hidden %d" % [(v.at as Vector3).snapped(Vector3.ONE * 0.1), h2.snapped(Vector3.ONE * 0.1), p.snapped(Vector3.ONE * 0.1), over.size()])
			var told := {}
			for cell in _roof_cells:
				for e in _roof_cells[cell]:
					if told.has(e.key) or not is_instance_valid(e.node):
						continue
					told[e.key] = true
					var b2: AABB = e.box
					var l2: Vector3 = (v.inv as Transform3D) * b2.get_center()
					if absf(l2.x) > h2.x + 6.0 or absf(l2.y) > h2.y + 6.0 or b2.end.z < p.z + 1.5:
						continue
					var nm := String((e.node as Node).name)
					var par := (e.node as Node).get_parent()
					print("roofdbg:   %s %s/%s i%d z %.1f..%.1f mid %.1f size %s local %s" % ["HID" if over.has(e.key) else "   ", par.name if par != null else "", nm, int(e.i), b2.position.z - p.z, b2.end.z - p.z, b2.get_center().z - p.z, b2.size.snapped(Vector3.ONE * 0.1), l2.snapped(Vector3.ONE * 0.1)])
	for k in _roof_hidden:
		if not over.has(k) and is_instance_valid(_roof_hidden[k].node):
			_roof_show(_roof_hidden[k], true)
			_fade_seen = {}      # (it may be of a group that is out)
	for k in over.keys():
		if not is_instance_valid(over[k].node):
			over.erase(k)   # its chunk was left behind during the look
		elif not _roof_hidden.has(k):
			_roof_show(over[k], false)
	_roof_hidden = over


# The fade group a mesh was placed under (0: none): on the placed thing, which may hold the mesh.
func _fade_group_of(n: Node) -> int:
	while n != null and n != world:
		if n.has_meta("fade_group"):
			return int(n.get_meta("fade_group"))
		n = n.get_parent()
	return 0


# Rule world.hide_mode below 2. Of what stands before the hero, only a thing with a fade group goes.
# HYPOTHESIS: a baked thing without one (unk_334eb2d 0x7fff0000, eFadeMethod 0: 9000 of the 9932
# things of N12_E03) is never faded. OURS, mode 1: when such things cover all three points of him,
# the ones on those lines go too, so that he is not lost behind a rock.
func _by_records(over: Dictionary, mode: int) -> Dictionary:
	var out := {}
	var loose := {}
	var covered := 0
	for k in over:
		var e: Dictionary = over[k]
		if not is_instance_valid(e.node):
			continue
		if _fade_group_of(e.node) != 0 or _fades_ahead(e):
			out[k] = e
		elif mode == 1:
			loose[k] = e
			covered |= _lines_hidden(e, _cut.p, _cut.cam, _cut.inv)
	if roof_debug:
		_cover_told(over, covered)
	if covered == 7:
		out.merge(loose)
	return out


# --roof-debug: every mesh whose box the lines from the hero to the camera meet, listed for the look or not, and the lines it stands in.
var _cover_said := ""
func _cover_told(over: Dictionary, covered: int) -> void:
	var out := []
	for n in world.find_children("*", "GeometryInstance3D", true, false):
		if hero.is_ancestor_of(n) or not (n as Node3D).is_visible_in_tree():
			continue
		var many := n as MultiMeshInstance3D
		var one := n as MeshInstance3D
		var mesh: Mesh = many.multimesh.mesh if many != null and many.multimesh != null else one.mesh if one != null else null
		if mesh == null:
			continue
		var at: Transform3D = _cut.inv * (n as Node3D).global_transform
		for i in many.multimesh.instance_count if many != null else 1:
			var xf: Transform3D = at * many.multimesh.get_instance_transform(i) if many != null else at
			var box: AABB = xf * mesh.get_aabb()
			if box.size.length() < 0.5 or not (box.intersects_segment(_cut.p + Vector3(0, 0, 1.0), _cut.cam) or box.has_point(_cut.cam)):
				continue
			if not _tri_meshes.has(mesh):
				_tri_meshes[mesh] = _triangles_of(mesh)
			if _tri_meshes[mesh] == null:
				out.append("%s: no triangles" % n.name)
				continue
			var e := {"node": n, "mesh": mesh, "xf": xf, "i": 0}
			var bits := _lines_hidden(e, _cut.p, _cut.cam, _cut.inv)
			var holder := n.get_parent()
			out.append("%s/%s lines %d, box %s, listed %s, places %s, terrain %s, group %d, meta %s" % [holder.name if holder != null else "", n.name, bits, box.size.snapped(Vector3.ONE * 0.1),
					over.has(Vector2i(n.get_instance_id() % 2147483647, i if many != null else -1)), n.has_meta("places"), n.has_meta("terrain"), _fade_group_of(n), str(n.get_meta_list())])
	var said := "\n".join(out)
	if said != _cover_said:
		_cover_said = said
		print("roofdbg: hero %s, camera %s, lines covered %d\n%s" % [_cut.p, _cut.cam, covered, said])


# Which of the three lines to the hero (OCCLUDE_RISE; bits 1, 2 and 4) a mesh _hides_hero found stands in.
func _lines_hidden(e: Dictionary, p: Vector3, cam: Vector3, inv: Transform3D) -> int:
	var tm: TriangleMesh = _tri_meshes.get(e.mesh)
	if tm == null:
		return 0
	var to_local := (inv * (e.node as Node3D).global_transform if int(e.i) < 0 else e.xf as Transform3D).affine_inverse()
	var out := 0
	for i in 3:
		if not tm.intersect_segment(to_local * (p + Vector3(0, 0, float(OCCLUDE_RISE[i]))), to_local * cam).is_empty():
			out |= 1 << i
	return out


# A mesh that may stand before the hero, under the 8 m cells of its box: a node (i < 0) or one instance
# of a MultiMesh, with its place in the scene.
func _roof_cell(node: GeometryInstance3D, mesh: Mesh, xf: Transform3D, i := -1, local := Transform3D.IDENTITY) -> void:
	var box: AABB = xf * mesh.get_aabb()
	var e := {"node": node, "mesh": mesh, "xf": xf, "i": i, "local": local, "box": box, "key": Vector2i(node.get_instance_id() % 2147483647, i)}
	for cx in range(floori(box.position.x / 8.0), floori(box.end.x / 8.0) + 1):
		for cy in range(floori(box.position.y / 8.0), floori(box.end.y / 8.0) + 1):
			var k := Vector2i(cx, cy)
			if not _roof_cells.has(k):
				_roof_cells[k] = []
			_roof_cells[k].append(e)


func _roof_show(e: Dictionary, on: bool) -> void:
	if int(e.i) < 0:
		(e.node as Node3D).visible = on
	else:   # one of a MultiMesh: shrunk to nothing where it stands
		var at: Transform3D = e.local
		(e.node as MultiMeshInstance3D).multimesh.set_instance_transform(int(e.i), at if on else Transform3D(Basis.from_scale(Vector3.ONE * 1e-5), at.origin))


# An object placed later joins the meshes that may stand before the hero.
func _roof_add(node: Node3D) -> void:
	_cut_changed = true
	if _roof_cells.is_empty():
		return   # not gathered yet: it will be found with the rest
	var inv := world.global_transform.affine_inverse()
	for mi: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh != null:
			_roof_cell(mi, mi.mesh, inv * mi.global_transform)


func _roof_add_many(node: MultiMeshInstance3D, inv: Transform3D) -> void:
	_cut_changed = true
	if not node.has_meta("places"):
		return   # small ones: they do not hide a hero
	var places: Array = node.get_meta("places")
	var at := inv * node.global_transform
	for k in places.size():
		_roof_cell(node, node.multimesh.mesh, at * places[k], k, places[k])


# Whether a mesh is of a thing that fades for the camera (FADE_BEFORE_HIM); kept with its entry.
func _fades_ahead(e: Dictionary) -> bool:
	if not e.has("ahead"):
		var n: Node = e.node
		while n != null and n != world and not (n.has_meta("fade_group") or n.has_meta("fade_ahead")):
			n = n.get_parent()
		e["ahead"] = n != null and n != world and n.has_meta("fade_ahead")
	return e.ahead


# Whether it stands before a point of the ring round him.
func _hides_ring(e: Dictionary) -> bool:
	var to_local := Transform3D.IDENTITY
	var tm: TriangleMesh = null
	for q: Vector3 in _cut.ring:
		if not (e.box as AABB).intersects_segment(q, _cut.cam):
			continue
		if tm == null:
			if not _tri_meshes.has(e.mesh):
				_tri_meshes[e.mesh] = _triangles_of(e.mesh)
			tm = _tri_meshes[e.mesh]
			if tm == null:
				return false
			to_local = ((_cut.inv as Transform3D) * (e.node as Node3D).global_transform if int(e.i) < 0 else e.xf as Transform3D).affine_inverse()
		if not tm.intersect_segment(to_local * q, to_local * (_cut.cam as Vector3)).is_empty():
			return true
	return false


func _hides_hero(e: Dictionary, p: Vector3, cam: Vector3, inv: Transform3D) -> bool:
	var box: AABB = e.box
	var mesh: Mesh = e.mesh
	var hit_box := false
	for r in OCCLUDE_RISE:
		if box.intersects_segment(p + Vector3(0, 0, r), cam):
			hit_box = true
	if not hit_box:
		return false
	if not _tri_meshes.has(mesh):
		_tri_meshes[mesh] = _triangles_of(mesh)
	var tm: TriangleMesh = _tri_meshes[mesh]
	if tm == null:
		return false
	# a node may have moved since (a door); a MultiMesh stands
	var to_local := (inv * (e.node as Node3D).global_transform if int(e.i) < 0 else e.xf as Transform3D).affine_inverse()
	for r in OCCLUDE_RISE:
		if not tm.intersect_segment(to_local * (p + Vector3(0, 0, r)), to_local * cam).is_empty():
			return true
	return false


# W6n: a found path as a thick magenta ribbon a little above the floor, drawn on top.
func _path_line(pts: PackedVector3Array, width := 0.2) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	if pts.size() < 2:
		return node
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(Color(1.0, 0.1, 0.9))
	for i in range(1, pts.size()):
		var a := pts[i - 1] + Vector3(0, 0, 0.3)
		var b := pts[i] + Vector3(0, 0, 0.3)
		var side := (b - a).cross(Vector3(0, 0, 1)).normalized() * width
		for v in [a - side, a + side, b + side, a - side, b + side, b - side]:
			st.add_vertex(v)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.no_depth_test = true
	m.render_priority = 20
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mesh := st.commit()
	mesh.surface_set_material(0, m)
	node.mesh = mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


var _sprite_mats := {}

# W8a: a billboard emitter from a particle's first keys. Mesh particles (snoAppearance) and every
# curve past its first key are left out; alpha blending, colour times intensity clamped to 0.5-1.5 (our choice).
func _emitter(p: Dictionary) -> CPUParticles3D:
	if only_particle > 0 and int(p.particle) != only_particle:
		return null
	var d: Dictionary = particle_defs.get(int(p.particle), {})
	if d.is_empty() or int(d.get("appearance", -1)) > 0 or not d.has("sprite") or (int(d.get("actor", -1)) > 0 and Rules.flag("effects.actor_particles", true)):
		return null      # (one with an actor is a model, whatever material it names besides: _model_particle)
	var x := _particle_extra(d)
	var rate := float(d.spawn_rate)
	var count := int(p.get("count", d.count))      # (given: rain.gd, whose records leave the number to the rain)
	var life := maxf(float(d.lifetime), 0.05)
	# The bursts, only where the caller asks for them (ambient.gd, a thing that breaks): whether a
	# standing effect's burst comes again its record does not tell us. HYPOTHESIS: each key of the
	# curve is one burst of between its least and its most (37 of 40 records with a burst have one
	# key); all are given at once. The curve's scalar function (17 on
	# the snow's, a range of 0.5 to 2.5) has an input we do not know: taken as 1.
	var burst := 0
	if p.get("burst", false):
		for k in x.burst:
			burst += roundi(randf_range(float(k[1]), float(k[2])))
	var amount := clampi(int(ceil(rate * life)) + count + burst, 0, 200)
	if amount <= 0:
		return null
	var e := CPUParticles3D.new()
	e.amount = amount
	if burst > 0 and rate <= 0.0:
		e.explosiveness = 1.0
	e.lifetime = life
	e.preprocess = life
	e.local_coords = false
	e.gravity = Vector3.ZERO
	# Velocities are in the scene's Z-up space; the emitter sits under the Z-up -> Y-up turn, so
	# direction is given as is, in the emitter's parent frame (world-relative: local_coords off).
	var v: Vector3 = d.velocity
	var vs: Vector3 = d.get("velocity_spread", Vector3.ZERO)
	if v.length() > 0.001:
		e.direction = (Basis(p.rotation).inverse() * v).normalized()
		e.initial_velocity_min = maxf(v.length() - vs.length(), 0.0)
		e.initial_velocity_max = v.length() + vs.length()
		# W8c: the spread is the widest of the velocity range, the emitter's cone and the noise
		# amplitude (CPUParticles3D has no turbulence, so noise becomes a wider cone: our choice).
		var sp := rad_to_deg(atan2(Vector2(vs.x, vs.y).length() + float(d.get("noise", 0.0)), v.length()))
		sp = maxf(sp, rad_to_deg(float(d.get("emitter_cone", 0.0))) * 0.5)
		e.spread = clampf(sp, 2.0, 90.0)
	else:
		e.initial_velocity_min = 0.0
		e.initial_velocity_max = 0.0
	# pathMotionRelativeCartesianVel/Acc (the emitter's own axes): wisps that wander off
	var rv: Array = _particle_extra(d).rel_vel
	var rmid: Vector3 = (rv[0] + rv[1]) * 0.5
	if v.length() <= 0.001 and rmid.length() > 0.001:
		e.direction = rmid.normalized()
		e.initial_velocity_min = (rv[0] as Vector3).length()
		e.initial_velocity_max = (rv[1] as Vector3).length()
		e.spread = 25.0   # ours: the curve's range is along one axis
		# the acceleration (rel_acc) is left out: CPUParticles3D's gravity is in global axes, not the emitter's
	var spin := float(_particle_extra(d).spin)
	if spin > 0.0:
		e.angular_velocity_min = -rad_to_deg(spin)
		e.angular_velocity_max = rad_to_deg(spin)
		e.angle_min = -180.0
		e.angle_max = 180.0
	var s := float(p.scale) * float(d.get("system_scale", 1.0))  # W8c
	e.scale_amount_min = float(d.scale_min) * float(d.scale_start) * s
	e.scale_amount_max = float(d.scale_max) * float(d.scale_start) * s
	var sk: Array = x.scale
	if sk.size() >= 2:
		# pathParticleScale over life (a wisp grows from nothing, then shrinks): the curve divided by
		# its first key's size, which scale_amount already holds
		var top := 0.0
		for k in sk:
			top = maxf(top, float(k[1]))
		var base := maxf(float(d.scale_start), 1e-3)
		e.scale_amount_min = float(d.scale_min) * base * s
		e.scale_amount_max = float(d.scale_max) * base * s
		var c := Curve.new()
		c.max_value = maxf(1.0, top / base)
		for k in sk:
			c.add_point(Vector2(float(k[0]), float(k[1]) / base))
		e.scale_amount_curve = c
	elif float(d.scale_start) > 0.0 and absf(float(d.scale_end) - float(d.scale_start)) > 0.01:
		var c := Curve.new()
		c.max_value = maxf(1.0, float(d.scale_end) / float(d.scale_start))
		c.add_point(Vector2(0, 1))
		c.add_point(Vector2(1, float(d.scale_end) / float(d.scale_start)))
		e.scale_amount_curve = c
	var r := float(d.emitter_radius) * s
	var h := float(d.emitter_height) * s
	if r > 0.01 or h > 0.01:
		e.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		e.emission_box_extents = Vector3(maxf(r, 0.01), maxf(r, 0.01), maxf(h * 0.5, 0.01))
	# (one born on another thing's surface, whose places we do not read, stays as it was)
	if p.get("burst", false) and String(d.get("emitter", "")) != "EmitterSubObjectData":
		if not (x.sphere.is_empty() and x.cylinder.is_empty()):
			_outward(e, x, Basis(p.rotation).inverse() * v, r, h, float(p.scale))
		if world != null:   # pathMotionWorldAcc; the engine's gravity is in its own axes, not the scene's
			e.gravity = world.global_transform.basis * (x.fall as Vector3)
	var ramp := Gradient.new()
	var keys: Array = x.alpha.map(func(k): return [k[0], float(k[1]) * float(x.system_alpha)])
	if keys.size() >= 2:
		# the record's pathParticleAlpha over the particle's life (each key the middle of its range)
		ramp.set_offset(0, 0.0)
		ramp.set_offset(1, 1.0)
		ramp.set_color(0, Color(1, 1, 1, _alpha_at(keys, 0.0)))
		ramp.set_color(1, Color(1, 1, 1, _alpha_at(keys, 1.0)))
		for k in keys:
			if float(k[0]) > 0.001 and float(k[0]) < 0.999:
				ramp.add_point(float(k[0]), Color(1, 1, 1, clampf(float(k[1]), 0.0, 1.0)))
	else:
		var a := clampf(float(d.alpha), 0.05, 1.0)
		ramp.set_color(0, Color(1, 1, 1, 0))
		ramp.set_color(1, Color(1, 1, 1, 0))
		ramp.add_point(0.25, Color(1, 1, 1, a))
		ramp.add_point(0.7, Color(1, 1, 1, a))
	e.color_ramp = ramp
	if int(d.get("frames", 1)) > 1:
		# W8b: each particle starts on a random frame and plays the flipbook once over its life.
		e.anim_offset_min = 0.0
		e.anim_offset_max = 1.0
		e.anim_speed_min = 1.0
		e.anim_speed_max = 1.0
	var q := QuadMesh.new()
	var asp: Vector2 = d.get("aspect", Vector2.ONE)
	var img: Image = d.sprite
	var fw := float(img.get_width()) / maxf(float(d.get("frames_x", 1)), 1.0)
	var fh := float(img.get_height()) / maxf(float(d.get("frames_y", 1)), 1.0)
	q.size = Vector2(asp.x * fw / maxf(fw, fh), asp.y * fh / maxf(fw, fh))
	if int(x.facing) == 2 and q.size.y > q.size.x * 1.5:
		# nFacing 2 with a long sprite (a blizzard's flakes, 0.9 x 2.4): a streak drawn along the
		# flake's motion. Ours: Godot has no velocity-aligned card, and upright the streaks were
		# falling icicles; drawn square at the short side instead.
		q.size = Vector2(q.size.x, q.size.x) * FLAKE_SIZE
	q.material = _sprite_material(d)
	if bool(q.material.get_meta("lit", false)):
		e.add_to_group("lit_particles")   # igc_player.gd _light_particles
	e.mesh = q
	e.transform = Transform3D(Basis(p.rotation), p.position)
	if p.has("laid"):      # W3x
		laid.sprite(e, p.laid, x.get("own", {}), (q.material as BaseMaterial3D).blend_mode == BaseMaterial3D.BLEND_MODE_ADD)
	GroundMark.lay(e, d, x)
	if only_particle > 0:
		_trace("particle %d: amount %d, life %.2f, scale %.3f-%.3f, quad %s, placement scale %.3f, speed %.2f-%.2f, spread %.0f" % [
			int(p.particle), e.amount, e.lifetime, e.scale_amount_min, e.scale_amount_max, q.size, float(p.scale),
			e.initial_velocity_min, e.initial_velocity_max, e.spread])
	return e


# A particle that is an actor's model (actor_particles.gd): read when one is near; null for any other.
const ActorParticles := preload("res://viewer/actor_particles.gd")
func _model_particle(p: Dictionary, once := false) -> Node3D:
	if int((particle_defs.get(int(p.particle), {}) as Dictionary).get("actor", -1)) <= 0 or only_particle > 0 or not Rules.flag("effects.actor_particles", true):
		return null
	var n := ActorParticles.Place.new()
	n.setup(self, p, once)
	return n


# A particle read and its sprite's material made before it is needed (a cutscene's, while it loads:
# at a cut each cost its share of a stall).
func warm_particle(particle_sno: int) -> void:
	if not particle_defs.has(particle_sno):
		particle_defs[particle_sno] = Game.storage.particle(particle_sno)
	var d: Dictionary = particle_defs[particle_sno]
	if not d.is_empty() and int(d.get("appearance", -1)) <= 0 and d.has("sprite"):
		_sprite_material(d)


# Particles read for a cutscene alone are let go (igc_player.gd release); one asked for again is
# read again. Emitters that stand keep their own material.
func forget_particles(snos: Array) -> void:
	for sno in snos:
		var d: Dictionary = particle_defs.get(sno, {})
		if d.has("id"):
			_sprite_mats.erase(int(d.id))
		particle_defs.erase(sno)


# An actor's own particle (its ptMsgTriggeredEvents, e.g. a torch's fire): load on demand and place it.
# Not read yet while the worker reads: it is placed once the worker has read it (_asked_tick), and true is given back.
func spawn_particle(particle_sno: int, at: Vector3, into: Node3D) -> bool:
	if not particle_defs.has(particle_sno):
		if not Reading.may():
			if not _particle_ask.has(particle_sno):
				_particle_ask[particle_sno] = []
			_particle_ask[particle_sno].append([at, into])
			return true
		particle_defs[particle_sno] = Game.storage.particle(particle_sno)
	var e := _emitter({"particle": particle_sno, "position": at, "rotation": Quaternion.IDENTITY, "scale": 1.0})
	if e != null:
		into.add_child(e)
	else:
		var m := _model_particle({"particle": particle_sno, "position": at, "rotation": Quaternion.IDENTITY, "scale": 1.0})
		if m != null:
			into.add_child(m)
	return false


# A foot came down (step_sound.gd the hero's, clip_sound.gd another's): what the ground shows of it.
var rain := preload("res://viewer/rain.gd").new()      # the splashes about him, and whether the ground is wet
var step_looks := preload("res://viewer/step_looks.gd").new()
const WornEffects = preload("res://viewer/worn_effects.gd")
const FoliageSound = preload("res://viewer/foliage_sound.gd")
var worn := WornEffects.new()      # the effects of the looks worn about him
func _stepped(node: Node3D, actor: int, side: int, surface: int) -> void:
	if hero != null and is_instance_valid(hero) and is_instance_valid(ambient):
		step_looks.step(self, ambient, node, actor, side, surface, (hero as Node3D).position)


# The weather's own particles (weather.gd: the blizzard's flakes, the flurries), kept around the
# hero. Each record holds no emitter shape and no speed of its own: flDistanceFromCamera and
# wdBoundingRadius say where they are born, flWindFactor how much of the weather's wind carries
# them, its physics record (flGravityMultiplier) how they fall. Ours: born in a box of the
# bounding radius (the game's shape is not known), the speed = the record's own + wind * factor, the
# fall WEATHER_GRAVITY * multiplier, the noise as a spread (CPUParticles3D has no turbulence).
# ours: m/s2 at a gravity multiplier of 1
var WEATHER_GRAVITY: float:
	get: return Rules.num("weather.gravity", 9.8)
# ours: the most particles of one weather effect
var WEATHER_VFX_MOST: int:
	get: return Rules.whole("weather.most_particles", 2000)
# ours: the share of a weather sprite's alpha drawn
var WEATHER_VFX_LIGHT: float:
	get: return Rules.num("weather.sprite_alpha", 1.0)
# ours: m; a weather sprite smaller than this is a flake
var WEATHER_FLAKE_UNDER: float:
	get: return Rules.num("weather.flake_under", 0.5)
# ours: how far past the picture's edge weather is born, as a share of half its width
var WEATHER_COVER: float:
	get: return Rules.num("weather.cover", 1.3)
# ours: pixels; a streak drawn thinner than this would break into dots
var WEATHER_STREAK_PIXELS: float:
	get: return Rules.num("weather.streak_pixels", 1.5)
var _weather_vfx: Node3D = null
var _weather_vfx_key := ""
func weather_particles(snos: Array, wind: Vector3) -> void:
	var key := "%s %s" % [snos, wind]
	if key == _weather_vfx_key and _weather_vfx != null and is_instance_valid(_weather_vfx):
		return
	if _weather_vfx != null and is_instance_valid(_weather_vfx):
		_weather_vfx.queue_free()
	_weather_vfx = null
	_weather_vfx_key = key
	if snos.is_empty() or world == null:
		return
	_weather_vfx = Node3D.new()
	_weather_vfx.name = "WeatherVfx"
	world.add_child(_weather_vfx)
	for sno in snos:
		if not particle_defs.has(int(sno)):
			particle_defs[int(sno)] = Game.storage.particle(int(sno))
		var e := _emitter({"particle": int(sno), "position": Vector3.ZERO, "rotation": Quaternion.IDENTITY, "scale": 1.0})
		if e == null:
			continue
		var r = JSON.parse_string(Game.storage.record_json(int(sno)))
		if not (r is Dictionary):
			r = {}
		var d: Dictionary = particle_defs[int(sno)]
		var rad := maxf(float(r.get("wdBoundingRadius", 10.0)), 1.0)
		e.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		e.emission_box_extents = Vector3(rad, rad, rad * 0.5)   # ours: half as high, so that little of it lies under the ground
		var before := float(r.get("flDistanceFromCamera", 0.0))
		e.set_meta("before_camera", before)
		# A rain's radius is 1 m and its emitter's box 4 m wide, a shower in one corner of the picture.
		# HYPOTHESIS: such a box is a piece of the weather, which goes on over the whole picture as
		# dense as in it. One whose radius fills the picture by itself (the snow's 10 m) stays.
		var eye: Camera3D = camera as Camera3D if camera is Camera3D else get_viewport().get_camera_3d()
		var pixel := 0.0   # metres a pixel at that distance
		var thicker := 1.0
		if eye != null and before > 0.0 and eye.projection == Camera3D.PROJECTION_PERSPECTIVE:
			var screen := get_viewport().get_visible_rect().size
			var tall := tan(deg_to_rad(eye.fov) * 0.5) * before
			if eye.keep_aspect == Camera3D.KEEP_WIDTH:
				tall *= screen.y / maxf(screen.x, 1.0)
			pixel = 2.0 * tall / maxf(screen.y, 1.0)
			var wide := tall * screen.x / maxf(screen.y, 1.0) * WEATHER_COVER
			var own := rad
			var em = r.get("ptEmitter")
			if em is Array and not (em as Array).is_empty() and em[0] is Dictionary:
				var bn := _path_nodes(em[0].get("pathBoxExtents"))
				if not bn.is_empty():
					var side := _vec3(bn[0].get("tValueMax")) - _vec3(bn[0].get("tValueMin"))
					own = maxf(own, maxf(side.x, side.y) * 0.5)
			if rad < wide * 0.5:
				thicker = (wide * wide) / (own * own)
				e.emission_box_extents = Vector3(wide, wide, own)
		e.amount = clampi(int(ceil(float(d.spawn_rate) * float(d.lifetime) * thicker)), 1, WEATHER_VFX_MOST)
		var ph = r.get("snoPhysics")
		var pr = JSON.parse_string(Game.storage.record_json(int(ph.sno))) if ph is Dictionary and int(ph.get("sno", -1)) > 0 else null
		var phys: Dictionary = Ragdoll.terms_of(pr) if pr is Dictionary else {}
		# (one whose physics the wind does not move: 38 of the 40 such records of weather have flWindFactor 0 too)
		var v: Vector3 = wind * (float(r.get("flWindFactor", 1.0)) if phys.get("blown", true) else 0.0) + (d.velocity as Vector3)
		if thicker > 1.0:   # born so far up its way that half its life is past in the picture's middle
			e.set_meta("born_before", -v * float(d.lifetime) * 0.5)
		var grav := float(phys.get("gravity", 0.0)) * WEATHER_GRAVITY
		e.gravity = Vector3(0, 0, -grav)
		if v.length() > 0.01:
			e.direction = v.normalized()
			e.initial_velocity_min = v.length() * 0.7
			e.initial_velocity_max = v.length() * 1.3
			e.spread = clampf(rad_to_deg(atan2(float(d.get("noise", 0.0)), v.length())), 2.0, 60.0)
		# Ours: its own card and material. A flake (nFacing 2) is drawn at its whole size (the
		# cutscenes' FLAKE_SIZE made it 2 cm, under a pixel from play's camera); the light is the
		# hero's, the same at every hour (weather.gd: the lights count in stops of the exposure), so
		# the sprite keeps its whole alpha times WEATHER_VFX_LIGHT instead of the cutscenes' rule.
		var q: QuadMesh = (e.mesh as QuadMesh).duplicate()
		if int(_particle_extra(d).facing) == 2 and is_equal_approx(q.size.x, q.size.y) and v.length() > 0.01:
			# nFacing 2: the card lies along the flake's motion. All of one effect's flakes go with
			# the wind, so the card is turned once, by the wind's direction on the screen (play's
			# camera does not turn), and keeps the sprite's own long shape.
			var asp: Vector2 = d.get("aspect", Vector2.ONE)
			var img: Image = d.sprite
			var fw := float(img.get_width()) / maxf(float(d.get("frames_x", 1)), 1.0)
			var fh := float(img.get_height()) / maxf(float(d.get("frames_y", 1)), 1.0)
			q.size = Vector2(asp.x * fw / maxf(fw, fh), asp.y * fh / maxf(fw, fh))
			var cam: Camera3D = camera as Camera3D if camera is Camera3D else get_viewport().get_camera_3d()
			if cam != null:
				var vc: Vector3 = cam.global_basis.inverse() * (world.global_basis * v)
				var turn := rad_to_deg(atan2(vc.x, vc.y))
				e.angle_min = turn
				e.angle_max = turn
				e.angular_velocity_min = 0.0
				e.angular_velocity_max = 0.0
		var m: StandardMaterial3D = (q.material as StandardMaterial3D).duplicate()
		if m.has_meta("base_alpha"):
			if bool(m.get_meta("solid", false)):
				m.albedo_color = Color(WEATHER_VFX_LIGHT, WEATHER_VFX_LIGHT, WEATHER_VFX_LIGHT, m.albedo_color.a)
			else:
				m.albedo_color.a = float(m.get_meta("base_alpha")) * WEATHER_VFX_LIGHT
		if e.scale_amount_max < WEATHER_FLAKE_UNDER:
			m.albedo_color.a = 1.0   # ours: a flake of a few pixels keeps its whole alpha
		if (_particle_extra(d).alpha as Array).size() < 2:
			m.albedo_color.a *= float(_particle_extra(d).system_alpha)   # (with more keys the ramp holds it: _emitter)
		var thin := q.size.x * e.scale_amount_max
		if thin > 0.0 and thin < pixel * WEATHER_STREAK_PIXELS and q.size.y > q.size.x * 1.5:
			q.size.x *= pixel * WEATHER_STREAK_PIXELS / thin
		q.material = m
		e.mesh = q
		e.remove_from_group("lit_particles")
		_weather_vfx.add_child(e)
		print("scenes: weather effect %s: %d particles, life %.1f s, speed %.1f m/s, fall %.2f m/s2, box %.0f m, size %.2f-%.2f m x %s, alpha %.2f" % [
			Game.storage.sno_info(int(sno)).get("name", str(sno)), e.amount, e.lifetime, v.length(), grav, rad,
			e.scale_amount_min, e.scale_amount_max, q.size, m.albedo_color.a])


# The keys of a curve of a ParticleDefinition or its emitter ([] when it has none); a vector's
# curve holds them one level deeper (tPathData).
static func _path_nodes(path) -> Array:
	if path is Array:
		path = path[0] if not (path as Array).is_empty() else null
	if path is Dictionary and path.get("tPathData") is Dictionary:
		path = path.tPathData
	return path.ptArrayNodes if path is Dictionary and path.get("ptArrayNodes") is Array else []


static func _vec3(v) -> Vector3:
	return Vector3(float(v[0]), float(v[1]), float(v[2])) if v is Array and (v as Array).size() >= 3 else Vector3.ZERO


# An emitter's particles fly apart from its middle, by pathMotionSphereRadialVel (all round) and
# pathMotionCylinderRadialVel (square to pathMotionCylinderAxis). `along`: the velocity all of them
# share (the emitter's own frame), added to it; `r`, `h`: a round emitter's radius and height.
# Used where the caller asks for a burst (a thing that breaks); the standing effects are as before.
# HYPOTHESIS: metres a second over the share of life (tTime 0 to 1), as pathMotionWorldVel; the
# axis is Z where the record names none (12 of the 13 that name one say Z); pathBoxExtents are two
# corners of the box, not made smaller by pathSystemScale (a factor of the particles' size); the
# curves' scalar functions are taken as 1.
# OURS: CPUParticles3D knows one speed range and one braking, so each particle starts at one of
# OUTWARD_POINTS places with a direction of its own, and brakes evenly so that it comes about as
# far as by the curve; once it stands the braking ends, or it would hold the particle up against
# pathMotionWorldAcc.
const OUTWARD_POINTS := 64
func _outward(e: CPUParticles3D, x: Dictionary, along: Vector3, r: float, h: float, size: float) -> void:
	var points := PackedVector3Array()
	var ways := PackedVector3Array()
	var slow := 0.0
	var fast := 0.0
	var s: Array = x.sphere[0] if not x.sphere.is_empty() else [0.0, 0.0, 0.0]
	var c: Array = x.cylinder[0] if not x.cylinder.is_empty() else [0.0, 0.0, 0.0]
	for i in OUTWARD_POINTS:
		var at := Vector3.ZERO
		if x.box.size() == 2:
			var lo: Vector3 = x.box[0]
			var hi: Vector3 = x.box[1]
			at = Vector3(randf_range(lo.x, hi.x), randf_range(lo.y, hi.y), randf_range(lo.z, hi.z)) * size
		else:
			at = Vector3(randf_range(-r, r), randf_range(-r, r), randf_range(-h, h) * 0.5)
		# born in the very middle: any way is away from it
		var out := at.normalized() if at.length() > 0.001 else Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)).normalized()
		var flat: Vector3 = out - x.axis * out.dot(x.axis)
		flat = flat.normalized() if flat.length() > 0.001 else Vector3.ZERO
		var v0 := along + out * float(s[1]) + flat * float(c[1])
		var v1 := along + out * float(s[2]) + flat * float(c[2])
		var way := v0 + v1
		points.append(at)
		ways.append(way.normalized() if way.length() > 0.001 else Vector3(0, 0, 1))
		slow += v0.length() / OUTWARD_POINTS
		fast += v1.length() / OUTWARD_POINTS
	e.emission_shape = CPUParticles3D.EMISSION_SHAPE_DIRECTED_POINTS
	e.emission_points = points
	e.emission_normals = ways
	e.direction = Vector3(0, 0, 1)   # a directed point turns Z to its own way
	e.spread = 0.0
	e.initial_velocity_min = minf(slow, fast)
	e.initial_velocity_max = maxf(slow, fast)
	# the braking: `share` of the way it would come at its first speed
	var share := _curve_share(x.sphere if absf(float(s[2])) >= absf(float(c[2])) else x.cylinder)
	var v_mid := (slow + fast) * 0.5
	var brake := v_mid / (2.0 * e.lifetime * share) if share < 0.5 else 2.0 * v_mid * (1.0 - share) / e.lifetime
	e.damping_min = brake
	e.damping_max = brake
	if share < 0.5:
		var hold := Curve.new()
		hold.add_point(Vector2(0.0, 1.0), 0.0, 0.0, Curve.TANGENT_LINEAR, Curve.TANGENT_LINEAR)
		hold.add_point(Vector2(2.0 * share, 1.0), 0.0, 0.0, Curve.TANGENT_LINEAR, Curve.TANGENT_LINEAR)
		hold.add_point(Vector2(minf(2.0 * share + 0.02, 1.0), 0.0), 0.0, 0.0, Curve.TANGENT_LINEAR, Curve.TANGENT_LINEAR)
		e.damping_curve = hold


# The mean of a speed's curve over the life, as a share of its first key (0.02 to 1).
static func _curve_share(keys: Array) -> float:
	if keys.is_empty():
		return 1.0
	var first := (float(keys[0][1]) + float(keys[0][2])) * 0.5
	if absf(first) < 0.001:
		return 1.0
	var area := first * float(keys[0][0])
	var was := first
	for i in range(1, keys.size()):
		var now := (float(keys[i][1]) + float(keys[i][2])) * 0.5
		area += (was + now) * 0.5 * (float(keys[i][0]) - float(keys[i - 1][0]))
		was = now
	area += was * (1.0 - float(keys[keys.size() - 1][0]))
	return clampf(area / first, 0.02, 1.0)


# What the particle's record holds beyond SwStorage.particle(): its alpha keys over life and its
# material's shader map, whose name says how it draws: "_add" adds light (fire, sparks), "_lit"
# without "unlit" takes the scene's light (snow, smoke; drawn unshaded here all the same), the rest blend unlit.
func _particle_extra(d: Dictionary) -> Dictionary:
	if d.has("extra"):
		return d.extra
	var x := {"alpha": [], "shader": "", "facing": 0, "system_alpha": 1.0, "scale": [], "rel_vel": [Vector3.ZERO, Vector3.ZERO],
		"rel_acc": [Vector3.ZERO, Vector3.ZERO], "spin": 0.0, "brightness": 1.0, "burst": [],
		"sphere": [], "cylinder": [], "axis": Vector3(0, 0, 1), "box": [], "fall": Vector3.ZERO}
	var r = JSON.parse_string(Game.storage.record_json(int(d.id)))
	if r is Dictionary:
		x.facing = int(r.get("nFacing", 0))
		x["type"] = int(r.get("eType", -1))
		# pathSystemBurst: [time, least, most] of each key (a thing's splinters, its snow and dust)
		var pb = r.get("pathSystemBurst")
		if pb is Array and not (pb as Array).is_empty() and pb[0] is Dictionary:
			for nd in (pb[0] as Dictionary).get("ptArrayNodes", []):
				x.burst.append([float(nd.get("tTime", 0.0)), float(nd.get("tValueMin", 0.0)), float(nd.get("tValueMax", 0.0))])
		# the speeds away from the middle (all round, and square to an axis) over a particle's life,
		# and the box the particles are born in: for _outward
		for k in [["pathMotionSphereRadialVel", "sphere"], ["pathMotionCylinderRadialVel", "cylinder"]]:
			for nd in _path_nodes(r.get(k[0])):
				if float(nd.get("tTime", 0.0)) <= 1.0:
					x[k[1]].append([float(nd.get("tTime", 0.0)), float(nd.get("tValueMin", 0.0)), float(nd.get("tValueMax", 0.0))])
		var axis := _path_nodes(r.get("pathMotionCylinderAxis"))
		if not axis.is_empty():
			var mid := (_vec3(axis[0].get("tValueMin")) + _vec3(axis[0].get("tValueMax"))) * 0.5
			if mid.length() > 0.001:
				x.axis = mid.normalized()
		var pull := _path_nodes(r.get("pathMotionWorldAcc"))   # the first key, as the velocities
		if not pull.is_empty():
			x.fall = (_vec3(pull[0].get("tValueMin")) + _vec3(pull[0].get("tValueMax"))) * 0.5
		var born = r.get("ptEmitter")
		if born is Array and not (born as Array).is_empty() and born[0] is Dictionary:
			var ends := _path_nodes(born[0].get("pathBoxExtents"))
			if not ends.is_empty():
				x.box = [_vec3(ends[0].get("tValueMin")), _vec3(ends[0].get("tValueMax"))]
		var sa = _first_key(r.get("pathSystemAlpha", []))
		if sa != null:
			x.system_alpha = clampf((float(sa[0]) + float(sa[1])) * 0.5, 0.0, 1.0)
		var ci = _first_key(r.get("pathParticleColorIntensity", []))
		if ci != null and (ci[0] is float or ci[0] is int):
			x.brightness = (float(ci[0]) + float(ci[1])) * 0.5
		var ps: Array = r.get("pathParticleScale", [])
		if not ps.is_empty() and ps[0] is Dictionary:
			for nd in (ps[0] as Dictionary).get("ptArrayNodes", []):
				var lo = nd.get("tValueMin", 0)
				if lo is float or lo is int:
					x.scale.append([clampf(float(nd.get("tTime", 0.0)), 0.0, 1.0), (float(lo) + float(nd.get("tValueMax", lo))) * 0.5])
		for k in [["pathMotionRelativeCartesianVel", "rel_vel"], ["pathMotionRelativeCartesianAcc", "rel_acc"]]:
			var v = _first_key(r.get(k[0], []))
			if v != null and v[0] is Array and (v[0] as Array).size() >= 3:
				x[k[1]] = [Vector3(float(v[0][0]), float(v[0][1]), float(v[0][2])), Vector3(float(v[1][0]), float(v[1][1]), float(v[1][2]))]
		var av = _first_key(r.get("pathAngularVelocity", []))
		if av != null and (av[0] is float or av[0] is int):
			x.spin = maxf(absf(float(av[0])), absf(float(av[1])))
		var pa: Array = r.get("pathParticleAlpha", [])
		if not pa.is_empty() and pa[0] is Dictionary:
			for nd in (pa[0] as Dictionary).get("ptArrayNodes", []):
				var lo = nd.get("tValueMin", 0)
				var hi = nd.get("tValueMax", lo)
				if lo is float or lo is int:
					x.alpha.append([clampf(float(nd.get("tTime", 0.0)), 0.0, 1.0), (float(lo) + float(hi)) * 0.5])
	if int(d.get("material", -1)) > 0:
		var mr = JSON.parse_string(Game.storage.record_json(int(d.material)))
		if mr is Dictionary:
			x.shader = String(mr.get("tUberMaterial", {}).get("snoShaderMap", {}).get("name", "")).to_lower()
			x["order"] = IgcMat.order_of(mr)
			x["own"] = IgcMat._values(mr) if mr.has("tUberMaterial") else {}      # (laid_values.gd)
	d["extra"] = x
	return x


# A curve's first key as [min, max] (a path array's first entry, plain or under tPathData), or null.
static func _first_key(path: Array):
	if path.is_empty() or not (path[0] is Dictionary):
		return null
	var pd: Dictionary = path[0].get("tPathData", path[0])
	var nodes: Array = pd.get("ptArrayNodes", [])
	if nodes.is_empty():
		return null
	var lo = nodes[0].get("tValueMin", 0)
	return [lo, nodes[0].get("tValueMax", lo)]


static func _alpha_at(keys: Array, at: float) -> float:
	if at <= float(keys[0][0]):
		return clampf(float(keys[0][1]), 0.0, 1.0)
	for i in range(1, keys.size()):
		if at <= float(keys[i][0]):
			var a = keys[i - 1]
			var b = keys[i]
			var f := (at - float(a[0])) / maxf(float(b[0]) - float(a[0]), 1e-5)
			return clampf(lerpf(float(a[1]), float(b[1]), f), 0.0, 1.0)
	return clampf(float(keys[-1][1]), 0.0, 1.0)


# ours, see _sprite_material
var TRANSPARENT_SPRITE_ALPHA: float:
	get: return Rules.num("effects.transparent_sprite_alpha", 0.16)
# How strongly a blended (not adding) sprite shows. The record's pathParticleColorIntensity runs over
# three orders: the opening's flakes have 0.07-1 by day and 0.005-0.01 by night, its snow wisps
# 0.006-0.05; raised to at least 0.5, as before, they were thick white blobs. HYPOTHESIS: it is a
# brightness under the weather's exposure: an unlit sprite's intensity * 2^exposure, a lit one's also
# times the sun's intensity. Ours: that brightness thins the sprite instead of darkening it (a dark
# flake on a bright sky looked like soot), with these factors, floor and the light of a torch or
# lamp (PARTICLE_LAMP) where the sun gives less.
const PARTICLE_UNLIT := 15.0
const PARTICLE_LIT := 1.2
const PARTICLE_FLOOR := 0.08
const PARTICLE_LAMP := 3.5
# ours: the flakes' size (the user: finer snow)
var FLAKE_SIZE: float:
	get: return Rules.num("weather.flake_size", 0.6)
# ours, m: "fakeDoF" sprites fade in between, for the game's blur
var FAKE_DOF_NEAR: Vector2:
	get: return Vector2(Rules.num("effects.fake_dof_from", 1.0), Rules.num("effects.fake_dof_to", 5.0))
var _particle_ev := 0.0
var _particle_sun := 13.0            # the sun's intensity * 2^exposure


# The weather's light on the particles (weather.gd apply), new and already drawn.
func set_particle_light(exposure: float, sun_intensity: float) -> void:
	_particle_ev = exposure
	_particle_sun = sun_intensity * pow(2.0, exposure)
	for id in _sprite_mats:
		_light_sprite(_sprite_mats[id])


func _light_sprite(m: StandardMaterial3D) -> void:
	if not m.has_meta("base_alpha"):
		return
	var b := float(m.get_meta("brightness"))
	m.set_meta("sun", _particle_sun)
	m.set_meta("light_consts", Vector3(PARTICLE_LAMP, PARTICLE_LIT, PARTICLE_FLOOR))
	if bool(m.get_meta("lit")):
		b *= maxf(_particle_sun, PARTICLE_LAMP) * PARTICLE_LIT
	else:
		b *= pow(2.0, _particle_ev) * PARTICLE_UNLIT
	if bool(m.get_meta("solid", false)):      # darker, not thinner
		var c := clampf(b, PARTICLE_FLOOR, 1.0)
		m.albedo_color = Color(c, c, c, m.albedo_color.a)
		return
	m.albedo_color.a = float(m.get_meta("base_alpha")) * clampf(b, PARTICLE_FLOOR, 1.0)


## Whether a particle's shader (its material's snoShaderMap) only bends or blurs what is already drawn: vfx_particle_post_distortion,
## vfx_particle_post_motionBlur_uvDist. Its textures are the mask and the bending, no picture: drawn as one, the shut ways of
## the Sightless Eye's nightmare (742867) had a white sheet 10 m wide. The bending itself is not drawn yet.
static func changes_picture(shader: String) -> bool:
	return shader.contains("particle_post_")


## Whether a particle's shader draws a solid card with a hard edge (splinters, stones, leaves): the vfx_particle_gBuffer_* and
## vfx_particle_opaque_* shaders' first pass has fAlphaBlendEnable 0, fZBufferWriteEnable 1 and an alpha test greater than 128
## of 255 (the dithered one: any). 433 of the 3997 effect materials are of shaders that do not blend.
static func is_solid(shader: String) -> bool:
	return shader.containsn("particle_gbuffer_") or shader.contains("particle_opaque_")


func _sprite_material(d: Dictionary) -> StandardMaterial3D:
	var id := int(d.id)
	if _sprite_mats.has(id):
		return _sprite_mats[id]
	var sh: String = _particle_extra(d).shader
	var m := StandardMaterial3D.new()
	# ours: unshaded even for "_lit" shaders: a flat card lit by our sun came out dark grey (the
	# game lights it as a soft volume); the record's colour (near white for snow) stands as it is
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if sh.contains("_add") or sh.begins_with("particle_add") else BaseMaterial3D.BLEND_MODE_MIX
	m.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED if GroundMark.is_mark(_particle_extra(d)) and int(d.get("frames", 1)) < 2 else BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true  # without it Godot drops each particle's scale and draws the quad at full size
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_texture = ImageTexture.create_from_image(d.sprite)
	m.render_priority = int(_particle_extra(d).get("order", 0))
	# W8b: a flipbook (frame grid from the mask texture's ptFrame).
	m.particles_anim_h_frames = maxi(int(d.get("frames_x", 1)), 1)
	m.particles_anim_v_frames = maxi(int(d.get("frames_y", 1)), 1)
	m.particles_anim_loop = true
	m.albedo_color = Color(1, 1, 1) * clampf(float(d.intensity), 0.5, 1.5)
	if sh.contains("_transparent"):
		# ours: the game's transparent particle shaders thin the sprite with soft depth and noise
		# we do not draw; at full alpha a snow wisp was a white blob. 0.35 picked on the opening's
		# wisps (variants 1, 0.6, 0.35 side by side).
		m.albedo_color.a *= TRANSPARENT_SPRITE_ALPHA
	if changes_picture(sh):
		m.albedo_color.a = 0.0
	elif m.blend_mode == BaseMaterial3D.BLEND_MODE_MIX:
		m.albedo_color = Color(1, 1, 1, m.albedo_color.a)
		m.set_meta("base_alpha", m.albedo_color.a)
		m.set_meta("lit", sh.contains("_lit"))
		if is_solid(sh) and Rules.flag("effects.solid_particles", true):
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_HASH if sh.contains("_dithered") else BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = 128.0 / 255.0
			m.set_meta("solid", true)
		m.set_meta("brightness", float(_particle_extra(d).brightness))
		_light_sprite(m)
	if sh.contains("fakedof"):
		m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
		m.distance_fade_min_distance = FAKE_DOF_NEAR.x
		m.distance_fade_max_distance = FAKE_DOF_NEAR.y
	_sprite_mats[id] = m
	return m


func _terrain_mesh(t: Dictionary, colors: Dictionary = {}) -> MeshInstance3D:
	var s := {}
	while not _terrain_step(s, t, colors, FOREVER):
		pass
	return s.node


# Worker: the nodes of a plant or stone strewn over the ground (ground_clutter.gd).
func _strewn_model(app: int, look: int, l: int, tex: int) -> Node3D:
	return _model_scene(Game.glb_cached("s_%d_%d_%d_%d" % [app, look, l, tex], func(): return Game.storage.model_glb(app, l, look)), true, "%d:%d" % [app, look])


# A ground field's mesh made until `until` (Time.get_ticks_usec); `s` holds what is made so far. True
# once s.node is whole. What cannot be stopped in the middle (the normals, the tangents, the mesh) is
# begun only before `until`.
# The field is made of square pieces (rule world.ground_piece_m, ours), so that the card leaves out what lies
# beside the picture: a field was one mesh, drawn whole for a corner of it. A piece's triangles share their
# points: each had three of its own, and the card reckoned every point of the ground some six times over. The
# normals and the tangents are those of the whole field. SwGround (native) lays it at once, in a twentieth of the time;
# the script does where the library has no such class (check_ground.gd holds the two against each other).
static var ground_native := ClassDB.class_exists("SwGround")
func _terrain_step(s: Dictionary, t: Dictionary, colors: Dictionary, until: int) -> bool:
	var n: Vector2i = t.samples
	if s.is_empty() and ground_native:
		# (what is seen through is drawn in the order of the pieces' middles: it stays whole)
		var side := 0 if t.get("water", false) else maxi(1, int(Rules.num("world.ground_piece_m", 16.0) * float(t.density)))
		s.merge({"part": 10, "meshes": [], "lset": {}, "arrays": ClassDB.class_call_static("SwGround", "pieces", t, side)})
		if (s.arrays as Array).is_empty():
			s.node = MeshInstance3D.new()
			return true
	while s.get("part", 0) == 10:   # a piece at a time
		if Time.get_ticks_usec() >= until:
			return false
		var one := ArrayMesh.new()
		one.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, s.arrays[(s.meshes as Array).size()])
		s.meshes.append(one)
		if (s.meshes as Array).size() == (s.arrays as Array).size():
			s.arrays = []
			s.part = 7
	if s.is_empty():
		var raw: PackedFloat32Array = t.raw
		var verts := PackedVector3Array()
		var uvs := PackedVector2Array()
		verts.resize(n.x * n.y)
		uvs.resize(n.x * n.y)
		# a sample far out of the others' range (seen: raw 1.57e7 in FrontEnd_CharacterCreate_X1, a
		# spike kilometres high) is taken as its row neighbour's height (our own fix: what the game does
		# with it is not known)
		var sorted := raw.duplicate()
		sorted.sort()
		var lo := sorted[int(sorted.size() * 0.01)] if sorted.size() > 0 else 0.0
		var hi := sorted[int(sorted.size() * 0.99)] if sorted.size() > 0 else 0.0
		var margin := maxf(hi - lo, 1.0 / maxf(float(t.unit), 1e-6)) * 2.0
		s.merge({"part": 0, "at": 0, "verts": verts, "uvs": uvs, "least": lo - margin, "most": hi + margin, "last": 0.0})
	if s.part == 0:   # the samples' places, a row at a time
		var raw: PackedFloat32Array = t.raw
		var d := float(t.density)
		var p: Vector3 = t.position
		var rot: Quaternion = t.get("rotation", Quaternion.IDENTITY)
		var unit := float(t.unit)
		var verts: PackedVector3Array = s.verts
		var uvs: PackedVector2Array = s.uvs
		var least: float = s.least
		var most: float = s.most
		var last: float = s.last
		var j: int = s.at
		while j < n.y and Time.get_ticks_usec() < until:
			for i in n.x:
				var r := raw[j * n.x + i]
				if r > most or r < least:
					r = last
				last = r
				verts[j * n.x + i] = p + rot * Vector3(i / d, j / d, r * unit)
				uvs[j * n.x + i] = Vector2(float(i) / (n.x - 1), float(j) / (n.y - 1))
			j += 1
		s.verts = verts
		s.uvs = uvs
		s.last = last
		s.at = j
		if j < n.y:
			return false
		s.part = 1
	if s.part == 1:   # the triangles
		if Time.get_ticks_usec() >= until:
			return false
		var idx := PackedInt32Array()
		var each := maxi(1, int(Rules.num("world.ground_piece_m", 16.0) * float(t.density)))
		if t.get("water", false):
			each = maxi(n.x, n.y)   # what is seen through is drawn in the order of the pieces' middles: it stays whole
		var across := ceili(n.x / float(each))
		var pieces: Array[PackedInt32Array] = []
		for k in across * ceili(n.y / float(each)):
			pieces.append(PackedInt32Array())
		if t.has("triangles"):
			# W4e: the triangles the game draws (a building's floor keeps to its outline, the ground has
			# holes); the game's order is counter-clockwise from above, ours the other way (below)
			var tri: PackedInt32Array = t.triangles
			for k in range(0, tri.size() - 2, 3):
				var row := mini(mini(tri[k], tri[k + 1]), tri[k + 2]) / n.x
				var col := mini(mini(tri[k] % n.x, tri[k + 1] % n.x), tri[k + 2] % n.x)
				var piece := pieces[row / each * across + col / each]
				piece.append(tri[k])
				piece.append(tri[k + 2])
				piece.append(tri[k + 1])
		else:
			for j in n.y - 1:
				for i in n.x - 1:
					var a := j * n.x + i
					# clockwise seen from above (+Z), Godot's front face: the other way round the field
					# was culled from above and only its underside drew (the prologue's ground was missing)
					pieces[j / each * across + i / each].append_array([a, a + n.x, a + 1, a + 1, a + n.x, a + n.x + 1])
		var ends := []   # where each piece's triangles end
		for piece in pieces:
			if not piece.is_empty():
				idx.append_array(piece)
				ends.append(idx.size())
		if idx.is_empty():
			s.node = MeshInstance3D.new()
			return true
		s.idx = idx
		s.ends = ends
		s.at = 0
		s.st = SurfaceTool.new()
		(s.st as SurfaceTool).begin(Mesh.PRIMITIVE_TRIANGLES)
		s.part = 2
	var st: SurfaceTool = s.get("st")
	if s.part == 2:
		var idx: PackedInt32Array = s.idx
		var verts: PackedVector3Array = s.verts
		var uvs: PackedVector2Array = s.uvs
		var at: int = s.at
		while at < idx.size() and Time.get_ticks_usec() < until:
			var to := mini(at + 6000, idx.size())
			while at < to:
				var k := idx[at]
				st.set_uv(uvs[k])
				st.add_vertex(verts[k])
				at += 1
		s.at = at
		if at < idx.size():
			return false
		s.part = 3
	if s.part == 3:
		if Time.get_ticks_usec() >= until:
			return false
		st.generate_normals()
		s.part = 4
	if s.part == 4:
		if Time.get_ticks_usec() >= until:
			return false
		st.generate_tangents()   # the layers' normal maps (W4b) need them; without, the ground went dark
		s.part = 5
	if s.part == 5:
		if Time.get_ticks_usec() >= until:
			return false
		s.whole = st.commit_to_arrays()
		s.st = null
		s.meshes = []
		s.lset = {}
		s.part = 6
	while s.part == 6:   # a piece at a time
		if Time.get_ticks_usec() >= until:
			return false
		var k: int = (s.meshes as Array).size()
		var from: int = s.ends[k - 1] if k > 0 else 0
		var own := []
		own.resize(Mesh.ARRAY_MAX)
		for a in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV]:
			own[a] = s.whole[a].slice(from, s.ends[k])
		own[Mesh.ARRAY_TANGENT] = s.whole[Mesh.ARRAY_TANGENT].slice(from * 4, s.ends[k] * 4)
		var pt := SurfaceTool.new()
		pt.create_from_arrays(own)
		pt.index()
		s.meshes.append(pt.commit())
		if k + 1 == (s.ends as Array).size():
			s.whole = []
			s.part = 7
	# the layers' arrays, when the field brings a layer they lack (_terrain_material takes them)
	if not t.get("water", false) and t.has("mask") and t.has("mask_ids") and not _layer_set_whole(colors, t.get("layers", PackedInt32Array())) \
			and not (t.get("layers", PackedInt32Array()) as PackedInt32Array).is_empty() and not _layer_set_step(s.lset, colors, until):
		return false
	var look := _terrain_material(t, colors)
	for mesh in s.meshes:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = look
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # over BIG_CASTER, see _no_small_shadows
		mi.set_meta("terrain", true)   # never hidden as an occluder (_cut_begin)
		mi.layers |= 1 << (Decals.GROUND_LAYER - 1)   # W11: ground decals fall on the fields
		if s.has("node"):
			(s.node as Node).add_child(mi)   # the field's other pieces go with its first: shown, hidden and let go
			continue
		s.node = mi
		Game.made_node(mi)
		mi.add_to_group("ground_fields")
	return true


# The backdrop: only the 3D view, full size, the scene loaded at once (no list).
func _backdrop_ready() -> void:
	_full_view()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport.get_parent().mouse_filter = Control.MOUSE_FILTER_IGNORE
	if Game.is_open and Game.has_definitions:
		_load(int(backdrop.scene))
	else:
		Game.opened.connect(func(ok, _m):
			if ok and Game.has_definitions:
				_load(int(backdrop.scene)), CONNECT_ONE_SHOT)


var _backdrop_cam: Camera3D = null


# The 3D view alone, over the whole control (backdrops and --game-view).
func _full_view() -> void:
	var vpc: Control = viewport.get_parent()
	vpc.reparent(self, false)
	vpc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vpc.size_flags_horizontal = Control.SIZE_FILL
	for c in get_children():
		if c != vpc:
			c.visible = false


# Moves the backdrop's camera to another camera marker (scene space) once the scene is shown.
func backdrop_view(c: Array, fov: float) -> void:
	backdrop.camera = c
	backdrop.fov = fov
	if _backdrop_cam == null:
		return
	var q := Quaternion(c[3], c[4], c[5], c[6]).normalized()
	var fwd := q * Vector3(1, 0, 0)
	var upv := q * Vector3(0, 0, 1)
	var right := fwd.cross(upv).normalized()
	_backdrop_cam.fov = fov
	_backdrop_cam.transform = Transform3D(Basis(right, right.cross(fwd), -fwd), Vector3(c[0], c[1], c[2]))


# The camera at the backdrop's camera marker: the marker's +X is the view direction, +Z up
# (our reading: its yaw points at the scene's hero spots).
#
# The play camera from the level area's observer or the default one (see DEFAULT_OBSERVER).
func _play_camera(up: Transform3D) -> void:
	var id := DEFAULT_OBSERVER
	var here := 0      # the area's own: on top of the play camera's, so that it goes when he leaves it (prologue.gd _camera_watch)
	if level_area > 0:
		var la = JSON.parse_string(Game.storage.record_json(level_area))
		if la is Dictionary and la.get("snoObserverOverride") is Dictionary:
			here = int(la.snoObserverOverride.sno)
	var o = JSON.parse_string(Game.storage.record_json(id))
	if not (o is Dictionary and o.get("wvCameraOffsetVector") is Array):
		push_warning("no observer %d: %s" % [id, Game.storage.get_error()])
		camera.pitch = -0.95
		camera.distance = 7.0 * zoom
		return
	var v: Array = o.wvCameraOffsetVector
	# flCameraOffsetScalar is the default zoom (flMaximumCameraOffsetScalar, 1.15, the farthest the
	# player may zoom out); the user's comparison with the game's own picture: the camera stands nearer
	var off := Vector3(v[0], v[1], v[2]) * float(o.get("flCameraOffsetScalar", 1.0))
	var d := up.basis * off
	var dir := d.normalized()
	camera.yaw = atan2(dir.x, dir.z)
	camera.pitch = -asin(dir.y)
	camera.distance = d.length() * zoom
	camera.fov = rad_to_deg(float(o.get("aFOV", deg_to_rad(camera.fov))))
	camera.far = maxf(float(o.get("flZFar", camera.far)), camera.distance * 4.0)
	var la_off: Array = o.get("wvLookAtOffsetVector", [0, 0, 0])
	hero.look_offset = Vector3(la_off[0], la_off[1], la_off[2])
	hero.play_length = d.length()
	hero.observe_anew(Observers.of(o, id))
	if here > 0:
		hero.observers.claim("area", Observers.read(Game.storage, here), Observers.RANK.AREA, 0.0)
	print("play camera: observer %d%s (%s), %.1f m, fov %.1f" % [id, ", the area's %d" % here if here > 0 else "", (Game.storage.sno_info(id) as Dictionary).get("name", "?"), camera.distance, camera.fov])
func _backdrop_camera() -> void:
	_backdrop_cam = Camera3D.new()
	world.add_child(_backdrop_cam)
	_backdrop_cam.current = true
	backdrop_view(backdrop.camera, float(backdrop.get("fov", 40.0)))
	# the game's scene is dim and hazy (its weather, 1683634, is not read): our own fog and light
	var e: Environment = env_node.environment
	e.background_color = Color(0.1, 0.1, 0.1)
	e.ambient_light_color = Color(0.35, 0.33, 0.3)
	e.fog_enabled = true
	e.fog_light_color = backdrop.get("fog_color", Color(0.3, 0.33, 0.35))
	e.fog_density = float(backdrop.get("fog_density", 0.03))
	e.fog_sky_affect = 1.0
	sun.light_energy = 0.7
	if camera != null:
		camera.queue_free()
		camera = null


var _t_asked := 0       # menu backdrop timing: asked, worker start/end (ms)
var _t_work := [0, 0]


# One instance of a layout: its model placed, and listed under its fade group, condition and hide group.
# A model's copy to be put down. From the second on it is made out of the model's packed scene: a quarter of the time of
# duplicate() (40 models of the game: 0.22 ms a copy, not 0.96), the same nodes and resources.
var _packs := {}      # the model's instance id -> PackedScene; 0: copied once
func _copy_of(model: Node3D) -> Node3D:
	var id := model.get_instance_id()
	var pack = _packs.get(id)
	if pack is PackedScene:
		return (pack as PackedScene).instantiate()
	if pack == null:
		_packs[id] = 0
	elif Rules.flag("load.packed_copies", true):
		for c in model.find_children("*", "", true, false):
			c.owner = model
		pack = PackedScene.new()
		if (pack as PackedScene).pack(model) == OK:
			_packs[id] = pack
	return model.duplicate()


func _place_instance(layout: Dictionary, holder: Node3D, i: int, model: Node3D) -> Node3D:
	var node: Node3D = _copy_of(model)
	node.transform = _instance_transform(layout, i)
	holder.add_child(node)
	_register_instance(layout, i, node)
	var acts: PackedInt32Array = layout.get("instance_actors", PackedInt32Array())
	_shadows().came(node, model.has_meta("still") and not (i < acts.size() and acts[i] > 0))
	return node


# Which shadows need not be drawn (unseen_shadows.gd): made with the first thing put down.
const UnseenShadows = preload("res://viewer/unseen_shadows.gd")
var _unseen_shadows: UnseenShadows = null
func _shadows() -> UnseenShadows:
	if _unseen_shadows == null:
		_unseen_shadows = UnseenShadows.new(self)
	return _unseen_shadows


func _instance_transform(layout: Dictionary, i: int) -> Transform3D:
	var xf: PackedFloat32Array = layout.transforms
	var k := i * 10
	var q := Quaternion(xf[k + 3], xf[k + 4], xf[k + 5], xf[k + 6])
	var b := Basis(q) * Basis.from_scale(Vector3(xf[k + 7], xf[k + 8], xf[k + 9]))
	return Transform3D(b, Vector3(xf[k], xf[k + 1], xf[k + 2]))


func _register_instance(layout: Dictionary, i: int, node: Node3D) -> void:
	var fades: PackedInt32Array = layout.get("instance_fades", PackedInt32Array())
	var hides: PackedInt32Array = layout.get("instance_hides", PackedInt32Array())
	var conds: PackedInt32Array = layout.get("instance_conditions", PackedInt32Array())
	if i < fades.size() and fades[i] != 0:
		if not fade_nodes.has(fades[i]):
			fade_nodes[fades[i]] = []
		fade_nodes[fades[i]].append(node)
		# where it stands in the world (a batch's node stands at its holder's origin), and its group
		var par := node.get_parent() as Node3D
		node.set_meta("fade_at", (par.transform if par != null else Transform3D.IDENTITY) * _instance_transform(layout, i).origin)
		node.set_meta("fade_group", int(fades[i]))
	var methods: PackedInt32Array = layout.get("instance_fade_methods", PackedInt32Array())
	if i < methods.size() and (methods[i] & 0xff) == FADE_BEFORE_HIM:      # (a flag of 0x100 stands beside it on some)
		node.set_meta("fade_ahead", true)
	elif i < methods.size() and (methods[i] & 0xff) == FADE_BUILDING and (i >= fades.size() or fades[i] == 0):
		var over := node.get_parent() as Node3D
		node.set_meta("fade_at", (over.transform if over != null else Transform3D.IDENTITY) * _instance_transform(layout, i).origin)
		(fade_nodes.get_or_add(ZERO_GROUP, []) as Array).append(node)
	if i < conds.size():
		_by_condition(node, conds[i])
	var over: Dictionary = layout.get("instance_laid", {})
	if over.has(i):
		laid.add(node, over[i])
	if i < hides.size() and hides[i] != 0:
		if not hide_nodes.has(hides[i]):
			hide_nodes[hides[i]] = []
		hide_nodes[hides[i]].append(node)


# Streaming (the user, 2026-12-22: what the hero cannot reach or see yet is not read). The game's
# server sends the world by scene chunks of 96 m (PrefetchSceneMessage, PreloadSceneDataMessage); no
# distance for it stands in the data, so ours: in play the objects within STREAM_NEAR of the hero
# are read before the start; the others wait by cells of STREAM_CELL and are read (on the worker)
# and placed (a few ms a frame) once the hero comes within STREAM_NEAR of them. The camera sees some
# 25 m round the hero. Actors (people, doors) stand from the start: the quest works with them.
const STREAM_NEAR := 60.0
const STREAM_CELL := 16.0
const STREAM_SINGLE := 25.0
const STREAM_MS := 4.0
const STREAM_CELLS := 8       # cells read at a time
# ours
var URGENT_CELLS: int:
	get: return Rules.whole("load.urgent_cells", 2)
# While a chunk is read or the walk grid is made, models of what is farther than FAR_FROM from the hero, and from where
# he runs, are read FAR_STEP_MS at a time, and such a part comes only once the ground has had GROUND_SHARE_MS of the
# worker since the last (or after FAR_WAIT s, whatever the ground does; 0: no such order). Cells and actors each took
# their turn after every part of the ground: a chunk of 4.6 s stood after 13. All ours.
var FAR_FROM: float:
	get: return Rules.num("load.far_from", 30.0)
var FAR_STEP_MS: float:
	get: return Rules.num("load.far_step_ms", 60.0)
var GROUND_SHARE_MS: float:
	get: return Rules.num("load.ground_share_ms", 400.0)
var FAR_WAIT: float:
	get: return Rules.num("load.far_wait_most", 5.0)
var _ground_ms := 0.0        # what the ground has had of the worker since the last far part
var _far_gave := 0           # when (ms) that was
var _stream_cells := {}      # Vector2i -> [{key, layout, holder, i}]
var _stream_count := 0
var _stream_models := {}     # "appearance:look" -> its model (kept, for the objects still to come)
var _stream_up := Transform3D.IDENTITY
var _stream_queue := []      # what is in reach, to be placed
var _stream_reading := false
var _stream_from := 0
var _stream_t := 0.0


func _stream_later(layout: Dictionary, i: int) -> bool:
	if not play or play_at == Vector2.INF or not backdrop.is_empty():
		return false
	var acts: PackedInt32Array = layout.get("instance_actors", PackedInt32Array())
	if i < acts.size() and acts[i] > 0:
		return false
	var xf: PackedFloat32Array = layout.transforms
	var c: Dictionary = layout.chunk
	var at: Vector3 = Basis(c.rotation) * Vector3(xf[i * 10], xf[i * 10 + 1], xf[i * 10 + 2]) + c.position
	return Vector2(at.x, at.y).distance_to(play_at) > STREAM_NEAR


func _stream_wait(at: Vector3, e: Dictionary) -> void:
	var cell := Vector2i(floori(at.x / STREAM_CELL), floori(at.y / STREAM_CELL))
	if not _stream_cells.has(cell):
		_stream_cells[cell] = []
	_stream_cells[cell].append(e)
	_stream_count += 1


func _ground_first() -> bool:
	return FAR_WAIT > 0.0 and (_chunk_reading or _grid_making)


# Whether a part of what is far may be read now; _far_given when it is.
func _far_turn() -> bool:
	return not _ground_first() or _ground_ms >= GROUND_SHARE_MS or Time.get_ticks_msec() - _far_gave >= FAR_WAIT * 1000.0


func _far_given() -> void:
	_ground_ms = 0.0
	_far_gave = Time.get_ticks_msec()


# ---- whose turn the worker is ----
# The chunk and the walk grid come last in a frame, and cells and actors handed the worker to one another: of 23 s in
# which a chunk was read it had the worker for 3.5, of 26 s of a walk grid 5.4. So while the ground has work, after
# each job of a cell or of actors the next is the ground's; the two take turns for what is between its jobs; and while
# the walk grid is missing where the hero comes to (_grid_urgent), or the ground itself is there or in the picture
# (_look_urgent: he ran over nothing while objects and actors were read for 21 of 27 s), the ground alone has the worker. Ours.
var GROUND_TURNS: bool:
	get: return Rules.flag("load.ground_turns", true)
var _ground_turn := false      # cells or actors had the worker last
var _cells_last := false       # of those two it was the cells
var _grid_urgent := false      # a chunk he comes to within AHEAD_SECONDS cannot be walked yet
var _look_urgent := false      # such a one, or one the camera may see, does not stand yet
# He comes within this many seconds to ground that does not stand or cannot be walked, or some within BARE_NEAR of him does
# not stand: nobody else at all has the worker (Game.keep_for_ground), not the quest, the fight or the windows either. Ours.
var ALONE_SECONDS: float:
	get: return Rules.num("load.ground_alone_within", 8.0)
var _ground_near := false


# The walk grid has work: a build, one to begin, or a chunk to lay ahead.
func _grid_works() -> bool:
	return _grid_making or (not chunks_hold and (_ground_due == GRID_DUE or not _early_new.is_empty() or _ahead_on or _ahead_due >= 0))


# Whether the ground has work and the worker is shared out by turns.
func _ground_shares() -> bool:
	return GROUND_TURNS and (_chunk_reading or _ground_due != NOTHING_DUE or _grid_works())


# Whether cells and actors leave the worker to the ground now.
func _ground_has_turn() -> bool:
	return _ground_shares() and (_ground_turn or (_grid_urgent and _grid_works())
		or (_look_urgent and (_chunk_reading or _ground_due != NOTHING_DUE)))


# The same for the cells: those bare near the hero (BARE_NEAR) have every other job even while the ground is urgent. Without
# it 2 cells with 5 new models waited 30 s behind walk grids and the looks of two chunks. Ours.
var BARE_NEAR: float:
	get: return Rules.num("load.bare_near", 30.0)
var _bare := false             # something within BARE_NEAR waits for the worker
func _cells_have_turn() -> bool:
	return not _ground_has_turn() or (_bare and not _ground_turn)


# Whether a cell is far (FAR_FROM) and has models to read. Not while the worker reads cells: it writes _stream_models.
func _cell_far(cell: Vector2i, list: Array) -> bool:
	var p := Vector2(hero.position.x, hero.position.y)
	for q: Vector2 in [p, p + _head * LATE_AHEAD]:
		if q.clamp(Vector2(cell) * STREAM_CELL, Vector2(cell + Vector2i.ONE) * STREAM_CELL).distance_to(q) <= FAR_FROM:
			return false
	return list.any(func(e): return not _stream_models.has(e.key))


# Of the cells being read the far ones go back among those waiting when others are read with them, which would
# else be placed only after them (the models made stay). True when what is left is far.
func _stream_apart() -> bool:
	var job := _stream_job
	var lists: Dictionary = job.lists
	var far := lists.keys().filter(func(c): return _cell_far(c, lists[c]))
	if far.size() == lists.size():
		return true
	for cell in far:
		var list: Array = (lists[cell] as Array).filter(func(x): return is_instance_valid(x.holder) and not _dying.has(x.holder))
		lists.erase(cell)
		if not list.is_empty():
			_stream_cells[cell] = list + (_stream_cells.get(cell, []) as Array)
			_stream_count += list.size()
	if not far.is_empty():
		job.cells = lists.size()
		job.objects = []
		for list in lists.values():
			job.objects.append_array(list)
	return false


func _stream(delta: float) -> void:
	_side_tick(delta)
	_stream_t -= delta
	# (whether anything is due is looked up first: only then is the worker asked for, Game.busy)
	if _stream_t <= 0.0 and not _stream_cells.is_empty() and not _stream_reading and _stream_queue.is_empty() and _cells_have_turn():
		var p := Vector2(hero.position.x, hero.position.y)
		var due := []
		for cell: Vector2i in _stream_cells:
			var near := p.clamp(Vector2(cell) * STREAM_CELL, Vector2(cell + Vector2i.ONE) * STREAM_CELL)
			var d := near.distance_to(p)
			if d <= STREAM_NEAR and (not SIDE or _side_left(cell)):
				due.append([d, cell])
		var far := false
		if not due.is_empty() and _ground_first():
			var close := due.filter(func(x): return not _cell_far(x[1], _stream_cells[x[1]]))
			far = close.is_empty()
			due = close if not far else due if _far_turn() else []
		if due.is_empty():
			_stream_t = 0.2
		elif _ground_due == NOTHING_DUE and not Game.busy:
			_stream_t = 0.2
			due.sort_custom(func(x, y): return x[0] < y[0])
			# (a few at a time while the chunk or the grid before the hero waits for the worker)
			_stream_read(due.slice(0, URGENT_CELLS if _chunk_urgent or _ground_first() else STREAM_CELLS).map(func(x): return x[1]), far)
	# what the worker made goes into the world, a few ms a frame, the nearest first
	var t0 := Time.get_ticks_usec()
	var had := _stream_queue.size()
	while not _stream_queue.is_empty() and Time.get_ticks_usec() - t0 < STREAM_MS * 1000.0:
		var e: Dictionary = _stream_queue.pop_front()
		if not is_instance_valid(e.holder):
			continue
		if _stream_models.get(e.key) == null:
			continue
		if e.has("all"):
			_place_many(e)
		else:
			_roof_add(_place_instance(e.layout, e.holder, int(e.i), _stream_models[e.key]))
	if had > 0 and _stream_queue.is_empty():
		print("scenes: those in reach placed, %.1f s after they were read" % ((Time.get_ticks_msec() - _stream_from) / 1000.0))


# ---- beside the worker ----
# What stands in the cells in reach needs the game's files only for models that are not on the disk yet. So an object whose
# model is there is placed at once, and the models kept on the disk are read and made on a thread of their own (one task of
# the engine's pool at a time), while the worker is at the ground, a walk grid or a pack of monsters; what is left is the
# worker's (_side_not). All of it waited for the worker's turn before, objects of models long read as well. Ours (rule
# load.second_reader).
var SIDE: bool:
	get: return Rules.flag("load.second_reader", true)
var SIDE_MS: float:            # ours: a task begins no model after so long
	get: return Rules.num("load.second_reader_ms", 200.0)
# A model that is not on the disk yet, or whose second layers are not, is read from the game's files on that thread too, by a
# reader of its own (SwStorage.beside): near the hero such objects waited behind the walk grids, two cells with 9 new models
# for 27 s. Ours.
var SIDE_READS: bool:
	get: return Rules.flag("load.models_reader", true) and Game.storage != null and Game.storage.has_method("beside")
var _side_store = null         # that reader
var _side_of = null            # whose it is
var _side_task := -1           # the pool's task under way
var _side_job := {}            # what it works on: {keys, made, left, done}
var _side_not := {}            # models that need the game's files
var _side_lack := {}           # cell -> [how many models were known when it was looked through, the keys it lacks]
var _side_t := 0.0
var _side_told := [0, 0, 0]    # objects placed, models read, when last said


# Whether a cell has something only the worker can read.
func _side_left(cell: Vector2i) -> bool:
	var l: Array = _side_lack.get(cell, [])
	return not l.is_empty() and (l[1] as Array).any(func(k): return _side_not.has(k))


func _side_tick(delta: float) -> void:
	if _side_task >= 0 and Pool.ended(_side_task):
		Pool.take(_side_task)
		_side_task = -1
	_side_t -= delta
	# (while a stretch of the cells runs it writes _stream_models)
	if not SIDE or world == null or hero == null or _stream_job.get("on", false):
		return
	if _side_task < 0 and not _side_job.is_empty():
		_side_take()
	if _side_t > 0.0 or _stream_cells.is_empty():
		return
	_side_t = 0.1
	var p := Vector2(hero.position.x, hero.position.y)
	var due := []
	for cell: Vector2i in _stream_cells:
		var d := p.clamp(Vector2(cell) * STREAM_CELL, Vector2(cell + Vector2i.ONE) * STREAM_CELL).distance_to(p)
		if d <= STREAM_NEAR:
			due.append([d, cell])
	due.sort_custom(func(x, y): return x[0] < y[0])
	var want := {}
	_bare = false
	var t0 := Time.get_ticks_usec()
	for x in due:
		var cell: Vector2i = x[1]
		if int(_side_lack.get(cell, [-1])[0]) != _stream_models.size() or _side_lack[cell][2] != (_stream_cells[cell] as Array).size():
			if Time.get_ticks_usec() - t0 > STREAM_MS * 1000.0:
				_side_t = 0.0      # the rest in the next frame
				break
			_side_place(cell)
			if not _stream_cells.has(cell):
				continue
		for k in _side_lack[cell][1]:
			if _side_not.has(k):
				_bare = _bare or (BARE_NEAR > 0.0 and x[0] <= BARE_NEAR)
			else:
				want[k] = true
	if _side_task < 0 and _side_job.is_empty() and not want.is_empty():
		_side_go(want.keys())
	if _side_told[0] > 0 and Time.get_ticks_msec() - int(_side_told[2]) > 10000:
		print("scenes: %d objects placed without the worker, %d models read beside it" % [_side_told[0], _side_told[1]])
		_side_told = [0, 0, Time.get_ticks_msec()]


# The objects of a cell whose model is there are placed; the cell keeps the others.
func _side_place(cell: Vector2i) -> void:
	var there := []
	var rest := []
	var lack := {}
	for e in _stream_cells[cell]:
		if _stream_models.has(e.key):
			there.append(e)
		else:
			rest.append(e)
			lack[e.key] = true
	if not there.is_empty():
		if _stream_queue.is_empty():
			_stream_from = Time.get_ticks_msec()
		_stream_queue += _stream_units([there.filter(func(x): return is_instance_valid(x.holder) and not _dying.has(x.holder))])
		_stream_count -= there.size()
		_side_told[0] += there.size()
	if rest.is_empty():
		_stream_cells.erase(cell)
		_side_lack.erase(cell)
		return
	_stream_cells[cell] = rest
	_side_lack[cell] = [_stream_models.size(), lack.keys(), rest.size()]


func _side_go(keys: Array) -> void:
	var job := {"keys": keys, "made": {}, "left": [], "world": world}
	var l := lod
	var tex := tex_max if tex_max >= 0 else Game.scene_texture_size()
	var until := Time.get_ticks_usec() + int(SIDE_MS * 1000.0)
	if _side_of != Game.storage:
		_side_of = Game.storage
		_side_store = null
	if SIDE_READS and _side_store == null:
		_side_store = _side_of.beside()
	var st = _side_store if SIDE_READS else null
	_side_job = job
	_side_task = Pool.add(func():
		if st != null:
			st.set_texture_max_size(tex)      # (this thread's)
		for k: String in keys:
			if _leaving or Time.get_ticks_usec() >= until:
				break
			var scene: Node3D = _side_model(k, l, tex, st)
			if scene == null:
				job.left.append(k)
				continue
			_models_snowy += _layered_snow(scene, _model_up.basis, st)
			job.made[k] = scene
		if st != null:
			st.set_texture_max_size(0), "models")


# The pool's thread: a model, null when it is the worker's to read (or cannot be read: the worker finds that out).
func _side_model(k: String, l: int, tex: int, st) -> Node3D:
	var a := k.split(":")
	if a.size() != 2 or not _have_up:
		return null
	var key := "s_%s_%s_%d_%d" % [a[0], a[1], l, tex]
	if st != null:
		return _model_scene(Game.glb_cached(key, func(): return st.model_glb(int(a[0]), l, int(a[1])), st), false, k)
	var scene := _model_scene(Game.glb_beside(key), false, k)
	if scene != null and not _snow_known(scene):
		scene.free()
		return null
	return scene


# Main thread: what the task made. (Of a world left meanwhile: nothing.)
func _side_take() -> void:
	var job := _side_job
	_side_job = {}
	for k in job.made:
		if not is_same(job.world, world) or _stream_models.get(k) != null:
			(job.made[k] as Node).free()
		else:
			_stream_models[k] = job.made[k]
			_side_told[1] += 1
	if is_same(job.world, world):
		for k in job.left:
			_side_not[k] = true


# The view goes, or its world: the task is waited for (it ends after the model it is at).
func _side_end() -> void:
	if _side_task >= 0:
		Pool.take(_side_task)
		_side_task = -1
	for m in (_side_job.get("made", {}) as Dictionary).values():
		m.free()
	_side_job = {}
	_side_not = {}
	_side_lack = {}
	_bare = false


# What the cells hold, for placing: the objects of one model in a cell together as one MultiMesh (a node
# each took some 0.5 ms, and thousands come into reach at once), apart by fade group, condition and
# cutscene hide group; what has a skeleton, one by one.
func _stream_units(cells: Array) -> Array:
	var out := []
	for list: Array in cells:
		var groups := {}
		for e in list:
			if not is_instance_valid(e.holder):
				continue   # its chunk was left behind meanwhile
			var model: Node3D = _stream_models.get(e.key)
			if model == null:
				continue
			var i := int(e.i)
			if not model.has_meta("still"):
				out.append(e)
				continue
			# together only what comes and goes together
			var g := "%s@%d" % [e.key, (e.holder as Node).get_instance_id()]
			for k in ["instance_fades", "instance_fade_methods", "instance_hides", "instance_conditions"]:
				var v: PackedInt32Array = e.layout.get(k, PackedInt32Array())
				g += ":%d" % (v[i] if i < v.size() else 0)
			if (e.layout.get("instance_laid", {}) as Dictionary).has(i):
				g += ":%d" % hash(LaidValues.drawn(e.layout.instance_laid[i]))
			if not groups.has(g):
				groups[g] = {"key": e.key, "holder": e.holder, "layout": e.layout, "i": i, "all": []}
				out.append(groups[g])
			(groups[g].all as Array).append(_instance_transform(e.layout, i))
	return out


const HERO_COVER := 2.0   # metres; a smaller mesh does not hide the hero
func _place_many(e: Dictionary) -> void:
	var model: Node3D = _stream_models[e.key]
	var all: Array = e.all
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or not mi.visible:
			continue
		var own := mi.transform
		var up_node := mi.get_parent()
		while up_node != null and up_node != model and up_node is Node3D:
			own = (up_node as Node3D).transform * own
			up_node = up_node.get_parent()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mi.mesh
		mm.use_custom_data = Plants.bends(mi.mesh)      # (how far each is pushed aside)
		mm.instance_count = all.size()
		var places := []
		for k in all.size():
			places.append(all[k] * own)
			mm.set_instance_transform(k, places[k])
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.cast_shadow = mi.cast_shadow
		node.material_override = mi.material_override
		(e.holder as Node3D).add_child(node)
		_register_instance(e.layout, int(e.i), node)
		if mm.use_custom_data:
			plants.came(node, places)
		_shadows().came_many(node, places)
		if places.any(func(at: Transform3D): return (at.basis.get_scale() * mi.get_aabb().size)[(at.basis.get_scale() * mi.get_aabb().size).max_axis_index()] >= HERO_COVER):
			node.set_meta("places", places)
			if not _roof_cells.is_empty():
				_roof_add_many(node, world.global_transform.affine_inverse())


func _is_still(model: Node3D) -> bool:
	return model.find_children("*", "Skeleton3D", true, false).is_empty() and model.find_children("*", "AnimationPlayer", true, false).is_empty()


# The nearest cells: their models not read yet are read, on the worker.
func _stream_read(cells: Array, far := false) -> void:
	var l := lod
	var tex := tex_max if tex_max >= 0 else Game.scene_texture_size()
	var t0 := Time.get_ticks_msec()
	var todo := []
	var lists := {}
	for cell in cells:
		todo.append_array(_stream_cells[cell])
		lists[cell] = _stream_cells[cell]
	_stream_job = {"cells": cells.size(), "objects": todo, "lists": lists, "lod": l, "tex": tex, "t0": t0, "read": 0, "jobs": 0, "on": false, "idle": 0}
	_stream_reading = _stream_stretch(far)
	if _stream_reading:
		for cell in cells:
			_stream_cells.erase(cell)
		_stream_count -= todo.size()
	else:
		_stream_job = {}


# The cells' new models are read a stretch at a time, as a chunk is (_chunk_stretch): 196 models not
# met before took the worker 9.9 s in one piece, and the walk grid before the hero waited for them.
var _stream_job := {}
func _stream_stretch(far := false) -> bool:
	if not Game.worker_free():
		return false
	var job := _stream_job
	var models := _stream_models   # touched by the worker alone while a stretch runs
	var ms := FAR_STEP_MS if far else CHUNK_STEP_MS if _chunk_urgent or _ground_first() else GO_ON_MS
	job.on = Game.run(func():
		var until := Time.get_ticks_usec() + int(ms * 1000.0)
		Game.storage.set_texture_max_size(int(job.tex))
		var want := {}
		for e in job.objects:
			if not models.has(e.key):
				want[e.key] = true
		var had := models.size()
		var whole := _models_read(want.keys(), int(job.lod), int(job.tex), models, false, until)
		job.read += models.size() - had
		if whole:
			Game.save_flags()
		Game.storage.set_texture_max_size(0)
		return whole,
		func(whole):
			job.on = false
			job.idle = 0
			job.jobs += 1
			_ground_turn = true
			_cells_last = true
			if not whole or not is_same(job, _stream_job):
				return
			_stream_job = {}
			_stream_reading = false
			# (without those of a chunk let go meanwhile)
			_stream_queue += _stream_units((job.lists as Dictionary).values().map(func(list): return (list as Array).filter(func(x): return is_instance_valid(x.holder) and not _dying.has(x.holder))))
			_stream_from = Time.get_ticks_msec()
			print("scenes: %d cells in reach: %d objects as %d, %d new models, %d ms in %d jobs; %d objects wait" % [job.cells, (job.objects as Array).size(), _stream_queue.size(), job.read, Time.get_ticks_msec() - int(job.t0), job.jobs, _stream_count]))
	if job.on and far:
		_far_given()
	return job.on


# Every frame: the cells' read goes on when its turn comes.
func _stream_tick() -> void:
	if _stream_job.is_empty() or _stream_job.on or _ground_due != NOTHING_DUE:
		return
	if not Game.worker_free():
		_stream_job.idle = GRID_GAP
		return
	_stream_job.idle += 1
	if int(_stream_job.idle) > GRID_GAP and _cells_have_turn():
		var far := _ground_first() and _stream_apart()
		if not far or _far_turn():
			_stream_stretch(far)


# ---- the world by chunks (the user, 2026-12-23: the world is read and let go as the hero comes
# near and moves away; later in the game almost every way is open) ----
# A world is a grid of scene chunks (world 69068: 1220 of 96 m). In play only those near the hero
# stand. Ours (no distances for it stand in the data): the chunks whose square lies within
# CHUNK_FIRST m of the hero are read before the start; one within CHUNK_NEAR is read on the worker
# (its layout, pictures, ground, actors and the walk grid with it) and added; one past CHUNK_FAR is
# let go: its nodes, its objects waiting in cells, and the models, meshes and textures nothing else
# uses. The walk grid is built again beside the one in use for the chunks that stand (_grid_again).
# The world's layers (a subzone's marker sets, in world space) are not per chunk: they stay.
# ours; the camera sees some 25 m round the hero
var CHUNK_FIRST: float:
	get: return Rules.num("world.chunk_first", 48.0)
# ours; past STREAM_NEAR, so the objects in reach have their chunk
var CHUNK_NEAR: float:
	get: return Rules.num("world.chunk_near", 72.0)
# ours
var CHUNK_FAR: float:
	get: return Rules.num("world.chunk_far", 90.0)
# ours: of those within CHUNK_NEAR only the ones he comes this near to as he goes now, or that the camera may see
# (_chunk_wanted): most of the chunks that stood were beside and behind him
var CHUNK_SIDE: float:
	get: return Rules.num("world.chunk_side", 48.0)
# ours: with more chunks than CHUNK_MOST standing (0: no such limit) those not wanted that he moves away from go
# before CHUNK_FAR, the farthest first, once they are CHUNK_SPARE past CHUNK_SIDE
var CHUNK_MOST: int:
	get: return Rules.whole("world.chunks_most", 5)
var CHUNK_SPARE: float:
	get: return Rules.num("world.chunk_spare", 6.0)
# ours, s: one let go by that limit and wanted again within this time was let go too soon: from then on it stays to CHUNK_FAR
var CHUNK_BACK: float:
	get: return Rules.num("world.chunk_back_seconds", 120.0)
# ours: seconds between looks at the chunks
var CHUNK_TICK: float:
	get: return Rules.num("world.chunk_tick", 0.5)
const CHUNK_SIZE := 96.0      # the game's scene grid, for a world of one chunk (else from the chunks' places)
signal chunks_changed          # a chunk came or went (the HUD's map)
signal grid_changed            # the walk grid is another: more chunks can be walked (hero.gd's far targets)
var world_chunks := []         # every chunk of the world in play: {scene, position, rotation, index, rect}
var chunk_size := CHUNK_SIZE
var _chunks := {}              # index -> {"holder": Node3D, "layout": Dictionary}: the chunks that stand
var _chunk_reading := false
var _chunk_bad := {}           # index -> true: unreadable, not asked for again
var _chunk_t := 0.0
var _chunks_let_go := false    # models to let go and the grid to build again, once the worker is free
var _colors := {}              # the load's pictures (terrain layers, decals): chunks to come add theirs
var _amb_clips := {}           # marker actor -> its clips, as read
var _always_keys := {}         # models not of a chunk (the world's layers', the hero's, those put down in play): never let go
var _always_acts := {}         # the same of actors' clips
var _always_layouts := []      # the world's layers themselves: their pictures stay


# The world's grid: the least step between two chunks' places along x or y.
func _chunk_step(chunks: Array) -> float:
	var best := INF
	for axis in 2:
		var v := {}
		for c in chunks:
			v[snappedf((c.position as Vector3)[axis], 0.01)] = true
		var k := v.keys()
		k.sort()
		for i in range(1, k.size()):
			if k[i] - k[i - 1] > 0.5:
				best = minf(best, k[i] - k[i - 1])
	return best if best < INF else CHUNK_SIZE


# A chunk's square on the ground (its corner at its place, turned with it).
func _chunk_rect(c: Dictionary) -> Rect2:
	var b := Basis(c.rotation)
	var o: Vector3 = c.position
	var r := Rect2(Vector2(o.x, o.y), Vector2.ZERO)
	for k in [Vector3(chunk_size, 0, 0), Vector3(0, chunk_size, 0), Vector3(chunk_size, chunk_size, 0)]:
		var q: Vector3 = o + b * k
		r = r.expand(Vector2(q.x, q.y))
	return r


# What a chunk's things take up on the ground: its square, and where the scene's record (aabbBounds: the middle and the half
# sizes, in the scene's own space) says they go `from` metres and more beyond it, as far as they go. 201 of Sanctuary's 1220
# do by 24 m and more: the ramp to the Temple of Courage is S28_W08's, whose square ends 40 m before it, and the hero went
# below the ramp, as that chunk was not asked for.
static func chunk_reach(c: Dictionary, side: float, bounds: Array, from: float) -> Rect2:
	var lo := Vector2.ZERO
	var hi := Vector2(side, side)
	if bounds.size() == 4:
		for k in 2:
			if -float(bounds[k]) >= from:
				lo[k] = bounds[k]
			if float(bounds[k + 2]) - side >= from:
				hi[k] = bounds[k + 2]
	var b := Basis(c.rotation)
	var o: Vector3 = c.position
	var first := o + b * Vector3(lo.x, lo.y, 0)
	var r := Rect2(Vector2(first.x, first.y), Vector2.ZERO)
	for q in [Vector3(hi.x, lo.y, 0), Vector3(lo.x, hi.y, 0), Vector3(hi.x, hi.y, 0)]:
		var at: Vector3 = o + b * q
		r = r.expand(Vector2(at.x, at.y))
	return r


# The bounds of a world's scenes on the ground: scene -> [x, y, x, y], the least and the most, in the scene's own space.
# Kept: 1220 records take 8 s.
func _chunk_bounds(world: int) -> Dictionary:
	return Game.kept_as("bounds1_%d" % world, "", func():
		var out := {}
		for c in world_chunks:
			var id := int(c.scene)
			if out.has(id):
				continue
			var rec = JSON.parse_string(Game.storage.record_json(id))
			var box = rec.get("aabbBounds") if rec is Dictionary else null
			if box is Dictionary and box.get("wp") is Array and box.get("wvExt") is Array:
				out[id] = [box.wp[0] - box.wvExt[0], box.wp[1] - box.wvExt[1], box.wp[0] + box.wvExt[0], box.wp[1] + box.wvExt[1]]
		return out)


func _chunk_dist(c: Dictionary, p: Vector2) -> float:
	var r: Rect2 = c.get("reach", c.rect)
	return p.clamp(r.position, r.end).distance_to(p)


# The chunks that may lie within CHUNK_NEAR of `p`, by their places in world_chunks; who asks measures each. Gathered anew
# once he is NEAR_SPARE m from where they were: gone through all of a world's in every frame, the ground's look took 9 ms of
# each while he stood in Caldeum, and the others that go through them up to 60 ms at once.
const NEAR_SPARE := 16.0       # ours, m
var _near_of = null
var _near_key := []
var _near_at := Vector2.INF
var _near_list := []
func _chunks_near(p: Vector2) -> Array:
	var near := CHUNK_NEAR
	if not is_same(_near_of, world_chunks) or _near_key != [near, world_chunks.size()] or not _near_at.is_finite() or p.distance_to(_near_at) > NEAR_SPARE:
		_near_of = world_chunks
		_near_key = [near, world_chunks.size()]
		_near_at = p
		_near_list = range(world_chunks.size()).filter(func(i): return _chunk_dist(world_chunks[i], p) <= near + NEAR_SPARE)
	return _near_list


# Whether the ground under `p` (scene space) belongs to a chunk (one of them, where one reaches over another) that does not stand yet, or is not in
# the walk grid yet (hero.gd: a target there is walked towards, and asked for again with the next grid).
func chunk_missing_at(p: Vector3) -> bool:
	for i in world_chunks.size():
		if (world_chunks[i].get("reach", world_chunks[i].rect) as Rect2).has_point(Vector2(p.x, p.y)) and not _chunk_bad.has(i) and not _grid_under(i):
			return true
	return false


# While a cutscene plays (set by who plays it, prologue.gd) the chunks stay as they are: the
# cutscene moves the hero about its own places, and the play world's chunks were let go and others
# read after him, then read again at its end.
var chunks_hold := false
var _check_models_on_worker := false
var _check_keep_chunks := false
var _check_keep_models := false
# Where the hero goes, looked at every CHUNK_TICK: a chunk he comes to within AHEAD_SECONDS that does
# not stand yet, or is not in the walk grid yet, has the worker before the others (_chunk_urgent).
# ours: a run of 72 m (CHUNK_NEAR) at 4.5 m/s takes 16 s, a chunk with its grid some 8 s of them
var AHEAD_SECONDS: float:
	get: return Rules.num("load.ahead_seconds", 12.0)
const HEAD_MOST := 30.0        # ours, m/s: faster is no run but a jump to another place
const HEAD_EDGE := 4.0         # ours, m: this near a chunk he is at its edge
var _head := Vector2.ZERO      # m/s
var _head_at := Vector2.INF
var _head_t := 0.0
var _chunk_urgent := false     # read by the worker's stretches too


func _heading(delta: float) -> void:
	_head_t += delta
	if _head_t < CHUNK_TICK:
		return
	var p := Vector2(hero.position.x, hero.position.y)
	_head = (p - _head_at) / _head_t if _head_at != Vector2.INF else Vector2.ZERO
	_head_at = p
	_head_t = 0.0
	if _head.length() > HEAD_MOST:
		_head = Vector2.ZERO
	# he stands and waits for the ground of a far target (hero.gd far_target): towards it
	if _head.length() < 0.5 and hero.far_target != Vector3.INF:
		var on: Vector3 = hero.far_ahead if hero.far_ahead != Vector3.INF else hero.far_target
		_head = (Vector2(on.x, on.y) - p).normalized() * float(hero.speed)
	var urgent := false
	for i in _chunks_near(p):
		var waits: bool = _grid_new.has(i) or _grid_building.has(i) if _chunks.has(i) else not _chunk_bad.has(i)
		if waits and _chunk_dist(world_chunks[i], p) <= CHUNK_NEAR and _arrival(world_chunks[i], p) < AHEAD_SECONDS:
			urgent = true
			break
	_chunk_urgent = urgent
	_ahead_look(p)


# In how many seconds the hero comes to the chunk as he goes now; AHEAD_SECONDS and the metres to it
# when he does not within them.
func _arrival(c: Dictionary, p: Vector2) -> float:
	for k in 9:
		var t := AHEAD_SECONDS * k / 9.0
		if _chunk_dist(c, p + _head * t) <= HEAD_EDGE:
			return t
	return AHEAD_SECONDS + _chunk_dist(c, p)


func _chunk_stream(delta: float) -> void:
	if world_chunks.is_empty():
		return
	_chunks_dying()
	if chunks_hold:
		_chunk_urgent = false
		_grid_urgent = false
		_look_urgent = false
		_ahead_due = -1
		_ground_due = NOTHING_DUE
		return
	_heading(delta)
	var p := Vector2(hero.position.x, hero.position.y)
	_chunk_far_look(delta, p)
	# (between two reads of a chunk and with no job on the worker: nothing under way names them)
	if _chunks_let_go and not _chunk_reading and Game.worker_free() and _ground_task < 0:
		_models_let_go()
	if _early_grid(p) or _ahead_grid():
		return
	_chunk_t -= delta
	if _chunk_reading or _grid_making:
		_ground_due = NOTHING_DUE
		return
	if _chunk_t <= 0.0:
		_chunk_t = CHUNK_TICK
		_ground_due = _ground_next(p)
	if _ground_due == NOTHING_DUE:
		return
	if not Game.worker_free():
		Game.wanted = true
		return
	var what := _ground_due
	_ground_due = NOTHING_DUE
	if what == GRID_DUE:
		_grid_again()
	elif not _chunks.has(what):
		_chunk_read(what)


# What the ground needs next: a chunk (its index), the walk grid (GRID_DUE) or nothing. It has the worker as
# soon as that is free, before the objects of the cells: asked only at the ticks, a chunk the hero ran to
# began 7 s late, as the cells' reads happened to hold the worker at each of them.
const NOTHING_DUE := -1
const GRID_DUE := -2
var _ground_due := NOTHING_DUE
func _ground_next(p: Vector2) -> int:
	var best := -1
	var best_t := INF
	var reader := GROUND_READER
	for i in _chunks_near(p):
		var d := _chunk_dist(world_chunks[i], p)
		# (with the ground's reader the rest of a chunk comes once its ground is there)
		if not _chunks.has(i) and d <= CHUNK_NEAR and not _chunk_bad.has(i) and _chunk_wanted(i, p) and (_grounds.has(i) or not reader):
			var t := _arrival(world_chunks[i], p)
			if t < best_t:
				best = i
				best_t = t
	# Which first, the walk grid or the next chunk: what the hero comes to first.
	var unwalked := INF   # until he comes to a chunk that stands and is not in the grid
	for i in _grid_new:
		if _chunks.has(i):
			unwalked = minf(unwalked, _arrival(world_chunks[i], p))
	if _grid_stale and (best < 0 or unwalked <= best_t):
		return GRID_DUE
	return best if best >= 0 else NOTHING_DUE


# The chunks out of reach go also while others are read or the walk grid is made (neither holds
# anything of theirs: the reads take copies, the grid its own list), one a look; and the read of one
# he has turned from is given up. Kept until all reads were done, eight stood where five were in reach.
var _far_t := 0.0
func _chunk_far_look(delta: float, p: Vector2) -> void:
	_far_t -= delta
	if _far_t > 0.0:
		return
	_far_t = CHUNK_TICK
	if _chunk_reading and not _chunk_job.is_empty() and not _chunk_job.on and _chunk_dist(world_chunks[_chunk_job.index], p) > CHUNK_FAR:
		print("scenes: chunk %d is out of reach again, its read is given up" % int(_chunk_job.chunk.scene))
		_chunk_let_be()
		_chunks_let_go = true   # the pictures it had read
	for i in _early_asked.keys():
		if _chunk_dist(world_chunks[i], p) > CHUNK_FAR:
			_early_asked.erase(i)
			_early_there.erase(i)
			_early_new.erase(i)
	if _check_keep_chunks:
		return
	for i in _chunks:
		if _chunk_dist(world_chunks[i], p) > CHUNK_FAR and not _chunk_seen(i):
			_chunk_back.erase(i)
			_chunk_free(i)
			return
	if CHUNK_MOST <= 0 or _chunks.size() <= CHUNK_MOST:
		return
	var out := -1
	var out_d := CHUNK_SIDE + CHUNK_SPARE
	for i in _chunks:
		var d := _chunk_dist(world_chunks[i], p)
		if d > out_d and not _chunk_back.has(i) and _chunk_dist(world_chunks[i], p + _head) >= d and not _chunk_wanted(i, p) and not _chunk_seen(i):
			out = i
			out_d = d
	if out >= 0:
		print("scenes: more than %d chunks stand: the farthest behind goes, %.0f m from the hero" % [CHUNK_MOST, out_d])
		_chunk_early[out] = Time.get_ticks_msec()
		_chunk_free(out)


var _chunk_early := {}   # chunk -> when (ms) the limit let it go
var _chunk_back := {}    # those he came back to soon: the limit leaves them


# Whether a chunk within CHUNK_NEAR is to stand (CHUNK_SIDE).
func _chunk_wanted(i: int, p: Vector2) -> bool:
	if _chunk_dist(world_chunks[i], p) > CHUNK_NEAR:
		return false
	for k in 9:
		if _chunk_dist(world_chunks[i], p + _head * (AHEAD_SECONDS * k / 8.0)) <= CHUNK_SIDE:
			return true
	return _chunk_seen(i)


# Whether the camera's view may hold something of a chunk: its square, as deep and as high as its objects stand,
# and SEEN_DEEP and SEEN_HIGH more (ours: the ground under them, what they are high). One that does not stand is
# taken to be as deep and as high as those that do.
const SEEN_DEEP := 5.0
const SEEN_HIGH := 25.0
func _chunk_seen(i: int) -> bool:
	if not (camera is Camera3D) or not (camera as Camera3D).is_inside_tree() or world == null:
		return false
	var low := INF
	var high := -INF
	for k in ([i] if _chunks.has(i) else _chunks.keys()):
		var b := _chunk_box(k)
		low = minf(low, b.position.z)
		high = maxf(high, b.end.z)
	if low > high:
		return false
	var r: Rect2 = world_chunks[i].get("reach", world_chunks[i].rect)
	var box: AABB = world.global_transform * AABB(Vector3(r.position.x, r.position.y, low), Vector3(r.size.x, r.size.y, high - low))
	for plane: Plane in (camera as Camera3D).get_frustum():
		# (the planes look outwards: the whole box beyond one of them is out of the view)
		if plane.is_point_over(box.get_support(-plane.normal)):
			return false
	return true


# The square of a chunk that stands, with its heights.
func _chunk_box(i: int) -> AABB:
	var e: Dictionary = _chunks[i]
	if not e.has("box"):
		var low := INF
		var high := -INF
		var xf: PackedFloat32Array = (e.layout as Dictionary).get("transforms", PackedFloat32Array())
		for k in range(2, xf.size(), 10):
			low = minf(low, xf[k])
			high = maxf(high, xf[k])
		if low > high:
			low = 0.0
			high = 0.0
		var r: Rect2 = world_chunks[i].get("reach", world_chunks[i].rect)
		var z: float = (e.holder as Node3D).position.z
		e["box"] = AABB(Vector3(r.position.x, r.position.y, z + low - SEEN_DEEP), Vector3(r.size.x, r.size.y, high - low + SEEN_DEEP + SEEN_HIGH))
	return e.box


# On the worker: the chunk's layout, pictures and ground (its actors come after it, _late_tick; its other
# objects wait in their cells). Then, on the main thread, its nodes; the walk grid after it. The read
# took 2 to 3.6 s in one piece, and all else read in play waited: it is made of parts, done for about
# CHUNK_STEP_MS at a time. When somebody asked for the worker meanwhile (Game.wanted) it is left free
# after such a stretch for GRID_GAP frames, else the next follows at once (GO_ON).
# ours
var CHUNK_STEP_MS: float:
	get: return Rules.num("load.chunk_step_ms", 100.0)
var _chunk_job := {}   # the read under way: {index, chunk, parts, layout, models, keys, amb, ...}


func _chunk_read(index: int) -> void:
	if _chunk_early.has(index):
		if Time.get_ticks_msec() - int(_chunk_early[index]) < CHUNK_BACK * 1000.0:
			_chunk_back[index] = true
			print("scenes: chunk %d is read again %.0f s after the limit let it go: it stays now" % [int(world_chunks[index].scene), (Time.get_ticks_msec() - int(_chunk_early[index])) / 1000.0])
		_chunk_early.erase(index)
	_chunk_job = {"index": index, "chunk": world_chunks[index], "lod": lod, "tex": tex_max if tex_max >= 0 else Game.scene_texture_size(),
		"t0": Time.get_ticks_msec(), "colors": _rest_colors(),   # touched by the worker alone while _chunk_reading
		"devices_known": devices.known() if devices != null else {}, "known": {}, "layout": {}, "models": {}, "keys": {}, "error": "",
		"parts": [], "on": false, "idle": 0, "turns": 0, "steps": 0, "ms": 0.0, "longest": 0.0, "longest_in": ""}
	if _grounds.has(index):
		var job := _chunk_job
		job.layout = _grounds[index].layout
		job.made = _grounds[index].nodes
		job.parts.append(["layout handed over", func(_until):
			job.parts.append_array(_chunk_parts_rest(job))
			return true])
	else:
		_chunk_job.parts.append_array(_chunk_parts_first(_chunk_job))
	_chunk_reading = _chunk_stretch()
	if not _chunk_reading:
		_chunk_job = {}


# Every frame: the read under way goes on when its turn comes.
func _chunk_tick() -> void:
	if _early_making and _grid_making:   # a grid with a part from the disk: a fifth of a second, then the look goes on
		return
	if not _chunk_reading or _chunk_job.is_empty() or _chunk_job.on:
		return
	if not Game.worker_free():
		_chunk_job.idle = GRID_GAP   # somebody has the turn left for them: the read goes on after it
		return
	_chunk_job.idle += 1
	if int(_chunk_job.idle) > (mini(GRID_GAP, 1) if _look_urgent and GROUND_TURNS else GRID_GAP):
		_chunk_stretch()


# The next parts of the read, on the worker; false when it is taken. A part is [its name, a
# func(until)]: it gives false when it stopped at `until` (Time.get_ticks_usec) and is to be called again.
func _chunk_stretch() -> bool:
	if not Game.worker_free():
		return false
	var job := _chunk_job
	var ms := CHUNK_STEP_MS
	var go_on := GO_ON
	var most_ms := GO_ON_MS
	job.known = _stream_models.duplicate()   # with the models other reads brought meanwhile
	var had_ms: float = job.ms
	job.on = Game.run(func():
		Game.storage.set_texture_max_size(int(job.tex))
		var began := Time.get_ticks_usec()
		while true:
			var t := Time.get_ticks_usec()
			var until := t + int(ms * 1000.0)
			var most := 0
			var most_in := ""
			while not (job.parts as Array).is_empty() and Time.get_ticks_usec() < until:
				var part: Array = job.parts.pop_front()
				var tp := Time.get_ticks_usec()
				if part[1].call(until) == false:
					job.parts.push_front(part)
				Game.prof("chunk worker: " + String(part[0]), tp)
				if Time.get_ticks_usec() - tp > most:
					most = Time.get_ticks_usec() - tp
					most_in = part[0]
			var took := (Time.get_ticks_usec() - t) / 1000.0
			job.steps += 1
			job.ms += took
			if took > job.longest:
				job.longest = took
				job.longest_in = most_in
			if (job.parts as Array).is_empty() or (Game.wanted and not _chunk_urgent) or not go_on or Time.get_ticks_usec() - began > most_ms * 1000.0:
				break
		Game.storage.set_texture_max_size(0)
		return true,
		func(_r):
			job.on = false
			job.idle = 0
			job.turns += 1
			_ground_ms += job.ms - had_ms
			if job.has("dropped"):
				_chunk_drop(job)
			elif (job.parts as Array).is_empty():
				_chunk_job = {}
				_chunk_place(job))
	if job.on:
		_ground_turn = false
	return job.on


# The read under way will not go on (its worker's stretch, if any, has ended).
func _chunk_let_be() -> void:
	_chunk_job["dropped"] = true
	_chunk_drop(_chunk_job)
	_chunk_job = {}
	_chunk_reading = false


# What is read of a chunk that will not stand.
func _chunk_drop(job: Dictionary) -> void:
	for m in (job.models as Dictionary).values() + ((job.layout as Dictionary).get("terrain_nodes", []) as Array):
		if m != null and is_instance_valid(m):
			m.free()
	job.models = {}
	job.layout = {}
	job.parts = []


func _chunk_parts_first(job: Dictionary) -> Array:
	var scene := int(job.chunk.scene)
	return [
		["layout", func(until: int): return Game.storage.scene_layout_step(scene, maxf(1.0, (until - Time.get_ticks_usec()) / 1000.0))],
		["layout handed over", func(_until):
			var layout: Dictionary = Game.storage.scene_layout(scene)
			if layout.is_empty():
				job.error = str(Game.storage.get_error())
				return true
			layout["chunk"] = job.chunk
			job.layout = layout
			job.parts.append_array(_chunk_parts_rest(job))
			return true]]


# Worker: the parts that follow once the layout is known.
func _chunk_parts_rest(job: Dictionary) -> Array:
	var layout: Dictionary = job.layout
	var colors: Dictionary = job.colors
	var l: int = job.lod
	var tex: int = job.tex
	var out := []
	# the pictures: a decal's material or a ground layer at a time (_read_pictures)
	for k in ["decals", "decals_made"]:
		if not colors.has(k):
			colors[k] = {}
	var seen := {}
	for m in layout.get("markers", []):
		var id := int(m.sno)
		if int(m.get("group", -1)) != Decals.MATERIAL_GROUP or seen.has(id):
			continue
		seen[id] = true
		if not Decals.has(layout, id, colors.decals, colors.decals_made):
			var one := {"markers": (layout.markers as Array).filter(func(x): return int(x.sno) == id and int(x.get("group", -1)) == Decals.MATERIAL_GROUP)}
			out.append(["decal pictures", func(_until):
				Decals.read(Game.storage, one, colors.decals, colors.decals_made)
				Decals.textures(one, colors.decals, colors.decals_made)
				return true])
	seen = {}
	var there: Array = job.get("made", [])      # what the ground's reader made
	for t in (layout.get("terrains", []) if there.is_empty() else []):
		for m in t.layers:
			if not colors.has(m) and not seen.has(m):
				seen[m] = true
				out.append(["terrain layer pictures", func(_until):
					_read_layer(int(m), colors, tex)
					return true])
	# the ground
	var nodes := []
	nodes.resize((layout.get("terrains", []) as Array).size())      # each in its field's place, in whatever order they come
	layout["terrain_nodes"] = nodes
	for k in nodes.size():
		var t: Dictionary = layout.terrains[k]
		if k < there.size() and there[k] != null:      # (_chunk_place puts it in)
			continue
		var field := {}
		out.append(["ground fields", func(until: int):
			if not _terrain_step(field, t, colors, until):
				return false
			nodes[k] = field.node
			return true])
	layout["strewn"] = []
	for t in layout.get("terrains", []):
		out.append(["strewn grass", func(_until):
			layout.strewn.append(GroundClutter.nodes(t, Game.storage, _strewn_model.bind(l, tex)))
			return true])
	if Decals.PATCHES:
		out.append(["decals laid", func(_until):
			Decals.lay(layout, Game.storage)
			return true])
	# the chunk's own mesh; its actors come after it (_late_tick)
	out.append(["models named", func(_until):
		var ia: PackedInt32Array = layout.instances
		var il: PackedInt32Array = layout.looks
		for k in ia.size():
			job.keys["%d:%d" % [ia[k], il[k]]] = true
		var own := int(layout.appearance)
		var key := "%d:0" % own
		if own > 0:
			job.keys[key] = true
			if not job.known.has(key):
				job.models[key] = _model_scene(Game.glb_cached("s_%d_0_%d_%d" % [own, l, tex], func(): return Game.storage.model_glb(own, l, 0)), true, key)
		layout["keys"] = job.keys
		return true])
	out.append(["walk mask", func(_until):
		if not job.chunk.get("mask_ahead", false):   # (_ahead_stretch has read it from the same layout)
			_walk_masks([job.chunk], [layout])
		Game.save_flags()
		return true])
	# area_sound.gd: the chunk's level areas, audio volumes, emitters and ground surfaces
	var sound := AreaSound.read_parts(Game.storage, [layout])
	layout["area_sound"] = sound[0]
	for part: Callable in sound[1]:
		out.append(["area sound", func(_until):
			part.call()
			return true])
	out.append(["area sound", func(_until):
		sound[0].chunks[0]["foliage"] = FoliageSound.read(Game.storage, layout, Game.kept_var)
		return true])
	out.append(["devices", func(_until):
		layout["devices"] = Devices.read(Game.storage, [layout], -1, job.get("devices_known", {}))
		return true])
	return out


# Main thread: a chunk whole read gets its nodes.
func _chunk_place(job: Dictionary) -> void:
	var index: int = job.index
	var c: Dictionary = job.chunk
	var colors := _colors
	var t0: int = job.t0
	var r := [job.layout, job.models, job.error]
	_chunk_reading = false
	var layout: Dictionary = r[0]
	if layout.is_empty() or world == null:
		_chunk_bad[index] = true
		print("scenes: chunk %d cannot be read: %s" % [int(c.scene), r[2]])
		return
	if _grounds.has(index):
		var g: Dictionary = _grounds[index]
		_grounds.erase(index)
		for k in (g.nodes as Array).size():
			if g.nodes[k] != null:
				if g.nodes[k].get_parent() != null:
					g.nodes[k].get_parent().remove_child(g.nodes[k])
				layout.terrain_nodes[k] = g.nodes[k]
		if g.handed:
			layout["holder"] = g.holder      # its objects stand under it
		else:
			g.holder.queue_free()
	_conditions_ahead(layout)
	if area_sound != null and is_instance_valid(area_sound) and layout.has("area_sound"):
		area_sound.add(layout.area_sound)
	if devices != null and layout.has("devices"):
		devices.add(layout.devices)
	var t1 := Time.get_ticks_msec()
	for k in r[1]:
		if _stream_models.get(k) == null:
			_stream_models[k] = r[1][k]
		elif r[1][k] != null:
			r[1][k].free()
	var st := _new_stats()
	_build_layout(layout, _stream_models, colors, st, true, false, true)
	_layer_sets_join(colors)
	var tq := Time.get_ticks_usec()
	_ambient_add(st.amb)
	_bodies_add(st.bodies)
	_late_add(st.late)
	Game.prof("scene main: marker actors", tq)
	_early_there.erase(index)
	_early_new.erase(index)
	if not _grid_has.has(index):
		_grid_new[index] = true
		_grid_stale = true   # the walk grid next (_grid_again): the ground is seen before it is walked
	print("scenes: chunk %s came into reach: read in %d ms (%.0f of them on the worker in %d stretches and %d jobs, the longest stretch %.0f ms: %s), placed in %d ms, %d objects wait in cells; %d chunks stand" % [
		String(layout.get("name", "")), t1 - t0, job.ms, job.steps, job.turns, job.longest, job.longest_in, Time.get_ticks_msec() - t1, _stream_count, _chunks.size()])
	print("scenes: the worker's other jobs since its read began: %s" % Game.jobs_told(t0, ["_chunk_stretch"]))
	print("scenes: asked for the worker first: %s" % Game.askers_told())
	Game.prof_dump("chunk ")
	Game.prof_dump("scene ")
	Game.prof_dump("models: ")
	_vat_scan = true
	chunks_changed.emit()


# ---- world layers put down in play ----

## The world's layers (marker sets) `sets` not in the scene yet: read on the worker by parts, as a chunk without ground,
## and put down; their actors come by nearness (_late_tick), their obstacles with the next walk grid. A quest that goes on
## in the loaded world names layers of its own (the cathedral's people, quest 454718).
func add_layers(sets: Array) -> void:
	var fresh := PackedInt32Array()
	for ms in sets:
		if int(ms) > 0 and not (int(ms) in layer_sets):
			layer_sets.append(int(ms))
			fresh.append(int(ms))
	if fresh.is_empty() or world == null:
		return
	var here := world
	var t0 := Time.get_ticks_msec()
	var job := {"chunk": {"scene": -1, "position": Vector3.ZERO, "rotation": Quaternion.IDENTITY}, "lod": lod,
		"tex": tex_max if tex_max >= 0 else Game.scene_texture_size(), "colors": _rest_colors(), "devices_known": devices.known() if devices != null else {}, "known": _stream_models.duplicate(),
		"layout": {}, "models": {}, "keys": {}, "error": "", "parts": [], "spawn": []}
	job.parts.append(["layers' layout", func(_until):
		var layout: Dictionary = Game.storage.marker_sets_layout(fresh)
		if layout.is_empty():
			job.error = str(Game.storage.get_error())
			return true
		Game.storage.nav_more_layers(fresh)
		layout["chunk"] = job.chunk
		layout["world_layers"] = true
		job.layout = layout
		job.parts.append_array(_chunk_parts_rest(job).filter(func(part): return part[0] != "walk mask"))
		job.parts.append(["layers' spawners", func(_u):
			job.spawn = _spawner_actors(Array(fresh))
			return true])
		return true])
	while not (job.parts as Array).is_empty():
		var turn := {"ended": false}
		Game.run_soon(self, func():
			Game.storage.set_texture_max_size(int(job.tex))
			var until := Time.get_ticks_usec() + int(CHUNK_STEP_MS * 1000.0)
			while not (job.parts as Array).is_empty() and Time.get_ticks_usec() < until:
				var part: Array = job.parts.pop_front()
				if part[1].call(until) == false:
					job.parts.push_front(part)
			Game.storage.set_texture_max_size(0)
			return true,
			func(_r): turn.ended = true)
		while not turn.ended:
			await get_tree().process_frame
	while _chunk_reading or not Game.worker_free():   # the pictures' list is the worker's while a chunk is read
		await get_tree().process_frame
	if (job.layout as Dictionary).is_empty() or world == null or world != here:
		print("scenes: %d layers of the world are not put down: %s" % [fresh.size(), job.error if job.error != "" else "the world went"])
		_chunk_drop(job)
		return
	var layout: Dictionary = job.layout
	_conditions_ahead(layout)
	if area_sound != null and is_instance_valid(area_sound) and layout.has("area_sound"):
		area_sound.add(layout.area_sound)
	if devices != null and layout.has("devices"):
		devices.add(layout.devices)
	for k in job.models:
		if _stream_models.get(k) == null:
			_stream_models[k] = job.models[k]
		elif job.models[k] != null:
			job.models[k].free()
	_layer_keeps(layout)
	var st := _new_stats()
	_build_layout(layout, _stream_models, _colors, st, true, false, true)
	_layer_sets_join(_colors)
	_ambient_add(st.amb)
	_bodies_add(st.bodies)
	_late_add(st.late)
	_vat_scan = true
	grid_blockers_changed()
	spawn_ahead = job.spawn
	warm_spawners()
	print("scenes: %d layers of the world put down in play in %d ms: %d objects, %d actors to come" % [fresh.size(), Time.get_ticks_msec() - t0, st.total, st.late.size()])


# ---- the actors of a chunk come after its ground ----
# A chunk stands and is walked before its actors' models and clips are read: with them it took up to 17 s
# (8.4 s of models nobody had met before), and the hero stood at its edge. Then they come by kinds, the
# nearest to him or to where he runs first. While the ground needs the worker only those within LATE_WITHIN
# are read, taking turns with it. The same at the start of play, for the scenes' actors farther than that
# (_later_actors), and the world's layers' whom the quest does not name. All of it ours.
# When all that is left of the ground is the walk grid and he comes to none of it soon (he stands), the
# far ones take turns with it: they waited for the whole of it, 8 of the 13 s until the last one stood.
var LATE_WITHIN: float:
	get: return Rules.num("load.actors_first_within", 45.0)
const LATE_AHEAD := 4.0        # s: he is looked for also where he will be then
const LATE_LOOK := 0.25        # s between looks when none is due
var LATE_FREE_MB: float:       # with less of the computer's memory free the far ones wait
	get: return Rules.num("load.far_actors_free_mb", 700.0)
# No actor farther than this is read, but those of the quest: the world's layers name 3159 kinds of them round one hero, and their
# clips (2.5 MB each) took 1 GB of memory a minute, till the game lay in the swap file and the leaving of a world took 41 s.
var LATE_REACH: float:         # 0: no bound
	get: return Rules.num("load.actors_within", 160.0)
const LATE_ROOM := 24.0        # ours, m: so much farther they are put down when their kind is read
var _late_short := false       # they wait for that (told once)
var _late := []                # [{key, holder, layout, all: [instance], acts: {}, at: [Vector2]}]
var _late_job := {}            # what the worker reads: {on, units, models, amb}
var _late_queue := []          # [unit, instance]: read, to be placed
var _late_t := 0.0
var _late_idle := 0
var _late_gave := false        # the turn is the ground's
var _late_fight = null         # the worker's reader of fights, its records kept
var _late_task := -1           # the pool's task that makes the animations of those read
var _late_made := {}           # the job it makes them for


func _late_add(list: Array) -> void:
	var by := {}
	var units := []
	for e in list:
		# (by actor too: a village's people share one unseen body, 118 of them were one job of 17.7 s)
		# (looked up by its three parts in turn: a text made of them for each of 2,400 was a third of the time)
		var of_holder = by.get(e.holder)
		if of_holder == null:
			of_holder = {}
			by[e.holder] = of_holder
		var of_key = of_holder.get(e.key)
		if of_key == null:
			of_key = {}
			of_holder[e.key] = of_key
		var actor := int(e.actor)
		var u = of_key.get(actor)
		if u == null:
			u = {"key": e.key, "holder": e.holder, "layout": e.layout, "all": [], "acts": {actor: true}, "at": []}
			of_key[actor] = u
			units.append(u)
		u.all.append(int(e.i))
		u.at.append(Vector2(e.at.x, e.at.y))
	# Those with nothing left to read need no turn of the worker: put down from the next frame on, the nearest first, a few
	# ms a frame (_late_put). All of a chunk's at once, 2,400 in Hell, held the picture for 2 to 3 s.
	var ready := []
	for u: Dictionary in units:
		if hero == null or not _stream_models.has(u.key) or not (no_ambient or (u.acts as Dictionary).keys().all(func(a): return _amb_clips.has(a))):
			_late.append(u)
			continue
		var where := {}
		for n in u.all.size():
			where[u.all[n]] = u.at[n]
		var p := Vector2(hero.position.x, hero.position.y)
		for i in _late_part(u):
			ready.append([p.distance_squared_to(where[i]), ready.size(), u, i])
	ready.sort()      # (by the distance, then by the number, which no two share: the rest is not compared)
	for x in ready:
		_late_queue.append([x[2], x[3]])


func _late_stands(u: Dictionary) -> bool:
	return is_instance_valid(u.holder) and not _dying.has(u.holder)


func _late_near(u: Dictionary, p: Vector2, ahead: Vector2) -> float:
	var d := INF
	for q: Vector2 in u.at:
		d = minf(d, minf(q.distance_squared_to(p), q.distance_squared_to(ahead)))
	return sqrt(d)


# Whether a kind of actor is read without waiting for the ground: near the hero, or the quest's (shown by its phase
# now, or standing where it waits for a talk or an interaction, quest_runner.gd).
const SPOT_NEAR := 3.0         # ours, m
func _late_close(u: Dictionary, d: float) -> bool:
	if d <= FAR_FROM:
		return true
	var conds: PackedInt32Array = u.layout.get("instance_conditions", PackedInt32Array())
	for i in u.all:
		if i < conds.size() and conds[i] > 0 and _cond_known.get(conds[i], true):
			return true
	return _late_named(u)


# Whether the quest waits at `q` for a talk or a use.
func _late_spot(q: Vector2) -> bool:
	return hero.talk_spots.any(func(s: Vector3): return q.distance_to(Vector2(s.x, s.y)) <= SPOT_NEAR)


# Whether it waits anywhere in the square that holds all of `at`: one look for them all.
func _late_spot_in(at: Array) -> bool:
	if (hero.talk_spots as Array).is_empty():
		return false
	var low: Vector2 = at[0]
	var high := low
	for q: Vector2 in at:
		low = low.min(q)
		high = high.max(q)
	var room := Rect2(low, high - low).grow(SPOT_NEAR + 0.1)
	return hero.talk_spots.any(func(s: Vector3): return room.has_point(Vector2(s.x, s.y)))


# Whether one of `u` stands at such a place, looked up once for the places as they are.
# A kind out of reach is not looked at again (`asleep`) till the hero, or the point ahead of him, has gone as far as it
# lay from the reach: a look at all of the 4900 that wait held the picture for 0.1 to 0.2 s, up to a hundred times in a
# walk of 150 s. Other places, or another reach, wake them all (_spots_no).
var _spots_hash := 0
var _spots_no := 0
var _late_way := 0.0           # m, he or that point, at the looks so far
var _late_from := [Vector2.ZERO, Vector2.ZERO]
func _late_spots() -> void:
	var h: int = [hero.talk_spots, LATE_REACH, LATE_WITHIN].hash()
	if h != _spots_hash or _spots_no == 0:
		_spots_hash = h
		_spots_no += 1


func _late_named(u: Dictionary) -> bool:
	if int(u.get("spots_no", 0)) != _spots_no or _spots_no == 0:
		u["spots_no"] = _spots_no
		u["spot"] = u.at.any(_late_spot)
	return u.spot


# The instances of `u` that are put down now; the others wait in a unit of their own till he comes near.
func _late_part(u: Dictionary) -> Array:
	if LATE_REACH <= 0.0 or hero == null or (u.at as Array).size() != (u.all as Array).size():
		return u.all
	var p := Vector2(hero.position.x, hero.position.y)
	var ahead := p + _head * LATE_AHEAD
	var now := []
	var reach := (LATE_REACH + LATE_ROOM) * (LATE_REACH + LATE_ROOM)
	var spots: bool = u.at.size() > 0 and _late_spot_in(u.at)
	var rest := {"key": u.key, "holder": u.holder, "layout": u.layout, "all": [], "acts": u.acts, "at": []}
	for n in u.all.size():
		var q: Vector2 = u.at[n]
		if q.distance_squared_to(p) <= reach or q.distance_squared_to(ahead) <= reach or spots and _late_spot(q):
			now.append(u.all[n])
		else:
			rest.all.append(u.all[n])
			rest.at.append(q)
	if not rest.all.is_empty():
		_late.append(rest)
	return now


# Those beside the hero who have waited too long for the worker (it is looked for in the frames, and while a world's layers were read
# others were there first for 67 s: the second of the two foes of small quest 870308 came after the hero had gone): they are read as
# soon as its job in flight ends, before the others' turn.
var _late_since := 0           # ms: since then none of those to come has been read
func _late_turn() -> void:
	if _late.is_empty():
		_late_since = Time.get_ticks_msec()
		return
	var waited := Time.get_ticks_msec() - _late_since
	if not is_inside_tree() or hero == null or not is_instance_valid(hero) or not _late_job.is_empty() or _late_task >= 0 or not Game.worker_free() \
			or waited < Rules.num("load.near_actors_wait", 3.0) * 1000.0:
		return
	_late_since = Time.get_ticks_msec()
	var p := Vector2(hero.position.x, hero.position.y)
	var due := []
	for u in _late:
		if _late_stands(u):
			var d := _late_near(u, p, p)
			if d <= FAR_FROM:
				due.append([d, u])
	if due.is_empty():
		return
	due.sort_custom(func(x, y): return x[0] < y[0])
	print("scenes: %d kinds of actors within %.0f m had waited %d ms for the worker: read before the others" % [due.size(), FAR_FROM, waited])
	_late_read(due.map(func(x): return x[1]), GO_ON_MS)


func _late_tick(delta: float) -> void:
	if _late_task >= 0 and Pool.ended(_late_task):
		Pool.take(_late_task)
		_late_task = -1
		var made := _late_made
		_late_made = {}
		_late_take(made)
	_late_put()
	if _late.is_empty() or not _late_job.is_empty() or _late_task >= 0:
		return
	if not Game.worker_free():
		_late_idle = GRID_GAP
		_late_gave = false
		return
	_late_t -= delta
	_late_idle += 1
	var ground := _ground_due != NOTHING_DUE or _chunk_reading or _grid_making
	if _late_t > 0.0 or _late_idle <= GRID_GAP or _ground_due != NOTHING_DUE or (_late_gave and ground) or _ground_has_turn():
		return
	var pressing := _chunk_reading or (_grid_making and _chunk_urgent)
	var short := float(OS.get_memory_info().get("free", INF)) < LATE_FREE_MB * 1048576.0
	if short != _late_short:
		_late_short = short
		print("scenes: the far actors %s" % ("wait: little memory is free" if short else "come again: there is memory free"))
	var p := Vector2(hero.position.x, hero.position.y)
	var ahead := p + _head * LATE_AHEAD
	var due := []
	var close := []
	var first := _ground_first()
	var gone := false
	_late_spots()
	_late_way += maxf(p.distance_to(_late_from[0]), ahead.distance_to(_late_from[1]))
	_late_from = [p, ahead]
	# (the rules asked once: with thousands that wait they were most of a look of 0.1 to 0.2 s)
	var reach := LATE_REACH
	var within := LATE_WITHIN
	var others := not (short or (pressing and not first))   # (the ground's share keeps the far ones back)
	for u in _late:
		if not is_instance_valid(u.holder) or _dying.has(u.holder):
			gone = true
			continue
		if float(u.get("asleep", -1.0)) > _late_way and u.spots_no == _spots_no:
			continue
		var d := _late_near(u, p, ahead)
		var near := reach <= 0.0 or d <= reach or _late_named(u)
		if not near and d > within:
			u["asleep"] = _late_way + d - maxf(reach, within)
			continue
		if first and near and _late_close(u, d):
			close.append([d, u])
		elif d <= within or near and others:
			due.append([d, u])
	if gone:
		_late = _late.filter(_late_stands)
	if due.is_empty() and close.is_empty():
		_late_t = LATE_LOOK
		return
	var far := first and close.is_empty()
	if far and not _far_turn():
		_late_t = 0.1
		return
	if not close.is_empty():
		due = close
	due.sort_custom(func(x, y): return x[0] < y[0])
	_late_read(due.map(func(x): return x[1]), FAR_STEP_MS if far else CHUNK_STEP_MS if pressing else GO_ON_MS)
	if far and not _late_job.is_empty():
		_far_given()
	_late_gave = true


# The worker reads as many of `units` as go into `ms`, one at the least. Their clips are made animations of beside it
# (load.second_reader): that needs nothing of the game's files and took 9 of the 20 s in which a chunk's ground waited
# for the worker behind a village's people.
func _late_read(units: Array, ms: float) -> void:
	var l := lod
	var tex := tex_max if tex_max >= 0 else Game.scene_texture_size()
	var known := _stream_models.duplicate()
	var amb_known := _amb_clips.duplicate()
	var quiet := no_ambient
	var beside := Rules.flag("load.second_reader", true)
	var job := {"units": [], "models": {}, "amb": {}, "dressed": []}
	var started := Game.run(func():
		var until := Time.get_ticks_usec() + int(ms * 1000.0)
		Game.storage.set_texture_max_size(tex)
		for u in units:
			_note_beside(u.layout)
			var tp := Time.get_ticks_usec()
			if not known.has(u.key) and not job.models.has(u.key):
				var a: PackedStringArray = String(u.key).split(":")
				var app := int(a[0])
				var look := int(a[1])
				job.models[u.key] = _model_scene(Game.glb_cached("s_%d_%d_%d_%d" % [app, look, l, tex], func(): return Game.storage.model_glb(app, l, look)), true, String(u.key))
				Game.prof("chunk worker: actors' models", tp)
			tp = Time.get_ticks_usec()
			if not quiet:
				if _late_fight == null:
					_late_fight = Combat.new(Game.storage)
				for act in u.acts:
					_read_ambient_one(int(act), _late_fight, {}, amb_known, job.amb, l, tex)
				job.dressed.append([u.layout, _people_dressed(u.layout, u.all, l, tex)])
				if not beside:
					_anims_ahead(job.amb)
				Game.prof("chunk worker: actors", tp)
			job.units.append(u)
			if Time.get_ticks_usec() >= until:
				break
		Game.storage.set_texture_max_size(0)
		return true,
		func(_r):
			_late_idle = 0
			_ground_turn = true
			_cells_last = false
			if beside and not (job.amb as Dictionary).is_empty() and is_same(job, _late_job) and world != null:
				_late_made = job
				_late_task = Pool.add(_anims_ahead.bind(job.amb))
				return
			_late_take(job))
	if started:
		_late_job = job
		_late_since = Time.get_ticks_msec()


# Main thread: what was read for them, to be placed.
func _late_take(job: Dictionary) -> void:
	if not is_same(job, _late_job) or world == null:
		_late_drop(job)
		return
	_late_job = {}
	for k in job.models:
		if _stream_models.get(k) == null:
			_stream_models[k] = job.models[k]
		elif job.models[k] != null:
			job.models[k].free()
	_clips_take(job.amb)
	for d in job.dressed:
		if not (d[1] as Dictionary).is_empty():
			(d[0] as Dictionary).get_or_add("dressed", {}).merge(d[1], true)
	# (taken out in one go: erase() compares an actor's entry with all of thousands, for each of hundreds read)
	for u in job.units:
		u["read"] = true
	if not (job.units as Array).is_empty():
		_late = _late.filter(func(u): return not u.has("read"))
	for u in job.units:
		if not _late_stands(u):
			_chunks_let_go = true   # its chunk went meanwhile: what was read for it goes too
			continue
		for i in _late_part(u):
			_late_queue.append([u, i])
	if _late.is_empty():
		print("scenes: the last actors of the chunks that stand are read")
		Game.prof_dump("chunk ")


# The view goes: the task is waited for (it ends after the actor it is at).
func _late_end() -> void:
	if _late_task >= 0:
		Pool.take(_late_task)
		_late_task = -1
	if not is_same(_late_made, _late_job):
		_late_drop(_late_made)   # of a world left meanwhile
	_late_made = {}


func _late_drop(job: Dictionary) -> void:
	for m in (job.get("models", {}) as Dictionary).values():
		if m != null and is_instance_valid(m):
			m.free()


# Clips read with a chunk's actors, and their sounds.
func _clips_take(amb: Dictionary) -> void:
	for a in amb:
		_amb_clips[a] = amb[a]
		if area_sound != null and is_instance_valid(area_sound) and (amb[a] as Dictionary).has("clip_streams"):
			print("scenes: actor %d's clip sounds read with the chunk: %s, %d new" % [int(a), String(amb[a].get("clip_streams_note", "")), area_sound.take_streams(amb[a].clip_streams)])
		if clip_sound != null and is_instance_valid(clip_sound) and (amb[a] as Dictionary).has("clip_sound"):
			clip_sound.take(int(a), amb[a].clip_sound)


# Those read are placed, "load.actors_put_ms" ms a frame (ours), a few at a time with their coming to life: that is the larger
# part, 1.5 to 2 ms each with a skeleton and clips.
const PUT_AT_ONCE := 3
func _late_put() -> void:
	if _late_queue.is_empty():
		return
	var until := Time.get_ticks_usec() + int(Rules.num("load.actors_put_ms", 6.0) * 1000.0)
	while true:
		var st := _new_stats()
		for n in mini(PUT_AT_ONCE, _late_queue.size()):
			var e: Array = _late_queue.pop_front()
			var u: Dictionary = e[0]
			var model = _stream_models.get(u.key)
			if model != null and _late_stands(u):
				_roof_add(_place_actor(u.layout, u.holder, int(e[1]), model, st))
		_ambient_add(st.amb)
		_bodies_add(st.bodies)
		if _late_queue.is_empty() or Time.get_ticks_usec() >= until:
			break
	if _late_queue.is_empty():
		_vat_scan = true


# An actor's node, and its entry for ambient.gd or bodies.gd (`st`, _new_stats).
func _place_actor(layout: Dictionary, holder: Node3D, i: int, model: Node3D, st: Dictionary) -> Node3D:
	var node := _place_instance(layout, holder, i, model)
	var act: int = layout.instance_actors[i]
	if layout.get("world_layers", false):
		var o: Vector3 = holder.transform * node.position
		_layer_stood.append({"node": node, "key": "%d:%d" % [layout.instances[i], layout.looks[i]], "layout": layout, "holder": holder, "i": i, "actor": act, "at": Vector2(o.x, o.y)})
	if not Hanging.of(act).is_empty():
		if _hanging == null or not is_instance_valid(_hanging):
			_hanging = Hanging.new()
			_hanging.middle_of = func(): return hero.global_position if hero != null and is_instance_valid(hero) and hero.is_inside_tree() else get_viewport().get_camera_3d().global_position
			world.add_child(_hanging)
		_hanging.add(node, act, not (_amb_clips.get(act, {}) as Dictionary).has("cloth"))
	if _amb_clips.has(act):
		var ac: Dictionary = _amb_clips[act]
		if ac.has("body"):
			if int(ac.app) == layout.instances[i]:
				st.bodies.append({"node": node, "holder": holder, "body": ac, "actor": act})
		elif not ac.is_empty() and int(ac.app) == layout.instances[i]:
			var own: Dictionary = (layout.get("dressed", {}) as Dictionary).get(i, {})
			st.amb.append({"node": node, "holder": holder, "clips": ac if own.is_empty() else ac.merged(own, true), "actor": act,
				"open": i in (layout.get("instances_open", PackedInt32Array()) as PackedInt32Array),
				"team": int((layout.get("instance_teams", {}) as Dictionary).get(i, -1))})
	return node


# Those of the world's layers stand under one holder that never goes, and stayed for good once he had been near: farther than
# LAYER_FAR they go, and wait to be read again like those he has not come to yet (_late). Not one that somebody has a use for.
var LAYER_FAR: float:          # ours, m; 0: they stay
	get: return Rules.num("load.actors_gone_beyond", 240.0)
const LAYER_LOOK := 0.25       # ours, s between two looks,
const LAYER_LOOKED := 200      # over so many of them,
const LAYER_GO := 12           # of whom so many go at once
# What an entry of ambient.gd has while a quest, a follower's way, a fight or the save holds on to him
const LAYER_HELD := ["put", "leading", "held", "opened", "opening", "stands_open", "peace", "parley", "stance_peace", "with_hero", "ally", "errand",
	"trail", "trail_to", "throw_late", "breaking", "apart", "summoned_by", "crossing", "side_sleeps", "life_floor", "kept"]
var _layer_stood := []         # [{node, key, layout, holder, i, actor, at: Vector2}]
var _layer_next := 0
var _layer_t := 0.0
var _layer_went := 0           # gone since the models were last looked through
var _layer_sweep := false

func _layer_tick(delta: float) -> void:
	_layer_t -= delta
	if _layer_t > 0.0 or hero == null:
		return
	_layer_t = LAYER_LOOK
	if _layer_sweep and _sweeping.is_empty() and _dying.is_empty():
		_layer_sweep = false
		_sweep_begin()
	if LATE_REACH <= 0.0 or LAYER_FAR <= 0.0 or _layer_stood.is_empty():
		return
	var beyond := maxf(LAYER_FAR, LATE_REACH + 2.0 * LATE_ROOM)      # (never one that would be read again at once)
	var p := Vector2(hero.position.x, hero.position.y)
	var ahead := p + _head * LATE_AHEAD
	var go := {}      # node's id -> [its place in the list]
	var gone := []
	for n in mini(LAYER_LOOKED, _layer_stood.size()):
		if _layer_next >= _layer_stood.size():
			_layer_next = 0
			if _layer_went > 0:      # once round: their models and clips
				print("scenes: %d actors of the world's layers left behind, %d stand" % [_layer_went, _layer_stood.size()])
				_layer_went = 0
				_chunks_let_go = true
		var s: Dictionary = _layer_stood[_layer_next]
		if not is_instance_valid(s.node):      # freed by another (a follower whose phases are over): he does not come again
			gone.append(_layer_next)
		elif minf(s.at.distance_to(p), s.at.distance_to(ahead)) > beyond and not quest_actors.has(s.actor) and not _late_spot(s.at) \
				and not quest_places.any(func(q): return q.distance_to(s.at) <= SPOT_NEAR):
			go[(s.node as Node).get_instance_id()] = _layer_next
			if go.size() >= LAYER_GO:
				_layer_next += 1
				break
		_layer_next += 1
	if not go.is_empty() and ambient != null and is_instance_valid(ambient):
		for a: Dictionary in ambient.actors:
			if not is_instance_valid(a.get("node")):
				continue
			var id: int = (a.node as Node).get_instance_id()
			if go.has(id):
				if _layer_held(a, p, beyond):
					go.erase(id)
				else:
					a["left_behind"] = true
	if not go.is_empty():
		var waits := []
		for id in go:
			var s: Dictionary = _layer_stood[go[id]]
			waits.append({"key": s.key, "layout": s.layout, "holder": s.holder, "i": s.i, "actor": s.actor, "at": Vector3(s.at.x, s.at.y, 0.0)})
			gone.append(go[id])
			if bodies != null and is_instance_valid(bodies):
				bodies.drop_node(s.node, s.at)
		if ambient != null and is_instance_valid(ambient):
			ambient.drop_left()
		for id in go:
			var node = _layer_stood[go[id]].node
			if is_instance_valid(node):      # (a body's; the actors' went with their entries)
				node.free()
		_late_add(waits)
		_layer_went += waits.size()
		_layer_sweep = true
		_cut_changed = true
	gone.sort()
	for k in range(gone.size() - 1, -1, -1):
		_layer_stood.remove_at(gone[k])


func _layer_held(a: Dictionary, p: Vector2, beyond: float) -> bool:
	for k in LAYER_HELD:
		if a.has(k) and not (a[k] is bool and not a[k]):
			return true
	if a.has("fight") and a.fight is Dictionary and a.fight.get("state", "") in ["chase", "swing", "hit"] and not a.get("dead", false):
		return true
	if devices != null and devices.handles(a):
		return true
	var at: Vector3 = (a.node as Node3D).position
	var home: Vector3 = a.get("home", at)
	return Vector2(at.x, at.y).distance_to(p) <= beyond or (not a.get("dead", false) and at.distance_to(home) > 2.0 * AmbientScript.WANDER)


# At the start of play: the scene's actors farther than LATE_WITHIN from the hero, instance -> true. The world's layers'
# too (rule load.layers_later): the 119 layers of quest 526162 lie over the whole of Scosglen, and all who stand in them
# were read under the loading picture. Those the quest names stay with the start: its actors, and who stands at its markers.
var quest_actors := {}         # actor -> true (prologue.gd _quest_needs)
var quest_places := []         # [Vector2]
func _later_actors(layout: Dictionary) -> Dictionary:
	var out := {}
	var layers: bool = layout.get("world_layers", false)
	if not play or play_at == Vector2.INF or not backdrop.is_empty() or (layers and not Rules.flag("load.layers_later", true)):
		return out
	var acts: PackedInt32Array = layout.get("instance_actors", PackedInt32Array())
	var xf: PackedFloat32Array = layout.transforms
	var c: Dictionary = layout.chunk
	var b := Basis(c.rotation)
	for i in acts.size():
		if acts[i] > 0:
			var at: Vector3 = b * Vector3(xf[i * 10], xf[i * 10 + 1], xf[i * 10 + 2]) + c.position
			var p := Vector2(at.x, at.y)
			if p.distance_to(play_at) > LATE_WITHIN and not (layers and (quest_actors.has(acts[i]) \
					or quest_places.any(func(q): return p.distance_to(q) <= SPOT_NEAR))):
				out[i] = true
	if layers:
		print("scenes: of the world's layers' %d actors %d come after the start; the quest names %d actors and %d places" % [Array(acts).filter(func(a): return a > 0).size(), out.size(), quest_actors.size(), quest_places.size()])
	return out


# A chunk left behind: its nodes go, with what waited for it and what was listed of it.
func _chunk_free(index: int) -> void:
	var e: Dictionary = _chunks[index]
	_chunks.erase(index)
	var holder: Node3D = e.holder
	holder.remove_meta("scene_name")   # no longer a tile of the HUD's map
	if ambient != null:
		ambient.drop_holder(holder)
	if bodies != null and is_instance_valid(bodies):
		bodies.drop_holder(holder)
	_objects_let_go(holder)
	fade_volumes = fade_volumes.filter(func(v): return v.get("holder") != holder)
	_cut_changed = true
	_inside_volumes = []
	_chunks_let_go = true
	# The walk grid keeps its columns until it is next built, for a chunk that comes: built again for
	# this alone it held the chunk before the hero up by 8 s. The hero is CHUNK_FAR from them.
	_grid_new.erase(index)
	_grid_stale = not _grid_new.is_empty()
	print("scenes: chunk %s left behind; %d chunks stand" % [String((e.layout as Dictionary).get("name", "")), _chunks.size()])
	chunks_changed.emit()


# The objects under `holder`, those that stand and those that wait, go, and it with them.
func _objects_let_go(holder: Node3D) -> void:
	for cell in _stream_cells.keys():
		var list: Array = _stream_cells[cell]
		var keep := list.filter(func(x): return x.holder != holder)
		_stream_count -= list.size() - keep.size()
		if keep.is_empty():
			_stream_cells.erase(cell)
		else:
			_stream_cells[cell] = keep
	_stream_queue = _stream_queue.filter(func(x): return x.holder != holder)
	# its nodes go a few ms a frame (_chunks_dying): freeing thousands at once held a frame for 0.5 s
	holder.visible = false
	_dying.append(holder)


var _dying := []   # the holders of chunks left behind, their children still to free
func _chunks_dying() -> void:
	var t0 := Time.get_ticks_usec()
	if _dying.is_empty():
		_sweep(t0 + int(STREAM_MS * 1000.0))
		while not _models_dying.is_empty() and Time.get_ticks_usec() - t0 < STREAM_MS * 1000.0:
			_models_dying.pop_back().free()
		while not _clips_dying.is_empty() and Time.get_ticks_usec() - t0 < STREAM_MS * 1000.0:
			_clips_dying.pop_back()
		return
	var holder: Node3D = _dying[0]
	while holder.get_child_count() > 0 and Time.get_ticks_usec() - t0 < STREAM_MS * 1000.0:
		holder.get_child(holder.get_child_count() - 1).free()
	if holder.get_child_count() > 0:
		return
	holder.free()
	_dying.pop_front()
	for k in _roof_hidden.keys():
		if not is_instance_valid(_roof_hidden[k].node):
			_roof_hidden.erase(k)
	_sweep_begin()


func _sweep_begin() -> void:
	_sweeping = []
	for reg in [fade_nodes, hide_nodes, cond_nodes, _fade_out, _roof_cells]:
		for k in reg:
			_sweeping.append([reg, k])


# The lists of what stands in the world are cleared of a chunk's nodes that are gone, a few a frame (all
# at once took 40 to 50 ms); until then who reads them asks whether a node is there still.
var _sweeping := []   # [the dictionary, its key]
func _sweep(until: int) -> void:
	while not _sweeping.is_empty() and Time.get_ticks_usec() < until:
		var x: Array = _sweeping.pop_back()
		var reg: Dictionary = x[0]
		if not reg.has(x[1]):
			continue
		if is_same(reg, _roof_cells):
			var keep: Array = (reg[x[1]] as Array).filter(func(e): return is_instance_valid(e.node))
			if keep.is_empty():
				reg.erase(x[1])
			else:
				reg[x[1]] = keep
		elif is_same(reg, _fade_out):
			for id in (reg[x[1]] as Dictionary).keys():
				if not is_instance_valid(reg[x[1]][id]):
					(reg[x[1]] as Dictionary).erase(id)
		else:
			reg[x[1]] = (reg[x[1]] as Array).filter(func(n): return is_instance_valid(n))


# The walk grid built again (on the worker, beside the one in use) for the chunks that stand now. It
# takes seconds, and everything else that is read in play waits for the same worker: it is built a
# stretch at a time (GRID_STEP_MS), and after a stretch in which somebody asked for the worker it is
# left free for GRID_GAP frames. No chunk is read until it is whole.
# ours
var GRID_STEP_MS: float:
	get: return Rules.num("load.grid_step_ms", 150.0)
# ours
var GRID_GAP: int:
	get: return Rules.whole("load.grid_gap_frames", 2)
# ours: the next stretch follows at once when nobody asked for the worker. With a gap after each, a
# chunk took 5 to 10 s and its walk grid 16 to 21 s, longer than the hero's run to it (72 m at 3.9 m/s).
var GO_ON: bool:
	get: return Rules.flag("load.go_on_unasked", true)
# ours: but for no longer than this, for those who only look whether the worker is free; and the
# chunk before the hero (_chunk_urgent) lets others in only then, one job of theirs each time
var GO_ON_MS: float:
	get: return Rules.num("load.go_on_ms", 600.0)
var _grid_stale := false        # the chunks that stand changed
var _grid_new := {}             # of them those come since the grid was last begun: index -> true
var _grid_building := {}        # those the build under way is for
var _grid_blockers := false     # what blocks the way changed with the quest (prologue.gd)
var _grid_making := false       # a build is under way
var _grid_job := false          # one of its stretches is on the worker
var _grid_idle := 0             # frames the worker has been free since the last stretch
var _grid_info := {}            # of the build under way: {t0, chunks, steps, ms, longest}


func _grid_again() -> void:
	var grid_chunks := []
	var has := {}
	for k in _chunks.keys() + _early_there.keys():
		if not has.has(k):
			grid_chunks.append(world_chunks[k])
		has[k] = true
	if _grid_stretch(grid_chunks, true):
		_grid_has = has
		_early_making = not _early_new.is_empty()
		_grid_new.merge(_early_new)
		_early_new = {}
		_grid_stale = false
		_grid_building = _grid_new
		_grid_new = {}
		_grid_blockers = false


# ---- the walk grid's parts kept on the disk (core nav_store.h) ----
# Laid from the game's files a chunk's part of the grid takes 1.6 s, read from our disk 18 ms (not packed, 22 chunks): so a chunk whose part is
# there is in the grid before its look is read, and the hero never waits for its ground. One that is not there comes
# after its look, or before it when he runs to it (_ahead_grid), and its part is written once the worker has nothing to do. A folder a version and set of
# mods, beside the models' (Game.models_dir), of nothing else. Ours: how long the worker is to be free, and the limit.
var GRID_KEPT: bool:
	get: return Rules.flag("load.grid_kept", true) and Game.storage.has_method("nav_store_in")
const GRIDS := "user://cache/grids"
const STORE_AFTER := 2          # ours, frames the worker is free past those left between two stretches
const STORE_GAP := 250          # ours, ms between two late ones: the others have the worker meanwhile
const STORE_LEAVING := 1000     # ours, ms at the most for those left when the world is left
var STORE_WAIT: float:
	get: return Rules.num("load.grid_kept_wait", 5.0)
var _grid_has := {}             # the chunks of the build begun last
var _early_there := {}                # chunks that do not stand, whose part is on the disk
var _early_new := {}            # of them those no build was begun with
var _early_making := false      # the build under way has one of them
var _early_asked := {}          # chunks looked for on the disk
var _early_job := false
var _early_t := 0.0
var _store_idle := 0
var _store_left := false        # there may be parts to write
var _store_job := false
var _store_due := 0             # ms, when they are written whoever wants the worker
static var _scene_names := {}


# Worker: before the first grid of a world.
func _grids_kept_in() -> void:
	if Game.storage.has_method("nav_store_in"):
		Game.storage.nav_store_in(ProjectSettings.globalize_path(GRIDS.path_join(Game.models_dir().get_file())) if GRID_KEPT else "")


# Whether one can walk on chunk `i` by the grid in use, whatever stands of it.
func _grid_holds(i: int) -> bool:
	return _grid_has.has(i) and not _grid_building.has(i)


# The same for one that may stand: those that stood at the start are in the first grid, which _grid_has does not know.
func _grid_under(i: int) -> bool:
	return not (_grid_new.has(i) or _grid_building.has(i)) if _chunks.has(i) else _grid_holds(i)


# Every frame of play: true when the grid with a part from the disk is due, before any chunk is read.
func _early_grid(p: Vector2) -> bool:
	if _grid_making:
		return false
	if not _early_new.is_empty():
		if Game.worker_free():
			_grid_again()
		else:
			Game.wanted = true
		return true
	if not GRID_KEPT:
		return false
	_early_t -= get_process_delta_time()
	if _early_job or _early_t > 0.0 or not Game.worker_free():
		return false
	_early_t = CHUNK_TICK
	var ask := []
	for i in _chunks_near(p):
		if not _chunks.has(i) and not _early_asked.has(i) and not _chunk_bad.has(i) and _chunk_dist(world_chunks[i], p) <= CHUNK_NEAR and _chunk_wanted(i, p):
			ask.append(i)
	if ask.is_empty():
		return false
	var of := world_chunks
	_early_job = Game.run(func():
		if _scene_names.is_empty():
			for e in Game.storage.toc_entries(SCENE_GROUP):
				_scene_names[int(e.id)] = String(e.name)
		# (a scene of another size than 96 m gets its mask's right size as it is read: here it is not found, no more)
		var bare := ask.filter(func(i): return not of[i].has("mask")).map(func(i): return of[i])
		_walk_masks(bare, bare.map(func(c): return {"chunk": c, "name": _scene_names.get(int(c.scene) & 0xffffff, "")}))
		return ask.filter(func(i): return Game.storage.nav_stored(of[i])),
		func(there):
			_early_job = false
			if not is_same(of, world_chunks):   # another world meanwhile
				return
			for i in ask:
				_early_asked[i] = true
			for i in there:
				if _chunks.has(i):
					continue
				_early_there[i] = true
				if not _grid_has.has(i):
					_early_new[i] = true
			_ahead_look(Vector2(hero.position.x, hero.position.y))
			print("scenes: %d of %d chunks to come have their walk grid on the disk" % [there.size(), ask.size()]))
	return _early_job


# ---- the walk grid of the chunk he comes to, before its look ----
# One whose part is not on the disk waited for its look, 23 s, and then for the grid, 26 s, and he stood at its edge. So
# the chunk he comes to first within AHEAD_SECONDS gets its layout and its mask read and its part laid before any look
# is read; its look then finds the layout kept (scene_layout_step). Ours.
var GRID_AHEAD: bool:
	get: return Rules.flag("load.grid_ahead", true)
var _ahead_due := -1           # the chunk whose part is to be laid ahead
var _ahead_on := false         # its layout is on the worker
var _ahead_bad := {}           # those whose layout cannot be read: their look's read says why


# What of the ground he comes to cannot be walked yet, looked at with his way (_heading).
func _ahead_look(p: Vector2) -> void:
	_grid_urgent = false
	_look_urgent = false
	_ground_near = false
	_ahead_due = -1
	var best := AHEAD_SECONDS
	var unseen := INF   # until he comes to one that can be walked and does not stand
	for i in _chunks_near(p):
		if _chunk_bad.has(i) or _chunk_dist(world_chunks[i], p) > CHUNK_NEAR or (_chunks.has(i) and _grid_under(i)):
			continue
		var t := _arrival(world_chunks[i], p)
		var stands := _chunks.has(i) or _ground_stands(i)
		if not stands and (t < AHEAD_SECONDS or _chunk_seen(i)):
			_look_urgent = true
		if (t < ALONE_SECONDS and not (stands and _grid_under(i))) or (not stands and _chunk_dist(world_chunks[i], p) < BARE_NEAR and _chunk_wanted(i, p)):
			_ground_near = GROUND_TURNS
		if t >= AHEAD_SECONDS:
			continue
		if _grid_under(i):
			unseen = minf(unseen, t) if not stands else unseen
			continue
		_grid_urgent = true
		# (not before it was looked for on the disk; one there, or that stands, has its build coming)
		if t < best and GRID_AHEAD and not _chunks.has(i) and not _early_there.has(i) and not _ahead_bad.has(i) and (_early_asked.has(i) or not GRID_KEPT):
			best = t
			_ahead_due = i
	# Of one chunk the grid comes first, but the look of one he comes to sooner goes before the grid of the next: four grids
	# one after another kept the look of the chunk he ran on back for 35 s, and with a grid laid under him he ran on over nothing.
	if unseen < best:
		_ahead_due = -1


# Every frame of play: true while the worker is, or is to be, at the layout of the chunk to lay ahead.
func _ahead_grid() -> bool:
	if _ahead_on:
		return true
	if _ahead_due < 0 or _grid_making:
		return false
	# (one layout is read at a time: another chunk's under way is finished first, not begun again)
	if _chunk_reading and not _chunk_job.is_empty() and (_chunk_job.layout as Dictionary).is_empty() and int(_chunk_job.index) != _ahead_due:
		return false
	if not Game.worker_free():
		Game.wanted = true
		return true
	return _ahead_stretch(_ahead_due)


func _ahead_stretch(i: int) -> bool:
	var of := world_chunks
	var c: Dictionary = of[i]
	var ms := CHUNK_STEP_MS
	var most_ms := GO_ON_MS
	_ahead_on = Game.run(func():
		var began := Time.get_ticks_usec()
		while not Game.storage.scene_layout_step(int(c.scene), ms):
			if Time.get_ticks_usec() - began > most_ms * 1000.0:
				return [false, false, (Time.get_ticks_usec() - began) / 1000.0]
		var layout: Dictionary = Game.storage.scene_layout(int(c.scene))
		if not layout.is_empty():
			layout["chunk"] = c
			_walk_masks([c], [layout])
			c["mask_ahead"] = true
		return [true, not layout.is_empty(), (Time.get_ticks_usec() - began) / 1000.0],
		func(r):
			_ahead_on = false
			if not is_same(of, world_chunks):   # another world meanwhile
				return
			_ground_ms += r[2]
			if not r[0]:
				return
			if _ahead_due == i:
				_ahead_due = -1
			if not r[1]:
				_ahead_bad[i] = true
				return
			if _chunks.has(i):
				return
			_early_asked[i] = true
			_early_there[i] = true
			if not _grid_has.has(i):
				_early_new[i] = true
			print("scenes: chunk %d is on the hero's way and not on the disk: its walk grid is laid before its look" % int(c.scene)))
	if _ahead_on:
		_ground_turn = false
	return _ahead_on


# Every frame, after all who may want the worker: a part laid since is written (some 20 ms) once nobody has taken the
# worker for a few frames, at the latest STORE_WAIT after the grid: then the job of stretches under way lets it in too.
func _store_tick() -> void:
	if not _store_left or _store_job:
		return
	var now := Time.get_ticks_msec()
	var late := now >= _store_due
	if not Game.worker_free():
		_store_idle = 0
		if late:
			Game.wanted = true
		return
	# (Game.wanted says nothing here: it stays set from the last job until the next begins)
	_store_idle += 1
	if not late and (_store_idle <= GRID_GAP + STORE_AFTER or _ground_due != NOTHING_DUE or _chunk_reading or _grid_making or not _early_new.is_empty()):
		return
	_store_idle = 0
	var most := int(Rules.num("load.grid_kept_mb", 1500.0) * 1048576.0)
	_store_job = Game.run(func():
		var t := Time.get_ticks_usec()
		var left: int = Game.storage.nav_store_one()
		var stay: int = Game.storage.nav_store_trim(most) if left == 0 else -1
		return [left, stay, (Time.get_ticks_usec() - t) / 1000.0, Game.storage.nav_store_told() if left == 0 else ""],
		func(r):
			_store_job = false
			_store_due = maxi(_store_due, Time.get_ticks_msec() + STORE_GAP)
			_store_left = int(r[0]) > 0
			if not _store_left:
				print("scenes: the walk grids' parts are written, %.1f MB of them on the disk (the last in %.0f ms): %s" % [int(r[1]) / 1048576.0, r[2], r[3]]))


func _store_more() -> void:
	if not _store_left:
		_store_due = Time.get_ticks_msec() + int(STORE_WAIT * 1000.0)
	_store_left = GRID_KEPT


# The world is left, for the menu or with the game; the worker has nothing under way.
func _store_rest() -> void:
	if not _store_left or not GRID_KEPT:
		return
	var from := Time.get_ticks_msec()
	var left := 1
	while left > 0 and Time.get_ticks_msec() - from < STORE_LEAVING:
		left = Game.storage.nav_store_one()
	_store_left = false
	print("scenes: the walk grids' parts at the leaving: %d ms, %d not written; %s" % [Time.get_ticks_msec() - from, left, Game.storage.nav_store_told()])


# A build begins (`begin`: for `grid_chunks`, none: those of the grid in use) or goes on; false
# when the worker is taken.
func _grid_stretch(grid_chunks: Array, begin: bool) -> bool:
	var ms := GRID_STEP_MS
	var go_on := GO_ON
	var most_ms := GO_ON_MS
	var t := Time.get_ticks_msec()
	_grid_job = Game.run(func():
		var tw := Time.get_ticks_usec()
		if begin:
			Game.storage.nav_begin(grid_chunks)
		var whole := false
		var steps := 0
		var all := 0.0
		var longest := 0.0
		while true:
			whole = Game.storage.nav_step(ms)
			var took := (Time.get_ticks_usec() - tw) / 1000.0
			steps += 1
			all += took
			longest = maxf(longest, took)
			if whole or (Game.wanted and not _chunk_urgent) or not go_on or all > most_ms:
				break
			tw = Time.get_ticks_usec()
		return [whole, Game.storage.get_error() if whole else "", all, steps, longest],
		func(r):
			_grid_job = false
			_grid_idle = 0
			_grid_info.turns += 1
			_grid_info.steps += r[3]
			_grid_info.ms += r[2]
			_ground_ms += r[2]
			_grid_info.longest = maxf(_grid_info.longest, r[4])
			if not r[0]:
				return
			_grid_making = false
			_grid_building = {}
			_early_making = false
			_store_more()
			var swapped: bool = Game.storage.nav_swap()
			Game.ground_asks = true
			Game.run(func(): Game.storage.nav_let_go())   # the grid before: its 300 000 columns took the main thread 50 ms
			Game.ground_asks = false
			print("scenes: walk grid %s in %d ms, %.0f of them on the worker in %d stretches and %d jobs, the longest stretch %.0f ms: %s" % [
				"for %d chunks" % _grid_info.chunks if _grid_info.chunks > 0 else "again, blockers changed with the quest",
				Time.get_ticks_msec() - int(_grid_info.t0), _grid_info.ms, _grid_info.steps, _grid_info.turns, _grid_info.longest, r[1] if swapped else "not made"])
			print("scenes: the worker's other jobs since the grid was begun: %s" % Game.jobs_told(int(_grid_info.t0), ["_grid_stretch"]))
			print("scenes: asked for the worker first: %s" % Game.askers_told())
			if _grid_info.chunks > 0:
				_vat_scan = true
				grid_changed.emit())
	if _grid_job:
		_ground_turn = false
	if _grid_job and begin:
		_grid_making = true
		_grid_info = {"t0": t, "chunks": grid_chunks.size(), "turns": 0, "steps": 0, "ms": 0.0, "longest": 0.0}
	return _grid_job


# Every frame: the build under way goes on when its turn comes.
func _grid_tick() -> void:
	if _grid_job:
		return
	if not Game.worker_free():
		_grid_idle = GRID_GAP   # as in _chunk_tick
		return
	if not _grid_making:
		if _grid_blockers and not _grid_stale and not _chunk_reading and not _chunk_urgent and _grid_stretch([], true):
			_grid_blockers = false
		return
	_grid_idle += 1
	# (one frame for whoever asks is enough while he runs to where it is missing)
	if _grid_idle > (mini(GRID_GAP, 1) if GROUND_TURNS and _grid_urgent else GRID_GAP):
		_grid_stretch([], false)


# What blocks the way is no longer what the grid was built with (prologue.gd, a quest's phase): the
# grid is built again, after the build under way when there is one.
func grid_blockers_changed() -> void:
	_grid_blockers = true


# The models and clips of the world's layers that stay: their things'; their actors' go when none of a kind stands (_layer_tick),
# but for those the quest names.
func _layer_keeps(layout: Dictionary) -> void:
	_always_layouts.append(layout)
	var acts: PackedInt32Array = layout.get("instance_actors", PackedInt32Array())
	if LAYER_FAR <= 0.0:
		_always_keys.merge(layout.get("keys", {}))
		for a in acts:
			if a > 0:
				_always_acts[int(a)] = true      # (those still to come too)
		return
	for i in (layout.get("instances", PackedInt32Array()) as PackedInt32Array).size():
		var a: int = acts[i] if i < acts.size() else 0
		if a <= 0 or quest_actors.has(a):
			_always_keys["%d:%d" % [layout.instances[i], layout.looks[i]]] = true
			if a > 0:
				_always_acts[a] = true


# After chunks were let go, with the worker free: the models no chunk that stands names are freed
# (their meshes and textures with them, a few ms a frame), and so are the clips of their actors and
# the pictures of their decals and ground layers. What is kept on the disk is read again when needed.
var _models_dying := []
var _clips_dying := []         # 2 ms each: they go like the models
func _models_let_go() -> void:
	var tf := Time.get_ticks_usec()
	_chunks_let_go = false
	if _check_keep_models:
		return
	var used := _always_keys.duplicate()
	for e in _chunks.values() + _grounds.values():
		used.merge((e.layout as Dictionary).get("keys", {}))
	for cell in _stream_cells:
		for x in _stream_cells[cell]:
			used[x.key] = true   # the layers' objects still waiting
	for x in _stream_queue + (_stream_job.get("objects", []) as Array) + _layer_stood + (_late_job.get("units", []) as Array) + _late_queue.map(func(e): return e[0]):
		used[x.key] = true
	var freed := 0
	for k in _stream_models.keys():
		if not used.has(k):
			if _stream_models[k] != null:
				_models_dying.append(_stream_models[k])
				_packs.erase(_stream_models[k].get_instance_id())
				freed += 1
			_stream_models.erase(k)
	_side_lack = {}
	var acts := _always_acts.duplicate()
	for s in _layer_stood:
		acts[s.actor] = true
	for u in (_late_job.get("units", []) as Array) + _late_queue.map(func(e): return e[0]):
		acts.merge(u.acts)
	var decals := {}
	var layers := {}
	for layout: Dictionary in _always_layouts + (_chunks.values() + _grounds.values()).map(func(e): return e.layout):
		for a in (layout.get("instance_actors", PackedInt32Array()) if not layout.get("world_layers", false) or LAYER_FAR <= 0.0 else PackedInt32Array()):
			acts[a] = true
		for m in layout.get("markers", []):
			if int(m.get("group", -1)) == Decals.MATERIAL_GROUP:
				decals[int(m.sno)] = true
		for t in layout.get("terrains", []):
			for m in t.layers:
				layers[int(m)] = true
	var clips := 0
	for a in _amb_clips.keys():
		if not acts.has(a):
			_clips_dying.append(_amb_clips[a])
			_amb_clips.erase(a)
			clips += 1
	var pictures := Decals.let_go(decals, _colors.get("decals", {}), _colors.get("decals_made", {}))
	# (their slots in the arrays are free for others)
	for k in _colors.keys():
		if k is int and not layers.has(k):
			_colors.erase(k)
			_colors.erase("info:%d" % k)
			(_colors.get("layer_set", {}).get("index", {}) as Dictionary).erase(k)
			pictures += 1
	# The triangle lists kept for the line-of-sight cut (_tri_meshes) stay: dropping those of meshes
	# nothing else held (the last reference to the mesh went with the entry) ended every session of
	# play with a crash when the game closed. They are let go with the view.
	print("scenes: %d models let go with the chunks left behind, %d kept; with them %d actors' clips and %d decal and ground pictures" % [freed, _stream_models.size(), clips, pictures])
	Game.part("what is kept looked through", tf)


# For checks (mem_report.gd): what this view keeps between reads, by number.
func held_report(sizes := false) -> String:
	var layers := 0
	for k in _colors:
		layers += 1 if k is int else 0
	return "%d chunks stand, %d objects wait, %d models kept, %d triangle lists, %d ground layers in %d sets made, %d decal pictures, %d actors' clips, %d particle systems" % [
		_chunks.size(), _stream_count, _stream_models.size(), _tri_meshes.size(), layers, layer_sets_made,
		(_colors.get("decals", {}) as Dictionary).size(), _amb_clips.size(), particle_defs.size()] + _held_waiting() + (_held_sizes() if sizes else "")


# What is read or made and not in the world yet, and what is on its way out.
func _held_waiting() -> String:
	var bytes := 0
	var todo: Dictionary = _early.get("todo", {})
	for k in todo.keys():
		if todo.get(k) is PackedByteArray:
			bytes += (todo[k] as PackedByteArray).size()
	return "; late actors: %d kinds to read, %d read and not placed; the load ahead: %d models made, %d as bytes (%.1f MB); on their way out: %d chunks, %d models" % [
		_late.size(), _late_queue.size(), (_early.get("made", {}) as Dictionary).size(), todo.size(), bytes / 1048576.0, _dying.size(), _models_dying.size()]


# The same in bytes, as far as it can be counted: pictures kept beside their textures, the clips.
func _held_sizes() -> String:
	var images := 0
	for k in _colors:
		var of: Array = [_colors[k]] if k is int else ((_colors[k] as Dictionary).values() if _colors[k] is Dictionary else [])
		for img in of:
			if img is Image:
				images += (img as Image).get_data_size()
	var clips := 0
	var stack: Array = _amb_clips.values()
	while not stack.is_empty():
		var v = stack.pop_back()
		match typeof(v):
			TYPE_DICTIONARY:
				stack.append_array((v as Dictionary).values())
			TYPE_ARRAY:
				stack.append_array(v)
			TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_VECTOR4_ARRAY:
				clips += v.to_byte_array().size() if not v is PackedByteArray else v.size()
	var faces := 0
	for m in _tri_meshes:
		for s in (m as Mesh).get_surface_count() if m is ArrayMesh else 0:
			faces += (maxi((m as ArrayMesh).surface_get_array_index_len(s), 0) if (m as ArrayMesh).surface_get_array_index_len(s) > 0 else (m as ArrayMesh).surface_get_array_len(s)) / 3
	var sounds: int = area_sound._streams.size() if area_sound != null and is_instance_valid(area_sound) else 0
	return "; ground pictures %.0f MB; the actors' clips %.0f MB; %d thousand faces in the triangle lists; %d sounds kept" % [images / 1048576.0, clips / 1048576.0, faces / 1000, sounds]


func _enter_tree() -> void:
	_leaving = false


# Another world is asked for behind the loading picture: what stands is taken out of this view, which goes at the end of the
# frame, and freed in parts (old_world.gd), its models too (_exit_tree). Nothing with a script of its own is taken.
const OldWorld = preload("res://viewer/old_world.gd")
var _old_world: OldWorld = null
func leave_in_parts() -> void:
	if world == null or not is_inside_tree() or _old_world != null or not Rules.flag("load.old_world_in_parts", true):
		return
	process_mode = Node.PROCESS_MODE_DISABLED      # (nobody in it looks for what is gone in what is left of this frame)
	var out := []
	for c in world.get_children():
		if c.get_script() == null:
			out.append(c)
		else:
			out.append_array(c.get_children().filter(func(x): return x is Node3D and x.get_script() == null))
	for n in out:
		n.get_parent().remove_child(n)
	_old_world = OldWorld.new()
	_old_world.name = "OldWorld"
	get_tree().root.add_child(_old_world)
	_old_world.take(out)


func _exit_tree() -> void:
	_leaving = true
	_ground_end()
	Game.wait_worker()   # a read in flight uses this view and its models
	_side_end()
	_late_end()
	if Game.storage != null:
		Game.storage.set_texture_max_size(0)   # (a load that ended early left its own)
	_store_rest()
	if not _chunk_job.is_empty():
		_chunk_let_be()
	_late_drop(_late_job)
	_late_drop({"models": _early.get("made", {})})
	_early = {}
	_late_job = {}
	print("scenes: leaving, %d models kept" % _stream_models.size())
	if _old_world != null and is_instance_valid(_old_world):
		_old_world.take(_stream_models.values() + _models_dying)
		# (what else is large: the clips, 1.2 s in one go, the triangles, the pictures)
		_old_world.let_go([_amb_clips, _clips_dying, _layer_stood, _tri_meshes, _layer2, _roof_cells, _late, _stream_cells, entries])
		if area_sound != null and is_instance_valid(area_sound):
			_old_world.let_go([area_sound._streams])
	else:
		for t in _stream_models.values() + _models_dying:
			if t != null and is_instance_valid(t):
				t.free()
	_packs = {}
	_stream_models = {}
	_models_dying = []
	print("scenes: left")


# ---------------------------------------------------------------- actors put down in play
# What the load pipeline does for the actors a layout names (their models, their clips, their
# entries in ambient.gd and combat.gd), for actors that come later: a spawner's monsters, a quest's
# boss, a prefab the game's server would put down.

const Gates = preload("res://viewer/world_gates.gd")
const HeroWay = preload("res://viewer/hero_way.gd")
const Pool = preload("res://viewer/pool.gd")
const GroundClutter = preload("res://viewer/ground_clutter.gd")
const Mounts = preload("res://viewer/mounts.gd")
const OwnLook = preload("res://viewer/own_look.gd")
const Crowds = preload("res://viewer/crowds.gd")
const FogVolumes = preload("res://viewer/fog_volumes.gd")
# ours: how many times a read ahead waits a second for the worker
var WARM_TRIES: int:
	get: return Rules.whole("load.warm_tries", 20)
const WARM_GAP := 0.1          # ours, s: between two of them, so that others get the worker
var _placed: Node3D = null      # holds the actors put down in play (scene space)


# Worker: the monsters the spawner markers of `sets` put out (combat.gd placements: the spawner
# actor's ptGizmoData[0].snoSpawnActor), each once.
func _spawner_actors(sets: Array) -> Array:
	var out := []
	var fight := Combat.new(Game.storage)
	for ms in sets:
		if int(ms) <= 0:
			continue
		for sp in fight.placements(Records.of(Game.storage, int(ms)), true).spawners:
			if int(sp.actor) > 0 and not (int(sp.actor) in out):
				out.append(int(sp.actor))
			for a in sp.get("of", []):
				if not (int(a) in out):
					out.append(int(a))
	return out


# Worker: the models and clips of `actors` not known yet: [models by "appearance:look", clips by actor].
const ActorSize = preload("res://viewer/actor_size.gd")
var _actor_sizes := {}       # actor -> its size (actor_size.gd): written by the worker, read once its job is over
func _actors_read(actors: Array, known: Dictionary, amb_known: Dictionary, l: int, tex: int) -> Array:
	Game.storage.set_texture_max_size(tex)
	var amb := {}
	_read_ambient([{"instance_actors": PackedInt32Array(actors), "world_layers": true}], amb_known, amb, l, tex, true)
	var models := {}
	for a in actors:
		if not _actor_sizes.has(a):
			_actor_sizes[a] = _actor_kept("size_%d" % a, func(): return ActorSize.of(JSON.parse_string(Game.storage.record_json(a))), "", ["actor_size"])
		var e: Dictionary = amb.get(a, amb_known.get(a, {}))
		var app := int(e.get("app", -1))
		var look := int(e.get("look", 0))
		var key := _body_key(e)
		if app > 0 and not known.has(key) and not models.has(key):
			models[key] = _model_scene(Game.glb_cached("s_%d_%d_%d_%d" % [app, look, l, tex], func(): return Game.storage.model_glb(app, l, look)), true, key)
	Game.storage.set_texture_max_size(0)
	_anims_ahead(amb)
	return [models, amb]


# Worker: the clips by which those of `items` that are called or raised come in: "<actor>:<enter>" -> {clip, anims, shows}.
func _entrances(items: Array, amb: Dictionary) -> Dictionary:
	var out := {}
	var fight = null
	for it in items:
		var key := "%d:%s" % [int(it.actor), it.get("enter", "")]
		var e: Dictionary = amb.get(int(it.actor), {})
		if String(it.get("enter", "")) == "" or out.has(key) or e.is_empty() or e.has("body"):
			continue
		if fight == null:
			fight = Combat.new(Game.storage)
		var how: Dictionary = fight.entrance(int(it.actor), Game.storage.actor_animations(int(it.actor)).get("animations", {}), it.enter == "raised")
		var clip: Dictionary = _clip_of(int(how.anim), int(e.get("app", -1))) if not how.is_empty() else {}
		out[key] = {}
		if clip.is_empty():
			continue
		var anims: Dictionary = (e.get("anims", {}) as Dictionary).duplicate()
		_rigs_lock.lock()
		var rig: Array = _rigs.get(_body_key(e), [])
		_rigs_lock.unlock()
		if not anims.is_empty() and not rig.is_empty():
			anims.made = (anims.made as Dictionary).merged({"enter": ClipAnim.build_for(clip, rig[0], rig[1])[0]})
		out[key] = {"clip": clip, "anims": anims, "shows": how.shows}
		print("scenes: %d comes in by %s" % [int(it.actor), how.key])
	return out


func _actors_keep(r: Array) -> void:
	for k in r[0]:
		_always_keys[k] = true
		if _stream_models.get(k) == null:
			_stream_models[k] = r[0][k]
		elif r[0][k] != null:
			r[0][k].free()
	for a in r[1]:
		_always_acts[int(a)] = true
		_amb_clips[a] = r[1][a]


## Reads the models and clips of `actors` (SNOs) ahead, so that place_actors puts them down at
## once. False when the worker is busy (nothing is read).
func warm_actors(actors: Array) -> bool:
	var need := actors.filter(func(a): return int(a) > 0 and not _amb_clips.has(int(a)))
	if need.is_empty() or world == null:
		return true
	var l := lod
	var tex := tex_max if tex_max >= 0 else Game.scene_texture_size()
	var known := _stream_models.duplicate()
	var amb_known := _amb_clips.duplicate()
	return Game.run(func(): return _actors_read(need, known, amb_known, l, tex), func(r):
		if world == null:
			return
		_actors_keep(r)
		print("scenes: %d actors read ahead (%d models)" % [need.size(), (r[0] as Dictionary).size()]))


## The same, waited for: the worker's next turn is asked for, and it returns when they are read.
func warm_now(actors: Array) -> void:
	var here := world
	var need := func(): return actors.filter(func(a): return int(a) > 0 and not _amb_clips.has(int(a)))
	while is_inside_tree() and here != null and is_same(world, here) and not (need.call() as Array).is_empty():
		var free: bool = not Game.busy
		if free and not warm_actors(actors):
			return
		if Game.busy:
			Game.wanted = Game.wanted or not free
			await Game.first_turn
			if free:
				await get_tree().process_frame      # (its own job: what it read is taken over; another's turn is taken at once)
		if free:
			return      # (read, or it has nothing to show)


## The loaded layers' spawners: their monsters read ahead (the caller picks a quiet moment: the
## worker is shared), one a job. All in one held the worker for 77 s of a first visit's walk of 150 (nothing of them on the
## disk yet): no chunk and no walk grid was read, and he ran over ground without either. The ground's turn goes first
## (_ground_has_turn). A busy worker is asked again each second, WARM_TRIES times in a row.
var _warm_run := 0             # a new call ends the one under way
func warm_spawners() -> void:
	if spawn_ahead.is_empty() or world == null or "--check-no-warm" in OS.get_cmdline_user_args():
		return
	_warm_run += 1
	_warm_next(_warm_run, spawn_ahead.duplicate(), WARM_TRIES)


func _warm_next(run: int, left: Array, tries: int) -> void:
	if run != _warm_run or world == null or not is_inside_tree():
		return
	while not left.is_empty() and (int(left[0]) <= 0 or _amb_clips.has(int(left[0]))):
		left.pop_front()
	if left.is_empty():
		return
	var ground := _ground_has_turn()
	if not ground and warm_actors([left[0]]):
		_ground_turn = true
		left.pop_front()
		get_tree().create_timer(WARM_GAP).timeout.connect(_warm_next.bind(run, left, WARM_TRIES))
	elif ground or tries > 0:
		get_tree().create_timer(1.0).timeout.connect(_warm_next.bind(run, left, tries if ground else tries - 1))


## Puts actors down in the world in play, each with its model and clips, alive as the layouts'
## own (ambient.gd, combat.gd). `items`: [{"actor": SNO, "position": Vector3 and "rotation":
## Quaternion in scene space (metres, Z up), "scale": Vector3 (optional)}]; any other key stays on
## the entry handed to `done` (Callable(entries): the ambient items placed, each with "node"); "under": the node that
## holds it, else the one all of these share.
## An actor without a model or clips of its own (a trigger, a location marker) is left out.
## "enter": "called" or "raised" (monster_casts.gd): the clip it comes in by is read with it, combat.gd entrance.
## False when the worker is busy: nothing is placed, ask again.
func place_actors(items: Array, done := Callable()) -> bool:
	if world == null or items.is_empty():
		return false
	var actors := []
	for it in items:
		if not (int(it.actor) in actors):
			actors.append(int(it.actor))
	var l := lod
	var tex := tex_max if tex_max >= 0 else Game.scene_texture_size()
	var known := _stream_models.duplicate()
	var amb_known := _amb_clips.duplicate()
	return Game.run(func():
			var read := _actors_read(actors, known, amb_known, l, tex)
			return read + [_entrances(items, (read[1] as Dictionary).merged(amb_known))],
		func(r):
		if world == null:
			return
		_actors_keep(r)
		if _placed == null or not is_instance_valid(_placed):
			_placed = Node3D.new()
			_placed.name = "PlacedInPlay"
			world.add_child(_placed)
		var out := []
		var stand := []
		for it in items:
			var under = it.get("under", _placed)      # a holder of its own, which may have gone meanwhile
			if not is_instance_valid(under):
				continue
			var ac: Dictionary = _amb_clips.get(int(it.actor), {})
			var model: Node3D = _stream_models.get(_body_key(ac)) if not ac.is_empty() else null
			if model == null:
				continue
			var node: Node3D = _copy_of(model)
			var sc: Vector3 = (it.get("scale", Vector3.ONE) as Vector3) * ActorSize.pick(_actor_sizes.get(int(it.actor), Vector2(1, 0)))
			node.transform = Transform3D(Basis(it.get("rotation", Quaternion.IDENTITY) as Quaternion) * Basis.from_scale(sc), it.position as Vector3)
			(under as Node3D).add_child(node)
			var e: Dictionary = (it as Dictionary).duplicate()
			e["node"] = node
			e["holder"] = under
			if ac.has("body"):   # nothing to play, but it stands in the way (bodies.gd)
				stand.append({"node": node, "holder": under, "body": ac, "actor": int(it.actor)})
				continue
			var comes: Dictionary = r[2].get("%d:%s" % [int(it.actor), it.get("enter", "")], {})
			e["clips"] = ac if comes.is_empty() else ac.merged({"enter": comes.clip, "anims": comes.anims}, true)
			e["enter_shows"] = comes.get("shows", [])
			out.append(e)
		_ambient_add(out)
		_bodies_add(stand)
		print("scenes: %d of %d actors put down in play" % [out.size(), items.size()])
		if done.is_valid():
			done.call(out))


## The spawners whose monsters belong to one of the actor groups `groups` put them out. `sets`: where they are looked for,
## in turns (the first turn that has some ends it), each a list of [marker set, where it stands]; the prefabs in a set
## are looked through too (DOV_CSD_OldMines_Ambush in a room of the Condemned Mines). `waves` false: each its first lot at
## once. True: they go on by their records until the phase is another (spawn_phase): after tSpawnInitialDelayRange a lot
## of tSpawnQuantityRange every tSpawnTimeRange (a range is its least and what may come on top), at most nSpawnMaxCount
## alive and nSpawnMaxGenerated in all (neither named: _lot_now); with `going` for as long as it says so instead (a small quest's phase). `done`: Callable(entries). False when the worker is busy.
func spawn_groups(sets: Array, groups: Array, done := Callable(), waves := false, going := Callable()) -> bool:
	var phase := spawn_phase
	var need := spawn_need
	return Game.run(func():
		var fight := Combat.new(Game.storage)
		var records := {}
		for turn in sets:
			var found := []
			for s in (turn.call() if turn is Callable else turn):
				_spawners_of(fight, int(s[0]), s[1], groups, found, records, 0)
			if not found.is_empty():
				return found
		# HYPOTHESIS: a group that none of those put out belongs to, and the spawners themselves do (0x7ab378d1 of 2401841 phase 412: the
		# five round the hero in set 2379148): it falls when those they put out have fallen
		for turn in sets:
			var found := []
			for s in (turn.call() if turn is Callable else turn):
				_spawners_of(fight, int(s[0]), s[1], groups, found, records, 0, {}, true)
			if not found.is_empty():
				return found
		return [],
		func(found):
			print("scenes: %d spawners of the groups %s%s" % [(found as Array).size(), str(groups), ", in waves" if waves else ""])
			var items := []
			var there := []
			for sp in found:
				if waves:
					_spawn_runs.append({"sp": sp, "left": _in_range(sp.delay), "made": 0, "busy": false, "phase": phase, "going": going, "once": need <= (found as Array).size(), "id": _spawn_runs.size() + 1 + Time.get_ticks_usec()})
				else:
					items.append_array(_a_lot(sp, maxi(1, int(_in_range(sp.quantity, true))), 0, there))
			if items.is_empty():
				if done.is_valid():
					done.call(there)
				return
			_place_soon(items, func(_out):      # (one with no body to show, an invisible corpse, is among them)
				if done.is_valid():
					done.call(items + there)))


## Every spawner of marker set `ms`, standing at `at`, puts out its first lot, but those of whom one stands already (Neyrelle
## goes with the hero, and the Harbinger's set has a spawner of hers). `done`: Callable(entries {actor, position...}).
func put_spawned(ms: int, at: Transform3D, done: Callable) -> void:
	Game.run_soon(self, func():
		var found := []
		_spawners_of(Combat.new(Game.storage), ms, at, [], found, {}, 0)
		# (those that start disabled wait to be called: not the first to come, unless there are no others)
		var awake := found.filter(func(sp): return not bool(sp.get("disabled", false)))
		return awake if not awake.is_empty() else found,
		func(found):
			var there := []
			var items := []
			for sp in found:
				if not (ambient != null and ambient.actors.any(func(a): return int(a.get("actor", -1)) == int(sp.actor) and not a.get("dead", false) and is_instance_valid(a.get("node")))):
					items.append_array(_a_lot(sp, maxi(1, int(_in_range(sp.quantity, true))), 0, there))
			print("scenes: marker set %d: %d of its %d spawners put out theirs" % [ms, items.size(), (found as Array).size()])
			if items.is_empty():
				done.call(there)
			else:
				_place_soon(items, func(out): done.call(out + there)))


var own_shows := []      # things put down in play that wear the effects of their own record, as state_looks.gd tick() takes bodies

## One thing that goes its own way is put down (side_escort.gd) with the effects it wears. `done`: Callable(its entry, or null).
func put_escort(actor: int, at: Vector3, done: Callable) -> void:
	Game.run_soon(self, func(): return preload("res://viewer/side_escort.gd").shows_of(Game.storage, actor),
		func(shows: Dictionary):
			_place_soon([{"actor": actor, "position": at}], func(out):
				if not out.is_empty() and not shows.is_empty():
					own_shows.append([{"shows": shows}, out[0].node, actor, false, 0.5])
					print("scenes: actor %d wears %s" % [actor, ", ".join(shows.keys())])
				done.call(out[0] if not out.is_empty() else null)))


## The spawners `ids` of marker set `ms`, which stands at `at`, put out their first lot (a trigger they are linked to: side_escort.gd).
func put_linked(ms: int, at: Transform3D, ids: Array) -> void:
	Game.run_soon(self, func():
		var found := []
		_spawners_of(Combat.new(Game.storage), ms, at, [], found, {}, 0)
		return found.filter(func(sp): return int(sp.set) == ms and int(sp.id) in ids),
		func(found):
			var items := []
			for sp in found:
				items.append_array(_a_lot(sp, maxi(1, int(_in_range(sp.quantity, true))), 0))
			print("scenes: marker set %d: %d of the linked %s are spawners, %d foes" % [ms, (found as Array).size(), ids, items.size()])
			_place_soon(items, func(_out): pass))


var spawn_phase := -1      # the quest's phase; the spawners at work for another one stop
var spawn_need := 1        # how many kills the phase counts of the groups it asks for next
var _spawn_runs := []      # those at work: {sp, left: s until the next lot, made, busy, phase, id}

static func _in_range(r, whole := false) -> float:
	var a := float(r[0]) if r is Array and not (r as Array).is_empty() else 0.0
	var b := float(r[1]) if r is Array and (r as Array).size() > 1 else 0.0
	return a + (float(randi() % (int(b) + 1)) if whole else randf() * b)


# Worker: the spawners of marker set `ms` standing at `at`, and of the prefabs in it, that put out one of `groups` ([]: all).
func _spawners_of(fight, ms: int, at: Transform3D, groups: Array, out: Array, records: Dictionary, depth: int, custom := {}, by_own := false) -> void:
	if ms <= 0 or depth > Rules.whole("world.prefab_depth", 4):
		return
	if not records.has(ms):
		var text: String = Game.storage.record_json(ms)
		var has := groups.is_empty() or groups.any(func(g): return text.contains(String(g).get_slice("@", 0)))
		var rec = JSON.parse_string(text) if has or text.contains("MarkerPrefabData") else null
		records[ms] = [rec if rec is Dictionary else null, fight.placements(rec, true).spawners if has and rec is Dictionary else []]
	var known: Array = records[ms]
	if custom.has(ms):   # this prefab with its markers changed for the place it stands at
		var rec = Gates.changed_record(Game.storage, ms, known[0], custom)
		known = [rec, fight.placements(rec, true).spawners if rec is Dictionary else []]
	if known[0] == null:
		return
	var where := {}
	for m in known[0].get("tMarkerSet", []):
		if not (m is Dictionary) or not (m.get("transform") is Dictionary):
			continue
		var p: Array = m.transform.get("wp", [0, 0, 0])
		var q: Dictionary = m.transform.get("q", {})
		var here := at * Transform3D(Basis(Quaternion(float(q.get("x", 0)), float(q.get("y", 0)), float(q.get("z", 0)), float(q.get("w", 1))).normalized()), Vector3(p[0], p[1], p[2]))
		where[int(m.get("nID", -1))] = here
		if m.get("snoname") is Dictionary and int(m.snoname.get("group", -1)) == 24:
			_spawners_of(fight, int(m.snoname.get("sno", -1)), here, groups, out, records, depth + 1,
				Gates.customized(m.ptBase[0], custom) if m.get("ptBase") is Array and not (m.ptBase as Array).is_empty() and m.ptBase[0] is Dictionary else custom, by_own)
	for sp in known[1]:
		# (those of this prefab alone: by their name, and by their name in this set, side_quests.gd scoped)
		var of: Array = sp.spawn_groups + sp.scoped_groups + (sp.scoped_groups as Array).map(func(g): return "%s@%d" % [g, ms])
		if by_own:
			of += sp.get("groups", [])
		if not groups.is_empty() and not groups.any(func(g): return g in of):
			continue
		var e: Dictionary = (sp as Dictionary).duplicate()
		e["spawn_groups"] = of
		e["set"] = ms
		var own: Transform3D = where.get(int(sp.id), at * Transform3D(Basis(sp.rotation as Quaternion), sp.position as Vector3))
		# fUseLinkedMarkersForLocation: they come out at the markers it is linked to
		e["places"] = (sp.links as Array).filter(func(l): return where.has(int(l))).map(func(l): return where[int(l)]) if bool(sp.at_links) else []
		if (e.places as Array).is_empty():
			e.places = [own]
		# a place in a wall or on a ledge (the ambush's vampires come down from the ceiling, Summoned_Animating_Ceiling):
		# the nearest spot one can walk to from the spawner. OURS: 6 m at the most, else the spawner itself
		e.places = (e.places as Array).map(func(t: Transform3D):
			if not Game.storage.nav_path(own.origin, t.origin).is_empty():
				return t
			var way: PackedVector3Array = Game.storage.nav_path(own.origin, t.origin, 6.0)
			return Transform3D(t.basis, way[-1] if not way.is_empty() else own.origin))
		out.append(e)


# `n` monsters of a spawner, each at one of its places, tOffsetRadius from it.
# `there`: gets those who stand there already.
func _a_lot(sp: Dictionary, n: int, id: int, there := []) -> Array:
	var out := []
	if int(sp.most_total) > 0:
		n = mini(n, int(sp.most_total))
	# OURS: one of that very kind whom a marker puts on the spawner's own place is the one it puts out (the demons' commander of
	# 764964, markers 2240 and 338: there were two of him, and the one who had to fall was found by chance)
	for a: Dictionary in (ambient.actors if ambient != null else []):
		if n > 0 and (int(a.get("actor", -1)) == int(sp.actor) or int(a.get("actor", -1)) in sp.get("of", [])) and not a.has("spawner") and not a.get("dead", false) and is_instance_valid(a.get("node")) and a.get("home") is Vector3 \
				and (sp.places as Array).any(func(t): return (t as Transform3D).origin.distance_to(a.home) < 0.5):
			a["groups"] = sp.spawn_groups
			a["spawner"] = id
			a.merge(sp.get("said", {}))
			a.erase("life_max")      # (his life goes by the rank he has now)
			a["marker"] = [int(sp.get("set", -1)), int(sp.id)]
			a.erase("actor_groups")
			(a.node as Node3D).visible = true
			n -= 1
			there.append({"actor": int(sp.actor), "position": (a.node as Node3D).position, "rotation": (a.node as Node3D).transform.basis.get_rotation_quaternion(), "groups": sp.spawn_groups, "spawner": id, "marker": a.marker})
			print("scenes: spawner %s: %d stands there already, by a marker of his own" % [a.marker, int(a.actor)])
	for i in n:
		var t: Transform3D = sp.places[randi() % (sp.places as Array).size()]
		var off := _in_range(sp.offset)
		if i > 0 and off <= 0.0:   # OURS: the others of a lot stand round it
			off = 1.5
		var at := t.origin + Vector3(off, 0, 0).rotated(Vector3(0, 0, 1), randf() * TAU)
		var f = level_floor(at) if Game.storage.nav_straight(t.origin, at) else null   # (else at the place itself)
		if f == null:
			f = level_floor(t.origin)
		var on: Vector3 = f if f != null else t.origin
		# a spawner between things nobody walks through (the benches of the Orbei Monastery's sermon hall): its monster stands at
		# the nearest place one gets out of, else it could neither be reached nor come. OURS
		if hero != null and is_instance_valid(hero) and on.distance_to(hero.position) < 60.0:
			var free = in_walk_of(hero.position, on)
			if free != null:
				on = free
		var kin: Array = sp.get("of", [])
		out.append({"actor": int(sp.actor) if kin.is_empty() else int(kin.pick_random()), "position": on, "rotation": Combat.faces(sp, t.basis.get_rotation_quaternion(), on, hero.position if hero != null and is_instance_valid(hero) else null), "groups": sp.spawn_groups, "spawner": id, "marker": [int(sp.get("set", -1)), int(sp.id)]}.merged(sp.get("said", {})).merged({"under": sp.under} if sp.has("under") else {}))
	return out


## The nearest floor to `p` at about its height: in its own column, then in rings round it (OURS: up to 6 m, 2.5 m up or
## down). nav_floor alone weighs height little: from a marker inside a block it answers with the block's top, and a rift's
## demons stood 17 m over the hero, out of reach for good. null when there is none.
static func level_floor(p: Vector3):
	for r in [0.0, 0.5, 1.0, 1.5, 2.0, 3.0, 4.0, 5.0, 6.0]:
		var best = null
		for k in (1 if r == 0.0 else 16):
			var f = Game.storage.nav_floor(p + Vector3(r, 0, 0).rotated(Vector3(0, 0, 1), TAU * k / 16.0), 0)
			if f != null and absf(f.z - p.z) < 2.5 and (best == null or absf(f.z - p.z) < absf(best.z - p.z)):
				best = f
		if best != null:
			return best
	return null


## The place at `on`, or the nearest to it (up to 6 m), to which one can walk from `from`; null when there is none.
## One search: it ends at the nearest place it came to. It may run beside the play (`grid`: the storage).
static func in_walk_of(from: Vector3, on: Vector3, grid = null):
	var r := HeroWay.search(grid if grid != null else Game.storage, from, on, 6.0)
	var way: PackedVector3Array = r.path
	if way.is_empty():
		return null
	return on if r.reached else way[-1] if absf(way[-1].z - on.z) < 2.5 else null


# OURS: `count` monsters no record places, put a few metres from `at` where one walks straight, else at `at` itself.
const FOE_ASIDE := 15.0
func place_foe(actor: int, at: Vector3, count := 1, done := Callable()) -> void:
	var far := Rules.num("world.foe_alone_distance", 6.0)
	var spot = level_floor(at)
	var from: Vector3 = spot if spot != null else at
	# a quest's marker may hang over the floor (1478570: 7 m, by a bough, where the nangari stood out of reach): then where
	# the hero's way to it ends
	if hero != null and is_instance_valid(hero) and count > 0 and from.distance_to(hero.position) < 60.0:
		var to_it := HeroWay.search(Game.storage, hero.position, from, 6.0)
		var way: PackedVector3Array = to_it.path
		if not to_it.reached and not way.is_empty() and Vector2(way[-1].x - from.x, way[-1].y - from.y).length() < FOE_ASIDE:
			from = way[-1]
	var spots := []
	for k in [0, 4, 2, 6, 1, 5, 3, 7]:
		var p := from + Vector3(far, 0, 0).rotated(Vector3(0, 0, 1), TAU * k / 8.0)
		var f = level_floor(p) if Game.storage.nav_straight(from, p) else null
		if f != null:
			spots.append(f)
	if spots.is_empty():
		spots.append(spot if spot != null else at)
	var items := []
	if count == 0:       # a thing, just there
		_place_soon([{"actor": actor, "position": from, "rotation": Quaternion.IDENTITY, "groups": [], "spawner": 0}], done)
		return
	for i in maxi(1, count):
		var to: Vector3 = spots[i % spots.size()]
		var turned := Vector2(from.x - to.x, from.y - to.y)
		items.append({"actor": actor, "position": to, "rotation": Quaternion(Vector3(0, 0, 1), turned.angle()), "groups": [], "spawner": 0})
	print("scenes: %d of monster %d, which no record places, stand at %s (OURS)" % [items.size(), actor, str(items.map(func(e): return (e.position as Vector3).snapped(Vector3.ONE * 0.1)))])
	_place_soon(items,
		func(_res): if done.is_valid(): done.call())


# How many of a lot of `n` a spawner at work puts out now, `alive` of its own standing.
# HYPOTHESIS: one that names neither how many may stand nor how many come in all puts out one lot, no waves: most have every
# number as their kind's record gives it (the three helpers of the succubus in quest 1191367, one a place; taken as "without
# end" 38 came). OURS: where the phase counts more kills than there are spawners, another lot comes once the last has fallen.
static func _lot_now(r: Dictionary, alive: int, n: int) -> int:
	var most := int(r.sp.most_alive)
	var total := int(r.sp.most_total)
	if most <= 0 and total <= 0 and int(r.made) > 0 and (bool(r.get("once", true)) or alive > 0):
		return 0
	if most > 0:
		n = mini(n, most - alive)
	if total > 0:
		n = mini(n, total - int(r.made))
	return n


func _spawn_tick(dt: float) -> void:
	if _spawn_runs.is_empty():
		return
	_spawn_runs = _spawn_runs.filter(func(r): return ((r.going as Callable).call() if not (r.going as Callable).is_null() else int(r.phase) == spawn_phase) and (int(r.sp.most_total) <= 0 or int(r.made) < int(r.sp.most_total)))
	for r in _spawn_runs:
		r.left -= dt
		if r.busy or float(r.left) > 0.0:
			continue
		var alive := 0
		for a in (ambient.actors if ambient != null and is_instance_valid(ambient) else []):
			if int(a.get("spawner", 0)) == int(r.id) and not a.get("dead", false):
				alive += 1
		var n := _lot_now(r, alive, maxi(1, int(_in_range(r.sp.quantity, true))))
		r.left = _in_range(r.sp.every)
		if n <= 0:
			continue
		r.made += n
		r.busy = true
		_place_soon(_a_lot(r.sp, n, int(r.id)), func(_e): r.busy = false)


## The spawners `found` (_spawners_of's entries; "under": who holds what they put out) go to work, for as long as `going` says: the entries of
## _spawn_runs, by which the asker sees what they have put out (local_events.gd).
func run_spawners(found: Array, going: Callable) -> Array:
	var out := []
	for sp in found:
		out.append({"sp": sp, "left": _in_range(sp.delay), "made": 0, "busy": false, "phase": -1, "going": going, "once": true, "id": _spawn_runs.size() + 1 + Time.get_ticks_usec()})
		_spawn_runs.append(out[-1])
	return out


func _place_soon(items: Array, done: Callable) -> void:
	if items.is_empty():
		done.call([])
		return
	while is_inside_tree() and not place_actors(items, done):
		# (someone the play waits for: the worker's next turn is his, before the panels' and the pictures' reading)
		if Game.busy:
			Game.wanted = true
			await Game.first_turn
		else:
			await get_tree().process_frame


## A prefab (a marker set, group 24) put down at `at` (scene space): its actors with a model come
## to life (place_actors), and everything it holds is handed to `done` as
## {"actors": the entries placed, "all": every actor marker of the prefab {id, sno, position,
## rotation, actor_type, gizmo, groups, links} (triggers and location markers too: a boss's
## trigger box and the points it is linked to), "portals", "starts", "areas"}.
## `under`: the node that holds them, in place of the one all such share. False when the worker is busy.
func place_prefab(prefab: int, at: Transform3D, done := Callable(), custom := {}, under: Node3D = null) -> bool:
	if world == null or prefab <= 0:
		return false
	var l := lod
	var tex := tex_max if tex_max >= 0 else Game.scene_texture_size()
	var known := _stream_models.duplicate()
	var amb_known := _amb_clips.duplicate()
	return Game.run(func():
		var d := Gates.blank()
		Gates.collect(Game.storage, prefab, at, d, {}, {}, 1, custom)
		var actors := []
		for a in d.actors:
			# monsters and people (eActorType 1); a gizmo with clips of its own is read as well
			if int(a.sno) > 0 and not (int(a.sno) in actors) and int(a.actor_type) != 4:
				actors.append(int(a.sno))
		return [d, _actors_read(actors, known, amb_known, l, tex)],
		func(r):
			if world == null:
				return
			var d: Dictionary = r[0]
			_actors_keep(r[1])
			if _placed == null or not is_instance_valid(_placed):
				_placed = Node3D.new()
				_placed.name = "PlacedInPlay"
				world.add_child(_placed)
			var holds: Node3D = under if under != null and is_instance_valid(under) else _placed
			var out := []
			var stand := []
			for a in d.actors:
				var ac: Dictionary = _amb_clips.get(int(a.sno), {})
				var model: Node3D = _stream_models.get(_body_key(ac)) if not ac.is_empty() else null
				if model == null:
					continue
				var node: Node3D = _copy_of(model)
				node.transform = Transform3D(Basis(a.rotation as Quaternion) * Basis.from_scale((a.get("scale", Vector3.ONE) as Vector3) * ActorSize.pick(_actor_sizes.get(int(a.sno), Vector2(1, 0)))), a.position as Vector3)
				holds.add_child(node)
				var e: Dictionary = (a as Dictionary).duplicate()
				e["actor"] = int(a.sno)
				e["node"] = node
				e["holder"] = holds
				if ac.has("body"):
					stand.append({"node": node, "holder": holds, "body": ac, "actor": int(a.sno)})
					continue
				e["clips"] = ac
				e["prefab"] = prefab
				out.append(e)
			_ambient_add(out)
			_bodies_add(stand)
			print("scenes: prefab %d put down: %d of its %d actor markers stand" % [prefab, out.size(), (d.actors as Array).size()])
			if done.is_valid():
				done.call({"actors": out, "all": d.actors, "portals": d.portals, "starts": d.starts, "areas": d.areas}))


func _new_stats() -> Dictionary:
	return {"first_cells": {}, "placed": 0, "total": 0, "amb": [], "bodies": [], "late": [], "lights": 0, "effects": 0, "nav_cells": 0, "nav_surfaces": 0,
		"collision_tris": 0, "collision_fields": 0, "box": AABB(), "first": true, "text": ""}


# One layout in the world: its holder with its own model, objects, decals, ground fields, lights and
# effects; its fade volumes and locators. `st` (_new_stats) counts what was made. `late`: a chunk
# that came into reach in play: its objects but the actors wait in their cells (_stream).
func _build_layout(layout: Dictionary, templates: Dictionary, colors: Dictionary, st: Dictionary, streaming: bool, single: bool, late: bool) -> Node3D:
	var up := _model_up
	var c: Dictionary = layout.chunk
	var holder: Node3D = layout.get("holder")
	var waiting := holder != null      # its objects are in their cells or stand (_ground_objects)
	if holder == null:
		holder = Node3D.new()
		holder.transform = Transform3D(Basis(c.rotation), c.position)
		world.add_child(holder)
	layout.erase("holder")
	holder.set_meta("scene_name", String(layout.get("name", "")))   # the HUD's minimap (hud.gd)
	if c.has("mask_size"):
		holder.set_meta("scene_size", Vector2(c.mask_size, c.get("mask_size_y", c.mask_size)))
	if late and c.has("mask"):
		holder.set_meta("map_mask", [c.mask, int(c.mask_w), int(c.mask_h), Vector2(c.mask_size, c.get("mask_size_y", c.mask_size))])
	_cut_changed = true
	for fv in layout.get("fade_volumes", []):
		var at := holder.transform * Transform3D(Basis(fv.rotation), fv.position)
		fade_volumes.append({"inv": at.affine_inverse(), "at": at.origin, "half": fv.scale, "group": int(fv.group), "shape": int(fv.get("shape", 0)),
			"behavior": int(fv.behavior), "id": int(fv.id), "hidden": [], "holder": holder})
	for lc in layout.get("locators", []):
		var at := holder.transform * Transform3D(Basis(lc.rotation), lc.position)
		match int(lc.kind):
			2: camera_markers[int(lc.hash)] = {"at": at, "fov": float(lc.fov)}
			13: camera_paths[int(lc.hash)] = (lc.nodes as Array).map(func(n): return at * (n as Transform3D))
			_: locators[int(lc.hash)] = at
	var own := "%d:0" % int(layout.appearance)
	if templates.get(own) != null:
		holder.add_child(templates[own].duplicate())
	var apps: PackedInt32Array = layout.instances
	var looks: PackedInt32Array = layout.looks
	var xf: PackedFloat32Array = layout.transforms
	var acts: PackedInt32Array = layout.get("instance_actors", PackedInt32Array())
	st.total += apps.size()
	var tq := Time.get_ticks_usec()
	var skip: Array = backdrop.get("skip", [])
	var later: Dictionary = layout.get("later_actors", {})
	var place := holder.transform
	for i in apps.size():
		if not skip.is_empty() and apps[i] in skip:
			continue
		var actor := i < acts.size() and acts[i] > 0
		if waiting and not actor:
			continue
		var key := "%d:%d" % [apps[i], looks[i]]      # (not before: most of a chunk's wait already)
		if (late and not actor) or _stream_later(layout, i):
			var at: Vector3 = place * Vector3(xf[i * 10], xf[i * 10 + 1], xf[i * 10 + 2])
			_stream_wait(at, {"key": key, "layout": layout, "holder": holder, "i": i})
			continue
		if actor and (late or later.has(i) and not (templates.has(key) and (no_ambient or _amb_clips.has(acts[i])))):
			st.late.append({"key": key, "layout": layout, "holder": holder, "i": i, "actor": acts[i],
				"at": place * Vector3(xf[i * 10], xf[i * 10 + 1], xf[i * 10 + 2])})
			continue
		if templates.get(key) == null:
			continue
		if streaming and not actor:
			# in reach from the start, but not where the opening cutscene hides single meshes
			var at: Vector3 = place * Vector3(xf[i * 10], xf[i * 10 + 1], xf[i * 10 + 2])
			if Vector2(at.x, at.y).distance_to(play_at) > STREAM_SINGLE:
				var cell := Vector2i(floori(at.x / STREAM_CELL), floori(at.y / STREAM_CELL))
				if not st.first_cells.has(cell):
					st.first_cells[cell] = []
				st.first_cells[cell].append({"key": key, "layout": layout, "holder": holder, "i": i})
				st.placed += 1
				continue
		if actor:
			_place_actor(layout, holder, i, templates[key], st)
		else:
			_place_instance(layout, holder, i, templates[key])
		st.placed += 1
	Game.prof("scene main: objects placed", tq)
	tq = Time.get_ticks_usec()
	if not colors.has("decals_made"):
		colors["decals_made"] = {}
	decals_placed += Decals.build(holder, layout, colors.get("decals", {}), colors["decals_made"]) if not layout.has("decal_patches") \
			else Decals.build_patches(holder, layout, colors.get("decals", {}), colors["decals_made"], _by_condition)
	Game.prof("scene main: decals", tq)
	tq = Time.get_ticks_usec()
	var made: Array = layout.get("terrain_nodes", [])   # the worker's
	var fields: Array = layout.get("terrains", [])
	for k in fields.size():
		var t: Dictionary = fields[k]
		var ground: MeshInstance3D = made[k] if k < made.size() else _terrain_mesh(t, colors)
		holder.add_child(ground)
		for s: Node in (layout.get("strewn", []) as Array)[k] if k < (layout.get("strewn", []) as Array).size() else []:
			ground.add_child(s)
			if s.has_meta("bed"):
				plants.came_bed(s.get_meta("bed"))
		_shadows().came(ground, false)
		_by_condition(ground, int(t.get("condition", -1)))   # W6w: a prefab's floor stands while its prefab does
		if "--diag-world" in OS.get_cmdline_user_args() and (t.get("water", false) or not t.has("mask")):
			var wp: Vector3 = holder.transform * Vector3(t.position)
			print("diag: terrain %s water %s at %s size %s material %d %s layers %d" % [String(layout.get("name", "")), str(t.get("water", false)), wp, t.size,
				int(t.get("material", 0)), String(Game.storage.sno_info(int(t.get("material", 0))).get("name", "")), PackedInt32Array(t.get("layers", PackedInt32Array())).size()])
		if late or streaming:   # its node holds what was made of these
			for k2 in ["raw", "triangles", "mask", "mask_ids", "clutter"]:
				t.erase(k2)
	layout.erase("terrain_nodes")
	layout.erase("strewn")
	Game.prof("scene main: ground fields", tq)
	tq = Time.get_ticks_usec()
	var coll: Dictionary = layout.get("collision", {})
	for cm in coll.get("meshes", []):
		holder.add_child(_collision_mesh(cm))
		st.collision_tris += int(cm.triangles)
	for hf in coll.get("heightfields", []):
		holder.add_child(_collision_field(hf))
		st.collision_fields += 1
	if layout.has("path"):
		world.add_child(_path_line(layout.path, 0.2 if single else 1.0))  # world metres, not the chunk's
	for nc in layout.get("navigation", []):
		holder.add_child(_navigation_cell(nc))
		st.nav_cells += 1
		st.nav_surfaces += int(nc.surfaces)
	lamps.tidy()
	for l in layout.get("lights", []):
		var n := lamps.world_light(l)
		if n != null:
			holder.add_child(n)
			_by_condition(n, int(l.get("condition", -1)))
			st.lights += 1
	for p in layout.get("particles", []):
		var e: Node3D = _emitter(p)
		if e == null:
			e = _model_particle(p)
		if e != null:
			holder.add_child(e)
			_by_condition(e, int(p.get("condition", -1)))
			st.effects += 1
	for q in layout.get("crowds", []):      # (crowds.gd: read once it is to be seen)
		var there := Crowds.Place.new()
		there.setup(q, tex_max if tex_max >= 0 else Game.scene_texture_size())
		holder.add_child(there)
		_by_condition(there, int(q.get("condition", -1)))
	for f in layout.get("fogs", []):        # W12
		var fog := FogVolumes.make(f)
		if fog != null:
			holder.add_child(fog)
			_by_condition(fog, int(f.get("condition", -1)))
	Game.prof("scene main: lights, effects, the rest", tq)
	if c.has("index") and streaming:
		_chunks[int(c.index)] = {"holder": holder, "layout": layout}
	if layout.get("world_layers", false):
		return holder  # no bounds of their own: the chunks frame the view
	var ce: Vector3 = layout.bounds[0]
	var ex: Vector3 = layout.bounds[1]
	var sb := up * (holder.transform * AABB(ce - ex, ex * 2.0))
	st.box = sb if st.first else (st.box as AABB).merge(sb)
	st.first = false
	if single:
		st.text = "[b]%s[/b] (%d)\nappearance %d, tile %s\n%d markers naming an SNO, %d terrain(s)\n%d nested marker sets and %d actors placed (W3)\n\n[b]Layers[/b]\n" % [
			layout.name, layout.id, layout.appearance, layout.tile, layout.markers.size(), layout.terrains.size(), layout.get("nested", 0), layout.get("actors", 0)]
		for l in layout.layers:
			st.text += "%s: %d instances, %d markers\n" % [l.name, l.instances, l.markers]
	return holder


# The marker actors placed (`items`, _build_layout's) come to life: idle clips, strolls, doors.
func _bodies_add(items: Array) -> void:
	if items.is_empty() or hero == null or ambient == null or not ("bodies" in hero):
		return
	bodies_here().add(items)
	var lie: Array = ambient.felled.list()      # what was broken here before this part of the world was left
	if not lie.is_empty():
		bodies.wake_saved(lie)


func bodies_here() -> Node:
	if bodies == null or not is_instance_valid(bodies):
		bodies = Bodies.new()
		world.add_child(bodies)
	bodies.ambient = ambient
	hero.set("bodies", bodies)
	return bodies


# (`begins`: also with nobody yet, when all come later)
func _ambient_add(items: Array, begins := false) -> void:
	_fx_take()
	for it in items:
		if is_instance_valid(it.get("node")):
			IgcMat.vat_pass(null, it.node, _vat_ids, _vat_mats, true)
	if items.is_empty() and not (begins and ambient == null):
		return
	if ambient == null:
		ambient = AmbientScript.new()
		world.add_child(ambient)
		var st: Dictionary = ambient.setup(Game.storage, items, hero)
		ambient.traversal.hero_actor = play_actor
		_trace("ambient: %d actors placed, %d posed, %d wander, %d NPCs dressed" % [items.size(), st.posed, st.wanderers, int(st.get("dressed", 0))])
		# the fights of the scene's monsters with the hero (combat.gd), run each frame in _process
		combat = null
		if hero != null and "combat" in hero:
			combat = Combat.new(Game.storage)
			combat.attach(ambient, hero)
			combat.busy = func(): return Game.busy
			combat.casts.place = place_actors      # those a monster calls
			combat.job = Game.run   # for what it reads in play (the bar's skills at another rank)
			if not Game.busy_changed.is_connected(_combat_meets):
				Game.busy_changed.connect(_combat_meets)
			hero.set("combat", combat)
			if HeroForm.has(combat, play_actor):
				var form := HeroForm.new()
				hero.add_child(form)
				form.setup(Game.storage, hero, play_actor, _hero_app, Game.run, self, func(): return _hero_hands)
	else:
		ambient.add(items)


func _show(layouts: Array, templates: Dictionary, colors: Dictionary, title: String) -> void:
	var t_show := Time.get_ticks_msec()
	_ground_end()
	if world != null:
		world.queue_free()
	world = Node3D.new()
	viewport.add_child(world)
	var unreadable := 0
	for a in templates.keys():
		if templates[a] == null:
			templates.erase(a)
			unreadable += 1
	var glbs := templates
	var up := _model_up
	world.transform = up
	print("scenes: read in %d ms on the worker, %d models" % [_t_work[1] - _t_work[0], templates.size()])
	print("scenes: %d meshes cast no shadow (under %.1f m or over %.0f m)" % [_models_small, SMALL_CASTER, BIG_CASTER])
	if _models_snowy > 0:
		print("scenes: %d layered materials given their second layer (directional)" % _models_snowy)
	var streaming := play and play_at != Vector2.INF and backdrop.is_empty()
	var st := _new_stats()
	_chunks = {}
	_chunk_early = {}
	_chunk_back = {}
	_packs = {}
	_late = []
	_late_job = {}   # (what it still reads is dropped when it ends)
	_late_queue = []
	_layer_stood = []
	_layer_next = 0
	_layer_went = 0
	_ground_due = NOTHING_DUE
	_stream_job = {}
	_stream_reading = false
	_side_not = {}
	_side_lack = {}
	_bare = false
	_grid_new = {}
	_grid_building = {}
	_grid_has = {}
	_early_there = {}
	_early_new = {}
	_early_asked = {}
	_early_making = false
	_ahead_due = -1
	_ahead_bad = {}
	_ground_turn = false
	_grid_urgent = false
	_look_urgent = false
	_ground_near = false
	Game.keep_for_ground(false)
	_store_left = false
	_store_more()
	_head_at = Vector2.INF
	_always_acts = {}
	_always_layouts = []
	_vat_list = []
	_vat_at = 0
	_vat_apply = false
	_vat_of_mesh = {}
	_cut = {}
	_cut_changed = true
	_sweeping = []
	for t in _models_dying:
		t.free()
	_models_dying = []
	_amb_clips = layouts[0].get("ambient", {}) if not layouts.is_empty() else {}
	_colors = colors
	_stream_models = templates if streaming else {}
	for layout in layouts:
		_build_layout(layout, templates, colors, st, streaming, layouts.size() == 1, false)
		if streaming and not (layout.chunk as Dictionary).has("index"):
			_layer_keeps(layout)
	if streaming:   # clips read for no chunk's own actor
		var theirs := {}
		for layout in layouts:
			if (layout.chunk as Dictionary).has("index") or LAYER_FAR > 0.0:   # (the layers' that stay: _layer_keeps)
				for a in layout.get("instance_actors", PackedInt32Array()):
					theirs[a] = true
		for a in _amb_clips:
			if not theirs.has(int(a)):
				_always_acts[int(a)] = true
	var box: AABB = st.box
	var first: bool = st.first
	var placed: int = st.placed
	var total: int = st.total
	var text: String = st.text
	var lights_placed: int = st.lights
	var effects_placed: int = st.effects
	var nav_cells: int = st.nav_cells
	var nav_surfaces: int = st.nav_surfaces
	var collision_tris: int = st.collision_tris
	var collision_fields: int = st.collision_fields
	var tq := Time.get_ticks_usec()
	for layout in layouts:
		if layout.has("hero") and not (layout.hero.glbs as Array).is_empty():
			# the parts' GLBs keep their Y-up turn (the templates' is undone above): turned back
			# here, or the world's turn tips the hero over
			var body := Node3D.new()
			var parts := HeroBody.assemble(layout.hero.glbs, layout.hero.info)
			parts.transform = up.affine_inverse()
			body.add_child(parts)
			_make_hero(body, layout.hero.clips, box if not first else AABB(), up)
		elif layout.has("hero") and templates.has("%d:0" % int(layout.hero.app)):
			_make_hero(templates["%d:0" % int(layout.hero.app)].duplicate(), layout.hero.clips, box if not first else AABB(), up)
		if layout.has("hero"):
			_always_keys["%d:0" % int(layout.hero.app)] = true
		if layout.has("walker") and templates.has("%d:0" % int(layout.walker.app)):
			_make_walker(templates["%d:0" % int(layout.walker.app)].duplicate(), layout.walker.clip, layout.path)
	# sound in play: the music and ambience of the place (area_sound.gd), the hero's steps (step_sound.gd)
	for old in [area_sound, step_sound, clip_sound]:
		if old != null and is_instance_valid(old):
			old.queue_free()
	area_sound = null
	step_sound = null
	clip_sound = null
	devices = null
	if hero != null and layouts[0].has("area_sound"):
		Game.setup_audio()   # the Music and SFX buses (also made by the menu)
		area_sound = AreaSound.new()
		area_sound.run_async = Game.run
		add_child(area_sound)
		area_sound.setup(Game.storage, layouts[0].area_sound, hero)
		devices = Devices.new(Game.storage)
		devices.add(layouts[0].get("devices", {}))
		step_sound = StepSound.new()
		add_child(step_sound)
		step_sound.setup(Game.storage, hero, layouts[0].step_sound, area_sound)
		step_sound.stepped.connect(_stepped)
		# the sounds of the clips the hero and the monsters play, and of blows (clip_sound.gd)
		clip_sound = ClipSound.new()
		clip_sound.run_async = Game.run
		add_child(clip_sound)
		clip_sound.stepped.connect(_stepped)
		var hero_anims := {}
		for cn in layouts[0].step_sound.get("clips", {}):
			hero_anims[cn] = int(layouts[0].step_sound.clips[cn].anim)
		clip_sound.setup(Game.storage, area_sound, hero, self, int(layouts[0].step_sound.get("actor", -1)), hero_anims)
		var hcs: Dictionary = layouts[0].get("hero_clip_sound", {})
		if not hcs.is_empty() and int(hcs.actor) == int(clip_sound.hero_actor):
			print("scenes: the hero's clip sounds read with the world: %d sound files, %d ms with their data, %d new" % [(hcs.streams as Dictionary).size(), int(hcs.ms), area_sound.take_streams(hcs.streams)])
			clip_sound.take(int(hcs.actor), hcs.data)
		# the monsters' clip sounds read with the world (_read_ambient)
		for act in _amb_clips:
			if (_amb_clips[act] as Dictionary).has("clip_streams"):
				print("scenes: actor %d's clip sounds read with the world: %s, %d new" % [int(act), String(_amb_clips[act].get("clip_streams_note", "")), area_sound.take_streams(_amb_clips[act].clip_streams)])
			if (_amb_clips[act] as Dictionary).has("clip_sound"):
				clip_sound.take(int(act), _amb_clips[act].clip_sound)
	Game.prof("scene main: hero", tq)
	tq = Time.get_ticks_usec()
	_ambient_add(st.amb, not (st.late as Array).is_empty())
	spawn_ahead = layouts[0].get("spawn_ahead", []) if not layouts.is_empty() else []
	_bodies_add(st.bodies)
	_late_add(st.late)
	Game.prof("scene main: marker actors", tq)
	tq = Time.get_ticks_usec()
	if not (st.first_cells as Dictionary).is_empty():
		for u in _stream_units((st.first_cells as Dictionary).values()):
			if u.has("all"):
				_place_many(u)
			else:
				_place_instance(u.layout, u.holder, int(u.i), templates[u.key])
	Game.prof("scene main: objects placed", tq)
	print("scenes: load of %d scenes, %d ms since asked" % [layouts.size(), Time.get_ticks_msec() - _t_asked])
	Game.prof_dump("scene ")
	Game.prof_dump("models: ")
	if not streaming:
		for t in templates.values():
			t.free()
	else:
		_stream_up = up
		print("scenes: %d fade volumes; fade groups with props %s" % [fade_volumes.size(), fade_nodes.keys()])
		print("scenes: shown in %d ms: %d objects placed, %d wait in %d cells until the hero comes within %.0f m; %d of the world's %d chunks" % [
			Time.get_ticks_msec() - t_show, placed, _stream_count, _stream_cells.size(), STREAM_NEAR, _chunks.size(), world_chunks.size()])
	if not backdrop.is_empty():
		_backdrop_camera()
		var t_end := Time.get_ticks_msec()
		print("backdrop %d: waited %d ms, read %d ms (worker), built %d ms (main), %d models, %d placed" % [int(backdrop.scene),
			_t_work[0] - _t_asked, _t_work[1] - _t_work[0], t_end - t_show, glbs.size(), placed])
		_fx_apply_found()
		_vat_scan = true
		backdrop_ready.emit(world)
		return
	_vat_scan = true
	if night:
		sun.light_energy = 0.04
		env_node.environment.ambient_light_color = Color(0.06, 0.07, 0.1)
	if top_view:
		camera.pitch = -1.45
	if yaw != INF:
		camera.yaw = yaw
	camera.frame(box)
	if aim != Vector3.INF:
		camera.target = up * aim
	camera.distance *= zoom
	if hero != null:
		# M7: the follow camera, placed by the game's observer
		_play_camera(up)
		if yaw != INF:
			camera.yaw = yaw
		hero._follow()
	camera._apply()
	world_shown.emit()
	var head := title if title != "" else String(layouts[0].name)
	info.text = "[b]%s[/b]\n%d of %d instances placed, %d distinct models, %d unreadable\n%d lights, %d particle emitters\n\n" % [head, placed, total, glbs.size(), unreadable, lights_placed, effects_placed] + text
	status.text = "%s: %d models placed." % [head, placed]
	_trace("%s: %d placed, %d distinct, %d unreadable" % [head, placed, glbs.size(), unreadable])
	_trace("%d lights, %d particle emitters (%d particle systems read)" % [lights_placed, effects_placed, particle_defs.size()])
	if show_navigation:
		_trace("navigation: %d cells, %d voxel surfaces" % [nav_cells, nav_surfaces])
	if show_collision:
		_trace("collision: %d triangles, %d height fields" % [collision_tris, collision_fields])
	if shot_path != "" and hero != null:
		await _play_check()
		return
	if shot_path != "":
		if walker != null and walk_time >= 0.0:
			walker_t = walk_time
			_walk(0.0)
			if walker_player != null:
				walker_player.seek(minf(walk_time, walker_player.current_animation_length) if not walker_root.is_empty() else fmod(walk_time, walker_player.current_animation_length), true)
			if aim == Vector3.INF:
				camera.target = up * (walker.position + Vector3(0, 0, 1))
				camera._apply()
		await get_tree().process_frame
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := viewport.get_texture().get_image()
		img.save_png(shot_path)
		print("screenshot: ", shot_path)
		get_tree().quit()


# G8 (Claude): after the quest progress changed (Game.storage.set_quest_progress), shows the props
# and actors whose condition now holds and hides the others. Returns {"shown": n, "hidden": n}.
# The conditions are read by the worker, whose turn this may not be: `done` is told then, with that
# dictionary and "stale": whether an obstacle of the walk grid is decided otherwise (SwStorage.nav_stale).
# `progress` is that quest progress and `next` those that may come after it (the quest's other phases): what they
# show is read ahead while nobody waits for the worker, and shown at once when it comes; the answers of then follow.
func show_conditions(done := Callable(), progress := {}, next := []) -> void:
	conditions_changed()
	var ahead: Dictionary = _cond_ahead.get(str(progress), {})
	if not next.is_empty():   # (none named: another count in the same phase, those read ahead stand)
		_cond_ahead = {}
		_cond_next = next
	if not ahead.is_empty():
		_cond_known = ahead.duplicate()
		_conditions_shown(ahead)
	for c in cond_nodes:
		_cond_ask[int(c)] = true
	_cond_done = done
	_cond_all = true   # (asked from the next frame on: what begins the phase reads here and now)


# The quest progress is another: what was known of the conditions no longer stands.
func conditions_changed() -> void:
	_cond_known = {}
	_cond_turn += 1


# What is asked of the records while the play goes on and is not known yet: the worker reads it in one job when
# it is free. A node whose condition is not known is hidden until it is; an effect comes when it is read.
var _cond_known := {}      # condition -> whether it holds, for the quest progress of now
var _cond_ask := {}        # those to ask
var _cond_turn := 0        # goes up with the quest progress: an answer for the former one is asked again
var _cond_all := false     # show_conditions waits to tell
var _cond_done := Callable()
var _cond_next := []       # quest progresses to read ahead for
var _cond_ahead := {}      # a quest progress as text -> {condition -> whether it holds with it}
var _particle_ask := {}    # particle -> [[place, into]]
var _asked_on := false     # the worker reads them
# As soon as the worker is free and before all others: looked at in the frames alone, those who take it at that very
# moment one after another (the list of all items) held a phase's conditions up for 20 s.
func _asked_turn() -> void:
	if is_inside_tree():
		_asked_tick()


func _asked_tick() -> void:
	if _asked_on:
		return
	if _cond_ask.is_empty() and _particle_ask.is_empty() and not _cond_all:
		if not _cond_next.is_empty() and Game.worker_free():
			_read_next_conditions()
		return
	if not Game.worker_free():
		Game.wanted = true
		return
	var conds := _cond_ask.keys()
	var parts := _particle_ask.keys().filter(func(p): return not particle_defs.has(p))
	var turn := _cond_turn
	var all := _cond_all
	_asked_on = Game.run(func():
		var holds := {}
		for c in conds:
			holds[c] = bool(Game.storage.condition_holds(int(c)))
		var defs := {}
		for p in parts:
			defs[p] = Game.storage.particle(int(p))
		return [holds, defs, all and bool(Game.storage.nav_stale())],
		func(r):
			_asked_on = false
			particle_defs.merge(r[1])
			for p in _particle_ask.keys():
				if particle_defs.has(p):
					var places: Array = _particle_ask[p]
					_particle_ask.erase(p)
					for x in places:
						if is_instance_valid(x[1]):
							spawn_particle(int(p), x[0], x[1])
			if turn != _cond_turn:
				return   # (they are asked still)
			_cond_known.merge(r[0], true)
			var n := _conditions_shown(r[0])
			for c in r[0]:
				_cond_ask.erase(c)
			if all:
				_cond_all = false
				n["stale"] = r[2]
				if _cond_done.is_valid():
					_cond_done.call(n))


# One of the quest progresses that may come next, for the conditions of what stands now.
func _read_next_conditions() -> void:
	if cond_nodes.is_empty() or not Game.storage.has_method("conditions_with"):
		_cond_next = []
		return
	var progress: Dictionary = _cond_next[0]
	var conds := PackedInt32Array(cond_nodes.keys())
	var turn := _cond_turn
	_asked_on = Game.run(func(): return Game.storage.conditions_with(conds, progress),
		func(r: Dictionary):
			_asked_on = false
			if turn == _cond_turn:
				_cond_ahead[str(progress)] = r
				_cond_next.pop_front())


# The conditions of a layout just read, asked at once: known when its objects come into reach.
func _conditions_ahead(layout: Dictionary) -> void:
	for c in Array(layout.get("instance_conditions", PackedInt32Array())) + layout.get("terrains", []).map(func(t): return int(t.get("condition", -1))):
		if c > 0 and not _cond_known.has(c):
			_cond_ask[int(c)] = true


func _conditions_shown(holds: Dictionary) -> Dictionary:
	var r := {"shown": 0, "hidden": 0}
	for c in holds:
		var on: bool = holds[c]
		if not cond_nodes.has(c):
			continue
		for n in cond_nodes[c]:
			if is_instance_valid(n) and (n as Node3D).visible != on:
				(n as Node3D).visible = on
				r["shown" if on else "hidden"] += 1
	return r


# Layered world materials with a directional second layer (scene_def_global_layered_2_
# directional_blend: Frac_Rock_Edge_B_Snowy's snow on its upper faces). The model's material
# is layer 1 alone (A9g); layer 2 (slot 13) goes on as a next pass, weighted by the face's
# turn towards layered_directional_vector_2 (game axes, turned by `up` into the world's).
const LayeredSnowShader = preload("res://viewer/layered_snow.gdshader")
const LAYER2_KEPT := "layer2p_%d"
var _layer2 := {}   # material id -> ShaderMaterial, or null
var _layer2_tex := {}   # hash of a second layer's picture -> WeakRef of its one texture

# G8: a node there only while its condition holds (its marker's, its layer's, or both)
func _by_condition(node: Node3D, cond: int) -> void:
	if cond <= 0:
		return
	if not cond_nodes.has(cond):
		cond_nodes[cond] = []
	cond_nodes[cond].append(node)
	if not _cond_known.has(cond):
		if Reading.may():
			_cond_known[cond] = bool(Game.storage.condition_holds(cond))
		else:
			_cond_ask[cond] = true
	node.visible = _cond_known.get(cond, false)


# Ours: a mesh whose box is under SMALL_CASTER metres on its longest side (bushes, rocks, snow
# piles, grass) casts no shadow. The forest of the opening put 28 000 objects and 11 million
# triangles into the sun's shadow each frame (13 frames a second); the trees' and the riders'
# shadows are what shows.
# So do sheets over BIG_CASTER metres (the ground itself): without them the opening's shot with
# the raven looks the same and the graphics card needs 62 ms a frame, not 79.
const SMALL_CASTER := 2.0
const BIG_CASTER := 50.0
static func _no_small_shadows(root: Node) -> int:
	var n := 0
	var list: Array = root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		list.append(root)
	for mi: MeshInstance3D in list:
		var size := mi.get_aabb().get_longest_axis_size() if mi.mesh != null else 0.0
		if mi.mesh != null and (size < SMALL_CASTER or size >= BIG_CASTER) and mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if size < SMALL_CASTER:
				mi.add_to_group("small_casters", true)   # back on beside a cutscene's light (igc_player.gd _light_casters)
			n += 1
	return n


var _hazes := {}                     # material -> what IgcMat.volume_data says of it (under _layer2_lock)
var _layer2_lock := Mutex.new()      # two threads make models at once (_side_go)
func _layered_snow(scene: Node, up: Basis, from = null) -> int:      # `from`: the reader of another thread than the worker
	_layer2_lock.lock()
	var st = from if from != null else Game.storage
	var n := _layered_snow_on(scene, up, st)
	_layer2_lock.unlock()
	var app := int(scene.get_meta("app", 0))
	if app > 0 and Plants.on():      # a plant: the wind moves it, what lies on it too
		Plants.dress(scene, Game.kept_as(PLANT_KEPT % app, "", func(): return Plants.kept(st.record_json(app))))
	return n


# Whether a model's second layers can be told without the game's files.
func _snow_known(scene: Node) -> bool:
	if int(scene.get_meta("app", 0)) > 0 and Plants.on() and not Game.var_known(PLANT_KEPT % int(scene.get_meta("app"))):
		return false
	for node in scene.find_children("*", "MeshInstance3D", true, false):
		var mesh := (node as MeshInstance3D).mesh
		for i in (mesh.get_surface_count() if mesh != null else 0):
			var m := mesh.surface_get_material(i) as BaseMaterial3D
			if m == null or not m.resource_name.begins_with("material_"):
				continue
			var id := int(m.resource_name.trim_prefix("material_"))
			if m.albedo_texture == null and not Game.var_known("volume_%d" % id):
				return false
			var is_one: int = Game.flag_known("directional_blend_%d" % id)
			if is_one < 0 or (is_one == 1 and not Game.var_known(LAYER2_KEPT % id)):
				return false
	return true


func _layered_snow_on(scene: Node, up: Basis, st) -> int:
	var n := 0
	for node in scene.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i) as BaseMaterial3D
			if m == null or not m.resource_name.begins_with("material_") or m.next_pass != null:
				continue
			var id := int(m.resource_name.trim_prefix("material_"))
			if m.albedo_texture == null:
				if not _hazes.has(id):
					_hazes[id] = Game.kept_var("volume_%d" % id, func(): return IgcMat.volume_data(st, id))
				var haze: Dictionary = _hazes[id]
				if not haze.is_empty():
					var hm := IgcMat.volume_material(haze, mi.mesh.get_aabb())
					hm.resource_name = m.resource_name
					mi.mesh.surface_set_material(i, hm)
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					continue
			if not _layer2.has(id):
				_layer2[id] = _layer2_material(id, up, st)
			if _layer2[id] != null:
				var sm: ShaderMaterial = _layer2[id]
				# the mesh's own normal map (slot 3) is the model's already
				if sm.get_shader_parameter("mesh_normal") == null and m.normal_texture != null and Rules.flag("world.layer2_normals", true):
					sm.set_shader_parameter("mesh_normal", m.normal_texture)
					sm.set_shader_parameter("has_mesh_normal", 1.0)
				sm.set_shader_parameter("base_rough", m.roughness)
				m.next_pass = sm
				n += 1
	return n


func _layer2_material(id: int, up: Basis, st) -> ShaderMaterial:
	# Most materials are not of this shader, and reading every material's record took 14 to 20 s of
	# a load: the answer is kept on the disk, and so is what the second layer is made of.
	if not Game.kept_flag("directional_blend_%d" % id, func(): return String(st.record_json(id)).contains("directional_blend")):
		return null
	var k: Dictionary = Game.kept_var(LAYER2_KEPT % id, func(): return _layer2_data(id, st))
	if k.is_empty():
		return null
	# a layer that covers nothing, and no colour over the first one: nothing is drawn
	var held := _layer2_picture(k.get("layer2"))
	var covers := held != null and (1.0 + float(k.bias)) * float(k.power) > 0.0
	if not covers and (k.tints as Array).is_empty() and is_equal_approx(float(k.bright), 1.0):
		return null
	var sm := ShaderMaterial.new()
	sm.shader = LayeredSnowShader
	sm.set_shader_parameter("has_layer2", 1.0 if covers else 0.0)
	sm.set_shader_parameter("layer2", held)
	sm.set_shader_parameter("tiling", k.tiling)
	sm.set_shader_parameter("dir", (up * (k.dir as Vector3)).normalized())
	sm.set_shader_parameter("bias", float(k.bias))
	sm.set_shader_parameter("power", float(k.power))
	sm.set_shader_parameter("brightness", float(k.bright))
	sm.set_shader_parameter("weight_by_normal", 1.0 if Rules.flag("world.layer2_weight_by_normals", true) else 0.0)
	var mask := _layer2_picture(k.get("mask"))
	if mask != null:
		sm.set_shader_parameter("mask", mask)
		sm.set_shader_parameter("mask_influence", float(k.mask_influence))
		sm.set_shader_parameter("mask_invert", float(k.mask_invert))
	var height := _layer2_picture(k.get("height"))
	if height != null:
		sm.set_shader_parameter("height", height)
		sm.set_shader_parameter("height_tiling", k.height_tiling)
		sm.set_shader_parameter("height_intensity", float(k.height_intensity))
		sm.set_shader_parameter("height_invert", float(k.height_invert))
	if Rules.flag("world.layer2_colors", true):
		for c: Dictionary in k.tints:
			if c.name == "directional" or mask != null:      # (edges and hollows are the mask's)
				sm.set_shader_parameter(String(c.name) + "_color", c.color)
				sm.set_shader_parameter(String(c.name) + "_way", c.way)
				if c.has("dir"):
					sm.set_shader_parameter("directional_dir", (up * (c.dir as Vector3)).normalized())
	if Rules.flag("world.layer2_normals", true):
		sm.set_shader_parameter("overwrite", float(k.overwrite))
		sm.set_shader_parameter("rough_mult", float(k.rough_mult))
		for e in [["layer2_normal", "normal"], ["layer2_rough", "rough"]]:
			var t := _layer2_picture(k.get(e[1]))
			if t != null:
				sm.set_shader_parameter(e[0], t)
				sm.set_shader_parameter("has_" + String(e[0]), 1.0)
		if mask != null:
			sm.set_shader_parameter("ao_influence", clampf(float(k.ao), 0.0, 1.0))
	return sm


# One texture for the materials whose second layer is the same picture (a load's 241 materials
# each made their own of a few pictures of snow, a megabyte each): found by the picture's bytes.
func _layer2_picture(d) -> Texture2D:
	var img: Image = Game.img_unpack(d)
	if img == null:
		return null
	var key := hash((d as Dictionary).get("data"))
	var held: Texture2D = (_layer2_tex[key] as WeakRef).get_ref() if _layer2_tex.has(key) else null
	if held == null:
		held = ImageTexture.create_from_image(img)
		_layer2_tex[key] = weakref(held)
	return held


# From the material's record: the second layer's pictures (colour 13, normal 48, roughness 113, the mask's
# green of 108; with mipmaps) and its values; {} when the material has none. A value the material leaves
# out is its shader's default (scene_def_gbuff_layered_2_directional_blend, 227500: tUsed*MaterialValues).
func _layer2_data(id: int, st) -> Dictionary:
	var r = JSON.parse_string(st.record_json(id))
	if not (r is Dictionary):
		return {}
	var u: Dictionary = r.get("tUberMaterial", {})
	if not String(u.get("snoShaderMap", {}).get("name", "")).contains("directional_blend"):
		return {}
	var slots := {}
	for e in u.get("ptMatTexList", []):
		if e.get("tMatTex", {}).get("snoTex") is Dictionary:
			slots[int(e.get("eShaderTex", -1))] = int(e.tMatTex.snoTex.get("sno", -1))
	var tex := int(slots.get(13, -1))
	var v := {}
	for blk in u.get("ptRunTimeMaterialValues", []):
		for arr in (blk as Dictionary).values():
			if arr is Array:
				for e in arr:
					var tv: Dictionary = e.get("tValue", e) if e is Dictionary else {}
					var nm = tv.get("snoMaterialValue")
					if nm is Dictionary:
						v[String(nm.get("name", ""))] = tv.get("value")
	var num := func(n: String, other: float) -> float: return float(v.get(n, other)) if v.get(n) != null else other
	var color := func(n: String) -> Vector3:
		var c = v.get(n)
		return Vector3(float(c[0]), float(c[1]), float(c[2])) if c is Array and c.size() >= 3 else Vector3.ONE
	# The values without "_2" are a colour laid by direction over the first layer (the one-layer shader
	# scene_def_global_layered_directional_blend, 286042, has them alone), and "Env Use Directional Color" is off by
	# default in the one of two layers.
	var tints := []
	var two := String(u.snoShaderMap.name).contains("layered_2")
	if num.call("Env Use Directional Color", 0.0 if two else 1.0) > 0.0 and num.call("layered_directional_opacity", 1.0) > 0.0:
		tints.append({"name": "directional", "color": color.call("layered_directional_color"),
			"way": Vector3(num.call("layered_directional_bias", 0.0), num.call("layered_directional_power", 1.0), num.call("layered_directional_opacity", 1.0)),
			"dir": Vector3(num.call("layered_directional_vector_x", 0.0), num.call("layered_directional_vector_y", 0.0), num.call("layered_directional_vector_z", 1.0))})
	for n in ["cavity", "edge"]:
		var way := Vector3(num.call("layered_%s_color_min" % n, 0.5), num.call("layered_%s_color_max" % n, 1.0), num.call("layered_%s_color_opacity" % n, 1.0))
		if way.z > 0.0 and way.x != way.y:
			tints.append({"name": n, "color": color.call("layered_%s_color" % n), "way": way})
	var img := _layer2_image(st, tex, 2, Image.FORMAT_RGBA8)
	var dir := Vector3(num.call("layered_directional_vector_2_x", 0.0), num.call("layered_directional_vector_2_y", 0.0), num.call("layered_directional_vector_2_z", 1.0))
	if v.get("layered_directional_vector_2") is Array:
		dir = color.call("layered_directional_vector_2")
	var far: float = num.call("layered_directional_height_intensity_2", 1.0)
	return {"layer2": Game.img_pack(img), "normal": Game.img_pack(_layer2_image(st, int(slots.get(48, -1)), 2, Image.FORMAT_RG8)),
		"rough": Game.img_pack(_layer2_image(st, int(slots.get(113, -1)), 2, Image.FORMAT_R8)),
		"mask": Game.img_pack(_layer2_image(st, int(slots.get(108, -1)), 2, Image.FORMAT_RGB8)),
		"height": Game.img_pack(_layer2_image(st, int(slots.get(11, -1)) if far > 0.0 else -1, 3, Image.FORMAT_R8, true)),
		"height_intensity": clampf(far, 0.0, 1.0), "height_invert": num.call("layered_directional_height_invert_2", 0.0),
		"height_tiling": Vector2(num.call("Layer 1 - U Scale", 1.0), num.call("Layer 1 - V Scale", 1.0)) * num.call("layered_tiling_1", 1.0),
		"mask_influence": clampf(num.call("Env Directional Blend Mask1B Influence", 0.0), 0.0, 1.0), "mask_invert": num.call("Env Directional Blend Mask1B Invert", 0.0),
		"ao": num.call("Env AO from Mask 1 Influence", 0.0), "overwrite": num.call("Env Normal Blend Overwrite Strength", 0.0),
		"rough_mult": num.call("layered_roughness_multiplier", 1.0), "tints": tints, "bright": maxf(num.call("Env Albedo Brightness", 1.0), 0.0),
		"tiling": Vector2(num.call("Layer 2 - U Scale", 1.0), num.call("Layer 2 - V Scale", 1.0)) * num.call("layered_tiling_2", 1.0),
		"dir": dir, "bias": num.call("layered_directional_bias_2", 0.0), "power": num.call("layered_directional_power_2", 1.0)}


# A picture of the layer at its mip `from` (ours: 2, the height 3), kept in `format`; with `alpha` its
# alpha alone (the height beside a colour). null when there is none.
func _layer2_image(st, tex: int, from: int, format: int, alpha := false) -> Image:
	if tex <= 0:
		return null
	var d: Dictionary = st.texture_image(tex, from)
	if d.is_empty():
		d = st.texture_image(tex, 0)
	if d.is_empty():
		return null
	var px: PackedByteArray = d.rgba
	var img := Image.create_from_data(int(d.width), int(d.height), false, Image.FORMAT_RGBA8, px)
	if alpha:
		# read as two channels, then the second kept
		img.convert(Image.FORMAT_LA8)
		var two := img.get_data()
		var one := PackedByteArray()
		one.resize(two.size() / 2)
		for i in one.size():
			one[i] = two[i * 2 + 1]
		img = Image.create_from_data(int(d.width), int(d.height), false, Image.FORMAT_R8, one)
	img.convert(format)
	img.generate_mipmaps()
	return img

