extends SceneTree
## Check of the runes (runes.gd), of changing places in a taken socket (inventory.gd) and of the sockets drawn on
## the cells (ui_inventory.gd):
##   godot --headless --path . --script res://viewer/checks/check_runes.gd -- <game dir> <definitions> [class sno]
## With a window and a folder as the last argument the mouse is played too and a picture is saved there.
var _fails := 0
var Runes = null


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Runes = load("res://viewer/runes.gd")
	var GameText = load("res://viewer/game_text.gd")
	var a := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	s.set_locale("plPL")
	if a.size() < 2 or not s.open(a[0]) or not s.load_definitions(a[1]):
		print("check: FAIL storage")
		quit(1)
		return
	s.set_locale("plPL")
	var cls := int(a[2]) if a.size() > 2 else 199277
	var items = load("res://viewer/items.gd").new(s)
	items.index_step(-1)
	var by := {"condition": [], "effect": []}
	var bad: Array = []
	var seasons := 0
	for sno in Runes.all(items):
		var d: Dictionary = Runes.info(items, sno)
		if d.season:
			seasons += 1
		else:
			by[d.part].append(sno)
		print("check: %s %s %d: %s | %s" % [d.part, d.name, d.amount, GameText.plain(d.text), d.phrase])
		if d.name == "" or d.text == "" or d.phrase == "" or d.amount <= 0 or d.power <= 0 or String(d.text).contains("{s"):
			bad.append(d)
		if items.icon_for(sno, cls).is_empty():
			bad.append([d.name, "no picture"])
	_say(by.condition.size() == 19 and by.effect.size() == 33, "%d conditions, %d effects, and %d of a season" % [by.condition.size(), by.effect.size(), seasons])
	_say(bad.is_empty(), "each has its name, text, phrase, offering, power and picture, but %s" % str(bad))
	print("check: a word of adjective and noun: %s" % str(Runes._phrases({"phrase": "[ms]Flagowy[fs]Flagowa[ns]Flagowe[p]Flagowe"}, {"phrase": "[ns]Zło"})))
	_say(Runes.unlock_level(items) == 20, "runes open at level %d" % Runes.unlock_level(items))

	var inv = load("res://viewer/inventory.gd").new(s, items, cls, 60)
	inv.fill_starting(1)
	var thing := {}
	for i in 3000:
		var d: Dictionary = items.drop(60, {}, cls, i + 1)
		if not d.is_empty() and int(items.max_sockets(d)) >= 2 and inv.can_equip(d) and not bool(d.get("two_handed", false)):
			thing = d
			break
	_say(not thing.is_empty(), "a thing that may have two sockets: %s" % thing.get("name", ""))
	if thing.is_empty():
		quit(1)
		return
	var slot: String = inv.slots_for(thing)[0]
	inv.equip(thing, slot)
	thing = inv.equipped[slot]
	thing["sockets"] = 1
	thing["gems"] = [0]
	var c1: Dictionary = items.roll(by.condition[0], 60, 0)
	var c2: Dictionary = items.roll(by.condition[1], 60, 0)
	var e1: Dictionary = items.roll(by.effect[0], 60, 0)
	var gem: Dictionary = items.roll(int(load("res://viewer/gems.gd").kinds(items)["Ruby"][5][0]), 60, 0)
	for x in [c1, c2, e1, gem]:
		inv.add(x, 2)
	var tab: int = inv.TAB_SOCKETABLES
	_say(inv.cell(tab, 0).sno == c1.sno and inv.cell(tab, 3).sno == gem.sno, "runes and gems lie in one bag")
	_say(inv.put_gem(thing, tab, 0) == "one_socket", "a rune asks for two sockets")
	thing["sockets"] = 2
	thing["gems"] = [0, 0]
	inv.level = 19
	_say(inv.why_not_gem(thing, c1) == "level", "and for the level")
	inv.level = 60
	_say(inv.put_gem(thing, tab, 0) == "" and thing.gems == [int(c1.sno), 0], "the condition goes in")
	_say(inv.why_not_gem(thing, c2) == "no_socket" and inv.why_not_gem(thing, c1, true) == "same", "no second condition, nor the same again")
	print("check: alone: %s" % " / ".join(items.tooltip_lines(thing)))
	_say(inv.put_gem(thing, tab, 2) == "" and inv.rune_words().size() == 1 and inv.rune_words()[0].active, "with the effect there is a word")
	print("check: word: %s" % " / ".join(items.tooltip_lines(thing)))
	print("check: rune: %s" % " / ".join(items.tooltip_lines(e1)))
	_say(Array(items.tooltip_lines(thing)).any(func(l): return l.contains(Runes.info(items, c1.sno).name + Runes.info(items, e1.sno).name)), "the description names it")
	_say(not Array(items.tooltip_lines(thing)).any(func(l): return l.contains("{") or l.contains("[")) and not Array(items.tooltip_lines(e1)).any(func(l): return l.contains("{") or l.contains("[")), "with nothing left unfilled")
	_say(inv.put_gem(thing, tab, 1, true) == "" and thing.gems == [int(c2.sno), int(e1.sno)] and inv.cell(tab, 0).count == 2 and inv.cell(tab, 1).count == 1, "another condition changes places with the first")
	_say(inv.put_gem(thing, tab, 3, false, 1) == "no_socket" and inv.put_gem(thing, tab, 3, true, 1) == "" and thing.gems == [int(c2.sno), int(gem.sno)] and inv.cell(tab, 2).count == 2 and inv.cell(tab, 3).count == 1, "a gem changes places with the rune of the second socket")
	_say(inv.gem_line(thing, c2.sno).is_empty() and inv.worn_things()[-1].affixes.size() == 1, "only the gem counts among the numbers")
	var back: Dictionary = items.from_save(JSON.parse_string(JSON.stringify(items.to_save(thing))))
	_say(back.gems.map(func(g): return int(g)) == thing.gems, "the save keeps both")
	# a bag with no room for what comes out
	inv.take_gem(thing, 1)
	inv.put_gem(thing, tab, 2)
	var fill := 0
	for sno in Runes.all(items):
		while inv.add(items.roll(sno, 60, 0), 1000) == 0 and fill < 2000:
			fill += 1
			if inv.cells(tab).all(func(x): return not x.is_empty()):
				break
	var was: Array = thing.gems.duplicate()
	var full := {}
	for i in inv.cells(tab).size():
		var x: Dictionary = inv.cell(tab, i)
		full[int(x.sno)] = maxi(int(full.get(int(x.sno), 0)), 0) + int(x.count)
	print("check: the full bag: %d cells, the first holds %d" % [inv.cells(tab).size(), int(inv.cell(tab, 0).count)])
	var why: String = inv.put_gem(thing, tab, inv.cells(tab).find_custom(func(x): return int(x.sno) == int(c1.sno)), true)
	var after := {}
	for i in inv.cells(tab).size():
		var x: Dictionary = inv.cell(tab, i)
		if not x.is_empty():
			after[int(x.sno)] = int(after.get(int(x.sno), 0)) + int(x.count)
	var moved := int(after.get(int(c1.sno), 0)) == int(full[int(c1.sno)]) - 1
	_say((why == "room" and thing.gems == was and after == full) or (why == "" and moved), "with a full bag nothing is lost: \"%s\"" % why)

	# the jeweller takes a rune out (Recipe_Unsocket 693329: no gold, no ingredients)
	var vendors = load("res://viewer/vendors.gd").new(s, items)
	while not vendors.warm(100000):
		pass
	var out_svc := {}
	for e in s.toc_entries(1):
		if String(e.name).ends_with("Crafter_Jeweler") and out_svc.is_empty():
			for one in vendors.services(int(e.id)):
				if String(one.kind) == "unsocket":
					out_svc = one
	var shop_bag = load("res://viewer/inventory.gd").new(s, items, cls, 60)
	var recipe: Dictionary = vendors.service_recipe(out_svc) if not out_svc.is_empty() else {}
	var sold: Dictionary = thing.duplicate(true)
	sold["gems"] = [int(c1.sno), int(e1.sno)]
	var price: int = vendors.recipe_cost(recipe, int(sold.get("power", 0))) if not recipe.is_empty() else 0
	_say(not recipe.is_empty() and price == 0 and recipe.ingredients.is_empty(), "the jeweller's recipe for it (%s) asks for nothing" % recipe.get("sno", 0))
	if not recipe.is_empty():
		shop_bag.add_currency(0, price)
		for ing in recipe.ingredients:
			if vendors.asks(ing, sold):
				shop_bag.add_currency(int(ing.item), vendors.ingredient_count(ing, int(sold.get("power", 0))))
		_say(vendors.unsocket(out_svc, shop_bag, sold, 0, 60) == "" and sold.gems == [0, int(e1.sno)] and int(shop_bag.cell(tab, 0).get("sno", 0)) == int(c1.sno) and shop_bag.gold() == 0,
			"the rune he takes out lies in the bag and the other stays in the thing")

	# two words at most, each rune once
	var pair := func(i): return {"gems": [by.condition[i], by.effect[i]]}
	_say(Runes.words(items, [pair.call(0), pair.call(1), pair.call(2)]).map(func(w): return w.active) == [true, true, false], "two words work, the third does not")
	_say(Runes.words(items, [pair.call(0), {"gems": [by.condition[0], by.effect[1]]}]).map(func(w): return w.active) == [true, false], "nor one with a rune worn already")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var rar := {}
	for i in 20000:
		var g: Dictionary = Runes.draw(items, 60, rng)
		if not g.is_empty():
			var r := int(Runes.info(items, g.sno).rarity)
			rar[r] = int(rar.get(r, 0)) + 1
	_say(rar.size() == 3 and rar[0] > rar[1] and rar[1] > rar[2], "of 20000 kills runes by rarity: %s" % str(rar))
	_say(range(3000).all(func(_i): return Runes.draw(items, 19, rng).is_empty()), "none below the level")

	inv = load("res://viewer/inventory.gd").new(s, items, cls, 60)
	inv.fill_starting(1)
	inv.equip(thing, slot)
	thing = inv.equipped[slot]
	thing["gems"] = [0, 0]
	for x in [c1, e1, gem]:
		inv.add(x, 2)
	await _screen(s, items, inv, thing, slot, [c1, e1, gem], a[3] if a.size() > 3 else "")
	print("check: %d failed" % _fails)
	quit(1 if _fails > 0 else 0)


func _screen(s, items, inv, thing: Dictionary, slot: String, put: Array, folder: String) -> void:
	var ui = ClassDB.instantiate("SwUi")
	ui.build_frames(s)
	root.size = Vector2i(1400, 875)
	var screen = load("res://viewer/ui_inventory.gd").new()
	root.add_child(screen)
	if not screen.setup(s, ui, items, inv, {"name": "Żółwiądź"}):
		_say(false, "the screen is built")
		return
	screen.open()
	screen.show_tab(inv.TAB_SOCKETABLES)
	var bag: Array = screen._bag_cells[inv.TAB_SOCKETABLES]
	var at: Control = screen._slot_cells[slot]
	await _settled(screen)
	_say(at.sockets.size() == 2 and at.sockets.all(func(m): return m[0] != null and m[1] == null), "two empty sockets are drawn on the worn thing")
	var plate: Control = screen._node("MaterialsButton")
	var kept: Vector2 = plate.get_parent_control().size
	_say(absf(plate.size.x - 210.0) < 1.0 and plate.position.x >= 0.0 and plate.position.x + plate.size.x <= kept.x, "MaterialsButton is as wide as its record says (%d) and inside the numbers' %d" % [roundi(plate.size.x), roundi(kept.x)])
	_say((screen._node("Hero_Name") as Label).uppercase and (screen.main_tabs.kit.node("MenuTitle_Text") as Label).uppercase, "the hero's name and the page's title are in capitals, as their records ask")
	var name_label: Control = screen._node("Hero_Name")
	var title: Control = screen._node("Hero_Title")
	_say(name_label.size.y < 60.0 and title.get_global_rect().end.y < screen._node("PlayerProfile_Button").get_global_rect().position.y, "the name and the title stand above the buttons")
	screen._show_tip(at)
	await process_frame
	var first := screen._tip_box.get_child(0) as RichTextLabel
	_say(screen._tip.visible and first != null and first.get_parsed_text() == String(screen._compare_texts.Equipped) and first.get_parsed_text() != "", "over a worn thing stands \"%s\"" % screen._compare_texts.Equipped)
	screen._hide_tip()
	screen._act(bag[0])
	screen._act(bag[1])
	_say(thing.gems == [int(put[0].sno), int(put[1].sno)], "right clicks put both runes in")
	await _settled(screen)
	_say(at.sockets.size() == 2 and at.sockets.all(func(m): return m[1] != null) and at.sockets[0][0].region != null, "and their pictures are drawn")
	print("check: the hint of the gem: %s" % str(screen._gem_hints(inv.cell(inv.TAB_SOCKETABLES, 2)).map(func(h): return h[0])))
	var second: Vector2 = at._socket_rect(1).get_center()
	_say(at.socket_at(second) == 1 and at.socket_at(Vector2(1, 1)) == -1, "the socket under the mouse is known")
	if folder == "" or DisplayServer.get_name() == "headless":
		screen._put(bag[2], at, 1)
		_say(thing.gems == [int(put[0].sno), int(put[2].sno)], "a gem let go on the second socket changes places with the rune")
		return
	for i in 10:
		await process_frame
	await _move(_mid(at))
	await create_timer(0.6).timeout
	root.get_texture().get_image().save_png(folder + "/look_word.png")
	await _drag(_mid(bag[2]), at.get_global_transform_with_canvas() * second)
	_say(thing.gems == [int(put[0].sno), int(put[2].sno)], "the mouse lets a gem go on the second socket: it changes places with the rune")
	await _move(_mid(bag[1]))
	await create_timer(0.6).timeout
	root.get_texture().get_image().save_png(folder + "/look_swap.png")
	var b := InputEventMouseButton.new()
	b.button_index = MOUSE_BUTTON_RIGHT
	b.ctrl_pressed = true
	b.pressed = true
	b.position = at.get_global_transform_with_canvas() * at._socket_rect(0).get_center()
	b.global_position = b.position
	await _move(b.position)
	Input.parse_input_event(b)
	for i in 4:
		await process_frame
	_say(thing.gems == [0, int(put[2].sno)], "ctrl and the right click on the first socket take out what lies there")


# The screen fills its cells a frame later while the game's worker reads.
func _settled(screen) -> void:
	for i in 600:
		await process_frame
		if i > 3 and not screen._storage_busy() and not screen._refresh_again:
			return


func _mid(c: Control) -> Vector2:
	return c.get_global_transform_with_canvas() * (c.size / 2.0)


func _move(to: Vector2, held := false) -> void:
	var m := InputEventMouseMotion.new()
	m.position = to
	m.global_position = to
	m.relative = Vector2(6, 6)
	m.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	Input.parse_input_event(m)
	for i in 4:
		await process_frame


func _drag(from: Vector2, to: Vector2) -> void:
	await _move(from)
	for down in [true, false]:
		if not down:
			for d in [Vector2(6, 0), Vector2(14, 0), Vector2(24, 0)]:
				await _move(from + d, true)
			await _move(to - Vector2(3, 0), true)
			await _move(to, true)
		var b := InputEventMouseButton.new()
		b.button_index = MOUSE_BUTTON_LEFT
		b.pressed = down
		b.position = from if down else to
		b.global_position = b.position
		Input.parse_input_event(b)
		for i in 4:
			await process_frame
