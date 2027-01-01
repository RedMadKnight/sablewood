# What a kill leaves lies on the ground, in the beam its quality has by the globals' record, till it is taken:
#   Godot --headless --path <repo> --script res://viewer/checks/check_ground_loot.gd -- <game folder> <definitions.json>
extends SceneTree

var _bad := 0


func _say(good: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if good else "FAIL", what])
	if not good:
		_bad += 1


class Amb extends Node3D:
	var actors := []
	var storage = null


class Bag:
	var room := true
	var has := []
	var purse := {}
	func add_currency(currency: int, amount: int) -> void:
		purse[currency] = int(purse.get(currency, 0)) + amount
	func add(item: Dictionary, _n := 1) -> int:
		if not room:
			return 1
		has.append(item)
		return 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var st = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not st.open(args[0]) or not st.load_definitions(args[1]):
		print("check: FAIL no storage")
		quit(1)
		return
	root.get_node("Game").storage = st
	var Ground = load("res://viewer/ground_loot.gd")
	var StateLooks = load("res://viewer/state_looks.gd")
	var data: Dictionary = Ground.read(st)
	_say(not data.is_empty() and data.radius == 0.5, "the globals' word is read")
	for q in 7:
		var says: Dictionary = Ground.of_quality(data, q, 0)
		var got := {"items": []}
		var taking := {"items": []}
		StateLooks._events(st, int(says.beam), 0.0, -1, false, 0, 0, Transform3D.IDENTITY, false, got.items)
		StateLooks._events(st, int(says.take), 0.0, -1, false, 0, 0, Transform3D.IDENTITY, false, taking.items)
		_say(int(says.beam) > 0 and not got.items.is_empty() and says.hang >= 0.5 and (int(says.land) > 0) == (q > 0),
			"quality %d: beam %d of %d parts, taking %d of %d, landing sound %d, flies %.2f s" % [q, says.beam, got.items.size(), says.take, taking.items.size(), says.land, says.hang])
	_say(Ground.of_quality(data, 3, 2).beam != Ground.of_quality(data, 3, 0).beam, "an ancestral legendary thing has a beam of its own: %d" % Ground.of_quality(data, 3, 2).beam)
	var amb := Amb.new()
	root.add_child(amb)
	var fight = load("res://viewer/combat.gd").new(st)
	fight.ambient = amb
	var ground = Ground.new()
	root.add_child(ground)
	var bag := Bag.new()
	ground.ambient = amb
	ground.combat = fight
	ground.inventory = bag
	ground._data = data
	var heard := []
	ground.taken.connect(func(what): heard.append(what))
	_say(ground.put({"sno": 1, "name": "a sword", "quality": 3}, 7, Vector3(5, 5, 1)) and ground.things().is_empty(), "a thing flies: nothing to take yet")
	for i in 40:
		ground.tick(0.02, null)
	_say(ground.things().size() == 1 and ground.bodies().size() == 1 and ground.bodies()[0][0].shows.has("fx155611"), "it lies in its beam: %s" % [ground.bodies().map(func(b): return b[0])])
	var a: Dictionary = ground.things()[0]
	bag.room = false
	_say(not ground.take(a) and ground.things().size() == 1, "with no room in the bag it stays")
	bag.room = true
	_say(ground.take(a) and bag.has.size() == 1 and ground.things().is_empty() and heard.size() == 1 and int(heard[0].actor) == 7, "taken, it is in the bag and told of")
	_say(not ground.take(a) and bag.has.size() == 1, "it cannot be taken twice")
	for i in 120:
		ground.tick(0.02, null)
	_say(ground.bodies().is_empty(), "the effect of the taking ends")
	ground.put({"sno": 1, "name": "a ring", "quality": 0}, 7, Vector3.ZERO)
	amb.get_child(amb.get_child_count() - 1).free()
	ground.tick(0.02, null)
	_say(bag.has.size() == 2 and ground._lie.is_empty(), "what a world left behind had is in the bag")
	# a gem's record names a currency too (eCurrencyType): a thing all the same
	_say(not ground._by_itself({"fallen": {"id": 1, "kind": "gem", "currency": 5}}) and ground._by_itself({"fallen": {"currency": 0, "amount": 9}}), "a gem is no heap of a currency")
	# gold and the other currencies
	var Currency = load("res://viewer/ground_currency.gd")
	var all: Dictionary = data.currencies
	_say(all.size() > 70 and all[0].auto and not all[16].auto, "%d currencies lie on the ground; gold is taken by walking, a prism is not" % all.size())
	var heaps := [3, 100, 250, 300, 5000].map(func(n): return Currency.heap(all, 0, n))
	_say(heaps[0] == heaps[1] and heaps.slice(1).size() == 4 and heaps[1] != heaps[2] and heaps[2] != heaps[3] and heaps[3] != heaps[4], "gold's heaps by the amount: %s" % str(heaps))
	var none := []
	for c in all:
		for h in all[c].heaps:
			if int(Currency.of_item(st, int(h[1])).actor) <= 0:
				none.append("%d:%d" % [c, h[1]])
	_say(none.size() < all.size() / 10, "currencies whose item has nothing to lie there: %s" % str(none))
	var says: Dictionary = Currency.of_item(st, heaps[0])
	_say(says.place == 4 and says.flying > 0 and says.trail > 0 and says.still != 0 and says.still_after == 2.0 and says.taken.size() == 1, "a heap of gold: %s" % str(says))
	for id in [says.trail, says.actor, says.taken[0], data.currency_takes[4]] + data.trails:
		var parts := []
		StateLooks._events(st, int(id), 0.0, -1, false, 0, 0, Transform3D.IDENTITY, false, parts)
		_say(not parts.is_empty(), "%d is seen or heard: %d parts" % [int(id), parts.size()])
	_say(data.greater > 0 and Ground.greater_sound(data, {"quality": 3, "affixes": [{"is_greater_affix": true}]}) == data.greater
		and Ground.greater_sound(data, {"quality": 5, "affixes": [{"is_greater_affix": true}]}) == data.greater_mythic and Ground.greater_sound(data, {"affixes": [{}]}) == -1,
		"a greater affix has its sound: %d, on a mythic thing %d" % [data.greater, data.greater_mythic])
	var item_info: Dictionary = load("res://viewer/item_sound.gd").read(st, heaps[0])
	_say(int(item_info.landing) > 0 and int(item_info.pickup) > 0, "the heap's own sounds: %s" % str(item_info))
	ground._models[heaps[0]] = {"says": says}
	heard.clear()
	var hero := Node3D.new()
	root.add_child(hero)
	hero.position = Vector3(60, 60, 0)
	_say(ground.put_currency(0, 40, 7, Vector3.ZERO), "gold falls")
	for i in 60:
		ground.tick(0.02, hero)
	_say(ground.things().is_empty() and ground._lie.size() == 1 and bag.purse.is_empty() and ground.bodies()[0][0].shows.has("fx%d" % says.actor), "it lies there, not for a click, and shines")
	for i in 80:
		ground.tick(0.02, hero)
	_say(ground._lie[0].get("still", false), "its coins lie still after two seconds")
	hero.position = ground._lie[0].node.position + Vector3(2, 0, 0)
	ground.tick(0.02, hero)
	_say(bag.purse.get(0, 0) == 40 and ground._lie.is_empty() and heard.size() == 1 and heard[0].gold == 40, "the hero walks by: %s, told %s" % [str(bag.purse), str(heard)])
	_say(ground.bodies().size() == 1 and ground.bodies()[0][0].shows.size() == 2, "taken with its two effects: %s" % str(ground.bodies()[0][0].shows.keys()))
	ground.put_currency(16, 1, 7, hero.position)
	ground._models[Currency.heap(all, 16, 1)] = {"says": Currency.of_item(st, Currency.heap(all, 16, 1))}
	for i in 60:
		ground.tick(0.02, hero)
	_say(ground.things().size() == 1 and ground.take(ground.things()[0]) and bag.purse.get(16, 0) == 1, "a prism waits for the hero's hand")
	ground.put_currency(0, 5, 7, Vector3.ZERO)
	amb.get_child(amb.get_child_count() - 1).free()
	ground.tick(0.02, hero)
	_say(bag.purse[0] == 45, "gold left with its world is in the purse")
	# what a chest leaves
	var before: int = ground._lie.size()
	var goods := {"gold": 30, "items": [{"sno": 1, "name": "a helm", "quality": 2}, {"sno": 1, "name": "a belt", "quality": 1}]}
	var rest: Dictionary = Ground.leave(goods, 9, Vector3(3, 3, 0))
	_say(int(rest.gold) == 0 and (rest.items as Array).is_empty() and ground._lie.size() == before + 3 and int(goods.gold) == 30, "a chest's gold and things lie beside it")
	root.remove_child(ground)
	ground.ambient = null
	rest = Ground.leave(goods, 9, Vector3.ZERO)
	_say(int(rest.gold) == 30 and (rest.items as Array).size() == 2, "where nothing can lie they come back to the one who gives")
	ground.ambient = amb
	root.add_child(ground)
	# its models, as the game's worker makes them
	var game: Node = root.get_node("Game")
	var view = load("res://viewer/scenes.gd").new()
	var thrown = load("res://viewer/thrown.gd")
	for h in heaps.slice(1):
		var its: Dictionary = Currency.of_item(st, h)
		var made := [thrown._read_one(view, game, fight, {"actor": its.flying, "look": 0}, 0, 256), thrown._read_one(view, game, fight, {"actor": its.actor, "look": 0}, 0, 256),
			thrown._read_one(view, game, fight, {"actor": its.actor, "look": its.still}, 0, 256)]
		_say(made.all(func(m): return m.get("made") is PackedScene) and made[1].has("anim"), "%d: models of the flight, the fall (%.1f s) and the rest" % [h, made[1].anim.length if made[1].has("anim") else 0.0])
	view.free()
	print("check: all well" if _bad == 0 else "check: failed")
	quit(0 if _bad == 0 else 1)
