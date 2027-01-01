extends SceneTree
# Which quests beside the campaign can be taken, when and by what (quest_offers.gd), their taking, tracking and giving up (side_play.gd).
#   godot --headless --path . --script res://viewer/checks/check_quest_offers.gd -- <game folder> <definitions.json>
# Without the arguments only the made-up part runs.

var passed := 0
var failed := 0
var ended := 0
var st
var Offers
var Ledger
var Side


func ok(yes: bool, what: String) -> void:
	passed += 1 if yes else 0
	failed += 0 if yes else 1
	print("%s %s" % ["ok  " if yes else "FAIL", what])


func _init() -> void:
	_run()


class Runner extends Node:
	var book := {}
	var quest_id := 1
	var current := 5
	var talking := false
	var _set_up := true
	var areas_now := []
	var markers := {}
	var zones := Callable()
	var world := 69068
	func to_save(): return book


class Play extends Node:
	var runner
	var quest := 1
	var set_aside := -1
	var done_quests := []
	var side_play
	var tiles := {}
	var _changing := false
	var _igc_pending := false
	var igc_player = null
	var inventory = null
	var view = null
	var _land := -1
	var began := []
	func _progress(_p): return {}
	func _read_plan(id, _world := -1): return {"quest": id}
	func play_instead(p):
		began.append(int(p.quest))
		quest = int(p.quest)
		runner.quest_id = quest


func _run() -> void:
	await process_frame
	Offers = load("res://viewer/quest_offers.gd")
	Ledger = load("res://viewer/quest_ledger.gd")
	Side = load("res://viewer/side_play.gd")
	var parts := [_made_up]
	var args := OS.get_cmdline_user_args()
	if args.size() >= 2:
		st = ClassDB.instantiate("SwStorage")
		st.open(args[0])
		st.load_definitions(args[1])
		root.get_node("Game").storage = st
		parts.append_array([_records, _playing])
	for part in parts:
		await part.call()
	ok(ended == parts.size(), "all parts ran to their end (%d of %d)" % [ended, parts.size()])
	print("quest offers: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _made_up() -> void:
	var one := func(more: Dictionary) -> Dictionary:
		var d := {"name": "", "if": -1, "roots": [], "after": [], "begin": 1, "area": 1, "prio": -1, "seasons": [], "offered": true, "ways": []}
		d.merge(more, true)
		return d
	Offers.all = {10: one.call({}), 11: one.call({"after": [10]}), 12: one.call({"seasons": ["Season02"]}), 13: one.call({"offered": false}), 14: one.call({"offered": false, "after": [10]})}
	ok(Offers.barred(10, {}, {}, {}) == "", "one that asks for nothing can be taken")
	ok(Offers.barred(10, {10: true}, {}, {}) == "done" and Offers.barred(10, {}, {10: true}, {}) == "taken", "one done or taken cannot")
	ok(Offers.barred(11, {}, {}, {}) == "quests" and Offers.barred(11, {10: true}, {}, {}) == "", "one after another: once that is done")
	ok(Offers.barred(12, {}, {}, {}, "Eternal") == "season" and Offers.barred(12, {}, {}, {}, "Season02") == "", "a season's: in that season only")
	ok(Offers.barred(13, {}, {}, {}) == "server" and Offers.barred(14, {10: true}, {}, {}) == "", "without an offer: by itself after the quests before it, never with nothing to go by")
	var talk := {"type": 11, "marker": "5:6", "talk": 7, "actor": 8, "item": -1, "quest": -1, "land": -1}
	ok(Offers.answers(talk, {"type": 11, "marker": "5:6", "talk": 7}) and not Offers.answers(talk, {"type": 11, "marker": "5:7", "talk": 7})
		and not Offers.answers(talk, {"type": 11, "marker": "5:6", "talk": 9}) and not Offers.answers(talk, {"type": 10, "marker": "5:6", "talk": 7}), "a talk is that talk with that one")
	Offers.all = {}
	ended += 1


func _records() -> void:
	var t := Time.get_ticks_msec()
	Offers.Chains.read(st)
	Offers.all = Offers.read(st)
	print("     %d side quests in %d ms" % [Offers.all.size(), Time.get_ticks_msec() - t])
	var offered: Array = Offers.all.keys().filter(func(q): return Offers.all[q].offered)
	ok(Offers.all.size() > 400 and offered.size() > 300, "side quests: %d, %d of them with an offer" % [Offers.all.size(), offered.size()])
	var kinds := {}
	var nowhere := []
	for q in offered:
		if (Offers.all[q].ways as Array).is_empty():
			nowhere.append(q)
		for w in Offers.all[q].ways:
			for a in w.asks:
				kinds[a.type] = int(kinds.get(a.type, 0)) + 1
	print("     ways by event %s, without a way %s" % [kinds, nowhere])
	ok(int(kinds.get(11, 0)) > 150 and int(kinds.get(18, 0)) > 20 and int(kinds.get(83, 0)) > 10 and int(kinds.get(41, 0)) > 20, "they are taken by talks, things had, things used, quests done")
	# a hero of level 1 with nothing done, and one of 60 with the base campaign behind him
	var bars := {}
	for q in Offers.all:
		var b: String = Offers.barred(q, {}, {}, {"level": 1, "progress": {}, "unset": true}, "Eternal")
		bars[b] = int(bars.get(b, 0)) + 1
	print("     a new hero: %s" % [bars])
	var late := {}
	for q in Offers.all:
		var b: String = Offers.barred(q, {}, {}, {"level": 60, "progress": {}, "unset": true}, "Eternal")
		late[b] = int(late.get(b, 0)) + 1
	print("     of level 60: %s" % [late])
	ok(int(late.get("", 0)) > int(bars.get("", 0)) and int(late.get("", 0)) > 0, "more can be taken at a higher level")
	var s: Array = Offers.stronghold(1578170)
	ok(Offers.barred(2095102, {}, {}, {}) == "server" and Offers.barred(1906033, {}, {}, {}) == "server", "a condition that but forbids begins no quest (the torment tiers, tempering)")
	ok(Offers.only_forbids([{"bNegate": 1}, {"bNegate": 0, "arConditions": [{"bNegate": 1}]}]) and not Offers.only_forbids([{"bNegate": 1, "arConditions": [{"bNegate": 1}]}]), "... each leaf with the signs over it")
	ok(int(s[0]) == 1573729, "the stronghold of Kichuk's land is its quest")
	ended += 1


# side_play.gd itself, with the campaign's quest 1 in play: one quest of each kind is offered, taken as the game tells it, tracked, and given up.
func _playing() -> void:
	var play := Play.new()
	root.add_child(play)
	play.runner = Runner.new()
	play.add_child(play.runner)
	var side = Side.new()
	side.play = play
	play.side_play = side
	side.set_process(false)
	play.add_child(side)
	for type in [11, 18, 83, 41]:
		var id := -1
		var way := {}
		for q in Offers.all:
			for w in Offers.all[q].ways:
				if id < 0 and w.asks.size() == 1 and int(w.asks[0].type) == type and (w.asks[0].roots as Array).is_empty() and int(w.asks[0].need) == 1:
					id = q
					way = w
		if id < 0:
			ok(false, "a quest by event %d" % type)
			continue
		play.runner.book = Ledger.blank()
		Ledger.assign(play.runner.book, 1, 5)
		play.quest = 1
		play.set_aside = -1
		play.runner.quest_id = 1
		side.open = {id: Offers.all[id]}
		var a: Dictionary = way.asks[0]
		var what := {"type": type, "marker": a.marker, "talk": a.talk, "actor": a.actor, "item": a.item, "quest": a.quest, "land": a.land}
		var wrong := what.duplicate()
		wrong.type = 999
		side.happened(wrong)
		ok(Ledger.state_of(play.runner.book, id).is_empty(), "%s: something else does not give it" % Offers.all[id].name)
		side.happened(what)
		var has: Dictionary = Ledger.state_of(play.runner.book, id)
		ok(int(has.get("phase", -1)) == int(way.to), "%s (event %d) is taken, at phase %d" % [Offers.all[id].name, type, int(way.to)])
		ok(Ledger.tracked_of(play.runner.book) == 1, "... the campaign's is still in play")
		for i in 400:
			side._switch()
			await process_frame
			if play.quest == id:
				break
		ok(play.quest == id and play.set_aside == 1 and Ledger.tracked_of(play.runner.book) == id, "... then it is the one that goes on, the campaign's waits")
		ok(not Ledger.state_of(play.runner.book, 1).is_empty(), "... and stays in the book")
		side.track(1)
		for i in 400:
			side._switch()
			await process_frame
			if play.quest == 1:
				break
		ok(play.quest == 1 and play.set_aside == -1, "... tracked again, the campaign's goes on")
		ok(await side.abandon(id) and Ledger.state_of(play.runner.book, id).is_empty(), "... given up, it is gone from the book")
	play.queue_free()
	ended += 1
