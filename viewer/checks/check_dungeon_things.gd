# A check of what the affixes of a dungeon put into it (dungeon_things.gd): whom of the pools, where, what a chest of theirs holds, and that
# they stand, are found, opened and kept in a made-up play.
#   timeout 110 Godot --headless --path <repo> res://viewer/checks/check_dungeon_things.tscn -- <game dir> <definitions.json>
# NOT CHECKED here: how they look and whether anything is in their way in a real dungeon.
extends Node

const Affixes = preload("res://viewer/dungeon_affixes.gd")
const Things = preload("res://viewer/dungeon_things.gd")
const Rules = preload("res://viewer/rules.gd")


class Ambient extends RefCounted:
	var actors := []


class Devices extends RefCounted:
	signal used(a: Dictionary, what: Dictionary)


class View extends Node:
	var hero: Node3D
	var ambient := Ambient.new()
	var devices := Devices.new()
	var asked := []
	func place_actors(items: Array, done: Callable) -> bool:
		var out := []
		for i in items:
			asked.append(int(i.actor))
			var n := Node3D.new()
			add_child(n)
			n.position = i.position
			ambient.actors.append({"actor": i.actor, "node": n})
			out.append({"node": n})
		done.call(out)
		return true


class Bag extends RefCounted:
	var items
	var level := 30
	var class_sno := -1
	var got := []
	var money := {}
	func add(one: Dictionary, _n: int) -> int:
		got.append(one)
		return 0
	func add_currency(m: int, n: int) -> void:
		money[m] = int(money.get(m, 0)) + n


class Play extends Node:
	var view: View
	var inventory: Bag


var failed := 0


func _say(good: bool, what: String) -> void:
	failed += int(not good)
	print("check: %s: %s" % ["ok" if good else "FAIL", what])


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check: FAIL: the game cannot be opened")
		get_tree().quit(2)
		return
	s.set_locale("plpl")
	Game.storage = s
	Affixes.path(s, "plpl")
	var d := Affixes.data(s)
	var by := {}
	for id in d.affixes:
		by[d.affixes[id].name] = int(id)
	var items = _things(s, d, by)
	await _in_play(s, d, by, items)
	print("check: %s" % ("all well" if failed == 0 else "%d FAILED" % failed))
	get_tree().quit(1 if failed > 0 else 0)


# They stand when he is near, one found gives a thing, one slain is gone, a chest opened gives its goods; what is gone stays so in the save.
func _in_play(s, d: Dictionary, by: Dictionary, items) -> void:
	var play := Play.new()
	add_child(play)
	play.view = View.new()
	play.add_child(play.view)
	play.view.hero = Node3D.new()
	play.view.add_child(play.view.hero)
	play.inventory = Bag.new()
	play.inventory.items = items
	var chunks := _crypts(s, 12)
	var t := Things.new()
	var ids := [by["Positive_TreasureHunt"], by["Positive_Chests_Topaz" if by.has("Positive_Chests_Topaz") else "Positive_Chests_Gems_Topaz"], by["Positive_MythicElites"]]
	t.put(play, s, d, ids, chunks, 9)
	for i in 600:
		if not t.list.is_empty():
			break
		await get_tree().process_frame
	_say(t.list.size() >= 3, "%d are laid" % t.list.size())
	play.view.hero.position = Vector3(0, 0, 5000)
	t.tick(play)
	_say(play.view.asked.is_empty(), "none stands far from him")
	var of := func(a: String): return t.list.filter(func(x): return x.affix == by[a])
	var art: Array = of.call("Positive_TreasureHunt")
	_say(not art.is_empty() and art[0].sort == "found", "artifacts to be found: %d" % art.size())
	if art.is_empty():
		return
	play.view.hero.position = art[0].at + Vector3(10, 0, 0)
	await _till(func():
		t.tick(play)
		return art[0].here != null)
	_say(art[0].here != null and not art[0].gone, "it stands when he is near")
	play.view.hero.position = art[0].here.node.position
	t.tick(play)
	_say(art[0].gone and t.found == 1, "he takes it up")
	await _till(func(): return play.inventory.got.size() > 0)
	_say(play.inventory.got.size() == 1, "and has a thing for it: %s" % str(play.inventory.got.map(func(x): return x.get("name", "?"))))
	var chest: Dictionary = of.call("Positive_Chests_Gems_Topaz")[0]
	play.view.hero.position = chest.at + Vector3(10, 0, 0)
	await _till(func():
		t.tick(play)
		return chest.here != null)
	play.view.devices.used.emit({"node": chest.here.node}, {"kind": "chest"})
	await _till(func(): return play.inventory.got.size() > 1)
	_say(chest.gone and play.inventory.got.size() == 2, "the chest gives its stones: %s" % str(play.inventory.got.map(func(x): return x.get("name", "?"))))
	var goblin: Dictionary = of.call("Positive_MythicElites")[0]
	play.view.hero.position = goblin.at + Vector3(10, 0, 0)
	await _till(func():
		t.tick(play)
		return goblin.here != null)
	goblin.here["dead"] = true
	t.tick(play)
	var save: Dictionary = JSON.parse_string(JSON.stringify(t.to_save()))
	_say(goblin.gone and save.gone.size() == 3, "the slain is gone; kept: %s" % str(save))
	t.clear()
	t.put(play, s, d, ids, chunks, 9, save)
	await _till(func(): return not t.list.is_empty())
	_say(t.list.filter(func(x): return x.gone).size() == 3 and t.found == 1, "and so after the save is read")
	Rules.for_now("dungeons.things", 0)
	t.put(play, s, d, ids, chunks, 9)
	_say(t.list.is_empty(), "with the rule off nothing is put")
	play.queue_free()


func _till(what: Callable) -> void:
	for i in 1200:
		if what.call():
			return
		await get_tree().process_frame


func _crypts(s, most: int) -> Array:
	var out := []
	for e in s.toc_entries(33):
		if String(e.name).begins_with("ProtoDun_Crypt_") and out.size() < most:
			out.append({"scene": int(e.id), "position": Vector3(60.0 * out.size(), 0, 0), "rotation": Quaternion.IDENTITY})
	return out


# What they put into a dungeon: whom of the pools, where, and what a chest of theirs holds.
func _things(s, d: Dictionary, by: Dictionary):
	var some: Array = d.affixes.values().filter(func(a): return not (a.get("things", []) as Array).is_empty())
	for a in some:
		print("  %s: %s%s %s%s" % [a.name, "many " if a.many else "", a.sort, str(a.things.map(func(t): return s.sno_info(int(t)).get("name", "")))," holds " + a.holds if a.has("holds") else ""])
	_say(some.size() > 30, "%d put something into the dungeon" % some.size())
	var of := func(n: String): return d.affixes[str(by[n])].get("things", []).map(func(i): return int(i))
	_say(of.call("Positive_PowerShrines_Lethal") == [370381] and of.call("Positive_PowerShrines_BlastWave") == [151228], "the shrine a description names")
	_say(of.call("Positive_TreasureGoblins") == [384484] and of.call("Positive_MythicElites") == [2170345], "goblins, and the fancy one alone")
	_say((of.call("Positive_Chests_Gems") as Array).size() == 4 and d.affixes[str(by["Positive_Chests_Gems"])].holds == "Gem Fragment", "chests of gem fragments")
	var chunks := _crypts(s, 12)
	var t0 := Time.get_ticks_msec()
	var spots := Things.places(s, chunks)
	_say(spots.size() >= 6, "%d places in %d tiles, read in %d ms" % [spots.size(), chunks.size(), Time.get_ticks_msec() - t0])
	var ids := [by["Positive_PowerShrines_Lethal"], by["Positive_MythicElites"]]
	var laid := Things.laid(d, ids, spots, 5)
	_say(laid == Things.laid(d, ids, spots, 5) and laid.filter(func(t): return t.actor == 2170345).size() == 1 and laid.filter(func(t): return t.actor == 370381).size() == clampi(roundi(spots.size() * 0.5), 1, 8), "half of them with shrines, one with the goblin, the same each time")
	_say(Affixes.untold(d, ids).is_empty(), "they count as carried out")
	var items = load("res://viewer/items.gd").new(s)
	var words: Dictionary = Things.Caches.words(s)
	if words.is_empty():
		Things.Caches.path(s, "plpl")
		words = Things.Caches.words(s)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var empty := []
	var all := {}
	for a in some:
		if a.has("holds") and not all.has(a.holds):
			var g: Dictionary = Things.goods(items, words, a.holds, 30, -1, rng)
			all[a.holds] = true
			print("  a chest of %s (%s): %s, money %s" % [a.holds, Things._meant(words, a.holds), str(g.things.map(func(x): return "%s x%d" % [x.get("name", "?"), int(x.get("count", 1))])), str(g.money)])
			if g.things.is_empty() and g.money.is_empty():
				empty.append(a.holds)
	_say(empty.is_empty(), "each sort of chest holds something %s" % str(empty))
	_say((Things.goods(items, words, "Gold", 30, -1, rng).money as Dictionary).get(0, 0) > 0, "one of gold: money")
	return items
