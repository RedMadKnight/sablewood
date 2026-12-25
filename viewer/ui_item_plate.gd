extends RefCounted
## The plate behind an item's picture in a grid cell (the bag, a paper-doll slot, the stash, a
## vendor's shelf): the game's own grey plate with its rim, coloured by the item's quality.
##
## FROM THE GAME'S FILES
##   The plate is frame 0 of the texture 2DUI_InventoryGrid_sharedElements (2621472): a grey,
##   grained square of 278 x 278 with a darker rim, picture handle 3176627934. It is grey so
##   that one picture serves every quality: the colour is laid over it.
##   NOT FOUND in the records looked at (InventoryGrid 157080, StyleWindows, StyleButtons): which
##   control draws it, and the colour per quality used for it. The item button's record
##   (inventory_item, UIItemButtonStyle) names no plate at all, so the game draws it in code.
##
## OURS (each a rule in viewer/rules.gd, editable in DevTools)
##   - the colour laid over the plate is the quality's text colour (the caller's; the inventory
##     reads it from the game's named text colours), times `inventory.plate_light`: the plate's
##     grey is about half bright, so the colour is lifted to show as in the game's pictures;
##   - how much of the cell the rim keeps when the plate is stretched (`inventory.plate_rim`),
##     the plate's opacity (`inventory.plate_alpha`);
##   - the shade towards the cell's foot (`inventory.plate_shade`): the game's cells are a little
##     darker below (seen on its screens, not in a record). Drawn by our own small gradient.
##
## USE (no storage read after the first call; make that one where records may be read: at
## set-up or on the game's worker, never on the main thread while the worker is busy)
##   const ItemPlate = preload("res://viewer/ui_item_plate.gd")
##   ItemPlate.warm(dialog)                      # dialog: a UiDialog of ui_dialog.gd (has image())
##   ItemPlate.dress(cell.back, colour)          # cell.back: a Panel behind the item's picture
##   ItemPlate.clear(cell.back)                  # an empty cell

const Rules = preload("res://viewer/rules.gd")

const PLATE_IMAGE := 3176627934              # 2DUI_InventoryGrid_sharedElements (2621472), frame 0
const SHADE_NAME := "PlateShade"             # our node: the shade towards the foot

static var LIGHT: float = Rules.num("inventory.plate_light", 1.6)
static var RIM: float = Rules.num("inventory.plate_rim", 5.0)
static var ALPHA: float = Rules.num("inventory.plate_alpha", 1.0)
static var SHADE: float = Rules.num("inventory.plate_shade", 0.35)

static var _texture: Texture2D = null
static var _asked := false
static var _boxes := {}                      # colour as html -> StyleBoxTexture
static var _shade: GradientTexture2D = null


## Reads the plate's picture once. True when the game's files have it.
static func warm(dialog) -> bool:
	if not _asked and dialog != null:
		_asked = true
		_texture = dialog.image(PLATE_IMAGE)
	return _texture != null


## The plate in a quality's colour, as a look for a Panel. Null before warm() found the picture.
static func box(color: Color) -> StyleBox:
	if _texture == null:
		return null
	var key := color.to_html(false)
	if not _boxes.has(key):
		var sb := StyleBoxTexture.new()
		sb.texture = _texture
		sb.set_texture_margin_all(RIM)
		var lit := Color(minf(color.r * LIGHT, 1.0), minf(color.g * LIGHT, 1.0), minf(color.b * LIGHT, 1.0), ALPHA)
		sb.modulate_color = lit
		_boxes[key] = sb
	return _boxes[key]


## Puts the plate of a quality's colour on a cell's back panel and shows it. Without the game's
## picture (warm() not called or the file missing) the panel gets a plain wash of the colour, so
## a cell is never left bare. Reads nothing from the storage.
static func dress(back: Panel, color: Color) -> void:
	if back == null:
		return
	var sb := box(color)
	if sb == null:
		var flat := StyleBoxFlat.new()
		flat.bg_color = Color(color.r, color.g, color.b, 0.28)
		flat.border_color = Color(color.r, color.g, color.b, 0.55)
		flat.set_border_width_all(1)
		sb = flat
	back.add_theme_stylebox_override("panel", sb)
	back.visible = true
	var shade := back.get_node_or_null(SHADE_NAME) as TextureRect
	if SHADE <= 0.0:
		if shade != null:
			shade.visible = false
		return
	if shade == null:
		shade = TextureRect.new()
		shade.name = SHADE_NAME
		shade.texture = _shade_texture()
		shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		shade.stretch_mode = TextureRect.STRETCH_SCALE
		shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		back.add_child(shade)
		shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		# inside the rim
		shade.offset_left = RIM
		shade.offset_top = RIM
		shade.offset_right = -RIM
		shade.offset_bottom = -RIM
	shade.visible = true


## An empty cell: no plate.
static func clear(back: Panel) -> void:
	if back != null:
		back.visible = false


static func _shade_texture() -> GradientTexture2D:
	if _shade == null:
		var g := Gradient.new()
		g.set_color(0, Color(0, 0, 0, 0))
		g.set_color(1, Color(0, 0, 0, SHADE))
		_shade = GradientTexture2D.new()
		_shade.gradient = g
		_shade.width = 4
		_shade.height = 64
		_shade.fill_from = Vector2(0, 0)
		_shade.fill_to = Vector2(0, 1)
	return _shade
