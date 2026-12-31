# A check of the ropes (docs/14_effects.md E4; ropes.gd, strips.gd, more_effects.gd): its width, its knots, its arc, one that winds, one
# that hangs, one that is shot out, its end; then the game's own records. No window.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_ropes.gd -- <game dir> <definitions.json>
extends SceneTree

const Ropes = preload("res://viewer/ropes.gd")
const MoreEffects = preload("res://viewer/more_effects.gd")
const LOOK := {"id": -1, "pictures": {}, "values": {"ev": [1.0, 1.0]}, "lit": false, "solid": false, "order": 0}
var failed := 0
var at := [Transform3D.IDENTITY]
var holder: Node3D


func ok(cond: bool, what: String) -> void:
	failed += 0 if cond else 1
	print("  ok    " if cond else "  FAIL  ", what)


static func path(nodes: Array, from := 0.0, to := 1.0) -> Dictionary:
	return {"tHeader": {"tLoopPointStart": from, "tLoopPointEnd": to}, "ptArrayNodes": nodes.map(func(n): return {"tTime": n[0], "tValueMin": n[1], "tValueMax": n[-1]})}


func rope(more := {}, physics := {}) -> Ropes:
	var rec := {"__type": "RopeDefinition", "dwRopeFlags": 8, "nWidth": 2, "flKnotsPerMeter": 0.1, "flLength": 5, "tSystemDurationRange": [1, 0], "flOutroDuration": 0.5,
		"nRopeType": 2, "nCircleSegmentCount": 6, "fTextureRepeatCount": 1, "pathWidthOverTime": path([[0, 0.2]]), "pathWidthOverLength": path([[0, 0.5]])}
	rec.merge(more, true)
	var t = Ropes.begin(holder, Ropes.from_record(rec, 1, LOOK, physics), {"width": 1.0, "length": 1.0, "seconds": 0.0}, func(): return at)
	t.set_process(false)
	return t


func _knots(r) -> int:
	r.step(0.01)
	return r._line(0.0).size()


static func box(t) -> AABB:
	return (t.mesh as ArrayMesh).get_aabb() if (t.mesh as ArrayMesh).get_surface_count() > 0 else AABB()


func _initialize() -> void:
	create_timer(100.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	await process_frame
	holder = Node3D.new()
	root.add_child(holder)
	_by_hand()
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check_ropes: cannot open the game")
		quit(2)
		return
	_by_the_game(s)
	print("check_ropes: %d failed" % failed)
	quit(1 if failed > 0 else 0)


func _by_hand() -> void:
	at = [Transform3D.IDENTITY, Transform3D(Basis(), Vector3(6, 0, 0))]
	var r := rope({"nWidth": 7})
	r.step(0.1)
	ok(absf(box(r).size.x - 6.0) < 0.01 and absf(box(r).size.y - 0.1) < 0.001, "between its ends, as many metres wide as its curves say (%s)" % box(r).size)
	ok(r._line(0.0).size() == 7 and _knots(rope({"dwRopeFlags": 40, "flKnotsPerMeter": 2.0})) == 13, "nWidth knots, or flKnotsPerMeter with flag 32")
	ok(r.parts_of(Ropes.TAIL)[0].origin.is_equal_approx(Vector3(6, 0, 0)) and r.parts_of(Ropes.ALL_KNOTS).size() == 7 and r.parts_of(5).is_empty(), "its own hardpoints: its tail, all its knots")
	var arc := rope({"nWidth": 9, "pathTangentSourceOverTime": path([[0, [0.1, 0, 1]]]), "pathTangentDestinationOverTime": path([[0, [-0.1, 0, 1]]])})
	arc.step(0.1)
	ok(absf(box(arc).end.z - 0.75) < 0.02 and box(arc).position.z > -0.01, "its tangents raise it in an arc (%.2f)" % box(arc).end.z)
	var plain := rope({"nWidth": 9, "pathTangentSourceOverTime": path([[0, [1, 1, 1]]]), "pathTangentDestinationOverTime": path([[0, [1, 1, 1]]])})
	plain.step(0.1)
	ok(box(plain).size.z < 0.001, "those nobody set leave it straight")
	var faded := rope({"nWidth": 2, "pathAlphaOverLength": path([[0, 0.0], [0.1, 1.0], [0.9, 1.0], [1, 0.0]])})
	faded.step(0.1)
	var arrays: Array = (faded.mesh as ArrayMesh).surface_get_arrays(0)
	ok(Array(arrays[Mesh.ARRAY_COLOR]).any(func(c): return c.a > 0.99), "one of two knots is seen between them")
	var coil := rope({"nWidth": 33, "pathXAmpOverLength": path([[0, 0.2]]), "pathYAmpOverLength": path([[0, 0.2]]), "pathFreqOverTime": path([[0, 2.0]])})
	coil.step(0.1)
	ok(absf(box(coil).size.z - 0.4) < 0.02, "one that winds does so by its amplitude (%.2f)" % box(coil).size.z)
	var hung := rope({"nWidth": 13, "flLength": 7.0}, {"flGravityMultiplier": 1.0})
	for i in 240:
		hung.step(1.0 / 60.0)
	ok(box(hung).position.z < -1.0 and box(hung).position.z > -2.2, "one longer than its way hangs (%.2f)" % box(hung).position.z)
	var out := rope({"dwRopeFlags": 0})
	for i in 11:
		out.step(0.1)
	ok(out._going >= 0.0 and r._going < 0.0, "one that does not go on ends with its time")
	var shot := rope({"unk_fd2b7ac": path([[0, 0.0], [1, 1.0]])})
	shot.step(0.5)
	ok(absf(box(shot).size.x - 3.0) < 0.05, "one that is shot out is half way at half its time (%.2f)" % box(shot).size.x)
	# an event: from the hand over the elbow to the target
	var link := func(h, x): return {"tHardpointLink": {"tInfo": {"dwHash": h}}, "eTargetType": 2, "transformLocalOffset": {"wp": [x, 0, 0]}}
	var m := MoreEffects.of_event({"__type": "TriggerEventAddRope", "snoRope": {"sno": 7}, "vecScalar": [1, 1], "tDefaultRopeAttachPoints": [link.call(1, 0), link.call(2, 0)], "arAdditionalAttachPoints": [link.call(3, 0.5)]})
	var ends := MoreEffects._ends(m.ends, func(h): return Transform3D(Basis(), Vector3(h, 0, 0)), func(h): return Transform3D(Basis(), Vector3(h, 9, 0)), Callable(), 0)
	ok(ends.map(func(x): return x.origin) == [Vector3(1, 0, 0), Vector3(3.5, 0, 0), Vector3(2, 9, 0)], "its further points lie between its ends, the last at the target")
	at = []
	r.step(0.1)
	ok(r._going >= 0.0, "an end that is gone lets it go")
	for x in holder.get_children():
		x.free()


# Every so many a trail of the game, begun, moved and let go; and an effect group's own events.
func _by_the_game(s) -> void:
	s.set_texture_max_size(64)
	var seen := 0
	var bad := []
	var none := 0
	var kinds := {}
	var t0 := Time.get_ticks_msec()
	var ids := []
	for e in s.toc_entries(32):
		ids.append(int(e.id))
	ids.sort()
	for n in range(0, ids.size(), 6):
		if Time.get_ticks_msec() - t0 > 45000:
			break
		var d := Ropes.read(s, ids[n])
		if d.is_empty():
			none += 1
			continue
		seen += 1
		kinds[int(d.rec.nRopeType)] = int(kinds.get(int(d.rec.nRopeType), 0)) + 1
		at = [Transform3D.IDENTITY, Transform3D(Basis(), Vector3(5, 1, 0.5))]
		var t = Ropes.begin(holder, d, {"width": 1.0, "length": 1.0, "seconds": 0.0}, func(): return at)
		t.set_process(false)
		for i in 12:
			t.step(1.0 / 30.0)
		var b := box(t)
		if not (b.size.is_finite() and b.size.length() < 200.0):
			bad.append([ids[n], b])
		t.free()
	ok(seen > 40 and bad.is_empty(), "%d ropes of the game drawn (by type %s), %d without a record or a picture, bad: %s; %d ms" % [seen, kinds, none, bad.slice(0, 4), Time.get_ticks_msec() - t0])
