# The clips of actors nobody sees go on by leaps: one that is hidden, or stands outside the picture by more
# than a margin, is moved on every "actors.unseen_each" seconds by all the time gone since, not each frame.
# With its clip rest its skeleton and those of its clothes, which follow it. Its clip stays where it would be,
# so what goes by the clip (its sounds, its end) comes at most that much later; in the picture nothing changes.
# A frame gives them "actors.unseen_ms" at the most, one after another, and those whose turn has not come leap further when
# it does: 352 at Meshif's took 31 ms and as much again for their skeletons, so that a frame lasted longer than unseen_each
# and all of them were moved in every one. One who fights does not wait for his turn.
# One whose clip goes round (he stands, walks, talks; no part of a cast, "attack..._loop") and who does not fight waits until he may be seen, all the time gone then
# made up at once ("actors.unseen_wait"): what goes by an actor's clip when nobody sees him goes by a fight's or an ending one.
# Those who wait are looked at only when the camera has moved by "actors.unseen_look_m" or turned by "actors.unseen_look_deg"
# since they last were, or after "actors.unseen_look" seconds; one shown or hidden meanwhile at once. 350 looked at in each
# frame took 3.6 ms of it. In between only the others are gone through (_up), and those who have a fight, begun or not.
# While the camera only goes along (less than "actors.unseen_jump_m" since the last look, no turn), such a look is
# spread over SHARES frames: 350 at once took 9 to 14 ms of one frame in every other while the hero ran.
# A leap moves the clip's time alone (_on): who reads a clip of theirs reads where it is (clip_sound.gd, step_sound.gd), and the
# pose nobody sees is worked out once they are seen again. With it a leap of 145 bones took 0.24 ms, without it under a
# thousandth: thirty who fought behind the camera, each in every frame as soon as those lasted 0.2 s, made them last. An
# attack of one who fights is still moved on with its pose (what it throws leaves his hand), and so is a clip that ends.
# One shown or hidden, come or gone, is looked at by himself: the others need no look for that.
# All of it ours.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const Steps = preload("res://viewer/frame_steps.gd")
const SHARES := 4
const LOOK_EACH := 0.5        # s: how often the list of those with a clip is made anew while actors come and go
const LIST_EACH := 2.0        # s: and else

var resting := 0              # how many rest now, of `of` (frame_report.gd's reader, checks)
var of := 0
var _all := {}                # player -> {a, player, rests, waits, each, from, clip, speed, at, turned}
var _look := 0.0
var _listed_n := -1           # the actors it was made of
var _listed_last = null
var _clock := 0.0             # s of play: a clip owes the time since its `from`
var _looked := -INF
var _cam_at := Transform3D.IDENTITY
var _part_at := Vector3.ZERO  # where it was as the last look, whole or by shares, began
var _cam: Camera3D = null
var _up := []                 # the players looked at in every frame
var _round := []              # of those who wait, the ones still to be looked at in the look under way
var _round_at := Vector3.ZERO # where the camera was as it began
var _round_part := 0          # how many of them in a frame
var _again := false           # another look is due after it
var _turned := {}             # those shown or hidden since the last tick


func tick(actors: Array, viewport: Viewport, dt: float) -> void:
	_clock += dt
	_look -= dt
	var last = actors.back() if not actors.is_empty() else null
	if _look <= 0.0 and (actors.size() != _listed_n or not is_same(last, _listed_last) or _look <= LOOK_EACH - LIST_EACH):
		_look = LOOK_EACH
		_listed_n = actors.size()
		_listed_last = last
		_list(actors)
	var each := Rules.num("actors.unseen_each", 0.2)
	var margin := Rules.num("actors.unseen_margin", 4.0)
	# the camera the picture is taken with now: the play's, or a cutscene's
	var cam: Camera3D = viewport.get_camera_3d() if viewport != null else null
	var planes: Array = cam.get_frustum() if cam != null and each > 0.0 else []
	var may_wait := Rules.flag("actors.unseen_wait", true)
	var all_looked := _all_looked(cam, planes.is_empty())
	var share := _share(all_looked)
	for key in _turned:
		if _all.has(key):
			share[key] = true
	var looked: Array = _all.keys() if all_looked else _up if share.is_empty() else _up.filter(func(k): return not share.has(k)) + share.keys()
	of = _all.size()
	resting = of - looked.size()
	var due := []
	for key in looked:
		var e: Dictionary = _all[key]
		if e.waits and not all_looked and not share.has(key) and not _fights(e.a):
			resting += 1
			continue
		if not is_instance_valid(e.player) or not is_instance_valid(e.a.node):
			continue
		var node: Node3D = e.a.node
		var p: AnimationPlayer = e.player
		# held: a cutscene drives it
		if planes.is_empty() or e.a.get("held", false) or (node.is_visible_in_tree() and _in(planes, node.global_position, margin + float(e.a.get("radius", 0.0)))):
			if e.rests:
				_wake(e, all_looked or _turned.has(key))
			continue
		resting += 1
		if not e.rests:
			e.rests = true
			e.from = _clock - dt
			e.each = randf() * each       # so that they do not all go on in one frame
			p.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
			_left(e)
		elif _set_since(e):
			_left(e)
			e.from = _clock - dt
		elif p.speed_scale != e.speed:            # frozen, or let go again: what is owed went by at the old speed
			var now := p.speed_scale
			if p.is_playing():
				p.speed_scale = e.speed
				_on(p, _clock - dt - e.from, false)
				p.speed_scale = now
			_left(e)
			e.from = _clock - dt
		e.waits = false
		if not p.is_playing():
			e.from = _clock
			continue
		var fights := _fights(e.a)
		if may_wait and not fights and p.current_animation != "" and not String(p.current_animation).begins_with("attack") and p.get_animation(p.current_animation).loop_mode != Animation.LOOP_NONE:
			e.waits = true
		elif _clock - e.from >= e.each:
			if fights:
				_leap(e, each)
			else:
				due.append(e)
	_turned.clear()
	_up = looked.filter(func(k): return not _all[k].waits or _all[k].a.has("fight"))
	if due.is_empty():
		return
	due.sort_custom(func(x, y): return x.from < y.from)      # who has waited longest is first
	var till := Time.get_ticks_usec() + int(Rules.num("actors.unseen_ms", 1.5) * 1000.0)
	for e in due:
		_leap(e, each)
		if Time.get_ticks_usec() >= till:
			break


## Whether nobody sees the actor (one with no clips counts as seen).
func unseen(a: Dictionary) -> bool:
	var e = _all.get(a.get("player"))
	return e != null and e.rests


static func _fights(a: Dictionary) -> bool:
	var f = a.get("fight")
	return f != null and not (f.get("state", "idle") in ["idle", "home", "dead"])


# Those of the waiting whose turn it is in this frame, {} when none is to be looked at or all are.
func _share(all_looked: bool) -> Dictionary:
	if all_looked:
		_round = []
		_again = false
		return {}
	if _round.is_empty() and _again:
		_again = false
		_round = _all.keys().filter(func(k): return _all[k].waits)
		_round_at = _part_at
		_round_part = ceili(_round.size() / float(SHARES))
	var out := {}
	while not _round.is_empty() and out.size() < _round_part:
		var k = _round.pop_back()
		if _all.has(k):
			out[k] = true
	return out


# Whether all those who wait are looked at in this frame: the camera is another, turned or far from where it was at the last
# such look. Where it is only elsewhere, or it is time, they are looked at by shares (_share).
func _all_looked(cam: Camera3D, no_picture: bool) -> bool:
	var at := cam.global_transform if cam != null else Transform3D.IDENTITY
	if not no_picture and cam == _cam and at.basis.z.angle_to(_cam_at.basis.z) < deg_to_rad(Rules.num("actors.unseen_look_deg", 1.0)):
		if _clock - _looked < Rules.num("actors.unseen_look", 0.25) and at.origin.distance_to(_part_at) < Rules.num("actors.unseen_look_m", 0.5):
			return false
		var jump := Rules.num("actors.unseen_jump_m", 2.0)
		if at.origin.distance_to(_part_at) < jump and (_round.is_empty() or at.origin.distance_to(_round_at) < jump):
			_again = true
			_looked = _clock
			_part_at = at.origin
			return false
	_cam = cam
	_cam_at = at
	_part_at = at.origin
	_looked = _clock
	return true


func _leap(e: Dictionary, each: float) -> void:
	_on(e.player, _clock - e.from, _fights(e.a) and String(e.player.current_animation).begins_with("attack"))
	e.from = _clock
	e.each = each
	_left(e)


# The clip goes on by `s` seconds; with its pose where that is asked for, where it ends in them, or goes to and fro.
static func _on(p: AnimationPlayer, s: float, posed: bool) -> void:
	var clip: Animation = p.get_animation(p.current_animation) if p.current_animation != "" else null
	var at := p.current_animation_position + s * p.get_playing_speed() if clip != null else 0.0
	if clip != null and not posed and clip.length > 0.0:
		if clip.loop_mode == Animation.LOOP_LINEAR:
			p.seek(fposmod(at, clip.length), false)
			return
		if clip.loop_mode == Animation.LOOP_NONE and at > 0.0 and at < clip.length:
			p.seek(at, false)
			return
	var t := Time.get_ticks_usec()
	p.advance(s)
	Steps.part("clips out of the picture, with their pose", t)


# Where a clip is as it is left alone; whether another was begun, or this one put elsewhere, since: what it owed was before that.
static func _left(e: Dictionary) -> void:
	var p: AnimationPlayer = e.player
	e.clip = p.current_animation
	e.speed = p.speed_scale
	e.at = p.current_animation_position if e.clip != "" else 0.0


static func _set_since(e: Dictionary) -> bool:
	var p: AnimationPlayer = e.player
	return p.current_animation != e.clip or e.clip != "" and p.current_animation_position != e.at


static func _in(planes: Array, at: Vector3, margin: float) -> bool:
	for pl: Plane in planes:          # (they look outwards)
		if pl.distance_to(at) > margin:
			return false
	return true


# `at_once`: he may be in the picture of this very frame; else he comes over its margin, and the engine works out his pose in time.
func _wake(e: Dictionary, at_once: bool) -> void:
	e.rests = false
	e.waits = false
	var p: AnimationPlayer = e.player
	if p.is_playing() and not _set_since(e) and _clock > e.from:
		_on(p, _clock - e.from, false)
	if at_once and p.is_playing():
		var t := Time.get_ticks_usec()
		p.advance(0.0)
		Steps.part("clips back in the picture, with their pose", t)
	p.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE


func _list(actors: Array) -> void:
	var now := {}
	for a in actors:
		var p = a.get("player")
		if p == null or not is_instance_valid(p) or not is_instance_valid(a.get("node")):
			continue
		if _all.has(p):
			now[p] = _all[p]
			continue
		_turned[p] = true
		now[p] = {"a": a, "player": p, "from": _clock, "rests": false, "waits": false, "each": 0.0, "clip": "", "speed": 1.0, "at": 0.0, "turned": func(): _turned[p] = true}
		(a.node as Node3D).visibility_changed.connect(now[p].turned)
	for p in _all:
		if now.has(p):
			continue
		var e: Dictionary = _all[p]
		if is_instance_valid(e.a.get("node")) and (e.a.node as Node3D).visibility_changed.is_connected(e.turned):
			(e.a.node as Node3D).visibility_changed.disconnect(e.turned)
		if is_instance_valid(p) and e.rests:
			_wake(e, true)            # no longer an actor's: it goes by itself again
	_all = now
	_up = _up.filter(func(k): return now.has(k))
