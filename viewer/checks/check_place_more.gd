# Towns (place_facts.gd town, hero.gd skill_block), and the two bars of an event (quest_bars.gd) in the game's own dialog.
#
#   Godot --headless --path <repo> res://viewer/checks/check_place_more.tscn -- <game dir> <definitions.json>
extends Node

const PlaceFacts = preload("res://viewer/place_facts.gd")
const QuestBars = preload("res://viewer/quest_bars.gd")

class Around extends Node3D:
	var foe := {}
	func target_near(_from: Vector3, _reach: float, _shut := Callable()) -> Dictionary:
		return foe
	func life_of(_a: Dictionary) -> float:
		return 1.0

var _bad := 0
var _good := 0


func ok(cond: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	_good += 1 if cond else 0
	_bad += 0 if cond else 1


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	await get_tree().process_frame
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("usage: -- <game dir> <definitions.json>")
		get_tree().quit(2)
		return
	Game.storage = s
	print("towns")
	var by := {}
	for e in s.toc_entries(22):
		if String(e.name) in ["Frac_Kyovashad", "Scos_Cerrigar", "Scos_TurDulra_Tower", "Frac_Nostrava", "Scos_Lowlands_Eldhaime_Keep"]:
			by[String(e.name)] = int(e.id)
	var yes := func(_c): return true
	var no := func(_c): return false
	ok(PlaceFacts.town(s, by.Frac_Kyovashad, no) and PlaceFacts.town(s, by.Scos_Cerrigar, no), "Kyovashad and Cerrigar are towns")
	ok(not PlaceFacts.town(s, by.Scos_TurDulra_Tower, yes) and not PlaceFacts.town(s, by.Frac_Nostrava, yes), "the strongholds Tur Dulra and Nostrava are none")
	ok(PlaceFacts.town(s, by.Scos_Lowlands_Eldhaime_Keep, yes) and not PlaceFacts.town(s, by.Scos_Lowlands_Eldhaime_Keep, no), "Eldhaime Keep is one while its condition holds")
	ok(not PlaceFacts.town(s, -1, yes), "no area is none")
	var hero = load("res://viewer/hero.gd").new()
	var around := Around.new()
	hero.controlled = true
	hero.ambient = around
	hero.skills = [{"town": false}, {"town": true}]
	ok(hero.skill_block(0) != "town", "outside a town nothing is kept from him")
	hero.in_town = true
	ok(hero.skill_block(0) == "town" and hero.skill_block(1) != "town", "in a town he does not use what strikes")
	around.foe = {"actor": 1}
	ok(hero.skill_block(0) != "town", "but where a foe stands by he does")
	var stats = load("res://viewer/stats.gd").new(s)
	var kept := 0
	var who := -1      # an actor of a class (a record of PLAYER_CLASSES names it)
	for e in s.toc_entries(stats.PLAYER_CLASSES):
		var c = JSON.parse_string(s.record_json(int(e.id)))
		if c is Dictionary and c.get("snoActorMale") is Dictionary:
			who = int(c.snoActorMale.sno)
	for e in s.toc_entries(29):
		if String(e.name) in ["Sorcerer_FireBolt", "Barbarian_Whirlwind", "Druid_Maul"]:
			kept += 1 if stats.power_use(who, int(e.id)).get("town", true) == false else 0
	ok(kept == 3, "the fire bolt, the whirlwind and the maul are read as such (%d)" % kept)
	around.free()
	var Combat = load("res://viewer/combat.gd")
	var asis := Quaternion(Vector3(0, 0, 1), 1.0)
	ok(Combat.faces({"facing": 0}, asis, Vector3.ZERO, Vector3(0, 5, 0)) == asis, "one who comes out of a spawner faces as its marker")
	ok((Combat.faces({"facing": 1}, asis, Vector3.ZERO, Vector3(0, 5, 0)) * Vector3.RIGHT).is_equal_approx(Vector3(0, 1, 0)), "or to the hero")
	ok((Combat.faces({"facing": 2, "facing_at": 90.0}, asis, Vector3.ZERO) * Vector3.RIGHT).is_equal_approx(Vector3(0, 1, 0)), "or as the record's angle says")
	hero.free()

	print("the bars")
	var hud = load("res://viewer/hud.gd").new()
	var dialogs := preload("res://viewer/ui_dialog.gd")
	hud.size = Vector2(1920, 1080)
	hud.set_process(false)      # (only its tracker stands, built as setup() builds it)
	add_child(hud)
	hud.tracker = dialogs.new(s, dialogs.shared_reader(s))
	hud.tracker.linked = true
	for h in hud.TRACKER_HIDDEN:
		hud.tracker.hidden[h] = true
	hud.tracker_root = hud.tracker.build(hud.TRACKER)
	hud.add_child(hud.tracker_root)
	hud.set_quest("A", "B")
	await get_tree().process_frame
	var o = hud.quest_entry.find_child("objective_0", true, false)
	var stack = o.find_child("objectiveProgressBarStack", true, false)
	ok(stack is Control and not stack.visible, "an objective without bars shows none")
	# LE_DeathKnell_Drowned, phase 5: a count of 6 before one of 1
	var record = JSON.parse_string(s.record_json(522638))
	var phase := {}
	for p in record.arQuestPhases:
		if int(p.get("dwUID", -1)) == 5:
			phase = p
	ok(not phase.is_empty(), "the phase is found")
	var bars := QuestBars.of(phase, {120: 3}, 0.0, 30.0)
	print("    ", bars)
	ok(is_equal_approx(float(bars.get("first", -1.0)), 0.5) and not bars.get("blink", true), "three of six fill the first bar by half")
	ok(QuestBars.of(phase, {120: 6}, 0.0, 30.0).get("first") == 1.0, "six of six fill it")
	ok(QuestBars.of({"dwForegroundProgressBarSourceCallbackUID": 0xFFFFFFFF}, {}, 0.0, 30.0).is_empty(), "a phase that names none has none")
	var wait := {"tScriptMessageMap": {"eEventType": 14, "arEventFilters": [{"pMessageFilter": [{"flTime": 40.0}]}]}}
	ok(is_equal_approx(QuestBars.share(wait, 0, 10.0, 30.0), 0.25) and QuestBars.share(wait, 1, 50.0, 30.0) == 1.0, "a wait fills by the time")
	QuestBars.show(o, bars)
	hud._layout_tracker()
	await get_tree().process_frame
	QuestBars.show(o, bars)
	var full = stack.find_child("objectiveProgressForeground", true, false)
	var part = full.get_node_or_null("part")
	print("    the full part %s, its cut %s, pictures %d" % [full.size, part.size if part != null else "none", part.get_child_count() if part != null else -1])
	ok(stack.visible and full.size.x > 100.0 and part != null and is_equal_approx(part.size.x, full.size.x * 0.5) and part.get_child_count() > 0, "it is drawn to the half")
	ok(QuestBars.show(o, {}) and not stack.visible, "and goes when the next phase has none")
	print("check_place_more: %d passed, %d failed" % [_good, _bad])
	get_tree().quit(0 if _bad == 0 else 1)
