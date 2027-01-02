# The mercenaries (docs/11_mercenaries.md) with the real combat.gd, hero.gd and the game's records, on a made-up ground: no window, no world.
#   timeout 400 Godot --headless --path <repo> res://viewer/checks/check_mercenaries.tscn -- <game dir> <definitions.json> [list]
# `list`: also what each skill did to three foes in ten seconds. NOT CHECKED here: how it looks, the Den's people, the worker's turn.
extends "res://viewer/checks/check_hero_moves.gd"

const Mercenaries = preload("res://viewer/mercenaries.gd")
const Records = preload("res://viewer/mercenary_records.gd")
const Conditions = preload("res://viewer/quest_conditions.gd")
const PowerLines = preload("res://viewer/power_lines.gd")
const Base = preload("res://viewer/checks/check_summons.gd")
const HeroEffects = preload("res://viewer/hero_effects.gd")
const HeroResource = preload("res://viewer/hero_resource.gd")

var c
var m
var foe := 0
var placed := 0


func _place(items: Array, done: Callable) -> bool:
	var out := []
	for e in items:
		placed += 1
		var clips := ["idle", "walk", "run", "death"]
		var a: Dictionary = arena.add(int(e.actor), e.position, clips)
		a["team"] = e.team
		out.append({"node": a.node})
	done.call(out)
	return true


func _foe(at: Vector3, life := 1e9) -> Dictionary:
	var a: Dictionary = arena.add(foe, at, ["idle", "walk", "run", "attack", "death"])
	a.life_max = life
	a.life = life
	c._fighters_of = null
	c._fight(a).state = "chase"
	return a


func _clear_field() -> void:
	m.clear()
	for a in arena.actors.duplicate():
		arena.take_out(a)
	c._fighters_of = null
	c.powers.end_all(c.stats, "skill:")
	m._cool_help = 0.0
	hero.life = hero.life_max


const STEP := 1.0 / 20.0
var _own_time := 0
var _looks := []
var _spent := [0, 0]      # us in the fight, ticks
func _go(seconds: float, stay := []) -> void:
	var t := 0.0
	while t < seconds:
		for s in stay:
			if is_instance_valid(s[0].get("node")) and not s[0].get("dead", false):
				c._fight(s[0]).state = "chase"
				s[0].node.position = s[1]
		var t0 := Time.get_ticks_usec()
		c.tick(STEP)
		var t1 := Time.get_ticks_usec()
		m._in = 0.0
		m.tick(c, 0.001)
		_own_time += Time.get_ticks_usec() - t1
		_looks.append(Time.get_ticks_usec() - t1)
		_spent[0] += Time.get_ticks_usec() - t0
		_spent[1] += 1
		arena.go(STEP)
		t += STEP


func _ready() -> void:
	for r in [["fight.godmode", 0], ["fight.states", true], ["mercenaries.on", true], ["mercenaries.need_quests", true], ["mercenaries.auto_points", true]]:
		Rules.for_now(r[0], r[1])
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("cannot open")
		get_tree().quit(2)
		return
	_say(PowerLines.path(s, "enUS") != "", "the descriptions are read")
	c = Combat.new(s)
	for e in s.toc_entries(1):
		if String(e.name).to_lower() == "fallen_shaman":
			foe = int(e.id)
	arena = Base.Field.new()
	arena.stats = c.stats
	add_child(arena)
	hero = Hero.new()
	add_child(hero)
	hero.set_process(false)
	hero.setup(Ground.new(), Node3D.new(), {}, Vector3.ZERO, null, Transform3D.IDENTITY)
	hero.ambient = arena
	hero.combat = c
	hero.level = 60
	hero.life_max = 10000.0
	hero.life = 10000.0
	c.attach(arena, hero)
	c.casts.place = _place
	c.know(foe)
	c.rng.seed = 7
	var t0 := Time.get_ticks_msec()
	var book := Records.read(s)
	Records.understand(s, c.stats, book)
	print("check: the book is read in %d ms" % (Time.get_ticks_msec() - t0))
	_checks(s, book, args.has("list"))
	m.clear()
	print("check: %s" % ("all right" if failed == 0 else "%d FAILED" % failed))
	get_tree().quit(1 if failed > 0 else 0)


func _near(got: float, want: float, text: String) -> void:
	_say(absf(got - want) < 0.002, "%s: %.3f (%.3f)" % [text, got, want])


func _checks(s, book: Dictionary, list: bool) -> void:
	var classes: Array = book.classes
	_say(classes.size() == 4 and classes.all(func(k): return k.skills.size() == 6 and k.basics.size() == 2), "4 classes, 6 skills each, 2 of them core with a basic attack")
	var left := 0
	var n := 0
	for k in classes:
		for p in k.talents:
			n += 1
			left += int(not (k.talents[p].left as Array).is_empty())
			if list and not (k.talents[p].left as Array).is_empty():
				print("  not counted of %s: %s" % [k.talents[p].name, k.talents[p].left])
	_say(n > 30 and left <= 1, "%d talents, of %d a part is not counted" % [n, left])
	_say(book.opportunities.size() == 9 and book.tags.has("core") and book.tags.has("ultimate"), "9 opportunities, the skill tags")

	# who may be hired
	m = Mercenaries.new()
	var came := {}
	m.done = func(q): return came.has(q)
	m.take(book)
	_say(not m.hire(0) and range(4).all(func(i): return not m.open(i)), "nobody before his quest")
	came[int(classes[0].quest)] = true
	_say(m.open(0) and not m.open(1) and m.hire(0), "%s after quest %d" % [classes[0].name, classes[0].quest])
	for k in classes:
		came[int(k.quest)] = true
	_say(not m.enlist(0) and m.enlist(1) and m.hire(1) and int(m.helper.index) == -1, "never one man as both")

	# rapport and points
	m.hire(0)
	m.enlist(1)
	_say(m.level(0) == 0 and m.points_left(0) == 0, "no rapport: rank 0, no point")
	m.join(c)
	m.earns(c, 1000000)
	var a0: int = m.rapport(0)
	var a1: int = m.rapport(1)
	_say(a0 > 0 and absi(a1 * 2 - a0) <= 2, "1000000 experience at level 60: %d rapport, %d the reinforcement's" % [a0, a1])
	var paid := {}
	m.pays = func(cur, amount): paid[cur] = int(paid.get(cur, 0)) + amount
	for i in 4:
		m.gains(i, 1e7)
	_say(m.level(0) == int(book.most) and m.trees[0].points_total() == Records.points(classes[0], 10) and not paid.is_empty(), "at the end rank %d, %d points, paid %s" % [m.level(0), m.trees[0].points_total(), paid])
	_say(range(4).all(func(i): return m.points_left(i) == 0 and m.core_of(i) > 0), "the points are spent, each has a core skill: %s" % [range(4).map(func(i): return classes[i].skills[m.core_of(i)].name)])
	# another core skill gives the points back
	var had: int = m.core_of(0)
	var other := 0
	for id in m.trees[0].nodes:
		var p := int((id.reward as Dictionary).get("power", -1))
		if classes[0].skills.has(p) and classes[0].skills[p].core and p != had:
			other = int(id.id)
	var spent: int = m.trees[0].points_spent()
	_say(m.choose(0, other) and m.core_of(0) != had and m.trees[0].points_spent() == 1, "another core skill: %s; %d points were spent, 1 is" % [classes[0].skills[m.core_of(0)].name, spent])
	m.give_all_back(0)
	_say(m.trees[0].points_spent() == 0 and m.points_left(0) == m.trees[0].points_total(), "all points given back, and not spent for him again")
	m.choose(0, other)

	# the save
	var kept = JSON.parse_string(JSON.stringify(m.to_save()))
	var again := Mercenaries.new()
	again.done = m.done
	again.from_save(kept)
	again.take(book)
	_say(again.hired == m.hired and str(again.helper) == str(m.helper) and range(4).all(func(i): return again.rapport(i) == m.rapport(i) and again.core_of(i) == m.core_of(i) and again.trees[i].points_spent() == m.trees[i].points_spent()), "the save gives all back")
	again = null
	m._init()

	# the game's conditions
	var f := {"mercenaries": Mercenaries.facts()}
	var ask := func(type: String, who: int, more := {}): return Conditions._node({"__type": type + "Subcondition", "eMercenaryClass": who, "eComparisonOp": 0, "bNegate": 0}.merged(more, true), f)
	_say(ask.call("PlayerMercenaryClassIsEquipped", 0) == true and ask.call("PlayerMercenaryClassIsEquipped", 1) == false and ask.call("PlayerMercenaryClassIsEquipped", 1, {"bIsReinforcement": 1}) == true \
		and ask.call("PlayerMercenaryClassUnlocked", 3) == true, "the conditions know who is hired, who helps and who has come")

	m.hire(-1)
	m.enlist(-1)
	_clear_field()
	var still := [_foe(Vector3(5, 0, 0)), _foe(Vector3(5, 1.5, 0)), _foe(Vector3(6, -1, 0))].map(func(a): return [a, (a.node as Node3D).position])
	_spent = [0, 0]
	_go(5.0, still)
	print("check: a tick of the fight takes %.2f ms without them" % (_spent[0] / 1000.0 / maxi(1, _spent[1])))
	_spent = [0, 0]
	_fights(classes, list)
	_talents(book, classes)
	_helper(book, classes)


func _with(i: int, powers: Array) -> void:
	m.hire(-1)
	m.enlist(-1)
	_clear_field()
	m.give_all_back(i)
	for n in 40:
		for id in m.trees[i].nodes:
			if powers.has(int((id.reward as Dictionary).get("power", -1))) and not m.trees[i].ranks.has(int(id.id)):
				m.choose(i, int(id.id))
	m.hire(i)


# Each skill of each does something to three foes near the hero.
func _fights(classes: Array, list: bool) -> void:
	var idle := []
	for i in 4:
		for p in classes[i].skills:
			_with(i, [])
			m.hire(-1)
			_clear_field()
			hero.position = Vector3(0.25, 0.25, 0)
			hero.life = 5000.0
			var foes := [_foe(Vector3(3, 0, 0)), _foe(Vector3(5, 1.5, 0)), _foe(Vector3(6, -1, 0))]
			var b: Dictionary = m._body(i, "hired")
			b.skills = [p]
			b.weapon = int(classes[i].skills[p].weapon)
			b.talents = []
			m.hired = i
			m.bodies = [b]
			var hurt := 0.0
			var states := {}
			var stay := foes.map(func(a): return [a, (a.node as Node3D).position])
			for n in 20:
				_go(0.5, stay)
				for a in foes:
					states.merge((a.get("states", {}) as Dictionary).get("kinds", {}))
			for a in foes:
				hurt += 1e9 - float(a.life)
			if list:
				print("  %s, %s: %.0f damage in 10 s, states %s, hero %.0f" % [classes[i].name, classes[i].skills[p].name, hurt, states.keys(), hero.life])
			if hurt <= 0.0 or not b.cool.has(p):
				idle.append(classes[i].skills[p].name)
	print("check: a tick of the fight takes %.2f ms, a look at all he does %.3f ms" % [_spent[0] / 1000.0 / maxi(1, _spent[1]), _own_time / 1000.0 / maxi(1, _spent[1])])
	_looks.sort()
	print("check: half of the looks under %.3f ms, nine of ten under %.3f, the longest %.1f" % [_looks[_looks.size() / 2] / 1000.0, _looks[_looks.size() * 9 / 10] / 1000.0, _looks[-1] / 1000.0])
	_say(idle.is_empty(), "each of the 24 skills is used and its owner hurts the foes %s" % [idle])

	# he goes with the hero, falls and rises
	_with(0, [])
	hero.position = Vector3(0.25, 0.25, 0)
	_go(0.5)
	var there: Array = m.shown()
	_say(there.size() == 1 and there[0].state == "out" and placed > 0 and float(there[0].life_max) > 0.0, "the hired one is there, life %.0f" % (there[0].life_max if not there.is_empty() else 0.0))
	hero.position = Vector3(20.25, 0.25, 0)
	_go(8.0)
	_say((there[0].a.node as Node3D).position.distance_to(hero.position) < 6.0, "he keeps up: %.1f m from the hero" % (there[0].a.node as Node3D).position.distance_to(hero.position))
	var bad := _foe(hero.position + Vector3(3, 0, 0))
	bad["struck_ally_with"] = c.monster(foe).attacks[0]
	var n := 0
	while m.shown()[0].life > 0.0 and n < 1000:
		m._struck(m.bodies[0].a, bad, weakref(c))
		n += 1
	arena.take_out(bad)
	c._fighters_of = null
	_say(n > 0 and n < 1000 and m.bodies[0].down > 0.0, "%d blows and he falls" % n)
	_go(Rules.num("mercenaries.down", 10.0) + 0.5)
	_say(m.bodies[0].down <= 0.0 and m.bodies[0].life == m.bodies[0].life_max, "and rises")


func _rule(classes: Array, kind: String, test := Callable()) -> Array:
	for i in classes.size():
		for p in classes[i].talents:
			for r in classes[i].talents[p].rules:
				if r.kind == kind and (not test.is_valid() or test.call(r)):
					return [i, p, r]
	return []


func _talents(book: Dictionary, classes: Array) -> void:
	# what a talent gives the hero stands while he is hired
	var t := _rule(classes, "hero")
	_with(t[0], [])
	var all: Array = classes[t[0]].talents.keys()
	var keep: Array = m.talents_of(t[0])
	if not keep.has(t[1]):      # (its place in the tree asks for others first: laid on him outright)
		m.trees[t[0]].ranks[int(m.trees[t[0]].nodes.filter(func(o): return int((o.reward as Dictionary).get("power", -1)) == t[1])[0].id)] = 1
	_go(0.5)
	_say(c.powers.runs("skill:merc:%d" % t[1]), "%s: %s for the hero" % [classes[t[0]].talents[t[1]].name, (t[2].lines as Array).map(func(l): return "%s %s" % [l.what, l.v])])
	m.hire(-1)
	_say(not c.powers.runs("skill:merc:%d" % t[1]), "and gone with him (%d talents in his kit)" % all.size())

	# the iconic skill that keeps a great blow off, and its wait
	for i in 4:
		if (classes[i].own.rules as Array).any(func(r): return r.kind == "saves"):
			_with(i, [])
			_foe(hero.position + Vector3(2, 0, 0))
			_go(0.5)
			hero.life = 4000.0
			m._wait_own = 0.0      # (that foe may have struck already)
			var small: bool = m.saves(c, {}, 1.0)
			var big: bool = m.saves(c, {}, 3999.0)
			var twice: bool = m.saves(c, {}, 3999.0)
			_say(not small and big and not twice and m._wait_own > 0.0, "%s: %s keeps a great blow off, once in %.0f s" % [classes[i].name, classes[i].own.name, m._wait_own])
		if (classes[i].own.rules as Array).any(func(r): return r.kind == "stacks"):
			_with(i, [])
			_go(0.5)
			for n in 60:
				m._fell({"rarity": 0, "fight": {}}, weakref(c))
			_say(c.powers.runs("skill:merc:stacks"), "%s: %s after 60 kills" % [classes[i].name, classes[i].own.name])
			_go(30.0)
			_say(not c.powers.runs("skill:merc:stacks"), "and over in time")
		if (classes[i].own.rules as Array).any(func(r): return r.kind == "form"):
			_with(i, [])
			var x := _foe(hero.position + Vector3(4, 0, 0))
			_go(1.0, [[x, x.node.position]])
			_say(m._form > 0.0, "%s: %s for %.0f s" % [classes[i].name, classes[i].own.name, m._form])
		if (classes[i].own.rules as Array).any(func(r): return r.kind == "marks"):
			_with(i, [])
			var x := _foe(hero.position + Vector3(4, 0, 0))
			_go(1.0, [[x, x.node.position]])
			var wait: float = m._wait_own
			m._fell(x, weakref(c))
			_say(wait > 0.0 and m._wait_own < wait, "%s: %s marks a foe; it falls: %.0f s to the next in place of %.0f" % [classes[i].name, classes[i].own.name, m._wait_own, wait])
	_moves(classes)
	# a taunted foe turns to him
	var tl := []
	for i in 4:
		for p in classes[i].skills:
			if (classes[i].skills[p].does.lays as Array).any(func(l): return int(l.get("cc", -1)) == BodyStates.TAUNT):
				tl = [i, p]
	if not tl.is_empty():
		_with(tl[0], [])
		var x := _foe(hero.position + Vector3(4, 0, 0))
		_go(0.5, [[x, x.node.position]])
		m._lay(c, m.bodies[0], x, [{"cc": BodyStates.TAUNT, "seconds": 3.0}], tl[1])
		c._fight(x).state = "chase"      # (not in the middle of a blow)
		_say(BodyStates.taunted(x) and is_same(c._foe_of(x, c._fight(x), hero.position, true, DT), m.bodies[0].a), "%s taunts: the foe goes for him" % classes[tl[0]].name)
		_go(4.0)
		_say(not BodyStates.taunted(x), "for its time only")


# Talents that move foes, free the hero's skills, reach farther or wait for luck.
func _has_it(i: int, p: int) -> void:      # (its place in the tree asks for others first: laid on him outright)
	if not (m.talents_of(i) as Array).has(p):
		m.trees[i].ranks[int(m.trees[i].nodes.filter(func(o): return int((o.reward as Dictionary).get("power", -1)) == p)[0].id)] = 1
	m.bodies[0].talents = m.talents_of(i)


func _off(x: Dictionary, from: Vector3) -> float:
	return Vector2(x.node.position.x - from.x, x.node.position.y - from.y).length()


func _moves(classes: Array) -> void:
	# thrown back by the iconic skill; the next core skills cost nothing
	for what in ["knock", "next"]:
		var t := _rule(classes, "iconic", func(r): return r.has(what))
		if t.is_empty():
			_say(false, "no talent with %s" % what)
			continue
		_with(t[0], [])
		_go(0.5)
		_has_it(t[0], t[1])
		var x := _foe(hero.position + Vector3(2, 0, 0))
		var tags: Array = m._tag("core")
		var use := {"power": 1, "tags": tags, "costs": [{"type": 0, "cost": 40.0, "least": 40.0}]}
		var was: float = HeroResource.cost(c.stats, use, 0).cost
		hero.life = 4000.0
		m._wait_own = 0.0
		m.saves(c, {}, 3999.0)
		if what == "knock":
			for n in 10:
				m.tick(c, 0.05)
			_say(_off(x, hero.position) > 4.0, "%s: a foe 2 m off is thrown to %.1f m" % [classes[t[0]].talents[t[1]].name, _off(x, hero.position)])
			continue
		var free: float = HeroResource.cost(c.stats, use, 0).cost
		var other: float = HeroResource.cost(c.stats, use.merged({"tags": []}, true), 0).cost
		for n in int(t[2].next.n) - 1:
			m._heard("cast", use, {}, weakref(c))
		var still: float = HeroResource.cost(c.stats, use, 0).cost
		m._heard("cast", use, {}, weakref(c))
		var after: float = HeroResource.cost(c.stats, use, 0).cost
		_say(was == 40.0 and free == 0.0 and still == 0.0 and other == 40.0 and after == 40.0, "%s: %d core skills cost %.0f in place of %.0f, then %.0f; another skill %.0f" % [classes[t[0]].talents[t[1]].name, int(t[2].next.n), free, was, after, other])
	# drawn in, wider and farther
	for what in ["pull_every", "size", "farther"]:
		var t := _rule(classes, "more", func(r): return r.has(what))
		if t.is_empty():
			_say(false, "no talent with %s" % what)
			continue
		var p := int(t[2].of[0])
		var got := []
		for on in [false, true]:
			_with(t[0], [])
			_go(0.5)
			var b: Dictionary = m.bodies[0]
			b.skills = []
			b.talents = [t[1]] if on else []
			b.a.node.position = hero.position
			var me: Vector3 = b.a.node.position
			if what == "farther":      # how near he must come
				var x := _foe(me + Vector3(40, 0, 0))
				b.free = 99.0
				var far := 40.0
				while far > 1.0:
					x.node.position = me + Vector3(far, 0, 0)
					if m._strikes(c, b, x, p, me):
						break
					far -= 0.1
				got.append(far)
			else:
				var mid := _foe(me + Vector3(1.5, 0, 0))
				var x := _foe(me + Vector3(1.5 + Rules.num("mercenaries.area", 3.5) * 1.4, 0, 0) if what == "size" else me + Vector3(4.0, 0, 0))
				b.free = 99.0
				m._does(c, b, p, mid)
				for n in 80:
					m.tick(c, 0.05)
				got.append(1e9 - float(x.life) if what == "size" else _off(x, me))
		var ok: bool = got[1] < 3.0 and got[0] > 3.5 if what == "pull_every" else got[0] <= 0.0 and got[1] > 0.0 if what == "size" else absf(got[1] / got[0] - 1.0 - float(t[2].farther)) < 0.2
		_say(ok, "%s, %s: %.1f, without it %.1f" % [classes[t[0]].talents[t[1]].name, what, got[1], got[0]])
	# a potion left, a lucky hit
	var d := _rule(classes, "at", func(r): return r.event == "explodes")
	var l := _rule(classes, "at", func(r): return r.event == "lucky")
	if d.is_empty() or l.is_empty():
		_say(false, "no talent that leaves a potion, or none of lucky hits")
		return
	_with(d[0], [])
	_go(0.5)
	m.bodies[0].talents = [d[1]]
	m.bodies[0].free = 99.0
	var drunk := [0]
	m.potions = func(n): drunk[0] += n; return n
	var x := _foe(hero.position + Vector3(3, 0, 0))
	for n in 200:
		m._does(c, m.bodies[0], int(d[2].of[0]), x)
	_say(drunk[0] > 70 and drunk[0] < 130, "%s: %d potions of 200 (%.0f %%)" % [classes[d[0]].talents[d[1]].name, drunk[0], 100.0 * float(d[2].chance)])
	m._late = []
	_with(l[0], [])
	_go(0.5)
	m.bodies[0].talents = [l[1]]
	m.bodies[0].free = 99.0
	x = _foe(hero.position + Vector3(3, 0, 0))
	var bash := -1
	for e in c.stats.storage.toc_entries(29):
		if String(e.name) == "Barbarian_Bash":
			bash = int(e.id)
	var by_record: float = c.stats._lucky_of(c.stats.power_record(bash), {}, 1)
	_say(by_record > 0.0 and by_record < 1.0, "the chance of Bash, by its record: %.2f" % by_record)
	# (a tenth of a blow's are lucky, so that what makes more of it is seen)
	var use := {"power": bash, "name": "Bash", "tags": [], "damage_type": 0, "lucky": 0.1}
	var luck: float = HeroEffects.chance(c.stats, use)
	_near(luck, 0.1, "bare it is the blow's own")
	var dazed := [0, 0]
	for held in 2:
		for n in 4000:
			x.erase("states")
			if held == 1:
				m._hold(x, int(l[2].of[0]), 5.0)
			HeroEffects.hit(c, x, use, false)
			if (x.get("states", {}) as Dictionary).get("kinds", {}).has(7):
				dazed[held] += 1
	var want := 4000.0 * luck * float(l[2].chance)
	_say(luck > 0.0 and dazed[0] == 0 and absf(dazed[1] - want) < maxf(20.0, want * 0.35), "%s: %d of 4000 hits daze (the skill's %.0f %% of %.0f %%: %.0f), none of a foe he does not hold" % [classes[l[0]].talents[l[1]].name, dazed[1], 100.0 * float(l[2].chance), 100.0 * luck, want])
	x.erase("states")
	for n in 400:
		c.told.emit("hit", use, x)
	_say(not (x.get("states", {}) as Dictionary).get("kinds", {}).has(7), "the same blow told as an event rolls no second time")

	# a greater chance of them against those his skill struck
	var more := []
	for k in classes.size():
		for p in classes[k].talents:
			for r in classes[k].talents[p].rules:
				if r.kind == "foe" and r.what == "lucky":
					more.append([k, p, r])
	_say(more.size() == 2, "%d talents give a greater chance of lucky hits: %s" % [more.size(), more.map(func(o): return "%s %.0f %%, %.0f s" % [classes[o[0]].talents[o[1]].name, 100.0 * float(o[2].v), float(o[2].seconds)])])
	for o in more:
		_with(o[0], [])
		_go(0.5)
		m.bodies[0].talents = [o[1]]
		m.bodies[0].free = 99.0
		x = _foe(hero.position + Vector3(3, 0, 0))
		_near(HeroEffects.chance(c.stats, use, false, c.state_with(x)), 0.1, "%s: a foe not struck" % classes[o[0]].talents[o[1]].name)
		var by := int(o[2].of[0])      # (below 0: the basic attack that goes with a core skill)
		if by < 0:
			m.bodies[0].weapon = int(classes[o[0]].skills[-by].weapon)
		m._does(c, m.bodies[0], maxi(0, by), x)
		_go(1.5)
		_near(HeroEffects.chance(c.stats, use, false, c.state_with(x)), 0.1 * (1.0 + float(o[2].v)), "one struck by %s" % (classes[o[0]].skills[by].name if by > 0 else classes[o[0]].basics[-by].name))
		_go(float(o[2].seconds) + 3.0)
		_near(HeroEffects.chance(c.stats, use, false, c.state_with(x)), 0.1, "after %.0f s it is over" % float(o[2].seconds))


func _helper(book: Dictionary, classes: Array) -> void:
	_go(6.0)      # (should the hero have fallen, he stands again)
	Rules.for_now("fight.godmode", 1)
	_with(0, [])
	var slot := {"power": 777, "name": "a skill", "tags": []}
	hero.skills = [slot, {"power": 778, "name": "another", "tags": []}]
	var i := 2
	var p: int = classes[i].skills.keys()[0]
	_say(m.enlist(i, p, 1), "%s helps with %s: %s" % [classes[i].name, classes[i].skills[p].name, book.opportunities[1].label])
	c.told.emit("cast", hero.skills[1], {})
	_say(m._of_role("helper").is_empty(), "nobody comes without a fight")
	var x := _foe(hero.position + Vector3(4, 0, 0))
	_go(0.3, [[x, x.node.position]])
	c.told.emit("cast", hero.skills[0], {})
	_say(m._of_role("helper").is_empty(), "nor for the skill of another place")
	c.told.emit("cast", hero.skills[1], {})
	_say(not m._of_role("helper").is_empty(), "he comes for that of his own")
	var t := 0.0
	var acted := false
	while not m._of_role("helper").is_empty() and t < 60.0:
		hero.life = hero.life_max      # (that foe strikes him all the while)
		_go(0.1, [[x, x.node.position]])
		acted = acted or m._of_role("helper").get("used", false)
		t += 0.1
	_say(acted and t < 30.0 and arena.actors.all(func(a): return int(a.actor) != int(classes[i].helper)), "uses it and is gone after %.1f s (his record: %.1f s)" % [t, classes[i].skills[p].seconds])
	c.told.emit("cast", hero.skills[1], {})
	_say(m._of_role("helper").is_empty(), "not again before %.0f s" % (m._cool_help - m._now))
	for o in [[7, "the hero injured"], [8, "a control on him"]]:
		m._out_of("helper")
		m._cool_help = 0.0
		m._was_low = false
		m.enlist(i, p, o[0])
		if int(o[0]) == 7:
			hero.life = hero.life_max * 0.2
			_go(0.2, [[x, x.node.position]])
		else:
			c.told.emit("controlled", {}, x)
		_say(not m._of_role("helper").is_empty(), "%s: he comes (%s)" % [o[1], book.opportunities[o[0]].label])
		hero.life = hero.life_max
