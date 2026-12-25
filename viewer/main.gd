# Storage browser (milestone S0): open a game folder, list paths, look at CoreTOC groups and SNOs.
# The folder comes from the command line (-- --game=<dir>), the SW_GAME_DIR variable or the field.
extends Control

var storage = null
@onready var dir_edit: LineEdit = $V/Top/Dir
@onready var prefix_edit: LineEdit = $V/Top/Prefix
@onready var status: Label = $V/Status
@onready var paths: ItemList = $V/H/Paths
@onready var details: TextEdit = $V/H/Details


func _ready() -> void:
	$V/Top/Open.pressed.connect(_open)
	$V/Top/List.pressed.connect(_list)
	$V/Top/Toc.pressed.connect(_toc)
	$V/Top/Models.pressed.connect(func(): get_tree().change_scene_to_file("res://viewer/models.tscn"))
	$V/Top/Scenes.pressed.connect(func(): get_tree().change_scene_to_file("res://viewer/scenes.tscn"))
	paths.item_selected.connect(_selected)
	if not ClassDB.class_exists("SwStorage"):
		status.text = "The native module is not built: run setup.ps1 (or build native/ with CMake)."
		return
	storage = ClassDB.instantiate("SwStorage")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--game="):
			dir_edit.text = a.trim_prefix("--game=")
	if dir_edit.text == "" and OS.has_environment("SW_GAME_DIR"):
		dir_edit.text = OS.get_environment("SW_GAME_DIR")
	if dir_edit.text != "":
		_open()


func _open() -> void:
	if storage == null:
		return
	if not storage.open(dir_edit.text):
		status.text = "Cannot open: " + storage.get_error()
		return
	var info: Dictionary = storage.info()
	status.text = "Build %s, %d files, %d index entries, %d nested manifests" % [
		info.get("Version", "?"), info.get("files", 0), info.get("index_entries", 0), info.get("nested_manifests", 0)]
	_list()


func _list() -> void:
	if storage == null or not storage.is_open():
		return
	paths.clear()
	for p in storage.list(prefix_edit.text, 5000):
		paths.add_item(p)


func _toc() -> void:
	if storage == null or not storage.is_open():
		return
	var groups: Dictionary = storage.toc_groups()
	var text := "CoreTOC groups (group: entries)\n"
	for g in groups.keys():
		text += "%s: %s\n" % [g, groups[g]]
	if groups.is_empty():
		text += storage.get_error()
	details.text = text


func _selected(index: int) -> void:
	var path := paths.get_item_text(index)
	var bytes: PackedByteArray = storage.read(path)
	var text := "%s\n%d bytes\n" % [path, bytes.size()]
	if bytes.is_empty() and storage.get_error() != "":
		text += storage.get_error() + "\n"
	var parts := path.split("/")
	if parts.size() == 3 and parts[0] == "base" and parts[2].is_valid_int():
		text += "SNO: %s\n" % storage.sno_info(int(parts[2]))
	text += "\n" + _hexdump(bytes, 512)
	details.text = text


func _hexdump(b: PackedByteArray, limit: int) -> String:
	var out := ""
	var n := mini(b.size(), limit)
	for row in range(0, n, 16):
		var hex := ""
		var asc := ""
		for i in range(row, mini(row + 16, n)):
			hex += "%02x " % b[i]
			asc += char(b[i]) if b[i] >= 32 and b[i] < 127 else "."
		out += "%06x  %-48s %s\n" % [row, hex, asc]
	return out
