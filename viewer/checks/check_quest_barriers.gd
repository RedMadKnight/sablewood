extends SceneTree
## Check of docs/11 QD4q (quest_barriers.gd, core scene.cpp W3p) on the vines of Clocheen, quest 535877: in which phases a
## barrier parts the hero from his goal, which go, and that the way is open then, after a save too.
##   godot --headless --path . --script res://viewer/checks/check_quest_barriers.gd -- <game folder> <definitions.json>
const QUEST := 535877
const LAYER := 752705
const WORLD := 69068
const SUBZONE := 486700        # Scos_Hills
const PARTS := 5
var passed := 0
var failed := 0
var ended := 0
var Barriers
var Prologue
var st
var near := []
var layers := PackedInt32Array()
var barriers := {}


class Folk extends Node:
	var actors := []
	var struck := []
	func hurt(a: Dictionary, _damage: float) -> void:
		a["dead"] = true
		struck.append(a.actor)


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
	var ambient := Folk.new()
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
	print("check: %d passed, %d failed, %d of %d parts ended" % [passed, failed, ended, PARTS])
	quit(1 if failed > 0 or ended != PARTS else 0)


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
	for id in Barriers.barriers_of(rec, LAYER, st):
		for m in rec.tMarkerSet:
			if int(m.nID) == id:
				barriers["%d:%d" % [LAYER, id]] = Vector3(m.transform.wp[0], m.transform.wp[1], m.transform.wp[2])
	_say(barriers.size() == 13, "the layer has its 13 barriers: %d" % barriers.size())
	ended += 1


func _between(from: Vector3, to: Vector3, but := []) -> Array:
	var stand := {}
	for k in barriers:
		if not (k in but):
			stand[k] = barriers[k]
	return Barriers.between(st, from, to, stand, 3.0, 8.0, 6.0)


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
		_say(keys.size() == 2, "phase 153, from Clocheen to the remains at %s: one entrance opens %s" % [to, keys])
	# a hero who is out already (or was, before the barriers went by this rule) comes back to Arlo
	st.set_quest_progress(_progress(180))
	if st.nav_stale():
		st.nav_build(near, layers)
	var back := _between(HUNTED[0], Vector3(-2014.95, -846.73, 28.6))
	_say(back.size() == 2, "phase 180, from the remains back to Arlo: one entrance opens %s" % [back])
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
	var twin := Node3D.new()
	twin.position = barriers["752705:77"]
	root.add_child(twin)
	view.ambient.actors = [{"actor": 789774, "node": twin, "destroyable": true}]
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
	_say(play.went.size() == 1 and play.went[0].size() == 2, "the barriers before Arlo go: %s" % [play.went])
	_say(view.ambient.struck == [789774], "the breakable twin breaks with them")
	node.free()
	twin.free()
	view.hero.free()
	view.ambient.free()
	view.free()
	play.runner.free()
	play.free()
	game.storage = had
	ended += 1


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
	_say(not there.is_empty() and there.values().all(func(n): return n.y > 0 and n.x > 0), "what belongs to those that went is gone, the rest stands")
	ended += 1
