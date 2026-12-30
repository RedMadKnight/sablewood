# Which of a list's things are near a place, without looking at all of them: each is kept in the cell, seen
# from above, that it stands in. ambient.gd's actors use it (its people looked at every other actor each
# frame, a thousand and more, for the few beside them).
# What it gives is a choice only: who asks measures each thing itself, by where it is now. Ours: the cells.
extends RefCounted

const CELL := 4.0                          # m
const WIDE := 2.0                          # m: a thing with a wider body is near everything
const ANYWHERE := Vector2i(1 << 30, 0)     # the wide ones' cell
const NOWHERE := Vector2i(1 << 30, 1)      # of those whose node is gone

var _list = null      # the list it was made of: [{node, radius}]
var _at := []         # by a thing's place in the list: its cell
var _cells := {}      # cell -> places in the list


## Every thing is put where it is now.
func refresh(list: Array) -> void:
	if is_same(list, _list) and list.size() > _at.size():
		_at.resize(list.size())      # (some came: null is no cell yet, the others keep theirs)
	elif not is_same(list, _list) or list.size() != _at.size():
		_list = list
		_cells = {}
		_at = []
		_at.resize(list.size())
		_at.fill(null)
	for n in list.size():      # (moved() for each, but for those that stand in their cell still)
		var a: Dictionary = list[n]
		if is_instance_valid(a.node) and a.radius <= WIDE:
			var p: Vector3 = (a.node as Node3D).position
			if _at[n] == Vector2i(floori(p.x / CELL), floori(p.y / CELL)):
				continue
		moved(n)


## Whether the list is another than at the last refresh (things came or went).
func other(list: Array) -> bool:
	return not is_same(list, _list) or list.size() != _at.size()


## The thing `n` of the list may stand elsewhere now.
func moved(n: int) -> void:
	var a: Dictionary = _list[n]
	var c := NOWHERE
	if is_instance_valid(a.node):
		if a.radius > WIDE:
			c = ANYWHERE
		else:
			var p: Vector3 = (a.node as Node3D).position
			c = Vector2i(floori(p.x / CELL), floori(p.y / CELL))
	var was = _at[n]
	if was != null:
		if was == c:
			return
		(_cells[was] as Array).erase(n)
	_at[n] = c
	if _cells.has(c):
		_cells[c].append(n)
	else:
		_cells[c] = [n]


## The places in the list, in its order, of all that stand within `r` of `p` seen from above, of the wide
## ones, and of some a little farther.
func near(p: Vector3, r: float) -> Array:
	var out: Array = (_cells.get(ANYWHERE, []) as Array).duplicate()
	for x in range(floori((p.x - r) / CELL), floori((p.x + r) / CELL) + 1):
		for y in range(floori((p.y - r) / CELL), floori((p.y + r) / CELL) + 1):
			var here = _cells.get(Vector2i(x, y))
			if here != null:
				out.append_array(here)
	out.sort()
	return out
