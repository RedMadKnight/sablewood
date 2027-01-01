# The fields of effect groups that say how a thing ends, goes round, darkens the body, which version of a clip plays and how it comes in
# (effect_ends.gd, state_looks.gd, clip_sound.gd, igc_player.gd): on the game's records, headless.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_effect_fields.gd -- <game dir> <definitions.json>
extends SceneTree

const Ends = preload("res://viewer/effect_ends.gd")

var _bad := 0


func ok(cond: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	_bad += 0 if cond else 1


func _initialize() -> void:
	_run.call_deferred()


func _passed(ms: int) -> void:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		await process_frame


func _held(ends: Dictionary, finite: bool, around: Node) -> Dictionary:
	var em := CPUParticles3D.new()
	around.add_child(em)
	return {"em": em, "ends": ends, "finite": finite, "sys": {"out": 5.0}, "point": {}, "at": Vector3.ZERO, "age": 0.0, "number": 0}


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("usage: -- <game dir> <definitions.json>")
		quit(2)
		return
	var Looks = load("res://viewer/state_looks.gd")
	var ids := {}
	for e in s.toc_entries(14):
		ids[String(e.name)] = int(e.id)

	print("the records")
	var drip: Dictionary = Ends.round_of(s.record(371853))
	ok(drip.size() == 3 and drip.long == 3.0 and absf(float(drip.least) - 0.2) < 1e-4 and absf(float(drip.most) - 3.8) < 1e-4, "a drip goes round: %s" % drip)
	ok(Ends.round_of(s.record(ids["drowned_seahag_frenzy"])).is_empty(), "another group does not")
	var out := []
	Looks._events(s, ids["drowned_seahag_frenzy"], 0.0, -1, false, 0, 0, Transform3D.IDENTITY, false, out)
	var flash: Array = out.filter(func(e): return e.has("times"))
	ok(flash.size() >= 1 and absf(float(flash[0].times_seconds) - 2.0) < 1e-4 and (flash[0].times as Vector3).is_equal_approx(Vector3(29, 53, 41) / 255.0), "a flash that darkens: %s" % str(flash.slice(0, 1)).left(300))
	ok(out.any(func(e): return not (e.ends as Dictionary).is_empty()), "its things know how they end")
	out = []
	Looks._events(s, 371853, 0.0, -1, false, 0, 0, Transform3D.IDENTITY, false, out)
	ok(out.size() > 0 and Looks.rounds(out).size() == 1, "one turn for the whole group: %d things" % out.size())

	print("the ends")
	var around := Node3D.new()
	root.add_child(around)
	var looks = Looks.new()
	looks.ambient = around
	var body := {"node": around, "actor": 1, "on": {}, "flash": [], "mat": null, "skel": null}
	var cut := _held({"dead": 1, "clip": 1, "gone": 1}, true, around)
	var keeps := _held({"dead": 0, "clip": 0, "gone": 0}, true, around)
	var ever := _held({"dead": 0, "clip": 0, "gone": 0}, false, around)
	var goes := _held({"dead": 2, "clip": 2, "gone": 2}, true, around)
	looks._over(body, [cut, keeps, ever, goes], "clip")
	ok(cut.em.is_queued_for_deletion(), "1: gone at once")
	ok(body.left.size() == 1 and is_same(body.left[0], keeps) and not keeps.has("going"), "0: plays on")
	ok(ever.has("going") and goes.has("going") and not goes.em.is_queued_for_deletion(), "2, and one without an end of its own: goes out")
	var plain := _held({"dead": 1, "clip": 1, "gone": 1}, true, around)
	looks._over(body, [plain], "")
	ok(plain.has("going") and not plain.em.is_queued_for_deletion(), "a state's end alone lets out")

	print("the colours")
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	around.add_child(mesh)
	body["shade"] = [{"color": Vector3(0.1, 0.2, 0.3), "by": 1.0, "left": 1.0, "whole": 1.0, "curve": 1, "all": true}]
	looks._color(body, 0.0001)
	var seen: Vector3 = body.mat.next_pass.get_shader_parameter("shade") if body.mat != null and body.mat.next_pass != null else Vector3.ZERO
	ok(seen.distance_to(Vector3(0.1, 0.2, 0.3)) < 0.01 and mesh.material_overlay == body.mat, "the body darkens: %s" % seen)
	looks._color(body, 2.0)
	ok(body.shade.is_empty() and body.mat.next_pass == null, "and is itself again")
	body.flash = [{"all": true, "color": Vector3.ONE, "left": 1.0, "whole": 1.0, "strong": 1.0, "peak": 1.0, "curve": 0}]
	looks._color(body, 0.0001)
	ok((body.mat.get_shader_parameter("even") as Vector3).x > 0.1 and body.mat.get_shader_parameter("glow") == Vector3.ZERO, "a flash of the whole body")

	print("a group that goes round")
	var holders := []
	body.on = {"x": holders}
	var turn := {"long": 0.05, "least": 0.0, "most": 0.02}
	var items := [{"round": turn, "chance": 1.0, "t": 0.0, "color": Vector3.ONE, "seconds": 9.0, "strong": 1.0, "peak": 1.0, "curve": 0, "once": false}]
	body.flash = []
	looks._again(body, {"items": items}, turn, holders)
	await _passed(700)
	var n: int = body.flash.size()
	ok(n >= 3, "%d turns in 0.7 s" % n)
	body.on = {}
	await _passed(150)
	n = body.flash.size()
	await _passed(300)
	ok(body.flash.size() == n, "and no more once its state is over")

	print("the sounds of a clip")
	var ring = load("res://viewer/clip_sound.gd").new()
	var players := []
	for i in 3:
		var p := AudioStreamPlayer.new()
		root.add_child(p)
		var g := AudioStreamGenerator.new()
		g.buffer_length = 5.0
		p.stream = g
		p.play()
		p.set_meta("turn", i)
		players.append(p)
	root.add_child(ring)
	ring.set_process(false)
	var rings := [[players[0], 0, {"dead": 0, "clip": 1}], [players[1], 1, {"dead": 1, "clip": 0}], [players[2], 99, {"dead": 1, "clip": 1}]]
	ring._silence({"rings": rings}, false)
	await _passed(500)
	ok(not players[0].playing and players[1].playing and players[2].playing, "its rustle ends with it, a voice does not, nor what the player plays since")
	ring._silence({"rings": rings}, true)
	await _passed(500)
	ok(not players[1].playing and players[2].playing, "his death ends the voice")
	var found := {"clip": 0, "dead": 0, "all": 0}
	for a in [185991, 224148, 574030]:
		for e in ring.clip_events(s, a):
			found.all += 1
			found.clip += 1 if int(e.ends.get("clip", 0)) != 0 else 0
			found.dead += 1 if int(e.ends.get("dead", 0)) != 0 else 0
	ok(found.all > 2 and found.dead > 0, "the warg's clips: %s" % found)

	print("films")
	var Film = load("res://viewer/igc_player.gd")
	var perms: int = (s.record(789212).get("ptPermutations", []) as Array).size()      # (npcM_insane_HTH_nav_idle: 1,000 plays its fourth in a talk)
	ok(Film._permutation({"nPermutationIndex": 0}, s, 789212) == 0 and Film._permutation({"nPermutationIndex": 3}, s, 789212) == (3 if perms > 3 else 0), "the version named, of %d" % perms)
	var got := {}
	for i in 60:
		got[Film._permutation({"nPermutationIndex": -1, "fRandomPermutation": 1}, s, 789212)] = true
	ok(got.size() == maxi(1, perms) or got.size() > 2, "or any: %s" % str(got.keys()))
	var late := {"tConditions": {"tDelay": 3.0}}
	ok(Film.blend_time(late, {"blend": 0.2}) == 0.2 and Film.blend_time({"eAnimBlendTimeMode": 1, "flOverriddenBlendTime": 0.5}, {"blend": 0.2}) == 0.5
		and Film.blend_time(late.merged({"eAnimBlendTimeMode": 2, "flOverriddenBlendTime": 1.0}), {"blend": 0.2}) == 0.0 and Film.blend_time({}, {"blend": 0.2}) == 0.0, "how long a clip takes to come in")
	var film = Film.new()
	var w1: Dictionary = Film._weather(s, 1197720)
	var w2: Dictionary = Film._weather(s, 614032)
	film._weather_is = w1
	film._apply_weather(w2, "w2", 2.0)
	film.t = 1.0
	film._step_weather()
	var mid: float = float(film._weather_is.fog_exponent)
	film.t = 2.1
	film._step_weather()
	ok(mid > minf(w1.fog_exponent, w2.fog_exponent) and mid < maxf(w1.fog_exponent, w2.fog_exponent) and film._weather_is == w2 and film._weather_way.is_empty(), "a weather comes in: %.4f, %.4f, %.4f" % [w1.fog_exponent, mid, w2.fog_exponent])
	film.free()
	ring.queue_free()
	print("effect fields: %s" % ("all right" if _bad == 0 else "%d wrong" % _bad))
	quit(0 if _bad == 0 else 1)
