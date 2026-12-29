extends Node
# Barriers no record opens (docs/11 QD4q): shut doors that start disabled, ask for no condition, are in no actor group and
# wear a prefab that shuts the way: the vines at the entrances of Clocheen, 752705:77 (actor 789772), and 42 more in the
# game. The game's server takes them away. core scene.cpp W3p lets each stand, with its props, its breakable twin and the
# fog about it, under the condition "this marker stands" (condition_stands), which the quest progress lifts.
# OURS: one goes, for good, when the quest's present goal lies behind it: no way leads from the hero to the goal, but one
# leads from him to the barrier, and one from the goal to its other side. The walk grid is cut by the minimap's mask, so
# both hold only where the game's map shows ground up to the barrier. One that the quest names is left to the quest.

const Rules = preload("res://viewer/rules.gd")
const HeroWay = preload("res://viewer/hero_way.gd")

const RISE := 4.0        # m, OURS: a way ends beside a barrier when no farther over or under it than this

var play = null          # the prologue
var _wait := 0.0
var _sets := {}          # marker set -> [marker] of its barriers' doors, null while it is read
var _asking := false
var _shut := []          # what the last look found: [quest, phase, the barriers' keys]
var _named := {}         # "quest key" -> whether the quest names that barrier


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


## The markers of a set that core made barriers of: shut doors that stand by a condition of their own.
static func barriers_of(record, set_id: int, storage) -> Array:
	var out := []
	for m in (record.get("tMarkerSet", []) if record is Dictionary else []):
		var base = m.get("ptBase") if m is Dictionary else null
		if base is Array and not base.is_empty() and base[0] is Dictionary and int(base[0].get("eGizmoType", -1)) == 0 \
				and storage.foe_watched(set_id, int(m.get("nID", -1))):
			out.append(int(m.nID))
	return out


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


## The barrier that parts `from` from the goal `to`, and those that stand in the same way: [keys], [] when none does.
## `barriers`: key -> place. `near`: so near to the goal is at it. `beside`: so near to a barrier a way ends before it.
## `wide`: barriers so near to each other shut one way.
static func between(storage, from: Vector3, to: Vector3, barriers: Dictionary, near: float, beside: float, wide: float) -> Array:
	if barriers.is_empty() or not (HeroWay.search(storage, from, to, near, true).path as PackedVector3Array).is_empty():
		return []
	var stand = storage.nav_stand(to, ceili(near))
	if stand == null or absf(stand.z - to.z) > RISE:
		return []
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
	return barriers.keys().filter(func(k): return (barriers[k] as Vector3).distance_to(barriers[best]) <= wide) if best != "" else []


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
	var of := [int(r.quest_id), int(r.current)]
	_asking = Game.run(func(): return between(st, from, to, stand, near, beside, wide),
		func(keys):
			_asking = false
			var found := of + [keys]
			# (twice the same: a way may be missing for a moment)
			if not keys.is_empty() and found == _shut and is_instance_valid(play) and play.runner != null and is_instance_valid(play.runner) and play.runner.current == of[1]:
				_go(keys)
				_shut = []
			else:
				_shut = found)


# The barriers of the sets that stand, read by the worker; true while some are not known.
func _read_sets(r) -> bool:
	var unread := {}
	for k in r.markers:
		var s := int(String(k).get_slice(":", 0))
		if s > 0 and not _sets.has(s):
			unread[s] = true
	if unread.is_empty():
		return false
	var st = Game.storage
	_asking = Game.run(func():
			var got := {}
			for s in unread:
				var text: String = st.record_json(s)
				got[s] = barriers_of(JSON.parse_string(text), s, st) if text.contains("ptDoorGizmoData") else []
			return got, func(got):
				_asking = false
				_sets.merge(got, true))
	return true


# Those that stand now and are not the quest's own: key -> place.
func _standing(r) -> Dictionary:
	var out := {}
	for s in _sets:
		for id in _sets[s]:
			var k := "%d:%d" % [s, id]
			if not r.markers.has(k) or id in play.lifted.get(s, []):
				continue
			var q := "%d %s" % [int(r.quest_id), k]
			if not _named.has(q):
				_named[q] = names(r.phases.values(), s, id, int(r.markers[k].get("sno", -1)))
			if not _named[q]:
				out[k] = r.markers[k].position
	return out


# They go: the breakable twin at the place breaks as by a blow (its own effect and sound), then all that stands by them goes.
func _go(keys: Array) -> void:
	var view = play.view
	var broke := false
	for k in keys:
		var at: Vector3 = play.runner.markers[k].position
		print("quest barriers: %s at %s goes, the goal of phase %d lies behind it (OURS)" % [k, at.snapped(Vector3.ONE * 0.1), play.runner.current])
		if (view.hero as Node3D).position.distance_to(at) < Rules.num("world.quest_door_reach", 40.0):
			broke = _break_twin(view, at) or broke
	if broke:
		await get_tree().create_timer(Rules.num("world.barrier_falls", 1.5)).timeout
	if is_instance_valid(play):
		play.lift(keys)


func _break_twin(view, at: Vector3) -> bool:
	var amb = view.ambient
	if amb == null or not is_instance_valid(amb):
		return false
	var bodies = view.hero.get("bodies")
	if bodies != null and is_instance_valid(bodies):
		for b in bodies.near(at):
			if b.destroyable and (b.at as Vector3).distance_to(at) <= 0.5:
				bodies.wake(b)
				break
	for a in amb.actors:
		if (a.get("destroyable", false) or a.has("breaks")) and not a.get("dead", false) and is_instance_valid(a.get("node")) \
				and (a.node as Node3D).position.distance_to(at) <= 0.5:
			amb.hurt(a, INF)
			return true
	return false
