# The sounds of what grows (viewer/foliage_sound.gd): headless, on the game's records.
#   godot --headless --path . --script res://viewer/checks/check_foliage_sound.gd -- <game dir> <definitions.json> [scene id]
extends SceneTree

const Foliage = preload("res://viewer/foliage_sound.gd")
const AreaSound = preload("res://viewer/area_sound.gd")
var bad := 0
var tree = null
var same := 0
var read := 0


func _expect(what: String, ok: bool) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


func _initialize() -> void:
	await process_frame
	var a := OS.get_cmdline_user_args()
	var st = ClassDB.instantiate("SwStorage")
	if a.size() < 2 or st == null or not st.open(a[0]) or not st.load_definitions(a[1]):
		print("check_foliage_sound: cannot open the game")
		quit(2)
		return
	# the short way against the whole record
	var all: Array = st.toc_entries(9)
	var sizes := []
	for i in range(0, all.size(), 400):
		_one(st, int(all[i].id), sizes)
	for e in all.filter(func(x): return String(x.name).contains("_Foliage_")).slice(0, 400, 10):
		_one(st, int(e.id), sizes)
	_expect("of %d appearances the settings are read as the whole record has them (%d)" % [read, same], same == read and read > 100)
	sizes.sort()
	_expect("the bushes' radii are those of plants: %s" % str(sizes.slice(0, 3) + sizes.slice(-3)), not sizes.is_empty() and sizes[sizes.size() / 2] > 0.3 and sizes.back() < 30.0)
	var found := {}
	for id in ([int(a[2])] if a.size() > 2 else st.toc_entries(33).map(func(e): return int(e.id)).slice(0, 6000, 150)):
		var l: Dictionary = st.scene_layout(id) if st.has_method("scene_layout") else {}
		if l.is_empty():
			continue
		var t0 := Time.get_ticks_usec()
		var f := Foliage.read(st, l)
		if f.has("box") and (found.is_empty() or f.hum.size() + f.rustle.size() > found.f.hum.size() + found.f.rustle.size()):
			found = {"id": id, "f": f, "us": Time.get_ticks_usec() - t0, "n": (l.instances as PackedInt32Array).size()}
	_expect("a scene with plants that sound is met", not found.is_empty())
	if not found.is_empty():
		print("  scene %d: %d things, read in %d ms; trees %s, bushes %s" % [found.id, found.n, found.us / 1000,
			str(found.f.hum.keys().map(func(k): return [k, found.f.hum[k].size()])), str(found.f.rustle.keys().map(func(k): return [k, found.f.rustle[k][0].size()]))])
		await _play(st, found.f)
	print("check_foliage_sound: %d failed" % bad)
	quit(1 if bad > 0 else 0)


func _one(st, id: int, sizes: Array) -> void:
	var text: String = st.record_json(id)
	var rec = JSON.parse_string(text)
	if not (rec is Dictionary) or not (rec.get("tFoliageSettings") is Dictionary):
		return
	var w: Dictionary = rec.tFoliageSettings
	var hum := Foliage._sno(w.get("snoAmbientSound"))
	var rustle := Foliage._sno(w.get("snoSoundDisturbed"))
	var got := Foliage.settings(text)
	if rustle > 0 and not got.is_empty():
		sizes.append(got[2])
	read += 1
	if got.is_empty() if hum <= 0 and rustle <= 0 else got.size() == 4 and got[0] == hum and got[1] == rustle:
		same += 1


func _play(st, f: Dictionary) -> void:
	var hero := Node3D.new()
	root.add_child(hero)
	var area = AreaSound.new()
	area.setup(st, {"chunks": []}, hero)
	area.chunks = [{"scene": 1, "position": Vector3.ZERO, "inv": Transform3D.IDENTITY, "grid_size": 0.0, "foliage": f}]
	area.set_process(false)
	root.add_child(area)
	var heard := []
	for kind in f.hum:
		var loop := int(area.ambient_info(int(kind)).background)
		heard.append([area._name(loop), area._stream(loop, true) != null, area.sound_info(loop).range])
		if heard.back()[1]:
			tree = kind
	for kind in f.rustle:
		heard.append([area._name(kind), area._stream(int(kind), false) != null, area.sound_info(int(kind)).range])
	print("  [sound, whether it is read, its range]: ", heard)
	var g = area.foliage
	if tree != null:
		var at: Vector3 = f.hum[tree][0]
		for i in 400:
			g.tick(area, 0.3, at)
			if not g._players.is_empty() and float(g._players[0].gain) > 0.5:
				break
			await process_frame
		_expect("by a tree its kind's rush is heard", not g._players.is_empty() and float(g._players[0].gain) > 0.5)
	if not f.rustle.is_empty():
		var b: Vector3 = f.rustle.values()[0][0][0]
		g.tick(area, 1.0, b + Vector3(300, 0, 0))
		var had: int = g.played
		g.tick(area, 1.0, b)
		_expect("he who comes into a bush rustles once", g.played > had)
		had = g.played
		g.tick(area, 1.0, b)
		_expect("and not while he stands in it", g.played == had)
	var t0 := Time.get_ticks_usec()
	for i in 20:
		g._look(area, Vector3.ZERO)
	print("  one look: %d us, four a second" % ((Time.get_ticks_usec() - t0) / 20))
	g.tick(area, 1.0, Vector3(9000, 0, 0))
	g.tick(area, 9.0, Vector3(9000, 0, 0))
	_expect("far away nothing is left", g._players.is_empty())
