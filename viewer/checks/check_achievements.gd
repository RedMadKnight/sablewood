# A check of viewer/achievements.gd on the game's own records: the tree, how criteria count, attempts, what a deed earns, the save,
# and the window (ui_achievements.gd) built and filled.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_achievements.gd -- <game dir> <definitions.json>
extends SceneTree

const Achievements = preload("res://viewer/achievements.gd")

var passed := 0
var failed := 0
var now := [0.0]


func _say(good: bool, what: String) -> void:
	if good:
		passed += 1
	else:
		failed += 1
	print("check: %s: %s" % ["ok" if good else "FAIL", what])


func _new(d: Dictionary) -> Achievements:
	var a := Achievements.new()
	a.take(d)
	a.clock = func(): return now[0]
	return a


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check: FAIL: the game cannot be opened")
		quit(2)
		return
	s.set_locale("plpl")
	var d := Achievements.read(s)
	var a := _new(d)
	var id := {}
	for i in a.all:
		id[a.all[i].name] = i
	_say(a.all.size() > 1500 and a.tree.size() == 17, "%d achievements, %d categories" % [a.all.size(), a.tree.size()])
	_say(a.tree.all(func(c): return String(c.name) != ""), "each category has a name")
	_say(a.points().x == 0 and a.points().y > 1000, "points: %s" % a.points())

	# one criterion, a class
	a.hear("level", {"level": 70}, {"class": 169776})
	var every: int = id.Challenge_II_EveryClassMaxLevel
	_say(a.progress(every).done == 1 and a.progress(every).need == 5, "level 70 with one class: %s" % str(a.progress(every)).left(120))
	a.hear("level", {"level": 70}, {"class": 169776})
	_say(a.progress(every).done == 1, "the same class again adds nothing")
	for c in [131966, 199277, 199275, 131965]:
		a.hear("level", {"level": 70}, {"class": c})
	_say(a.when.has(every), "with the five classes it is earned")

	# one count of several criteria
	a = _new(d)
	var three: Dictionary = a.all[id.Console_PS_DemonFallenGoatmen]
	for c in three.crits:
		for i in 222:
			a.post(int(c.advance.id), {"op": int(c.advance.operand)})
	_say(a.when.has(id.Console_PS_DemonFallenGoatmen), "222 of each of three kinds fill a count of 666: %s" % str(a.progress(id.Console_PS_DemonFallenGoatmen)).left(90))

	# an attempt: gold within 30 s
	a = _new(d)
	var gold: int = id.Challenge_II_PickupGold
	a.hear("gained", {"currency": 0, "amount": 1000})
	_say(a.progress(gold).done == 1000, "gold counts from the first pick: %s" % str(a.progress(gold)).left(60))
	now[0] = 31000.0
	a.hear("gained", {"currency": 0, "amount": 600})
	_say(not a.when.has(gold) and a.progress(gold).done == 600, "after 30 s the count begins anew: %d" % a.progress(gold).done)
	_say(not a.to_save().have.has(str(gold)), "a running attempt is not saved")
	now[0] = 40000.0
	a.hear("gained", {"currency": 0, "amount": 900})
	_say(a.when.has(gold), "1500 within 30 s earn it")
	_say((a.all[gold].rewards as Array).any(func(w): return w.kind == "title" and String(w.name) != ""), "its reward: %s" % str(a.all[gold].rewards).left(140))

	# helpers: salvaging, through achievements that stand in no list
	a = _new(d)
	var salv: int = id.Crafting_I_Salvage
	for q in [0, 1, 3]:
		a.hear("did_salvage", {"sno": 5, "iql": q})
	_say(a.progress(salv).done == 3 and not a.when.has(salv), "three qualities salvaged: %s" % str(a.progress(salv)).left(200))
	a.hear("did_salvage", {"sno": 5, "iql": 5})
	_say(a.when.has(salv), "the fourth earns it")

	# the quest event named after a quest
	a = _new(d)
	a.hear("quest_done", {"quest": 1, "name": "QST_Craft_Runewords"})
	_say(a.when.has(id.Hidden_Achiev_QST_Craft_Runewords), "a scripted event named after a quest comes with its end")
	_say(not a.shown(id.Hidden_Achiev_QST_Craft_Runewords), "it is a mark of the game's own and is not listed")

	a._earn(id.X2_Hidden_UnluckyCouncil)
	_say(a.shown(id.X2_Hidden_UnluckyCouncil), "a surprise is listed once earned")

	# a dungeon, zones, a region without conditions
	a = _new(d)
	_say(not a.dungeons.is_empty() and a.zone_of_area.size() > 500, "%d dungeons, %d areas with a zone" % [a.dungeons.size(), a.zone_of_area.size()])
	for z in 5:
		a.hear("zone", {"name": "x"}, {"zone": z})
	_say(a.when.has(id.OpenWorld_I_VisitEachZone), "the five zones visited")
	_say(not a.when.has(id.Challenge_III_EchoOfLilith_Hidden), "a region event that says nothing earns nothing")

	# what is not known does not count
	var fishy := a.untold()
	_say(not fishy.is_empty() and not fishy.has(gold) and not fishy.has(salv), "%d achievements ask what this game does not tell" % fishy.size())

	# the save
	a.hear("killed", {"actor": 1, "family": 137143, "rarity": 0, "by": {}})
	var kept = JSON.parse_string(JSON.stringify(a.to_save()))
	var b := _new(d)
	b.from_save(kept)
	_say(b.when == a.when and b.to_save() == a.to_save(), "the save gives back what it took: %d earned, %d begun" % [b.when.size(), b.have.size()])

	# the window
	var ui = ClassDB.instantiate("SwUi")
	if ui != null and ui.build_frames(s) != null:
		var w = load("res://viewer/ui_achievements.gd").new()
		root.add_child(w)
		w.setup(s, ui, b)
		w.size = Vector2(1920, 1200)
		w.open()
		_say(w.is_open() and w._left.get_child_count() > 10, "the window: %d folders" % w._left.get_child_count())
		_say(w._recent.get_child_count() > 0, "the summary lists %d earned" % w._recent.get_child_count())
		w.part = Vector2i(0, 0)
		w._fill()
		_say(w._list.get_child_count() == 45, "the first category lists %d" % w._list.get_child_count())
		var row = w._list.get_child(0)
		_say(row.custom_minimum_size.y > 100, "a row is %s, its name %s" % [row.custom_minimum_size, row.find_child("Achievement_Name", true, false).text])
		w.filter = 1
		w._fill()
		_say(w._list.get_child_count() < 45, "the filter leaves %d" % w._list.get_child_count())
		w.queue_free()
	print("check_achievements: %d ok, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
