extends "res://viewer/checks/check_quest_events.gd"
## Check of docs/11_conditions.md "What the play answers since": attributes, buffs, a dungeon's states, a world's flags; and of what using a thing takes
## (flGizmoUseTime, flOperationRadius) and who starts disabled.
##   godot --headless --path . --script res://viewer/checks/check_conditions.gd -- <the game's folder> <the definitions>
## Without them the parts that read the game's own records are left out.
var Facts      # (loaded once the tree stands: they name the autoload Game)
var PlaceFacts
var Devices
var used := []


func _run() -> void:
	await process_frame
	Conditions = load("res://viewer/quest_conditions.gd")
	Facts = load("res://viewer/play_facts.gd")
	PlaceFacts = load("res://viewer/place_facts.gd")
	Devices = load("res://viewer/devices.gd")
	var parts := [_attributes, _buffs, _rest, _body, _holding]
	if OS.get_cmdline_user_args().size() >= 2:
		parts.append(_of_the_game)
	for part in parts:
		await part.call()
	ok(ended == parts.size(), "all parts ran to their end (%d of %d)" % [ended, parts.size()])
	print("conditions: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _judge(type: String, more: Dictionary, facts: Dictionary, negate := 0):
	return Conditions.judge([leaf(type, more, negate)], facts)


func _attributes() -> void:
	var ask := func(id: int, op: int, value: float, whom := 1) -> Dictionary: return {"eAttribute": id, "eComparisonOp": op, "flValue": value, "nParam": -1, "eActorToEvaluate": whom, "bUseFormula": 0}
	var has := {"attributes": {618: 1.0, 1288: 12.0}}
	ok(_judge("Attribute", ask.call(618, 1, 1), has) == false and _judge("Attribute", ask.call(1288, 5, 10), has) == true, "what the play has of its own is compared")
	ok(_judge("Attribute", ask.call(700, 5, 1), has) == null and _judge("Attribute", ask.call(700, 5, 1), has, 1) == null, "another is not known to a callback, said or denied")
	ok(_judge("Attribute", ask.call(700, 5, 1), {"unset": true}) == false and _judge("Attribute", ask.call(700, 5, 1), {"unset": true}, 1) == true, "the world takes it for 0")
	ok(_judge("Attribute", ask.call(618, 0, 1, 0), has.merged({"unset": true})) == null, "asked of someone else: not known")
	ended += 1


func _buffs() -> void:
	var ask := {"snoBuffPower": {"sno": 5}, "szBuffDataID": 1, "eActorToEvaluate": 1}
	ok(_judge("Buff", ask, {"buffs": [5]}) == true and _judge("Buff", ask, {"buffs": [5]}, 1) == false, "a buff that is on him")
	ok(_judge("Buff", ask, {"buffs": [6]}) == null and _judge("Buff", ask, {"buffs": [6]}, 1) == null, "one that is not: a callback still counts")
	ok(_judge("Buff", ask, {"buffs": [], "unset": true}) == false and _judge("Buff", ask, {"unset": true}, 1) == true, "the world is told no")
	var heaps := func(op: int, n: int, needs := 1) -> Dictionary: return ask.merged({"eComparisonOp": op, "nStackCount": n, "bRequireBuff": needs})
	ok(_judge("BuffStackCount", heaps.call(5, 1), {"buffs": [5]}) == true and _judge("BuffStackCount", heaps.call(5, 4), {"buffs": [5]}) == false, "one deep")
	ok(_judge("BuffStackCount", heaps.call(2, 3), {"unset": true}) == false and _judge("BuffStackCount", heaps.call(2, 3, 0), {"unset": true}) == true, "fewer than three holds without the buff only where it need not be there")
	ended += 1


func _rest() -> void:
	ok(_judge("DungeonState", {}, {}) == null and _judge("DungeonState", {}, {"unset": true}) == false, "a dungeon's state")
	ok(_judge("DesignerWorldFeatureFlag", {"gbidFeatureFlag": "0xAB"}, {"features": ["0xab"]}) == true and _judge("DesignerWorldFeatureFlag", {"gbidFeatureFlag": "0xAB"}, {"features": []}) == false \
		and _judge("DesignerWorldFeatureFlag", {"gbidFeatureFlag": "0xAB"}, {}) == null, "a flag of the world he is in")
	ok(_judge("SubzoneType", {"eType": 2}, {"dungeon": false}, 1) == true and _judge("SubzoneType", {"eType": 3}, {"dungeon": true}) == null, "in a dungeon or not; no other kind is told")
	ok(_judge("PlayerSeasonalRanking", {"eComparisonOp": 5, "uRank": 2}, {}) == false, "no season's rank")
	ok(_judge("PlayerHasUnlockedMounts", {}, {"mounts": false}, 1) == true and _judge("PlayerOwnsAMount", {}, {"owns_mount": true}) == true and _judge("PlayerHasUnlockedMounts", {}, {}) == null, "his mounts")
	ok(["KeyedDungeonTier", "MaxKeyedDungeonCompleted", "PlayerAPSActivityTypeCompletion", "PlayerAPSNodeRarityCompletion"].all(func(t): return _judge(t, {}, {}) == false), "no dungeon of a key, no war plans")
	ok(["LevelAreaTag", "MonsterFamily", "ItemQuality", "ActorGroup"].all(func(t): return _judge(t, {}, {"unset": true}) == null), "what asks of a place's tags, of a monster or a thing stays not known")
	ended += 1


class Fight extends RefCounted:
	var stats = null
	var on := true
	func fighting() -> bool: return on

class Him extends Node3D:
	var in_town := true
	var combat = Fight.new()

class Things extends RefCounted:
	var _attribute_ids := {"In_Combat": 618, "Player_In_Town_Level_Area": 1313, "Bounty_Points": 1288}

class Play extends RefCounted:
	var items = Things.new()
	var side_play = null
	var view = null
	var done_quests := [7]


func _body() -> void:
	var him := Him.new()
	var out := {}
	var was = Facts._saddle
	Facts._saddle = [7, 8]
	Facts._body_of(Play.new(), him, out)
	ok(out.attributes == {618: 1.0, 1313: 1.0} and out.mounts == true, "the play's own attributes by their names, the saddle by its quest: %s" % [out])
	Facts._saddle = was
	ok(Facts._forbids([leaf("AllLogic", {"arConditions": [leaf("PlayerHasUnlockedMounts", {}, 1)]})], "PlayerHasUnlockedMountsSubcondition") \
		and not Facts._forbids([leaf("PlayerHasUnlockedMounts")], "PlayerHasUnlockedMountsSubcondition"), "the quest for who has none")
	him.free()
	ended += 1


class Around extends Node3D:
	var seconds := 1.0
	var operated := 0
	func place_of(a: Dictionary) -> Vector3: return (a.node as Node3D).position
	func interact_distance(_a) -> float: return 2.0
	func takes(_a) -> Dictionary: return {"seconds": seconds, "text": "Unlocking...", "bar": true}
	func operate(_a) -> bool:
		operated += 1
		return true


func _holding() -> void:
	var him = load("res://viewer/hero.gd").new()
	var near := Around.new()
	him.ambient = near
	him.interacted.connect(func(a): used.append(a))
	var thing := {"actor": 3, "node": Node3D.new(), "radius": 0.5}
	him.interact_with = thing
	ok(him._use_if_near() and near.operated == 0 and not him.holding.is_empty(), "a thing that takes a second is not used at once")
	him._hold_on(0.6, false)
	him.interact_with = thing      # (asked for again meanwhile: it goes on)
	him._use_if_near()
	him._hold_on(0.6, false)
	ok(near.operated == 1 and used == [thing] and him.holding.is_empty(), "it is when the second is over, once")
	him.interact_with = thing
	him._use_if_near()
	him._hold_on(0.5, true)
	him._hold_on(2.0, false)
	ok(near.operated == 1, "he goes off: it is not")
	near.seconds = 0.0
	him.interact_with = thing
	ok(him._use_if_near() and near.operated == 2, "one that takes no time is used at once")
	near.seconds = 3.0
	him.interact_with = thing
	ok(him._use_if_near(true) and near.operated == 3, "one that walks by himself does not wait at a door")
	thing.node.free()
	near.free()
	him.free()
	ended += 1


func _of_the_game() -> void:
	var a := OS.get_cmdline_user_args()
	var st = ClassDB.instantiate("SwStorage")
	st.open(a[0])
	st.load_definitions(a[1])
	var named := func(group: int, name: String) -> int:
		for e in st.toc_entries(group):
			if String(e.name) == name:
				return int(e.id)
		return -1
	# what the world is told now
	var state := {}
	Facts._read = false
	while not Facts.read(st, state, 1000):
		pass
	var facts := {"level": 10, "level_cap": 70, "campaign_done": false, "hardcore": false, "modifiers": [], "states": {}, "features": [], "dungeon": false, "mounts": false, "owns_mount": false,
		"attributes": {}, "buffs": [], "progress": {}}
	var open: PackedInt32Array = Facts.held(facts)
	var ritual: int = named.call(51, "Bounty_Ritual_Operability_Condition")
	ok(open.has(ritual), "the altar of a whisper's ritual may be used with fewer than ten favors")
	ok(not open.has(named.call(51, "IsNightmareDungeon")) and not open.has(named.call(51, "S03_Gizmo_Door_Attunement_HasCharge")), "no nightmare dungeon, no season's charge")
	ok(open.has(named.call(51, "PlayerNotUnlockedMounts")) and not open.has(named.call(51, "PlayerUnlockedMounts")), "no mounts yet")
	print("  %d of the %d conditions the core cannot tell hold at the start" % [open.size(), Facts._asked.size()])
	var flagged := 0
	for e in st.toc_entries(48):
		if String(e.name).begins_with("DGN_Frac"):
			flagged += 1 if not (PlaceFacts.of(st, int(e.id)).features as Array).is_empty() else 0
	ok(flagged > 0, "worlds with flags of their own: %d of the DGN_Frac" % flagged)
	# what using takes
	var lever: Dictionary = Devices.facts_of(st, named.call(1, "QST_Frac_Brazier_Switch"))
	ok(is_equal_approx(float(lever.use_time), 2.0) and lever.use_bar and String(lever.using) != "", "a brazier takes 2 s, with a word of its own: %s" % [lever.get("using")])
	var altar: Dictionary = Devices.facts_of(st, named.call(1, "Bounty_RitualNode_Switch"))
	ok(float(altar.use_time) > 0.0, "the ritual's altar %.2f s" % float(altar.use_time))
	ended += 1
