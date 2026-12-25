# A check of viewer/vendors.gd (and, with a window, viewer/ui_vendor.gd).
#   godot [--headless] --path . --script res://viewer/vendors_check.gd -- <game> <defs> [L<locale>] [C<class sno>] [actor sno ...]
# With no actor given: the prologue's two persons of the inn and one craftsman of a town.
# Printed for each: what its records say (kind, category, name, mark, the shop's record), its
# goods with prices for a hero of level 1 and of level 20, a purchase, a sale and a buy-back
# tried on a bag, a healer's doing, a craftsman's services and their first recipes.
# With a window (not --headless) the screen is opened for the first shop and for the first
# craftsman and saved as res://scratch/vendors_<actor>.png.
extends SceneTree

var VendorsScript = null
var UiVendorScript = null

const DEFAULT_ACTORS := ["NPC_Frac_Prologue_Vendor_Weapons", "NPC_Frac_Prologue_Vendor_Potions", "TWN_Frac_Nevesk_Service_Healer", "TWN_Frac_Nevesk_Crafter_Blacksmith",
	"TWN_Frac_Nostrava_Crafter_Blacksmith", "TWN_Scos_Cerrigar_Crafter_Jeweler", "TWN_Scos_Cerrigar_Crafter_Occultist", "TWN_Scos_Cerrigar_Crafter_Alchemist", "TWN_Scos_Cerrigar_Vendor_Gambler", "Stash"]
const RECIPES_SHOWN := 6

var failed := 0


# The windows name Game, which stands only after _initialize: the scripts are loaded in _run.
func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	VendorsScript = load("res://viewer/vendors.gd")
	UiVendorScript = load("res://viewer/ui_vendor.gd")
	var a := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if a.size() < 2 or s == null or not s.open(a[0]) or not s.load_definitions(a[1]):
		print("vendors_check: <game> <defs> [L<locale>] [C<class sno>] [actor sno ...]")
		quit(1)
		return
	var class_sno := 0
	var actors: Array = []
	for i in range(2, a.size()):
		var arg := String(a[i])
		if arg.begins_with("L"):
			s.set_locale(arg.substr(1))
		elif arg.begins_with("C"):
			class_sno = int(arg.substr(1))
		elif arg.is_valid_int():
			actors.append(int(arg))
	var t0 := Time.get_ticks_msec()
	var items = load("res://viewer/items.gd").new(s)
	if class_sno == 0:
		for en in s.toc_entries(74):
			if items.class_index(int(en.id)) >= 0:
				class_sno = int(en.id)
				break
	if actors.is_empty():
		var want := {}
		for n in DEFAULT_ACTORS:
			want[n] = -1
		for en in s.toc_entries(1):
			if want.has(String(en.name)):
				want[String(en.name)] = int(en.id)
		for n in DEFAULT_ACTORS:
			if int(want[n]) > 0:
				actors.append(int(want[n]))
			else:
				print("no actor named %s" % n)
	var vendors = VendorsScript.new(s, items)
	# the list of items by type is read a part per call (the play: one part per frame) and kept on the disk
	vendors.cache_path = "user://vendors_check_types.json"
	DirAccess.remove_absolute(vendors.cache_path)
	var tw := Time.get_ticks_msec()
	var steps := 0
	var longest := 0
	while true:
		var ts := Time.get_ticks_usec()
		var whole: bool = vendors.warm(5000)
		longest = maxi(longest, Time.get_ticks_usec() - ts)
		steps += 1
		if whole:
			break
	print("vendors_check: items by type read in %d steps, %d ms in all, the longest step %.1f ms, %d types" % [steps, Time.get_ticks_msec() - tw, longest / 1000.0, vendors._type_items.size()])
	var second = VendorsScript.new(s, items)
	second.cache_path = vendors.cache_path
	tw = Time.get_ticks_msec()
	second.warm(0)
	var at_once: bool = second._warm_done
	print("vendors_check: the same from the disk: %s in %d ms" % [str(at_once), Time.get_ticks_msec() - tw])
	_expect("the list kept on the disk is read whole in one step and is the same", at_once and second._type_items.size() == vendors._type_items.size() and vendors._type_items.keys().all(func(k): return second._type_items.get(k, []) == vendors._type_items[k]))
	# what a craftsman's window reads at its first opening, with and without the reading ahead
	# (vendors.prime, in the play a part per job of the worker)
	for primed in [false, true]:
		var v = VendorsScript.new(s, items)
		v.cache_path = vendors.cache_path
		v.warm(0)
		var tp := Time.get_ticks_msec()
		var parts := 0
		var longest_part := 0
		while primed:
			var ts := Time.get_ticks_usec()
			var done: bool = v.prime(20, class_sno, 40000)
			longest_part = maxi(longest_part, Time.get_ticks_usec() - ts)
			parts += 1
			if done:
				break
		var read_ahead := Time.get_ticks_msec() - tp
		for actor in actors:
			if v.category(actor) != "crafter":
				continue
			var ts := Time.get_ticks_usec()
			var list: Array = v.services(actor)
			var t_services := Time.get_ticks_usec() - ts
			ts = Time.get_ticks_usec()
			for one in list:
				if String(one.kind) in ["add_socket", "unsocket"]:
					v.service_recipe(one)
				else:
					v.recipes(one)
			print("vendors_check: %s: %s opens with the services read in %.1f ms and the tabs' recipes in %.1f ms" % ["read ahead (%d parts, %d ms, the longest %.0f ms)" % [parts, read_ahead, longest_part / 1000.0] if primed else "not read ahead", String(s.sno_info(actor).get("name", "?")), t_services / 1000.0, (Time.get_ticks_usec() - ts) / 1000.0])
	print("vendors_check: class %s (%d), %d actors, set up in %d ms" % [items.class_name_of(class_sno), class_sno, actors.size(), Time.get_ticks_msec() - t0])
	var first_shop := -1
	var first_crafter := -1
	for actor in actors:
		_person(s, items, vendors, int(actor), class_sno)
		var cat: String = vendors.category(int(actor))
		if cat == "vendor" and first_shop < 0:
			first_shop = int(actor)
		if cat == "crafter" and first_crafter < 0:
			first_crafter = int(actor)
	print("\nvendors_check: %d failed" % failed)
	if DisplayServer.get_name() == "headless":
		quit(1 if failed > 0 else 0)
		return
	await _screens(s, items, vendors, class_sno, [first_shop, first_crafter])
	quit(1 if failed > 0 else 0)


func _expect(what: String, ok: bool) -> void:
	if not ok:
		failed += 1
	print("  %s %s" % ["ok  " if ok else "FAIL", what])


func _person(s, items, vendors, actor: int, class_sno: int) -> void:
	var sv: Dictionary = vendors.service(actor)
	print("\n===== %s (%d)" % [String(s.sno_info(actor).get("name", "?")), actor])
	if sv.is_empty():
		print("  offers nothing")
		return
	print("  kind %s, category %s, shown name \"%s\"" % [vendors.kind(actor), vendors.category(actor), vendors.shown_name(actor)])
	print("  service data: eServiceType %d, eVendorType %d, snoVendor %d, eCrafterType %d -> crafter %d, markup %.2f, reach %.1f m, ActorService %d" % [
		int(sv.service_type), int(sv.vendor_type), int(sv.vendor), int(sv.crafter_type), int(sv.crafter), float(sv.markup), float(sv.reach), int(sv.actor_service)])
	print("  mark %s, unlocked %s" % [str(vendors.mark(actor)), str(vendors.unlocked(actor))])
	for ev in ["greeting", "goodbye", "bought", "sold", "buyback", "crafted"]:
		var c: int = vendors.talk(actor, ev)
		if c > 0:
			print("  talk at %s: %s (%d)" % [ev, String(s.sno_info(c).get("name", "")), c])
	var names: Array = []
	for one in vendors.services(actor):
		names.append("%s%s%s" % [String(one.kind), "" if bool(one.unlocked) else " (locked)", "" if bool(one.get("active", true)) else " (inactive)"])
	print("  services: %s" % ", ".join(PackedStringArray(names)))
	match String(sv.category):
		"vendor":
			_shop(s, items, vendors, actor, class_sno)
		"healer":
			var inv = load("res://viewer/inventory.gd").new(s, items, class_sno, 1)
			inv.use_potion()
			var res: Dictionary = vendors.heal(actor, inv)
			print("  heal: %s" % str(res))
			_expect("the healer names its power and fills the charges", int(res.get("power", -1)) > 0 and int(inv.potions) == int(inv.potions_max))
		"crafter":
			_crafter(s, items, vendors, actor, class_sno)
		"stash":
			_stash(s, items, vendors, class_sno)


func _shop(s, items, vendors, actor: int, class_sno: int) -> void:
	print("  shop record: %s" % str(vendors.vendor(actor)))
	for level in [1, 20]:
		var t0 := Time.get_ticks_msec()
		var goods: Array = vendors.stock(actor, level, class_sno, 0)
		print("  goods at level %d (seed 0): %d in %d ms" % [level, goods.size(), Time.get_ticks_msec() - t0])
		for g in goods:
			print("    %-44s %-10s %-9s power %4d  buy %5d  sell %4d  (%d %s)" % [String(g.name), String(g.quality_name), String(g.slot),
				int(g.get("power", 0)), vendors.price_buy(g), vendors.price_sell(g), int(g.sno), String(s.sno_info(int(g.sno)).get("name", ""))])
	# prices: ours grow with the thing's power and quality; the shop asks more than it pays
	var low: Array = vendors.stock(actor, 1, class_sno, 0)
	var high: Array = vendors.stock(actor, 20, class_sno, 0)
	var dearer := true
	for g in low + high:
		# (a shop paid in another counter: its price and the gold it pays are not to be compared)
		if vendors.currency(actor) == 0 and vendors.price_sell(g) > 0 and vendors.price_buy(g) <= vendors.price_sell(g):
			dearer = false
	_expect("every piece of goods costs more than the shop pays for it", dearer)
	var sum_low := 0
	var sum_high := 0
	for g in low:
		sum_low += vendors.price_buy(g)
	for g in high:
		sum_high += vendors.price_buy(g)
	if vendors.currency(actor) == 0:   # a shop paid in another counter has one price (ours)
		_expect("goods of level 20 cost more than those of level 1 (%d > %d on average)" % [sum_high / maxi(1, high.size()), sum_low / maxi(1, low.size())],
			low.is_empty() or high.is_empty() or sum_high / high.size() > sum_low / low.size())
	# tooltips with a value slot left empty (GameText.MISSING) or a bare record name: examples for items.gd
	var marks := 0
	for seed in 6:
		for level in [1, 20, 60]:
			for g in vendors.stock(actor, level, class_sno, seed):
				for line in items.tooltip_lines(g):
					if (String(line).contains("\u2026") or String(line).contains("Skill_")) and marks < 12:
						marks += 1
						print("    tooltip mark: item %d %s (level %d, seed %d, quality %d): %s" % [int(g.sno), String(s.sno_info(int(g.sno)).get("name", "")), level, int(g.get("seed", 0)), int(g.quality), String(line)])
	print("  tooltip lines with an empty slot or a bare name: %d shown" % marks)
	var again: Array = vendors.stock(actor, 1, class_sno, 0)
	var other: Array = vendors.stock(actor, 1, class_sno, 1)
	var same := other.size() == again.size()
	for i in mini(other.size(), again.size()):
		if int(other[i].sno) != int(again[i].sno):
			same = false
	_expect("another seed gives other goods (a restock)", again.is_empty() or not same)
	if again.is_empty():
		print("  (no goods: nothing to buy)")
		return
	# a purchase, a sale and a buy-back on a bag of the class
	var inv = load("res://viewer/inventory.gd").new(s, items, class_sno, 1)
	var first: Dictionary = again[0]
	var price: int = vendors.price_buy(first, actor)
	_expect("without money the purchase is refused", vendors.buy(actor, first, inv) == "money")
	inv.add_currency(vendors.currency(actor), price + 100)
	var free_before: int = inv.free_cells(inv.tab_of(first))
	_expect("buy %s for %d: money left 100, one cell taken, it left the goods" % [String(first.name), price],
		vendors.buy(actor, first, inv) == "" and int(inv.currencies.get(vendors.currency(actor), 0)) == 100
		and inv.free_cells(inv.tab_of(first)) == free_before - 1 and not vendors.stock(actor, 1, class_sno, 0).has(first))
	var at := -1
	var cells: Array = inv.cells(inv.tab_of(first))
	for i in cells.size():
		if not (cells[i] as Dictionary).is_empty():
			at = i
	var gets: int = vendors.price_sell(inv.cell(inv.tab_of(first), at)) if at >= 0 else 0
	var gold_before: int = inv.gold()
	_expect("sell it back for %d (gold %d -> %d), it stands in the buy-back row" % [gets, gold_before, gold_before + gets],
		at >= 0 and vendors.sell(actor, inv, inv.tab_of(first), at) == "" and inv.gold() == gold_before + gets and vendors.buyback.size() == 1)
	_expect("buy it back for the same %d" % gets, vendors.buy_back(0, inv) == "" and inv.gold() == gold_before and vendors.buyback.is_empty())
	_shop_save(s, items, vendors, actor, class_sno, inv, int(inv.tab_of(first)))


# The shops' part of a save (vendors.gd to_save / from_save; opisy/zapis_gry.md p. 2.9 and 5):
# with a thing in the buy-back row, through the text a file holds and into new vendors.
func _shop_save(s, items, vendors, actor: int, class_sno: int, inv, tab: int) -> void:
	var text := func(v) -> String: return JSON.stringify(v, "", true, true)
	var at := -1
	for i in inv.cells(tab).size():
		if not inv.cell(tab, i).is_empty():
			at = i
	var sold: bool = at >= 0 and vendors.sell(actor, inv, tab, at) == ""
	vendors.tick(12.5)
	var part: Dictionary = vendors.to_save()
	var saved: String = text.call(part)
	print("  shops part: %d shops drawn, %d in the buy-back row, clock %.1f s, %d bytes" % [(part.get("stock", {}) as Dictionary).size(), (part.get("buyback", []) as Array).size(),
		float(part.get("play_seconds", 0.0)), saved.length()])
	_expect("the shops saved twice are the same text", text.call(vendors.to_save()) == saved)
	var fresh = VendorsScript.new(s, items)
	fresh.cache_path = vendors.cache_path
	fresh.warm(0)
	fresh.from_save(JSON.parse_string(saved))
	_expect("saved, read into new vendors and saved again they are the same text", text.call(fresh.to_save()) == saved)
	var same := true
	for level in [1, 20]:
		var a: Array = vendors.stock(actor, level, class_sno, 0)
		var b: Array = fresh.stock(actor, level, class_sno, 0)
		if a.size() != b.size():
			same = false
		for i in mini(a.size(), b.size()):
			if int(a[i].sno) != int(b[i].sno) or int(a[i].get("seed", 0)) != int(b[i].get("seed", 0)) or items.tooltip_text(a[i]) != items.tooltip_text(b[i]):
				same = false
	_expect("after the load the shop offers the same goods: what was bought stays bought", same)
	_expect("and with its goods drawn again the part is still the same text", text.call(fresh.to_save()) == saved)
	_expect("the buy-back row holds the same thing at the same price", fresh.buyback.size() == vendors.buyback.size() and (not sold or (not fresh.buyback.is_empty()
		and items.tooltip_text(fresh.buyback[0].instance) == items.tooltip_text(vendors.buyback[0].instance) and int(fresh.buyback[0].price) == int(vendors.buyback[0].price))))
	_expect("the clock comes back (%.1f s)" % fresh.play_seconds, is_equal_approx(fresh.play_seconds, vendors.play_seconds))
	fresh.from_save({})
	_expect("an empty part: an empty buy-back row, the clock at 0", fresh.buyback.is_empty() and fresh.play_seconds == 0.0)
	if sold:
		vendors.buy_back(0, inv)   # the next person starts with an empty row


func _crafter(s, items, vendors, actor: int, class_sno: int) -> void:
	var power: int = items.level_power(1)
	for one in vendors.services(actor):
		var list: Array = vendors.recipes(one)
		print("  service %s \"%s\" (tab %d, doable %s, unlocked %s): %d recipes" % [String(one.kind), String(one.name), int(one.get("tab", -1)),
			str(one.doable), str(one.unlocked), list.size()])
		var shown := 0
		for r in list:
			if shown >= RECIPES_SHOWN:
				print("    ... and %d more" % (list.size() - shown))
				break
			shown += 1
			var needs: Array = []
			for ing in r.ingredients:
				needs.append("%d x %s%s" % [vendors.ingredient_count(ing, power), String(ing.name) if String(ing.name) != "" else str(int(ing.item)),
					" (if %s)" % String(s.sno_info(int(ing.condition)).get("name", "")) if int(ing.condition) > 0 else ""])
			print("    %-40s level %2d  gold %6d  -> %d x %d  needs: %s%s" % [String(r.name), int(r.required_level), vendors.recipe_cost(r, power),
				int(r.amount), int(r.result), ", ".join(PackedStringArray(needs)), "" if bool(r.active) else "  (inactive)"])
	# the jeweller's sockets and gems, the occultist's imprint (on the services the records give them)
	for one in vendors.services(actor):
		if String(one.kind) == "potion":
			_potion(s, items, vendors, one, class_sno)
		if String(one.kind) == "add_socket":
			_sockets(s, items, vendors, one, class_sno)
		elif String(one.kind) == "imprint":
			_imprint(s, items, vendors, one, class_sno)
	if vendors.kind(actor) != "crafter_blacksmith":
		return
	# wear and repair: the hero's death takes GlobalData.flDurabilityLossPercent off each worn thing
	var worn = load("res://viewer/inventory.gd").new(s, items, class_sno, 20)
	worn.fill_starting(0)
	var before: int = vendors.repairable(worn).size()
	var hit: int = vendors.wear(worn)
	vendors.wear(worn)
	var list: Array = vendors.repairable(worn)
	var cost: int = vendors.repair_all_cost(worn)
	print("  wear: %d worn things, after two deaths %d want a repair, durability %s, the repair of all costs %d" % [hit, list.size(),
		str(list.map(func(i): return snappedf(vendors.durability(i), 0.01))), cost])
	_expect("two deaths wear the worn things, a repair without gold is refused, with gold it makes them whole",
		before == 0 and hit > 0 and list.size() == hit and cost > 0 and vendors.repair_all(worn) == "money"
		and (func(): worn.add_currency(0, cost); return vendors.repair_all(worn) == "").call() and vendors.repairable(worn).is_empty() and worn.gold() == 0)
	# salvage: a bought-like thing of the bag taken apart gives the rules' materials
	var bag = load("res://viewer/inventory.gd").new(s, items, class_sno, 20)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var thing: Dictionary = vendors.draw(["weapon"], 20, class_sno, rng)
	bag.add(thing, 1)
	var gives: Array = vendors.salvage_yield(thing)
	var got: Dictionary = vendors.salvage(bag, bag.tab_of(thing), 0) if not thing.is_empty() else {"error": "no thing"}
	print("  salvage of %s (quality %d): %s" % [String(thing.get("name", "?")), int(thing.get("quality", -1)), str(gives.map(func(g): return "%d x %s (%d)" % [int(g.count), String(g.name), int(g.item)]))])
	_expect("the thing is gone from the bag and its materials are counted", not gives.is_empty() and not got.has("error") and bag.cell(bag.tab_of(thing), 0).is_empty()
		and gives.all(func(g): return int(bag.currencies.get(int(g.item), 0)) == int(g.count)))
	# one recipe made on a bag that has what it asks
	var inv = load("res://viewer/inventory.gd").new(s, items, class_sno, 1)
	for one in vendors.services(actor):
		if not bool(one.doable):
			continue
		for r in vendors.recipes(one):
			if not bool(r.active) or int(r.required_level) > 1 or int(r.result) <= 0:
				continue
			_expect("%s cannot be made with nothing: %s" % [String(r.name), vendors.can_craft(r, inv, 1)], vendors.can_craft(r, inv, 1) != "")
			inv.add_currency(0, vendors.recipe_cost(r, power))
			for ing in r.ingredients:
				if int(ing.condition) <= 0:
					inv.add_currency(int(ing.item), vendors.ingredient_count(ing, power))
			var res: Dictionary = vendors.craft(r, inv, 1, 1)
			_expect("made with its gold and ingredients: %s" % str(res.get("error", String(res.get("made", {}).get("name", "")))), res.has("made") and inv.gold() == 0)
			return
	print("  (no recipe of level 1 that can be made here)")


# What a recipe asks at `power`, given to the bag.
func _give(vendors, recipe: Dictionary, inv, power: int, thing: Dictionary = {}) -> String:
	if recipe.is_empty():
		return "no recipe (free)"
	inv.add_currency(0, vendors.recipe_cost(recipe, power))
	var needs: Array = []
	for ing in recipe.ingredients:
		if vendors.asks(ing, thing):
			inv.add_currency(int(ing.item), vendors.ingredient_count(ing, power))
			needs.append("%d x %s" % [vendors.ingredient_count(ing, power), String(ing.name)])
	return "%s: gold %d, %s" % [String(recipe.name), vendors.recipe_cost(recipe, power), ", ".join(PackedStringArray(needs))]


# The alchemist's upgrade of the healing potion: the first tier refused with nothing, bought with
# its gold and ingredients, the second not sold before the first.
func _potion(s, items, vendors, svc: Dictionary, class_sno: int) -> void:
	var inv = load("res://viewer/inventory.gd").new(s, items, class_sno, 60)
	var list: Array = vendors.recipes(svc)
	list.sort_custom(func(a, b): return int(a.get("potion_tier", 0)) < int(b.get("potion_tier", 0)))
	if list.size() < 3:
		_expect("the alchemist has potion upgrades (%d)" % list.size(), false)
		return
	# the lowest tier is the potion the hero starts with (no cost): the upgrades begin above it
	vendors.potion_tier = int(list[0].get("potion_tier", 0))
	list = list.slice(1)
	var power := int(items.level_power(60))
	_expect("the second tier is not sold before the first (%s)" % vendors.can_craft(list[1], inv, 60), vendors.can_craft(list[1], inv, 60) == "tier")
	_expect("the first is refused with nothing (%s)" % vendors.can_craft(list[0], inv, 60), vendors.can_craft(list[0], inv, 60) in ["money", "materials"])
	print("  potion upgrade price: %s" % _give(vendors, list[0], inv, power))
	var res: Dictionary = vendors.craft(list[0], inv, 60, 1)
	_expect("with the price the potion's tier rises to %d and the gold is gone" % int(list[0].get("potion_tier", 0)), not res.has("error") and vendors.potion_tier == int(list[0].get("potion_tier", 0)) and inv.gold() == 0)
	vendors.potion_tier = 0


# The chest: a thing of the bag goes in and comes back, its tabs (each with its own things, one
# more bought for the records' price), the filters. Then the
# window itself, built without being looked at: its tabs, cells and filter boxes, a tab picked,
# a filter set, a tab bought, a thing put in and taken out through the window's own calls.
func _stash(s, items, vendors, class_sno: int) -> void:
	var inv = load("res://viewer/inventory.gd").new(s, items, class_sno, 20)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2
	var thing: Dictionary = vendors.draw(["weapon"], 20, class_sno, rng)
	var other: Dictionary = vendors.draw(["armor"], 20, class_sno, rng)
	inv.add(thing, 1)
	inv.add(other, 1)
	var tab: int = inv.tab_of(thing)
	vendors.stash_tabs = []
	var cells: int = vendors.stash_cells(0).size()
	print("  chest: %d tab(s) at the start, %d cells each (%d across), the next tab costs %d" % [vendors.stash_tab_count(), cells, vendors.stash_columns(), vendors.stash_tab_price()])
	_expect("a thing of the bag goes into the chest's cell 7 (%d cells of room left)" % (vendors.stash_room(0) - 1), vendors.stash_put(inv, tab, 0, 0, 7) == "" and inv.cell(tab, 0).is_empty() and vendors.stash_count(0) == 1 and int(vendors.stash_cell(0, 7).get("sno", -1)) == int(thing.sno))
	# a tab more: not without the gold, then for the records' price
	var price: int = vendors.stash_tab_price()
	var tabs: int = vendors.stash_tab_count()
	_expect("the records price a tab more (GlobalData.nStashTabCost)", price > 0)
	_expect("no tab is bought without the gold", vendors.stash_buy_tab(inv) == "gold" and vendors.stash_tab_count() == tabs)
	inv.add_currency(0, price)
	_expect("with %d gold a tab is bought and the gold is gone" % price, vendors.stash_buy_tab(inv) == "" and vendors.stash_tab_count() == tabs + 1 and inv.gold() == 0 and vendors.stash_tab_price() != price)
	_expect("the other thing goes into the new tab, which keeps its own things", vendors.stash_put(inv, tab, 1, tabs) == "" and vendors.stash_count(tabs) == 1 and vendors.stash_count(0) == 1)
	_expect("a thing moves between cells and between tabs", vendors.stash_move(0, 7, 0, 3) and int(vendors.stash_cell(0, 3).get("sno", -1)) == int(thing.sno) and vendors.stash_cell(0, 7).is_empty()
		and vendors.stash_move(0, 3, tabs) and vendors.stash_count(tabs) == 2 and vendors.stash_count(0) == 0 and vendors.stash_move(tabs, 1, 0, 3))
	# the filters: by kind, by rarity, by a word of the name
	var word := String(thing.get("name", "")).split(" ")[0].to_lower()
	_expect("the filter of weapons lets the weapon through and not the armour", vendors.stash_matches(thing, {"types": {0: true}}) and not vendors.stash_matches(other, {"types": {0: true}}) and vendors.stash_matches(other, {"types": {1: true}}))
	_expect("the filter of a rarity counts the thing's quality (%d)" % int(thing.get("quality", 0)), vendors.stash_matches(thing, {"rarities": {int(thing.get("quality", 0)): true}}) and not vendors.stash_matches(thing, {"rarities": {int(thing.get("quality", 0)) + 1: true}}))
	_expect("the search finds \"%s\" in the name and nothing for a word no thing has" % word, vendors.stash_matches(thing, {"text": word}) and not vendors.stash_matches(thing, {"text": "zzqqx"}) and vendors.stash_matching(0, {"text": word}) == 1)
	vendors.stash_rename(tabs, "Na potem")
	vendors.stash_tab = tabs
	# the tab's picture, an unlocked look, a paid tier
	vendors.stash_set_icon(tabs, 4)
	var look_new: bool = vendors.transmog_unlock(int(thing.sno))
	_expect("a weapon's look is unlocked once", look_new and not vendors.transmog_unlock(int(thing.sno)) and vendors.transmog_unlocked(int(thing.sno)))
	vendors._crafter_of(0)
	var paid := {}
	for c in vendors._crafters.values():
		for r in vendors._crafter_recipes(int(c)):
			if int(r.get("tier_cost", 0)) > 0 and paid.is_empty():
				paid = r
	if paid.is_empty():
		print("  no craftsman's tier has a price in these files")
	else:
		var owed: int = vendors.crafter_tier_cost(paid)
		vendors.crafter_learn_tier(paid)
		print("  a paid tier: craftsman %d, tier %d, %d gold, %d tiers in all" % [int(paid.crafter), int(paid.tier), owed, vendors.crafter_tiers(int(paid.crafter), 100).size()])
		_expect("a tier's price is owed until the craftsman has learnt it", owed == int(paid.tier_cost) and vendors.crafter_tier_cost(paid) == 0 and vendors.crafter_knows(int(paid.crafter), int(paid.sno)))
	_account_save(s, items, vendors, tabs)
	var back := false
	if vendors.stash_take(0, 3, inv) == "":
		for c in inv.cells(tab):
			back = back or int((c as Dictionary).get("sno", -1)) == int(thing.sno)
	_expect("and the thing comes back to the bag", back and vendors.stash_cell(0, 3).is_empty())
	_stash_window(s, items, vendors, inv, class_sno, tab)


# The account's parts of a save (vendors.gd account_to_save / account_from_save / account_field;
# opisy/zapis_gry.md p. 3 and 5): the chest with a thing in each of two tabs, the craftsmen's
# learnt recipes and the unlocked looks, through the text a file holds and into new vendors.
func _account_save(s, items, vendors, tabs: int) -> void:
	var text := func(v) -> String: return JSON.stringify(v, "", true, true)
	var part: Dictionary = vendors.account_to_save()
	var saved: String = text.call(part)
	print("  account parts: chest %d tabs and %d things, %d craftsmen, %d looks, %d bytes" % [(part.stash.tabs as Array).size(), (part.stash.cells as Array).size(),
		(part.crafters as Dictionary).size(), (part.looks_known.looks as Array).size(), saved.length()])
	_expect("the account's parts are the ones named (%s)" % ", ".join(VendorsScript.ACCOUNT_FIELDS), part.keys().size() == VendorsScript.ACCOUNT_FIELDS.size()
		and VendorsScript.ACCOUNT_FIELDS.all(func(f): return part.has(f)))
	_expect("the account's parts saved twice are the same text", text.call(vendors.account_to_save()) == saved)
	var fresh = VendorsScript.new(s, items)
	fresh.account_from_save(JSON.parse_string(saved))
	_expect("saved, read into new vendors and saved again they are the same text", text.call(fresh.account_to_save()) == saved)
	var same: bool = fresh.stash_tab_count() == vendors.stash_tab_count()
	for t in mini(fresh.stash_tab_count(), vendors.stash_tab_count()):
		if fresh.stash_tab_name(t) != vendors.stash_tab_name(t) or fresh.stash_tab_icon(t) != vendors.stash_tab_icon(t) or fresh.stash_count(t) != vendors.stash_count(t):
			same = false
		for i in vendors.stash_cells(t).size():
			var a: Dictionary = vendors.stash_cell(t, i)
			var b: Dictionary = fresh.stash_cell(t, i)
			if a.is_empty() != b.is_empty() or (not a.is_empty() and items.tooltip_text(a) != items.tooltip_text(b)):
				same = false
	_expect("the chest comes back: its tabs with name and picture, each thing in its cell with the same tooltip", same and fresh.stash_tab_name(tabs) == "Na potem")
	var looks: Array = part.looks_known.looks
	_expect("the unlocked looks and the learnt recipes come back", not looks.is_empty() and fresh.transmog_unlocked(int(looks[0])) and text.call(fresh.account_to_save().crafters) == text.call(part.crafters))
	for field in VendorsScript.ACCOUNT_FIELDS:
		var one = VendorsScript.new(s, items)
		one.account_field(field).from_save(JSON.parse_string(text.call(part[field])))
		_expect("the keeper of \"%s\" gives its part and takes it alone" % field, text.call(vendors.account_field(field).to_save()) == text.call(part[field])
			and text.call(one.account_field(field).to_save()) == text.call(part[field]))
	_expect("there is no keeper for a part the vendors do not hold", vendors.account_field("no_such_part") == null)
	var odd: Dictionary = JSON.parse_string(saved)
	if not (odd.stash.cells as Array).is_empty():
		var thing: Dictionary = odd.stash.cells[0].item
		var held: int = (odd.stash.cells as Array).size()
		odd.stash.cells.append({"tab": 99, "cell": 0, "item": thing.duplicate(true)})
		odd.stash.cells.append({"tab": 0, "cell": 1, "item": {"item": 1}})
		var other = VendorsScript.new(s, items)
		other.account_from_save(odd)
		var count := 0
		for t in other.stash_tab_count():
			count += other.stash_count(t)
		_expect("a thing whose tab is gone goes to a free cell, a thing the game lacks is left out", count + other.stash_waiting.size() == held + 1)


func _stash_window(s, items, vendors, inv, class_sno: int, tab: int) -> void:
	var ui = ClassDB.instantiate("SwUi")
	if ui == null:
		_expect("the picture module is there", false)
		return
	ui.build_frames(s)
	var actor := -1
	for en in s.toc_entries(1):
		if String(en.name) == "Stash":
			actor = int(en.id)
	var screen = UiVendorScript.new()
	root.add_child(screen)
	screen.size = Vector2(1600, 1000)
	var t0 := Time.get_ticks_msec()
	if not screen.setup(s, ui, items, inv, vendors, {"level": 20, "class_sno": class_sno}):
		_expect("the shop's screen is set up", false)
		screen.free()
		return
	vendors.stash_tabs = []
	vendors.stash_tab = 0
	# what the play reads ahead on the worker, a part per job: here in one go, timed apart
	var ta := Time.get_ticks_msec()
	var parts := 0
	var longest := 0
	while true:
		var tp := Time.get_ticks_msec()
		var done: bool = load("res://viewer/ui_stash.gd").read_ahead(s, ui, 40000)
		parts += 1
		longest = maxi(longest, Time.get_ticks_msec() - tp)
		if done:
			break
	vendors.prime(20, class_sno, -1)
	while not vendors.prime(20, class_sno, -1):
		pass
	load("res://viewer/ui_stash.gd").read_sheets(s, ui, vendors.tab_pictures())
	print("  window: the tabs' pictures in their sheet: %d" % load("res://viewer/ui_stash.gd").tab_icons(s, ui).size())
	for en in s.toc_entries(1):
		if String(en.name) in ["Stash", "TWN_Frac_Nevesk_Crafter_Blacksmith"]:
			vendors.service(int(en.id))
	vendors.read_names()
	print("  window: read ahead in %d ms, %d parts, the longest %d ms" % [Time.get_ticks_msec() - ta, parts, longest])
	var t1 := Time.get_ticks_msec()
	var missing0: int = screen.dlg.missing_images
	_expect("the chest's window opens", screen.open(actor) and screen._stash.visible and not screen._panel.visible)
	var w = screen._stash
	print("  window: set up in %d ms, opened in %d ms; %d cells, %d filter boxes, %d pictures not found; title \"%s\", chest \"%s\", button \"%s\", search \"%s\"" % [t1 - t0, Time.get_ticks_msec() - t1,
		w._cells.size(), w._filter_buttons.size(), screen.dlg.missing_images - missing0, w._title_text.text, w._title_text.text, w._edit_button.text, w._search.placeholder_text])
	var groups := [0, 0, 0]
	for e in w._filter_buttons:
		groups[clampi(int(e.group), 0, 2)] += 1
	print("  window: filter boxes by group (kinds, rarities, modifiers): %s; their names: %s" % [str(groups), ", ".join(PackedStringArray(w._filter_buttons.map(func(e): return String(e.button.tooltip_text))))])
	_expect("the grid has the tab's cells, the row a tab and the button that buys one", w._cells.size() == vendors.stash_cells(0).size() and w._tabs_row.get_child_count() == vendors.stash_tab_count() + 1)
	_expect("the record's filter boxes are there (kinds, rarities, a modifier), each named", groups[0] >= 5 and groups[1] >= 4 and groups[2] >= 1 and w._filter_buttons.all(func(e): return String(e.button.tooltip_text) != ""))
	_expect("the texts are the game's", w._title_text.text != "" and w._edit_button.text != "" and w._search.placeholder_text != "")
	# a thing of the bag put in through the window, shown in its cell
	_expect("the bag's thing is put into the chest through the window", screen.sell_cell(tab, 0) == "" and vendors.stash_count(0) == 1 and w._cells[0].icon.texture != null)
	# the page that buys a tab, then the new tab
	(w._tabs_row.get_child(w._tabs_row.get_child_count() - 1) as Button).pressed.emit()
	_expect("the plus shows the page that buys a tab, its button off without the gold", w.buying and w._buy_page.visible and not w._bag.visible and w._buy_button.disabled and w._buy_button.text != "")
	print("  window: the buying page: \"%s\" / \"%s\"" % [w._buy_text.text, w._buy_button.text])
	inv.add_currency(0, vendors.stash_tab_price())
	w.refresh()
	w._buy_button.pressed.emit()
	_expect("with the gold the tab is bought and shown", not w.buying and vendors.stash_tab_count() == 2 and vendors.stash_tab == 1 and w._tabs_row.get_child_count() == 3 and w._cells[0].icon.texture == null)
	(w._tabs_row.get_child(0) as Button).pressed.emit()
	_expect("a press on the first tab shows its things again", vendors.stash_tab == 0 and w._cells[0].icon.texture != null)
	# a thing dragged onto the second tab, and back onto a cell of the first
	w.drop({"stash_cell": {"tab": 0, "index": 0}}, 1, -1)
	_expect("a thing let go over another tab goes to that tab", vendors.stash_count(0) == 0 and vendors.stash_count(1) == 1)
	w.drop({"stash_cell": {"tab": 1, "index": 0}}, 0, 12)
	_expect("and over a cell lands in that cell", int(vendors.stash_cell(0, 12).get("sno", 0)) > 0 and w._cells[12].icon.texture != null)
	# the filters: a kind the thing is not dims it and the tabs count what passes
	var inst: Dictionary = vendors.stash_cell(0, 12)
	var wrong: int = 1 if vendors.stash_type(inst) == 0 else 0
	for e in w._filter_buttons:
		if int(e.group) == 0 and int(e.value) == wrong:
			(e.button as Button).button_pressed = true
	_expect("a filter of another kind dims the thing and shows the button that clears", w.filtering() and w._cells[12].icon.modulate.r < 0.9 and w._clear.visible)
	w._clear.pressed.emit()
	_expect("clearing the filters brings it back", not w.filtering() and w._cells[12].icon.modulate.r > 0.9 and not w._clear.visible)
	w._search.text = "zzqqx"
	w._search.text_changed.emit("zzqqx")
	_expect("a searched word no thing has dims it too", w._cells[12].icon.modulate.r < 0.9)
	w.clear_filters()
	w._take(12)
	_expect("a right press takes the thing back into the bag", vendors.stash_count(0) == 0 and int(inv.cell(tab, 0).get("sno", 0)) > 0)
	screen.close()
	_expect("closing the screen closes the chest's window", not screen.visible and not w.visible)
	# a craftsman's tabs: one is the chosen one, a press on another changes it, a closed one stays closed
	var smith := -1
	for en in s.toc_entries(1):
		if String(en.name) == "TWN_Frac_Nevesk_Crafter_Blacksmith":
			smith = int(en.id)
	if smith > 0 and screen.open(smith, -1, "", true):
		var tabs: Array = screen._service_buttons
		var chosen := func() -> Array:
			var out: Array = []
			for e in tabs:
				if bool((e.button as Button).get_meta("chosen", false)):
					out.append(String(e.service.get("name", "")))
			return out
		var first: Array = chosen.call()
		var plated := 0
		for e in tabs:
			if (e.button as Button).has_theme_stylebox_override("normal"):
				plated += 1
		print("  craftsman's tabs: %d, with the game's plates %d, chosen at the start: %s, the window's panel shown again: %s" % [tabs.size(), plated, str(first), str(screen._panel.visible)])
		_expect("a craftsman's window shows the panel again and has one chosen tab", screen._panel.visible and not screen._stash.visible and first.size() == 1)
		_expect("the tabs wear the game's plates (TabSmall)", plated == tabs.size() and tabs.size() > 0)
		for e in tabs:
			if not (e.button as Button).disabled and not bool((e.button as Button).get_meta("chosen", false)):
				(e.button as Button).pressed.emit()
				_expect("a press on the tab \"%s\" makes it the only chosen one" % String(e.service.get("name", "")), chosen.call() == [String(e.service.get("name", ""))] and screen._service == e.service)
				break
		screen.close()
	screen.free()


func _sockets(s, items, vendors, svc: Dictionary, class_sno: int) -> void:
	var inv = load("res://viewer/inventory.gd").new(s, items, class_sno, 20)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var thing: Dictionary = {}
	for i in 40:
		thing = vendors.draw(["weapon", "armor", "jewelry"], 20, class_sno, rng)
		if not thing.is_empty() and int(items.max_sockets(thing)) > int(thing.get("sockets", 0)):
			break
	var power := int(thing.get("power", 0))
	var recipe: Dictionary = vendors.service_recipe(svc)
	_expect("a socket on %s is refused without the price (%s)" % [String(thing.get("name", "?")), vendors.can_add_socket(svc, inv, thing)], recipe.is_empty() or vendors.can_add_socket(svc, inv, thing) in ["money", "materials"])
	print("  socket price: %s" % _give(vendors, recipe, inv, power, thing))
	var before := int(thing.get("sockets", 0))
	_expect("with the price the thing gets a socket (%d -> %d of %d) and the gold is gone" % [before, before + 1, int(items.max_sockets(thing))],
		vendors.add_socket(svc, inv, thing) == "" and int(thing.get("sockets", 0)) == before + 1 and inv.gold() == 0)
	# a gem that has an effect for this thing, from the bag into the socket and out again
	var gem: Dictionary = {}
	for t in vendors._pools.get("gem", []):
		for sno in vendors._type_items.get(int(t), []):
			if gem.is_empty() and not items.gem_effect(int(sno), int(thing.get("socket_target", -1))).is_empty():
				gem = items.roll(int(sno), 20, 0)
	if gem.is_empty():
		print("  (no gem with an effect for this thing found)")
		return
	inv.add(gem, 1)
	var tab: int = inv.tab_of(gem)
	_expect("the gem %s goes from the bag into the socket" % String(gem.get("name", "?")), vendors.set_gem(inv, thing, tab, 0) == "" and inv.cell(tab, 0).is_empty() and int(thing.gems[before]) == int(gem.sno))
	var out_svc: Dictionary = {}
	for one in vendors.services(int(svc.actor)):
		if String(one.kind) == "unsocket":
			out_svc = one
	print("  unsocket price: %s" % _give(vendors, vendors.service_recipe(out_svc) if not out_svc.is_empty() else {}, inv, power, thing))
	_expect("and comes back to the bag when taken out", vendors.unsocket(out_svc if not out_svc.is_empty() else svc, inv, thing, before, 20) == "" and int(thing.gems[before]) == 0 and int(inv.cell(tab, 0).get("sno", -1)) == int(gem.sno))


func _imprint(s, items, vendors, svc: Dictionary, class_sno: int) -> void:
	var inv = load("res://viewer/inventory.gd").new(s, items, class_sno, 60)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var thing: Dictionary = {}
	var choices: Array = []
	for i in 40:
		thing = vendors.draw(["weapon", "armor", "jewelry"], 60, class_sno, rng)
		choices = vendors.imprint_choices(thing)
		if not choices.is_empty():
			break
	var recipe: Dictionary = vendors.imprint_recipe(svc)
	print("  imprint on %s (power %d, quality %d): %d of %d aspects fit" % [String(thing.get("name", "?")), int(thing.get("power", 0)), int(thing.get("quality", -1)), choices.size(), items.aspects().size()])
	if choices.is_empty():
		_expect("an aspect fits a thing of level 60", false)
		return
	var affix := int(choices[0].affix)
	_expect("an imprint is refused without the price (%s)" % vendors.imprint(svc, inv, thing, affix, 1), recipe.is_empty() or vendors.imprint(svc, inv, thing, affix, 1) in ["money", "materials"])
	print("  imprint price: %s" % _give(vendors, recipe, inv, int(thing.get("power", 0)), thing))
	var done: String = vendors.imprint(svc, inv, thing, affix, 1)
	var has := false
	for a in thing.get("affixes", []):
		if String(a.get("kind", "")) == "aspect":
			has = true
	_expect("with the price the thing carries the aspect %s and is legendary (quality %d), the gold is gone" % [String(s.sno_info(affix).get("name", "?")), int(thing.get("quality", -1))],
		done == "" and has and int(thing.get("quality", -1)) == 3 and inv.gold() == 0)


func _screens(s, items, vendors, class_sno: int, actors: Array) -> void:
	var ui = ClassDB.instantiate("SwUi")
	ui.build_frames(s)
	root.size = Vector2i(1600, 1000)
	var bg := ColorRect.new()
	bg.color = Color(0.22, 0.25, 0.27)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var inv = load("res://viewer/inventory.gd").new(s, items, class_sno, 1)
	inv.add_currency(0, 5000)
	var screen = UiVendorScript.new()
	root.add_child(screen)
	var ok: bool = screen.setup(s, ui, items, inv, vendors, {"level": 1, "class_sno": class_sno})
	print("screen: setup %s, missing images %d, templates read %d" % [str(ok), screen.dlg.missing_images, screen._sources.size()])
	for actor in actors:
		if int(actor) <= 0 or not ok:
			continue
		print("screen: open %d: %s, rows %d" % [int(actor), str(screen.open(int(actor))), screen._rows.get_child_count()])
		for i in 30:
			await process_frame
		root.get_texture().get_image().save_png("res://scratch/vendors_%d.png" % int(actor))
		if screen._rows.get_child_count() > 0:
			screen._hovered(screen._rows.get_child(0))
			for i in 10:
				await process_frame
			root.get_texture().get_image().save_png("res://scratch/vendors_%d_tip.png" % int(actor))
		screen.close()
