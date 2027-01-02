# The monsters of the open world and of the dungeons' tiles.
#
# Where they stand is in the game's files: marker sets "<subzone> (Population...)" (world places) and "<scene>
# (Population...)" (a tile's own places) hold markers MarkerSpawnLocData, one a monster, of a kind named in the balance
# record SpawnLocTypes. Places of one kind a few metres apart are one group: in 14 subzones 1138 groups of 1149 are of one
# kind alone, 1 to 6 places each (median 3), 19 m from the next. What a kind is made of is in no record (the game's
# server knows it): population.json, OURS. So are the numbers in rules "population.*".
#
# A group comes to life when the hero is near enough and leaves with him; those he killed stay dead for a while, also when
# he leaves the world and comes back, or goes on with a save (OURS, population.back_after: from the group's last death).
extends Node

signal zone_entered(name: String)     # the hero came into a subzone not met before in this world

const Rules = preload("res://viewer/rules.gd")
const Pool = preload("res://viewer/pool.gd")
const Felled = preload("res://viewer/felled.gd")
const TABLE := "res://viewer/population.json"
const SUBZONES := 80
const SCENES := 33
const MARKER_SETS := 24
const ACTORS := 1
const PACK := "World_Monster_Composition_"
const WILD := "World_Wildlife_Composition_"
const TILE := "Dungeon_Monster"
const HELL := "UberSubzone_Additional_Monsters"      # the Helltide's foes (world_events.gd)
const HELL_KIN := ["demon", "fallen", "cultist"]      # the families its own quest counts (1056337: 205810, 171764, 197215), by this table's names
const GRAVEYARD := 233126    # the actor of the markers where a fallen hero rises, in sets "<subzone> (...Graveyards)"

var view = null              # scenes.gd
var world_id := 0            # the world node the groups stand in (another one: all is read anew)
var areas := Callable()      # -> the level areas the hero stands in
var tiles := Callable()      # -> the tiles of a world of tiles, {scene, position, rotation}
var quiet := Callable()      # -> true while none are to come (a film, a talk)

var beside := Callable()     # -> further places for a while, [[key, marker sets], ...] (world_events.gd: the Helltide the hero is in)

var _table := {}
var _ids := {}               # actor name -> SNO
var _by_area := {}           # level area -> [subzone name, ...]
var _sets := {}              # subzone or scene name -> its population sets
var _scenes := {}            # scene SNO -> its name, of those that have sets
var _kinds := {}             # hash -> [what: "pack", "wild", "tile", number]
var _ready_for := false      # the four above are read
var _reading := false
var _zones_met := {}         # subzones the hero has been in, of this world
var _zones_of := {}          # level area -> [subzone name, ...], those without places for monsters too
var _known := {}             # the sources read: subzone name, or "chunk <index>"
var packs := []              # {kind, number, zone, places: [Vector3], turns, at, dead: [bool], holder, entries, until}
var _grave_sets := {}        # subzone name -> its sets of graveyards
var graves := []             # their places, of the subzones read
var _in := 0.0
var _gone := {}              # world -> {group (_key): [when it is whole again (felled.gd's clock), [its dead places]]}


static func _hash(text: String) -> int:
	var h := 0
	for c in text.to_lower().to_utf8_buffer():
		h = (h * 33 + c) & 0xFFFFFFFF
	return h


func begin(p_view, p_areas: Callable, p_quiet: Callable) -> void:
	view = p_view
	areas = p_areas
	quiet = p_quiet


# Worker: the names once a run: which sets there are, which subzone an area belongs to, the actors' numbers.
func _names(st) -> Dictionary:
	var out := {"table": {}, "ids": {}, "by_area": {}, "sets": {}, "kinds": {}, "scenes": {}, "graves": {}, "zones_of": {}}
	var t = JSON.parse_string(FileAccess.get_file_as_string(TABLE))
	out.table = t if t is Dictionary else {"families": {}, "zones": {}}
	var wanted := {}
	for f in out.table.families.values():
		for a in f:
			wanted[String(a)] = true
	for e in st.toc_entries(ACTORS):
		if wanted.has(String(e.name)):
			out.ids[String(e.name)] = int(e.id)
	for e in st.toc_entries(MARKER_SETS):
		var n := String(e.name)
		var i := n.find(" (Population")
		if i > 0:
			var whose := n.substr(0, i)
			if not out.sets.has(whose):
				out.sets[whose] = []
			(out.sets[whose] as Array).append(int(e.id))
		elif n.contains("Graveyards)"):
			var whose := n.substr(0, n.find(" ("))
			if not out.graves.has(whose):
				out.graves[whose] = []
			(out.graves[whose] as Array).append(int(e.id))
	for e in st.toc_entries(SCENES):
		if out.sets.has(String(e.name)):
			out.scenes[int(e.id)] = String(e.name)
	for e in st.toc_entries(SUBZONES):
		var z = JSON.parse_string(st.record_json(int(e.id)))
		for a in (z.get("arLevelAreas", []) if z is Dictionary else []):
			if a is Dictionary and int(a.get("sno", -1)) > 0:
				var k := int(a.sno)
				if not out.zones_of.has(k):
					out.zones_of[k] = []
				(out.zones_of[k] as Array).append(String(e.name))
				if not out.sets.has(String(e.name)):
					continue
				if not out.by_area.has(k):
					out.by_area[k] = []
				(out.by_area[k] as Array).append(String(e.name))
	for i in range(1, 21):
		out.kinds[_hash("%s%02d" % [PACK, i])] = ["pack", i]
		out.kinds[_hash("%s%02d" % [WILD, i])] = ["wild", i]
	out.kinds[_hash(TILE)] = ["tile", 0]
	out.kinds[_hash(HELL)] = ["hell", 0]
	return out


# Worker: the groups of the sets `ids`, whose places are in the frame `at`.
func _read(st, ids: Array, at: Transform3D, zone: String) -> Array:
	var hold: Array = ids.filter(func(ms):
		var c := -1
		var r = JSON.parse_string(st.record_json(ms)) if ids.size() > 1 else null
		if r is Dictionary and r.get("snoCampaignEnableCondition") is Dictionary:
			c = int(r.snoCampaignEnableCondition.get("sno", -1))
		return c <= 0 or st.condition_holds(c))
	var d: Dictionary = st.marker_sets_layout(PackedInt32Array(hold)) if not hold.is_empty() else {}
	var kinds: PackedInt64Array = d.get("spawn_kinds", PackedInt64Array())
	var xy: PackedFloat32Array = d.get("spawn_at", PackedFloat32Array())
	var by := {}    # kind -> [[place, turn]]
	var turn := at.basis.get_euler().z
	for i in kinds.size():
		if not _kinds.has(kinds[i]):
			continue
		if not by.has(kinds[i]):
			by[kinds[i]] = []
		(by[kinds[i]] as Array).append([at * Vector3(xy[i * 4], xy[i * 4 + 1], xy[i * 4 + 2]), xy[i * 4 + 3] + turn])
	var apart := Rules.num("population.apart", 4.0)
	var most := Rules.whole("population.most_in_pack", 7)
	var out := []
	for k in by:
		var left: Array = by[k]
		# a tile's places lie 3 m apart over its whole floor: where some may stand, not how many. OURS: small groups, far apart
		var in_tile: bool = _kinds[k][0] == "tile"
		if in_tile:
			most = Rules.whole("population.most_in_tile_pack", 3)
		var kept := []
		while not left.is_empty():
			var group := [left.pop_back()]
			var i := 0
			while i < group.size() and group.size() < most:
				var rest := []
				for p in left:
					if group.size() < most and (p[0] as Vector3).distance_to(group[i][0]) < apart:
						group.append(p)
					else:
						rest.append(p)
				left = rest
				i += 1
			var mid := Vector3.ZERO
			for p in group:
				mid += p[0]
			mid /= group.size()
			if in_tile:
				if kept.any(func(m): return (m as Vector3).distance_to(mid) < Rules.num("population.tile_packs_apart", 30.0)):
					continue
				kept.append(mid)
			# OURS: a part of the groups is there, the same ones each time
			elif float(absi(hash([k, mid.snapped(Vector3.ONE)])) % 1000) >= Rules.num("population.share", 0.6) * 1000.0:
				continue
			out.append({"kind": _kinds[k][0], "number": _kinds[k][1], "zone": zone, "at": mid, "holder": null, "entries": [], "until": 0.0, "tries": 0,
				"places": group.map(func(p): return p[0]), "turns": group.map(func(p): return p[1]), "dead": group.map(func(_p): return false)})
	return out


# Worker: the graveyards in these sets.
func _graves(st, ids: Array) -> Array:
	var d: Dictionary = st.marker_sets_layout(PackedInt32Array(ids)) if not ids.is_empty() else {}
	return (d.get("markers", []) as Array).filter(func(m): return int(m.sno) == GRAVEYARD).map(func(m): return m.position)


## The families of a zone, a subzone's or a tile's name: by the longest beginning the table has.
func _zone(name: String) -> Dictionary:
	var best := ""
	for k in _table.zones:
		if String(k).length() > best.length() and name.begins_with(k):
			best = k
	return _table.zones.get(best, {"packs": [], "wild": []})


# The actors of a group's living places, by its zone's families.
func _made_of(p: Dictionary) -> Array:
	var z := _zone(p.zone)
	var list: Array = z.wild if p.kind == "wild" else HELL_KIN if p.kind == "hell" else z.packs
	if list.is_empty():
		return []
	var no := int(p.number) - 1 if p.kind == "pack" else absi(hash([p.zone, (p.at as Vector3).snapped(Vector3.ONE)]))
	if p.kind == "tile":     # OURS: a dungeon keeps to two families
		var first: Array = tiles.call() if tiles.is_valid() else []
		no = absi(hash(int(first[0].scene) if not first.is_empty() else 0)) + no % 2
	var family: Dictionary = _table.families.get(list[posmod(no, list.size())], {})
	var bag := []
	for a in family:
		for i in int(family[a]):
			bag.append(int(_ids.get(a, -1)))
	var out := []
	for i in (p.places as Array).size():
		var a := int(bag[absi(hash([(p.at as Vector3).snapped(Vector3.ONE), i])) % bag.size()]) if not bag.is_empty() else -1
		if a in out and bag.count(a) == 1:     # OURS: the rarest (a brute, a shaman) but once in a group
			a = int(bag[0])
		out.append(a)
	return out


func _process(dt: float) -> void:
	_in -= dt
	if _in > 0.0 or view == null or not is_instance_valid(view) or view.world == null or not Rules.flag("population.on", true):
		return
	_in = Rules.num("population.every", 0.5)
	var hero = view.hero
	if hero == null or not is_instance_valid(hero) or view.ambient == null or not is_instance_valid(view.ambient):
		return
	if not _ready_for:
		if not _reading:
			_reading = true
			Game.run_soon(self, func(): return _names(Game.storage), func(r):
				_table = r.table
				_ids = r.ids
				_by_area = r.by_area
				_sets = r.sets
				_kinds = r.kinds
				_scenes = r.scenes
				_grave_sets = r.graves
				_zones_of = r.zones_of
				_ready_for = true
				_reading = false
				print("population: %d subzones and tiles have places for monsters" % _sets.size()))
		return
	if view.world.get_instance_id() != world_id:
		world_id = view.world.get_instance_id()
		_known.clear()
		packs.clear()    # (their nodes went with the world)
		graves.clear()
		_zones_met.clear()
	var at: Vector3 = hero.position
	_leave(at)
	# a hero who falls in the open world rises at the nearest graveyard. OURS: which one (the server's to say)
	if not graves.is_empty() and view.combat != null and view.combat._hero_down < 0.0 and Rules.flag("population.graveyards", true):
		var best: Vector3 = graves[0]
		for g in graves:
			if at.distance_squared_to(g) < at.distance_squared_to(best):
				best = g
		view.combat._revive_at = best
	if _reading or (quiet.is_valid() and quiet.call()):
		return
	for a in (areas.call() if areas.is_valid() else []):
		for z in _zones_of.get(int(a), []):
			if not _zones_met.has(z):
				_zones_met[z] = true
				zone_entered.emit(z)
	if not _source(at):
		_come(at)


# ---- the killed, kept by world ----

static func _key(p: Dictionary) -> String:
	var at := (p.at as Vector3).snapped(Vector3.ONE * 0.1)
	return "%s|%s|%d|%.1f|%.1f|%.1f" % [p.zone, p.kind, int(p.number), at.x, at.y, at.z]


func _of_world() -> Dictionary:
	var w := int(view.ambient.save_world) if view != null and is_instance_valid(view) and view.ambient != null and is_instance_valid(view.ambient) else -1
	return _gone.get_or_add(str(w), {})


# A group just read: those of it that were killed before.
func _recall(p: Dictionary) -> void:
	var had = _of_world().get(_key(p))
	if had == null:
		return
	if Felled.now() >= float(had[0]):
		_of_world().erase(_key(p))
		return
	p.until = float(had[0])
	for i in had[1]:
		if int(i) < (p.dead as Array).size():
			p.dead[int(i)] = true


# The dead of a group that stands are noted.
func _note(p: Dictionary) -> void:
	var fresh := false
	for e in p.entries:
		if e[1].get("dead", false) and not p.dead[e[0]]:
			p.dead[e[0]] = true
			fresh = true
	if fresh:
		p.until = Felled.now() + Rules.num("population.back_after", 600.0)
		_of_world()[_key(p)] = [p.until, range((p.dead as Array).size()).filter(func(i): return p.dead[i])]


# Whether a group that is away may come now; once its time is over it is whole again.
func _whole_again(p: Dictionary) -> bool:
	if not (p.dead as Array).has(true):
		return true
	if Felled.now() < float(p.until):
		return (p.dead as Array).has(false)
	(p.dead as Array).fill(false)
	p.until = 0.0
	_of_world().erase(_key(p))
	return true


func to_save() -> Dictionary:
	if view != null and is_instance_valid(view) and view.world != null and view.world.get_instance_id() == world_id:
		for p in packs:
			if p.holder != null:
				_note(p)
	var out := {}
	for w in _gone:
		for k in _gone[w]:
			if float(_gone[w][k][0]) > Felled.now():
				(out.get_or_add(w, {}) as Dictionary)[k] = _gone[w][k]
	return {"worlds": out}


func from_save(d: Dictionary) -> void:
	_gone = {}
	var worlds = d.get("worlds")
	for w in (worlds if worlds is Dictionary else {}):
		for k in (worlds[w] if worlds[w] is Dictionary else {}):
			var e = worlds[w][k]
			if e is Array and e.size() == 2 and e[1] is Array:
				(_gone.get_or_add(w, {}) as Dictionary)[k] = [minf(float(e[0]), Felled.now() + Rules.num("population.back_after", 600.0)), e[1]]


# One source near the hero that is not read yet: true when it is being read.
func _source(at: Vector3) -> bool:
	var next := []
	var more: Array = beside.call() if beside.is_valid() else []
	for p in packs.filter(func(x): return x.kind == "hell" and not more.any(func(m): return m[0] == x.zone)):      # (it is over)
		_go(p)
		packs.erase(p)
		_known.erase(p.zone)
	for m in more:
		if not _known.has(m[0]):
			next = [m[0], m[1], Transform3D.IDENTITY, m[0]]
	for a in (areas.call() if areas.is_valid() and next.is_empty() else []):
		for z in _by_area.get(int(a), []):
			if not _known.has(z):
				next = [z, _sets[z], Transform3D.IDENTITY, z]
	if next.is_empty():
		var of_tiles: Array = tiles.call() if tiles.is_valid() else []
		for i in view.world_chunks.size() + of_tiles.size():
			var c: Dictionary = view.world_chunks[i] if i < view.world_chunks.size() else of_tiles[i - view.world_chunks.size()]
			var key := "chunk %d" % i
			if _known.has(key) or c.has("rect") and view._chunk_dist(c, Vector2(at.x, at.y)) > Rules.num("population.near", 45.0):
				continue
			var n := String(_scenes.get(int(c.scene) & 0xFFFFFF, ""))     # (a tile's scene has its room's label above)
			if n == "":
				_known[key] = true
				continue
			next = [key, _sets[n], Transform3D(Basis(c.rotation as Quaternion), c.position as Vector3), n]
			break
	if next.is_empty():
		return false
	var of := world_id
	_reading = true
	var graves_of: Array = _grave_sets.get(next[0], [])
	Game.run_soon(self, func(): return [_read(Game.storage, next[1], next[2], next[3]), _graves(Game.storage, graves_of)], func(both):
		var r: Array = both[0]
		_reading = false
		if of != world_id:
			return
		_known[next[0]] = true
		r.map(_recall)
		packs.append_array(r)
		graves.append_array(both[1])
		print("population: %s: %d groups" % [next[3], (r as Array).size()]))
	return true


# The groups left behind go, and the dead are noted.
func _leave(at: Vector3) -> void:
	for p in packs:
		if p.holder == null:
			continue
		_note(p)
		if (p.at as Vector3).distance_to(at) > Rules.num("population.far", 75.0):
			_go(p)


func _go(p: Dictionary) -> void:
	if p.holder == null:
		return
	if is_instance_valid(p.holder):
		view.ambient.drop_holder(p.holder)
		if view.bodies != null and is_instance_valid(view.bodies):
			view.bodies.drop_holder(p.holder)
		(p.holder as Node).queue_free()
	p.holder = null
	p.entries = []


# The nearest group in reach comes, one at a time.
func _come(at: Vector3) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var near := Rules.num("population.near", 45.0)
	var least := Rules.num("population.least", 14.0)
	if _walk != null:
		if not Pool.ended(_walk.task):
			return
		Pool.take(_walk.task)
		var w: Dictionary = _walk
		_walk = null
		if w.of == world_id and w.pack.holder == null:
			_stand(w.pack, w.out, (w.pack.at as Vector3).distance_to(at))
		return
	var alive := 0
	var best = null
	var best_d := near
	for p in packs:
		if p.holder != null:
			alive += (p.dead as Array).count(false)
			continue
		var d := (p.at as Vector3).distance_to(at)
		if d < least or d >= best_d or now < float(p.get("wait", 0.0)) and int(p.get("grid", -1)) == _grid_no():
			continue
		# OURS: none by a graveyard, where the fallen hero rises
		if graves.any(func(g): return (g as Vector3).distance_to(p.at) < Rules.num("population.clear_of_graves", 30.0)):
			continue
		if not _whole_again(p):
			continue
		best = p
		best_d = d
	if best == null or alive >= Rules.whole("population.most", 40):
		return
	var spots := []
	var actors := _made_of(best)
	for i in actors.size():
		if best.dead[i] or int(actors[i]) <= 0:
			continue
		var f = Game.storage.nav_floor(best.places[i], 2)
		if f != null:
			spots.append({"actor": actors[i], "position": f, "rotation": Quaternion(Vector3(0, 0, 1), float(best.turns[i])), "groups": [], "spawner": 0, "place": i})
	# whether one can walk from there to the hero, the next ones to the first: looked for beside the play. Where no way leads
	# a search goes over all the ground there is (up to a second for a group between walls)
	var out := []
	var grid = Game.storage
	var ways = view.get_script()
	_walk = {"pack": best, "of": world_id, "out": out, "task": Pool.add(func():
		var to := at
		var tried := 0
		for it in spots:
			var f = ways.in_walk_of(to, it.position, grid) if tried < 2 else null
			tried += int(f == null)
			if f != null:
				to = f
				it.position = f
				out.append(it), "a group's way to the hero")}


# The version of the walk grid: a group nobody could walk to is asked about again when another one stands.
func _grid_no() -> int:
	return int(Game.storage.nav_version()) if Game.storage.has_method("nav_version") else 0


var _walk = null        # {pack, of (world), out, task}: the group whose ways are looked for

func _exit_tree() -> void:
	if _walk != null:
		Pool.take(_walk.task)
		_walk = null


# The group `best` stands up at `items`, its places that can be walked to.
func _stand(best: Dictionary, items: Array, best_d: float) -> void:
	if items.is_empty():
		# nobody can stand there, or the hero stands shut in himself
		best["wait"] = Time.get_ticks_msec() / 1000.0 + Rules.num("population.ask_again", 60.0)
		best["grid"] = _grid_no()
		return
	var holder := Node3D.new()
	holder.name = "Population"
	for it in items:
		it["under"] = holder
	var p: Dictionary = best
	var id := holder.get_instance_id()
	if not view.place_actors(items, func(_out):
			for a in view.ambient.actors:
				if int(a.get("holder", 0)) == id:
					(p.entries as Array).append([int(a.place), a])):
		holder.free()
		_in = 0.0        # the worker is taken: asked again the next frame
		return
	view.world.add_child(holder)
	p.holder = holder
	print("population: %s %s %02d: %d of actors %s at %s, %.0f m from the hero" % [p.zone, p.kind, int(p.number), items.size(),
		str(items.map(func(e): return e.actor)), str((p.at as Vector3).snapped(Vector3.ONE)), best_d])
