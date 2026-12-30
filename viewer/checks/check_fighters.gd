# The actors a fight has to do with (combat.gd fighters): the kept list is at all times the one chosen anew, as actors come a few
# a frame, go, break and are given states. Made-up records. No game files, no window.
#   Godot --headless --path <repo> res://viewer/checks/check_fighters.tscn
extends Node3D

const Combat = preload("res://viewer/combat.gd")
var bad := 0


class Store:
	func record_json(_id: int) -> String:
		return "null"
	func info() -> Dictionary:
		return {}
	func toc_entries(_group: int) -> Array:
		return []


class Amb:
	var actors := []


func _ready() -> void:
	preload("res://viewer/stats.gd")._attributes = {"": {}}
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var c = Combat.new(Store.new())
	var amb := Amb.new()
	c.ambient = amb
	for id in 12:
		c._met[id] = true
		c._monsters[id] = {"attack": {}} if id < 3 else {}
	var wrong := 0
	var fewer := 0
	for step in 600:
		var what := rng.randi() % 10
		if what < 7:
			for i in rng.randi_range(1, 4):
				amb.actors.append({"actor": rng.randi() % 14})      # (12 and 13: not met yet)
		elif what == 7 and amb.actors.size() > 4:
			var one = amb.actors[rng.randi() % amb.actors.size()]
			amb.actors = amb.actors.filter(func(a): return not is_same(a, one))
		elif what == 8 and not amb.actors.is_empty():
			amb.actors[rng.randi() % amb.actors.size()]["fight"] = {"state": "dead"}
			c._fighters_n = -1      # (as _died and the laying of a state do)
		var before = c._fighters
		var now: Array = c.fighters()
		fewer += 1 if is_same(before, now) else 0
		if now != c._fighters_in(amb.actors):
			wrong += 1
	print("check: %s %d of 600 lists are another than chosen anew; %d times the one before served" % ["ok  " if wrong == 0 else "FAIL", wrong, fewer])
	bad += wrong
	print("check: all well" if bad == 0 else "check: failed")
	get_tree().quit(0 if bad == 0 else 1)
