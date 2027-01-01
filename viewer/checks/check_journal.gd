# A check of viewer/ui_journal.gd: the window is built from the game's records without a window of Godot's, with a book of stand-ins.
#
#   Godot --headless --path <repo> res://viewer/checks/check_journal.tscn -- <game dir> <definitions.json>
extends Node

const Offers = preload("res://viewer/quest_offers.gd")

class Runner extends Node:
	var book := {}
	var quest_id := 0
	var current := 0
	func header() -> String: return "Go on"

class Side extends Node:
	var tracked := []
	var given := []
	func is_stronghold(_q) -> bool: return false
	func track(q) -> void: tracked.append(q)
	func abandon(q) -> bool:
		given.append(q)
		return true

class Play extends Node:
	var runner = Runner.new()
	var side_play = Side.new()
	var quest := 0
	var set_aside := -1
	var done_quests := []

var ok := 0
var bad := 0

func is_so(what: String, got, want) -> void:
	if str(got) == str(want):
		ok += 1
	else:
		bad += 1
		print("FAIL %s: %s, not %s" % [what, got, want])


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var st = ClassDB.instantiate("SwStorage")
	st.open(a[0])
	st.load_definitions(a[1])
	Game.storage = st
	var ui = ClassDB.instantiate("SwUi")
	Offers.all = {}
	for q in [[1082338, -1], [1082339, 0], [2101228, 5], [2213906, 3]]:
		Offers.all[q[0]] = {"prio": q[1]}
	# two side quests of those in the records, by their own phases
	var play := Play.new()
	add_child(play)
	play.quest = 535877
	play.runner.quest_id = 535877
	play.done_quests = [654109]
	var phase := int(JSON.parse_string(st.record_json(1082338)).arQuestPhases[0].dwUID)
	play.runner.book = {"active": [{"quest": 1082338, "phase": phase}, {"quest": 535877, "phase": 5}, {"quest": 1575887, "phase": 71}], "done": [2213906]}
	var w = preload("res://viewer/ui_journal.gd").new()
	add_child(w)
	w.size = Vector2(1920, 1080)
	w.setup(st, ui, play)
	var all: Array = w.entries()
	for e in all:
		print("  %s" % [e])
	is_so("the one in play first", all[0].quest, 535877)
	is_so("its goal", all[0].goal, "Go on")
	is_so("the small quest beside it is none of the journal's", all.any(func(e): return e.quest == 1575887), false)
	is_so("the emote's quest", all.filter(func(e): return e.quest == 1082338).map(func(e): return [e.state, e.kind, e.name != "", e.goal != ""]), [["taken", "side", true, true]])
	is_so("one done", all.filter(func(e): return e.quest == 654109).map(func(e): return [e.state, e.kind]), [["done", "campaign"]])
	w.open()
	await get_tree().process_frame
	await get_tree().process_frame
	is_so("open", w.is_open(), true)
	is_so("rows", w._list.get_child_count(), all.size())
	var texts := []
	for c in w._list.get_children():
		var t = c.find_child("Quest_Title_Text", true, false)
		texts.append((t.get_meta("rich") as RichTextLabel).get_parsed_text() if t is Label and t.has_meta("rich") else "?")
	print("  rows: ", texts)
	is_so("names in the rows", texts, all.map(func(e): return e.name))
	var tabs := []
	for n in w.TABS:
		tabs.append(w._at(n) is BaseButton)
	is_so("the tabs are buttons", tabs.count(true), w.TABS.size())
	w._at("SideQuest_Button").pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	is_so("the side quests' tab", w._list.get_child_count(), all.filter(func(e): return e.kind == "side").size())
	w.give_up(1082338)
	is_so("asked first", play.side_play.given, [])
	w.give_up(1082338)
	is_so("then given up", play.side_play.given, [1082338])
	w.give_up(535877)
	w.give_up(535877)
	is_so("the campaign's stays", play.side_play.given, [1082338])
	await get_tree().process_frame
	var b = w._list.get_child(0).find_child("button", true, false)
	is_so("a row is a button", b is BaseButton, true)
	if b is BaseButton:
		b.pressed.emit()
	is_so("a click tracks", play.side_play.tracked, [1082338])
	is_so("and closes", w.is_open(), false)
	print("check_journal: %d passed, %d failed" % [ok, bad])
	get_tree().quit(1 if bad > 0 else 0)
