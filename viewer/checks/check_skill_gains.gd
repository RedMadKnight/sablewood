# What the hero's skills give him (skill_gains.gd, stats.gd _own_of, hero_guard.gd), with the real hero.gd, combat.gd and the
# game's records: no window, no world.
#   timeout 110 Godot --headless --path <repo> res://viewer/checks/check_skill_gains.tscn -- <game dir> <definitions.json> [list]
# `list`: also every skill's lines. The expected numbers are worked out here from the record's own formulas, not written down.
# NOT CHECKED here: the pictures by the bar, how it looks.
extends Node

const Combat = preload("res://viewer/combat.gd")
const Rules = preload("res://viewer/rules.gd")
const Hero = preload("res://viewer/hero.gd")
const PowerLines = preload("res://viewer/power_lines.gd")
const BodyStates = preload("res://viewer/states.gd")
const Moves = preload("res://viewer/checks/check_hero_moves.gd")
const CLASSES := ["BarbarianM", "SorcererM", "RogueM", "DruidM", "NecromancerM", "SpiritbornM", "PaladinM", "WarlockM"]
const DT := 1.0 / 60.0

var failed := 0
var _rx_any := RegEx.create_from_string("[A-Za-z]")
var hero
var arena
var c


func _say(ok: bool, text: String) -> void:
	if not ok:
		failed += 1
	print("check: %s %s" % ["ok  " if ok else "FAIL", text])


func _new(uses: Array, type := -1) -> void:
	c.stacks.clear()      # Resolve and the like of the skill before (check_stacks.gd)
	c.powers.end_all(c.stats, "stack:")
	hero.skills = []
	c.guard.tick(c, 0.0)
	c.guard.clear()
	c.powers.clear(c.stats)
	BodyStates.clear(c.on_hero)
	hero.set_skills(uses.map(func(u): return (u as Dictionary).merged({"level": 0, "costs": []}, true)), {})
	hero.controlled = true
	hero.can_act = true
	hero.can_move = true
	hero.attacking = 0.0
	hero._plan = {}
	hero.position = Vector3(0.25, 0.25, 0)
	hero.level = 60
	hero.life_max = 1000.0
	hero.life = 1000.0
	if type >= 0:
		hero.resource_type = type
		hero.resource_max = 100.0
		hero.resource = 0.0
	hero.ghost = 0.0
	_go(DT)


func _go(seconds: float) -> void:
	for i in maxi(1, roundi(seconds / DT)):
		c.tick(DT)
		hero._work(DT)


func _use(slot := 0) -> bool:
	hero.attacking = 0.0
	hero._plan = {}
	return hero.skill(slot)


func _of(use: Dictionary, what: String) -> Dictionary:
	for l in use.get("own", []):
		if l.what == what:
			return l
	return {}


func _ready() -> void:
	for r in [["fight.godmode", 0], ["fight.skill_gains", true], ["fight.states", true], ["fight.resource_hurt", 0.0], ["fight.resource_regen_self", 0.0], ["fight.resource_regen", 0.0], ["fight.resource_regen_also", 0.0]]:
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
	arena = Moves.Field.new()
	arena.stats = c.stats
	add_child(arena)
	hero = Hero.new()
	add_child(hero)
	hero.set_process(false)
	hero.setup(Moves.Ground.new(), Node3D.new(), {}, Vector3.ZERO, null, Transform3D.IDENTITY)
	hero.ambient = arena
	hero.combat = c
	c.attach(arena, hero)

	# every class's skills: which give something, and that each that says so can be used and does it
	var by := {}
	var kinds := {}
	var refused := []
	var harmless := []
	var dumb := []      # formulas no number comes out of
	for cl in CLASSES:
		var actor := int(ids.get(String(cl).to_lower(), ids.get(String(cl).trim_suffix("M").to_lower() + "_male", -1)))
		var n := 0
		var bad := []
		for sk in c.stats.skills(actor).skills:
			var use: Dictionary = c.hero_skill(actor, int(sk.power))
			by[String(use.get("name", sk.name))] = use
			var rec: Dictionary = c.stats.power_record(int(sk.power))
			for k in ["tCooldownTime", "tRechargeTime", "tMaxCharges"]:
				var f := String(rec.get(k, {}).get("formula", ""))
				if _rx_any.search(f) != null and c.stats._bare_value(rec, f, int(use.rank)) == null:      # ("?  : 0" of Necromancer_BoneSpear names nothing)
					dumb.append("%s.%s: %s" % [sk.name, k, f])
			for rc in rec.get("arResourceCosts", []):
				var f := String(rc.get("tInitialCost", {}).get("formula", "")) if rc is Dictionary else ""
				if f != "" and c.stats._bare_value(rec, f, int(use.rank), c.stats.AT_ONE) == null:
					dumb.append("%s cost: %s" % [sk.name, f])
			if Combat.unusable(use) != "":
				refused.append("%s (%s)" % [sk.name, Combat.unusable(use)])
			if use.get("harmless", false):
				harmless.append(sk.name)
			var said: Array = c.stats._said_of(c.stats.power_record(int(sk.power)), PowerLines.own(s).get(int(sk.power), {}), int(use.rank)).lines
			if said.is_empty():
				continue
			n += 1
			if (use.own as Array).size() != said.size():
				bad.append("%s: %d of %d numbers come out" % [sk.name, (use.own as Array).size(), said.size()])
			if args.has("list"):
				print("  %s %s: %s" % [sk.name, "" if not use.harmless else "(no damage)", (use.own as Array).map(func(l): return "%s %.3f %.1fs%s" % [l.what, float(l.get("v", 0.0)), float(l.seconds), " passive" if l.get("passive", false) else ""])])
			for l in use.own:
				kinds[l.what] = int(kinds.get(l.what, 0)) + 1
			_new([use])
			hero.life = 500.0
			if not _use():
				bad.append("%s is not used: %s" % [sk.name, hero.skill_block(0)])
			for l in use.own:
				if l.has("on") or (l.what in ["heal", "give"]):
					continue
				var runs: bool = c.guard.has(l.what) if l.what in ["immune", "free", "unhindered", "hidden", "undying"] else c.guard.pace() > 1.0 if l.get("fades", false) else c.guard.barrier() > 0.0 or not c.guard._given.is_empty() if l.what == "barrier" else c.stats.running.any(func(r): return r.what == l.what and is_equal_approx(float(r.v), float(l.v)))
				if not runs:
					bad.append("%s: %s does not run" % [sk.name, l.what])
		_say(n > 0 and bad.is_empty(), "%s: %d skills give him something %s" % [cl, n, bad])
	_say(dumb.is_empty(), "every skill's cooldown, charges and cost come out %s" % [dumb])
	print("check: kinds %s" % kinds)
	print("check: %d do no damage: %s" % [harmless.size(), harmless])
	print("check: %d still refused: %s" % [refused.size(), refused])

	var foe := int(ids["fallen_shaman"])
	c.know(foe)
	var a: Dictionary = arena.add(foe, Vector3(1.5, 0.25, 0), ["idle", "hit", "death", "run", "attack", "walk"])
	arena.life_of(a)
	a.life_max = 1e9
	a.life = 1e9
	a["peace"] = true
	var blow := {"power": 1, "name": "ours", "scalar": 0.005, "damage_type": 0, "lays": [{"cc": 2, "seconds": 1.0, "v": 0.0}]}

	# those whose damage names a bonus he has not
	for n in ["Sorcerer_ChainLightning", "Sorcerer_Blizzard", "Sorcerer_FrozenOrb", "Rogue_PoisonTrap", "Necromancer_Blight", "Necromancer_ArmyoftheDead", "Paladin_HolyShock_Aura"]:
		var use: Dictionary = by[n]
		_new([use])
		a.life = 1e9
		var did := _use()
		c.strike(a, use, 60)
		var spent := 0.0      # what lies in a place strikes in its own time (check_zones.gd)
		while spent < 4.0:
			c.zones.tick(c, 0.1)
			spent += 0.1
		var dealt: float = 1e9 - float(a.life)
		_say(Combat.unusable(use) == "" and did and dealt > 0.0, "%s: x%.2f of the weapon, %.0f damage, cost %s, cooldown %.0f s" % [n, use.scalar, dealt, use.costs.map(func(x): return x.cost), use.cooldown])
	a.life = 1e9

	# a shout
	var cry: Dictionary = by["Barbarian_WarCry"]
	var bash: Dictionary = by["Barbarian_Bash"]
	_new([cry])
	var bare: float = c.stats.damage_factor(bash, 60)
	_use()
	_say(float(a.life) == 1e9, "a war cry strikes nobody")
	_go(0.5)
	var l := _of(cry, "damage")
	_say(is_equal_approx(c.stats.damage_factor(bash, 60), bare * (1.0 + float(l.v))), "it makes his blows x%.3f, for %.1f s" % [c.stats.damage_factor(bash, 60) / bare, l.seconds])
	_go(float(l.seconds))
	_say(is_equal_approx(c.stats.damage_factor(bash, 60), bare), "then no longer")
	_new([by["Barbarian_RallyingCry"]])
	_use()
	_go(DT)
	_say(is_equal_approx(hero.pace, 1.0 + float(_of(by["Barbarian_RallyingCry"], "move").v)), "a rallying cry: his pace x%.2f" % hero.pace)
	var step: Dictionary = by["Warlock_WraithStep"]
	_new([])
	c.guard.begin(c, step)
	l = _of(step, "move")
	_go(float(l.seconds) * 0.5)
	_say(absf(hero.pace - 1.0 - float(l.v) * 0.5) < 0.02, "a wraith step: half its time over, half its speed is left, x%.2f" % hero.pace)
	_go(float(l.seconds) * 0.5 + 0.1)
	_say(hero.pace == 1.0, "then none")
	var through: float = c.stats.let_through(60)
	_new([by["Barbarian_ChallengingShout"]])
	_use()
	_say(is_equal_approx(c.stats.let_through(60), through * (1.0 - float(_of(by["Barbarian_ChallengingShout"], "reduction").v))), "a challenging shout lets %.2f of a blow through" % c.stats.let_through(60))

	# a barrier
	for n in ["Sorcerer_IceArmor", "Druid_EarthenBulwark"]:
		var use: Dictionary = by[n]
		_new([use])
		_use()
		l = _of(use, "barrier")
		var whole: float = float(l.v) * 1000.0
		_say(is_equal_approx(c.guard.barrier(), whole) and whole > 0.0, "%s: a barrier of %.0f of 1000 life for %.1f s" % [n, whole, l.seconds])
		c._blow(a, blow)
		_say(hero.life == 1000.0 and c.guard.barrier() < whole, "a blow takes %.0f of it and none of his life" % (whole - c.guard.barrier()))
		var left: float = c.guard.barrier()
		_say(is_equal_approx(c.guard.takes(whole * 2.0), whole * 2.0 - left), "what it cannot take goes on to him")
		_new([use])
		_use()
		_go(float(l.seconds) + 0.1)
		_say(c.guard.barrier() == 0.0, "it ends by its time")

	# his life does not go below 1, and more of it: Iron Skin with the upgrade whose text says so
	var whole_life: float = c.stats.hero_life(60)
	_new([])
	c.guard.begin(c, {"power": 1, "name": "ours", "own": [{"what": "undying", "seconds": 3.0, "n": 0}, {"what": "life", "v": 0.1, "seconds": 3.0, "percent": true, "n": 1, "stacks": 1}]})
	_go(DT)
	_say(absf(hero.life_max / whole_life - 1.1) < 0.001, "a tenth more life: x%.3f" % (hero.life_max / whole_life))
	c._blow(a, blow.merged({"scalar": 50.0}, true))
	_say(hero.life == 1.0, "a blow that would kill leaves him 1 life")
	_new([])

	# nothing harms him
	for n in ["Sorcerer_FlameShield", "Paladin_Fortress", "Necromancer_BloodMist"]:
		var use: Dictionary = by[n]
		_new([use])
		_use()
		c._blow(a, blow)
		_say(is_equal_approx(hero.life, hero.life_max) and hero.can_act, "%s: immune for %.1f s, neither hurt nor stunned" % [n, _of(use, "immune").seconds])
		_go(float(_of(use, "immune").seconds) + 0.1)
		BodyStates.clear(c.on_hero)
		var had: float = hero.life
		c._blow(a, blow)
		_say(hero.life < had and not hero.can_act, "then he is")

	# no control holds him: an aura's active part, and its passive one while it is on the bar
	var aura: Dictionary = by["Paladin_Defensive_Aura"]
	_new([])
	var none: float = c.stats._gives("Armor_Percent")
	_new([aura])
	_say(is_equal_approx(c.stats._gives("Armor_Percent") - none, float(_of(aura, "armor").v)), "the aura on the bar: %.0f %% armour" % (100.0 * c.stats._gives("Armor_Percent")))
	BodyStates.lay(c.on_hero, 2, 3.0, 0.0, 0, c.stats.numbers_of_states())
	c._bind_hero()
	hero.can_act = true
	c.guard.begin(c, aura)
	c._blow(a, blow)
	_say(hero.can_act and not BodyStates.held(c.on_hero) and hero.life < 1000.0, "used, it frees him of a stun and keeps him from the next; blows hurt")
	hero.set_skills([], {})
	_go(DT)
	_say(is_equal_approx(c.stats._gives("Armor_Percent"), none), "off the bar it gives nothing")
	var fan: Dictionary = by["Paladin_Offensive_Aura"]
	_new([fan, by["Barbarian_Bash"]])
	_say(c.stats.attack_speed(bash) == 1.0, "an aura that waits for spent Faith gives nothing before")
	for i in int(_of(fan, "speed").stacks) + 2:
		c.used(bash.merged({"spent": 10.0}, true))
	_say(is_equal_approx(c.stats._told_gives("speed", bash, {}, 0)[0], float(_of(fan, "speed").v) * int(_of(fan, "speed").stacks)), "spending gives its speed %d times over, no more" % int(_of(fan, "speed").stacks))

	# hidden
	var hide: Dictionary = by["Rogue_Stealth"]
	_new([hide])
	hero.life_max = 1e6
	hero.life = 1e6
	a.erase("peace")
	_go(1.0)
	var hunted: bool = a.fight.state in ["chase", "swing"]
	_say(_use() and int(hide.anim) <= 0, "Concealment is used without a clip of its own")
	_go(1.5)
	_say(hunted and not a.fight.state in ["chase", "swing"] and hero.pace > 1.0, "the foe that was after him lets go (%s), his pace x%.2f" % [a.fight.state, hero.pace])
	c.used(cry)
	_say(c.guard.has("hidden"), "a shout does not show him")
	c.used(bash)
	_go(DT)
	_say(not c.guard.has("hidden") and hero.pace == 1.0, "a blow does, and all that went with it ends")
	a["peace"] = true

	# life and resource
	var howl: Dictionary = by["Druid_BloodHowl"]
	_new([howl])
	hero.life = 100.0
	_use()      # (a wolf's: the druid's form has his whole life reckoned anew)
	_say(is_equal_approx(hero.life, 100.0 + float(hero.life_max) * float(_of(howl, "heal").v)), "a howl heals %.0f of %.0f" % [hero.life - 100.0, hero.life_max])
	for n in ["Necromancer_BloodMist", "Paladin_Consecration"]:
		var use: Dictionary = by[n]
		_new([use])
		hero.life = 100.0
		_use()
		l = _of(use, "heal")
		_go(float(l.seconds) + 0.2)
		var want: float = float(l.v) * (floorf(float(l.seconds) / float(l.every) + 0.001) if l.has("every") else 1.0) * float(hero.life_max)
		_say(absf(hero.life - 100.0 - want) < 1.0, "%s heals %.0f of %.0f over %.1f s, by its record %.0f" % [n, hero.life - 100.0, hero.life_max, l.seconds, want])
	var rally: Dictionary = by["Paladin_Sacrifice"]
	_new([rally], int(_of(rally, "give").type))
	_use()
	_say(is_equal_approx(hero.resource, float(_of(rally, "give").v)), "Rally gives %.0f Faith" % hero.resource)

	# by a hit
	var frenzy: Dictionary = by["Barbarian_Frenzy"]
	_new([frenzy])
	var slow: float = c.stats.attack_speed(frenzy)
	for i in 9:
		c.strike(a, frenzy, 60)
	l = _of(frenzy, "speed")
	_say(is_equal_approx(c.stats.attack_speed(frenzy), slow * (1.0 + float(l.total))) and is_equal_approx(c.stats.attack_speed(bash), 1.0), "Frenzy's own speed grows by its hits to x%.2f, others' does not" % (c.stats.attack_speed(frenzy) / slow))

	# he falls
	_new([aura, by["Sorcerer_IceArmor"]])
	_use(1)
	c._hero_falls()
	_say(c.guard.barrier() == 0.0 and c.stats.running.is_empty(), "all ends when he falls")
	c._hero_rises()
	_go(DT)
	_say(c.stats._gives("Armor_Percent") > none, "the aura on the bar is there again when he rises")
	Rules.for_now("fight.skill_gains", false)
	_new([by["Sorcerer_IceArmor"]])
	_use()
	_say(c.guard.barrier() == 0.0, "with the rule off nothing is given")
	print("check: %s" % ("all passed" if failed == 0 else "%d FAILED" % failed))
	get_tree().quit(1 if failed > 0 else 0)
