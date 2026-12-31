extends Node
# What happens to the hero, told in one place to those who count it: the tutorials (tutorials.gd) and what else keeps
# the player's progress. It listens to the play scene's parts and looks at what has no signal.
#
#   var events := PlayerEvents.new()
#   events.play = prologue                the play scene; its parts may come later and change with the world
#   events.happened.connect(func(what: String, facts: Dictionary): ...)
#
# `what` and its facts (the names are OURS):
#   started {}                            the hero stands in the world and can be moved
#   moved {}                              he took his first steps in this world
#   foe_near {actor}                      a living foe within "events.foe_near" m, none was
#   killed {actor, rarity, level, family, by}  a foe fell (things that break: broke {actor}); `by` {power, damage_type, crit}: the
#                                         blow of the hero's that felled it, {} when it was none of his
#   area {area}                           he stands in a level area he did not stand in a moment before
#   touched {actor}                       he used something: a person, a door, a book
#   power_used {power, spent}             he used a skill, `spent` of his resource
#   hurt {damage}, dodged {}, life_low {}, died {}, revived {}
#   level {level}, paragon_level {level}
#   gained {currency, amount}, paid {currency, amount}      `amount` the difference
#   potion_got {count}, potion_drunk {}
#   thing_got {instance}, worn {slot, instance}, socketed {instance, gem}
#   skills_changed {spent, points}, paragon_changed {}
#   near_<kind> {actor}                   a device not used yet is within "events.device_near" m: its kind (devices.gd)
#   used_<kind> {actor, level_area, new}  he used one
#   window_<name> {}                      a page of the hero's panel, by its record's name (inventory, abilities, ...)
#   service_<kind> {actor}, shop_<category> {actor}         a craftsman's tab, a person's window
#   did_<what> {instance}, crafted {result}, bought {instance}, sold {instance}
#   quest_done {quest, chain}, quest_step {quest, phase}, quest_begun {quest}, talked {conversation}
#   reputation {reputation, points, level, gained}
#   zone {name}, world {world}

signal happened(what: String, facts: Dictionary)

const Rules = preload("res://viewer/rules.gd")

var play = null
var log_all := false                 # for checks: every event is printed
var _tied := {}                      # part's name -> the instance id it is tied to
var _purse := {}
var _potions := -1
var _bag := {}                       # uid of the things in the bag and worn -> true
var _spent := -1
var _windows := {}
var _near := {}                      # device kind -> the actor told of
var _foe := false
var _low := false
var _began := false
var _from := Vector3.INF
var _world := -1
var _areas := []                  # the level areas he stands in
var _look := 0.0
var _talk := -1
var _blow := {}                      # the hero's blow that has just felled something, till `killed` tells of it
var _crit := false
var _gone: Array = []                # what left the bag in this frame
var _gone_at := -1


func tell(what: String, facts := {}) -> void:
	if log_all:
		print("event: %s %s" % [what, str(facts).left(160)])
	happened.emit(what, facts)


# Ties `part` once: again only when it is another object (a new world has a new fight).
func _new(part: String, o) -> bool:
	if o == null or not is_instance_valid(o) or int(_tied.get(part, 0)) == o.get_instance_id():
		return false
	_tied[part] = o.get_instance_id()
	return true


func _process(dt: float) -> void:
	_look -= dt
	if _look > 0.0 or play == null:
		return
	_look = Rules.num("events.look_every", 0.2)
	_tie()
	_watch()


func _tie() -> void:
	var view = play.view if is_instance_valid(play.view) else null
	var fight = view.get("combat") if view != null else null
	if _new("combat", fight):
		if fight.has_signal("told"):
			fight.told.connect(_fought)
		fight.killed.connect(_killed)
		fight.hero_hurt.connect(func(damage, _by): tell("hurt", {"damage": damage}))
		fight.hero_dodged.connect(func(_by): tell("dodged"))
		fight.hero_died.connect(func(): tell("died"))
		fight.hero_revived.connect(func(): tell("revived"))
		fight.levelled.connect(func(l): tell("level", {"level": int(l)}))
		fight.paragon_levelled.connect(func(l): tell("paragon_level", {"level": int(l)}))
	var h = view.get("hero") if view != null else null
	if _new("hero", h) and h.has_signal("interacted"):
		h.interacted.connect(func(a): tell("touched", {"actor": int(a.get("actor", -1))}))
	var d = view.get("devices") if view != null else null
	if _new("devices", d):
		_near = {}
		d.used.connect(func(a, what): tell("used_" + String(what.get("kind", "")), {"actor": int(a.get("actor", -1)),
			"level_area": int(what.get("level_area", -1)), "new": bool(what.get("new", false)), "at": what.get("at", Vector3.INF)}))
	if _new("inventory", play.inventory):
		var inv = play.inventory
		_purse = {}
		_potions = int(inv.potions)
		_bag = _things()
		inv.currency_changed.connect(_money)
		inv.potions_changed.connect(func(count, _most):
			var before := _potions
			_potions = int(count)
			if _potions != before:
				tell("potion_got" if _potions > before else "potion_drunk", {"count": _potions}))
		inv.changed.connect(_bag_looked)
		inv.slot_changed.connect(func(slot, instance):
			if not (instance as Dictionary).is_empty():
				tell("worn", {"slot": String(slot), "instance": instance}))
		inv.socketed.connect(func(instance, gem, put):
			if put:
				tell("socketed", {"instance": instance, "gem": gem}))
	if _new("skills", play.skills):
		play.skills.changed.connect(func():
			var spent := int(play.skills.points_spent())
			if spent != _spent:
				_spent = spent
				tell("skills_changed", {"spent": spent, "points": int(play.skills.points_total())}))
	if play.bag != null and is_instance_valid(play.bag) and _new("paragon", play.bag.get("paragon")):
		play.bag.paragon.changed.connect(func(): tell("paragon_changed"))
	if _new("shop", play.shop):
		play.shop.opened.connect(func(who): tell("shop_" + String(play.vendors.category(int(who))), {"actor": int(who)}))
		play.shop.did.connect(_did)
		play.shop.crafted.connect(func(result): tell("crafted", {"result": result, "instance": result.get("made", {}) if result is Dictionary else {},
			"kind": "potion" if result is Dictionary and result.has("potion_tier") else String((play.shop.get("_service") as Dictionary).get("kind", "")),
			"recipe": int((play.shop.get("_recipe") as Dictionary).get("sno", -1))}))
		play.shop.bought.connect(func(instance): tell("bought", {"instance": instance, "actor": int(play.shop.actor)}))
		play.shop.sold.connect(func(instance): tell("sold", {"instance": instance}))
	if _new("runner", play.runner):
		var r = play.runner
		r.completed.connect(func(done): tell("quest_done", {"quest": int((done as Dictionary).get("quest", play.quest)), "chain": true}))
		r.spoken.connect(func(conv, _node): _talked(int(conv)))
		r.phase_changed.connect(func(uid, _head): tell("quest_step", {"quest": int(play.quest), "phase": int(uid)}))
		r.reputation_gained.connect(func(e): tell("reputation", {"reputation": int(e.get("renown", -1)), "points": int(e.get("points", 0)),
			"level": int(e.get("level", 0)), "gained": int(e.get("levels_gained", 0))}))
	if play.runner != null and is_instance_valid(play.runner) and _new("side", play.runner.get("side")):
		play.runner.side.started.connect(func(q): tell("quest_begun", {"quest": int(q)}))
		play.runner.side.finished.connect(func(q): tell("quest_done", {"quest": int(q), "chain": false}))
	if _new("population", play.population):
		play.population.zone_entered.connect(func(zone): tell("zone", {"name": String(zone)}))


func _talked(conv: int) -> void:
	if conv != _talk:
		_talk = conv
		tell("talked", {"conversation": conv})


# combat.gd _tell: "crit" comes before the blow's "hit" and "kill", and those before `killed`.
func _fought(event: String, use: Dictionary, a: Dictionary) -> void:
	match event:
		"cast":
			tell("power_used", {"power": int(use.get("power", -1)), "spent": float(use.get("spent", 0.0))})
		"crit":
			_crit = true
		"hit":
			_crit = _crit and bool(a.get("dead", false))
		"kill":
			_blow = {"power": int(use.get("power", -1)), "damage_type": int(use.get("damage_type", -1)), "crit": _crit}
			_crit = false


# "Salvage all" tells of the last thing only: each that left the bag with it is told.
func _did(what: String, instance) -> void:
	var things := [instance]
	if what == "salvage" and _gone.size() > 1 and _gone.any(func(t): return _mark(t) == _mark(instance)):
		things = _gone
	_gone = []
	for t in things:
		tell("did_" + what, {"instance": t})


func _killed(a: Dictionary) -> void:
	var by := _blow
	_blow = {}
	var actor := int(a.get("actor", -1))
	var m: Dictionary = play.view.combat.monster(actor) if is_instance_valid(play.view) and play.view.get("combat") != null else {}
	if not m.is_empty():
		tell("killed", {"actor": actor, "rarity": int(a.get("rarity", 0)), "level": int(a.get("level", 0)), "family": m.get("family", -1), "by": by})
	else:
		tell("broke", {"actor": actor})


func _money(currency: int, amount: int) -> void:
	var before := int(_purse.get(currency, 0)) if _purse.has(currency) else amount
	if not _purse.has(currency) and _began:
		before = 0      # the first of its kind since the hero stands
	_purse[currency] = amount
	if amount != before:
		tell("gained" if amount > before else "paid", {"currency": currency, "amount": absi(amount - before)})


func _things() -> Dictionary:
	var out := {}
	var inv = play.inventory
	for tab in inv.TABS:
		for t in inv.cells(int(tab)):
			if not (t as Dictionary).is_empty():
				out[_mark(t)] = t
	for t in inv.equipped.values():
		if not (t as Dictionary).is_empty():
			out[_mark(t)] = t
	return out


# A thing has no number of its own: what it was made of stands for it (its place and its stack do not).
static func _mark(t: Dictionary) -> int:
	return [int(t.get("sno", -1)), t.get("seed", 0), t.get("power", 0), t.get("affixes", [])].hash()


func _bag_looked() -> void:
	var now := _things()
	var fresh := []
	for k in now:
		if not _bag.has(k):
			fresh.append(now[k])
	var at := Engine.get_process_frames()
	if at != _gone_at:
		_gone = []
	_gone_at = at
	for k in _bag:
		if not now.has(k):
			_gone.append(_bag[k])
	_bag = now
	for t in fresh:
		tell("thing_got", {"instance": t})


func _watch() -> void:
	var view = play.view if is_instance_valid(play.view) else null
	var hero = view.get("hero") if view != null else null
	if hero == null or not is_instance_valid(hero) or not hero.is_visible_in_tree() or quiet():
		return
	if not _began:
		_began = true
		if play.inventory != null:
			_purse = (play.inventory.currencies as Dictionary).duplicate()
		tell("started")
	var world := int(play.plan.get("world", -1))
	if world != _world:
		_world = world
		_from = hero.position
		tell("world", {"world": world})
	elif _from != Vector3.INF and hero.position.distance_to(_from) > 1.0:
		_from = Vector3.INF
		tell("moved")
	var areas: Array = play.runner.areas_now if play.runner != null and is_instance_valid(play.runner) and play.runner.get("areas_now") is Array else []
	for a in areas:
		if not (int(a) in _areas):
			tell("area", {"area": int(a)})
	_areas = areas.map(func(a): return int(a))
	var life: float = float(hero.life) / maxf(1.0, float(hero.life_max))
	var low := life > 0.0 and life < Rules.num("events.life_low", 0.5)
	if low and not _low:
		tell("life_low")
	_low = low
	_watch_foes(view, hero)
	_watch_devices(view, hero)
	_watch_windows()


func _watch_foes(view, hero) -> void:
	var near := -1
	var reach := Rules.num("events.foe_near", 12.0)
	if view.get("ambient") != null:
		for a in view.ambient.actors:
			if a.get("fight") is Dictionary and is_instance_valid(a.get("node")) and a.node.visible \
					and a.node.position.distance_to(hero.position) <= reach and String(a.fight.get("state", "")) != "dead" \
					and view.get("combat") != null and not view.combat.monster(int(a.get("actor", -1))).is_empty():
				near = int(a.get("actor", -1))
				break
	if near > 0 and not _foe:
		tell("foe_near", {"actor": near})
	_foe = near > 0


func _watch_devices(view, hero) -> void:
	var d = view.get("devices")
	if d == null or view.get("ambient") == null:
		return
	var reach := Rules.num("events.device_near", 10.0)
	var seen := {}
	for list in [d.things(view.ambient), view.ambient.actors]:
		for a in list:
			var node = a.get("node")
			var at = node.position if node is Node3D and is_instance_valid(node) else a.get("at")
			if not (at is Vector3) or (at as Vector3).distance_to(hero.position) > reach or not d.handles(a) or not d.usable(a):
				continue
			var kind := String(d.facts(int(a.actor)).get("kind", ""))
			seen[kind] = int(a.actor)
	for kind in seen:
		if not _near.has(kind):
			tell("near_" + kind, {"actor": seen[kind]})
	_near = seen


func _watch_windows() -> void:
	var now := {}
	if play.bag != null and is_instance_valid(play.bag) and play.bag.is_open():
		now["window_" + String(play.bag.main_screen).to_lower()] = {}
	if play.shop != null and is_instance_valid(play.shop) and play.shop.is_open():
		var kind := String((play.shop.get("_service") as Dictionary).get("kind", "")) if play.shop.get("_service") is Dictionary else ""
		if kind != "":
			now["service_" + kind] = {}
	for k in now:
		if not _windows.has(k):
			tell(k, now[k])
	_windows = now


## Nothing is to be told or shown now: a cutscene, a loading picture, a change of world.
func quiet() -> bool:
	return play == null or play.get("_changing") == true or play.get("_igc_pending") == true \
		or (play.igc_player != null and is_instance_valid(play.igc_player) and play.igc_player.get("playing") == true) \
		or (is_instance_valid(play.get("_loading")) and play._loading.visible)
