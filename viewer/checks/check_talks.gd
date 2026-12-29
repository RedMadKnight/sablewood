# A check of the talks with people without a world: the gate by the quest's phase (talks.gd), the
# player's click on a person (quest_runner.gd _on_interacted), the list of talks (talk_ui.gd
# choose), the Talk clip while a person speaks, a bubble talk cut short by a newer one.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_talks.gd -- <game dir> <definitions.json>
#
# The people are stand-ins (a node and an animation player with "idle" and "talk"); the records
# are the game's. Every marker set with lists counts as loaded. A script error would leave it
# hanging: run it under `timeout`.
extends SceneTree

const QUEST := 449536            # the prologue's first quest: its phases open the people's lists
const MANY := "NPC_Frac_Prologue_Masha"    # a person with several talks of their own
const ONE := "NPC_Frac_Prologue_Tovri"     # a person with one

var failed := 0
var passed := 0
var s


class FakeHero extends Node3D:
	signal arrived
	signal interacted(a: Dictionary)
	var controlled := true
	var ambient = null
	var talk_spots: Array = []
	var combat = null


class FakeAmbient extends Node:
	var actors: Array = []
	var speakers := {}       # speaker sno -> actor entry
	func speaker_actor(speaker: int, _near := Vector3.INF) -> Dictionary:
		return speakers.get(speaker, {})


func ok(cond: bool, what: String) -> bool:
	if cond:
		passed += 1
		print("  ok    ", what)
	else:
		failed += 1
		print("  FAIL  ", what)
	return cond


func _initialize() -> void:
	# LIMIT: the check ends by itself whatever happens (an error before quit() left it running)
	create_timer(120.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("usage: -- <game dir> <definitions.json>")
		quit(2)
		return
	s = ClassDB.instantiate("SwStorage")
	if s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check_talks: cannot open the game: ", s.get_error() if s != null else "no native module")
		quit(1)
		return
	await _run()
	print("\ncheck_talks: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _person(actor: int, amb: FakeAmbient) -> Dictionary:
	var node := Node3D.new()
	root.add_child(node)
	var p := AnimationPlayer.new()
	node.add_child(p)
	var lib := AnimationLibrary.new()
	for n in ["idle", "talk"]:
		var an := Animation.new()
		an.length = 1.0
		an.loop_mode = Animation.LOOP_LINEAR
		lib.add_animation(n, an)
	p.add_animation_library("", lib)
	p.play("idle")
	var a := {"actor": actor, "node": node, "player": p}
	amb.actors.append(a)
	var r = JSON.parse_string(s.record_json(actor))
	for vo in (r.get("ptVOData", []) if r is Dictionary else []):
		if vo is Dictionary and vo.get("snoSpeaker") is Dictionary:
			amb.speakers[int(vo.snoSpeaker.sno)] = a
	return a


func _run() -> void:
	# scripts are loaded here, not preloaded: some name the autoload Game, which stands only now
	var Talks = load("res://viewer/talks.gd")
	var Runner = load("res://viewer/quest_runner.gd")
	var TalkUi = load("res://viewer/talk_ui.gd")
	load("res://viewer/voice_lines.gd").finding = true   # no worker read (the voice's language) beside this check's own reads
	var ids := {}
	for en in s.toc_entries(1):
		if String(en.name) in [MANY, ONE]:
			ids[String(en.name)] = int(en.id)
	if not ok(ids.size() == 2, "the two persons' actors are found"):
		return
	var talks = Talks.new(s)
	talks.start()
	var waited := 0
	while not talks.ready and waited < 600:
		await process_frame
		waited += 1
		if talks._thread != null and not talks._thread.is_alive():
			talks._thread.wait_to_finish()
			talks._thread = null
	if not ok(talks.ready, "the lists are read (%d lists)" % talks.lists.size()):
		return
	var all := []
	for k in talks.set_lists:
		all.append(int(k))
	talks.set_loaded(all)

	# 1. the gate: nothing at the quest's first phase, something at a later one
	var q = JSON.parse_string(s.record_json(QUEST))
	var open_at := -1
	var first := -1
	for ph in q.get("arQuestPhases", []):
		if first < 0:
			first = int(ph.dwUID)
		s.set_quest_progress({QUEST: [2, int(ph.dwUID)]})
		talks.refresh()
		if open_at < 0 and talks.of_actor(ids[MANY]).size() > 1 and talks.of_actor(ids[ONE]).size() == 1:
			open_at = int(ph.dwUID)
	s.set_quest_progress({QUEST: [2, first]})
	talks.refresh()
	ok(talks.of_actor(ids[MANY]).is_empty() and talks.of_actor(ids[ONE]).is_empty(), "at the first phase (%d) neither offers a talk" % first)
	if not ok(open_at >= 0, "a phase opens their lists (%d)" % open_at):
		return

	var hero := FakeHero.new()
	root.add_child(hero)
	var amb := FakeAmbient.new()
	root.add_child(amb)
	hero.ambient = amb
	var many := _person(ids[MANY], amb)
	var one := _person(ids[ONE], amb)
	(one.node as Node3D).position = Vector3(3, 0, 0)
	var runner = Runner.new()
	runner.storage = s
	runner.hero = hero
	runner.talks = talks
	root.add_child(runner)
	var got := {"choices": [], "said": []}
	runner.choices.connect(func(who, labels, convs): got.choices.append([who, labels, convs]))
	runner.said.connect(func(kind, who, text, at): got.said.append([kind, who, text, at]))

	# 2. the click before the gate opens: nothing
	runner._on_interacted(many)
	ok(got.choices.is_empty() and got.said.is_empty(), "a click on a person with no talk on offer does nothing")

	# 3. the click on a person with several: the list
	s.set_quest_progress({QUEST: [2, open_at]})
	talks.refresh()
	runner._on_interacted(many)
	if not ok(got.choices.size() == 1 and (got.choices[0][2] as Array).size() > 1, "a click on a person with several talks sends the list"):
		return
	var labels: Array = got.choices[0][1]
	var convs: Array = got.choices[0][2]
	var named := true
	for e in labels:
		named = named and String(e.text) != "" and not String(e.text).is_valid_int()
	ok(named, "every entry has a text: %s" % str(labels.map(func(e): return String(e.text).left(30))))
	ok(String(got.choices[0][0]) != "", "the list names the person: %s" % String(got.choices[0][0]))
	ok(got.said.is_empty() and hero.controlled, "nothing is said yet and the hero keeps control")

	# 4. the list on screen: a button per talk and one to leave; a press picks
	var ui = TalkUi.new()
	ui.size = Vector2(1600, 900)
	root.add_child(ui)
	var picked := []
	ui.choose(String(got.choices[0][0]), labels, func(i): picked.append(i))
	var buttons: Array = ui._choice.find_children("*", "Button", true, false) if ui.choice_open() else []
	ok(buttons.size() == labels.size() + 1, "the list has %d buttons for %d talks" % [buttons.size(), labels.size()])
	if buttons.size() > 1:
		(buttons[1] as Button).pressed.emit()
		await process_frame
		ok(picked == [1] and not ui.choice_open(), "a press picks that talk and closes the list")
	ui.choose("x", labels, func(i): picked.append(i))
	ui.choose("", [], Callable())
	ok(not ui.choice_open(), "an empty list closes the one open")

	# 5. the list closes when the hero leaves the person
	hero.position = Vector3(runner.CHOICE_LEAVES + 2.0, 0, 0)
	await process_frame
	await process_frame
	ok(got.choices.size() == 2 and (got.choices[1][1] as Array).is_empty(), "the list is taken back when the hero walks away")
	hero.position = Vector3.ZERO

	# 6. the pick: the talk runs by its kind; the person plays "talk" while speaking
	var conv := int(convs[1])
	var kind := int((JSON.parse_string(s.record_json(conv)) as Dictionary).get("eConvType", 0))
	runner.pick(conv)
	for i in 600:      # its words are read by the worker
		if not got.said.is_empty():
			break
		await process_frame
	ok(got.said.size() == 1 and int(got.said[0][0]) == kind, "the picked talk says its first line (kind %d): %s" % [kind, String(got.said[0][2] if not got.said.is_empty() else "").left(50)])
	var panel: bool = kind in Talks.PANEL_KINDS
	ok(runner.talking == panel and hero.controlled == (not panel), "kind %d: %s" % [kind, "the hero is held" if panel else "the hero keeps control"])
	var speaker = got.said[0][3] if not got.said.is_empty() else null
	var spoke: Dictionary = many if speaker == many.node else {}
	if ok(not spoke.is_empty() or speaker == hero, "the line is placed at its speaker"):
		if not spoke.is_empty():
			ok((spoke.player as AnimationPlayer).assigned_animation == "talk", "the speaking person plays the Talk clip")

	# 7. a click on the person with one talk: it starts at once, and cuts the bubble talk short
	var before: int = got.said.size()
	var one_conv: int = talks.of_actor(ids[ONE])[0]
	runner._on_interacted(one)
	for i in 600:
		if got.said.size() > before:
			break
		await process_frame
	ok(got.said.size() == before + 1 and got.choices.size() == 2, "a click on a person with one talk starts it at once")
	if not panel:
		var t0 := Time.get_ticks_msec()
		while runner.talked.has(conv) and Time.get_ticks_msec() - t0 < 20000:
			await process_frame
		ok(not runner.talked.has(conv) and not runner.heard.has(conv), "the talk cut short does not count as had")
	# to its end: heard, the person back in "idle"
	var t1 := Time.get_ticks_msec()
	while not runner.heard.has(one_conv) and Time.get_ticks_msec() - t1 < 90000:
		await process_frame
	ok(runner.heard.has(one_conv), "the talk had to its end is kept as heard")
	await create_timer(0.5).timeout
	ok((one.player as AnimationPlayer).assigned_animation == "idle", "the person stands as before after speaking")
	ok(not got.said.is_empty() and String(got.said[-1][2]) == "", "the end of the talk is told to the screen")
	# the list again: the talk heard is marked
	runner._on_interacted(many)
	ok(got.choices.size() == 3, "the list comes again")
