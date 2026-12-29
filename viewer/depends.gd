# The game's own list of what each record depends on (base/DependencyTable.dat, docs/11_helper_tables.md DT): what of it a
# fight asks. The table (54 MB) is read once a run, by whoever reads the first foe's records (the worker).
#   a power's actors: its missiles (missiles.gd);
#   a foe's AI: ActorDefinition.ptMonsterData[0].arAIBehaviors are ids of group 3, whose records the client does not hold, but
#       the table has what they depend on: AI states (group 4) and powers (29), and a state's powers. spider_adult (159858): behaviour
#       156785 -> state 156786 -> spider_adult_attack, spider_adult_webshot, spider_adult_cold_barrage.
extends RefCounted

const TABLE := "base/DependencyTable.dat"
const ACTORS := 1
const AI := 3
const AI_STATES := 4
const POWERS := 29

static var _of := {}                 # group -> {sno -> [group, sno, group, sno, ...]}
static var _read := false
static var _lock := Mutex.new()


static func _need(storage) -> void:      # (within the lock)
	if not _read:
		_read = true
		_of = table(storage.read(TABLE)) if storage.has_method("read") else {}


## The actors a power depends on.
static func actors_of(storage, power: int) -> Array:
	_lock.lock()
	_need(storage)
	var out := _picked((_of.get(POWERS, {}) as Dictionary).get(power, PackedInt32Array()), ACTORS)
	_lock.unlock()
	return out


## The powers the AI of these behaviours names, itself or by its states, and those they set off: power -> true; {} when the table knows none of them.
static func ai_powers(storage, behaviours: Array) -> Dictionary:
	var out := {}
	_lock.lock()
	_need(storage)
	var ais: Dictionary = _of.get(AI, {})
	var states: Dictionary = _of.get(AI_STATES, {})
	for b in behaviours:
		var refs: PackedInt32Array = ais.get(int(b), PackedInt32Array())
		for p in _picked(refs, POWERS):
			out[p] = true
		for s in _picked(refs, AI_STATES):
			for p in _picked(states.get(s, PackedInt32Array()), POWERS):
				out[p] = true
	# HYPOTHESIS: a power that one of these depends on is set off by it (vampire_brute_attk_impale -> vampire_brute_blood_frenzy);
	# one step only
	for p in out.keys():
		for q in _picked((_of.get(POWERS, {}) as Dictionary).get(p, PackedInt32Array()), POWERS):
			out[q] = true
	_lock.unlock()
	return out


static func _picked(refs: PackedInt32Array, group: int) -> Array:
	var out := []
	for i in range(0, refs.size(), 2):
		if refs[i] == group:
			out.append(refs[i + 1])
	return out


# u32 N; N x {i32 group, i32 sno, u32 count, u32 first}; u32 M; M x {i32 group, i32 sno}
static func table(b: PackedByteArray) -> Dictionary:
	var out := {POWERS: {}, AI: {}, AI_STATES: {}}
	var wanted := {POWERS: [ACTORS, POWERS], AI: [AI_STATES, POWERS], AI_STATES: [POWERS]}
	if b.size() < 8:
		return out
	var n := int(b.decode_u32(0))
	var refs := 4 + n * 16 + 4
	if refs > b.size():
		return out
	var rows := b.slice(4, 4 + n * 16).to_int32_array()
	for k in n:
		var group := rows[k * 4]
		if group != POWERS and group != AI and group != AI_STATES:
			continue
		var of := PackedInt32Array()
		var first := rows[k * 4 + 3]
		for i in rows[k * 4 + 2]:
			var o := refs + (first + i) * 8
			if o + 8 <= b.size() and b.decode_s32(o) in wanted[group]:
				of.append(b.decode_s32(o))
				of.append(b.decode_s32(o + 4))
		if not of.is_empty():
			out[group][rows[k * 4 + 1]] = of
	return out
