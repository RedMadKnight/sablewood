# The phases of a foe's fight by its life, and its running away (boss_phases.gd, clip_phases.gd, stagger.gd), played through combat.gd
# without a window, with check_fight.gd's stand-in scene. The records are the game's; who is what is looked for by name.
#   timeout 600 Godot --headless --path <repo> res://viewer/checks/check_boss_phases.tscn -- <game dir> <definitions.json> [list]
# `list`: every foe with phases is told. NOT CHECKED here: the clips as seen, the quests that go on by a boss's life.
extends Node

const BossPhases = preload("res://viewer/boss_phases.gd")
const Casts = preload("res://viewer/monster_casts.gd")
const ClipPhases = preload("res://viewer/clip_phases.gd")
const Combat = preload("res://viewer/combat.gd")
const Fight = preload("res://viewer/checks/check_fight.gd")
const Rules = preload("res://viewer/rules.gd")
const Stagger = preload("res://viewer/stagger.gd")


class Field extends Fight.Arena:
	func harmable(a: Dictionary) -> bool:
		return not a.get("dead", false)


var failed := 0
var c
var arena
var hero
var ids := {}
var at := 0.0


func _say(ok: bool, text: String) -> void:
	if not ok:
		failed += 1
	print("check: %s %s" % ["ok  " if ok else "FAIL", text])


# One by its name, with the clips the scene would load for it (clip_slots), the hero 2 m off with a life that lasts.
func _one(name: String) -> Dictionary:
	at += 200.0
	hero.life_max = 1e9
	hero.life = 1e9
	hero.position = Vector3(at + 2.0, 0, 0)
	arena.actors.clear()
	var id := int(ids.get(name, -1))
	c.know(id)
	if c.monster(id).is_empty():
		_say(false, "%s (%d) is no monster" % [name, id])
		return {}
	var clips := ["idle", "walk", "run", "hit", "death", "stunned"]
	for k in c.clip_slots(id, c.storage.actor_animations(id).get("animations", {})):
		if not clips.has(String(k[0])):
			clips.append(String(k[0]))
	var a: Dictionary = arena.add(id, Vector3(at, 0, 0), clips)
	arena.life_of(a)
	a.life_max = 1e9
	a.life = 1e9
	return a


# What it does in so many seconds: [the powers it began].
func _does(a: Dictionary, seconds: float) -> Array:
	var out := []
	var last := {}
	var t := 0.0
	while t < seconds:
		c.tick(0.05)
		hero.life = 1e9
		t += 0.05
		var f: Dictionary = a.get("fight", {})
		if String(f.get("state", "")) == "swing" and f.has("atk") and (not is_same(f.atk, last) or float(f.get("since", 1.0)) < 0.01):
			last = f.atk
			out.append(String(f.atk.name))
		elif String(f.get("state", "")) != "swing":
			last = {}
	return out


func _life(a: Dictionary, share: float) -> void:
	a.life = share * 1e9


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("cannot open")
		get_tree().quit(2)
		return
	for e in s.toc_entries(1):
		ids[String(e.name)] = int(e.id)
	c = Combat.new(s)
	arena = Field.new()
	arena.stats = c.stats
	add_child(arena)
	hero = Fight.Hero.new()
	add_child(hero)
	hero.combat = c
	c.attach(arena, hero)
	_shield()
	_casts()
	_named()
	_flees()
	_clips()
	_enraged()
	_all(args.has("list"))
	print("check: %s" % ("all right" if failed == 0 else "%d FAILED" % failed))
	get_tree().quit(1 if failed > 0 else 0)


# the shares told by a power: a shield and the power of the turn
func _shield() -> void:
	var a := _one("EGB_Duriel_boss")
	var g: Dictionary = c.monster(int(a.actor)).phases
	_say(g.at == [0.66, 0.33] and is_equal_approx(float(g.shield.get("share", 0.0)), 0.66) and is_equal_approx(float(g.shield.get("seconds", 0.0)), 5.0), "Duriel: shares %s by %s, a shield %s" % [g.at, g.from, g.shield])
	var burrow := "EGB_Duriel_Burrow_Phase"
	var did := _does(a, 40.0)
	_say(did.size() > 3 and not did.has(burrow) and not (a.get("boons", {}) as Dictionary).has("shield"), "above the first share he strikes %d times, never by %s" % [did.size(), burrow])
	for share in [0.65, 0.32]:
		_life(a, share)
		c.tick(0.05)
		var sh: Dictionary = (a.get("boons", {}) as Dictionary).get("shield", {})
		_say(is_equal_approx(float(sh.get("life", 0.0)), 0.66e9), "at %.2f the shield stands, %.0f" % [share, float(sh.get("life", 0.0))])
		did = _does(a, 16.0)      # (a blow he is at comes to its end first: longer than fight.phase_wait)
		_say(did.has(burrow), "and he burrows: %s" % [did])
		_say(not (a.get("boons", {}) as Dictionary).has("shield"), "16 s later the shield is gone")
	_say(int(a.phase) == 2, "two turns in all")
	# one blow past both
	a = _one("EGB_Duriel_boss")
	_does(a, 2.0)
	_life(a, 0.1)
	_does(a, 30.0)
	_say(int(a.get("phase", 0)) == 2, "a blow past both shares: %d turns, one after the other" % int(a.get("phase", 0)))
	a.life = a.life_max
	c.tick(0.05)
	_say(not a.has("phase"), "healed wholly he begins anew")
	Rules.for_now("fight.phases", false)
	_forget(int(a.actor))
	_say((c.monster(int(a.actor)).phases as Dictionary).is_empty(), "the rule puts it off")
	Rules.for_now("fight.phases", true)
	_forget(int(a.actor))


func _forget(id: int) -> void:
	c._monsters.erase(id)
	Combat._known.erase(id)


# the shares told by a power of hundredths; nothing of her own for it: her casts are ready at once
func _casts() -> void:
	var a := _one("QST_Hawe_Verge_npcF_Valtha_Boss")
	var g: Dictionary = c.monster(int(a.actor)).phases
	_say(g.at == [0.75, 0.4] and (g.shield as Dictionary).is_empty(), "Valtha: shares %s by %s" % [g.at, g.from])
	_does(a, 2.0)
	a.fight.get_or_add("cool", {})
	for k in c.monster(int(a.actor)).casts:
		a.fight.cool[int(k.power)] = 99.0
	_life(a, 0.74)
	c.tick(0.05)
	_say(int(a.phase) == 1 and (c.monster(int(a.actor)).casts as Array).all(func(k): return float(a.fight.cool[int(k.power)]) < 20.0), "at 0.74 her %d casts are ready" % (c.monster(int(a.actor)).casts as Array).size())


# the shares told by nothing: equal parts, a power each
func _named() -> void:
	var a := _one("EGB_Urivar_Boss")
	var g: Dictionary = c.monster(int(a.actor)).phases
	_say(g.from == "" and (g.turns as Array).size() == 2 and is_equal_approx(float(g.at[0]), 2.0 / 3.0), "Urivar of the lair: %s at %s (OURS)" % [g.turns, g.at])
	var first := "EGB_Urivar_P2_Start"
	var last := "EGB_Urivar_FinalPhase"
	var did := _does(a, 30.0)
	_say(not did.has(first) and not did.has(last), "neither before: %d blows" % did.size())
	_life(a, 0.6)
	did = _does(a, 30.0)
	_say(did.count(first) == 1 and not did.has(last), "the second begins once with %s" % first)
	_life(a, 0.3)
	did = _does(a, 60.0)
	_say(did.count(last) >= 1 and not did.has(first), "the last with %s, %d times in 60 s" % [last, did.count(last)])
	for n in [["EGB_BabyBelial", "ragephase", 2], ["Lilith_p2_Boss", "", 0], ["Mephisto_Boss_P2", "", 0], ["Andariel_Boss", "", 0], ["chimera_weird", "transition", 2], ["X1_Undercity_Lacuni_Boss", "transition", 2]]:
		var of: Dictionary = c.monster(int(ids[n[0]])).get("phases", {})
		var at_it: Array = of.get("turns", []).filter(func(t): return (t as Array).size() == int(n[2]))
		_say((of.get("turns", []) as Array).is_empty() if n[1] == "" else not at_it.is_empty(), "%s: %s" % [n[0], of.get("turns", []).map(func(t): return t.map(func(p): return String(c.storage.sno_info(p).name)))])


# where the quest stops the fight she runs
func _flees() -> void:
	var n := "CMP_Skov_Cosmic_Curator_Miniboss_RunAway"
	var a := _one("CMP_Skov_Cosmic_Curator_Miniboss")
	_does(a, 2.0)
	_life(a, 0.01)
	_say(not _does(a, 6.0).has(n), "the Curator does not run without a quest")
	a = _one("CMP_Skov_Cosmic_Curator_Miniboss")
	a["life_floor"] = float(a.life_max) * 0.02
	_say(not _does(a, 10.0).has(n), "she stays while her life is above the quest's")
	a.life = a.life_floor
	a.erase("life_floor")      # (as quest_runner.gd does the moment it is reached)
	var did := _does(a, 10.0)
	_say(did.count(n) == 1, "and runs at it, once: %s" % [did])


# PowerConditionHasHealth: two ends of one blow, two clips of a stagger
func _clips() -> void:
	for name in ["Lilith_p1_Boss", "Uber_Lilith_p1_Boss"]:
		var with: Array = (c.monster(int(ids[name])).attacks as Array).filter(func(x): return String(x.name).contains("HeartCrucible"))
		if with.is_empty() or not with[0].has("others"):
			_say(false, "%s has no heart crucible with two ends" % name)
			continue
		var above: Dictionary = c._one_of(with[0], 1.0, 0.0, 0.41)
		var below: Dictionary = c._one_of(with[0], 1.0, 0.0, 0.39)
		_say(above.steps[-1].permutation == 5 and below.steps[-1].permutation == 6 and above.slot != below.slot, "%s: the crucible ends with clip %d from 40 %% up, %d below (%.1f and %.1f s)" \
			% [name, above.steps[-1].permutation, below.steps[-1].permutation, above.clip_length, below.clip_length])
	for name in ["Harbinger_Boss", "EGB_Harbinger_Boss"]:
		var had := []
		for share in [0.9, 0.4]:
			var a := _one(name)
			_does(a, 1.0)
			_life(a, share)
			Stagger.begin(c, a, c.monster(int(a.actor)))
			had.append(String(a.staggered.get("clip", "")))
			_say((a.player as AnimationPlayer).has_animation(had[-1]), "%s at %.1f of his life is staggered with %s" % [name, share, had[-1]])
		_say(had[0] != had[1], "another clip below the half")


# a blow and a cast of one badly hurt
func _enraged() -> void:
	var a := _one("Dreg_brute")
	var did := _does(a, 40.0)
	_say(not did.has("dreg_brute_enrage"), "the dreg brute is not enraged while well: %d blows" % did.size())
	_say(Casts.enrages("dreg_brute_enrage") and Casts.enrages("zombie_melee_attack_enraged") and not Casts.enrages("wildlife_RatCaller_enrageRats"), "whose rage it is, by the name")


# every foe of the game
func _all(list: bool) -> void:
	var n := 0
	var with := 0
	var told := {}
	var ours := 0
	var flees := 0
	var without := []
	var lines := []
	for name in ids:
		var id: int = ids[name]
		var m: Dictionary = c.monster(id)
		if m.is_empty():
			continue
		n += 1
		if not (m.attacks as Array).is_empty() and (m.attack as Dictionary).is_empty():
			without.append(name)
		var g: Dictionary = m.get("phases", {})
		if not g.is_empty():
			with += 1
			flees += int(not (g.flees as Array).is_empty())
			if String(g.from) != "":
				(told.get_or_add(g.from, []) as Array).append(name)
			elif not (g.turns as Array).is_empty():
				ours += 1
			lines.append("%s %s%s %s%s" % [name, g.at.map(func(x): return "%.2f" % x), " by " + g.from if g.from != "" else " ours", g.turns.map(func(t): return t.map(func(p): return String(s_name(p)))), " flees" if not g.flees.is_empty() else ""])
		_forget(id)
		if n % 400 == 0:
			c._recs.clear()
	if list:
		for l in lines:
			print("  ", l)
	_say(n > 3000 and without.is_empty(), "%d foes, each with a blow still has one that is no phase's %s" % [n, without])
	_say(told.size() == 2 and ours > 10 and flees == 1 and told.values().any(func(v): return v.size() == 12) and told.values().any(func(v): return v.size() == 2), "%d have phases: shares told by %s; %d ours, %d run away" % [with, told.keys().map(func(k): return "%s: %d" % [k, told[k].size()]), ours, flees])


func s_name(p: int) -> String:
	return String(c.storage.sno_info(p).get("name", ""))
