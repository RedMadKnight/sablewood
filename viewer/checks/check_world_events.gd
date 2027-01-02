extends "res://viewer/checks/check_local_events.gd"
# What the open world puts on by time (world_events.gd) and the whispers that wait for it, on the game's own records: each world boss and
# legion gone through with its own spawners, the boss who gets away, the hunted ones, the Helltide's lands, chests, foes and currency.
#   godot --headless --path . --script res://viewer/checks/check_world_events.gd -- <game folder> <definitions.json> [quest]

var World
var Whispers
var tasks := {}
var great := {}


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	st = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not st.open(args[0]) or not st.load_definitions(args[1]):
		print("usage: -- <game folder> <definitions.json>")
		quit(2)
		return
	only = int(args[2]) if args.size() > 2 else 0
	root.get_node("Game").storage = st
	load("res://viewer/voice_lines.gd").finding = true
	Runner = load("res://viewer/quest_runner.gd")
	SidePlay = load("res://viewer/side_play.gd")
	Ledger = load("res://viewer/quest_ledger.gd")
	Rules = load("res://viewer/rules.gd")
	SaveGame = load("res://viewer/save_game.gd")
	WorldStates = load("res://viewer/world_states.gd")
	World = load("res://viewer/world_events.gd")
	Whispers = load("res://viewer/whispers.gd")
	View = GDScript.new()
	View.source_code = VIEW
	View.reload()
	for r in [["events.play", true], ["events.share", 0.0], ["whispers.play", true], ["world.whispers", true], ["world.states_set", ""], ["world_events.play", true], ["helltide.play", true],
			["helltide.chests_share", 1.0], ["helltide.harbingers_share", 1.0], ["helltide.small_share", 1.0], ["helltide.cinders_each", 3], ["helltide.cinders_rank_times", 4], ["world_events.boss_seconds", 300.0]]:
		Rules.for_now(r[0], r[1])
	load("res://viewer/quest_offers.gd").all = {1: {"name": "none", "if": -1, "roots": [], "after": [], "begin": 0, "area": -1, "prio": -1, "seasons": [], "offered": false, "ways": []}}
	var parts := [_read, _soul] if only == 974913 else [_read, _great, _escape, _hunted, _tide, _small, _kept, _soul] if only == 0 else [_read, _great, _hunted]
	for part in parts:
		await part.call()
	ok(ended == parts.size() or only > 0, "all parts ran to their end (%d)" % ended)
	print("world events: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _read() -> void:
	print("-- what the records have")
	var t := Time.get_ticks_msec()
	tasks = root.get_node("Game").kept_as("whispers", Whispers.KEPT, func(): return Whispers.read(st)).tasks      # (20 s and more the first time)
	var t2 := Time.get_ticks_msec()
	great = World.read(st, tasks)
	info = root.get_node("Game").kept_as("local_events", load("res://viewer/local_events.gd").KEPT, func(): return load("res://viewer/local_events.gd").read(st))
	var hunts := tasks.values().filter(func(x): return x.altar.get("hunt", false))
	print("     %d whispers, %d of them can be done, %d hunted, %d of world bosses and legions; %d + %d ms" % [tasks.size(), tasks.values().filter(func(x): return x.can).size(), hunts.size(),
		tasks.values().filter(func(x): return x.great and x.can).size(), t2 - t, Time.get_ticks_msec() - t2])
	for kind in ["boss", "legion"]:
		var of: Array = great.places.filter(func(p): return p.kind == kind)
		print("     %s: %s" % [kind, of.map(func(p): return "%s %s" % [st.sno_info(int(p.land)).name, p.may.map(func(e): return st.sno_info(int(e.quest)).name)])])
	ok(great.places.filter(func(p): return p.kind == "boss").size() == 7 and great.places.filter(func(p): return p.kind == "legion").size() == 10, "7 places of world bosses, those of the legions")
	ok(great.lands.size() == 15 and great.lands.values().all(func(l): return not (l.skies as Array).is_empty() and int(l.world) > 0), "15 lands of the Helltide, each in a world and with a weather over its own (none: %s)" % [great.lands.values().filter(func(l): return (l.skies as Array).is_empty()).map(func(l): return l.name)])
	ok(great.chests.size() >= 10 and great.chests.all(func(c): return int(c[2]) == 25) and int(great.chests[0][0]) == 75 and int(great.chests[-1][0]) == 250, "the chests cost 75 to 250 cinders: %s" % [great.chests.map(func(c): return c[0])])
	ok(int(great.harbinger) > 0, "the harbinger is known")
	for id in tasks:
		if String(st.sno_info(int(id)).name).contains("ssassinate") and not tasks[id].altar.get("hunt", false):
			print("     not hunted as the others: %s %s" % [st.sno_info(int(id)).name, tasks[id]])
	ok(hunts.size() >= 107 and hunts.all(func(x): return x.can and int(x.altar.set) != 1207017), "every hunted one has a set of its own")
	ok(bytes_to_var(var_to_bytes(great)).hash() == great.hash(), "what was read can be kept on the disk")
	ended += 1


func _start() -> Dictionary:
	var g: Dictionary = await _begin()
	var w = g.side.great
	for i in 4000:
		if not w.info.is_empty():
			break
		await process_frame
	w.info = great
	w.facts = World.learn(st, great)
	w.set_process(false)
	g["w"] = w
	return g


# The dead lie no longer (a legion sends more than a thousand).
func _bury(g: Dictionary) -> void:
	for a in g.folk.actors:
		if a.get("dead", false) and is_instance_valid(a.node):
			a.node.queue_free()
	g.folk.actors = g.folk.actors.filter(func(a): return not a.get("dead", false))


# One asked for at a place of its own, gone through. -> [how it ended: "done", "lost", "", seconds, way, how many kinds of foes came]
func _through(g: Dictionary, ms: int, quest: int, fells := 3, seconds := 300.0, most := 1500.0) -> Array:
	var how := [""]
	g.hero.position = Vector3(1000, 1000, 0)
	g.e.called["check"] = {"set": ms, "quest": quest, "world": int(g.r.world), "at": Transform3D(Basis(), g.hero.position), "may": func(): return true,
		"done": func(_q): how[0] = "done", "lost": func(_q): how[0] = "lost", "come": 140.0, "leave": 260.0, "seconds": seconds, "reward": 5.0, "chest": false}
	g.e.look()
	for i in 3000:
		if not g.e.sides.is_empty():
			break
		await process_frame
	var time := 0.0
	var way := []
	g.hero.combat.foes.clear()
	var slow := 0
	while not g.e.sides.is_empty() and time < most:      # (by the time played alone: a clock on the wall ended it early on a busy computer)
		var s = g.e.sides.values()[0]
		s.set_process(false)
		if way.is_empty() or s.current != way[-1]:
			way.append(s.current)
		var t1 := Time.get_ticks_usec()
		_step(g, 0.5, fells, fells > 0)
		slow = maxi(slow, Time.get_ticks_usec() - t1)
		time += 0.5
		if int(time * 2) % 20 == 0:
			_bury(g)
			await process_frame
	print("     the longest step took %d ms" % (slow / 1000))
	g.e.called.erase("check")
	g.e._leave("the check goes on")
	await _frames(2)
	return [how[0], int(time), way, g.hero.combat.foes.size()]


func _great() -> void:
	print("-- each world boss and legion gone through")
	var g: Dictionary = await _start()
	var bad := []
	var seen := {}
	var quests := {}
	for p in great.places:
		for e in p.may:
			# (the legion's own quest stands at eight places with the same steps: one is enough here)
			quests[e.quest] = int(quests.get(e.quest, 0)) + (0 if seen.has(e.set) else 1)
			if quests[e.quest] > 1 and only == 0:
				continue
			if seen.has(e.set) or not (only in [0, int(e.quest)]):
				continue
			seen[e.set] = true
			var gold: int = g.r.inventory.gold
			var out: Array = await _through(g, int(e.set), int(e.quest), 3, 300.0 if p.kind == "boss" else 40.0)
			print("     %s (%d, set %d): %s in %d s by %s, %d kinds of foes" % [st.sno_info(int(e.quest)).name, int(e.quest), int(e.set), out[0] if out[0] != "" else "NOT DONE", out[1], out[2], out[3]])
			if out[0] != "done" or int(out[3]) == 0 or g.r.inventory.gold <= gold:
				bad.append([st.sno_info(int(e.set)).name, out])
	ok(bad.is_empty(), "all %d are won and rewarded (%s)" % [seen.size(), bad])
	await _over(g)
	ended += 1


func _escape() -> void:
	print("-- nobody fights the world boss")
	var g: Dictionary = await _start()
	var e: Dictionary = great.places.filter(func(p): return p.kind == "boss")[0].may[0]
	var out: Array = await _through(g, int(e.set), int(e.quest), 0)
	ok(out[0] == "lost" and absi(int(out[1]) - 300) <= 60, "he gets away: %s" % [out])
	await _over(g)
	ended += 1


func _hunted() -> void:
	print("-- the hunted ones")
	var g: Dictionary = await _start()
	var bad := []
	var n := 0
	var foes := {}
	for id in tasks:
		var t: Dictionary = tasks[id]
		if not t.altar.get("hunt", false) or only > 0 and only != int(id):
			continue
		var d: Dictionary = g.e.of_set(st, g.view, int(t.altar.set), int(t.altar.quest), Transform3D())
		var who: Array = d.get("spawners", []).map(func(sp): return int(sp.actor))
		for a in who:
			foes[a] = true
		if who.is_empty() or who.any(func(a): return a <= 0) or d.links.is_empty():
			bad.append([st.sno_info(int(id)).name, who])
		n += 1
	ok(bad.is_empty(), "each of %d has who comes, of %d kinds (%s)" % [n, foes.size(), bad])
	# one by the whisper itself
	for id in tasks:
		var t: Dictionary = tasks[id]
		if not t.altar.get("hunt", false) or only > 0 and only != int(id):
			continue
		await _whisper_done(g, int(id), func(): pass, "the hunted one %s" % st.sno_info(int(id)).name)
		break
	await _over(g)
	ended += 1


# Whisper `id` is on, the hero is in its land and does what is to be done; each turn `also` is called.
func _whisper_done(g: Dictionary, id: int, also: Callable, what: String) -> void:
	var w = g.side.whispers
	var t: Dictionary = tasks[id]
	w.info = {"tasks": tasks, "asks": [], "caches": {}, "metas": [], "most": 14}
	WorldStates.groups = [{"if": -1, "tasks": [[1, 1, id]]}]
	WorldStates.values = {1: 1}
	g.play._land = int(t.land)
	g.r.world = int(t["in"])
	g.hero.position = Vector3(t.at[0], t.at[1], t.at[2])
	var got := []
	var hear := func(q): got.append(q)
	w.finished.connect(hear)
	w.look()
	for i in 3000:
		if w.sides.has(id):
			break
		await process_frame
	ok(w.sides.has(id), "%s: it is taken" % what)
	var time := 0.0
	while got.is_empty() and time < 900.0:
		w.look()
		g.w.look()
		if g.e.active.is_empty() and not g.e._laying:
			g.e.look()
		await process_frame
		for s in g.e.sides.values() + w.sides.values():
			s.set_process(false)
		if not g.e.sides.is_empty():
			_step(g, 0.5)
		for s in w.sides.values():
			s._process(0.5)
		also.call()
		time += 0.5
	w.finished.disconnect(hear)
	ok(got == [id], "%s: silenced in %d s" % [what, int(time)])
	g.e._leave("the check goes on")
	g.e.called.clear()
	WorldStates.values = {}
	w.own = Ledger.blank()


func _tide() -> void:
	print("-- the Helltide")
	var g: Dictionary = await _start()
	var w = g.w
	ok(World._in_time("helltide", 10.0) and not World._in_time("helltide", 3500.0) and w.tides(10.0).size() == 3 and w.tides(3500.0).is_empty(), "three lands have it for a while, none between")
	var all := {}
	for i in 60:
		all.merge(w.tides(i * 3600.0 + 5.0))
	ok(all.size() == 15, "each land has its turn")
	var by := {}
	for i in 200:
		for k in [[7000.0, "boss"]]:
			for p in w.on(i * World._every("boss") + 1.0):
				if p.kind == "boss":
					by[p.key] = true
	ok(by.size() == 7, "each arena has its turn")
	var prices := [1, 2, 3].map(func(i):
		var p := {}
		for n in 50:
			p[w.chest_at(World.KINDS[i], n)[0]] = true
		return p.keys())
	ok(prices[0] == [75] and prices[2] == [250] and prices[1].all(func(x): return x in [125, 150]), "the chests by their tiers: %s" % [prices])
	# the cinders, by a whisper
	var id: int = tasks.keys().filter(func(q): return st.sno_info(int(q)).name == "Bounty_Helltide_Tier2_Frac_TundraS_Cinders")[0]
	var land := int(tasks[id].land)
	g.play.inventory = Purse.new()
	g.r.more_facts = func(): return {"campaign_done": true, "modifiers": WorldStates.modifiers}
	g.r.progress = func(_p): return {"public": [1, 0]}
	var cond: int = great.lands[land]["if"]
	var fall := func(): g.r._post(89, {"actor": 7, "family": 205810, "rarity": 0})
	await _whisper_done(g, id, fall, "the cinders")
	ok(int(g.play.inventory.currencies.get(25, 0)) >= 175 and cond > 0, "the purse has %d" % int(g.play.inventory.currencies.get(25, 0)))
	ok(w._here == land and WorldStates.modifiers == [World.TAG] and w.sky() > 0, "he stands in the Helltide of %s" % great.lands[land].name)
	ok(w.sources().size() == 1, "its foes are told to the population")
	var demons: int = tasks.keys().filter(func(q): return st.sno_info(int(q)).name == "Bounty_Helltide_Tier1_Frac_TundraN_CullDemons")[0]
	await _whisper_done(g, demons, fall, "the demons")
	# a chest and a harbinger near him
	for kind in ["UberSubzone_Chest_t1", "UberSubzone_Harbinger"]:
		var z: int = w._here
		var s: Array = great.lands[z].spots.filter(func(x): return x[0] == kind)[0]
		g.hero.position = (s[1] as Transform3D).origin
		g.folk.actors.clear()
		w._stand()
		await _frames(2)
		ok(w.spots.any(func(o): return o.key == s[2] and o.entry != null), "%s stands there" % kind)
		if kind == "UberSubzone_Harbinger":
			ok(g.folk.actors.any(func(a): return int(a.actor) == int(great.harbinger) and a.groups == ["0xe38b0545"]), "of the group the whispers count")
	g.hero.position += Vector3(5000, 0, 0)
	w._stand()
	ok(w.spots.is_empty(), "far from them they are gone")
	# the places of its foes
	var pop = load("res://viewer/population.gd").new()
	pop._kinds = pop._names(st).kinds
	pop._table = JSON.parse_string(FileAccess.get_file_as_string("res://viewer/population.json"))
	pop._ids = pop._names(st).ids
	var packs: Array = pop._read(st, [int(great.lands[land].set)], Transform3D.IDENTITY, "helltide")
	var made := {}
	for p in packs:
		for a in pop._made_of(p):
			made[a] = true
	ok(packs.size() > 20 and not made.has(-1) and made.size() > 5, "%d groups of its foes, of %d kinds" % [packs.size(), made.size()])
	pop.free()
	# the conditions of the game that ask for it
	var Conditions = load("res://viewer/quest_conditions.gd")
	Conditions.know(st, 1058120)
	var f := {"campaign_done": true, "progress": {"public": [3, -1]}}
	ok(Conditions.holds(1058120, f) == false and Conditions.holds(1058120, f.merged({"modifiers": [World.TAG]})) == true, "the game's own condition holds there and nowhere else")
	await _over(g)
	ended += 1


func _small() -> void:
	print("-- the Helltide's small events")
	var places := 0
	for z in great.lands:
		places += great.lands[z].small.size()
	ok(great.small.size() >= 20 and places > 600, "%d of them, %d places for them in %d lands" % [great.small.size(), places, great.lands.size()])
	ok(great.small.all(func(s): return not String(st.sno_info(int(s.set)).name).contains("Ore") and not String(st.sno_info(int(s.set)).name).begins_with("S1")), "no herb, no ore, none of a season")
	ok(load("res://viewer/combat.gd").kin_of(st, "Spawner_Family_Parent_Helltide_All").size() > load("res://viewer/combat.gd").kin_of(st, "Spawner_Family_Parent_Demon").size(), "the Helltide's spawners have who comes")
	var g: Dictionary = await _start()
	var w = g.w
	var land := int(great.lands.keys().filter(func(z): return great.lands[z].name == "Frac_Tundra_N")[0])
	g.r.more_facts = func(): return {"campaign_done": true, "modifiers": WorldStates.modifiers}
	g.r.progress = func(_p): return {"public": [1, 0]}
	# each of them, asked for as the play does, one place after another
	var bad := []
	var foes := {}
	var i := 0
	for s in great.small:
		var spot: Array = great.lands[land].small[i % great.lands[land].small.size()]
		i += 1
		w.info = great.merged({"small": [s]}, true)
		w.had.clear()
		g.play._land = land
		g.r.world = int(great.lands[land].world)
		g.hero.position = (spot[0] as Transform3D).origin + Vector3(60, 0, 0)
		g.hero.combat.foes.clear()
		w.info.lands = great.lands.duplicate()
		w.info.lands[land] = great.lands[land].merged({"small": [spot]}, true)
		WorldStates.values = {}
		Rules.for_now("helltide.lands", 15)      # (every land has it)
		w.look()
		g.e.look()
		for k in 2000:
			if not g.e.sides.is_empty():
				break
			await process_frame
		if g.e.sides.is_empty():
			bad.append([st.sno_info(int(s.set)).name, "does not stand"])
			continue
		var far := 0.0
		while not g.e.sides.is_empty() and far < 6.0:      # (nobody is there yet)
			_step(g, 0.5, 0, false)
			far += 0.5
		if g.e.sides.is_empty():
			bad.append([st.sno_info(int(s.set)).name, "over by itself"])
		g.hero.position = (spot[0] as Transform3D).origin
		var time := 0.0
		var side = g.e.sides.values()[0] if not g.e.sides.is_empty() else null
		while not g.e.sides.is_empty() and time < 300.0:
			_step(g, 0.5)
			time += 0.5
			if int(time * 2) % 20 == 0:
				await process_frame
		var dead: int = g.folk.actors.filter(func(a): return a.get("dead", false)).size()
		foes[st.sno_info(int(s.set)).name] = [int(time), dead]
		if not g.e.sides.is_empty() or int(w.had.get(spot[1], -1)) < 0 or side == null:
			bad.append([st.sno_info(int(s.set)).name, "not done", side.current if is_instance_valid(side) and side != null else -1])
		g.e._leave("the check goes on")
		g.e.called.clear()
		g.folk.actors.clear()
	print("     seconds and the fallen: %s" % foes)
	ok(bad.is_empty(), "each stands till he comes and is gone through (%s)" % [bad])
	ok(foes.keys().filter(func(n): return foes[n][1] > 0).size() >= great.small.size() - 3, "foes fall in nearly all (the cinders' doomsayers bring none)")
	w.info = great
	await _over(g)
	# the whispers that count them
	for what in ["CultistRituals", "Doomsayers", "Ironwolves", "Structures"]:
		var ids: Array = tasks.keys().filter(func(q): return String(st.sno_info(int(q)).name).begins_with("Bounty_Helltide_") and String(st.sno_info(int(q)).name).ends_with("Frac_TundraN_" + what))
		ok(ids.size() == 1 and tasks[ids[0]].can and not tasks[ids[0]].small.is_empty(), "%s: can be done, by %s" % [what, tasks[ids[0]].small.map(func(s): return st.sno_info(int(s)).name) if not ids.is_empty() else []])
		g = await _start()
		w = g.w
		g.r.more_facts = func(): return {"campaign_done": true, "modifiers": WorldStates.modifiers}
		g.r.progress = func(_p): return {"public": [1, 0]}
		var spots: Array = great.lands[land].small
		var next := [0]
		var go := func():      # (he goes from one to the next)
			if g.e.active.get("over", false) or g.e.active.is_empty() and not g.e._laying and g.e.called.is_empty():
				g.hero.position = (spots[next[0] % spots.size()][0] as Transform3D).origin
				next[0] += 1
				g.e.look()
			elif not g.e.active.is_empty():
				g.hero.position = (g.e.active.at as Transform3D).origin
		await _whisper_done(g, int(ids[0]), go, "the whisper of the %s" % what)
		await _over(g)
	ended += 1


class Purse extends RefCounted:
	signal currency_changed(currency: int, amount: int)
	var currencies := {}
	var class_sno := -1
	func add_currency(c, n: int) -> void:
		currencies[int(c)] = int(currencies.get(int(c), 0)) + n
		currency_changed.emit(int(c), int(currencies[int(c)]))
	func add(_it: Dictionary) -> int: return 0
	func cells(_tab: String) -> Array: return []


func _kept() -> void:
	print("-- the save")
	var g: Dictionary = await _start()
	var t: int = World.turn("helltide")
	g.w.done = {"a": 3}
	g.w.had = {"b": t, "old": t - 1}
	var d = JSON.parse_string(JSON.stringify(g.w.to_save()))
	g.w.from_save({})
	ok(g.w.done.is_empty() and g.w.had.is_empty(), "a save without it loads")
	g.w.from_save(d)
	ok(g.w.done == {"a": 3} and g.w.had == {"b": t}, "what was had is kept, and what is over is not")
	await _over(g)
	ended += 1


class Leads extends Folk:      # ambient.gd lead: he goes there by himself
	func lead(a: Dictionary, dest: Vector3) -> bool:
		a["leading"] = true
		a["path"] = PackedVector3Array([a.node.position, dest])
		a["to"] = dest
		return true
	func go(dt: float) -> void:
		for a in actors:
			if a.get("leading", false):
				a.node.position = a.node.position.move_toward(a.to, 1.2 * dt)
				a.leading = a.node.position != a.to


func _soul() -> void:
	print("-- the lost soul is led, and attacked")
	var g: Dictionary = await _start()
	var folk := Leads.new()
	g.hero.add_child(folk)
	g.folk = folk
	g.hero.ambient = folk
	g.view.ambient = folk
	var ms: int = info.sets.keys().filter(func(k): return int(info.sets[k].quest) == 974913)[0]
	await _lay(g, ms)
	var s = g.e.sides.values()[0]
	var said := []
	g.r.posted.connect(func(type, p): said.append(p.get("string", "")) if type == 36 else null)
	var guarded := false
	var places := {}
	var way := []
	var time := 0.0
	while not g.e.sides.is_empty() and time < 300.0:
		if way.is_empty() or s.current != way[-1]:
			way.append(s.current)
		_step(g, 0.5)
		folk.go(0.5)
		for a in folk.actors:
			if a.get("guarded", false):
				guarded = true
				places[(a.node as Node3D).position.snapped(Vector3.ONE)] = true
		time += 0.5
		if int(time) % 10 == 0:
			await process_frame
	ok(way.slice(0, 3) == [78, 51, 54], "it is gone through by %s in %d s" % [way, int(time)])
	ok(guarded and places.size() > 5, "the soul walks (%d places) and the foes may go for it" % places.size())
	await _over(g)
	ended += 1
