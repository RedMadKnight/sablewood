extends SceneTree
## Where each phase of the campaign's quests leads, without a window (docs/11 QD4p): the play's own code (prologue.gd
## _read_plan, world_gates.gd read_tiles, quest_runner.gd) is asked for the place of every callback that leads on, in the
## world the phase is played in. Beside checks/audit_quests.gd, which asks the records alone.
##   godot --headless --path . --script res://viewer/checks/audit_goals.gd -- <game folder> <definitions.json> <out.json>
##       [from=<quest>] [count=<n>] [seeds=<n>] [seconds=<n>]
## The worlds of tiles are laid once a seed (1, 2, ...); a callback has its place only if it has it in all of them.
## <out.json> is kept and added to: the place where one part ends is where the next begins (after=<quest> goes on there).
## A run ends by itself after `seconds`; it says from where to go on.
const Rules = preload("res://viewer/rules.gd")
const WALKED := 40             # ways of one phase looked at (a guard against a ring of phases)
# events that ask for no place: what comes by itself, by the clock, by a message, by what the hero has or does anywhere
const ANYWHERE := [36, 13, 14, 66, 74, 18, 21, 57, 8, 92, 73, 41, 42, 43, 53, 72, 71, 75]
const FALLS := [0, 2, 5, 45, 46]
const SEEN := [0, 2, 5, 11, 23, 32, 78, 83, 84]      # what stands there is needed itself: hidden, there is nothing to do
const TALKS := [10, 11, 17]

var Game
var Plan                  # prologue.gd
var Gates
var Runner
var Chains
var Conditions
var st
var out := {}             # quest -> {"phases": {uid: {...}}, "end": place}
var ways := {}
var seeds := 2
var t0 := Time.get_ticks_msec()
var _carried := false      # all that is left of the set looked at lies in another world
var _tiles := {}          # "world:quest" -> [read_tiles of each seed]
var _plans := {}          # "quest:world" -> plan
var _groups := {}         # marker set -> {group: [marker ids]}, {group: true} of what its spawners put out
var _sets := {}           # marker set -> {condition, markers: {id: [conditions]}}
var _loose := {}          # number -> marker sets of no scene that name it
var _volumes := {}        # plan's key -> {level area: place}


class Ground extends RefCounted:
	var auto_world := -1


class Hero extends Node3D:
	var chunks = null
	var ambient = null


static func _sno(v) -> int:
	return int(v.sno) if v is Dictionary and v.has("sno") and v.sno != null else -1

static func _type(cb: Dictionary) -> int:
	return int(cb.get("tScriptMessageMap", {}).get("eEventType", -1))

static func _params(cb: Dictionary) -> Array:
	var r := []
	for f in cb.get("tScriptMessageMap", {}).get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			if pf is Dictionary:
				r.append(pf)
	return r


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var a := OS.get_cmdline_user_args()
	Game = root.get_node("Game")
	Game.game_dir = a[0]
	st = Game.storage
	st.open(a[0])
	st.load_definitions(a[1])
	st.set_season(load("res://viewer/rules.gd").text("vendors.season", "Eternal"))
	Plan = load("res://viewer/prologue.gd")
	Gates = load("res://viewer/world_gates.gd")
	Runner = load("res://viewer/quest_runner.gd")
	Chains = load("res://viewer/quest_chains.gd")
	Conditions = load("res://viewer/quest_conditions.gd")
	var from := -1
	var after := -1
	var count := 1000
	var seconds := 50.0
	for x in a.slice(3):
		var v := String(x).get_slice("=", 1)
		match String(x).get_slice("=", 0):
			"from": from = int(v)
			"after": after = int(v)
			"count": count = int(v)
			"seeds": seeds = int(v)
			"seconds": seconds = float(v)
	if FileAccess.file_exists(a[2]):
		var had = JSON.parse_string(FileAccess.get_file_as_string(a[2]))
		out = had if had is Dictionary else {}
	ways = Plan._ways_known()
	var line := _campaign()
	print("goals: %d quests of the campaign, %.1f s" % [line.size(), _s()])
	var i := maxi(0, line.find(from) if from > 0 else line.find(after) + 1 if after > 0 else 0)
	var n := 0
	while i < line.size() and n < count and _s() < seconds:
		var place = out.get(str(line[i - 1]), {}).get("end") if i > 0 else null
		_quest(line[i], line.slice(0, i), place)
		_plans.clear()
		n += 1
		i += 1
		FileAccess.open(a[2], FileAccess.WRITE).store_string(JSON.stringify(out, " "))
	print("goals: %d quests looked at in %.1f s; %s" % [n, _s(), "go on with from=%d" % line[i] if i < line.size() else "the campaign's end"])
	_sum(line)
	quit()


func _s() -> float:
	return (Time.get_ticks_msec() - t0) / 1000.0


# The campaign's quests in the order the game goes through them.
func _campaign() -> Array:
	var chains: Dictionary = Chains.read(st)
	var q := -1
	for c in chains:
		if int(chains[c].type) == 1 and (chains[c].after as Array).is_empty() and q < 0 and not (chains[c].steps as Array).is_empty():
			q = int(chains[c].steps[0])
	var done := []
	while q > 0 and not (q in done):
		done.append(q)
		q = Chains.next(chains, done, q)
	return done


# ---- a place: {"world", "tiles": quest whose tiles stand (0: a fixed layout), "outer": the world left for it} ----

func _fixed(w: int) -> bool:
	return w > 0 and not (st.world_layout(w).get("chunks", []) as Array).is_empty()


# The worlds as the quest finds them in `at`: one entry a seed, {markers, portals, areas, main, own}.
func _worlds(quest: int, at: Dictionary) -> Array:
	if int(at.tiles) > 0:
		var key := "%d:%d" % [int(at.world), int(at.tiles)]
		if not _tiles.has(key):
			_tiles.clear()          # (one world of tiles at a time: they are large)
			var all := []
			var ids: Array = Plan._quests_ahead(int(at.tiles))
			var named: Array = Plan._named_sets(int(at.tiles))
			var rooms: Array = Gates.rooms(st, int(at.world), ids)
			for s in seeds:
				var d: Dictionary = Gates.read_tiles(st, int(at.world), s + 1, Rules.whole("world.dungeon_length", 10), named, rooms)
				if bool(d.ok):
					Gates.place_sets(st, d, ids.map(func(i): return JSON.parse_string(st.record_json(int(i)))))
				all.append(d)
			_tiles[key] = all
		return _tiles[key]
	if st.has_method("set_layer_labels"):
		st.set_layer_labels(false, PackedInt64Array())
	return [_plan(quest, int(at.world))]


func _plan(quest: int, w: int) -> Dictionary:
	var key := "%d:%d" % [quest, w]
	if not _plans.has(key):
		var p: Dictionary = Plan._read_plan(quest)
		if int(p.get("world", -1)) != w and w > 0:
			var there: Dictionary = Plan._read_plan(quest, w)
			if int(there.get("world", -1)) == w:
				p = there
		var d: Dictionary = Gates.blank()
		var sets := {}
		for ms in p.get("layers", []):
			Gates.collect(st, int(ms), Transform3D.IDENTITY, d, {}, sets)
		p["areas"] = d.areas
		p["portals"] = d.portals
		_plans[key] = p
	return _plans[key]


# ---- the walk through a quest ----

func _quest(id: int, done: Array, place) -> void:
	var rec = JSON.parse_string(st.record_json(id))
	if not (rec is Dictionary) or (rec.get("arQuestPhases", []) as Array).is_empty():
		out[str(id)] = {"phases": {}, "end": place}
		return
	var own := _sno(rec.get("snoWorldStartLocation"))
	var at := {"world": own, "tiles": 0, "outer": -1}
	# (prologue.gd _continue_with: in the tiles the quest before ended in, unless this one begins in a third world)
	if place is Dictionary and int(place.tiles) > 0 and (own <= 0 or own == int(place.world) or own == int(place.outer)):
		at = {"world": int(place.world), "tiles": int(place.tiles), "outer": int(place.outer)}
	elif own <= 0 and place is Dictionary:
		at = {"world": int(place.world), "tiles": int(place.tiles), "outer": int(place.outer)}
	elif not _fixed(own):
		at.tiles = id
	Conditions.read(st, rec)
	var hiding: Dictionary = Conditions.hiding(st, rec)
	var phases := {}
	for ph in rec.arQuestPhases:
		phases[int(ph.dwUID)] = ph
	var told := {}
	var todo := [[Chains.start_phase(rec), at, Vector3.INF]]
	var seen := {}
	var end = at
	while not todo.is_empty() and seen.size() < 400:
		var next: Array = todo.pop_front()
		var u: int = next[0]
		var key := "%d@%d" % [u, int(next[1].world)]
		if seen.has(key):
			continue
		seen[key] = true
		if not phases.has(u):
			end = next[1]
			continue
		var r := _phase(id, rec, phases, u, next[1], next[2], done, hiding)
		var t: Dictionary = r.told
		if not told.has(str(u)) or bool(told[str(u)].ok) and not bool(t.ok):
			told[str(u)] = t
		for go in r.next:
			todo.append(go)
		if (r.next as Array).is_empty() or int(phases[u].get("dwFlags", 0)) & Chains.ENDS:
			end = r.end
	end = {"world": end.world, "tiles": end.tiles, "outer": end.outer}      # (the file has no vectors)
	out[str(id)] = {"name": String(st.sno_info(id).get("name", "")), "phases": told, "end": end}
	var bad := told.keys().filter(func(k): return not bool(told[k].ok))
	print("%6.1f s  quest %d %s: %d phases, %d without a goal %s" % [_s(), id, String(st.sno_info(id).get("name", "")), told.size(), bad.size(), str(bad)])
	for k in bad:
		print("          %s in %s: %s" % [k, told[k].where, " | ".join(told[k].why)])


# One phase in one place. Each of its sets that leads on is gone through by itself: the callbacks in the order they can be
# had, a change of world taken where one asks for it. {"told", "next": [[phase, place, where it led]], "end"}
func _phase(id: int, rec: Dictionary, phases: Dictionary, u: int, at: Dictionary, led: Vector3, done: Array, hiding: Dictionary) -> Dictionary:
	var ph: Dictionary = phases[u]
	var sets: Array = ph.get("arCallbackSets", [])
	var on := sets.filter(func(cs): return not (cs.get("ptLink", []) as Array).is_empty())
	var ends := false
	if on.is_empty():
		on = sets
		ends = true
	var why := []
	var kinds := []
	var good := false
	var next := []
	var end := at
	for cs in on:
		_carried = false
		var here := at
		var last := led
		var left: Array = (cs.get("arCallbacks", []) as Array).duplicate()
		var had := {}
		var lack := []
		for step in WALKED:
			if left.is_empty():
				break
			var took := false
			for cb in left.duplicate():
				var f := _find(id, rec, phases, u, cb, here, last, done, had, hiding)
				if f.kind.begins_with("none"):
					continue
				kinds.append("%d %s" % [_type(cb), f.kind])
				had[int(cb.dwUID)] = int(cb.get("nNeeded", 1))
				left.erase(cb)
				took = true
				if f.has("at"):
					last = f.at
				if f.has("to"):
					here = f.to
					last = here.get("came", last) if here.get("came", Vector3.INF) != Vector3.INF else last
			if took:
				continue
			_carried = Runner.all_in_another([cs], had, int(here.world)) > 0
			if _carried and _type(left[0]) == 49:
				var f := _find(id, rec, phases, u, left[0], here, last, done, had, hiding)
				if f.has("to"):
					continue
			# nothing more to be had here: over into the world the rest lies in
			var over := _over(id, u, left, here, rec)
			if over.is_empty():
				break
			kinds.append("over into %d" % int(over.world))
			here = over
			last = here.get("came", last) if here.get("came", Vector3.INF) != Vector3.INF else last
		for cb in left:
			var f := _find(id, rec, phases, u, cb, here, last, done, had, hiding)
			lack.append("%d:%d %s" % [_type(cb), int(cb.dwUID), f.kind])
		for cb in left:      # (looked at from there on, as if there had been a way: one lack is told once)
			for pf in [cb] + (_params(cb) if _type(cb) == 49 else []):
				var w := _sno(pf.get("snoWorld"))
				if w > 0 and w != int(here.world):
					here = {"world": w, "tiles": 0 if _fixed(w) else id, "outer": -1 if w == int(here.outer) else _outside(here)}
		if lack.is_empty():
			good = true
			end = here
		else:
			why.append(" + ".join(lack))
		for l in cs.get("ptLink", []):
			next.append([int(l.dwDestinationPhaseUID), here, last])
	return {"told": {"ok": good or on.is_empty(), "where": "%s %d" % ["tiles" if int(at.tiles) > 0 else "world", int(at.world)], "had": kinds, "why": why, "ends": ends}, "next": next, "end": end}


# The way into the world the callbacks left name, {} when there is none.
func _over(id: int, u: int, left: Array, at: Dictionary, rec: Dictionary) -> Dictionary:
	for cb in left:
		var w := _sno(cb.get("snoWorld"))
		if w > 0 and w != int(at.world):
			var f := _way(id, at, w, rec)
			if f.has("to"):
				return f.to
		elif w <= 0 and int(at.tiles) > 0 and int(at.outer) > 0 and _fixed(int(at.outer)):
			# (one that names no world, whose marker is in the world he came from: quest_runner.gd outer_markers)
			var mk := ""
			for pf in _params(cb):
				if pf.get("tMarkerHandle") is Dictionary:
					mk = "%d:%d" % [_sno(pf.tMarkerHandle.get("snoMarkerSet")), int(pf.tMarkerHandle.get("nID", -1))]
			if mk != "" and _plan(id, int(at.outer)).markers.has(mk):
				var f := _way(id, at, int(at.outer), rec)
				if f.has("to"):
					return f.to
	return {}


# The fixed world the way out leads to from the next world of tiles: this one, or from tiles the one they were entered from.
func _outside(at: Dictionary) -> int:
	return int(at.outer) if int(at.tiles) > 0 and int(at.outer) > 0 else int(at.world)


# The way from where the hero is into world `w`.
func _way(id: int, at: Dictionary, w: int, rec: Dictionary) -> Dictionary:
	var to := {"world": w, "tiles": 0 if _fixed(w) else id, "outer": _outside(at)}
	if int(at.tiles) > 0:
		if w == int(at.outer):
			to = {"world": w, "tiles": 0, "outer": -1, "came": at.get("door", Vector3.INF)}      # (beside the door he went in by)
		var no := 0
		var p := Vector3.INF
		for d in _worlds(id, at):
			var g: Array = (d.portals as Array).filter(func(x): return (int(at.outer) if int(x.world_to_choose) == Gates.WORLD_CAME_FROM else int(x.world)) == w)
			if g.is_empty():
				no += 1
			elif p == Vector3.INF:
				p = g[0].position
		if no == seeds and w != int(at.outer) and _carried:
			return {"kind": "taken over", "to": to}      # (prologue.gd _carried_over)
		if no > 0:
			return {"kind": "none: no way out of the tiles into %d (%d of %d seeds)" % [w, no, seeds], "at": p} if no == seeds else {"kind": "way", "at": p, "to": to, "some": no}
		return {"kind": "way", "at": p, "to": to}
	for x in ways.portals:
		if int(x.from) == int(at.world) and int(x.to) == w:
			to["door"] = x.position
			return {"kind": "way", "at": x.position, "to": to}
	for x in _worlds(id, at)[0].portals:
		if int(x.world) == w:
			to["door"] = x.position
			return {"kind": "way", "at": x.position, "to": to}
	return {"kind": "none: no way from %d into %d (%s)" % [int(at.world), w, "fixed" if int(to.tiles) == 0 else "tiles"]}


# ---- a callback's place ----

func _find(id: int, rec: Dictionary, phases: Dictionary, u: int, cb: Dictionary, at: Dictionary, led: Vector3, done: Array, had: Dictionary, hiding: Dictionary) -> Dictionary:
	var type := _type(cb)
	if type == 49:
		for pf in _params(cb):
			var w := _sno(pf.get("snoWorld"))
			if w > 0:
				return {"kind": "there already"} if w == int(at.world) else _way(id, at, w, rec)
		return {"kind": "any world"}
	if type in ANYWHERE and _sno(cb.get("snoWorld")) <= 0 or type in [36, 13, 14, 66, 74, 42]:
		return {"kind": "by itself"}
	var best := {}
	for d in _worlds(id, at):
		if d.has("ok") and not bool(d.ok):
			return {"kind": "none: no tiles (%s)" % String(d.note)}
		var f := _find_in(id, rec, phases, u, cb, at, d, led, done, had, hiding)
		if f.kind.begins_with("none") or best.is_empty():
			best = f
		if best.kind.begins_with("none"):
			break
	return best


func _find_in(id: int, rec: Dictionary, phases: Dictionary, u: int, cb: Dictionary, at: Dictionary, d: Dictionary, led: Vector3, done: Array, had: Dictionary, hiding: Dictionary) -> Dictionary:
	var type := _type(cb)
	var r = Runner.new()
	var hero := Hero.new()
	var ground := Ground.new()
	ground.auto_world = -1 if int(at.tiles) > 0 else int(at.world)
	hero.chunks = ground
	hero.position = led if led != Vector3.INF else d.start if d.get("start") is Vector3 and d.start != Vector3.INF else Vector3.ZERO
	r.storage = st
	r.hero = hero
	r.quest = rec
	r.quest_id = id
	r.phases = phases
	r.current = u
	r.counts = had.duplicate()
	r.markers = d.markers
	r.world = int(at.world)
	r.outer_world = int(at.outer)
	r.last_target = led
	r._group_marks = _group_marks(cb, d.markers)
	r._group_foes = _group_marks(cb, d.markers, true)
	if int(at.tiles) > 0:
		r.tile_areas = (d.areas as Array).map(func(v): return int(v.level_area))
		r.tile_end = d.get("end", Vector3.INF)
	for v in d.areas:
		if not r.area_spots.has(int(v.level_area)):
			r.area_spots[int(v.level_area)] = v.position
	var f := _ask(r, rec, u, cb, at, d, led, done, hiding)
	hero.free()
	r.free()
	return f


func _ask(r, rec: Dictionary, u: int, cb: Dictionary, at: Dictionary, d: Dictionary, led: Vector3, done: Array, hiding: Dictionary) -> Dictionary:
	var type := _type(cb)
	var mk: String = r._marker_of(cb)
	if mk == "":
		mk = r._foe_mark(cb)
	if Conditions._alone(cb) > 0:      # (as the play has it: with the markers of the world)
		if int(d.get("hiding_of", -1)) != r.quest_id:
			d["hiding_of"] = r.quest_id
			d["hiding"] = Conditions.hiding(st, rec, d.markers)
		hiding = d.hiding
	if mk == "" and type in Conditions.USES:      # one of his that is not hidden, else the first
		var his: Array = d.markers.keys().filter(func(k): return int(d.markers[k].get("sno", -1)) == r._actor_of(cb)) if r._actor_of(cb) > 0 else []
		if not his.is_empty():
			var seen := his.filter(func(k): return _shut(r.quest_id, r.phases[u], k, done, u, hiding).is_empty())
			mk = (his if seen.is_empty() else seen)[0]
	if mk != "" and r.markers.has(mk):
		var shut := _shut(r.quest_id, r.phases[u], mk, done, u, hiding)
		if not shut.is_empty() and type in SEEN:
			return {"kind": "none: hidden, %s by %s" % [mk, str(shut)]}
		if int(at.tiles) > 0 and not _on_tiles(r.markers[mk].position, d.chunks):
			return {"kind": "none: outside the tiles, %s" % mk}
		return {"kind": "marker", "at": r.markers[mk].position}
	var elsewhere := _sno(cb.get("snoWorld"))
	if elsewhere > 0 and elsewhere != int(at.world):
		return {"kind": "none: in world %d" % elsewhere}
	if type == 50:
		for pf in _params(cb):
			var area := _sno(pf.get("snoLevelArea"))
			if area > 0 and r.area_spots.has(area):
				return {"kind": "area", "at": r.area_spots[area]}
			if area > 0 and (area == int(d.get("main_area", -1)) or int(at.tiles) > 0 and area in d.get("own_areas", [])):
				return {"kind": "the tiles' area"}
			if area > 0 and int(at.tiles) <= 0 and led != Vector3.INF and area in _ground_areas(int(at.world), led):
				return {"kind": "area of the ground", "at": led}
	if type in ANYWHERE:
		return {"kind": "by itself"}
	if mk == "" and type in TALKS and r._place_groups(cb).is_empty() and r._actor_of(cb) <= 0:
		return {"kind": "a talk that starts by itself"}      # (quest_runner.gd _own_talk)
	if mk != "":
		return {"kind": "none: marker %s (%s) does not stand" % [mk, String(st.sno_info(int(mk.get_slice(":", 0))).get("name", ""))]}
	var n: int = r._actor_of(cb)
	var followers: Array = (rec.get("arFollowers") if rec.get("arFollowers") is Array else []).map(func(f): return _sno(f.get("snoActor"))) + r.followers()
	if n > 0 and n in followers:
		return {"kind": "a follower"}
	var groups: Array = r._place_groups(cb)
	for g in groups:
		if _put_out(g, d.markers):
			return {"kind": "group of a spawner"}
		if not _named_by(String(g).hex_to_int() if g is String else int(g)).is_empty():
			return {"kind": "group of a set put down"}
	if n > 0:
		if type in FALLS:
			return {"kind": "foe put down"}
		if not _named_by(n).is_empty():
			return {"kind": "actor of a set put down"}
		if type in [52, 60] or r._of_small_quest(n, u) or String(st.sno_info(n).get("name", "")).begins_with("Carryable_"):
			return {"kind": "put down where it led"}
	if type in FALLS and groups.is_empty() and n <= 0:
		return {"kind": "any foe"}
	r._find_target(u, null)
	if r.target != Vector3.INF:
		return {"kind": "the phase's place" if r._target_kept else "beside another", "at": r.target}
	return {"kind": "none: %s" % ("actor %d %s" % [n, st.sno_info(n).get("name", "")] if n > 0 else "groups %s" % str(groups) if not groups.is_empty() else "%s" % str(_params(cb).map(_short)))}


# The level areas of the ground (the scenes' own and their grids', area_sound.gd area_at) in the NEAR chunks of a fixed world
# nearest to a place: the hero who comes out of a cellar enters one so (quest 1478540, phase 16).
const NEAR := 9      # OURS: a chunk and its neighbours
var _grounds := {}        # scene -> its level areas
func _ground_areas(world: int, at: Vector3) -> Array:
	var chunks: Array = (st.world_layout(world).get("chunks", []) as Array).duplicate()
	chunks.sort_custom(func(a, b): return (a.position as Vector3).distance_squared_to(at) < (b.position as Vector3).distance_squared_to(at))
	var areas := []
	for c in chunks.slice(0, NEAR):
		var scene := int(c.scene)
		if not _grounds.has(scene):
			var rec = JSON.parse_string(st.record_json(scene)) if scene > 0 else null
			var grid = rec.get("tLevelAreaGrid") if rec is Dictionary else null
			_grounds[scene] = (grid.get("arSnos", []) as Array).map(func(s): return _sno(s)) if grid is Dictionary else []
		areas.append_array(_grounds[scene])
		areas.append(int(c.get("level_area", -1)))
	return areas


# Whether a place lies on one of the tiles laid (2 m past an edge is still at a door).
static func _on_tiles(p: Vector3, chunks: Array) -> bool:
	return chunks.any(func(c): return Rect2(c.position.x, c.position.y, c.cells.x * 32.0, c.cells.y * 32.0).grow(2.0).has_point(Vector2(p.x, p.y)))


static func _short(pf: Dictionary) -> String:
	var r := String(pf.get("__type", "")).trim_prefix("ScriptEventParam")
	for k in pf:
		if String(k).begins_with("sno"):
			r += " %d" % _sno(pf[k])
	return r


# ---- what is read once ----

# The marker sets of no scene that name an actor or a group.
func _named_by(n: int) -> Array:
	if not _loose.has(n):
		_loose[n] = Array(st.prefabs_naming(n if n < 0x80000000 else n - 0x100000000))
	return _loose[n]


func _of_set(ms: int) -> Dictionary:
	if not _groups.has(ms):
		var one := {"at": {}, "out": {}}
		var text: String = st.record_json(ms)
		if text.contains("arActorGroups"):
			var rec = JSON.parse_string(text)
			for m in (rec.get("tMarkerSet", []) if rec is Dictionary else []):
				for b in (m.get("ptBase", []) if m is Dictionary and m.get("ptBase") is Array else []):
					for x in (b.get("ptServerData", []) if b is Dictionary and b.get("ptServerData") is Array else []):
						for g in (x.get("arActorGroups", []) if x is Dictionary and x.get("arActorGroups") is Array else []):
							(one.at.get_or_add(g, []) as Array).append(int(m.get("nID", -1)))
					var put_out := {}
					Runner._groups_put_out(b.get("ptActorGizmoData") if b is Dictionary else null, put_out)
					for g in put_out:
						(one.out.get_or_add(g, []) as Array).append(int(m.get("nID", -1)))
		_groups[ms] = one
	return _groups[ms]


static func _sets_of(markers: Dictionary) -> Dictionary:
	var sets := {}
	for k in markers:
		if not String(k).begins_with("own:"):
			sets[int(String(k).get_slice(":", 0))] = true
	return sets


func _group_marks(cb: Dictionary, markers: Dictionary, foes := false) -> Dictionary:
	var want := _params(cb).filter(func(pf): return pf.get("gbidActorGroup") != null).map(func(pf): return pf.gbidActorGroup)
	var r := {}
	if want.is_empty():
		return r
	for ms in _sets_of(markers):
		for g in want:
			for i in _of_set(ms).at.get(g, []) + (_of_set(ms).out.get(g, []) if foes else []):
				r.get_or_add(g, []).append("%d:%d" % [ms, i])
	return r


func _put_out(group, markers: Dictionary) -> bool:
	return _sets_of(markers).keys().any(func(ms): return _of_set(ms).out.has(group))


# The conditions that hide a marker in this phase though those the play holds open for it are held (quest_conditions.gd).
func _shut(id: int, ph: Dictionary, mk: String, done: Array, u: int, hiding: Dictionary) -> Array:
	var ms := int(mk.get_slice(":", 0))
	var n := int(mk.get_slice(":", 1))
	if not _sets.has(ms):
		var rec = JSON.parse_string(st.record_json(ms))
		var by := {}
		var c := _sno(rec.get("snoCampaignEnableCondition")) if rec is Dictionary else -1
		for m in (rec.get("tMarkerSet", []) if rec is Dictionary else []):
			var b = (m.get("ptBase") as Array)[0] if m is Dictionary and m.get("ptBase") is Array and not (m.ptBase as Array).is_empty() else {}
			var s = (b.get("ptServerData") as Array)[0] if b is Dictionary and b.get("ptServerData") is Array and not (b.ptServerData as Array).is_empty() else {}
			var own := _sno(s.get("snoPhasingVisibilityCondition")) if s is Dictionary else -1
			if own > 0 or c > 0:
				by[int(m.get("nID", -1))] = [c, own].filter(func(x): return x > 0)
		_sets[ms] = by
	var asks: Array = _sets[ms].get(n, [])
	if asks.is_empty():
		return []
	var progress := {id: [2, u]}
	for q in done:
		progress[q] = [3, -1]
	progress.merge(Chains.states(done, id))
	st.set_quest_progress(progress)
	st.open_conditions(PackedInt32Array())
	var open: Array = Conditions.to_open(ph, hiding, func(c): return st.condition_holds(c))
	return asks.filter(func(c): return not (c in open) and not st.condition_holds(c))


func _sum(line: Array) -> void:
	var n := 0
	var bad := 0
	var by := {}
	for q in line:
		var of: Dictionary = out.get(str(q), {}).get("phases", {})
		for u in of:
			n += 1
			if not bool(of[u].ok):
				bad += 1
				for w in of[u].why:
					for one in String(w).split(" + "):
						if one.contains(" none"):
							var what := one.get_slice(" none: ", 1)
							var kind := "%s %s" % [one.get_slice(":", 0), " ".join(Array(what.split(" ")).filter(func(x): return x != "" and not x.left(1).is_valid_int()).slice(0, 4))]
							by[kind] = by.get(kind, []) + ["%d:%s" % [q, u]]
	print("goals: %d phases, %d without a goal" % [n, bad])
	for k in by:
		print("  %3d  %s: %s" % [by[k].size(), k, ", ".join((by[k] as Array).slice(0, 8))])
