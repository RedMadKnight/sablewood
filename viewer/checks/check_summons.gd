# Those the hero's skills call to his side (skill_calls.gd, summons.gd), with the real combat.gd and the game's records, on a made-up
# flat ground: no window, no world, the clips are stand-ins.
#   timeout 110 Godot --headless --path <repo> res://viewer/checks/check_summons.tscn -- <game dir> <definitions.json> [list]
# NOT CHECKED here: how they look, that the scene finds their models, how they get about in a real place.
extends Node

const Combat = preload("res://viewer/combat.gd")
const Rules = preload("res://viewer/rules.gd")
const Hero = preload("res://viewer/hero.gd")
const Moves = preload("res://viewer/checks/check_hero_moves.gd")
const PowerLines = preload("res://viewer/power_lines.gd")
const CLASSES := ["BarbarianM", "SorcererM", "RogueM", "DruidM", "NecromancerM", "SpiritbornM", "PaladinM", "WarlockM"]
const DT := 1.0 / 20.0
const CLIPS := ["idle", "hit", "death", "run", "attack", "attack1", "attack2", "attack3", "walk"]
# what the skills' texts say, read by eye in the game's description: name -> [how many come at once or stand by, passive]
const SAID := {"Barbarian_CalloftheAncients": [3, false], "Sorcerer_Hydra": [3, false], "Sorcerer_IceBlades": [1, false], "X1_Sorcerer_Familiar": [1, false],
	"Rogue_ShadowClone": [1, false], "Druid_WolfPack": [2, true], "Druid_Ravens": [1, true], "Druid_VineCreeper": [1, true], "Necromancer_Golem": [1, true],
	"Necromancer_SkeletonMage": [1, false], "Necromancer_SkeletonWarrior": [1, true], "Spiritborn_Centipede_Ultimate": [1, false], "Warlock_Demon_Wall": [1, false]}

class Field extends Moves.Field:
	var storage = null
	func lead_soon(a: Dictionary, dest: Vector3) -> bool:
		a.path = PackedVector3Array([(a.node as Node3D).position, dest])
		a.path_i = 1
		a.leading = true
		return true
	func take_out(a: Dictionary) -> void:
		actors = actors.filter(func(o): return not is_same(o, a))
		(a.node as Node).free()
	func go(dt: float) -> void:
		for a in actors:
			if a.get("leading", false):
				if int(a.path_i) < (a.path as PackedVector3Array).size():
					_step(a, dt)
				else:
					a.leading = false

var failed := 0
var c
var hero
var arena
var foe := 0
var bodiless := {}


func _say(ok: bool, text: String) -> void:
	if not ok:
		failed += 1
	print("check: %s %s" % ["ok  " if ok else "FAIL", text])


func _place(items: Array, done: Callable) -> bool:
	var out := []
	for it in items:
		if bodiless.has(int(it.actor)):
			continue
		var a: Dictionary = arena.add(int(it.actor), it.position, CLIPS)
		var e: Dictionary = it.duplicate()
		e["node"] = a.node
		out.append(e)
	done.call(out)
	return true


func _new(uses: Array) -> Dictionary:
	c.summons.clear()
	for a in arena.actors.duplicate():
		arena.take_out(a)
	c._fighters_of = null
	var a: Dictionary = arena.add(foe, Vector3(8, 0.25, 0), CLIPS)
	arena.life_of(a)
	a.life_max = 1e9
	a.life = 1e9
	hero.position = Vector3(0.25, 0.25, 0)
	hero.rotation = Vector3.ZERO
	hero.attacking = 0.0
	hero._plan = {}
	hero._go_ends()
	hero.set_skills(uses, {})
	hero.skill_waits.clear()
	hero.controlled = true
	hero.can_act = true
	hero.can_move = true
	hero.level = 60
	hero.resource = 1e6
	hero.resource_max = 1e6
	hero.life_max = 1e9
	hero.life = 1e9
	return a


func _go(seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		hero._work(DT)
		c.tick(DT)
		arena.go(DT)
		t += DT


func _ready() -> void:
	for r in [["fight.godmode", 0], ["fight.summons", true], ["fight.states", true]]:
		Rules.for_now(r[0], r[1])
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("cannot open")
		get_tree().quit(2)
		return
	_say(PowerLines.path(s, "enUS") != "", "the descriptions are read")
	var ids := {}
	for e in s.toc_entries(1):
		ids[String(e.name).to_lower()] = int(e.id)
	c = Combat.new(s)
	arena = Field.new()
	arena.stats = c.stats
	add_child(arena)
	hero = Hero.new()
	add_child(hero)
	hero.set_process(false)
	hero.setup(Moves.Ground.new(), Node3D.new(), {}, Vector3.ZERO, null, Transform3D.IDENTITY)
	hero.ambient = arena
	hero.combat = c
	c.attach(arena, hero)
	c.casts.place = _place
	foe = int(ids["fallen_shaman"])
	c.know(foe)
	c.rng.seed = 7
	_checks(ids, args)
	c.summons.clear()
	print("check: %s" % ("all right" if failed == 0 else "%d FAILED" % failed))
	get_tree().quit(1 if failed > 0 else 0)


func _checks(ids: Dictionary, args: PackedStringArray) -> void:
	var s = c.storage
	var by := {}
	for cl in CLASSES:
		for sk in c.stats.skills(int(ids.get(String(cl).to_lower(), -1))).skills:
			var use: Dictionary = c.hero_skill(int(ids[String(cl).to_lower()]), int(sk.power))
			if not (use.get("calls", []) as Array).is_empty():
				by[String(use.name)] = use
	_say(SAID.keys().all(func(n): return by.has(n)), "%d skills call somebody" % by.size())

	var idle := []
	for n in by:
		var use: Dictionary = by[n]
		var k: Dictionary = use.calls.filter(func(x): return not x.command)[0]
		for actor in k.actors:
			var info = JSON.parse_string(s.record_json(int(actor)))
			if String(info.snoAppearance.get("name", "")) == "Emitter":
				bodiless[int(actor)] = true
		var a := _new([use])
		var did: bool = true if k.passive else hero.skill(0)
		_go(0.3)
		var there: Array = c.summons.shown()
		if SAID.has(n):
			_say(did and k.passive == SAID[n][1] and there.size() == SAID[n][0], "%s: %d come%s" % [n, there.size(), ", by themselves" if k.passive else ""])
		elif not did or there.is_empty():
			_say(false, "%s: nobody comes (%s)" % [n, hero.skill_block(0)])
		a["node"].position = hero.position + Vector3(5, 0, 0)
		var before := float(a.life)
		var blows: Array = c.monster(int(k.actors[0]), true).get("attacks", []).map(func(b): return b.name)
		var secs := 8.0 if k.seconds <= 0.0 else minf(8.0, float(k.seconds) - 1.0)
		var t := 0.0
		while t < secs:
			c._fight(a).state = "chase"
			a.node.position = hero.position + Vector3(5, 0, 0)
			_go(DT)
			t += DT
		var hurt := before - float(a.life)
		if args.has("list"):
			print("  %s: %s x%d, %.0f damage in %.0f s with %s" % [n, k.actors.map(func(x): return s.sno_name(x)), there.size(), hurt, secs, blows])
		if hurt <= 0.0 and not (k.blows.is_empty() and k.lays.is_empty()):
			idle.append(n)
		if float(k.seconds) > 0.0:
			_go(float(k.seconds) - secs + 0.5)
			_say(c.summons.shown().is_empty() and arena.actors.size() == 1, "%s: gone after %.0f s" % [n, k.seconds])
	_say(idle.is_empty(), "each who strikes hurts the foe near the hero %s" % [idle])

	# no more than the text allows, the oldest leaves
	var mage: Dictionary = by["Necromancer_SkeletonMage"]
	_new([mage])
	var most := int(mage.calls[0].most)
	for i in most + 2:
		c.summons.used(c, mage)
		_go(0.2)
	_say(most > 0 and c.summons.shown().size() == most and arena.actors.size() == most + 1, "skeletal mages: %d called, %d stay" % [most + 2, c.summons.shown().size()])
	# the warriors rise one after another
	var warriors: Dictionary = by["Necromancer_SkeletonWarrior"]
	var w: Dictionary = warriors.calls[0]
	_new([warriors])
	_go(float(w.grows) * (int(w.most) + 1))
	_say(c.summons.shown().size() == int(w.most), "skeletal warriors: %d in the end, one each %.0f s" % [c.summons.shown().size(), w.grows])
	hero.set_skills([], {})
	_go(0.3)
	_say(c.summons.shown().is_empty(), "off the bar: nobody")
	# they keep up with him
	arena.take_out(_new([warriors]))      # (no foe to fight on the way)
	c._fighters_of = null
	_go(0.5)
	hero.position = Vector3(30.25, 0.25, 0)
	_go(12.0)
	var far: float = (c.summons.shown()[0].a.node as Node3D).position.distance_to(hero.position)
	_say(far < 5.0, "the hero 30 m on: his skeleton is %.1f m from him" % far)
	# a command: they strike, not he
	var pack: Dictionary = by["Druid_WolfPack"]
	var a := _new([pack])
	c._fight(a).state = "chase"
	_go(0.5)
	_say(c.summons.shown().all(func(x): return x.actor == int(ids.druid_wolf)), "both are wolves")
	a.node.position = Vector3(3, 0.25, 0)
	var was := float(a.life)
	_say(c.strike(a, pack, 60) == 0.0 and float(a.life) == was, "wolves told to strike: the hero himself does not")
	_go(2.5)
	_say(float(a.life) < was, "a wolf does: %.0f" % (was - float(a.life)))
	# the shadow does as he does
	var shade: Dictionary = by["Rogue_ShadowClone"]
	a = _new([shade])
	hero.skill(0)
	_go(0.3)
	was = float(a.life)
	var blow := {"power": 1, "name": "ours", "scalar": 1.0, "damage_type": 0, "lays": []}
	var did: float = c.strike(a, blow, 60)
	_go(0.6)
	var more: float = was - float(a.life) - did
	_say(absf(more / did - float(shade.calls[0].mimic)) < 0.01, "his shadow strikes for %.2f of his blow" % (more / did))
