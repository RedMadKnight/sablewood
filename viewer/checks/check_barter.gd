# The mercenaries' barter and the caches (docs/11_mercenaries.md ME6, ME7), with the game's records: no window, no world.
#   timeout 110 Godot --headless --path <repo> res://viewer/checks/check_barter.tscn -- <game dir> <definitions.json> [list]
# `list`: also what every cache's text is read as. NOT CHECKED here: how the shop's window looks, the worker's turn.
extends Node

const Rules = preload("res://viewer/rules.gd")
const Vendors = preload("res://viewer/vendors.gd")
const Items = preload("res://viewer/items.gd")
const Inventory = preload("res://viewer/inventory.gd")
const Mercenaries = preload("res://viewer/mercenaries.gd")
const Records = preload("res://viewer/mercenary_records.gd")
const Barter = preload("res://viewer/mercenary_barter.gd")
const Caches = preload("res://viewer/caches.gd")
const FAYIRA := "Merc_Hideout_NPC_Fayira"
const MARKS := 60

var good := 0
var bad := 0


func _say(ok: bool, what: String) -> void:
	good += int(ok)
	bad += int(not ok)
	print("%s  %s" % ["ok   " if ok else "FAILED", what])


func _name(s, g: Dictionary) -> String:
	return String(s.sno_info(int(g.sno)).get("name", ""))


class Play extends RefCounted:
	var inventory
	var progress = null


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("cannot open")
		get_tree().quit(2)
		return
	s.set_locale("plPL")
	Rules.for_now("mercenaries.auto_points", false)
	Caches.path(s, "plPL")
	var items := Items.new(s)
	var cls := 0
	for e in s.toc_entries(74):
		if String(e.name) == "Barbarian":
			cls = int(e.id)
	var v := Vendors.new(s, items)
	v.hero_class = cls
	v.hero_level = 60
	var inv := Inventory.new(s, items, cls, 60)
	var fay := -1
	for e in s.toc_entries(1):
		if String(e.name) == FAYIRA:
			fay = int(e.id)
	_barter(s, v, inv, fay, cls)
	_caches(s, items, inv, cls, args.has("list"))
	print("%d ok, %d failed" % [good, bad])
	get_tree().quit(1 if bad > 0 else 0)


func _barter(s, v, inv, fay: int, cls: int) -> void:
	var sv: Dictionary = v.service(fay)
	_say(int(sv.get("vendor_type", -1)) == Barter.TYPE and v.currency(fay) == MARKS, "the trader's record: a shop of the kind %d, paid in the currency %d" % [int(sv.get("vendor_type", -1)), v.currency(fay)])
	var m := Mercenaries.new()
	m.take(Records.read(s))
	var ups := []
	for c in m.book.classes:
		ups.append_array(c.upgrades)
	_say(ups.size() == 8 and ups.all(func(u): return int(u.tracked) > 0 and int(u.rank) in [5, 8]), "eight upgrades of the barter, two a class: %s" % ", ".join(ups.map(func(u): return "%s %d (rank %d, from level %d): %s" % [u["class"], u.step, u.rank, u.level, u.name])))
	_say(Barter.upgrades(m).is_empty() and not m.tracked(int(ups[0].tracked)) and m.owed_things().is_empty(), "no rapport: no upgrade, nothing owed")
	v.barter_upgrades = func(): return Barter.upgrades(m)
	v.cache_path = "user://check_barter_types.json"
	var goods: Array = v.stock(fay, 60, cls, 7)
	for g in goods:
		print("       %-45s q%d  %d  %s" % [String(g.name), int(g.quality), int(g.price), String((g.get("aspect", {}) as Dictionary).get("name", "")) if g.get("aspect") is Dictionary else ""])
	var priced := goods.all(func(g): return int(g.price) == int(g.record.nBaseCostCurrency) and int(g.record.eCurrencyType) == MARKS)
	_say(goods.size() >= 7 and priced, "%d goods, each at its record's own price in pale marks" % goods.size())
	_say(goods.all(func(g): return int(g.quality) >= 2 or _name(s, g).contains("Cache")) and goods.any(func(g): return int(g.quality) == 3 and g.get("aspect") is Dictionary and not (g.aspect as Dictionary).is_empty()), "the gear is rare or legendary, a legendary thing has its power")
	_say(goods.all(func(g): return _name(s, g).contains("Cache") or (g.classes as Array).has(cls)), "for the hero's class")
	m.gains(0, 20000.0)
	_say(Barter.upgrades(m).size() == (1 if m.level(0) < 8 else 2) and m.tracked(int(m.book.classes[0].upgrades[0].tracked)), "rank %d with %s: %d upgrade(s), their tracked reward counts" % [m.level(0), m.class_at(0).name, Barter.upgrades(m).size()])
	var caches := 0
	var more := 0
	for seed in range(100, 140):
		var g: Array = v.stock(fay, 60, cls, seed)
		more += g.size()
		caches += g.filter(func(x): return _name(s, x).begins_with("Mercenary_BarteringCache_")).size()
	_say(caches > 0 and caches < 80 and float(more) / 40.0 > 7.0, "forty draws with the upgrades: %.1f things each, %d of the class's caches among them" % [more / 40.0, caches])
	# buying, new goods for money
	var first: Dictionary = goods[0]
	_say(v.buy(fay, first, inv) == ("locked" if not v.unlocked(fay) else "money"), "without marks nothing is bought (open: %s)" % v.unlocked(fay))
	v.condition_check = func(_c): return true      # (the trader's own quest: not this check's)
	inv.add_currency(MARKS, int(first.price) + 100)
	_say(v.buy(fay, first, inv) == "" and int(inv.currencies[MARKS]) == 100 and not v.stock(fay, 60, cls, 7).has(first), "bought for %d marks; it left the offer" % int(first.price))
	var mine: Dictionary = inv.cells(0).filter(func(c): return not c.is_empty())[0]
	_say(v.price_sell(mine) > 0 and v.price_sell(mine) < 20000, "it can be sold for gold: %d" % v.price_sell(mine))
	var before: int = v.restock_seed(fay)
	_say(v.restock_now(fay, inv) == "" and int(inv.currencies[MARKS]) == 0 and v.restock_seed(fay) != before, "new goods for 100 marks (the record's uManualRestockCost)")
	_say(v.restock_now(fay, inv) == "money", "a second time: no marks")
	var w := Vendors.new(s, v.items)
	w.from_save(JSON.parse_string(JSON.stringify(v.to_save())))
	_say(w.restock_seed(fay) == v.restock_seed(fay), "the save keeps the paid restock")
	w.from_save({"play_seconds": 10.0})
	_say(w.restock_seed(fay) == 0, "a save without it loads")
	# the ranks' caches
	var owed: Array = m.owed_things()
	_say(owed.size() == range(1, m.level(0) + 1).filter(func(r): return r in [6, 7, 9, 10]).size() and not owed.is_empty(), "rank %d owes %d cache(s)" % [m.level(0), owed.size()])
	m.hand_over(0, int(owed[0][1]))
	var n := Mercenaries.new()
	n.take(m.book)
	n.from_save(JSON.parse_string(JSON.stringify(m.to_save())))
	_say(n.owed_things().size() == owed.size() - 1, "given once: the save keeps it")
	var old: Dictionary = JSON.parse_string(JSON.stringify(m.to_save()))
	for c in old.classes:
		c.erase("given")
	n.from_save(old)
	_say(n.owed_things().size() == owed.size(), "an older save is owed them all")


func _caches(s, items, inv, cls: int, list: bool) -> void:
	var words := Caches.words(s)
	var read := 0
	var kinds := {}
	for k in words.said:
		var p := Caches.parts_of(words, int(k))
		read += int(not p.is_empty())
		if list:
			var line := "       %s -> %s" % [String(words.said[k]).replace("\n", " ").left(150), ", ".join(p.map(func(x): return "%s %s" % [x.what, str(x.get("word", x.get("item", str(x.get("slots", "")) + " q%s c%s" % [x.get("quality", ""), x.get("category", "")])))]))]
			if not kinds.has(line):
				kinds[line] = true
				print(line)
	_say(read > words.said.size() / 2, "%d of %d texts that say what is inside are read" % [read, words.said.size()])
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var failed := []
	var told := 0
	for e in s.toc_entries(73):
		var n := String(e.name)
		if not (n.begins_with("Mercenary_Rapport_") or n.begins_with("Mercenary_Bartering_Default") or n in ["Mercenary_BarteringCache_ShieldBearer_Aspect_Defensive_01", "Mercenary_BarteringCache_ShieldBearer_Material_01",
				"Mercenary_BarteringCache_BerserkerCrone_Aspect_Movement_01", "Mercenary_BarteringCache_BerserkerCrone_Material_03", "Mercenary_BarteringCache_BountyHunter_Aspect_Utility_01",
				"Mercenary_BarteringCache_BountyHunter_BossSummoning_01", "Mercenary_BarteringCache_CursedChild_Aspect_Resource_01", "Mercenary_BarteringCache_CursedChild_Material_04"]):
			continue
		var parts := Caches.parts_of(words, int(e.id))
		var got := Caches.fill(items, words, parts, 60, cls, rng)
		told += 1
		print("       %s: %s | %s %s" % [n, String(words.said.get(str(int(e.id)), "")).strip_edges(), ", ".join(got.things.map(func(t): return "%s x%d" % [t.name, maxi(1, int(t.get("count", 1)))])), str(got.money)])
		if got.things.is_empty() and got.money.is_empty():
			failed.append(n)
		for p in parts:
			if p.what == "gear" and int(p.category) >= 0:
				for t in got.things:
					if int(items._aspect_affixes[int(t.aspect.sno)].eCategory) != int(p.category):
						failed.append("%s: %s" % [n, t.name])
	_say(failed.is_empty() and told >= 20, "%d caches of the mercenaries hold what their texts say%s" % [told, "" if failed.is_empty() else ": NOT " + str(failed)])
	# in the bag
	var c := Caches.new()
	var play := Play.new()
	play.inventory = inv
	c.play = play
	c.all = words
	var cache: Dictionary = {}
	for e in s.toc_entries(73):
		if String(e.name) == "Mercenary_Rapport_ShieldBearer_Cache_Item_03":
			cache = items.roll(int(e.id), 60, 1)
	_say(cache.size() > 0 and inv.tab_of(cache) >= 0 and String(s.sno_info(int(cache.type)).name).ends_with(Caches.ENDING), "a cache lies in the bag")
	var got := Caches.fill(items, words, Caches.parts_of(words, int(cache.sno)), 60, cls, rng)
	var free: int = inv.free_cells(0)
	_say(c.hand(cache, got) and inv.free_cells(0) == free - got.things.filter(func(t): return inv.tab_of(t) == 0).size(), "what was in it is in the bag")
	while inv.free_cells(0) > 1:
		inv.add(items.roll(int(got.things[-1].sno), 60, rng.randi()), 1)
	_say(not c.hand(cache, got) and inv.free_cells(0) == 0, "a full bag: the cache comes back closed")
	c.free()
