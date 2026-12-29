extends Node
# The ground decals' pictures: as large as the metres they cover ask for (decals.gd _side), made again when a chunk brings
# the same material on a larger box, and not otherwise. The pictures are made up.
# godot --headless --path . res://viewer/checks/check_decals.tscn
const Decals = preload("res://viewer/decals.gd")
var bad := 0


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


func _marker(id: int, side: float) -> Dictionary:
	return {"group": Decals.MATERIAL_GROUP, "sno": id, "scale": Vector3(side, side * 0.5, 1.0) / Decals.BOX, "position": Vector3.ZERO}


func _ready() -> void:
	Decals.PX_PER_M = 64.0
	Decals.TEX_MAX = 512
	# red in the whole picture, and in its smaller levels blue: which level is taken can be told
	var img := Image.create(512, 256, false, Image.FORMAT_RGBA8)
	img.fill(Color.RED)
	img.generate_mipmaps()
	var data := img.get_data()
	for k in range(img.get_mipmap_offset(2), img.get_mipmap_offset(3), 4):
		data[k] = 0
		data[k + 2] = 255
	img = Image.create_from_data(512, 256, true, Image.FORMAT_RGBA8, data)
	var small: Image = Decals._smaller(img, 128)
	_say(small.get_size() == Vector2i(128, 64) and small.has_mipmaps() and small.get_pixel(5, 5) == Color.BLUE, "a smaller picture is the file's own smaller level (%s)" % small.get_size())
	_say(is_same(Decals._smaller(img, 512), img), "one small enough stays as it is")
	img.compress(Image.COMPRESS_S3TC)
	if img.is_compressed():
		_say(Decals._smaller(img, 64).get_size() == Vector2i(64, 32), "the same of a picture in blocks")

	var pictures := {7: {"albedo": img, "normal": null}, 8: {}}
	var made := {}
	var near := {"markers": [_marker(7, 1.5), _marker(7, 0.5), _marker(8, 4.0)]}
	_say(Decals.has(near, 8, pictures, made), "a material without pictures is not read again")
	_say(not Decals.has(near, 7, pictures, made), "one without its textures is")
	Decals.textures(near, pictures, made)
	_say(made.has(7) and (made[7][0] as Texture2D).get_width() == 128, "1.5 m at 64 pixels a metre: 128 pixels")
	_say(Decals.has(near, 7, pictures, made), "it is there now")
	_say(Decals.has({"markers": [_marker(7, 0.4)]}, 7, pictures, made), "and enough for a smaller box")
	var large := {"markers": [_marker(7, 5.0)]}
	_say(not Decals.has(large, 7, pictures, made), "for a larger one it is read again")
	pictures[7] = {"albedo": img, "normal": null}
	var before: Texture2D = made[7][0]
	Decals.textures(large, pictures, made)
	_say((made[7][0] as Texture2D).get_width() == 512 and before.get_width() == 128, "and made larger; what stands keeps its own")
	var holder := Node3D.new()
	_say(Decals.build(holder, near, pictures, made) == 2 and (holder.get_child(0) as Decal).texture_albedo == made[7][0], "the nodes stand")
	holder.free()
	Decals.PX_PER_M = 0.0
	_say(Decals._side(near, 7) == 512, "0 pixels a metre: as the files have them")
	print("check_decals: %d failed" % bad)
	get_tree().quit(1 if bad > 0 else 0)
