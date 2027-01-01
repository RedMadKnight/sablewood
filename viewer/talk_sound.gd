extends RefCounted
# How a conversation's line sounds: how loud, whether it fades with the distance, and what gives way under it. Reading
# only, for the worker; voice_lines.gd and area_sound.gd play it.
#
# WHICH SOUND: ConversationLineNode.snoSoundOverride (6,173 lines: louder ones, whispers, a demon's voice), else the kind's own of
#   GlobalAVData.tConversationDefaultSounds (record "av"). Its fields stand in the order of ConversationDefinition.eConvType: the
#   overrides of each kind bear the same words (kind 0 "Global_Chatter_3d", 3 "Quest_IGC_2d", 5 "Disembodied_Voice_2d" ...), and
#   bJournalVO has the journal's. The sound names an event; the voice itself comes from the conversation's own bank (voice_lines.gd).
# HOW LOUD: the event's object in the bank (event_sound.gd base_of): its volume and make-up gain ("LevelUp_6db" has 6). Its parents'
#   are left out: 3 dB less on every kind alike, which "sound.voice_db" stands for.
# HOW FAR: the object's attenuation (type 14; none on those named "2d"): the curve of the loudness over metres, for the kinds of
#   chatter 1 to 8 m, 0.67 at 17.5 m, silence at 30 m, where SoundDefinition.flMaxRange is 30 too. HYPOTHESIS: a point's value is the loudness
#   less 1, and the numbers of the shapes between them are the order of _shaped() (only 4, a line, 7 and 9 are met in the talks'). Not played: the spread, the cone, the height.
# WHAT GIVES WAY: the bus the sound plays on and those over it, with their own lists (voice_lines.gd duck): under a voice out of
#   nowhere and a journal the music goes down by 6 dB, under a talk or chatter it does not.
# THE STATE OF A TALK: its effect group sets the audio state 3733891734 to 907456797 (TriggerEventSetAudioState). In the Init bank the bus the
#   placed sounds of a place play on is 6 dB down in that state (state_db below); music and the rest have no value for it.

const EventSound = preload("res://viewer/event_sound.gd")
const WwiseMusic = preload("res://viewer/wwise_music.gd")
const GLOBAL_AV := 56204
const IN_ORDER := ["snoGlobalChatterSound", "snoPersonalChatterSound", "snoLocalChatterSound", "snoQuestIGCSound", "snoInteractiveIGCSound",
	"snoDisembodiedVoiceSound", "snoEmoteSound"]
const JOURNAL := "snoJournalVOSound"
const T_FADES := 14
const CURVES := 19                 # an attenuation's indexes of its curves; the first is the loudness's
const LOUDNESS_DB := [0, 4]        # a state's values that change a bus's loudness: its own volume, its output's

static var _defaults := {}
static var _sounds := {}           # sound -> facts()
static var _lock := Mutex.new()


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


## The sound of a line: `over` its own, `kind` eConvType, `journal` bJournalVO. -1: none.
static func of_line(st, over: int, kind: int, journal: bool) -> int:
	if over > 0:
		return over
	_lock.lock()
	var d: Dictionary = _defaults
	_lock.unlock()
	if d.is_empty():
		var r = JSON.parse_string(st.record_json(GLOBAL_AV))
		var all = r.ptContent[0].get("tConversationDefaultSounds") if r is Dictionary and r.get("ptContent") is Array and not r.ptContent.is_empty() else null
		d = {"read": true}
		for k in (all if all is Dictionary else {}):
			d[k] = _sno(all[k])
		_lock.lock()
		_defaults = d
		_lock.unlock()
	return int(d.get(JOURNAL if journal else IN_ORDER[kind] if kind >= 0 and kind < IN_ORDER.size() else "", -1))


## {"db", "bus", "curve": [[m, loudness, shape]] ([]: the same everywhere), "range": m}.
static func facts(st, sound: int) -> Dictionary:
	_lock.lock()
	var had = _sounds.get(sound)
	_lock.unlock()
	if had != null:
		return had
	var out := {"db": 0.0, "bus": 0, "curve": [], "range": 0.0}
	var r = JSON.parse_string(st.record_json(sound)) if sound > 0 else null
	if r is Dictionary:
		out.range = float(r.get("flMaxRange", 0.0))
		var bank := EventSound.bank_of(st, _sno(r.get("snoSoundBankMetaData"))) if _sno(r.get("snoSoundBankMetaData")) > 0 else {"items": {}}
		out.merge(of_event(bank, int(r.get("unk_fec55de", -1))), true)
	_lock.lock()
	_sounds[sound] = out
	_lock.unlock()
	return out


## The same of an event of a bank opened already.
static func of_event(bank: Dictionary, event: int) -> Dictionary:
	var out := {"db": 0.0, "bus": 0, "curve": []}
	var at := WwiseMusic.event_target(bank, event) if bank.items.has(event) else -1
	var fades := 0
	for step in EventSound.DEEPEST:
		var base := EventSound.base_of(bank, at)
		if base.is_empty():
			break
		if step == 0:
			out.db = EventSound._db(base)
		if int(out.bus) == 0:
			out.bus = int(base.bus)
		if fades == 0:
			fades = int(base.fades)
		at = int(base.parent)
	out.curve = curve_of(bank, fades)
	return out


## The loudness over the distance of an attenuation: [[m, loudness (1 as it is), shape to the next]].
static func curve_of(bank: Dictionary, id: int) -> Array:
	var it = bank.items.get(id)
	if it == null or int(it[0]) != T_FADES or int(it[2]) < 2 + CURVES + 1:
		return []
	var b: PackedByteArray = bank.bytes
	var o := int(it[1])
	var lim := o + int(it[2])
	if b.decode_u8(o + 1) != 0:
		return []      # with a cone its angles come first: none of the talks' has one
	var which := b.decode_s8(o + 2)
	var n := b.decode_u8(o + 2 + CURVES)
	o += 3 + CURVES
	for c in n:
		if o + 3 > lim:
			return []
		var points := b.decode_u16(o + 1)
		o += 3
		if o + 12 * points > lim:
			return []
		if c == which:
			var out := []
			for i in points:
				out.append([b.decode_float(o + 12 * i), clampf(1.0 + b.decode_float(o + 12 * i + 4), 0.0, 1.0), b.decode_u32(o + 12 * i + 8)])
			return out
		o += 12 * points
	return []


## How loud it is `far` metres off, 0 to 1.
static func loudness(curve: Array, far: float) -> float:
	if curve.is_empty() or far <= float(curve[0][0]):
		return float(curve[0][1]) if not curve.is_empty() else 1.0
	for i in curve.size() - 1:
		if far <= float(curve[i + 1][0]):
			var t := (far - float(curve[i][0])) / maxf(float(curve[i + 1][0]) - float(curve[i][0]), 0.001)
			return lerpf(curve[i][1], curve[i + 1][1], _shaped(t, int(curve[i][2])))
	return float(curve[-1][1])


# The shape between two points, 0 to 1 over 0 to 1.
static func _shaped(t: float, shape: int) -> float:
	match shape:
		0: return 1.0 - pow(1.0 - t, 3.0)
		1: return sin(t * PI / 2.0)
		2: return t * (3.0 - t) / 2.0
		3: return lerpf(t, 0.5 + 4.0 * pow(t - 0.5, 3.0), 0.5)
		5: return t * t * (3.0 - 2.0 * t)
		6: return t * (t + 1.0) / 2.0
		7: return 1.0 - cos(t * PI / 2.0)
		8: return t * t * t
		9: return 0.0
	return t


## What gives way under a sound of `bus`: {"db", "out", "in"} of the music; db 0 where nothing. `init`: voice_lines.gd duck().
static func gives_way(init: Dictionary, bus: int) -> Dictionary:
	var best := {"db": 0.0, "out": 0.0, "in": 0.0}
	var at := bus
	for step in 16:
		if at == 0 or not init.get("parent", {}).has(at):
			break
		var d = init.get("by_bus", {}).get(at)
		if d != null and float(d.db) < float(best.db):
			best = d
		at = int(init.parent[at])
	return best


## How much louder (dB) a bus and those over it are in the states that are on. `init`: duck(), which keeps the buses' bytes.
static func state_db(init: Dictionary, bus: int, states: Dictionary) -> float:
	var sum := 0.0
	var at := bus
	for step in 16:
		if at == 0 or not init.get("parent", {}).has(at):
			break
		for group in states:
			if int(states[group]) != 0:
				sum += _in_state(init.get("bodies", {}).get(at, PackedByteArray()), int(group), int(states[group]))
		at = int(init.parent[at])
	return sum


# A bus's states: {group u32, when u8, count u8, [{state u32, n u16, ids u16 each, values f32 each}]}, found by the group's number.
static func _in_state(b: PackedByteArray, group: int, state: int) -> float:
	var o := b.find(group & 0xff)
	while o >= 0 and o + 6 <= b.size():
		if int(b.decode_u32(o)) == group:
			var p := o + 6
			var sum := 0.0
			for i in b.decode_u8(o + 5):
				if p + 6 > b.size():
					return 0.0
				var n := b.decode_u16(p + 4)
				if p + 6 + 6 * n > b.size():
					return 0.0
				if int(b.decode_u32(p)) == state:
					for k in n:
						if b.decode_u16(p + 6 + 2 * k) in LOUDNESS_DB:
							sum += b.decode_float(p + 6 + 2 * n + 4 * k)
				p += 6 + 6 * n
			return sum if is_finite(sum) and absf(sum) <= 96.3 else 0.0
		o = b.find(group & 0xff, o + 1)
	return 0.0
