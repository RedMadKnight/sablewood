extends RefCounted
# The campaign's order and a quest's ends, from the records alone (docs/11 QD2, QD5).
#
# QuestChainDefinition (group 96): arSteps, the chain's quests in order; arRequiredCompletedQuestChains, the chains
# to be done before it; eQuestChainType 1 for the campaign's chains, 2 for the strongholds'.
# QuestPhase.dwFlags: 2 marks the phase a quest starts in, 4 those it ends in. Checked on the 211 quests of all
# chains: each has exactly one with 2, and one with 4 can be reached from it; in 82 of them the phase with 2 is not
# the first in the array.
# snoSubzone, unk_ae5705a, unk_38d32f4, unk_87e63cb, unk_2feafdd: which lands are private and which public (game_kind.gd).

const GROUP := 96
const CAMPAIGN := 1       # eQuestChainType
const STARTS := 2         # QuestPhase.dwFlags
const ENDS := 4

static var _chains := {}   # chain -> {steps, after, type, zone, shuts, frees}; read once
static var _before := {}   # chain -> {the chains done before it, near and far}


static func _sno(v) -> int:
	return int(v.sno) if v is Dictionary and v.has("sno") else -1


## The uid of the phase a quest (its record) starts in; the first of the array when none is marked; -1: no phases.
static func start_phase(q: Dictionary) -> int:
	var all: Array = q.get("arQuestPhases", [])
	for p in all:
		if int(p.get("dwFlags", 0)) & STARTS:
			return int(p.dwUID)
	return int(all[0].dwUID) if not all.is_empty() else -1


## All the chains (reads their records the first time: for the worker, or while it has no job).
static func read(storage) -> Dictionary:
	if _chains.is_empty():
		for e in storage.toc_entries(GROUP):
			var r = JSON.parse_string(storage.record_json(int(e.id)))
			if r is Dictionary and r.get("arSteps") is Array:
				_chains[int(e.id)] = {"name": String(e.get("name", "")), "type": int(r.get("eQuestChainType", 0)),
					"steps": (r.arSteps as Array).map(func(s): return _sno(s.get("snoQuest"))),
					"after": (r.get("arRequiredCompletedQuestChains", []) as Array).map(func(c): return _sno(c)),
					"zone": _sno(r.get("snoSubzone")),
					"shuts": _lands(r, "unk_ae5705a", "unk_38d32f4"), "frees": _lands(r, "unk_87e63cb", "unk_2feafdd")}
	return _chains


# The subzones a chain's field lists, with its own one where the flag says so.
static func _lands(r: Dictionary, field: String, own: String) -> Array:
	var out := (r.get(field) as Array).map(func(z): return _sno(z)) if r.get(field) is Array else []
	if int(r.get(own, 0) if r.get(own) != null else 0) != 0 and not (_sno(r.get("snoSubzone")) in out):
		out.append(_sno(r.get("snoSubzone")))
	return out.filter(func(z): return z > 0)


## Whether chain `c` begins only once chain `first` is done, by its arRequiredCompletedQuestChains and theirs.
static func comes_after(c: int, first: int) -> bool:
	if not _before.has(c):
		var all := {}
		var look: Array = (_chains[c].after as Array).duplicate() if _chains.has(c) else []
		while not look.is_empty():
			var a: int = look.pop_back()
			if not all.has(a):
				all[a] = true
				look.append_array(_chains[a].after if _chains.has(a) else [])
		_before[c] = all
	return _before[c].has(first)


## The chains begun, for the conditions (QuestChainSubcondition.eState): chain -> [1 under way or 2 done, -1]. Of the
## chains read already; `quest` is the one under way.
static func states(done: Array, quest: int) -> Dictionary:
	var r := {}
	for c in _chains:
		var steps: Array = _chains[c].steps
		if steps.is_empty():
			continue
		if steps.all(func(q): return q in done and q != quest):
			r[c] = [2, -1]
		elif steps.any(func(q): return q in done or q == quest):
			r[c] = [1, -1]
	return r


## Whether the campaign of the game itself is done (PostCampaignCompleteSubcondition): each of its chains, but those of the
## expansions. HYPOTHESIS: an expansion's are told by their names alone ("X1_Naha_Kurast", "X2_Skov_Temis"). null before read().
static func campaign_done(done: Array):
	var own := _chains.values().filter(func(c): return int(c.type) == CAMPAIGN and not (c.steps as Array).is_empty() \
		and not (String(c.get("name", "")).left(1) == "X" and String(c.get("name", "")).substr(1, 1).is_valid_int()))
	return own.all(func(c): return (c.steps as Array).all(func(q): return q in done)) if not own.is_empty() else null


## The campaign's quest that comes after `quest`, with the quests `done`: the chain's next step; at its end the first
## step not done of a chain whose required chains are all done. Of several (the game lets the player choose his act)
## OURS: one that follows the chain just done first, then the lowest id. -1: none is left.
static func next(chains: Dictionary, done: Array, quest: int) -> int:
	var here := -1
	for c in chains:
		if quest in chains[c].steps:
			here = int(c)
			break
	var open := func(c: int) -> int:
		for q in chains[c].steps:
			if not (q in done):
				return int(q)
		return -1
	if here > 0:
		var steps: Array = chains[here].steps
		for i in range(steps.find(quest) + 1, steps.size()):
			if not (steps[i] in done):
				return int(steps[i])
	var ids := chains.keys()
	ids.sort()
	for near in [true, false]:
		for c in ids:
			if int(chains[c].type) != CAMPAIGN or near and not (here in chains[c].after):
				continue
			if (chains[c].after as Array).all(func(a): return not chains.has(a) or open.call(int(a)) < 0):
				var q: int = open.call(int(c))
				if q > 0:
					return q
	return -1
