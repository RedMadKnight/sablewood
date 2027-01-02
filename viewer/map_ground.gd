extends Control
# The ground of a place's map, as the minimap (hud.gd) and the map of a dungeon's floor (ui_floor_map.gd) show it: the scenes' masks
# (mmap_<scene name>, two pixels to a metre, white where one can walk), the line where the way ends, and in a place without a map of its
# own (WorldDefinition.fHasZoneMap 0) hatches in the rock beside the way. Over it the cover of what he has not seen yet.
#   GlobalUIData (the globals' record "ui"): rgbaMinimapBorderColor, flBorderWidth, flBorderStrength: the line;
#   snoMinimapHatchesTexture, rgbaMinimapHatchesTint, flMinimapHatchesSpacing, ...Thickness, ...Spread, ...NoiseSize, ...NoiseStrength with
#   snoMinimapNoiseTexture: the hatches; snoMinimapParchmentTexture: the paper's grain.
# HYPOTHESES: widths, the spacing and the spread are metres; a line takes thickness / spacing of the picture's lightest; the lines fade away
#   from the way to the spread's end; the noise's numbers are of the hatches' picture; hatches are for places without a map of their own (the
#   pictures are named "DGN", "DNG").
# OURS: how light the open way and the rock are (hud.gd OPEN_COLOR, CLOSED_COLOR); how many metres one picture of the paper covers (rule
#   hud.map_paper_m); rules hud.map_hatches, hud.map_paper turn them off.
# NOT USED, without a sure meaning: flMinimapTextureAlpha, flMinimapDistortion..., flMinimapMapNoise..., vMinimapMapNoiseShift, the shadow's and
#   the exterior's colours (their alpha or strength is 0), and all that is "Highlighted" (which part of the map that is no record says).

const Rules = preload("res://viewer/rules.gd")
const Pool = preload("res://viewer/pool.gd")
const CELL := 4.0         # metres, the grain of what says how far the way is
const RAMP := 5.0         # metres from a mask's black to its white (measured in the masks: 0.2 a metre)

var material_of: ShaderMaterial
var hatched := false
var _black: ImageTexture
var _laid := Transform2D.IDENTITY
var _tiles := []
var _cover: Texture2D = null
var _cover_rect := Rect2()
var _near_job := -1
var _near_for := []       # the tiles the distances are of


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	show_behind_parent = true
	material_of = ShaderMaterial.new()
	material_of.shader = preload("res://viewer/map_ground.gdshader")
	material = material_of
	var img := Image.create(1, 1, false, Image.FORMAT_L8)
	_black = ImageTexture.create_from_image(img)


static func _color(v, of: Color) -> Color:
	return Color8(int(v[0]), int(v[1]), int(v[2]), int(v[3])) if v is Array and v.size() > 3 else of


## The colours and measures of the globals' record.
func setup(g: Dictionary, open: Color, closed: Color) -> void:
	var put := material_of.set_shader_parameter
	put.call("open_color", Vector3(open.r, open.g, open.b))
	put.call("closed_color", Vector3(closed.r, closed.g, closed.b))
	put.call("border_color", _color(g.get("rgbaMinimapBorderColor"), Color8(89, 83, 65)))
	put.call("border_wide", float(g.get("flBorderWidth", 0.4)))
	put.call("border_strength", float(g.get("flBorderStrength", 1.0)))
	put.call("ramp", RAMP)
	put.call("paper_m", 0.0)
	put.call("tint", Color(0, 0, 0, 0))


## The pictures, for a thread with a reader of its own. `world`: whose map it is; -1 for a place known to have no map of its own.
static func read(st, g: Dictionary, world: int) -> Dictionary:
	var out := {"globals": g, "hatched": world <= 0}
	if world > 0:
		var said := String(st.record_json(world))
		var w = JSON.parse_string(said) if said != "" else null
		out.hatched = w is Dictionary and int(w.get("fHasZoneMap", 1)) == 0
	for k in ["snoMinimapParchmentTexture", "snoMinimapHatchesTexture", "snoMinimapNoiseTexture"]:
		var v = g.get(k)
		var d: Dictionary = st.texture_image(int(v.get("sno", -1)), 0, false) if v is Dictionary else {}
		if d.is_empty():
			continue
		var img := Image.create_from_data(int(d.width), int(d.height), false, Image.FORMAT_RGBA8, d.rgba)
		if k == "snoMinimapParchmentTexture":
			out["mean"] = _mean(img)
		elif k == "snoMinimapHatchesTexture":
			out.merge(lines(img, float(g.get("flMinimapHatchesThickness", 0.4)) / maxf(0.01, float(g.get("flMinimapHatchesSpacing", 2.5)))))
		img.generate_mipmaps()
		out[k] = img
	return out


static func _mean(img: Image) -> Vector3:
	var sum := Vector3.ZERO
	var n := 0
	for y in range(0, img.get_height(), 4):
		for x in range(0, img.get_width(), 4):
			var c := img.get_pixel(x, y)
			sum += Vector3(c.r, c.g, c.b)
			n += 1
	return sum / maxi(1, n)


## How many lines lie one under another in the picture, and how light it is where the lightest `share` of it begins.
static func lines(img: Image, share: float) -> Dictionary:
	var all := PackedFloat32Array()
	for y in range(0, img.get_height(), 2):
		for x in range(0, img.get_width(), 4):
			all.append(img.get_pixel(x, y).r)
	all.sort()
	var half := (all[0] + all[-1]) * 0.5
	var n := 0
	for y in img.get_height():
		if img.get_pixel(0, y).r > half and img.get_pixel(0, posmod(y - 1, img.get_height())).r <= half:
			n += 1
	return {"lines": maxi(1, n), "cut": all[clampi(int(all.size() * (1.0 - share)), 0, all.size() - 1)]}


func take(got: Dictionary) -> void:
	var g: Dictionary = got.globals
	var put := material_of.set_shader_parameter
	if got.has("snoMinimapParchmentTexture") and Rules.flag("hud.map_paper", true):
		put.call("paper", ImageTexture.create_from_image(got.snoMinimapParchmentTexture))
		put.call("paper_mean", got.mean)
		put.call("paper_m", Rules.num("hud.map_paper_m", 33.0))
	hatched = bool(got.hatched) and got.has("snoMinimapHatchesTexture") and got.has("snoMinimapNoiseTexture") and Rules.flag("hud.map_hatches", true)
	if hatched:
		put.call("hatches", ImageTexture.create_from_image(got.snoMinimapHatchesTexture))
		put.call("noise", ImageTexture.create_from_image(got.snoMinimapNoiseTexture))
		put.call("tint", _color(g.get("rgbaMinimapHatchesTint"), Color(0, 0, 0, 0)))
		put.call("hatches_m", float(g.get("flMinimapHatchesSpacing", 2.5)) * int(got.lines))
		put.call("cut", float(got.cut))
		put.call("noise_size", float(g.get("flMinimapHatchesNoiseSize", 0.3)))
		put.call("noise_strength", float(g.get("flMinimapHatchesNoiseStrength", 0.05)))
		_spread = maxf(CELL, float(g.get("flMinimapHatchesSpread", 25.0)))
		_ask_near()
	queue_redraw()


var _spread := 25.0


## A scene's mask as the ground takes it: one channel.
static func mask(img: Image) -> Image:
	var out: Image = img
	if img.get_format() != Image.FORMAT_L8:
		out = img.duplicate()
		out.clear_mipmaps()
		out.convert(Image.FORMAT_L8)
	return out


## Which squares of CELL metres of a scene have a way in them: {wide, high, open}, along the world's x and y (a mask's rows run along x).
static func cells(img: Image, size_m: Vector2) -> Dictionary:
	var wide := maxi(1, ceili(size_m.x / CELL))
	var high := maxi(1, ceili(size_m.y / CELL))
	var open := PackedByteArray()
	open.resize(wide * high)
	var raw := img.get_data()
	var w := img.get_width()
	var h := img.get_height()
	for row in range(0, h, 2):
		var x := mini(wide - 1, int((row + 0.5) / h * size_m.x / CELL))
		for column in range(0, w, 2):
			if raw[row * w + column] > 127:
				open[mini(high - 1, int((column + 0.5) / w * size_m.y / CELL)) * wide + x] = 1
	return {"wide": wide, "high": high, "open": open}


## How far the nearest way is from each place round the tiles ([.., at, size, .., cells last]): [image, its square]; white: `spread` or more.
static func far(tiles: Array, spread: float) -> Array:
	if tiles.is_empty():
		return []
	var all := Rect2(tiles[0][1], tiles[0][2])
	for t in tiles:
		all = all.merge(Rect2(t[1], t[2]))
	all = all.grow(ceilf(spread / CELL) * CELL)
	var w := ceili(all.size.x / CELL)
	var h := ceili(all.size.y / CELL)
	all.size = Vector2(w, h) * CELL
	var d := PackedFloat32Array()
	d.resize(w * h)
	d.fill(1e6)
	for t in tiles:
		var c: Dictionary = t[-1]
		var from := Vector2i(((t[1] - all.position) / CELL).round())
		for y in int(c.high):
			for x in int(c.wide):
				if c.open[y * c.wide + x] and from.x + x < w and from.y + y < h:
					d[(from.y + y) * w + from.x + x] = 0.0
	var slant := CELL * sqrt(2.0)
	# there and back again: each from the neighbours already passed
	for way in 2:
		for i in w * h:
			var at := i if way == 0 else w * h - 1 - i
			var x := at % w
			var s := -1 if way == 0 else 1
			var y := at / w + s
			var least := d[at]
			if x + s >= 0 and x + s < w:
				least = minf(least, d[at + s] + CELL)
			if y >= 0 and y < h:
				var beside := y * w
				least = minf(least, d[beside + x] + CELL)
				if x > 0:
					least = minf(least, d[beside + x - 1] + slant)
				if x < w - 1:
					least = minf(least, d[beside + x + 1] + slant)
			d[at] = least
	var raw := PackedByteArray()
	raw.resize(w * h)
	for i in w * h:
		raw[i] = int(minf(1.0, d[i] / spread) * 255.0)
	return [Image.create_from_data(w, h, false, Image.FORMAT_L8, raw), all]


func _ask_near() -> void:
	if not hatched or _near_job >= 0 or _tiles.is_empty() or _tiles == _near_for:
		return
	_near_for = _tiles
	var of := _tiles
	var spread := _spread
	_near_job = Pool.add(func(): _near_made.call_deferred(far(of, spread)))


func _near_made(got: Array) -> void:
	if _near_job < 0:
		return
	Pool.take(_near_job)
	_near_job = -1
	if not got.is_empty():
		material_of.set_shader_parameter("near", ImageTexture.create_from_image(got[0]))
		material_of.set_shader_parameter("near_at", got[1].position)
		material_of.set_shader_parameter("near_size", got[1].size)
	_ask_near()      # (others came meanwhile)


func _exit_tree() -> void:
	if _near_job >= 0:
		Pool.take(_near_job)
		_near_job = -1


## What is shown: `laid` from the world's metres to this node's pixels, the tiles [texture, at, size, ..., cells], the cover and its square.
func lay(laid: Transform2D, tiles: Array, cover: Texture2D, cover_rect: Rect2) -> void:
	if tiles != _tiles:
		_tiles = tiles.duplicate()
		_ask_near()
	elif laid == _laid and cover == _cover and cover_rect == _cover_rect:
		return
	_laid = laid
	_cover = cover
	_cover_rect = cover_rect
	queue_redraw()


func _draw() -> void:
	draw_set_transform_matrix(_laid)
	# (the whole of the window: its corners in the world's metres)
	var back := _laid.affine_inverse()
	_piece([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)].map(func(p): return back * p), _black, Color.RED, false)
	for t in _tiles:
		_square(Rect2(t[1], t[2]), t[0], Color.RED, true)
	if _cover != null:
		_square(_cover_rect, _cover, Color.BLACK, false)


func _square(r: Rect2, t: Texture2D, what: Color, turned: bool) -> void:
	_piece([r.position, r.position + Vector2(r.size.x, 0), r.end, r.position + Vector2(0, r.size.y)], t, what, turned)


# A mask is its scene transposed: its rows run along the scene's +x, its columns along +y (fitted against the places the hero can reach in
# Sanctuary_Eastern_Continent_N10_E01: 0.40, the next of the eight turns 0.24).
func _piece(corners: Array, t: Texture2D, what: Color, turned: bool) -> void:
	draw_colored_polygon(PackedVector2Array(corners), what,
		PackedVector2Array([Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)] if turned else [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]), t)
