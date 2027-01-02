# What is heard as the pieces of a body given to physics strike the ground: the sounds its actor's record has for it
# (actor_fields.gd "strikes_ground": message 25, each for a range of speeds and a kind of material).
# OURS: a piece struck something when its speed falls by sound.ground_drop of itself within one step of physics; at most
#   sound.ground_most of them are heard of one body, sound.ground_gap s apart (the record's own limits hold besides: clip_sound.gd room_for).
extends Node

const Rules = preload("res://viewer/rules.gd")
const ActorFields = preload("res://viewer/actor_fields.gd")

var bodies := []
var strikes := {}
var play := Callable()      # (sound, where)
var _was := []
var _left := 0
var _gap := 0.0
var _for := 0.0


## Listens to the bodies of `skeleton` (ragdoll.gd start made them). `under`: ambient.gd, which knows the view.
static func listen(skeleton: Skeleton3D, p_strikes: Dictionary, under) -> Node:
	if p_strikes.is_empty() or not is_instance_valid(skeleton) or not Rules.flag("sound.ground", true) or under == null or not under.has_method("_view"):
		return null
	var view = under._view()
	var cs = view.get("clip_sound") if view != null else null
	if cs == null or not is_instance_valid(cs):
		return null
	cs.warm((p_strikes.sounds as Array).map(func(s): return s.sound), true)
	var n = load("res://viewer/ground_sounds.gd").new()
	n.bodies = skeleton.find_children("*", "PhysicalBone3D", true, false)
	n.strikes = p_strikes
	n.play = func(sound: int, at: Vector3):
		if is_instance_valid(cs) and not cs.muted and is_instance_valid(under):
			cs._play(sound, (under as Node3D).to_local(at), "a piece struck the ground")
	n._left = Rules.whole("sound.ground_most", 4)
	skeleton.add_child(n)
	return n


func _physics_process(dt: float) -> void:
	_gap -= dt
	_for += dt
	if bodies.any(func(b): return not is_instance_valid(b)):      # (a piece taken away has struck nothing)
		bodies = bodies.filter(func(b): return is_instance_valid(b))
		_was = []
	var now := bodies.map(func(b): return (b as PhysicalBone3D).linear_velocity.length())
	if not _was.is_empty() and _gap <= 0.0:
		var i := struck(_was, now, Rules.num("sound.ground_drop", 0.5))
		if i >= 0:
			heard(float(_was[i]), (bodies[i] as Node3D).global_position)
	_was = now
	if _left <= 0 or _for > 15.0:      # (ours: what still rolls then is not listened to)
		queue_free()


## The one that lost `share` of its speed between two steps, of several the fastest; -1 for none.
static func struck(was: Array, now: Array, share: float) -> int:
	var best := -1
	for i in was.size():
		if float(was[i]) > 0.2 and float(now[i]) <= float(was[i]) * (1.0 - share) and (best < 0 or float(was[i]) > float(was[best])):
			best = i
	return best


func heard(speed: float, at: Vector3) -> void:
	var sound := ActorFields.ground_sound(strikes, speed)
	if sound <= 0:
		return
	_left -= 1
	_gap = Rules.num("sound.ground_gap", 0.15)
	if play.is_valid():
		play.call(sound, at)
