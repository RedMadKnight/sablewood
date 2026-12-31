# What the quest runner (quest_runner.gd) asks about a hero's quests beyond the quest in play: the
# hero's quest book kept between plays, what a quest gives when it is done, and what adds to the
# reputations. The reward and the reputations are read from the game's records (named at each
# function); the book's shape is OURS (the game keeps a hero's quests on its server).
#
# The book, in play and in the save alike (the save part of quest_runner.gd; opisy/zapis_gry.md
# 2.5-2.7). Records are named by their ids; a dictionary's keys are whole numbers in play and
# texts in the file's JSON (upgrade() turns them back):
#   active         [{quest, phase, counters: {callback: {have, done}}, talks: [conversation]}]
#                  the quests taken and not done. `phase` is the record's arQuestPhases[].dwUID, a
#                  counter's key its arCallbacks[].dwUID, `have` the events counted, `done` whether
#                  they reach the callback's nNeeded; `talks` the conversations had to their end
#                  in this quest
#   done           [quest] completed at least once, in the order completed
#   rewards_taken  [quest] whose first-time reward was given
#   repeat         {quest: {times, last}} a repeatable quest's completions and the time of the
#                  last (seconds since 1970)
#   tracked        the quest shown on the screen: the one in play, or last in play (-1: none)
#   renown         [{renown, points, claimed: [level]}] a reputation's record, all its points, the
#                  levels whose reward was taken. The level is not kept: reputation_level()
#   found          {waypoints: [record], talks: [conversation]} the waypoints the hero has, the
#                  conversations he heard to their end
extends RefCounted

const Rules = preload("res://viewer/rules.gd")


## A new hero's book.
static func blank() -> Dictionary:
	return {"active": [], "done": [], "rewards_taken": [], "repeat": {}, "tracked": -1,
		"renown": [], "found": {"waypoints": [], "talks": []}}


## The book of a saved part: every field read with its default (a missing one is a new hero's),
## every number whole again (JSON gives fractions, and texts for a dictionary's keys). A field
## this book does not have is dropped.
static func upgrade(d: Dictionary) -> Dictionary:
	var b := blank()
	var seen := {}
	for a in _list(d.get("active")):
		if not (a is Dictionary) or _whole(a.get("quest"), -1) <= 0 or seen.has(_whole(a.get("quest"), -1)):
			continue
		seen[_whole(a.get("quest"), -1)] = true
		var by_uid := {}
		var raw = a.get("counters")
		if raw is Dictionary:
			for k in raw:
				var c = raw[k]
				by_uid[_whole(k, 0)] = {"have": _whole(c.get("have"), 0) if c is Dictionary else 0,
					"done": c is Dictionary and c.get("done") is bool and bool(c.get("done"))}
		b.active.append({"quest": _whole(a.get("quest"), -1), "phase": _whole(a.get("phase"), -1),
			"counters": _sorted(by_uid), "talks": _wholes(a.get("talks"))})
	b.done = _wholes(d.get("done"), false)
	if d.get("named") is Dictionary and not d.named.is_empty():      # whom he knows by which name (quest_runner.gd _called)
		b["named"] = {}
		for k in d.named:
			b.named[String(k)] = String(d.named[k])
	b.rewards_taken = _wholes(d.get("rewards_taken"), false)
	var rep := {}
	if d.get("repeat") is Dictionary:
		for k in d.repeat:
			var r = d.repeat[k]
			if r is Dictionary and _whole(k, -1) > 0:
				rep[_whole(k, -1)] = {"times": _whole(r.get("times"), 0), "last": _whole(r.get("last"), 0)}
	b.repeat = _sorted(rep)
	b.tracked = _whole(d.get("tracked"), -1)
	seen = {}
	for e in _list(d.get("renown")):
		if not (e is Dictionary) or _whole(e.get("renown"), -1) <= 0 or seen.has(_whole(e.get("renown"), -1)):
			continue
		seen[_whole(e.get("renown"), -1)] = true
		b.renown.append({"renown": _whole(e.get("renown"), -1), "points": maxi(0, _whole(e.get("points"), 0)),
			"claimed": _wholes(e.get("claimed"))})
	var f = d.get("found")
	if f is Dictionary:
		b.found.waypoints = _wholes(f.get("waypoints"), false)
		b.found.talks = _wholes(f.get("talks"))
	return b


# A book handed in without some field (an empty one, a check's) gets a new hero's there.
static func _fill(book: Dictionary) -> void:
	var fresh := blank()
	for k in fresh:
		if typeof(book.get(k)) != typeof(fresh[k]):
			book[k] = fresh[k]
	for k in fresh.found:
		if not (book.found.get(k) is Array):
			book.found[k] = []


static func _list(v) -> Array:
	return v if v is Array else []


# A number of the file as a whole one (`otherwise` for what is no number: a text key is read).
static func _whole(v, otherwise: int) -> int:
	if v is int or v is float:
		return int(v)
	if (v is String or v is StringName) and String(v).is_valid_int():
		return String(v).to_int()
	if v is String and String(v).is_valid_float():
		return int(String(v).to_float())
	return otherwise


# A list's whole numbers, each once; `sorted`: in rising order (a list whose order says nothing),
# else as they stand (the order completed, found).
static func _wholes(v, sorted := true) -> Array:
	var out := []
	for x in _list(v):
		if (x is int or x is float) and not out.has(int(x)):
			out.append(int(x))
	if sorted:
		out.sort()
	return out


# A dictionary with its keys in rising order (so the same book is always written the same).
static func _sorted(d: Dictionary) -> Dictionary:
	var keys := d.keys()
	keys.sort()
	var out := {}
	for k in keys:
		out[k] = d[k]
	return out


## The taken quest's entry of the book (the book's own, not a copy), {} when it is not taken.
static func state_of(book: Dictionary, sno_quest: int) -> Dictionary:
	for a in _list(book.get("active")):
		if a is Dictionary and int(a.get("quest", -1)) == sno_quest:
			return a
	return {}


## The hero takes the quest at that phase (arQuestPhases[].dwUID): a new entry, nothing counted
## (one it had is begun again); it is the quest tracked. The entry.
static func assign(book: Dictionary, sno_quest: int, phase_uid: int) -> Dictionary:
	_fill(book)
	var st := state_of(book, sno_quest)
	if st.is_empty():
		st = {"quest": sno_quest}
		book.active.append(st)
	st["phase"] = phase_uid
	st["counters"] = {}
	st["talks"] = []
	book.tracked = sno_quest
	return st


## Where a taken quest stands: its phase, the events counted there (`counts`: callback dwUID ->
## events had; `needed`: callback dwUID -> its nNeeded, 1 for one not named), the conversations
## had to their end. A quest that is not taken stays so (a completed one is not taken again here).
static func set_phase(book: Dictionary, sno_quest: int, phase_uid: int, counts: Dictionary, talked: Array, needed := {}) -> void:
	var st := state_of(book, sno_quest)
	if st.is_empty():
		return
	var by_uid := {}
	for k in counts:
		var have := maxi(0, int(counts[k]))
		by_uid[int(k)] = {"have": have, "done": have >= maxi(1, int(needed.get(int(k), needed.get(k, 1))))}
	st["phase"] = phase_uid
	st["counters"] = _sorted(by_uid)
	st["talks"] = _wholes(talked)
	book["tracked"] = sno_quest


## The events counted in a taken quest's entry: callback dwUID -> events had.
static func counts_of(st: Dictionary) -> Dictionary:
	var out := {}
	var c = st.get("counters")
	if c is Dictionary:
		for k in c:
			out[_whole(k, 0)] = _whole(c[k].get("have"), 0) if c[k] is Dictionary else 0
	return out


## Whether the hero has completed the quest at least once.
static func is_completed(book: Dictionary, sno_quest: int) -> bool:
	return _list(book.get("done")).has(sno_quest)


## The quest tracked on the screen (-1: none).
static func tracked_of(book: Dictionary) -> int:
	return _whole(book.get("tracked"), -1)


## The conversations the hero heard to their end, and the keeping of them (`convs`: all of them).
static func talks_of(book: Dictionary) -> Array:
	return _list((book.get("found") as Dictionary).get("talks")) if book.get("found") is Dictionary else []


static func set_talks(book: Dictionary, convs: Array) -> void:
	_fill(book)
	book.found.talks = _wholes(convs)


## What a quest gives a hero of `level` when it is done, from its record:
##   QuestDefinition.arQuestPhases[].arCallbackSets[]
##     .bGiveFirstTimeReward               the set gives the quest's reward, once per hero
##     .snoFirstTimeRewardDisplayItem      the item shown as the reward (given here as the item)
##     .tFirstTimeReward.snoTrackedReward  a reward record of its own
## OURS (no record names the amounts): the experience is the quests.reward_xp_share part of what
## the hero's level needs (`xp_to_next`, stats.gd), the gold quests.reward_gold_per_level a level.
## `items` holds the items' record ids (an instance is rolled by the one that gives it, items.gd).
## Nothing when no set gives a reward, or `first_time` is not.
static func reward_of(quest: Dictionary, _sno_quest: int, level: int, xp_to_next: int, first_time := true) -> Dictionary:
	var r := {"experience": 0, "gold": 0, "items": [], "tracked_reward": 0}
	var gives := false
	for ph in quest.get("arQuestPhases", []) if quest.get("arQuestPhases") is Array else []:
		for cs in ph.get("arCallbackSets", []) if ph is Dictionary and ph.get("arCallbackSets") is Array else []:
			if not (cs is Dictionary) or int(cs.get("bGiveFirstTimeReward", 0)) == 0:
				continue
			gives = true
			var item := _sno(cs.get("snoFirstTimeRewardDisplayItem"))
			if item > 0 and not (item in r.items):
				r.items.append(item)
			var tracked := _sno((cs.get("tFirstTimeReward", {}) as Dictionary).get("snoTrackedReward")) if cs.get("tFirstTimeReward") is Dictionary else -1
			if tracked > 0:
				r.tracked_reward = tracked
	if not gives or not first_time:
		r.items = []
		r.tracked_reward = 0
		return r
	r.experience = int(ceil(float(maxi(0, xp_to_next)) * Rules.num("quests.reward_xp_share", 0.25)))
	r.gold = int(round(Rules.num("quests.reward_gold_per_level", 50.0) * float(maxi(1, level))))
	return r


## Whether the quest can be done again and again, from its record (QuestDefinition.eRepeatType).
## HYPOTHESIS: 0 is a quest done once, any other value a repeatable one (the values' names are
## not in the definitions read).
static func repeatable(quest: Dictionary) -> bool:
	var v = quest.get("eRepeatType")
	return (v is int or v is float) and int(v) != 0


## Whether a repeatable quest may be taken again at `now` (seconds since 1970; -1: the clock's).
## OURS (the game's server decides when): quests.repeat_hours after it was last completed.
static func repeat_ready(book: Dictionary, quest: Dictionary, sno_quest: int, now := -1) -> bool:
	if not repeatable(quest):
		return false
	var r = book.get("repeat", {}).get(sno_quest) if book.get("repeat") is Dictionary else null
	if not (r is Dictionary):
		return true
	if now < 0:
		now = int(Time.get_unix_time_from_system())
	return now - int(r.get("last", 0)) >= int(round(Rules.num("quests.repeat_hours", 24.0) * 3600.0))


## The quest is done: it leaves the quests taken and stands with the completed ones; a repeatable
## one (repeatable()) is counted with the time `now` (seconds since 1970; -1: the clock's). What
## it gives is reward_of()'s, the first time only: a quest in `rewards_taken` gives nothing.
## {quest, times (how often completed: 1 for a quest done once), rewards: [reward_of()'s
## dictionary]}; `rewards` is empty when nothing is given.
static func complete(book: Dictionary, quest: Dictionary, sno_quest: int, level: int, xp_to_next: int, now := -1) -> Dictionary:
	_fill(book)
	var act: Array = book.active
	for i in range(act.size() - 1, -1, -1):
		if act[i] is Dictionary and int(act[i].get("quest", -1)) == sno_quest:
			act.remove_at(i)
	if not (book.done as Array).has(sno_quest):
		book.done.append(sno_quest)
	var times := 1
	if repeatable(quest):
		var before = book.repeat.get(sno_quest)
		times = (int(before.get("times", 0)) if before is Dictionary else 0) + 1
		book.repeat[sno_quest] = {"times": times, "last": now if now >= 0 else int(Time.get_unix_time_from_system())}
		book.repeat = _sorted(book.repeat)
	var out := {"quest": sno_quest, "times": times, "rewards": []}
	var rw := reward_of(quest, sno_quest, level, xp_to_next, not (book.rewards_taken as Array).has(sno_quest))
	if int(rw.experience) > 0 or int(rw.gold) > 0 or not (rw.items as Array).is_empty() or int(rw.tracked_reward) > 0:
		book.rewards_taken.append(sno_quest)
		out.rewards.append(rw)
	return out


# ---- reputation ----
#   ReputationDefinition (group 105)
#     .arReputationLevelList[i].dwReputationRequired   the whole reputation level i + 1 stands at
#         (the lists rise: 20, 50, 110, 180 ...), so a level takes the difference to the one before;
#     .arReputationGainQuestList / MonsterActorList / MonsterRarityList / ...  what adds to it:
#         entries {snoMonsterActor | eMonsterRarity | ..., dwBaseAmount, arConditionedScalars
#         [{snoCondition, flScalar}]}. HYPOTHESIS: a quest's entry names it as snoQuest (every
#         quest list read so far is empty);
#     .snoReputationGainActiveCondition   the condition under which it is gained at all (a season).
# OURS: a reputation with such a condition gains nothing here (seasons are not played, the
# condition is not asked), and the conditioned scalars (world tiers) are not applied.
const REPUTATIONS := 105


# A reputation's entry of the book's `renown` (the book's own; `make`: a new one when it has none).
static func _renown(rep: Dictionary, sno_reputation: int, make := false) -> Dictionary:
	if not (rep.get("renown") is Array):
		if not make:
			return {}
		rep["renown"] = []
	for e in rep.renown:
		if e is Dictionary and int(e.get("renown", -1)) == sno_reputation:
			return e
	if not make:
		return {}
	var fresh := {"renown": sno_reputation, "points": 0, "claimed": []}
	rep.renown.append(fresh)
	return fresh


## All the points the hero has of a reputation (`rep`: the book, or any dictionary with its `renown`).
static func reputation_points(rep: Dictionary, sno_reputation: int) -> int:
	return int(_renown(rep, sno_reputation).get("points", 0))


## The level the hero's points of a reputation make, by its record's levels (_steps): the levels
## whose dwReputationRequired the points reach. It is not kept: counted from the points each time
## (0 without the record).
static func reputation_level(rep: Dictionary, sno_reputation: int, record := {}) -> int:
	var left := reputation_points(rep, sno_reputation)
	var level := 0
	for step in _steps(record):
		if left < int(step):
			break
		left -= int(step)
		level += 1
	return level


# What each level takes over the one before, from the record.
static func _steps(record: Dictionary) -> Array:
	var out := []
	var before := 0
	for l in record.get("arReputationLevelList", []) if record.get("arReputationLevelList") is Array else []:
		var at := int(l.get("dwReputationRequired", 0)) if l is Dictionary else 0
		out.append(maxi(0, at - before))
		before = at
	return out


## `amount` points more of a reputation. {renown, amount, points (all of them now), level (now),
## levels_gained, to_next (points to the next level; 0 at the last)}; {} when nothing is added.
static func add_reputation(rep: Dictionary, sno_reputation: int, amount: int, record: Dictionary) -> Dictionary:
	if amount <= 0 or sno_reputation <= 0:
		return {}
	var before := reputation_level(rep, sno_reputation, record)
	var e := _renown(rep, sno_reputation, true)
	e["points"] = int(e.get("points", 0)) + amount
	var to_next := 0
	var at := 0
	for step in _steps(record):
		at += int(step)
		if at > int(e.points):
			to_next = at - int(e.points)
			break
	var now := reputation_level(rep, sno_reputation, record)
	return {"renown": sno_reputation, "amount": amount, "points": int(e.points), "level": now,
		"levels_gained": now - before, "to_next": to_next}


## The reward of a reputation's level is taken: kept in `claimed`. True when it was reached and
## not taken before. (What the level gives is the taker's to read from the record.)
static func claim_reputation(rep: Dictionary, sno_reputation: int, level: int, record: Dictionary) -> bool:
	if level < 1 or level > reputation_level(rep, sno_reputation, record):
		return false
	var e := _renown(rep, sno_reputation, true)
	if not (e.get("claimed") is Array):
		e["claimed"] = []
	if (e.claimed as Array).has(level):
		return false
	e.claimed.append(level)
	e.claimed.sort()
	return true


## What a deed adds, by the reputations' records (`records`: {sno: ReputationDefinition}):
## `field` names what the entry is of ("snoQuest", "snoMonsterActor": a record's id; "eMonsterRarity":
## a number), `key` its value. [{sno_reputation, amount}].
static func reputation_gains(records: Dictionary, field: String, key: int) -> Array:
	var lists := {"snoQuest": "arReputationGainQuestList", "snoMonsterActor": "arReputationGainMonsterActorList",
		"eMonsterRarity": "arReputationGainMonsterRarityList"}
	var out := []
	for sno in records:
		var r = records[sno]
		if not (r is Dictionary) or _sno(r.get("snoReputationGainActiveCondition")) > 0:
			continue
		for e in r.get(String(lists.get(field, "")), []) if r.get(String(lists.get(field, ""))) is Array else []:
			if not (e is Dictionary) or not e.has(field):
				continue
			var is_it := (_sno(e[field]) == key) if e[field] is Dictionary else (not (e[field] == null) and int(e[field]) == key)
			if is_it and int(e.get("dwBaseAmount", 0)) > 0:
				out.append({"sno_reputation": int(sno), "amount": int(e.dwBaseAmount)})
	return out


## Every reputation's record (for the worker: read once).
static func read_reputations(storage) -> Dictionary:
	var out := {}
	for x in storage.toc_entries(REPUTATIONS):
		var r = JSON.parse_string(storage.record_json(int(x.id)))
		if r is Dictionary and r.get("arReputationLevelList") is Array and not (r.arReputationLevelList as Array).is_empty():
			out[int(x.id)] = r
	return out


## A waypoint is the hero's from now on (kept in found.waypoints by the record the caller names
## it with). True when he did not have it.
static func activate_waypoint(book: Dictionary, sno_waypoint: int) -> bool:
	_fill(book)
	if sno_waypoint <= 0 or (book.found.waypoints as Array).has(sno_waypoint):
		return false
	book.found.waypoints.append(sno_waypoint)
	return true


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1
