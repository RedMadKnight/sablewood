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
	over[0] = true
	guard.wait_to_finish()
	var ok := got == [3, 3]
	print("check: %s the worker and a pool's task asked the rendering server while waited for: %s" % ["ok  " if ok else "FAIL", got])
	print("check_wait: %d failed" % (int(not ok) + int(not soon)))
	get_tree().quit(0 if ok and soon else 1)
