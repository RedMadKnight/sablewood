# What becomes of a thing an effect group's event made, once that which bears it ends: TriggerEventBaseWithDuration.tCleanup, and how a
# group goes round again. docs/14_effects.md E11.
# From the game (all 35,340 groups of the files read, events with the field): tCleanup {eOnOwnerDeath, eOnAnimationEnd, eOnSequenceEnd,
#   eOnOwnerResurrection, eOnOwnerDeletion, eOnOwnerPaused}, each 0 to 4; AddObject has 107,384 of them, the commonest 1 at death and deletion.
# HYPOTHESIS, by who has what: 0 nothing, it plays on (bursts, the rustle of a step); 1 gone at once (the people of films, a cup in a hand,
#   13,250 rustles at the end of their clip); 2 let out (the embers and trails of missiles, standing circles, which have outros of their own):
#   the same pair as the events DeleteObject and OutroObject. Another value (4 and 2 of eOnOwnerPaused) is not used: nobody pauses here.
#   dwEffectFlags bit 3: the group goes round again each flDuration and a pause from tLoopDelay (71 groups: drips 3 s and 0.2 to 3.8, a smith's
#   sparks 1 s, one who reads 30 s).
# NOT READ: eOnSequenceEnd (the films end all theirs together, in play a group's things have times of their own), eOnOwnerResurrection.
extends RefCounted

enum { KEEP, CUT, OUT }
const ROUND := 8      # dwEffectFlags bit 3


static func of(ev: Dictionary) -> Dictionary:
	var c = ev.get("tCleanup")
	if not (c is Dictionary):
		return {}
	return {"dead": int(c.get("eOnOwnerDeath", 0)), "clip": int(c.get("eOnAnimationEnd", 0)), "gone": int(c.get("eOnOwnerDeletion", 0))}


## How a group goes round: {"long", "least", "most" (s of pause)}, {} when it does not.
static func round_of(rec: Dictionary) -> Dictionary:
	var long = rec.get("flDuration", 0.0)
	if int(rec.get("dwEffectFlags", 0)) & ROUND == 0 or not (long is float or long is int) or float(long) <= 0.0:
		return {}
	var p = rec.get("tLoopDelay")
	var a := float(p[0]) if p is Array and (p as Array).size() > 1 else 0.0
	var b := float(p[1]) if p is Array and (p as Array).size() > 1 else 0.0
	return {"long": float(long), "least": minf(a, b), "most": maxf(a, b)}
