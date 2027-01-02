# Who has fallen in the world and what was broken there, and for how long: a part of the world that is read again puts none of
# them down anew before their time (ambient.gd add, bodies.gd; population.gd keeps its groups itself, by the same clock).
# No file says when the game brings one back (its server does). OURS: the times world.*_back_after, counted in seconds this
# hero is played; one comes back only as its part of the world is read again, never before the hero's eyes. One the quest's
# phase asks the death of comes back at once when it fell before that phase (quest_runner.gd asks_death_of).
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const SaveGame = preload("res://viewer/save_game.gd")
const SAME_PLACE := 0.5      # m, OURS: within which a place kept is that of an actor (its record and its marker's place name it)

var _by := {}                # Vector2i (metres) -> [[actor, place, when, kind]]


## The clock: s this hero has been played; without a save in play s since the program began.
static func now() -> float:
	return float(SaveGame.time_played()) if SaveGame.current != "" else Time.get_ticks_msec() / 1000.0


## `kind`: "foe", "boss" or "thing".
static func back_after(kind: String) -> float:
	match kind:
		"boss": return Rules.num("world.bosses_back_after", 3600.0)
		"thing": return Rules.num("world.things_back_after", 600.0)
	return Rules.num("world.foes_back_after", 600.0)


func note(actor: int, at: Vector3, kind := "foe", at_time := INF) -> void:
	if actor <= 0:
		return
	var when := at_time if at_time != INF else now()
	var e := _find(actor, at)
	if not e.is_empty():      # (it had come back and fell again: the later fall counts)
		if at_time != INF or _due(e):
			e[2] = maxf(float(e[2]), when)
		return
	(_by.get_or_add(_cell(at), []) as Array).append([actor, at, when, kind])


## Whether the actor whose place is `at` still lies there. `brings_back` (actor, when it fell) -> true: it stands again all the same.
func lies(actor: int, at: Vector3, brings_back := Callable()) -> bool:
	var e := _find(actor, at)
	if e.is_empty():
		return false
	if _due(e) or (brings_back.is_valid() and brings_back.call(actor, float(e[2]))):
		(_by[_cell(e[1])] as Array).erase(e)
		return false
	return true


static func _due(e: Array) -> bool:
	return now() - float(e[2]) >= back_after(String(e[3]))


static func _cell(at: Vector3) -> Vector2i:
	return Vector2i(floori(at.x), floori(at.y))


func _find(actor: int, at: Vector3) -> Array:
	var c := _cell(at)
	for y in range(-1, 2):
		for x in range(-1, 2):
			for e in _by.get(c + Vector2i(x, y), []):
				if int(e[0]) == actor and (e[1] as Vector3).distance_to(at) <= SAME_PLACE:
					return e
	return []


## For the save: [[actor, x, y, z, when, kind]], those whose time is over left out.
func list() -> Array:
	var out := []
	for c in _by:
		for e in _by[c]:
			if not _due(e):
				out.append([e[0], e[1].x, e[1].y, e[1].z, e[2], e[3]])
	return out


## Those of a save. One written before the times were kept has none: it counts from now.
func take(from) -> void:
	for e in (from if from is Array else []):
		if e is Array and e.size() >= 4:
			note(int(e[0]), Vector3(e[1], e[2], e[3]), String(e[5]) if e.size() > 5 else "foe", minf(float(e[4]), now()) if e.size() > 4 else INF)
