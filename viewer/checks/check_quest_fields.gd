extends "res://viewer/checks/check_quest_events.gd"
## Check of docs/11 QD4zs: what conditions ask of the hero and his world (quest_conditions.gd OF_PLAY, play_facts.gd), and the quests'
## fields read last: regions of the map, things taken, cooldowns, the condition of a line and of a follower.
##   godot --headless --path . --script res://viewer/checks/check_quest_fields.gd
## With the game's folder and the definitions after "--" the conditions of the game itself are read too.
var Facts      # (loaded once the tree stands: they name the autoload Game)
const Chains = preload("res://viewer/quest_chains.gd")
var Followers


class Bag extends RefCounted:
	const TABS := [0]
	var potions := 2
	var class_sno := -1
	var list := [{}, {"sno": 70}, {"sno": 71, "count": 3}]
	func cells(_tab: int) -> Array:
		return list
	func remove(_tab: int, i: int, _count := -1) -> Dictionary:
		var was: Dictionary = list[i]
		list[i] = {}
		return was


func _run() -> void:
	await process_frame
	Runner = load("res://viewer/quest_runner.gd")
	load("res://viewer/voice_lines.gd").language = 0
	Conditions = load("res://viewer/quest_conditions.gd")
	Facts = load("res://viewer/play_facts.gd")
	Followers = load("res://viewer/followers.gd")
	var parts := [_answers, _till_done, _unknown, _world, _campaign, _regions, _taken, _cooled_down, _lines, _attached]
	if OS.get_cmdline_user_args().size() >= 2:
		parts.append(_of_the_game)
	for part in parts:
		await part.call()
	ok(ended == parts.size(), "all parts ran to their end (%d of %d)" % [ended, parts.size()])
	print("quest fields: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


const PLAY := {"level": 20, "level_cap": 70, "campaign_done": false, "caches": ["0xab"], "achievements": [1, 2], "earned": [1], "tracked": [5],
	"reputations": {9: 2}, "items": {70: 1, 71: 3}, "potions": 2, "followers": 1, "areas": [33], "zone": 4, "hardcore": false, "world": 8}


func _judge(type: String, more := {}, negate := 0, facts := PLAY):
	return Conditions.judge([leaf(type, more, negate)], facts)


func _answers() -> void:
	var op := func(field: String, v: int, o: int) -> Dictionary: return {field: v, "eComparisonOp": o}
	ok(_judge("PlayerLevel", op.call("nLevel", 20, 5)) == true and _judge("PlayerLevel", op.call("nLevel", 21, 5)) == false, "level 20 is at least 20, not 21")
	ok(_judge("PlayerLevelRange", {"nMinLevel": 16, "nMaxLevel": 20}) == true and _judge("PlayerIsMaxLevel") == false, "a range of levels, and the last level")
	ok(_judge("PlayerHasFoundHiddenCache", {"gbidHiddenCache": "0xAB"}) == true and _judge("PlayerHasFoundHiddenCache", {"gbidHiddenCache": "0xcd"}, 1) == true, "a hidden cache found, another not")
	ok(_judge("PlayerHasEarnedAchievement", {"snoAchievement": {"sno": 1}}) == true and _judge("PlayerHasEarnedAchievement", {"snoAchievement": {"sno": 2}}) == false
		and _judge("PlayerHasEarnedAchievement", {"snoAchievement": {"sno": 3}}) == null, "an achievement earned, one not, and one the play does not count: not known")
	ok(_judge("PlayerTrackedReward", {"snoTrackedReward": {"sno": 5}}) == true, "a reward he has")
	ok(_judge("ReputationLevel", {"eComparisonOp": 5, "tPair": {"snoReputation": {"sno": 9}, "nValue": 2}}) == true
		and _judge("ReputationLevel", {"eComparisonOp": 5, "tPair": {"snoReputation": {"sno": 10}, "nValue": 2}}) == null, "a reputation's level; one of no record is not known")
	ok(_judge("QuestItemCount", {"snoItem": {"sno": 70}, "eComparisonOp": 0, "nItemCount": 0}) == false and _judge("ItemCount", {"snoItem": {"sno": 72}, "eComparisonOp": 0, "nItemCount": 0}) == true,
		"a thing in the bag, one that is not")
	ok(_judge("PlayerPotionDoses", op.call("nPotionCount", 1, 5)) == true and _judge("PlayerHasFollower", op.call("nNumFollowers", 0, 3)) == true, "potions, and one who goes with him")
	ok(_judge("CurrentLevelArea", {"snoLevelArea": {"sno": 33}}) == true and _judge("CurrentZone", {"eZone": 3}) == false and _judge("PlayerCurrentWorld", {"snoWorld": {"sno": 8}}) == true, "where he stands")
	ok(_judge("PostCampaignComplete") == false and _judge("PostCampaignComplete", {}, 1) == true, "the campaign is not done")
	ok(_judge("WorldTier", op.call("eWorldTier", 4, 2)) == true and _judge("DifficultyTier", op.call("dwDifficultyTier", 3, 2)) == true, "the first tier of the world, on both scales")
	ok(_judge("PlayerMercenaryClassUnlocked", {"eMercenaryClass": 0, "eComparisonOp": 0}, 1, {"mercenaries": {"open": [], "hired": -1, "helper": -1}}) == true and _judge("PartySize", op.call("nPartySize", 1, 0)) == true, "no mercenary, a party of one")
	ended += 1


# "May be begun" beside "not done" of one quest holds till it is done (the layers of QST_Skov_Athulua_01 to 08).
func _till_done() -> void:
	var quest := func(state: int, negate := 0) -> Dictionary: return leaf("Quest", {"snoQuest": {"sno": 7}, "eState": state, "nStepUID": -1}, negate)
	var said := func(list: Array, state: int): return Conditions.judge([leaf("AllLogic", {"arConditions": list})], {"progress": {7: [state, 4]}})
	var pair := [quest.call(3, 1), quest.call(1)]
	ok(said.call(pair, 1) == true and said.call(pair, 2) == true and said.call(pair, 3) == false, "may be begun and not done: till it is done")
	ok(said.call([quest.call(1)], 2) == false and said.call(pair + [quest.call(2, 1)], 2) == false, "alone, or with not under way: only before it begins")
	ended += 1


func _unknown() -> void:
	for type in ["PlayerLevel", "PlayerHasFoundHiddenCache", "QuestItemCount", "PlayerHasFollower", "CurrentZone", "CurrentLevelArea", "PostCampaignComplete", "PlayerPotionDoses", "PlayerTrackedReward"]:
		ok(_judge(type, {}, 0, {}) == null, "%s is not known without its fact" % type)
	ok(_judge("LevelAreaTag") == null and Conditions.judge([leaf("LevelAreaTag")], {"unset": true}) == null, "the tags of a level area are in no record: not known to the world either")
	ok(_judge("PlayerVariableString") == null and _judge("Attribute") == null and _judge("DungeonState", {}, 1) == null, "a callback's variable, an attribute and a dungeon's state stay not known")
	ended += 1


class ConditionStore extends Store:
	func toc_entries(group: int) -> Array:
		return records.keys().map(func(k): return {"id": k, "name": str(k)}) if group == 51 else []


func _world() -> void:
	var st := ConditionStore.new()
	var at := {"snoQuest": {"sno": 7}, "eState": 3, "nStepUID": -1, "eStepComparison": 0}
	st.records = {
		201: cond(leaf("PlayerHasFoundHiddenCache", {"gbidHiddenCache": "0xcd"}, 1)),
		202: cond(leaf("Quest", at)),
		203: cond(leaf("AllLogic", {"arConditions": [leaf("Quest", at, 1), leaf("PlayerLevel", {"nLevel": 5, "eComparisonOp": 5})]})),
		204: cond(leaf("DungeonState", {}, 1)),
		205: cond(leaf("PlayerVariableValue", {"nValue": 0, "eComparisonOp": 0})),
		206: cond(leaf("AnyLogic", {"arConditions": [leaf("DungeonState"), leaf("PlayerLevel", {"nLevel": 50, "eComparisonOp": 5})]})),
	}
	Facts._read = false
	var state := {}
	while not Facts.read(st, state, 5):
		pass
	var facts := PLAY.duplicate()
	facts["progress"] = {}
	var open := Array(Facts.held(facts))
	open.sort()
	ok(Facts._asked.keys() == [201, 203, 204, 205, 206] and open == [201, 203, 204, 205], "of six conditions five are the core's gap and four of them hold: %s" % [open])
	facts["progress"] = {7: [3, -1]}
	ok(Array(Facts.still(PackedInt32Array(open), facts)) == [201, 204, 205], "the quest done: what asks for it is shut at once")
	Facts._read = false
	Facts._asked = {}
	ok([Facts.zone_kept(8, 4), Facts.zone_kept(8, -1), Facts.zone_kept(9, -1)] == [4, 4, -1], "between two areas the zone stays, in another world it does not")
	ended += 1


func _campaign() -> void:
	var was: Dictionary = Chains._chains
	Chains._chains = {1: {"name": "Frac_A", "type": 1, "steps": [10, 11], "after": []}, 2: {"name": "X1_B", "type": 1, "steps": [12], "after": [1]}, 3: {"name": "Camp", "type": 2, "steps": [13], "after": []}}
	ok(Chains.campaign_done([10]) == false and Chains.campaign_done([10, 11]) == true, "the campaign is done without the expansion's chain")
	Chains._chains = {}
	ok(Chains.campaign_done([]) == null, "no chain read: not known")
	Chains._chains = was
	ended += 1


func _round(x: float, y: float, r: float) -> Dictionary:
	return {"eType": 1, "vCenterPos": [x, y], "flRadius": r, "vPolygonPoints": [], "bValid": 1}


func _regions() -> void:
	var st := Store.new()
	var a: Dictionary = cb(52)
	a.merge({"snoWorld": {"sno": 8}, "eIndicatorType": 1, "tRegionDefault": _round(30, 40, 12)}, true)
	var b: Dictionary = cb(50)
	b.merge({"snoWorld": {"sno": 9}, "eIndicatorType": 1, "tRegionDefault": _round(1, 1, 12)}, true)
	var q := quest([way([a, b], 2)])
	var p: Array = await _play(st, q, {}, func(r, _h): r.world = 8)
	ok(p[0].regions.size() == 1 and p[0].regions[0].at == Vector2(30, 40) and p[0].regions[0].r == 12.0, "the circle of this world is on the map, the other world's is not")
	ok(p[0].target.distance_to(Vector3(30, 40, 0)) < 0.01 and p[0]._target_kept, "nothing else is named: he is led to its middle, until something better is known")
	var c := {"tRegionDefault": _round(0, 0, 5), "nValidRegionOverrides": 1, "arRegionOverrides": [{"eType": 0, "bValid": 1, "vPolygonPoints": [[0, 0], [4, 0], [4, 4], [0, 4]]}, _round(9, 9, 9)]}
	var of: Array = Runner.regions_of(c)
	ok(of.size() == 1 and of[0].points.size() == 4 and of[0].at == Vector2(2, 2), "the one valid override stands for the default: a polygon")
	ok(Runner.regions_of({"tRegionDefault": {"bValid": 0, "eType": 1, "vCenterPos": [1, 1], "flRadius": 3}}).is_empty(), "one not valid is none")
	p[1].queue_free()
	p[0].queue_free()
	ended += 1


func _taken() -> void:
	var s := way([cb(13)])
	s["arQuestItemsToRemove"] = [{"snoItem": {"sno": 70}}, {"snoItem": {"sno": 71}}]
	var p: Array = await _play(Store.new(), quest([s, way([cb(99)], 2)]))
	var bag := Bag.new()
	p[0].inventory = bag
	p[0]._post(14, {})
	ok(Facts.items_of(bag) == {70: 1, 71: 3}, "another event takes nothing")
	p[0]._post(13, {})
	ok(Facts.items_of(bag).is_empty(), "the set is had: its things leave the bag, a whole stack too")
	p[1].queue_free()
	p[0].queue_free()
	ended += 1


func _cooled_down() -> void:
	var c: Dictionary = cb(13, [], -1, 3)
	c.tScriptMessageMap["flCooldownSeconds"] = 0.2
	var p: Array = await _play(Store.new(), quest([way([c], 2)]))
	var uid := int(c.dwUID)
	p[0]._post(13, {})
	p[0]._post(13, {})
	ok(int(p[0].counts.get(uid, 0)) == 1, "a second event within the cooldown does not count")
	var till := Time.get_ticks_msec() + 300      # (by the clock: a timer takes the long frame of the scripts' loading for time gone)
	while Time.get_ticks_msec() < till:
		await process_frame
	p[0]._post(13, {})
	ok(int(p[0].counts.get(uid, 0)) == 2, "after it, it does")
	p[1].queue_free()
	p[0].queue_free()
	ended += 1


func _lines() -> void:
	var st := Store.new()
	st.records = {301: cond(leaf("PlayerLevel", {"nLevel": 50, "eComparisonOp": 5}))}
	var a: Dictionary = cb(98)
	a["snoHeaderDisplayCondition"] = {"sno": 301}
	var b: Dictionary = cb(99)
	var facts := {"level": 20}
	var p: Array = await _play(st, quest([way([a, b], 2)]), {}, func(r, _h): r.more_facts = func(): return facts)
	p[0].texts = {"Callback%dHeader" % int(a.dwUID): "first", "Callback%dHeader" % int(b.dwUID): "second"}
	ok(p[0].header() == "second", "the line whose condition does not hold gives way to the next")
	var told := []
	p[0].progressed.connect(func(h): told.append(h))
	p[0]._line_again(2.0)
	facts.level = 60
	p[0]._more_at = -1000
	p[0]._line_again(2.0)
	ok(told == ["first"], "it holds now: the tracker is told: %s" % [told])
	p[1].queue_free()
	p[0].queue_free()
	ended += 1


func _attached() -> void:
	var q := {"arFollowers": [{"snoActor": {"sno": 5}, "arPhases": [{"dwPhase": 1, "snoPlayerAttachCondition": {"sno": 302}}, {"dwPhase": 2, "snoPlayerAttachCondition": null}]}]}
	ok(Followers.attach_of(q, 1, 5) == 302 and Followers.attach_of(q, 2, 5) == -1 and Followers.attach_of(q, 1, 6) == -1, "the condition of a follower's phase")
	var st := Store.new()
	st.records = {302: cond(leaf("PrivateGame"))}
	Conditions.read(st, q)
	ok(Conditions.holds(302, {}) == true, "it is read with the quest")
	ended += 1


# What the answers of a new hero do to the quests of the game's chains: no way on may hang on a condition that is never met.
func _of_the_game() -> void:
	var args := OS.get_cmdline_user_args()
	var st = root.get_node("Game").storage
	st.open(args[0])
	st.load_definitions(args[1])
	var t0 := Time.get_ticks_msec()
	Facts._read = false
	var state := {}
	Facts.read(st, state, 1000000)
	var t1 := Time.get_ticks_msec()
	var facts := PLAY.duplicate()
	facts.merge({"level": 1, "caches": [], "earned": [], "tracked": [], "items": {}, "followers": 0, "areas": [], "progress": {}, "achievements": [], "reputations": {}}, true)
	var open: PackedInt32Array = Facts.held(facts)
	print("check: %d conditions read in %d ms, judged in %d ms; %d hold for a new hero" % [Facts._asked.size(), t1 - t0, Time.get_ticks_msec() - t1, open.size()])
	ok(Facts._asked.size() > 1000 and open.size() > 0, "the conditions of the world are found")
	var chains: Dictionary = Chains.read(st)
	ok(Chains.campaign_done([]) == false, "the campaign's own chains are found")
	var shut := {}
	for c in chains:
		for id in chains[c].steps:
			var q = JSON.parse_string(st.record_json(int(id)))
			Conditions.read(st, q)
			for ph in (q.get("arQuestPhases", []) if q is Dictionary else []):
				for cs in ph.get("arCallbackSets", []):
					for cb_ in cs.get("arCallbacks", []):
						var k: int = Conditions.of(cb_)
						if k > 0 and Conditions.holds(k, facts) != null:
							var kinds := {}
							Facts._kinds(Conditions._trees[k][0], kinds)
							if kinds.keys().any(func(x): return x in Conditions.OF_PLAY and not x in ["CurrentWorld", "PlayerClass"]):
								shut["%d %s: phase %d, event %d%s: %s -> %s" % [int(id), st.sno_info(int(id)).get("name", ""), int(ph.dwUID), int(cb_.tScriptMessageMap.eEventType),
									", leads on" if not (cs.get("ptLink", []) as Array).is_empty() else "", str(kinds.keys()), Conditions.holds(k, facts)]] = true
	for s in shut:
		print("check: ", s)
	ended += 1
