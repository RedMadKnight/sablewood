extends RefCounted
# A world's map as its records give it: where a place of the world stands on it, its pictures, the veils of its areas, roads and waypoints.
#
# WorldDefinition.fHasZoneMap says that a world has one, tZoneMapParams how it is laid:
#   vecZoneArtCenter       where the world's (0, 0) stands on the sheet, in its pixels (the sheet is 4096 wide and high, the size of the
#                          templates FixedGridMap_Template and MapArt_Template of the dialog Map, 4015)
#   flZoneArtScale         the sheet's pixels in a metre: 4096 / (nGridSystemZoneMapFieldWidth * flGridSize)
#   the sheet is turned by 45 degrees: x right = y - x, y down = x + y. Measured, no record says it: 47 waypoints against their areas' veils,
#   and the scenes' own masks (mmap_*) round Kyovashad against the picture: best with no shift at all
#   nGridSystemZoneMapField...   the sheet's squares, each a texture zmap_<world>_<x>_<y>
#   arGridSecretTextures   pictures that take a square's place while their conditions hold (unk_2cfa560 1) or do not (0): by the textures'
#                          names, ..._cc<condition> and ..._ccnot<condition>. HYPOTHESIS: of several the last
#   arFogOfWar             an area's veil (LevelArea.snoFogOfWar names it): a mask, and the part of the sheet it lies on
#   snoFoWMaskOverlay      what is seen over the land that was not discovered, as large as the sheet
#   flZoneBaseScale, flZoneZoomScaleMax, arZoomBreakpoints, nDefaultZoomBreakpoint    HYPOTHESIS: the screen's pixels for one of the
#                          sheet's, farthest and nearest; the steps between them; the one the map is opened with
# GlobalRoadData.arGlobalRoadSplines: the roads {arWorldPoints, eRoadType, snoCondition}, GlobalUIData.tRoadProps[type] their look.
# snoMagMaxBoxMap        the whole sheet as one picture: what is seen until the squares are read
# unk_f373e7a, unk_7ed5974   HYPOTHESIS: the parts of the zoom from which the marks of the class 2 and 1 are seen (DungeonArchetypeData
#                          eIconZoomClass: 2 the bosses' and capstones', 1 the others): in the land they are 0.3 and 0.6, two of its very steps
# flZoneTownScale        HYPOTHESIS: the part of the zoom from which the towns' names stand there in place of the lands' (0.33; 1 in worlds without towns)
# FogOfWar (group 123), 469 records: szUITextName, the control of the dialog with the town's name, and snoLevelArea, that town; both on 7 of them
#   alone, nothing in the others but nDummy. So the record is a name that others meet by: World.arFogOfWar gives its mask, LevelArea.snoFogOfWar
#   and GlobalMarkerActor.snoFogOfWar what lies under it. HYPOTHESIS: a town's name is not told before its veil is lifted.
# GlobalMarkerActor {eGizmoType, snoActor, snoFogOfWar, snoCampaignEnableCondition, ptData}: the places the map marks (read_marks).
# unk_48aa0cd, unk_77999b9, unk_341cf9b and unk_4e79635 are not read: no meaning found.
# Everything here is for a thread that is not the main one; ui_world_map.gd keeps it on the disk (Game.kept_as).

const UiDialog = preload("res://viewer/ui_dialog.gd")
const GameText = preload("res://viewer/game_text.gd")
const PlaceFacts = preload("res://viewer/place_facts.gd")
const SIDE := 4096.0
const GROUP_TEXTURES := 44
const GROUP_GLOBALS := 21
const ROADS := "Roads"
const MARKERS := "global_markers"
const GROUP_TABLES := 20
const GROUP_CHAINS := 96
const GROUP_SUBZONES := 80
const STRONGHOLD := 2           # eQuestChainType
const ARCHETYPES := "DungeonArchetypes"
const LIST_MAP := 67122
const PORTAL := 2               # GlobalMarkerActor.eGizmoType
const WAYPOINT := 4
const ALTAR := 24
# the pictures' names in the game's table of images (as its texts write them: {icon:Marker_Camp_NotCleared})
const CAMP := "Marker_Camp_NotCleared"
const CAMP_WON := "Marker_Camp_Cleared"
const PIN := "Marker_CustomPin"
const EVENT := "Marker_LocalEvent"
const SPLINES := "\"arGlobalRoadSplines\":"

static var _pictures := {}      # world's name -> {Vector2i: texture}


static func _sno(v) -> int:
	return int((v as Dictionary).get("sno", -1)) if v is Dictionary else -1


## {} for a world without a map. Its pictures (read_pictures), marks (read_marks) and roads (read_roads) are read apart.
static func read(st, world: int) -> Dictionary:
	var said := String(st.record_json(world)) if world > 0 else ""
	var w = JSON.parse_string(said) if said != "" else null
	if not (w is Dictionary) or int(w.get("fHasZoneMap", 0)) == 0 or not (w.get("tZoneMapParams") is Dictionary):
		return {}
	var z: Dictionary = w.tZoneMapParams
	var out := {"world": world, "name": String(st.sno_info(world).get("name", "")), "center": Vector2(z.vecZoneArtCenter[0], z.vecZoneArtCenter[1]), "scale": float(z.flZoneArtScale),
		"squares": Vector2i(int(z.nGridSystemZoneMapFieldWidth), int(z.nGridSystemZoneMapFieldHeight)), "overlay": _sno(z.get("snoFoWMaskOverlay")),
		"far": float(z.flZoneBaseScale), "near": float(z.flZoneZoomScaleMax), "steps": (z.arZoomBreakpoints as Array).map(func(x): return float(x)),
		"step": int(z.nDefaultZoomBreakpoint), "towns_from": float(z.get("flZoneTownScale", 0.0)), "whole": _sno(z.get("snoMagMaxBoxMap")),
		"classes": {2: float(z.get("unk_f373e7a", 0.0)), 1: float(z.get("unk_7ed5974", 0.0))},
		"pictures": {}, "secret": {}, "veils": {}, "labels": {}, "roads": [], "marks": [], "territories": [], "title": String(st.text(world, "Name"))}
	if out.squares.x <= 0 or out.squares.y <= 0:
		return {}
	for g in z.get("arGridSecretTextures", []):
		out.secret[Vector2i(int(g.nX), int(g.nY))] = (g.arSecretTextures as Array).map(func(t): return {"picture": _sno(t.get("snoSecretTexture")),
			"if": (t.arCampaignConditions as Array).map(func(c): return [_sno(c.get("snoCampaignCondition")), int(c.get("unk_2cfa560", 1)) != 0])})
	for f in z.get("arFogOfWar", []):
		if _sno(f.get("snoFoW")) > 0 and _sno(f.get("snoTexture")) > 0:
			if not out.veils.has(_sno(f.snoFoW)):
				out.veils[_sno(f.snoFoW)] = []
			out.veils[_sno(f.snoFoW)].append({"mask": _sno(f.snoTexture), "at": Rect2(f.vecWorldOffset[0], f.vecWorldOffset[1], f.vecWorldSize[0], f.vecWorldSize[1])})
	for id in out.veils:
		var r = JSON.parse_string(st.record_json(int(id)))
		if r is Dictionary and String(r.get("szUITextName", "")) != "":
			out.labels[String(r.szUITextName)] = int(id)
	var borders: Array = PlaceFacts.of_record(w).get("regions", [])
	var lands := _lands(st) if not borders.is_empty() else {}
	for r in borders:
		var line := PackedVector2Array()
		for p in r.points:
			line.append(place(out, p))
		out.territories.append({"territory": int(r.territory), "name": String(st.text(int(r.territory), "Name")), "line": line, "land": String(lands.get(int(r.territory), ""))})
	return out


# A territory -> the name of the land it is of: that of the subzones that lie in it (SubzoneDefinition.snoTerritory and snoZoneParent, a Zone with
# its text "Name"). All 90 of Sanctuary have one and no more.
static func _lands(st) -> Dictionary:
	var out := {}
	for e in st.toc_entries(GROUP_SUBZONES):
		var z := _dict(JSON.parse_string(st.record_json(int(e.id))))
		if _sno(z.get("snoTerritory")) > 0 and _sno(z.get("snoZoneParent")) > 0 and not out.has(_sno(z.snoTerritory)):
			out[_sno(z.snoTerritory)] = String(st.text(_sno(z.snoZoneParent), "Name"))
	return out


## The smallest territory round a place of the sheet, {} for none.
static func territory(map: Dictionary, at: Vector2) -> Dictionary:
	var got := {}
	var least := INF
	for t in map.get("territories", []):
		var r := Rect2(t.line[0], Vector2.ZERO)
		for p in t.line:
			r = r.expand(p)
		if r.get_area() < least and r.has_point(at) and Geometry2D.is_point_in_polygon(at, t.line):
			got = t
			least = r.get_area()
	return got


## Square -> texture.
static func read_pictures(st, name: String) -> Dictionary:
	return _pictures_of(st, name)


## The whole sheet as one picture, some 400 wide at least; null for none.
static func read_whole(st, map: Dictionary) -> Image:
	for level in [4, 2, 1, 0]:
		var d: Dictionary = st.texture_image(int(map.whole), level, false) if int(map.whole) > 0 else {}
		if not d.is_empty() and (int(d.width) >= 400 or level == 0):
			return Image.create_from_data(int(d.width), int(d.height), false, Image.FORMAT_RGBA8, d.rgba)
	return null


## What the map can mark in world `world`: [{kind, at, icon, icon_used, locked_icon, unlocked_if, name, about, fog, if: [conditions], class, actor, level_area, quests}].
##   "waypoint"  eGizmoType 4: icon is the actor's hMinimapIcon, icon_used (HYPOTHESIS: the hero has it) its hMinimapIconGizmoUsed
##   "portal"    2, unless its fHiddenMapIcon: by its gbidDungeonArchetype the row of DungeonArchetypes: tMinimapIcon, tMinimapIconLocked (while the
##               portal's snoGizmoCondition does not hold, HYPOTHESIS), snoShowMapIconCondition, eIconZoomClass, hTitle ("Podziemia", "Piwnica");
##               one of no archetype has its actor's picture. Its name is that of snoPortalDestLevelArea
##   "altar"     24: shown once it was used (the record has a picture for that alone)
##   "sign"      an actor of no gizmo with a picture (the seasons' bosses), by its conditions
##   "camp"      QuestChainDefinition eQuestChainType 2, its vecMarkerLocation in its snoSubzone's snoPrimaryWorld
static func read_marks(st, world: int) -> Array:
	var out := []
	var rows := {}        # gbid -> row
	for e in st.toc_entries(GROUP_TABLES):
		if String(e.name) == ARCHETYPES:
			for r in _first(JSON.parse_string(st.record_json(int(e.id))).get("ptData")).get("tEntries", []):
				rows["0x%08x" % UiDialog.name_hash(String(_dict(r.get("tHeader")).get("szName", "")))] = r
	var words := {}       # a text's hash -> the text, of the map's own list
	var said: Dictionary = st.texts(LIST_MAP)
	for k in said:
		words[UiDialog.name_hash(String(k))] = String(said[k])
	var rec := {}
	for e in st.toc_entries(GROUP_GLOBALS):
		if String(e.name) == MARKERS:
			rec = JSON.parse_string(st.record_json(int(e.id)))
	var faces := {}
	for m in _first(rec.get("ptContent")).get("arGlobalMarkerActors", []):
		if not (m is Dictionary) or _sno(m.get("snoWorld")) != world or _sno(m.get("snoActor")) <= 0:
			continue
		var type := int(m.get("eGizmoType", -1))
		if not (type in [PORTAL, WAYPOINT, ALTAR, -1]):
			continue
		var actor := _sno(m.snoActor)
		if not faces.has(actor):
			faces[actor] = _face(st, actor)
		var face: Dictionary = faces[actor]
		var at: Array = m.tWorldTransform.wp
		var one := {"kind": {PORTAL: "portal", WAYPOINT: "waypoint", ALTAR: "altar"}.get(type, "sign"), "at": Vector3(at[0], at[1], at[2]), "icon": int(face.icon),
			"icon_used": int(face.icon_used), "name": "", "about": "", "fog": _sno(m.get("snoFogOfWar")), "if": [], "class": 0, "actor": actor,
			"level_area": _sno(m.get("snoLevelArea"))}
		for c in [_sno(m.get("snoCampaignEnableCondition")), int(face.condition)]:
			if c > 0:
				one.if.append(c)
		var d := _first(m.get("ptData"))
		match type:
			WAYPOINT:
				one.name = String(st.text(int(one.level_area), "Name"))
			PORTAL:
				if int(d.get("fHiddenMapIcon", 0)) != 0:
					continue
				var row: Dictionary = rows.get(str(d.get("gbidDungeonArchetype")), {})
				if not row.is_empty():
					one.icon = int(row.get("tMinimapIcon", 0))
					one["locked_icon"] = int(row.get("tMinimapIconLocked", 0))
					one["unlocked_if"] = _sno(d.get("snoGizmoCondition"))
					one.class = int(row.get("eIconZoomClass", 0))
					one.about = String(words.get(int(row.get("hIconTooltip", 0)), words.get(int(row.get("hTitle", 0)), "")))
				for c in [_sno(d.get("snoPhasingVisibilityCondition")), _sno(row.get("snoShowMapIconCondition"))]:
					if c > 0:
						one.if.append(c)
				one.name = String(st.text(_sno(d.get("snoPortalDestLevelArea")), "Name")) if _sno(d.get("snoPortalDestLevelArea")) > 0 else ""
				if one.icon == 0:
					continue
			ALTAR:
				one.about = String(said.get("IconTooltip_LostCache", "")) if String(st.sno_info(actor).get("name", "")).begins_with("LilithShrine") else ""
			_:
				if one.icon == 0 or not face.shown:
					continue
				one.name = String(st.text(actor, "UIName"))
		out.append(one)
	for e in st.toc_entries(GROUP_CHAINS):
		var r = JSON.parse_string(st.record_json(int(e.id)))
		if not (r is Dictionary) or int(r.get("eQuestChainType", 0)) != STRONGHOLD or _sno(r.get("snoSubzone")) <= 0 or not (r.get("arSteps") is Array) or r.arSteps.is_empty():
			continue
		var steps: Array = r.arSteps.map(func(x): return _sno(x.get("snoQuest")))
		var z = JSON.parse_string(st.record_json(_sno(r.snoSubzone)))
		var at = r.get("vecMarkerLocation")
		if not (z is Dictionary) or _sno(z.get("snoPrimaryWorld")) != world or not (at is Array) or at.size() < 3 or Vector3(at[0], at[1], at[2]) == Vector3.ZERO:
			continue
		out.append({"kind": "camp", "at": Vector3(at[0], at[1], at[2]), "icon": GameText.token_hash(CAMP, false), "icon_used": GameText.token_hash(CAMP_WON, false),
			"name": String(st.text(int(steps[-1]), "Name")), "about": String(said.get("IconTooltip_Camp", "")), "fog": -1, "if": [], "class": 0, "actor": -1,
			"level_area": -1, "quests": steps})
	return out


static func _first(v) -> Dictionary:
	return v[0] if v is Array and not v.is_empty() and v[0] is Dictionary else {}


static func _dict(v) -> Dictionary:
	return v if v is Dictionary else {}


# An actor's picture on the map: ptUIData[0] hMinimapIcon and hMinimapIconGizmoUsed, fMinimapActiveByDefault, and its condition.
static func _face(st, actor: int) -> Dictionary:
	var said := String(st.record_json(actor))
	var ui := _first(_dict(JSON.parse_string(said) if said != "" else null).get("ptUIData"))
	return {"icon": int(ui.get("hMinimapIcon", 0)), "icon_used": int(ui.get("hMinimapIconGizmoUsed", 0)), "shown": int(ui.get("fMinimapActiveByDefault", 0)) != 0,
		"condition": _sno(_dict(ui.get("unk_c6ec070")).get("snoCondition"))}


## What a hero has who begins with an expansion (GlobalQuestData): {quest: {"fogs": [], "waypoints": []}} by the quest it begins with
## (snoStartingQuests). HYPOTHESIS: campaignSkipFoWs and campaignSkipWaypoints have a list for each campaign, and who begins with one is
## given those of the campaigns before it.
static func read_gifts(st) -> Dictionary:
	var out := {}
	for e in st.toc_entries(GROUP_GLOBALS):
		if String(e.name) != "quests":
			continue
		var d := _first(_dict(JSON.parse_string(st.record_json(int(e.id)))).get("ptContent"))
		var fogs := []
		var ways := []
		var starts: Array = d.get("snoStartingQuests", [])
		for i in range(1, starts.size()):
			for x in _dict(_at(d.get("campaignSkipFoWs"), i - 1)).get("fows", []):
				fogs.append(_sno(x))
			for v in _dict(_at(d.get("campaignSkipWaypoints"), i - 1)).values():
				for x in (v if v is Array else []):
					ways.append(_sno(x))
			out[_sno(starts[i])] = {"fogs": fogs.duplicate(), "waypoints": ways.filter(func(w): return w > 0)}
	return out


static func _at(v, i: int):
	return v[i] if v is Array and i < v.size() else null


static func _pictures_of(st, name: String) -> Dictionary:
	if _pictures.is_empty():
		var re := RegEx.create_from_string("^zmap_(.+)_(\\d+)_(\\d+)$")
		var all := {}
		for e in st.toc_entries(GROUP_TEXTURES):
			if not String(e.name).begins_with("zmap_"):
				continue
			var m := re.search(String(e.name))
			if m == null:
				continue
			if not all.has(m.get_string(1)):
				all[m.get_string(1)] = {}
			all[m.get_string(1)][Vector2i(int(m.get_string(2)), int(m.get_string(3)))] = int(e.id)
		_pictures = all
	return _pictures.get(name, {})


## The roads of a map, as _roads_of says.
static func read_roads(st, map: Dictionary) -> Array:
	return _roads_of(st, map)


# Each: {line (the sheet's places, straight pieces one after another), type, if}; those with one type and condition are one.
static func _roads_of(st, map: Dictionary) -> Array:
	var all := {}
	for e in st.toc_entries(GROUP_GLOBALS):
		if String(e.name) != ROADS:
			continue
		# (arGlobalRoadGraphs before them, the grid to find a road by, is two thirds of the text)
		var said := String(st.record_json(int(e.id)))
		var from := said.find(SPLINES)
		var to := said.rfind("}]")      # (the end of the content, whose last part they are)
		var list = JSON.parse_string(said.substr(from + SPLINES.length(), to - from - SPLINES.length())) if from >= 0 else null
		if not (list is Array):      # (written in another order)
			var r = JSON.parse_string(said)
			var c: Array = r.get("ptContent", []) if r is Dictionary else []
			list = (c[0] as Dictionary).get("arGlobalRoadSplines", []) if not c.is_empty() else []
		for s in list:
			if _sno(s.get("snoWorld")) != int(map.world):
				continue
			var key := [int(s.get("eRoadType", 0)), _sno(s.get("snoCondition"))]
			if not all.has(key):
				all[key] = PackedVector2Array()
			var line: PackedVector2Array = all[key]
			var ps: Array = s.get("arWorldPoints", [])
			for i in range(1, ps.size()):
				line.append(place(map, Vector2(ps[i - 1][0], ps[i - 1][1])))
				line.append(place(map, Vector2(ps[i][0], ps[i][1])))
			all[key] = line
	return all.keys().filter(func(k): return not all[k].is_empty()).map(func(k): return {"type": k[0], "if": k[1], "line": all[k]})


## Where a place of the world stands on the sheet, and back.
static func place(map: Dictionary, p: Vector2) -> Vector2:
	return map.center + Vector2(p.y - p.x, p.x + p.y) * (float(map.scale) / sqrt(2.0))


static func place_back(map: Dictionary, s: Vector2) -> Vector2:
	var d: Vector2 = (s - map.center) / (float(map.scale) / sqrt(2.0))
	return Vector2(d.y - d.x, d.x + d.y) * 0.5


## The texture of a square now; -1 for none. `holds`: a condition's number -> whether it holds.
static func picture(map: Dictionary, square: Vector2i, holds: Callable) -> int:
	var got := int(map.pictures.get(square, -1))
	for t in map.secret.get(square, []):
		if int(t.picture) > 0 and (t.if as Array).all(func(c): return bool(holds.call(int(c[0]))) == bool(c[1])):
			got = int(t.picture)
	return got


## The screen's pixels for one of the sheet's at a step of the zoom.
static func zoom(map: Dictionary, step: int) -> float:
	var steps: Array = map.steps
	return lerpf(float(map.far), float(map.near), float(steps[clampi(step, 0, steps.size() - 1)]) if not steps.is_empty() else 0.0)


## What of the sheet is uncovered: an L8 picture `side` wide, white where the areas `seen` (their veils) are, and where `more` was. On the worker.
static func uncovered(st, map: Dictionary, seen: Array, side: int, more: Image = null) -> Image:
	var out: Image = more.duplicate() if more != null else Image.create(side, side, false, Image.FORMAT_L8)
	for id in seen:
		for v in map.veils.get(int(id), []):
			var d: Dictionary = st.texture_image(int(v.mask), 0, false)
			if d.is_empty():
				continue
			var m := Image.create_from_data(int(d.width), int(d.height), false, Image.FORMAT_RGBA8, d.rgba)
			m.convert(Image.FORMAT_L8)
			var at := Rect2i(Vector2i((v.at.position * side).round()), Vector2i((v.at.size * side).round()).maxi(1))
			m.resize(at.size.x, at.size.y, Image.INTERPOLATE_BILINEAR)
			var from := m.get_data()
			var room := at.intersection(Rect2i(0, 0, side, side))
			for y in range(room.position.y, room.end.y):
				for x in range(room.position.x, room.end.x):
					var k := from[(y - at.position.y) * at.size.x + x - at.position.x]
					if k > 0 and k > out.get_pixel(x, y).r8:
						out.set_pixel(x, y, Color8(k, k, k))
	return out


## The part of the zoom (0 to 1) of a step.
static func part(map: Dictionary, step: int) -> float:
	var steps: Array = map.steps
	return float(steps[clampi(step, 0, steps.size() - 1)]) if not steps.is_empty() else 0.0


## How a region of a quest is drawn: GlobalUIData.tRegions, {inner, outer, wide}. HYPOTHESIS, by its colours beside those of the quests' pictures: row 1
## (gold) is the campaign's, row 2 (blue) a side quest's, row 0 (orange) an event's; tTracked is that of the quest shown on the screen.
static func region_look(globals: Dictionary, row: int, tracked := true) -> Dictionary:
	var r := _dict(_at(globals.get("tRegions"), row))
	var s := _dict(r.get("tTracked" if tracked else "tDefault"))
	if not (s.get("rgbaOuter") is Array) or not (s.get("rgbaInner") is Array):
		return {}
	return {"inner": _color(s.rgbaInner), "outer": _color(s.rgbaOuter), "wide": float(r.get("flThickness", 2.0))}


static func _color(c: Array) -> Color:
	return Color8(int(c[0]), int(c[1]), int(c[2]), int(c[3]))


## The ways along the roads: their points (the sheet's, met within JOIN pixels) as a net, and the shortest way in it.
## OURS: that the way goes by these roads; the record arGlobalRoadGraphs only finds the road nearest to a place.
class Net extends RefCounted:
	const JOIN := 2.0
	var star := AStar2D.new()

	func lay(roads: Array, holds: Dictionary) -> void:
		var ids := {}
		for r in roads:
			if int(r.if) > 0 and not bool(holds.get(int(r.if), false)):
				continue
			var line: PackedVector2Array = r.line
			var was := -1
			for i in line.size():
				var k := Vector2i((line[i] / JOIN).round())
				if not ids.has(k):
					ids[k] = ids.size()
					star.add_point(ids[k], line[i])
				if i % 2 == 1 and was != ids[k]:
					star.connect_points(was, ids[k])
				was = ids[k]

	## Both ends with it; straight where no road leads from one to the other.
	func way(from: Vector2, to: Vector2) -> PackedVector2Array:
		var out := PackedVector2Array([from])
		if star.get_point_count() > 0:
			var a := star.get_closest_point(from)
			var b := star.get_closest_point(to)
			var road := star.get_point_path(a, b)
			# (one nearer to it than the way there and along the road goes straight)
			if not road.is_empty() and from.distance_to(to) > from.distance_to(road[0]) + to.distance_to(road[road.size() - 1]):
				out.append_array(road)
		out.append(to)
		return out
