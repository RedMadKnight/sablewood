extends Node
## The fields of the windows' records (group 46) that ui_dialog.gd and ui_storyboard.gd draw
## from: each is looked for in the built windows themselves, with no name of a control in the
## test but where the order of a stack is asked for.
##   --headless --path . res://viewer/checks/check_ui_fields.tscn -- <game> <definitions.json>

const UiDialog := preload("res://viewer/ui_dialog.gd")
const UiStoryboard := preload("res://viewer/ui_storyboard.gd")
const ACHIEVEMENTS := 519973
const MINIMAP := 4016
const UiNotice := preload("res://viewer/ui_notice.gd")
const DEATH := "DeathMenu"           # its shade is a stretched plate of 1102 x 784 on 1000 x 600
const MENU := 479521               # FrontEnd_CharacterCreate_Overlay

var _bad := 0
var _n := {}


func _ok(what: String, yes: bool, more = "") -> void:
	print("%s  %s%s" % ["ok  " if yes else "BAD ", what, "  (%s)" % more if str(more) != "" else ""])
	_bad += 0 if yes else 1


# One field held against what was built: counted, and the first that differs told.
func _hold(field: String, c: Control, yes: bool) -> void:
	var e: Array = _n.get_or_add(field, [0, 0, ""])
	e[0] += 1
	if not yes:
		e[1] += 1
		if e[2] == "":
			e[2] = "%s %s" % [c.name, c.rotation_degrees]


func _walk(d, n: Node) -> void:
	for c in n.get_children():
		if c is Control and c.has_meta("ui_style") and not c.has_meta("ui_piece"):
			_look(d, c, c.get_meta("ui_style"))
			_walk(d, c)


func _look(d, c: Control, s: Dictionary) -> void:
	var num := func(k: String, otherwise := 0.0) -> float: return d._num(s, k, otherwise)
	if c is Label:
		match int(num.call("eTextJustifyVertical")):
			1: _hold("eTextJustifyVertical 1", c, c.vertical_alignment == VERTICAL_ALIGNMENT_TOP)
			3: _hold("eTextJustifyVertical 3", c, c.vertical_alignment == VERTICAL_ALIGNMENT_BOTTOM)
		if num.call("nOutlineStrength") > 0:
			_hold("nOutlineStrength", c, c.get_theme_constant("outline_size") == int(num.call("nOutlineStrength")))
	elif int(num.call("eHorizontalAnchoring")) != 3 and num.call("nMaxWidth") > 0 and num.call("nMaxWidth") >= num.call("nMinWidth"):
		_hold("nMaxWidth", c, c.size.x <= num.call("nMaxWidth") + 0.5)
	if c is Button and d.linked and int(num.call("eResizeToFit")) == 0:
		for of in [["nWidth", "nMinWidth", "eHorizontalAnchoring", c.size.x], ["nHeight", "nMinHeight", "eVerticalAnchoring", c.size.y]]:
			if num.call(of[0]) > 0 and int(num.call(of[2])) != 3:
				_hold("a button's " + of[0], c, of[3] <= maxf(num.call(of[0]), num.call(of[1])) + 1.5)
	if num.call("bBlinkForever") != 0:
		_hold("bBlinkForever", c, c.has_node("Blink"))
	if absf(num.call("flRotation")) > 0.0 and c.visible:
		_hold("flRotation", c, is_equal_approx(fposmod(c.rotation_degrees, 360.0), fposmod(num.call("flRotation"), 360.0)))


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	s.open(a[0])
	s.load_definitions(a[1])
	s.set_locale("plpl")
	var ui = ClassDB.instantiate("SwUi")
	ui.build_frames(s)
	_globals(s, ui)
	await _plates(s, ui)
	var boards: Array = []             # [storyboard, whether it loops, its parent, the dialog]
	for job in [[ACHIEVEMENTS, {}], [MINIMAP, {"ZoneTime": {"nBottom": 0}}], [MENU, {}]]:
		var d := UiDialog.new(s, ui)
		d.linked = true
		d.templates_by_hash = true
		d.patch = job[1]
		var root: Control = d.build(job[0])
		add_child(root)
		for t in d.dialog.get("templates", []):
			var x = d.instance_template(String(t.name), "T_" + String(t.name))
			if x != null:
				root.add_child(x)
				d._place(x, {}, Vector2(1920, 1200))
		d.relayout(root, Vector2(1920, 1200))
		_walk(d, root)
		for e in d.storyboards:
			boards.append([int(e.sno), int(e.get("finish", 0)) == 1, (e.control as Control).get_parent(), d])
		if job[0] == ACHIEVEMENTS:
			var icon = root.find_child("Achievement_Icon_Content", true, false)
			var text = root.find_child("ListItem_Wrapper", true, false)
			_ok("bReverseOrder: the achievement's picture stands left of its text", icon != null and text != null and icon.position.x < text.position.x, "%s %s" % [icon.position.x, text.position.x] if icon != null and text != null else "missing")
		elif job[0] == MINIMAP:
			var name_l: Control = d.nodes.get("area_name")
			var row: Control = name_l.get_parent()
			_ok("eLayoutBehavior 1: the area's name keeps inside its row", name_l.position.x >= 0.0 and name_l.position.x + name_l.size.x <= row.size.x + 1.0, "%s of %s" % [name_l.position.x + name_l.size.x, row.size.x])
			# a Blinker swings between its alphas
			for b in root.find_children("Blink", "", true, false):
				if b.speed > 0.0 and b.least < 1.0:
					var lone := Control.new()
					add_child(lone)
					var k := UiDialog.Blink.new(b.least, b.speed, 0.0)
					lone.add_child(k)
					var low := 1.0
					for i in 200:
						k._process(0.05)
						low = minf(low, lone.modulate.a)
					_ok("a Blinker swings down to flBlinkerMinAlpha", lone.modulate.a <= 1.0 and absf(low - b.least) < 0.06, "%s of %s" % [low, b.least])
					lone.free()
					break
	for f in _n:
		_ok("%s: %d controls" % [f, _n[f][0]], _n[f][0] > 0 and _n[f][1] == 0, "%d differ, first %s" % [_n[f][1], _n[f][2]] if _n[f][1] > 0 else "")
	# a storyboard that loops (eFinishBehavior 1) plays on past its length, another stops
	var told := {}
	for b in boards:
		if told.has(b[1]):
			continue
		var p := UiStoryboard.new(b[3], s)
		add_child(p)
		var up: Node = b[2]
		while up is Control:
			(up as Control).visible = true
			up = up.get_parent()
		if p.play(b[0], b[2], b[1]) and float(p.running[-1].dur) > 0.0:
			var first: Dictionary = p.running[-1]
			for i in 400:
				p._process(0.25)
			told[b[1]] = p.running.has(first) == b[1]
		p.free()
	_ok("eFinishBehavior 1: the storyboard plays on, another stops", told.get(true, false) and told.get(false, false), told)
	print("check_ui_fields: %s" % ("all well" if _bad == 0 else "%d BAD" % _bad))
	get_tree().quit(1 if _bad > 0 else 0)


# No plate stands out of its control: at the notice of a discovered area (a black square lay behind it), and at the window of death.
func _plates(s, ui) -> void:
	var notice := UiNotice.new()
	add_child(notice)
	notice.setup(s, ui)
	notice.set_deferred("size", Vector2(1920, 1200))
	notice.say("Odkryto obszar", "Strzaskane Szczyty: +5")
	for i in 3:
		await get_tree().process_frame
	_plates_of("the notice", notice)
	notice.free()
	for e in s.toc_entries(46):
		if String(e.name) == DEATH:
			var d := UiDialog.new(s, ui)
			d.linked = true
			var root: Control = d.build(int(e.id))
			add_child(root)
			d.relayout(root, Vector2(1920, 1200))
			_plates_of("the window of death", root)
			root.free()


func _plates_of(what: String, root: Node) -> void:
	var n := 0
	var out := []
	for np: NinePatchRect in root.find_children("*", "NinePatchRect", true, false):
		var room := (np.get_parent() as Control).size
		if room.x < 1.0 or room.y < 1.0:
			continue
		n += 1
		var over := np.size * np.scale - room
		if absf(over.x) > 1.5 or absf(over.y) > 1.5:
			out.append("%s: %s on %s" % [np.get_parent().get_parent().name, np.size * np.scale, room])
	_ok("%s: its %d plates are as large as what they lie on" % [what, n], n > 0 and out.is_empty(), ", ".join(out))


# GlobalUIData's fields for windows.
func _globals(s, ui) -> void:
	var g := UiDialog.ui_globals(s)
	_ok("GlobalUIData is read", g.size() > 100, g.size())
	var d := UiDialog.new(s, ui)
	var bars: Array = d.scroll_handles()
	_ok("tScrollbarStyles: a handle has three pictures, each higher than wide", bars.size() == 3 and bars.all(func(b): return b.region_rect.size.y > b.region_rect.size.x and b.region_rect.size.x > 0.0), str(bars.map(func(b): return b.region_rect)))
	_ok("tScrollbarStyles: a style without a handle gives none", d.scroll_handles(1).is_empty())
	_ok("nMaxRecentAchievements is there", int(g.get("nMaxRecentAchievements", 0)) > 0, g.get("nMaxRecentAchievements"))
	var tip := Control.new()
	add_child(tip)
	tip.size = Vector2(300, 1500)
	tip.global_position = Vector2(0, 8)
	var room := Rect2(0, 0, 1920, 1200)
	var turn := InputEventMouseButton.new()
	turn.pressed = true
	turn.button_index = MOUSE_BUTTON_WHEEL_DOWN
	var moved := UiDialog.tip_wheel(turn, [tip], room, 1.0, s)
	_ok("flTooltipScrollSpeedKBM: a tall tip moves by it", moved and is_equal_approx(tip.global_position.y, 8.0 - float(g.flTooltipScrollSpeedKBM)), tip.global_position.y)
	for i in 20:
		UiDialog.tip_wheel(turn, [tip], room, 1.0, s)
	_ok("   and stops at its foot", is_equal_approx(tip.global_position.y + tip.size.y, 1192.0), tip.global_position.y)
	tip.size.y = 600
	_ok("   a tip that fits stays", not UiDialog.tip_wheel(turn, [tip], room, 1.0, s))
	tip.free()
