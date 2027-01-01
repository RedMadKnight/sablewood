# How long one frame of a fight takes with many foes (combat.gd tick), with check_fight.gd's stand-in scene and the game's records.
#   Godot --headless --path <repo> res://viewer/checks/check_fight_tick.tscn -- <game dir> <definitions.json> [foes of each kind]
# Prints microseconds a frame; it holds nothing against a limit, as they differ from one computer to another.
extends Node

const Combat = preload("res://viewer/combat.gd")
const Rules = preload("res://viewer/rules.gd")
const Casts = preload("res://viewer/checks/check_monster_casts.gd")
const Fight = preload("res://viewer/checks/check_fight.gd")
const KINDS := ["skeleton_melee_phys", "skeleton_ranged_phys", "zombie_melee_male_phys", "werewolf_warg_phys"]


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("cannot open")
		get_tree().quit(2)
		return
	var ids := {}
	for e in s.toc_entries(1):
		ids[String(e.name).to_lower()] = int(e.id)
	var each := int(args[2]) if args.size() > 2 else 20
	for round_no in 2:
		var c = Combat.new(s)
		var arena = Casts.Field.new()
		arena.stats = c.stats
		add_child(arena)
		var hero = Fight.Hero.new()
		add_child(hero)
		hero.life_max = 1e9
		hero.life = 1e9
		hero.combat = c
		c.attach(arena, hero)
		c.rng.seed = 7
		c._rng.seed = 7
		var n := 0
		for k in KINDS:
			var id := int(ids.get(k, -1))
			c.know(id)
			if c.monster(id).is_empty():
				print("check: %s is no monster" % k)
				continue
			var slots: Array = c.clip_slots(id, s.actor_animations(id).get("animations", {})).map(func(x): return String(x[0]))
			if round_no == 0:
				print("check: %s %d, clips %s" % [k, id, slots])
			for i in each:
				n += 1
				arena.add(id, Vector3(4.0 + 6.0 * randf(), 0, 0).rotated(Vector3(0, 0, 1), TAU * n / (each * KINDS.size())), ["idle", "walk", "death"] + slots)
		for i in 60:
			c.tick(1.0 / 60.0)
		var took := []
		for i in 600:
			hero.position = Vector3(3.0, 0, 0).rotated(Vector3(0, 0, 1), i * 0.004)
			var t := Time.get_ticks_usec()
			c.tick(1.0 / 60.0)
			took.append(Time.get_ticks_usec() - t)
		took.sort()
		print("check: %d foes, a frame: middle %d us, mean %d us, worst in a hundred %d us" % [n, took[300], took.reduce(func(a, b): return a + b, 0) / took.size(), took[594]])
		arena.queue_free()
		hero.queue_free()
	get_tree().quit()
