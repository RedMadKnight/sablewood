extends SceneTree
## Check of side_escort.gd on the game's own records: the three flames of Rathma's archive (2401328) go their ways.
##   godot --headless --path . --script res://viewer/checks/check_escort.gd -- <game> <definitions.json>
var passed := 0
var failed := 0


func ok(cond: bool, what: String) -> void:
	if cond:
		passed += 1
		print("  ok    ", what)
	else:
		failed += 1
		print("  FAIL  ", what)


func _init() -> void:
	await process_frame
	var Escort = load("res://viewer/side_escort.gd")
	var Shape = load("res://viewer/trigger_shape.gd")
	var args := OS.get_cmdline_user_args()
	var st = ClassDB.instantiate("SwStorage")
	ok(st.open(args[0]) and st.load_definitions(args[1]), "the storage opens")
	root.get_node("Game").storage = st
	ok(Escort.shows_of(st, 2469089).size() == 4, "the light wears four effects: %s" % [Escort.shows_of(st, 2469089).keys()])
	for q in [2418308, 2408281, 2418306]:
		var rec: Dictionary = JSON.parse_string(st.record_json(q))
		var want := {}
		for ph in rec.arQuestPhases:
			if want.is_empty():
				want = Escort.asked(ph)
		ok(int(want.get("actor", -1)) == 2469089 and want.names == ["END"], "%d: the light is to pass END" % q)
		ok(want.passes.size() > 0, "%d: it passes %d triggers" % [q, want.passes.size()])
		# the set put where a turned scene would have it: the way must come out turned and moved the same
		var ms := int(String(want.passes.keys()[0]).get_slice(":", 0))
		var set_rec: Dictionary = JSON.parse_string(st.record_json(ms))
		var there := Transform3D(Basis(Vector3.BACK, 2.1), Vector3(40, -70, 3))
		var known := {}
		var own := ""
		var base := {}
		for m in set_rec.tMarkerSet:
			var k := "%d:%d" % [ms, int(m.nID)]
			var p := Vector3(m.transform.wp[0], m.transform.wp[1], m.transform.wp[2])
			known[k] = there * p
			var q4: Dictionary = m.transform.get("q", {})
			base[k] = Shape.put({"position": there * p}, Shape.of_record(m), there.basis.get_rotation_quaternion() * Quaternion(float(q4.get("x", 0)), float(q4.get("y", 0)), float(q4.get("z", 0)), float(q4.get("w", 1))).normalized())
			if m.get("snoname") is Dictionary and int(m.snoname.get("sno", -1)) == q:
				own = k
		ok(own != "", "%d: its own marker is in set %d" % [q, ms])
		var got: Dictionary = Escort.read(st, own, want, known)
		ok(not got.is_empty() and (got.place as Transform3D).is_equal_approx(there), "%d: where its set stands is found from two markers" % q)
		ok(got.spawners.values().any(func(l): return not l.is_empty()), "%d: triggers on the way name what they wake: %s" % [q, got.spawners])
		var e = Escort.new()
		e.begin(got, want)
		e.near = float(rec.flParticipationRadius)
		ok(e.near == 12.0, "%d: the hero is to be within 12 m" % q)
		var from: Vector3 = e.at
		e.tick(1.0, from + Vector3(13, 0, 0), base)
		ok(e.at == from, "%d: it waits for a hero 13 m off" % q)
		var met := {}
		var s := 0.0
		while e.goes and s < 600.0:
			for k in e.tick(0.2, e.at, base).passed:
				met[k] = true
			s += 0.2
		ok(not e.goes and e.at == e.points[-1], "%d: with the hero by it, it is at the end after %.0f s" % [q, s])
		var missed: Array = want.passes.keys().filter(func(k): return not met.has(k)).map(func(k): return [k, got.spawners[k], base[k].get("half", base[k].get("radius")), Array(e.points).map(func(p): return snappedf(p.distance_to(base[k].position), 0.1)).min()])
		print("        passed %d of %d triggers, missed %s" % [met.size(), want.passes.size(), missed])
	print("passed %d, failed %d" % [passed, failed])
	quit(1 if failed else 0)
