extends SceneTree
## Check of the hero's model in the character panel: the game's own world of it (ui_inventory.gd _doll_room):
##   godot --path . --script res://viewer/checks/check_doll.gd -- <game dir> <definitions> <class sno,...> [picture folder]
## Without a window: what the records give for each class. With one: the world is read, the model stands in it,
## a drag turns it, and a picture of each class is saved.
var _fails := 0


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
		var cls := int(c)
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
		if windowed:
			await _shown(screen, Look, s, inv, cls, a[3] if a.size() > 3 else "")
		screen.queue_free()
		await process_frame
		await process_frame
	print("check: %d failed" % _fails)
	quit(1 if _fails > 0 else 0)


func _actor_of(s, cls: int) -> int:
	var r = JSON.parse_string(s.record_json(cls))
	return int(r.snoActorMale.sno) if r is Dictionary and r.get("snoActorMale") is Dictionary else 0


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
	for i in 20:
		await process_frame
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
		root.get_texture().get_image().save_png("%s/doll_%d.png" % [folder, cls])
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
