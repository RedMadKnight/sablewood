extends RefCounted
# Ours. Feet on the ground: who walks is moved over the walk grid, whose floors lie every half metre, while the
# ground drawn under him is up to a quarter off them. The grid knows the ground's own height beside its floors
# (storage.nav_ground: terrain, a building's field, a prop's upward face); here the model alone is shifted to it.
# The node, and with it every way, reach and body, stays where the grid has it. Those who never walked stand where
# the game's data puts them and are left alone.

const Rules = preload("res://viewer/rules.gd")
const SETTLE := 14.0     # ours, 1/s: how fast the shift follows
var _of := {}            # the walker's instance id -> {node, child, base, at, want, now}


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
		_of[id] = {"node": node, "entry": entry, "child": child, "base": (child as Node3D).position, "at": Vector3.INF, "want": 0.0, "now": 0.0}


# Every frame. One whom another drives now (a cutscene, a traversal) stands unshifted.
func tick(storage, dt: float) -> void:
	if _of.is_empty():
		return
	var most := Rules.num("play.feet_shift_most", 0.5)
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
		if node.position != e.at:
			e.at = node.position
			var z = storage.nav_ground(node.position + Vector3(0, 0, 0.25)) if most > 0.0 else null
			var d := float(z) - node.position.z if z != null else 0.0
			e.want = d if absf(d) <= most else 0.0
		if e.now == e.want:
			continue
		e.now = lerpf(e.now, e.want, 1.0 - exp(-SETTLE * dt))
		if absf(e.now - e.want) < 0.002:
			e.now = e.want
		(e.child as Node3D).position = e.base + node.basis.inverse() * Vector3(0, 0, e.now)


# For checks: how far his model is shifted now.
func shift_of(node: Node) -> float:
	return _of[node.get_instance_id()].now if _of.has(node.get_instance_id()) else 0.0
