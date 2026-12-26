# W6v (docs/09_world.md). The ways crossed by a deed of one's own: a heap to crawl under, a gap to jump, a cliff or a
# ladder to climb, a slope to slide down, a rope to go along by hand. What the scenes' records say of them
# (core scene.h SceneTraversal) comes from the walk grid: sw_storage.cpp nav_links, and nav_search's "crossings".
# One of these goes with ambient.gd, for the hero and for the people who lead him:
#   gizmos()       those in the grid now, as actors of ambient.gd's kind that one can use (a click, the pad)
#   ahead(...)     the crossing a walker's next step is
#   begin(...)     {} or a crossing under way, for step()
#   step(...)      moves the walker along it; true when it is over
# The records give: the kind, the places on the way, how near one uses it (flOperationRadius), and in the walker's
# anim sets a clip for the kind's power with one permutation for each stretch between two places of the way: the
# beginning, the middle gone over and over (loop), the end.
# HYPOTHESIS: which power goes with which eTraversalType (POWERS): no record joins the two; the powers are taken by
# their names. OURS: straight on from place to place, a stretch without a loop in its clip's own time, one with a loop,
# or with no clip at all, by its speed.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const ClipAnim = preload("res://viewer/clip_anim.gd")
# by eTraversalType: 0 jump, 1 duck under, 2 climb up, 3 climb down, 4 hand over hand, 5 slide, 6 rungs up, 7 rungs down
const POWERS := ["Player_Traversal_Jump", "Player_Traversal_Crawl", "Player_Traversal_ClimbUp", "Player_Traversal_ClimbDown",
	"Player_Traversal_Zipline", "Player_Traversal_Slide", "Player_Traversal_LadderUp", "Player_Traversal_LadderDown"]

var storage
var hero_actor := -1     # his clips are read for every kind there is about him
var _gizmos := []
var _version := -1
var _clips := {}         # "actor:kind" -> [{name, clip, seconds, speed}] of its stretches; [] while it is read, and when there is none
var _wanted := []        # [actor, kind] to read
var _told_free := false
# {fight: combat.gd, for the anim sets it has read}, the worker's. Let go when nothing is left to read, by putting another
# in its place: at a job's end the next one begins before the last one's result is taken, and it goes on with its own.
var _kept := {}


func _init(p_storage) -> void:
	storage = p_storage


## Whether traversals are ways at all: the rule, and a library that knows them.
static func on(p_storage) -> bool:
	return p_storage != null and p_storage.has_method("nav_links") and Rules.flag("play.traversals", true)


## The traversals of the grid in use, each {node (at the place one begins from), radius, actor, traversal (nav_links')}.
func gizmos(holder: Node) -> Array:
	if not on(storage):
		_let_go()
		return _gizmos
	var v: int = storage.nav_version()
	if v == _version:
		return _gizmos
	_let_go()
	_version = v
	var links: Array = storage.nav_links()
	want(hero_actor, links)
	for l: Dictionary in links:
		var n := Node3D.new()
		n.name = "Traversal"
		holder.add_child(n)
		n.position = l.from
		_gizmos.append({"node": n, "player": null, "radius": 0.0, "actor": int(l.actor), "traversal": l, "walk": false, "held": false})
	return _gizmos


func _let_go() -> void:
	for g in _gizmos:
		if is_instance_valid(g.node):
			(g.node as Node).queue_free()
	_gizmos = []
	_version = -1


## The crossing that the step to path[i] is, {} when it is a step of walking.
static func ahead(crossings: Array, path: PackedVector3Array, i: int) -> Dictionary:
	if i > 0 and i < path.size():
		for c: Dictionary in crossings:
			if path[i].is_equal_approx(c.to):
				return c
	return {}


## Whether `b` leads back where `a` came from: a way there and back is two of them. The ends of the two lie by one another,
## as far off as the grid lets an end lie from its place (pathfind.h LINK_REACH).
static func back(a: Dictionary, b: Dictionary) -> bool:
	return (a.to as Vector3).distance_to(b.from) <= 2.0 and (a.from as Vector3).distance_to(b.to) <= 2.0


## The clips a walker needs for the crossings of the way he took are read beside the play.
func want(actor: int, crossings: Array) -> void:
	for c: Dictionary in crossings:
		var key := "%d:%d" % [actor, int(c.kind)]
		if actor > 0 and not _clips.has(key):
			_clips[key] = []
			_wanted.append([actor, int(c.kind)])


## Every frame: the next clip asked for is read when the worker is free (`game`: game.gd). Asked at the frames alone,
## the ground took the worker back each time a job of it ended, and the clips came after 50 s: so at a job's end too.
## No job is cut short for them (worker_free asks for no turn).
func tick(game) -> void:
	if _wanted.is_empty() or game == null:
		return
	if not _told_free:
		_told_free = true
		game.busy_changed.connect(_worker_turn.bind(game))
	if not game.worker_free():
		return
	var w: Array = _wanted[0]
	var st = storage
	var kept := _kept
	if game.run(func(): return _read(st, w[0], w[1], kept), func(r):
			_clips["%d:%d" % [w[0], w[1]]] = r if r is Array else []
			if _wanted.is_empty():
				_kept = {}
			print("traversal: %d clips of actor %d for kind %d" % [(r as Array).size() if r is Array else 0, w[0], w[1]])):
		_wanted.remove_at(0)


func _worker_turn(is_busy: bool, game) -> void:
	if not is_busy:
		tick(game)


# On the worker.
static func _read(st, actor: int, kind: int, kept: Dictionary) -> Array:
	var out := []
	if kind < 0 or kind >= POWERS.size():
		return out
	if not kept.has("fight"):
		kept["fight"] = load("res://viewer/combat.gd").new(st)
	var fight = kept.fight
	var power: int = fight.stats.power_named(POWERS[kind])
	if power <= 0:
		return out
	var female := bool(fight.stats.power_use(actor, power).get("female", false))
	var anim := int(fight.power_clip(actor, power, [], female).get("anim", -1))
	if anim <= 0:
		return out
	var appearance := int((st.actor_animations(actor) as Dictionary).get("appearance", -1))
	var rec = JSON.parse_string(st.record_json(anim))
	var perms: Array = rec.get("ptPermutations", []) if rec is Dictionary else []
	for p in perms.size():
		var clip: Dictionary = st.animation_clip(anim, appearance, p)
		if clip.is_empty():
			return []
		out.append({"name": "traversal%d_%d" % [kind, p], "clip": clip, "loop": bool(clip.get("loop", false)),
			"seconds": float(clip.get("length", 0.0)), "speed": (clip.get("velocity", Vector3.ZERO) as Vector3).length()})
	return out


## The walker (`node`, his `player` and the model it stands in) begins: what step() goes on with.
func begin(c: Dictionary, node: Node3D, player: AnimationPlayer, model: Node, actor: int) -> Dictionary:
	var way: PackedVector3Array = (c.way as PackedVector3Array).duplicate()
	way[0] = node.position   # he stands by the gizmo, not in it
	var clips: Array = _clips.get("%d:%d" % [actor, int(c.kind)], [])
	_give(clips, player, model)
	print("traversal: kind %d from %s to %s, %d stretches, %d clips" % [int(c.kind), node.position.snapped(Vector3.ONE * 0.1),
		(c.to as Vector3).snapped(Vector3.ONE * 0.1), way.size() - 1, clips.size()])
	return {"of": c, "way": way, "clips": clips, "player": player, "i": 0, "t": 0.0, "last": node.position}


static func _give(clips: Array, player: AnimationPlayer, model: Node) -> void:
	if player == null or model == null or clips.is_empty() or not player.has_animation_library(""):
		return
	var lib := player.get_animation_library("")
	var skel: Skeleton3D = null
	for k in clips:
		if lib.has_animation(k.name):
			continue
		if skel == null:
			var found := model.find_children("*", "Skeleton3D", true, false)
			if found.is_empty():
				return
			skel = found[0]
		var anim: Animation = ClipAnim.build(k.clip, model, skel)[0]
		anim.loop_mode = Animation.LOOP_LINEAR if k.loop else Animation.LOOP_NONE
		lib.add_animation(k.name, anim)


## One frame of it. `face`: called with the way he looks. True when he has come through, or was put elsewhere.
func step(s: Dictionary, node: Node3D, dt: float, face: Callable) -> bool:
	if node.position.distance_to(s.last) > 0.01:
		return true
	var way: PackedVector3Array = s.way
	var clips: Array = s.clips
	while s.i < way.size() - 1:
		var a := way[s.i]
		var b := way[s.i + 1]
		var clip: Dictionary = clips[mini(s.i, clips.size() - 1)] if not clips.is_empty() else {}
		var takes := _seconds(a.distance_to(b), clip)
		if s.t == 0.0:
			_play(s.player, clip)
			var all := way[way.size() - 1] - way[0]
			if Vector2(all.x, all.y).length() > 0.1:
				face.call(Vector3(all.x, all.y, 0))
		s.t += dt
		if s.t < takes:
			node.position = a.lerp(b, s.t / takes)
			s.last = node.position
			return false
		dt = maxf(s.t - takes, 1e-6)
		s.i += 1
		s.t = 0.0
		node.position = b
		s.last = b
	return true


static func _seconds(metres: float, clip: Dictionary) -> float:
	if not clip.is_empty() and not clip.loop and clip.seconds > 0.0:
		return clip.seconds
	var speed := float(clip.get("speed", 0.0))
	return metres / (speed if speed > 0.1 else maxf(0.1, Rules.num("play.traversal_speed", 3.0)))


static func _play(player: AnimationPlayer, clip: Dictionary) -> void:
	if player != null and not clip.is_empty() and player.has_animation(clip.name):
		player.play(clip.name, 0.1)
