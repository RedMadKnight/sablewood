extends RefCounted
## Where gems and sockets come from. OURS throughout: in the game the server draws them, and the client's
## files hold neither how many sockets a dropped thing has nor what leaves a gem.
##
##   Gems.give_sockets(items, thing, rng)          a dropped thing's sockets: each of the most it may hold
##                                                 (items.max_sockets) is there by loot.socket_chance
##   Gems.draw(items, level, rng) -> Dictionary    a gem a kill leaves by loot.gem_chance, else a rune
##                                                 (runes.gd draw), {} when none
##   Gems.leaves(rng) -> bool                      whether that draw leaves something; reads nothing
##
## From the records: the gems are the items of the type named "Gem" (group 98); the level one asks for is its
## nExplicitRequiredLevel; its kind and step are its record's name (Gem_Ruby_03: the ruby's third).
## OURS: a kill leaves the steps from loot.gem_first_step to loot.gem_last_step the hero's level allows, each
## loot.gem_step_share as often as the one before it; the kinds alike; a kind of a single step (Gem_Mythic)
## is left out. The steps above are the jeweller's to make.

const Rules = preload("res://viewer/rules.gd")
const Runes = preload("res://viewer/runes.gd")
const GROUP_ITEM_TYPES := 98
const GEM_TYPE := "Gem"

static var _kinds := {}                      # kind -> {step: [item SNO, level it asks for]}; whole or empty
static var _lock := Mutex.new()


## The gems by kind and step; read once, with the end of the list of all items (items.index_step(), by the worker).
static func kinds(items) -> Dictionary:
	_lock.lock()
	var known := _kinds
	_lock.unlock()
	if known.is_empty() and items.index_ready():
		var made := {}
		var type := -1
		for e in items.storage.toc_entries(GROUP_ITEM_TYPES):
			if String(e.name) == GEM_TYPE:
				type = int(e.id)
		for e in items._index:
			if type > 0 and int(e[1]) == type:
				var parts := String(items.storage.sno_info(int(e[0])).get("name", "")).split("_")
				if parts.size() == 3 and parts[2].is_valid_int():
					(made.get_or_add(parts[1], {}) as Dictionary)[int(parts[2])] = [int(e[0]), int(e[6])]
		for k in made.keys():
			if (made[k] as Dictionary).size() < 2:
				made.erase(k)
		_lock.lock()
		_kinds = made
		_lock.unlock()
		known = made
	return known


static func give_sockets(items, thing: Dictionary, rng: RandomNumberGenerator) -> void:
	if thing.is_empty():
		return
	for i in int(items.max_sockets(thing)):
		if rng.randf() < Rules.num("loot.socket_chance", 0.35):
			items.add_socket(thing)


## The first draws of draw() and of runes.gd draw(), in their order.
static func leaves(rng: RandomNumberGenerator) -> bool:
	return rng.randf() < Rules.num("loot.gem_chance", 0.08) or rng.randf() < Rules.num("loot.rune_chance", 0.03)


static func draw(items, level: int, rng: RandomNumberGenerator) -> Dictionary:
	if rng.randf() >= Rules.num("loot.gem_chance", 0.08):
		return Runes.draw(items, level, rng)
	var all := kinds(items)
	if all.is_empty():
		return {}
	var steps: Dictionary = all[all.keys()[rng.randi_range(0, all.size() - 1)]]
	var fit: Array = []                      # [item SNO, weight]
	var total := 0.0
	var weight := 1.0
	for step in range(Rules.whole("loot.gem_first_step", 2), Rules.whole("loot.gem_last_step", 5) + 1):
		if steps.has(step) and int(steps[step][1]) <= level:
			fit.append([int(steps[step][0]), weight])
			total += weight
			weight *= Rules.num("loot.gem_step_share", 0.35)
	var at := rng.randf() * total
	for f in fit:
		at -= float(f[1])
		if at < 0.0 or f == fit[-1]:
			return items.roll(int(f[0]), level, 0)
	return {}
