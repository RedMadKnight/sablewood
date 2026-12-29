# What monsters do beside their blows (monster_casts.gd), played through combat.gd without a window, with check_fight.gd's
# stand-in scene. The records are the game's; the monster of each kind is looked for by its name.
#   Godot --headless --path <repo> res://viewer/checks/check_monster_casts.tscn -- <game dir> <definitions.json>
# A script error would leave it hanging: run it under `timeout`.
extends Node

const Combat = preload("res://viewer/combat.gd")
const Casts = preload("res://viewer/monster_casts.gd")
const Rules = preload("res://viewer/rules.gd")
const Fight = preload("res://viewer/checks/check_fight.gd")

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
		clips.append(String(k.slot))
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
	arena = Fight.Arena.new()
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
			var a: Dictionary = arena.add(int(it.actor), it.position, ["idle", "run", "attack", "death"])
			placed.append(a)
			out.append({"node": a.node, "actor": int(it.actor)})
		done.call(out)
		return true

	# words
	_say(Casts.words("Skeleton_Caster_SummonSkeletons") == ["skeleton", "caster", "summon", "skeletons"], "the words of a power's name: %s" % [Casts.words("Skeleton_Caster_SummonSkeletons")])
	_say(not ("summon" in Casts.words("cultist_summoner_attk_melee")), "a summoner's plain blow is no call")

	# a shield
	var a := _one("knight_melee_scos")
	var k := _cast_of(a, "shield")
	_say(not k.is_empty() and float(k.share) > 0.0, "knight_melee shields itself: %s, %.2f of its life for %s s" % [k.get("name", "-"), float(k.get("share", 0.0)), k.get("seconds", 0.0)])
	var t := _until(func(): return (a.get("boons", {}) as Dictionary).has("shield"))
	_say((a.get("boons", {}) as Dictionary).has("shield"), "the shield stands after %.1f s" % t)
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

	# a buff
	a = _one("wildlife_bear_scos")
	k = _cast_of(a, "buff")
	_say(not k.is_empty(), "wildlife_bear strengthens itself: %s, %.1f s" % [k.get("name", "-"), float(k.get("seconds", 0.0))])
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
	_until(func(): return false, 120.0)
	var stand := 0
	for o in placed:
		stand += int(not o.get("dead", false))
	var most := mini(int(m.summons.alive), Rules.whole("fight.cast_summons_most", 6))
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

	# the fallen raised
	placed.clear()
	a = _one("fallen_shaman")
	k = _cast_of(a, "raise")
	_say(not k.is_empty(), "fallen_shaman raises the fallen: %s, within %.1f m" % [k.get("name", "-"), Casts._near(k) if not k.is_empty() else 0.0])
	var body := _add("fallen_grunt_sword_fire", Vector3(at, 2, 0))
	arena.life_of(body)
	arena.hurt(body, 1e9)
	_until(func(): return not placed.is_empty())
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
