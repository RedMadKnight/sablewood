extends RefCounted
# The states of the world (WorldState, group 86; docs/11_conditions.md "World states"): 868 named numbers. Their records hold nothing but
# dwFlags 0; all is in who asks for them: 372 conditions (WorldStateSubcondition: snoWorldState, eComparisonOp, nValue) and each task of the
# Tree of Whispers (GlobalBountyData.arBountyGroups[].arBounties[]: snoWorldState and the nValue at which the task is on).
# The game's server sets them (WorldStateUpdateMessage). What stands in for it here, all OURS:
#   - the tasks: of each group whose own snoCondition holds, `world.whispers_each` are on at a time, others every
#     `world.whispers_seconds` of play. Two tasks may share a state with different numbers: one of them is on then;
#   - a state named in the rule `world.states_set` ("SME_LNY=1, ...", by the records' names) has the number given there;
#   - every other one is 0.
# They are kept with the hero (the save's part "world_states"), with the time played that the tasks are dealt by.

const Rules = preload("res://viewer/rules.gd")
const Conditions = preload("res://viewer/quest_conditions.gd")
const GLOBALS := 21
const STATES := 86

## State -> its number; one that is not in it is 0. Another dictionary after each change: the worker may be reading the one before.
static var values := {}
static var groups := []         # [{"if": condition or -1, "tasks": [[state, number, quest], ...]}]; read()
static var names := {}          # a state's name -> its record

var played := 0.0               # s of play the tasks are dealt by
var _dealt := []                # what they were dealt for last: [period, the groups open, the rules]
var _by_rule := {}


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
				out.append({"if": ask, "tasks": tasks})
	groups = out
	var found := {}
	for e in st.toc_entries(STATES):
		found[String(e.name)] = int(e.id)
	names = found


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
	for i in open:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([period, i])
		var left: Array = (groups[i].tasks as Array).filter(func(t): return not set_now.has(t[0]))
		for n in mini(each, left.size()):
			var t: Array = left[rng.randi_range(0, left.size() - 1)]
			set_now[t[0]] = t[1]
			left = left.filter(func(o): return o[0] != t[0])
			if left.is_empty():
				break
	for s in set_now:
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
	return {"played": played, "states": out}


func from_save(d: Dictionary) -> void:
	played = maxf(0.0, float(d.get("played", 0.0)))
	var got := {}
	var had = d.get("states", {})
	for s in (had if had is Dictionary else {}):
		if int(had[s]) != 0 and int(s) > 0:
			got[int(s)] = int(had[s])
	values = got
	_dealt = []
	_by_rule = {}
