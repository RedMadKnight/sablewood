extends Node

const Steps = preload("res://viewer/frame_steps.gd")
const Rules = preload("res://viewer/rules.gd")
# Interactive music as the game's Wwise bank describes it: which track a music record means, in what
# order its pieces play, and how one piece gives way to another.
#
# The chain, every step from the records (checked on the bank Music_FracturedPeaks, 1059091):
#   MusicDefinition.tPlayEvent -> SoundDefinition
#     .unk_fec55de            = the Wwise event's id inside the bank
#     .snoSoundBankMetaData   -> wWiseSoundBankDefinition.ptContent[0] (WwiseMetaDataSoundBank)
#         .ptWWiseBank        the .bnk bytes in base/payload/<bank> (external_offset, external_size)
#         .ptStreamedSounds[] dwMediaID; the place in this list is the number of the streamed file
#                             base/child/<bank>-<place> (SwStorage.bank_file_ogg)
#   MusicDefinition.ptStateValues[] {tGroup.uID, tValue.uID}: the Wwise states the record sets.
#
# Inside the .bnk (chunk HIRC, bank version 154; object types by number):
#   4 event -> 3 action (play) -> 12 music switch container: a decision tree over its arguments
#     (state or switch groups); the states above pick a child: 13 music playlist, 10 music segment or
#     another 12. A key 0 in the tree is "any value".
#   12 also holds the transition rules {from, to, fade-out ms, sync, fade-in ms}: how one child gives
#     way to another. The last rule that matches wins (Wwise reads its list from the bottom).
#   13 playlist: a tree of groups (0 sequence continuous, 1 sequence step, 2 random continuous,
#     3 random step; loop counts, weights) whose leaves are segments.
#   10 segment: its tracks, its length, the entry cue (id 43573010) and the exit cue (1539036744):
#     the next segment's entry falls on this one's exit.
#   2 sound: one source (a media id); 5 random/sequence container of sounds: what an event of a
#     bank of plain sounds (ambience, emitters) plays; event_files() below.
#   11 track: sources (media ids) and clips {sub-track, media, play-at, begin trim, end trim, source
#     length} in ms on the segment's time line; type 0 plays all, 1 a random sub-track, 2 the next one.
#
# What is ours or a HYPOTHESIS is marked so below. Not read: the volumes of tracks and segments, the
# clips' fade curves, stingers, tempo-synced transitions (next bar, next beat: played as "now").

const T_SOUND := 2
const T_ACTION := 3
const T_RANDOM := 5
const T_EVENT := 4
const T_SEGMENT := 10
const T_TRACK := 11
const T_SWITCH := 12
const T_PLAYLIST := 13
const ENTRY_CUE := 43573010      # Wwise's fixed id of a segment's entry cue
const EXIT_CUE := 1539036744     # and of its exit cue
const BANK_VERSION := 154        # the layout read below was checked on this version only
const SYNC_EXIT_CUE := 7         # a rule's sync: the old piece plays to its exit cue first
const NODE_BYTES := 12           # a decision tree node
const ITEM_BYTES := 30           # a playlist item
const CLIP_BYTES := 48           # a track's clip
const SOURCE_BYTES := 18         # a track's source

# ours
static var STREAMS_KEPT: int = Rules.whole("sound.music_streams_kept", 48)  # decoded files kept in memory
static var MIN_SEGMENT: float = Rules.num("sound.music_min_segment", 0.1)  # s: a segment with no length still takes this long (no endless loop)
static var UNKNOWN_FADE: float = Rules.num("sound.music_unknown_fade", 2.0)  # s: a piece out when no rule and no record gives a time

var storage                      # SwStorage
var run_async := Callable()      # as Game.run(work, done) -> bool; not set: read on the spot
var bus := "Music"
var volume_db := 0.0
var level := 1.0                 # 0-1 over everything (a cutscene, a voice line: area_sound.gd)
var report := true
var failed := {}                 # sound -> true: cannot be played from the bank (the caller's fallback)

var _banks := {}                 # bank SNO -> open() result, or "wait"
var _streams := {}               # "bank:file" -> AudioStreamOggVorbis, null (unreadable) or "wait"
var _stream_used := {}           # "bank:file" -> ticks (ms) of its last use
var _voices: Array = []          # what plays: the leading voice last
var _want := {}                  # {"sound", "bank", "event", "states", "fade_out"} asked for and not started
var _now_sound := -1
var _now_states := {}
var _pool: Array = []            # idle AudioStreamPlayer
var _primed := {}                # "bank:path" -> a voice read ahead (ready_for), not yet playing


# ---------------------------------------------------------------------------------------- the bank

# The game's worker thread is reading the storage (Game.busy): the storage is not safe for two
# threads, so nothing here or in the sound files reads it on the main thread meanwhile.
# `ask` false: only looked at, by who does so every frame with nothing to read yet; it does not
# count as wanting the worker (game.gd `wanted`).
static func storage_busy(ask := true) -> bool:
	var loop = Engine.get_main_loop()
	var g = (loop as SceneTree).root.get_node_or_null("Game") if loop is SceneTree else null
	if g != null and not ask and g.has_method("worker_free"):
		return not g.worker_free()
	return g != null and bool(g.get("busy"))


static func _sno(v) -> int:
	if v is Dictionary:
		return int(v.get("sno", -1))
	return -1


# The bank opened: {"sno", "version", "bytes", "items": {id: [type, at, size]}, "media": {media id:
# file number}, "events": [ids], "cache": {}}. Empty "items" when it cannot be read.
static func open(p_storage, bank_sno: int) -> Dictionary:
	var out := {"sno": bank_sno, "version": -1, "bytes": PackedByteArray(), "items": {}, "media": {}, "events": [], "cache": {}}
	var rec = JSON.parse_string(p_storage.record_json(bank_sno))
	if not (rec is Dictionary):
		return out
	var content = rec.get("ptContent")
	if not (content is Array) or (content as Array).is_empty() or not (content[0] is Dictionary):
		return out
	var c: Dictionary = content[0]
	var ss = c.get("ptStreamedSounds")
	if ss is Array:
		for i in (ss as Array).size():
			if ss[i] is Dictionary:
				out.media[int(ss[i].get("dwMediaID", 0))] = i
	var wb = c.get("ptWWiseBank")
	var path := "base/payload/%d" % bank_sno
	if not (wb is Dictionary) or not p_storage.has(path):
		return out
	var pl: PackedByteArray = p_storage.read(path)
	var o := int(wb.get("external_offset", 0))
	var end := o + int(wb.get("external_size", 0))
	if o < 0 or end > pl.size():
		return out
	while o + 8 <= end:
		var tag := pl.slice(o, o + 4).get_string_from_ascii()
		var n := int(pl.decode_u32(o + 4))
		if tag == "BKHD" and n >= 4:
			out.version = int(pl.decode_u32(o + 8))
		elif tag == "HIRC" and n >= 4:
			var count := int(pl.decode_u32(o + 8))
			var p := o + 12
			for i in count:
				if p + 9 > end:
					break
				var t := int(pl.decode_u8(p))
				var l := int(pl.decode_u32(p + 1))
				var id := int(pl.decode_u32(p + 5))
				out.items[id] = [t, p + 9, l - 4]
				if t == T_EVENT:
					(out.events as Array).append(id)
				p += 5 + l
		o += 8 + n
	out.bytes = pl
	if int(out.version) != BANK_VERSION:
		out.items = {}   # another layout: not guessed at
	return out


static func _type(bank: Dictionary, id: int) -> int:
	var it = bank.items.get(id)
	return int(it[0]) if it != null else -1


# The first run "count, then that many ids of objects of these types" in [at, lim): [where it ends, ids].
static func _run_of(bank: Dictionary, at: int, lim: int, types: Array) -> Array:
	var b: PackedByteArray = bank.bytes
	var o := at
	while o + 8 <= lim:
		var n := int(b.decode_u32(o))
		if n > 0 and n < 4096 and o + 4 + 4 * n <= lim:
			var ids := []
			for i in n:
				var id := int(b.decode_u32(o + 4 + 4 * i))
				if not types.has(_type(bank, id)):
					break
				ids.append(id)
			if ids.size() == n:
				return [o + 4 + 4 * n, ids]
		o += 1
	return []


# What the event plays: the target of its first play action (-1: none).
static func event_target(bank: Dictionary, event: int) -> int:
	var it = bank.items.get(event)
	if it == null or int(it[0]) != T_EVENT or int(it[2]) < 5:
		return -1
	var b: PackedByteArray = bank.bytes
	var n := int(b.decode_u8(int(it[1])))
	for i in n:
		if 1 + 4 * i + 4 > int(it[2]):
			break
		var a = bank.items.get(int(b.decode_u32(int(it[1]) + 1 + 4 * i)))
		# an action: its type (u16; 0x04xx is "play"), then the object it acts on
		if a != null and int(a[0]) == T_ACTION and int(a[2]) >= 6 and (int(b.decode_u16(int(a[1]))) >> 8) == 0x04:
			return int(b.decode_u32(int(a[1]) + 2))
	return -1


# The streamed files a play of the event may sound, one of them each time ([]: not told this way).
# The event's play action aims at a sound (type 2: its source's media id) or at a random/sequence
# container of sounds (type 5: ours, any of its sounds with the same chance).
static func event_files(bank: Dictionary, event: int) -> Array:
	var target := event_target(bank, event)
	var out := []
	var sounds := []
	if _type(bank, target) == T_SOUND:
		sounds = [target]
	elif _type(bank, target) == T_RANDOM:
		var it = bank.items[target]
		var run := _run_of(bank, int(it[1]), int(it[1]) + int(it[2]), [T_SOUND])
		if not run.is_empty():
			sounds = run[1]
	for s in sounds:
		var it = bank.items[int(s)]
		if int(it[2]) >= 9:   # a source: plugin (u32), stream type (u8), media id (u32)
			var media := int((bank.bytes as PackedByteArray).decode_u32(int(it[1]) + 5))
			if bank.media.has(media):
				out.append(int(bank.media[media]))
	return out


# A music switch container: {"kids", "args": [group ids], "tree_at", "tree_nodes", "rules": [{"src":
# [ids, -1 any], "dst", "out_ms", "sync", "in_ms"}]}. Empty when its layout is not as expected.
static func switch_info(bank: Dictionary, id: int) -> Dictionary:
	var key := "sw%d" % id
	if bank.cache.has(key):
		return bank.cache[key]
	var out := {}
	bank.cache[key] = out
	var it = bank.items.get(id)
	if it == null or int(it[0]) != T_SWITCH:
		return out
	var b: PackedByteArray = bank.bytes
	var at := int(it[1])
	var lim := at + int(it[2])
	# from the end: the count of arguments, their ids, a type byte each, the tree's size, a mode byte, the tree
	var o := lim - 9
	var found := -1
	while o > at:
		var n := int(b.decode_u32(o))
		if n > 0 and n < 16:
			var q := o + 4 + 5 * n
			if q + 5 <= lim:
				var size := int(b.decode_u32(q))
				if size == lim - q - 5 and size % NODE_BYTES == 0 and size > 0:
					found = o
					break
		o -= 1
	if found < 0:
		return out
	var nargs := int(b.decode_u32(found))
	var args := []
	for i in nargs:
		args.append(int(b.decode_u32(found + 4 + 4 * i)))
	var tree_at := found + 4 + 5 * nargs + 5
	out["args"] = args
	out["tree_at"] = tree_at
	out["tree_nodes"] = (lim - tree_at) / NODE_BYTES
	var run := _run_of(bank, at, found, [T_SEGMENT, T_SWITCH, T_PLAYLIST])
	out["kids"] = run[1] if not run.is_empty() else []
	out["rules"] = []
	if run.is_empty():
		return out
	# after the children: the meter (23 bytes), the count of stingers (none in the banks read), the rules
	var p := int(run[0]) + 23
	if p + 8 > found or int(b.decode_u32(p)) != 0:
		return out
	p += 4
	var rules := []
	var count := int(b.decode_u32(p))
	p += 4
	for i in count:
		var rule := {"src": [], "dst": []}
		for side in ["src", "dst"]:
			if p + 4 > found:
				return out
			var n := int(b.decode_u32(p))
			p += 4
			if n > 4096 or p + 4 * n > found:
				return out
			for k in n:
				(rule[side] as Array).append(int(b.decode_s32(p + 4 * k)))
			p += 4 * n
		if p + 48 > found:
			return out
		# the source's side: fade time, curve, offset, sync, cue, play the post-exit (21 bytes)
		rule["out_ms"] = int(b.decode_s32(p))
		rule["sync"] = int(b.decode_u32(p + 12))
		p += 21
		# the destination's: fade time, curve, offset, cue, jump to, two u16, two flags (26 bytes)
		rule["in_ms"] = int(b.decode_s32(p))
		p += 26
		# a transition segment between the two (not played): 30 bytes when the flag is set
		var has := int(b.decode_u8(p))
		p += 1
		if has != 0:
			p += 30
		rules.append(rule)
	if p + 1 == found:   # one more byte, then the arguments: the layout holds
		out["rules"] = rules
	return out


# The child the states pick in the switch container's tree; nested containers are followed.
# Returns the path of ids from the container down to a playlist or segment ([]: nothing plays).
static func pick(bank: Dictionary, node: int, states: Dictionary) -> Array:
	var path := [node]
	var b: PackedByteArray = bank.bytes
	for guard in 8:
		if _type(bank, node) != T_SWITCH:
			return path if (_type(bank, node) == T_PLAYLIST or _type(bank, node) == T_SEGMENT) else []
		var sw := switch_info(bank, node)
		if not sw.has("args"):
			return []
		var at := int(sw.tree_at)
		var idx := 0
		for d in (sw.args as Array).size():
			var word := int(b.decode_u32(at + idx * NODE_BYTES + 4))
			var first := word & 0xffff
			var n := word >> 16
			var want := int(states.get(int(sw.args[d]), 0))
			var hit := -1
			var any := -1
			for i in n:
				if first + i >= int(sw.tree_nodes):
					break
				var k := int(b.decode_u32(at + (first + i) * NODE_BYTES))
				if k == want and want != 0:
					hit = first + i
				elif k == 0:
					any = first + i
			idx = hit if hit >= 0 else any
			if idx < 0:
				return []
		node = int(b.decode_u32(at + idx * NODE_BYTES + 4))
		path.append(node)
	return []


# The rule for going from one path to another under the container: {"out_ms", "sync", "in_ms"}.
# A side matches when the rule names any id of that path, or -1 (any). {} when no rule is read.
static func rule(bank: Dictionary, container: int, from: Array, to: Array) -> Dictionary:
	var sw := switch_info(bank, container)
	var found := {}
	for r in sw.get("rules", []):
		var a := false
		for id in r.src:
			if int(id) == -1 or from.has(int(id)):
				a = true
		var z := false
		for id in r.dst:
			if int(id) == -1 or to.has(int(id)):
				z = true
		if a and z:
			found = r
	return found


# A playlist: {"items": [{"seg", "kids": [indices], "rs", "loop", "weight", "avoid"}]}; item 0 is the root.
static func playlist_info(bank: Dictionary, id: int) -> Dictionary:
	var key := "pl%d" % id
	if bank.cache.has(key):
		return bank.cache[key]
	var out := {"items": []}
	bank.cache[key] = out
	var it = bank.items.get(id)
	if it == null or int(it[0]) != T_PLAYLIST:
		return out
	var b: PackedByteArray = bank.bytes
	var at := int(it[1])
	var lim := at + int(it[2])
	# the items close the object: their count, then 30 bytes each, the tree written parent first
	var n := 1
	while lim - ITEM_BYTES * n - 4 >= at:
		var q := lim - ITEM_BYTES * n - 4
		if int(b.decode_u32(q)) == n:
			var items := []
			var good := true
			for i in n:
				var p := q + 4 + ITEM_BYTES * i
				var seg := int(b.decode_u32(p))
				var kids := int(b.decode_u32(p + 8))
				if (kids == 0) != (_type(bank, seg) == T_SEGMENT) or (kids != 0 and seg != 0):
					good = false
					break
				items.append({"seg": seg, "n": kids, "kids": [], "rs": int(b.decode_s32(p + 12)), "loop": int(b.decode_s16(p + 16)),
					"weight": int(b.decode_u32(p + 22)), "avoid": int(b.decode_u16(p + 26))})
			if good:
				var next := [0]
				if _link(items, next) and int(next[0]) == n:
					out.items = items
					return out
		n += 1
	return out


static func _link(items: Array, next: Array) -> bool:
	var i := int(next[0])
	if i >= items.size():
		return false
	next[0] = i + 1
	for k in int(items[i].n):
		(items[i].kids as Array).append(int(next[0]))
		if not _link(items, next):
			return false
	return true


# A segment: {"tracks": [ids], "length" (ms), "entry", "exit" (ms from its start)}.
static func segment_info(bank: Dictionary, id: int) -> Dictionary:
	var key := "sg%d" % id
	if bank.cache.has(key):
		return bank.cache[key]
	var out := {"tracks": [], "length": 0.0, "entry": 0.0, "exit": 0.0}
	bank.cache[key] = out
	var it = bank.items.get(id)
	if it == null or int(it[0]) != T_SEGMENT:
		return out
	var b: PackedByteArray = bank.bytes
	var at := int(it[1])
	var lim := at + int(it[2])
	var run := _run_of(bank, at, lim, [T_TRACK])
	if not run.is_empty():
		out.tracks = run[1]
	# the markers close the object: {id, position (f64), name}; before them their count and the length
	var o := (int(run[0]) if not run.is_empty() else at)
	var entry_at := -1
	while o + 12 <= lim:
		var v := int(b.decode_u32(o))
		if v == ENTRY_CUE and entry_at < 0:
			entry_at = o
			out.entry = b.decode_double(o + 4)
			if o - 12 >= at:
				out.length = b.decode_double(o - 12)
		elif v == EXIT_CUE and entry_at >= 0:
			out.exit = b.decode_double(o + 4)
		o += 1
	if float(out.exit) <= float(out.entry):
		out.exit = float(out.length)
	return out


# A track: {"type", "subs", "clips": [{"sub", "media", "at", "begin", "end", "length"}]} (ms).
static func track_info(bank: Dictionary, id: int) -> Dictionary:
	var key := "tr%d" % id
	if bank.cache.has(key):
		return bank.cache[key]
	var out := {"type": 0, "subs": 1, "clips": []}
	bank.cache[key] = out
	var it = bank.items.get(id)
	if it == null or int(it[0]) != T_TRACK or int(it[2]) < 14:
		return out
	var b: PackedByteArray = bank.bytes
	var at := int(it[1])
	var lim := at + int(it[2])
	var n := int(b.decode_u32(at))
	var o := at + 4 + SOURCE_BYTES * n + 1
	if n > 256 or o + 4 > lim:
		return out
	var m := int(b.decode_u32(o))
	o += 4
	if m > 4096 or o + CLIP_BYTES * m + 4 > lim:
		return out
	for i in m:
		var length := b.decode_double(o + 40)
		if length > 0.0 and length < 1.0e8:
			(out.clips as Array).append({"sub": int(b.decode_u32(o)), "media": int(b.decode_u32(o + 4)), "at": b.decode_double(o + 16),
				"begin": b.decode_double(o + 24), "end": b.decode_double(o + 32), "length": length})
		o += CLIP_BYTES
	if m > 0:
		out.subs = maxi(1, int(b.decode_u32(o)))
	out.type = int(b.decode_u8(lim - 5))   # the track's type, then its look-ahead time, close the object
	return out


# The bank and event of a SoundDefinition: {"bank", "event"} (-1 when the record names none).
static func sound_event(p_storage, sound: int) -> Dictionary:
	var r = JSON.parse_string(p_storage.record_json(sound)) if sound > 0 else null
	if not (r is Dictionary):
		if sound > 0: print("wwise: sound %d: its record is not read here (%s), though it was asked for as a bank's sound" % [sound, str(p_storage.get_error())])
		return {"bank": -1, "event": -1, "media": -1}
	return {"bank": _sno(r.get("snoSoundBankMetaData")), "event": int(r.get("unk_fec55de", -1)), "media": _sno(r.get("snoSoundBankMedia"))}


# MusicDefinition.ptStateValues as {group id: value id}.
static func states_of(values) -> Dictionary:
	var out := {}
	if values is Array:
		for x in values:
			if x is Dictionary and x.get("tGroup") is Dictionary and x.get("tValue") is Dictionary:
				out[int(x.tGroup.get("uID", 0))] = int(x.tValue.get("uID", 0))
	return out


# For checks and reports: what the event with these states leads to. {"path", "segments": count,
# "first": {"segment", "length" (s), "clips": [{"file", "from" (s), "to" (s)}], "missing": count}}.
static func describe(bank: Dictionary, event: int, states: Dictionary) -> Dictionary:
	var top := event_target(bank, event)
	var path := pick(bank, top, states) if top > 0 else []
	var out := {"top": top, "path": path, "segments": 0, "first": {}}
	if path.is_empty():
		return out
	var leaf := int(path[-1])
	var segs := []
	if _type(bank, leaf) == T_SEGMENT:
		segs = [leaf]
	else:
		for x in playlist_info(bank, leaf).items:
			if int(x.n) == 0 and not segs.has(int(x.seg)):
				segs.append(int(x.seg))
	out.segments = segs.size()
	if segs.is_empty():
		return out
	var plan := _plan(bank, int(segs[0]), {}, false)
	out.first = {"segment": int(segs[0]), "length": float(plan.length), "clips": (plan.clips as Array).map(func(c): return {"file": int(c.file),
		"from": float(c.start), "to": float(c.stop)}), "missing": int(plan.missing)}
	return out


# The clips of one play of a segment, times in seconds from its entry cue: {"length", "clips":
# [{"file", "start", "stop", "offset"}], "missing"}. `turn`: track id -> the sub-track played last.
static func _plan(bank: Dictionary, seg: int, turn: Dictionary, random: bool) -> Dictionary:
	var s := segment_info(bank, seg)
	var entry := float(s.entry)
	var out := {"segment": seg, "length": maxf(MIN_SEGMENT, (float(s.exit) - entry) / 1000.0), "clips": [], "missing": 0}
	for t in s.tracks:
		var tr := track_info(bank, int(t))
		var sub := -1   # all of them
		if int(tr.type) == 1:
			sub = (randi() % int(tr.subs)) if random else 0
		elif int(tr.type) == 2:
			sub = (int(turn.get(int(t), -1)) + 1) % int(tr.subs)
			turn[int(t)] = sub
		elif int(tr.type) != 0:
			sub = 0   # HYPOTHESIS: a track of another type (a switch track) plays its first sub-track
		for c in tr.clips:
			if sub >= 0 and int(c.sub) != sub:
				continue
			var start := float(c.at) + float(c.begin) - entry
			var stop := float(c.at) + float(c.length) + float(c.end) - entry
			var offset := float(c.begin)
			if start < 0.0:   # the part before the entry cue is not played (ours: no pre-entry)
				offset -= start
				start = 0.0
			if stop <= start + 1.0:
				continue
			if not bank.media.has(int(c.media)):
				out.missing = int(out.missing) + 1
				continue
			(out.clips as Array).append({"file": int(bank.media[int(c.media)]), "start": start / 1000.0, "stop": stop / 1000.0,
				"offset": fposmod(offset, float(c.length)) / 1000.0})
	return out


# -------------------------------------------------------------------------------------- the player

func can_play() -> bool:
	return storage != null and storage.has_method("bank_file_ogg")


# The music of this SoundDefinition under these states; sound <= 0: silence. `fade_out` (s): the
# time for what plays to go when no rule of the bank applies (another event, or none), < 0: ours.
func play(sound: int, states: Dictionary = {}, fade_out := -1.0) -> void:
	if sound == _now_sound and states == _now_states and (_want.is_empty() or int(_want.sound) == sound):
		return
	_now_sound = sound
	_now_states = states.duplicate()
	_want = {"sound": sound, "states": states.duplicate(), "fade_out": fade_out}


# Read ahead for play(): the bank opened here and now, the first segment's files asked for. False
# when the bank's data leads to no playlist for this sound and these states.
# `now`: its first segment's files are read here too, before this returns (a cutscene about to start).
func ready_for(sound: int, states: Dictionary, now := false) -> bool:
	if failed.has(sound):
		return false
	if not _events.has(sound) and storage_busy():
		return false   # the worker reads the storage: not now (the caller asks again, or goes its own way)
	var se := _event_of(sound)
	if int(se.bank) <= 0:
		return false
	if not _banks.has(int(se.bank)) or _banks[int(se.bank)] is String:
		if storage_busy():
			return false
		_banks[int(se.bank)] = open(storage, int(se.bank))
	now = now and not storage_busy()
	var bank: Dictionary = _banks[int(se.bank)]
	var event := int(se.event)
	if not bank.items.has(event) and (bank.events as Array).size() == 1:
		event = int(bank.events[0])
	var top := event_target(bank, event)
	var path := pick(bank, top, states) if top > 0 else []
	if path.is_empty():
		return false
	var key := "%d:%s" % [int(bank.sno), path]
	if not _primed.has(key):
		var v := _voice(bank, path, sound)
		var seg := _next_segment(v)
		if seg > 0:
			v.next = _plan(bank, seg, v.turn, true)
		_primed[key] = v
	if now and _primed[key].next != null:
		for c in _primed[key].next.clips:
			var k := _key(bank, int(c.file))
			if not (_streams.get(k) is AudioStream):
				var ogg: PackedByteArray = storage.bank_file_ogg(int(bank.sno), int(c.file))
				_streams[k] = AudioStreamOggVorbis.load_from_buffer(ogg) if not ogg.is_empty() else null
			_stream_used[k] = Time.get_ticks_msec()
	return true


# sound_event() kept: the record is read once, and never while the worker reads the storage.
var _events := {}
func _event_of(sound: int) -> Dictionary:
	if not _events.has(sound):
		_events[sound] = sound_event(storage, sound)
	return _events[sound]


func _voice(bank: Dictionary, path: Array, sound: int) -> Dictionary:
	return {"bank": bank, "path": path, "sound": sound, "gain": 1.0, "want": 1.0, "rate": 1000.0, "leaving": false, "finishing": false, "after": null,
		"queue": [], "step": {}, "last": {}, "turn": {}, "cur": null, "next": null, "tails": []}


func playing_sound() -> int:
	return _now_sound


func _lead():
	for i in range(_voices.size() - 1, -1, -1):
		if not bool(_voices[i].leaving):
			return _voices[i]
	return null


func _bank(sno: int):
	if _banks.has(sno):
		var b = _banks[sno]
		return null if b is String else b
	var st = storage
	var work := func(): return open(st, sno)
	var done := func(b): _banks[sno] = b
	if run_async.is_valid():
		if run_async.call(work, done):
			_banks[sno] = "wait"
		return null
	done.call(work.call())
	return _banks[sno]


# The asked-for music started, once its bank is read. Returns false while it waits.
func _start_wanted() -> bool:
	var sound := int(_want.sound)
	var lead = _lead()
	if sound <= 0:
		if lead != null:
			var r: Dictionary = rule(lead.bank, int(lead.path[0]), lead.path, [0]) if not (lead.path as Array).is_empty() else {}
			var t := float(_want.fade_out)
			if t < 0.0:
				t = float(r.get("out_ms", UNKNOWN_FADE * 1000.0)) / 1000.0
			_leave(lead, t)
		return true
	if not _events.has(sound) and storage_busy():
		return false   # asked again at the next frame
	var se := _event_of(sound)
	if int(se.bank) <= 0:
		failed[sound] = true
		return true
	var bank = _bank(int(se.bank))
	if bank == null:
		return false   # being read, or the worker is busy: asked again at the next frame
	var event := int(se.event)
	if not bank.items.has(event) and (bank.events as Array).size() == 1:
		event = int(bank.events[0])   # the bank's only event
	var top := event_target(bank, event)
	var path := pick(bank, top, _want.states) if top > 0 else []
	if path.is_empty():
		failed[sound] = true
		if report:
			print("wwise music: sound %d: event %d of bank %d leads to no playlist with states %s" % [sound, event, int(se.bank), _want.states])
		if lead != null:
			_leave(lead, UNKNOWN_FADE if float(_want.fade_out) < 0.0 else float(_want.fade_out))
		return true
	if lead != null and int(lead.bank.sno) == int(bank.sno) and lead.path == path:
		return true   # the same piece under another record: it plays on
	var key := "%d:%s" % [int(bank.sno), path]
	if lead != null:
		# ours: what plays stays until the new piece's first segment is read, so the change has
		# no hole in it (the game streams its files; here each is read whole first)
		if not _primed.has(key):
			var nv := _voice(bank, path, sound)
			var seg := _next_segment(nv)
			if seg > 0:
				nv.next = _plan(bank, seg, nv.turn, true)
			_primed[key] = nv
		if _primed[key].next != null and not _prepared(_primed[key], _primed[key].next):
			return false
	var fade_in := 0.0
	var after = null
	if lead != null:
		var r := {}
		if int(lead.bank.sno) == int(bank.sno) and int(lead.path[0]) == int(path[0]):
			r = rule(bank, int(path[0]), lead.path, path)
		if r.is_empty():
			# another event: no rule of a bank joins the two; the caller's time (the record's flFadeoutTime)
			_leave(lead, UNKNOWN_FADE if float(_want.fade_out) < 0.0 else float(_want.fade_out))
		elif int(r.sync) == SYNC_EXIT_CUE and int(r.out_ms) <= 0:
			lead.leaving = true     # it plays to its exit cue; the new piece enters there
			lead.finishing = true
			after = lead
		else:
			_leave(lead, float(r.out_ms) / 1000.0)
			fade_in = float(r.in_ms) / 1000.0
		if report:
			print("wwise music: %s -> %s: %s" % [lead.path[-1], path[-1], "no rule" if r.is_empty() else "rule out %d ms, sync %d, in %d ms" % [int(r.out_ms), int(r.sync), int(r.in_ms)]])
	var v: Dictionary = _primed[key] if _primed.has(key) else _voice(bank, path, sound)   # read ahead by ready_for()
	_primed.erase(key)
	v.gain = 0.0 if fade_in > 0.0 else 1.0
	v.rate = 1.0 / maxf(fade_in, 0.001)
	v.after = after
	_voices.append(v)
	if report:
		var d := describe(bank, event, _want.states)
		print("wwise music: sound %d, states %s -> %s %d, %d segments, fade in %.1f s" % [sound, _want.states,
			"playlist" if _type(bank, int(path[-1])) == T_PLAYLIST else "segment", int(path[-1]), int(d.segments), fade_in])
	return true


func _leave(v: Dictionary, seconds: float) -> void:
	v.leaving = true
	v.want = 0.0
	v.rate = 1.0 / maxf(seconds, 0.001)


# The next segment of the voice's playlist (the playlist's root goes round for ever).
func _next_segment(v: Dictionary) -> int:
	var leaf := int(v.path[-1])
	if _type(v.bank, leaf) == T_SEGMENT:
		return leaf
	if (v.queue as Array).is_empty():
		var items: Array = playlist_info(v.bank, leaf).items
		if items.is_empty():
			return -1
		_emit(items, 0, v, true)
	return int((v.queue as Array).pop_front()) if not (v.queue as Array).is_empty() else -1


func _emit(items: Array, i: int, v: Dictionary, root: bool) -> void:
	var x: Dictionary = items[i]
	if (v.queue as Array).size() > 256:
		return
	if int(x.n) == 0:
		for k in maxi(1, int(x.loop)):
			(v.queue as Array).append(int(x.seg))
		return
	var kids: Array = x.kids
	var rs := int(x.rs)
	if rs == 0 or rs == 2:   # continuous: every child, in order or shuffled
		for k in (1 if root else maxi(1, int(x.loop))):   # ours: an endless loop below the root plays once
			var order := kids.duplicate()
			if rs == 2:
				order.shuffle()
			for c in order:
				_emit(items, int(c), v, false)
	elif rs == 1:   # step, in order: one child each time the group is reached
		var at := int(v.step.get(i, 0)) % kids.size()
		v.step[i] = at + 1
		_emit(items, int(kids[at]), v, false)
	else:   # step, random by weight, not the one played last when the group avoids repeats
		var total := 0.0
		for c in kids:
			if kids.size() > 1 and int(x.avoid) > 0 and int(v.last.get(i, -1)) == int(c):
				continue
			total += float(items[int(c)].weight)
		var r := randf() * total
		var chosen := int(kids[0])
		for c in kids:
			if kids.size() > 1 and int(x.avoid) > 0 and int(v.last.get(i, -1)) == int(c):
				continue
			chosen = int(c)
			r -= float(items[int(c)].weight)
			if r <= 0.0:
				break
		v.last[i] = chosen
		_emit(items, chosen, v, false)


func _key(bank: Dictionary, file: int) -> String:
	return "%d:%d" % [int(bank.sno), file]


# The file's stream asked for; true once it is read (or cannot be).
func _stream_ready(bank: Dictionary, file: int) -> bool:
	var key := _key(bank, file)
	_stream_used[key] = Time.get_ticks_msec()
	if _streams.has(key):
		return not (_streams[key] is String)
	var st = storage
	var sno := int(bank.sno)
	var work := func():
		var ogg: PackedByteArray = st.bank_file_ogg(sno, file)
		return AudioStreamOggVorbis.load_from_buffer(ogg) if not ogg.is_empty() else null
	var done := func(s):
		if not (_streams.get(key) is AudioStream):   # not one read at once meanwhile (ready_for now)
			_streams[key] = s
	if run_async.is_valid():
		if run_async.call(work, done):
			_streams[key] = "wait"
		return false
	done.call(work.call())
	return true


func _prepared(v: Dictionary, seg) -> bool:
	var ok := true
	for c in seg.clips:
		if not _stream_ready(v.bank, int(c.file)):
			ok = false   # one job at a time: the others are asked for at the next frames
			break
	return ok


func _player() -> AudioStreamPlayer:
	if not _pool.is_empty():
		return _pool.pop_back()
	var p := AudioStreamPlayer.new()
	p.bus = bus if AudioServer.get_bus_index(bus) >= 0 else "Master"
	add_child(p)
	return p


func _release(c: Dictionary) -> void:
	if c.get("player") != null:
		(c.player as AudioStreamPlayer).stop()
		_pool.append(c.player)
		c.player = null


# One segment's clips against the clock: started when their time comes, stopped at their end.
# Returns true while any clip still sounds or waits.
func _run_segment(v: Dictionary, seg: Dictionary, now: float, db: float) -> bool:
	var t := now - float(seg.t0)
	var alive := false
	for c in seg.clips:
		if bool(c.get("done", false)):
			continue
		if t >= float(c.stop):
			_release(c)
			c["done"] = true
			continue
		alive = true
		if c.get("player") == null:
			if t < float(c.start):
				continue
			var s = _streams.get(_key(v.bank, int(c.file)))
			if not (s is AudioStream):
				c["done"] = true
				continue
			var p := _player()
			p.stream = s
			p.volume_db = db
			p.play(minf(float(c.offset) + (t - float(c.start)), maxf(0.0, (s as AudioStream).get_length() - 0.05)))
			c["player"] = p
		else:
			(c.player as AudioStreamPlayer).volume_db = db
			if not (c.player as AudioStreamPlayer).playing:   # the file ended before the clip's end
				_release(c)
				c["done"] = true
	return alive


func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_work(dt)
	Steps.part("the music", t0)


func _work(dt: float) -> void:
	if storage == null:
		return
	if not _want.is_empty() and _start_wanted():
		_want = {}
	for key in _primed:
		if _primed[key].next != null:
			_prepared(_primed[key], _primed[key].next)
	var now := Time.get_ticks_usec() / 1000000.0
	var i := 0
	while i < _voices.size():
		var v: Dictionary = _voices[i]
		v.gain = move_toward(float(v.gain), float(v.want), dt * float(v.rate))
		var g := float(v.gain) * level
		var db := volume_db + linear_to_db(g) if g > 0.001 else -80.0
		var held := false   # waits for the old piece's exit cue
		if v.after != null:
			for w in _voices:
				if is_same(w, v.after) and not bool(w.get("ended", false)):
					held = true
		if v.cur == null and not held and not bool(v.leaving):
			if v.next == null:
				var seg := _next_segment(v)
				if seg > 0:
					v.next = _plan(v.bank, seg, v.turn, true)
			if v.next != null and _prepared(v, v.next):
				v.cur = v.next
				v.next = null
				v.cur["t0"] = now
				_report_segment(v)
		elif v.cur != null:
			var over: bool = now - float(v.cur.t0) >= float(v.cur.length)
			if not bool(v.leaving) or bool(v.finishing):
				if v.next == null and not bool(v.finishing):
					var seg := _next_segment(v)
					if seg > 0:
						v.next = _plan(v.bank, seg, v.turn, true)
				if v.next != null:
					_prepared(v, v.next)
			if over:
				if bool(v.finishing):
					(v.tails as Array).append(v.cur)
					v.cur = null
					v.finishing = false
					v["ended"] = true
				elif not bool(v.leaving) and v.next != null and _prepared(v, v.next):
					v.next["t0"] = float(v.cur.t0) + float(v.cur.length)   # entry on the exit cue
					if now - float(v.next.t0) > 1.0:
						v.next["t0"] = now   # it was not read in time: no skipping ahead
					(v.tails as Array).append(v.cur)   # what sounds past the exit cue rings out
					v.cur = v.next
					v.next = null
					_report_segment(v)
		if v.cur != null:
			_run_segment(v, v.cur, now, db)
		var t := 0
		while t < (v.tails as Array).size():
			if _run_segment(v, v.tails[t], now, db):
				t += 1
			else:
				(v.tails as Array).remove_at(t)
		var gone: bool = bool(v.leaving) and ((float(v.gain) <= 0.001 and float(v.want) <= 0.0) or (bool(v.get("ended", false)) and (v.tails as Array).is_empty()))
		if gone:
			for seg in [v.cur, v.next] + (v.tails as Array):
				if seg != null:
					for c in seg.clips:
						_release(c)
			_voices.remove_at(i)
		else:
			i += 1
	_forget_streams()


func _report_segment(v: Dictionary) -> void:
	if report:
		print("wwise music: at %.1f s segment %d, %.1f s, %d clips (files %s)%s" % [Time.get_ticks_msec() / 1000.0, int(v.cur.segment), float(v.cur.length), (v.cur.clips as Array).size(),
			(v.cur.clips as Array).map(func(c): return int(c.file)), ", %d clips' files not in the bank" % int(v.cur.missing) if int(v.cur.missing) > 0 else ""])


func _forget_streams() -> void:
	if _streams.size() <= STREAMS_KEPT:
		return
	var oldest := ""
	var at := Time.get_ticks_msec() - 60000   # not one used in the last minute
	for key in _streams:
		if not (_streams[key] is String) and int(_stream_used.get(key, 0)) < at:
			at = int(_stream_used.get(key, 0))
			oldest = key
	if oldest != "":
		_streams.erase(oldest)
		_stream_used.erase(oldest)


# Everything silent at once (the node leaves, a new world loads).
func stop_all() -> void:
	for v in _voices:
		for seg in [v.cur, v.next] + (v.tails as Array):
			if seg != null:
				for c in seg.clips:
					_release(c)
	_voices.clear()
	_primed.clear()
	_want = {}
	_now_sound = -1
	_now_states = {}
