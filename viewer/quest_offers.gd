extends RefCounted
# Which quests beside the campaign a hero may take, when, and by what (docs/11_quests.md QD8). From the records alone; side_play.gd
# plays by it. All of it is read from QuestDefinition (group 31), once, and kept on the disk.
#
#   eQuestType 0, ePlayerQuestType 0       a side quest (the bounties are 0 and 1, small quests have an eQuestType of their own)
#   snoStartCondition                      holds, or it cannot be taken ("Level28Plus", "Campaign_Public")
#   arRequiredCompletedQuests              all done, or it cannot be taken
#   arQuestPhases[].eType 1                the offer: how it is taken, before the phase it starts in (dwFlags 2). Each of its sets is
#                                          one way: a talk with a giver (event 11: marker or actor, and the conversation), a thing used
#                                          (32, 83), an item had (18, 84), a quest done (41), a land entered (75), an item handed to
#                                          someone (23), an achievement earned (28), a world entered (49). A message of the server's
#                                          (36) stands beside another way in all five that have one, and never comes.
#                                          326 of 504 side quests have one, none has two; its marks are of eIndicatorType 3, and its
#                                          link leads to the phase the quest starts in (400 of 418)
#   fPrioritySideQuest, ePrioritySideQuestType   which of GlobalUIData.arPrioritySideQuestIcons is its mark (that list is in the type's
#                                          order: 1 is the season's, 3 what unlocks a feature)
#   tRequirementsToBeActive.arSeasons      the seasons it belongs to
# HYPOTHESIS: one without an offer, but with a condition or quests before it, begins by itself as soon as these allow it (the quests of
# the classes). One with neither is begun by the server's script only: never here. Nor is one whose condition but forbids, every leaf of
# it negated ("QST_TormentUnlock_StartCondition": its own hidden achievement not earned): true of every new hero, it tells no time.
#
# A stronghold's quest (group 96, eQuestChainType 2) has no offer and no condition. HYPOTHESIS: it is under way while the hero is in the
# chain's snoSubzone and it is not done.

const Chains = preload("res://viewer/quest_chains.gd")
const Conditions = preload("res://viewer/quest_conditions.gd")
const GROUP := 31
const OFFER := 1             # QuestPhase.eType
const SIDE := 0
const STRONGHOLD := 2        # eQuestChainType
const TALK := 11
const TALK_BEGUN := 10
const USES := [32, 78, 83]
const HAD := [18, 84]
const DONE := 41
const LAND := 75
const HANDED := 23
const EARNED := 28
const WORLD := 49
const KEYS := {"talk": "snoConversation", "actor": "snoActor", "item": "snoItem", "quest": "snoQuest", "land": "snoSubzone", "achievement": "snoAchievement", "entered": "snoWorld"}

static var all := {}         # quest -> {name, if, after, begin, area, prio, seasons, ways: [{to, asks: [{...}]}]}


static func _sno(v) -> int:
	return int(v.sno) if v is Dictionary and v.get("sno") != null else -1


static func key_of(h) -> String:
	return "%d:%d" % [_sno(h.get("snoMarkerSet")), int(h.get("nID", -1))] if h is Dictionary and _sno(h.get("snoMarkerSet")) > 0 else ""


## What the record of a quest says of its taking, {} when it is no side quest.
static func of_record(q: Dictionary, name := "") -> Dictionary:
	if int(q.get("eQuestType", -1)) != SIDE or int(q.get("ePlayerQuestType", -1)) != SIDE or not (q.get("arQuestPhases") is Array) or (q.arQuestPhases as Array).is_empty():
		return {}
	var out := {"name": name, "if": _sno(q.get("snoStartCondition")), "after": [], "begin": Chains.start_phase(q), "area": _sno(q.get("snoLevelArea")),
		"items": [], "prio": int(q.get("ePrioritySideQuestType", 0)) if int(q.get("fPrioritySideQuest", 0)) != 0 else -1, "seasons": [], "offered": false, "ways": []}
	for a in (q.get("arRequiredCompletedQuests") if q.get("arRequiredCompletedQuests") is Array else []):
		if _sno(a) > 0:
			out.after.append(_sno(a))
	for x in (q.get("arQuestItems") if q.get("arQuestItems") is Array else []):
		if _sno(x) > 0:
			out["items"].append(_sno(x))
	var needs = q.get("tRequirementsToBeActive")
	for s in (needs.get("arSeasons") if needs is Dictionary and needs.get("arSeasons") is Array else []):
		if s is Dictionary and s.has("name"):
			out.seasons.append(String(s.name))
	for p in q.arQuestPhases:
		if int(p.get("eType", 0)) != OFFER:
			continue
		out.offered = true
		for cs in p.get("arCallbackSets", []):
			var links = cs.get("ptLink")
			var asks := []
			for cb in cs.get("arCallbacks", []):
				asks.append(_ask(cb))
			if links is Array and not links.is_empty() and not asks.is_empty():
				out.ways.append({"to": int(links[0].get("dwDestinationPhaseUID", -1)), "asks": asks})
	return out


static func _ask(cb: Dictionary) -> Dictionary:
	var mm: Dictionary = cb.get("tScriptMessageMap", {})
	var a := {"type": int(mm.get("eEventType", -1)), "need": maxi(1, int(cb.get("nNeeded", 1))), "if": _sno(mm.get("snoCondition")), "marker": "", "set": "",
		"talk": -1, "actor": -1, "item": -1, "quest": -1, "land": -1, "achievement": -1, "entered": -1, "world": _sno(cb.get("snoWorld"))}
	for f in mm.get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			if not (pf is Dictionary):
				continue
			if pf.get("tMarkerHandle") is Dictionary and key_of(pf.tMarkerHandle) != "":
				a.marker = key_of(pf.tMarkerHandle)
				a.set = String(pf.tMarkerHandle.snoMarkerSet.get("name", ""))
			for k in KEYS:
				if _sno(pf.get(KEYS[k])) > 0:
					a[k] = _sno(pf[KEYS[k]])
	return a


## Every side quest, from a reader (a thread's own, or the worker's). The quests of the chains are not among them.
static func read(st) -> Dictionary:
	var out := {}
	var chained := {}
	for c in st.toc_entries(Chains.GROUP):
		var r = JSON.parse_string(st.record_json(int(c.id)))
		for s in (r.get("arSteps", []) if r is Dictionary else []):
			chained[_sno(s.get("snoQuest"))] = true
	for e in st.toc_entries(GROUP):
		if chained.has(int(e.id)):
			continue
		var text: String = st.record_json(int(e.id))
		if text == "":
			continue
		var q = JSON.parse_string(text)
		var o := of_record(q, String(e.get("name", ""))) if q is Dictionary else {}
		if o.is_empty():
			continue
		o["roots"] = _roots(st, int(o["if"]))
		for w in o.ways:
			for a in w.asks:
				a["roots"] = _roots(st, int(a["if"]))
		out[int(e.id)] = o
	return out


static func _roots(st, condition: int) -> Array:
	var r = JSON.parse_string(st.record_json(condition)) if condition > 0 else null
	return r.ptRootCondition if r is Dictionary and r.get("ptRootCondition") is Array else []


## Why quest `id` cannot be taken now, "" when it can: "done", "taken", "quests", "season", "condition", "server".
## `done`, `taken`: quest -> true; `facts`: as quest_conditions.gd asks for them (what they do not know bars it); `season`: its name.
static func barred(id: int, done: Dictionary, taken: Dictionary, facts: Dictionary, season := "") -> String:
	var o: Dictionary = all.get(id, {})
	if o.is_empty():
		return "server"
	if done.has(id):
		return "done"
	if taken.has(id):
		return "taken"
	if not o.offered and int(o["if"]) <= 0 and (o.after as Array).is_empty():
		return "server"
	if not o.offered and (o.after as Array).is_empty() and only_forbids(o.roots):
		return "server"
	if not (o.after as Array).all(func(q): return done.has(int(q))):
		return "quests"
	if not (o.seasons as Array).is_empty() and not (season in o.seasons):
		return "season"
	if int(o["if"]) > 0 and Conditions.judge(o.roots, facts) != true:
		return "condition"
	return ""


## The things of quest `id` that leave the bag when it is over (QuestDefinition.arQuestItems, 210 quests, none of whose phases takes any):
## those no quest still to come lists too (the bear's heart of the first of the crone's quests is the second's as well).
static func items_gone(id: int, done: Dictionary) -> Array:
	return (all.get(id, {}).get("items", []) as Array).filter(func(x): return not all.keys().any(func(q):
		return int(q) != id and not done.has(int(q)) and x in all[q].get("items", [])))


## Whether a condition says only what must not be: no leaf of it stands unnegated.
static func only_forbids(nodes: Array, turned := false) -> bool:
	return nodes.all(func(n):
		if not (n is Dictionary):
			return true
		var no: bool = turned != (int(n.get("bNegate", 0)) != 0)
		return only_forbids(n.arConditions, no) if n.get("arConditions") is Array else no)


## Whether `ask` (of a way) is had by what happened: `what` {type, and of marker, talk, actor, item, quest, land what is known}.
static func answers(ask: Dictionary, what: Dictionary) -> bool:
	if int(ask.type) != int(what.get("type", -2)):
		return false
	if String(ask.marker) != "" and ask.marker != what.get("marker", ""):
		return false
	for k in KEYS:
		if int(ask.get(k, -1)) > 0 and not (k == "actor" and String(ask.marker) != "") and int(ask[k]) != int(what.get(k, -2)):
			return false
	return true


## The quest of the stronghold whose land `zone` is and its chain, [-1, -1] for none.
static func stronghold(zone: int) -> Array:
	for c in Chains._chains:
		var ch: Dictionary = Chains._chains[c]
		if int(ch.type) == STRONGHOLD and zone > 0 and int(ch.get("zone", -1)) == zone and not (ch.steps as Array).is_empty():
			return [int(ch.steps[0]), int(c)]
	return [-1, -1]
