# A check of viewer/controls.gd and viewer/ui_controls.gd, without the game's files:
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_controls.gd
#
# The events are made up here: no real pad is asked. Run it under `timeout`.
extends SceneTree

const FILE := "user://controls_check.cfg"
var C
var passed := 0
var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func ok(what: String, yes: bool) -> void:
	passed += int(yes)
	failed += int(not yes)
	if not yes:
		print("FAIL ", what)


func key(code: Key, shift := false, down := true) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.shift_pressed = shift
	e.pressed = down
	return e


func pad(button: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	e.pressed = true
	return e


func axis(a: JoyAxis, v: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = a
	e.axis_value = v
	return e


func _run() -> void:
	C = load("res://viewer/controls.gd")
	DirAccess.remove_absolute(FILE)
	C.setup(ConfigFile.new(), FILE)
	_bindings()
	_stick()
	_aim()
	await _page()
	DirAccess.remove_absolute(FILE)
	# the pointer's way through a window: a row of two over a wide one, and one far to the side
	var W := load("res://viewer/pad_windows.gd")
	var some := [Rect2(0, 0, 100, 40), Rect2(110, 0, 100, 40), Rect2(0, 50, 210, 40), Rect2(600, 60, 50, 20)]
	ok("right: the one beside", W.next(some, Vector2(50, 20), Vector2.RIGHT) == 1)
	ok("down: the one under", W.next(some, Vector2(50, 20), Vector2.DOWN) == 2)
	ok("up from under: one of the two over it", W.next(some, Vector2(150, 70), Vector2.UP) in [0, 1])
	ok("nothing further left", W.next(some, Vector2(50, 20), Vector2.LEFT) == -1)
	ok("down from a tab: the list at the side, not the button far below", W.next([Rect2(410, 137, 90, 34), Rect2(932, 219, 230, 34), Rect2(230, 690, 176, 34)], Vector2(455, 154), Vector2.DOWN) == 1)
	ok("on none: the nearest", W.next(some, Vector2(700, 400), Vector2.UP) == 3)
	print("check_controls: %d ok, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _bindings() -> void:
	var seen := {}
	for a in C.ACTIONS:
		for c in C.COLUMNS:
			var t: String = C.binding(a, c)
			if t != "":
				var k: String = ("pad " if c == "pad" else "key ") + t
				ok("two actions start with %s: %s, %s" % [k, a, seen.get(k, "")], not seen.has(k))
				seen[k] = a
	ok("space evades", C.pressed(key(KEY_SPACE), "evade"))
	ok("shift and space evades too", C.pressed(key(KEY_SPACE, true), "evade"))
	ok("C is the bag, not the class page", C.pressed(key(KEY_C), "equippables") and not C.pressed(key(KEY_C), "class_screen"))
	ok("Shift+C is the class page, not the bag", C.pressed(key(KEY_C, true), "class_screen") and not C.pressed(key(KEY_C, true), "equippables"))
	ok("a key let go presses nothing", not C.pressed(key(KEY_SPACE, false, false), "evade"))
	ok("button2 evades", C.pressed(pad(JOY_BUTTON_B), "evade"))
	var pull := axis(JOY_AXIS_TRIGGER_LEFT, 0.8)
	ok("the trigger is a button, for whoever asks", not C.pressed(pull, "evade") and C.pressed(pull, "skill3"))
	ok("a trigger held is no new press", not C.pressed(axis(JOY_AXIS_TRIGGER_LEFT, 0.9), "skill3"))
	C.read(axis(JOY_AXIS_TRIGGER_LEFT, 0.0))
	ok("pulled again it is", C.pressed(axis(JOY_AXIS_TRIGGER_LEFT, 0.8), "skill3"))
	ok("the potion loses its key to the evade", C.bind("evade", "key", "Q") == "potion" and C.key_of("potion") == "")
	ok("Q evades now, space does not", C.pressed(key(KEY_Q), "evade") and not C.pressed(key(KEY_SPACE), "evade"))
	ok("the pad's side is not touched", C.pad_of("potion") == "l1" and C.pad_of("evade") == "button2")
	C.bind("skill1", "pad", "l1")
	C.set_swap_sticks(true)
	var again := ConfigFile.new()
	again.load(FILE)
	C.setup(again, FILE)
	ok("kept: Q evades", C.key_of("evade") == "Q" and C.key_of("potion") == "")
	ok("kept: l1 is the first skill", C.pad_of("skill1") == "l1" and C.pad_of("potion") == "")
	ok("kept: the sticks are swapped", C.swap_sticks)
	C.reset(false)
	ok("the keys' start is back, the pad's stays", C.key_of("evade") == "Space" and C.key_of("potion") == "Q" and C.pad_of("skill1") == "l1")
	C.reset(true)
	ok("the pad's start is back", C.pad_of("potion") == "l1" and C.pad_of("skill1") == "button4" and not C.swap_sticks)
	var spoiled := ConfigFile.new()
	spoiled.set_value("controls", "evade.key", "NoSuchKey")
	spoiled.set_value("controls", "evade.pad", "button9")
	C.setup(spoiled, "")
	ok("a spoiled file gives the start", C.key_of("evade") == "Space" and C.pad_of("evade") == "button2")
	C.setup(ConfigFile.new(), FILE)


func _stick() -> void:
	C.take_globals({"flControllerRadialDeadZone": 0.25, "flControllerMoveFacingZone": 0.52, "flControllerMaxMoveThreshold": 0.9,
		"flControllerMinMoveSpeedPercent": 0.2, "flControllerReboundDetectionZone": 0.75, "nControllerReboundDuration": 50})
	ok("at rest", C.move_of(Vector2(0.2, 0), 1000).way == Vector2.ZERO)
	var turn: Dictionary = C.move_of(Vector2(0.4, 0), 1000)
	ok("a little: he turns", turn.way == Vector2.RIGHT and turn.speed == 0.0)
	ok("walks slowly", absf(C.move_of(Vector2(0.521, 0), 1000).speed - 0.2) < 0.01)
	ok("half way", is_equal_approx(C.move_of(Vector2(0.71, 0), 1000).speed, 0.6))
	ok("runs", is_equal_approx(C.move_of(Vector2(0, 0.95), 1000).speed, 1.0))
	ok("let go, it springs over: nothing", C.move_of(Vector2(0, -0.5), 1010).way == Vector2.ZERO)
	ok("a moment later it counts", C.move_of(Vector2(0, -0.5), 1100).way != Vector2.ZERO)


func _aim() -> void:
	var ahead := {"at": Vector3(8, 0, 0), "radius": 0.5}
	var aside := {"at": Vector3(6, 2.6, 0), "radius": 0.5}      # 23 degrees off
	var behind := {"at": Vector3(-2, 0, 0), "radius": 0.5}
	var near := {"at": Vector3(1.5, 1.5, 0), "radius": 0.5}
	var x := Vector3.RIGHT
	ok("the one ahead", C.aim([aside, ahead], Vector3.ZERO, x, 15.0) == 1)
	ok("the cone widens to the one aside", C.aim([aside], Vector3.ZERO, x, 15.0) == 0)
	ok("the near one before the far one", C.aim([ahead, near], Vector3.ZERO, x, 15.0) == 1)
	ok("none behind him", C.aim([behind], Vector3.ZERO, x, 15.0) == -1)
	ok("none out of reach", C.aim([ahead], Vector3.ZERO, x, 3.0) == -1)
	ok("the one struck before stays", C.aim([ahead, aside], Vector3.ZERO, x, 15.0, 1) == 1)


func _page() -> void:
	var page = load("res://viewer/ui_controls.gd").new()
	root.add_child(page)
	page.setup(null)
	await process_frame
	var left := [0]
	page.closed.connect(func(): left[0] += 1)
	page._wait_for("evade", "key")
	root.push_input(key(KEY_F))
	await process_frame
	ok("the page binds the key awaited", C.key_of("evade") == "F" and page.waiting.is_empty())
	page._wait_for("evade", "key")
	root.push_input(key(KEY_ESCAPE))
	await process_frame
	ok("Escape gives up and stays on the page", C.key_of("evade") == "F" and page.waiting.is_empty() and left[0] == 0)
	page._wait_for("evade", "key")
	root.push_input(key(KEY_DELETE))
	await process_frame
	ok("Delete takes it away", C.key_of("evade") == "")
	page.show_page(true)
	page._wait_for("potion", "pad")
	root.push_input(key(KEY_G))
	root.push_input(pad(JOY_BUTTON_B))
	await process_frame
	ok("the pad's page takes the pad's button only", C.pad_of("potion") == "button2" and C.pad_of("evade") == "")
	root.push_input(key(KEY_ESCAPE))
	await process_frame
	ok("Escape leaves the page", left[0] == 1)
	page.queue_free()
