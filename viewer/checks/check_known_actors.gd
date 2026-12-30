# A chunk's actors come in play (scenes.gd _late_add): those with nothing left to read are put down over the next frames, the
# nearest first; what is out of reach waits, and what is not read waits for the worker. Made up. No game files, no window.
#   Godot --headless --path <repo> res://viewer/checks/check_known_actors.tscn
extends Node3D

const Scenes = preload("res://viewer/scenes.gd")
var bad := 0


class Hero extends Node3D:
	var talk_spots := []


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


func _ready() -> void:
	var hero := Hero.new()
	add_child(hero)
	var part := Node3D.new()
	add_child(part)
	var sc = Scenes.new()
	sc.hero = hero
	sc._stream_models = {"1:0": null}
	sc._amb_clips = {11: {}}
	var list := []
	for i in 900:
		list.append({"key": "1:0", "actor": 11 if i % 3 else 12, "holder": part, "layout": {}, "i": i, "at": Vector3(900 - i, 0, 0)})
	sc._late_add(list)
	var at: Array = sc._late_queue.map(func(e): return 900 - int(e[1]))
	var near := at.duplicate()
	near.sort()
	_say(at.size() > 50 and at == near and at[-1] <= sc.LATE_REACH + sc.LATE_ROOM, "%d known ones in reach wait for the next frames, the nearest first (%d to %d m)" % [at.size(), at[0], at[-1]])
	var waits := 0
	for u in sc._late:
		waits += u.all.size()
	_say(waits + at.size() == 900 and sc._late.any(func(u): return u.acts.has(12) and u.all.size() == 300), "the rest, %d, wait: out of reach, or not read" % waits)
	sc.free()
	print("check: all well" if bad == 0 else "check: %d failed" % bad)
	get_tree().quit(0 if bad == 0 else 1)
