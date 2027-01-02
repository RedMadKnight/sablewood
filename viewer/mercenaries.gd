# The mercenaries (docs/11_mercenaries.md): one hired, who goes with the hero and fights, and one enlisted as a reinforcement, who comes at an
# opportunity, uses the skill chosen for him and leaves. Their trees, their rapport and what was chosen are kept in the save ("mercenaries").
#
#   var m := Mercenaries.new(); m.take(book)        book: mercenary_records.gd read() and understand(), made on the worker
#   m.hire(i), m.hire(-1); m.enlist(i, power, opportunity), m.enlist(-1); m.choose(i, node), m.give_back(i, node), m.give_all_back(i)
#   m.level(i), m.points_left(i), m.open(i), m.facts() (for the game's conditions), m.shown() (for panels and checks)
#   m.join(combat): the fight of the world in play; combat.gd calls tick, earns and saves
#
# From the game: everything mercenary_records.gd and mercenary_words.gd name: who, with what, how much, how long, how often.
# HYPOTHESIS: a blow of his is his skill's share of the hero's own blow (his weapon, his attributes) times LevelScaling.flMercDamageCoefficient of the
#   hero's level times MercenaryLevelScaling.flDamageScalar of his own: the first falls from 1.2 to 0.14 as the hero's things grow. His life is that part
#   flHPScalar of the hero's, and he suffers flDamageReduction less. His rapport grows by flMercXPScalar of all experience, and by the kill scalar of an
#   elite's or a boss's rank besides. A reinforcement uses the skill alone, without talents, and waits that skill's own cooldown; any of the six skills may
#   be chosen. The parts that shorten the iconic skill's wait add up. A foe a text calls affected is so while what the skill laid on it lasts.
# OURS, each a rule (mercenaries.*): how wide a skill reaches, how far a foe is thrown back or drawn in, the beat of blows whose time is not told, how many bolts a "burst" has, his pace where his
#   record has none to use, when one who fell rises, how his life comes back, that points are spent for the player until he chooses himself, that speaking
#   to a mercenary in the Den hires or enlists him where the window of them (ui_mercenary.gd) cannot be opened.
# NOT COUNTED: see mercenary_words.gd; the demon's body and its powers; the trait to reveal.
extends "res://viewer/summons.gd"

const Records = preload("res://viewer/mercenary_records.gd")
const Barter = preload("res://viewer/mercenary_barter.gd")
const QuestLedger = preload("res://viewer/quest_ledger.gd")
const SkillsScript = preload("res://viewer/skills.gd")
const States = preload("res://viewer/states.gd")
const Stagger = preload("res://viewer/stagger.gd")
const HELD := "merc_held"      # on a foe: power -> till when (s of `_now`) what that skill laid on it lasts

# His tree: the points come from his rapport.
class RankTree extends SkillsScript:
	var given := 0
	func points_total() -> int:
		return given

signal changed
signal ranked(index: int, rank: int)

static var _here: WeakRef = null

var book := {}
var hired := -1
var helper := {"index": -1, "power": -1, "opportunity": -1}
var trees := []             # index -> RankTree
var renown := {"renown": []}      # as quest_ledger.gd keeps a hero's
var picked := {}            # index -> true: the player chose himself
var chosen := {}            # index -> [power, opportunity] of him as a reinforcement (kept by class, as the save of the game does)
var done := Callable()      # quest -> whether it is done; none: all have come
var reads := Callable()     # (work, done) -> bool: the worker (Game.run)
var model := Callable()     # the worker: (appearance, look) -> [glb, scene]
var pays := Callable()      # (currency, amount)
var potions := Callable()   # (n) -> how many found room
var bodies := []            # who is out: see _body()
var seen := {}              # index -> the rank of his the player has looked at (the mark of what is new)
var _c: WeakRef = null
var _saved := {}
var _owed := {}             # index -> what is no whole point yet
var _rank_killed := -1
var _now := 0.0
var _zones := []
var _gaps := {}             # a rule's key -> when it may come again
var _wait_own := 0.0        # s till his iconic skill
var _form := 0.0            # s the demon stays
var _massacre := [0, 0.0]   # stacks, s left
var _next_core := {}        # "your next N Core Skills"
var _was_low := false
var _in := 0.0
var _busy := false
var _looks := {}            # what was read: key -> looks()


func _init() -> void:
	_here = weakref(self)


## For the conditions of the game (quest_conditions.gd): {"hired", "helper", "open": [classes]}, {} where no mercenaries are kept.
static func facts() -> Dictionary:
	var m = _here.get_ref() if _here != null else null
	if m == null or m.book.is_empty():
		return {}
	return {"hired": m.hired, "helper": int(m.helper.index), "open": range(m.trees.size()).filter(func(i): return m.open(i))}


func take(p_book: Dictionary) -> void:
	book = p_book
	trees = []
	for c in book.get("classes", []):
		var t := RankTree.new()
		t.level = 1000      # (his nodes ask for 2 at most, and his points for his rapport)
		t.set_tree(c.tree)
		trees.append(t)
	if not _saved.is_empty():
		_restore(_saved)
		_saved = {}
	_points()
	changed.emit()


func class_at(i: int) -> Dictionary:
	return book.classes[i] if i >= 0 and i < trees.size() else {}


## Whether he may be hired: the quest that brings him is done.
func open(i: int) -> bool:
	var c := class_at(i)
	return not c.is_empty() and (not Rules.flag("mercenaries.need_quests", true) or not done.is_valid() or bool(done.call(int(c.quest))))


# ---- rapport, points, trees ------------------------------------------------------------------------------------------
func level(i: int) -> int:
	var c := class_at(i)
	return mini(int(book.most), QuestLedger.reputation_level(renown, int(c.reputation), c.record)) if not c.is_empty() else 0


func rapport(i: int) -> int:
	return QuestLedger.reputation_points(renown, int(class_at(i).get("reputation", -1)))


func points_left(i: int) -> int:
	return trees[i].points_left() if i >= 0 and i < trees.size() else 0


## What of his is new, for the window's marks: "skills" a point he can spend, "help" a reinforcement who was never told what to do, "ranks"
## a rank reached and not looked at yet. HYPOTHESIS: what each mark of the dialog stands for; no record says it.
func news(i: int) -> Dictionary:
	if not open(i):
		return {"skills": false, "help": false, "ranks": false}
	var t = trees[i]
	return {"skills": t.points_left() > 0 and t.nodes.any(func(n): return int(n.root) == 0 and t.can_buy(int(n.id)) == ""),
		"help": int(helper.index) == i and (int(helper.power) <= 0 or int(helper.opportunity) < 0),
		"ranks": level(i) > int(seen.get(i, 0))}


## The hero earns experience (combat.gd gain): those with him gain rapport.
func earns(c, amount: int) -> void:
	var rank := _rank_killed
	_rank_killed = -1
	if book.is_empty() or hired < 0 and int(helper.index) < 0:
		return
	var row: Dictionary = (book.hero as Dictionary).get(int(c.hero.level), {})
	var k := float(row.get("xp", 0.0))
	if rank == c.stats.RANK_BOSS:
		k += float(row.get("boss", 0.0))
	elif rank >= 0:
		k += float(row.get("elite" if c.stats.fight_state(0.0, rank, 1.0, 1.0).elite else "normal", 0.0))
	if hired >= 0:
		gains(hired, amount * k)
	if int(helper.index) >= 0:      # "Rapport earned with your Reinforcement is reduced by 50% while a Hired Mercenary is active"
		gains(int(helper.index), amount * k * (Rules.num("mercenaries.helper_rapport", 0.5) if hired >= 0 else 1.0))


func gains(i: int, points: float) -> void:
	_owed[i] = float(_owed.get(i, 0.0)) + points
	var whole := int(_owed[i])
	if whole < 1:
		return
	_owed[i] -= whole
	var c := class_at(i)
	var before := level(i)
	var again := Records.repeats(c)
	var had := rapport(i)
	QuestLedger.add_reputation(renown, int(c.reputation), whole, c.record)
	if int(again.every) > 0:
		for n in maxi(0, rapport(i) - int(again.from)) / int(again.every) - maxi(0, had - int(again.from)) / int(again.every):
			print("mercenaries: %s gives %s, as each %d points after the last rank" % [c.name, again.money, int(again.every)])
			for m in again.money:
				if pays.is_valid():
					pays.call(int(m), int(again.money[m]))
	for l in range(before + 1, level(i) + 1):
		QuestLedger.claim_reputation(renown, int(c.reputation), l, c.record)
		var money := Records.money(c, l)
		for m in money:
			if pays.is_valid():
				pays.call(int(m), int(money[m]))
		print("mercenaries: %s has rank %d, %d points for his tree%s" % [c.name, l, Records.points(c, l), ", gives %s" % money if not money.is_empty() else ""])
		ranked.emit(i, l)
	if level(i) != before:
		_points()
		changed.emit()


func _points() -> void:
	for i in trees.size():
		trees[i].given = Records.points(class_at(i), level(i))
		if Rules.flag("mercenaries.auto_points", true) and not picked.has(i):
			_spend(i)


# OURS: the first node that can be had, in the order of the kit, with the skills of the weapon he first holds before others.
func _spend(i: int) -> void:
	var c := class_at(i)
	while trees[i].points_left() > 0:
		var best := 0
		for n in trees[i].nodes:
			if trees[i].can_buy(int(n.id)) != "":
				continue
			var power := int(n.reward.power)
			if best == 0 or c.skills.has(power) and int(c.skills[power].weapon) == int(c.shown) and int(n.reward.type) == 0:
				best = int(n.id)
				if c.skills.has(power) and int(c.skills[power].weapon) == int(c.shown):
					break
		if best == 0 or not trees[i].buy(best):
			return


## A point into node `node` of his tree. Another core skill than the one he has: all his points come back first ("To change ...'s Base Skill, all
## skill points will be refunded"). True when done.
func choose(i: int, node: int) -> bool:
	var t: RankTree = trees[i] if i >= 0 and i < trees.size() else null
	if t == null:
		return false
	var n := t.node(node)
	var power := int((n.get("reward", {}) as Dictionary).get("power", -1))
	var other := t.exclusive_with(node)
	var before := t.ranks.duplicate()
	if other != 0 and (class_at(i).skills as Dictionary).get(power, {}).get("core", false):
		t.refund_all()
	if not t.buy(node, true):
		t.ranks = before
		return false
	_picked(i)
	return true


func give_back(i: int, node: int) -> bool:
	if i < 0 or i >= trees.size() or not trees[i].refund(node):
		return false
	_picked(i)
	return true


func give_all_back(i: int) -> void:
	if i >= 0 and i < trees.size():
		trees[i].refund_all()
		_picked(i)


func _picked(i: int) -> void:
	picked[i] = true
	_afresh(i)
	changed.emit()


## His skills in use: [core or -1, the others].
func skills_of(i: int) -> Array:
	var out: Array = trees[i].learned_powers()
	if not out.any(func(p): return (class_at(i).skills as Dictionary).get(p, {}).get("core", false)):
		for p in trees[i].granted_powers:      # (arDefaultSkillLoadout: the cursed child's)
			if (class_at(i).skills as Dictionary).has(p) and not out.has(p):
				out.push_front(p)
	return out.filter(func(p): return (class_at(i).skills as Dictionary).has(p))


func core_of(i: int) -> int:
	for p in skills_of(i):
		if class_at(i).skills[p].core:
			return p
	return -1


func weapon_of(i: int, power := -1) -> int:
	var c := class_at(i)
	var p := power if power > 0 else core_of(i)
	return int(c.skills[p].weapon) if c.skills.has(p) else int(c.shown)


# The core skill whose basic attack goes with a weapon.
func _core_of_weapon(i: int, w: int) -> int:
	for p in class_at(i).basics:
		if int(class_at(i).skills[p].weapon) == w:
			return p
	return -1


func talents_of(i: int) -> Array:
	var out := []
	for id in trees[i].ranks:
		var power := int((trees[i].node(int(id)).get("reward", {}) as Dictionary).get("power", -1))
		if class_at(i).talents.has(power):
			out.append(power)
	return out


# ---- hiring ----------------------------------------------------------------------------------------------------------
func hire(i: int) -> bool:
	if i >= 0 and (class_at(i).is_empty() or not open(i)):
		return false
	_out_of("hired")
	hired = i
	if i >= 0 and int(helper.index) == i:      # "Your hired mercenary and your reinforcement must be different characters"
		enlist(-1)
	_form = 0.0
	_massacre = [0, 0.0]
	_wait_own = 0.0
	print("mercenaries: %s is hired" % class_at(i).name if i >= 0 else "mercenaries: nobody is hired")
	changed.emit()
	return true


## `power`: one of his six skills (-1: the last one chosen, else his first); `opportunity`: its place among the globals' nine (-1: the last one
## chosen, else whenever the hero casts).
func enlist(i: int, power := -1, opportunity := -1) -> bool:
	if i >= 0 and (class_at(i).is_empty() or not open(i) or i == hired or power > 0 and not class_at(i).skills.has(power) or opportunity >= (book.opportunities as Array).size()):
		return false
	_out_of("helper")
	if i < 0:
		helper = {"index": -1, "power": -1, "opportunity": -1}
	else:
		var last: Array = chosen.get(i, [-1, -1])
		power = power if power > 0 else int(last[0]) if class_at(i).skills.has(int(last[0])) else int(class_at(i).skills.keys()[0])
		opportunity = opportunity if opportunity >= 0 else int(last[1])
		if opportunity < 0:
			for n in book.opportunities.size():
				if String(book.opportunities[n].label).contains("Available"):
					opportunity = n
		helper = {"index": i, "power": power, "opportunity": opportunity}
		chosen[i] = [power, opportunity]
		print("mercenaries: %s comes as a reinforcement with %s: %s" % [class_at(i).name, class_at(i).skills[power].name, book.opportunities[opportunity].label])
	changed.emit()
	return true


## The hero speaks to him in the Den (OURS, in place of the panel): hired, then a reinforcement, then neither.
func asked(i: int) -> void:
	if not Rules.flag("mercenaries.by_person", true) or not open(i):
		return
	if hired == i:
		hire(-1)
		enlist(i)
	elif int(helper.index) == i:
		enlist(-1)
	else:
		hire(i)


# ---- the save --------------------------------------------------------------------------------------------------------
var given := {}      # index -> the ranks whose thing (a cache) he has given

## The things of the ranks reached that were not handed over yet: [[index, rank, item SNO], ...]. Also those of an older save, which has none of them.
func owed_things() -> Array:
	var out := []
	for i in trees.size():
		for e in Records.things(class_at(i), level(i)):
			if not (given.get(i, []) as Array).has(int(e[0])):
				out.append([i, int(e[0]), int(e[1])])
	return out


func hand_over(i: int, rank: int) -> void:
	(given.get_or_add(i, []) as Array).append(rank)


## Whether a rank reached gives the tracked reward (TR_Merc_<class>_Bartering_Upgrade_..: PlayerTrackedRewardSubcondition asks for it).
func tracked(reward: int) -> bool:
	return Barter.upgrades(self).any(func(u): return int(u.tracked) == reward)


func to_save() -> Dictionary:
	if book.is_empty():
		return _saved
	var all := []
	for i in trees.size():
		var nodes := []
		for id in trees[i].ranks:
			nodes.append({"node": int(id), "rank": int(trees[i].ranks[id])})
		all.append({"class": int(class_at(i).sno), "nodes": nodes, "picked": picked.has(i), "reinforcement": chosen.get(i, []), "owed": float(_owed.get(i, 0.0)), "given": given.get(i, []), "seen": int(seen.get(i, 0))})
	return {"classes": all, "renown": renown.renown, "hired": int(class_at(hired).get("sno", -1)), "helper": int(class_at(int(helper.index)).get("sno", -1))}


func from_save(d: Dictionary) -> void:
	_saved = d
	if not book.is_empty():
		_restore(d)
		_saved = {}
		_points()


func _restore(d: Dictionary) -> void:
	renown = {"renown": d.get("renown", []) if d.get("renown") is Array else []}
	hired = -1
	helper = {"index": -1, "power": -1, "opportunity": -1}
	given = {}
	seen = {}
	for e in d.get("classes", []):
		for i in trees.size():
			if not (e is Dictionary) or int(e.get("class", -1)) != int(class_at(i).sno):
				continue
			trees[i].ranks = {}
			given[i] = (e.given as Array).map(func(r): return int(r)) if e.get("given") is Array else []
			seen[i] = int(e.get("seen", 0))
			for n in e.get("nodes", []):
				if not trees[i].node(int(n.node)).is_empty():
					trees[i].ranks[int(n.node)] = int(n.rank)
			if e.get("picked", false):
				picked[i] = true
			if (e.get("reinforcement", []) as Array).size() == 2:
				chosen[i] = [int(e.reinforcement[0]), int(e.reinforcement[1])]
			_owed[i] = float(e.get("owed", 0.0))
	for i in trees.size():
		if int(class_at(i).sno) == int(d.get("hired", -1)):
			hired = i
	for i in trees.size():
		if int(class_at(i).sno) == int(d.get("helper", -1)) and i != hired and chosen.has(i) and class_at(i).skills.has(int(chosen[i][0])) and int(chosen[i][1]) < book.opportunities.size():
			helper = {"index": i, "power": int(chosen[i][0]), "opportunity": int(chosen[i][1])}


# ---- in the world ----------------------------------------------------------------------------------------------------
func join(c) -> void:
	if c == null or is_same(c.mercenaries, self) and _c != null and is_same(_c.get_ref(), c):
		return
	c.mercenaries = self
	_c = weakref(c)
	bodies = []
	_zones = []
	_late = []
	_busy = false
	if not c.told.is_connected(_heard):
		c.told.connect(_heard.bind(weakref(c)))
		c.killed.connect(_fell.bind(weakref(c)))
		c.ally_struck.connect(_struck.bind(weakref(c)))


## Those out now: [{index, role, state, life, life_max, left, a}].
func shown() -> Array:
	return bodies.map(func(b): return {"index": b.index, "role": b.role, "state": b.state, "life": b.life, "life_max": b.life_max, "left": b.left, "cool": b.cool, "a": b.a})


func clear() -> void:
	for b in bodies:
		_gone(b)
	bodies = []
	_zones = []
	_late = []
	_shoved = []


func _body(i: int, role: String) -> Dictionary:
	var of := [int(helper.power)] if role == "helper" else skills_of(i)
	return {"index": i, "role": role, "actor": int(class_at(i).helper if role == "helper" else class_at(i).actor), "a": null, "state": "wanted", "skills": of,
		"weapon": weapon_of(i, int(helper.power) if role == "helper" else -1), "talents": [] if role == "helper" else talents_of(i), "cool": {}, "free": 0.0, "way": 0.0, "lost": 0.0,
		"life": 0.0, "life_max": 0.0, "down": 0.0, "left": INF, "self": [], "swings": 0, "foe": {}, "at": null, "begun": false, "drawn": false}


func _of_role(role: String) -> Dictionary:
	for b in bodies:
		if b.role == role:
			return b
	return {}


func _out_of(role: String) -> void:
	var b := _of_role(role)
	if not b.is_empty():
		_gone(b)
		bodies.erase(b)
	if role == "hired":
		_lines_end()


func _gone(b: Dictionary) -> void:
	b.state = "gone"
	if b.a != null and is_instance_valid(b.a.get("node")) and is_instance_valid(_ambient):
		_ambient.take_out(b.a)
	b.a = null


# His choice changed: he is armed anew where he stands.
func _afresh(i: int) -> void:
	var b := _of_role("hired")
	if b.is_empty() or int(b.index) != i:
		return
	var at = (b.a.node as Node3D).position if b.a != null and is_instance_valid(b.a.get("node")) else null
	_out_of("hired")
	var n := _body(i, "hired")
	n.at = at
	n.cool = b.cool
	bodies.append(n)


func _lines_end() -> void:
	var c = _c.get_ref() if _c != null else null
	if c != null:
		c.powers.end_all(c.stats, "skill:merc:")


func tick(c, dt: float) -> void:
	if not Rules.flag("mercenaries.on", true) or book.is_empty() or c.hero == null or c.ambient == null:
		return
	if _c == null or not is_same(_c.get_ref(), c):
		join(c)
	_ambient = c.ambient
	_now += dt
	var due := _late.filter(func(w): return float(w.left) <= dt)
	_late = _late.filter(func(w): return float(w.left) > dt)
	for w in _late:
		w.left -= dt
	for w in due:
		w.do.call()
	if not _shoved.is_empty():
		_shoves(dt)
	_in -= dt
	if _in > 0.0:
		return
	var step := TURN - _in
	_in = TURN
	if hired >= 0 and _of_role("hired").is_empty():
		bodies.append(_body(hired, "hired"))
	var hero_up: bool = float(c.hero.life) > 0.0 if "life" in c.hero and float(c.hero.life_max) > 0.0 else true
	var low: bool = hero_up and "life" in c.hero and float(c.hero.life_max) > 0.0 and float(c.hero.life) < Rules.num("fight.low_health", 0.35) * float(c.hero.life_max)
	if low and not _was_low:
		_opportunity(c, "Health_Low", {})
	_was_low = low
	var foes := _foes(c)
	_ground(c, step, foes)
	for b in bodies.duplicate():
		for p in b.cool:
			b.cool[p] = maxf(0.0, float(b.cool[p]) - step)
		for l in b.self:
			l.left -= step
		b.self = b.self.filter(func(l): return float(l.left) > 0.0)
		if b.state == "out":
			_acts(c, b, foes, step)
	_own(c, step, foes)
	if hero_up:
		_come(c)


# ---- coming out ------------------------------------------------------------------------------------------------------
func _needs(b: Dictionary) -> Array:
	var c := class_at(b.index)
	var out: Array = b.skills.duplicate()
	if b.role == "helper":
		return out + [int(c.weapons[b.weapon].intro), int(c.weapons[b.weapon].outro)]
	var core := _core_of_weapon(b.index, b.weapon)
	if core > 0:
		out.append(int(c.basics[core].power))
	for r in _rules(b, ["iconic", "then"]):      # what his talents have him cast besides
		for p in r.get("casts", []):
			if not out.has(p):
				out.append(p)
	return out


func _come(c) -> void:
	if _busy:
		return
	for b in bodies:
		if b.state != "wanted":
			continue
		if not c.casts.place.is_valid():
			b.state = "out"
			_stands(c, b)
			continue
		var look = _look_of(c, b)
		if look == null:
			return
		_busy = true
		var hero := c.hero as Node3D
		var at: Vector3 = b.at if b.at != null else _place_of(c, b)
		var to: Vector3 = (hero.position - at) if b.foe.is_empty() or not is_instance_valid(b.foe.get("node")) else (b.foe.node as Node3D).position - at
		if not c.casts.place.call([{"actor": b.actor, "position": at, "rotation": Quaternion(Vector3(0, 0, 1), atan2(to.y, to.x)), "groups": [], "spawner": 0, "team": c.stats.TEAM_ALLIES,
				"enter": "", "summon_no": 0}], _here_he_is.bind(weakref(c), b, look)):
			_busy = false
		return
	if int(helper.index) >= 0 and _of_role("helper").is_empty():      # read ahead: his moment does not wait for the worker
		_look_of(c, _body(int(helper.index), "helper"))


# What is needed to see him (mercenary_records.gd looks), null while the worker reads it.
func _look_of(c, b: Dictionary):
	var needs := _needs(b)
	var key := "%d:%d:%s" % [b.actor, b.weapon, needs]
	if _looks.has(key):
		return _looks[key]
	if not reads.is_valid():
		_looks[key] = {"clips": {}, "blows": {}, "weapons": []}
		return _looks[key]
	var of := class_at(b.index)
	var draw := model
	var store = c.storage
	var maker: GDScript = c.get_script()
	_busy = true
	if not reads.call(func(): return Records.looks(store, maker.new(store), b.actor, of, b.weapon, needs, draw), func(got):
			_busy = false
			_looks[key] = got):
		_busy = false      # (the worker is taken: asked again)
	return null


# A reinforcement beside the foe he comes for, the hired one behind the hero.
func _place_of(c, b: Dictionary) -> Vector3:
	var hero := c.hero as Node3D
	var at: Vector3 = hero.position - hero.basis.x.normalized() * Rules.num("followers.behind", 2.0)
	if b.role == "helper" and not b.foe.is_empty() and is_instance_valid(b.foe.get("node")):
		var foe: Vector3 = (b.foe.node as Node3D).position
		var to := hero.position - foe
		at = foe + to.normalized() * minf(to.length(), Rules.num("mercenaries.helper_comes", 3.0))
	return _floor(c, at, hero.position)


func _here_he_is(placed: Array, whose: WeakRef, b: Dictionary, look: Dictionary) -> void:
	_busy = false
	var c = whose.get_ref()
	if c == null or not is_instance_valid(c.ambient):
		return
	var a = null
	for e in placed:
		for o in c.ambient.actors:
			if is_same(o.get("node"), e.node):
				a = o
	if b.state == "gone":
		if a != null:
			c.ambient.take_out(a)
		return
	b.state = "out"
	b.a = a
	if a != null:
		a["peace"] = true
		a["with_hero"] = true
		a["called_by_hero"] = true
		a["stands_as"] = PlacesAround.MERCENARY
		a.walk = false
		Townsfolk.own(a)
		_dress(c, a, look)
		var g: Dictionary = look.gaits if look.has("gaits") else c.gaits(int(a.actor))
		var run := float(g.get("run", 0.0))
		a["walks"] = float(g.get("walk", 0.0))
		# (50 m/s of the shield bearer and 0 of the crone are no paces to go by)
		a["runs"] = run if run > float(a.walks) and run <= Rules.num("mercenaries.run_most", 12.0) else Rules.num("mercenaries.run", 6.5)
		a["blows_he_has"] = look.blows
		a["ally"] = {"blows": look.blows.values() if not look.blows.is_empty() else [{"power": -1, "slot": "attack", "reach": 1.5}], "damage_scalar": 1.0}
	_stands(c, b)
	print("mercenaries: %s is there as %s, %d skills, life %.0f" % [class_at(b.index).name, b.role, b.skills.size(), b.life_max])


func _dress(c, a: Dictionary, look: Dictionary) -> void:
	var skels: Array = (a.node as Node).find_children("*", "Skeleton3D", true, false)
	var player: AnimationPlayer = a.get("player")
	if skels.is_empty() or player == null:
		return
	var lib := player.get_animation_library("") if player.has_animation_library("") else null
	for slot in look.clips if lib != null else {}:
		if not lib.has_animation(slot):
			lib.add_animation(slot, ClipAnim.build(look.clips[slot], a.node, skels[0])[0])
	if (look.weapons as Array).is_empty():
		return
	for w in a.get("weapons", []):      # (his record's own set is that of one of his two weapons alone)
		if is_instance_valid(w):
			(w as Node).queue_free()
	a["weapons"] = []
	for h in look.weapons:
		var thing = c.ambient._in_hand(skels[0], h)
		if thing != null:
			thing.visible = false
			a.weapons.append(thing)


func _stands(c, b: Dictionary) -> void:
	var own: Dictionary = book.own.get(level(b.index), {})
	var whole := float(c.hero.life_max) if "life_max" in c.hero else 0.0
	b.life_max = (whole if whole > 0.0 else float(c.stats.hero_life(int(c.hero.level)))) * float(own.get("life", 0.3))
	b.life = b.life_max
	if b.role == "hired":
		_lasting(c, b)


# ---- what is so while he is hired ------------------------------------------------------------------------------------
func _rules(b: Dictionary, kinds: Array) -> Array:
	var out := []
	if b.is_empty() or b.role != "hired":
		return out
	var c := class_at(b.index)
	for p in b.talents:
		for r in c.talents[p].rules:
			if r.kind in kinds:
				out.append((r as Dictionary).merged({"by": p}))
	for r in c.own.get("rules", []):
		if r.kind in kinds:
			out.append((r as Dictionary).merged({"by": int(c.iconic)}))
	return out


func _lasting(c, b: Dictionary) -> void:
	c.powers.end_all(c.stats, "skill:merc:")
	for r in _rules(b, ["hero"]):
		c.powers.begin(c.stats, "skill:merc:%d" % int(r.by), (r.lines as Array).map(func(l): return (l as Dictionary).merged({"id": int(r.by)})))


# His iconic skill, his aura, and what the hero's place gives.
func _own(c, dt: float, foes: Array) -> void:
	_wait_own = maxf(0.0, _wait_own - dt)
	var b := _of_role("hired")
	if b.is_empty() or b.state != "out" or float(b.down) > 0.0:
		return
	var hero := c.hero as Node3D
	for r in _rules(b, ["hero"]):      # (the hero fell: all he had ended)
		if not c.powers.runs("skill:merc:%d" % int(r.by)):
			_lasting(c, b)
			break
	var from: Vector3 = (b.a.node as Node3D).position if b.a != null else hero.position
	var wide := Rules.num("mercenaries.area", 3.5)
	for r in _rules(b, ["aura"]):
		for foe in _round(foes, from, wide):
			_lay(c, b, foe, (r.lays as Array).map(func(l): return (l as Dictionary).merged({"seconds": TURN * 3.0}, true)), int(r.by))
	for r in _rules(b, ["inside"]):
		for z in _zones:
			if (r.of as Array).has(int(z.power)) and z.by == "hired" and Reach.apart(z.at, hero.position) <= float(z.radius) and c.hero.has_method("give_resource"):
				c.hero.give_resource(float(r.give) * dt)
	# stacks that end
	if _massacre[0] > 0:
		_massacre[1] -= dt
		if _massacre[1] <= 0.0:
			_massacre = [0, 0.0]
			c.powers.end(c.stats, "skill:merc:stacks")
	# he marks a foe
	for r in _rules(b, ["marks"]):
		if _wait_own <= 0.0 and not b.foe.is_empty() and is_instance_valid(b.foe.get("node")) and not b.foe.get("dead", false):
			_hold(b.foe, int(r.by), float(r.seconds))
			_wait_own = _own_wait(b)
			print("mercenaries: %s marks %d" % [class_at(b.index).name, int(b.foe.get("actor", -1))])
	# the demon. HYPOTHESIS: the record's 90 without a name is how often; his curse is that whose name his fate has in it
	for r in _rules(b, ["form"]):
		if _form > 0.0:
			_form -= dt
			if _form <= 0.0:
				_wait_own = Rules.num("mercenaries.form_every", 90.0)
			var cu := _curse(b)
			if not (cu.get("lays", []) as Array).is_empty():
				for foe in _round(foes, hero.position, Rules.num("mercenaries.area", 3.5) * 2.0):
					_lay(c, b, foe, (cu.lays as Array).map(func(l): return (l as Dictionary).merged({"seconds": TURN * 3.0}, true)), int(r.by))
		elif _wait_own <= 0.0 and not foes.is_empty():
			_form = float(r.seconds)
			print("mercenaries: %s loses hold of his curse for %.0f s: %s" % [class_at(b.index).name, _form, _curse(b).get("name", "")])


func _own_wait(b: Dictionary) -> float:
	var wait := 0.0
	var less := 0.0
	for r in _rules(b, ["wait"]):
		wait = float(r.seconds)
	for r in _rules(b, ["iconic"]):
		less += float(r.get("less", 0.0))
	return wait * maxf(0.0, 1.0 - less)


func _curse(b: Dictionary) -> Dictionary:
	var c := class_at(b.index)
	var core := _core_of_weapon(b.index, b.weapon)
	var fate := String(c.basics[core].does.get("fate", "")).to_lower() if core > 0 else ""
	var other := {}
	for r in _rules(b, ["curse"]):
		var word := String(r.name).left(4)
		if fate.contains(word):
			return r
		if not c.basics.values().any(func(o): return String(o.does.get("fate", "")).to_lower().contains(word)):
			other = r
	return other


## A blow is about to take `damage` of the hero's life (combat.gd): whether the hired one keeps it off.
func saves(c, by: Dictionary, damage: float) -> bool:
	var b := _of_role("hired")
	if b.is_empty() or b.state != "out" or float(b.down) > 0.0 or _wait_own > 0.0 or not ("life" in c.hero):
		return false
	for r in _rules(b, ["saves"]):
		if damage < float(r.from) * float(c.hero.life):
			continue
		_wait_own = _own_wait(b)
		print("mercenaries: %s keeps %.0f off the hero, again in %.0f s" % [class_at(b.index).name, damage, _wait_own])
		var hero := c.hero as Node3D
		var wide := Rules.num("mercenaries.area", 3.5)
		if b.a != null:
			_stop(b.a)
			(b.a.node as Node3D).position = _floor(c, hero.position + hero.basis.x.normalized(), hero.position)
		for foe in _round(_foes(c), hero.position, wide):
			_lay(c, b, foe, r.lays, int(r.by))
		_gives(c, int(r.by), class_at(b.index).own.name, [{"what": "free", "v": 1.0, "seconds": float(r.free)}])
		for t in _rules(b, ["iconic"]):
			if float(t.get("heal", 0.0)) > 0.0:
				_gives(c, int(t.by), "", [{"what": "heal", "v": float(t.heal), "seconds": 0.0}])
			if t.has("next"):
				_next_core = {"n": int(t.next.n), "till": _now + float(t.next.seconds)}
				if t.next.get("free", false):      # (told again as long as some are left: _heard)
					c.powers.begin(c.stats, "skill:merc:free", [{"id": int(t.by), "what": "cost", "v": 1.0, "seconds": float(t.next.seconds), "tags": _tag("core")}])
				c.powers.begin(c.stats, "skill:merc:next", [{"id": int(t.by), "what": "damage", "v": float(t.next.v), "times": true, "seconds": float(t.next.seconds), "tags": _tag("core")}])
			for foe in _round(_foes(c), hero.position, wide * 3.0) if not (t.get("lays", []) as Array).is_empty() else []:
				if Reach.apart((foe.node as Node3D).position, hero.position) > wide:      # "Taunts Distant enemies"
					_lay(c, b, foe, t.lays, int(t.by))
			if t.get("knock", false):      # "Knocks Back Close enemies"
				for foe in _round(_foes(c), hero.position, wide):
					_shove(c, foe, hero.position, Rules.num("mercenaries.knock_back", 3.0))
			for p in t.get("casts", []):
				if class_at(b.index).skills.has(p):
					_does(c, b, p, by)
		return true
	return false


# A foe is thrown `far` m from `from`, or (far < 0) drawn to it, till it stands before it; not through a wall. OURS: how far and how
# fast; no record tells it. HYPOTHESIS: what cannot be knocked down (11) or has the bar of a stagger is not moved either.
func _shove(c, foe: Dictionary, from: Vector3, far: float) -> void:
	if foe.get("dead", false) or not is_instance_valid(foe.get("node")):
		return
	var of: Dictionary = c.monster(int(foe.get("actor", -1)))
	if Stagger.can(of) or (int(of.get("immune", 0)) | int(foe.get("firm", 0))) & (1 << 11):
		return
	var at: Vector3 = (foe.node as Node3D).position
	var dir := Vector3(at.x - from.x, at.y - from.y, 0)
	if far < 0.0:
		far = -maxf(0.0, dir.length() - float(foe.get("radius", 0.45)) - Rules.num("mercenaries.pull_to", 1.0))
	if absf(far) < 0.1:
		return
	dir = dir.normalized() if dir.length() > 0.01 else Vector3.RIGHT
	var store = c.ambient.get("storage")
	for part in [1.0, 0.75, 0.5, 0.25]:      # as far as the floor goes on
		var to: Vector3 = at + dir * far * part
		if store != null and store.has_method("nav_straight") and not store.nav_straight(at, to):
			continue
		to = _floor(c, to, at)
		_stop(foe)
		foe["shoved"] = {"from": at, "to": to, "left": maxf(0.05, Rules.num("mercenaries.shove_seconds", 0.25)), "whole": maxf(0.05, Rules.num("mercenaries.shove_seconds", 0.25))}
		_shoved.append(foe)
		print("mercenaries: %d is %s %.1f m" % [int(foe.get("actor", -1)), "thrown back" if far > 0.0 else "drawn in", at.distance_to(to)])
		return


var _shoved := []
func _shoves(dt: float) -> void:
	for foe in _shoved.duplicate():
		var s: Dictionary = foe.get("shoved", {})
		if s.is_empty() or foe.get("dead", false) or not is_instance_valid(foe.get("node")):
			_shoved.erase(foe)
			foe.erase("shoved")
			continue
		s.left -= dt
		(foe.node as Node3D).position = (s.from as Vector3).lerp(s.to, clampf(1.0 - float(s.left) / float(s.whole), 0.0, 1.0))
		if float(s.left) <= 0.0:
			_shoved.erase(foe)
			foe.erase("shoved")


func _tag(name: String) -> Array:
	return (book.get("tags", {}) as Dictionary).get(name, []).map(func(h): return int(h))


# ---- what one does ---------------------------------------------------------------------------------------------------
func _round(foes: Array, at: Vector3, far: float) -> Array:
	return foes.filter(func(o): return is_instance_valid(o.get("node")) and not o.get("dead", false) and Reach.apart((o.node as Node3D).position, at) - float(o.get("radius", 0.0)) <= far)


func _acts(c, b: Dictionary, foes: Array, dt: float) -> void:
	var a = b.a
	var hero := c.hero as Node3D
	if a != null and not is_instance_valid(a.get("node")):      # a piece of the world went and he with it
		b.a = null
		b.state = "wanted"
		b.at = null
		return
	if float(b.down) > 0.0:
		b.down -= dt
		if float(b.down) <= 0.0:
			b.life = b.life_max
			if a != null:
				a["held"] = false
				(a.node as Node3D).position = _floor(c, hero.position - hero.basis.x.normalized() * Rules.num("followers.behind", 2.0), hero.position)
				c.ambient._play(a, "idle")
			print("mercenaries: %s stands again" % class_at(b.index).name)
		return
	b.free = maxf(0.0, float(b.free) - dt)
	b.left -= dt
	if b.role == "helper":
		_helps(c, b, foes)
		return
	if foes.is_empty() and b.life < b.life_max:
		b.life = minf(b.life_max, b.life + b.life_max * Rules.num("mercenaries.heals", 0.05) * dt)
	if float(b.free) > 0.0:
		return
	var from: Vector3 = (a.node as Node3D).position if a != null else hero.position
	var foe := _nearest(c, foes, from, hero.position)
	b.foe = foe
	_draws(b, not foe.is_empty())
	if foe.is_empty():
		if a != null:
			_keep_up(c, a, b)
		return
	var power := -1
	for p in b.skills:
		if float(b.cool.get(p, 0.0)) <= 0.0 and _worth(c, b, p, foes):
			power = p
			break
	_strikes(c, b, foe, power, from)


# A skill that only holds those round the hero ("Taunts enemies around you") waits till there are some.
func _worth(c, b: Dictionary, power: int, foes: Array) -> bool:
	var d: Dictionary = class_at(b.index).skills[power].does
	return not d.hits.is_empty() or not d.dots.is_empty() or not d.zone.is_empty() or d.lays.is_empty() \
		or not _round(foes, (c.hero as Node3D).position, Rules.num("mercenaries.area", 3.5)).is_empty()


func _draws(b: Dictionary, on: bool) -> void:
	if b.a == null or b.drawn == on:
		return
	b.drawn = on
	for w in b.a.get("weapons", []):
		if is_instance_valid(w):
			(w as Node3D).visible = on


# He goes near enough and uses `power` (-1: his basic attack). True when he did.
func _strikes(c, b: Dictionary, foe: Dictionary, power: int, from: Vector3) -> bool:
	var a = b.a
	var k := class_at(b.index)
	var core := _core_of_weapon(b.index, b.weapon)
	var shown := power if power > 0 else int(k.basics[core].power) if core > 0 else -1
	if shown <= 0:
		return false
	var blow: Dictionary = a.blows_he_has.get(shown, {}) if a != null else {}
	var gap: float = Reach.apart((foe.node as Node3D).position, from) - float(a.get("radius", 0.0) if a != null else 0.0) - float(foe.get("radius", 0.0))
	var reach := float(blow.get("reach", 0.0))
	reach = maxf(reach if reach < INF else Rules.num("mercenaries.area", 3.5), Rules.num("fight.summon_reach", 1.5))
	for r in _rules(b, ["more"]):
		if r.has("farther") and (r.of as Array).has(power if power > 0 else -core):
			reach *= 1.0 + float(r.farther)
	if a != null and (gap > reach or c.barred(a, (foe.node as Node3D).position)):
		_go(c, a, b, (foe.node as Node3D).position, float(a.runs) * (1.0 + _of_himself(b, "move")))
		return false
	var fast := 1.0 + _of_himself(b, "speed")
	var length := 0.0
	if a != null:
		_stop(a)
		_turn_to(c, a, foe)
		length = _play(c, a, "merc_%d" % shown)
		if length > 0.0 and a.player != null:
			(a.player as AnimationPlayer).speed_scale = fast
		c.casts.begin(a, blow)
	var hit := float(blow.get("hit_at", -1.0))
	hit = (hit if hit >= 0.0 else length * 0.5) / fast
	var busy := float(blow.get("recover", -1.0))
	b.free = maxf((busy if busy > 0.0 else length) / fast, maxf(hit, 0.5 / fast)) + Rules.num("fight.summon_rest", 0.3)
	if power > 0:
		b.cool[power] = float(k.skills[power].does.cooldown)
	else:
		b.swings += 1
	later(hit, func():
		if not is_instance_valid(foe.get("node")) or b.state != "out" or float(b.down) > 0.0:
			return
		var flight: float = c.loose(a, blow, foe.node, gap) if a != null and is_instance_valid(a.get("node")) and blow.has("missile") else 0.0
		later(flight, func(): _does(c, b, power, foe)))
	return true


func _of_himself(b: Dictionary, what: String) -> float:
	var v := 0.0
	for l in b.self:
		if l.what == what:
			v += float(l.v)
	return v


# A skill (-1: his basic attack) does what its text says; `foe`: whom it was meant for.
func _does(c, b: Dictionary, power: int, foe: Dictionary) -> void:
	var k := class_at(b.index)
	var core := _core_of_weapon(b.index, b.weapon)
	var d: Dictionary = k.skills[power].does if power > 0 else k.basics[core].does
	var of := power if power > 0 else -core
	var name := String(k.skills[power].name if power > 0 else k.basics[core].name)
	var hero := c.hero as Node3D
	var at: Vector3 = (foe.node as Node3D).position if is_instance_valid(foe.get("node")) else hero.position
	var me: Vector3 = (b.a.node as Node3D).position if b.a != null and is_instance_valid(b.a.get("node")) else hero.position
	var more := _rules(b, ["more"]).filter(func(r): return (r.get("of", []) as Array).has(of))
	var beat := maxf(0.05, Rules.num("mercenaries.beat", 0.5))
	var quick := maxf(0.02, Rules.num("mercenaries.burst_beat", 0.1))
	print("mercenaries: %s uses %s" % [k.name, name])
	var longest := 0.0      # how long what it lays on a foe lasts
	for l in d.lays + d.dots:
		longest = maxf(longest, float(l.get("seconds", 0.0)))
	longest = longest if longest > 0.0 else Rules.num("mercenaries.holds", 4.0)
	var wider := 1.0      # "gains 60% Size". HYPOTHESIS: of the radius
	for r in more:
		wider += float(r.get("size", 0.0))
	var what := {"power": power if power > 0 else int(k.basics[core].power), "of": of, "name": name, "lasts": longest, "core": core,
		"wide": Rules.num("mercenaries.area", 3.5) * wider, "pull": d.get("pull", false)}
	for r in more:
		if r.has("pull_every"):
			var spins := 0.0
			for h in d.hits:
				spins = maxf(spins, float(h.get("lasts", 0.0)))
			for i in maxi(1, int(spins / maxf(0.1, float(r.pull_every)))):
				later(float(r.pull_every) * (i + 1) if spins > 0.0 else 0.0, _draws_in.bind(weakref(c), b, what))
	for r in _rules(b, ["at"]):
		if r.event == "explodes" and (r.of as Array).has(of) and potions.is_valid() and c.rng.randf() < float(r.chance):
			print("mercenaries: %s leaves %d healing potion" % [k.name, int(potions.call(int(r.potions)))])
	var nth := 0
	for h in d.hits:
		var times := int(h.times)
		var every := float(h.every)
		if h.has("lasts"):
			times = maxi(1, roundi(float(h.lasts) / beat))
			every = beat
		elif h.get("burst", false):
			times = Rules.whole("mercenaries.burst", 3)
			every = quick
		elif every <= 0.0 and times > 1:
			every = quick if power <= 0 or h.get("spread", false) else beat
		var after := float(h.after)
		for r in more:
			if r.has("after"):
				after = minf(after, float(r.after))
		var pierces: bool = more.any(func(r): return r.get("pierces", false))
		for i in times:
			var last: bool = i == times - 1
			var share: Dictionary = h.duplicate()
			if last:
				share.scalar = float(h.scalar) + float(h.get("last", 0.0))
				for r in more:
					share.scalar *= 1.0 + float(r.get("last", 0.0))
			var lays := []
			for l in d.lays:
				if l.get("zone", false) or l.get("last", false) and not last or l.get("after", false) and after <= 0.0:
					continue
				lays.append(l)
			for r in more:
				if not r.has("last") or last:
					lays.append_array(r.get("lays", []))
			var aim := foe
			if h.get("spread", false) and i > 0:      # each of them another foe, as far as there are
				var there := _round(_foes(c), at, Rules.num("mercenaries.area", 3.5) * 2.0)
				if not there.is_empty():
					aim = there[i % there.size()]
			if after > 0.0:
				for r in _rules(b, ["foe"]):      # (a charge is stuck to it)
					if r.get("stacks", false) and (r.of as Array).has(of):
						c.powers.lay(aim, "merc:%d" % int(r.by), [{"id": int(r.by), "what": r.what, "v": float(r.v), "times": r.times, "seconds": after, "stacks": times}])
			var dots := []
			if nth == 0 and i == 0 or h.has("lasts") or every > 0.0:
				dots = (d.dots as Array).filter(func(o): return not o.zone)
				for r in more:
					dots = dots + r.get("dots", [])
			later(after + every * i, _lands_on.bind(weakref(c), b, what, share, aim, at, lays, dots, 1 if h.get("one", false) and not pierces else int(h.most), last))
		nth += 1
	# what comes without a blow
	if d.hits.is_empty() or d.hits.all(func(h): return float(h.after) > 0.0):
		var mid := at if not d.dots.is_empty() else hero.position if b.role == "hired" else me
		var got := _first(_round(_foes(c), mid, Rules.num("mercenaries.area", 3.5) * (1.0 if d.hits.is_empty() else 2.0)), mid, _most_of(d))
		var own := (d.lays as Array).filter(func(l): return not l.zone and not l.after) if d.hits.is_empty() else []
		for o in got:
			for r in more if d.hits.is_empty() else []:
				own = own + r.get("lays", [])
			if not own.is_empty():
				_lay(c, b, o, own, of)
			for x in d.dots:
				if not x.zone:
					_burns(c, b, o, what, x)
			if not own.is_empty() or not d.dots.is_empty():
				_marked(c, b, o, what)
	# what it leaves on the ground
	if not d.zone.is_empty():
		_zones.append({"power": of, "by": b.role, "body": b, "what": what, "at": at, "left": float(d.zone.seconds), "every": float(d.zone.every) if float(d.zone.every) > 0.0 else beat, "wait": 0.0,
			"radius": Rules.num("mercenaries.area", 3.5), "dots": d.dots.filter(func(o): return o.zone), "lays": d.lays.filter(func(l): return l.zone),
			"weakens": float(d.get("weakens", {}).get("v", 0.0))})
	# what it gives
	var near: bool = Reach.apart(me, hero.position) <= Rules.num("mercenaries.allies_within", 12.0)
	var gives := []
	for l in d.gives if near else []:
		var g: Dictionary = l.duplicate()
		if l.get("each", false):
			g.v = minf(float(l.total), float(l.v) * _round(_foes(c), hero.position, Rules.num("mercenaries.area", 3.5)).size())
			g.erase("total")
		if float(g.v) > 0.0:
			gives.append(g)
	var t := 0.0
	for l in gives + d.self:
		t = maxf(t, float(l.seconds))
	for r in more if near else []:
		for l in r.get("gives", []):
			var has := gives.filter(func(g): return g.what == l.what and not l.get("times", false))
			if not has.is_empty():
				has[0].v = float(has[0].v) + float(l.v)
			else:
				gives.append((l as Dictionary).merged({"seconds": t}, true))
	_gives(c, of, name, gives)
	for l in d.self:
		b.self.append((l as Dictionary).merged({"left": float(l.seconds)}))
	for r in more:
		if r.has("weakens") and t > 0.0:      # "enemies around her deal 15% reduced damage": goes with her
			_zones.append({"power": of, "by": b.role, "body": b, "what": what, "at": me, "with": true, "left": t, "every": beat, "wait": 0.0, "radius": Rules.num("mercenaries.area", 3.5), "dots": [], "lays": [], "weakens": float(r.weakens)})
	if d.has("heal_every") and power <= 0 and int(b.swings) % maxi(1, int(d.heal_every[0])) == 0:
		_gives(c, of, name, [{"what": "heal", "v": float(d.heal_every[1]), "seconds": 0.0}])


func _draws_in(whose: WeakRef, b: Dictionary, what: Dictionary) -> void:
	var c = whose.get_ref()
	if c == null or not is_instance_valid(c.ambient) or b.a == null or not is_instance_valid(b.a.get("node")) or float(b.down) > 0.0:
		return
	var at := (b.a.node as Node3D).position
	for foe in _round(_foes(c), at, float(what.wide)):
		_shove(c, foe, at, -1.0)


static func _most_of(d: Dictionary) -> int:
	var n := 0
	for x in d.dots:
		n = maxi(n, int(x.most))
	return n


static func _first(foes: Array, at: Vector3, most: int) -> Array:
	if most <= 0 or foes.size() <= most:
		return foes
	foes.sort_custom(func(x, y): return Reach.apart(x.node.position, at) < Reach.apart(y.node.position, at))
	return foes.slice(0, most)


# One blow comes down: on the one it was meant for, or on all near it.
func _lands_on(whose: WeakRef, b: Dictionary, what: Dictionary, share: Dictionary, foe: Dictionary, at: Vector3, lays: Array, dots: Array, most: int, last: bool) -> void:
	var c = whose.get_ref()
	if c == null or not is_instance_valid(c.ambient) or b.state == "gone" and b.role == "hired":
		return
	var there: Vector3 = (foe.node as Node3D).position if is_instance_valid(foe.get("node")) else at
	var got := []
	if most == 1:
		got = [foe] if is_instance_valid(foe.get("node")) and not foe.get("dead", false) else []
	else:
		got = _first(_round(_foes(c), there, float(what.wide) * (3.0 if share.get("bounces", false) else 1.0)), there, most)
	for o in got:
		_hits(c, b, what, share, o)
		if o.get("dead", false):
			continue
		if not lays.is_empty():
			_lay(c, b, o, lays, int(what.of))
		for x in dots:
			_burns(c, b, o, what, x)
		_marked(c, b, o, what)
		if last and what.pull and b.a != null and is_instance_valid(b.a.get("node")):      # "She then rips them back, Pulling In"
			_shove(c, o, (b.a.node as Node3D).position, -1.0)
	if last and not got.is_empty():
		for r in _rules(b, ["then"]):
			if (r.of as Array).has(int(what.of)):
				for p in r.casts:
					if class_at(b.index).skills.has(p):
						_does(c, b, p, got[0])
	for r in _rules(b, ["at"]):
		if r.event == "hits_of" and (r.of as Array).has(int(what.of)):      # "when an Explosive Charge explodes"
			c.hero.hurry(float(r.hurry))


# The part of the hero's own blow his is.
func _times(c, b: Dictionary) -> float:
	return float((book.hero.get(int(c.hero.level), {}) as Dictionary).get("damage", 1.0)) * float((book.own.get(level(b.index), {}) as Dictionary).get("damage", 0.15)) * Rules.num("mercenaries.damage", 1.0)


func _use(what: Dictionary, type: int) -> Dictionary:
	return {"power": int(what.power), "name": String(what.name), "scalar": 0.0, "class_scalar": -1, "damage_type": type, "tags": [], "costs": [], "gives": [], "lays": [], "own": [], "by_mercenary": true}


func _hits(c, b: Dictionary, what: Dictionary, share: Dictionary, foe: Dictionary) -> float:
	var use := _use(what, int(share.type))
	var blow = b.a.get("blows_he_has", {}).get(int(what.power)) if b.a != null else null
	if blow is Dictionary:      # (what his blow shows on the one struck)
		use.merge({"impact": blow.get("impact", -1), "hit": blow.get("hit", {})})
	var from: Vector3 = (b.a.node as Node3D).position if b.a != null and is_instance_valid(b.a.get("node")) else (c.hero as Node3D).position
	var times := _times(c, b)
	if float(share.get("crit", 0.0)) > 0.0 and c.rng.randf() < float(share.crit):
		times *= float(c.stats.crit_factor(use, c.state_with(foe)))
	var damage: float = c.lands(foe, use, {"scalar": float(share.scalar), "class_scalar": int(share.get("class_scalar", -1)), "damage_type": int(share.type)}, from, times, b.a if b.a != null else {})
	if damage <= 0.0:
		return 0.0
	print("mercenaries: %s strikes %d with %s for %.1f" % [class_at(b.index).name, int(foe.get("actor", -1)), what.name, damage])
	for r in _rules(b, ["at"]):
		if r.event == "he_hits":
			_gives(c, int(r.by), "", r.gives)
		elif r.event == "hits_dot" and _bleeds(b, foe):
			_gives(c, int(r.by), "", [{"what": "heal", "v": float(r.heal), "seconds": 0.0}])
	if not foe.get("dead", false):
		for r in _rules(b, ["more"]):
			if (r.of as Array).is_empty() and (not r.has("element") or int(r.element) == int(share.type)):
				_lay(c, b, foe, r.lays, int(r.by))
	return damage


# Damage over time of his. The hero's fight works it out; "stack_times" is the part of it he deals.
func _burns(c, b: Dictionary, foe: Dictionary, what: Dictionary, d: Dictionary, each := true) -> void:
	if c.rng.randf() >= float(d.get("chance", 1.0)) or foe.get("dead", false):
		return
	c._lay_on(foe, _use(what, int(d.type)).merged({"stack_times": _times(c, b) if each else 1.0, "lays": [{"dot": int(d.at), "scalar": float(d.scalar), "class_scalar": int(d.get("class_scalar", -1)),
		"damage_type": int(d.type), "seconds": float(d.seconds), "stacks": 1}]}, true), int(c.hero.level), c.state_with(foe))


func _bleeds(b: Dictionary, foe: Dictionary) -> bool:
	var k := class_at(b.index)
	for key in (foe.get("states", {}) as Dictionary).get("dots", {}):
		var p := int(String(key).get_slice(":", 0))
		if k.skills.has(p) or k.basics.values().any(func(o): return int(o.power) == p):
			return true
	return false


# Controls and vulnerability, with what his talents make of those he holds so.
func _lay(c, b: Dictionary, foe: Dictionary, lays: Array, of: int) -> void:
	if foe.get("dead", false) or not is_instance_valid(foe.get("node")):
		return
	var longer := 1.0
	for r in _rules(b, ["holds_longer"]):
		longer += float(r.v)
	for l in lays:
		if l.has("chance") and c.rng.randf() >= float(l.chance):
			continue
		var one: Dictionary = (l as Dictionary).duplicate()
		one.erase("chance")
		one.seconds = float(l.get("seconds", 0.0)) * (longer if l.has("cc") else 1.0)
		if l.has("cc") and one.seconds <= 0.0:
			one.seconds = Rules.num("mercenaries.holds", 4.0)
		c._lay_on(foe, _use({"power": absi(of), "name": ""}, 0).merged({"lays": [one]}, true), int(c.hero.level), c.state_with(foe))
		if not l.has("cc") or not (foe.get("states", {}) as Dictionary).get("kinds", {}).has(int(l.cc)):
			continue
		if int(l.cc) == States.TAUNT and b.a != null:
			foe["taunted_by"] = b.a
		for r in _rules(b, ["foe"]):
			if r.has("cc") and ((r.cc as Array).is_empty() or (r.cc as Array).has(int(l.cc))):
				c.powers.lay(foe, "merc:%d" % int(r.by), [{"id": int(r.by), "what": r.what, "v": float(r.v), "times": r.times, "seconds": one.seconds}])


func _hold(foe: Dictionary, power: int, seconds: float) -> void:
	(foe.get_or_add(HELD, {}) as Dictionary)[power] = maxf(_now + seconds, float(foe[HELD].get(power, 0.0)))


func _holds(foe: Dictionary, of: Array) -> bool:
	return of.any(func(p): return float((foe.get(HELD, {}) as Dictionary).get(p, 0.0)) > _now)


# A foe his skill struck or holds: what his talents say of such.
func _marked(c, b: Dictionary, foe: Dictionary, what: Dictionary) -> void:
	_hold(foe, int(what.of), float(what.lasts))
	for r in _rules(b, ["foe", "holds"]):
		if not (r.get("of", []) as Array).has(int(what.of)) or r.get("stacks", false):
			continue
		if r.kind == "holds":
			_hold(foe, int(r.by), float(r.seconds))
			continue
		var key := "merc:%d" % int(r.by)
		if r.get("once", false):
			if _now < float((foe.get("merc_gap", {}) as Dictionary).get(key, 0.0)):
				continue
			(foe.get_or_add("merc_gap", {}) as Dictionary)[key] = _now + float(r.gap)
		c.powers.lay(foe, key, [{"id": int(r.by), "what": r.what, "v": float(r.v), "times": r.times, "seconds": float(r.seconds) if float(r.seconds) > 0.0 else float(what.lasts)}])


# What the hero gets: hero_guard.gd keeps it.
func _gives(c, power: int, name: String, lines: Array) -> void:
	var own := []
	for i in lines.size():
		if lines[i].what != "fortify":
			own.append((lines[i] as Dictionary).merged({"n": i}))
		else:
			c.guard._give(c, absi(power), name, "barrier", float(lines[i].v), Rules.num("mercenaries.fortify_seconds", 5.0), -1, false)
	if not own.is_empty():
		c.guard.begin(c, {"power": absi(power), "name": name, "own": own, "harmless": true})


# The ground his skills left.
func _ground(c, dt: float, foes: Array) -> void:
	for z in _zones.duplicate():
		z.left -= dt
		z.wait -= dt
		if float(z.left) <= 0.0 or z.body.state == "gone" and z.by == "hired":
			_zones.erase(z)
			continue
		if z.get("with", false) and z.body.a != null and is_instance_valid(z.body.a.get("node")):
			z.at = (z.body.a.node as Node3D).position
		if float(z.wait) > 0.0:
			continue
		z.wait = float(z.every)
		for foe in _round(foes, z.at, float(z.radius)):
			if foe.get("dead", false):
				continue
			var lays: Array = z.lays.map(func(l): return (l as Dictionary).merged({"seconds": maxf(float(l.seconds), float(z.every) + TURN)}, true))
			if float(z.weakens) > 0.0:
				lays.append({"cc": States.WEAKENED, "v": float(z.weakens), "seconds": float(z.every) + TURN})
			if not lays.is_empty():
				_lay(c, z.body, foe, lays, int(z.power))
			for d in z.dots:
				_burns(c, z.body, foe, z.what, d)
			if not z.get("with", false) and not foe.get("dead", false):
				_marked(c, z.body, foe, (z.what as Dictionary).merged({"lasts": float(z.every) + TURN * 2.0}, true))


# ---- what happens in the fight ---------------------------------------------------------------------------------------
func _heard(event: String, use: Dictionary, foe: Dictionary, whose: WeakRef) -> void:
	var c = whose.get_ref()
	if c == null or not is_same(c.mercenaries, self) or book.is_empty() or use.get("by_mercenary", false):
		return
	match event:
		"cast":
			_opportunity(c, "cast", use)
		"controlled":
			_opportunity(c, "Crowd_Controlled", foe)
		"hit":
			if foe.has("felt"):      # "your next hit against them"
				for r in _rules(_of_role("hired"), ["foe"]):
					if r.get("once", false):
						(foe.felt as Dictionary).erase("merc:%d" % int(r.by))
	var b := _of_role("hired")
	if b.is_empty() or b.state != "out" or float(b.down) > 0.0:
		return
	if event == "cast":
		if not _next_core.is_empty() and (use.get("tags", []) as Array).any(func(t): return _tag("core").has(t)):
			_next_core.n -= 1
			if _next_core.n <= 0 or _now > float(_next_core.till):
				_next_core = {}
				c.powers.end(c.stats, "skill:merc:free")
				later(1.0, func(): c.powers.end(c.stats, "skill:merc:next"))
		if (use.get("tags", []) as Array).any(func(t): return _tag("ultimate").has(t)):
			for r in _rules(b, ["at"]):
				if r.event == "ultimate":
					for p in r.ready:
						b.cool[p] = 0.0
		return
	var from: Vector3 = (b.a.node as Node3D).position if b.a != null else (c.hero as Node3D).position
	if event in ["potion", "controlled"]:
		for r in _rules(b, ["at"]):
			if r.event != event or _now < float(_gaps.get(r.by, 0.0)):
				continue
			if r.where == "foe" and (foe.is_empty() or not is_instance_valid(foe.get("node"))):
				continue
			_gaps[r.by] = _now + float(r.gap)
			var at: Vector3 = (foe.node as Node3D).position if r.where == "foe" else from
			if r.where == "foe" and b.a != null:      # "leaps towards the enemy that inflicted it"
				_stop(b.a)
				(b.a.node as Node3D).position = _floor(c, at, from)
				if not (r.hit as Dictionary).is_empty():
					_hits(c, b, {"power": int(r.by), "name": class_at(b.index).talents[int(r.by)].name, "of": int(r.by)}, r.hit, foe)
			for o in _round(_foes(c), at, Rules.num("mercenaries.area", 3.5)):
				_lay(c, b, o, r.lays, int(r.by))
	elif event == "hit" and not foe.is_empty():
		for r in _rules(b, ["at"]):
			if r.event == "hits_dot" and _bleeds(b, foe):
				_gives(c, int(r.by), "", [{"what": "heal", "v": float(r.heal), "seconds": 0.0}])
			elif r.event == "hits_elite" and c.state_with(foe).elite:
				_gives(c, int(r.by), "", r.gives)
			elif r.event == "hits_held" and _holds(foe, r.of):
				foe[HELD].erase(int(r.of[0]))
				for o in _round(_foes(c), (foe.node as Node3D).position, Rules.num("mercenaries.area", 3.5)) if is_instance_valid(foe.get("node")) else []:
					_hits(c, b, {"power": int(r.by), "name": class_at(b.index).talents[int(r.by)].name, "of": int(r.by)}, r.hit, o)
		for r in _rules(b, ["holds"]):
			if float((foe.get(HELD, {}) as Dictionary).get(int(r.by), 0.0)) > _now:      # "once per target"
				foe[HELD].erase(int(r.by))
				_gives(c, int(r.by), "", [{"what": "heal", "v": float(r.heal), "seconds": 0.0}])
		if _form > 0.0:
			for d in _curse(b).get("dots", []):
				_burns(c, b, foe, {"power": int(class_at(b.index).iconic), "name": String(class_at(b.index).own.name)}, d, false)
		for r in _rules(b, ["ends"]):
			if not foe.get("dead", false) and _holds(foe, r.of) and (r.elites or not c.state_with(foe).elite) and c.ambient.life_of(foe) > 0.0 \
					and float(foe.life) < float(r.below) * float(foe.life_max):
				print("mercenaries: %d has less than %.0f %% of its life and dies" % [int(foe.get("actor", -1)), 100.0 * float(r.below)])
				c.deals(foe, _use({"power": int(r.by), "name": class_at(b.index).talents[int(r.by)].name}, 0), float(foe.life) * 100.0, (c.hero as Node3D).position)


# "Lucky Hit: Attacks against Languishing enemies have up to a 20% chance to Daze them": hero_effects.gd hit tells each blow of the hero's with
# its chance of a lucky hit (`own`: all that makes it greater is in it, his other talents' too); each such effect is rolled for itself.
func waits_for_luck() -> bool:
	var b := _of_role("hired") if not book.is_empty() else {}
	return not b.is_empty() and b.state == "out" and float(b.down) <= 0.0 and _rules(b, ["at"]).any(func(r): return r.event == "lucky")


func lucky(c, foe: Dictionary, own: float) -> void:
	if own <= 0.0 or foe.get("dead", false):
		return
	var b := _of_role("hired")
	for r in _rules(b, ["at"]):
		if r.event == "lucky" and _holds(foe, r.of) and c.rng.randf() < own * float(r.chance):
			print("mercenaries: a lucky hit on %d" % int(foe.get("actor", -1)))
			_lay(c, b, foe, r.lays, int(r.by))


func _fell(a: Dictionary, whose: WeakRef) -> void:
	var c = whose.get_ref()
	if c == null or not is_same(c.mercenaries, self) or book.is_empty():
		return
	_rank_killed = int(a.get("rarity", 0))
	var b := _of_role("hired")
	if b.is_empty() or b.state != "out" or not a.has("fight"):
		return
	for r in _rules(b, ["stacks", "marked", "at"]):
		if r.kind == "stacks":
			_massacre = [int(_massacre[0]) + 1, float(r.seconds)]
			var v := 0.0
			for s in r.steps:
				if int(_massacre[0]) >= int(s[0]):
					v = float(s[1])
			if v > 0.0:
				c.powers.begin(c.stats, "skill:merc:stacks", [{"id": int(r.by), "what": "move", "v": v, "seconds": float(r.seconds)}])
		elif r.kind == "marked":
			if _holds(a, [int(r.by)]):
				_wait_own = maxf(0.0, _wait_own - float(r.less))
				if c.hero.has_method("give_resource"):
					c.hero.give_resource(float(r.restore))
		elif r.event == "dies_of" and _holds(a, r.of):
			for p in r.of:
				b.cool[p] = maxf(0.0, float(b.cool.get(p, 0.0)) - float(r.less))
		elif r.event == "dies_in" and is_instance_valid(a.get("node")):
			var at := (a.node as Node3D).position
			if _zones.any(func(z): return (r.of as Array).has(int(z.power)) and Reach.apart(z.at, at) <= float(z.radius)):
				later(TURN, func():
					for o in _round(_foes(c), at, Rules.num("mercenaries.area", 3.5)):
						_hits(c, b, {"power": int(r.by), "name": class_at(b.index).talents[int(r.by)].name, "of": int(r.by)}, r.hit, o))


# A foe's blow reached one of them.
func _struck(ally: Dictionary, by: Dictionary, whose: WeakRef) -> void:
	var c = whose.get_ref()
	if c == null or not is_same(c.mercenaries, self):
		return
	for b in bodies:
		if b.a == null or not is_same(b.a, ally) or b.role != "hired" or float(b.down) > 0.0:      # (a reinforcement cannot die: fCannotDie)
			continue
		var own: Dictionary = book.own.get(level(b.index), {})
		var blow: Dictionary = by.get("struck_ally_with", {})
		var damage: float = c.stats.monster_damage(float(blow.get("scalar", 0.0)), int(c.hero.level)) * c.stats.blow_share(int(by.get("actor", -1))) * (1.0 - float(own.get("less", 0.0))) * States.weakened(by)
		b.life -= damage
		if float(b.life) <= 0.0:
			_falls(c, b)


func _falls(c, b: Dictionary) -> void:
	b.life = 0.0
	b.down = Rules.num("mercenaries.down", 10.0)
	b.self = []
	_stop(b.a)
	_play(c, b.a, "death")
	b.a["held"] = true      # (no foe turns on him, nobody moves him)
	print("mercenaries: %s falls, he rises in %.0f s" % [class_at(b.index).name, b.down])


# ---- the reinforcement -----------------------------------------------------------------------------------------------
var _cool_help := 0.0      # till when (_now) he cannot come

## Something happened that a reinforcement may wait for: "cast" (the use), "Health_Low", "Crowd_Controlled" (by whom).
func _opportunity(c, what: String, of: Dictionary) -> void:
	var i := int(helper.index)
	if i < 0 or _now < _cool_help or not _of_role("helper").is_empty() or not c.fighting():
		return
	var label := String(book.opportunities[int(helper.opportunity)].label)
	var slots: Array = c.hero.skills if "skills" in c.hero else []
	if label.contains("Slot"):
		var n := int(helper.opportunity)
		if what != "cast" or n >= slots.size() or int((slots[n] as Dictionary).get("power", -2)) != int(of.get("power", -1)):
			return
	elif label.contains("Available"):
		if what != "cast" or not slots.any(func(u): return int((u as Dictionary).get("power", -2)) == int(of.get("power", -1))):
			return
	elif not label.contains(what) or what == "cast":
		return
	var hero := c.hero as Node3D
	var foe := of if what == "Crowd_Controlled" and is_instance_valid(of.get("node")) and not of.get("dead", false) else _nearest(c, _foes(c), hero.position, hero.position)
	if foe.is_empty():
		return
	var b := _body(i, "helper")
	b.foe = foe
	bodies.append(b)
	_cool_help = _now + float(class_at(i).skills[int(helper.power)].does.cooldown)
	print("mercenaries: %s is called (%s)" % [class_at(i).name, label])


func _helps(c, b: Dictionary, foes: Array) -> void:
	var k := class_at(b.index)
	var w: Dictionary = k.weapons[b.weapon]
	var power := int(b.skills[0])
	if b.get("leaves", false):
		if float(b.free) <= 0.0:
			_gone(b)
			bodies.erase(b)
		return
	if not b.begun:
		b.begun = true
		_draws(b, true)
		if b.a != null:
			b.free = _play(c, b.a, "merc_%d" % int(w.intro))
			c.casts.begin(b.a, b.a.blows_he_has.get(int(w.intro), {}))
			if float(b.free) > 0.0:
				return
	if not b.get("used", false):
		if float(b.free) > 0.0:
			return
		var from: Vector3 = (b.a.node as Node3D).position if b.a != null else (c.hero as Node3D).position
		if b.foe.is_empty() or b.foe.get("dead", false) or not is_instance_valid(b.foe.get("node")):
			b.foe = _nearest(c, foes, from, (c.hero as Node3D).position)
		b["waited"] = float(b.get("waited", 0.0)) + TURN
		if b.foe.is_empty() or float(b.waited) > Rules.num("mercenaries.helper_waits", 6.0):
			b["used"] = true
			b.left = 0.0
		elif _strikes(c, b, b.foe, power, from):
			b["used"] = true
			b.left = float(k.skills[power].seconds)
		return
	if float(b.left) <= 0.0:
		b["leaves"] = true
		if b.a != null:
			_stop(b.a)
			b.free = _play(c, b.a, "merc_%d" % int(w.outro))
			c.casts.begin(b.a, b.a.blows_he_has.get(int(w.outro), {}))
