extends "res://viewer/checks/audit_goals.gd"
## Whether the hero can walk from one place of a quest to the next (docs/11 QD4s): the places audit_goals.gd finds, in the order
## they are had, in the walk grid as each phase has it (its conditions, the barriers gone by then). Beside each way the closed
## doors that stand on it and nobody is seen to open.
##   godot --headless --path . --script res://viewer/checks/audit_ways.gd -- <game folder> <definitions.json> <goals.json> <ways.json>
##       [from=<quest>] [count=<n>] [seeds=1] [seconds=<n>]
## Places farther apart than FAR are not walked whole: only whether one gets away from the next (_leaves).
const FAR := 260.0          # m
const ROUND := 60.0         # m of ground round the two places
const WIDER := 200.0        # the same, looked at again when no way was found: one may lead far round
const NEAR_TO := {"area": 12.0, "way": 4.0}      # m at which a place is reached; others REACH
const REACH := 3.0
const RISE := 4.0

var Barriers                # quest_barriers.gd (loaded once the autoloads stand)
var Fight                   # barriers.gd
var _view                   # scenes.gd, never in the tree: its _walk_masks
var _trail := []            # [{phase, uid, type, kind, at, world, tiles}] in the order had
var _layouts := {}          # scene -> its layout, without its things
var _built := ""            # what the walk grid was laid for
var _lifted := {}
var _walks := {}            # quest -> [lines]
var _kinds := {}            # actor -> {door, operable, disabled}
var _doors := {}            # marker set -> doors_in
var _parts := {}            # marker set -> quest_barriers.gd barriers_of
var _halls := {}            # marker set -> quest_barriers.gd boss_doors_of
var ways_out := ""
var _last := {}             # the place the quest before ended at
var _ended = null           # where the way last looked for ends: he stands there, not in the marker (hero.gd _as_near)


func _run() -> void:
	var a := OS.get_cmdline_user_args()
	await process_frame
	Barriers = load("res://viewer/quest_barriers.gd")
	Fight = load("res://viewer/barriers.gd")
	ways_out = a[3]
	if FileAccess.file_exists(ways_out):
		var had = JSON.parse_string(FileAccess.get_file_as_string(ways_out))
		_walks = had if had is Dictionary else {}
	await super._run()


func _find(id: int, rec: Dictionary, phases: Dictionary, u: int, cb: Dictionary, at: Dictionary, led: Vector3, done: Array, had: Dictionary, hiding: Dictionary) -> Dictionary:
	var f := super._find(id, rec, phases, u, cb, at, led, done, had, hiding)
	if not String(f.kind).begins_with("none") and f.get("at") is Vector3 and f.at != Vector3.INF:
		_trail.append({"phase": u, "uid": int(cb.dwUID), "type": _type(cb), "kind": String(f.kind), "at": f.at, "world": int(at.world), "tiles": int(at.tiles), "came": at.get("came", Vector3.INF)})
	return f


func _quest(id: int, done: Array, place) -> void:
	_trail = []
	_lifted = {}
	super._quest(id, done, place)
	var phases := {}
	for ph in JSON.parse_string(st.record_json(id)).get("arQuestPhases", []):
		phases[int(ph.dwUID)] = ph
	var lines := []
	var was := _last
	for t in _trail:
		t["quest"] = id
		_ended = null
		if not was.is_empty() and was.quest == id and was.phase != t.phase:
			_phase_over(id, phases.get(was.phase), int(was.world), int(was.tiles))
		if not was.is_empty() and was.world == t.world and was.tiles == t.tiles:
			var from: Vector3 = was.get("stand", was.at)
			if from.distance_to(t.at) > 1.0:
				var said := _walk(id, done, t, from)
				if said != "":
					lines.append("%d:%d event %d %s, from %s to %s: %s" % [t.phase, t.uid, t.type, t.kind, str(from.snapped(Vector3.ONE * 0.1)), str(t.at.snapped(Vector3.ONE * 0.1)), said])
		elif int(t.tiles) > 0:
			var d: Dictionary = _worlds(id, t)[0]
			if d.get("start") is Vector3 and d.start != Vector3.INF:
				var said := _walk(id, done, t, d.start)
				if said != "":
					lines.append("%d:%d event %d %s, from the entrance to %s: %s" % [t.phase, t.uid, t.type, t.kind, str(t.at.snapped(Vector3.ONE * 0.1)), said])
		elif _lay(id, done, t, [t.at]):
			_leaves(t.at, REACH)      # (the first in its world: from the ground round it)
		if _ended != null:
			t["stand"] = _ended
		elif was.get("stand") is Vector3 and was.world == t.world and was.tiles == t.tiles and (was.at as Vector3).distance_to(t.at) <= 1.0:
			t["stand"] = was.stand
		# (a portal used that leads into the same world: he stands at its end)
		if int(t.tiles) <= 0 and int(t.type) in [32, 78]:
			for p in ways.portals:
				if int(p.from) == int(t.world) and int(p.to) == int(t.world) and (p.position as Vector3).distance_to(t.at) < 1.0:
					t["stand"] = Plan.Gates.inner_ends(ways, int(t.world)).get(int(p.entrance), t.get("stand", t.at))
		was = t
	_last = was
	_walks[str(id)] = {"looked": _trail.size(), "lines": lines}
	print("%6.1f s  ways of %d: %d places, %d told" % [_s(), id, _trail.size(), lines.size()])
	for l in lines:
		print("     WAY %d %s" % [id, l])
	FileAccess.open(ways_out, FileAccess.WRITE).store_string(JSON.stringify(_walks, " "))


func _sets_there(id: int, t: Dictionary) -> Array:
	return Array(_worlds(id, t)[0].get("layers", [])).map(func(x): return int(x))


# As quest_barriers.gd: what a barrier's opener was waited for in the phase that is over goes.
func _phase_over(id: int, phase, world: int, tiles: int) -> void:
	for s in _sets_there(id, {"world": world, "tiles": tiles}):
		var p := _barriers_of(s)
		for o in p.openers:
			if Barriers.waited_for(phase, s, o):
				_lift(s, p.openers[o])


func _barriers_of(s: int) -> Dictionary:
	if not _parts.has(s) or _parts[s].doors.is_empty():
		var text: String = st.record_json(s)
		_parts[s] = Barriers.barriers_of(JSON.parse_string(text) if text.contains("ptDoorGizmoData") else null, s, st)
	return _parts[s]


func _lift(s: int, ids: Array) -> void:
	for i in ids:
		if not (i in _lifted.get_or_add(s, [])):
			_lifted[s].append(i)


func _progress(id: int, done: Array, u: int) -> Dictionary:
	var progress := {id: [2, u]}
	for q in done:
		progress[q] = [3, -1]
	progress.merge(Chains.states(done, id))
	for s in _lifted:
		var had := {}
		for i in _lifted[s]:
			had[i] = 1
		progress[s] = [0, -1, had]
	return progress


# The walk grid for the ground round `places`; false when nothing stands there.
func _lay(id: int, done: Array, t: Dictionary, places: Array, round := ROUND) -> bool:
	var chunks := []
	var layers := PackedInt32Array()
	if int(t.tiles) > 0:
		var d: Dictionary = _worlds(id, t)[0]
		chunks = d.get("chunks", [])
	else:
		for ms in _sets_there(id, t):
			layers.append(ms)
		var box := AABB(places[0], Vector3.ZERO)
		for p in places:
			box = box.expand(p)
		var r := Rect2(box.position.x, box.position.y, box.size.x, box.size.y).grow(round)
		for c in st.world_layout(int(t.world)).get("chunks", []):
			if Rect2(c.position.x, c.position.y, 96, 96).intersects(r):
				chunks.append(c)
	if chunks.is_empty():
		return false
	_labels(id, t)
	st.set_quest_progress(_progress(id, done, int(t.phase)))
	st.open_conditions(PackedInt32Array())
	var key := "%d %d %s %s" % [int(t.world), int(t.tiles), str(chunks.map(func(c): return [int(c.scene), c.position])), str(layers)]
	if key == _built and not st.nav_stale():
		return true
	if _view == null:
		_view = load("res://viewer/scenes.gd").new()
	var some := []
	for c: Dictionary in chunks:
		var scene := int(c.scene)
		if not _layouts.has(scene):
			var l: Dictionary = st.scene_layout(scene)
			_layouts[scene] = {"name": l.get("name", ""), "tile": l.get("tile"), "grid": l.get("grid", 96.0)}
		some.append(_layouts[scene].merged({"chunk": c}))
	var mine := chunks.map(func(c): return (c as Dictionary).duplicate())
	if int(t.tiles) <= 0:
		for c in mine:
			c["by_grid"] = true
	if masked:
		_view._walk_masks(mine, some)
	st.nav_build(mine, layers)
	_built = key
	return true


# The labelled layers of the tiles, as world_gates.gd read_tiles has them; another ground's have been set since.
var masked := true          # (off: to see whether the minimap's mask is what shuts a way)
var _labelled := ""
func _labels(id: int, t: Dictionary) -> void:
	var key := "%d:%d" % [int(t.world), int(t.tiles)] if int(t.tiles) > 0 else ""
	if key == _labelled and key == "":
		return
	_labelled = key
	_layouts.clear()
	if key == "":
		st.set_layer_labels(false, PackedInt64Array())
		return
	var d: Dictionary = _worlds(id, t)[0]
	var stand := {}
	for c in d.chunks:
		stand[int(c.scene) >> 24] = true
	var w := int(t.world)
	st.set_layer_labels(true, PackedInt64Array(d.labels.keys()), d.own_labels, Gates._unlisted_plain(st, d.chunks, d.rooms, d.named, Gates._unlisted(st, d.rooms, stand, d.named, w), w))


func _path(from: Vector3, to: Vector3, near: float) -> PackedVector3Array:
	# as near as he comes (hero.gd _as_near): right up to it before a place some way off, behind a wall maybe
	for n in [1.0, near] if near > 1.0 else [near]:
		var p: PackedVector3Array = Barriers.HeroWay.search(st, from, to, n, true).path
		if not p.is_empty():
			return p
	return PackedVector3Array()


# "" when he can walk there and no closed door is on his way, else what is wrong.
func _walk(id: int, done: Array, t: Dictionary, from: Vector3) -> String:
	var to: Vector3 = t.at
	var far := int(t.tiles) <= 0 and from.distance_to(to) > FAR
	if not _lay(id, done, t, [to] if far else [from, to]):
		return "no ground stands there"
	var near := maxf(float(NEAR_TO.get(String(t.kind).get_slice(" ", 0), REACH)), _reach(id, t))
	if far:
		return "" if _leaves(to, near) else "%.0f m away; nobody gets there from the ground round it" % from.distance_to(to)
	var begin = _stand(from)
	if begin == null:
		begin = st.nav_floor(from, 12)
	if begin == null:
		return "no ground at the place before (%s)" % _about(from)
	var path := _path(begin, to, near)
	var by := ""
	if path.is_empty():
		var stand := {}
		for s in _sets_there(id, t):
			var p := _barriers_of(s)
			for i in p.doors:
				var k := "%d:%d" % [s, i]
				var marks: Dictionary = _worlds(id, t)[0].markers
				if marks.has(k) and not (i in _lifted.get(s, [])):
					stand[k] = marks[k].position
		var key: String = Barriers.between(st, begin, to, stand, near, 8.0)
		if key != "":
			for k in Barriers.together(key, stand, _parts, 6.0):
				_lift(int(k.get_slice(":", 0)), [int(k.get_slice(":", 1))])
			by = "the barrier %s goes; " % key
			_lay(id, done, t, [from, to])
			path = _path(begin, to, near)
	if path.is_empty():
		var halls := {}
		for s in _sets_there(id, t):
			if not _halls.has(s):
				var text: String = st.record_json(s)
				_halls[s] = Barriers.boss_doors_of(JSON.parse_string(text)) if text.contains("0x%08x" % Barriers.BOSS_DOOR) else {}
			var marks: Dictionary = _worlds(id, t)[0].markers
			for i in _halls[s]:
				var start := "%d:%d" % [s, _halls[s][i].start]
				if marks.has(start) and not (i in _lifted.get(s, [])):
					halls["%d:%d" % [s, i]] = {"at": marks[start].position, "far": _halls[s][i].far}
		var key: String = Barriers.door_in(st, begin, to, halls, near, 8.0)
		if key != "":
			_lift(int(key.get_slice(":", 0)), [int(key.get_slice(":", 1))])
			by += "the boss's door %s opens; " % key
			_lay(id, done, t, [from, to])
			path = _path(begin, to, near)
	if path.is_empty() and int(t.tiles) <= 0:
		_lay(id, done, t, [from, to], WIDER)
		path = _path(begin, to, near)
	if path.is_empty() and int(t.tiles) > 0:
		var gone := _inner(_worlds(id, t)[0], begin, to, near)
		if not gone.is_empty():
			path = gone.path
			by += "through the portal %s; " % ", ".join(gone.by)
	if path.is_empty() and masked:      # (as quest_barriers.gd: the map gives way over a short dark stretch)
		for goal: Vector3 in [to, Barriers.floor_by(st, to)]:
			var dark: PackedVector3Array = Barriers.dark_between(st, begin, goal, near, Barriers.Rules.num("world.mask_yield_most", 16.0))
			if not dark.is_empty():
				path = st.nav_dark(begin, goal, near, Barriers.DARK_COST).path
				by += "the map gives way over %.1f m at %s; " % [dark.size() * Barriers.COLUMN, str(dark[0].snapped(Vector3.ONE * 0.1))]
				break
	if path.is_empty():
		var wide := _path(begin, to, 25.0)
		var d := Vector2(to.x - begin.x, to.y - begin.y).length()
		return "%sno way (%.0f m); %s; the goal %s" % [by, d, "one comes within %.1f m, at %s" % [wide[-1].distance_to(to), str(wide[-1].snapped(Vector3.ONE * 0.1))] if not wide.is_empty() else "none within 25 m", "has ground" if _stand(to) != null else "has no ground (%s)" % _about(to)]
	_ended = path[-1]
	var shut := _doors_on(id, t, path)
	return by + "; ".join(shut) if by != "" or not shut.is_empty() else ""


# In a world of tiles: the way over the portals that lead into the same world (prologue.gd _through_inner), {path: from the last
# one's end on, by: [their names]}, {} for none. The fewest portals first.
func _inner(d: Dictionary, begin: Vector3, to: Vector3, near: float) -> Dictionary:
	var left: Array = d.get("portals", []).filter(func(g): return Gates.inner_end(d, g) != Vector3.INF)
	var at := [[begin, []]]
	while not at.is_empty() and not left.is_empty():
		var here: Array = at.pop_front()
		for g in left.duplicate():
			if _path(here[0], g.position, NEAR_TO.way).is_empty():
				continue
			left.erase(g)
			var out = _stand(Gates.inner_end(d, g))
			if out == null:
				continue
			var by: Array = here[1] + ["%d:%d" % [int(g.set), int(g.id)]]
			var path := _path(out, to, near)
			if not path.is_empty():
				return {"path": path, "by": by}
			at.append([out, by])
	return {}


# A trigger the hero is to come to (52, 60) is as wide as its record says (quest_runner.gd reach_of).
func _reach(id: int, t: Dictionary) -> float:
	var most := 0.0
	if int(t.type) in [52, 60]:
		var marks: Dictionary = _worlds(id, t)[0].markers
		var r = Runner.new()
		for k in marks:
			if (marks[k].position as Vector3).distance_to(t.at) < 0.1:
				most = maxf(most, r.reach_of(marks[k]))
		r.free()
	return most


func _stand(p: Vector3):
	var f = st.nav_stand(p, 12)
	return f if f != null and absf(f.z - p.z) <= RISE else null


# The nearest ground to a place that has none in reach: how far off, how much higher.
func _about(p: Vector3) -> String:
	for reach in [12, 24, 48, 96]:
		var f = st.nav_floor(p, reach)
		if f != null:
			return "the nearest at %s" % str(f.snapped(Vector3.ONE * 0.1))
	return "nor near it"


# Whether one gets to a place from the ground round it: from 3 of 16 points 50 m off or more.
func _leaves(to: Vector3, near: float) -> bool:
	var n := 0
	for k in 32:
		var q := to + Vector3(50.0 + 15.0 * (k / 16), 0, 0).rotated(Vector3(0, 0, 1), TAU * (k % 16) / 16.0)
		var f = st.nav_floor(q, 12)
		if f != null and not _path(f, to, near).is_empty():
			n += 1
			_ended = _path(f, to, near)[-1]
			if n >= 3:
				return true
	return false


# ---- doors ----

func _kind(actor: int) -> Dictionary:
	if not _kinds.has(actor):
		var rec = JSON.parse_string(st.record_json(actor))
		var g = rec.get("ptGizmoData") if rec is Dictionary else null
		var one: Dictionary = g[0] if g is Array and not g.is_empty() and g[0] is Dictionary else {}
		_kinds[actor] = {"door": String(one.get("__type", "")) == "DoorGizmoData", "operable": int(one.get("fGizmoPlayerOperable", 0)) != 0,
			"disabled": int(one.get("fGizmoStartsDisabled", 0)) != 0, "body": rec is Dictionary and int((rec.get("ptCollData") as Array)[0].get("eNavBehavior", 0)) == 1 if rec is Dictionary and rec.get("ptCollData") is Array and not (rec.ptCollData as Array).is_empty() else false}
	return _kinds[actor]


# The shut doors of a set the player cannot open himself: marker -> what the records say.
func _doors_in(s: int) -> Dictionary:
	if not _doors.has(s):
		var got := {}
		var text: String = st.record_json(s)
		var rec = JSON.parse_string(text) if text.contains("ptDoorGizmoData") else null
		for m in (rec.get("tMarkerSet", []) if rec is Dictionary else []):
			var base = m.get("ptBase") if m is Dictionary else null
			if not (base is Array) or base.is_empty() or int(base[0].get("eGizmoType", -1)) != 0 or not (m.get("snoname") is Dictionary):
				continue
			var k := _kind(int(m.snoname.sno))
			if not k.door or not k.body:
				continue
			var giz: Dictionary = base[0].ptActorGizmoData[0] if base[0].get("ptActorGizmoData") is Array and not base[0].ptActorGizmoData.is_empty() else {}
			var first := func(v): return v[0] if v is Array and not v.is_empty() and v[0] is Dictionary else {}
			if int(first.call(giz.get("ptDoorGizmoData")).get("fDoorOpen", 0)) != 0:
				continue
			var b: Dictionary = first.call(giz.get("ptMarkerBaseGizmoData"))
			var cond := _sno(first.call(giz.get("ptGizmoConditionData")).get("snoGizmoCondition"))
			var off: bool = k.disabled or int(b.get("fGizmoStartsDisabled", 0)) != 0
			var restricted := int(b.get("fQuestRestricted", 0)) != 0
			# (ambient.gd operable, _open: one the player's hand opens, unless quest_doors.gd keeps it for a quest)
			if k.operable and not (restricted and cond > 0):
				continue
			# (a wall of a boss's fight is down till he fights: barriers.gd)
			if cond <= 0 and not restricted and str(first.call(base[0].get("ptServerData")).get("arActorGroups", [])) != "[]" and not Fight.read_actor(st, int(m.snoname.sno)).is_empty():
				continue
			got[int(m.nID)] = {"actor": int(m.snoname.sno), "cond": cond, "off": off, "operable": k.operable, "own": _sno(first.call(base[0].get("ptServerData")).get("snoPhasingVisibilityCondition")), "restricted": int(b.get("fQuestRestricted", 0)),
				"by": (rec.tMarkerSet as Array).filter(func(x): return x is Dictionary and x.get("ptMarkerLinks") is Array and (x.ptMarkerLinks as Array).any(func(l): return int(l.get("nMarkerID", -1)) == int(m.nID))).map(func(x): return "%d %s" % [int(x.nID), String(x.snoname.name) if x.get("snoname") is Dictionary else "?"]), "set": _sno(rec.get("snoCampaignEnableCondition"))}
		_doors[s] = got
	return _doors[s]


func _doors_on(id: int, t: Dictionary, path: PackedVector3Array) -> Array:
	var out_ := []
	var marks: Dictionary = _worlds(id, t)[0].markers
	for s in _sets_of(marks):
		var there := _doors_in(s)
		for i in there:
			var k := "%d:%d" % [s, i]
			if not marks.has(k) or i in _lifted.get(s, []):
				continue
			var d: Dictionary = there[i]
			if (d.own > 0 and not st.condition_holds(d.own)) or (d.set > 0 and not st.condition_holds(d.set)) or (d.cond > 0 and not d.off and st.condition_holds(d.cond)):
				continue
			var at: Vector3 = marks[k].position
			for n in range(1, path.size()):
				var a := path[n - 1]
				var b := path[n]
				var c := Geometry3D.get_closest_point_to_segment(at, a, b)
				if Vector2(c.x - at.x, c.y - at.y).length() < 1.0 and absf(c.z - at.z) < 2.5:
					out_.append("the shut door %s %d %s on the way (condition %d, starts disabled %s, operable %s, for a quest %d, linked from %s)" % [k, d.actor, String(st.sno_info(d.actor).get("name", "")), d.cond, d.off, d.operable, d.restricted, str(d.by)])
					break
	return out_
