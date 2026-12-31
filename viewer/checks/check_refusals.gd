extends SceneTree
# What the hero says when he cannot (refusals.gd): each hero has a conversation for each of our reasons, with versions and a voice.
# godot --headless --path . --script res://viewer/checks/check_refusals.gd -- <game> <definitions.json>
var bad := 0


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var R = load("res://viewer/refusals.gd")
	var V = load("res://viewer/voice_lines.gd")
	var made := [{"name": "HRO_SorcF_InCooldown", "id": 5}, {"name": "HRO_SorcM_InCooldown", "id": 6}, {"name": "HRO_SorcF_InTown", "id": 7}, {"name": "HRO_EmoteWave", "id": 8}, {"name": "QST_SorcF_InTown", "id": 9}]
	_say(R.of_hero(made, "Sor", true) == {"InCooldown": 5, "InTown": 7} and R.of_hero(made, "Sor", false) == {"InCooldown": 6} and R.of_hero(made, "", true) == {}, "a hero's own, by class and sex")
	var two := [[100.0, 3], [300.0, 4]]
	_say(R.draw(two, 0.2) == 3 and R.draw(two, 0.3) == 4 and R.draw(two, 0.9999) == 4 and R.draw([], 0.5) == -1, "a version is drawn by its weight")
	var a := OS.get_cmdline_user_args()
	if a.size() < 2:
		print("check_refusals: %d failed (no game given)" % bad)
		quit(1 if bad > 0 else 0)
		return
	var st = ClassDB.instantiate("SwStorage")
	st.open(a[0])
	st.load_definitions(a[1])
	var names: Array = st.toc_entries(R.TALKS)
	var heard := 0
	for tag in ["Bar", "Dru", "Nec", "Rog", "Sor", "Spi", "Pal", "War"]:
		for female in [false, true]:
			var of: Dictionary = R.of_hero(names, tag, female)
			var without: Array = R.REASONS.keys().filter(func(w): return not R.REASONS[w].any(func(g): return of.has(g)))
			_say(of.size() >= 20 and without.is_empty(), "%s %s: %d reasons, none for %s" % [tag, "woman" if female else "man", of.size(), str(without)])
			var conv := int(of.get("NotEnoughResource", -1))
			var vs: Array = R.versions(JSON.parse_string(st.record_json(conv))) if conv > 0 else []
			var ix: Dictionary = V.index(st, conv) if conv > 0 else {"bank": -1, "nodes": {}}
			var there := vs.filter(func(v): return int(ix.bank) > 0 and not (st.speech_ogg(int(ix.bank), int(ix.nodes.get(int(v[1]), -1))) as PackedByteArray).is_empty())
			heard += 1 if not vs.is_empty() and there.size() == vs.size() else 0
	_say(heard == 16, "every version of \"not enough\" has its voice, for %d of 16" % heard)
	print("check_refusals: %d failed" % bad)
	quit(1 if bad > 0 else 0)
