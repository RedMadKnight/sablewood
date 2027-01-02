# Bosses' stagger (stagger.gd) and calling by the records (monster_casts.gd), played through combat.gd without a window, with
# check_fight.gd's stand-in scene. The records are the game's; who is what is looked for by name.
#   timeout 300 Godot --headless --path <repo> res://viewer/checks/check_stagger.tscn -- <game dir> <definitions.json>
# NOT CHECKED here: the bar as seen, the clips and effects as seen, the way from a quest's marker to its spawners in the world.
extends Node

const Combat = preload("res://viewer/combat.gd")
const Casts = preload("res://viewer/monster_casts.gd")
const Rules = preload("res://viewer/rules.gd")
const Stagger = preload("res://viewer/stagger.gd")
const States = preload("res://viewer/states.gd")
const Fight = preload("res://viewer/checks/check_fight.gd")
const STUN := 2      # the bit of dwCCFlags
const BOSS := "QST_Hawe_Verge_npcF_Valtha_Boss"


class Field extends Fight.Arena:
	func harmable(a: Dictionary) -> bool:
		return not a.get("dead", false)


class Stand:
	var combat
	func _init(p) -> void:
		combat = p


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
	hero.life_max = 1e7
	hero.life = 1e7
	hero.position = Vector3(at + 2.0, 0, 0)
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


func _until(done: Callable, most := 40.0) -> float:
	var t := 0.0
	while t < most and not done.call():
		c.tick(0.05)
		t += 0.05
	return t


func _hold(a: Dictionary, kind: int, seconds: float) -> void:
	c._lay_on(a, {"power": 1, "tags": [], "lays": [{"cc": kind, "seconds": seconds, "v": 0.5}]}, 1, {})


func _gone() -> void:
	for a in arena.actors:
		a["dead"] = true
		a["fight"] = {"state": "dead", "t": 0.0, "fade": 0.0, "fade_left": 0.0}
		(a.node as Node3D).visible = false


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("cannot open")
		get_tree().quit(2)
		return
	for e in s.toc_entries(1):
		ids[String(e.name)] = int(e.id)
	# the records of stagger hold nothing; should a later version of the game fill them, stagger.gd has to read them
	var staggers: Array = s.toc_entries(130)
	var filled := staggers.filter(func(e):
		var r = JSON.parse_string(s.record_json(int(e.id)))
		return not (r is Dictionary) or (r as Dictionary).keys().any(func(k): return not String(k).begins_with("__")))
	_say(staggers.size() > 0 and filled.is_empty(), "the %d records of stagger have no field %s" % [staggers.size(), filled.map(func(e): return e.name)])
	c = Combat.new(s)
	arena = Field.new()
	arena.stats = c.stats
	add_child(arena)
	hero = Fight.Hero.new()
	add_child(hero)
	hero.combat = c
	c.attach(arena, hero)
	var placed := []
	c.casts.place = func(items: Array, done: Callable) -> bool:
		var out := []
		for it in items:
			c.know(int(it.actor))
			var a: Dictionary = arena.add(int(it.actor), it.position, ["idle", "run", "attack", "death"])
			a["put"] = it.position
			placed.append(a)
			out.append({"node": a.node, "actor": int(it.actor), "enter_shows": []})
		done.call(out)
		return true

	# whom the records let call
	var a := _one(BOSS)
	var m: Dictionary = c.monster(int(a.actor))
	_say((m.casts as Array).any(func(k): return k.cast == "summon"), "%s has a call: %s" % [BOSS, (m.casts as Array).map(func(k): return k.name)])
	# where: the spawners her marker is linked to, wherever her set stands
	var own := -1
	var set_id := 0
	for ms in s.prefabs_naming(int(a.actor)):
		var r = JSON.parse_string(s.record_json(int(ms)))
		for mk in (r.get("tMarkerSet", []) if r is Dictionary else []):
			if Combat._sno(mk.get("snoname")) == int(a.actor):
				own = int(mk.get("nID", -1))
				set_id = int(ms)
				var links: Dictionary = Casts.spawner_links(r)
				_say((links.get(own, []) as Array).size() == 7, "her marker %d:%d is linked to %d spawners" % [set_id, own, (links.get(own, []) as Array).size()])
	if own < 0:
		print("check: --   no marker set names her here")
	var spots := range(7).map(func(i): return (a.node as Node3D).position + Vector3(4, 0, 0).rotated(Vector3.UP, i))
	c.casts.ground = func(_a): return spots
	_until(func(): return placed.size() >= 2, 90.0)
	_say(not placed.is_empty() and placed.slice(0, mini(placed.size(), 2)).all(func(o): return spots.has(o.put)), "she calls %d, on the places told" % placed.size())
	c.casts.ground = Callable()
	_until(func(): return false, 240.0)
	var each := {}
	var most := 0
	for o in placed:
		each[int(o.actor)] = int(each.get(int(o.actor), 0)) + 1
	most = placed.filter(func(o): return not o.get("dead", false)).size()
	_say(most > 6 and most <= int(m.summons.alive) and placed.size() <= int(m.summons.total), "in 4 minutes %d stand (her record: %d), %d were called (%d)" % [most, int(m.summons.alive), placed.size(), int(m.summons.total)])
	_say((m.summons.who as Array).all(func(w): return int(each.get(int(w.actor), 0)) <= int(w.most)), "of each kind no more than her record allows: %s" % [each])
	arena.hurt(a, 1e12)
	c._died(a)
	_say(not bool(m.summons.die_with) or placed.all(func(o): return o.get("dead", false)), "they fall with her, as her record says (%s)" % m.summons.die_with)
	_gone()

	# her stagger
	a = _one(BOSS)
	var g: Dictionary = m.stagger
	_say(not g.is_empty() and (g.steps as Array).size() == 3 and (g.steps as Array).map(func(x): return x.loop) == [false, true, false], "her stagger %s: %s" % [g.get("name", "-"), (g.get("steps", []) as Array).map(func(x): return [x.permutation, x.loop, snappedf(x.seconds, 0.01)])])
	_until(func(): return a.has("fight") and String(a.fight.state) != "idle", 5.0)
	_hold(a, STUN, 2.0)
	var gives := 2.0 * Rules.num("fight.stagger_second", 10.0)
	_say(is_equal_approx(float(a.get("stagger", 0.0)), gives) and not States.stunned(a), "a stun of 2 s holds her not and gives %.0f of %.0f" % [float(a.get("stagger", 0.0)), Stagger.full()])
	c.tick(0.05)
	_say(float(a.get("stagger", 0.0)) < gives, "it fades")
	_until(func(): return String(a.fight.state) == "swing", 30.0)
	_say(String(a.fight.state) == "swing", "she is at a blow")
	var n := 0
	while not Stagger.is_on(a) and n < 40:
		_hold(a, STUN, 2.0)
		n += 1
	_say(Stagger.is_on(a) and String(a.fight.state) == "hit", "after %d more she is staggered, her blow is broken off" % n)
	var state: Dictionary = Stagger.of(a)
	_say(state.get("cc", false) and range(14).all(func(i): return state.get("cc%d" % i, false)), "she counts as under every control")
	var blows := []
	c.hero_hurt.connect(func(damage, _by): blows.append(damage))
	var seen := []
	var watch := func() -> bool:
		var now := String((a.player as AnimationPlayer).assigned_animation)
		if seen.is_empty() or seen[-1] != now:
			seen.append(now)
		_hold(a, STUN, 2.0) if Stagger.is_on(a) else null
		return not Stagger.is_on(a)
	var whole := Rules.num("fight.stagger_seconds", 7.0)
	var t := _until(watch, 60.0)
	_say(blows.is_empty() and t >= whole and t < whole + 6.0, "she does nothing for %.2f s" % t)
	_say(seen.slice(0, 3) == ["attack_stagger", "attack_stagger_1_loop", "attack_stagger_2"], "her clips: %s" % [seen])
	_say(not a.has("stagger"), "what is laid meanwhile fills nothing")
	t = _until(func(): return String(a.fight.state) == "swing", 30.0)
	_say(String(a.fight.state) == "swing", "then she fights again, a blow %.1f s later" % t)
	for i in 40:
		if not Stagger.is_on(a):
			_hold(a, STUN, 2.0)
	_say(Stagger.is_on(a), "she is staggered again")
	arena.hurt(a, 1e12)
	c._died(a)
	_say(not Stagger.is_on(a), "one who falls is staggered no more")
	_gone()

	# the time the record tells; who has none
	var told: Dictionary = c.monster(int(ids["ghost_caster_miniboss"])) if ids.has("ghost_caster_miniboss") else {}
	if not told.is_empty():
		_say(float(told.stagger.get("seconds", -1.0)) == 7.0, "the ghost's own stagger lasts %s s by its record" % told.stagger.get("seconds", -1.0))
	a = _one("fallen_shaman")
	_say(not Stagger.can(c.monster(int(a.actor))), "a plain foe has no stagger")
	_hold(a, STUN, 2.0)
	_say(States.stunned(a) and not a.has("stagger"), "and is stunned at once")
	_gone()

	# the bar's record
	var b: Dictionary = Stagger.bar(s)
	_say(not b.is_empty() and [b.life, b.wide, b.high, b.box, b.sign[0], b.sign[1]].all(func(x): return float(x) > 0.0) and [b.fill, b.lasts, b.sign_off, b.sign_on, b.sound].all(func(x): return int(x) > 0), "the bar by its dialog: %s" % [b])
	# and as hud.gd gathers it (nothing is seen: no window)
	Game.storage = s
	var hud = preload("res://viewer/hud.gd").new()
	var dialogs := preload("res://viewer/ui_dialog.gd")
	hud.minimap = dialogs.new(s, dialogs.shared_reader(s))
	hud.view = Stand.new(c)
	var wide := []
	for x in [["empty", {}], ["half full", {"stagger": Stagger.full() * 0.5}], ["staggered", {"staggered": {"left": 7.0, "whole": 7.0, "t": 0.0, "plan": []}}]]:
		hud._over_list.begin()
		var high: float = hud._draw_stagger({"actor": int(ids[BOSS])}.merged(x[1]), Vector2(1000, 100), 420.0)
		var drawn: Array = hud._over_list._calls.filter(func(k): return k[0] == &"draw_texture_rect")
		wide.append(float(drawn[0][1][1].size.x) if drawn.size() == 3 else -1.0)
		_say(high > 0.0 and drawn.size() == 3, "%s: %d pictures drawn, a half %.0f wide, %.0f high" % [x[0], drawn.size(), wide[-1], high])
	_say(wide[0] == 0.0 and wide[1] > 0.0 and absf(wide[2] - 2.0 * wide[1]) < 0.01, "the halves grow from the middle with what fills it")
	_say(hud._draw_stagger({"actor": int(ids["fallen_shaman"])}, Vector2(1000, 100), 420.0) == 0.0, "a plain foe has no such bar")
	hud.free()
	print("check: %s" % ("all passed" if failed == 0 else "%d FAILED" % failed))
	get_tree().quit(1 if failed > 0 else 0)
