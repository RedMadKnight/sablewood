extends RefCounted
# What a sound's event plays, as one Godot stream: every take of it, its layers, their loudness and pitch.
#
# SoundDefinition names the event and two banks: snoSoundBankMetaData (the objects and the streamed files, read by
# wwise_music.gd open) and snoSoundBankMedia (the short sounds, inside its own .bnk). Of 273 events met in play that had no
# streamed file, 254 name theirs in the second one, most of them several takes in a random container; the first file of the
# bank stood for all of them, so a ghost walked, struck and died with one and the same sound.
#
# The objects, bank version 154 (38,682 of 38,682 in 90 banks read this way with a parent that exists):
#   2 sound: a source (18 bytes: plugin u32, stream type u8, media id u32 at 5, ...), then the base below
#   5 random container, 6 switch container, 7 mixer, 9 blend container: the base, their own fields, the children
#   the base: override u8, effects u8 [a byte, 6 or 7 bytes each], override u8, metadata u8 [6 each], bus u32, PARENT u32,
#     bits u8, then the properties: count u8, ids u8 each, values f32 each; then the ranges: count, ids, (least, most) each
#   properties read: 0 volume (dB), 1 pitch (cents), 5 make-up gain (dB). They add up from the sound to its last parent.
#   NOT used: 2 and 3 (low and high pass), 34 (a delay), the buses' own volumes (in the Init bank), curves by game
#   parameters. HYPOTHESIS: the numbers' meaning, by their values (0: -9..15 with ranges of -3..0; 1: -300..600; 6: 55, 80).
#   5: after the children: count u16, then {child u32, weight u32}
#   6: before the children: group type u8, group u32, default switch u32, a byte; after: count, {switch u32, n u32, n children}
#   9: after the children: count of layers, each {id u32, base parameters, parameter u32, type u8, n u32, {child, points u32, 12 bytes each}}
# OURS: a switch container plays its default switch's children (the game's switch is not known here); of a blend whose children
# cross over by a parameter (day and night) the first alone is played; how many takes are kept (sound.takes). By kind the
# loudness read is as one would expect (the middle of each): skills 6 dB, voices -6, clothes and arms -9, ambience -12, steps -15.

const WwiseMusic = preload("res://viewer/wwise_music.gd")
const Rules = preload("res://viewer/rules.gd")

const P_VOLUME := 0
const P_PITCH := 1
const P_MAKE_UP := 5
const P_ATTENUATION := 75     # the number of an object of type 14: how the loudness falls with the distance (talk_sound.gd)
const SOUND_BASE := 18
const KINDS := [2, 5, 6, 7, 9]
const DEEPEST := 8

static var _open_banks := {}      # bank -> open(): the last few
static var _lock := Mutex.new()


static func bank_of(st, sno: int) -> Dictionary:
	_lock.lock()
	var had = _open_banks.get(sno)
	_lock.unlock()
	if had != null:
		return had
	var b := WwiseMusic.open(st, sno)
	_lock.lock()
	while _open_banks.size() >= Rules.whole("sound.banks_kept", 4):
		_open_banks.erase(_open_banks.keys()[0])
	_open_banks[sno] = b
	_lock.unlock()
	return b


## An object's own {"parent", "props": {id: value}, "ranges": {id: [least, most]}, "end", "bus" (0: its parent's), "fades" (0: its parent's)}; {} when it does not read as expected.
static func base_of(bank: Dictionary, id: int) -> Dictionary:
	var it = bank.items.get(id)
	if it == null or not KINDS.has(int(it[0])):
		return {}
	var b: PackedByteArray = bank.bytes
	var from := int(it[1]) + (SOUND_BASE if int(it[0]) == 2 else 0)
	var lim := int(it[1]) + int(it[2])
	for wide in [6, 7]:
		var o := from
		if o + 2 > lim:
			return {}
		var n := int(b.decode_u8(o + 1))
		o += 2 + (1 + n * int(wide) if n > 0 else 0)
		if o + 2 > lim:
			continue
		n = int(b.decode_u8(o + 1))
		o += 2 + 6 * n
		if o + 10 > lim:
			continue
		var bus := int(b.decode_u32(o))
		var parent := int(b.decode_u32(o + 4))
		if parent != 0 and not bank.items.has(parent):
			continue
		o += 9
		var props := {}
		var ranges := {}
		n = int(b.decode_u8(o))
		if o + 1 + 5 * n + 1 > lim:
			continue
		var fades := 0
		for i in n:
			props[int(b.decode_u8(o + 1 + i))] = b.decode_float(o + 1 + n + 4 * i)
			if int(b.decode_u8(o + 1 + i)) == P_ATTENUATION:
				fades = int(b.decode_u32(o + 1 + n + 4 * i))
		o += 1 + 5 * n
		n = int(b.decode_u8(o))
		if o + 1 + 9 * n > lim:
			continue
		for i in n:
			ranges[int(b.decode_u8(o + 1 + i))] = [b.decode_float(o + 1 + n + 8 * i), b.decode_float(o + 5 + n + 8 * i)]
		var whole := true
		for v in [props.get(P_VOLUME, 0.0), props.get(P_MAKE_UP, 0.0), (ranges.get(P_VOLUME, [0.0]) as Array)[0]]:
			whole = whole and is_finite(v) and absf(v) <= 200.0
		whole = whole and is_finite(props.get(P_PITCH, 0.0)) and absf(props.get(P_PITCH, 0.0)) <= 4800.0
		if whole:
			return {"parent": parent, "props": props, "ranges": ranges, "end": o + 1 + 9 * n, "bus": bus, "fades": fades}
	return {}


static func _db(base: Dictionary) -> float:
	var p: Dictionary = base.get("props", {})
	return float(p.get(P_VOLUME, 0.0)) + float(p.get(P_MAKE_UP, 0.0))


## The tree of what an object plays: {"kind": "sound", "media", "file" (-1: in the media bank), "db", "cents", "db_range",
## "cents_range"} or {"kind": "one" | "all", "of": [trees], "weights"}; {} when nothing is told. `db` and the rest add up on the way down.
static func tree(bank: Dictionary, id: int, db := 0.0, cents := 0.0, db_range := Vector2.ZERO, cents_range := Vector2.ZERO, deep := 0) -> Dictionary:
	var it = bank.items.get(id)
	if it == null or not KINDS.has(int(it[0])) or deep > DEEPEST:
		return {}
	var b: PackedByteArray = bank.bytes
	var at := int(it[1])
	var lim := at + int(it[2])
	var base := base_of(bank, id)
	db += _db(base)
	cents += float(base.get("props", {}).get(P_PITCH, 0.0))
	var r: Dictionary = base.get("ranges", {})
	if r.has(P_VOLUME):
		db_range += Vector2(r[P_VOLUME][0], r[P_VOLUME][1])
	if r.has(P_PITCH):
		cents_range += Vector2(r[P_PITCH][0], r[P_PITCH][1])
	if int(it[0]) == 2:
		if int(it[2]) < 9:
			return {}
		var media := int(b.decode_u32(at + 5))
		return {"kind": "sound", "media": media, "file": int(bank.media.get(media, -1)), "db": db, "cents": cents,
			"db_range": db_range, "cents_range": cents_range}
	var run := WwiseMusic._run_of(bank, int(base.get("end", at)), lim, KINDS)
	if run.is_empty():
		return {}
	var end := int(run[0])
	var kids: Array = run[1]
	var weights := {}
	match int(it[0]):
		5:
			if end + 2 <= lim:
				var n := int(b.decode_u16(end))
				if end + 2 + 8 * n <= lim:
					for i in n:
						weights[int(b.decode_u32(end + 2 + 8 * i))] = maxf(float(b.decode_u32(end + 6 + 8 * i)), 0.0)
		6:
			kids = _default_kids(bank, end, lim, kids, int(b.decode_u32(end - 4 * kids.size() - 9)) if end - 4 * kids.size() - 9 >= at else 0)
		9:
			kids = _without_crossed(bank, end, lim, kids)
	var out := {"kind": "one" if int(it[0]) == 5 else "all", "of": [], "weights": []}
	for k in kids:
		var t := tree(bank, int(k), db, cents, db_range, cents_range, deep + 1)
		if not t.is_empty():
			out.of.append(t)
			out.weights.append(float(weights.get(int(k), 50000.0)))
	return out if not (out.of as Array).is_empty() else {}


static func _default_kids(bank: Dictionary, at: int, lim: int, kids: Array, chosen: int) -> Array:
	var b: PackedByteArray = bank.bytes
	if at + 4 > lim:
		return kids.slice(0, 1)
	var o := at + 4
	for i in int(b.decode_u32(at)):
		if o + 8 > lim:
			break
		var n := int(b.decode_u32(o + 4))
		if o + 8 + 4 * n > lim:
			break
		if int(b.decode_u32(o)) == chosen and n > 0:
			var out := []
			for j in n:
				out.append(int(b.decode_u32(o + 8 + 4 * j)))
			return out
		o += 8 + 4 * n
	return kids.slice(0, 1)


# The children of a blend, those that cross over by a parameter left out but for the first of them.
static func _without_crossed(bank: Dictionary, at: int, lim: int, kids: Array) -> Array:
	var b: PackedByteArray = bank.bytes
	if at + 4 > lim or int(b.decode_u32(at)) == 0:
		return kids
	# (a layer's own curves have no fixed length: its list of children is looked for, "child, points, 12 bytes for each point")
	var crossed := []
	for k in kids:
		var o := at + 4
		while o + 8 <= lim:
			if int(b.decode_u32(o)) == int(k):
				var n := int(b.decode_u32(o + 4))
				if n > 1 and o + 8 + 12 * n <= lim:
					crossed.append(k)
				break
			o += 1
	return kids.filter(func(k): return not crossed.has(k) or k == crossed[0])


## The trees of all the event's play actions, their targets' parents' loudness added.
static func event_trees(bank: Dictionary, event: int) -> Array:
	var out := []
	var it = bank.items.get(event)
	if it == null or int(it[0]) != WwiseMusic.T_EVENT or int(it[2]) < 5:
		return out
	var b: PackedByteArray = bank.bytes
	for i in int(b.decode_u8(int(it[1]))):
		if 5 + 4 * i > int(it[2]):
			break
		var a = bank.items.get(int(b.decode_u32(int(it[1]) + 1 + 4 * i)))
		if a == null or int(a[0]) != WwiseMusic.T_ACTION or int(a[2]) < 6 or (int(b.decode_u16(int(a[1]))) >> 8) != 0x04:
			continue
		var target := int(b.decode_u32(int(a[1]) + 2))
		var db := 0.0
		var cents := 0.0
		var up := int(base_of(bank, target).get("parent", 0))
		for step in DEEPEST:
			var base := base_of(bank, up)
			if base.is_empty():
				break
			db += _db(base)
			cents += float(base.props.get(P_PITCH, 0.0))
			up = int(base.parent)
		var t := tree(bank, target, db, cents)
		if not t.is_empty():
			out.append(t)
	return out


static func leaves(t: Dictionary) -> Array:
	if t.get("kind", "") == "sound":
		return [t]
	var out := []
	for x in t.get("of", []):
		out.append_array(leaves(x))
	return out


# Only so many takes of each random container, by chance: every one is a file unpacked and kept.
static func _fewer(t: Dictionary, most: int) -> Dictionary:
	if t.kind == "sound":
		return t
	var ids := range((t.of as Array).size())
	if t.kind == "one" and ids.size() > most:
		ids.shuffle()
		ids = ids.slice(0, most)
	return {"kind": t.kind, "of": ids.map(func(i): return _fewer(t.of[i], most)), "weights": ids.map(func(i): return t.weights[i])}


## The sound as a stream: [stream or null, why not, what was made of it]. For a worker or the main thread, whoever has the storage.
static func read(st, sound: int, loop := false, takes := -1) -> Array:
	var se := WwiseMusic.sound_event(st, sound)
	if int(se.bank) <= 0 or not st.has_method("media_oggs"):
		return [null, "no bank", ""]
	var bank := bank_of(st, int(se.bank))
	var trees := event_trees(bank, int(se.event))
	if trees.is_empty():
		return [null, "the bank's event names nothing to play", ""]
	var most: int = takes if takes > 0 else Rules.whole("sound.takes", 4)
	if loop:
		most = 1      # (it goes round one of them)
	trees = trees.map(func(t): return _fewer(t, maxi(most, 1)))
	var inside := PackedInt64Array()
	var need := []
	for t in trees:
		need.append_array(leaves(t))
	for l in need:
		if int(l.file) < 0 and not inside.has(int(l.media)):
			inside.append(int(l.media))
	var oggs := {}
	if not inside.is_empty() and int(se.media) > 0:
		var got: Array = st.media_oggs(int(se.media), inside)
		for i in mini(got.size(), inside.size()):
			oggs[inside[i]] = got[i]
	var streams := {}
	var loud: bool = Rules.flag("sound.bank_loudness", true)
	for l in need:
		var ogg: PackedByteArray = st.bank_file_ogg(int(se.bank), int(l.file)) if int(l.file) >= 0 else oggs.get(int(l.media), PackedByteArray())
		var s = AudioStreamOggVorbis.load_from_buffer(ogg) if not ogg.is_empty() else null
		if s == null:
			continue
		s.loop = loop
		if absf(float(l.cents)) >= 1.0 and s.packet_sequence != null:      # higher is faster, as Wwise pitches
			s.packet_sequence.sampling_rate = s.packet_sequence.sampling_rate * pow(2.0, float(l.cents) / 1200.0)
		streams[l] = s
	if streams.is_empty():
		return [null, "none of its %d files is read (%s)" % [need.size(), str(st.get_error())], ""]
	var read_now := streams.size()
	var parts := []
	for t in trees:
		var s = _made(t, streams, loud)
		if s != null:
			parts.append([s, 0.0])
	var out = parts[0][0] if parts.size() == 1 else _together(parts)
	return [out, "", "%d takes read, %d played at once, %.1f dB" % [read_now, parts.size(), float(need[0].db)]]


static func _together(parts: Array) -> AudioStream:
	var s := AudioStreamSynchronized.new()
	s.stream_count = mini(parts.size(), AudioStreamSynchronized.MAX_STREAMS)
	for i in s.stream_count:
		s.set_sync_stream(i, parts[i][0])
		s.set_sync_stream_volume(i, float(parts[i][1]))
	return s


static func _made(t: Dictionary, streams: Dictionary, loud: bool):
	if t.kind == "sound":
		var s = streams.get(t)
		if s == null:
			return null
		var r: Vector2 = t.db_range
		# OURS: raised as a whole (the middle of 855 events met in play is 7 dB down; the game's buses are not read) and no
		# louder than a limit (skills stand up to 10 dB over it)
		var db: float = minf(float(t.db) + (r.x + r.y) * 0.5 + Rules.num("sound.bank_loudness_raise", 6.0), Rules.num("sound.bank_loudness_most", 6.0)) if loud else 0.0
		var out: AudioStream = s if absf(db) < 0.1 else _together([[s, db]])
		return out if not s.loop and _varied(t) == null else (out if s.loop else _in_one([out], [1.0], t))
	var parts := []
	var weights := []
	for i in (t.of as Array).size():
		var kid: Dictionary = t.of[i]
		var s = null
		if kid.kind == "sound" and t.kind == "one" and streams.has(kid):      # (its variation is the container's: one for all its takes)
			var plain := kid.duplicate()
			plain.db = float(kid.db) + (kid.db_range.x + kid.db_range.y) * 0.5
			plain.db_range = Vector2.ZERO
			plain.cents_range = Vector2.ZERO
			streams[plain] = streams[kid]
			s = _made(plain, streams, loud)
		else:
			s = _made(kid, streams, loud)
		if s != null:
			parts.append(s)
			weights.append(float(t.weights[i]))
	if parts.is_empty():
		return null
	if t.kind == "all":
		return parts[0] if parts.size() == 1 else _together(parts.map(func(s): return [s, 0.0]))
	var first: Dictionary = leaves(t)[0]
	return parts[0] if parts.size() == 1 and _varied(first) == null else _in_one(parts, weights, first)


# How far a take is changed by chance: [dB, times], or null.
static func _varied(l: Dictionary):
	var db: float = absf(l.db_range.y - l.db_range.x) * 0.5
	var cents: float = maxf(absf(l.cents_range.x), absf(l.cents_range.y))
	return [db, pow(2.0, cents / 1200.0)] if db > 0.05 or cents > 1.0 else null


static func _in_one(parts: Array, weights: Array, l: Dictionary) -> AudioStream:
	var s := AudioStreamRandomizer.new()
	s.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
	var top: float = maxf(weights.max(), 0.001)
	for i in parts.size():
		s.add_stream(-1, parts[i], maxf(float(weights[i]) / top, 0.001))
	var v = _varied(l)
	if v != null:
		s.random_volume_offset_db = v[0]
		s.random_pitch = v[1]
	return s
