# The game folder, opened once for every scene (autoload "Game"), by analogy with arpg-engine's
# viewer/globals.gd. Opening reads the whole storage (one to two minutes), so it runs on a thread;
# `opened` tells when it is done. Later native calls that take long go through `run`, one at a time.
#
# Where things come from, first found wins:
#   game folder:  -- --game=<dir>, SW_GAME_DIR, the field in a scene
#   definitions:  -- --defs=<definitions.json>, SW_DEFS
#   locale:       -- --locale=<plpl|enus|...>, SW_LOCALE, the menu's Options (user://settings.cfg), plpl
extends Node

signal opened(ok: bool, message: String)
signal busy_changed(busy: bool)
signal first_turn     # the worker is free: for what must not wait behind the others (what a quest's phase shows), told before busy_changed

var storage = null  # SwStorage, or null when the native module is missing
var game_dir := ""
var defs_path := ""
var locale := "plpl"
var is_open := false
var has_definitions := false
# Whether the worker has a job. Whoever asks and hears yes wants it: a long job made of stretches
# (scenes.gd: a chunk's read, the walk grid) looks at `wanted` between two of them, and ends to let
# others in. Who can wait until there is nothing better to do asks worker_free().
var busy: bool:
	get:
		if _busy and not wanted and OS.get_thread_caller_id() == OS.get_main_thread_id():
			wanted = true
			_note_asker()
		return _busy or _kept_from_others()
	set(on):
		_busy = on
var _busy := false
var wanted := false            # asked for since the job in flight began
var _askers := {}              # "file:line function" -> in how many jobs it was the first to ask


func _note_asker() -> void:
	var at := _asked_from(1)
	if at != "?":
		_askers[at] = int(_askers.get(at, 0)) + 1


# The places in the scripts this was called from, `most` of them, without this file's own and the
# helpers that only pass the question on.
var _job_from := "?"           # who gave the worker its job
func _asked_from(most: int) -> String:
	var out := []
	for f in get_stack():
		if out.size() >= most:
			break
		if not (String(f.source).ends_with("viewer/game.gd") or String(f.function).ends_with("storage_busy") or String(f.function) == "_storage_now"):
			out.append("%s:%d %s" % [String(f.source).get_file(), int(f.line), String(f.function)])
	return " < ".join(out) if not out.is_empty() else "?"


## Who asked for the worker first since the last call, the most often first (for the log).
func askers_told() -> String:
	var keys := _askers.keys()
	keys.sort_custom(func(x, y): return _askers[x] > _askers[y])
	var out := ", ".join(keys.slice(0, 5).map(func(k): return "%s x%d" % [k, _askers[k]]))
	_askers = {}
	return out if out != "" else "nobody"


var extra_args := PackedStringArray()  # viewer arguments set by the menu (10 M9), read like the command line

var _thread: Thread = null

# The menu's Options, kept between runs: [game] locale, [quality] hero_tex and scene_tex
# (-1 for the machine check's choice).
const SETTINGS_PATH := "user://settings.cfg"
var settings := ConfigFile.new()
# The text languages in the game's files (every one has its texts; the speech is only the
# installed one): code and own name.
const LOCALES := [["plpl", "Polski"], ["enus", "English"], ["dede", "Deutsch"], ["frfr", "Français"],
	["eses", "Español (España)"], ["esmx", "Español (Latinoamérica)"], ["itit", "Italiano"], ["ptbr", "Português (Brasil)"],
	["ruru", "Русский"], ["trtr", "Türkçe"], ["kokr", "한국어"], ["jajp", "日本語"], ["zhcn", "简体中文"], ["zhtw", "繁體中文"]]


func save_setting(section: String, key: String, value) -> void:
	settings.set_value(section, key, value)
	settings.save(SETTINGS_PATH)
	if section == "quality":
		hardware = {}  # worked out again with the new choice


# A text as shown: without the grammar tags the game's sentence building reads and never shows
# ("[fs]Vani", "[ms]Katedralny Mnich": gender and number, in square brackets at the start of a
# name in the languages that decline).
const PowerLines = preload("res://viewer/power_lines.gd")   # what legendary powers give (stats.gd)
const AttributeTable = preload("res://viewer/attribute_table.gd")
const Mods = preload("res://viewer/mods.gd")
const GameTextScript = preload("res://viewer/game_text.gd")
const Rules = preload("res://viewer/rules.gd")
const Controls = preload("res://viewer/controls.gd")       # what the keys and the pad do
const PadWindows = preload("res://viewer/pad_windows.gd")   # the pad in windows, talks and menus
var _tag_re: RegEx = null
func shown_text(s: String) -> String:
	if _tag_re == null:
		_tag_re = RegEx.create_from_string("^(\\[[A-Za-z0-9]{1,4}\\])+")
	# then without the game's text markup ({b}, {c_...}, {icon:...}, |5form:form): game_text.gd
	return GameTextScript.plain(_tag_re.sub(s, ""))


# Full screen (ours: the game's own video options are not read): kept in the settings as
# [display] fullscreen, switched in every scene with F11 or Alt+Enter and in the menu's Options.
func is_fullscreen() -> bool:
	var m := DisplayServer.window_get_mode()
	return m == DisplayServer.WINDOW_MODE_FULLSCREEN or m == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN


func set_fullscreen(on: bool, keep := true) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if on != is_fullscreen():
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED)
	if keep:
		save_setting("display", "fullscreen", on)


func _input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_F11 or ((e.keycode == KEY_ENTER or e.keycode == KEY_KP_ENTER) and e.alt_pressed):
			set_fullscreen(not is_fullscreen())
			get_viewport().set_input_as_handled()


func _ready() -> void:
	if ClassDB.class_exists("SwStorage"):
		storage = ClassDB.instantiate("SwStorage")
		if storage.has_method("watch_reads"):
			storage.watch_reads(_read_beside_worker)
	# models' pictures kept in the game's own blocks (viewer/glb_blocks.gd), for every GLTFDocument
	GLTFDocument.register_gltf_document_extension(preload("res://viewer/glb_blocks.gd").new(), true)
	settings.load(SETTINGS_PATH)
	Controls.setup(settings, SETTINGS_PATH)
	add_child(PadWindows.new())
	preload("res://viewer/skeleton_rest.gd").watch(get_tree())
	if bool(settings.get_value("display", "fullscreen", false)):
		set_fullscreen(true, false)
	locale = String(settings.get_value("game", "locale", locale))
	game_dir = OS.get_environment("SW_GAME_DIR")
	defs_path = OS.get_environment("SW_DEFS")
	if OS.has_environment("SW_LOCALE"):
		locale = OS.get_environment("SW_LOCALE")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--game="):
			game_dir = a.trim_prefix("--game=")
		elif a.begins_with("--defs="):
			defs_path = a.trim_prefix("--defs=")
		elif a.begins_with("--locale="):
			locale = a.trim_prefix("--locale=")
		elif a.begins_with("--frame-report="):
			# for checks: what the frames' time goes on (viewer/frame_report.gd)
			var fr: Node = preload("res://viewer/frame_report.gd").new()
			fr.every = maxf(1.0, float(a.trim_prefix("--frame-report=")))
			add_child(fr)
		elif a.begins_with("--mem-report="):
			# for checks: what the process holds, every so many seconds (viewer/mem_report.gd)
			var mr: Node = preload("res://viewer/mem_report.gd").new()
			mr.every = maxf(1.0, float(a.trim_prefix("--mem-report=")))
			for b in OS.get_cmdline_user_args():
				if b.begins_with("--mem-full-at="):   # the walk over the tree once, at this second; counters alone else
					mr.full_at = float(b.trim_prefix("--mem-full-at="))
			add_child(mr)
	# the folder the player chose himself when the one given had gone (menu.gd _ask_folder)
	var chosen := String(settings.get_value("game", "dir", ""))
	if chosen != "" and missing_in(game_dir) != "" and missing_in(chosen) == "":
		game_dir = chosen


# The machine, checked once (at the start's first screen) and the reading quality fitted to it:
# the largest texture side read for heroes and for scenes. A hero fills at most the screen's
# height (the current screen, or the window when larger), so its textures need not be larger;
# a scene's many textures stay small. An integrated GPU or under 8 GB of memory gets half.
# --hero-tex=N and --tex=N (scenes) set them; 0 is full size.
var hardware := {}


func check_hardware() -> Dictionary:
	if not hardware.is_empty():
		return hardware
	var screen := DisplayServer.screen_get_size(DisplayServer.window_get_current_screen())
	var win := DisplayServer.window_get_size()
	var height := maxi(screen.y, win.y)
	var integrated: bool = RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU
	var mem := int(OS.get_memory_info().get("physical", 0))
	var low: bool = integrated or (mem > 0 and mem < 8 * 1024 * 1024 * 1024)
	var hero := 512 if height <= 900 else (1024 if height <= 1600 else 2048)
	var scene := 512
	if low:
		hero /= 2
		scene /= 2
	var h_set := int(settings.get_value("quality", "hero_tex", -1))
	var s_set := int(settings.get_value("quality", "scene_tex", -1))
	if h_set >= 0:
		hero = h_set
	if s_set >= 0:
		scene = s_set
	# Ours, measured on an Intel UHD 620 over the opening cutscene (forest by day 76 -> 47 ms a frame,
	# by night 91-101 -> 54-59): a weak machine draws the 3D view at 0.7 of the window's size and the
	# sun's shadow in 2 steps on a 2048 map, not 4 on 4096. --render-scale=N sets the first.
	var render_scale := 0.7 if low else 1.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--render-scale="):
			render_scale = clampf(float(a.trim_prefix("--render-scale=")), 0.25, 1.0)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hero-tex="):
			hero = maxi(0, int(a.trim_prefix("--hero-tex=")))
		elif a.begins_with("--tex="):
			scene = maxi(0, int(a.trim_prefix("--tex=")))
	hardware = {"screen": screen, "window": win, "gpu": RenderingServer.get_video_adapter_name(),
		"integrated": integrated, "memory_gb": mem / 1073741824.0, "cores": OS.get_processor_count(),
		"hero_tex": hero, "scene_tex": scene, "render_scale": render_scale, "sun_splits": 2 if low else 4, "sun_atlas": 2048 if low else 4096}
	print("hardware: ", hardware)
	return hardware


# One line for the start screen: what was found and what was chosen.
func hardware_line() -> String:
	var h := check_hardware()
	return "%s%s, %d×%d, %.0f GB, %d rdzeni → tekstury postaci %s, scen %s" % [h.gpu,
		" (zintegrowana)" if h.integrated else "", h.screen.x, h.screen.y, h.memory_gb, h.cores,
		str(h.hero_tex) if int(h.hero_tex) > 0 else "pełne", str(h.scene_tex) if int(h.scene_tex) > 0 else "pełne"]


func hero_texture_size() -> int:
	return int(check_hardware().hero_tex)


# One copy of a picture for all the models that use it. Each model's GLB brings its own copy of its
# materials' textures: the opening cutscene held 4426 textures of 898 pictures (1.1 GB for 0.4), and
# the machine ran out of memory. A material's pictures follow from its record alone
# (model_export.cpp draw_material; the GLB names it "material_<sno>"), so the same material in
# another model, at the same size, has the same ones: its textures are the first model's.
const TEXTURE_SLOTS := ["albedo_texture", "normal_texture", "roughness_texture", "metallic_texture", "emission_texture", "ao_texture"]
var _shared_textures := {}   # "material|slot|WxH" -> WeakRef of the Texture2D
var shared_stats := [0, 0]   # textures seen, of them replaced by a copy already held
var _shared_lock := Mutex.new()      # two threads make models at once (scenes.gd _side_go)
func share_textures(root: Node) -> void:
	var list: Array = root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		list.append(root)
	var done := {}
	for mi: MeshInstance3D in list:
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i) as BaseMaterial3D
			if m == null or done.has(m) or not String(m.resource_name).begins_with("material_"):
				continue
			done[m] = true
			for slot in TEXTURE_SLOTS:
				var tx := m.get(slot) as Texture2D
				if tx == null:
					continue
				_shared_lock.lock()
				shared_stats[0] += 1
				var key := "%s|%s|%dx%d" % [m.resource_name, slot, tx.get_width(), tx.get_height()]
				var held: Texture2D = (_shared_textures[key] as WeakRef).get_ref() if _shared_textures.has(key) else null
				if held == null:
					_shared_textures[key] = weakref(tx)
				elif held != tx:
					m.set(slot, held)
					shared_stats[1] += 1
				_shared_lock.unlock()


# --- the game's pictures as the graphics card reads them ---
# A texture of blocks (BC1, 2, 3, 7) is handed over as the file holds it: a quarter of the memory
# of the same picture unpacked to RGBA8, or an eighth (BC1), and nothing is lost on the way.
# Rule memory.texture_blocks (ours) turns it off. Unpacked instead: a BC1 level with pixels cut
# out (the engine reads BC1 as opaque), a size that is not whole blocks, any other format.
const BLOCK_FORMATS := {"BC1": Image.FORMAT_DXT1, "BC2": Image.FORMAT_DXT3, "BC3": Image.FORMAT_DXT5, "BC7": Image.FORMAT_BPTC_RGBA}


# The picture of texture `id` at `level` (null for none). From any thread that may read `st`.
func picture(st, id: int, level := 0) -> Image:
	if Rules.flag("memory.texture_blocks", true) and st.has_method("texture_blocks"):
		var b: Dictionary = st.texture_blocks(id, level, false)
		if not b.is_empty() and BLOCK_FORMATS.has(String(b.kind)) and not bool(b.cut_out) and int(b.width) % 4 == 0 and int(b.height) % 4 == 0:
			return Image.create_from_data(int(b.width), int(b.height), false, BLOCK_FORMATS[String(b.kind)], b.data)
	var d: Dictionary = st.texture_image(id, level)
	if d.is_empty():
		return null
	return Image.create_from_data(int(d.width), int(d.height), false, Image.FORMAT_RGBA8, d.rgba)


# One texture of a sheet of the interface for all the windows that show it (each window made its
# own of the same sheet, 15 to 30 MB each). `img`: the sheet when it is read already.
var _sheets := {}   # texture SNO -> WeakRef of its texture
var _sheets_lock := Mutex.new()
func sheet_texture(st, id: int, img: Image = null) -> Texture2D:
	_sheets_lock.lock()
	var held: Texture2D = (_sheets[id] as WeakRef).get_ref() if _sheets.has(id) else null
	_sheets_lock.unlock()
	if held != null:
		return held
	if img == null and st != null:
		img = picture(st, id)
	if img == null:
		return null
	var tex := ImageTexture.create_from_image(img)
	_sheets_lock.lock()
	_sheets[id] = weakref(tex)
	_sheets_lock.unlock()
	return tex


# A texture's pixels as RGBA8, to cut or join pictures: a sheet held in blocks is unpacked first,
# a piece of a sheet is cut out of it after. The sheet unpacked last is kept until the frame ends
# (a window cuts many pieces of one sheet in a row).
var _plain_of: Texture2D = null
var _plain: Image = null
func pixels(tex: Texture2D) -> Image:
	if tex == null:
		return null
	if tex is AtlasTexture:
		var whole := pixels((tex as AtlasTexture).atlas)
		return whole.get_region(Rect2i((tex as AtlasTexture).region)) if whole != null else null
	if tex == _plain_of and _plain != null:
		return _plain.duplicate()
	var img := tex.get_image()
	if img == null:
		return null
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	if _plain_of == null:
		_forget_plain.call_deferred()
	_plain_of = tex
	_plain = img
	return img.duplicate()


func _forget_plain() -> void:
	_plain_of = null
	_plain = null


func scene_texture_size() -> int:
	return int(check_hardware().scene_tex)


# Models read once are kept on disk: user://cache/<the game's version>/<key>.glbz (zstd), so
# the next run reads them instead of building them again. The version (.build.info) keeps an
# update's models apart. Our own derived files, on this machine only.
var _cache_dir := ""
# Raised when the exporter's output changes (models kept on the disk are then read again).
# 2: jewelry, eyes, makeup, markings, the eye shadow blended. 3: hair coloured at its alpha's size.
# 4: a texture with no level within the size limit gives its smallest (the hero's eyes in play).
const CACHE_REVISION := 4
# The kept models' file ending. Changed (not the revision, which would also drop the kept films
# and answers) when the exporter's models change: "glbz" held every picture as a PNG; in "glb2z"
# the pictures the exporter does not change are the game's own blocks; "glb3z": a crystal's mask
# does not glow and an empty shell over a face is left out (docs/07 A9i, A9j); "glb5z": a light has its own
# colour (A9l; "glb4z" was only tried).
# "glb6z": effects' shells left out, a surface's own "color", a light's gradient (A9e, A9l, A9m).
# "glb7z": vfx_ parts are drawn by their masks and gradients (A9n), opaque ones without a mask too (A9e).
# "glb8z": a light has its record's colour and texture multiplier (A9k); what an effect's record leaves out is its
# shader's own default, and the noise multipliers move its colour too (A9n); a mask of zones gets the zones' colours (A9o).
# "glb9z": an effect is known by its record's values too, not only by its shader's name (A9e).
# "glb10z": ambient occlusion, roughness and metalness are pictures of their own, blocks with their smaller levels.
# "glb11z": roads and other sheets on the ground fade by their mask (A9p).
const GLB_KEPT := ".glb11z"


func cache_dir() -> String:
	if _cache_dir == "":
		var ver := "unknown"
		var f := FileAccess.open(game_dir.path_join(".build.info"), FileAccess.READ)
		if f != null:
			var head := f.get_line().split("|")
			var row := f.get_line().split("|")
			for i in head.size():
				if head[i].begins_with("Version!") and i < row.size() and row[i] != "":
					ver = row[i]
		_plain_dir = "user://cache/%s_r%d" % [ver.validate_filename(), CACHE_REVISION]
		DirAccess.make_dir_recursive_absolute(_plain_dir)
		var dir := _plain_dir
		if Mods.fingerprint() != "":
			dir += "_m" + Mods.fingerprint()   # what is made with mods is not used without them
			DirAccess.make_dir_recursive_absolute(dir)
		_cache_dir = dir
	return _cache_dir


# Where the models and films are kept: those made without mods serve too while the mods that are on
# change neither (mods.gd plain_models: texts, powers, quests ...). Asked after the game is opened.
var _plain_dir := ""
func models_dir() -> String:
	var dir := cache_dir()
	return _plain_dir if Mods.plain_models() else dir


# The models kept by earlier versions go, once in a run, after the hero may go (old_models.gd).
const OldModels = preload("res://viewer/old_models.gd")
var _old_models = null
func drop_old_models() -> void:
	if _old_models == null:
		_old_models = OldModels.new(GLB_KEPT)
		_old_models.run(self)


# Where a model's GLB is kept. One moved by textures (docs/10_actors.md M18c) has a mark more, for its pieces became bones
# of their own, or its frames shapes of the mesh (M18d): so those few models alone are made anew. Raise the mark when vat.cpp makes the bones another way.
const VAT_KEPT := "_vat2"
# The same for one with a part that is no longer drawn: the light round a thing pointed at, a rim in the ground's picture
# (docs/07_appearances.md A9h). Asked only of a model an earlier version may have kept.
const BARE_KEPT := "_a9h"
# The same for one with a see-through surface whose edges its vertices fade, or a fog's (A9q).
const FADE_KEPT := "_a9q"
func _glb_path(key: String, from = null) -> String:
	var st = from if from != null else storage      # (`from`: a reader of its own, for a thread beside the worker)
	var p := key.split("_")      # "s_<appearance>_<look>_<lod>_<textures' size>"
	if p.size() == 5 and p[0] == "s" and st != null and st.has_method("vat_moves"):
		var app := int(p[1])
		if kept_flag("vat_kinds_%d" % app, func(): return st.vat_moves(app)):
			key += VAT_KEPT
		var had := models_dir().path_join(key.validate_filename() + GLB_KEPT)
		if st.has_method("has_mark_or_ground") and FileAccess.file_exists(had) and kept_flag("bare_%d" % app, func(): return st.has_mark_or_ground(app)):
			key += BARE_KEPT
		had = models_dir().path_join(key.validate_filename() + GLB_KEPT)
		if st.has_method("has_faded_surface") and FileAccess.file_exists(had) and kept_flag("fade_%d" % app, func(): return st.has_faded_surface(app)):
			key += FADE_KEPT
	return models_dir().path_join(key.validate_filename() + GLB_KEPT)


# A file of ours is written beside its place and put there whole: two threads keep models and values, and one read what the
# other was still writing. Two that make the same write the same.
func _keep(path: String, b: PackedByteArray) -> void:
	var part := "%s.%d.part" % [path, OS.get_thread_caller_id()]
	var w := FileAccess.open_compressed(part, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if w == null:
		return
	w.store_buffer(b)
	w.close()
	if DirAccess.rename_absolute(part, path) != OK:      # (somebody reads the one there)
		DirAccess.remove_absolute(part)


# A model's GLB by `key`: from the disk when kept, else `make` (on the worker, or on a thread with the reader `from`) and kept.
func glb_cached(key: String, make: Callable, from = null) -> PackedByteArray:
	var path := _glb_path(key, from)
	var tp := Time.get_ticks_usec()
	if FileAccess.file_exists(path):
		var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
		if f != null:
			var b := f.get_buffer(f.get_length())
			if not b.is_empty():
				prof("models: kept on the disk, read", tp)
				return b
	var glb: PackedByteArray = make.call()
	prof("models: made from the game's files", tp)
	if not glb.is_empty():
		_keep(path, glb)
	return glb


# --- timing (ours, for the load report): time summed by stage, from any thread ---
# `Game.prof("scene worker: layouts", t0)` adds the time since t0 (Time.get_ticks_usec()) to that
# stage; prof_dump prints the stages whose name starts with `prefix`, the longest first, and
# forgets them. A frame over STALL_MS in play is printed with what the scene said it was doing.
const STALL_MS := 100.0   # ours
var _prof := {}
var _prof_mutex := Mutex.new()
var stall_watch := false   # set by a scene once its world stands
var _stall_t0 := 0
var _stall_last := 0
var stalls := []           # [seconds since the watch began, ms]


func prof(tag: String, t0: int) -> void:
	var d := Time.get_ticks_usec() - t0
	_prof_mutex.lock()
	var e: Array = _prof.get(tag, [0, 0])
	_prof[tag] = [int(e[0]) + d, int(e[1]) + 1]
	_prof_mutex.unlock()


# A step on the main thread that took over SLOW_MS (ours) is printed; returns the time now, for the next.
const SLOW_MS := 30.0
func slow(what: String, t0: int) -> int:
	var now := Time.get_ticks_usec()
	if (now - t0) / 1000.0 > SLOW_MS:
		print("slow: %s, %.0f ms" % [what, (now - t0) / 1000.0])
	return now


# A part of the frame's own work on the main thread since t0, for a stall's line; the time now.
const PART_TOLD := 5.0   # ours, ms: a shorter part is not named
var _parts := {}
var part_sums = null       # part -> microseconds, while frame_report.gd gathers them (a Dictionary)
func part(what: String, t0: int) -> int:
	var now := Time.get_ticks_usec()
	if part_sums is Dictionary:
		part_sums[what] = int(part_sums.get(what, 0)) + now - t0
	if stall_watch and now - t0 > 500:
		_parts[what] = int(_parts.get(what, 0)) + now - t0
	return now


func _parts_told() -> String:
	var keys := _parts.keys().filter(func(k): return _parts[k] >= PART_TOLD * 1000.0)
	keys.sort_custom(func(a, b): return _parts[a] > _parts[b])
	return "" if keys.is_empty() else "; of it " + ", ".join(keys.map(func(k): return "%s %.0f" % [k, _parts[k] / 1000.0]))


func prof_dump(prefix: String) -> void:
	_prof_mutex.lock()
	var rows := []
	for k: String in _prof.keys():
		if k.begins_with(prefix):
			rows.append([int(_prof[k][0]), k, int(_prof[k][1])])
			_prof.erase(k)
	_prof_mutex.unlock()
	rows.sort_custom(func(a, b): return a[0] > b[0])
	var lines := PackedStringArray()      # one print for all: each goes to the file by itself, 25 of them took 0.17 s
	for r in rows:
		lines.append("prof: %-44s %8.1f ms  x%d" % [r[1], r[0] / 1000.0, r[2]])
	if not lines.is_empty():
		print("\n".join(lines))


# For checks (--quit-after): the nodes outside the tree with nobody over them, counted by class and
# by what made them, with how many mesh nodes each kind holds. The engine lists them in its debug
# builds only. (Freeing them all when the game closes was tried against the crash at the end of a
# session and is not done: some belong to the engine's own objects.)
func orphans_report() -> void:
	var kinds := {}
	for id in Node.get_orphan_node_ids():
		var n := instance_from_id(id) as Node
		if n == null or n.get_parent() != null:
			continue
		var sc: Script = n.get_script()
		var key := "%s %s%s" % [n.get_class(), sc.resource_path.get_file() if sc != null else "", " (made on the worker)" if _made_nodes.has(id) else ""]
		var e: Array = kinds.get(key, [0, 0, String(n.name)])
		e[0] += 1
		e[1] += 1 if n is GeometryInstance3D else 0
		kinds[key] = e
	for key in kinds:
		print("orphans: %d x %s, %d drawn themselves, e.g. \"%s\"" % [kinds[key][0], key, kinds[key][1], kinds[key][2]])


func watch_stalls(on: bool) -> void:
	if on and not stall_watch:
		_stall_t0 = Time.get_ticks_usec()
		_stall_last = 0
		if not RenderingServer.frame_pre_draw.is_connected(_draw_begins):
			RenderingServer.frame_pre_draw.connect(_draw_begins)
			RenderingServer.frame_post_draw.connect(_draw_ends)
			get_tree().process_frame.connect(_idle_begins)
		stalls = []
	elif not on and stall_watch:
		stall_report()
	stall_watch = on


const STALL_TOLD := 300.0   # ours, ms: a longer stall says what the engine counted
var _pipelines := 0
# The drawing pipelines the engine compiled so far (a material's or a mesh's first drawing).
func _pipelines_made() -> int:
	var n := 0
	for m in [Performance.PIPELINE_COMPILATIONS_CANVAS, Performance.PIPELINE_COMPILATIONS_MESH, Performance.PIPELINE_COMPILATIONS_SURFACE,
			Performance.PIPELINE_COMPILATIONS_DRAW, Performance.PIPELINE_COMPILATIONS_SPECIALIZATION]:
		n += int(Performance.get_monitor(m))
	return n


func stall_report() -> void:
	var worst := 0.0
	var sum := 0.0
	for s in stalls:
		worst = maxf(worst, s[1])
		sum += s[1]
	print("stalls: %d frames over %.0f ms in %.0f s of play, %.0f ms in all, the longest %.0f ms" % [stalls.size(), STALL_MS,
		(Time.get_ticks_usec() - _stall_t0) / 1e6, sum, worst])


func _process(_delta: float) -> void:
	if not stall_watch:
		return
	var now := Time.get_ticks_usec()
	if _stall_last > 0 and (now - _stall_last) / 1000.0 > STALL_MS:
		var ms := (now - _stall_last) / 1000.0
		stalls.append([(now - _stall_t0) / 1e6, ms])
		var made := _pipelines_made()
		var why := _parts_told()
		if ms >= STALL_TOLD and _draw_from >= _stall_last and _draw_to >= _draw_from:
			why += " (scripts and what they put off %.0f ms, %.0f of them waiting for the worker, %d reads beside it; drawing %.0f ms, %d pipelines compiled, textures %+.1f MB; after it input and physics %.0f ms, scripts that waited for the frame %.0f ms)" % [
				(_draw_from - _stall_last) / 1000.0, _frame_waited, _frame_beside, (_draw_to - _draw_from) / 1000.0, made - _pipelines,
				(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) - _texture_mem) / 1048576.0, (maxi(_idle_from, _draw_to) - _draw_to) / 1000.0, (now - maxi(_idle_from, _draw_to)) / 1000.0]
		print("stall: %.0f ms at %.1f s%s" % [ms, (now - _stall_t0) / 1e6, why])
	_stall_last = now
	_frame_waited = 0.0
	_frame_beside = 0
	_parts = {}
	_pipelines = _pipelines_made()
	_texture_mem = Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)


# Of the frame under way, for a stall's line: when its drawing began and ended, how long the scripts
# waited for the worker, how many reads they did beside it.
var _draw_from := 0
var _draw_to := 0
var _idle_from := 0      # when the scripts that wait for the frame (await process_frame) were let go on
var _frame_waited := 0.0
var _frame_beside := 0
var _texture_mem := 0.0
func _draw_begins() -> void:
	_draw_from = Time.get_ticks_usec()


func _idle_begins() -> void:
	_idle_from = Time.get_ticks_usec()


func _draw_ends() -> void:
	_draw_to = Time.get_ticks_usec()


# Several models' kept GLBs at once, read on the pool's threads (no game file is touched: 900
# kept models took 10 to 30 s one after another). Empty where none is kept: glb_cached makes it.
func glbs_kept(keys: Array) -> Array:
	var tp := Time.get_ticks_usec()
	var paths := keys.map(func(k): return _glb_path(String(k)))      # (here: it may read the game's files)
	prof("models: where they are kept", tp)
	var out := []
	out.resize(keys.size())
	tp = Time.get_ticks_usec()
	var id := WorkerThreadPool.add_group_task(func(i: int):
		var path: String = paths[i]
		var b := PackedByteArray()
		if FileAccess.file_exists(path):
			var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
			if f != null:
				b = f.get_buffer(f.get_length())
		out[i] = b, keys.size())
	WorkerThreadPool.wait_for_group_task_completion(id)
	prof("models: kept on the disk, read together", tp)
	return out


# What we worked out of the game's records, kept on the disk like the models (ours, this machine
# only): <key>.varz holds a value without objects; `make` gives it the first time.
func kept_var(key: String, make: Callable):
	var path := cache_dir().path_join(key.validate_filename() + ".varz")
	if FileAccess.file_exists(path):
		var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
		if f != null:
			var b := f.get_buffer(f.get_length())
			var had = bytes_to_var(b) if not b.is_empty() else null
			if had != null:      # (null: a file cut short, the game was closed while it was written; made again)
				return had
	var v = make.call()
	_keep(path, var_to_bytes(v))
	return v


# As kept_var, for what may be worked out another way later: the value is kept with `mark`, and one kept under another mark
# is made again in its place. One with nothing in it ({}, []) is not kept: the read may have failed.
func kept_as(key: String, mark: String, make: Callable):
	var path := cache_dir().path_join(key.validate_filename() + ".varz")
	if FileAccess.file_exists(path):
		var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
		if f != null:
			var b := f.get_buffer(f.get_length())
			var had = bytes_to_var(b) if not b.is_empty() else null
			if had is Array and had.size() == 2 and had[0] is String and had[0] == mark:
				return had[1]
	var v = make.call()
	if (v is Dictionary or v is Array) and v.is_empty():
		return v
	_keep(path, var_to_bytes([mark, v]))
	return v


# A mark for kept_as: of the scripts (of viewer/) that work the value out, so that a changed script makes it again.
var _code_marks := {}
var _code_lock := Mutex.new()
func code_mark(scripts: Array) -> String:
	var k := "|".join(scripts)
	_code_lock.lock()
	if not _code_marks.has(k):
		var all := ""
		for s in scripts:
			for end in [".gd", ".gdc"]:   # (an exported game has the second)
				if FileAccess.file_exists("res://viewer/" + String(s) + end):
					all += FileAccess.get_md5("res://viewer/" + String(s) + end)
		_code_marks[k] = all.md5_text()
	var mark: String = _code_marks[k]
	_code_lock.unlock()
	return mark


# A picture as a value kept_var can keep, and back (null for none).
func img_pack(img: Image) -> Dictionary:
	if img == null or img.is_empty():
		return {}
	return {"w": img.get_width(), "h": img.get_height(), "mips": img.has_mipmaps(), "format": img.get_format(), "data": img.get_data()}


func img_unpack(d) -> Image:
	if not (d is Dictionary) or (d as Dictionary).is_empty():
		return null
	return Image.create_from_data(int(d.w), int(d.h), bool(d.mips), int(d.format), d.data)


# Yes-or-no answers about records (is this material of that shader?), kept in one file: flags.json.
var _flags := {}
var _flags_read := false
var _flags_new := false
var _flags_mutex := Mutex.new()
func kept_flag(key: String, make: Callable) -> bool:
	_flags_mutex.lock()
	if not _flags_read:
		_flags_read = true
		var path := cache_dir().path_join("flags.json")
		var v = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
		if v is Dictionary:
			_flags = v
	var known := _flags.has(key)
	var val := bool(_flags.get(key, false))
	_flags_mutex.unlock()
	if known:
		return val
	val = bool(make.call())
	_flags_mutex.lock()
	_flags[key] = val
	_flags_new = true
	_flags_mutex.unlock()
	return val


## What kept_flag knows of `key` without working it out: 1, 0, or -1 when it is not known.
func flag_known(key: String) -> int:
	return int(kept_flag(key, func(): return false)) if _has_flag(key) else -1


func _has_flag(key: String) -> bool:
	_flags_mutex.lock()
	var has := _flags_read and _flags.has(key)
	_flags_mutex.unlock()
	return has


## A model's bytes when they are on the disk and that can be told without the game's files, else none. From any thread.
func glb_beside(key: String) -> PackedByteArray:
	var p := key.split("_")
	if p.size() != 5 or not storage.has_method("vat_moves"):
		return PackedByteArray()
	if flag_known("vat_kinds_%d" % int(p[1])) < 0:
		return PackedByteArray()
	for f in [["has_mark_or_ground", "bare_"], ["has_faded_surface", "fade_"]]:
		if storage.has_method(f[0]) and flag_known(f[1] + p[1]) < 0:
			return PackedByteArray()
	var path := _glb_path(key)
	if not FileAccess.file_exists(path):
		return PackedByteArray()
	var tp := Time.get_ticks_usec()
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	var b := f.get_buffer(f.get_length()) if f != null else PackedByteArray()
	prof("models: kept on the disk, read beside the worker", tp)
	return b


## Whether kept_var has `key` on the disk.
func var_known(key: String) -> bool:
	return FileAccess.file_exists(cache_dir().path_join(key.validate_filename() + ".varz"))


func save_flags() -> void:
	_flags_mutex.lock()
	if _flags_new:
		_flags_new = false
		var f := FileAccess.open(cache_dir().path_join("flags.json"), FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(_flags))
	_flags_mutex.unlock()


func native_missing() -> bool:
	return storage == null


## What the folder `dir` lacks to be the game's, "" when it has all that is read from it (setup.ps1 Get-Missing asks the same).
static func missing_in(dir: String) -> String:
	var pl := OS.get_locale_language() == "pl"
	if dir.strip_edges() == "":
		return "nie podano katalogu" if pl else "no folder given"
	if not DirAccess.dir_exists_absolute(dir):
		return "nie ma takiego katalogu" if pl else "there is no such folder"
	var info := dir.path_join(".build.info")
	var data := dir.path_join("Data/data")
	if not FileAccess.file_exists(info):
		return "brakuje w nim pliku .build.info" if pl else "no .build.info in it"
	if not DirAccess.dir_exists_absolute(data):
		return "brakuje w nim katalogu Data/data" if pl else "no Data/data in it"
	var files := DirAccess.get_files_at(data)
	if not Array(files).any(func(f: String): return f.ends_with(".idx")):
		return "w Data/data brakuje plików indeksu (*.idx)" if pl else "no index files (*.idx) in Data/data"
	if not Array(files).any(func(f: String): return f.begins_with("data.")):
		return "w Data/data brakuje archiwów (data.000, ...)" if pl else "no archives (data.000, ...) in Data/data"
	if not FileAccess.file_exists(dir.path_join("Diablo IV.exe")) and not FileAccess.get_file_as_string(info).contains("fenris"):
		return "to katalog innej gry" if pl else "it belongs to another game"
	return ""


## Opens `dir` (and the definitions, when known) on a thread; `opened` follows.
func open(dir: String) -> void:
	if storage == null or busy:
		return
	game_dir = dir
	run(func():
		var t := Time.get_ticks_msec()
		var ok: bool = storage.open(dir)
		var t1 := Time.get_ticks_msec()
		var t2 := t1
		var msg := ""
		var defs_ok := false
		if not ok:
			msg = "Cannot open: " + storage.get_error()
		else:
			storage.set_locale(locale)
			if defs_path != "":
				defs_ok = storage.load_definitions(defs_path)
				t2 = Time.get_ticks_msec()
				if not defs_ok:
					msg = "Definitions: " + storage.get_error()
				else:
					if storage.has_method("set_season"):
						storage.set_season(Rules.text("vendors.season", "Eternal"))
					# once for every version of the game: what we work out from its files
					AttributeTable.path(storage)
					AttributeTable.file_index(storage)
					PowerLines.path(storage, locale)
			else:
				msg = "No definitions (--defs= or SW_DEFS): records, texts and models are off."
			# after the two files above, which describe the game itself
			if not Mods.on().is_empty():
				var wrong := Mods.lay(storage, locale)
				Mods.drop_old_kept("user://cache", cache_dir().get_file(), Rules.whole("mods.kept_sets", 2))
				if not wrong.is_empty():
					msg = "Mods: " + "; ".join(wrong)
		print("game: opened, ms: its files %d, definitions %d, the rest %d" % [t1 - t, t2 - t1, Time.get_ticks_msec() - t2])
		return [ok, defs_ok, msg],
		func(r):
			is_open = r[0]
			has_definitions = r[1]
			opened.emit(r[0], r[2]))


## Runs `work` on a thread, then `done.call(result)` on the main thread. One job at a time:
## returns false when another is running.
func run(work: Callable, done: Callable = Callable()) -> bool:
	if busy:
		return false
	wanted = false
	_job_from = _asked_from(1)
	_job_t = Time.get_ticks_msec()
	if not ground_asks:
		_kept_since = _job_t
	busy = true
	busy_changed.emit(true)
	_thread = Thread.new()
	_thread.start(func():
		# the storage serves one thread at a time: reads from elsewhere while this job runs are
		# reported (_read_beside_worker)
		var watched: bool = storage != null and storage.has_method("worker_reads")
		if watched:
			storage.worker_reads(true)
		var r = work.call()
		if watched:
			storage.worker_reads(false)
		_unclaimed = r
		_finish.call_deferred(r, done))
	return true


## The same for what is asked once and must not be lost: when the worker is taken, asked again as each job ends while `asker` is
## in the tree (first_turn: looked at each frame, others who look too were often there first). (A world loaded in play asked for its list while the worker ended a job of the world before: refused,
## it was never asked again, and the loading picture stayed for good.)
func run_soon(asker: Node, work: Callable, done: Callable = Callable()) -> void:
	while is_instance_valid(asker) and not asker.is_queued_for_deletion() and not run(work, done):
		wanted = true
		if _busy:
			await first_turn
		else:      # (kept for the ground: no job's end may come)
			await get_tree().process_frame


## A request that was refused (`ask` runs something and asks for itself again when it is refused): run again as soon as the
## worker is free (first_turn). Asked again every half second it met the worker free by chance only, and beside
## the reading of the world that took minutes. Refused though the worker is free (what it needs does not stand yet): after
## `every` seconds. Nothing once `asker` has gone.
func ask_again(asker: Node, ask: Callable, every := 0.5) -> void:
	if worker_free():
		await get_tree().create_timer(every).timeout
	else:
		while not worker_free():
			if not is_instance_valid(asker) or asker.is_queued_for_deletion():
				return
			wanted = true
			if _busy:
				await first_turn
			else:
				await get_tree().process_frame
	if is_instance_valid(asker) and not asker.is_queued_for_deletion():
		ask.call()


# `busy` turned round, without asking for the worker's turn.
func worker_free() -> bool:
	return not _busy and not _kept_from_others()


# ---- the worker kept for the ground ----
# While the hero comes to ground that does not stand (scenes.gd _ground_near) the worker is busy to all but the ground's own
# work, between its jobs too: one job of others there held a chunk back for 17 s. For KEPT_S at the most: then one job of
# others is let in, whoever comes first, and it is kept again. Ours.
var KEPT_S: float:
	get: return Rules.num("load.ground_alone_s", 4.0)
const KEPT_STALE := 1000       # ours, ms: whoever keeps it says so each frame; no word this long and it is anybody's
var ground_asks := false       # who asks now is the ground (scenes.gd _reads_tick)
var _kept := false
var _kept_since := 0           # ms: since then no job of others was let in
var _kept_told := 0            # ms: the last word


func _kept_from_others() -> bool:
	if not _kept or ground_asks or OS.get_thread_caller_id() != OS.get_main_thread_id():
		return false
	var now := Time.get_ticks_msec()
	return now - _kept_told < KEPT_STALE and now - _kept_since < KEPT_S * 1000.0


func keep_for_ground(on: bool) -> void:
	var now := Time.get_ticks_msec()
	_kept_told = now
	if on == _kept:
		return
	_kept = on
	if on:
		_kept_since = now
	elif not _busy:      # those refused meanwhile wait for a job's end
		first_turn.emit()
		busy_changed.emit(false)


# The worker's last jobs: [who gave it, ms when it began, ms it took], for the log.
const JOBS_KEPT := 300
var _jobs := []
var _job_t := 0


## What the worker did since `from` (ms) but for the jobs of the functions `mine`: who had it, how often and for how long,
## the longest first.
func jobs_told(from: int, mine: Array) -> String:
	var by := {}
	for j in _jobs:
		if int(j[1]) + int(j[2]) < from or mine.any(func(f): return String(j[0]).ends_with(" " + f)):
			continue
		var e: Array = by.get_or_add(j[0], [0, 0, 0])
		e[0] += 1
		e[1] += int(j[2])
		e[2] = maxi(e[2], int(j[2]))
	var keys := by.keys()
	keys.sort_custom(func(x, y): return by[x][1] > by[y][1])
	return "nobody" if keys.is_empty() else ", ".join(keys.slice(0, 8).map(func(k): return "%s x%d %d ms (longest %d)" % [k, by[k][0], by[k][1], by[k][2]]))


# Waits until the worker's job in flight has ended (its `done` still comes, deferred). A view that
# leaves the tree calls it first: the job runs the view's own code and makes nodes for it, and the
# view freed under it took the engine down when the game was closed in play.
func wait_worker() -> void:
	wanted = true   # a job of stretches ends after the one under way
	if _thread != null and _thread.is_started():
		var ts := Time.get_ticks_usec()
		load("res://viewer/pool.gd").serve_until(func(): return not _thread.is_alive())
		_thread.wait_to_finish()
		var ms := (Time.get_ticks_usec() - ts) / 1000.0
		_frame_waited += ms
		if ms > SLOW_MS:
			print("slow: the picture stood %.0f ms for the worker's job of %s; who waited: %s" % [ms, _job_from, _asked_from(3)])
		_thread = Thread.new()   # joined: _finish and _exit_tree have nothing to wait for


# A script read the storage on the main thread while the worker's job ran (SwStorage watch_reads):
# said once per place in the scripts, with how often at the game's end. Such a read took the game
# down more than once (exit code 139: the vendors' warm-up, the music's read ahead, the
# inventory's look reader); it belongs on the worker (run) or behind `if not Game.busy`.
var _beside_worker := {}   # "file:line function" -> times
func _read_beside_worker() -> void:
	var where := "?"
	var via := []
	for f in get_stack():
		if String(f.source).ends_with("game.gd"):
			continue
		var at := "%s:%d %s" % [String(f.source).get_file(), int(f.line), String(f.function)]
		if where == "?":
			where = at
		elif via.size() < 3:
			via.append(at)
	_frame_beside += 1
	if _beside_worker.has(where):
		_beside_worker[where] += 1
		return
	_beside_worker[where] = 1
	print("storage: read on the main thread while the worker reads: %s%s" % [where, (" < " + " < ".join(via)) if not via.is_empty() else ""])


func reads_beside_worker_report() -> void:
	if storage == null or not storage.has_method("foreign_reads") or int(storage.foreign_reads()) == 0:
		return
	print("storage: %d reads beside the worker in this run, from %d places on the main thread:" % [int(storage.foreign_reads()), _beside_worker.size()])
	for k in _beside_worker:
		print("  %6d  %s" % [int(_beside_worker[k]), k])


func _finish(result, done: Callable) -> void:
	_unclaimed = null
	if _thread != null and _thread.is_started():
		_thread.wait_to_finish()
	_thread = null
	var whose := _job_from      # (whoever takes the worker below puts his own there)
	busy = false
	_jobs.append([whose, _job_t, Time.get_ticks_msec() - _job_t])
	if _jobs.size() > JOBS_KEPT:
		_jobs.pop_front()
	first_turn.emit()
	busy_changed.emit(false)
	if done.is_valid():
		var ts := Time.get_ticks_usec()
		done.call(result)
		part("taken from the worker's job of " + whose, ts)


# What a job made that nobody took (the game was closed while it ran): the nodes in it are freed.
# Models' nodes are made on the worker; left alone at the end they took the engine down with them
# (instances outliving their meshes).
var _unclaimed = null
# Nodes made on the worker (models, ground fields), by instance id: those still outside the tree
# when the game closes are freed (a job in flight leaves them with nobody).
var _made_nodes := {}
var _made_mutex := Mutex.new()
func made_node(n: Node) -> void:
	_made_mutex.lock()
	_made_nodes[n.get_instance_id()] = true
	_made_mutex.unlock()


static func _free_nodes(v) -> void:
	if v is Node:
		if is_instance_valid(v) and not (v as Node).is_inside_tree() and (v as Node).get_parent() == null:
			(v as Node).free()
	elif v is Array:
		for x in v:
			_free_nodes(x)
	elif v is Dictionary:
		for x in (v as Dictionary).values():
			_free_nodes(x)


func _exit_tree() -> void:
	print("game: closing")
	reads_beside_worker_report()
	wanted = true
	if _thread != null and _thread.is_started():
		_thread.wait_to_finish()
	_free_nodes(_unclaimed)
	_unclaimed = null
	for id in _made_nodes:
		if is_instance_id_valid(id):
			var n := instance_from_id(id) as Node
			# (one with a parent goes with it: at the end every node is outside the tree)
			if n != null and not n.is_inside_tree() and n.get_parent() == null:
				n.free()
	_made_nodes = {}
	var tasks: int = load("res://viewer/pool.gd").end()      # (before the statics: it keeps its tasks in one)
	if tasks > 0:
		print("game: %d tasks of the pool waited for" % tasks)
	# (loaded here: let_go.gd walks the scripts, this one too)
	print("game: %d static variables emptied" % load("res://viewer/let_go.gd").statics())
	print("game: closed")


# --- audio (12 M): the Music and SFX buses, their levels kept between runs ---
var _music_player: AudioStreamPlayer = null
var _sfx_player: AudioStreamPlayer = null

# The Music and SFX buses (children of Master) and the saved levels. Called once, from the menu.
func setup_audio() -> void:
	for b in ["Music", "SFX"]:
		if AudioServer.get_bus_index(b) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, b)
			AudioServer.set_bus_send(i, "Master")
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), music_volume_db())
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFX"), sfx_volume_db())


func music_volume_db() -> float:
	return float(settings.get_value("audio", "music", 0.0))


func sfx_volume_db() -> float:
	return float(settings.get_value("audio", "sfx", 0.0))


func set_music_volume_db(v: float) -> void:
	settings.set_value("audio", "music", v)
	settings.save(SETTINGS_PATH)
	if AudioServer.get_bus_index("Music") >= 0:
		AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), v)


func set_sfx_volume_db(v: float) -> void:
	settings.set_value("audio", "sfx", v)
	settings.save(SETTINGS_PATH)
	if AudioServer.get_bus_index("SFX") >= 0:
		AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFX"), v)


# Plays an Ogg Vorbis stream on the Music bus (looping). A null/empty stream is ignored.
func play_music(ogg: PackedByteArray, loop := true) -> void:
	if ogg.is_empty():
		return
	var stream := AudioStreamOggVorbis.load_from_buffer(ogg)
	if stream == null:
		return
	stream.loop = loop
	if _music_player == null:
		_music_player = AudioStreamPlayer.new()
		_music_player.bus = "Music"
		add_child(_music_player)
	_music_player.stream = stream
	_music_player.play()


# Plays a short Ogg Vorbis stream on the SFX bus (one-shot).
func play_sfx(ogg: PackedByteArray) -> void:
	if ogg.is_empty():
		return
	var stream := AudioStreamOggVorbis.load_from_buffer(ogg)
	if stream == null:
		return
	if _sfx_player == null:
		_sfx_player = AudioStreamPlayer.new()
		_sfx_player.bus = "SFX"
		add_child(_sfx_player)
	_sfx_player.stream = stream
	_sfx_player.play()
