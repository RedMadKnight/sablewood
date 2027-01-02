extends Node
# The people who go with the hero (docs/11 QD4j). QuestDefinition.arFollowers names them: an actor and the phases he is
# out in, each with a tSpawnBehavior (eFollowerSpawnMethod 3: he comes at the marker it names; 0: no place is told). 289
# quests have some: Lorath to the palace of Elias (574680), Neyrelle, Vigo, Donan. The game's server puts them out and
# walks them; OURS here: beside the hero, who they keep up with, and what the places in rules.gd "followers.*" say.
# A quest's layers often have the same person standing somewhere already (NPC_QST_Lorath_NonCombat, 947750:1130): while the
# follower is out those of his name near by are not shown, but for one the phase itself has to do with.
# In a fight they strike the foes near the hero with the powers of their own sets (Lorath's polearm, hex and slam), at
# their record's flDamageScalarOverride. OURS: whom they choose, and that a blow is reckoned as a foe's of the hero's level.
# The foes turn on them too (combat.gd _foe_of). OURS: they bear the blows, without a life of their own or a clip for it.
# Not done: they say nothing on the way: which lines a quest has for it is known, not when
# they are said (docs/11_conversations.md CV9).

const ClipAnim = preload("res://viewer/clip_anim.gd")
const Reach = preload("res://viewer/reach.gd")
const Rules = preload("res://viewer/rules.gd")
const Townsfolk = preload("res://viewer/townsfolk.gd")
const Stats = preload("res://viewer/stats.gd")
const PlacesAround = preload("res://viewer/places_around.gd")
const ActorFields = preload("res://viewer/actor_fields.gd")
const TICK := 0.25

var play = null          # the prologue: its `view` and `runner`
var out := {}            # actor -> {"a": the ambient actor or null, "asked": being put down, "tries"}
var _hidden := []        # the nodes not shown because the follower is out
var _wait := 0.0


## {actor: the marker he comes at, "" for none} of those out in phase `uid` of a quest's record.
static func of_phase(quest: Dictionary, uid: int) -> Dictionary:
	var got := {}
	for f in (quest.get("arFollowers", []) if quest.get("arFollowers") is Array else []):
		var actor := _sno(f.get("snoActor")) if f is Dictionary else -1
		if actor <= 0:
			continue
		for p in (f.get("arPhases", []) if f.get("arPhases") is Array else []):
			if not (p is Dictionary) or int(p.get("dwPhase", -1)) != uid:
				continue
			var how: Dictionary = p.tSpawnBehavior if p.get("tSpawnBehavior") is Dictionary else {}
			var handle: Dictionary = how.tMarkerHandle if how.get("tMarkerHandle") is Dictionary else {}
			var ms := _sno(handle.get("snoMarkerSet"))
			got[actor] = "%d:%d" % [ms, int(handle.get("nID", -1))] if int(how.get("eFollowerSpawnMethod", 0)) == 3 and ms > 0 else ""
	return got


## The condition under which he goes with the hero in phase `uid` (arPhases[].snoPlayerAttachCondition, 80 of 1302), -1 for none.
static func attach_of(quest: Dictionary, uid: int, actor: int) -> int:
	for f in (quest.get("arFollowers", []) if quest.get("arFollowers") is Array else []):
		if f is Dictionary and _sno(f.get("snoActor")) == actor:
			for p in (f.get("arPhases", []) if f.get("arPhases") is Array else []):
				if p is Dictionary and int(p.get("dwPhase", -1)) == uid:
					return _sno(p.get("snoPlayerAttachCondition"))
	return -1


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


## What all the actors of one person begin with: "NPC_QST_Lorath" of NPC_QST_Lorath_Follower; "" when the name tells none.
static func person(actor_name: String) -> String:
	var i := actor_name.find("_Follower")
	return actor_name.substr(0, i) if i > 0 else ""


const QuestConditions = preload("res://viewer/quest_conditions.gd")
func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_work(dt)
	Steps.part("those at his side", t0)


const Steps = preload("res://viewer/frame_steps.gd")
func _work(dt: float) -> void:
	_wait -= dt
	if _wait > 0.0:
		return
	_wait = TICK
	_foes = null
	var view = play.view if play != null and is_instance_valid(play) else null
	var r = play.runner if view != null and is_instance_valid(view) else null
	if r == null or not is_instance_valid(r) or view.hero == null or not is_instance_valid(view.hero) or view.ambient == null or not is_instance_valid(view.ambient):
		return
	if r.talking or play._changing or not bool(Rules.flag("followers.on", true)):
		return
	var want: Dictionary = of_phase(r.quest, int(r.current)) if int(r.current) >= 0 else {}
	for actor in out.keys():
		out[actor]["stays"] = false
		if not want.has(actor) and out[actor].a != null and r.talks_with(actor):
			want[actor] = ""      # he has lines in it (quest_runner.gd talks_with)
			out[actor]["stays"] = String(out[actor].get("errand", "")) != ""      # and is where the quest had sent him for it
		if not want.has(actor):
			_leave(actor)
	for actor in want:
		# HYPOTHESIS (the conditions are "the player is in the dungeon", "the cellar stands open"): while it does not hold he goes with
		# nobody: one of a marker waits at it, one without is not there yet
		var joins := attach_of(r.quest, int(r.current), actor)
		var waits: bool = joins > 0 and QuestConditions.holds(joins, r._facts_of_play()) == false
		if waits and String(want[actor]) == "" and not out.has(actor):
			continue
		var f: Dictionary = out.get_or_add(actor, {"a": null, "asked": false, "tries": 0, "view": view})
		if not is_same(f.view, view):      # another world stands
			f.merge({"a": null, "asked": false, "tries": 0, "view": view}, true)
		if f.a == null or not is_instance_valid(f.a.get("node")):
			f.a = null
			r.walking_there.erase(actor)
			_come(view, r, actor, String(want[actor]), f)
		elif not f.a.get("held", false):
			var to: String = r.errands().get(actor, "")
			f["behind"] = false
			if _fights(view, f) or waits:
				continue
			if to == "" or not _go_first(view, r, actor, f, to):
				r.walking_there.erase(actor)
				if not f.stays:
					f["errand"] = ""
				if not f.stays or (f.a.node as Node3D).position.distance_to(view.hero.position) > Rules.num("followers.lost", 35.0):
					_keep_up(view, f)
	_one_of_each(view, r, want)
	_at_his_side(view, r)


# QD4zk. Those whose marker puts them on the hero's side (eTeamIndex 2, ambient.gd "team") without being named as followers:
# the knights of Prava's escort, Lorath, Neyrelle and Donan with them (764964). They strike the foes near themselves as a
# follower does, and those of a party keep with the one the quest has sent on his way (quest_runner.gd party_leader), each
# as far from him as his marker is from the other's, and in the end at the places the set has for them. OURS: whom they choose, their pace, and that they have no life of their own.
var _side := {}      # node id -> {a, pace}

# Those of the actors `is_one` holds for, by what they are and stay (an ally, a door, one person's kinds): thousands stand in a
# world, nearly all of them props, and each question used to go through them all (0.18 s a frame in Hell). Gathered anew when
# there are more or fewer of them, another list or last one, or after AMONG_EACH s. What changes (alive, seen) is asked of each.
const AMONG_EACH := 0.5      # ours
var _among := {}      # key -> {of, n, last, at, list}
func among(view, key: String, is_one: Callable) -> Array:
	var all: Array = view.ambient.actors
	var last = all.back() if not all.is_empty() else null
	var now := Time.get_ticks_msec()
	var k = _among.get(key)
	if k != null and is_same(k.of, all) and all.size() > int(k.n) and int(k.n) > 0 and is_same(all[int(k.n) - 1], k.last) and now - int(k.at) < AMONG_EACH * 1000.0:
		k.list = (k.list as Array) + all.slice(int(k.n)).filter(is_one)      # (some came, as they do each frame while a part of the world is put down)
		k.n = all.size()
		k.last = last
	elif k == null or not is_same(k.of, all) or int(k.n) != all.size() or not is_same(k.last, last) or now - int(k.at) >= AMONG_EACH * 1000.0:
		k = {"of": all, "n": all.size(), "last": last, "at": now, "list": all.filter(is_one)}
		_among[key] = k
	return k.list


func _of_person(view, who: String) -> Array:
	return among(view, "person " + who, func(a): return _named_so(view, a, who)) if who != "" else []


func _at_his_side(view, r) -> void:
	var seen := {}
	for a: Dictionary in among(view, "allies", func(o): return int(o.get("team", -1)) == Stats.TEAM_ALLIES):
		if int(a.get("team", -1)) != Stats.TEAM_ALLIES or a.get("with_hero", false) or a.get("dead", false) or a.get("held", false) or a.get("player") == null \
				or not is_instance_valid(a.get("node")) or not (a.node as Node3D).visible:
			continue
		# (one of a party comes after the one sent, however far from the hero he still is: after a saved game is loaded they all
		# stand where they set out)
		var b: Dictionary = r.party_leader(a)
		if b.is_empty() and (a.node as Node3D).position.distance_to(view.hero.position) > Rules.num("followers.side_within", 60.0):
			continue
		var id := (a.node as Node).get_instance_id()
		seen[id] = true
		var f: Dictionary = _side.get_or_add(id, {"a": a, "pace": float(a.speed)})
		if not a.has("ally"):
			_arm(view, a, f)
		if r.is_sent(a):
			# one who leads a party goes at his archetype's flSpeedRunning, if his sets have AnimKey_Run. OURS: that he runs and does not
			# walk (what decides it is the behaviour his marker names, of which the client holds no record)
			var run: Dictionary = (a.get("gaits", {}) as Dictionary).get("run", {})
			if not run.is_empty() and r.leads_party(a):
				_pace(a, f, float(run.speed))
			continue
		if a.has("ally"):
			var stood: Vector3 = (a.node as Node3D).position
			if _fights(view, f, stood):
				if not f.has("stood"):
					f["stood"] = stood
				f["calm"] = 0.0
				continue
		if not b.is_empty():
			_with_leader(view, r, a, f, b)
			f.erase("stood")
		elif f.has("stood"):
			_goes_back(view, a, f)
	for id in _side.keys():
		if not seen.has(id):
			_side.erase(id)


# OURS: the fight over, one whom no one leads goes back to where he stood before it (Lorath, 973734 phase 20: he is spoken to
# at his marker, and stood where the last of the penitents had fallen). It is over after the globals' flOutOfCombatTransitionTime.
func _goes_back(view, a: Dictionary, f: Dictionary) -> void:
	f["calm"] = float(f.get("calm", 0.0)) + TICK
	var after := Rules.num("followers.back_after", -1.0)
	if after < 0.0:
		after = float(view.hero.combat.stats.fight_numbers.get("over", 2.0)) if view.hero.combat != null else 2.0
	if float(f.calm) < after:
		return
	if Reach.apart((a.node as Node3D).position, f.stood) <= 0.3 or float(f.calm) > 60.0:      # (ambient.gd SPOT_NEAR: he is spoken to there)
		f.erase("stood")
	elif not a.get("leading", false):
		_pace(a, f, float(f.pace))
		view.ambient.lead_soon(a, f.stood)


# One of a foe's kind has a foe's blows, clips and gait (combat.gd monster).
func _arm(view, a: Dictionary, f: Dictionary) -> void:
	var m: Dictionary = view.hero.combat.monster(int(a.actor)) if view.hero.combat != null else {}
	if m.is_empty():
		return
	var player: AnimationPlayer = a.player
	a["ally"] = {"blows": (m.attacks as Array).filter(func(b): return player.has_animation(String(b.slot))), "damage_scalar": float(m.damage_scalar)}
	if float(m.walk) > 0.0:
		f.pace = float(m.walk)
	if float(m.run) > 0.0 and player.has_animation("run"):
		a["gaits"] = {"walk": {"speed": float(f.pace), "clip": float(f.pace)}, "run": {"speed": float(m.run), "clip": float(m.run)}}


func _with_leader(view, r, a: Dictionary, f: Dictionary, b: Dictionary) -> void:
	var node := a.node as Node3D
	# on the way as far from the one who leads as their markers stand from each other; where he has come to, the place the set
	# has for one of them (quest_runner.gd party_place)
	var off: Vector3 = (a.get("came_at", Vector3.ZERO) as Vector3) - (b.get("came_at", Vector3.ZERO) as Vector3)
	var own = r.party_place(a, b)
	var to: Vector3 = own if own != null else (b.node as Node3D).position + off
	var d := node.position.distance_to(to)
	if d <= 1.5:
		if a.get("leading", false):
			a.path_i = (a.path as PackedVector3Array).size()
		return
	if d <= 3.0 and not a.get("leading", false):
		return
	var now := Time.get_ticks_msec() * 0.001
	_pace(a, f, maxf(float(f.pace), float(b.speed)) * clampf(d / 4.0, 1.0, 2.0))
	if not a.get("leading", false) or now > float(f.get("way_till", 0.0)):
		f["way_till"] = now + clampf(d / 10.0, 1.0, 6.0)      # OURS: one far behind looks for his way less often, the search costs by its length
		if not view.ambient.lead_soon(a, to):
			view.ambient.lead_soon(a, (b.node as Node3D).position)


static func _between(p: Vector3, from: Vector3, to: Vector3) -> bool:
	return from.distance_to(p) + p.distance_to(to) < from.distance_to(to) * 1.3 + 2.0


## Whether one who is to go first has not got before the hero yet, or stands at a gate that opens (quest_bot.gd waits).
func is_behind(_hero) -> bool:
	return out.values().any(func(f): return f.a != null and bool(f.get("behind", false)))


# The foes that fight, for all who are at his side: looked for among all the actors once a turn (_process), not by each of them.
var _foes = null
func _who_fights(view) -> Array:
	if _foes == null:
		var them: Array = view.combat.fighters() if view.get("combat") != null and view.combat.has_method("fighters") else view.ambient.actors
		_foes = them.filter(func(o): return o.has("fight") and not (o.get("dead", false) or o.get("peace", false) or o.get("held", false)) \
			and is_instance_valid(o.get("node")) and (o.node as Node3D).visible and not (String(o.fight.state) in ["idle", "home", "dead"]) and view.ambient.harmable(o) \
			and not (view.ambient.stats != null and ActorFields.unseen(view.ambient.stats.facts(int(o.get("actor", -1))))))
	return _foes.filter(func(o): return not o.get("dead", false) and is_instance_valid(o.get("node")))      # (one may fall by another's blow meanwhile)


# He strikes the nearest foe that fights the hero, or stands near him. True while he has one.
func _fights(view, f: Dictionary, about = null) -> bool:
	var a: Dictionary = f.a
	var hero = view.hero
	var fight = hero.combat
	var ally: Dictionary = a.get("ally", {})
	var player: AnimationPlayer = a.player
	if fight == null or player == null or (ally.get("blows", []) as Array).is_empty() or not Rules.flag("followers.fight", true):
		return false
	var now := Time.get_ticks_msec() * 0.001
	if now < float(f.get("swings_till", 0.0)):
		if player.has_animation("ready") and not player.is_playing():
			view.ambient._play(a, "ready")
		return true
	var node := a.node as Node3D
	var mid: Vector3 = about if about != null else hero.position      # (one at his side by his marker: round himself)
	var foe := {}
	var near := INF
	var least := INF
	for o in _who_fights(view):
		var at := (o.node as Node3D).position
		var d: float = Reach.apart(at, node.position)
		var rank: float = d - (1000.0 if fight.comes_first(o, d) else 0.0)      # (one who calls others before those it calls)
		# (one near the hero, or who has turned on himself, however far ahead of the hero he is)
		if rank < least and (at.distance_to(mid) < Rules.num("followers.fight_reach", 14.0) or is_same((o.fight as Dictionary).get("foe"), a)) and not fight.barred(a, at):
			near = d
			least = rank
			foe = o
	if foe.is_empty():
		if f.has("foe"):
			f.erase("foe")
			_draw(a, false)
			view.ambient._play(a, "idle")
		return false
	f["foe"] = foe
	_draw(a, true)
	var gap := near - float(a.get("radius", 0.0)) - float(foe.get("radius", 0.0))
	var cool: Dictionary = f.get_or_add("cool", {})
	# the next blow is chosen beforehand and he goes near enough for it (as a foe does: combat.gd _pick_attack), else one
	# who can strike from afar would never use his blade
	var b: Dictionary = f.get("next", {})
	if b.is_empty():
		var sum := 0.0
		for c in ally.blows:
			if now < float(cool.get(int(c.power), 0.0)) or not player.has_animation(String(c.slot)):
				continue
			var w := Rules.num("fight.attack_weight_first", 3.0) if String(c.slot) == "attack" else Rules.num("fight.attack_weight_other", 1.0)
			sum += w
			if randf() * sum <= w:
				b = c
		if b.is_empty():
			view.ambient._play(a, "ready")
			return true      # all of them rest
		f["next"] = b
	if float(b.reach) < gap:
		_pace(a, f, maxf(float((a.get("gaits", {}) as Dictionary).get("run", {}).get("speed", f.pace)), float(f.pace)))
		if not a.get("leading", false) or now > float(f.get("way_till", 0.0)):
			f["way_till"] = now + 1.0
			if not view.ambient.lead_soon(a, (foe.node as Node3D).position):
				return false
		return true
	f.erase("next")
	a.path = PackedVector3Array()
	a.path_i = 0
	a.leading = false
	var to: Vector3 = (foe.node as Node3D).position - node.position
	if Vector2(to.x, to.y).length() > 1e-3:
		view.ambient._face(a, Vector3(to.x, to.y, 0).normalized())
	player.speed_scale = 1.0
	player.play(String(b.slot), ClipAnim.blend(player, String(b.slot), 0.08))
	player.seek(0.0, true)
	var length := player.get_animation(String(b.slot)).length
	fight.casts.begin(a, b)
	f["swings_till"] = now + (float(b.recover) if float(b.recover) > 0.0 else length) + Rules.num("fight.attack_rest", 1.0) * randf_range(0.5, 1.5)
	cool[int(b.power)] = now + float(b.cooldown)
	var land := func():
		if not is_instance_valid(view) or view.ambient == null or not is_instance_valid(foe.get("node")) or foe.get("dead", false) or not is_instance_valid(a.get("node")):
			return
		var scalar := float(ally.damage_scalar)
		var damage: float = fight.stats.monster_damage(float(b.scalar), int(hero.level)) * (scalar if scalar > 0.0 else 1.0) * Rules.num("followers.damage", 1.0)
		print("followers: %d strikes %d with %s for %.0f" % [int(a.actor), int(foe.actor), String(b.name), damage])
		fight.struck(foe, a)
		view.ambient.hurt(foe, fight.casts.through(foe, damage), int(b.damage_type), (a.node as Node3D).position)
		fight.MonsterCasts.impact(foe, int(b.get("impact", -1)))
		fight.HitLooks.put(foe, b, (a.node as Node3D).position, (foe.node as Node3D).position)
		if not foe.get("dead", false):
			fight.react(foe)
	get_tree().create_timer(float(b.hit_at) if float(b.hit_at) >= 0.0 else length * 0.5).timeout.connect(func():
		if not is_instance_valid(view) or not is_instance_valid(foe.get("node")) or not is_instance_valid(a.get("node")):
			return
		# a shot is on its way as a foe's is
		var off := (foe.node as Node3D).position.distance_to((a.node as Node3D).position) - float(a.get("radius", 0.0)) - float(foe.get("radius", 0.0))
		var flight: float = fight.loose(a, b, foe.node, off)
		if flight > 0.0:
			get_tree().create_timer(flight).timeout.connect(land)
		else:
			land.call())
	return true


# His weapon (his record's ptLoadOuts) is in his hands in a fight alone: the clips he walks and stands with otherwise
# leave its bone lying.
func _draw(a: Dictionary, out_of_sheath: bool) -> void:
	for w in a.get("weapons", []):
		if is_instance_valid(w):
			(w as Node3D).visible = out_of_sheath


func _leave(actor: int) -> void:
	var a = out[actor].a
	out.erase(actor)
	if a != null and is_instance_valid(a.get("node")):
		play.view.ambient.take_out(a)


func _come(view, r, actor: int, marker: String, f: Dictionary) -> void:
	if f.asked or int(f.tries) > 3:
		return
	var hero = view.hero
	var at: Vector3 = _behind(hero)
	if marker != "" and r.markers.has(marker) and (r.markers[marker].position as Vector3).distance_to(hero.position) < Rules.num("followers.lost", 35.0):
		at = r.markers[marker].position
	else:
		var other := _stander(view, r, actor, hero.position)      # he who stands there goes along
		if not other.is_empty():
			at = (other.node as Node3D).position
	f.asked = true
	f.tries += 1
	var to: Vector3 = hero.position - at
	view._place_soon([{"actor": actor, "position": at, "rotation": Quaternion(Vector3(0, 0, 1), atan2(to.y, to.x)), "groups": [], "spawner": 0}],
		func(made: Array):
			f.asked = false
			if not is_instance_valid(view) or view.ambient == null or not is_instance_valid(view.ambient):
				return
			for e in made:
				for a in view.ambient.actors:
					if is_same(a.get("node"), e.node):
						if not is_same(out.get(actor), f):      # the phase he was asked for is over
							view.ambient.take_out(a)
							return
						f.a = a
						f.tries = 0
						f["pace"] = float(a.speed)
						a["peace"] = true
						a["with_hero"] = true
						a.walk = false
						Townsfolk.own(a)
						print("followers: actor %d (%s) comes at %s" % [actor, String(view.ambient.storage.sno_info(actor).get("name", "")), at.snapped(Vector3.ONE * 0.1)]))


# A place to stand at behind the hero.
func _behind(hero) -> Vector3:
	var back: Vector3 = -(hero as Node3D).basis.x.normalized() * Rules.num("followers.behind", 2.0)
	var f = Game.storage.nav_stand(hero.position + back, 8)
	return f if f != null else hero.position


# He goes at `speed`, with the clip of his gait for it: AnimKey_Walk up to his record's flSpeedWalking, AnimKey_Run up to
# flSpeedRunning, AnimKey_Sprint beyond (combat.gd gaits).
func _pace(a: Dictionary, f: Dictionary, speed: float) -> void:
	a.speed = speed
	var own: float = f.pace
	var gait := "walk"
	var gaits: Dictionary = a.get("gaits", {})
	for g in ["run", "sprint"]:
		if gaits.has(g) and speed > float((gaits.get("walk" if g == "run" else "run", {}) as Dictionary).get("speed", own)) * 1.1:
			gait = g
			own = float(gaits[g].clip)
	var changed: bool = String(a.get("gait", "walk")) != gait
	a["gait"] = gait
	if a.player != null:
		if changed and a.get("leading", false):
			play.view.ambient._play(a, "walk")
		(a.player as AnimationPlayer).speed_scale = minf(speed / maxf(own, 0.1), Rules.num("followers.clip_fastest", 2.2))


# Where he stands beside the hero by the hero's own record (places_around.gd).
func _stand(view, a: Dictionary) -> Dictionary:
	var facts: Dictionary = view.ambient.stats.facts(int(view.play_actor)) if view.ambient.stats != null and "play_actor" in view else {}
	return PlacesAround.of(facts, a, "", view.hero as Node3D)


func _floored(at: Vector3, hero) -> Vector3:
	var f = Game.storage.nav_stand(at, 8)
	return f if f != null else hero.position


func _keep_up(view, f: Dictionary) -> void:
	var a: Dictionary = f.a
	var hero = view.hero
	var node := a.node as Node3D
	var d := node.position.distance_to(hero.position)
	var his := _stand(view, a)
	var near := maxf(Rules.num("followers.near", 4.0), float(his.far) + float(his.slack))
	if d <= near:
		if a.get("leading", false) and (d <= near * 0.6 and float(his.slack) <= 0.0 or node.position.distance_to(his.at) <= maxf(float(his.slack), 0.5)):
			a.path_i = (a.path as PackedVector3Array).size()      # he is there: he stands
		return
	# he keeps pace with one who runs, his own clip played as much faster
	var pace: float = f.pace
	var fast := clampf(d / near, 1.0, 1.0 + maxf(0.0, float(hero.speed) * 1.15 / maxf(pace, 0.1) - 1.0))
	_pace(a, f, pace * fast)
	if d > Rules.num("followers.lost", 35.0) or not view.ambient.lead_soon(a, _floored(his.at, hero)):
		f["lost"] = float(f.get("lost", 0.0)) + TICK
		if d > Rules.num("followers.lost", 35.0) or float(f.lost) > Rules.num("followers.lost_after", 4.0):
			node.position = _behind(hero)
			a.path_i = (a.path as PackedVector3Array).size()
			f.lost = 0.0
	else:
		f.lost = 0.0


# The phase waits for him at a place: he goes there before the hero, and waits on the way for one who stays behind (OURS:
# from how far). False where no way leads there: the hero's coming counts then, as for one who is not out.
func _go_first(view, r, actor: int, f: Dictionary, mk: String) -> bool:
	var a: Dictionary = f.a
	var node := a.node as Node3D
	var at: Vector3 = r.markers[mk].position
	if node.position.distance_to(at) <= minf(2.0, r.reach_of(r.markers[mk])):
		a.path_i = (a.path as PackedVector3Array).size()
		r.follower_came(actor, mk)
		return true
	if String(f.get("trail_to", "")) != mk:
		f["trail_to"] = mk
		f["trail"] = PackedVector3Array()
	var lead := ahead(f, node.position, (view.hero as Node3D).position, at)
	f["behind"] = not is_first(lead)
	# a gate that is still shut, or is only just opening, between him and the place: he waits, and the hero with him
	if among(view, "doors", func(o): return o.get("door", false)).any(func(d): return d.get("door", false) and (d.get("kept", false) or d.get("opening", false)) and is_instance_valid(d.get("node")) \
			and _between((d.node as Node3D).position, node.position, at)):
		a.path_i = (a.path as PackedVector3Array).size()
		r.walking_there[actor] = true
		f["behind"] = true
		return true
	var gap := node.position.distance_to(view.hero.position)
	if gap > Rules.num("followers.waits", 12.0) and is_first(lead):
		a.path_i = (a.path as PackedVector3Array).size()      # he waits
		r.walking_there[actor] = true
		return true
	# he sprints, to be at his place before the hero (phase 313 of 574680 counts his coming, not the hero's): Lorath's
	# family's archetype gives 7 m/s. OURS: faster still when the hero is as fast (followers.first_pace)
	_pace(a, f, maxf(float((a.get("gaits", {}) as Dictionary).get("sprint", {}).get("speed", f.pace)), float(view.hero.speed) * Rules.num("followers.first_pace", 1.1)))
	if not a.get("leading", false) and not view.ambient.lead_soon(a, at):
		f["behind"] = false      # (nobody waits for one who has no way: he comes with the hero)
		if String(f.get("no_way", "")) != mk:
			f["no_way"] = mk
			print("followers: actor %d finds no way from %s to %s at %s: he goes with the hero" % [actor, node.position.snapped(Vector3.ONE * 0.1), mk, at.snapped(Vector3.ONE * 0.1)])
		return false
	f.erase("no_way")
	if String(f.get("errand", "")) != mk:
		f["errand"] = mk
		view.ambient.lead_soon(a, at)
		print("followers: actor %d goes first, to %s" % [actor, mk])
	r.walking_there[actor] = true
	return true


# Whether one so many metres ahead is before the hero: then the hero goes on, and he may wait; else he goes on and the hero
# waits. One measure for both: with two, one 1.4 m ahead and 40 m off waited for a hero who waited for him (1901539 phase 7).
static func is_first(lead: float) -> bool:
	return lead >= Rules.num("followers.leads_by", 2.0)


# How many metres one who goes first is ahead of the hero, below 0 behind him: along the way he has gone (f.trail, a point
# a metre), where the hero stands on it; else by how far each has to the place `at` as the crow flies. A way that winds leads
# away from the place first: in the barracks of 806405 Donan, 20 m on, was "behind", the hero waited and so did he.
static func ahead(f: Dictionary, he: Vector3, hero: Vector3, at: Vector3) -> float:
	var trail: PackedVector3Array = f.get("trail", PackedVector3Array())
	if trail.is_empty() or trail[-1].distance_to(he) > 1.0:
		trail.append(he)
		f["trail"] = trail
	var on := -1
	var least := Rules.num("followers.on_trail", 5.0)
	for i in trail.size():
		var d := trail[i].distance_to(hero)
		if d < least:
			least = d
			on = i
	if on < 0 or on == trail.size() - 1:
		return hero.distance_to(at) - he.distance_to(at)
	var way := trail[-1].distance_to(he)
	for i in range(on + 1, trail.size()):
		way += trail[i].distance_to(trail[i - 1])
	return way


# The same person standing near the hero, but not at a place the record keeps for the follower's later phases (Lorath's in
# the chamber of the eye: he was there before the hero had brought him).
func _stander(view, r, actor: int, by: Vector3) -> Dictionary:
	var who := person(String(view.ambient.storage.sno_info(actor).get("name", "")))
	var best := {}
	var kept := []
	for uid in r.phases:
		var mk: String = of_phase(r.quest, int(uid)).get(actor, "")
		if mk != "" and r.markers.has(mk):
			kept.append(r.markers[mk].position)
	for a in _of_person(view, who):
		if who != "" and _is_him(view, a, who, actor) and (a.node as Node3D).visible and (a.node as Node3D).position.distance_to(by) < Rules.num("followers.joins", 12.0) \
				and not kept.any(func(k): return (k as Vector3).distance_to((a.node as Node3D).position) < 2.0) \
				and (best.is_empty() or (a.node as Node3D).position.distance_to(by) < (best.node as Node3D).position.distance_to(by)):
			best = a
	return best


func _is_him(view, a: Dictionary, who: String, actor: int) -> bool:
	if not is_instance_valid(a.get("node")) or a.get("dead", false) or int(a.get("actor", -1)) == actor:
		return false
	return _named_so(view, a, who)


func _named_so(view, a: Dictionary, who: String) -> bool:
	if not a.has("person_name"):
		a["person_name"] = String(view.ambient.storage.sno_info(int(a.get("actor", -1))).get("name", ""))
	return (String(a.person_name) + "_").begins_with(who + "_")


# The follower's own actor standing at a marker as well (Raheir of 1478540 phase 15: he comes at 1619469:220, where the set has the
# same actor under a condition that holds). Kept where a callback of the phase names that very marker.
func _his_double(r, a: Dictionary, actor: int, he: Dictionary) -> bool:
	if int(a.get("actor", -1)) != actor or is_same(a, he) or a.get("with_hero", false) or a.get("dead", false) or a.get("held", false) or not is_instance_valid(a.get("node")):
		return false
	var mk: String = r._placed_by(a)
	if mk != "" and r.phases.has(r.current):
		for cs in r.phases[r.current].get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				if r._marker_of(cb) == mk:
					return false
	return true


func _one_of_each(view, r, want: Dictionary) -> void:
	var hide := []
	for actor in want:
		if not out.has(actor) or out[actor].a == null:
			continue
		var who := person(String(view.ambient.storage.sno_info(actor).get("name", "")))
		for a in _of_person(view, who):
			if _is_him(view, a, who, actor) and not a.get("held", false) and not r.has_to_do_with(a) or _his_double(r, a, actor, out[actor].a):
				hide.append(a.node)
	for n in _hidden:
		if is_instance_valid(n) and not (n in hide):
			(n as Node3D).visible = true
	_hidden = hide.filter(func(n): return n in _hidden or (n as Node3D).visible)
	for n in _hidden:
		(n as Node3D).visible = false
