# A fight played through combat.gd without a window: the real records, stats.gd, combat.gd and
# quest_runner.gd's kill matching, with a stand-in scene (Arena below: actors on flat ground,
# straight-line paths, clips that are only names and lengths). What it shows, each with a line
# starting "check:":
#   1  a hero the player does not steer is left alone; a steered one is chased and bitten
#   2  the hero's blow: the hit reaction, then the death, the body's lying and fading
#   3  every class's basic attack against the same monster (hits to fell it, reach)
#   4  a kill as the quest's event 0: the actor, family and actor-group filters of a quest's
#      phases matched against monsters (quest_runner._matches, _groups_of)
#   5  experience and levels (stats.xp_to_next, kill_xp; combat.gain)
#   7  what kills leave (loot.gd), with `loot`
#  11  what the hero wears (stats.wear): none of it leaves every number as it was; life, armour,
#      resistances, damage, the core number and critical blows by made-up things
#  12  attack speed, the target's state, skill tags, weapon kinds, dodge, block
#   6  every class's skills: its kit's default loadout, and each skill's share, reach, cooldown,
#      costs and clip (stats.skills, combat.hero_skill)
#
# Run as a scene, so the project's autoloads stand (quest_runner.gd names Game):
#   Godot --headless --path <repo> res://viewer/checks/check_fight.tscn -- <game dir> <definitions.json> <monster actor> [quest=<quest>] [set=<marker set>] [skills=all] [loot] [monsters=<actor,actor>]
#
# A script error would leave it hanging: run it under `timeout`.
extends Node

const Combat = preload("res://viewer/combat.gd")
const HeroRes = preload("res://viewer/hero_resource.gd")     # (a constant of a function is not seen in its lambdas)
const Rules = preload("res://viewer/rules.gd")
const Runner = preload("res://viewer/quest_runner.gd")


# The scene's stand-in: what combat.gd asks of ambient.gd.
class Arena extends Node:
	var actors: Array = []
	var level := 1
	var stats
	var plays: Array = []   # [actor, clip] as played

	func add(actor: int, at: Vector3, clips: Array) -> Dictionary:
		var node := Node3D.new()
		add_child(node)
		node.position = at
		var player := AnimationPlayer.new()
		node.add_child(player)
		var lib := AnimationLibrary.new()
		for k in clips:
			var an := Animation.new()
			an.length = 1.0
			lib.add_animation(k, an)
		player.add_animation_library("", lib)
		var a := {"node": node, "player": player, "walk": false, "speed": 1.2, "radius": 0.45, "home": at,
			"path": PackedVector3Array(), "path_i": 0, "actor": actor, "held": false}
		actors.append(a)
		return a

	func harmable(a: Dictionary) -> bool:
		return not a.get("dead", false)

	func life_of(a: Dictionary) -> float:
		if not a.has("life_max"):
			a.life_max = stats.actor_life(int(a.get("actor", -1)), level)
			a.life = a.life_max
		return a.life_max

	func hurt(a: Dictionary, damage: float, _damage_type := 0, _from := Vector3.INF) -> void:
		if a.is_empty() or a.get("dead", false):
			return
		life_of(a)
		a.life = maxf(0.0, float(a.life) - damage)
		if float(a.life) > 0.0:
			return
		a.dead = true
		_play(a, "death")
		a.radius = 0.0
		a.walk = false

	var closed := false     # nothing leads anywhere: each search goes over so many places in vain
	var searches := 0
	func way_near(from: Vector3, dest: Vector3, most: int) -> Dictionary:
		searches += 1
		if closed:
			return {"path": PackedVector3Array(), "reached": false, "cut": true, "expanded": most}
		return {"path": PackedVector3Array([from, dest]), "reached": true, "cut": false, "expanded": 1}

	func _step(a: Dictionary, dt: float) -> void:
		var node: Node3D = a.node
		var to: Vector3 = (a.path as PackedVector3Array)[a.path_i] - node.position
		var d := float(a.speed) * dt
		if to.length() <= d:
			node.position += to
			a.path_i += 1
		else:
			node.position += to.normalized() * d

	func _play(a: Dictionary, name: String) -> void:
		if plays.is_empty() or plays[-1] != [int(a.actor), name]:
			plays.append([int(a.actor), name])

	func _face(_a: Dictionary, _m: Vector3) -> void:
		pass


# The hero's stand-in: the fields combat.gd reads of hero.gd.
class Hero extends Node3D:
	var radius := 0.4
	var life := 0.0
	var life_max := 0.0
	var level := 1
	var experience := 0
	var paragon_level := 0
	var paragon_experience := 0
	var controlled := true
	var down := false
	var combat = null
	var ambient = null


var failed := 0
func _say(ok: bool, text: String) -> void:
	if not ok:
		failed += 1
	print("check: %s %s" % ["ok  " if ok else "FAIL", text])


func _run(c: Combat, seconds: float, dt := 0.05) -> void:
	var t := 0.0
	while t < seconds:
		c.tick(dt)
		t += dt


func _ready() -> void:
	Rules.for_now("fight.godmode", 0)      # whatever the player set in DevTools
	var args := OS.get_cmdline_user_args()
	if args.size() < 3:
		push_error("usage: -- <game dir> <definitions.json> <monster actor> [quest=<quest>] [set=<marker set>] [skills=all]")
		get_tree().quit(2)
		return
	var s := SwStorage.new()
	if not s.open(args[0]) or not s.load_definitions(args[1]):
		print("cannot open: ", s.get_error())
		get_tree().quit(1)
		return
	var monster_actor := int(args[2])
	var quest := -1
	var marker_set := -1
	var all_skills := false
	var do_loot := false
	var more_monsters: Array = []
	for a in args.slice(3):
		if a.begins_with("quest="):
			quest = int(a.trim_prefix("quest="))
		elif a.begins_with("set="):
			marker_set = int(a.trim_prefix("set="))
		elif a == "skills=all":
			all_skills = true
		elif a == "loot":
			do_loot = true
		elif a.begins_with("monsters="):
			for x in a.trim_prefix("monsters=").split(",", false):
				more_monsters.append(int(x))
	var c := Combat.new(s)
	var st = c.stats
	var arena := Arena.new()
	arena.stats = st
	add_child(arena)
	var hero := Hero.new()
	add_child(hero)
	hero.life_max = st.player_life(1)
	hero.life = hero.life_max
	hero.combat = c
	c.attach(arena, hero)
	var m: Dictionary = c.monster(monster_actor)
	if m.is_empty() or (m.attack as Dictionary).is_empty():
		print("%d is no monster with an attack" % monster_actor)
		get_tree().quit(1)
		return
	var clips := ["idle", "walk", "run", "hit", "attack", "death"]
	var kills := []
	c.killed.connect(func(a): kills.append(a))

	# 1: left alone, then chased and bitten
	var a := arena.add(monster_actor, Vector3(6, 0, 0), clips)
	hero.controlled = false
	_run(c, 3.0)
	_say(String(c._fight(a).state) == "idle" and (a.node as Node3D).position.distance_to(Vector3(6, 0, 0)) < 0.01 and hero.life == hero.life_max,
		"a hero not steered: the monster 6 m away stays where it is for 3 s, state %s, hero life %.1f" % [c._fight(a).state, hero.life])
	hero.controlled = true
	_run(c, 0.2)
	_say(String(c._fight(a).state) == "chase", "a steered hero within %.0f m: state %s" % [c.AGGRO, c._fight(a).state])
	_run(c, 6.0)
	_say(hero.life < hero.life_max, "after 6 s it has reached him and bitten: hero life %.1f of %.1f, clips played %s" % [hero.life, hero.life_max, arena.plays.map(func(p): return p[1])])
	hero.controlled = false
	var life_then := hero.life
	var off_then := (a.node as Node3D).position.distance_to(Vector3(6, 0, 0))
	_run(c, 2.0)   # a swing in progress ends first, without its blow; at the globals' flRetreatSpeed it may be home by then, and a shooter may never have left it
	_say(String(c._fight(a).state) in ["home", "idle"] and (a.node as Node3D).position.distance_to(Vector3(6, 0, 0)) < maxf(off_then - 0.5, 0.1) and hero.life == life_then, "the hero taken from the player (a talk, a cutscene): 2 s later state %s, it walks back; hero life %.1f, as it was" % [c._fight(a).state, hero.life])
	_run(c, 10.0)
	_say(String(c._fight(a).state) == "idle" and (a.node as Node3D).position.distance_to(Vector3(6, 0, 0)) < 0.1, "10 s later: state %s, %.2f m from its place" % [c._fight(a).state, (a.node as Node3D).position.distance_to(Vector3(6, 0, 0))])
	hero.controlled = true

	# 1b: nothing leads to him: asked once while he stands, one monster a frame, and no monster turns on him and lets go in turns
	hero.controlled = false
	_run(c, 12.0)
	hero.controlled = true
	var others := [arena.add(monster_actor, Vector3(7, 3, 0), clips), arena.add(monster_actor, Vector3(7, -3, 0), clips)]
	arena.closed = true
	arena.searches = 0
	var most_a_frame := 0
	for i in 200:
		var had := arena.searches
		c.tick(0.05)
		most_a_frame = maxi(most_a_frame, arena.searches - had)
	_say(arena.searches == 3 and most_a_frame == 1, "no way to the hero, 3 monsters, 10 s: %d searches, at most %d a frame" % [arena.searches, most_a_frame])
	arena.searches = 0
	c._fight(a).home = Vector3(500, 0, 0)     # too far from its place, and no way back
	var stood: Vector3 = (a.node as Node3D).position      # (a shooter goes round him between two shots, so not where it is 10 s later)
	_run(c, 10.0)
	_say(arena.searches <= 3 and (c._fight(a).home as Vector3).distance_to(stood) < 0.1, "no way home either: %d searches in 10 s, its place is where it stood" % arena.searches)
	arena.closed = false
	hero.controlled = false
	_run(c, 12.0)
	for o in others:
		(o.node as Node3D).visible = false
	hero.controlled = true

	# 2: the hit reaction, the death, the body
	var classes := []
	for e in s.toc_entries(74):
		var r = JSON.parse_string(s.record_json(int(e.id)))
		if r is Dictionary:
			for k in ["snoActorMale", "snoActorFemale"]:
				if r.get(k) is Dictionary and int(r[k].get("sno", -1)) > 0:
					classes.append([String(r[k].get("name", "?")), int(r[k].sno)])
	var first: Dictionary = c.hero_attack(int(classes[0][1])) if not classes.is_empty() else {}
	if first.is_empty():
		print("no player class with a basic attack")
		get_tree().quit(1)
		return
	(a.node as Node3D).position = Vector3(1, 0, 0)
	var life_before: float = arena.life_of(a)
	var dealt: float = c.strike(a, first, 1)
	if not a.get("dead", false):
		_say(String(a.fight.state) == "hit" and (a.player as AnimationPlayer).current_animation == "hit",
			"%s's first blow takes %.1f of %.1f: state %s, clip %s, free again in %.2f s" % [classes[0][0], dealt, life_before, a.fight.state, (a.player as AnimationPlayer).current_animation, float(a.fight.t)])
		_run(c, float(a.fight.t) + 0.1)
		_say(String(a.fight.state) != "hit", "after the reaction: state %s" % a.fight.state)
	var hits := 1
	while not a.get("dead", false) and hits < 50:
		c.strike(a, first, 1)
		hits += 1
	_say(a.get("dead", false) and kills.size() == 1 and String(a.fight.state) == "dead", "dead after %d blows; `killed` raised %d time(s); the body lies %.1f s, fades over %.1f s" % [hits, kills.size(), float(m.corpse_stay), float(m.corpse_fade)])
	_run(c, float(m.corpse_stay) - 0.5)
	_say((a.node as Node3D).visible, "%.1f s after the death the body is still there" % (float(m.corpse_stay) - 0.5))
	_run(c, float(m.corpse_fade) + 1.0)
	_say(not (a.node as Node3D).visible or float(m.corpse_fade) <= 0.0, "%.1f s later it is %s" % [float(m.corpse_fade) + 1.0, "gone" if not (a.node as Node3D).visible else "still there (no fade time on its record)"])

	# 3: every class's basic attack
	for cl in classes:
		var b: Dictionary = c.hero_attack(int(cl[1]))
		if b.is_empty():
			_say(false, "%s %d: no basic attack" % cl)
			continue
		hero.experience = 0
		hero.level = 1
		var t := arena.add(monster_actor, Vector3(1, 0, 0), clips)
		var n := 0
		var sum := 0.0
		while not t.get("dead", false) and n < 50:
			sum += c.strike(t, b, 1)
			n += 1
		(t.node as Node3D).visible = false
		_say(t.get("dead", false) and int(b.anim) > 0 and float(b.hit_at) >= 0.0, "%s: %s fells it in %d blows (%.1f dealt of %.1f), reach %.1f m%s, clip %d, the blow at %.3f s" % [
			cl[0], b.name, n, sum, float(t.life_max), float(b.reach), " (from afar)" if b.ranged else "", int(b.anim), float(b.hit_at)])

	# 4: kills as quest events
	if quest > 0:
		var q = JSON.parse_string(s.record_json(quest))
		var runner = Runner.new()
		runner.storage = s
		runner.hero = hero
		if marker_set > 0:
			var lay: Dictionary = s.marker_sets_layout([marker_set])
			var mk := {}
			for mm in lay.get("markers", []):
				mk["%d:%d" % [int(mm.layer), int(mm.id)]] = {"position": mm.position, "sno": int(mm.sno), "name": ""}
			runner.markers = mk
			var grouped := 0
			var shown := {}
			for pm in c.placements(JSON.parse_string(s.record_json(marker_set))).monsters:
				var key := "%d:%d" % [marker_set, int(pm.id)]
				if not mk.has(key):
					continue
				var fake := {"actor": int(pm.actor), "node": Node3D.new(), "home": mk[key].position}
				var g: Array = runner._groups_of(fake)
				(fake.node as Node3D).free()
				if str(g) != str(pm.groups):
					_say(false, "marker %s: groups %s, the marker's own %s" % [key, g, pm.groups])
				if not g.is_empty():
					grouped += 1
					shown[str(g)] = int(shown.get(str(g), 0)) + 1
			_say(true, "marker set %d: %d markers read; monsters with actor groups: %d %s" % [marker_set, mk.size(), grouped, shown])
			# every marker of the set that names groups (a spawner's too), found again from its place
			var named := 0
			var found := 0
			for m2 in JSON.parse_string(s.record_json(marker_set)).get("tMarkerSet", []):
				var base = m2.get("ptBase") if m2 is Dictionary else null
				var server = base[0].get("ptServerData") if base is Array and not base.is_empty() and base[0] is Dictionary else null
				if not (server is Array) or server.is_empty() or not (server[0] is Dictionary) or (server[0].get("arActorGroups", []) as Array).is_empty():
					continue
				var key2 := "%d:%d" % [marker_set, int(m2.get("nID", -1))]
				if not mk.has(key2):
					continue
				named += 1
				var fake2 := {"actor": int(mk[key2].sno), "node": Node3D.new(), "home": mk[key2].position}
				if str(runner._groups_of(fake2)) == str(server[0].arActorGroups):
					found += 1
				(fake2.node as Node3D).free()
			_say(named == found, "marker set %d: %d markers name actor groups; %d of them found again from the actor's place with the same groups" % [marker_set, named, found])
		if q is Dictionary:
			var fam := int(m.get("family", -1))
			for ph in q.get("arQuestPhases", []):
				for cs in ph.get("arCallbackSets", []):
					for cb in cs.get("arCallbacks", []):
						var mm: Dictionary = cb.get("tScriptMessageMap", {})
						if int(mm.get("eEventType", -1)) != 0:
							continue
						var want := []
						for f in mm.get("arEventFilters", []):
							for pf in f.get("pMessageFilter", []):
								if pf is Dictionary:
									for k in ["snoActor", "snoMonsterFamily", "gbidActorGroup"]:
										if pf.has(k):
											want.append("%s %s" % [k, pf[k].get("name", pf[k]) if pf[k] is Dictionary else pf[k]])
						var group_wanted := ""
						for w in want:
							if String(w).begins_with("gbidActorGroup "):
								group_wanted = String(w).trim_prefix("gbidActorGroup ")
						var own: bool = runner._matches(mm, {"actor": monster_actor, "family": fam, "groups": []})
						var grouped_one: bool = runner._matches(mm, {"actor": monster_actor, "family": fam, "groups": [group_wanted]})
						var other: bool = runner._matches(mm, {"actor": -5, "family": -5, "groups": ["0x0"]})
						_say(not other or want.is_empty(), "quest %d phase %d kill callback %d (needs %d) asks %s: the monster %d of family %d counts: %s; with that group: %s; a stranger: %s" % [
							quest, int(ph.get("dwUID", -1)), int(cb.get("dwUID", -1)), int(cb.get("nNeeded", 1)), want, monster_actor, fam, own, grouped_one, other])
		runner.free()

	# 5: experience
	hero.level = 1
	hero.experience = 0
	hero.life_max = st.player_life(1)
	hero.life = 1.0
	var need: int = st.xp_to_next(1)
	var per: int = st.kill_xp(1)
	print("experience: level 1 needs %d, 2 needs %d, 3 needs %d; the table's last level %d; a kill at level 1 gives %d (ours: 1/%d of the level)" % [need, st.xp_to_next(2), st.xp_to_next(3), st.level_cap(), per, int(Rules.num("fight.kills_for_level", 10.0))])
	var k2 := 0
	while hero.level == 1 and k2 < 1000:
		var t2 := arena.add(monster_actor, Vector3(1, 0, 0), clips)
		while not t2.get("dead", false):
			c.strike(t2, first, 1)
		(t2.node as Node3D).visible = false
		k2 += 1
	_say(hero.level == 2 and hero.life == st.player_life(2) and arena.level == 2, "level 2 after %d kills: experience %d of %d, life %.1f of %.1f (level 2's: %.1f), monsters' level %d" % [
		k2, hero.experience, st.xp_to_next(2), hero.life, hero.life_max, st.player_life(2), arena.level])
	# monsters that stood unhurt before the level rise with it; a wounded one does not
	hero.level = 1
	hero.experience = 0
	arena.level = 1
	var fresh := arena.add(monster_actor, Vector3(30, 0, 0), clips)
	var hurt_one := arena.add(monster_actor, Vector3(40, 0, 0), clips)
	var l1: float = arena.life_of(fresh)
	arena.life_of(hurt_one)
	arena.hurt(hurt_one, 1.0)
	c.gain(st.xp_to_next(1))
	_say(hero.level == 2 and arena.life_of(fresh) == st.actor_life(monster_actor, 2) and arena.life_of(hurt_one) == l1, "after the hero's level 2: an unhurt monster's life %.1f -> %.1f (level 2's: %.1f), a wounded one keeps %.1f of %.1f" % [
		l1, arena.life_of(fresh), st.actor_life(monster_actor, 2), float(hurt_one.life), float(hurt_one.life_max)])
	# a boss's life: the record's own number (Lilith 60), else the rule (Andariel's record says nothing: 4.75)
	var plain: float = st.health_base * float(st._rows.get(10, {}).get("flMonsterHPScalar", 1.0))
	var own := [st.own_share(4.75, 4.75), st.own_share(30.0, 4.75), st.own_share(0.0, 1.33)]
	_say(own == [0.0, 30.0, 0.0] and is_equal_approx(st.actor_life(420318, 10), plain * 30.0) and is_equal_approx(st.blow_share(420318), 1.0),
		"a boss lives 30 plain monsters' lives: %s, Andariel %.0f, a plain one %.0f" % [own, st.actor_life(420318, 10), plain])
	(fresh.node as Node3D).visible = false
	(hurt_one.node as Node3D).visible = false
	hero.level = st.level_cap() - 1
	hero.experience = 0
	c.gain(st.xp_to_next(hero.level))
	_say(hero.level == st.level_cap() and hero.experience == 0 and hero.paragon_level == 0 and hero.paragon_experience == 0, "the last level is reached: %d, experience %d" % [hero.level, hero.experience])
	var told := []
	c.paragon_levelled.connect(func(l): told.append(l))
	c.gain(st.paragon_to_next(0) + 5)
	_say(hero.level == st.level_cap() and hero.experience == 0 and hero.paragon_level == 1 and hero.paragon_experience == 5 and told == [1], "past it paragon counts: level 1 needed %d, now paragon %d, experience %d, told %s" % [st.paragon_to_next(0), hero.paragon_level, hero.paragon_experience, told])
	hero.level = st.level_cap() - 1
	hero.paragon_level = 0
	hero.paragon_experience = 0
	c.gain(st.xp_to_next(hero.level) + 7)
	_say(hero.level == st.level_cap() and hero.paragon_level == 0 and hero.paragon_experience == 7, "what is left over at the last level goes to paragon: %d" % hero.paragon_experience)
	_say(st.kill_xp(100) == st.kill_xp(st.level_cap()) and st.kill_xp(100) > 0, "a hero saved above the last level still earns: %d a kill" % st.kill_xp(100))

	# 6: skills
	var seen_class := {}
	for cl in classes:
		var sk: Dictionary = st.skills(int(cl[1]))
		if sk.is_empty():
			_say(false, "%s: no skill kit" % cl[0])
			continue
		var load_names := []
		for sno in sk.loadout:
			load_names.append(String(s.sno_info(int(sno)).get("name", "?")))
		print("skills of %s: kit %d, resource %d, %d skills, a new hero's bar %s" % [cl[0], int(sk.kit), int(sk.resource), (sk.skills as Array).size(), load_names])
		var list: Array = sk.skills if all_skills and not seen_class.has(int(sk.kit)) else (sk.skills as Array).filter(func(e): return int(e.power) in sk.loadout)
		seen_class[int(sk.kit)] = true
		var with_clip := 0
		for e in list:
			var u: Dictionary = c.hero_skill(int(cl[1]), int(e.power))
			if u.is_empty():
				_say(false, "  %s: cannot be read" % e.name)
				continue
			if int(u.anim) > 0:
				with_clip += 1
			print("  %s (%d) from level %d: share %.3f -> %.1f to %.1f at level 1, reach %.1f%s, cooldown %.1f s, charges %d, costs %s, clip %d the blow at %.3f s" % [
				e.name, int(e.power), int(e.level), float(u.scalar), st.hit_damage(u, 1, 0.0), st.hit_damage(u, 1, 1.0), float(u.reach), " (from afar)" if u.ranged else "",
				float(u.cooldown), int(u.charges), u.costs, int(u.anim), float(u.hit_at)])
		if list.is_empty():
			print("  (its kit names no default loadout: the bar starts empty)")
		else:
			_say(with_clip > 0, "%s: %d of %d skills shown have a clip in the sets held" % [cl[0], with_clip, list.size()])
	# 8: the hero's fall and return (combat.gd _hero_falls, ours)
	for old in arena.actors:
		old["dead"] = true
		old["fight"] = {"state": "dead", "t": 0.0, "fade": 0.0, "fade_left": 0.0}
	hero.level = 1
	arena.level = 1
	hero.life_max = st.player_life(1)
	hero.life = 1.0
	hero.controlled = true
	hero.position = Vector3(200, 0, 0)
	c.attach(arena, hero)
	var fell := [0, 0]
	c.hero_died.connect(func(): fell[0] += 1)
	c.hero_revived.connect(func(): fell[1] += 1)
	hero.position = Vector3(210, 0, 0)
	var biter := arena.add(monster_actor, Vector3(211.5, 0, 0), clips)
	_run(c, 4.0)
	_say(fell[0] == 1 and hero.down and hero.life <= 0.0, "a hero with 1 life is bitten: `hero_died` %d time(s), down %s, the monster then %s" % [fell[0], hero.down, c._fight(biter).state])
	var wait: float = c._hero_down
	_run(c, wait + 0.5)
	_say(fell[1] == 1 and not hero.down and hero.life == hero.life_max and hero.position == Vector3(200, 0, 0), "%.1f s later: `hero_revived` %d, life %.0f of %.0f, at %s (where the scene began)" % [
		wait + 0.5, fell[1], hero.life, hero.life_max, hero.position])
	biter["dead"] = true
	biter["fight"] = {"state": "dead", "t": 0.0, "fade": 0.0, "fade_left": 0.0}

	# 13: a placed fight's ground (combat.gd arena): asleep until the trigger, the ring as leash
	hero.life_max = 1e6
	hero.life = 1e6
	hero.position = Vector3(400, 0, 0)
	var boss := arena.add(monster_actor, Vector3(405, 0, 0), clips)
	c.arena(boss, [Vector3(400, 5, 0), Vector3(410, 5, 0), Vector3(400, -5, 0), Vector3(410, -5, 0)], Vector3(396, 0, 0), 2.0)
	_run(c, 2.0)
	var slept: bool = String(c._fight(boss).state) == "idle"
	hero.position = Vector3(396.5, 0, 0)
	_run(c, 1.0)
	var woke: bool = bool(boss.arena.awake) and String(c._fight(boss).state) != "idle"
	hero.position = Vector3(405, 30, 0)
	_run(c, 4.0)
	_say(slept and woke and String(c._fight(boss).state) in ["home", "idle"], "a placed fight: 5 m from the hero it sleeps (%s); it wakes when he steps into the trigger (%s); it lets go when he leaves the ring (state %s)" % [slept, woke, c._fight(boss).state])
	boss["dead"] = true
	boss["fight"] = {"state": "dead", "t": 0.0, "fade": 0.0, "fade_left": 0.0}

	# 9: a monster's attacks (combat.gd _pick_attack): each damaging power of its records
	for other in ([monster_actor] + more_monsters):
		var mm: Dictionary = c.monster(int(other))
		if mm.is_empty():
			print("check: %d is no monster" % int(other))
			continue
		var lines := []
		var its_clips := ["idle", "walk", "run", "hit", "death"]
		for at in mm.attacks:
			lines.append("%s (%s: share %.3f, reach %.1f, cooldown %.1f)" % [at.name, at.slot, float(at.scalar), float(at.reach), float(at.cooldown)])
			its_clips.append(String(at.slot))
		hero.life_max = 1e6
		hero.life = 1e6
		hero.position = Vector3(300, 0, 0)
		var fighter := arena.add(int(other), Vector3(301.2, 0, 0), its_clips)
		var used := {}
		var t := 0.0
		while t < 30.0:
			c.tick(0.05)
			t += 0.05
			if String(c._fight(fighter).state) == "swing":
				used[String(c._fight(fighter).atk.name)] = true
		var usable := 0
		for at in mm.attacks:
			if float(at.reach) > 0.0:
				usable += 1
		_say(used.size() >= 1, "%d has %d attack(s): %s; in 30 s it used %s" % [int(other), (mm.attacks as Array).size(), "; ".join(lines), used.keys()])
		fighter["dead"] = true
		fighter["fight"] = {"state": "dead", "t": 0.0, "fade": 0.0, "fade_left": 0.0}

	# 11: the levels the skills open at, from the kit's tree (stats.gd skills)
	for cl in classes:
		var kt: Dictionary = st.skills(int(cl[1]))
		var from_tree := 0
		var lv := []
		for sk in kt.skills:
			if sk.get("in_tree", false):
				from_tree += 1
			lv.append("%s %d" % [sk.name, int(sk.level)])
		_say(from_tree > 0, "%s: %d of %d skills have a tree node; opens at: %s" % [cl[0], from_tree, (kt.skills as Array).size(), ", ".join(lv.slice(0, 12))])
		if String(cl[0]).ends_with("F"):
			continue

	# 12: the weapon held (items.gd weapon_hit) against the stand-in: blows to fell the monster
	if do_loot:
		var its = load("res://viewer/items.gd").new(s)
		for cl in classes:
			var cid: int = int(st.class_of(int(cl[1])).get("id", -1))
			var use: Dictionary = c.hero_attack(int(cl[1]))
			var held := {}
			for e in its.starting_items(cid):
				var inst: Dictionary = its.roll(int(e.sno), 1, 1)
				if its.weapon_hit(inst).y > 0.0 and held.is_empty():
					held = inst
			var life1: float = st.actor_life(monster_actor, 1)
			st.weapon_hit = Vector2.ZERO
			var d_old: float = st.hit_damage(use, 1)
			st.weapon_hit = its.weapon_hit(held) if not held.is_empty() else Vector2.ZERO
			var d_new: float = st.hit_damage(use, 1)
			st.weapon_hit = Vector2.ZERO
			print("check: weapon  %s holds %s %s: a basic blow %.1f (stand-in %.1f) of the monster's %.1f life: %d blows (stand-in %d)" % [cl[0], held.get("name", "nothing"),
				its.weapon_hit(held) if not held.is_empty() else Vector2.ZERO, d_new, d_old, life1, int(ceil(life1 / maxf(d_new, 0.001))), int(ceil(life1 / maxf(d_old, 0.001)))])

	# 10: the bar (hero.gd skills): level, cooldown and resource gates, with the real hero script
	for cl in classes.slice(0, 3):
		var h = load("res://viewer/hero.gd").new()
		var kit: Dictionary = st.skills(int(cl[1]))
		h.set_resource(int(kit.get("resource", -1)))
		var bar := []
		var by_level: Array = (kit.skills as Array).duplicate()
		by_level.sort_custom(func(x, y): return int(x.level) < int(y.level))
		for sk in by_level:
			var use: Dictionary = c.hero_skill(int(cl[1]), int(sk.power))
			if use.is_empty() or float(use.get("scalar", 0.0)) <= 0.0:
				continue
			use["level"] = int(sk.level)
			bar.append(use)
			if bar.size() >= 4:
				break
		h.skills = bar
		var said := []
		var good := true
		for sl in bar.size():
			h.level = 1
			h.resource = 0.0
			var empty: String = h.skill_block(sl)
			h.level = 100
			h.resource = h.resource_max
			var full: String = h.skill_block(sl)
			var cost: Dictionary = h.skill_cost(sl)
			# with everything held only "busy" may stop it (no scene here)
			good = good and full == "busy" and (empty in ["level", "resource", "busy"]) and (float(cost.least) <= 0.0 or int(bar[sl].level) > 1 or empty == "resource")
			said.append("%s (level %d, cost %.0f, cooldown %.1f): at level 1 with none \"%s\", at 100 with all \"%s\"" % [bar[sl].name, int(bar[sl].level), float(cost.cost), float(bar[sl].get("cooldown", 0.0)), empty, full])
		_say(good and not bar.is_empty(), "%s bar, resource %d of most %.0f: %s" % [cl[0], h.resource_type, h.resource_max, "; ".join(said)])
		h.free()

	# 7: what kills leave (loot.gd, ours): gold to the purse, things to the bag
	if do_loot:
		var items = load("res://viewer/items.gd").new(s)
		var class_sno: int = int(st.class_of(int(classes[0][1])).get("id", -1))
		var inv = load("res://viewer/inventory.gd").new(s, items, class_sno, 1)
		var vend = load("res://viewer/vendors.gd").new(s, items)
		var loot = load("res://viewer/loot.gd").new(vend, inv, class_sno)
		loot.rng.seed = 7
		var names := []
		loot.dropped.connect(func(_a, _g, it):
			if not it.is_empty():
				names.append("%s (%s)" % [it.get("name", "?"), it.get("quality_name", "?")]))
		var n_kills := 200
		for i in n_kills:
			loot.on_killed({"actor": monster_actor}, 1)
		# a wall and a barricade name no treasure class; the monster of the check does
		var had: int = loot.given_gold + loot.given_items + loot.given_potions
		for thing in [976098, 1005874]:
			var wall: Dictionary = c.monster(thing)
			for i in 50:
				loot.on_killed({"actor": thing, "gives": wall.get("gives", true)}, 1)
			_say(not bool(wall.get("gives", true)) and loot.given_gold + loot.given_items + loot.given_potions == had, "%d (%s) leaves nothing: its record names no treasure class" % [thing, s.sno_info(thing).get("name", "")])
		_say(bool(c.monster(monster_actor).get("gives", false)), "the monster %d names one" % monster_actor)
		_say(inv.gold() == loot.given_gold and loot.given_gold > 0 and loot.given_items > 0, "%d kills at level 1 leave %d gold (the purse holds %d) and %d things in the bag: %s" % [
			n_kills, loot.given_gold, inv.gold(), loot.given_items, ", ".join(names.slice(0, 8))])
	# a shot from afar lands when its missile comes
	_flight_count(c, arena, hero, monster_actor, clips)
	# those who go with the hero are struck too
	_allies_count(c, arena, hero, monster_actor, clips)
	# 11: what the hero wears counts (stats.wear): made-up things with round numbers, the game's formulas
	_attributes_count(c, st, arena, hero, first, monster_actor, clips)

	# 12: attack speed, the target's state, skill tags, weapon kinds, dodge and block
	_states_count(c, st, arena, hero, classes, monster_actor, clips)

	# 13: what the powers of things, legendary nodes and glyphs give
	_powers_count(c, st, classes)

	# 14: what they give for some seconds after an event
	_powers_last(c, st, arena, hero, first, monster_actor, clips)

	# 15: the resource, costs, cooldowns and charges, and the runes' words
	_resource_count(c, st, arena, hero, classes, monster_actor, clips)

	# 16: what blows leave behind (states.gd), and the runes' excess
	_lays_count(c, st, arena, hero, classes, monster_actor, clips)
	_passives_count(st, classes)
	_ranks_count(c, st, classes)
	_upgrades_count(c, st, classes)
	_texts_count(c, st, classes)
	_evade_count(c, st, arena, hero, classes, monster_actor, clips)
	_no_reads(c, arena, hero, first, [monster_actor] + more_monsters, clips)
	print("check: %s" % ("all passed" if failed == 0 else "%d FAILED" % failed))
	get_tree().quit(0 if failed == 0 else 1)


func _thing(lines: Array, armor := 0) -> Dictionary:   # lines: [name, value, parameter]
	var e := {"attributes": [], "values": [], "params": []}
	for l in lines:
		e.attributes.append(l[0])
		e.values.append(l[1])
		e.params.append(l[2] if l.size() > 2 else -1)
	return {"base": {"armor": armor} if armor > 0 else {}, "affixes": [e]}


func _near(got: float, want: float, text: String) -> void:
	_say(absf(got - want) <= 1e-3 * maxf(1.0, absf(want)), "%s: %.4f (wanted %.4f)" % [text, got, want])


func _attributes_count(c: Combat, st, arena: Arena, hero: Hero, first: Dictionary, monster_actor: int, clips: Array) -> void:
	var own := {"Strength": 10.0, "Intelligence": 7.0, "Willpower": 7.0, "Dexterity": 8.0}
	var kinds := [{"damage_type": 0, "scalar": 1.0}, {"damage_type": 1, "scalar": 1.0}]
	var plain := []
	for level in [1, 30, 70]:
		st.given = {}
		st.core = {}
		st.core_main = ""
		plain.append([st.hit_damage(first, level, 0.3), st.hero_life(level), st.monster_damage(0.02, level) * st.let_through(level, 1)])
	var classes := 0
	for e in st.storage.toc_entries(74):
		st.wear([], own, int(e.id))
		classes += 1 if st.core_main != "" else 0
		var same := true
		for i in 3:
			var level: int = [1, 30, 70][i]
			same = same and st.hit_damage(first, level, 0.3) == plain[i][0] and st.hero_life(level) == plain[i][1] and st.hero_life(level) == st.player_life(level) \
				and st.monster_damage(0.02, level) * st.let_through(level, 1) == plain[i][2] and st.crit_chance(first) == 0.0
		if not same:
			_say(false, "class %d with nothing worn: the numbers differ from those without attributes" % int(e.id))
	_say(classes >= 8, "nothing worn: blow, life and hurt as before, with no critical ones; %d classes name the core number of their damage" % classes)
	# life: (50 + 6 + 4) * 1.1 * 1 by Default_HP_Max_Total
	st.wear([_thing([["Flat_Hitpoints_Max_Bonus", 6.0]]), _thing([["Flat_Hitpoints_Max_Bonus_Unscaled_By_Player_Health", 4.0], ["Hitpoints_Max_Percent_Bonus", 0.1]])], own)
	_near(st.hero_life(1), (st.player_life(1) + 10.0) * 1.1, "life with +6, +4 and 10 %")
	hero.level = 1
	hero.life_max = st.player_life(1)
	hero.life = hero.life_max * 0.5
	c.worn_changed()
	_near(hero.life, st.hero_life(1) * 0.5, "a hero at half his life stays at half when his things change")
	# armour: the level row's own expected armour takes half; by two things, one with a percentage
	for level in [1, 30, 70]:
		var row: Dictionary = st._rows[level]
		var want := int(row.nPlayerEstimatedArmor)
		st.wear([_thing([], want - want / 2), _thing([], want / 2)], own)
		_say(absf(st.let_through(level, 0) - 0.5) < 0.005 and is_equal_approx(st.let_through(level, 0), st.let_through(level, 3)),
			"level %d, the row's expected armour %d: a hit of any kind goes through at %.3f" % [level, want, st.let_through(level, 0)])
	var damp := float(st._rows[1].nArmorDampingFactor)
	st.wear([_thing([["Armor_Bonus", 20.0], ["Armor_Percent", 0.5]], 60)], own)
	_near(st.let_through(1), 1.0 - 0.9 * 120.0 / (120.0 + damp), "armour (60 + 20) * 1.5")
	# resistance: fire alone, and all together with a percentage
	var rdamp := float(st._rows[1].nResistanceDampingFactor)
	st.wear([_thing([["Resistance", 12.0, 1]])], own)
	_near(st.let_through(1, 1), 1.0 - 0.9 * 12.0 / (12.0 + rdamp), "fire resistance 12 against fire")
	_near(st.let_through(1, 3), 1.0, "fire resistance against cold")
	st.wear([_thing([["Resistance", 10.0, 1], ["Resistance_All", 4.0], ["Resistance_All_Bonus", 6.0], ["Resistance_Bonus_Percent", 0.5, 1]])], own)
	_near(st.let_through(1, 1), 1.0 - 0.9 * 30.0 / (30.0 + rdamp), "resistance (10 + 4 + 6) * 1.5 against fire")
	_near(st.let_through(1, 3), 1.0 - 0.9 * 10.0 / (10.0 + rdamp), "resistance 4 + 6 against cold")
	st.wear([_thing([["Damage_Reduction", 0.1]]), _thing([["Damage_Reduction", 0.2]], 75)], own)
	_near(st.let_through(1), 0.9 * 0.8 * (1.0 - 0.9 * 75.0 / (75.0 + damp)), "two reductions and armour")
	# damage: plain lines add, multiplying ones multiply
	st.wear([_thing([["Damage_Percent_All_From_Skills", 0.2]]), _thing([["Damage_Percent_All_From_Skills", 0.1], ["Damage_Type_Percent_Bonus", 0.1, 1], ["NonPhysical_Damage_Percent_Bonus", 0.1]])], own)
	_near(st.damage_factor(kinds[0], 1), 1.3, "20 % and 10 % of all damage, a physical blow")
	_near(st.damage_factor(kinds[1], 1), 1.5, "the same with 10 % fire and 10 % non-physical, a fire blow")
	st.wear([_thing([["Damage_Percent_All_From_Skills", 0.2], ["Multiplicative_Damage_Percent_All_From_Skills", 0.5]]), _thing([["Multiplicative_Damage_Percent_All_From_Skills", 0.1]])], own)
	_near(st.damage_factor(kinds[0], 1), 1.2 * 1.5 * 1.1, "20 % added, 50 % and 10 % multiplied")
	# attributes that name their elements: each of them alone, and beside a line of the same kind with a parameter
	_say(not st._named_elements.is_empty(), "attributes that name their elements: %s" % st._named_elements)
	for n in st._named_elements:
		var base: String = st._named_elements[n][0]
		var of: Array = st._named_elements[n][1]
		st.wear([_thing([[n, 0.2], [base, 0.1, of[0]]])], own)
		for t in 7:
			_near(st._gives(base, t), (0.2 if of.has(t) else 0.0) + (0.1 if t == of[0] else 0.0), "%s on element %d" % [n, t])
	st.wear([_thing([["Bucketed_Multiplicative_Damage_Type_FireHoly", 0.2]])], own)
	_near(st.damage_factor({"power": 1, "damage_type": 1}, 1), 1.2, "a ruby's 20 %, a fire blow")
	_near(st.damage_factor({"power": 1, "damage_type": 6}, 1), 1.2, "the same, a holy one")
	_near(st.damage_factor({"power": 1, "damage_type": 0}, 1), 1.0, "the same, a physical one")
	# the core number, by the table's formula of its total
	st.wear([_thing([["Strength", 40.0], ["Plus_All_Stats", 10.0], ["Strength_Percent_Bonus", 0.5]])], own)
	st.core_main = "Strength"
	st.core_scalar = 1.25
	var per: float = 1.25 * Rules.num("fight.core_damage_per_point", 0.001)
	_near(st.damage_factor(kinds[0], 1), (1.0 + per * 90.0) / (1.0 + per * 10.0), "strength (10 + 40 + 10) * 1.5 against his own 10")
	# critical blows: always one with a chance of 1, none without
	st.wear([_thing([["Crit_Percent_Bonus", 0.25], ["Crit_Damage_Percent", 0.5]])], own)
	_near(st.crit_chance(kinds[0]), 0.25 + Rules.num("fight.crit_base", 0.0), "the chance of a critical blow")
	_near(st.crit_factor(kinds[0]), 1.5 * (1.0 + st.crit_damage), "its size")
	st.wear([_thing([["Crit_Percent_Bonus", 1.0]])], own)
	var a := arena.add(monster_actor, Vector3(1, 0, 0), clips)
	arena.life_of(a)
	a.life_max = 1e9
	a.life = 1e9
	var least := INF
	for i in 20:
		least = minf(least, c.strike(a, first, 1))
	_say(least > st.hit_damage(first, 1, 0.0) * (1.0 + st.crit_damage) - 1e-3, "20 blows with a chance of 1: the least %.1f, a plain one is at least %.1f" % [least, st.hit_damage(first, 1, 0.0)])
	(a.node as Node3D).visible = false
	# the monster's blow in the fight itself: the armour takes its share of the life lost
	var atk: Dictionary = c.monster(monster_actor).attack.merged({"spread": 0.0}, true)      # (two blows are laid beside each other)
	var lost := []
	for things in [[], [_thing([], 75)]]:
		st.wear(things, own)
		hero.life_max = 1000.0
		hero.life = 1000.0
		c._blow(a, atk)
		lost.append(1000.0 - hero.life)
	_near(lost[1], lost[0] * st.let_through(1, int(atk.get("damage_type", 0))), "a monster's blow of %.2f in armour 75" % lost[0])
	var wide := [INF, 0.0]
	st.wear([], own)
	for i in 40:
		hero.life = 1000.0
		c._blow(a, atk.merged({"spread": 0.2}, true))
		wide = [minf(wide[0], 1000.0 - hero.life), maxf(wide[1], 1000.0 - hero.life)]
	_say(wide[0] >= lost[0] * 0.8 - 1e-3 and wide[1] <= lost[0] * 1.2 + 1e-3 and wide[1] > wide[0] * 1.05, "40 blows with a spread of 0.2: %.2f to %.2f round %.2f" % [wide[0], wide[1], lost[0]])
	st.wear([])


# Every power whose description was read, worn alone: each of its lines must change the sums by its number
# where it fits (made-up blow and state that have all it asks for) and by nothing where it does not.
func _powers_count(c: Combat, st, classes: Array) -> void:
	const Lines = preload("res://viewer/power_lines.gd")
	st.wear([])
	st.hold({})
	var file: String = Lines.path(st.storage, "plpl")
	var from: Dictionary = Lines.lines(st.storage)
	_say(file != "" and from.size() > 100, "%d powers whose description gives something all the time" % from.size())
	var by := {}
	var lines := 0
	var wrong := []
	for id in from:
		var is_affix := (from[id] as Array).any(func(l): return l.has("f"))
		var thing := {"affixes": [{"sno": id, "attributes": ["Affix_Value_1", "Affix_Value_2"], "values": [0.4, 0.3], "params": [-1, -1]}]} if is_affix else {"powers": [id]}
		st.wear([thing, thing])        # the same twice counts once
		if st.told.size() + st.timed.size() != (from[id] as Array).size():
			wrong.append("%d: %d lines of %d" % [id, st.told.size() + st.timed.size(), (from[id] as Array).size()])
			continue
		for l in st.told:
			lines += 1
			by[l.what] = int(by.get(l.what, 0)) + 1
			if not is_finite(float(l.v)) or float(l.v) <= 0.0:
				wrong.append("%d: %s %s" % [id, l.what, l.v])
			if Lines.PLAIN.has(l.what):
				continue
			var t := int(l.elements[0]) if l.has("elements") else 1
			var blow := {"power": int(l.powers[0]) if l.has("powers") else 77, "damage_type": t, "tags": [int(l.tags[0]) if l.has("tags") else 5]}
			var state := {"near": true, "elite": false, "low": false, "high": true, "own_low": false, "own_high": false}
			for w in l.get("when", []):
				var one := String(w).get_slice("|", 0)
				if one in ["far", "not_high"]:
					state["near" if one == "far" else "high"] = false
				else:
					state[one] = true
			st.met = l.get("weapons", [])
			st.own_now = {"stack:" + String(l.per_stack): 1} if l.has("per_stack") else {}
			var got: Array = st._told_gives(l.what, blow, state, t)
			if got == [0.0, 1.0]:
				wrong.append("%d: %s gives nothing where it fits" % [id, l.what])
			var other := blow.duplicate()
			var other_state := state.duplicate()
			if l.has("tags"):
				other.tags = [5]
			elif l.has("powers"):
				other.power = 77
			elif l.has("weapons"):
				st.met = []
			elif l.has("elements") or l.has("not_elements"):
				t = 0 if l.has("not_elements") else 99
			elif l.has("not_tags"):
				other.tags = [int(l.not_tags[0])]
			elif l.has("when"):
				other_state = {}
			else:
				continue
			if st.told.size() == 1 and st._told_gives(l.what, other, other_state, t) != [0.0, 1.0]:
				wrong.append("%d: %s gives where it does not fit" % [id, l.what])
	_say(wrong.is_empty(), "each of the %d lines gives where it fits and not elsewhere: %s %s" % [lines, by, wrong.slice(0, 6)])
	st.met = []
	st.own_now = {}
	# the sums themselves, by lines of our own
	var use := {"power": 77, "damage_type": 1, "scalar": 1.0, "rank": 1, "tags": [5], "speed_from": {"tAttackSpeed": "Attacks_Per_Second_Total", "ptScriptFormulas": []}}
	st.wear([_thing([["Damage_Percent_All_From_Skills", 0.5], ["Crit_Percent_Bonus", 0.1], ["Damage_Reduction", 0.2]])])
	var was := [st.damage_factor(use, 30), st.crit_chance(use), st.crit_factor(use), st.let_through(30, 1), st.attack_speed(use)]
	st.told = [{"what": "damage", "v": 0.3, "times": true}, {"what": "damage", "v": 0.25, "times": false}, {"what": "crit_chance", "v": 0.05}, {"what": "crit_chance", "v": 0.4, "times": true},
		{"what": "crit_damage", "v": 0.2, "times": true}, {"what": "reduction", "v": 0.1}, {"what": "reduction", "v": 0.5, "when": ["near"]}, {"what": "speed", "v": 0.2}]
	_near(st.damage_factor(use, 30), (float(was[0]) + 0.25) * 1.3, "a power's +25 % joins the sum, its x30 % multiplies")
	_near(st.crit_chance(use), (float(was[1]) + 0.05) * 1.4, "critical chance +5 %, x40 %")
	_near(st.crit_factor(use), float(was[2]) * 1.2, "critical damage x20 %")
	_near(st.let_through(30, 1), float(was[3]) * 0.9, "10 % less damage taken")
	_near(st.let_through(30, 1, {"near": true}), float(was[3]) * 0.45, "and 50 % less from a close foe")
	_near(st.attack_speed(use), float(was[4]) + 0.2, "attack speed +20 %")
	st.wear([])
	_say(st.told.is_empty() and st.damage_factor(use, 30) == 1.0 and st.crit_chance(use) == 0.0, "taken off: as before")
	var life: float = st.hero_life(30)
	for id in from:
		if from[id].size() == 1 and from[id][0].what == "life" and from[id][0].has("f"):
			st.wear([{"affixes": [{"sno": id, "attributes": ["Affix_Value_1"], "values": [20.0], "params": [-1]}]}])
			_say(st.hero_life(30) > life, "a power's maximum life: %.0f -> %.0f" % [life, st.hero_life(30)])
			break
	st.wear([])


class NoTexts:
	var of
	var asked := []
	func info() -> Dictionary: return {"Version": "check_no_texts"}
	func set_locale(l: String) -> void: asked.append(l)
	func toc_entries(g: int) -> Array: return of.toc_entries(g)
	func texts(_id: int) -> Dictionary: return {}
	func record_json(id: int) -> String: return of.record_json(id)
	func sno_info(id: int) -> Dictionary: return of.sno_info(id)
	func balance_row_json(name: String) -> String: return of.balance_row_json(name)


# Every power with an event, worn alone: its event (made up, with all it asks for) must start its lines, another
# event must not, and they must end by themselves; then stacks, caps and a foe's own, by lines of our own.
func _powers_last(c: Combat, st, arena: Arena, hero: Hero, use: Dictionary, monster_actor: int, clips: Array) -> void:
	const Lines = preload("res://viewer/power_lines.gd")
	const Events = preload("res://viewer/power_events.gd")
	st.wear([])
	st.hold({})
	var from: Dictionary = Lines.lines(st.storage)
	# a game installed without English texts: no file, its language given back, the rest goes on
	var none := NoTexts.new()
	none.of = st.storage
	_say(Lines.path(none, "plpl") == "" and not none.asked.is_empty() and none.asked.size() % 2 == 0 and range(none.asked.size()).all(func(i): return none.asked[i] == ["enus", "plpl"][i % 2]) and Lines.lines(none).is_empty() and Lines.worn(Lines.lines(none), [{"powers": from.keys()}]).is_empty(),
		"without English texts nothing is given by the powers, and the language is as it was: %s" % [none.asked])
	var by := {}
	var wrong := []
	for id in from:
		if not (from[id] as Array).any(func(l): return l.has("on")):
			continue
		var is_affix := (from[id] as Array).any(func(l): return l.has("f"))
		st.wear([{"affixes": [{"sno": id, "attributes": ["Affix_Value_1", "Affix_Value_2"], "values": [40.0, 30.0], "params": [-1, -1]}]} if is_affix else {"powers": [id]}])
		if st.timed.is_empty():
			wrong.append("%d: its numbers are not known" % id)
		for l in st.timed:
			for e in l.on:
				var ev := Events.new()
				var at_once := []
				ev.does = func(x, _times): at_once.append(x.what)
				st.run_lines([])
				var foe := {"life": 1.0}
				var blow := {"power": int(e.powers[0]) if e.has("powers") else 77, "tags": [int(e.tags[0])] if e.has("tags") else [5], "damage_type": int(e.elements[0]) if e.has("elements") else 1,
					"cooldown": 9.0, "costs": [{"cost": maxf(1.0, float(e.get("amount", 1.0)))}]}
				if e.has("cc"):
					blow["cc"] = int(e.cc[0])
				var state := {"near": true, "elite": true, "low": false, "high": true}
				for w in e.get("when", []):
					state[w] = true
					if w == "far":
						state.near = false
				ev.happened(st, "none", blow, state, foe)
				var before: int = st.running.size() + ev.felt(foe).size()
				ev.happened(st, e.event, blow, state, foe, 1e6)      # (a lucky hit for certain)
				if l.get("now", false) and not at_once.has(l.what):
					wrong.append("%d: %s gives nothing at once" % [id, e.event])
				if l.get("now", false):
					continue         # given at once: nothing runs (part 15)
				var on: Array = ev.felt(foe) if l.get("on_foe", false) else st.running
				if before != 0 or not on.any(func(x): return x.what == l.what and is_finite(float(x.v)) and float(x.v) > 0.0):
					wrong.append("%d: %s gives %s" % [id, e.event, on])
				ev.tick(st, float(l.seconds) + 0.1)
				if float(l.seconds) > 0.0 and not (st.running.is_empty() and ev.felt(foe).is_empty()):
					wrong.append("%d: does not end after %.1f s" % [id, float(l.seconds)])
				by[e.event] = int(by.get(e.event, 0)) + 1
	_say(wrong.is_empty() and not by.is_empty(), "powers with an event start by it alone and end: %s %s" % [by, wrong.slice(0, 6)])
	st.wear([])
	st.run_lines([])
	var line := func(id: int, what: String, v: float, on: Dictionary, more: Dictionary) -> Dictionary:
		var l := {"id": id, "s": 0, "what": what, "v": v, "on": [on], "seconds": 4.0, "stacks": 1}
		l.merge(more, true)
		return l
	var ev := Events.new()
	var blow := {"power": 77, "damage_type": 1, "scalar": 1.0, "rank": 1, "tags": [5]}
	st.timed = [line.call(1, "damage", 0.04, {"event": "hit"}, {"stacks": 3, "total": 0.1}), line.call(2, "armor", 50.0, {"event": "dodge"}, {}),
		line.call(3, "damage", 0.2, {"event": "hit"}, {"on_foe": true, "times": true}), line.call(4, "crit_chance", 0.1, {"event": "cast", "cost": true, "amount": 50.0}, {})]
	var one := {"life": 1.0}
	var other := {"life": 1.0}
	var sums := []
	for i in 4:
		ev.happened(st, "hit", blow, {}, one)
		sums.append(st.damage_factor(blow, 30, {}))
	_near(sums[0], 1.04, "one stack of 4 %")
	_near(sums[1], 1.08, "two")
	_near(sums[3], 1.1, "four blows: no more than 10 %")
	_near(st.damage_factor(blow, 30, {"felt": ev.felt(one)}), 1.1 * 1.2, "x20 % on the foe that was hit")
	_near(st.damage_factor(blow, 30, {"felt": ev.felt(other)}), 1.1, "and none on another")
	ev.tick(st, 3.0)
	ev.happened(st, "hit", blow, {}, other)
	ev.tick(st, 3.0)
	_near(st.damage_factor(blow, 30, {"felt": ev.felt(one)}), 1.1, "a new blow starts his own time anew; the first foe's has run out")
	var bare: float = st.let_through(30)
	ev.happened(st, "dodge")
	_say(st.let_through(30) < bare, "armour after a dodge: %.4f of a blow instead of %.4f" % [st.let_through(30), bare])
	var paid := blow.duplicate()
	paid["costs"] = [{"cost": 30.0}]
	ev.happened(st, "cast", paid)
	var c1: float = st.crit_chance(blow)
	ev.happened(st, "cast", paid)
	_near(st.crit_chance(blow), c1 + 0.1, "50 of the resource spent by two skills of 30")
	ev.happened(st, "hit", blow, {}, one)
	var ran := [st.running.size(), ev.felt(one).size()]
	ev.clear(st)
	_say(ran[0] > 0 and ran[1] == 1 and st.running.is_empty() and ev.felt(one).is_empty() and is_equal_approx(st.let_through(30), bare), "all ended at once: %s ran, none is left on him or on the foe" % [ran])
	# without "up to": one stack however many blows; "once per element": one for each kind
	st.timed = [line.call(5, "damage", 0.1, {"event": "hit"}, {}), line.call(6, "crit_chance", 0.1, {"event": "hit"}, {"per": "element"})]
	c1 = st.crit_chance(blow)
	for t in [1, 1, 3]:
		ev.happened(st, "hit", {"power": 77, "damage_type": t, "tags": [5]}, {}, one)
	_near(st.damage_factor(blow, 30), 1.1, "three blows of a line without a cap")
	_near(st.crit_chance(blow), c1 + 0.2, "fire, fire and cold: two stacks")
	ev.clear(st)
	# attack speed: the next swing is faster, and as before when the time is over
	var swing: Dictionary = blow.duplicate()
	swing["speed_from"] = {"tAttackSpeed": "Attacks_Per_Second_Total", "ptScriptFormulas": []}
	st.timed = [line.call(7, "speed", 0.2, {"event": "cast"}, {"stacks": 2})]
	var pace := [st.attack_speed(swing)]
	for i in 3:
		ev.happened(st, "cast", swing)
		pace.append(st.attack_speed(swing))
	ev.tick(st, 4.1)
	pace.append(st.attack_speed(swing))
	_say(is_equal_approx(pace[1], pace[0] * 1.2) and is_equal_approx(pace[2], pace[0] * 1.4) and is_equal_approx(pace[3], pace[2]) and is_equal_approx(pace[4], pace[0]), "attack speed 20 %%, at most twice, then over: %s" % [pace])
	# the thing taken off: what it began ends with the next frame
	ev.happened(st, "cast", swing)
	st.wear([])
	ev.tick(st, 0.01)
	_say(st.running.is_empty(), "the thing taken off: its bonus ends")
	st.timed = [line.call(1, "damage", 0.04, {"event": "hit"}, {}), line.call(3, "damage", 0.2, {"event": "hit"}, {"on_foe": true, "times": true})]
	# the fight itself: a blow tells its events
	var a := arena.add(monster_actor, Vector3(1, 0, 0), clips)
	arena.life_of(a)
	a.life_max = 1e9
	a.life = 1e9
	c.strike(a, use, 1)
	_say(c.powers.felt(a).size() == 1 and st.running.any(func(l): return l.what == "damage"), "a blow in the fight starts them: %d on the foe, %d on the hero" % [c.powers.felt(a).size(), st.running.size()])
	# another fight (a game read from its save, another world) knows nothing of it, nor of the foe's
	var c2 := Combat.new(st.storage)
	c2.attach(arena, hero)
	_say(c2.stats.running.is_empty() and c2.powers.felt(a).is_empty() and st.running.size() == 1, "another fight: nothing runs in it, the first's goes on")
	c._hero_falls(a)
	_say(st.running.is_empty() and c.powers.felt(a).is_empty(), "he falls: all of it ends")
	c.strike(a, use, 1)
	c._hero_rises()
	_say(st.running.is_empty() and c.powers.felt(a).is_empty(), "he rises: nothing of what was struck meanwhile")
	c.strike(a, use, 1)
	var struck: int = st.running.size()
	c.attach(arena, hero)
	_say(struck == 1 and st.running.is_empty() and c.powers.felt(a).is_empty(), "another world: all of it ends")
	(a.node as Node3D).visible = false
	st.wear([])
	_say(st.timed.is_empty() and st.running.is_empty() and st.damage_factor(blow, 30) == 1.0, "taken off: as before")


func _states_count(c: Combat, st, arena: Arena, hero: Hero, classes: Array, monster_actor: int, clips: Array) -> void:
	var on := {"near": true, "elite": true, "low": true, "high": true, "own_low": true, "own_high": true}
	var far := {"near": false}
	st.wear([])
	st.hold({})
	# nothing worn: no state, tag or speed changes a number; every basic attack and first skills of each class
	var same := true
	var seen := 0
	var tagged := 0
	var timed := 0
	var bash_like := {}
	for cl in classes:
		var uses := [c.hero_attack(int(cl[1]))]
		for e in (st.skills(int(cl[1])) as Dictionary).get("skills", []).slice(0, 4):
			uses.append(st.power_use(int(cl[1]), int(e.power)))
		for u in uses:
			if u.is_empty():
				continue
			seen += 1
			tagged += 1 if not (u.tags as Array).is_empty() else 0
			timed += 1 if String(u.speed_from.tAttackSpeed).contains("Attacks_Per_Second_Total") else 0
			if String(u.speed_from.tAttackSpeed) == "Attacks_Per_Second_Total":
				bash_like = u
			same = same and st.attack_speed(u) == 1.0 and st.hit_damage(u, 30, 0.3, on) == st.hit_damage(u, 30, 0.3) and st.crit_chance(u, on) == 0.0
	_say(same and seen > 8 and st.let_through(30, 1, on) == 1.0 and st.dodge_chance(30) == 0.0 and st.block_chance() == 0.0,
		"nothing worn: %d powers strike as before in every state, no dodge, no block; %d have tags, %d follow the attack speed" % [seen, tagged, timed])
	# attack speed: the weapon's, the lines' sum under the cap, a skill's and a tag's own
	var use := {"power": 77, "damage_type": 1, "scalar": 1.0, "rank": 1, "tags": [0xC71462A3], "speed_from": {"tAttackSpeed": "Attacks_Per_Second_Total * 1.25", "ptScriptFormulas": []}}
	st.wear([_thing([["Attack_Speed_Percent_Bonus", 0.1]]), _thing([["Attack_Speed_Percent_Bonus", 0.05], ["Attack_Speed_Percent_Bonus_Per_Skill_Tag", 0.2, -954965341], ["Attack_Speed_Percent_Bonus_For_Power", 0.15, 77]])])
	var own_part := 1.25 if Rules.flag("fight.power_speed", false) else 1.0
	_near(st.attack_speed(use), 1.5 * own_part, "attack speed 10 + 5 + 20 (the tag, written signed) + 15 % (the skill)")
	st.hold({"kind": "weapon", "two_handed": true, "labels": [], "base": {"speed": 0.9}})
	_near(st.attack_speed(use), 0.9 * 1.5 * own_part, "with a weapon of 0.9 a second")
	st.wear([_thing([["Attack_Speed_Percent_Bonus", 3.0]])])
	_near(st.attack_speed(use), 0.9 * (1.0 + st.most_attack_speed) * own_part, "300 % is cut at the cap")
	_near(st.attack_speed({"speed_from": {"tAttackSpeed": "1"}}), 1.0, "a power of fixed speed")
	st.hold({})
	# damage: a state's line counts in its state alone, adds; its twin multiplies
	st.wear([_thing([["Damage_Percent_All_From_Skills", 0.2], ["Damage_Bonus_To_Near", 0.1], ["Damage_Percent_Bonus_Vs_Elites", 0.3], ["Multiplicative_Damage_Bonus_To_Near", 0.5], ["Damage_Bonus_To_Far", 0.7], ["Damage_Bonus_To_Low_Health", 0.05]])])
	_near(st.damage_factor(use, 1), 1.2, "no state known: the plain line alone")
	_near(st.damage_factor(use, 1, {"near": true, "elite": true}), (1.0 + 0.2 + 0.1 + 0.3) * 1.5, "a close elite")
	_near(st.damage_factor(use, 1, {"near": false, "low": true}), 1.0 + 0.2 + 0.7 + 0.05, "a far hurt one")
	st.wear([_thing([["Damage_Percent_Bonus_Per_Skill_Tag", 0.2, 0xC71462A3], ["Damage_Percent_Bonus_Per_Skill_Tag", 0.9, 5], ["Multiplicative_Damage_Percent_Bonus_Per_Skill_Tag", 0.1, 0xC71462A3]])])
	_near(st.damage_factor(use, 1), 1.2 * 1.1, "the tag's lines, another tag's not")
	st.wear([_thing([["Crit_Percent_Bonus", 0.1], ["Crit_Chance_Bonus_To_Far", 0.2], ["Crit_Percent_Bonus_Per_Skill_Tag", 0.05, 0xC71462A3], ["Crit_Damage_Bonus_To_Near", 0.4]])])
	_near(st.crit_chance(use, far), 0.35 + Rules.num("fight.crit_base", 0.0), "critical chance against a far one")
	_near(st.crit_factor(use, {"near": true}), 1.4 * (1.0 + st.crit_damage), "critical damage to a close one")
	# weapon kinds, by the game's requirement records
	var one := {}
	var two := {}
	for id in st._needs:
		var n: Dictionary = st._needs[id]
		if n.arsenal or n.beside or n.dual or n.any or (n.labels as Array).size() != 1:
			continue
		if one.is_empty():
			one = {"id": id, "label": n.labels[0]}
		elif two.is_empty() and n.labels[0] != one.label:
			two = {"id": id, "label": n.labels[0]}
	_say(st._needs.size() > 20 and not two.is_empty(), "%d weapon requirements read" % st._needs.size())
	if not two.is_empty():
		var a1 := {"kind": "weapon", "two_handed": false, "labels": [one.label], "base": {}}
		var a2 := {"kind": "weapon", "two_handed": false, "labels": [two.label], "base": {}}
		var lines := _thing([["Damage_Percent_Bonus_Per_Weapon_Requirement", 0.1, one.id], ["Damage_Percent_Bonus_Per_Weapon_Requirement", 0.2, two.id]])
		var got := []
		for h in [[{}, []], [a1, [a1]], [a1, [a1, a2]]]:
			st.wear([lines])
			st.hold(h[0], h[1])
			got.append(snappedf(st.damage_factor(use, 1), 0.001))
		_say(got == [1.0, 1.1, 1.3], "weapon kinds: none held, one, both: %s" % str(got))
		var duals: Array = st._needs.keys().filter(func(i): return st._needs[i].dual)
		_say(duals.all(func(i): return st.met.has(i)) and not duals.is_empty(), "two one-handed weapons meet the %d requirements of two" % duals.size())
		st.hold(a1, [a1])
		_say(not duals.any(func(i): return st.met.has(i)), "one does not")
		# a skill's own need (snoSkillRequirement): by all that is worn, not only what is in hand
		_say(st.may_use(one.id) and not st.may_use(two.id) and st.may_use(-1), "a skill of the weapon worn may be used, of another kind not")
		_say(not duals.any(func(i): return st.may_use(i)), "nor one of two weapons")
		st.hold(a1, [a1, a2])
		_say(st.may_use(two.id) and duals.all(func(i): return st.may_use(i)), "with both worn all of these may")
		var heavy := {"kind": "weapon", "two_handed": true, "labels": [two.label], "base": {}}
		st.hold(a1, [a1, heavy])
		_say(st.may_use(two.id) and not duals.any(func(i): return st.may_use(i)), "a two-handed one of the arsenal serves its own skill, not as one of two")
		st.hold({})
		_say(st.may_use(two.id), "nobody with nothing worn is refused")
	st.hold({})
	# dodge and block by the window's formulas
	st.wear([_thing([["Dodge_Chance_Bonus", 0.1], ["Dodge_Chance_Bonus_Additive", 0.1], ["Dodge_Chance_Bonus_Melee", 0.5]])])
	_near(st.dodge_chance(1, true), 0.6, "dodge close by")
	_near(st.dodge_chance(1, false), 0.2, "dodge from afar")
	st.wear([_thing([["Block_Chance", 0.25], ["Block_Damage_Percent", 0.5], ["Block_Damage_Percent_Bonus", 0.2]])])
	_near(st.block_share(1), 0.7, "a block takes")
	st.wear([_thing([["Block_Chance", 0.25], ["Block_Damage_Percent", 0.95]])])
	_near(st.block_share(1), st.most_block, "a block's cap")
	st.wear([_thing([["Damage_Percent_Reduction_From_Elites", 0.2], ["Damage_Reduction_From_Near", 0.1], ["Damage_Increase_From_Near", 0.5]])])
	_near(st.let_through(1, 0, {"near": true, "elite": true}), 0.8 * 0.9 * 1.5, "from a close elite")
	_near(st.let_through(1, 0, far), 1.0, "from a far common one")
	# the fight itself: every blow dodged, every blow blocked; a state as the scene stands
	var a := arena.add(monster_actor, Vector3(1, 0, 0), clips)
	arena.life_of(a)
	var atk: Dictionary = c.monster(monster_actor).attack.merged({"spread": 0.0}, true)      # (two blows are laid beside each other)
	var lost := []
	var dodged := [0]
	var count := func(_by): dodged[0] += 1
	c.hero_dodged.connect(count)
	hero.life_max = 1000.0
	hero.life = 1000.0
	c._safe_until = Time.get_ticks_msec() + 60000
	c._blow(a, atk)
	_say(hero.life == 1000.0, "no blow lands on a hero who has just risen")
	c._safe_until = 0
	for things in [[], [_thing([["Block_Chance", 1.0], ["Block_Damage_Percent", 0.5]])], [_thing([["Dodge_Chance_Bonus", 1.0]])]]:
		st.wear(things)
		hero.life_max = 1000.0
		hero.life = 1000.0
		c._blow(a, atk)
		lost.append(1000.0 - hero.life)
	c.hero_dodged.disconnect(count)
	_near(lost[1], lost[0] * 0.5, "a blocked blow of %.2f" % lost[0])
	_say(lost[0] > 0.0 and lost[2] == 0.0 and dodged[0] == 1, "a dodged one takes nothing; told %d time" % dodged[0])
	# DevTools' godmode: neither a blow that would kill nor a poison takes life; with 1 the poison stays on him, with 2 it goes
	st.wear([])
	var burnt := []
	for god: int in [1, 2, 0]:
		Rules.for_now("fight.godmode", god)
		c.on_hero.clear()
		hero.life = 1000.0
		if god > 0:
			var hard := atk.duplicate()
			hard.scalar = 1000.0
			c._blow(a, hard)
		var landed: float = hero.life
		BodyStates.burn(c.on_hero, "check", 10.0, 2.0, 0, 1)
		c._hero_states(1.0)
		burnt.append([landed, hero.life, c.on_hero.has("states") and not (c.on_hero.states.dots as Dictionary).is_empty()])
	c.on_hero.clear()
	Rules.for_now("fight.godmode", 0)
	_say(burnt[0] == [1000.0, 1000.0, true] and burnt[1] == [1000.0, 1000.0, false] and burnt[2][1] < 1000.0, "godmode 1, 2 and none: life after a blow, after a poison, and whether it is still on him: %s" % [burnt])
	hero.position = Vector3.ZERO
	var s1: Dictionary = c.state_with(a)
	a.life = float(a.life_max) * 0.1
	hero.position = Vector3(12, 0, 0)
	hero.life = 100.0
	var s2: Dictionary = c.state_with(a)
	_say(s1.near and s1.high and not s1.low and s1.own_high and not s2.near and s2.low and not s2.high and s2.own_low, "1 m off and whole %s; 11 m off, both hurt %s" % [s1, s2])
	hero.position = Vector3.ZERO
	(a.node as Node3D).visible = false
	st.wear([])
	st.hold({})
	print("check: attack speed  %s: its weapon attack's formula %s" % [bash_like.get("name", "?"), bash_like.get("speed_from", {}).get("tAttackSpeed", "?")])


class Ground extends Node:      # a hero's surroundings with nobody in reach
	var level := 1
	var actors: Array = []
	func target_near(_p, _r, _shut := Callable()) -> Dictionary: return {}
	func harmable(_a) -> bool: return true


# What skills cost and give, their waits and charges, the lines and powers for these, and the runes' words, with the
# real hero script. The numbers asked for are taken from the records' own lines, or are lines of our own.
func _resource_count(c: Combat, st, arena: Arena, hero: Hero, classes: Array, monster_actor: int, clips: Array) -> void:
	Rules.for_now("fight.forms", false)      # (a druid's human form hastens both: check_hero_states.gd)
	const Lines = preload("res://viewer/power_lines.gd")
	st.wear([])
	st.hold({})
	var whole := float(Rules.num("fight.resource_max", 100.0))
	var ground := Ground.new()
	add_child(ground)
	var h = load("res://viewer/hero.gd").new()
	h.ambient = ground
	h.combat = c
	h.level = 100
	h.life_max = st.player_life(100)
	h.life = h.life_max
	var line := func(name: String, v: float, param := -1) -> void:
		st.wear([{"affixes": [{"attributes": [name], "values": [v], "params": [param]}]}])
	_say(not Lines.gains(st.storage).is_empty() and not Lines.given_types(st.storage).is_empty(), "%d skills say what they give back; the resources given so: %s" % [Lines.gains(st.storage).size(), Lines.given_types(st.storage)])
	for cl in classes:
		var kit: Dictionary = st.skills(int(cl[1]))
		var type := int(kit.get("resource", -1))
		if type < 0:
			continue
		st.wear([])
		c.attach(ground, h)
		h.set_resource(type)
		var alone: bool = HeroRes.by_itself(st, type)
		_say(is_equal_approx(h.resource_max, whole) and is_equal_approx(h.resource, whole * HeroRes.start(st, type)) and is_equal_approx(h.resource_regen, HeroRes.own_regen(st, type)),
			"%s, resource %d: most %.0f, at the start %.0f, %.1f a second (%s)" % [cl[0], type, h.resource_max, h.resource, h.resource_regen, "by itself" if alone else "given by skills"])
		var pays := {}
		var gives := {}
		var waits := {}
		var charged := {}
		for sk in kit.skills:
			var u: Dictionary = st.power_use(int(cl[1]), int(sk.power))
			if u.is_empty():
				continue
			if float(HeroRes.cost(st, u, type).cost) > 0.0:
				pays = u if pays.is_empty() else pays
			if float(HeroRes.gain(st, u, type).use) > 0.0:
				gives = u if gives.is_empty() else gives
			if float(u.cooldown) > 1.0 and int(u.charges) == 0:
				waits = u if waits.is_empty() else waits
			if int(u.charges) > 1 and float(u.recharge) > 0.0:
				charged = u if charged.is_empty() else charged
		if not pays.is_empty():
			h.set_skills([pays], {})
			var asks := float(h.skill_cost(0).cost)
			h.resource = whole
			var did: bool = h.skill(0)
			_say(did and is_equal_approx(h.resource, whole - asks + float(HeroRes.gain(st, pays, type).use) + float(HeroRes.gain(st, pays, type).second) * h.attacking), "  %s costs %.1f: %.1f left" % [pays.name, asks, h.resource])
			h.attacking = 0.0
			line.call("Resource_Cost_Reduction_Percent", 0.2, type)
			_near(float(h.skill_cost(0).cost), asks * (1.0 - 0.2 * float(pays.cost_share)), "  20 % less for the resource")
			line.call("Resource_Cost_Reduction_Percent_All", 0.25)
			_near(float(h.skill_cost(0).cost), asks * (1.0 - 0.25 * float(pays.cost_share)), "  25 % less for all")
		# a skill held down: its words and the fight take the same by the second
		for sk in kit.skills:
			var by_second := String(preload("res://viewer/power_lines.gd").held(st.storage).get(int(sk.power), ""))
			if by_second == "":
				continue
			st.wear([])
			var u: Dictionary = st.power_use(int(cl[1]), int(sk.power))
			var asks: Dictionary = HeroRes.cost(st, u, type)
			if float(asks.second) <= 0.0:
				_say((u.costs as Array).all(func(c): return not c.has("second")), "  %s: held down, by the second only with an upgrade or a thing (%s)" % [u.name, by_second])
				continue
			h.attacking = 0.0
			h.set_skills([u], {})
			h.resource = whole
			var seconds: float = h.swing_time(u, "skill")
			var used: bool = h.skill(0)
			var back: Dictionary = HeroRes.gain(st, u, type)
			_say(used and is_equal_approx(h.resource, minf(whole, whole - minf(whole, float(asks.second) * seconds) + float(back.use) + float(back.second) * h.attacking)), "  %s takes %.1f a second: %.1f left after a swing of %.2f s" % [u.name, float(asks.second), h.resource, seconds])
			var words := String(preload("res://viewer/skill_text.gd").read(st, int(cl[1]), int(sk.power), 60).get("body", ""))
			_say(words.contains(preload("res://viewer/game_text.gd").format_value(float(asks.second), "")), "  its words: %s" % words.get_slice("\n", 0))
			h.attacking = 0.0
		if not gives.is_empty():
			st.wear([])
			h.set_skills([gives], {})
			h.resource = 0.0
			h.skill(0)
			var got := float(h.resource)
			h.attacking = 0.0
			_say(got > 0.0, "  %s gives %.1f" % [gives.name, got])
			line.call("Resource_Gain_Bonus_Percent_All_Primary", 0.5)
			_near(float(HeroRes.gain(st, gives, type).use), float((gives.gives as Array).filter(func(g): return g.per == "" and int(g.type) == type).reduce(func(s, g): return s + float(g.v), 0.0)) * 1.5, "  half as much again")
		if not waits.is_empty():
			st.wear([])
			h.set_skills([waits], {})
			h.resource = h.resource_max
			h.skill(0)
			h.attacking = 0.0
			_say(is_equal_approx(float(h.skill_waits[0]), float(waits.cooldown)) and h.skill_block(0) == "cooldown", "  %s waits %.1f s" % [waits.name, float(h.skill_waits[0])])
			h.hurry(1.0, {"powers": [int(waits.power)]})
			h.hurry(1.0, {"powers": [-5]})
			_near(float(h.skill_waits[0]), float(waits.cooldown) - 1.0, "  a second off its cooldown, none by another skill's line")
			line.call("Power_Cooldown_Reduction_Percent", 0.1, int(waits.power))
			_near(HeroRes.wait(st, waits, 10.0), 10.0 * (1.0 - 0.1 * float(waits.wait_share)), "  10 % by a line of its own")
			line.call("Power_Cooldown_Reduction_Percent_All", 0.2)
			_near(HeroRes.wait(st, waits, 10.0), 10.0 * (1.0 - 0.2 * float(waits.wait_share)), "  20 % by a line for all")
		if not charged.is_empty():
			st.wear([])
			h.set_skills([charged], {})
			var used := 0
			for i in int(charged.charges) + 1:
				h.resource = h.resource_max
				h.attacking = 0.0
				if int(h.skill_charges.get(0, [1])[0]) > 0:
					h.skill_waits = {}      # the short wait between two charges
				used += int(h.skill(0))
			h.attacking = 0.0
			var none: String = h.skill_block(0)
			h.hurry(float(charged.recharge) + 0.01)
			h.skill_waits = {}
			_say(used == int(charged.charges) and none == "cooldown" and h.skill_block(0) in ["", "resource"], "  %s: %d charges used, then \"%s\"; after %.1f s one more" % [charged.name, used, none, float(charged.recharge)])
		# what its own text says it comes from
		st.wear([])
		var says: Dictionary = Lines.comes_from(st.storage, type)
		h.resource_max = 1000.0
		h.resource = 0.0
		c._tell("hurt", {"damage_type": 0, "part": 0.1})
		var by_blow: float = h.resource
		_say(not says.is_empty() and (by_blow > 0.0) == bool(says.hurt) and is_equal_approx(by_blow, HeroRes.by_hurt(st, type) * 10.0) and (HeroRes.own_regen(st, type) > 0.0) == bool(says.time) and (HeroRes.by_metre(st, type) > 0.0) == bool(says.moving),
			"  its text says %s: %.1f for a tenth of his life, %.1f a second, %.1f a metre" % [says, by_blow, HeroRes.own_regen(st, type), HeroRes.by_metre(st, type)])
		c.resource_changed()
		# the class's second resource
		st.wear([])
		var uses: Array = kit.skills.map(func(s): return st.power_use(int(cl[1]), int(s.power))).filter(func(u): return not u.is_empty())
		var kind: Dictionary = uses[0].second if not uses.is_empty() else {}
		h.set_skills([uses[0]] if not uses.is_empty() else [], {})
		h.level = 100
		h.second_fresh = true
		c.resource_changed()
		if kind.is_empty():
			_say(h.second_resource().is_empty(), "  no second resource")
		elif kind.points:
			var makes: Array = uses.filter(func(u): return HeroRes.points(u, int(kind.type)) > 0)
			var spends: Array = uses.filter(func(u): return not (u.by_points as Array).is_empty())
			_say(h.second == 0.0 and h.second_max == float(kind.most) and int(kind.most) > 0 and not makes.is_empty() and not spends.is_empty(), "  %s: %s, given by %s, spent by %s" % [
				kind.name, h.second_resource(), makes.map(func(u): return u.name), spends.map(func(u): return "%s %s" % [u.name, u.by_points])])
			if not makes.is_empty() and not spends.is_empty():
				h.set_skills([makes[0], spends[0]], {})
				for i in int(kind.most) + 1:
					h.resource = h.resource_max
					h.skill_waits = {}
					h.attacking = 0.0
					h.skill(0)
				var full: float = h.second
				h.attacking = 0.0
				h.resource = h.resource_max
				h.skill(1)
				var last: Dictionary = h._use
				_say(full == h.second_max and h.second == 0.0 and int(last.get("points", 0)) == int(kind.most) and is_equal_approx(st.hit_damage(last, 100), st.hit_damage(spends[0], 100) * float(spends[0].by_points[-1])),
					"  %d uses of %s give %.0f; %s spends them, its blow %.1f instead of %.1f" % [int(kind.most) + 1, makes[0].name, full, spends[0].name, st.hit_damage(last, 100), st.hit_damage(spends[0], 100)])
				var by_words: Dictionary = preload("res://viewer/skill_text.gd").read(st, int(cl[1]), int(spends[0].power), 100)
				_say(String(by_words.get("body", "")).contains(preload("res://viewer/skill_text.gd")._damage(st.hit_damage(last, 100, 1.0))), "  its words: %s, without a number %s" % [String(by_words.get("body", "")).right(260).replace("\n", " / "), by_words.get("missing", [])])
				h.attacking = 0.0
				h.level = int(kind.level) - 1
				c.resource_changed()
				_say(h.second_resource().is_empty(), "  none below level %d" % int(kind.level))
				h.level = 100
				c.resource_changed()
		else:
			var payers: Array = uses.filter(func(u): return float(HeroRes.cost(st, u, int(kind.type)).cost) > 0.0)
			_say(h.second == h.second_max and h.second_max > 0.0 and h.second_regen > 0.0 and not payers.is_empty(), "  %s: %s, %.1f a second, paid by %s" % [kind.name, h.second_resource(), h.second_regen, payers.map(func(u): return "%s %.0f" % [u.name, HeroRes.cost(st, u, int(kind.type)).cost])])
			if not payers.is_empty():
				h.set_skills([payers[0]], {})
				var asks := float(h.second_cost(0).cost)
				h.attacking = 0.0
				h.resource = h.resource_max
				var did: bool = h.skill(0)
				h.attacking = 0.0
				var left: float = h.second
				h.second = asks - 0.5
				h.skill_waits = {}
				_say(did and is_equal_approx(left, h.second_max - asks) and h.skill_block(0) == "resource", "  %s takes %.0f: %.0f left; with less than that \"%s\"" % [payers[0].name, asks, left, h.skill_block(0)])
				h.level = 100
		# saved and taken again; a save from before it
		if h.second_max > 0.0:
			h.second = h.second_max - 1.0
			var kept: Dictionary = JSON.parse_string(JSON.stringify(h.to_save()))
			h.second = 0.0
			h.from_save(kept)
			c.resource_changed()
			var again: float = h.second
			kept.erase("second_resource")
			h.from_save(kept)
			c.resource_changed()
			_say(is_equal_approx(again, h.second_max - 1.0) and is_equal_approx(h.second, h.second_max * HeroRes.start(st, int(kind.type))), "  saved %.0f; a save from before it begins with %.0f" % [again, h.second])
		h.attacking = 0.0
		line.call("Resource_All_Primary_Max_Bonus", 25.0)
		c.worn_changed()
		_near(h.resource_max, whole + 25.0, "  25 more of the most, whichever resource")
		line.call("Resource_Max_Bonus", 15.0, type)
		c.worn_changed()
		_near(h.resource_max, whole + 15.0, "  15 more of this one")
		line.call("Resource_Regen_Per_Second", 2.0, type)
		c.worn_changed()
		_near(h.resource_regen, HeroRes.own_regen(st, type) + 2.0, "  2 more a second")
		line.call("Resource_On_Kill", 7.0, type)
		c.worn_changed()
		h.resource = 0.0
		c._tell("kill", {"power": 77, "tags": [], "damage_type": 1}, {})
		_near(h.resource, 7.0, "  7 with a kill")
	# what is given at once after an event, by lines of our own
	st.wear([])
	c.worn_changed()
	st.timed = [{"id": 1, "s": 0, "what": "restore", "v": 9.0, "now": true, "on": [{"event": "crit"}], "seconds": 0.0, "stacks": 1},
		{"id": 2, "s": 0, "what": "restore", "share": true, "v": 0.1, "now": true, "on": [{"event": "dodge"}], "seconds": 0.0, "stacks": 1}]
	h.resource = 0.0
	c._tell("crit", {"power": 77, "tags": [], "damage_type": 1}, {})
	c._tell("dodge")
	_near(h.resource, 9.0 + 0.1 * h.resource_max, "9 after a critical blow and a tenth of the most after a dodge")
	st.timed = []
	# the runes
	var table: Dictionary = Lines.rune_table(st.storage)
	var knows := table.values().filter(func(r): return not r.has("why"))
	_say(not knows.is_empty(), "%d of %d runes are understood; not: %s" % [knows.size(), table.size(), ", ".join(PackedStringArray(table.values().filter(func(r): return r.has("why")).map(func(r): return r.name)))])
	var wrong := []
	var pick := {}
	for id in table:
		var r: Dictionary = table[id]
		if r.has("why"):
			continue
		if float(r.amount) <= 0.0 or (r.has("lines") and (r.lines as Array).any(func(l): return float(l.v) <= 0.0)):
			wrong.append(r.name)
		if r.has("lines"):
			pick["now" if r.lines[0].get("now", false) else r.lines[0].what] = id
		elif r["is"].kind == "event" and not r["is"].has("rest") and (r["is"].on as Array).any(func(e): return e.event == "potion"):
			pick["potion"] = id
		elif r["is"].kind == "travel":
			pick["travel"] = id
	_say(wrong.is_empty() and pick.has("potion") and pick.has("travel"), "each has its numbers %s" % [wrong])
	for what in pick:
		if what in ["potion", "travel"] or not pick.has("potion"):
			continue
		var e: Dictionary = table[pick[what]]
		var co: Dictionary = table[pick.potion]
		c.attach(ground, h)
		c.runes.wear([{"active": true, "condition": {"sno": pick.potion, "name": co.name}, "effect": {"sno": pick[what], "name": e.name}}], c)
		var n := ceili(float(e.amount) / float(co.amount))
		var early := false
		for i in n:
			early = early or not st.running.is_empty()
			c._tell("potion")
			if i < n - 1:
				c.tick(0.01)
		var life_was := float(st.hero_life(100))
		c.tick(0.01)
		var runs: bool = st.running.any(func(l): return l.what == what)
		c.tick(0.01)
		_say(not early and (runs or what == "now") and float(c.runes.words[0].have) < float(e.amount), "%s after %d potions of %d (it asks for %d): %s" % [e.name, n, int(co.amount), int(e.amount), st.running])
		if what == "life":
			_say(st.hero_life(100) > life_was, "  his whole life %.1f, was %.1f" % [st.hero_life(100), life_was])
		c.runes.wear([], c)
		_say(st.running.is_empty(), "  taken off: it ends")
	if pick.has("travel"):
		var co: Dictionary = table[pick.travel]
		c.attach(ground, h)
		var eff: int = table.keys().filter(func(id): return table[id].has("lines"))[0]
		c.runes.wear([{"active": true, "condition": {"sno": pick.travel, "name": co.name}, "effect": {"sno": eff, "name": ""}}], c)
		c.runes.words[0].wait = 1000.0
		c.tick(0.05)
		for i in 21:
			h.position.x += float(co["is"].amount) / 10.0
			c.tick(0.05)
		_near(float(c.runes.words[0].have), 2.0 * float(co.amount), "twice %.0f m walked" % float(co["is"].amount))
	c.runes.wear([], c)
	st.wear([])
	c.attach(arena, hero)
	h.free()
	ground.queue_free()


# What a skill's blow leaves on a foe and a monster's on the hero (states.gd), with every class's own skills; then each
# rule by lines of our own, and the runes' excess of offering by the words of each effect.
const BodyStates = preload("res://viewer/states.gd")
# 19. a skill's description tells the fight's numbers
func _texts_count(c: Combat, st, classes: Array) -> void:
	const SkillText = preload("res://viewer/skill_text.gd")
	st.wear([])
	st.hold({})
	st.learn({})
	var told := 0
	var blows := 0
	var bare := {}
	var wrong := []
	for cl in classes:
		var actor := int(cl[1])
		var kit: Dictionary = st.skills(actor)
		var shown := false
		for sk in kit.get("skills", []):
			var pw := int(sk.power)
			st.learn({pw: 2})
			var d: Dictionary = SkillText.read(st, actor, pw, 60, 2, 5)
			if d.is_empty() or String(d.body) == "":
				wrong.append("%s: no text" % sk.name)
				continue
			told += 1
			for m in d.missing:
				bare["%s in %s" % [m, sk.name]] = true
			if _marks_left(String(d.body) + String(d.next)):
				wrong.append("%s: marks left: %s" % [sk.name, d.body])
			# the blow told is the blow struck, at this rank and the next
			var use: Dictionary = c.hero_skill(actor, pw)
			var raw := String(st.storage.text(pw, "desc"))
			var p = JSON.parse_string(st.storage.record_json(pw))
			for m in RegEx.create_from_string("(?i)\\{payload:([^}]+)\\}").search_all(SkillText._conditioned(st, p, use, raw)):
				if not is_same(SkillText._blow(st, p, use, m.get_string(1)), use):
					continue
				blows += 1
				if not String(d.body).contains(SkillText._damage(st.hit_damage(use, 60, 0.0))) or not String(d.body).contains(SkillText._damage(st.hit_damage(use, 60, 1.0))):
					wrong.append("%s: a blow %.1f to %.1f is not told: %s" % [sk.name, st.hit_damage(use, 60, 0.0), st.hit_damage(use, 60, 1.0), d.body])
			if raw.contains("{Cooldown Time}") and SkillText._conditioned(st, p, use, raw).contains("{Cooldown Time}"):
				var wait := preload("res://viewer/game_text.gd").format_value(HeroRes.wait(st, use, float(use.cooldown)), "")
				if not String(d.body).contains(wait):
					wrong.append("%s: its cooldown %s is not told: %s" % [sk.name, wait, d.body])
			if String(st.storage.text(pw, "rankup_desc")) != "" and String(d.next) == "":
				wrong.append("%s: nothing of the next rank" % sk.name)
			if not shown and String(d.next) != "" and not (use.costs as Array).is_empty():
				shown = true
				print("check:       %s, %s of rank 2: %s | next: %s" % [cl[0], d.name, String(d.body).replace("\n", " / "), String(d.next).replace("\n", " / ")])
	st.learn({})
	_say(told > 100 and blows > 60 and wrong.is_empty(), "%d skills told, %d blows as the fight strikes them; not: %s" % [told, blows, wrong.slice(0, 12)])
	print("check:       without a number: %d: %s" % [bare.size(), bare.keys().slice(0, 40)])


func _marks_left(s: String) -> bool:
	return not preload("res://viewer/game_text.gd").leftover_tags(preload("res://viewer/game_text.gd").plain(s)).is_empty() or RegEx.create_from_string("(?i)SF_\\d|payload|buffduration").search(s) != null


# 18. the bar's skills count at the ranks bought in the tree and given by things
# 18: the upgrades bought in the tree: every one of every class, by the numbers of its skill that it changes.
func _upgrades_count(c: Combat, st, classes: Array) -> void:
	const SkillsOf = preload("res://viewer/skills.gd")
	for t in [["2 * (1 + Mod.UpgradeA ? 0.5 : 0)", 2.0, 3.0], ["5 - Mod.UpgradeA ? 2 : 0", 5.0, 3.0], ["Mod.UpgradeA ? 4 : 1 + 1", 2.0, 4.0], ["(1 + Mod.UpgradeA ? 1 : 0 + 3)", 4.0, 5.0]]:
		var got := []
		for bought in [{}, {5: [st.GameText.token_hash("UpgradeA")]}]:
			st.learn({}, bought)
			got.append(st.formula_value({"__sno": 5}, t[0]))
		_say(got == [t[1], t[2]], "\"%s\": %s, with the upgrade %s" % [t[0], got[0], got[1]])
	st.wear([])
	st.hold({})
	st.learn({})
	var ground := Ground.new()
	add_child(ground)
	var h = load("res://viewer/hero.gd").new()
	h.ambient = ground
	h.combat = c
	h.level = 60
	h.life_max = st.player_life(60)
	h.life = h.life_max
	var of := func(u: Dictionary) -> Dictionary:
		var out := {}
		for k in ["scalar", "variance", "reach", "cooldown", "charges", "recharge", "costs", "gives", "lays", "by_points"]:
			out[k] = u.get(k)
		return out
	var kits := {}
	for cl in classes:
		var actor := int(cl[1])
		var kit := int(st.skills(actor).get("kit", -1))
		if kits.has(kit):      # the man and the woman of a class have one tree
			continue
		kits[kit] = true
		var sk = SkillsOf.new()
		sk.set_tree(SkillsOf.read_tree(st.storage, kit))
		sk.level = 60
		var bare := {}
		var all := 0
		var changed := {}
		var shown := []
		var one := {}
		var by_hits := {}
		for n in sk.nodes:
			var r: Dictionary = n.reward
			if int(r.get("type", -1)) != 1:
				continue
			var pw := int(r.power)
			if not bare.has(pw):
				bare[pw] = st.power_use(actor, pw)
			if (bare[pw] as Dictionary).is_empty():
				continue
			all += 1
			st.learn({}, {pw: [int(r.mod)]})
			var with: Dictionary = st.power_use(actor, pw)
			st.learn({})
			var was: Dictionary = of.call(bare[pw])
			var now: Dictionary = of.call(with)
			var how := []
			for k in now:
				if str(now[k]) != str(was[k]):
					how.append(k)
					changed[k] = int(changed.get(k, 0)) + 1
			if how.has("scalar") and one.is_empty() and float(with.scalar) > 0.0 and float(was.scalar) > 0.0:
				one = {"power": pw, "node": n, "was": float(was.scalar), "now": float(with.scalar)}
			for g in with.gives:
				if g.has("every"):
					by_hits = {"use": with, "g": g}
			if not how.is_empty() and shown.size() < 6:
				shown.append("%s: %s" % [with.name, ", ".join(how.map(func(k): return "%s %s -> %s" % [k, str(was[k]).left(60), str(now[k]).left(60)]))])
			if float(was.scalar) > 0.0 and float(now.scalar) / float(was.scalar) > 5.0:
				print("  look at: %s, its blow x%.1f by one upgrade" % [with.name, float(now.scalar) / float(was.scalar)])
		_say(all > 0 and not changed.is_empty(), "%s: %d upgrades of %d skills; what they change: %s" % [cl[0], all, bare.size(), changed])
		for s in shown:
			print("    ", s)
		var again := true
		for pw in bare:
			again = again and str(of.call(st.power_use(actor, pw))) == str(of.call(bare[pw]))
		_say(again, "%s: with none bought the numbers are as they were" % cl[0])
		if not one.is_empty():
			# bought in the tree, as a save gives it, by the bar of a hero in play
			c.attach(ground, h)
			h.set_skills([c.hero_skill(actor, int(one.power))], {})
			sk.from_save({"tree": [{"node": int(one.node.id), "rank": 1}], "bar": []})
			c.learned(sk.power_ranks(), sk.power_upgrades())
			var bought := float(h.skills[0].scalar)
			c.learned({}, {})
			_say(is_equal_approx(bought, one.now) and is_equal_approx(float(h.skills[0].scalar), one.was), "%s: %s on the bar: %.3f, with the upgrade %.3f, given back %.3f" % [cl[0], h.skills[0].name, one.was, bought, float(h.skills[0].scalar)])
		if not by_hits.is_empty():
			var u: Dictionary = by_hits.use
			c.attach(ground, h)
			h.set_skills([u], {})
			c.second_changed()
			h.second = 0.0
			var had := []
			for i in int(by_hits.g.every) * 2:
				c._hits_give(u)
				had.append(h.second)
			var e := int(by_hits.g.every)
			_say(float(h.second_max) > 0.0 and is_equal_approx(had[e - 1], float(by_hits.g.v)) and (e < 2 or had[e - 2] == 0.0) and is_equal_approx(had.back(), 2.0 * float(by_hits.g.v)),
				"%s: %s gives %.0f of the second resource each %d hits: after %d of them %.0f" % [cl[0], u.name, by_hits.g.v, e, had.size(), had.back()])
	st.learn({})
	h.free()
	ground.queue_free()


func _ranks_count(c: Combat, st, classes: Array) -> void:
	const SkillsOf = preload("res://viewer/skills.gd")
	st.wear([])
	st.hold({})
	st.learn({})
	var ground := Ground.new()
	add_child(ground)
	var h = load("res://viewer/hero.gd").new()
	h.ambient = ground
	h.combat = c
	h.level = 60
	h.life_max = st.player_life(60)
	h.life = h.life_max
	for cl in classes:
		var actor := int(cl[1])
		var sk = SkillsOf.new()
		sk.set_tree(SkillsOf.read_tree(st.storage, int(st.skills(actor).get("kit", -1))))
		sk.level = 60
		var pick := {}
		var text := ""
		var p := {}
		for n in sk.nodes:
			var r: Dictionary = n.reward
			if int(r.get("type", -1)) != 0 or int(r.max_rank) < 5:
				continue
			p = JSON.parse_string(st.storage.record_json(int(r.power)))
			for pl in p.get("arPayloads", []):
				text = String(((pl as Dictionary).get("tDamage", {}) as Dictionary).get("tHitpointScalar", {}).get("formula", "")) if pl is Dictionary else ""
				var one = st.formula_value(p, text, 0, 1)
				if one != null and float(one) > 0.0:
					break
				text = ""
			var five = st.formula_value(p, text, 0, 5) if text != "" else null
			if five != null and float(five) > float(st.formula_value(p, text, 0, 1)):
				pick = n
				break
		if pick.is_empty():
			_say(false, "%s: no skill of five ranks whose damage grows" % cl[0])
			continue
		var pw := int(pick.reward.power)
		var use: Dictionary = c.hero_skill(actor, pw)
		c.attach(ground, h)
		h.set_skills([use], {})
		h.skill_waits = {0: 3.0}
		var hits := {}
		var shown := {}
		for r in [0, 1, 5]:
			# as a save read, then as the tree's signal gives it to the fight
			sk.from_save({"tree": [{"node": int(pick.id), "rank": r}] if r > 0 else [], "bar": []})
			c.learned(sk.power_ranks())
			hits[r] = st.hit_damage(h.skills[0], 60, 0.5)
			shown[r] = [sk.rank_of(int(pick.id)), sk.power_rank(pw), int(h.skills[0].rank)]
		var ones: float = float(st.formula_value(p, text, 0, 1))
		var fives: float = float(st.formula_value(p, text, 0, 5))
		_say(is_equal_approx(hits[0], hits[1]) and absf(hits[5] / hits[1] - fives / ones) < 0.001 and is_same(h.skills[0], use) and float(h.skill_waits.get(0, 0.0)) > 0.0,
			"%s %s: %.1f at rank 1 (%.1f not bought), %.1f at rank 5; its formula \"%s\" gives %.3f and %.3f" % [cl[0], use.name, hits[1], hits[0], hits[5], text, ones, fives])
		_say(shown == {0: [0, 0, 1], 1: [1, 1, 1], 5: [5, 5, 5]}, "%s: the rank the tree shows, the skills hold and the fight counts at: %s" % [cl[0], shown])
		# a rank given back in the tree
		sk.changed.connect(func(): c.learned(sk.power_ranks()))
		var back: bool = sk.refund(int(pick.id))
		_say(back and int(h.skills[0].rank) == 4, "%s: a rank given back: the fight counts at %d" % [cl[0], int(h.skills[0].rank)])
		# what things add
		var tag := int(use.tags[0]) if not (use.tags as Array).is_empty() else 0
		var got := []
		for line in [["Skill_Rank_Bonus", pw, 2.0], ["Skill_Rank_Bonus", pw + 1, 2.0], ["Skill_Rank_All_Bonus", -1, 1.0], ["Skill_Rank_Skill_Tag_Bonus", tag, 3.0]]:
			st.wear([{"affixes": [{"attributes": [line[0]], "values": [line[2]], "params": [line[1]]}]}])
			c.worn_changed()
			got.append(int(h.skills[0].rank))
		st.wear([])
		c.worn_changed()
		got.append(int(h.skills[0].rank))
		_say(got == [6, 4, 5, 7 if tag != 0 else 4, 4], "%s: with +2 to it, +2 to another, +1 to all, +3 to its tag, nothing: %s" % [cl[0], got])
		st.learn({})
	# a way found on the other thread after he was stunned is not taken up
	h.can_move = true
	h.can_act = true
	h.ambient = null
	h._way_no += 1
	h._way_waits = true
	var asked := {"no": h._way_no, "from": h.position, "to": h.position + Vector3(30, 0, 0)}
	h.can_move = false
	h.can_act = false
	h._process(0.01)
	h._way_jobs.append({"q": asked, "task": -1, "out": [{"path": PackedVector3Array([h.position, h.position + Vector3(30, 0, 0)]), "reached": true, "target": h.position + Vector3(30, 0, 0), "error": "", "expanded": 1}]})
	h._process(0.01)
	h.can_move = true
	h.can_act = true
	h._process(0.01)
	_say(h.path.is_empty() and not h._way_waits and h._way_jobs.is_empty(), "a way found while he was stunned is let go: %d points" % h.path.size())
	h.free()
	ground.queue_free()


# 17. a passive's share in a skill's formula goes by the passive's own rank
# 20. the fight reads no record while the worker reads: what it asks is known beforehand, and one not known waits
class Counts:      # the storage, with every read counted
	var of
	var n := 0
	var seen := []
	func _init(p_of) -> void:
		of = p_of
	func record_json(id: int) -> String:
		n += 1
		seen.append(id)
		return of.record_json(id)
	func info() -> Dictionary:      # the open game's data, no read
		return of.info()
	func sno_info(id: int) -> Dictionary:      # the list of records, no read
		return of.sno_info(id)
	func read(path: String) -> PackedByteArray:
		n += 1
		seen.append(path)
		return of.read(path)
	func toc_entries(g: int) -> Array:
		n += 1
		seen.append("group %d" % g)
		return of.toc_entries(g)


func _no_reads(c: Combat, arena: Arena, hero: Hero, first: Dictionary, monsters: Array, clips: Array) -> void:
	var game := get_node("/root/Game")
	monsters = monsters.filter(func(x): return not (c.monster(int(x)).get("attack", {}) as Dictionary).is_empty())
	var others := arena.actors.duplicate()
	arena.actors.clear()
	hero.life_max = 1.0e6
	hero.life = 1.0e6
	hero.controlled = true
	Combat._known.clear()
	c.stats._actors.clear()
	var counts := Counts.new(c.storage)
	var fight := Combat.new(counts)
	_say(counts.n == 0, "a second fight takes the tables of the first: %d reads %s" % [counts.n, counts.seen])
	arena.stats = fight.stats
	fight.attach(arena, hero)
	hero.combat = fight
	fight.busy = func(): return game.busy
	var jobs := [0]
	fight.job = func(work: Callable, done: Callable) -> bool:
		if game.busy:
			return false
		jobs[0] += 1
		done.call(work.call())
		return true
	var foes := []
	for i in monsters.size():
		foes.append(arena.add(int(monsters[i]), hero.position + Vector3(1.0 + 0.3 * i, 0, 0), clips))
	# the worker reads all the while: nobody is read, nobody fights, nobody is given a wrong life
	game.busy = true
	_run(fight, 1.0)
	_say(counts.n == 0 and foes.all(func(a): return not a.has("fight")), "the worker reads: %d reads beside it %s, %d of %d fight" % [counts.n, counts.seen, foes.filter(func(a): return a.has("fight")).size(), foes.size()])
	_say(not fight.stats.knows(int(monsters[0])) and fight.monster(int(monsters[0])).is_empty() and counts.n == 0, "  and asked by name they are not known yet")
	game.busy = false
	var t := 0
	while t < 50 and not foes.all(func(a): return a.has("fight")):
		fight.tick(0.01)
		t += 1
	_say(foes.all(func(a): return a.has("fight")) and jobs[0] > 0, "it is free: all %d met after %d frames and %d jobs" % [foes.size(), t, jobs[0]])
	# from here on it reads again, and they fight to the end
	counts.n = 0
	counts.seen.clear()
	game.busy = true
	for a in foes:
		var blows := 0
		while not a.get("dead", false) and blows < 200:
			fight.strike(a, first.merged({"lays": [{"cc": 2, "seconds": 0.2}, {"cc": 9, "seconds": 1.0, "v": 0.2}, {"vulnerable": true, "seconds": 1.0}]}, true), 1)
			_run(fight, 0.3)
			blows += 1
	_run(fight, 3.0)
	_say(counts.n == 0 and foes.all(func(a): return a.get("dead", false)), "%d kinds of foes fought, stunned and felled beside the worker: %d reads %s" % [foes.size(), counts.n, counts.seen])
	fight.stats.wear([])
	fight.stats.hold({})
	fight.worn_changed()
	_say(counts.n == 0, "  a change of what he wears: %d reads %s" % [counts.n, counts.seen])
	# the worker's own way: the clips of an actor asked for make it known
	Combat._known.clear()
	game.busy = false
	c.clip_slots(int(monsters[0]), {})
	_say(Combat._known_of(int(monsters[0])) != null and float(Combat._known_of(int(monsters[0])).free) != 0.0, "its clips read make it known: free again %.2f s into the hit clip" % float(Combat._known_of(int(monsters[0])).free))
	arena.actors.clear()
	arena.actors.append_array(others)
	arena.stats = c.stats
	hero.combat = c
	c.attach(arena, hero)


# A flat floor for the real hero script: none from y = `wall` on.
class Floor extends RefCounted:
	var wall := INF
	func nav_floor(p: Vector3, _levels := 0): return Vector3(p.x, p.y, 0) if p.y < wall else null
	func nav_path(a: Vector3, b: Vector3) -> PackedVector3Array: return PackedVector3Array([a, b]) if b.y < wall else PackedVector3Array()


class Field extends Arena:      # the arena, for the real hero script
	func target_near(_p, _r, _shut := Callable()) -> Dictionary: return {}
	func harmable(a) -> bool: return not a.get("dead", false)


# 17: the evade of every class with the real hero script: its way and time by the class's clip, a wall, a blow under way,
# the cooldown and the charges, a monster's blow in the middle of it.
# A shot leaves at the clip's contact frame and lands once its missile has flown the gap (combat.gd _let_go): the monster's
# own plain attack, given a reach of 30 m.
func _flight_count(c: Combat, arena: Arena, hero: Hero, monster_actor: int, clips: Array) -> void:
	const DT := 0.01
	const FAR := 16.0
	var others: Array = arena.actors
	arena.actors = []
	c.attach(arena, hero)
	var life := [hero.life, hero.life_max]
	var was_at := hero.position
	c._safe_until = 0      # (he has risen a moment ago: fight.revive_safe)
	hero.life_max = 1.0e7
	hero.life = 1.0e7
	hero.position = Vector3(5000.0, 5000.0, 0)
	var hits := [0]
	var count := func(_damage, _by): hits[0] += 1
	c.hero_hurt.connect(count)
	var speed := Rules.num("fight.projectile_speed", 20.0)
	var shot: Dictionary = (c.monster(monster_actor).attack as Dictionary).merged({"reach": 30.0, "scalar": 0.05, "later": [], "steps": [], "hit_at": 0.3, "recover": 0.5}, true)
	var got := []
	for case in ["flies", "falls", "away"]:
		var a := arena.add(monster_actor, hero.position + Vector3(FAR, 0, 0), clips)
		arena.life_of(a)
		var f: Dictionary = c._fight(a)
		f.state = "chase"
		f["next"] = shot
		# (it may cast first or draw another: the shot is begun as the loop begins it)
		f["cool"] = {}
		for k in c.monster(monster_actor).get("casts", []):
			f.cool[int(k.power)] = 1.0e9
		var t := 0.0
		while String(f.state) != "swing" and t < 5.0:
			c.tick(DT)
			t += DT
		hits[0] = 0
		var gap: float = c._gap(a, hero.position)
		t = 0.0
		while hits[0] == 0 and t < 3.0:
			c.tick(DT)
			t += DT
			f["rest"] = 100.0
			if case == "falls" and t > 0.5 and not a.get("dead", false):
				arena.hurt(a, 1.0e12)
			if case == "away" and t > 0.5:
				hero.position.x -= 40.0 * DT
		got.append(hits[0])
		if case == "flies":
			_say(hits[0] == 1 and absf(t - 0.3 - gap / speed) < 0.05, "a shot over %.1f m lands %.2f s after it is begun: 0.30 s to the contact frame and %.2f s of flight" % [gap, t, gap / speed])
		elif case == "falls":
			_say(hits[0] == 1, "a shot already in the air lands though the one who shot has fallen")
		else:
			_say(hits[0] == 0, "a hero who has left its reach meanwhile is not hit")
		arena.actors.clear()
		(a.node as Node3D).queue_free()
		hero.position = Vector3(5000.0, 5000.0 + 500.0 * got.size(), 0)
	_say(c._flying.is_empty(), "nothing is left in the air")
	c.hero_hurt.disconnect(count)
	arena.actors = others
	hero.position = was_at
	hero.life = life[0]
	hero.life_max = life[1]


# Whom a monster fights (combat.gd _foe_of): the hero, or one who goes with him.
func _allies_count(c: Combat, arena: Arena, hero: Hero, monster_actor: int, clips: Array) -> void:
	const DT := 0.02
	var others: Array = arena.actors
	arena.actors = []
	c.attach(arena, hero)
	var life := [hero.life, hero.life_max]
	var was_at := hero.position
	c._safe_until = 0
	hero.life_max = 1.0e7
	hero.life = 1.0e7
	hero.position = Vector3(7000.0, 7000.0, 0)
	var hits := [0, 0]
	var on_hero := func(_damage, _by): hits[0] += 1
	var on_ally := func(_ally, _by): hits[1] += 1
	c.hero_hurt.connect(on_hero)
	c.ally_struck.connect(on_ally)
	# (`till`: it ends as soon as that holds; the blow under way and the breath after it, drawn anew each time, may take 3 s and more)
	var took := [0.0]
	var run := func(a: Dictionary, seconds: float, till := Callable()):
		hits[0] = 0
		hits[1] = 0
		took[0] = 0.0
		for i in int(seconds / DT):
			c.tick(DT)
			took[0] += DT
			a.life = a.life_max
			if till.is_valid() and till.call():
				break
	var ally := arena.add(1, hero.position + Vector3(9.0, 0, 0), clips)
	ally.merge({"peace": true, "with_hero": true, "ally": {"blows": [{"power": 1, "reach": 2.0}], "damage_scalar": 1.0}}, true)
	var a := arena.add(monster_actor, hero.position + Vector3(14.0, 0, 0), clips)
	arena.life_of(a)
	run.call(a, 8.0)
	_say(hits[1] > 0 and hits[0] == 0 and is_same(a.fight.get("foe"), ally), "a monster fights the nearer one, who goes with the hero: %d blows on the hero, %d on him" % hits)
	c.struck(a)
	var near: Vector3 = (ally.node as Node3D).position + Vector3(0, 2.0, 0)
	hero.position = near
	run.call(a, 10.0, func(): return hits[0] > 0)
	_say(not (a.fight as Dictionary).has("foe") and hits[0] > 0, "struck by the hero beside it, it turns on him: a blow on the hero after %.1f s" % took[0])
	c.struck(a, ally)
	hero.position = near + Vector3(0, 6.0, 0)
	a.fight["choose_in"] = 0.0      # (it looks round once a second: else it may have run after the hero by then, and he is the nearer one)
	run.call(a, 10.0, func(): return hits[1] > 0)
	_say(is_same(a.fight.get("foe"), ally) and hits[1] > 0, "struck by the other, back on him after %.1f s" % took[0])
	(ally.node as Node3D).visible = false
	run.call(a, 6.0)
	_say(not (a.fight as Dictionary).has("foe") and hits[0] > 0 and hits[1] == 0, "when he is gone it goes for the hero: %d blows" % hits[0])
	(ally.node as Node3D).visible = true
	c.struck(a, ally)
	hero.controlled = false
	run.call(a, 2.0)
	_say(hits == [0, 0] and not (a.fight as Dictionary).has("foe"), "while the hero is not steered neither is struck")
	hero.controlled = true
	c.hero_hurt.disconnect(on_hero)
	c.ally_struck.disconnect(on_ally)
	for x in arena.actors:
		(x.node as Node3D).queue_free()
	arena.actors = others
	hero.position = was_at
	hero.life = life[0]
	hero.life_max = life[1]


func _evade_count(c: Combat, st, arena: Arena, hero: Hero, classes: Array, monster_actor: int, clips: Array) -> void:
	st.wear([])
	st.hold({})
	var field := Field.new()
	add_child(field)
	field.stats = st
	var ground := Floor.new()
	var dodged := [0]
	var count := func(_a): dodged[0] += 1
	c.hero_dodged.connect(count)
	var atk: Dictionary = c.monster(monster_actor).get("attack", {})
	const DT := 1.0 / 60.0
	for cl in classes:
		var actor := int(cl[1])
		var clip: Dictionary = c.hero_evade(actor, int(st.storage.actor_animations(actor).get("appearance", -1)))
		_say(not clip.is_empty(), "%s: an evade with a clip of its own" % cl[0])
		if clip.is_empty():
			continue
		var use: Dictionary = clip.use
		var way: PackedVector3Array = clip.root_offset
		var h = load("res://viewer/hero.gd").new()
		h.storage = ground
		h.life_max = 1.0e6
		h.life = 1.0e6
		c.attach(field, h)
		h.combat = c
		h.ambient = field
		h.take_evade(clip)
		h.basic_attack = c.hero_attack(actor)
		var now: Dictionary = h.evade_now()
		_say(int(now.most) == 1 and float(now.one) > 0.0 and float(now.seconds) > 0.0, "  %d in a row, the next after %.1f s, %.2f s of evading; \"%s\", permutation %d" % [now.most, now.one, now.seconds, use.name, use.permutation])
		# the way
		c.on_hero.clear()
		ground.wall = INF
		h.position = Vector3.ZERO
		var went: bool = h.evade(Vector3(0, 3, 0))
		var t := 0.0
		var early := 0.0
		while h.evading > 0.0 and t < 10.0:
			h._process(DT)
			t += DT
			if t <= float(use.recover) + 0.001:
				early = h.position.length()
		var whole: float = (way[way.size() - 1] - way[0]).length() if way.size() > 1 else 0.0
		_say(went and absf(h.position.y - whole) < 0.05 and absf(h.position.x) < 0.05 and whole > 1.0 and absf(t - float(use.clip_length)) < 0.05,
			"  %.2f m in %.2f s (the clip: %.2f m, %.2f s; the power's reach %.1f); %.2f m by its mark at %.2f s" % [h.position.y, t, whole, use.clip_length, use.reach, early, use.recover])
		# the wait
		var why: String = h.evade_block()
		var again: bool = h.evade(Vector3(0, 1, 0))
		while h.evade_block() == "cooldown" and t < 60.0:
			h._process(DT)
			t += DT
		_say(why == "cooldown" and not again and absf(t - float(now.one)) < 0.05 and h.evade_block() == "", "  not again (%s) until %.2f s after its start" % [why, t])
		# a wall
		ground.wall = 2.0
		h.position = Vector3.ZERO
		h.evade(Vector3(0, 1, 0))
		while h.evading > 0.0:
			h._process(DT)
		_say(h.position.y < 2.0 and h.position.y > 1.7, "  a wall 2 m off: he stops at %.2f m" % h.position.y)
		# a blow under way
		ground.wall = INF
		h.hurry_evade(100.0)
		h.attack()
		var cut: float = float(h.basic_attack.get("cancel", -1.0)) / float(st.attack_speed(h.basic_attack))
		var swing: float = h.attacking
		h.evade(Vector3(1, 0, 0))
		var waited: bool = h.evading <= 0.0
		t = 0.0
		while h.evading <= 0.0 and t < 5.0:
			h._process(DT)
			t += DT
		_say(h.attacking <= 0.0 and t < swing + 0.05 and (waited == (cut > 0.0)) and absf(t - minf(maxf(cut, 0.0), swing)) < 0.05, "  in a swing of %.2f s he breaks off after %.2f s (the clip's mark: %.2f s)" % [swing, t, cut])
		# a monster's blow while he evades, and after
		if not atk.is_empty():
			var a := field.add(monster_actor, h.position + Vector3(1, 0, 0), clips)
			dodged[0] = 0
			c._blow(a, atk)
			var kept: float = h.life
			while h.evades_blows():
				h._process(DT)
			c._blow(a, atk)
			_say(dodged[0] == 1 and kept == h.life_max and h.life < kept, "  a blow in the middle misses (told %d time(s)), the one after takes %.1f" % [dodged[0], kept - h.life])
			field.actors.clear()
			a.node.free()
		# who does not steer him, what holds him
		h.hurry_evade(100.0)
		h.evading = 0.0
		h.controlled = false
		var off: String = h.evade_block()
		h.controlled = true
		h.can_act = false
		_say(off == "busy" and h.evade_block() == "held", "  none while he is not steered (%s), nor while he is held (%s)" % [off, h.evade_block()])
		h.can_act = true
		h.free()
	c.hero_dodged.disconnect(count)
	c.on_hero.clear()
	# what is worn
	var one: Dictionary = st.evade(int(classes[0][1]))
	var plain: Dictionary = st.evade_now(one)
	st.wear([_thing([["Evade_Max_Charges", 1.0], ["Evade_Movement_Speed", 0.5], ["Evade_Movement_Speed_Duration", 1.5]])])
	var more: Dictionary = st.evade_now(one)
	_say(int(more.most) == 2 and is_equal_approx(float(more.one), float(plain.one)) and is_equal_approx(float(more.faster), 0.5) and is_equal_approx(float(more.faster_for), 1.5),
		"\"Evade_Max_Charges\" 1: %d in a row, each back after %.1f s; +%.0f %% speed for %.1f s" % [more.most, more.one, 100.0 * more.faster, more.faster_for])
	st.wear([])
	c.attach(arena, hero)
	hero.combat = c
	field.queue_free()


func _passives_count(st, classes: Array) -> void:
	var asks := RegEx.create_from_string("PowerTag\\.([A-Za-z0-9_]+)\\.\"Script Formula (\\d+)\"")
	var ids := {}
	for e in st.storage.toc_entries(29):
		ids[String(e.name)] = int(e.id)
	var found := 0
	var wrong := []
	for cl in classes:
		for sk in st.skills(int(cl[1])).get("skills", []):
			var p = JSON.parse_string(st.storage.record_json(int(sk.power)))
			var sfs: Array = p.get("ptScriptFormulas", []) if p is Dictionary else []
			for i in sfs.size():
				var m := asks.search(String(sfs[i].get("tFormula", {}).get("formula", "")))
				if m == null or not ids.has(m.get_string(1)):
					continue
				var id: int = ids[m.get_string(1)]
				var o = JSON.parse_string(st.storage.record_json(id))
				var its: Array = o.get("ptScriptFormulas", []) if o is Dictionary else []
				var k := int(m.get_string(2))
				if int(o.get("bIsPassive", 0)) == 0 or k >= its.size() or not String(its[k].get("tFormula", {}).get("formula", "")).contains("* sLevel"):
					continue
				var got := []
				for r in [0, 1, 3]:
					st.ranks = {} if r == 0 else {id: r}
					got.append([st.formula_value(p, "SF_%d" % i, 0, 1), st.formula_value(p, "SF_%d" % i, 0, 5)])
				st.ranks = {}
				found += 1
				print("check:       %s SF_%d by %s: %s, at rank 1 %s, at rank 3 %s" % [sk.name, i, m.get_string(1), got[0][0], got[1][0], got[2][0]])
				if got.any(func(g): return g[0] == null or g[0] != g[1]) or not (float(got[0][0]) < float(got[1][0]) and float(got[1][0]) < float(got[2][0])):
					wrong.append("%s SF_%d: %s" % [sk.name, i, got])
	_say(found > 3 and wrong.is_empty(), "%d formulas take a passive at its own rank, nothing when it is not learned; not: %s" % [found, wrong])


func _lays_count(c: Combat, st, arena: Arena, hero: Hero, classes: Array, monster_actor: int, clips: Array) -> void:
	const Lines = preload("res://viewer/power_lines.gd")
	st.wear([])
	st.hold({})
	var n: Dictionary = st.numbers_of_states()
	_say(n.chill_least > 0.0 and n.chill_most > n.chill_least and n.chill_seconds > 0.0 and n.freeze_seconds > 0.0 and n.vulnerable > 0.0 and n.vulnerable_seconds > 0.0 and n.slow_most > 0.0 and n.slow_most < 1.0,
		"the states' numbers of the game: %s" % [n])
	var said: Dictionary = Lines.lays(st.storage)
	_say(not said.is_empty(), "%d skills' descriptions name what their blow leaves" % said.size())
	var seen := {}
	var wrong := []
	for cl in classes:
		for sk in st.skills(int(cl[1])).get("skills", []):
			if not said.has(int(sk.power)):
				continue
			var u: Dictionary = st.power_use(int(cl[1]), int(sk.power))
			# (what a place on the ground or one he calls does is theirs, not the blow's: Blizzard, the creepers)
			var theirs: bool = (u.get("zones", []) as Array).any(func(z): return not (z.dots + z.lays).is_empty() or float(z.weak_for) > 0.0 or not (z.blows as Array).is_empty()) \
				or (u.get("calls", []) as Array).any(func(k): return not (k.blows + k.lays).is_empty())
			if u.is_empty() or (u.lays as Array).size() != (said[int(sk.power)] as Array).size() and not theirs:
				wrong.append("%s: %d of %d" % [sk.name, (u.get("lays", []) as Array).size(), (said[int(sk.power)] as Array).size()])
			for l in u.get("lays", []):
				print("check:       %s lays %s" % [sk.name, l])
				if (l.has("seconds") and float(l.seconds) <= 0.0) or (l.has("v") and float(l.v) <= 0.0) or (l.has("every") and float(l.every) < 1.0) or (l.has("chance") and (float(l.chance) <= 0.0 or float(l.chance) > 1.0)):
					wrong.append("%s: %s" % [sk.name, l])
				seen["dot" if l.has("dot") else "vulnerable" if l.has("vulnerable") else int(l.cc)] = u
	_say(wrong.is_empty() and seen.size() > 5, "each comes with its numbers: %s; not: %s" % [seen.keys(), wrong])
	# a foe of our own beside the hero
	arena.actors = []
	c.attach(arena, hero)
	hero.life_max = 1.0e9
	hero.life = 1.0e9
	hero.position = Vector3.ZERO
	var a: Dictionary = arena.add(monster_actor, Vector3(1.0, 0, 0), clips)
	arena.life_of(a)
	a.life_max = 1.0e9
	a.life = 1.0e9
	var blow := {"power": 77, "name": "ours", "damage_type": 1, "scalar": 1.0, "rank": 1, "tags": [5]}
	var lay := func(l: Dictionary) -> void:
		BodyStates.clear(a)
		c._lay_on(a, blow.merged({"lays": [l]}, true), 1, {})
	c.react(a)
	lay.call({"cc": 2, "seconds": 2.0})
	_say(BodyStates.held(a) and BodyStates.quiet(a) and c.state_with(a).get("cc2", false) and c.state_with(a).get("cc", false), "stunned: it neither walks nor strikes")
	var stood: Vector3 = a.node.position
	hero.position = Vector3(6.0, 0, 0)
	var had := hero.life
	_run(c, 1.5)
	_say(a.node.position == stood and hero.life == had, "  for 1.5 s it stands and does not strike")
	_run(c, 1.5)
	_say(not a.has("states") and a.node.position != stood, "  then it comes on again")
	lay.call({"cc": 0, "seconds": 5.0, "v": 0.4})
	_near(BodyStates.pace(a, n), 0.6, "a slow of 40 %")
	lay.call({"cc": 0, "seconds": 5.0, "v": 1.0})
	_near(BodyStates.pace(a, n), 1.0 - float(n.slow_most), "no slower than the table lets")
	lay.call({"cc": 9, "v": 0.5})
	_near(BodyStates.pace(a, n), 1.0 - lerpf(n.chill_least, n.chill_most, 0.5), "chilled by half")
	c._lay_on(a, blow.merged({"lays": [{"cc": 9, "v": 0.5}]}, true), 1, {})
	_say(BodyStates.frozen(a) and not c.state_with(a).get("cc9", false), "chilled in full: frozen")
	_near(float(a.states.kinds[BodyStates.FREEZE].left), float(n.freeze_seconds), "  for")
	a.states.kinds.clear()
	var kept: int = c.monster(monster_actor).immune
	c.monster(monster_actor)["immune"] = 1 << 2
	lay.call({"cc": 2, "seconds": 2.0})
	_say(not BodyStates.held(a), "a monster whose record says so takes no stun")
	c.monster(monster_actor)["immune"] = kept
	# vulnerable, and the lines that ask for a state
	var plain: float = st.hit_damage(blow, 1, 0.5, {})
	lay.call({"vulnerable": true})
	_near(st.hit_damage(blow, 1, 0.5, c.state_with(a)), plain * (1.0 + float(n.vulnerable)), "a vulnerable foe takes more")
	for t in [["Damage_Percent_Bonus_Vs_CC_Target", 2, {"cc": 2, "seconds": 9.0}], ["Damage_Percent_Bonus_Vs_CC_All", -1, {"cc": 1, "seconds": 9.0}],
			["Damage_Percent_Bonus_Against_Dot_Type", 4, {"dot": 1, "seconds": 9.0, "scalar": 0.001, "class_scalar": 0, "damage_type": 4, "stacks": 1}]]:
		st.wear([{"affixes": [{"attributes": [t[0]], "values": [0.5], "params": [t[1]]}]}])
		BodyStates.clear(a)
		var before: float = st.damage_factor(blow, 1, c.state_with(a))
		lay.call(t[2])
		_near(st.damage_factor(blow, 1, c.state_with(a)), before + 0.5, "%s#%d counts only then" % [t[0], t[1]])
	st.wear([{"affixes": [{"attributes": ["CC_Duration_Bonus_Percent"], "values": [0.5], "params": [-1]}]}])
	lay.call({"cc": 2, "seconds": 2.0})
	_near(float(a.states.kinds[2].left), 3.0, "2 s of stun, half as long again")
	st.wear([])
	# damage over time: the whole of it, whatever the step
	var over := {"dot": 1, "seconds": 3.0, "scalar": 0.2, "class_scalar": 0, "damage_type": 1, "stacks": 1}
	var each: float = st.dot_damage(over, blow, 1, {})
	hero.position = Vector3(500.0, 0, 0)
	for dt in [0.05, 0.13, 0.7]:
		a.life = 1000.0
		lay.call(over)
		_run(c, 5.0, dt)
		_near(1000.0 - float(a.life), each * 3.0, "burning for 3 s, in steps of %.2f s" % dt)
	_near(each, st.hit_damage(blow.merged({"scalar": 0.2}, true), 1, 0.5, {}), "  a second of it")
	st.wear([{"affixes": [{"attributes": ["DOT_DPS_Bonus_Percent"], "values": [0.5], "params": [-1]}]}])
	_near(st.dot_damage(over, blow, 1, {}), each * 1.5, "  half as much again by a line")
	_near(st.hit_damage(blow, 1, 0.5, {}), plain, "  which is not for the blow itself")
	st.wear([])
	a.life = 0.5 * each
	lay.call(over)
	_run(c, 3.0)
	_say(a.get("dead", false) and not a.has("states") and (a.player as AnimationPlayer).speed_scale == 1.0, "it dies of it")
	# the hero suffers the same
	hero.position = Vector3.ZERO
	hero.life_max = 1000.0
	hero.life = 1000.0
	var foe: Dictionary = arena.add(monster_actor, Vector3(900.0, 0, 0), clips)
	arena.life_of(foe)
	var atk := {"power": 5, "name": "ours", "lays": [{"cc": 2, "seconds": 2.0, "v": 0.0}, {"dot": 3, "seconds": 2.0, "scalar": 0.1, "damage_type": 4, "stacks": 1}]}
	st.wear([{"affixes": [{"attributes": ["CC_Duration_Reduction"], "values": [0.25], "params": [-1]}]}])
	c._lay_on_hero(foe, atk, 1, {})
	_near(float(c.on_hero.states.kinds[2].left), 1.5, "the hero is stunned for a quarter less")
	_run(c, 2.5)
	_near(1000.0 - hero.life, st.monster_damage(0.1, 1) * 2.0 * st.let_through(1, 4), "  and poisoned for 2 s")
	_say(not c.on_hero.has("states"), "  then free")
	st.wear([])
	# a real hero's hands and feet
	var ground := Ground.new()
	add_child(ground)
	var h = load("res://viewer/hero.gd").new()
	h.ambient = ground
	h.combat = c
	h.life_max = 1000.0
	h.life = 1000.0
	c.attach(ground, h)
	h.set_skills([{"power": 77, "scalar": 1.0}], {})
	c._lay_on_hero({}, {"power": 5, "name": "ours", "lays": [{"cc": 2, "seconds": 1.0, "v": 0.0}]}, 1, {})
	_say(not h.can_move and not h.can_act and h.skill_block(0) == "held" and not h.skill(0) and h.attacking == 0.0, "a stunned hero neither walks nor strikes")
	c.tick(1.1)
	_say(h.can_move and h.can_act and h.skill_block(0) == "", "  a second later he does")
	# the most a cooldown is shortened by
	st.wear([{"affixes": [{"attributes": ["Power_Cooldown_Reduction_Percent_All"], "values": [0.99], "params": [-1]}]}])
	_near(HeroRes.wait(st, {"power": 77}, 10.0), 10.0 * (1.0 - float(st.most_less_wait)), "a cooldown of 10 s with 99 % less")
	st.wear([])
	# the excess of offering
	var table: Dictionary = Lines.rune_table(st.storage)
	var events: Array = table.keys().filter(func(id): return table[id].has("is") and table[id]["is"].kind == "event" and not table[id]["is"].has("rest"))
	var did := []
	for id in table:
		if not table[id].has("lines") or events.is_empty():
			continue
		var e: Dictionary = table[id]
		var over_by := String(e.over)
		var got := []
		for k in [1.0, 3.0]:
			c.runes.wear([], c)
			st.run_lines([])
			c.runes.wear([{"active": true, "condition": {"sno": events[0], "name": "ours"}, "effect": {"sno": id, "name": e.name}}], c)
			var given := []
			c.powers.does = func(_l, times): given.append(times)
			c.runes.words[0].have = float(e.amount) * k
			c.runes.tick(c, 0.001)
			c.runes.tick(c, 0.001)
			var key := String(c.runes.words[0].key)
			got.append([given.duplicate(), 0.0 if not c.powers._own.has(key) else float(c.powers._own[key].until) - c.powers.clock, 0 if not c.powers._own.has(key) else int(c.powers._own[key].stacks),
				0.0 if st.running.is_empty() else float(st.running[0].v), float(c.runes.words[0].have)])
		did.append("%s (%s) %s" % [e.name, over_by, got])
		var right: bool = got[1][4] == (2.0 * float(e.amount) if over_by == "store" else 0.0)
		if e.lines[0].get("now", false):
			right = right and got[0][0] == [1.0] and got[1][0] == [3.0 if over_by == "amount" else 1.0]
		elif over_by == "seconds":
			right = right and is_equal_approx(got[1][1], 3.0 * float(got[0][1]))
		elif over_by == "stacks":
			right = right and got[1][2] == mini(3, int(e.lines[0].stacks))
		elif over_by == "amount":
			right = right and is_equal_approx(got[1][3], 3.0 * float(got[0][3]))
		else:
			right = right and got[0].slice(1, 4) == got[1].slice(1, 4)
		if not right:
			wrong.append(did[-1])
	_say(wrong.is_empty() and not did.is_empty(), "three times the offering, one effect each: %s; wrong: %s" % [did, wrong])
	c.powers.does = c._does
	c.runes.wear([], c)
	c.attach(arena, hero)
	h.free()
	ground.queue_free()
	a.node.visible = false
	foe.node.visible = false
