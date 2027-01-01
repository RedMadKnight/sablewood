# The fight's numbers out of GlobalData and the fields of powers, monsters and spawners beside them, each doing its work with the real combat.gd and
# the game's records on a made-up flat ground: when a foe gives up, when the hero is in a fight, the globals' slows, how fast missiles fly and what
# is seen where they end, ropes between bodies, walls that stop foes too, the bonuses of tags, what a spawner's record says.
#   timeout 200 Godot --headless --path <repo> res://viewer/checks/check_fight_globals.tscn -- <game dir> <definitions.json>
# NOT CHECKED here: how any of it looks.
extends "res://viewer/checks/check_traits.gd"

const Missiles = preload("res://viewer/missiles.gd")
const BoxWay = preload("res://viewer/box_way.gd")
const Loot = preload("res://viewer/loot.gd")
const MonsterCasts = preload("res://viewer/monster_casts.gd")


func _id(group: int, name: String) -> int:
	for e in c.storage.toc_entries(group):
		if String(e.name).to_lower() == name.to_lower():
			return int(e.id)
	return -1


# A foe in the fight at `far` m, its own place under it.
func _after_him(far: float) -> Dictionary:
	var a := _new([])
	a.node.position = Vector3(0.25 + far, 0.25, 0)
	a["trait_asked"] = true
	c._fight(a)
	a.fight.state = "chase"
	return a


func _checks(ids: Dictionary, _args: PackedStringArray) -> void:
	# the globals
	var two = load("res://viewer/stats.gd").new(c.storage)
	_say(is_equal_approx(two.retreat.radius, 75.0) and two.fight_numbers == c.stats.fight_numbers and not two.rank_looks.is_empty(), "every Stats has the globals' numbers, not the first alone")
	var n: Dictionary = c.stats.fight_numbers
	_say(n.radius == 8.0 and n.over == 4.0 and n.slows.size() == 3 and n.hit_effect > 0, "in a fight: %s" % [n])
	_say(c.stats.kill_xp(10, 2) > 5 * c.stats.kill_xp(10) and c.stats.kill_xp(10, 1) > 2 * c.stats.kill_xp(10), "experience for a plain one %d, a champion %d, an elite %d" % [c.stats.kill_xp(10), c.stats.kill_xp(10, 1), c.stats.kill_xp(10, 2)])

	# slows
	var p: Dictionary = c._rec(_id(29, "knight_brute_attk_slam"))
	var got := []
	for i in p.arPayloads.size():
		got += c._attack_lays(p, i).filter(func(l): return int(l.get("cc", -1)) == States.SLOW)
	_say(not got.is_empty() and got.all(func(l): return n.slows.any(func(s): return is_equal_approx(s, l.v))), "a slow of the globals' share: %s" % [got])
	_say(c.stats.slow_of({"bUseGlobalSlowAmount": 1, "eGlobalSlowAmountType": 2}) == n.slows[2] and c.stats.slow_of({"tSlowAmount": {}}) == -1.0, "a buff's own stays its own")

	# giving up
	var m: Dictionary = c.monster(foe)
	var boss: Dictionary = c.monster(_id(1, "WorldBoss_AbyssLord"))
	_say(m.retreats and not boss.retreats and boss.world_boss and is_inf(c._leash(boss)) and is_equal_approx(c._leash(m), 75.0), "one that retreats follows %.0f m, a boss without end" % c._leash(m))
	_say(is_equal_approx(c._leash({"retreats": true, "world_boss": true}), 40.0), "a world boss that does: 40 m")
	for k in [[0, 5.0], [4, 10.0]]:
		var a := _after_him(20.0)
		a["rank"] = k[0]
		var t := 0.0
		while t < 30.0 and not c._abandons(a, a.fight, m, m.attack, 200.0, hero.position, DT):
			t += DT
		_say(absf(t - float(k[1])) < 0.2, "rank %d gives up after %.1f s" % [k[0], t])
	var a := _after_him(20.0)
	var gap := 200.0
	var gave := false
	for i in 300:
		gap -= 0.06
		gave = gave or c._abandons(a, a.fight, m, m.attack, gap, hero.position, DT)
	_say(not gave, "not while it comes nearer")
	for i in 300:
		if i % 60 == 0:
			a["struck"] = [1000 + i, 0]
		gave = gave or c._abandons(a, a.fight, m, m.attack, 200.0, hero.position, DT)
	_say(not gave, "nor while it is struck")
	for i in 300:
		gave = gave or c._abandons(a, a.fight, m, m.attack, 2.0, hero.position, DT)
	_say(not gave, "nor one he stands before")

	# in a fight
	a = _after_him(6.0)
	_go(DT)
	_say(c.fighting(), "one after him 6 m off: a fight")
	arena.take_out(a)
	c._fighters_of = null
	_go(3.0)
	var still: bool = c.fighting()
	_go(1.5)
	_say(still and not c.fighting(), "over 4 s after the last of it")
	a = _after_him(6.0)
	c.on_hero.erase("to_show")
	c._blow(a, {"name": "x", "power": 0, "scalar": 0.1, "reach": 3.0, "damage_type": 0, "lays": []})
	_say((c.on_hero.get("to_show", []) as Array).any(func(s): return s.name == "fx%d@0" % n.hit_effect), "the globals' effect is seen on the hero struck")

	# missiles
	p = c._rec(_id(29, "skeleton_ranged_attack"))
	_say(is_equal_approx(Missiles.speed_of(c, p), 30.0) and is_equal_approx(Missiles.speed_of(c, c._rec(_id(29, "hollow_seeker"))), 12.0), "the archer's bolt flies 30 m/s by its formula, the seeker's 12")
	var shot := {"reach": 30.0, "scalar": 0.1, "name": "x", "missile": {"speed": 30.0}}
	_say(is_equal_approx(c.loose(a, shot, null, 15.0), 0.5), "and is 15 m off in half a second")
	p = c._rec(_id(29, "vampire_caster_attk"))
	var cold: Dictionary = Missiles.hits_of(c, p, "cold")
	var other: Dictionary = Missiles.hits_of(c, p, "shadow")
	_say(cold.target == 798198 and cold.scene == 582053 and cold.expired == 582072 and cold.seconds == 2.0, "a cold bolt ends as its record says: %s; a shadow one %s" % [cold, other])
	c.missiles.clear()
	shot.missile = {"actor": 1, "shows": [], "speed": 30.0, "hits": cold}
	hero.position = Vector3(50, 0, 0)
	c._land(a, shot, Vector3.ZERO, hero.position, true)
	var seen: Array = c.missiles.bodies().map(func(b): return b[0].shows.keys()[0])
	_say(seen == ["fx582072@0"], "one that reaches nobody ends in the open: %s" % [seen])
	c.missiles.tick(2.1)
	_say(c.missiles.bodies().is_empty(), "for the 2 s the record tells")

	# a skill cast by itself
	var bolt: Dictionary = c.hero_skill(int(ids["sorcererm"]), _id(29, "Sorcerer_ChainLightning"))
	_say(int(bolt.get("auto_effect", -1)) == 298235, "Chain Lightning set off by another skill shows sorc_chainLightning_cast")
	a = _after_him(4.0)
	c.on_hero.erase("to_show")
	c.guard.sets_off = {-5: {"left": 1.0, "uses": [bolt]}}
	c.guard._sets_off(c, {"learned": true, "power": 1, "name": "x"})
	_say((c.on_hero.get("to_show", []) as Array).any(func(s): return s.name == "fx298235@0"), "on the hero")
	c.guard.clear()

	# ropes and chains
	all = Traits.all(c)
	for name in ["LifeLink", "Shielded", "FireChains"]:
		a = _with(name)
		var o: Dictionary = arena.add(foe, Vector3(10.25, 0.25, 0), CLIPS)
		var far: Dictionary = arena.add(foe, Vector3(200, 0.25, 0), CLIPS)
		for x in [o, far]:
			arena.life_of(x)
			x["traits"] = a.traits
			x["trait_waits"] = {}
			x["trait_asked"] = true
		c._fighters_of = null
		for x in [a, o, far]:
			c._fight(x)
			x.fight.state = "chase"
		var ties := 0
		var ropes := 0
		for i in 100:
			for x in [a, o, far]:
				c.traits.tick(c, x, DT)
			c.traits.fly(c, DT)
			ties = maxi(ties, c.traits._ties.size())
			for t in c.traits._ties.values():
				ropes = maxi(ropes, t.ropes.size())
		_say(ties > 0 and ropes > 0 and c.traits._ties.values().all(func(t): return not is_same(t.a, far) and not is_same(t.o, far)), "%s: %d ropes of %d strands between those near" % [name, ties, ropes])
		if name == "FireChains":
			hero.position = Vector3(6, 0.25, 0)
			hero.life = 1e9
			for i in 20:
				c.traits.tick(c, a, DT)
				c.traits.tick(c, o, DT)
			var lost: float = 1e9 - hero.life
			hero.position = Vector3(6, 4, 0)
			hero.life = 1e9
			for i in 20:
				c.traits.tick(c, a, DT)
				c.traits.tick(c, o, DT)
			_say(lost > 0.0 and hero.life == 1e9, "who stands in a chain is struck (%.0f), who stands by it is not" % lost)
		o["dead"] = true
		_runs(0.1)
		_say(c.traits._ties.values().all(func(t): return not is_same(t.a, o) and not is_same(t.o, o)), "they go with who falls")
		c.traits.clear()

	# walls
	var wall := {"at": Vector2(5, 0), "x": Vector2(1, 0), "y": Vector2(0, 1), "half": Vector2(0.25, 2.5)}
	var line := PackedVector3Array([Vector3(0, 0, 0), Vector3(10, 0, 0)])
	var way: Dictionary = BoxWay.around(line, [wall], 0.5)
	var meets := false
	for i in way.path.size() - 1:
		meets = meets or BoxWay.crosses(BoxWay.grown(wall, 0.45), way.path[i], way.path[i + 1])
	_say(way.whole and way.path.size() == 4 and way.path[-1] == line[1] and not meets, "a way round a wall: %s" % [way.path])
	_say(BoxWay.around(line, [wall.merged({"at": Vector2(5, 50)}, true)], 0.5).path == line, "one that crosses none stays")
	var ring := [wall.merged({"at": Vector2(7.5, 0)}, true), wall.merged({"at": Vector2(12.5, 0)}, true)]
	for y in [-2.5, 2.5]:
		ring.append({"at": Vector2(10, y), "x": Vector2(0, 1), "y": Vector2(1, 0), "half": Vector2(0.25, 2.75)})
	way = BoxWay.around(line, ring, 0.5)
	_say(not way.whole and way.path[-1].x < 7.0, "walled in all round: it ends before the wall, %s" % [way.path[-1]])
	_say(not BoxWay.around(line, [wall], 0.5, func(_p, _q): return false).whole, "nor over ground nobody walks on")
	a = _with("Waller", 6.0)
	_uses(a, 0.1)
	var three: Array = c.traits.boxes()
	var shut: Array = range(16).filter(func(i):
		a.node.position = hero.position + Vector3(6, 0, 0).rotated(Vector3(0, 0, 1), TAU * i / 16.0)
		return c.barred(a, hero.position))
	_say(three.size() == 3 and shut.size() >= 9 and shut.size() < 16, "the Waller's three walls stand between him and foes on %d of 16 sides" % shut.size())
	a.node.position = hero.position + Vector3(6, 0, 0).rotated(Vector3(0, 0, 1), TAU * shut[shut.size() / 2] / 16.0)
	arena.storage = Flat.new()
	c._way(a, hero.position)
	var cut := false
	for i in (a.path as PackedVector3Array).size() - 1:
		cut = cut or three.any(func(w): return BoxWay.crosses(w.box, a.path[i], a.path[i + 1]))
	_say(a.path.size() > 2 and not cut and a.path[-1].distance_to(hero.position) < 0.1, "a foe goes round them to him: %s" % [a.path])
	_runs(5.3)
	_say(c.traits.boxes().is_empty() and not c.barred(a, hero.position), "once they are gone nothing does")
	arena.storage = null

	# tags
	var limits: Dictionary = Traits._limits.tags
	var with: Array = limits.keys().filter(func(k): return limits[k].life > 0.0 and limits[k].blow > 0.0)
	a = _new([])
	a["said_tags"] = with.slice(0, 1)
	_go(DT * 2)
	_say(not with.is_empty() and is_equal_approx(a.life_max, 1e9 * (1.0 + limits[with[0]].life)) and is_equal_approx(MonsterCasts.times(a, "blow"), 1.0 + limits[with[0]].blow), "%d tags give life or blows; one: %s" % [with.size(), limits[with[0]] if not with.is_empty() else {}])

	# what comes out of a spawner
	var out := {}
	for name in ["BSK_HellSeeker_BarbF_Spawner", "S02_DRLG_Spawner_Boss_BloodSeeker_Council_ambush", "SMP_usz_harbingers", "X1_Raid_RDC_Spawner_Event_Demon", "QST_VGN_S01_Boss_Brazier_LesserMalignant_Spiders", "S01_DRLG_Spawner_Goatman_Family_Ambush_Malignant"]:
		var said: Dictionary = c.placements({"tMarkerSet": [{"nID": 1, "snoname": {"group": 1, "sno": _id(1, name), "name": name}, "transform": {"wp": [0, 0, 0]},
			"ptBase": [{"__type": "MarkerActorData", "eActorType": 2, "eGizmoType": 28}]}]})
		out[name] = said.spawners[0].said if not said.spawners.is_empty() else {}
	_say(out.values().any(func(s): return s.has("out_fx")) and out.values().any(func(s): return s.has("said_tags")), "a spawner says of those it puts out: %s" % [out])
	a = _new([])
	a["out_fx"] = [520317]
	_go(DT * 2)
	_say((a.get("to_show", []) as Array).any(func(s): return s.name == "fx520317@0") or a.get("shows", {}).has("fx520317@0"), "its effect is seen on him")

	# a goblin leaves a thing for certain
	var goblin := _id(1, "treasure_goblin")
	_say(c.monster(goblin).get("loot_sure", false) and not m.loot_sure, "the treasure goblin's record forces its loot, a common foe's does not")
	Rules.for_now("loot.item_chance", 0.0)
	var loot = Loot.new(Things.new(), null, -1)
	var kill := {"level": 1, "monster": {}, "sure": false, "gold": 0}
	_say((loot._draw_kill(kill).item as Dictionary).is_empty() and not (loot._draw_kill(kill.merged({"forced": true})).item as Dictionary).is_empty(), "with no chance for a thing the forced one leaves one")


class Things extends RefCounted:
	func draw(_kinds, _level, _class, _rng) -> Dictionary: return {"name": "thing"}
