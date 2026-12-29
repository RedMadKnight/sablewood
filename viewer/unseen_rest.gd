# The clips of actors nobody sees go on by leaps: one that is hidden, or stands outside the picture by more
# than a margin, is moved on every "actors.unseen_each" seconds by all the time gone since, not each frame.
# With its clip rest its skeleton and those of its clothes, which follow it. Its clip stays where it would be,
# so what goes by the clip (its sounds, its end) comes at most that much later; in the picture nothing changes.
# A frame gives them "actors.unseen_ms" at the most, one after another, and those whose turn has not come leap further when
# it does: 352 at Meshif's took 31 ms and as much again for their skeletons, so that a frame lasted longer than unseen_each
# and all of them were moved in every one. One who fights does not wait for his turn.
# All of it ours.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const LOOK_EACH := 0.5        # s: how often the list of those with a clip is made anew

var resting := 0              # how many rest now, of `of` (frame_report.gd's reader, checks)
var of := 0
var _all := {}                # player -> {a, player, owed, rests, each}
var _look := 0.0


func tick(actors: Array, viewport: Viewport, dt: float) -> void:
	_look -= dt
	if _look <= 0.0:
		_look = LOOK_EACH
		_list(actors)
	var each := Rules.num("actors.unseen_each", 0.2)
	var margin := Rules.num("actors.unseen_margin", 4.0)
	# the camera the picture is taken with now: the play's, or a cutscene's
	var cam: Camera3D = viewport.get_camera_3d() if viewport != null else null
	var planes: Array = cam.get_frustum() if cam != null and each > 0.0 else []
	resting = 0
	of = _all.size()
	var due := []
	for key in _all:
		var e: Dictionary = _all[key]
		if not is_instance_valid(e.player) or not is_instance_valid(e.a.node):
			continue
		var node: Node3D = e.a.node
		var p: AnimationPlayer = e.player
		# held: a cutscene drives it
		if planes.is_empty() or e.a.get("held", false) or (node.is_visible_in_tree() and _in(planes, node.global_position, margin + float(e.a.get("radius", 0.0)))):
			if e.rests:
				_wake(e)
			continue
		resting += 1
		if not e.rests:
			e.rests = true
			e.owed = 0.0
			e.each = randf() * each       # so that they do not all go on in one frame
			p.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		e.owed += dt
		if e.owed >= e.each:
			if not p.is_playing():
				e.owed = 0.0
			elif e.a.has("fight") and not (String(e.a.fight.get("state", "idle")) in ["idle", "home", "dead"]):
				_leap(e, each)
			else:
				due.append(e)
	if due.is_empty():
		return
	due.sort_custom(func(x, y): return x.owed > y.owed)      # who has waited longest is first
	var till := Time.get_ticks_usec() + int(Rules.num("actors.unseen_ms", 1.5) * 1000.0)
	for e in due:
		_leap(e, each)
		if Time.get_ticks_usec() >= till:
			break


func _leap(e: Dictionary, each: float) -> void:
	(e.player as AnimationPlayer).advance(e.owed)
	e.owed = 0.0
	e.each = each


static func _in(planes: Array, at: Vector3, margin: float) -> bool:
	for pl: Plane in planes:          # (they look outwards)
		if pl.distance_to(at) > margin:
			return false
	return true


func _wake(e: Dictionary) -> void:
	e.rests = false
	var p: AnimationPlayer = e.player
	if p.is_playing() and e.owed > 0.0:
		p.advance(e.owed)
	e.owed = 0.0
	p.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE


func _list(actors: Array) -> void:
	var now := {}
	for a in actors:
		var p = a.get("player")
		if p == null or not is_instance_valid(p):
			continue
		now[p] = _all[p] if _all.has(p) else {"a": a, "player": p, "owed": 0.0, "rests": false, "each": 0.0}
	for p in _all:
		if not now.has(p) and is_instance_valid(p) and _all[p].rests:
			_wake(_all[p])            # no longer an actor's: it goes by itself again
	_all = now
