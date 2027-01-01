# How a spoken line shows, by its conversation's kind (ConversationDefinition.eConvType).
# Measured on the game's screens of the prologue's hut:
#   3  a conversation with a person (Frac_Prologue_Monk01a): a panel at the bottom with the
#      speaker's name in capitals and the line; the HUD is off while it runs;
#   0  a line said in passing (Frac_Prologue_Village_07): a bubble over the speaker, the HUD stays.
# Every line also goes to the chat log (bottom left), as the General texts' ConversationLineSays
# ("{s1} mówi: {s2}"); the log stands with the HUD.
# The panel is the game's ConversationSubtitle dialog: its template's sizes, colours, fonts, the
# ornament's picture and the all-capitals name are read from it (the ribbon 1300 wide and 240 over
# the screen's bottom, the name 40 high, the text at most 900 wide with its paddings).
# A person's own talk (kind 1) is a bubble (the game's screen of the prologue's inn); every kind
# not in Talks.PANEL_KINDS is. Ours: the order of the
# panel's rows (ornament, name, text, as on the game's screen: the dialog's stack is not laid out
# by ui_dialog.gd for a text set later), its black backing (the game tiles WhiteFade_Horizontal
# tinted black), the whole bubble (the game's ChatBubbleLayer dialog is empty: its bubbles are made
# by the game's code) and the log's place, colour, font and length.
extends Control

const UiDialog = preload("res://viewer/ui_dialog.gd")
const Rules = preload("res://viewer/rules.gd")

const Talks = preload("res://viewer/talks.gd")
const GameText = preload("res://viewer/game_text.gd")   # the game's text markup, made plain

const PANEL := 201741
const GENERAL_TEXTS := 4118
# which kinds take the panel: Talks.PANEL_KINDS (the rule is written there; quest_runner.gd runs a
# conversation by the same list)
# Ours, each a rule of rules.gd (section "talks", edited in DevTools):
var BUBBLE_RISE: float:      # m over the speaker's feet the bubble's foot stands
	get: return Rules.num("talks.bubble_rise", 2.2)
var BUBBLE_WIDTH: float:     # the widest, at 1200 rows of screen; a short line's bubble is as wide as its text
	get: return Rules.num("talks.bubble_width", 420.0)
var BUBBLE_STAYS: float:     # s after its conversation ends
	get: return Rules.num("talks.bubble_stays", 2.0)
var BUBBLE_GAP: float:       # px (at 1200 rows) between the bubble's foot and that point: the mark and the name over a head stay clear
	get: return Rules.num("talks.bubble_gap", 20.0)
var BUBBLE_TEXT_SIZE: int:
	get: return Rules.whole("talks.bubble_text_size", 22)
var LOG_LINES: int:
	get: return Rules.whole("talks.log_lines", 6)
# the dialog names no font size (ui_dialog.gd falls to 20); these are measured on the game's
# screen, in the dialog's units (1200 rows)
var NAME_SIZE: int:
	get: return Rules.whole("talks.name_size", 27)
var TEXT_SIZE: int:
	get: return Rules.whole("talks.text_size", 31)
var LOG_COLOR: Color:
	get: return Color.html(Rules.text("talks.log_color", "de9e5c"))
var LOG_TEXT_SIZE: float:    # at 1200 rows of screen
	get: return Rules.num("talks.log_text_size", 21.6)

var view = null
var panel_open := false      # the HUD is off while true
var log_covered := false     # ours: a screen stands where the log is (the shop's goods): the log is off
var _dialog: UiDialog = null
var _box: Control            # the panel
var _name: Label
var _text: Label
var _backing: ColorRect
var _ornament: TextureRect
var _bubble: PanelContainer
var _bubble_text: Label
var _bubble_at = null        # Node3D or Vector3 (scene space)
var _bubble_left := 0.0
var _log: VBoxContainer
var _log_age := 0.0          # s since the last line
var _log_stays := 20.0
var _log_fades := 2.0
var _says := "{s1}: {s2}"
var _style := {}             # from the dialog: sizes and colours


func setup(p_view, ui) -> bool:
	view = p_view
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if ui == null:
		return false
	UiDialog._storage_now()   # the reads below are on the main thread: not beside the worker's
	_dialog = UiDialog.new(Game.storage, ui)
	_dialog.templates_by_hash = true
	_dialog.centre_by_left = true
	var g: Dictionary = UiDialog.ui_globals(Game.storage)
	_log_stays = float(g.get("flChatMessageTimeUntilFade", _log_stays))
	_log_fades = float(g.get("flChatMessageFadeDuration", _log_fades))
	var built: Control = _dialog.build(PANEL)
	var src_name := _first(built, "subtitle_speakername") as Label
	var src_text := _first(built, "subtitle_speakertext") as Label
	var src_ribbon := _first(built, "subtitle_ribbon")
	var src_deco := _first(built, "decoration")
	if src_name == null or src_text == null or src_ribbon == null:
		built.free()
		return false
	var rs: Dictionary = src_ribbon.get_meta("ui_style")
	var ns: Dictionary = src_name.get_meta("ui_style")
	var ts: Dictionary = src_text.get_meta("ui_style")
	_style = {"width": float(rs.num.get("nWidth", 1300)), "bottom": 240.0, "gap": float(rs.num.get("nStackSpacing", 7)),
		"name_h": float(ns.num.get("nHeight", 40)), "caps": int(ns.num.get("bTextAllCaps", 1)) != 0,
		"max_w": float(ts.num.get("nMaxWidth", 900)), "pad_x": float(ts.num.get("flTextPaddingL", 30)),
		"pad_y": float(ts.num.get("flTextPaddingT", 5))}
	# the instance's own place: nBottom of the ribbon as the dialog's root places it
	for n in built.find_children("subtitle_ribbon", "Control", true, false):
		_style.bottom = UiDialog.DESIGN.y - ((n as Control).position.y + (n as Control).size.y)
	_box = Control.new()
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.visible = false
	add_child(_box)
	_backing = ColorRect.new()
	_backing.color = Color(0, 0, 0, Rules.num("talks.panel_backing_alpha", 0.62))
	_backing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_child(_backing)
	_ornament = TextureRect.new()
	_ornament.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if src_deco != null:
		for t in src_deco.get_children():
			if t is TextureRect:
				_ornament.texture = (t as TextureRect).texture
				_ornament.size = (src_deco as Control).size
	_box.add_child(_ornament)
	_name = _copy_label(src_name)
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_name.add_theme_font_size_override("font_size", NAME_SIZE)
	_name.add_theme_color_override("font_color", ns.colors.get("rgbaForeground", Color(0.64, 0.58, 0.48)))
	_box.add_child(_name)
	_text = _copy_label(src_text)
	_text.add_theme_font_size_override("font_size", TEXT_SIZE)
	_text.add_theme_color_override("font_color", ts.colors.get("rgbaForeground", Color(0.82, 0.81, 0.79)))
	_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_box.add_child(_text)
	built.free()
	var says := String(Game.storage.text(GENERAL_TEXTS, "ConversationLineSays"))
	if says != "":
		_says = says
	# the bubble
	_bubble = PanelContainer.new()
	_bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bubble.visible = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.03, 0.03, 0.82)
	sb.border_color = Color(0.45, 0.43, 0.4)
	sb.set_border_width_all(2)
	sb.set_content_margin_all(12)
	_bubble.add_theme_stylebox_override("panel", sb)
	_bubble_text = _copy_label(_text)
	_bubble_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bubble_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bubble_text.custom_minimum_size = Vector2(BUBBLE_WIDTH, 0)
	_bubble_text.add_theme_font_size_override("font_size", BUBBLE_TEXT_SIZE)
	_bubble.add_child(_bubble_text)
	add_child(_bubble)
	# the log
	_log = VBoxContainer.new()
	_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_log.add_theme_constant_override("separation", 2)
	add_child(_log)
	resized.connect(_place)
	_place()
	return true


func _first(root: Node, n: String) -> Control:
	var found := root.find_children(n, "Control", true, false)
	return found[0] as Control if not found.is_empty() else null


func _copy_label(src: Label) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for k in ["font"]:
		if src.has_theme_font_override(k):
			l.add_theme_font_override(k, src.get_theme_font(k))
	if src.has_theme_font_size_override("font_size"):
		l.add_theme_font_size_override("font_size", src.get_theme_font_size("font_size"))
	for k in ["font_color", "font_outline_color", "font_shadow_color"]:
		if src.has_theme_color_override(k):
			l.add_theme_color_override(k, src.get_theme_color(k))
	return l


func _k() -> float:
	return size.y / UiDialog.DESIGN.y if size.y > 0.0 else 1.0


# OURS (rule "talks.beside_window"): while a window stands at the right (the character's: a node of the group
# "side_windows" with free_left()), the panel is centred in what it leaves free, and is no wider. The
# dialog's record gives one place only, the screen's middle, and nothing about open windows.
var _free := -1.0                    # what is free now, in pixels; -1: not asked yet
func _free_now() -> float:
	var out := size.x
	if is_inside_tree() and Rules.flag("talks.beside_window", true):
		for n in get_tree().get_nodes_in_group("side_windows"):
			if n.has_method("free_left"):
				out = minf(out, float(n.free_left()))
	return out if out > 0.0 else size.x


# The panel's rows in the dialog's units, scaled as every dialog (1200 rows to the screen's height).
func _place() -> void:
	if _box == null:
		return
	var k := _k()
	_box.scale = Vector2(k, k)
	_free = _free_now()
	var area := Vector2(_free / k, UiDialog.DESIGN.y)
	var w: float = minf(_style.width, area.x)
	var text_w: float = minf(_style.max_w, w)
	_text.size = Vector2(text_w - 2.0 * float(_style.pad_x), 0)
	_text.custom_minimum_size = Vector2(_text.size.x, 0)
	var text_h := _text.get_minimum_size().y
	var h: float = _ornament.size.y + float(_style.gap) + float(_style.name_h) + float(_style.gap) + text_h + 2.0 * float(_style.pad_y)
	# the ribbon's bottom stands where the dialog has it; a long line grows it upwards
	_box.position = Vector2((area.x - w) * 0.5, area.y - float(_style.bottom) - maxf(h, 156.0)) * k
	_box.size = Vector2(w, h)
	_ornament.position = Vector2((w - _ornament.size.x) * 0.5, 0)
	_name.position = Vector2(0, _ornament.size.y + float(_style.gap))
	_name.size = Vector2(w, float(_style.name_h))
	var ty: float = _name.position.y + float(_style.name_h) + float(_style.gap)
	_text.position = Vector2((w - _text.size.x) * 0.5, ty + float(_style.pad_y))
	_text.size.y = text_h
	var back_w := minf(text_w + 400.0, area.x)
	_backing.position = Vector2((w - back_w) * 0.5, _name.position.y - 4.0)
	_backing.size = Vector2(back_w, float(_style.name_h) + float(_style.gap) + text_h + 2.0 * float(_style.pad_y) + 8.0)
	_place_log()


# The log grows upwards from LOG_BOTTOM of the screen's height (ours: over the life globe).
var LOG_BOTTOM: float:
	get: return Rules.num("talks.log_bottom", 0.74)
var LOG_WIDTH: float:
	get: return Rules.num("talks.log_width", 0.3)
func _place_log() -> void:
	var w := size.x * LOG_WIDTH
	for e in _log.get_children():
		(e as Control).custom_minimum_size = Vector2(w, 0)
	_log.size = Vector2(w, 0)
	_log.position = Vector2(22.0 * _k(), size.y * LOG_BOTTOM - _log.size.y)


# The talks a person offers, to pick one from (quest_runner.gd `choices`: sent when a person has
# more than one on offer; with one it starts at once). `labels`: per talk {text, quest, heard}
# (text: the conversation's MenuLabel), or a plain text.
# Ours altogether (the game's list is not built from its dialog yet): a column of buttons over the
# bottom bar, the quest's talks first as quest_runner.gd orders them and marked QUEST_MARK in the
# quest's colour, a talk already had greyed, the last button leaves; the texts' lengths.
# Rules "talks.list_*".
var QUEST_MARK: String:
	get: return Rules.text("talks.list_quest_mark", "◆ ")
var QUEST_COLOR: Color:
	get: return Color.html(Rules.text("talks.list_quest_color", "f2c759"))
var HEARD_COLOR: Color:
	get: return Color.html(Rules.text("talks.list_heard_color", "999999"))
var LIST_TEXT_MOST: int:
	get: return Rules.whole("talks.list_text_most", 70)
var _choice: VBoxContainer = null
func choose(who: String, labels: Array, picked: Callable) -> void:
	if _choice != null and is_instance_valid(_choice):
		_choice.queue_free()
	_choice = null
	if labels.is_empty():   # the list is taken back (quest_runner.gd: the hero left the person)
		return
	_choice = VBoxContainer.new()
	add_child(_choice)
	var mine := _choice
	var head := Label.new()
	head.text = GameText.plain(who).to_upper()
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_choice.add_child(head)
	for i in labels.size() + 1:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		if i >= labels.size():
			b.text = "✕"
		elif labels[i] is Dictionary:
			var e: Dictionary = labels[i]
			b.text = (QUEST_MARK if e.get("quest", false) else "") + GameText.plain(String(e.get("text", ""))).left(LIST_TEXT_MOST)
			if e.get("quest", false):
				b.add_theme_color_override("font_color", QUEST_COLOR)
			elif e.get("heard", false):
				b.add_theme_color_override("font_color", HEARD_COLOR)
		else:
			b.text = GameText.plain(String(labels[i])).left(LIST_TEXT_MOST)
		b.pressed.connect(func():
			if is_instance_valid(mine):
				mine.queue_free()
			if _choice == mine:
				_choice = null
			if i < labels.size():
				picked.call(i))
		_choice.add_child(b)
	_choice.reset_size()
	_choice.position = Vector2((size.x - _choice.size.x) * 0.5, maxf(8.0, size.y * Rules.num("talks.list_bottom", 0.62) - _choice.size.y))   # (a long list: its head stays on the screen)


# The picture to black and back (quest_runner.gd `fade`: a conversation's bFadeAtStart / bFadeAtEnd).
var _black: ColorRect = null
func fade(out_seconds: float, hold: float, back_seconds: float) -> void:
	if _black == null:
		_black = ColorRect.new()
		_black.color = Color(0, 0, 0, 0)
		_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(_black)
		move_child(_black, 0)   # under the panel, the bubble and the log: the words stay readable
	var tw := create_tween()
	tw.tween_property(_black, "color:a", 1.0, out_seconds)
	tw.tween_interval(hold)
	tw.tween_property(_black, "color:a", 0.0, back_seconds)


# The hero stands while he chooses (hero.gd evade_wanted): the pad and the evade's key are the list's.
func is_open() -> bool:
	return choice_open()


func choice_open() -> bool:
	return _choice != null and is_instance_valid(_choice)


# The log's lines, oldest first, and their return: a world loaded anew builds this screen anew
# (prologue.gd), and the log goes on in it (ours: the game's chat log is the server's).
func log_texts() -> Array:
	var out := []
	if _log != null:
		for e in _log.get_children():
			out.append((e as Label).text)
	return out


func restore_log(lines: Array) -> void:
	for t in lines:
		_log_line(String(t))


func _log_line(text: String) -> void:
	_log_age = 0.0
	var entry := Label.new()
	entry.mouse_filter = Control.MOUSE_FILTER_IGNORE
	entry.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	entry.add_theme_color_override("font_color", LOG_COLOR)
	entry.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	entry.add_theme_constant_override("outline_size", 4)
	entry.add_theme_font_size_override("font_size", maxi(12, int(LOG_TEXT_SIZE * _k())))
	entry.text = text
	_log.add_child(entry)
	while _log.get_child_count() > LOG_LINES:
		var old := _log.get_child(0)
		_log.remove_child(old)
		old.queue_free()


# A line: `kind` its conversation's eConvType, `who` the shown name ("" for none), `at` the speaker
# (Node3D or a scene-space Vector3, or null). An empty text ends the conversation.
func say(kind: int, who: String, text: String, at = null) -> void:
	if text == "":
		panel_open = false
		_box.visible = false
		_bubble_left = BUBBLE_STAYS if _bubble.visible else 0.0
		return
	who = GameText.plain(who)
	text = GameText.plain(text)
	_log_line(GameText.plain(_says, {"values": {"s1": who, "s2": text}}) if who != "" else text)
	if kind in Talks.PANEL_KINDS:
		panel_open = true
		_bubble.visible = false
		_name.text = who.to_upper() if _style.caps else who
		_text.text = text
		_box.visible = true
		_place()
	else:
		# the bubble scales with the screen as every dialog does, and is no wider than its line
		var k := _k()
		var fs := maxi(10, int(BUBBLE_TEXT_SIZE * k))
		_bubble_text.add_theme_font_size_override("font_size", fs)
		var line_w := _bubble_text.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		_bubble_text.custom_minimum_size = Vector2(minf(BUBBLE_WIDTH * k, ceilf(line_w) + 2.0), 0)
		_bubble_text.text = text
		_bubble_at = at
		_bubble_left = INF
		_bubble.visible = true
		_bubble.reset_size()


func _process(dt: float) -> void:
	if _log != null:
		# the log goes when nothing new has been said for GlobalUIData.flChatMessageTimeUntilFade (20 s), in
		# flChatMessageFadeDuration (2 s), and comes back whole with the next line. HYPOTHESIS: the talk's log is the chat's
		_log_age += dt
		var stays := _log_stays
		_log.modulate.a = 1.0 if stays <= 0.0 else clampf(1.0 - (_log_age - stays) / maxf(_log_fades, 0.01), 0.0, 1.0)
		_log.visible = not panel_open and not log_covered and _log.modulate.a > 0.0
		_place_log()
	# OURS (rule "talks.hide_under_window"; the windows' records give no layer): while a screen
	# is open (log_covered) the bubble and the line's panel are not drawn; they go on underneath
	var shown := 0.0 if log_covered and Rules.flag("talks.hide_under_window", true) else 1.0
	if _bubble != null:
		_bubble.modulate.a = shown
	if _box != null:
		_box.modulate.a = shown
		if _box.visible and not is_equal_approx(_free, _free_now()):
			_place()                 # a window was opened or shut under the line
	if _bubble == null or not _bubble.visible:
		return
	if _bubble_left != INF:
		_bubble_left -= dt
		if _bubble_left <= 0.0:
			_bubble.visible = false
			return
	var p = null
	if typeof(_bubble_at) == TYPE_OBJECT and is_instance_valid(_bubble_at) and _bubble_at is Node3D:
		p = (_bubble_at as Node3D).position
	elif _bubble_at is Vector3:
		p = _bubble_at
	var cam = view.camera if view != null else null
	if p == null or not (cam is Camera3D) or view.get("world") == null:
		_bubble.position = Vector2((size.x - _bubble.size.x) * 0.5, size.y * Rules.num("talks.bubble_top_unplaced", 0.18))
		return
	var w: Vector3 = (view.world as Node3D).global_transform * ((p as Vector3) + Vector3(0, 0, BUBBLE_RISE))
	if (cam as Camera3D).is_position_behind(w):
		return
	var s := (cam as Camera3D).unproject_position(w)
	_bubble.position = Vector2(clampf(s.x - _bubble.size.x * 0.5, 8.0, size.x - _bubble.size.x - 8.0), maxf(8.0, s.y - _bubble.size.y - BUBBLE_GAP * _k()))
