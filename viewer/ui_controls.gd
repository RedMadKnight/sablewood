extends VBoxContainer
# The options' page of the bindings (controls.gd): the keys in two columns, or the pad's buttons.
#
#   var page := UiControls.new()
#   page.setup(storage)          # SwStorage, for the names; null: the actions' own names
#   page.closed.connect(...)
#
# A click on a binding waits for the next key or button: Escape gives up, Delete takes the binding
# away. The page is left with its button, Escape, or the pad's button2.
# FROM THE GAME: the words (string list 4117 GameOptions). OURS: how the page is laid out.

const Controls = preload("res://viewer/controls.gd")
const GameText = preload("res://viewer/game_text.gd")

signal closed

var pad_page := false
var waiting := []              # [action, column] while a key is awaited
var _storage
var _rows: VBoxContainer
var _note: Label
var _buttons := {}             # "action.column" -> Button


func setup(storage) -> void:
	_storage = storage
	add_to_group("binding")      # pad_windows.gd leaves the pad to it while it waits
	add_theme_constant_override("separation", 10)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 12)
	for t in [["KeyBindingsTab", "Skróty klawiszowe", false], ["ControllerTab", "Kontroler", true]]:
		var b := _button(word(t[0], t[1]))
		b.pressed.connect(func(): show_page(t[2]))
		tabs.add_child(b)
	add_child(tabs)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(940, 460)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_rows)
	add_child(scroll)
	_note = _label("", 18)
	_note.custom_minimum_size.y = 28
	add_child(_note)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 12)
	var first := _button(word("DefaultsButton", "Przywróć domyślne"))
	first.pressed.connect(func():
		Controls.reset(pad_page)
		show_page(pad_page))
	foot.add_child(first)
	var back := _button("Wróć")
	back.pressed.connect(func(): closed.emit())
	foot.add_child(back)
	add_child(foot)
	show_page(false)


## A word of the game's options; `other` when the files are not open.
func word(label: String, other: String) -> String:
	var t := String(_storage.text(Controls.TEXTS, label)) if _storage != null else ""
	return GameText.plain(t) if t != "" else other


func action_name(action: String) -> String:
	return word(String(Controls.ACTIONS[action][1]), action)


func show_page(pad: bool) -> void:
	pad_page = pad
	waiting = []
	_buttons.clear()
	_note.text = ""
	for c in _rows.get_children():
		_rows.remove_child(c)
		c.queue_free()
	for g in Controls.GROUPS:
		_rows.add_child(_label(word(g[1], g[0]), 24))
		for a in Controls.ACTIONS:
			if Controls.ACTIONS[a][0] != g[0] or (pad and String(a).begins_with("move_")):
				continue
			var row := HBoxContainer.new()
			var l := _label(action_name(a), 20)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(l)
			for c in (["pad"] if pad else ["key", "key2"]):
				var b := _button(shown(Controls.binding(a, c)))
				b.custom_minimum_size.x = 230
				b.pressed.connect(_wait_for.bind(a, c))
				row.add_child(b)
				_buttons["%s.%s" % [a, c]] = b
			_rows.add_child(row)
	if pad:
		var swap := CheckBox.new()
		swap.text = word("ControllerSwapSticksTitle", "Zamień lewy i prawy drążek")
		swap.tooltip_text = word("ControllerSwapSticksTooltip", "")
		swap.button_pressed = Controls.swap_sticks
		swap.toggled.connect(func(on): Controls.set_swap_sticks(on))
		_rows.add_child(swap)


## How a binding is written: the pad's buttons as on an Xbox pad, the mouse's in words.
static func shown(text: String) -> String:
	const NAMES := {"": "–", "button1": "A", "button2": "B", "button3": "X", "button4": "Y", "l1": "LB", "r1": "RB", "l2": "LT", "r2": "RT",
		"l3": "L3", "r3": "R3", "up": "Krzyżak: góra", "down": "Krzyżak: dół", "left": "Krzyżak: lewo", "right": "Krzyżak: prawo",
		"back": "Back", "start": "Start"}
	if NAMES.has(text):
		return NAMES[text]
	return text.replace("MOUSE1", "Lewy przycisk myszy").replace("MOUSE2", "Prawy przycisk myszy").replace("MOUSE3", "Środkowy przycisk myszy") \
		.replace("MOUSE4", "Mysz 4").replace("MOUSE5", "Mysz 5").replace("WHEELUP", "Kółko w górę").replace("WHEELDOWN", "Kółko w dół")


func is_waiting() -> bool:
	return not waiting.is_empty()


func _wait_for(action: String, column: String) -> void:
	if not waiting.is_empty():
		_fresh(waiting[0], waiting[1])
	waiting = [action, column]
	(_buttons["%s.%s" % [action, column]] as Button).text = "…"
	_note.text = "Naciśnij przycisk pada (Escape: anuluj, Delete: usuń)" if column == "pad" else "Naciśnij klawisz lub przycisk myszy (Escape: anuluj, Delete: usuń)"


func _fresh(action: String, column: String) -> void:
	var b := _buttons.get("%s.%s" % [action, column]) as Button
	if b != null:
		b.text = shown(Controls.binding(action, column))


## Before the buttons get it: the key awaited is taken here, and the page's way out.
func _input(e: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if waiting.is_empty():
		if (e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_ESCAPE) \
				or (e is InputEventJoypadButton and e.pressed and e.button_index == JOY_BUTTON_B):
			get_viewport().set_input_as_handled()
			closed.emit()
		return
	if e is InputEventMouseMotion:
		return
	var r := Controls.read(e)
	get_viewport().set_input_as_handled()
	if r.is_empty():
		return
	var action := String(waiting[0])
	var column := String(waiting[1])
	if r[0] == "key" and r[1] in ["Escape", "Delete"]:
		waiting = []
		if r[1] == "Delete":
			Controls.bind(action, column, "")
		_note.text = ""
		_fresh(action, column)
		return
	if (r[0] == "pad") != (column == "pad") or r[1] in Controls.FIXED_KEYS:
		return
	waiting = []
	var lost := Controls.bind(action, column, r[1])
	_note.text = word("HotkeyUnbound", "Usunięto przypisanie: {s1}").replace("{s1}", action_name(lost)) if lost != "" else ""
	for k in _buttons:
		_fresh(String(k).get_slice(".", 0), String(k).get_slice(".", 1))


func _label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color(0.92, 0.86, 0.78))
	return l


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", 18)
	return b
