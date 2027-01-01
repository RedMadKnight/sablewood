# What plain blows show (the effect groups of the clip, the power and the one hit), a monster's and the hero's, and what the records say of a
# monster's powers and the controls (arCCInfo), with the real combat.gd on a made-up flat ground: no window, no world.
#   timeout 110 Godot --headless --path <repo> res://viewer/checks/check_blow_looks.tscn -- <game dir> <definitions.json>
# NOT CHECKED here: how any of it looks.
extends "res://viewer/checks/check_zones.gd"

const Look = preload("res://viewer/inventory_look.gd")
const More = preload("res://viewer/more_effects.gd")


func _seen(on: Dictionary, into: Dictionary) -> void:
	for n in on.get("shows", {}):
		into[n] = true


func _checks(ids: Dictionary, _args: PackedStringArray) -> void:
	# a monster's blow
	foe = int(ids["skeleton_ranged_phys"])
	c.know(foe)
	var m: Dictionary = c.monster(foe)
	var with: Array = m.attacks.filter(func(k): return not k.shows.is_empty() or int(k.impact) > 0)
	_say(not with.is_empty(), "%s: %s" % [c.storage.sno_info(foe).name, m.attacks.map(func(k): return [k.name, k.shows.map(func(s): return s.name), k.impact])])
	var a := _new([])
	a.node.position = Vector3(4, 0.25, 0)
	var on_it := {}
	var on_him := {}
	for i in 400:
		_go(DT)
		_seen(a, on_it)
		_seen(c.on_hero, on_him)
	var all_of := func(list: Array) -> bool: return m.attacks.any(func(k): return not k.shows.is_empty() and k.shows.all(func(s): return list.has(s.name)))
	_say(m.attacks.all(func(k): return k.shows.is_empty()) or all_of.call(on_it.keys()), "as it strikes it shows %s" % [on_it.keys()])
	_say(m.attacks.all(func(k): return int(k.impact) <= 0) or on_him.keys().any(func(n): return m.attacks.any(func(k): return n == "fx%d@0" % int(k.impact))), "and the one struck %s" % [on_him.keys()])

	# the same again begins anew
	var on := {}
	for i in 2:
		c.MonsterCasts.impact(on, 5)
		c.MonsterCasts._show_tick(on, DT, false)
	_say(not on.has("shows") or on.shows.is_empty(), "a second hit takes the first one's look off for a frame")
	c.MonsterCasts._show_tick(on, DT, false)
	_say(on.shows.has("fx5@0"), "and it begins anew")
	for i in 30:
		c.MonsterCasts._show_tick(on, DT, false)
	_say(not on.has("shows"), "then it is over")

	# the hero
	var swings := 0
	var hits := 0
	var casts := 0
	var bar := []
	for cl in CLASSES:
		var who := int(ids[String(cl).to_lower()])
		for use in [c.hero_attack(who)] + c.stats.skills(who).skills.map(func(sk): return c.hero_skill(who, int(sk.power))):
			if use.is_empty():
				continue
			swings += 1 if not c.swing_names(use).filter(func(n): return n.begins_with("clip")).is_empty() else 0
			casts += 1 if not use.get("cast_shows", []).is_empty() else 0
			hits += 1 if int(use.get("impact", -1)) > 0 else 0
			if int(use.get("swing_effect", -1)) > 0 and int(use.get("impact", -1)) > 0 and not use.get("harmless", false) and float(use.reach) >= 2.0 and (use.move as Dictionary).is_empty() and (use.phased as Dictionary).is_empty() and bar.is_empty():
				bar.append(use)
	_say(swings > 50 and casts > 30 and hits > 50, "of the classes' attacks and skills %d have a clip's effects, %d a power's, %d a hit's" % [swings, casts, hits])
	a = _new(bar)
	a.node.position = Vector3(1.5, 0.25, 0)
	a["held_still"] = true
	c._fight(a)
	var his := {}
	on_it = {}
	hero.skill(0)
	for i in 60:
		_go(DT)
		_seen(c.on_hero, his)
		_seen(a, on_it)
	_say(his.has("clip%d" % int(bar[0].swing_effect)), "%s: he shows %s" % [bar[0].name, his.keys()])
	_say(on_it.has("fx%d@0" % int(bar[0].impact)), "the one he hits %s" % [on_it.keys()])
	_go(5.0)
	_say(not c.on_hero.has("shows") or not c.on_hero.shows.has("clip%d" % int(bar[0].swing_effect)), "and no more once the swing is over")

	# his weapon's points
	var sword := 0
	for e in c.storage.toc_entries(73):
		if String(e.name).to_lower().begins_with("1hsword_normal"):
			sword = int(e.id)
			break
	var look: Dictionary = c.storage.item_look(sword)
	var points: Dictionary = More.points_of(c.storage.model_info(int(look.get("appearance", -1))))
	_say(points.has(More.BLADE[0]) and points.has(More.BLADE[2]), "a sword (%d) has the ends of its blade, %.2f m" % [sword, points[More.BLADE[0]].origin.distance_to(points[More.BLADE[2]].origin) if points.has(More.BLADE[0]) and points.has(More.BLADE[2]) else 0.0])
	var body := Node3D.new()
	var skel := Skeleton3D.new()
	skel.add_bone("hand")
	body.add_child(skel)
	add_child(body)
	var made := Node3D.new()
	Look.hold(body, {"held": [{"look": look, "glb": PackedByteArray([1]), "made": made, "slot": "main_hand", "weapon_class": 1, "points": c.storage.model_info(int(look.get("appearance", -1))).get("hardpoints", [])}],
		"hardpoints": [{"name": "hp_rightweapon", "bone": "hand", "hash": 1, "position": Vector3.ZERO, "rotation": Quaternion.IDENTITY}]})
	_say(not More.weapon_place(body, More.BLADE[2]).is_empty(), "the trails find it in his hand")
	body.free()

	# the controls
	foe = int(ids["fallen_shaman"])
	a = _new([])
	c._fight(a)
	var plain: Dictionary = c.monster(foe).attack.controls
	_say(States.may_use(a, plain), "one that nothing holds strikes")
	States.lay(a, 2, 3.0, 0.0, 0, c.stats.numbers_of_states())
	_say(not States.may_use(a, plain) and States.may_use(a, {"usable": 0x3FFF}), "a stunned one only with a power that may be used so")
	States.clear(a)
	States.lay(a, 0, 3.0, 0.3, 0, c.stats.numbers_of_states())
	_say(States.may_use(a, plain), "a slowed one strikes")
	var shields := []
	for n in ids:
		if shields.is_empty() and String(n).begins_with("knight_melee"):
			shields = c.monster(int(ids[n])).get("casts", []).filter(func(k): return k.cast == "shield")
	_say(not shields.is_empty() and shields.all(func(k): return int(k.controls.usable) & (1 << 2)), "the knight shields himself even stunned")
	States.clear(a)
	a.fight.state = "swing"
	a.fight["atk"] = {"controls": {"usable": 0, "breaks": 0, "immune": 1 << 2}}
	c._lay_on(a, {"power": 1, "name": "x", "lays": [{"cc": 2, "seconds": 3.0, "v": 0.0}]}, 60, c.state_with(a))
	_say(not States.stunned(a), "what its power keeps off does not take hold during it")
