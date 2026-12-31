extends Control
# Pictures of the placed lights (docs/09_world.md W7c) at the strongest lamps of a few places, by night and by day, each three
# times: "a" as they were (intensity / 50, held to 0.05-8), "b" by lamps.gd, "c" by lamps.gd at half of lights.world_share;
# with the time of a frame beside each. Needs a window; the pictures are the game's and stay on this disk.
#   Godot --path . res://viewer/checks/light_shots.tscn -- --shots-to=<folder> [--place=<n>] --game=<dir> --defs=<definitions.json>
const Weather = preload("res://viewer/weather.gd")
const Lamps = preload("res://viewer/lamps.gd")
const Reading = preload("res://viewer/reading.gd")
const Scenes := preload("res://viewer/scenes.tscn")
const SCENE_GROUP := 33
const WEATHER_GROUP := 47
const LONGEST := 150.0      # s for one place
# [name, the viewer's argument ("scene:<name>" is looked up), its weather]
const PLACES := [
	["hut", "scene:Sanctuary_Eastern_Continent_N14_E09", "weather_Hawezar_physical"],
	["swamp", "scene:Sanctuary_Eastern_Continent_N10_E05", "weather_Hawezar_physical"],
	["temple", "--scene=952268", "weather_dungeon_generic"],
	["cellar", "--dungeon=1198264,1,2", "weather_dungeon_generic"],
]
var to := ""
var only := -1
var fogs := {}


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots-to="):
			to = a.trim_prefix("--shots-to=")
		elif a.begins_with("--place="):
			only = int(a.trim_prefix("--place="))
	if to == "":
		print("light_shots: --shots-to=<folder> is needed")
		get_tree().quit(2)
		return
	DirAccess.make_dir_recursive_absolute(to)
	Game.opened.connect(func(_ok, _m): _run(), CONNECT_ONE_SHOT)
	if Game.is_open:
		_run()
	else:
		Game.open(Game.game_dir)


var _ran := false
func _run() -> void:
	if _ran:
		return
	_ran = true
	for group in [SCENE_GROUP, WEATHER_GROUP]:   # before the viewer's own reading begins
		for e in Game.storage.toc_entries(group):
			_ids["%d %s" % [group, String(e.name).to_lower()]] = int(e.id)
	for i in PLACES.size():
		if only < 0 or only == i:
			await _place(PLACES[i])
	print("light_shots: done")
	get_tree().quit()


var _ids := {}       # "group name" -> SNO
func _id_of(group: int, named: String) -> int:
	return int(_ids.get("%d %s" % [group, named.to_lower()], 0))


func _place(p: Array) -> void:
	var arg := String(p[1])
	if arg.begins_with("scene:"):
		arg = "--scene=%d" % _id_of(SCENE_GROUP, arg.trim_prefix("scene:"))
	Game.extra_args = PackedStringArray([arg])
	var v = Scenes.instantiate()
	v.cmdline_args = false
	var shown := [false]
	v.world_shown.connect(func(): shown[0] = true)
	add_child(v)
	var t0 := Time.get_ticks_msec()
	while not shown[0] and Time.get_ticks_msec() - t0 < LONGEST * 1000.0:
		await get_tree().process_frame
	print("light_shots: %s %s in %d ms, lights %s" % [p[0], "stands" if shown[0] else "DID NOT COME", Time.get_ticks_msec() - t0, v.lamps.count()])
	if shown[0]:
		# the strongest lamp, and the strongest one far from it
		var by: Array = v.lamps._all.filter(func(e): return e.node is OmniLight3D and e.radius >= 3.0 and e.node.is_inside_tree())
		if by.is_empty():
			by = v.lamps._all.filter(func(e): return e.node.is_inside_tree())
		by.sort_custom(func(a, b): return a.top > b.top)
		var at := []
		for e in by:
			if at.size() < 2 and at.all(func(q): return q.distance_to(e.node.global_position) > 12.0):
				at.append(e.node.global_position)
		var sno := _id_of(WEATHER_GROUP, p[2])
		for tod in [0.0, 0.5]:
			while not Reading.may():      # the worker reads what the place still brings
				await get_tree().process_frame
			var w := Weather.read(Game.storage, sno, tod)
			if w.is_empty():
				print("light_shots: no weather ", p[2])
				break
			w["underground"] = p[0] in ["temple", "cellar"]
			Weather.apply(v, w, fogs)
			for i in at.size():
				v.camera.target = at[i]
				v.camera.distance = 9.0
				v.camera.pitch = -0.7
				v.camera._apply()
				for way in ["a", "b", "c"]:
					await _shot(v, way, "%s_%d_%s_%s.png" % [p[0], i, "night" if tod == 0.0 else "day", way])
	fogs.clear()
	v.queue_free()
	await get_tree().process_frame


func _shot(v, way: String, file: String) -> void:
	var share: float = Lamps.WORLD_SHARE
	if way == "c":
		Lamps.WORLD_SHARE = share * 0.5
	for e in v.lamps._all:
		if is_instance_valid(e.node):
			v.lamps._set_light(e)
			if way == "a":
				e.node.set("omni_attenuation" if e.node is OmniLight3D else "spot_attenuation", 2.0)
				e.node.light_energy = clampf(e.intensity / 50.0, 0.05, 8.0)
	v.lamps._to_turn.clear()
	var held: Array = v.lamps._moving
	if way == "a":
		v.lamps._moving = []
		v.lamps._near.clear()
	for i in 10:
		await get_tree().process_frame
	var t0 := Time.get_ticks_usec()
	for i in 30:
		await get_tree().process_frame
	var ms := (Time.get_ticks_usec() - t0) / 30000.0
	print("light_shots: %s frame %.2f ms, near %d" % [file, ms, v.lamps.count().near])
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		v.viewport.get_texture().get_image().save_png(to.path_join(file))
	v.lamps._moving = held
	v.lamps._look = 0.0
	Lamps.WORLD_SHARE = share
