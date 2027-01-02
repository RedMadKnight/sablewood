extends Node
# What the open world puts on by time (a child of side_play.gd; docs/11_quests.md QD12): world bosses, legions and the Helltide.
#
# From the records:
#   the whispers that wait for a world event (86)       their starting marker (tMarkerHandleStartLocation) is that event's: a prefab
#       "WE_WorldBoss_*" or "ZE_*" in a layer of the subzone. Every prefab of that layer with a quest of eEventQuestType 2 (a world boss)
#       or 4 (a legion) may come there: 7 arenas with up to six bosses, 12 places of legions. Played by local_events.gd (`called`);
#   the marker sets "<subzone> (UberSubzone)"           the Helltide's lands (15 of their own, the rest lie in strongholds and arenas) and in
#       them markers MarkerSpawnLocData of the kinds UberSubzone_Additional_Monsters (foes: population.gd), _Chest_t1, _t2, _t3, _Any and
#       _Harbinger; the layer's own condition (Helltide_Allowed: a public game, the campaign done);
#   UniqueOperatorChestGizmoData.tLockData              what a chest usz_rewardGizmo_* costs: dwCurrencyAmount 75 to 250 of eCurrencyType 25;
#   EncounterDefinition usz_harbinger.snoSymbol         who the harbinger is; the group 0xe38b0545 the whispers and the Helltide's own quest
#       (UberSubzone_PlayerQuest 1056337) count is the hash of "UberSubzone_Harbinger";
#   the same sets' places of the kind "Helltide_SMP+_Any"   where a small event of the Helltide may stand (712 in the lands): a cultists' ritual, a
#       doomsayer, the Iron Wolves, a pillar of flame, each a prefab "SMP_Helltide_*" with a quest of its own (whispers.gd small_events);
#   that quest's counters (89)                          the families of the Helltide's foes: demon, Fallen, cultist;
#   GameBalance SubzoneModifierTags                      each tag's arWeatherOverrides: a condition (the tag is on, and the zone or the level area he stands
#       in) and the weather that then lies over the place's own (weather.gd _over): ten of UberSubzone, the Helltide's, one of SME_Hatetide;
#   conditions ActiveSubzoneModifier                    their tag 0x565ad194 is the Helltide's: they hold while he stands in such a land.
# HYPOTHESES: the three tiers of chests are the prices in their order; the kinds of lands are those of the map.
#   A small event done sends the message its whisper counts (whispers.gd tells_of).
# OURS (the game's server says it), all in rules world_events.* and helltide.*: when, where and for how long; what a fall gives of the
#   currency; who of a family comes. What a whisper that is on waits for is there as long as it is on.

const Rules = preload("res://viewer/rules.gd")
const Ranks = preload("res://viewer/ranks.gd")
const LocalEvents = preload("res://viewer/local_events.gd")
const Whispers = preload("res://viewer/whispers.gd")
const Conditions = preload("res://viewer/quest_conditions.gd")
const Devices = preload("res://viewer/devices.gd")
const Felled = preload("res://viewer/felled.gd")
const GameText = preload("res://viewer/game_text.gd")
const Pool = preload("res://viewer/pool.gd")
const WorldStates = preload("res://viewer/world_states.gd")
const SaveGame = preload("res://viewer/save_game.gd")
const Ledger = preload("res://viewer/quest_ledger.gd")
const Side := preload("res://viewer/side_quests.gd").Side
const Chains = preload("res://viewer/quest_chains.gd")
const Achievements = preload("res://viewer/achievements.gd")
const KEPT := "4 small"               # of the list on the disk
const WORLD_BOSS := 2             # QuestDefinition.eEventQuestType
const LEGION := 4
const LANDS := " (UberSubzone)"
const KINDS := ["UberSubzone_Additional_Monsters", "UberSubzone_Chest_t1", "UberSubzone_Chest_t2", "UberSubzone_Chest_t3", "UberSubzone_Chest_Any", "UberSubzone_Harbinger"]
const SMALL_AT := "Helltide_SMP+_Any"
const FOES := KINDS[0]
const HARBINGER := KINDS[5]
const CHEST := "usz_rewardGizmo_"
const ENCOUNTER := "usz_harbinger"
const TABLES := 20
const TAGS := "SubzoneModifierTags"
const TAG := "0x565ad194"         # ActiveSubzoneModifierSubcondition.gbidSubzoneModifierTag of the Helltide's conditions

signal begun(kind: String, land: int)      # "boss", "legion", "helltide"


var play = null                   # prologue.gd
var kept_by = null                # side_play.gd
var info := {}                    # {places: [{key, kind, world, land, at, if, may: [{set, quest, at}]}], lands: {subzone: {...}}, chests: [[price, actor]], harbinger, skies: [[condition, weather]]}; read()
var facts := {}                   # of the chests, for devices.gd
var done := {}                    # place -> the turn in which its event was had
var spots := []                   # the Helltide's chests and harbingers near the hero: {key, holder, entry}
var had := {}                     # the spot's key -> the turn in which it was had
var _task = null
var _wait := 0.0
var _heard = null                 # the runner whose falls are heard
var _bag = null
var _money := {}
var _told := {}
var _laying := false
var _names := {}


func _ready() -> void:
	WorldStates.modifiers = []
	SaveGame.attach("world_events", self)
	var st = Game.storage.beside() if Game.storage != null and Game.storage.has_method("beside") else null
	if st == null:
		return
	var got := [{}, {}]
	_task = Pool.add(func():
		var tasks: Dictionary = Game.kept_as("whispers", Whispers.KEPT, func(): return Whispers.read(st)).get("tasks", {})
		if not tasks.is_empty():
			got[0] = Game.kept_as("world_events", KEPT, func(): return read(st, tasks))
			got[1] = learn(st, got[0]), "the world's events")
	while not Pool.ended(_task):
		await get_tree().process_frame
	Pool.take(_task)
	info = got[0]
	facts = got[1]
	if not info.is_empty():
		print("world events: %d places of world bosses, %d of legions, %d lands of the Helltide" % [_of_kind("boss").size(), _of_kind("legion").size(), info.lands.size()])


func _exit_tree() -> void:
	WorldStates.modifiers = []


func _of_kind(kind: String) -> Array:
	return (info.get("places", []) as Array).filter(func(p): return p.kind == kind)


## Worker: what is not kept on the disk, the conditions and how the chests work.
static func learn(st, from: Dictionary) -> Dictionary:
	for p in from.get("places", []) + from.get("lands", {}).values():
		Conditions.know(st, int(p["if"]))
	for s in from.get("skies", []):
		Conditions.know(st, int(s[0]))
	var out := {}
	for c in from.get("chests", []):
		out[int(c[1])] = Devices.facts_of(st, int(c[1]))
	return out


## Everything of them, from a reader of a thread's own. `tasks`: whispers.gd read().tasks.
static func read(st, tasks: Dictionary) -> Dictionary:
	var out := {"places": [], "lands": {}, "chests": [], "harbinger": -1, "small": Whispers.small_events(st)}
	var layers := {}
	for id in tasks:
		var t: Dictionary = tasks[id]
		if not bool(t.get("great", false)) or not bool(t.can):
			continue
		var of := int(String(t.place).get_slice(":", 0))
		if not layers.has(of):
			layers[of] = JSON.parse_string(st.record_json(of))
		if not (layers[of] is Dictionary):
			continue
		var may := []
		var kind := ""
		var at = null
		for m in layers[of].get("tMarkerSet", []):
			if not (m.get("snoname") is Dictionary) or int(m.snoname.get("group", -1)) != LocalEvents.MARKER_SETS:
				continue
			var xf := LocalEvents._place(m)
			if "%d:%d" % [of, int(m.nID)] == String(t.place):
				at = xf      # (the whisper's own: the others of its kind in that layer may come in its stead)
			var e := event_in(st, LocalEvents._ref(m.snoname), xf)
			if not e.is_empty():
				may.append(e)
				if "%d:%d" % [of, int(m.nID)] == String(t.place):
					kind = e.kind
		may = may.filter(func(e): return e.kind == kind)
		if at != null and not may.is_empty():
			out.places.append({"key": String(t.place), "kind": kind, "world": int(t["in"]), "land": int(t.land), "at": at, "may": may,
				"if": LocalEvents._ref(layers[of].get("snoCampaignEnableCondition"))})
	var kinds := {}
	for n in KINDS:
		kinds[LocalEvents._hash_of(n)] = n
	kinds[LocalEvents._hash_of(SMALL_AT)] = SMALL_AT
	var zones := {}
	for e in st.toc_entries(LocalEvents.SUBZONES):
		zones[String(e.name)] = int(e.id)
	out["skies"] = skies_of(st)
	for e in st.toc_entries(LocalEvents.MARKER_SETS):
		if not String(e.name).ends_with(LANDS):
			continue
		var name := String(e.name).trim_suffix(LANDS)
		var z = JSON.parse_string(st.record_json(int(zones[name]))) if zones.has(name) else null
		var r = JSON.parse_string(st.record_json(int(e.id)))
		if not (z is Dictionary) or not (r is Dictionary):
			continue
		var land := {"name": name, "set": int(e.id), "world": LocalEvents._ref(z.get("snoPrimaryWorld")), "if": LocalEvents._ref(r.get("snoCampaignEnableCondition")), "foes": 0, "spots": [], "small": [], "zone": -1, "skies": []}
		for m in r.get("tMarkerSet", []):
			var b := LocalEvents._first(m.get("ptBase"))
			var kind := String(kinds.get(str(b.get("gbidSpawnLocType")), "")) if String(b.get("__type", "")) == "MarkerSpawnLocData" else ""
			if kind == FOES:
				land.foes += 1
			elif kind == SMALL_AT:
				land.small.append([LocalEvents._place(m), "%d:%d" % [int(e.id), int(m.nID)]])
			elif kind != "":
				land.spots.append([kind, LocalEvents._place(m), "%d:%d" % [int(e.id), int(m.nID)]])
		if int(land.foes) < 100:      # OURS: a few places within a stronghold or an arena are no land of their own
			continue
		var region = z.get("snoZoneParent")
		land.zone = int(Achievements.ZONES.get(String(region.get("name", "")), -1)) if region is Dictionary else -1
		for a in (z.get("arLevelAreas") if z.get("arLevelAreas") is Array else []):
			var over := sky_by(out.skies, int(land.zone), LocalEvents._ref(a))
			if over > 0 and not over in land.skies:
				land.skies.append(over)
		out.lands[int(zones[name])] = land
	for e in st.toc_entries(1):
		if String(e.name).begins_with(CHEST):
			var l := Devices.lock_of(LocalEvents._first((JSON.parse_string(st.record_json(int(e.id))) as Dictionary).get("ptGizmoData")).get("tLockData", {}))
			if not l.is_empty():
				out.chests.append([int(l.amount), int(e.id), int(l.currency)])
	out.chests.sort()
	for e in st.toc_entries(LocalEvents.ENCOUNTERS):
		if String(e.name) == ENCOUNTER:
			out.harbinger = LocalEvents._ref((JSON.parse_string(st.record_json(int(e.id))) as Dictionary).get("snoSymbol"))
	return out if not out.places.is_empty() and not out.lands.is_empty() else {}


## The world event whose quest stands in marker set `ms`, if it is for no season and can be gone through: {kind, set, quest, at}.
static func event_in(st, ms: int, at: Transform3D) -> Dictionary:
	var r = JSON.parse_string(st.record_json(ms)) if ms > 0 else null
	for m in (r.get("tMarkerSet", []) if r is Dictionary else []):
		if m.get("snoname") is Dictionary and int(m.snoname.get("group", -1)) == LocalEvents.QUEST_GROUP:
			var q = JSON.parse_string(st.record_json(LocalEvents._ref(m.snoname)))
			if q is Dictionary and int(q.get("eEventQuestType", -1)) in [WORLD_BOSS, LEGION] and Whispers._seasons(q).is_empty() and LocalEvents.can_end(q) and foes_told(st, ms, q):
				return {"kind": "boss" if int(q.eEventQuestType) == WORLD_BOSS else "legion", "set": ms, "quest": LocalEvents._ref(m.snoname), "at": at}
	return {}


## Whether the set tells who is to fall in each step that waits for a fall: some spawner puts out the group or the one it names. Two legions of the
## twelve places have none (the pirates of 2135585, whose set has villagers alone; the demons of 2138628): their script sends them, and they are left out.
static func foes_told(st, ms: int, q: Dictionary) -> bool:
	var who := {}
	_who_comes(st, ms, who, 0)
	for p in q.get("arQuestPhases", []):
		var falls := []
		var else_on := false
		for cs in p.get("arCallbackSets", []):
			if (cs.get("ptLink", []) as Array).is_empty() or (cs.get("arCallbacks", []) as Array).is_empty():
				continue
			var names := []
			for cb in cs.arCallbacks:
				if Side._type(cb) in [0, 89, 45, 46, 47, 48]:
					names.append_array(Side._filters(cb.get("tScriptMessageMap", {})).map(func(pf):
						return str(pf.gbidPrefabScopedActorGroup) if pf.has("gbidPrefabScopedActorGroup") else str(pf.gbidActorGroup) if pf.has("gbidActorGroup") else str(LocalEvents._ref(pf.snoActor)) if LocalEvents._ref(pf.get("snoActor")) > 0 else "").filter(func(n): return n != ""))
			if not names.is_empty():
				falls.append(names)
			elif not (int(_phase(q, int(cs.ptLink[0].dwDestinationPhaseUID)).get("dwFlags", 0)) & Chains.ENDS):
				else_on = true
		if not falls.is_empty() and not else_on and not falls.any(func(names): return names.any(func(n): return who.has(n))):
			return false
	return true


static func _phase(q: Dictionary, uid: int) -> Dictionary:
	for p in q.get("arQuestPhases", []):
		if int(p.get("dwUID", -1)) == uid:
			return p
	return {}


static func _who_comes(st, ms: int, out: Dictionary, depth: int) -> void:
	var rec = JSON.parse_string(st.record_json(ms)) if ms > 0 and depth < 4 else null
	if not (rec is Dictionary):
		return
	for sp in LocalEvents.Fight.new(st).placements(rec, true).spawners:
		out[str(int(sp.actor))] = true
		for g in (sp.spawn_groups as Array) + (sp.scoped_groups as Array):
			out[str(g)] = true
	for m in rec.get("tMarkerSet", []):
		if m is Dictionary and m.get("snoname") is Dictionary and int(m.snoname.get("group", -1)) == LocalEvents.MARKER_SETS:
			_who_comes(st, LocalEvents._ref(m.snoname), out, depth + 1)


# ---- when and where (OURS) ----

static func _every(kind: String) -> float:
	return maxf(60.0, Rules.num({"boss": "world_events.boss_every", "legion": "world_events.legion_every", "helltide": "helltide.every"}[kind], 3600.0))


static func _lasts(kind: String) -> float:
	return Rules.num({"boss": "world_events.boss_lasts", "legion": "world_events.legion_lasts", "helltide": "helltide.lasts"}[kind], 900.0)


static func turn(kind: String, now := Felled.now()) -> int:
	return int(now / _every(kind))


static func _in_time(kind: String, now := Felled.now()) -> bool:
	return fposmod(now, _every(kind)) < _lasts(kind)


func has_place(key: String) -> bool:
	return Rules.flag("world_events.play", true) and (info.get("places", []) as Array).any(func(p): return p.key == key)


# The places the whispers that are on begin at, and the lands they are in.
func _wanted() -> Dictionary:
	var w = kept_by.get("whispers") if kept_by != null else null
	var out := {}
	for q in (w.on() if w != null and is_instance_valid(w) and not (w.info as Dictionary).is_empty() and Rules.flag("whispers.play", true) else []):
		out[String(w.task(q).get("place", ""))] = int(w.task(q).get("land", -1))
	return out


## The places where a world boss or a legion is now.
func on(now := Felled.now()) -> Array:
	var out := []
	if info.is_empty() or not Rules.flag("world_events.play", true):
		return out
	var wanted := _wanted()
	for kind in ["boss", "legion"]:
		var all := _of_kind(kind)
		var t := turn(kind, now)
		for i in all.size():
			if wanted.has(all[i].key) or _in_time(kind, now) and i == absi(hash([kind, t])) % all.size() and int(done.get(all[i].key, -1)) != t:
				out.append(all[i])
	return out


## The lands of the Helltide now: {subzone: land}.
func tides(now := Felled.now()) -> Dictionary:
	var out := {}
	if info.is_empty() or not Rules.flag("helltide.play", true):
		return out
	var wanted := _wanted()
	for z in info.lands:
		if wanted.keys().any(func(p): return wanted[p] == z and int(String(p).get_slice(":", 0)) == int(info.lands[z].set)):
			out[z] = info.lands[z]
	if _in_time("helltide", now):
		var left: Array = info.lands.keys()
		left.sort()
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(["helltide", turn("helltide", now)])
		for i in mini(Rules.whole("helltide.lands", 3), left.size()):
			var z: int = left.pop_at(rng.randi_range(0, left.size() - 1))
			out[z] = info.lands[z]
	return out


func _allowed(p: Dictionary, of: Dictionary) -> bool:
	return int(p["if"]) <= 0 or Conditions.holds(int(p["if"]), of) == true


# ---- put down ----

var _tides := {}      # the lands on now that may be (their layers' conditions hold)
var _here := -1       # the one the hero is in, -1: none


func _process(dt: float) -> void:
	_wait -= dt
	if _wait <= 0.0:
		_wait = 1.0
		look()


func _ready_to_go() -> bool:
	return play != null and play.view != null and is_instance_valid(play.view) and play.view.world != null and play.view.hero != null and is_instance_valid(play.view.hero) \
		and play.runner != null and is_instance_valid(play.runner)


func look() -> void:
	if info.is_empty() or not _ready_to_go():
		_step_out()
		return
	_listen()
	var of: Dictionary = play.runner._facts_of_play()
	_ask(of)
	_tides = {}
	var all := tides()
	for z in all:
		if _allowed(all[z], of):
			_tides[z] = all[z]
	var here := int(play._land)
	var was := _here
	_here = here if _tides.has(here) and int(_tides[here].world) == int(play.runner.world) and (play.get("tiles") as Dictionary).is_empty() else -1
	WorldStates.modifiers = [TAG] if _here > 0 else []
	_source()
	if _here != was:
		if _here > 0:
			print("world events: the Helltide is over %s" % _tides[_here].name)
			begun.emit("helltide", _here)
			_say(_word("The Helltide Rises", "1234747", "title"), _name_of(_here))
	_stand()
	_ask_small()


# OURS: the nearest place of a small event near the hero has one of them, one that a whisper under way waits for if there is such.
func _ask_small() -> void:
	var e = kept_by.get("events") if kept_by != null else null
	if e == null or not is_instance_valid(e):
		return
	var at: Vector3 = play.view.hero.position
	var come := Rules.num("helltide.come", 70.0)
	for k in e.called.keys():
		if e.called[k].get("small", false) and str(e.active.get("by", "")) != str(k) and (_here <= 0 or at.distance_to((e.called[k].at as Transform3D).origin) > come):
			e.called.erase(k)
	# (what somebody else asks for, and the place a whisper waits for a local event at, go before)
	if _here <= 0 or not e.active.is_empty() or e.called.values().any(func(c): return c.get("small", false) or int(c.world) == int(play.runner.world) and at.distance_to((c.at as Transform3D).origin) < float(c.get("come", come))) \
			or e._wanted_places().values().any(func(p): return int(p.world) == int(play.runner.world) and at.distance_to((p.at as Transform3D).origin) < Rules.num("events.come", 70.0)):
		return
	var t := turn("helltide")
	var best := []
	var best_d := come
	for s in info.lands[_here].small:
		var d := at.distance_to((s[0] as Transform3D).origin)
		if d < best_d and int(had.get(s[1], -1)) != t and float(absi(hash([s[1], t])) % 1000) < Rules.num("helltide.small_share", 0.6) * 1000.0:
			best = s
			best_d = d
	if best.is_empty():
		return
	var w = kept_by.get("whispers")
	var asked: Array = w.small_wanted(_here) if w != null and is_instance_valid(w) else []
	var may: Array = info.small.filter(func(s): return int(s.set) in asked)
	if may.is_empty():
		may = info.small
	if may.is_empty():
		return
	var which: Dictionary = may[absi(hash([best[1], t, "which"])) % may.size()]
	var key: String = best[1]
	var land := _here
	e.called[key] = {"set": int(which.set), "quest": int(which.quest), "world": int(play.runner.world), "at": best[0], "may": func(): return true, "small": true, "kind": "small",
		"come": come, "leave": Rules.num("helltide.leave", 110.0), "lost": func(_q): had[key] = t, "done": func(_q):
			had[key] = t
			var ws = kept_by.get("whispers")
			if ws != null and is_instance_valid(ws):
				ws.small_done(int(which.set), land)}


func _step_out() -> void:
	WorldStates.modifiers = []
	if _here > 0:
		_here = -1
		_source()
	spots.clear()      # (their nodes went with the world)


# The world bosses and legions on now are asked for of local_events.gd.
func _ask(of: Dictionary) -> void:
	var e = kept_by.get("events") if kept_by != null else null
	if e == null or not is_instance_valid(e):
		return
	var now := on().filter(func(p): return _allowed(p, of))
	var keys := now.map(func(p): return p.key)
	for k in e.called.keys():
		# (one that is being fought is gone through to its end, though its time is over)
		if k is String and not e.called[k].get("small", false) and not (k in keys) and str(e.active.get("by", "")) != k:
			e.called.erase(k)
	for k in _told.keys():
		if not (k in keys):
			_told.erase(k)
	for p in now:
		if e.called.has(p.key) or str(e.active.get("by", "")) == p.key:
			continue
		var which: Dictionary = p.may[absi(hash([p.key, turn(p.kind), "which"])) % p.may.size()]
		var key: String = p.key
		var boss: bool = p.kind == "boss"
		var over := func(_q):
			done[key] = turn(p.kind)
			var w = kept_by.get("whispers")
			if w != null and is_instance_valid(w):
				w.great_done(key)
		e.called[key] = {"set": int(which.set), "quest": int(which.quest), "world": int(p.world), "at": which.at, "may": func(): return true, "done": over,
			"lost": func(_q): done[key] = turn(p.kind), "come": Rules.num("world_events.come", 140.0), "leave": Rules.num("world_events.leave", 260.0),
			"seconds": Rules.num("world_events.boss_seconds" if boss else "world_events.stage_seconds", 900.0 if boss else 180.0),
			"reward": Rules.num("world_events.reward_times", 5.0), "chest": not boss, "kind": p.kind}
		if not _told.has(key):
			_told[key] = true
			print("world events: a %s of quest %d is at %s" % [p.kind, int(which.quest), _name_of(int(p.land))])
			begun.emit(p.kind, int(p.land))
			if int(p.world) == int(play.runner.world) and not _wanted().has(key):
				_say(_title(int(which.quest)), _name_of(int(p.land)))


## For the map: [{at, name, kind}] of the world bosses and legions of the world `world`.
func marks(world: int) -> Array:
	var e = kept_by.get("events") if kept_by != null else null
	var out := []
	for k in (e.called if e != null and is_instance_valid(e) else {}):
		if k is String and int(e.called[k].world) == world and not e.called[k].get("small", false):
			out.append({"at": (e.called[k].at as Transform3D).origin, "name": _title(int(e.called[k].quest)), "kind": e.called[k].kind})
	return out


# ---- the Helltide ----

## The foes of the land he is in, for population.gd: [[key, marker sets, actors' families], ...].
func sources() -> Array:
	return [["helltide %s %d" % [info.lands[_here].name, turn("helltide")], [int(info.lands[_here].set)]]] if _here > 0 else []


func _source() -> void:
	var pop = play.get("population") if play != null else null
	if pop != null and is_instance_valid(pop) and pop.beside != sources:
		pop.beside = sources


## The weathers the tags of subzones put over a place's own: [[condition, weather], ...], in the table's order.
static func skies_of(st) -> Array:
	var out := []
	for e in st.toc_entries(TABLES):
		if String(e.name) != TAGS:
			continue
		var r = JSON.parse_string(st.record_json(int(e.id)))
		for d in (r.get("ptData", []) if r is Dictionary else []):
			for t in (d.get("tEntries", []) if d is Dictionary else []):
				for o in (t.get("arWeatherOverrides") if t.get("arWeatherOverrides") is Array else []):
					if LocalEvents._ref(o.get("snoWeatherOverride")) > 0:
						Conditions.know(st, LocalEvents._ref(o.get("snoWeatherOverrideCondition")))
						out.append([LocalEvents._ref(o.get("snoWeatherOverrideCondition")), LocalEvents._ref(o.get("snoWeatherOverride"))])
	return out


## The one whose condition holds in zone `zone` (eZone) and level area `area` while the tags `on` are on; -1: none.
static func sky_by(skies: Array, zone: int, area: int, on := [TAG]) -> int:
	for s in skies:
		if Conditions.holds(int(s[0]), {"modifiers": on, "zone": zone, "areas": [area]}) == true:
			return int(s[1])
	return -1


## The weather that lies over the place's own in the Helltide, by the level area he stands in; -1: none.
func sky(area := -1) -> int:
	return sky_by(info.get("skies", []), int(info.lands[_here].zone), area, WorldStates.modifiers) if _here > 0 and Rules.flag("helltide.sky", true) else -1


## Which chest stands at a place of kind `kind`: [price, actor, currency], [] where there is none. `seed`: the place's.
func chest_at(kind: String, seed: int) -> Array:
	var prices := []
	for c in info.chests:
		if not (c[0] in prices):
			prices.append(c[0])
	prices.sort()
	if prices.is_empty():
		return []
	var tier := KINDS.find(kind) - 1      # (the cheapest, those between, the dearest)
	var of: Array = info.chests.filter(func(c): return tier == 3 or tier == 0 and c[0] == prices[0] or tier == 2 and c[0] == prices[-1] or tier == 1 and c[0] != prices[0] and c[0] != prices[-1])
	return of[absi(seed) % of.size()] if not of.is_empty() else []


func _stand() -> void:
	var at: Vector3 = play.view.hero.position
	var t := turn("helltide")
	for s in spots.duplicate():
		if not is_instance_valid(s.holder):
			spots.erase(s)
			continue
		if s.entry != null and bool(s.entry.get("dead", false)):
			had[s.key] = t
		if _here <= 0 or at.distance_to(s.at) > Rules.num("helltide.leave", 110.0):
			_drop(s)
	if _here <= 0 or _laying:
		return
	var best := []
	var best_d := Rules.num("helltide.come", 70.0)
	for s in info.lands[_here].spots:
		var d := at.distance_to((s[1] as Transform3D).origin)
		if d < best_d and int(had.get(s[2], -1)) != t and not spots.any(func(o): return o.key == s[2]) \
				and float(absi(hash([s[2], t])) % 1000) < Rules.num("helltide.chests_share" if s[0] != HARBINGER else "helltide.harbingers_share", 0.5) * 1000.0:
			best = s
			best_d = d
	if best.is_empty():
		return
	var chest := chest_at(best[0], hash([best[2], t, "which"])) if best[0] != HARBINGER else []
	var actor := int(info.harbinger) if best[0] == HARBINGER else int(chest[1]) if not chest.is_empty() else -1
	if actor <= 0:
		had[best[2]] = t
		return
	var v = play.view
	var place: Transform3D = best[1]
	var holder := Node3D.new()
	holder.name = "Helltide"
	v.world.add_child(holder)
	var mine := {"key": best[2], "at": place.origin, "holder": holder, "entry": null}
	spots.append(mine)
	var item := {"actor": actor, "position": place.origin, "rotation": place.basis.get_rotation_quaternion(), "under": holder, "groups": []}
	if best[0] == HARBINGER:
		item.groups = [LocalEvents._hash_of(HARBINGER)]
	elif v.get("devices") != null:
		v.devices.add({"facts": {actor: facts.get(actor, {})}})
		if not _opened.has(best[2]):      # (the one opened here in another turn is not this one)
			for u in v.devices._used_list().duplicate():
				if int(u.actor) in info.chests.map(func(c): return c[1]) and (u.at as Vector3).distance_to(place.origin) < 3.0:
					v.devices._used_list().erase(u)
		_opened[best[2]] = t
	_laying = true
	v._place_soon([item], func(out: Array):
		_laying = false
		if not out.is_empty():
			mine.entry = out[0]
		print("world events: the Helltide's %s %d at %s%s" % ["harbinger" if best[0] == HARBINGER else "chest", actor, place.origin.snapped(Vector3.ONE * 0.1),
			" for %d" % chest[0] if not chest.is_empty() else ""]))


var _opened := {}      # the spots whose chest stood already in this turn


func _drop(s: Dictionary) -> void:
	spots.erase(s)
	var v = play.view
	if is_instance_valid(s.holder):
		if v != null and is_instance_valid(v) and v.ambient != null and is_instance_valid(v.ambient):
			v.ambient.drop_holder(s.holder)
			if v.get("bodies") != null and is_instance_valid(v.bodies):
				v.bodies.drop_holder(s.holder)
		(s.holder as Node).queue_free()


# The falls and the purse are listened to.
func _listen() -> void:
	if not is_same(_heard, play.runner):
		_heard = play.runner
		_heard.posted.connect(_on_posted)
	if play.get("inventory") != null and not is_same(_bag, play.inventory) and play.inventory.has_signal("currency_changed"):
		_bag = play.inventory
		_money = (_bag.currencies as Dictionary).duplicate()
		_bag.currency_changed.connect(_on_money)


func _on_money(currency: int, amount: int) -> void:
	var more := amount - int(_money.get(currency, 0))
	_money[currency] = amount
	var w = kept_by.get("whispers") if kept_by != null else null
	if more > 0 and w != null and is_instance_valid(w):
		w.money(currency, more)


# OURS: what a foe slain in the Helltide leaves of its currency.
func _on_posted(type: int, params: Dictionary) -> void:
	if type != 89 or _here <= 0 or info.chests.is_empty() or _bag == null:
		return
	var rank := int(params.get("rarity", 0))
	var n := Rules.whole("helltide.cinders_each", 3) * (Rules.whole("helltide.cinders_rank_times", 4) if Ranks.is_elite(rank) or rank == Ranks.BOSS else 1)
	if n <= 0:
		return
	var currency := int(info.chests[0][2])
	var fell = play.runner._foes_gone.get(int(params.get("actor", -1)), [])
	var loot = play.get("loot")
	var ground = loot.get("ground") if loot != null else null
	if ground != null and is_instance_valid(ground) and fell is Array and not (fell as Array).is_empty() and ground.put_currency(currency, n, int(params.get("actor", -1)), fell[-1]):
		return
	_bag.add_currency(currency, n)


# ---- words ----

func _name_of(id: int) -> String:
	return _text(id, "Name")


func _title(quest: int) -> String:
	return _text(quest, "Name")


func _text(id: int, label: String) -> String:
	var k := "%d %s" % [id, label]
	if not _names.has(k):
		if Game.busy or Game.storage == null or not Game.storage.has_method("text"):
			return ""
		_names[k] = GameText.plain(String(Game.storage.text(id, label)))
	return _names[k]


func _word(otherwise: String, id: String, label: String) -> String:
	var t := _text(int(id), label)
	return t if t != "" else otherwise


func _say(head: String, text: String) -> void:
	if head != "" and play.get("progress") != null and is_instance_valid(play.progress) and play.progress.get("notice") != null:
		play.progress.notice.say(head, text)


# ---- the save ----

func to_save() -> Dictionary:
	var t := turn("helltide")
	var lately := {}
	for k in had:
		if int(had[k]) >= t:
			lately[k] = had[k]
	var opened := {}
	for k in _opened:
		if int(_opened[k]) >= t:
			opened[k] = _opened[k]
	return {"done": done.duplicate(), "had": lately, "opened": opened}


func from_save(d: Dictionary) -> void:
	done = {}
	had = {}
	_opened = {}
	for x in [["done", done], ["had", had], ["opened", _opened]]:
		var was = d.get(x[0])
		for k in (was if was is Dictionary else {}):
			x[1][String(k)] = int(was[k])
