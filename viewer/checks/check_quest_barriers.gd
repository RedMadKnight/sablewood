extends SceneTree
## Check of docs/11 QD4q (quest_barriers.gd, core scene.cpp W3p) on the vines round Clocheen, quests 535877 and 526162: which
## barriers go when, that they shut the walk grid till then and that the way is open afterwards, after a save too.
##   godot --headless --path . --script res://viewer/checks/check_quest_barriers.gd -- <game folder> <definitions.json>
const QUEST := 535877
const LAYER := 752705
const WORLD := 69068
const SUBZONE := 486700        # Scos_Hills
const PARTS := 12
var passed := 0
var failed := 0
var ended := 0
var Barriers
var Prologue
var st
var near := []
var layers := PackedInt32Array()
var barriers := {}
var sets := {}


class Runner extends Node:
	var markers := {}
	var target := Vector3.INF
	var target_world := -1
	var world := WORLD
	var quest_id := QUEST
	var current := 180
	var phases := {}


class View extends Node:
	var hero := Node3D.new()
	var _grid_blockers := false
	var _grid_making := false
	var _grid_job := false
	var _grid_stale := false


class Play extends Node:
	var view := View.new()
	var runner := Runner.new()
	var _changing := false
	var lifted := {}
	var went := []
	func lift(keys: Array) -> void:
		went.append(keys)
		for k in keys:
			(lifted.get_or_add(int(String(k).get_slice(":", 0)), []) as Array).append(int(String(k).get_slice(":", 1)))


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	if ok:
		passed += 1
	else:
		failed += 1


func _init() -> void:
	await process_frame
	Barriers = load("res://viewer/quest_barriers.gd")
	Prologue = load("res://viewer/prologue.gd")
	st = ClassDB.instantiate("SwStorage")
	var args := OS.get_cmdline_user_args()
	st.open(args[0])
	st.load_definitions(args[1])
	_names()
	_ground()
	_phases()
	await _live()
	_saved()
	_airidah()
	_memory()
	_roots()
	_boss_door()
	_hut()
	await _map_gives_way()
	_goal_in_the_dark()
	print("check: %d passed, %d failed, %d of %d parts ended" % [passed, failed, ended, PARTS])
	quit(1 if failed > 0 or ended != PARTS else 0)


# Lorath's hut (1478531 phase 16, docs/09 W3q): the 6 m body within it holds the goal, the one in the doorway does not; without
# the two the hero gets in.
func _hut() -> void:
	const FIGHT := 2102962
	var goal := Vector3(-1165.94, 134.6, 91.1)
	var out := Vector3(-1168, 143, 90.6)
	var of := {}      # (known once the layer was laid)
	var chunks: Array = st.world_layout(WORLD).get("chunks", []).filter(func(c): return Rect2(c.position.x, c.position.y, 96, 96).grow(3).has_point(Vector2(-1167, 135)))
	var ways := []
	for gone: Dictionary in [{}, {FIGHT: [11]}, {FIGHT: [10, 11]}]:
		var d := _progress(-1, gone)
		d[1478531] = [2, 16]
		d[1473705] = [1, -1]      # its chain is under way: the layer stands by that
		st.set_quest_progress(d)
		st.nav_build(chunks, PackedInt32Array([FIGHT]))
		if ways.is_empty():
			of = Barriers.barriers_of({"tMarkerSet": Barriers._bodies(Barriers.marks_of(JSON.parse_string(st.record_json(FIGHT))), st)}, FIGHT, st)
		var way: PackedVector3Array = st.nav_search(out, goal, 1.0, true).path
		ways.append(not way.is_empty() and way[-1].distance_to(goal) < 2.0)
	_say(of.props.size() == 2 and Barriers.holding(of.props, goal) == [11] and Barriers.holding(of.props, out).is_empty(), "the body in the hut holds the goal: %s" % [of.props.keys()])
	_say(ways[0] == false and ways[2] == true, "the way into the hut with both, without the big one, without either: %s" % [ways])
	ended += 1


# The hall of Duriel (999342 phase 22, docs/09 W6v2): bars baked into the scene shut the corridor to it, and the records know a
# boss's door behind them.
func _boss_door() -> void:
	const HALL := 792353
	var trigger := Vector3(169, -534, 20)
	var duriel := Vector3(139.3, -525.4, 19.3)
	var rec = JSON.parse_string(st.record_json(HALL))
	var of: Dictionary = Barriers.boss_doors_of(rec)
	_say(of.keys() == [2, 1141] and int(of[2].start) == 19 and int(of[1141].start) == 1142, "the hall's two doors and the starts within: %s" % [of])
	_say(Barriers.boss_doors_of({"tMarkerSet": Barriers.marks_of(rec)}) == of, "what is kept of a set's record tells them as well")
	var chunks: Array = st.world_layout(WORLD).get("chunks", []).filter(func(c): return Rect2(c.position.x, c.position.y, 96, 96).grow(40).has_point(Vector2(150, -527)))
	var doors := {}
	for id in of:
		for m in rec.tMarkerSet:
			if int(m.nID) == int(of[id].start):
				doors["%d:%d" % [HALL, id]] = {"at": Vector3(m.transform.wp[0], m.transform.wp[1], m.transform.wp[2]), "far": of[id].far}
	st.set_quest_progress({999342: [2, 22]})
	st.nav_build(chunks, PackedInt32Array([HALL]))
	var from = st.nav_stand(trigger, 6)
	var way := func(a, b) -> Dictionary: return st.nav_search(a, b, 3.0, true)
	_say(from != null and (way.call(from, duriel).path as PackedVector3Array).is_empty(), "no way from the trigger to him while the door is shut")
	var key: String = Barriers.door_in(st, from, duriel, doors, 3.0, 8.0)
	_say(key == "%d:2" % HALL, "the door that lets him in: %s" % key)
	_say(Barriers.door_in(st, from, from + Vector3(1, 0, 0), doors, 3.0, 8.0) == "", "none is opened for a goal he walks to")
	var out: String = Barriers.door_in(st, duriel, from, doors, 3.0, 8.0)
	_say(out == "%d:2" % HALL, "the door that lets him out again: %s" % out)
	st.set_quest_progress({999342: [2, 22], HALL: [0, -1, {2: 1}]})
	_say(st.nav_stale(), "the walk grid is to be laid anew")
	st.nav_build(chunks, PackedInt32Array([HALL]))
	var got: Dictionary = way.call(from, duriel)
	var over: Array = got.get("crossings", [])
	_say(not got.path.is_empty() and over.size() == 1 and int(over[0].kind) == 8, "the way leads through it: %s" % [over.map(func(c): return [c.from, c.to])])
	_say(st.nav_links().size() == 2 and st.nav_links().all(func(l): return int(l.kind) in [8, 9]), "the other door stays shut")
	var back: Dictionary = way.call(duriel, from)
	_say(not back.path.is_empty() and (back.crossings as Array).size() == 1 and int(back.crossings[0].kind) == 9, "and out of the hall by the same door")
	# 762025:15, a trigger of 18 m whose middle the minimap leaves out: with a goal nobody can stand at, the place nearest to it
	var void_goal := Vector3(400, 400, 0)
	_say(Barriers.floor_by(st, from) == from and Barriers.floor_by(st, void_goal) == void_goal, "a goal with a floor is left as it is, and one far from any")
	var edge = null
	for dx in range(1, 120):
		var p: Vector3 = from + Vector3(0, -0.5 * dx, 0)
		if st.nav_floor(p, 6) == null:
			edge = p
			break
	_say(edge != null and Barriers.floor_by(st, edge) != edge and st.nav_floor(Barriers.floor_by(st, edge)) != null, "beside the ground: the nearest place to stand, %s" % [edge])
	ended += 1


func _names() -> void:
	var rec := {"arQuestPhases": [{"tMarkerHandle": {"snoMarkerSet": {"sno": 5}, "nID": 7}}, {"snoActor": {"sno": 9}}]}
	_say(Barriers.names(rec, 5, 7, 1) and Barriers.names(rec, 6, 1, 9) and not Barriers.names(rec, 5, 8, 1), "a barrier the quest names, by its marker or its actor, is told from others")
	ended += 1


func _progress(phase: int, lifted := {}) -> Dictionary:
	var d := {QUEST: [2, phase], 523697: [3, -1], 525526: [3, -1], 521677: [3, -1], 521681: [3, -1]}
	for ms in lifted:
		var had := {}
		for id in lifted[ms]:
			had[id] = 1
		d[ms] = [0, -1, had]
	return d


# The grid round Clocheen, cut by the scenes' minimap masks as scenes.gd _walk_masks cuts it.
func _ground() -> void:
	for w in JSON.parse_string(st.record_json(SUBZONE)).arWorldMarkerSets:
		if int(w.snoWorld.sno) == WORLD:
			layers.append(int(w.snoMarkerSet.sno))
	var masks := {}
	for e in st.toc_entries(44):
		if String(e.name).begins_with("mmap_"):
			masks[String(e.name).trim_prefix("mmap_")] = int(e.id)
	for c in st.world_layout(WORLD).get("chunks", []):
		if Rect2(c.position.x, c.position.y, 96, 96).grow(110).has_point(Vector2(-2040, -870)):
			near.append(c)
	for c in near:
		var layout: Dictionary = st.scene_layout(int(c.scene))
		var d: Dictionary = st.texture_image(int(masks[String(layout.name)]), 0) if masks.has(String(layout.name)) else {}
		if d.is_empty():
			continue
		var m := PackedByteArray()
		m.resize(int(d.width) * int(d.height))
		for i in m.size():
			m[i] = d.rgba[i * 4]
		c.merge({"mask": m, "mask_w": int(d.width), "mask_h": int(d.height), "mask_size": float(layout.get("grid", 96.0)),
			"mask_size_y": float(layout.get("grid", 96.0)), "mask_open": 77, "tile": false}, true)
	load("res://viewer/world_gates.gd").join_masks(near, 4.0)
	st.set_quest_progress(_progress(129))
	st.nav_build(near, layers)
	var rec = JSON.parse_string(st.record_json(LAYER))
	sets[LAYER] = Barriers.barriers_of(rec, LAYER, st)
	for id in sets[LAYER].doors:
		for m in rec.tMarkerSet:
			if int(m.nID) == id:
				barriers["%d:%d" % [LAYER, id]] = Vector3(m.transform.wp[0], m.transform.wp[1], m.transform.wp[2])
	_say(barriers.size() == 13, "the layer has its 13 barriers: %d" % barriers.size())
	var by_arlo: Array = sets[LAYER].openers.get(49, []).duplicate()
	by_arlo.sort()
	_say(by_arlo == [75, 76, 77, 81, 82, 83] and sets[LAYER].openers.size() == 1, "Arlo is linked to the six of Clocheen: %s" % [sets[LAYER].openers])
	var q = JSON.parse_string(st.record_json(QUEST)).arQuestPhases
	var over: Array = q.filter(func(p): return Barriers.waited_for(p, LAYER, 49)).map(func(p): return int(p.dwUID))
	_say(over == [150], "the phase that waits for him and leads on: %s" % [over])
	ended += 1


func _between(from: Vector3, to: Vector3, but := []) -> Array:
	var stand := {}
	for k in barriers:
		if not (k in but):
			stand[k] = barriers[k]
	var key: String = Barriers.between(st, from, to, stand, 3.0, 8.0)
	return Barriers.together(key, stand, sets, 6.0) if key != "" else []


# Where the hero stands as a phase begins and where it sends him (the marker its callback names).
const IN := Vector3(-2009.6, -843.4, 29.6)         # the village, 752705:123
const NORTH := Vector3(-1990.8, -818.0, 27.6)      # its way in from the north
const WAYS := [
	[129, NORTH, Vector3(-1990.85, -821.22, 27.6), "into Clocheen"],
	[137, NORTH, Vector3(-2004.05, -840.04, 30.5), "to the hut"],
	[142, IN, Vector3(-2004.63, -840.28, 29.6), "to the remains in the hut"],
	[150, IN, Vector3(-2014.95, -846.73, 28.6), "to Arlo behind the grating"]]
const HUNTED := [Vector3(-2000.85, -930.25, 30.75), Vector3(-2099.71, -853.6, 27.57)]   # 753162:81 and :101


func _phases() -> void:
	for w in WAYS:
		st.set_quest_progress(_progress(w[0]))
		if st.nav_stale():
			st.nav_build(near, layers)
		var keys := _between(w[1], w[2])
		_say(keys.is_empty(), "phase %d, %s: no barrier goes %s" % [w[0], w[3], keys])
	st.set_quest_progress(_progress(153))
	if st.nav_stale():
		st.nav_build(near, layers)
	for to: Vector3 in HUNTED:
		var keys := _between(IN, to)
		_say(keys.size() == 6, "phase 153, from Clocheen to the remains at %s: Arlo's six go %s" % [to, keys])
	# a hero who is out already (or was, before the barriers went by this rule) comes back to Arlo
	st.set_quest_progress(_progress(180))
	if st.nav_stale():
		st.nav_build(near, layers)
	var back := _between(HUNTED[0], Vector3(-2014.95, -846.73, 28.6))
	_say(back.size() == 6, "phase 180, from the remains back to Arlo: his six go %s" % [back])
	ended += 1
	_open_with = back


# The rule itself as it runs in play: the hero comes back in phase 180 and stands before the steps.
func _live() -> void:
	var game = root.get_node("Game")
	var had = game.storage
	game.storage = st
	var play := Play.new()
	var view := play.view
	view.hero.position = Vector3(-2012.3, -850.1, 30.5) + Vector3(-1, -4, -1)
	var stand = st.nav_stand(view.hero.position, 8)
	view.hero.position = stand if stand != null else view.hero.position
	var rec = JSON.parse_string(st.record_json(LAYER))
	for m in rec.tMarkerSet:
		play.runner.markers["%d:%d" % [LAYER, int(m.nID)]] = {"sno": int(m.snoname.sno) if m.snoname is Dictionary else -1, "position": Vector3(m.transform.wp[0], m.transform.wp[1], m.transform.wp[2])}
	for q in JSON.parse_string(st.record_json(QUEST)).arQuestPhases:
		play.runner.phases[int(q.dwUID)] = q
	var node = Barriers.new()
	node.play = play
	root.add_child(node)
	view._grid_making = true
	play.runner.target = Vector3(-2014.95, -846.73, 28.6)
	await create_timer(5.0).timeout
	_say(play.went.is_empty(), "nothing goes while the walk grid is being made")
	view._grid_making = false
	for i in 40:
		await create_timer(0.5).timeout
		if not play.went.is_empty():
			break
	_say(play.went.size() == 1 and play.went[0].size() == 6, "the barriers before Arlo go: %s" % [play.went])
	# the talk with him over: what he is linked to goes at once, wherever the goal lies
	play.lifted.clear()
	play.went.clear()
	play.runner.target = Vector3.INF
	play.runner.current = 150
	await _looked(node, 150)
	_say(play.went.is_empty(), "nothing goes as phase 150 begins")
	play.runner.current = 153
	await _looked(node, 153)
	_say(play.went.size() == 1 and play.went[0].size() == 6, "his talk over, his six go: %s" % [play.went])
	node.fell(LAYER, 88)
	node.fell(LAYER, 49)
	await create_timer(2.0).timeout
	_say(play.went.size() == 2 and play.went[1] == ["752705:88"], "broken roots go for good, no other thing does: %s" % [play.went.slice(1)])
	# the worker is taken all through the talk's phase: its end is not missed
	play.lifted.clear()
	play.went.clear()
	node._wait = 1.0
	play.runner.current = 150
	await process_frame
	await process_frame
	play.runner.current = 153
	await _looked(node, 153)
	_say(play.went.size() == 1 and play.went[0].size() == 6, "a phase that was never looked at opens them too: %s" % [play.went])
	node.free()
	view.hero.free()
	view.free()
	play.runner.free()
	play.free()
	game.storage = had
	ended += 1


# Till the barriers were looked at in that phase (at most 40 s: a look before may still be under way on a busy computer).
func _looked(node, phase: int) -> void:
	for i in 80:
		await create_timer(0.5).timeout
		if node._phase.size() == 2 and node._phase[1] == phase and node._over.is_empty():
			return


var _open_with := []


# The barriers lifted, as prologue.gd lift and its save tell the progress.
func _saved() -> void:
	var lifted := {LAYER: _open_with.map(func(k): return int(String(k).get_slice(":", 1)))}
	var kept: Dictionary = Prologue.lifted_from(JSON.parse_string(JSON.stringify(lifted)))
	_say(kept == lifted and Prologue.lifted_from(null).is_empty(), "a save keeps those that went")
	st.set_quest_progress(_progress(180, kept))
	_say(st.nav_stale(), "the walk grid is to be made again")
	st.nav_build(near, layers)
	_say(not (st.nav_search(HUNTED[0], IN, 1.5, false).path as PackedVector3Array).is_empty(), "the way leads from the remains into Clocheen")
	_say(not (st.nav_search(Vector3(-2012.3, -850.1, 30.5), Vector3(-2007, -846, 29.7), 1.5, false).path as PackedVector3Array).is_empty(), "the steps by Arlo are open")
	_say(_between(HUNTED[0], IN, _open_with).is_empty() and _between(IN, HUNTED[1], _open_with).is_empty(), "no other barrier goes then")
	# what is drawn: the props, the twin and the fog of those that went hang on the same condition
	var l: Dictionary = st.marker_sets_layout(PackedInt32Array([LAYER]))
	var there := {}
	for i in l.instance_actors.size():
		var a: int = l.instance_actors[i]
		if a == 789772 or a == 789774 or a == 753235 or String(st.sno_info(a).get("name", "") if a > 0 else "").begins_with("Scos_Ruins_Gnarled"):
			var c: int = l.instance_conditions[i]
			there[a] = there.get(a, Vector2i.ZERO) + (Vector2i(1, 0) if st.condition_holds(c) else Vector2i(0, 1))
	print("check: things of the barriers, there and gone: ", there)
	_say(not there.is_empty() and there.values().all(func(n): return n.x > 0) and there[789772].y == 6 and there[789774] == Vector2i(6, 0), "the six went, the roots at their places stand")
	ended += 1


# The way to Airidah (526162): the barrier 533376:398, linked to its own fog; nobody is linked to it.
const PERUN := 533376
const FROM := Vector3(-2128, -903, 33)
const AIRIDAH := Vector3(-2164.4, -946.2, 50.8)

func _state(phase: int, lifted := {}) -> Dictionary:
	var d := _progress(-1, lifted)
	d[QUEST] = [3, -1]
	d[526162] = [2, phase]
	return d


func _airidah() -> void:
	st.set_quest_progress(_state(82))
	st.nav_build(near, layers)
	var rec = JSON.parse_string(st.record_json(PERUN))
	sets[PERUN] = Barriers.barriers_of(rec, PERUN, st)
	barriers.clear()
	for m in rec.tMarkerSet:
		if sets[PERUN].doors.has(int(m.nID)):
			barriers["%d:%d" % [PERUN, int(m.nID)]] = Vector3(m.transform.wp[0], m.transform.wp[1], m.transform.wp[2])
	_say(sets[PERUN].openers.is_empty() and sets[PERUN].doors[398] == sets[PERUN].doors[458], "nobody opens it, its second half goes with it")
	_say(_between(FROM, Vector3(-2106.9, -901.3, 33)).is_empty(), "526162 phase 82, to the enemies before it: no barrier goes")
	_say((st.nav_search(FROM, AIRIDAH, 3.0, true).path as PackedVector3Array).is_empty(), "it shuts the way to Airidah")
	var body: Vector3 = barriers["533376:398"]
	_say(st.nav_search(FROM, body, 0.6, false).path.is_empty(), "its own body is a wall of the grid")
	for phase in [85, 88]:
		st.set_quest_progress(_state(phase))
		if st.nav_stale():
			st.nav_build(near, layers)
		var keys := _between(FROM, AIRIDAH)
		_say(keys == ["533376:398", "533376:458"], "phase %d, to Airidah: it goes %s" % [phase, keys])
	st.set_quest_progress(_state(85, {PERUN: [398, 458]}))
	_say(st.nav_stale(), "the walk grid is to be made again")
	st.nav_build(near, layers)
	_say(not (st.nav_search(FROM, AIRIDAH, 3.0, true).path as PackedVector3Array).is_empty(), "the way to Airidah is open")
	ended += 1


# What stands and what is gone, with the barrier lifted and then with its roots broken.
func _roots() -> void:
	for lifted: Array in [[398, 458], [398, 458, 434]]:
		st.set_quest_progress(_state(85, {PERUN: lifted}))
		var l: Dictionary = st.marker_sets_layout(PackedInt32Array([PERUN]))
		var xf: PackedFloat32Array = l.transforms
		var w: int = xf.size() / l.instance_actors.size()
		var n := {"fog": 0, "roots": 0, "props": 0}
		for i in l.instance_actors.size():
			var a: int = l.instance_actors[i]
			var c: int = l.instance_conditions[i]
			if Vector3(xf[i * w], xf[i * w + 1], xf[i * w + 2]).distance_to(barriers["533376:398"]) > 1.45 or (c > 0 and not st.condition_holds(c)):
				continue
			if a == 789772:
				n.fog += 1
			elif a == 789774:
				n.roots += 1
			elif a > 0 and String(st.sno_info(a).get("name", "")).begins_with("Scos_Ruins_Gnarled"):
				n.props += 1
		print("check: at the barrier with %s gone: %s" % [lifted, n])
		var broken := lifted.size() > 2
		_say(n.fog == 0 and n.roots == (0 if broken else 1) and (n.props == 0 if broken else n.props > 0), "the roots with their props %s" % ("are gone once broken" if broken else "stand in the barrier's place"))
	ended += 1


# A goal that lies in the dark itself: Travincal's court (1478574 phase 136), dark on the map as a whole.
func _goal_in_the_dark() -> void:
	var game = root.get_node("Game")
	var had = game.storage
	game.storage = st
	st.set_quest_progress({1478574: [1, 136]})
	var goal := Vector3(1021.2, -178.7, 20.1)
	var foe := Vector3(1017.6, -184.4, 20.0)
	var r := Rect2(1021, -190, 100, 40).grow(50.0)
	var chunks: Array = st.world_layout(WORLD).chunks.filter(func(c): return Rect2(c.position.x, c.position.y, 96, 96).intersects(r)).map(func(c): return c.merged({"by_grid": true}))
	var view = load("res://viewer/scenes.gd").new()
	view._walk_masks(chunks, chunks.map(func(c):
		var l: Dictionary = st.scene_layout(int(c.scene))
		return {"name": l.get("name", ""), "tile": l.get("tile"), "grid": l.get("grid", 96.0), "chunk": c}))
	view.free()
	st.nav_build(chunks)
	var from = st.nav_stand(Vector3(1078.8, -178, 13), 12)
	var dark: PackedVector3Array = Barriers.dark_between(st, from, goal, 3.0, 16.0)
	_say(dark.size() * Barriers.COLUMN > 16.0 and Barriers.in_dark(dark, goal), "a goal in the dark may lie farther in: %.1f m" % (dark.size() * Barriers.COLUMN))
	var node = Barriers.new()
	var play := Play.new()
	node.play = play
	node._yield(dark, goal)
	st.nav_begin([])
	st.nav_step(0.0)
	st.nav_swap()
	_say(not (st.nav_search(from, goal, 3.0, true).path as PackedVector3Array).is_empty(), "the way there is open")
	_say(not (st.nav_search(from, foe, 1.0, true).path as PackedVector3Array).is_empty(), "and the ground round it, for those who fight there")
	game.storage = had
	node.free()
	play.view.hero.free()
	play.view.free()
	play.runner.free()
	play.free()
	ended += 1


# The map's mask (docs/09 W6s6): 4 m of the way 1478619 phase 22 needs are dark on it, though ground and cells let one through.
const DARK_FROM := Vector3(1540.2, 121.2, -36.0)
const DARK_TO := Vector3(1532.3, 92.0, -52.6)

func _map_gives_way() -> void:
	var game = root.get_node("Game")
	var had = game.storage
	game.storage = st
	st.set_quest_progress({1478619: [2, 22]})
	var r := Rect2(DARK_TO.x, DARK_TO.y, 0, 0).expand(Vector2(DARK_FROM.x, DARK_FROM.y)).grow(60.0)
	var chunks: Array = st.world_layout(WORLD).chunks.filter(func(c): return Rect2(c.position.x, c.position.y, 96, 96).intersects(r)).map(func(c): return c.merged({"by_grid": true}))
	var view = load("res://viewer/scenes.gd").new()
	view._walk_masks(chunks, chunks.map(func(c):
		var l: Dictionary = st.scene_layout(int(c.scene))
		return {"name": l.get("name", ""), "tile": l.get("tile"), "grid": l.get("grid", 96.0), "chunk": c}))
	view.free()
	st.nav_build(chunks)
	var from = st.nav_stand(DARK_FROM, 12)
	var way := func() -> bool: return not (st.nav_search(from, DARK_TO, 3.0, true).path as PackedVector3Array).is_empty()
	_say(from != null and not way.call(), "the map shuts the way")
	var dark: PackedVector3Array = Barriers.dark_between(st, from, DARK_TO, 3.0, 16.0)
	_say(dark.size() > 0 and dark.size() < 16, "over %.1f m only" % (dark.size() * Barriers.COLUMN))
	_say(Barriers.dark_between(st, from, DARK_TO, 3.0, 1.0).is_empty(), "a longer stretch than the rule allows stays shut")
	# as it runs in play
	var play := Play.new()
	play.view.hero.position = from
	play.runner.quest_id = 1478619
	play.runner.current = 22
	play.runner.target = DARK_TO
	var node = Barriers.new()
	node.play = play
	root.add_child(node)
	for i in 40:
		await create_timer(0.5).timeout
		if play.view._grid_blockers:
			break
	_say(play.view._grid_blockers and play.went.is_empty(), "the rule asks for the walk grid to be laid again, no barrier goes")
	st.nav_begin([])
	st.nav_step(0.0)
	st.nav_swap()
	play.view._grid_blockers = false
	_say(way.call(), "and the way is open")
	await create_timer(6.0).timeout
	_say(not play.view._grid_blockers and node._seen.size() == 4, "then it is not asked again")
	node.free()
	play.view.hero.free()
	play.view.free()
	play.runner.free()
	play.free()
	game.storage = had
	st.nav_build(chunks)
	_say(not way.call(), "another ground laid: the map holds again")
	ended += 1


# The dark before a memory (2401841): the blockers a switch is linked to go once the phase that waits for its group is over.
func _memory() -> void:
	const SET := 2378736
	var d := _progress(-1)
	d[2401841] = [2, 37]
	st.set_quest_progress(d)
	st.nav_build([{"scene": 2280405, "position": Vector3.ZERO, "rotation": Quaternion(), "cells": Vector2i(3, 2)}], PackedInt32Array([SET]))
	var b: Dictionary = Barriers.barriers_of({"tMarkerSet": Barriers._bodies(Barriers.marks_of(JSON.parse_string(st.record_json(SET))), st)}, SET, st)
	_say([948, 949, 950, 1008].all(func(id): return b.props.has(id)), "the wall of light, the body and both darks stand by conditions of their own: %s" % [b.props.keys()])
	var by: Array = b.switches.get(947, []).duplicate()
	by.sort()
	_say(by == [948, 949, 950, 1008], "the memory's switch is linked to them: %s" % [b.switches])
	_say(not b.switches.has(592), "what another switch shows is no blocker")
	var q = JSON.parse_string(st.record_json(2401841)).arQuestPhases
	var over: Array = q.filter(func(p): return Barriers.waited_for(p, SET, 947, b.groups.get(947, []))).map(func(p): return int(p.dwUID))
	_say(67 in over and not (37 in over), "the phase that waits for its use: %s" % [over])
	ended += 1
