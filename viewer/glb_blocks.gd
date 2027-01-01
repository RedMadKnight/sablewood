extends GLTFDocumentExtension
# A model's pictures that the exporter left as the game's files hold them (model_export.cpp:
# an image of type "image/x-sablewood-blocks"): made into a picture of blocks the graphics card
# reads as it is, instead of a PNG unpacked to RGBA8. Registered once by Game for every
# GLTFDocument of the program. With rule memory.texture_blocks off the blocks are unpacked here.
#
# The bytes: "SWBC", the kind (1, 2, 3, 4, 5, 7 for BC1, BC2, BC3, BC4, BC5, BC7), 1 when the smaller levels
# follow, two zero bytes, width and height (u32 little-endian), then the blocks.
#
# A map of one channel (BC4: ambient occlusion, roughness, metalness) always keeps its smaller levels: without them
# it flickers from afar. The others keep theirs by the rule memory.model_mips (a third more memory).

const Rules = preload("res://viewer/rules.gd")
const DayGlow = preload("res://viewer/day_glow.gd")
const LaidOver = preload("res://viewer/laid_over.gd")
const MIME := "image/x-sablewood-blocks"
const FORMATS := {1: Image.FORMAT_DXT1, 2: Image.FORMAT_DXT3, 3: Image.FORMAT_DXT5, 4: Image.FORMAT_RGTC_R, 5: Image.FORMAT_RGTC_RG, 7: Image.FORMAT_BPTC_RGBA}


func _parse_image_data(_state: GLTFState, image_data: PackedByteArray, mime_type: String, ret_image: Image) -> Error:
	if mime_type != MIME:
		return OK
	if image_data.size() < 16 or image_data.slice(0, 4).get_string_from_ascii() != "SWBC" or not FORMATS.has(image_data[4]):
		return ERR_FILE_CORRUPT
	var w := image_data.decode_u32(8)
	var h := image_data.decode_u32(12)
	var kind := image_data[4]
	var levels := image_data[5] == 1
	var data := image_data.slice(16)
	if levels and kind != 4 and not Rules.flag("memory.model_mips", false):
		levels = false
		data = data.slice(0, ((w + 3) / 4) * ((h + 3) / 4) * (8 if kind == 1 else 16))
	ret_image.set_data(w, h, levels, FORMATS[kind], data)
	if not Rules.flag("memory.texture_blocks", true):
		ret_image.decompress()
	return OK


# Roughness and metalness as pictures of their own (model_export.cpp: a material's extras "sw_maps").
func _import_post_parse(state: GLTFState) -> Error:
	var materials: Array = state.get_materials()
	var textures: Array = state.get_textures()
	var images: Array = state.get_images()
	var all: Array = state.get_json().get("materials", [])
	var faded := {}   # the materials of the surfaces with colours at their vertices
	for mesh in state.get_json().get("meshes", []):
		for part in mesh.get("primitives", []):
			if (part.get("attributes", {}) as Dictionary).has("COLOR_0"):
				faded[int(part.get("material", -1))] = true
	for i in mini(all.size(), materials.size()):
		var maps = (all[i].get("extras", {}) as Dictionary).get("sw_maps") if all[i].get("extras") is Dictionary else null
		var m := materials[i] as BaseMaterial3D
		# a road's sheet fades out where it goes into the ground (docs/07 A9p)
		if m != null and all[i].get("extras") is Dictionary and float(all[i].extras.get("sw_soft", 0.0)) > 0.0:
			m.proximity_fade_enabled = true
			m.proximity_fade_distance = float(all[i].extras.sw_soft)
		# how much of a see-through surface shows at each vertex (docs/07 A9q; the engine leaves this off by itself)
		if m != null and faded.has(i):
			m.vertex_color_use_as_albedo = Rules.flag("effects.vertex_fade", true)
		# a fog shows its record's share of its picture (docs/07 A9q, HYPOTHESIS)
		if m != null and all[i].get("extras") is Dictionary and all[i].extras.has("sw_alpha") and Rules.flag("effects.fog_alpha", true):
			m.albedo_color.a *= float(all[i].extras.sw_alpha)
		# a light that goes by the time of day (docs/07 A9w)
		if m != null and all[i].get("extras") is Dictionary and all[i].extras.get("sw_day") is Array:
			DayGlow.add(m, all[i].extras.sw_day)
		# a gem or a liquid with the light behind it (docs/07 A9ad, HYPOTHESIS)
		if m != null and all[i].get("extras") is Dictionary and all[i].extras.get("sw_behind") is Array:
			var b: Array = all[i].extras.sw_behind
			m.backlight_enabled = true
			m.backlight = Color(b[0], b[1], b[2]).linear_to_srgb()
		# another material laid over it, for the time a look with it is put on (docs/07 A7d; laid_over.gd)
		if m != null and all[i].get("extras") is Dictionary and all[i].extras.get("sw_over") is Dictionary:
			var o: Dictionary = (all[i].extras.sw_over as Dictionary).duplicate()
			for k in ["mask", "noise"]:
				if o.has(k):
					o[k + "_tex"] = images[(textures[int(o[k])] as GLTFTexture).src_image]
			m.set_meta(LaidOver.META, o)
		if not maps is Dictionary or m == null:
			continue
		if maps.has("rough"):
			m.roughness_texture = images[(textures[int(maps.rough)] as GLTFTexture).src_image]
			m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		if maps.has("metal"):
			m.metallic_texture = images[(textures[int(maps.metal)] as GLTFTexture).src_image]
			m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	return OK
