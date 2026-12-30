extends Node
# The main thread waits for a thread that asks the rendering server for something back (pool.gd serve_until
# and take, game.gd wait_worker): both go on. Waiting without serving stood for good, so a guard ends the check after 20 s.
# And who was refused has the worker as soon as it is free (game.gd ask_again).
# godot --headless --path . res://viewer/checks/check_wait.tscn
const Pool = preload("res://viewer/pool.gd")

var _reads := false      # the made-up reading of the world: a job whenever the worker is free
var _jobs := 0


func _process(_delta: float) -> void:
	if _reads and Game.worker_free():
		Game.run(func(): OS.delay_msec(30), func(_r): _jobs += 1)


func _ready() -> void:
	var over := [false]
	var guard := Thread.new()
	guard.start(func():
		for i in 200:
			if over[0]:
				return
			OS.delay_msec(100)
		print("check: FAIL the main thread and the one it waits for stand")
		print("check_wait: 1 failed")
		OS.kill(OS.get_process_id()))
	var got := []
	var ask := func():
		OS.delay_msec(50)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.ONE, Vector3.UP])
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		got.append((m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())
		return true
	Game.run(ask)
	Game.wait_worker()
	var id := Pool.add(ask)
	Pool.take(id)
	# a request refused beside jobs that follow one another, as when the world is read: it has the next free moment
	while not Game.worker_free():
		await get_tree().process_frame
	_reads = true
	while Game.worker_free():
		await get_tree().process_frame
	var row := [0, -1]      # times asked, jobs done when it was taken
	var want := [null]
	want[0] = func():
		row[0] += 1
		if not Game.run(func(): return true, func(_r): row[1] = _jobs):
			Game.ask_again(self, want[0])
	want[0].call()
	var until := Time.get_ticks_msec() + 5000
	while row[1] < 0 and Time.get_ticks_msec() < until:
		await get_tree().process_frame
	var soon: bool = row[1] >= 0 and row[1] <= 3
	print("check: %s refused, it is taken after %d of the jobs in the row, asked %d times" % ["ok  " if soon else "FAIL", row[1], row[0]])
	_reads = false
	while not Game.worker_free():
		await get_tree().process_frame
	var kept: Array = await _kept()
	over[0] = true
	guard.wait_to_finish()
	var ok := got == [3, 3]
	print("check: %s the worker and a pool's task asked the rendering server while waited for: %s" % ["ok  " if ok else "FAIL", got])
	print("check_wait: %d failed" % (int(not ok) + int(not soon) + kept.size()))
	get_tree().quit(0 if ok and soon and kept.is_empty() else 1)


# The worker kept for the ground (game.gd keep_for_ground): what failed.
func _kept() -> Array:
	var bad := []
	var say := func(ok: bool, what: String):
		print("check: %s %s" % ["ok  " if ok else "FAIL", what])
		if not ok:
			bad.append(what)
	Game.Rules.num("load.ground_alone_s", 4.0)
	Game.Rules._own["load.ground_alone_s"] = 1.0
	Game.keep_for_ground(true)
	say.call(Game.busy and not Game.worker_free() and not Game.run(func(): pass), "kept for the ground the worker is busy to others")
	Game.ground_asks = true
	var on: bool = Game.run(func(): pass)
	Game.ground_asks = false
	say.call(on, "and free to the ground")
	var ran := []            # ms at which others' jobs began
	var t0 := Time.get_ticks_msec()
	for k in 3:
		Game.run_soon(self, func(): ran.append(Time.get_ticks_msec() - t0))
	while Time.get_ticks_msec() - t0 < 2600:
		Game.keep_for_ground(true)
		await get_tree().process_frame
	say.call(ran.size() == 2 and ran[0] >= 900 and ran[1] - ran[0] >= 900, "others have one job in a second meanwhile: at %s ms" % [ran])
	Game.keep_for_ground(false)
	for k in 5:
		await get_tree().process_frame
	while not Game.worker_free():
		await get_tree().process_frame
	say.call(ran.size() == 3 and ran[2] < 2900, "let go, the next one waiting has it at once: %s" % [ran])
	Game.keep_for_ground(true)
	OS.delay_msec(1100)
	say.call(Game.worker_free(), "no word for a second: it is anybody's")
	Game.keep_for_ground(false)
	return bad
