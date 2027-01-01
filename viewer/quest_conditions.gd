extends RefCounted
# The conditions a quest's callbacks carry of their own (docs/11 QD4m), and who a phase waits for but a condition hides.
#
# tScriptMessageMap.snoCondition (group 51): the event counts only while it holds. In 34 of the 211 quests of the chains it
# decides which way a phase leads: 484299, phase 9, has one talk for who has done the Orbei monastery and one for who has not.
# The core (condition.cpp) judges the leaves that ask for quests. What else a callback asks for is judged here, in three ways:
# yes, no, and null, "not known", which counts as yes for a callback: nothing of ours could ever make it true.
#   PlayerHealthSubcondition ("Player Is Alive")      flHeathPercent of the hero's life
#   GameVariableIsSet, PlayerVariableIsSet            HYPOTHESIS: the server's scripts set them. OURS: nobody does here, so no
#                                                     variable is set; of "continued" and "not continued" the second holds
#   CurrentWorldSubcondition (snoWorld)               the world he stands in
#   PlayerClassSubcondition                           fPlayerClass, a flag for each class in the items' order

#   Season (snoSeason, eComparisonOp)                 the season the hero plays in: OURS, the rule "vendors.season"
#   PlayerVariableString, ...VariableValue,           only where the facts have "unset" (a talk's lines, talk_lines.gd): OURS, no variable
#                                                     is set, its value is 0; a callback's stay not known
#   PlayerMercenaryClassUnlocked, ...ClassIsEquipped  eMercenaryClass has come, is hired or is the reinforcement (facts "mercenaries", mercenaries.gd)
#   those in NEVER                                    no: OURS, one who plays the campaign alone never has them about him

const Chains = preload("res://viewer/quest_chains.gd")
const Rules = preload("res://viewer/rules.gd")
# (as condition.cpp has it, condition_never)
const NEVER := ["AlwaysFalse", "ActiveSubzoneModifier", "CommunityModifier", "KeyedDungeonIsActive", "KeyedDungeonType", "DungeonAffix",
	"PlayerPlayingChallengerRift", "LocalCoopPlayer", "PlayerIsInLocalCoop", "PTR", "Blizzcon"]

static var _trees := {}      # condition -> its root nodes; filled by read(), on the worker


static func _sno(v) -> int:
	return int(v.sno) if v is Dictionary and v.get("sno") != null else -1


static func of(cb: Dictionary) -> int:
	return _sno((cb.get("tScriptMessageMap", {}) as Dictionary).get("snoCondition"))


static func _callbacks(record: Dictionary) -> Array:
	var out := []
	for ph in record.get("arQuestPhases", []):
		for cs in ph.get("arCallbackSets", []):
			out.append_array(cs.get("arCallbacks", []))
	return out


## Worker: the conditions of a quest's callbacks are read.
static func read(storage, record) -> void:
	for cb in (_callbacks(record) if record is Dictionary else []):
		know(storage, of(cb))


static func know(storage, id: int) -> void:
	if id > 0 and not _trees.has(id):
		var r = JSON.parse_string(storage.record_json(id))
		_trees[id] = r.get("ptRootCondition", []) if r is Dictionary and r.get("ptRootCondition") is Array else []


## Whether condition `id` holds: true, false, or null where it cannot be told (one not read among them). `facts`:
## {"progress": quest or chain -> [state, step, {callback: count}], "world", "class" (its place in the items' order), "life"
## (0 to 1)}, what is missing is not known.
static func holds(id: int, facts: Dictionary):
	var roots: Array = _trees.get(id, [])
	return _node(roots[0], facts) if not roots.is_empty() and roots[0] is Dictionary else null


static func _node(n: Dictionary, facts: Dictionary):
	var r = _asked(n, facts)
	return r if r == null else bool(r) != (int(n.get("bNegate", 0)) != 0)


static func _compares(have: float, op: int, asked: float) -> bool:
	return [is_equal_approx(have, asked), not is_equal_approx(have, asked), have < asked, have > asked, have <= asked, have >= asked][clampi(op, 0, 5)]


static func _asked(n: Dictionary, facts: Dictionary):
	var type := String(n.get("__type", "")).trim_suffix("Subcondition")
	var subs: Array = n.get("arConditions", []) if n.get("arConditions") is Array else []
	match type:
		"AllLogic", "AnyLogic", "NotLogic", "AtLeastLogic":
			var yes := 0
			var unknown := 0
			for s in subs:
				var h = _node(s, facts)
				yes += 1 if h == true else 0
				unknown += 1 if h == null else 0
			if type == "NotLogic":
				return null if unknown > 0 else yes == 0 and not subs.is_empty()
			var least: int = subs.size() if type == "AllLogic" else 1 if type == "AnyLogic" else int(n.get("nMinimum", 1))
			return true if yes >= least else null if yes + unknown >= least else false
		"Quest", "QuestPartyWide":
			# (as condition.cpp has it: a quest not listed is in state 0, eStepComparison 1 asks for another step, of a quest done the step says nothing)
			var at: Array = (facts.get("progress", {}) as Dictionary).get(_sno(n.get("snoQuest")), [0, -1])
			var step := int(n.get("nStepUID", -1))
			return int(at[0]) == int(n.get("eState", -1)) and (step == -1 or int(at[0]) == 3 or (step == int(at[1])) != (int(n.get("eStepComparison", 0)) == 1))
		"QuestCallback", "QuestPartyWideCallback":
			var at: Array = (facts.get("progress", {}) as Dictionary).get(_sno(n.get("snoQuest")), [0, -1])
			var step := int(n.get("nStepUID", -1))
			if int(at[0]) != 2 or step != -1 and step != int(at[1]):
				return false
			var had: Dictionary = at[2] if at.size() > 2 else {}
			return _compares(float(had.get(int(n.get("nCallbackUID", -1)), 0)), int(n.get("eComp", 0)), float(n.get("nCount", 0)))
		"QuestChain":
			return int(((facts.get("progress", {}) as Dictionary).get(_sno(n.get("snoQuestChain")), [0, -1]) as Array)[0]) == int(n.get("eState", -1))
		"PrivateGame":
			return true
		"PublicGame", "GameVariableIsSet", "PlayerVariableIsSet":
			return false
		"PlayerMercenaryClassUnlocked", "PlayerMercenaryClassIsEquipped":
			if not facts.has("mercenaries"):
				return false if facts.has("unset") and type == "PlayerMercenaryClassIsEquipped" else null
			var merc: Dictionary = facts.mercenaries
			var which := int(n.get("eMercenaryClass", -1))
			var is_so: bool = (merc.open as Array).has(which) if type == "PlayerMercenaryClassUnlocked" else which == int(merc.helper if int(n.get("bIsReinforcement", 0)) != 0 else merc.hired)
			return is_so == (int(n.get("eComparisonOp", 0)) == 0)
		"PlayerVariableString":
			return false if facts.has("unset") else null
		"GameVariableValue", "PlayerVariableValue":
			return _compares(0.0, int(n.get("eComparisonOp", 0)), float(n.get("nValue", 0))) if facts.has("unset") else null
		"Season":
			var same: bool = n.get("snoSeason") is Dictionary and String(n.snoSeason.get("name", "")) == Rules.text("vendors.season", "Eternal")
			return same == (int(n.get("eComparisonOp", 0)) == 0)
		"PlayerHealth":
			return _compares(float(facts.life), int(n.get("eComparisonOp", 3)), float(n.get("flHeathPercent", 0))) if facts.has("life") else null
		"CurrentWorld":
			return _sno(n.get("snoWorld")) == int(facts.world) if int(facts.get("world", -1)) > 0 and _sno(n.get("snoWorld")) > 0 else null
		"PlayerClass":
			var flags = n.get("fPlayerClass")
			var at := int(facts.get("class", -1))
			return int(flags[at]) != 0 if flags is Array and at >= 0 and at < flags.size() else null
	return false if type in NEVER else null


# ---- who a phase waits for but a condition hides ----
# A talk, a use or a kill (events 10, 11, 32, 78, 83, 0) names a marker whose layer (snoCampaignEnableCondition) or whose own
# server data (snoPhasingVisibilityCondition) asks for something that does not hold in that very phase: in 17 quests of the
# chains, a variable the server sets, or a state of the quest it is never in while it is under way (2485933 asks for 1 of the
# quest whose phase 145 has the talk). OURS: what the phase needs in order to go on is there.
const NEEDS := [0, 10, 11, 32, 78, 83]
const USES := [32, 78, 83]


static func _first(v) -> Dictionary:
	return v[0] if v is Array and not v.is_empty() and v[0] is Dictionary else {}


static func targets(cb: Dictionary) -> Array:
	var out := []
	for f in (cb.get("tScriptMessageMap", {}) as Dictionary).get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			if pf is Dictionary and pf.get("tMarkerHandle") is Dictionary and _sno(pf.tMarkerHandle.get("snoMarkerSet")) > 0:
				out.append("%d:%d" % [_sno(pf.tMarkerHandle.snoMarkerSet), int(pf.tMarkerHandle.get("nID", -1))])
	return out


## Worker: marker ("set:id") the quest's talks, uses and kills name -> {"shown": its conditions, "used": the gizmo's,
## "counts": condition -> the callbacks whose count it asks for}.
## `markers` ("set:id" -> {sno}): those of the world, for the callbacks that name an actor alone: "actor:<sno>" -> its markers.
static func hiding(storage, record, markers := {}) -> Dictionary:
	var asked := {}
	var by_actor := {}
	for cb in (_callbacks(record) if record is Dictionary and not markers.is_empty() else []):
		var a := _alone(cb)
		if a > 0 and not by_actor.has(a):
			by_actor[a] = markers.keys().filter(func(k): return int(markers[k].get("sno", -1)) == a and int(String(k).get_slice(":", 0)) > 0)
			for k in by_actor[a]:
				asked.get_or_add(int(String(k).get_slice(":", 0)), {})[int(String(k).get_slice(":", 1))] = true
	for cb in (_callbacks(record) if record is Dictionary else []):
		if int((cb.get("tScriptMessageMap", {}) as Dictionary).get("eEventType", -1)) in NEEDS:
			for k in targets(cb):
				asked.get_or_add(int(String(k).get_slice(":", 0)), {})[int(String(k).get_slice(":", 1))] = true
	var out := {}
	for ms in asked:
		var rec = JSON.parse_string(storage.record_json(ms))
		if not (rec is Dictionary):
			continue
		for m in rec.get("tMarkerSet", []):
			if not (m is Dictionary) or not (asked[ms] as Dictionary).has(int(m.get("nID", -1))):
				continue
			var b := _first(m.get("ptBase"))
			var fits := func(c: int) -> bool: return c > 0
			var shown := [_sno(rec.get("snoCampaignEnableCondition")), _sno(_first(b.get("ptServerData")).get("snoPhasingVisibilityCondition"))].filter(fits)
			var used := [_sno(_first(_first(b.get("ptActorGizmoData")).get("ptGizmoConditionData")).get("snoGizmoCondition"))].filter(fits)
			if not shown.is_empty() or not used.is_empty():
				var counts := {}
				for c in shown + used:
					counts[c] = _counted(JSON.parse_string(storage.record_json(c)), [])
				out["%d:%d" % [ms, int(m.nID)]] = {"shown": shown, "used": used, "counts": counts}
	for a in by_actor:
		if not (by_actor[a] as Array).is_empty():
			out["actor:%d" % a] = by_actor[a]
	return out


# The actor a use names without a marker, -1 for none.
static func _alone(cb: Dictionary) -> int:
	if not int((cb.get("tScriptMessageMap", {}) as Dictionary).get("eEventType", -1)) in USES or not targets(cb).is_empty():
		return -1
	for f in cb.tScriptMessageMap.get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			if pf is Dictionary and _sno(pf.get("snoActor")) > 0:
				return _sno(pf.snoActor)
	return -1


# The markers a callback needs: those it names, or of the actor it names alone the first, unless one of his is not hidden.
static func _needed(cb: Dictionary, hides: Dictionary, held: Callable) -> Array:
	var named := targets(cb)
	var a := _alone(cb)
	if a <= 0 or not hides.has("actor:%d" % a):
		return named
	for k in hides["actor:%d" % a]:
		var h: Dictionary = hides.get(k, {})
		if ((h.get("shown", []) as Array) + (h.get("used", []) as Array)).all(func(c): return held.call(int(c))):
			return []
	return [hides["actor:%d" % a][0]]


static func _counted(x, out: Array) -> Array:
	if x is Dictionary:
		if x.has("nCallbackUID"):
			out.append(int(x.nCallbackUID))
		for v in x.values():
			_counted(v, out)
	elif x is Array:
		for v in x:
			_counted(v, out)
	return out


## The conditions to be held true while `phase` waits: none when one of its ways on hides nothing the player needs (a phase
## that ends the quest wants every talk it has: each of its sets is looked at).
## `held`: Callable(condition) -> bool, `had`: Callable(callback) -> bool, `counts`: Callable(callback) -> whether its own
## condition lets it count.
static func to_open(phase: Dictionary, hides: Dictionary, held: Callable, had := func(_cb): return false, counts := func(_cb): return true) -> Array:
	var out := []
	var ends := int(phase.get("dwFlags", 0)) & Chains.ENDS
	var uids := []
	for cs in phase.get("arCallbackSets", []):
		uids.append_array((cs.get("arCallbacks", []) as Array).map(func(cb): return int(cb.get("dwUID", -1))))
	for cs in phase.get("arCallbackSets", []):
		if (cs.get("ptLink", []) as Array).is_empty() and not ends:
			continue
		var all: Array = cs.get("arCallbacks", [])
		if all.any(func(cb): return not counts.call(cb)):
			continue
		var shut := []
		for cb in all:
			var type := int((cb.get("tScriptMessageMap", {}) as Dictionary).get("eEventType", -1))
			if not (type in NEEDS) or had.call(cb):
				continue
			for k in _needed(cb, hides, held):
				var h: Dictionary = hides.get(k, {})
				for c in (h.get("shown", []) as Array) + ((h.get("used", []) as Array) if type in USES else []):
					# (one that asks for the count of another callback of the phase: the phase itself brings it about)
					var brought: bool = ((h.get("counts", {}) as Dictionary).get(c, []) as Array).any(func(n): return n in uids and n != int(cb.get("dwUID", -1)))
					if not brought and not held.call(int(c)) and not (int(c) in shut):
						shut.append(int(c))
		if shut.is_empty() and not ends and all.any(func(cb): return int((cb.get("tScriptMessageMap", {}) as Dictionary).get("eEventType", -1)) in NEEDS + [50, 52, 60]):
			return []
		for c in shut:
			if not (c in out):
				out.append(c)
	return out
