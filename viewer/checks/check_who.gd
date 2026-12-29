extends Node
# Who is gone through each frame: the people the marks and the minimap ask for (ambient.gd speakers_near) are all of those
# within reach, in the list's order, though they and the hero move between two looks; the fight's list (combat.gd fighters)
# leaves out only those it has nothing to do with.
# godot --headless --path . res://viewer/checks/check_who.tscn -- <game dir> <definitions.json>
var bad := 0


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("cannot open")
		get_tree().quit(2)
		return
	var amb = load("res://viewer/ambient.gd").new()
	var list := []
	for i in 300:
		var n := Node3D.new()
		n.position = Vector3(randf_range(-150, 150), randf_range(-150, 150), randf_range(-30, 30))
		list.append({"node": n, "actor": i, "radius": 0.5})
	amb.actors = list
	amb._speakers_of = amb.actors
	amb._speakers_n = list.size()
	amb._speakers = list.filter(func(a): return int(a.actor) % 3 != 0)
	var p := Vector3.ZERO
	var lost := 0
	var asked := 0
	var given := 0
	for step in 400:      # some 4 s of a run at 15 m/s, the people at 5
		amb._speakers_at = Time.get_ticks_msec()
		await get_tree().process_frame
		p += Vector3(0.15, 0.05, 0.0)
		for a in list:
			a.node.position += Vector3(randf_range(-0.05, 0.05), 0.05, 0.0)
		for far in [30.0, 82.5]:
			var got: Array = amb.speakers_near(p, far)
			var want: Array = amb._speakers.filter(func(a): return Vector2(a.node.position.x - p.x, a.node.position.y - p.y).length() <= far)
			asked += 1
			given += got.size()
			lost += 0 if got.filter(func(a): return want.has(a)) == want else 1
	_say(lost == 0, "everyone within reach is given, in order (%d looks, %.0f people a look of %d)" % [asked, given / float(asked), amb._speakers.size()])

	var fight = load("res://viewer/combat.gd").new(s)
	fight.ambient = amb
	for i in 300:
		fight._met[i] = i != 7
		fight._monsters[i] = {"attack": {"reach": 1.0}} if i % 10 == 0 else {}
	fight._met.erase(7)
	var ids := func() -> Array: return fight.fighters().map(func(a): return int(a.actor))
	var monsters := range(300).filter(func(i): return i % 10 == 0 or i == 7)
	_say(ids.call() == monsters, "the monsters and the one not known yet")
	list[13]["states"] = {"kinds": {}, "dots": {}}
	fight._fighters_of = null
	_say(ids.call().has(13), "one with a state on them")
	amb.actors = list.slice(0, 50)
	_say(ids.call().size() == 7, "another list is looked at at once")
	var last: Dictionary = amb.actors.pop_back()
	amb.actors.append(list[290])
	_say(ids.call().has(290), "one come in the place of another at once")
	amb.actors[-1] = last
	list[5]["fight"] = {"state": "idle"}
	var from := Time.get_ticks_msec()
	while Time.get_ticks_msec() - from < 300:
		await get_tree().process_frame
	_say(ids.call().has(5), "one who has a fight since, a quarter of a second later at the most")
	for a in list:
		a.node.free()
	fight.ambient = null
	amb.free()
	print("check_who: %d failed" % bad)
	get_tree().quit(1 if bad > 0 else 0)
