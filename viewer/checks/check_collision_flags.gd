extends Node
## Check of collision_flags.gd on the game's records: who holds whom up, and that the hero's evade and jumps go by their powers.
##   godot --headless --path . viewer/checks/check_collision_flags.tscn -- <game> <definitions.json>
const Flags = preload("res://viewer/collision_flags.gd")
const Stats = preload("res://viewer/stats.gd")
const Hero = preload("res://viewer/hero.gd")
var bad := 0


class Crowd extends Node:
	var actors := []
	func near(_p, _r): return actors
	func flags_of(a): return a.get("coll")
	func harmable(a): return a.get("foe", false)
	func life_of(_a): return 10.0


func _say(ok: bool, what: String) -> void:
	print(("ok   " if ok else "BAD  ") + what)
	bad += 0 if ok else 1


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var st = ClassDB.instantiate("SwStorage")
	st.open(args[0])
	st.load_definitions(args[1])
	var by_name := {}
	for e in st.toc_entries(127):
		by_name[String(e.name)] = Flags.of_settings(st, {"snoCollision": {"sno": int(e.id)}})
	_say(by_name.size() >= 60 and not by_name.values().has(null), "%d settings read" % by_name.size())
	var me: Vector2i = by_name.Player_Default
	_say(Flags.meets(me, by_name.monster_default), "a monster holds the hero up")
	_say(not Flags.meets(me, by_name.NPC_Moving) and not Flags.meets(me, by_name.NPC_Static), "the people do not")
	_say(not Flags.meets(me, by_name.Player_Pet, true), "nor his own pet")
	_say(Flags.meets(by_name.monster_default, by_name.Player_Pet), "but it holds a monster up")
	_say(Flags.meets(me, by_name.Chest_Default) and not Flags.meets(me, by_name.QuestChest_NOCollision_Default), "a chest does, one without collision does not")
	_say(Flags.meets(by_name.Flippy_Standard, by_name.Chest_Default) and not Flags.meets(me, by_name.Flippy_Standard), "loot keeps off chests, the hero walks over it")
	_say(not Flags.meets(null, me) == false, "one not known holds everybody up")
	var stats = Stats.new(st)
	var hero_actor := 176832
	var facts: Dictionary = stats.facts(hero_actor)
	_say(facts.get("coll") == me, "the barbarian's own settings are Player_Default: %s" % facts.get("coll"))
	var evade: Dictionary = stats.evade(hero_actor)
	_say(evade.get("coll") is Vector2i and not Flags.meets(evade.coll, by_name.monster_default) and Flags.meets(evade.coll, by_name.Gizmo_EvadeBlocking_Standard),
		"an evade goes through monsters, not through what blocks it: %s" % evade.get("coll"))
	for id in {"Barbarian_Leap": 0, "Rogue_Dash": 0, "Barbarian_Charge": 0, "Sorcerer_Teleport": 0}:
		for e in st.toc_entries(29):
			if String(e.name) == id:
				var c = Flags.of_power(st, JSON.parse_string(st.record_json(int(e.id))))
				_say(c is Vector2i and not Flags.meets(c, by_name.monster_default), "%s goes past monsters: %s" % [id, c])
	# the hero among them
	var crowd := Crowd.new()
	var h = Hero.new()
	h.ambient = crowd
	h.coll = me
	h.evade_use = evade
	for who in [["monster_default", true, true, false], ["NPC_Moving", false, false, false], ["Gizmo_EvadeBlocking_Standard", false, true, true]]:
		var n := Node3D.new()
		add_child(n)
		crowd.actors = [{"node": n, "radius": 0.5, "coll": by_name[who[0]], "foe": who[1], "player": null}]
		_say((h._out_of_bodies(Vector3(0.1, 0, 0)) != Vector3(0.1, 0, 0)) == who[2], "%s: on foot %s" % [who[0], "held up" if who[2] else "walked through"])
		h.evading = 0.3
		_say((h._out_of_bodies(Vector3(0.1, 0, 0)) != Vector3(0.1, 0, 0)) == who[3], "%s: in an evade %s" % [who[0], "held up" if who[3] else "gone through"])
		h.evading = 0.0
		n.queue_free()
	h.free()
	crowd.free()
	print("check_collision_flags: %s" % ("all well" if bad == 0 else "%d bad" % bad))
	get_tree().quit(1 if bad > 0 else 0)
