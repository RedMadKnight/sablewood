extends SceneTree
## The end of the game: tasks of the engine's pool are all claimed (pool.gd).
##
##   Godot --headless --path <repo> --script res://viewer/checks/check_closing.gd
##
## The process is run once more by itself with tasks left behind, and has to end with code 0. With "-- raw" it leaves one
## in the pool the way pool.gd is there to prevent, and goes down with an access violation (to see that the check can tell).

const Pool = preload("res://viewer/pool.gd")
const SELF := "res://viewer/checks/check_closing.gd"
var good := 0
var bad := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "raw" in args:
		WorkerThreadPool.add_task(func(): OS.delay_msec(5))
		_leave.call_deferred(0.3)
	elif "left" in args:
		var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
		Pool.let_run(func(): img.resize(32, 32))      # ended, nobody asked
		Pool.add(func(): OS.delay_msec(400))          # still at work as the game closes
		_leave.call_deferred(0.1)
	else:
		_run.call_deferred()


func _leave(after: float) -> void:
	await create_timer(after).timeout
	quit()


func ok(is_so: bool, what: String) -> void:
	good += int(is_so)
	bad += int(not is_so)
	print("  %s %s" % ["ok   " if is_so else "FAIL ", what])


func _run() -> void:
	await process_frame
	print("the pool's tasks")
	var got := []
	var id := Pool.add(func(): got.append(1), "a check")
	while not Pool.ended(id):
		await process_frame
	Pool.take(id)
	ok(got == [1] and Pool._held.is_empty(), "one added is run and claimed")
	Pool.take(id)
	ok(Pool.ended(id), "claimed twice does nothing")
	for i in 5:
		Pool.let_run(func(): got.append(2))
		await create_timer(0.05).timeout
	ok(got.size() == 6 and Pool._loose.size() == 1, "those nobody asks for are claimed as the next one comes (%d left)" % Pool._loose.size())
	ok(Pool.end() == 1 and Pool._held.is_empty() and Pool._loose.is_empty(), "the end claims the rest")

	print("who adds tasks")
	var past := []
	for file in DirAccess.get_files_at("res://viewer"):
		if file.ends_with(".gd") and file != "pool.gd" and FileAccess.get_file_as_string("res://viewer".path_join(file)).contains("WorkerThreadPool.add_task"):
			past.append(file)
	ok(past.is_empty(), "nobody past pool.gd %s" % (str(past) if not past.is_empty() else ""))

	print("a game closed with tasks left")
	var out := []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", SELF, "--", "left"], out, true)
	var told := "".join(out)
	ok(code == 0, "ends with code %d" % code)
	ok(told.contains("2 tasks of the pool waited for") and told.contains("game: closed"), "and waited for both")
	print("check_closing: %d passed, %d failed" % [good, bad])
	quit(1 if bad > 0 else 0)
