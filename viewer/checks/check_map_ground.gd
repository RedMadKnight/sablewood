# The ground of a place's map (map_ground.gd): its pictures and measures, how far the way is, the floor's map (ui_floor_map.gd) of two scenes.
#   timeout 110 Godot --headless --path <repo> res://viewer/checks/check_map_ground.tscn -- <game dir> <definitions.json>
# NOT CHECKED here: how it looks (a run without a window does not compile the shader).
extends Node

const Ground = preload("res://viewer/map_ground.gd")
const FloorMap = preload("res://viewer/ui_floor_map.gd")
const UiDialog = preload("res://viewer/ui_dialog.gd")
const SANCTUARY := 69068
const CELLAR := 159379        # DGN_Scos_Oldstones

var good := 0
var bad := 0


class Play extends Node:
	var view = null


class View extends Node:
	var hero = null
	var devices = null
	var camera = null
	var world = null
	var world_chunks := []


func _say(ok: bool, what: String) -> void:
	if ok:
		good += 1
	else:
		bad += 1
	print("check: %s %s" % ["ok:  " if ok else "FAIL:", what])


func _ready() -> void:
	await _all()
	print("check_map_ground: %d ok, %d failed" % [good, bad])
	get_tree().quit(1 if bad > 0 else 0)


func _all() -> void:
	var args := OS.get_cmdline_user_args()
	var st := SwStorage.new()
	if not st.open(args[0]) or not st.load_definitions(args[1]):
		_say(false, "the game's files")
		return
	Game.storage = st
	# one way, a square of 4 m, in a scene of 32 m (columns along y: 12 to 16 m; rows along x: 4 to 8 m)
	var one := Image.create(64, 64, false, Image.FORMAT_L8)
	one.fill_rect(Rect2i(24, 8, 8, 8), Color.WHITE)
	var cells := Ground.cells(one, Vector2(32, 32))
	_say(cells.open.count(1) == 1 and cells.open[3 * 8 + 1] == 1, "a mask's rows run along the world's x")
	var d: Array = Ground.far([[null, Vector2(100, 50), Vector2(32, 32), cells]], 25.0)
	var here := func(p: Vector2) -> float:
		var c := Vector2i(((p - d[1].position) / Ground.CELL).floor())
		return d[0].get_pixel(c.x, c.y).r * 25.0
	var got := [Vector2(106, 64), Vector2(118, 64), Vector2(94, 64), Vector2(131, 81)].map(func(p): return here.call(p))
	_say(got[0] == 0.0 and absf(got[1] - 12.0) < 0.2 and absf(got[2] - 12.0) < 0.2 and got[3] > 24.9, "metres to the way from four places: %s" % str(got))
	var g := UiDialog.ui_globals(st)
	_say(g.has("snoMinimapHatchesTexture"), "the globals have the hatches")
	_say(not Ground.read(st, g, SANCTUARY).hatched, "a world with a map of its own has none")
	# two scenes of a dungeon
	var tiles := []
	for e in st.toc_entries(44):
		if String(e.name).begins_with("mmap_Protodun_") and tiles.size() < 2 and int(st.texture_image(int(e.id), 0, false).get("width", 0)) >= 16:      # (a few are a blank of 4 pixels)
			for c in st.toc_entries(33):
				if String(c.name) == String(e.name).trim_prefix("mmap_"):
					tiles.append({"scene": int(c.id), "position": Vector3(64.0 * tiles.size(), 0, 0)})
					break
	var play := Play.new()
	play.view = View.new()
	play.view.hero = Node3D.new()
	play.view.hero.position = Vector3(64, 20, 0)
	play.view.world_chunks = tiles
	var hud = preload("res://viewer/hud.gd").new()
	var f := FloorMap.new()
	add_child(f)
	f.size = Vector2(1200, 1200)
	f.setup(st, play, hud)
	var work := f.begin(1)
	work[1].call(work[0].call(st))
	_say(f.tiles.size() == 2 and f.begin(1).is_empty(), "both tiles are read, once: %s" % str(f.tiles.values().map(func(t): return [t[0].get_size(), t[0].get_image().get_format(), t[1], t[2], t[3].open.count(1)])))
	f.tick(0.05)
	var gr: Ground = f.ground
	var m := gr.material_of
	_say(gr.hatched and absf(float(m.get_shader_parameter("hatches_m")) - 37.5) < 0.1, "hatches: fifteen lines of 2.5 m in a picture (%.1f m), a line from %.2f on" % [m.get_shader_parameter("hatches_m"), m.get_shader_parameter("cut")])
	for i in 600:
		if m.get_shader_parameter("near") != null:
			break
		await get_tree().process_frame
	_say(m.get_shader_parameter("near") != null, "how far the way is: a picture of %s m from %s" % [m.get_shader_parameter("near_size"), m.get_shader_parameter("near_at")])
	_say(gr._laid * Vector2(64, 20) == f.size * 0.5 and gr.show_behind_parent and gr.size == f.size, "the ground lies under the marks, the hero in its middle")
	var names := m.shader.get_shader_uniform_list().map(func(u): return String(u.name))
	var unknown := []
	for p in m.get_property_list():
		if String(p.name).begins_with("shader_parameter/") and not String(p.name).trim_prefix("shader_parameter/") in names:
			unknown.append(p.name)
	_say(names.size() > 15 and unknown.is_empty(), "the shader's text is read: %d values, none unknown %s" % [names.size(), unknown])
	# the minimap: the same ground under its marks
	hud.view = play.view
	hud.map_draw = Control.new()
	hud.map_draw.size = Vector2(330, 330)
	hud._map_ground = Ground.new()
	hud._map_ground.setup(g, hud.OPEN_COLOR, hud.CLOSED_COLOR)
	hud.map_draw.add_child(hud._map_ground)
	add_child(hud.map_draw)
	hud._tiles = f.tiles.values().map(func(t): return [t[0], t[1], t[2], 0, t[3]])
	for w in [CELLAR, SANCTUARY]:
		hud.save_world = w
		hud._ground_asked = false
		hud._map_list.begin()
		hud._draw_map_window()
		for i in 600:
			await get_tree().process_frame
			if Game.worker_free() and hud._map_ground.material_of.get_shader_parameter("paper") != null and hud._map_ground.hatched == (w == CELLAR):
				break
		_say(hud._map_ground.hatched == (w == CELLAR) and hud._map_ground._laid * Vector2(64, 20) == Vector2(165, 165) and hud._map_ground._tiles.size() == 2, "the minimap in world %d: hatches %s, his place in its middle" % [w, hud._map_ground.hatched])
	var east: Vector2 = hud._map_ground._laid.basis_xform(Vector2(10, 0))
	_say(east.distance_to(Vector2(30, 0)) < 0.01, "three pixels a metre, turned as the camera looks: %s" % east)
	f.queue_free()
	hud.map_draw.queue_free()
	hud.free()
	play.view.hero.free()
	play.view.free()
	play.free()
	await get_tree().process_frame
