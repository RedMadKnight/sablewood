# What a kill leaves the hero. OURS throughout: in the game the server draws a monster's loot,
# and the client's files do not hold the draw: an actor's ptMonsterData[0].snoTreasureClass
# (the warg's 1252014) names a record of group 52 that is not in the client's table of contents,
# and the balance table LootDistribution (1335) is empty there. So this stands in for it,
# locally, with the game's own items:
#   - gold: GOLD_CHANCE of the kills leave GOLD_LEAST..GOLD_MOST gold, times the hero's level;
#   - a thing: ITEM_CHANCE of the kills leave one item, drawn as a shop's goods are (vendors.gd
#     draw: an item of KINDS the hero's class may use at his level, its quality by the shops'
#     weights, made at his level by items.roll);
#   - a healing charge: loot.potion_chance of the kills (the game drops potion charges too);
#   - where it goes: gold straight into the purse (the game picks gold up when the hero walks
#     over it); the thing straight into the bag when there is room, and it is lost when there is
#     none. Nothing lies on the ground yet (the game's dropped things are actors of their own,
#     with a beam and a name plate: not made here).
# The draws come from one generator seeded by the game in play, so a save does not repeat them.
#
#   var loot := Loot.new(vendors, inventory, class_sno)
#   combat.killed.connect(func(a): loot.on_killed(a, hero.level))
#   loot.dropped(actor, gold, item)      for the HUD: what a kill gave ({} when no thing)
extends RefCounted

signal dropped(actor: int, gold: int, item: Dictionary)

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
var class_sno := -1
var rng := RandomNumberGenerator.new()
var given_gold := 0      # since the scene began (for checks)
var given_items := 0
var given_potions := 0


func _init(p_vendors, p_inventory, p_class_sno: int) -> void:
	vendors = p_vendors
	inventory = p_inventory
	class_sno = p_class_sno
	rng.randomize()


func on_killed(a: Dictionary, level: int) -> void:
	var actor := int(a.get("actor", -1))
	var gold := 0
	var item := {}
	if rng.randf() < GOLD_CHANCE:
		gold = rng.randi_range(GOLD_LEAST, GOLD_MOST) * maxi(1, level)
		if inventory != null:
			inventory.add_currency(inventory.CURRENCY_GOLD, gold)
		given_gold += gold
	if rng.randf() < ITEM_CHANCE:
		# the thing: items.gd drop() (its own rules "items.drop_*": kind, quality, class; the
		# monster's "rarity", when it carries one, raises the better qualities). While the list
		# of all items is still being read (items.index_ready()) the kill leaves no thing: the
		# draw would read it on the main thread. Without items (a check): the shops' draw.
		if items != null and items.has_method("drop"):
			if items.index_ready():
				item = items.drop(maxi(1, level), a, class_sno, int(rng.randi() & 0x7fffffff))
				Gems.give_sockets(items, item, rng)
		elif vendors != null and vendors.has_method("draw"):
			item = vendors.draw(KINDS, maxi(1, level), class_sno, rng)
	if true:
		if not item.is_empty() and inventory != null:
			if Rules.flag("loot.items_to_bag", true) and int(inventory.add(item)) == 0:   # add() returns what did not fit
				given_items += 1
			else:
				print("loot: no room in the bag for %s" % String(item.get("name", "?")))
				item = {}
	# a gem beside the thing (ours: gems.gd)
	var gem: Dictionary = Gems.draw(items, maxi(1, level), rng) if items != null and items.has_method("index_ready") and items.index_ready() else {}
	if not gem.is_empty() and inventory != null and int(inventory.add(gem, 1)) == 0:
		given_items += 1
		print("loot: %d leaves the gem %s" % [actor, String(gem.get("name", "?"))])
		if item.is_empty():
			item = gem
	# a healing charge (ours: loot.potion_chance of the kills, taken at once when the hero has room)
	if rng.randf() < Rules.num("loot.potion_chance", 0.1) and inventory != null and inventory.has_method("add_potions"):
		if int(inventory.add_potions(1)) > 0:
			given_potions += 1
			print("loot: %d leaves a healing charge (%d of %d)" % [actor, int(inventory.potions), int(inventory.potions_max)])
	if gold > 0 or not item.is_empty():
		print("loot: %d leaves %d gold%s" % [actor, gold, (" and " + String(item.get("name", "?"))) if not item.is_empty() else ""])
		dropped.emit(actor, gold, item)
