extends Node
## What a world that is left leaves behind (its objects and actors, the models they are made of), freed a few ms a frame while
## the loading picture stands: in one frame, with the view, it held the picture for seconds. OURS (load.old_world_ms).
const Rules = preload("res://viewer/rules.gd")
const FEW := 8           # children a node is freed with in one go
var _todo: Array = []    # nodes outside the tree, or children of the one before them
var _data: Array = []    # dictionaries and arrays nobody else has a use for, emptied an entry at a time
var _count := 0
var _from := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_from = Time.get_ticks_msec()


## The nodes, none of them in the tree, are freed from now on.
func take(nodes: Array) -> void:
	_todo = nodes.filter(func(n): return n != null and is_instance_valid(n)) + _todo
	_count += nodes.size()


## Dictionaries and arrays of the old world, its own (their entries are taken out, whoever else may hold them).
func let_go(data: Array) -> void:
	_data.append_array(data)


func _process(_dt: float) -> void:
	var until := Time.get_ticks_usec() + int(maxf(1.0, Rules.num("load.old_world_ms", 25.0)) * 1000.0)
	while not _todo.is_empty() and Time.get_ticks_usec() < until:
		var n = _todo.back()
		if not is_instance_valid(n):
			_todo.pop_back()
		elif (n as Node).get_child_count() > FEW:
			_todo.append((n as Node).get_child(-1))
		else:
			_todo.pop_back()
			(n as Node).free()
	while _todo.is_empty() and not _data.is_empty() and Time.get_ticks_usec() < until:
		var d = _data.back()
		if d.is_empty():
			_data.pop_back()
		elif d is Array:
			d.pop_back()
		else:
			for k in d:      # (the first key; keys() would copy them all for each)
				d.erase(k)
				break
	if _todo.is_empty() and _data.is_empty():
		print("old world: %d nodes let go in parts, %d ms after it was left" % [_count, Time.get_ticks_msec() - _from])
		queue_free()
		set_process(false)


# The game closes first.
func _exit_tree() -> void:
	for i in range(_todo.size() - 1, -1, -1):
		if is_instance_valid(_todo[i]):
			_todo[i].free()
	_todo = []
	_data = []
