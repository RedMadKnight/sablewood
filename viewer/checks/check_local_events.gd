extends SceneTree
# The local events (local_events.gd) on the game's own records: the places and sets, each quest gone through with its own spawners, none
# of them over by itself, the mastery, the chest, the whisper, the harvest's altar, the save.
#   godot --headless --path . --script res://viewer/checks/check_local_events.gd -- <game folder> <definitions.json> [quest]

const PARTS := 6
var passed := 0
var failed := 0
var ended := 0
var st
var Runner
var SidePlay
var Ledger
var Rules
var SaveGame
var View
var WorldStates
var info := {}
var only := 0


class Folk extends Node3D:
	var actors: Array = []
	func open_door_at(_at: Vector3) -> bool: return false
	func life_of(a: Dictionary) -> float: return a.get("life_max", 0.0)
	func drop_holder(h: Node) -> void: actors = actors.filter(func(a): return int(a.get("holder", 0)) != h.get_instance_id())


class Fight extends Node:      # the spawners' are foes, those the set itself places are not
	var stats = null
	var foes := {}
	func monster(actor: int) -> Dictionary: return {"rarity": 0} if foes.has(actor) else {}


class Hero extends Node3D:
	signal arrived
	signal interacted(a: Dictionary)
	var controlled := true
	var ambient = null
	var combat = null
	var talk_spots: Array = []
	var level := 10


class Bag extends RefCounted:
	const CURRENCY_GOLD := "gold"
	var class_sno := -1
	var gold := 0
	func add_currency(_what, n: int) -> void: gold += n
	func add(_it: Dictionary) -> int: return 0
	func cells(_tab: String) -> Array: return []


class Play extends Node:      # prologue.gd as side_play.gd sees it
	var runner
	var quest := 100
	var set_aside := -1
	var done_quests := []
	var side_play
	var tiles := {}
	var _changing := false
	var _igc_pending := false
	var igc_player = null
	var inventory = null
	var view = null
	var talk = null
	var progress = null
	var states = null
	var _land := -1
	var areas := []
	func _progress(_p): return {}
	func _on_counted(_uid: int) -> void: pass
	func _read_plan(id, _world := -1): return {"quest": id}
	func play_instead(_p): pass
	func _areas_of(_p: Vector3) -> Array: return areas


# The world of scenes.gd with its own spawners at work; who they put out are no bodies but entries.
const VIEW := """extends "res://viewer/scenes.gd"
var stood := []
var chests := []
func _ready(): set_process(false)
func _process(_dt): pass
func _place_soon(items: Array, done: Callable) -> void:
	var out := []
	for it in items:
		var n := Node3D.new()
		it.under.add_child(n)
		n.position = it.position
		var a := {"actor": int(it.actor), "node": n, "holder": it.under.get_instance_id(), "groups": it.get("groups", []), "life_max": 10.0, "life": 10.0}
		for k in ["spawner", "rank"]:
			if it.has(k): a[k] = it[k]
		if it.has("marker"):
			a["spawn_marker"] = it.marker
			hero.combat.foes[int(it.actor)] = true
		ambient.actors.append(a)
		out.append(a)
	done.call(out)
func place_prefab(prefab: int, at: Transform3D, done := Callable(), custom := {}, under: Node3D = null) -> bool:
	var d := Gates.blank()
	Gates.collect(Game.storage, prefab, at, d, {}, {}, 1, custom)
	for a in d.actors:
		if int(a.actor_type) != 4:
			var n := Node3D.new()
			under.add_child(n)
			n.position = a.position
			ambient.actors.append({"actor": int(a.sno), "node": n, "holder": under.get_instance_id(), "groups": a.get("groups", []), "life_max": 0.0})
	done.call({"actors": [], "all": d.actors})
	return true
"""


func ok(yes: bool, what: String) -> void:
	passed += 1 if yes else 0
	failed += 0 if yes else 1
	print("%s %s" % ["ok  " if yes else "FAIL", what])


func _initialize() -> void:
	create_timer(1100.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	_run()


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	st = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not st.open(args[0]) or not st.load_definitions(args[1]):
		print("usage: -- <game folder> <definitions.json>")
		quit(2)
		return
	only = int(args[2]) if args.size() > 2 else 0
	root.get_node("Game").storage = st
	load("res://viewer/voice_lines.gd").finding = true
	Runner = load("res://viewer/quest_runner.gd")
	SidePlay = load("res://viewer/side_play.gd")
	Ledger = load("res://viewer/quest_ledger.gd")
	Rules = load("res://viewer/rules.gd")
	SaveGame = load("res://viewer/save_game.gd")
	WorldStates = load("res://viewer/world_states.gd")
	View = GDScript.new()
	View.source_code = VIEW
	View.reload()
	for r in [["events.play", true], ["events.share", 1.0], ["events.come", 70.0], ["whispers.play", true], ["world.whispers", true], ["world.states_set", ""]]:
		Rules.for_now(r[0], r[1])
	load("res://viewer/quest_offers.gd").all = {1: {"name": "none", "if": -1, "roots": [], "after": [], "begin": 0, "area": -1, "prio": -1, "seasons": [], "offered": false, "ways": []}}
	for part in [_places, _each, _left_alone, _mastery, _whisper, _harvest, _saved] if only == 0 else [_places, _each]:
		await part.call()
	ok(ended == PARTS + 1 or only > 0, "all parts ran to their end (%d)" % ended)
	print("local events: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _places() -> void:
	print("-- what the records have")
	var t := Time.get_ticks_msec()
	info = load("res://viewer/local_events.gd").read(st)
	var quests := {}
	for s in info.sets.values():
		quests[int(s.quest)] = true
	print("     %d places (%d of them hubs), %d sets of %d quests, %d level areas; read in %d ms" % [info.places.size(), info.places.filter(func(p): return p.hub).size(), info.sets.size(), quests.size(), info.areas.size(), Time.get_ticks_msec() - t])
	ok(info.places.size() > 150 and info.sets.size() > 250 and info.areas.size() > 450, "there are places, sets and areas")
	ok(info.places.all(func(p): return int(p.world) > 0 and (p.at as Transform3D).origin.length() > 1.0), "each place is somewhere in a world")
	ok(info.chests.size() == 2, "there are two kinds of chests")
	ok(bytes_to_var(var_to_bytes(info)).hash() == info.hash(), "what was read can be kept on the disk")
	ended += 1


func _begin() -> Dictionary:
	var hero := Hero.new()
	root.add_child(hero)
	var folk := Folk.new()
	folk.set_meta("townsfolk", true)
	hero.add_child(folk)
	hero.ambient = folk
	var play := Play.new()
	root.add_child(play)
	play.states = WorldStates.new()
	var view = View.new()
	view.hero = hero
	view.ambient = folk
	play.add_child(view)
	view.world = Node3D.new()
	view.add_child(view.world)
	play.view = view
	var side = SidePlay.new()
	play.side_play = side
	side.play = play
	play.add_child(side)
	side.set_process(false)
	var r = Runner.new()
	r.quest_id = 100
	r.book = Ledger.blank()
	r._reputations_asked = true
	r.offers = side
	r.inventory = Bag.new()
	play.inventory = r.inventory
	play.add_child(r)
	play.runner = r
	r.setup(st, hero, {"arQuestPhases": [{"dwUID": 0, "dwFlags": 2, "arCallbackSets": [{"ptLink": [{"dwDestinationPhaseUID": 1}], "arCallbacks": [
			{"dwUID": 9, "nNeeded": 1, "eIndicatorType": 2, "arSnonameTokens": [], "tScriptMessageMap": {"eEventType": 999, "snoCondition": null, "arEventFilters": []}}]}]},
			{"dwUID": 1, "dwFlags": 0, "arCallbackSets": []}]}, {}, {})
	r.set_process(false)
	r._set_up = true
	hero.combat = Fight.new()      # (after the runner's own look at it)
	hero.add_child(hero.combat)
	var e = side.events
	for w in [e, side.whispers]:
		for i in 4000:
			if not w.info.is_empty():
				break
			await process_frame
	e.info = info
	for b in [side.beside, side.whispers, e]:
		b.attach(r)
		b.set_process(false)
	await _frames(2)
	return {"play": play, "side": side, "r": r, "e": e, "view": view, "hero": hero, "folk": folk}


func _over(g: Dictionary) -> void:
	g.e._leave("the check is done with it")
	g.play.queue_free()
	g.hero.queue_free()
	await _frames(3)


func _lay(g: Dictionary, ms: int, areas := []) -> bool:
	g.hero.position = Vector3(1000, 1000, 0)
	g.e.lay({"key": "1:%d" % ms, "at": Transform3D(Basis(), g.hero.position)}, ms, areas)
	for i in 2000:
		if not g.e.sides.is_empty():
			break
		await process_frame
	for s in g.e.sides.values():
		s.set_process(false)
	return not g.e.sides.is_empty()


# The hero's part, `dt` s: he fells who stands (`fells` of them at a time), uses and talks to what is waited for, stands by what fills.
func _step(g: Dictionary, dt: float, fells := 3, acts := true) -> void:
	g.view._spawn_tick(dt)
	var s = g.e.sides.values()[0]
	s._process(dt)
	if g.e.sides.is_empty():
		return
	# (one the set itself places and a step wants slain is a foe)
	for cb in s._callbacks():
		if s._type(cb) == 0 and s._actor_of(cb) > 0 and fells > 0:
			for a in g.folk.actors:
				if int(a.actor) == s._actor_of(cb) and not a.has("spawn_marker"):
					a["life_max"] = 10.0
					g.hero.combat.foes[int(a.actor)] = true
	for a in g.e.foes().slice(0, fells):
		a["life"] = 0.0
		a["dead"] = true
		g.r._kill_posted(a)
		if g.e.sides.is_empty():
			return
	if not acts or s.current < 0:
		return
	for cb in s._callbacks():
		if s._had(cb):
			continue
		if s._type(cb) == 32 or s._by_linked(cb):
			for k in s.uses(cb).slice(0, 1):
				var n := Node3D.new()
				g.e.active.holder.add_child(n)
				n.position = s.markers[k].position
				g.hero.interacted.emit({"actor": int(s.markers[k].sno), "node": n, "groups": []})
				return
		elif s._type(cb) in [10, 11]:
			for a in s._speakers(cb).slice(0, 1):
				for t in g.e.talks_with(g.r, a):
					for ty in [10, 11]:
						if s.current >= 0:
							g.r._post(ty, {"conversation": int(t.conv), "marker": String(t.marker)})
					return
		elif s._type(cb) == 80:
			for k in s.chargeables(cb):
				if float(s.charge.get(k, 0.0)) < 1.0:
					g.hero.position = s.markers[k].position
					return
		elif s._type(cb) in s.REACHES and s._can(cb):
			for k in s._triggers():
				if s.markers.has(k):
					g.hero.position = s.markers[k].position
					break


func _each() -> void:
	print("-- each quest gone through, by its first set")
	var first := {}
	for ms in info.sets:
		var q := int(info.sets[ms].quest)
		if only in [0, q] and (not first.has(q) or ms < first[q]):
			first[q] = ms
	var bad := []
	var helped := []
	var mastered := 0
	var g: Dictionary = await _begin()
	var got := []
	g.e.ended_one.connect(func(q, m): got.append([q, m]))
	for q in first:
		got.clear()
		g.play.view.chests = []
		if not await _lay(g, first[q]):
			bad.append([q, "does not stand"])
			continue
		var s = g.e.sides.values()[0]
		var time := 0.0
		var way := [s.current]
		while not g.e.sides.is_empty() and time < 900.0:
			_step(g, 0.5)
			time += 0.5
			if is_instance_valid(s) and s.current != way[-1]:
				way.append(s.current)
			if int(time) % 10 == 0:
				await process_frame
		var name := String(st.sno_info(q).get("name", ""))
		print("     %s (%d, set %d): %s in %d s by %s" % [name, q, first[q], "done" + (" with mastery" if not got.is_empty() and got[0][1] else "") if not got.is_empty() else "NOT DONE", int(time), way])
		if got.is_empty():
			bad.append([name, way])
		elif got[0][1]:
			mastered += 1
		g.e._leave("the check goes on")
		await _frames(2)
	ok(bad.is_empty(), "all %d go to their end (%s)" % [first.size(), bad])
	print("     %d of them with mastery" % mastered)
	await _over(g)
	ended += 1


# Nobody does anything: no event is done, and the hero who goes away leaves it behind.
func _left_alone() -> void:
	print("-- nobody fights")
	var g: Dictionary = await _begin()
	var got := []
	g.e.ended_one.connect(func(q, _m): got.append(q))
	var seen := {}
	for ms in info.sets:
		var q := int(info.sets[ms].quest)
		if seen.has(q):
			continue
		seen[q] = true
		if not await _lay(g, ms):
			continue
		var time := 0.0
		while not g.e.sides.is_empty() and time < 400.0:
			_step(g, 1.0, 0, false)
			time += 1.0
			if int(time) % 50 == 0:
				await process_frame
		if got.has(q):
			print("     %s is done though nobody did a thing" % st.sno_info(q).get("name", ""))
		g.e._leave("the check goes on")
		await _frames(1)
	print("     %d of %d" % [got.size(), seen.size()])
	ok(got.size() <= 6, "no more than those which only ask to hold out")
	var ms: int = info.sets.keys()[0]
	g.e.had = {}
	var gold: int = g.r.inventory.gold
	await _lay(g, ms)
	var marks: int = g.r.markers.size()
	ok(marks > 0 and g.e.mark().size() == 2, "one stands, its markers are among the runner's")
	g.hero.position += Vector3(500, 0, 0)
	g.e.look()
	await _frames(3)
	ok(g.e.active.is_empty() and g.e.sides.is_empty() and g.r.markers.is_empty() and g.folk.actors.is_empty(), "the hero is far: it is gone with all it had")
	ok(g.e.had.is_empty() and g.r.inventory.gold == gold, "nothing was given, and it may come again")
	await _over(g)
	ended += 1


func _mastery() -> void:
	print("-- the mastery, the chest, the reward")
	var g: Dictionary = await _begin()
	var got := []
	g.e.ended_one.connect(func(q, m): got.append([q, m]))
	# at a place of the world, by the event's own looking
	var place := {}
	for p in info.places:
		if not p.hub:
			place = p
			break
	g.r.world = int(place.world)
	for a in info.areas:
		if not g.e.sets_at(place, [a]).is_empty():
			g.play.areas = [a]
			break
	g.hero.position = (place.at as Transform3D).origin + Vector3(40, 0, 0)
	g.e.look()
	for i in 2000:
		if not g.e.sides.is_empty():
			break
		await process_frame
	ok(not g.e.sides.is_empty() and not g.e.active.is_empty(), "the hero comes near a place: an event stands there")
	var s = g.e.sides.values()[0]
	s.set_process(false)
	s._process(1.0)
	ok(not s.near and s.lasted == 0.0, "from 40 m it has not begun")
	g.hero.position = (place.at as Transform3D).origin
	s._process(1.0)
	ok(s.near, "he is there: it begins")
	var before: int = g.r.inventory.gold
	var t := 0.0
	while not g.e.sides.is_empty() and t < 900.0:
		_step(g, 0.5)
		t += 0.5
		if int(t) % 10 == 0:
			await process_frame
	ok(got.size() == 1 and g.r.inventory.gold > before, "it is done and gives gold (%d)" % (g.r.inventory.gold - before))
	ok(g.folk.actors.any(func(a): return int(a.actor) in info.chests.values()), "the chest stands")
	g.e.look()
	ok(g.e.sides.is_empty() and not g.e.is_on(place), "it does not begin again at once")
	# what spoils and what is asked for
	var E = s.get_script() if is_instance_valid(s) else g.e._new_side().get_script()
	var m = E.new()
	ok(not m.mastered(), "without a mastery phase there is none")
	m.mastery = {1: [{"nNeeded": 1, "dwFlags": 64, "tScriptMessageMap": {"eEventType": 66}}, 0], 2: [{"nNeeded": 2, "dwFlags": 0, "tScriptMessageMap": {"eEventType": 0}}, 1]}
	ok(not m.mastered(), "one of two is not enough")
	m.mastery[2][1] = 2
	ok(m.mastered(), "two are")
	m.mastery[1][1] = 1
	ok(not m.mastered(), "the time was over: spoiled")
	m.free()
	await _over(g)
	ended += 1


func _only(id: int) -> void:
	WorldStates.values = {}
	for g in WorldStates.groups:
		for t in g.tasks:
			if int(t[2]) == id and WorldStates.values.is_empty():
				WorldStates.values = {int(t[0]): int(t[1])}


func _take(g: Dictionary, id: int) -> bool:
	if WorldStates.groups.is_empty():
		WorldStates.read(st)
	_only(id)
	g.play._land = int(g.side.whispers.task(id).land)
	g.side.whispers.look()
	for i in 3000:
		await process_frame
		if g.side.whispers.sides.has(id):
			return true
	return false


func _whisper() -> void:
	print("-- a whisper that waits for a local event")
	var g: Dictionary = await _begin()
	var w = g.side.whispers
	if WorldStates.groups.is_empty():
		WorldStates.read(st)
	var able := 0
	var all := 0
	var one := 0
	var area := 0
	for q in w.info.tasks:
		var rec: String = st.record_json(q)
		if not rec.contains("\"eEventType\":85"):
			continue
		all += 1
		if not w.info.tasks[q].can:
			continue
		able += 1
		if one == 0 and WorldStates.groups.any(func(x): return x.tasks.any(func(y): return int(y[2]) == q)):
			one = q
			area = int(w.info.tasks[q].events[0])
	print("     %d of %d can be done; %d is tried, in the area %d" % [able, all, one, area])
	ok(able == all and all > 150, "those that wait for an event can be done")
	var keys: Array = info.places.map(func(p): return p.key)
	var waits: Array = w.info.tasks.values().filter(func(t): return not (t.events as Array).is_empty())
	var placed: Array = waits.filter(func(t): return String(t.place) in keys)
	print("     %d of %d begin at a place of an event" % [placed.size(), waits.size()])
	ok(placed.size() > 150 and waits.all(func(t): return (t.events as Array).any(func(a): return info.areas.has(int(a)))), "their areas have events")
	ok(await _take(g, one), "it is taken in its land")
	# a place no marker of an event names, and one that names an event: by the looking of the events themselves
	for t in [placed[0], waits.filter(func(t): return not (String(t.place) in keys))[0]]:
		var q: int = w.info.tasks.find_key(t)
		_only(q)
		if w.on().is_empty():
			print("     (%d is in no group of the whispers)" % q)
			continue
		Rules.for_now("events.share", 0.0)
		g.r.world = int(t["in"])
		g.play.areas = []
		g.hero.position = Vector3(t.at[0], t.at[1], t.at[2])
		g.e.look()
		for i in 2000:
			if not g.e.sides.is_empty():
				break
			await process_frame
		ok(not g.e.sides.is_empty() and int(t.events[0]) in g.e.active.areas, "where the whisper %d begins an event comes, of its area" % q)
		g.e._leave("the check goes on")
		Rules.for_now("events.share", 1.0)
	_only(one)
	for a in [-5, area]:
		await _lay(g, info.areas[area][0] if info.areas.has(area) else info.sets.keys()[0], [a])
		var t := 0.0
		while not g.e.sides.is_empty() and t < 900.0:
			_step(g, 0.5)
			t += 0.5
		await _frames(3)
		ok(g.e.sides.is_empty() and w.sides.has(one) == (a == -5), "an event done in the area %d: the whisper %s" % [a, "waits on" if a == -5 else "is silenced"])
		g.e._leave("the check goes on")
	ok(w.favors > 0, "it gave its favors (%d)" % w.favors)
	await _over(g)
	ended += 1


func _harvest() -> void:
	print("-- a whisper of the harvest")
	var g: Dictionary = await _begin()
	var w = g.side.whispers
	var all: Array = w.info.tasks.keys().filter(func(q): return String(st.sno_info(q).get("name", "")).begins_with("Bounty_Harvest_"))
	ok(all.size() == 60 and all.all(func(q): return w.info.tasks[q].can), "all %d can be done" % all.size())
	var ones := all.filter(func(q): return WorldStates.groups.any(func(x): return x.tasks.any(func(y): return int(y[2]) == q)))
	var id := int(ones[0])
	var t: Dictionary = w.info.tasks[id]
	g.r.world = int(t["in"])
	ok(await _take(g, id), "%s is taken" % st.sno_info(id).get("name", ""))
	var s = w.sides[id]
	var phase: int = s.current
	var n := 0
	while w.sides.has(id) and s.current == phase and n < 200:
		g.r._post(89, {"actor": 1, "rarity": 0, "family": -1, "groups": []})
		n += 1
	ok(n > 1 and n < 200 and s.current != phase, "%d foes give the motes" % n)
	w._ask_for_altars()
	ok(g.e.called.has(id), "its altar is asked for")
	g.hero.position = Vector3(t.at[0], t.at[1], t.at[2])
	g.e.info = info.merged({"places": []}, true)
	g.e.look()
	for i in 2000:
		if not g.e.sides.is_empty():
			break
		await process_frame
	ok(not g.e.sides.is_empty(), "the hero comes: the altar stands")
	for x in g.e.sides.values():
		x.set_process(false)
	var time := 0.0
	while not g.e.sides.is_empty() and time < 300.0:
		_step(g, 0.5)
		time += 0.5
		if int(time) % 10 == 0:
			await process_frame
	await _frames(3)
	ok(not w.sides.has(id) and w.favors > 0, "used, its foes fell: the whisper is silenced (%d favors, %d s)" % [w.favors, int(time)])
	await _over(g)
	ended += 1


func _saved() -> void:
	print("-- the save")
	var e = load("res://viewer/local_events.gd").new()
	e.info = info
	var p: Dictionary = info.places[0]
	ok(e.is_on(p), "a place has an event")
	e.had[p.key] = load("res://viewer/felled.gd").now() + 500.0
	var d: Dictionary = bytes_to_var(var_to_bytes(JSON.parse_string(JSON.stringify(e.to_save()))))
	var o = load("res://viewer/local_events.gd").new()
	o.info = info
	o.from_save(d)
	ok(o.had.size() == 1 and not o.is_on(p), "one that had its is kept")
	o.from_save({})
	ok(o.had.is_empty(), "a save from before has none")
	o.from_save({"had": null})
	ok(o.had.is_empty(), "nor a broken part")
	e.free()
	o.free()
	ended += 1
