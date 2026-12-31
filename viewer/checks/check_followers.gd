# Those who go with the hero, a quest's doors and what the foes hold, read from the game's records (docs/11 QD4j, QD4k;
# docs/10 "Things in their hands").
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_followers.gd -- <game dir> <definitions.json>
extends SceneTree


var ok := 0
var fail := 0


func _is(what: String, got, want) -> void:
	if got == want:
		ok += 1
	else:
		fail += 1
		print("FAIL %s: %s, not %s" % [what, got, want])


func _initialize() -> void:
	await process_frame      # (the autoloads are named from then on)
	var Combat = load("res://viewer/combat.gd")
	var Followers = load("res://viewer/followers.gd")
	var args := OS.get_cmdline_user_args()
	var s := SwStorage.new()
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("usage: -- <game dir> <definitions.json>")
		quit(2)
		return
	var c = Combat.new(s)
	const LORATH := 447593
	const HAND := 3636304447      # hp_rightweapon
	# Lorath goes to Elias (574680): out in 313, at no place told
	var quest = JSON.parse_string(s.record_json(574680))
	_is("the quest is read", quest is Dictionary, true)
	_is("Lorath is out in phase 313", Followers.of_phase(quest, 313).has(LORATH), true)
	_is("nobody is out in no phase", Followers.of_phase(quest, -5), {})
	_is("one person", Followers.person("NPC_QST_Lorath_Follower"), "NPC_QST_Lorath")
	_is("no follower's name", Followers.person("NPC_QST_Lorath_NonCombat"), "")
	var g: Dictionary = c.gaits(LORATH)
	_is("his paces", "%.1f %.1f %.1f" % [g.get("walk", 0.0), g.get("run", 0.0), g.get("sprint", 0.0)], "1.2 4.5 7.0")
	_is("he is no foe", c.monster(LORATH).is_empty(), true)
	_is("as an ally he has blows", (c.monster(LORATH, true).get("attacks", []) as Array).size() >= 2, true)
	_is("and is still no foe", c.monster(LORATH).is_empty(), true)
	var his: Array = c.carried(LORATH)
	_is("his polearm in his hand", his.size() == 1 and int(his[0].hardpoint) == HAND, true)
	# what foes hold: a crossbow, a sword; the fire skeleton's in a look of its own
	for e in [[187942, 1208165], [187941, 1207111]]:
		var held: Array = c.carried(e[0])
		_is("%d holds %d" % e, held.any(func(h): return int(h.app) == e[1] and int(h.hardpoint) == HAND and int(h.look) == 0), true)
	_is("a fire archer's crossbow has the fire's look", s.toc_entries(1).filter(func(t): return String(t.name) == "skeleton_ranged_fire").all(func(t):
		return c.carried(int(t.id)).any(func(h): return int(h.look) == c.look_index(1208165, 3783782))), true)
	# a shield some clips leave on the ground goes to the hand; a sword has no need of it
	var shield := -1
	for t in s.toc_entries(1):
		if String(t.name) == "skeleton_melee_shield_lightning":
			shield = int(t.id)
	var ai: Dictionary = s.actor_animations(shield)
	var info: Dictionary = s.model_info(int(ai.appearance))
	var clips := []
	for k in ["AnimKey_Neutral", "AnimKey_Run", String(c.monster(shield).attack.name)]:
		if ai.animations.has(k):
			clips.append(s.animation_clip(int(ai.animations[k]), int(ai.appearance)))
	for h in c.carried(shield):
		for p in info.hardpoints:
			if int(p.hash) == int(h.hardpoint):
				_is("%s is kept to the hand" % p.name, not load("res://viewer/held.gd").to_hand(info, p, clips).is_empty(), int(h.hardpoint) != HAND)
				break
	# one who goes first on a way that winds: first away from the place (at x 100), then round to it
	var F = load("res://viewer/followers.gd")
	var goes := {}
	for i in 21:
		F.ahead(goes, Vector3(-i, 0, 0), Vector3.ZERO, Vector3(100, 0, 0))
	_is("20 m on along his way he is ahead", F.ahead(goes, Vector3(-20, 0, 0), Vector3.ZERO, Vector3(100, 0, 0)) > 15.0, true)
	_is("the hero comes up to him", F.ahead(goes, Vector3(-20, 0, 0), Vector3(-14, 0, 0), Vector3(100, 0, 0)) < 8.0, true)
	_is("off his way the place decides", F.ahead(goes, Vector3(-20, 0, 0), Vector3(0, 30, 0), Vector3(100, 0, 0)) < 0.0, true)
	# Donan at the tomb (809146 phase 145): a talk leads on, told by his actor alone; a place named for him leads nowhere
	const DONAN := 538156
	var r = load("res://viewer/quest_runner.gd").new()
	r.quest = JSON.parse_string(s.record_json(809146))
	for p in r.quest.get("arQuestPhases", []):
		r.phases[int(p.dwUID)] = p
	r.current = 145
	r.markers = {"706996:91": {"position": Vector3.ZERO, "sno": -1, "name": ""}}
	_is("he goes to his place for the talk", r.errands(), {DONAN: "706996:91"})
	var his_talk := {}
	for cs in r.phases[145].arCallbackSets:
		for cb in cs.arCallbacks:
			if int(cb.tScriptMessageMap.eEventType) == 11:
				his_talk = cb
			elif r._comer(cb) == DONAN:
				r.counts[int(cb.dwUID)] = 0
	var he := {"actor": DONAN, "with_hero": true}
	_is("not talked to on his way", r._talks_as_follower(he, his_talk), false)
	for k in r.counts:
		r.counts[k] = 1
	_is("there he is", r._talks_as_follower(he, his_talk), true)
	_is("one of the town is not him", r._talks_as_follower({"actor": DONAN}, his_talk), false)
	# a message where only a place is shown: it waits till he is there (577813 phase 8, the cathedral)
	r.quest = JSON.parse_string(s.record_json(577813))
	for p in r.quest.get("arQuestPhases", []):
		r.phases[int(p.dwUID)] = p
	r.current = 8
	r.counts = {}
	r.markers = {}
	_is("no such place in this world: not waited for", r._own_doing(8), true)
	r.markers = {r._marker_of(r.phases[8].arCallbackSets[0].arCallbacks[0]): {"position": Vector3.ZERO, "sno": -1, "name": ""}}
	_is("the place is still to be reached", r._own_doing(8), false)
	r.counts = {int(r.phases[8].arCallbackSets[0].arCallbacks[0].dwUID): 1}
	_is("it is reached", r._own_doing(8), true)
	# the mark over one whom the phase sends somewhere goes with him
	var walker := Node3D.new()
	r.markers = {"1:2": {"position": Vector3(5, 0, 0), "sno": 9, "name": ""}}
	r.indicators = [Vector3(1, 1, 1), Vector3(5, 0, 0)]
	r._walkers = {"1:2": {"node": walker}}
	for x in [6.0, 7.0]:
		walker.position = Vector3(x, 0, 0)
		r._follow_led()
	_is("the mark goes with the walker", r.indicators, [Vector3(1, 1, 1), Vector3(7, 0, 0)])
	r.indicators = [Vector3(5, 0, 0)]
	r._follow_led()
	_is("and after the marks were set anew", r.indicators, [Vector3(7, 0, 0)])
	r._walkers = {}
	walker.free()
	r.free()
	# a companion told to stand while he comes down a ledge: his way is at its end then
	var A = load("res://viewer/ambient.gd").new()
	var body := Node3D.new()
	A.traversal = load("res://viewer/traversal.gd").new(s)
	var way := PackedVector3Array([Vector3.ZERO, Vector3(0, 1, -2), Vector3(0, 5, -2)])
	var link := {"kind": 7, "from": way[0], "to": way[1], "way": way.slice(0, 2)}
	var one := {"node": body, "player": null, "actor": 1, "path": way, "path_i": 1, "crossings": [link], "scale": Vector3.ONE}
	A._cross(one, 0.1)
	one.path_i = way.size()
	A._cross(one, 60.0)
	_is("he comes down where the ledge ends", [one.has("crossing"), body.position, one.path_i], [false, way[1], 3])
	one.path_i = 1
	body.position = Vector3.ZERO
	A._cross(one, 0.1)
	A._cross(one, 60.0)
	_is("not told to stand he goes on", [body.position, one.path_i], [way[1], 2])
	body.free()
	A.free()
	# the side a marker gives (docs/10): the escort through Caldeum, whose knights are foes by their kind
	var lay: Dictionary = s.marker_sets_layout(PackedInt32Array([764964]))
	var teams: Dictionary = lay.get("instance_teams", {})
	var of := {}
	for k in lay.instance_actors.size():
		if int(lay.instance_actors[k]) in [580902, 610819, 610820]:
			of.get_or_add(int(lay.instance_actors[k]), {})[int(teams.get(k, -1))] = true
	_is("the escort's sides", [of.get(580902), of.get(610819), of.get(610820)], [{2: true}, {2: true}, {2: true}])
	# one of the party who stopped a step from where his mark was last put can still be talked to (578010 phase 147)
	var R = load("res://viewer/quest_runner.gd").new()
	R.hero = load("res://viewer/hero.gd").new()
	R.hero.ambient = load("res://viewer/ambient.gd").new()
	var lorath := {"node": Node3D.new(), "actor": 446500, "marker_key": "764964:47"}
	R.hero.ambient.actors = [lorath]
	R.markers = {"764964:47": {"position": Vector3.ZERO, "sno": 446500, "name": "Lorath"}}
	var near := []
	for x in [0.3, 0.9, 1.2, 1.49, 30.0]:
		R.markers["764964:47"].position = Vector3.ZERO
		lorath.node.position = Vector3(x, 0, 0)
		R._marks_of_party()
		near.append(R.stands_at(lorath, "764964:47"))
	_is("wherever he stops he stands at his mark", near, [true, true, true, true, true])
	lorath.erase("with_hero")
	R.markers["764964:47"].position = Vector3.ZERO
	var over := []
	for z in [0.5, 1.0, 3.0]:      # the floor over a marker; the storey over it
		lorath.node.position = Vector3(0.2, 0, z)
		over.append(R.stands_at(lorath, "764964:47"))
	_is("on the floor over his marker he stands at it, a storey up he does not", over, [true, true, false])
	# the follower's own actor at a marker as well (Raheir at 1619469:220): not shown, but for one the phase's callback names
	var with_him = Followers.new()
	var follower := {"actor": 446500, "node": Node3D.new(), "with_hero": true}
	lorath.erase("with_hero")
	lorath.node.position = Vector3.ZERO
	_is("the same actor standing there is his double", with_him._his_double(R, lorath, 446500, follower), true)
	_is("he himself is not", with_him._his_double(R, follower, 446500, follower), false)
	_is("nor is another person", with_him._his_double(R, lorath, 1560810, follower), false)
	follower.node.free()
	with_him.free()
	lorath.node.free()
	R.hero.ambient.free()
	R.hero.free()
	R.free()
	# a small quest's set stands where a layer of the world has it (docs/11 QD4zl): the demons on the roofs
	var Gates = load("res://viewer/world_gates.gd")
	var held: Dictionary = s.layers_naming(PackedInt64Array([1024174]))
	_is("the layer that holds the set", 1193924 in Array(held.get(1024174, [])), true)
	var roof: Dictionary = Gates.blank()
	Gates.collect(s, 1193924, Transform3D.IDENTITY, roof)
	var stands: Array = (roof.markers as Dictionary).values().filter(func(m): return int(m.sno) == 1024172)
	_is("the small quest's mark is in it", stands.size() > 0, true)
	if not stands.is_empty():
		_is("on the roof", (stands[0].position as Vector3).distance_to(Vector3(241.7, -450.6, 31.2)) < 40.0, true)
	print("followers: ok %d, fail %d" % [ok, fail])
	quit(1 if fail > 0 else 0)
