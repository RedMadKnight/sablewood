extends Node
## Check of a film shown while it is read (movie.gd Maker), on a made-up film whose frames are of one grey each; with the game's
## folder, the definitions and a film's number, how long that film takes and with how much of it read it is shown.
##   godot --headless --path . res://viewer/checks/check_movie.tscn [-- <game folder> <definitions.json> <film> [frames]]
const Movie = preload("res://viewer/movie.gd")
var _fails := 0


class Film:
	var left := 0
	var ms := 0
	var at := 0
	var closed := false
	func next_raw() -> PackedByteArray:
		var px := PackedByteArray()
		if at >= left:
			return px
		OS.delay_msec(ms)
		px.resize(32 * 16 * 3)
		px.fill(grey(at))
		at += 1
		return px
	func pack(raw: PackedByteArray) -> PackedByteArray:
		return raw
	func close() -> void:
		closed = true
	static func grey(i: int) -> int:
		return (i * 7) % 250


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	_fails += 0 if ok else 1


func _maker(film, frames: int, fps: float, path: String):
	var mk = Movie.Maker.new()
	mk.source = film
	mk.path = path
	mk.width = 32
	mk.height = 16
	mk.frames = frames
	mk.fps = fps
	mk.quality = 0.95
	return mk


func _grey(m) -> int:
	return m.texture.get_image().get_pixel(5, 5).r8


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() >= 3:
		_real(args)
		return
	var M = Movie.Maker
	_say(not M.enough(10, 1000, 24.0, 0.1) and M.enough(100, 1000, 24.0, 1.0) and M.enough(10, 10, 24.0, 5.0), "two seconds of it are there first, or all of it")
	_say(not M.enough(100, 1000, 24.0, 4.0) and M.enough(400, 1000, 24.0, 20.0) and not M.enough(200, 1000, 24.0, 20.0), "one read as slowly as it is shown waits longer")
	var path := OS.get_user_data_dir().path_join("check_movie.swm")
	DirAccess.remove_absolute(path)
	var film := Film.new()
	film.left = 200
	film.ms = 4
	var mk = _maker(film, 200, 24.0, path)
	var info: Dictionary = Movie.made_by(1, mk)
	_say(info.get("frames") == 200 and mk.made() >= 48 and mk.made() < 200 and not mk.over, "it is shown with %d of 200 frames read" % mk.made())
	var m = Movie.new()
	_say(m.open(info) and m.show(10.5 / 24.0) and absi(_grey(m) - Film.grey(10)) <= 3, "a frame is shown from the unfinished file")
	_say(m.show(199.5 / 24.0) and absi(_grey(m) - Film.grey(10)) <= 3, "one not read yet leaves the picture before it")
	while not mk.over:
		OS.delay_msec(10)
	m.texture = null      # (without a window a texture does not take another picture: it is made anew)
	_say(m.show(199.5 / 24.0) and absi(_grey(m) - Film.grey(199)) <= 3 and not m.show(201.0 / 24.0), "then it is there, and past the end there is none")
	m.close()
	mk.join()
	var head: Dictionary = Movie.read_head(path)
	_say(film.closed and head.get("frames") == 200 and not FileAccess.file_exists(path + ".part"), "shown no more, the file has its name")
	var late = Movie.new()
	_say(late.open(info) and late.show(77.5 / 24.0) and absi(_grey(late) - Film.grey(77)) <= 3, "one asked for before that is found under it")
	late.close()
	# cut short: fewer frames than told
	var short := Film.new()
	short.left = 20
	var cut: Dictionary = Movie.made_by(2, _maker(short, 100, 24.0, path + "2"))
	Movie._making[2].join()
	head = Movie.read_head(path + "2")
	_say(cut.get("frames") == 20 and head.get("frames") == 20, "one cut short tells how many there are")
	var none := Film.new()
	_say(Movie.made_by(3, _maker(none, 100, 24.0, path + "3")).is_empty() and not FileAccess.file_exists(path + "3.part"), "one of no frame is left out")
	# the game ends in the middle of one
	var long := Film.new()
	long.left = 5000
	long.ms = 2
	Movie.made_by(4, _maker(long, 5000, 24.0, path + "4"))
	var t := Time.get_ticks_msec()
	Movie.end()
	_say(Time.get_ticks_msec() - t < 1000 and long.closed and not FileAccess.file_exists(path + "4.part") and not FileAccess.file_exists(path + "4"), "the end of the game ends it, and leaves no part of a file")
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(path + "2")
	print("check: %s" % ("all passed" if _fails == 0 else "%d FAILED" % _fails))
	get_tree().quit(0 if _fails == 0 else 1)


func _real(args: PackedStringArray) -> void:
	var st = ClassDB.instantiate("SwStorage")
	if not st.open(args[0], args[1]):
		print("check: FAIL no storage")
		get_tree().quit(1)
		return
	var tmp := OS.get_user_data_dir().path_join("check_movie.bk2")
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	f.store_buffer(st.read("base/child/%d-0" % int(args[2])))
	f.close()
	for many in [false, true]:
		var s = ClassDB.instantiate("SwMovie")
		if not s.open(args[0].path_join("bink2w64.dll"), tmp, 2):
			print("check: FAIL %s" % s.get_error())
			break
		var frames := mini(int(args[3]) if args.size() > 3 else 240, s.get_frames())
		var t := Time.get_ticks_usec()
		for i in 40:
			s.next_raw()
		var one := (Time.get_ticks_usec() - t) / 40000.0
		var mk = _maker(s, frames, s.get_fps(), OS.get_user_data_dir().path_join("check_movie_real.swm"))
		mk.width = s.get_width()
		mk.height = s.get_height()
		mk.quality = 0.85
		mk.watched = many
		var whole: int = s.get_frames()
		mk.begin()
		mk.join()
		var ms: float = float(Time.get_ticks_msec() - mk.t0) / frames
		print("check: %s: %.1f ms a frame, %.1f of them its reading; the whole film of %d frames in %.0f s, itself %.0f s long" \
			% ["many threads" if many else "one thread", ms, one, whole, ms * whole / 1000.0, whole / s.get_fps() if s.get_fps() > 0 else whole / mk.fps])
		DirAccess.remove_absolute(OS.get_user_data_dir().path_join("check_movie_real.swm"))
	DirAccess.remove_absolute(tmp)
	get_tree().quit(0)
