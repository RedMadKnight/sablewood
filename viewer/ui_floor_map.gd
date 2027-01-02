extends Control
# The map of a dungeon's floor, and of any other place without a map of its own (WorldDefinition.fHasZoneMap 0), in the window of the map of
# the world (ui_world_map.gd): its scenes' masks (mmap_<scene name>, two pixels to a metre), as the minimap paints them, under the minimap's
# own cover (hud.gd), so that what he uncovered there is what he sees here; the quest's place, the things with a mark, the hero.
# It is turned as the map of the world: right is y - x, down x + y.
# HYPOTHESIS: GlobalUIData.flMapBaseScale (0.4) and flMapZoomScaleMax (2) are its zoom, farthest and nearest, the screen's pixels for one of
#   the masks': the worlds with a map have their own flZoneBaseScale and flZoneZoomScaleMax.
# OURS: the steps between them (rule world_map.floor_steps); the colours are the minimap's.
# NOT DRAWN: the hatches, the paper's noise and the shadows at its edges (snoMinimapHatchesTexture ... flMinimapHatchesSpread).

const UiDialog = preload("res://viewer/ui_dialog.gd")
const Rules = preload("res://viewer/rules.gd")
const WorldMap = preload("res://viewer/world_map.gd")
const MASK_PX := 2.0      # a mask's pixels in a metre: 64 for a tile of 32 m

var storage
var play = null
var hud = null
var picture := func(_handle: int) -> Texture2D: return null
var tiles := {}            # "scene:x:y" -> [texture, where it begins, its size] in the world's metres
var world := -1
var step := 0
var zoom := 1.0
var middle := Vector2.ZERO      # the world's place in the window's middle
var _asked := {}


func setup(p_storage, p_play, p_hud) -> void:
	storage = p_storage
	play = p_play
	hud = p_hud
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true


func _view():
	var v = play.get("view") if play != null else null
	return v if v != null and is_instance_valid(v) else null


## The place's scenes: [{scene, position, mask ...}] as the viewer has them.
func scenes() -> Array:
	var v = _view()
	var all = v.get("world_chunks") if v != null else null
	return all if all is Array else []


## What is still to be read of this place: a work for a thread with a reader of its own, and what takes it. [] for nothing.
func begin(p_world: int) -> Array:
	if p_world != world:
		world = p_world
		tiles = {}
		_asked = {}
	step = steps() - 1
	zoom = _zoom_of(step)
	var hero = _view().get("hero") if _view() != null else null
	if hero is Node3D:
		middle = Vector2(hero.position.x, hero.position.y)
	var todo := []
	for c in scenes():
		var p = c.get("position", Vector3.ZERO)
		var key := "%d:%d:%d" % [int(c.get("scene", -1)), roundi(p.x), roundi(p.y)]
		if _asked.has(key) or int(c.get("scene", -1)) <= 0:
			continue
		_asked[key] = true
		# (the masks that are there are the viewer's: a tile's without the ways that lead nowhere)
		todo.append([key, int(c.scene) & 0xffffff, Vector2(p.x, p.y), [c.mask, int(c.mask_w), int(c.mask_h), Vector2(c.mask_size, c.get("mask_size_y", c.mask_size))] if c.get("mask") is PackedByteArray and c.has("mask_w") else []])
	if todo.is_empty():
		return []
	var paint: Callable = hud._parchment
	var of := world
	return [func(st): return read_tiles(st, todo, paint), func(got):
		for t in (got if got is Array and of == world else []):
			tiles[t[0]] = [ImageTexture.create_from_image(t[1]), t[2], t[3]]
		queue_redraw()]


static func read_tiles(st, todo: Array, paint: Callable) -> Array:
	var ids := {}
	var out := []
	for t in todo:
		var m: Array = t[3]
		if m.is_empty():
			if ids.is_empty():
				for e in st.toc_entries(WorldMap.GROUP_TEXTURES):
					if String(e.name).begins_with("mmap_"):
						ids[String(e.name).trim_prefix("mmap_")] = int(e.id)
			var d: Dictionary = st.texture_image(int(ids.get(String(st.sno_info(t[1]).get("name", "")), -1)), 0, false)
			if d.is_empty() or int(d.width) < 16:      # (a few tiles have a blank of 4 pixels: how large they are it does not say)
				continue
			var img := Image.create_from_data(int(d.width), int(d.height), false, Image.FORMAT_RGBA8, d.rgba)
			# (rows along x: see hud.gd _mask_uv)
			out.append([t[0], paint.call(img), t[2], Vector2(img.get_height(), img.get_width()) / MASK_PX])
		else:
			out.append([t[0], paint.call(Image.create_from_data(m[1], m[2], false, Image.FORMAT_L8, m[0])), t[2], m[3]])
	return out


static func steps() -> int:
	return maxi(2, Rules.whole("world_map.floor_steps", 6))


func _zoom_of(i: int) -> float:
	var g := UiDialog.ui_globals(storage)
	return lerpf(float(g.get("flMapBaseScale", 0.4)), float(g.get("flMapZoomScaleMax", 2.0)), float(i) / (steps() - 1)) * MASK_PX


# The world's metres to the window's pixels.
func _laid() -> Transform2D:
	var s := zoom * size.y / UiDialog.DESIGN.y / sqrt(2.0)
	var t := Transform2D(Vector2(-s, s), Vector2(s, s), Vector2.ZERO)
	t.origin = size * 0.5 - t * middle
	return t


func on_screen(p: Vector2) -> Vector2:
	return _laid() * p


func dragged(by: Vector2) -> void:
	middle -= _laid().affine_inverse().basis_xform(by)
	queue_redraw()


func wheel(by: int) -> void:
	step = clampi(step + by, 0, steps() - 1)


func tick(dt: float) -> void:
	var to := _zoom_of(step)
	if not is_equal_approx(zoom, to):
		var mouse := get_local_mouse_position()
		var under := _laid().affine_inverse() * mouse
		zoom = lerpf(zoom, to, 1.0 - exp(-float(UiDialog.ui_globals(storage).get("flMapZoomSpeed", 11.0)) * dt))
		if absf(zoom - to) < 0.002:
			zoom = to
		middle += under - _laid().affine_inverse() * mouse      # what is under the mouse stays there
	queue_redraw()


## What is marked: [{at, picture, px}].
func marks() -> Array:
	var out := []
	var v = _view()
	var hero = v.get("hero") if v != null else null
	if not (hero is Node3D) or hud == null or not is_instance_valid(hud):
		return out
	if v.get("devices") != null:
		for m in v.devices.marks(hero.position):
			var at := Vector2(m.position.x, m.position.y)
			if not bool(m.get("under_fog", false)) or hud._is_open_at(at):
				out.append({"at": at, "picture": picture.call(int(m.icon)), "px": Rules.num("world_map.mark_px", 40.0)})
	var from = hud.goal_from
	for p in (from.indicators if from != null and is_instance_valid(from) else []):
		out.append({"at": Vector2(p.x, p.y), "picture": hud._quest_icon(), "px": Rules.num("world_map.quest_px", 44.0)})
	return out


func _draw() -> void:
	if hud == null or not is_instance_valid(hud):
		return
	draw_rect(Rect2(Vector2.ZERO, size), hud.CLOSED_COLOR)
	draw_set_transform_matrix(_laid())
	for t in tiles.values():
		_square(Rect2(t[1], t[2]), t[0], true)
	if hud._fog_tex != null:
		_square(hud._fog_rect, hud._fog_tex, false)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	var k := size.y / UiDialog.DESIGN.y
	for m in marks():
		if m.picture != null:
			var s: Vector2 = Vector2.ONE * m.px * k
			draw_texture_rect(m.picture, Rect2(on_screen(m.at) - s * 0.5, s), false)


func _square(r: Rect2, t: Texture2D, mask: bool) -> void:
	var corners := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	draw_colored_polygon(PackedVector2Array(corners.map(func(c): return r.position + c * r.size)), Color.WHITE,
		PackedVector2Array(corners.map(func(c): return hud._mask_uv(c) if mask else c)), t)
