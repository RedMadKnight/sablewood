extends SceneTree
## Check of what docs/11 QD4m and QD4p tell, on made-up records: the callbacks' own conditions (quest_conditions.gd), the one a phase
## waits for behind a condition, and the events quest_runner.gd sees for itself (2, 8, 13, 43, 53, 57, 71, 75, 83).
##   godot --headless --path . --script res://viewer/checks/check_quest_events.gd
## No game files are read.
const PARTS := 23
var passed := 0
var failed := 0
var ended := 0
var Runner
var Conditions


class Store extends RefCounted:
	var records := {}
	func record_json(id: int) -> String:
		return JSON.stringify(records.get(id, null))
	func texts(_id: int) -> Dictionary:
		return {}
	func text(_id: int, _label: String) -> String:
		return ""
	func sno_info(id: int) -> Dictionary:
		return {"name": str(id)}
	func toc_entries(_g: int) -> Array:
		return []
	func callback_watched(_quest: int, _uid: int) -> bool:
		return false


class ListStore extends Store:
	func toc_entries(_group: int) -> Array:
		return [{"id": 5, "name": "global_markers"}]


# A game with one room (scene 900) that the files know under set 40, and a set 41 of no scene.
class RoomStore extends Store:
	func toc_entries(_group: int) -> Array:
		return []
	func renamed_layers() -> Dictionary:
		return {40: 900, 43: PackedInt32Array([901, 902, 903])}
	func dungeon_tiles(_world: int) -> PackedInt32Array:
		return PackedInt32Array([900, 901, 902])
	func scene_layout(_scene: int) -> Dictionary:
		return {"layers": []}
	var of_area := {}
	func area_sets(area: int) -> PackedInt32Array:
		return PackedInt32Array(of_area.get(area, []))


class Folk extends Node:
	var actors: Array = []
	var doors := {}
	func open_door_at(_at: Vector3) -> bool:
		return false
	func life_of(a: Dictionary) -> float:
		return a.life_max


class Hero extends Node3D:
	signal arrived
	signal interacted(a: Dictionary)
	var controlled := true
	var ambient = null
	var combat = null
	var talk_spots: Array = []
	var level := 1


func ok(cond: bool, what: String) -> void:
	if cond:
		passed += 1
		print("  ok    ", what)
	else:
		failed += 1
		print("  FAIL  ", what)


var _uid := 1000

func flt(kind: String, more := {}) -> Dictionary:
	var d := {"__type": "ScriptEventParam" + kind}
	d.merge(more)
	return d

func mark(set_id: int, id: int) -> Dictionary:
	return flt("MarkerHandle", {"eParamType": 34, "tMarkerHandle": {"snoMarkerSet": {"sno": set_id}, "nID": id}})

func cb(type: int, filters := [], cond := -1, need := 1) -> Dictionary:
	_uid += 1
	return {"dwUID": _uid, "nNeeded": need, "eIndicatorType": 2, "arSnonameTokens": [],
		"tScriptMessageMap": {"eEventType": type, "snoCondition": {"sno": cond} if cond > 0 else null, "arEventFilters": filters.map(func(f): return {"pMessageFilter": [f]})}}

func way(callbacks: Array, to := -1) -> Dictionary:
	return {"arCallbacks": callbacks, "ptLink": [{"dwDestinationPhaseUID": to}] if to >= 0 else []}

func quest(sets: Array) -> Dictionary:
	return {"arQuestPhases": [{"dwUID": 0, "dwFlags": 2, "arCallbackSets": sets}, {"dwUID": 1, "dwFlags": 0, "arCallbackSets": [way([cb(999)], 2)]},
		{"dwUID": 2, "dwFlags": 0, "arCallbackSets": [way([cb(999)], 1)]}]}

func leaf(type: String, more := {}, negate := 0) -> Dictionary:
	var d := {"__type": type + "Subcondition", "bNegate": negate}
	d.merge(more)
	return d

func cond(root: Dictionary) -> Dictionary:
	return {"__type": "ConditionDefinition", "ptRootCondition": [root]}


func _initialize() -> void:
	create_timer(50.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	_run()


func _play(store, q: Dictionary, markers := {}, setup := Callable()) -> Array:
	var hero := Hero.new()
	root.add_child(hero)
	var folk := Folk.new()
	folk.set_meta("townsfolk", true)
	hero.add_child(folk)
	hero.ambient = folk
	var r = Runner.new()
	r.quest_id = 100
	r._reputations_asked = true
	root.add_child(r)
	if setup.is_valid():
		setup.call(r, hero)
	Conditions.read(store, q)
	r.setup(store, hero, q, {}, markers)
	r.set_process(false)
	await process_frame
	return [r, hero, folk]


func _tick(r) -> void:
	r._look51 = 0.001
	r._process(0.01)


func _stand(folk, actor: int, at: Vector3, life := 100.0) -> Dictionary:
	var a := {"actor": actor, "node": Node3D.new(), "life": life, "life_max": 100.0, "groups": ["0xa"], "player": true}
	folk.add_child(a.node)
	a.node.position = at
	folk.actors.append(a)
	return a


func _run() -> void:
	await process_frame
	Runner = load("res://viewer/quest_runner.gd")
	load("res://viewer/voice_lines.gd").language = 0      # (nothing of the game is read here)
	Conditions = load("res://viewer/quest_conditions.gd")
	for part in [_beaten, _trees, _opened, _branch, _signs, _left, _life, _zones, _time, _walk, _foe_place, _custom, _ranges, _worlds, _places, _carried, _sent, _goal_lines, _rooms, _paths, _passed, _names, _strongholds]:
		await part.call()
	ok(ended == PARTS, "all parts ran to their end (%d of %d)" % [ended, PARTS])
	print("quest events: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)

# One beaten, not killed (QD4zu): the message waits for the lives the phase watches, and then he keeps the peace.
func _beaten() -> void:
	var boss := flt("Actor", {"snoActor": {"sno": 77}})
	var half := cb(8, [boss, flt("FloatRangeEntered", {"flMinValue": 0.0, "flMaxValue": 50.0})])
	var last := cb(8, [boss, flt("FloatRangeEntered", {"flMinValue": 0.0, "flMaxValue": 5.0})])
	var sent := cb(36, [flt("String", {"szString": "Beaten"})])
	var talk := cb(11, [boss, flt("Conversation", {"snoConversation": {"sno": 5}})])
	var q := {"arQuestPhases": [{"dwUID": 0, "dwFlags": 2, "arCallbackSets": [way([sent], 1), way([half]), way([last])]},
		{"dwUID": 1, "dwFlags": 0, "arCallbackSets": [way([talk], 2)]}, {"dwUID": 2, "dwFlags": 4, "arCallbackSets": [way([cb(999)])]}]}
	var p: Array = await _play(Store.new(), q)
	var a := _stand(p[2], 77, Vector3(3, 0, 0))
	ok(p[0].life_before_message(p[0].phases[0], half) and not p[0].life_before_message(p[0].phases[0], sent), "a life watched beside a message is fought for first")
	p[0]._stand_in_messages(0)
	ok(p[0].current == 0, "the message waits while he is whole")
	a["team"] = 1
	ok(p[0]._turns_on_him(a), "he whose marker makes him no foe is one while his life is waited for")
	p[0]._looked()
	ok(a.get("life_floor", 0.0) > 0.0, "his life is held up: %s" % [a.get("life_floor")])
	a.life = 5.0
	p[0]._looked()
	p[0]._stand_in_messages(0)
	ok(p[0].current == 1, "at 5 of 100 the message comes")
	ok(not p[0]._turns_on_him(a), "and no foe in the talk after it")
	var fall := cb(0, [flt("Actor", {"snoActor": {"sno": 78}})])
	var end := cb(36, [flt("String", {"szString": "Ended"})])
	fall["unk_9c1ea4f"] = end.dwUID
	var p2: Array = await _play(Store.new(), quest([way([fall]), way([end], 1)]))
	p2[0]._monsters_asked["0:78"] = true
	p2[0]._monster_pending = true
	ok(p2[0]._sign_waits(0, end), "a message waits for the fall it names while he is being put down")
	p2[0]._monster_pending = false
	var b := _stand(p2[2], 78, Vector3(3, 0, 0))
	ok(p2[0]._sign_waits(0, end), "and while he lives")
	b["dead"] = true
	ok(not p2[0]._sign_waits(0, end), "and where he could not be put down nothing is waited for")
	var q3 := {"arQuestPhases": [{"dwUID": 0, "dwFlags": 2, "arCallbackSets": [way([cb(36, [flt("String", {"szString": "Left"})])], 1), way([cb(999)], 2)]},
		{"dwUID": 1, "dwFlags": 0, "arCallbackSets": [way([cb(49, [flt("World", {"snoWorld": {"sno": 9}})])], 0)]}, {"dwUID": 2, "dwFlags": 4, "arCallbackSets": [way([cb(999)])]}]}
	var p3: Array = await _play(Store.new(), q3)
	p3[0].world = 9
	p3[0]._stand_in_messages(0)
	ok(p3[0].current == 0, "that he left a world is not told while he is in it")
	p3[0].world = 8
	p3[0]._stand_in_messages(0)
	ok(p3[0].current == 1, "and is once he is out")
	p3[2].get_parent().position = Vector3(100, 0, 0)
	p3[0].portals_known([{"world": 9, "position": Vector3.ZERO}])
	ok(p3[0].target == Vector3.ZERO, "the one way known is gone to")
	p3[0].portals_known([{"world": 9, "position": Vector3.ZERO}, {"world": 9, "position": Vector3(90, 0, 0)}])
	ok(p3[0].target == Vector3(90, 0, 0), "a much nearer one read later takes its place")
	ok(p[0].made_peace(0) == [] and p[0].made_peace(1) == [77] and p[0].made_peace(2) == [77], "he keeps the peace from the talk on, not before")
	ended += 1


func _trees() -> void:
	var st := Store.new()
	var done := {"snoQuest": {"sno": 7}, "eState": 3, "nStepUID": -1, "eStepComparison": 0}
	var unknown := leaf("Buff")
	st.records = {
		1: cond(leaf("AllLogic", {"arConditions": [leaf("Quest", done), leaf("PrivateGame")]})),
		2: cond(leaf("AllLogic", {"arConditions": [leaf("Quest", done, 1), leaf("PrivateGame")]})),
		3: cond(leaf("AnyLogic", {"arConditions": [unknown]})),
		4: cond(leaf("AnyLogic", {"arConditions": [unknown, leaf("PrivateGame")]})),
		5: cond(leaf("AllLogic", {"arConditions": [unknown, leaf("AlwaysFalse")]})),
		6: cond(leaf("AnyLogic", {"arConditions": [leaf("GameVariableIsSet", {}, 1)]})),
		8: cond(leaf("AnyLogic", {"arConditions": [leaf("PlayerClass", {"fPlayerClass": [0, 1]})]})),
		9: cond(leaf("AnyLogic", {"arConditions": [leaf("PlayerHealth", {"eComparisonOp": 3, "flHeathPercent": 0})]})),
		10: cond(leaf("AnyLogic", {"arConditions": [leaf("Quest", {"snoQuest": {"sno": 7}, "eState": 2, "nStepUID": 5, "eStepComparison": 1})]})),
	}
	for c in st.records:
		Conditions.know(st, c)
	var had := {"progress": {7: [3, -1]}}
	ok(Conditions.holds(1, had) == true and Conditions.holds(2, had) == false, "a quest done")
	ok(Conditions.holds(1, {}) == false and Conditions.holds(2, {}) == true, "a quest not begun")
	ok(Conditions.holds(3, {}) == null and Conditions.holds(77, {}) == null, "what is not known is told so")
	ok(Conditions.holds(4, {}) == true and Conditions.holds(5, {}) == false, "an unknown leaf decides nothing where another does")
	ok(Conditions.holds(6, {}) == true, "no variable is set")
	ok(Conditions.holds(8, {"class": 1}) == true and Conditions.holds(8, {"class": 0}) == false and Conditions.holds(8, {"class": -1}) == null, "the class")
	ok(Conditions.holds(9, {"life": 0.5}) == true and Conditions.holds(9, {"life": 0.0}) == false and Conditions.holds(9, {}) == null, "the hero's life")
	ok(Conditions.holds(10, {"progress": {7: [2, 4]}}) == true and Conditions.holds(10, {"progress": {7: [2, 5]}}) == false, "another step than that")
	st.records[12] = cond(leaf("AllLogic", {"arConditions": [leaf("Season", {"eComparisonOp": 0, "snoSeason": {"name": "Season 9"}}, 1), leaf("ActiveSubzoneModifier", {}, 1)]}))
	st.records[13] = cond(leaf("AnyLogic", {"arConditions": [leaf("Season", {"eComparisonOp": 0, "snoSeason": {"name": "Season 9"}}), leaf("CommunityModifier")]}))
	Conditions.know(st, 12)
	Conditions.know(st, 13)
	ok(Conditions.holds(12, {}) == true and Conditions.holds(13, {}) == false, "another season is not on, nor an event over the world")
	st.records[11] = cond(leaf("AnyLogic", {"arConditions": [leaf("Quest", {"snoQuest": {"sno": 7}, "eState": 3, "nStepUID": 5, "eStepComparison": 0})]}))
	Conditions.know(st, 11)
	ok(Conditions.holds(11, had) == true and Conditions.holds(11, {"progress": {7: [2, 5]}}) == false, "of a quest that is done the step says nothing")
	ended += 1


func _opened() -> void:
	var st := Store.new()
	var m := func(id: int, c: int, use: int) -> Dictionary: return {"nID": id, "ptBase": [{"ptServerData": [{"snoPhasingVisibilityCondition": {"sno": c}}],
		"ptActorGizmoData": [{"ptGizmoConditionData": [{"snoGizmoCondition": {"sno": use}}]}]}]}
	st.records = {50: {"snoCampaignEnableCondition": {"sno": 21}, "tMarkerSet": [m.call(1, 22, -1), m.call(2, -1, 23), m.call(3, 24, -1)]},
		21: cond(leaf("PrivateGame")), 22: cond(leaf("GameVariableIsSet")), 23: cond(leaf("GameVariableIsSet")), 24: null}
	var talk := cb(11, [mark(50, 1)])
	var lever := cb(32, [mark(50, 2)])
	st.records[24] = cond(leaf("QuestCallback", {"nCallbackUID": lever.dwUID}))
	var counted := cb(11, [mark(50, 3)])
	var q := quest([way([talk, lever, counted], 1)])
	var hides: Dictionary = Conditions.hiding(st, q)
	ok(hides.get("50:1", {}).get("shown") == [21, 22] and hides.get("50:2", {}).get("used") == [23], "the conditions of layer, marker and gizmo")
	var held := func(c): return c == 21
	var phase: Dictionary = q.arQuestPhases[0]
	ok(Conditions.to_open(phase, hides, held) == [22, 23], "those that fail are opened, the count of a callback is not")
	ok(Conditions.to_open({"dwFlags": 0, "arCallbackSets": [way([counted], 1)]}, hides, held) == [24], "but is where no callback of the phase could bring it about")
	ok(Conditions.to_open(phase, hides, func(_c): return true) == [], "none when all hold")
	ok(Conditions.to_open(phase, hides, held, func(c): return is_same(c, talk)) == [23], "one had already needs nothing")
	phase.arCallbackSets.append(way([cb(52, [mark(50, 9)])], 2))
	ok(Conditions.to_open(phase, hides, held) == [], "none when another way on is free")
	ok(Conditions.to_open({"dwFlags": 4, "arCallbackSets": [way([talk]), way([cb(52, [mark(50, 9)])])]}, hides, held) == [22], "in the phase that ends the quest every talk is there")
	ok(Conditions.to_open({"dwFlags": 0, "arCallbackSets": [way([talk])]}, hides, held) == [], "a set that leads nowhere opens nothing")
	var fed := {"dwFlags": 4, "tScriptMessageMap": talk.tScriptMessageMap}
	var sum := {"dwFlags": 0, "nNeeded": 1, "tScriptMessageMap": {"eEventType": 42, "arEventFilters": []}}
	ok(Conditions.to_open({"dwFlags": 0, "arCallbackSets": [way([sum], 1), way([fed])]}, hides, held) == [22], "what a counter with a way on waits for is shown")
	ok(Conditions.to_open({"dwFlags": 0, "arCallbackSets": [way([sum], 1), way([fed, {"dwFlags": 4, "tScriptMessageMap": {"eEventType": 52, "arEventFilters": []}}])]}, hides, held) == [], "none when enough can be counted without it")
	var alone := {"dwFlags": 0, "arCallbackSets": [way([cb(32, [flt("Player"), flt("Actor", {"snoActor": {"sno": 77}})])], 1)]}
	var two := {"actor:77": ["60:1", "60:2"], "60:1": {"shown": [22], "used": [], "counts": {}}}
	ok(Conditions.to_open(alone, two, held) == [], "of a thing told by its actor one that is not hidden is enough")
	ok(Conditions.to_open(alone, {"actor:77": ["60:1"], "60:1": two["60:1"]}, held) == [22], "the only one is shown")
	ended += 1


# Two talks with one person, each with its condition (484299): only the one that holds is on offer.
func _branch() -> void:
	var st := Store.new()
	st.records = {31: cond(leaf("Quest", {"snoQuest": {"sno": 7}, "eState": 3, "nStepUID": -1}, 1)), 32: cond(leaf("Quest", {"snoQuest": {"sno": 7}, "eState": 3, "nStepUID": -1}))}
	var talk := func(conv: int, c: int) -> Dictionary: return cb(11, [flt("Conversation", {"snoConversation": {"sno": conv}}), mark(50, 1)], c)
	var marks := {"50:1": {"position": Vector3.ZERO, "sno": 77, "name": "p"}}
	var p := await _play(st, quest([way([talk.call(500, 31)], 1), way([talk.call(501, 32)], 2)]), marks, func(r, _h): r.progress = func(ph): return {7: [3, -1], 100: [2, ph]})
	var a := _stand(p[2], 77, Vector3.ZERO)
	var offers: Array = p[0]._talks_of(a).map(func(o): return o.conv)
	ok(offers == [501], "one talk of two is on offer: %s" % str(offers))
	p[0]._post(11, {"conversation": 500, "marker": "50:1"})
	ok(p[0].current == 0, "the other does not count")
	p[0]._post(11, {"conversation": 501, "marker": "50:1"})
	ok(p[0].current == 2, "the one that holds leads its way")
	# the beginning of a talk names with whom, its end nobody (1948790 phase 151)
	var begun := cb(10, [flt("Conversation", {"snoConversation": {"sno": 502}}), mark(50, 1)])
	var over := cb(11, [flt("Conversation", {"snoConversation": {"sno": 502}})])
	p = await _play(Store.new(), quest([way([begun]), way([over], 1)]), marks)
	a = _stand(p[2], 77, Vector3.ZERO)
	offers = p[0]._talks_of(a).map(func(o): return o.conv)
	ok(offers == [502], "a talk whose beginning names him is his to offer: %s" % str(offers))
	p[0]._post(10, {"conversation": 502, "marker": "50:1"})
	p[0]._post(11, {"conversation": 502, "marker": "50:1"})
	ok(p[0].current == 1, "and its end leads on")
	ended += 1


func _signs() -> void:
	var marks := {"50:1": {"position": Vector3(2, 0, 0), "sno": 77, "name": "sign"}}
	var p := await _play(Store.new(), quest([way([cb(83, [flt("Player"), mark(50, 1)])], 1)]), marks)
	ok(p[1].talk_spots == [Vector3(2, 0, 0)], "a sign to be read can be clicked")
	p[1].interacted.emit(_stand(p[2], 77, Vector3(2, 0, 0)))
	await process_frame
	await process_frame
	ok(p[0].current == 1, "reading it leads on (83)")
	var kinds := Store.new()
	kinds.records = {77: {"eActorGizmoType": 57}, 78: {"eActorGizmoType": 24}}
	var s := await _play(kinds, quest([way([cb(32, [flt("Player"), flt("GizmoType", {"eType": 24})])], 1)]))
	s[1].interacted.emit(_stand(s[2], 77, Vector3.ZERO))
	await process_frame
	await process_frame
	ok(s[0].current == 0, "a gizmo of another kind does not count")
	s[1].interacted.emit(_stand(s[2], 78, Vector3.ZERO))
	await process_frame
	await process_frame
	ok(s[0].current == 1, "one of the kind does")
	ended += 1


func _left() -> void:
	var marks := {"50:1": {"position": Vector3.ZERO, "sno": 5, "name": "Trigger_Sphere_8m", "radius": 8.0}}
	var p := await _play(Store.new(), quest([way([cb(53, [flt("Player"), mark(50, 1)])], 1)]), marks)
	p[1].position = Vector3(7, 0, 0)
	_tick(p[0])
	ok(p[0].current == 0, "within the marker's reach he has not left")
	p[1].position = Vector3(9, 0, 0)
	_tick(p[0])
	ok(p[0].current == 1, "outside it he has (53)")
	ended += 1


func _life() -> void:
	# one of the hero's side by his marker is a foe where the fall of his group is the only way on (593912, 593914), not where another is
	var fall := way([cb(45, [flt("ActorGroup", {"gbidActorGroup": "0xb1"})])], 1)
	ok(Runner.fall_is_the_way({"arCallbackSets": [fall, way([cb(74)])]}) and not Runner.fall_is_the_way({"arCallbackSets": [fall, way([cb(52)], 2)]})
		and not Runner.fall_is_the_way({"arCallbackSets": [way([cb(74)])]}), "a group's fall is the way on where nothing else leads there")
	var q := quest([way([cb(8, [flt("Actor", {"snoActor": {"sno": 77}}), flt("FloatRangeEntered", {"flMinValue": 0, "flMaxValue": 50})])], 1)])
	var p := await _play(Store.new(), q)
	var a := _stand(p[2], 77, Vector3.ZERO)
	_tick(p[0])
	ok(p[0].current == 0 and is_equal_approx(a.life_floor, 50.0), "a boss at full life: no event, and he falls no lower than half")
	p[0].foe_stands(77, Vector3(60, 0, 0))
	ok(p[0].target_key == "own:77" and p[0].target == Vector3(60, 0, 0), "a boss put down far from the hero is where the phase leads (567862)")
	a.life = 50.0
	_tick(p[0])
	ok(p[0].current == 1 and not a.has("life_floor"), "at half his life the phase goes on (8), and the floor is gone")
	p = await _play(Store.new(), quest([way([cb(2, [flt("AllowAny"), flt("ActorGroup", {"gbidActorGroup": "0xa"})])], 1)]))
	a = _stand(p[2], 77, Vector3.ZERO)
	_tick(p[0])
	ok(p[0].current == 0, "nobody of the group is attacked yet")
	a.life = 99.0
	_tick(p[0])
	ok(p[0].current == 1, "the first blow tells it (2)")
	ended += 1


func _zones() -> void:
	var now := ["Elsewhere"]
	var q := quest([way([cb(75, [flt("Player"), flt("Subzone", {"snoSubzone": {"sno": 9, "name": "Manor"}})])], 1)])
	var p := await _play(Store.new(), q, {}, func(r, _h): r.zones = func(): return now)
	_tick(p[0])
	ok(p[0].current == 0, "another subzone does not count")
	now[0] = "Manor"
	_tick(p[0])
	ok(p[0].current == 1, "the subzone entered (75)")
	p = await _play(Store.new(), quest([way([cb(71, [flt("LevelArea", {"snoLevelArea": {"sno": 9}})])], 1)]))
	p[0].area_changed([], [9])
	ok(p[0].current == 1, "the area of a fight entered (71)")
	ended += 1


# QD4zr: a trigger gone through between two frames counts, one leapt over (a portal) does not.
func _passed() -> void:
	var T = load("res://viewer/trigger_shape.gd")
	var turned := {"position": Vector3(10, 0, 0), "half": Vector3(5, 0.5, 1), "turn": Quaternion(Vector3.BACK, PI / 2)}      # 1 m thick, across his way
	ok(T.passed(turned, Vector3.ZERO, Vector3(20, 4, 0), 30.0, 3.0) and not T.passed(turned, Vector3.ZERO, Vector3(20, 14, 0), 30.0, 3.0),
		"a thin box is gone through, or passed by")
	ok(not T.passed(turned, Vector3.ZERO, Vector3(8, 0, 0), 30.0, 3.0) and not T.passed(turned, Vector3.INF, Vector3(20, 0, 0), 30.0, 3.0),
		"not before he is there, nor by one who was nowhere")
	var ball := {"position": Vector3(10, 0, 0), "radius": 2.0}
	ok(T.passed(ball, Vector3(0, 1, 0), Vector3(20, 1, 0), 30.0, 3.0) and not T.passed(ball, Vector3(0, 3, 0), Vector3(20, 3, 0), 30.0, 3.0), "a round one the same")
	for step in [[1.0, 1, "gone through in a long frame"], [0.01, 0, "leapt over"]]:
		var q := quest([way([cb(52, [flt("Player"), mark(1, 2)])], 1)])
		var p := await _play(Store.new(), q, {"1:2": turned})
		p[0]._process(0.01)
		p[1].position = Vector3(20, 0, 0)
		p[0]._process(step[0])
		ok(p[0].current == step[1], "the quest's marker %s: phase %d" % [step[2], p[0].current])
	ended += 1


func _time() -> void:
	var p := await _play(Store.new(), quest([way([cb(13, [flt("TimeInterval", {"flTimeInterval": 2.0})], -1, 3)], 1)]))
	p[0]._process(4.5)
	ok(p[0].current == 0, "two intervals of three")
	p[0]._process(2.0)
	ok(p[0].current == 1, "the third leads on (13)")
	p = await _play(Store.new(), quest([way([cb(57, [flt("Player"), flt("Power", {"snoPower": {"sno": 3}}), flt("AllowAny")])], 1)]))
	p[0]._stand_in_messages(0)
	ok(p[0].current == 1, "a gesture the hero has not is taken as done (57)")
	p = await _play(Store.new(), quest([way([cb(57, [flt("Actor", {"snoActor": {"sno": 77}}), flt("Power", {"snoPower": {"sno": 3}})])], 1)]))
	p[0]._stand_in_messages(0)
	ok(p[0].current == 0, "a power of somebody else is not")
	ended += 1


# QD4zp: a message that leads to the phase of a foe no layer places waits till the hero is within a trigger of his set.
func _foe_place() -> void:
	var p := await _play(Store.new(), quest([way([cb(36, [flt("String", {"szString": "x"})])], 1)]))
	var r = p[0]
	r.phases[2] = {"dwUID": 2, "arCallbackSets": [way([cb(0, [flt("Actor", {"snoActor": {"sno": 88}})])], 1)]}
	var cs := {"ptLink": [{"dwDestinationPhaseUID": 2}]}
	ok(not r._foe_waits(0, cs), "with nobody to ask for his place nothing waits")
	var asked := []
	r.foe_place_wanted.connect(func(a): asked.append(a))
	ok(r._foe_waits(0, cs) and r._foe_waits(0, cs) and asked == [88], "his place is asked for once, and the message waits: %s" % [asked])
	r.foe_place_known(88, r.world, [{"position": Vector3(60, 0, 0), "sno": 88}, {"position": Vector3(50, 0, 0), "sno": 42298, "radius": 7.0}])
	r.hero.position = Vector3.ZERO
	ok(r._foe_waits(0, cs), "the hero is far off")
	r.hero.position = Vector3(44, 0, 0)
	ok(not r._foe_waits(0, cs), "within the set's trigger it goes on")
	r.foe_place_known(88, r.world, [])
	ok(not r._foe_waits(0, cs), "no place known: as before")
	ended += 1


func _walk() -> void:
	var p := await _play(Store.new(), quest([way([cb(43, [mark(50, 1)])], 1)]))
	p[0]._post(43, {"marker": "50:2"})
	ok(p[0].current == 0, "another's way ended")
	p[0]._post(43, {"marker": "50:1"})
	ok(p[0].current == 1, "his way ended (43)")
	ended += 1


# A prefab's marker changed by the marker that puts the prefab down (world_gates.gd customized).
func _custom() -> void:
	var gates = load("res://viewer/world_gates.gd")
	var at := func(id: int, sno: int, group: int, x: float, base: Dictionary) -> Dictionary:
		return {"nID": id, "snoname": {"sno": sno, "group": group, "name": ""}, "vecScale": [1, 1, 1], "transform": {"wp": [x, 0, 0], "q": {"w": 1}}, "ptBase": [base]}
	var actor := {"__type": "MarkerActorData", "eActorType": 2, "eGizmoType": 57}
	var st := Store.new()
	st.records = {60: {"tMarkerSet": [
			at.call(1, 61, 24, 10.0, {"__type": "MarkerPrefabData", "arPrefabCustomizations": [{"snoPrefab": {"sno": 61}, "arCustomizedMarkers": [{"tMarker": at.call(5, 77, 1, 3.0, actor)}]}]}),
			at.call(2, 61, 24, 20.0, {"__type": "MarkerPrefabData", "arPrefabCustomizations": []})]},
		61: {"tMarkerSet": [at.call(5, 77, 1, 1.0, actor), at.call(6, 77, 1, 0.0, actor)]}}
	var out: Dictionary = gates.blank()
	gates.collect(st, 60, Transform3D.IDENTITY, out)
	var xs: Array = out.actors.map(func(a): return roundf(a.position.x))
	ok(xs == [13.0, 10.0, 21.0, 20.0], "a customized marker stands elsewhere in its own prefab only: %s" % str(xs))
	# the same in the devices' and the sounds' walks, and a kept record stays as it is
	var rec := {"tMarkerSet": [{"nID": 1, "v": 1}, {"nID": 2, "v": 2}]}
	var now: Dictionary = gates.changed_record(null, 5, rec, {5: {2: {"nID": 2, "v": 3}, 7: {"nID": 7}}})
	ok(now.tMarkerSet.map(func(m): return m.v) == [1, 3] and rec.tMarkerSet[1].v == 2 and is_same(gates.changed_record(null, 6, rec, {5: {}}), rec),
		"a changed record is a copy, and a change of no marker of it is left out")
	ended += 1


# The game's list of ways between worlds (world_gates.gd global_ways, way_sets, arrival).
func _worlds() -> void:
	var gates = load("res://viewer/world_gates.gd")
	var one := func(kind: int, world: int, ms: int, x: float, cond: int, data: Dictionary) -> Dictionary:
		return {"eGizmoType": kind, "snoWorld": {"sno": world}, "snoMarkerSet": {"sno": ms}, "tWorldTransform": {"wp": [x, 0, 0]},
			"snoLevelArea": {"sno": 9}, "snoCampaignEnableCondition": {"sno": cond} if cond > 0 else null, "ptData": [data]}
	var st := ListStore.new()
	st.records = {5: {"ptContent": [{"arGlobalMarkerActors": [
		one.call(2, 1, 11, 1.0, 71, {"snoSpecifiedWorld": {"sno": 2}, "dwEntranceNameToFind": 500}),
		one.call(2, 1, 12, 2.0, 72, {"snoSpecifiedWorld": {"sno": 2}, "dwEntranceNameToFind": 600}),
		one.call(2, 1, 13, 3.0, -1, {"snoSpecifiedWorld": {"sno": 3}, "dwEntranceNameToFind": 999}),
		one.call(2, 3, 14, 4.0, -1, {"snoSpecifiedWorld": {"sno": 2}}),
		one.call(4, 1, 15, 5.0, -1, {}),
		one.call(20, 2, 21, 50.0, -1, {"dwEntranceName": 500}), one.call(20, 2, 21, 60.0, -1, {"dwEntranceName": 600}),
		one.call(20, 3, 22, 70.0, -1, {"dwEntranceName": 5}), one.call(20, 3, 22, 80.0, -1, {"dwEntranceName": 172})]}]}}
	var known: Dictionary = gates.global_ways(st)
	ok(known.portals.size() == 4 and known.starts.size() == 4 and known.portals[0].condition == 71, "the list's portals and starts are read, nothing else")
	var q := quest([way([cb(49, [flt("World", {"snoWorld": {"sno": 2}})])])])
	ok(gates.worlds_ahead(q, 1) == [2] and gates.way_sets(known, q, 1) == [11, 12] and gates.way_sets(known, q, 2) == [], "the sets of the ways the quest needs: %s" % str(gates.way_sets(known, q, 1)))
	var out := func(to: int, name: int, open: int) -> float:
		return gates.arrival(known, 1, to, name, func(c): return c == open).position.x
	ok(out.call(2, 600, 71) == 60.0 and out.call(2, 0, 72) == 60.0 and out.call(2, 0, 71) == 50.0, "he comes out at the start his portal names, or that of the way that stands")
	# the last phase of 1478570: a rope no layer places, and the world it leads to beside it
	var rope := cb(32, [flt("Player"), flt("ActorGroup", {"gbidActorGroup": 7})])
	var came := cb(49, [flt("World", {"snoWorld": {"sno": 2}})])
	var end: Dictionary = {"arCallbackSets": [way([rope]), way([came])]}
	var Way = load("res://viewer/quest_runner.gd")
	ok(Way.led_in(end, 2).is_empty(), "a world entered is no use of a thing nothing names")
	came["unk_9c1ea4f"] = rope.dwUID
	ok(Way.led_in(end, 2) == {rope.dwUID: 1} and Way.led_in(end, 3).is_empty(), "he who came into the world has used what leads there")
	ok(out.call(3, 999, 0) == 80.0 and gates.arrival(known, 1, 4, 0, func(_c): return true).is_empty(), "with no such start at the entrance's, in a world without starts nowhere")
	ended += 1


# Several ranges of one boss (574680 phase 52), several of a kind for one callback (496526 phase 0).
func _ranges() -> void:
	var within := func(lo: int, hi: int, need := 1) -> Dictionary:
		return cb(8, [flt("Actor", {"snoActor": {"sno": 77}}), flt("FloatRangeEntered", {"flMinValue": lo, "flMaxValue": hi})], -1, need)
	var high: Dictionary = within.call(60, 80)
	var low: Dictionary = within.call(25, 40)
	var p := await _play(Store.new(), quest([way([high]), way([low])]))
	var a := _stand(p[2], 77, Vector3.ZERO)
	var had := func(c: Dictionary, r) -> int: return int(r.counts.get(int(c.dwUID), 0))
	_tick(p[0])
	ok(had.call(high, p[0]) == 0 and not a.has("life_floor"), "at full life none is told, and what leads nowhere holds no life up")
	a.life = 70.0
	_tick(p[0])
	_tick(p[0])
	ok(had.call(high, p[0]) == 1 and had.call(low, p[0]) == 0, "of two ranges only the one he is in, once")
	a.life = 10.0
	_tick(p[0])
	ok(had.call(low, p[0]) == 1, "one a single blow carried him over is told")
	var key := cb(18, [flt("Player"), flt("Item", {"snoItem": {"sno": 9}})])
	var marked := cb(84, [flt("MarkerHandle")])
	marked["unk_9c1ea4f"] = key.dwUID
	var R0 = load("res://viewer/quest_runner.gd")
	ok(R0.gives_item({"arCallbackSets": [way([key], 1), way([marked])]}, marked) and not R0.gives_item({"arCallbackSets": [way([marked])]}, marked)
		and not R0.gives_item({"arCallbackSets": [way([key], 1)]}, key), "a thing marked as what has the item gives it when used")
	# three parts of a boss's life that lead nowhere, his fall, and the talk that leads on after it (2401324 phase 6)
	var talk := cb(11, [flt("AllowAny"), flt("Conversation", {"snoConversation": {"sno": 5}})])
	var fall := cb(0, [flt("AllowAny"), flt("Actor", {"snoActor": {"sno": 77}})])
	p = await _play(Store.new(), quest([way([within.call(0, 75)]), way([within.call(0, 50)]), way([within.call(0, 25)]), way([fall]), way([talk], 1)]))
	a = _stand(p[2], 77, Vector3.ZERO)
	var seen_at := []
	for life in [100.0, 75.0, 50.0, 25.0, 25.0]:
		a.life = life
		_tick(p[0])
		seen_at.append(a.get("life_floor", 0.0))
	ok(seen_at[0] == 25.0 and not a.has("life_floor") and p[0].current == 0, "held up till the last part, then no more: %s" % [seen_at])
	fall["unk_9c1ea4f"] = talk.dwUID
	p = await _play(Store.new(), quest([way([within.call(0, 75)]), way([within.call(0, 25)]), way([fall]), way([talk], 1)]))
	a = _stand(p[2], 77, Vector3.ZERO)
	_tick(p[0])
	ok(not a.has("life_floor"), "where his fall brings the talk about nothing holds his life up")
	var three: Dictionary = within.call(0, 95, 3)
	p = await _play(Store.new(), quest([way([three])]))
	var all := [_stand(p[2], 77, Vector3.ZERO), _stand(p[2], 77, Vector3.ONE), _stand(p[2], 77, Vector3.LEFT)]
	all[0].life = 90.0
	for i in 4:
		_tick(p[0])
	ok(had.call(three, p[0]) == 1, "one of three counts once")
	var gate := {"dwUID": 231, "dwFlags": 15, "nNeeded": 1, "tScriptMessageMap": {"eEventType": 0, "arEventFilters": [{"gbid": "0x2e67e506"}]}}
	var other := {"dwUID": 232, "dwFlags": 15, "nNeeded": 1, "tScriptMessageMap": {"eEventType": 0, "arEventFilters": [{"gbid": "0x6627ce88"}]}}
	var bar := {"dwUID": 229, "nNeeded": 1000, "tScriptMessageMap": {"eEventType": 42}}
	var five := gate.merged({"dwUID": 274, "dwFlags": 0, "nNeeded": 5}, true)
	var siege := {"arCallbackSets": [{"arCallbacks": [bar, five]}, {"arCallbacks": [gate, other]}]}
	var R = load("res://viewer/quest_runner.gd")
	var end := {"dwUID": 363, "tScriptMessageMap": {"eEventType": 11, "arEventFilters": [{"pMessageFilter": [{"snoConversation": {"sno": 2456979}}]}]}}
	var waits := {"arCallbackSets": [{"arCallbacks": [end]}]}
	ok(R.awaited_end(waits, {}, 2456979) and not R.awaited_end(waits, {363: 1}, 2456979) and not R.awaited_end(waits, {}, 2405998) and not R.awaited_end(waits, {}, -1),
		"a talk in passing whose end the phase waits for is heard out")
	var out_of := {"dwFlags": 1, "eIndicatorType": 3}
	var seen := [{"arCallbacks": [{"dwFlags": 2}], "ptLink": [1]}, {"arCallbacks": [out_of], "ptLink": []}]
	ok(R.only_heard(seen, seen[1], out_of) and not R.only_heard(seen, seen[0], seen[0].arCallbacks[0]) and not R.only_heard([seen[1]], seen[1], out_of),
		"a world entered without an indicator, in a set that leads nowhere beside one that leads on, is no aim")
	ok(R.worth(gate, bar, siege) == 200 and R.worth(other, bar, siege) == 1, "five gates fill the bar of 1000, the others add one each")
	all[1].life = 50.0
	_tick(p[0])
	all[2].life = 0.0
	p[0]._life_fell(all[2], {"actor": 77, "groups": [], "marker": ""})
	ok(had.call(three, p[0]) == 3, "the one felled at a blow counts too")
	p = await _play(Store.new(), quest([way([within.call(0, 5)], 1), way([cb(36, [flt("String", {"szString": "x"})])], 2)]))
	a = _stand(p[2], 77, Vector3.ZERO)
	_tick(p[0])
	var held: bool = a.has("life_floor")
	p[0]._post(36, {"string": "x"})
	ok(held and p[0].current == 2 and not a.has("life_floor"), "his life is held up no longer once the phase went on by another way")
	ended += 1


# Where a phase leads that names no place: to those of a group that is to fall, to where the phases after an area without a
# volume lead, else to the last room; and a talk whose beginning and end are both waited for starts by itself.
func _places() -> void:
	var beaten := cb(92, [flt("AllowAny"), flt("LevelArea", {"snoLevelArea": {"sno": 7}})])
	var b := await _play(Store.new(), quest([way([beaten], 1)]))
	var asked := []
	b[0].boss_wanted.connect(func(a): asked.append(a))
	b[0].boss_stands(7, Vector3(20, 5, 0))
	ok(b[0].target == Vector3(20, 5, 0), "a phase that waits for the fall of an area's boss leads to where he came out")
	b[0].area_changed([], [7])
	b[0]._want_monsters(b[0].current)
	b[0]._want_monsters(b[0].current)
	ok(asked == [7], "the boss of the area the hero is in is asked for, once: %s" % str(asked))
	var group := flt("ActorGroup", {"gbidActorGroup": "0x0000000b"})
	var small := quest([way([cb(41, [flt("Player"), flt("Quest", {"snoQuest": {"sno": 88}})])], 1)])
	var s := await _play(Store.new(), small)
	ok(s[0]._of_small_quest(77, 1) and not s[0]._of_small_quest(77, 2), "but what is used after a small quest's end is what that one leaves")
	var st := Store.new()
	st.records = {50: {"tMarkerSet": [{"nID": 1, "ptBase": [{"ptServerData": [{"arActorGroups": ["0x0000000b"]}]}]},
		{"nID": 2, "ptBase": [{"ptActorGizmoData": [{"ptSpawnerGizmoData": [{"arActorGroups": ["0x0000000b"]}]}]}]}, {"nID": 3, "ptBase": [{}]}]}}
	var marks := {"50:1": {"position": Vector3(30, 0, 0), "name": "a"}, "50:2": {"position": Vector3(9, 0, 0), "name": "b"}, "50:3": {"position": Vector3(1, 0, 0), "name": "c"}}
	var fall := cb(45, [flt("AllowAny"), group])
	var p := await _play(st, quest([way([fall], 1)]), marks)
	for i in 200:
		if p[0].target != Vector3.INF:
			break
		await create_timer(0.02).timeout
	ok(p[0].target == Vector3(9, 0, 0), "the nearest spawner of the group that is to fall: %s" % str(p[0].target))
	var area := cb(50, [flt("Player"), flt("LevelArea", {"snoLevelArea": {"sno": 9}})])
	var tiles := func(r, _h):
		r.tile_areas = [8]
		r.tile_end = Vector3(5, 5, 0)
	p = await _play(Store.new(), quest([way([area], 1)]), {}, tiles)
	ok(p[0].target == Vector3(5, 5, 0), "an area no tile has is in the last room")
	var q := quest([way([area], 1)])
	q.arQuestPhases[1].arCallbackSets = [way([cb(52, [flt("Player"), mark(50, 3)])], 2)]
	p = await _play(Store.new(), q, marks, tiles)
	ok(p[0].target == Vector3(1, 0, 0), "or where the next phase leads")
	# out of a cellar, over the land (world 6), into the next cave (world 8): the area named beside it is one of the land
	var into := cb(49, [flt("Player"), flt("World", {"snoWorld": {"sno": 8}})])
	into["snoWorld"] = {"sno": 6}
	var out_there := quest([way([into], 1), way([area], 1)])
	out_there.arQuestPhases[0].arCallbackSets[1]["ptLink"] = []
	p = await _play(Store.new(), out_there, {}, func(r, h):
		tiles.call(r, h)
		r.world = 5)
	ok(p[0].target == Vector3.INF, "an area beside a way that lies in another world is not of these tiles: %s" % str(p[0].target))
	ok(p[0].world_ahead() == 8 and p[0].world_by([6]) == 6 and p[0].world_by([6, 8]) == 8 and p[0].world_by([7]) == 8, "the way there goes over the land, unless one leads there at once")
	p = await _play(Store.new(), out_there, {}, func(r, _h): r.world = 6)
	p[0].portals_known([{"world": 7, "position": Vector3(1, 1, 0)}, {"world": 8, "position": Vector3(500, 0, 0)}])
	ok(p[0].target == Vector3(500, 0, 0) and p[0].target_world == 6, "out on the land the way into it is a place of that land, however far: %s in %d" % [p[0].target, p[0].target_world])
	p = await _play(Store.new(), quest([way([area], 1)]), {}, func(r, _h): r.tile_end = Vector3(5, 5, 0))
	ok(p[0].target == Vector3.INF, "in a world of a fixed layout it has no such place")
	var talk := flt("Conversation", {"snoConversation": {"sno": 33}})
	p = await _play(Store.new(), quest([way([cb(11, [flt("Actor", {"snoActor": {"sno": 77}}), talk])], 1)]), {"50:4": {"position": Vector3(7, 0, 0), "name": "d", "sno": 77}})
	ok(p[0].target == Vector3(7, 0, 0), "a talk that names its speaker alone leads to where a layer has him")
	p = await _play(Store.new(), quest([way([cb(10, [flt("AllowAny"), talk]), cb(11, [flt("AllowAny"), talk])], 1)]))
	ok(p[0].phases.has(1) and not p[0]._of_small_quest(77, 1), "a thing with no marker lies nowhere of itself")
	ok(p[0]._own_talk() and p[0]._own_started.has(33), "a talk whose beginning and end the phase waits for starts by itself")
	ended += 1


# A phase that goes on in another world and names no way there (quest_runner.gd all_in_another).
func _carried() -> void:
	var there := func(uid: int, w: int) -> Dictionary:
		var c := cb(52, [flt("Player"), mark(50, uid)])
		c["snoWorld"] = {"sno": w}
		c["dwUID"] = uid
		return c
	var a: Dictionary = there.call(1, 6)
	var b: Dictionary = there.call(2, 6)
	var c: Dictionary = there.call(3, 5)
	ok(Runner.all_in_another([way([a, b], 1)], {}, 5) == 6, "all of it lies in one other world")
	ok(Runner.all_in_another([way([a, c], 1)], {}, 5) == -1 and Runner.all_in_another([way([a, c], 1)], {3: 1}, 5) == 6, "not while something is left to do here")
	ok(Runner.all_in_another([way([a, there.call(4, 7)], 1)], {}, 5) == -1, "nor when it lies in two")
	ok(Runner.open_in([way([a], 1)], {}, 6) and not Runner.open_in([way([a], 1)], {1: 1}, 6) and not Runner.open_in([way([a], 1)], {}, 5) and not Runner.open_in([way([a])], {}, 6),
		"something that leads on is to be done in that world, till it is done")
	ok(Runner.all_in_another([way([a], 1)], {}, 6) == -1 and Runner.all_in_another([], {}, 5) == -1, "nor in the world he stands in, nor of nothing")
	var go := cb(49, [flt("Player"), flt("World", {"snoWorld": {"sno": 8}})])
	go["snoWorld"] = {"sno": 5}
	# a word on the way that leads nowhere is still open here, all that leads on lies below: the way there is the goal
	var r = Runner.new()
	r.world = 5
	r.phases = {1: {"arCallbackSets": [way([a], 1), way([c], 0)]}, 2: {"arCallbackSets": [way([a], 0), way([c], 0)]}}
	r.phases[1].arCallbackSets[1]["ptLink"] = []
	r.phases[2].arCallbackSets[0]["ptLink"] = []
	r.phases[2].arCallbackSets[1]["ptLink"] = []
	r.current = 1
	ok(r._goes_on_in(1) == 6 and r.world_ahead() == 6, "what leads on lies in the other world, a word here holds nobody")
	ok(r._goes_on_in(2) == -1, "a phase of which nothing leads on goes on nowhere")
	r.free()
	ok(Runner.all_in_another([way([go], 1)], {}, 5) == 8 and Runner.all_in_another([way([go], 1)], {}, 6) == 5, "a world to be entered from here is that other world")
	ended += 1


# QD4r: the paths linked to a person's marker, up to the places that event 9 names (path_walk.gd).
func _paths() -> void:
	var W = load("res://viewer/path_walk.gd")
	ok(W.hash_of("Wolf_Wait_001") == 854837948 and W.hash_of("End Point") == 3723510113, "a name's hash is the one the records keep")
	var node := func(n, x: float) -> Dictionary: return {"szName": W.hash_of(n) if n is String else n, "transform": {"wp": [x, 0, 0]}}
	var spline := func(id: int, x: float, nodes: Array) -> Dictionary: return {"nID": id, "eType": 14, "transform": {"wp": [x, 0, 1]}, "vecScale": [1, 1, 1], "ptBase": [{"arBakedSplineNodes": nodes}]}
	var rec := {"tMarkerSet": [{"nID": 1, "ptMarkerLinks": [{"nMarkerID": 3}, {"nMarkerID": 9}, {"nMarkerID": 2}]}, spline.call(2, 20.0, [node.call(5, 1.0), node.call("End", 4.0), node.call(6, 9.0)]),
		spline.call(3, 0.0, [node.call(4, 2.0), node.call("Wait_1", 10.0)]), {"nID": 9, "snoname": {"sno": 7}}]}
	var way: Array = W.legs(rec, 1, ["end", "Wait_1"])
	ok(way.size() == 2 and way[0].to == "Wait_1" and way[0].points == PackedVector3Array([Vector3(2, 0, 1), Vector3(10, 0, 1)])
		and way[1].to == "end" and way[1].points == PackedVector3Array([Vector3(21, 0, 1), Vector3(24, 0, 1)]), "stretches in the links' order, none past the last name: %s" % str(way))
	var left: Array = W.from_here(way, Vector3(20.5, 1, 1))
	ok(left.size() == 1 and left[0].to == "end" and left[0].points.size() == 2, "one who stands on it goes on from there")
	ok(W.legs(rec, 9, ["end"]).is_empty() and W.legs(null, 1, ["end"]).is_empty(), "no links, no way")
	var by := {"tMarkerSet": [{"nID": 2, "ptMarkerLinks": [{"nMarkerID": 38}, {"nMarkerID": 4}, {"nMarkerID": 13}]}, {"nID": 13, "snoname": {"name": "MarkerLocation"}}, {"nID": 4, "snoname": {"name": "Trigger_Sphere_8m"}}, {"nID": 38, "snoname": {"name": "MarkerLocation"}}]}
	ok(W.places(by, 2) == [38, 13] and W.places(by, 13).is_empty() and W.places(null, 2).is_empty(), "the places linked to a marker, in the links' order")
	ended += 1


func _names() -> void:
	var r = load("res://viewer/quest_runner.gd")
	ok(r.names_him("Porozmawiaj z Eru na zewnątrz Kryjówki", "Eru") and r.names_him("Znajdź Meshifa", "Meshif") and not r.names_him("Zbadaj kosz", "Kos"), "a name is found in whatever case it stands")
	ok(r.names_him("Porozmawiaj z Dziwnym Starcem", "Dziwny Starzec") and not r.names_him("Porozmawiaj ze starcem", "Dziwny Starzec"), "one of two words by both")
	ok(r.named_last(["Porozmawiaj z Eru", "Idź dalej"], "Eru", "Dziwak") == "Eru" and r.named_last(["Idź dalej"], "Eru", "Dziwak") == "", "he is known once a quest's words named him")
	ended += 1


# The person who leads goes where the phase's own event 52 sends them; and one measure says who of two goes on.
class NameStore extends RefCounted:
	func text(id: int, _label: String) -> String: return {5: "Brama", 6: "Klucz", 7: "Grobowiec", 8: "[ms]Upiór"}.get(id, "")
	func toc_entries(group: int) -> Array: return [{"name": "DGN_Tomb", "id": 7}] if group == 48 else []


# The numbers and the names in a goal's line (quest_runner.gd _tokens).
func _goal_lines() -> void:
	var r = Runner.new()
	r.storage = NameStore.new()
	r.quest = {"arAllReferencedItems": [{"sno": 6, "name": "Key_A"}]}
	r.current = 1
	r.counts = {2: 1}
	var cb := {"dwUID": 2, "nNeeded": 3, "arSnonameTokens": []}
	ok(r._tokens("Rozpal: {DONE_OVER_NEEDED}", cb) == "Rozpal: 1/3" and r._tokens("Zgładź: {done_over_Needed}", cb) == "Zgładź: 1/3", "how many of how many")
	ok(r._tokens("Zgładź pozostałych: {LEFT}", cb) == "Zgładź pozostałych: 2", "how many are left")
	cb.arSnonameTokens = [{"sno": 5}]
	ok(r._tokens("Użyj ({ITEM:Key_A}), aby otworzyć: {GIZMO}", cb) == "Użyj (Klucz), aby otworzyć: Brama", "a name written in the line takes no other's token")
	cb.arSnonameTokens = [{"sno": 8}]
	ok(r._tokens("Zbadaj: {WORLD:DGN_Tomb} i zgładź: {Monster}", cb) == "Zbadaj: Grobowiec i zgładź: Upiór", "a world by its name, a foe by its token")
	r.phases = {1: {"arCallbackSets": [{"arCallbacks": [cb]}]}}
	r.texts = {"Callback2Header": "Rozpal: {DONE_OVER_NEEDED}"}
	var told := []
	r.progressed.connect(func(h): told.append(h))
	r._count_shown()
	r._count_shown()
	r.counts[2] = 2
	r._count_shown()
	ok(told == ["Rozpal: 1/3", "Rozpal: 2/3"], "the line is told again when its number changes: %s" % str(told))
	r.free()
	ended += 1


func _sent() -> void:
	var by := func(id: int) -> Dictionary: return {"pMessageFilter": [{"eParamType": 34, "tMarkerHandle": {"snoMarkerSet": {"sno": 5}, "nID": id}}]}
	var r = Runner.new()
	r.phases = {1: {"arCallbackSets": [{"arCallbacks": [{"dwUID": 2, "tScriptMessageMap": {"eEventType": 52, "arEventFilters": [by.call(1), by.call(2)]}}]}]}}
	r.markers = {"5:1": {"position": Vector3(1, 0, 0)}, "5:2": {"position": Vector3(30, 0, 0)}}
	ok(r._sent_place(1, Vector3(1, 0, 0)) == Vector3(30, 0, 0) and r._sent_place(1, Vector3(20, 0, 0)) == null, "one who leads goes to the mark the phase sends them to")
	r.free()
	var f = load("res://viewer/followers.gd")
	ok(f.is_first(2.0) and not f.is_first(1.4), "one 1.4 m ahead goes on, and the hero waits")
	ended += 1


# A world of tiles: its last room, and the sets that nobody lists there (world_gates.gd end_room, _unlisted, place_sets).
# A room named by its level area alone, and the boss the area's table of spawns names.
func _area_rooms(gates, st, at: Callable) -> void:
	var boss: Dictionary = at.call(3, 1.0)
	var point := {"nID": 26, "ptBase": [{"gbidSpawnLocType": gates.BOSS_POINT}], "transform": {"wp": [10, 0, 0], "q": {"x": 0, "y": 0, "z": 1, "w": 0}}}
	st.records.merge({50: {"tMarkerSet": [boss]}, 51: {"tMarkerSet": [at.call(1, 0.0)]}, 60: {"tMarkerSet": [point]}})
	st.of_area = {7: [51, 50], 8: [51]}
	var is_boss := func(rec): return rec.tMarkerSet.any(func(m): return int(m.nID) == 3)
	var near := {"inv": Transform3D(Basis.IDENTITY, Vector3(-110, 0, 0)), "half": Vector3(5, 5, 5), "shape": 0, "level_area": 7}
	var layers := [[60, Transform3D.IDENTITY], [60, Transform3D(Basis.IDENTITY, Vector3(100, 0, 0))]]
	var got: Dictionary = gates.boss_set(st, 7, layers, [near], is_boss)
	ok(int(got.get("set", -1)) == 50 and (got.xf as Transform3D).origin.is_equal_approx(Vector3(110, 0, 0)) and ((got.xf as Transform3D) * Vector3(1, 0, 0)).is_equal_approx(Vector3(109, 0, 0)),
		"the set with the boss of an area stands at the boss's place inside that area, turned as it is: %s" % str(got))
	ok(gates.boss_set(st, 8, layers, [near], is_boss).is_empty() and gates.boss_set(st, 7, layers + [[50, Transform3D.IDENTITY]], [near], is_boss).is_empty(),
		"no boss for an area whose table names none, nor for one a layer has")
	var d := {"areas": [near], "starts": []}
	ok(gates.areas_at(d.areas, Vector3(110, 0, 0)) == [7], "the area holds its boss's place")


class Fighter extends RefCounted:
	var all := {}
	var stats = null
	func monster(actor: int) -> Dictionary:
		return all.get(actor, {})


# What the strongholds asked for (docs/11 QD8): a kill by rank, a counter more is asked of than there is to fell, a gate that is used by
# being broken, a goal by the region of the map, foes asked for again, a message that waits at a place whose region is shown.
func _strongholds() -> void:
	var st := Store.new()
	var r = (await _play(st, quest([way([cb(0, [flt("AllowAny"), flt("MonsterRarity", {"eMonsterRarity": 4})])], 1)])))[0]
	r._post(0, {"actor": 9, "rarity": 0})
	var was: int = r.current
	r._post(0, {"actor": 9, "rarity": 4})
	ok(was == 0 and r.current == 1, "a kill that asks for a rank is not had by another's")
	var sum := cb(42, [], -1, 75)
	var feeds := cb(0, [flt("AllowAny"), flt("ActorGroup", {"gbidActorGroup": "0xa"})], -1, 100)
	feeds.dwFlags = 7
	feeds.unk_9c1ea4f = sum.dwUID
	for of_spawner in [false, true]:
		r = (await _play(st, quest([way([sum], 1), way([feeds])]), {"5:1": {"position": Vector3.ZERO, "sno": 9}, "5:2": {"position": Vector3.ONE, "sno": 9}}))[0]
		r._group_marks = {"0xa": ["5:1", "5:2"]}
		r._group_foes = {"0xa": ["5:1", "5:2"] + (["5:3"] if of_spawner else [])}
		r._post(0, {"actor": 9, "groups": ["0xa"]})
		was = r.current
		r._post(0, {"actor": 9, "groups": ["0xa"]})
		ok(was == 0 and r.current == (0 if of_spawner else 1), "a counter of 75 with two to fell: %s" % ("a spawner puts out more, it waits" if of_spawner else "full once both have fallen"))
	for attacks in [[], [1]]:
		r = (await _play(st, quest([way([cb(32, [flt("Player"), mark(5, 1)])], 1)]), {"5:1": {"position": Vector3.ZERO, "sno": 9}}))[0]
		r.hero.combat = Fighter.new()
		r.hero.combat.all = {9: {"attacks": attacks}}
		r._broken_used(9, Vector3.ZERO)
		ok(r.current == (1 if attacks.is_empty() else 0), "a thing to be used: %s" % ("broken, it is used" if attacks.is_empty() else "a foe of that place who falls is not"))
	r._monsters_asked = {"0:7": true, "10:7": true}
	r._ask_anew(0)
	ok(r._monsters_asked == {"10:7": true}, "a phase come to again asks for its own foes again")
	var place := cb(52, [flt("Player"), mark(5, 1)])
	place.eIndicatorType = 1
	r = (await _play(st, quest([way([cb(36, [flt("String", {"szString": "Begins"})])], 1), way([place])]), {"5:1": {"position": Vector3.ZERO, "sno": 9}}))[0]
	was = int(r._own_doing(0))
	r.counts[place.dwUID] = 1
	ok(was == 0 and r._own_doing(0), "a message waits till he is at the place whose region the map shows")
	ended += 1


func _rooms() -> void:
	var gates = load("res://viewer/world_gates.gd")
	var tile := func(role: String, x: float, cells := Vector2i.ONE) -> Dictionary: return {"scene": 900, "role": role, "position": Vector3(x, 0, 2), "cells": cells}
	var d := {"start": Vector3.ZERO, "chunks": [tile.call("entrance", 0.0), tile.call("arena", 32.0), tile.call("arena", 96.0), tile.call("filler", 160.0)]}
	ok(gates.end_room(d) == Vector3(112, 16, 2), "the farthest arena is the last room: %s" % str(gates.end_room(d)))
	d.chunks.append(tile.call("boss", 64.0, Vector2i(2, 3)))
	ok(gates.end_room(d) == Vector3(96, 48, 2) and gates.end_room({"chunks": []}) == Vector3.INF, "a boss's room comes before it")
	var kept = gates._renamed
	gates._renamed = null
	var st := RoomStore.new()
	var at := func(id: int, x: float) -> Dictionary: return {"nID": id, "snoname": {"sno": 77}, "ptBase": [], "transform": {"wp": [x, 0, 0], "q": {"x": 0, "y": 0, "z": 0, "w": 1}}}
	st.records = {40: {}, 41: {"tMarkerSet": [at.call(1, 0.0), at.call(2, 3.0)]}, 42: {"tMarkerSet": [at.call(1, 0.0), at.call(2, 90.0)]}}
	ok(gates._unlisted(st, [[900, 0, 0, 0]], {1: true}, [40]) == {1: PackedInt32Array([40])} and gates._unlisted(st, [[901, 0, 0, 0]], {1: true}, [40]).is_empty(),
		"a named set of a room's own is laid there, though the room does not list it")
	var asks := func(ms: int) -> Array:
		var c := cb(52, [flt("Player"), mark(ms, 2)])
		c["snoWorld"] = {"sno": 5}
		return [quest([way([c], 1)])]
	d.merge({"world": 5, "markers": {}, "end": gates.end_room(d)})
	gates.place_sets(st, d, asks.call(41))
	gates.place_sets(st, d, asks.call(42))
	ok(d.markers.has("41:2") and (d.markers["41:2"].position as Vector3).is_equal_approx(Vector3(99, 48, 2)) and not d.markers.has("42:2"),
		"a small set of no place stands in the last room, one wider than a cell does not")
	ok(gates.tile_scenes(st, [43], 5) == [902] and gates.tile_scenes(st, [43]).is_empty(),
		"a named set that more scenes list is of the newest one among the world's tiles: %s" % str(gates.tile_scenes(st, [43], 5)))
	var room := {"7:1": {"sno": 314, "position": Vector3(1, 2, 0)}, "7:19": {"sno": 5, "position": Vector3(3, 4, 0)}, "77:2": {"sno": 314, "position": Vector3.ONE},
		"8:1": {"sno": 5, "position": Vector3.ZERO}}
	ok(gates.start_beside(["8:1", "9:9", "7:19"], room) == {"at": Vector3(3, 4, 0), "start": Vector3(1, 2, 0)} and gates.start_beside(["8:1"], room).is_empty(),
		"the start that stands in the set of the one a phase goes on with is found, another set's is not")
	_area_rooms(gates, st, at)
	gates._pools = {}
	gates._renamed = kept
	ended += 1
