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
# A film of 8 min 41 s (821947, in 701399) took 531 s to read, and the game's worker stood for all of it. So the reading has a
# thread of its own, which lets the engine's pool make the JPEGs, BATCH of them at once, and the film is shown while it is
# read: once enough of it is there that the reading will not be caught up with (ready). Its frames are read from the unfinished
# file as they come. Left before its end, the reading goes on by one thread alone, and the next time the film is there.
#
# Ours: all of that; the cache's form; the size (rule movie.shrink) and the JPEG quality (movie.jpeg_quality).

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
	# begun in this run and not at its end, or at its end and still under its first name
	if _making.has(movie):
		var mk: Maker = _making[movie]
		mk.watched = true
		while not mk.ready():
			OS.delay_msec(20)
		head = read_head(path)
		if not head.is_empty() or mk.stop:
			return head
		if mk.frames > 0 and FileAccess.file_exists(path + ".part"):
			return mk.info()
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
	var m = ClassDB.instantiate("SwMovie")
	if not m.open(ProjectSettings.globalize_path(lib), ProjectSettings.globalize_path(tmp), Rules.whole("movie.shrink", 2)):
		print("movie: %d left out: %s" % [movie, m.get_error()])
		DirAccess.remove_absolute(tmp)
		return {}
	var w: int = m.get_width()
	var h: int = m.get_height()
	var n: int = m.get_frames()
	var fps: float = m.get_fps()
	var mk := Maker.new()
	mk.source = m
	mk.path = path
	mk.tmp = tmp
	mk.width = w
	mk.height = h
	mk.frames = n
	mk.fps = fps
	mk.quality = Rules.num("movie.jpeg_quality", 0.85)
	return made_by(movie, mk)


# Starts the reading and waits till the film can be shown; {} when not a frame of it can be read.
static func made_by(movie: int, mk: Maker) -> Dictionary:
	if _ended or not mk.begin():
		return {}
	_making[movie] = mk
	while not mk.ready():
		OS.delay_msec(20)
	if mk.stop or mk.over and mk.frames <= 0:
		return {}
	print("movie: %d begins to be shown with %d of its %d frames read, %d ms after its reading began" % [movie, mk.made(), mk.frames, Time.get_ticks_msec() - mk.t0])
	return mk.info()


static var _ended := false
static var _making := {}      # movie -> its Maker, begun in this run of the game


## The game ends: what is being read is left, and read anew the next time. Waits for the threads.
static func end() -> void:
	_ended = true
	for mk in _making.values():
		mk.stop = true
	for mk in _making.values():
		mk.join()
	_making.clear()


## Reads a film into its cache file. `source`: SwMovie, or for a check anything with next_raw(), pack() and close().
class Maker extends RefCounted:
	const BATCH := 8              # frames whose JPEGs are made at once
	const LEAD := 2.0             # s of the film that are there before it is shown
	const SURE := 1.3             # how many times faster than measured so far the reading may have to be: a cutscene plays beside it
	var source = null
	var path := ""
	var tmp := ""
	var width := 0
	var height := 0
	var frames := 0
	var fps := 0.0
	var quality := 0.85
	var watched := true           # it is being shown, or about to be
	var stop := false
	var over := false             # nothing more comes
	var t0 := 0
	var _table_at := 0
	var _file: FileAccess = null
	var _offsets := PackedInt64Array()      # of the frames in the file, and the end of the last
	var _lock := Mutex.new()
	var _thread: Thread = null

	func begin() -> bool:
		_file = FileAccess.open(path + ".part", FileAccess.WRITE)
		if _file == null:
			return false
		t0 = Time.get_ticks_msec()
		# head: magic, width, height, frames, fps, then each frame's offset (and the end), then the frames
		_file.store_buffer(MAGIC.to_ascii_buffer())
		_file.store_32(width)
		_file.store_32(height)
		_file.store_32(frames)
		_file.store_float(fps)
		_table_at = _file.get_position()
		for i in frames + 1:
			_file.store_64(0)
		_offsets.append(_file.get_position())
		_thread = Thread.new()
		return _thread.start(_read) == OK

	func info() -> Dictionary:
		return {"path": path + ".part", "width": width, "height": height, "frames": frames, "fps": fps, "maker": self}

	func made() -> int:
		_lock.lock()
		var n := _offsets.size() - 1
		_lock.unlock()
		return n

	## Where frame `i` lies in the file: [from, to]; [] while it is not there.
	func place(i: int) -> Array:
		_lock.lock()
		var at := [_offsets[i], _offsets[i + 1]] if i + 1 < _offsets.size() else []
		_lock.unlock()
		return at

	## Whether it may be shown from now on without being caught up with.
	func ready() -> bool:
		return over or enough(made(), frames, fps, (Time.get_ticks_msec() - t0) / 1000.0)

	## `n` of `of` frames were read in `s` seconds: the rest is there before it is asked for.
	static func enough(n: int, of: int, rate: float, s: float) -> bool:
		if n >= of:
			return true
		if n < LEAD * rate or s <= 0.0:
			return false
		return (of - n) / (n / s) * SURE <= of / rate

	func _pack(raw: Array) -> Dictionary:
		var jpg := []
		jpg.resize(raw.size())
		var one := func(i: int) -> void:
			var px: PackedByteArray = source.pack(raw[i])
			jpg[i] = Image.create_from_data(width, height, false, Image.FORMAT_RGB8, px).save_jpg_to_buffer(quality) if px.size() == width * height * 3 else PackedByteArray()
		if watched:
			return {"jpg": jpg, "task": WorkerThreadPool.add_group_task(one, raw.size(), -1, true, "a film's frames")}
		for i in raw.size():
			one.call(i)
		return {"jpg": jpg}

	func _store(packed: Dictionary) -> void:
		if packed.has("task"):
			WorkerThreadPool.wait_for_group_task_completion(packed.task)
		var ends := []
		for b in packed.get("jpg", []):
			_file.store_buffer(b)
			ends.append(_file.get_position())
		_file.flush()      # (it is read by another handle)
		_lock.lock()
		for e in ends:
			_offsets.append(e)
		_lock.unlock()

	func join() -> void:
		if _thread != null and _thread.is_started():
			_thread.wait_to_finish()

	func _read() -> void:
		var asked := 0
		var under_way := {}      # the frames whose JPEGs are being made while the next ones are taken from the film
		while not stop:
			var raw := []
			while raw.size() < BATCH and asked < frames:
				var px: PackedByteArray = source.next_raw()
				if px.is_empty():
					break
				raw.append(px)
				asked += 1
			_store(under_way)
			under_way = {}
			if raw.is_empty():
				break
			under_way = _pack(raw)
		_store(under_way)
		var n := made()
		source.close()
		if tmp != "":
			DirAccess.remove_absolute(tmp)
		if stop and n < frames:
			_file.close()
			DirAccess.remove_absolute(path + ".part")
			over = true
			return
		_file.seek(_table_at)
		for o in _offsets:
			_file.store_64(o)
		if n != frames:   # cut short: the head tells how many there are
			_file.seek(MAGIC.length() + 8)
			_file.store_32(n)
			frames = n
		_file.close()
		over = true
		if n <= 0:
			DirAccess.remove_absolute(path + ".part")
			return
		print("movie: %s read: %d frames of %dx%d at %.1f a second, %d ms" % [path.get_file(), n, width, height, fps, Time.get_ticks_msec() - t0])
		while DirAccess.rename_absolute(path + ".part", path) != OK and not stop:      # (not while it is being shown)
			OS.delay_msec(500)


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
var _late := false
var texture: ImageTexture = null


func open(p_info: Dictionary) -> bool:
	info = p_info
	_file = FileAccess.open(String(info.get("path", "")), FileAccess.READ)
	if _file == null and info.has("maker"):      # read to its end since: it has its own name
		info = read_head(info.maker.path)
		_file = FileAccess.open(String(info.get("path", "")), FileAccess.READ)
	if _file == null:
		return false
	if info.has("maker"):
		return true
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
	var from := 0
	var to := 0
	if info.has("maker"):
		var at_of: Array = info.maker.place(i)
		if at_of.is_empty() and info.maker.over:
			return false
		if at_of.is_empty():      # caught up with: the picture before stays
			if not _late:
				print("movie: frame %d is not read yet, %d are" % [i, info.maker.made()])
			_late = true
			return true
		from = at_of[0]
		to = at_of[1]
	else:
		from = _offsets[i]
		to = _offsets[i + 1]
	_file.seek(from)
	var img := Image.new()
	if img.load_jpg_from_buffer(_file.get_buffer(to - from)) != OK:
		return true
	if texture == null:
		texture = ImageTexture.create_from_image(img)
	else:
		texture.update(img)
	_shown = i
	return true


# Shown no more: what is left of it is read by one thread alone, and the file may take its name.
func close() -> void:
	_file = null
	if info.has("maker"):
		info.maker.watched = false
