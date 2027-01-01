# The voice of a conversation's lines in the play (outside cutscenes, which igc_player.gd voices
# itself), and how much the music gives way under a voice. From the game's records alone.
#
# THE VOICE (the same chain igc_player.gd reads for a cutscene's lines, docs/11_conversations.md):
#   ConversationDefinition (group 12) -> the sound bank of group 71 with the conversation's name;
#   the line's sample in it: the place of its ConversationLineNode among the line nodes in tree
#   order (arRootNodes, then each node's arChildNodes); a node that is not a line (a line set)
#   has the place of its first child line; SwStorage.speech_ogg(bank, place) is the Ogg.
#   A line with no sample is silent.
#
# THE LINE'S LENGTH (ConversationLineNode.tDisplayTimes): 20 entries, one per voice language, each
#   flDisplayTime[16] = the length in seconds of that language's sample for ePlayerClass * 2 +
#   gender (a line of another speaker carries one value in all 16, or two in turn where the hero's
#   gender changes the words; a hero's line node carries its own class's two and zeros elsewhere).
#   Measured on the Polish voice: entry 14 equals the samples' lengths to 0.02 s in every line of
#   641776, 843551, 843560 (3.164 / 3.180, 5.697 / 5.703, 4.217 / 4.217, 2.550 / 2.569 ...).
#   Which entry is the installed voice's is not written anywhere we read, so it is found: the
#   first sample of a bank (place 0, another speaker's line) is measured against the 20 entries of
#   its line; the entry that fits in several banks is the language (`language`, -1 until then). find_language() does it on the
#   worker when the play starts (quest_runner.gd asks), over the first conversations of the
#   game's list that have a voice bank, so the first line said already has its length.
#   HYPOTHESIS: gender 0 is the male hero, 1 the female.
# WHICH SAMPLE: the place by tree order is right while every line before has one sample. A
#   hero's line set has two samples per class (843551: after Vani's line come class 0 male,
#   class 0 female, class 1 male ... whatever the order of the nodes), and some banks keep
#   another order of line sets (1013487). So once the language is known, a sample whose length is
#   not the line's is replaced by the bank's sample of that length (nearest to the tree place
#   when several fit). Ours: the tolerances (rules sound.voice_length_fits, sound.voice_scan_most).
#
# THE MUSIC UNDER A VOICE (Wwise's ducking, in the Init bank, group 71 "Init"):
#   wWiseSoundBankDefinition.ptContent[0] (WwiseInitSoundBank): ptAudioBusses[] {tName.uID,
#   tParent.uID}: the buses by the FNV-1 hash of their lower-case name ("music", "dialog");
#   ptInitBank {external_offset, external_size}: the bank's bytes in base/payload/<bank>.
#   In the bank's HIRC each bus (object type 8) ends with its duck list: u32 recovery time (ms),
#   f32 the most a bus is ducked (dB), u32 count, then per entry {u32 the bus ducked, f32 dB,
#   i32 fade-out ms, i32 fade-in ms, u8 curve, u8 property}. Read on the game's bank: a bus under
#   "Dialog" (347966094) ducks "Music" by -6 dB, 1000 ms down, 2000 ms back.
#   Which bus a line plays on its sound says (talk_sound.gd): under a talk and chatter no bus has
#   such a list, under a voice out of nowhere "Dialog" has. Every bus's own list is in "by_bus".
#   For a voice whose sound is not known: the deepest duck of "Music" by "Dialog" or a bus below it.
extends Node

const BANKS := 71                # the sound banks' group
const CONVERSATIONS := 12
const INIT_NAME := "Init"        # Wwise's fixed name of the init bank
const T_BUS := 8                 # HIRC object type: a bus (the Init bank holds 144 of them)
const DUCK_BYTES := 18           # one duck entry
const Rules = preload("res://viewer/rules.gd")
const TalkSound = preload("res://viewer/talk_sound.gd")     # how loud a line is, how far it is heard
# Ours (rule sound.voice_db):
var VOICE_DB: float:
	get: return Rules.num("sound.voice_db", 0.0)

var storage                      # SwStorage
var run_async := Callable()      # as Game.run(work, done) -> bool
var report := true

static var _convs := {}                 # conversation -> index() result
var _player: AudioStreamPlayer = null
var _asked := 0                  # the newest say(): an older one read later is dropped
var _want := []                  # [conv, node] asked for while the worker was busy: asked again each frame


static func _sno(v) -> int:
	if v is Dictionary:
		return int(v.get("sno", -1))
	if v is float or v is int:
		return int(v)
	return -1


static func fnv1(name: String) -> int:
	var h := 2166136261
	for b in name.to_lower().to_utf8_buffer():
		h = (h * 16777619) & 0xffffffff
		h ^= b
	return h


# A conversation's voice bank and each node's sample: {"bank", "nodes": {dwNodeID -> place}}.
# Of a conversation many speakers share (a ConversationSpeakerSwitchNode with a case for each: 529
# lines in the greeting) only the cases `keeps` says yes to are kept ("part": true); a sample's
# place is counted over all of them. `record`: the conversation's, when it is read already.
static func index(p_storage, conv: int, record = null, keeps := Callable()) -> Dictionary:
	var out := {"bank": -1, "nodes": {}, "lines": {}, "lengths": {}, "by_class": {}, "kind": -1, "journal": false}
	var name := String(p_storage.sno_info(conv).get("name", ""))
	if name == "":
		return out
	for x in p_storage.toc_entries(BANKS):
		if String(x.name) == name:
			out.bank = int(x.id)
			break
	var c = record if record != null else JSON.parse_string(p_storage.record_json(conv))
	if c is Dictionary:
		out.kind = int(c.get("eConvType", -1))
		out.journal = int(c.get("bJournalVO", 0)) != 0
		_walk(c.get("arRootNodes", []), out.nodes, [0])
		var kept := []
		for n in c.get("arRootNodes", []):
			if keeps.is_valid() and n is Dictionary and String(n.get("__type", "")) == "ConversationSpeakerSwitchNode":
				out["part"] = true
				kept.append_array((n.get("arChildNodes", []) as Array).filter(keeps))
			else:
				kept.append(n)
		_line_nodes(kept, out.lines, out.by_class)
		if out.has("part"):
			var own := {}
			_walk(kept, own, [0])
			for id in own:
				own[id] = out.nodes[id]
			out.nodes = own
	return out


# Whether the node of this id is `n` or under it.
static func _holds_node(n: Dictionary, id: int) -> bool:
	if int(n.get("dwNodeID", -1)) == id:
		return true
	for c in n.get("arChildNodes", []) if n.get("arChildNodes") is Array else []:
		if c is Dictionary and _holds_node(c, id):
			return true
	return false


## An index() read ahead (quest_runner.gd read_talk) or for a line said: kept for the lines to come;
## a part of a shared conversation is added to the parts known. New dictionaries each time: the
## worker may be reading the ones there are.
static func keep(conv: int, ix: Dictionary) -> void:
	var had = _convs.get(conv)
	if had is Dictionary and not is_same(had, ix) and had.has("part") and ix.has("part"):
		var both := ix.duplicate()
		for k in ["nodes", "lines", "by_class"]:
			both[k] = (had[k] as Dictionary).merged(ix[k], true)
		if not (had.lengths as Dictionary).is_empty():
			both.lengths = had.lengths
		ix = both
	_convs[conv] = ix


# dwNodeID -> the line node (its tDisplayTimes, ePlayerClass), for every line of the tree.
static func _line_nodes(list, out: Dictionary, by_class := {}) -> void:
	if not (list is Array):
		return
	for n in list:
		if n is Dictionary:
			if String(n.get("__type", "")) == "ConversationLineNode":
				out[int(n.get("dwNodeID", -1))] = n
			else:
				# a line set is asked for by its own id (quest_runner.gd says a set as one line):
				# another speaker's set by its first line; the hero's set has a line per class
				# (by_class: set id -> {ePlayerClass -> its line})
				var first := true
				for c in n.get("arChildNodes", []):
					if c is Dictionary and String(c.get("__type", "")) == "ConversationLineNode":
						var cls := int(c.get("ePlayerClass", -1))
						if cls < 0:
							if first:
								out[int(n.get("dwNodeID", -1))] = c
						else:
							if not by_class.has(int(n.get("dwNodeID", -1))):
								by_class[int(n.get("dwNodeID", -1))] = {}
							by_class[int(n.get("dwNodeID", -1))][cls] = c
						first = false
			_line_nodes(n.get("arChildNodes", []), out, by_class)


static var language := -1        # the installed voice's entry of tDisplayTimes (found, see above)
static var hero_female := false  # the hero's gender, for a line's length (quest_runner.gd sets it)
# THE HERO'S CLASS in a line (ConversationLineNode.ePlayerClass, 0..7): the place of the class's
# PlayerClassDefinition (group 74) in the order of the records' ids: Sorcerer 131965, Druid 131966,
# Barbarian 169776, Rogue 199275, Necromancer 199277, Spiritborn 1206232, Paladin 2079084, Warlock
# 2207749 (records of the group without a hero's actor, snoActorMale, are no class). HYPOTHESIS (the number is written in no field we read; the order is the order the
# classes were made in, and the record's own tNecroData .. tWarlockData blocks tell of one enum).
# `classes` holds the records' names in that order (read with the language, on the worker);
# `hero_class` is the hero's place in it, -1 while not known (quest_runner.gd sets it from its
# class tag: the first letters of the class's name).
const PLAYER_CLASSES := 74
static var classes := []
static var hero_class := -1


static func read_classes(p_storage) -> void:
	var list := []
	for x in p_storage.toc_entries(PLAYER_CLASSES):
		# only a class with a hero's actor counts (the group also holds "Axe Bad Data", with none)
		var r = JSON.parse_string(p_storage.record_json(int(x.id)))
		if r is Dictionary and _sno(r.get("snoActorMale")) > 0:
			list.append([int(x.id), String(x.name)])
	list.sort_custom(func(a, b): return a[0] < b[0])
	var names := []
	for e in list:
		names.append(e[1])
	classes = names


static func class_of_tag(tag: String) -> int:
	for i in classes.size():
		if tag != "" and String(classes[i]).begins_with(tag):
			return i
	return -1
static var _candidates := []     # per entry: how many first samples had its length


## The length the record gives a line for the voice language `lang`, 0 when none: the hero's own
## line by its class and the hero's gender, another's by the hero's gender.
static func display_seconds(ln: Dictionary, lang: int, female: bool) -> float:
	var all = ln.get("tDisplayTimes")
	if lang < 0 or not (all is Array) or lang >= (all as Array).size() or not (all[lang] is Dictionary):
		return 0.0
	var v = all[lang].get("flDisplayTime")
	if not (v is Array):
		return 0.0
	# HYPOTHESIS: gender 0 the male hero, 1 the female (as ActorDefinition.ptMonsterData.eGender: 1 a woman)
	var at := maxi(0, int(ln.get("ePlayerClass", -1))) * 2 + (1 if female else 0)
	return float(v[at]) if at < (v as Array).size() else 0.0


static var finding := false      # find_language() has been asked for

## For the worker: finds `language` and returns it (-1: not found). Over the first conversations
## of the game's list that have a voice bank of at most rule sound.voice_language_bank_most
## samples: every sample's length is measured, and each entry of tDisplayTimes scores the lines
## whose length it gives is among them (the order of the samples does not matter this way). The
## entry far ahead of the others (rule sound.voice_language_lead: its score against the next
## different one's) after at least sound.voice_language_votes fitting lines is the language;
## entries that hold the same lengths tie, and the lowest is taken.
static func find_language(p_storage) -> int:
	read_classes(p_storage)
	var banks := {}
	for x in p_storage.toc_entries(BANKS):
		banks[String(x.name)] = int(x.id)
	var tries := Rules.whole("sound.voice_language_tries", 60)
	var most := Rules.whole("sound.voice_language_bank_most", 24)
	var fits: float = Rules.num("sound.voice_length_fits", 0.03)
	var score := []
	for x in p_storage.toc_entries(CONVERSATIONS):
		if language >= 0 or tries <= 0:
			break
		var bank := int(banks.get(String(x.name), -1))
		if bank <= 0:
			continue
		var lengths := []
		for i in most + 1:
			var ogg: PackedByteArray = p_storage.speech_ogg(bank, i)
			if ogg.is_empty():
				break
			var st := AudioStreamOggVorbis.load_from_buffer(ogg)
			lengths.append(st.get_length() if st != null else -1.0)
		if lengths.is_empty() or lengths.size() > most:
			continue
		var c = JSON.parse_string(p_storage.record_json(int(x.id)))
		var lines := {}
		if c is Dictionary:
			_line_nodes(c.get("arRootNodes", []), lines)
		tries -= 1
		for id in lines:
			var all = lines[id].get("tDisplayTimes")
			if not (all is Array) or String(lines[id].get("__type", "")) != "ConversationLineNode":
				continue
			if score.size() != (all as Array).size():
				score.resize((all as Array).size())
				score.fill(0)
			for i in (all as Array).size():
				var seen := {}
				for t in all[i].get("flDisplayTime", []) if all[i] is Dictionary else []:
					if float(t) > 0.0 and not seen.has(t):
						seen[t] = true
						for l in lengths:
							if absf(float(l) - float(t)) <= fits:
								score[i] = int(score[i]) + 1
								break
		_decide(score)
	return language


static func _decide(score: Array) -> void:
	if score.is_empty():
		return
	var top: int = score.max()
	var next := 0
	for v in score:
		if int(v) != top:
			next = maxi(next, int(v))
	if top >= Rules.whole("sound.voice_language_votes", 12) and float(top) >= float(next) * Rules.num("sound.voice_language_lead", 1.5):
		language = score.find(top)
		print("voice: the installed voice is entry %d of the lines' display times (scores %s)" % [language, str(score)])


static func _first_line(list) -> Dictionary:
	if list is Array:
		for n in list:
			if n is Dictionary:
				if String(n.get("__type", "")) == "ConversationLineNode":
					return n
				var d := _first_line(n.get("arChildNodes", []))
				if not d.is_empty():
					return d
	return {}


# In play, before find_language() has ended: the first sample of a bank against its line's
# entries, scored the same way.
static func _measure(ln: Dictionary, length: float) -> void:
	var all = ln.get("tDisplayTimes")
	if language >= 0 or not (all is Array) or int(ln.get("ePlayerClass", -1)) >= 0:
		return
	if _candidates.size() != (all as Array).size():
		_candidates.resize((all as Array).size())
		_candidates.fill(0)
	for i in (all as Array).size():
		var t := display_seconds(ln, i, hero_female)
		if t > 0.0 and absf(t - length) <= Rules.num("sound.voice_length_fits", 0.03):
			_candidates[i] = int(_candidates[i]) + 1
	_decide(_candidates)


static func _walk(list, out: Dictionary, idx: Array) -> void:
	if not (list is Array):
		return
	for n in list:
		if not (n is Dictionary):
			continue
		var place := -1
		if String(n.get("__type", "")) == "ConversationLineNode":
			place = idx[0]
			idx[0] += 1
		else:
			for c in n.get("arChildNodes", []):
				if c is Dictionary and String(c.get("__type", "")) == "ConversationLineNode":
					place = idx[0]
					break
		out[int(n.get("dwNodeID", -1))] = place
		_walk(n.get("arChildNodes", []), out, idx)


# How the music gives way under a voice: {"db", "out" (s), "in" (s), "by" (the ducking bus),
# "found"}; found false when the Init bank has no such duck. And for talk_sound.gd: "parent" (each bus's), "by_bus" (the buses that
# duck the music: {db, out, in}), "bodies" (each bus's bytes).
static func duck(p_storage) -> Dictionary:
	var out := {"db": 0.0, "out": 0.0, "in": 0.0, "by": 0, "found": false, "parent": {}, "by_bus": {}, "bodies": {}}
	var init := -1
	for x in p_storage.toc_entries(BANKS):
		if String(x.name) == INIT_NAME:
			init = int(x.id)
			break
	var r = JSON.parse_string(p_storage.record_json(init)) if init > 0 else null
	if not (r is Dictionary) or not (r.get("ptContent") is Array) or (r.ptContent as Array).is_empty() or not (r.ptContent[0] is Dictionary):
		return out
	var c: Dictionary = r.ptContent[0]
	var parent := {}
	for b in c.get("ptAudioBusses", []):
		if b is Dictionary and b.get("tName") is Dictionary:
			parent[int(b.tName.get("uID", 0))] = int(b.tParent.get("uID", 0)) if b.get("tParent") is Dictionary else 0
	var music := fnv1("music")
	var dialog := fnv1("dialog")
	out.parent = parent
	var at = c.get("ptInitBank")
	if not (at is Dictionary) or not parent.has(music) or not parent.has(dialog):
		return out
	var all: PackedByteArray = p_storage.read("base/payload/%d" % init)
	var bytes := all.slice(int(at.get("external_offset", 0)), int(at.get("external_offset", 0)) + int(at.get("external_size", 0)))
	# the bank's chunks: tag, u32 size; HIRC: u32 count, then {u8 type, u32 size, u32 id, body}
	var p := 0
	while p + 8 <= bytes.size():
		var tag := bytes.slice(p, p + 4).get_string_from_ascii()
		var size := bytes.decode_u32(p + 4)
		if tag == "HIRC":
			var q := p + 12
			for i in bytes.decode_u32(p + 8):
				if q + 9 > bytes.size():
					break
				var kind := bytes.decode_u8(q)
				var len := bytes.decode_u32(q + 1)
				var id := bytes.decode_u32(q + 5)
				if kind == T_BUS:
					var under := false   # this bus is "Dialog" or below it
					var up := id
					for depth in 16:
						if up == dialog:
							under = true
						if not parent.has(up) or up == 0:
							break
						up = int(parent[up])
					var own := {"db": 0.0, "out": 0.0, "in": 0.0, "by": 0, "found": false}
					_ducks_in(bytes, q + 9, q + 5 + len, id, parent, music, own)
					out.bodies[id] = bytes.slice(q + 9, q + 5 + len)
					if own.found:
						out.by_bus[id] = {"db": own.db, "out": own.out, "in": own.in}
						if under and (not bool(out.found) or float(own.db) < float(out.db)):
							out.merge(own, true)
				q += 5 + len
		p += 8 + size
	return out


# The duck list of one bus, found by its shape (the fields before it vary in length): a count
# whose entries all name buses of the bank, with levels of 0 to -96 dB and times of 0 to 60 s,
# and after which the object's known tail fits.
static func _ducks_in(bytes: PackedByteArray, from: int, to: int, bus: int, buses: Dictionary, music: int, out: Dictionary) -> void:
	for at in range(from + 8, to - 4):
		var n := bytes.decode_u32(at)
		if n < 1 or n > 16 or at + 4 + n * DUCK_BYTES > to:
			continue
		var ok := true
		for i in n:
			var e := at + 4 + i * DUCK_BYTES
			var db := bytes.decode_float(e + 4)
			if not buses.has(bytes.decode_u32(e)) or not (db <= 0.0 and db >= -96.3) or bytes.decode_s32(e + 8) < 0 or bytes.decode_s32(e + 8) > 60000 \
					or bytes.decode_s32(e + 12) < 0 or bytes.decode_s32(e + 12) > 60000:
				ok = false
				break
		if not ok:
			continue
		for i in n:
			var e := at + 4 + i * DUCK_BYTES
			if bytes.decode_u32(e) == music and (not bool(out.found) or bytes.decode_float(e + 4) < float(out.db)):
				out.db = bytes.decode_float(e + 4)
				out.out = bytes.decode_s32(e + 8) / 1000.0
				out.in = bytes.decode_s32(e + 12) / 1000.0
				out.by = bus
				out.found = true
		return


# ---------------------------------------------------------------- in play

func _ready() -> void:
	_player = AudioStreamPlayer.new()
	_player.bus = "Voice" if AudioServer.get_bus_index("Voice") >= 0 else "Master"
	_player.volume_db = VOICE_DB
	add_child(_player)


func speaking() -> bool:
	return _player != null and _player.playing


# The line that is said: its sound (talk_sound.gd facts()), who says it and who hears it.
var sound := {}
var _by = null                   # Node3D, or null: from nowhere
var _ear = null
func _loud() -> void:
	var db := VOICE_DB + float(sound.get("db", 0.0))
	if is_instance_valid(_by) and is_instance_valid(_ear) and Rules.flag("sound.voice_fades", true):
		db += linear_to_db(maxf(TalkSound.loudness(sound.get("curve", []), (_by as Node3D).position.distance_to((_ear as Node3D).position)), 0.0001))
	_player.volume_db = db


func stop() -> void:
	_asked += 1
	_want = []
	if _player != null:
		_player.stop()


# The line of this node of the conversation is said (read on the worker, played when it is there). `by`: who says it, `ear`: who
# hears it (both Node3D): how loud it is goes by how far they are from each other.
func say(conv: int, node: int, by = null, ear = null) -> void:
	if storage == null or conv <= 0:
		return
	_want = []
	_asked += 1
	var mine := _asked
	var st = storage
	var known = _convs.get(conv)
	if known is Dictionary and known.has("part") and not known.nodes.has(node):
		known = null                         # another speaker's line of a shared conversation
	var work := func():
		var ix: Dictionary = known if known is Dictionary else index(st, conv, null, func(cs): return _holds_node(cs, node))
		var place := int((ix.nodes as Dictionary).get(node, -1))
		var ogg := PackedByteArray()
		if int(ix.bank) > 0 and place >= 0:
			ogg = st.speech_ogg(int(ix.bank), place)
		var stream: AudioStream = AudioStreamOggVorbis.load_from_buffer(ogg) if not ogg.is_empty() else null
		var ln = (ix.get("lines", {}) as Dictionary).get(node)
		var near := place
		if ln == null and hero_class >= 0:
			# the hero's line set: the line of the hero's class; its sample stands class * 2 + gender
			# after the set's first (two samples a class, in the classes' order)
			ln = ((ix.get("by_class", {}) as Dictionary).get(node, {}) as Dictionary).get(hero_class)
			near = place + hero_class * 2 + (1 if hero_female else 0)
		if ln is Dictionary and int(ix.bank) > 0:
			if place == 0 and near == 0 and stream != null:
				_measure(ln, stream.get_length())
			var want := display_seconds(ln, language, hero_female)
			var fits: float = Rules.num("sound.voice_length_fits", 0.03)
			if want > 0.0 and (stream == null or absf(stream.get_length() - want) > fits):
				# not this line's sample: the bank's sample of the line's length
				# the nearest to the line's own place, looked for outward from it: a bank many speakers
				# share holds hundreds, and the first that fits is the one
				var lengths: Dictionary = ix.lengths
				var best := -1
				var last := Rules.whole("sound.voice_scan_most", 2048) - 1
				var d := 0
				while best < 0 and (near - d >= 0 or near + d <= last):
					for i: int in ([near] if d == 0 else [near - d, near + d]):
						if best >= 0 or i < 0 or i > last:
							continue
						if not lengths.has(i):
							var o: PackedByteArray = st.speech_ogg(int(ix.bank), i)
							var s: AudioStreamOggVorbis = AudioStreamOggVorbis.load_from_buffer(o) if not o.is_empty() else null
							lengths[i] = s.get_length() if s != null else -1.0
							if o.is_empty() and i >= near:
								last = i - 1                 # the bank's end
						if absf(float(lengths[i]) - want) <= fits:
							best = i
					d += 1
				if best >= 0:
					place = best
					stream = AudioStreamOggVorbis.load_from_buffer(st.speech_ogg(int(ix.bank), best))
		var own := TalkSound._sno(ln.get("snoSoundOverride")) if ln is Dictionary else -1
		return [ix, place, stream, TalkSound.facts(st, TalkSound.of_line(st, own, int(ix.get("kind", -1)), bool(ix.get("journal", false))))]
	var done := func(r):
		keep(conv, r[0])
		if report:
			print("voice: conversation %d node %d: %s" % [conv, node, "no voice bank of its name" if int(r[0].bank) <= 0 else ("sample %d of bank %d%s" % [int(r[1]), int(r[0].bank),
				", %.1f s" % (r[2] as AudioStream).get_length() if r[2] != null else ": not there"])])
		if r[2] != null and mine == _asked:
			sound = r[3]
			_by = by
			_ear = ear
			_player.stream = r[2]
			_loud()
			_player.play()
	if run_async.is_valid():
		if not run_async.call(work, done):
			_want = [conv, node, by, ear]   # the worker is busy
		return
	done.call(work.call())


func _process(_dt: float) -> void:
	if not _want.is_empty():
		say(int(_want[0]), int(_want[1]), _want[2], _want[3])
	if speaking():
		_loud()
