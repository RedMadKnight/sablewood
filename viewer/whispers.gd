extends "res://viewer/quests_beside.gd"
# The whispers, the tasks of the Tree of Whispers (a child of side_play.gd; docs/11_quests.md QD10): taken, done, counted, rewarded.
#
# From the records:
#   GlobalBountyData.arBountyGroups[].arBounties[]   which there are and when one is on (world_states.gd deals the states);
#   QuestDefinition of each: what is to be done (arQuestPhases), where (snoBountySubzone; snoBountyDungeonSubzone: the cellar or
#       dungeon), its place (vecStartLocation), its kind (gbidBountyDefinition: the hash of a name in the table BountyDefinitions);
#   BountyDefinitionEntry.dwBountyPoints   the Grim Favors it is worth (1, 3 or 5), hIconNormal its mark; one of a kind the table does not
#       have: GlobalData.arBountyMetaProgressValues by eBountyTier, the same 1, 3, 5;
#   GlobalData.dwMaxBountyMetaProgressPoints 14   more favors than that are not kept;
#   the quests "Bounty_Meta_Quest*"   where the favors are given: the tree, its crows, each with the talk "Offer Penance" (event 10);
#   the texts "Collect 10 Grim Favors", "When 10 Grim Favors have been obtained": how many it takes. No field has the number.
# HYPOTHESES: a whisper of slaying counts the foes slain in its land; a cellar is done when its foes have fallen (OWC_Cellar_Generic,
#   1063184, ends so); the favors are all given at once.
# OURS (the game's server does it): a whisper on is taken by coming into its land, and is over when others are dealt; a dungeon is done
#   with the fall of its boss; experience and gold for each (rules whispers.*); the tree lets the hero choose among three caches, and what
#   is in one is drawn by items.gd for the part of the body its name tells (the caches' treasure classes, group 52, are not in the files).
#   Every foe slain in its land gives motes of the harvest (19; the texts: "from any slain foe"), how many is the rule
#   whispers.motes_each.
# A whisper that waits for a local event (85) is silenced by one done in the level area it names (local_events.gd); the place it starts at
#   has one as long as it is on. The harvest's altar: the marker set its own callback names holds the altar, its foes and a quest of their
#   own (41), which local_events.gd puts down at the whisper's place and plays.
# One hunted down: the message it waits for (36) names a marker of the template all of them share (1207017, a switch, two waves and the
#   hunted one, with a quest of its own). Who comes stands in the sets made of that template. HYPOTHESIS: which of them is a whisper's is
#   told by the names alone (the quest Bounty_Assassinate_Tier1_Scos_DrownedRanged_Refactor, the set ..._Scos_DrownedRanged); where no name
#   fits, one of the same region (OURS).
# One of a world boss or a legion (86) starts at the marker of that event (world_events.gd has it there as long as the whisper is on).
# The Helltide's: cinders got (20), and a message counted many times over beside the falls of some families (HelltideDemonKilled beside
#   demons and Fallen): HYPOTHESIS: each such fall sends it.
# Not done: whispers that wait for what does not happen here: the seasons' own, patrols (BOUNTY_PATROL_*), the Helltide's rituals, towers,
#   wolves and doomsayers, the fields of hatred.

const WorldStates = preload("res://viewer/world_states.gd")
const Offers = preload("res://viewer/quest_offers.gd")
const GameText = preload("res://viewer/game_text.gd")
const Gems = preload("res://viewer/gems.gd")
const SaveGame = preload("res://viewer/save_game.gd")
const Pool = preload("res://viewer/pool.gd")
const KEPT := "4 small"               # of the list on the disk
const WORDS := 375854             # the string list Bounties
const GIVING := "Bounty_Meta_Quest"
const GIVEN_WORD := "BountyMetaQuestCompleted"      # the message the quest of the tree waits for (594256 phase 11)
const PLACE_DONE := 87
const EVENT_DONE := 85
const ITEM_GOT := 19
const MONEY_GOT := 20
const MESSAGE := 36
const MARKER_SETS := 24
const EVENT_OF_WORLD := 86        # a world boss or a legion done (ScriptEventParamSelf or Player alone: which one, the whisper's own place tells)
const MANY := 8                   # a message asked for so often is one of each fall (as rule events.by_fall_from, HYPOTHESIS)
const SUM := 42
const TALK_BEGINS := 10
const RANK_BOSS := 4
const CACHE := "BountyMeta_Cache_"
# OURS, by the caches' texts ("gear with a focus on helms"): which things. Those named "_Upgraded", "_Ancestral" and so on are the same
# ones for higher worlds: not offered.
const CACHES := {"Helms": {"slot": "helm"}, "ChestArmors": {"slot": "chest"}, "Legs": {"slot": "legs"}, "Boots": {"slot": "boots"}, "Gloves": {"slot": "gloves"},
	"Rings": {"slot": "ring1"}, "Amulets": {"slot": "amulet"}, "1HWeapons": {"slot": "main_hand", "two_handed": false}, "2HWeapons": {"slot": "main_hand", "two_handed": true}, "Chaos": {}}

signal favored(now: int)          # the Grim Favors are another number
signal rewarded(cache: int, things: Array)

var info := {}                    # {tasks: {quest: {...}}, asks: [...], caches: {name: item}, metas: [...], most: 14}; read()
var favors := 0
var given := 0                    # how often the tree was given its favors
var own := Ledger.blank()         # the whispers under way: a book of their own
var _task = null
var _offering := false
var _quiet := 0.0
var _slain_in := -1               # the world of a cellar where a foe has fallen
var _told := {}                   # whispers told of since they were dealt


func _ready() -> void:
	SaveGame.attach("whispers", self)
	if not Rules.flag("whispers.play", true):
		return
	var st = Game.storage.beside() if Game.storage != null and Game.storage.has_method("beside") else null
	if st == null:
		if Game.storage != null and Game.storage.has_method("toc_entries") and ClassDB.class_exists("SwStorage") and Game.storage.get_class() == "SwStorage":
			Game.run_soon(self, func(): return Game.kept_as("whispers", KEPT, func(): return read(Game.storage)), func(d): info = d)
		return
	var got := [{}]
	_task = Pool.add(func(): got[0] = Game.kept_as("whispers", KEPT, func(): return read(st)), "the whispers")
	while not Pool.ended(_task):
		await get_tree().process_frame
	Pool.take(_task)
	info = got[0]
	if info.is_empty():
		print("whispers: none read")
		return
	print("whispers: %d read, %d of them can be done here" % [info.tasks.size(), info.tasks.values().filter(func(t): return t.can).size()])



static func _ref(v) -> int:
	return int(v.sno) if v is Dictionary and v.get("sno") != null else -1


## The gbid of a name: what gbidBountyDefinition holds ("Bounty_Type_Culling": 0x386a7d8f).
static func gbid(name: String) -> String:
	var h := 0
	for c in name.to_lower().to_utf8_buffer():
		h = (h * 33 + c) & 0xffffffff
	return "0x%08x" % h


## Everything of them, from a reader of a thread's own.
static func read(st) -> Dictionary:
	var out := {"tasks": {}, "asks": [], "caches": {}, "metas": [], "most": 0}
	var kinds := {}
	var by_tier := {}
	for e in st.toc_entries(20):
		if String(e.name) == "BountyDefinitions":
			var r = JSON.parse_string(st.record_json(int(e.id)))
			for t in (r.get("ptData", []) if r is Dictionary else []):
				for d in t.get("tEntries", []):
					kinds[gbid(String(d.tHeader.szName))] = d
	var small := small_events(st)
	var ids := {}
	for e in st.toc_entries(WorldStates.GLOBALS):
		if not (String(e.name) in ["bounties", "globals"]):
			continue
		var r = JSON.parse_string(st.record_json(int(e.id)))
		for c in (r.get("ptContent", []) if r is Dictionary else []):
			if not (c is Dictionary):
				continue
			out.most = maxi(out.most, int(c.get("dwMaxBountyMetaProgressPoints", 0)))
			for v in (c.get("arBountyMetaProgressValues") if c.get("arBountyMetaProgressValues") is Array else []):
				by_tier[int(v.get("eTier", -1))] = int(v.get("nMetaProgressValue", 0))
			for g in (c.get("arBountyGroups") if c.get("arBountyGroups") is Array else []):
				for b in g.get("arBounties", []):
					ids[_ref(b.get("snoQuest"))] = true
	var worlds := {}
	var made_of := {}      # a template -> the sets made of it, [[set, name], ...]
	for id in ids:
		var q = JSON.parse_string(st.record_json(id)) if id > 0 else null
		if not (q is Dictionary):
			continue
		var d: Dictionary = kinds.get(str(q.get("gbidBountyDefinition")), {})
		var inside := _ref(q.get("snoBountyDungeonSubzone"))
		if inside > 0 and not worlds.has(inside):
			var z = JSON.parse_string(st.record_json(inside))
			worlds[inside] = _ref(z.get("snoPrimaryWorld")) if z is Dictionary else -1
		var at: Array = q.get("vecStartLocation", [0, 0, 0])
		var altar := altar_of(st, q)
		if not altar.is_empty() and message_of(q, int(altar.set)):
			if not made_of.has(altar.set):
				made_of[altar.set] = Array(st.prefabs_naming(int(altar.set))).filter(func(s): return int(s) != int(altar.set)).map(func(s): return [int(s), String(st.sno_info(int(s)).get("name", ""))])
			altar["set"] = named_alike(String(st.sno_info(id).get("name", "")), made_of[altar.set], int(altar.set))
			altar["hunt"] = true
		var start = q.get("tMarkerHandleStartLocation")
		out.tasks[id] = {"land": _ref(q.get("snoBountySubzone")), "inside": String(q.snoBountyDungeonSubzone.get("name", "")) if inside > 0 else "",
			"world": int(worlds.get(inside, -1)), "cellar": int(q.get("eBountyType", 0)) == 7, "at": [float(at[0]), float(at[1]), float(at[2])], "in": _ref(q.get("snoWorldStartLocation")),
			"points": int(d.get("dwBountyPoints", 0)) if not d.is_empty() else int(by_tier.get(int(q.get("eBountyTier", 0)), 1)),
			"icon": int(d.get("hIconNormal", 0)), "can": can_be_done(q, altar, small), "altar": altar, "small": _small_of(q, small), "events": _areas_of_events(q),
			"great": _all_asked(q).any(func(cb): return Side._type(cb) == EVENT_OF_WORLD),
			"place": "%d:%d" % [_ref(start.get("snoMarkerSet")), int(start.get("nID", -1))] if start is Dictionary else ""}
	for e in st.toc_entries(WorldStates.QUESTS):
		if String(e.name).begins_with(GIVING):
			out.metas.append(int(e.id))
			var q = JSON.parse_string(st.record_json(int(e.id)))
			for p in (q.get("arQuestPhases", []) if q is Dictionary else []):
				for cs in p.get("arCallbackSets", []):
					for cb in cs.get("arCallbacks", []):
						var a := Offers._ask(cb)
						if int(a.type) == TALK_BEGINS and int(a.talk) > 0 and not out.asks.any(func(o): return o.marker == a.marker and o.actor == a.actor and o.talk == a.talk):
							out.asks.append(a)
	for e in st.toc_entries(73):
		if String(e.name).begins_with(CACHE) and CACHES.has(String(e.name).trim_prefix(CACHE)):
			out.caches[String(e.name).trim_prefix(CACHE)] = int(e.id)
	return out if not out.tasks.is_empty() else {}      # (none: the read failed, game.gd kept_as does not keep that)


static func _all_asked(q: Dictionary) -> Array:
	var out := []
	for p in q.get("arQuestPhases", []):
		for cs in p.get("arCallbackSets", []):
			out.append_array(cs.get("arCallbacks", []))
	return out


# The level areas a whisper waits for a local event in.
static func _areas_of_events(q: Dictionary) -> Array:
	var out := []
	for cb in _all_asked(q):
		if Side._type(cb) == EVENT_DONE:
			for pf in Side._filters(cb.get("tScriptMessageMap", {})):
				if _ref(pf.get("snoLevelArea")) > 0 and not (_ref(pf.snoLevelArea) in out):
					out.append(_ref(pf.snoLevelArea))
	return out


## {set, quest}: the quest a whisper waits for (41) whose own marker stands in a marker set the whisper names, or, where it names none
## (eleven of the harvest), in a prefab; {} if there is none.
static func altar_of(st, q: Dictionary) -> Dictionary:
	var quests := []
	var sets := []
	for cb in _all_asked(q):
		for pf in Side._filters(cb.get("tScriptMessageMap", {})):
			if Side._type(cb) == QUEST_DONE and _ref(pf.get("snoQuest")) > 0:
				quests.append(_ref(pf.snoQuest))
			elif pf.get("tMarkerHandle") is Dictionary and _ref(pf.tMarkerHandle.get("snoMarkerSet")) > 0:
				sets.append(_ref(pf.tMarkerHandle.snoMarkerSet))
	if sets.is_empty():
		for id in quests:
			sets.append_array(Array(st.prefabs_naming(id)))
	for ms in sets if not quests.is_empty() else []:
		var r = JSON.parse_string(st.record_json(ms))
		for m in (r.get("tMarkerSet", []) if r is Dictionary else []):
			if m.get("snoname") is Dictionary and int(m.snoname.get("group", -1)) == WorldStates.QUESTS and _ref(m.snoname) in quests:
				return {"set": ms, "quest": _ref(m.snoname)}
	return {}


## Whether a whisper waits for a message about a marker of set `ms`.
static func message_of(q: Dictionary, ms: int) -> bool:
	return _all_asked(q).any(func(cb): return Side._type(cb) == MESSAGE and Side._filters(cb.get("tScriptMessageMap", {})).any(func(pf):
		return pf.get("tMarkerHandle") is Dictionary and _ref(pf.tMarkerHandle.get("snoMarkerSet")) == ms))


# The words of a name that tell the region and the foe: what stands after "..._Tier1_", less the words of the writers' own.
static func _telling(name: String) -> Array:
	var words := Array(name.split("_"))
	for i in words.size():
		if String(words[i]).begins_with("Tier"):
			words = words.slice(i + 1)
			break
	return words.filter(func(w): return not (String(w).to_lower() in ["refactor", "plusup", "renown", "breadcrumb"]) and not String(w).is_valid_int()).map(func(w): return String(w).to_lower())


## Of `sets` ([set, name]) the one whose name says the same as `name`; then the same foe of another place, one of the same region, `other`.
static func named_alike(name: String, sets: Array, other: int) -> int:
	var of := _telling(name)
	if of.is_empty():
		return other
	var foe := "".join(of.slice(1))
	var best := [0, other]
	for s in sets:
		var its := _telling(s[1])
		if its.is_empty():
			continue
		var what := "".join(its.slice(1))
		var fits := 0
		if what != "" and (foe == what or foe.ends_with(what)):
			fits = 4 + int(foe == what)
		if its[0] == of[0]:
			fits += 2
		if fits > int(best[0]) or fits == int(best[0]) and fits > 0 and absi(hash([name, s[0]])) < absi(hash([name, best[1]])):
			best = [fits, int(s[0])]
	return int(best[1])


## Whether all that leads from a whisper's first phase to its end is something that happens here and can be told.
static func can_be_done(q: Dictionary, altar := {}, small := []) -> bool:
	var phases := {}
	for p in q.get("arQuestPhases", []):
		phases[int(p.dwUID)] = p
	var line := [Chains.start_phase(q)]
	var i := 0
	while i < line.size():
		var p: Dictionary = phases.get(line[i], {})
		i += 1
		if int(p.get("dwFlags", 0)) & Chains.ENDS:
			return true
		for cs in p.get("arCallbackSets", []):
			var cbs: Array = cs.get("arCallbacks", [])
			if (cs.get("ptLink", []) as Array).is_empty() or not cbs.all(func(cb): return _happens(cb, q, p, altar, small)):
				continue
			for l in cs.ptLink:
				if not (int(l.dwDestinationPhaseUID) in line):
					line.append(int(l.dwDestinationPhaseUID))
	return false


static func _happens(cb: Dictionary, q: Dictionary, p: Dictionary, altar := {}, small := []) -> bool:
	var type := Side._type(cb)
	if type == QUEST_DONE:
		return not altar.is_empty() and Side._filters(cb.get("tScriptMessageMap", {})).any(func(pf): return _ref(pf.get("snoQuest")) == int(altar.quest))
	if type == ITEM_GOT and altar.is_empty():
		return false
	if type == MONEY_GOT:
		return Side._filters(cb.get("tScriptMessageMap", {})).all(func(pf): return Side._kind(pf) in ["Self", "Player", "Currency"])
	if type == EVENT_OF_WORLD:
		return q.get("tMarkerHandleStartLocation") is Dictionary and _seasons(q).is_empty()
	if type == MESSAGE:
		return bool(altar.get("hunt", false)) or not _falls_beside(cb, p).is_empty() or small.any(func(s): return tells_of(cb, p, s))
	if type == SUM:      # (QD4a: it counts the phase's callbacks with the flag 4)
		return p.get("arCallbackSets", []).any(func(cs): return cs.get("arCallbacks", []).any(func(o):
			return int(o.get("dwFlags", 0)) & 4 and Side._type(o) != SUM and _happens(o, q, p, altar, small)))
	if type == PLACE_DONE and _ref(q.get("snoBountyDungeonSubzone")) <= 0:
		return false
	return type in [0, 89, 32, 74, 50, PLACE_DONE, EVENT_DONE, ITEM_GOT] and Side._filters(cb.get("tScriptMessageMap", {})).all(func(pf): return Side._kind(pf) in Side.JUDGED or Side._kind(pf) == "Subzone")


static func _seasons(q: Dictionary) -> Array:
	var t = q.get("tRequirementsToBeActive")
	return t.arSeasons if t is Dictionary and t.get("arSeasons") is Array else []


# The falls (89) a phase counts beside a message it waits for many times, by sets that lead nowhere.
static func _falls_beside(cb: Dictionary, p: Dictionary) -> Array:
	var out := []
	if int(cb.get("nNeeded", 1)) < MANY:
		return out
	for cs in p.get("arCallbackSets", []):
		if (cs.get("ptLink", []) as Array).is_empty():
			for o in cs.get("arCallbacks", []):
				if Side._type(o) == 89 and int(o.get("nNeeded", 1)) >= MANY and Side._filters(o.get("tScriptMessageMap", {})).any(func(pf): return pf.has("snoMonsterFamily")):
					out.append(o)
	return out


# ---- the Helltide's small events ----

const SMALL := "SMP_Helltide_"

## Those of no season (theirs begin with "S11_", "SMP_S16_"): the prefabs "SMP_Helltide_*" in which a quest stands that can be gone through
## here, [{set, quest, kind, holds: [actor, ...]}]. Left out (docs/11_quests.md QD12): the herbs and ores with an ambush (their quest's end waits
## for the message DUMMY_CALLBACK_NEVER_SEND) and the spire and the altar, whose quest is one step: a structure is to be struck down.
static func small_events(st) -> Array:
	var out := []
	for e in st.toc_entries(MARKER_SETS):
		if not String(e.name).begins_with(SMALL):
			continue
		var r = JSON.parse_string(st.record_json(int(e.id)))
		var quest := -1
		var holds := []
		for m in (r.get("tMarkerSet", []) if r is Dictionary else []):
			if m.get("snoname") is Dictionary:
				if int(m.snoname.get("group", -1)) == WorldStates.QUESTS:
					quest = _ref(m.snoname)
				elif int(m.snoname.get("group", -1)) == 1:
					holds.append(_ref(m.snoname))
		var q = JSON.parse_string(st.record_json(quest)) if quest > 0 else null
		if not (q is Dictionary) or not _seasons(q).is_empty():
			continue
		var can := false
		for p in q.get("arQuestPhases", []):
			if int(p.get("dwFlags", 0)) & Chains.ENDS:
				can = int(p.dwUID) != Chains.start_phase(q) and not p.get("arCallbackSets", []).any(func(cs): return cs.get("arCallbacks", []).any(func(cb): return Side._type(cb) == MESSAGE))
		if can:
			out.append({"set": int(e.id), "quest": quest, "kind": String(e.name).trim_prefix(SMALL).get_slice("_", 0), "holds": holds})
	return out


## HYPOTHESIS: whether the message `cb` of a whisper's phase `p` is the one sent when small event `s` is done; who sends it is in no record. The
## event holds a thing the phase names beside the message (the markers of the Iron Wolves and the doomsayers, the structures), or the message ends
## with the first word of its name ("Helltide_DisruptCultistRitual").
static func tells_of(cb: Dictionary, p: Dictionary, s: Dictionary) -> bool:
	if Side._type(cb) != MESSAGE:
		return false
	var said := ""
	for pf in Side._filters(cb.get("tScriptMessageMap", {})):
		said += String(pf.get("szString", ""))
	if not said.containsn("helltide"):
		return false
	return said.ends_with(String(s.kind)) or p.get("arCallbackSets", []).any(func(cs): return cs.get("arCallbacks", []).any(func(o):
		return Side._filters(o.get("tScriptMessageMap", {})).any(func(pf): return _ref(pf.get("snoActor")) in s.holds)))


# The small events a whisper counts.
static func _small_of(q: Dictionary, small: Array) -> Array:
	return small.filter(func(s): return q.get("arQuestPhases", []).any(func(p): return p.get("arCallbackSets", []).any(func(cs): return cs.get("arCallbacks", []).any(func(cb): return tells_of(cb, p, s))))).map(func(s): return int(s.set))


## The small events the whispers under way in `land` wait for.
func small_wanted(land: int) -> Array:
	var out := []
	for id in sides:
		if int(task(id).get("land", -1)) == land and is_instance_valid(sides[id]) and sides[id].current >= 0:
			out.append_array(task(id).get("small", []))
	return out


## The small event of set `ms` was gone through in `land` (world_events.gd).
func small_done(ms: int, land: int) -> void:
	for id in sides.keys():
		var s = sides.get(id)
		if s == null or not is_instance_valid(s) or s.current < 0 or int(task(id).get("land", -1)) != land or not (ms in task(id).get("small", [])):
			continue
		for cb in s._callbacks():
			if s._type(cb) == MESSAGE:
				for pf in Side._filters(cb.tScriptMessageMap):
					if pf.has("szString"):
						s._post(MESSAGE, {"string": String(pf.szString)})
				break


# ---- which go on ----

func _book() -> Dictionary:
	return own


func task(id: int) -> Dictionary:
	var t = info.get("tasks", {}).get(id)
	return t if t is Dictionary else {}


## The whispers that are on and can be done here.
func on() -> Array:
	return WorldStates.tasks_on().filter(func(q): return bool(task(int(q)).get("can", false)) and _has_its_event(task(int(q))))


func _events():
	var e = kept_by.get("events") if kept_by != null else null
	return e if e != null and is_instance_valid(e) and not (e.info as Dictionary).is_empty() and Rules.flag("events.play", true) else null


# One that waits for a local event, or for the harvest's altar, is on only where such can come.
func _has_its_event(t: Dictionary) -> bool:
	var areas: Array = t.get("events", [])
	if t.get("great", false):
		var w = kept_by.get("great") if kept_by != null else null
		return w != null and is_instance_valid(w) and w.has_place(String(t.place))
	if areas.is_empty() and (t.get("altar", {}) as Dictionary).is_empty():
		return true
	var e = _events()
	return e != null and (areas.is_empty() or areas.any(func(a): return e.info.areas.has(int(a))))


## Where those on now need a local event: marker -> {key, at, world, areas}. (25 of the 177 begin at a marker that is no event's place.)
func places_wanted() -> Dictionary:
	var out := {}
	for q in on():
		var t := task(q)
		if not (t.get("events", []) as Array).is_empty():
			out[String(t.place)] = {"key": String(t.place), "at": Transform3D(Basis(), Vector3(t.at[0], t.at[1], t.at[2])), "world": int(t["in"]), "hub": false, "areas": t.events}
	return out


# The altars of the whispers under way stand at their places; each is used once its whisper waits for the quest that stands with it.
func _ask_for_altars() -> void:
	var e = _events()
	if e == null:
		return
	for id in e.called.keys():
		if not sides.has(id) and id is int:
			e.called.erase(id)
	for id in sides:
		var t := task(id)
		var altar: Dictionary = t.get("altar", {})
		if altar.is_empty() or e.called.has(id) or not is_instance_valid(sides[id]):
			continue
		var w: WeakRef = weakref(sides[id])
		var waits_now := func():
			var s = w.get_ref()
			return s != null and s.current >= 0 and s._callbacks().any(func(cb): return s._type(cb) == (MESSAGE if altar.get("hunt", false) else QUEST_DONE) and not s._had(cb))
		if int(e.active.get("quest", -1)) == int(altar.quest) and bool(e.active.get("over", false)) and not waits_now.call():
			continue
		e.called[id] = {"set": int(altar.set), "quest": int(altar.quest), "world": int(t["in"]), "at": Transform3D(Basis(), Vector3(t.at[0], t.at[1], t.at[2])),
			"may": waits_now, "done": func(q):
				if w.get_ref() != null and w.get_ref().current >= 0:
					w.get_ref()._post(QUEST_DONE, {"quest": int(q)})
				if altar.get("hunt", false) and w.get_ref() != null:
					_had_all(w.get_ref(), MESSAGE)}


# What whisper `s` waits for of kind `type` has happened, as often as it asks (or `n` times).
func _had_all(s, type: int, n := -1, of := Callable()) -> void:
	if s == null or not is_instance_valid(s) or s.current < 0:
		return
	var any := false
	for cb in s._callbacks():
		if s._type(cb) == type and not s._had(cb) and (not of.is_valid() or of.call(cb)):
			counts_on(s, cb, int(cb.get("nNeeded", 1)) if n < 0 else n)
			any = true
	if any:
		s._keep()
		s._post(-1, {})


static func counts_on(s, cb: Dictionary, n: int) -> void:
	s.counts[int(cb.dwUID)] = mini(int(cb.get("nNeeded", 1)), int(s.counts.get(int(cb.dwUID), 0)) + n)


## A world boss or a legion at the marker `place` is done (world_events.gd): the whisper that starts there has what it waits for.
func great_done(place: String) -> void:
	for id in sides.keys():
		if sides.has(id) and String(task(id).get("place", "")) == place:
			_had_all(sides[id], EVENT_OF_WORLD)


## So much of a currency was got (event 20).
func money(currency: int, amount: int) -> void:
	for id in sides.keys():
		if sides.has(id) and amount > 0:
			_had_all(sides[id], MONEY_GOT, amount, func(cb): return Side._filters(cb.tScriptMessageMap).any(func(pf): return Side._kind(pf) == "Currency" and int(pf.get("eType", -1)) == currency))


# A message sent at each fall of those the phase counts beside it.
func _messages_of_falls(params: Dictionary) -> void:
	for id in sides.keys():
		var s = sides.get(id)
		if s != null and is_instance_valid(s) and s.current >= 0:
			_had_all(s, MESSAGE, 1, func(cb): return _falls_beside(cb, s.phases[s.current]).any(func(o): return s._matches(o.tScriptMessageMap, params)))


# OURS: how many motes a foe slain in the land gives.
func _motes() -> void:
	for s in sides.values():
		for cb in (s._callbacks() if is_instance_valid(s) and s.current >= 0 else []):
			if s._type(cb) == ITEM_GOT and not s._had(cb):
				for pf in s._filters(cb.tScriptMessageMap):
					if _ref(pf.get("snoItem")) > 0:
						var uid: int = s.current
						for i in Rules.whole("whispers.motes_each", 5):
							if s.current == uid:
								s._post(ITEM_GOT, {"item": _ref(pf.snoItem)})
						break
				break


func wants() -> Array:
	if info.is_empty() or not Rules.flag("whispers.play", true):
		return []
	return on().filter(func(q):
		var t := task(q)
		return int(t.world) == int(main.world) if int(t.world) > 0 else int(t.land) > 0 and int(t.land) == int(play._land))


func look() -> void:
	if not _ready_to_go() or info.is_empty() or WorldStates.groups.is_empty():
		return
	var all := on()
	for i in range(own.active.size() - 1, -1, -1):      # others were dealt: it is over, done or not
		if not (int(own.active[i].quest) in all):
			print("whispers: %d is over, others are on" % int(own.active[i].quest))
			own.active.remove_at(i)
	for q in _told.keys():
		if not (q in all):
			_told.erase(q)
	var fresh := wants().filter(func(q): return not _told.has(q))
	super()
	if not fresh.is_empty():
		for q in fresh:
			_told[q] = true
		var names := fresh.map(func(q): return _name_of(q)).filter(func(n): return n != "")
		print("whispers: in this land: %s" % [fresh])
		_say(_word("Bounties"), "\n".join(names))
	_tree_spots()
	_ask_for_altars()


var _names := {}
func _name_of(id: int) -> String:
	if not _names.has(id):
		if Game.storage == null or not Game.storage.has_method("text"):
			return ""
		_names[id] = GameText.plain(String(Game.storage.text(id, "Name")))
	return _names[id]


func _word(label: String, s1 := "") -> String:
	return GameText.plain(String(Game.storage.text(WORDS, label)).replace("{s1}", s1)) if Game.storage != null and Game.storage.has_method("text") else label


func _say(head: String, text: String) -> void:
	if play.get("progress") != null and is_instance_valid(play.progress) and play.progress.get("notice") != null:
		play.progress.notice.say(head, text)


## For the map (ui_world_map.gd): [{quest, at, icon, name, about}] of those on in the world `world`.
func marks(world: int) -> Array:
	var out := []
	for q in on():
		var t := task(q)
		if int(t["in"]) == world:
			out.append({"quest": q, "at": Vector3(t.at[0], t.at[1], t.at[2]), "icon": int(t.icon), "name": _name_of(q) if _names.has(q) or not Game.busy else "", "about": sides[q].header() if sides.has(q) else ""})
	return out


# ---- a cellar or dungeon done ----

func _on_posted(type: int, params: Dictionary) -> void:
	super(type, params)
	if type == TALK_BEGINS and ready_to_give() and (info.asks as Array).any(func(a): return int(a.talk) == int(params.get("conversation", -1))):
		_offering = true
	if type != 89 or info.is_empty():
		return
	_motes()
	_messages_of_falls(params)
	for id in sides:
		var t := task(id)
		if int(t.get("world", -1)) > 0 and int(t.world) == int(main.world):
			_slain_in = int(main.world)
			_quiet = 0.0
			if not t.cellar and int(params.get("rarity", 0)) == RANK_BOSS:
				_place_done.call_deferred(String(t.inside), "its boss has fallen")


func _foes_left() -> int:
	var amb = main.hero.get("ambient") if main.hero != null else null
	if amb == null or not is_instance_valid(amb) or main.hero.get("combat") == null:
		return 1      # (not known: it is not over)
	return amb.actors.filter(func(a): return not a.get("dead", false) and is_instance_valid(a.get("node")) and not a.get("with_hero", false) and a.get("player") == null \
			and not (main.hero.combat.monster(int(a.get("actor", -1))) as Dictionary).is_empty() and float(amb.life_of(a)) > 0.0 and not main._beyond_harm(a)).size()


func _cellar(dt: float) -> void:
	if _slain_in <= 0:
		return
	if _slain_in != int(main.world):
		_slain_in = -1
		return
	_quiet = _quiet + dt if _foes_left() == 0 else 0.0
	if _quiet < Rules.num("whispers.cellar_quiet", 3.0):
		return
	_slain_in = -1
	for id in sides.keys():
		var t := task(id)
		if t.get("cellar", false) and int(t.world) == int(main.world):
			_place_done(String(t.inside), "nobody is left")


func _place_done(name: String, why: String) -> void:
	print("whispers: %s is done: %s (OURS)" % [name, why])
	if _ready_to_go():
		main._post(PLACE_DONE, {"zones": [name]})      # (and by it those beside, the whisper among them)


var _looked := 0.0
func _process(dt: float) -> void:
	super(dt)
	_looked += dt
	if _looked < 0.5 or not _ready_to_go():
		return
	_cellar(_looked)
	_looked = 0.0
	if _offering and not main.talking:
		_offering = false
		_offer()


# ---- done, and the tree ----

func _done(s) -> void:
	var id: int = s.quest_id
	_drop(id)
	for i in range(own.active.size() - 1, -1, -1):
		if int(own.active[i].quest) == id:
			own.active.remove_at(i)
	if play.get("states") != null:
		play.states.finish(id)
	var points := maxi(1, int(task(id).get("points", 1)))
	var was := favors
	favors = mini(favors + points, maxi(int(info.get("most", 0)), needed()))
	var n := _hero_numbers()
	var rw := {"experience": int(ceil(float(n[1]) * Rules.num("whispers.reward_xp_share", 0.02) * points)),
		"gold": int(round(Rules.num("whispers.reward_gold_per_level", 10.0) * n[0] * points)), "items": []}
	print("whispers: %d is silenced: %d favors (%d of %d), %d experience and %d gold (OURS)" % [id, points, favors, needed(), rw.experience, rw.gold])
	main._give(rw, n[0])
	_say(_word("Bounty_Complete"), "%s\n%s %d/%d" % [_name_of(id), _word("TurnIn_MetaBar"), favors, needed()])
	finished.emit(id)
	if favors != was:
		favored.emit(favors)
	if kept_by.beside != null:
		kept_by.beside._tell.call_deferred(id)
	moved.emit(id, -1)


func needed() -> int:
	return maxi(1, Rules.whole("whispers.needed", 10))


func ready_to_give() -> bool:
	return not info.is_empty() and favors >= needed() and Rules.flag("whispers.play", true)


## Beside the whispers' own talks: the favors offered at the tree and to its crows.
func talks_with(r, a: Dictionary) -> Array:
	var out := super(r, a)
	if ready_to_give():
		for k in info.asks:
			if kept_by._is_it(r, a, k) and not out.any(func(o): return int(o.conv) == int(k.talk)):
				out.append({"conv": int(k.talk), "marker": String(k.marker), "quest": true})
	return out


func sets_for(lands: Array) -> Array:
	var out := super(lands)
	for k in (info.asks if ready_to_give() else []):
		var of := int(String(k.marker).get_slice(":", 0))
		if of > 0 and not (of in out) and lands.any(func(z): return String(k.set).begins_with(String(z) + " (")):
			out.append(of)
	return out


func _tree_spots() -> void:
	if not ready_to_give() or main.hero == null or not is_instance_valid(main.hero) or not ("talk_spots" in main.hero):
		return
	for k in info.asks:
		if main.markers.has(k.marker) and not (main.markers[k.marker].position in main.hero.talk_spots):
			main.hero.talk_spots.append(main.markers[k.marker].position)


## The caches the tree lets him choose among: [[name in CACHES, item], ...], the same until he has chosen.
func caches_offered() -> Array:
	var names: Array = (info.get("caches", {}) as Dictionary).keys()
	names.sort()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([given, "the tree"])
	var out := []
	while not names.is_empty() and out.size() < maxi(1, Rules.whole("whispers.caches_offered", 3)):
		var n: String = names.pop_at(rng.randi_range(0, names.size() - 1))
		out.append([n, int(info.caches[n])])
	return out


func _offer() -> void:
	var offer := caches_offered()
	if not ready_to_give() or offer.is_empty():
		return
	var talk = play.get("talk")
	if talk == null or not is_instance_valid(talk):
		take_cache(offer[0])
		return
	talk.choose(_word("TurnIn_Title"), offer.map(func(o): return {"text": _name_of(o[1]), "quest": true}), func(i: int): take_cache(offer[i]))


## The favors are given and the cache is his.
func take_cache(cache: Array) -> void:
	if not ready_to_give():
		return
	favors = 0
	given += 1
	favored.emit(favors)
	var n := _hero_numbers()
	main._give({"experience": 0, "gold": int(round(Rules.num("whispers.cache_gold_per_level", 100.0) * n[0])), "items": []}, n[0])
	print("whispers: the favors are given for the %d. time, the cache %s (%d)" % [given, cache[0], int(cache[1])])
	# the quest that leads to the tree hears of it: the message, and the tree's quest as done
	main._post(36, {"string": GIVEN_WORD})
	for m in info.metas:
		if kept_by.beside != null:
			kept_by.beside._tell(int(m))
	moved.emit(int(cache[1]), -1)
	_fill(cache, n[0], hash([given, cache[1]]))


# What is in it (OURS), drawn on the worker as what the slain leave is.
func _fill(cache: Array, level: int, seed: int) -> void:
	var items = main.items
	var bag = main.inventory
	if items == null or bag == null or not items.has_method("drop"):
		rewarded.emit(int(cache[1]), [])
		return
	var want: Dictionary = (CACHES.get(cache[0], {}) as Dictionary).duplicate()
	want["rarity"] = Rules.whole("whispers.cache_rank", 1)
	var many := maxi(1, Rules.whole("whispers.cache_items", 4))
	var of := int(bag.class_sno)
	Game.run_soon(self, func():
			var got := []
			for i in many:
				var thing: Dictionary = items.drop(level, want, of, hash([seed, i]) & 0x7fffffff)
				if not thing.is_empty():
					got.append(thing)
			var rng := RandomNumberGenerator.new()
			rng.seed = seed
			var gem: Dictionary = Gems.draw(items, level, rng)
			if not gem.is_empty():
				got.append(gem)
			return got,
		func(got: Array):
			for thing in got:
				if int(bag.add(thing)) == 0:
					continue
				var loot = play.get("loot")
				var ground = loot.get("ground") if loot != null else null
				if ground == null or not is_instance_valid(ground) or not ground.put(thing, -1, main.hero.position):
					print("whispers: no room for %s" % String(thing.get("name", "?")))
			print("whispers: in the cache: %s" % [got.map(func(t): return String(t.get("name", "?")))])
			_say(_name_of(int(cache[1])), "\n".join(got.map(func(t): return String(t.get("name", "")))))
			rewarded.emit(int(cache[1]), got))


# ---- the save ----

func to_save() -> Dictionary:
	return {"favors": favors, "given": given, "book": own.duplicate(true)}


func from_save(d: Dictionary) -> void:
	favors = maxi(0, int(d.get("favors", 0)))
	given = maxi(0, int(d.get("given", 0)))
	own = Ledger.upgrade(d.book if d.get("book") is Dictionary else {})
