# Headless check of quest_ledger.gd: what it reads from the records (a quest's reward, the steps
# of a reputation's levels, what a deed adds to the reputations) and the hero's quest book (a quest
# taken, its phase and counters, completed with its reward given once, repeatable quests, renown
# by points, waypoints; the book saved, read back through JSON and saved again is the same text),
# and the runner's own part (quest_runner.gd to_save / from_save: a quest goes on at its saved
# phase with its counters). No game files are read.
#   godot --headless --path . --script res://viewer/checks/check_ledger.gd
extends SceneTree

var bad := 0
var good := 0


func ok(c: bool, what: String) -> void:
	if c:
		good += 1
	else:
		bad += 1
	print("  %s %s" % ["ok  " if c else "FAIL", what])


func _init() -> void:
	create_timer(60.0).timeout.connect(func():
		print("ledger_check: time limit")
		quit(2))
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var L = load("res://viewer/quest_ledger.gd")
	if L == null:
		print("ledger_check: FAIL the script does not load")
		quit(1)
		return
	var quest := {"eRepeatType": 0, "arQuestPhases": [
		{"dwUID": 5, "arCallbackSets": [{"bGiveFirstTimeReward": 0, "tFirstTimeReward": {"snoTrackedReward": null}, "snoFirstTimeRewardDisplayItem": null}]},
		{"dwUID": 9, "arCallbackSets": [{"bGiveFirstTimeReward": 1, "tFirstTimeReward": {"snoTrackedReward": {"sno": 77}}, "snoFirstTimeRewardDisplayItem": {"sno": 1037975}}]}]}
	# reputation: the levels' steps from the record's rising list, the gains from its lists
	var rec := {"arReputationLevelList": [{"dwReputationRequired": 20}, {"dwReputationRequired": 50}, {"dwReputationRequired": 110}],
		"arReputationGainMonsterActorList": [{"snoMonsterActor": {"sno": 9}, "dwBaseAmount": 25}],
		"arReputationGainQuestList": [{"snoQuest": {"sno": 100}, "dwBaseAmount": 5}],
		"arReputationGainMonsterRarityList": [{"eMonsterRarity": 1, "dwBaseAmount": 7}]}
	ok(L._steps(rec) == [20, 30, 60], "a reputation's levels take the difference to the one before: " + str(L._steps(rec)))
	var recs := {7: rec, 8: rec.merged({"snoReputationGainActiveCondition": {"sno": 5}})}
	ok(L.reputation_gains(recs, "snoMonsterActor", 9) == [{"sno_reputation": 7, "amount": 25}] and L.reputation_gains(recs, "snoQuest", 100).size() == 1
		and L.reputation_gains(recs, "eMonsterRarity", 1).size() == 1 and L.reputation_gains(recs, "snoMonsterActor", 10).is_empty(),
		"gains by the records' lists; a reputation with an active condition gains nothing")
	# the reward
	var rw: Dictionary = L.reward_of(quest, 100, 3, 5000)
	ok(int(rw.experience) == int(ceil(5000.0 * L.Rules.num("quests.reward_xp_share", 0.25))) and int(rw.gold) > 0 and rw.items == [1037975] and int(rw.tracked_reward) == 77, "a quest's reward: experience and gold by the rules, the record's item and reward record: " + str(rw))
	var none: Dictionary = L.reward_of(quest, 100, 3, 5000, false)
	ok(int(none.experience) == 0 and int(none.gold) == 0 and (none.items as Array).is_empty(), "nothing a second time")
	# ---- the book ----
	var Q := 100
	var book: Dictionary = L.blank()
	ok(L.state_of(book, Q).is_empty() and not L.is_completed(book, Q) and L.tracked_of(book) == -1, "a new hero's book: no quest taken, none completed, none tracked")
	L.assign(book, Q, 5)
	ok(int(L.state_of(book, Q).phase) == 5 and L.tracked_of(book) == Q and L.counts_of(L.state_of(book, Q)).is_empty(), "a quest taken stands at its first phase, nothing counted, and is tracked")
	# the phase is arQuestPhases[].dwUID, a counter arCallbacks[].dwUID against its nNeeded
	L.set_phase(book, Q, 9, {31: 2, 30: 3}, [641776, 12], {30: 3, 31: 5})
	var st: Dictionary = L.state_of(book, Q)
	ok(int(st.phase) == 9 and st.counters == {30: {"have": 3, "done": true}, 31: {"have": 2, "done": false}} and st.talks == [12, 641776],
		"the phase, each counter with what it has and whether it reaches nNeeded, the talks had: " + str(st))
	L.set_phase(book, Q + 1, 9, {1: 1}, [])
	ok(L.state_of(book, Q + 1).is_empty(), "a quest that is not taken gets no phase")
	L.set_talks(book, [641776, 7])
	ok(L.activate_waypoint(book, 4321) and not L.activate_waypoint(book, 4321) and not L.activate_waypoint(book, 0), "a waypoint is the hero's once")
	# renown: points -> the level by the record's rising list (20, 50, 110), never kept
	var gain: Dictionary = L.add_reputation(book, 7, 25, rec)
	ok(int(gain.points) == 25 and int(gain.level) == 1 and int(gain.levels_gained) == 1 and int(gain.to_next) == 25 and L.reputation_level(book, 7, rec) == 1,
		"25 points of a reputation: level 1, 25 to the next: " + str(gain))
	gain = L.add_reputation(book, 7, 24, rec)
	ok(int(gain.level) == 1 and int(gain.levels_gained) == 0 and int(gain.to_next) == 1, "49 points: still level 1, 1 to the next")
	gain = L.add_reputation(book, 7, 70, rec)
	ok(int(gain.points) == 119 and int(gain.level) == 3 and int(gain.levels_gained) == 2 and int(gain.to_next) == 0 and L.reputation_points(book, 7) == 119,
		"119 points: the last level (3), two gained at once, nothing to the next")
	ok(L.add_reputation(book, 7, 0, rec).is_empty() and L.reputation_level(book, 8, rec) == 0 and L.reputation_level({}, 7, rec) == 0 and L.reputation_level(book, 7) == 0,
		"nothing added adds nothing; a reputation without points, or without its record, is at level 0")
	ok(L.claim_reputation(book, 7, 2, rec) and L.claim_reputation(book, 7, 1, rec) and not L.claim_reputation(book, 7, 2, rec) and not L.claim_reputation(book, 7, 4, rec),
		"a reached level's reward is taken once; a level not reached gives none")
	var kept := false
	for e in book.renown:
		kept = kept or e.has("level")
	ok(not kept and book.renown == [{"renown": 7, "points": 119, "claimed": [1, 2]}], "the book keeps the points and the levels claimed, not the level: " + str(book.renown))
	# saved, read through JSON, saved again
	var text := JSON.stringify(book)
	var again: Dictionary = L.upgrade(JSON.parse_string(text))
	ok(JSON.stringify(again) == text, "the book saved, read and saved again is the same text: " + text)
	var st2: Dictionary = L.state_of(again, Q)
	ok(typeof(st2.quest) == TYPE_INT and typeof(st2.phase) == TYPE_INT and typeof(st2.counters.keys()[0]) == TYPE_INT and typeof(st2.counters[30].have) == TYPE_INT
		and typeof(st2.talks[0]) == TYPE_INT and typeof(again.tracked) == TYPE_INT and typeof(again.renown[0].points) == TYPE_INT
		and typeof(again.renown[0].claimed[0]) == TYPE_INT and typeof(again.found.waypoints[0]) == TYPE_INT and typeof(again.found.talks[0]) == TYPE_INT,
		"the read book's numbers are whole at every level (the counters' keys too)")
	ok(L.counts_of(st2) == {30: 3, 31: 2} and L.talks_of(again) == [7, 641776] and L.reputation_level(again, 7, rec) == 3, "and it says the same: the counts, the talks heard, the level")
	ok(JSON.stringify(L.upgrade({})) == JSON.stringify(L.blank()) and JSON.stringify(L.upgrade({"active": "x", "done": 5, "repeat": [], "renown": {}, "found": 1, "tracked": "y"})) == JSON.stringify(L.blank()),
		"an empty part, or one with fields of another kind, is a new hero's book")
	# completed: the reward the first time only
	var qc: Dictionary = L.complete(again, quest, Q, 3, 5000)
	ok(L.is_completed(again, Q) and L.state_of(again, Q).is_empty() and (qc.rewards as Array).size() == 1 and int(qc.rewards[0].experience) == int(rw.experience)
		and int(qc.rewards[0].gold) == int(rw.gold) and qc.rewards[0].items == [1037975] and again.rewards_taken == [Q] and int(qc.times) == 1,
		"a quest completed leaves the taken ones, stands with the completed and gives its reward: " + str(qc))
	L.assign(again, Q, 5)
	var qc2: Dictionary = L.complete(again, quest, Q, 3, 5000)
	ok((qc2.rewards as Array).is_empty() and again.done == [Q] and again.rewards_taken == [Q] and again.repeat.is_empty(), "completed again it gives nothing, and is in the lists once")
	var plain := {"arQuestPhases": [{"dwUID": 1, "arCallbackSets": [{"bGiveFirstTimeReward": 0}]}]}
	var qc3: Dictionary = L.complete(again, plain, Q + 5, 3, 5000)
	ok((qc3.rewards as Array).is_empty() and not (again.rewards_taken as Array).has(Q + 5) and L.is_completed(again, Q + 5), "a quest whose record gives no reward: completed, nothing given")
	# a repeatable quest (eRepeatType not 0): counted with its time; ready again after the rule's hours
	var daily := quest.merged({"eRepeatType": 1}, true)
	var hours: float = L.Rules.num("quests.repeat_hours", 24.0)
	var wait := int(round(hours * 3600.0))
	ok(not L.repeat_ready(again, quest, Q, 1000) and L.repeat_ready(again, daily, Q + 1, 1000), "a quest done once is never ready again; a repeatable one never completed is")
	L.assign(again, Q + 1, 5)
	var d1: Dictionary = L.complete(again, daily, Q + 1, 3, 5000, 1000)
	ok(int(d1.times) == 1 and (d1.rewards as Array).size() == 1 and again.repeat == {Q + 1: {"times": 1, "last": 1000}}, "a repeatable quest completed is counted with its time: " + str(again.repeat))
	ok(wait <= 0 or (not L.repeat_ready(again, daily, Q + 1, 1000 + wait - 1) and L.repeat_ready(again, daily, Q + 1, 1000 + wait)), "it is ready again %s hours after (the rule quests.repeat_hours), not before" % str(hours))
	L.assign(again, Q + 1, 5)
	var d2: Dictionary = L.complete(again, daily, Q + 1, 3, 5000, 1000 + wait)
	ok(int(d2.times) == 2 and (d2.rewards as Array).is_empty() and int(again.repeat[Q + 1].last) == 1000 + wait, "the second time it is counted and gives nothing (the reward is the first time's)")
	var text2 := JSON.stringify(again)
	var third: Dictionary = L.upgrade(JSON.parse_string(text2))
	ok(JSON.stringify(third) == text2 and typeof(third.repeat.keys()[0]) == TYPE_INT and typeof(third.repeat[Q + 1].last) == TYPE_INT and typeof(third.done[0]) == TYPE_INT,
		"the book with completed and repeated quests: saved, read and saved again the same: " + text2)

	# ---- the runner's part (quest_runner.gd): a quest goes on at its saved phase with its counters ----
	var R = load("res://viewer/quest_runner.gd")
	if R == null:
		ok(false, "quest_runner.gd loads")
	else:
		var mk := func():
			var r = R.new()
			r.quest_id = Q
			r.quest = quest
			for ph in quest.arQuestPhases:
				r.phases[int(ph.dwUID)] = ph
			return r
		var r1 = mk.call()
		ok(r1.to_save().is_empty(), "a runner not set up gives nothing (the file keeps its part)")
		ok(r1._saved_phase(5) == 5, "without a save the quest starts at its first phase")
		r1.current = 9
		r1.counts = {40: 2}
		r1.talked = {641776: true, 111: true}   # 111: begun, not ended
		r1.heard = {641776: true, 55: true}
		var part: Dictionary = r1.to_save()
		var ptext := JSON.stringify(part)
		var r2 = mk.call()
		r2.from_save(JSON.parse_string(ptext))
		ok(JSON.stringify(r2.to_save()) == ptext, "before its setup a runner gives the read part back the same: " + ptext)
		var from: int = r2._saved_phase(5)
		r2.current = from
		r2._saved_counts(from)
		ok(from == 9 and int(r2.counts.get(40, 0)) == 2 and typeof(r2.counts.keys()[0]) == TYPE_INT, "the quest goes on at the saved phase (9, not the first 5) with its counter (2)")
		ok(r2.talked.has(641776) and not r2.talked.has(111) and r2.heard.has(641776) and r2.heard.has(55), "talks had to the end come back; one begun and not ended does not")
		ok(JSON.stringify(r2.to_save()) == ptext, "and the runner then saves the same part")
		var r3 = mk.call()
		r3.quest_id = Q + 1
		r3.from_save(JSON.parse_string(ptext))
		ok(r3._saved_phase(77) == 77 and r3.talked.is_empty() and r3.heard.has(55), "another quest's runner starts at its own first phase; the talks heard are the hero's")
		var r4 = mk.call()
		var gone: Dictionary = JSON.parse_string(ptext)
		gone.active[0].phase = 123456789
		r4.from_save(gone)
		ok(r4._saved_phase(5) == 5, "a phase the quest no longer has: the first")
		# completed: the reward once; a continued game finds the quest done and gives nothing again
		r2.current = -1
		r2._complete()
		var done_part: Dictionary = r2.to_save()
		ok(done_part.done == [Q] and done_part.rewards_taken == [Q] and (done_part.active as Array).is_empty(), "the runner's quest completed: in the book's completed, its reward taken")
		var r5 = mk.call()
		r5.from_save(JSON.parse_string(JSON.stringify(done_part)))
		ok(r5._saved_phase(5) == -1, "a quest saved as completed ends at once (the chain goes on)")
		r5._complete()
		ok(JSON.stringify(r5.to_save()) == JSON.stringify(done_part), "and nothing is given for it again")
		for r in [r1, r2, r3, r4, r5]:
			r.free()
	print("ledger_check: %d passed, %d failed" % [good, bad])
	quit(1 if bad > 0 else 0)
