# What a step raises from the ground and leaves on it, by the ground's kind.
#
# From the game's files:
#   SurfaceDefinition (group 43) of the ground under the foot (area_sound.gd surface_at)
#     .snoFootstepEffectLeft / Right           the effect group of a step: dust, splashes, the print
#     .snoResidualFootstepParticleLeft / Right the print a wet ground's dirt leaves for a while on the next one
#     .snoFootstepTrailEffect                  what runs along behind him (water)
#     .snoOverrideWhenWet                      the surface it is in the rain
#   FootstepTableDefinition (group 149) .tPlayerFootsteps / .tMonsterFootsteps: rows by snoSurface, for one with a table of his own
#     (ActorDefinition.ptMonsterData[0].snoFootsteps, a mount's)
#   the clips' TriggerEventFootstep .eFootstepSide (1 left, 2 right: HYPOTHESIS, by the names of the groups they start in)
# OURS: the foot is steps.side_way m beside the body's middle (the event's tHardpointLink is not used), how many steps are
# seen at once (steps.looks_most), how near the hero (steps.looks_near), how long one is kept (steps.looks_seconds: 20 s, as the prints' tSystemDuration in 183572 says) and how
# many steps a residual print follows for (steps.residual).
extends RefCounted

const Rules = preload("res://viewer/rules.gd")

var _surfaces := {}      # surface -> {left, right, rest_left, rest_right, wet}
var _tables := {}        # an actor -> {surface: effect group} of his own table, {} for none
var _steps := []         # [{node, on, left}]
var _dirt := {}          # a body's node id -> [the residual pair, steps left]
var _asked := []
var wet := false         # it rains: the scene says so


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else int(v) if v is float or v is int else -1


static func _rec(st, id: int) -> Dictionary:
	if id <= 0:
		return {}
	var r = JSON.parse_string(st.record_json(id))
	return r if r is Dictionary else {}


static func read_surface(st, id: int) -> Dictionary:
	var r := _rec(st, id)
	if r.is_empty():
		return {"left": -1, "right": -1, "rest_left": -1, "rest_right": -1, "wet": -1}
	return {"left": _sno(r.get("snoFootstepEffectLeft")), "right": _sno(r.get("snoFootstepEffectRight")),
		"rest_left": _sno(r.get("snoResidualFootstepParticleLeft")), "rest_right": _sno(r.get("snoResidualFootstepParticleRight")),
		"wet": _sno(r.get("snoOverrideWhenWet"))}


## An actor's own table of steps: surface -> effect group.
static func read_own(st, actor: int) -> Dictionary:
	var m = _rec(st, actor).get("ptMonsterData")
	if not (m is Array) or (m as Array).is_empty() or not (m[0] is Dictionary):
		return {}
	return read_table(st, _sno(m[0].get("snoFootsteps")))


static func read_table(st, table: int) -> Dictionary:
	var out := {}
	var r := _rec(st, table)
	for k in ["tPlayerFootsteps", "tMonsterFootsteps"]:
		for row in r.get(k, []):
			if row is Dictionary and _sno(row.get("snoSurface")) > 0 and _sno(row.get("snoFootstepEffect")) > 0:
				out[_sno(row.snoSurface)] = _sno(row.snoFootstepEffect)
	return out


# The groups are read by the worker, those asked for at once.
func _ask(game: Node) -> void:
	if _asked.is_empty() or game == null or game.busy:
		return
	var want := _asked
	_asked = []
	var ran: bool = game.run(func():
			var out := []
			for w in want:
				out.append(read_surface(game.storage, w[1]) if w[0] == "surface" else read_own(game.storage, w[1]))
			return out,
		func(r):
			for i in want.size() if r is Array else 0:
				(_surfaces if want[i][0] == "surface" else _tables)[want[i][1]] = r[i])
	if not ran:
		_asked = want


func _known(kept: Dictionary, what: String, id: int):
	if kept.has(id):
		return kept[id]
	if not _asked.any(func(w): return w[0] == what and w[1] == id):
		_asked.append([what, id])
	return null


## The effect group of a step on `surface` by `actor` (-1: the hero), with what a dirty foot leaves; [] when nothing is seen.
func groups_of(node_id: int, actor: int, side: int, surface: int) -> Array:
	if surface <= 0:
		return []
	var s = _known(_surfaces, "surface", surface)
	if s != null and wet and int(s.wet) > 0:
		surface = int(s.wet)
		s = _known(_surfaces, "surface", surface)
	var own = _known(_tables, "actor", actor) if actor > 0 else {}
	if s == null or own == null:
		return []
	var out := []
	var is_left := side != 2
	var g := int(own.get(surface, s.left if is_left else s.right))
	if g > 0:
		out.append(g)
	# (a residual print is a particle by itself, not a group: below 0 here)
	if int(s.rest_left) > 0 or int(s.rest_right) > 0:
		_dirt[node_id] = [[int(s.rest_left), int(s.rest_right)], Rules.whole("steps.residual", 6)]
	elif _dirt.has(node_id):
		var d: Array = _dirt[node_id]
		d[1] -= 1
		out.append(-int(d[0][0 if is_left else 1]))
		if int(d[1]) <= 0:
			_dirt.erase(node_id)
	return out.filter(func(x): return int(x) != 0 and int(x) != 1)


## A foot of `node` (in ambient's frame) comes down on `surface`.
func step(view: Node, ambient: Node, node: Node3D, actor: int, side: int, surface: int, hero_at: Vector3) -> void:
	if not Rules.flag("steps.looks", true) or node.position.distance_to(hero_at) > Rules.num("steps.looks_near", 18.0):
		return
	var all := groups_of(node.get_instance_id(), actor, side, surface)
	if all.is_empty():
		return
	while not _steps.is_empty() and _steps.size() >= maxi(1, Rules.whole("steps.looks_most", 20)):      # the oldest gives way
		var old: Dictionary = _steps.pop_front()
		if is_instance_valid(old.node):
			(old.node as Node).queue_free()
	var to := (node.basis.x * Vector3(1, 1, 0)).normalized()
	var at := node.position + Vector3(-to.y, to.x, 0) * Rules.num("steps.side_way", 0.12) * (1.0 if side != 2 else -1.0)
	var foot := Node3D.new()
	foot.basis = Basis(Vector3(0, 0, 1), atan2(to.y, to.x) - PI / 2.0)      # (the toes are at the top of the prints' pictures)
	foot.set_meta("turns_marks", true)
	foot.position = at
	ambient.add_child(foot)
	var shows := {}
	for g in all:
		if int(g) > 0:
			shows["fx%d" % int(g)] = {"left": INF, "clip": false}
		else:
			shows["fxp%d" % -int(g)] = {"left": INF, "clip": false}
	_steps.append({"node": foot, "on": {"shows": shows}, "left": Rules.num("steps.looks_seconds", 20.0)})


## Those seen now, as state_looks.gd shows them.
func bodies() -> Array:
	return _steps.map(func(s): return [s.on, s.node, -1, false, 0.1])


func tick(game: Node, dt: float) -> void:
	_ask(game)
	for s in _steps:
		s.left -= dt
		if float(s.left) <= 0.0 and is_instance_valid(s.node):
			(s.node as Node).queue_free()
	_steps = _steps.filter(func(s): return float(s.left) > 0.0 and is_instance_valid(s.node))
	if _dirt.size() > 200:
		_dirt.clear()
