# A headless count for viewer/items.gd: of the items whose picture is the record's own handle
# (items.FIELD_IMAGE_HANDLE, no picture in tInvImages), how many get a frame of a texture sheet
# from icon_for.
#   godot --headless --path . --script res://viewer/items_check_icons.gd -- <game> <defs>
# Prints "items_check_icons: N with the handle, M framed" and up to twenty that are not.
extends SceneTree


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var s := SwStorage.new()
	if a.size() < 2 or not s.open(a[0]) or not s.load_definitions(a[1]):
		print("items_check_icons: <game> <defs>; ", s.get_error())
		quit(1)
		return
	var items = load("res://viewer/items.gd").new(s)
	var cls := int(s.toc_entries(items.GROUP_CLASSES)[0].id)
	var with := 0
	var framed := 0
	var other := 0
	var missing: Array = []
	var textures := {}
	for en in s.toc_entries(items.GROUP_ITEMS):
		var txt: String = s.record_json(int(en.id))
		var j = JSON.parse_string(txt) if txt != "" else null
		if not (j is Dictionary):
			continue
		var h := int(j.get(items.FIELD_IMAGE_HANDLE, 0))
		if h == 0:
			continue
		with += 1
		var ic: Dictionary = items.icon_for(int(en.id), cls)
		if int(ic.get("handle", 0)) != h:
			other += 1
		if ic.has("texture"):
			framed += 1
			textures[int(ic.texture)] = int(textures.get(int(ic.texture), 0)) + 1
		elif missing.size() < 20:
			missing.append("%s %08x" % [String(s.sno_info(int(en.id)).get("name", str(en.id))), h & 0xFFFFFFFF])
	print("items_check_icons: %d with the handle, %d framed, %d took another handle, %d textures" % [with, framed, other, textures.size()])
	for m in missing:
		print("  no frame: ", m)
	quit(0 if with > 0 else 1)
