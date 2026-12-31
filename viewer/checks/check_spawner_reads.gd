# What a marker set's spawners put out (combat.gd placements): each kind of spawner is read once, and where only the spawners are
# asked for no monster's records are read; the answer is the same either way. The records are made up. No game files, no window.
#   Godot --headless --path <repo> res://viewer/checks/check_spawner_reads.tscn
extends Node

const Combat = preload("res://viewer/combat.gd")
const SPAWNER := 100      # puts out 200; 101 names an encounter whose symbol is 201; 102 puts out nothing; 103 cannot be read
const MONSTER := 300
var bad := 0


class Store:
	var reads := {}
	func record_json(id: int) -> String:
		reads[id] = int(reads.get(id, 0)) + 1
		var gizmo := {}
		match id:
			100: gizmo = {"snoSpawnActor": {"sno": 200}, "tInstanceData": {"tSpawnQuantityRange": [2, 1], "nSpawnMaxCount": 4}}
			101: gizmo = {"snoSpawnActor": {"sno": -1}, "snoSpawnEncounter": {"sno": 400}, "tInstanceData": {}}
			102: gizmo = {"snoSpawnActor": {"sno": -1}, "tInstanceData": {}}
			104: gizmo = {"eSpawnType": 3, "snoPopulation": 312788, "tInstanceData": {"tSpawnQuantityRange": [2, 1]}}
			400: return JSON.stringify({"snoSymbol": {"sno": 201}})
			103: return "null"
			_: return JSON.stringify({"__type": "ActorDefinition"})
		return JSON.stringify({"ptGizmoData": [gizmo]})
	func info() -> Dictionary:
		return {}
	func sno_info(id: int) -> Dictionary:
		return {"name": "DRLG_Spawner_Fly_Family_Population"} if id == 104 else {}
	func toc_entries(group: int) -> Array:
		return [{"name": "fly_swarm_phys", "id": 500}, {"name": "fly_host_phys", "id": 502}, {"name": "spider_mini", "id": 503}] if group == 1 else []


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


func _marker(id: int, actor: int, own := {}) -> Dictionary:
	var base := {"__type": "MarkerActorData", "eActorType": 1 if actor >= MONSTER else 3, "eGizmoType": -1 if actor >= MONSTER else 28,
		"ptMonsterActorData": [{"eTeamIndex": 1}] if actor >= MONSTER else [], "ptServerData": [{"arActorGroups": [id]}],
		"ptActorGizmoData": [{"ptSpawnerGizmoData": [own]}] if not own.is_empty() else []}
	return {"nID": id, "snoname": {"sno": actor, "group": 1}, "ptBase": [base], "transform": {"wp": [id, 0, 0], "q": {"w": 1}}, "ptMarkerLinks": [{"nMarkerID": 7}]}


func _ready() -> void:
	preload("res://viewer/stats.gd")._attributes = {"": {}}      # (no table is looked for)
	var markers := []
	for i in 200:
		markers.append(_marker(i, SPAWNER + i % 4))
	for i in 50:
		markers.append(_marker(1000 + i, MONSTER + i))
	markers.append(_marker(2000, SPAWNER, {"nSpawnMaxCount": 9, "tSpawnQuantityRange": [5, 0]}))
	markers.append({"nID": 3, "snoname": {"sno": 5, "group": 24}})
	var of := {"snoCampaignEnableCondition": {"sno": -1}, "tMarkerSet": markers}
	var store := Store.new()
	var only: Array = Combat.new(store).placements(of, true).spawners
	_say(only.size() == 101 and only.count(only[0]) == 1, "%d spawners of 200 that name something, and one with numbers of its own" % only.size())
	_say(only[0].actor == 200 and only[0].most_alive == 4 and only[1].actor == 201, "the actor put out, the encounter's symbol")
	_say(only[-1].most_alive == 9 and only[-1].quantity == [5, 0] and only[0].quantity == [2.0, 1.0], "a marker's own numbers are its alone")
	_say([100, 101, 102, 400].all(func(id): return store.reads.get(id) == 1), "each kind is read once: %s" % [store.reads])
	_say(store.reads.get(103) == 50, "one that could not be read is asked for again")
	_say(range(50).all(func(i): return not store.reads.has(MONSTER + i)), "no monster's record is read")
	var all: Dictionary = Combat.new(store).placements(of)
	_say(all.spawners == only and store.reads.has(MONSTER), "asked for all of it, the spawners are the same")
	var kin: Array = Combat.new(store).placements({"tMarkerSet": [_marker(1, 104)]}, true).spawners
	_say(kin.size() == 1 and kin[0].of == [500, 500, 500, 502] and kin[0].actor == 500 and only[0].of == [], "one that names a population puts out the family of its name: %s" % [kin.map(func(s): return s.of)])
	print("check: %s" % ("all well" if bad == 0 else "%d FAILED" % bad))
	get_tree().quit(1 if bad > 0 else 0)
