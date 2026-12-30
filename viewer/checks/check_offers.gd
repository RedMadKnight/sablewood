# What a person has to say now (talks.gd of_actor) is kept between the frames that ask: it follows the story's conditions and the
# marker sets that stand, and nothing given while the worker read is kept. No game files, no window.
#   Godot --headless --path <repo> --script res://viewer/checks/check_offers.gd
extends SceneTree

const Talks = preload("res://viewer/talks.gd")
const PEOPLE := 60
const SETS := 400
var _fails := 0


class Store:
	var open := {}      # condition -> whether it holds
	var asked := 0
	func record_json(sno: int) -> String:
		if sno >= 5000:      # a conversation: its one speaker
			return JSON.stringify({"arRootNodes": [{"snoSpeaker": {"sno": sno - 4000}}]})
		if sno % 2 == 0:     # a person whose record names the list; the others' lists are their marker sets'
			return JSON.stringify({"ptVOData": [{"snoConversationList": {"sno": 9000 + sno}, "snoSpeaker": {"sno": 1000 + sno}}]})
		return JSON.stringify({"ptVOData": [{"snoSpeaker": {"sno": 1000 + sno}}]})
	func condition_holds(c: int) -> bool:
		asked += 1
		return open.get(c, false)


class Worker extends Node:
	var busy := false


func _say(good: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if good else "FAIL", what])
	if not good:
		_fails += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var worker: Node = root.get_node_or_null("Game")
	if worker != null:
		root.remove_child(worker)
	var game := Worker.new()
	game.name = "Game"
	root.add_child(game)
	var s := Store.new()
	var t = Talks.new(s)
	var lists := {}
	var by_set := {}
	for a in PEOPLE:
		lists[str(9000 + a)] = {"convs": [5000 + a, 5000 + a], "conds": [] if a % 3 == 0 else [100 + a]}
		if a % 2:
			by_set[str(700000 + a)] = [9000 + a]
	t._done(lists, by_set)
	t.set_loaded(range(700000, 700000 + SETS))
	game.busy = true
	_say(t.of_actor(1).is_empty() and t.of_actor(4).is_empty(), "nothing is known of them while the worker reads")
	game.busy = false
	_say(t.of_actor(3) == [5003] and t.of_actor(6) == [5006] and t.of_actor(1).is_empty(), "then those without a condition speak, by their own list or their marker set's")
	s.open = {101: true, 104: true}
	_say(t.of_actor(1).is_empty(), "a condition that holds since is heard of once the story goes on")
	t.refresh()
	_say(t.of_actor(1) == [5001] and t.of_actor(4) == [5004], "and then it is")
	t.set_loaded([])
	_say(t.of_actor(1).is_empty() and t.of_actor(3).is_empty() and t.of_actor(4) == [5004], "with their marker sets gone those of the sets are silent")
	t.set_loaded(range(700000, 700000 + SETS))
	_say(t.of_actor(1) == [5001], "and speak again with them")
	game.busy = true
	t.refresh()
	s.open = {}
	_say(t.of_actor(1) == [5001], "while the worker reads the last answer stays")
	game.busy = false
	_say(t.of_actor(1).is_empty(), "and the new one is taken after it")
	for a in PEOPLE:
		t.of_actor(a)
	s.asked = 0
	var from := Time.get_ticks_usec()
	for k in 100:
		for a in PEOPLE:
			t.of_actor(a)
	from = Time.get_ticks_usec() - from
	_say(s.asked == 0 and from / 100.0 < 2000.0, "%d people asked in a frame with %d marker sets: %.2f ms" % [PEOPLE, SETS, from / 100000.0])
	print("check: %s" % ("all well" if _fails == 0 else "%d FAILED" % _fails))
	quit(1 if _fails else 0)
