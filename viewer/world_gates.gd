extends RefCounted
const TriggerShape = preload("res://viewer/trigger_shape.gd")
## The ways between worlds, as the marker sets say them (docs: world loading, dungeons in play).
##
## A world built from tiles (WorldDefinition.eLayoutType 2; storage.dungeon_layout) has no layout of
## its own: each tile (a scene) brings its marker sets, and those say where a player comes in, where
## he leaves, which level area a room is and which prefabs stand in it. Read here, on a worker:
##
##   MarkerActorData.eGizmoType 20, ptActorGizmoData[0].ptPortalDestGizmoData   a player start
##       (actor Start_Location_0, SavePointPortalGizmoData; dwEntranceName, bProceduralEntrance)
##   MarkerActorData.eGizmoType 2, ptActorGizmoData[0].ptPortalGizmoData        a portal
##       (eWorldToChoose, dwEntranceNameToFind, dwPortalType; the actor's PortalGizmoData gives
##       flOperationRadius; ptServerData[0].snoPhasingVisibilityCondition shows or hides it)
##   MarkerLevelAreaVolumeData (marker eType 7)                                  a level area volume
##       (snoLevelArea, eLevelAreaVolumeShape; the marker's vecScale is its size)
##   MarkerPrefabData, snoname of group 24 (a marker set)                        a prefab: its
##       markers stand at the prefab marker's transform (so the portal of
##       Portal_Dungeon_Generic_Prefab, the boss of Prologue_ManualBossFight)
##
## Every position is in the space of the world given (`at`: the tile's place in the dungeon).
## What the records do not say is marked "ours".

const GIZMO_PORTAL := 2
const GIZMO_START := 20
const NO_NAME := 0xffffffff     # dwEntranceName(ToFind) of none
const MARKER_SET_GROUP := 24
const ACTOR_GROUP := 1
const Rules = preload("res://viewer/rules.gd")
const Chains = preload("res://viewer/quest_chains.gd")
const EVENT_USED := 32   # a gizmo used
# ours (world.prefab_depth): prefabs inside prefabs followed this deep
# PortalGizmoData.eWorldToChoose as read on the records: 2 on every dungeon's way out (the portal
# of Portal_Dungeon_Generic_Prefab beside each entrance tile's start, the quest's exit portal in
# the boss room). Ours: 2 is taken as "the world the player came from".
const WORLD_CAME_FROM := 2
# Ours: a portal is used by walking into this reach (m). The actors' own flOperationRadius is the
# reach of a click on them (0.1 on Prefab_Portal_Dungeon_Generic, 1.5 on the rope exit); the larger
# of the two is taken.
# (world.portal_reach, 1.5)


static func _sno(v) -> int:
	return int(v.sno) if v is Dictionary and v.has("sno") else -1


static func _vec(v, d := Vector3.ZERO) -> Vector3:
	return Vector3(float(v[0]), float(v[1]), float(v[2])) if v is Array and (v as Array).size() == 3 else d


static func _first(v) -> Dictionary:
	return v[0] if v is Array and not (v as Array).is_empty() and v[0] is Dictionary else {}


static func blank() -> Dictionary:
	return {"starts": [], "portals": [], "areas": [], "prefabs": [], "actors": [], "markers": {}}


## Reads marker set `set_sno` standing at `at` into `out` (blank()). `tile` is written on every
## entry ({"scene", "role"} of the dungeon tile, {} elsewhere). `sets` keeps the parsed records
## (set -> record, or null for one that holds nothing of this). Markers of the set itself go to
## out.markers by "set:id" (the quests' marker handles); a prefab's own by "<prefab set>:id" when
## that key is free. `custom`: what the prefab's own marker changes in it (customized()).
static func collect(storage, set_sno: int, at: Transform3D, out: Dictionary, tile := {}, sets := {}, depth := 0, custom := {}) -> void:
	if set_sno <= 0:
		return
	if not sets.has(set_sno):
		var text: String = storage.record_json(set_sno)
		var rec = null
		# a baked layer (thousands of drawn instances) holds none of this and is not parsed
		if depth > 0 or text.contains("PortalGizmoData") or text.contains("PortalDestGizmoData") or text.contains("LevelAreaVolumeData") \
				or text.contains("MarkerPrefabData"):
			rec = JSON.parse_string(text)
		sets[set_sno] = rec if rec is Dictionary else null
	var ms = sets[set_sno]
	if ms == null:
		return
	for own in ms.get("tMarkerSet", []):
		if not (own is Dictionary):
			continue
		var m: Dictionary = (custom.get(set_sno, {}) as Dictionary).get(int(own.get("nID", -1)), own)
		var t: Dictionary = m.get("transform", {}) if m.get("transform") is Dictionary else {}
		var q: Dictionary = t.get("q", {}) if t.get("q") is Dictionary else {}
		var local := Transform3D(Basis(Quaternion(float(q.get("x", 0.0)), float(q.get("y", 0.0)), float(q.get("z", 0.0)), float(q.get("w", 1.0))).normalized()), _vec(t.get("wp")))
		var xf := at * local
		var scale := _vec(m.get("vecScale"), Vector3.ONE)
		var sn = m.get("snoname")
		var sno := _sno(sn)
		var group := int(sn.get("group", -1)) if sn is Dictionary else -1
		var id := int(m.get("nID", -1))
		var b := _first(m.get("ptBase"))
		var kind := String(b.get("__type", ""))
		var key := "%d:%d" % [set_sno, id]
		if sno > 0 and not (out.markers as Dictionary).has(key):
			out.markers[key] = TriggerShape.put({"position": xf.origin, "sno": sno, "name": String(sn.get("name", ""))}, TriggerShape.of_record(m),
				xf.basis.get_rotation_quaternion())
		var e := {"set": set_sno, "id": id, "sno": sno, "position": xf.origin, "rotation": xf.basis.get_rotation_quaternion(),
			"scene": int(tile.get("scene", -1)), "role": String(tile.get("role", "")), "nested": depth > 0, "shape": TriggerShape.of_record(m)}
		if kind == "MarkerLevelAreaVolumeData":
			e["level_area"] = _sno(b.get("snoLevelArea"))
			e["shape"] = int(b.get("eLevelAreaVolumeShape", 1))
			e["half"] = scale
			e["inv"] = Transform3D(xf.basis.orthonormalized(), xf.origin).affine_inverse()
			if int(e.level_area) > 0:
				(out.areas as Array).append(e)
		elif kind == "MarkerActorData" and group == ACTOR_GROUP:
			var server := _first(b.get("ptServerData"))
			var gz := _first(b.get("ptActorGizmoData"))
			var gizmo := int(b.get("eGizmoType", -1))
			if gizmo == GIZMO_START and gz.has("ptPortalDestGizmoData"):
				var pd := _first(gz.get("ptPortalDestGizmoData"))
				e["entrance"] = int(pd.get("dwEntranceName", 0))
				e["procedural"] = int(pd.get("bProceduralEntrance", 0)) != 0
				(out.starts as Array).append(e)
			elif gizmo == GIZMO_PORTAL and gz.has("ptPortalGizmoData"):
				e.merge(portal_of(storage, b, sno))
				(out.portals as Array).append(e)
			elif depth > 0:
				# an actor a prefab places (the native layout gives a scene's own actors; a prefab
				# put down in play, scenes.gd place_prefab, has only these)
				e["actor_type"] = int(b.get("eActorType", -1))
				e["gizmo"] = gizmo
				e["groups"] = server.get("arActorGroups", []) if server.get("arActorGroups") is Array else []
				e["links"] = []
				for l in (m.get("ptMarkerLinks") if m.get("ptMarkerLinks") is Array else []):
					if l is Dictionary:
						(e.links as Array).append(int(l.get("nMarkerID", -1)))
				e["scale"] = scale
				e["stance"] = _sno(_first(b.get("ptMonsterActorData")).get("snoStartingAnimSetOverride"))   # townsfolk.gd
				e["team"] = int(_first(b.get("ptMonsterActorData")).get("eTeamIndex", -1))
				(out.actors as Array).append(e)
		elif kind == "MarkerPrefabData" and group == MARKER_SET_GROUP:
			(out.prefabs as Array).append(e)
			if depth < Rules.whole("world.prefab_depth", 4):
				# the prefab's markers stand in its marker's frame; its scale moves them apart
				collect(storage, sno, xf * Transform3D(Basis.from_scale(scale), Vector3.ZERO), out, tile, sets, depth + 1, customized(b, custom))


## The marker sets that stand in `set_sno` as prefabs, and in those, as [set, ...].
static func held_sets(storage, set_sno: int, known := {}, depth := 0) -> Array:
	if not known.has(set_sno):
		known[set_sno] = []
		var text: String = storage.record_json(set_sno)
		var rec = JSON.parse_string(text) if text.contains("MarkerPrefabData") else null
		for m in (rec.get("tMarkerSet", []) if rec is Dictionary else []):
			if m is Dictionary and String(_first(m.get("ptBase")).get("__type", "")) == "MarkerPrefabData" and int(m.snoname.get("group", -1)) == MARKER_SET_GROUP:
				var held := _sno(m.snoname)
				if held > 0 and not (held in known[set_sno]):
					known[set_sno].append(held)
	var out: Array = known[set_sno].duplicate()
	if depth < Rules.whole("world.prefab_depth", 4):
		for s in known[set_sno]:
			for h in held_sets(storage, s, known, depth + 1):
				if not (h in out):
					out.append(h)
	return out


## MarkerPrefabData.arPrefabCustomizations: {snoPrefab, arCustomizedMarkers: [{tMarker}]}: for this one prefab put down here
## these markers stand in place of its own of the same nID, whole, in the prefab's frame (docs/11 QD4m; of 13 compared all 13
## have another place, 4 other data). {prefab: {nID: marker}}, with those of the prefab round it (`outer`), which go before.
static func customized(b: Dictionary, outer := {}) -> Dictionary:
	var out := {}
	for c in (b.get("arPrefabCustomizations") if b.get("arPrefabCustomizations") is Array else []):
		for cm in (c.get("arCustomizedMarkers", []) if c is Dictionary and c.get("arCustomizedMarkers") is Array else []):
			if cm is Dictionary and cm.get("tMarker") is Dictionary:
				(out.get_or_add(_sno(c.get("snoPrefab")), {}) as Dictionary)[int(cm.tMarker.get("nID", -1))] = cm.tMarker
	for p in outer:
		(out.get_or_add(p, {}) as Dictionary).merge(outer[p], true)
	return out


## The record of marker set `set_sno` with the changes `custom` holds for it (customized()): a copy, for `rec` may be kept
## for other places; `rec` itself where there are none. `rec` null (a caller that found nothing of its own in it): read here.
static func changed_record(storage, set_sno: int, rec, custom: Dictionary):
	var mine: Dictionary = custom.get(set_sno, {})
	if mine.is_empty():
		return rec
	if not (rec is Dictionary):
		rec = JSON.parse_string(storage.record_json(set_sno))
	if not (rec is Dictionary):
		return null
	var out: Dictionary = (rec as Dictionary).duplicate()
	out["tMarkerSet"] = (rec.get("tMarkerSet", []) as Array).map(func(m): return mine.get(int(m.get("nID", -1)), m) if m is Dictionary else m)
	return out


## The ways between worlds and the places one comes out at, of the whole game (docs/11 QD4o): the record `global_markers`
## (group 21), GlobalWaypointData.arGlobalMarkerActors {snoMarkerSet, eGizmoType, snoWorld, tWorldTransform, snoLevelArea,
## snoCampaignEnableCondition, ptData[0]}: 2 a portal (snoSpecifiedWorld, dwEntranceNameToFind), 20 a start (dwEntranceName).
## It names the sets no subzone lists (the Orbei Monastery's door, 609873).
## {"portals": [{from, to, set, entrance, condition, position}], "starts": [{world, entrance, position, level_area}]}
static func global_ways(storage) -> Dictionary:
	var out := {"portals": [], "starts": []}
	for e in storage.toc_entries(21):
		if String(e.name) != "global_markers":
			continue
		var rec = JSON.parse_string(storage.record_json(int(e.id)))
		for m in (_first(rec.get("ptContent")).get("arGlobalMarkerActors", []) if rec is Dictionary else []):
			var kind := int(m.get("eGizmoType", -1)) if m is Dictionary else -1
			if kind != GIZMO_PORTAL and kind != GIZMO_START:
				continue
			var d := _first(m.get("ptData"))
			var at := _vec((m.tWorldTransform as Dictionary).get("wp")) if m.get("tWorldTransform") is Dictionary else Vector3.ZERO
			if kind == GIZMO_START:
				(out.starts as Array).append({"world": _sno(m.get("snoWorld")), "entrance": int(d.get("dwEntranceName", 0)), "position": at, "level_area": _sno(m.get("snoLevelArea"))})
			elif _sno(d.get("snoSpecifiedWorld")) > 0:
				(out.portals as Array).append({"from": _sno(m.get("snoWorld")), "to": _sno(d.snoSpecifiedWorld), "set": _sno(m.get("snoMarkerSet")),
					"entrance": int(d.get("dwEntranceNameToFind", 0)), "condition": _sno(m.get("snoCampaignEnableCondition")), "position": at})
	return out


## The worlds quest `record` leads to from `world`: those its callbacks name (QuestCallback.snoWorld) and those it waits to
## be entered (event 49, ScriptEventParamWorld).
static func worlds_ahead(record: Dictionary, world: int) -> Array:
	var out := []
	for ph in record.get("arQuestPhases", []):
		for cs in ph.get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				var of := [_sno(cb.get("snoWorld"))]
				for f in (cb.get("tScriptMessageMap", {}) as Dictionary).get("arEventFilters", []):
					for pf in f.get("pMessageFilter", []):
						if pf is Dictionary:
							of.append(_sno(pf.get("snoWorld")))
				for w in of:
					if w > 0 and w != world and not (w in out):
						out.append(w)
	return out


## The marker sets that hold the ways from `world` to the worlds `record` leads to (each stands under its own condition).
static func way_sets(ways: Dictionary, record: Dictionary, world: int) -> Array:
	var to := worlds_ahead(record, world)
	var out := []
	for p in ways.get("portals", []):
		if int(p.from) == world and int(p.to) in to and int(p.set) > 0 and not (int(p.set) in out):
			out.append(int(p.set))
	return out


## The ends of the portals of world `world` that lead into itself, by the name of the start they look for: {entrance:
## position}. The game has two: the way from the vision's camp to Lilith's in the Sightless Eye (365 of 808886, 350 m, start
## 234762) and one in Skovos (2146467).
static func inner_ends(ways: Dictionary, world: int) -> Dictionary:
	var out := {}
	for p in ways.get("portals", []):
		if int(p.from) == world and int(p.to) == world and int(p.entrance) > 0:
			for s in ways.get("starts", []):
				if int(s.world) == world and int(s.entrance) == int(p.entrance):
					out[int(p.entrance)] = s.position
	return out


## The tiles `d` (read_tiles) entered by a start with a name: `entrance`, the one his way looks for, or with no way of his own
## (the quest goes on in that world) the one a portal that leads to it names, wherever that stands. So the ship's middle deck
## (2246822) is entered at its start 251236, as the portal in the set 2246828 says; its only nameless one stands outside the hull.
## The way back of our own stands where he comes in.
static func enter_by_name(d: Dictionary, ways: Dictionary, entrance: int) -> Dictionary:
	var want := [entrance]
	if entrance <= 0 and (d.get("starts", []) as Array).any(func(s): return int(s.get("entrance", 0)) == PLAIN_START):
		return d      # (the tiles say themselves where one comes in)
	for p in ways.get("portals", []):
		if entrance <= 0 and int(p.to) == int(d.get("world", -1)):
			want.append(int(p.entrance))
	for n in want:
		if n <= 0 or n == PLAIN_START or n == NO_NAME:
			continue
		for s in d.get("starts", []):
			if int(s.get("entrance", 0)) == n:
				print("gates: world %d is entered at its start %d, %s" % [int(d.get("world", -1)), n, (s.position as Vector3).snapped(Vector3.ONE * 0.1)])
				d["start"] = s.position
				for g in d.get("portals", []):
					if g.get("made", false):
						g["position"] = s.position
				return d
	return d


## Where the portal `g` of a world of tiles (`tiles`: read_tiles) that leads into the same world comes out: the start of the
## name it looks for. OURS, where the tiles have no such start: the nearest other inner portal's place. Vector3.INF for none.
static func inner_end(tiles: Dictionary, g: Dictionary) -> Vector3:
	if int(g.get("world", -1)) != int(tiles.get("world", -2)) or not (int(g.get("entrance_to_find", 0)) > 0):
		return Vector3.INF
	for s in tiles.get("starts", []):
		if int(s.get("entrance", 0)) == int(g.entrance_to_find):
			return s.position
	var best := Vector3.INF
	for o in tiles.get("portals", []):
		if o != g and int(o.world) == int(g.world) and int(o.entrance_to_find) > 0 \
				and (best == Vector3.INF or (o.position as Vector3).distance_to(g.position) < best.distance_to(g.position)):
			best = o.position
	return best


## Where one who goes from world `from` to `to` comes out: the start of the name his portal looks for (`entrance`), else of
## one of the portals between the two, those whose set stands first (`holds`: Callable(condition) -> bool). HYPOTHESIS: where
## none is found (the hideout of the hired, 237354) the start of the name 172, Start_Location_0 of the "(Entrance)" sets;
## else any. {} when the world has none.
static func arrival(ways: Dictionary, from: int, to: int, entrance: int, holds: Callable) -> Dictionary:
	var names := [entrance]
	var between: Array = (ways.get("portals", []) as Array).filter(func(p): return int(p.from) == from and int(p.to) == to)
	for open in [true, false]:
		for p in between:
			if (int(p.condition) <= 0 or bool(holds.call(int(p.condition)))) == open:
				names.append(int(p.entrance))
	names.append(172)
	var there: Array = (ways.get("starts", []) as Array).filter(func(s): return int(s.world) == to)
	for n in names:
		for s in there:
			if n > 0 and int(s.entrance) == n:
				return s
	return there[0] if not there.is_empty() else {}


## Worker: another door of the world `inside` in the world `outer`, in one of the level `areas`: where one comes out of it;
## Vector3.INF for none. A dungeon may have a door that is never shown and that no way out names: the prefab 534641,
## CSD_Scos_Hills_WeepingCairns_Exit, in the Wailing Hills, a portal under the condition Generic_Never and beside it the
## start 11164. HYPOTHESIS: one who leaves the dungeon in a phase that waits for the area the door stands in comes out there.
const DOOR_REACH := 8.0      # ours: how far a door's start stands from it (2.5 m there)
## HYPOTHESIS: a portal that looks for the start 171 is the far side's: the sets so called are the exits
## (CSD_Scos_Eldhaime_Ruins_Exit 534643, CSD_Step_MtCivo_TempleoftheTriune_Exit, CMP_Naha_GatesOfTheNecropolis_Tunnel1_Exit),
## the fronts look for 172 or none. One who leaves by the room the quest has him leave by (`far`: rooms() FAR) comes out there.
const FAR_START := 171
static func back_door(storage, sets: Array, inside: int, outer: int, areas: Array, far := false) -> Vector3:
	var out := blank()
	var read := {}
	for x in sets:
		collect(storage, int(x), Transform3D.IDENTITY, out, {}, read)
	var chunks: Array = []
	for p in out.portals:
		if int(p.get("world", -1)) != inside:
			continue
		for s in out.starts:
			var at: Vector3 = s.position
			if at.distance_to(p.position) > DOOR_REACH:
				continue
			if far and int(p.get("entrance_to_find", 0)) == FAR_START:
				print("gates: world %d has its far door at %s" % [inside, at.snapped(Vector3.ONE * 0.1)])
				return at
			if chunks.is_empty():
				chunks = storage.world_layout(outer).get("chunks", [])
			var area := area_on_grid(storage, chunks, at)
			if area in areas:
				print("gates: world %d has a door in level area %d, at %s" % [inside, area, at.snapped(Vector3.ONE * 0.1)])
				return at
	return Vector3.INF


## The level area the scenes' own grids give a place of an open world, -1 for none.
static func area_on_grid(storage, chunks: Array, at: Vector3) -> int:
	for c in chunks:
		var l: Vector3 = Transform3D(Basis(c.get("rotation", Quaternion.IDENTITY) as Quaternion), c.position).affine_inverse() * at
		if l.x < 0.0 or l.y < 0.0 or l.x >= 256.0 or l.y >= 256.0:
			continue
		var rec = JSON.parse_string(storage.record_json(int(c.scene)))
		var side := float(rec.get("flGridSize", 0.0)) if rec is Dictionary else 0.0
		if l.x >= side or l.y >= side:
			continue
		var g = rec.get("tLevelAreaGrid")
		var sub := int(g.get("nCompressedGridSubdivision", 0)) if g is Dictionary else 0
		if sub > 0 and (g.get("arCompressedGrid", []) as Array).size() == sub * sub:
			var i := int(g.arCompressedGrid[int(l.y / side * sub) * sub + int(l.x / side * sub)])
			var id := _sno(g.arSnos[i]) if i < (g.get("arSnos", []) as Array).size() else -1
			if id > 0:
				return id
		return int(c.get("level_area", -1))
	return -1


## What a portal's marker (its MarkerActorData) says of the way; {} for another actor. snoSpecifiedWorld names the world
## it leads to: eWorldToChoose 7 on the entrances of the campaign's and the side dungeons (Portal_Dungeon_Generic of the
## Condemned Mines: 479002), 0 on the way into the Frac_Underworld.
static func portal_of(storage, b: Dictionary, sno: int) -> Dictionary:
	if int(b.get("eGizmoType", -1)) != GIZMO_PORTAL:
		return {}
	var pg := _first(_first(b.get("ptActorGizmoData")).get("ptPortalGizmoData"))
	if pg.is_empty():
		return {}
	var server := _first(b.get("ptServerData"))
	var common: Dictionary = pg.get("tCommonPortalData", {}) if pg.get("tCommonPortalData") is Dictionary else {}
	return {"world_to_choose": int(pg.get("eWorldToChoose", -1)),
		"world": maxi(_sno(pg.get("snoSpecifiedWorld")), _sno(common.get("snoSpecifiedWorld"))),
		"entrance_to_find": int(pg.get("dwEntranceNameToFind", 0)), "portal_type": int(pg.get("dwPortalType", -1)),
		"condition": _sno(server.get("snoPhasingVisibilityCondition")),
		"groups": server.get("arActorGroups", []) if server.get("arActorGroups") is Array else [],
		"area": _sno(pg.get("snoPortalDestLevelArea")), "radius": _portal_radius(storage, sno)}


static func _portal_radius(storage, actor: int) -> float:
	var a = JSON.parse_string(storage.record_json(actor)) if actor > 0 else null
	var r := 0.0
	if a is Dictionary:
		r = float(_first(a.get("ptGizmoData")).get("flOperationRadius", 0.0))
	return maxf(r, Rules.num("world.portal_reach", 1.5))


## A world of tiles, for play: storage.dungeon_layout and what its tiles' marker sets say.
## {"ok", "note", "world", "seed", "length", "chunks", "starts", "portals", "areas", "prefabs",
##  "markers", "start"}: `start` is where a player who walks in stands (Vector3.INF: none found).
## `named`: the marker sets the quests of this way name (tile_scenes): their tiles are placed and their labels are on.
## `rooms`: those rooms in the order the quests go through them (rooms()).
static var _keeper = null      # the Game, where there is one (set from the main thread: this is read on the worker)
static func keep_by(game) -> void:
	_keeper = game


static func read_tiles(storage, world: int, seed: int, length: int, named := [], rooms := []) -> Dictionary:
	var needed := PackedInt32Array()
	for i in rooms.size():
		needed.append_array(PackedInt32Array([int(rooms[i][0]), int(rooms[i][1]), int(rooms[i][2]), i + 1]))
	var beside := _cells_beside(storage, world, rooms, named)
	var people := people_beside(storage, world)
	var looks := Rules.whole("world.layouts_looked_at", 100) if people.is_empty() and not beside.is_empty() else 1
	var things := people if looks < 2 else things_beside(storage, world, rooms, named)
	var lay := func():
		_measured_by(storage, world, rooms, named)
		return storage.dungeon_layout(world, seed, length, false, Rules.whole("world.mask_open", 77), Rules.num("world.tile_rise_min", 2.0), needed, beside, Rules.flag("world.tile_sets_apart", true), things, looks)
	# (to try every tile under those people takes half a minute: such a layout is kept)
	var keeper = _keeper if is_instance_valid(_keeper) and not things.is_empty() else null
	var dl: Dictionary = keeper.kept_as("plan_%d_%d" % [world, seed], "%s:%s" % [LAYOUT_FORM, str([length, needed, beside, things.size(), looks, Rules.whole("world.mask_open", 77), Rules.num("world.tile_rise_min", 2.0), Rules.flag("world.tile_sets_apart", true)]).md5_text()], lay) if keeper != null else lay.call()
	var out := blank()
	out["world"] = world
	out["seed"] = seed
	out["length"] = length
	out["named"] = named
	out["rooms"] = rooms
	out["ok"] = not dl.is_empty() and not (dl.get("chunks", []) as Array).is_empty()
	if not out.ok and storage.has_method("set_layer_labels"):
		storage.set_layer_labels(false, PackedInt64Array())
	out["note"] = String(dl.get("note", storage.get_error()))
	out["cut_off"] = float(dl.get("cut_off", 0.0))
	out["chunks"] = dl.get("chunks", [])
	out["start"] = Vector3.INF
	if not out.ok:
		return out
	# the tiles' labelled layers this world draws, before any tile is read
	# (a room that stands carries its own label; one the layout has no place for lends it to every tile, as a layer
	# named by nobody's order does)
	var stand := {}
	for c in out.chunks:
		stand[int(c.scene) >> 24] = true
	var own := {}
	var ordered := {}
	for i in rooms.size():
		if stand.has(i + 1):
			ordered["%d:%d" % [int(rooms[i][0]), int(rooms[i][3])]] = true
			if int(rooms[i][3]) != 0:
				own[i + 1] = PackedInt64Array([int(rooms[i][3])])
	out["labels"] = tile_labels(storage, world, out.chunks, named, ordered)
	out["own_labels"] = own
	if storage.has_method("set_layer_labels"):
		storage.set_layer_labels(true, PackedInt64Array(out.labels.keys()), own, _unlisted_plain(storage, out.chunks, rooms, named, _unlisted(storage, rooms, stand, named, world), world).merged({0: _not_here(storage, world, out.chunks, named)}, true))
	var sets := {}
	for c in out.chunks:
		var layout: Dictionary = storage.scene_layout(int(c.scene))
		var at := Transform3D(Basis(c.get("rotation", Quaternion.IDENTITY) as Quaternion), c.get("position", Vector3.ZERO) as Vector3)
		var tile := {"scene": int(c.scene), "role": String(c.get("role", ""))}
		for l in layout.get("layers", []):
			collect(storage, int(l.get("marker_set", -1)), at, out, tile, sets)
		# every marker the tile's layout names, by "set:id" (a set without ways or volumes is not
		# parsed above; quests name markers of any set)
		for m in layout.get("markers", []):
			var key := "%d:%d" % [int(m.layer), int(m.id)]
			if not (out.markers as Dictionary).has(key):
				out.markers[key] = TriggerShape.put({"position": at * (m.position as Vector3), "sno": int(m.sno), "name": String(storage.sno_info(int(m.sno)).get("name", ""))},
					TriggerShape.of_layout(m), at.basis.get_rotation_quaternion() * (m.rotation as Quaternion).normalized())
	# (one of a plan's own set may stand on another of its tiles; of a layout drawn by lot nothing says what lies beside a tile)
	for s in (out.starts if people.is_empty() else []):
		if not over_tile(out.chunks.filter(func(c): return int(c.scene) == int(s.get("scene", -1))), s.position):
			s["nowhere"] = true      # (start_by_quest)
	out["start"] = entry(out)
	if out.portals.is_empty() and out.start != Vector3.INF and Rules.flag("world.way_back", true):
		out.portals.append(way_back(out.start))
	out["end"] = end_room(out)
	_name_areas(storage, out)
	return out


## OURS: the way out of tiles that hold none, at their start: the Amalgam's room 559283 (world 522988) is one of two that
## belong together, and the portal stands in the other. `made`: no marker places it, the prologue puts the portal there.
const PORTAL_ACTOR := 152702      # Portal_Dungeon_Generic
static func way_back(at: Vector3) -> Dictionary:
	return {"sno": PORTAL_ACTOR, "set": -1, "id": -1, "position": at, "condition": -1, "layers_if": [], "world": -1, "world_to_choose": WORLD_CAME_FROM,
		"entrance_to_find": 0, "portal_type": -1, "groups": [], "radius": Rules.num("world.portal_reach", 1.5), "made": true}


## The cells beyond the quests' rooms that a named layer of theirs has actors in, where that layer has a name of its own:
## [place in `rooms` + 1, x, y, ...] from the room's corner. Such a layer (a "..._BPMS") belongs to the plan of a whole part
## of the dungeon, drawn round the room that lists it; no file has the plan's tiles. OURS: the layout gets corridors there
## (dungeon.h cover), the nearest `world.room_cells_beside` cells of a room.
static func _cells_beside(storage, world: int, rooms: Array, named: Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	var most := Rules.whole("world.room_cells_beside", 40)
	for i in rooms.size():
		var scene := int(rooms[i][0])
		var cells := {}
		var size := Vector2i.ZERO
		var its := named.duplicate()      # (with those of its own the scene lists itself)
		for s in own_sets(storage, world):
			if s[1] == scene and not (s[0] in its):
				its.append(s[0])
		for ms in its:
			if most <= 0 or String(storage.sno_info(int(ms)).get("name", "")).contains(" (") or _set_scene(storage, int(ms), world) != scene:
				continue
			var rec = JSON.parse_string(storage.record_json(int(ms)))
			if not _label_of(rec) in [0, int(rooms[i][3])]:
				continue
			if size == Vector2i.ZERO:
				var tile = JSON.parse_string(storage.record_json(scene))
				size = Vector2i(maxi(1, roundi(float(tile.get("flTileX", CELL)) / CELL)), maxi(1, roundi(float(tile.get("flTileY", CELL)) / CELL))) if tile is Dictionary else Vector2i.ONE
			for m in _set_markers(rec):
				var at: Vector3 = (m.xf as Transform3D).origin
				var c := Vector2i(floori(at.x / CELL), floori(at.y / CELL))
				if m.sno > 0 and not Rect2i(Vector2i.ZERO, size).has_point(c):
					cells[c] = true
		var near := cells.keys()
		near.sort_custom(func(a, b): return a.length_squared() < b.length_squared())
		for c in near.slice(0, most):
			out.append_array(PackedInt32Array([i + 1, c.x, c.y]))
	return out


## Who stands beside the room of a plan laid by hand, by the plan's own marker set: [the room's scene, x, y, z, ...] from the
## room's corner. No file has the plan's tiles, but its people stand on their floors (dungeon.h told_by). Of actors those of
## eActorType 1, 3 and 4 (a monster or a person, a person the client has alone, a place one is put at), not gizmos (2).
## Nothing for a world that is no such plan.
const LAYOUT_FORM := "15"      # another one when the generator lays such worlds otherwise
static func people_beside(storage, world: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if not Rules.flag("world.plans_by_people", true) or not storage.has_method("dungeon_plan_sets"):
		return out
	var sets: PackedInt32Array = storage.dungeon_plan_sets(world)
	for i in range(0, sets.size(), 2):
		var rec = JSON.parse_string(storage.record_json(sets[i]))
		var l = rec.get("tMarkerSet") if rec is Dictionary else null
		for m in (l if l is Array else []):
			var t = m.get("transform") if m is Dictionary else null
			var b = m.get("ptBase") if m is Dictionary else null
			if not (t is Dictionary and b is Array and not b.is_empty() and b[0] is Dictionary and int(b[0].get("eActorType", -1)) in [1, 3, 4]):
				continue
			var at := _vec(t.get("wp"))
			out.append_array(PackedFloat32Array([float(sets[i + 1]), at.x, at.y, at.z]))
	return out


## The same of the quests' rooms in a world that is no single plan, by the layers _cells_beside gives corridors: who stands beside
## them, what bears a group the quests may wait at and the portals. OURS: of `world.layouts_looked_at` layouts the one with the most of these on
## a floor is laid (dungeon.h liked).
static func things_beside(storage, world: int, rooms: Array, named: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var had := {}
	for r in rooms:
		var scene := int(r[0])
		var tile = JSON.parse_string(storage.record_json(scene))
		if not tile is Dictionary:
			continue
		var size := Vector2(maxi(1, roundi(float(tile.get("flTileX", CELL)) / CELL)), maxi(1, roundi(float(tile.get("flTileY", CELL)) / CELL))) * CELL
		var its := named.duplicate()
		for s in own_sets(storage, world):
			if s[1] == scene and not (s[0] in its):
				its.append(s[0])
		for ms in its:
			if had.has([scene, int(ms)]) or String(storage.sno_info(int(ms)).get("name", "")).contains(" (") or _set_scene(storage, int(ms), world) != scene:
				continue
			had[[scene, int(ms)]] = true
			var rec = JSON.parse_string(storage.record_json(int(ms)))
			if not _label_of(rec) in [0, int(r[3])]:
				continue
			for m in (rec.get("tMarkerSet", []) if rec is Dictionary else []):
				var b = m.get("ptBase") if m is Dictionary else null
				if not (b is Array and not b.is_empty() and b[0] is Dictionary and m.get("transform") is Dictionary):
					continue
				var grouped: bool = b[0].get("ptServerData") is Array and (b[0].ptServerData as Array).any(func(v): return v is Dictionary and v.get("arActorGroups") is Array and not (v.arActorGroups as Array).is_empty())
				var at := _vec(m.transform.get("wp"))
				# (and a portal: the one on from the second wing of 2421998 stands in the middle of an arena tile beside the room,
				# and a blind alley with a tree on that spot was laid there: 2401332 phase 193)
				var gate: bool = b[0].get("ptActorGizmoData") is Array and (b[0].ptActorGizmoData as Array).any(func(v): return v is Dictionary and v.get("ptPortalGizmoData") is Array and not (v.ptPortalGizmoData as Array).is_empty())
				if (grouped or gate or int(b[0].get("eGizmoType", -1)) == GIZMO_START or int(b[0].get("eActorType", -1)) in [1, 3, 4]) and not Rect2(Vector2.ZERO, size).has_point(Vector2(at.x, at.y)):
					out.append_array(PackedFloat32Array([float(scene), at.x, at.y, at.z]))
	return out


## The middle of the room a world of tiles ends in: the farthest from the way in of the bosses', else of the arenas, else
## of all its tiles. Vector3.INF for one with no tiles.
static func end_room(d: Dictionary) -> Vector3:
	var from: Vector3 = d.start if d.get("start") is Vector3 and d.start != Vector3.INF else Vector3.ZERO
	for role in ["boss", "arena", ""]:
		var best := Vector3.INF
		for c in d.get("chunks", []):
			if role != "" and String(c.get("role", "")) != role:
				continue
			var cells: Vector2i = c.get("cells", Vector2i.ONE)
			var at := (c.position as Vector3) + Vector3(cells.x, cells.y, 0) * CELL / 2.0
			if best == Vector3.INF or at.distance_squared_to(from) > best.distance_squared_to(from):
				best = at
		if best != Vector3.INF:
			return best
	return Vector3.INF


## The level areas of a world of tiles (docs/09 W3m): `own_areas` those its record lists (arDRLGLevelAreas), `main_area` the
## one that holds where no volume of a tile says another. The tiles are shared by many worlds, so their volumes name a
## stand-in, Dungeon_LevelArea_Alternate1: here the world's second area.
const ALTERNATE_AREA := 224599
const CELL := 32.0        # metres of a tile's cell
static func _name_areas(storage, out: Dictionary) -> void:
	var names := {}
	var rec = JSON.parse_string(storage.record_json(int(out.world)))
	for a in (rec.get("arDRLGLevelAreas", []) if rec is Dictionary and rec.get("arDRLGLevelAreas") is Array else []):
		if _sno(a) > 0:
			names[_sno(a)] = String(storage.sno_info(_sno(a)).get("name", ""))
	var picked := pick_areas(String(storage.sno_info(int(out.world)).get("name", "")), names)
	out["own_areas"] = names.keys()
	out["main_area"] = picked[0]
	var told := {}      # a room's scene -> the area the portal to its start names
	for g in out.get("portals", []):
		if int(g.get("area", -1)) > 0 and int(g.get("world", -1)) == int(out.world):
			for s in out.get("starts", []):
				if int(s.get("entrance", 0)) == int(g.get("entrance_to_find", -1)):
					told[int(s.scene)] = int(g.area)
	for v in out.areas:
		if int(v.level_area) == ALTERNATE_AREA and told.has(int(v.scene)):
			v.level_area = told[int(v.scene)]
		elif int(v.level_area) == ALTERNATE_AREA and int(picked[1]) > 0:
			v.level_area = picked[1]


## [the main area, the second one] of `names` {area: its name}, -1 for none. HYPOTHESIS: the main one is named as the world is
## (of 300 worlds with more than one area 263 have such a one; else the first by name), the second ends in 2.
static func pick_areas(world_name: String, names: Dictionary) -> Array:
	var main := -1
	var second := -1
	for a in names:
		if names[a] == world_name:
			main = a
		elif String(names[a]).ends_with("2") and (second < 0 or String(names[a]) < String(names[second])):
			second = a
	if main < 0:
		for a in names:
			if a != second and (main < 0 or String(names[a]) < String(names[main])):
				main = a
	return [main if main > 0 else second, second if main > 0 else -1]


## Marker sets of no scene's layer whose markers the quests name in this world of tiles (EliasPalace_MageHoldout, 577907, and
## EliasPalace_OverlookFight, 578414: quest 574680, phases 49 and 44): the game's server puts them down, no record says
## where. The rooms' own layers hold points with an actor group for it ("MarkerLocation"). OURS: such a set stands
## 1. so that its actor of a point's group is on that point (elias_boss of 578414 and marker 209 of the room
##    ProtoDun_South_S_POI_EliasPalace are both of 0xe6ca2955), else
## 2. at the point of the layer another callback of the same phase names (1072731:2 beside 577907:11), else at that marker.
## 3. in the middle of the room the world ends in (end_room), when it is no bigger than a cell and the quest names this world
##    for it: QST_Naha_Teganze01_Cellar_Contents, 1957866, the ghosts and the trigger of quest 1478607, phase 246.
##    Before 2.: in the middle of the room whose layer goes by the set's own name (twin_sets).
## It is turned as the point is (in 1. so that the actor looks as the point does), to the nearest quarter turn of the room:
## the trigger of 578414, 12 m wide, then lies across the passage from the room's first half to Elias' chamber.
## Its markers join `d.markers`; `d.set_places` {marker set: Transform3D} says where its foes are put down (prologue.gd).
const PLACE_POINT := 41245      # MarkerLocation
const START_POINT := 314        # Start_Location_0
static func place_sets(storage, d: Dictionary, quests: Array) -> void:
	var places := {}
	d["set_places"] = places
	var standing := {}      # marker set -> true
	for k in d.markers:
		standing[int(String(k).get_slice(":", 0))] = true
	var loose := {}         # marker set -> the markers of standing sets named beside it
	for q in quests:
		for ph in (q.get("arQuestPhases", []) if q is Dictionary else []):
			var beside := []
			var mine := {}
			for cs in ph.get("arCallbackSets", []):
				for cb in cs.get("arCallbacks", []):
					var asked := {}
					_handles(cb, asked)
					for ms in asked:
						if standing.has(ms):
							for id in asked[ms]:
								beside.append("%d:%d" % [ms, id])
						elif not String(storage.sno_info(ms).get("name", "")).contains(" (") and tile_scenes(storage, [ms], int(d.world)).is_empty():
							mine[ms] = bool(mine.get(ms, false)) or _sno(cb.get("snoWorld")) == int(d.world)
			for ms in mine:
				if mine[ms] or not beside.is_empty():
					(loose.get_or_add(ms, []) as Array).append_array(beside)
	var rooms_of := _twin_places(storage, d, quests)
	var small_of := _small_places(storage, d, quests)
	for ms in small_of:
		if not standing.has(ms) and not rooms_of.has(ms):
			loose[ms] = []
	for ms in rooms_of:
		loose.get_or_add(ms, [])
	if loose.is_empty():
		return
	var points := []        # {key, set, groups, xf}
	for c in d.chunks:
		var at := Transform3D(Basis((c.get("rotation", Quaternion.IDENTITY) as Quaternion).normalized()), c.get("position", Vector3.ZERO) as Vector3)
		for l in storage.scene_layout(int(c.scene)).get("layers", []):
			var ms := int(l.get("marker_set", -1))
			var text: String = storage.record_json(ms) if ms > 0 else ""
			if not text.contains("\"MarkerLocation\""):
				continue
			for m in _set_markers(JSON.parse_string(text)):
				if m.sno == PLACE_POINT and not (m.groups as Array).is_empty():
					points.append({"key": "%d:%d" % [ms, m.id], "set": ms, "groups": m.groups, "xf": at * (m.xf as Transform3D), "room": at.basis.get_euler().z})
	for ms in loose:
		var own := _set_markers(JSON.parse_string(storage.record_json(ms)))
		var xf = small_of.get(ms)
		var why := "at the layer named after the world on an arena" if xf != null else ""
		for m in own:
			for p in points:
				if xf == null and (m.groups as Array).any(func(g): return g in p.groups):
					var turn := _quarter((p.xf as Transform3D).basis.get_euler().z - (m.xf as Transform3D).basis.get_euler().z, p.room)
					xf = Transform3D(turn, (p.xf as Transform3D).origin - turn * (m.xf as Transform3D).origin)
					why = "its %d is of a group with %s" % [m.sno, p.key]
		if xf == null and rooms_of.has(ms):
			xf = rooms_of[ms]
			why = "in the room whose layer has its name"
		if xf == null:
			for k in loose[ms]:
				for p in points:
					if xf == null and int(p.set) == int(String(k).get_slice(":", 0)):
						xf = Transform3D(_quarter((p.xf as Transform3D).basis.get_euler().z, p.room), (p.xf as Transform3D).origin)
						why = "at %s, beside %s" % [p.key, k]
			if xf == null and not (loose[ms] as Array).is_empty():
				xf = Transform3D(Basis.IDENTITY, d.markers[loose[ms][0]].position)
				why = "at %s" % loose[ms][0]
			if xf == null and d.get("end") is Vector3 and d.end != Vector3.INF and _span(own) <= CELL:
				xf = Transform3D(Basis.IDENTITY, d.end)
				why = "in the last room"
		if xf == null:
			print("gates: nothing says where the marker set %d (%s) stands" % [ms, storage.sno_info(ms).get("name", "")])
			continue
		places[ms] = xf
		print("gates: the marker set %d (%s) stands at %s: %s (OURS)" % [ms, storage.sno_info(ms).get("name", ""), (xf as Transform3D).origin.snapped(Vector3.ONE * 0.1), why])
		for m in own:
			if m.sno > 0:
				d.markers["%d:%d" % [ms, m.id]] = TriggerShape.put({"position": (xf as Transform3D) * (m.xf as Transform3D).origin, "sno": m.sno,
					"name": String(storage.sno_info(m.sno).get("name", "")), "to_come": true}, m.shape, ((xf as Transform3D) * (m.xf as Transform3D)).basis.get_rotation_quaternion())      # (not put down yet)


# The turn about the height nearest to `yaw` that is a quarter turn of a room turned by `room`.
static func _quarter(yaw: float, room: float) -> Basis:
	return Basis(Vector3(0, 0, 1), room + roundf((yaw - room) / (PI / 2)) * (PI / 2))


# How wide the markers lie apart, in metres.
static func _span(own: Array) -> float:
	var box := AABB(own[0].xf.origin, Vector3.ZERO) if not own.is_empty() else AABB()
	for m in own:
		box = box.expand((m.xf as Transform3D).origin)
	return maxf(box.size.x, box.size.y)


## [{id, sno, groups, xf}] of a marker set's record.
static func _set_markers(rec) -> Array:
	var out := []
	for m in (rec.get("tMarkerSet", []) if rec is Dictionary else []):
		if not m is Dictionary or not m.get("transform") is Dictionary:
			continue
		var groups := []
		for b in m.get("ptBase", []):
			for v in (b.get("ptServerData", []) if b is Dictionary and b.get("ptServerData") is Array else []):
				if v is Dictionary and v.get("arActorGroups") is Array:
					groups.append_array(v.arActorGroups)
		var q: Dictionary = m.transform.q
		out.append({"id": int(m.get("nID", -1)), "sno": _sno(m.get("snoname")), "groups": groups, "shape": TriggerShape.of_record(m),
			"xf": Transform3D(Basis(Quaternion(q.x, q.y, q.z, q.w).normalized()), _vec(m.transform.get("wp")))})
	return out


## A number for where the tiles of a world (read_tiles) stand: another one when any of them stands elsewhere.
static func layout_mark(d: Dictionary) -> int:
	return hash((d.get("chunks", []) as Array).map(func(c): return [int(c.scene), Vector3i((c.position as Vector3).round())]))


## The scenes whose layers these marker sets are: a scene's layer is named "<scene> (<layer>)". The chains' quests name
## 113 of them (90 with a label), beside 260 of the subzones' own. A scene named anew keeps its layers' old name
## (TT_Step_City_to_Protodun_Jail_NSEW_01 holds "TT_StepCity_ProtoDunJail_NSEW_01 (...)"): told by the scene's list.
static var _scene_ids := {}
static var _renamed = null   # {a layer's name before " (", or its id: the scene}, storage.renamed_layers
static func _renamed_of(storage) -> Dictionary:
	if _renamed == null:
		_renamed = storage.renamed_layers() if storage.has_method("renamed_layers") else {}
	return _renamed


## A set of a name of its own may be a layer of several scenes (2531300, CSD_Skov_Lycander_Spear_01_FirstWing_BPMS, of
## Forest_Skovos_NEW_01 and Forest_Skovos_NEW_POI_Spear_01): then it is of the one among the tiles of `world`, HYPOTHESIS: of
## several the newest, a copy made for the quest. With no world told such a set has no scene.
static var _pools := {}      # world -> its tiles
static func _set_scene(storage, ms: int, world: int) -> int:
	var its = _renamed_of(storage).get(ms, -1)
	if not (its is PackedInt32Array):
		return int(its)
	if world <= 0 or not storage.has_method("dungeon_tiles"):
		return -1
	var here := Array(its).filter(func(s): return _tiles_of(storage, world).has(s))
	return -1 if here.is_empty() else int(here.max())


## The sets of no scene that go by the name of a layer of the world's tiles: [[the layer, its scene, the set, the set's
## record], ...]. "Cave_Flooded_FLEX_POI_BossRoom (CSD_Hawe_Marsh_SnakeDen_BossRoom)", 720937, and the set
## CSD_Hawe_Marsh_SnakeDen_BossRoom, 731333, with the snake queen and the box of quest 598875; the two have one label too.
## 60 sets have such a layer; HYPOTHESIS: they are put down in that room.
static var _twins := {}      # world -> them
static var _twin_names = null   # [[the layer, the set], ...] of all scenes
static func twin_sets(storage, world: int) -> Array:
	if not _twins.has(world):
		var out := []
		if _twin_names == null:
			var plain := {}
			var layers := []
			for e in storage.toc_entries(24):
				var n := String(e.name)
				if n.ends_with(")"):
					layers.append([n, int(e.id)])
				else:
					plain[n] = int(e.id)
			_twin_names = []
			for l in layers:
				var its: int = plain.get((l[0] as String).get_slice(" (", (l[0] as String).get_slice_count(" (") - 1).trim_suffix(")"), -1)
				if its > 0:
					_twin_names.append([l[1], its])
		if storage.has_method("dungeon_tiles"):
			for l in _twin_names:
				var of := tile_scenes(storage, [l[0]], world)
				if not of.is_empty() and _tiles_of(storage, world).has(int(of[0])):
					out.append([l[0], int(of[0]), l[1], JSON.parse_string(storage.record_json(l[1]))])
		_twins[world] = out
	return _twins[world]


static func _has_actor(record, actor: int) -> bool:
	return record is Dictionary and record.get("tMarkerSet") is Array \
		and (record.tMarkerSet as Array).any(func(m): return m is Dictionary and _sno(m.get("snoname")) == actor)


## The actors a quest's record names (snoActor), into {actor: true}.
static func _actors_of(x, into: Dictionary) -> void:
	if x is Dictionary:
		if _sno(x.get("snoActor")) > 0:
			into[_sno(x.snoActor)] = true
		for v in x.values():
			_actors_of(v, into)
	elif x is Array:
		for v in x:
			_actors_of(v, into)


## The sets of no scene that name a quest's actor and whose room stands: {set: the room's middle, turned as the room is}.
static func _twin_places(storage, d: Dictionary, quests: Array) -> Dictionary:
	var out := {}
	var asked := {}
	for q in quests:
		_actors_of(q, asked)
	for t in twin_sets(storage, int(d.world)):
		for c in d.chunks:
			if int(c.scene) & 0xffffff != t[1] or out.has(t[2]):
				continue
			var label := _label_of(JSON.parse_string(storage.record_json(int(t[0]))))
			var place := int(c.scene) >> 24
			if label != 0 and not (d.get("labels", {}) as Dictionary).has(label) and not (place > 0 and label in d.get("own_labels", {}).get(place, PackedInt64Array())):
				continue      # (the room stands, but without that layer)
			if not _set_markers(t[3]).any(func(m): return asked.has(m.sno)):
				continue
			# (its floor is as high as the point of the room's own nearest to its middle: 3.2 m under the tile's zero there)
			var cells: Vector2i = c.get("cells", Vector2i.ONE)
			var middle := Vector3(cells.x, cells.y, 0) * CELL / 2.0
			var best := INF
			for m in storage.scene_layout(int(c.scene)).get("markers", []):
				var p: Vector3 = m.position
				var far := Vector2(p.x - middle.x, p.y - middle.y).length()
				if int(m.sno) in [START_POINT, PLACE_POINT] and far < best:
					best = far
					middle.z = p.z
			var turn := Basis((c.get("rotation", Quaternion.IDENTITY) as Quaternion).normalized())
			out[t[2]] = Transform3D(turn, (c.position as Vector3) + turn * middle)
	return out


## Where the sets of small quests no layer places go (small_arena): {set: its place}.
static func _small_places(storage, d: Dictionary, quests: Array) -> Dictionary:
	var out := {}
	for q in quests:
		for ph in (q.get("arQuestPhases", []) if q is Dictionary else []):
			for cs in ph.get("arCallbackSets", []):
				for cb in cs.get("arCallbacks", []):
					var mm: Dictionary = cb.get("tScriptMessageMap", {})
					if int(mm.get("eEventType", -1)) != EVENT_SMALL_DONE or _sno(cb.get("snoWorld")) != int(d.world):
						continue
					for f in mm.get("arEventFilters", []):
						for m in f.get("pMessageFilter", []):
							var small := _sno(m.get("snoQuest")) if m is Dictionary else -1
							var arena := small_arena(storage, small, int(d.world)) if small > 0 else []
							for c in (d.chunks if not arena.is_empty() else []):
								if int(c.scene) & 0xffffff == arena[1] and (int(c.scene) >> 24 > 0 or not out.has(small_set(storage, small))):
									out[small_set(storage, small)] = Transform3D(Basis((c.get("rotation", Quaternion.IDENTITY) as Quaternion).normalized()), c.position as Vector3) \
										* Transform3D(Basis.IDENTITY, arena[2])
	return out


## The sets of a name of their own that belong to the tiles of `world`: [[set, its scene, its record as text], ...].
static var _own_sets := {}   # world -> them
static func own_sets(storage, world: int) -> Array:
	if not _own_sets.has(world):
		var out := []
		var others := _renamed_of(storage)
		for ms in others:
			if not (ms is int):
				continue
			var scene := _set_scene(storage, ms, world)
			if scene > 0 and storage.has_method("dungeon_tiles") and (_tiles_of(storage, world)).has(scene):
				out.append([ms, scene, storage.record_json(ms)])
		_own_sets[world] = out
	return _own_sets[world]


static func _tiles_of(storage, world: int) -> PackedInt32Array:
	if not _pools.has(world):
		_pools[world] = storage.dungeon_tiles(world)
	return _pools[world]


static func tile_scenes(storage, named: Array, world := -1) -> Array:
	if _scene_ids.is_empty():
		for e in storage.toc_entries(33):
			_scene_ids[String(e.name)] = int(e.id)
	var out := []
	for ms in named:
		var name := String(storage.sno_info(int(ms)).get("name", ""))
		var base := name.substr(0, maxi(name.rfind(" ("), 0))
		var scene := int(_scene_ids.get(base, -1))
		if scene <= 0 and name != "":
			var others := _renamed_of(storage)
			scene = _set_scene(storage, int(ms), world) if others.has(int(ms)) else int(others.get(base, -1)) if base != "" else -1
		if scene > 0 and not (scene in out):
			out.append(scene)
	return out


## The markers `record` (a quest's) names in the own layers of scenes of world `world`, by "set:id": such a layer's
## numbers are its scene's, which stands where the world has it. The first tablet of the pilgrimage is one (536348, phase
## 382: marker 626 of "Sanctuary_Eastern_Continent_N18_E04 (Merged_Props)", 1024801).
static func scene_markers(storage, world: int, record) -> Dictionary:
	var asked := {}      # marker set -> {marker id: true}
	_handles(record, asked)
	var of := {}         # scene -> its sets
	for ms in asked:
		for scene in tile_scenes(storage, [ms]):
			of.get_or_add(scene, []).append(ms)
	var out := {}
	if of.is_empty() or world <= 0:
		return out
	for c in storage.world_layout(world).get("chunks", []):
		for ms in of.get(int(c.scene), []):
			var rec = JSON.parse_string(storage.record_json(ms))
			if not rec is Dictionary:
				continue
			var at := Transform3D(Basis((c.get("rotation", Quaternion.IDENTITY) as Quaternion).normalized()), c.position)
			for m in rec.get("tMarkerSet", []):
				var key := "%d:%d" % [ms, int(m.get("nID", -1))]
				if (asked[ms] as Dictionary).has(int(m.get("nID", -1))) and not out.has(key):
					var sno := _sno(m.get("snoname"))
					out[key] = {"position": at * _vec((m.transform as Dictionary).get("wp")), "sno": sno, "name": String(storage.sno_info(sno).get("name", "")) if sno > 0 else ""}
	return out


static func _handles(x, out: Dictionary) -> void:
	if x is Dictionary:
		if x.has("snoMarkerSet") and x.has("nID") and _sno(x.snoMarkerSet) > 0:
			out.get_or_add(_sno(x.snoMarkerSet), {})[int(x.nID)] = true
		for v in x.values():
			_handles(v, out)
	elif x is Array:
		for v in x:
			_handles(v, out)


## The layers made for a room's scene ("<scene> (<layer>)") with the room's label that the scene's own list leaves out:
## Ancients_Ruins_EW_POI_HoldoutTunnel_01 (CSD_Frac_Underworld_AncientCity_Holdout), 977404, whose person and doors quest
## 486212 names. Of those without a label the ones the quests name (`named`): the petals of quest 525526 lie on
## "Pale_Scos_FLEX_POI_IGC_SLD_EldhaimeEstate_01 (Game_Props)", 707718. `stand`: the rooms that the layout holds.
## {place in `rooms` + 1: marker sets}.
static func _unlisted(storage, rooms: Array, stand: Dictionary, named: Array, world := -1) -> Dictionary:
	var out := {}
	var starts := {}      # "<scene> (": [variants]
	for v in stand:
		if int(v) < 1 or int(v) > rooms.size():
			continue
		var scene := int(rooms[int(v) - 1][0])
		var others := _renamed_of(storage)
		for base in [String(storage.sno_info(scene).get("name", ""))] + others.keys().filter(func(k): return k is String and int(others[k]) == scene):
			starts[base + " ("] = (starts.get(base + " (", []) as Array) + [int(v)]
	if starts.is_empty():
		return out
	# (a set of a name of its own that the game's files give to the scene: the ship's middle deck of quest 2128116 is 2294182,
	# CSD_Hawe_SailtoSkovos_Boat_02_BPMS, on Skov_Ship_POI_MiddleDeck)
	for ms in named:
		var its := _set_scene(storage, int(ms), world)
		for v in (stand if its > 0 else {}):
			if int(v) >= 1 and int(v) <= rooms.size() and int(rooms[int(v) - 1][0]) == its:
				var label := _label_of(JSON.parse_string(storage.record_json(int(ms))))
				if label == 0 or label == int(rooms[int(v) - 1][3]):
					var of: PackedInt32Array = out.get(int(v), PackedInt32Array())
					of.append(int(ms))
					out[int(v)] = of
	for e in storage.toc_entries(24):
		var full := String(e.name)
		var cut := full.rfind(" (")
		if cut < 0 or not starts.has(full.substr(0, cut + 2)):
			continue
		var label := _label_of(JSON.parse_string(storage.record_json(int(e.id))))
		for v in starts[full.substr(0, cut + 2)]:
			if label == int(rooms[v - 1][3]) if label != 0 else int(e.id) in named:
				var of: PackedInt32Array = out.get(v, PackedInt32Array())
				if not of.has(int(e.id)):
					of.append(int(e.id))
				out[v] = of      # (one the scene does list is not laid twice)
	return out


# As _unlisted, for the tiles that are no quest's room: the labelled layers of theirs that are named (or awaited,
# layers_awaited) and that the scene's own list leaves out, by the scene: {scene: marker sets} joined to `out`.
# "Cave_Root_E_Entrance_01 (CSD_Scos_WeepingCairns_ExitTrigger)", 580296.
static func _unlisted_plain(storage, chunks: Array, rooms: Array, named: Array, out: Dictionary, world := -1) -> Dictionary:
	var plain := {}
	for c in chunks:
		if int(c.scene) >> 24 == 0 and not rooms.any(func(r): return int(r[0]) == int(c.scene)):
			plain[int(c.scene)] = true
	for ms in named:
		for scene in tile_scenes(storage, [ms], world):
			if plain.has(scene) and _label_of(JSON.parse_string(storage.record_json(int(ms)))) != 0:
				var of: PackedInt32Array = out.get(scene, PackedInt32Array())
				if not of.has(int(ms)):
					of.append(int(ms))
				out[scene] = of
				print("gates: layer %d %s is laid with its tile" % [int(ms), storage.sno_info(int(ms)).get("name", "")])
	return out


## W3i3. Before the tiles of world `world` are measured (where their exits' floors lie, who stands on what): of their labelled layers
## those this world's rooms and quests name, and no other world's plan. Read with every layer, the streets of Temis were shut by
## what a smugglers' run puts in them (an unseen box of 4 by 8 m in the exit of 2131114), and the exits' heights were of roofs.
static func _measured_by(storage, world: int, rooms: Array, named: Array) -> void:
	if not storage.has_method("set_layer_labels"):
		return
	var labels := {}
	for r in rooms:
		labels[int(r[3])] = true
	for ms in named:
		labels[_label_of(JSON.parse_string(storage.record_json(int(ms))))] = true
	labels.erase(0)
	var out := PackedInt32Array()
	if storage.has_method("dungeon_pool_sets") and Rules.flag("world.plans_of_own", true):
		var mine: PackedInt32Array = storage.dungeon_pool_sets(world)
		for ms in storage.dungeon_pool_sets(0):
			if not mine.has(ms) and not named.any(func(x): return int(x) == int(ms)):
				out.append(ms)
	storage.set_layer_labels(true, PackedInt64Array(labels.keys()), {}, {0: out})


## W3i2. The listed layers of these tiles that have no place in world `world`. A tile lists the plans of several worlds
## ("..._BPMS", 2241606 on the boss's hall 2135753): one that another world's pools name and not this one's, nor a quest
## here, is not laid. And OURS: where this world's own plan holds a portal to a world it names, the hall goes on, so its form
## without a way on ("<hall>_BPMS_DeadEnd": a wall and a blocked door before the passage) is left out.
static func _not_here(storage, world: int, chunks: Array, named: Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	if not storage.has_method("dungeon_pool_sets") or not Rules.flag("world.plans_of_own", true):
		return out
	var all := {}
	for ms in storage.dungeon_pool_sets(0):
		all[int(ms)] = true
	var mine := {}
	for ms in storage.dungeon_pool_sets(world):
		mine[int(ms)] = true
	var seen := {}
	for c in chunks:
		var id := int(c.scene) & 0xffffff
		if seen.has(id):
			continue
		seen[id] = true
		var rec = JSON.parse_string(storage.record_json(id))
		var on := false
		var ends := []
		for l in (rec.get("arLayers", []) if rec is Dictionary else []):
			var n = l.get("snoLayerMarkerset") if l is Dictionary else null
			if not n is Dictionary:
				continue
			var ms := int(n.get("sno", -1))
			if String(n.get("name", "")).ends_with("_BPMS_DeadEnd"):
				ends.append(ms)
			elif all.has(ms) and not mine.has(ms) and not named.any(func(x): return int(x) == ms):
				out.append(ms)
				print("gates: layer %d %s is another world's plan, not laid in %d" % [ms, n.get("name", ""), world])
			elif mine.has(ms) and not on:
				on = _leads_on(JSON.parse_string(storage.record_json(ms)))
		if on:
			for ms in ends:
				out.append(ms)
				print("gates: the hall %d goes on in world %d: its dead end %d is not laid (OURS)" % [id, world, ms])
	return out


# Whether a marker set holds a portal to a world it names.
static func _leads_on(marker_set) -> bool:
	for m in (marker_set.get("tMarkerSet", []) if marker_set is Dictionary else []):
		var base = m.get("ptBase") if m is Dictionary else null
		if not base is Array or base.is_empty() or not base[0] is Dictionary:
			continue
		for g in (base[0].get("ptActorGizmoData") if base[0].get("ptActorGizmoData") is Array else []):
			for p in (g.get("ptPortalGizmoData") if g.get("ptPortalGizmoData") is Array else []):
				if p.get("snoSpecifiedWorld") is Dictionary and int(p.snoSpecifiedWorld.get("sno", -1)) > 0:
					return true
	return false


static func _label_of(marker_set) -> int:
	var label = marker_set.get("nLabel") if marker_set is Dictionary else null
	return (label as String).hex_to_int() if label is String and (label as String).begins_with("0x") else 0


## The rooms of world `world` the quests `ids` lead through, in the order their phases name them: [[scene, side in,
## side out, label], ...] (sides as eDRLGTileType's bits: 1 x-, 2 x+, 4 y+, 8 y-; 0: not known). A room is a tile with one
## label on: quest 486212 goes through Ancients_Ruins_NS_POI_HoldoutTunnel_01 twice, for the petals and for the holdout.
## A door (eGizmoType 0) a phase has him open is where he leaves the room when no later phase names a marker of it,
## else where he comes in. OURS: the order and the sides are ways the quest tells, no record says them outright.
static func rooms(storage, world: int, ids: Array) -> Array:
	var visits := []     # [set, marker, opened]; [group, its number] for a place told by an actor group
	var leads := {}      # set -> [the events that lead on by its markers]
	var world_name := String(storage.sno_info(world).get("name", "")).to_lower()
	for id in ids:
		var q = JSON.parse_string(storage.record_json(int(id)))
		if not (q is Dictionary):
			continue
		var phases := {}
		for ph in q.get("arQuestPhases", []):
			phases[int(ph.get("dwUID", -1))] = ph
		var todo := [Chains.start_phase(q)]
		var seen := {}
		while not todo.is_empty():
			var uid: int = todo.pop_front()
			if seen.has(uid) or not phases.has(uid):
				continue
			seen[uid] = true
			for cs in phases[uid].get("arCallbackSets", []):
				for cb in cs.get("arCallbacks", []):
					var w := _sno(cb.get("snoWorld"))
					if w > 0 and w != world:
						continue
					var mm: Dictionary = cb.get("tScriptMessageMap", {})
					for f in mm.get("arEventFilters", []):
						for m in f.get("pMessageFilter", []):
							if m is Dictionary and m.get("tMarkerHandle") is Dictionary and _sno(m.tMarkerHandle.get("snoMarkerSet")) > 0:
								visits.append([_sno(m.tMarkerHandle.snoMarkerSet), int(m.tMarkerHandle.get("nID", -1)), int(mm.get("eEventType", -1)) == EVENT_USED])
								if not (cs.get("ptLink", []) as Array).is_empty():
									leads.get_or_add(_sno(m.tMarkerHandle.snoMarkerSet), []).append(int(mm.get("eEventType", -1)))
							elif m is Dictionary and m.get("gbidActorGroup") is String and int(mm.get("eEventType", -1)) in GROUP_PLACES:
								visits.append(["group", String(m.gbidActorGroup).hex_to_int()])
							elif m is Dictionary and _sno(m.get("snoLevelArea")) > 0:
								visits.append(["area", _sno(m.snoLevelArea)])
							elif m is Dictionary and _sno(m.get("snoActor")) > 0 and int(mm.get("eEventType", -1)) in [0, 10, 11, 32, 51, 78]:
								visits.append(["actor" if int(mm.eEventType) in [10, 11, 32, 78] else "foe", _sno(m.snoActor)])
							elif m is Dictionary and _sno(m.get("snoQuest")) > 0 and int(mm.get("eEventType", -1)) == EVENT_SMALL_DONE:
								var hall := small_room(storage, _sno(m.snoQuest), world_name)
								if hall > 0:
									visits.append([hall, -1, false])
								elif w == world:
									var arena := small_arena(storage, _sno(m.snoQuest), world)
									if not arena.is_empty():
										visits.append([arena[0], -1, false])
				for l in cs.get("ptLink", []):
					todo.append(int(l.get("dwDestinationPhaseUID", -1)))
	visits = _group_visits(storage, world, _area_visits(storage, world, world_name, visits))
	var out := []
	var at := {}         # "scene:label" -> its place in `out`
	var last := {}       # ... -> the last visit
	var records := {}
	var keys := []
	var labelled := {}   # scene -> the first label the quests name for it
	for v in visits:
		var of := tile_scenes(storage, [v[0]], world)
		if not of.is_empty() and not labelled.has(int(of[0])):
			var l := _label_of(JSON.parse_string(storage.record_json(int(v[0]))))
			if l != 0:
				labelled[int(of[0])] = l
	for i in visits.size():
		var ms: int = visits[i][0]
		if not records.has(ms):
			var of := tile_scenes(storage, [ms], world)
			records[ms] = {} if of.is_empty() else {"scene": int(of[0]), "record": JSON.parse_string(storage.record_json(ms))}
		if (records[ms] as Dictionary).is_empty() or not (records[ms].record is Dictionary):
			keys.append("")
			continue
		var label := _label_of(records[ms].record)
		# a layer every dungeon shares is of the room its scene stands for with a label of the quest's
		if label == 0 and labelled.has(int(records[ms].scene)):
			label = labelled[int(records[ms].scene)]
		var key := "%d:%d" % [int(records[ms].scene), label]
		keys.append(key)
		last[key] = i
		if not at.has(key):
			at[key] = out.size()
			out.append([int(records[ms].scene), 0, 0, label])
	for i in visits.size():
		if keys[i] == "" or not visits[i][2]:
			continue
		var side := _door_side(storage, records[visits[i][0]], int(visits[i][1]))
		if side != 0:
			out[at[keys[i]]][2 if last[keys[i]] == i else 1] = side
	var by_portal := {}      # the rooms of _area_visits
	for i in visits.size():
		if visits[i].size() > 3 and keys[i] != "":
			by_portal[at[keys[i]]] = true
	for k in out.size():
		var r: Array = out[k]
		if by_portal.has(k) or _by_portal_alone(storage, world, int(r[0])):
			r[1] = int(r[1]) | APART
		if String(storage.sno_info(int(r[0])).get("name", "")).to_lower().contains("entrance"):
			var by := []
			for i in visits.size():
				if keys[i] == "%d:%d" % [int(r[0]), int(r[3])]:
					by.append_array(leads.get(visits[i][0], []))
			if not by.is_empty() and by.all(func(e): return e in COMES):
				r[1] = int(r[1]) | FAR
	return out


# The level areas among the visits by the set that holds the start of the room each is of; those of no such room are left out.
# A portal in one of the quests' rooms says it: it leads within this world to area snoPortalDestLevelArea, to the start
# dwEntranceNameToFind, and that start stands in a layer made for this world ("<scene> (<the world's name, no number>...)").
# of a tile of the world's pools. The Harbinger's room of the tomb of Akarat is named in no other way (1478621, phases 101
# to 111: area 1583540, portal 1628977:71, start 11421 in 1972739 on Cave_Akarat_FLEX_POI_Mephisto_Ribcage; the same start
# stands on Cave_Root_FLEX_POI_Akarat_Harbinger too, 1698693, which this world does not draw from).
static func _area_visits(storage, world: int, world_name: String, visits: Array) -> Array:
	var of := {}      # area -> its start's set
	if visits.any(func(v): return v[0] is String and v[0] == "area"):
		var bases := {}
		for v in visits:
			if v[0] is int:
				for scene in tile_scenes(storage, [v[0]], world):
					bases[String(storage.sno_info(int(scene)).get("name", ""))] = true
		var own := world_name.rstrip("0123456789")
		var beside := []      # the rooms' layers
		var made := []        # the layers made for this world
		for e in storage.toc_entries(24):
			var full := String(e.name)
			var cut := full.rfind(" (")
			if cut > 0 and bases.has(full.substr(0, cut)):
				beside.append(int(e.id))
			if cut > 0 and own != "" and full.substr(cut + 2).to_lower().begins_with(own):
				made.append(int(e.id))
		var pool: PackedInt32Array = storage.dungeon_tiles(world) if storage.has_method("dungeon_tiles") else PackedInt32Array()
		var ends := {}        # the start's name -> the area
		for g in _gizmos_of(storage, beside, "snoPortalDestLevelArea", "ptPortalGizmoData"):
			if _sno(g[1].get("snoSpecifiedWorld")) == world and _sno(g[1].get("snoPortalDestLevelArea")) > 0:
				ends[int(g[1].get("dwEntranceNameToFind", 0))] = _sno(g[1].snoPortalDestLevelArea)
		for g in (_gizmos_of(storage, made, "dwEntranceName", "ptPortalDestGizmoData") if not ends.is_empty() else []):
			var area := int(ends.get(int(g[1].get("dwEntranceName", 0)), -1))
			if area > 0 and not of.has(area) and tile_scenes(storage, [g[0]], world).any(func(s): return pool.has(s)):
				of[area] = [g[0], g[2], false, true]
	var out := []
	for v in visits:
		if not (v[0] is String and v[0] == "area"):
			out.append(v)
		elif of.has(v[1]):
			out.append(of[v[1]])
	return out


## The boss of level area `area`, whom no layer places: {"set", "xf"}, {} when the files say nothing. The area's table of spawns
## (storage.area_sets) names marker sets; the one with a spawner of a boss (`is_boss`: Callable(its record) -> bool) stands at
## the area's MarkerSpawnLocData of type Dungeon_Boss, turned as that is. So stands Harbinger_Boss2 (1760434) of area 1583540
## in the tomb of Akarat (1478621, phase 35): its trigger and the three spawners come to the middle of the arena.
## `tiles`: where the markers' sets stand, [[set, Transform3D]...]; `areas`: the volumes of level areas, [] when unknown.
const BOSS_POINT := "0x4b0aaa46"      # gbidSpawnLocType "Dungeon_Boss"
static func boss_set(storage, area: int, layers: Array, areas: Array, is_boss: Callable) -> Dictionary:
	if not storage.has_method("area_sets"):
		return {}
	for ms in storage.area_sets(area):
		if layers.any(func(l): return int(l[0]) == int(ms)):
			continue      # (its layer has it there)
		var rec = JSON.parse_string(storage.record_json(int(ms)))
		if not (rec is Dictionary) or not is_boss.call(rec):
			continue
		for l in layers:
			var text: String = storage.record_json(int(l[0])) if int(l[0]) > 0 else ""
			if not text.contains(BOSS_POINT):
				continue
			var there = JSON.parse_string(text)
			for m in (there.get("tMarkerSet", []) if there is Dictionary else []):
				if not (m is Dictionary) or str(_first(m.get("ptBase")).get("gbidSpawnLocType", "")) != BOSS_POINT:
					continue
				var q: Dictionary = m.transform.q
				var xf: Transform3D = (l[1] as Transform3D) * Transform3D(Basis(Quaternion(q.x, q.y, q.z, q.w).normalized()), _vec(m.transform.get("wp")))
				if areas.is_empty() or area in areas_at(areas, xf.origin):
					return {"set": int(ms), "xf": xf}
	return {}


# [[set, the gizmo data `kind`, the marker]...] of the sets that hold `word` at all.
static func _gizmos_of(storage, sets: Array, word: String, kind: String) -> Array:
	var out := []
	for ms in sets:
		var text: String = storage.record_json(int(ms))
		var rec = JSON.parse_string(text) if text.contains(word) else null
		for m in (rec.get("tMarkerSet", []) if rec is Dictionary else []):
			var d := _first(_first(_first(m.get("ptBase")).get("ptActorGizmoData")).get(kind)) if m is Dictionary else {}
			if not d.is_empty():
				out.append([int(ms), d, int(m.get("nID", -1))])
	return out


## Where one comes out in level area `area` of these tiles: at the start the portal to it names. Vector3.INF: no portal says.
static func area_start(d: Dictionary, area: int) -> Vector3:
	for g in d.get("portals", []):
		if area > 0 and int(g.get("area", -1)) == area and int(g.get("world", -1)) == int(d.get("world", -2)):
			for s in d.get("starts", []):
				if int(s.get("entrance", 0)) == int(g.get("entrance_to_find", -1)):
					return s.position
	return Vector3.INF


const APART := 16   # added to a room's side in (SwStorage.dungeon_layout)
## An entrance tile that the quest goes on by the hero's coming to, and by nothing else there, is the one he leaves by:
## Pale_Scos_S_Entrance_01 with the layer "(EldhaimeRuinsExit)" (532967), Cave_Mine_E_Entrance_POI_OldMines_01 with the
## trigger Quest_FracPeaks_GV_OldMines_Exit (480289). Of the eight quests that name such a tile the others have people there or
## things that lead nowhere, and their layers are called "_Entrance" and "_Intro" (605054, 574680). HYPOTHESIS. dungeon.h lays
## it as the far end when it is one of a pool of entrances.
const FAR := 32
const COMES := [52, 60]
const PLAIN_START := 172   # the entrance name of a tile set's plain starts (Frac_Pine_*_Entrance_01)

## Whether one comes to and leaves the tile `scene` by portals within world `world`: it holds a start with an entrance
## name of its own and a portal into the same world (Custom_FLEX_POI_Veneration_Terror of the Shrouded Woods: the crypt
## a portal of the woods leads to). OURS: such a room is laid by itself, joined to no other tile.
static func _by_portal_alone(storage, world: int, scene: int) -> bool:
	var t = JSON.parse_string(storage.record_json(scene))
	if not (t is Dictionary) or String(storage.sno_info(scene).get("name", "")).to_lower().contains("entrance"):
		return false
	var got := blank()
	var sets := {}
	for l in t.get("arLayers", []):
		var ms := _sno(l.get("snoLayerMarkerset"))
		if ms > 0:
			collect(storage, ms, Transform3D.IDENTITY, got, {}, sets)
	return (got.starts as Array).any(func(s): return not (int(s.get("entrance", 0)) in [0, -1, PLAIN_START, 4294967295])) \
		and (got.portals as Array).any(func(p): return int(p.get("world", -1)) == world)


## The tiles' layers that place a thing a quest has the hero come to by its actor alone (events 52, 60: CSD_Exit_Trigger of
## 523697, on four entrance tiles of the Weeping Cairns, all under one label). A thing that stands under several labels, or
## on a layer without one, belongs to nobody's quest in particular: nothing is turned on for it (DRLG_Generic_Boss_Trigger).
## OURS: that such a layer is on, as one the quest names itself is.
static func layers_awaited(storage, quests: Array) -> Array:
	var actors := {}
	for q in quests:
		for ph in (q.get("arQuestPhases", []) if q is Dictionary else []):
			for cs in ph.get("arCallbackSets", []):
				for cb in cs.get("arCallbacks", []):
					var mm: Dictionary = cb.get("tScriptMessageMap", {})
					var fs: Array = mm.get("arEventFilters", [])
					if not (int(mm.get("eEventType", -1)) in [52, 60]) or fs.size() < 2:
						continue
					for pf in fs[1].get("pMessageFilter", []):
						if pf is Dictionary and _sno(pf.get("snoActor")) > 0:
							actors[_sno(pf.snoActor)] = true
	if actors.is_empty() or not storage.has_method("layers_naming"):
		return []
	var found: Dictionary = storage.layers_naming(PackedInt64Array(actors.keys()))
	var out := []
	for a in found:
		var labels := {}
		for ms in found[a]:
			labels[_label_of(JSON.parse_string(storage.record_json(int(ms))))] = true
			if labels.size() > 1:
				break
		if labels.size() == 1 and not labels.has(0):
			out.append_array(Array(found[a]))
	return out


## The events whose place an actor group may tell: a talk (10, 11), a use (32, 78), a coming near (52, 60).
const GROUP_PLACES := [10, 11, 32, 52, 60, 78]
static var _group_layers := {}      # group -> the tiles' layers that hold it: [[set, scene], ...]

## The rooms a quest tells by an actor group alone: the layer made for it holds a marker of the group, and nothing else
## names that layer. Quest 577793 talks with the wolf of "Custom_FLEX_POI_Veneration_Terror (QST_Frac_GV2_Veneration_Terror_
## Wolfisto)" and finds Neyrelle in one of three tiles' "(CSD_Frac_GaleValley_IllusionWoods_Neyrelle)", of which
## the world's tile pools hold one (Frac_Pine_NE_01). OURS: of several in the pools the one whose scene the quests name
## anyway, else the first.
static func _group_visits(storage, world: int, visits: Array) -> Array:
	var ask := PackedInt64Array()
	for v in visits:
		if v[0] is String and v[0] == "group" and not _group_layers.has(v[1]) and not ask.has(v[1]):
			ask.append(v[1])
	if not ask.is_empty() and storage.has_method("layers_naming"):
		var found: Dictionary = storage.layers_naming(ask)
		for g in ask:
			var sets := []
			for ms in found.get(g, []):
				for scene in tile_scenes(storage, [ms]):
					var tile = JSON.parse_string(storage.record_json(scene))
					if tile is Dictionary and int(tile.get("eDRLGTileType", 0)) > 0 and _label_of(JSON.parse_string(storage.record_json(int(ms)))) != 0:
						sets.append([int(ms), scene])
			_group_layers[g] = sets
	var pool: PackedInt32Array = storage.dungeon_tiles(world) if storage.has_method("dungeon_tiles") and visits.any(func(v): return v[0] is String) else PackedInt32Array()
	var scenes := {}
	for v in visits:
		if not (v[0] is String):
			for scene in tile_scenes(storage, [v[0]]):
				scenes[scene] = true
	var out := []
	for v in visits:
		if not (v[0] is String):
			out.append(v)
			continue
		var sets: Array = _group_layers.get(v[1], []).filter(func(s): return pool.has(s[1])) if v[0] == "group" else []
		if sets.is_empty():      # in a set of a name of its own ("..._BPMS"), told by the group or by the actor
			var word: String = "\"0x%08x\"" % int(v[1]) if v[0] == "group" else str(v[1])
			sets = own_sets(storage, world).filter(func(s): return String(s[2]).contains(word)) if v[0] != "foe" else []
			if sets.is_empty() and v[0] != "group":      # in the set that goes by the name of a room's layer
				sets = twin_sets(storage, world).filter(func(s): return _has_actor(s[3], v[1]))
				if sets.is_empty() and v[0] == "actor":      # in a layer made for this world: the lotus 808938 of quest 589546
					sets = world_layers(storage, world).filter(func(s): return _has_actor(s[2], v[1]))
		if sets.is_empty():
			continue
		var known := sets.filter(func(s): return scenes.has(s[1]))
		out.append([(sets if known.is_empty() else known)[0][0], -1, false])
	return out


## The layers of the tiles of `world` that are named after it, "Hawe_Swamp_SE_01 (CSD_Hawe_Verge_CorrosiveSwamp)":
## [[the layer, its scene, its record], ...].
static var _world_layers := {}      # world -> them
static func world_layers(storage, world: int) -> Array:
	if not _world_layers.has(world):
		var out := []
		var tail := (" (" + String(storage.sno_info(world).get("name", "")) + ")").to_lower()
		if tail != " ()" and storage.has_method("dungeon_tiles"):
			for e in storage.toc_entries(24):
				if not String(e.name).to_lower().ends_with(tail):
					continue
				var of := tile_scenes(storage, [int(e.id)], world)
				if not of.is_empty() and _tiles_of(storage, world).has(int(of[0])):
					out.append([int(e.id), int(of[0]), JSON.parse_string(storage.record_json(int(e.id)))])
		_world_layers[world] = out
	return _world_layers[world]


## OURS, no record says it: a small quest a phase waits for that no layer places at all (810088, the maggots' nest of the
## Hungering Swamp) is fought where a layer named after the world lies on an arena tile of it and holds something (1007758,
## with the maggots' nest round (15, 18)). [layer, scene, the middle of its markers], [] when there is none. Of several the
## one with the most markers, and that is said. Its set is put down in that middle (place_sets).
static var _arena_layers := {}
static func small_arena(storage, small: int, world: int) -> Array:
	var key := "%d:%d" % [small, world]
	if _arena_layers.has(key):
		return _arena_layers[key]
	_arena_layers[key] = []
	if not Rules.flag("world.small_quest_arena", true) or not storage.has_method("dungeon_tiles") or small_set(storage, small) <= 0:
		return []
	var sets: Array = [small]
	sets.append_array(Array(storage.prefabs_naming(small)).slice(0, 4))
	for s in sets:      # (some layer places it, whatever its name: it stands there)
		for l in storage.prefabs_naming(int(s), true):
			if not tile_scenes(storage, [int(l)], world).is_empty():
				return []
	var fit := world_layers(storage, world).filter(func(l): return String(storage.sno_info(l[1]).get("name", "")).to_lower().contains("arena") and not _set_markers(l[2]).is_empty())
	if fit.is_empty():
		return []
	fit.sort_custom(func(a, b): return _set_markers(a[2]).size() > _set_markers(b[2]).size() or (_set_markers(a[2]).size() == _set_markers(b[2]).size() and a[0] < b[0]))
	var middle := Vector3.ZERO
	var its := _set_markers(fit[0][2])
	for m in its:
		middle += (m.xf as Transform3D).origin / its.size()
	var heights := its.map(func(m): return (m.xf as Transform3D).origin.z)
	heights.sort()
	middle.z = heights[heights.size() / 2]      # (most stand on the floor: the vault's one far below it pulled the mean 0.3 m under)
	_arena_layers[key] = [fit[0][0], fit[0][1], middle]
	print("gates: small quest %d, which no layer places, is fought at layer %d (%s)%s (OURS)" % [small, fit[0][0], storage.sno_info(fit[0][0]).get("name", ""),
		"" if fit.size() == 1 else ", one of %d that would do" % fit.size()])
	return _arena_layers[key]


## The marker set made for a small quest, the first that holds its marker; -1: none.
static var _small_sets := {}
static func small_set(storage, small: int) -> int:
	if not _small_sets.has(small):
		_small_sets[small] = -1
		for ms in storage.prefabs_naming(small):
			if _has_actor(JSON.parse_string(storage.record_json(int(ms))), small):
				_small_sets[small] = int(ms)
				break
	return _small_sets[small]


const EVENT_SMALL_DONE := 41
static var _small_rooms := {}

## The layer of a tile that holds a small quest a phase waits for (event 41): the one, of those named after this world, that
## places the quest or the set made for it. "Zak_Mona_EW_POI_HoldoutTunnel_01 (CSD_Step_Orbei_OrbeiMonastery_SermonHall)"
## places DOV_Orbei_SermonHallWaves, which holds quest 563651. -1 when there is none.
static func small_room(storage, small: int, world_name: String) -> int:
	var key := "%d:%s" % [small, world_name]
	if not _small_rooms.has(key):
		_small_rooms[key] = -1
		var sets: Array = [small]
		sets.append_array(Array(storage.prefabs_naming(small)).slice(0, 4))
		for s in sets:
			for l in storage.prefabs_naming(int(s), true):
				var name := String(storage.sno_info(int(l)).get("name", "")).to_lower()
				if world_name != "" and name.contains("(" + world_name) and int(_small_rooms[key]) <= 0:
					_small_rooms[key] = int(l)
			if int(_small_rooms[key]) > 0:
				break
		print("gates: small quest %d of world %s stands in layer %d" % [small, world_name, int(_small_rooms[key])])
	return _small_rooms[key]


# The side of its tile a door's marker stands by (eDRLGTileType's bit), 0 for no door or one in the middle.
static func _door_side(storage, of: Dictionary, id: int) -> int:
	for m in of.record.get("tMarkerSet", []):
		if int(m.get("nID", -1)) != id or int(_first(m.get("ptBase")).get("eGizmoType", -1)) != 0:
			continue
		var tile = JSON.parse_string(storage.record_json(int(of.scene)))
		if not (tile is Dictionary):
			return 0
		var half := Vector2(float(tile.get("flTileX", 32)), float(tile.get("flTileY", 32))) * 0.5
		var p := _vec((m.get("transform", {}) as Dictionary).get("wp"))
		var d := Vector2(p.x, p.y) / half - Vector2.ONE
		if maxf(absf(d.x), absf(d.y)) < 0.4:   # OURS: nearer the middle than the edge
			return 0
		var side: int = (1 if d.x < 0.0 else 2) if absf(d.x) > absf(d.y) else (8 if d.y < 0.0 else 4)
		return side if int(tile.get("eDRLGTileType", 0)) & side else 0
	return 0


## The labelled layers of a world's tiles that are on: {label hash: name}. A tile carries layers
## for every dungeon built of it; a layer's marker set names its label (MarkerSetDefinition.nLabel,
## a row of LabelsGlobal, the hash of the tag in the layer's name: "Tile (Theme_Fire)"), and the
## layers every dungeon shares carry none. Which labels a world turns on is the server's choice
## (HYPOTHESIS; no field found for it in the client's files: nothing in the world's, its level
## areas', its archetype's or its quests' records names one). Ours (world.tile_label_by_world_name):
## a label "Kind_Name" is on when Name stands in the world's own name ("Theme_Prologue" in
## "CSD_Frac_Prologue_AbandonedTower"); rule world.tile_labels_on adds labels by name ("A,B").
## A layer the quest itself names is on as well (90 labelled ones over the chains' quests: "Cave_Mine_NS_POI_
## BlockedAmbushTunnel_01 (Quest_Frac_GV_OldMines)" of quest 480289).
static func tile_labels(storage, world: int, chunks: Array, named := [], ordered := {}) -> Dictionary:
	var on := {}
	var world_name := String(storage.sno_info(world).get("name", "")).to_lower()
	var always := {}
	for n in Rules.text("world.tile_labels_on", "").split(",", false):
		always[n.strip_edges().to_lower()] = true
	var by_name := Rules.flag("world.tile_label_by_world_name", true)
	var seen := {}
	for c in chunks:
		if seen.has(int(c.scene)):
			continue
		seen[int(c.scene)] = true
		var rec = JSON.parse_string(storage.record_json(int(c.scene)))
		if not (rec is Dictionary):
			continue
		for l in rec.get("arLayers", []):
			var ms = l.get("snoLayerMarkerset") if l is Dictionary else null
			var full := String(ms.get("name", "")) if ms is Dictionary else ""
			var open := full.rfind("(")
			if open < 0 or not full.ends_with(")"):
				continue
			var tag := full.substr(open + 1, full.length() - open - 2)
			var cut := tag.find("_")
			var name := tag.substr(cut + 1).to_lower() if cut >= 0 else ""
			if int(ms.get("sno", -1)) in named:
				# its label as its record has it: the layer's name may be a later one ("Quest_Frac_GV_OldMines_01")
				var label := _label_of(JSON.parse_string(storage.record_json(int(ms.sno))))
				if label != 0 and not ordered.has("%d:%d" % [int(c.scene) & 0xffffff, label]):
					on[label] = tag
				continue
			if always.has(tag.to_lower()) or (by_name and name != "" and world_name.contains(name)):
				on[label_hash(tag)] = tag
	return on


## A label's number: the game's hash of a table row's name (lower case, h * 33 + c).
# Worker: two tiles that meet with their ways not facing each other. The map of the Necropolis' last room begins at y 32 to
# 42 m, its neighbour ends in the middle of its side, 48 m: both masks shut the other's way, and no foot got into the room
# though its floor goes on along the seam. OURS: each map then also shows a strip `deep` metres wide along the seam, from the
# other's opening to its own nearest. The ground and what stands on it still decide whether one can walk there.
# `chunks` with their masks (scenes.gd _walk_masks); how many strips were opened.
const SEAM_MEET := 1.5       # metres two openings must share
const SEAM_LOOK := 1.5       # how deep from the edge an opening is looked for
static func join_masks(chunks: Array, deep := 4.0) -> int:
	var n := 0
	if deep <= 0.0:
		return 0
	var tiles := chunks.filter(func(c): return bool(c.get("tile", false)) and c.get("mask") is PackedByteArray)
	for a in tiles:
		for b in tiles:
			for along_x in [false, true]:      # the seam runs along y (b lies at a's +x), or along x (at its +y)
				var pa: Vector3 = a.position
				var pb: Vector3 = b.position
				var end := pa.y + float(a.mask_size_y) if along_x else pa.x + float(a.mask_size)
				if absf((pb.y if along_x else pb.x) - end) > 0.1:
					continue
				var a0 := pa.x if along_x else pa.y
				var b0 := pb.x if along_x else pb.y
				var from := maxf(a0, b0)
				var to := minf(a0 + float(a.mask_size if along_x else a.mask_size_y), b0 + float(b.mask_size if along_x else b.mask_size_y))
				for cell in range(0, int((to - from) / 32.0 + 0.5)):
					var c0 := from + 32.0 * cell
					var ra := _openings(a, along_x, true, c0)
					var rb := _openings(b, along_x, false, c0)
					if ra.is_empty() or rb.is_empty():
						continue
					var meet := false
					for x in ra:
						for y in rb:
							if minf(x.y, y.y) - maxf(x.x, y.x) >= SEAM_MEET:
								meet = true
								# OURS: a map may fade out in the last metre before its own exit (the shore room of the Temple of
								# the Deathspeaker, 814010, at y-: 41 of 255 there, 150 beside it): as deep as an opening is looked for, it is one
								_open_strip(a, along_x, true, maxf(x.x, y.x), minf(x.y, y.y), SEAM_LOOK)
								_open_strip(b, along_x, false, maxf(x.x, y.x), minf(x.y, y.y), SEAM_LOOK)
					if meet:
						continue
					var best := []
					for x in ra:
						for y in rb:
							var gap := maxf(x.x, y.x) - minf(x.y, y.y)
							if best.is_empty() or gap < best[0]:
								best = [gap, minf(x.x, y.x), maxf(x.y, y.y)]
					_open_strip(a, along_x, true, best[1], best[2], deep)
					_open_strip(b, along_x, false, best[1], best[2], deep)
					n += 1
	return n


# The open stretches (from, to; metres of the world) of a tile's map along one of its edges, within the 32 m from `c0`.
static func _openings(c: Dictionary, along_x: bool, far: bool, c0: float) -> Array:
	var out := []
	var start := INF
	var step := 0.25
	for i in int(32.0 / step) + 1:
		var u := c0 + (i + 0.5) * step
		var open := false
		if i < int(32.0 / step):
			for k in 3:
				open = open or _mask_at(c, along_x, far, u, SEAM_LOOK * (k + 0.5) / 3.0) >= 0
		if open and start == INF:
			start = u - step * 0.5
		elif not open and start != INF:
			out.append(Vector2(start, u - step * 0.5))
			start = INF
	return out


# The place in the tile's map of the point `u` along an edge and `d` inside it; -1 - place when it is shut.
static func _mask_at(c: Dictionary, along_x: bool, far: bool, u: float, d: float) -> int:
	var p: Vector3 = c.position
	var x := u - p.x if along_x else (float(c.mask_size) - d if far else d)
	var y := (float(c.mask_size_y) - d if far else d) if along_x else u - p.y
	var row := clampi(int(x / float(c.mask_size) * int(c.mask_h)), 0, int(c.mask_h) - 1)      # (rows along x)
	var col := clampi(int(y / float(c.mask_size_y) * int(c.mask_w)), 0, int(c.mask_w) - 1)
	var at := row * int(c.mask_w) + col
	return at if int((c.mask as PackedByteArray)[at]) >= int(c.mask_open) else -1 - at


static func _open_strip(c: Dictionary, along_x: bool, far: bool, u0: float, u1: float, deep: float) -> void:
	var m: PackedByteArray = c.mask
	var u := u0
	while u <= u1:
		var d := 0.05
		while d < deep:
			var at := _mask_at(c, along_x, far, u, d)
			if at < 0:
				m[-1 - at] = 255
			d += 0.1
		u += 0.1
	c["mask"] = m


static func label_hash(name: String) -> int:
	var h := 0
	for b in name.to_lower().to_utf8_buffer():
		h = (h * 33 + int(b)) & 0xffffffff
	return h


## Where a player who walks into the world stands. Ours: the start marker of the tile the layout
## calls the entrance (beside it stands the way out, Portal_Dungeon_Generic_Prefab); without one,
## the first start marker of any tile.
static func entry(d: Dictionary) -> Vector3:
	var any := Vector3.INF
	var best := -1
	# the start called 172 as the entrance tiles' are (the throne of hatred, 585726, has three more within its arena), then
	# that of a tile that holds a way out as well (920739 of the Heart of the Moors, not the fight's own)
	for s in d.get("starts", []):
		if bool(s.get("nowhere", false)):
			continue
		if String(s.role) == "entrance":
			return s.position
		var way: bool = (d.get("portals", []) as Array).any(func(p): return int(p.get("scene", -1)) == int(s.get("scene", -2)) and int(p.get("world_to_choose", -1)) == WORLD_CAME_FROM)
		var is_so := (2 if int(s.get("entrance", 0)) == PLAIN_START else 0) + int(way)
		if is_so > best:
			any = s.position
			best = is_so
	return any


## Whether `p` lies over a tile that holds a way, by more than `beyond` metres past its edge or less.
static func over_tile(chunks: Array, p: Vector3, beyond := 4.0) -> bool:
	return tile_middle(chunks, p, beyond) != Vector3.INF


## The middle of that tile; Vector3.INF where there is none.
static func tile_middle(chunks: Array, p: Vector3, beyond := 0.0) -> Vector3:
	for c in chunks:
		if String(c.get("role", "")) == "perimeter":
			continue
		var xf := Transform3D(Basis(c.get("rotation", Quaternion.IDENTITY) as Quaternion), c.get("position", Vector3.ZERO) as Vector3)
		var at := xf.affine_inverse() * p
		var size := Vector2(c.get("cells", Vector2i.ONE) as Vector2i) * CELL
		if Rect2(Vector2.ZERO, size).grow(beyond).has_point(Vector2(at.x, at.y)):
			return xf * Vector3(size.x / 2.0, size.y / 2.0, at.z)
	return Vector3.INF


## A world of tiles with no start, or whose only ones lie beside the tiles they belong to: the traversals of the Sightless Eye (2402026, 2401482) hold theirs 24 m
## beside themselves, where the plan had another tile, and world 2403840 has no other. OURS: one comes in at the first place the
## quest has there, by the order of its phases: a person or a thing of a group it names, or a marker. Its plan has them on floors.
static func start_by_quest(storage, d: Dictionary, quests: Array) -> void:
	var starts: Array = d.get("starts", [])
	if d.get("start", Vector3.INF) != Vector3.INF:
		return
	if not starts.is_empty():
		d["start"] = starts[0].position      # (where the quests have no place there)
	var of := {}      # an actor group -> the markers of it, "set:id"
	for ms in d.get("named", []):
		for m in _set_markers(JSON.parse_string(storage.record_json(int(ms)))):
			for g in m.groups:
				of[g] = (of.get(g, []) as Array) + ["%d:%d" % [int(ms), int(m.id)]]
	for q in quests:
		for ph in (q.get("arQuestPhases", []) if q is Dictionary else []):
			for cs in ph.get("arCallbackSets", []):
				for cb in cs.get("arCallbacks", []):
					if not _sno(cb.get("snoWorld")) in [-1, 0, int(d.world)]:
						continue
					for f in cb.get("tScriptMessageMap", {}).get("arEventFilters", []):
						for pf in f.get("pMessageFilter", []):
							if not pf is Dictionary:
								continue
							var keys := ["%d:%d" % [_sno(pf.get("snoMarkerSet")), int(pf.get("nMarkerID", -1))]]
							if pf.get("gbidActorGroup") is String:
								keys += of.get(pf.gbidActorGroup, [])
							for k in keys:
								var mk = (d.get("markers", {}) as Dictionary).get(k)
								var mid := tile_middle(d.chunks, mk.position) if mk is Dictionary else Vector3.INF
								if mid != Vector3.INF:
									# (beside it, on the side of the tile's middle: a person may stand there)
									d["start"] = (mk.position as Vector3).move_toward(mid, 3.0)
									print("gates: no start of world %d lies on its tile; one comes in at the quest's first place, %s (OURS)" % [int(d.world), k])
									return


## Whether a way out stands in the room the quest leaves by (rooms() FAR), and that room is not the way in.
static func far_way(d: Dictionary, g: Dictionary) -> bool:
	var n := int(g.get("scene", 0)) >> 24
	var its: Array = d.get("rooms", [])
	return n > 0 and n <= its.size() and (int(its[n - 1][1]) & FAR) != 0 and String(g.get("role", "")) == "exit"


## The level areas whose volumes hold `p` (volumes overlap: a room's own inside its floor's).
## eLevelAreaVolumeShape as read on the records: 0 on volumes of unequal sides (boxes of
## half-sizes vecScale), 1 on one of equal sides. Ours: 1 is taken as a sphere of radius
## vecScale.x, anything else as a box.
static func areas_at(areas: Array, p: Vector3) -> Array:
	var out := []
	for v in areas:
		var l: Vector3 = (v.inv as Transform3D) * p
		var h: Vector3 = v.half
		var inside := l.length() <= absf(h.x) if int(v.shape) == 1 else (absf(l.x) <= absf(h.x) and absf(l.y) <= absf(h.y) and absf(l.z) <= absf(h.z))
		if inside and not (int(v.level_area) in out):
			out.append(int(v.level_area))
	return out


## The portal within its reach of `p` that leads out (to the world the player came from, or to a
## named world), {} when none. `holds`: Callable(condition sno) -> bool for a portal shown by a
## condition, and for those its marker set stands under (`layers_if`).
static func portal_at(portals: Array, p: Vector3, holds: Callable) -> Dictionary:
	for g in portals:
		if (g.position as Vector3).distance_to(p) > float(g.radius):
			continue
		if int(g.condition) > 0 and not bool(holds.call(int(g.condition))):
			continue
		if (g.get("layers_if", []) as Array).any(func(c): return not bool(holds.call(int(c)))):
			continue
		return g
	return {}


## Of the markers a phase waits at, one in whose marker set a start stands: {at, start}; {} if none.
static func start_beside(waited: Array, markers: Dictionary) -> Dictionary:
	for mk in waited:
		if not markers.has(mk):
			continue
		var set_id := String(mk).get_slice(":", 0) + ":"
		for k in markers:
			if String(k).begins_with(set_id) and int(markers[k].get("sno", -1)) == START_POINT:
				return {"at": markers[mk].position, "start": markers[k].position}
	return {}
