# How many foes do what beside their blows, as combat.gd reads them (monster().casts, .summons, .attacks' "later"): every
# actor with a monster family whose team is the foes'. No window, no world; the actors are read by three threads.
#   Godot --headless --path <repo> res://viewer/checks/census_casts.tscn -- <game dir> <definitions.json> [part=<n>/<of>] [casts=all]
# `part`: one of so many parts of the actors, for a machine that does not get through them all in a minute.
extends Node

const Combat = preload("res://viewer/combat.gd")
const Stats = preload("res://viewer/stats.gd")
const Rules = preload("res://viewer/rules.gd")
const Casts = preload("res://viewer/monster_casts.gd")
const Depends = preload("res://viewer/depends.gd")
const StateLooks = preload("res://viewer/state_looks.gd")

var _args: PackedStringArray
var _ids := []
var _found := []
var _lock := Mutex.new()


func _read(part: int, storage) -> void:
	var c := Combat.new(storage)
	for i in range(part, _ids.size(), 3):
		if not String(storage.record_json(int(_ids[i]))).contains("snoMonsterFamily"):
			continue
		var m: Dictionary = c.monster(int(_ids[i]))
		if not m.is_empty():
			_lock.lock()
			_found.append(m)
			_lock.unlock()


# With casts=all (fight.casts_by_ai off while they are read): what the rule takes away from whom (monster_casts.gd left_out).
func _unnamed(s) -> void:
	if not ("casts=all" in _args):
		return
	Rules._own.erase("fight.casts_by_ai")
	var n := {"foes": 0, "silent": 0, "some": 0, "all": 0}
	var bosses := []
	var others := []
	for m in _found:
		if (m.attacks as Array).is_empty() or (m.casts as Array).is_empty():
			continue
		n.foes += 1
		var r: Dictionary = JSON.parse_string(s.record_json(int(m.actor)))
		var ai: Array = r.ptMonsterData[0].get("arAIBehaviors", [])
		var by: Dictionary = Depends.ai_powers(s, ai.filter(func(x): return x != null).map(Combat._sno))
		n.silent += int(not ((m.attacks as Array) + (m.casts as Array)).any(func(k): return by.has(int(k.power))))
		var gone: Dictionary = Casts.left_out(s, int(m.actor), ai, m.attacks, m.casts)
		if gone.is_empty():
			continue
		n.some += 1
		n.all += int(gone.size() == (m.casts as Array).size())
		var name := String(s.sno_info(int(m.actor)).get("name", ""))
		var text := "%s (%d of %d): %s" % [name, gone.size(), (m.casts as Array).size(), ", ".join((m.casts as Array).filter(func(k): return gone.has(int(k.power))).map(func(k): return "%s of the set %s" % [k.name, k.set]))]
		(bosses if int(m.rarity) >= 4 or name.to_lower().contains("boss") else others).append(text)
	print("census: AI: of %d foes with casts %d have an AI that names none of their powers; %d lose something, %d all of it" % [n.foes, n.silent, n.some, n.all])
	for t in bosses:
		print("census: AI: boss: ", t)
	for t in others:
		print("census: AI: other: ", t)


func _ready() -> void:
	_args = OS.get_cmdline_user_args()
	if "casts=all" in _args:
		Rules.flag("fight.casts_by_ai", true)      # (the rules are read before one is changed, here alone)
		Rules._own["fight.casts_by_ai"] = false
	var stores := []
	for i in 3:
		var s = ClassDB.instantiate("SwStorage")
		s.open(_args[0])
		s.load_definitions(_args[1])
		stores.append(s)
	var part := [0, 1]
	for a in _args:
		if a.begins_with("part="):
			part = Array(a.trim_prefix("part=").split("/")).map(func(x): return int(x))
	var all: Array = stores[0].toc_entries(1)
	for i in range(int(part[0]), all.size(), int(part[1])):
		_ids.append(int(all[i].id))
	var threads := []
	for i in 3:
		var t := Thread.new()
		t.start(_read.bind(i, stores[i]))
		threads.append(t)
	for t in threads:
		t.wait_to_finish()
	_unnamed(stores[0])
	var kinds := {}      # kind -> [foes, {power name: foes}]
	var fighters := 0
	var any := 0
	var later := {}
	var late_foes := 0
	var callers := 0
	for m in _found:
		if (m.attacks as Array).is_empty():
			continue
		fighters += 1
		any += int(not (m.casts as Array).is_empty())
		callers += int(not (m.summons.who as Array).is_empty())
		var seen := {}
		for k in m.casts:
			if not kinds.has(k.cast):
				kinds[k.cast] = [0, {}]
			kinds[k.cast][1][k.name] = int(kinds[k.cast][1].get(k.name, 0)) + 1
			if not seen.has(k.cast):
				kinds[k.cast][0] += 1
			seen[k.cast] = true
		var has := false
		for at in m.attacks:
			if not (at.later as Array).is_empty():
				later[at.name] = int(later.get(at.name, 0)) + 1
				has = true
		late_foes += int(has)
	print("census: %d actors, %d foes, %d with a blow; %d of these cast something; %d name whom they may call; %d have a blow of several payloads (%d powers)" % [
		_ids.size(), _found.size(), fighters, any, callers, late_foes, later.size()])
	for k in kinds:
		var names: Array = (kinds[k][1] as Dictionary).keys()
		names.sort_custom(func(x, y): return int(kinds[k][1][x]) > int(kinds[k][1][y]))
		print("census: %s: %d foes, %d powers: %s" % [k, kinds[k][0], names.size(), ", ".join(names.slice(0, 40).map(func(n): return "%s %d" % [n, kinds[k][1][n]]))])
	# the clips in phases and what is seen of the casts
	var casts := {}
	var parts := {"casts": {}, "attacks": {}}
	for m in _found:
		for k in m.casts:
			if not casts.has(k.name) or (casts[k.name].shows as Array).is_empty():
				casts[k.name] = k
				k["variant"] = int(JSON.parse_string(stores[0].record_json(int(m.actor))).get("eVariantType", -1))
		for what in parts:
			for k in m[what]:
				if (k.steps as Array).size() > 1:
					parts[what][k.name] = true
	print("census: clips in several phases: %d casts, %d attacks" % [parts.casts.size(), parts.attacks.size()])
	var shown := []
	var bare := []
	for name in casts:
		var items := []
		for e in casts[name].shows:
			StateLooks._events(stores[0], int(String(e.name).trim_prefix("clip").trim_prefix("fx").split("@")[0]), 0.0, 0, false, 0, 0, Transform3D.IDENTITY, false, items, int(casts[name].variant))
		(shown if items.any(func(e): return e.has("particle") or e.has("color")) else bare).append("%s %s" % [casts[name].cast, name])
	print("census: effects to show: %d casts: %s" % [shown.size(), ", ".join(shown)])
	print("census: none: %d casts: %s" % [bare.size(), ", ".join(bare)])
	get_tree().quit()
