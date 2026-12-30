extends SceneTree
## The world's layers in groups (SwStorage nav_build in_group), and one put down later (nav_more_layers), give the walk grid
## that all of them in one piece give; the later one does not make the others be laid again.
##   godot --headless --path . --script res://viewer/checks/check_nav_layers.gd -- <game folder> <definitions.json>
const WORLD := 69068
const SUBZONE := 486700        # Scos_Hills
var failed := 0


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	failed += 0 if ok else 1


func _init() -> void:
	await process_frame
	var st = ClassDB.instantiate("SwStorage")
	var args := OS.get_cmdline_user_args()
	st.open(args[0])
	st.load_definitions(args[1])
	var layers := PackedInt32Array()
	for w in JSON.parse_string(st.record_json(SUBZONE)).arWorldMarkerSets:
		if int(w.snoWorld.sno) == WORLD:
			layers.append(int(w.snoMarkerSet.sno))
	var near: Array = st.world_layout(WORLD).get("chunks", []).filter(func(c): return Rect2(c.position.x, c.position.y, 96, 96).grow(60).has_point(Vector2(-2040, -870)))
	st.nav_build(near, layers, 100000)
	var whole: int = st.nav_fingerprint()
	st.nav_build(near, layers)
	_say(whole != 0 and st.nav_fingerprint() == whole, "%d layers over %d chunks: in groups the grid is the same" % [layers.size(), near.size()])
	st.nav_build(near, layers.slice(0, -1))
	st.nav_more_layers(layers.slice(-1))
	st.nav_begin(near)
	var longest := 0
	var all := 0
	var steps := 0
	while true:
		var t := Time.get_ticks_msec()
		var done: bool = st.nav_step(150.0)
		t = Time.get_ticks_msec() - t
		all += t
		longest = maxi(longest, t)
		steps += 1
		if done:
			break
	st.nav_swap()
	_say(st.nav_fingerprint() == whole and st.nav_as_whole(), "one put down later: the same grid, %d ms in %d stretches, the longest %d ms" % [all, steps, longest])
	print("check_nav_layers: %d failed" % failed)
	quit(1 if failed > 0 else 0)
