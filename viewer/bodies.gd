# The bodies of the scene's things that stand in the way by their record and have no clip read
# (scenes.gd _body_alone: barricades, crates, carts). There are thousands: they are kept apart from
# ambient.gd's actors, which many look through whole each frame, in cells seen from above, and only
# the hero looks through them, those of the cell he is in (hero.gd _out_of_bodies, _body_at).
# A thing that a blow destroys is handed to ambient.gd as an actor (wake) once it is clicked, he is
# stopped by it or strikes beside it: from there on it is clicked, struck, broken and saved as any other.
# One that falls apart or flies off as somebody comes near ("near", m: actor_fields.gd) is handed over and broken then: looked for
# ten times a second. HYPOTHESIS: the metres are from its middle to his edge.
# Ours: the cells, the margin, the adding a little each frame, the handing over.
extends Node

const Rules = preload("res://viewer/rules.gd")
const BodyShape = preload("res://viewer/body_shape.gd")
const CELL := 4.0     # m
const MARGIN := 1.0   # m: a body is listed in every cell this near to it, so one cell answers for a point (the hero's radius and gap are less)

var ambient = null
var spent := 0        # microseconds spent looking through them since the last frame (hero.gd adds)
var _cells := {}      # Vector2i -> [body]
var _queue := []
var _count := 0
var _add_us := 0
var _add_frames := 0
var _frames := 0
var _sum := 0
var _worst := 0
var _said_at := 0.0
var _time := 0.0


# `items`: {node, holder, actor, body: scenes.gd _body_alone's}. They are listed over the next frames.
func add(items: Array) -> void:
	_queue.append_array(items)


func _process(dt: float) -> void:
	_frames += 1
	_sum += spent
	_worst = maxi(_worst, spent)
	spent = 0
	if not _queue.is_empty():
		_list(int(Rules.num("play.bodies_add_ms", 1.0) * 1000.0))
	_near_in -= dt
	if _near_in <= 0.0:
		_near_in = 0.1
		_come_near()
	_time += dt
	var every := Rules.num("play.bodies_log_every", 30.0)
	if every > 0.0 and _time - _said_at >= every:
		_said_at = _time
		print("bodies: %d in %d cells, %d wait; the hero's look through them %.3f ms a frame, at most %.3f ms, over %d frames; listed in %.1f ms over %d frames" % [
			_count, _cells.size(), _queue.size(), _sum / 1000.0 / _frames, _worst / 1000.0, _frames, _add_us / 1000.0, _add_frames])
		_frames = 0
		_sum = 0
		_worst = 0


# What the hero has come near enough to falls apart.
var _near_in := 0.0
func _come_near() -> void:
	var hero = ambient.get("hero") if ambient != null and is_instance_valid(ambient) else null
	if not (hero is Node3D):
		return
	var at: Vector3 = (hero as Node3D).position
	for b in (_cells.get(Vector2i(floori(at.x / CELL), floori(at.y / CELL)), []) as Array).filter(func(x): return x.has("near")):
		if b.destroyable and is_instance_valid(b.node) and (b.node as Node3D).visible and absf(at.z - b.at.z) <= 2.0 and Vector2(b.at.x - hero.position.x, b.at.y - hero.position.y).length() <= float(b.near) + (float(hero.radius) if "radius" in hero else 0.0):
			var a := wake(b)
			if not a.get("dead", false):
				ambient.hurt(a, 1.0, 0, (hero as Node3D).position)


# Lists what waits, for `most` microseconds (below 0: all of it).
func _list(most: int) -> void:
	var t := Time.get_ticks_usec()
	while not _queue.is_empty() and (most < 0 or Time.get_ticks_usec() - t < most):
		var it: Dictionary = _queue.pop_back()
		if not is_instance_valid(it.node) or not is_instance_valid(it.holder):
			continue
		var xf: Transform3D = (it.holder as Node3D).transform * (it.node as Node3D).transform
		var s := xf.basis.get_scale()
		var b := {"node": it.node, "player": null, "at": xf.origin, "radius": float(it.body.body) * maxf(s.x, s.y),
			"actor": int(it.actor), "holder": (it.holder as Node3D).get_instance_id(), "destroyable": bool(it.body.destroyable),
			"tall": float(it.body.get("tall", 1.5)) * s.z}   # (ours: 1.5 m for a cylinder)
		if it.body.has("near"):
			b["near"] = float(it.body.near)
		var aside: Vector2 = it.body.get("at", Vector2.ZERO)
		if aside != Vector2.ZERO:      # a cylinder beside its marker ("stood": where the marker is)
			b["stood"] = xf.origin
			var middle: Vector3 = xf * Vector3(aside.x, aside.y, 0)
			b.at = Vector3(middle.x, middle.y, xf.origin.z)
			b["square"] = [aside, Vector2.ONE * float(it.body.body) * BodyShape.SQUARE]
		if it.body.has("box"):
			# its box as it stands, seen from above (hero.gd _edge): the middle, the sides' ways, half their lengths
			var mid: Vector3 = xf * Vector3(it.body.box[0].x, it.body.box[0].y, 0)
			var bx := Vector2(xf.basis.x.x, xf.basis.x.y)
			var by := Vector2(xf.basis.y.x, xf.basis.y.y)
			b["box"] = {"at": Vector2(mid.x, mid.y), "x": bx.normalized(), "y": by.normalized(),
				"half": Vector2(it.body.box[1].x * bx.length(), it.body.box[1].y * by.length())}
		for c in _cells_of(b):
			if not _cells.has(c):
				_cells[c] = []
			_cells[c].append(b)
		_count += 1
	_add_us += Time.get_ticks_usec() - t
	_add_frames += 1


func _cells_of(b: Dictionary) -> Array:
	var out := []
	var r: float = maxf(float(b.radius), float(b.get("near", 0.0))) + MARGIN
	for x in range(floori((b.at.x - r) / CELL), floori((b.at.x + r) / CELL) + 1):
		for y in range(floori((b.at.y - r) / CELL), floori((b.at.y + r) / CELL) + 1):
			out.append(Vector2i(x, y))
	if b.has("stood"):
		var own := Vector2i(floori(b.stood.x / CELL), floori(b.stood.y / CELL))
		if not out.has(own):
			out.append(own)
	return out


# The bodies that may hold the point `p`: to be measured (hero.gd _edge).
func near(p: Vector3) -> Array:
	var all: Array = _cells.get(Vector2i(floori(p.x / CELL), floori(p.y / CELL)), [])
	if all.is_empty():
		return all
	return all.filter(func(b): return _holds(b) and is_instance_valid(b.node) and (b.node as Node3D).visible and absf(p.z - b.at.z) <= 2.0)


# One that only waits for somebody to come near holds nobody.
static func _holds(b: Dictionary) -> bool:
	return float(b.radius) > 0.0 or not b.has("near")


## Those that show and may reach within `r` m of `p`, seen from above, each once.
func within(p: Vector3, r: float) -> Array:
	var out := {}
	for x in range(floori((p.x - r) / CELL), floori((p.x + r) / CELL) + 1):
		for y in range(floori((p.y - r) / CELL), floori((p.y + r) / CELL) + 1):
			for b in _cells.get(Vector2i(x, y), []):
				if _holds(b) and is_instance_valid(b.node) and not out.has(b.node) and (b.node as Node3D).visible:
					out[b.node] = b
	return out.values()


## One listed at once, and let go of again (barriers.gd).
func put(b: Dictionary) -> void:
	for c in _cells_of(b):
		(_cells.get_or_add(c, []) as Array).append(b)
	_count += 1


func drop(b: Dictionary) -> void:
	_drop(b)


## The body of `node`, which stands at `at`, goes (scenes.gd _layer_tick); one not listed yet is not listed then.
func drop_node(node: Node, at: Vector2) -> void:
	for b in _cells.get(Vector2i(floori(at.x / CELL), floori(at.y / CELL)), []):
		if is_same(b.node, node):
			_drop(b)
			return


func _drop(b: Dictionary) -> void:
	for c in _cells_of(b):
		if _cells.has(c):
			_cells[c] = (_cells[c] as Array).filter(func(x): return not is_same(x, b))
			if (_cells[c] as Array).is_empty():
				_cells.erase(c)
	_count -= 1


# The thing a blow destroys under a ray (the cursor's), the first one it meets; {} when none. As
# ambient.gd pick_foe, but by the thing's own outline and height.
func under(o: Vector3, d: Vector3) -> Dictionary:
	for i in 1200:
		var p := o + d * (0.25 * i)
		for b in _cells.get(Vector2i(floori(p.x / CELL), floori(p.y / CELL)), []):
			if not b.destroyable or not is_instance_valid(b.node) or not (b.node as Node3D).is_visible_in_tree():
				continue
			if p.z < b.at.z - 0.2 or p.z > b.at.z + b.tall:
				continue
			var q := Vector2(p.x - b.at.x, p.y - b.at.y)
			if b.has("box"):
				q = Vector2(p.x, p.y) - b.box.at
				if absf(q.dot(b.box.x)) <= b.box.half.x and absf(q.dot(b.box.y)) <= b.box.half.y:
					return b
			elif q.length() <= b.radius:
				return b
	return {}


# A body that a blow destroys becomes one of ambient.gd's actors; returns that actor. Any other: itself.
func wake(b: Dictionary, breaks := true) -> Dictionary:
	if not b.has("at") or not b.destroyable or ambient == null:
		return b
	_drop(b)
	ambient.add([{"node": b.node, "holder": (b.node as Node).get_parent(), "clips": {}, "actor": b.actor}])
	var a: Dictionary = ambient.actors[-1]
	a["destroyable"] = true
	a["holder"] = b.holder
	a["radius"] = 0.0 if a.get("dead", false) else b.radius      # (felled before: ambient.gd _stays_felled)
	if b.has("box") and not a.get("dead", false):
		a["box"] = b.box
	elif b.has("square") and not a.get("dead", false):
		ambient._box_on(a, (a.node as Node3D).transform, b.square)
	if breaks:
		ambient.breaking(a)   # its pieces, sound and particles are read from now on
	return a


# Those of a save's felled things that are bodies here are handed over, for ambient.gd to fell them.
func wake_saved(dead) -> void:
	if not (dead is Array) or (dead as Array).is_empty():
		return
	_list(-1)
	for e in dead:
		if not (e is Array) or e.size() < 4:
			continue
		var p := Vector3(e[1], e[2], e[3])
		for b in _cells.get(Vector2i(floori(p.x / CELL), floori(p.y / CELL)), []):
			if int(b.actor) == int(e[0]) and (b.get("stood", b.at) as Vector3).distance_to(p) <= 0.5 and is_instance_valid(b.node):
				wake(b, false)   # it is felled already
				break


# A chunk left behind (scenes.gd _chunk_free): its bodies go with it.
func drop_holder(holder: Node3D) -> void:
	var id := holder.get_instance_id()
	_queue = _queue.filter(func(it): return is_instance_valid(it.holder) and it.holder != holder)
	var gone := {}
	for c in _cells.keys():
		var keep := []
		for b in _cells[c]:
			if int(b.holder) == id:
				gone[(b.at as Vector3)] = true
			else:
				keep.append(b)
		if keep.is_empty():
			_cells.erase(c)
		else:
			_cells[c] = keep
	_count -= gone.size()
