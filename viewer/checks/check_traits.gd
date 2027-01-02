# The special traits of champions and elites (monster_traits.gd): what is read of them, how they are given, and that each kind does its
# work in the fight, with the real combat.gd and the game's records on a made-up flat ground: no window, no world.
#   timeout 110 Godot --headless --path <repo> res://viewer/checks/check_traits.tscn -- <game dir> <definitions.json> [list]
# NOT CHECKED here: how they look, the names under the life's bar, that the scene loads their clip.
extends "res://viewer/checks/check_zones.gd"

const Ranks = preload("res://viewer/ranks.gd")
const Traits = preload("res://viewer/monster_traits.gd")
var all := {}


# A floor without an end, for the ways he is drawn along.
class Flat extends RefCounted:
	func nav_floor(p: Vector3, _reach := 0): return Vector3(p.x, p.y, 0.0)
	func nav_column(_p: Vector3, _below: int, _above: int) -> String: return "..."
	func nav_search(_from: Vector3, to: Vector3, _near := 0.0, _over := false, _most := 0) -> Dictionary: return {"reached": true, "path": PackedVector3Array([to])}
	func nav_straight(_a: Vector3, _b: Vector3) -> bool: return true
	func nav_version() -> int: return 1


class Bodies extends Node:
	var all := []
	var spent := 0
	func put(b): all.append(b)
	func drop(b): all = all.filter(func(o): return not is_same(o, b))
	func near(_p): return all
	func within(_p, _r): return []


func _runs(seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		c.traits.fly(c, DT)
		t += DT


func _named(name: String) -> Dictionary:
	for t in all.values():
		if t.name == name:
			return t
	return {}


# One foe with this trait alone, `far` m off, in the fight; it stays there and only the trait works on the hero.
func _with(name: String, far := 2.0) -> Dictionary:
	var a := _new([])
	a.node.position = Vector3(0.25 + far, 0.25, 0)
	a["rank"] = 2
	a["traits"] = [_named(name)]
	a["trait_waits"] = {}
	a["trait_asked"] = true
	c.traits.clear()
	States.clear(c.on_hero)
	hero.life = 1e9
	return a


# Its own power alone is used, `seconds` pass; what the hero lost.
func _uses(a: Dictionary, seconds := 3.0, away := false) -> float:
	for d in a.traits[0].does:
		if d.form in ["shot", "place", "round", "leaps", "shield", "calls", "stands", "pulls"] and (d.cast or d.form == "round"):
			c.traits.cast(c, a, d)
	if away:
		hero.position += Vector3(-20, 0, 0)
	var t := 0.0
	while t < seconds:
		c.traits.fly(c, DT)
		c.missiles.tick(DT)
		c.casts.bring(c)
		t += DT
	return 1e9 - float(hero.life)


func _checks(_ids: Dictionary, args: PackedStringArray) -> void:
	var began := Time.get_ticks_msec()
	Traits._all = null
	all = Traits.all(Combat.new(c.storage))
	print("  read in %d ms" % (Time.get_ticks_msec() - began))
	var drawn: Array = all.values().filter(func(t): return t.draw)
	if args.has("list"):
		for t in all.values():
			if t.draw or args.has("all"):
				print("  %s \"%s\" %s: %s" % [t.name, t.label, t.category, t.does.map(func(d): return [d.form, d.what, d.v, "blows %s" % [d.blows], "lays %s" % [d.lays], "wide %.1f" % d.wide, "heaps %d" % d.heaps, d.looks])])
	_say(all.size() > 100 and drawn.size() >= 35, "%d traits, %d can be drawn" % [all.size(), drawn.size()])
	_say(drawn.all(func(t): return t.label != "" and t.icon != 0), "each of them has a name and a picture %s" % [drawn.filter(func(t): return t.label == "" or t.icon == 0).map(func(t): return t.name)])
	print("  the name and picture alone: %s" % [drawn.filter(func(t): return t.does.all(func(d): return d.form == "none")).map(func(t): return t.name)])
	_say(_named("Frozen").does.size() == 2 and _named("Frozen").does[1].name == "MonsterAffix_Frozen_Cast", "a trait's cast is found by its AI state")

	# given
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var none := func(_t): return false
	Rules.for_now("fight.difficulty_tier", 1)
	var sizes := [Ranks.CHAMPION, Ranks.ELITE, Ranks.SUPER_ELITE].map(func(r): return Traits.roll(r, 60, {}, {}, none, rng).size())
	_say(sizes == [1, 2, 1], "tier 1: champion, elite, super elite have %s" % [sizes])
	Rules.for_now("fight.difficulty_tier", 50)
	sizes = [Ranks.CHAMPION, Ranks.ELITE, Ranks.SUPER_ELITE].map(func(r): return Traits.roll(r, 60, {}, {}, none, rng).size())
	_say(sizes == [3, 4, 4], "tier 50: %s" % [sizes])
	var fits := true
	for i in 300:
		var got: Array = Traits.roll(2, 60, {"never": [_named("Frozen").sno]}, {}, none, rng)
		for t in got:
			fits = fits and t.name != "Frozen" and got.count(t) == 1 and got.filter(func(g): return g.category == t.category).size() <= Traits._may(t.category, 2, 9)
	_say(fits, "300 drawn: none twice, none forbidden, no more of a category than its table allows")
	Rules.for_now("fight.difficulty_tier", 1)
	var own := {"fixed": [[_named("Fire_Enchanted").sno, 1], [_named("Waller").sno, 30]], "never": []}
	_say(Traits.roll(0, 10, own, {}, none, rng).map(func(t): return t.name) == ["Fire_Enchanted"] and Traits.roll(0, 30, own, {}, none, rng).size() == 2, "the fixed ones by their least level")
	_say(Traits.roll(2, 60, own, {"more": 1}, none, rng).size() == 3, "a spawner adds one")
	_say(Traits.roll(0, 60, {}, {}, none, rng).is_empty(), "a common one has none")
	var it: Dictionary = c.monster(1056401)
	_say(it.traits.fixed.map(func(f): return all[f[0]].name) == ["Fire_Enchanted", "FireOrbs"], "goatman_brute_scos_unique's own two")
	_say(it.has("trait_clip"), "its anim sets have the clip of the casts")

	# in the fight
	var a := _new([])
	a["rank"] = 2
	_go(0.2)
	_say(a.get("traits", []).size() == 2, "an elite of the fight has %s" % [a.get("traits", []).map(func(t): return t.name)])
	a = _new([])
	_go(0.2)
	_say(not a.has("traits"), "a common one has none")

	for name in ["Fire_Enchanted", "Frozen", "Plaguebearer", "FireOrbs", "SawBlades", "Orbiter", "Chaos", "Teleporter"]:
		a = _with(name)
		var lost := _uses(a, 6.0)
		a = _with(name)
		var spared := _uses(a, 6.0, true)
		_say(lost > 0.0 and spared == 0.0, "%s: %.0f of life, %.0f to one who has left the place" % [name, lost, spared])
	a = _with("Frozen")
	_uses(a)
	_say(c.on_hero.has("states"), "Frozen: it holds him too: %s" % [c.on_hero.get("states", {}).get("kinds", {}).keys()])
	a = _with("CripplingAura")
	_go(0.0)
	c._fight(a)
	a.fight.state = "chase"
	for i in 100:
		c.traits.tick(c, a, DT)
	_say(States._has(c.on_hero, States.SLOW), "Crippling Aura slows him who is near")
	a = _with("Teleporter", 15.0)
	_uses(a, 0.1)
	_say(a.node.position.distance_to(hero.position) < 3.0, "Teleporter comes to him")
	a = _with("ReflectDamage")
	_uses(a, 0.1)
	_say(a.get("boons", {}).has("shield"), "Reprisal has a shield")
	a = _with("Summoner")
	var n: int = arena.actors.size()
	_uses(a, 0.2)
	var who: Array = c.monster(foe).summons.who
	var came: Array = arena.actors.slice(n)
	_say(not came.is_empty() and came.all(func(o): return who.any(func(w): return int(w.actor) == int(o.actor)) if not who.is_empty() else int(o.actor) == foe),
		"Summoner calls %d of %s (its record names %d)" % [came.size(), came.map(func(o): return o.actor), who.size()])

	# what is put down
	var bodies := Bodies.new()
	hero.bodies = bodies
	a = _with("Waller", 6.0)
	n = arena.actors.size()
	_uses(a, 0.1)
	var boxes: Array = bodies.all.map(func(b): return b.box.half)
	_say(c.traits.out.size() == 3 and boxes.size() == 3 and boxes.all(func(h): return h.distance_to(Vector2(0.25, 2.55)) < 0.01) and arena.actors.size() == n + 3, "Waller: three walls of its record's box, %s" % [boxes])
	_say(bodies.all.all(func(b): return hero._edge_of_box(b.box, hero.position).z > hero.radius), "none of them on the hero")
	_say(is_equal_approx(float(c.traits._all[a.traits[0].sno].does[1].stands.seconds), 5.0), "for the 5 s of its buff")
	_say(arena.actors.slice(n).all(func(o): return o.get("peace", false)), "nobody fights a wall")
	_runs(5.2)
	_say(c.traits.out.is_empty() and bodies.all.is_empty() and arena.actors.size() == n, "then they are gone")
	for name in ["Earthquake", "LightningTotems"]:
		a = _with(name)
		n = arena.actors.size()
		_uses(a, 0.1)
		var early := 1e9 - float(hero.life)
		_runs(2.2)
		var hurt := 1e9 - float(hero.life)
		hero.position += Vector3(-30, 0, 0)
		_runs(3.0)
		_say(early == 0.0 and hurt > 0.0 and is_equal_approx(1e9 - float(hero.life), hurt), "%s: what it puts down strikes him who stands by it, %.0f" % [name, hurt])
		_runs(9.0)
		_say(c.traits.out.is_empty() and arena.actors.size() == n, "%s: and goes" % name)
	hero.bodies = null
	a = _with("Vortex", 10.0)
	hero.storage = Flat.new()
	_uses(a, 0.1)
	var gap: float = c._gap(a, hero.position)
	_say(not c.traits._pull.is_empty() and gap > 5.0, "Tempest is about to pull him, %.1f m away" % gap)
	_runs(2.0)
	_say(c.traits._pull.is_empty() and absf(c._gap(a, hero.position) - 1.7) < 0.4, "and is done with it: he is %.1f m from it" % c._gap(a, hero.position))
	a = _with("Vortex", 30.0)
	var stood: Vector3 = hero.position
	for d in a.traits[0].does:
		if d.form == "pulls":
			c.traits.cast(c, a, d)
	_runs(2.0)
	_say(hero.position == stood and c.traits._pull.is_empty(), "one 30 m off does not")
	hero.storage = null

	# for its side
	a = _with("Shielded")
	var by := _foe(a.node.position + Vector3(0, 3, 0))
	var far := _foe(a.node.position + Vector3(0, 40, 0))
	for o in [a, by, far]:
		c._fight(o)
		o.fight.state = "chase"
	c._fighters_of = null
	for i in 90:
		c.traits.tick(c, a, DT)
	_say([a, by, far].map(func(o): return Traits.takes(o, 100.0, 0)) == [0.0, 0.0, 100.0], "Shielded: it and the one near it are not harmed")
	for i in 100:
		Traits.covered(by, DT)
	_say(Traits.takes(by, 100.0, 0) == 100.0, "for a while")
	a = _with("LifeLink")
	by = _foe(a.node.position + Vector3(0, 3, 0))
	for o in [a, by]:
		c._fight(o)
		o.fight.state = "chase"
	c._fighters_of = null
	c.traits.tick(c, a, DT)
	var left: float = Traits.takes(a, 100.0, 0)
	c.traits.tick(c, a, DT)
	_say(is_equal_approx(left, 50.0) and is_equal_approx(1e9 - float(by.life), 50.0), "Life Link: of 100 each bears half (%.0f, %.0f)" % [left, 1e9 - float(by.life)])
	a = _with("RestorativeFountain")
	c._fight(a)
	a.fight.state = "chase"
	a.life = 5e8
	c._fighters_of = null
	for i in 90:
		c.traits.tick(c, a, DT)
	_say(float(a.life) >= 6e8, "Restorative Fountain: back to %.0f %% of its life" % (float(a.life) / 1e7))
	a = _with("ShieldBreaker")
	_say(Traits.breaks(a) == 2.0 and Traits.breaks(by) == 1.0, "Shield Breaker counts twice against a barrier")

	# what it bears
	a = _with("PhysicalResist")
	_say(is_equal_approx(Traits.takes(a, 100.0, 0), 80.0) and Traits.takes(a, 100.0, 1) == 100.0, "Physical Resist: 20 %% of the plain damage alone")
	a = _with("ElementalResist")
	_say(Traits.takes(a, 100.0, 0) == 100.0 and is_equal_approx(Traits.takes(a, 100.0, 3), 80.0), "Elemental Resist: of the others")
	a = _with("Suppressor", 10.0)
	_say(Traits.takes(a, 100.0, 0, hero.position) == 0.0 and Traits.takes(a, 100.0, 0, a.node.position + Vector3(2, 0, 0)) == 100.0, "Suppressor: only blows from near")
	a = _new([])
	a["rank"] = 2
	Rules.for_now("fight.traits_drawn", false)
	for name in ["Commanding", "FleetFoot"]:
		a["said_traits"] = (a.get("said_traits", {"fixed": []}) as Dictionary)
		a.said_traits.fixed.append(_named(name).sno)
	_go(0.2)
	Rules.for_now("fight.traits_drawn", null)
	c._lay_on(a, {"power": 1, "name": "x", "lays": [{"cc": 2, "seconds": 3.0, "v": 0.0}]}, 60, c.state_with(a))
	_say(not States.stunned(a), "Unstoppable: no stun holds it")
	_say(is_equal_approx(c.MonsterCasts.times(a, "pace"), 1.25), "Frenzied: a quarter quicker")

	# deaths
	a = _with("Avenger")
	c._fight(a)
	for i in 4:
		var o := _foe(a.node.position + Vector3(1, i, 0))
		c._died(o)
	_say(is_equal_approx(c.MonsterCasts.times(a, "blow"), 1.75), "Avenger: x%.2f after four deaths near it, three count" % c.MonsterCasts.times(a, "blow"))
	a = _with("Martyrdom", 1.0)
	c._fight(a)
	a.dead = true
	c._died(a)
	c.traits.fly(c, 2.0)
	_say(1e9 - float(hero.life) > 0.0, "Martyrdom strikes as it falls")
	a = _with("Splitter")
	n = arena.actors.size()
	c._fight(a)
	a.dead = true
	c._died(a)
	_say(arena.actors.size() == n + 2, "Splitter leaves %d" % (arena.actors.size() - n))

	# all drawn ones, a whole fight each
	for t in drawn:
		a = _with(t.name, 3.0)
		_go(6.0)
	_say(true, "each of the %d fought 6 s" % drawn.size())
