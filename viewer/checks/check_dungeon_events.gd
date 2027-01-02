# What the affixes of dungeons bring about (dungeon_events.gd): what is read of every event and every "Killing a monster...", and that each
# form does its work in the fight, with the real combat.gd and the game's records on a made-up flat ground: no window, no world.
#   timeout 110 Godot --headless --path <repo> res://viewer/checks/check_dungeon_events.tscn -- <game dir> <definitions.json>
# NOT CHECKED here: how they look, where they stand in a real dungeon.
extends "res://viewer/checks/check_zones.gd"

const Events = preload("res://viewer/dungeon_events.gd")
const Affixes = preload("res://viewer/dungeon_affixes.gd")
var ev := Events.new()
var d := {}
var by := {}
var placed := []


func _put(names: Array) -> Dictionary:
	hero.life = 1e9
	hero.position = Vector3(0.25, 0.25, 0)
	c.traits.clear()
	States.clear(c.on_hero)
	ev.put(Events.read(c, d, names.map(func(n): return by[n])))
	return ev.list[0] if not ev.list.is_empty() else {}


# The events alone work, as in a fight.
func _pass(seconds: float, walks := Vector3.ZERO) -> float:
	var t := 0.0
	while t < seconds:
		c._calm = 0.0      # (the events alone work: nobody else keeps him in a fight)
		ev.tick(DT)
		c.traits.fly(c, DT)
		States.tick(c.on_hero, DT)
		hero.position += walks * DT
		t += DT
	return 1e9 - float(hero.life)


func _checks(_ids: Dictionary, _args: PackedStringArray) -> void:
	_say(Affixes.path(c.storage, "plpl") != "", "the affixes' file")
	d = Affixes.data(c.storage)
	for id in d.affixes:
		by[d.affixes[id].name] = int(id)
	var began := Time.get_ticks_msec()
	var all := Events.read(c, d, d.affixes.keys().map(func(i): return int(i)))
	print("  read in %d ms" % (Time.get_ticks_msec() - began))
	for e in all:
		var p: Dictionary = e.get("power", {})
		print("  %s | %s | wait %.1f each %.1f chance %.1f | %s" % [e.name, e.form if e.form != "" else "NOT: " + e.why, e.get("wait", 0.0), e.get("each", 0.0), e.get("chance", 0.0),
			"blows %s lays %s delay %.2f wide %.1f looks %s field %s speed %.1f ring %s" % [p.blows, p.lays, p.delay, p.wide, p.looks, p.get("field", {}), e.get("speed", 0.0), e.get("ring", [])] if not p.is_empty()
			else "whom %s life %.2f most %d" % [e.get("whom", []), e.get("life", 0.0), e.get("most", 0)]])
	var runs: Array = all.filter(func(e): return e.form != "")
	_say(runs.size() >= 22, "%d of %d are carried out" % [runs.size(), all.size()])

	var a := _foe(Vector3(6, 0.25, 0))
	c._fight(a)
	a.fight.state = "chase"
	ev.take(c)
	var e := _put(["Major_Volcanic"])
	_say(e.form == "strike" and is_equal_approx(float(e.left), 10.0) and is_equal_approx(e.power.delay, 1.35), "a volcano each 10 s, 1.35 s after its warning")
	_say(_pass(10.5) == 0.0 and _pass(1.5) > 0.0, "it takes %.0f of him who stands" % (1e9 - hero.life))
	e = _put(["Major_Volcanic"])
	_say(_pass(12.0, Vector3(4, 0, 0)) == 0.0 and ev.told.size() == 1, "and nothing of him who runs")
	a.node.position = hero.position + Vector3(6, 0, 0)
	e = _put(["Major_StormbanesWrath"])
	_say(e.form == "follows" and float(e.wait) == 0.0 and e.ring == [14.0, 16.0] and is_equal_approx(e.gone, 30.0), "the monolith comes 14 to 16 m from him, speed %.1f" % e.speed)
	_pass(0.1)
	var far: float = e.thing.node.position.distance_to(hero.position)
	_say(far > 13.0 and far < 17.0, "it stands %.1f m off" % far)
	_say(_pass(25.0) > 0.0 and not e.thing.is_empty(), "it goes after him, strikes and stays")
	hero.position += Vector3(60, 0, 0)
	_pass(2.5)
	_say(e.thing.node.position.distance_to(hero.position) < 30.0, "he runs 60 m: it is near him again")
	e = _put(["Major_Drifting Shade"])
	_say(e.form == "follows" and is_equal_approx(float(e.left), 24.0) and e.power.has("field"), "a shade each 24 s")
	_pass(24.5)
	_say(not e.thing.is_empty(), "it comes")
	var t := 0.0
	while t < 20.0 and (e.out as Array).is_empty():
		_pass(0.2)
		t += 0.2
	_pass(3.0)
	_say(e.thing.is_empty() and 1e9 - hero.life > 0.0 and c.on_hero.has("states"), "it bursts on him and its field holds him: %s" % [c.on_hero.get("states", {}).get("kinds", {}).keys()])
	_pass(26.0, Vector3(1, 0, 0))
	_say((e.out as Array).filter(func(o): return o.has("field") and float(o.left) > 20.0).size() <= 1, "the field ends")
	e = _put(["Major_Lightning Storm"])
	_say(e.form == "storm" and is_equal_approx(float(e.left), 25.0), "a storm each 25 s")
	_pass(25.5)
	_say(not e.thing.is_empty() and _pass(5.0) > 0.0, "it strikes him outside the dome")
	e = _put(["Major_Lightning Storm"])
	_pass(25.5)
	hero.position = e.thing.node.position
	_say(_pass(5.0) == 0.0 and e.thing.is_empty(), "and not under it")

	c.casts.place = func(items: Array, done: Callable) -> bool:
		placed.append_array(items)
		var out := []
		for it in items:
			var o := _foe(it.position)
			out.append(o)
		done.call(out)
		return true
	e = _put(["Major_Nightmare Portal"])
	_say(e.form == "portal" and int(e.most) == 2 and (e.whom as Array).size() == 3 and is_equal_approx(float(e.left), 30.0), "a portal each 30 s, two of three kinds at a time")
	_pass(30.1)
	placed = []
	_pass(10.0)
	_say(placed.size() == 2, "it pours out %d" % placed.size())
	_pass(12.0)
	_say(e.thing.is_empty(), "it is gone after its time")
	placed = []
	e = _put(["Major_Horde_Undead"])
	_say(e.form == "horde" and is_equal_approx(float(e.life), 0.3) and is_equal_approx(float(e.left), 10.0), "the undead each 10 s with 30 % more life")
	_pass(41.0)
	_say(placed.size() == 6 and (e.out as Array).all(func(o): return is_equal_approx(float(o.a.life_max), 1.3e9) and int(o.a.summoned_by) == -1), "six at most: %d" % placed.size())
	placed = []
	e = _put(["Major_Bloody_Mess"])
	_say(e.form == "once" and is_equal_approx(float(e.each), 20.0), "the stalker, tried each 20 s")
	_pass(2000.0)
	_say(placed.size() == 1, "he comes once")

	e = _put(["Major_DeathPulse"])
	_say(e.when == "kill" and float(e.chance) == 0.0, "a pulse, with a chance no number says")
	e.chance = 1.0
	a.node.position = hero.position + Vector3(1, 0, 0)
	c.killed.emit(a)
	_say(_pass(3.0) > 0.0, "it takes %.0f of him beside the slain one" % (1e9 - hero.life))
	e = _put(["Major_Blood Blister"])
	_say(is_equal_approx(e.power.delay, 7.5) and is_equal_approx(e.power.wide, 8.0) and int(e.actor) == 291746, "a blister bursts after 7.5 s, 8 m wide")
	e = _put(["S12_Major_Bloody_Mess_Repeatable"])
	placed = []
	_pass(1500.0)
	_say(e.form == "once" and placed.size() == 1, "the Butcher, one at a time")
	e.out[0].a["dead"] = true
	_pass(1500.0)
	_say(placed.size() == 2, "slain, he comes anew")
	e = _put(["Major_Avenger"])
	_say(e.form == "rage" and is_equal_approx(e.share, 0.1) and int(e.most) == 10, "an avenger: 10 % more each, ten at most")
	e.chance = 1.0
	for i in 12:
		c.killed.emit(a)
	_pass(2.0)
	_say(is_equal_approx(load("res://viewer/monster_casts.gd").times(a, "blow"), 2.0), "twelve slain: those near strike twice as hard")
	ev.take(null)
	ev.put([])
	_say(c.traits.out.all(func(w): return w.left != INF), "nothing of them is left")
