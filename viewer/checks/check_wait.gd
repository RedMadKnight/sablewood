extends Node
# The main thread waits for a thread that asks the rendering server for something back (pool.gd serve_until
# and take, game.gd wait_worker): both go on. Waiting without serving stood for good, so a guard ends the check after 20 s.
# godot --headless --path . res://viewer/checks/check_wait.tscn
const Pool = preload("res://viewer/pool.gd")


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
	over[0] = true
	guard.wait_to_finish()
	var ok := got == [3, 3]
	print("check: %s the worker and a pool's task asked the rendering server while waited for: %s" % ["ok  " if ok else "FAIL", got])
	print("check_wait: %d failed" % (0 if ok else 1))
	get_tree().quit(0 if ok else 1)
