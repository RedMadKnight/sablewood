# A check of the words the persons of service share (quest_runner.gd read_talk): one record for all
# speakers, of which each says their own part, with a text and a voice of the length the record gives.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_shared_talks.gd -- <game dir> <definitions.json>
extends SceneTree

var QuestRunner = null                         # loaded once the tree stands (it names the autoload Game)
const VoiceLines = preload("res://viewer/voice_lines.gd")
const NAMES := ["NPC_Greeting", "NPC_Goodbye", "NPC_ItemBought", "NPC_ItemSold", "NPC_Buyback", "NPC_CritCraft", "NPC_Disassemble"]
const IDS := [1013487, 1014503, 1015594, 1015944, 1016445, 1016926, 1016828]
const EVERY := 20                              # every so many speakers

var failed := 0
var passed := 0


func ok(cond: bool, what: String) -> void:
	passed += 1 if cond else 0
	failed += 0 if cond else 1
	print("  ok    " if cond else "  FAIL  ", what)


func _initialize() -> void:
	create_timer(300.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	await process_frame
	QuestRunner = load("res://viewer/quest_runner.gd")
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check_shared_talks: cannot open the game")
		quit(2)
		return
	VoiceLines.language = VoiceLines.find_language(s)
	var runner = QuestRunner.new()
	for i in IDS.size():
		var conv: int = IDS[i]
		ok(String(s.sno_info(conv).get("name", "")) == NAMES[i], "%d is %s" % [conv, NAMES[i]])
		var all: Array = []
		for n in JSON.parse_string(s.record_json(conv)).arRootNodes:
			for c in n.get("arChildNodes", []):
				if String(c.get("__type", "")) == QuestRunner.CASE:
					all.append(QuestRunner._sno(c.snoSpeaker))
		var some := []
		for k in range(0, all.size(), EVERY):
			some.append(all[k])
		var t := Time.get_ticks_msec()
		var read: Dictionary = QuestRunner.read_talk(s, conv, some)
		var took := Time.get_ticks_msec() - t
		QuestRunner.keep_talk(conv, read)
		var said := 0
		var placed := 0
		var voiced := 0
		var kept := 0
		for sp in some:
			if not QuestRunner.talk_kept(conv, sp):
				continue
			kept += 1
			var p: Dictionary = read.parts[sp]
			var lines: Array = runner._lines(p.record.arRootNodes[0])
			if lines.size() != 1 or QuestRunner._sno(lines[0].get("snoSpeaker")) != sp:
				continue
			var id := int(lines[0].dwNodeID)
			said += 1 if runner._line_text(p.texts, id, false) != "" else 0
			var ix: Dictionary = VoiceLines._convs[conv]
			var ln = ix.lines.get(id)
			var want := VoiceLines.display_seconds(ln, VoiceLines.language, false) if ln is Dictionary else 0.0
			voiced += 1 if want > 0.0 else 0
			var ogg: PackedByteArray = s.speech_ogg(int(ix.bank), int(ix.nodes.get(id, -1))) if int(ix.bank) > 0 else PackedByteArray()
			var st = AudioStreamOggVorbis.load_from_buffer(ogg) if not ogg.is_empty() else null
			placed += 1 if st != null and absf(st.get_length() - want) <= 0.03 else 0
		ok(kept == some.size() and said == kept, "%s: %d of %d speakers say a line of their own (%d speakers in all, read in %d ms)" % [NAMES[i], said, some.size(), all.size(), took])
		print("        voices: bank %d, a length in %d, the sample at its place has it in %d" % [int(read.voice.bank), voiced, placed])
		ok(QuestRunner.read_talk(s, conv, [1]).parts[1].record.arRootNodes[0].arChildNodes.is_empty(), "%s: one the record does not know says nothing" % NAMES[i])
	runner.free()
	print("check_shared_talks: %d ok, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
