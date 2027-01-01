extends SceneTree
## Check of the fields of a conversation that tell which lines are said, how they sound and who looks at whom: made-up records, then the game's.
##   godot --headless --path . --script res://viewer/checks/check_talk_fields.gd [-- <game dir> <definitions.json>]
var passed := 0
var failed := 0
var Lines
var Sound
var Look
var Conditions


class Store extends RefCounted:
	var records := {}
	var words := {}
	func record_json(id: int) -> String:
		return JSON.stringify(records.get(id, null))
	func texts(id: int) -> Dictionary:
		return words.get(id, {})


class Folks extends Node:
	var actors: Array = []
	func _facts(actor: int) -> Dictionary:
		return {"speaker": actor}
	func speaker_actor(speaker: int, _near := Vector3.INF) -> Dictionary:
		for a in actors:
			if int(a.actor) == speaker:
				return a
		return {}


class Hero extends Node3D:
	var ambient = null


func ok(cond: bool, what: String) -> void:
	passed += 1 if cond else 0
	failed += 0 if cond else 1
	print("  ok    " if cond else "  FAIL  ", what)


func line_set(node: int, speaker: int, kids: Array, more := {}) -> Dictionary:
	return {"__type": "ConversationLineSetNode", "dwNodeID": node, "dwNextNodeID": -1, "snoSpeaker": {"sno": speaker, "name": "S%d" % speaker}, "arChildNodes": kids}.merged(more)


func _initialize() -> void:
	create_timer(55.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	_run()


func _run() -> void:
	await process_frame
	Lines = load("res://viewer/talk_lines.gd")
	Sound = load("res://viewer/talk_sound.gd")
	Look = load("res://viewer/talk_look.gd")
	Conditions = load("res://viewer/quest_conditions.gd")
	var Runner = load("res://viewer/quest_runner.gd")
	if not Lines.can_instantiate() or not Sound.can_instantiate() or not Look.can_instantiate() or not Runner.can_instantiate():
		print("check_talk_fields: a script did not load")
		quit(2)
		return
	_canned()
	_conditions(Runner)
	_loudness()
	await _heads()
	var args := OS.get_cmdline_user_args()
	if args.size() >= 2:
		var real = ClassDB.instantiate("SwStorage")
		if real == null or not real.open(args[0]) or not real.load_definitions(args[1]):
			ok(false, "the game opens")
		else:
			_of_the_game(real)
	print("check_talk_fields: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _canned() -> void:
	print("canned lines")
	var st := Store.new()
	var line := func(id): return {"__type": "ConversationLineNode", "dwNodeID": id, "tDisplayTimes": []}
	st.records[50] = {"arRootNodes": [line_set(6, 90, [line.call(7)]), {"__type": "ConversationSpeakerSwitchNode", "dwNodeID": 20, "arChildNodes": [
		{"__type": "ConversationSpeakerCaseNode", "dwNodeID": 21, "snoSpeaker": {"sno": 90}, "arChildNodes": [line_set(22, 90, [line.call(23)])]},
		{"__type": "ConversationSpeakerCaseNode", "dwNodeID": 24, "snoSpeaker": {"sno": 11}, "arChildNodes": [line_set(25, 11, [line.call(26)])]}]}]}
	st.words[50] = {"Line6.a": "Thanks.", "Line6.a.F": "Thanks, she says.", "Line25.b": "Mine.", "Line22.c": "Not mine."}
	var canned := func(id, what): return {"__type": "ConversationCannedNode", "dwNodeID": id, "snoCannedConversation": {"sno": 50}, "dwCannedNodeID": what}
	var c := {"arRootNodes": [line_set(1, 11, [canned.call(2, 6)], {"flDurationAdjustment": 0.5}), line_set(3, 11, [canned.call(4, 20)]), line_set(5, 11, [canned.call(8, 7)]),
		line_set(9, 11, [canned.call(10, 99)]), line_set(12, 11, [line.call(13)])]}
	var before := JSON.stringify(c)
	var got: Array = Lines.ready(st, c, {"Line12.z": "Own."})
	var roots: Array = got[0].arRootNodes
	ok(got[1].get("Line1.a") == "Thanks." and got[1].get("Line1.a.F") == "Thanks, she says." and got[1].get("Line12.z") == "Own.", "the other conversation's words stand under the set's own number")
	ok(roots[0]._from == {"conv": 50, "node": 6} and int(roots[0].arChildNodes[0].dwNodeID) == 7 and int(roots[0].snoSpeaker.sno) == 11 and roots[0].flDurationAdjustment == 0.5, "its voice from there, speaker and pause its own")
	ok(roots[1]._from.node == 25 and got[1].get("Line3.b") == "Mine.", "of a switch the speaker's own case")
	ok(roots[2]._from.node == 6, "a line stands for the set it is in")
	ok(not roots[3].has("_from") and not roots[4].has("_from"), "what is not there, and a set of its own words, stay as they were")
	ok(JSON.stringify(c) == before, "the record given is not changed")


func _conditions(Runner) -> void:
	print("conditions, weights, sounds")
	var root_of := func(n): return [n]
	Conditions._trees[701] = root_of.call({"__type": "QuestSubcondition", "bNegate": 0, "snoQuest": {"sno": 5}, "eState": 3, "nStepUID": -1})
	Conditions._trees[702] = root_of.call({"__type": "PlayerVariableStringSubcondition", "bNegate": 0})
	Conditions._trees[703] = root_of.call({"__type": "AnyLogicSubcondition", "bNegate": 0, "arConditions": [{"__type": "PlayerVariableStringSubcondition", "bNegate": 0}, {"__type": "PlayerVariableIsSetSubcondition", "bNegate": 1}]})
	Conditions._trees[704] = root_of.call({"__type": "GameVariableValueSubcondition", "bNegate": 0, "eComparisonOp": 0, "nValue": 0})
	var asks := func(id, other := 0): return line_set(1, 11, [], {"snoCondition": {"sno": id}, "unk_d8bf9e4": other})
	var done := {"progress": {5: [3, -1]}}
	ok(Lines.said_now(asks.call(701), done) and not Lines.said_now(asks.call(701, 1), done) and not Lines.said_now(asks.call(701), {"progress": {}}) and Lines.said_now(asks.call(701, 1), {"progress": {}}), "one line before, the other after")
	ok(not Lines.said_now(asks.call(702)) and Lines.said_now(asks.call(703)) and Lines.said_now(asks.call(704)), "with no variable set the line for none is said")
	ok(Conditions.holds(702, {}) == null and Conditions.holds(704, {}) == null, "a callback's own variables stay not known")
	ok(Lines.said_now({"unk_d8bf9e4": 1}) and Lines.said_now(asks.call(799)), "the flag alone says nothing, nor a condition not read")
	var pick := func(id, weight, kids): return {"__type": "ConversationRandomSelectionNode", "dwNodeID": id, "dwWeight": weight, "arChildNodes": kids}
	var choice := {"__type": "ConversationRandomChoiceNode", "arChildNodes": [pick.call(1, 0, [line_set(11, 1, [])]), pick.call(2, 100, [line_set(12, 1, [])]), pick.call(3, 300, [line_set(13, 1, [])]), pick.call(4, 100, [asks.call(702)])]}
	var had := {}
	for i in 4000:
		var id := int(Lines.draw(choice).dwNodeID)
		had[id] = int(had.get(id, 0)) + 1
	ok(not had.has(1) and not had.has(4) and absf(float(had[3]) / float(had[2]) - 3.0) < 0.6, "never weight 0 nor what may not be said, the rest by weight: %s" % str(had))
	ok(not Lines.draw({"arChildNodes": [pick.call(4, 100, [asks.call(702)])]}).is_empty(), "where none may be said, any")
	var r = Runner.new()
	ok(r._lines(choice).size() == 1 and r._lines(asks.call(702)).is_empty(), "the runner says them so")
	var cases := {"__type": "ConversationSpeakerSwitchNode", "arChildNodes": [{"__type": "ConversationSpeakerCaseNode", "snoSpeaker": {"sno": 1}, "arChildNodes": [line_set(21, 1, [])]},
		{"__type": "ConversationSpeakerCaseNode", "snoSpeaker": {"sno": 2}, "arChildNodes": [line_set(22, 2, [])]}]}
	ok(r._lines(cases).is_empty(), "a switch none of whose speakers is here says nothing")
	var hero := Hero.new()
	var folk := Folks.new()
	root.add_child(hero)
	hero.add_child(folk)
	hero.ambient = folk
	var man := Node3D.new()
	hero.add_child(man)
	folk.actors = [{"actor": 2, "node": man}]
	r.hero = hero
	var said: Array = r._lines(cases)
	ok(said.size() == 1 and int(said[0].dwNodeID) == 22, "else the one who is")
	hero.free()
	r.free()
	ok(Lines.effect(line_set(1, 2, [{"fIsSFX": 1, "snoSoundOverride": {"sno": 9}, "flSoundEffectDuration": 1.5}])) == {"sound": 9, "long": 1.5} and Lines.effect(line_set(1, 2, [{"fIsSFX": 0}])).is_empty(), "a sound in place of words")


func _loudness() -> void:
	print("loudness")
	var curve := [[0.0, 1.0, 9], [8.0, 1.0, 7], [17.5, 0.66, 4], [30.0, 0.0, 4]]
	ok(Sound.loudness(curve, 0.0) == 1.0 and Sound.loudness(curve, 7.9) == 1.0 and is_equal_approx(Sound.loudness(curve, 17.5), 0.66) and absf(Sound.loudness(curve, 23.75) - 0.33) < 0.001 and Sound.loudness(curve, 99.0) == 0.0 and Sound.loudness([], 99.0) == 1.0, "by the curve, and everywhere without one")
	var ends := true
	for shape in 10:
		ends = ends and absf(Sound._shaped(0.0, shape)) < 0.001 and (shape == 9 or absf(Sound._shaped(1.0, shape) - 1.0) < 0.001)
	ok(ends, "every shape goes from one point to the next")
	var init := {"parent": {1: 2, 2: 3, 3: 0}, "by_bus": {2: {"db": -3.0, "out": 1.0, "in": 2.0}, 3: {"db": -6.0, "out": 1.0, "in": 2.0}}, "bodies": {}}
	ok(Sound.gives_way(init, 1).db == -6.0 and Sound.gives_way(init, 77).db == 0.0, "the most any bus over it asks")
	var b := PackedByteArray()
	b.resize(3 + 6 + 12 + 6)
	b.encode_u32(3, 500)
	b.encode_u8(8, 2)
	b.encode_u32(9, 60)
	b.encode_u16(13, 1)
	b.encode_u16(15, 4)
	b.encode_float(17, -6.0)
	b.encode_u32(21, 61)
	init.bodies[2] = b
	ok(Sound.state_db(init, 1, {500: 60}) == -6.0 and Sound.state_db(init, 1, {500: 61}) == 0.0 and Sound.state_db(init, 1, {500: 0}) == 0.0 and Sound.state_db(init, 3, {500: 60}) == 0.0, "a bus is lower in a state, and with it those under it")


func _person(at: Vector3) -> Node3D:
	var n := Node3D.new()
	var skel := Skeleton3D.new()
	skel.name = "S"
	n.add_child(skel)
	for e in [["root", -1, 0.0], ["chest", 0, 1.2], ["head", 1, 0.4]]:
		var b := skel.add_bone(e[0])
		if int(e[1]) >= 0:
			skel.set_bone_parent(b, e[1])
		skel.set_bone_rest(b, Transform3D(Basis.IDENTITY, Vector3(0, 0, e[2])))
		skel.reset_bone_pose(b)
	root.add_child(n)
	n.position = at
	return n


# Where the head is turned, radians: asked while the modifiers' pose stands.
func _head(n: Node3D) -> float:
	var skel := n.get_node("S") as Skeleton3D
	var got := [0.0]
	var see := func(): got[0] = atan2(skel.get_bone_global_pose(2).basis.x.y, skel.get_bone_global_pose(2).basis.x.x)
	skel.skeleton_updated.connect(see)
	await process_frame
	await process_frame
	skel.skeleton_updated.disconnect(see)
	return got[0]


func _heads() -> void:
	print("heads")
	var limit := deg_to_rad(45)
	var record := {"tStructure": {"ptBoneData": [{"tLookAtData": {"flRange": 8, "tHardpointLinkLookAtTarget": {"tInfo": {"dwHash": 1}}, "arBones": [
		{"tHardpointLookAt": {"tInfo": {"dwHash": 2}}, "aYawMin": -limit, "aYawMax": limit, "aPitchMin": -1, "aPitchMax": 1, "aPitchOffset": 0, "aSpeed": 20.0, "bYawOnly": 1, "flDelay": 0},
		{"tHardpointLookAt": {"tInfo": {"dwHash": 3}}, "aYawMin": -0.2, "aYawMax": 0.2, "aPitchMin": 0, "aPitchMax": 0, "aPitchOffset": 0, "aSpeed": 20.0, "bYawOnly": 1, "flDelay": 0}]}}]}}
	var bone := func(name, z): return {"name": name, "parent": -1, "position": Vector3(0, 0, z), "rotation": Quaternion.IDENTITY}
	var info := {"skeleton": [bone.call("root", 0.0), bone.call("chest", 1.2), bone.call("head", 1.6)], "hardpoints": [
		{"hash": 1, "bone": "head", "position": Vector3(0, 0, 1.7)}, {"hash": 2, "bone": "head", "position": Vector3(0.1, 0, 1.7)}, {"hash": 3, "bone": "chest", "position": Vector3(0.1, 0, 1.3)}]}
	var of: Dictionary = Look.read_model(record, info)
	ok(of.bones.size() == 2 and of.bones[0].bone == "chest" and is_equal_approx(of.high, 1.7) and (of.bones[1].at as Vector3).is_equal_approx(Vector3(0.1, 0, 0.1)), "the chest before the head, the hardpoints in their bones")
	ok(Look.read_model({"tStructure": {"ptBoneData": [{"tLookAtData": {"flRange": 0, "arBones": []}}]}}, info).is_empty() and Look.read_model(null, {}).is_empty(), "a model that turns no head")
	var a := _person(Vector3.ZERO)
	var b := _person(Vector3(3, 1.5, 0))
	ok(not Look.look(a, {}, b), "and is not turned")
	ok(Look.look(a, of, b, 1.7), "one looks at another")
	await create_timer(0.4).timeout
	var at: float = await _head(a)
	ok(absf(at - atan2(1.5, 2.9)) < 0.05, "his head is at the other: %.2f of %.2f" % [at, atan2(1.5, 2.9)])
	b.position = Vector3(-1, 3, 0)
	await create_timer(0.4).timeout
	at = await _head(a)
	ok(absf(at - limit - 0.2) < 0.02, "no farther than chest and head go: %.2f" % at)
	a.rotation.z = PI / 2
	await create_timer(0.4).timeout
	at = await _head(a)
	ok(at > 0.1 and at < 0.5, "measured from where the body faces: %.2f" % at)
	b.position = Vector3(0, 20, 0)
	a.rotation.z = 0.3
	await create_timer(0.4).timeout
	ok(absf(await _head(a)) < 0.01, "nobody farther than the record's range")
	b.position = Vector3(3, 1.5, 0)
	await create_timer(0.3).timeout
	Look.look(a, {}, null)
	await create_timer(0.4).timeout
	var m = a.get_node("S").get_node(Look.NAME)
	ok(not m.active and absf((a.get_node("S") as Skeleton3D).get_bone_global_pose(2).basis.x.y) < 0.01, "let go, the head goes back and the skeleton rests")
	Look.look(a, of, b, 1.7)
	b.free()
	await create_timer(0.4).timeout
	ok(not m.active, "one who is gone is let go")
	a.free()


func _sets(nodes: Array) -> Array:
	var out := []
	for n in nodes:
		out.append_array([n] if String(n.__type) == Lines.SET else _sets(n.get("arChildNodes", [])))
	return out


func _of_the_game(st) -> void:
	print("the game's records")
	var ids := {}
	for x in st.toc_entries(12):
		ids[String(x.name)] = int(x.id)
	var conv: int = ids.CAMP_Step_Cannibal_Prnr_RnAw
	var got: Array = Lines.ready(st, JSON.parse_string(st.record_json(conv)), st.texts(conv))
	var said: Array = _sets(got[0].arRootNodes).filter(func(n): return n.has("_from") and (got[1] as Dictionary).keys().any(func(k): return String(k).begins_with("Line%d." % int(n.dwNodeID))))
	ok(said.size() >= 2, "a prisoner set free has words: %d sets" % said.size())
	var Voice = load("res://viewer/voice_lines.gd")
	ok(said.size() > 0 and int(Voice.index(st, int(said[0]._from.conv)).bank) > 0, "and a voice")
	conv = ids.Frac_Prologue_Kyov_Lorath_01
	got = Lines.ready(st, JSON.parse_string(st.record_json(conv)), st.texts(conv))
	var of := (got[0].arRootNodes as Array).filter(func(n): return int(n.dwNodeID) in [19, 21, 23, 25, 27] and Lines.said_now(n, {"progress": {}}))
	ok(of.size() == 1 and int(of[0].dwNodeID) == 27, "Lorath answers a choice that was not made with one line, not five")
	var talk: int = Sound.of_line(st, -1, 3, false)
	var chatter: int = Sound.of_line(st, -1, 0, false)
	var nowhere: int = Sound.of_line(st, -1, 5, false)
	ok([talk, chatter, nowhere, Sound.of_line(st, -1, 5, true), Sound.of_line(st, 7, 3, false)] == [1388006, 1388028, 1388033, 531890, 7], "each kind's own sound, a journal's, a line's own")
	ok((Sound.facts(st, talk).curve as Array).is_empty() and Sound.loudness(Sound.facts(st, chatter).curve, 8.0) == 1.0 and Sound.loudness(Sound.facts(st, chatter).curve, 30.0) == 0.0, "a talk is heard everywhere, chatter 30 m away")
	var init: Dictionary = Voice.duck(st)
	ok(Sound.gives_way(init, Sound.facts(st, talk).bus).db == 0.0 and is_equal_approx(Sound.gives_way(init, Sound.facts(st, nowhere).bus).db, -6.0), "the music gives way to a voice out of nowhere, not to a talk")
	ok(is_equal_approx(Sound.state_db(init, 3947105068, {3733891734: 907456797}), -6.0) and Sound.state_db(init, Voice.fnv1("music"), {3733891734: 907456797}) == 0.0, "the placed sounds are 6 dB lower in a talk, the music is not")
	for actor in [446500, 176832]:
		var l: Dictionary = Look.read(st, actor)
		ok(l.get("bones", []).size() == 2 and float(l.range) == 8.0 and l.high > 1.0, "%s turns chest and head" % st.sno_info(actor).name)
	ok(Look.read(st, 1391660).is_empty(), "a cutscene's model turns none")
