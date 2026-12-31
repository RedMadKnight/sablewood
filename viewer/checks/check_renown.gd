# A check of viewer/renown.gd on the game's records, its save and its window (ui_renown.gd).
#
#   Godot --headless --path <repo> res://viewer/checks/check_renown.tscn -- <game dir> <definitions.json>
extends Node

const Renown = preload("res://viewer/renown.gd")
const GameText = preload("res://viewer/game_text.gd")

var passed := 0
var failed := 0


func _say(good: bool, what: String) -> void:
	if good:
		passed += 1
	else:
		failed += 1
	print("check: %s: %s" % ["ok" if good else "FAIL", what])


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check: FAIL: the game cannot be opened")
		get_tree().quit(2)
		return
	s.set_locale("plpl")
	Game.storage = s
	var r := Renown.new()
	r.take(Renown.read(s))
	_say(r.regions.size() == 7 and r.regions.all(func(z): return z.key != "" and z.tiers.size() == 5 and z.title != z.key or z.key in ["Scosglen", "Hawezar", "Nahantu", "Skovos"]),
		"the regions: %s" % str(r.regions.map(func(z): return z.title)))
	for i in r.regions.size():
		var all := 0
		for k in Renown.ORDER:
			all += r.count(i, k).y * int(r.worth[k])
		_say(all >= r.most(i), "%s: %d renown to be had, %d asked for" % [r.regions[i].key, all, r.most(i)])
	var tiers: Array = r.regions[0].tiers
	_say(tiers.map(func(t): return t.at) == [200, 500, 850, 1250, 1700] and tiers.map(func(t): return t.gold).max() == tiers[4].gold, "the rewards: %s" % str(tiers.map(func(t): return [t.at, t.gold, t.given])))
	_say(tiers.all(func(t): return t.words.size() == 2 and not GameText.plain(t.words[0]).contains("{")), "their words: %s" % str(tiers.map(func(t): return GameText.plain(t.words[0]))))

	# every altar of the regions stands somewhere
	var placed := {}
	for w in r.altars:
		for a in r.altars[w]:
			placed[a.id] = [w, a]
	var asked := 0
	var found := 0
	for z in r.regions:
		for id in z.lists.caches:
			asked += 1
			found += int(placed.has(id))
	_say(found == asked, "%d of %d altars have their place" % [found, asked])
	var one: String = r.regions[0].lists.caches.keys()[0]
	var a: Dictionary = placed[one][1]
	_say(r.altar_at(placed[one][0], a.actor, a.at + Vector3(0.5, 0, 0), 3.0) == one and r.altar_at(placed[one][0], a.actor, a.at + Vector3(0, 0, 90), 3.0) == "", "an altar is known by its place")
	_say(r.mark("caches", one).points == 10 and r.mark("caches", one).is_empty() and r.points(0) == 10, "it counts once")

	# a quest ends a stronghold, another a dungeon
	var camp := int(r.regions[0].lists.camps.keys()[0])
	_say(r.quest_done(camp).get("kind") == "camps" and r.points(0) == 110, "a stronghold: %d" % r.points(0))
	var quest := 0
	for q in r.dungeon_of:
		if r.regions[0].lists.dungeons.has(str(r.dungeon_of[q])):
			quest = q
	_say(r.quest_done(quest).get("kind") == "dungeons" and r.points(0) == 150, "a dungeon by its quest: %d" % r.points(0))
	# where he stands: a level area's fog of war
	var fog := Renown.fog_of(s, 486744)
	_say(r.mark("areas", fog).get("kind") == "areas", "Cerrigar's area uncovers %d" % fog)
	_say(not r.can_claim(0, 0) and r.claim(0, 0).is_empty(), "nothing to take at %d" % r.points(0))
	for q in r.regions[0].lists.quests.keys().slice(0, 30):
		r.quest_done(int(q))
	_say(r.can_claim(0, 0) and not r.claim(0, 0).is_empty() and r.claim(0, 0).is_empty() and r.given(Renown.SKILL_POINT) == 1, "the first reward is a skill point, once")
	for t in 5:
		r.claim(0, t)
	print("  at %d renown: %d skill points, %d paragon points, %d obols" % [r.points(0), r.given(1), r.given(4), r.given(6)])
	var d := Renown.new()
	d.from_save(JSON.parse_string(JSON.stringify(r.to_save())))
	_say(d.given(1) == r.given(1) and d.given(4) == r.given(4) and d.tracked.size() == r.tracked.size(), "the save gives the points before the records are read")
	d.take(Renown.read(s))
	_say(d.points(0) == r.points(0) and d.is_taken(0, 0), "and the renown after")

	var ui = ClassDB.instantiate("SwUi")
	if ui != null and ui.build_frames(s) != null:
		get_window().size = Vector2i(1920, 1200)
		var w = load("res://viewer/ui_renown.gd").new()
		add_child(w)
		w.size = Vector2(1920, 1200)
		w.setup(s, ui, r)
		var t0 := Time.get_ticks_msec()
		w.open()
		_say(w.is_open() and w._kinds.size() == 6, "the window: tiles %s, %d ms" % [str(w._kinds), Time.get_ticks_msec() - t0])
		var inside := true
		for n in ["Rewards_1", "Rewards_5", "Overlay_Icons_1", "Overlay_Icons_6", "Overlay_Close"]:
			inside = inside and Rect2(0, 0, 1920, 1200).encloses(w._at(n).get_global_rect())
		_say(inside, "all of it is on the screen: %s" % w._at("Region_Overlay").get_global_rect())
		var tabs := 0
		for z in r.regions:
			tabs += int(w._at("Region_" + z.key) is BaseButton)
		_say(tabs == 7, "%d tabs" % tabs)
		_say(w._fill_image("Renown_ProgressBar") > 0, "the bar's picture")
		var b = w._at("Rewards_1").find_child("Claim_Button", true, false)
		w.at = 5
		for q in r.regions[5].lists.dungeons:
			r.mark("dungeons", int(q))
		w._fill()
		var before := r.given(1)
		_say(b.visible and r.can_claim(5, 0), "Nahantu's first reward can be taken")
		b.pressed.emit()
		_say(r.given(1) == before + 1, "its button gives it")
	print("check_renown: %d ok, %d failed" % [passed, failed])
	get_tree().quit(1 if failed > 0 else 0)

