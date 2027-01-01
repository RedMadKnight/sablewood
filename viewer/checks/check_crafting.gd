extends Node
## viewer/crafting.gd on the game's records: tempering, masterworking, the cube's works, drawn
## results, prices that rise, what a save keeps.
##   godot --headless --path . res://viewer/checks/check_crafting.tscn -- <game> <defs>

const RulesFile := preload("res://viewer/rules.gd")
const Items = preload("res://viewer/items.gd")
const Vendors = preload("res://viewer/vendors.gd")
const Inventory = preload("res://viewer/inventory.gd")

const SMITH := "TWN_Scos_Cerrigar_Crafter_Blacksmith"
const CUBE := 2330743                 # the actor HoradricCube
const ENCHANT := 1209591              # Recipe_Enchant
const LEVEL := 70

var failed := 0
var items
var v
var bag


func _expect(what: String, ok: bool, more = "") -> void:
	if not ok:
		failed += 1
	print("%s  %s%s" % ["ok   " if ok else "WRONG", what, "" if str(more) == "" else ": " + str(more)])


# A new bag with every counter a recipe asks.
func _rich(recipe := {}) -> void:
	bag = Inventory.new(items.storage, items, 0, LEVEL)
	bag.add_currency(0, 2000000000)
	for ing in recipe.get("ingredients", []):
		if not ing.has("things"):
			bag.currencies[int(ing.item)] = 1000


func _saves(what: String, thing: Dictionary) -> void:
	var once: Dictionary = items.to_save(thing)
	var back: Dictionary = items.from_save(JSON.parse_string(JSON.stringify(once, "", true, true)))
	_expect(what + " comes back from a save", JSON.stringify(items.to_save(back)) == JSON.stringify(once) and items.tooltip_text(back) == items.tooltip_text(thing)
		and int(back.get("quality_modifier", 0)) == int(thing.get("quality_modifier", 0)) and v.crafting.is_fixed(back) == v.crafting.is_fixed(thing))


func _gear(labels: Array, quality: int, seed: int) -> Dictionary:
	var types: Array = v.crafting._pool(func(t): return labels.all(func(l): return items._has(v.crafting._labels(int(t)), int(l))), 0)
	types = types.filter(func(x): return items.item(int(x)).qualities.has(quality))
	return items.roll(int(types[seed % types.size()]), LEVEL, seed, quality)


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if a.size() < 2 or not s.open(a[0]) or not s.load_definitions(a[1]):
		print("check_crafting: <game> <defs>")
		get_tree().quit(1)
		return
	s.set_locale("plpl")
	items = Items.new(s)
	v = Vendors.new(s, items)
	v.hero_level = LEVEL
	_smith(s)
	_cube()
	_window(s)
	var asked: Array = [955625, 971182, 1103756].map(func(id): return load("res://viewer/skill_text.gd").requirement(s, id))
	_expect("what a skill asks to be held has words", not asked.has(""), asked)
	print("check_crafting: ", "all well" if failed == 0 else "%d WRONG" % failed)
	get_tree().quit(1 if failed > 0 else 0)


# The craftsman's window on these tabs: a thing, a work, the work done, back to the things.
func _window(s) -> void:
	var ui = ClassDB.instantiate("SwUi")
	if ui == null:
		_expect("the picture module is there", false)
		return
	ui.build_frames(s)
	var screen = load("res://viewer/ui_vendor.gd").new()
	add_child(screen)
	screen.size = Vector2(1600, 1000)
	var thing := _gear([54], items.QUALITY_RARE, 11)
	_rich()
	for e in items._index:                                   # every material
		if int(e[9]) > 0:
			bag.currencies[int(e[0])] = 100000
	bag.add(thing, 1)
	_expect("the window is set up", screen.setup(s, ui, items, bag, v, {"level": LEVEL, "class_sno": 0}))
	var heard := []
	screen.crafted.connect(func(res): heard.append([String(screen._service.kind), int(screen._recipe.get("sno", 0)), res.made]))
	_templates(screen, heard)
	# the rows, drawn when the rule is off
	RulesFile.for_now("vendors.work_templates", false)
	for at in [[_smith_sno, "temper"], [_smith_sno, "masterwork"], [CUBE, "cube"]]:
		screen.open(int(at[0]))
		screen._settle()
		screen._pick_service(_service(int(at[0]), at[1]))
		var rows: Array = screen._rows.get_children()
		_expect("%s: the thing is listed" % at[1], rows.size() == 1 and rows[0].payload.has("work_on"), rows.size())
		if rows.is_empty():
			continue
		screen._act(rows[0])
		rows = screen._rows.get_children()
		_expect("%s: its works are listed" % at[1], rows.size() > 1 and rows[0].payload.has("work_back"), rows.slice(1, 4).map(func(r): return "%s | %s | %s" % [r.name_label.text, r.price_label.text, r.needs_label.text]))
		var before := heard.size()
		for r in rows:
			if r.payload.has("work") and not r.payload.has("short"):
				screen._act(r)
				break
		_expect("%s: one is done and told" % at[1], heard.size() == before + 1 and heard[-1][0] == at[1] and heard[-1][1] > 0)
		if not screen._work_on.is_empty():
			screen._act(screen._rows.get_child(0))
		_expect("%s: back to the things" % at[1], screen._work_on.is_empty())
	RulesFile.for_now("vendors.work_templates", null)
	screen.queue_free()


# The same works in the game's templates (ui_craft_tabs.gd).
func _templates(screen, heard: Array) -> void:
	for at in [[_smith_sno, "temper"], [_smith_sno, "masterwork"], [CUBE, "cube"]]:
		var n: String = at[1]
		screen.open(int(at[0]))
		screen._settle()
		screen._pick_service(_service(int(at[0]), n))
		var tab = screen._craft
		_expect("%s: the template is drawn" % n, tab != null and tab.root != null and tab.root.is_visible_in_tree())
		if tab == null:
			continue
		screen._work_on = bag.cells(bag.TAB_GEAR).filter(func(c): return not c.is_empty())[0]
		tab._again()
		_expect("%s: the thing lies in it" % n, (tab._c("GridSlot_00").get_meta("pic") if n == "cube" else tab._icons.values()[0]).texture != null)
		if n == "temper":
			var groups: Array = tab._c("AffixSlot_Container").get_children()
			_expect("temper: the categories have names", groups.size() > 1 and groups.all(func(g): return tab._c("AffixSlot_Text", g).get_meta("rich").get_parsed_text() != ""), groups.size())
			tab._open_group(String(groups[1].name).trim_prefix("AffixSlot_"))
			_expect("temper: a category opens its recipes", tab.sheet != null and not tab.sheet.find_children("Recipe_RadioButton", "Button", true, false).is_empty())
		elif n == "cube":
			tab._open_recipes()
			var scroll: Control = tab.sheet.find_children("*", "ScrollContainer", true, false)[0]
			_expect("cube: its recipes stand inside the window", not tab.sheet.find_children("Row_*", "Button", true, false).is_empty() and scroll.size.y <= tab.sheet.size.y, scroll.size)
			_expect("cube: the tab has the game's name", String(screen._service.name) == v.storage.text(2317129, "HoradricCubeTitle"), screen._service.name)
		for w in tab.works:
			if String(w.why) == "" and String(w.kind) != "temper_reset":
				tab._choose(int(w.recipe.sno))
				break
		_expect("%s: a work is chosen" % n, not tab._work().is_empty(), tab._work().get("name"))
		if n == "cube":
			_expect("cube: what it takes lies in the slots", tab._c("GridSlot_01").get_meta("pic").texture != null)
		var before := heard.size()
		tab._do(tab._work())
		_expect("%s: it is done and told" % n, heard.size() == before + 1 and heard[-1][0] == n and heard[-1][1] > 0)
		tab._empty()
		_expect("%s: the slot is emptied" % n, screen._work_on.is_empty() and tab.works.is_empty())


var _smith_sno := 0
func _service(actor: int, kind: String) -> Dictionary:
	for x in v.services(actor):
		if x.kind == kind:
			return x
	return {}


func _smith(s) -> void:
	var smith := 0
	for e in s.toc_entries(1):
		if String(e.name) == SMITH:
			smith = int(e.id)
	_smith_sno = smith
	var temper := _service(smith, "temper")
	var forge := _service(smith, "masterwork")
	_expect("the smith tempers and masterworks", bool(temper.get("doable", false)) and bool(forge.get("doable", false)), "%s, %s" % [temper.get("name"), forge.get("name")])
	var thing := _gear([54], items.QUALITY_RARE, 11)          # worn armour
	_rich()
	var t := Time.get_ticks_msec()
	var works: Array = v.crafting.works(temper, bag, thing)
	print("   temperings of %s: %d in %d ms: %s" % [thing.name, works.size(), Time.get_ticks_msec() - t, works.slice(0, 4).map(func(w): return w.name)])
	_expect("temperings are offered", not works.is_empty())
	_expect("none can be paid without materials", works.all(func(w): return w.why == "materials"))
	_expect("a magic thing is not tempered", not v.crafting.takes_in(temper, _gear([54], items.QUALITY_MAGIC, 11)))
	var w: Dictionary = works[0]
	_rich(w.recipe)
	var gold := int(bag.gold())
	var res: Dictionary = v.crafting.do(w, bag, thing, LEVEL, 1)
	_expect("tempered", not res.has("error") and thing.affixes.any(func(e): return e.kind == "tempered"), res.get("error", thing.affixes[-1].text))
	_expect("paid", int(bag.gold()) == gold - v.recipe_cost(w.recipe, int(thing.power)))
	_saves("a tempered thing", thing)
	while int(thing.temper_count) < int(items.temper_limits(thing).uses):
		v.crafting.do(w, bag, thing, LEVEL, 2)
	works = v.crafting.works(temper, bag, thing)
	_expect("used up: only the reset is left", works.size() == 1 and works[0].kind == "temper_reset", works.map(func(x): return x.name))

	var m: Dictionary = items._content.tMasterworkData
	var armour := int(thing.base.get("armor", 0))
	var steps := 0
	while int(thing.get("item_refinement", 0)) < int(m.nRefinementCap) and steps < 40:
		works = v.crafting.works(forge, bag, thing)
		_rich(works[0].recipe)
		if v.crafting.do(works[0], bag, thing, LEVEL, steps).has("error"):
			break
		steps += 1
	_expect("quality to its cap", int(thing.item_refinement) == int(m.nRefinementCap), "%d steps" % steps)
	_expect("quality raises the armour by its share", int(thing.base.armor) == int(round(armour * (1.0 + m.nRefinementCap * float(items._content.flBonusPerRefinement)))), "%d -> %d" % [armour, int(thing.base.armor)])
	for kind in ["perfect", "recapstone"]:
		var had: int = v.crafting._capstone(thing)
		works = v.crafting.works(forge, bag, thing)
		_rich(works[0].recipe)
		_expect(kind, works[0].kind == kind and not v.crafting.do(works[0], bag, thing, LEVEL, 5).has("error") and v.crafting._capstone(thing) >= 0 and v.crafting._capstone(thing) != had, works[0].name)
	_saves("a masterworked thing", thing)
	_expect("changing a line costs more each time", v.enchant_scale(ENCHANT, 0) == 1.0 and v.enchant_scale(ENCHANT, 1) == 3.0 and v.enchant_scale(ENCHANT, 6) == 12.0,
		[0, 1, 5, 6, 10, 11].map(func(n): return v.enchant_scale(ENCHANT, n)))


func _cube() -> void:
	var cube := _service(CUBE, "cube")
	_expect("the cube has its one service", bool(cube.get("doable", false)) and v.services(CUBE).size() == 1, cube.get("name"))
	# the bundles' makings: each gives something, but those the files say nothing of
	var none := {}
	var makings := 0
	for r in v._crafter_recipes(int(cube.crafter)):
		if int(r.type) in [0, 16]:
			makings += 1
			if v.crafting.makes(r).is_empty():
				var n := String(v.storage.sno_info(int(r.sno)).name)
				none[n] = true
	print("   makings %d, without a known result %d: %s" % [makings, none.size(), none.keys().slice(0, 12)])
	_expect("most makings have a result", none.size() * 10 < makings)
	for n in none:
		print("      ", n)
	var seen := {}
	var names := {}
	var slowest := 0
	for q in [items.QUALITY_NORMAL, items.QUALITY_MAGIC, items.QUALITY_RARE, items.QUALITY_LEGENDARY, items.QUALITY_UNIQUE]:
		for modifier in [0, 2]:
			var thing := {}
			if q == items.QUALITY_UNIQUE:
				var pool: Array = v.crafting._pool(func(_t): return true, 2)
				thing = items.roll(int(pool[7]), LEVEL, 3)
			else:
				thing = _gear([54], items.QUALITY_RARE if q == items.QUALITY_LEGENDARY else q, 5)
				if q == items.QUALITY_LEGENDARY:
					items.imprint(thing, int(v.imprint_choices(thing)[0].affix), 4)
			thing["quality_modifier"] = modifier
			items._apply_bonuses(thing)
			_rich()
			var t := Time.get_ticks_msec()
			var works: Array = v.crafting.works(cube, bag, thing)
			slowest = maxi(slowest, Time.get_ticks_msec() - t)
			print("   quality %d modifier %d: %d works" % [q, modifier, works.size()])
			for w in works:
				names[w.name] = true
				var r: Dictionary = w.recipe
				var key: String = w.kind + (" %d" % int(r.work.eItemModificationAction) if w.kind == "modify" else "")
				if int(seen.get(key, 0)) >= 4:
					continue
				seen[key] = int(seen.get(key, 0)) + 1
				_one(key, w, thing)
	print("   slowest list %d ms; seen %s" % [slowest, seen])
	print("   names: ", names.keys())
	for action in [0, 1, 6, 7, 8, 9, 10]:
		_expect("the work %d was done to something" % action, seen.has("modify %d" % action))
	# 2 (UpgradeAffix) is switched off by its snoActiveCondition; it is among the transfigurations
	var plain := _gear([54], items.QUALITY_RARE, 9)
	var greater := func(): return plain.affixes.filter(func(e): return bool(e.get("is_greater_affix", false))).size()
	var had: int = greater.call()
	_expect("a line is made greater", v.crafting._alter(2, {}, {}, false, plain, v.crafting._rng(plain, 1)) and greater.call() == had + 1)
	_expect("the same things are recycled", seen.has("recycle"))
	_expect("things are made of things", seen.has("make"))


# One work on a copy of the thing, with the bag holding what it asks.
func _one(key: String, w: Dictionary, model: Dictionary) -> void:
	_rich(w.recipe)
	var copies := 0
	if w.kind == "recycle":
		copies = int(w.recipe.recycle.dwQuantity)
	elif w.kind == "make":
		for ing in w.recipe.ingredients:
			copies += int(ing.count) if ing.has("things") and v.crafting.describes(ing.things, model) else 0
	elif w.recipe.ingredients.any(func(i): return i.has("things")):
		return                                               # asks other things too: not set up here
	var thing: Dictionary = model.duplicate(true)
	thing["record"] = model.record
	bag.add(thing, 1)
	for i in copies:
		var other: Dictionary = model.duplicate(true)
		other["record"] = model.record
		bag.add(other, 1)
	var before := _count()
	var chosen: Dictionary = {}
	for c in bag.cells(bag.TAB_GEAR):
		if not c.is_empty():
			chosen = c
			break
	var gold := int(bag.gold())
	var res: Dictionary = v.crafting.do(w, bag, chosen, LEVEL, hash(key))
	_expect("%s (%s)" % [key, w.name], not res.has("error"), res.get("error", res.get("thing", {}).get("name", "")))
	if res.has("error"):
		return
	_expect("   its price", gold - int(bag.gold()) == v.recipe_cost(w.recipe, int(model.power)))
	if not res.changed:
		_expect("   took %d" % copies, _count() == before - copies + (1 if not (res.thing.slots as Array).is_empty() and int(res.left) == 0 else 0), "%d -> %d" % [before, _count()])
	else:
		_expect("   changed", items.tooltip_text(chosen) != items.tooltip_text(model) or key in ["modify 8", "modify 10"])
		_saves("   it", chosen)


func _count() -> int:
	var n := 0
	for c in bag.cells(bag.TAB_GEAR):
		n += 0 if c.is_empty() else 1
	return n
