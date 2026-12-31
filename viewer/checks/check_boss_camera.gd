# The camera at a boss (boss_camera.gd): the numbers of a few records, and its way out to one and back.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_boss_camera.gd -- <game dir> <definitions.json>
extends SceneTree

const LENGTH := 17.8      # the play camera's, about

var _bad := 0


func ok(cond: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	_bad += 0 if cond else 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("usage: -- <game dir> <definitions.json>")
		quit(2)
		return
	var c = load("res://viewer/combat.gd").new(s)
	var ids := {}
	for e in s.toc_entries(1):
		if String(e.name) in ["Andariel_Boss", "Lilith_p2_Boss", "Lilith_p1_Boss", "skeleton_twohand_boss"]:
			ids[String(e.name)] = int(e.id)
	ok(ids.size() == 4, "%s" % ids)
	var boss: Dictionary = c.monster(ids.Andariel_Boss)
	var cam: Dictionary = boss.get("camera", {})
	ok(not cam.is_empty() and absf(float(cam.length) - 24.74) < 0.1 and is_equal_approx(float(cam.BiasFromPlayerMax), 0.5), "Andariel's: %s" % cam)
	print("  Lilith's: %s, %s" % [c.monster(ids.Lilith_p1_Boss).get("camera", {}), c.monster(ids.Lilith_p2_Boss).get("camera", {})])
	var n := Node3D.new()
	root.add_child(n)
	n.position = Vector3(30, 0, 0)
	var a := {"node": n, "actor": ids.Andariel_Boss, "fight": {"state": "idle"}}
	var view = load("res://viewer/boss_camera.gd").new()
	var run := func(seconds: float) -> void:
		for i in int(seconds * 50.0):
			view.step(0.02, Vector3.ZERO, [a], c.monster, LENGTH)
	run.call(1.0)
	ok(view.by == 1.0 and view.off == Vector3.ZERO, "one who does not fight: the play camera's place")
	a.fight.state = "chase"
	run.call(0.5)
	ok(view.off.x > 0.5 and view.off.x <= 2.5 and view.by > 1.0 and view.by < 1.1, "after 0.5 s: %s, x%.2f" % [view.off, view.by])
	run.call(4.0)
	ok(absf(view.off.x - 7.5) < 0.1 and absf(view.by - 24.74 / LENGTH) < 0.01, "after 4.5 s: %s, x%.2f" % [view.off, view.by])
	n.position.x = 44.0
	run.call(0.1)
	ok(view.by > 1.3, "at 44 m it stays")
	n.position.x = 46.0
	run.call(5.0)
	ok(view.by == 1.0 and view.off.length() < 0.02, "at 46 m it goes back: %s, x%.2f" % [view.off, view.by])
	n.position.x = 10.0
	run.call(4.0)
	n.free()
	run.call(4.0)
	ok(view.by == 1.0, "gone: back")
	print("check_boss_camera: %d failed" % _bad)
	quit(1 if _bad > 0 else 0)
