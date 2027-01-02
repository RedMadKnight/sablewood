# The states of the world (world_states.gd): who asks for them, what turns them, that what stands under one stands with it, and the save.
#
#   Godot --headless --path <repo> res://viewer/checks/check_world_states.tscn -- <game dir> <definitions.json>
extends Node

const WorldStates = preload("res://viewer/world_states.gd")
const PlayFacts = preload("res://viewer/play_facts.gd")
const Conditions = preload("res://viewer/quest_conditions.gd")
const SaveGame = preload("res://viewer/save_game.gd")
const Rules = preload("res://viewer/rules.gd")
const LAND := "Scos_Highlands (Bounties)"          # a land's set with the places of its whispers
const RITUAL := "Bounty_Ritual_Tier2_Scos_Highlands"   # the state and the condition of one have the same name

var _bad := 0
var _good := 0


func ok(cond: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	_good += 1 if cond else 0
	_bad += 0 if cond else 1


# The world that stands, for prologue.gd: what is put down in it.
class World extends Node3D:
	var auto_world := 0
	var layer_sets := PackedInt32Array()
	func add_layers(sets: Array) -> void:
		layer_sets.append_array(PackedInt32Array(sets))


func _ready() -> void:
	_run.call_deferred()


# The layers of the land he is in, by the play's own call.
func _land_laid(play) -> Array:
	play._land_layers_again()
	for i in 3000:
		await get_tree().process_frame
		if Game.worker_free():
			break
	await get_tree().process_frame
	return Array(play.view.layer_sets)


func _named(s, group: int, name: String) -> int:
	for e in s.toc_entries(group):
		if String(e.name) == name:
			return int(e.id)
	return -1


# How many of the set's things stand now, by the core, as the scene asks it. (The condition of each is its marker's and its layer's,
# "Campaign_Public", in one: an id only this process knows.)
func _stand(s, layout: Dictionary) -> int:
	return Array(layout.get("instance_conditions", PackedInt32Array())).filter(func(c): return s.condition_holds(int(c))).size()


func _run() -> void:
	await get_tree().process_frame
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("usage: -- <game dir> <definitions.json>")
		get_tree().quit(2)
		return
	Game.storage = s
	for r in [["world.whispers", true], ["world.whispers_each", 3], ["world.whispers_seconds", 3600.0], ["world.states_set", ""], ["vendors.season", "Eternal"]]:
		Rules.for_now(r[0], r[1])

	print("the records")
	WorldStates.read(s)
	ok(WorldStates.names.size() == s.toc_entries(WorldStates.STATES).size() and WorldStates.names.size() > 800, "all the states are known by name (%d)" % WorldStates.names.size())
	ok(WorldStates.groups.size() > 50 and WorldStates.groups.all(func(g): return not g.tasks.is_empty()), "the whispers' groups are read, each with tasks (%d)" % WorldStates.groups.size())
	var part := {}
	while not PlayFacts.read(s, part, 1000):
		pass
	var ritual := _named(s, 51, RITUAL)
	var state := int(WorldStates.names.get(RITUAL, -1))
	ok(ritual > 0 and state > 0, "the ritual's state and condition (%d, %d)" % [state, ritual])
	var unlock := _named(s, 31, "Bounty_Unlock_Quest")

	print("the whispers")
	var states = WorldStates.new()
	var before := {"progress": {}, "world": 1}
	ok(not states.turn(before) and WorldStates.values.is_empty(), "before the quest that opens them none is on")
	ok(not states.turn({"progress": {unlock: [2, 17]}, "world": 1}) and WorldStates.values.is_empty(), "nor while it goes on")
	var after := {"progress": {unlock: [3, -1]}, "world": 1}
	ok(states.turn(after) and not WorldStates.values.is_empty(), "once it is done some are (%d)" % WorldStates.values.size())
	var most := 0
	for g in WorldStates.groups:
		most = maxi(most, (g.tasks as Array).filter(func(t): return WorldStates.of(int(t[0])) == int(t[1])).map(func(t): return t[0]).size())
	ok(most >= 1 and most <= 3, "no group has more than three of its own (%d)" % most)
	ok(not WorldStates.tasks_on().is_empty(), "the tasks that are on have their quests (%d)" % WorldStates.tasks_on().size())
	var dealt: Dictionary = WorldStates.values
	ok(not states.turn(after) and WorldStates.values == dealt, "asked again in the same hour: the same")
	states.tick(3600.0)
	ok(states.turn(after) and WorldStates.values != dealt, "an hour of play later: others")

	print("what stands by a state")
	var land := _named(s, 24, LAND)
	var layout: Dictionary = s.marker_sets_layout(PackedInt32Array([land])) if land > 0 else {}
	s.set_quest_progress({unlock: [3, -1], "public": true})
	s.open_conditions(PackedInt32Array())
	var bare := _stand(s, layout)
	s.open_conditions(PackedInt32Array([ritual]))
	var of_it := _stand(s, layout) - bare
	ok(of_it >= 7, "%s: %d things stand under the ritual's condition, %d without one of a state" % [LAND, of_it, bare])
	s.open_conditions(PackedInt32Array())
	var hours := 0
	while WorldStates.of(state) != 1 and hours < 200:
		states.tick(3600.0)
		states.turn(after)
		hours += 1
	ok(WorldStates.of(state) == 1, "the ritual's turn comes (after %d hours more)" % hours)
	var facts: Dictionary = after.merged({"states": WorldStates.values})
	var open := PlayFacts.held(facts)
	s.open_conditions(open)
	var with_it := _stand(s, layout)
	s.open_conditions(PackedInt32Array(Array(open).filter(func(c): return c != ritual)))
	ok(open.has(ritual) and with_it - _stand(s, layout) == of_it and of_it > 0, "then its altars stand (%d)" % of_it)
	s.set_quest_progress({unlock: [3, -1]})
	s.open_conditions(open)
	ok(_stand(s, layout) == 0, "in a game for one nothing of that layer does")
	s.set_quest_progress({unlock: [3, -1], "public": true})
	hours = 0
	while WorldStates.of(state) != 0 and hours < 200:
		states.tick(3600.0)
		states.turn(after)
		hours += 1
	open = PlayFacts.held(after.merged({"states": WorldStates.values}))
	s.open_conditions(open)
	var without := _stand(s, layout)
	s.open_conditions(PackedInt32Array(Array(open) + [ritual]))
	ok(WorldStates.of(state) == 0 and not open.has(ritual) and _stand(s, layout) - without == of_it, "and are gone when it is over")
	Rules.for_now("world.whispers", false)
	states.turn(after)
	ok(WorldStates.values.is_empty(), "the rule off: none is on")
	Rules.for_now("world.whispers", true)

	print("the land's layers")
	var play = load("res://viewer/prologue.gd").new()
	play.view = World.new()
	add_child(play.view)
	play.view.auto_world = 69068
	play._land = _named(s, 80, LAND.get_slice(" (", 0))
	s.open_conditions(PackedInt32Array())
	s.set_quest_progress({unlock: [3, -1]})
	var alone: Array = await _land_laid(play)
	ok(play._land > 0 and not alone.is_empty() and not (land in alone), "in a game for one the whispers' set is not among the land's %d" % alone.size())
	s.set_quest_progress({unlock: [3, -1], "public": true})
	var all: Array = await _land_laid(play)
	ok(land in all, "once the game is for all it is put down (%d more)" % (all.size() - alone.size()))
	var feasts := Array(s.toc_entries(24)).filter(func(e): return String(e.name).begins_with("Scos_Hills (")).map(func(e): return int(e.id))
	play._land = _named(s, 80, "Scos_Hills")
	all = await _land_laid(play)
	s.open_conditions(PackedInt32Array([_named(s, 51, "SME_LNY")]))
	var feast_sets: Array = (await _land_laid(play)).filter(func(i): return not (i in all))
	ok(not feast_sets.is_empty() and feast_sets.all(func(i): return i in feasts), "a feast that begins while he is in a land brings its layers (%d)" % feast_sets.size())
	ok((await _land_laid(play)).size() == all.size() + feast_sets.size(), "asked again: nothing twice")
	s.open_conditions(PackedInt32Array())
	play.view.free()
	play.view = null
	play.free()

	print("a state by the rule")
	var feast := _named(s, 51, "SME_LNY")
	var no_feast := _named(s, 51, "SME_LNY_Inactive")
	ok(Conditions.judge(JSON.parse_string(s.record_json(no_feast)).ptRootCondition, {"states": WorldStates.values}) == true, "no feast of the new year as long as nothing is said")
	Rules.for_now("world.states_set", "SME_LNY=1")
	states.turn(before)
	var held := PlayFacts.held({"states": WorldStates.values})
	ok(held.has(feast) and not held.has(no_feast), "SME_LNY=1: it is on")
	Rules.for_now("world.states_set", "")
	states.turn(before)
	held = PlayFacts.held({"states": WorldStates.values})
	ok(not held.has(feast) and held.has(no_feast), "taken out of the rule: it is over")

	print("the save")
	SaveGame.dir = "user://saves_check_states"
	_clear()
	states.turn(after)
	var kept: Dictionary = WorldStates.values
	var slot: String = SaveGame.create({"actor": 1})
	SaveGame.load(slot)
	SaveGame.attach("world_states", states)
	ok(SaveGame.save("", "check") and not kept.is_empty(), "a hero's file with %d states" % kept.size())
	var played: float = states.played
	SaveGame.close()
	var fresh = WorldStates.new()
	ok(WorldStates.values.is_empty(), "another hero begins with none")
	SaveGame.load(slot)
	ok(SaveGame.attach("world_states", fresh) and WorldStates.values == kept and is_equal_approx(fresh.played, played), "the first one's come back, and the time they are dealt by")
	fresh.turn(after)
	ok(WorldStates.values == kept, "and are not dealt anew")
	SaveGame.close()
	_clear()
	print("world states: %d passed, %d failed" % [_good, _bad])
	get_tree().quit(1 if _bad > 0 else 0)


func _clear() -> void:
	var d := DirAccess.open(SaveGame.dir)
	if d != null:
		for f in d.get_files():
			d.remove(f)
		DirAccess.remove_absolute(SaveGame.dir)
