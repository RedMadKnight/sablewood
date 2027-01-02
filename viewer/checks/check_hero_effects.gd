# What the hero's things do besides the numbers of a blow (hero_effects.gd): lucky hits, thorns, healing received, what summoned ones add,
# the speed of boots; played through the real combat.gd with the game's records, on check_summons.gd's made-up ground, no window.
#   timeout 300 Godot --headless --path <repo> res://viewer/checks/check_hero_effects.tscn -- <game dir> <definitions.json>
# NOT CHECKED here: how any of it looks, and that the affixes' own values are the game's (items_check*.gd).
extends Node

const Combat = preload("res://viewer/combat.gd")
const Rules = preload("res://viewer/rules.gd")
const Hero = preload("res://viewer/hero.gd")
const States = preload("res://viewer/states.gd")
const HeroEffects = preload("res://viewer/hero_effects.gd")
const Moves = preload("res://viewer/checks/check_hero_moves.gd")
const Summons = preload("res://viewer/checks/check_summons.gd")
const LEVEL := 60
const DT := 1.0 / 20.0
const STUN := 2           # its place in GlobalData.arCrowdControlEffects

var failed := 0
var c
var hero
var arena
var ids := {}
var foe := 0
var cls := -1


func _say(ok: bool, text: String) -> void:
	if not ok:
		failed += 1
	print("check: %s %s" % ["ok  " if ok else "FAIL", text])


func _near(a: float, b: float, text: String, off := 0.001) -> void:
	_say(absf(a - b) <= off * maxf(1.0, absf(b)), "%s: %.4f, awaited %.4f" % [text, a, b])


# What he wears: {"<attribute>" or ["<attribute>", parameter]: value}.
func _wear(lines: Dictionary) -> void:
	var affixes := []
	for k in lines:
		affixes.append({"attributes": [k[0] if k is Array else k], "values": [lines[k]], "params": [k[1] if k is Array else -1]})
	c.stats.wear([{"affixes": affixes}] if not affixes.is_empty() else [], {}, cls, LEVEL)
	c.stats.armies.clear()


func _place(items: Array, done: Callable) -> bool:
	done.call(items.map(func(it): return (it as Dictionary).merged({"node": arena.add(int(it.actor), it.position, Summons.CLIPS).node})))
	return true


func _foe(life := 1e9) -> Dictionary:
	c.summons.clear()
	for a in arena.actors.duplicate():
		arena.take_out(a)
	c._fighters_of = null
	c.powers.begin(c.stats, "check", [])
	var a: Dictionary = arena.add(foe, Vector3(3, 0.25, 0), Summons.CLIPS)
	arena.life_of(a)
	a.life_max = life
	a.life = life
	hero.position = Vector3(0.25, 0.25, 0)
	hero.level = LEVEL
	hero.life_max = 1000.0
	hero.life = 500.0
	hero.resource = 10.0
	hero.resource_max = 100.0
	c._fight(a).state = "chase"
	return a


func _go(seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		hero._work(DT)
		c.tick(DT)
		arena.go(DT)
		t += DT


# A plain use with a chance of its own.
func _use(lucky: float) -> Dictionary:
	return {"power": 1, "name": "a blow", "tags": [], "damage_type": 1, "lucky": lucky, "scalar": 0.01, "class_scalar": 0, "reach": 3.0}


func _ready() -> void:
	for r in [["fight.godmode", 0], ["fight.summons", true], ["fight.states", true], ["fight.foe_crit", 0.0]]:
		Rules.for_now(r[0], r[1])
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("cannot open")
		get_tree().quit(2)
		return
	for e in s.toc_entries(1):
		ids[String(e.name).to_lower()] = int(e.id)
	for e in s.toc_entries(74):
		if String(e.name) == "Necromancer":
			cls = int(e.id)
	c = Combat.new(s)
	arena = Summons.Field.new()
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
	_lucky()
	_thorns()
	_healing()
	_summoned()
	_speed()
	_wear({})
	c.summons.clear()
	print("check: %s" % ("all right" if failed == 0 else "%d FAILED" % failed))
	get_tree().quit(1 if failed > 0 else 0)


func _lucky() -> void:
	# the skills' own chances, out of their records
	var told := 0
	var of := 0
	var wrong := []
	for cl in Summons.CLASSES:
		for sk in c.stats.skills(int(ids.get(String(cl).to_lower(), -1))).skills:
			var use: Dictionary = c.hero_skill(int(ids[String(cl).to_lower()]), int(sk.power))
			of += 1
			told += int(float(use.get("lucky", 0.0)) > 0.0)
			if float(use.get("lucky", 0.0)) < 0.0 or float(use.get("lucky", 0.0)) > 1.0:
				wrong.append(use.name)
	_say(of > 100 and told > of / 2 and wrong.is_empty(), "%d of %d skills have a chance of a lucky hit %s" % [told, of, wrong])
	_wear({"Combat_Effect_Chance_Bonus": 0.2, ["Combat_Effect_Chance_Bonus_Per_Damage_Type", 1]: 0.1, "Combat_Effect_Chance_Bonus_Barrier_Active": 0.5})
	_near(HeroEffects.chance(c.stats, _use(0.5)), 0.65, "0.5 with 20 % and 10 % for its kind more")
	_near(HeroEffects.chance(c.stats, _use(0.5), true), 0.9, "and behind a barrier")
	_near(HeroEffects.chance(c.stats, _use(0.9), true), 1.0, "never above a whole")
	_near(HeroEffects.chance(c.stats, _use(0.5).merged({"dot": true})), 0.0, "damage over time")
	# what the texts of the lines say
	_near(float(HeroEffects.said(c.storage, "On_Hit_CC_Proc_Chance").get("plain", 0.0)), 2.0, "a control of a lucky hit lasts, by its text")
	_near(float(HeroEffects.said(c.storage, "Proc_Flat_Element_Damage_On_Hit").get("share", 0.0)), 0.4, "its damage comes, by its text")
	_wear({})
	_say(HeroEffects.effects(c.stats, 0, true).is_empty(), "nothing worn: nothing happens")
	# the game's example: 50 % and 20 % are 10 %
	_wear({["On_Hit_CC_Proc_Chance", STUN]: 0.2})
	var a := _foe()
	var n := 0
	for i in 4000:
		a.erase("states")
		HeroEffects.hit(c, a, _use(0.5), false)
		n += int(States.stunned(a))
	_near(n / 4000.0, 0.1, "a stun of 20 % by a skill of 50 %, of 4,000 blows", 0.02)
	_wear({["On_Hit_CC_Proc_Chance", STUN]: 1.0})
	a.erase("states")
	HeroEffects.hit(c, a, _use(1.0).merged({"by_mercenary": true}), false)
	_say(not States.stunned(a), "a mercenary's blow is no lucky hit of the hero's")
	# each effect, by a real blow
	_wear({["On_Hit_CC_Proc_Chance", States.CHILL]: 1.0, "On_Hit_Vulnerable_Proc_Chance": 1.0, "On_Hit_Vulnerable_Proc_Duration_Seconds": 3.0})
	a = _foe()
	c.strike(a, _use(1.0), LEVEL)
	_say(a.has("states") and a.states.kinds.has(States.CHILL) and States.of(a).get("vulnerable", false), "a blow chills and makes vulnerable: %s" % [a.get("states", {}).get("kinds", {}).keys()])
	_near(float(c.stats.lucky.chill), 0.34, "a chill is, by the globals")
	_wear({["On_Crit_CC_Proc_Chance", STUN]: 1.0})
	_say(HeroEffects.effects(c.stats, 0, false).is_empty() and HeroEffects.effects(c.stats, 0, true).size() == 1, "one of critical blows waits for one")
	_wear({"Proc_Resource_On_Hit_Percent_All_Primary": 0.05, "Proc_Flat_Hitpoints_On_Hit": 20.0})
	var got: Array = HeroEffects.effects(c.stats, 0)
	_say(got.size() == 2 and got.all(func(e): return is_equal_approx(float(e.chance), 0.15)), "life and resource come at the globals' 15 %%: %s" % [got])
	a = _foe()
	for e in got:
		HeroEffects._does(c, a, _use(1.0), e)
	_near(hero.life, 520.0, "life")
	_say(hero.resource > 10.0, "resource: 10 to %.2f" % hero.resource)
	_wear({["Proc_Flat_Element_Damage_On_Hit", 1]: 300.0})
	a = _foe()
	HeroEffects._does(c, a, _use(1.0), HeroEffects.effects(c.stats, 0)[0])
	_say(float(a.life) < 1e9, "flat damage is dealt: %.0f" % (1e9 - float(a.life)))
	_wear({"On_Hit_Execute_Low_Health_Non_Elite_Chance": 1.0})
	a = _foe()
	HeroEffects.hit(c, a, _use(1.0), false)
	_say(not a.get("dead", false), "one of full life is not executed")
	a.life = 1e8
	a["rank"] = 2
	HeroEffects.hit(c, a, _use(1.0), false)
	_say(not a.get("dead", false), "nor an elite of little life")
	a["rank"] = 0
	HeroEffects.hit(c, a, _use(1.0), false)
	_say(a.get("dead", false), "a plain one of little life is")
	Rules.for_now("fight.lucky_hits", false)
	a = _foe(1e9)
	a.life = 1e8
	HeroEffects.hit(c, a, _use(1.0), false)
	_say(not a.get("dead", false), "the rule puts it off")
	Rules.for_now("fight.lucky_hits", true)


# One blow of a foe's on the hero; what the foe lost.
func _struck() -> float:
	var a := _foe()
	hero.life_max = 1e9
	hero.life = 5e8
	c._blow(a, {"name": "a blow", "scalar": 1.0, "damage_type": 0})
	return 1e9 - float(a.life)


func _thorns() -> void:
	_wear({})
	_near(_struck(), 0.0, "without thorns he who strikes takes")
	_wear({"Thorns_Flat": 100.0})
	_near(HeroEffects.thorns_of(c.stats, LEVEL), 100.0 * c.stats.core_times(LEVEL), "thorns of 100")
	var took := _struck()
	_near(took, HeroEffects.thorns_of(c.stats, LEVEL), "he who strikes takes")
	_wear({"Thorns_Flat": 100.0, "Thorns_Percent_Bonus_While_Fortified": 0.5})
	_near(HeroEffects.thorns_of(c.stats, LEVEL, true), 1.5 * HeroEffects.thorns_of(c.stats, LEVEL, false), "fortified")
	_wear({"Thorns_Flat": 100.0, "Dodge_Chance_Bonus_Additive": 5.0})
	_near(_struck(), 0.0, "a dodged blow wakes none")
	_wear({"Thorns_Flat": 100.0})
	Rules.for_now("fight.thorns", false)
	_near(_struck(), 0.0, "the rule puts them off")
	Rules.for_now("fight.thorns", true)


func _healing() -> void:
	_wear({})
	_foe()
	_near(HeroEffects.heal(c.stats, hero, 100.0), 100.0, "100 of life without bonuses")
	_wear({"Bonus_Healing_Received_Percent": 0.25})
	_foe()
	_near(HeroEffects.heal(c.stats, hero, 100.0), 125.0, "with 25 % more")
	_near(HeroEffects.heal(c.stats, hero, 1e6), 375.0, "no more than he can hold")
	hero.life = 0.0
	_near(HeroEffects.heal(c.stats, hero, 100.0), 0.0, "a dead one")
	_wear({"Flat_Hitpoints_On_Hit_Unscaled_By_Player_Health": 7.0})
	var a := _foe()
	c.strike(a, _use(0.0), LEVEL)
	_near(hero.life, 507.0, "life on a hit")
	_wear({"Flat_Hitpoints_On_Kill": 30.0})
	a = _foe(1e-3)
	c.strike(a, _use(0.0).merged({"scalar": 1.0}), LEVEL)
	_say(a.get("dead", false), "the foe falls")
	_near(hero.life, 530.0, "life on a kill")
	_wear({"No_Damage_Taken_Flat_Hitpoints_Regen_Per_Second_Unscaled_By_Player_Health": 10.0})
	arena.take_out(_foe())
	c._fighters_of = null
	for i in 20:
		HeroEffects.tick(c, DT)
	_near(hero.life, 510.0, "life each second")


func _summoned() -> void:
	var by := {}
	for sk in c.stats.skills(int(ids["necromancerm"])).skills:
		var use: Dictionary = c.hero_skill(int(ids["necromancerm"]), int(sk.power))
		if use.has("pet"):
			by[String(use.name)] = use
	var units := ["Necromancer_SkeletonWarrior", "Necromancer_SkeletonMage", "Necromancer_Golem"].map(func(n): return int((by.get(n, {}) as Dictionary).get("pet", {}).get("unit", -1)))
	_say(units == [0, 1, 2], "warriors, mages, the golem are the army's units %s" % [units])
	var pet: Dictionary = by["Necromancer_SkeletonWarrior"].pet
	_wear({"Pet_Damage_Bonus_Percent": 0.3, ["NecroArmy_Pet_Type_Damage_Bonus_Pct", 0]: 0.2, ["NecroArmy_Pet_Type_Damage_Bonus_Pct", 1]: 9.0, "Multiplicative_Damage_Percent_Bonus_Type_All_Pets": 0.1})
	_near(HeroEffects.pet_damage(c.stats, pet), 1.65, "a warrior's blows")
	_wear({"Pet_Attack_Speed_Bonus_Percent": 0.5})
	_near(HeroEffects.pet_haste(c.stats, pet), 1.5, "he strikes so many times as often")
	# played: what they do to one foe
	var dealt := []
	for lines in [{}, {"Pet_Damage_Bonus_Percent": 1.0}, {"Pet_Attack_Speed_Bonus_Percent": 1.0}]:
		_wear(lines)
		var a := _foe(1e12)
		hero.life_max = 1e9
		hero.life = 1e9
		hero.controlled = true
		hero.can_act = true
		hero.can_move = true
		hero.set_skills([by["Necromancer_Golem"]], {})
		for i in int(20.0 / DT):
			c._fight(a).state = "chase"
			a.node.position = hero.position + Vector3(3, 0, 0)
			_go(DT * 0.5)
		dealt.append(1e12 - float(a.life))
		if lines.is_empty():
			_say(c.stats.armies == [2], "the golem is out: %s" % [c.stats.armies])
	_say(dealt[0] > 0.0 and absf(dealt[1] / dealt[0] - 2.0) < 0.35, "with 100 %% more damage the golem does x%.2f" % (dealt[1] / maxf(dealt[0], 1.0)))
	_say(dealt[2] / maxf(dealt[0], 1.0) > 1.4, "twice as fast x%.2f" % (dealt[2] / maxf(dealt[0], 1.0)))
	_wear({["NecroArmy_Damage_Bonus_With_Active_Pet_Type", 2]: 0.5, ["NecroArmy_Armor_Percent_Bonus_With_Active_Pet_Type", 2]: 0.5, "Armor": 200.0})
	var plain: float = c.stats.damage_factor(_use(0.0), LEVEL)
	var bare: float = c.stats.armor_share(LEVEL)
	c.stats.armies.append(2)
	_near(c.stats.damage_factor(_use(0.0), LEVEL) / plain, 1.5, "the hero's own blows while the golem is out")
	_say(c.stats.armor_share(LEVEL) > bare, "and his armour: %.4f to %.4f" % [bare, c.stats.armor_share(LEVEL)])
	hero.set_skills([], {})
	c.summons.clear()
	_say(c.stats.armies.is_empty(), "cleared with them")


func _speed() -> void:
	_wear({})
	arena.take_out(_foe())
	c._fighters_of = null
	_go(0.1)
	var was: float = hero.pace
	_near(was, 1.0, "the plain pace")
	_wear({"Movement_Bonus_Run_Speed": 0.2})
	_go(0.1)
	_near(hero.pace, 1.2, "boots of 20 %")
	_wear({"Movement_Bonus_Run_Speed": 7.0})
	_go(0.1)
	_near(hero.pace, Rules.num("hero.speed_most", 2.0), "no more than the rule's most")
	_wear({"Movement_Bonus_On_Elite_Kill": 0.3, "Movement_Bonus_On_Elite_Kill_Duration": 1.0})
	HeroEffects.kill(c, false)
	_go(0.1)
	_near(hero.pace, 1.0, "a plain one felled")
	HeroEffects.kill(c, true)
	_go(0.1)
	_near(hero.pace, 1.3, "an elite felled")
	_go(1.2)
	_near(hero.pace, 1.0, "and after its time")
	_wear({"Movement_Bonus_Run_Speed": 0.2})
	Rules.for_now("hero.speed_of_things", false)
	_go(0.1)
	_near(hero.pace, 1.0, "the rule puts it off")
	Rules.for_now("hero.speed_of_things", true)
