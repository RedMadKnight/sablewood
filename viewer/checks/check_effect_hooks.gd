# Checks that the game plays what more_effects.gd knows: headless, on the game's records.
#   godot --headless --path . --script res://viewer/checks/check_effect_hooks.gd -- <game dir> <definitions.json> [film ids]
extends SceneTree

var bad := 0


func _expect(what: String, ok: bool) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var a := OS.get_cmdline_user_args()
	var st = ClassDB.instantiate("SwStorage")
	if a.size() < 2 or st == null or not st.open(a[0]) or not st.load_definitions(a[1]):
		print("check_effect_hooks: cannot open the game")
		quit(2)
		return
	for file in ["state_looks", "ambient", "igc_player", "quest_runner", "scenes", "talk_turns"]:
		var s = load("res://viewer/%s.gd" % file)
		_expect("%s.gd is read" % file, s != null and s.can_instantiate())
	_weapon()
	if a.size() < 3:      # (a film takes its own minute)
		_openings(st)
	_films(st, a.slice(2))
	if a.size() > 2:
		await _film(st, int(a[2]))
	print("check_effect_hooks: %d failed" % bad)
	quit(1 if bad > 0 else 0)


func _weapon() -> void:
	var More = load("res://viewer/more_effects.gd")
	var body := Node3D.new()
	var hand := Node3D.new()
	body.add_child(hand)
	root.add_child(body)
	hand.set_meta("weapon_points", {5: Transform3D(Basis.IDENTITY, Vector3(0, 0, 1))})
	var got: Array = More.weapon_place(body, 5)
	_expect("a weapon's hardpoint is found on the hand's node", got.size() == 2 and got[0] == hand and (got[1] as Transform3D).origin.z == 1.0)
	_expect("and one it has not is not", More.weapon_place(body, 6).is_empty())
	var none := func(h: int): return Transform3D.IDENTITY if h == 0 else null
	_expect("a missing hardpoint is the body", More._one(none, 77) is Transform3D)
	_expect("but not a blade's", More._one(none, More.BLADE[2]) == null)
	body.free()


class View extends Node3D:
	var play_actor := 0
	var tex_max := 32
	var area_sound = null
	var clip_sound = null
	var particle_defs := {}
	func _particle_extra(_d): return {"facing": 8}
	func _packed(_glb): return null


class Around extends Node3D:      # ambient.gd as state_looks.gd asks it
	var view := View.new()
	func _view(): return view
	func _made_of(_made, glb): return load("res://viewer/ambient.gd")._made_of(null, glb)


# Things of the game that are opened: what they show, on their own bodies, begins and does not leave them faded by mistake.
func _openings(st) -> void:
	var Looks = load("res://viewer/state_looks.gd")
	var around := Around.new()
	root.add_child(around)
	around.add_child(around.view)
	var kinds := {}
	var things := 0
	var shown := 0
	var until := Time.get_ticks_msec() + 30000
	for x in st.toc_entries(1):
		if things >= 25 or Time.get_ticks_msec() > until:
			break
		if not String(x.name).to_lower().contains("chest"):
			continue
		var group: int = Looks._opening(st, int(x.id))
		if group <= 0:
			continue
		things += 1
		var looks = Looks.new()
		looks.ambient = around
		for what in ["opening", "opened"]:
			var k: Dictionary = Looks._read(st, around.view, what, int(x.id), false, 32)
			for e in k.items:
				if e.has("more"):
					kinds["%s %s" % [what, e.more.kind]] = int(kinds.get("%s %s" % [what, e.more.kind], 0)) + 1
			looks._kinds["%s:%d" % [what, int(x.id)]] = k
			var app := int(st.actor_animations(int(x.id)).get("appearance", -1))
			var body: Node3D = load("res://viewer/ambient.gd")._made_of(null, st.model_glb(app, 0, 0)) if app > 0 else null
			if body == null:
				continue
			around.add_child(body)
			var on := {"shows": {what: {"left": INF, "clip": false}}}
			for i in 5:
				looks.tick(around, [[on, body, int(x.id), false, 0.5]], 0.1)
			shown += 1 if around.get_children().any(func(c): return c != body and c != around.view and not c.is_queued_for_deletion()) else 0
			looks.tick(around, [], 0.1)
			body.free()
			for c in around.get_children():
				if c != around.view:
					c.free()
	_expect("%d things that are opened, of %d what they show was seen to begin: %s" % [things, shown, kinds], things > 0 and shown > 0)
	around.queue_free()


# The films' events: how many of each kind are read, and how many are on an object the film has.
func _films(st, ids: Array) -> void:
	var Player = load("res://viewer/igc_player.gd")
	var More = load("res://viewer/more_effects.gd")
	for id in ids:
		var p := {"events": [], "length": 0.0}
		Player._flatten(st, int(id), 0.0, 0, p)
		var has := {}
		for e in p.events:
			if e.type == "AddObject":
				has[int(e.ev.get("dwID", -1))] = true
		var kinds := {}
		var lost := 0
		for e in p.events:
			var m: Dictionary = More.of_event(e.ev)
			if m.is_empty():
				continue
			kinds[m.kind] = int(kinds.get(m.kind, 0)) + 1
			var on := int(m.object) if int(m.get("object", 0)) > 0 else int(e.ev.get("dwActorID", 0)) if int(e.ev.get("dwActorID", 0)) > 0 else int(e.on.get("id", 0))
			lost += 1 if on > 0 and not has.has(on) else 0
		_expect("%s: %s, %d on an object the film adds not" % [st.sno_info(int(id)).get("name", "?"), kinds, lost], not kinds.is_empty() or not (p.get("crowds", {}) as Dictionary).is_empty())


# One film played through without a picture, a fifth of a second a step: its effects begin on its objects and are gone after it.
func _film(st, id: int) -> void:
	var game = root.get_node("Game")
	game.storage = st
	var Player = load("res://viewer/igc_player.gd")
	var Shakes = load("res://viewer/shakes.gd")
	var p: Dictionary = Player.prepare(st, id, -1, 32)
	var world := Node3D.new()
	root.add_child(world)
	var film = Player.new()
	film.storage = st
	film.world = world
	root.add_child(film)
	film.set_process(false)
	film.start(p)
	var most := {}
	var seen := 0
	while film.playing and film.t < float(p.length):
		film.t += 0.2
		film._last_us = 0
		film._process(0.0)
		seen = maxi(seen, film._extra.size())
		for x in film._extra:
			if is_instance_valid(x.node):
				most[String(x.node.name).rstrip("0123456789@")] = true
		if Engine.get_process_frames() % 20 == 0:
			await process_frame
	print("        the film's own count: ", film.stats)
	_expect("effects of the film begin (at most %d at once: %s)" % [seen, most.keys()], int(film.stats.get("effects", 0)) > 0 or int(film.stats.get("crowds", 0)) > 0)
	film.stop()
	_expect("none is left after it", film._extra.is_empty() and not Shakes.film)
	await process_frame
	film.queue_free()
	world.queue_free()
