extends SceneTree
## Check of how people behave in a talk: made-up records and people, and two of the game's own conversations.
##   godot --headless --path . --script res://viewer/checks/check_talk_acting.gd [-- <game dir> <definitions.json>]
const HERO := 47844
const A := 11      # a man of this world
const B := 12      # a woman
const C := 13
var passed := 0
var failed := 0
var Runner
var Acting
var Folk
var real = null
var at_line := []      # [node, who plays what and looks where] as each line begins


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
		return {"name": str(id)}
	func toc_entries(_g: int) -> Array:
		return []
	func actor_animations(_a: int) -> Dictionary:
		return {}


class Folks extends Node:
	var actors: Array = []
	var doors := {}
	func _facts(actor: int) -> Dictionary:
		return {"speaker": actor % 100, "npc": true}
	func _is_person(_a: int) -> bool:
		return true
	var make := Callable()
	var storage = null
	var stats = null      # (no records here: the follower stands by the rules)
	var sent := []
	func take_out(a: Dictionary) -> void:
		actors = actors.filter(func(o): return not is_same(o, a))
		a.node.free()
	func lead_soon(a: Dictionary, dest: Vector3) -> bool:
		return lead(a, dest)
	func lead(a: Dictionary, to: Vector3) -> bool:
		sent.append([a.actor, to])
		return true
	func _play(_a: Dictionary, _n: String) -> void: pass
	func speaker_actor(speaker: int, near := Vector3.INF) -> Dictionary:
		var best := {}
		for a in actors:
			if int(a.actor) % 100 == speaker and (a.node as Node3D).visible and (best.is_empty() or a.node.position.distance_to(near) < best.node.position.distance_to(near)):
				best = a
		return best


class Hero extends Node3D:
	signal arrived
	signal interacted(a: Dictionary)
	var controlled := true
	var speed := 5.0
	var ambient = null
	var combat = null
	var talk_spots: Array = []
	var level := 1


class View extends Node:
	var hero = null
	var ambient = null
	func _place_soon(items: Array, done: Callable) -> void:
		var a: Dictionary = ambient.make.call(int(items[0].actor), items[0].position)
		done.call([{"node": a.node}])


class Play extends Node:
	var view = null
	var runner = null
	var _changing := false


class Talks extends RefCounted:
	var parts := {}
	func refresh() -> void: pass
	func of_actor(_a: int) -> Array: return []
	func set_loaded(_s: Array) -> void: pass
	func has_part(conv: int, actor: int): return (actor % 100) in parts.get(conv, [])


func ok(cond: bool, what: String) -> void:
	if cond:
		passed += 1
		print("  ok    ", what)
	else:
		failed += 1
		print("  FAIL  ", what)


func lines(node: int, speaker: int, next := -1, target := 0, more := {}) -> Dictionary:
	var ref := {"sno": speaker, "name": "Player" if speaker == HERO else "S%d" % speaker}
	var d := {"__type": "ConversationLineSetNode", "dwNodeID": node, "dwNextNodeID": next, "snoSpeaker": ref, "flDurationAdjustment": 0.0,
		"unk_ecabee0": 1, "unk_b882e13": 1, "unk_f95422b": [],
		"arChildNodes": [{"__type": "ConversationLineNode", "dwNodeID": node + 100, "snoSpeaker": ref, "eSpeakerTarget": target, "ePlayerClass": -1}]}
	d.merge(more, true)
	return d


func _initialize() -> void:
	create_timer(50.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	_run()


func person(folk: Folks, actor: int, at: Vector3, stance := "") -> Dictionary:
	var node := Node3D.new()
	folk.add_child(node)
	node.position = at
	var p := AnimationPlayer.new()
	node.add_child(p)
	var lib := AnimationLibrary.new()
	for n in ["idle", "talk"]:
		var an := Animation.new()
		an.loop_mode = Animation.LOOP_LINEAR
		lib.add_animation(n, an)
	p.add_animation_library("", lib)
	p.play("idle")
	var a := {"actor": actor, "node": node, "player": p, "leading": false, "speed": 1.2, "path": PackedVector3Array(), "path_i": 0}
	if stance != "":      # as townsfolk.gd take() leaves him
		a["idle_own"] = Animation.new()
		a["stance_talk"] = stance == "talks"
		a["stance_low"] = stance == "sits"
	folk.actors.append(a)
	return a


func looks_at(a: Node3D, b: Node3D) -> bool:
	var to := b.position - a.position
	return absf(angle_difference(atan2(a.basis.x.y, a.basis.x.x), atan2(to.y, to.x))) < 0.05


func _whom() -> void:
	print("to whom a line is said")
	var two := [lines(1, A), lines(2, B), lines(3, A)]
	var c := {"arRootNodes": two}
	var order: Array = Acting.cast(c)
	ok(order.size() == 3, "the sets are read in order")
	ok(int(Acting.whom(order, two[0], true).sno) == B and int(Acting.whom(order, two[1], true).sno) == A, "two who talk speak to each other")
	var one := [lines(1, A)]
	ok(int(Acting.whom(Acting.cast({"arRootNodes": one}), one[0], true).sno) == HERO, "one alone in a panel talk speaks to the hero")
	ok(Acting.whom(Acting.cast({"arRootNodes": one}), one[0], false).is_empty(), "one alone in passing: not known")
	ok(int(Acting.whom(order, lines(1, A, -1, 8), false).sno) == HERO, "target 8: the hero")
	var three := [lines(1, A), lines(2, C), lines(3, B), lines(4, A, -1, 1), lines(5, A, -1, 3)]
	order = Acting.cast({"arRootNodes": three})
	var woman := func(s: int) -> int: return 1 if s == B else 0
	ok(int(Acting.whom(order, three[3], true, woman).sno) == C, "target 1: the man of the two")
	ok(int(Acting.whom(order, three[4], true, woman).sno) == B, "target 3: the woman")
	ok(not Acting.turns(lines(1, A, -1, 0, {"unk_b882e13": 0}), A), "flag 0: nobody turns by himself")
	var still := lines(1, A, -1, 0, {"unk_f95422b": [{"sno": B, "name": "x"}]})
	ok(Acting.turns(still, A) and not Acting.turns(still, B), "the listed one keeps still")
	ok(not Acting.plays(lines(1, A, -1, 0, {"unk_ecabee0": 0})) and Acting.plays(lines(1, A, -1, 0, {"unk_ecabee0": 0, "snonameAnim": {"name": "x"}})), "the Talk clip by itself, and a named one")


func runner_of(store, folk: Folks, hero: Hero):
	var r = Runner.new()
	r.storage = store
	r.hero = hero
	root.add_child(r)
	return r


func _run() -> void:
	await process_frame
	load("res://viewer/voice_lines.gd").finding = true
	Runner = load("res://viewer/quest_runner.gd")
	Acting = load("res://viewer/talk_acting.gd")
	Folk = load("res://viewer/townsfolk.gd")
	if Runner == null or Acting == null or Folk == null or not Runner.can_instantiate() or not load("res://viewer/followers.gd").can_instantiate():
		print("check_talk_acting: a script did not load")
		quit(2)
		return
	_whom()

	print("a panel talk: he who goes with the hero, and one who chants")
	var store := Store.new()
	store.records[900] = {"eConvType": 3, "arRootNodes": [lines(1, A, 2), lines(2, B, -1)]}
	store.words[900] = {"Line1.A": "One.", "Line2.B": "Two."}
	var hero := Hero.new()
	root.add_child(hero)
	var folk := Folks.new()
	folk.set_meta("townsfolk", true)
	hero.add_child(folk)
	hero.ambient = folk
	var layer := person(folk, 100 + A, Vector3(1, 0, 0))
	var with_him := person(folk, 200 + A, Vector3(0, 5, 0))
	with_him["with_hero"] = true
	with_him["leading"] = true
	var chants := person(folk, 100 + B, Vector3(8, 0, 0), "chants")
	var r = runner_of(store, folk, hero)
	var talks := Talks.new()
	talks.parts[900] = [A, B]
	r.talks = talks
	var said := []
	r.said.connect(func(_k, _w, text, at): said.append([text, at]))
	r._talk(900, "")
	for i in 200:      # the record and the words are read by the worker
		if not said.is_empty():
			break
		await process_frame
	ok(said.size() == 1 and is_same(said[0][1], with_him.node), "the line is his own, not of the nearer one in the layer")
	ok(with_him.player.assigned_animation == "idle", "he does not talk while he walks up")
	ok(chants.player.assigned_animation == "own_idle", "who chants stands as himself while the talk lasts")
	with_him.leading = false
	await create_timer(0.7).timeout
	ok(with_him.player.assigned_animation == "talk" and layer.player.assigned_animation == "idle", "there, he talks")
	ok(looks_at(with_him.node, chants.node) and looks_at(chants.node, with_him.node), "they face each other")
	ok(looks_at(hero, with_him.node), "the hero faces the one who speaks")
	var waited := 0.0
	while said.size() < 2 and waited < 6.0:
		await create_timer(0.05).timeout
		waited += 0.05
	await create_timer(0.6).timeout
	ok(said.size() >= 2 and chants.player.assigned_animation == "talk" and with_him.player.assigned_animation == "idle", "the other answers")
	ok(looks_at(hero, chants.node), "the hero turns to the other")
	while r.talking and waited < 12.0:
		await create_timer(0.05).timeout
		waited += 0.05
	await create_timer(0.7).timeout
	ok(chants.player.assigned_animation == "idle" and not chants.has("talk_idle"), "the talk over, he chants again")
	ok(absf(atan2(chants.node.basis.x.y, chants.node.basis.x.x)) < 0.05, "and is turned as before")
	ok(looks_at(with_him.node, chants.node), "he who goes with the hero is not turned back")

	print("one who sits")
	var sits := person(folk, 100 + C, Vector3(0, -3, 0), "sits")
	store.records[901] = {"eConvType": 3, "arRootNodes": [lines(1, C, -1)]}
	store.words[901] = {"Line1.C": "Three."}
	r._talk(901, "")
	await create_timer(0.8).timeout
	ok(sits.player.assigned_animation == "idle" and absf(sits.node.basis.x.y) < 0.01, "keeps his stance and does not turn")
	ok(looks_at(hero, sits.node), "the hero turns to him")

	print("who is there for a talk the phase has")
	var talk_with := func(actor: int) -> Dictionary:
		return {"arCallbackSets": [{"ptLink": [], "arCallbacks": [{"dwUID": 5, "tScriptMessageMap": {"eEventType": 11, "arEventFilters": [
			{"pMessageFilter": [{"snoActor": {"sno": actor}}]}, {"pMessageFilter": [{"snoConversation": {"sno": 900}}]}]}}]}]}
	r.heard.clear()
	r.phases = {1: talk_with.call(100 + B), 2: talk_with.call(100 + A), 3: {"arCallbackSets": []}}
	r.current = 1
	ok(r.talks_with(200 + A), "he has lines in it and the phase names the other")
	r.current = 2
	ok(not r.talks_with(200 + A), "not where the phase names another of his person")
	ok(is_same(r._one_who_speaks(A), layer), "whose lines they are then")
	r.current = 3
	ok(not r.talks_with(200 + A), "nor where the phase has no talk")

	print("he who goes with the hero stays for his lines")
	while r.talking:
		await process_frame
	folk.storage = store
	folk.make = func(actor: int, at: Vector3) -> Dictionary: return person(folk, actor, at)
	folk.take_out(with_him)
	var view := View.new()
	view.hero = hero
	view.ambient = folk
	var play := Play.new()
	play.view = view
	play.runner = r
	r.quest = {"arFollowers": [{"snoActor": {"sno": 200 + A}, "arPhases": [{"dwPhase": 4, "tSpawnBehavior": {"eFollowerSpawnMethod": 3, "tMarkerHandle": {"snoMarkerSet": {"sno": 7}, "nID": 1}}}]}]}
	r.markers = {"7:1": {"position": Vector3(12, 0, 0), "sno": 5, "name": "MarkerLocation"}}
	r.phases[4] = {"arCallbackSets": []}
	r.current = 4
	var goes = load("res://viewer/followers.gd").new()
	goes.play = play
	goes._process(1.0)
	var out: Dictionary = goes.out.get(200 + A, {})
	ok(not out.is_empty() and out.a != null and out.a.get("with_hero", false), "he comes, marked as one who goes with the hero")
	if not out.is_empty() and out.a != null:
		goes._process(1.0)
		ok(folk.sent.size() == 1, "he keeps up with the hero")
		out["errand"] = "7:1"      # and was sent to a place
		r.current = 1
		goes._process(1.0)
		ok(goes.out.has(200 + A) and folk.sent.size() == 1, "a phase that does not list him, with a talk of his: he waits where he was sent")
		r.heard[900] = true
		goes._process(1.0)
		ok(not goes.out.has(200 + A), "the talk had, he goes")
		r.heard.clear()
	goes.free()

	print("the peace over")
	chants["stance_peace"] = true
	chants["peace"] = true
	r._peace_over()
	ok(chants.has("idle_own"), "while it lasts he keeps the stance")
	chants.erase("peace")
	r._peace_over()
	ok(not chants.has("idle_own"), "then he has his own again")
	r.current = -1
	var args := OS.get_cmdline_user_args()
	if args.size() >= 2:
		await _records(args)
	print("check_talk_acting: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _records(args: PackedStringArray) -> void:
	print("the game's records")
	real = ClassDB.instantiate("SwStorage")
	if real == null or not real.open(args[0]) or not real.load_definitions(args[1]):
		ok(false, "the game opens")
		return
	var c = JSON.parse_string(real.record_json(580557))
	var order: Array = Acting.cast(c)
	var by_name := order.map(func(e): return String(e.speaker.name))
	ok(order.size() == 6 and by_name[0] == "NPC_QST_Lorath", "580557 has its six lines")
	var right := true
	for i in order.size():
		var to: Dictionary = Acting.whom(order, c.arRootNodes[i], true)
		right = right and String(to.get("name", "")) == ("NPC_QST_ELIAS" if by_name[i] == "NPC_QST_Lorath" else "NPC_QST_Lorath")
	ok(right, "Lorath and Elias speak to each other")
	var talks = load("res://viewer/talks.gd").new(real)
	ok(talks.has_part(580557, 447593) == true and talks.has_part(580557, 812864) == true and talks.has_part(580557, 576066) == false, "whose lines they are")
	var d: Dictionary = load("res://viewer/world_gates.gd").blank()
	load("res://viewer/world_gates.gd").collect(real, 577901, Transform3D.IDENTITY, d, {}, {}, 1)
	ok((d.actors as Array).any(func(a): return int(a.sno) == 812864 and int(a.stance) == 1413904), "Elias's marker gives him the chant")
	var folk = Folk.new(real)
	ok(not folk.is_female(812864), "he is a man")

	print("a clip read by the worker")
	var man := _real_person(447593)
	var job = folk.want_clip(man, "talk", Folk.TALK, true)
	ok(job is Dictionary, "his Talk clip is asked for")
	if job is Dictionary:
		var got := []
		var game := root.get_node("Game")
		var t0 := Time.get_ticks_usec()
		game.run(func(): return folk.read_clip(job), func(v): got.append(v))
		var worst := 0.0
		var last := Time.get_ticks_usec()
		while got.is_empty():
			await process_frame
			worst = maxf(worst, (Time.get_ticks_usec() - last) * 0.001)
			last = Time.get_ticks_usec()
		print("  read in %.0f ms, the longest frame meanwhile %.0f ms" % [(Time.get_ticks_usec() - t0) * 0.001, worst])
		t0 = Time.get_ticks_usec()
		ok(folk.put_clip(man, job, got[0]) and man.player.has_animation("talk"), "and is his (%.1f ms on the main thread)" % ((Time.get_ticks_usec() - t0) * 0.001))
		var twin := _real_person(447593)
		ok(folk.want_clip(twin, "talk", Folk.TALK, true) is bool, "another like him has it at once")
		# kept on disk: the same clip again, without the game's files
		t0 = Time.get_ticks_usec()
		var again = Folk.new(real).read_clip(job)
		var ms := (Time.get_ticks_usec() - t0) * 0.001
		ok(again is Animation and again.get_track_count() == got[0].get_track_count() and absf(again.length - got[0].length) < 0.001 and ms < 250.0, "read again in %.0f ms, the same" % ms)
		# with a clip of his own already there the marker's goes before it, and his comes back when he leaves the marker
		var own: Animation = man.player.get_animation("talk")
		var theirs := own.duplicate() as Animation
		ok(folk.take({"entry": man, "name": "he", "key": "-", "set_name": "-"}, {"talk": theirs, "idle": theirs.duplicate()}) and man.player.get_animation("talk") == theirs, "the marker's Talk before his own")
		Folk.own(man)
		ok(man.player.get_animation("talk") == own, "his own again once he leaves it")
		man.erase("left_marker")
	var none = folk.want_clip(man, "line_x", {"group": 29, "name": "AnimKey_NoSuch"}, true)
	ok(none is Dictionary and folk.read_clip(none) == null and not folk.put_clip(man, none, null) and folk.want_clip(man, "line_x", {"group": 29, "name": "AnimKey_NoSuch"}, true) is bool, "a clip he has not is not asked for again")

	print("who stands and who sits, on real skeletons")
	var sets := {}
	for e in real.toc_entries(8):
		sets[String(e.name)] = int(e.id)
	for t in [[812864, "NPC_Elias_Idle_Stand_Chant_Ritual_Sky_Campaign", false], [447593, "NPC_lorath_combat_2HT", false], [447593, "NPC_Idle_Stand_AroundFire", false],
			[447593, "NPC_Idle_Kneel_Prayer", true], [447593, "NPC_Idle_Sit_Chair_Upright", true], [447593, "NPC_Idle_Lay_OnBack_Sick", true], [447593, "NPC_Idle_Stand_Lean", false]]:
		var a := _real_person(int(t[0]))
		if a.is_empty() or not sets.has(t[1]):
			ok(false, "%s: read" % t[1])
			continue
		var m := {"entry": a, "actor": int(t[0]), "anim_set": sets[t[1]], "key": "-", "name": str(t[0]), "set_name": t[1]}
		var took: bool = folk.bones(m) and folk.take(m, folk.clips(m))
		ok(took and bool(a.stance_low) == bool(t[2]), "%s: %s, a talk clip of its own: %s" % [t[1], "low" if a.get("stance_low", false) else "stands", a.get("stance_talk", false)])
		ok(Folk.keeps_stance(a) == (bool(t[2]) or t[1] == "NPC_Idle_Stand_Lean"), "and %s in a talk" % ("keeps still" if Folk.keeps_stance(a) else "turns"))
		var skel: Skeleton3D = (a.node as Node3D).find_children("*", "Skeleton3D", true, false)[0]
		var idle: Animation = a.player.get_animation("idle")
		var far := 0.0
		var from: PackedVector3Array = Folk._pose(skel, idle)
		var end: PackedVector3Array = Folk._pose(skel, idle, idle.length)
		for i in from.size():
			far = maxf(far, from[i].distance_to(end[i]))
		ok(far < 0.12, "and its end is where it began (%.2f m)" % far)


# The actor's body and his own Neutral.
func _real_person(actor: int) -> Dictionary:
	var info: Dictionary = real.actor_animations(actor)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_buffer(real.model_glb(int(info.appearance), 0, 0), "", state) != OK:
		return {}
	var node := doc.generate_scene(state) as Node3D
	root.add_child(node)
	var found := node.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		return {}
	var p := AnimationPlayer.new()
	node.add_child(p)
	var lib := AnimationLibrary.new()
	lib.add_animation("idle", load("res://viewer/clip_anim.gd").build(real.animation_clip(int(info.animations.AnimKey_Neutral), int(info.appearance)), node, found[0])[0])
	p.add_animation_library("", lib)
	return {"actor": actor, "node": node, "player": p}
