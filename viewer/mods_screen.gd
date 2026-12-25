extends Control
const Mods = preload("res://viewer/mods.gd")
# The mods there are (mods.gd): on or off, and their order. Kept at once in user://mods/order.json;
# the game's files are opened with them at the next start.
#   --mods-shot=<png>: a picture of the screen and quit (a check)

var _list: VBoxContainer
var _note: Label
var _mods := []       # Mods.all(), in the order shown


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.13, 0.13, 0.15)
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
	title.text = "Mody"
	title.add_theme_font_size_override("font_size", 28)
	top.add_child(title)
	_button(top, "Otwórz folder modów", func():
		DirAccess.make_dir_recursive_absolute(Mods.DIR)
		OS.shell_open(ProjectSettings.globalize_path(Mods.DIR)))
	_button(top, "Odśwież", _read)
	_button(top, "Wróć", func(): get_tree().change_scene_to_file("res://viewer/menu.tscn"))
	_note = Label.new()
	_note.modulate = Color(1, 1, 1, 0.6)
	box.add_child(_note)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)
	_read()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mods-shot="):
			await get_tree().create_timer(1.0).timeout
			get_viewport().get_texture().get_image().save_png(arg.trim_prefix("--mods-shot="))
			get_tree().quit()


func _button(to: Control, text: String, press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(press)
	to.add_child(b)
	return b


func _read() -> void:
	_mods = Mods.all()
	_fill()


func _fill() -> void:
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	for i in _mods.size():
		var m: Dictionary = _mods[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		_list.add_child(row)
		var on := _button(row, "", func():
			m.on = not m.on
			_keep()
			_fill())
		on.text = "włączony" if m.on else "wyłączony"
		on.custom_minimum_size.x = 120
		on.modulate = Color(0.6, 1.0, 0.6) if m.on else Color(1, 1, 1, 0.7)
		var name_of := Label.new()
		name_of.text = ("%s %s" % [m.name, m.version]).strip_edges()
		name_of.custom_minimum_size.x = 260
		row.add_child(name_of)
		_button(row, "▲", _move.bind(i, -1)).disabled = i == 0
		_button(row, "▼", _move.bind(i, 1)).disabled = i == _mods.size() - 1
		var text := Label.new()
		text.text = m.text + ("  (dla gry %s)" % m.game if m.game != "" else "")
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(text)
	_say()


func _move(i: int, by: int) -> void:
	var m = _mods[i]
	_mods.remove_at(i)
	_mods.insert(i + by, m)
	_keep()
	_fill()


func _chosen() -> Array:
	return _mods.filter(func(m): return m.on).map(func(m): return m.folder)


func _keep() -> void:
	if not Mods.keep(_chosen()):
		_note.text = "Nie udało się zapisać wyboru."
		return
	_say()


func _say() -> void:
	if _mods.is_empty():
		_note.text = "Nie ma żadnego moda. Mod to folder w folderze modów (docs/13_mods.md)."
	elif _chosen() != Mods.on():
		_note.text = "Zapisane. Zmiana zadziała po ponownym uruchomieniu gry; pierwsze wczytanie potrwa dłużej."
	else:
		_note.text = "Mody są nakładane od góry do dołu: gdy dwa zmieniają to samo, działa niższy."
