# The mercenaries' window (ui_mercenary.gd; docs/11_mercenaries.md ME8) built from the game's dialog, without a window or a world.
#   timeout 110 Godot --headless --path <repo> res://viewer/checks/check_mercenary_panel.tscn -- <game dir> <definitions.json> [list]
# `list`: where every control shown stands. NOT CHECKED here: how it looks.
extends Node

const Mercenaries = preload("res://viewer/mercenaries.gd")
const Records = preload("res://viewer/mercenary_records.gd")
const Stats = preload("res://viewer/stats.gd")
const Rules = preload("res://viewer/rules.gd")
const GameText = preload("res://viewer/game_text.gd")
const SCREEN := Rect2(0, 0, 1920, 1200)

var good := 0
var bad := 0


func _say(ok: bool, what: String) -> void:
	good += int(ok)
	bad += int(not ok)
	print("%s  %s" % ["ok   " if ok else "FAILED", what])


func _at(n: String, under: Node):
	return under.get_node_or_null(n)


func _tell(c: Node, depth := 0) -> void:
	for k in c.get_children():
		if k is Control and k.visible and not k.has_meta("ui_piece"):
			print("       %s%s %s %s" % ["  ".repeat(depth), k.name, k.get_global_rect(), (_told(String(k.name), self, k.get_parent()).left(70) if k is Label else k.text.left(70) if k is Button else "")])
			_tell(k, depth + 1)


# What a label shows (UiDialog.rich_text keeps the pieces).
func _told(n: String, w, under = null) -> String:
	var l = w._at(n, under)
	return "".join((l.get_meta("rich_pieces") as Array).map(func(p): return String(p.get("s", "")))) if l is Label and l.has_meta("rich_pieces") else ""


func _inside(c) -> bool:
	return c is Control and c.is_visible_in_tree() and c.size.x > 1.0 and SCREEN.grow(1.0).encloses(c.get_global_rect())


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	var ui = ClassDB.instantiate("SwUi")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]) or ui.build_frames(s) == null:
		print("cannot open")
		get_tree().quit(2)
		return
	Rules.for_now("mercenaries.auto_points", false)
	Records.path(s, "plPL")
	s.set_locale("plPL")
	var m := Mercenaries.new()
	var book := Records.read(s)
	Records.understand(s, Stats.new(s), book)
	m.take(book)
	get_window().size = Vector2i(SCREEN.size)
	var w = load("res://viewer/ui_mercenary.gd").new()
	add_child(w)
	w.size = SCREEN.size
	w.setup(s, ui)
	w.things = func(item: int) -> Dictionary: return {"name": String(s.text(item, "Name")), "icon": 0}
	w.wait_of = func(_p): return 12.0
	w.purse = func(): return [12345, 50000]
	w.take(m)
	var t0 := Time.get_ticks_msec()
	w.open(-1, true)
	w._dlg.prof_report("the window")
	_say(w.is_open(), "the window: %d ms" % (Time.get_ticks_msec() - t0))
	var one = w._at("MercType_Hire")
	_say(_inside(one) and _inside(w._at("MercType_Reinforcement")) and not w._at("DetailOverlay").visible, "two places, nobody in them: %s" % _told("MercType", w, one))
	_say(w._people.get_child_count() == 4 and _inside(w._people), "the list of four beside it: %s" % w._people.get_global_rect())
	w._act(0, "Hire")
	w._act(1, "Help")
	w._act(0, "Help")
	w._fill()
	_say(m.hired == 0 and int(m.helper.index) == 1 and _told("MercTypeName", w, one).contains(m.class_at(0).name), "hired by its button: %s, %s; the same one cannot also be the reinforcement" % [_told("MercTypeName", w, one), _told("MercRank", w, one)])
	w.in_den = false
	w._act(1, "Hire")
	_say(m.hired == 0, "not in the Den: nobody is hired")
	m.gains(0, 5000.0)
	w.open(0, false)
	_say(w._nodes.size() == m.trees[0].nodes.size() and w._nodes.values().all(_inside), "his tree: %d nodes, all on the screen" % w._nodes.size())
	var apart := true
	var all: Array = w._nodes.values()
	for i in all.size():
		for j in range(i + 1, all.size()):
			apart = apart and all[i].get_global_rect().get_center().distance_to(all[j].get_global_rect().get_center()) > all[i].get_global_rect().size.x * 0.6
	_say(apart, "no two nodes on one place")
	var had: int = m.points_left(0)
	var first := 0
	for n in m.trees[0].nodes:
		if first == 0 and m.trees[0].can_buy(int(n.id)) == "":
			first = int(n.id)
	var marks := ["Skill_NewIndicator", "Reputation_NewIndicator"].map(func(n): return _inside(w._at(n)))
	_say(marks == [true, true] and not w._at("Reinforcement_NewIndicator").visible and _inside(w._at("NewIndicator", one)), "marked: points to spend and ranks not looked at, on his tabs and his place")
	_say(had == 4 and w.press_node(first) and m.points_left(0) == had - 1, "a click spends a point of %d: %s" % [had, w._nodes[first].tooltip_text.left(300).replace("\n", " | ")])
	w._fill()
	_say(w._at("Claimed", w._nodes[first]).visible and _told("SkillPointsAvailable", w) == str(had - 1), "the node is taken, %s left" % _told("SkillPointsAvailable", w))
	_say(w.press_node(first, true) and m.points_left(0) == had, "the other button gives it back")
	if args.has("list"):
		_tell(w)
	w.tab = "Tab_Reinforcement"
	w.open(1, false)
	_say(range(1, 7).all(func(i): return _inside(w._at("OptionListEntry", w._choice(i)))) and not w._choice(7).visible, "six skills to choose from")
	w._chosen(2)
	_say(int(m.helper.power) == int(m.class_at(1).skills.keys()[2]), "the third is chosen: %s" % w.facts_of(int(m.helper.power)).name)
	w.choosing = "when"
	w._fill()
	_say(range(1, 10).all(func(i): return w._choice(i).visible) and not w._choice(10).visible, "nine opportunities")
	w._chosen(7)
	_say(int(m.helper.opportunity) == 7, "the eighth: %s" % w.title_of(7))
	if args.has("list"):
		_tell(w)
	w.tab = "Tab_Reputation"
	w.open(0, false)
	var tiles := []
	_say(not w._at("Reputation_NewIndicator").visible and m.news(0).skills and int(m.to_save().classes[0].seen) == m.level(0), "his ranks are looked at: no mark")
	var many = w._at("Currencies_dynamictext")
	_say(_told("Currencies_dynamictext", w) == GameText.format_value(12345.0, "0") and _inside(many) and w._at("CurrencyContainer").get_global_rect().grow(35.0).encloses(many.get_global_rect()) and not many.get_global_rect().intersects(w._at("Currencies_icons").get_global_rect().grow(-3.0)), "the marks he has: %s %s beside %s, %s" % [_told("Currencies_dynamictext", w), many.get_global_rect(), w._at("Currencies_icons").get_global_rect(), w._at("Inventory_Currency_Merc_Generic_Currency").tooltip_text])
	for c in w._at("Reward_List").get_children():
		if c.has_meta("rank"):
			tiles.append(c)
	_say(tiles.size() == 10 and tiles.all(func(c): return c.is_visible_in_tree() and c.size.x > 1.0), "ten ranks")
	var page: Rect2 = w._at("TabContent_Reputation").get_global_rect().grow_individual(30.0, 2.0, 30.0, 2.0)
	_say(tiles.all(func(c): return page.encloses(c.get_global_rect())) and page.encloses(w._at("HowTo_Description_Text").get_global_rect()), "all of them and the words under them within the page")
	_say(w._at("Checkmark", tiles[4]).visible and not w._at("Checkmark", tiles[5]).visible, "five of them reached")
	for t in tiles:
		print("       %s" % t.tooltip_text.replace("\n", " | "))
	_say(tiles.all(func(c): return c.tooltip_text.contains("\n")), "each says what it gives")
	_say(w.progress(0) == [0, 2500], "%s to the next" % str(w.progress(0)))
	if args.has("list"):
		_tell(w)
	var got := [0]
	m.pays = func(c: int, n: int): got[0] += n if c == 60 else 0
	m.gains(0, 18000.0)
	var ranks: int = got[0]
	m.gains(0, 50000.0)
	_say(m.level(0) == 10 and got[0] - ranks == 200, "after the last rank 50,000 points give twice 100 marks")
	_say(w.progress(0) == [0, 25000], "and the bar goes on")
	w.close()
	_say(not w.is_open(), "closed")
	print("%d ok, %d failed" % [good, bad])
	get_tree().quit(1 if bad > 0 else 0)
