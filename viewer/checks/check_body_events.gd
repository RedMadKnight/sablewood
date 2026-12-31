# A check of what an effect group does to a body and to the picture, and of who turns to whom in a talk (docs/14_effects.md E7;
# body_events.gd, talk_turns.gd, more_effects.gd); then the game's own looks and talks. No window.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_body_events.gd -- <game dir> <definitions.json>
extends SceneTree

const BodyEvents = preload("res://viewer/body_events.gd")
const MoreEffects = preload("res://viewer/more_effects.gd")
const Turns = preload("res://viewer/talk_turns.gd")
const Curves = preload("res://viewer/effect_curves.gd")
var failed := 0
var holder: Node3D


func ok(cond: bool, what: String) -> void:
	failed += 0 if cond else 1
	print("  ok    " if cond else "  FAIL  ", what)


func _initialize() -> void:
	create_timer(100.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	await process_frame
	holder = Node3D.new()
	root.add_child(holder)
	_by_hand()
	_talk()
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check_body_events: cannot open the game")
		quit(2)
		return
	_by_the_game(s)
	print("check_body_events: %d failed" % failed)
	quit(1 if failed > 0 else 0)


# A body with one bone and one skinned mesh.
func body() -> Node3D:
	var n := Node3D.new()
	var sk := Skeleton3D.new()
	sk.add_bone("bone_0")
	var m := MeshInstance3D.new()
	m.mesh = BoxMesh.new()
	m.skin = Skin.new()
	n.add_child(sk)
	sk.add_child(m)
	m.skeleton = NodePath("..")
	return n


func shown(n: Node) -> int:
	return n.find_children("*", "MeshInstance3D", true, false).filter(func(m): return m.visible and not m.is_queued_for_deletion()).size()


func begin(ev: Dictionary, of: Node3D, look: Node = null):
	var m := MoreEffects.of_event(ev)
	var x = MoreEffects.begin(holder, {"nothing": true}, m, Callable(), 0, Transform3D.IDENTITY, Callable(), 1.0, Callable(), Callable(), of, look)
	if x != null:
		x.set_process(false)
	return x


func _by_hand() -> void:
	var b := body()
	holder.add_child(b)
	var mesh: MeshInstance3D = b.get_child(0).get_child(0)
	var f = begin({"__type": "TriggerEventFade", "fFadeOwner": 1, "tDuration": 2.0, "dwTriggerFlags": 8192}, b)
	f.step(1.0)
	ok(absf(mesh.transparency - 0.5) < 0.001, "a body fades over its time (%.2f)" % mesh.transparency)
	f.step(1.0)
	ok(mesh.transparency == 1.0 and f.is_queued_for_deletion(), "and stays gone")
	f = begin({"__type": "TriggerEventFade", "fFadeOwner": 1, "tDuration": 1.0, "dwTriggerFlags": 32}, b)
	f.step(1.0)
	ok(mesh.transparency == 0.0, "with flag 32 it comes in")
	var s = begin({"__type": "TriggerEventScreenFade", "tDuration": 1.0, "dwTriggerFlags": 32, "rgbaFadeColor": [255, 0, 0, 255]}, null)
	s.step(0.5)
	ok(s._sheet.color.is_equal_approx(Color(1, 0, 0, 0.5)), "the picture goes to the colour (%s)" % s._sheet.color)
	s.step(5.0)
	ok(not s.is_queued_for_deletion() and s._sheet.color.a == 1.0, "and stays so until let go")
	s.let_go()
	var from = begin({"__type": "TriggerEventScreenFade", "tDuration": 0.5, "dwTriggerFlags": 0, "rgbaFadeColor": [0, 0, 0, 255]}, null)
	from.step(0.6)
	ok(s.is_queued_for_deletion() and from.is_queued_for_deletion(), "one from the colour goes by itself")
	var look := {"__type": "TriggerEventChangeLookDuration", "tDuration": 2.0, "tLookLink": {"dwLookHash": 99}, "fAffectOwner": 1}
	var w = begin(look, b, body())
	ok(shown(b) == 1 and not mesh.visible, "another look stands for the body's meshes")
	w.step(2.0)
	ok(shown(b) == 1 and mesh.visible, "for its time")
	begin(look.merged({"__type": "TriggerEventChangeLook"}, true), b, body())
	begin(look, b, body())
	ok(shown(b) == 1 and not mesh.visible, "one look at a time")
	begin(look.merged({"__type": "TriggerEventCancelLook"}, true), b)
	ok(shown(b) == 1 and mesh.visible, "and it is taken off")
	var odd := body()
	(odd.get_child(0) as Skeleton3D).add_bone("bone_1")
	ok(begin(look, b, odd) == null and mesh.visible, "a look with other bones is left")
	ok(BodyEvents.look_of({"ptAppearanceLooks": [{"szLookName": 97}, {"szLookName": 99}]}, 99) == 1, "a look is found by its name")
	var e := MoreEffects.of_event({"__type": "TriggerEventOutroObject", "dwID": 50})
	ok(e.kind == "end" and e.id == 50 and not e.at_once, "an end names what it ends")


func _talk() -> void:
	var evs := [{"__type": "TriggerEventAddObject", "dwID": 1000, "eAddType": 1}, {"__type": "TriggerEventAddObject", "dwID": 1001, "eAddType": 3, "snoname": {"sno": 77}},
		{"__type": "TriggerEventPlayConversationLine", "dwConversationNodeID": 1, "tConditions": {"tDelay": 0.3}},
		{"__type": "TriggerEventPlayConversationLine", "dwConversationNodeID": 3, "tConditions": {"tDelay": 8.0}},
		{"__type": "TriggerEventObjectTurnToFace", "dwObjectID": 1001, "dwTargetID": 1000, "aThreshold": 0.4363, "unk_f1b6afc": PI, "tConditions": {"tDelay": 0.5}},
		{"__type": "TriggerEventObjectTurnToOriginalFacing", "dwObjectID": 1001, "tConditions": {"tDelay": 7.8}}]
	var t := Turns.read({"ptEffects": [{"tMsgTriggeredEvents": {"ptTriggerEvent": evs}}]})
	ok(t.size() == 2 and t[1][0].who == 77 and t[1][0].to == Turns.HERO and absf(t[1][0].at - 0.2) < 0.001, "a turn belongs to its line (%s)" % t.get(1))
	ok(t[3][0].what == "back" and absf(t[3][0].at + 0.2) < 0.001, "one just before a line to that one")
	var home := Basis.IDENTITY
	ok(absf(Turns.by_how_much(Transform3D.IDENTITY, t[1][0], Vector3(0, 3, 0), home) - PI / 2.0) < 0.001, "he turns to whom he is told")
	ok(Turns.by_how_much(Transform3D.IDENTITY, t[1][0], Vector3(3, 1, 0), home) == 0.0, "not for less than the threshold")
	ok(absf(Turns.by_how_much(Transform3D(Basis(Vector3(0, 0, 1), 1.0), Vector3.ZERO), t[3][0], Vector3.ZERO, home) + 1.0) < 0.001, "and back")


func _by_the_game(s) -> void:
	var t0 := Time.get_ticks_msec()
	var count := {"turn": 0, "look": 0, "back": 0}
	var talks := 0
	var looks := 0
	var known := 0
	var gone := 0
	var events := {}
	var ids: Array = s.toc_entries(14)
	for n in range(0, ids.size(), 40):
		if Time.get_ticks_msec() - t0 > 40000:
			break
		var g := Curves.record(s, int(ids[n].id))
		var t := Turns.read(g)
		talks += 1 if not t.is_empty() else 0
		for l in t:
			for e in t[l]:
				count[e.what] += 1
		for item in g.get("ptEffects") if g.get("ptEffects") is Array else []:
			var told = item.get("tMsgTriggeredEvents")
			for ev in told.get("ptTriggerEvent") if told is Dictionary and told.get("ptTriggerEvent") is Array else []:
				var m := MoreEffects.of_event(ev)
				if m.is_empty():
					continue
				events[m.kind] = int(events.get(m.kind, 0)) + 1
				if m.kind == "look" and int(m.appearance) > 0 and int(m.id) != 0:
					var rec := Curves.record(s, int(m.appearance))
					if rec.is_empty():       # (an appearance the installed game does not have)
						gone += 1
						continue
					looks += 1
					known += 1 if BodyEvents.look_of(rec, int(m.id)) >= 0 else 0
	ok(talks > 20 and count.turn > 50 and count.look > 50, "%d talks of the game with their turns and looks: %s" % [talks, count])
	ok(looks > 0 and known >= looks * 0.9, "%d of %d looks with an appearance are among its looks (%d more: no such appearance)" % [known, looks, gone])
	print("        events understood: %s; %d ms" % [events, Time.get_ticks_msec() - t0])
