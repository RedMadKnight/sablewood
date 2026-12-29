extends SceneTree
## Check of the talks that are films and of those that begin by themselves: made-up records, then some of the game's own.
##   godot --headless --path . --script res://viewer/checks/check_films.gd [-- <game dir> <definitions.json>]
var passed := 0
var failed := 0


class Store extends RefCounted:
	var records := {}
	var groups := {}      # effect group -> name
	func record_json(id: int) -> String:
		return JSON.stringify(records.get(id, null))
	func texts(_id: int) -> Dictionary: return {}
	func text(_id: int, _label: String) -> String: return ""
	func sno_info(id: int) -> Dictionary: return {"name": "Talk%d" % id}
	func callback_watched(_a = 0, _b = 0, _c = 0) -> bool: return false
	func toc_entries(g: int) -> Array:
		return groups.keys().map(func(k): return {"id": k, "name": groups[k]}) if g == 14 else []


class Hero extends Node3D:
	signal arrived
	signal interacted(a: Dictionary)
	var controlled := true
	var ambient = null
	var combat = null
	var talk_spots: Array = []
	var level := 1


func ok(cond: bool, what: String) -> void:
	passed += 1 if cond else 0
	failed += 0 if cond else 1
	print("  ok    " if cond else "  FAIL  ", what)


static func callback(uid: int, type: int, conv := 0, more := {}) -> Dictionary:
	var cb := {"dwUID": uid, "nNeeded": 1, "eIndicatorType": 3, "tScriptMessageMap": {"eEventType": type,
		"arEventFilters": [{"pMessageFilter": [{"snoConversation": {"sno": conv}}]}] if conv > 0 else []}}
	cb.merge(more, true)
	return cb


func _initialize() -> void:
	create_timer(50.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	await process_frame
	var Runner = load("res://viewer/quest_runner.gd")
	var Film = load("res://viewer/igc_player.gd")
	if Runner == null or Film == null or not Runner.can_instantiate() or not Film.can_instantiate():
		print("check_films: a script did not load")
		quit(2)
		return

	print("which of the world's people a film takes")
	var people := []
	for at in [Vector3(9, 0, 0), Vector3(2, 0, 0), Vector3(1, 0, 0)]:
		var n := Node3D.new()
		root.add_child(n)
		n.position = at
		people.append({"actor": 7, "node": n})
	var seen := [people[0].node, people[1].node]      # the nearest of them was hidden
	ok(is_same(Film.in_world(people, 7, Vector3.ZERO, seen).get("node"), people[1].node), "the nearest one who was seen")
	ok(is_same(Film.in_world(people, 7, Vector3.ZERO, seen, [people[1].node]).get("node"), people[0].node), "another of them when the film has that one out")
	ok(is_same(Film.in_world(people, 7, Vector3.ZERO, []).get("node"), people[2].node), "one hidden when none was seen")
	ok(Film.in_world(people, 8, Vector3.ZERO, seen).is_empty(), "nobody when the scene has none: the film adds him")

	print("a talk that is a film begins and ends")
	var store := Store.new()
	for id in [900, 901, 902]:
		store.records[id] = {"eConvType": 3, "arRootNodes": []}
	store.records[900]["unk_e1d8535"] = 1
	store.records[901]["bBookendConversation"] = 1
	store.groups = {50: "Conv_Talk900", 51: "Conv_Talk901", 52: "Conv_Talk902"}
	ok(Runner.is_film(store.records[900]) and Runner.is_film(store.records[901]) and not Runner.is_film(store.records[902]) and not Runner.is_film(null), "a film by its record")
	var hero := Hero.new()
	root.add_child(hero)
	var r = Runner.new()
	r.storage = store
	r.hero = hero
	root.add_child(r)
	r.set_process(false)
	var films := []
	r.cutscene.connect(func(eg):
		films.append([eg, int(r.counts.get(1, 0)), int(r.counts.get(2, 0))])
		r.cutscene_done(eg))
	for conv in [900, 901]:
		r.phases = {1: {"dwUID": 1, "arCallbackSets": [{"ptLink": [], "arCallbacks": [callback(1, 10, conv)]}, {"ptLink": [], "arCallbacks": [callback(2, 11, conv)]}]}}
		r.current = 1
		r.counts = {}
		films.clear()
		r._talk(conv, "")
		for i in 120:
			if r.heard.has(conv):
				break
			await process_frame
		ok(films == [[conv - 850, 1, 0]], "%d: its film plays, its beginning told and not yet its end" % conv)
		ok(int(r.counts.get(2, 0)) == 1, "%d: then its end is told" % conv)

	print("a talk nobody can click")
	r.phases = {2: {"dwUID": 2, "arCallbackSets": [
		{"ptLink": [], "arCallbacks": [callback(3, 11, 902)]},
		{"ptLink": [], "arCallbacks": [callback(4, 32, 0, {"unk_9c1ea4f": 3, "eIndicatorType": 2})]},
		{"ptLink": [{"dwDestinationPhaseUID": 9}], "arCallbacks": [callback(5, 52, 0, {"eIndicatorType": 2})]}]}}
	r.current = 2
	r.counts = {}
	ok(not r._own_talk(), "waits while the thing that brings it is not used")
	r.counts = {5: 1}
	ok(not r._own_talk(), "nor does something else bring it")
	r.counts = {4: 1}
	ok(r._own_talk(), "begins when that is used, whatever else is left to do")
	ok(not r._own_talk(), "and once")
	r.phases[2].arCallbackSets[0].ptLink = [{"dwDestinationPhaseUID": 9}]
	r.phases[2].arCallbackSets[1].arCallbacks[0].erase("unk_9c1ea4f")
	r._own_started.clear()
	r.counts = {}
	ok(not r._own_talk(), "one that leads on, called by nothing, waits for what is shown to be done")
	r.counts = {4: 1, 5: 1}
	ok(r._own_talk(), "and then begins")
	r.current = -1

	var args := OS.get_cmdline_user_args()
	if args.size() >= 2:
		print("the game's records")
		var s = ClassDB.instantiate("SwStorage")
		if s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
			ok(false, "the game opens")
		else:
			for e in [[814224, true], [1030759, true], [547596, false]]:
				ok(Runner.is_film(JSON.parse_string(s.record_json(e[0]))) == e[1], "%s is %s" % [s.sno_info(e[0]).name, "a film" if e[1] else "a talk"])
			var phase := {}
			for ph in JSON.parse_string(s.record_json(526162)).arQuestPhases:
				if int(ph.dwUID) == 85:
					phase = ph
			ok(Runner.is_called(phase, 127, {143: 1}) and not Runner.is_called(phase, 127, {112: 1}), "the voice in the fog (526162) comes when its thing is used")
			var takes := []
			for item in JSON.parse_string(s.record_json(814397)).ptEffects:
				for ev in item.tMsgTriggeredEvents.ptTriggerEvent:
					if String(ev.__type) == "TriggerEventAddObject" and int(ev.get("eAddType", 0)) == 3:
						takes.append(int(ev.snoname.sno))
			ok(takes.has(1391660) and takes.has(662392) and takes.all(func(a): return int((s.model_info(int(s.actor_animations(a).get("appearance", -1))) as Dictionary).get("lods", 0)) > 0),
				"each of the %d the film of Lilith and Yorin takes from the world has a body to be added with" % takes.size())
	print("check_films: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
