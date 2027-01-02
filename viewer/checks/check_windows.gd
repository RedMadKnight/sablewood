# The windows opened by their keys (player_progress.gd), measured as they are laid out: whether a key pressed while the worker reads
# opens its window, whether anything of it is seen, whether its parts stand inside their frame and none over another.
#
#   Godot --headless --path <repo> res://viewer/checks/check_windows.tscn -- <game dir> <definitions.json> [R,E,N,H,L,Y,O,M] [1400x860]
# The doll of the character's panel is check_doll.gd's. NOT CHECKED here: how it looks.
extends Node

const MainTabs = preload("res://viewer/ui_main_tabs.gd")
const Offers = preload("res://viewer/quest_offers.gd")
const Rules = preload("res://viewer/rules.gd")
const WINDOWS := {"R": "renown", "E": "social_wheel", "N": "mercenaries", "H": "game_guide", "L": "journal", "Y": "achievements", "O": "profile", "M": "world_map"}

class Stub extends "res://viewer/checks/check_progress.gd".Play:
	var goal_from = null
	var side_play = preload("res://viewer/checks/check_journal.gd").Side.new()
	var set_aside := -1
	var done_quests := [654109]
	var level := 1
	func travel_to(_a, _b, _c) -> void: pass

class Runner extends "res://viewer/checks/check_journal.gd".Runner:
	var talking := false

class Hud extends Control:
	var goal_from = null
	func _quest_kind() -> int: return 4
	func _quest_icon(_a := "", _b := 0) -> int: return 0
	var ui

class Bag extends Control:
	signal opened
	var elsewhere := {}
	func close() -> void: pass

var passed := 0
var failed := 0
var p
var screen: Rect2


func _say(good: bool, what: String) -> void:
	passed += int(good)
	failed += int(not good)
	print("check: %s: %s" % ["ok" if good else "FAIL", what])


func _seen(c) -> bool:
	return c is Control and c.is_visible_in_tree() and c.size.x > 1.0 and c.size.y > 1.0


func _in(c, of: Rect2, slack := 2.0) -> bool:
	return _seen(c) and of.grow(slack).encloses(c.get_global_rect())


# The pairs of them that lie over one another by more than `slack` px both ways.
func _over(all: Array, slack := 2.0) -> Array:
	var out := []
	for i in all.size():
		for j in range(i + 1, all.size()):
			var r: Rect2 = all[i].get_global_rect().intersection(all[j].get_global_rect())
			if r.size.x > slack and r.size.y > slack:
				out.append("%s %s / %s %s" % [all[i].name, all[i].get_global_rect(), all[j].name, all[j].get_global_rect()])
	return out


func _find(under: Node, n: String):
	return under.find_child(n, true, false)


func _key(what: String) -> void:
	var text: String = MainTabs.key_text(what)
	var parts := text.split("+", false)
	var e := InputEventKey.new()
	e.keycode = OS.find_keycode_from_string(parts[-1].strip_edges())
	e.shift_pressed = parts.size() > 1
	e.pressed = true
	get_viewport().push_input(e)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var a := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	var ui = ClassDB.instantiate("SwUi")
	if a.size() < 2 or not s.open(a[0]) or not s.load_definitions(a[1]) or not ui.build_frames(s):
		print("check: FAIL: the game cannot be opened")
		get_tree().quit(2)
		return
	s.set_locale("plPL")
	Game.storage = s
	var asked := "R,E,N,H,L,Y,O,M" if a.size() < 3 else a[2]
	var wide := Vector2(1400, 860) if a.size() < 4 else Vector2(float(a[3].split("x")[0]), float(a[3].split("x")[1]))
	get_window().size = Vector2i(wide)
	screen = Rect2(Vector2.ZERO, wide)
	var play := Stub.new()
	add_child(play)
	play.add_child(play.view)
	play.view.add_child(play.view.hero)
	play.hud = Hud.new()
	play.hud.ui = ui
	play.add_child(play.hud)
	play.runner = Runner.new()
	play.add_child(play.runner)
	play.add_child(play.side_play)
	Offers.all = {1082338: {"prio": -1}}
	play.runner.book = {"active": [{"quest": 1082338, "phase": 0}], "done": [654109]}
	play.plan = {"world": 69068}      # Sanctuary
	p = load("res://viewer/player_progress.gd").new()
	p.set_process(false)
	add_child(p)
	p.setup(play)
	p.events.set_process(false)
	p.world_map.holds = func(_c): return false      # (the stand-ins have no waypoints and no things used)
	p.world_map.knows = func(_a): return false
	p.world_map.used = func(_m): return false
	p.ready_to_show = true
	if "H" in asked or "O" in asked:
		p.tutorials.take(p.Tutorials.read(s))
	if "E" in asked or "O" in asked:
		p.collections.take(p.Collections.read(s))
		p.collections.prefix = p.collections.titles.keys()[0]
		p.profile.hero_name = func(): return {"name": "Name", "class": "Class", "record": "Necromancer", "female": false}
	if "R" in asked:
		p.renown.take(p.Renown.read(s))
	if "Y" in asked:
		p.achievements.take(p.Achievements.read(s))
		p.counting = true
		var many: Array = p.achievements.all.keys().filter(func(id): return p.achievements.all[id].rewards.size() > 1 and p.achievements.shown(id))
		for id in many.slice(0, 3):      # earned, with two rewards and more
			p.achievements.when[id] = 1700000000
	if "N" in asked:
		_mercenaries(s)
	for k in asked.split(","):
		await _one(k)
	print("check_windows: %d passed, %d failed" % [passed, failed])
	get_tree().quit(1 if failed > 0 else 0)


func _mercenaries(s) -> void:
	Rules.for_now("mercenaries.auto_points", false)
	var Records = load("res://viewer/mercenary_records.gd")
	var m = load("res://viewer/mercenaries.gd").new()
	Records.path(s, "plPL")
	var book = Records.read(s)
	Records.understand(s, load("res://viewer/stats.gd").new(s), book)
	m.take(book)
	var w = p.mercenary_window
	w.run = func(work: Callable, then: Callable): Game.run_soon(p, work, then)
	w.things = func(item: int) -> Dictionary: return {"name": String(s.text(item, "Name")), "icon": 0}
	w.wait_of = func(_p): return 12.0
	w.take(m)


func _one(k: String) -> void:
	var w = {"R": p.regions, "E": p.wheel, "N": p.mercenary_window, "H": p.guide, "L": p.journal, "Y": p.screen, "O": p.profile, "M": p.world_map}[k]
	while not Game.worker_free():
		await get_tree().process_frame
	Game.run(func(): OS.delay_msec(700))      # (the world is read)
	var t0 := Time.get_ticks_msec()
	_key(WINDOWS[k])
	var longest := 0
	var last := t0
	while (not w.is_open() or k == "M" and (w._reading or not w._plates.stands())) and Time.get_ticks_msec() - t0 < 40000:
		await get_tree().process_frame
		longest = maxi(longest, Time.get_ticks_msec() - last)
		last = Time.get_ticks_msec()
	_say(w.is_open(), "%s (%s) pressed while the worker reads: open after %d ms, the picture stood %d ms at most" % [k, WINDOWS[k], last - t0, longest])
	for i in 3:
		await get_tree().process_frame
	if not w.is_open():
		return
	var seen: Array = w.find_children("*", "Control", true, false).filter(func(c): return _seen(c) and screen.intersects(c.get_global_rect()))
	var words: Array = seen.filter(func(c): return c is Label and c.text.strip_edges() != "" or c is RichTextLabel and c.get_parsed_text() != "")
	_say(seen.size() > (5 if k == "M" else 20) and (k == "M" or words.size() > 1) and w.get_global_rect().is_equal_approx(screen), "%s: %d controls and %d texts of it are seen, over the whole picture" % [k, seen.size(), words.size()])
	await call("_look_" + k, w)
	_key(WINDOWS[k])
	_say(not w.is_open(), "%s: the key again closes it" % k)


func _look_R(w) -> void:
	var frame: Rect2 = w._at("Overlay_ModalFraming").get_global_rect()
	_say(screen.encloses(frame), "the frame %s is on the screen" % frame)
	var rewards: Array = w._at("Overlay_Rewards").get_children().filter(_seen)
	var columns: Array = w._at("Overlay_Icons_Container").get_children().filter(_seen)
	_say(rewards.size() == 5 and rewards.all(_in.bind(frame, 0.0)) and _over(rewards).is_empty(), "five rewards inside it, none over another: %s" % str(_over(rewards)))
	_say(columns.size() == 2 and columns.all(_in.bind(frame, 0.0)) and _over(columns).is_empty(), "two columns of counters inside it: %s" % str(columns.map(func(c): return c.get_global_rect())))
	var rows := []
	for c in columns:
		rows.append_array(c.get_children().filter(_seen))
	_say(rows.size() > 2 and rows.all(_in.bind(frame, 0.0)) and _over(rows).is_empty(), "their %d rows too: %s" % [rows.size(), str(_over(rows))])
	var close = w._at("Overlay_Close")
	_say(_in(close, frame) and _over([w._at("Overlay_Rewards"), w._at("Overlay_Icons"), close]).is_empty(), "rewards, counters and the button under one another")


func _look_E(w) -> void:
	_say(range(3).filter(func(i): return _seen(w._at_wheel(i))) == [w.at], "one wheel of the three is seen")
	var wheel: Control = w._wheel
	var icons := []
	for i in 8:
		var b = _find(_find(wheel, "Wheel_Input_%d" % (i + 1)), "Wheel_Input_Emote")
		icons.append(b.get_node_or_null("Icon") if b != null else null)
	_say(icons.all(_seen), "eight places")
	var ring: Rect2 = _find(wheel, "Wheel_BG").get_global_rect()
	_say(icons.all(_in.bind(ring)) and _over(icons, 0.0).is_empty(), "their pictures inside the wheel %s, none over another: %s" % [ring, str(_over(icons, 0.0))])
	var turns := icons.map(func(c): return int(round(rad_to_deg((c.get_global_rect().get_center() - ring.get_center()).angle()) / 45.0 - 0.01)))
	var faces := {}
	for c in icons:
		c.get_parent().draw.emit()      # (the button gives its picture its state's one each time it is drawn)
		if c.texture is AtlasTexture:
			faces[[c.texture.atlas, c.texture.region]] = true
	var held := range(8).filter(func(i): return w.book.emotes.has(w.book.emote_at(w.at * 8 + i))).size()
	_say(faces.size() == held, "%d emotes, %d pictures" % [held, faces.size()])
	var apart := {}
	for t in turns:
		apart[posmod(t, 8)] = true
	_say(apart.size() == 8, "each in a slice of its own: %s" % str(turns))
	var sides: Array = wheel.find_children("SocialWheel_Nav-*_Text", "Label", true, false).filter(_seen)
	_say(sides.size() == (2 if w.at == 1 else 1) and sides.all(func(l): return _in(l, screen, 0.0) and l.get_minimum_size().x <= l.size.x + 1.0), "the names of the wheels beside it whole: %s" % str(sides.map(func(l): return [l.text, l.get_global_rect()])))
	for l in sides:
		var side: String = l.name.trim_suffix("_Text")
		var key = _find(wheel, side + "_MKB-Input")
		var back: Rect2 = _find(wheel, side + "_Background").get_global_rect()
		_say(_in(l, back) and _in(key, back) and _over([l, key]).is_empty(), "%s: its name and the mouse wheel's picture on its plate %s, %s %s" % [side, back, l.get_global_rect(), key.get_global_rect()])
	_say(_over(sides + [_find(wheel, "Wheel_BG")]).is_empty(), "and beside the wheel")
	var plate = _find(wheel, "SocialWheel_Nav_Edit_BG")
	var light := 0.0
	for c in plate.find_children("*", "CanvasItem", true, false):
		if c.is_visible_in_tree() and c.has_meta("ui_piece"):
			light = maxf(light, c.modulate.get_luminance())
	if w.at == 0:
		w.at = 1
		w._fill()
		_look_E(w)
		w.at = 0
	_say(light < 0.2, "the plate under the button is dark (%.2f)" % light)


func _look_N(w) -> void:
	var buttons: Array = w._box.find_children("*", "BaseButton", true, false).filter(func(b): return _seen(b) and String(b.name) in ["GoToHideout_Button", "Close_Button", "CloseButton", "Button_Close"])
	print("   buttons: ", w._box.find_children("*", "BaseButton", true, false).filter(_seen).map(func(b): return [b.name, b.get_global_rect()]))
	_say(_over(buttons).is_empty(), "the buttons below are apart: %s" % str(buttons.map(func(b): return [b.name, b.get_global_rect()])))
	var ranks := []
	for n in ["MercType_Hire", "MercType_Reinforcement"]:
		ranks.append_array([w._at("MercRank", w._at(n)), w._at("MercTypeName", w._at(n))].filter(_seen))
	_say(ranks.is_empty(), "nobody hired: no name and no rank stands in the two places: %s" % str(ranks.map(func(l): return l.text)))
	_say(_in(w._at("MercType_Hire"), screen) and _in(w._at("MercType_Reinforcement"), screen) and _over([w._at("MercType_Hire"), w._at("MercType_Reinforcement"), w._people]).is_empty(), "the two places and the list are apart")
	var bag := Bag.new()
	add_child(bag)
	p._take_bag(bag)
	w.close()
	bag.elsewhere["Mercenary"].call()
	_say(w.is_open(), "the bag's tab opens this window and not the bare template")


func _sides(a: Control, b: Control, what: String) -> void:
	_say(_seen(a) and _seen(b) and a.get_child_count() > 0 and _over([a, b]).is_empty(), "%s: %s and %s" % [what, a.get_global_rect(), b.get_global_rect()])


func _text(l) -> String:
	return l.get_meta("rich").get_parsed_text() if l.has_meta("rich") else l.text


func _heads(w, title: String, heading: String) -> void:
	for a in [["NavBar", title], ["Content_Header_BG", heading]]:
		var bar = w._dlg.nodes[a[0]]
		var l = _find(bar, "ListTitle_Text")
		_say(a[1] != "" and _text(l).to_lower() == String(a[1]).to_lower() and _in(l, bar.get_global_rect()), "%s says \"%s\"" % [a[0], _text(l)])


func _look_H(w) -> void:
	_heads(w, w._title(), w.tutorials.guide[w.part.x].parts[w.part.y].name)
	var rows: Array = w._right.get_children().filter(_seen)
	var list: Rect2 = w._right.get_parent().get_global_rect()
	var deep := []      # how far each one's words and pictures go past its own rectangle
	for r in rows:
		var own: Rect2 = r.get_global_rect().grow(2.0)
		deep.append(r.find_children("*", "Control", true, false).filter(func(c): return _seen(c) and (c is Label or c.name == "Entry_Image") and not own.encloses(c.get_global_rect())).size())
	_say(rows.size() > 1 and rows.all(func(r): return r.get_global_rect().size.x <= list.size.x + 1.0) and _over(rows).is_empty() and deep.max() == 0,
		"%d tutorials as wide as the list (%s), none over another, nothing past its own place: %s" % [rows.size(), list, str(deep)])
	_sides(w._left, w._right, "the list and the page beside each other")


func _look_O(w) -> void:
	_heads(w, w._title(), w._name_of(w.PAGES[w.page]))
	var card = _find(w._right, "HeaderProfileCard")
	var said := ["Class Name_Text", "CharacterName", "PlayerID"].map(func(n): return _find(card, n))
	_say(said.all(func(l): return _in(l, card.get_global_rect()) and _text(l) != "") and _over(said, 4.0).is_empty(), "the card %s says the class, the name and the title: %s" % [card.get_global_rect(), str(said.map(func(l): return [_text(l), l.get_global_rect()]))])
	_say(_in(_find(card, "Class_Icon"), card.get_global_rect()) and _find(card, "Class_Icon").get_child(-1).visible, "with the class's sign: %s" % _find(card, "Class_Icon").get_global_rect())
	_sides(w._left, w._right, "the list and the page beside each other")


func _look_Y(w) -> void:
	var cards: Array = w._recent.get_children().filter(_seen)
	_say(cards.size() == 3 and _over(cards).is_empty() and cards.all(func(c): return c.find_children("*", "Label", true, false).filter(_seen).all(_in.bind(c.get_global_rect()))),
		"three cards, all their words in them, none over another: %s" % str(cards.map(func(c): return c.get_global_rect())))
	_say(_seen(w._left) and w._left.get_child_count() > 10, "its folders: %d, %s" % [w._left.get_child_count(), w._left.get_global_rect()])


func _look_L(w) -> void:
	var rows: Array = w._list.get_children()
	var list: Rect2 = w._list.get_parent().get_global_rect()
	var plates := rows.map(func(r): return r.find_child("button", true, false))
	_say(plates.size() > 1 and _over(plates).is_empty() and range(rows.size()).all(func(i): return _in(plates[i], rows[i].get_global_rect())), "each one's plate under itself alone: %s" % str(plates.map(func(b): return b.get_global_rect())))
	_say(rows.size() == w.entries().size() and rows.all(func(r): return r.get_global_rect().size.y > 20.0 and r.get_global_rect().size.x <= list.size.x + 1.0 and _in(r.find_child("Quest_Title_Text", true, false), r.get_global_rect())) and _over(rows).is_empty(),
		"%d quests in the list %s, their names inside their rows, none over another: %s" % [rows.size(), list, str(rows.map(func(r): return [r.get_global_rect(), r.find_child("Quest_Title_Text", true, false).get_global_rect()]))])
	_say(_seen(w._list) and _in(w._at(w.TABS.keys()[0]), screen) and w._list.get_child_count() > 0, "its tabs and list: %s, %s" % [w._at(w.TABS.keys()[0]).get_global_rect(), w._list.get_global_rect()])


func _look_M(w) -> void:
	_say(not w.map.is_empty() and not w._waiting.visible, "the map is read and shown")
	var t1 := Time.get_ticks_msec()
	while w.map.marks.is_empty() and Time.get_ticks_msec() - t1 < 15000:
		await get_tree().process_frame
	var p = w._plates
	var t0 := Time.get_ticks_usec()
	p.lay("map_info_stack")
	var took := (Time.get_ticks_usec() - t0) / 1000.0
	var t: Dictionary = w.map.territories.filter(func(x): return x.name == "Dobrewska Tajga")[0]
	_say(w.map.territories.all(func(x): return x.land != ""), "every territory has its land")
	p.title(t.land, t.name)
	var words: Array = ["Zone_Text", "LevelArea_Text"].map(func(n): return p.node(n))
	var plate: Control = p.node("CursorLocation_Details")
	_say(words[0].text == "STRZASKANE SZCZYTY" and words[1].text == "Dobrewska Tajga" and words.all(func(l): return l.is_visible_in_tree() and _in(l, plate.get_global_rect()))
		and absf(plate.get_global_rect().get_center().x - screen.get_center().x) < 20.0 and plate.get_global_rect().position.y < screen.size.y * 0.2, "the title %s over the map: %s, laid in %.1f ms" % [words.map(func(l): return l.text), plate.get_global_rect(), took])
	var counters: Array = p.COUNTERS.keys().map(func(n): return p.node(n))
	if w.renown.regions.is_empty():      # (read by the worker after the rest)
		print("check: the lands' renown is not read yet: not looked at")
	else:
		_say(p.node("RegionProgress_Container").visible and counters.all(func(c): return _in(c, plate.get_global_rect())) and _over(counters).is_empty(), "the land's renown: %s" % str(counters.map(func(c): return [c.get_global_rect(), c.find_child("Rich", true, false).get_parsed_text()])))
	var foot: Control = p.node("Legend")
	var line: Control = p.node("Controller")
	_say(foot.is_visible_in_tree() and _in(foot, screen) and _in(line, foot.get_global_rect()) and absf(foot.get_global_rect().end.y - screen.end.y) < 3.0, "the legend at the foot: %s %s %s" % [foot.get_global_rect(), line.get_global_rect(), line.get_meta("rich").get_parsed_text()])
	var which: Control = p.node("switchinglevels_key")
	_say(which.is_visible_in_tree() and _in(which, screen) and not which.get_global_rect().intersects(foot.get_global_rect()), "which map: %s %s" % [which.get_global_rect(), p.node("switchinglevels_zone_button").get_global_rect()])
	p.open_filter(true)
	var box: Control = p.node("Filter")
	var rows: Array = p._rows.values()
	_say(box.is_visible_in_tree() and _in(box, screen) and rows.size() == p.FILTERS.size() and rows.all(func(b): return _in(b, box.get_global_rect())) and _over(rows).is_empty(), "the filter: %s, rows %s" % [box.get_global_rect(), str(rows.map(func(b): return [b.get_global_rect(), b.find_child("Filter_Title", true, false).text, b.find_child("Filter_Title", true, false).get_global_rect()]))])
	for id in w.map.veils:
		w.seen[id] = true
	w.step = w.map.steps.size() - 1
	w._now_at = -100000
	var all: int = w.marks().filter(func(m): return m.kind == "portal").size()
	p._rows["Dungeons_Filter"].button_pressed = false
	_say(all > 0 and not w.marks().any(func(m): return m.kind == "portal") and w.to_save().filter == ["Dungeons_Filter"], "%d dungeons marked, none when the filter says so" % all)
	p.show_all()
	_say(w.marks().filter(func(m): return m.kind == "portal").size() == all and p.off.is_empty(), "the button brings them back")
	p.open_filter(false)
