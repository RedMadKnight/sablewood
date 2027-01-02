# The phases of a power's clip (making ready, a loop, the end), from the records:
#   PowerDefinition.arPhases[] {__type PowerPhaseOneShot or PowerPhaseLoop, tPhaseName, arPhaseJumps[]}; a jump
#       {__type, tPhaseToJumpTo, bEnd, flSeconds, arConditions}: PhaseJumpAnimEnd when the clip has ended, PhaseJumpDurationReached
#       after flSeconds, others when the power's script or the game says so (PhaseJumpScriptTriggeredEvent, ...StoppedChannelling);
#   PowerDefinition.ptPhaseInitialization[0].arPhaseJumps[]: the phase it begins with, where one is named;
#   AnimationDefinition.ptPermutations[].tPhaseName: the permutation played in a phase.
# HYPOTHESIS: a jump with bEnd ends the power (its target is often the hash 2211109580, which permutations without a phase
#   have too); without ptPhaseInitialization the first of arPhases begins; of a phase's jumps the earliest counts; one with
#   conditions is left out, as they are not judged here.
# OURS: a loop only the script ends lasts fight.phase_loop s; a one-shot only the script ends goes on when its clip has ended.
extends RefCounted

const LOOP := "PowerPhaseLoop"
const MOST := 8      # OURS: phases at the most


# `holds`: whether a condition holds (hero_moves.gd); without it a jump that has any is left out.
static func _free(ph: Dictionary, holds := Callable()) -> Array:
	return (ph.get("arPhaseJumps", []) as Array).filter(func(j): return j is Dictionary and (not (j.get("arConditions") is Array) or (j.arConditions as Array).is_empty() \
		or holds.is_valid() and (j.arConditions as Array).all(holds)))


## The phases a power may begin with, by its own conditions: [[phase, [condition]]] in the record's order, each asked once those before it
## failed; one without a condition ends the list (it is what chain() begins with). One with a condition not judged here is left out.
## A condition (judged by holds_now): ["chance", 0..1] | ["near", m, inverse] (PowerConditionDistanceToTarget.flDistance) | ["side", the middle,
## the tolerance, inverse] in rad (Type_1eae776: unk_1058a07, aTolerance) | ["foe", inverse] (PowerConditionHasActorTarget).
## | ["health", share, inverse] (PowerConditionHasHealth.flHealthPercent). HYPOTHESIS: it has at least that share of its own life, whatever
## eSubject says (0 on Lilith's, 1 on the staggers of the Harbinger, which he uses on himself).
## The phases named "left" stand at +0.79, +0.70, +1.57 and "right" at the same below 0, "center" at 0: to the left is above 0, as a model turns.
static func choices(power: Dictionary, value: Callable) -> Array:
	var out := []
	var begins = power.get("ptPhaseInitialization")
	if begins is Array and not begins.is_empty() and begins[0] is Dictionary:
		for j in begins[0].get("arPhaseJumps", []):
			if not (j is Dictionary):
				continue
			var why: Array = j.arConditions if j.get("arConditions") is Array else []
			if why.is_empty():
				break
			var all := why.map(func(c): return _condition(c, value) if c is Dictionary else [])
			if all.all(func(c): return not (c as Array).is_empty()):
				out.append([int(j.get("tPhaseToJumpTo", 0)), all])
	# a jump further on that asks for its own life (Lilith_p1_Boss_HeartCrucible_5: one end above 40 per cent, another below): judged as it begins
	if out.is_empty():
		for ph in power.get("arPhases", []):
			for j in ph.get("arPhaseJumps", []) if ph is Dictionary else []:
				if j is Dictionary and j.get("arConditions") is Array and (j.arConditions as Array).size() == 1:
					var one := _condition(j.arConditions[0], value)
					if not one.is_empty() and one[0] == "health" and not out.any(func(o): return o[1] == [one]):
						out.append([0, [one]])
	return out


## The `holds` of chain() for a way chosen by choices(): a condition of life within it holds as that one does; others are left out as ever.
static func by_life(conditions: Array) -> Callable:
	var mine := conditions.filter(func(c): return c[0] == "health")
	if mine.is_empty():
		return Callable()
	return func(c) -> bool:
		return c is Dictionary and String(c.get("__type", "")) == "PowerConditionHasHealth" and is_equal_approx(float(c.get("flHealthPercent", 0.0)), float(mine[0][1])) \
			and (int(c.get("bInverse", 0)) != 0) == bool(mine[0][2])


static func _condition(c: Dictionary, value: Callable) -> Array:
	var inverse := int(c.get("bInverse", 0)) != 0
	match String(c.get("__type", "")):
		"PowerConditionOnChance":
			var v = value.call(String((c.get("tChance", {}) as Dictionary).get("formula", "")))
			return ["chance", 1.0 - float(v) if inverse else float(v)] if v != null else []
		"PowerConditionDistanceToTarget":
			return ["near", float(c.get("flDistance", 0.0)), inverse]
		"PowerConditionHasActorTarget":
			return ["foe", inverse]
		"PowerConditionHasHealth":
			return ["health", float(c.get("flHealthPercent", 0.0)), inverse]
		"Type_1eae776":
			return ["side", float(c.get("unk_1058a07", 0.0)), float(c.get("aTolerance", 0.0)), inverse]
	return []


## Whether the conditions hold now: `gap` m to the foe (OURS: between the bodies, as a reach is counted), `off` rad he stands to the left of
## the way it faces, `draw`: Callable() -> 0..1, `life`: the share left of its own.
static func holds_now(conditions: Array, gap: float, off: float, draw: Callable, life := 1.0) -> bool:
	for c in conditions:
		match String(c[0]):
			"chance":
				if float(draw.call()) >= float(c[1]):
					return false
			"near":
				if (gap <= float(c[1])) == bool(c[2]):
					return false
			"side":
				if (absf(angle_difference(float(c[1]), off)) <= float(c[2])) == bool(c[3]):
					return false
			"health":
				if (life >= float(c[1])) == bool(c[2]):
					return false
			"foe":
				if bool(c[1]):
					return false
	return true


## The phases in the order they are played: [{"phase", "permutation", "loop", "seconds"}], [] for a clip without any of them.
## `from`: the phase it begins with (choices, above), 0 for the record's.
## `lengths`: seconds of each permutation; `loop_seconds`: OURS, above; below 0: one round of its clip.
static func chain(power: Dictionary, permutations: Array, lengths: Array, loop_seconds: float, holds := Callable(), from := 0) -> Array:
	var phases := {}
	var at := 0
	for ph in power.get("arPhases", []):
		if ph is Dictionary and int(ph.get("tPhaseName", 0)) != 0:
			phases[int(ph.tPhaseName)] = ph
			if at == 0:
				at = int(ph.tPhaseName)
	var begins = power.get("ptPhaseInitialization")
	if begins is Array and not begins.is_empty() and begins[0] is Dictionary:
		for j in _free(begins[0], holds):
			if phases.has(int(j.get("tPhaseToJumpTo", 0))):
				at = int(j.tPhaseToJumpTo)
				break
	if phases.has(from):
		at = from
	var out := []
	var been := {}
	while phases.has(at) and not been.has(at) and out.size() < MOST:
		been[at] = true
		var ph: Dictionary = phases[at]
		var loop := String(ph.get("__type", "")) == LOOP
		var perm := -1
		for i in permutations.size():
			if permutations[i] is Dictionary and int(permutations[i].get("tPhaseName", 0)) == at:
				perm = i
				break
		var seconds := INF
		var next := 0
		for j in _free(ph, holds):
			var t := INF
			match String(j.get("__type", "")):
				"PhaseJumpAnimEnd":
					t = float(lengths[perm]) if perm >= 0 else 0.0
				"PhaseJumpDurationReached":
					t = float(j.get("flSeconds", 0.0))
			if t < seconds:
				seconds = t
				next = 0 if int(j.get("bEnd", 0)) != 0 else int(j.get("tPhaseToJumpTo", 0))
		if seconds == INF:
			seconds = loop_seconds if loop and loop_seconds >= 0.0 else float(lengths[perm]) if perm >= 0 else 0.0
			for j in _free(ph, holds):
				if int(j.get("bEnd", 0)) == 0:
					next = int(j.get("tPhaseToJumpTo", 0))
					break
		if perm >= 0 and seconds > 0.0:
			out.append({"phase": at, "permutation": perm, "loop": loop, "seconds": seconds})
		elif out.is_empty():
			return []      # it has no clip for its beginning: the clip is played as one
		at = next
	return out
