extends GLTFDocumentExtension
# A model's pictures that the exporter left as the game's files hold them (model_export.cpp:
# an image of type "image/x-sablewood-blocks"): made into a picture of blocks the graphics card
# reads as it is, instead of a PNG unpacked to RGBA8. Registered once by Game for every
# GLTFDocument of the program. With rule memory.texture_blocks off the blocks are unpacked here.
#
# The bytes: "SWBC", the kind (1, 2, 3, 5, 7 for BC1, BC2, BC3, BC5, BC7), three zero bytes, width
# and height (u32 little-endian), then the blocks of the one level.

const Rules = preload("res://viewer/rules.gd")
const MIME := "image/x-sablewood-blocks"
const FORMATS := {1: Image.FORMAT_DXT1, 2: Image.FORMAT_DXT3, 3: Image.FORMAT_DXT5, 5: Image.FORMAT_RGTC_RG, 7: Image.FORMAT_BPTC_RGBA}


func _parse_image_data(_state: GLTFState, image_data: PackedByteArray, mime_type: String, ret_image: Image) -> Error:
	if mime_type != MIME:
		return OK
	if image_data.size() < 16 or image_data.slice(0, 4).get_string_from_ascii() != "SWBC" or not FORMATS.has(image_data[4]):
		return ERR_FILE_CORRUPT
	var w := image_data.decode_u32(8)
	var h := image_data.decode_u32(12)
	ret_image.set_data(w, h, false, FORMATS[image_data[4]], image_data.slice(16))
	if not Rules.flag("memory.texture_blocks", true):
		ret_image.decompress()
	return OK
