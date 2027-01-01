# How monsters move and what they do between their blows (monster_ways.gd), played through combat.gd without a window, with
# check_fight.gd's stand-in scene and the game's records: a pack, a shooter, a caster, an elite, a boss.
#   Godot --headless --path <repo> res://viewer/checks/check_behaviours.tscn -- <game dir> <definitions.json> [all]
# "all": also counts over every foe (minutes). A script error would leave it hanging: run it under `timeout`.
extends Node

const Combat = preload("res://viewer/combat.gd")
const Ways = preload("res://viewer/monster_ways.gd")
const Rules = preload("res://viewer/rules.gd")
const Stats = preload("res://viewer/stats.gd")
const Casts = preload("res://viewer/checks/check_monster_casts.gd")
const Fight = preload("res://viewer/checks/check_fight.gd")
const DT := 0.05

var failed := 0
var c
var arena
var hero
var s
var ids := {}
var at := 0.0


func _say(ok: bool, text: String) -> void:
	if not ok:
		failed += 1
	print("check: %s %s" % ["ok  " if ok else "FAIL", text])


func _add(name: String, where: Vector3) -> Dictionary:
	var id := int(ids.get(name.to_lower(), -1))
	c.know(id)
	var m: Dictionary = c.monster(id)
	if m.is_empty():
		_say(false, "%s (%d) is no monster" % [name, id])
		return {}
	var slots: Array = c.clip_slots(id, s.actor_animations(id).get("animations", {})).map(func(x): return String(x[0]))
	return arena.add(id, where, ["idle", "walk", "death"] + slots)


# The hero `far` m from a new one of `name`.
func _one(name: String, far := 2.0) -> Dictionary:
	at += 300.0
	hero.life_max = 1e9
	hero.life = 1e9
	hero.position = Vector3(at + far, 0, 0)
	return _add(name, Vector3(at, 0, 0))


func _gap(a: Dictionary) -> float:
	return (a.node as Node3D).position.distance_to(hero.position)


# The ways seen of `a` in so many seconds: name -> how often begun.
func _seen(a: Dictionary, seconds: float, each := Callable()) -> Dictionary:
	var out := {}
	var last := ""
	var t := 0.0
	while t < seconds:
		c.tick(DT)
		t += DT
		var now := String(a.fight.way.do) if a.has("fight") and a.fight.has("way") else ""
		if now != "" and now != last:
			out[now] = int(out.get(now, 0)) + 1
		last = now
		if each.is_valid():
			each.call()
	return out


func _ready() -> void:
	Rules.for_now("fight.godmode", 0)
	var args := OS.get_cmdline_user_args()
	s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("cannot open")
		get_tree().quit(2)
		return
	for e in s.toc_entries(1):
		ids[String(e.name).to_lower()] = int(e.id)
	c = Combat.new(s)
	c.ways._rng.seed = 5
	c._rng.seed = 5
	arena = Casts.Field.new()
	arena.stats = c.stats
	add_child(arena)
	hero = Fight.Hero.new()
	add_child(hero)
	hero.combat = c
	c.attach(arena, hero)

	# the numbers
	_say(Ways._pair({"x": [12.0, 987.0]}, "x") == Vector2(12, 999), "a pair of the table is the least and the spread")
	_say(Ways.side_of("Bandit_EvadeL", ["bandit", "evade"]) == 1 and Ways.side_of("x_EvadeR", []) == -1 and Ways.side_of("demon_succubus_evade", ["evade"]) == 0, "where to a slip goes, by its name")

	# turning
	var n := Node3D.new()
	add_child(n)
	var body := {"node": n}
	var left := Ways.turn(body, 0.0, Vector3(-1, 0.001, 0), 2.0, 0.5)
	_say(is_equal_approx(Ways.yaw(n), 1.0) and absf(left - (PI - 1.001)) < 0.01, "2 rad/s for half a second turn by 1 rad, %.2f are left" % left)

	# a pack of four kinds
	at += 300.0
	hero.life_max = 1e9
	hero.life = 1e9
	hero.position = Vector3(at, 0, 0)
	var pack := []
	for i in 4:
		pack.append(_add("skeleton_melee_phys", Vector3(at + 11.0 + i * 2.5, 0, 0)))
	for i in 10:
		c.tick(DT)
	_say(["chase", "swing"].has(String(pack[1].fight.state)) and ["chase", "swing"].has(String(pack[2].fight.state)) and String(pack[3].fight.state) == "idle", "who sees the hero first rouses those beside him: %s" % [pack.map(func(a): return a.fight.state)])
	var m: Dictionary = c.monster(int(pack[0].actor))
	print("check: skeleton_melee_phys ways %s" % [m.ways])
	_say(float(m.ways.turn) > 0.0 and float(m.ways.strafe) > 0.0, "it turns and goes aside at its archetype's speeds")
	var all := {}
	var blows: int = arena.plays.size()
	for a in pack:
		all.merge(_seen(a, 15.0))
	_say(not all.is_empty() and arena.plays.size() > blows, "the pack does more than strike: %s" % [all])
	_say(pack.any(func(a): return _gap(a) < 4.0), "it still keeps to the hero: %s m" % [pack.map(func(a): return snappedf(_gap(a), 0.1))])

	# a shooter
	for name in ["skeleton_ranged_phys", "Goatman_ranged_phys", "knight_caster_fire", "bandit_ranged_male_phys"]:
		var a := _one(name, 1.6)
		if a.is_empty():
			continue
		m = c.monster(int(a.actor))
		print("check: %s ways %s, its blow reaches %s m" % [name, m.ways, m.attack.reach])
		var far := [0.0]
		var did := _seen(a, 30.0, func(): far[0] = maxf(far[0], _gap(a)))
		if float(m.ways.back) > 0.0:
			_say(did.has(Ways.BACK) and far[0] >= 2.5, "%s steps back from one who stands by it: %s, as far as %.1f m" % [name, did, far[0]])
		else:
			_say(not did.has(Ways.BACK), "%s, whose AI names no step back, makes none: %s" % [name, did])
		_say(far[0] <= float(m.attack.reach) + 2.5, "and not out of its own reach")

	# a caster
	var k := _one("cultist_caster_male_fire", 7.0)
	m = c.monster(int(k.actor))
	print("check: cultist_caster_male_fire ways %s" % [m.ways])
	var d := _seen(k, 40.0)
	_say(not (m.ways.round as Dictionary).is_empty() and (d.has(Ways.LEFT) or d.has(Ways.RIGHT)) if not (m.ways.round as Dictionary).is_empty() else true, "the caster goes round the hero: %s" % [d])
	_say(absf(angle_difference(Ways.yaw(k.node), atan2(hero.position.y - k.node.position.y, hero.position.x - k.node.position.x))) < 1.8, "with its face to him")

	# an elite: the same kind by its rank
	var e := _one("knight_melee_fire", 2.0)
	e["rank"] = 2
	m = c.monster(int(e.actor))
	d = _seen(e, 40.0)
	_say(not d.is_empty(), "an elite knight: %s" % [d])

	# a slip aside, asked of those who can
	var b := _one("bandit_ranged_male_phys", 6.0)
	m = c.monster(int(b.actor))
	_say((m.ways.evades as Array).size() == 2, "the bandit has his two slips: %s" % [(m.ways.evades as Array).map(func(x): return [x.name, x.side])])
	Rules.for_now("fight.way_evade", 1.0)
	_seen(b, 2.0)
	var from: Vector3 = b.node.position
	var t := 0.0
	while t < 12.0 and not (b.fight.has("way") and String(b.fight.way.do).begins_with(Ways.EVADE)):
		c.struck(b)
		c.tick(DT)
		t += DT
		from = b.node.position
	_say(b.fight.has("way"), "struck, he slips aside after %.1f s" % t)
	_seen(b, 1.5)
	_say(from.distance_to(b.node.position) > 1.0, "by %.1f m" % from.distance_to(b.node.position))
	Rules.for_now("fight.way_evade", 0.3)

	# a charge: from afar to the hero, and it lands on one who stays
	for name in ["cannibal_brute_phys", "cannibal_twohand_phys", "cannibal_dualwield_phys"]:
		at += 300.0
		if not ids.has(name):
			print("check: no %s" % name)
			continue
		c.know(int(ids[name]))
		m = c.monster(int(ids[name]))
		if not m.get("ways", {}).has("rush"):
			print("check: %s has no charge among %s" % [name, (m.attacks as Array).map(func(x): return x.name)])
			continue
		Rules.for_now("fight.way_rush", 1.0)
		var h := _one(name, minf(9.0, float(m.ways.rush.reach) - 0.5))
		var t0 := 0.0
		while t0 < 10.0 and not (h.has("fight") and h.fight.has("rush")):
			c.tick(DT)
			t0 += DT
		var set_off := _gap(h)
		var life: float = hero.life
		while t0 < 20.0 and String(h.fight.state) == "swing":
			c.tick(DT)
			t0 += DT
		_say(set_off > 3.0 and _gap(h) < 3.5 and hero.life < life, "%s charges with %s from %.1f m to %.1f m, and strikes" % [name, m.ways.rush.name, set_off, _gap(h)])
	Rules.for_now("fight.way_rush", 0.5)

	# one that goes elsewhere at once
	var g := _one("ghost_ranged_male_phys", 2.0)
	m = c.monster(int(g.actor))
	print("check: ghost_ranged_male_phys %s" % [m.ways.evades])
	if not (m.ways.evades as Array).is_empty():
		_seen(g, 1.0)
		Rules.for_now("fight.way_evade", 1.0)
		var leapt := 0.0
		for i in 400:
			if i % 5 == 0:
				c.struck(g)
			var w0: Vector3 = g.node.position
			c.tick(DT)
			leapt = maxf(leapt, w0.distance_to(g.node.position))
		Rules.for_now("fight.way_evade", 0.3)
		_say(leapt > 1.5 and leapt <= float(m.ways.evades[0].jump) + 0.1, "struck, the ghost is elsewhere at once, by %.1f m" % leapt)

	# a blow with more than one clip, drawn by the record's chance
	var v := _one("vampire_caster_phys", 5.0) if ids.has("vampire_caster_phys") else {}
	if not v.is_empty():
		m = c.monster(int(v.actor))
		var many: Array = (m.attacks as Array).filter(func(x): return x.has("others"))
		print("check: vampire_caster_phys clips by chance %s" % [many.map(func(x): return [x.name, x.slot, x.others.map(func(o): return [o[0]] + ([o[1].slot, o[1].steps.map(func(q): return q.permutation), o[1].clip_length] if not o[1].is_empty() else ["its plain clip"]))])])
		if not many.is_empty():
			var plays := {}
			_seen(v, 90.0, func():
				if String(v.fight.state) == "swing":
					plays[String(v.fight.atk.slot)] = true)
			_say(plays.keys().any(func(x): return "_or" in x), "its blows use the clips %s" % [plays.keys()])

	# what a power keeps off while it lasts
	var z := {"life": 10.0, "fight": {"state": "swing", "atk": {"keeps": Ways.keeps_of({"bInvulnerableDuring": 1})}}}
	_say(Ways.let_in(z, 50.0) == 0.0, "nothing hurts one in a power with bInvulnerableDuring")
	z.fight.atk.keeps = Ways.keeps_of({"bCannotDieDuring": 1})
	_say(Ways.let_in(z, 50.0) == 9.0, "one in a power with bCannotDieDuring keeps a point of life")
	z.fight.state = "chase"
	_say(Ways.let_in(z, 50.0) == 50.0, "and both go through once it is over")

	# a boss that turns slowly is not ready at once behind its back
	var boss := _one("skeleton_boss", 3.0)
	m = c.monster(int(boss.actor))
	print("check: skeleton_boss turn %.2f, in a run %.2f, in a blow %.2f, blows begin within %s" % [m.ways.turn, m.ways.run_turn, m.ways.attack_turn, (m.attacks as Array).map(func(x): return snappedf(float(x.faces_within), 0.01))])
	boss.node.basis = Basis(Vector3(0, 0, 1), PI)
	var swings := 0.0
	while swings < 10.0 and not (boss.has("fight") and String(boss.fight.state) == "swing"):
		c.tick(DT)
		swings += DT
	_say(swings < 10.0 and absf(angle_difference(Ways.yaw(boss.node), 0.0)) <= float(boss.fight.atk.faces_within) + 0.01, "the boss strikes once it has turned, after %.2f s" % swings)
	d = _seen(boss, 30.0)
	_say(true, "the boss between its blows: %s" % [d])

	# the run by the table
	var fast := ""
	for name in ["cannibal_warg_rider", "bandit_sword_male", "werewolf_warg_phys", "goatman_abom_boss"]:
		if ids.has(name.to_lower()):
			c.know(int(ids[name.to_lower()]))
			var mm: Dictionary = c.monster(int(ids[name.to_lower()]))
			if not mm.is_empty() and not (mm.ways.move as Dictionary).is_empty():
				fast = name
				break
	for id in ids.values() if fast == "" else []:
		if randf() < 0.9:
			continue
		if Stats.is_foe(JSON.parse_string(s.record_json(id)) if s.record_json(id) != "" else {}):
			c.know(id)
			var mm: Dictionary = c.monster(id)
			if not mm.is_empty() and not (mm.ways.move as Dictionary).is_empty() and not (mm.attack as Dictionary).is_empty():
				fast = String(s.sno_info(id).name)
				break
	var r := _one(fast, 11.0)
	m = c.monster(int(r.actor))
	print("check: %s runs by %s (its archetype's run %.1f)" % [fast, m.ways.move, m.run])
	r.node.basis = Basis(Vector3(0, 0, 1), PI)
	var steps := []
	for i in 60:
		var was: Vector3 = r.node.position
		c.tick(DT)
		if String(r.fight.state) == "chase" and not r.fight.has("way"):
			steps.append(was.distance_to(r.node.position) / DT)
	_say(not steps.is_empty() and steps.max() <= maxf((m.ways.move.run as Vector2).y, float(m.ways.move.sprint)) + 0.01 and steps.max() > 0.5, "%s goes at %.1f m/s at the most" % [fast, steps.max() if not steps.is_empty() else 0.0])

	# they strike about as often as before
	for name in ["skeleton_melee_phys", "cultist_caster_male_fire"]:
		var n_of := []
		for on in [false, true]:
			Rules.for_now("fight.ways", on)
			var o := _one(name, 2.0)
			var was := [0, ""]
			_seen(o, 120.0, func():
				if String(o.fight.state) == "swing" and was[1] != "swing":
					was[0] += 1
				was[1] = String(o.fight.state))
			n_of.append(was[0])
		_say(n_of[1] >= n_of[0] * 0.6, "%s strikes %d times in two minutes, %d without its ways" % [name, n_of[1], n_of[0]])

	# switched off: as before
	Rules.for_now("fight.ways", false)
	var o := _one("skeleton_melee_phys", 2.0)
	d = _seen(o, 15.0)
	_say(d.is_empty() and c.clip_slots(int(o.actor), s.actor_animations(int(o.actor)).get("animations", {})).all(func(x): return not String(x[0]).begins_with("way_")), "with fight.ways off none of it is done")
	Rules.for_now("fight.ways", true)

	if args.size() > 2 and args[2] == "all":
		_count()
	print("check: %d failed" % failed)
	get_tree().quit(1 if failed > 0 else 0)


func _count() -> void:
	var n := {"foes that strike": 0, "turn": 0, "own table of running": 0, "back": 0, "round": 0, "round, facing": 0, "taunt": 0, "notice": 0, "evade": 0, "teleport": 0, "charge": 0, "enraged blow": 0, "clips by chance": 0, "windows in a blow": 0}
	for id in ids.values():
		var r = JSON.parse_string(s.record_json(id)) if s.record_json(id).contains("arAIBehaviors") else null
		if not (r is Dictionary) or not Stats.is_foe(r):
			continue
		var m: Dictionary = c.monster(id)
		if m.is_empty() or (m.attack as Dictionary).is_empty():
			continue
		var w: Dictionary = m.ways
		n["foes that strike"] += 1
		var has := {"turn": float(w.turn) > 0.0, "own table of running": not w.move.is_empty(), "back": float(w.back) > 0.0, "round": not w.round.is_empty(), "round, facing": w.round.get("faces", false),
			"taunt": not w.taunt.is_empty(), "notice": not w.notice.is_empty(), "evade": w.evades.any(func(e): return not e.has("jump")), "teleport": w.evades.any(func(e): return e.has("jump")), "charge": w.has("rush"), "enraged blow": m.attacks.any(func(x): return x.get("enraged", false)),
			"clips by chance": m.attacks.any(func(x): return x.has("others")), "windows in a blow": m.attacks.any(func(x): return not x.get("windows", []).is_empty())}
		for k in has:
			n[k] += 1 if has[k] else 0
	print("check: count %s" % [n])
