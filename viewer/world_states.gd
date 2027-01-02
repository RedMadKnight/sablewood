extends RefCounted
# The states of the world (WorldState, group 86; docs/11_conditions.md "World states"): 868 named numbers. Their records hold nothing but
# dwFlags 0; all is in who asks for them: 372 conditions (WorldStateSubcondition: snoWorldState, eComparisonOp, nValue) and each task of the
# Tree of Whispers (GlobalBountyData.arBountyGroups[].arBounties[]: snoWorldState and the nValue at which the task is on).
# The game's server sets them (WorldStateUpdateMessage). What stands in for it here, all OURS:
#   - the tasks: of each group whose own snoCondition holds, `world.whispers_each` are on at a time, others every
#     `world.whispers_seconds` of play. Two tasks may share a state with different numbers: one of them is on then;
#   - one that was done (whispers.gd) is off until others are dealt;
#   - a state named in the rule `world.states_set` ("SME_LNY=1, ...", by the records' names) has the number given there;
#   - every other one is 0.
# They are kept with the hero (the save's part "world_states"), with the time played that the tasks are dealt by.

const Rules = preload("res://viewer/rules.gd")
const Conditions = preload("res://viewer/quest_conditions.gd")
const GLOBALS := 21
const STATES := 86
const QUESTS := 31
const QUEST_DONE := 41

## State -> its number; one that is not in it is 0. Another dictionary after each change: the worker may be reading the one before.
static var values := {}
static var modifiers := []      # what is on over the part of the world the hero stands in, by gbidSubzoneModifierTag (world_events.gd)
static var groups := []         # [{"if": condition or -1, "tasks": [[state, number, quest], ...]}]; read()
static var names := {}          # a state's name -> its record

var played := 0.0               # s of play the tasks are dealt by
var _dealt := []                # what they were dealt for last: [period, the groups open, the rules]
var _by_rule := {}
var ended := {}                 # the whispers done -> the period they were done in
## Quest -> the phases in which it waits for the tree's favors. The conditions of the whispers ask for that quest to be done
## (Bounty_Unlock_Quest, eState 3), and its phase 11 asks for ten favors first. OURS: in such a phase it counts as done for them.
static var waiting := {}


func _init() -> void:
	values = {}


static func of(state: int) -> int:
	return int(values.get(state, 0))


static func put(state: int, number: int) -> bool:
	if state <= 0 or of(state) == number:
		return false
	var now := values.duplicate()
	if number == 0:
		now.erase(state)
	else:
		now[state] = number
	values = now
	return true


## Worker: the tasks' groups with their conditions, and the states' names.
static func read(st) -> void:
	if not names.is_empty():
		return
	var out := []
	for e in st.toc_entries(GLOBALS):
		if String(e.name) != "bounties":
			continue
		var r = JSON.parse_string(st.record_json(int(e.id)))
		for c in (r.get("ptContent", []) if r is Dictionary else []):
			for g in (c.get("arBountyGroups", []) if c is Dictionary and c.get("arBountyGroups") is Array else []):
				var tasks := []
				for b in g.get("arBounties", []):
					var s := Conditions._sno(b.get("snoWorldState"))
					if s > 0 and int(b.get("nValue", 0)) != 0:
						tasks.append([s, int(b.nValue), Conditions._sno(b.get("snoQuest"))])
				var ask := Conditions._sno(g.get("snoCondition"))
				Conditions.know(st, ask)
				_who_waits(st, Conditions._trees.get(ask, []))
				out.append({"if": ask, "tasks": tasks})
	groups = out
	var found := {}
	for e in st.toc_entries(STATES):
		found[String(e.name)] = int(e.id)
	names = found


static func _who_waits(st, nodes: Array) -> void:
	for n in nodes:
		if not (n is Dictionary):
			continue
		_who_waits(st, n.arConditions if n.get("arConditions") is Array else [])
		var id := Conditions._sno(n.get("snoQuest"))
		if id <= 0 or waiting.has(id) or not String(n.get("__type", "")).begins_with("Quest") or int(n.get("eState", -1)) != 3:
			continue
		var at := []
		var r = JSON.parse_string(st.record_json(id))
		for p in (r.get("arQuestPhases", []) if r is Dictionary else []):
			if str(p.get("arCallbackSets")).contains("BountyMetaQuestCompleted"):
				at.append(int(p.dwUID))
		waiting[id] = at


func tick(dt: float) -> void:
	played += dt


## Sets what the server would: true when a state is another now. `facts` as for quest_conditions.gd.
func turn(facts: Dictionary) -> bool:
	if names.is_empty():
		return false
	var was := values
	_by_rules()
	var f := facts.duplicate()
	f["unset"] = true
	f["states"] = values
	var at = f.get("progress")
	for q in (waiting if at is Dictionary else {}):
		if at.has(q) and int(at[q][0]) == 2 and int(at[q][1]) in waiting[q]:
			f["progress"] = (f.progress as Dictionary).duplicate()
			f.progress[q] = [3, -1]
	var open := []
	if Rules.flag("world.whispers", true):
		for i in groups.size():
			if int(groups[i]["if"]) <= 0 or Conditions.holds(int(groups[i]["if"]), f) == true:
				open.append(i)
	var each := maxi(0, Rules.whole("world.whispers_each", 3))
	var period := int(floor(played / maxf(1.0, Rules.num("world.whispers_seconds", 3600.0))))
	var key := [period, open, each]
	if key != _dealt:
		_dealt = key
		_deal(open, each, period)
	return values != was


# The tasks' states anew: the same for the same period, so that a game loaded again has what it had.
func _deal(open: Array, each: int, period: int) -> void:
	var now := values.duplicate()
	for g in groups:
		for t in g.tasks:
			now.erase(t[0])
	var on := 0
	var set_now := {}
	var done_now := {}
	for i in open:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([period, i])
		var left: Array = (groups[i].tasks as Array).filter(func(t): return not set_now.has(t[0]))
		for n in mini(each, left.size()):
			var t: Array = left[rng.randi_range(0, left.size() - 1)]
			if int(ended.get(t[2], -1)) == period:
				done_now[t[0]] = true
			set_now[t[0]] = t[1]
			left = left.filter(func(o): return o[0] != t[0])
			if left.is_empty():
				break
	for s in set_now.keys().filter(func(s): return not done_now.has(s)):
		now[s] = set_now[s]
		on += 1
	for s in _by_rule:
		now[s] = _by_rule[s]
	values = now
	print("world states: %d of the whispers' are on, of %d groups (OURS)" % [on, open.size()])


# The rule's own: "name=number, name=number".
func _by_rules() -> void:
	var want := {}
	for part in Rules.text("world.states_set", "").split(",", false):
		var two := part.split("=")
		var id := int(names.get(two[0].strip_edges(), -1))
		if id > 0 and two.size() == 2 and two[1].strip_edges().is_valid_int():
			want[id] = int(two[1])
		else:
			push_warning("world states: the rule world.states_set: \"%s\" is no state's name with a number" % part)
	if want == _by_rule:
		return
	for s in _by_rule:
		put(s, 0)
	for s in want:
		put(s, want[s])
	_by_rule = want
	_dealt = []


## A whisper was done: it is off until others are dealt.
func finish(quest: int) -> void:
	ended[quest] = int(_dealt[0]) if not _dealt.is_empty() else int(floor(played / maxf(1.0, Rules.num("world.whispers_seconds", 3600.0))))
	for g in groups:
		for t in g.tasks:
			if int(t[2]) == quest and of(int(t[0])) == int(t[1]):
				put(int(t[0]), 0)


## The quests of the tasks that are on.
static func tasks_on() -> Array:
	var out := []
	for g in groups:
		for t in g.tasks:
			if of(int(t[0])) == int(t[1]) and not (t[2] in out):
				out.append(t[2])
	return out


func to_save() -> Dictionary:
	var out := {}
	for s in values:
		out[str(s)] = values[s]
	var off := {}
	for q in ended:
		off[str(q)] = ended[q]
	return {"played": played, "states": out, "ended": off}


func from_save(d: Dictionary) -> void:
	played = maxf(0.0, float(d.get("played", 0.0)))
	var got := {}
	var had = d.get("states", {})
	for s in (had if had is Dictionary else {}):
		if int(had[s]) != 0 and int(s) > 0:
			got[int(s)] = int(had[s])
	values = got
	ended = {}
	var off = d.get("ended", {})
	for q in (off if off is Dictionary else {}):
		ended[int(q)] = int(off[q])
	_dealt = []
	_by_rule = {}
