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
# unk_48aa0cd, unk_77999b9, unk_7ed5974, unk_f373e7a, unk_341cf9b, unk_4e79635 and flZoneTownScale are not read: no meaning found.

const Devices = preload("res://viewer/devices.gd")
const UiDialog = preload("res://viewer/ui_dialog.gd")
const SIDE := 4096.0
const GROUP_TEXTURES := 44
const GROUP_GLOBALS := 21
const ROADS := "Roads"
const SPLINES := "\"arGlobalRoadSplines\":"
# What was read is kept on the disk beside the models (Game.cache_dir(), a folder for each version of the game and set of mods).
# Raised when what is kept changes.
const KEPT := "world_map_%d_%s_1.bin"

static var _pictures := {}      # world's name -> {Vector2i: texture}


static func _sno(v) -> int:
	return int((v as Dictionary).get("sno", -1)) if v is Dictionary else -1


static func _kept(path: String) -> Variant:
	var f := FileAccess.open(path, FileAccess.READ) if path != "" else null
	return f.get_var() if f != null else null


static func _keep(path: String, what) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE) if path != "" else null
	if f != null:
		f.store_var(what)


## {} for a world without a map. On the worker: 11 s for the largest the first time, then kept in the folder `dir` ("": not kept).
## Its roads apart (read_roads).
static func read(st, world: int, dir := "", locale := "") -> Dictionary:
	var file := dir.path_join(KEPT % [world, locale]) if dir != "" else ""
	var had = _kept(file)
	if had is Dictionary:
		return had
	var got := _read(st, world)
	if not got.is_empty():
		_keep(file, got)
	return got


## The roads of a map, as _roads_of says; some 10 s the first time, for the record has 22 MB as text.
static func read_roads(st, map: Dictionary, dir := "") -> Array:
	var file := dir.path_join(KEPT % [int(map.world), "roads"]) if dir != "" else ""
	var had = _kept(file)
	if had is Array:
		return had
	var got := _roads_of(st, map)
	_keep(file, got)
	return got


static func _read(st, world: int) -> Dictionary:
	var said := String(st.record_json(world)) if world > 0 else ""
	var w = JSON.parse_string(said) if said != "" else null
	if not (w is Dictionary) or int(w.get("fHasZoneMap", 0)) == 0 or not (w.get("tZoneMapParams") is Dictionary):
		return {}
	var z: Dictionary = w.tZoneMapParams
	var name := String(st.sno_info(world).get("name", ""))
	var out := {"world": world, "name": name, "center": Vector2(z.vecZoneArtCenter[0], z.vecZoneArtCenter[1]), "scale": float(z.flZoneArtScale),
		"squares": Vector2i(int(z.nGridSystemZoneMapFieldWidth), int(z.nGridSystemZoneMapFieldHeight)), "overlay": _sno(z.get("snoFoWMaskOverlay")),
		"far": float(z.flZoneBaseScale), "near": float(z.flZoneZoomScaleMax), "steps": (z.arZoomBreakpoints as Array).map(func(x): return float(x)),
		"step": int(z.nDefaultZoomBreakpoint), "pictures": _pictures_of(st, name), "secret": {}, "veils": {}, "roads": [], "waypoints": []}
	if out.pictures.is_empty() or out.squares.x <= 0 or out.squares.y <= 0:
		return {}
	for g in z.get("arGridSecretTextures", []):
		out.secret[Vector2i(int(g.nX), int(g.nY))] = (g.arSecretTextures as Array).map(func(t): return {"picture": _sno(t.get("snoSecretTexture")),
			"if": (t.arCampaignConditions as Array).map(func(c): return [_sno(c.get("snoCampaignCondition")), int(c.get("unk_2cfa560", 1)) != 0])})
	for f in z.get("arFogOfWar", []):
		if _sno(f.get("snoFoW")) > 0 and _sno(f.get("snoTexture")) > 0:
			if not out.veils.has(_sno(f.snoFoW)):
				out.veils[_sno(f.snoFoW)] = []
			out.veils[_sno(f.snoFoW)].append({"mask": _sno(f.snoTexture), "at": Rect2(f.vecWorldOffset[0], f.vecWorldOffset[1], f.vecWorldSize[0], f.vecWorldSize[1])})
	var faces := {}
	for p in Devices.world_waypoints(st, world):
		if not faces.has(p.actor):
			faces[p.actor] = Devices.facts_of(st, int(p.actor))
		var f: Dictionary = faces[p.actor]
		out.waypoints.append({"at": p.position, "level_area": int(p.level_area), "if": p.shown_if, "icon": int(f.get("icon_used", 0)) if int(f.get("icon_used", 0)) != 0 else int(f.get("icon", 0)),
			"name": String(st.text(int(p.level_area), "Name"))})
	return out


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
