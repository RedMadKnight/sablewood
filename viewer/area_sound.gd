# Area sound in play: the music and the ambience of the place the hero stands in, from the game's
# records alone. Nothing here names a scene, a world or a sound.
#
# WHICH AUDIO CONTEXT (AudioContextDefinition, group 93) holds at a point. Each source is a record
# field; the ORDER of the sources is a HYPOTHESIS (most local first), no record states it:
#   1. `override_context`: QuestPhase.snoAudioContext of the running quest phase (the prologue's
#      first phase names FracPeaks_Taiga_Prologue_Woods_Warg_Intro, 1242221); set by the quest code.
#   2. volumes the point is in, smallest first (ours: the order among volumes):
#        MarkerAudioVolumeData.snoContext        a marker of eType 1 without a snoname, in the scene's
#                                                own layers; eAudioVolumeShape 1 = box of half-size
#                                                vecScale, 2 = sphere of radius vecScale.x (HYPOTHESIS,
#                                                from the two of Sanctuary_Eastern_Continent_N11_E02
#                                                (Audio): 31.3 x 21.3 x 3.7 and 13 x 13 x 13)
#        MarkerWeatherVolumeData.snoAudioContext a building's inside, in the building's prefab: a
#                                                BoxProximityData.wvOBB (half-size, HYPOTHESIS); the
#                                                marker's snoname is the weather inside. The prologue's
#                                                inn has two, with FracPeaks_Interior (1006705): the
#                                                quest's marker by its fire (487411:65) lies in them
#                                                (check_sound.gd). Frac_Buildings_Inn_02_B (669416),
#                                                another town's inn, names FracPeaks_Interior_Inn (960658)
#   3. SceneDefinition.tAudioContextGrid         a grid over the scene, as tLevelAreaGrid below
#   4. SceneDefinition.snoAudioContext
#   5. WorldDefinition.ptServerData[0].ptSceneChunks[].tSceneSpec.snoAudioContext
#   6. LevelAreaDefinition.snoAudioContext       of the level area at the point:
#        SceneDefinition.tLevelAreaGrid {arSnos, nCompressedGridSubdivision, arCompressedGrid}: the
#        cell (x, y) of flGridSize / subdivision metres is arCompressedGrid[y * subdivision + x], an
#        index into arSnos (checked on scene 76510: the border Rocky_Pass | Town_Outskirts lies where
#        arLevelAreaEdges puts it, and CultistBarn covers the barn's wooden floor of ptSurfaceGrid);
#        an index past arSnos (255) is "none"; then tSceneSpec.snoLevelArea
#   7. WorldDefinition.tEnvironment.snoAudioContext
# WHAT A CONTEXT GIVES: snoMusic (62), snoAmbient (5), snoReverb (60). A context may leave a field
# empty (an inside's has no music, its own ambience and reverb): the first context down the list that
# has the field gives it (HYPOTHESIS: an empty field means "as outside").
#
# MUSIC: MusicDefinition.tPlayEvent (a SoundDefinition) names a Wwise event and a bank, and
# MusicDefinition.ptStateValues the Wwise states the record sets: wwise_music.gd follows the bank's
# own data from the event and the states to a playlist, plays its segments, and changes from one
# playlist to another by the bank's transition rules (fade-out and fade-in times). Two areas whose
# records share the event (the prologue's woods and Nevesk: Play_Music_FracturedPeaks) differ by the
# state alone. Where the bank cannot be followed (no SwStorage.bank_file_ogg in an older native
# module, another bank layout), the old way stays: SwStorage.sound_ogg, file 0 of the bank, as
# igc_player.gd's cutscene music. The record's own times: tDefaultEventTransition.flFadeoutTime (the old track's
# fade-out; the new one fades in over the same time: ours), flMinimumDuration (a track plays at least
# this long before another replaces it), flCooldownDuration (the same record does not start again
# sooner). Two records with the same tPlayEvent keep playing without a break.
# AMBIENCE: AmbientSoundDefinition.snoBackground looped, and tRandomSounds[]: every tPeriodRange
# seconds (the two values in either order: the records hold [3, 2] too) a sound tRadiusRange metres
# from the hero, tHeightRange above him; eTimeOfDay 0 = always, 1 = by day, 2 = by night (HYPOTHESIS,
# from the names: crows 1, owl and night birds 2). The time of day is weather.gd's.
# PLACED EMITTERS: a marker whose snoname is an AmbientSoundDefinition (MarkerAmbientSoundData,
# AmbE_WoodCreak_LargeHeavy by the village): its tRandomSounds play at the marker.
#
# NOT DONE, and why (see also the report of the session that wrote this):
#  - WHICH FILE OF A BANK, for sounds other than music: SwStorage.sound_ogg returns file 0 of the
#    sound's streamed bank (base/child/<snoSoundBankMetaData>-0). The town's emitter bank has 99 such
#    files, shared by many sounds: which of them an event plays is in the bank's Wwise event data
#    (HIRC), read for music only (wwise_music.gd). So such a sound whose bank has more than one
#    streamed file is AMBIGUOUS: `play_ambiguous_loops` (music and background: the right
#    bank, perhaps the wrong track) and `play_ambiguous_shots` say whether such ones play at all.
#  - ReverbDefinition (a Wwise bus id and states, no parameters),
#    AudioContextDefinition.tGridEmitterSounds (river, coast, cliff: where the emitters lie is not
#    known), arRainSounds, AmbientSoundDefinition.tDynamicGameParameter / tDynamicAudioState,
#    a placed emitter's own snoBackground, WeatherDefinition's snoAudioContext.
#  - a building's floor: surface_at reads the scene's own ptSurfaceGrid, which says Snow under the
#    prologue's inn; the floor there is the prefab's own height field (the native layout's nested
#    "terrains"), whose material would name the surface (MaterialDefinition.snoSurface): not read.
#  - volumes placed directly in a layer that also holds baked instances ("(Merged)"): those records
#    are tens of megabytes as JSON; the native layout would have to list them, as it does fade volumes.
extends Node

const Steps = preload("res://viewer/frame_steps.gd")
const Weather = preload("res://viewer/weather.gd")
const Reading = preload("res://viewer/reading.gd")
const Rules = preload("res://viewer/rules.gd")
const Records = preload("res://viewer/records.gd")
const Observers = preload("res://viewer/observers.gd")
const Gates = preload("res://viewer/world_gates.gd")
const WwiseMusic = preload("res://viewer/wwise_music.gd")
const EventSound = preload("res://viewer/event_sound.gd")
const VoiceLines = preload("res://viewer/voice_lines.gd")
const TalkSound = preload("res://viewer/talk_sound.gd")

const MARKER_SET_GROUP := 24     # the SNO group of marker sets (core scene.h)
const AMBIENT_GROUP := 5         # the SNO group of AmbientSoundDefinition
static var PREFAB_DEPTH: int = Rules.whole("sound.area_prefab_depth", 4)  # as the native layout: prefabs in prefabs, this deep

# Ours (no record gives them):
static var CHECK_EVERY: float = Rules.num("sound.area_check_every", 0.5)  # s between looks at where the hero stands
static var VOLUME_RISE: float = Rules.num("sound.area_volume_rise", 1.0)  # m over the hero's feet: the point tested against volumes
static var AMBIENT_FADE: float = Rules.num("sound.ambient_fade", 2.0)  # s: one background into another
static var AHEAD_REACH: float = Rules.num("sound.music_ahead_reach", 80.0)  # m: music of places this near is read ahead (_read_ahead)
static var MUTE_FADE: float = Rules.num("sound.mute_fade", 0.5)  # s: everything out and back (a cutscene)
static var SILENT_FADE: float = Rules.num("sound.music_silent_fade", 2.0)  # s: music out where no context names any, or its record has no time
static var SHOT_VOICES: int = Rules.whole("sound.shot_voices", 6)  # one-shot players
static var MUSIC_DB: float = Rules.num("sound.music_db", 0.0)  # igc_player.gd plays its track at +6 dB over the picture; here under the steps
static var AMBIENT_DB: float = Rules.num("sound.ambient_db", -6.0)
static var SHOT_DB: float = Rules.num("sound.shot_db", -6.0)
const NIGHT_FROM := 0.75         # weather.gd: the weathers' curves turn at 18:00 and 6:00
const NIGHT_TO := 0.25

var storage                      # SwStorage
var hero: Node3D = null          # its `position` is in scene space (Z up, metres)
# func(work: Callable, done: Callable) -> bool, Game.run's shape: reading and decoding a sound off the
# main thread. Not set: read where asked (the check script).
var run_async := Callable()
# A cutscene plays its own sound (igc_player.gd), or a loading screen stands: the music and the
# ambience give way (they stop, and start again when this is lifted), no random sound starts.
var muted := false
var wwise: Node = null           # wwise_music.gd: the music by the bank's own data
# TriggerEventSetIGCMusic.snoMusic of the cutscene that plays (igc_player.gd asks through cutscene()):
# it replaces the area's music while `muted`; the bank's rules join the two.
var cutscene_music := -1
# A conversation's spoken lines in the play (voice_lines.gd), and the music's way under them:
# Wwise's duck of the "Music" bus by the buses under "Dialog", read from the Init bank.
var voice: Node = null
var _gave := {}                  # what the music gave way by last: {db, out, in}
var _duck = null                 # voice_lines.gd duck(): {db, out, in, found}; null: not read, "wait": being read
var _duck_db := 0.0              # dB the music is down by now
var override_context := -1       # source 1 above
var play_ambiguous_loops := Rules.flag("sound.play_ambiguous_loops", true)
var play_ambiguous_shots := Rules.flag("sound.play_ambiguous_shots", false)
var report := true               # a line when what plays changes

var chunks: Array = []           # read() entries, with "inv" (world -> scene)
var world_context := -1
var observers: Array = []        # the camera's volumes, as observers.gd at() takes them
var level_areas: Array = []      # the open world's level area volumes, in the shape world_gates.gd areas_at takes
var portals: Array = []          # the open world's ways into other worlds, in the shape world_gates.gd portal_at takes
var _volumes: Array = []         # {"inv": world -> the volume's frame, "half", "shape", "context", "weather", "size"}
var _emitters: Array = []        # {"ambient", "at": world position, "next": [s until each random sound]}
var _last := {}                  # what the last look resolved


# ---------------------------------------------------------------- reading (worker thread)

static func _sno(v) -> int:
	if v is Dictionary:
		return int(v.get("sno", -1))
	if v is float or v is int:
		return int(v)
	return -1


static func _dict(v) -> Dictionary:
	return v if v is Dictionary else {}


static func _vec(v, d := Vector3.ZERO) -> Vector3:
	if v is Array and (v as Array).size() >= 3:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	return d


# What the scenes' records say about sound, for the layouts just read (scenes.gd's worker: each
# layout is SwStorage.scene_layout() with its "chunk" {"scene", "position", "rotation"}). Plain data.
# `world`: the WorldDefinition the chunks are of, or -1.
static func read(p_storage, layouts: Array, world := -1) -> Dictionary:
	var parts := read_parts(p_storage, layouts, world)
	for part: Callable in parts[1]:
		part.call()
	return parts[0]


# read() in parts, for a worker that others wait for: [what is read into, the parts to call in turn].
static func read_parts(p_storage, layouts: Array, world := -1) -> Array:
	var parts := []
	var out := {"chunks": [], "world": world, "world_context": -1}
	var spec := {}   # "scene:x:y" -> tSceneSpec.snoAudioContext
	if world > 0:
		var w = JSON.parse_string(p_storage.record_json(world))
		if w is Dictionary:
			out.world_context = _sno(_dict(w.get("tEnvironment")).get("snoAudioContext"))
			var sd = w.get("ptServerData")
			if sd is Array and not (sd as Array).is_empty() and sd[0] is Dictionary:
				for c in sd[0].get("ptSceneChunks", []):
					var ctx := _sno(_dict(c.get("tSceneSpec")).get("snoAudioContext"))
					if ctx > 0:
						var wp := _vec(_dict(c.get("transform")).get("wp"))
						spec["%d:%d:%d" % [_sno(c.get("snoname")), roundi(wp.x), roundi(wp.y)]] = ctx
	var sets := {}   # marker set -> its record, or null when it holds nothing of ours
	for layout in layouts:
		var c: Dictionary = layout.get("chunk", {})
		var pos: Vector3 = c.get("position", Vector3.ZERO)
		var e := {"scene": int(c.get("scene", -1)), "position": pos, "rotation": c.get("rotation", Quaternion.IDENTITY),
			"grid_size": 0.0, "scene_context": -1, "areas": {}, "contexts": {}, "surface": {},
			"spec_area": int(c.get("level_area", -1)), "volumes": [], "emitters": [], "level_areas": [], "portals": [], "observers": []}
		e["spec_context"] = int(spec.get("%d:%d:%d" % [int(e.scene), roundi(pos.x), roundi(pos.y)], -1))
		if int(e.scene) > 0:
			parts.append(func():
				var r = JSON.parse_string(p_storage.record_json(int(e.scene)))
				if r is Dictionary:
					e.grid_size = float(r.get("flGridSize", 0.0))
					e.scene_context = _sno(r.get("snoAudioContext"))
					e.areas = _grid(r.get("tLevelAreaGrid"))
					e.contexts = _grid(r.get("tAudioContextGrid"))
					e.surface = surface_grid(p_storage, _sno(r.get("snoAppearance"))))
		# The scene's layers that hold markers only (no baked instances; ours: the baked ones are too
		# large to read here, but for those the native layout says hold a way into another world or a level
		# area: the palace door of quest 574680 stands in one with 107 markers): MarkerAudioVolumeData has no snoname, so the layout's markers lack it.
		# (11 of the 60 sets with a camera's volume are baked: not found, asking each layer's links costs 13 ms; the layout's "ways" could tell)
		for l in layout.get("layers", []):
			if int(l.get("instances", 0)) == 0 or int(l.get("ways", 0)) > 0:
				parts.append(func(): _collect(p_storage, int(l.get("marker_set", -1)), Transform3D.IDENTITY, Vector3.ONE, 0, e, sets, false))
		for m in layout.get("markers", []):
			if int(m.group) == MARKER_SET_GROUP:
				# a prefab: its own volumes and emitters, placed as the native layout places its models
				parts.append(func():
					var had := (e.portals as Array).size()
					var saw := (e.observers as Array).size()
					_collect(p_storage, int(m.sno), Transform3D(Basis(m.rotation as Quaternion), m.position), m.scale, 1, e, sets, true, _changes_of(m, sets))
					# a way out of a layer that stands only while its condition holds (Guulrahn's gate has two in one place: the
					# campaign's, and the dungeon's that is there after it)
					if (e.portals as Array).size() > had or (e.observers as Array).size() > saw:
						var under := _layer_condition(p_storage, int(m.get("layer", -1)), sets)
						for way in (e.portals as Array).slice(had):
							if under > 0:
								(way.layers_if as Array).append(under)
						for o in (e.observers as Array).slice(saw):
							if under > 0:
								(o.layers_if as Array).append(under))
			elif int(m.group) == AMBIENT_GROUP:
				parts.append(func(): (e.emitters as Array).append({"ambient": int(m.sno), "position": m.position}))
		(out.chunks as Array).append(e)
		parts.append(func(): learn(p_storage, e, int(out.world_context)))
	return [out, parts]


# The condition a marker set stands under (snoCampaignEnableCondition), -1 for none. `sets` keeps the answers of one read.
static func _layer_condition(p_storage, set_sno: int, sets: Dictionary) -> int:
	if set_sno <= 0:
		return -1
	var key := "if %d" % set_sno
	if not sets.has(key):
		var r = Records.of(p_storage, set_sno)
		sets[key] = _sno(r.get("snoCampaignEnableCondition"))
	return int(sets[key])


# The records the play asks about a chunk (level areas, contexts, their music, ambience, reverb and weather), read here with it.
static func learn(p_storage, e: Dictionary, world_context := -1) -> void:
	var contexts := [world_context, int(e.scene_context), int(e.spec_context)]
	contexts.append_array(Array((e.contexts as Dictionary).get("snos", PackedInt32Array())))
	for a in Array((e.areas as Dictionary).get("snos", PackedInt32Array())) + [int(e.spec_area)]:
		if int(a) > 0:
			var r := _read_record(p_storage, int(a))
			Observers.know_area(p_storage, int(a), r)
			contexts.append(_sno(r.get("snoAudioContext")))
			if _sno(r.get("snoWeather")) > 0:
				Weather._merged(p_storage, _sno(r.get("snoWeather")))
	for v in e.level_areas:
		Observers.know_area(p_storage, int(v.level_area), _read_record(p_storage, int(v.level_area)))
	var ambients := (e.emitters as Array).map(func(m): return int(m.ambient))
	for v in e.volumes:
		contexts.append(int(v.context))
	for c in contexts:
		if int(c) <= 0:
			continue
		var r := _read_record(p_storage, int(c))
		ambients.append(_sno(r.get("snoAmbient")))
		for k in ["snoMusic", "snoReverb"]:
			if _sno(r.get(k)) > 0:
				_read_record(p_storage, _sno(r.get(k)))
	for a in ambients:
		if int(a) <= 0:
			continue
		var r := _read_record(p_storage, int(a))
		for s in [r.get("snoBackground")] + (r.get("tRandomSounds", []) as Array).map(func(x): return x.get("snoSound") if x is Dictionary else null):
			if _sno(s) > 0:
				_read_record(p_storage, _sno(s))


# tLevelAreaGrid / tAudioContextGrid: {"snos", "sub", "cells"}; {} when there is none.
static func _grid(g) -> Dictionary:
	if not (g is Dictionary):
		return {}
	var snos := PackedInt32Array()
	for s in g.get("arSnos", []):
		snos.append(_sno(s))
	var sub := int(g.get("nCompressedGridSubdivision", 0))
	var raw: Array = g.get("arCompressedGrid", [])
	if snos.is_empty() or sub <= 0 or raw.size() != sub * sub:
		return {}
	var cells := PackedByteArray()
	cells.resize(raw.size())
	for i in raw.size():
		cells[i] = clampi(int(raw[i]), 0, 255)
	return {"snos": snos, "sub": sub, "cells": cells}


# The ground's surfaces of a scene: AppearanceDefinition.tStructure.ptSceneData[0].ptSurfaceGrid, a
# SurfaceGrid in the appearance's payload (base/payload/<appearance>) at the field's external_offset.
# Its 64 bytes, by the type's fields (checked on 76511: 149 rows x 145 columns of 0.745 m, 153
# primitives, the wood of the village's floors where its buildings stand):
#   +8 grid: offset, +12 its bytes (a WORD per cell, row by row, rows along y: an index into
#   arPrimitives)   +24 arPrimitives: offset, +28 its bytes (8 each: dwHeight BYTE at 0, snoSurface
#   at 4)   +32 aabbBounds: centre, +44 half-size   +56 dwRows   +60 dwColumns
# {"rows", "cols", "min": Vector2, "size": Vector2, "cells": bytes, "surfaces": PackedInt32Array}, or {}.
# A scene's payload may be a shared one (CoreTOCSharedPayloadsMapping): SwStorage.payload finds it.
static func surface_grid(p_storage, appearance: int) -> Dictionary:
	if appearance <= 0:
		return {}
	var a = JSON.parse_string(p_storage.record_json(appearance))
	if not (a is Dictionary):
		return {}
	var sd = _dict(a.get("tStructure")).get("ptSceneData")
	if not (sd is Array) or (sd as Array).is_empty() or not (sd[0] is Dictionary):
		return {}
	var g = sd[0].get("ptSurfaceGrid")
	if not (g is Dictionary) or int(g.get("external_size", 0)) < 64:
		return {}
	var pl: PackedByteArray = p_storage.payload(appearance)
	var at := int(g.get("external_offset", -1))
	if at < 0 or at + 64 > pl.size():
		return {}
	var grid_at := pl.decode_s32(at + 8)
	var grid_bytes := pl.decode_s32(at + 12)
	var prim_at := pl.decode_s32(at + 24)
	var prim_bytes := pl.decode_s32(at + 28)
	var centre := Vector3(pl.decode_float(at + 32), pl.decode_float(at + 36), pl.decode_float(at + 40))
	var half := Vector3(pl.decode_float(at + 44), pl.decode_float(at + 48), pl.decode_float(at + 52))
	var rows := int(pl.decode_u32(at + 56))
	var cols := int(pl.decode_u32(at + 60))
	if rows <= 0 or cols <= 0 or grid_bytes != rows * cols * 2 or grid_at < 0 or grid_at + grid_bytes > pl.size():
		return {}
	if prim_bytes < 8 or prim_at < 0 or prim_at + prim_bytes > pl.size() or half.x <= 0.0 or half.y <= 0.0:
		return {}
	var surfaces := PackedInt32Array()
	for i in prim_bytes / 8:
		surfaces.append(int(pl.decode_u32(prim_at + i * 8 + 4)))
	return {"rows": rows, "cols": cols, "min": Vector2(centre.x - half.x, centre.y - half.y), "size": Vector2(half.x * 2.0, half.y * 2.0),
		"cells": pl.slice(grid_at, grid_at + grid_bytes), "surfaces": surfaces}


# A marker set's audio volumes, and with `nested` its emitters and the prefabs in it, into `e`, in the
# frame (`xf`, `scale`) the set is placed at: a marker at p stands at xf * (scale * p), as the native
# layout places a prefab's models (scene.cpp Frame::apply).
static func _collect(p_storage, set_sno: int, xf: Transform3D, scale: Vector3, depth: int, e: Dictionary, sets: Dictionary, nested: bool, custom := {}) -> void:
	if set_sno <= 0:
		return
	if not sets.has(set_sno):
		var rec := Records.of(p_storage, set_sno)
		sets[set_sno] = rec if (rec.get("tMarkerSet", []) as Array).any(_ours) else null      # (most sets hold none of it and are not kept)
	var ms = Gates.changed_record(p_storage, set_sno, sets[set_sno], custom)
	if ms == null:
		return
	for m in ms.get("tMarkerSet", []):
		if not (m is Dictionary):
			continue
		var t: Dictionary = m.get("transform", {}) if m.get("transform") is Dictionary else {}
		var q: Dictionary = t.get("q", {}) if t.get("q") is Dictionary else {}
		var rot := xf.basis.get_rotation_quaternion() * Quaternion(float(q.get("x", 0.0)), float(q.get("y", 0.0)), float(q.get("z", 0.0)), float(q.get("w", 1.0)))
		var pos := xf * (_vec(t.get("wp")) * scale)
		var sc := _vec(m.get("vecScale"), Vector3.ONE) * scale
		var sn = m.get("snoname")
		var base = m.get("ptBase")
		for b in (base if base is Array else []):
			if not (b is Dictionary):
				continue
			match String(b.get("__type", "")):
				"MarkerActorData":
					# a way into another world (the mine of quest 480289): for the walk of play (prologue.gd _world_watch)
					var way: Dictionary = Gates.portal_of(p_storage, b, _sno(sn))
					if int(way.get("world", -1)) > 0:
						way["position"] = pos
						way.merge({"set": set_sno, "id": int(m.get("nID", -1)), "sno": _sno(sn)})
						var own := _sno(ms.get("snoCampaignEnableCondition"))
						way["layers_if"] = [own] if own > 0 else []
						(e.portals as Array).append(way)
				"MarkerAudioVolumeData":
					var ctx := _sno(b.get("snoContext"))
					if ctx > 0:
						(e.volumes as Array).append({"position": pos, "rotation": rot, "half": sc, "shape": int(b.get("eAudioVolumeShape", 1)), "context": ctx, "weather": -1})
				"MarkerLevelAreaVolumeData":
					# a level area of its own inside the grid's (the hermit's hut, 462900): for the quests
					if _sno(b.get("snoLevelArea")) > 0:
						(e.level_areas as Array).append({"position": pos, "rotation": rot, "half": sc, "shape": int(b.get("eLevelAreaVolumeShape", 1)), "level_area": _sno(b.get("snoLevelArea"))})
				"MarkerObserverVolumeData":
					if _sno(b.get("snoObserver")) > 0:
						(e.observers as Array).append({"position": pos, "rotation": rot, "half": sc, "shape": int(b.get("eObserverVolumeShape", 0)),
							"observer": _sno(b.get("snoObserver")), "layers_if": [_sno(ms.get("snoCampaignEnableCondition"))].filter(func(c): return c > 0), "active_if": _sno(b.get("snoActivationCondition"))})
						Observers.know(p_storage, _sno(b.get("snoObserver")), _sno(b.get("snoActivationCondition")))
				"MarkerWeatherVolumeData":
					if int(b.get("fDisabled", 0)) != 0:
						continue
					var prox = b.get("ptProxData")
					for px in (prox if prox is Array else []):
						if px is Dictionary and String(px.get("__type", "")) == "BoxProximityData":
							(e.volumes as Array).append({"position": pos, "rotation": rot, "half": _vec(px.get("wvOBB")) * sc, "shape": 1,
								"context": _sno(b.get("snoAudioContext")), "weather": _sno(sn)})
				"MarkerAmbientSoundData":
					if nested and sn is Dictionary and int(sn.get("group", -1)) == AMBIENT_GROUP:
						(e.emitters as Array).append({"ambient": _sno(sn), "position": pos})
		if nested and depth < PREFAB_DEPTH and sn is Dictionary and int(sn.get("group", -1)) == MARKER_SET_GROUP:
			_collect(p_storage, _sno(sn), Transform3D(Basis(rot), pos), sc, depth + 1, e, sets, true,
				Gates.customized(base[0], custom) if base is Array and not (base as Array).is_empty() and base[0] is Dictionary else custom)


# Whether a marker may be one _collect looks at: a volume, a sound, a prefab, or a thing that may lead into another world.
static func _ours(m) -> bool:
	if not (m is Dictionary):
		return false
	if m.get("snoname") is Dictionary and int(m.snoname.get("group", -1)) == MARKER_SET_GROUP:
		return true
	return m.get("ptBase") is Array and (m.ptBase as Array).any(func(b): return b is Dictionary and (String(b.get("__type", "")) != "MarkerActorData" \
		or int(b.get("eGizmoType", -1)) == Gates.GIZMO_PORTAL))


# The changes a prefab's marker `m` of the native layout holds (world_gates.gd customized): from its layer, where that was
# read here (a baked layer is too large to read for them).
static func _changes_of(m: Dictionary, sets: Dictionary) -> Dictionary:
	var ms = sets.get(int(m.get("layer", -1)))
	if ms is Dictionary:
		for x in ms.get("tMarkerSet", []):
			if x is Dictionary and int(x.get("nID", -1)) == int(m.get("id", -2)):
				var base = x.get("ptBase")
				return Gates.customized(base[0]) if base is Array and not (base as Array).is_empty() and base[0] is Dictionary else {}
	return {}


# ---------------------------------------------------------------- where the hero stands

var foliage := preload("res://viewer/foliage_sound.gd").new()      # the trees' rush and the bushes' rustle
func setup(p_storage, data: Dictionary, p_hero: Node3D = null) -> void:
	storage = p_storage
	hero = p_hero
	chunks = []
	_volumes = []
	level_areas = []
	observers = []
	portals = []
	_emitters = []
	add(data)


# More chunks read later (scenes.gd reads on as the hero walks).
func add(data: Dictionary) -> void:
	if int(data.get("world_context", -1)) > 0:
		world_context = int(data.world_context)
	var more := 0
	var had := chunks.size()
	for e in data.get("chunks", []):
		var known := false   # a chunk let go and read again (scenes.gd reads them as the hero walks)
		for c in chunks:
			if int(e.scene) > 0 and int(c.scene) == int(e.scene) and (c.position as Vector3).is_equal_approx(e.position):
				known = true
		if known:
			continue
		more += 1
		var at := Transform3D(Basis(e.rotation as Quaternion), e.position)
		e["inv"] = at.affine_inverse()
		chunks.append(e)
		for v in e.volumes:
			var h: Vector3 = v.half
			var vat := at * Transform3D(Basis(v.rotation as Quaternion), v.position)
			_volumes.append({"inv": vat.affine_inverse(), "at": vat.origin, "half": h, "shape": int(v.shape), "context": int(v.context),
				"weather": int(v.weather), "size": absf(h.x * h.y * h.z)})
		for v in e.get("level_areas", []):
			var lat := at * Transform3D(Basis(v.rotation as Quaternion), v.position)
			level_areas.append({"inv": lat.affine_inverse(), "position": lat.origin, "half": v.half, "shape": int(v.shape), "level_area": int(v.level_area)})
		for v in e.get("observers", []):
			var oat := at * Transform3D(Basis(v.rotation as Quaternion), v.position)
			observers.append({"inv": oat.affine_inverse(), "half": v.half, "shape": int(v.shape), "size": absf(v.half.x * v.half.y * v.half.z),
				"observer": int(v.observer), "layers_if": v.layers_if, "active_if": int(v.active_if)})
		for w in e.get("portals", []):
			var way: Dictionary = (w as Dictionary).duplicate()
			way.position = at * (w.position as Vector3)
			portals.append(way)
		for m in e.emitters:
			_emitters.append({"ambient": int(m.ambient), "at": at * (m.position as Vector3), "next": []})
	_volumes.sort_custom(func(a, b): return float(a.size) < float(b.size))
	if report and had > 0 and more > 0:
		print("area sound: %d more chunks read as the hero walks (%d in all, %d audio volumes, %d emitters)" % [more, chunks.size(), _volumes.size(), _emitters.size()])


# The chunk a point is in: {"chunk", "local"}, or {}.
# A dungeon's tile says flGridSize 96 as the world's chunks do, though it is 32 m wide (Teg_Savanna_CN00_05): several
# hold the point by it, and the one whose ground (ptSurfaceGrid's box) is under it is meant.
func locate(p: Vector3) -> Dictionary:
	var first := {}
	for e in chunks:
		var g := float(e.grid_size)
		if g <= 0.0:
			continue
		var l: Vector3 = (e.inv as Transform3D) * p
		if l.x >= 0.0 and l.y >= 0.0 and l.x < g and l.y < g:
			if surface_in(e.surface, l) > 0:
				return {"chunk": e, "local": l}
			if first.is_empty():
				first = {"chunk": e, "local": l}
	return first


# The surface of a chunk's grid at a place in its frame, or -1: outside it, or none there.
static func surface_in(g: Dictionary, l: Vector3) -> int:
	if g.is_empty():
		return -1
	var mn: Vector2 = g.min
	var sz: Vector2 = g.size
	var col := int(floor((l.x - mn.x) / sz.x * int(g.cols)))
	var row := int(floor((l.y - mn.y) / sz.y * int(g.rows)))
	if col < 0 or row < 0 or col >= int(g.cols) or row >= int(g.rows):
		return -1
	var prim := (g.cells as PackedByteArray).decode_u16((row * int(g.cols) + col) * 2)
	var s: PackedInt32Array = g.surfaces
	return s[prim] if prim < s.size() else -1


static func _cell(grid: Dictionary, size: float, l: Vector3) -> int:
	if grid.is_empty() or size <= 0.0:
		return -1
	var sub := int(grid.sub)
	var x := clampi(int(floor(l.x / size * sub)), 0, sub - 1)
	var y := clampi(int(floor(l.y / size * sub)), 0, sub - 1)
	var i := int((grid.cells as PackedByteArray)[y * sub + x])
	var snos: PackedInt32Array = grid.snos
	return snos[i] if i < snos.size() else -1


# The volumes a point is in, smallest first.
func volumes_at(p: Vector3) -> Array:
	var out := []
	var q := p + Vector3(0, 0, VOLUME_RISE)
	for v in _volumes:
		var l: Vector3 = (v.inv as Transform3D) * q
		var h: Vector3 = v.half
		var inside := false
		if int(v.shape) == 2:
			inside = l.length() <= absf(h.x)
		else:
			inside = absf(l.x) <= absf(h.x) and absf(l.y) <= absf(h.y) and absf(l.z) <= absf(h.z)
		if inside:
			out.append(v)
	return out


# The level area at a point (source 6), or -1.
func area_at(p: Vector3) -> int:
	var at := locate(p)
	if at.is_empty():
		return -1
	var a := _cell(at.chunk.areas, float(at.chunk.grid_size), at.local)
	return a if a > 0 else int(at.chunk.spec_area)


# The surface (SurfaceDefinition, group 43) of the ground at a point, or -1 (step_sound.gd).
func surface_at(p: Vector3) -> int:
	var at := locate(p)
	return surface_in(at.chunk.surface, at.local) if not at.is_empty() else -1


# The weather of the inside the point is in (the snoname of the smallest MarkerWeatherVolumeData
# volume there), or -1: the area's own (prologue.gd _weather_place).
func weather_at(p: Vector3) -> int:
	for v in volumes_at(p):
		if int(v.weather) > 0:
			return int(v.weather)
	return -1


# The contexts that hold at a point, the one that wins first: [{"context", "from"}].
func stack_at(p: Vector3) -> Array:
	var out := []
	if override_context > 0:
		out.append({"context": override_context, "from": "quest phase"})
	var seen := {}   # a building's inside is several boxes with one context
	for v in volumes_at(p):
		if int(v.context) > 0 and not seen.has(int(v.context)):
			seen[int(v.context)] = true
			out.append({"context": int(v.context), "from": "weather volume" if int(v.weather) > 0 else "audio volume"})
	var at := locate(p)
	if not at.is_empty():
		var e: Dictionary = at.chunk
		var c := _cell(e.contexts, float(e.grid_size), at.local)
		if c > 0:
			out.append({"context": c, "from": "scene grid"})
		if int(e.scene_context) > 0:
			out.append({"context": int(e.scene_context), "from": "scene"})
		if int(e.spec_context) > 0:
			out.append({"context": int(e.spec_context), "from": "world chunk"})
		var area := area_at(p)
		if area > 0:
			var ctx := _sno(_record(area).get("snoAudioContext"))
			if ctx > 0:
				out.append({"context": ctx, "from": "level area %d" % area})
	if world_context > 0:
		out.append({"context": world_context, "from": "world"})
	return out


# Records kept for every place alike: read with the chunks by the worker (learn); one that is not known while the worker
# reads is left for later (`_missing`: who asked does not keep what came of it).
static var _records := {}
static var _records_lock := Mutex.new()
var _missing := false


static func _known_record(id: int):
	_records_lock.lock()
	var r = _records.get(id)
	_records_lock.unlock()
	return r


static func _read_record(p_storage, id: int) -> Dictionary:
	var had = _known_record(id)
	if had != null:
		return had
	var r = JSON.parse_string(p_storage.record_json(id)) if id > 0 else null
	var out: Dictionary = r if r is Dictionary else {}
	_records_lock.lock()
	_records[id] = out
	_records_lock.unlock()
	return out


func _record(id: int) -> Dictionary:
	if id > 0 and _known_record(id) == null and not Reading.may():
		_missing = true
		return {}
	return _read_record(storage, id)


# What plays at a point: {"stack", "area", "music", "music_from", "ambient", "ambient_from",
# "reverb", "reverb_from"} (record ids, -1 for none; *_from: the context that gave it).
func resolve(p: Vector3) -> Dictionary:
	var out := {"stack": stack_at(p), "area": area_at(p), "music": -1, "music_from": -1, "ambient": -1, "ambient_from": -1, "reverb": -1, "reverb_from": -1}
	for s in out.stack:
		var c := _record(int(s.context))
		for k in [["music", "snoMusic"], ["ambient", "snoAmbient"], ["reverb", "snoReverb"]]:
			if int(out[k[0]]) <= 0 and _sno(c.get(k[1])) > 0:
				out[k[0]] = _sno(c.get(k[1]))
				out[k[0] + "_from"] = int(s.context)
	return out


# A MusicDefinition as played: {"sound", "fade_out", "min", "cooldown"}.
func music_info(music: int) -> Dictionary:
	var r := _record(music)
	var tr: Dictionary = r.get("tDefaultEventTransition", {}) if r.get("tDefaultEventTransition") is Dictionary else {}
	return {"sound": _sno(r.get("tPlayEvent")), "fade_out": float(tr.get("flFadeoutTime", 0.0)), "states": WwiseMusic.states_of(r.get("ptStateValues")),
		"min": float(r.get("flMinimumDuration", 0.0)), "cooldown": float(r.get("flCooldownDuration", 0.0))}


# An AmbientSoundDefinition as played: {"background", "inner", "random": [{"sound", "radius": [a, b],
# "height": [a, b], "period": [a, b], "time"}]}; each range lowest first.
var _ambients := {}
func ambient_info(ambient: int) -> Dictionary:
	if _ambients.has(ambient):
		return _ambients[ambient]
	var r := _record(ambient)
	var out := {"background": _sno(r.get("snoBackground")), "inner": float(r.get("flBackgroundInnerRadius", 0.0)), "random": []}
	for x in r.get("tRandomSounds", []):
		if not (x is Dictionary) or _sno(x.get("snoSound")) <= 0:
			continue
		(out.random as Array).append({"sound": _sno(x.get("snoSound")), "radius": _range(x.get("tRadiusRange")), "height": _range(x.get("tHeightRange")),
			"period": _range(x.get("tPeriodRange")), "time": int(x.get("eTimeOfDay", 0))})
	if _known_record(ambient) != null:
		_ambients[ambient] = out
	return out


static func _range(v) -> Array:
	if v is Array and (v as Array).size() >= 2:
		return [minf(float(v[0]), float(v[1])), maxf(float(v[0]), float(v[1]))]
	return [0.0, 0.0]


# A SoundDefinition's facts: {"range": flMaxRange, "bank": snoSoundBankMetaData, "media":
# snoSoundBankMedia, "ambiguous": the bank has more than one streamed file, so SwStorage.sound_ogg's
# file 0 may be another sound's (see the head of this file)}.
var _sounds := {}
# How many of it at once within how many metres (0: no limit), and how soon again. Of 855 sounds met in play 70 have a count
# (unk_dc0bc5b, HYPOTHESIS by who has it: the steps and rustle of nearly every foe, 1 within 1 m; a flayer's cry 3 within 5 m).
static func limits_of(r: Dictionary) -> Dictionary:
	return {"most": int(r.get("unk_dc0bc5b", 0)), "apart": float(r.get("flSoundLimitRadius", 0.0)), "again": float(r.get("flCooldownDuration", 0.0))}


func sound_info(sound: int) -> Dictionary:
	if not _sounds.has(sound):
		var r := _record(sound)
		var bank := _sno(r.get("snoSoundBankMetaData"))
		var info := {"range": float(r.get("flMaxRange", 0.0)), "bank": bank, "media": _sno(r.get("snoSoundBankMedia")), "ambiguous": bank > 0}.merged(limits_of(r))
		if not Reading.may():
			return info      # whether the bank has a second file is looked at later
		info.ambiguous = bank > 0 and storage.has("base/child/%d-1" % bank)
		_sounds[sound] = info
	return _sounds[sound]


static func is_night(t: float) -> bool:
	return t >= NIGHT_FROM or t < NIGHT_TO


# ---------------------------------------------------------------- playing

var _streams := {}               # sound -> AudioStream, null (cannot be played), or "wait" (being read)
var _music: Array = []           # two AudioStreamPlayer: the track and the one fading out
var _music_now := -1             # MusicDefinition playing (or asked for)
var _music_sound := -1           # its tPlayEvent
var _music_gain := [0.0, 0.0]
var _music_want := [0.0, 0.0]
var _music_rate := [1.0, 1.0]    # gain per second
var _music_since := 0.0          # s the track has played
var _music_ended := {}           # MusicDefinition -> ticks (ms) when it was last stopped
var _amb: Array = []             # two AudioStreamPlayer, as the music's
var _amb_now := -1               # AmbientSoundDefinition
var _amb_sound := -1
var _amb_gain := [0.0, 0.0]
var _amb_want := [0.0, 0.0]
var _amb_next: Array = []        # s until each random sound of the ambience
var _shots: Array = []
var _mute_gain := 1.0
var _was_muted := false
var _music_level := 1.0          # as _mute_gain, but up while a cutscene's music plays
var _by_bank := false            # the music that plays is wwise_music.gd's (else the two players')
var _tick := 0.0


func _bus(name: String) -> String:
	return name if AudioServer.get_bus_index(name) >= 0 else "Master"


# The bus of the world's sounds (ambience, placed and random sounds, clips, steps): "World", sent
# to "SFX", so the place's reverb lies on them and not on the interface's sounds. Made when asked.
const WORLD_BUS := "World"
static func world_bus() -> String:
	if AudioServer.get_bus_index("SFX") < 0:
		return "Master"
	if AudioServer.get_bus_index(WORLD_BUS) < 0:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, WORLD_BUS)
		AudioServer.set_bus_send(i, "SFX")
	return WORLD_BUS


# ReverbDefinition {tAuxBus.uID, flAuxBusGain, ptStateValues[]}: the place's reverb. The game sends
# the sounds to that Wwise bus, whose effect is a convolution reverb (plugin 0x007f0003 in the Init
# bank) with a recorded room; neither the recording nor the plugin are read here. OURS: one Godot
# reverb on the world's bus for every place that names a reverb, its room from the rules
# (sound.reverb_*), its share times flAuxBusGain. The record's states go to the music's states.
var _reverb_now := -2
var _reverb_states := {}
func _want_reverb(reverb: int) -> void:
	if reverb == _reverb_now:
		return
	_reverb_now = reverb
	var r := _record(reverb) if reverb > 0 else {}
	_reverb_states = WwiseMusic.states_of(r.get("ptStateValues"))
	var bus := AudioServer.get_bus_index(world_bus())
	if bus <= 0:
		return
	var fx: AudioEffectReverb = null
	for i in AudioServer.get_bus_effect_count(bus):
		if AudioServer.get_bus_effect(bus, i) is AudioEffectReverb:
			fx = AudioServer.get_bus_effect(bus, i)
			AudioServer.set_bus_effect_enabled(bus, i, reverb > 0)
	if reverb <= 0:
		return
	if fx == null:
		fx = AudioEffectReverb.new()
		AudioServer.add_bus_effect(bus, fx)
	fx.dry = 1.0
	fx.wet = clampf(Rules.num("sound.reverb_wet", 0.12) * float(r.get("flAuxBusGain", 1.0)), 0.0, 1.0)
	fx.room_size = Rules.num("sound.reverb_room", 0.6)
	fx.damping = Rules.num("sound.reverb_damping", 0.5)
	if report:
		print("area sound: reverb %d (%s): bus %d, gain %.2f -> our reverb's share %.2f, states %s" % [reverb, _name(reverb),
			int(r.get("tAuxBus", {}).get("uID", 0)) if r.get("tAuxBus") is Dictionary else 0, float(r.get("flAuxBusGain", 1.0)), fx.wet, _reverb_states])


# ---------------------------------------------------------------- the weather's sound
# LevelAreaDefinition.snoWeather -> WeatherDefinition.hOptionalWeatherFields.snoSound (a field left
# out comes from snoParentWeather, weather.gd): a loop under the place's ambience
# (weather_FracturedPeaks_physical 270563: Play_Amb_FracPeaks_Weather_Snow 967171). snoThunder and
# RainSoundSurfaceSet.snoAmbient (rain by the ground) are not played: no weather here rains yet.
var _weather_player: AudioStreamPlayer = null
var _weather_sound := -2
var _weather_gain := 0.0
var _weather_of := {}            # level area -> its weather's snoSound
func weather_sound(area: int) -> int:
	if area <= 0:
		return -1
	if not _weather_of.has(area):
		var w := _sno(_record(area).get("snoWeather"))
		var f = Weather._merged(storage, w).get("hOptionalWeatherFields") if w > 0 else null
		if _known_record(area) == null or (w > 0 and not Weather.knows(w)):
			_missing = true
			return -1
		_weather_of[area] = _sno(f.get("snoSound")) if f is Dictionary else -1
	return int(_weather_of[area])


func _want_weather(sound: int) -> void:
	if sound == _weather_sound:
		return
	if _weather_player == null:
		_weather_player = AudioStreamPlayer.new()
		_weather_player.bus = world_bus()
		add_child(_weather_player)
	if sound > 0 and _weather_gain > 0.001:
		_weather_sound = -1   # the old one fades first (_process), then this is asked again
		return
	var stream = _stream(sound, true) if sound > 0 else null
	if sound > 0 and stream == null and _pending(sound):
		return
	_weather_sound = sound      # (one that cannot be played too: it was asked for again at every look, 1288 times in a run)
	if stream != null:
		_weather_player.stream = stream
		_weather_player.volume_db = -80.0
		_weather_player.play()
	if report and sound > 0:
		print("area sound: the weather's sound %d (%s)%s" % [sound, _name(sound), "" if stream != null else " (not played)"])


# ---------------------------------------------------------------- music and states from events
# TriggerEventMusic.snoMusic (a clip's effect group, clip_sound.gd) and the server's
# PlayMusicOverlayMessage.snoMusic (no server here: for our own rules to call): this music in place
# of the place's. OURS: for how long - MusicDefinition.flMinimumDuration, at least
# sound.music_event_hold seconds; the records give the start alone.
var _event_music := -1
var _event_music_until := 0
func play_music_event(music: int) -> void:
	if music <= 0 or WwiseMusic.storage_busy():
		return
	_event_music = music
	_event_music_until = Time.get_ticks_msec() + int(1000.0 * maxf(float(music_info(music).get("min", 0.0)), Rules.num("sound.music_event_hold", 60.0)))
	if report:
		print("area sound: music %d (%s) asked by an event, at %.1f s" % [music, _name(music), Time.get_ticks_msec() / 1000.0])
	_tick = 0.0


# TriggerEventSetAudioState.tAudioState {tGroup.uID, tValue.uID}: a Wwise state. Here it reaches
# the music alone (its playlists are chosen by states); it holds until the music record changes.
var _event_states := {}
func set_audio_state(group: int, value: int) -> void:
	if group == 0 or int(_event_states.get(group, 0)) == value:
		return
	_event_states[group] = value
	if report:
		print("area sound: audio state %d = %d set by an event" % [group, value])
	if _by_bank and _music_now > 0 and not WwiseMusic.storage_busy():
		var mi := music_info(_music_now)
		wwise.play(int(mi.sound), _states(mi.states))


# The states the music plays under: the reverb's, the music record's, then those set by events.
func _states(of_music: Dictionary) -> Dictionary:
	var out := _reverb_states.duplicate()
	out.merge(of_music, true)
	out.merge(_event_states, true)
	return out


func _ready() -> void:
	wwise = WwiseMusic.new()
	wwise.volume_db = MUSIC_DB
	wwise.bus = _bus("Music")
	add_child(wwise)
	for i in 2:
		var m := AudioStreamPlayer.new()
		m.bus = _bus("Music")
		add_child(m)
		_music.append(m)
		var a := AudioStreamPlayer.new()
		a.bus = world_bus()
		add_child(a)
		_amb.append(a)
	for i in SHOT_VOICES:
		var s := AudioStreamPlayer.new()
		s.bus = world_bus()
		add_child(s)
		_shots.append(s)


## One sound's stream read without a node: [stream or null, why it is null, a note for the log].
## _stream's own job is this, and a worker that reads the world calls it for the sounds wanted from
## the play's first frame (read_shot). `by_bank`, `guess_ok`: as _stream decides them.
static func read_stream(st, sound: int, loop: bool, music: bool, by_bank: bool, guess_ok: bool) -> Array:
	var ogg := PackedByteArray()
	var note := ""
	if by_bank and not music:      # the event's own takes and layers (a music's event leads to segments: wwise_music.gd)
		var whole := EventSound.read(st, sound, loop)
		if whole[0] != null:
			return whole
	if by_bank:
		var se := WwiseMusic.sound_event(st, sound)
		var bank := WwiseMusic.open(st, int(se.bank))
		var files := WwiseMusic.event_files(bank, int(se.event))
		if not files.is_empty():
			var f := int(files[randi() % files.size()])   # ours: one of them, kept for this sound
			ogg = st.bank_file_ogg(int(se.bank), f)
			note = "file %d of bank %d, one of %d the event names" % [f, int(se.bank), files.size()]
		elif not guess_ok:
			return [null, "the bank's event names no file", ""]
	if ogg.is_empty():
		ogg = st.sound_ogg(sound)
		if by_bank:
			note = "file 0 of its bank (the event's file is not read)"
	if ogg.is_empty():
		return [null, str(st.get_error()), ""]
	var stream := AudioStreamOggVorbis.load_from_buffer(ogg)
	if stream == null:
		return [null, "cannot parse ogg", ""]
	stream.loop = loop
	if music:
		# the cutscene player's own measure, not a second one (loaded here, not preloaded: this
		# file is also read by a check script without the game's scenes)
		var igc = load("res://viewer/igc_player.gd")
		if igc != null:
			stream.loop_offset = float(igc._lead_in(stream))
	return [stream, "", note]


## A one-shot sound's stream by its own record, as _stream would read it: for a worker, with the
## world. [stream or null, why, note]; null also for one that is not to be played (ambiguous).
static func read_shot(st, sound: int) -> Array:
	if sound <= 0:
		return [null, "no sound", ""]
	var r = JSON.parse_string(st.record_json(sound))
	var bank := _sno(r.get("snoSoundBankMetaData")) if r is Dictionary else -1
	var ambiguous: bool = bank > 0 and st.has("base/child/%d-1" % bank)
	var by_bank: bool = bank > 0 and st.has_method("bank_file_ogg")   # (wwise_music.gd can_play)
	var guess_ok: bool = not ambiguous or Rules.flag("sound.play_ambiguous_shots", false)
	if not by_bank and not guess_ok:
		return [null, "ambiguous, not played", ""]
	var got := read_stream(st, sound, false, false, by_bank, guess_ok)
	# what sound_info says of the record goes with the stream (take_streams keeps it): asked in play
	# it would be read from the storage on the main thread, perhaps beside the worker's read
	if got[0] != null and r is Dictionary:
		(got[0] as AudioStream).set_meta("sound_info", {"range": float(r.get("flMaxRange", 0.0)), "bank": bank,
			"media": _sno(r.get("snoSoundBankMedia")), "ambiguous": ambiguous}.merged(limits_of(r)))
	return got


## Streams read elsewhere (sound -> AudioStream, or null for one that cannot be played) are kept
## as if read here; one already here or being read stays.
func take_streams(streams: Dictionary) -> int:
	var n := 0
	for sound in streams:
		if not _streams.has(int(sound)):
			_streams[int(sound)] = streams[sound]
			n += 1
		if streams[sound] is AudioStream and (streams[sound] as AudioStream).has_meta("sound_info") and not _sounds.has(int(sound)):
			_sounds[int(sound)] = (streams[sound] as AudioStream).get_meta("sound_info")
	return n


# The sound as a stream: null while it is being read or when it cannot be played. `music`: looped,
# from its first sound on (igc_player.gd's _lead_in: a streamed track opens with silence).
func _stream(sound: int, loop: bool, music := false):
	if sound <= 0:
		return null
	if _streams.has(sound):
		var s = _streams[sound]
		return null if s is String else s
	if WwiseMusic.storage_busy():
		return null   # the sound's record is not read while the worker reads the storage: asked again
	var info := sound_info(sound)
	# a bank of streamed files: the bank's own event data names the file (wwise_music.gd)
	var by_bank: bool = int(info.bank) > 0 and wwise != null and wwise.can_play()
	var guess_ok: bool = not info.ambiguous or (play_ambiguous_loops if loop else play_ambiguous_shots)
	if not by_bank and not guess_ok:
		_streams[sound] = null
		return null
	var st = storage
	var work := func():
		var got := read_stream(st, sound, loop, music, by_bank, guess_ok)
		if by_bank and not music and got[0] != null:
			(got[0] as AudioStream).set_meta("bus", int(TalkSound.facts(st, sound).bus))      # (what states turn down: _shot)
		return got
	var done := func(r):
		_streams[sound] = r[0]
		if report and (r[0] == null or String(r[2]) != ""):
			print("area sound: sound %d (%s): %s" % [sound, storage.sno_info(sound).get("name", "?"), r[1] if r[0] == null else r[2]])
	if run_async.is_valid():
		if run_async.call(work, done):
			_streams[sound] = "wait"
		return null   # busy with another job: asked again at the next look
	done.call(work.call())
	return _streams[sound]


# Not read yet (asked for, or the worker was busy): the caller waits and asks again.
func _pending(sound: int) -> bool:
	return sound > 0 and (not _streams.has(sound) or _streams[sound] is String)


func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_work(dt)
	Steps.part("the places' sounds", t0)


func _work(dt: float) -> void:
	if storage == null:
		return
	_mute_gain = move_toward(_mute_gain, 0.0 if muted else 1.0, dt / MUTE_FADE)
	wwise.storage = storage
	wwise.run_async = run_async
	wwise.report = report
	var in_cutscene: bool = muted and cutscene_music > 0
	_music_level = move_toward(_music_level, 1.0 if (in_cutscene or not muted) else 0.0, dt / MUTE_FADE)
	wwise.level = _music_level
	# the music under a spoken line: down by the duck's dB over its fade-out, back over its fade-in
	if _duck == null:
		var st = storage
		var asked: bool = run_async.call(func(): return VoiceLines.duck(st), func(d):
			_duck = d
			if report:
				print("area sound: music under a voice: %s" % ("%.1f dB, %.1f s down, %.1f s back (Init bank, bus %d)" % [float(d.db), float(d.out), float(d.in), int(d.by)] if bool(d.found) else "no duck of the music bus in the Init bank"))) if run_async.is_valid() else false
		if asked:
			_duck = "wait"
		elif not run_async.is_valid():
			_duck = VoiceLines.duck(storage)
	if voice != null and muted:
		voice.stop()   # a cutscene says its own lines
	if _duck is Dictionary:
		var under: bool = voice != null and voice.speaking()
		if under:      # by the bus of the line's own sound; of one not known, as any voice
			var of_it: int = int((voice.sound as Dictionary).get("bus", 0))
			var gives: Dictionary = _duck if of_it == 0 else TalkSound.gives_way(_duck, of_it)
			if float(gives.db) < 0.0:
				_gave = gives
			under = float(gives.db) < 0.0
		if not _gave.is_empty():
			_duck_db = move_toward(_duck_db, float(_gave.db) if under else 0.0, dt * absf(float(_gave.db)) / maxf(float(_gave.out) if under else float(_gave.in), 0.001))
	wwise.volume_db = MUSIC_DB + _duck_db
	if not _line_sounds.is_empty():
		_say_sounds()
	_tick -= dt
	if _by_bank and _music_now > 0 and wwise.failed.has(int(music_info(_music_now).sound)):
		_by_bank = false   # the bank could not be followed: the next look plays it the old way
		_music_now = -1
	# the worker reads the storage: no record is read here meanwhile (wwise_music.gd storage_busy)
	# (asked for only when a look is due)
	var busy := WwiseMusic.storage_busy(_tick <= 0.0 or (_was_muted and not muted))
	if muted:
		_want_music(cutscene_music if in_cutscene else -1, true)
		if _was_muted != muted:
			# everything gives way; what holds here is looked up anew (and said anew) once this lifts
			_want_ambient(-1)
			_want_weather(-1)
			_last = {}
			if report:
				print("area sound: silent (a cutscene or a loading screen), at %.1f s" % (Time.get_ticks_msec() / 1000.0))
		# read ahead what will play here once this lifts (the bank, the first segment's files, the
		# ambience's background), so it starts at once and not after the files are decoded
		if not busy and _tick <= 0.0 and hero != null and is_instance_valid(hero) and not locate(hero.position).is_empty():
			_tick = CHECK_EVERY
			var ahead := resolve(hero.position)
			if int(ahead.music) > 0 and int(ahead.music) != cutscene_music and wwise.can_play():
				var mi := music_info(int(ahead.music))
				wwise.ready_for(int(mi.sound), mi.states)
			if int(ahead.ambient) > 0:
				_stream(int(ambient_info(int(ahead.ambient)).background), true)
	elif busy:
		pass   # the look waits for the worker
	elif (_tick <= 0.0 or _was_muted) and hero != null and is_instance_valid(hero):
		if _was_muted and report:
			print("area sound: sounding again, at %.1f s" % (Time.get_ticks_msec() / 1000.0))
		_tick = CHECK_EVERY
		_look(hero.position)
	_was_muted = muted or (busy and _was_muted)   # the first look after a silence comes once the worker is free
	_music_since += dt
	for i in 2:
		_music_gain[i] = move_toward(float(_music_gain[i]), float(_music_want[i]), dt * float(_music_rate[i]))
		_level(_music[i], float(_music_gain[i]), MUSIC_DB + _duck_db)
		_amb_gain[i] = move_toward(float(_amb_gain[i]), float(_amb_want[i]), dt / AMBIENT_FADE)
		_level(_amb[i], float(_amb_gain[i]), AMBIENT_DB)
	if _weather_player != null:
		_weather_gain = move_toward(_weather_gain, 1.0 if _weather_sound > 0 else 0.0, dt / AMBIENT_FADE)
		_level(_weather_player, _weather_gain, AMBIENT_DB)
	if not muted and not busy and hero != null and is_instance_valid(hero):
		_random_sounds(dt, hero.position)
		foliage.tick(self, dt, hero.position)


# A player's level from its gain (0-1); stopped once silent.
func _level(pl: AudioStreamPlayer, gain: float, db: float) -> void:
	var g := gain * _mute_gain
	if g <= 0.001:
		if pl.playing and gain <= 0.001:
			pl.stop()
		pl.volume_db = -80.0
	else:
		pl.volume_db = db + linear_to_db(g)


func _look(p: Vector3) -> void:
	if locate(p).is_empty() and not _last.is_empty():
		return   # no chunk read where the hero stands (it is still being read): what holds stays
	_missing = false
	var r := resolve(p)
	for k in ["music", "ambient", "reverb"]:
		if int(r[k]) > 0:
			_record(int(r[k]))
	var of_weather := weather_sound(int(r.area))
	if _missing:
		return   # a record of this place is not read yet: what holds stays, the next look asks again
	if report and (r.stack != _last.get("stack", []) or int(r.area) != int(_last.get("area", -2))):
		print("area sound: at %s level area %d (%s), contexts %s -> music %d (%s), ambience %d (%s), reverb %d (%s)" % [
			p.snapped(Vector3.ONE * 0.1), int(r.area), _name(int(r.area)), (r.stack as Array).map(func(s): return "%s %s" % [_name(int(s.context)), s.from]),
			int(r.music), _name(int(r.music)), int(r.ambient), _name(int(r.ambient)), int(r.reverb), _name(int(r.reverb))])
	_last = r
	if _event_music > 0 and Time.get_ticks_msec() >= _event_music_until:
		_event_music = -1
	_want_reverb(int(r.reverb))
	_want_music(_event_music if _event_music > 0 else int(r.music))
	_want_ambient(int(r.ambient))
	_want_weather(of_weather)
	_read_ahead()


# The music of the other places in the chunks that are read (their level areas' and their audio
# volumes' contexts) is read ahead, one a look, so walking into one changes the music at once.
var _ahead := {}                 # MusicDefinition -> true: asked for
func _read_ahead() -> void:
	if not wwise.can_play() or wwise.playing_sound() <= 0:
		return
	# ours: only what is within AHEAD_REACH of the hero (a chunk's centre, a volume's): the first
	# version took every context of every read chunk and read music of far lands ahead
	var contexts := {}
	var from: Vector3 = hero.position if hero != null and is_instance_valid(hero) else Vector3.INF
	for e in chunks:
		if (e.position as Vector3).distance_to(from) > AHEAD_REACH + float(e.grid_size) * 96.0:
			continue
		for a in Array((e.areas as Dictionary).get("snos", PackedInt32Array())) + [int(e.spec_area)]:
			if int(a) > 0:
				contexts[_sno(_record(int(a)).get("snoAudioContext"))] = true
	for v in _volumes:
		if (v.at as Vector3).distance_to(from) <= AHEAD_REACH:
			contexts[int(v.context)] = true
	for c in contexts:
		var m := _sno(_record(int(c)).get("snoMusic")) if int(c) > 0 else -1
		if m > 0 and not _ahead.has(m):
			_missing = false
			_record(m)
			if _missing:
				continue   # at a later look
			_ahead[m] = true
			var mi := music_info(m)
			if wwise.ready_for(int(mi.sound), mi.states) and report:
				print("area sound: music %d (%s) of a place near read ahead" % [m, _name(m)])
			return


# The cutscene asks for its music (igc_player.gd's music_through). `prepare`: only read ahead, so
# it starts on time. False when the bank's data does not lead to a track: the cutscene plays it itself.
func cutscene(music: int, prepare: bool) -> bool:
	if wwise == null or not wwise.can_play() or music <= 0:
		return false
	wwise.storage = storage
	wwise.run_async = run_async
	if WwiseMusic.storage_busy() and not _records.has(music):
		return false   # its record cannot be read now: the cutscene plays its music its own way
	var info := music_info(music)
	if not wwise.ready_for(int(info.sound), info.states, prepare):
		return false
	if not prepare:
		cutscene_music = music
	return true


# A conversation's line is said (quest_runner.gd's `line_voice`): its voice, the music under it. `how`: {"by", "ear": who says it and
# who hears it, "sound": the line is no voice but this sound (ConversationLineNode.fIsSFX)}.
func say_line(conv: int, node: int, how := {}) -> void:
	if muted or storage == null:
		return
	if int(how.get("sound", -1)) > 0:
		_line_sounds.append([int(how.sound), how.get("by"), Time.get_ticks_msec()])
		return
	if voice == null:
		voice = VoiceLines.new()
		add_child(voice)
	voice.storage = storage
	voice.run_async = run_async
	voice.report = report
	voice.say(conv, node, how.get("by"), how.get("ear"))


# The sounds of lines that are no voices, until they are read: one not there within 2 s (OURS) is dropped.
var _line_sounds := []
func _say_sounds() -> void:
	for e in _line_sounds.duplicate():
		var stream = _stream(e[0], false)
		if stream == null and _pending(e[0]) and Time.get_ticks_msec() - int(e[2]) < 2000:
			continue
		_line_sounds.erase(e)
		if stream == null:
			continue
		var reach := float(sound_info(e[0]).range)
		var far: float = (e[1] as Node3D).position.distance_to(hero.position) if is_instance_valid(e[1]) and hero != null else 0.0
		var gain := clampf(1.0 - far / reach, 0.0, 1.0) if reach > 0.0 else 1.0
		for pl: AudioStreamPlayer in _shots:
			if not pl.playing and gain > 0.01:
				pl.stream = stream
				pl.volume_db = SHOT_DB + linear_to_db(gain)
				pl.play()
				break


func _name(id: int) -> String:
	if id > 0 and WwiseMusic.storage_busy():
		return str(id)   # no storage call while the worker reads it
	return String(storage.sno_info(id).get("name", "?")) if id > 0 else "none"


func _want_music(music: int, force := false) -> void:
	if music == _music_now:
		return
	var now := music_info(_music_now) if _music_now > 0 else {}
	var next := music_info(music) if music > 0 else {}
	var sounding: bool = _by_bank or (_music[0] as AudioStreamPlayer).playing
	# MusicDefinition.flMinimumDuration: the track that plays stays this long
	if not force and _music_now > 0 and sounding and _music_since < float(now.get("min", 0.0)):
		return
	# by the bank's own data (wwise_music.gd): the event, the record's states, the bank's rules
	var by_bank: bool = music <= 0 or (wwise.can_play() and not wwise.failed.has(int(next.sound)))
	if by_bank and (_by_bank or music > 0):
		if music > 0 and _music_ended.has(music) and (Time.get_ticks_msec() - int(_music_ended[music])) / 1000.0 < float(next.cooldown):
			music = -1   # MusicDefinition.flCooldownDuration
			if _music_now <= 0:
				return
		var out := float(now.get("fade_out", 0.0)) if _music_now > 0 else 0.0
		if _music_now > 0:
			_music_ended[_music_now] = Time.get_ticks_msec()
		if _music_now > 0:
			_event_states = {}   # states set by events held for the music that was (a cutscene sets its state at 0 s, before its music is taken up here: kept)
		wwise.play(int(next.sound) if music > 0 else -1, _states(next.states) if music > 0 else {}, out if out > 0.0 else SILENT_FADE)
		if (_music[0] as AudioStreamPlayer).playing:   # the old way's track goes too
			_music_want[0] = 0.0
			_music_rate[0] = 1.0 / (out if out > 0.0 else SILENT_FADE)
			_music_sound = -1
		_by_bank = music > 0
		_music_now = music
		_music_since = 0.0
		if report:
			if music > 0:
				print("area sound: music %d (%s), event %s, states %s: by the bank's data" % [music, _name(music), _name(int(next.sound)), next.states])
			else:
				print("area sound: music off")
		return
	if _by_bank:   # the bank could not be followed after all: its player lets go, the old way takes over
		wwise.play(-1)
		_by_bank = false
	if music > 0 and int(next.sound) == _music_sound and (_music[0] as AudioStreamPlayer).playing:
		_music_now = music   # another record of the same track: it plays on
		return
	# MusicDefinition.flCooldownDuration: not again sooner than this after it stopped
	if music > 0 and _music_ended.has(music) and (Time.get_ticks_msec() - int(_music_ended[music])) / 1000.0 < float(next.cooldown):
		music = -1
		if _music_now <= 0:
			return
	var stream = _stream(int(next.sound), true, true) if music > 0 else null
	if music > 0 and stream == null and _pending(int(next.sound)):
		return   # being read: the old one plays until it is there
	# the old track out over its own tDefaultEventTransition.flFadeoutTime
	var fade := float(now.get("fade_out", 0.0)) if _music_now > 0 else 0.0
	if fade <= 0.0:
		fade = SILENT_FADE
	if _music_now > 0:
		_music_ended[_music_now] = Time.get_ticks_msec()
	_music.reverse()
	_music_gain.reverse()
	_music_want[1] = 0.0
	_music_rate[1] = 1.0 / fade
	_music_want[0] = 0.0
	_music_gain[0] = 0.0
	_music_now = music
	_music_sound = int(next.sound) if music > 0 and stream != null else -1
	if stream != null:
		var pl: AudioStreamPlayer = _music[0]
		pl.stream = stream
		pl.volume_db = -80.0
		pl.play(float((stream as AudioStreamOggVorbis).loop_offset))
		_music_want[0] = 1.0
		_music_rate[0] = 1.0 / fade   # ours: in as the old one goes out
		_music_since = 0.0
		if report:
			var mi := sound_info(_music_sound)
			print("area sound: music %d (%s), event %s, %.0f s%s, in over %.1f s" % [music, _name(music), _name(_music_sound), stream.get_length(),
				" (bank %s has several tracks: file 0 of it)" % _name(int(mi.bank)) if mi.ambiguous else "", fade])
	elif report and music > 0:
		print("area sound: music %d (%s) cannot be played" % [music, _name(music)])


func _want_ambient(ambient: int) -> void:
	if ambient == _amb_now:
		return
	var info := ambient_info(ambient) if ambient > 0 else {"background": -1, "random": []}
	var bg := int(info.background)
	var stream = _stream(bg, true) if bg > 0 else null
	if bg > 0 and stream == null and _pending(bg):
		return
	_amb_now = ambient
	_amb_next = (info.random as Array).map(func(x): return randf_range(0.0, float(x.period[1])))
	if bg == _amb_sound and bg > 0:
		return   # the same background under another record
	_amb.reverse()
	_amb_gain.reverse()
	_amb_want[1] = 0.0
	_amb_want[0] = 0.0
	_amb_gain[0] = 0.0
	_amb_sound = bg if stream != null else -1
	if stream != null:
		var pl: AudioStreamPlayer = _amb[0]
		pl.stream = stream
		pl.volume_db = -80.0
		pl.play()
		_amb_want[0] = 1.0
	if report:
		print("area sound: ambience %d (%s), background %s%s, %d random sounds" % [ambient, _name(ambient), _name(bg),
			"" if stream != null or bg <= 0 else " (not played)", (info.random as Array).size()])


# tRandomSounds of the ambience (round the hero) and of the placed emitters (at their markers).
func _random_sounds(dt: float, p: Vector3) -> void:
	var night := is_night(Weather.time_of_day())
	if _amb_now > 0:
		var rs: Array = ambient_info(_amb_now).random
		for i in mini(rs.size(), _amb_next.size()):
			_amb_next[i] = float(_amb_next[i]) - dt
			if float(_amb_next[i]) <= 0.0:
				_amb_next[i] = randf_range(float(rs[i].period[0]), float(rs[i].period[1]))
				_shot(rs[i], Vector3.ZERO, night)
	for e in _emitters:
		var rs: Array = ambient_info(int(e.ambient)).random
		if (e.next as Array).size() != rs.size():
			e.next = rs.map(func(x): return randf_range(0.0, float(x.period[1])))
		for i in rs.size():
			e.next[i] = float(e.next[i]) - dt
			if float(e.next[i]) <= 0.0:
				e.next[i] = randf_range(float(rs[i].period[0]), float(rs[i].period[1]))
				_shot(rs[i], (e.at as Vector3) - p, night)


# One random sound: `from` is where its centre lies from the hero (zero: round the hero himself).
func _shot(x: Dictionary, from: Vector3, night: bool) -> void:
	if (int(x.time) == 1 and night) or (int(x.time) == 2 and not night):
		return
	var sound := int(x.sound)
	var reach := float(sound_info(sound).range)
	var a := randf() * TAU
	var d := randf_range(float(x.radius[0]), float(x.radius[1]))
	var at := from + Vector3(cos(a) * d, sin(a) * d, randf_range(float(x.height[0]), float(x.height[1])))
	# ours: the level falls in a line to nothing at SoundDefinition.flMaxRange (the game's curve is Wwise's)
	# a sound with no range: heard round the hero, not from a marker far away (ours)
	var gain := (1.0 if from == Vector3.ZERO else 0.0) if reach <= 0.0 else clampf(1.0 - at.length() / reach, 0.0, 1.0)
	if _duck is Dictionary and not _event_states.is_empty():      # the bus it plays on may be lower in a state (a talk's)
		gain *= db_to_linear(TalkSound.state_db(_duck, int((_streams.get(sound) as AudioStream).get_meta("bus", 0)) if _streams.get(sound) is AudioStream else 0, _event_states))
	if gain <= 0.01:
		return
	var stream = _stream(sound, false)
	if stream == null:
		return
	for pl: AudioStreamPlayer in _shots:
		if not pl.playing:
			pl.stream = stream
			pl.volume_db = SHOT_DB + linear_to_db(gain * maxf(_mute_gain, 0.001))
			pl.play()
			return
