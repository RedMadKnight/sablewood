# Champions and elites are bigger and stand in their aura, and a monster gives up where the globals' record says:
#   Godot --headless --path <repo> --script res://viewer/checks/check_rank_looks.gd -- <game folder> <definitions.json>
extends SceneTree

var _bad := 0


func _say(good: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if good else "FAIL", what])
	if not good:
		_bad += 1


class Amb extends Node3D:
	var actors := []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var st = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not st.open(args[0]) or not st.load_definitions(args[1]):
		print("check: FAIL no storage")
		quit(1)
		return
	root.get_node("Game").storage = st
	var c = load("res://viewer/combat.gd").new(st)
	var amb := Amb.new()
	root.add_child(amb)
	c.ambient = amb
	var r: Dictionary = c.stats.retreat
	_say(is_equal_approx(r.radius, 75.0) and is_equal_approx(r.dungeon, 90.0) and is_equal_approx(r.speed, 7.0) and is_equal_approx(r.teleport, 8.0), "how it gives up: %s" % [r])
	_say(is_equal_approx(c._leash(), 75.0), "out of a dungeon it follows for %.0f m" % c._leash())
	var sizes := {1: 1.1, 2: 1.2, 3: 1.25}
	for rank in [0, 1, 2, 3, 4]:
		var node := Node3D.new()
		amb.add_child(node)
		var a := {"node": node, "actor": -1, "rank": rank, "scale": Vector3.ONE, "radius": 0.5}
		c._look_of_rank(a)
		var by := float(sizes.get(rank, 1.0))
		_say(is_equal_approx(node.scale.x, by) and is_equal_approx(a.radius, 0.5 * by) and is_equal_approx(a.scale.x, by), "rank %d stands %.2f times its kind's size" % [rank, node.scale.x])
		_say(a.has("shows") == sizes.has(rank), "rank %d: %s" % [rank, a.get("shows", {}).keys()])
	var StateLooks = load("res://viewer/state_looks.gd")
	for rank in [1, 2]:
		var got: Dictionary = StateLooks._read(st, null, "fx%d" % int(c.stats.rank_looks[rank].group), 116344, false, 64)
		# (every event of these groups is muted in the game's files as they are now: then nothing is to be drawn)
		var loud := 0
		var all := 0
		for f in (JSON.parse_string(st.record_json(int(c.stats.rank_looks[rank].group))) as Dictionary).get("ptEffects", []):
			for ev in f.tMsgTriggeredEvents.get("ptTriggerEvent", []):
				all += 1
				loud += 1 if int(ev.tConditions.get("bMute", 0)) == 0 else 0
		_say(all > 0 and (got.items as Array).is_empty() == (loud == 0), "the aura of rank %d: %d parts drawn, %d of %d events not muted" % [rank, got.items.size(), loud, all])
	print("check: all well" if _bad == 0 else "check: failed")
	quit(0 if _bad == 0 else 1)
