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


## The phases in the order they are played: [{"phase", "permutation", "loop", "seconds"}], [] for a clip without any of them.
## `lengths`: seconds of each permutation; `loop_seconds`: OURS, above; below 0: one round of its clip.
static func chain(power: Dictionary, permutations: Array, lengths: Array, loop_seconds: float, holds := Callable()) -> Array:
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
