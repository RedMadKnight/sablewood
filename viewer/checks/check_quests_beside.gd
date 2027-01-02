extends SceneTree
# Several side quests at once (side_play.gd, quests_beside.gd) on made-up records, with the real quest_runner.gd: each goes on by itself,
# the same foe counts for all that ask for him, the save has all of them, an older save loads.
#   godot --headless --path . --script res://viewer/checks/check_quests_beside.gd
# No game files are read.

const PARTS := 5
const FOE := 7
var passed := 0
var failed := 0
var ended := 0
var Runner
var SidePlay
var Ledger
var Rules
var SaveGame


class Store extends RefCounted:
	var records := {}
	func record_json(id: int) -> String:
		return JSON.stringify(records.get(id, null))
	func texts(_id: int) -> Dictionary:
		return {}
	func text(_id: int, _label: String) -> String:
		return ""
	func sno_info(id: int) -> Dictionary:
		return {"name": str(id)}
	func toc_entries(_g: int) -> Array:
		return []
	func callback_watched(_quest: int, _uid: int) -> bool:
		return false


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


var _uid := 1000

func flt(kind: String, more := {}) -> Dictionary:
	var d := {"__type": "ScriptEventParam" + kind}
	d.merge(more)
	return d

func mark(set_id: int, id: int) -> Dictionary:
	return flt("MarkerHandle", {"eParamType": 34, "tMarkerHandle": {"snoMarkerSet": {"sno": set_id}, "nID": id}})

func cb(type: int, filters := [], need := 1) -> Dictionary:
	_uid += 1
	return {"dwUID": _uid, "nNeeded": need, "eIndicatorType": 2, "arSnonameTokens": [],
		"tScriptMessageMap": {"eEventType": type, "snoCondition": null, "arEventFilters": filters.map(func(f): return {"pMessageFilter": [f]})}}

func slay(actor: int, need: int, type := 0) -> Dictionary:
	return cb(type, [flt("Actor", {"snoActor": {"sno": actor}})], need)

func way(callbacks: Array, to := -1) -> Dictionary:
	return {"arCallbacks": callbacks, "ptLink": [{"dwDestinationPhaseUID": to}] if to >= 0 else []}

func phase(uid: int, flags: int, sets: Array) -> Dictionary:
	return {"dwUID": uid, "dwFlags": flags, "arCallbackSets": sets}


func _initialize() -> void:
	create_timer(100.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	_run()


func _run() -> void:
	await process_frame
	load("res://viewer/voice_lines.gd").finding = true
	Runner = load("res://viewer/quest_runner.gd")
	SidePlay = load("res://viewer/side_play.gd")
	Ledger = load("res://viewer/quest_ledger.gd")
	Rules = load("res://viewer/rules.gd")
	SaveGame = load("res://viewer/save_game.gd")
	for part in [_two_count_him, _each_its_own, _saved, _old_save, _when_not]:
		await part.call()
	ok(ended == PARTS, "all parts ran to their end (%d of %d)" % [ended, PARTS])
	print("quests beside: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


# 100 in play; 201 and 202 want the same foe (2 and 3 of him); 203 wants a place used, then a talk; 204 is done by 201.
func _store():
	_uid = 1000
	var s := Store.new()
	s.records[100] = {"arQuestPhases": [phase(0, 2, [way([slay(FOE, 5)], 1)]), phase(1, 0, [way([cb(999)], 0)])]}
	s.records[201] = {"arQuestPhases": [phase(0, 2, [way([slay(FOE, 2)], 5)]), phase(5, 0, [way([cb(36, [flt("String", {"szValue": "ON"})])], 8)]), phase(8, 12, [])]}
	s.records[202] = {"arQuestPhases": [phase(0, 2, [way([slay(FOE, 3, 89)], 5)]), phase(5, 0, [way([cb(999)], 0)])]}
	s.records[203] = {"arQuestPhases": [phase(0, 2, [way([cb(32, [mark(40, 1)])], 5)]), phase(5, 0, [way([cb(11, [mark(40, 2), flt("Conversation", {"snoConversation": {"sno": 77}})])], 0)])]}
	return s


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _start(store, book: Dictionary) -> Dictionary:
	var hero := Hero.new()
	root.add_child(hero)
	var folk := Folk.new()
	folk.set_meta("townsfolk", true)
	hero.add_child(folk)
	hero.ambient = folk
	var play := Play.new()
	root.add_child(play)
	var side = SidePlay.new()
	play.side_play = side
	side.play = play
	play.add_child(side)
	side.set_process(false)
	var r = Runner.new()
	r.quest_id = 100
	r.book = book
	r._reputations_asked = true
	r.offers = side
	play.add_child(r)
	play.runner = r
	r.setup(store, hero, store.records[100], {}, {"40:1": {"position": Vector3(9, 0, 0), "sno": 31, "name": "altar"}, "40:2": {"position": Vector3(20, 0, 0), "sno": 32, "name": "priest"}})
	r.set_process(false)
	r._set_up = true
	await _frames(30)      # (side_play.gd has read its own list, empty here)
	var Offers = load("res://viewer/quest_offers.gd")
	for q in [201, 202, 203]:
		Offers.all[q] = {"name": "q%d" % q, "if": -1, "roots": [], "after": [], "begin": 0, "area": -1, "prio": -1, "seasons": [], "offered": false, "ways": []}
	side.beside.attach(r)
	await _settle(side.beside)
	return {"play": play, "side": side, "r": r, "beside": side.beside, "hero": hero, "folk": folk}


func _settle(b) -> void:
	b.look()
	for i in 2000:
		await process_frame
		if b._reading.is_empty() and not b.sides.values().any(func(s): return s.links == null):
			break
	await _frames(3)


func _over(g: Dictionary) -> void:
	g.play.queue_free()
	g.hero.queue_free()
	await _frames(3)
	ended += 1


func _book(quests: Array) -> Dictionary:
	var b: Dictionary = Ledger.blank()
	for q in quests:
		Ledger.assign(b, q, 0)
	b.tracked = 100
	return b


func _falls(g: Dictionary, who := FOE) -> void:      # by the runner's own call for one slain
	var n := Node3D.new()
	g.hero.add_child(n)
	g.r._kill_posted({"actor": who, "node": n, "dead": true, "actor_groups": []})


func _sum(d: Dictionary) -> int:
	return d.values().reduce(func(a, b): return int(a) + int(b), 0)


func _counted(book: Dictionary, q: int) -> int:
	return _sum(Ledger.counts_of(Ledger.state_of(book, q)))


func _two_count_him() -> void:
	print("-- two quests and the one in play count the same foe")
	var book := _book([100, 201, 202])
	var g: Dictionary = await _start(_store(), book)
	ok(g.beside.sides.has(201) and g.beside.sides.has(202) and not g.beside.sides.has(100), "both go on beside the one in play: %s" % [g.beside.sides.keys()])
	_falls(g, FOE + 1)
	ok(_counted(book, 201) == 0 and _counted(book, 202) == 0, "another foe is nothing to them")
	_falls(g)
	ok(_counted(book, 201) == 1 and _counted(book, 202) == 1, "one fell: each has counted him once (%d, %d)" % [_counted(book, 201), _counted(book, 202)])
	ok(_sum(g.r.counts) == 1, "... and the one in play too (%d)" % _sum(g.r.counts))
	_falls(g)
	ok(int(Ledger.state_of(book, 201).phase) == 5 and int(Ledger.state_of(book, 202).phase) == 0, "the second: one goes on, the other wants a third")
	_falls(g)
	ok(int(Ledger.state_of(book, 202).phase) == 5 and int(g.r.current) == 0, "the third: the other goes on, the one in play wants five")
	ok(int(book.tracked) == 100, "what is tracked stays tracked")
	await _over(g)


func _each_its_own() -> void:
	print("-- each its own way: one is done, one is used and talked to")
	var book := _book([100, 201, 203])
	Ledger.set_phase(book, 201, 5, {}, [], {})
	book.tracked = 100
	var g: Dictionary = await _start(_store(), book)
	var altar := {"actor": 31, "node": Node3D.new()}
	g.hero.add_child(altar.node)
	altar.node.position = Vector3(50, 0, 0)
	g.hero.interacted.emit(altar)
	ok(int(Ledger.state_of(book, 203).phase) == 0, "another thing used is nothing to it")
	altar.node.position = Vector3(9, 0, 0)
	g.hero.interacted.emit(altar)
	ok(int(Ledger.state_of(book, 203).phase) == 5, "its own used: it goes on")
	var priest := {"actor": 32, "node": Node3D.new()}
	g.hero.add_child(priest.node)
	priest.node.position = Vector3(20, 0, 0)
	ok(g.side.talks_at(g.r, priest).any(func(t): return int(t.conv) == 77), "its talk is offered by the one it names")
	ok(not g.side.talks_at(g.r, altar).any(func(t): return int(t.conv) == 77), "... and by nobody else")
	g.r._post(36, {"string": "ON"})
	await _frames(3)
	ok(Ledger.is_completed(book, 201) and not g.beside.sides.has(201), "the other is done and in the book as done")
	ok(int(g.play.counted) > 0, "the play is told that something changed")
	await _over(g)


func _saved() -> void:
	print("-- the save, with several under way")
	var book := _book([100, 201, 202, 203])
	var g: Dictionary = await _start(_store(), book)
	_falls(g)
	var text := JSON.stringify(g.r.to_save())
	await _over(g)
	ended -= 1
	var back: Dictionary = Ledger.upgrade(JSON.parse_string(text).get("book", JSON.parse_string(text)))
	ok((back.active as Array).size() == 4 and int(back.tracked) == 100, "all four are in it, the tracked one too")
	g = await _start(_store(), back)
	ok(g.beside.sides.size() == 3, "loaded, the three go on")
	ok(_counted(back, 201) == 1 and _counted(back, 202) == 1 and _counted(back, 203) == 0, "... each with what it had")
	_falls(g)
	ok(int(Ledger.state_of(back, 201).phase) == 5 and _counted(back, 202) == 2, "... and counts on from there")
	await _over(g)


func _old_save() -> void:
	print("-- an older save: its side quests waited, and the whispers have no part in it")
	var book := _book([100, 201])
	var old = JSON.parse_string(JSON.stringify(book))
	var back: Dictionary = Ledger.upgrade(old)
	var g: Dictionary = await _start(_store(), back)
	ok(g.beside.sides.has(201), "the waiting one goes on")
	ok(int(g.side.whispers.favors) == 0 and g.side.whispers.own.active.is_empty(), "no favors, no whispers under way")
	g.side.whispers.from_save({})
	ok(int(g.side.whispers.favors) == 0 and g.side.whispers.own.has("active"), "an empty part is read as nothing")
	await _over(g)


func _when_not() -> void:
	print("-- when it does not go on")
	Rules.for_now("quests.side_together", false)
	var book := _book([100, 201])
	var g: Dictionary = await _start(_store(), book)
	_falls(g)
	ok(g.beside.sides.is_empty() and _counted(book, 201) == 0, "the rule off: it waits")
	Rules.for_now("quests.side_together", true)
	await _settle(g.beside)
	ok(g.beside.sides.has(201), "on again: it goes on")
	for i in range(book.active.size() - 1, -1, -1):
		if int(book.active[i].quest) == 201:
			book.active.remove_at(i)
	g.beside.look()
	_falls(g)
	ok(g.beside.sides.is_empty() and Ledger.state_of(book, 201).is_empty(), "given up: it is gone and nothing writes it back")
	await _over(g)
