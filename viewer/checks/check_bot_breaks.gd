# The bot and a thing that breaks in a passage no wider than its body (the roots a quest's barrier leaves: 789774, a
# BreakableContainerGizmoData whose ptCollData shuts the way): he walks up to it, strikes it till it breaks and walks on, and is
# not merely let through it (hero.gd ghost). The real record, hero.gd, ambient.gd and quest_bot.gd; the ground is a stand-in. No window.
#   Godot --headless --path <repo> res://viewer/checks/check_bot_breaks.tscn -- <game dir> <definitions.json> [<actor>]
extends Node

const Ambient = preload("res://viewer/ambient.gd")
const Bodies = preload("res://viewer/bodies.gd")
const HALF := 1.0       # m, half the passage's width
const GOAL := Vector3(20, 0, 0)
const AT := Vector3(8, 0, 0)
var _fails := 0


# A passage along x; everything else the reader is asked goes to the real one.
class Ground:
	func nav_floor(p: Vector3, _reach := 0):
		return Vector3(p.x, p.y, 0) if absf(p.y) <= HALF else null
	func nav_straight(a: Vector3, b: Vector3) -> PackedVector3Array:
		var out := PackedVector3Array([a])
		for i in range(1, 81):
			var p := a.lerp(b, i / 80.0)
			if absf(p.y) > HALF:
				break
			out.append(p)
		return out
	func nav_search(a: Vector3, b: Vector3, _near := 0.0) -> Dictionary:
		return {"path": nav_straight(a, b), "expanded": 1, "reached": true, "error": ""}
	func nav_version() -> int:
		return 1
	func sno_info(_id: int) -> Dictionary:
		return {}


class Bot extends "res://viewer/quest_bot.gd":
	func _goal(_hero, _r) -> Dictionary:
		return {"at": GOAL, "actor": null, "why": "the check's"}


class Runner:
	var _walkers := {}
	var target_world := 0
	var hero
	var storage
	func counting_down() -> bool: return false
	func header() -> String: return ""


class Play:
	var _followers = null
	var _changing := false


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() >= 2:
		Game.storage = SwStorage.new()
	if args.size() < 2 or not Game.storage.open(args[0]) or not Game.storage.load_definitions(args[1]):
		print("check: FAIL <game dir> <definitions.json>")
		get_tree().quit(1)
		return
	var actor := int(args[2]) if args.size() > 2 else 789774
	var scenes = load("res://viewer/scenes.gd").new()
	var amb := {}
	scenes._read_ambient([{"instance_actors": PackedInt32Array([actor]), "world_layers": true}], {}, amb, 2, 256, true)
	var clips: Dictionary = amb.get(actor, {})
	var alone: Dictionary = scenes._body_alone(actor)
	_say(not alone.is_empty() and alone.destroyable, "%d: a body in the way that a blow destroys, %.2f m" % [actor, float(alone.get("body", 0.0))])
	print("check: its clips: %s" % str(clips.keys()))
	if clips.has("death"):
		await _one(actor, clips, {})
	await _one(actor, {}, alone)      # (one whose clips are not read: bodies.gd holds its place)
	scenes.free()
	print("check: %s" % ("all passed" if _fails == 0 else "%d FAILED" % _fails))
	get_tree().quit(1 if _fails > 0 else 0)


func _one(actor: int, clips: Dictionary, alone: Dictionary) -> void:
	var what := "as an actor" if alone.is_empty() else "as a body alone"
	var ambient = Ambient.new()
	add_child(ambient)
	ambient.storage = Game.storage
	var holder := Node3D.new()
	add_child(holder)
	var node := Node3D.new()
	holder.add_child(node)
	node.position = AT
	var bodies = Bodies.new()
	bodies.ambient = ambient
	if alone.is_empty():
		ambient.add([{"node": node, "holder": holder, "clips": clips, "actor": actor}])
	else:
		bodies.add([{"node": node, "holder": holder, "actor": actor, "body": alone}])
		bodies._list(-1)
	var ground := Ground.new()
	var h = load("res://viewer/hero.gd").new()
	h.storage = ground
	h.set_process(false)
	add_child(h)
	h.ambient = ambient
	h.bodies = bodies
	h.controlled = true
	h.can_move = true
	h.can_act = true
	var r := Runner.new()
	r.hero = h
	r.storage = ground
	var bot := Bot.new()
	bot.set_process(false)
	bot.play = Play.new()
	bot._runner = r
	h.stopped_by.connect(bot._on_stopped)
	var ghost := false
	var t := 0.0
	while t < 40.0 and h.position.distance_to(GOAL) > 1.0:
		if fmod(t, 0.25) < 0.02 and not bot._clear_way(h, 0.25):
			bot._walk(h, r, 0.25)
		h._process(0.02)
		ghost = ghost or h.ghost > 0.0
		t += 0.02
		if int(t * 50) % 10 == 0:
			await get_tree().process_frame
	_say(h.position.distance_to(GOAL) <= 1.0, "%s: he comes to the goal beyond it (%s after %.1f s)" % [what, h.position.snapped(Vector3.ONE * 0.1), t])
	_say(not ghost, "%s: he is not let through it" % what)
	_say(not is_instance_valid(node) or ambient.actors.any(func(a): return int(a.actor) == actor and a.get("dead", false)), "%s: it is broken" % what)
	bot.free()
	h.free()
	ambient.free()
	holder.free()
