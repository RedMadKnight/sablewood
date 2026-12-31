# How far apart two bodies stand for a blow. The walk grid's floors lie every half metre and the game's files put some foes
# up to 1.5 m under or over them, so that on a slope two who stand against each other were out of each other's reach by the
# height alone: the hero ended his way beside a foe he could not strike, and the foe beside him did not strike either.
# It is so with the markers too: Eru's (1690708:2) lies at 0 where the floor is at 0.5 to 1.0, and one who came back to his
# after a fight stood at none. OURS (fight.reach_height): so many metres of height count nothing, what is over it counts in full. A floor above or below
# (2.5 m and more) stays out of a sword's reach.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")


## Metres between two places, their bodies not taken off.
static func apart(a: Vector3, b: Vector3) -> float:
	var up := maxf(0.0, absf(a.z - b.z) - Rules.num("fight.reach_height", 1.5))
	return sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y) + up * up)
