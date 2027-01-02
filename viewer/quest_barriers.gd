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
# The door of a boss's hall too (docs/09 W6v2): the server stands it where a marker of spawn type OpenWorld_Boss_DoorClicky lies,
# linked to a start location within. OURS (world.boss_doors): it opens, for good, when the present goal is walked to from that
# start, not from where the hero is, and he can come up to it. The records name no moment; so it is the phase that asks for it.
# One the quest names is left to the quest. The breakable at the place (the roots, 789774) stays for the hero to break; its
# prefab goes with it (`fell`).
# The bodies without a picture too (docs/09 W3q), OURS (world.props_go): one the server put in the way goes as a barrier does,
# where the present goal lies behind it, and only it: most of them bound a place for good.
# The minimap's mask too (docs/09 W6s6), OURS (world.mask_yields): where the map alone parts the hero from the goal, over a short
# stretch it leaves dark, the ground along the least dark way is open from then on.

const Rules = preload("res://viewer/rules.gd")
const HeroWay = preload("res://viewer/hero_way.gd")

const DOOR := 0          # eGizmoType
const CONTAINER := 23
const SWITCH := 57
const PROP := 4          # eActorType of what the game's server puts there: a body without a picture (docs/09 W3q)
const BOSS_DOOR := 0xc2cb6202    # gbidSpawnLocType "OpenWorld_Boss_DoorClicky"
const START := 20        # eGizmoType of a start location
const RISE := 4.0        # m, OURS: a way ends beside a barrier when no farther over or under it than this

const DARK_COST := 40.0  # OURS: a step over ground the map leaves dark is as dear as so many more (as far_way.gd)
const COLUMN := 0.5      # m, the walk grid's step
const LEAP := 20.0       # m, OURS: he who is so far from where he was at the last look did not walk there

var play = null          # the prologue
var _wait := 0.0
var _sets := {}          # marker set -> barriers_of
var _marks := {}         # marker set -> its markers that may matter: doors, breakables, those with links
var _halls := {}         # marker set -> boss_doors_of
var _told := {}          # marker set -> how many of them stood by a condition of their own when `_sets` was made
var _asking := false
var _shut := []          # what the last look found: [quest, phase, the barriers' keys]
var _phase := []         # [quest, phase] in the last frame
var _over := []          # those over since the last look, as _phase
var _queued := false     # waits for the worker's turn
var _seen := []          # the look that ended for good: [quest, phase, goal, the grid's version]; the same is not looked at again
var _seen_from := Vector3.INF
var _named := {}         # "quest key" -> whether the quest names that barrier


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


## The barriers of a set: {"doors": {marker: what it goes with (a number, the same for those that go together)},
## "openers": {marker linked to doors: [those doors]}, "roots": [breakables that stand by a condition of their own],
## "props": {marker of a body without a picture: body_at}, "switches": {switch: [the props its marker is linked to]},
## "groups": {switch: the actor groups its marker is in}}.
## Together go those a marker is linked to, itself among them, and those of one group (unk_c339f69).
static func barriers_of(record, set_id: int, storage) -> Dictionary:
	var out := {"doors": {}, "openers": {}, "roots": [], "props": {}, "switches": {}, "groups": {}}
	var marks: Array = record.get("tMarkerSet", []) if record is Dictionary else []
	var group := {}
	for m in marks:
		var base = m.get("ptBase") if m is Dictionary else null
		if not (base is Array) or base.is_empty() or not (base[0] is Dictionary):
			continue
		var id := int(m.get("nID", -1))
		var kind := int(base[0].get("eGizmoType", -1))
		if int(base[0].get("eActorType", -1)) == PROP and storage.foe_watched(set_id, id):
			out.props[id] = body_at(m)
		elif (kind == DOOR or kind == CONTAINER) and storage.foe_watched(set_id, id):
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
		if not (links is Array) or out.doors.is_empty() and out.props.is_empty():
			continue
		var id := int(m.get("nID", -1))
		var of = m.ptBase[0] if m.get("ptBase") is Array and not m.ptBase.is_empty() else null
		if of is Dictionary and int(of.get("eGizmoType", -1)) == SWITCH:
			var shut: Array = links.map(func(l): return int(l.get("nMarkerID", -1)) if l is Dictionary else -1).filter(func(l): return out.props.has(l))
			if not shut.is_empty():
				out.switches[id] = shut
				var named := []
				for sd in (of.get("ptServerData", []) if of.get("ptServerData") is Array else []):
					named += sd.get("arActorGroups", []) if sd is Dictionary and sd.get("arActorGroups") is Array else []
				out.groups[id] = named
		var to: Array = links.map(func(l): return int(l.get("nMarkerID", -1)) if l is Dictionary else -1).filter(func(l): return out.doors.has(l))
		if to.is_empty():
			continue
		if not out.doors.has(id):
			out.openers[id] = to
		_join(out.doors, to + ([id] if out.doors.has(id) else []))
	return out


## The doors of the bosses' halls of a set: marker -> {"start": the start's marker within, "far": m between the two}.
static func boss_doors_of(record) -> Dictionary:
	var out := {}
	var marks: Array = record.get("tMarkerSet", []) if record is Dictionary else []
	var place := func(m) -> Vector3:
		var p: Array = m.transform.wp
		return Vector3(p[0], p[1], p[2])
	for m in marks:
		var base = m.get("ptBase") if m is Dictionary else null
		if not (base is Array) or base.is_empty() or not (base[0] is Dictionary) or not (m.get("ptMarkerLinks") is Array) or not is_boss_door(base[0]):
			continue
		var to: Array = m.ptMarkerLinks.map(func(l): return int(l.get("nMarkerID", -1)) if l is Dictionary else -1)
		for o in marks:
			var b = o.get("ptBase") if o is Dictionary and int(o.get("nID", -1)) in to else null
			if b is Array and not b.is_empty() and b[0] is Dictionary and int(b[0].get("eGizmoType", -1)) == START:
				out[int(m.nID)] = {"start": int(o.nID), "far": place.call(m).distance_to(place.call(o))}
				break
	return out


static func is_boss_door(base: Dictionary) -> bool:
	var kind = base.get("gbidSpawnLocType")
	return kind != null and (String(kind).hex_to_int() if kind is String else int(kind)) == BOSS_DOOR


## The boss's door that lets one from `from` in, or out, to the goal `to`: its key, "" when none does or a way leads there anyhow.
## `doors`: key -> {"at": its start within, "far"}. `near`, `beside` as in between().
static func door_in(storage, from: Vector3, to: Vector3, doors: Dictionary, near: float, beside: float) -> String:
	if doors.is_empty() or not (HeroWay.search(storage, from, to, near, true).path as PackedVector3Array).is_empty():
		return ""
	var best := ""
	var best_far := INF
	for k in doors:
		var d: Dictionary = doors[k]
		# in by it; or out, when he stands in the hall and the goal is outside (Caldeum's palace after Duriel)
		for ends: Array in [[from, to], [to, from]]:
			var on: PackedVector3Array = HeroWay.search(storage, d.at, ends[1], near, true).path
			if on.is_empty():
				continue
			var up: PackedVector3Array = HeroWay.search(storage, ends[0], d.at, beside + d.far, true).path
			if not up.is_empty() and absf(up[-1].z - d.at.z) <= RISE and on[0].distance_to(on[-1]) < best_far:
				best_far = on[0].distance_to(on[-1])
				best = k
	return best


## The dark stretch by which the map alone parts `from` from the goal `to`: the places on it that the mask closes, none when a
## way leads there anyhow, when none does over the dark either, when it is longer than `most` m, or ends on another floor.
## A goal that lies in the dark itself (Travincal's court, 1478574 phase 136: 35 m) may lie farther in, world.mask_yield_goal_most.
static func dark_between(storage, from: Vector3, to: Vector3, near: float, most: float) -> PackedVector3Array:
	if not storage.has_method("nav_dark") or not (HeroWay.search(storage, from, to, near, true).path as PackedVector3Array).is_empty():
		return PackedVector3Array()
	var r: Dictionary = storage.nav_dark(from, to, near, DARK_COST)
	var way: PackedVector3Array = r.path
	var dark: PackedVector3Array = r.dark
	if most > 0.0 and way.size() > 1 and in_dark(dark, way[-1]):
		most = maxf(most, Rules.num("world.mask_yield_goal_most", 40.0) if most >= Rules.num("world.mask_yield_most", 16.0) else most)
	if way.size() < 2 or absf(way[0].z - from.z) > HeroWay.START_RISE or absf(way[-1].z - to.z) > RISE or dark.size() * COLUMN > most:
		return PackedVector3Array()
	return dark


## Whether the dark stretch goes on to the end of the way.
static func in_dark(dark: PackedVector3Array, end: Vector3) -> bool:
	return not dark.is_empty() and Vector2(dark[-1].x - end.x, dark[-1].y - end.y).length() < 2.0 * COLUMN


## A goal over ground where nobody stands (a wide trigger's middle, 762025:15): the standing place nearest to it, as far as the
## hero is led to one (hero.gd _with_floor); else the goal itself.
static func floor_by(storage, to: Vector3) -> Vector3:
	if storage.nav_floor(to, 6) != null:
		return to
	for columns: int in [10, 20, 40]:
		var f = storage.nav_stand(to, columns)
		if f != null:
			return f
	return to


## A prop's body where its marker stands: {"to": from the world into the marker's own room, "box": the body there}; {} when its
## record was not read (_bodies).
static func body_at(m: Dictionary) -> Dictionary:
	var t = m.get("transform")
	if not (m.get("body") is AABB) or not (t is Dictionary) or not (t.get("wp") is Array):
		return {}
	var q: Dictionary = t.get("q", {})
	var turned := Quaternion(float(q.get("x", 0)), float(q.get("y", 0)), float(q.get("z", 0)), float(q.get("w", 1)))
	var s: Array = m.get("vecScale", [1, 1, 1])
	var basis := Basis(turned.normalized() if turned.length() > 0.5 else Quaternion.IDENTITY).scaled_local(Vector3(s[0], s[1], s[2]))
	if is_zero_approx(basis.determinant()):
		return {}
	return {"to": Transform3D(basis, Vector3(t.wp[0], t.wp[1], t.wp[2])).affine_inverse(), "box": m.body}


## The props whose body holds a place, or the half metre over it (a goal's marker lies on the floor or a little in it).
static func holding(bodies: Dictionary, at: Vector3) -> Array:
	return bodies.keys().filter(func(k): return not bodies[k].is_empty() and [at, at + Vector3(0, 0, 0.5)].any(func(p):
			return (bodies[k].box as AABB).has_point((bodies[k].to as Transform3D) * p)))


# The markers of props with their actors' bodies: "body", as the actor's collision has it.
static func _bodies(marks: Array, storage) -> Array:
	var read := {}
	for m in marks:
		var base = m.get("ptBase")
		if not (base is Array) or base.is_empty() or not (base[0] is Dictionary) or int(base[0].get("eActorType", -1)) != PROP or not (m.get("snoname") is Dictionary):
			continue
		# (which of them stand by a condition of their own: core scene.cpp W3q)
		var id := int(m.snoname.get("sno", -1))
		if not read.has(id):
			read[id] = null
			var rec = JSON.parse_string(storage.record_json(id))
			var c = rec.get("ptCollData") if rec is Dictionary else null
			if c is Array and not c.is_empty() and c[0] is Dictionary:
				var shape := int(c[0].get("eCollisionShape", 0))
				var box = c[0].get("aabbCollision")
				var round = c[0].get("wcylCollision")
				if shape == 2 and box is Dictionary:
					var half := Vector3(box.wvExt[0], box.wvExt[1], box.wvExt[2])
					read[id] = AABB(Vector3(box.wp[0], box.wp[1], box.wp[2]) - half, half * 2.0)
				elif shape == 1 and round is Dictionary:
					var r := float(round.get("wdRadius", 0))
					read[id] = AABB(Vector3(round.wpBase[0] - r, round.wpBase[1] - r, round.wpBase[2]), Vector3(r * 2.0, r * 2.0, float(round.get("wdHeight", 0))))
		if read[id] != null:
			m["body"] = read[id]
	return marks


static func _join(doors: Dictionary, ids: Array) -> void:
	for id in ids:
		var was: int = doors[id]
		for k in doors:
			if doors[k] == was:
				doors[k] = doors[ids[0]]


## Whether a phase is over by an event that names the marker: one of the callbacks of the sets that lead on.
static func waited_for(phase, set_id: int, id: int, groups := []) -> bool:
	for cs in (phase.get("arCallbackSets", []) if phase is Dictionary else []):
		if cs is Dictionary and cs.get("ptLink") is Array and not cs.ptLink.is_empty() \
				and (names(cs.get("arCallbacks"), set_id, id, -1) or groups.any(func(g): return names_group(cs.get("arCallbacks"), g))):
			return true
	return false


## Whether a record names the actor group `group`.
static func names_group(v, group) -> bool:
	if v is Array:
		return v.any(func(x): return names_group(x, group))
	if not (v is Dictionary):
		return false
	return (v.get("gbidActorGroup") != null and str(v.gbidActorGroup) == str(group)) or v.values().any(func(x): return names_group(x, group))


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
	_note_phase()
	if _wait > 0.0 or _asking or play == null or not is_instance_valid(play) or not Rules.flag("world.barriers_go", true):
		return
	_wait = Rules.num("world.barrier_look_every", 2.0)
	var view = play.view
	var r = play.runner if view != null and is_instance_valid(view) else null
	if r == null or not is_instance_valid(r) or play._changing or view.hero == null or not is_instance_valid(view.hero):
		return
	if not Game.worker_free():      # (met free by chance every 2 s, it was not once in the whole of 535877, and its barriers stayed)
		_in_turn()
		return
	if _read_sets(r):
		return
	var of := [int(r.quest_id), int(r.current)]
	_opened_by(r)
	# the walk grid as the phase wants it: none is being made
	if view._grid_blockers or view._grid_making or view._grid_job or view._grid_stale:
		_shut = []
		return
	var to: Vector3 = r.target
	if to == Vector3.INF or (int(r.target_world) > 0 and int(r.target_world) != int(r.world)):
		return
	var stand := _standing(r)
	var own := _standing(r, true)
	var doors := _boss_doors(r)
	var from: Vector3 = view.hero.position
	var st = Game.storage
	var most := Rules.num("world.mask_yield_most", 16.0) if Rules.flag("world.mask_yields", true) and st.has_method("nav_yield") else 0.0
	# (the mask is asked about once for a goal and a grid: a search that finds nothing goes over all the ground there is)
	var look := of + [to, int(st.nav_version())]
	if look == _seen and from.distance_to(_seen_from) < LEAP:
		most = 0.0
	_seen_from = from
	var props := _props(r, from, to)
	var bodies := {}
	for k in props:
		bodies[k] = _sets[int(k.get_slice(":", 0))].props[int(k.get_slice(":", 1))]
	if stand.is_empty() and doors.is_empty() and props.is_empty() and most <= 0.0:
		return
	var near := Rules.num("world.barrier_goal_near", 3.0)
	var beside := Rules.num("world.barrier_beside", 8.0)
	var wide := Rules.num("world.barrier_wide", 6.0)
	_asking = Game.run(func():
			var goal := floor_by(st, to)
			var key := between(st, from, goal, stand, near, beside)
			if key == "":
				key = door_in(st, from, goal, doors, near, beside)
			if key == "" and not props.is_empty():
				# (a goal within a body: the floor nearest to it is the body's top)
				var within := holding(bodies, to)
				if not within.is_empty() and (HeroWay.search(st, from, to, near, true).path as PackedVector3Array).is_empty():
					key = within[0]
				elif within.is_empty():
					key = between(st, from, goal, props, near, beside)
			var dark := PackedVector3Array()
			# (no matter of the map: a grid that does not know yet what went, a barrier that the quest itself is to take away)
			if key == "" and most > 0.0 and not st.nav_stale() and between(st, from, goal, own, near, beside) == "":
				# (the goal's own place first: it may lie in the dark, and then floor_by goes to the lit ground beside it)
				dark = dark_between(st, from, to, near, most)
				if dark.is_empty() and goal != to:
					dark = dark_between(st, from, goal, near, most)
			return [key, dark],
		func(got):
			_asking = false
			var key: String = got[0]
			var dark: PackedVector3Array = got[1]
			var keys: Array = [] if key == "" else [key] if doors.has(key) or props.has(key) else together(key, stand, _sets, wide)
			var found := of + [keys, not dark.is_empty()]
			# (twice the same: a way may be missing for a moment)
			var again: bool = found == _shut and is_instance_valid(play) and play.runner != null and is_instance_valid(play.runner) and play.runner.current == of[1]
			_shut = found
			if not again:
				return
			if not keys.is_empty():
				_go(keys)
				_shut = []
			elif not dark.is_empty():
				_yield(dark, to)
				_shut = []
			else:
				_seen = look)


# The map gives way along these places: the walk grid is laid again without them being closed.
# A goal in the dark: the ground round it too, or neither the foes that come there nor he could take a step beside his way.
func _yield(dark: PackedVector3Array, goal := Vector3.INF) -> void:
	print("quest barriers: the map gives way over %.1f m at %s, the goal of phase %d lies behind it (OURS)" % [dark.size() * COLUMN, dark[0].snapped(Vector3.ONE * 0.1), play.runner.current])
	Game.storage.nav_yield(dark, Rules.num("world.mask_yield_wide", 1.0))
	if goal != Vector3.INF and Vector2(dark[-1].x - goal.x, dark[-1].y - goal.y).length() < Rules.num("world.barrier_goal_near", 3.0) + 1.0:
		Game.storage.nav_yield(PackedVector3Array([goal]), Rules.num("world.mask_yield_goal_wide", 15.0))
	play.view._grid_blockers = true


# Of a set's record the markers barriers_of looks at.
static func marks_of(record) -> Array:
	return (record.get("tMarkerSet", []) if record is Dictionary else []).filter(func(m):
		if not (m is Dictionary):
			return false
		var base = m.get("ptBase")
		return (m.get("ptMarkerLinks") is Array and not m.ptMarkerLinks.is_empty()) \
			or (base is Array and not base.is_empty() and base[0] is Dictionary \
				and (int(base[0].get("eGizmoType", -1)) in [DOOR, CONTAINER, START] or int(base[0].get("eActorType", -1)) == PROP)))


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
					got[s] = _bodies(marks_of(JSON.parse_string(text)), st) if text.contains("ptDoorGizmoData") or text.contains("\"eGizmoType\": %d" % CONTAINER) \
						or text.contains("0x%08x" % BOSS_DOOR) or text.contains("\"eActorType\": %d" % PROP) else []
				return got, func(got):
					_asking = false
					_marks.merge(got, true)
					for s in got:
						var there := boss_doors_of({"tMarkerSet": got[s]})
						if not there.is_empty():
							_halls[s] = there)
		return true
	for s in _marks:
		if _marks[s].is_empty():
			continue
		var n: int = _marks[s].filter(func(m): return st.foe_watched(s, int(m.get("nID", -1)))).size()
		if n != int(_told.get(s, 0)):
			_told[s] = n
			_sets[s] = barriers_of({"tMarkerSet": _marks[s]}, s, st)
	return false


# Those that stand now and are not the quest's own (`own`: that are): key -> place.
func _standing(r, own := false) -> Dictionary:
	var out := {}
	for s in _sets:
		for id in _sets[s].doors:
			var k := "%d:%d" % [s, id]
			if not r.markers.has(k) or id in play.lifted.get(s, []):
				continue
			var q := "%d %s" % [int(r.quest_id), k]
			if not _named.has(q):
				_named[q] = names(r.phases.values(), s, id, int(r.markers[k].get("sno", -1)))
			if _named[q] == own:
				out[k] = r.markers[k].position
	return out


# The bodies without a picture that stand near the hero or the goal and are not the quest's own: key -> place.
func _props(r, from: Vector3, to: Vector3) -> Dictionary:
	var out := {}
	if not Rules.flag("world.props_go", true):
		return out
	var reach := Rules.num("world.prop_near", 20.0)
	for s in _sets:
		for id in _sets[s].props:
			var k := "%d:%d" % [s, id]
			if not r.markers.has(k) or id in play.lifted.get(s, []):
				continue
			var at: Vector3 = r.markers[k].position
			if minf(at.distance_to(from), at.distance_to(to)) > reach:
				continue
			var q := "%d %s" % [int(r.quest_id), k]
			if not _named.has(q):
				_named[q] = names(r.phases.values(), s, id, int(r.markers[k].get("sno", -1)))
			if not _named[q]:
				out[k] = at
	return out


# The shut doors of the bosses' halls: key -> {"at", "far"}.
func _boss_doors(r) -> Dictionary:
	var out := {}
	if not Rules.flag("world.boss_doors", true):
		return out
	for s in _halls:
		for id in _halls[s]:
			var start := "%d:%d" % [s, _halls[s][id].start]
			if r.markers.has(start) and not (id in play.lifted.get(s, [])):
				out["%d:%d" % [s, id]] = {"at": r.markers[start].position, "far": _halls[s][id].far}
	return out


# Looked at again as soon as the worker's job in flight has ended.
func _in_turn() -> void:
	if _queued:
		return
	_queued = true
	await Game.ask_again(self, func():
		_wait = 0.0
		_process(0.0))
	_queued = false


# Each frame: a phase that ended is kept till the next look, which may be long after.
func _note_phase() -> void:
	var r = play.runner if play != null and is_instance_valid(play) else null
	if r == null or not is_instance_valid(r):
		return
	var of := [int(r.quest_id), int(r.current)]
	if of == _phase:
		return
	if not _phase.is_empty() and _phase[0] == of[0]:
		_over.append(_phase)
	else:
		_over = []
	_phase = of


# Phases are over: what they waited for may open barriers.
func _opened_by(r) -> void:
	var over := _over
	_over = []
	for was in over:
		if was[0] == int(r.quest_id):
			_opened_after(r, was)


func _opened_after(r, was: Array) -> void:
	var stand := _standing(r)
	var keys := {}
	for s in _sets:
		for id in _sets[s].openers:
			if waited_for(r.phases.get(was[1]), s, id):
				for d in _sets[s].openers[id]:
					if stand.has("%d:%d" % [s, d]):
						keys["%d:%d" % [s, d]] = true
		for id in _sets[s].switches:
			if waited_for(r.phases.get(was[1]), s, id, _sets[s].groups[id]):
				for d in _sets[s].switches[id]:
					if r.markers.has("%d:%d" % [s, d]) and not (d in play.lifted.get(s, [])):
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
