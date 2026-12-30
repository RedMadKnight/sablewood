# How many a spawner at work puts out (scenes.gd _lot_now), by what its record names. No game files, no window.
#   Godot --headless --path <repo> res://viewer/checks/check_spawn_waves.tscn
extends Node

const Scenes = preload("res://viewer/scenes.gd")
var bad := 0


func _is(got: int, want: int, what: String) -> void:
	print("check: %s %s: %d" % ["ok  " if got == want else "FAIL", what, got])
	bad += 0 if got == want else 1


func _of(most_alive: int, most_total: int, made: int, once: bool) -> Dictionary:
	return {"sp": {"most_alive": most_alive, "most_total": most_total}, "made": made, "once": once}


func _ready() -> void:
	_is(Scenes._lot_now(_of(0, 0, 0, true), 0, 1), 1, "neither number named: the first lot")
	_is(Scenes._lot_now(_of(0, 0, 1, true), 0, 1), 0, "and no other")
	_is(Scenes._lot_now(_of(0, 0, 1, false), 1, 1), 0, "more kills counted: none while the last lot stands")
	_is(Scenes._lot_now(_of(0, 0, 1, false), 0, 2), 2, "another once it has fallen")
	_is(Scenes._lot_now(_of(6, 0, 20, true), 4, 3), 2, "so many alive at once, without end")
	_is(Scenes._lot_now(_of(0, 4, 3, true), 0, 2), 1, "so many in all")
	print("check: all well" if bad == 0 else "check: %d failed" % bad)
	get_tree().quit(0 if bad == 0 else 1)
