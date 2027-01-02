# Those the hero's skills call to his side (docs/11_powers.md "Whom a skill calls"): they come out, go with him, fight and leave.
# From the game: who, how many, for how long and how many at most (stats.gd _calls_of); their body, clips and paces (the actor, combat.gd
#   monster and gaits); with what they strike: the powers their AI names; the share of the hero's weapon damage: the payload the skill's text names.
# HYPOTHESIS: one of several payloads belongs to the blow whose own share is nearest to it; the blow counts as the hero's own (his damage,
#   his critical chance), but gives him no resource; those over whom the game shows a bar of life can be hurt (PetTypes.bHasMinionHealthBar: wolves,
#   skeletons, golems; not the hydra, the ancients, the shadow clone), no foe goes for the others.
# Their life, armour and thorns: hero_effects.gd (pet_...). OURS: how long one of a "Passive" skill who fell stays away, that life comes back without a foe near.
# The bar over them: own_bars.gd read_servant, hud.gd. Which kind of a necromancer's servants comes: class_ways.gd servants.
# OURS, each a rule (fight.summon_...): where they come out, how near they keep, the rest between two blows, how often one without a body strikes.
# An actor without a model (the ravens, the vine creeper: an Emitter) strikes without being seen.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const HeroEffects = preload("res://viewer/hero_effects.gd")
const Reach = preload("res://viewer/reach.gd")
const Townsfolk = preload("res://viewer/townsfolk.gd")
const ClipAnim = preload("res://viewer/clip_anim.gd")
const ActorFields = preload("res://viewer/actor_fields.gd")
const PlacesAround = preload("res://viewer/places_around.gd")
const TURN := 0.1      # s between two looks at what each does

var lots := []         # one a use, or one for a skill whose text says "Passive": {power, call, passive, left (s, INF: no end), pets, grown (s)}
var _wait := 0.0
var _asked := false    # someone is being put down
var _late := []        # [{left (s), do: Callable}]


func clear() -> void:
	for l in lots:
		_dismiss(l)
	lots.clear()
	_late.clear()
	if _stats != null:
		_stats.armies.clear()
	_asked = false


var _ambient = null
var _stats = null      # stats.gd of the fight
func _dismiss(lot: Dictionary) -> void:
	lot["gone"] = true
	for p in lot.pets:
		if p.a != null and is_instance_valid(p.a.get("node")) and is_instance_valid(_ambient):
			_ambient.take_out(p.a)
	lot.pets = []


## Those out now, for a check and the panels: [{actor, power, left, a (null: none seen)}].
func shown() -> Array:
	var out := []
	for l in lots:
		for p in l.pets:
			out.append({"actor": p.actor, "power": l.power, "left": l.left, "a": p.a})
	return out


## Those over whom the game shows a bar of life: [{a (combat.gd's entry), life: what part of it is left}].
func with_bars() -> Array:
	var out := []
	for l in lots:
		if (l.use.get("pet", {}) as Dictionary).get("bar", false):
			for p in l.pets:
				if p.state == "out" and p.a != null and is_instance_valid(p.a.get("node")) and (p.a.node as Node3D).visible:
					out.append({"a": p.a, "life": clampf(1.0 - float(p.hurt), 0.0, 1.0)})
	return out


## The hero uses a skill: whom it calls comes.
func used(c, use: Dictionary) -> void:
	if not Rules.flag("fight.summons", true):
		return
	for k in use.get("calls", []):
		if k.command or k.passive:
			continue
		var same := lots.filter(func(l): return int(l.power) == int(use.power))
		if int(k.most) > 0 and same.size() >= int(k.most):
			_dismiss(same[0])      # the oldest makes room
			lots.erase(same[0])
		_begin(c, use, k)


func _begin(c, use: Dictionary, k: Dictionary) -> void:
	var lot := {"power": int(use.power), "use": use, "call": k, "passive": k.passive, "left": float(k.seconds) * float(use.get("longer", 1.0)) if float(k.seconds) > 0.0 else INF, "pets": [], "grown": 0.0}
	lots.append(lot)
	var n: int = k.count if not (k.passive and float(k.grows) > 0.0) else 1
	for i in n:
		_one_more(lot)
	print("combat: %s calls %d of %s for %s" % [String(use.get("name", "")), n, k.actors, "%.1f s" % lot.left if lot.left < INF else "good"])


func _one_more(lot: Dictionary) -> void:
	var who: Array = lot.call.actors
	lot.pets.append({"actor": int(who[lot.pets.size() % who.size()]), "a": null, "state": "wanted", "hurt": 0.0, "free": 0.0, "way": 0.0, "lost": 0.0, "foe": {}, "order": {}})


## The hero's blow at `a` with a skill that commands those he has: one of them deals it. True: he does not.
func takes(c, a: Dictionary, use: Dictionary) -> bool:
	var orders: Array = (use.get("calls", []) as Array).filter(func(k): return k.command)
	if orders.is_empty() or not Rules.flag("fight.summons", true):
		return false
	var there := []
	for l in lots:
		if int(l.power) == int(use.power):
			there.append_array(l.pets.filter(func(p): return p.state == "out"))
	for p in there:
		p.order = a
		p.foe = a
		p.free = 0.0
		p["with"] = orders[0].blows      # what the command deals; none told: their own blow
	return not there.is_empty()


## A blow of the hero for `damage` at `a`: one who "mimics your actions" strikes too, for his part of it.
func mimics(c, a: Dictionary, use: Dictionary, damage: float) -> void:
	for l in lots:
		if float(l.call.get("mimic", 0.0)) <= 0.0:
			continue
		for p in l.pets:
			if p.state != "out":
				continue
			var share := damage * float(l.call.mimic) * HeroEffects.pet_damage(c.stats, l.use.get("pet", {}))
			if p.a != null:
				_turn_to(c, p.a, a)
				_play(c, p.a, "attack")
			_late.append({"left": Rules.num("fight.summon_mimic_after", 0.3), "do": func(): _hurts(c, a, p, use, share)})


## `do` is done after `seconds`.
func later(seconds: float, do: Callable) -> void:
	_late.append({"left": seconds, "do": do})


func tick(c, dt: float) -> void:
	_ambient = c.ambient
	_stats = c.stats
	var due := _late.filter(func(w): return float(w.left) <= dt)
	_late = _late.filter(func(w): return float(w.left) > dt)
	for w in _late:
		w.left -= dt
	for w in due:
		w.do.call()
	if c.hero == null or not Rules.flag("fight.summons", true):
		if not lots.is_empty():
			clear()
		return
	for l in lots.duplicate():
		l.left -= dt
		if float(l.left) <= 0.0:
			_dismiss(l)
			lots.erase(l)
	_wait -= dt
	if _wait > 0.0:
		return
	_wait = TURN
	if c.has_signal("ally_struck") and not c.ally_struck.is_connected(_pet_struck):
		c.ally_struck.connect(_pet_struck.bind(weakref(c)))
	_his_own(c)
	var foes := _foes(c)
	c.stats.armies.clear()
	for l in lots:
		var unit := int((l.use.get("pet", {}) as Dictionary).get("unit", -1))
		if unit >= 0 and not c.stats.armies.has(unit) and l.pets.any(func(p): return p.state == "out"):
			c.stats.armies.append(unit)
		var k: Dictionary = l.call
		if l.passive and float(k.grows) > 0.0 and l.pets.size() < int(k.most):
			l.grown += TURN
			if float(l.grown) >= float(k.grows):
				l.grown = 0.0
				_one_more(l)
		for p in l.pets:
			if p.state == "out":
				if foes.is_empty() and float(p.hurt) > 0.0:
					p.hurt = maxf(0.0, float(p.hurt) - Rules.num("fight.summon_heals", 0.05) * TURN)
				_turn(c, l, p, foes)
			elif p.state == "down":
				p.down -= TURN
				if float(p.down) <= 0.0:
					p.state = "wanted"
	_bring(c)


# ---- a foe's blow ----------------------------------------------------------------------------------------------------
# "hurt": the part of his life he has lost (the whole goes with the hero's).
func _pet_struck(ally: Dictionary, by: Dictionary, whose: WeakRef) -> void:
	var c = whose.get_ref()
	if c == null or not is_same(c.summons, self) or c.hero == null:
		return
	for l in lots:
		for p in l.pets:
			if p.a == null or not is_same(p.a, ally) or p.state != "out":
				continue
			var pet: Dictionary = l.use.get("pet", {})
			var level := int(c.hero.level)
			var blow: Dictionary = by.get("struck_ally_with", {})
			var damage: float = c.stats.monster_damage(float(blow.get("scalar", 0.0)), level) * c.stats.blow_share(int(by.get("actor", -1))) * c.MonsterCasts.times(by, "blow") \
				* HeroEffects.pet_through(c.stats, pet, level, int(blow.get("damage_type", 0))) * c.States.weakened(by)
			var whole := HeroEffects.pet_life(c.stats, pet, float(c.hero.life_max) if "life_max" in c.hero else 0.0)
			p.hurt = float(p.hurt) + damage / whole
			print("combat: %d, whom %s called, takes %.0f, life %.0f of %.0f" % [int(p.actor), String(l.use.get("name", "")), damage, maxf(0.0, 1.0 - float(p.hurt)) * whole, whole])
			var back := HeroEffects.pet_thorns(c.stats, pet, level)
			if back > 0.0 and Rules.flag("fight.thorns", true) and not by.get("dead", false) and is_instance_valid(by.get("node")) and c.ambient.harmable(by):
				c.deals(by, {"damage_type": 0, "name": "thorns", "thorns": true}, back, (p.a.node as Node3D).position, p.a, false)
			if float(p.hurt) >= 1.0:
				_pet_falls(c, l, p)
			return


func _pet_falls(c, lot: Dictionary, p: Dictionary) -> void:
	var a: Dictionary = p.a
	print("combat: %d, whom %s called, falls" % [int(p.actor), String(lot.use.get("name", ""))])
	_stop(a)
	a["held"] = true      # (no foe turns on him)
	p.merge({"a": null, "hurt": 0.0, "foe": {}, "order": {}}, true)
	p.erase("next")
	p.erase("with")
	if lot.passive and float(lot.call.grows) <= 0.0:
		p["state"] = "down"
		p["down"] = Rules.num("fight.summon_down", 10.0)
	else:      # (who is raised one by one comes again so; the others with the next use)
		p["state"] = "gone"
		lot.pets = (lot.pets as Array).filter(func(o): return not is_same(o, p))
		lot.grown = 0.0
		if lot.pets.is_empty() and not lot.passive:
			lots.erase(lot)
	later(maxf(0.5, _play(c, a, "death")), func():
		if is_instance_valid(a.get("node")) and is_instance_valid(_ambient):
			_ambient.take_out(a))


# The companions of the skills on his bar whose text says "Passive": they are there while the skill is.
func _his_own(c) -> void:
	var bar := {}
	if "skills" in c.hero and c.hero.get("controlled") != false:
		for u in c.hero.skills:
			for k in (u as Dictionary).get("calls", []):
				if not k.command and k.passive:
					bar[int(u.power)] = [u, k]
	for l in lots.filter(func(l): return l.passive):
		if not bar.has(int(l.power)) or not is_same(l.use, bar[int(l.power)][0]) and var_to_str(l.call) != var_to_str(bar[int(l.power)][1]):
			_dismiss(l)
			lots.erase(l)
	for power in bar:
		if not lots.any(func(l): return l.passive and int(l.power) == power):
			_begin(c, bar[power][0], bar[power][1])


# ---- coming out ------------------------------------------------------------------------------------------------------
func _bring(c) -> void:
	if _asked:
		return
	for l in lots:
		var them: Array = l.pets.filter(func(p): return p.state == "wanted")
		if them.is_empty():
			continue
		if not c.casts.place.is_valid():      # nobody can be put down here: they strike unseen
			for p in them:
				p.state = "out"
			return
		var items := []
		for i in them.size():
			var at := _place(c, them[i], i)
			var to: Vector3 = at - (c.hero as Node3D).position
			items.append({"actor": them[i].actor, "position": at, "rotation": Quaternion(Vector3(0, 0, 1), atan2(to.y, to.x)), "groups": [], "spawner": 0, "team": c.stats.TEAM_ALLIES, "enter": "called", "summon_no": i})
		_asked = true
		if not c.casts.place.call(items, _came.bind(weakref(c), l, them)):
			_asked = false
		return


# Where one comes out. HYPOTHESIS: one who cannot walk (the hydra) before the foe he is to strike, the others round the hero.
func _place(c, p: Dictionary, nth: int) -> Vector3:
	var hero := c.hero as Node3D
	var ring := Rules.num("fight.summon_ring", 2.0)
	var at: Vector3 = hero.position + (hero.basis.x.normalized() * ring).rotated(Vector3(0, 0, 1), PI * 0.5 + nth * TAU / 5.0)
	var told = PlacesAround.nth_of(_hero_facts(c), _name_of(c, int(p.actor)), hero, nth)      # (the hero's record has places for his kind)
	if told != null:
		at = told
	if float(c.gaits(int(p.actor)).get("run", 0.0)) <= 0.0:
		var ahead := hero.basis.x.normalized() * ring * 1.5
		var foe := _nearest(c, _foes(c), hero.position, hero.position)
		if not foe.is_empty():
			var to: Vector3 = (foe.node as Node3D).position - hero.position
			ahead = to.normalized() * clampf(to.length() - ring, ring, Rules.num("fight.summon_far", 10.0))
		at = hero.position + ahead + Vector3(0, 0.8 * nth, 0).rotated(Vector3(0, 0, 1), atan2(ahead.y, ahead.x))
	return _floor(c, at, hero.position)


func _floor(c, at: Vector3, else_at: Vector3) -> Vector3:
	var store = c.ambient.get("storage")
	var f = store.nav_stand(at, 8) if store != null and store.has_method("nav_stand") else at
	return f if f != null else else_at


func _came(placed: Array, whose: WeakRef, lot: Dictionary, them: Array) -> void:
	_asked = false
	var c = whose.get_ref()
	if c == null or not is_instance_valid(c.ambient):
		return
	var by_no := {}
	for e in placed:
		for a in c.ambient.actors:
			if is_same(a.get("node"), e.node):
				by_no[int(e.get("summon_no", -1))] = a
	for i in them.size():
		var p: Dictionary = them[i]
		p.state = "out"      # (one without a model is out all the same)
		if not by_no.has(i):
			continue
		var a: Dictionary = by_no[i]
		if lot.has("gone"):      # its time ended meanwhile
			c.ambient.take_out(a)
			continue
		p.a = a
		a["peace"] = true
		a["with_hero"] = true
		a["called_by_hero"] = true
		a.walk = false
		Townsfolk.own(a)
		_arm(c, a)
		if (lot.use.get("pet", {}) as Dictionary).get("bar", false) and Rules.flag("fight.summon_hurt", true):      # foes may go for him (combat.gd _stands_by)
			a["ally"] = {"blows": a.blows_he_has, "damage_scalar": 1.0}
		if a.player != null and (a.player as AnimationPlayer).has_animation("enter"):
			(a.player as AnimationPlayer).play("enter")
			p.free = (a.player as AnimationPlayer).get_animation("enter").length


func _arm(c, a: Dictionary) -> void:
	var m: Dictionary = c.monster(int(a.actor), true)
	var g: Dictionary = c.gaits(int(a.actor))
	a["blows_he_has"] = (m.get("attacks", []) as Array).filter(func(b): return a.player != null and (a.player as AnimationPlayer).has_animation(String(b.slot)))
	a["runs"] = maxf(float(g.get("run", 0.0)), float(g.get("walk", 0.0)))
	a["walks"] = float(g.get("walk", 0.0))


# ---- what one does ---------------------------------------------------------------------------------------------------
func _foes(c) -> Array:
	return c.fighters().filter(func(o): return o.has("fight") and not (o.get("dead", false) or o.get("peace", false) or o.get("held", false)) and is_instance_valid(o.get("node")) \
		and (o.node as Node3D).visible and not (String(o.fight.state) in ["idle", "home", "dead"]) and c.ambient.harmable(o) \
		and not ActorFields.unseen(c.stats.facts(int(o.get("actor", -1)))))


func _nearest(c, foes: Array, from: Vector3, hero_at: Vector3) -> Dictionary:
	var best := {}
	var least := INF
	for o in foes:
		var at := (o.node as Node3D).position
		var d: float = Reach.apart(at, from)
		if d < least and at.distance_to(hero_at) < Rules.num("followers.fight_reach", 14.0):
			least = d
			best = o
	return best


func _turn(c, lot: Dictionary, p: Dictionary, foes: Array) -> void:
	p.free = maxf(0.0, float(p.free) - TURN)
	var hero := c.hero as Node3D
	var a = p.a
	if a != null and not is_instance_valid(a.get("node")):
		p.a = null      # a piece of the world went and he with it
		p.state = "wanted"
		return
	if float(p.free) > 0.0:
		return
	if p.order.is_empty() or p.order.get("dead", false) or not is_instance_valid(p.order.get("node")):
		p.order = {}
		p.erase("with")
	var none: bool = (lot.call.blows as Array).is_empty() and (lot.call.lays as Array).is_empty()
	var from: Vector3 = (a.node as Node3D).position if a != null else hero.position
	var foe: Dictionary = p.order if not p.order.is_empty() else {} if none or float(lot.call.mimic) > 0.0 else _nearest(c, foes, from, hero.position)
	p.foe = foe
	if a == null:
		if foe.is_empty():
			return
		var every: float = lot.call.every
		p.free = every if every > 0.0 else Rules.num("fight.summon_unseen_every", 3.0)
		_lands(c, lot, p, foe, {})
		return
	if foe.is_empty():
		_keep_up(c, a, p)
		return
	var blows: Array = a.get("blows_he_has", [])
	var b: Dictionary = blows[c.rng.randi() % blows.size()] if not p.has("next") and not blows.is_empty() else p.get("next", {})
	p["next"] = b
	var gap: float = Reach.apart((foe.node as Node3D).position, from) - float(a.get("radius", 0.0)) - float(foe.get("radius", 0.0))
	var reach := maxf(float(b.get("reach", 0.0)), Rules.num("fight.summon_reach", 1.5))
	if (gap > reach or c.barred(a, (foe.node as Node3D).position)) and float(a.get("runs", 0.0)) > 0.0:
		_go(c, a, p, (foe.node as Node3D).position, float(a.runs))
		return
	if gap > reach and gap > Rules.num("followers.fight_reach", 14.0):
		return      # (one who stands where he came out)
	p.erase("next")
	_stop(a)
	_turn_to(c, a, foe)
	var length := _play(c, a, String(b.get("slot", "")))
	c.casts.begin(a, b)
	var hit := float(b.get("hit_at", -1.0))
	hit = hit if hit >= 0.0 else length * 0.5
	p.free = maxf(maxf(length, hit) if float(b.get("recover", 0.0)) <= 0.0 else float(b.recover), 0.5) + Rules.num("fight.summon_rest", 0.3)
	var haste := HeroEffects.pet_haste(c.stats, lot.use.get("pet", {}))      # (the whole blow in less time, its clip too)
	p.free /= haste
	hit /= haste
	if a.player != null:
		(a.player as AnimationPlayer).speed_scale = haste
	_late.append({"left": hit, "do": func():
		if not is_instance_valid(a.get("node")) or not is_instance_valid(foe.get("node")) or foe.get("dead", false):
			return
		var flight: float = c.loose(a, b, foe.node, gap) if not b.is_empty() else 0.0
		_late.append({"left": flight, "do": func(): _lands(c, lot, p, foe, b)})})


# His blow's share: the payload nearest to the power's own, of the command's when he has one.
func _lands(c, lot: Dictionary, p: Dictionary, foe: Dictionary, b: Dictionary) -> void:
	if not is_instance_valid(foe.get("node")) or foe.get("dead", false):
		return
	var of: Array = p.get("with", [])
	if of.is_empty():
		of = lot.call.blows
	p.order = {}
	p.erase("with")
	var use: Dictionary = (lot.use as Dictionary).merged({"gives": [], "lays": lot.call.lays, "own": [], "harmless": false, "scalar": 0.0, "by_pet": lot.use.get("pet", {})}, true)
	var best := INF
	for x in of:
		var off := absf(float(x.scalar) - float(b.get("scalar", 0.0)))
		if off < best:
			best = off
			use.merge(x, true)
	var a = p.a if p.a != null and is_instance_valid(p.a.get("node")) else null
	var damage: float = c.lands(foe, use, {}, ((a.node if a != null else c.hero) as Node3D).position, 1.0, a if a != null else {})
	if damage > 0.0:
		print("combat: %d, whom %s called, strikes %d for %.0f" % [p.actor, String(use.get("name", "")), int(foe.get("actor", -1)), damage])
	if not foe.get("dead", false):
		c._lay_on(foe, use, int(c.hero.level), c.state_with(foe))


func _hurts(c, foe: Dictionary, p: Dictionary, use: Dictionary, damage: float) -> void:
	if is_instance_valid(foe.get("node")) and c.ambient.harmable(foe):
		var a = p.a if p.a != null and is_instance_valid(p.a.get("node")) else null
		c.deals(foe, use, damage, ((a.node if a != null else c.hero) as Node3D).position, a if a != null else {})


# ---- going -----------------------------------------------------------------------------------------------------------
func _keep_up(c, a: Dictionary, p: Dictionary) -> void:
	if float(a.get("runs", 0.0)) <= 0.0:
		return
	var hero := c.hero as Node3D
	var d := (a.node as Node3D).position.distance_to(hero.position)
	var his := stand_of(c, a)
	var near := maxf(Rules.num("followers.near", 4.0), float(his.far) + float(his.slack))
	var there := (a.node as Node3D).position.distance_to(his.at) <= maxf(float(his.slack), 0.5)
	if d <= near or there:
		if a.get("leading", false) and (there or d <= near * 0.6 and float(his.slack) <= 0.0):
			_stop(a)
		return
	var fast := maxf(float(a.runs), float(c.hero.speed) * 1.1) if d > near * 1.5 else maxf(float(a.walks), 1.0)
	_go(c, a, p, _floor(c, his.at, hero.position), fast)
	if d > Rules.num("followers.lost", 35.0) or float(p.lost) > Rules.num("followers.lost_after", 4.0):
		(a.node as Node3D).position = _floor(c, hero.position, hero.position)      # (their AI has a power for it: Teleport_With_Summon)
		_stop(a)
		p.lost = 0.0


## Where he stands beside the hero by the hero's own record (places_around.gd).
static func stand_of(c, a: Dictionary) -> Dictionary:
	return PlacesAround.of(_hero_facts(c), a, "" if a.has("stands_as") else _name_of(c, int(a.get("actor", -1))), c.hero as Node3D, String(a.get("stands_as", PlacesAround.FOLLOWER)))


static func _hero_facts(c) -> Dictionary:
	var view = c.ambient._view() if c.ambient is Node and c.ambient.has_method("_view") else null
	return c.stats.facts(int(view.play_actor)) if view != null and "play_actor" in view and c.stats != null else {}


static func _name_of(c, actor: int) -> String:
	var store = c.ambient.get("storage")
	return String(c.stats.name_of(store, actor)) if store != null and c.stats != null else ""


func _go(c, a: Dictionary, p: Dictionary, to: Vector3, speed: float) -> void:
	speed *= HeroEffects.pet_pace(c.stats)
	a.speed = speed
	var player: AnimationPlayer = a.player
	if player != null:
		var gait: String = "run" if player.has_animation("run") and speed > float(a.walks) * 1.1 else "walk"
		if a.get("gait", "walk") != gait:
			a["gait"] = gait
			if a.get("leading", false):
				c.ambient._play(a, "walk")
		player.speed_scale = clampf(speed / maxf(float(a.runs if gait == "run" else a.walks), 0.1), 0.2, Rules.num("followers.clip_fastest", 2.2))
	p.way = float(p.way) - TURN
	if a.get("leading", false) and float(p.way) > 0.0:
		return
	p.way = 0.5
	if c.ambient.lead_soon(a, to):
		p.lost = 0.0
	else:
		p.lost = float(p.lost) + 0.5


func _stop(a: Dictionary) -> void:
	a.path = PackedVector3Array()
	a.path_i = 0
	a.leading = false


func _turn_to(c, a: Dictionary, foe: Dictionary) -> void:
	var to: Vector3 = (foe.node as Node3D).position - (a.node as Node3D).position
	if Vector2(to.x, to.y).length() > 1e-3:
		c.ambient._face(a, Vector3(to.x, to.y, 0).normalized())


# The clip's length, 0 when he has none.
func _play(_c, a: Dictionary, slot: String) -> float:
	var player: AnimationPlayer = a.get("player")
	if player == null or not player.has_animation(slot):
		return 0.0
	player.speed_scale = 1.0
	player.play(slot, ClipAnim.blend(player, slot, 0.08))
	player.seek(0.0, true)
	return player.get_animation(slot).length
