extends Node
# Ours. Feet on the ground: who walks is moved over the walk grid, whose floors lie every half metre, while the
# ground drawn under him is up to a quarter off them. The grid knows the ground's own height beside its floors
# (storage.nav_ground: terrain, a building's field, a prop's upward face); here the model alone is shifted to it.
# The node, and with it every way, reach and body, stays where the grid has it. Those who never walked stand where
# the game's data puts them and are left alone.

const Steps = preload("res://viewer/frame_steps.gd")
const Rules = preload("res://viewer/rules.gd")
const SETTLE := 14.0     # ours, 1/s: how fast he takes a height that is not come by walking (a step, a board's edge)
const STEEP := 2.0       # ours: metres up or down a metre walked that he follows at once
const LAST := 900         # ours: after the hero, the people and the fight have moved in this frame
var storage = null       # ambient.gd sets it
var _of := {}            # the walker's instance id -> {node, child, base, at, want, now}


func _init() -> void:
	process_priority = LAST


# He was moved over the grid. `entry`: ambient.gd's own of him ("held", "crossing"), none for the hero.
func walked(node: Node3D, entry := {}) -> void:
	var id := node.get_instance_id()
	if _of.has(id):
		_of[id].entry = entry
		return
	var found := node.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		return
	var child: Node = found[0]
	while child != null and child.get_parent() != node:
		child = child.get_parent()
	if child is Node3D:
		_of[id] = {"node": node, "entry": entry, "child": child, "base": (child as Node3D).position, "at": Vector3.INF, "want": 0.0, "now": 0.0, "z": 0.0}


# Every frame. One whom another drives now (a cutscene, a traversal) stands unshifted.
func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_work(dt)
	Steps.part("the feet on the ground", t0)


func _work(dt: float) -> void:
	if _of.is_empty() or storage == null or not storage.has_method("nav_ground"):
		return
	var most := Rules.num("play.feet_shift_most", 0.75)
	for id in _of.keys():
		var e: Dictionary = _of[id]
		if not is_instance_valid(e.node) or not is_instance_valid(e.child):
			_of.erase(id)
			continue
		var node: Node3D = e.node
		if bool(e.entry.get("held", false)) or e.entry.has("crossing") or ("_crossing" in node and not (node.get("_crossing") as Dictionary).is_empty()):
			e.at = Vector3.INF
			if e.now != 0.0:
				e.now = 0.0
				(e.child as Node3D).position = e.base
			continue
		if not node.visible:
			continue
		var walked_now := 0.0
		if node.position != e.at:
			# the grid's height goes up by half metres while the ground does not: what follows is the height he is
			# seen at, not the shift
			walked_now = Vector2(node.position.x, node.position.y).distance_to(Vector2(e.at.x, e.at.y)) if e.at != Vector3.INF else INF
			e.at = node.position
			var z = storage.nav_ground(node.position + Vector3(0, 0, 0.25)) if most > 0.0 else null
			var d := float(z) - node.position.z if z != null else 0.0
			e.want = clampf(d, -most, most)
		elif e.now == e.want and e.get("aloft", 0.0) == 0.0 and not ("aloft" in node and node.aloft != 0.0):
			continue
		var to: float = node.position.z + e.want
		if walked_now > 1.0:      # put there
			e.z = to
		else:
			e.z = move_toward(e.z, to, STEEP * walked_now)
			e.z = lerpf(e.z, to, 1.0 - exp(-SETTLE * dt))
			if absf(e.z - to) < 0.002:
				e.z = to
		e.now = e.z - node.position.z
		e["aloft"] = float(node.aloft) if "aloft" in node else 0.0      # (hero.gd: how high a leap has him)
		(e.child as Node3D).position = e.base + node.basis.inverse() * Vector3(0, 0, e.now + e.aloft)
	for e in _of.values():   # the hero's camera goes after the height he is seen at (hero.gd)
		if (e.node as Node3D).has_method("seen_at"):
			e.node.call("seen_at", e.now, dt)


# For checks: how far his model is shifted now.
func shift_of(node: Node) -> float:
	return _of[node.get_instance_id()].now if _of.has(node.get_instance_id()) else 0.0
