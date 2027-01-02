# S8 M6/M7 (docs/10): a hero you steer in the scene viewer. Our own design, not the game's rules.
#   Left click on the ground: run there along a found path (NavGrid on the native module).
#   W, A, S, D (or arrows): run that way, relative to the camera; it stops at walls and ledges.
#   Right drag turns the camera, the wheel zooms; the camera follows the hero.
# The hero plays its actor's AnimKey_Run while it moves and AnimKey_Neutral when it stands.
# M17: `controlled` false takes keys and clicks away (a scripted walk: go_to only); `arrived` is
# sent when a path's end is reached.
# Bodies (ours): the hero does not walk into the scene's actors (ambient.gd): a step that would
# end closer to one than the two radii is pushed out round it, along the floor; on a path, an end
# inside an actor's body counts as reached once the hero stands against it.
extends Node3D

const Steps = preload("res://viewer/frame_steps.gd")
const Rules = preload("res://viewer/rules.gd")
const Globals = preload("res://viewer/globals.gd")
const Controls = preload("res://viewer/controls.gd")
signal arrived
signal stopped_by(a: Dictionary)   # his way ended at a closed door or a thing that breaks (quest_bot.gd: what the player would click)
signal refused(why: String)   # the player asked for a skill he cannot use now (refusals.gd says so)
signal potion_asked   # the potion key was pressed (the play scene drinks: combat.gd drink)
signal interacted(a: Dictionary)   # the hero reached the actor he was sent to and used it (a door, a person)

const ClipAnim = preload("res://viewer/clip_anim.gd")
const BossCamera = preload("res://viewer/boss_camera.gd")
const Observers = preload("res://viewer/observers.gd")

const CLIMB := 0.6           # metres a step may rise or fall (the grid's own climb is 0.5 m)
const ARRIVE := 0.3          # metres from a path point that count as there

var storage                  # SwStorage
var model: Node3D
var player: AnimationPlayer
var speed := 4.0             # m/s, the run clip's wvAvgVel when it has one
var path := PackedVector3Array()
var path_i := 0
var held := Vector2.ZERO     # scripted key direction (x right, y forward), for checks
var moving := false
var down := false            # fallen (combat.gd _hero_falls): he lies until he is raised, nothing moves him
var can_move := true         # false while a control holds him (combat.gd _bind_hero): stunned, frozen, immobilized ...
var can_act := true          # false while he cannot strike: stunned, frozen, dazed ...
var pace := 1.0              # the share of his speed a slow leaves him
var controlled := true       # false: keys and clicks do nothing, only go_to moves the hero (M17)
var camera                   # the viewer's orbit camera
var up := Transform3D.IDENTITY  # scene space (Z up) to Godot space
var ambient = null           # ambient.gd: the actors whose bodies block the hero (it sets this)
var bodies = null            # bodies.gd: the things that only stand in the way (scenes.gd sets this)
var stuck := 0.0             # seconds a path step has been held up by an actor's body
var look_offset := Vector3(0, 0, 1.0)  # the observer's wvLookAtOffsetVector (scenes.gd _play_camera)
const GOAL_REACH := 2.5      # ours: how far from an unreachable target the hero may stop (m); NPC actors' flNPCInteractDistance is 2.5
const INTERACT_REACH := 1.2  # ours: how far from an actor's body the hero uses it (m); a door's flOperationRadius is 0
var interact_with = null     # the ambient actor a click sent the hero to
var attack_target = null     # the foe a click named: the hero turns to it, runs into reach and strikes
var _chase_in := 0.0         # s until the way to a foe that moves is found again
var talk_spots: Array = []   # where the quest waits for a talk or an interaction (quest_runner.gd)
const DOOR_REACH := 1.0      # ours: a door opens when the hero comes this close to its body (m)
var ghost := 0.0             # seconds left in which bodies do not block (after being stuck)
var radius := 0.45           # the hero's body; the prologue sets the actor's wcylBounds radius


# `node`: the actor's model (a copy of its GLB scene); `clips`: {"idle": clip, "run": clip}.
func setup(p_storage, node: Node3D, clips: Dictionary, start: Vector3, p_camera, p_up: Transform3D) -> void:
	storage = p_storage
	camera = p_camera
	up = p_up
	model = node
	add_child(model)
	position = start
	var found := model.find_children("*", "Skeleton3D", true, false)
	if not found.is_empty():
		var skel: Skeleton3D = found[0]
		player = AnimationPlayer.new()
		model.add_child(player)
		var lib := AnimationLibrary.new()
		for k in clips:
			var clip: Dictionary = clips[k]
			if clip.is_empty():
				continue
			var anim: Animation = ClipAnim.build(clip, model, skel)[0]
			anim.loop_mode = Animation.LOOP_LINEAR if not (k in ["attack", "death"] or k == "evade" or String(k).begins_with("skill")) else Animation.LOOP_NONE
			lib.add_animation(k, anim)
			if k == "evade":
				take_evade(clip)
			if k == "run":
				_runs_as((clip.get("velocity", Vector3.ZERO) as Vector3).length())
		player.add_animation_library("", lib)
		_play("idle")
	_follow()


var _stands := "idle"        # the clip he stands by: "stunned" while he is (combat.gd _bind_hero)
var _still := false          # frozen: the clip stands too


# How his states have him stand.
func stand_as(clip: String, still: bool) -> void:
	if player == null or (clip == _stands and still == _still):
		return
	_stands = clip if player.has_animation(clip) else "idle"
	_still = still
	player.speed_scale = 0.0 if still else 1.0
	if not moving and attacking <= 0.0 and not down:
		_play("idle")


var in_form = null           # hero_form.gd: the bear or the wolf he is, with its clips; null for one who takes no form
func _play(name: String) -> void:
	if name == "idle":
		name = _stands
	if in_form != null:
		name = in_form.clip(name)
	if player != null and player.has_animation(name) and player.current_animation != name:
		player.play(name, ClipAnim.blend(player, name, 0.15))


# A click at a viewport position: the ground point under it, then a path there.
func click(screen: Vector2) -> bool:
	if not controlled or not _crossing.is_empty():
		return false
	var cam: Camera3D = camera
	var o := up.affine_inverse() * cam.project_ray_origin(screen)
	var d := up.basis.inverse() * cam.project_ray_normal(screen)
	# an actor under the cursor one can use (a door, a person the quest waits for): go to it and use it
	interact_with = null
	attack_target = null
	if ambient != null and ambient.has_method("pick"):
		var a: Dictionary = ambient.pick(o, d, talk_spots)
		if not a.is_empty():
			interact_with = a
			if not _use_if_near():
				_face_actor(a)
				go_to(_place_of(a))
			return true
	# a foe or a thing that breaks under the cursor: turn to it, run into the basic attack's reach
	# and strike (the default deed of a click on it)
	if ambient != null and ambient.has_method("pick_foe"):
		var f: Dictionary = ambient.pick_foe(o, d)
		if bodies != null:
			# a thing that only stands there (bodies.gd): when no foe is under the cursor, or a thing
			# that breaks and lies farther from the camera (a monster is taken before it, as before)
			var b: Dictionary = bodies.under(o, d)
			if not b.is_empty() and (f.is_empty() or (ambient.life_of(f) < 0.0 and (_middle(b) - o).dot(d) < (_middle(f) - o).dot(d))):
				f = bodies.wake(b)
		if not f.is_empty():
			attack_target = f
			# in reach (a bow, a spell: from where he stands): the blow, or, in the middle of a
			# swing, the blow kept for the swing's end (_strike_if_near in the tick); out of
			# reach: he runs after it, once the swing is over
			if not _strike_if_near() and attack_target != null and not _in_reach(f):
				_chasing = true
				_chase_in = 0.0
				if attacking <= 0.0:
					_face_actor(f)
					go_to((f.node as Node3D).position)
					_chase_in = Rules.num("fight.chase_repath", 0.4)
			return true
	# the floor under the cursor: the first one along the ray the hero can walk to (a roof or an
	# upper floor may lie over the one meant: the grid has floors up there no way leads to)
	var hits := _ground_hits(o, d)
	if hits.is_empty():
		return false
	far_target = Vector3.INF
	_rounds = 0
	_ask_way({"targets": hits, "each": true, "near_by": _as_near(hits[0]), "to": hits[0]})
	return true


func _face_actor(a: Dictionary) -> void:
	var to: Vector3 = (a.node as Node3D).position - position
	if Vector2(to.x, to.y).length() > 1e-3:
		_face(Vector3(to.x, to.y, 0))


# The foe a click named is struck with the basic attack once it is within that attack's reach;
# until then the hero runs after it (a foe moves: the way is found again every fight.chase_repath s,
# ours). The target is let go when it dies or is gone.
# The reach is the basic attack's own (combat.gd hero_attack: the power's, so a class that
# shoots or casts stops and strikes from afar). A click in the middle of a swing is kept: the
# blow follows when the swing ends. OURS (fight.hold_repeats): while the left button stays held
# the target is kept after a blow, so the blows follow one another until it falls.
var _chasing := false      # the path walked is the chase's own (dropped when the target is lost)
var hold_attack := false   # a scripted run's stand-in for the held button

func _in_reach(a: Dictionary) -> bool:
	return Reach.apart((a.node as Node3D).position, position) - float(a.radius) <= float(basic_attack.get("reach", 1.0)) + radius and not _barred(a)


# A shut door or a wall between them: he goes round to it.
func _barred(a: Dictionary) -> bool:
	return combat != null and ambient.life_of(a) > 0.0 and combat.barred(a, position)


func _strike_if_near(dt := 0.0) -> bool:
	if attack_target == null:
		return false
	var a: Dictionary = attack_target
	if ambient == null or down or not controlled or not ambient.harmable(a):
		# the target fell (or the hero did): the chase ends where he is
		attack_target = null
		if _chasing:
			_chasing = false
			_drop_way()
		return false
	if not _in_reach(a):
		_chase_in -= dt
		if dt > 0.0 and _chase_in <= 0.0 and attacking <= 0.0:
			_chase_in = Rules.num("fight.chase_repath", 0.4)
			_chasing = true
			if not _closed((a.node as Node3D).position):
				go_to((a.node as Node3D).position)
		return false
	if attacking > 0.0 or evade_busy():
		return false
	var held_down: bool = hold_attack or (controlled and Controls.held("primary"))
	if not (held_down and Rules.flag("fight.hold_repeats", true)):
		attack_target = null
	_chasing = false
	_drop_way()
	_face_actor(a)
	return attack({}, "attack", a)


# Where an actor is used (ambient.gd place_of).
func _place_of(a: Dictionary) -> Vector3:
	return ambient.place_of(a) if ambient != null and ambient.has_method("place_of") else (a.node as Node3D).position


# The actor a click named is used once the hero stands within INTERACT_REACH of its body.
func _use_if_near(at_once := false) -> bool:
	if interact_with == null:
		return false
	var a: Dictionary = interact_with
	if not is_instance_valid(a.node):
		interact_with = null
		return false
	var o := _place_of(a)
	var reach: float = ambient.interact_distance(a) if ambient != null and ambient.has_method("interact_distance") else float(a.radius) + radius + INTERACT_REACH
	if Vector2(position.x - o.x, position.y - o.y).length() > reach or absf(position.z - o.z) > (float(ambient.interact_height(a)) if ambient != null and ambient.has_method("interact_height") else 2.5):
		return false
	interact_with = null
	_drop_way()
	if a.has("traversal"):
		_cross(a.traversal)
		return true
	_face(Vector3(o.x - position.x, o.y - position.y, 0))
	var takes: Dictionary = ambient.takes(a) if not at_once and controlled and ambient != null and ambient.has_method("takes") else {}
	if float(takes.get("seconds", 0.0)) > 0.0:
		if holding.is_empty() or not is_same(holding.a.node, a.node):
			holding = {"a": a, "left": float(takes.seconds), "of": float(takes.seconds), "text": takes.text, "bar": takes.bar, "from": position}
		return true
	return _use_it(a)


# He holds his hand to a thing that takes its time (flGizmoUseTime), and uses it when that is over; going off, a blow of his own or a fall breaks it off.
# OURS: a foe's blow does not.
var holding := {}      # {a, left, of, text, bar, from}
func _hold_on(dt: float, goes: bool) -> void:
	if holding.is_empty():
		return
	if goes or not is_instance_valid(holding.a.get("node")) or path_i < path.size() or (holding.from as Vector3).distance_to(position) > 0.5:
		holding = {}
		return
	holding.left = float(holding.left) - dt
	if float(holding.left) <= 0.0:
		var a: Dictionary = holding.a
		holding = {}
		_use_it(a)


func _use_it(a: Dictionary) -> bool:
	if ambient != null and ambient.has_method("operate"):
		ambient.operate(a)
	if a.has("fallen"):      # a thing taken from the ground (ground_loot.gd) is nobody's to use
		return true
	interacted.emit(a)
	return true


# B.2: hit the nearest enemy in reach.
# The hero's own life (stats.gd): full at the start; the HUD's globe shows life / life_max.
var level := 1
var life_max := 0.0
var life := 0.0
# Experience towards the next level (combat.gd gain(): stats.gd xp_to_next says how much it takes).
var experience := 0
# Past the last level the experience counts here: the paragon level, and what he has towards the next.
var paragon_level := 0
var paragon_experience := 0
# The class's basic attack (stats.gd basic_attack: the power's share of the weapon's damage, its
# reach, its clip under "attack"). A press faces the nearest foe in reach and plays the clip; the
# hit lands HIT_AT into it and the hero stands until the clip ends.
# Ours: HIT_AT (the clip's own hit mark is not read), NO_CLIP_TIME for a class whose clip is not
# found, the reach counted from the two bodies, and a miss still playing the swing.
const HIT_AT := 0.4
const NO_CLIP_TIME := 0.5
var basic_attack := {}:
	set(v):
		basic_attack = v
		_runs_as(speed)
var combat = null        # combat.gd, set by the scene: the blow's damage and what the one hit does
var attacking := 0.0     # s left of the swing
var _hit_in := -1.0      # s until the hit lands (< 0: none pending)
var _hit_on := {}
var _use := {}           # the power the swing in progress uses (basic_attack or skill_use)
# The skill of the bar's first slot (combat.gd hero_skill of the class kit's default loadout,
# stats.gd skills: Barbarian_Bash, Sorcerer_FrostBolt ...), its clip under "skill". skill() uses
# it as attack() uses the basic attack, and then waits out the power's own tCooldownTime.
var skill_use := {}:
	set(v):
		skill_use = v
		if skills.is_empty() and not (v as Dictionary).is_empty():
			skills = [v]
var skill_wait := 0.0    # s left of the first slot's cooldown (kept for checks)
# The bar: the class's skills as power uses (combat.gd hero_skill; scenes.gd fills it from the
# kit: the default loadout first, then the kit's skills by their nLevelReq), each with "level"
# (SkillKitDefinition.arActiveSkillEntries.nLevelReq). Slot n's clip is "skill" (n 0) or
# "skill<n>". A skill is used when its cooldown (PowerDefinition.tCooldownTime) has run out and
# the hero holds its cost (arResourceCosts.tMinRequired of his class's resource, taking
# tInitialCost).
# OURS (rules.gd, section "fight"), for what the client's records do not hold:
#   - a skill is open from its nLevelReq (the game: by points spent in the skill tree);
#   - the resource: its most, what comes by itself in a second, the part held at the start (hero_resource.gd says
#     how), and what the weapon's plain attack gives (resource_gain_basic: its record and texts say nothing;
#     what a skill gives is read from the game).
# A skill with charges (tMaxCharges, tRechargeTime) can be used while one is left; they come back one by one.
var skills: Array = []
var skill_waits := {}        # slot -> s left of its cooldown
var resource := 0.0
var resource_max := 0.0      # 0: not counted (a scene without the class's kit)
var resource_type := -1      # PlayerClassDefinition.tPrimaryResource.eType
var resource_metre := 0.0    # what a metre walked gives (combat.gd resource_changed)
var _walked_from := Vector3.INF
var resource_regen := 0.0    # what a second gives (combat.gd resource_changed)
var skill_charges := {}      # slot -> [charges left, s to the next one, s one takes now]
var resource_fresh := false  # as a new hero's: its start is the fight's to say (combat.gd resource_changed)
const HeroResource = preload("res://viewer/hero_resource.gd")
const HeroMoves = preload("res://viewer/hero_moves.gd")
const States = preload("res://viewer/states.gd")


# The class's second resource (combo points, dominance; stats.gd second_of): combat.gd second_changed says what it is and
# its most, once the class is read; second_max 0: he has none.
var second := 0.0
var second_max := 0.0
var second_regen := 0.0
var second_kind := {}          # {type, name, points, most, level}
var second_fresh := true       # as a new hero's

## For the bar: {now, most, name, points (whole ones, else a globe's part), type (eType)}, {} when he has none. Reads no record.
func second_resource() -> Dictionary:
	if second_max <= 0.0 or second_kind.is_empty():
		return {}
	return {"now": second, "most": second_max, "name": second_kind.name, "points": second_kind.points, "type": second_kind.type}


# What a use of slot `slot` takes of it. Points are never asked for: a skill spends those he has.
func second_cost(slot: int) -> Dictionary:
	if second_max <= 0.0 or combat == null or slot < 0 or slot >= skills.size():
		return {"cost": 0.0, "least": 0.0, "second": 0.0}
	return HeroResource.cost(combat.stats, bar_use(slot), int(second_kind.type))


func set_resource(type: int) -> void:
	second_fresh = true
	resource_type = type
	resource_max = Rules.num("fight.resource_max", 100.0)
	resource = resource_max * Rules.num("fight.resource_start", 0.0)
	resource_fresh = true
	if combat != null:
		combat.resource_changed()


func give_resource(much: float) -> void:
	if resource_max > 0.0 and not down:
		resource = clampf(resource + much, 0.0, resource_max)


## `seconds` off the cooldowns that run; `of`: {tags} or {powers}, whose; {} everyone's.
func hurry(seconds: float, of := {}) -> void:
	for slot in skills.size():
		var use: Dictionary = skills[slot]
		if (of.has("powers") and not (of.powers as Array).has(int(use.get("power", -1)))) \
				or (of.has("tags") and not (of.tags as Array).any(func(t): return (use.get("tags", []) as Array).has(t))):
			continue
		if float(skill_waits.get(slot, 0.0)) > 0.0:
			skill_waits[slot] = maxf(0.0, float(skill_waits[slot]) - seconds)
		if skill_charges.has(slot):
			_charge(slot, seconds)


# How fast the slot's cooldown runs (stats.gd cooldown_rate).
func _cooling(slot: int) -> float:
	return combat.stats.cooldown_rate(skills[slot], skills) if combat != null and combat.stats != null and slot < skills.size() and skills[slot] is Dictionary else 1.0


# So many seconds towards a slot's next charge.
func _charge(slot: int, seconds: float) -> void:
	var c: Array = skill_charges[slot]
	c[1] -= seconds
	while c[1] <= 0.0 and c[0] < int(skills[slot].charges):
		c[0] += 1
		c[1] += c[2]
	if c[0] >= int(skills[slot].charges):
		skill_charges.erase(slot)


func skill_cost(slot: int) -> Dictionary:
	if combat != null and slot >= 0 and slot < skills.size():
		return HeroResource.cost(combat.stats, bar_use(slot), resource_type)
	var cost := 0.0
	var least := 0.0
	if slot >= 0 and slot < skills.size():
		for c in skills[slot].get("costs", []):
			if int(c.get("type", -1)) == resource_type or int(c.get("type", -1)) < 0:
				cost += float(c.get("cost", 0.0))
				least = maxf(least, float(c.get("least", 0.0)))
	return {"cost": cost, "least": maxf(least, cost)}


## Why slot `slot` cannot be used now: "" when it can; else "none", "level", "town", "cooldown", "resource", "busy".
## The bar's skills changed in play (scenes.gd set_bar): `uses` by slot ({} an empty one), and
## the clips read for them (slot's clip name -> clip), built into the hero's animations. A
## skill's clip of a slot that has none now is taken away.
## Other clips under names he has (another weapon in his hands): the one that plays goes on in the new one.
func set_clips(clips: Dictionary) -> void:
	var found := model.find_children("*", "Skeleton3D", true, false)
	if player == null or found.is_empty() or not player.has_animation_library(""):
		return
	var lib := player.get_animation_library("")
	var now := String(player.current_animation)
	_drop_clips(clips.keys().filter(func(k): return not (clips[k] as Dictionary).is_empty() and lib.has_animation(k)))
	for k in clips:
		if (clips[k] as Dictionary).is_empty():
			continue
		var anim: Animation = ClipAnim.build(clips[k], model, found[0])[0]
		anim.loop_mode = Animation.LOOP_LINEAR if k in ["idle", "run", "stunned"] else Animation.LOOP_NONE
		lib.add_animation(k, anim)
		if k == "evade":
			take_evade(clips[k])
		if k == "run":
			_runs_as((clips[k].get("velocity", Vector3.ZERO) as Vector3).length())
	if clips.has(now) and lib.has_animation(now):
		if now in ["idle", "run", "stunned"]:
			player.play(now)
		else:
			_play("run" if moving else "idle")


# How fast he runs: as his class's record says (stats.gd basic_attack "runs"), else as the clip goes (`clip`, 0: it says nothing).
func _runs_as(clip: float) -> void:
	var told := float(basic_attack.get("runs", 0.0)) if Rules.flag("hero.speed_from_class", true) else 0.0
	if told > 0.1:
		speed = told
	elif clip > 0.1:
		speed = clip


# Clips leave his player. Godot 4.7.2 crashes when one goes that it is still blending from (its list of blends keeps a bare
# pointer), so what plays is stopped first, which empties that list, and goes on where it was.
func _drop_clips(names: Array) -> void:
	if names.is_empty():
		return
	var lib := player.get_animation_library("")
	var now := String(player.current_animation)
	var at := player.current_animation_position if now != "" else 0.0
	var pace := player.get_playing_speed() if now != "" else 1.0
	player.stop(true)
	for k in names:
		lib.remove_animation(k)
	if now != "" and lib.has_animation(now):
		player.play(now, 0.0, pace if pace > 0.0 else 1.0)
		player.seek(at, false)


func set_skills(uses: Array, clips: Dictionary) -> void:
	if player != null and player.has_animation_library(""):
		var lib := player.get_animation_library("")
		var found := model.find_children("*", "Skeleton3D", true, false)
		var bar := range(maxi(uses.size(), 9)).map(func(i): return "skill" if i == 0 else "skill%d" % i)
		_drop_clips(bar.filter(func(k): return lib.has_animation(k) and player.current_animation != k))
		for k in bar:
			var clip = clips.get(k)
			if clip is Dictionary and not (clip as Dictionary).is_empty() and not found.is_empty() and not lib.has_animation(k):
				var anim: Animation = ClipAnim.build(clip, model, found[0])[0]
				anim.loop_mode = Animation.LOOP_NONE
				lib.add_animation(k, anim)
	skills = uses
	skill_waits = {}
	skill_charges = {}
	skill_next = {}
	skill_wait = 0.0
	skill_use = {}
	for u in uses:
		if u is Dictionary and not (u as Dictionary).is_empty() and String(u.get("unusable", "")) == "":
			skill_use = u
			break


func skill_block(slot := 0) -> String:
	if slot < 0 or slot >= skills.size() or (skills[slot] as Dictionary).is_empty():
		return "none"
	# a power on the bar the scene cannot play or count (scenes.gd _bar_read says why)
	if String(skills[slot].get("unusable", "")) != "":
		return "unusable: %s" % skills[slot].unusable
	if int(skills[slot].get("level", 0)) > level:
		return "level"
	if in_town and not bool(skills[slot].get("town", true)) and not _foe_about():
		return "town"
	var stats = ambient.get("stats") if int(skills[slot].get("needs", -1)) > 0 and ambient != null else null      # (a stand-in has none)
	if stats != null and not stats.may_use(int(skills[slot].needs)):
		return "weapon"
	if not skill_next.has(slot) and (float(skill_waits.get(slot, 0.0)) > 0.0 or (skill_charges.has(slot) and int(skill_charges[slot][0]) <= 0)):
		return "cooldown"
	var c := skill_cost(slot)
	if float(c.least) > 0.0 and resource < float(c.least):
		return "resource"
	var d := second_cost(slot)
	if float(d.least) > 0.0 and second < float(d.least):
		return "resource"
	if _kept_from(bar_use(slot)):
		return "held"
	if bar_use(slot).get("needs_foe", false) and not _foe_for(bar_use(slot)):
		return "target"
	if not controlled or ambient == null or attacking > 0.0 or evade_busy() or not _crossing.is_empty():
		return "busy"
	return ""


# PowerDefinition.bUsableInTown (0 on what strikes, 1 on passive powers, mounts and evades): none of those in a town (place_facts.gd TOWN).
# OURS: but while a foe stands within `hero.town_foe` m: a quest may bring a fight into a town, and the record knows of none.
var in_town := false         # (prologue.gd)
func _foe_about() -> bool:
	if ambient == null or not ambient.has_method("target_near"):
		return false
	var a: Dictionary = ambient.target_near(position, Rules.num("hero.town_foe", 25.0), combat.barred if combat != null else Callable())
	return not a.is_empty() and ambient.life_of(a) > 0.0


# One that asks for somebody to be used on (bRequiresActorTarget: a companion's bite, the strike out of the shadow). OURS: the nearest
# within its reach counts, as attack() takes him, or within the way it carries the hero.
func _foe_for(use: Dictionary) -> bool:
	return ambient == null or not ambient.has_method("target_near") or not (ambient.target_near(position, maxf(float(use.get("reach", 1.0)), float((use.get("move", {}) as Dictionary).get("range", 0.0))) + radius, combat.barred if combat != null else Callable()) as Dictionary).is_empty()


# Whether a control keeps him from this skill: what the skill's own record says of each kind (states.gd words_of). OURS, for one
# that says nothing: none while he cannot act, and one held to the spot does not leap.
func _kept_from(use: Dictionary) -> bool:
	if can_act and (can_move or (use.get("move", {}) as Dictionary).is_empty()):
		return false
	return combat == null or not ("on_hero" in combat) or not States.lets(combat.on_hero, use.get("controls", {}))


# The keys and the pad's buttons (controls.gd). The mouse's come from the picture's own place (scenes.gd).
func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouse:
		return
	var r := Controls.read(e)
	var action := Controls.action_of(r)
	if action != "" and act(action, r[0] == "pad"):
		get_viewport().set_input_as_handled()


## Does what a key or button is bound to; false when it is nothing of his (a window's key).
## The pad's buttons are the windows' while one is open.
func act(action: String, pad := false) -> bool:
	if not controlled or (pad and not evade_wanted()):
		return false
	if pad and (action in ["primary", "strike"] or action.begins_with("skill")):
		_pad_held = action
	_by_pad = pad
	match action:
		"primary":
			if pad:
				_pad_primary()
			else:
				click(get_viewport().get_mouse_position())
		"strike":
			attack()
		"skill1", "skill2", "skill3", "skill4":
			var slot := int(action.trim_prefix("skill")) - 1
			if slot >= skills.size():
				return false
			if not skill(slot):
				var why := skill_block(slot)
				if _keep_press(slot, why):
					return true
				print("hero: bar slot %d not used (%s)" % [slot, why])
				if why == "resource" and resource >= float(skill_cost(slot).least):
					why = "second"
				elif why == "cooldown" and skill_charges.has(slot):
					why = "charges"
				refused.emit(why)
		"potion":
			potion_asked.emit()
		"evade":
			if not evade_wanted():
				return false
			evade(_evade_aim(pad))
		"target_lock":
			var on := _aimed(Controls.lock_reach()) if _locked.is_empty() else {}
			_locked = on
		_:
			return false
	return true


# ---- the pad's blows ----
# A pad has no cursor: a blow is for the foe in front of him (controls.gd aim), the way the stick is pushed or he faces.
# The lower button also uses what is beside him (a door, a person), when no foe is near. A button held repeats.
var _by_pad := false         # the blow under way was asked for by the pad
var _pad_held := ""          # the button's action, while it is down
var _locked := {}            # the foe he keeps to (the action target_lock)
var _aimed_at := {}          # the foe of the last blow

func _aimed(reach: float) -> Dictionary:
	if ambient == null or not ambient.has_method("near"):
		return {}
	if not _locked.is_empty():
		if ambient.harmable(_locked) and _gap(_locked) <= maxf(reach, Controls.lock_reach()):
			return _locked
		_locked = {}
	var foes := []
	var things := []
	for a in ambient.near(position, reach):
		if ambient.harmable(a):
			(foes if float(ambient.life_of(a)) > 0.0 else things).append(a)
	var push := Controls.stick()
	var way := _by_camera(push) if push.length() >= Controls.dead_zone else Vector3(cos(rotation.z), sin(rotation.z), 0)
	for some in [foes, things]:      # a thing that breaks only when no foe is there
		var i := Controls.aim(some.map(func(a): return {"at": (a.node as Node3D).position, "radius": float(a.radius)}), position, way, reach, some.find(_aimed_at))
		if i >= 0:
			_aimed_at = some[i]
			return _aimed_at
	_aimed_at = {}
	return {}


func _gap(a: Dictionary) -> float:
	return Reach.apart((a.node as Node3D).position, position) - float(a.radius)


func _pad_primary() -> void:
	if ambient == null or not _crossing.is_empty():
		return
	var foe := _aimed(maxf(float(basic_attack.get("reach", 1.0)) + radius, Controls.lock_reach()))
	if foe.is_empty() or _gap(foe) > Controls.close_range:
		var best := {}
		for a in ambient.near(position, Controls.close_range) if ambient.has_method("usable") else []:
			if ambient.usable(a, talk_spots) and _gap(a) <= Controls.close_range and (best.is_empty() or _gap(a) < _gap(best)):
				best = a
		for a in ambient.extra_things() if ambient.has_method("extra_things") else []:
			if ambient.usable(a, talk_spots) and _gap(a) <= Controls.close_range and (best.is_empty() or _gap(a) < _gap(best)):
				best = a
		if best.is_empty() and ambient.has_method("traversal_near"):
			best = ambient.traversal_near(position)
		if not best.is_empty():
			_pad_held = ""       # one press uses it once
			attack_target = null
			interact_with = best
			if not _use_if_near():
				_face_actor(best)
				go_to(_place_of(best))
			return
	if foe.is_empty():
		attack()
		return
	interact_with = null
	attack_target = foe
	if not _strike_if_near() and attack_target != null and attacking <= 0.0:
		_chasing = true
		_chase_in = 0.0


# A skill asked for while he strikes or is held is kept a while and done once he is free: GlobalData.
# flPlayerPowerCacheTimeoutNormal, ...Interrupt and ...SamePower are all 1 s, ...CrowdControlled 0.2 s. HYPOTHESIS: Interrupt
# and SamePower tell of what he was doing (the same number, so nothing turns on it). The last one asked for counts.
var _kept_skill := -1
var _kept_for := 0.0

func _keep_press(slot: int, why: String) -> bool:
	if why not in ["busy", "held"] or down:
		return false
	_kept_skill = slot
	_kept_for = Globals.num(storage, "flPlayerPowerCacheTimeoutCrowdControlled" if why == "held" else "flPlayerPowerCacheTimeoutNormal", 0.2 if why == "held" else 1.0)
	return _kept_for > 0.0


# Every frame, before what else he does.
func _kept_press(dt: float) -> void:
	if _kept_skill < 0:
		return
	if down:
		_kept_skill = -1
		return
	_kept_for -= dt
	var why := skill_block(_kept_skill)
	if why == "" or _kept_for <= 0.0 or why not in ["busy", "held"]:
		var slot := _kept_skill
		_kept_skill = -1
		if why == "" and _kept_for > 0.0:
			skill(slot)


# Every frame: a button of the pad kept down asks again once he is free.
func _pad_repeat() -> void:
	if _pad_held == "":
		return
	if not Controls.pad_held(_pad_held) or not Rules.flag("fight.hold_repeats", true):
		_pad_held = ""
	elif attacking <= 0.0 and attack_target == null and not evade_busy() and (not _pad_held.begins_with("skill") or skill_block(int(_pad_held.trim_prefix("skill")) - 1) == ""):
		act(_pad_held, true)


# ---- the evade ----
# combat.gd hero_evade: the power "Evade" (stats.gd evade) and the class's clip, whose root motion (root_offset, a place for
# each key; 4 to 4.5 m) carries him the way he turns to at its start. The clip runs to its end unless something else is
# asked of him after its "recover" mark (0.33 s). It breaks off a blow once the blow's "cancel" mark is past; pressed sooner,
# it waits for that. It costs nothing; stats.gd evade_now: how many in a row and how long till the next.
# OURS: towards the cursor, or where the pad's stick is pushed (else the way he faces); he passes through foes, but through no
# door, person or thing; at a wall he slides along it as by the keys; what holds him ends it; a slow does not shorten it.
var evade_use := {}
var evading := 0.0            # s left of its clip
var evade_spent := 0          # how many of them are to come back
var evade_wait := 0.0         # s till the next one is back
var _evade_way := {}          # {offset, fps, velocity} of the clip
var _evade_t := 0.0
var _evade_turn := 0.0        # the way it goes (rad)
var _evade_owed := Vector3.ZERO       # a step too small to take, added to the next
var _evade_asked := Vector3.ZERO      # pressed in a blow that may not be broken off yet
var _swing := {"t": 0.0, "speed": 1.0}
var _haste := 0.0             # "Evade Grants +x% Movement Speed for n Seconds"
var _haste_for := 0.0
var _evade_now := {}
var _evade_worn := -1


func take_evade(clip: Dictionary) -> void:
	evade_use = clip.get("use", {})
	_evade_way = {"offset": clip.get("root_offset", PackedVector3Array()), "fps": float(clip.get("fps", 30.0)), "velocity": clip.get("velocity", Vector3.ZERO)}


## stats.gd evade_now, counted again when he changes what he wears.
func evade_now() -> Dictionary:
	if combat == null or evade_use.is_empty():
		return {"most": 1, "one": 0.0, "seconds": 0.0, "faster": 0.0, "faster_for": 0.0}
	if _evade_worn != combat.stats.worn_times or _evade_now.is_empty():
		_evade_worn = combat.stats.worn_times
		_evade_now = combat.stats.evade_now(evade_use)
	return _evade_now


## Why he cannot evade now, "" when he can: "none", "cooldown", "held", "busy".
func evade_block() -> String:
	if evade_use.is_empty() or not Rules.flag("fight.evade", true):
		return "none"
	if evade_spent >= int(evade_now().most):
		return "cooldown"
	if not can_act or not can_move:
		return "held"
	if not controlled or down or ambient == null or evade_busy() or not _crossing.is_empty():
		return "busy"
	return ""


## Evading, and not to be broken off yet.
func evade_busy() -> bool:
	return evading > 0.0 and _evade_t < float(evade_use.get("recover", 0.0))


## Whether a blow that lands now misses him (combat.gd _blow).
func evades_blows() -> bool:
	return evading > 0.0 and _evade_t <= float(evade_now().seconds) and Rules.flag("fight.evade_dodges", true)


## So many seconds towards the next one.
func hurry_evade(seconds: float) -> void:
	if evade_spent <= 0 or seconds <= 0.0:
		return
	evade_wait -= seconds
	while evade_wait <= 0.0 and evade_spent > 0:
		evade_spent -= 1
		evade_wait = evade_wait + float(evade_now().one) if evade_spent > 0 else 0.0


## `dir`: the way (scene space). False when it cannot be; true too when it waits for the blow under way.
func evade(dir: Vector3) -> bool:
	var why := evade_block()
	if why != "":
		print("hero: no evade (%s)" % why)
		return false
	dir.z = 0.0
	if dir.length() < 1e-3:
		dir = Vector3(cos(rotation.z), sin(rotation.z), 0)
	if attacking > 0.0 and not _may_cut():
		_evade_asked = dir
		return true
	_evade_asked = Vector3.ZERO
	attacking = 0.0
	_go_ends()
	_plan = {}
	_hit_in = -1.0
	attack_target = null
	interact_with = null
	_chasing = false
	far_target = Vector3.INF
	_drop_way()
	moving = false
	_face(dir)
	_evade_turn = rotation.z
	_evade_t = 0.0
	_evade_owed = Vector3.ZERO
	evading = maxf(0.01, float(evade_use.get("clip_length", 0.0)))
	var now := evade_now()
	if evade_spent == 0:
		evade_wait = float(now.one)
	evade_spent += 1
	if float(now.one) <= 0.0:
		evade_spent = 0
	_haste = float(now.faster)
	_haste_for = float(now.faster_for)
	if combat != null and "forms" in combat:
		combat.forms.evaded(combat, float(now.seconds))
	var clip: String = in_form.clip("evade") if in_form != null else "evade"
	if player != null and player.has_animation(clip):
		player.play(clip, ClipAnim.blend(player, clip, 0.08))
		player.seek(0.0, true)
	print("hero: evades towards %s, %d of %d left, the next in %.1f s" % [dir.normalized().snapped(Vector3.ONE * 0.01), int(now.most) - evade_spent, int(now.most), evade_wait])
	return true


# Whether the blow under way is past the frame an evade may break it off at.
func _may_cut() -> bool:
	if not _plan.is_empty():
		return _going.is_empty() and _hit_in < 0.0 and float(_swing.t) * float(_swing.speed) >= maxf(0.0, float(_plan.cancel))
	var at := float(_use.get("cancel", -1.0))
	return at < 0.0 or (float(_swing.t) * float(_swing.speed) >= at and _hit_in < 0.0)


# Every frame: the waits, an evade that waited for a blow, and the one under way. True while it is what he does.
func _evade_process(dt: float) -> bool:
	hurry_evade(dt)
	_haste_for = maxf(0.0, _haste_for - dt)
	if down or not can_act or not can_move or not controlled:
		_evade_asked = Vector3.ZERO
		if evading > 0.0:
			evading = 0.0
			if not down:
				_play("idle")
		return false
	if _evade_asked != Vector3.ZERO and (attacking <= 0.0 or _may_cut()):
		evade(_evade_asked)
	if evading <= 0.0:
		return false
	if not evade_busy() and (_keys_way() != Vector2.ZERO or path_i < path.size() or attack_target != null):
		evading = 0.0
		_play("idle")
		return false
	var was := _evade_place(_evade_t)
	_evade_t += dt
	var go := _evade_place(_evade_t) - was + _evade_owed
	_evade_owed = go if go.length() < 0.01 else Vector3.ZERO      # _slide takes no step of under a millimetre
	var parts := ceili(go.length() / 0.2) if _evade_owed == Vector3.ZERO else 0      # short steps: none goes over a wall
	for i in parts:
		_slide(go / parts)
	evading -= dt
	if evading <= 0.0:
		evading = 0.0
		_play("idle")
	_follow()
	return true


# How far the clip has carried him after `t` s, the way he went.
func _evade_place(t: float) -> Vector3:
	t = minf(t, float(evade_use.get("clip_length", 0.0)))
	var way: PackedVector3Array = _evade_way.get("offset", PackedVector3Array())
	var at: Vector3 = _evade_way.get("velocity", Vector3.ZERO) * t
	if way.size() > 1:
		var f := clampf(t * float(_evade_way.fps), 0.0, way.size() - 1.0)
		at = way[int(f)].lerp(way[mini(int(f) + 1, way.size() - 1)], f - floorf(f)) - way[0]
	return Vector3(at.x, at.y, 0).rotated(Vector3(0, 0, 1), _evade_turn)


# The way from him to the ground under the cursor, or the pad's stick's.
func _evade_aim(pad: bool) -> Vector3:
	if camera == null:
		return Vector3.ZERO
	if pad:
		var push := Controls.stick()
		return _by_camera(push) if push.length() > maxf(0.05, combat.stats.evade_zone if combat != null else 0.0) else Vector3.ZERO
	var cam: Camera3D = camera
	var screen := get_viewport().get_mouse_position()
	var o := up.affine_inverse() * cam.project_ray_origin(screen)
	var d := up.basis.inverse() * cam.project_ray_normal(screen)
	if absf(d.z) < 1e-4 or (position.z - o.z) / d.z <= 0.0:
		return Vector3.ZERO
	return o + d * ((position.z - o.z) / d.z) - position


# Whether the evade's key is his: he is steered, no text is being written and no window is open: one of the group
# "side_windows" (ui_inventory.gd) that shows, or a node by the scenes he stands in that says so itself (is_open()).
func evade_wanted() -> bool:
	if not controlled or not is_inside_tree():
		return false
	var writes := get_tree().root.gui_get_focus_owner()
	if writes is LineEdit or writes is TextEdit:
		return false
	for n in get_tree().get_nodes_in_group("side_windows"):
		if n is CanvasItem and (n as CanvasItem).is_visible_in_tree():
			return false
	var over: Node = get_parent()
	while over != null:
		for c in over.get_children():
			if c is Node3D:
				continue
			for n in [c] + c.get_children():
				if n.has_method("is_open") and n.is_open():
					return false
		over = over.get_parent()
	return true


# Who holds him up: by his own flags and the other's (collision_flags.gd), or by those of what carries him (`way`; an evade's, a
# dash's). A closed door and a wall of light hold everybody: OURS, for a leap's flags (Barbarian_Leap's are 0) would let him over
# a door that the walk grid does not know of. OURS (rule play.collision_flags): off, or the other's not known: everybody does.
const CollisionFlags = preload("res://viewer/collision_flags.gd")
var coll = null      # his own, by his actor's record
func held_by(a: Dictionary, way = null) -> bool:
	if a.get("door", false) or a.get("barrier", false) or not Rules.flag("play.collision_flags", true) or ambient == null or not ambient.has_method("flags_of"):
		return true
	var own = way
	if own == null and evading > 0.0:
		own = evade_use.get("coll")
	elif own == null and not _going.is_empty():
		own = _going.move.get("coll")
	return CollisionFlags.meets(own if own != null else coll, ambient.flags_of(a), not (a.has("player") and ambient.harmable(a)))


# A foe he passes through while he evades.
func _passed(a: Dictionary) -> bool:
	return (evading > 0.0 or not _going.is_empty() and bool(_going.move.through)) and not a.has("box") and ambient.has_method("life_of") and ambient.harmable(a) and float(ambient.life_of(a)) > 0.0


## What a use of the slot plays now: the skill, or the next of its further uses while its time runs (combat.gd hero_skill "then").
var skill_next := {}      # slot -> {i (of "then"), left (s), wait (s of cooldown that begin when it is over)}
func bar_use(slot: int) -> Dictionary:
	return skills[slot].then[int(skill_next[slot].i)] if skill_next.has(slot) else skills[slot]


# The further use from `i` on that comes with the upgrades he has; -1 for none.
func _then_from(slot: int, i: int) -> int:
	var use: Dictionary = skills[slot]
	var then: Array = use.get("then", [])
	while i < then.size():
		if int(then[i].get("anim", -1)) > 0 and combat != null and combat.stats.recast_holds(int(use.power), use.recasts[i]):
			return i
		i += 1
	return -1


# After a use: the next one waits for its press, `wait` is put off till the last is done or its time (tRecastTimeoutSeconds) is out.
# HYPOTHESIS: the cooldown begins then; the record's further powers have none of their own.
func _then_waits(slot: int, wait: float) -> void:
	var at := _then_from(slot, int(skill_next[slot].i) + 1 if skill_next.has(slot) else 0) if float(skills[slot].get("recast_for", 0.0)) > 0.0 else -1
	if at < 0:
		skill_next.erase(slot)
		skill_waits[slot] = wait
		return
	skill_next[slot] = {"i": at, "left": float(skills[slot].recast_for), "wait": wait}
	skill_waits[slot] = 0.0


# The clip of a further use, made when it is first played.
func _then_clip(clip: String, use: Dictionary) -> String:
	var name := "%s_then%d" % [clip, int(use.power)]
	if (use.get("phased", {}) as Dictionary).is_empty() and player != null and player.has_animation_library("") and not player.has_animation(name) and not (use.get("clip", {}) as Dictionary).is_empty():
		var found := model.find_children("*", "Skeleton3D", true, false)
		if not found.is_empty():
			var anim: Animation = ClipAnim.build(use.clip, model, found[0])[0]
			anim.loop_mode = Animation.LOOP_NONE
			player.get_animation_library("").add_animation(name, anim)
	return name


func skill(slot := 0) -> bool:
	if skill_block(slot) != "":
		return false
	var use: Dictionary = bar_use(slot)
	use = use.duplicate()
	var clip := "skill" if slot == 0 else "skill%d" % slot
	var further := skill_next.has(slot)
	if further:
		clip = _then_clip(clip, use)
	var pays := skill_cost(slot)
	# a skill held down takes its cost by the second: here the seconds of its one swing (ours: a use is one swing)
	use["spent"] = minf(resource, float(pays.cost) + float(pays.get("second", 0.0)) * swing_time(use, clip))      # for the powers and runes that ask what he spends
	resource = maxf(0.0, resource - float(use.spent))
	var also := second_cost(slot)
	second = maxf(0.0, second - float(also.cost) - float(also.second) * swing_time(use, clip))
	var by_points: Array = use.get("by_points", []) if second_max > 0.0 else []
	var points := mini(int(second), by_points.size())
	if points > 0:
		use["points"] = points
		use["points_times"] = by_points[points - 1]
		second -= points
		print("hero: %s with %d points, its blow x%.2f" % [String(use.get("name", "")), points, float(use.points_times)])
	if second_max > 0.0 and second_kind.points:
		second = minf(second_max, second + HeroResource.points(use, int(second_kind.type)))
	attack(use, clip)
	var wait := float(use.get("cooldown", 0.0))
	var one := float(use.get("recharge", 0.0))
	if combat != null:
		var gives: Dictionary = HeroResource.gain(combat.stats, use, resource_type)
		give_resource(gives.use + gives.second * attacking)      # HYPOTHESIS: at its use; "per second" of the swing
		wait = HeroResource.wait(combat.stats, use, wait)
		one = HeroResource.wait(combat.stats, use, one)
	if int(use.get("charges", 0)) > 0 and one > 0.0 and not further:
		if not skill_charges.has(slot):
			skill_charges[slot] = [int(use.charges), one, one]
		skill_charges[slot][0] -= 1
		skill_charges[slot][2] = one
	_then_waits(slot, float(skill_next[slot].wait) if further else wait)
	if slot == 0:
		skill_wait = float(skill_waits[slot])
	return true


# How long the swing of `use` by `clip` takes, as attack() plays it.
func swing_time(use: Dictionary, clip: String) -> float:
	var length := NO_CLIP_TIME
	if _phased(use):
		length = 0.0
		for s in HeroMoves.steps(use.phased, combat.stats.mods):
			length += float(s.seconds)
	elif player != null:
		for c in [clip, "attack"]:
			if player.has_animation(c):
				length = player.get_animation(c).length
				break
	return length / (combat.stats.attack_speed(use) if combat != null else 1.0)


func attack(use := {}, clip := "attack", at := {}) -> bool:
	if not controlled or _kept_from(use) or ambient == null or attacking > 0.0 or evade_busy() or not _crossing.is_empty():
		return false
	evading = 0.0
	var goes := can_move or not _kept_from(use)
	if use.is_empty():
		use = basic_attack
		# ours: the weapon's plain attack fills the resource (above)
		if resource_max > 0.0:
			resource = minf(resource_max, resource + Rules.num("fight.resource_gain_basic", 10.0))
	_use = use
	if combat != null:
		combat.used(use)   # what his powers give for using a skill
	if in_form != null:      # (used() has put him in the skill's form)
		var there: Array = in_form.of(use, clip)
		use = there[0]
		clip = there[1]
		_use = use
	if "level" in ambient:
		ambient.level = level
	var reach := float(use.get("reach", 1.0)) + radius
	if at.is_empty() and _by_pad:
		at = _aimed(reach)
	var a: Dictionary = ambient.target_near(position, reach, combat.barred if combat != null else Callable())
	# the foe a click named, when it is in reach, rather than the nearest one
	if not at.is_empty() and ambient.harmable(at) and Reach.apart((at.node as Node3D).position, position) - float(at.radius) <= reach and not _barred(at):
		a = at
	var on_nobody: bool = use.get("harmless", false) and (use.get("lays", []) as Array).is_empty()      # a shout, a guard: for himself alone
	if on_nobody:
		a = {}
	elif a.is_empty() and bodies != null:
		# no actor in reach: a thing beside him that a blow destroys (ours)
		for b in bodies.near(position):
			if b.destroyable and _edge(b, position).z <= reach:
				a = bodies.wake(b)
				break
	var length := NO_CLIP_TIME
	var speed: float = combat.stats.attack_speed(use) if combat != null else 1.0   # what he wears hastens the swing
	_plan = {}
	_going = {}
	if _phased(use):
		return _attack_phased(use, clip, a, speed, goes)
	if player != null and not player.has_animation(clip):
		clip = "attack" if not on_nobody else ""   # ours: a power with no clip of its own in the sets held swings as the basic attack
	if player != null and player.has_animation(clip):
		length = player.get_animation(clip).length
		player.play(clip, ClipAnim.blend(player, clip, 0.08), speed)
		player.seek(0.0, true)
	attacking = length / speed
	_swing = {"t": 0.0, "speed": speed}
	if combat != null:
		combat.swings(use, [{"at": 0.0, "seconds": length, "effect": int(use.get("swing_effect", -1))}], speed)
	_drop_way()
	interact_with = null
	_hit_on = a
	# the hit lands at the clip's contact frame (combat.gd clip_timing: "hit_at", s); HIT_AT of
	# the clip only where the clip has none
	var hit_at := float(use.get("hit_at", -1.0))
	_hit_in = (hit_at if hit_at >= 0.0 else length * HIT_AT) / speed if not a.is_empty() else -1.0
	if not a.is_empty():
		var to: Vector3 = (a.node as Node3D).position - position
		if Vector2(to.x, to.y).length() > 1e-3:
			_face(Vector3(to.x, to.y, 0).normalized())
	return not a.is_empty()


# ---- a skill of several phases, or one that carries him (hero_moves.gd) ----
var move_to := Vector3.INF     # where a script or a check wants the next one to go (scene space), else as the player aims
var aloft := 0.0               # m over the ground a leap has him at now: his model alone (feet.gd)
var _plan := {}                # hero_moves.gd plan of the blow under way; {} for one of a single clip
var _going := {}               # {from, to, move, over} till he has come there

func _phased(use: Dictionary) -> bool:
	return combat != null and not (use.get("phased", {}) as Dictionary).is_empty()


func _attack_phased(use: Dictionary, clip: String, a: Dictionary, speed: float, goes := true) -> bool:
	var phased: Dictionary = use.phased
	var chain: Array = HeroMoves.steps(phased, combat.stats.mods)
	var move: Dictionary = use.get("move", {})
	var far := -1.0
	if goes and Rules.flag("fight.skills_move", true) and HeroMoves.carries(phased, chain, move):
		var one_clip: Dictionary = HeroMoves.plan(phased, chain, float(move.range))
		var over: bool = bool(move.over) or float(one_clip.jump) >= 0.0
		var want: Vector3 = HeroMoves.aim(self, move)
		var to: Vector3 = HeroMoves.end_of(self, want, move, over)
		far = Vector2(to.x - position.x, to.y - position.y).length()
		if Vector2(want.x - position.x, want.y - position.y).length() > 0.05:
			_face(Vector3(want.x - position.x, want.y - position.y, 0).normalized())
		_going = {"from": position, "to": to, "move": move, "over": over}
		print("hero: %s carries him %.1f m of %.1f, from %s to %s" % [String(use.get("name", "")), far, float(move.range), position.snapped(Vector3.ONE * 0.1), to.snapped(Vector3.ONE * 0.1)])
	elif not a.is_empty():
		var to_foe: Vector3 = (a.node as Node3D).position - position
		if Vector2(to_foe.x, to_foe.y).length() > 1e-3:
			_face(Vector3(to_foe.x, to_foe.y, 0).normalized())
	move_to = Vector3.INF
	_plan = HeroMoves.plan(phased, chain, far)
	_plan["phased"] = phased
	_plan["clip"] = "%s_of%d" % [clip, int(use.get("power", 0))]
	_plan["next"] = 0
	_plan["from"] = position
	_plan["struck"] = far >= 0.0      # its blow is for whom he comes to
	_plan["over"] = bool(_going.get("over", false))
	_clips_of(phased, _plan.clip)
	combat.swings(use, (_plan.steps as Array).map(func(s): return {"at": s.at, "seconds": s.seconds, "effect": int(phased.clips[int(s.permutation)].get("effect", -1))}), speed)
	attacking = float(_plan.length) / speed
	_swing = {"t": 0.0, "speed": speed}
	_drop_way()
	interact_with = null
	_hit_on = a
	var hit := float(_plan.hit) if float(_plan.hit) >= 0.0 else float(_plan.length) * HIT_AT
	_hit_in = hit / speed if not a.is_empty() or far >= 0.0 else -1.0
	_plan_step()
	return not a.is_empty() or far >= 0.0


# The clips of its phases, "<slot>_of<power>_<permutation>", made when they are first played; those of another power in
# that slot go.
func _clips_of(phased: Dictionary, clip: String) -> void:
	if player == null or not player.has_animation_library("") or player.has_animation("%s_%d" % [clip, int((phased.clips as Dictionary).keys()[0])]):
		return
	var found := model.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		return
	var lib := player.get_animation_library("")
	var slot := clip.get_slice("_of", 0) + "_of"
	_drop_clips(Array(lib.get_animation_list()).filter(func(k): return String(k).begins_with(slot)))
	for i in phased.clips:
		var anim: Animation = ClipAnim.build(phased.clips[i].clip, model, found[0])[0]
		anim.loop_mode = Animation.LOOP_NONE
		lib.add_animation("%s_%d" % [clip, int(i)], anim)


# What sounds in a clip of his phases, for clip_sound.gd: {"events", "tables"}, {} for any other clip.
func phase_sounds(clip: String) -> Dictionary:
	if in_form != null and not in_form.sounds(clip).is_empty():
		return in_form.sounds(clip)
	if _plan.is_empty() or not clip.begins_with(String(_plan.clip) + "_"):
		return {}
	var k: Dictionary = (_plan.phased.clips as Dictionary).get(int(clip.get_slice("_", clip.get_slice_count("_") - 1)), {})
	return {} if k.is_empty() else {"events": k.sounds, "tables": _plan.phased.tables}


# The phase whose time has come is played, and he is put where his going has him.
func _plan_step() -> void:
	var t := float(_swing.t) * float(_swing.speed)
	while int(_plan.next) < (_plan.steps as Array).size() and t >= float(_plan.steps[int(_plan.next)].at) - 1e-4:
		var s: Dictionary = _plan.steps[int(_plan.next)]
		var k := "%s_%d" % [_plan.clip, int(s.permutation)]
		_plan.next = int(_plan.next) + 1
		if player != null and player.has_animation(k):
			player.get_animation(k).loop_mode = Animation.LOOP_LINEAR if s.loop else Animation.LOOP_NONE
			player.play(k, ClipAnim.blend(player, k, 0.05), float(_swing.speed))
			player.seek(0.0, true)
	if _going.is_empty():
		return
	var at: Array = HeroMoves.place(_plan.phased, _plan, t)
	var part := clampf(float(at[0]) / maxf(0.01, float(_plan.far)), 0.0, 1.0)
	aloft = float(at[1])
	if t >= float(_plan.there):
		position = _going.to
		_go_ends()
		return
	var p: Vector3 = (_going.from as Vector3).lerp(_going.to, part)
	if not bool(_going.over):
		var f = storage.nav_floor(Vector3(p.x, p.y, position.z + 0.25), 0)
		if f != null and absf((f as Vector3).z - position.z) <= CLIMB:
			p.z = (f as Vector3).z
	position = p


func _go_ends() -> void:
	_going = {}
	aloft = 0.0


# What holds or fells him breaks his going off, but for one that is not to be broken off (bCannotBeInterruptedDuring) or has
# him over what lies between: that one brings him to its end at once when he falls.
func _go_broken() -> bool:
	if not _going.is_empty():
		if not down and (bool(_going.move.held) or bool(_going.over)):
			return false
		if bool(_going.over):
			position = _going.to if aloft > 0.0 or position.distance_to(_going.from) > 0.01 else _going.from
	_go_ends()
	_plan = {}
	return true


func _attack_tick(dt: float) -> void:
	if not _plan.is_empty():
		_swing.t += dt
		_plan_step()
		_swing.t -= dt
	if _hit_in >= 0.0:
		_hit_in -= dt
		if _hit_in < 0.0 and not _plan.is_empty() and bool(_plan.get("struck", false)):
			_hit_on = HeroMoves.struck(self, _plan.from, bool(_plan.over))
		if _hit_in < 0.0 and not _hit_on.is_empty():
			if ambient.stats == null:
				ambient.stats = ambient.Stats.new(storage)
			if combat != null:
				combat.strike(_hit_on, _use, level)
			else:
				ambient.hurt(_hit_on, float(_use.get("scalar", 1.0)) * ambient.stats.weapon_damage(level), int(_use.get("damage_type", 0)))
	_swing.t += dt
	attacking -= dt
	# OURS: one of several phases, or that carries him, ends at its last clip's "recover" mark when more is asked of him (as the
	# evade does): a leap's clip goes on for 2.4 s after he has come down
	if not _plan.is_empty() and (bool(_plan.struck) or (_plan.steps as Array).size() > 1) and _going.is_empty() and _hit_in < 0.0 and float(_plan.recover) > 0.0 and float(_swing.t) * float(_swing.speed) >= float(_plan.recover) \
			and (_keys_way() != Vector2.ZERO or path_i < path.size() or attack_target != null or hold_attack):
		attacking = 0.0
	if attacking <= 0.0:
		attacking = 0.0
		_go_ends()
		_plan = {}
		moving = false
		_play("idle")


# March along the ray in 0.5 m steps; the first point at or below the floor of its column.
func _ground_hit(o: Vector3, d: Vector3):
	var hits := _ground_hits(o, d)
	return hits[0] if not hits.is_empty() else null


# Every floor the ray passes down through, nearest first.
func _ground_hits(o: Vector3, d: Vector3) -> Array:
	var out := []
	var last_z := INF
	for i in 800:
		var p := o + d * (0.5 * i)
		var f = storage.nav_floor(p, 0)
		if f != null and p.z <= (f as Vector3).z + 0.25 and p.z >= (f as Vector3).z - 0.5 and absf((f as Vector3).z - last_z) > 1.0:
			out.append(f)
			last_z = (f as Vector3).z
			if out.size() >= 4:
				break
	return out


# A target whose ground is not read yet (scenes.gd reads the world by chunks as the hero nears
# them): the hero goes towards it as far as the walk grid reaches, and the way is asked for again
# each time the walk grid is another (grid_changed), until the grid holds the target. FAR_STEP ours.
const FAR_STEP := 8.0
var chunks = null                 # the scene viewer (scenes.gd), when the world comes by chunks
var far_target := Vector3.INF     # the target still out of the grid
var far_ahead := Vector3.INF      # where the way to it leaves the grid (INF: not known)


func _on_grid_changed() -> void:
	if far_target != Vector3.INF:
		go_to(far_target, true)


const Pool = preload("res://viewer/pool.gd")
const Reach = preload("res://viewer/reach.gd")
const FarWay = preload("res://viewer/far_way.gd")
var _far_way := FarWay.new()

# The place in the grid that lies farthest along the way the world's map shows (far_way.gd), or farthest straight
# towards the target where the map shows none; null when there is none, false while the way is being looked for or the scene ahead is read.
func _far_place(target: Vector3):
	if _far_way.to != target or _far_way.ready and not _far_way.route.is_empty() and _far_way.near(Vector2(position.x, position.y)) < 0:
		if not _far_way.found.is_connected(_on_grid_changed):
			_far_way.found.connect(_on_grid_changed)
		_far_way.ask(get_node("/root/Game"), self, chunks.world_chunks, position, target)
	if not _far_way.ready:
		return false
	var i: int = _far_way.near(Vector2(position.x, position.y))
	var best = null
	far_ahead = Vector3.INF
	# the map knows no heights: each place is looked for at the height of the one before it, so that a way up a slope is not
	# taken for the floor beneath it (the ramp to the Temple of Courage, quest 1933088: 27 m, and rock at 20 m under it)
	var high := position.z
	var from := i
	while i >= 0 and i < _far_way.route.size():
		var p := Vector3(_far_way.route[i].x, _far_way.route[i].y, high)
		if chunks.chunk_missing_at(p):
			far_ahead = p
			break
		var f = storage.nav_floor(p, 3)
		if f != null:
			high = f.z
			if (i - from) % 4 == 0:
				best = f
		i += 1
	if best != null and Vector2(best.x, best.y).distance_to(Vector2(position.x, position.y)) > 1.0:
		return best
	if far_ahead != Vector3.INF:
		return false      # at the edge of what stands, and the way goes on: he waits for the scene ahead (asked again with its grid)
	var d := target - position
	var n := int(d.length() / FAR_STEP)
	for k in range(n, 0, -1):
		var f = storage.nav_floor(position + d * (float(k) / float(n + 1)) + Vector3(0, 0, 0.25), 8)
		if f != null:
			return f
	return null


# `far`: the target is known to lie in the world in play (the quest's callback names its world), so
# one whose chunk does not stand yet is walked towards; any other without a way ends the walk at once.
func go_to(target: Vector3, far := false) -> void:
	if _asks:
		_go_to(target, far)      # (from within one)
		return
	var t0 := Time.get_ticks_usec()
	_asks = true
	_go_to(target, far)
	_asks = false
	Game.part("the hero's way", t0)


var _asks := false

func _go_to(target: Vector3, far: bool) -> void:
	far_target = Vector3.INF
	_rounds = 0
	if far and chunks != null and chunks.chunk_missing_at(target):
		far_target = target
		var f = _far_place(target)
		if f is bool:
			return   # asked again when the way is there (_on_grid_changed)
		if f == null:
			_drop_way()
			print("hero: the target %s lies in a chunk not read yet; no ground towards it" % target)
			return
		# One search: when that place cannot be reached, the way to the reached one nearest to it. A
		# search for every k that failed went over all the open ground each time: 3 to 5 s a call.
		_ask_way({"targets": [f], "far": true, "near_by": position.distance_to(f), "to": target})
		return
	# The target itself may be where no one walks: a person stands on a stage or behind a counter
	# (Nevesk's Vani and Oswen by the stocks, 0.8 m over the square), and the game's hero talks from
	# where he can stand, within the NPC's interact distance: the search that finds the target
	# closed gives the way to the nearest place by it.
	_ask_way({"targets": [_with_floor(target)], "near_by": _as_near(target), "to": target, "round": far})


# A target over ground where nobody stands (the middle of a trigger of 18 m that the minimap leaves out: 762025:15 in
# Caldeum's palace) has no way to it at all: the standing place nearest to it, up to 20 m off (ours).
const Barriers = preload("res://viewer/quest_barriers.gd")
func _with_floor(target: Vector3) -> Vector3:
	if storage == null or not storage.has_method("nav_stand") or not Rules.flag("play.go_as_near", true) \
			or position.distance_to(target) < GOAL_REACH:
		return target
	return Barriers.floor_by(storage, target)


# The ground that stands leads only to a place some way off a quest's target (the ledge over a hollow, its way in behind a
# scene not read yet: 521681, phase 25): the world's map tells the way round, as to a target far off. OURS (rule
# play.round_from: from how many metres off). False: the map knows none either, or it was tried on this very grid.
var _no_round := {}
func _go_round(target: Vector3) -> bool:
	if chunks == null or (chunks.world_chunks as Array).is_empty() \
			or not _no_round.is_empty() and _no_round.grid == _grid_no() and (_no_round.to as Vector3).distance_to(target) < 1.0:
		return false
	var f = _far_place(target)
	if f == null or f is Vector3 and _far_way.route.is_empty():
		_no_round = {"to": target, "grid": _grid_no()}
		return false
	far_target = target
	if f is bool:
		_drop_way()      # asked again when the way is there, or the scene ahead (_on_grid_changed)
	else:
		_ask_way({"targets": [f], "far": true, "round": true, "near_by": position.distance_to(f), "to": target})
	return true


# How far from a target that nothing leads to he may still be brought: OURS, anywhere nearer to it than he stands
# (rule play.go_as_near), else GOAL_REACH.
func _as_near(target: Vector3) -> float:
	return maxf(GOAL_REACH, position.distance_to(target)) if Rules.flag("play.go_as_near", true) else GOAL_REACH


# The last target no way was found to, kept so that a chase does not look for the same again and again: till it has
# moved, or he has, by 1 m (ours), or the walk grid is another.
var _shut := {}
func _closed(to: Vector3) -> bool:
	return not _shut.is_empty() and _shut.grid == _grid_no() and (_shut.to as Vector3).distance_to(to) < 1.0 \
		and (_shut.from as Vector3).distance_to(position) < 1.0


func _grid_no() -> int:
	return int(storage.nav_version()) if storage != null and storage.has_method("nav_version") else 0


# ---- the way, found beside the play ----
# A far way is looked for on another thread (hero_way.gd). Till it is there he walks on the way he has, when that
# leads to the same place, else straight towards the target as far as the ground lets him (a few metres at most);
# then he takes the way up from where he has come to. A way asked for later, keys, a blow and all else that ends
# the walk make the one asked for before void. All of it ours, and the rules "play.way_beside_from" (a nearer
# target's way is found at once, as before) and "play.way_run_on".
const HeroWay = preload("res://viewer/hero_way.gd")

# ---- the ways crossed by a deed of one's own (traversal.gd) ----
# His way may go over one (a heap to crawl under, a cliff to climb): there he goes along it by himself. One is used by a
# click on its place or the pad's lower button too, as a door is. Till he is through, he does nothing else.
const Traversal = preload("res://viewer/traversal.gd")
var _over := []              # those of the path: nav_search's "crossings"
var _crossing := {}          # the one under way (traversal.gd begin)
var _crossing_then := false  # his path goes on behind it
var _crossing_next = null    # the way asked for meanwhile: found from its end


func _cross(c: Dictionary, on_way := false) -> void:
	if ambient == null or ambient.traversal == null:
		return
	_crossing = ambient.traversal.begin(c, self, player, model, ambient.traversal.hero_actor)
	_crossing_then = on_way
	moving = true


# True while he is on one.
func _crossing_tick(dt: float) -> bool:
	if _crossing.is_empty():
		return false
	if ambient == null or ambient.traversal == null:
		_crossing = {}
		return false
	if down:
		position = _crossing.of.to   # he does not lie on a wall: at its end
		_crossing = {}
		return false
	var put: bool = position.distance_to(_crossing.last) > 0.01
	if ambient.traversal.step(_crossing, self, dt, _face):
		if not put:
			position = _crossing.of.to
			# he was sent to the one that leads back from here, and came to it over this one: he is where he was sent
			if interact_with != null and interact_with.has("traversal") and Traversal.back(_crossing.of, interact_with.traversal):
				interact_with = null
		_crossing = {}
		moving = false
		_play("idle")
		if _crossing_next != null:
			var q: Dictionary = _crossing_next
			_crossing_next = null
			_ask_way(q)
		elif _crossing_then and not put:
			path_i += 1
			if path_i >= path.size():
				arrived.emit()
		else:
			_drop_way()
	_follow()
	return true
const WAYS_AT_ONCE := 2      # ours: searches under way together; of those asked for meanwhile the last one waits
var _way_no := 0             # the way asked for last; a found one of another number is void
var _way_waits := false      # it is not found yet
var _way_to := Vector3.INF   # where the way he has, or waits for, leads
var _way_jobs := []          # [{task, q, out}]
var _way_next = null


func _drop_way() -> void:
	path = PackedVector3Array()
	_over = []
	_way_no += 1
	_way_waits = false
	_way_next = null


func _ask_way(q: Dictionary) -> void:
	if not _crossing.is_empty():
		_crossing_next = q
		return
	# a chase asks again every fight.chase_repath s: the search under way for about the same place goes on, else
	# one that takes longer than that would never be used
	if _way_waits and attack_target != null and not q.get("far", false) and _way_to.distance_to(q.to) < GOAL_REACH:
		return
	_way_no += 1
	_way_next = null
	q["no"] = _way_no
	q["from"] = position
	# over traversals too, but not after a foe
	q["over"] = attack_target == null and Traversal.on(storage)
	var to: Vector3 = q.to
	var beside: bool = HeroWay.beside(storage) and is_inside_tree() \
		and (q.get("far", false) or position.distance_to(to) >= Rules.num("play.way_beside_from", 20.0))
	var same: bool = (path_i < path.size() or _way_waits) and _way_to.distance_to(to) < GOAL_REACH
	_way_to = to
	_way_waits = beside
	if not beside:
		# a near one at once, but no longer than so many places take: past that it is looked for beside the play too
		var held: bool = HeroWay.beside(storage) and is_inside_tree()
		q["most"] = int(Rules.num("play.way_places", 1000)) if held else 0
		q["until"] = Time.get_ticks_usec() + int(Rules.num("play.way_ms", 5.0) * 1000.0) if held else 0
		var r := HeroWay.find(storage, q)
		q.erase("most")
		q.erase("until")
		if not r.get("cut", false):
			_take_way(r, q)
			return
		_way_waits = true
	if not same:
		var ahead := Vector3(to.x - position.x, to.y - position.y, 0).limit_length(Rules.num("play.way_run_on", 6.0))
		path = storage.nav_straight(position, position + ahead)
		path_i = 1
		_over = []
	_start_way(q)


func _start_way(q: Dictionary) -> void:
	if _way_jobs.size() >= WAYS_AT_ONCE:
		_way_next = q
		return
	var grid = storage
	var finder = HeroWay
	var out := []
	_way_jobs.append({"q": q, "out": out, "task": Pool.add(func(): out.append(finder.find(grid, q)), "the hero's way")})


# Every frame: a way that was found is taken, unless another was asked for since.
func _way_tick() -> void:
	for i in range(_way_jobs.size() - 1, -1, -1):
		var job: Dictionary = _way_jobs[i]
		if job.task >= 0:
			if not Pool.ended(job.task):
				continue
			Pool.take(job.task)
		_way_jobs.remove_at(i)
		if _way_waits and job.q.no == _way_no and not (job.out as Array).is_empty():
			_way_waits = false
			_take_way(job.out[0], job.q)
	if _way_next != null and _way_jobs.size() < WAYS_AT_ONCE:
		var q: Dictionary = _way_next
		_way_next = null
		_start_way(q)


# The searches under way end before he leaves the tree (a cutscene takes him onto its stage, the world is let
# go); what they found is taken when he is back.
func _exit_tree() -> void:
	for job in _way_jobs:
		if job.task >= 0:
			Pool.take(job.task)
			job.task = -1


func _take_way(r: Dictionary, q: Dictionary) -> void:
	var found: PackedVector3Array = r.path
	if found.size() >= 2 and position.distance_to(q.from) > 0.05:
		var t0 := Time.get_ticks_usec()
		var on := HeroWay.join(storage, position, found, position.distance_to(q.from) * 2.0 + 3.0,
			int(Rules.num("play.way_places", 1000)) if HeroWay.beside(storage) else 0)
		if on.size() < 2:
			print("hero: the way found cannot be taken up from %s; looked for anew" % position.snapped(Vector3.ONE * 0.1))
			q["from"] = position
			if HeroWay.beside(storage) and is_inside_tree():      # beside the play again; he stands till it is there
				path = PackedVector3Array()
				_over = []
				_way_waits = true
				_start_way(q)
				return
			r = HeroWay.find(storage, q)
			on = r.path
		found = on
		if Time.get_ticks_usec() - t0 > 5000:
			print("slow: hero: the way taken up, %.0f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
	if q.get("far", false) and not r.get("reached", true) and _far_way.ready and _far_way.to == q.to:
		var there: Vector3 = q.targets[0]
		var end: Vector3 = found[-1] if not found.is_empty() else position
		if _far_way.shut_gap(Vector2(position.x, position.y), Vector2(there.x, there.y), Vector2(end.x, end.y)):
			go_to(q.to, true)
			return
	if q.get("round", false):
		if q.get("far", false):
			if far_ahead == Vector3.INF:   # the whole way stands, and he does not come there: as near as he can
				_no_round = {"to": q.to, "grid": _grid_no()}
				go_to(q.to, true)
				return
		elif (not r.get("reached", true) or found.is_empty()) and (found[-1] if not found.is_empty() else position).distance_to(q.to) > Rules.num("play.round_from", 5.0) and _go_round(q.to):
			# (no point at all: nowhere that stands is nearer to it than he is, 535877, phase 153)
			print("hero: what stands leads only to %.1f m from %s; the world's map is asked for the way round" % [(found[-1] if not found.is_empty() else position).distance_to(q.to), q.to])
			return
	path = found
	path_i = 1
	_over = r.get("crossings", [])
	if q.get("far", false):
		print("hero: the target %s lies in a chunk not read yet; %d points towards it, for %s%s" % [q.to, path.size(), (q.targets[0] as Vector3).snapped(Vector3.ONE * 0.1),
			"" if r.get("reached", true) else ", but only to %s" % (path[-1] if not path.is_empty() else position)])
		return
	var target: Vector3 = r.target
	_way_to = target
	if r.has("aside"):
		print("hero: no path from where he stands; going from %.1f m aside" % r.aside)
	if path.size() >= 2 and not r.reached:
		print("hero: no way onto the target itself; going to %.1f m from it" % path[-1].distance_to(target))
	print("hero: path to %s, %d points%s" % [target, path.size(), (" (" + str(r.error) + ")") if path.is_empty() else ""])
	if OS.get_cmdline_user_args().has("--path-check"):
		_path_check()
	if path.size() < 2:
		_shut = {"to": target, "from": position, "grid": _grid_no()}
		# no way there (another world, no floor): the walk ends at once
		path = PackedVector3Array()
		arrived.emit.call_deferred()


# For _path_check: whether the segment a -> b, lifted 0.5 m and 1.2 m (the hero's knees and
# chest), passes through the mesh's triangles.
func _crosses_faces(mi: MeshInstance3D, inv: Transform3D, a: Vector3, b: Vector3) -> bool:
	var xf := inv * mi.global_transform
	var f := mi.mesh.get_faces()
	for lift in [0.5, 1.2]:
		var p := a + Vector3(0, 0, lift)
		var q := b + Vector3(0, 0, lift)
		for i in range(0, f.size(), 3):
			if Geometry3D.segment_intersects_triangle(p, q, xf * f[i], xf * f[i + 1], xf * f[i + 2]) != null:
				return true
	return false


# For checks (--path-check): the drawn models whose bounds the path goes through, at the hero's
# waist (0.3 to 1.5 m over the path), by name.
func _path_check() -> void:
	var w: Node3D = get_parent()
	var inv := w.global_transform.affine_inverse()
	var hits := {}
	for n in w.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if not mi.visible or mi.mesh == null or model.is_ancestor_of(mi):
			continue
		var box: AABB = (inv * mi.global_transform) * mi.get_aabb()
		if box.size.x > 30.0 or box.size.y > 30.0:
			continue   # terrain and large shells
		for i in path.size() - 1:
			var a := path[i]
			var b := path[i + 1]
			var steps := int(ceil(a.distance_to(b) / 0.25)) + 1
			var hit := false
			for k in steps + 1:
				var q := a.lerp(b, float(k) / steps)
				if box.has_point(q + Vector3(0, 0, 0.3)) or box.has_point(q + Vector3(0, 0, 1.5)):
					hit = true
					break
			if hit and not _crosses_faces(mi, inv, a, b):
				hit = false
			if hit:
				var nm := String(mi.get_parent().name) + "/" + String(mi.name)
				hits[nm] = box.get_center().snapped(Vector3.ONE * 0.1)
				break
	print("hero: path goes through %d models (their triangles at knee or chest height)" % hits.size())
	for k in hits:
		print("hero:   %s at %s" % [k, hits[k]])


func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_work(dt)
	Steps.part("the hero", t0)


func _work(dt: float) -> void:
	if not _way_jobs.is_empty():
		_way_tick()
	skill_wait = maxf(0.0, skill_wait - dt)
	for sl in skill_next.keys():
		skill_next[sl].left -= dt
		if float(skill_next[sl].left) <= 0.0:      # not used: the skill begins anew after its cooldown
			skill_waits[sl] = float(skill_next[sl].wait)
			skill_next.erase(sl)
	for sl in skill_waits:
		skill_waits[sl] = maxf(0.0, float(skill_waits[sl]) - dt * _cooling(sl))
	for sl in skill_charges.keys():
		_charge(sl, dt * _cooling(sl))
		if skill_charges.has(sl) and int(skill_charges[sl][0]) <= 0:
			skill_waits[sl] = maxf(float(skill_waits.get(sl, 0.0)), float(skill_charges[sl][1]))      # what the bar shows
	if resource_metre > 0.0 and _walked_from.is_finite():
		var metres := _walked_from.distance_to(position)
		if metres <= speed * dt * 3.0 + 0.1:       # no more than walking makes: not a way through a portal
			give_resource(metres * resource_metre)
	_walked_from = position
	if resource_max > 0.0 and not down:
		give_resource((resource_regen if combat != null else Rules.num("fight.resource_regen", 0.0)) * dt)
	if second_max > 0.0 and not down:
		second = clampf(second + second_regen * dt, 0.0, second_max)
	_kept_press(dt)
	if attacking > 0.0 or down or not can_move:
		holding = {}
	if _crossing_tick(dt):
		return
	if _evade_process(dt):
		return
	if down:
		if not _plan.is_empty():
			_go_broken()
			attacking = 0.0
			_hit_in = -1.0
		_follow()
		return
	if not can_act and attacking > 0.0 and _kept_from(_use) and (_plan.is_empty() or _go_broken()):      # his blow is broken off
		attacking = 0.0
		_hit_in = -1.0
		_play("idle")
	if attacking > 0.0:
		_attack_tick(dt)
		_follow()
		return
	if not can_move:
		_drop_way()
		if moving:
			moving = false
			_play("idle")
		if can_act:
			_strike_if_near()
		_follow()
		return
	var dir := _keys_way()
	var stepped := false
	# A door is operated by the player (DoorGizmoData.fGizmoPlayerOperable): a click on it sends the
	# hero there (click, _use_if_near); it no longer opens because he came near. A hero that walks by
	# himself uses the doors that stop him (_path_step).
	_use_if_near()
	_hold_on(dt, dir != Vector2.ZERO)
	_strike_if_near(dt)
	_pad_repeat()
	if dir != Vector2.ZERO:
		interact_with = null
		attack_target = null
		_drop_way()  # keys take over from a click
		stepped = _key_step(dir.normalized(), dt)
	elif path_i < path.size():
		stepped = _path_step(dt)
		if path_i >= path.size() and far_target == Vector3.INF and not _way_waits:   # a far target: not there yet
			arrived.emit()
	# standing, he steps out of a body that came to him (a person walking by)
	if not stepped and ambient != null:
		var q := _out_of_bodies(position)
		if q.distance_to(position) > 1e-3:
			q = position + (q - position) * minf(1.0, dt * 8.0)
			var fq = storage.nav_floor(q + Vector3(0, 0, 0.25), 0)
			if fq != null and absf((fq as Vector3).z - position.z) <= CLIMB:
				position = Vector3(q.x, q.y, (fq as Vector3).z)
	if stepped != moving:
		moving = stepped
		_play("run" if moving else "idle")
	_follow()


# The way the keys held down or the stick ask for (x right, y forward); _push: how fast, 0 to only turn.
var _push := 1.0
func _keys_way() -> Vector2:
	_push = 1.0
	if held != Vector2.ZERO or not controlled:
		return held
	var w := Controls.way()
	if w.way != Vector2.ZERO and w.pad and not evade_wanted():
		return Vector2.ZERO       # the stick is the open window's
	_push = float(w.speed)
	return w.way


# Keys: the camera's forward and right flattened onto the ground (scene space).
func _by_camera(dir: Vector2) -> Vector3:
	var cam: Camera3D = camera
	var fwd := up.basis.inverse() * -cam.global_transform.basis.z
	var right := up.basis.inverse() * cam.global_transform.basis.x
	fwd = Vector3(fwd.x, fwd.y, 0).normalized()
	right = Vector3(right.x, right.y, 0).normalized()
	return (right * dir.x + fwd * dir.y).normalized()


func _key_step(dir: Vector2, dt: float) -> bool:
	if _push <= 0.0:
		_face(_by_camera(dir))
		return false
	var went := _slide(_by_camera(dir) * speed * pace * _push * (1.0 + (_haste if _haste_for > 0.0 else 0.0)) * dt)
	if went == Vector3.ZERO:
		return false
	_face(went)
	return true


# One step over the floor: straight on, else along x or y alone. The step taken, ZERO when there is none.
func _slide(move: Vector3) -> Vector3:
	for m: Vector3 in [move, Vector3(move.x, 0, 0), Vector3(0, move.y, 0)]:
		if m.length() < 1e-4:
			continue
		var aim := _out_of_bodies(position + m)
		if Vector2(aim.x - position.x, aim.y - position.y).length() < 1e-3:
			continue
		var f = storage.nav_floor(aim + Vector3(0, 0, 0.25), 0)
		if f != null and absf((f as Vector3).z - position.z) <= CLIMB and (absf((f as Vector3).z - position.z) < LEVEL_STEP or _grid_allows(Vector3(aim.x, aim.y, (f as Vector3).z))):
			position = Vector3(aim.x, aim.y, (f as Vector3).z)
			return m
	return Vector3.ZERO


# Keys: a step that rises or falls (LEVEL_STEP m or more: the grid's levels are 0.5 m apart) must be
# one the path grid allows, as a click's way is: the top of a bench or a table is a floor in its
# column too, and only the grid knows there is no way up there. Flat steps are not asked about.
# Ours: the answer kept ASK_AGAIN ms per pair of cells; a way counts when it is no longer than
# three times the straight line plus 1.5 m; where he stands in a pocket of the grid (no way to
# any side at all) the old rule holds, so that he is never held there.
const LEVEL_STEP := 0.25
const ASK_AGAIN := 2000
const STEP_PLACES := 1000     # ours
var _step_ok := {}
func _grid_allows(to: Vector3) -> bool:
	var key := "%d:%d:%d>%d:%d:%d" % [roundi(position.x * 2), roundi(position.y * 2), roundi(position.z * 2), roundi(to.x * 2), roundi(to.y * 2), roundi(to.z * 2)]
	var now := Time.get_ticks_msec()
	if _step_ok.has(key) and now - int(_step_ok[key][1]) < ASK_AGAIN:
		return _step_ok[key][0]
	if _step_ok.size() > 200:
		_step_ok.clear()
	var ok := _short_way(position, to)
	if not ok:
		var out := false
		for i in 4:
			var q := position + Vector3(cos(TAU * i / 4.0), sin(TAU * i / 4.0), 0)
			var f = storage.nav_floor(q + Vector3(0, 0, 0.25), 0)
			if f != null and absf((f as Vector3).z - position.z) < LEVEL_STEP and _short_way(position, f as Vector3):
				out = true
				break
		ok = not out
	_step_ok[key] = [ok, now]
	return ok


func _short_way(a: Vector3, b: Vector3) -> bool:
	# so short a way is found among few places; without an end a step to where no way leads sent the search over all the ground
	var p: PackedVector3Array = HeroWay.search(storage, a, b, 0.0, false, STEP_PLACES).path
	if p.size() < 2:
		return false
	var l := 0.0
	for i in range(1, p.size()):
		l += p[i].distance_to(p[i - 1])
	return l <= a.distance_to(b) * 3.0 + 1.5


# `p` moved out of every actor's body it is in (scene space, round the actors' up axis).
func _out_of_bodies(p: Vector3) -> Vector3:
	if ambient == null:
		return p
	for i in 2:   # twice: a push out of one body may end in another
		for a in _actors_by(p, radius):
			if float(a.radius) <= 0.0 or not (a.node as Node3D).visible:
				continue   # felled, broken or bodiless; hidden by its condition (G8)
			if absf(p.x - (a.node as Node3D).position.x) > float(a.radius) + radius or not held_by(a):
				continue
			var o: Vector3 = (a.node as Node3D).position
			var reach: float = float(a.radius) + radius
			var d := Vector2(p.x - o.x, p.y - o.y)
			var l := d.length()
			if l >= reach or absf(p.z - o.z) > 2.0:
				continue
			if (evading > 0.0 or not _going.is_empty()) and _passed(a):
				continue
			if l < 1e-3:
				d = Vector2(position.x - o.x, position.y - o.y)
				l = maxf(d.length(), 1e-3)
			if a.has("box"):   # within the circle round it: by the box itself (a thing bodies.gd handed over)
				p = _out_of_one(a, p)
				continue
			# out, and a little to the side, so that an actor standing right on the way is walked round
			var out := (d / l + Vector2(-d.y, d.x) / l * 0.35).normalized() * (reach - l)
			p += Vector3(out.x, out.y, 0)
		if bodies != null:
			var t := Time.get_ticks_usec()
			for b in bodies.near(p):
				if _edge(b, p).z < radius and held_by(b):
					p = _out_of_one(b, p)
			bodies.spent += Time.get_ticks_usec() - t
	return p


# The same push out of one body by its own outline (_edge).
func _out_of_one(a: Dictionary, p: Vector3) -> Vector3:
	var e := _edge(a, p)
	if e.z >= radius:
		return p
	var out := (Vector2(e.x, e.y) + Vector2(-e.y, e.x) * 0.35).normalized() * (radius - e.z)
	return p + Vector3(out.x, out.y, 0)


# The actors whose bodies may come within `r` of `p`, in their order. An evade is made of steps of 0.2 m, each asks up to six
# times who is in the way, and every actor of Caldeum was gone through each time.
const WIDEST := 2.0        # near.gd WIDE: a wider one is among them wherever it stands
func _actors_by(p: Vector3, r: float) -> Array:
	return ambient.near(p, r + WIDEST) if ambient.has_method("near") else ambient.actors


# The actor whose body holds `p`, or null.
func _body_at(p: Vector3, slack: float, but = null):
	if ambient == null:
		return null
	for a in _actors_by(p, radius + slack):
		if float(a.radius) <= 0.0 or not (a.node as Node3D).visible or is_same(a, but):
			continue
		var o: Vector3 = (a.node as Node3D).position
		if Vector2(p.x - o.x, p.y - o.y).length() < float(a.radius) + radius + slack and absf(p.z - o.z) <= 2.0 \
				and (not a.has("box") or _edge(a, p).z < radius + slack) and held_by(a):
			return a
	if bodies != null:
		var t := Time.get_ticks_usec()
		var found = null
		for b in bodies.near(p):
			if _edge(b, p).z < radius + slack and held_by(b):
				found = b
				break
		bodies.spent += Time.get_ticks_usec() - t
		return found
	return null


# Round an actor's body that stands on the way (the walk grid holds no actors: they move, open and
# break): along its edge, the shorter side first, to the first point of the path
# that lies in no body, and on from there. Every ROUND_STEP m there must be a floor he can step to
# and no other body; false when neither side has that. Ours: the numbers.
const ROUND_STEP := 0.25
var _rounds := 0            # bodies walked round on this path (play.walk_round_most: two that send him to and fro)
var _round_asked := false
var _stops := {}            # a thing that breaks (its node's instance id) -> how often the hero stopped at it
func _walk_round(a: Dictionary) -> bool:
	if _rounds >= Rules.whole("play.walk_round_most", 8):
		return false
	var gap := Rules.num("play.walk_round_gap", 0.15)
	var o := _middle(a)
	var keep := radius + gap
	var j := path_i
	while j < path.size():
		if not Traversal.ahead(_over, path, j).is_empty():
			return false   # no way round into the middle of a traversal
		if _body_at(path[j], gap) == null and (j + 1 >= path.size() or not _passes(a, path[j], path[j + 1])):
			break
		j += 1
	if j >= path.size():
		return false   # the way ends in a body: he goes up to it
	var from := atan2(position.y - o.y, position.x - o.x)
	var turn := wrapf(atan2(path[j].y - o.y, path[j].x - o.x) - from, -PI, PI)
	for sweep: float in [turn, turn - TAU if turn > 0.0 else turn + TAU]:
		var spots := []
		var n := maxi(1, ceili(absf(sweep) * (float(a.radius) + keep) / ROUND_STEP))
		for i in range(1, n + 1):
			var ang := from + sweep * i / n
			var dir := Vector3(cos(ang), sin(ang), 0)
			var at_edge := o + dir * _reach_of(a, o, dir, keep)
			# at a box's corner the edge runs away from the angle: no two spots further apart than ROUND_STEP
			var last: Vector2 = spots[-1] if not spots.is_empty() else Vector2(position.x, position.y)
			var next := Vector2(at_edge.x, at_edge.y)
			var parts := maxi(1, ceili(last.distance_to(next) / ROUND_STEP))
			for k in range(1, parts + 1):
				spots.append(last.lerp(next, float(k) / parts))
		var off: Vector2 = spots[-1]   # from its edge straight out to the path
		var back := Vector2(path[j].x, path[j].y)
		var m := ceili(off.distance_to(back) / ROUND_STEP)
		for i in range(1, m):
			spots.append(off.lerp(back, float(i) / m))
		var way := PackedVector3Array()
		var at := position
		for s: Vector2 in spots:
			var f = storage.nav_floor(Vector3(s.x, s.y, at.z + 0.25), 0)
			if f == null:
				break
			var p := Vector3(s.x, s.y, (f as Vector3).z)
			var rise := absf(p.z - at.z)
			if rise > CLIMB or _body_at(p, 0.0) != null or (rise >= LEVEL_STEP and not _short_way(at, p)):
				break
			way.append(p)
			at = p
		if way.size() < spots.size() or absf(path[j].z - at.z) > CLIMB:
			continue
		way.append_array(path.slice(j))
		path = way
		path_i = 0
		_rounds += 1
		print("hero: walks round %s at %s, %.1f m" % [String((a.node as Node).name), o.snapped(Vector3.ONE * 0.1), spots.size() * ROUND_STEP])
		return true
	return false


# Round a heap: things that stand so close that round each of them another stands in the way (a barricade of the world lies
# there as some thirty planks and ropes, each a body and a thing to break of its own: he stopped at one after another in an open
# yard). The way is looked for over places HEAP_STEP m apart, no further than "play.walk_round_heap" m from him, to the first point
# of the path behind the last body it meets there; each place as in _walk_round. False when there is none: a barricade across a
# passage still has to be broken. Ours, all of it.
const HEAP_STEP := 0.4
func _walk_round_heap() -> bool:
	var reach := Rules.num("play.walk_round_heap", 8.0)
	if reach <= 0.0 or _rounds >= Rules.whole("play.walk_round_most", 8):
		return false
	var gap := Rules.num("play.walk_round_gap", 0.15)
	var last := -1
	var end := path_i
	while end < path.size() and Vector2(path[end].x - position.x, path[end].y - position.y).length() <= reach:
		if not Traversal.ahead(_over, path, end).is_empty():
			break
		if _body_at(path[end], gap) != null:
			last = end
		end += 1
	var j := last + 1 if last >= 0 else path_i
	if j >= end:
		return false
	var goal := path[j]
	if storage.has_method("nav_round"):
		var t0 := Time.get_ticks_usec()
		var r: Dictionary = storage.nav_round(position, goal, HEAP_STEP, reach, CLIMB, LEVEL_STEP, STEP_PLACES, radius, _flat_bodies(reach))
		Game.part("the way round a heap", t0)
		if (r.path as PackedVector3Array).is_empty():
			return false
		_go_round_heap(r.path, j, int(r.places))
		return true
	# (the bodies near, gathered once: hundreds of places ask)
	var near: Array = ambient.actors.filter(func(a): return float(a.radius) > 0.0 and (a.node as Node3D).visible \
		and Vector2(_middle(a).x - position.x, _middle(a).y - position.y).length() <= reach + float(a.radius) + radius + 1.0 and held_by(a))
	# (by the square metre they reach into, and each place asked for once: it is come to from up to eight others, and all of
	# some hundreds were measured each time, 0.5 to 0.7 s of one frame)
	var by := {}
	for a in near:
		var o := _middle(a)
		var r := float(a.radius) + radius
		for x in range(floori(o.x - r), floori(o.x + r) + 1):
			for y in range(floori(o.y - r), floori(o.y + r) + 1):
				(by.get_or_add(Vector2i(x, y), []) as Array).append(a)
	var asked := {}
	var free := func(p: Vector3) -> bool:
		if not asked.has(p):
			asked[p] = not (by.get(Vector2i(floori(p.x), floori(p.y)), []) as Array).any(func(a): return absf(p.z - _middle(a).z) <= 2.0 and _edge(a, p).z < radius) \
				and (bodies == null or not bodies.near(p).any(func(b): return _edge(b, p).z < radius and held_by(b)))
		return asked[p]
	var here := Vector2i.ZERO
	var at := {here: position}        # place -> where he stands there
	var came := {here: here}
	var cost := {here: 0.0}
	var open := [[position.distance_to(goal), here]]      # by the least to go, the last the next
	var done := {}
	var found = null
	while not open.is_empty():
		var c: Vector2i = open.pop_back()[1]
		if done.has(c):
			continue
		done[c] = true
		var p: Vector3 = at[c]
		if Vector2(goal.x - p.x, goal.y - p.y).length() <= HEAP_STEP and absf(goal.z - p.z) <= CLIMB:
			found = c
			break
		for x in range(-1, 2):
			for y in range(-1, 2):
				var n := c + Vector2i(x, y)
				if done.has(n) or Vector2(n).length() * HEAP_STEP > reach:
					continue
				var l: float = cost[c] + Vector2(x, y).length() * HEAP_STEP
				if cost.has(n) and cost[n] <= l:
					continue
				var f = storage.nav_floor(Vector3(position.x + n.x * HEAP_STEP, position.y + n.y * HEAP_STEP, p.z + 0.25), 0)
				if f == null:
					continue
				var q := Vector3(position.x + n.x * HEAP_STEP, position.y + n.y * HEAP_STEP, (f as Vector3).z)
				var rise := absf(q.z - p.z)
				if rise > CLIMB or not free.call(q) or (rise >= LEVEL_STEP and not _short_way(p, q)):
					continue
				at[n] = q
				came[n] = c
				cost[n] = l
				var to_go := l + Vector2(goal.x - q.x, goal.y - q.y).length()
				open.insert(open.bsearch_custom([to_go, n], func(a, b): return a[0] > b[0]), [to_go, n])
	if found == null:
		return false
	var way := PackedVector3Array()
	while found != here:
		way.append(at[found])
		found = came[found]
	way.reverse()
	_go_round_heap(way, j, at.size())
	return true


func _go_round_heap(way: PackedVector3Array, j: int, places: int) -> void:
	way.append_array(path.slice(j))
	path = way
	path_i = 0
	_rounds += 1
	print("hero: walks round a heap at %s, %d places looked at" % [position.snapped(Vector3.ONE * 0.1), places])


# The bodies that may stand within `reach` m of him, as SwStorage.nav_round takes them, thirteen numbers each: the middle, the
# radius, 1 with a box, and the box's middle, its two sides' ways and half their lengths, seen from above.
func _flat_bodies(reach: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var all: Array = _actors_by(position, reach + radius + 1.0).filter(func(a): return float(a.radius) > 0.0 and (a.node as Node3D).visible)
	if bodies != null:
		all = all + bodies.within(position, reach + radius + 1.0)
	for a in all:
		if not held_by(a):
			continue
		var o := _middle(a)
		out.append_array([o.x, o.y, o.z, float(a.radius)])
		if a.has("box") and float(a.radius) > 0.0:
			var b: Dictionary = a.box
			out.append_array([1.0, b.at.x, b.at.y, b.x.x, b.x.y, b.y.x, b.y.y, b.half.x, b.half.y])
		else:
			out.append_array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	return out


# Whether the way from `from` to `to` runs into the actor's body.
func _passes(a: Dictionary, from: Vector3, to: Vector3) -> bool:
	var n := maxi(1, ceili(from.distance_to(to) / ROUND_STEP))
	for i in n + 1:
		if _edge(a, from.lerp(to, float(i) / n)).z < radius:
			return true
	return false


func _middle(a: Dictionary) -> Vector3:
	return a.at if a.has("at") else (a.node as Node3D).position   # ("at": one of bodies.gd, its node in a holder of its own)


# How far from its middle `o`, going `dir`, one is `keep` m from the actor's body.
func _reach_of(a: Dictionary, o: Vector3, dir: Vector3, keep: float) -> float:
	var near := 0.0
	var far := float(a.radius) + keep
	if not a.has("box"):
		return far
	for i in 12:
		var mid := (near + far) * 0.5
		if _edge(a, o + dir * mid).z < keep:
			near = mid
		else:
			far = mid
	return far


# Seen from above: the way out of an actor's body at `p` (x, y, a unit vector) and how far p is from
# its edge (z, below 0 inside). A circle of the actor's radius, or the box of its record (bodies.gd).
func _edge(a: Dictionary, p: Vector3) -> Vector3:
	if a.has("box") and float(a.radius) > 0.0:   # (0: it is broken)
		return _edge_of_box(a.box, p)
	var o := _middle(a)
	var d := Vector2(p.x - o.x, p.y - o.y)
	var l := d.length()
	if l < 1e-3:
		d = Vector2(position.x - o.x, position.y - o.y)
		l = maxf(d.length(), 1e-3)
		return Vector3(d.x / l, d.y / l, -float(a.radius))
	return Vector3(d.x / l, d.y / l, l - float(a.radius))


func _edge_of_box(b: Dictionary, p: Vector3) -> Vector3:
	var to: Vector2 = Vector2(p.x, p.y) - b.at
	var q := Vector2(to.dot(b.x), to.dot(b.y))
	var over: Vector2 = q.abs() - b.half
	var out := Vector2(maxf(over.x, 0.0), maxf(over.y, 0.0))
	var gap := out.length()
	if gap < 1e-4:   # inside: by the nearest side
		gap = maxf(over.x, over.y)
		out = Vector2(1, 0) if over.x > over.y else Vector2(0, 1)
	else:
		out /= gap
	var w: Vector2 = b.x * (out.x if q.x >= 0.0 else -out.x) + b.y * (out.y if q.y >= 0.0 else -out.y)
	return Vector3(w.x, w.y, gap)


# Whether he still comes nearer to the path's next point. OURS: 0.3 s without 5 cm gained is no way on, though he moves:
# a thing of several boxes (a cart) can push him to and fro between them for ever.
var _nearer := [Vector3.INF, INF, 0.0]      # the path's point, the least distance to it so far, s since that
func _comes_nearer(dt: float) -> bool:
	if path_i >= path.size():
		return true
	var d := Vector2(path[path_i].x - position.x, path[path_i].y - position.y).length()
	if _nearer[0] != path[path_i] or d < float(_nearer[1]) - 0.05:
		_nearer = [path[path_i], d, 0.0]
	else:
		_nearer[2] = float(_nearer[2]) + dt
	return float(_nearer[2]) < 0.3


func _path_step(dt: float) -> bool:
	var left := speed * pace * (1.0 + (_haste if _haste_for > 0.0 else 0.0)) * dt
	var was := position
	while left > 0.0 and path_i < path.size():
		var c := Traversal.ahead(_over, path, path_i)
		if not c.is_empty():
			_cross(c, true)
			return true
		var to := path[path_i]
		var delta := to - position
		var d := Vector2(delta.x, delta.y).length()
		if d <= maxf(left, 1e-3):
			position = to
			left -= d
			path_i += 1
		else:
			var flat := Vector3(delta.x, delta.y, 0) / d
			position += flat * left + Vector3(0, 0, delta.z * left / d)
			_face(flat)
			left = 0.0
	if ambient == null or ghost > 0.0:
		ghost = maxf(0.0, ghost - dt)
		_nearer = [Vector3.INF, INF, 0.0]
		return true
	# round the actors' bodies; the path's next point stays the aim
	var aim := _out_of_bodies(position)
	if aim != position:
		var f = storage.nav_floor(aim + Vector3(0, 0, 0.25), 0)
		position = Vector3(aim.x, aim.y, (f as Vector3).z) if f != null and absf((f as Vector3).z - position.z) <= CLIMB else was
	# held up (an actor stands where the way is too narrow to go round): after 0.6 s the hero
	# passes through for 1 s (ours)
	if position.distance_to(was) < speed * pace * dt * 0.2 or not _comes_nearer(dt):
		stuck += dt
		var who = _body_at(position, 0.1)
		# a closed door beside him that his way leads away from does not hold him: another does (one of the ghosts round
		# him at the chamber's door, 521681 phase 30, where he stood till he was let go)
		if who != null and who.get("door", false) and not who.get("opened", false) and path_i < path.size() \
				and Vector2(path[path_i].x - position.x, path[path_i].y - position.y).dot(Vector2((who.node as Node3D).position.x - position.x, (who.node as Node3D).position.y - position.y)) <= 0.0:
			who = _body_at(position, 0.1, who)
		# round it where there is room (asked once each time he is held up); a closed door is no
		# body to walk round
		if not _round_asked and stuck > Rules.num("play.walk_round_after", 0.15):
			_round_asked = true
			if who != null and not (who.get("door", false) and not who.get("opened", false)) and (_walk_round(who) or _walk_round_heap()):
				stuck = 0.0
				_round_asked = false
				return true
		if stuck > 0.6:
			stuck = 0.0
			_round_asked = false
			if _way_waits:
				# he only runs on until his way is found: no door is opened and nothing broken for that
				path_i = path.size()
				return false
			if who != null and who.get("door", false) and not who.get("opened", false):
				# a closed door is not passed. The player's hero stops at it (a click opens it); a
				# hero that walks by himself (a scripted walk, --auto) uses it as the click would
				# and walks on (ours, in place of the click).
				if controlled:
					print("hero: the way ends at a closed door at %s" % (who.node as Node3D).position.snapped(Vector3.ONE * 0.1))
					path_i = path.size()
					stopped_by.emit(who)
					return false
				print("hero: uses the door on his way at %s" % (who.node as Node3D).position.snapped(Vector3.ONE * 0.1))
				var keep := path
				var keep_i := path_i
				interact_with = who
				if not _use_if_near(true):
					interact_with = null
					ambient.operate(who)
					interacted.emit(who)
				path = keep
				path_i = keep_i
				return false
			# the barrier of a boss's fight (barriers.gd) is not passed while it stands
			if controlled and who != null and who.get("barrier", false):
				print("hero: the way ends at a barrier at %s" % _middle(who).snapped(Vector3.ONE * 0.1))
				path_i = path.size()
				return false
			if who != null and bodies != null:
				who = bodies.wake(who)   # one that a blow destroys is an actor from here on
			# no way round a thing that breaks (a barricade, a barrel: its record takes no life, a blow
			# breaks it): it is not passed through either. Ours, as at the door: the player's hero
			# stops at it (a click strikes it); one that walks by himself breaks it and walks on.
			# A living barricade (a monster's record whose body is a box that shuts the way: 1005874 of the vision of
			# Sescheron, the weak wall 976098) is not passed either, however often he comes to it: it falls to blows.
			var wall: bool = who != null and who.has("box") and ambient.life_of(who) > 0.0
			if who != null and ambient.harmable(who) and (wall or ambient.life_of(who) < 0.0):
				# Ours (play.break_stops): after so many stops at the same thing he passes it after all, so
				# that a thing he does not manage to break never ends the quest
				var id := (who.node as Node).get_instance_id()
				if controlled and (wall or int(_stops.get(id, 0)) < Rules.whole("play.break_stops", 2)):
					_stops[id] = int(_stops.get(id, 0)) + 1
					print("hero: the way ends at a thing that breaks at %s" % _middle(who).snapped(Vector3.ONE * 0.1))
					path_i = path.size()
					stopped_by.emit(who)
					return false
				if not controlled and combat != null:
					combat.strike(who, basic_attack, level)
					if who.get("dead", false):
						print("hero: broke what stood in his way at %s" % _middle(who).snapped(Vector3.ONE * 0.1))
						return false
			print("hero: held up at %s by %s; passing" % [position.snapped(Vector3.ONE * 0.1), "%d at %s, radius %.2f, %s%s" % [int(who.get("actor", -1)),
				_middle(who).snapped(Vector3.ONE * 0.1), float(who.get("radius", 0.0)), "a box, " if who.has("box") else "",
				"fighting" if who.has("fight") else ("dead" if who.get("dead", false) else "standing")] if who != null else "?"])
			ghost = 1.0
	else:
		stuck = 0.0
		_round_asked = false
	var end := path[path.size() - 1]
	if path_i < path.size() and _body_at(end, 0.0) != null and Vector2(end.x - position.x, end.y - position.y).length() < float(_body_at(end, 0.0).radius) + radius + 0.4:
		path_i = path.size()   # the end is inside an actor and the hero stands against it
	return position.distance_to(was) > 1e-4


func _face(m: Vector3) -> void:
	# the model's forward is +X (10 M1)
	rotation = Vector3(0, 0, atan2(m.y, m.x))


func _follow() -> void:
	if camera == null:
		return
	_boss_look()
	_observe()
	_followed = Engine.get_process_frames()
	var at := _lagging(Vector3(position.x, position.y, _camera_z if _camera_z != INF else position.z)) + boss_camera.off
	if not _shot.is_empty():
		at = _shot_at(at)
	camera.target = up * (at + look_offset)
	camera._apply()


# In a fight with a boss the camera stands farther off and looks between the two (boss_camera.gd): once a frame.
var boss_camera := BossCamera.new()
func _boss_look() -> void:
	if _followed == Engine.get_process_frames() or combat == null or ambient == null or not is_inside_tree() or play_length <= 0.0:
		return
	boss_camera.step(get_process_delta_time(), position, ambient.actors, combat.monster, play_length)


# The observer in force (observers.gd): what it differs by from the last frame's goes on the camera, so that the wheel and the turning of
# the camera work as ever. A boss's own distance (boss_camera.gd) counts as far as no other observer is shown.
var observers := Observers.new()
var _seen := {}              # the observer as the camera has it
var _seen_by := 1.0          # and what else its distance was multiplied by
var observed := {}           # the present one (prologue.gd _process: the fog)
func _observe() -> void:
	Observers.shown = observers
	var o := observers.step()
	var by := lerpf(boss_camera.by, 1.0, observers.held)
	if not o.is_empty():
		if _seen.is_empty():
			_seen = observers.own.duplicate()
		camera.distance *= float(o.length) / float(_seen.length)
		play_length = observers.place_length()
		camera.yaw += angle_difference(float(_seen.turn), float(o.turn))
		camera.pitch -= float(o.rise) - float(_seen.rise)
		camera.fov += rad_to_deg(float(o.fov) - float(_seen.fov))
		look_offset += (o.look as Vector3) - (_seen.look as Vector3)
		if float(o.far) != float(_seen.far):
			camera.far = maxf(float(o.far), camera.distance * 4.0)
		_seen = o.duplicate()
		observed = _seen
	camera.distance *= by / _seen_by
	_seen_by = by


## The play camera was set anew (scenes.gd _play_camera) to the observer `o`.
func observe_anew(o: Dictionary) -> void:
	observers.start(o)
	boss_camera.let_go()
	_seen = o.duplicate()
	_seen_by = 1.0
	_lag_at = Vector2.INF


# flFollowMaxLag, flFollowSpeed (observers.gd, HYPOTHESIS): the camera comes after him.
const LAG_LEAP := 3.0        # ours, m in one frame: he was put there
var _lag_at := Vector2.INF
var _lag_was := Vector2.INF
var _lag_frame := -1         # (its own: _follow has set _followed by now, and may be called more than once a frame)
func _lagging(own: Vector3) -> Vector3:
	var most := float(observed.get("lag", 0.0)) * Rules.num("play.camera_lag", 1.0)
	var at := Vector2(own.x, own.y)
	if most <= 0.0 or _lag_at == Vector2.INF or at.distance_to(_lag_was) > LAG_LEAP:
		_lag_at = at
	elif _lag_frame != Engine.get_process_frames():
		_lag_at = at + ((_lag_at - at) * exp(-float(observed.follow) * get_process_delta_time())).limit_length(most)
	_lag_was = at
	_lag_frame = Engine.get_process_frames()
	return Vector3(_lag_at.x, _lag_at.y, own.z)


# In a talk the camera goes to the one who speaks (quest_runner.gd _shoot, docs/11_conversations.md CV10): from what it
# looks at to `node` within `seconds`, and to `nearer` times its distance. It comes back to the hero when the talk is over,
# when that one is gone, or when he is steered off. The wheel and the turning of the camera work as ever.
var play_length := 0.0       # how far off the play camera's observer stands, m (scenes.gd _play_camera); 0: not known
var _shot := {}              # {node, home (back to the hero), from, by0, by1, since, long}
var _shot_looks := Vector3.INF      # what it looks at now, without look_offset
# `within` (TriggerEventCameraTransitionToObserver.flRadiusConstraint, talk_staging.gd): it goes only until it looks at no more than so many
# metres from `node`; 0: all the way.
# `o`: the observer named (observers.gd); without one it is the play camera's, `nearer` times as far off.
func look_to(node, nearer: float, seconds: float, within := 0.0, o := {}, easing := Observers.SMOOTH) -> void:
	if camera == null or (_shot.is_empty() and node == null):
		return
	_shot = {"node": node, "home": node == null, "from": _shot_looks if not _shot.is_empty() and _shot_looks != Vector3.INF else Vector3(position.x, position.y, _camera_z if _camera_z != INF else position.z),
		"since": Time.get_ticks_msec(), "long": seconds, "within": within, "easing": easing}
	if node == null:
		observers.let_go("talk", seconds, easing)
		return
	if o.is_empty():
		if observers.own.is_empty():
			return
		o = observers.own.duplicate()
		o.length = float(o.length) * (nearer if nearer > 0.0 else 1.0)
	observers.claim("talk", o, Observers.RANK.TALK, seconds, easing)


func _shot_at(own: Vector3) -> Vector3:
	if not _shot.home and (not is_instance_valid(_shot.node) or controlled and moving):
		look_to(null, 1.0, Rules.num("talks.camera_back", 1.0))
	var t := clampf((Time.get_ticks_msec() - int(_shot.since)) * 0.001 / float(_shot.long), 0.0, 1.0) if float(_shot.long) > 0.0 else 1.0
	t = Observers.eased(int(_shot.easing), t)
	var goal: Vector3 = own if _shot.home else (_shot.node as Node3D).position
	if not _shot.home and float(_shot.within) > 0.0:
		goal += ((_shot.from as Vector3) - goal).limit_length(float(_shot.within))
	_shot_looks = (_shot.from as Vector3).lerp(goal, t)
	if _shot.home and t >= 1.0:
		_shot = {}
		return own
	return _shot_looks


# His model is shown this much over his place in the walk grid, whose floors lie every half metre (feet.gd, at the
# frame's end). The camera goes after the height he is seen at, eased: after the grid it jumped half a metre at a time,
# and right after him it shook wherever he steps over a stone. Put elsewhere, he has it there at once.
const CAMERA_BEHIND := 0.6   # ours, metres: no farther from his height than this (a fall, a climb)
var shown_off := 0.0
var _followed := -1          # the frame the camera last went after him in; else another has it
var _camera_z := INF         # the height it has him at, scene space; INF: his own
var _camera_at := Vector2.INF
func seen_at(off: float, dt: float) -> void:
	shown_off = off
	var z := position.z + off
	var at := Vector2(position.x, position.y)
	var ease_by := Rules.num("play.camera_height_ease", 6.0)
	if _camera_z == INF or ease_by <= 0.0 or at.distance_to(_camera_at) > 1.5:
		_camera_z = z
	else:
		_camera_z = clampf(lerpf(_camera_z, z, 1.0 - exp(-ease_by * minf(dt, 0.1))), z - CAMERA_BEHIND, z + CAMERA_BEHIND)
	_camera_at = at
	if _followed == Engine.get_process_frames():
		_follow()


# ---- saving (save_game.gd's "body" part) ----
# Level, experience towards the next one, life, the place (scene space) and the way he faces. The place is read by the scene that
# builds the world round it (prologue.gd), so from_save does not move him; the life waits in
# saved_life until life_max is known (the prologue sets it from stats.gd). Ours: a hero saved
# with no life left comes back with all of it (where the game puts a fallen hero is the server's).
var saved_life := -1.0       # the life a save gave (< 0: none)
func to_save() -> Dictionary:
	# on a traversal there is no ground under him: a save then has its end, where he would be next
	var at: Vector3 = _crossing.of.to if not _crossing.is_empty() else position
	return {"level": level, "experience": experience, "paragon_level": paragon_level, "paragon_experience": paragon_experience, "life": life, "life_max": life_max, "resource": resource, "second_resource": second,
		"position": [at.x, at.y, at.z], "facing": rotation.z}


func from_save(d: Dictionary) -> void:
	level = maxi(1, int(d.get("level", level)))
	experience = maxi(0, int(d.get("experience", experience)))
	paragon_level = maxi(0, int(d.get("paragon_level", 0)))
	paragon_experience = maxi(0, int(d.get("paragon_experience", 0)))
	resource = clampf(float(d.get("resource", resource)), 0.0, maxf(resource_max, 0.0))
	resource_fresh = resource_fresh and not d.has("resource")
	# a save without it is a new hero's in this; cut to the most once that is known (combat.gd second_changed)
	second = maxf(0.0, float(d.get("second_resource", 0.0)))
	second_fresh = not d.has("second_resource")
	rotation.z = float(d.get("facing", rotation.z))
	saved_life = float(d.get("life", -1.0))
	if saved_life <= 0.0:
		saved_life = -1.0
	elif life_max > 0.0:
		life = minf(saved_life, life_max)
