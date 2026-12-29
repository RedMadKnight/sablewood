extends Node
# Barriers no record opens by a condition (docs/11 QD4q): shut doors that start disabled, ask for nothing, are in no actor
# group and wear a prefab: the vines round Clocheen (actor 789772), 43 markers in the game. core scene.cpp W3p lets each
# stand, with the fog its marker is linked to, under the condition "this marker stands" (condition_stands), which the quest
# progress lifts, for good. Two things lift one:
# - a marker linked to it that the quest waits for (Arlo, 752705:49, is linked to all six barriers of Clocheen). HYPOTHESIS:
#   they go once the phase that waits for that marker (the talk with him, phase 150) is over;
# - OURS, where nothing is linked to it (533376:398, linked to its own fog): the quest's present goal lies behind it: no way
#   leads from the hero to the goal, but one leads from him to the barrier, and one from the goal to its other side. The walk
#   grid is cut by the minimap's mask, so both hold only where the game's map shows ground up to the barrier.
# One the quest names is left to the quest. The breakable at the place (the roots, 789774) stays for the hero to break; its
# prefab goes with it (`fell`).

const Rules = preload("res://viewer/rules.gd")
const HeroWay = preload("res://viewer/hero_way.gd")

const DOOR := 0          # eGizmoType
const CONTAINER := 23
const RISE := 4.0        # m, OURS: a way ends beside a barrier when no farther over or under it than this

var play = null          # the prologue
var _wait := 0.0
var _sets := {}          # marker set -> barriers_of
var _marks := {}         # marker set -> its markers that may matter: doors, breakables, those with links
var _told := {}          # marker set -> how many of them stood by a condition of their own when `_sets` was made
var _asking := false
var _shut := []          # what the last look found: [quest, phase, the barriers' keys]
var _phase := []         # [quest, phase] when last looked
var _named := {}         # "quest key" -> whether the quest names that barrier


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


## The barriers of a set: {"doors": {marker: what it goes with (a number, the same for those that go together)},
## "openers": {marker linked to doors: [those doors]}, "roots": [breakables that stand by a condition of their own]}.
## Together go those a marker is linked to, itself among them, and those of one group (unk_c339f69).
static func barriers_of(record, set_id: int, storage) -> Dictionary:
	var out := {"doors": {}, "openers": {}, "roots": []}
	var marks: Array = record.get("tMarkerSet", []) if record is Dictionary else []
	var group := {}
	for m in marks:
		var base = m.get("ptBase") if m is Dictionary else null
		if not (base is Array) or base.is_empty() or not (base[0] is Dictionary):
			continue
		var id := int(m.get("nID", -1))
		var kind := int(base[0].get("eGizmoType", -1))
		if (kind == DOOR or kind == CONTAINER) and storage.foe_watched(set_id, id):
			if kind == CONTAINER:
				out.roots.append(id)
				continue
			out.doors[id] = id
			var g := int(m.get("unk_c339f69", -1))
			if g >= 0:
				(group.get_or_add(g, []) as Array).append(id)
	for g in group:
		_join(out.doors, group[g])
	for m in marks:
		var links = m.get("ptMarkerLinks") if m is Dictionary else null
		if not (links is Array) or out.doors.is_empty():
			continue
		var id := int(m.get("nID", -1))
		var to: Array = links.map(func(l): return int(l.get("nMarkerID", -1)) if l is Dictionary else -1).filter(func(l): return out.doors.has(l))
		if to.is_empty():
			continue
		if not out.doors.has(id):
			out.openers[id] = to
		_join(out.doors, to + ([id] if out.doors.has(id) else []))
	return out


static func _join(doors: Dictionary, ids: Array) -> void:
	for id in ids:
		var was: int = doors[id]
		for k in doors:
			if doors[k] == was:
				doors[k] = doors[ids[0]]


## Whether a phase is over by an event that names the marker: one of the callbacks of the sets that lead on.
static func waited_for(phase, set_id: int, id: int) -> bool:
	for cs in (phase.get("arCallbackSets", []) if phase is Dictionary else []):
		if cs is Dictionary and cs.get("ptLink") is Array and not cs.ptLink.is_empty() and names(cs.get("arCallbacks"), set_id, id, -1):
			return true
	return false


## Whether a record names the marker `id` of `set_id`, or its actor.
static func names(v, set_id: int, id: int, actor: int) -> bool:
	if v is Array:
		return v.any(func(x): return names(x, set_id, id, actor))
	if not (v is Dictionary):
		return false
	if v.get("snoMarkerSet") is Dictionary and _sno(v.snoMarkerSet) == set_id and int(v.get("nID", -1)) == id:
		return true
	if v.get("snoActor") is Dictionary and actor > 0 and _sno(v.snoActor) == actor:
		return true
	return v.values().any(func(x): return names(x, set_id, id, actor))


## The barrier that parts `from` from the goal `to`: its key, "" when none does.
## `barriers`: key -> place. `near`: so near to the goal is at it. `beside`: so near to a barrier a way ends before it.
static func between(storage, from: Vector3, to: Vector3, barriers: Dictionary, near: float, beside: float) -> String:
	if barriers.is_empty() or not (HeroWay.search(storage, from, to, near, true).path as PackedVector3Array).is_empty():
		return ""
	var stand = storage.nav_stand(to, ceili(near))
	if stand == null or absf(stand.z - to.z) > RISE:
		return ""
	var best := ""
	var best_way := INF
	for k in barriers:
		var way := 0.0
		for p: Vector3 in [stand, from]:
			var path: PackedVector3Array = HeroWay.search(storage, p, barriers[k], beside, true).path
			if path.is_empty() or absf(path[-1].z - barriers[k].z) > RISE:
				way = INF
				break
			for i in range(1, path.size()):
				way += path[i].distance_to(path[i - 1])
		if way < best_way:
			best_way = way
			best = k
	return best


## `key` and those that go with it: of its unit, and those standing so near (`wide`) that they shut the same way.
static func together(key: String, barriers: Dictionary, sets: Dictionary, wide: float) -> Array:
	var unit := func(k: String): return [k.get_slice(":", 0), sets[int(k.get_slice(":", 0))].doors[int(k.get_slice(":", 1))]]
	return barriers.keys().filter(func(k): return unit.call(k) == unit.call(key) or (barriers[k] as Vector3).distance_to(barriers[key]) <= wide)


func _process(dt: float) -> void:
	_wait -= dt
	if _wait > 0.0 or _asking or play == null or not is_instance_valid(play) or not Rules.flag("world.barriers_go", true):
		return
	_wait = Rules.num("world.barrier_look_every", 2.0)
	var view = play.view
	var r = play.runner if view != null and is_instance_valid(view) else null
	if r == null or not is_instance_valid(r) or play._changing or view.hero == null or not is_instance_valid(view.hero) or not Game.worker_free():
		return
	if _read_sets(r):
		return
	var of := [int(r.quest_id), int(r.current)]
	_opened_by(r, of)
	# the walk grid as the phase wants it: none is being made
	if view._grid_blockers or view._grid_making or view._grid_job or view._grid_stale:
		_shut = []
		return
	var to: Vector3 = r.target
	if to == Vector3.INF or (int(r.target_world) > 0 and int(r.target_world) != int(r.world)):
		return
	var stand := _standing(r)
	if stand.is_empty():
		return
	var from: Vector3 = view.hero.position
	var st = Game.storage
	var near := Rules.num("world.barrier_goal_near", 3.0)
	var beside := Rules.num("world.barrier_beside", 8.0)
	var wide := Rules.num("world.barrier_wide", 6.0)
	_asking = Game.run(func(): return between(st, from, to, stand, near, beside),
		func(key):
			_asking = false
			var keys: Array = together(key, stand, _sets, wide) if key != "" else []
			var found := of + [keys]
			# (twice the same: a way may be missing for a moment)
			if not keys.is_empty() and found == _shut and is_instance_valid(play) and play.runner != null and is_instance_valid(play.runner) and play.runner.current == of[1]:
				_go(keys)
				_shut = []
			else:
				_shut = found)


# Of a set's record the markers barriers_of looks at.
static func marks_of(record) -> Array:
	return (record.get("tMarkerSet", []) if record is Dictionary else []).filter(func(m):
		if not (m is Dictionary):
			return false
		var base = m.get("ptBase")
		return (m.get("ptMarkerLinks") is Array and not m.ptMarkerLinks.is_empty()) \
			or (base is Array and not base.is_empty() and base[0] is Dictionary and int(base[0].get("eGizmoType", -1)) in [DOOR, CONTAINER]))


# The barriers of the sets that stand, read by the worker; true while some are not known. A layer may be laid out after its
# markers are known: only then do they stand by a condition, so that is asked each time.
func _read_sets(r) -> bool:
	var unread := {}
	for k in r.markers:
		var s := int(String(k).get_slice(":", 0))
		if s > 0 and not _marks.has(s):
			unread[s] = true
	var st = Game.storage
	if not unread.is_empty():
		_asking = Game.run(func():
				var got := {}
				for s in unread:
					var text: String = st.record_json(s)
					got[s] = marks_of(JSON.parse_string(text)) if text.contains("ptDoorGizmoData") or text.contains("\"eGizmoType\": %d" % CONTAINER) else []
				return got, func(got):
					_asking = false
					_marks.merge(got, true))
		return true
	for s in _marks:
		if _marks[s].is_empty():
			continue
		var n: int = _marks[s].filter(func(m): return st.foe_watched(s, int(m.get("nID", -1)))).size()
		if n != int(_told.get(s, 0)):
			_told[s] = n
			_sets[s] = barriers_of({"tMarkerSet": _marks[s]}, s, st)
	return false


# Those that stand now and are not the quest's own: key -> place.
func _standing(r) -> Dictionary:
	var out := {}
	for s in _sets:
		for id in _sets[s].doors:
			var k := "%d:%d" % [s, id]
			if not r.markers.has(k) or id in play.lifted.get(s, []):
				continue
			var q := "%d %s" % [int(r.quest_id), k]
			if not _named.has(q):
				_named[q] = names(r.phases.values(), s, id, int(r.markers[k].get("sno", -1)))
			if not _named[q]:
				out[k] = r.markers[k].position
	return out


# The phase before is over: what it waited for may open barriers.
func _opened_by(r, of: Array) -> void:
	var was := _phase
	_phase = of
	if was.is_empty() or was[0] != of[0] or was[1] == of[1]:
		return
	var stand := _standing(r)
	var keys := {}
	for s in _sets:
		for id in _sets[s].openers:
			if waited_for(r.phases.get(was[1]), s, id):
				for d in _sets[s].openers[id]:
					if stand.has("%d:%d" % [s, d]):
						keys["%d:%d" % [s, d]] = true
	if not keys.is_empty():
		print("quest barriers: the phase %d is over, what %s goes with it" % [was[1], keys.keys()])
		play.lift(keys.keys())


func _go(keys: Array) -> void:
	print("quest barriers: %s go, the goal of phase %d lies behind them (OURS)" % [keys, play.runner.current])
	play.lift(keys)


## A thing at a marker was broken: when its prefab stands by it, both go for good, once its pieces have fallen.
func fell(set_id: int, id: int) -> void:
	if not _sets.has(set_id) or not (id in _sets[set_id].roots):
		return
	await get_tree().create_timer(Rules.num("world.barrier_falls", 1.5)).timeout
	if is_instance_valid(play):
		play.lift(["%d:%d" % [set_id, id]])
