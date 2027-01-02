# Footsteps in play: a sound at each step event of the clip the hero plays, chosen by the ground
# under him. From the game's records alone; nothing here names an actor, a clip or a surface.
#
# THE CHAIN (each link read with swprobe on the barbarian, actor 176832, clips 448503 barM_HTH_nav_run
# and 448506 barM_HTH_nav_walk):
#   AnimationDefinition.ptPermutations[p].snoEffectGroup                 (448503 -> 188140 Barb_2HD_navi_run)
#   EffectGroupDefinition.ptEffects[]                                    one EffectItem per event
#     .snoSurfaces            the item holds only on these surfaces (empty: on any)
#     .tMsgTriggeredEvents.ptTriggerEvent[] of __type TriggerEventFootstep
#        .tConditions.tDelay  seconds into the clip (0.033 and 0.467 in the 0.8 s run: the two feet;
#                             HYPOTHESIS: counted from the clip's start, again on every loop)
#        .tConditions.flChance, .bMute
#        .eFootstepType, .eFootstepSide, .tHardpointLink (the foot; all 0 / unread here)
#        .snoFootstepSoundTable  (79) the table, when the event names one (the run's does not)
#        .snoFootstepSurface     (43) the surface, when the event names one (the run's does not)
#   else the actor's own table: ActorDefinition.ptSoundTableData[0].snoRunSoundTable /
#     snoWalkSoundTable / snoLandSoundTable / snoSlideSoundTable (213122 FOOT_HRO_Barbarian_Male_Run,
#     1435144 ..._Walk). Which of them a clip uses is OURS: the walk table for the clip given as
#     "walk", the run table for every other (what eFootstepType selects is not known).
#   else the surface of the ground: area_sound.gd surface_at (the scene's ptSurfaceGrid).
#   SoundTableDefinition.tEntries[]: the row whose dwID is the surface's SNO (all 22 dwID of 213122
#     are SurfaceDefinition records: 111142 Snow -> Play_Barb_FS_Snow_1P, 111139 Wood ->
#     Play_Barb_FS_Wood_1P, 2708 Stone, 2705 Dirt ...). Its snoSound is the hero's own; snoSoundFriendly
#     and snoSoundNotFriendly are other players' steps (not used). No row: snoFallbackTable, then
#     tDefaultEntry (HYPOTHESIS: in that order).
#   In the rain the ground is its SurfaceDefinition.snoOverrideWhenWet (16 of the 37: stone is Stone_Wet, dirt Mud), as its looks are
#     (step_looks.gd): the tables of the heroes have rows for nine of the ten wet kinds.
#   SoundDefinition -> SwStorage.sound_ogg: each step sound has its own media bank
#     (Play_Barb_FS_Snow_1P_MediaShared) and no streamed files, so the sound is the right one; the
#     decoder returns the bank's FIRST sample only, so every step on one surface sounds the same.
#
# NOT DONE: the bank's other samples (see above; ours instead: a small random pitch), the foot's own
# position (the hero's is used), the surface's step
# effects and prints (snoFootstepEffectLeft/Right), TriggerEventFoley (armour) and TriggerEventVoice
# in the same effect groups, other actors' steps (snoSoundFriendly / snoSoundNotFriendly, monsters).
extends Node

const Rules = preload("res://viewer/rules.gd")
const SURFACES := 43
# Ours (no record gives them; rules sound.step_voices, sound.step_db, sound.step_pitch, sound.step_fallback_depth):
static var VOICES: int = Rules.whole("sound.step_voices", 3)                # players: a step may still ring when the next falls
static var STEP_DB: float = Rules.num("sound.step_db", -4.0)
static var PITCH: float = Rules.num("sound.step_pitch", 0.04)              # each step's pitch within 1 +- this, in place of the bank's other samples
static var FALLBACK_DEPTH: int = Rules.whole("sound.step_fallback_depth", 4)        # tables falling back on tables

var storage                      # SwStorage
var hero: Node3D = null          # hero.gd: its `player` (AnimationPlayer) and `position`
signal stepped(node: Node3D, actor: int, side: int, surface: int)      # (step_looks.gd)
var area = null                  # area_sound.gd, for surface_at(); none: every step is the table's default
var muted := false               # a cutscene moves the hero itself
var report := true
var wet := false                 # the ground is wet: rain.gd says so

var data := {}                   # read()
var _players: Array = []
var _streams := {}               # sound -> AudioStream or null
var _clip := ""
var _at := 0.0
var _said := {}                  # surface -> true: reported once


static func _sno(v) -> int:
	if v is Dictionary:
		return int(v.get("sno", -1))
	if v is float or v is int:
		return int(v)
	return -1


# The actor's step tables and the step events of its clips (a worker thread: the actor's record is
# large). `clip_anims`: {the name the hero's AnimationPlayer plays it under: AnimationDefinition}.
# {"tables": {"run", "walk", "land", "slide"}, "clips": {name: {"anim", "group", "steps": [{"t",
# "chance", "type", "side", "table", "surface", "surfaces"}]}}, "sound_tables": {table: {"rows":
# {surface: sound}, "default_sound": sound, "fallback": table}}}
static func read(p_storage, actor: int, clip_anims: Dictionary, permutation := 0) -> Dictionary:
	var out := {"actor": actor, "tables": {}, "clips": {}, "sound_tables": {}, "wet": {}}
	for e in p_storage.toc_entries(SURFACES) if p_storage.has_method("toc_entries") else []:
		var sf = JSON.parse_string(p_storage.record_json(int(e.id)))
		if sf is Dictionary and _sno(sf.get("snoOverrideWhenWet")) > 0:
			out.wet[int(e.id)] = _sno(sf.snoOverrideWhenWet)
	var a = JSON.parse_string(p_storage.record_json(actor)) if actor > 0 else null
	if a is Dictionary:
		var st = a.get("ptSoundTableData")
		if st is Array and not (st as Array).is_empty() and st[0] is Dictionary:
			for k in [["run", "snoRunSoundTable"], ["walk", "snoWalkSoundTable"], ["land", "snoLandSoundTable"], ["slide", "snoSlideSoundTable"]]:
				out.tables[k[0]] = _sno(st[0].get(k[1]))
				_read_table(p_storage, int(out.tables[k[0]]), out.sound_tables, 0)
	for name in clip_anims:
		var clip := {"anim": int(clip_anims[name]), "group": -1, "steps": []}
		out.clips[name] = clip
		var an = JSON.parse_string(p_storage.record_json(int(clip.anim))) if int(clip.anim) > 0 else null
		if not (an is Dictionary):
			continue
		var perms = an.get("ptPermutations")
		if not (perms is Array) or (perms as Array).is_empty():
			continue
		var perm = perms[clampi(permutation, 0, (perms as Array).size() - 1)]
		if not (perm is Dictionary):
			continue
		clip.group = _sno(perm.get("snoEffectGroup"))
		var g = JSON.parse_string(p_storage.record_json(int(clip.group))) if int(clip.group) > 0 else null
		if not (g is Dictionary):
			continue
		for fx in g.get("ptEffects", []):
			if not (fx is Dictionary) or not (fx.get("tMsgTriggeredEvents") is Dictionary):
				continue
			var on: Array = []
			for s in fx.get("snoSurfaces", []):
				on.append(_sno(s))
			for ev in fx.tMsgTriggeredEvents.get("ptTriggerEvent", []):
				if not (ev is Dictionary) or String(ev.get("__type", "")) != "TriggerEventFootstep":
					continue
				var c: Dictionary = ev.get("tConditions", {}) if ev.get("tConditions") is Dictionary else {}
				if int(c.get("bMute", 0)) != 0:
					continue
				var step := {"t": float(c.get("tDelay", 0.0)), "chance": float(c.get("flChance", 1.0)), "type": int(ev.get("eFootstepType", 0)),
					"side": int(ev.get("eFootstepSide", 0)), "table": _sno(ev.get("snoFootstepSoundTable")), "surface": _sno(ev.get("snoFootstepSurface")), "surfaces": on}
				_read_table(p_storage, int(step.table), out.sound_tables, 0)
				(clip.steps as Array).append(step)
		(clip.steps as Array).sort_custom(func(x, y): return float(x.t) < float(y.t))
	return out


# SoundTableDefinition: tEntries[] {dwID, snoSound}, tDefaultEntry.snoSound, snoFallbackTable.
static func _read_table(p_storage, table: int, into: Dictionary, depth: int) -> void:
	if table <= 0 or into.has(table) or depth > FALLBACK_DEPTH:
		return
	var r = JSON.parse_string(p_storage.record_json(table))
	var t := {"rows": {}, "default_sound": -1, "fallback": -1}
	into[table] = t
	if not (r is Dictionary):
		return
	for e in r.get("tEntries", []):
		if e is Dictionary and _sno(e.get("snoSound")) > 0:
			t.rows[int(e.get("dwID", 0))] = _sno(e.get("snoSound"))
	if r.get("tDefaultEntry") is Dictionary:
		t.default_sound = _sno(r.tDefaultEntry.get("snoSound"))
	t.fallback = _sno(r.get("snoFallbackTable"))
	_read_table(p_storage, int(t.fallback), into, depth + 1)


func setup(p_storage, p_hero: Node3D, p_data: Dictionary, p_area = null) -> void:
	storage = p_storage
	hero = p_hero
	data = p_data
	area = p_area


func _ready() -> void:
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = load("res://viewer/area_sound.gd").world_bus()   # under the place's reverb
		p.volume_db = STEP_DB
		add_child(p)
		_players.append(p)


# The table a clip's steps use when its event names none (ours: see the head).
func table_of(clip: String) -> int:
	var t: Dictionary = data.get("tables", {})
	var walk := int(t.get("walk", -1))
	return walk if clip == "walk" and walk > 0 else int(t.get("run", -1))


# The sound of a step on `surface` by `table`: its row, else the fallback table's, else its default.
func sound_for(table: int, surface: int, depth := 0) -> int:
	var t = (data.get("sound_tables", {}) as Dictionary).get(table)
	if t == null:
		return -1
	if (t.rows as Dictionary).has(surface):
		return int(t.rows[surface])
	if int(t.fallback) > 0 and depth < FALLBACK_DEPTH:
		var s := sound_for(int(t.fallback), surface, depth + 1)
		if s > 0:
			return s
	return int(t.default_sound)


# The sound a step event of `clip` gives on the ground's `surface` (-1: unknown), or -1: none.
func step_sound(clip: String, step: Dictionary, surface: int) -> int:
	var on: Array = step.get("surfaces", [])
	if not on.is_empty() and not on.has(surface):
		return -1
	var table := int(step.get("table", -1))
	if table <= 0:
		table = table_of(clip)
	var s := int(step.get("surface", -1))
	return sound_for(table, s if s > 0 else surface)


func _process(_dt: float) -> void:
	if muted or hero == null or not is_instance_valid(hero):
		return
	var pl = hero.get("player")
	if not (pl is AnimationPlayer) or not (pl as AnimationPlayer).is_playing():
		_clip = ""
		return
	var playing := String((pl as AnimationPlayer).current_animation)
	var pos := float((pl as AnimationPlayer).current_animation_position)
	if playing != _clip:
		_clip = playing
		_at = -0.001   # the clip starts: its events from 0 on
	var clip = (data.get("clips", {}) as Dictionary).get(playing)
	if clip != null:
		for step in clip.steps:
			var t := float(step.t)
			# passed since the last frame, also over the loop's end
			if (t > _at and t <= pos) if pos >= _at else (t > _at or t <= pos):
				_step(playing, step)
	_at = pos


static func _read(st, sound: int):
	var whole: Array = load("res://viewer/event_sound.gd").read(st, sound)
	if whole[0] != null:
		return whole[0]
	var ogg: PackedByteArray = st.sound_ogg(sound)
	return AudioStreamOggVorbis.load_from_buffer(ogg) if not ogg.is_empty() else null


## The ground as it is now: in the rain its wet kind (rule sound.step_wet).
func underfoot(surface: int) -> int:
	return int((data.get("wet", {}) as Dictionary).get(surface, surface)) if wet and Rules.flag("sound.step_wet", true) else surface


func _step(clip: String, step: Dictionary) -> void:
	if float(step.chance) < 1.0 and randf() > float(step.chance):
		return
	var surface := -1
	if area != null and is_instance_valid(area):
		surface = underfoot(int(area.surface_at(hero.position)))
	var on: Array = step.get("surfaces", [])
	if on.is_empty() or on.has(surface):
		stepped.emit(hero, -1, int(step.get("side", 0)), int(step.surface) if int(step.get("surface", -1)) > 0 else surface)
	var sound := step_sound(clip, step, surface)
	if sound <= 0:
		return
	# the worker reads the storage: no storage call here
	if (not _streams.has(sound) or (report and not _said.has(surface))) and load("res://viewer/wwise_music.gd").storage_busy():
		return   # this step is silent; the sound is read at a later one
	if not _streams.has(sound):
		var g = get_node_or_null("/root/Game")
		if g != null and g.has_method("run"):      # (read with all its takes on the worker: this step is silent, the next has it)
			var st = storage
			g.run(func(): return _read(st, sound), func(s): _streams[sound] = s)
			return
		_streams[sound] = _read(storage, sound)
		if _streams[sound] == null and report:
			print("step sound: sound %d (%s): %s" % [sound, storage.sno_info(sound).get("name", "?"), storage.get_error()])
	if report and not _said.has(surface):
		_said[surface] = true
		print("step sound: on surface %d (%s) the clip \"%s\" plays %d (%s)" % [surface, storage.sno_info(surface).get("name", "?") if surface > 0 else "unknown",
			clip, sound, storage.sno_info(sound).get("name", "?")])
	var stream = _streams[sound]
	if stream == null:
		return
	for p: AudioStreamPlayer in _players:
		if not p.playing:
			p.stream = stream
			p.pitch_scale = randf_range(1.0 - PITCH, 1.0 + PITCH)
			p.play()
			return
	# all ringing: the oldest gives way
	var first: AudioStreamPlayer = _players.pop_front()
	_players.append(first)
	first.stream = stream
	first.pitch_scale = randf_range(1.0 - PITCH, 1.0 + PITCH)
	first.play()
