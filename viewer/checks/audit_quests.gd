extends SceneTree
## What the phases of the chains' quests wait for that the game cannot give, or guesses (docs/11 QD4m), without a window.
##   godot --headless --path . --script res://viewer/checks/audit_quests.gd -- <game folder> <definitions.json> [out.json, - for none] [quest,quest: only those]
## (Whether each phase of the campaign has its place in the world it is played in: checks/audit_goals.gd.)
## Every callback of a phase that can be reached is put to the questions below; a quest counts once a question. "leads":
## only callbacks of sets that lead on, or of the phase that ends the quest: without those the quest stands still.
const Chains = preload("res://viewer/quest_chains.gd")
const Gates = preload("res://viewer/world_gates.gd")
const Conditions = preload("res://viewer/quest_conditions.gd")
const Acting = preload("res://viewer/talk_acting.gd")
const Staging = preload("res://viewer/talk_staging.gd")
var Followers = null    # followers.gd: loaded once the tree stands (it names the autoload Game)
var Runner = null       # quest_runner.gd, as that
const THREADS := 3
# the events quest_runner.gd, side_quests.gd and prologue.gd tell the quest in play
const TOLD := [0, 2, 5, 8, 10, 11, 13, 14, 18, 21, 23, 32, 36, 41, 42, 43, 45, 46, 49, 50, 51, 52, 53, 57, 60, 66, 71, 72, 73, 74, 75, 78, 83, 84, 92]
# the filters quest_runner.gd judges
const JUDGED := ["AllowAny", "Player", "Self", "MarkerHandle", "LevelArea", "World", "Conversation", "Actor",
	"MonsterFamilyArchetypeRarity", "ActorGroup", "Item", "EffectGroup", "Quest", "String", "GameTime", "FloatRangeEntered", "FloatRangeInside", "TimeInterval", "Subzone", "GizmoType", "Power"]
const TALKS := [10, 11]
const USES := [32, 78, 83]
const FELLS := [0, 2, 5, 45, 46]

var game := ""
var defs := ""
var stores := []
var only := {}          # quests asked for by number; {}: all
var t0 := Time.get_ticks_msec()
var quests := {}        # id -> {rec, name, type, done, world, sets, order}
var sets := {}          # marker set -> what it holds (_read_set)
var world_of := {}      # marker set -> {world: subzone}
var zones := {}         # subzone -> {world: [marker sets]}
var ways := {}          # world_gates.gd global_ways
var chunks := {}        # world -> {scene: true}
var found := {}         # question -> {"all": {quest: [callbacks]}, "leads": {quest: [...]}}
var lock := Mutex.new()


static func _sno(v) -> int:
	return int(v.sno) if v is Dictionary and v.has("sno") and v.sno != null else -1

static func _first(v) -> Dictionary:
	return v[0] if v is Array and not v.is_empty() and v[0] is Dictionary else {}


func _initialize() -> void:
	await process_frame
	Followers = load("res://viewer/followers.gd")
	Runner = load("res://viewer/quest_runner.gd")
	var a := OS.get_cmdline_user_args()
	game = a[0]
	defs = a[1]
	for x in (a[3] if a.size() > 3 else "").split(",", false):
		only[int(x)] = true
	_each(range(THREADS), func(_s, i):
		var s = ClassDB.instantiate("SwStorage")
		s.open(game)
		s.load_definitions(defs)
		s.set_season(load("res://viewer/rules.gd").text("vendors.season", "Eternal"))
		lock.lock()
		stores.append(s)
		lock.unlock(), false)
	_say("%d storages" % stores.size())
	_read_quests()
	_say("%d quests" % quests.size())
	ways = Gates.global_ways(stores[0])
	_read_zones()
	_say("%d subzones" % zones.size())
	_read_sets()
	_say("%d marker sets" % sets.size())
	_places()
	_read_bodies()
	_read_casts()
	for id in quests:
		_judge(id)
	_report(a[2] if a.size() > 2 and a[2] != "-" else "")
	quit()


func _say(what: String) -> void:
	print("%6.1f s  %s" % [(Time.get_ticks_msec() - t0) / 1000.0, what])


# `work` (storage, item) for each of `items`, on THREADS threads with a storage each.
func _each(items: Array, work: Callable, stored := true) -> void:
	var next := [0]
	var threads := []
	for t in THREADS:
		var th := Thread.new()
		th.start(func():
			while true:
				lock.lock()
				var i: int = next[0]
				next[0] += 1
				lock.unlock()
				if i >= items.size():
					return
				work.call(stores[t] if stored else null, items[i]))
		threads.append(th)
	for th in threads:
		th.wait_to_finish()


static func _callbacks(ph: Dictionary) -> Array:
	var out := []
	for cs in ph.get("arCallbackSets", []):
		out.append_array(cs.get("arCallbacks", []))
	return out

static func _type(cb: Dictionary) -> int:
	return int(cb.get("tScriptMessageMap", {}).get("eEventType", -1))

static func _filters(cb: Dictionary) -> Array:
	var out := []
	for f in cb.get("tScriptMessageMap", {}).get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			if pf is Dictionary:
				out.append(pf)
	return out


func _read_quests() -> void:
	var chains := Chains.read(stores[0])
	var ids := {}
	# the campaign's order as the game goes through it, so that the conditions see what was done before
	var done := []
	var first := -1
	for c in chains:
		if int(chains[c].type) == 1 and (chains[c].after as Array).is_empty() and first < 0 and not (chains[c].steps as Array).is_empty():
			first = int(chains[c].steps[0])
	var q := first
	while q > 0 and not ids.has(q):
		ids[q] = {"type": 1, "done": done.duplicate(), "order": ids.size()}
		done.append(q)
		q = Chains.next(chains, done, q)
	for c in chains:
		for i in (chains[c].steps as Array).size():
			var s := int(chains[c].steps[i])
			if s > 0 and not ids.has(s):
				ids[s] = {"type": int(chains[c].type), "done": (chains[c].steps as Array).slice(0, i), "order": ids.size()}
	_each(ids.keys().filter(func(id): return only.is_empty() or only.has(id)), func(st, id):
		var r = JSON.parse_string(st.record_json(id))
		if r is Dictionary and not (r.get("arQuestPhases", []) as Array).is_empty():
			lock.lock()
			quests[id] = ids[id]
			quests[id]["rec"] = r
			quests[id]["name"] = String(st.sno_info(id).get("name", ""))
			lock.unlock())
	for id in quests:
		var r: Dictionary = quests[id].rec
		var phases := {}
		for ph in r.arQuestPhases:
			phases[int(ph.dwUID)] = ph
		var line := [Chains.start_phase(r)]
		for u in line:
			for cs in phases.get(u, {}).get("arCallbackSets", []):
				for l in cs.get("ptLink", []):
					var to := int(l.dwDestinationPhaseUID)
					if phases.has(to) and not (to in line):
						line.append(to)
		quests[id]["phases"] = phases
		quests[id]["reached"] = line
		quests[id]["world"] = _sno(r.get("snoWorldStartLocation"))
		var asked := {}
		Gates._handles(r, asked)
		quests[id]["named"] = asked
		Conditions.read(stores[0], r)


func _read_zones() -> void:
	_each(Array(stores[0].toc_entries(80)).map(func(e): return int(e.id)), func(st, z):
		var r = JSON.parse_string(st.record_json(z))
		if not (r is Dictionary):
			return
		var by := {}
		for w in r.get("arWorldMarkerSets", []):
			if _sno(w.get("snoMarkerSet")) > 0:
				(by.get_or_add(_sno(w.get("snoWorld")), []) as Array).append(_sno(w.snoMarkerSet))
		lock.lock()
		zones[z] = by
		for w in by:
			for ms in by[w]:
				(world_of.get_or_add(ms, {}) as Dictionary)[w] = z
		lock.unlock())
	var names := {}
	for e in stores[0].toc_entries(80):
		names[String(e.name)] = int(e.id)
	for id in quests:
		var q: Dictionary = quests[id]
		var start := String(stores[0].sno_info(_sno((q.rec.get("tMarkerHandleStartLocation", {}) as Dictionary).get("snoMarkerSet"))).get("name", ""))
		var zone := int(names.get(start.get_slice(" (", 0), -1))
		# as prologue.gd _read_plan has them (SKIP_LAYERS hold only what is seen)
		var layers := {}
		for ms in (zones.get(zone, {}) as Dictionary).get(q.world, []):
			layers[ms] = true
		for ms in q.named.keys() + Gates.way_sets(ways, q.rec, q.world):
			layers[ms] = true
		q["layers"] = layers
		q["scenes"] = {}
		for ms in q.named:
			var sc: Array = Gates.tile_scenes(stores[0], [ms])
			if not sc.is_empty():
				q.scenes[ms] = sc[0]


# What a marker set holds: {markers: id -> [...], prefabs, condition, actors, groups, spawned}.
func _read_set(st, ms: int) -> Dictionary:
	var out := {"name": String(st.sno_info(ms).get("name", "")), "markers": {}, "prefabs": [], "condition": -1, "customs": 0, "actors": {}, "groups": {}, "out_groups": {}, "out": {}, "ways": []}
	var text: String = st.record_json(ms)
	var r = JSON.parse_string(text)
	if not (r is Dictionary):
		out["missing"] = true
		return out
	out.condition = _sno(r.get("snoCampaignEnableCondition"))
	for m in r.get("tMarkerSet", []):
		if not (m is Dictionary):
			continue
		var id := int(m.get("nID", -1))
		var sno := _sno(m.get("snoname"))
		var group := int(m.snoname.get("group", -1)) if m.get("snoname") is Dictionary else -1
		var b := _first(m.get("ptBase"))
		var server := _first(b.get("ptServerData"))
		var gz := _first(b.get("ptActorGizmoData"))
		var e := {"sno": sno, "group": group, "gizmo": int(b.get("eGizmoType", -1)), "kind": int(b.get("eActorType", -1)),
			"shown_if": _sno(server.get("snoPhasingVisibilityCondition")), "use_if": _sno(_first(gz.get("ptGizmoConditionData")).get("snoGizmoCondition")),
			"kept": int(_first(gz.get("ptMarkerBaseGizmoData")).get("fQuestRestricted", 0))}
		out.markers[id] = e
		if e.gizmo == Gates.GIZMO_PORTAL and group == 1:
			var pg := _first(gz.get("ptPortalGizmoData"))
			var to := maxi(_sno(pg.get("snoSpecifiedWorld")), _sno((pg.get("tCommonPortalData") if pg.get("tCommonPortalData") is Dictionary else {}).get("snoSpecifiedWorld")))
			if to > 0:
				out.ways.append([to, id, e.shown_if, e.use_if])
		if group == 24 and sno > 0:
			var customs = _find(b, "arPrefabCustomizations")
			out.prefabs.append(sno)
			if customs is Array and not customs.is_empty():
				out.customs += 1
		elif group == 1 and sno > 0:
			out.actors[sno] = true
		for g in (server.get("arActorGroups") if server.get("arActorGroups") is Array else []):
			if g != null:
				out.groups[str(g)] = true
		var sp = _find(gz, "arActorGroups")
		if sp is Array:
			for g in sp:
				if g != null:
					out.out_groups[str(g)] = true
		_actors_in(gz, out.out)
	return out


static func _actors_in(x, out: Dictionary) -> void:
	if x is Dictionary:
		if int(x.get("group", -1)) == 1 and x.has("sno"):
			out[int(x.sno)] = true
		for v in x.values():
			_actors_in(v, out)
	elif x is Array:
		for v in x:
			_actors_in(v, out)


static func _find(x, key: String):
	if x is Dictionary:
		if x.has(key):
			return x[key]
		for v in x.values():
			var f = _find(v, key)
			if f != null:
				return f
	elif x is Array:
		for v in x:
			var f = _find(v, key)
			if f != null:
				return f
	return null


func _read_sets() -> void:
	_each(quests.keys(), func(st, id):
		var h := Conditions.hiding(st, quests[id].rec)
		lock.lock()
		quests[id]["hiding"] = h
		lock.unlock())
	var want := {}
	for id in quests:
		want.merge(quests[id].layers)
	for depth in 5:
		_each(want.keys(), func(st, ms):
			var r := _read_set(st, ms)
			lock.lock()
			sets[ms] = r
			lock.unlock())
		var more := {}
		for ms in want:
			for p in sets[ms].prefabs:
				if not sets.has(p):
					more[p] = true
		want = more
		if want.is_empty():
			break


# As the game has them: the markers of each layer (its prefabs' too) by "set:id", the scenes of the worlds, and for what
# none of a quest's layers has the marker sets that name it.
var laid := {}          # layer -> {"set:id": sno}
var spots := {}         # layer -> [[set, id, sno, place]]: its actors' markers where they stand
var needs := {}         # number (an actor's or a group's) -> [marker sets of no scene, scenes' layers]

func _places() -> void:
	var tops := {}
	var worlds := {}
	for id in quests:
		var q: Dictionary = quests[id]
		tops.merge(q.layers)
		worlds[q.world] = true
		for u in q.reached:
			for cb in _callbacks(q.phases[u]):
				worlds[_sno(cb.get("snoWorld"))] = true
				for pf in _filters(cb):
					if pf.has("snoWorld"):
						worlds[_sno(pf.snoWorld)] = true
	_each(tops.keys(), func(st, ms):
		var by := {}
		var at := []
		for m in st.marker_sets_layout(PackedInt32Array([ms])).get("markers", []):
			by["%d:%d" % [int(m.layer), int(m.id)]] = int(m.sno)
			if m.get("position") is Vector3:
				at.append([int(m.layer), int(m.id), int(m.sno), m.position])
		lock.lock()
		laid[ms] = by
		spots[ms] = at
		lock.unlock())
	_say("%d layers laid" % laid.size())
	worlds.erase(-1)
	_each(worlds.keys(), func(st, w):
		var by := {}
		for c in st.world_layout(w).get("chunks", []):
			by[int(c.scene)] = true
		lock.lock()
		chunks[w] = by
		lock.unlock())
	_say("%d worlds" % chunks.size())
	var cache := "user://audit_quests_needs.json"
	var had = JSON.parse_string(FileAccess.get_file_as_string(cache)) if FileAccess.file_exists(cache) else {}
	for k in (had if had is Dictionary else {}):
		needs[int(k)] = [(had[k][0] as Array).map(func(x): return int(x)), (had[k][1] as Array).map(func(x): return int(x))]
	var ask := {}
	for id in quests:
		var q: Dictionary = quests[id]
		for u in q.reached:
			for cb in _callbacks(q.phases[u]):
				for n in _numbers(cb):
					if not needs.has(n) and _in_layers(q, n) == "":
						ask[n] = true
	_say("%d actors and groups no layer of their quest has" % ask.size())
	if ask.is_empty():
		return
	var tagged: Dictionary = stores[0].layers_naming(PackedInt64Array(ask.keys()))
	_each(ask.keys(), func(st, n):
		var alone := Array(st.prefabs_naming(n if n < 0x80000000 else n - 0x100000000))
		lock.lock()
		needs[n] = [alone, Array(tagged.get(n, []))]
		lock.unlock())
	var f := FileAccess.open(cache, FileAccess.WRITE)
	f.store_string(JSON.stringify(needs))


static func _group_number(g) -> int:
	return String(g).hex_to_int() if g is String else int(g)

# The actors and groups a callback names where it names no marker.
func _numbers(cb: Dictionary) -> Array:
	var out := []
	if not (_type(cb) in TALKS + USES + FELLS + [51, 52, 60, 84]):
		return out
	for pf in _filters(cb):
		if pf.has("tMarkerHandle") and _sno((pf.tMarkerHandle as Dictionary).get("snoMarkerSet")) > 0 and int(pf.get("eParamType", 0)) == 34:
			return []
	for pf in _filters(cb):
		if pf.has("snoActor") and _sno(pf.snoActor) > 0:
			out.append(_sno(pf.snoActor))
		if pf.get("gbidActorGroup") != null and _group_number(pf.gbidActorGroup) > 0:
			out.append(_group_number(pf.gbidActorGroup))
	return out


# How a quest's layers have an actor or a group: "marker" (the game finds its place), "prefab" (in one of a layer's, not told
# as a marker), "spawner", "".
func _in_layers(q: Dictionary, n: int) -> String:
	if not q.has("have"):
		var have := {}
		var line: Array = q.layers.keys()
		var top := line.size()
		var i := 0
		while i < line.size():
			var s: Dictionary = sets.get(line[i], {})
			for g in s.get("groups", {}):
				if i < top or not have.has(_group_number(g)):
					have[_group_number(g)] = "marker" if i < top else "prefab"
			for a in s.get("actors", {}):
				if not have.has(a):
					have[a] = "prefab"
			for p in s.get("prefabs", []):
				if not (p in line):
					line.append(p)
			i += 1
		for ms in line:
			for g in sets.get(ms, {}).get("out_groups", {}):
				if not have.has(_group_number(g)):
					have[_group_number(g)] = "spawner"
			for a in sets.get(ms, {}).get("out", {}):
				if not have.has(a):
					have[a] = "spawner"
		for ms in q.layers:
			for sno in laid.get(ms, {}).values():
				have[sno] = "marker"
		q["have"] = have
		q["line"] = line
	return String(q.have.get(n, ""))


func _note(question: String, id: int, uid: int, cb: Dictionary, leads: bool, more = "") -> void:
	if not found.has(question):
		found[question] = {"all": {}, "leads": {}}
	for k in ["all", "leads"]:
		if k == "all" or leads:
			(found[question][k].get_or_add(id, []) as Array).append([uid, int(cb.get("dwUID", -1)), _type(cb), more])


func _judge(id: int) -> void:
	var q: Dictionary = quests[id]
	var st = stores[0]
	var followers: Array = (q.rec.get("arFollowers", []) as Array).map(func(f): return _sno(f.get("snoActor"))) if q.rec.get("arFollowers") is Array else []
	for ms in q.layers:
		if int(sets.get(ms, {}).get("customs", 0)) > 0:
			_note("prefab customized in a layer", id, -1, {}, false, ms)
	for u in q.reached:
		var ph: Dictionary = q.phases[u]
		var progress := {id: [2, u]}
		for d in q.done:
			progress[d] = [3, -1]
		progress.merge(Chains.states(q.done, id))
		st.set_quest_progress(progress)
		q["progress"] = progress
		st.open_conditions(PackedInt32Array())
		var opened := Conditions.to_open(ph, q.hiding, func(c): return st.condition_holds(c), func(_cb): return false,
			func(cb): return Conditions.holds(Conditions.of(cb), {"progress": progress, "life": 1.0}) != false)
		st.open_conditions(PackedInt32Array(opened))
		if not opened.is_empty():
			_note("a condition is held open for the one waited for (OURS)", id, u, {}, true, opened)
		var ends := int(ph.get("dwFlags", 0)) & Chains.ENDS
		for cs in ph.get("arCallbackSets", []):
			var leads: bool = not (cs.get("ptLink", []) as Array).is_empty() or ends != 0
			for cb in cs.get("arCallbacks", []):
				_judge_one(st, q, id, u, cb, leads, followers)
				if _type(cb) in TALKS:
					_judge_cast(st, q, id, u, cb, leads)


func _judge_one(st, q: Dictionary, id: int, u: int, cb: Dictionary, leads: bool, followers: Array) -> void:
	var type := _type(cb)
	if not (type in TOLD):
		_note("event %d is never told" % type, id, u, cb, leads)
	var cond := Conditions.of(cb)
	if cond > 0:
		var h = Conditions.holds(cond, {"progress": q.progress, "world": q.world, "life": 1.0})
		_note("the callback's own condition: %s" % ("not known, taken as held" if h == null else "holds" if h else "does not hold"), id, u, cb, leads, cond)
	var handles := 0
	for pf in _filters(cb):
		var kind := String(pf.get("__type", "")).trim_prefix("ScriptEventParam")
		if not (kind in JUDGED):
			_note("filter %s is not judged" % kind, id, u, cb, leads)
		if not pf.has("tMarkerHandle") or int(pf.get("eParamType", 0)) != 34:
			continue
		var ms := _sno((pf.tMarkerHandle as Dictionary).get("snoMarkerSet"))
		var n := int(pf.tMarkerHandle.get("nID", -1))
		if ms <= 0:
			_note("marker handle names no set", id, u, cb, leads)
			continue
		handles += 1
		var s: Dictionary = sets.get(ms, {"missing": true})
		var key := "%d:%d" % [ms, n]
		if s.has("missing"):
			_note("marker's set has no record", id, u, cb, leads, key)
			continue
		if not s.markers.has(n):
			_note("marker is not in its set", id, u, cb, leads, key)
			continue
		var m: Dictionary = s.markers[n]
		if q.scenes.has(ms):
			var fixed: Dictionary = chunks.get(q.world, {})
			if not fixed.has(q.scenes[ms]):
				var other := chunks.keys().filter(func(w): return chunks[w].has(q.scenes[ms]))
				if not other.is_empty():
					_note("marker of a scene of another world with a fixed layout", id, u, cb, leads, [key, other])
				else:
					var tw := _sno(cb.get("snoWorld"))
					if tw > 0 and not (chunks.get(tw, {}) as Dictionary).is_empty():
						_note("marker of a scene no fixed world has", id, u, cb, leads, key)
		else:
			if not laid.get(ms, {}).has(key):
				_note("marker the layout leaves out", id, u, cb, leads, [key, m.group, m.kind, m.gizmo])
			# (a world of a fixed layout the quest leads to is entered, with its own layers: prologue.gd _enter_fixed_or)
			if world_of.has(ms) and not world_of[ms].has(q.world) \
					and not Gates.worlds_ahead(q.rec, q.world).any(func(w): return world_of[ms].has(w) and not (chunks.get(w, {}) as Dictionary).is_empty()):
				_note("marker of a layer of another world", id, u, cb, leads, [key, world_of[ms].keys(), q.world])
		if type in TALKS + USES + [0]:
			if m.group == 1:
				_judge_body(st, id, u, cb, leads, m.sno)
			if m.group == 24:
				_note("event %d at a prefab's marker" % type, id, u, cb, leads, [key, m.sno])
			if int(s.condition) > 0 and not st.condition_holds(int(s.condition)):
				_note("hidden: the layer's condition does not hold", id, u, cb, leads, [key, s.condition])
			elif int(m.shown_if) > 0 and not st.condition_holds(int(m.shown_if)):
				_note("hidden: the marker's condition does not hold", id, u, cb, leads, [key, m.shown_if])
			if type in USES and int(m.use_if) > 0 and not st.condition_holds(int(m.use_if)):
				_note("gizmo's condition does not hold where it is to be used", id, u, cb, leads, [key, m.use_if])
	if type == 49:
		for pf in _filters(cb):
			if pf.has("snoWorld") and _sno(pf.snoWorld) > 0 and _sno(pf.snoWorld) != q.world:
				_judge_way(st, q, id, u, cb, leads, _sno(pf.snoWorld))
	if handles > 0:
		return
	for n in _numbers(cb):
		var group := _is_group(cb, n)
		var what := "group" if group else "actor"
		if not group and n in followers:
			continue
		if not group and type in TALKS + USES + [0]:
			_judge_body(st, id, u, cb, leads, n)
		var how := _in_layers(q, n)
		if how == "":
			var by: Array = needs.get(n, [[], []])
			how = "a set of no scene (%s)" % ("one" if by[0].size() == 1 else "several") if not by[0].is_empty() else "scenes' layers" if not by[1].is_empty() else "nowhere"
		if how != "marker":
			_note("%s of event %d: %s" % [what, type, how], id, u, cb, leads, [n if not group else "0x%x" % n, String(st.sno_info(n).get("name", "")) if not group else ""])


# One with no clips does not stand among the actors (ambient.gd): a thing is used at its marker (set_spot_things), a foe
# could not be felled.
var _bodies := {}
func _read_bodies() -> void:
	var ask := {}
	for id in quests:
		var q: Dictionary = quests[id]
		for u in q.reached:
			for cb in _callbacks(q.phases[u]):
				if not (_type(cb) in TALKS + USES + [0]):
					continue
				for k in Conditions.targets(cb):
					var m: Dictionary = sets.get(int(String(k).get_slice(":", 0)), {}).get("markers", {}).get(int(String(k).get_slice(":", 1)), {})
					if int(m.get("group", -1)) == 1:
						ask[int(m.sno)] = true
				for pf in _filters(cb):
					if pf.has("snoActor") and _sno(pf.snoActor) > 0:
						ask[_sno(pf.snoActor)] = true
	_each(ask.keys(), func(st, actor):
		var d: Dictionary = st.actor_animations(actor)
		var say := "no appearance" if int(d.get("appearance", -1)) <= 0 else "no clips" if (d.get("animations", {}) as Dictionary).is_empty() else ""
		if say == "no clips" and int((st.model_info(int(d.appearance)) as Dictionary).get("lods", 0)) <= 0:
			say = "no clips and no mesh"
		lock.lock()
		_bodies[actor] = say
		lock.unlock())
	_say("%d targets' bodies" % _bodies.size())


func _judge_body(st, id: int, u: int, cb: Dictionary, leads: bool, actor: int) -> void:
	if String(_bodies.get(actor, "")) != "":
		_note("target of event %d has %s" % [_type(cb), _bodies[actor]], id, u, cb, leads, [actor, String(st.sno_info(actor).get("name", ""))])


# Who speaks in a talk (docs/11_conversations.md CV10): its line sets' snoSpeaker, and the actors its effect group
# "Conv_<its name>" takes from the world (AddObject, eAddType 3) or adds itself.
const PLAYER := 47844
const FAR_TO_TALK := 25.0    # m (OURS)
var seen_casts := 0
var _casts := {}        # conversation -> {speakers: {sno: name}, film, from_world: {actor: name}, group}
var _speaks := {}       # actor -> its speaker (ActorDefinition.ptVOData.snoSpeaker), -1: none
func _read_casts() -> void:
	var ask := {}
	for id in quests:
		for u in quests[id].reached:
			for cb in _callbacks(quests[id].phases[u]):
				if _type(cb) in TALKS:
					for pf in _filters(cb):
						if _sno(pf.get("snoConversation")) > 0:
							ask[_sno(pf.snoConversation)] = true
	var groups := {}
	for e in stores[0].toc_entries(14):
		if String(e.name).begins_with("Conv_"):
			groups[String(e.name)] = int(e.id)
	_each(ask.keys(), func(st, conv):
		var out := {"speakers": {}, "film": false, "from_world": {}, "group": -1}
		var c = JSON.parse_string(st.record_json(conv))
		if c is Dictionary:
			out.film = Runner.is_film(c)
			for e in Acting.cast(c):
				if int(e.speaker.sno) != PLAYER:
					out.speakers[int(e.speaker.sno)] = String(e.speaker.get("name", ""))
		out.group = int(groups.get("Conv_" + String(st.sno_info(conv).get("name", "")), -1))
		var g = JSON.parse_string(st.record_json(out.group)) if out.group > 0 else null
		out["ins"] = Staging.stand_ins(Staging.read(g, c), c)
		for e in (g.get("ptEffects", []) if g is Dictionary else []):
			for t in (e.get("tMsgTriggeredEvents", {}) as Dictionary).get("ptTriggerEvent", []):
				if String(t.get("__type", "")) == "TriggerEventAddObject" and int(t.get("eAddType", 0)) == 3 and _sno(t.get("snoname")) > 0:
					out.from_world[_sno(t.snoname)] = String(t.snoname.get("name", ""))
		lock.lock()
		_casts[conv] = out
		lock.unlock())
	var actors := {}
	for id in quests:
		var q: Dictionary = quests[id]
		_in_layers(q, 0)
		for n in q.have:
			actors[n] = true
		for f in (q.rec.get("arFollowers") if q.rec.get("arFollowers") is Array else []):
			actors[_sno(f.get("snoActor"))] = true
	for conv in _casts:
		actors.merge(_casts[conv].from_world)
	# (a person's records only: the names of the rest say what they are)
	_each(actors.keys(), func(st, n):
		var nm := String(st.sno_info(n).get("name", "")) if n > 0 and n < 0x80000000 else ""
		if nm == "" or not int(st.sno_info(n).get("group", -1)) == 1 or not nm.to_lower().contains("npc") and not nm.contains("QST") and not nm.contains("_Unique") and not nm.contains("igc") and not nm.contains("IGC"):
			return
		var r = JSON.parse_string(st.record_json(n))
		var says := -1
		for x in (r.get("ptVOData") if r is Dictionary and r.get("ptVOData") is Array else []):
			if x is Dictionary and _sno(x.get("snoSpeaker")) > 0:
				says = _sno(x.snoSpeaker)
		lock.lock()
		_speaks[n] = says
		lock.unlock())
	_say("%d talks' casts, %d persons" % [_casts.size(), _speaks.size()])


# Each speaker of a talk is to stand in the scene of its phase: in a layer whose condition holds, or as a follower who is
# out in it. A film adds those it lacks (igc_player.gd in_world).
func _judge_cast(st, q: Dictionary, id: int, u: int, cb: Dictionary, leads: bool) -> void:
	var conv := -1
	for pf in _filters(cb):
		conv = maxi(conv, _sno(pf.get("snoConversation")))
	var cast: Dictionary = _casts.get(conv, {})
	if cast.is_empty():
		return
	var out: Dictionary = Followers.of_phase(q.rec, u)
	if cast.film:
		if cast.group <= 0:
			_note("a film without its effect group", id, u, cb, leads, conv)
		return
	var at := Vector3.INF       # where the talk is
	for k in Conditions.targets(cb):
		for ms in q.layers:
			for e in spots.get(ms, []):
				if "%d:%d" % [e[0], e[1]] == k:
					at = e[3]
	seen_casts += 1
	for speaker in cast.speakers:
		var those: Array = _speaks.keys().filter(func(n): return _speaks[n] == speaker or n == speaker)
		if (cast.ins as Dictionary).has(speaker):      # (the actor the talk's group has say those lines)
			those.append(int(cast.ins[speaker]))
		if those.any(func(n): return out.has(n)):
			continue
		var how := ""
		var near := INF
		for ms in q.layers:
			for e in spots.get(ms, []):
				if not (int(e[2]) in those):
					continue
				var set_of: Dictionary = sets.get(int(e[0]), {})
				var shut := [set_of.get("condition", -1), set_of.get("markers", {}).get(int(e[1]), {}).get("shown_if", -1)].filter(func(c): return int(c) > 0 and not st.condition_holds(int(c)))
				if shut.is_empty():
					how = "stands"
					if at != Vector3.INF:
						near = minf(near, (e[3] as Vector3).distance_to(at))
				elif how == "":
					how = "hidden"
		if how != "stands" and q.line.any(func(ms): return sets.get(ms, {}).get("out", {}).keys().any(func(n): return n in those)):
			how = "put out by a spawner"
		if how == "stands" and near < INF and near > FAR_TO_TALK:
			_note("speaker of a talk stands far from it", id, u, cb, leads, [conv, cast.speakers[speaker], roundi(near)])
		if how != "stands":
			var ever := (q.rec.get("arFollowers", []) as Array).any(func(f): return _sno(f.get("snoActor")) in those) if q.rec.get("arFollowers") is Array else false
			_note("speaker of a talk: %s%s" % ["in no layer" if how == "" else how, ", a follower not out in the phase" if ever else ""], id, u, cb, leads,
				[conv, String(st.sno_info(conv).get("name", "")), cast.speakers[speaker], cast.from_world.values()])


# The ways into world `w` in the quest's layers, and whether one of them is open in the phase in play (or the one before).
func _judge_way(st, q: Dictionary, id: int, u: int, cb: Dictionary, leads: bool, w: int) -> void:
	_in_layers(q, 0)
	var shut := []
	# in a world of a fixed layout the way the phase leads to is open whatever its conditions (prologue.gd _world_watch), and
	# the sets the game's own list of ways names are put down with the quest's layers (world_gates.gd way_sets)
	if (ways.portals as Array).any(func(p): return int(p.from) == int(q.world) and int(p.to) == w):
		return
	for ms in q.line:
		var s: Dictionary = sets.get(ms, {})
		for way in s.get("ways", []):
			if int(way[0]) != w:
				continue
			var no := [s.condition, way[2], way[3]].filter(func(c): return int(c) > 0 and not st.condition_holds(int(c)))
			if no.is_empty():
				return
			shut.append(["%d:%d" % [ms, way[1]], no])
	_note("world entered: %s" % ("its ways are shut by a condition" if not shut.is_empty() else "no layer of the quest has a way there"), id, u, cb, leads,
		[w, shut.slice(0, 2), "fixed" if not (chunks.get(w, {}) as Dictionary).is_empty() else "tiles"])


func _is_group(cb: Dictionary, n: int) -> bool:
	return _filters(cb).any(func(pf): return pf.get("gbidActorGroup") != null and _group_number(pf.gbidActorGroup) == n)


func _report(to: String) -> void:
	var keys := found.keys()
	keys.sort_custom(func(a, b): return found[a].leads.size() * 1000 + found[a].all.size() > found[b].leads.size() * 1000 + found[b].all.size())
	print("quests: leading (campaign's) / all; callbacks leading / all; question; examples quest:phase:callback")
	for k in keys:
		var f: Dictionary = found[k]
		var n := [0, 0]
		for id in f.leads:
			n[0] += f.leads[id].size()
		for id in f.all:
			n[1] += f.all[id].size()
		var from: Dictionary = f.leads if not f.leads.is_empty() else f.all
		var eg := from.keys().slice(0, 3).map(func(id): return "%d:%d:%d %s" % [id, from[id][0][0], from[id][0][1], str(from[id][0][3])])
		print("%3d (%d) /%3d; %3d /%3d; %s; %s" % [f.leads.size(), f.leads.keys().filter(func(id): return quests[id].type == 1).size(), f.all.size(), n[0], n[1], k, " | ".join(eg)])
	print("%d talks asked who speaks in them" % seen_casts)
	if to != "":
		FileAccess.open(to, FileAccess.WRITE).store_string(JSON.stringify(found, " "))
	_say("done")
