# The way by a waypoint in the play scene itself (prologue.gd travel_to, ui_world_map.gd): the world stands, the hero goes from one waypoint to another
# land's, the world is laid again round that one and his quest goes on; the map is read meanwhile and shows him there.
#   timeout 1800 Godot --headless --path <repo> res://viewer/checks/check_travel.tscn -- --game=<game dir> --defs=<definitions.json> --igc=0 [--quest=<id>]
# Takes 5 to 15 minutes: a world is read twice. No save is read or written.
extends Node

const TO := 486744           # Scos_Cerrigar, a land away from Kyovashad
var bad := 0
var good := 0


func _say(ok: bool, what: String) -> void:
	good += int(ok)
	bad += int(not ok)
	print("check: %s %s (%d s)" % ["ok:  " if ok else "FAIL:", what, Time.get_ticks_msec() / 1000])


func _wait(until: Callable, seconds: float) -> bool:
	var t := Time.get_ticks_msec()
	while not until.call() and Time.get_ticks_msec() - t < seconds * 1000.0:
		await get_tree().process_frame
	return until.call()


func _ready() -> void:
	var play = load("res://viewer/prologue.tscn").instantiate()
	add_child(play)
	await _all(play)
	print("check_travel: %d ok, %d failed" % [good, bad])
	get_tree().quit(1 if bad > 0 else 0)


func _all(play) -> void:
	var stands := func() -> bool: return play.view != null and is_instance_valid(play.view) and play.view.hero != null and play.progress != null and is_instance_valid(play.progress) \
			and play.runner != null and is_instance_valid(play.runner) and not play._changing and play.view.get("devices") != null
	if not await _wait(stands, 800.0):
		_say(false, "the world stands: %s" % play.status.text)
		return
	_say(true, "the world stands, the hero at %s" % play.view.hero.position)
	var was: Vector3 = play.view.hero.position
	var quest := int(play.quest)
	var phase := int(play.runner.current)
	var map = play.progress.world_map
	map.open()
	_say(map.visible, "the map's window is there")
	_say(await _wait(func(): return not map.map.is_empty() and not map.map.marks.is_empty(), 120.0), "the map is read beside the play")
	var to: Array = map.map.marks.filter(func(m): return m.kind == "waypoint" and int(m.level_area) == TO)
	_say(to.size() == 1, "the waypoint of %s" % [to.map(func(m): return m.name)])
	play.runner.activate_waypoint(TO)
	map._now_at = -100000
	var there: Array = map.marks().filter(func(m): return m.kind == "waypoint" and int(m.level_area) == TO)
	_say(there.size() == 1 and there[0].his, "found, it is on the map")
	if igc(play):
		await _wait(func(): return not igc(play), 120.0)
	_say(await _wait(func(): return play.why_no_travel() == "", 60.0), "he may go: \"%s\"" % play.why_no_travel())
	if there.is_empty():
		return
	var old: int = play.view.get_instance_id()      # (asked before he goes: the new one is made at once)
	map._near = there[0]
	map._clicked()
	map._ask_yes()
	_say(play._changing, "he goes")
	if not await _wait(func(): return stands.call() and play.view.get_instance_id() != old, 800.0):
		_say(false, "the world stands again: view %s, progress %s, runner %s, changing %s, devices %s" % [play.view, play.progress, play.runner, play._changing, play.view.get("devices") if play.view != null and is_instance_valid(play.view) else null])
		return
	var at: Vector3 = play.view.hero.position
	_say(Vector2(at.x - to[0].at.x, at.y - to[0].at.y).length() < 6.0 and at.distance_to(was) > 100.0, "the hero is at %s, the waypoint at %s" % [at, to[0].at])
	_say(int(play.quest) == quest and await _wait(func(): return int(play.runner.current) == phase, 30.0), "his quest goes on: %d, phase %d (was %d)" % [play.quest, play.runner.current, phase])
	_say(play.runner.book.found.waypoints.any(func(w): return int(w) == TO), "the waypoint is still his")


static func igc(play) -> bool:
	return play.igc_player != null and is_instance_valid(play.igc_player) and bool(play.igc_player.get("playing"))
