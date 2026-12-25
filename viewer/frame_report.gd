extends Node
# What the frames' time goes on, said to the log every `every` seconds of a watched play
# (--frame-report=<s>, for checks; nothing here is part of the game's rules):
#  - the main thread's time, part by part of the engine's loop, from one drawing's end to the next's:
#    input and the wait before the frame, physics, the scripts that awaited the frame, the nodes'
#    own work, the skeletons (scene_tree.cpp _process_group: their updates are told right after the nodes'
#    work, with what follows them), the deferred calls (what is drawn anew by scripts, too), the timers,
#    moved things and freed nodes, the drawing's preparation;
#  - the parts the scripts name themselves (Game.part), and the following of poses;
#  - each viewport's drawing as the renderer measured it, on the processor and on the card (the card's
#    time comes some frames later: averages are told, not one frame's), and what was drawn in it: things,
#    calls and triangles, the picture's own and the shadows';
#  - with nodes_on(), the nodes' own work by script or class.
# Averages of all the window's frames, then of those over SLOW ms alone.
# To measure, let the log go to a file by the engine's own --log-file <path> (before the scene's name), and the
# output nowhere (NUL): with the output sent to a file, the engine's debug builds write that file through to the
# disk after every print (windows_terminal_logger.cpp FlushFileBuffers), some 5 to 12 ms each on the main thread.
# The log of --log-file is handed to the system at each print too, so a crash loses none of it.

const SLOW := 100.0   # ours, ms: as Game.STALL_MS
const PARTS := ["before", "physics", "scripts that waited for the frame", "nodes", "skeletons", "deferred calls", "timers and moved things", "drawing"]
const Follower = preload("res://viewer/pose_follower.gd")
const Cloth = preload("res://viewer/cloth_modifier.gd")
var every := 10.0
var _left := 0.0
var _marks := {}      # of the frame under way: when each part began
var _rows := []       # of the window: the parts' ms, one row a frame
var _views := {}      # a viewport's RID -> its name
var _drawn := {}      # RID -> [frames, processor ms, card ms, things, calls, triangles, shadows' things, calls, triangles]
var _setup := 0.0
var _by_node := {}    # script or class -> [us, times]
var _last := 0
var _nodes := false
var _scan := 0.0


class Edge extends Node:
	var call_it: Callable
	func _process(_delta: float) -> void:
		call_it.call()


class Probe extends Node:
	var report
	var who := ""
	func _process(_delta: float) -> void:
		report._mark(who)


func _ready() -> void:
	for edge in [[-1000000, _nodes_begin], [1000000, _nodes_end]]:
		var e := Edge.new()
		e.process_priority = edge[0]
		e.call_it = edge[1]
		add_child(e)
	# (functions of its own, none written in place: the servers let go of theirs after the scripts are gone)
	get_tree().physics_frame.connect(_physics_begins)
	get_tree().process_frame.connect(_idle_begins)
	RenderingServer.frame_pre_draw.connect(_drawing_begins)
	RenderingServer.frame_post_draw.connect(_drawn_once)


func _exit_tree() -> void:
	RenderingServer.frame_pre_draw.disconnect(_drawing_begins)
	RenderingServer.frame_post_draw.disconnect(_drawn_once)


func _nodes_begin() -> void:
	_last = Time.get_ticks_usec()
	_marks["nodes"] = _last
	_queue_begins.call_deferred()


func _nodes_end() -> void:
	_marks["put off"] = Time.get_ticks_usec()
	_queue_ends.call_deferred()


# (the first and the last of the calls the nodes put off)
func _queue_begins() -> void:
	_marks["queue"] = Time.get_ticks_usec()


func _queue_ends() -> void:
	_marks["queue done"] = Time.get_ticks_usec()


func _physics_begins() -> void:
	if not _marks.has("physics"):
		_marks["physics"] = Time.get_ticks_usec()


func _idle_begins() -> void:
	_marks["idle"] = Time.get_ticks_usec()


func _drawing_begins() -> void:
	_marks["drawing"] = Time.get_ticks_usec()


func _drawn_once() -> void:
	var now := Time.get_ticks_usec()
	var m := _marks
	_marks = {"before": now}
	if not m.has("before") or not m.has("nodes") or not m.has("put off") or not m.has("drawing") or not m.has("idle"):
		return
	var physics: int = m.get("physics", m.idle)
	var queue: int = maxi(m.get("queue", m["put off"]), m["put off"])
	var queued: int = maxi(m.get("queue done", queue), queue)
	_rows.append([(physics - m.before) / 1000.0, (m.idle - physics) / 1000.0, (m.nodes - m.idle) / 1000.0, (m["put off"] - m.nodes) / 1000.0,
		(queue - m["put off"]) / 1000.0, (queued - queue) / 1000.0, (m.drawing - queued) / 1000.0, (now - m.drawing) / 1000.0, (now - m.before) / 1000.0])
	_setup += RenderingServer.get_frame_setup_time_cpu()
	for rid in _views:
		var d: Array = _drawn.get(rid, [0, 0.0, 0.0, 0, 0, 0, 0, 0, 0])
		d[0] += 1
		d[1] += RenderingServer.viewport_get_measured_render_time_cpu(rid)
		d[2] += RenderingServer.viewport_get_measured_render_time_gpu(rid)
		for k in 2:
			var type := RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE if k == 0 else RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW
			d[3 + k * 3] += RenderingServer.viewport_get_render_info(rid, type, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME)
			d[4 + k * 3] += RenderingServer.viewport_get_render_info(rid, type, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
			d[5 + k * 3] += RenderingServer.viewport_get_render_info(rid, type, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
		_drawn[rid] = d


func _process(delta: float) -> void:
	_scan -= delta
	if _scan <= 0.0:
		_scan = 5.0
		_views = {get_viewport().get_viewport_rid(): "the window"}
		for v: SubViewport in get_tree().root.find_children("*", "SubViewport", true, false):
			_views[v.get_viewport_rid()] = String(v.get_path())
		for rid in _views:
			RenderingServer.viewport_set_measure_render_time(rid, true)
		if _nodes:
			_probe_all()
	_left -= delta
	if _left <= 0.0:
		_left = every
		report("")


## What was gathered since the last report, under `tag`; then from nothing.
func report(tag: String) -> void:
	if not _rows.is_empty() and Game.stall_watch:
		var slow := _rows.filter(func(r): return r[-1] > SLOW)
		print("frames%s at %.0f s: %d, %s" % [(" (" + tag + ")") if tag != "" else "", Time.get_ticks_msec() / 1000.0, _rows.size(), _told(_rows)])
		if not slow.is_empty():
			print("frames:   the %d over %.0f ms: %s" % [slow.size(), SLOW, _told(slow)])
		for rid in _drawn:
			var d: Array = _drawn[rid]
			if d[4] + d[7] == 0 and d[1] < 0.05 * d[0]:
				continue
			var n := float(d[0])
			print("frames:   %s: processor %.1f ms (and %.1f to set the frame up), card %.1f ms; drawn %d things in %d calls, %d thousand triangles; shadows %d things in %d calls, %d thousand triangles" % [
				_views.get(rid, "a viewport gone"), d[1] / n, _setup / _rows.size(), d[2] / n, d[3] / n, d[4] / n, d[5] / n / 1000.0, d[6] / n, d[7] / n, d[8] / n / 1000.0])
		if not _by_node.is_empty():
			var keys := _by_node.keys()
			keys.sort_custom(func(a, b): return _by_node[a][0] > _by_node[b][0])
			print("frames:   the nodes' own work, ms a frame: %s" % ", ".join(keys.slice(0, 16).map(func(k): return "%s %.2f (x%d)" % [k, _by_node[k][0] / 1000.0 / _rows.size(), roundi(float(_by_node[k][1]) / _rows.size())])))
		var parts: Dictionary = Game.part_sums if Game.part_sums is Dictionary else {}
		parts["poses followed (of the skeletons)"] = Follower.spent
		parts["cloth (of the skeletons)"] = Cloth.spent
		var named := parts.keys()
		named.sort_custom(func(a, b): return parts[a] > parts[b])
		print("frames:   named parts, ms a frame: %s" % ", ".join(named.slice(0, 12).map(func(k): return "%s %.2f" % [k, parts[k] / 1000.0 / _rows.size()])))
	Game.part_sums = {}
	Follower.spent = 0
	Cloth.spent = 0
	_rows = []
	_drawn = {}
	_by_node = {}
	_setup = 0.0


func _told(rows: Array) -> String:
	var all := rows.map(func(r): return r[-1])
	all.sort()
	var sum := []
	sum.resize(PARTS.size() + 1)
	sum.fill(0.0)
	for r in rows:
		for k in sum.size():
			sum[k] += r[k]
	var out := []
	for k in PARTS.size():
		out.append("%s %.1f" % [PARTS[k], sum[k] / rows.size()])
	return "%.1f ms each, half under %.1f, one in twenty over %.1f: %s" % [sum[-1] / rows.size(), all[all.size() / 2], all[int(all.size() * 0.95)], ", ".join(out)]


## The nodes' own work is told apart from now on: every node that works each frame gets a hidden child
## that is called right after it (what stood before it without one is counted to it). It costs some of
## the frame itself: not for the runs whose smoothness is measured.
func nodes_on() -> void:
	_nodes = true
	_probe_all()


func nodes_off() -> void:
	_nodes = false
	for p in get_tree().get_nodes_in_group("frame_probe"):
		p.queue_free()


func _probe_all() -> void:
	var stack: Array = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n == self or n is Probe:
			continue
		stack.append_array(n.get_children(true))
		if not (n.is_processing() or n.is_processing_internal()) or n.has_meta("frame_probe"):
			continue
		var s: Script = n.get_script()
		var p := Probe.new()
		p.report = self
		p.who = s.resource_path.get_file() if s != null and s.resource_path != "" else n.get_class()
		p.add_to_group("frame_probe")
		n.set_meta("frame_probe", true)
		p.tree_exiting.connect(n.remove_meta.bind("frame_probe"))
		n.add_child(p, false, Node.INTERNAL_MODE_FRONT)


func _mark(who: String) -> void:
	var now := Time.get_ticks_usec()
	var e: Array = _by_node.get(who, [0, 0])
	e[0] += now - _last
	e[1] += 1
	_by_node[who] = e
	_last = now
