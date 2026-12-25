extends SceneTree
## Headless check of paragon.gd and of ui_paragon_board.gd's places:
##   godot --headless --path . --script res://viewer/checks/check_paragon.gd -- <game dir> <definitions> [class sno ...]
## For each class: the boards' shape the rules stand on (a square, one start node on the first board
## alone, every node reached by steps over the four sides, a gate in the middle of each side of the
## others), then the rules played: unlocking, points, giving back, a board attached at each turn,
## and the saved part taken again.
var Paragon = null
var Rules = null
var _fails := 0


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Paragon = load("res://viewer/paragon.gd")
	Rules = load("res://viewer/rules.gd")
	var a := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if a.size() < 2 or s == null or not s.open(a[0]) or not s.load_definitions(a[1]):
		print("check: FAIL storage")
		quit(1)
		return
	var classes: Array = []
	for i in range(2, a.size()):
		classes.append(int(a[i]))
	if classes.is_empty():
		for e in s.toc_entries(74):
			classes.append(int(e.id))
	var last := {}
	for c in classes:
		var from := Time.get_ticks_msec()
		var data: Dictionary = Paragon.read_class(s, int(c))
		var name := String(s.sno_info(int(c)).get("name", str(c)))
		if data.is_empty():
			print("check: %s: no boards" % name)
			continue
		print("check: %s: %d boards, %d nodes read in %d ms" % [name, data.order.size(), data.nodes.size(), Time.get_ticks_msec() - from])
		_shape(name, data)
		_play(name, data)
		last = data
	_say(not last.is_empty(), "at least one class has boards")
	_levels(s)
	_formulas()
	if not last.is_empty():
		_view(s, last)
	print("check: %d failed" % _fails)
	quit(1 if _fails > 0 else 0)


func _levels(s) -> void:
	var t: PackedInt64Array = Paragon.read_experience(s)
	var cap: int = Paragon.level_cap(t)
	_say(t.size() > cap and cap == Rules.whole("paragon.level_cap", 300), "the experience table has %d rows, the last level is %d" % [t.size(), cap])
	if t.size() < 3:
		return
	var rising := true
	for i in range(1, cap):
		rising = rising and t[i] >= t[i - 1] and t[i] > 0
	_say(rising, "each level needs no less than the one before (%d at 0, %d at %d)" % [t[0], t[cap - 1], cap - 1])
	_say(Paragon.earn(0, 0, t[0] - 1, t) == [0, t[0] - 1] and Paragon.earn(0, t[0] - 1, 1, t) == [1, 0], "a level is gained at exactly what it needs")
	_say(Paragon.earn(0, 0, t[0] + t[1] + 5, t) == [2, 5], "the rest is carried over two levels")
	_say(Paragon.earn(cap - 1, 0, t[cap - 1] * 3, t) == [cap, 0], "nothing is counted past the last level")


func _shape(name: String, data: Dictionary) -> void:
	var starts := 0
	var whole := 0
	var gates := 0
	for id in data.order:
		var b: Dictionary = data.boards[id]
		starts += 1 if int(b.start) >= 0 else 0
		var w := int(b.width)
		var places := {}
		var sides := 0
		for i in b.cells.size():
			if b.cells[i] != 0:
				var p := Vector2i(i % w, i / w)
				places[p] = true
				if bool(data.nodes[b.cells[i]].gate):
					for d in Paragon.SIDES:
						if p == Vector2i(w / 2, w / 2) + d * (w / 2):
							sides += 1
		var seen := {places.keys()[0]: true}
		var todo: Array = [places.keys()[0]]
		while not todo.is_empty():
			var p: Vector2i = todo.pop_back()
			for d in Paragon.SIDES:
				if places.has(p + d) and not seen.has(p + d):
					seen[p + d] = true
					todo.append(p + d)
		whole += 1 if seen.size() == places.size() else 0
		gates += 1 if sides == (1 if int(b.start) >= 0 else 4) else 0
	var n: int = data.order.size()
	_say(starts == 1 and int(data.boards[data.order[0]].start) >= 0, "%s: one start node, on the first board" % name)
	_say(whole == n, "%s: %d of %d boards are joined over the four sides" % [name, whole, n])
	_say(gates == n, "%s: %d of %d boards have their gates in the middle of the sides" % [name, gates, n])


# Unlocks the way from the unlocked nodes to the nearest node `wanted` accepts; its place, or null.
func _walk(p, wanted: Callable):
	var back := {}
	var todo: Array = p.owned.keys()
	for q in todo:
		back[q] = null
	while not todo.is_empty():
		var at: Vector2i = todo.pop_front()
		if not p.owned.has(at) and wanted.call(at):
			var way: Array = []
			var step = at
			while step != null and not p.owned.has(step):
				way.push_front(step)
				step = back[step]
			for q in way:
				if not p.buy(q):
					return null
			return at
		for q in p.joined(at):
			if not back.has(q):
				back[q] = at
				todo.append(q)
	return null


func _play(name: String, data: Dictionary) -> void:
	var p = Paragon.new()
	p.set_boards(data)
	var first: Vector2i = p.joined(p.start_place())[0]
	_say(p.ready() and p.owned.size() == 1 and p.points_spent() == 0, "%s: the start node is held for no point" % name)
	_say(p.can_buy(first) == "level", "%s: closed below the level" % name)
	p.level = Rules.whole("panel.paragon_level", 70)
	_say(p.can_buy(first) == "points", "%s: with no paragon level there is no point" % name)
	p.paragon_level = 300
	var total: int = p.points_total()
	_say(total == 300 * int(data.points_per_level) + Rules.whole("paragon.points_bonus", 0), "%s: %d points at paragon level 300" % [name, total])
	var gate: Vector2i = p.gate_place(Vector2i.ZERO, Vector2i(0, -1))
	_say(p.can_buy(gate) == "link", "%s: a node with no unlocked neighbour stays locked" % name)
	var is_gate := func(q): return bool(p.node_at(q).gate)
	_say(not p.free_gate(gate), "%s: a locked gate offers no board" % name)
	_say(_walk(p, is_gate) == gate, "%s: the way to the upper gate can be unlocked, %d points" % [name, p.points_spent()])
	_say(p.free_gate(gate) and p.choices() == data.order.slice(1), "%s: the gate offers %d boards" % [name, p.choices().size()])
	var bare: Array = p.choices().filter(func(id): return String(data.boards[id].name) == "" or int(data.boards[id].icon) == 0)
	_say(bare.is_empty(), "%s: every board has a name and a picture, but %s" % [name, str(bare)])
	var silent: Array = data.nodes.values().filter(func(n): return int(n.rarity) == 4 and (String(n.name) == "" or String(n.desc) == ""))
	_say(silent.is_empty(), "%s: every legendary node has a name and a text, but %s" % [name, str(silent)])
	_gives(name, data)
	_glyphs(name, data)
	_say(p.points_left() == total - (p.owned.size() - 1) * Rules.whole("paragon.node_cost", 1), "%s: each node took its cost" % name)
	_say(p.can_refund(first) == ("link" if p.owned.has(first) else "none") and p.can_refund(p.start_place()) == "start", "%s: a node others hang on is kept" % name)
	_say(p.can_refund(gate) == "", "%s: the last node can be given back" % name)
	var other := int(data.order[1])
	for turn in 4:
		_say(p.attach(other, gate, turn), "%s: board %d attached at turn %d" % [name, other, turn])
		var over: Vector2i = gate + Vector2i(0, -1)
		_say(is_gate.call(over) and p.joined(gate).has(over) and p.can_buy(over) == "", "%s: turn %d: its gate stands at ours and can be unlocked" % [name, turn])
		var alone := true
		for x in p.width:
			var q := Vector2i(x, 0)
			alone = alone and (q == gate or not p.joined(q).has(q + Vector2i(0, -1)))
		_say(alone, "%s: turn %d: the boards are joined at the gates alone" % [name, turn])
		_say(p.can_refund(gate) == "board", "%s: the gate a board hangs on is kept" % name)
		_say(p.can_attach(other, gate) == "taken", "%s: no second board at the same gate" % name)
		if turn < 3:
			_say(p.detach(Vector2i(0, -1)), "%s: a board with nothing unlocked is taken off" % name)
	# on over the boards up to the limit, each at the next free gate
	var i := 2
	while i < data.order.size():
		var free := func(q): return is_gate.call(q) and not p._slots.has(p._slot_behind(q))
		var at = _walk(p, free)
		if at == null:
			break
		if p.can_attach(int(data.order[i]), at) != "":
			break
		p.attach(int(data.order[i]), at, i)
		i += 1
	_say(p.attached.size() == mini(data.order.size(), Rules.whole("paragon.board_limit", 5)), "%s: %d boards at most attached" % [name, p.attached.size()])
	var twin = Paragon.new()
	twin.from_save(JSON.parse_string(JSON.stringify(p.to_save())))      # before its boards are read
	twin.set_boards(data)
	_say(twin.owned.size() == p.owned.size() and twin.owned.has_all(p.owned.keys()) and str(twin.attached) == str(p.attached),
		"%s: the saved part gives the same back (%d nodes, %d boards)" % [name, twin.owned.size(), twin.attached.size()])
	p.refund_all()
	_say(p.owned.size() == 1 and p.attached.size() == 1 and p.points_left() == total, "%s: every point given back" % name)


# What the nodes give: every value known, the sum over unlocked nodes, the bonus at its threshold.
func _gives(name: String, data: Dictionary) -> void:
	var unknown: Array = []
	var mute := {}
	var rare_without: Array = []
	var gaps := 0
	var GameText = load("res://viewer/game_text.gd")
	for n in data.nodes.values():
		for g in n.gives:
			if g.value == null or String(g.attribute) == "":
				unknown.append([n.id, g])
			elif String(g.text) == "":
				mute[g.attribute] = true
		if not n.bonus.is_empty() and n.needs.is_empty():
			rare_without.append(n.id)
		if int(n.rarity) == 4:
			var told: String = GameText.plain(n.desc, {"values": n.numbers})
			if told.contains(GameText.MISSING):
				gaps += 1
				print("check: %s: not all numbers: %s" % [name, told.replace("\n", " ")])
	_say(unknown.is_empty(), "%s: every attribute of the nodes has a name and a value, but %s" % [name, str(unknown)])
	_say(rare_without.is_empty(), "%s: every bonus has a threshold for the class, but %s" % [name, str(rare_without)])
	print("check: %s: attributes with no text: %s; legendary texts with a gap: %d" % [name, str(mute.keys()), gaps])
	var p = Paragon.new()
	p.set_boards(data)
	p.level = 100
	p.paragon_level = 300
	_say(p.worn().affixes.is_empty() and p.worn().powers.is_empty(), "%s: the start node gives nothing" % name)
	var at = _walk(p, func(q): return not p.node_at(q).bonus.is_empty() and not p.node_at(q).needs.is_empty())
	if at == null:
		print("check: %s: no rare node in reach on the start board" % name)
		return
	var n: Dictionary = p.node_at(at)
	var asked: Array = p.needs_at(at, {})
	var enough := {}
	for a in asked:
		enough[a.attribute] = a.need
	var by_hand := {}
	for q in p.owned:
		for g in p.node_at(q).gives:
			by_hand[[g.attribute, g.param]] = float(by_hand.get([g.attribute, g.param], 0.0)) + float(g.value)
	var plain := _sums(p.worn({}))
	_say(_same(plain, by_hand), "%s: %d nodes give %s" % [name, p.owned.size(), str(plain)])
	for i in n.bonus:
		by_hand[[n.gives[i].attribute, n.gives[i].param]] += float(n.gives[i].value)
	_say(not p.bonus_met(at, {}) and p.bonus_met(at, enough) and _same(_sums(p.worn(enough)), by_hand), "%s: node %d \"%s\" gives %s, its bonus at %s" % [name, n.id, n.name, str(n.gives.map(func(g): return g.text)), str(asked)])
	var first: String = asked[0].attribute
	enough[first] -= 1
	_say(_same(_sums(p.worn(enough)), plain), "%s: one short of it, no bonus" % name)


# The glyphs: read whole, put into a socket, their reach and each kind of part counted by hand.
func _glyphs(name: String, data: Dictionary) -> void:
	var GameText = load("res://viewer/game_text.gd")
	var unknown: Array = []
	var gaps := 0
	var kinds := {}
	for g in data.glyphs.values():
		for a in g.affixes:
			kinds[int(a.kind)] = int(kinds.get(int(a.kind), 0)) + 1
			var bad: bool = a.budget == null or not int(a.kind) in [1, 2, 4, 5] or String(a.desc) == "" or (int(a.kind) == 5 and (a.needs.is_empty() or int(a.power) <= 0))
			for t in a.to + a.gives:
				bad = bad or String(t.attribute) == "" or String(t.get("from", "x")) == ""
			if bad:
				unknown.append([g.name, a.id])
	_say(data.glyphs.size() > 0 and data.glyphs_first > 0, "%s: %d glyphs, %d at the start, parts by kind %s" % [name, data.glyphs.size(), data.glyphs_first, str(kinds)])
	_say(unknown.is_empty(), "%s: every part of the glyphs is understood, but %s" % [name, str(unknown)])
	var bare: Array = data.glyphs.values().filter(func(g): return String(g.name) == "" or int(g.icons[1]) == 0 or int(g.icons[2]) == 0)
	_say(bare.is_empty(), "%s: every glyph has a name and two pictures" % name)
	var p = Paragon.new()
	p.set_boards(data)
	p.level = 100
	p.paragon_level = 300
	for id in data.glyph_order:
		for a in data.glyphs[id].affixes:
			var told: String = GameText.plain(a.desc, {"values": p.affix_numbers(id, a)})
			if told.contains(GameText.MISSING):
				gaps += 1
				if gaps < 4:
					print("check: %s: not all numbers: %s" % [name, told.replace("\n", " ")])
	print("check: %s: glyph texts with a gap: %d" % [name, gaps])
	var id0 := int(data.glyph_order[0])
	_say(p.glyph_level(id0) == 100 and p.glyph_radius(id0) == 5 and p.glyph_rarity(id0) == 2, "%s: at paragon level 300 a glyph has level 100, reach 5 and is legendary" % name)
	p.paragon_level = 0
	_say(p.glyph_level(id0) == 1 and p.glyph_radius(id0) == 3 and p.glyph_rarity(id0) == 1 and p.has_glyph(id0) and not p.has_glyph(int(data.glyph_order[-1])), "%s: at 0 level 1, reach 3, rare, the starting ones alone" % name)
	p.paragon_level = 300
	var at = _walk(p, func(q): return bool(p.node_at(q).socket))
	_say(at != null, "%s: the start board's socket can be unlocked" % name)
	if at == null:
		return
	_say(p.places_in_reach(at, 3).size() <= 24 and p.places_in_reach(Vector2i(10, 10), 5).size() == 60, "%s: reach 3 has up to 24 places, 5 has 60" % name)
	# all round it, as far as the reach goes
	for q in p.places_in_reach(at, 5):
		if not p.node_at(q).is_empty() and not p.owned.has(q):
			_walk(p, func(w): return w == q)
	var before := _sums(p.worn({}))
	var count: int = p.worn({}).affixes.size()
	_say(not p.put_glyph(p.start_place(), id0) and p.put_glyph(at, id0) and p.glyph_at(at) == id0, "%s: a glyph goes into a socket alone" % name)
	var second := int(data.glyph_order[data.glyphs_first])
	_say(p.put_glyph(at, second) and p.socket_of(id0) == null and p.can_refund(at) in ["", "link"], "%s: another one takes its place" % name)
	var tried := {}
	for id in data.glyph_order:
		p.put_glyph(at, id)
		var got: Dictionary = p.worn({})
		var own: Array = got.affixes.slice(count)
		for a in data.glyphs[id].affixes:
			var size: float = (a.start + a.per_level * 99) * a.budget
			match int(a.kind):
				1:
					var by_hand := before.duplicate()
					for q in p.places_in_reach(at, 5):
						var n: Dictionary = p.node_at(q)
						if p.owned.has(q) and (int(n.rarity) == a.node_rarity or not a.node_attributes.is_empty()):
							for g in n.gives:
								if a.node_attributes.is_empty() or a.node_attributes.has(g.attribute):
									by_hand[[g.attribute, g.param]] += float(g.value) * size
					tried[1] = bool(tried.get(1, true)) and _same(_sums({"affixes": got.affixes.slice(0, count)}), by_hand)
				2:
					var right := true
					for t in a.to:
						var points := 0.0
						for q in p.places_in_reach(at, 5):
							if p.owned.has(q):
								for g in p.node_at(q).gives:
									points += float(g.value) if g.attribute == t.from else 0.0
						var want := size * floorf(points / 5.0) * 5.0
						right = right and (want == 0.0 or own.any(func(l): return l.attributes[0] == t.attribute and l.params[0] == t.param and is_equal_approx(l["values"][0], want)))
						if not tried.has(2):
							print("check: %s: \"%s\", %d %s in reach: %s" % [name, GameText.plain(a.desc, {"values": p.affix_numbers(id, a)}).replace("\n", " "), int(points), t.from, str(own)])
					tried[2] = bool(tried.get(2, true)) and right
				4:
					tried[4] = bool(tried.get(4, true)) and own.any(func(l): return l.attributes[0] == a.gives[0].attribute and is_equal_approx(l["values"][0], size))
				5:
					var met: bool = p.points_in_reach(at, id, a.needs[0].attribute) >= a.needs[0].need
					tried[5] = bool(tried.get(5, true)) and got.powers.has(a.power) == met
	_say(tried.values().all(func(v): return v), "%s: each glyph tried in the socket, by kind %s" % [name, str(tried)])
	var twin = Paragon.new()
	twin.from_save(JSON.parse_string(JSON.stringify(p.to_save())))
	twin.set_boards(data)
	_say(twin.sockets == p.sockets and twin.owned.size() == p.owned.size(), "%s: the glyph in its socket is saved" % name)
	_say(p.take_glyph(at) and _same(_sums(p.worn({})), before) and p.worn({}).affixes.size() == count, "%s: taken out, it gives nothing" % name)


func _sums(thing: Dictionary) -> Dictionary:
	var out := {}
	for a in thing.affixes:
		out[[a.attributes[0], a.params[0]]] = a["values"][0]
	return out


func _same(a: Dictionary, b: Dictionary) -> bool:
	return a.size() == b.size() and a.keys().all(func(k): return b.has(k) and absf(float(a[k]) - float(b[k])) < 0.00001)


# The formulas: words, a power's own formulas, whole numbers divided, what is not known.
func _formulas() -> void:
	var w := {"ParagonPowerBudgetMultiplierNodeLegendary()": 0.15}
	var sf := [{"tFormula": {"formula": "0.15"}}, {"tFormula": {"formula": "4"}}, {"tFormula": {"formula": "MIN((SF_0 * SF_1), .5)"}}, {"tFormula": {"formula": "Crit_Damage_Percent"}}]
	for t in [["(.3 / .15) * ParagonPowerBudgetMultiplierNodeLegendary()", 0.3], ["1.5/2 * 4", 3.0], ["1/5", 0.2], ["SF_2", 0.5], ["min(1, SF_1 / 3)", 1.0], ["SF_3", null], ["", null]]:
		var v = Paragon.value_of(t[0], w, sf)
		_say((v == null) == (t[1] == null) and (v == null or absf(float(v) - float(t[1])) < 0.00001), "\"%s\" is %s" % [t[0], str(v)])


# The view: its look read from the dialog, a node under the middle of its own box, a click unlocks.
func _view(s, data: Dictionary) -> void:
	var View = load("res://viewer/ui_paragon_board.gd")
	var Page = load("res://viewer/ui_panel_page.gd")
	var ui = ClassDB.instantiate("SwUi")
	ui.build_frames(s)
	var page = Page.new()
	page.kit = Page.PanelKit.new(s, ui, View.DIALOG)
	var look: Dictionary = View.read_look(s, page.kit, page._part)
	_say(not look.is_empty() and float(look.get("PITCH", 0)) == 100.0, "the step is the template's width: %s" % str(look.get("PITCH")))
	if look.is_empty():
		return
	View.read_icons(page.kit, look, data.nodes)
	var missing: Array = []
	for h in look.ICONS:
		if look.ICONS[h] == null:
			missing.append(h)
	_say(missing.is_empty() and look.GROUND != null, "%d pictures of nodes and the ground, missing %s" % [look.ICONS.size(), str(missing)])
	for kind in look.KINDS:
		var k: Dictionary = look.KINDS[kind]
		_say(k[View.UNLOCKED].tex != null and k[View.LOCKED].tex != null and k[View.GLOW].tex != null, "%s: plates; locked %s %s, sign %s" % [kind, str(k[View.LOCKED].on), str(k[View.LOCKED].rect), str(k[View.SIGN].rect)])
	# neighbours' connectors meet on their common edge
	var parts: Dictionary = look.KINDS.normal
	var right: Rect2 = parts.Connector_Right.rect
	var left: Rect2 = parts.Connector_Left.rect
	_say(absf(right.get_center().x - look.PITCH) <= 2.0 and absf(left.get_center().x) <= 2.0, "connectors stand on the edges: %s, %s" % [str(right), str(left)])
	var p = Paragon.new()
	p.set_boards(data)
	p.level = 100
	p.paragon_level = 10
	var v = View.new(p, look)
	root.add_child(v)
	v.size = Vector2(760, 900)
	var place: Vector2i = p.joined(p.start_place())[0]
	_say(v.place_under(v.rect_of(place).get_center()) == place, "the node under its own middle is itself")
	_say(look.BACK != null and look.BACK_SIZE.y >= 1060.0, "the ground behind the boards: %s" % str(look.BACK_SIZE))
	_say(String(look.TEXTS.refund_all) != "", "the refund button's text: %s" % look.TEXTS.refund_all)
	for q in data.boards[data.order[0]].cells.size():
		var n: Dictionary = data.nodes.get(int(data.boards[data.order[0]].cells[q]), {})
		if not n.get("bonus", []).is_empty():
			var at: Vector2i = p.place_of(p.attached[0], q)
			v.centre_on(at)
			print("check: tooltip: %s" % v._get_tooltip(v.rect_of(at).get_center()).replace("\n", " / "))
			break
	v.centre_on(place)
	for button in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		for down in [true, false]:
			var e := InputEventMouseButton.new()
			e.button_index = button
			e.pressed = down
			e.position = v.rect_of(place).get_center()
			v._gui_input(e)
		_say(p.owned.has(place) == (button == MOUSE_BUTTON_LEFT), "a click of button %d: unlocked %s" % [button, str(p.owned.has(place))])
	_glyph_window(s, ui, look, page.kit, data)
	v.free()
	_choice(s, ui, p)
	page.free()


# The window of the glyphs: a click on a cell puts the glyph in, another takes it out.
func _glyph_window(s, ui, look: Dictionary, kit, data: Dictionary) -> void:
	var View = load("res://viewer/ui_paragon_board.gd")
	View.read_icons(kit, look, {}, data.glyphs)
	_say(look.AURA.tex != null, "the tile of a glyph's reach: %s" % str(look.AURA.rect))
	var none: Array = []
	for g in data.glyphs.values():
		for i in [1, 2]:
			if look.ICONS.get(int(g.icons[i])) == null:
				none.append(g.name)
	_say(none.is_empty(), "the glyphs' pictures, but %s" % str(none))
	var p = Paragon.new()
	p.set_boards(data)
	p.level = 100
	p.paragon_level = 300
	var at = _walk(p, func(q): return bool(p.node_at(q).socket))
	var w = load("res://viewer/ui_paragon_glyph.gd").new()
	var built: bool = w.build(s, ui)
	_say(built and at != null, "the window of the glyphs is built, %s, cells of %s, %s apart" % [str(w.own_size()) if built else "", str(w.side), str(w.gap)])
	if not built or at == null:
		w.free()
		return
	root.add_child(w)
	w.place(Rect2(Vector2.ZERO, w.own_size()))
	w.open(p, at, look)
	print("check: glyph window: header \"%s\", grid %s, %d columns" % [w.window.find_child(w.HEADER, true, false).text, str(w._scroll.size), w.grid.columns])
	for put in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = true
		e.position = w.grid.rect_of(1).get_center()
		w.grid._gui_input(e)
		_say((p.glyph_at(at) == int(p.glyph_order[1])) == put, "a click on a glyph: in the socket %s" % str(put))
	print("check: glyph: %s" % w.tell(p, int(p.glyph_order[0]), at, look.TEXTS).replace("\n", " / "))
	w.free()


# The window built from the records, gone through and closed by its buttons.
func _choice(s, ui, p) -> void:
	var w = load("res://viewer/ui_paragon_choice.gd").new()
	var built: bool = w.build(s, ui)
	_say(built, "the window of the boards is built")
	if not built:
		w.free()
		return
	root.add_child(w)
	w.place(Rect2(0, 0, 734, 1060))
	_say(w.open(p, p.gate_place(Vector2i.ZERO, Vector2i(0, -1)), {}), "it opens")
	var names := {}
	for i in w.boards.size():
		names[w._text_of(w.window, "BoardNameText")] = true
		if i == 0:
			print("check: number \"%s\", list: %s" % [w._text_of(w.window, "Board_Carousel_Numbers"), w._list.get_parsed_text().replace("\n", " / ")])
		w._clicked("Right_Arrow", null)
	_say(names.size() == w.boards.size() and w.index == 0, "the arrow goes round %d boards" % names.size())
	var asked: Array = []
	w.previewed.connect(func(id): asked.append(id))
	w._clicked("KBM_Button_Preview", null)
	_say(asked == [w.boards[0]], "Preview gives the board shown")
	w.tell_preview("limit")
	var b := w.row.find_child("Button_AttachBoard", true, false) as Button
	_say(b != null and b.disabled, "at the limit the attach button is off")
	w.tell_preview("")
	_say(b != null and not b.disabled, "else it is on; it says \"%s\", the text \"%s\" \"%s\"" % [b.text if b != null else "", w._text_of(w.told, "BoardPreview_Text"), w._text_of(w.told, "BoardLimit_Text")])
	w._clicked("KBM_Button_Cancel", null)
	_say(not w.visible, "Cancel closes it")
	w.row.free()
	w.told.free()
	w.free()
