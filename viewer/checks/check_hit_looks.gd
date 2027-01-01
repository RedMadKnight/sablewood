# What a blow shows on the one it strikes (hit_looks.gd, state_looks.gd), with the game's records and the real combat.gd on a made-up flat
# ground: no window, no world.
#   timeout 110 Godot --headless --path <repo> res://viewer/checks/check_hit_looks.tscn -- <game dir> <definitions.json>
# NOT CHECKED here: how any of it looks.
extends "res://viewer/checks/check_zones.gd"

const StateLooks = preload("res://viewer/state_looks.gd")
const HitLooks = preload("res://viewer/hit_looks.gd")
const AXE := 446801
const BOW := 446823
var _view: Node = null


class Stage extends Node3D:
	var storage = null
	var view: Node = null
	func _view() -> Node:
		return view


func _read(name: String, actor: int) -> Dictionary:
	return StateLooks._read(c.storage, _view, name, actor, false, 32)


func _names_of(k: Dictionary) -> Array:
	return k.items.filter(func(e): return e.has("particle")).map(func(e): return String(c.storage.sno_info(int(e.particle)).name))


func _checks(ids: Dictionary, _args: PackedStringArray) -> void:
	get_node("/root/Game").storage = c.storage
	_view = load("res://viewer/scenes.gd").new()
	# the names
	var plain := {"default": HitLooks.DIRECTIONAL, "own": -1, "weapon": 0, "flash": 1.0, "element": -1}
	_say(HitLooks.names({"hit": plain, "damage_type": 1}, AXE) == ["hit2_1_%d" % AXE], "a plain blow of fire with an axe: %s" % [HitLooks.names({"hit": plain, "damage_type": 1}, AXE)])
	_say(HitLooks.names({"hit": plain.merged({"default": HitLooks.NONE}, true), "damage_type": 1}).is_empty(), "one that shows none shows none")
	_say(HitLooks.names({"hit": plain.merged({"default": HitLooks.NORMAL, "own": 77}, true), "damage_type": 1}) == ["fx77@0"], "a group of its own stands in the normal one's place")
	_say(HitLooks.names({"hit": plain.merged({"own": 77}, true), "impact": 77, "damage_type": 0}) == ["hit2_0_0"], "one shown already is not shown twice")
	_say(HitLooks.names({"damage_type": 0}).is_empty(), "a blow without a payload shows nothing")

	# by the body, the weapon and the kind of damage
	var bodies := {}
	for w in [["skeleton_melee", "skeleton_melee_phys"], ["goatman_melee", "goatman_melee_cold"], ["spider", "spider_adult"], ["ghost", "ghost_melee_male_phys"]]:
		bodies[w[0]] = int(ids[w[1]])
	var of := {}
	for w in bodies:
		of[w] = _names_of(_read("hit2_0_%d" % (AXE if w == "spider" else 0), bodies[w]))      # (a spider's have none but for weapons)
		_say(not of[w].is_empty(), "%s %d struck shows %s" % [w, bodies[w], of[w]])
	_say(of.skeleton_melee.any(func(n): return n.contains("bone")) and not of.skeleton_melee.any(func(n): return n.contains("blood")), "bones of a skeleton, no blood")
	var axe := _names_of(_read("hit2_0_%d" % AXE, bodies.goatman_melee))
	var bow := _names_of(_read("hit2_0_%d" % BOW, bodies.goatman_melee))
	_say(axe != bow and axe != of.goatman_melee and not axe.is_empty() and not bow.is_empty(), "an axe cuts %s, an arrow %s" % [axe, bow])
	var kinds := {}
	for i in 7:
		kinds[str(_names_of(_read("hit2_%d_0" % i, bodies.goatman_melee)))] = true
	_say(kinds.size() == 7, "seven kinds of damage, %d looks" % kinds.size())
	var him := int(ids["barbarianm"])
	var own: Dictionary = JSON.parse_string(c.storage.record_json(him)).ptEffectData[0]
	var mine: int = HitLooks.group_of("hit0_0_0", own, StateLooks._globals.ptDefaultHitEffectData[0])
	_say(mine > 0 and mine != HitLooks.group_of("hit0_0_0", {}, StateLooks._globals.ptDefaultHitEffectData[0]), "the hero's own group goes before the globals': %d" % mine)
	_say(HitLooks.of(HitLooks.KINDS[0], 0, {"arNormalHitEffectGroups": [null]}, StateLooks._globals.ptDefaultHitEffectData[0]) < 0, "what names none of its own shows none (a tent does not bleed)")
	_say(_names_of(_read("hit2_0_%d" % AXE, int(ids["necromancer_skeletonwarrior_sword"]))).is_empty(), "nor does the hero's skeleton")

	# the way the blow goes
	var stage := Stage.new()
	stage.storage = c.storage
	stage.view = _view
	add_child(stage)
	var looks = StateLooks.new()
	looks.ambient = stage
	StateLooks._tex = 32
	for turn in [0.0, PI / 2]:
		var body := Node3D.new()
		stage.add_child(body)
		body.position = Vector3(3, 4, 5)
		var k := _read("hit2_0_%d" % AXE, bodies.goatman_melee).merged({"blow": {"flash": 1.0, "along": turn}, "points": {}}, true)
		var held := []
		var b := {"node": body, "actor": bodies.goatman_melee, "hero": false, "radius": 0.4, "on": {"x": held}, "flash": [], "mat": null, "skel": null}
		for e in k.items:
			looks._begin(b, k, e, held)
		var flies := held.filter(func(h): return h.has("struck") and h.em is CPUParticles3D and (h.em as CPUParticles3D).initial_velocity_max > 1.0)
		_say(not flies.is_empty() and flies.all(func(h): return ((h.em.basis as Basis) * (h.em.direction as Vector3)).normalized().dot(Vector3(cos(turn), sin(turn), 0)) > 0.9), "struck along %.0f deg., the blood of a cut flies that way: %s" % [rad_to_deg(turn), flies.map(func(h): return ((h.em.basis as Basis) * (h.em.direction as Vector3)).snapped(Vector3.ONE * 0.1))])
		_say(flies.all(func(h): return h.em.position.z > 5.3 and h.em.position.z < 7.5), "%s m over the feet of a body without a breast" % [flies.map(func(h): return snappedf(h.em.position.z - 5.0, 0.01))])
		_say(not (b.flash as Array).is_empty(), "and the body flashes")
		StateLooks._let_go(held)
		body.free()
	var long := 0.0
	for times in [1.0, 0.5, 0.0]:
		var body := Node3D.new()
		stage.add_child(body)
		var k := _read("hit2_0_0", bodies.goatman_melee).merged({"blow": {"flash": times, "along": 0.0}})
		var b := {"node": body, "actor": bodies.goatman_melee, "hero": false, "radius": 0.4, "on": {}, "flash": [], "mat": null, "skel": null}
		for e in k.items.filter(func(e): return e.has("color")):
			looks._begin(b, k, e, [])
		if times == 1.0:
			long = b.flash[0].whole
			_say(is_equal_approx(float(b.flash[0].strong), float(k.items.filter(func(e): return e.has("color"))[0].strong) * float(k.flash)), "the flash as strong as its body has it (%.2f)" % k.flash)
		else:
			_say((b.flash as Array).is_empty() if times == 0.0 else is_equal_approx(b.flash[0].whole, long * 0.5), "a payload's %.1f of the flash's time" % times)
		body.free()
	looks._made[9] = [stage, stage]
	_say(not looks._room_for(9, 2) and looks._room_for(9, 3) and looks._room_for(9, 0), "no more of a particle than its record allows")
	looks.clear()

	# in the fight
	foe = int(ids["fallen_shaman"])
	for on in [true, false]:
		Rules.for_now("fight.hit_looks", on)
		var use: Dictionary = c.hero_attack(him)
		var a := _new([use])
		a.node.position = Vector3(1.5, 0.25, 0)
		a["held_still"] = true
		c._fight(a)
		c.on_hero.erase("shows")
		c.on_hero.erase("to_show")
		c.strike(a, use, 60)
		c.casts._show_tick(a, DT, false)
		var seen: Dictionary = a.get("shows", {})
		var hit := seen.keys().filter(func(n): return n.begins_with("hit"))
		_say(hit.size() == 1 and absf(float(seen[hit[0]].along)) < 0.01 if on else hit.is_empty(), "%s the one the hero strikes shows %s" % ["" if on else "turned off:", seen])
		var m: Dictionary = c.monster(foe)
		c._blow(a, m.attacks[0])
		c.casts._show_tick(c.on_hero, DT, false)
		hit = c.on_hero.get("shows", {}).keys().filter(func(n): return n.begins_with("hit"))
		_say(hit.size() == 1 and absf(absf(float(c.on_hero.shows[hit[0]].along)) - PI) < 0.05 if on else hit.is_empty(), "and the hero %s" % [c.on_hero.get("shows", {})])
		var friend: Dictionary = arena.add(foe, Vector3(3.0, 0.25, 0), CLIPS)
		c._land(a, m.attacks[0].merged({"reach": 50.0, "scalar": 0.01}, true), friend.node.position, friend.node.position, true, friend)
		_say((friend.get("to_show", []) as Array).any(func(s): return s.name.begins_with("hit")) == on, "and one who goes with him")
	Rules.for_now("fight.hit_looks", true)
	var a := _new([])
	c.deals(a, c.hero_attack(him).merged({"dot": true}), 10.0, Vector3.ZERO, {}, false)
	_say(not a.has("to_show"), "damage over time is no blow")
	stage.free()
	_view.free()
