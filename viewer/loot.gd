# What a kill leaves the hero. OURS throughout: in the game the server draws a monster's loot,
# and the client's files do not hold the draw: an actor's ptMonsterData[0].snoTreasureClass
# (the warg's 1252014) names a record of group 52 that is not in the client's table of contents,
# and the balance table LootDistribution (1335) is empty there. So this stands in for it,
# locally, with the game's own items:
#   - gold: GOLD_CHANCE of the kills leave GOLD_LEAST..GOLD_MOST gold, times the hero's level;
#   - a thing: ITEM_CHANCE of the kills leave one item, drawn as a shop's goods are (vendors.gd
#     draw: an item of KINDS the hero's class may use at his level, its quality by the shops'
#     weights, made at his level by items.roll);
#   - nothing from one whose record names no treasure class (combat.gd gives: walls, barricades), nor from one a monster called;
#   - a healing charge: loot.potion_chance of the kills (the game drops potion charges too);
#   - where it goes: gold lies in a heap till the hero walks by (ground_loot.gd; without `ground` or by the rule
#     loot.gold_to_purse straight into the purse); the thing straight into the bag when there is room, and it is lost when there is
#     none. With `ground` (ground_loot.gd) the thing lies where the kill was, in its beam, till the hero takes it.
# The draws come from one generator seeded by the game in play, so a save does not repeat them.
#
# A thing's records are read by the game's worker (Game.run), never on the main thread beside it (reading.gd): a kill that
# leaves a thing, a gem or a rune is drawn by the worker's next job and falls when that job ends. The kills after it wait
# their turn, so the same seed gives the same things however long the worker was at something else, and none is lost: also
# not while the list of all items is still being read. Gold comes at once unless an earlier kill waits.
#
#   var loot := Loot.new(vendors, inventory, class_sno)
#   combat.killed.connect(func(a): loot.on_killed(a, hero.level))
#   loot.dropped(actor, gold, item)      for the HUD: what a kill gave ({} when no thing); a kill's gold and its thing may come apart
#   loot.settle()                        before the last save: what is still to come is handed over now
extends RefCounted

signal dropped(actor: int, gold: int, item: Dictionary)

const DungeonAffixes = preload("res://viewer/dungeon_affixes.gd")
const Rules = preload("res://viewer/rules.gd")
const Gems = preload("res://viewer/gems.gd")
# ours, kept in rules.gd (section "loot"), read at each kill
var GOLD_CHANCE: float:
	get: return Rules.num("loot.gold_chance", 0.6)
var GOLD_LEAST: int:          # at level 1
	get: return Rules.whole("loot.gold_least", 2)
var GOLD_MOST: int:           # at level 1
	get: return Rules.whole("loot.gold_most", 6)
var ITEM_CHANCE: float:
	get: return Rules.num("loot.item_chance", 0.12)
const KINDS := ["weapon", "offhand", "armor", "jewelry"]   # items.gd kinds a monster may leave (ours)

var vendors
var items = null         # items.gd, for drop(); null: the shops' draw (vendors.draw)
var inventory
var ground = null        # ground_loot.gd: a thing lies where the kill was till the hero takes it; null: into the bag at once
var class_sno := -1
var rng := RandomNumberGenerator.new()   # the worker's while _drawing is not null
var given_gold := 0      # since the scene began (for checks)
var given_items := 0
var given_potions := 0

var _waiting: Array = []     # kills not drawn yet, in their order: {monster, level, gold (when given already)}
var _drawing = null          # the worker's job: {kills, left: what each leaves, whole: all of them drawn}


func _init(p_vendors, p_inventory, p_class_sno: int) -> void:
	vendors = p_vendors
	inventory = p_inventory
	class_sno = p_class_sno
	rng.randomize()


func on_killed(a: Dictionary, level: int) -> void:
	if a.has("summoned_by") and not Rules.flag("fight.cast_summons_give", false):      # OURS: one that a monster called leaves nothing
		return
	if a.get("no_loot", false) and Rules.flag("fight.spawner_says", true):      # its spawner's record: fSpawnedMonstersGiveLoot 0
		return
	if not bool(a.get("gives", true)) and Rules.flag("loot.by_record", true):      # its record names no treasure class (combat.gd gives)
		return
	if not DungeonAffixes.gives(a):
		return
	var kill := {"monster": {"actor": int(a.get("actor", -1))}, "level": maxi(1, level)}
	if a.has("rarity"):
		kill.monster["rarity"] = a.rarity
	if is_instance_valid(a.get("node")) and a.node is Node3D:
		kill["at"] = (a.node as Node3D).position
	if a.get("loot_sure", false) and Rules.flag("loot.by_record", true):      # its record: bForceLootDropOnDeath (HYPOTHESIS: a thing falls for certain)
		kill["forced"] = true
	kill["sure"] = _worker() != null      # its thing waits for the list of all items; with no worker there is none without the list
	if not waits():
		# the gold's draw comes first and reads nothing, so it never waits behind the kill's own thing
		kill["gold"] = _draw_gold(kill.level)
		if not kill.sure or not (kill.has("forced") or _asks_records()):
			_hand(kill, _draw_kill(kill))
			return
		if int(kill.gold) > 0:
			_hand(kill, {"gold": kill.gold})
			kill["gold"] = 0
	_waiting.append(kill)
	_next()


## Whether a kill's things are still to come.
func waits() -> bool:
	return _drawing != null or not _waiting.is_empty()


## Hands over all that is still to come, here and now: for the play's end, before the last save. Waits for the worker's job.
func settle() -> void:
	if not waits():
		return
	var worker := _worker()
	if worker != null:
		worker.wait_worker()      # from here on nobody else reads: its next job cannot begin before this returns
	if _drawing != null and bool(_drawing.get("whole", false)):
		_done(_drawing)
	if _drawing == null and not _waiting.is_empty():
		if items != null and items.has_method("index_step"):
			items.index_step(-1)
		var kills := _waiting
		_waiting = []
		for kill in kills:
			_hand(kill, _draw_kill(kill))


# The game's worker (Game.run), when it reads the storage our things come from; null in a check with a storage of its own:
# there everything is drawn at the kill. No autoload is named, as in reading.gd.
func _worker() -> Node:
	var loop = Engine.get_main_loop()
	var game: Node = loop.root.get_node_or_null("Game") if loop is SceneTree and loop.root != null else null
	if game == null or items == null or not game.has_method("wait_worker") or game.storage == null or game.storage != items.storage:
		return null
	return game


# Whether the kill's things need the records: the same draws made ahead by a copy of the generator, up to the first that
# leaves something. Most kills leave gold or nothing, and those never wait.
func _asks_records() -> bool:
	var ahead := RandomNumberGenerator.new()
	ahead.state = rng.state
	return ahead.randf() < ITEM_CHANCE or Gems.leaves(ahead)


# The kills that wait are drawn by the worker's next job, all of them, once the list of all items is read.
func _next() -> void:
	if _drawing != null or _waiting.is_empty():
		return
	var worker := _worker()
	if worker == null:
		settle()
		return
	if not worker.busy_changed.is_connected(_turn):
		worker.busy_changed.connect(_turn)
	if not items.index_ready() or worker.busy:       # (asked so, a long job ends early)
		return
	var job := {"kills": _waiting, "left": [], "whole": false}
	_waiting = []
	_drawing = job
	var work := func():
		for kill in job.kills:
			job.left.append(_draw_kill(kill))
		job["whole"] = true
		return job
	if not worker.run(work, _done):
		_waiting = job.kills
		_drawing = null


# The worker's job began or ended (Game.busy_changed; the end is told before the next job starts).
func _turn(is_busy: bool) -> void:
	if not is_busy:
		_next()
	elif _drawing == null and not _waiting.is_empty() and items.index_ready():
		var worker := _worker()
		if worker != null and worker.busy:           # the question is the wish: that job lets others in sooner
			return


func _done(job) -> void:
	if not is_same(job, _drawing):
		return                                         # settle() took it already
	_drawing = null
	for i in (job.kills as Array).size():
		_hand(job.kills[i], job.left[i])
	if _waiting.is_empty():
		var worker := _worker()
		if worker != null and worker.busy_changed.is_connected(_turn):
			worker.busy_changed.disconnect(_turn)
	else:
		_next()


func _draw_gold(level: int) -> int:
	return roundi(rng.randi_range(GOLD_LEAST, GOLD_MOST) * level * (1.0 + DungeonAffixes.more("gold"))) if rng.randf() < GOLD_CHANCE else 0


# What a kill leaves: {gold, item, gem, potion}. By the worker or, with none, here; nothing of the hero's is touched. The
# order of the draws is the generator's order: another order gives other things for the same seed.
func _draw_kill(kill: Dictionary) -> Dictionary:
	var level := int(kill.level)
	var out := {"gold": int(kill.gold) if kill.has("gold") else _draw_gold(level), "item": {}, "gem": {}}
	var listed: bool = kill.sure or (items != null and items.has_method("index_ready") and items.index_ready())
	if rng.randf() < ITEM_CHANCE or kill.has("forced"):
		# the thing: items.gd drop() (its own rules "items.drop_*": kind, quality, class; the
		# monster's "rarity", when it carries one, raises the better qualities). Without items (a
		# check): the shops' draw.
		if items != null and items.has_method("drop"):
			if listed:
				out["item"] = items.drop(level, kill.monster, class_sno, int(rng.randi() & 0x7fffffff))
				Gems.give_sockets(items, out.item, rng)
		elif vendors != null and vendors.has_method("draw"):
			out["item"] = vendors.draw(KINDS, level, class_sno, rng)
	# a gem beside the thing (ours: gems.gd)
	if listed:
		out["gem"] = Gems.draw(items, level, rng)
	out["potion"] = rng.randf() < Rules.num("loot.potion_chance", 0.1) * maxf(0.0, 1.0 + DungeonAffixes.more("potions"))
	return out


# Gives the hero what a kill left him.
func _hand(kill: Dictionary, left: Dictionary) -> void:
	var actor := int(kill.monster.actor)
	var gold := int(left.get("gold", 0))
	var item: Dictionary = left.get("item", {})
	var gem: Dictionary = left.get("gem", {})
	given_gold += gold
	if gold > 0 and ground != null and is_instance_valid(ground) and kill.has("at") and not Rules.flag("loot.gold_to_purse", false) \
			and ground.put_currency(0, gold, actor, kill.at):
		print("loot: %d leaves %d gold on the ground" % [actor, gold])
		gold = 0
	if gold > 0 and inventory != null:
		inventory.add_currency(inventory.CURRENCY_GOLD, gold)
	# (once taken it is told of: prologue.gd passes ground_loot.gd's `taken` on as `dropped`)
	var lies := ground != null and is_instance_valid(ground) and kill.has("at") and not Rules.flag("loot.items_to_bag", false)
	if lies and not item.is_empty() and ground.put(item, actor, kill.at):
		print("loot: %d leaves %s on the ground" % [actor, String(item.get("name", "?"))])
		item = {}
	if lies and not gem.is_empty() and ground.put(gem, actor, kill.at):
		print("loot: %d leaves the gem %s on the ground" % [actor, String(gem.get("name", "?"))])
		gem = {}
	if not item.is_empty() and inventory != null:
		if int(inventory.add(item)) == 0:   # add() returns what did not fit
			given_items += 1
		else:
			print("loot: no room in the bag for %s" % String(item.get("name", "?")))
			item = {}
	if not gem.is_empty() and inventory != null and int(inventory.add(gem, 1)) == 0:
		given_items += 1
		print("loot: %d leaves the gem %s" % [actor, String(gem.get("name", "?"))])
		if item.is_empty():
			item = gem
	# a healing charge (ours: loot.potion_chance of the kills, taken at once when the hero has room)
	if bool(left.get("potion", false)) and inventory != null and inventory.has_method("add_potions"):
		if int(inventory.add_potions(1)) > 0:
			given_potions += 1
			print("loot: %d leaves a healing charge (%d of %d)" % [actor, int(inventory.potions), int(inventory.potions_max)])
	if gold > 0 or not item.is_empty():
		print("loot: %d leaves %d gold%s" % [actor, gold, (" and " + String(item.get("name", "?"))) if not item.is_empty() else ""])
		dropped.emit(actor, gold, item)
