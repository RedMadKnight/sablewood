extends SceneTree
## Check of the gems in the hero's things (items.gd's sockets, inventory.gd's gems, gems.gd, ui_inventory.gd):
##   godot --headless --path . --script res://viewer/checks/check_gems.gd -- <game dir> <definitions> [class sno]
## With a window and a folder as the last argument the mouse is played too and pictures are saved there.
var Rules = null
var _fails := 0


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Rules = load("res://viewer/rules.gd")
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
	var Gems = load("res://viewer/gems.gd")
	var Stats = load("res://viewer/stats.gd")
	var Runes = load("res://viewer/runes.gd")
	items.index_step(-1)
	var kinds: Dictionary = Gems.kinds(items)
	_say(kinds.size() == 7 and kinds.values().all(func(k): return k.size() == 9), "the gems by kind and step: %s" % str(kinds.keys()))

	# every gem gives every kind of thing a line that is understood, the same as its record's
	var inv = load("res://viewer/inventory.gd").new(s, items, cls, 60)
	inv.fill_starting(1)
	var bad: Array = []
	for k in kinds:
		for step in kinds[k]:
			var sno := int(kinds[k][step][0])
			var effects: Array = items.item(sno).record.ptSocketedEffects
			for target in 3:
				var line: Dictionary = inv.gem_line({"socket_target": target}, sno)
				var e: Dictionary = effects.filter(func(x): return int(x.eSocketTarget) == target)[0].ptAttributes[0]
				if line.is_empty() or String(line.attributes[0]) == "" or line["values"][0] == null or int(line.params[0]) != int(e.nParam) \
						or not is_equal_approx(float(line["values"][0]), float(e.szAttributeFormula.formula)) or line.attributes.size() != line.params.size():
					bad.append([k, step, target, line])
	_say(bad.is_empty(), "each gem's three lines agree with its record, but %s" % str(bad))
	for k in kinds:
		print("check: %s, step 5: %s" % [k, str(range(3).map(func(t): return inv.gem_line({"socket_target": t}, int(kinds[k][5][0]))))])

	# into a worn thing, counted, out again
	var ruby: Dictionary = items.roll(int(kinds["Ruby"][5][0]), 60, 0)
	var slot := ""
	for x in inv.slots():
		if inv.equipped.has(x) and int(inv.equipped[x].socket_target) == 1 and int(items.max_sockets(inv.equipped[x])) > 0:
			slot = x
	_say(slot != "" and inv.add(ruby, 3) == 0, "a worn piece of armour that may have sockets: %s" % slot)
	if slot == "":
		quit(1)
		return
	var tab: int = inv.tab_of(ruby)
	var worn: Dictionary = inv.equipped[slot]
	worn["sockets"] = 0
	worn["gems"] = []
	_say(tab == inv.TAB_SOCKETABLES and inv.put_gem(worn, tab, 0) == "no_socket" and inv.cell(tab, 0).count == 3, "no gem goes in without a socket")
	items.add_socket(worn)
	inv.level = int(ruby.required_level) - 1
	_say(inv.why_not_gem(worn, ruby) == "level", "nor below the gem's level %d" % int(ruby.required_level))
	inv.level = 60
	var told: Array = []
	inv.socketed.connect(func(thing, gem, put): told.append([is_same(thing, worn), int(gem.sno), put]))
	var strength := float(inv.attribute("Strength"))
	var core := int(inv.core_stat("Strength"))
	var gives := float(inv.gem_line(worn, int(ruby.sno))["values"][0])
	_say(inv.put_gem(worn, tab, 0) == "" and inv.cell(tab, 0).count == 2 and int(worn.gems[0]) == int(ruby.sno), "a gem goes in, one of the three")
	_say(is_equal_approx(inv.attribute("Strength"), strength + gives) and inv.core_stat("Strength") == core + roundi(gives), "the ruby's strength is counted: %d -> %d" % [core, inv.core_stat("Strength")])
	_say(is_equal_approx(float(Stats.gather(inv.worn_things()).get("Strength", 0.0)) - float(Stats.gather(inv.equipped.values()).get("Strength", 0.0)), gives), "and in the fight's count")
	_say(items.tooltip(worn).any(func(l): return String(l.get("text", "")) == String(items.gem_effect(int(ruby.sno), 1).text)), "the thing's description has the line \"%s\"" % items.gem_effect(int(ruby.sno), 1).text)
	_say(inv.put_gem(worn, tab, 0) == "same", "a full thing takes no more")
	var back: Dictionary = items.from_save(JSON.parse_string(JSON.stringify(items.to_save(worn))))
	_say(int(back.get("sockets", 0)) == 1 and int(back.gems[0]) == int(ruby.sno), "the save keeps it")
	_say(inv.take_gem(worn) == "" and int(worn.gems[0]) == 0 and inv.cell(tab, 0).count == 3 and inv.take_gem(worn) == "empty" and is_equal_approx(inv.attribute("Strength"), strength), "taken out it is back in the bag, and counts no more")
	_say(told == [[true, int(ruby.sno), true], [true, int(ruby.sno), false]], "both were told")

	# what the kills leave
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var steps := {}
	var many := 0
	for i in 20000:
		var g: Dictionary = Gems.draw(items, 60, rng)
		if not g.is_empty() and Runes.part(items, int(g.sno)) == "":
			many += 1
			for k in kinds:
				for step in kinds[k]:
					if int(kinds[k][step][0]) == int(g.sno):
						steps[step] = int(steps.get(step, 0)) + 1
	_say(absf(many / 20000.0 - Rules.num("loot.gem_chance", 0.08)) < 0.01 and steps.keys().min() == 2 and steps.keys().max() == 5, "of 20000 kills %d leave a gem, by step %s" % [many, str(steps)])
	var low := {}
	for i in 3000:
		var g: Dictionary = Gems.draw(items, 1, rng)
		if not g.is_empty():
			low[int(g.required_level)] = true
	_say(low.keys() == [1], "at level 1 only gems for level 1: %s" % str(low.keys()))
	var got := 0
	for i in 400:
		var thing: Dictionary = worn.duplicate(true)
		thing["sockets"] = 0
		thing["gems"] = []
		Gems.give_sockets(items, thing, rng)
		got += int(thing.sockets)
		if int(thing.sockets) > int(items.max_sockets(thing)):
			_say(false, "more sockets than the most")
	print("check: sockets a drop, on average: %.2f of %d" % [got / 400.0, items.max_sockets(worn)])
	await _screen(s, items, inv, worn, slot, ruby, a[3] if a.size() > 3 else "")
	print("check: %d failed" % _fails)
	quit(1 if _fails > 0 else 0)


func _screen(s, items, inv, worn: Dictionary, slot: String, ruby: Dictionary, folder: String) -> void:
	var ui = ClassDB.instantiate("SwUi")
	ui.build_frames(s)
	root.size = Vector2i(1400, 875)
	var screen = load("res://viewer/ui_inventory.gd").new()
	root.add_child(screen)
	if not screen.setup(s, ui, items, inv, {"name": "Sablewood"}):
		_say(false, "the screen is built")
		return
	screen.open()
	screen.show_tab(inv.TAB_SOCKETABLES)
	var gem: Control = screen._bag_cells[inv.TAB_SOCKETABLES][0]
	var at: Control = screen._slot_cells[slot]
	_say(screen._can_put(gem, at) and not screen._gem_hints(ruby).is_empty(), "the screen lets the gem on the thing and says how: %s" % str(screen._gem_hints(ruby).map(func(h): return h[0])))
	screen._put(gem, at)
	_say(int(worn.gems[0]) == int(ruby.sno), "dropped on the worn thing it is in")
	_say(not screen._can_put(gem, at), "the same one is not let on again")
	print("check: the hint of the thing: %s" % str(screen._gem_hints(worn).map(func(h): return h[0])))
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_RIGHT
	e.pressed = true
	e.ctrl_pressed = true
	at._gui_input(e)
	_say(int(worn.gems[0]) == 0 and is_same(inv.equipped.get(slot), worn), "ctrl and the right click take it out, the thing stays worn")
	e.ctrl_pressed = false
	gem._gui_input(e)
	_say(int(worn.gems[0]) == int(ruby.sno), "a right click on the gem puts it into the worn thing")
	inv.take_gem(worn)
	if folder == "" or DisplayServer.get_name() == "headless":
		return
	# the same with the mouse: the gem dragged onto the worn thing, then over the gear's tab to a thing there
	for i in 10:
		await process_frame
	await _drag(gem, [at])
	_say(int(worn.gems[0]) == int(ruby.sno), "the mouse drags the gem onto the worn thing")
	await _move(_mid(at))
	await create_timer(0.6).timeout
	root.get_texture().get_image().save_png(folder + "/look_worn.png")
	inv.take_gem(worn)
	inv.unequip(slot)
	var cell := -1
	for i in inv.cells(inv.TAB_GEAR).size():
		if is_same(inv.cell(inv.TAB_GEAR, i), worn):
			cell = i
	await _drag(gem, [screen._tab_buttons[inv.TAB_GEAR], screen._bag_cells[inv.TAB_GEAR][maxi(cell, 0)]])
	_say(cell >= 0 and screen.tab == inv.TAB_GEAR and int(worn.gems[0]) == int(ruby.sno), "and over the gear's tab onto a thing in the bag")
	await _move(_mid(screen._bag_cells[inv.TAB_GEAR][maxi(cell, 0)]))
	await create_timer(0.6).timeout
	root.get_texture().get_image().save_png(folder + "/look_bag.png")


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


func _drag(from: Control, over: Array) -> void:
	var p := _mid(from)
	await _move(p)
	for down in [true, false]:
		if not down:
			for d in [Vector2(6, 0), Vector2(14, 0), Vector2(24, 0)]:
				await _move(p + d, true)
			for c in over:
				await _move(_mid(c) - Vector2(4, 0), true)
				await _move(_mid(c), true)
				p = _mid(c)
		var b := InputEventMouseButton.new()
		b.button_index = MOUSE_BUTTON_LEFT
		b.pressed = down
		b.position = p
		b.global_position = p
		Input.parse_input_event(b)
		for i in 4:
			await process_frame
