extends Node
## Check of a stall's line (frame_steps.gd): frames whose cost is known are told by the step it lies in.
##   godot --headless --path . res://viewer/checks/check_stall.tscn
const Steps = preload("res://viewer/frame_steps.gd")
var _do := ""
var _fails := 0


func _busy(ms: float) -> void:
	var till := Time.get_ticks_usec() + int(ms * 1000.0)
	while Time.get_ticks_usec() < till:
		pass


func _process(_dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	match _do:
		"named":
			_busy(150)
			Steps.part("a named part", t0)
		"unnamed":
			_busy(150)
		"one within another":
			_busy(100)
			Steps.part("the inner", t0)
			_busy(50)
			Steps.part("the outer", t0)
		"put off":
			_busy.call_deferred(150)
	_do = ""


# The ms of a step in a stall's line, 0 when it is not told.
static func _of(line: String, step: String) -> float:
	var m := RegEx.create_from_string(step + " (\\d+)").search(line.get_slice("| steps:", 1))
	return float(m.get_string(1)) if m != null else 0.0


func _ready() -> void:
	Game.watch_stalls(true)
	for i in 5:
		await get_tree().process_frame
	for c in [["named", "nodes with a name"], ["unnamed", "nodes without one"], ["one within another", "nodes with a name"],
			["put off", "calls put off"], ["awaited", "scripts that waited for the frame"]]:
		var had: int = Game.stalls.size()
		if c[0] == "awaited":
			await get_tree().process_frame
			_busy(150)
		else:
			_do = c[0]
		for i in 3:
			await get_tree().process_frame
		var lines: Array = Game.stalls.slice(had).filter(func(s): return _of(s[2], c[1]) >= 140.0)
		# (another program may take the processor meanwhile: more than the 150 is no fault, another step is)
		var ok: bool = lines.size() == 1 and _of(lines[0][2], c[1]) <= lines[0][1] + 1.0
		print("check: %s %s -> %s: %s" % ["ok  " if ok else "FAIL", c[0], c[1], str(Game.stalls.slice(had))])
		_fails += 0 if ok else 1
	Game.watch_stalls(false)
	for i in 3:
		await get_tree().process_frame
	print("check: %s" % ("all well" if _fails == 0 else "%d FAILED" % _fails))
	get_tree().quit(1 if _fails > 0 else 0)
