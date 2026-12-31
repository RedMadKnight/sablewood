# A check of the trails (docs/10_actors.md; trails.gd, strips.gd, effect_curves.gd): a curve, a trail laid by the metre and by the
# second, its length, its width, its end, a weapon's three hardpoints, a tube; then the game's own records. No window.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_trails.gd -- <game dir> <definitions.json>
extends SceneTree

const Trails = preload("res://viewer/trails.gd")
const Curves = preload("res://viewer/effect_curves.gd")
const LOOK := {"id": -1, "pictures": {}, "values": {"ev": [1.0, 1.0]}, "lit": false, "solid": false, "order": 0}
var failed := 0
var at := [Transform3D.IDENTITY]
var holder: Node3D


func ok(cond: bool, what: String) -> void:
	failed += 0 if cond else 1
	print("  ok    " if cond else "  FAIL  ", what)


static func path(nodes: Array, from := 0.0, to := 1.0) -> Dictionary:
	return {"tHeader": {"tLoopPointStart": from, "tLoopPointEnd": to}, "ptArrayNodes": nodes.map(func(n): return {"tTime": n[0], "tValueMin": n[1], "tValueMax": n[-1]})}


func trail(more := {}, event := {}) -> Trails:
	var rec := {"__type": "TrailDefinition", "dwTrailDefFlags": 1, "flBaseWidth": 0.5, "nSegmentCount": 4, "tTrailLengthRange": [2, 0], "tTrailDurationRange": [1, 0],
		"tSystemDurationRange": [1, 0], "flOutroDuration": 0.5, "nTrailType": 2, "eTrailSpawnType": 2, "eNormalAxis": 2, "nCircleSegmentCount": 6, "fTextureRepeatCount": 1}
	rec.merge(more, true)
	var e := {"width": 1.0, "length": 1.0, "seconds": 0.0}
	e.merge(event, true)
	var t = Trails.begin(holder, Trails.from_record(rec, 1, LOOK), e, func(): return at)
	t.set_process(false)
	return t


static func box(t) -> AABB:
	return (t.mesh as ArrayMesh).get_aabb() if (t.mesh as ArrayMesh).get_surface_count() > 0 else AABB()


func fly(t, seconds: float, speed: Vector3, fps := 60.0) -> void:
	for i in roundi(seconds * fps):
		at = at.map(func(x): return (x as Transform3D).translated(speed / fps))
		t.step(1.0 / fps)


func _initialize() -> void:
	create_timer(100.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	await process_frame
	holder = Node3D.new()
	root.add_child(holder)
	_by_hand()
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check_trails: cannot open the game")
		quit(2)
		return
	_by_the_game(s)
	print("check_trails: %d failed" % failed)
	quit(1 if failed > 0 else 0)


func _by_hand() -> void:
	var c := Curves.of({"p": path([[0, 0.0], [0.5, 1.0, 3.0], [1.0, 0.0], [3.4e38, 9.0]], 0.25, 0.75)}, "p")
	ok(is_equal_approx(Curves.at(c, 0.25), 1.0) and is_equal_approx(Curves.at(c, 1.0), 0.0), "a curve goes through its keys, those past 1 left out")
	ok(is_equal_approx(Curves.now(c, 1.0, 1.0, true), 2.0) and is_equal_approx(Curves.now(c, 5.0, 1.0, false), 0.0), "one that goes on stays in its section, another ends")
	at = [Transform3D.IDENTITY]
	var t := trail()
	fly(t, 3.0, Vector3(4, 0, 0))
	ok(absf(box(t).size.x - 4.0) < 0.1, "by the second: 1 s at 4 m/s is 4 m long (%.2f)" % box(t).size.x)
	ok(absf(box(t).size.y - 0.5) < 0.01, "as wide as flBaseWidth, turned to the eye (%.2f)" % box(t).size.y)
	ok(t._pieces.size() <= 6, "in its pieces (%d)" % t._pieces.size())
	fly(t, 2.0, Vector3.ZERO)
	ok(box(t).size.x * box(t).size.y < 0.001, "at rest it is gone after its duration")
	var slow := trail()
	fly(slow, 3.0, Vector3(4, 0, 0), 5.0)
	ok(absf(box(slow).size.x - 4.0) < 0.1 and slow._pieces.size() >= 4, "the same at 5 frames a second (%.2f, %d)" % [box(slow).size.x, slow._pieces.size()])
	var way := trail({"eTrailSpawnType": 1})
	fly(way, 3.0, Vector3(4, 0, 0))
	ok(absf(box(way).size.x - 2.0) < 0.1, "by the metre: tTrailLengthRange long (%.2f)" % box(way).size.x)
	var longer := trail({"eTrailSpawnType": 1}, {"length": 1.5, "width": 0.4})
	fly(longer, 3.0, Vector3(4, 0, 0))
	ok(absf(box(longer).size.x - 3.0) < 0.1 and absf(box(longer).size.y - 0.2) < 0.01, "the event's own factors of its width and length")
	way.let_go()
	fly(way, 0.4, Vector3(4, 0, 0))
	ok(not way.is_queued_for_deletion(), "let go, it goes out within its flOutroDuration")
	fly(way, 0.2, Vector3(4, 0, 0))
	ok(way.is_queued_for_deletion(), "and is gone then")
	var once := trail({"dwTrailDefFlags": 0})
	fly(once, 1.1, Vector3(4, 0, 0))
	ok(once._going >= 0.0, "one that does not go on ends with its tSystemDurationRange")
	# a blade: from its base to its tip, swung
	at = [Transform3D.IDENTITY, Transform3D(Basis(), Vector3(0, 0, 0.5)), Transform3D(Basis(), Vector3(0, 0, 1))]
	var blade := trail({"nTrailType": 0, "flBaseWidth": 0.0})
	fly(blade, 1.0, Vector3(4, 0, 0))
	ok(absf(box(blade).size.z - 1.0) < 0.01, "between a weapon's hardpoints it is as wide as they are apart (%.2f)" % box(blade).size.z)
	at = [Transform3D.IDENTITY]
	var lying := trail({"nTrailType": 0, "dwTrailDefFlags": 17})
	fly(lying, 1.0, Vector3(4, 0, 0))
	ok(box(lying).size.z < 0.01 and absf(box(lying).size.y - 0.5) < 0.01, "one laid on the ground lies flat")
	var tube := trail({"nTrailType": 3})
	fly(tube, 1.0, Vector3(4, 0, 0))
	ok(absf(box(tube).size.z - 0.5) < 0.1 and box(tube).size.y > 0.4, "a tube is round")
	var rising := trail({"pathWorldVelocityOverTime": path([[0, [0, 0, 2]]])})
	fly(rising, 2.0, Vector3(4, 0, 0))
	ok(absf(box(rising).size.z - 2.0) < 0.2, "what is laid rises with its velocity (%.2f)" % box(rising).size.z)
	at = []
	rising.step(0.01)
	ok(rising._going >= 0.0, "a source that is gone lets it go")
	ok(Trails.of_event({"snoTrail": {"sno": 5}, "vecScalar": [0, 0]}).is_empty(), "an event with no width and no length draws nothing")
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
	for e in s.toc_entries(45):
		ids.append(int(e.id))
	ids.sort()
	for n in range(0, ids.size(), 9):
		if Time.get_ticks_msec() - t0 > 45000:
			break
		var d := Trails.read(s, ids[n])
		if d.is_empty():
			none += 1
			continue
		seen += 1
		kinds[int(d.rec.nTrailType)] = int(kinds.get(int(d.rec.nTrailType), 0)) + 1
		at = [Transform3D.IDENTITY]
		var t = Trails.begin(holder, d, {"width": 1.0, "length": 1.0, "seconds": 0.0}, func(): return at)
		t.set_process(false)
		fly(t, 0.4, Vector3(6, 1, 0), 30.0)
		var b := box(t)
		if not (b.size.is_finite() and b.size.length() < 200.0):
			bad.append([ids[n], b])
		t.free()
	ok(seen > 40 and bad.is_empty(), "%d trails of the game drawn (by type %s), %d without a record or a picture, bad: %s; %d ms" % [seen, kinds, none, bad.slice(0, 4), Time.get_ticks_msec() - t0])
