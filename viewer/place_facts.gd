extends RefCounted
## What the records of places say of the world the hero is in, for the play scene (docs/11_worlds.md, "What the places' records say").
##
##   WorldDefinition (48)   nMonsterLevelOverride   the level of every monster of that world (31 worlds: 30, 40, 60, 70), whatever the hero's
##                          arDRLGFloors            the worlds that are floors of one dungeon, its own first (47 worlds have more than one)
##                          arDesignerFeatureFlags  what may happen in that world (416 worlds; the names' hashes): DesignerWorldFeatureFlagSubcondition asks for it
##                          arRegionBoundaries      {snoTerritory, arPoints}: the territories' outlines, in the world's metres (4 worlds)
##   Territory (92)         its text "Name" ("Dobrev Taiga"); the record itself holds a colour and nothing else
##   LevelAreaDefinition (22)  its text "Name", and rgbaMapTextColor: the colour that name is written in (white but for 4 areas)
##   SubzoneDefinition (80) snoTerritory; bOverrideZoneLoadingImages with tSubzoneStaticLoadingImages (35 dungeons): game_kind.gd keeps them
##
##   of(st, world)            worker: {level, floors, regions: [{territory, points}]}, kept; known(world): the same, {} until it is read
##                          dwFlags bit 12: a town. HYPOTHESIS: 83 areas have it, and those are the towns, their inns, gates and ways in (Kyovashad,
##                          Cerrigar, Ked Bardu, Zarbinzet). Bit 4 is set on strongholds and their bosses' rooms too. snoCampaignTownCondition (5
##                          areas): such a place is a town only while the condition holds (HYPOTHESIS)
##
##   title(st, areas, ...)    worker: what stands over the minimap in these level areas: {name, color}
const Rules = preload("res://viewer/rules.gd")
const WHITE := Color.WHITE

static var _worlds := {}
static var _towns := {}       # level area -> [a town, its condition]
static var _names := {}       # sno -> {name, color}
static var _lock := Mutex.new()


static func _sno(v) -> int:
	return int(v.sno) if v is Dictionary and v.get("sno") != null else -1


static func of_record(r) -> Dictionary:
	var out := {"level": 0, "floors": [], "regions": [], "features": []}
	if not (r is Dictionary):
		return out
	out.level = maxi(0, int(r.get("nMonsterLevelOverride", 0)))
	out.features = (r.arDesignerFeatureFlags as Array).map(func(f): return String(f).to_lower()) if r.get("arDesignerFeatureFlags") is Array else []
	for f in (r.get("arDRLGFloors") if r.get("arDRLGFloors") is Array else []):
		var w := _sno(f)
		if w > 0:
			out.floors.append(w)
	for b in (r.get("arRegionBoundaries") if r.get("arRegionBoundaries") is Array else []):
		if not (b is Dictionary) or _sno(b.get("snoTerritory")) <= 0 or not (b.get("arPoints") is Array):
			continue
		var pts := PackedVector2Array()
		for p in b.arPoints:
			if p is Array and p.size() > 1:
				pts.append(Vector2(p[0], p[1]))
		if pts.size() > 2:
			out.regions.append({"territory": _sno(b.snoTerritory), "points": pts})
	return out


static func of(st, world: int) -> Dictionary:
	var had := known(world)
	if not had.is_empty() or world <= 0:
		return had
	had = of_record(JSON.parse_string(st.record_json(world)))
	_lock.lock()
	_worlds[world] = had
	_lock.unlock()
	return had


static func known(world: int) -> Dictionary:
	_lock.lock()
	var had: Dictionary = _worlds.get(world, {})
	_lock.unlock()
	return had


## The territories round `at`, the smallest first: an outline may lie within another's (a stronghold's in its land's).
static func territories(place: Dictionary, at: Vector2) -> Array:
	var out := []
	for r in place.get("regions", []):
		if Geometry2D.is_point_in_polygon(at, r.points):
			var box := Rect2(r.points[0], Vector2.ZERO)
			for p in r.points:
				box = box.expand(p)
			out.append([box.get_area(), int(r.territory)])
	out.sort_custom(func(a, b): return a[0] < b[0])
	return out.map(func(x): return x[1])


const TOWN := 1 << 12

## Whether an area's record says it is a town: [it does, the condition that must hold or -1].
static func town_of(r) -> Array:
	if not (r is Dictionary):
		return [false, -1]
	return [int(r.get("dwFlags", 0)) & TOWN != 0, _sno(r.get("snoCampaignTownCondition"))]


## Worker: whether level area `sno` is a town now. `holds`: Callable(condition) -> bool.
static func town(st, sno: int, holds: Callable) -> bool:
	if sno <= 0:
		return false
	_lock.lock()
	var t = _towns.get(sno)
	_lock.unlock()
	if t == null:
		t = town_of(JSON.parse_string(st.record_json(sno)))
		_lock.lock()
		_towns[sno] = t
		_lock.unlock()
	return bool(t[0]) and (int(t[1]) <= 0 or bool(holds.call(int(t[1]))))


static func named(st, sno: int) -> Dictionary:
	if not _names.has(sno):
		var c := WHITE
		var r = JSON.parse_string(st.record_json(sno)) if sno > 0 else null
		if r is Dictionary and r.get("rgbaMapTextColor") is Array and r.rgbaMapTextColor.size() > 3 and int(r.rgbaMapTextColor[3]) > 0:
			c = Color8(int(r.rgbaMapTextColor[0]), int(r.rgbaMapTextColor[1]), int(r.rgbaMapTextColor[2]), int(r.rgbaMapTextColor[3]))
		_names[sno] = {"name": String(st.text(sno, "Name")) if sno > 0 else "", "color": c}
	return _names[sno]


## The name of where he stands: of the first of these level areas that has one, else of the territory round him, else of the territory
## its subzone belongs to (`of_zone`). HYPOTHESIS: the game goes from the narrower to the wider like that. {} when none has a name.
static func title(st, areas: Array, place: Dictionary, at: Vector2, of_zone := -1) -> Dictionary:
	for s in areas + territories(place, at) + [of_zone]:
		if int(s) > 0:
			var n := named(st, int(s))
			if n.name != "":
				return n
	return {}


## The dungeon's subzone of `world` (`dungeons`: world -> subzone): its own, or that of a world it is a floor with.
static func dungeon_of(dungeons: Dictionary, world: int) -> int:
	if dungeons.has(world):
		return int(dungeons[world])
	for w in known(world).get("floors", []):
		if dungeons.has(int(w)):
			return int(dungeons[int(w)])
	return -1
