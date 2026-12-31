# A check of the forces on fallen bodies and cloth (docs/14_effects.md E6; forces.gd): whom they reach, how hard, once or on and on; then
# every record of the game. No window.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_forces.gd -- <game dir> <definitions.json>
extends SceneTree

const Forces = preload("res://viewer/forces.gd")
const Ragdoll = preload("res://viewer/ragdoll.gd")
const Cloth = preload("res://viewer/cloth_modifier.gd")
const MoreEffects = preload("res://viewer/more_effects.gd")
var failed := 0
var holder: Node3D
var at := [Transform3D.IDENTITY]


func ok(cond: bool, what: String) -> void:
	failed += 0 if cond else 1
	print("  ok    " if cond else "  FAIL  ", what)


static func path(nodes: Array, from := 0.0, to := 1.0) -> Dictionary:
	return {"tHeader": {"tLoopPointStart": from, "tLoopPointEnd": to}, "ptArrayNodes": nodes.map(func(n): return {"tTime": n[0], "tValueMin": n[1], "tValueMax": n[-1]})}


func _initialize() -> void:
	create_timer(100.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	await process_frame
	holder = Node3D.new()
	root.add_child(holder)
	_by_hand()
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check_forces: cannot open the game")
		quit(2)
		return
	_by_the_game(s)
	print("check_forces: %d failed" % failed)
	quit(1 if failed > 0 else 0)


func force(more := {}, e := {}) -> Forces:
	var rec := {"__type": "ExplosionDefinition", "dwFlags": 16, "eType": 0, "wvDirection": [1, 0, 0], "pathMagnitudePerSec": path([[0, 100.0]]), "pathRadius": path([[0, 3.0]]),
		"aHorizontalAngle": PI, "aVerticalAngle": PI, "flDuration": 0, "flChance": 1, "flFrequency": 20, "flClothScaleFactor": 1}
	rec.merge(more, true)
	var f = Forces.begin(holder, Forces.from_record(rec, 1), e, func(): return at)
	f.set_physics_process(false)
	return f


# A body of two bones of 10 kg each at `p`, as a ragdoll has them.
func body(p: Vector3) -> Node3D:
	var s := Node3D.new()
	s.add_to_group(Ragdoll.GROUP)
	holder.add_child(s)
	for i in 2:
		var b := PhysicalBone3D.new()
		b.mass = 10.0
		s.add_child(b)
		b.global_position = p
	return s


func speed(s: Node) -> Vector3:
	return (s.get_child(0) as PhysicalBone3D).linear_velocity


func _by_hand() -> void:
	var near := body(Vector3(2, 0, 0))
	var far := body(Vector3(0, 5, 0))
	var f := force()
	f.step(0.02)
	ok(speed(near).is_equal_approx(Vector3(5, 0, 0)) and speed(far) == Vector3.ZERO, "100 kg m/s throw 20 kg by 5 m/s, away, within its radius (%s)" % speed(near))
	var late := body(Vector3(0, 2, 0))
	f.step(0.02)
	ok(speed(near).is_equal_approx(Vector3(5, 0, 0)) and speed(late).is_equal_approx(Vector3(0, 5, 0)), "a single blow throws each body once, also one that falls just after")
	ok(Cloth.forces.is_valid(), "the cloth asks for the forces")
	var g := force({"pathMagnitudePerSec": path([[0, 80.0]])})
	g.step(0.02)
	g._process(0.02)
	ok((Cloth.forces.call(Vector3(0, 1, 0)) as Vector3).is_equal_approx(Vector3(0, 1, 0)), "a cloth of 80 kg gets 1 m/s of 80 kg m/s")
	g._process(0.02)
	ok(Cloth.forces.call(Vector3(0, 1, 0)) == Vector3.ZERO, "once")
	for i in 12:
		f.step(0.02)
	ok(f.is_queued_for_deletion(), "it ends")
	for x in holder.get_children():
		x.free()
	ok(not Cloth.forces.is_valid(), "without forces the cloth asks nobody")
	var ahead := body(Vector3(2, 0, 0))
	var aside := body(Vector3(0, 2, 0))
	force({"eType": 1, "aHorizontalAngle": 0.87}).step(0.02)
	ok(speed(ahead).x > 4.9 and speed(aside) == Vector3.ZERO, "one along a direction takes those before it")
	for x in holder.get_children():
		x.free()
	var long := body(Vector3(2, 0, 0))
	var c := force({"dwFlags": 48, "flDuration": 1.0, "pathMagnitudePerSec": path([[0, -20.0]])})
	for i in 50:
		c.step(0.02)
	ok(absf(speed(long).x + 1.0) < 0.06, "one that lasts gives in a second what it says, inward below 0 (%.2f)" % speed(long).x)
	for i in 50:
		c.step(0.02)
	ok(not c.is_queued_for_deletion(), "one that goes on does")
	for x in holder.get_children():
		x.free()
	var first := body(Vector3(1, 0, 0))
	var second := body(Vector3(2, 0, 0))
	force({"dwFlags": 2}).step(0.02)
	ok(speed(first).x > 4.9 and speed(second) == Vector3.ZERO, "one of a death throws the nearest alone")
	var m := MoreEffects.of_event({"__type": "TriggerEventAddObject", "snoname": {"group": 17, "sno": 7}, "vecScalar": [1, 1], "tDuration": 1, "fDoNotParent": 0})
	ok(m.kind == "force" and not m.stays, "an event of an effect group is understood")
	for x in holder.get_children():
		x.free()


func _by_the_game(s) -> void:
	var seen := 0
	var bad := []
	for e in s.toc_entries(17):
		var d := Forces.read(s, int(e.id))
		if d.is_empty():
			bad.append([int(e.id), "unread"])
			continue
		seen += 1
		var one := body(Vector3(0.1, 0, 0.05))
		var t = Forces.begin(holder, d, {"strong": 1.0, "far": 1.0, "seconds": 0.0}, func(): return at)
		t.set_physics_process(false)
		for i in 10:
			t.step(1.0 / 60.0)
		if not speed(one).is_finite() or speed(one).length() > 12.0 * 10:
			bad.append([int(e.id), speed(one)])
		t.free()
		one.free()
	ok(seen > 300 and bad.is_empty(), "%d forces of the game played, bad: %s" % [seen, bad])
