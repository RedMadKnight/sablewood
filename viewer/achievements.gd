extends RefCounted
# The achievements ("Wyzwania"): what is asked, how far the hero is, what he earned. The records: AchievementDefinition (group 99),
# their tree in the ChallengeDefinition "Global" (910070), texts in "Achievement_<name>" and "Challenge_Global".
#
#   var d := Achievements.read(storage)      on the worker
#   var a := Achievements.new(); a.take(d)
#   a.hear("killed", facts)                  a happening of player_events.gd, with what facts_now() adds
#   a.earned.connect(func(id): ...)          a.near.connect(func(id): ...)
#   a.progress(id) -> {done, need, parts: [{text, done, have, need}]}
#
# HOW A CRITERION COUNTS (arCriteriaList). tAdvanceEvent adds to it until uNecessaryQuantity. An event compares its uOperand when
# bUsesOperand is 1. Its arModifier: those of eOperandType 0 must all hold, of those of eOperandType 1 one (HYPOTHESIS, from the
# texts: "zombie, ghosts or skeletons" are type 1). tStartEvent opens an attempt, which ends after uTimerDuration seconds (0: with
# tFailEvent or the next start); outside one nothing counts. uMinRequiredCriteria of the criteria are enough, 0: all.
# Flags of the achievement, by what their holders have in common (HYPOTHESIS): 2 the criteria fill one count together ("666 demons,
# fallen or goatmen"), 4 hidden, a helper of others or a surprise. Of a criterion: 8 it is not shown; 1 or 2, those of an attempt:
# they must be filled in the same one.
# THE EVENTS. eId and eNecessaryCondition are numbers without names in the files; the meanings below (EVENT_*, _holds) come from
# comparing the 981 records with their texts and the kinds of records they name: HYPOTHESIS each. A condition that is not known, or
# that this game cannot answer, does not hold: such a criterion never counts, nothing is guessed (untold()).
# OURS: the server keeps the progress and gives the rewards; here the account's part of the save does.

signal earned(id: int)
signal near(id: int)
signal changed

const Ranks = preload("res://viewer/ranks.gd")
const Rules = preload("res://viewer/rules.gd")
const GameText = preload("res://viewer/game_text.gd")

const GROUP := 99
const SUBZONES := 80
const GLOBAL := 910070
const TREE_TEXTS := "Challenge_Global"
const FLAG_ONE_COUNT := 2
const FLAG_HIDDEN := 4
const FLAG_QUIET := 16
const CATEGORY_WHEN_EARNED := 4      # HYPOTHESIS: the feats' and the legacy's categories: only what was earned is listed
const PLATFORM_HERE := 1             # HYPOTHESIS: of uPlatformFlags 31; 2, 4 and 8 alone are the consoles' own lists
const CRITERION_UNSHOWN := 8
const CRITERION_ONE_ATTEMPT := 3
const POTION_POWER := 33507          # PotionDrink, the power the potion's achievements name
const GIZMO_WAYPOINT := 4
const SUBZONE_DUNGEON := 2           # SubzoneDefinition.eType of the 608 "DGN_", "PIT_", ... ones
const REWARDS := {0: "title", 1: "item", 2: "currency", 7: "product", 9: "emblem"}   # tType, by the field that is filled
# eZone -> the ZoneDefinition a subzone names in snoZoneParent: by the texts of the criteria that ask eZone
const ZONES := {"Scosglen": 0, "Fractured_Peaks": 1, "Dry_Steppes": 2, "Kehjistan": 3, "Hawezar": 4, "Nahantu": 5, "Skovos": 6}

const EVENT_WORN := 1
const EVENT_GOT := 2
const EVENT_SALVAGED := 3
const EVENT_CRAFTED := 4
const EVENT_GOLD := 5
const EVENT_FULL_SET := 6
const EVENT_BROKE := 7
const EVENT_CURRENCY := 8
const EVENT_TEMPERED := 15
const EVENT_POTION := 9
const EVENT_KILL := 101
const EVENT_KILL_FAMILY := 102
const EVENT_KILL_ELITE := 103
const EVENT_KILL_BY := 108
const EVENT_EARNED := 200
const EVENT_POWER := 201
const EVENT_SOCKET := 303
const EVENT_GAMBLED := 304
const EVENT_IMPRINTED := 306
const EVENT_LEVEL := 401
const EVENT_CAMPAIGN_QUEST := 403
const EVENT_QUEST := 404
const EVENT_DUNGEON_DONE := 405
const EVENT_REGION := 407
const EVENT_DUNGEON_ENTERED := 410
const EVENT_ALTAR := 412
const EVENT_PARAGON_NODE := 416
const EVENT_REPUTATION := 422
const EVENT_PARAGON_LEVEL := 427
const EVENT_RECIPE := 423
const EVENT_DIED := 501
const EVENT_SPENT := 509
const EVENT_OPENED := 516
const EVENT_GIZMO := 3001
const EVENT_SCRIPTED := 3002
const EVENTS := [1, 2, 3, 4, 5, 6, 7, 8, 9, 15, 101, 102, 103, 108, 200, 201, 303, 304, 306, 401, 403, 404, 405, 407, 410, 412, 416, 422, 423, 427,
	501, 509, 516, 3001]
const PlaceFacts = preload("res://viewer/place_facts.gd")
const HEARD := ["killed", "broke", "gained", "thing_got", "worn", "did_salvage", "crafted", "did_socket", "did_imprint", "bought", "level", "paragon_level",
	"paragon_changed", "quest_done", "world", "zone", "used_altar", "used_waypoint", "used_chest", "used_harvest", "used_shrine", "reputation",
	"potion_drunk", "power_used", "died"]      # of player_events.gd: those events_of() knows
const AT_LEAST := [EVENT_LEVEL, EVENT_PARAGON_LEVEL]      # a level passed is a level reached
const CONDITIONS := [1, 2, 3, 4, 9, 101, 104, 111, 201, 214, 216, 217, 304, 307, 308, 315, 316, 320, 322, 323, 324, 404, 803, 804, 805, 806, 1002]

var all := {}                # id -> {name, title, desc, short, points, flags, min, image, group, region, platform, linked, crits, rewards}
var tree: Array = []         # [{id, name, flags, list, parts: [...]}]
var dungeons := {}           # world -> its dungeon's subzone
var dungeon_names := {}      # a dungeon's subzone by its name
var zone_of_area := {}       # level area -> eZone
var zone_of_world := {}      # world -> eZone
var have := {}               # id -> {criterion's uID: count}
var when := {}               # id -> the time it was earned
var _by_event := {}          # eId -> [[id, crit, "start" | "advance" | "fail"], ...]
var _attempts := {}          # [id, uID] -> the msec it ends, or INF
var _told_near := {}
var _depth := 0
var clock := Callable()      # () -> msec, for the checks


# ---- the records ----

static func read(st) -> Dictionary:
	var state := {}
	while not step(st, state, 1000):
		pass
	return state.out


# A part of the reading, about `ms` long: true when all is read (state.out). In parts, so that the world's own reading is not held up.
static func step(st, state: Dictionary, ms: int) -> bool:
	var till := Time.get_ticks_msec() + ms
	if state.is_empty():
		state["out"] = {"all": {}, "tree": [], "dungeons": {}, "dungeon_names": {}, "areas": {}, "worlds": {}}
		state["ids"] = []
		state["subzones"] = []
		var g = JSON.parse_string(st.record_json(GLOBAL))
		if not (g is Dictionary):
			return true
		state.out.tree = _categories(st, g.get("arCategories", []), state.ids, _texts(st, TREE_TEXTS))
		for e in st.toc_entries(SUBZONES):
			state.subzones.append([int(e.id), String(e.name)])
	while not (state.ids as Array).is_empty():             # those of the lists, and those they ask for, which stand in none
		if Time.get_ticks_msec() > till:
			return false
		var id := int((state.ids as Array).pop_back())
		if state.out.all.has(id):
			continue
		var a := _achievement(st, id)
		if a.is_empty():
			continue
		state.out.all[id] = a
		for c in a.crits:
			if int(c.advance.id) == EVENT_EARNED and int(c.advance.operand) > 0:
				state.ids.append(int(c.advance.operand))
	while not (state.subzones as Array).is_empty():
		if Time.get_ticks_msec() > till:
			return false
		var e: Array = (state.subzones as Array).pop_back()
		_subzone(state.out, int(e[0]), String(e[1]), JSON.parse_string(st.record_json(int(e[0]))))
	return true


static func _subzone(out: Dictionary, id: int, name: String, z) -> void:
	if not (z is Dictionary):
		return
	var parent := String((z.snoZoneParent as Dictionary).get("name", "")) if z.get("snoZoneParent") is Dictionary else ""
	var world := _sno(z.get("snoPrimaryWorld"))
	var dungeon := int(z.get("eType", 0)) == SUBZONE_DUNGEON      # the others are the open country: its world holds many zones
	if dungeon:
		out.dungeon_names[name] = id
		if world > 0:
			out.dungeons[world] = id
	if ZONES.has(parent):
		if world > 0 and dungeon:
			out.worlds[world] = ZONES[parent]
		for a in z.get("arLevelAreas", []):
			if _sno(a) > 0:
				out.areas[_sno(a)] = ZONES[parent]


static func _categories(st, list: Array, ids: Array, names: Dictionary) -> Array:
	var out := []
	for c in list:
		var n := int(c.get("dwID", 0))
		var own := []
		for a in c.get("arAchievementSnos", []):
			if _sno(a) > 0:
				own.append(_sno(a))
		ids.append_array(own)
		out.append({"id": n, "name": String(names.get("Challenge_Category_%d" % n, "")), "flags": int(c.get("uFlags", 0)), "list": own,
			"parts": _categories(st, c.get("arCategories", []), ids, names)})
	return out


static func _achievement(st, id: int) -> Dictionary:
	var r = JSON.parse_string(st.record_json(id))
	if not (r is Dictionary) or not (r.get("arCriteriaList") is Array):
		return {}
	var a := {"name": String(st.sno_info(id).get("name", "")), "title": String(st.text(id, "Name")), "desc": String(st.text(id, "Desc")),
		"short": String(st.text(id, "DescShort")), "points": int(r.get("uPointsValue", 0)), "flags": int(r.get("uFlags", 0)),
		"min": int(r.get("uMinRequiredCriteria", 0)), "image": int(r.get("hImage", 0)), "splash": int(r.get("hSplashImage", 0)),
		"group": int(r.get("eCampaignReleaseGroup", 0)), "region": int(r.get("eRegionLimitation", 0)), "platform": int(r.get("uPlatformFlags", 0)),
		"tier": int(r.get("tAchievementTier", 0)), "over": _sno(r.get("snoSupersedes")), "linked": [], "crits": [], "rewards": []}
	for l in r.get("arLinkedAchievements", []):
		a.linked.append(_sno(l))
	for c in r.arCriteriaList:
		var u := int(c.get("uID", 0))
		a.crits.append({"id": u, "need": maxi(1, int(c.get("uNecessaryQuantity", 1))), "flags": int(c.get("uFlags", 0)),
			"text": String(st.text(id, "Crit_%d" % u)), "start": _event(c.get("tStartEvent")), "advance": _event(c.get("tAdvanceEvent")),
			"fail": _event(c.get("tFailEvent")), "seconds": float((c.get("tStartEvent") as Dictionary).get("uTimerDuration", 0)) if c.get("tStartEvent") is Dictionary else 0.0})
	for w in r.get("arRewardList", []):
		var kind := String(REWARDS.get(int(w.get("tType", -1)), ""))
		var field := {"title": "snoPlayerTitle", "item": "snoItem", "product": "snoStoreProduct", "emblem": "snoEmblem"}.get(kind, "") as String
		var sno := _sno(w.get(field)) if field != "" else -1
		if kind == "" or (sno <= 0 and kind != "currency"):
			continue
		a.rewards.append({"id": int(w.get("uID", 0)), "kind": kind, "sno": sno, "currency": int(w.get("tCurrency", 0)), "count": maxi(1, int(w.get("uQuantity", 1))),
			"name": String(st.text(sno, "Name")) if sno > 0 else ""})
	return a


static func _event(e) -> Dictionary:
	if not (e is Dictionary):
		return {"id": 0, "operand": 0, "compares": false, "mods": []}
	return {"id": int(e.get("eId", 0)), "operand": int(e.get("uOperand", 0)), "compares": int(e.get("bUsesOperand", 0)) == 1, "mods": _mods(e.get("arModifier", []))}


static func _mods(list) -> Array:
	var out := []
	for m in (list if list is Array else []):
		out.append({"cond": int(m.get("eNecessaryCondition", -1)), "any": int(m.get("eOperandType", 0)) == 1, "sno": _sno(m.get("snoname")),
			"operand": int(m.get("uOperand", 0)), "val": int(m.get("uVal", 0)), "zone": int(m.get("eZone", 0)), "slot": int(m.get("eSlot", 0)),
			"node_rarity": int(m.get("eParagonNodeRarity", 0)), "nested": _mods(m.get("arNestedModifier", []))})
	return out


static func _texts(st, list: String) -> Dictionary:
	for e in st.toc_entries(42):
		if String(e.name) == list:
			var t = st.texts(int(e.id))
			return t if t is Dictionary else {}
	return {}


static func _sno(v) -> int:
	if v is Dictionary:
		return int(v.get("sno", -1))
	return int(v) if v is float or v is int else -1


func take(d: Dictionary) -> void:
	all = d.all
	tree = d.tree
	dungeons = d.dungeons
	dungeon_names = d.dungeon_names
	zone_of_area = d.areas
	zone_of_world = d.worlds
	_by_event = {}
	for id in all:
		for c in all[id].crits:
			for part in ["start", "advance", "fail"]:
				var e: Dictionary = c[part]
				if int(e.id) > 0:
					if not _by_event.has(int(e.id)):
						_by_event[int(e.id)] = []
					(_by_event[int(e.id)] as Array).append([id, c, part])


# ---- counting ----

## A happening of player_events.gd (`what`, `facts`), with `more`: what holds of the hero now (player_progress.gd facts_now).
func hear(what: String, facts: Dictionary, more := {}) -> void:
	for e in events_of(what, facts, more):
		post(int(e[0]), (e[1] as Dictionary).merged(more), int(e[2]) if (e as Array).size() > 2 else 1)


## The records' events a happening stands for: [[eId, facts, amount], ...]; "op" of the facts is what uOperand is compared with.
func events_of(what: String, f: Dictionary, now := {}) -> Array:
	match what:
		"killed":
			var by: Dictionary = f.get("by", {})
			var k := {"actor": int(f.actor), "family": int(f.get("family", -1)), "rarity": int(f.get("rarity", 0)), "power": int(by.get("power", -1)),
				"damage_type": int(by.get("damage_type", -1)), "crit": by.get("crit") == true}
			var out := [[EVENT_KILL, k.merged({"op": k.actor})], [EVENT_KILL_FAMILY, k.merged({"op": k.family})], [EVENT_KILL_BY, k]]
			if Ranks.counts_as_elite(int(k.rarity)):
				out.append([EVENT_KILL_ELITE, k])      # HYPOTHESIS: a boss too
			if f.get("ends_dungeon", -1) > 0:
				out.append([EVENT_DUNGEON_DONE, {"op": int(f.ends_dungeon), "subzone": int(f.ends_dungeon)}])
			return out
		"broke":
			return [[EVENT_BROKE, {"actor": int(f.actor)}]]
		"gained":
			var out := [[EVENT_CURRENCY, {"op": int(f.currency)}, int(f.amount)]]
			if int(f.currency) == 0:
				out.append([EVENT_GOLD, {}, int(f.amount)])
			return out
		"thing_got":
			return [[EVENT_GOT, _thing(f)]]
		"worn":
			var out := [[EVENT_WORN, _thing(f).merged({"op": int(f.get("body", -1))}, true)]]
			if int(now.get("worn_least", -1)) >= 0:
				out.append([EVENT_FULL_SET, {"op": int(now.worn_least), "iqm": int(now.get("worn_modifier", -1))}])
			return out
		"did_salvage":
			var t := _thing(f)
			return [[EVENT_SALVAGED, t.merged({"op": t.get("iql", -1)}, true)]]
		"crafted":
			var r := {"op": int(f.get("recipe", -1))}
			match String(f.get("kind", "")):
				"temper":
					return [[EVENT_TEMPERED, _thing(f)]]
				"masterwork":
					return []
				"cube":
					return [[EVENT_RECIPE, r]]
				"potion":
					return [[EVENT_POTION, r]]
			return [[EVENT_CRAFTED, _thing(f)]]
		"did_socket":
			return [[EVENT_SOCKET, _thing(f)]]
		"did_imprint":
			return [[EVENT_IMPRINTED, _thing(f)]]
		"bought":
			return [[EVENT_GAMBLED, _thing(f)]] if f.get("gambler") == true else []
		"level":
			return [[EVENT_LEVEL, {"op": int(f.level)}]]
		"paragon_level":
			return [[EVENT_PARAGON_LEVEL, {"op": int(f.level)}]]
		"paragon_changed":
			return [[EVENT_PARAGON_NODE, {}]]
		"quest_done":
			var out := [[EVENT_CAMPAIGN_QUEST, {"op": int(f.quest)}], [EVENT_QUEST, {"op": int(f.quest)}]]
			# HYPOTHESIS: the table ScriptedAchievementEvents names 30 events "Hidden_Achiev_<quest>": that quest's end
			if String(f.get("name", "")) != "":
				out.append([EVENT_SCRIPTED, {"op": GameText.token_hash("Hidden_Achiev_" + String(f.name))}])
			if int(f.get("dungeon", -1)) > 0:
				out.append([EVENT_DUNGEON_DONE, {"op": int(f.dungeon), "subzone": int(f.dungeon)}])
			return out
		"world":
			var d := PlaceFacts.dungeon_of(dungeons, int(f.world))
			return ([[EVENT_DUNGEON_ENTERED, {"op": d, "subzone": d}]] if d > 0 else []) + [[EVENT_REGION, {}]]
		"zone":
			return [[EVENT_REGION, {}]]
		"used_altar":
			return [[EVENT_ALTAR, {}]] if f.get("new") == true else []
		"used_waypoint":
			return [[EVENT_GIZMO, {"op": GIZMO_WAYPOINT}]] if f.get("new") == true else []
		"used_chest", "used_harvest", "used_shrine":
			return [[EVENT_OPENED, {"op": int(f.actor), "gizmo": int(f.actor)}]]
		"reputation":
			return [[EVENT_REPUTATION, {"op": int(f.reputation), "reputation_level": int(f.level)}]]
		"potion_drunk":
			return [[EVENT_POWER, {"op": POTION_POWER, "power": POTION_POWER}]]
		"power_used":
			var p := int(f.power)
			var out := [[EVENT_POWER, {"op": p, "power": p}]]
			if float(f.get("spent", 0.0)) >= 1.0:
				out.append([EVENT_SPENT, {"power": p}, int(f.spent)])
			return out
		"died":
			return [[EVENT_DIED, {}]]
	return []


static func _thing(f: Dictionary) -> Dictionary:
	return {"op": int(f.get("sno", -1)), "item": int(f.get("sno", -1)), "item_type": int(f.get("type", -1)), "iql": int(f.get("iql", -1)), "iqm": int(f.get("iqm", -1))}


## One of the records' events, `amount` times.
func post(event: int, facts: Dictionary, amount := 1) -> void:
	if not _by_event.has(event) or amount <= 0 or _depth > 8:
		return
	_depth += 1
	var now := _now()
	var began := {}
	var hits := []
	for l in _by_event[event]:
		var id: int = l[0]
		if when.has(id) or not _matches(l[1][l[2]], event, facts):
			continue
		match String(l[2]):
			"start":
				_begin(id, l[1], now, event != int(l[1].advance.id))
			"fail":
				if not _attempts.has([id, l[1].id]) or int(l[1].start.id) != event:
					_drop(id, l[1])
			"advance":
				hits.append(l)
	for l in hits:
		if when.has(l[0]):
			continue
		var id: int = l[0]
		var c: Dictionary = l[1]
		if int(c.start.id) > 0 and not _running(id, c, now):
			continue
		if not have.has(id):
			have[id] = {}
		var was := int(have[id].get(c.id, 0))
		if was >= int(c.need):
			continue
		have[id][c.id] = mini(int(c.need), was + amount)
		began[id] = true
	for id in began:
		_look(id)
	if not began.is_empty():
		changed.emit()
	_depth -= 1


func _now() -> float:
	return float(clock.call()) if clock.is_valid() else float(Time.get_ticks_msec())


# An attempt begins. The same event may both begin and count ("45 foes in 8 s"): then only when none is running.
func _begin(id: int, c: Dictionary, now: float, anew: bool) -> void:
	if not anew and _running(id, c, now):
		return
	_drop(id, c)
	_attempts[[id, c.id]] = now + float(c.seconds) * 1000.0 if float(c.seconds) > 0.0 else INF


func _running(id: int, c: Dictionary, now: float) -> bool:
	var k := [id, c.id]
	if not _attempts.has(k):
		return false
	if now > float(_attempts[k]):
		_drop(id, c)
		return false
	return true


# An attempt is over: what was not filled in it is lost; what was stays, unless the criteria go together.
func _drop(id: int, c: Dictionary) -> void:
	_attempts.erase([id, c.id])
	if have.has(id) and (int(have[id].get(c.id, 0)) < int(c.need) or int(c.flags) & CRITERION_ONE_ATTEMPT):
		have[id].erase(c.id)


func _matches(e: Dictionary, event: int, facts: Dictionary) -> bool:
	if e.compares:
		var op = facts.get("op")
		if op == null or int(op) < 0:
			return false
		if (int(op) < int(e.operand)) if event in AT_LEAST else (int(op) != int(e.operand)):
			return false
	elif event == EVENT_REGION and (e.mods as Array).is_empty():
		return false        # "somewhere" says nothing: what it waits for is not in the record
	return _all_hold(e.mods, facts)


func _all_hold(mods: Array, facts: Dictionary) -> bool:
	var any := false
	var one := false
	for m in mods:
		var ok := _holds(m, facts)
		if m.any:
			any = true
			one = one or ok
		elif not ok:
			return false
	return one or not any


func _holds(m: Dictionary, f: Dictionary) -> bool:
	match int(m.cond):
		1: return int(f.get("item", -1)) == int(m.operand)
		2: return int(f.get("iql", -1)) == int(m.operand)
		3: return int(f.get("iql", -1)) >= int(m.operand)
		4: return int(f.get("item_type", -1)) == int(m.operand)
		9: return int(f.get("iqm", -1)) == int(m.operand)
		101: return int(f.get("family", -1)) == int(m.operand)
		104: return int(f.get("rarity", -1)) == int(m.operand)
		111: return int(f.get("actor", -1)) == int(m.operand)
		201: return int(f.get("power", -1)) == int(m.sno) and int(m.sno) > 0      # (uOperand is a hash where szName is given)
		214: return int(m.operand) in (f.get("weapon_slots", []) as Array)
		216: return int(f.get("damage_type", -1)) == int(m.operand)
		217: return f.get("crit") == true
		304: return int(f.get("class", -1)) == int(m.operand)
		307: return int(f.get("zone", -1)) == int(m.operand)
		308: return int(f.get("subzone", -1)) == int(m.operand)
		315: return f.get("hardcore") == true
		316: return f.get("hardcore") == false
		320: return 1 >= int(m.operand)                                          # the hero is alone here
		322: return int(f.get("world_tier", -1)) == int(m.operand)
		323: return int(f.get("world_tier", -1)) >= int(m.operand)
		324: return f.has("world_tier") and int(f.world_tier) < int(m.operand)
		404: return not (m.nested as Array).is_empty() and _all_hold(m.nested, f)
		803: return int(f.get("nodes", -1)) >= int(m.val)
		804: return int(f.get("legendary_nodes", -1)) >= int(m.val)
		805: return int(f.get("reputation_level", -1)) >= int(m.val)
		806: return int(f.get("reputation_level", -1)) > int(m.val)
		1002: return int(f.get("gizmo", -1)) == int(m.operand)
	return false


func _look(id: int) -> void:
	if when.has(id):
		return
	var p := progress(id)
	if p.done >= p.need:
		_earn(id)
		return
	# "AchievementNearCompletion": OURS, at which part of it; a count of one or two is never near
	if int(p.need) >= 5 and not _told_near.has(id) and float(p.done) >= float(p.need) * Rules.num("achievements.near", 0.9) and shown(id):
		_told_near[id] = true
		near.emit(id)


func _earn(id: int) -> void:
	when[id] = int(Time.get_unix_time_from_system())
	for k in _attempts.keys():
		if k[0] == id:
			_attempts.erase(k)
	earned.emit(id)
	post(EVENT_EARNED, {"op": id})
	for l in all[id].linked:              # the consoles' own names of the same deed
		if all.has(l) and not when.has(l):
			_earn(l)


# ---- what is shown ----

## {done, need, parts}: one count, or how many of the criteria are filled.
func progress(id: int) -> Dictionary:
	var a: Dictionary = all[id]
	var got: Dictionary = have.get(id, {})
	var parts := []
	var filled := 0
	var sum := 0
	var most := 0
	for c in a.crits:
		var n := mini(int(got.get(c.id, 0)), int(c.need))
		if when.has(id):
			n = int(c.need) if int(a.min) == 0 else n
		filled += 1 if n >= int(c.need) else 0
		sum += n
		most = maxi(most, int(c.need))
		if String(c.text) != "" and not (int(c.flags) & CRITERION_UNSHOWN):
			parts.append({"text": c.text, "have": n, "need": int(c.need), "done": n >= int(c.need)})
	var out := {"done": filled, "need": clampi(int(a.min), 1, (a.crits as Array).size()) if int(a.min) > 0 and not (a.crits as Array).is_empty() else maxi(1, (a.crits as Array).size()), "parts": parts}
	if int(a.flags) & FLAG_ONE_COUNT:
		out.need = int(a.min) if int(a.min) > 0 else maxi(1, most)
		out.done = mini(sum, out.need)
	elif (a.crits as Array).size() == 1:
		out.need = int(a.crits[0].need)
		out.done = sum
	if when.has(id):
		out.done = out.need
	return out


## Whether it stands in the lists: of this platform, without a region's limit, with a name, not hidden (a surprise once earned).
func shown(id: int) -> bool:
	if not all.has(id):
		return false
	var a: Dictionary = all[id]
	return String(a.title) != "" and int(a.region) == 0 and (int(a.platform) & PLATFORM_HERE) != 0 \
		and (not (int(a.flags) & FLAG_HIDDEN) or (when.has(id) and _surprise(a)))


# HYPOTHESIS: of the hidden ones the player is told of those that give a title and have no flag 16 ("Pech", "Dobrodziejstwo"); the
# rest are the game's own marks ("QST_Craft_Runewords achievement", "[PH] Hidden achievement to grant markings").
static func _surprise(a: Dictionary) -> bool:
	return not (int(a.flags) & FLAG_QUIET) and (a.rewards as Array).any(func(w): return w.kind == "title")


## The achievements of a category (and of its parts) that are to be seen.
func listed(category: Dictionary, flags := 0) -> Array:
	var out := []
	var f := flags | int(category.flags)
	for id in category.list:
		if shown(id) and (not (f & CATEGORY_WHEN_EARNED) or when.has(id)) and not out.has(id):
			out.append(id)
	for p in category.parts:
		for id in listed(p, f):
			if not out.has(id):
				out.append(id)
	return out


func points() -> Vector2i:
	var out := Vector2i.ZERO
	var seen := {}
	for c in tree:
		for id in listed(c):
			if not seen.has(id):
				seen[id] = true
				out += Vector2i(int(all[id].points) if when.has(id) else 0, int(all[id].points))
	return out


func recent(most := 5) -> Array:
	var out := when.keys().filter(shown)
	out.sort_custom(func(x, y): return int(when[x]) > int(when[y]) or (int(when[x]) == int(when[y]) and x > y))
	return out.slice(0, most)


## Achievements that cannot be earned here, with the events and conditions that this game does not tell: {id: ["event 21", ...]}.
func untold() -> Dictionary:
	var out := {}
	for id in all:
		var why := {}
		for c in all[id].crits:
			for part in ["start", "advance"]:
				var e: Dictionary = c[part]
				if part == "start" and int(e.id) == 0:
					continue
				if not (int(e.id) in EVENTS):
					why["event %d" % int(e.id)] = true
				for m in e.mods:
					if not m.any and not (int(m.cond) in CONDITIONS):
						why["condition %d" % int(m.cond)] = true
		if not why.is_empty():
			out[id] = why.keys()
	return out


# ---- the save ----

func to_save() -> Dictionary:
	var h := {}
	for id in have:
		if not when.has(id) and not (have[id] as Dictionary).is_empty():
			var kept := {}
			for u in have[id]:
				if not _attempts.has([id, u]):      # an attempt does not outlive the game
					kept[str(u)] = int(have[id][u])
			if not kept.is_empty():
				h[str(id)] = kept
	var w := {}
	for id in when:
		w[str(id)] = int(when[id])
	return {"have": h, "when": w}


func from_save(d: Dictionary) -> void:
	have = {}
	when = {}
	_attempts = {}
	var h = d.get("have")
	if h is Dictionary:
		for id in h:
			if h[id] is Dictionary:
				have[int(id)] = {}
				for u in h[id]:
					have[int(id)][int(u)] = int(h[id][u])
	var w = d.get("when")
	if w is Dictionary:
		for id in w:
			when[int(id)] = int(w[id])
