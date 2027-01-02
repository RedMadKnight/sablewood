# What the affixes of a dungeon put into it: shrines, chests of one kind of goods, an experience well, treasure goblins, an echo of a lord, a
# trader, lost artifacts. docs/11_dungeons.md "Dungeon affixes". Owned by dungeon_keys.gd.
#
# From the records:
#   base/DependencyTable.dat: affix -> its spawning pool (group 84, a record the client does not hold) -> actors and spawners; which of them the
#       affix means, its own description says (dungeon_affixes.gd of_pool);
#   the marker sets "<tile> (Game)": markers of spawn type "Dungeon_Affix_Single" (a name of SpawnLocTypes 145011, which every such affix depends
#       on), one in most tiles: the places;
#   what a shrine, a well or a chest is and does when used: devices.gd; who is a foe: his actor, by the fight itself.
# HYPOTHESIS: those places are of these things (the type's name; the pools' rows are the server's).
# OURS (rules "dungeons.things*"): on how many of the places they stand, and that a word in the plural means many, else one alone; what a chest holds
#   beside a chest's own: what caches.gd gives for the same words; an artifact found gives a worn thing, each one better than the last.
# Part of the save, by dungeon_keys.gd: what was slain and found in the dungeon the last key opened (chests and shrines used: devices.gd).
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const Affixes = preload("res://viewer/dungeon_affixes.gd")
const Caches = preload("res://viewer/caches.gd")
const Gems = preload("res://viewer/gems.gd")
const PLACE := "Dungeon_Affix_Single"
const SET := " (Game)"
const MARKER_SETS := 24

static var _sets := {}             # a tile's name -> its set; read once
static var _lock := Mutex.new()

var list := []                     # {at, turn, actor, sort, affix, holds, gone, here}
var found := 0                     # artifacts of this dungeon
var _words := {}                   # caches.gd words(), when a chest asks for them
var _laying := false
var _used_by = null                # the devices listened to
var _no := 0                       # the dungeon asked for, to know an answer that comes late


# ---- where and what (the worker) ------------------------------------------------------------------

## The places of the affixes' things in these tiles or chunks: [[position, turn], ...].
static func places(st, chunks: Array) -> Array:
	_lock.lock()
	if _sets.is_empty():
		for e in st.toc_entries(MARKER_SETS):
			if String(e.name).ends_with(SET):
				_sets[String(e.name).trim_suffix(SET)] = int(e.id)
	_lock.unlock()
	var kind := Affixes._hash(PLACE)
	var out := []
	for c in chunks:
		var id := int(_sets.get(String(st.sno_info(int(c.scene) & 0xFFFFFF).get("name", "")), -1))     # (a tile's scene has its room's label above)
		if id <= 0:
			continue
		var d: Dictionary = st.marker_sets_layout(PackedInt32Array([id]))
		var kinds: PackedInt64Array = d.get("spawn_kinds", PackedInt64Array())
		var xy: PackedFloat32Array = d.get("spawn_at", PackedFloat32Array())
		var at := Transform3D(Basis(c.rotation as Quaternion), c.position as Vector3)
		for i in kinds.size():
			if kinds[i] == kind:
				out.append([at * Vector3(xy[i * 4], xy[i * 4 + 1], xy[i * 4 + 2]), xy[i * 4 + 3] + at.basis.get_euler().z])
	return out


## Who stands where: the affixes take the places in turns, the same ones for the same `seed`.
static func laid(d: Dictionary, ids: Array, spots: Array, seed: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var free := spots.duplicate()
	for i in range(free.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = free[i]
		free[i] = free[j]
		free[j] = t
	var wants := []                  # [affix, how many are still to come]
	for id in ids:
		var a: Dictionary = (d.affixes as Dictionary).get(str(int(id)), {})
		if (a.get("things", []) as Array).is_empty() or float(a.chance) < 1.0 and rng.randf() >= float(a.chance):
			continue
		wants.append([int(id), a, clampi(roundi(spots.size() * Rules.num("dungeons.things_share", 0.5)), 1, Rules.whole("dungeons.things_most", 8)) if a.many else 1])
	var out := []
	while not free.is_empty() and not wants.is_empty():
		for w in wants.duplicate():
			if free.is_empty():
				break
			var p: Array = free.pop_back()
			var of: Array = w[1].things
			out.append({"at": p[0], "turn": float(p[1]), "actor": int(of[rng.randi_range(0, of.size() - 1)]), "sort": String(w[1].sort), "affix": w[0],
				"holds": String(w[1].get("holds", "")), "gone": false, "here": null})
			w[2] -= 1
			if w[2] <= 0:
				wants.erase(w)
	return out


## What is in a chest of an affix's: {things, money} by the word of its description ("Gem Fragment", "Obols", "Topaz").
static func goods(items, words: Dictionary, holds: String, level: int, class_sno: int, rng: RandomNumberGenerator) -> Dictionary:
	items.index_step(-1)
	for stone in Gems.kinds(items):      # ("Ruby chests": gems of this stone, the best step for his level)
		if String(stone).to_lower() == holds.to_lower():
			var steps: Dictionary = Gems.kinds(items)[stone]
			var fit := steps.keys().filter(func(s): return int(steps[s][1]) <= level)
			var one: Dictionary = items.roll(int(steps[fit.max() if not fit.is_empty() else steps.keys().min()][0]), level, 0)
			one["count"] = Rules.whole("caches.many", 3)
			return {"things": [one], "money": {}}
	var meant := _meant(words, holds)
	var named: Array = (words.get("names", {}) as Dictionary).get(meant, [])
	return Caches.fill(items, words, [{"what": "item", "item": int(named[1]), "count": 0, "chance": 1.0}] if not named.is_empty() and meant != "gold" and not meant in Caches.WORN \
		else Caches._parts(words, "Contains %s." % meant), level, class_sno, rng)


# The words as caches.gd knows them: a kind it reads, else the thing of that name or whose name has it ("Obols": Murmuring Obol); "Materials" the
# crafting materials. Names of a season's things (caches.gd sets them last) only when no other has it.
static func _meant(words: Dictionary, holds: String) -> String:
	var one := Caches._single(holds.to_lower())
	if one == "material":
		return "crafting materials"
	if one == "gold":
		return one
	if Caches.WORN.has(one) or one == "rune" or Caches.KINDS.any(func(k): return k[0] == one):
		return "%ss" % one
	var names: Dictionary = words.get("names", {})
	if names.has(one):
		return one
	var best := ""
	for n in names:
		if (" %s " % n).contains(" %s " % one) and (best == "" or [int(names[n][0]), n.length(), n] < [int(names[best][0]), best.length(), best]):
			best = n
	return best if best != "" else holds


# ---- in the dungeon ------------------------------------------------------------------------------

## The hero is in another world, or other affixes hold: `chunks` are its tiles. `had`: to_save() of an earlier visit.
func put(asker: Node, st, d: Dictionary, ids: Array, chunks: Array, seed: int, had := {}) -> void:
	_no += 1
	list = []
	_laying = false
	found = int(had.get("found", 0))
	if ids.is_empty() or chunks.is_empty() or not Rules.flag("dungeons.things", true) \
			or not ids.any(func(i): return not ((d.affixes as Dictionary).get(str(int(i)), {}).get("things", []) as Array).is_empty()):
		return
	var no := _no
	var needs_words: bool = _words.is_empty() and ids.any(func(i): return (d.affixes as Dictionary).get(str(int(i)), {}).has("holds"))
	var plain := chunks.map(func(c): return {"scene": c.scene, "position": c.position, "rotation": c.rotation})
	Game.run_soon(asker, func(): return [places(st, plain), Caches.words(st) if needs_words else {}], func(got):
		if no != _no or not (got is Array):
			return
		if needs_words:
			_words = got[1]
		list = laid(d, ids, got[0], seed)
		for i in had.get("gone", []):
			if int(i) < list.size():
				list[int(i)].gone = true
		print("dungeon things: %d places, %d taken: %s" % [(got[0] as Array).size(), list.size(), str(list.map(func(t): return t.actor))]))


## Each frame.
func tick(play) -> void:
	if list.is_empty() or play == null or not is_instance_valid(play.view) or play.view.hero == null or not is_instance_valid(play.view.hero):
		return
	var view = play.view
	var devices = view.get("devices")
	if devices != null and devices != _used_by:
		_used_by = devices
		devices.used.connect(_used.bind(play))
	var at: Vector3 = view.hero.position
	for t in list:
		if t.gone:
			continue
		var a = t.here
		if a == null:
			if not _laying and (t.at as Vector3).distance_to(at) < Rules.num("dungeons.things_near", 60.0):
				_stand(view, t)
		elif a.get("dead", false):
			t.gone = true
		elif not is_instance_valid(a.get("node")):      # (its world was made anew)
			t.here = null
		elif t.sort == "found" and (a.node as Node3D).position.distance_to(at) < Rules.num("dungeons.things_found", 2.0):
			_take(play, t)


func _stand(view, t: Dictionary) -> void:
	if Game.storage == null or Game.busy or not view.has_method("place_actors"):
		return
	var f = Game.storage.nav_floor(t.at, 2)
	var no := _no
	_laying = true
	var asked: bool = view.place_actors([{"actor": t.actor, "position": f if f != null else t.at, "rotation": Quaternion(Vector3(0, 0, 1), t.turn), "groups": [], "spawner": 0}], func(out):
		_laying = false
		if no == _no:
			t.here = out[0] if not out.is_empty() else null
			t.gone = out.is_empty()      # (no model: nothing to stand there)
			if not out.is_empty() and is_instance_valid(view) and is_instance_valid(view.ambient):
				for a in view.ambient.actors:
					if is_same(a.get("node"), out[0].node):
						t.here = a)
	if not asked:
		_laying = false


# A chest of an affix's was opened: what its name promises comes beside what a chest gives.
func _used(a: Dictionary, what: Dictionary, play) -> void:
	for t in list:
		if t.holds != "" and t.here is Dictionary and not t.gone and is_same(t.here.get("node"), a.get("node")):
			t.gone = true
			var holds: String = t.holds
			_give(play, func(items, level, class_sno, rng): return goods(items, _words, holds, level, class_sno, rng), "a chest of %s (%s)" % [holds, String(what.get("kind", ""))])
			return


func _take(play, t: Dictionary) -> void:
	t.gone = true
	if is_instance_valid(t.here.node):
		(t.here.node as Node3D).visible = false
	found += 1
	var quality := clampi(found, 1, Rules.whole("dungeons.things_best", 3))
	_give(play, func(items, level, class_sno, rng):
		items.index_step(-1)
		var one: Dictionary = Caches.gear(items, {"kind": "", "slots": [], "quality": quality, "category": -1}, level, class_sno, rng)
		return {"things": [one] if not one.is_empty() else [], "money": {}}, "artifact %d" % found)


func _give(play, make: Callable, why: String) -> void:
	var inv = play.get("inventory")
	if inv == null or inv.items == null:
		return
	var level: int = maxi(1, int(inv.level))
	var class_sno: int = int(inv.class_sno)
	Game.run_soon(play, func():
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		return make.call(inv.items, level, class_sno, rng), func(got):
			if not (got is Dictionary):
				return
			var lost := 0
			for x in got.things:
				lost += int(int(inv.add(x, maxi(1, int(x.get("count", 1))))) != 0)
			for m in got.money:
				inv.add_currency(int(m), int(got.money[m]))
			print("dungeon things: %s: %s, money %s%s" % [why, str((got.things as Array).map(func(x): return String(x.get("name", "?")))), str(got.money), ", no room for %d" % lost if lost > 0 else ""]))


func clear() -> void:
	_no += 1
	list = []
	_laying = false


func to_save() -> Dictionary:
	return {"found": found, "gone": range(list.size()).filter(func(i): return list[i].gone)}
