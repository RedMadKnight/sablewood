extends SceneTree
## Check of the hero's model in the character panel: the game's own world of it (ui_inventory.gd _doll_room):
##   godot --path . --script res://viewer/checks/check_doll.gd -- <game dir> <definitions> <class sno[f],...> [picture folder]
## Without a window: what the records give for each class, its room's lamps and the hero's height in the picture. With one: the world is read, the model stands in it,
## a drag turns it, and a picture of each class is saved.
var _fails := 0
var _female := false                         # "<class sno>f": the class's woman


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var a := OS.get_cmdline_user_args()
	var game = root.get_node_or_null("Game")
	var s = game.storage if game != null else null
	if s == null or a.size() < 3 or not s.open(a[0]) or not s.load_definitions(a[1]):
		print("check: FAIL storage")
		quit(1)
		return
	s.set_locale("plPL")
	game.is_open = true
	game.has_definitions = true
	var items = load("res://viewer/items.gd").new(s)
	items.index_step(-1)
	var Look = load("res://viewer/inventory_look.gd")
	var windowed := DisplayServer.get_name() != "headless"
	root.size = Vector2i(1600, 1000)
	var bg := ColorRect.new()
	bg.color = Color(0.22, 0.25, 0.27)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var ui = ClassDB.instantiate("SwUi")
	ui.build_frames(s)
	for c in a[2].split(","):
		var cls := int(c.trim_suffix("f"))
		_female = c.ends_with("f")
		var inv = load("res://viewer/inventory.gd").new(s, items, cls, 60)
		inv.fill_starting(1)
		var screen = load("res://viewer/ui_inventory.gd").new()
		root.add_child(screen)
		_say(screen.setup(s, ui, items, inv, {"name": "Sablewood"}), "class %d: the panel" % cls)
		while screen._storage_busy():          # the panel reads ahead on the worker
			await process_frame
		var t := Time.get_ticks_usec()
		var d: Dictionary = screen._doll_camera()
		_say(int(d.get("scene", 0)) > 0 and float(d.get("fov", 0.0)) > 0.0 and not (d.get("weather", {}) as Dictionary).is_empty(),
			"class %d: scene %d, spot %s, camera %s, fov %.1f, exposure %s, fog %s, read in %.1f ms" % [cls, d.get("scene", 0), d.get("spot"), d.get("camera"), d.get("fov", 0.0),
			(d.get("weather", {}) as Dictionary).get("exposure"), (d.get("weather", {}) as Dictionary).get("fog_color"), (Time.get_ticks_usec() - t) / 1000.0])
		await _talk(screen, ui)
		if not windowed:
			await _lit(cls, d)
		if windowed:
			await _shown(screen, Look, s, inv, cls, a[3] if a.size() > 3 else "")
		screen.queue_free()
		await process_frame
		await process_frame
	print("check: %d failed" % _fails)
	quit(1 if _fails > 0 else 0)


func _actor_of(s, cls: int) -> int:
	var r = JSON.parse_string(s.record_json(cls))
	var who := "snoActorFemale" if _female else "snoActorMale"
	return int(r[who].sno) if r is Dictionary and r.get(who) is Dictionary else 0


# The room alone, as the panel makes it: its lamps burn and the whole of the hero's height stands in the picture.
func _lit(cls: int, d: Dictionary) -> void:
	var room = load("res://viewer/scenes.tscn").instantiate()
	room.backdrop = {"scene": int(d.scene), "camera": d.camera, "fov": float(d.fov)}
	var stands := [false]
	room.backdrop_ready.connect(func(_w): stands[0] = true, CONNECT_ONE_SHOT)
	root.add_child(room)
	var t := Time.get_ticks_msec()
	while not stands[0] and Time.get_ticks_msec() - t < 60000:
		await process_frame
	if stands[0]:
		load("res://viewer/weather.gd").apply(room, d.weather, {})
		for i in 5:
			await process_frame
		var lamps: Array = room.lamps._all.map(func(l): return snappedf(l.node.light_energy, 0.01))
		_say(lamps.size() > 0 and lamps.min() > 0.0, "class %d: its room's %d lamps burn: %s" % [cls, lamps.size(), str(lamps)])
		var h: float = room.viewport.size.y
		var foot: float = room._backdrop_cam.unproject_position(room.world.transform * (d.spot as Vector3)).y / h
		var head: float = room._backdrop_cam.unproject_position(room.world.transform * ((d.spot as Vector3) + Vector3(0, 0, 1.9))).y / h
		_say(head > 0.0 and foot < 1.02 and foot - head > 0.5, "class %d: he stands from %.2f to %.2f of the picture's height" % [cls, head, foot])
	else:
		_say(false, "class %d: its room stands" % cls)
	room.queue_free()


func _shown(screen, Look, s, inv, cls: int, folder: String) -> void:
	var data = Look.read(s, _actor_of(s, cls), inv)
	var built = Look.make(data)
	_say(built != null, "class %d: a model" % cls)
	if built == null:
		return
	var model := Node3D.new()
	built.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO)
	model.add_child(built)
	screen.set_model(model)
	await process_frame
	var mem := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0
	var ram := OS.get_static_memory_usage() / 1048576.0
	var t := Time.get_ticks_msec()
	screen.open()
	var opened := Time.get_ticks_msec() - t
	var longest := 0
	var last := Time.get_ticks_msec()
	var frames: Array = []
	while screen._room_world == null and Time.get_ticks_msec() - t < 20000:
		var had: bool = screen._room != null
		await process_frame
		var took := Time.get_ticks_msec() - last
		longest = maxi(longest, took)
		last = Time.get_ticks_msec()
		if took > 60:
			frames.append("%d ms at %d%s" % [took, last - t, "" if had else " (before the world was asked for)"])
	print("check: frames over 60 ms: %s" % str(frames))
	print("check: open() took %d ms, the world stood after %d ms, the longest frame until then %d ms" % [opened, Time.get_ticks_msec() - t, longest])
	_say(screen._room_world != null, "class %d: its world stands" % cls)
	if screen._room_world == null:
		return
	var last_shown := Time.get_ticks_msec()
	var after := 0
	for i in 20:
		await process_frame
		after = maxi(after, Time.get_ticks_msec() - last_shown)
		last_shown = Time.get_ticks_msec()
	print("check: the longest of the 20 frames after: %d ms" % after)
	var players: Array = screen._model_pivot.find_children("*", "AnimationPlayer", true, false)
	var pose = screen._poses.get(screen._base_of(screen._model_pivot))
	_say(pose != null and not players.is_empty() and players[0].current_animation == screen.POSE_KEY, "class %d: stands in the doll's own clip" % cls)
	var bone_moved := false
	if pose != null and not players.is_empty():
		var sk: Skeleton3D = screen._model_pivot.find_children("*", "Skeleton3D", true, false)[0]
		for b in sk.get_bone_count():
			bone_moved = bone_moved or not sk.get_bone_pose_rotation(b).is_equal_approx(sk.get_bone_rest(b).basis.get_rotation_quaternion())
	_say(bone_moved, "its bones move")
	var apart := 0.0                         # the clothes' bones against the body's
	var all: Array = screen._model_pivot.find_children("*", "Skeleton3D", true, false)
	for k in range(1, all.size()):
		for b in all[k].get_bone_count():
			var on: int = all[0].find_bone(all[k].get_bone_name(b))
			if on >= 0:
				apart = maxf(apart, all[k].get_bone_pose_rotation(b).angle_to(all[0].get_bone_pose_rotation(on)))
	_say(apart < 0.2, "the %d parts' skeletons go with the body (%.2f rad apart at most)" % [all.size() - 1, apart])
	print("check: video memory %.0f -> %.0f MB, memory %.0f -> %.0f MB; draws in a frame %d" % [mem, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
		ram, OS.get_static_memory_usage() / 1048576.0, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
	var lamps: Array = screen._room_world.find_children("*", "Light3D", true, false)
	_say(lamps.size() > 0 and screen._model_pivot.get_parent() == screen._room_world, "class %d: %d lamps, energies %s, the model stands in the world" % [cls, lamps.size(), str(lamps.map(func(l): return snappedf(l.light_energy, 0.1)))])
	_say(screen._model_view.size == (screen._model_view.get_parent() as Control).size, "the view is the whole backdrop %s" % screen._model_view.size)
	# feet and head inside the picture
	var cam: Camera3D = screen._room._backdrop_cam
	var up: Transform3D = screen._room_world.transform
	var foot: Vector2 = cam.unproject_position(up * (screen._doll_view.spot as Vector3))
	var head: Vector2 = cam.unproject_position(up * ((screen._doll_view.spot as Vector3) + Vector3(0, 0, 1.8)))
	var h: float = screen._room.viewport.size.y
	_say(head.y > 0.0 and foot.y < h * 1.02 and foot.y - head.y > h * 0.5, "the hero from %.0f to %.0f of the picture's %.0f" % [head.y, foot.y, h])
	if folder != "":
		for i in 90:                             # the cloth comes to rest
			await process_frame
		root.get_texture().get_image().save_png("%s/doll_%d%s.png" % [folder, cls, "f" if _female else ""])
	var was: Transform3D = screen._model_pivot.transform
	var at: Vector2 = screen._model_view.get_global_transform() * (screen._model_view.size * 0.5)
	for step in 3:
		var e
		if step == 1:
			e = InputEventMouseMotion.new()
			e.relative = Vector2(60, 0)
			e.button_mask = MOUSE_BUTTON_MASK_LEFT
		else:
			e = InputEventMouseButton.new()
			e.button_index = MOUSE_BUTTON_LEFT
			e.pressed = step == 0
		e.position = at
		e.global_position = at
		Input.parse_input_event(e)
		await process_frame
	_say(not was.is_equal_approx(screen._model_pivot.transform) and was.origin.is_equal_approx(screen._model_pivot.transform.origin), "a drag turns it on its spot")
	screen.close()
	await process_frame
	_say(not screen._room.visible and screen._model_pivot.get_child_count() == 0, "shut: the world is not drawn")
	screen.open()
	await process_frame
	_say(screen._room.visible and screen._model_pivot.get_child_count() == 1, "open again: at once, the same world")
	screen.close()
	model.free()


# The panel of a spoken line beside the open window, and back in the screen's middle.
func _talk(screen, ui) -> void:
	var talk = load("res://viewer/talk_ui.gd").new()
	root.add_child(talk)
	if not talk.setup(null, ui):
		_say(false, "the panel of a spoken line")
		talk.free()
		return
	talk.say(load("res://viewer/talks.gd").PANEL_KINDS[0], "Josef", "Raz dwa trzy cztery. ".repeat(8))
	await process_frame
	var middle: float = talk._text.get_global_rect().get_center().x
	screen.open()
	for i in 600:                            # the window's own place comes some frames after its first opening, by what the worker reads
		if screen.free_left() > 0.0:
			break
		await process_frame
	for i in 10:
		await process_frame
	var free: float = screen.free_left()
	var back: Rect2 = talk._backing.get_global_rect()
	_say(free > 0.0 and free < talk.size.x and back.position.x >= -1.0 and back.end.x <= free + 1.0 and absf(talk._text.get_global_rect().get_center().x - free * 0.5) < 2.0,
		"a spoken line stands beside the window: %.0f to %.0f of %.0f free of %.0f" % [back.position.x, back.end.x, free, talk.size.x])
	screen.close()
	await process_frame
	await process_frame
	_say(absf(talk._text.get_global_rect().get_center().x - middle) < 2.0 and absf(middle - talk.size.x * 0.5) < 2.0, "the window shut: in the middle again (%.0f)" % middle)
	talk.free()
