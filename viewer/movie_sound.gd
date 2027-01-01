extends RefCounted
# What a film has beside its picture: MovieDefinition (group 102, 36 records).
#
#   snoAudioTrack       a bank (group 71) whose one file, among the speech, is the whole sound: voices, music and noises, 5.1
#   snoSubtitles        a string list "MovSub_...": "{from-to}words", ms from the film's beginning
#   snoClosedCaptions   the same with the noises told, for who cannot hear them (rule movie.captions)
# fIsLogoMovie is 1 for the maker's logo alone, which is not shown here. NOT READ: unk_1426000 (0 in all), unk_19d005e (a word of
# flags, 153 to 223), unk_f7dec1e (0 or 1).
# A record whose bank is not in the installation (the inserts of two quests: their banks' records are empty) leaves the film silent.
# OURS: the sound is mixed to two channels (native mix_ogg: the engine's player takes the first two of the six alone, and the
# voices are in the third); while it plays the world's music and sounds are silent, for the film has its own; its loudness
# (rule movie.sound_db).

const Rules = preload("res://viewer/rules.gd")
const GameText = preload("res://viewer/game_text.gd")
const Pool = preload("res://viewer/pool.gd")


## Worker: {"lines": [[from (s), to (s), words]], "movie", "mix"}; the sound is mixed by a task of its own, for a film of minutes takes seconds.
static func read(storage, movie: int) -> Dictionary:
	var out := {"lines": [], "movie": movie}
	var r = JSON.parse_string(storage.record_json(movie)) if movie > 0 else null
	if not (r is Dictionary):
		return out
	var list := _sno(r.get("snoClosedCaptions" if Rules.flag("movie.captions", false) else "snoSubtitles"))
	if list > 0:
		out.lines = lines_of(storage.texts(list))
	var bank := _sno(r.get("snoAudioTrack"))
	if bank > 0 and storage.has_method("mix_ogg") and Rules.flag("movie.sound", true):
		var ogg: PackedByteArray = storage.speech_ogg(bank, 0)
		if ogg.is_empty():
			print("movie: %d has no sound here: bank %d, %s" % [movie, bank, storage.get_error()])
		else:
			var mix := Mix.new()
			mix.work = mix.run.bind(storage, ogg, movie)
			mix.start.call_deferred()      # (tasks are added on the main thread: pool.gd)
			out["mix"] = mix
	return out


# The sound being mixed.
class Mix extends RefCounted:
	var work := Callable()                 # not begun yet
	var task := -1
	var stream: AudioStreamWAV = null      # when it is done, and went well
	func run(storage, ogg: PackedByteArray, movie: int) -> void:
		var t0 := Time.get_ticks_msec()
		var got: Dictionary = storage.mix_ogg(ogg)
		if got.has("error"):
			print("movie: %d stays silent: %s" % [movie, got.error])
			return
		var w := AudioStreamWAV.new()
		w.format = AudioStreamWAV.FORMAT_16_BITS
		w.stereo = true
		w.mix_rate = int(got.rate)
		w.data = got.data
		stream = w
		print("movie: %d sound %.1f s of %d channels, mixed in %d ms" % [movie, w.get_length(), int(got.channels), Time.get_ticks_msec() - t0])
	func start() -> void:
		if work.is_valid():
			task = Pool.add(work, "a film's sound")
			work = Callable()
	func done() -> bool:
		start()
		if task >= 0 and Pool.ended(task):
			wait()
		return task < 0
	func wait() -> void:
		start()
		if task >= 0:
			Pool.take(task)
			task = -1


## The lines of a string list, by their time.
static func lines_of(texts: Dictionary) -> Array:
	var out := []
	var rx := RegEx.create_from_string("^\\s*\\{\\s*(\\d+)\\s*-\\s*(\\d+)\\s*\\}([\\s\\S]*)$")
	for k in texts:
		var m := rx.search(String(texts[k]))
		if m != null and int(m.get_string(2)) > int(m.get_string(1)):
			var words := GameText.plain(m.get_string(3).replace("\r", "")).strip_edges()
			if words != "":
				out.append([int(m.get_string(1)) / 1000.0, int(m.get_string(2)) / 1000.0, words])
	out.sort_custom(func(a, b): return a[0] < b[0])
	return out


## What is said at `at` (s); "" when nothing is.
static func line_at(lines: Array, at: float) -> String:
	var words := []
	for l in lines:
		if l[0] > at:
			break
		if at < l[1]:
			words.append(l[2])
	return "\n".join(words)


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


# ---- while it is shown ----

signal line(words: String)      # "" when a line ends

var _player: AudioStreamPlayer = null
var _lines: Array = []
var _said := ""
var _quiet := []      # the buses made silent
var _mix: Mix = null
var _host: Node = null


## `what`: read()'s. The player hangs under `host`. The world's music and sounds are silent from here on when the film has its own.
func begin(host: Node, what: Dictionary) -> void:
	_lines = what.get("lines", [])
	_said = ""
	_mix = what.get("mix")
	_host = host
	if _mix != null:
		for bus in ["Music", "SFX"]:
			var i := AudioServer.get_bus_index(bus)
			if i >= 0 and not AudioServer.is_bus_mute(i):
				AudioServer.set_bus_mute(i, true)
				_quiet.append(bus)


func _play(at: float) -> void:
	if _mix.stream == null:
		_unmute()
	elif at < _mix.stream.get_length():
		_player = AudioStreamPlayer.new()
		_player.stream = _mix.stream
		_player.bus = "Voice" if AudioServer.get_bus_index("Voice") >= 0 else "Master"
		_player.volume_db = Rules.num("movie.sound_db", 0.0)
		_host.add_child(_player)
		_player.play(at)
	_mix = null


func tick(at: float) -> void:
	var now := line_at(_lines, at)
	if now != _said:
		_said = now
		line.emit(now)
	if _mix != null and _mix.done():
		_play(at)
	# the picture goes by the time of the scene; the sound follows it when the two part (a frame that took long)
	if _player != null and _player.playing and at < _player.stream.get_length() - 0.5 and absf(_player.get_playback_position() - at) > Rules.num("movie.sound_apart", 0.25):
		_player.seek(at)


func end() -> void:
	if _said != "":
		_said = ""
		line.emit("")
	if _player != null and is_instance_valid(_player):
		_player.stop()
		_player.queue_free()
	_player = null
	_mix = null
	_unmute()


func _unmute() -> void:
	for bus in _quiet:
		var i := AudioServer.get_bus_index(bus)
		if i >= 0:
			AudioServer.set_bus_mute(i, false)
	_quiet = []
