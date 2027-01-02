extends Node
# The small quests inside the main one. A phase of the quest in play can wait for event 41, "quest X is complete"
# (ScriptEventParamQuest.snoQuest), where X is no step of any chain: a holdout, an ambush, a boss's fight. This node
# (a child of quest_runner.gd's runner) runs those X beside the main quest:
#   - X starts when the main quest's phase waits for it, in the phase its record starts in (quest_chains.gd), or
#     where the hero's quest book has it;
#   - it hears the main quest's events (`posted`) and sees for itself what the runner looks for only on behalf of
#     its own phase: markers reached, clicks, groups fallen, time;
#   - past its end phase it goes into the book as completed and the main quest hears 41 with its number. A quest
#     the book has as completed already, of a chain or not, is told of at once.
#
# Each small quest is a runner of the same script (Side below extends quest_runner.gd), so counting, filters, groups
# (45) and texts are the main quest's own code.
#
# Beyond the runner's events. HYPOTHESES, read from the filters and from how the phases are linked:
#   13  ScriptEventParamTimeInterval.flTimeInterval: every that many seconds of the phase;
#   14  ScriptEventParamGameTime.flTime: the phase has lasted that many seconds;
#   66  ScriptEventParamGameTime.flTime: that many seconds are left of the phase's countdown, 0: it is over. The
#       phases that ask for 66 are those with bit 16 in QuestPhase.dwFlags (66 of the 67 with the bit, in the
#       records of the chains' quests and the small ones). No field with the countdown's length was found: OURS,
#       the rule quests.timed_phase_seconds, or the longest time the phase names if that is longer;
#   51  ScriptEventParamFloatRangeInside.flRange: the hero is within that many metres of the marker, actor or group
#       named, else of the quest's own marker;
#   ScriptEventParamLinkedMarkerInGroup.szGroup: a marker linked to the quest's own (the marker that places the
#       quest, ptMarkerLinks). The markers read do not say which link is of which group: OURS, for "reach a marker"
#       any linked marker whose actor is a trigger will do; for a kill (0) the marker that placed the dead one, or the
#       spawner he came out of, has to be one of the linked; for a use (32) any linked switch (SwitchGizmoData), each
#       once. What the server answers to a use (the trial of 1807947: LightsOut_Continue or LightsOut_End) it does not
#       say either: OURS, it goes back to the uses until every linked switch has been used, then on.
# A filter none of this can judge lets nothing through (the runner alone would let everything): the phase then waits,
# and push() takes it on (the bot's way, or a player's in the tools).
#
# OURS, in place of the game's server (rule quests.side_messages): the script messages (36) a small quest waits for.
#   - In the start phase: after quests.stand_in_seconds; where the phase also names a trigger's marker that stands
#     in the world, once the hero has reached it.
#   - Later: only when no way ahead is one we can see happen, and nothing the phase wants dead lives in the scene, or the
#     phase has counted as many fallen as it counts.
#   Of several ways the one nearest the quest's end is taken, never one that leads back.
# HYPOTHESIS: an end phase (dwFlags 4) is over when all its sets shown to the player (eIndicatorType 2) that we can
# judge have had their events; with none such, when any other set has.

const Rules = preload("res://viewer/rules.gd")
const TriggerShape = preload("res://viewer/trigger_shape.gd")   # how far a trigger reaches (Astaroth's: 20 by 17.5 m, 1008536:6)
const Chains = preload("res://viewer/quest_chains.gd")
const Escort = preload("res://viewer/side_escort.gd")
const Ledger = preload("res://viewer/quest_ledger.gd")

const QUEST_DONE := 41
# events passed on from the main quest; the rest a small quest sees for itself
const PASSED := [0, 10, 11, 18, 36, 45, 46, 49, 50, 72, 73, 89]

signal started(quest: int)
signal phase_changed(quest: int, uid: int, header: String)
signal finished(quest: int)

var main = null          # the main quest's runner
var sides := {}          # quest -> Side
var _reading := {}       # quest -> true while its record is read
var _asked := {}         # quests taken for this main quest


## Runs beside `runner` from now on.
func attach(runner) -> void:
	main = runner
	main.posted.connect(_on_posted)
	main.phase_changed.connect(func(_uid, _head): _look())
	main.finished.connect(_over)
	if main.hero != null and main.hero.has_signal("interacted"):
		main.hero.interacted.connect(_on_used)
	_look()


# The quests a phase of `runner` waits for (event 41) and has not had.
static func wanted(runner) -> Array:
	var out := []
	for cs in runner.phases.get(runner.current, {}).get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			if int(mm.get("eEventType", -1)) != QUEST_DONE or int(runner.counts.get(int(cb.dwUID), 0)) >= int(cb.get("nNeeded", 1)):
				continue
			for f in mm.get("arEventFilters", []):
				for pf in f.get("pMessageFilter", []):
					if pf is Dictionary and pf.has("snoQuest"):
						var id := int(pf.snoQuest.sno) if pf.snoQuest is Dictionary and pf.snoQuest.has("sno") else -1
						if id > 0 and not (id in out):
							out.append(id)
	return out


# The main quest's phase changed: those it waits for run, the others stop (the book keeps where they stood).
func _look() -> void:
	if main == null or not is_instance_valid(main):
		return
	var want := wanted(main)
	for id in sides.keys():
		if not (id in want):
			_drop(id)
	for id in want:
		if Ledger.is_completed(main.book, id):
			_tell.call_deferred(id)
		elif not sides.has(id) and not _reading.has(id):
			_start(id)


func _start(id: int) -> void:
	_reading[id] = true
	var st = main.storage
	var got = await main._on_worker(func():
		for c in Chains.read(st).values():
			if id in c.steps:
				return null   # a chain's quest: played as a main one
		return [JSON.parse_string(st.record_json(id)), st.texts(id)])
	_reading.erase(id)
	if main == null or not is_instance_valid(main) or not (id in wanted(main)) or sides.has(id):
		return
	if got == null or not (got[0] is Dictionary):
		print("side quest: %d is %s: not run beside" % [id, "a chain's" if got == null else "not read"])
		return
	if not main.encounter_wanted.get_connections().is_empty() and not main.markers.values().any(func(m): return int(m.get("sno", -1)) == id and not m.get("to_come", false)):
		var stands := [false]
		main.encounter_wanted.emit(id, main.encounter_place(got[0]), func(): stands[0] = true)
		var until := Time.get_ticks_msec() + 600000
		while not stands[0] and Time.get_ticks_msec() < until:
			await get_tree().process_frame
			if main == null or not is_instance_valid(main) or not (id in wanted(main)):
				return
	if sides.has(id):
		return
	begin(id, got[0], got[1])


## Starts quest `id` of record `record` (read already).
# ScriptEventParamPrefabScopedActorGroup (298 quests; the spawner names it in SpawnerGizmoInstanceData.arPrefabScopedActorGroups): a group
# of the quest's own prefab alone. Its name stands in many sets (0xc61b586a in 60 of the small events'), so the group asked for is
# the one of that name in marker set `ms`, the one the quest's own marker stands in; ms <= 0: not known, any of that name.
# HYPOTHESIS: 47 and 48, which name such groups, are for them what 45 and 46 are for the others (beside the same callbacks).
const SCOPED := {47: 45, 48: 46}
static func scoped(record: Dictionary, ms: int) -> Dictionary:
	if not record.get("arQuestPhases", []).any(func(p): return str(p).contains("gbidPrefabScopedActorGroup")):
		return record
	var r := record.duplicate(true)
	for p in r.arQuestPhases:
		for cs in p.get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				var mm: Dictionary = cb.get("tScriptMessageMap", {})
				for f in mm.get("arEventFilters", []):
					for pf in f.get("pMessageFilter", []):
						if not (pf is Dictionary) or pf.get("gbidPrefabScopedActorGroup") == null:
							continue
						pf["__type"] = "ScriptEventParamActorGroup"
						pf["gbidActorGroup"] = "%s@%d" % [pf.gbidPrefabScopedActorGroup, ms] if ms > 0 else str(pf.gbidPrefabScopedActorGroup)
						pf.erase("gbidPrefabScopedActorGroup")
						mm["eEventType"] = SCOPED.get(int(mm.get("eEventType", -1)), int(mm.get("eEventType", -1)))
	return r


func begin(id: int, record: Dictionary, texts: Dictionary) -> void:
	var own := 0
	for k in main.markers:
		if int(main.markers[k].get("sno", -1)) == id:
			own = int(String(k).get_slice(":", 0))
			break
	record = scoped(record, own)
	var s = _new_side()
	s.name = "quest_%d" % id
	s.owner_node = self
	s.main = main
	s.quest_id = id
	s.quest = record
	s.texts = texts
	s.storage = main.storage
	s.hero = main.hero
	s.book = _book()
	s.markers = main.markers               # the same dictionaries: what changes there changes here
	s.placed_markers = main.placed_markers
	s.companions = main.followers()
	s._set_groups = main._set_groups
	for ph in record.get("arQuestPhases", []):
		s.phases[int(ph.dwUID)] = ph
	s.monster_wanted.connect(func(actor, at, n): main.monster_wanted.emit(actor, at, n))
	s.escort_wanted.connect(func(actor, at, done): main.escort_wanted.emit(actor, at, done))
	s.linked_wanted.connect(func(ms, at, ids): main.linked_wanted.emit(ms, at, ids))
	s.groups_wanted.connect(func(groups, waves):
		main.asks = s
		s.groups_at = Time.get_ticks_msec() if not main.groups_wanted.get_connections().is_empty() else 0
		main.groups_wanted.emit(groups, waves)
		main.asks = null)
	sides[id] = s
	_asked[id] = true
	add_child(s)
	started.emit(id)
	s.begin()


# (quests_beside.gd has its own kind, and the whispers a book of their own)
func _new_side():
	return Side.new()


func _book() -> Dictionary:
	return main.book


func _drop(id: int) -> void:
	var s = sides.get(id)
	sides.erase(id)
	if s != null and is_instance_valid(s):
		s.over()
		s.current = -1
		s.queue_free()


# The main quest is over: what was not completed of its small ones is no longer in the book.
func _over() -> void:
	for id in sides.keys():
		_drop(id)
	for id in _asked:
		if not Ledger.is_completed(main.book, id):
			var act: Array = main.book.get("active", [])
			for i in range(act.size() - 1, -1, -1):
				if int(act[i].get("quest", -1)) == id:
					act.remove_at(i)
	_asked.clear()


# A small quest passed its end phase.
func _done(s) -> void:
	var id: int = s.quest_id
	var fought: bool = s.phases.values().any(func(p): return p.get("arCallbackSets", []).any(func(cs): return cs.get("arCallbacks", []).any(func(cb):
		return int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in [0, 45, 46])))
	_drop(id)
	var hero = main.hero
	var level := int(hero.get("level")) if hero != null and "level" in hero else 1
	var fight = hero.get("combat") if hero != null else null
	var need := int(fight.stats.xp_to_next(level)) if fight != null and fight.get("stats") != null else 0
	var qc: Dictionary = Ledger.complete(main.book, s.quest, id, level, need)
	print("side quest: %d is complete" % id)
	for rw in qc.rewards:
		main._give(rw, level)
	finished.emit(id)
	_open_doors(id)
	_tell.call_deferred(id, fought)


# OURS (the server's script does it): the doors of the set that holds a small quest open when it is done, as the one of the
# Orbei Monastery's sermon hall (788581, marker 33, a door the player may not open himself).
func _open_doors(id: int) -> void:
	var sets := {}
	for k in main.markers:
		if int(main.markers[k].get("sno", -1)) == id:
			sets[String(k).get_slice(":", 0)] = true
	var amb = main.hero.get("ambient") if main.hero != null else null
	if amb == null or not is_instance_valid(amb):
		return
	for k in main.markers:
		if sets.has(String(k).get_slice(":", 0)) and amb.open_door_at(main.markers[k].position):
			print("side quest: %d is done, the door at %s opens" % [id, (main.markers[k].position as Vector3).snapped(Vector3.ONE * 0.1)])


# Event 41 to the main quest and to the small ones. Always deferred: a small quest can end within the main quest's
# own _post, which must first be through with its event.
# `fought`: the small quest was a fight. What the phase it leads the main one to waits for was on the one who fell, as after a
# death of the main quest's own (quest_runner.gd _hand_items; the quicksilver of Valtha, 589390 phase 41 -> 87).
func _tell(id: int, fought := false) -> void:
	if main == null or not is_instance_valid(main):
		return
	for s in sides.values():
		if id in wanted(s):
			s._post(QUEST_DONE, {"quest": id})
	if id in wanted(main):
		var was: int = main.current
		main._post(QUEST_DONE, {"quest": id})
		main.small_told(id, true)
		if fought and main.current >= 0 and (main.current != was or main.item_of_small(id)):
			main._hand_items()


func _on_posted(type: int, params: Dictionary) -> void:
	if not (type in PASSED):
		return
	# the runner also posts its quest's own level area as each phase begins (ours there); here only the real ones
	if type == 50 and not (int(params.get("level_area", -1)) in main.areas_now):
		return
	for s in sides.values():
		if is_instance_valid(s) and s.current >= 0:
			var was: int = s.current
			s._post(type, params)
			if type in FELL and is_instance_valid(s) and s.current >= 0 and s.current != was:
				_hand_to(s)


# A foe's fall led a small quest to a phase that waits for an item (18): the fallen one had it on him, as for the main quest
# (quest_runner.gd _hand_items). OURS; the ichor of the maggots' queen, 810088 phase 9 -> 20. It is told once in the bag, so
# not within the event that led here.
const FELL := [0, 45, 46]
func _hand_to(s) -> void:
	if main.inventory == null or main.items == null:
		return
	s.inventory = main.inventory
	s.items = main.items
	s._hand_items()
	(func():
		if is_instance_valid(s) and s.current >= 0:
			s._items_had()
		if is_instance_valid(main) and main.current >= 0:      # (the main one counts it for its own list)
			main._items_had()).call_deferred()


# The hero used an actor (hero.gd): event 32 for the small quests.
func _on_used(a: Dictionary) -> void:
	await main._storage_free()   # the actor's groups may be read
	if main == null or not is_instance_valid(main) or main.talking or not is_instance_valid(a.get("node")):
		return
	for s in sides.values():
		if is_instance_valid(s) and s.current >= 0:
			s.used(a)


## The talks of small quests with the person at `pos` ([{conv, marker, quest}], as quest_runner.gd _talks_of).
func talks_at(pos: Vector3) -> Array:
	var out := []
	for s in sides.values():
		for w in s.waits():
			if int(w.type) == 11 and w.at != null and (w.at as Vector3).distance_to(pos) <= main.AT_MARKER and not main.talked.has(int(w.conversation)):
				out.append({"conv": int(w.conversation), "marker": String(w.marker), "quest": true})
	return out


## What the small quests wait for now (the bot, the screen): each quest_runner callback not had yet as
## {quest, phase, callback, type, shown, ahead (its set leads on or ends the quest), seen (we can judge it), have, need,
## marker, at (Vector3 or null), actor, groups, conversation}.
func waits() -> Array:
	var out := []
	for s in sides.values():
		out.append_array(s.waits())
	return out


## Takes a small quest's phase on as if its nearest way to the end had been had; the events stood in for, "" if none.
func push(id: int) -> String:
	return sides[id].push() if sides.has(id) else ""


func _process(_dt: float) -> void:
	# where the hero can use or talk to something for a small quest (the runner sets the list anew with its phases)
	if main == null or not is_instance_valid(main) or main.hero == null or not is_instance_valid(main.hero) or not ("talk_spots" in main.hero):
		return
	for s in sides.values():
		for at in s.spots:
			if not (at in main.hero.talk_spots):
				main.hero.talk_spots.append(at)


# ---- one small quest ----

class Side extends "res://viewer/quest_runner.gd":
	const SEEN := [0, 10, 11, 13, 14, 18, 32, 36, 41, 45, 46, 49, 50, 51, 52, 60, 66, 72, 73, 74]
	const REACHES := [52, 60]
	# what _matches can judge; a filter of another kind lets nothing through
	const JUDGED := ["AllowAny", "Item", "Player", "Self", "MarkerHandle", "LevelArea", "World", "Conversation", "Actor",
		"MonsterFamilyArchetypeRarity", "ActorGroup", "EffectGroup", "String", "Quest", "GameTime", "TimeInterval", "FloatRangeEntered", "MonsterRarity"]
	const LINKED := "LinkedMarkerInGroup"
	const INSIDE := "FloatRangeInside"
	const PRE := "ScriptEventParam"

	var owner_node = null
	var main = null
	var spots := []            # where the phase waits for a talk or a use
	const GIZMO_SWITCH := 57         # ActorDefinition.eActorGizmoType of a SwitchGizmoData
	var switches := {}         # the linked markers of switches -> whether the hero has used it
	var links = null           # {at, to}: the quest's own marker and those linked to it; null: not read
	var _in_phase := 0.0
	var _sent := false         # this phase's stand-in messages went out
	var _ends := {}            # phase -> links to the nearest end phase
	const EVERY := 0.2         # ours: s between looks round
	var _gone := 0.0

	func begin() -> void:
		in_turns = true
		_ends = distances(phases)
		_read_links()
		var from: int = Chains.start_phase(quest)
		var st: Dictionary = Ledger.state_of(book, quest_id)
		if phases.has(int(st.get("phase", -1))):
			from = int(st.phase)
		var had: Dictionary = Ledger.counts_of(st)
		print("side quest: %d starts in phase %d" % [quest_id, from])
		_enter(from)
		if current == from and not had.is_empty():
			for k in had:
				counts[int(k)] = maxi(int(counts.get(int(k), 0)), int(had[k]))
			_keep()      # (entering the phase wrote none: a save made before the next event would lose them)
			_post(-1, {})

	# Links to an end phase, by phase.
	static func distances(all: Dictionary) -> Dictionary:
		var out := {}
		for u in all:
			if int(all[u].get("dwFlags", 0)) & Chains.ENDS:
				out[u] = 0
		var more := true
		while more:
			more = false
			for u in all:
				for cs in all[u].get("arCallbackSets", []):
					for l in cs.get("ptLink", []):
						var d := int(out.get(int(l.dwDestinationPhaseUID), 1 << 20)) + 1
						if d < int(out.get(u, 1 << 20)):
							out[u] = d
							more = true
		return out

	# The quest's own marker and the markers linked to it, by the world's marker keys.
	func _read_links() -> void:
		var own := ""
		for k in markers:
			if int(markers[k].get("sno", -1)) == quest_id:
				own = String(k)
				break
		if own == "":
			links = {"at": null, "to": []}
			return
		var set_id := int(own.get_slice(":", 0))
		var nid := int(own.get_slice(":", 1))
		var st = storage
		var ids = await _on_worker(func():
			var r = JSON.parse_string(st.record_json(set_id))
			var out := []
			for m in (r.get("tMarkerSet", []) if r is Dictionary else []):
				if int(m.get("nID", -1)) == nid:
					for l in m.get("ptMarkerLinks", []):
						out.append(int(l.get("nMarkerID", -1)))
			for i in out:
				var actor := int(markers.get("%d:%d" % [set_id, i], {}).get("sno", -1))
				var a = JSON.parse_string(st.record_json(actor)) if actor > 0 else null
				if a is Dictionary and int(a.get("eActorGizmoType", -1)) == GIZMO_SWITCH:
					switches["%d:%d" % [set_id, i]] = false
			return out)
		var keys := []
		for i in ids:
			if markers.has("%d:%d" % [set_id, i]):
				keys.append("%d:%d" % [set_id, i])
		links = {"at": markers[own].position, "to": keys, "own": own}
		_stands()
		print("side quest: %d stands at marker %s, %d of its %d linked markers are in the world" % [quest_id, own, keys.size(), ids.size()])
		_spots()
		_escort_asked()

	func _stands() -> void:
		main.small_stands(quest_id, links.at)

	func _judges(kind: String) -> bool:
		return kind in JUDGED

	func _enter(uid: int) -> void:
		if not phases.has(uid):
			current = -1
			spots = []
			owner_node._done(self)
			return
		current = uid
		_ask_anew(uid)
		counts.clear()
		_in_phase = 0.0
		_sent = false
		_keep()
		_spots()
		var h := header()
		print("side quest: %d phase %d \"%s\"" % [quest_id, uid, h])
		_escort_asked()
		owner_node.phase_changed.emit(quest_id, uid, h)
		if int(phases[uid].get("dwFlags", 0)) & COUNTS_DOWN and int(_ends.get(uid, 99)) == 1:
			(func(): if is_instance_valid(main) and main.current >= 0: main.small_counts_down(quest_id)).call_deferred()
		_post(74, {})
		# where the hero is already (the events tell only of a change): his world and his level areas
		if current == uid and int(main.world) > 0:
			_post(49, {"world": int(main.world)})
		for a in main.areas_now.duplicate():
			if current == uid:
				_post(50, {"level_area": int(a)})
		if current == uid:
			for cb in _callbacks():
				var n := _fallen_links(cb)
				if n > 0 and current == uid:
					print("side quest: %d: %d of the linked foes had fallen before" % [quest_id, n])
					_count(cb, n)
					_keep()
					_post(-1, {})
		if current == uid:
			_fell_before(uid, main._foes_gone)      # (the same for a foe a marker names, as in the main quest)
		if current == uid:
			for id in owner_node.wanted(self):
				if Ledger.is_completed(book, id):
					owner_node._tell.call_deferred(id)

	# Something that goes a way of its own, and the hero with it (side_escort.gd).
	var escort = null
	func _escort_asked() -> void:
		if escort != null and escort.uid != current:
			_escort_over()
		if escort != null or links == null or not links.has("own"):
			return
		var want: Dictionary = Escort.asked(phases[current])
		if want.is_empty():
			return
		escort = Escort.new()
		escort.uid = current
		escort.near = float(quest.get("flParticipationRadius", 0.0))
		if escort.near <= 0.0:
			escort.near = Rules.num("quests.path_ahead", 18.0)
		var e = escort
		var own: String = links.own
		var known := {}
		for k in markers:
			if String(k).get_slice(":", 0) == own.get_slice(":", 0):
				known[k] = markers[k].position
		var st = storage
		var got: Dictionary = await _on_worker(func(): return Escort.read(st, own, want, known))
		if escort != e:
			return
		if got.is_empty():
			print("side quest: %d: actor %d goes along no path, none is linked to %s" % [quest_id, int(want.actor), own])
			return
		e.begin(got, want)
		print("side quest: %d: actor %d goes from %s to \"%s\" at %s (OURS)" % [quest_id, e.actor, e.at.snapped(Vector3.ONE * 0.1), e.names[0], e.points[-1].snapped(Vector3.ONE * 0.1)])
		escort_wanted.emit(e.actor, e.at, func(a):
			if a == null:
				print("side quest: actor %d has nothing to be seen by" % e.actor)
			elif escort == e:
				e.thing = a
			else:
				_gone_from(a))

	func _gone_from(a) -> void:
		var amb = hero.get("ambient") if hero != null and is_instance_valid(hero) else null
		if a is Dictionary and amb != null and is_instance_valid(amb) and amb.has_method("take_out"):
			amb.take_out(a)

	func _escort_over() -> void:
		if escort != null:
			_gone_from(escort.thing)
		escort = null

	func _escort_goes(dt: float) -> void:
		if escort == null or not escort.goes:
			return
		var e = escort
		var t: Dictionary = e.tick(dt, hero.position, markers)
		for k in t.passed:
			var p: Dictionary = e.to_pass[k]
			e.to_pass.erase(k)
			print("side quest: %d: actor %d passes %s" % [quest_id, e.actor, k])
			if not (p.spawners as Array).is_empty():
				linked_wanted.emit(e.set_id, e.place, p.spawners)
			_count(p.cb)
			_keep()
			_post(-1, {})
			if escort != e:
				return
		if t.end:
			print("side quest: %d: actor %d is at the end of its way" % [quest_id, e.actor])
			_count(e.ends)
			_keep()
			_post(-1, {})

	# The linked markers whose foe fell in this world before the phase that counts them began (each marker's foe falls once,
	# so the count could never be had). One that stands there again is not among them.
	func _fallen_links(cb: Dictionary) -> int:
		if links == null or _type(cb) != 0 or not _filters(cb.tScriptMessageMap).any(func(pf): return _kind(pf) == LINKED):
			return 0
		var gone: Dictionary = main._foes_gone
		var n := 0
		for k in links.to:
			if not markers.has(k) or _counted.has(k):
				continue
			var at: Vector3 = markers[k].position
			var actor := int(markers[k].get("sno", -1))
			if gone.get(actor, []).any(func(f): return (f as Vector3).distance_to(at) < main.FOE_STRAYS) \
					and not hero.ambient.actors.any(func(a): return int(a.get("actor", -1)) == actor and not a.get("dead", false) \
					and is_instance_valid(a.get("node")) and (a.get("home", a.node.position) as Vector3).distance_to(at) < main.FOE_STRAYS):
				_counted[k] = true
				n += 1
		return n

	var _counted := {}         # linked markers whose foe's fall has been counted

	func _post(type: int, params: Dictionary) -> void:
		var uid := current
		var before := counts.hash()
		if links != null and not params.has("linked") and (params.get("marker", "") in links.to or params.get("spawner", "") in links.to):
			params = params.merged({"linked": true})
			if type == 0 and _watched is Dictionary and _watched.has(BOSSES) and not _linked_bosses().is_empty():
				return      # (another of the bosses lives)
			if type == 0 and params.get("marker", "") in links.to and _callbacks().any(func(cb): return _type(cb) == 0 and _matches(cb.tScriptMessageMap, params)):
				_counted[params.marker] = true
		super(type, params)
		if current == uid and current >= 0 and counts.hash() != before:
			if type == 0 and _foes_one_by_one(uid):
				_want_monsters.call_deferred(uid)      # the next
			_keep()

	# Where it stands goes into the hero's book; the quest tracked stays the main one.
	func _keep() -> void:
		var tracked := Ledger.tracked_of(book)
		if Ledger.state_of(book, quest_id).is_empty():
			Ledger.assign(book, quest_id, current)
		var needed := {}
		for cb in _callbacks():
			needed[int(cb.dwUID)] = int(cb.get("nNeeded", 1))
		Ledger.set_phase(book, quest_id, current, counts, [], needed)
		book.tracked = tracked

	func _callbacks() -> Array:
		var out := []
		for cs in phases.get(current, {}).get("arCallbackSets", []):
			out.append_array(cs.get("arCallbacks", []))
		return out

	static func _type(cb: Dictionary) -> int:
		return int(cb.get("tScriptMessageMap", {}).get("eEventType", -1))

	static func _filters(mm: Dictionary) -> Array:
		var out := []
		for f in mm.get("arEventFilters", []):
			for pf in f.get("pMessageFilter", []):
				if pf is Dictionary:
					out.append(pf)
		return out

	static func _kind(pf: Dictionary) -> String:
		return String(pf.get("__type", "")).trim_prefix(PRE)

	func _had(cb: Dictionary) -> bool:
		return int(counts.get(int(cb.dwUID), 0)) >= int(cb.get("nNeeded", 1))

	func _matches(mm: Dictionary, params: Dictionary) -> bool:
		if not super(mm, params):
			return false
		var names_one: bool = int(mm.get("eEventType", -1)) in [0, 32, 45, 46, 51, 52, 60]
		for pf in _filters(mm):
			var k := _kind(pf)
			if k == LINKED:
				if not params.get("linked", false):
					return false
			elif k == INSIDE:
				if not params.has("inside"):
					return false
			elif not _judges(k):
				return false
			if pf.has("snoQuest") and _sno(pf.snoQuest) != int(params.get("quest", -2)):
				return false
			# who did it: another than the hero may be asked for (a light led to a marker)
			# (OURS: one who follows him comes along, so where he is she is: the holdout by Neyrelle, 1287286)
			if names_one and pf.has("snoActor") and _sno(pf.snoActor) != int(params.get("actor", -2)) \
					and not (_sno(pf.snoActor) in companions and int(mm.get("eEventType", -1)) in REACHES):
				return false
		return true

	var companions: Array = []      # the actors who follow the hero in the quest it stands beside

	# Whether we could ever see this callback happen.
	func _seen(cb: Dictionary) -> bool:
		var type := _type(cb)
		if escort != null and escort.goes and int(escort.ends.get("dwUID", -1)) == int(cb.dwUID):
			return true
		if not (type in SEEN):
			return false
		var place := false
		var own := type == 51      # measured from the quest's own marker
		for pf in _filters(cb.get("tScriptMessageMap", {})):
			var k := _kind(pf)
			if k == LINKED:
				if type in REACHES and not _triggers().is_empty():
					place = true
				elif type == 0 and links != null and links.to.any(func(l): return not (l in _triggers())):
					pass
				elif type == 32 and not switches.is_empty():
					place = true
				elif type != 51:
					return false
			elif k == INSIDE:
				if type != 51:
					return false
			elif not _judges(k):
				return false
			elif k == "MonsterRarity":
				if type != 0:
					return false   # (only the fallen one's rank is told)
			elif k == "MarkerHandle":
				if type == 0 and not markers.has(_marker_of(cb)):
					return false   # (the kill names the marker that placed the dead, quest_runner.gd _placed_by)
				place = true
				own = false
			elif k == "ActorGroup":
				place = true
				own = false
			elif k == "Actor":
				if type in REACHES and not (_sno(pf.get("snoActor")) in companions):
					return false   # another than the hero is to reach it
				own = false
		if own:
			return links != null and links.at != null
		return place or not (type in REACHES)

	func _triggers() -> Array:
		var out := []
		if links != null:
			for k in links.to:
				if markers.has(k) and String(markers[k].get("name", "")).to_lower().contains("trigger"):
					out.append(k)
		return out

	func _judged(cs: Dictionary) -> bool:
		return cs.get("arCallbacks", []).all(func(cb): return _seen(cb))

	func _set_had(cs: Dictionary) -> bool:
		return cs.get("arCallbacks", []).all(func(cb): return _had(cb))

	func _ended() -> bool:
		if not (int(phases[current].get("dwFlags", 0)) & Chains.ENDS):
			return super()
		var others := false
		var shown := []
		var any := false
		for cs in phases[current].get("arCallbackSets", []):
			if cs.get("arCallbacks", []).all(func(cb): return _type(cb) == 74):
				continue
			others = true
			if not _judged(cs):
				continue
			if cs.arCallbacks.any(func(cb): return int(cb.get("eIndicatorType", -1)) == INDICATOR_AT_MARKER):
				shown.append(cs)
			any = any or _set_had(cs)
		if not others:
			return true
		return any if shown.is_empty() else shown.all(func(cs): return _set_had(cs))

	var _from := Vector3.INF
	var _at := Vector3.INF
	var _at_phase := -1
	var _step := 0.0
	func _process(dt: float) -> void:
		if current >= 0 and escort != null and hero != null and is_instance_valid(hero) and main != null and is_instance_valid(main) and not main.talking:
			_escort_goes(dt)
		if current < 0 or hero == null or not is_instance_valid(hero) or main == null or not is_instance_valid(main) or main.talking or links == null:
			return
		_gone += dt
		if _gone < EVERY:
			return
		dt = _gone
		_gone = 0.0
		_from = _at if _at_phase == current else Vector3.INF      # (as quest_runner.gd: what he went through between two looks)
		_at = hero.position
		_at_phase = current
		_step = TriggerShape.step_most(dt)
		_in_phase += dt
		for step in [_sleepers, _lives, _boss_turns, _time_passes, _reached, _inside]:
			var uid := current
			step.call()
			if current != uid or current < 0:
				return
		if current >= 0:
			_messages()

	func _count(cb: Dictionary, n := 1) -> void:
		counts[int(cb.dwUID)] = int(counts.get(int(cb.dwUID), 0)) + n

	# A boss whose turns the quest waits for (event 36 with his actor: 976891 has two of his "phase transitions", a wave of
	# demons after each, then his defeat). The server tells them by his life. OURS: his life in as many equal parts as
	# there are turns and the defeat; it falls no lower than the part the quest has come to, and reaching it is the turn.
	const TURN := "EVENT_BOSS_PHASE_TRANSITION"
	const BEATEN := "EVENT_BOSS_DEFEATED"
	const LEFT_AREA := 72
	var _bosses = null         # {actor: his turns in the whole quest}; null: not looked for

	func _boss_word(uid: int, word: String, actor: int) -> Dictionary:
		for cs in phases.get(uid, {}).get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				if _type(cb) == 36 and _actor_of(cb) == actor and _filters(cb.tScriptMessageMap).any(func(pf): return String(pf.get("szString", "")) == word):
					return cb
		return {}

	# The words of the boss still to come from `uid` on, without the ways of a hero who left: [turns, whether his defeat].
	func _boss_ahead(uid: int, actor: int) -> Array:
		var seen := {uid: true}
		var line := [uid]
		var turns := 0
		var beaten := false
		while not line.is_empty():
			var u: int = line.pop_front()
			if not _boss_word(u, TURN, actor).is_empty():
				turns += 1
			beaten = beaten or not _boss_word(u, BEATEN, actor).is_empty()
			for cs in phases.get(u, {}).get("arCallbackSets", []):
				if cs.get("arCallbacks", []).any(func(cb): return _type(cb) == LEFT_AREA):
					continue
				for l in cs.get("ptLink", []):
					var to := int(l.dwDestinationPhaseUID)
					if not seen.has(to):
						seen[to] = true
						line.append(to)
		return [turns, beaten]

	func _boss_turns() -> void:
		if _bosses == null:
			_bosses = {}
			for u in phases:
				for cs in phases[u].get("arCallbackSets", []):
					for cb in cs.get("arCallbacks", []):
						var who := _actor_of(cb)
						if _type(cb) == 36 and who > 0 and not _boss_word(u, TURN, who).is_empty() and _boss_word(u, TURN, who) == cb:
							_bosses[who] = int(_bosses.get(who, 0)) + 1
		for actor in _bosses:
			var ahead := _boss_ahead(current, actor)
			var turn := _boss_word(current, TURN, actor)
			var waits_now: bool = not turn.is_empty() or not _boss_word(current, BEATEN, actor).is_empty()
			var parts: int = int(ahead[0]) + (0 if waits_now or (int(ahead[0]) == 0 and not ahead[1]) else 1)
			for a in _standing(actor):
				if hero.ambient.life_of(a) <= 0.0:
					continue
				a["life_floor"] = float(a.life_max) * minf(1.0, float(parts) / float(int(_bosses[actor]) + 1))
				if not turn.is_empty() and not _had(turn) and float(a.life) <= float(a.life_floor) + 0.01:
					print("side quest: %d: a turn of the boss %d at %.0f of his %.0f life (OURS)" % [quest_id, actor, float(a.life), float(a.life_max)])
					counts[int(turn.dwUID)] = int(turn.get("nNeeded", 1))
					_keep()
					_post(-1, {})
					return

	# A foe of a marker whose life a phase looks at (event 8: 895240 phase 123, the Amalgam's down to 25 per cent), though he
	# stands there from the first phase on. OURS (the server's script wakes him: "..._Awaken_Amalgam" leads to that phase): he
	# keeps the peace till a phase with such an event is come to, does not fall below what it asks for, and once it is told
	# and the quest is over he is gone ("..._Amalgam_Fled").
	const LIFE := 8
	var _watched = null        # marker -> [phases whose event 8 names it]; null: not looked for
	var _fled := {}            # marker -> the foe whose event was told

	func _sleepers() -> void:
		if _watched == null:
			_watched = {}
			for u in phases:
				for cs in phases[u].get("arCallbackSets", []):
					for cb in cs.get("arCallbacks", []):
						if _type(cb) == LIFE and _life_key(cb) != "" and not _life_range(cb).is_empty():
							(_watched.get_or_add(_life_key(cb), []) as Array).append(u)
		if _watched.is_empty():
			return
		var ahead := _phases_ahead(current)
		for mk in _watched:
			if mk == BOSSES:
				if _bosses_look(ahead):
					return
				continue
			var foe := _foe_of(mk)
			if foe.is_empty():
				continue
			var sleeps: bool = not (current in _watched[mk]) and _watched[mk].any(func(u): return u in ahead) and not _fled.has(mk)
			if sleeps:
				if not foe.get("peace", false):
					foe["peace"] = true
					foe["side_sleeps"] = quest_id
					print("side quest: %d: %s keeps the peace till phase %s (OURS)" % [quest_id, mk, str(_watched[mk])])
			elif int(foe.get("side_sleeps", -1)) == quest_id:
				foe.erase("side_sleeps")
				foe.erase("peace")
				print("side quest: %d: %s wakes" % [quest_id, mk])
			var whole: float = hero.ambient.life_of(foe)
			if sleeps or whole <= 0.0:
				continue
			for cb in _callbacks():
				if _type(cb) != LIFE or _had(cb) or _marker_of(cb) != mk or _life_range(cb).is_empty():
					continue
				var most: float = whole * _life_range(cb)[1] / 100.0
				foe["life_floor"] = most
				if float(foe.get("life", whole)) <= most + 0.01:
					print("side quest: %d: %s is down to %.0f of his %.0f life" % [quest_id, mk, float(foe.life), whole])
					_fled[mk] = foe
					_count(cb)
					_keep()
					_post(-1, {})
					return

	# The same for "the linked marker of the group BOSS" (1042439: Astaroth and the beast he rides, 75 and 45 per cent, then
	# his fall). The markers read do not say which link is of which group. OURS: the linked who are of a boss's rank. They
	# sleep till the phase that looks at their life, each falls no lower than it asks for, and it is told when all are there.
	# HYPOTHESIS: the fall of the last of them is the group's; each such part told is a message of the main quest too.
	const BOSSES := "the linked bosses"

	func _life_key(cb: Dictionary) -> String:
		if _marker_of(cb) != "":
			return _marker_of(cb)
		return BOSSES if _filters(cb.tScriptMessageMap).any(func(pf): return _kind(pf) == LINKED and String(pf.get("szGroup", "")).to_lower().contains("boss")) else ""

	func _linked_bosses() -> Array:
		if links == null:
			return []
		var amb = hero.get("ambient") if hero != null else null
		if amb == null or not is_instance_valid(amb):
			return []
		var fight = hero.get("combat")
		var rank := func(a): return int(a.get("rarity", 0)) if fight == null else int(fight.monster(int(a.get("actor", -1))).get("rarity", 0))
		return amb.actors.filter(func(a): return _placed_by(a) in links.to and rank.call(a) == RANK_BOSS and not a.get("dead", false) and is_instance_valid(a.get("node")))

	func _bosses_look(ahead: Array) -> bool:
		var foes := _linked_bosses()
		if foes.is_empty():
			return false
		var sleeps: bool = not (current in _watched[BOSSES]) and _watched[BOSSES].any(func(u): return u in ahead)
		for foe in foes:
			if sleeps and not foe.get("peace", false):
				foe["peace"] = true
				foe["side_sleeps"] = quest_id
				print("side quest: %d: %d keeps the peace till phase %s (OURS)" % [quest_id, int(foe.actor), str(_watched[BOSSES])])
			elif not sleeps and int(foe.get("side_sleeps", -1)) == quest_id:
				foe.erase("side_sleeps")
				foe.erase("peace")
				print("side quest: %d: %d wakes" % [quest_id, int(foe.actor)])
		if sleeps:
			return false
		var most := 0.0
		var asks := {}
		for cb in _callbacks():
			if _type(cb) == LIFE and _life_key(cb) == BOSSES and not _had(cb) and not _life_range(cb).is_empty() and float(_life_range(cb)[1]) > most:
				most = float(_life_range(cb)[1])
				asks = cb
		for foe in foes:
			foe["life_floor"] = float(hero.ambient.life_of(foe)) * most / 100.0
		if asks.is_empty() or not foes.all(func(f): return hero.ambient.life_of(f) > 0.0 and float(f.get("life", hero.ambient.life_of(f))) <= float(f.life_floor) + 0.01):
			return false
		print("side quest: %d: the bosses are down to %.0f per cent" % [quest_id, most])
		_count(asks)
		_keep()
		_post(-1, {})
		main.small_told(quest_id)
		return true

	# The life of one told by his group (1228703: the succubus of the ambush, 0xb74b0aca, below 50 and 25 per cent, then her fall;
	# each leads on). As in quest_runner.gd _look_life, and OURS: he falls no lower than the first part still to come, in a later
	# phase too, for one fallen before it is looked at would leave the quest standing.
	func _lives() -> void:
		if _watched == null or Game.busy:
			return
		var uid := current
		for cs in phases[uid].get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				if current == uid and _by_group(cb) and not _had(cb) and allowed(cb):
					_look_life(LIFE, cb, false)
		if current < 0:
			return
		var most := {}      # group -> the highest part still to come, in per cent
		for u in [current] + _phases_ahead(current).filter(func(u): return u != current):
			for cs in phases[u].get("arCallbackSets", []):
				if (cs.get("ptLink", []) as Array).is_empty():
					continue
				for cb in cs.get("arCallbacks", []):
					if _by_group(cb) and not (u == current and _had(cb)) and float(_life_range(cb)[1]) < 100.0:
						var g = _filters(cb.tScriptMessageMap).filter(func(pf): return pf.has("gbidActorGroup"))[0].gbidActorGroup
						most[g] = maxf(most.get(g, 0.0), float(_life_range(cb)[1]))
		var was := _held_up
		_held_up = []
		for g in most:
			for a in group_living(g):
				var whole: float = hero.ambient.life_of(a)
				var floor_of: float = whole * most[g] / 100.0
				if floor_of > 0.0 and float(a.get("life", whole)) >= floor_of:
					a["life_floor"] = floor_of
					_held_up.append(a)
		for a in was:
			if not _held_up.any(func(o): return is_same(o, a)):
				a.erase("life_floor")

	var _held_up := []        # those whose life _lives holds up

	func _by_group(cb: Dictionary) -> bool:
		return _type(cb) == LIFE and not _life_range(cb).is_empty() and _filters(cb.tScriptMessageMap).any(func(pf): return pf.has("gbidActorGroup"))

	func _foe_of(mk: String) -> Dictionary:
		if markers.has(mk):
			for a in _standing(int(markers[mk].get("sno", -1))):
				if _placed_by(a) == mk:
					return a
		return {}

	# The phases that may still come, without the ways of a hero who left.
	func _phases_ahead(uid: int) -> Array:
		var line := [uid]
		var i := 0
		while i < line.size():
			for cs in phases.get(line[i], {}).get("arCallbackSets", []):
				if cs.get("arCallbacks", []).any(func(cb): return _type(cb) == LEFT_AREA):
					continue
				for l in cs.get("ptLink", []):
					if not (int(l.dwDestinationPhaseUID) in line):
						line.append(int(l.dwDestinationPhaseUID))
			i += 1
		line.erase(uid)
		return line

	## The quest is over, done or dropped: nobody sleeps for it any more, and those who fled are gone.
	func over() -> void:
		_escort_over()
		var amb = hero.get("ambient") if hero != null and is_instance_valid(hero) else null
		if amb == null or not is_instance_valid(amb):
			return
		for a in amb.actors:
			if int(a.get("side_sleeps", -1)) == quest_id:
				a.erase("side_sleeps")
				a.erase("peace")
		for a in _held_up:
			a.erase("life_floor")
		_held_up = []
		for mk in _fled:
			var a: Dictionary = _fled[mk]
			a.erase("life_floor")
			if not a.get("dead", false) and is_instance_valid(a.get("node")) and amb.has_method("goes"):
				print("side quest: %d: %s flees (OURS)" % [quest_id, mk])
				amb.goes(a)
		_fled = {}

	# Events 13, 14 and 66 (see the head).
	func _time_passes() -> void:
		var length := -1.0
		var hit := false
		for cb in _callbacks():
			var type := _type(cb)
			if not (type in [13, 14, 66]) or _had(cb):
				continue
			for pf in _filters(cb.tScriptMessageMap):
				if type == 13 and pf.has("flTimeInterval"):
					var n := int(_in_phase / maxf(float(pf.flTimeInterval), 0.1)) - int(counts.get(int(cb.dwUID), 0))
					if n > 0:
						_count(cb, n)
						hit = true
				elif type != 13 and pf.has("flTime"):
					if length < 0.0:
						length = countdown()
					var at := float(pf.flTime) if type == 14 else length - float(pf.flTime)
					if _in_phase >= at:
						_count(cb)
						hit = true
		if hit:
			_keep()
			_post(-1, {})

	func _flat(at: Vector3) -> float:
		return Vector2(hero.position.x - at.x, hero.position.y - at.y).length()

	# Events 52 and 60: the hero within reach of a marker (the runner looks only for its own phase's).
	func _reached() -> void:
		for cb in _callbacks():
			var type := _type(cb)
			if not (type in REACHES) or _had(cb) or not _seen(cb):
				continue
			var tries := []   # [position, name, params]
			var mk := _marker_of(cb)
			if markers.has(mk):
				tries.append([markers[mk], {"marker": mk}])
			if _filters(cb.tScriptMessageMap).any(func(pf): return _kind(pf) == LINKED):
				for k in _triggers():
					tries.append([markers[k], {"marker": k, "linked": true}])
			if _names_group(cb):
				for pm in placed_markers:
					tries.append([pm, {"groups": pm.get("groups", [])}])
			for t in tries:
				if TriggerShape.passed(t[0], _from, hero.position, _step, REACH) and _matches(cb.tScriptMessageMap, t[1]):
					# (once a phase for each callback: standing there is no second time)
					_count(cb)
					_keep()
					_post(-1, {})
					return

	# Event 51: the hero within flRange of what is named.
	func _inside() -> void:
		for cb in _callbacks():
			if _type(cb) != 51 or _had(cb) or not _seen(cb):
				continue
			var range_m := 0.0
			for pf in _filters(cb.tScriptMessageMap):
				range_m = maxf(range_m, float(pf.get("flRange", 0.0)))
			if _places(cb).any(func(at): return _flat(at) <= range_m):
				_count(cb)
				_keep()
				_post(-1, {})
				return

	# Where a callback's marker, actor or group stands; the quest's own marker for a linked one or none named.
	func _places(cb: Dictionary) -> Array:
		var mk := _marker_of(cb)
		if mk != "":
			return [markers[mk].position] if markers.has(mk) else []
		var actor := _actor_of(cb)
		if actor > 0:
			return _standing(actor).map(func(a): return (a.node as Node3D).position)
		for pf in _filters(cb.tScriptMessageMap):
			if pf.has("gbidActorGroup"):
				return group_living(pf.gbidActorGroup).map(func(a): return (a.node as Node3D).position)
		if _by_switch(cb):
			return switches_left()
		if _type(cb) in REACHES:
			return _triggers().map(func(k): return markers[k].position)
		return [links.at] if links != null and links.at != null else []

	func _standing(actor: int) -> Array:
		var amb = hero.get("ambient") if hero != null else null
		if amb == null or not is_instance_valid(amb):
			return []
		return amb.actors.filter(func(a): return int(a.get("actor", -1)) == actor and not a.get("dead", false) and is_instance_valid(a.get("node")))

	## The hero used an actor: event 32.
	func used(a: Dictionary) -> void:
		var pos: Vector3 = (a.node as Node3D).position
		for cb in _callbacks():
			if _type(cb) != 32 or _had(cb):
				continue
			var mk := _marker_of(cb)
			var near: bool = markers.has(mk) and (markers[mk].position as Vector3).distance_to(pos) <= AT_MARKER
			var params := {"actor": int(a.get("actor", -1)), "marker": mk if near else ""}
			if _names_group(cb):
				params["groups"] = _groups_of(a)
			var at_switch := ""
			for k in switches:
				if not switches[k] and int(markers[k].get("sno", -1)) == int(params.actor) and (markers[k].position as Vector3).distance_to(pos) <= AT_MARKER:
					at_switch = k
					params["linked"] = true
					params["marker"] = k
			if _matches(cb.tScriptMessageMap, params):
				if at_switch != "":
					switches[at_switch] = true
				print("side quest: %d: the player used actor %d%s" % [quest_id, int(params.actor),
						" (%d of %d linked switches)" % [switches.values().count(true), switches.size()] if at_switch != "" else ""])
				_post(32, params)
				return

	func _spots() -> void:
		spots = []
		for cb in _callbacks():
			if not (_type(cb) in [11, 32]):
				continue
			var mk := _marker_of(cb)
			if markers.has(mk):
				spots.append(markers[mk].position)
			if _by_switch(cb):
				spots.append_array(switches_left())
			if _type(cb) == 32 and _actor_of(cb) > 0:
				for k in markers:
					if int(markers[k].get("sno", -1)) == _actor_of(cb):
						spots.append(markers[k].position)

	static func _by_switch(cb: Dictionary) -> bool:
		return _type(cb) == 32 and _filters(cb.tScriptMessageMap).any(func(pf): return _kind(pf) == LINKED)

	# Where the linked switches stand that he has not used yet, while the phase waits for one.
	func switches_left() -> Array:
		if current < 0 or not _callbacks().any(func(cb): return _by_switch(cb) and not _had(cb)):
			return []
		return switches.keys().filter(func(k): return not switches[k] and markers.has(k)).map(func(k): return markers[k].position)

	# The way back to the uses, while a linked switch is left that he has not used; {} if none.
	func _back() -> Dictionary:
		if switches.values().count(true) == 0 or switches.values().count(false) == 0:
			return {}
		for cs in phases[current].get("arCallbackSets", []):
			for l in cs.get("ptLink", []):
				for to in phases.get(int(l.dwDestinationPhaseUID), {}).get("arCallbackSets", []):
					if to.get("arCallbacks", []).any(_by_switch):
						return cs
		return {}

	# The set to go on by: the linked one whose phase is nearest the end, and nearer than this one; {} if none.
	func _ahead() -> Dictionary:
		var best := {}
		var best_d := int(_ends.get(current, 1 << 20))
		for cs in phases[current].get("arCallbackSets", []):
			for l in cs.get("ptLink", []):
				var d := int(_ends.get(int(l.dwDestinationPhaseUID), 1 << 20))
				if d < best_d:
					best_d = d
					best = cs
		return best

	# The server's script messages, stood in for (see the head).
	var _turn_asked := false      # the worker's turn is waited for (see _messages)
	var groups_at := 0            # when foes were asked for that are not put down yet (ms); 0: none. The prologue tells

	func groups_placed() -> void:
		groups_at = 0

	func _messages() -> void:
		if _sent or _in_phase < STAND_IN or _turn_asked:
			return
		if not Game.worker_free():
			# It is asked for, a frame at a time: looked at five times a second only, the worker was never seen free while the
			# world was being read, and the witch Valtha's fight (1032731) did not begin.
			_turn_asked = true
			await main._storage_free()
			_turn_asked = false
			if _sent or _in_phase < STAND_IN or current < 0 or not is_instance_valid(main) or main.talking or hero == null or not is_instance_valid(hero):
				return
		var ph: Dictionary = phases[current]
		var flags := int(ph.get("dwFlags", 0))
		_want_monsters(current)
		if not Rules.flag("quests.side_messages", true):
			_sent = true
			return
		var sets := []
		if flags & Chains.ENDS:
			sets = ph.get("arCallbackSets", [])
		else:
			var cs := _back()
			if cs.is_empty():
				cs = _ahead()
			if not cs.is_empty():
				sets = [cs]
		var asks: Array = sets.filter(func(cs): return cs.arCallbacks.any(func(cb): return _type(cb) == 36 and not _had(cb)))
		if asks.is_empty():
			_sent = true
			return
		if flags & Chains.STARTS:
			for cb in _callbacks():   # a trigger's marker in the world: the messages wait for the hero there
				if _type(cb) in REACHES and markers.has(_marker_of(cb)) and _seen(cb) and not _had(cb):
					return
		else:
			for cs in ph.get("arCallbackSets", []):
				if not (cs.get("ptLink", []) as Array).is_empty() and _leads_ahead(cs) and _judged(cs) \
						and not cs.arCallbacks.any(func(cb): return _type(cb) == 36):
					return   # there is a way the player can take himself
			if not _counted_out() and _something_lives():
				return
			# (the ambush of 1903544 was told as over while its foes were being read)
			if groups_at > 0 and Time.get_ticks_msec() - groups_at < Rules.num("quests.side_spawn_wait", 40.0) * 1000.0:
				return
		_sent = true
		var uid := current
		for cs in asks:
			for cb in cs.arCallbacks:
				if _type(cb) != 36 or _had(cb):
					continue
				for pf in _filters(cb.tScriptMessageMap):
					if String(pf.get("szString", "")) != "" and current == uid:
						print("side quest: %d: the message \"%s\" stood in for" % [quest_id, String(pf.szString)])
						counts[int(cb.dwUID)] = int(cb.get("nNeeded", 1))   # all it needs at once
		if current == uid:
			_keep()
			_post(-1, {})

	func _leads_ahead(cs: Dictionary) -> bool:
		return cs.get("ptLink", []).any(func(l): return int(_ends.get(int(l.dwDestinationPhaseUID), 1 << 20)) < int(_ends.get(current, 1 << 20)))

	# Whether the phase counted the fallen of its group as far as it counts: in sets that lead nowhere, for the script (2532343
	# phase 164: 20, 35 and 80, while one of its spawners puts out foes without end). OURS: its message comes then, whoever
	# still lives; the phase after asks for the fall of those.
	func _counted_out() -> bool:
		var counted := false
		for cs in phases[current].get("arCallbackSets", []):
			if not (cs.get("ptLink", []) as Array).is_empty():
				continue
			for cb in cs.get("arCallbacks", []):
				if _type(cb) != 0 or int(cb.get("nNeeded", 1)) < 2 or not _filters(cb.tScriptMessageMap).any(func(pf): return pf.has("gbidActorGroup")):
					continue
				if not _had(cb):
					return false
				counted = true
		return counted

	# Whether something the phase wants dead (events 0, 45 and 46) lives in the scene.
	func _something_lives() -> bool:
		for cb in _callbacks():
			if _type(cb) == LIFE and not _had(cb) and not _foe_of(_marker_of(cb)).is_empty():
				return true
			if not (_type(cb) == 0 or _type(cb) in GROUP_FELL or _type(cb) == 36 and _actor_of(cb) > 0):
				continue
			if _actor_of(cb) > 0 and not _standing(_actor_of(cb)).is_empty():
				return true
			for pf in _filters(cb.tScriptMessageMap):
				if pf.has("gbidActorGroup") and group_living(pf.gbidActorGroup).any(func(a): return not a.has("side_sleeps")):
					return true
		return false

	func waits() -> Array:
		var out := []
		if current < 0:
			return out
		for cs in phases[current].get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				if _had(cb):
					continue
				var places := _places(cb)
				var w := {"quest": quest_id, "phase": current, "callback": int(cb.dwUID), "type": _type(cb),
					"shown": int(cb.get("eIndicatorType", -1)) == INDICATOR_AT_MARKER,
					"ahead": _leads_ahead(cs) or (int(phases[current].get("dwFlags", 0)) & Chains.ENDS) != 0,
					"seen": _seen(cb), "have": int(counts.get(int(cb.dwUID), 0)), "need": int(cb.get("nNeeded", 1)),
					"marker": _marker_of(cb), "at": places[0] if not places.is_empty() else null, "actor": _actor_of(cb),
					"groups": [], "conversation": -1}
				for pf in _filters(cb.tScriptMessageMap):
					if pf.has("gbidActorGroup"):
						w.groups.append(pf.gbidActorGroup)
					if pf.has("snoConversation"):
						w.conversation = _sno(pf.snoConversation)
				out.append(w)
		return out

	func push() -> String:
		if current < 0:
			return ""
		var names := []
		var cs := _ahead()
		if cs.is_empty():
			if int(phases[current].get("dwFlags", 0)) & Chains.ENDS:
				names = _callbacks().filter(func(cb): return not _had(cb)).map(func(cb): return _type(cb))
				print("side quest: %d ended by push, stood in for %s" % [quest_id, names])
				_enter(-1)
			return ", ".join(names.map(func(t): return str(t)))
		for cb in cs.arCallbacks:
			if not _had(cb):
				names.append(_type(cb))
				counts[int(cb.dwUID)] = int(cb.get("nNeeded", 1))
		print("side quest: %d phase %d pushed on, stood in for %s" % [quest_id, current, names])
		_post(-1, {})
		return ", ".join(names.map(func(t): return str(t)))
