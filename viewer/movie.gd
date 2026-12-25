extends RefCounted
const Rules = preload("res://viewer/rules.gd")
# A movie of the game's (MovieDefinition, group 102; its picture is the record's child file 0, a
# Bink 2 file) as frames we can show on any system.
#
# The file's format is closed: the only reader is the game's own video library (bink2w64.dll in
# the game's folder), used through the native SwMovie. So a movie is read ONCE, frame by frame,
# into a cache file of our own (JPEG frames at half size), and played from that cache; playing
# needs neither the library nor the movie again. Where the library cannot be loaded (another
# system than Windows, a missing file) and no cache was made, the movie is left out and the
# cutscene goes on without it. A cache made on Windows plays on any system.
#
# Ours: the cache's form; the size (rule movie.shrink) and the JPEG quality (movie.jpeg_quality).

const MAGIC := "SWMOVIE1"


static func cache_path(movie: int) -> String:
	return Game.models_dir().path_join("movie_%d_%d.swm" % [movie, Rules.whole("movie.shrink", 2)])


# Worker: the cache of the movie, made when missing. {} when the movie cannot be had;
# else {path, frames, fps, width, height}.
static func ensure(storage, movie: int) -> Dictionary:
	var path := cache_path(movie)
	var head := read_head(path)
	if not head.is_empty():
		return head
	if not ClassDB.class_exists("SwMovie"):
		print("movie: %d left out: the native reader is not built" % movie)
		return {}
	var lib := String(Game.game_dir).path_join("bink2w64.dll")
	if not FileAccess.file_exists(lib):
		print("movie: %d left out: the game's video library is not at %s" % [movie, lib])
		return {}
	var child := "base/child/%d-0" % movie
	var bytes: PackedByteArray = storage.read(child)
	if bytes.size() < 64 or bytes.slice(0, 3).get_string_from_ascii() != "KB2":
		print("movie: %d left out: no Bink 2 file at %s (%d bytes)" % [movie, child, bytes.size()])
		return {}
	var tmp := Game.models_dir().path_join("movie_%d.bk2" % movie)
	var tf := FileAccess.open(tmp, FileAccess.WRITE)
	if tf == null:
		return {}
	tf.store_buffer(bytes)
	tf.close()
	bytes = PackedByteArray()
	var t0 := Time.get_ticks_msec()
	var m = ClassDB.instantiate("SwMovie")
	if not m.open(ProjectSettings.globalize_path(lib), ProjectSettings.globalize_path(tmp), Rules.whole("movie.shrink", 2)):
		print("movie: %d left out: %s" % [movie, m.get_error()])
		DirAccess.remove_absolute(tmp)
		return {}
	var w: int = m.get_width()
	var h: int = m.get_height()
	var n: int = m.get_frames()
	var fps: float = m.get_fps()
	var part := path + ".part"
	var f := FileAccess.open(part, FileAccess.WRITE)
	if f == null:
		m.close()
		return {}
	# head: magic, width, height, frames, fps, then each frame's offset (and the end), then the frames
	f.store_buffer(MAGIC.to_ascii_buffer())
	f.store_32(w)
	f.store_32(h)
	f.store_32(n)
	f.store_float(fps)
	var table_at := f.get_position()
	for i in n + 1:
		f.store_64(0)
	var offsets := PackedInt64Array()
	for i in n:
		var px: PackedByteArray = m.next_frame()
		if px.size() != w * h * 4:
			n = i
			break
		var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, px)
		img.convert(Image.FORMAT_RGB8)
		offsets.append(f.get_position())
		f.store_buffer(img.save_jpg_to_buffer(Rules.num("movie.jpeg_quality", 0.85)))
	offsets.append(f.get_position())
	f.seek(table_at)
	for o in offsets:
		f.store_64(o)
	if n != m.get_frames():   # cut short: the head tells how many there are
		f.seek(MAGIC.length() + 8)
		f.store_32(n)
	f.close()
	m.close()
	DirAccess.remove_absolute(tmp)
	if n <= 0:
		DirAccess.remove_absolute(part)
		return {}
	DirAccess.rename_absolute(part, path)
	print("movie: %d read into %s: %d frames of %dx%d at %.1f a second, %d ms" % [movie, path.get_file(), n, w, h, fps, Time.get_ticks_msec() - t0])
	return read_head(path)


static func read_head(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < 32 or f.get_buffer(MAGIC.length()).get_string_from_ascii() != MAGIC:
		return {}
	var d := {"path": path, "width": int(f.get_32()), "height": int(f.get_32()), "frames": int(f.get_32()), "fps": f.get_float()}
	if d.frames <= 0 or d.fps <= 0.0 or f.get_length() < f.get_position() + (int(d.frames) + 1) * 8:
		return {}
	return d


# --- playing -------------------------------------------------------------------------------

var info := {}
var _file: FileAccess = null
var _offsets := PackedInt64Array()
var _shown := -1
var texture: ImageTexture = null


func open(p_info: Dictionary) -> bool:
	info = p_info
	_file = FileAccess.open(String(info.get("path", "")), FileAccess.READ)
	if _file == null:
		return false
	_file.seek(MAGIC.length() + 16)
	for i in int(info.frames) + 1:
		_offsets.append(_file.get_64())
	return true


func length() -> float:
	return float(info.get("frames", 0)) / maxf(0.001, float(info.get("fps", 30.0)))


# The frame of time `at` (seconds from the movie's start) into `texture`; false past the end.
func show(at: float) -> bool:
	var i := int(floor(at * float(info.fps)))
	if _file == null or i < 0 or i >= int(info.frames):
		return false
	if i == _shown:
		return true
	_file.seek(_offsets[i])
	var img := Image.new()
	if img.load_jpg_from_buffer(_file.get_buffer(_offsets[i + 1] - _offsets[i])) != OK:
		return true
	if texture == null:
		texture = ImageTexture.create_from_image(img)
	else:
		texture.update(img)
	_shown = i
	return true
