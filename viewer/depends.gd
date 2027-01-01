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
const EFFECTS := 14

static var _of := {}                 # group -> {sno -> [group, sno, group, sno, ...]}
static var _by := {}                 # actor -> [the actors that depend on it]
static var _read := false
static var _lock := Mutex.new()


static func _need(storage) -> void:      # (within the lock)
	if not _read:
		_read = true
		_of = table(storage.read(TABLE)) if storage.has_method("read") else {}
		for who in _of.get(ACTORS, {}):
			for a in _picked(_of[ACTORS][who], ACTORS):
				if a != who:
					(_by.get_or_add(a, []) as Array).append(who)


## The actors a power depends on.
static func actors_of(storage, power: int) -> Array:
	_lock.lock()
	_need(storage)
	var out := _picked((_of.get(POWERS, {}) as Dictionary).get(power, PackedInt32Array()), ACTORS)
	_lock.unlock()
	return out


## The effect groups a power depends on: what it plays and leaves, by its record and by its script.
static func effects_of(storage, power: int) -> Array:
	_lock.lock()
	_need(storage)
	var out := _picked((_of.get(POWERS, {}) as Dictionary).get(power, PackedInt32Array()), EFFECTS)
	_lock.unlock()
	return out


## The powers a power depends on.
static func powers_of(storage, power: int) -> Array:
	_lock.lock()
	_need(storage)
	var out := _picked((_of.get(POWERS, {}) as Dictionary).get(power, PackedInt32Array()), POWERS)
	_lock.unlock()
	return out


## The powers that a power brings about by way of an AI state: MonsterAffix_Frozen (179737) -> state 179740 -> MonsterAffix_Frozen_Cast.
static func state_powers(storage, power: int) -> Array:
	_lock.lock()
	_need(storage)
	var out := []
	for s in _picked((_of.get(POWERS, {}) as Dictionary).get(power, PackedInt32Array()), AI_STATES):
		out.append_array(_picked((_of.get(AI_STATES, {}) as Dictionary).get(s, PackedInt32Array()), POWERS).filter(func(p): return not out.has(p)))
	_lock.unlock()
	return out


## The powers the AI of these behaviours leads to: power -> true; {} when the table knows none of them. A behaviour depends on its
## states and powers, a state on powers; from there two steps more (HYPOTHESIS: a power that one of these depends on is set off by it,
## vampire_brute_attk_impale -> vampire_brute_blood_frenzy; a power may also lead to another state or behaviour).
const STEPS := 4
static func ai_powers(storage, behaviours: Array) -> Dictionary:
	var out := {}
	_lock.lock()
	_need(storage)
	_walk(behaviours.map(func(b): return [AI, int(b)]), STEPS, out)
	_lock.unlock()
	return out


## The powers these behaviours and their states name themselves, in the table's order.
static func ai_names(storage, behaviours: Array) -> Array:
	var out := {}
	_lock.lock()
	_need(storage)
	for b in behaviours:
		var refs: PackedInt32Array = (_of.get(AI, {}) as Dictionary).get(int(b), PackedInt32Array())
		for p in _picked(refs, POWERS):
			out[p] = true
		for state in _picked(refs, AI_STATES):
			for p in _picked((_of.get(AI_STATES, {}) as Dictionary).get(state, PackedInt32Array()), POWERS):
				out[p] = true
	_lock.unlock()
	return out.keys()


## The powers the actor's own record depends on, and those of the actors that depend on it (its spawners) and of their AI.
static func beside(storage, actor: int) -> Dictionary:
	var out := {}
	_lock.lock()
	_need(storage)
	for who in [actor] + (_by.get(actor, []) as Array):
		var refs: PackedInt32Array = (_of.get(ACTORS, {}) as Dictionary).get(who, PackedInt32Array())
		for p in _picked(refs, POWERS):
			out[p] = true
		if who != actor:
			_walk(_picked(refs, AI).map(func(b): return [AI, b]), STEPS, out)
	_lock.unlock()
	return out


static func _walk(from: Array, steps: int, out: Dictionary) -> void:      # (within the lock)
	var seen := {}
	while steps > 0 and not from.is_empty():
		var next := []
		for e in from:
			var refs: PackedInt32Array = (_of.get(e[0], {}) as Dictionary).get(e[1], PackedInt32Array())
			for i in range(0, refs.size(), 2):
				var to := [refs[i], refs[i + 1]]
				if to[0] == ACTORS or seen.has(to):
					continue
				seen[to] = true
				next.append(to)
				if to[0] == POWERS:
					out[to[1]] = true
		from = next
		steps -= 1


static func _picked(refs: PackedInt32Array, group: int) -> Array:
	var out := []
	for i in range(0, refs.size(), 2):
		if refs[i] == group:
			out.append(refs[i + 1])
	return out


# u32 N; N x {i32 group, i32 sno, u32 count, u32 first}; u32 M; M x {i32 group, i32 sno}
static func table(b: PackedByteArray) -> Dictionary:
	var out := {ACTORS: {}, POWERS: {}, AI: {}, AI_STATES: {}}
	var wanted := {ACTORS: [ACTORS, AI, POWERS], POWERS: [ACTORS, AI, AI_STATES, POWERS, EFFECTS], AI: [AI_STATES, POWERS], AI_STATES: [POWERS]}
	if b.size() < 8:
		return out
	var n := int(b.decode_u32(0))
	var refs := 4 + n * 16 + 4
	if refs > b.size():
		return out
	var rows := b.slice(4, 4 + n * 16).to_int32_array()
	for k in n:
		var group := rows[k * 4]
		if group != POWERS and group != ACTORS and group != AI and group != AI_STATES:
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
