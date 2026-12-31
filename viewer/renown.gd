extends RefCounted
# The regions' progress: renown (globals "zone_progress" 1004219, GlobalZoneProgressData).
#
#   var r := Renown.new(); r.take(Renown.read(storage))      (read on the worker)
#   r.mark("caches", "0x7e828767") -> {region, kind, points, title} or {} when it was known or is no region's
#   r.points(i), r.reached(i), r.can_claim(i, tier), r.claim(i, tier) -> what it gives {gold, xp, given: [[type, amount]]}
#   r.given(type) -> the amount of all rewards of a type taken: Renown.SKILL_POINT, POTION, PARAGON_POINT, OBOLS
#
# FROM THE RECORDS. A region's lists: camps and side quests (quests), dungeons (worlds), altars (gbidHiddenCaches), waypoints (level
# areas), arFogOfWar (a level area's snoFogOfWar). arPointsPerRewardThreshold: the renown each of the five rewards asks for; its rewards
# are arRewardData in the same order (their gold grows in it; the names of the reward records, _20 _60 _100 _80 _40, are older).
# TrackedReward.eType is named by arTrackedRewardStringLabels: 1 a skill point, 3 potion charges, 4 paragon points, 6 the most obols;
# flAmount how many. arWorldToDPOQuestList: the quest whose end is a dungeon's. An altar stands in "global_markers" with its gbid.
# HYPOTHESIS: arPointsPerDataType [40, 30, 10, 5, 100, 20] goes in the order of ORDER below; the files do not name it.
# HYPOTHESIS: an altar gives renown alone: the reward it names (HiddenCaches 331861) has eType -1, none, in all 160 records.
# OURS: the hero's save keeps it (the server's in the game); a dungeon's end is its boss's too (achievements.boss_ends_dungeon).

const GameText = preload("res://viewer/game_text.gd")
const GLOBALS := 21
const MAP_TEXTS := 67122
const SKILL_POINT := 1
const POTION := 3
const PARAGON_POINT := 4
const OBOLS := 6
const TRACKED := 3               # tFirstReward.eRewardType: snoTrackedReward
const GIZMO_ALTAR := 24
const ORDER := ["dungeons", "quests", "caches", "areas", "camps", "waypoints"]
const FIELDS := {"dungeons": "arDungeons", "quests": "arSideQuests", "caches": "gbidHiddenCaches", "areas": "arFogOfWar", "camps": "arCamps", "waypoints": "arWaypoints"}
const WORDS := {"dungeons": "RegionProgress_Icon_Dungeons", "quests": "RegionProgress_Icon_SideQuest", "caches": "RegionProgress_Icon_HiddenCache",
	"areas": "RegionProgress_Icon_FogOfWar", "camps": "RegionProgress_Icon_Camps", "waypoints": "RegionProgress_Icon_Waypoints"}
const TOASTS := {"dungeons": "RegionProgress_Toast_Dungeon", "quests": "RegionProgress_Toast_SideQuest", "caches": "RegionProgress_Toast_LostCache",
	"areas": "RegionProgress_Toast_FoW", "camps": "RegionProgress_Toast_Stronghold", "waypoints": "RegionProgress_Toast_Waypoint"}

signal changed

var regions: Array = []          # {key, title, lists: {kind: {id: true}}, tiers: [{at, gold, xp, given, words, rewards}], caches_name, caches_toast, caches_icon}
var worth := {}                  # kind -> renown
var words := {}                  # the list Map's texts by label
var altars := {}                 # world -> [{actor, at, id}]
var dungeon_of := {}             # quest -> world
var _where := {}                 # kind -> {id: region}

var done := {}                   # kind -> {id: true}: as text, so that a save gives it back
var tracked := {}                # reward records (TrackedReward, group 126) he has: a region's, or a quest's first end (tFirstTimeReward)
var taken := {}                  # region's key -> {tier: [[type, amount]]}


static func read(st) -> Dictionary:
	var out := {"regions": [], "worth": {}, "words": st.texts(MAP_TEXTS), "altars": {}, "dungeon_of": {}}
	var by_hash := {}
	for k in out.words:
		by_hash[GameText.token_hash(String(k))] = String(out.words[k])
	for e in st.toc_entries(GLOBALS):
		if String(e.name) == "zone_progress":
			var r = JSON.parse_string(st.record_json(int(e.id)))
			for g in (r.get("ptContent", []) if r is Dictionary else []):
				_regions(st, g, by_hash, out)
		elif String(e.name) == "global_markers":
			var r = JSON.parse_string(st.record_json(int(e.id)))
			for g in (r.get("ptContent", []) if r is Dictionary else []):
				for m in g.get("arGlobalMarkerActors", []):
					if int(m.get("eGizmoType", -1)) != GIZMO_ALTAR:
						continue
					for p in m.get("ptData", []):
						if p.has("gbidHiddenCache"):
							var wp: Array = m.tWorldTransform.wp
							var w := _sno(m.snoWorld)
							if not out.altars.has(w):
								out.altars[w] = []
							out.altars[w].append({"actor": _sno(m.snoActor), "at": Vector3(wp[0], wp[1], wp[2]), "id": _key(p.gbidHiddenCache)})
	return out


static func _regions(st, g: Dictionary, by_hash: Dictionary, out: Dictionary) -> void:
	for i in ORDER.size():
		out.worth[ORDER[i]] = int(g.arPointsPerDataType[i])
	for x in g.arWorldToDPOQuestList:
		for q in x.arQuests:
			out.dungeon_of[_sno(q)] = _sno(x.snoWorld)
	for z in g.arPerZoneData:
		var one := {"key": "", "title": "", "lists": {}, "tiers": [], "caches_name": String(by_hash.get(int(z.hHiddenCacheTypeNameOverride), "")),
			"caches_toast": String(by_hash.get(int(z.hHiddenCacheFloatingTextNameOverride), "")), "caches_icon": int(z.hHiddenCacheImageHandleOverride)}
		for kind in FIELDS:
			one.lists[kind] = {}
			for x in z[FIELDS[kind]]:
				one.lists[kind][_key(x)] = true
		for i in (z.arRewardData as Array).size():
			var d: Dictionary = z.arRewardData[i]
			var tier := {"at": int(g.arPointsPerRewardThreshold[i]), "gold": 0, "xp": int(d.nStaticXPAmount), "given": [], "words": [], "rewards": []}
			for r in [d.tFirstReward, d.tSecondReward]:
				tier.gold += int(r.nStaticGoldAmount)
				var sno := _sno(r.snoTrackedReward)
				if int(r.eRewardType) != TRACKED or sno <= 0:
					continue
				var t = JSON.parse_string(st.record_json(sno))
				var named: String = String(st.sno_info(sno).get("name", ""))      # "ZP_<region>_<number>"
				one.key = named.get_slice("_", 1)
				tier.rewards.append(sno)
				if t is Dictionary and int(t.eType) >= 0:
					tier.given.append([int(t.eType), int(t.flAmount)])
					tier.words.append(String(by_hash.get(int(g.arTrackedRewardStringLabels[int(t.eType)]), "")).replace("{s1}", str(int(t.flAmount))))
			if tier.gold > 0:
				tier.words.append(String(out.words.get("RegionProgress_Reward_Gold", "")).replace("{s1}", str(tier.gold)))
			one.tiers.append(tier)
		one.title = String(out.words.get("Zone" + one.key, one.key))
		out.regions.append(one)


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


# A record's number or a gbid ("0x7e828767") as text.
static func _key(v) -> String:
	return str(_sno(v)) if v is Dictionary else (String(v).to_lower() if v is String else str(int(v)))


## The FogOfWar a level area belongs to, -1 for none. On the worker.
static func fog_of(st, level_area: int) -> int:
	var r = JSON.parse_string(st.record_json(level_area)) if level_area > 0 else null
	return _sno(r.get("snoFogOfWar")) if r is Dictionary else -1


func take(d: Dictionary) -> void:
	regions = d.regions
	worth = d.worth
	words = d.words
	altars = d.altars
	dungeon_of = d.dungeon_of
	_where = {}
	for kind in ORDER:
		_where[kind] = {}
		for i in regions.size():
			for id in regions[i].lists[kind]:
				_where[kind][id] = i


## A deed: the first time it adds its renown.
func mark(kind: String, id) -> Dictionary:
	var k := _key(id)
	if not (_where.get(kind, {}) as Dictionary).has(k) or (done.get(kind, {}) as Dictionary).has(k):
		return {}
	if not done.has(kind):
		done[kind] = {}
	done[kind][k] = true
	var i := int(_where[kind][k])
	changed.emit()
	return {"region": i, "kind": kind, "points": int(worth[kind]), "title": regions[i].caches_toast if kind == "caches" and regions[i].caches_toast != "" else String(words.get(TOASTS[kind], ""))}


## The end of a quest: a stronghold's, a side quest's or a dungeon's.
func quest_done(quest: int) -> Dictionary:
	for kind in ["camps", "quests"]:
		var m := mark(kind, quest)
		if not m.is_empty():
			return m
	return mark("dungeons", int(dungeon_of[quest])) if dungeon_of.has(quest) else {}


## The altar that stands at a place of a world, "" for none within `reach` m.
func altar_at(world: int, actor: int, at: Vector3, reach: float) -> String:
	var best := ""
	for a in altars.get(world, []):
		var far := at.distance_to(a.at)
		if int(a.actor) == actor and far <= reach:
			best = a.id
			reach = far
	return best


func count(i: int, kind: String) -> Vector2i:
	var of: Dictionary = regions[i].lists[kind]
	return Vector2i((done.get(kind, {}) as Dictionary).keys().filter(func(k): return of.has(k)).size(), of.size())


func points(i: int) -> int:
	var n := 0
	for kind in ORDER:
		n += count(i, kind).x * int(worth[kind])
	return n


func most(i: int) -> int:
	return int(regions[i].tiers[-1].at)


func is_taken(i: int, tier: int) -> bool:
	return (taken.get(regions[i].key, {}) as Dictionary).has(str(tier))


func can_claim(i: int, tier: int) -> bool:
	return not is_taken(i, tier) and points(i) >= int(regions[i].tiers[tier].at)


func claim(i: int, tier: int) -> Dictionary:
	if not can_claim(i, tier):
		return {}
	var key := String(regions[i].key)
	if not taken.has(key):
		taken[key] = {}
	taken[key][str(tier)] = (regions[i].tiers[tier].given as Array).duplicate(true)
	for sno in regions[i].tiers[tier].rewards:
		tracked[int(sno)] = true
	changed.emit()
	return regions[i].tiers[tier]


## From what was taken alone: it is asked for before the records are read.
func given(type: int) -> int:
	var n := 0
	for key in taken:
		for tier in taken[key]:
			for g in taken[key][tier]:
				if int(g[0]) == type:
					n += int(g[1])
	return n


func to_save() -> Dictionary:
	var out := {"done": {}, "taken": taken.duplicate(true), "tracked": tracked.keys()}
	for kind in done:
		out.done[kind] = (done[kind] as Dictionary).keys()
	return out


func from_save(d: Dictionary) -> void:
	done = {}
	taken = {}
	tracked = {}
	for sno in (d.tracked if d.get("tracked") is Array else []):
		tracked[int(sno)] = true
	for kind in (d.done if d.get("done") is Dictionary else {}):
		if kind in ORDER and d.done[kind] is Array:
			done[kind] = {}
			for id in d.done[kind]:
				done[kind][String(id)] = true
	for key in (d.taken if d.get("taken") is Dictionary else {}):
		if d.taken[key] is Dictionary:
			taken[key] = {}
			for tier in d.taken[key]:
				taken[key][String(tier)] = (d.taken[key][tier] as Array).filter(func(g): return g is Array and g.size() == 2) if d.taken[key][tier] is Array else []
	changed.emit()
