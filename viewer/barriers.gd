# The barrier across the doorway of a boss's hall while he fights (docs/10_actors.md "Barriers of a fight").
# From the game: a marker (MarkerActorData) that carries an actor group (ptServerData[0].arActorGroups) and whose actor is a
#   server prop (ActorDefinition.eType 4) with a box that shuts the way (ptCollData[0].eCollisionShape 2, eNavBehavior 1,
#   aabbCollision) and effects put on it as it is made (ptMsgTriggeredEvents of message 1000): DRLGKit_fxKit_harmless_barrierWall_*.
#   Its appearance is an empty mark: the effects are all there is to see.
#   Or a door (eType 2, DoorGizmoData) of the same make that the player cannot operate (fGizmoPlayerOperable 0): the wall of
#   fog in Elias's crypts (1009019, marker 674294:108). It is no door to stop at, so the one put down there is put away.
# HYPOTHESIS: the server's script of the fight raises those of a group; no file says when.
# OURS: it stands while a boss (ptMonsterData[0].eOverriddenMonsterRarity 4 or more) within fight.barrier_reach m of it fights,
#   from when the hero is on the boss's side of it and clear of the doorway, until none does (he fell, the hero fell or got away).
#   It stops the hero alone; the walk grid does not know of it.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const ActorSize = preload("res://viewer/actor_size.gd")
const SERVER_PROP := 4
const GIZMO := 2
const SHAPE_BOX := 2
const SHUTS := 1
const MSG_MADE := 1000
const RANK_BOSS := 4
const EVERY := 0.25
const SAME_PLACE := 0.5     # m: a layer read twice puts it down once

var walls := []             # [{actor, position, rotation, scale, shown_if, mid, half, shows, up: {} or {node, body, on}}]
var _wait := 0.0


# ---- reading (the worker) ----

## What an actor's record makes of it: {mid, half (Vector3), shows: [names for state_looks.gd]}; {} for any other actor.
static func read_actor(st, actor: int) -> Dictionary:
	var rec = JSON.parse_string(st.record_json(actor)) if actor > 0 else null
	if not (rec is Dictionary) or not (int(rec.get("eType", -1)) in [SERVER_PROP, GIZMO]):
		return {}
	var door := int(rec.eType) == GIZMO
	if door:
		var gizmo = rec.get("ptGizmoData")
		if not (gizmo is Array) or (gizmo as Array).is_empty() or not (gizmo[0] is Dictionary) or String(gizmo[0].get("__type", "")) != "DoorGizmoData" \
				or int(gizmo[0].get("fGizmoPlayerOperable", 0)) != 0:
			return {}
	var coll = rec.get("ptCollData")
	if not (coll is Array) or (coll as Array).is_empty() or int(coll[0].get("eCollisionShape", 0)) != SHAPE_BOX or int(coll[0].get("eNavBehavior", 0)) != SHUTS:
		return {}
	var mid: Array = coll[0].aabbCollision.wp
	var half: Array = coll[0].aabbCollision.wvExt
	var shows := []
	for m in rec.get("ptMsgTriggeredEvents", []):
		for ev in (m.get("ptTriggerEvent", []) if m is Dictionary and int(m.get("dwMsgKey", -1)) == MSG_MADE else []):
			var group = ev.get("snoEffectGroup") if ev is Dictionary and String(ev.get("__type", "")) == "TriggerEventAddEffectGroup" else null
			if group is Dictionary and int(group.get("sno", -1)) > 0:
				shows.append("fx%d@0" % int(group.sno))
	if shows.is_empty() or float(half[0]) <= 0.0 or float(half[1]) <= 0.0:
		return {}      # (an unseen wall is no barrier anyone could know of)
	return {"mid": Vector3(mid[0], mid[1], mid[2]), "half": Vector3(half[0], half[1], half[2]), "shows": shows, "door": door, "size": ActorSize.of(rec).x}


# ---- in play ----

func add(list: Array) -> void:
	for w in list:
		if not walls.any(func(o): return o.actor == w.actor and (o.position as Vector3).distance_to(w.position) <= SAME_PLACE):
			walls.append((w as Dictionary).merged({"up": {}}))


## Every frame. `view`: scenes.gd (its ambient, bodies, hero, combat, world). `holds`: whether a condition holds.
func tick(view, dt: float, holds: Callable) -> void:
	_wait -= dt
	if _wait > 0.0 or walls.is_empty():
		return
	_wait = EVERY
	var bosses := []
	if Rules.flag("fight.barriers", true):
		for a in view.ambient.actors:
			if a.has("fight") and String(a.fight.state) in ["chase", "swing", "hit"] and not a.get("dead", false) and is_instance_valid(a.get("node")) \
					and int(view.combat.monster(int(a.get("actor", -1))).get("rarity", 0)) == RANK_BOSS:
				bosses.append((a.node as Node3D).position)
	var most := Rules.num("fight.barrier_reach", 45.0)
	for w in walls:
		if w.get("door", false):
			_put_away(view, w)
		var by: Array = bosses.filter(func(p): return (p as Vector3).distance_to(w.position) <= most)
		if not (w.up as Dictionary).is_empty():
			if by.is_empty() or not is_instance_valid(w.up.node):
				_lower(view, w)
		elif by.any(func(p): return _behind(w, p, view.hero)) and (w.shown_if as Array).all(func(c): return holds.call(int(c))):
			_raise(view, w)


## For state_looks.gd tick(): those that stand, as bodies.
func bodies() -> Array:
	return walls.filter(func(w): return not (w.up as Dictionary).is_empty() and is_instance_valid(w.up.node)).map(func(w): return [w.up.on, w.up.node, int(w.actor), false, 0.5])


# The box as it stands, seen from above (hero.gd _edge_of_box).
static func box_of(w: Dictionary) -> Dictionary:
	var xf := Transform3D(Basis(w.rotation as Quaternion) * Basis.from_scale(w.scale as Vector3), w.position)
	var mid: Vector3 = xf * Vector3(w.mid.x, w.mid.y, 0.0)
	var x := Vector2(xf.basis.x.x, xf.basis.x.y)
	var y := Vector2(xf.basis.y.x, xf.basis.y.y)
	return {"at": Vector2(mid.x, mid.y), "x": x.normalized(), "y": y.normalized(), "half": Vector2(float(w.half.x) * x.length(), float(w.half.y) * y.length())}


# Whether the hero is on the boss's side of the wall (across its thin side), and clear of it.
static func _behind(w: Dictionary, boss: Vector3, hero) -> bool:
	var box := box_of(w)
	var thin: bool = box.half.x <= box.half.y
	var across: Vector2 = box.x if thin else box.y
	var his: float = (Vector2(hero.position.x, hero.position.y) - box.at).dot(across)
	var theirs: float = (Vector2(boss.x, boss.y) - box.at).dot(across)
	var radius: float = float(hero.radius) if "radius" in hero else 0.45
	return his * theirs > 0.0 and absf(his) > (box.half.x if thin else box.half.y) + radius + Rules.num("fight.barrier_clear", 1.0)


# The door put down for it: open for good and out of sight, with the effects it wears (state_looks.gd).
static func _put_away(view, w: Dictionary) -> void:
	for a in view.ambient.actors:
		if int(a.get("actor", -1)) == int(w.actor) and a.get("door", false) and not a.get("stands_open", false) and is_instance_valid(a.get("node")) \
				and (a.node as Node3D).position.distance_to(w.position) <= SAME_PLACE:
			a.merge({"opened": true, "stands_open": true, "radius": 0.0}, true)
			(a.node as Node3D).visible = false
			print("barriers: the door %d at %s is a wall of the boss's fight: down till he fights" % [int(w.actor), (w.position as Vector3).snapped(Vector3.ONE * 0.1)])


func _raise(view, w: Dictionary) -> void:
	var node := Node3D.new()
	view.world.add_child(node)
	node.transform = Transform3D(Basis(w.rotation as Quaternion) * Basis.from_scale(w.scale as Vector3), w.position)
	var box := box_of(w)
	var on := {}
	for s in w.shows:
		on[s] = true
	var body := {"node": node, "player": null, "at": Vector3(box.at.x, box.at.y, w.position.z), "radius": (box.half as Vector2).length(), "actor": int(w.actor),
		"holder": node.get_instance_id(), "destroyable": false, "tall": float(w.half.z) * 2.0 * float(w.scale.z), "box": box, "barrier": true}
	view.bodies_here().put(body)
	w.up = {"node": node, "body": body, "on": {"shows": on}}
	print("barriers: %d is raised at %s: a boss fights" % [int(w.actor), (w.position as Vector3).snapped(Vector3.ONE * 0.1)])


func _lower(view, w: Dictionary) -> void:
	view.bodies_here().drop(w.up.body)
	if is_instance_valid(w.up.node):
		(w.up.node as Node).queue_free()
	w.up = {}
	print("barriers: %d is let down at %s" % [int(w.actor), (w.position as Vector3).snapped(Vector3.ONE * 0.1)])
