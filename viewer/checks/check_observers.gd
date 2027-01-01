# The play camera's observers (observers.gd): what a record says, the easings, which goes before which, the way there and back, the volumes
# of the game's marker sets, and the hero's camera moved by them.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_observers.gd -- <game dir> <definitions.json>
extends SceneTree

const Observers = preload("res://viewer/observers.gd")
const AreaSound = preload("res://viewer/area_sound.gd")
const Weather = preload("res://viewer/weather.gd")

class Lens extends Camera3D:
	var target := Vector3.ZERO
	var distance := 20.0
	var yaw := 0.3
	var pitch := -0.9
	func _apply() -> void:
		pass

var _bad := 0


func ok(cond: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	_bad += 0 if cond else 1


func _passed(ms: int) -> void:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		await process_frame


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
	print("the records")
	var ids := []
	for e in s.toc_entries(26):
		ids.append(int(e.id))
	var read := 0
	for id in ids:
		Observers.know(s, id)
		read += 0 if Observers.known(id).is_empty() else 1
	ok(ids.size() > 100 and read >= ids.size() - 8, "%d of %d observers read" % [read, ids.size()])
	var play := Observers.known(1526)
	ok(absf(float(play.length) - 17.8) < 0.1 and absf(float(play["in"]) - 1.2) < 1e-4 and absf(float(play["out"]) - 1.5) < 1e-4 and absf(float(play.lag) - 0.66) < 1e-4, "the play camera's: %s" % play)
	var at := Observers.pose(play, Vector3(10, 20, 3))
	ok((at.origin - Vector3(10.25, 20.25, 2.8)).is_equal_approx(Vector3(9.56, 9.56, 14.5) * 0.9) and (-at.basis.z).dot((Vector3(10.25, 20.25, 2.8) - at.origin).normalized()) > 0.9999 and at.basis.determinant() > 0.99, "where it stands and looks")
	ok(Observers.eased(0, 0.25) == 0.25 and Observers.eased(19, 0.5) == 0.25 and Observers.eased(20, 0.5) == 0.75 and Observers.eased(30, 0.5) == 0.5 and Observers.eased(21, 0.1) < 0.1, "the easings")

	print("which is in force")
	var a := play.duplicate()
	a.merge({"id": 7, "length": 30.0, "in": 0.1, "out": 0.1}, true)
	var b := play.duplicate()
	b.merge({"id": 8, "length": 10.0, "turn": float(play.turn) + 1.0, "in": 0.1, "out": 0.1}, true)
	var o := Observers.new()
	o.start(play)
	o.claim("volume", a, Observers.RANK.VOLUME)
	ok(absf(float(o.step().length) - float(play.length)) < 2.0, "it sets out from the play camera")
	await _passed(150)
	ok(is_equal_approx(float(o.step().length), 30.0) and o.held == 1.0, "and is there in its own time")
	o.claim("area", b, Observers.RANK.AREA)
	ok(is_equal_approx(float(o.step().length), 30.0) and o.place_length() == 10.0, "an area's stays under a volume's")
	o.let_go("volume")
	await _passed(150)
	ok(is_equal_approx(float(o.step().length), 10.0) and o.held == 0.0, "the volume left, the area's")
	o.claim("talk", a, Observers.RANK.TALK, 0.0)
	ok(is_equal_approx(float(o.step().length), 30.0), "a talk's at once, where no time is given")
	o.let_go("talk", 0.0)
	o.let_go("area", 0.0)
	ok(is_equal_approx(float(o.step().length), float(play.length)), "and all gone, the play camera")

	print("the volumes of the marker sets")
	var box := {"inv": Transform3D(Basis(Vector3(0, 0, 1), PI / 2), Vector3(5, 0, 0)).affine_inverse(), "half": Vector3(4, 1, 2), "shape": 0, "size": 8.0, "observer": 7, "layers_if": [], "active_if": 0}
	var ball := {"inv": Transform3D.IDENTITY, "half": Vector3(13, 1, 1), "shape": 1, "size": 13.0, "observer": 8, "layers_if": [51], "active_if": 52}
	var yes := func(_c): return true
	ok(Observers.at([box, ball], Vector3(5, 3.5, 0), yes, yes) == 7 and Observers.at([box, ball], Vector3(8, 0, 0), yes, yes) == 8 and Observers.at([box, ball], Vector3(0, 14, 0), yes, yes) == 0, "a turned box, a ball, the smallest first")
	ok(Observers.at([ball], Vector3.ZERO, func(c): return c != 51, yes) == 0 and Observers.at([ball], Vector3.ZERO, yes, func(_c): return null) == 0, "not while a condition of its layer does not hold, nor its own cannot be told")
	var found := {}
	for set_sno in [1027015, 1042441, 1211858, 708533, 76136]:
		var e := {"observers": [], "volumes": [], "level_areas": [], "portals": [], "emitters": []}
		AreaSound._collect(s, set_sno, Transform3D.IDENTITY, Vector3.ONE, 0, e, {}, false)
		found[set_sno] = (e.observers as Array).filter(func(v): return not Observers.known(int(v.observer)).is_empty()).size()
	ok(found == {1027015: 1, 1042441: 3, 1211858: 7, 708533: 1, 76136: 2}, "found in the records: %s" % found)
	Observers.know_area(s, 963274, s.record(963274))
	Observers.know_area(s, 1, {})
	ok(Observers.of_areas([1, 963274]) > 0 and Observers.of_areas([1]) == 0 and Observers.of_areas([1, 2]) == -1 and not Observers.known(Observers.of_areas([963274])).is_empty(), "a level area's override: %d" % Observers.of_areas([963274]))

	print("an effect group's event")
	var m := Observers.of_event({"__type": "TriggerEventCameraTransitionToObserver", "snoObserver": {"sno": 1526, "name": "observer"}, "tDuration": 0.0, "eBlendEasing": 30})
	Observers.shown = o
	a.id = 1526
	var lasting := Observers.begin(root, m, a)
	ok(o.claims("event") and is_equal_approx(float(o.step().length), 30.0), "it moves the camera")
	lasting.free()
	ok(not o.claims("event"), "its owner gone, the camera comes back")
	Observers.begin(root, m, a)
	Observers.begin(root, Observers.of_event({"__type": "TriggerEventCameraTransitionToObserver", "snoObserver": null, "tDuration": 0.0}), {"nothing": true})
	ok(not o.claims("event"), "and with the event that names none")

	print("the hero's camera")
	var h = load("res://viewer/hero.gd").new()
	var lens := Lens.new()
	root.add_child(lens)
	h.camera = lens
	h.up = Transform3D.IDENTITY
	h.observe_anew(play)
	h._observe()
	ok(lens.distance == 20.0 and lens.yaw == 0.3 and lens.pitch == -0.9, "the play camera changes nothing")
	var angle := lens.fov
	b.fov = float(play.fov) + deg_to_rad(5.0)
	h.observers.claim("volume", b, Observers.RANK.VOLUME, 0.0)
	h._observe()
	ok(absf(lens.distance - 20.0 * 10.0 / float(play.length)) < 0.01 and absf(lens.yaw - 1.3) < 1e-3 and absf(lens.fov - angle - 5.0) < 0.01, "a volume's: %.2f m, turned %.2f, %.1f degrees" % [lens.distance, lens.yaw, lens.fov])
	lens.distance *= 1.1
	lens.yaw += 0.2
	h.observers.let_go("volume", 0.0)
	h._observe()
	ok(absf(lens.distance - 22.0) < 0.01 and absf(lens.yaw - 0.5) < 1e-3 and absf(lens.fov - angle) < 0.01, "and back, with the player's own zoom and turn")
	h.boss_camera.by = 1.5
	h._observe()
	var far := lens.distance
	h.observers.claim("volume", a, Observers.RANK.VOLUME, 0.0)
	h._observe()
	ok(absf(far - 33.0) < 0.01 and absf(lens.distance - 22.0 * 30.0 / float(play.length)) < 0.01, "a volume's goes before a boss's distance")
	h.observers.let_go("volume", 0.0)
	h._observe()
	var most := 0.0
	var x := 0.0
	h._lagging(Vector3.ZERO)
	for i in 60:
		await process_frame
		x += 0.1
		h.position = Vector3(x, 0, 2)
		h._follow()      # (as in play: this sets _followed before it asks for the lag)
		most = maxf(most, x - h._lagging(h.position).x)
	ok(most > 0.3 and most < 0.6601, "he runs, it comes %.2f m behind" % most)
	ok(h._lagging(Vector3(500, 0, 0)).x == 500.0, "put elsewhere, it is there at once")

	print("a film's end")
	var Film = load("res://viewer/igc_player.gd")
	var ground := Node3D.new()
	ground.rotation.x = -PI / 2
	root.add_child(ground)
	var film = Film.new()
	root.add_child(film)
	film.set_process(false)
	film.world = ground
	film.view_camera = Camera3D.new()
	ground.add_child(film.view_camera)
	film.view_camera.position = Vector3(50, 40, 30)
	film.view_camera.fov = 35.0
	film.hero = Node3D.new()
	root.add_child(film.hero)
	film.hero_was = {"transform": Transform3D.IDENTITY}
	film._free_camera(false)
	film.camera.transform = Transform3D(Basis.IDENTITY, Vector3(0, 0, 10))
	film.fov = 20.0
	var p := {"events": [], "length": 0.0}
	Film._flatten(s, 1024663, 0.0, 0, p)
	var ends: Array = p.events.filter(func(e): return e.type == "CameraTransitionToObserver")
	ok(ends.size() == 1 and not Film._is_more(load("res://viewer/more_effects.gd").of_event(ends[0].ev)) and float(ends[0].ev.tDuration) > 0.0, "the film 1024663 has it: %s s" % (str(ends[0].ev.tDuration) if not ends.is_empty() else "-"))
	if not ends.is_empty():
		film.t = float(ends[0].t)
		film._run(ends[0])
		var from: Vector3 = film.camera.position
		film.t += float(ends[0].ev.tDuration) * 0.5
		film._step_camera()
		var half: Vector3 = film.camera.position
		film.t += float(ends[0].ev.tDuration)
		film._step_camera()
		ok(from.is_equal_approx(Vector3(0, 0, 10)) and half.distance_to(from) > 5.0 and film.camera.position.is_equal_approx(Vector3(50, 40, 30)) and absf(film.fov - 35.0) < 0.01, "its camera goes over into the play camera: %s, %s, %s" % [from, half, film.camera.position])

	print("the fog")
	var w := Node3D.new()
	root.add_child(w)
	var inner := Node3D.new()
	w.add_child(inner)
	var v := {"world": inner}
	var fogs := {}
	Weather.height_fog(v, {"fog_color": Color.WHITE, "fog_exponent": 0.01, "fogged": true}, fogs)
	Weather.fog_seen(v, fogs, 1.5, 0.6)
	var mat: ShaderMaterial = (fogs[v] as MeshInstance3D).material_override
	ok(mat.get_shader_parameter("start_by") == 1.5 and mat.get_shader_parameter("density_by") == 0.6, "begins farther off and is thinner")
	print("observers: %s" % ("all right" if _bad == 0 else "%d wrong" % _bad))
	h.free()
	quit(0 if _bad == 0 else 1)
