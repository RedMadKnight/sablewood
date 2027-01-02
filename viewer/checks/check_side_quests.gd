extends SceneTree
## Check of side_quests.gd on made-up records: a small quest runs beside the main one and the main one hears 41.
##   godot --headless --path . --script res://viewer/checks/check_side_quests.gd
## No game files are read. The runner's three hooks (signal posted, its emission, snoQuest in _matches) are put
## in here while quest_runner.gd does not have them.
var passed := 0
var failed := 0
var Runner
var Sides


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
	func toc_entries(group: int) -> Array:
		return [{"id": 500}] if group == 96 else []
	func callback_watched(_quest: int, _uid: int) -> bool:
		return false


class Folk extends Node:
	var actors: Array = []
	var doors := {}
	func open_door_at(_at: Vector3) -> bool:
		return false
	func life_of(a: Dictionary) -> float:
		return a.life_max
	func goes(a: Dictionary) -> void:
		a.dead = true


class Hero extends Node3D:
	signal arrived
	signal interacted(a: Dictionary)
	var controlled := true
	var ambient = null
	var combat = null
	var talk_spots: Array = []
	var level := 1


func ok(cond: bool, what: String) -> void:
	if cond:
		passed += 1
		print("  ok    ", what)
	else:
		failed += 1
		print("  FAIL  ", what)


# ---- made-up records ----
var _uid := 1000

func flt(kind: String, more := {}) -> Dictionary:
	var d := {"__type": "ScriptEventParam" + kind}
	d.merge(more)
	return d

func cb(type: int, filters := [], shown := false, need := 1) -> Dictionary:
	_uid += 1
	return {"dwUID": _uid, "nNeeded": need, "eIndicatorType": 2 if shown else 3, "arSnonameTokens": [],
		"tScriptMessageMap": {"eEventType": type, "arEventFilters": filters.map(func(f): return {"pMessageFilter": [f]})}}

func way(callbacks: Array, to := -1) -> Dictionary:
	return {"arCallbacks": callbacks, "ptLink": [{"dwDestinationPhaseUID": to}] if to >= 0 else []}

func phase(uid: int, flags: int, sets: Array) -> Dictionary:
	return {"dwUID": uid, "dwFlags": flags, "eType": 0, "arCallbackSets": sets}

func quest(phases: Array) -> Dictionary:
	return {"arQuestPhases": phases, "eRepeatType": 0}

func done_of(id: int) -> Dictionary:
	return cb(41, [flt("Quest", {"snoQuest": {"sno": id, "name": ""}})])

func says(text: String) -> Dictionary:
	return cb(36, [flt("String", {"szString": text}), flt("AllowAny")])

func group(type: int, shown := false, need := 1) -> Dictionary:
	return cb(type, [flt("ActorGroup", {"gbidActorGroup": "0xa"})], shown, need)


func _initialize() -> void:
	create_timer(60.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	_run()


class Rolls:
	func roll(sno: int, _level: int, _seed: int) -> Dictionary:
		return {"sno": sno, "name": "ichor"}


class Bag:
	const TABS := ["all"]
	var bag := []
	func cells(_tab: String) -> Array:
		return bag
	func add(it: Dictionary) -> int:
		bag.append(it)
		return 0


# The main runner of a made-up quest with its small ones beside it.
func _play(store, id: int, markers := {}, book := {}) -> Array:
	var hero := Hero.new()
	root.add_child(hero)
	var folk := Folk.new()
	folk.set_meta("townsfolk", true)   # nobody to stand
	hero.add_child(folk)
	hero.ambient = folk
	var r = Runner.new()
	r.quest_id = id
	r.book = book
	root.add_child(r)
	r.setup(store, hero, store.records[id], {}, markers)
	var s = Sides.new()
	r.add_child(s)
	s.attach(r)
	await _frames(5)
	var tries := 0   # the records are read by the worker
	while tries < 2000 and (not s._reading.is_empty() or s.sides.values().any(func(q): return q.links == null)):
		tries += 1
		await process_frame
	await _frames(3)
	return [r, s, hero, folk]


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _hooked():
	var base = load("res://viewer/quest_runner.gd")
	var has := false
	for sg in base.get_script_signal_list():
		has = has or String(sg.name) == "posted"
	if has:
		print("the runner has its hooks")
		return base
	print("the runner has no hooks yet: put in here")
	var g := GDScript.new()
	g.source_code = """extends "res://viewer/quest_runner.gd"
signal posted(type: int, params: Dictionary)
func _post(type: int, params: Dictionary) -> void:
	if current >= 0:
		posted.emit(type, params)
	super(type, params)
func _matches(mm: Dictionary, params: Dictionary) -> bool:
	for f in mm.get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			if pf is Dictionary and pf.has("snoQuest") and _sno(pf.snoQuest) != int(params.get("quest", -2)):
				return false
	return super(mm, params)
"""
	return g if g.reload() == OK else null


func _run() -> void:
	await process_frame
	# loaded here: these name the autoload Game, which stands only now
	load("res://viewer/voice_lines.gd").finding = true   # no read of the voice's language
	Runner = _hooked()
	Sides = load("res://viewer/side_quests.gd")
	if Runner == null or Sides == null:
		print("check_side_quests: a script did not load")
		quit(2)
		return
	var store := Store.new()
	store.records[500] = {"arSteps": [{"snoQuest": {"sno": 300}}], "arRequiredCompletedQuestChains": [], "eQuestChainType": 1}
	# 200: a message, a group to fall, a countdown, the end
	store.records[200] = quest([phase(9, 4, [way([cb(74)])]), phase(0, 2, [way([says("GO")], 5)]),
		phase(5, 0, [way([group(0)]), way([group(45, true)], 7), way([says("AGAIN")], 0)]),
		phase(7, 16, [way([cb(66, [flt("GameTime", {"flTime": 10})])]), way([cb(66, [flt("GameTime", {"flTime": 0})])], 9)])])
	store.records[100] = quest([phase(0, 2, [way([done_of(200)], 10), way([done_of(300)], 11)]), phase(10, 4, [way([says("never")])]), phase(11, 0, [way([says("never")])])])

	print("a small quest from its start to event 41")
	var p: Array = await _play(store, 100)
	var r = p[0]
	var s = p[1]
	ok(s.sides.has(200) and s.sides.size() == 1, "the small quest runs; the chain's quest does not")
	if not s.sides.has(200):
		_end()
		return
	var q = s.sides[200]
	ok(q.current == 0, "it starts in the phase its record marks")
	ok(int(r.book.tracked) == 100, "the book tracks the main quest")
	var foe := {"actor": 7, "node": Node3D.new(), "player": self, "dead": false, "actor_groups": ["0xa"]}
	root.add_child(foe.node)
	p[3].actors.append(foe)
	q._process(1.0)
	ok(q.current == 0, "no message before its time")
	q._process(100.0)
	ok(q.current == 5, "the start's message is stood in for")
	q._process(100.0)
	q._process(100.0)
	ok(q.current == 5, "a living group holds it, and the message that leads back is not sent")
	r._post(0, {"actor": 7, "groups": ["0xa"]})
	var hit := 0
	for k in q.counts:
		hit += int(q.counts[k])
	ok(hit == 1, "a kill told to the main quest is counted")
	foe.dead = true
	r._post(45, {"groups": ["0xa"]})   # quest_runner.gd _kill_posted tells it at the last one's death
	q._process(1.0)
	ok(q.current == 7, "the group has fallen")
	q._process(q.countdown() - 5.0)
	ok(q.current == 7 and q.counts.size() == 1, "ten seconds left are counted, the phase goes on")
	ok(r.current == 0, "the main quest still waits")
	q._process(6.0)
	await _frames(3)
	ok(r.current == 10, "the countdown over, the small quest ends and the main one goes on (41)")
	ok(s.sides.is_empty() and 200 in r.book.done and not (100 in r.book.done), "the book has the small quest as completed")
	ok(not r.book.active.any(func(a): return int(a.quest) == 200), "and no longer as taken")

	print("what the fallen one had on him")
	var what := [flt("Item", {"snoItem": {"sno": 55}})]
	store.records[202] = quest([phase(0, 2, [way([cb(0, [flt("Actor", {"snoActor": {"sno": 7}})])], 1)]), phase(1, 4, [way([cb(18, what)])])])
	store.records[102] = quest([phase(0, 2, [way([done_of(202)], 1)]), phase(1, 4, [way([says("never")])])])
	p = await _play(store, 102)
	p[0].items = Rolls.new()
	p[0].inventory = Bag.new()
	p[0]._post(0, {"actor": 7, "groups": []})
	await _frames(4)
	ok(p[0].inventory.bag.size() == 1 and p[0].current == 1 and 202 in p[0].book.done, "a small quest's foe falls, the item it waits for is in the bag, and it ends")

	# the key of the ambush: the phase that waits for the small quest waits for the item too
	store.records[104] = quest([phase(0, 2, [way([done_of(202), cb(18, what)], 1)]), phase(1, 4, [way([says("never")])])])
	p = await _play(store, 104)
	p[0].items = Rolls.new()
	p[0].inventory = Bag.new()
	ok(p[0].item_of_small(202) and not p[0].item_of_small(203), "whose item it is, is told by the quest beside it")
	p[0]._post(0, {"actor": 7, "groups": []})
	await _frames(4)
	ok(p[0].inventory.bag.size() == 1, "an item waited for beside the small quest's end comes with it")

	print("waves")
	var over := says("OVER")
	var first := group(45)
	var second: Dictionary = cb(45, [flt("ActorGroup", {"gbidActorGroup": "0xb"})])
	first["unk_9c1ea4f"] = int(over.dwUID)
	second["unk_9c1ea4f"] = int(over.dwUID)
	store.records[205] = quest([phase(9, 4, [way([cb(74)])]), phase(0, 2, [way([says("GO")], 5)]), phase(5, 0, [way([over], 9), way([first]), way([second])])])
	store.records[105] = quest([phase(0, 2, [way([done_of(205)], 1)]), phase(1, 4, [way([says("never")])])])
	p = await _play(store, 105)
	var asked := []
	p[0].groups_wanted.connect(func(gs, _w): asked.append(gs))
	q = p[1].sides[205]
	q._process(100.0)
	ok(q.current == 5, "the fight begins")
	q._process(100.0)
	q._process(100.0)
	ok(asked == [["0xa"]] and q.current == 5, "the first wave alone is asked for, and nothing is told while it is read: %s" % str(asked))
	q.groups_placed()
	var one := {"actor": 7, "node": Node3D.new(), "player": self, "dead": false, "actor_groups": ["0xa"]}
	root.add_child(one.node)
	p[3].actors.append(one)
	q._process(100.0)
	ok(q.current == 5, "nor while it lives")
	one.dead = true
	p[0]._post(45, {"groups": ["0xa"]})
	q._process(100.0)
	ok(asked == [["0xa"], ["0xb"]] and q.current == 5, "it has fallen: the second")
	q.groups_placed()
	p[0]._post(45, {"groups": ["0xb"]})
	q._process(100.0)
	await _frames(3)
	ok(p[0].current == 1, "the last has fallen: the fight is over")

	print("the goal, and whose item it is")
	store.records[605] = {"tMarkerSet": [{"nID": 9}]}
	var at_flower: Dictionary = cb(32, [flt("MarkerHandle", {"tMarkerHandle": {"snoMarkerSet": {"sno": 605}, "nID": 9}})])
	store.records[203] = quest([phase(0, 6, [way([says("wait")])])])
	store.records[103] = quest([phase(0, 2, [way([done_of(203), cb(18, [flt("Item", {"snoItem": {"sno": 56}})])], 1), way([at_flower]), way([cb(18, what)])]), phase(1, 4, [way([says("never")])])])
	p = await _play(store, 103, {"605:9": {"position": Vector3(5, 0, 0), "sno": 9, "name": "Lotus"}})
	r = p[0]
	ok(r.target == Vector3(5, 0, 0), "first the flower at its marker")
	r.counts[int(at_flower.dwUID)] = 1
	r.small_stands(203, Vector3(70, 0, 0))
	ok(r.target == Vector3(70, 0, 0), "the flower picked, the goal is where the small quest stands")
	r.items = Rolls.new()
	r.inventory = Bag.new()
	r._hand_items()
	ok(r.inventory.bag.size() == 1 and int(r.inventory.bag[0].sno) == 56, "only the item of the set that leads on is handed over")

	print("completed before")
	p = await _play(store, 100, {}, {"done": [300], "active": [], "tracked": -1})
	ok(p[0].current == 11, "a completed quest is told of at once, by its own number")

	print("markers, linked markers, filters we cannot judge")
	# marker 1 places the quest and is linked to 2 (a trigger) and 3
	store.records[600] = {"tMarkerSet": [{"nID": 1, "ptMarkerLinks": [{"nMarkerID": 2}, {"nMarkerID": 3}]}, {"nID": 2}, {"nID": 3}]}
	var linked := flt("LinkedMarkerInGroup", {"szGroup": "Trigger", "idValue": 0})
	store.records[201] = quest([phase(0, 2, [way([cb(52, [flt("Player"), linked])], 1)]),
		phase(1, 0, [way([cb(51, [flt("FloatRangeInside", {"flRange": 6}), linked])], 2)]),
		phase(2, 0, [way([cb(0, [linked])], 3)]), phase(3, 0, [way([cb(46, [])], 4)]), phase(4, 4, [way([cb(18)])])])
	store.records[101] = quest([phase(0, 2, [way([done_of(201)], 1)]), phase(1, 4, [way([says("never")])])])
	var marks := {"600:1": {"position": Vector3(50, 0, 0), "sno": 201, "name": "q"},
		"600:2": {"position": Vector3(30, 0, 0), "sno": 9, "name": "Trigger_Sphere_8m", "radius": 8.0}, "600:3": {"position": Vector3.ZERO, "sno": 8, "name": "Spawner"}}
	p = await _play(store, 101, marks)
	r = p[0]
	s = p[1]
	q = s.sides.get(201)
	ok(q != null and q.links != null and q.links.to == ["600:2", "600:3"], "the linked markers are found")
	if q == null or q.links == null:
		_end()
		return
	q._process(1.0)
	ok(q.current == 0, "a linked marker that is no trigger does not count")
	p[2].position = Vector3(24, 0, 0)
	q._process(1.0)
	ok(q.current == 1, "the linked trigger is reached")
	p[2].position = Vector3(45, 0, 0)
	q._process(1.0)
	ok(q.current == 2, "within the range of the quest's own marker")
	r._post(0, {"actor": 7, "groups": []})
	q._process(100.0)
	ok(q.current == 2, "a kill of nobody knows whose monster is not guessed")
	var w: Array = s.waits()
	ok(w.size() == 1 and w[0].seen and w[0].ahead and int(w[0].type) == 0, "waits() names it as one that is seen")
	r._post(0, {"actor": 7, "groups": [], "marker": "600:1"})
	q._process(1.0)
	ok(q.current == 2, "a kill at a marker that is not linked does not count")
	r._post(0, {"actor": 7, "groups": [], "marker": "600:3"})
	q._process(1.0)
	ok(q.current == 3, "a kill at a linked marker does")
	ok(s.push(201) == "46" and q.current == 4, "push() takes it on")
	s.push(201)
	await _frames(3)
	ok(r.current == 1, "pushed past its end phase, the main quest hears of it")

	print("the hero's use, a message at a trigger, a phase from the book")
	store.records[202] = quest([phase(0, 2, [way([cb(52, [flt("MarkerHandle", {"eParamType": 34, "tMarkerHandle": {"snoMarkerSet": {"sno": 600}, "nID": 3}})])]), way([says("GO")], 1)]),
		phase(1, 0, [way([cb(32, [flt("Actor", {"snoActor": {"sno": 77}})], true, 2)], 2)]), phase(2, 4, [])])
	store.records[102] = quest([phase(0, 2, [way([done_of(202)], 1)]), phase(1, 4, [way([says("never")])])])
	marks = {"600:3": {"position": Vector3(100, 0, 0), "sno": 9, "name": "Trigger_Sphere_8m", "radius": 8.0}, "600:5": {"position": Vector3(5, 0, 0), "sno": 77, "name": "Lever"}}
	p = await _play(store, 102, marks)
	r = p[0]
	s = p[1]
	q = s.sides.get(202)
	if q == null:
		ok(false, "the third small quest runs")
		_end()
		return
	q._process(100.0)
	ok(q.current == 0, "the message waits for the hero at the trigger")
	p[2].position = Vector3(97, 0, 0)
	q._process(1.0)
	ok(q.current == 1, "and goes out once he is there")
	await _frames(2)
	ok(Vector3(5, 0, 0) in p[2].talk_spots, "what is to be used can be clicked")
	var lever := {"actor": 77, "node": Node3D.new()}
	root.add_child(lever.node)
	lever.node.position = Vector3(5, 0, 0)
	p[2].interacted.emit({"actor": 78, "node": lever.node})
	p[2].interacted.emit(lever)
	await _frames(3)
	ok(q.current == 1 and int(q.counts.values().max()) == 1, "one of two uses, another actor's not counted")
	var kept: Dictionary = r.to_save()
	r.queue_free()
	await _frames(3)
	p = await _play(store, 102, marks, kept)
	q = p[1].sides.get(202)
	ok(q != null and q.current == 1 and int(q.counts.values().max()) == 1, "a new runner takes it up where the book has it")
	p[2].interacted.emit(lever)
	await _frames(4)
	ok(p[0].current == 1, "the second use ends it")
	# a foe who stands there from the start, and whose life a later phase looks at
	var life := cb(8, [flt("MarkerHandle", {"tMarkerHandle": {"snoMarkerSet": {"sno": 600, "name": ""}, "nID": 7}}), flt("FloatRangeEntered", {"flMinValue": 0.0, "flMaxValue": 25.0})])
	store.records[203] = quest([phase(0, 2, [way([says("wake")], 1)]), phase(1, 0, [way([life]), way([says("fled")], 2)]), phase(2, 4, [way([cb(74)])])])
	store.records[103] = quest([phase(0, 2, [way([done_of(203)], 1)]), phase(1, 4, [way([says("never")])])])
	marks = {"600:3": {"position": Vector3(1, 0, 0), "sno": 203, "name": "q"}, "600:7": {"position": Vector3(5, 0, 0), "sno": 88, "name": "foe"}}
	p = await _play(store, 103, marks)
	q = p[1].sides.get(203)
	var beast := {"actor": 88, "node": Node3D.new(), "life": 100.0, "life_max": 100.0, "home": Vector3(5, 0, 0), "player": true}
	p[3].add_child(beast.node)
	beast.node.position = Vector3(5, 0, 0)
	p[3].actors.append(beast)
	q.set_process(false)
	q._sent = true
	q._process(1.0)
	ok(q.current == 0 and beast.get("peace", false), "a foe whose life a later phase looks at keeps the peace")
	q._sent = false
	q._process(100.0)
	q._process(1.0)
	ok(q.current == 1 and not beast.has("peace") and float(beast.get("life_floor", 0.0)) == 25.0, "in that phase he wakes, and falls no lower than it asks")
	q._process(100.0)
	ok(q.current == 1 and not q._sent, "the message waits for his life")
	beast.life = 25.0
	q._process(1.0)
	q._process(100.0)
	await _frames(3)
	ok(p[0].current == 1 and beast.get("dead", false) and not beast.has("life_floor"), "then the quest goes on and he is gone")
	# one told by his group: two parts of his life, then his fall (1228703); and the main quest's one message after it (1120730)
	var part := func(below: float) -> Dictionary: return cb(8, [flt("ActorGroup", {"gbidActorGroup": "0xb1"}), flt("FloatRangeEntered", {"flMinValue": 0.0, "flMaxValue": below})])
	store.records[204] = quest([phase(0, 2, [way([says("wake")], 1)]), phase(1, 0, [way([part.call(50.0)], 2)]), phase(2, 0, [way([part.call(25.0)], 3)]),
		phase(3, 0, [way([cb(0, [flt("ActorGroup", {"gbidActorGroup": "0xb1"})])], 4)]), phase(4, 4, [way([cb(74)])])])
	store.records[104] = quest([phase(0, 2, [way([done_of(204)]), way([says("after")], 1)]), phase(1, 4, [way([says("never")])])])
	marks = {"601:3": {"position": Vector3(1, 0, 0), "sno": 204, "name": "q"}}
	p = await _play(store, 104, marks)
	q = p[1].sides.get(204)
	var chief := {"actor": 89, "node": Node3D.new(), "life": 100.0, "life_max": 100.0, "home": Vector3(5, 0, 0), "player": true, "actor_groups": ["0xb1"]}
	p[3].add_child(chief.node)
	p[3].actors.append(chief)
	q.set_process(false)
	q._sent = true
	q._process(1.0)
	ok(q.current == 0 and float(chief.get("life_floor", 0.0)) == 50.0, "one told by his group falls no lower than the first part, before it is looked at too")
	q._sent = false
	q._process(100.0)
	q._process(1.0)
	chief.life = 50.0
	q._process(1.0)
	ok(q.current == 2 and float(chief.get("life_floor", 0.0)) == 25.0, "the first part of his life leads on, and the next holds him up")
	chief.life = 25.0
	q._process(1.0)
	ok(q.current == 3 and not chief.has("life_floor") and p[0].current == 0, "the last part lets him fall")
	chief["dead"] = true
	q._post(0, {"actor": 89, "groups": ["0xb1"]})
	await _frames(3)
	ok(p[0].current == 1, "his fall ends it, and the message of the quest it stands beside comes")
	var R = load("res://viewer/quest_runner.gd")
	ok(R.after_small([way([done_of(204)]), way([says("a")], 1), way([says("b")], 2)], 204) == "" and R.after_small([way([done_of(204)], 1), way([says("a")], 2)], 204) == ""
		and R.after_small([way([done_of(204)]), way([says("a")], 1)], 205) == "", "not where there are more messages, where its end leads on itself, or for another quest")
	# two bosses linked to the quest's marker, looked at as the group BOSS; the main quest's messages are told by the parts
	store.records[600] = {"tMarkerSet": [{"nID": 3, "ptMarkerLinks": [{"nMarkerID": 7}, {"nMarkerID": 8}]}]}
	var bosses := flt("LinkedMarkerInGroup", {"szGroup": "BOSS"})
	var down := func(to: float): return cb(8, [bosses, flt("FloatRangeEntered", {"flMinValue": 0.0, "flMaxValue": to})])
	store.records[204] = quest([phase(0, 2, [way([says("wake")], 1)]), phase(1, 0, [way([down.call(75.0)], 2)]), phase(2, 0, [way([down.call(45.0)]), way([cb(0, [bosses])], 3)]), phase(3, 4, [way([cb(74)])])])
	var sets := func(word: String, to: int) -> Array:
		var word_cb := says(word)
		var shown := done_of(204)
		shown["unk_9c1ea4f"] = word_cb.dwUID
		return [way([word_cb], to), way([shown])]
	store.records[104] = quest([phase(0, 2, sets.call("half one", 1)), phase(1, 0, sets.call("half two", 2)), phase(2, 0, [way([done_of(204)], 3)]), phase(3, 4, [way([says("never")])])])
	marks = {"600:3": {"position": Vector3(1, 0, 0), "sno": 204, "name": "q"}, "600:7": {"position": Vector3(5, 0, 0), "sno": 88, "name": "rider"}, "600:8": {"position": Vector3(5, 0, 0), "sno": 89, "name": "beast"}}
	p = await _play(store, 104, marks)
	q = p[1].sides.get(204)
	q.set_process(false)
	var two := []
	for sno in [88, 89]:
		var b := {"actor": sno, "node": Node3D.new(), "life": 100.0, "life_max": 100.0, "home": Vector3(5, 0, 0), "player": true, "rarity": 4}
		p[3].add_child(b.node)
		b.node.position = Vector3(5, 0, 0)
		p[3].actors.append(b)
		two.append(b)
	q._sent = true
	q._process(1.0)
	ok(q.current == 0 and two.all(func(b): return b.get("peace", false)), "the bosses of a linked group keep the peace")
	q._post(36, {"string": "wake"})
	q._process(1.0)
	ok(q.current == 1 and two.all(func(b): return not b.has("peace") and float(b.life_floor) == 75.0), "they wake, and fall no lower than the first part")
	two[0].life = 75.0
	q._process(1.0)
	ok(q.current == 1 and p[0].current == 0, "one of them down to it is not enough")
	two[1].life = 75.0
	q._process(1.0)
	ok(q.current == 2 and p[0].current == 1, "both: the next part, and the main quest's message is told")
	q._process(1.0)
	ok(float(two[0].life_floor) == 45.0, "the next floor")
	for b in two:
		b.life = 45.0
	q._process(1.0)
	ok(q.current == 2 and p[0].current == 2, "the second part and its message")
	q._process(1.0)
	ok(float(two[0].life_floor) == 0.0, "nothing holds them up any more")
	two[0].dead = true
	q._post(0, {"actor": 88, "marker": "600:7"})
	ok(q.current == 2, "the fall of the first is not the group's")
	two[1].dead = true
	q._post(0, {"actor": 89, "marker": "600:8"})
	await _frames(4)
	ok(p[0].current == 3, "the last one's is")
	# linked switches (the trial of 1807947): each use counts once, the server's "go on" until all have been used, then "end"
	store.records[205] = quest([phase(0, 2, [way([cb(32, [flt("LinkedMarkerInGroup", {"szGroup": "Torch"})])], 1)]),
		phase(1, 0, [way([says("again")], 0), way([says("over")], 2)]), phase(2, 4, [way([cb(74)])])])
	store.records[105] = quest([phase(0, 2, [way([done_of(205)], 1)]), phase(1, 4, [way([says("never")])])])
	store.records[90] = {"eActorGizmoType": 57}
	store.records[601] = {"tMarkerSet": [{"nID": 1, "ptMarkerLinks": [{"nMarkerID": 2}, {"nMarkerID": 3}]}]}
	p = await _play(store, 105, {"601:1": {"position": Vector3.ZERO, "sno": 205, "name": "q"}, "601:2": {"position": Vector3(6, 0, 0), "sno": 90, "name": "torch"},
		"601:3": {"position": Vector3(-6, 0, 0), "sno": 90, "name": "torch"}})
	q = p[1].sides.get(205)
	q.set_process(false)
	var torches := []
	for x in [6, -6]:
		var t := {"actor": 90, "node": Node3D.new()}
		p[3].add_child(t.node)
		t.node.position = Vector3(x, 0, 0)
		torches.append(t)
	ok(q.switches.size() == 2 and q.switches_left().size() == 2 and q.spots.size() >= 2, "two linked switches to use")
	q.used(torches[0])
	ok(q.current == 1, "a linked switch used is told")
	q._sent = false
	q._in_phase = 1000.0
	await q._messages()
	ok(q.current == 0 and q.switches_left() == [Vector3(-6, 0, 0)], "one is left: back to the uses")
	q.used(torches[0])
	ok(q.current == 0, "the same one again is nothing")
	q.used(torches[1])
	q._sent = false
	q._in_phase = 1000.0
	await q._messages()
	await _frames(3)
	ok(p[0].current == 1, "both used: it ends, and the main quest hears of it")
	# foes one after another (the trial 1903342): as many words for the next as there are foes after the first
	var kill := func(sno: int, to := -1): return way([cb(0, [flt("Actor", {"snoActor": {"sno": sno}})], true)], to)
	store.records[206] = quest([phase(0, 2, [kill.call(93, 1), kill.call(91), kill.call(92), way([cb(36, [flt("String", {"szString": "next"})], false, 2)])]), phase(1, 4, [way([cb(74)])])])
	store.records[106] = quest([phase(0, 2, [way([done_of(206)], 1)]), phase(1, 4, [way([says("never")])])])
	p = await _play(store, 106, {})
	q = p[1].sides.get(206)
	q.set_process(false)
	var came := []
	q.monster_wanted.connect(func(a, _at, _n): came.append(a))
	q._monsters_asked.clear()
	q._want_monsters(0)
	q._want_monsters(0)
	ok(came == [91], "the first alone comes %s" % [came])
	q._post(0, {"actor": 91})
	await _frames(2)
	ok(came == [91, 92], "his fall brings the next %s" % [came])
	q._post(0, {"actor": 92})
	await _frames(2)
	ok(came == [91, 92, 93] and q.current == 0, "the one who leads on is the last %s" % [came])
	# foes that fell before the phase that counts them began: one named by his marker, two linked to the quest's own
	var by_marker := cb(0, [flt("AllowAny"), flt("MarkerHandle", {"tMarkerHandle": {"snoMarkerSet": {"sno": 602, "name": ""}, "nID": 4}})])
	store.records[207] = quest([phase(0, 2, [way([says("A")], 1)]), phase(1, 0, [way([by_marker], 2)]), phase(2, 0, [way([cb(0, [flt("AllowAny"), flt("LinkedMarkerInGroup", {"szGroup": "Remains"})], true, 2)], 3)]), phase(3, 4, [way([cb(74)])])])
	store.records[107] = quest([phase(0, 2, [way([done_of(207)], 1)]), phase(1, 4, [way([says("never")])])])
	store.records[602] = {"tMarkerSet": [{"nID": 1, "ptMarkerLinks": [{"nMarkerID": 2}, {"nMarkerID": 3}]}]}
	for fell in [true, false]:
		p = await _play(store, 107, {"602:1": {"position": Vector3.ZERO, "sno": 207, "name": "q"}, "602:2": {"position": Vector3(6, 0, 0), "sno": 94, "name": "a"},
			"602:3": {"position": Vector3(-6, 0, 0), "sno": 95, "name": "b"}, "602:4": {"position": Vector3(0, 9, 0), "sno": 96, "name": "c"}})
		q = p[1].sides.get(207)
		q.set_process(false)
		p[0]._foes_gone = {94: [Vector3(6, 0, 0)], 95: [Vector3(-6, 0, 0)], 96: [Vector3(0, 9, 0)] if fell else [Vector3(0, 20, 0)]}
		q._post(36, {"string": "A"})
		await _frames(4)
		if fell:
			ok(p[0].current == 1, "foes that fell before they were asked for count: by their marker and by the links")
		else:
			ok(q.current == 1 and p[0].current == 0, "one of his kind that fell elsewhere does not")
			q._post(0, {"actor": 96, "marker": "602:4"})
			await _frames(4)
			ok(p[0].current == 1, "his own fall does, and the two linked ones are counted then")
	var Shape = load("res://viewer/trigger_shape.gd")
	var gizmo := func(px: Dictionary, sc: Array): return {"vecScale": sc, "ptBase": [{"ptActorGizmoData": [{"ptTriggerProximityGizmoData": [{"ptProxData": [px]}]}]}]}
	var box: Dictionary = Shape.put({"position": Vector3(10, 0, 0)}, Shape.of_record(gizmo.call({"wvOBB": [20, 5, 3]}, [1, 2, 1])), Quaternion(Vector3(0, 0, 1), PI / 2.0))
	ok(box.half == Vector3(20, 10, 3) and Shape.least(box, 3.0) == 10.0, "a trigger's box, by its marker's scale")
	ok(Shape.holds(box, Vector3(19, 19, 0), 3.0) and not Shape.holds(box, Vector3(21, 0, 0), 3.0) and not Shape.holds(box, Vector3(10, 21, 0), 3.0), "turned as its marker is")
	var ball: Dictionary = Shape.put({"position": Vector3.ZERO, "name": "Trigger_Sphere_8m"}, Shape.of_record(gizmo.call({"flRadius": 4.0}, [1, 1, 1])), Quaternion.IDENTITY)
	ok(Shape.holds(ball, Vector3(3.9, 0, 0), 3.0) and not Shape.holds(ball, Vector3(4.1, 0, 0), 3.0), "a sphere reaches as its record says, not its name")
	ok(Shape.holds({"position": Vector3.ZERO}, Vector3(2.9, 0, 0), 3.0) and not Shape.holds({"position": Vector3.ZERO}, Vector3(3.1, 0, 0), 3.0), "a marker that is no trigger: the runner's reach")
	_end()


func _end() -> void:
	print("side quests: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
