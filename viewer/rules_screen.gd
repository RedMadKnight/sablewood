extends Control
const Rules = preload("res://viewer/rules.gd")
# DevTools: our own rules (rules.gd). Every rule by section, with its description, the project's
# value and a field to set the user's own; "Domyślna" takes the user's value away.

var _list: VBoxContainer
var _filter: LineEdit
var _note: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.07, 0.08)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 24)
	box.add_theme_constant_override("separation", 10)
	add_child(box)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	box.add_child(top)
	var title := Label.new()
	title.text = "Reguły własne"
	title.add_theme_font_size_override("font_size", 28)
	top.add_child(title)
	_filter = LineEdit.new()
	_filter.placeholder_text = "szukaj…"
	_filter.custom_minimum_size.x = 320
	_filter.text_changed.connect(func(_t): _fill())
	top.add_child(_filter)
	var all_back := Button.new()
	all_back.text = "Wszystkie domyślne"
	all_back.pressed.connect(func():
		Rules.reset_all()
		_fill())
	top.add_child(all_back)
	var back := Button.new()
	back.text = "Wróć"
	back.pressed.connect(func(): get_tree().change_scene_to_file("res://viewer/menu.tscn"))
	top.add_child(back)
	_note = Label.new()
	_note.text = "Wartości, których nie dają dane gry. Zmiana zapisuje się od razu (user://rules.json) i działa od następnego wczytania gry."
	_note.modulate = Color(1, 1, 1, 0.6)
	box.add_child(_note)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)
	_fill()
	# --rules-shot=<png>: a picture of the screen and quit (a check)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--rules-shot="):
			await get_tree().create_timer(1.0).timeout
			get_viewport().get_texture().get_image().save_png(arg.trim_prefix("--rules-shot="))
			get_tree().quit()


func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("ui_cancel"):
		get_tree().change_scene_to_file("res://viewer/menu.tscn")


func _fill() -> void:
	for c in _list.get_children():
		c.queue_free()
	var want := _filter.text.strip_edges().to_lower()
	var section := ""
	for r in Rules.all():
		var name := String(r.name)
		if want != "" and not name.to_lower().contains(want) and not String(r.text).to_lower().contains(want):
			continue
		var sec := name.get_slice(".", 0)
		if sec != section:
			section = sec
			var h := Label.new()
			h.text = sec
			h.add_theme_font_size_override("font_size", 20)
			h.add_theme_color_override("font_color", Color(0.85, 0.65, 0.3))
			_list.add_child(h)
		_list.add_child(_row(r))


func _row(r: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var name := Label.new()
	name.text = String(r.name).trim_prefix(String(r.name).get_slice(".", 0) + ".")
	name.custom_minimum_size.x = 260
	name.tooltip_text = String(r.name)
	row.add_child(name)
	var def = r.default
	var field: Control
	if def is bool:
		var cb := CheckBox.new()
		cb.button_pressed = bool(r.value)
		cb.toggled.connect(func(on): Rules.put(String(r.name), on))
		field = cb
	elif def is float or def is int:
		var sb := SpinBox.new()
		sb.min_value = float(r.min) if r.min != null else -1e9
		sb.max_value = float(r.max) if r.max != null else 1e9
		sb.step = float(r.step) if r.step != null else 0.001
		sb.allow_greater = r.max == null
		sb.allow_lesser = r.min == null
		sb.value = float(r.value)
		sb.custom_minimum_size.x = 150
		sb.value_changed.connect(func(v): Rules.put(String(r.name), v))
		field = sb
	else:
		var le := LineEdit.new()
		le.text = str(r.value)
		le.custom_minimum_size.x = 220
		le.text_submitted.connect(func(t): Rules.put(String(r.name), t))
		field = le
	row.add_child(field)
	var back := Button.new()
	back.text = "Domyślna (%s)" % str(def)
	back.disabled = not bool(r.own)
	back.pressed.connect(func():
		Rules.put(String(r.name), null)
		_fill())
	row.add_child(back)
	var text := Label.new()
	text.text = String(r.text) if String(r.text) != "" else "(bez opisu — dopisz w viewer/rules_default.json)"
	text.modulate = Color(1, 1, 1, 0.7 if String(r.text) != "" else 0.4)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text)
	return row
