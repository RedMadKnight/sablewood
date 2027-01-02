extends Node
# Who of the world's layers stands at the start and who comes later (scenes.gd _later_actors, _ambient_order; prologue.gd
# _quest_needs): those near the hero, those the quest names by actor, by marker or by actor group. Records made up.
# godot --headless --path . res://viewer/checks/check_late_actors.tscn
const Rules = preload("res://viewer/rules.gd")
const Pool = preload("res://viewer/pool.gd")
var bad := 0


class Store extends RefCounted:
	var sets := {}
	func record_json(id: int) -> String: return JSON.stringify(sets.get(id, {}))
	func sno_name(id: int) -> String: return "NPC_%d" % id
	func set_texture_max_size(_px: int) -> void: pass


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


class View extends "res://viewer/scenes.gd":
	func _who_is(_act: int) -> Dictionary: return {"npc": true}
	# one clip of one bone, 3 keys, for an actor whose model's bones are known
	func _read_ambient_one(act: int, _fight, _whom: Dictionary, _known: Dictionary, amb: Dictionary, _l: int, _tex: int, _no_cap := false) -> void:
		var clip := {"fps": 30.0, "keys": 3, "length": 0.1, "loop": true, "tracks": [{"bone": "b", "rotation": PackedFloat32Array([0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1]),
			"translation": PackedFloat32Array([0, 0, 0, 1, 0, 0, 2, 0, 0]), "scale": PackedFloat32Array()}]}
		amb[act] = {"app": 1, "look": 0, "idle": clip}


func _begin(v) -> void:
	v._amb_clips = {}
	v._late_queue = []
	var u := {"key": "1:0", "holder": v.world, "layout": {}, "all": [0], "acts": {21: true}, "at": [Vector2.ZERO]}
	v._late = [u]
	v._late_fight = self
	v.tex_max = 0
	v._stream_models["1:0"] = null
	v._late_read([u], 10.0)


# A late actor's clips are animations when he is to be placed, made by the reader itself or beside it.
func _animations(v, beside: bool) -> void:
	Rules._own["load.second_reader"] = beside
	v._leaving = false
	if v.world == null:
		v.world = Node3D.new()
	v._rigs["1:0"] = [NodePath("s"), {"b": 0}, {}]
	var one := Node3D.new()
	v._late = []
	v._late_add(range(4).map(func(k): return {"key": "9:0", "holder": one, "layout": {}, "i": k, "actor": 30 + k / 2, "at": Vector3.ZERO}))
	_say(v._late.size() == 2 and v._late.all(func(u): return u.acts.size() == 1 and u.all.size() == 2), "kinds that share one body are read one at a time: %d of 2" % v._late.size())
	v._late = []
	one.free()
	_begin(v)
	var task := false
	for i in 300:
		await get_tree().process_frame
		task = task or v._late_task >= 0
		if v._late_task >= 0 and Pool.ended(v._late_task):
			_say(Game.worker_free(), "the reader of the game's files is free meanwhile")
			Pool.take(v._late_task)
			v._late_task = -1
			v._late_take(v._late_made)
			v._late_made = {}
		if v._late_job.is_empty():
			break
	var made: Dictionary = (v._amb_clips.get(21, {}) as Dictionary).get("anims", {}).get("made", {})
	_say(task == beside and made.has("idle") and (made.idle as Animation).get_track_count() == 2 and v._late_queue.size() == 1 and v._late.is_empty(),
		"a late actor's clips are animations, %s" % ("made beside the reader" if beside else "made by the reader"))


# Of one kind only those the hero comes to are put down; the others wait, but for one the quest has a talk with.
func _within_reach(v) -> void:
	var had = v.hero
	var hero: Node3D = load("res://viewer/hero.gd").new()
	v.hero = hero
	hero.talk_spots = [Vector3(900, 0, 0)]
	v._late = []
	var far: float = v.LATE_REACH + v.LATE_ROOM + 50.0
	var u := {"key": "7:0", "holder": v, "layout": {}, "all": [0, 1, 2], "acts": {40: true}, "at": [Vector2(5, 0), Vector2(0, far), Vector2(900, 0)]}
	var now: Array = v._late_part(u)
	_say(v.LATE_REACH > 0.0 and now == [0, 2] and v._late.size() == 1 and v._late[0].all == [1] and v._late[0].at == [Vector2(0, far)], "those out of reach wait: put down %s" % str(now))
	# a place the quest waits at is looked up once, and again when the places change
	var seen := []
	for spots in [[Vector3(900, 0, 0)], [Vector3(901, 1, 0)], [Vector3(0, 0, 0)], [], [Vector3(899, 0, 0)]]:
		hero.talk_spots = spots
		v._late_spots()
		seen.append(v._late_named(u))
	_say(seen == [true, true, false, false, true], "a quest's place among theirs, as the places change: %s" % str(seen))
	hero.talk_spots = []
	hero.position = Vector3(0, far - 10.0, 0)
	_say(v._late_part(v._late.pop_front()) == [1] and v._late.is_empty(), "and come when he does")
	v.hero = had
	hero.free()


# One out of reach is not looked at again till the hero has gone that far; he is read once he comes, or the quest waits there.
class Looks extends View:
	var read := []
	func _late_read(units: Array, _ms: float) -> void:
		read.append_array(units.map(func(u): return u.key))
		_late = _late.filter(func(u): return not (u in units))


func _asleep() -> void:
	Rules.for_now("load.far_actors_free_mb", 0.0)      # (whatever memory this computer has free)
	var v := Looks.new()
	v.hero = load("res://viewer/hero.gd").new()
	var out: float = v.LATE_REACH + 100.0
	var at := {"near": Vector2(5, 0), "ahead": Vector2(0, out), "named": Vector2(-out * 3.0, 0), "gone": Vector2(0, out)}
	var dead := Node3D.new()
	for k in at:
		v._late.append({"key": k, "holder": dead if k == "gone" else v, "layout": {}, "all": [0], "acts": {}, "at": [at[k]]})
	dead.free()
	var look := func():
		v.read = []
		v._late_t = 0.0
		v._late_idle = 99
		v._late_gave = false
		v._late_tick(1.0)
		return v.read.duplicate()
	var got := [look.call(), look.call()]
	var slept: bool = v._late.size() == 2 and v._late.all(func(u): return u.has("asleep"))
	for y in [50.0, 99.0, 101.0]:      # (a step at a time)
		v.hero.position = Vector3(0, y, 0)
		got.append(look.call())
	v.hero.talk_spots = [Vector3(-out * 3.0, 0, 0)]
	got.append(look.call())
	_say(slept and got == [["near"], [], [], [], ["ahead"], ["named"]], "those out of reach sleep till he comes or the quest waits there: %s" % str(got))
	v.hero.free()
	v.free()


# Those beside him who waited long for the worker are read as soon as it is free, the nearest first; not before, and none far off.
func _starved() -> void:
	Rules.for_now("load.near_actors_wait", 1.0)
	var v := Looks.new()
	v.hero = load("res://viewer/hero.gd").new()
	var got := []
	var turn := func(waited: int):
		v.read = []
		v._late_since = Time.get_ticks_msec() - waited
		v._late_turn()
		got.append(v.read.duplicate())
	var fill := func():
		v._late = [["far", v.FAR_FROM + 20.0], ["beside", 9.0], ["nearest", 3.0]].map(func(k): return {"key": k[0], "holder": v, "layout": {}, "all": [0], "acts": {}, "at": [Vector2(k[1], 0)]})
	fill.call()
	turn.call(5000)          # (not in the scene)
	add_child(v)
	v.set_process(false)
	v.set_physics_process(false)
	turn.call(200)
	turn.call(5000)
	turn.call(5000)
	_say(got == [[], [], ["nearest", "beside"], []] and v._late.size() == 1, "those beside him who waited too long come before the others' turn: %s" % str(got))
	v._late = []
	v._late_since = 0
	v._late_turn()
	_say(Time.get_ticks_msec() - v._late_since < 1000, "with none to come nobody has waited")
	v.hero.free()
	v.hero = null
	v.free()


# One of the world's layers far behind the hero goes and waits to be read again; one somebody has a use for stays.
class Folk extends Node3D:
	var actors := []
	func drop_left() -> void:
		for a in actors.filter(func(x): return x.get("left_behind", false)):
			a.node.free()
		actors = actors.filter(func(x): return not x.get("left_behind", false))


func _left_behind(v) -> void:
	var had := [v.hero, v.ambient, v.quest_actors, v.quest_places]
	v.hero = load("res://viewer/hero.gd").new()
	v.quest_actors = {52: true}
	v.quest_places = [Vector2(300, 3)]
	var folk := Folk.new()
	v.ambient = folk
	v._late = []
	v._layer_stood = []
	var far: float = maxf(v.LAYER_FAR, v.LATE_REACH + 2.0 * v.LATE_ROOM) + 20.0
	# 50 far and free, 51 far and leading, 52 far and named by the quest, 53 far at a place of the quest, 54 near, 55 a body, no actor,
	# 56 far, but he came after the hero
	var layout := {"world_layers": true, "instances": PackedInt32Array([1, 2, 3, 4, 5, 6, 7]), "looks": PackedInt32Array([0, 0, 0, 0, 0, 0, 0]),
		"instance_actors": PackedInt32Array([50, 51, 52, 53, 54, 55, 56])}
	v.quest_places = [Vector2(far, 1)]
	var at := [Vector2(0, far), Vector2(0, -far), Vector2(-far, 0), Vector2(far, 0), Vector2(100, 0), Vector2(0, far + 5), Vector2(0, far + 9)]
	for i in 7:
		var n := Node3D.new()
		n.position = Vector3(at[i].x, at[i].y, 0) if i != 6 else Vector3(9, 9, 0)
		v._layer_stood.append({"node": n, "key": "%d:0" % (i + 1), "layout": layout, "holder": v, "i": i, "actor": 50 + i, "at": at[i]})
		if i != 5:
			folk.actors.append({"node": n, "actor": 50 + i, "home": Vector3(at[i].x, at[i].y, 0)})
	folk.actors[1]["leading"] = true
	v._layer_t = 0.0
	v._layer_tick(1.0)
	var stand: Array = v._layer_stood.map(func(s): return s.actor)
	_say(v.LAYER_FAR > 0.0 and stand == [51, 52, 53, 54, 56] and folk.actors.map(func(a): return a.actor) == [51, 52, 53, 54, 56], "far behind they go, but for those in use: %s stand" % str(stand))
	var waits: Array = v._late.map(func(u): return [u.key, u.all, u.at])
	_say(waits == [["1:0", [0], [at[0]]], ["6:0", [5], [at[5]]]], "and wait to be read again: %s" % str(waits))
	v._always_keys = {}
	v._always_acts = {}
	v._layer_keeps(layout)
	_say(v._always_keys.keys() == ["3:0"] and v._always_acts.keys() == [52], "of their models those the quest names stay: %s" % str(v._always_keys.keys()))
	var spare := {}
	for k in ["1:0", "2:0", "3:0"]:
		spare[k] = Node3D.new()
	v._stream_models = spare
	v._amb_clips = {50: {}, 51: {}, 52: {}}
	v._late = []
	v._late_queue = []
	v._models_let_go()
	_say(v._stream_models.keys() == ["2:0", "3:0"] and v._amb_clips.keys() == [51, 52], "models and clips of a kind nobody stands of go: %s, %s" % [v._stream_models.keys(), v._amb_clips.keys()])
	for m in v._stream_models.values() + v._models_dying:
		m.free()
	for a in folk.actors:
		a.node.free()
	v._stream_models = {}
	v._models_dying = []
	v._layer_stood = []
	v._always_layouts = []
	v.ambient = null
	folk.free()
	v.hero.free()
	v.hero = had[0]
	v.ambient = had[1]
	v.quest_actors = had[2]
	v.quest_places = had[3]


# The spawners' monsters are read ahead one a job, and not while the ground has its turn.
class Spawners extends View:
	var jobs := []
	var ground := true
	func _ground_has_turn() -> bool: return ground
	func warm_actors(actors: Array) -> bool:
		jobs.append(actors)
		for a in actors: _amb_clips[a] = {}
		return true


func _spawners() -> void:
	var v := Spawners.new()
	v.no_ambient = true
	add_child(v)
	v.set_process(false)
	var made: bool = v.world == null
	if made: v.world = Node3D.new()
	v._amb_clips[62] = {}
	v.spawn_ahead = [60, 61, 62, 0, 63]
	v.warm_spawners()
	var held: bool = v.jobs.is_empty()
	v.ground = false
	v.warm_spawners()      # (a second call ends the first: nobody is read twice)
	await get_tree().create_timer(1.6).timeout
	_say(held and v.jobs == [[60], [61], [63]], "the spawners' monsters one a job, after the ground's turn: %s" % str(v.jobs))
	if made:
		v.world.free()
		v.world = null
	v.free()


# What a world left behind held goes in parts, each node once.
func _old_world() -> void:
	var old = load("res://viewer/old_world.gd").new()
	var before := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	Rules.flag("load.old_world_in_parts", true)
	Rules._own["load.old_world_ms"] = 1.0
	add_child(old)
	var tops := []
	for i in 40:
		var top := Node3D.new()
		for k in 60:
			var one := Node3D.new()
			for j in 3:
				one.add_child(Node3D.new())
			top.add_child(one)
		tops.append(top)
	old.take(tops)
	old.take([Node3D.new(), null])
	var list := range(3000)
	var by := {}
	for i in 3000:
		by[i] = {"n": i}
	old.let_go([list, by, {}])
	var frames := 0
	while is_instance_valid(old) and frames < 2000:
		frames += 1
		await get_tree().process_frame
	Rules._own.erase("load.old_world_ms")
	_say(frames > 2 and frames < 2000 and tops.all(func(n): return not is_instance_valid(n)) and list.is_empty() and by.is_empty() and int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) <= orphans \
		and int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) <= before, "an old world goes in parts: %d frames" % frames)


func _ready() -> void:
	var Prologue = load("res://viewer/prologue.gd")
	var store := Store.new()
	store.sets[7] = {"tMarkerSet": [{"nID": 4, "ptBase": [{"ptServerData": [{"arActorGroups": ["0x10"]}]}]}, {"nID": 5, "ptBase": [{"ptServerData": [{"arActorGroups": ["0x11"]}]}]}]}
	Game.storage = store
	# actor 11 near, 12 named, 13 at a named marker, 14 of a named group, 15 of another group, 16 of none; 11 again far off
	var q := {"arQuestPhases": [{"dwUID": 1, "arCallbackSets": [{"arCallbacks": [
		{"hMarker": {"snoMarkerSet": {"sno": 7}, "nID": 3}},
		{"arMessages": [{"snoActor": {"sno": 12}}, {"snoActor": {"sno": -1}}]}]}]}]}
	var marks := {}
	var at := [[11, 10], [12, 200], [13, 300], [14, 400], [15, 500], [16, 600], [11, 700]]
	var acts := PackedInt32Array()
	var xf := PackedFloat32Array()
	for k in at.size():
		acts.append(at[k][0])
		xf.append_array([at[k][1], 0, 0, 0, 0, 0, 1, 1, 1, 1])
		marks["7:%d" % (k + 1)] = {"position": Vector3(at[k][1], 0, 0), "sno": at[k][0]}
	Prologue._groups_of_quest[hash(q.arQuestPhases)] = {0x10: [-1, [7, 8]]}
	var needs: Dictionary = Prologue._quest_needs(q, marks, PackedInt32Array([7]))
	_say(needs.actors.keys() == [12], "the actor the quest names: %s" % str(needs.actors.keys()))
	_say(needs.places == [Vector2(300, 0), Vector2(400, 0)], "the places of its marker and of its group: %s" % str(needs.places))
	var v := View.new()
	v.play = true
	v.play_at = Vector2.ZERO
	v.quest_actors = needs.actors
	v.quest_places = needs.places
	var layout := {"world_layers": true, "instance_actors": acts, "transforms": xf, "chunk": {"position": Vector3.ZERO, "rotation": Quaternion.IDENTITY}}
	Rules.flag("load.layers_later", true)
	Rules._own["load.layers_later"] = true
	layout["later_actors"] = v._later_actors(layout)
	_say(layout.later_actors.keys() == [4, 5, 6], "later come those the quest does not name: %s" % str(layout.later_actors.keys()))
	var order: Array = v._ambient_order([layout])
	_say(order[1].keys() == [11, 12, 13, 14] and not (15 in order[0]) and not (16 in order[0]), "and only their clips wait: %s" % str(order[0]))
	Rules._own["load.layers_later"] = false
	_say(v._later_actors(layout).is_empty(), "without the rule all stand at the start")
	_within_reach(v)
	_asleep()
	_starved()
	_left_behind(v)
	await _old_world()
	await _spawners()
	await _animations(v, true)
	await _animations(v, false)
	# the view goes while they are made
	_begin(v)
	while v._late_task < 0 and not Game.worker_free():
		await get_tree().process_frame
	v._leaving = true
	v._late_end()
	_say(v._late_task < 0 and v._late_made.is_empty(), "the view goes: the task is waited for")
	v.world.free()
	v.free()
	print("check_late_actors: %d failed" % bad)
	get_tree().quit(1 if bad > 0 else 0)
