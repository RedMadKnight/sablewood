# Prints what area_sound.gd and step_sound.gd read from the game's records: for a quest's start and
# for the first building's inside near it (the prologue's inn), the audio contexts, music and
# ambience that hold there; and the step sounds of an actor's run and walk clips on snow and wood.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_sound.gd -- <game dir> <definitions.json>
#       [quest=<QuestDefinition>] [actor=<ActorDefinition>] [radius=<m>] [inside=x,y,z] [decode=0]
#
# Defaults: the first quest (449536) and the barbarian (176832), as prologue.gd and scenes.gd have
# them. `inside`: a point to test instead of the first inside volume found. `decode=0` skips turning
# the sounds into Ogg (the music is a long track).
# A script error would leave it hanging: run it under `timeout`.
extends SceneTree

const AreaSound = preload("res://viewer/area_sound.gd")
const WwiseMusic = preload("res://viewer/wwise_music.gd")
const StepSound = preload("res://viewer/step_sound.gd")

var s
var area
var failed := 0
var decode := true


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("usage: -- <game dir> <definitions.json> [quest=] [actor=] [radius=] [inside=x,y,z] [decode=0]")
		quit(2)
		return
	s = SwStorage.new()
	if not s.open(args[0]) or not s.load_definitions(args[1]):
		print("cannot open: ", s.get_error())
		quit(1)
		return
	var quest := 449536
	var actor := 176832
	var radius := 160.0
	var inside := Vector3.INF
	for a in args.slice(2):
		if a.begins_with("quest="):
			quest = int(a.trim_prefix("quest="))
		elif a.begins_with("actor="):
			actor = int(a.trim_prefix("actor="))
		elif a.begins_with("radius="):
			radius = float(a.trim_prefix("radius="))
		elif a.begins_with("decode="):
			decode = a.trim_prefix("decode=") != "0"
		elif a.begins_with("inside="):
			var f := a.trim_prefix("inside=").split(",")
			if f.size() >= 3:
				inside = Vector3(float(f[0]), float(f[1]), float(f[2]))

	# the quest's start: QuestDefinition.snoWorldStartLocation, vecStartLocation, snoLevelArea
	var q = JSON.parse_string(s.record_json(quest))
	if not (q is Dictionary):
		print("quest %d: %s" % [quest, s.get_error()])
		quit(1)
		return
	var world := _sno(q.get("snoWorldStartLocation"))
	var v: Array = q.get("vecStartLocation", [0, 0, 0])
	var start := Vector3(float(v[0]), float(v[1]), float(v[2]))
	var quest_area := _sno(q.get("snoLevelArea"))
	var phase_context := -1
	for ph in q.get("arQuestPhases", []):
		if ph is Dictionary and _sno(ph.get("snoAudioContext")) > 0:
			phase_context = _sno(ph.get("snoAudioContext"))
			break
	print("quest %d %s: world %d %s, start %s, level area %d %s, first phase context %d %s" % [quest, _n(quest), world, _n(world), start,
		quest_area, _n(quest_area), phase_context, _n(phase_context)])

	# the chunks to read: the one the start is in, and those near it that hold the quest's level area
	var picked := []
	var t0 := Time.get_ticks_msec()
	for c in s.world_layout(world).get("chunks", []):
		var d: Vector3 = start - (c.position as Vector3)
		if absf(d.x) > radius + 200.0 or absf(d.y) > radius + 200.0:
			continue
		var r = JSON.parse_string(s.record_json(int(c.scene)))
		if not (r is Dictionary):
			continue
		var g := float(r.get("flGridSize", 0.0))
		var l: Vector3 = Transform3D(Basis(c.rotation as Quaternion), c.position).affine_inverse() * start
		var holds_start: bool = l.x >= 0.0 and l.y >= 0.0 and l.x < g and l.y < g
		var holds_area := false
		for a in AreaSound._dict(r.get("tLevelAreaGrid")).get("arSnos", []):
			if _sno(a) == quest_area:
				holds_area = true
		var mid: Vector3 = (c.position as Vector3) + Vector3(g, g, 0) * 0.5
		if holds_start or (holds_area and Vector2(mid.x - start.x, mid.y - start.y).length() <= radius + g):
			picked.append(c)
			print("chunk %d %s at %s%s%s" % [int(c.scene), _n(int(c.scene)), c.position, ", holds the start" if holds_start else "", ", holds the quest's level area" if holds_area else ""])
	_expect(not picked.is_empty(), "chunks found round the start")
	var layouts := []
	for c in picked:
		var layout: Dictionary = s.scene_layout(int(c.scene))
		if layout.is_empty():
			print("scene %d: %s" % [int(c.scene), s.get_error()])
			continue
		layout["chunk"] = c
		layouts.append(layout)
	var t1 := Time.get_ticks_msec()
	var data: Dictionary = AreaSound.read(s, layouts, world)
	print("read: chunks picked and laid out in %d ms, area_sound.read %d ms" % [t1 - t0, Time.get_ticks_msec() - t1])
	area = AreaSound.new()
	area.report = false
	area.setup(s, data)
	print("world context %d %s" % [int(area.world_context), _n(int(area.world_context))])
	for e in area.chunks:
		var sg: Dictionary = e.surface
		print("scene %d: grid %.0f m, level areas %s, context grid %s, scene context %d, surface grid %s, %d volumes, %d emitters" % [int(e.scene), float(e.grid_size),
			Array((e.areas as Dictionary).get("snos", PackedInt32Array())).map(func(x): return _n(int(x))),
			Array((e.contexts as Dictionary).get("snos", PackedInt32Array())).map(func(x): return _n(int(x))), int(e.scene_context),
			("%d x %d" % [int(sg.rows), int(sg.cols)]) if not sg.is_empty() else "none", (e.volumes as Array).size(), (e.emitters as Array).size()])
	var first_inside := Vector3.INF
	for vol in area._volumes:
		var h: Vector3 = vol.half
		print("  volume %s at %s, half %s, shape %d, context %d %s%s" % ["weather" if int(vol.weather) > 0 else "audio", (vol.at as Vector3).snapped(Vector3.ONE * 0.1),
			h.snapped(Vector3.ONE * 0.1), int(vol.shape), int(vol.context), _n(int(vol.context)), (", weather %d %s" % [int(vol.weather), _n(int(vol.weather))]) if int(vol.weather) > 0 else ""])
		if first_inside == Vector3.INF and int(vol.weather) > 0 and int(vol.context) > 0:
			first_inside = (vol.at as Vector3) - Vector3(0, 0, AreaSound.VOLUME_RISE)
	for em in area._emitters:
		print("  emitter %d %s at %s" % [int(em.ambient), _n(int(em.ambient)), (em.at as Vector3).snapped(Vector3.ONE * 0.1)])
	if inside == Vector3.INF:
		inside = first_inside

	var at_start := _place("the quest's start", start)
	_expect(int(at_start.music) > 0, "the start has music")
	_expect(int(at_start.ambient) > 0, "the start has ambience")
	if phase_context > 0:
		area.override_context = phase_context
		_place("the quest's start, with the first phase's context", start)
		area.override_context = -1
	var at_inside := {}
	if inside != Vector3.INF:
		at_inside = _place("inside (the first building's volume)", inside)
		_expect(not (at_inside.stack as Array).is_empty() and String(at_inside.stack[0].from).ends_with("volume"), "inside, a volume's context comes first")
		_expect(int(at_inside.ambient) > 0 and int(at_inside.ambient) != int(at_start.ambient), "inside has an ambience of its own")
		_expect(int(area.weather_at(inside)) > 0, "inside has a weather of its own")
	else:
		_expect(false, "an inside volume found near the start")
	_by_bank(at_start, at_inside)

	# steps: the actor's clips by their anim keys, as scenes.gd reads them
	var anims: Dictionary = s.actor_animations(actor).get("animations", {})
	var clip_anims := {}
	for k in [["run", "AnimKey_Run"], ["walk", "AnimKey_Walk"]]:
		if anims.has(k[1]):
			clip_anims[k[0]] = int(anims[k[1]])
	var sd: Dictionary = StepSound.read(s, actor, clip_anims)
	var steps = StepSound.new()
	steps.report = false
	steps.setup(s, null, sd, area)
	print("actor %d %s: step tables %s" % [actor, _n(actor), (sd.tables as Dictionary).keys().map(func(k): return "%s %d %s" % [k, int(sd.tables[k]), _n(int(sd.tables[k]))])])
	var surfaces := {}
	for e in s.toc_entries(43):
		surfaces[String(e.name)] = int(e.id)
	var grounds := [["Snow", int(surfaces.get("Snow", -1))], ["Wood", int(surfaces.get("Wood", -1))],
		["at the start", int(area.surface_at(start))], ["inside", int(area.surface_at(inside)) if inside != Vector3.INF else -1]]
	var heard := {}
	var undecoded := 0
	for cn in sd.clips:
		var clip: Dictionary = sd.clips[cn]
		print("clip \"%s\" %d %s: effect group %d %s, table %d %s, %d step events at %s s" % [cn, int(clip.anim), _n(int(clip.anim)), int(clip.group), _n(int(clip.group)),
			int(steps.table_of(cn)), _n(int(steps.table_of(cn))), (clip.steps as Array).size(), (clip.steps as Array).map(func(x): return "%.3f" % float(x.t))])
		for g in grounds:
			var sound := -1
			if not (clip.steps as Array).is_empty():
				sound = int(steps.step_sound(cn, clip.steps[0], int(g[1])))
			print("  on %s (surface %d %s): %d %s%s" % [g[0], int(g[1]), _n(int(g[1])), sound, _n(sound), _decoded(sound)])
			if cn == "run":
				heard[g[0]] = sound
				if decode and sound > 0 and s.sound_ogg(sound).is_empty():
					undecoded += 1
	_expect(sd.clips.has("run") and (sd.clips.run.steps as Array).size() >= 2, "the run clip has two or more step events")
	_expect(int(heard.get("Snow", -1)) > 0 and int(heard.get("Wood", -1)) > 0 and int(heard.get("Snow")) != int(heard.get("Wood")), "running on snow and on wood gives two different sounds")
	_expect(int(grounds[2][1]) > 0, "the ground at the start has a surface")
	if decode:
		_expect(undecoded == 0, "the run clip's step sounds decode to Ogg (SwStorage.sound_ogg)")
	steps.free()
	area.free()
	print("check_sound: %s" % ("PASS" if failed == 0 else "%d FAILED" % failed))
	quit(0 if failed == 0 else 1)


# The music and the ambience by the banks' own data (wwise_music.gd): the start's against the inside's.
func _by_bank(a: Dictionary, b: Dictionary) -> void:
	print("-- by the banks' own data (wwise_music.gd); SwStorage.bank_file_ogg %s" % ("is there" if s.has_method("bank_file_ogg") else "is NOT in this native module: the game plays file 0 as before"))
	var paths := []
	var bank := {}
	for r in [a, b]:
		if int(r.get("music", -1)) <= 0:
			paths.append([])
			continue
		var m: Dictionary = area.music_info(int(r.music))
		var se := WwiseMusic.sound_event(s, int(m.sound))
		var t0 := Time.get_ticks_msec()
		if bank.is_empty() or int(bank.sno) != int(se.bank):
			bank = WwiseMusic.open(s, int(se.bank))
		var d := WwiseMusic.describe(bank, int(se.event), m.states)
		paths.append(d.path)
		var first: Dictionary = d.first
		var clips: Array = first.get("clips", [])
		var there := 0
		for c in clips:
			if s.has("base/child/%d-%d" % [int(bank.sno), int(c.file)]):
				there += 1
		print("  music %d %s: bank %d %s (version %d, %d objects, %d streamed files), event %d, states %s -> path %s, %d segments; first segment %d: %.1f s, %d clips (%d files there), %s; %d ms" % [
			int(r.music), _n(int(r.music)), int(se.bank), _n(int(se.bank)), int(bank.version), (bank.items as Dictionary).size(), (bank.media as Dictionary).size(), int(se.event),
			m.states, d.path, int(d.segments), int(first.get("segment", -1)), float(first.get("length", 0.0)), clips.size(), there,
			clips.slice(0, 4).map(func(c): return "file %d %.1f-%.1f s" % [int(c.file), float(c.from), float(c.to)]), Time.get_ticks_msec() - t0])
		_expect(not (d.path as Array).is_empty() and int(d.segments) > 0, "music %s: the bank's event and the record's states lead to a playlist with segments" % _n(int(r.music)))
		_expect(there > 0, "music %s: the first segment's clips are streamed files of the bank" % _n(int(r.music)))
		if decode and there > 0 and s.has_method("bank_file_ogg"):
			var ogg: PackedByteArray = s.bank_file_ogg(int(bank.sno), int(clips[0].file))
			_expect(not ogg.is_empty(), "music %s: the first clip's file decodes to Ogg (%d bytes)" % [_n(int(r.music)), ogg.size()])
	if paths.size() == 2 and not (paths[0] as Array).is_empty() and not (paths[1] as Array).is_empty():
		_expect(paths[0] != paths[1], "the start's music and the inside's are two playlists of the bank")
		if int(paths[0][0]) == int(paths[1][0]):
			var there: Dictionary = WwiseMusic.rule(bank, int(paths[0][0]), paths[0], paths[1])
			var back: Dictionary = WwiseMusic.rule(bank, int(paths[0][0]), paths[1], paths[0])
			print("  the bank's rule start -> inside: %s; inside -> start: %s; %d rules read" % [there, back, (WwiseMusic.switch_info(bank, int(paths[0][0])).get("rules", []) as Array).size()])
			_expect(not there.is_empty() and not back.is_empty(), "the bank has transition rules between the two (fade times)")
	for r in [a, b]:
		if int(r.get("ambient", -1)) <= 0:
			continue
		var bg := int(area.ambient_info(int(r.ambient)).background)
		var se := WwiseMusic.sound_event(s, bg)
		var ab := WwiseMusic.open(s, int(se.bank))
		var files := WwiseMusic.event_files(ab, int(se.event))
		print("  ambience %d %s: background %d %s, bank %d (%d streamed files), event %d -> files %s" % [int(r.ambient), _n(int(r.ambient)), bg, _n(bg),
			int(se.bank), (ab.media as Dictionary).size(), int(se.event), files])
		_expect(not files.is_empty(), "ambience %s: the bank's event names the background's file" % _n(int(r.ambient)))
		for x in area.ambient_info(int(r.ambient)).random:
			var xe := WwiseMusic.sound_event(s, int(x.sound))
			var xb := WwiseMusic.open(s, int(xe.bank))
			print("    random sound %d %s: bank %d (%d streamed files) -> files %s" % [int(x.sound), _n(int(x.sound)), int(xe.bank), (xb.media as Dictionary).size(), WwiseMusic.event_files(xb, int(xe.event))])


static func _sno(v) -> int:
	if v is Dictionary:
		return int(v.get("sno", -1))
	return -1


func _n(id: int) -> String:
	return String(s.sno_info(id).get("name", "?")) if id > 0 else "none"


func _expect(ok: bool, what: String) -> void:
	print("%s: %s" % ["ok" if ok else "FAIL", what])
	if not ok:
		failed += 1


# A sound's bank and, with decode, its Ogg.
func _decoded(sound: int) -> String:
	if sound <= 0:
		return ""
	var info: Dictionary = area.sound_info(sound)
	var out := " [bank %d %s%s, range %.0f m" % [int(info.bank), _n(int(info.bank)), ", AMBIGUOUS: several streamed files" if info.ambiguous else "", float(info.range)]
	if decode:
		var ogg: PackedByteArray = s.sound_ogg(sound)
		var st: AudioStreamOggVorbis = AudioStreamOggVorbis.load_from_buffer(ogg) if not ogg.is_empty() else null
		out += (", %d bytes ogg, %.2f s" % [ogg.size(), st.get_length()]) if st != null else (", NOT DECODED: %s" % s.get_error())
	return out + "]"


func _place(title: String, p: Vector3) -> Dictionary:
	var r: Dictionary = area.resolve(p)
	print("== %s, %s" % [title, p.snapped(Vector3.ONE * 0.1)])
	print("  level area %d %s, surface %d %s, weather inside %d %s" % [int(r.area), _n(int(r.area)), int(area.surface_at(p)), _n(int(area.surface_at(p))),
		int(area.weather_at(p)), _n(int(area.weather_at(p)))])
	for c in r.stack:
		var rec: Dictionary = area._record(int(c.context))
		print("  context %d %s (%s): music %s, ambience %s, reverb %s" % [int(c.context), _n(int(c.context)), c.from, _n(_sno(rec.get("snoMusic"))),
			_n(_sno(rec.get("snoAmbient"))), _n(_sno(rec.get("snoReverb")))])
	if int(r.music) > 0:
		var m: Dictionary = area.music_info(int(r.music))
		print("  MUSIC %d %s (from %s): event %d %s%s; fade-out %.1f s, at least %.1f s, cooldown %.1f s" % [int(r.music), _n(int(r.music)), _n(int(r.music_from)),
			int(m.sound), _n(int(m.sound)), _decoded(int(m.sound)), float(m.fade_out), float(m.min), float(m.cooldown)])
	else:
		print("  MUSIC none")
	if int(r.ambient) > 0:
		var a: Dictionary = area.ambient_info(int(r.ambient))
		print("  AMBIENCE %d %s (from %s): background %d %s%s" % [int(r.ambient), _n(int(r.ambient)), _n(int(r.ambient_from)), int(a.background), _n(int(a.background)), _decoded(int(a.background))])
		for x in a.random:
			var info: Dictionary = area.sound_info(int(x.sound))
			print("    every %s s, %s m away, %s m up, %s: %d %s (range %.0f m%s)" % [x.period, x.radius, x.height, ["always", "by day", "by night"][clampi(int(x.time), 0, 2)],
				int(x.sound), _n(int(x.sound)), float(info.range), ", AMBIGUOUS bank" if info.ambiguous else ""])
	else:
		print("  AMBIENCE none")
	print("  REVERB %d %s (from %s; not applied)" % [int(r.reverb), _n(int(r.reverb)), _n(int(r.reverb_from))])
	return r
