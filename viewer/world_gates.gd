extends RefCounted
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
const MARKER_SET_GROUP := 24
const ACTOR_GROUP := 1
const Rules = preload("res://viewer/rules.gd")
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
## that key is free.
static func collect(storage, set_sno: int, at: Transform3D, out: Dictionary, tile := {}, sets := {}, depth := 0) -> void:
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
	for m in ms.get("tMarkerSet", []):
		if not (m is Dictionary):
			continue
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
			out.markers[key] = {"position": xf.origin, "sno": sno, "name": String(sn.get("name", ""))}
		var e := {"set": set_sno, "id": id, "sno": sno, "position": xf.origin, "rotation": xf.basis.get_rotation_quaternion(),
			"scene": int(tile.get("scene", -1)), "role": String(tile.get("role", "")), "nested": depth > 0}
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
				var pg := _first(gz.get("ptPortalGizmoData"))
				var common: Dictionary = pg.get("tCommonPortalData", {}) if pg.get("tCommonPortalData") is Dictionary else {}
				e["world_to_choose"] = int(pg.get("eWorldToChoose", -1))
				# HYPOTHESIS (not met on the records read): a portal to a named world
				e["world"] = maxi(_sno(pg.get("snoSpecifiedWorld")), _sno(common.get("snoSpecifiedWorld")))
				e["entrance_to_find"] = int(pg.get("dwEntranceNameToFind", 0))
				e["portal_type"] = int(pg.get("dwPortalType", -1))
				e["condition"] = _sno(server.get("snoPhasingVisibilityCondition"))
				e["groups"] = server.get("arActorGroups", []) if server.get("arActorGroups") is Array else []
				e["radius"] = _portal_radius(storage, sno)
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
				(out.actors as Array).append(e)
		elif kind == "MarkerPrefabData" and group == MARKER_SET_GROUP:
			(out.prefabs as Array).append(e)
			if depth < Rules.whole("world.prefab_depth", 4):
				# the prefab's markers stand in its marker's frame; its scale moves them apart
				collect(storage, sno, xf * Transform3D(Basis.from_scale(scale), Vector3.ZERO), out, tile, sets, depth + 1)


static func _portal_radius(storage, actor: int) -> float:
	var a = JSON.parse_string(storage.record_json(actor)) if actor > 0 else null
	var r := 0.0
	if a is Dictionary:
		r = float(_first(a.get("ptGizmoData")).get("flOperationRadius", 0.0))
	return maxf(r, Rules.num("world.portal_reach", 1.5))


## A world of tiles, for play: storage.dungeon_layout and what its tiles' marker sets say.
## {"ok", "note", "world", "seed", "length", "chunks", "starts", "portals", "areas", "prefabs",
##  "markers", "start"}: `start` is where a player who walks in stands (Vector3.INF: none found).
static func read_tiles(storage, world: int, seed: int, length: int) -> Dictionary:
	var dl: Dictionary = storage.dungeon_layout(world, seed, length, false, Rules.whole("world.mask_open", 77), Rules.num("world.tile_rise_min", 2.0))
	var out := blank()
	out["world"] = world
	out["seed"] = seed
	out["length"] = length
	out["ok"] = not dl.is_empty() and not (dl.get("chunks", []) as Array).is_empty()
	out["note"] = String(dl.get("note", storage.get_error()))
	out["chunks"] = dl.get("chunks", [])
	out["start"] = Vector3.INF
	if not out.ok:
		return out
	# the tiles' labelled layers this world draws, before any tile is read
	out["labels"] = tile_labels(storage, world, out.chunks)
	if storage.has_method("set_layer_labels"):
		storage.set_layer_labels(true, PackedInt64Array(out.labels.keys()))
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
				out.markers[key] = {"position": at * (m.position as Vector3), "sno": int(m.sno), "name": String(storage.sno_info(int(m.sno)).get("name", ""))}
	out["start"] = entry(out)
	return out


## The labelled layers of a world's tiles that are on: {label hash: name}. A tile carries layers
## for every dungeon built of it; a layer's marker set names its label (MarkerSetDefinition.nLabel,
## a row of LabelsGlobal, the hash of the tag in the layer's name: "Tile (Theme_Fire)"), and the
## layers every dungeon shares carry none. Which labels a world turns on is the server's choice
## (HYPOTHESIS; no field found for it in the client's files: nothing in the world's, its level
## areas', its archetype's or its quests' records names one). Ours (world.tile_label_by_world_name):
## a label "Kind_Name" is on when Name stands in the world's own name ("Theme_Prologue" in
## "CSD_Frac_Prologue_AbandonedTower"); rule world.tile_labels_on adds labels by name ("A,B").
static func tile_labels(storage, world: int, chunks: Array) -> Dictionary:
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
			if always.has(tag.to_lower()) or (by_name and name != "" and world_name.contains(name)):
				on[label_hash(tag)] = tag
	return on


## A label's number: the game's hash of a table row's name (lower case, h * 33 + c).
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
	for s in d.get("starts", []):
		if String(s.role) == "entrance":
			return s.position
		if any == Vector3.INF:
			any = s.position
	return any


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
## condition.
static func portal_at(portals: Array, p: Vector3, holds: Callable) -> Dictionary:
	for g in portals:
		if (g.position as Vector3).distance_to(p) > float(g.radius):
			continue
		if int(g.condition) > 0 and not bool(holds.call(int(g.condition))):
			continue
		return g
	return {}
