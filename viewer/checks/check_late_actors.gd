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
	hero.position = Vector3(0, far - 10.0, 0)
	_say(v._late_part(v._late.pop_front()) == [1] and v._late.is_empty(), "and come when he does")
	v.hero = had
	hero.free()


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
