# Things that hang and are never still: lanterns, chimes, signs, chains, ropes, and the cloth of banners (docs/10 "What hangs").
# From the game:
#   ActorDefinition.ptPhysData[0].snoPhysics -> PhysicsDefinition.dwFlags 0x80000: HYPOTHESIS: physics holds it all the time, not
#       only once it breaks (every "..._Ambient" record has it: 302 actors; else sparks and dust). eType 1, living beings, go by their clips.
#   ptPhysData[0].flWindFactor: how much of the wind it takes (0 to 1); flExplosionFactor: of a blast's push (0.3, 1);
#   that PhysicsDefinition: its weight, what it loses of its swing, whether the wind has it at all (ragdoll.gd terms_of).
#   Its bones' solids and joints, as a falling body's (ragdoll.gd read). HYPOTHESIS: a solid whose flDensityFactor is 0 is held
#       fast (the hook; both ends of a rope), and so is one with no joint, or the whole would lie on the ground.
# OURS: each solid is a few points at their distances (its joint, its middle, the joints of what hangs on it), and the points go as
#   those of a cloth do (cloth_modifier.gd and the native module's step). No twist, no striking against others. A joint's
#   cone is asked for one thing alone: what its cones would not let hang down stands out from the one above it as it does at rest.
#   So does what would hang lower than the whole thing is drawn (LIES).
#   The wind's gusts (the weather's wind is even, and would only hold it aslant), its loss of swing (the records' is mostly 0), how near
#   and how many at once: rules world.sway_*.
extends Node

const Rules = preload("res://viewer/rules.gd")
const Ragdoll = preload("res://viewer/ragdoll.gd")
const HeroBody = preload("res://viewer/hero_body.gd")
const Cloth = preload("res://viewer/cloth_modifier.gd")
const Forces = preload("res://viewer/forces.gd")
const ALL_THE_TIME := 0x80000
const LIVING := 1
const WELD := 4                  # ragdoll.gd: a joint that does not turn
const NEAR := 0.005              # m: two points no further apart are one
const LIES := 0.1                # ours, m
const G := 9.81

static var _known := {}          # actor -> read(), of those that hang
static var _lock := Mutex.new()
var _all := []                   # [{node, skel, mods, on, moves}]
var _live := []                  # those of them that move, or are on their way to rest
var _look := 0.0
var middle_of := Callable()      # where the hero is, global; else the camera


## What hangs on an actor's bones: {"appearance", "chain": points_of, "physics", "wind", "blast"}; {} for all others. Reads records: for the worker.
static func read(storage, actor: int) -> Dictionary:
	var a = JSON.parse_string(storage.record_json(actor)) if actor > 0 else null
	if not (a is Dictionary) or int(a.get("eType", LIVING)) == LIVING or not (a.get("ptPhysData") is Array) or (a.ptPhysData as Array).is_empty() or not (a.get("snoAppearance") is Dictionary):
		return {}
	var d: Dictionary = a.ptPhysData[0]
	var link = d.get("snoPhysics")
	var p = JSON.parse_string(storage.record_json(int(link.sno))) if link is Dictionary and int(link.get("sno", -1)) > 0 else null
	if not (p is Dictionary) or int(p.get("dwFlags", 0)) & ALL_THE_TIME == 0:
		return {}
	var app := int(a.snoAppearance.get("sno", -1))
	var solids: Dictionary = Ragdoll.read(storage, app)
	var chain := points_of(solids.get("bones", []))
	return {"appearance": app, "chain": chain, "physics": Ragdoll.terms_of(p), "wind": float(d.get("flWindFactor", 1.0)),
		"blast": float(d.get("flExplosionFactor", 1.0))}


## What the solids are as a cloth's points (cloth_modifier.gd setup): {} when none of them can move. The model's space at rest.
static func points_of(bones: Array) -> Dictionary:
	var by := {}
	for b in bones:
		by[int(b.index)] = b
	var mass := {}
	var mid := {}
	var under := {}      # bone -> those joined to it
	for b in bones:
		var m := 0.0
		var at := Vector3.ZERO
		for s in b.shapes:
			var w := volume(s) * float(s.density)
			m += w
			at += (b.rest as Transform3D) * middle(s) * w
		mass[int(b.index)] = m
		mid[int(b.index)] = at / m if m > 0.0 else (b.rest as Transform3D).origin
		var on := _on(b)
		if by.has(on):
			under.get_or_add(on, []).append(int(b.index))
	# from the held ones on: those that move, each with the way its joints let it turn in all from there
	var ways := {}      # bone -> radians; the held: 0
	var order := []
	for b in bones:
		if mass[int(b.index)] <= 0.0 or not by.has(_on(b)):
			ways[int(b.index)] = 0.0
			order.append(int(b.index))
	var held := ways.duplicate()
	var movers := []
	var ends := 0       # held ones joined to what moves: a rope's other end
	var k := 0
	while k < order.size():
		for n in under.get(order[k], []):
			if not ways.has(n):
				var j: Dictionary = by[n].joint
				ways[n] = ways[order[k]] + (0.0 if int(j.type) == WELD else maxf(float(j.cone), maxf(absf(float(j.low)), absf(float(j.high)))))
				order.append(n)
				movers.append(n)
		k += 1
	for n in movers:
		for h in under.get(n, []):
			ends += int(held.has(h))
	if movers.is_empty():
		return {}
	movers.sort()
	var at := PackedVector3Array()
	var weigh := PackedFloat32Array()      # 0: held
	var body := {}       # bone -> its points
	var origin := {}     # bone -> the point that stands where the bone does
	for n in movers:
		origin[n] = at.size()
		at.append((by[n].rest as Transform3D).origin)
		weigh.append(0.0)
		body[n] = [origin[n]]
	# the held ends of ropes hang on moving bones in the skeleton, and are held where they were: each by two points
	var pins := []
	for n in held:
		if movers.has(_on(by[n])):
			pins.append(n)
	for n in pins:
		origin[n] = at.size()
		at.append((by[n].rest as Transform3D).origin)
		weigh.append(0.0)
	var tangent := PackedInt32Array()
	tangent.resize(at.size())
	tangent.fill(-1)
	var followers := PackedInt32Array(movers + pins)
	var fast := {}       # points that are held
	for n in pins:
		fast[origin[n]] = true
		tangent[origin[n]] = at.size()
		fast[at.size()] = true
		at.append(at[origin[n]] + Vector3(0, 0, -0.1))
		weigh.append(0.0)
	var point := func(p: Vector3, those: Array) -> int:
		for i in those:
			if at[i].distance_to(p) < NEAR:
				return i
		at.append(p)
		weigh.append(0.0)
		return at.size() - 1
	# a joint is a point of both it joins
	for n in movers + pins:
		var on := _on(by[n])
		var p: Vector3 = (by[n].rest as Transform3D) * ((by[n].joint as Dictionary).frame as Transform3D).origin
		var i: int = point.call(p, [origin[n]])
		if body.has(n) and not (body[n] as Array).has(i):
			body[n].append(i)
		if body.has(on):
			body[on].append(i)
		if held.has(n) or not body.has(on):
			fast[i] = true
	for n in movers:
		var i: int = point.call(mid[n], [])      # (its own: the weight's)
		body[n].append(i)
		tangent[origin[n]] = i
		if at[i].distance_to(at[origin[n]]) < NEAR:
			for q in body[n]:
				if at[q].distance_to(at[origin[n]]) >= NEAR:
					tangent[origin[n]] = q
		var share: float = mass[n] * 0.5 / maxi(1, (body[n] as Array).size() - 1)
		for q in body[n]:
			weigh[q] += mass[n] * 0.5 if q == i else share
	# what hangs by one end and cannot turn down, keeps its place beside the one above
	for n in movers:
		var on := _on(by[n])
		var rest: Vector3 = mid[n] - at[origin[n]]
		if body.has(on) and (int(by[n].joint.type) == WELD or (ends == 0 and rest.length() > NEAR and rest.angle_to(Vector3.FORWARD) > ways[n])):
			pass
		elif not body.has(on) and ends == 0 and rest.length() > NEAR and rest.angle_to(Vector3(0, 0, -1)) > ways[n]:
			for q in body[n]:
				fast[q] = true
			continue
		else:
			continue
		for q in body[n]:
			if not (body[on] as Array).has(q):
				body[on].append(q)
	var pairs := PackedInt32Array()
	var lengths := PackedFloat32Array()
	var had := {}
	for n in movers:
		var those: Array = body[n]
		for x in those.size():
			for y in range(x + 1, those.size()):
				var key := Vector2i(mini(those[x], those[y]), maxi(those[x], those[y]))
				if not had.has(key) and key.x != key.y and not (fast.has(key.x) and fast.has(key.y)):
					had[key] = true
					pairs.append_array([key.x, key.y])
					lengths.append(at[key.x].distance_to(at[key.y]))
	var usual := 0.0
	for w in weigh:
		usual = maxf(usual, w)
	var inv := PackedFloat32Array()
	for i in at.size():
		inv.append(0.0 if fast.has(i) else clampf(usual / maxf(weigh[i], 1e-9), 1.0, 20.0))
	# no further from what holds it than the way along the points
	var roots := PackedInt32Array()
	var tether := PackedFloat32Array()
	for i in at.size():
		roots.append(i if fast.has(i) else -1)
		tether.append(0.0 if fast.has(i) else INF)
	for turn in at.size():
		var better := false
		for c in lengths.size():
			for w in [[pairs[c * 2], pairs[c * 2 + 1]], [pairs[c * 2 + 1], pairs[c * 2]]]:
				if tether[w[0]] + lengths[c] < tether[w[1]] - 1e-6:
					tether[w[1]] = tether[w[0]] + lengths[c]
					roots[w[1]] = roots[w[0]]
					better = true
		if not better:
			break
	# what would hang lower than any of it is drawn lies on something, which is not known here: it stays as it is
	var bottom := INF
	for p in at:
		bottom = minf(bottom, p.z)
	for i in at.size():
		if ends == 0 and tether[i] < INF and roots[i] != i and at[roots[i]].z - tether[i] < bottom - LIES:
			inv[i] = 0.0
	for i in at.size():
		if roots[i] == i or tether[i] == INF:
			roots[i] = -1
			tether[i] = 0.0
	var free := 0
	for x in inv:
		free += int(x > 0.0)
	if free == 0 or lengths.is_empty():
		return {}
	var none := PackedInt32Array()
	none.resize(at.size() * 4)
	none.fill(-1)
	var no_weights := PackedFloat32Array()
	no_weights.resize(at.size() * 4)
	return {"name": "hangs", "vertices": at.size(), "bind": at, "inv_mass": inv, "drivers": none, "weights": no_weights, "constraints": pairs, "lengths": lengths,
		"follower": followers, "tangent": tangent.slice(0, followers.size()), "roots": roots, "tether": tether, "capsules": []}


static func _on(b: Dictionary) -> int:
	return int((b.joint as Dictionary).get("other", -1))


static func volume(s: Dictionary) -> float:
	var r := float(s.radius)
	if int(s.type) == 2:
		return float(s.volume)
	return PI * r * r * ((s.a as Vector3).distance_to(s.b) if int(s.type) == 1 else 0.0) + 4.0 / 3.0 * PI * r * r * r


static func middle(s: Dictionary) -> Vector3:
	var pts: PackedVector3Array = s.points
	if int(s.type) != 2 or pts.is_empty():
		return ((s.a as Vector3) + s.b) * 0.5 if int(s.type) == 1 else s.a
	var all := Vector3.ZERO
	for p in pts:
		all += p
	return all / pts.size()


static func know(actor: int, d: Dictionary) -> void:
	if not d.is_empty():
		_lock.lock()
		_known[actor] = d
		_lock.unlock()


static func of(actor: int) -> Dictionary:
	_lock.lock()
	var d: Dictionary = _known.get(actor, {})
	_lock.unlock()
	return d


## A thing put down, if it hangs.
func add(node: Node3D, actor: int, clothed := true) -> bool:
	var d := of(actor)
	if d.is_empty() or node == null:
		return false
	var skel: Skeleton3D = node if node is Skeleton3D else node.find_children("*", "Skeleton3D", true, false).pop_front()
	if skel == null:
		return false
	var mods := []
	if not (d.chain as Dictionary).is_empty():
		var s := Sway.new()
		s.hang(d, skel)
		mods.append(s)
	if clothed:
		for pc in HeroBody.load_cloth(null, [{"appearance": int(d.appearance)}])[0]:      # (the worker has read it: scenes.gd)
			var c := Cloth.new()
			c.setup(pc[0], skel, pc[1])
			mods.append(c)
	for m in mods:
		m.active = false
		skel.add_child(m)
	if not mods.is_empty():
		_all.append({"node": node, "skel": skel, "mods": mods, "on": false, "moves": false,
			"airy": mods.any(func(m): return not (m is Sway)) or (d.physics.blown and float(d.wind) > 0.0)})
	return not mods.is_empty()


func count() -> int:
	return _all.size()


func _process(dt: float) -> void:
	_look -= dt
	if _look <= 0.0:
		_look = 0.5
		_choose()
	var step := dt / maxf(0.01, Rules.num("world.cloth_blend", 0.5))
	for e in _live.duplicate():
		if not is_instance_valid(e.skel):
			_gone(e)
			continue
		var rests := true
		for m in e.mods:
			if is_instance_valid(m):
				m.influence = move_toward(m.influence, 1.0 if e.on else 0.0, step)
				rests = rests and m.influence <= 0.0 and not e.on
		if rests:
			_gone(e)
			for m in e.mods:
				if is_instance_valid(m):
					m.move(false)


func _gone(e: Dictionary) -> void:
	e.moves = false
	_live = _live.filter(func(x): return not is_same(x, e))


# The nearest of those in the picture about the hero.
func _choose() -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	_all = _all.filter(func(e): return is_instance_valid(e.node) and is_instance_valid(e.skel))
	for e in _all:
		e.on = false
	if cam == null or not Rules.flag("world.sway", true):
		return
	var within := Rules.num("world.sway_within", 25.0)
	var close := []
	var from := middle_of.call() as Vector3 if middle_of.is_valid() else cam.global_position
	var blasts: bool = not Forces._living.is_empty()
	for e in _all:
		var far: float = (e.node as Node3D).global_position.distance_to(from)
		# (but for the wind and a blast nothing stirs them)
		if (e.airy and Cloth.blows != Vector3.ZERO or blasts) and far < within and (e.skel as Skeleton3D).is_visible_in_tree() and not _falls(e.skel):
			close.append([far, e])
	close.sort_custom(func(x, y): return x[0] < y[0])
	for c in close.slice(0, maxi(0, Rules.whole("world.sway_most", 8))):
		var e: Dictionary = c[1]
		e.on = true
		if not e.moves:
			e.moves = true
			_live.append(e)
			for m in e.mods:
				m.reset()
				m.influence = 0.0
				m.move(true)

# Broken, its body is physics' own (ragdoll.gd).
static func _falls(skel: Skeleton3D) -> bool:
	return not skel.find_children("*", "PhysicalBone3D", true, false).is_empty()


# The points of a hanging thing: a cloth of the thing's own weight and wind.
class Sway extends "res://viewer/cloth_modifier.gd":
	var _d := {}
	var _t := 0.0

	func hang(d: Dictionary, skel: Skeleton3D) -> void:
		setup(d.chain, skel, {})
		_d = d
		_t = randf() * 100.0
		iterations = Rules.whole("world.sway_turns", 12)
		var p: Dictionary = d.physics
		drag = minf(1.0 - exp(-Rules.num("world.sway_loss", 0.8) - float(p.linear_damp) - float(p.angular_damp) - float(p.drag)), 1.0 - 1e-12)

	# In the skeleton's axes, which may be turned and scaled.
	func pull(skel: Skeleton3D, _moves := Vector3.INF) -> Vector3:
		var p: Dictionary = _d.physics
		var all := Vector3.DOWN * (G * float(p.gravity) - float(p.rise))
		_t += _seconds()
		if p.blown and blows != Vector3.ZERO:
			# a wind that comes and goes, each thing at its own time
			var gust := 1.0 + Rules.num("world.sway_gust", 0.7) * (0.6 * sin(_t * 1.1) + 0.4 * sin(_t * 2.7 + 1.0))
			all += blows * (float(_d.wind) * gust * Rules.num("physics.wind_pull", 0.3))
		if forces.is_valid():
			var given: Vector3 = forces.call(skel.global_transform * (cloth.bind as PackedVector3Array)[cloth.vertices - 1], float(_d.blast))
			all += given / minf(_seconds(), 1.0 / 20.0)
		return skel.global_transform.basis.inverse() * all
