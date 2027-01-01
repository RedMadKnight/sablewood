extends SceneTree
## Check of a talk's staging by its effect group (docs/11_conversations.md CV10): made-up groups and people, two of the game's own.
##   godot --headless --path . --script res://viewer/checks/check_talk_staging.gd [-- <game dir> <definitions.json>]
const HERO := 47844
var passed := 0
var failed := 0
var Staging
var Runner


class Store extends RefCounted:
	var records := {}
	var words := {}
	func record_json(id: int) -> String:
		return JSON.stringify(records.get(id, null))
	func texts(id: int) -> Dictionary:
		return words.get(id, {})
	func text(_id: int, _label: String) -> String:
		return ""
	func sno_info(id: int) -> Dictionary:
		return {"name": "T%d" % id}
	func toc_entries(g: int) -> Array:
		return [{"id": 77, "name": "Conv_T900"}] if g == 14 else []
	func actor_animations(_a: int) -> Dictionary:
		return {}


class Folks extends Node:
	var actors: Array = []
	func _facts(actor: int) -> Dictionary:
		return {"speaker": actor % 100, "npc": true}
	func speaker_actor(speaker: int, _near := Vector3.INF) -> Dictionary:
		for a in actors:
			if int(a.actor) == speaker or int(a.actor) % 100 == speaker:
				return a
		return {}


class Hero extends Node3D:
	signal arrived
	signal interacted(a: Dictionary)
	var controlled := true
	var speed := 5.0
	var ambient = null
	var combat = null
	var talk_spots: Array = []
	var play_length := 20.0
	var looks := []
	func look_to(node, nearer: float, seconds: float, _within := 0.0, _o := {}, _easing := 3) -> void:
		looks.append([node, nearer, seconds, Time.get_ticks_msec()])


class Lens extends Node:
	var target := Vector3.ZERO
	var distance := 20.0
	var yaw := 0.0
	var pitch := 0.0
	var fov := 35.0
	var far := 200.0
	func _apply() -> void: pass


func ok(cond: bool, what: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
	print("  ok    " if cond else "  FAIL  ", what)


func ev(type: String, at: float, more: Dictionary) -> Dictionary:
	var d := {"__type": "TriggerEvent" + type, "tConditions": {"tDelay": at, "bMute": 0}}
	d.merge(more)
	return d


func line_set(node: int, speaker: int, next: int) -> Dictionary:
	var ref := {"sno": speaker, "name": "Player" if speaker == HERO else "S%d" % speaker}
	var shown := []
	for i in 3:
		shown.append({"flDisplayTime": [0.4, 0.4]})
	return {"__type": "ConversationLineSetNode", "dwNodeID": node, "dwNextNodeID": next, "snoSpeaker": ref, "flDurationAdjustment": 0.5,
		"arChildNodes": [{"__type": "ConversationLineNode", "dwNodeID": node + 100, "snoSpeaker": ref, "eSpeakerTarget": 0, "ePlayerClass": -1, "tDisplayTimes": shown}]}


func _initialize() -> void:
	create_timer(40.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	_run()


func _run() -> void:
	await process_frame
	var Lines = load("res://viewer/voice_lines.gd")
	Lines.finding = true
	Lines.language = 0
	Staging = load("res://viewer/talk_staging.gd")
	Runner = load("res://viewer/quest_runner.gd")
	var HeroBody = load("res://viewer/hero.gd")
	if Staging == null or Runner == null or not Runner.can_instantiate() or not HeroBody.can_instantiate():
		print("check_talk_staging: a script did not load")
		quit(2)
		return
	var c := {"eConvType": 3, "arRootNodes": [line_set(1, 11, 2), line_set(2, HERO, 3), line_set(3, 12, -1)]}
	var cam := {"sno": 5}
	var events := [
		ev("AddObject", 0, {"eAddType": 1, "dwID": 1001}),
		ev("AddObject", 0, {"eAddType": 3, "dwID": 1000, "snoname": {"sno": 111}}),
		ev("AddObject", 0, {"eAddType": 3, "dwID": 1002, "snoname": {"sno": 245}}),      # its own speaker is 45, not 12
		ev("PlayConversationLine", 0.3, {"dwConversationNodeID": 1, "dwActorID": 1000, "tDuration": 4.0}),
		ev("PlayConversationLine", 5.3, {"dwConversationNodeID": 2, "dwActorID": 1001, "tDuration": 2.0}),
		ev("PlayConversationLine", 8.5, {"dwConversationNodeID": 3, "dwActorID": 1002, "tDuration": 1.0}),
		ev("PlayConversationLine", 30.0, {"dwConversationNodeID": 9, "dwActorID": 1000, "tDuration": 1.0}),      # no such set
		ev("SetAudioState", 0, {"tAudioState": {"tGroup": {"uID": 500}, "tValue": {"uID": 60}}}),
		ev("CameraTransitionToObserver", 0, {"dwTargetID": 1000, "tDuration": 2.0, "snoObserver": cam}),
		ev("CameraTransitionToObserver", 4.3, {"dwTargetID": 1001, "tDuration": 1.5, "snoObserver": cam}),
		ev("CameraTransitionToObserver", 7.5, {"dwTargetID": 1002, "tDuration": 1.5, "snoObserver": cam, "flRadiusConstraint": 3}),
		ev("CameraTransitionToObserver", 9.5, {"dwTargetID": 0, "tDuration": 2.0, "snoObserver": null, "eTargetType": 2}),
		ev("ActorPlayAnimation", 5.1, {"dwActorID": 1001, "tDuration": 2.4, "snonameAnim": {"group": 29, "name": "AnimKey_Talk_Player"}}),
		ev("ActorPlayAnimation", 9.5, {"dwActorID": 1001, "tDuration": 1.0, "snonameAnim": null})]
	var g := {"ptEffects": [{"tMsgTriggeredEvents": {"ptTriggerEvent": events}}]}

	print("the group read")
	var s: Dictionary = Staging.read(g, c)
	ok(s.lines.keys() == [1, 2, 3], "the line sets the conversation has, not the one it has no more")
	ok(is_equal_approx(Staging.pause(s, 1, 2), 1.0) and is_equal_approx(Staging.pause(s, 2, 3), 1.2) and Staging.pause(s, 3, 1) < 0 and Staging.pause(s, 3, 9) < 0, "the pauses between them")
	ok(is_equal_approx(Staging.lead(s, 1), 0.3) and Staging.lead(s, 2) == 0.0, "the time before the first")
	ok(s.lines[2].shots.size() == 1 and is_equal_approx(s.lines[2].shots[0].off, -1.0) and int(s.lines[2].shots[0].to) == HERO, "a shot is kept by the line of whom it shows")
	ok(s.states == {500: 60} and s.lines[3].shots[0].within == 3.0 and s.lines[2].shots[0].within == 0.0, "the talk's audio state, and how near the camera has to come")
	ok(s.back == 2.0 and s.lines[2].clips.size() == 1, "the way back, and the hero's gesture without the one that names none")
	ok(Staging.stand_ins(s, c) == {11: 111, 12: 245}, "who says whose lines")
	var other: Dictionary = c.duplicate(true)
	other.arRootNodes[0] = line_set(1, HERO, 2)
	ok(not Staging.read(g, other).lines.has(1), "a set another now says is not taken by its number")
	ok(Staging.read(null, c).is_empty() and Staging.read({"ptEffects": null}, c).is_empty(), "no group, no staging")

	print("the talk played")
	var store := Store.new()
	store.records = {900: c, 77: g, 5: {"wvCameraOffsetVector": [0, 0, 20], "flCameraOffsetScalar": 0.75}}
	store.words[900] = {"Line1.A": "One.", "Line2.B": "Two.", "Line3.B": "Three."}
	var hero := Hero.new()
	root.add_child(hero)
	var folk := Folks.new()
	hero.add_child(folk)
	hero.ambient = folk
	for a in [[111, Vector3(3, 0, 0)], [245, Vector3(0, 4, 0)]]:
		var n := Node3D.new()
		folk.add_child(n)
		n.position = a[1]
		folk.actors.append({"actor": a[0], "node": n})
	var r = Runner.new()
	r.storage = store
	r.hero = hero
	root.add_child(r)
	var said := []
	r.said.connect(func(_k, _w, text, at): said.append([text, at, Time.get_ticks_msec()]))
	var states := []
	r.audio_state.connect(func(g, v): states.append([g, v, said.size()]))
	var voices := []
	r.line_voice.connect(func(c_, n, how): voices.append([c_, n, how.by, how.ear]))
	r._talk(900, "")
	for i in 400:
		if said.size() >= 4:
			break
		await create_timer(0.02).timeout
	ok(said.size() == 4 and is_same(said[0][1], folk.actors[0].node) and is_same(said[2][1], folk.actors[1].node), "the actor the group names says the lines of a speaker nobody has")
	if said.size() == 4 and hero.looks.size() == 4:
		ok(absf((said[1][2] - said[0][2]) * 0.001 - 1.4) < 0.15 and absf((said[2][2] - said[1][2]) * 0.001 - 1.6) < 0.15, "voice and the group's pause: %s" % str([said[1][2] - said[0][2], said[2][2] - said[1][2]]))
		ok(hero.looks[0][0] == folk.actors[0].node and hero.looks[1][0] == hero and hero.looks[2][0] == folk.actors[1].node and hero.looks[3][0] == null, "the camera goes to each as they speak, then back")
		ok(is_equal_approx(hero.looks[0][1], 0.75) and hero.looks[1][2] == 1.5 and hero.looks[3][2] == 2.0, "nearer by the observers, in the group's times")
		ok(absf((said[1][2] - hero.looks[1][3]) * 0.001 - 1.0) < 0.15 and hero.looks[0][3] < said[0][2], "a second before the line")
	else:
		ok(false, "four words and four shots: %d, %d" % [said.size(), hero.looks.size()])
	ok(r._stand_ins.is_empty(), "the talk over, nobody stands in")
	ok(states.size() == 2 and states[0] == [500, 60, 0] and states[1][1] == 0 and states[1][2] >= 3, "the audio state holds as long as the talk: %s" % str(states))
	ok(voices.size() == 3 and voices[0] == [900, 1, folk.actors[0].node, hero] and voices[1][2] == hero, "each voice comes from who speaks")
	r.queue_free()

	print("the hero's camera")
	var h = HeroBody.new()
	var lens := Lens.new()
	root.add_child(lens)
	h.camera = lens
	h.up = Transform3D.IDENTITY
	h.observe_anew({"id": 1, "length": 17.8, "turn": 0.0, "rise": 0.9, "look": Vector3(0, 0, 1), "fov": 0.61, "far": 200.0, "fog_start": 1.0, "fog_exponent": 1.0, "lag": 0.0, "follow": 1.0, "in": 1.2, "out": 1.5})
	h.look_offset = Vector3(0, 0, 1)
	h.position = Vector3(1, 1, 0)
	h._follow()
	var home := lens.target
	var man := Node3D.new()
	root.add_child(man)
	man.position = Vector3(5, 1, 0)
	h.look_to(man, 0.8, 0.2)
	h._follow()
	ok(lens.target.distance_to(home) < 0.5, "it sets out from the hero")
	await create_timer(0.7).timeout
	h._follow()
	ok(lens.target.is_equal_approx(Vector3(5, 1, 1)) and is_equal_approx(lens.distance, 16.0), "it is at the other, and nearer")
	lens.distance *= 0.5      # the wheel
	h.look_to(null, 1.0, 0.1)
	await create_timer(0.6).timeout
	h._follow()
	ok(lens.target.is_equal_approx(home) and is_equal_approx(lens.distance, 10.0) and h._shot.is_empty(), "back at the hero, with the player's own zoom")
	h.look_to(man, 1.0, 0.0, 3.0)
	h._follow()
	ok(lens.target.is_equal_approx(Vector3(2, 1, 1)), "only so far that it looks no more than 3 m past him: %s" % str(lens.target))
	h.look_to(null, 1.0, 0.0)
	h._follow()
	h.look_to(man, 0.8, 0.0)
	h._follow()
	ok(is_equal_approx(lens.distance, 8.0), "at once, where no time is given")
	man.free()
	h._follow()
	await create_timer(1.8).timeout
	h._follow()
	ok(lens.target.is_equal_approx(home) and is_equal_approx(lens.distance, 10.0), "who is gone is let go")
	h.free()

	var args := OS.get_cmdline_user_args()
	if args.size() >= 2:
		print("the game's records")
		Staging._named.clear()      # (the made-up ones)
		var real = ClassDB.instantiate("SwStorage")
		if real == null or not real.open(args[0]) or not real.load_definitions(args[1]):
			ok(false, "the game opens")
		else:
			var id := -1
			for x in real.toc_entries(12):
				if String(x.name) == "QST_Step_Lorath_KedBardu_05":
					id = int(x.id)
			var rec = JSON.parse_string(real.record_json(id))
			var t0 := Time.get_ticks_msec()
			var st: Dictionary = Staging.of(real, id, rec)
			print("  read in %d ms, the names of the groups with it" % (Time.get_ticks_msec() - t0))
			ok(st.lines.keys() == [16, 20, 22, 24] and int(st.lines[20].by) == HERO, "Lorath and the hero in Ked Bardu: four line sets")
			ok(st.lines[20].clips.size() == 1 and String(st.lines[20].clips[0].ref.name) == "AnimKey_Talk_Player", "the hero's gesture")
			ok(absf(Staging.pause(st, 16, 20) - 0.65) < 0.02 and absf(Staging.pause(st, 22, 24) - 1.0) < 0.02, "its pauses")
			var play: float = Staging.length_of(JSON.parse_string(real.record_json(1526)))
			ok(st.lengths.size() == 1 and absf(float(st.lengths.values()[0]) / play - 0.75 / 0.9) < 0.001, "the talk's camera stands at five sixths of the play camera's distance")
			t0 = Time.get_ticks_msec()
			Staging.of(real, id, rec)
			print("  again in %d ms" % (Time.get_ticks_msec() - t0))
	print("check_talk_staging: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
