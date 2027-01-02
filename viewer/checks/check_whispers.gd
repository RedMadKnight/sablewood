extends SceneTree
# The whispers (whispers.gd) on the game's own records: which can be done here, one of each kind done by the runner's own events, the
# favors, the tree with its caches, the save.
#   godot --headless --path . --script res://viewer/checks/check_whispers.gd -- <game folder> <definitions.json>

const PARTS := 5
var passed := 0
var failed := 0
var ended := 0
var st
var Runner
var SidePlay
var Ledger
var Rules
var SaveGame
var Whispers
var WorldStates
var info := {}
var own_read := 0


class Folk extends Node:
	var actors: Array = []
	var doors := {}
	func open_door_at(_at: Vector3) -> bool:
		return false
	func life_of(a: Dictionary) -> float:
		return a.get("life_max", 0.0)


class Hero extends Node3D:
	signal arrived
	signal interacted(a: Dictionary)
	var controlled := true
	var ambient = null
	var combat = null
	var talk_spots: Array = []
	var level := 1


# prologue.gd as side_play.gd sees it
class Play extends Node:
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
	var counted := 0
	func _progress(_p): return {}
	func _on_counted(_uid: int) -> void: counted += 1
	func _read_plan(id, _world := -1): return {"quest": id}
	func play_instead(_p): pass


func ok(yes: bool, what: String) -> void:
	passed += 1 if yes else 0
	failed += 0 if yes else 1
	print("%s %s" % ["ok  " if yes else "FAIL", what])


class Fight extends Node:      # who is a foe
	var stats = null
	func monster(actor: int) -> Dictionary: return {"rarity": 0} if actor == 1 else {}


class Bag extends RefCounted:
	const CURRENCY_GOLD := "gold"
	var class_sno := -1
	var gold := 0
	var bag := []
	func add_currency(_what, n: int) -> void: gold += n
	func add(it: Dictionary) -> int:
		bag.append(it)
		return 0
	func cells(_tab: String) -> Array: return bag


func _initialize() -> void:
	create_timer(800.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	_run()


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	st = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not st.open(args[0]) or not st.load_definitions(args[1]):
		print("usage: -- <game folder> <definitions.json>")
		quit(2)
		return
	root.get_node("Game").storage = st
	load("res://viewer/voice_lines.gd").finding = true
	Runner = load("res://viewer/quest_runner.gd")
	SidePlay = load("res://viewer/side_play.gd")
	Ledger = load("res://viewer/quest_ledger.gd")
	Rules = load("res://viewer/rules.gd")
	SaveGame = load("res://viewer/save_game.gd")
	Whispers = load("res://viewer/whispers.gd")
	WorldStates = load("res://viewer/world_states.gd")
	for r in [["world.whispers", true], ["world.whispers_each", 3], ["world.states_set", ""], ["whispers.play", true], ["whispers.needed", 10], ["whispers.cellar_quiet", 1.0]]:
		Rules.for_now(r[0], r[1])
	load("res://viewer/quest_offers.gd").all = {1: {"name": "none", "if": -1, "roots": [], "after": [], "begin": 0, "area": -1, "prio": -1, "seasons": [], "offered": false, "ways": []}}
	for part in [_records, _done_each, _unlocked, _tree, _saved]:
		await part.call()
	ok(ended == PARTS, "all parts ran to their end (%d of %d)" % [ended, PARTS])
	print("whispers: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _type_of(cb: Dictionary) -> int:
	return int(cb.tScriptMessageMap.eEventType)


func _record(id: int) -> Dictionary:
	return JSON.parse_string(st.record_json(id))


# [the callback, its filters] of the phase a whisper's task is in.
func _asks(id: int) -> Array:
	var out := []
	for p in _record(id).arQuestPhases:
		for cs in p.get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				var fs := []
				for f in cb.tScriptMessageMap.get("arEventFilters", []):
					fs.append_array(f.get("pMessageFilter", []))
				out.append([cb, fs])
	return out


func _records() -> void:
	print("-- the records")
	var t := Time.get_ticks_msec()
	WorldStates.read(st)
	info = Whispers.read(st)
	var can: Array = info.tasks.keys().filter(func(q): return info.tasks[q].can)
	print("     %d whispers, %d can be done here (%d ms)" % [info.tasks.size(), can.size(), Time.get_ticks_msec() - t])
	var why := {}
	for q in info.tasks:
		if not info.tasks[q].can:
			var k := {}
			for a in _asks(q):
				if not (_type_of(a[0]) in [74, 0, 89, 32, 42, 50]):
					k[_type_of(a[0])] = true
			var l := k.keys()
			l.sort()
			why[str(l)] = int(why.get(str(l), 0)) + 1
	print("     not done here, by the events they name: %s" % [why])
	ok(info.tasks.size() > 1200 and can.size() > 300, "the whispers are read, and many can be done")
	ok(Whispers.gbid("Bounty_Type_Assassinate") == "0x41136b00", "the kinds' names are hashed as the records have them")
	var points := {}
	for q in can:
		points[info.tasks[q].points] = int(points.get(info.tasks[q].points, 0)) + 1
	print("     favors: %s; most %d; tree: %d talks, caches %s" % [points, info.most, info.asks.size(), info.caches])
	ok(points.keys().all(func(p): return p in [1, 3, 5]) and int(info.most) == 14, "each is worth 1, 3 or 5 favors, 14 are kept at most")
	ok(can.all(func(q): return int(info.tasks[q].land) > 0), "each has its land")
	ok(not info.asks.is_empty() and info.asks.all(func(a): return int(a.talk) == 597613), "the favors are given by one talk, at %d places" % info.asks.size())
	ok(info.caches.size() == Whispers.CACHES.size(), "all the caches it may give are in the files (%d)" % info.caches.size())
	ended += 1


func _start() -> Dictionary:
	var hero := Hero.new()
	root.add_child(hero)
	var folk := Folk.new()
	folk.set_meta("townsfolk", true)
	hero.add_child(folk)
	hero.ambient = folk
	var play := Play.new()
	root.add_child(play)
	play.states = WorldStates.new()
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
	for i in 2000:      # (it reads its own list first, from the disk from the second time on)
		if not side.whispers.info.is_empty():
			break
		await process_frame
	own_read = side.whispers.info.get("tasks", {}).size()
	side.whispers.info = info
	side.beside.attach(r)
	side.whispers.attach(r)
	side.whispers.set_process(false)
	side.beside.set_process(false)
	await _frames(3)
	return {"play": play, "side": side, "r": r, "w": side.whispers, "hero": hero, "folk": folk}


func _over(g: Dictionary) -> void:
	g.play.queue_free()
	g.hero.queue_free()
	await _frames(3)


# The states turned so that only this whisper is on.
func _only(id: int) -> void:
	WorldStates.values = {}
	for g in WorldStates.groups:
		for t in g.tasks:
			if int(t[2]) == id and WorldStates.values.is_empty():
				WorldStates.values = {int(t[0]): int(t[1])}


func _take(g: Dictionary, id: int) -> void:
	_only(id)
	g.play._land = int(info.tasks[id].land)
	g.w.look()
	for i in 3000:
		await process_frame
		if g.w._reading.is_empty() and not g.w.sides.values().any(func(s): return s.links == null):
			break


# What one callback asks for, done once by the runner's own events.
func _do(g: Dictionary, cb: Dictionary, fs: Array) -> void:
	var fell := {"actor": 1, "family": -1, "archetype": 0, "rarity": 0, "groups": [], "marker": ""}
	for f in fs:
		if f.has("snoActor") and f.snoActor is Dictionary: fell.actor = int(f.snoActor.sno)
		if f.has("snoMonsterFamily") and f.snoMonsterFamily is Dictionary: fell.family = int(f.snoMonsterFamily.sno)
		if f.has("gbidActorGroup"): fell.groups = [f.gbidActorGroup]
		if f.has("eMonsterRarity"): fell.rarity = int(f.eMonsterRarity)
		if f.has("tMarkerHandle") and f.tMarkerHandle.snoMarkerSet is Dictionary: fell.marker = "%d:%d" % [int(f.tMarkerHandle.snoMarkerSet.sno), int(f.tMarkerHandle.nID)]
	if _type_of(cb) != 32:
		g.r._post(_type_of(cb), fell)
		return
	# used: the thing stands at its marker and the hero uses it, as hero.gd tells it
	var n := Node3D.new()
	g.hero.add_child(n)
	n.position = Vector3(100 + int(cb.dwUID) * 10, 0, 0)
	if fell.marker != "":
		g.r.markers[fell.marker] = {"position": n.position, "sno": 5, "name": "altar"}
	g.hero.interacted.emit({"actor": 5, "node": n, "groups": fell.groups})


func _done_each() -> void:
	print("-- one of each kind, taken and done")
	var kinds := {}
	for q in info.tasks:
		var t: Dictionary = info.tasks[q]
		if not t.can or not WorldStates.groups.any(func(g): return g.tasks.any(func(x): return int(x[2]) == q)):
			continue
		if not (t.events as Array).is_empty() or not (t.altar as Dictionary).is_empty():      # (check_local_events.gd)
			continue
		var types := {}
		for a in _asks(q):
			types[_type_of(a[0])] = true
		var kind := "cellar" if types.has(87) and t.cellar else "dungeon" if types.has(87) else "count" if types.has(42) else "use" if types.has(32) else "slay" if types.has(89) else ""
		if kind != "" and not kinds.has(kind):
			kinds[kind] = q
	print("     %s" % [kinds])
	ok(kinds.size() == 5, "there is one of slaying, counting, using, a cellar and a dungeon")
	for kind in kinds:
		var id: int = kinds[kind]
		var t: Dictionary = info.tasks[id]
		var g: Dictionary = await _start()
		if kind == "slay":
			ok(own_read == info.tasks.size(), "the module reads the same list by itself (%d)" % own_read)
		_only(id)
		g.play._land = -5
		g.w.look()
		await _frames(5)
		ok(g.w.sides.is_empty() and g.w._reading.is_empty(), "%s (%d): outside its land it is not taken" % [kind, id])
		if int(t.world) > 0:
			g.r.world = int(t.world)
		await _take(g, id)
		ok(g.w.sides.has(id) and not Ledger.state_of(g.w.own, id).is_empty() and Ledger.state_of(g.r.book, id).is_empty(), "... in it, it is, in a book of its own")
		var steps := 0
		if int(t.world) > 0:
			g.r._post(89, {"actor": 1, "rarity": 0, "family": -1, "groups": []})
			g.w._cellar(0.5)
			ok(g.w.sides.has(id), "... one fell, it is not over at once")
			if t.cellar:
				var foe := Node3D.new()
				g.hero.add_child(foe)
				var a := {"actor": 1, "node": foe, "life_max": 10.0}
				g.folk.actors = [a, {"actor": 6, "node": foe, "life_max": 10.0}]      # a foe, and one of the people
				g.hero.combat = Fight.new()
				g.hero.add_child(g.hero.combat)
				g.w._cellar(5.0)
				ok(g.w.sides.has(id), "... nor while another lives")
				a["dead"] = true
				g.w._cellar(0.7)
				ok(g.w.sides.has(id), "... nor the moment he falls")
				g.w._cellar(0.7)
			else:
				g.w._cellar(5.0)
				ok(g.w.sides.has(id), "... nor by an empty room")
				g.r._post(89, {"actor": 2, "rarity": 4, "family": -1, "groups": []})
			await _frames(3)
		else:
			while g.w.sides.has(id) and steps < 400:
				var did := false
				for a in _asks(id):
					if g.w.sides.has(id) and _type_of(a[0]) in [0, 89, 32] and g.w.sides[id]._callbacks().any(func(c): return int(c.dwUID) == int(a[0].dwUID)):
						_do(g, a[0], a[1])
						did = true
				steps += 1
				if not did:
					break
		await _frames(3)
		ok(g.w.sides.is_empty() and int(g.w.favors) == int(t.points), "... done after %d rounds: %d favors of %d" % [steps, g.w.favors, t.points])
		ok(WorldStates.tasks_on().is_empty() and g.w.own.active.is_empty(), "... and it is off")
		ok(g.r.inventory.gold > 0, "... with gold for it (%d)" % g.r.inventory.gold)
		await _over(g)
	ended += 1


# The quest that opens the whispers asks for ten favors before it ends.
func _unlocked() -> void:
	print("-- opened, dealt, done, dealt anew")
	var unlock := -1
	for e in st.toc_entries(31):
		if String(e.name) == "Bounty_Unlock_Quest":
			unlock = int(e.id)
	print("     waiting for favors: %s" % [WorldStates.waiting])
	ok((WorldStates.waiting.get(unlock, []) as Array).size() > 0, "the phases in which it waits for the favors are read")
	var states = WorldStates.new()
	WorldStates.values = {}
	ok(not states.turn({"progress": {unlock: [2, 17]}, "world": 1}) and WorldStates.values.is_empty(), "before them no whisper is on")
	var facts := {"progress": {unlock: [2, int(WorldStates.waiting[unlock][0])]}, "world": 1}
	states.turn(facts)
	var on: Array = WorldStates.tasks_on()
	ok(not on.is_empty(), "in them some are (%d)" % on.size())
	ok(int(facts.progress[unlock][0]) == 2, "... and the facts for the rest of the game are as they were")
	if not on.is_empty():
		states.finish(int(on[0]))
		ok(not (on[0] in WorldStates.tasks_on()), "one done is off")
		states.turn(facts)
		ok(not (on[0] in WorldStates.tasks_on()), "... and stays off when they are looked at again")
		var again = WorldStates.new()
		again.from_save(JSON.parse_string(JSON.stringify(states.to_save())))
		again.turn(facts)
		ok(not (on[0] in WorldStates.tasks_on()), "... and after a save")
		var back := false
		for i in 300:
			again.tick(float(Rules.num("world.whispers_seconds", 3600.0)))
			again.turn(facts)
			back = back or on[0] in WorldStates.tasks_on()
		ok(back, "its turn comes again later")
	ended += 1


func _tree() -> void:
	print("-- the tree")
	var g: Dictionary = await _start()
	WorldStates.values = {}
	var w = g.w
	var ask: Dictionary = info.asks.filter(func(a): return int(a.actor) > 0 or String(a.marker) != "")[0]
	var node := Node3D.new()
	g.hero.add_child(node)
	node.position = Vector3(3, 0, 3)
	g.r.markers[String(ask.marker)] = {"position": node.position, "sno": int(ask.actor), "name": "tree"}
	var tree := {"actor": int(ask.actor), "node": node}
	w.favors = 9
	ok(w.talks_with(g.r, tree).is_empty(), "nine favors: no such talk")
	w.favors = 10
	ok(w.talks_with(g.r, tree).any(func(t): return int(t.conv) == int(ask.talk)), "ten: it is offered")
	var three: Array = w.caches_offered()
	ok(three.size() == 3 and three == w.caches_offered(), "three caches, the same when asked again: %s" % [three.map(func(c): return c[0])])
	var Items = load("res://viewer/items.gd")
	var items = Items.new(st)
	while not items.index_step():
		pass
	var cls := int(st.toc_entries(items.GROUP_CLASSES)[0].id)
	items.drop_class = cls
	for name in Whispers.CACHES:
		var want: Dictionary = (Whispers.CACHES[name] as Dictionary).duplicate()
		want["rarity"] = 2
		var got := []
		for i in 12:
			got.append(items.drop(30, want, cls, 500 + i))
		var right := got.filter(func(t): return not t.is_empty() and (not want.has("slot") or want.slot in t.slots) and (not want.has("two_handed") or bool(t.two_handed) == want.two_handed))
		ok(right.size() == 12, "%s: twelve things, all of the kind (%d)" % [name, right.size()])
	g.r.items = items
	g.r.inventory.class_sno = cls
	var heard := []
	g.r.posted.connect(func(type: int, p: Dictionary): if type in [36, 41]: heard.append([type, p]))
	var given := [0]
	w.rewarded.connect(func(_c, things): given[0] = things.size())
	g.r.talking = false
	g.r._post(10, {"conversation": int(ask.talk)})
	w._process(1.0)
	for i in 3000:
		await process_frame
		if given[0] > 0:
			break
	ok(int(w.favors) == 0 and int(w.given) == 1, "after the talk they are given")
	ok(given[0] >= 4 and g.r.inventory.bag.size() >= 4 and g.r.inventory.gold > 0, "the cache's %d things and %d gold are his" % [given[0], g.r.inventory.gold])
	ok(heard.any(func(h): return h[0] == 36 and h[1].string == "BountyMetaQuestCompleted"), "the quest that leads here hears of it")
	w._process(1.0)
	ok(int(w.given) == 1 and w.talks_with(g.r, tree).is_empty(), "once only")
	await _over(g)
	ended += 1


func _saved() -> void:
	print("-- the save")
	var id := -1
	for q in info.tasks:
		if id < 0 and info.tasks[q].can and int(info.tasks[q].world) <= 0 and WorldStates.groups.any(func(x): return x.tasks.any(func(t): return int(t[2]) == q)) \
				and _asks(q).any(func(a): return _type_of(a[0]) == 89 and int(a[0].nNeeded) > 5):
			id = q
	SaveGame.dir = "user://saves_check_whispers"
	_clear()
	var slot: String = SaveGame.create({"actor": 1})
	SaveGame.load(slot)
	var g: Dictionary = await _start()
	await _take(g, id)
	for a in _asks(id):
		if _type_of(a[0]) == 89:
			_do(g, a[0], a[1])
			_do(g, a[0], a[1])
	g.w.favors = 6
	var had: Dictionary = Ledger.counts_of(Ledger.state_of(g.w.own, id))
	ok(had.values().has(2), "two slain for %d: %s" % [id, had])
	ok(SaveGame.save("", "check"), "the hero's file is written")
	await _over(g)
	SaveGame.close()
	SaveGame.load(slot)
	g = await _start()
	ok(int(g.w.favors) == 6, "loaded: six favors")
	await _take(g, id)
	ok(Ledger.counts_of(Ledger.state_of(g.w.own, id)) == had and g.w.sides.has(id), "... and the one under way, with its two")
	WorldStates.values = {}
	g.w.look()
	ok(g.w.sides.is_empty() and g.w.own.active.is_empty() and int(g.w.favors) == 6, "others dealt: it is over, the favors stay")
	await _over(g)
	SaveGame.close()
	_clear()
	ended += 1


func _clear() -> void:
	var d := DirAccess.open(SaveGame.dir)
	if d != null:
		for f in d.get_files():
			d.remove(f)
		DirAccess.remove_absolute(SaveGame.dir)
