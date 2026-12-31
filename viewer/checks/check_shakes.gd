# A check of the camera's shakes and the pad's rumble (docs/14_effects.md E5; shakes.gd): how far it is felt, its axes, its end, what the
# camera gets; then every record of the game. No window.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_shakes.gd -- <game dir> <definitions.json>
extends SceneTree

const Shakes = preload("res://viewer/shakes.gd")
const MoreEffects = preload("res://viewer/more_effects.gd")
var failed := 0
var holder: Node3D
var at := [Transform3D.IDENTITY]
var hero := Vector3.ZERO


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
		print("check_shakes: cannot open the game")
		quit(2)
		return
	_by_the_game(s)
	print("check_shakes: %d failed" % failed)
	quit(1 if failed > 0 else 0)


func shake(more := {}, e := {}) -> Shakes:
	var rec := {"__type": "ShakeDefinition", "dwShakeFlags": 0, "tSystemDuration": 1.0, "tOutroDuration": 0.5, "pathMinRange": path([[0, 3.0]]), "pathMaxRange": path([[0, 13.0]]),
		"pathCameraPositionAmplitude": path([[0, [0, 0, 0.2]]]), "pathCameraPositionFrequency": path([[0, [0, 0, 5]]])}
	rec.merge(more, true)
	var s = Shakes.begin(holder, Shakes.from_record(rec, 1), e, func(): return at)
	s.set_process(false)
	return s


func _by_hand() -> void:
	Shakes.hero_at = func(): return hero
	var s := shake()
	s.step(0.05)                             # a quarter of a wave
	ok(s.now.is_equal_approx(Vector3(0, 0, 0.2)), "a quarter of its wave on it is at its amplitude (%s)" % s.now)
	hero = Vector3(8, 0, 0)
	s.step(0.0)
	ok(absf(s.now.z - 0.1) < 0.001, "half of it is felt half way between its two ranges")
	hero = Vector3(14, 0, 0)
	s.step(0.0)
	ok(s.now == Vector3.ZERO, "nothing past the second")
	hero = Vector3.ZERO
	var cam := Camera3D.new()
	holder.add_child(cam)
	cam.global_basis = Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0))      # its up is the world's
	s.step(0.0)
	Shakes.felt(cam)
	ok(absf(cam.v_offset - 0.2) < 0.001 and absf(cam.h_offset) < 0.001, "the camera goes up with it (%.3f)" % cam.v_offset)
	for i in 10:
		s.step(0.1)
	ok(s._going >= 0.0 and not s.is_queued_for_deletion(), "it goes out after its time")
	for i in 6:
		s.step(0.1)
	ok(s.is_queued_for_deletion() and s.now == Vector3.ZERO, "and is gone")
	var on := shake({"dwShakeFlags": 1})
	for i in 40:
		on.step(0.1)
	ok(on._going < 0.0, "one that goes on does")
	at = [Transform3D(Basis(Vector3(0, 0, 1), PI / 2.0), Vector3.ZERO)]
	var own := shake({"dwShakeFlags": 2, "pathCameraPositionAmplitude": path([[0, [0.2, 0, 0]]]), "pathCameraPositionFrequency": path([[0, [5, 0, 0]]])}, {"strong": 2.0})
	own.step(0.05)
	ok(own.now.is_equal_approx(Vector3(0, 0.4, 0)), "one with axes of its own goes along them, by the event's factor (%s)" % own.now)
	at = [Transform3D.IDENTITY]
	var pads := Shakes.from_record({"__type": "VibrationDefinition", "dwFlags": 0, "tSystemDuration": 1.0, "wdMinRange": 3, "wdMaxRange": 3, "unk_d131223": path([[0, 1.0], [1, 0.0]]), "unk_7bb3b91": path([[0, 0.5]])}, 2)
	var r = Shakes.begin(holder, pads, {}, func(): return at)
	r.set_process(false)
	r.step(0.5)
	ok(r.motors.is_equal_approx(Vector2(0.5, 0.5)), "a rumble gives its two motors (%s)" % r.motors)
	var m := MoreEffects.of_event({"__type": "TriggerEventSpawnObject", "snoname": {"group": 38, "sno": 7}, "vecScalar": [1.5, 2], "tHardpointLinks": [{"tInfo": {"dwHash": 5}}], "transform": {"wp": [1, 0, 0]}})
	ok(m.kind == "shake" and m.strong == 1.5 and m.far == 2.0 and m.hash == 5 and m.offset.origin.x == 1.0 and m.stays, "an event of an effect group is understood")
	ok(MoreEffects.of_event({"__type": "TriggerEventSpawnObject", "snoname": {"group": 27, "sno": 7}}).is_empty(), "one of particles is not taken")
	for x in holder.get_children():
		x.free()


func _by_the_game(s) -> void:
	var seen := 0
	var bad := []
	for group in [38, 68]:
		for e in s.toc_entries(group):
			var d := Shakes.read(s, int(e.id))
			if d.is_empty():
				bad.append([int(e.id), "unread"])
				continue
			seen += 1
			var t = Shakes.begin(holder, d, {"strong": 1.0, "far": 1.0, "seconds": 0.0}, func(): return at)
			t.set_process(false)
			var most := 0.0
			for i in 30:
				t.step(1.0 / 60.0)
				most = maxf(most, t.now.length())
			if not is_finite(most) or most > 4.0:
				bad.append([int(e.id), most])
			t.free()
	ok(seen > 200 and bad.is_empty(), "%d shakes and rumbles of the game played, bad: %s" % [seen, bad])
