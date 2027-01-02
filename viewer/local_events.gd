extends "res://viewer/quests_beside.gd"
# The local events of the open world (a child of side_play.gd; docs/11_quests.md QD11): where one may be, which, its steps, its end.
#
# From the records:
#   marker sets "<subzone> (Events...)"            the places: markers MarkerSpawnLocData whose gbidSpawnLocType is the hash of a name of
#                                                  the table SpawnLocTypes, "Event_Local_*" or "Event_Hub_*";
#   the spawn tables of a level area (area_sets)   which sets may come there: those that hold a marker of a quest of eEventQuestType 1;
#   that set                                       the event itself, round its quest's marker: people, things, spawners, the chest's place;
#   QuestDefinition                                its steps; flParticipationRadius: how near the hero is for it to begin;
#   the phase of eType 4                           the mastery: counted beside the steps from the first to the end. Of its callbacks those of
#                                                  dwFlags 64 spoil it, the others are to be had (HYPOTHESIS, by their texts: "before the time
#                                                  runs out" has the time with 64, "keep all alive" the fall with 64 and the time without);
#   LE_Chest_Reward_Normal, LE_Chest_Reward_Heroic the chest, at the set's marker "..._RewardChest"; what is in it: devices.gd, as in any.
# HYPOTHESES: sets "EH_*" are for the hubs, the others for the local places; a spawner of eSpawnTriggerType 3 waits for the server's
#   script, and is asked only where a group has no other; a chargeable (gizmo 96) that a phase asks to be full is one of that kind of
#   which the event has as many as it asks for.
# OURS (the game's server does it), all in rules events.*: whether and how often an event is at a place; one at a time; how long a
#   countdown lasts (no less than the last spawner of the step takes to begin); how a chargeable fills; when the next wave comes; the
#   experience and the gold. What no one here can see happen (the server's messages, 36, an item dropped and taken, 19, somebody else
#   reaching a place) is taken as done once all who came have fallen, one a wave, or by each fall where it asks for many; of several
#   ways the first listed that leads nearer to the end. A group no spawner puts out (the lord of a hub, 0xb9216862) has one of those of
#   the event's own spawners, with the rank the step names.
# The world bosses, the legions and the hunted ones are gone through by the same machine (world_events.gd and whispers.gd ask for them by `called`):
#   a prefab within the set may hold the quest, with its markers changed for that place (arPrefabCustomizations: whom its spawners put out);
#   the callback a countdown's bar shows (dwForegroundProgressBarSourceCallbackUID), a message sent many times over (FakeProgress, 910 and
#   1,015): a stage. OURS: each foe felled fills it by an equal part (events.stage_foes), and once it is full the stage's message comes;
#   a countdown gone on from with so much time left (66, flTime 60) leaves the next one just that time;
#   an end of dwFlags 128 is a failure (all 18 there are have 4 and 128; "Boss_Escaped" leads to seven of them). OURS: one who is to escape
#   does so after events.escape_seconds.
#   HYPOTHESIS: in a step that names nobody, those of a group that only the other quests of the set name (the captain of a legion) come.
# An event is not in the save, only which places had theirs: left or saved in its midst, it begins anew.

const Ranks = preload("res://viewer/ranks.gd")
const Gates = preload("res://viewer/world_gates.gd")
const Fight = preload("res://viewer/combat.gd")
const Devices = preload("res://viewer/devices.gd")
const Felled = preload("res://viewer/felled.gd")
const Pool = preload("res://viewer/pool.gd")
const SaveGame = preload("res://viewer/save_game.gd")
const GameText = preload("res://viewer/game_text.gd")
const KEPT := "1"                 # of the list on the disk
const LOCAL_EVENT := 1            # QuestDefinition.eEventQuestType
const LOCAL_DONE := 85            # the event a whisper waits for
const LEVEL_AREAS := 22
const MARKER_SETS := 24
const QUEST_GROUP := 31
const SUBZONES := 80
const ENCOUNTERS := 15            # its snoSymbol is who stands at the marker (combat.gd _spawner_kind)
const LOCAL_PLACE := "Event_Local"
const HUB_PLACE := "Event_Hub"
const HUB_SET := "EH_"
const CHEST := "LE_Chest_Reward_Normal"
const CHEST_MASTERED := "LE_Chest_Reward_Heroic"
const CHARGEABLE := 96            # eActorGizmoType of a ChargeableGizmoData
const USED_KINDS := [57, 11, 1, 0]      # switches, shrines, chests and corpses, other things: what an event's first use may be of
const UNSEEN := ["MrHardpoint", "npcF_base_invisible", "npcM_base_invisible"]      # the looks of things that only mark a place
const FAILS := 128                # QuestPhase.dwFlags of an end that is none
const BY_SCRIPT := 3              # eSpawnTriggerType

signal ended_one(quest: int, mastered: bool)

var called := {}                  # events another quest asks for at a place of its own (whispers.gd, world_events.gd): who asks -> {set, quest, world, at, may: Callable, done: Callable(quest)};
                                  # and, where it is no altar: come, leave (m), seconds (how long its countdowns are), lost: Callable(quest), chest (whether one comes), reward (times a local event's)

var info := {}                    # {places, areas: {area: [set]}, sets: {set: {quest, hub}}, chests}; read()
var active := {}                  # the event that stands; {}: none
var had := {}                     # place -> when it may have one again (felled.gd's clock)
var own := Ledger.blank()
var _task = null
var _laying := false
var _look_in := 0.0


func _ready() -> void:
	SaveGame.attach("local_events", self)
	if not Rules.flag("events.play", true):
		return
	var st = Game.storage.beside() if Game.storage != null and Game.storage.has_method("beside") else null
	if st == null:
		return
	var got := [{}]
	_task = Pool.add(func(): got[0] = Game.kept_as("local_events", KEPT, func(): return read(st)), "the local events")
	while not Pool.ended(_task):
		await get_tree().process_frame
	Pool.take(_task)
	info = got[0]
	if info.is_empty():
		print("local events: none read")
		return
	print("local events: %d places, %d sets, %d level areas" % [info.places.size(), info.sets.size(), info.areas.size()])


static func _ref(v) -> int:
	return int(v.sno) if v is Dictionary and v.get("sno") != null else -1


static func _hash_of(name: String) -> String:
	var h := 0
	for c in name.to_lower().to_utf8_buffer():
		h = (h * 33 + c) & 0xffffffff
	return "0x%08x" % h


static func _first(v) -> Dictionary:
	return v[0] if v is Array and not (v as Array).is_empty() and v[0] is Dictionary else {}


static func _place(m: Dictionary) -> Transform3D:
	var t: Dictionary = m.get("transform", {})
	var q: Dictionary = t.get("q", {})
	var p: Array = t.get("wp", [0, 0, 0])
	return Transform3D(Basis(Quaternion(float(q.get("x", 0)), float(q.get("y", 0)), float(q.get("z", 0)), float(q.get("w", 1))).normalized()), Vector3(p[0], p[1], p[2]))


## Everything of them, from a reader of a thread's own.
static func read(st) -> Dictionary:
	var out := {"places": [], "areas": {}, "sets": {}, "chests": {}}
	var kinds := {}
	for e in st.toc_entries(20):
		if String(e.name) == "SpawnLocTypes":
			var r = JSON.parse_string(st.record_json(int(e.id)))
			for t in (r.get("ptData", []) if r is Dictionary else []):
				for d in t.get("tEntries", []):
					var n := String(d.get("tHeader", {}).get("szName", ""))
					if n.begins_with(LOCAL_PLACE) or n.begins_with(HUB_PLACE):
						kinds[_hash_of(n)] = n.begins_with(HUB_PLACE)
	var zones := {}
	for e in st.toc_entries(SUBZONES):
		zones[String(e.name)] = int(e.id)
	var names := {}
	for e in st.toc_entries(MARKER_SETS):
		var n := String(e.name)
		names[int(e.id)] = n
		if not n.contains(" (Events"):
			continue
		var zone := n.substr(0, n.find(" ("))
		var z = JSON.parse_string(st.record_json(int(zones[zone]))) if zones.has(zone) else null
		var r = JSON.parse_string(st.record_json(int(e.id)))
		for m in (r.get("tMarkerSet", []) if r is Dictionary and z is Dictionary else []):
			var b := _first(m.get("ptBase"))
			if String(b.get("__type", "")) == "MarkerSpawnLocData" and kinds.has(str(b.get("gbidSpawnLocType"))):
				out.places.append({"key": "%d:%d" % [int(e.id), int(m.nID)], "world": _ref(z.get("snoPrimaryWorld")), "at": _place(m),
					"hub": kinds[str(b.gbidSpawnLocType)]})
	var quests := {}      # quest -> whether it is a local event that can be gone through
	for a in st.toc_entries(LEVEL_AREAS):
		var mine := []
		for ms in st.area_sets(int(a.id)):
			ms = int(ms)
			if not out.sets.has(ms):
				out.sets[ms] = {}
				var text: String = st.record_json(ms) if names.has(ms) and not String(names[ms]).contains(" (") else ""
				var r = JSON.parse_string(text) if text.contains("\"group\":%d," % QUEST_GROUP) or text.contains("\"group\":%d}" % QUEST_GROUP) or text.contains("\"group\": %d" % QUEST_GROUP) else null
				for m in (r.get("tMarkerSet", []) if r is Dictionary else []):
					var id := _ref(m.get("snoname")) if m.get("snoname") is Dictionary and int(m.snoname.get("group", -1)) == QUEST_GROUP else -1
					if id <= 0:
						continue
					if not quests.has(id):
						var q = JSON.parse_string(st.record_json(id))
						quests[id] = q is Dictionary and int(q.get("eEventQuestType", -1)) == LOCAL_EVENT and can_end(q)
					if quests[id]:
						out.sets[ms] = {"quest": id, "hub": String(names[ms]).begins_with(HUB_SET)}
						break
			if not (out.sets[ms] as Dictionary).is_empty():
				mine.append(ms)
		if not mine.is_empty():
			out.areas[int(a.id)] = mine
	for ms in out.sets.keys():
		if (out.sets[ms] as Dictionary).is_empty():
			out.sets.erase(ms)
	for e in st.toc_entries(1):
		if String(e.name) in [CHEST, CHEST_MASTERED]:
			out.chests[String(e.name)] = int(e.id)
	return out if not out.places.is_empty() and not out.sets.is_empty() else {}


## Whether its links lead from a first phase to an end.
static func can_end(q: Dictionary) -> bool:
	var phases := {}
	for p in q.get("arQuestPhases", []):
		phases[int(p.dwUID)] = p
	return Side.distances(phases).has(Chains.start_phase(q))


# ---- whether, where and which ----

## The sets of area(s) `areas` that may stand at place `p`.
func sets_at(p: Dictionary, areas: Array) -> Array:
	var out := []
	for a in areas:
		for ms in (info.get("areas", {}) as Dictionary).get(int(a), []):
			if bool(info.sets[ms].hub) == bool(p.hub) and not (ms in out):
				out.append(ms)
	if out.is_empty():      # (OURS: of the other kind, where the area has no set of this one)
		for a in areas:
			out.append_array((info.get("areas", {}) as Dictionary).get(int(a), []))
	out.sort()
	return out


## OURS: whether place `p` has an event in this stretch of time; always where a whisper waits for one.
func is_on(p: Dictionary, wanted := _wanted_places()) -> bool:
	if wanted.has(p.key):
		return true
	if float(had.get(p.key, 0.0)) > Felled.now():
		return false
	return float(absi(hash([p.key, _turn()])) % 1000) < Rules.num("events.share", 0.6) * 1000.0


func _wanted_places() -> Dictionary:
	var w = kept_by.get("whispers") if kept_by != null else null
	return w.places_wanted() if w != null and is_instance_valid(w) and not (w.info as Dictionary).is_empty() else {}


func _turn() -> int:
	return int(Felled.now() / maxf(60.0, Rules.num("events.every", 1200.0)))


func look() -> void:
	if info.is_empty() or not _ready_to_go() or play.view == null or not is_instance_valid(play.view) or play.view.world == null or play.view.hero == null:
		return
	if not Rules.flag("events.play", true):
		_leave("the rule is off")
		return
	var at: Vector3 = play.view.hero.position
	if not active.is_empty():
		if not is_instance_valid(active.holder) or int(active.world) != int(main.world):
			_leave("its world is gone")
		elif at.distance_to(active.at.origin) > float(called.get(active.get("by"), {}).get("leave", Rules.num("helltide.small_over", 45.0) if active.get("small", false) else Rules.num("events.leave", 110.0))):
			_leave("the hero went away")
		elif active.get("over", false) or sides.is_empty():
			pass
		elif not active.has("by") and (sides.values()[0] as Event).lasted > Rules.num("events.most_seconds", 900.0):
			had[active.place] = Felled.now() + Rules.num("events.back_after", 1200.0)
			_say(active.quest, Rules.text("events.failed", "Wydarzenie nieukończone"))
			_leave("its time is over")
		if not active.has("by") or called.has(active.by) or active.get("stays", false) and active.get("over", false) and not active.is_empty():
			return
		_leave("nobody asks for it now")
	if _laying or main.talking or play.get("_igc_pending") == true or not (play.get("tiles") as Dictionary).is_empty():
		return
	var best := {}
	var best_d := Rules.num("events.come", 70.0)
	for k in called:
		if int(called[k].world) == int(main.world) and at.distance_to((called[k].at as Transform3D).origin) < float(called[k].get("come", best_d)):
			lay({"key": str(k), "at": called[k].at, "by": k}, int(called[k].set), [])
			return
	var wanted := _wanted_places()
	var all: Array = info.places
	if wanted.size() > 0:
		var known := {}
		for p in all:
			known[p.key] = true
		all = all + wanted.values().filter(func(p): return not known.has(p.key))
	for p in all:
		if int(p.world) == int(main.world) and (not had.has(p.key + "!") or float(had[p.key + "!"]) < Felled.now()):
			var d := at.distance_to((p.at as Transform3D).origin)
			if d < best_d and is_on(p, wanted):
				best = p
				best_d = d
	if best.is_empty():
		return
	var areas: Array = play._areas_of((best.at as Transform3D).origin)
	if wanted.has(best.key):      # (the whisper's own place is in the area it names, though no volume may say so)
		var named: Array = wanted[best.key].areas
		if not named.any(func(a): return int(a) in areas):
			areas = areas + named
	var may := sets_at(best, areas)
	if may.is_empty():
		had[best.key + "!"] = Felled.now() + 30.0      # (looked at again later: the land's areas may not be read yet)
		return
	lay(best, may[absi(hash([best.key, _turn(), "which"])) % may.size()], areas)


# ---- an event put down ----

## Set `ms` of an event stands at place `p` from now on.
func lay(p: Dictionary, ms: int, areas: Array) -> void:
	_laying = true
	var id := int(called[p.by].quest) if p.has("by") else int(info.sets[ms].quest)
	var at: Transform3D = p.at
	var v = play.view
	var st = Game.storage
	var chests: Array = info.get("chests", {}).values()
	Game.run_soon(self, func(): return of_set(st, v, ms, id, at, chests, areas),
		func(d):
			if v != play.view or not is_instance_valid(v) or v.world == null or not (d is Dictionary) or d.is_empty() or not _ready_to_go():
				_laying = false
				return
			var holder := Node3D.new()
			holder.name = "LocalEvent"
			v.world.add_child(holder)
			if v.get("devices") != null:
				v.devices.add({"facts": d.chests})      # (read here: the worker has little time for it later)
			active = {"place": p.key, "world": int(main.world), "set": ms, "quest": id, "at": at, "areas": areas, "holder": holder}.merged(d)
			if p.has("by"):
				active["by"] = p.by
				active["small"] = called.get(p.by, {}).get("small", false)
			print("local events: %d \"%s\" at %s (set %d, %d spawners, areas %s)" % [id, GameText.plain(String(d.texts.get("Name", ""))), at.origin.snapped(Vector3.ONE * 0.1), ms, (d.spawners as Array).size(), areas])
			_put(v, ms, at, holder))


# The set's things, then those who stand where an encounter is named; then its quest begins.
func _put(v, ms: int, at: Transform3D, holder: Node3D) -> void:
	while is_instance_valid(v) and is_instance_valid(holder) and not v.place_prefab(ms, at, func(_r): _put_people(v, holder), {}, holder):
		if Game.busy:
			Game.wanted = true
			await Game.first_turn
		else:
			await get_tree().process_frame
	if not is_instance_valid(v) or not is_instance_valid(holder):
		_laying = false


func _put_people(v, holder: Node3D) -> void:
	_laying = false
	if active.is_empty() or not is_same(active.holder, holder) or not is_instance_valid(v):
		return
	var items: Array = (active.people as Array).map(func(x): return (x as Dictionary).merged({"under": holder}))
	if not items.is_empty():
		v._place_soon(items, func(_e): pass)
	_start_quest()


func _start_quest() -> void:
	if not _ready_to_go():
		return
	var fight = play.view.hero.get("combat") if play.view.hero != null else null
	if fight != null and fight.has_signal("ally_struck") and not fight.ally_struck.is_connected(_struck):
		fight.ally_struck.connect(_struck)
	(main.markers as Dictionary).merge(active.markers, true)
	_own_marks = main.markers.size()
	own = Ledger.blank()
	begin(int(active.quest), active.record, active.texts)


func _struck(a: Dictionary, _by: Dictionary) -> void:
	for s in sides.values():
		if is_instance_valid(s):
			s.struck(a)


## Worker: what is to be known of set `ms` (quest `id`) standing at `at`.
static func of_set(st, view, ms: int, id: int, at: Transform3D, chests := [], areas := []) -> Dictionary:
	var record = JSON.parse_string(st.record_json(id))
	var whole := ms
	var stands := at
	var holds := holder_of(st, ms, id, at)
	if not (record is Dictionary) or holds.is_empty():
		return {}
	var rec: Dictionary = holds.rec
	ms = int(holds.set)
	at = holds.at
	var d := Gates.blank()
	Gates.collect(st, whole, stands, d, {}, {}, 1)
	var markers: Dictionary = d.markers
	var people := []
	var links := []
	var others := []
	var own := ""
	var chest = null
	for m in rec.get("tMarkerSet", []):
		if not (m.get("snoname") is Dictionary):
			continue
		var key := "%d:%d" % [ms, int(m.nID)]
		var xf := at * _place(m)
		var group := int(m.snoname.get("group", -1))
		var name := String(m.snoname.get("name", ""))
		if group == QUEST_GROUP and _ref(m.snoname) != id and not (_ref(m.snoname) in others):
			others.append(_ref(m.snoname))
		if group == QUEST_GROUP and _ref(m.snoname) == id:
			own = key
			for l in m.get("ptMarkerLinks", []):
				var k := "%d:%d" % [ms, int(l.get("nMarkerID", -1))]
				if not (k in links):
					links.append(k)
		elif group == ENCOUNTERS:
			var e = JSON.parse_string(st.record_json(_ref(m.snoname)))
			var who := _ref(e.get("snoSymbol")) if e is Dictionary else -1
			if who > 0:
				people.append({"key": key, "actor": who, "position": xf.origin, "rotation": xf.basis.get_rotation_quaternion(), "groups": []})
				if markers.has(key):
					markers[key].sno = who
		elif group == 1 and int(_first(m.get("ptBase")).get("eActorType", -1)) == 4 and name.contains("Reward") and name.contains("Chest"):
			chest = xf
	var spawners := []
	if view != null:
		view._spawners_of(Fight.new(st), whole, stands, [], spawners, {}, 0)
	for sp in spawners:      # (a group of this prefab alone, told by the set the quest's marker stands in: side_quests.gd scoped)
		sp.spawn_groups = (sp.spawn_groups as Array) + (sp.scoped_groups as Array).map(func(g): return "%s@%d" % [g, ms])
	var gizmos := {}      # marker -> [kind of gizmo, actor, how fast it fills, whether there is something to see]
	for k in markers:
		var actor := int(markers[k].sno)
		if int(String(k).get_slice(":", 0)) == ms and not people.any(func(x): return int(x.actor) == actor):
			var r = JSON.parse_string(st.record_json(actor)) if actor > 0 else null
			if r is Dictionary and String(r.get("__type", "")) == "ActorDefinition" and int(r.get("eType", -1)) == 2:
				gizmos[k] = [int(r.get("eActorGizmoType", -1)), actor, float(_first(r.get("ptGizmoData")).get("flDefaultProgressRate", 1.0)),
					r.get("snoAppearance") is Dictionary and not (String(r.snoAppearance.get("name", "")) in UNSEEN or String(r.snoAppearance.get("name", "")).begins_with("Symbol_"))]
	var facts := {}
	for c in chests:
		facts[int(c)] = Devices.facts_of(st, int(c))
	var land := ""
	for a in areas:
		if land == "":
			land = GameText.plain(String(st.text(int(a), "Name")))
	return {"chests": facts, "land": land, "record": record, "texts": st.texts(id), "markers": markers, "people": people, "links": links.filter(func(k): return markers.has(k)), "own": own, "beside": _groups_beside(st, others, record),
		"chest": chest if chest != null else at, "spawners": spawners, "gizmos": gizmos}


## The marker set in which quest `id` itself stands, of set `ms` at `at` and the prefabs in it: {set, at, rec (with the changes made for
## that place)}; {} if there is none.
static func holder_of(st, ms: int, id: int, at: Transform3D, custom := {}, depth := 0) -> Dictionary:
	var rec = JSON.parse_string(st.record_json(ms)) if ms > 0 and depth < 4 else null
	if not (rec is Dictionary):
		return {}
	rec = Gates.changed_record(st, ms, rec, custom)
	var inner := []
	for m in rec.get("tMarkerSet", []):
		if m.get("snoname") is Dictionary:
			if int(m.snoname.get("group", -1)) == QUEST_GROUP and _ref(m.snoname) == id:
				return {"set": ms, "at": at, "rec": rec}
			if int(m.snoname.get("group", -1)) == MARKER_SETS:
				inner.append(m)
	for m in inner:
		var found := holder_of(st, _ref(m.snoname), id, at * _place(m), Gates.customized(_first(m.get("ptBase")), custom), depth + 1)
		if not found.is_empty():
			return found
	return {}


# The groups that the other quests of its set name (a legion's managers of spawners) and its own does not.
static func _groups_beside(st, quests: Array, record: Dictionary) -> Array:
	var mine := str(record)
	var out := []
	for q in quests:
		var r = JSON.parse_string(st.record_json(q))
		for p in (r.get("arQuestPhases", []) if r is Dictionary else []):
			for cs in p.get("arCallbackSets", []):
				for cb in cs.get("arCallbacks", []):
					for g in Event._groups_of_cb(cb):
						if not (g in out) and not mine.contains(str(g)):
							out.append(g)
	return out


## Whether its things may be used now: of an event asked for by another quest, when that one says so.
func may_use() -> bool:
	return not active.has("by") or called.has(active.by) and bool((called[active.by].may as Callable).call())


# What can be used or talked to for the event now, in place of what could be before: a thing with no clip of its own too (ambient.gd).
var _spots_told := []
func _clickable(spots: Array, things: Array) -> void:
	var hero = main.hero if main != null and is_instance_valid(main) else null
	if hero == null or not is_instance_valid(hero):
		return
	if "talk_spots" in hero:
		hero.talk_spots = (hero.talk_spots as Array).filter(func(s): return s in spots or not (s in _spots_told))
	_spots_told = spots.duplicate()
	var amb = hero.get("ambient")
	if amb != null and is_instance_valid(amb) and amb.has_method("set_spot_things"):
		amb.set_spot_things(things, "event")


func _leave(why: String) -> void:
	if active.is_empty():
		return
	print("local events: %d is gone: %s" % [int(active.quest), why])
	for id in sides.keys():
		_drop(id)
	if _ready_to_go():
		for k in active.markers:
			main.markers.erase(k)
	var v = play.view
	var holder = active.holder
	_clickable([], [])
	active = {}
	if is_instance_valid(holder):
		if v != null and is_instance_valid(v) and v.ambient != null and is_instance_valid(v.ambient):
			v.ambient.drop_holder(holder)
			if v.get("bodies") != null and is_instance_valid(v.bodies):
				v.bodies.drop_holder(holder)
		(holder as Node).queue_free()


func _say(id: int, text: String) -> void:
	var head := GameText.plain(String(active.get("texts", {}).get("Name", "")))
	if head != "" and id > 0 and play.get("progress") != null and is_instance_valid(play.progress) and play.progress.get("notice") != null:
		play.progress.notice.say(head, text)


# ---- as the other quests beside ----

func attach(runner) -> void:
	super(runner)
	if not active.is_empty() and is_instance_valid(active.holder) and not active.get("over", false):
		_again = true      # (another quest is in play: the event that stands begins anew beside it)


var _again := false
var _hud_in := 0.0
func _process(dt: float) -> void:
	if _again and _ready_to_go():
		_again = false
		if not active.is_empty() and int(active.world) == int(main.world):
			_start_quest()
	super(dt)
	_hud_in -= dt
	if _hud_in <= 0.0:
		_hud_in = 0.25
		_tell_hud()


# OURS: while an event goes on, its name and what is to be done stand in the tracker in place of the quest in play's, with its bars.
var _shown = null
func _tell_hud() -> void:
	var hud = play.get("hud") if play != null else null
	if hud == null or not is_instance_valid(hud) or not _ready_to_go():
		return
	var s = sides.values()[0] if not sides.is_empty() and is_instance_valid(sides.values()[0]) else null
	if s != null and (not s.near or s.current < 0 or s.header() == "" or not Rules.flag("events.in_tracker", true)):
		s = null
	var now = [s.quest_id, s.header()] if s != null else null
	if now == _shown and (s == null or is_same(hud.goal_from, s)):
		return
	_shown = now
	hud.goal_from = s if s != null else main
	hud.set_quest(String(s.texts.get("Name", "")) if s != null else String(main.texts.get("Name", "")), now[1] if s != null else main.header())


func wants() -> Array:
	return sides.keys()


func _new_side():
	return Event.new()


func _book() -> Dictionary:
	return own


func _start(_id: int) -> void:
	pass


## The foes of the event who live; those no blow can harm are not counted.
func foes() -> Array:
	var v = play.view
	if active.is_empty() or v == null or not is_instance_valid(v) or v.ambient == null or not is_instance_valid(v.ambient) or not is_instance_valid(active.holder):
		return []
	var of: int = (active.holder as Node).get_instance_id()
	return v.ambient.actors.filter(func(a): return int(a.get("holder", 0)) == of and not a.get("dead", false) and is_instance_valid(a.get("node")) \
		and not (v.hero == null or v.hero.get("combat") == null or (v.hero.combat.monster(int(a.get("actor", -1))) as Dictionary).is_empty()) and float(v.ambient.life_of(a)) > 0.0 and not main._beyond_harm(a))


## The talks its step waits for with this one.
func talks_with(_r, a: Dictionary) -> Array:
	var out := []
	for s in sides.values():
		if is_instance_valid(s) and s.current >= 0:
			for cb in s._callbacks():
				if s._type(cb) in [10, 11] and not s._had(cb) and s.speaks(cb, a):
					for pf in s._filters(cb.tScriptMessageMap):
						if pf.has("snoConversation") and not out.any(func(o): return int(o.conv) == s._sno(pf.snoConversation)):
							out.append({"conv": s._sno(pf.snoConversation), "marker": main._placed_by(a), "quest": true})
	return out


func sets_for(_lands: Array) -> Array:
	return []


## For the map: where the event stands, {} if none.
func mark() -> Dictionary:
	return {} if active.is_empty() or active.get("over", false) else {"quest": int(active.quest), "at": (active.at as Transform3D).origin}


func _done(s) -> void:
	_clickable([], [])
	var mastered: bool = s.mastered()
	var id: int = s.quest_id
	var lost: bool = s.lost
	_drop(id)
	active["over"] = true
	if active.has("by"):
		var c: Dictionary = called.get(active.by, {})
		active["stays"] = c.has("reward") or c.get("small", false)      # (what was won lies there till he goes)
		called.erase(active.by)
		print("local events: %d, asked for by %s, is %s" % [id, str(active.by), "lost" if lost else "done"])
		if lost:
			_say(id, Rules.text("events.failed", "Wydarzenie nieukończone"))
			if c.has("lost"):
				(c.lost as Callable).call(id)
			return
		if c.has("reward"):
			_reward(id, mastered, float(c.reward))
		if c.get("chest", false):
			_put_chest(mastered)
		finished.emit(id)
		if not c.is_empty():
			(c.done as Callable).call(id)
		return
	if lost:
		had[active.place] = Felled.now() + Rules.num("events.back_after", 1200.0)
		print("local events: %d is lost" % id)
		_say(id, Rules.text("events.failed", "Wydarzenie nieukończone"))
		return
	had[active.place] = Felled.now() + Rules.num("events.back_after", 1200.0)
	_reward(id, mastered, 1.0)
	_put_chest(mastered)
	finished.emit(id)
	for w in [kept_by.get("whispers")]:      # (told of every area the place lies in)
		if w != null and is_instance_valid(w):
			for a in active.areas:
				w._tell_all(LOCAL_DONE, {"level_area": int(a)})
	ended_one.emit(id, mastered)


func _reward(id: int, mastered: bool, times: float) -> void:
	var n := _hero_numbers()
	var more := (Rules.num("events.mastery_times", 2.0) if mastered else 1.0) * times
	var rw := {"experience": int(ceil(float(n[1]) * Rules.num("events.reward_xp_share", 0.03) * more)), "gold": int(round(Rules.num("events.reward_gold_per_level", 10.0) * n[0] * more)), "items": []}
	print("local events: %d is done%s: %d experience and %d gold (OURS)" % [id, ", mastered" if mastered else "", rw.experience, rw.gold])
	main._give(rw, n[0])
	_say(id, Rules.text("events.mastered", "Wydarzenie ukończone. Mistrzostwo!") if mastered else Rules.text("events.done", "Wydarzenie ukończone"))


func _put_chest(mastered: bool) -> void:
	var actor := int((info.chests as Dictionary).get(CHEST_MASTERED if mastered else CHEST, -1))
	var v = play.view
	if actor <= 0 or v == null or not is_instance_valid(v):
		return
	var at: Transform3D = active.chest
	var devices = v.get("devices")
	if devices != null:      # (the one before it at this place was opened)
		for u in devices._used_list().duplicate():
			if int(u.actor) in info.chests.values() and (u.at as Vector3).distance_to(at.origin) < 3.0:
				devices._used_list().erase(u)
	var floor_at = v.level_floor(at.origin)
	v._place_soon([{"actor": actor, "position": floor_at if floor_at != null else at.origin, "rotation": at.basis.get_rotation_quaternion(), "under": active.holder}],
		func(e): print("local events: the chest %s" % ("stands" if not (e as Array).is_empty() else "has no body to be seen by")))


# ---- the save ----

func to_save() -> Dictionary:
	var out := {}
	for k in had:
		if float(had[k]) > Felled.now():
			out[k] = had[k]
	return {"had": out}


func from_save(d: Dictionary) -> void:
	had = {}
	var was = d.get("had")
	for k in (was if was is Dictionary else {}):
		had[String(k)] = minf(float(was[k]), Felled.now() + Rules.num("events.back_after", 1200.0))


# ---- one event ----

class Event extends Side:
	const FOES := [0, 2, 5, 45, 46, 89]         # what is told of foes
	const ALL_GONE := [45, 46]
	const TIMES := [13, 14, 66]
	const TALKS_OF := [10, 11]
	const CHARGED := [79, 80]
	const FULL := 80
	const MASTERY := 4                          # QuestPhase.eType
	const SPOILS := 64                          # dwFlags of a mastery's callback
	var lasted := 0.0
	var near := false          # the hero came; until then no time passes
	var runs := []             # the spawners at work (scenes.gd run_spawners)
	var waiting := []          # those that have yet to begin: [spawner]
	var asked := {}            # groups asked for since the event began
	var came := {}             # groups somebody of has come out of
	var out_of := {}           # foes told of as having come out (event 5)
	var hit := {}              # foes told of as attacked (event 2)
	var tended := -1           # the phase whose foes were asked for
	var at_work := {}          # the spawners set to work: "set:marker" -> true
	var last_asked := false
	var quiet := 0.0           # s nobody of the event lives
	var empty_waves := 0       # waves of this phase nobody came with
	var longest := 0.0         # s the last of this phase's spawners takes to begin
	var mastery := {}          # its callbacks: uid -> [callback, count]
	var charge := {}           # marker of a chargeable -> how full, 0..1
	var used_up := {}          # what was used: marker -> true
	var lost := false          # it came to an end that is a failure
	var stage := 0.0           # how full the stage's bar is, 0..1
	var _rest := -1.0          # s left of a countdown that was gone on from before its end
	var _length := -1.0        # of this step's countdown, by that

	func begin() -> void:
		in_turns = false
		var e: Dictionary = owner_node.active
		links = {"at": (e.at as Transform3D).origin, "to": e.links, "own": e.own}
		_find_losing()
		_ends = ways_home(phases, _losing)
		for u in phases:
			if int(phases[u].get("eType", 0)) == MASTERY:
				for cs in phases[u].get("arCallbackSets", []):
					for cb in cs.get("arCallbacks", []):
						mastery[int(cb.dwUID)] = [cb, 0]
		_enter(Chains.start_phase(quest))

	func _read_links() -> void:
		pass

	func _stands() -> void:
		pass

	func _escort_asked() -> void:
		pass

	func _want_monsters(_uid: int) -> void:
		pass

	func _keep() -> void:
		pass

	func _tell_counted(_uid: int) -> void:
		pass

	func _enter(uid: int) -> void:
		if not phases.has(uid):
			current = -1
			spots = []
			owner_node._done(self)
			return
		current = uid
		lost = lost or (int(phases[uid].get("dwFlags", 0)) & FAILS) != 0
		stage = 0.0
		_length = _rest
		_rest = -1.0
		counts.clear()
		_cooled.clear()
		_sets_done.clear()
		_allowed_now.clear()
		_in_phase = 0.0
		quiet = 0.0
		empty_waves = 0
		tended = -1
		_spots()
		var h := header()
		print("local events: %d phase %d \"%s\"" % [quest_id, uid, h])
		if near and h != "":
			owner_node._say(quest_id, h)
		owner_node.phase_changed.emit(quest_id, uid, h)
		_post(74, {})

	func _ended() -> bool:
		return (int(phases[current].get("dwFlags", 0)) & Chains.ENDS) != 0

	func timed() -> bool:
		return (int(phases.get(current, {}).get("dwFlags", 0)) & COUNTS_DOWN) != 0

	## OURS: no record has a countdown's length. The step where the event begins is short; any other lasts until each of its
	## spawners has begun, and a while more.
	func countdown() -> float:
		if _length > 0.0:
			return _length
		var said := float(owner_node.called.get(owner_node.active.get("by"), {}).get("seconds", 0.0))
		if said > 0.0 and not (int(phases[current].get("dwFlags", 0)) & Chains.STARTS):
			return said if not _only_waits() else Rules.num("events.start_seconds", 5.0)
		if int(phases[current].get("dwFlags", 0)) & Chains.STARTS:
			return maxf(Rules.num("events.start_seconds", 5.0), longest + 2.0)
		return maxf(Rules.num("events.timed_seconds", 60.0), longest + Rules.num("events.after_last", 10.0))

	# A step that nothing but the time ends and that names no foes: the rest before a stage ("An invasion is imminent").
	func _only_waits() -> bool:
		return _groups_in(phases[current]).is_empty() and not phases[current].get("arCallbackSets", []).any(func(cs): return _leads_ahead(cs) \
			and not (cs.get("arCallbacks", []) as Array).is_empty() and not cs.arCallbacks.all(func(cb): return _type(cb) == 66))

	# What its texts name: {EVENT_LEVELAREA} the area it is in, {TIMELEFT} of the countdown, {CUSTOM_PARAM1} (HYPOTHESIS: "Defeat ...") who leads the foes.
	var _named := {}
	func _tokens(text: String, cb: Dictionary) -> String:
		if text.contains("{EVENT_LEVELAREA}"):
			var land := String(owner_node.active.get("land", ""))
			text = text.replace("{EVENT_LEVELAREA}", land if land != "" else GameText.plain(String(texts.get("Name", ""))))
		if text.contains("{TIMELEFT}"):
			var left := maxi(0, ceili(countdown() - _in_phase))
			text = text.replace("{TIMELEFT}", "%d:%02d" % [left / 60, left % 60])
		if text.contains("{CUSTOM_PARAM1}"):
			var who := -1
			var most := -1
			for a in _living():
				if Ranks.height(int(a.get("rank", 0))) > most:
					most = Ranks.height(int(a.get("rank", 0)))
					who = int(a.actor)
			if who > 0 and not _named.has(who) and not Game.busy:
				_named[who] = GameText.plain(String(storage.text(who, "Name")))
			text = text.replace("{CUSTOM_PARAM1}", String(_named.get(who, "")))
		return super(text, cb)

	# ---- what it hears ----

	func _post(type: int, params: Dictionary) -> void:
		if params.has("spawner") and params.has("marker") and not params.has("linked"):      # a fall
			var from := String(params.spawner)
			# (the links' group is not in the records. OURS: a spawner of a group of its own is not who "the linked one" means)
			if params.marker in links.to or from in links.to and not owner_node.active.spawners.any(func(sp): return "%d:%d" % [int(sp.set), int(sp.id)] == from and not (sp.scoped_groups as Array).is_empty()):
				params = params.merged({"linked": true})
			if type == 0 and current >= 0:
				var was := current
				if _callbacks().any(func(cb): return _type(cb) == 2 and not _had(cb)):      # (felled by one blow: he was attacked too)
					_post(2, params)
					if current != was:
						return
				_life_at(0.0, params)
				if current != was:
					return
		if type in TALKS_OF and String(params.get("marker", "")) in links.to:
			params = params.merged({"linked": true})
		if type >= 0:
			for k in mastery:
				var m: Array = mastery[k]
				if _type(m[0]) == type and _hears(m[0].tScriptMessageMap, params):
					m[1] = int(m[1]) + 1
			if type == 0:
				for g in params.get("groups", []):
					came[g] = true
				_charge_by_fall(params)
				_told_by_fall()
				if current >= 0 and near:
					_fill_stage()
		var uid := current
		if current >= 0:
			_plain_post(type, params)
		if current == uid and current >= 0 and type in [32, 10, 11]:
			_spots()

	# The runner's own way, without what it does for the quest in play.
	func _plain_post(type: int, params: Dictionary) -> void:
		for cb in _callbacks():
			if _type(cb) == type and _hears(cb.tScriptMessageMap, params):
				counts[int(cb.dwUID)] = int(counts.get(int(cb.dwUID), 0)) + 1
		_go_on()

	func _hears(mm: Dictionary, params: Dictionary) -> bool:
		return _matches(mm, params)

	func _judges(kind: String) -> bool:
		return kind in JUDGED

	func _go_on() -> void:
		if current < 0:
			return
		var linked := 0
		for cs in phases[current].get("arCallbackSets", []):
			if (cs.get("ptLink", []) as Array).is_empty() or (cs.get("arCallbacks", []) as Array).is_empty():
				continue
			linked += 1
			if cs.arCallbacks.all(func(cb): return _had(cb) or _type(cb) == EVENT_BY_PERSON):
				for cb in cs.arCallbacks:
					for pf in _filters(cb.get("tScriptMessageMap", {})) if _type(cb) == 66 else []:
						_rest = maxf(_rest, float(pf.get("flTime", 0.0)))
				if _rest <= 0.0:
					_rest = -1.0
				lost = lost or _loses(cs)
				_enter(int(cs.ptLink[0].dwDestinationPhaseUID))
				return
		if linked == 0 and _ended() and not _has_last():
			_enter(-1)

	# A small event of the Helltide (world_events.gd): its last step itself names who comes and who is to fall (5, 47), and no callback leads
	# on from it. OURS: what of its set has not come out comes once the hero is there, and it is over when none of its foes lives.
	func _has_last() -> bool:
		return owner_node.active.get("small", false)

	func _last(dt: float) -> void:
		if not near or not _ended() or not _has_last():
			return
		if not last_asked:
			last_asked = true
			quiet = 0.0
			for sp in owner_node.active.spawners:
				if not at_work.has("%d:%d" % [int(sp.set), int(sp.id)]):
					_set_to_work(sp)
			return
		quiet = quiet + dt if not _pending() and _living().is_empty() else 0.0
		if quiet >= Rules.num("events.wave_after", 3.0):
			_enter(-1)

	## How the mastery stands at the end: nothing that spoils it happened, and all that it asks for and that can be seen here did.
	func mastered() -> bool:
		if mastery.is_empty():
			return false
		for m in mastery.values():
			var need := int(m[0].get("nNeeded", 1))
			if int(m[0].get("dwFlags", 0)) & SPOILS:
				if int(m[1]) >= need:
					return false
			elif int(m[1]) < need and _type(m[0]) in [0, 36, 45, 46, 89, FULL]:
				return false
		return true

	# ---- time and place ----

	func _process(dt: float) -> void:
		if current < 0 or hero == null or not is_instance_valid(hero) or main == null or not is_instance_valid(main) or main.talking:
			return
		_gone += dt
		if _gone < EVERY:
			return
		dt = _gone
		_gone = 0.0
		if not near:
			near = (hero.position as Vector3).distance_to(links.at) <= maxf(float(quest.get("flParticipationRadius", 0.0)), Rules.num("events.near", 16.0))
			if near:
				owner_node._say(quest_id, header())
		_from = _at if _at_phase == current else Vector3.INF
		_at = hero.position
		_at_phase = current
		_step = TriggerShape.step_most(dt)
		if near:
			lasted += dt
			_in_phase += dt
			_phase_time = _in_phase
		for step in [_ask_for_foes, _look_at_foes, _charging.bind(dt), _clock, _near_foes, _reached, _inside, _guard.bind(dt), _soul_goes.bind(dt), _tend.bind(dt), _last.bind(dt)]:
			var uid := current
			step.call()
			if current != uid or current < 0:
				return

	func _clock() -> void:
		if near:
			_time_passes()
			if current >= 0 and timed() and not (int(phases[current].get("dwFlags", 0)) & Chains.STARTS) and _in_phase >= countdown():
				for m in mastery.values():      # (the mastery's own time is this one's)
					if _type(m[0]) == 66:
						m[1] = maxi(int(m[1]), 1)
				_time_is_over()
			elif current >= 0 and not timed() and _in_phase >= Rules.num("events.escape_seconds", 30.0):
				for cs in phases[current].get("arCallbackSets", []):      # (the lord of the world who gets away)
					if _fails(cs) and not _loses(cs) and cs.arCallbacks.all(func(cb): return _type(cb) == 36):
						_stand_in(cs.arCallbacks[0])
						return

	# OURS: a countdown whose end no callback waits for (the escorted soul): its spawners do not stop, so what no one here sees is taken as
	# done when its time has passed.
	func _time_is_over() -> void:
		if not _soul.is_empty() and int(_soul.uid) == current and _has_message(SPOILT):      # (it did not get to see all it looks for)
			_post(36, {"string": SPOILT})
			return
		var way := _way()
		for cb in way.get("arCallbacks", []):
			if not _had(cb) and not _can(cb):
				var uid := current
				_stand_in(cb)
				if current != uid:
					return

	# ---- whom the foes are to be kept from ----

	# The lost soul (974913). The records: its step asks for the message that it began to look three times and that it has done so twice, then
	# for AdvanceQuestPhase; the power it looks with (564031) walks dazed up to 0.2 m and lasts 6 s; its talk bids one stay close, and the
	# step before has a range of 12 m. Where it looks is in no record (the set has neither ways nor places for it). OURS: as many places as
	# the step counts, events.soul_walks m round the middle; it goes on while the hero is within the quest's flParticipationRadius.
	const LOOKS := "STARTED_INSPECTING"
	const LOOKED := "FINISHED_INSPECTING"
	const GOES_ON := "AdvanceQuestPhase"
	const SPOILT := "BONUS_FAILED"
	var _soul := {}      # {uid, a, n, most, to, left}
	var _guard_in := 0.0

	func _has_message(text: String) -> bool:
		return not _with_message(text).is_empty()

	func _with_message(text: String) -> Dictionary:
		for cb in _callbacks():
			if _type(cb) == 36 and _filters(cb.tScriptMessageMap).any(func(pf): return String(pf.get("szString", "")) == text):
				return cb
		return {}

	# Those the set itself places, who are no foes.
	func _people() -> Array:
		var v = owner_node.play.view
		if v == null or not is_instance_valid(v) or v.ambient == null or not is_instance_valid(owner_node.active.get("holder")):
			return []
		var of: int = (owner_node.active.holder as Node).get_instance_id()
		return v.ambient.actors.filter(func(a): return int(a.get("holder", 0)) == of and not a.has("spawn_marker") and not a.get("dead", false) and is_instance_valid(a.get("node")) \
			and (hero.get("combat") == null or (hero.combat.monster(int(a.get("actor", -1))) as Dictionary).is_empty()))

	func _is_linked(a: Dictionary) -> bool:
		return owner_node.active.people.any(func(x): return x.key in links.to and int(x.actor) == int(a.actor)) or main._placed_by(a) in links.to

	# Who a step or the mastery watches the fall or the wounds of, and no spawner puts out: the foes go for him as for one who goes with the
	# hero (combat.gd). He bears it, as those do: no record says what life he has.
	func _guard(dt: float) -> void:
		_guard_in -= dt
		if _guard_in > 0.0:
			return
		_guard_in = 0.5
		var watched := (_callbacks() + mastery.values().map(func(m): return m[0])).filter(func(cb): return _type(cb) in [0, 2, LIFE])
		for a in _people() if near and not _ended() else []:
			var own: Array = a.groups if a.get("groups") is Array else []
			a["guarded"] = _may_be_hurt(int(a.actor)) and watched.any(func(cb):
				var gs := _groups_of_cb(cb)
				if gs.is_empty():
					return _filters(cb.tScriptMessageMap).any(func(pf): return _kind(pf) == LINKED) and _is_linked(a)
				return gs.any(func(g): return (g in own or String(g).get_slice("@", 0) in own) and _of_group(g).is_empty()))

	# (a person, no door and no heap of stones: the record has him among the monsters, fIsNPC)
	var _persons := {}
	func _may_be_hurt(actor: int) -> bool:
		if not _persons.has(actor):
			var rec = JSON.parse_string(storage.record_json(actor)) if actor > 0 else null
			_persons[actor] = rec is Dictionary and int(_first_of(rec.get("ptMonsterData")).get("fIsNPC", 0)) != 0
		return _persons[actor]

	## One who is guarded was struck (combat.gd ally_struck).
	func struck(a: Dictionary) -> void:
		if current >= 0 and a.get("guarded", false):
			_post(2, {"actor": int(a.actor), "groups": a.groups if a.get("groups") is Array else [], "marker": main._placed_by(a), "linked": _is_linked(a)})

	func _soul_goes(dt: float) -> void:
		var cb := _with_message(LOOKS)
		if cb.is_empty():
			_soul = {}
			return
		if _soul.is_empty():
			var who := _people().filter(func(a): return _is_linked(a) and _may_be_hurt(int(a.actor)))
			if who.is_empty():
				return
			_soul = {"uid": current, "a": who[0], "n": 0, "most": int(cb.get("nNeeded", 1)), "to": null, "left": -1.0, "turn": randf() * TAU}
		var a: Dictionary = _soul.a
		if not is_instance_valid(a.get("node")):
			return
		var node := a.node as Node3D
		var amb = owner_node.play.view.ambient
		if float(_soul.left) >= 0.0:      # (it looks)
			_soul.left -= dt
			if float(_soul.left) >= 0.0:
				return
			_soul.to = null
			_soul.n += 1
			var last: bool = int(_soul.n) >= int(_soul.most)
			_post(36, {"string": LOOKED})
			if last and current == int(_soul.get("uid", -1)) and _has_message(GOES_ON):
				_post(36, {"string": GOES_ON})
			return
		if _flat(node.position) > maxf(float(quest.get("flParticipationRadius", 0.0)), Rules.num("events.near", 16.0)):
			if a.get("leading", false):      # (it waits for him)
				a.path_i = (a.path as PackedVector3Array).size()
			_soul.to = null
			return
		if _soul.to == null:
			var out_ := Vector3.RIGHT.rotated(Vector3(0, 0, 1), float(_soul.turn) + TAU * int(_soul.n) / maxi(1, int(_soul.most)))
			_soul.to = _ground((links.at as Vector3) + out_ * Rules.num("events.soul_walks", 9.0))
			if not amb.has_method("lead") or not amb.lead(a, _soul.to):      # (no way there: it looks where it stands)
				_soul.to = node.position
		if not a.get("leading", false) or node.position.distance_to(_soul.to) <= 0.2:
			_soul.left = Rules.num("events.soul_looks", 6.0)
			print("local events: %d: the one who is led looks for the %d. time" % [quest_id, int(_soul.n) + 1])
			_post(36, {"string": LOOKS})

	static func _first_of(v) -> Dictionary:
		return v[0] if v is Array and not (v as Array).is_empty() and v[0] is Dictionary else {}

	func _ground(at: Vector3) -> Vector3:
		var on = storage.nav_floor(at + Vector3(0, 0, 0.5), 2)
		return on if on != null and absf((on as Vector3).z - at.z) < 3.0 else at

	func _triggers() -> Array:
		return super()

	# ---- its foes ----

	# The groups phase `p` is about: not those who only must not fall (64), and one no spawner puts out only where the way on asks for it
	# (the caravan's survivors, 0x5b9015fe, are the people who stand there).
	func _groups_in(p: Dictionary) -> Array:
		var out := []
		for cs in p.get("arCallbackSets", []):
			var leads := not (cs.get("ptLink", []) as Array).is_empty()
			for cb in cs.get("arCallbacks", []):
				if not (_type(cb) in FOES + [LIFE, 51]) or int(cb.get("dwFlags", 0)) & SPOILS:
					continue
				for g in _groups_of_cb(cb):
					if not (g in out) and (leads or not _of_group(g).is_empty()):
						out.append(g)
		return out

	func _of_group(g) -> Array:
		return owner_node.active.spawners.filter(func(sp): return (sp.spawn_groups as Array).has(g))

	func _living(g = null) -> Array:
		return owner_node.foes().filter(func(a): return g == null or (a.get("groups") is Array and (a.groups as Array).has(g)))

	func _pending() -> bool:
		if not waiting.is_empty():
			return true
		if _filling():      # (a stage's spawners go on by themselves, some of them without end)
			return false
		return runs.any(func(r): return r.busy or int(r.made) == 0 and (r.going as Callable).call())

	# The groups of this phase; of one that counts down and names none, those of the first phase ahead that does.
	func _groups_now() -> Array:
		var gs := _groups_in(phases[current])
		if gs.is_empty() and (timed() or not _callbacks().any(func(cb): return _type(cb) in [32, 10, 11, 51, 52, 60])):
			for u in _phases_ahead(current):
				gs = _groups_in(phases[u])
				if not gs.is_empty():
					break
		if _groups_in(phases[current]).is_empty() and timed():
			var led: Array = owner_node.active.get("beside", []).filter(func(g): return _of_group(g).size() > 0 \
				and not _of_group(g).any(func(sp): return (sp.spawn_groups as Array).any(func(o): return o != g and o in gs)))
			if not led.is_empty():
				led.sort_custom(func(a, b): return _of_group(a).size() < _of_group(b).size())
				return [led[0]]
		return gs

	func _ask_for_foes() -> void:
		if tended == current:
			return
		tended = current
		waiting = []
		longest = 0.0
		if int(phases[current].get("dwFlags", 0)) & Chains.ENDS:
			return
		for g in _groups_now():
			if asked.has(g) and came.has(g) and not timed():      # (who came in the step before)
				if _living(g).is_empty() and _callbacks().any(func(cb): return _type(cb) in ALL_GONE and _names_g(cb, g)):
					_gone_told(g)
					if current != tended:
						return
				continue
			_ask(g)
		# one named by his kind alone (the Bone Mass)
		for cb in _callbacks():
			if _type(cb) in FOES and _actor_of(cb) > 0 and _groups_of_cb(cb).is_empty():
				for sp in owner_node.active.spawners:
					if int(sp.actor) == _actor_of(cb) or _actor_of(cb) in sp.get("of", []):
						_set_to_work(sp)
		# one who is linked and has no group (the bell of the Drowned)
		for cb in _callbacks():
			if _type(cb) in FOES and _filters(cb.tScriptMessageMap).any(func(pf): return _kind(pf) == LINKED):
				for sp in owner_node.active.spawners:
					if (sp.scoped_groups as Array).is_empty() and "%d:%d" % [int(sp.set), int(sp.id)] in links.to:
						_set_to_work(sp)

	func _names_g(cb: Dictionary, g) -> bool:
		return _filters(cb.tScriptMessageMap).any(func(pf): return pf.get("gbidActorGroup") == g)

	# The spawners of a group are to put out theirs.
	func _ask(g) -> void:
		asked[g] = true
		var of := _of_group(g)
		var by_self := of.filter(func(sp): return int(sp.trigger) != BY_SCRIPT)
		if not by_self.is_empty():
			of = by_self
		if g in owner_node.active.get("beside", []):      # (a captain, not one at every place where one could come)
			of.sort_custom(func(a, b): return hero.position.distance_squared_to(_at_of(a)) < hero.position.distance_squared_to(_at_of(b)))
			of = of.slice(0, 1)
		if of.is_empty() and g in _groups_in(phases[current]):      # (not before the step that asks for him)
			of = _in_their_place(g)
		elif of.is_empty():
			asked.erase(g)
		for sp in of:
			_set_to_work(sp)

	static func _at_of(sp: Dictionary) -> Vector3:
		return (sp.places[0] as Transform3D).origin if not (sp.get("places", []) as Array).is_empty() else Vector3.ZERO

	func _set_to_work(sp: Dictionary) -> void:
		if waiting.any(func(o): return int(o.id) == int(sp.id) and int(o.set) == int(sp.set)):
			return
		at_work["%d:%d" % [int(sp.set), int(sp.id)]] = true
		var e := sp.duplicate()
		e["under"] = owner_node.active.holder
		if timed():
			longest = maxf(longest, float(e.delay[0]) + float(e.delay[1]))
		elif int(e.most_total) <= 0:      # OURS: without end only while a countdown lasts
			e["most_total"] = int(e.quantity[0]) + (int(e.quantity[1]) if (e.quantity as Array).size() > 1 else 0)
		waiting.append(e)

	# OURS: for a group no spawner of the set puts out, one of the first spawner's, with the rank a step asks for (5 where none does).
	func _in_their_place(g) -> Array:
		# (only for who is asked for on the way ahead: the wards of a siege are in no spawner, and their fall is the other end)
		if not _way().get("arCallbacks", []).any(func(cb): return _names_g(cb, g)):
			return []
		var all: Array = owner_node.active.spawners.filter(func(sp): return int(sp.actor) > 0)
		if all.is_empty():
			return []
		var rank := 5
		for u in phases:
			for cs in phases[u].get("arCallbackSets", []):
				for cb in cs.get("arCallbacks", []):
					if _names_g(cb, g):
						for pf in _filters(cb.tScriptMessageMap):
							rank = int(pf.get("eMonsterRarity", rank))
		var e: Dictionary = all[absi(hash(g)) % all.size()].duplicate()
		e["spawn_groups"] = [g]
		e["said"] = (e.said as Dictionary).merged({"rank": rank}, true)
		e["quantity"] = [1, 0]
		e["most_total"] = 1
		e["delay"] = [0, 0]
		print("local events: %d: no spawner puts out the group %s: one of rank %d comes (OURS)" % [quest_id, str(g), rank])
		return [e]

	func _begin_some() -> void:
		runs = runs.filter(func(r): return r.busy or (r.going as Callable).call() and (int(r.sp.most_total) <= 0 or int(r.made) < int(r.sp.most_total)))
		if waiting.is_empty():
			return
		var room := Rules.whole("events.most_alive", 20) - _living().size() - runs.filter(func(r): return int(r.made) == 0).size()
		if room <= 0:
			return
		var some := waiting.slice(0, room)
		waiting = waiting.slice(some.size())
		var of: WeakRef = weakref(self)
		var uid := current
		var started: Array = owner_node.play.view.run_spawners(some, func(): return of.get_ref() != null and int(of.get_ref().current) == uid)
		runs.append_array(started)

	# Whether a callback is about foes: who comes out, falls, is hurt, or whom the hero is to come near (51 with a group).
	func _of_foes(cb: Dictionary) -> bool:
		return _type(cb) in FOES + [LIFE] or _type(cb) == 51 and not _groups_of_cb(cb).is_empty()

	static func _groups_of_cb(cb: Dictionary) -> Array:
		return _filters(cb.get("tScriptMessageMap", {})).filter(func(pf): return pf.has("gbidActorGroup")).map(func(pf): return pf.gbidActorGroup)

	func _near_foes() -> void:
		for cb in _callbacks():
			if _type(cb) != 51 or _had(cb) or _groups_of_cb(cb).is_empty():
				continue
			var far := 0.0
			for pf in _filters(cb.tScriptMessageMap):
				far = maxf(far, float(pf.get("flRange", 0.0)))
			if _living(_groups_of_cb(cb)[0]).any(func(a): return _flat((a.node as Node3D).position) <= far):
				counts[int(cb.dwUID)] = int(cb.get("nNeeded", 1))
				_go_on()
				return

	# Who has come out and who is attacked: events 5 and 2.
	func _look_at_foes() -> void:
		_begin_some()
		for a in _living():
			var k: int = (a.node as Node).get_instance_id()
			var p := {"actor": int(a.actor), "groups": a.groups if a.get("groups") is Array else [], "rarity": int(a.get("rank", a.get("rarity", 0))),
				"marker": "%d:%d" % [a.spawn_marker[0], a.spawn_marker[1]] if a.has("spawn_marker") else main._placed_by(a)}
			if p.marker in links.to:
				p["linked"] = true
			var uid := current
			if not out_of.has(k):
				out_of[k] = true
				for g in p.groups:
					came[g] = true
				_post(5, p)
			elif not hit.has(k) and a.has("life") and a.has("life_max") and float(a.life) < float(a.life_max):
				hit[k] = true
				_post(2, p)
			if current == uid and a.has("life") and float(a.get("life_max", 0.0)) > 0.0:
				_life_at(float(a.life) * 100.0 / float(a.life_max), p)
			if current != uid or current < 0:
				return

	# Event 8: one's life came into the range a callback names, in hundredths (once for each callback; he who falls had every one of them).
	func _life_at(share: float, params: Dictionary) -> void:
		var uid := current
		var all := _callbacks() + mastery.values().map(func(m): return m[0])
		for cb in all:
			var of := _life_range(cb) if _type(cb) == LIFE else []
			if of.is_empty() or share > float(of[1]) or share < float(of[0]) and share > 0.0 or not _hears(cb.tScriptMessageMap, params):
				continue
			if mastery.has(int(cb.dwUID)):
				mastery[int(cb.dwUID)][1] = maxi(1, int(mastery[int(cb.dwUID)][1]))
			elif not _had(cb):
				counts[int(cb.dwUID)] = int(counts.get(int(cb.dwUID), 0)) + 1
				_go_on()
				if current != uid:
					return

	func _gone_told(g) -> void:
		for ty in ALL_GONE:
			if current >= 0:
				var uid := current
				_post(ty, {"groups": [g]})
				if current != uid:
					return

	# ---- what the server would do ----

	## How far each phase is from an end that is no failure. A step gone on from only because its time ran out counts as a hundred: the way
	## through what is to be done is taken where there is one.
	static func ways_home(all: Dictionary, not_by := []) -> Dictionary:
		var out := {}
		for u in all:
			if int(all[u].get("dwFlags", 0)) & Chains.ENDS and not (int(all[u].get("dwFlags", 0)) & FAILS):
				out[u] = 0
		var more := true
		while more:
			more = false
			for u in all:
				for cs in all[u].get("arCallbackSets", []):
					if not_by.any(func(o): return is_same(o, cs)):
						continue
					var by_time: bool = not (cs.get("arCallbacks", []) as Array).is_empty() and cs.arCallbacks.all(func(cb): return Side._type(cb) == 66)
					for l in cs.get("ptLink", []):
						var d := int(out.get(int(l.dwDestinationPhaseUID), 1 << 20)) + (100 if by_time else 1)
						if d < int(out.get(u, 1 << 20)):
							out[u] = d
							more = true
		return out

	# HYPOTHESIS: a way that loses, where the records say no more than that it leads to an end (a failed end of its own has dwFlags 128):
	# - straight to an end, in a step which another way leads on from, unless by the fall of foes the spawners put out: the four wards of
	#   Chakhir or the village's hall fell (1720822, 2135585), the demons filled theirs first, the time ran out (2138628);
	# - by time alone, to another end than the one the fall of the foes of that step leads to (406607 phase 416: 8 or, by 953, 956).
	var _losing := []
	func _find_losing() -> void:
		_losing = []
		for u in phases:
			var sets: Array = phases[u].get("arCallbackSets", []).filter(func(cs): return not (cs.get("arCallbacks", []) as Array).is_empty() and not (cs.get("ptLink", []) as Array).is_empty())
			for cs in sets if sets.size() > 1 else []:
				if _by_their_fall(cs) or cs.arCallbacks.all(func(cb): return _type(cb) == 74):      # (74: at once, a parting of the ways)
					continue
				var to := _to(cs)
				var others := sets.filter(func(o): return not is_same(o, cs))
				if _is_end(to) and others.any(func(o): return not _is_end(_to(o))):
					_losing.append(cs)
				elif cs.arCallbacks.all(func(cb): return _type(cb) == 66):
					var own := _ends_from(to)
					if others.any(func(o): return _by_their_fall(o) and not _ends_from(_to(o)).any(func(e): return e in own)):
						_losing.append(cs)

	static func _to(cs: Dictionary) -> int:
		return int(cs.ptLink[0].dwDestinationPhaseUID)

	func _is_end(u: int) -> bool:
		return (int(phases.get(u, {}).get("dwFlags", 0)) & Chains.ENDS) != 0

	func _ends_from(u: int) -> Array:
		var seen := [u]
		for v in seen:      # (it grows as it is gone through)
			for cs in phases.get(v, {}).get("arCallbackSets", []):
				for l in cs.get("ptLink", []):
					if not int(l.dwDestinationPhaseUID) in seen:
						seen.append(int(l.dwDestinationPhaseUID))
		return seen.filter(_is_end)

	# Whether foes the spawners put out must fall for it. (The linked one: a spawner of no group, as in _post.)
	func _by_their_fall(cs: Dictionary) -> bool:
		return cs.arCallbacks.any(func(cb):
			if not (_type(cb) in [0, 89] + ALL_GONE):
				return false
			var gs := _groups_of_cb(cb)
			if not gs.is_empty():
				return gs.any(func(g): return not _of_group(g).is_empty())
			var mk := _marker_of(cb)
			if mk == "" and not _filters(cb.tScriptMessageMap).any(func(pf): return _kind(pf) == LINKED):
				return true
			return owner_node.active.spawners.any(func(sp):
				var k := "%d:%d" % [int(sp.set), int(sp.id)]
				return k == mk or mk == "" and (sp.spawn_groups as Array).is_empty() and k in links.to))

	func _loses(cs: Dictionary) -> bool:
		return _losing.any(func(o): return is_same(o, cs))

	func _fails(cs: Dictionary) -> bool:
		return not (cs.get("arCallbacks", []) as Array).is_empty() and (_loses(cs) or cs.get("ptLink", []).any(func(l): return int(phases.get(int(l.dwDestinationPhaseUID), {}).get("dwFlags", 0)) & FAILS))

	# The message this step's bar counts, {} where it has no such bar.
	func _bar() -> Dictionary:
		var u = phases.get(current, {}).get("dwForegroundProgressBarSourceCallbackUID")
		for cb in (_callbacks() if u != null and timed() else []):
			if int(cb.dwUID) == int(u) and _type(cb) == 36 and int(cb.get("nNeeded", 1)) >= Rules.whole("events.by_fall_from", 8):
				return cb
		return {}

	func _filling() -> bool:
		return stage < 1.0 and not _bar().is_empty()

	# OURS: each foe felled fills the stage's bar by the same part.
	func _fill_stage() -> void:
		var bar := _bar()
		if bar.is_empty() or stage >= 1.0:
			return
		stage = minf(1.0, stage + 1.0 / maxf(1.0, Rules.num("events.stage_foes", 40.0)))
		if stage > 0.9999:
			stage = 1.0
		counts[int(bar.dwUID)] = int(round(stage * float(bar.get("nNeeded", 1))))
		if stage < 1.0:
			return
		print("local events: %d: the stage of phase %d is full (OURS)" % [quest_id, current])
		for m in mastery.values():      # (HYPOTHESIS: a legion's TIER_COMPLETE, three of them for its three stages)
			if _type(m[0]) == 36 and not (int(m[0].get("dwFlags", 0)) & SPOILS) and int(m[0].get("nNeeded", 1)) < Rules.whole("events.by_fall_from", 8):
				m[1] = int(m[1]) + 1
		var uid := current
		for cb in _way().get("arCallbacks", []):
			if current == uid and not _had(cb) and not _can(cb):
				_stand_in(cb)

	# The set to go on by: the first listed that leads nearer to the end.
	func _way() -> Dictionary:
		var by_time := {}
		for cs in phases[current].get("arCallbackSets", []):
			if not (cs.get("arCallbacks", []) as Array).is_empty() and _leads_ahead(cs) and not _fails(cs):
				if not cs.arCallbacks.all(func(cb): return _type(cb) == 66):
					return cs
				by_time = cs if by_time.is_empty() else by_time
		return by_time

	# Whether the hero or the time can bring this about here.
	func _can(cb: Dictionary) -> bool:
		var type := _type(cb)
		if (type in FOES or type == LIFE) and _groups_of_cb(cb).is_empty() and _filters(cb.tScriptMessageMap).any(func(pf): return _kind(pf) == LINKED):
			# (the idol of the Fallen, an encounter's, has no body here: none can fell it)
			return owner_node.active.spawners.any(func(sp): return "%d:%d" % [int(sp.set), int(sp.id)] in links.to and (sp.scoped_groups as Array).is_empty()) \
				or _living().any(func(a): return main._placed_by(a) in links.to or a.has("spawn_marker") and "%d:%d" % [a.spawn_marker[0], a.spawn_marker[1]] in links.to)
		if type in TIMES or _of_foes(cb) and type != LIFE or type == 74 or type == LIFE and not _life_range(cb).is_empty():
			return true
		if type == 32 or _by_linked(cb):
			return not uses(cb).is_empty()
		if type in TALKS_OF:
			return not _speakers(cb).is_empty()
		if type == FULL:
			return not chargeables(cb).is_empty()
		if type in REACHES:
			return not _names_group(cb) and _seen(cb)
		return type == 51 and _seen(cb)

	func _tend(dt: float) -> void:
		if not near or current < 0 or int(phases[current].get("dwFlags", 0)) & Chains.ENDS:
			return
		if _pending() or not _living().is_empty():
			quiet = 0.0
			return
		quiet += dt
		if quiet < Rules.num("events.wave_after", 3.0) or _in_phase < STAND_IN:
			return
		quiet = 0.0
		var way := _way()
		if way.is_empty():
			return
		if _filling():
			_wave()
			return
		var uid := current
		var lacks: Array = way.arCallbacks.filter(func(cb): return not _had(cb))
		for cb in lacks:
			if not _can(cb) and (int(cb.get("nNeeded", 1)) < Rules.whole("events.by_fall_from", 8) or empty_waves > 0):
				_stand_in(cb)
				if current != uid:
					return
		# a fall of those who came already, or the next wave
		for cb in lacks:
			if not _of_foes(cb) or _had(cb):
				continue
			var gs: Array = _filters(cb.tScriptMessageMap).filter(func(pf): return pf.has("gbidActorGroup")).map(func(pf): return pf.gbidActorGroup)
			if empty_waves >= 2:      # (nobody comes: nobody can fall)
				print("local events: %d: nobody comes for callback %d: taken as had (OURS)" % [quest_id, int(cb.dwUID)])
				counts[int(cb.dwUID)] = int(cb.get("nNeeded", 1))
				_go_on()
				return
			if _type(cb) in ALL_GONE and int(cb.get("nNeeded", 1)) == 1 and gs.all(func(g): return came.has(g)) and not gs.is_empty() and not timed():
				_gone_told(gs[0])
				return
		_wave()

	func _wave() -> void:
		var gs := _groups_now()
		if gs.is_empty() or not (timed() or _way().arCallbacks.any(func(cb): return not _had(cb) and (_of_foes(cb) or not _can(cb)))):
			return
		empty_waves += 1
		print("local events: %d: the next wave (OURS)" % quest_id)
		for g in gs:
			for sp in _of_group(g) if not _of_group(g).is_empty() else _in_their_place(g):
				if int(sp.trigger) != BY_SCRIPT or _of_group(g).all(func(o): return int(o.trigger) == BY_SCRIPT):
					var e: Dictionary = sp.duplicate()
					e["delay"] = [0, 1]
					_set_to_work(e)

	# One of what nobody here sees is taken as having happened.
	func _stand_in(cb: Dictionary) -> void:
		print("local events: %d: event %d of callback %d stood in for (OURS)" % [quest_id, _type(cb), int(cb.dwUID)])
		if _type(cb) == 36:
			for pf in _filters(cb.tScriptMessageMap):
				if String(pf.get("szString", "")) != "":
					_post(36, {"string": String(pf.szString)})
					return
		counts[int(cb.dwUID)] = int(counts.get(int(cb.dwUID), 0)) + 1
		_go_on()

	# Where it asks for many (50 souls, 9 ritualists) each fall is one.
	func _told_by_fall() -> void:
		if current < 0 or not near:
			return
		empty_waves = 0
		for cb in _callbacks() + mastery.values().map(func(m): return m[0]):
			if _type(cb) == 36 and not (int(cb.get("dwFlags", 0)) & SPOILS) and int(cb.get("nNeeded", 1)) >= Rules.whole("events.by_fall_from", 8):
				if mastery.has(int(cb.dwUID)):
					mastery[int(cb.dwUID)][1] = int(mastery[int(cb.dwUID)][1]) + 1
				elif not _had(cb):
					counts[int(cb.dwUID)] = int(counts.get(int(cb.dwUID), 0)) + 1

	# ---- uses and talks ----

	# HYPOTHESIS: a message (36) told by a thing linked to the quest's marker is sent as that is used (the altar of the harvest).
	func _by_linked(cb: Dictionary) -> bool:
		return _type(cb) == 36 and _filters(cb.tScriptMessageMap).any(func(pf): return _kind(pf) == LINKED) \
			and links.to.any(func(k): return int(owner_node.active.gizmos.get(k, [-1])[0]) == GIZMO_SWITCH)

	## The markers whose thing a use (32) may be of.
	func uses(cb: Dictionary) -> Array:
		var gz: Dictionary = owner_node.active.gizmos
		var mk := _marker_of(cb)
		if mk != "":
			return [mk] if markers.has(mk) else []
		if _actor_of(cb) > 0:
			return gz.keys().filter(func(k): return int(gz[k][1]) == _actor_of(cb) and not used_up.has(k))
		var near_it: Array = gz.keys().filter(func(k): return int(gz[k][0]) in USED_KINDS and not used_up.has(k) and markers.has(k))
		if near_it.any(func(k): return bool(gz[k][3])):
			near_it = near_it.filter(func(k): return bool(gz[k][3]))
		var linked: Array = near_it.filter(func(k): return k in links.to)
		# HYPOTHESIS: a shrine before the switches (the obelisk before the plates round it), a chest or a corpse only where there is neither
		for kinds in [[11], [57], USED_KINDS]:
			var some: Array = (linked if not linked.is_empty() else near_it).filter(func(k): return int(gz[k][0]) in kinds)
			if not some.is_empty():
				return some
		return []

	func used(a: Dictionary) -> void:
		if not owner_node.may_use():
			return
		for cb in _callbacks():
			if _type(cb) != 32 and not _by_linked(cb) or _had(cb):
				continue
			for k in uses(cb):
				if (markers[k].position as Vector3).distance_to((a.node as Node3D).position) <= AT_MARKER and (int(markers[k].sno) == int(a.get("actor", -1)) or _marker_of(cb) != ""):
					used_up[k] = true
					print("local events: %d: the player used %s" % [quest_id, String(markers[k].get("name", k))])
					counts[int(cb.dwUID)] = int(counts.get(int(cb.dwUID), 0)) + 1
					_go_on()
					if current >= 0:
						_spots()
					return

	func _speakers(cb: Dictionary) -> Array:
		var v = owner_node.play.view
		if v == null or not is_instance_valid(v) or v.ambient == null:
			return []
		var of: int = (owner_node.active.holder as Node).get_instance_id()
		return v.ambient.actors.filter(func(a): return int(a.get("holder", 0)) == of and is_instance_valid(a.get("node")) and not a.get("dead", false) and speaks(cb, a))

	## Whether this one is who a talk of its step is with.
	func speaks(cb: Dictionary, a: Dictionary) -> bool:
		if _actor_of(cb) > 0:
			return int(a.get("actor", -1)) == _actor_of(cb)
		var mk: String = main._placed_by(a)
		if _marker_of(cb) != "":
			return mk == _marker_of(cb)
		return mk in links.to and not owner_node.active.gizmos.has(mk) and (hero.get("combat") == null or (hero.combat.monster(int(a.get("actor", -1))) as Dictionary).is_empty())

	func _spots() -> void:
		spots = []
		var things := []
		for cb in _callbacks():
			if _had(cb):
				continue
			if (_type(cb) == 32 or _by_linked(cb)) and owner_node.may_use():
				for k in uses(cb):
					spots.append(markers[k].position)
					things.append({"at": markers[k].position, "actor": int(markers[k].sno)})
			elif _type(cb) in TALKS_OF:
				for a in _speakers(cb):
					spots.append((a.node as Node3D).position)
		indicators = []
		for at in spots:
			indicators.append(at)
		owner_node._clickable(spots, things)


	# ---- what fills ----

	## The chargeables a callback "so many are full" means: the kind of which as many stand as it asks for, else the most.
	func chargeables(cb: Dictionary) -> Array:
		var by := {}
		var gz: Dictionary = owner_node.active.gizmos
		for k in gz:
			if int(gz[k][0]) == CHARGEABLE:
				(by.get_or_add(int(gz[k][1]), []) as Array).append(k)
		var best := []
		for actor in by:
			if (by[actor] as Array).size() == int(cb.get("nNeeded", 1)):
				return by[actor]
			if (by[actor] as Array).size() > best.size():
				best = by[actor]
		return best

	func _full_wanted() -> Array:
		for cb in _callbacks():
			if _type(cb) == FULL and not _had(cb):
				return chargeables(cb)
		return []

	# OURS: it fills while the hero stands by it, and by each foe who falls by it.
	func _charging(dt: float) -> void:
		for k in _full_wanted():
			if near and _flat(markers[k].position) <= Rules.num("events.charge_near", 4.0):
				_fill(k, dt * float(owner_node.active.gizmos[k][2]) / maxf(0.1, Rules.num("events.charge_seconds", 6.0)))
				return

	func _charge_by_fall(params: Dictionary) -> void:
		if current < 0 or not (main._foes_gone.get(int(params.get("actor", -1)), []) is Array):
			return
		var fell: Array = main._foes_gone.get(int(params.get("actor", -1)), [])
		if fell.is_empty():
			return
		var at: Vector3 = fell[-1]
		var best := ""
		for k in _full_wanted():
			if float(charge.get(k, 0.0)) < 1.0 and at.distance_to(markers[k].position) <= Rules.num("events.charge_fall_near", 8.0) \
					and (best == "" or at.distance_to(markers[k].position) < at.distance_to(markers[best].position)):
				best = k
		if best != "":
			_fill(best, 1.0 / maxf(1.0, Rules.num("events.charge_falls", 4.0)))

	func _fill(k: String, by: float) -> void:
		var was := float(charge.get(k, 0.0))
		if was >= 1.0:
			return
		charge[k] = was + by
		if charge[k] < 1.0:
			return
		print("local events: %d: %s is full" % [quest_id, String(markers[k].get("name", k))])
		var all: Array = owner_node.active.gizmos.keys().filter(func(o): return int(owner_node.active.gizmos[o][1]) == int(owner_node.active.gizmos[k][1]))
		var last: bool = all.all(func(o): return float(charge.get(o, 0.0)) >= 1.0)
		for cb in _callbacks() + mastery.values().map(func(m): return m[0]):
			if _type(cb) != FULL:
				continue
			# (with fewer of them than it asks for, all full is enough)
			if mastery.has(int(cb.dwUID)):
				mastery[int(cb.dwUID)][1] = int(cb.get("nNeeded", 1)) if last else int(mastery[int(cb.dwUID)][1]) + 1
			else:
				counts[int(cb.dwUID)] = int(cb.get("nNeeded", 1)) if last else int(counts.get(int(cb.dwUID), 0)) + 1
		_go_on.call_deferred()
