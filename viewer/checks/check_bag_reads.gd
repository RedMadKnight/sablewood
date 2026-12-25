extends Node
## Picking up, wearing, taking off and socketing things drawn by the game's worker, while its next job runs: no record is
## read on the main thread, and what the things' tooltips say stays the same.
##   godot --headless --path . res://viewer/checks/check_bag_reads.tscn -- <game dir> <definitions> before|after=<file>
## before=<file>: writes the tooltips there and tells the reads; after=<file>: compares with it, and no read may happen.
## The job beside only holds the worker's turn and reads nothing, so the older code is counted too without harm.
## A script error would leave it hanging: run it under `timeout`.

const Items = preload("res://viewer/items.gd")
const Inventory = preload("res://viewer/inventory.gd")
const Gems = preload("res://viewer/gems.gd")
const Runes = preload("res://viewer/runes.gd")
const LEVEL := 45
const SECONDS := 60.0

var _fails := 0
var _hold := true


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _ready() -> void:
	_run.call_deferred()
	await get_tree().create_timer(SECONDS).timeout
	print("check: FAIL not done in %.0f s" % SECONDS)
	_hold = false
	get_tree().quit(1)


func _free() -> void:
	while not Game.worker_free():
		await get_tree().process_frame


func _run() -> void:
	var a := OS.get_cmdline_user_args()
	var s = Game.storage
	if a.size() < 3 or not s.open(a[0]) or not s.load_definitions(a[1]) or not a[2].contains("="):
		print("check: FAIL <game dir> <definitions> before|after=<file>")
		get_tree().quit(1)
		return
	s.set_locale("plpl")
	var mode := a[2].get_slice("=", 0)
	var file := a[2].substr(mode.length() + 1)
	var items = Items.new(s)
	items.index_step(-1)
	var classes: Array = items._class_at.values()
	classes.sort()
	var told := {}
	var reads := 0
	for c in classes:
		var inv = Inventory.new(s, items, c, LEVEL)
		# drawn by the worker, as a kill's things are
		var drawn := {"things": [], "stones": []}
		Game.run(func():
			for i in 60:
				var t: Dictionary = items.drop(LEVEL, {"rarity": i % 4}, c, 500 + i)
				if not t.is_empty():
					if items.max_sockets(t) > 0:
						items.add_socket(t)
					drawn.things.append(t)
			for kind in Gems.kinds(items).values():
				drawn.stones.append(items.roll(int(kind[2][0]), LEVEL, 0))
			for sno in Runes.all(items).slice(0, 4):
				drawn.stones.append(items.roll(int(sno), LEVEL, 0)))
		await _free()
		# another job has the worker's turn
		_hold = true
		Game.run(func():
			while _hold:
				OS.delay_msec(2))
		await get_tree().process_frame
		var from := int(s.foreign_reads())
		var worn := 0
		var put := 0
		var out := 0
		for t in drawn.things:
			if inv.equip(t):
				worn += 1
			elif int(inv.add(t)) > 0:
				inv.remove(0, 0)
				inv.add(t)
		for g in drawn.stones:
			inv.add(g, 1)
		for slot in inv.equipped:
			var t: Dictionary = inv.equipped[slot]
			for tab in Inventory.TABS:
				for i in inv.cells(tab).size():
					var stone: Dictionary = inv.cell(tab, i)
					if String(stone.get("kind", "")) == "gem" and int(t.get("sockets", 0)) > 0 and int((t.get("gems", [0]) as Array)[0]) == 0 and inv.put_gem(t, tab, i) == "":
						put += 1
			if put > out and inv.take_gem(t) == "":
				out += 1
		var beside: bool = not Game.worker_free()
		var n := int(s.foreign_reads()) - from
		reads += n
		_hold = false
		await _free()
		_say(beside and worn > 3 and put > 0 and out > 0 and (n == 0 or mode == "before"), "class %d: %d of %d things worn in turn, %d stones put in, %d taken out, %d reads beside the worker" % [c, worn, drawn.things.size(), put, out, n])
		# the tab and the slots are those of the type's record; the tooltips as they were
		var wrong := 0
		var lines: Array = []
		for t in drawn.things + drawn.stones:
			var type: Dictionary = items._record(int(t.type))
			var body: Array = (type.get("arBodySlots", []) as Array).map(func(b): return int(b))
			if int(t.pack_slot) != int(type.get("ePackSlot", 0)) or inv.body_slots(t) != body:
				wrong += 1
			lines.append("\n".join(items.tooltip_lines(t)))
		_say(wrong == 0, "class %d: tabs and slots by the types' records, %d differ" % [c, wrong])
		told[str(c)] = lines
	if mode == "before":
		var f := FileAccess.open(file, FileAccess.WRITE)
		f.store_string(JSON.stringify(told))
		f.close()
		_say(reads > 0, "the older code reads: %d in all (the counter counts)" % reads)
	else:
		var was: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file))
		var n := 0
		var other := 0
		for k in told:
			for i in (told[k] as Array).size():
				n += 1
				if i >= (was[k] as Array).size() or String(was[k][i]) != String(told[k][i]):
					other += 1
		_say(n > 0 and other == 0, "%d tooltips, %d not as they were" % [n, other])
	print("check: %s" % ("all passed" if _fails == 0 else "%d FAILED" % _fails))
	get_tree().quit(0 if _fails == 0 else 1)
