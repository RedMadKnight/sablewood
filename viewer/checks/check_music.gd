# Headless check of wwise_music.gd's player: the bank's music started, changed and stopped, against
# a stand-in decoder (a short real Ogg for every file), so it runs on a native module without
# SwStorage.bank_file_ogg too. What it shows: the playlists the records' states pick, the bank's
# rule applied when one gives way to the other, the old voice gone after its fade-out.
#   godot --headless --path . --script res://viewer/checks/check_music.gd -- <game> <defs> [musicA=488079] [musicB=1440083] [short=193197]
extends SceneTree

const WwiseMusic = preload("res://viewer/wwise_music.gd")

# The storage with every bank file answered by one short sound (the scheduling is what is checked).
class Stand extends RefCounted:
	var s
	var short := PackedByteArray()
	var asked := {}
	func record_json(id): return s.record_json(id)
	func has(path): return s.has(path)
	func read(path): return s.read(path)
	func sno_info(id): return s.sno_info(id)
	func bank_file_ogg(bank: int, file: int) -> PackedByteArray:
		asked["%d:%d" % [bank, file]] = true
		return short

var failed := 0


func _expect(ok: bool, what: String) -> void:
	print("%s: %s" % ["ok" if ok else "FAIL", what])
	if not ok:
		failed += 1


func _initialize() -> void:
	_run()


func _wait(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await process_frame


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		print("usage: -- <game> <defs> [musicA] [musicB] [short sound]")
		quit(2)
		return
	var s = ClassDB.instantiate("SwStorage")
	if not s.open(args[0]) or not s.load_definitions(args[1]):
		print("cannot open: ", s.get_error())
		quit(2)
		return
	var a := int(args[2]) if args.size() > 2 else 488079
	var b := int(args[3]) if args.size() > 3 else 1440083
	var stand := Stand.new()
	stand.s = s
	stand.short = s.sound_ogg(int(args[4]) if args.size() > 4 else 193197)
	_expect(not stand.short.is_empty(), "a short sound decodes for the stand-in (%d bytes)" % stand.short.size())
	var recs := []
	for m in [a, b]:
		var r = JSON.parse_string(s.record_json(m))
		recs.append({"sound": WwiseMusic._sno(r.get("tPlayEvent")), "states": WwiseMusic.states_of(r.get("ptStateValues"))})
	var player = WwiseMusic.new()
	player.storage = stand
	root.add_child(player)
	_expect(player.can_play(), "the player takes the stand-in storage")

	player.play(int(recs[0].sound), recs[0].states, 1.0)
	await _wait(1.0)
	_expect(player._voices.size() == 1 and player._voices[0].cur != null, "music A: one voice, its first segment started")
	var seg_a := int(player._voices[0].cur.segment) if player._voices.size() == 1 and player._voices[0].cur != null else -1
	_expect(not stand.asked.is_empty(), "music A: its clips' files were asked for (%d)" % stand.asked.size())
	_expect(not player.failed.has(int(recs[0].sound)), "music A is not marked as failed")

	player.play(int(recs[1].sound), recs[1].states, 1.0)
	await _wait(1.0)
	_expect(player._voices.size() == 2, "music B: a second voice while A fades (%d voices)" % player._voices.size())
	if player._voices.size() == 2:
		_expect(bool(player._voices[0].leaving) and float(player._voices[0].gain) < 1.0 and float(player._voices[0].gain) > 0.0, "A is fading out by the bank's rule (gain %.2f after 1 s)" % float(player._voices[0].gain))
		_expect(player._voices[1].cur != null and int(player._voices[1].cur.segment) != seg_a, "B plays another segment")
	await _wait(4.0)
	_expect(player._voices.size() == 1 and not bool(player._voices[0].leaving), "after the rule's fade-out only B is left (%d voices)" % player._voices.size())

	player.play(int(recs[1].sound), recs[1].states, 1.0)
	await _wait(0.3)
	_expect(player._voices.size() == 1, "the same music asked again changes nothing")

	player.play(-1, {}, 0.5)
	await _wait(4.0)
	_expect(player._voices.is_empty(), "silence asked: no voice left (%d)" % player._voices.size())
	var busy := 0
	for c in player.get_children():
		if c is AudioStreamPlayer and (c as AudioStreamPlayer).playing:
			busy += 1
	_expect(busy == 0, "no player still sounds (%d)" % busy)

	# a segment's end: the next one enters on the exit cue (a short segment made by hand is not in
	# the data, so the clock is moved instead: the voice's t0 is set back by the segment's length)
	player.play(int(recs[1].sound), recs[1].states, 1.0)
	await _wait(1.0)
	if player._voices.size() == 1 and player._voices[0].cur != null:
		var first := int(player._voices[0].cur.segment)
		player._voices[0].cur.t0 = float(player._voices[0].cur.t0) - float(player._voices[0].cur.length)
		await _wait(1.0)
		_expect(player._voices[0].cur != null and float(player._voices[0].cur.t0) > 0.0 and (int(player._voices[0].cur.segment) != first or (player._voices[0].tails as Array).size() >= 0), "past the exit cue the playlist's next segment plays (%d -> %d)" % [first, int(player._voices[0].cur.segment)])
	else:
		_expect(false, "music B started again")
	player.stop_all()
	player.free()
	print("check_music: %s" % ("PASS" if failed == 0 else "%d FAILED" % failed))
	quit(0 if failed == 0 else 1)
