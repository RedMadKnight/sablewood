# What monsters do beside their blows (monster_casts.gd), played through combat.gd without a window, with check_fight.gd's
# stand-in scene. The records are the game's; the monster of each kind is looked for by its name.
#   Godot --headless --path <repo> res://viewer/checks/check_monster_casts.tscn -- <game dir> <definitions.json>
# A script error would leave it hanging: run it under `timeout`.
extends Node

const Combat = preload("res://viewer/combat.gd")
const Casts = preload("res://viewer/monster_casts.gd")
const Rules = preload("res://viewer/rules.gd")
const StateLooks = preload("res://viewer/state_looks.gd")
const Fight = preload("res://viewer/checks/check_fight.gd")
const Depends = preload("res://viewer/depends.gd")
const QuestBot = preload("res://viewer/quest_bot.gd")


class Field extends Fight.Arena:
	func harmable(a: Dictionary) -> bool:
		return not a.get("dead", false)


# The bot with no quest: whom he turns on by himself.
class Bot extends QuestBot:
	func _wanted(_r, _beside := false) -> Array:
		return []
	func _small(_r):
		return null

var failed := 0
var c
var arena
var hero
var ids := {}      # actor's name -> SNO
var at := 0.0      # where the next pair stands


func _say(ok: bool, text: String) -> void:
	if not ok:
		failed += 1
	print("check: %s %s" % ["ok  " if ok else "FAIL", text])


# A monster by its name, the hero 2 m from it with a life that lasts.
func _one(name: String) -> Dictionary:
	at += 200.0
	hero.life_max = 1e7
	hero.life = 1e7
	hero.position = Vector3(at + 2.0, 0, 0)
	return _add(name, Vector3(at, 0, 0))


func _add(name: String, where: Vector3) -> Dictionary:
	var id := int(ids.get(name, -1))
	c.know(id)
	var m: Dictionary = c.monster(id)
	if m.is_empty():
		_say(false, "%s (%d) is no monster" % [name, id])
		return {}
	var clips := ["idle", "walk", "run", "hit", "death"]
	for k in (m.attacks as Array) + (m.casts as Array):
		if (k.steps as Array).is_empty():
			clips.append(String(k.slot))
		for i in (k.steps as Array).size():
			clips.append(Combat.step_slot(String(k.slot), k.steps, i))
	return arena.add(id, where, clips)


func _until(done: Callable, most := 40.0) -> float:
	var t := 0.0
	while t < most and not done.call():
		c.tick(0.05)
		t += 0.05
	return t


func _cast_of(a: Dictionary, kind: String) -> Dictionary:
	for k in c.monster(int(a.actor)).casts:
		if k.cast == kind:
			return k
	return {}


func _gone() -> void:
	for a in arena.actors:
		a["dead"] = true
		a["fight"] = {"state": "dead", "t": 0.0, "fade": 0.0, "fade_left": 0.0}
		(a.node as Node3D).visible = false


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("cannot open")
		get_tree().quit(2)
		return
	for e in s.toc_entries(1):
		ids[String(e.name)] = int(e.id)
	c = Combat.new(s)
	arena = Field.new()
	arena.stats = c.stats
	add_child(arena)
	hero = Fight.Hero.new()
	add_child(hero)
	hero.combat = c
	c.attach(arena, hero)
	var placed := []
	c.casts.place = func(items: Array, done: Callable) -> bool:
		var out := []
		for it in items:
			c.know(int(it.actor))
			# as scenes.gd _entrances reads it
			var how: Dictionary = c.entrance(int(it.actor), s.actor_animations(int(it.actor)).get("animations", {}), String(it.enter) == "raised")
			var a: Dictionary = arena.add(int(it.actor), it.position, ["idle", "run", "attack", "death"] + (["enter"] if not how.is_empty() else []))
			placed.append(a)
			a["how"] = how
			out.append({"node": a.node, "actor": int(it.actor), "enter_shows": how.get("shows", [])})
		done.call(out)
		return true

	# words
	var view = load("res://viewer/scenes.gd")
	_say(view.changes_picture("vfx_particle_post_distortion") and not view.changes_picture("vfx_particle_blend_uber_unlit"), "a particle that only bends the picture is told from one with a picture")
	_say(Casts.words("Skeleton_Caster_SummonSkeletons") == ["skeleton", "caster", "summon", "skeletons"], "the words of a power's name: %s" % [Casts.words("Skeleton_Caster_SummonSkeletons")])
	_say(not ("summon" in Casts.words("cultist_summoner_attk_melee")), "a summoner's plain blow is no call")

	# a shield
	var a := _one("knight_melee_scos")
	var k := _cast_of(a, "shield")
	_say(not k.is_empty() and float(k.share) > 0.0, "knight_melee shields itself: %s, %.2f of its life for %s s" % [k.get("name", "-"), float(k.get("share", 0.0)), k.get("seconds", 0.0)])
	var t := _until(func(): return (a.get("boons", {}) as Dictionary).has("shield"))
	_say((a.get("boons", {}) as Dictionary).has("shield"), "the shield stands after %.1f s" % t)
	var who := _one("knight_melee_fire")
	var has := func(): return (who.get("boons", {}) as Dictionary).has("shield")
	_until(has)
	for i in 400:
		c.tick(0.05)
	_say(has.call(), "the fire knight's stands after 20 s")
	who.boons.erase("shield")
	var again := _until(has)
	_say(again > 10.0, "broken then, the next comes after %.1f s" % again)
	if (a.get("boons", {}) as Dictionary).has("shield"):
		var life := float(a.life)
		var ward := float(a.boons.shield.life)
		_say(is_equal_approx(ward, float(k.share) * float(a.life_max)), "it holds %.1f, its share of %.1f" % [ward, float(a.life_max)])
		arena.hurt(a, c.casts.through(a, ward * 0.5))
		_say(float(a.life) == life and is_equal_approx(float(a.boons.shield.life), ward * 0.5), "half of it takes no life: %.1f of %.1f" % [float(a.life), life])
		_say(is_equal_approx(c.casts.through(a, ward), ward * 0.5) and not a.boons.has("shield"), "a blow above the rest breaks it and the rest comes through")
	_gone()

	# a heal of the one worst hurt
	a = _one("knight_caster_scos")
	k = _cast_of(a, "heal")
	var friend := _add("knight_melee_scos", Vector3(at, 3, 0))
	_say(not k.is_empty() and float(k.share) > 0.0, "knight_caster heals: %s, %.2f of a life" % [k.get("name", "-"), float(k.get("share", 0.0))])
	if not k.is_empty():
		c.ambient.life_of(a)
		c.ambient.life_of(friend)
		_say(c.casts._hurt_most(c, a, k).is_empty(), "nobody hurt, nobody healed")
		friend.life = float(friend.life_max) * 0.3
		_until(func(): return float(friend.life) > float(friend.life_max) * 0.31)
		_say(absf(float(friend.life) / float(friend.life_max) - 0.3 - float(k.share)) < 0.001, "its friend at 0.30 of its life has %.2f" % (float(friend.life) / float(friend.life_max)))
	_gone()

	# a cast in phases, and what is seen of it
	a = _one("knight_caster_scos")
	k = _cast_of(a, "heal")
	var kinds: Array = (k.steps as Array).map(func(x): return "%s%.1f s" % ["loop " if x.loop else "", float(x.seconds)])
	_say((k.steps as Array).size() == 3 and k.steps[1].loop and is_equal_approx(float(k.steps[1].seconds), 5.0), "%s has a beginning, a loop and an end: %s, %.1f s in all, the heal after %.2f s" % [k.name, kinds, float(k.clip_length), float(k.hit_at)])
	friend = _add("knight_melee_scos", Vector3(at, 3, 0))
	c.ambient.life_of(friend)
	friend.life = float(friend.life_max) * 0.3
	c._fight(friend).state = "hit"
	friend.fight.t = 1.0e9
	var played := []      # [clip, s after the first]
	var seen := {}
	t = 0.0
	var begun := -1.0
	while t < 40.0 and (begun < 0.0 or (a.fight.state == "swing" and a.fight.atk.get("cast", "") == "heal")):
		c.tick(0.05)
		t += 0.05
		if a.fight.state == "swing" and a.fight.atk.get("cast", "") == "heal":
			begun = t if begun < 0.0 else begun
			var now := String((a.player as AnimationPlayer).assigned_animation)
			if played.is_empty() or played[-1][0] != now:
				played.append([now, snappedf(t - begun, 0.05)])
			for name in StateLooks.seen(a):
				seen[name] = true
	var app := int(s.actor_animations(int(a.actor)).get("appearance", -1))
	var read: Array = (k.steps as Array).map(func(x): return s.animation_clip(int(k.anim), app, int(x.permutation)))
	_say(read.all(func(x): return not x.is_empty()) and range(3).all(func(i): return absf(float(int(read[i].keys) - 1) / float(read[i].fps) - (float(k.steps[i].seconds) if not k.steps[i].loop else c.clip_timing(int(k.anim), int(k.steps[i].permutation)).length)) < 0.05),
		"the clip of each phase is read: %s s" % [read.map(func(x): return snappedf(float(int(x.get("keys", 1)) - 1) / float(x.get("fps", 1.0)), 0.01))])
	_say(played.size() == 3 and absf(float(played[2][1]) - float(k.steps[2].at)) < 0.11, "they are played one after another: %s" % [played])
	_say((k.shows as Array).all(func(e): return seen.has(e.name)) and not (k.shows as Array).is_empty(), "each phase shows its clip's effects: %s" % [seen.keys()])
	_until(func(): return not a.has("shows"), 1.0)
	_say(StateLooks.seen(a).is_empty(), "and lets them go")
	var items := []
	StateLooks._events(s, int(k.steps[0].effect), 0.0, 0, false, 0, 0, Transform3D.IDENTITY, false, items)
	_say(items.any(func(e): return e.has("particle")), "its beginning has %d effects to show, %d of them particles" % [items.size(), items.filter(func(e): return e.has("particle")).size()])
	_gone()
	a = _one("vampire_caster_phys")
	k = _cast_of(a, "heal")
	_say((k.steps as Array).size() == 3 and is_equal_approx(float(k.steps[1].seconds), Rules.num("fight.phase_loop", 2.0)), "a loop only the script ends lasts our %.1f s: %s" % [Rules.num("fight.phase_loop", 2.0), k.name])
	_say((k.shows as Array).any(func(e): return String(e.name).begins_with("fx")), "a power's own casting effect is shown: %s" % [(k.shows as Array).map(func(e): return "%s %.1f s" % [e.name, float(e.seconds)])])
	# broken off: the clip's effects go with it
	c._fight(a).state = "swing"
	a.fight.atk = k
	a.fight.blow = -1.0
	a.fight.t = 99.0
	c.casts.begin(a, k)
	c.tick(0.05)
	var had_looks := StateLooks.seen(a).size()
	a.fight.state = "hit"
	a.fight.t = 1.0
	c.tick(0.05)
	_say(had_looks > 0 and not StateLooks.seen(a).keys().any(func(n): return String(n).begins_with("clip")), "a cast broken off shows its clip's effects no more")
	_gone()

	# a buff
	a = _one("wildlife_bear_scos")
	k = _cast_of(a, "buff")
	_say(not k.is_empty(), "wildlife_bear strengthens itself: %s, %.1f s" % [k.get("name", "-"), float(k.get("seconds", 0.0))])
	# an "enrage" is of one badly hurt (fight.enraged_below)
	t = _until(func(): return Casts.times(a, "blow") > 1.0, 20.0)
	_say(Casts.times(a, "blow") == 1.0, "not while it is well: %.1f s" % t)
	a.life = float(a.life_max) * (Rules.num("fight.enraged_below", 0.5) - 0.1)
	t = _until(func(): return Casts.times(a, "blow") > 1.0)
	_say(is_equal_approx(Casts.times(a, "blow"), Rules.num("fight.cast_buff_blow", 1.25)), "after %.1f s it strikes %.2f times as hard, runs %.2f times as fast" % [t, Casts.times(a, "blow"), Casts.times(a, "pace")])
	(a.get("boons", {}) as Dictionary).clear()
	_gone()

	# a curse
	a = _one("demon_butcher_miniboss")
	k = _cast_of(a, "curse")
	_say(not k.is_empty() and not (k.lays as Array).is_empty(), "the butcher's shout lays %s" % [k.get("lays", [])])
	if not k.is_empty():
		c.on_hero.clear()
		c._blow(a, k)
		_say(c.on_hero.has("states") and hero.life == hero.life_max, "the hero has %s and no wound" % [(c.on_hero.get("states", {}) as Dictionary).get("kinds", {})])
		c.on_hero.clear()
	_gone()

	# calls
	a = _one("cultist_summoner_fire")
	var m: Dictionary = c.monster(int(a.actor))
	_say(not _cast_of(a, "summon").is_empty() and not (m.summons.who as Array).is_empty(), "cultist_summoner_fire calls: %s" % [m.summons])
	_until(func(): return not placed.is_empty(), 60.0)
	if not placed.is_empty():
		var o: Dictionary = placed[0]
		_say(not (o.how as Dictionary).is_empty() and String((o.player as AnimationPlayer).assigned_animation) == "enter" and o.fight.state == "hit", "one it called comes in by %s and does not fight yet" % o.how.get("key", "nothing"))
		_until(func(): return o.fight.state != "hit", 3.0)
		_say(o.fight.state == "chase" or o.fight.state == "swing", "then it fights")
	_until(func(): return false, 120.0)
	var stand := 0
	for o in placed:
		stand += int(not o.get("dead", false))
	var most := int(m.summons.alive) if int(m.summons.alive) > 0 else Rules.whole("fight.cast_summons_most", 6)
	_say(not placed.is_empty() and stand <= most and placed.size() <= int(m.summons.total), "in 120 s it called %d, %d stand (at most %d at once, %d in all)" % [placed.size(), stand, most, int(m.summons.total)])
	if not placed.is_empty():
		var each := {}
		for o in placed:
			each[int(o.actor)] = int(each.get(int(o.actor), 0)) + 1
		var kept := true
		for w in m.summons.who:
			kept = kept and int(each.get(int(w.actor), 0)) <= int(w.most)
		_say(kept and placed.all(func(o): return int(o.get("summoned_by", 0)) == (a.node as Node3D).get_instance_id()), "of each kind no more than its record allows: %s" % [each])
		_say(placed.any(func(o): return o.has("fight") and String(o.fight.state) != "idle"), "those called fight")
		_say(c.casts._room(c, a.merged({"summoned_by": 0, "summons_made": 0}, true), m, {0: 0}) > 0 and c.casts._room(c, a.merged({"summoned_by": 1, "summons_made": 0}, true), m, {0: 0}) == 0, "one that was called calls nobody")
		var had: int = hero.experience
		c.strike(placed[0], {"scalar": 1e9, "damage_type": 0}, 1)
		if not placed[0].get("dead", false):
			arena.hurt(placed[0], 1e12)
			c._died(placed[0])
		_say(hero.experience == had, "one that was called gives no experience")
		m = m.duplicate(true)
		var by := {"node": a.node, "actor": int(a.actor)}
		placed[-1]["dead"] = false
		placed[-1].erase("fight")
		placed[-1].life = placed[-1].life_max
		c._monsters[int(a.actor)] = m
		m.summons.die_with = true
		c.casts.died(c, by)
		_say(placed[-1].get("dead", false), "with bKillSummonsOnDeath they fall with who called them")
	_gone()

	# what its AI names (depends.gd): the clip alone is no cast
	placed.clear()
	var named: Dictionary = Depends.ai_powers(s, JSON.parse_string(s.record_json(int(ids["spider_adult"]))).ptMonsterData[0].arAIBehaviors.filter(func(x): return x != null))
	a = _one("spider_adult")
	m = c.monster(int(a.actor))
	_say((m.attacks as Array).any(func(x): return named.has(int(x.power))) and not (m.summons.who as Array).is_empty(), "spider_adult: its AI names %d powers, its blows among them; its record says whom it may call" % named.size())
	_say(_cast_of(a, "summon").is_empty(), "but no AI names Spider_SpiderHost_Summon: it does not call (%s)" % [(m.casts as Array).map(func(x): return x.name)])
	_until(func(): return false, 60.0)
	_say(placed.is_empty(), "in 60 s of fight it brought nobody")
	_say(Depends.ai_powers(s, [-5]).is_empty(), "an AI the table does not know names nothing")
	var blow: Array = m.attacks
	var strange := [{"power": int(ids["spider_adult"]) * -1, "name": "no_such_summon", "set": "none"}]
	_say(Casts.left_out(s, int(a.actor), [-5], blow, strange).is_empty() and Casts.left_out(s, int(a.actor), [156785], [], strange).is_empty(), "one whose AI names none of its powers keeps all it has")
	_say(Casts.left_out(s, int(a.actor), [156785], blow, strange).size() == 1, "one whose AI names its blows loses the cast it does not name")
	_gone()
	# the skeleton boss: its AI names two of its three, the third is called after it
	a = _one("skeleton_boss")
	m = c.monster(int(a.actor))
	var kept_all: Array = (m.casts as Array).map(func(x): return x.name)
	_say(["skeleton_boss_summon_skeletons", "skeleton_boss_summon_initial", "skeleton_boss_rez_skeletons"].all(func(n): return n in kept_all), "skeleton_boss keeps all its casts: %s" % [kept_all])
	_say(range((m.casts as Array).size()).all(func(i): return m.casts[i].slot == Casts.SLOT + str(i)), "and each has a clip's place of its own")
	placed.clear()
	_until(func(): return not placed.is_empty(), 60.0)
	_say(not placed.is_empty(), "it calls: %s" % [placed.map(func(o): return int(o.actor))])
	_gone()

	# who calls others is struck first
	a = _one("cultist_summoner_fire")
	var near := _add("spider_adult", hero.position + Vector3(2, 0, 0))
	var bot := Bot.new()
	hero.ambient = arena
	a.node.position = hero.position + Vector3(-11, 0, 0)
	c.ambient.life_of(a)
	c.ambient.life_of(near)
	c._fight(a).state = "idle"
	c._fight(near).state = "chase"
	_say(is_same(bot._choose_foe(hero, null), near), "one who calls and does not fight yet is left alone: the bot takes the nearest")
	a.fight.state = "chase"
	_say(c.comes_first(a, 11.0) and not c.comes_first(near, 2.0) and is_same(bot._choose_foe(hero, null), a), "once he fights, the bot turns on him, 11 m away, before the spider at 2 m")
	_say(not c.comes_first(a, 60.0), "not from 60 m")
	a["summoned_by"] = 1
	_say(not c.comes_first(a, 11.0) and is_same(bot._choose_foe(hero, null), near), "one that was called calls nobody and has no turn before others")
	a.erase("summoned_by")
	a["summons_made"] = int(c.monster(int(a.actor)).summons.total)
	_say(int(a.summons_made) <= 0 or not c.comes_first(a, 11.0), "nor one who has called all he may (%d)" % int(a.summons_made))
	bot.free()
	_gone()

	# the fallen raised
	placed.clear()
	a = _one("fallen_shaman")
	k = _cast_of(a, "raise")
	_say(not k.is_empty(), "fallen_shaman raises the fallen: %s, within %.1f m" % [k.get("name", "-"), Casts._near(k) if not k.is_empty() else 0.0])
	var looks := {}      # the plain, the cold and the lightning one cast each in its own colours
	for name in ["fallen_shaman", "fallen_shaman_cold", "fallen_shaman_lightning"]:
		var variant := int(JSON.parse_string(s.record_json(int(ids[name]))).get("eVariantType", -1))
		var its := []
		for e in k.shows:
			StateLooks._events(s, int(String(e.name).trim_prefix("clip")), 0.0, 0, false, 0, 0, Transform3D.IDENTITY, false, its, variant)
		looks[str(its.filter(func(e): return e.has("particle")).map(func(e): return e.particle))] = its.size()
	_say(looks.size() == 3 and not looks.has("[]"), "the variants of the shaman have effects of their own: %s" % [looks.values()])
	var body := _add("fallen_grunt_sword_fire", Vector3(at, 2, 0))
	arena.life_of(body)
	arena.hurt(body, 1e9)
	_until(func(): return not placed.is_empty())
	if not placed.is_empty():
		_say(placed[0].how.get("key", "") == "Resurrect" and String((placed[0].player as AnimationPlayer).assigned_animation) == "enter", "it rises by its own clip, %s" % placed[0].how.get("key", "none"))
	_say(placed.size() == 1 and not (body.node as Node3D).visible and int(placed[0].actor) == int(body.actor), "its fallen grunt stands again and the body is gone")
	_gone()

	# further payloads
	a = _one("Goatman_brute_phys")
	var two := {}
	for x in c.monster(int(a.actor)).attacks:
		if not (x.later as Array).is_empty():
			two = x
			break
	_say(not two.is_empty(), "goatman_brute has a blow of several payloads: %s, then %s" % [two.get("name", "-"), two.get("later", [])])
	if not two.is_empty():
		var blows := []
		c.hero_hurt.connect(func(damage, _by): blows.append(damage))
		c._fight(a).state = "chase"
		a.fight["next"] = two
		a.fight["cool"] = {}
		for x in c.monster(int(a.actor)).casts:
			a.fight.cool[int(x.power)] = 1e9
		_until(func(): return String(a.fight.state) == "swing", 10.0)
		blows.clear()
		_until(func(): return String(a.fight.state) != "swing", 10.0)
		_say(blows.size() == 1 + (two.later as Array).size(), "one swing of it lands %d times: %s" % [blows.size(), blows])
	print("check: %s" % ("all passed" if failed == 0 else "%d FAILED" % failed))
	get_tree().quit(1 if failed > 0 else 0)
