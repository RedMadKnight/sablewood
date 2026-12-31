# The way to a place far off in an open world, over ground that is not read yet. The game's own map tells it: every
# scene has a minimap mask (texture mmap_<scene name>, W6s in docs/09), bright where one walks. The masks of the scenes
# between the hero and the place, and of MARGIN scenes round them, make one coarse grid; the shortest way over it is what
# he follows, and the walk grid of the scenes that stand gives each piece of it exactly (hero.gd _far_place).
# OURS, all of it: the server's hero walks no further than he is shown. Where the masks part two places (a climb, a gate
# drawn shut) the way goes over dark cells all the same, each as dear as CLOSED bright ones. When the walk grid on both sides
# of such a gap stands and shows no way over it (12 m of rock at (-575, -110) of the open world), it is shut from then on and
# the way goes round (shut_gap); a new phase of the quest may have opened it (forget).
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const Pool = preload("res://viewer/pool.gd")
const N := 64                  # cells to a side of a scene: 1.5 m each
const MARGIN := 2              # scenes round those between
# Where the way among those crosses a dark gap it is looked for among more: from the ridge of Kehjistan to the vault in the
# Fractured Peaks (973742) two gaps in the oblong, none over the whole world.
const WIDER := [MARGIN, 6, 1000]
const ENDS := 30.0             # m from either end where dark cells do not count: a doorway, a mask's soft edge
const CLOSED := 40.0
const READ_AT_ONCE := 6        # masks to one job of the worker

static var _ids := {}          # scene's name -> its mask
static var _cells := {}        # scene -> PackedByteArray of N x N, 1 where open; empty: it has no mask (all open)

static var _shut := {}         # scene -> {cell: true}: dark ones nobody gets over

var to := Vector3.INF          # the place
static var _wide := {}         # target -> how far of WIDER its way had to be looked for
var _some := []                # the scenes the way was looked for in
var route := PackedVector2Array()
var ready := false             # `route` is the way to `to` (empty: none)
signal found


# The scenes in the oblong round `a` and `b`: [{scene, rect}].
static func between(chunks: Array, a: Vector2, b: Vector2, margin := MARGIN) -> Array:
	var side := 0.0
	for c in chunks:
		side = maxf(side, (c.rect as Rect2).size.x)
	var box := Rect2(a, Vector2.ZERO).expand(b).grow(side * margin)
	return chunks.filter(func(c): return box.intersects(c.rect))


# On another thread: the masks of these scenes, and `ids` when it is empty and one has to be read from the game's files.
# What was made of a mask is kept on the disk (Game.kept_as, in the folder of the game's version and its mods; another reader
# of ours or another "world.mask_open" makes it again): the 216 of a way over half a world took 7 to 9 s at each start.
static func read(game, storage, scenes: Array, ids: Dictionary) -> Dictionary:
	var cells := {}
	var open: int = Rules.whole("world.mask_open", 77)
	var mark := "%s open %d" % [game.code_mark(["far_way"]), open]
	for scene in scenes:
		var kept: Array = game.kept_as("way_mask_%d" % int(scene), mark, func(): return _made(storage, int(scene), ids, open))
		cells[int(scene)] = kept[0] if not kept.is_empty() else PackedByteArray()
	return cells


# One mask from the game's files: [its cells], [none] of a scene without one, [] when it cannot be read (nothing to keep).
static func _made(storage, scene: int, ids: Dictionary, open: int) -> Array:
	if ids.is_empty():
		for e in storage.toc_entries(44):
			if String(e.name).begins_with("mmap_"):
				ids[String(e.name).trim_prefix("mmap_")] = int(e.id)
	var title := String(storage.sno_info(scene).get("name", ""))
	if title == "" or ids.is_empty():
		return []
	var out := PackedByteArray()
	if not ids.has(title):
		return [out]
	var d: Dictionary = storage.texture_image(int(ids[title]), 0)
	if d.is_empty():
		return []
	var w := int(d.width)
	var h := int(d.height)
	var px: PackedByteArray = d.rgba
	out.resize(N * N)
	# the mask's column runs along +y, its row along +x
	for y in N:
		var col := mini(w - 1, int((y + 0.5) / N * w))
		for x in N:
			out[y * N + x] = 1 if px[(mini(h - 1, int((x + 0.5) / N * h)) * w + col) * 4] >= open else 0
	return [out]


# The masks of `lack` are read, READ_AT_ONCE at a time, while `on` holds; false when it did not. A reader of its own does it
# beside the worker (sw_storage.h beside): at the start some twenty such jobs stood in a crowded queue, and the hero with them.
static func _read_all(game, asker: Node, lack: Array, on: Callable) -> bool:
	var store = game.storage.beside() if game.storage != null and game.storage.has_method("beside") else null
	for i in range(0, lack.size(), READ_AT_ONCE):
		var part := lack.slice(i, i + READ_AT_ONCE)
		var ids := _ids.duplicate()
		var got := [null]
		if store != null:
			var task := Pool.add(func(): got[0] = read(game, store, part, ids), "the map's masks")
			while not Pool.ended(task):
				await Engine.get_main_loop().process_frame
			Pool.take(task)
		else:
			var done := [false]      # (a library without a second reader)
			game.run_soon(asker, func():
				return read(game, game.storage, part, ids), func(r):
				got[0] = r
				done[0] = true)
			while not done[0]:
				await Engine.get_main_loop().process_frame
				if not on.call():
					return false
		if got[0] != null:
			_cells.merge(got[0], true)
			if _ids.is_empty() and not ids.is_empty():
				_ids = ids
		if not on.call():
			return false
	return true


## Looks for the way from `from` to `target` in the world of `chunks` ([{scene, rect}]); `found` when it is there.
func ask(game, asker: Node, chunks: Array, from: Vector3, target: Vector3) -> void:
	to = target
	ready = false
	route = PackedVector2Array()
	var got := PackedVector2Array()
	for turn in range(int(_wide.get(target, 0)), WIDER.size()):
		var some := between(chunks, Vector2(from.x, from.y), Vector2(target.x, target.y), WIDER[turn])
		var known := {}
		var lack := []
		for c in some:
			if not _cells.has(int(c.scene)) and not known.has(int(c.scene)):
				known[int(c.scene)] = true
				lack.append(int(c.scene))
		var t0 := Time.get_ticks_msec()
		if not await _read_all(game, asker, lack, func(): return is_instance_valid(asker) and asker.is_inside_tree() and to == target):
			return
		if not lack.is_empty():
			print("far way: the masks of %d scenes read in %d ms" % [lack.size(), Time.get_ticks_msec() - t0])
		_some = some
		var out := [PackedVector2Array(), 0]
		# (the cells are handed over as they are now: another reading may add to them meanwhile)
		var cells := _cells.duplicate()
		var task := Pool.add(func():
			out[0] = way(some, cells, Vector2(from.x, from.y), Vector2(target.x, target.y))
			out[1] = gaps(some, cells, out[0]))
		while not Pool.ended(task):
			await Engine.get_main_loop().process_frame
		Pool.take(task)
		if to != target or not is_instance_valid(asker):
			return
		got = out[0]
		_wide[target] = turn
		if int(out[1]) == 0 and not got.is_empty() or some.size() == chunks.size():
			break
		print("far way: %d dark cells on the way among %d scenes to %s: looked for among more" % [int(out[1]), some.size(), target.snapped(Vector3.ONE)])
	route = got
	ready = true
	found.emit()


# How many cells of a way are dark, but for those near its ends.
static func gaps(chunks: Array, cells: Dictionary, over: PackedVector2Array) -> int:
	var by := {}      # (the scenes stand in squares of one size)
	if chunks.is_empty() or over.is_empty():
		return 0
	var side: float = (chunks[0].rect as Rect2).size.x
	for c in chunks:
		by[Vector2i(((c.rect as Rect2).position / side).round())] = c
	var n := 0
	for p in over:
		if p.distance_to(over[0]) < ENDS or p.distance_to(over[-1]) < ENDS:
			continue
		var c = by.get(Vector2i((p / side).floor()))
		var m: PackedByteArray = cells.get(int(c.scene), PackedByteArray()) if c != null else PackedByteArray()
		if m.is_empty():
			continue
		var at := Vector2i((p - (c.rect as Rect2).position) / side * N).clampi(0, N - 1)
		n += 1 if m[at.y * N + at.x] == 0 else 0
	return n


## What one can walk to from `from` within `reach` metres by the masks' bright cells, one place of every 4 x 4, the nearest by
## the way there first (not in a straight line: a hill's top lies near, and the road to it goes round). Waited for.
static func round_about(game, asker: Node, chunks: Array, from: Vector3, reach: float) -> PackedVector2Array:
	var a := Vector2(from.x, from.y)
	var box := Rect2(a, Vector2.ZERO).grow(reach)
	var some := chunks.filter(func(c): return box.intersects(c.rect))
	var lack := []
	for c in some:
		if not _cells.has(int(c.scene)) and not (int(c.scene) in lack):
			lack.append(int(c.scene))
	if not await _read_all(game, asker, lack, func(): return is_instance_valid(asker) and asker.is_inside_tree()):
		return PackedVector2Array()
	var out := [PackedVector2Array()]
	var task := Pool.add(func(): out[0] = spread(some, _cells, a, reach))
	while not Pool.ended(task):
		await Engine.get_main_loop().process_frame
	Pool.take(task)
	return out[0]


static func spread(chunks: Array, cells: Dictionary, a: Vector2, reach: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	if chunks.is_empty():
		return out
	var step: float = (chunks[0].rect as Rect2).size.x / N
	var half := int(reach / step)
	var w := half * 2 + 1
	var corner := a - Vector2(half, half) * step
	var open := PackedByteArray()
	open.resize(w * w)
	for c in chunks:
		var r: Rect2 = c.rect
		var m: PackedByteArray = cells.get(int(c.scene), PackedByteArray())
		var x0 := maxi(0, ceili((r.position.x - corner.x) / step))
		var x1 := mini(w, ceili((r.end.x - corner.x) / step))
		for y in range(maxi(0, ceili((r.position.y - corner.y) / step)), mini(w, ceili((r.end.y - corner.y) / step))):
			var row := clampi(int((corner.y + y * step - r.position.y) / step), 0, N - 1) * N
			for x in range(x0, x1):
				if m.is_empty() or m[row + clampi(int((corner.x + x * step - r.position.x) / step), 0, N - 1)] != 0:
					open[y * w + x] = 1
	# (he may stand at a mask's soft edge, or in a doorway the map does not show: from the nearest bright cell)
	var best := -1
	var best_d := INF
	for y in range(-6, 7):
		for x in range(-6, 7):
			var i := (half + y) * w + half + x
			if i >= 0 and i < open.size() and open[i] == 1 and x * x + y * y < best_d:
				best_d = x * x + y * y
				best = i
	if best < 0:
		return out
	var todo := PackedInt32Array([best])
	open[best] = 2
	var k := 0
	while k < todo.size():
		var i := todo[k]
		k += 1
		var x := i % w
		var y := i / w
		if x % 4 == 0 and y % 4 == 0:
			out.append(corner + Vector2(x, y) * step)
		if x > 0 and open[i - 1] == 1:
			open[i - 1] = 2
			todo.append(i - 1)
		if x < w - 1 and open[i + 1] == 1:
			open[i + 1] = 2
			todo.append(i + 1)
		if y > 0 and open[i - w] == 1:
			open[i - w] = 2
			todo.append(i - w)
		if y < w - 1 and open[i + w] == 1:
			open[i + w] = 2
			todo.append(i + w)
	return out


# The way over the masks, a point a cell; empty when no scene holds one of its ends.
static func way(chunks: Array, cells: Dictionary, a: Vector2, b: Vector2) -> PackedVector2Array:
	if chunks.is_empty():
		return PackedVector2Array()
	var all: Rect2 = chunks[0].rect
	for c in chunks:
		all = all.merge(c.rect)
	var step: float = (chunks[0].rect as Rect2).size.x / N
	var g := AStarGrid2D.new()
	g.region = Rect2i(0, 0, int(round(all.size.x / step)), int(round(all.size.y / step)))
	g.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	g.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	g.update()
	g.fill_solid_region(g.region, true)
	for c in chunks:
		var at := Vector2i(((c.rect as Rect2).position - all.position) / step + Vector2(0.5, 0.5))
		g.fill_solid_region(Rect2i(at, Vector2i(N, N)), false)
		var m: PackedByteArray = cells.get(int(c.scene), PackedByteArray())
		if m.is_empty():
			continue
		var closed: Dictionary = _shut.get(int(c.scene), {})
		for i in N * N:
			if m[i] == 0:
				# (what is shut round an end does not shut him in: out of the vault's door he stands in the dark himself)
				var p := all.position + (Vector2(at + Vector2i(i % N, i / N)) + Vector2(0.5, 0.5)) * step
				if closed.has(i) and p.distance_to(a) > ENDS and p.distance_to(b) > ENDS:
					g.set_point_solid(at + Vector2i(i % N, i / N), true)
				else:
					g.set_point_weight_scale(at + Vector2i(i % N, i / N), CLOSED)
	var from := Vector2i((a - all.position) / step)
	var goal := Vector2i((b - all.position) / step)
	if not g.is_in_boundsv(from) or not g.is_in_boundsv(goal) or g.is_point_solid(from) or g.is_point_solid(goal):
		return PackedVector2Array()
	var out := PackedVector2Array()
	for p in g.get_id_path(from, goal):
		out.append(all.position + (Vector2(p) + Vector2(0.5, 0.5)) * step)
	return out


# The dark cell at a place: [scene, cell], [] where it is bright, shut or not on the map.
func _dark(p: Vector2) -> Array:
	for c in _some:
		var r: Rect2 = c.rect
		if r.has_point(p):
			var m: PackedByteArray = _cells.get(int(c.scene), PackedByteArray())
			var at := Vector2i((p - r.position) / r.size.x * N).clampi(0, N - 1)
			var i := at.y * N + at.x
			return [int(c.scene), i] if not m.is_empty() and m[i] == 0 and not _shut.get(int(c.scene), {}).has(i) else []
	return []


## No way leads from `from` to `there`, both on ground that stands: the gap of the way between them (the one nearest to
## `end`, where one gets to) is shut, with the dark cells joined to it for "world.gap_round" metres. Whether there was one.
func shut_gap(from: Vector2, there: Vector2, end: Vector2) -> bool:
	var i := near(from)
	var j := near(there)
	var best := -1
	for k in range(i, j + 1) if i >= 0 else []:
		if not _dark(route[k]).is_empty() and (best < 0 or route[k].distance_squared_to(end) < route[best].distance_squared_to(end)):
			best = k
	if best < 0:
		return false
	var step: float = (_some[0].rect as Rect2).size.x / N
	var reach := Rules.num("world.gap_round", 30.0)
	var todo := [route[best]]
	while not todo.is_empty():
		var p: Vector2 = todo.pop_back()
		var d := _dark(p)
		if d.is_empty() or p.distance_to(route[best]) > reach:
			continue
		(_shut.get_or_add(d[0], {}) as Dictionary)[d[1]] = true
		for o in [Vector2(step, 0), Vector2(-step, 0), Vector2(0, step), Vector2(0, -step)]:
			todo.append(p + o)
	print("far way: no way over the gap at %s: it goes round from now on" % route[best])
	to = Vector3.INF      # asked again
	return true


static func forget() -> void:
	_shut.clear()
	_wide.clear()


## The place on the way nearest to `p`: its number, -1 when it is more than `reach` metres off.
func near(p: Vector2, reach := 40.0) -> int:
	var best := -1
	var best_d := reach * reach
	for i in route.size():
		var d := route[i].distance_squared_to(p)
		if d < best_d:
			best_d = d
			best = i
	return best
