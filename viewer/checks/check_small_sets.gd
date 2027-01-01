extends "res://viewer/checks/audit_ways.gd"
# What a small quest's own set puts in the way (docs/09_world.md W3v), in the walk grid itself: the stronghold of Kichuk (1573729), whose
# layer 1587899 holds the sets of the lacuni's waves (1572533) and of the caves (1515641) as prefabs.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_small_sets.gd -- <game dir> <definitions.json>
func _run() -> void:
	var a := OS.get_cmdline_user_args()
	await process_frame
	Barriers = load("res://viewer/quest_barriers.gd")
	Fight = load("res://viewer/barriers.gd")
	Game = root.get_node("Game")
	Rules.for_now("quests.strongholds_won", false)
	st = ClassDB.instantiate("SwStorage")
	st.open(a[0]); st.load_definitions(a[1])
	Game.storage = st
	Plan = load("res://viewer/prologue.gd"); Gates = load("res://viewer/world_gates.gd")
	Runner = load("res://viewer/quest_runner.gd"); Chains = load("res://viewer/quest_chains.gd"); Conditions = load("res://viewer/quest_conditions.gd")
	var p: Dictionary = Plan._read_plan(1573729)
	var layers: PackedInt32Array = p.layers
	var bad := 0
	var box := Rect2(-40, 300, 140, 140)
	var chunks := []
	for c in st.world_layout(69068).get("chunks", []):
		if Rect2(c.position.x, c.position.y, 96, 96).intersects(box):
			chunks.append(c)
	_view = load("res://viewer/scenes.gd").new()
	var some := []
	for c in chunks:
		var l: Dictionary = st.scene_layout(int(c.scene))
		some.append({"name": l.get("name", ""), "tile": l.get("tile"), "grid": l.get("grid", 96.0), "chunk": c})
	var mine := chunks.duplicate(true)
	for c in mine:
		c['by_grid'] = true
	_view._walk_masks(mine, some)
	var gone := {1572533: [0, -1, {818: 1, 974: 1, 975: 1, 1033: 1, 1034: 1}], 1515641: [0, -1, {54: 1, 1183: 1, 1077: 1, 1078: 1, 1079: 1, 1180: 1, 1181: 1, 1182: 1}]}
	var bare := {1572533: [0, -1, {974: 1, 975: 1, 1033: 1, 1034: 1}], 1515641: gone[1515641]}
	var cave := {1572533: gone[1572533], 1515641: [0, -1, {1183: 1, 1077: 1, 1078: 1, 1079: 1, 1180: 1, 1181: 1, 1182: 1}]}
	# what: the markers told gone; whether he comes from the village to the last foes at the two barricades, and into the caves
	for v in [["all of them stand", {}, [false, false, false]], ["while the waves go", bare, [true, true, true]], ["before the caves' quest goes", gone, [true, true, true]],
			["while the caves' goes", cave, [true, true, true]]]:
		var d := {1573729: [2, 164]}
		d.merge(v[1])
		st.set_quest_progress(d)
		st.open_conditions(PackedInt32Array())
		st.nav_build(mine, layers)
		var got := []
		for to in [Vector3(53.2, 388.7, 27.5), Vector3(30.7, 400.7, 30.5), Vector3(9.9, 338.5, 27.1)]:
			got.append(not Barriers.HeroWay.search(st, Vector3(52.1, 409.3, 27), to, 2.0, true).path.is_empty())
		print("%s %s: %s" % ["ok  " if got == v[2] else "FAIL", v[0], got])
		bad += int(got != v[2])
	print("check_small_sets: %d failed" % bad)
	quit()
