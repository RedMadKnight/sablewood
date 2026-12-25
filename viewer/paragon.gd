extends RefCounted
## A hero's paragon boards: the boards attached, the nodes unlocked on them, and the rules that
## spend and give back paragon points. No picture is drawn here (ui_paragon_board.gd does).
##
## What the records say:
##   PlayerClassDefinition.arAvailableParagonBoards   the class's boards. The first is the only one
##       with a start node (every class with boards has it so);
##   ParagonBoardDefinition (group 108)   nWidth (21) and arEntries, nWidth x nWidth places row by
##       row, a node's record or nothing: a node's place on the board is its place in that list;
##   ParagonNodeDefinition (group 106)    eRarityOverride (0 normal, 2 magic, 3 rare, 4 legendary),
##       bHasSocket, bIsGate, hIcon, hIconMask. The start node is the one with nothing to give: no
##       attribute, no power, no socket, not a gate;
##   GlobalData (1360)   nParagonPointsEarnedPerLevel (1), tFormulaParagonRefundCost ("0": free).
## What follows from them (counted over all 80 boards with nodes):
##   - every node of a board is joined to every other by steps up, down, left and right;
##   - a gate stands in the middle of each of a board's four sides (the start board has the upper
##     one alone), so the gates stay in place under a quarter turn and the gate of a board
##     attached beside another stands right next to that one's.
## HYPOTHESIS: a node can be unlocked when one of its four neighbours is. For it: the joining above,
## and the node's template, which has a connector and an arrow for these four sides and no other.
## HYPOTHESIS: two boards are joined through their gates alone ("Gate nodes allow you to attach
## additional paragon boards"), also where other nodes of theirs stand side by side.
## OURS (the game's server decides; no record read gives it):
##   - the start node is held from the start, for no point (paragon.start_free);
##   - every other node, gates too, costs one point (paragon.node_cost);
##   - a board is attached at an unlocked gate, once, at any of the four turns; the most boards
##     at once is paragon.board_limit (the game's text has the place for the number, not the number);
##   - a node is given back while all others stay joined to the start and no board hangs on it;
##   - the paragon level is given by who owns the hero; what a level needs is
##     ParagonExperienceTable's (445538), see earn(); the last level is paragon.level_cap.

const Rules := preload("res://viewer/rules.gd")

signal changed   # a node unlocked or given back, a board attached or taken off, a level gained

const GLOBALS := 1360
const EXPERIENCE := 445538    # ExperienceLevelAlt "ParagonExperienceTable"
const SIDES: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]   # up, right, down, left

# -- the boards (records) ------------------------------------------------------------------------
var class_sno := 0
var boards := {}              # board SNO -> {id, name, width, cells: [node SNO, 0 none], start: place or -1}
var order: Array = []         # the class's boards in the record's order
var nodes := {}               # node SNO -> {id, name, rarity, socket, gate, start, icon}
var points_per_level := 1
var refund_free := true
var width := 0

# -- what the hero holds -------------------------------------------------------------------------
# A place is counted over all boards: a board's slot (0, 0 the start board's) times the width plus
# the place on the turned board.
var attached: Array = []      # [{board, slot: Vector2i, turn: 0..3 quarter turns clockwise}], the start board first
var owned := {}               # place (Vector2i) -> true, in the order unlocked
var _slots := {}              # slot -> its entry of `attached`
var _kept := {}               # a saved part given before the boards were read

## The hero's level and his paragon level (set by who owns the hero).
var level := 1:
	set(v):
		if v != level:
			level = v
			changed.emit()
var paragon_level := 0:
	set(v):
		if v != paragon_level:
			paragon_level = v
			changed.emit()


# -- reading ---------------------------------------------------------------------------------------

## The boards of a class with their nodes, for set_boards(). Reads records: call it on the worker.
## {} when the class has none.
static func read_class(storage, cls: int) -> Dictionary:
	if storage == null or cls <= 0:
		return {}
	var c = JSON.parse_string(storage.record_json(cls))
	if not (c is Dictionary) or not (c.get("arAvailableParagonBoards") is Array):
		return {}
	var out := {"class": cls, "boards": {}, "order": [], "nodes": {}, "points_per_level": 1, "refund": "0"}
	for ref in c.arAvailableParagonBoards:
		var id := _sno(ref)
		if id <= 0 or out.boards.has(id):
			continue
		var r = JSON.parse_string(storage.record_json(id))
		if not (r is Dictionary) or not (r.get("arEntries") is Array):
			continue
		var side := int(r.get("nWidth", 0))
		if side <= 0 or (r.arEntries as Array).size() != side * side:
			continue
		var cells := PackedInt32Array()
		var start := -1
		for e in r.arEntries:
			var n := _sno(e)
			if n > 0 and not out.nodes.has(n):
				out.nodes[n] = _read_node(storage, n)
			if n > 0 and bool(out.nodes[n].start):
				start = cells.size()
			cells.append(maxi(n, 0))
		out.boards[id] = {"id": id, "name": String(storage.text(id, "Name")), "width": side, "cells": cells, "start": start,
			"icon": int(r.get("legendaryNodeIcon", 0))}
		out.order.append(id)
	if (out.order as Array).is_empty():
		return {}
	var g = JSON.parse_string(storage.record_json(GLOBALS))
	var content = g.get("ptContent") if g is Dictionary else null
	if content is Array and not content.is_empty() and content[0] is Dictionary:
		out.points_per_level = int(content[0].get("nParagonPointsEarnedPerLevel", 1))
		var f = content[0].get("tFormulaParagonRefundCost")
		if f is Dictionary:
			out.refund = String(f.get("formula", "0"))
	return out


static func _read_node(storage, id: int) -> Dictionary:
	var r = JSON.parse_string(storage.record_json(id))
	var out := {"id": id, "name": String(storage.text(id, "Name")), "rarity": 0, "socket": false, "gate": false, "start": false, "icon": 0}
	if not (r is Dictionary):
		return out
	out.rarity = int(r.get("eRarityOverride", 0))
	out.socket = int(r.get("bHasSocket", 0)) != 0
	out.gate = int(r.get("bIsGate", 0)) != 0
	out.icon = int(r.get("hIconMask", 0)) if int(r.get("hIconMask", 0)) != 0 else int(r.get("hIcon", 0))
	var gives: bool = r.get("ptAttributes") is Array and not (r.ptAttributes as Array).is_empty()
	var power := _sno(r.get("snoPassivePower"))
	out.start = not gives and power <= 0 and not out.socket and not out.gate
	# a legendary node is named and told by its power (string list Power_<name>)
	out["desc"] = String(storage.text(power, "desc")) if power > 0 else ""
	if power > 0 and String(out.name) == "":
		out.name = String(storage.text(power, "name"))
	return out


# -- the paragon levels ----------------------------------------------------------------------------

## What each paragon level needs for the next one: ParagonExperienceTable ptData[0].tEntries[level]
## .nDeltaXP. HYPOTHESIS: the row's number is the level held (the table has 1001 rows, 0 to 1000,
## and paragon starts at 0; the first two rows are the same, 600000). Reads a record.
static func read_experience(storage) -> PackedInt64Array:
	var out := PackedInt64Array()
	var t = JSON.parse_string(storage.record_json(EXPERIENCE)) if storage != null else null
	if t is Dictionary and t.get("ptData") is Array and not (t.ptData as Array).is_empty():
		for r in t.ptData[0].get("tEntries", []):
			out.append(int(r.get("nDeltaXP", 0)) if r is Dictionary else 0)
	return out


## The last paragon level. OURS: no record read names it (the table goes on to 1000).
static func level_cap(table: PackedInt64Array) -> int:
	return mini(Rules.whole("paragon.level_cap", 300), table.size())


## What the level held needs for the next one, 0 at the last.
static func needed(at_level: int, table: PackedInt64Array) -> int:
	return table[at_level] if at_level >= 0 and at_level < level_cap(table) else 0


## Experience earned with paragon open: [level, experience towards the next one] after it. Nothing
## is counted past the last level.
static func earn(at_level: int, have: int, amount: int, table: PackedInt64Array) -> Array:
	have += maxi(amount, 0)
	while needed(at_level, table) > 0 and have >= needed(at_level, table):
		have -= needed(at_level, table)
		at_level += 1
	return [at_level, have if needed(at_level, table) > 0 else 0]


static func _sno(v) -> int:
	if v is Dictionary:
		return int(v.get("sno", -1))
	return int(v) if v is int or v is float else -1


## Takes what read_class() read, and the saved part when one came before it.
func set_boards(data: Dictionary) -> void:
	if data.is_empty():
		return
	class_sno = int(data["class"])
	boards = data.boards
	order = data.order
	nodes = data.nodes
	points_per_level = int(data.points_per_level)
	refund_free = String(data.refund).strip_edges() in ["", "0"]
	_reset()
	if not _kept.is_empty():
		var part := _kept
		_kept = {}
		from_save(part)
		return
	changed.emit()


func ready() -> bool:
	return not attached.is_empty()


# The start board alone, with its start node.
func _reset() -> void:
	attached = []
	_slots = {}
	owned = {}
	for id in order:
		if int(boards[id].start) >= 0:
			width = int(boards[id].width)
			_put_board(int(id), Vector2i.ZERO, 0)
			break
	if ready() and Rules.flag("paragon.start_free", true):
		owned[start_place()] = true


func _put_board(id: int, slot: Vector2i, turn: int) -> void:
	var e := {"board": id, "slot": slot, "turn": posmod(turn, 4)}
	attached.append(e)
	_slots[slot] = e


# -- places ----------------------------------------------------------------------------------------

## A place of a board after `turn` quarter turns clockwise.
static func turned(p: Vector2i, turn: int, side: int) -> Vector2i:
	for i in posmod(turn, 4):
		p = Vector2i(side - 1 - p.y, p.x)
	return p


func slot_of(place: Vector2i) -> Vector2i:
	return Vector2i(floori(float(place.x) / width), floori(float(place.y) / width))


## Where the start node lies.
func start_place() -> Vector2i:
	if not ready():
		return Vector2i.ZERO
	var at := int(boards[attached[0].board].start)
	return Vector2i(at % width, floori(float(at) / width))


## The place of a board's own cell (its index in the record), as the board is attached.
func place_of(entry: Dictionary, cell: int) -> Vector2i:
	return (entry.slot as Vector2i) * width + turned(Vector2i(cell % width, floori(float(cell) / width)), int(entry.turn), width)


# The board and its own cell at a place: [entry, cell], [] off the boards.
func _cell_at(place: Vector2i) -> Array:
	if width <= 0:
		return []
	var slot := slot_of(place)
	if not _slots.has(slot):
		return []
	var e: Dictionary = _slots[slot]
	var p := turned(place - slot * width, 4 - int(e.turn), width)
	return [e, p.y * width + p.x]


## The node at a place, {} when none is there.
func node_at(place: Vector2i) -> Dictionary:
	var c := _cell_at(place)
	if c.is_empty():
		return {}
	return nodes.get(int(boards[c[0].board].cells[c[1]]), {})


## The places joined to a place: its neighbours on the four sides that hold a node; over a
## board's edge only from gate to gate.
func joined(place: Vector2i) -> Array:
	var out: Array = []
	var own := node_at(place)
	if own.is_empty():
		return out
	for d in SIDES:
		var q: Vector2i = place + d
		var n := node_at(q)
		if n.is_empty() or (slot_of(q) != slot_of(place) and not (bool(own.gate) and bool(n.gate))):
			continue
		out.append(q)
	return out


# -- points ----------------------------------------------------------------------------------------

func is_open() -> bool:
	return level >= Rules.whole("panel.paragon_level", 70)


func points_total() -> int:
	return paragon_level * points_per_level + Rules.whole("paragon.points_bonus", 0)


func points_spent() -> int:
	var free := 1 if owned.has(start_place()) and Rules.flag("paragon.start_free", true) else 0
	return (owned.size() - free) * Rules.whole("paragon.node_cost", 1)


func points_left() -> int:
	return points_total() - points_spent()


# -- nodes -----------------------------------------------------------------------------------------

## Why the node at a place cannot be unlocked, "" when it can: "boards" (not read), "level" (the
## hero's level), "none" (no node there), "owned", "link" (no unlocked node beside it), "points".
func can_buy(place: Vector2i) -> String:
	if not ready():
		return "boards"
	if not is_open():
		return "level"
	if node_at(place).is_empty():
		return "none"
	if owned.has(place):
		return "owned"
	var beside := place == start_place()
	for q in joined(place):
		beside = beside or owned.has(q)
	if not beside:
		return "link"
	if points_left() < Rules.whole("paragon.node_cost", 1):
		return "points"
	return ""


func buy(place: Vector2i) -> bool:
	if can_buy(place) != "":
		return false
	owned[place] = true
	changed.emit()
	return true


# The unlocked places joined to the start node through unlocked ones, `without` taken as locked.
func _reached(without: Vector2i) -> Dictionary:
	var from := start_place()
	var seen := {}
	if not owned.has(from) or from == without:
		return seen
	seen[from] = true
	var todo: Array = [from]
	while not todo.is_empty():
		for q in joined(todo.pop_back()):
			if q != without and owned.has(q) and not seen.has(q):
				seen[q] = true
				todo.append(q)
	return seen


## Why a node cannot be given back, "" when it can: "none" (not unlocked), "start", "price" (the
## record's refund formula is not 0), "board" (a board hangs on this gate), "link" (it joins
## others to the start).
func can_refund(place: Vector2i) -> String:
	if not owned.has(place):
		return "none"
	if place == start_place() and Rules.flag("paragon.start_free", true):
		return "start"
	if not refund_free:
		return "price"
	if bool(node_at(place).get("gate", false)):
		for e in attached.slice(1):
			if not _holds(e, place):
				return "board"
	if _reached(place).size() != owned.size() - 1:
		return "link"
	return ""


# Whether a board still stands beside an unlocked gate of another board, `without` taken as locked.
func _holds(entry: Dictionary, without := Vector2i(1 << 20, 0)) -> bool:
	for d in SIDES:
		var outside := gate_place(entry.slot + d, -d)
		if outside != without and owned.has(outside) and bool(node_at(outside).get("gate", false)):
			return true
	return false


func refund(place: Vector2i) -> bool:
	if can_refund(place) != "":
		return false
	owned.erase(place)
	changed.emit()
	return true


## Gives every point back and takes every board but the first off.
func refund_all() -> void:
	if not ready() or not refund_free:
		return
	_reset()
	changed.emit()


# -- boards ----------------------------------------------------------------------------------------

## The middle of a slot's side: where a board there has its gate.
func gate_place(slot: Vector2i, side: Vector2i) -> Vector2i:
	var half := floori(width / 2.0)
	return slot * width + Vector2i(half, half) + side * half


## Why a board cannot be attached at a gate's place, "" when it can: "boards", "gate" (no unlocked
## gate there), "taken" (a board stands behind it), "board" (not the class's, the start board, or
## one of another width), "twice" (attached already), "limit".
func can_attach(board: int, gate: Vector2i) -> String:
	if not ready():
		return "boards"
	if not owned.has(gate) or not bool(node_at(gate).get("gate", false)):
		return "gate"
	var slot := _slot_behind(gate)
	if slot == slot_of(gate):
		return "gate"
	if _slots.has(slot):
		return "taken"
	if not boards.has(board) or int(boards[board].start) >= 0 or int(boards[board].width) != width:
		return "board"
	for e in attached:
		if int(e.board) == board:
			return "twice"
	if attached.size() >= Rules.whole("paragon.board_limit", 5):
		return "limit"
	return ""


## Whether a place is an unlocked gate with no board behind it.
func free_gate(place: Vector2i) -> bool:
	return owned.has(place) and bool(node_at(place).get("gate", false)) and slot_behind(place) != slot_of(place) and not _slots.has(slot_behind(place))


## The boards that can still be attached, in the record's order.
func choices() -> Array:
	var had := {}
	for e in attached:
		had[int(e.board)] = true
	return order.filter(func(id): return not had.has(int(id)) and int(boards[id].start) < 0 and int(boards[id].width) == width)


## The slot on the other side of a gate, the gate's own when it stands on no side.
func slot_behind(gate: Vector2i) -> Vector2i:
	return _slot_behind(gate)


# The slot on the other side of a gate, the gate's own when it stands on no side.
func _slot_behind(gate: Vector2i) -> Vector2i:
	var slot := slot_of(gate)
	for d in SIDES:
		if gate_place(slot, d) == gate:
			return slot + d
	return slot


## Attaches a board at an unlocked gate, `turn` quarter turns clockwise.
func attach(board: int, gate: Vector2i, turn := 0) -> bool:
	if can_attach(board, gate) != "":
		return false
	_put_board(board, _slot_behind(gate), turn)
	changed.emit()
	return true


## Takes a board off: one with no node unlocked, not the start board.
func detach(slot: Vector2i) -> bool:
	if slot == Vector2i.ZERO or not _slots.has(slot):
		return false
	for p in owned:
		if slot_of(p) == slot:
			return false
	attached.erase(_slots[slot])
	_slots.erase(slot)
	changed.emit()
	return true


# -- the save's part -------------------------------------------------------------------------------

## {boards: [{board, x, y, turn}], nodes: [{board, cell}]}: records by number, a node by its place
## in its board's own list.
func to_save() -> Dictionary:
	if not ready():
		return _kept
	var b: Array = []
	for e in attached:
		b.append({"board": int(e.board), "x": e.slot.x, "y": e.slot.y, "turn": int(e.turn)})
	var n: Array = []
	for p in owned:
		var c := _cell_at(p)
		n.append({"board": int(c[0].board), "cell": int(c[1])})
	return {"boards": b, "nodes": n}


## Takes the part. What the boards read do not have, and nodes not joined to the start, are dropped.
func from_save(d: Dictionary) -> void:
	if not ready():
		_kept = d.duplicate(true)
		return
	_reset()
	var by_board := {int(attached[0].board): attached[0]}
	for e in d.get("boards") if d.get("boards") is Array else []:
		if not (e is Dictionary):
			continue
		var id := int(e.get("board", 0))
		var slot := Vector2i(int(e.get("x", 0)), int(e.get("y", 0)))
		if by_board.has(id) or _slots.has(slot) or not boards.has(id) or int(boards[id].width) != width or int(boards[id].start) >= 0:
			continue
		_put_board(id, slot, int(e.get("turn", 0)))
		by_board[id] = attached[-1]
	for e in d.get("nodes") if d.get("nodes") is Array else []:
		if not (e is Dictionary) or not by_board.has(int(e.get("board", 0))):
			continue
		var cell := int(e.get("cell", -1))
		if cell < 0 or cell >= width * width:
			continue
		var p := place_of(by_board[int(e.board)], cell)
		if not node_at(p).is_empty():
			owned[p] = true
	var reached := _reached(Vector2i(1 << 20, 0))
	for p in owned.keys():
		if not reached.has(p):
			owned.erase(p)
	# a board hanging on no unlocked gate goes, with those that hung on it alone
	var dropped := true
	while dropped:
		dropped = false
		for e in attached.slice(1):
			if not _holds(e):
				attached.erase(e)
				_slots.erase(e.slot)
				dropped = true
	changed.emit()
