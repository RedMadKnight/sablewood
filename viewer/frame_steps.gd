extends Node
# Where a frame's time went, step by step of the engine's loop, for a stall's line (game.gd watch_stalls); frame_report.gd
# tells the same of all frames. The steps after one Game._process and before the next: the rest of the nodes' own work, the
# skeletons (poses, cloth), the calls put off, timers and moved things, the drawing, input and physics, the scripts that waited
# for the frame. The nodes' work is told as what the scripts name (part()) and the rest: the engine's own nodes (players of
# clips, particles) and scripts without a name here.
# The card's time is that of a drawing some frames before: it comes late.

const Follower = preload("res://viewer/pose_follower.gd")
const Cloth = preload("res://viewer/cloth_modifier.gd")
const PART_TOLD := 5.0     # ours, ms: a shorter part is not named
const STEP_TOLD := 1.0     # ours, ms: nor a shorter step

static var watched := false
static var sums = null            # part -> microseconds, while somebody gathers them (a Dictionary)
static var _parts := {}           # of the frame under way
static var _spans: Array[int] = []       # begin, end, begin, end: the parts measured, none within another
static var _nodes_done := 0       # when the nodes' own work was over; 0: it goes on
static var _named := 0            # us of the nodes' work that has a name

static var _views := {}           # the viewports whose drawing is told, by RID: the window's and the world's
var _put_off := 0
var _queue_done := 0
var _draw_from := 0
var _draw_to := 0
var _idle := 0
var _poses := 0
var _cloth := 0
var _nodes := 0.0
var _texture_mem := 0.0
var _pipes := {}


class Edge extends Node:
	var call_it: Callable
	func _process(_delta: float) -> void:
		call_it.call()


## A part of the frame's work on the main thread since t0; the time now.
static func part(what: String, t0: int) -> int:
	var now := Time.get_ticks_usec()
	if sums is Dictionary:
		sums[what] = int(sums.get(what, 0)) + now - t0
	if watched:
		_parts[what] = int(_parts.get(what, 0)) + now - t0
		# (one that holds others is counted once)
		while not _spans.is_empty() and _spans[-2] >= t0:
			_spans.resize(_spans.size() - 2)
		_spans.append(t0)
		_spans.append(now)
	return now


## The drawing of `v` is told too, as long as it is there (scenes.gd: the world is drawn in a viewport of its own).
static func watch_view(v: Viewport, name: String) -> void:
	var rid := v.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	_views[rid] = name
	v.tree_exiting.connect(func(): _views.erase(rid))


func _ready() -> void:
	var e := Edge.new()
	e.process_priority = 1000000
	e.call_it = _nodes_end
	add_child(e)
	if not _views.has(get_viewport().get_viewport_rid()):
		watch_view(get_viewport(), "the window")
	RenderingServer.frame_pre_draw.connect(_draw_begins)
	RenderingServer.frame_post_draw.connect(_draw_ends)
	get_tree().process_frame.connect(_idle_begins)
	watched = true
	begin()


func _exit_tree() -> void:
	watched = false
	RenderingServer.frame_pre_draw.disconnect(_draw_begins)
	RenderingServer.frame_post_draw.disconnect(_draw_ends)
	get_tree().process_frame.disconnect(_idle_begins)


func _nodes_end() -> void:
	_put_off = Time.get_ticks_usec()
	_nodes_done = _put_off
	_named = 0
	for k in range(0, _spans.size(), 2):
		_named += _spans[k + 1] - _spans[k]


# (the first and the last of the calls put off: what lies between the nodes' end and the first is the skeletons')
var _queue_from := 0
func _queue_begins() -> void:
	_queue_from = Time.get_ticks_usec()
	_queue_ends.call_deferred()


func _queue_ends() -> void:
	_queue_done = Time.get_ticks_usec()


func _draw_begins() -> void:
	_draw_from = Time.get_ticks_usec()


func _draw_ends() -> void:
	_draw_to = Time.get_ticks_usec()


func _idle_begins() -> void:
	_idle = Time.get_ticks_usec()


## A frame's count begins (Game._process).
func begin() -> void:
	_parts = {}
	_spans.clear()
	_named = 0
	_nodes_done = 0
	_poses = Follower.spent
	_cloth = Cloth.spent
	_nodes = Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	_texture_mem = Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)
	_pipes = _pipelines()
	_queue_begins.call_deferred()


# The drawing pipelines the engine compiled so far (a material's or a mesh's first drawing), by why.
static func _pipelines() -> Dictionary:
	return {"canvas": Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_CANVAS), "mesh": Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_MESH),
		"surface": Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SURFACE), "draw": Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW),
		"specialization": Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SPECIALIZATION)}


## What the frame from `last` to `now` went on: the named parts, then the steps.
func told(last: int, now: int, waited: float, beside: int) -> String:
	var out := ""
	var keys := _parts.keys().filter(func(k): return _parts[k] >= PART_TOLD * 1000.0)
	keys.sort_custom(func(a, b): return _parts[a] > _parts[b])
	if not keys.is_empty():
		out = "; of it " + ", ".join(keys.map(func(k): return "%s %.0f" % [k, _parts[k] / 1000.0]))
	if _put_off < last:
		return out       # (the count began within it)
	var draws := _draw_from >= _put_off and _draw_to >= _draw_from      # (not without a window)
	var queue := clampi(_queue_from, _put_off, _draw_from if draws else now)
	var queued := clampi(_queue_done, queue, _draw_from if draws else now)
	var from := _draw_from if draws else queued
	var to := _draw_to if draws else queued
	var idle := clampi(_idle, to, now)
	var steps := []
	for s in [["nodes with a name", _named], ["nodes without one", _put_off - last - _named], ["skeletons", queue - _put_off],
			["calls put off", queued - queue], ["timers and moved things", from - queued], ["drawing", to - from],
			["input and physics" if draws else "moved things, input and physics", idle - to], ["scripts that waited for the frame", now - idle]]:
		if s[1] >= STEP_TOLD * 1000.0:
			steps.append("%s %.0f" % [s[0], s[1] / 1000.0])
	out += " | steps: " + ", ".join(steps)
	var poses := (Follower.spent - _poses) / 1000.0
	var cloth := (Cloth.spent - _cloth) / 1000.0
	if poses + cloth >= STEP_TOLD:
		out += " | of the skeletons: poses %.0f, cloth %.0f" % [poses, cloth]
	if draws:
		out += " | drawn: %s, setting up %.1f ms, %d things, %d calls" % [", ".join(_views.keys().map(func(rid): return "%s processor %.1f card %.1f" % [
			_views[rid], RenderingServer.viewport_get_measured_render_time_cpu(rid), RenderingServer.viewport_get_measured_render_time_gpu(rid)])),
			RenderingServer.get_frame_setup_time_cpu(), int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)), int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))]
		# (a window nobody looks at may be shown seldom by the system, and the drawing waits for that: such frames say nothing of the game)
		var window := []
		if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MINIMIZED:
			window.append("minimized")
		if not DisplayServer.window_is_focused():
			window.append("without focus")
		if not window.is_empty():
			out += " | the window: " + ", ".join(window)
	var made := _pipelines()
	var why := []
	for k in made:
		if made[k] > _pipes[k]:
			why.append("%s %d" % [k, int(made[k] - _pipes[k])])
	if not why.is_empty():
		out += " | pipelines compiled: " + ", ".join(why)
	var nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT) - _nodes)
	var mb := (Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) - _texture_mem) / 1048576.0
	if nodes != 0 or absf(mb) >= 0.1:
		out += " | nodes %+d, textures %+.1f MB" % [nodes, mb]
	if waited >= STEP_TOLD or beside > 0:
		out += " | waited for the worker %.0f, %d reads beside it" % [waited, beside]
	return out
