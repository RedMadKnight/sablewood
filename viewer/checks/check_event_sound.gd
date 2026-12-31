extends SceneTree
# What a sound's event plays (viewer/event_sound.gd): its takes, layers, loudness and pitch, first on banks made here, then in
# the game's files.
# godot --headless --path . --script res://viewer/checks/check_event_sound.gd -- "<game folder>" "<definitions.json>" [sounds]

const E = preload("res://viewer/event_sound.gd")

var bad := 0
var good := 0


func ok(yes: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if yes else "FAIL", what])
	if yes: good += 1
	else: bad += 1


# A bank from {id: [type, bytes]}.
func bank(objects: Dictionary, media := {}) -> Dictionary:
	var b := {"bytes": PackedByteArray(), "items": {}, "media": media, "events": [], "cache": {}}
	for id in objects:
		b.items[id] = [objects[id][0], b.bytes.size(), objects[id][1].size()]
		b.bytes.append_array(objects[id][1])
	return b


func u32(v: int) -> PackedByteArray:
	var o := PackedByteArray([0, 0, 0, 0])
	o.encode_u32(0, v)
	return o


func f32(v: float) -> PackedByteArray:
	var o := PackedByteArray([0, 0, 0, 0])
	o.encode_float(0, v)
	return o


func base(parent: int, props := {}, ranges := {}) -> PackedByteArray:
	var o := PackedByteArray([0, 0, 0, 0]) + u32(0) + u32(parent) + PackedByteArray([0, props.size()])
	for k in props: o.append(k)
	for k in props: o += f32(props[k])
	o.append(ranges.size())
	for k in ranges: o.append(k)
	for k in ranges: o += f32(ranges[k][0]) + f32(ranges[k][1])
	return o


func sound(media: int, parent: int, props := {}) -> Array:
	return [2, u32(0x40001) + PackedByteArray([0]) + u32(media) + u32(7) + u32(100) + PackedByteArray([0]) + base(parent, props) + PackedByteArray([0, 0, 0, 0])]


func ids(list: Array) -> PackedByteArray:
	var o := u32(list.size())
	for i in list: o += u32(i)
	return o


# The record's limits (clip_sound.gd room_for, area_sound.gd limits_of).
func _limits() -> void:
	var c = load("res://viewer/clip_sound.gd").new()
	var info: Dictionary = load("res://viewer/area_sound.gd").limits_of({"unk_dc0bc5b": 1, "flSoundLimitRadius": 1.0, "flCooldownDuration": 0.0})
	var p := AudioStreamPlayer.new()
	root.add_child(p)
	var tone := AudioStreamGenerator.new()
	p.stream = tone
	p.play()
	p.set_meta("sound", 7)
	p.set_meta("at", Vector3.ZERO)
	c._players = [p]
	ok(p.playing and not c.room_for(7, Vector3(0.5, 0, 0), info, 1.0) and c.room_for(7, Vector3(2, 0, 0), info, 1.0) and c.room_for(8, Vector3.ZERO, info, 1.0),
		"one such step within a metre, another farther off")
	info = {"most": 0, "again": 0.5}
	c._started[7] = 1.0
	ok(not c.room_for(7, Vector3.ZERO, info, 1.2) and c.room_for(7, Vector3.ZERO, info, 1.6), "not again before its cooldown is over")
	c._players = []
	c.free()
	p.queue_free()


func _initialize() -> void:
	var play := func(target: int) -> Array: return [3, PackedByteArray([3, 4]) + u32(target) + PackedByteArray([0, 0])]
	var pad := PackedByteArray([0, 0, 0])
	var objects := {
		1001: [4, PackedByteArray([2]) + u32(1002) + u32(1003)], 1002: play.call(2001), 1003: play.call(2002),
		2001: [5, base(3001, {0: -3.0}, {0: [-4.0, 0.0], 1: [-100.0, 200.0]}) + pad + ids([101, 102]) + PackedByteArray([2, 0]) + u32(101) + u32(50000) + u32(102) + u32(25000)],
		2002: [9, base(3001) + pad + ids([103, 104]) + u32(0)],
		3001: [7, base(0, {0: 5.0, 1: 300.0}) + ids([2001, 2002])],
		101: sound(9001, 2001), 102: sound(9002, 2001, {5: 2.0}), 103: sound(9003, 2002), 104: sound(9004, 2002)}
	var b := bank(objects, {9003: 5})
	var t := E.event_trees(b, 1001)
	ok(t.size() == 2 and t[0].kind == "one" and t[1].kind == "all", "both play actions, takes in one and layers in the other")
	ok(t[0].weights == [50000.0, 25000.0], "the takes' own weights: %s" % str(t[0].weights))
	ok(is_equal_approx(t[0].of[0].db, 2.0) and is_equal_approx(t[0].of[1].db, 4.0) and is_equal_approx(t[1].of[0].db, 5.0), "loudness adds up from the take to its last parent")
	ok(t[0].of[0].cents == 300.0 and t[0].of[0].db_range == Vector2(-4, 0) and t[0].of[0].cents_range == Vector2(-100, 200), "so do pitch and the ranges")
	ok(t[1].of[0].file == 5 and t[0].of[0].file == -1, "a take is a streamed file or lies in the media bank")
	b = bank({1001: [4, PackedByteArray([1]) + u32(1002)], 1002: play.call(2001),
		2001: [6, base(0) + PackedByteArray([0]) + u32(77) + u32(8002) + PackedByteArray([0]) + ids([101, 102]) + u32(2) + u32(8001) + ids([101]) + u32(8002) + ids([102])],
		101: sound(9001, 2001), 102: sound(9002, 2001)})
	t = E.event_trees(b, 1001)
	ok(E.leaves(t[0]).map(func(l): return l.media) == [9002], "of a switch the default's")
	ok(E.event_trees(b, 5) == [] and E.base_of(b, 5) == {}, "an event the bank has not plays nothing")
	await process_frame      # (a player sounds only in a running tree)
	_limits()
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		print("event sound: %d passed, %d failed (no game folder: the files are not looked at)" % [good, bad])
		quit(1 if bad else 0)
		return
	var st = ClassDB.instantiate("SwStorage")
	st.open(args[0])
	st.load_definitions(args[1])
	var list := [652963, 652959, 652966, 320821, 1336607, 1030935, 2508259, 1188170, 1273398]
	if args.size() > 2:
		list = Array(args[2].split(",")).map(func(x): return int(x))
	for s in list:
		var at := Time.get_ticks_usec()
		var r := E.read(st, s)
		var ms := (Time.get_ticks_usec() - at) / 1000.0
		ok(r[0] is AudioStream, "%d %s: %s, %s, %.0f ms" % [s, st.sno_name(s), r[0].get_class() if r[0] != null else r[1], r[2], ms])
		if r[0] == null:
			continue
		var p: AudioStreamPlayback = r[0].instantiate_playback()
		p.start(0.0)
		var top := 0.0
		for v in p.mix_audio(1.0, 44100):
			top = maxf(top, maxf(absf(v.x), absf(v.y)))
		ok(top > 0.001, "    it is heard: %.3f" % top)
	if not st.has("base/child/1905309-0"):
		ok(E.read(st, 1905243)[0] == null, "files that are not installed: nothing, and it is said")
	ok(E.read(st, 1030935, true)[0] is AudioStream, "a loop")
	print("event sound: %d passed, %d failed" % [good, bad])
	quit(1 if bad else 0)
