# The world's devices (viewer/devices.gd): lists those the marker sets of a place put down, with their kind, reach, picture and
# what the use of each would do, then uses one of each sort.
#
#   godot --headless --path . --script res://viewer/checks/check_devices.gd -- <game dir> <definitions> [<world> <place>...]
#
# A place is a scene's or a layer's name before " (": without one the world 69068 with Frac_Taiga_S and Frac_Kyovashad.
# A script error would leave it hanging: run it under `timeout`.
extends SceneTree

const GROUP_SETS := 24
const EPILOGUE := 973745
var bad := 0
var ended := 0         # parts of the check that came to their end: a script error stops one without a word


# What devices.gd asks of ambient.gd.
class Stage extends Node3D:
	var actors: Array = []
	func _open(a: Dictionary) -> bool:
		a.opened = true
		a.radius = 0.0
		return true
	func open_already(a: Dictionary) -> void:
		var player: AnimationPlayer = a.player
		player.advance(player.get_animation("open").length)


class Hero extends RefCounted:
	var life := 10.0
	var life_max := 100.0
	var level := 12


func ok(c: bool, what: String) -> void:
	if not c:
		bad += 1
	print("  %s %s" % ["ok  " if c else "FAIL", what])


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var s := SwStorage.new()
	if a.size() < 2 or not s.open(a[0]) or not s.load_definitions(a[1]):
		print("devices: <game dir> <definitions> [<world> <place>...]; ", s.get_error())
		quit(1)
		return
	s.set_locale("plpl")
	# loaded here: items.gd names the autoload Game, which stands only now
	var Devices = load("res://viewer/devices.gd")
	if Devices == null or not Devices.can_instantiate():
		print("devices: FAILED (the script does not load)")
		quit(1)
		return
	var world := int(a[2]) if a.size() > 2 else 69068
	var names: Array = Array(a.slice(3)) if a.size() > 3 else ["Frac_Taiga_S", "Frac_Kyovashad"]
	formulas(Devices)
	var d = placed(Devices, s, world, names, a.size() <= 3)
	if d != null:
		await uses(Devices, s, world, d)
	ok(ended == 4, "every part of the check came to its end (%d of 4)" % ended)
	print("devices: %s" % ("ok" if bad == 0 else "%d FAILED" % bad))
	quit(0 if bad == 0 else 1)


func formulas(Devices) -> void:
	var forms := ["30*(1+Shrine_Elixir_Duration_Bonus)", "SF_0 / 4", "Min(SF_1, 5) * 60", "SF_3"]
	ok(is_equal_approx(Devices.seconds("SF_0", forms), 30.0), "a duration with an attribute he has nothing of: 30 s")
	ok(is_equal_approx(Devices.seconds("SF_1", forms), 7.5), "a formula in a formula, whole numbers divided: 7.5 s")
	ok(is_equal_approx(Devices.seconds("SF_2", forms), 300.0), "a function: 300 s")
	ok(Devices.seconds("SF_3", forms) == 0.0 and Devices.seconds("", forms) == 0.0 and Devices.seconds("SF_9", forms) == 0.0, "one that names itself, none, one that is not there: 0")
	ended += 1


func placed(Devices, s, world: int, names: Array, known: bool):
	var layouts := []
	for n in names:
		var layers := []
		for e in s.toc_entries(GROUP_SETS):
			if String(e.name).begins_with(String(n) + " ("):
				layers.append({"marker_set": int(e.id)})
		layouts.append({"layers": layers})      # (these layers' markers are places of the world)
	var t := Time.get_ticks_msec()
	var per := {}
	var d = Devices.new(s)
	d.condition_check = func(_c): return true
	d.enter(world)
	for i in names.size():
		var r: Dictionary = Devices.read(s, [layouts[i]], -1, d.known())
		print("%s: %d marker sets, %d devices, %d ms since the start" % [names[i], layouts[i].layers.size(), r.places.size(), Time.get_ticks_msec() - t])
		d.add(r)
		var n := {}
		for p in r.places:
			var k := String(d.facts(int(p.actor)).kind)
			n[k] = int(n.get(k, 0)) + 1
		per[names[i]] = n
		print("  by kind: %s" % [n])
	var t_ways := Time.get_ticks_msec()
	d.add(Devices.read(s, [], world, d.known()))
	var again: Dictionary = Devices.read(s, [layouts[0]], -1, d.known())
	var n_places: int = d.places.size()
	d.add(again)
	ok((again.facts as Dictionary).is_empty() and (again.places as Array).size() > 0 and d.places.size() == n_places, "a part read twice: no actor again, no place twice")
	print("the waypoints in %d ms" % (Time.get_ticks_msec() - t_ways))
	print("read in %d ms; with the world's waypoints %d places" % [Time.get_ticks_msec() - t, d.places.size()])
	var told := {}
	for p in d.places:
		var key := "%d:%d" % [p.actor, int(p.get("treasure", 0))]
		if not told.has(key):
			told[key] = []
		told[key].append(p)
	for key in told:
		var p: Dictionary = told[key][0]
		var f: Dictionary = d.facts(int(p.actor))
		var what: Dictionary = d.plan({"actor": p.actor, "home": p.position, "place_of": p})
		var does := ""
		match String(f.kind):
			"chest": does = "class %d, %s" % [what.treasure, "nothing in it" if what.rank < 0 else "goods of rank %d" % what.rank]
			"harvest": does = "class %d, not given yet" % what.treasure
			"shrine": does = "power %d, buff \"%s\" %.0f s" % [what.power, what.buff.get("name", ""), what.buff.get("seconds", 0.0)]
			"well": does = "heals %.0f%%" % (100.0 * what.heals)
			"waypoint": does = "level area %d" % what.level_area
		print("  %s x%d: %d %s at %s, reach %.2f, clips %d/%d, picture %d/%d%s, event %d%s%s: %s" % [f.kind, told[key].size(), p.actor,
			String(s.sno_info(int(p.actor)).get("name", "?")), (p.position as Vector3).snapped(Vector3.ONE * 0.1), f.reach, what.anim, what.after,
			f.icon, f.icon_used, "" if f.icon_shown else " (not shown)", what.event, ", locked: \"%s\"" % d.lock_at({"actor": p.actor, "place_of": p}).text
				if not d.lock_at({"actor": p.actor, "place_of": p}).is_empty() else "", ", for a quest" if p.restricted or f.disabled else "", does])
	if known:
		var taiga: Dictionary = per["Frac_Taiga_S"]
		ok(int(taiga.get("chest", 0)) + int(taiga.get("harvest", 0)) >= 177 and int(taiga.get("harvest", 0)) > 0, "Frac_Taiga_S: its 174 chests and 3 of quests, herbs among them")
		ok(int(taiga.get("altar", 0)) == 4, "Frac_Taiga_S: 4 altars")
		ok(d.places.any(func(p): return p.actor == 152702 and (p.position as Vector3).distance_to(Vector3(-1067.09, 84.53, 78.12)) < 0.1), "Frac_Taiga_S: the tower's portal")
		ok(d.places.all(func(p): return p.actor != 710707 or int(d.plan({"actor": p.actor, "home": p.position, "place_of": p}).rank) == 0), "a stone or a crate one looks under is no chest")
		var ways: Array = d.places.filter(func(p): return p.has("level_area"))
		ok(ways.size() == 50, "the world has 50 waypoints (%d)" % ways.size())
		for w in [["Nevesk", 448837, Vector3(-999.74, 133.23, 77.69)], ["Kyovashad", 445553, Vector3(-1398.3, 154.29, 101.02)]]:
			ok(ways.any(func(p): return int(p.level_area) == w[1] and (p.position as Vector3).distance_to(w[2]) < 0.1), "%s has its waypoint" % w[0])
		# by the game's own conditions: Nevesk's waypoint waits for the epilogue (QST_Epilogue_Scos). The storage lets every
		# condition hold until it is told of a quest.
		var nevesk := func(p): return int(p.get("level_area", -1)) == 448837
		var all_hold: Callable = d.condition_check
		d.condition_check = Callable()
		s.set_quest_progress({EPILOGUE: [0, -1, {}]})
		var stand: Array = d.places.filter(func(p): return d._shown(p))
		print("with a hero who has done nothing %d of the %d places show" % [stand.size(), d.places.size()])
		ok(not stand.any(nevesk), "Nevesk's waypoint is not there yet")
		ok(stand.any(func(p): return int(p.get("level_area", -1)) == 445553), "Kyovashad's is")
		s.set_quest_progress({EPILOGUE: [3, -1, {}]})
		d._held.clear()      # (in play an answer is kept half a second)
		ok(d.places.filter(func(p): return d._shown(p)).any(nevesk), "with the epilogue done Nevesk's is, too")
		d.condition_check = all_hold
	ended += 1
	return d


# One of each sort, by actors that stand nowhere in particular.
func uses(Devices, s, world: int, d) -> void:
	var Items = load("res://viewer/items.gd")
	var Inventory = load("res://viewer/inventory.gd")
	d.items = Items.new(s)
	d.items.index_step(-1)
	var classes: Array = d.items._class_at.values()
	classes.sort()
	d.class_sno = classes[0]
	d.inventory = Inventory.new(s, d.items, d.class_sno, 12)
	d.hero = Hero.new()
	d.rng.seed = 7
	var stage := Stage.new()
	root.add_child(stage)
	d.ambient = stage
	var given := []
	var refusals := []
	d.gave.connect(func(_a, what): given.append(what))
	d.refused.connect(func(_a, why, text): refusals.append([why, text]))
	var put := func(actor: int, at: Vector3) -> Dictionary:
		var n := Node3D.new()
		stage.add_child(n)
		n.position = at
		var a := {"node": n, "player": AnimationPlayer.new(), "radius": 0.5, "actor": actor, "home": at}
		n.add_child(a.player)
		stage.actors.append(a)
		return a
	# a chest: rich goods, once
	var chest: Dictionary = put.call(_actor(s, "Generic_Chest_Rare_01_Dyn"), Vector3(5000, 0, 0))
	ok(d.kind_of(chest) == "chest" and d.usable(chest), "a rare chest can be used")
	var what: Dictionary = d.use(chest)
	d.settle()
	ok(int(what.get("rank", -1)) == 2 and given.size() == 1 and int(given[0].gold) > 0 and (given[0].items as Array).size() >= 3, "it gives gold and at least 3 things: %s" % [given.map(func(g): return [g.gold, g.items.map(func(i): return i.name)])])
	ok(bool(chest.get("opened", false)) and not d.usable(chest) and d.use(chest).is_empty() and given.size() == 1, "and stands open: no second time")
	# one locked by a currency
	var locked: Dictionary = put.call(1671156, Vector3(5010, 0, 0))
	var l: Dictionary = d.lock_at(locked)
	refusals.clear()
	ok(not l.is_empty() and d.use(locked).is_empty() and refusals.size() == 1 and refusals[0][0] == "locked", "a locked chest refuses: %s %s" % [l, refusals])
	d.inventory.add_currency(int(l.get("currency", 0)), 30)
	ok(not d.use(locked).is_empty() and int(d.inventory.currencies.get(int(l.get("currency", 0)), 0)) == 30 - int(l.get("amount", 0)), "paid for, it opens")
	# one locked by a key (DGN_Side_Objective_Kurast_Prop_Chest_Rare_01_Dyn), which is used up
	var keyed: Dictionary = put.call(1884861, Vector3(5012, 0, 0))
	var kl: Dictionary = d.lock_at(keyed)
	refusals.clear()
	ok(int(kl.get("item", -1)) > 0 and d.use(keyed).is_empty() and refusals.size() == 1 and refusals[0][1] != "", "a chest with a key refuses and says why: %s" % [refusals])
	d.inventory.add(d.items.roll(int(kl.item), 1, 0))
	ok(d._held_items(int(kl.item)) == 1 and not d.use(keyed).is_empty() and d._held_items(int(kl.item)) == 0, "with the key it opens, and the key is gone")
	d.settle()
	# herbs and an altar: used once, nothing given yet
	var had := given.size()
	for actor in [1427854, 1290127]:
		var t: Dictionary = put.call(actor, Vector3(5014, actor % 100, 0))
		ok(not d.use(t).is_empty() and not d.usable(t), "%s: used once" % d.kind_of(t))
	d.settle()
	ok(given.size() == had, "and they give nothing yet")
	# one for quests alone (Frac_Prologue_Lorath_Books)
	refusals.clear()
	ok(d.use(put.call(667972, Vector3(5016, 0, 0))).is_empty() and refusals[0][0] == "quest", "one that starts disabled is left to its quest")
	# a well that comes back (nCooldown 2)
	var back: Dictionary = put.call(2097390, Vector3(5018, 0, 0))
	d.use(back)
	var at_once: bool = d.usable(back)
	d.tick(1.9)
	var before: bool = d.usable(back)
	d.tick(0.2)
	ok(not at_once and not before and d.usable(back) and not back.opened, "a well that comes back does after 2 s")
	# a shrine
	var shrine: Dictionary = put.call(_actor(s, "Shrine_DRLG_Protection"), Vector3(5020, 0, 0))
	d.use(shrine)
	ok(d.buffs.size() == 1 and is_equal_approx(float(d.buffs[0].left), 30.0) and String(d.buffs[0].name) != "", "a shrine's buff: %s" % [d.buffs])
	d.tick(29.0)
	ok(d.buffs.size() == 1, "still there after 29 s")
	# a well
	var well: Dictionary = put.call(141546, Vector3(5030, 0, 0))
	ok(d.kind_of(well) == "well" and is_equal_approx(d.reach(well), 1.7), "a healing well, used from 0.5 + 1.2 m (%.2f)" % d.reach(well))
	d.use(well)
	ok(d.hero.life == d.hero.life_max, "it heals")
	# a waypoint: no actor of the scene, so a stand-in
	var ways: Array = d.things(stage).filter(func(t): return d.kind_of(t) == "waypoint")
	ok(not ways.is_empty(), "%d waypoints stand in the world" % ways.size())
	if not ways.is_empty():
		var area := int(ways[0].place_of.level_area)
		ok(not d.knows_waypoint(area) and bool(d.use(ways[0]).get("new", false)) and d.knows_waypoint(area) and d.usable(ways[0]), "one is found and stays usable")
		ok(d.marks(ways[0].home).any(func(m): return m.kind == "waypoint" and m.used), "the minimap shows it as found")
	# the save, through JSON
	var kept = JSON.parse_string(JSON.stringify(d.to_save()))
	var e = Devices.new(s)
	e.enter(world)
	e.condition_check = d.condition_check
	e.from_save(kept)
	chest.opened = false
	ok(not e.usable(chest) and e.waypoints == d.waypoints and e.buffs.size() == 1, "saved and read: the chest is used, the waypoint his, the buff on")
	ok(JSON.stringify(JSON.parse_string(JSON.stringify(e.to_save()))) == JSON.stringify(kept), "and saved again the same")
	e.forget(world)
	ok(e.usable(chest), "in a world begun anew the chest can be used again")
	e.tick(1.5)
	ok(e.buffs.is_empty(), "the buff ends")
	await in_play(s, d, stage, put, given)
	stage.free()
	ended += 1


# The same with the game's worker: actors not met yet are read and a chest's goods drawn by its jobs.
func in_play(s, d, stage: Node3D, put: Callable, given: Array) -> void:
	var game = root.get_node_or_null("Game")
	ok(game != null, "the game's worker is there")
	if game == null:
		return
	# (settle() gave all; d has met this one's kind, its neighbour not)
	d.tick(0.0, game)
	var fresh: Dictionary = put.call(_actor(s, "Generic_Chest_Common_01_Dyn"), Vector3(5040, 0, 0))
	ok(d.kind_of(fresh) == "", "one not read yet is no device")
	for i in 600:
		if d.kind_of(fresh) != "":
			break
		d.tick(0.01, game)
		await process_frame
	ok(d.kind_of(fresh) == "chest", "then the worker has read it")
	var had := given.size()
	d.use(fresh)
	ok(given.size() == had, "its goods are not drawn on the main thread")
	for i in 600:
		if given.size() > had:
			break
		d.tick(0.01, game)
		await process_frame
	ok(given.size() == had + 1 and int(given[-1].gold) > 0, "they come from the worker")
	# settle() while the worker draws: once, not twice
	var last: Dictionary = put.call(int(fresh.actor), Vector3(5042, 0, 0))
	d.use(last)
	d.tick(0.01, game)
	d.settle(game)
	for i in 10:
		await process_frame
	ok(given.size() == had + 2, "a save in the middle of it gives them once")
	# a used one of an earlier game stands open when its part of the scene comes (things)
	var p: Dictionary = d.places.filter(func(q): return d.facts(int(q.actor)).kind == "chest")[0]
	d._used_list().append({"actor": p.actor, "at": p.position, "wait": -1.0})
	d._look_in = 0.0
	var stands: Array = d.things(stage).filter(func(t): return is_same(t.place_of, p))
	var come: Dictionary = put.call(p.actor, p.position)
	come.player.add_animation_library("", AnimationLibrary.new())
	come.player.get_animation_library("").add_animation("open", Animation.new())
	d._look_in = 0.0
	var after: Array = d.things(stage).filter(func(t): return is_same(t.place_of, p))
	ok(stands.size() == 1 and after.is_empty() and come.get("opened", false), "a stand-in goes when the actor comes, and what was used stands open")
	ended += 1


func _actor(s, name: String) -> int:
	for e in s.toc_entries(1):
		if String(e.name) == name:
			return int(e.id)
	return -1
