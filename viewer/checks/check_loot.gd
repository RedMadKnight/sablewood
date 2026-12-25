extends Node
## What kills leave (loot.gd), with the game's worker at work the way the world's streaming keeps it: job after job.
##   godot --headless --path . res://viewer/checks/check_loot.tscn -- <game dir> <definitions> before|after=<file> [kills=300]
## before=<file>: the kills one by one with the worker idle; what each leaves is written there (runs with the older loot.gd too).
## after=<file>: the same kills beside the worker, from an items.gd that has read nothing: the same things, no read on the main
## thread beside the worker, none lost.
## A script error would leave it hanging: run it under `timeout`.

const Loot = preload("res://viewer/loot.gd")
const Items = preload("res://viewer/items.gd")
const Inventory = preload("res://viewer/inventory.gd")
const MONSTERS := [1252106, 1, 2, 3]       # made up but for the warg: the loot asks only a kill's "rarity" and the level, and those vary
const LEVELS := [1, 12, 45, 70]
const SECONDS := 80.0


# Takes everything and writes it down.
class Bag extends RefCounted:
	const CURRENCY_GOLD := -1
	var potions := 0
	var potions_max := 1000000
	var gold := 0
	var things: Array = []
	func add_currency(_which: int, n: int) -> void:
		gold += n
	func add_potions(n: int) -> int:
		potions += n
		return n
	func add(t: Dictionary, _n := -1) -> int:
		things.append(str([t.sno, t.name, t.quality, t.get("level"), t.get("power"), t.get("sockets", 0), t.get("name_parts"),
			t.get("affixes", []).map(func(e): return [e.sno, e.kind, e.get("values")]), t.get("aspect", {}).get("sno")]))
		return 0


var _fails := 0
var _streams := false
var _at := 0
var _records: Array = []
var _jobs := 0
var _items = null


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _ready() -> void:
	_run.call_deferred()
	await get_tree().create_timer(SECONDS).timeout
	print("check: FAIL not done in %.0f s" % SECONDS)
	get_tree().quit(1)


# The world's streaming: whenever the worker is idle at a frame it gets records to read, until others ask for it.
func _process(_d: float) -> void:
	if _streams and Game.worker_free():
		_jobs += 1
		Game.run(func():
			var until := Time.get_ticks_msec() + 100
			while Time.get_ticks_msec() < until and not Game.wanted:
				_at = (_at + 1) % _records.size()
				Game.storage.record_json(int(_records[_at].id)))


# The list of all items, a slice whenever the worker is free, as prologue.gd reads it.
func _index(is_busy: bool) -> void:
	if not is_busy and _items != null and not _items.index_ready():
		Game.run(func(): return _items.index_job())


func _kill(loot, i: int) -> void:
	loot.on_killed({"actor": MONSTERS[i % MONSTERS.size()], "rarity": i % 4}, LEVELS[(i / 4) % LEVELS.size()])


func _run() -> void:
	var a := OS.get_cmdline_user_args()
	var s = Game.storage
	if a.size() < 3 or not s.open(a[0]) or not s.load_definitions(a[1]) or not a[2].contains("="):
		print("check: FAIL <game dir> <definitions> before|after=<file>")
		get_tree().quit(1)
		return
	s.set_locale("plpl")
	var kills := 300
	for x in a:
		if x.begins_with("kills="):
			kills = int(x.substr(6))
	var mode := a[2].get_slice("=", 0)
	var file := a[2].substr(mode.length() + 1)
	_items = Items.new(s)
	var classes: Array = _items._class_at.values()
	classes.sort()
	if mode == "before":
		_items.index_step(-1)
		var all := {}
		for c in classes:
			var bag := Bag.new()
			var loot = _loot(bag, c)
			var t := Time.get_ticks_msec()
			for i in kills:
				_kill(loot, i)
			if loot.has_method("settle"):
				loot.settle()
			all[str(c)] = [bag.gold, bag.potions, bag.things]
			print("check: class %d: %d kills leave %d gold, %d charges, %d things (%d ms)" % [c, kills, bag.gold, bag.potions, bag.things.size(), Time.get_ticks_msec() - t])
		var f := FileAccess.open(file, FileAccess.WRITE)
		f.store_string(JSON.stringify(all))
		f.close()
		get_tree().quit(0)
		return

	var want: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file))
	_records = s.toc_entries(1)
	Game.busy_changed.connect(_index)
	_streams = true
	await get_tree().process_frame
	await get_tree().process_frame
	var reads0 := int(s.foreign_reads())
	var late := 0
	for c in classes:
		var bag := Bag.new()
		var loot = _loot(bag, c)
		var waited := 0
		for i in kills:
			_kill(loot, i)
			waited = maxi(waited, loot._waiting.size())
			if i % 3 == 2:
				await get_tree().process_frame
		late = maxi(late, waited)
		var t := Time.get_ticks_msec()
		while loot.waits():
			await get_tree().process_frame
		var w: Array = want[str(c)]
		var odd := -1
		for i in maxi(w[2].size(), bag.things.size()):
			if i >= w[2].size() or i >= bag.things.size() or String(w[2][i]) != String(bag.things[i]):
				odd = i
				break
		_say(odd < 0 and not bag.things.is_empty() and int(w[0]) == bag.gold and int(w[1]) == bag.potions, "class %d: the same %d things, %d gold, %d charges as with the worker idle; at most %d kills waited, the last %d ms" % [
			c, bag.things.size(), bag.gold, bag.potions, waited, Time.get_ticks_msec() - t])
		if odd >= 0:
			print("check:   thing %d: was %s\ncheck:   now %s" % [odd, w[2][odd] if odd < w[2].size() else "-", bag.things[odd] if odd < bag.things.size() else "-"])
	_say(late > 0, "kills did wait for the worker (%d at once)" % late)

	# the hero's own bag
	var inv = Inventory.new(s, _items, classes[0], 1) if not Game.busy else null
	while inv == null:
		if Game.worker_free():
			inv = Inventory.new(s, _items, classes[0], 1)
		else:
			await Game.busy_changed
	var real = _loot(inv, classes[0])
	for i in kills:
		_kill(real, i)
		if i % 3 == 2:
			await get_tree().process_frame
	while real.waits():
		await get_tree().process_frame
	_say(int(real.given_items) > 0 and int(inv.gold()) == int(real.given_gold), "into the hero's own bag: %d things, %d gold" % [real.given_items, real.given_gold])

	# the play's end while kills wait
	var last := Bag.new()
	var end = _loot(last, classes[0])
	while Game.worker_free():
		await get_tree().process_frame
	for i in kills:
		_kill(end, i)
	var waiting: bool = end.waits()
	end.settle()
	var w0: Array = want[str(classes[0])]
	_say(waiting and not end.waits() and int(w0[0]) == last.gold and str(w0[2]) == str(last.things), "settle() hands over all that waits: %d things" % last.things.size())
	for i in 5:
		await get_tree().process_frame
	_say(last.things.size() == w0[2].size(), "and nothing twice")
	_streams = false
	_say(int(s.foreign_reads()) == reads0 and _jobs > 10, "%d reads on the main thread beside the worker, in %d jobs of the streaming" % [int(s.foreign_reads()) - reads0, _jobs])
	Game.wait_worker()
	print("check: %s" % ("all passed" if _fails == 0 else "%d FAILED" % _fails))
	get_tree().quit(0 if _fails == 0 else 1)


func _loot(bag, class_sno: int):
	var loot = Loot.new(null, bag, class_sno)
	loot.items = _items
	loot.rng.seed = 7 + class_sno
	return loot
