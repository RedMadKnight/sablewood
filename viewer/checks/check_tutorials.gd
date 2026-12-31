# A check of the tutorials (viewer/tutorials.gd, ui_tutorial.gd, ui_guide.gd, docs/11_progress.md).
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_tutorials.gd -- <game dir> <definitions.json>
#
# 1. all records are read, the guide's chapters name records that are there, and the guide's flag stands on them;
# 2. every name in the rules "tutorials.on_*" is a record; which of them can be told here is printed;
# 3. a tip is asked for once, seen once by a hero, once by the account with the flag; the save keeps it;
# 4. the places: every tip that says one stands wholly on the screen;
# 5. the windows are built, filled and turned, and the guide shows every part.
extends SceneTree

const LOCALE := "plpl"
var passed := 0
var failed := 0


func _say(good: bool, what: String) -> void:
	if good:
		passed += 1
	else:
		failed += 1
	print("check: %s: %s" % ["ok" if good else "FAIL", what])


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check: FAIL: the game cannot be opened")
		quit(2)
		return
	s.set_locale(LOCALE)
	var Tutorials = load("res://viewer/tutorials.gd")
	var Rules = load("res://viewer/rules.gd")
	var t = Tutorials.new()
	var from := Time.get_ticks_msec()
	t.take(Tutorials.read(s))
	print("read in %d ms" % (Time.get_ticks_msec() - from))
	_say(t.all.size() == s.toc_entries(63).size() and t.all.size() > 0, "%d records read" % t.all.size())

	var listed := {}
	var unnamed := 0
	var lost := 0
	for c in t.guide:
		for p in c.parts:
			unnamed += int(String(p.name).begins_with("GameGuide") or p.name == "")
			for id in p.entries:
				listed[id] = true
				lost += int(not t.all.has(id))
		print("  guide: %s: %s" % [c.name, ", ".join(c.parts.map(func(p): return "%s (%d)" % [p.name, p.entries.size()]))])
	_say(not listed.is_empty() and lost == 0, "the guide lists %d tutorials, %d of them unknown" % [listed.size(), lost])
	_say(unnamed == 0, "%d parts of the guide without a name" % unnamed)
	var flags := 0
	for id in t.all:
		flags += int(int(t.all[id].category) != 0 and int(t.all[id].flags) & 2 == 0)
	_say(flags == 0, "a record with a page of the guide has the guide's flag (%d do not)" % flags)

	var all_rules: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://viewer/rules_default.json"))
	var wrong := []
	var mute := []
	for k in all_rules:
		if String(k).begins_with("tutorials.on_"):
			for n in String(all_rules[k].value).split(",", false):
				var id: int = t.by_name.get(n.strip_edges().to_lower(), -1)
				if id < 0:
					wrong.append(n.strip_edges())
				elif not t.can_tell(id):
					mute.append(n.strip_edges())
	_say(wrong.is_empty(), "names in the rules that are no record: %s" % str(wrong))
	print("  named in the rules, not told (no text, or a key for what the game lacks): %s" % str(mute))
	print("  by a currency: %s, by a vendor: %s" % [str(t.on_currency), str(t.on_vendor)])

	var tip: int = t.by_name["prologue_movement"]
	var shared: int = t.by_name["prologue_herbs"]
	_say(t.ask(tip) and not t.ask(tip) and t.next() == tip, "a tip waits once")
	t.note_seen(tip)
	t.note_seen(shared)
	_say(not t.ask(tip) and t.next() == -1, "a tip seen is not shown again")
	var other = Tutorials.new()
	other.take({"all": t.all, "guide": t.guide, "on_currency": {}, "on_vendor": {}})
	other.account = t.account
	_say(other.ask(tip) and not other.ask(shared), "another hero is told his own tips, not the account's")
	var back = Tutorials.new()
	back.from_save(JSON.parse_string(JSON.stringify(t.to_save())))
	back.account.from_save(JSON.parse_string(JSON.stringify(t.account.to_save())))
	_say(back.to_save() == t.to_save() and back.account.to_save() == t.account.to_save(), "the save gives back what was seen")

	var area := Rect2(0, 0, 1920, 1200)
	var box := Vector2(700, 160)
	for id in t.all:
		var f: Dictionary = t.all[id]
		if f.across >= 0 or f.down >= 0 or f.offset != Vector2.ZERO:
			var at: Vector2 = Tutorials.place(f, box, area, Vector2(610, 90))
			var inside := area.encloses(Rect2(at, box))
			if f.anchor == "":
				_say(inside, "%s stands at %s (%d, %d, %s)" % [f.name, str(at), f.across, f.down, str(f.offset)])

	var ui = ClassDB.instantiate("SwUi")
	if ui.has_method("build_frames"):
		ui.build_frames(s)
	var UiT = load("res://viewer/ui_tutorial.gd")
	var w = UiT.new()
	root.size = Vector2i(1920, 1200)
	root.add_child(w)
	w.setup(s, ui, t)
	w.set_process(false)
	w.show_one(tip)
	var body = w._under(w._tip_box, "body")
	_say(w.current == tip and w._tip_box.size.x > 100 and w._tip_box.size.y > 40, "the tip's window %s at %s" % [str(w._tip_box.size), str(w._tip_box.position)])
	_say(body is Label and body.has_meta("rich"), "the tip has its words")
	var title: Control = w._under(w._tip_box, "title")
	var band: Control = w._under(w._tip_box, "Header_BG")
	var book: Control = w._under(w._tip_box, "complex_tutorial_top_icon")
	_say(band.get_global_rect().grow(1.0).encloses(title.get_global_rect()), "the title %s is on its band %s" % [str(title.get_global_rect()), str(band.get_global_rect())])
	var words: Rect2 = title.get_global_rect()
	_say(book.get_global_rect().end.y <= words.get_center().y - 10.0, "the icon ends at %.0f, over the title's words at %.0f" % [book.get_global_rect().end.y, words.get_center().y])
	var asked := []
	var with_picture: String = Tutorials.with_keys("{hotkey:primary}", s, func(n): asked.append(n); return true)
	var in_words: String = Tutorials.with_keys("{hotkey:primary}", s, func(_n): return false)
	_say(with_picture.begins_with("{icon:") and asked.size() == 1 and in_words != "" and not in_words.contains("MOUSE"), "a key is a picture (%s) or words (%s)" % [with_picture, in_words])
	var has: bool = w._tip.image(load("res://viewer/game_text.gd").token_hash(asked[0], false)) != null
	_say(has, "the picture of the key %s is in the files" % asked[0])
	var place_before: float = w._tip_box.position.y
	w.taken = func() -> float: return 150.0
	w._make_way()
	_say(place_before < 150.0 and w._tip_box.position.y >= 150.0, "the tip goes from %.0f to %.0f, under the target's bar" % [place_before, w._tip_box.position.y])
	w.taken = func() -> float: return 0.0
	w._make_way()
	_say(w._tip_box.position.y >= 150.0, "it stays there when the bar goes")
	w.taken = Callable()
	for level in [1, 2, 30, 80]:
		var old = Tutorials.new()
		old.take({"all": t.all, "guide": t.guide, "on_currency": t.on_currency, "on_vendor": {}})
		var n: int = old.pass_by(level, 0, {})
		_say((n == 0) == (level == 1) and old.was_seen(tip) == (level > 1) and old.was_seen(t.by_name["paragon_firstunlocks"]) == (level > 60), "a hero of level %d without a list: %d seen" % [level, n])
	var by_quest = Tutorials.new()
	by_quest.take({"all": t.all, "guide": t.guide, "on_currency": t.on_currency, "on_vendor": {}})
	by_quest.pass_by(1, 3, {})
	_say(by_quest.was_seen(tip), "a quest behind him tells the same")
	var long: int = t.by_name["waypointtravel"]
	w.show_one(long)
	_say(w.current == long and w._win_root != null and w._win_root.visible and not w._tip_root.visible, "a window with %d slides is shown" % t.slides_of(long).size())
	w.turn(1)
	_say(w.slide == 1 and w._win.nodes.complex_tutorial_slide_value.text.begins_with("2 / "), "its slides are turned: %s" % w._win.nodes.complex_tutorial_slide_value.text)
	_say(w._picture != null and w._picture.texture != null, "its slide has a picture")
	w.close()
	_say(w.current == -1 and not w._win_root.visible, "it is closed")

	var g = load("res://viewer/ui_guide.gd").new()
	root.add_child(g)
	g.setup(s, ui, t)
	g.open()
	_say(g.is_open(), "the guide is open")
	var shown := 0
	var want := 0
	var flat := 0
	for i in t.guide.size() if g.is_open() else 0:
		for j in t.guide[i].parts.size():
			g.part = Vector2i(i, j)
			g._fill_right()
			want += t.guide[i].parts[j].entries.size()
			shown += g._right.get_child_count()
			for c in g._right.get_children():
				flat += int(c.custom_minimum_size.y < 40.0)
	_say(want > 0 and shown == want and flat == 0, "the guide shows %d of %d tutorials, %d without height" % [shown, want, flat])
	print("check_tutorials: %d ok, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
