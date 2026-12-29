extends Node
# Who of the world's layers stands at the start and who comes later (scenes.gd _later_actors, _ambient_order; prologue.gd
# _quest_needs): those near the hero, those the quest names by actor, by marker or by actor group. Records made up.
# godot --headless --path . res://viewer/checks/check_late_actors.tscn
const Rules = preload("res://viewer/rules.gd")
var bad := 0


class Store extends RefCounted:
	var sets := {}
	func record_json(id: int) -> String: return JSON.stringify(sets.get(id, {}))
	func sno_name(id: int) -> String: return "NPC_%d" % id


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


class View extends "res://viewer/scenes.gd":
	func _who_is(_act: int) -> Dictionary: return {"npc": true}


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
	v.free()
	print("check_late_actors: %d failed" % bad)
	get_tree().quit(1 if bad > 0 else 0)
