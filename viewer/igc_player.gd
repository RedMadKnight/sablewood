# S9 G6 (docs/10 M18): an in-game cutscene (IGC) played from its effect groups.
#
# An IGC is an EffectGroupDefinition (group 14, "IGC_<code>_Main" or "Conv_<conversation>") whose items
# start shot groups ("IGC_<code>_<shot>") after tConditions.tDelay. A shot adds objects at named
# locators (szSpawnLocatorName: the gbid_hash of "<code>_origin" or "<code>_origin_<shot>", eType 10
# markers in the scene's "(Cameras)" layer, scenes.gd `locators`), plays clips on them, and attaches
# the camera to a hardpoint of the camera rig (camera_rig 214045), whose one bone the shot's
# "IGC_<code>_camera_<shot>" clip moves. eAddType: 1 the player, 3 an actor already in the world
# (matched by its ActorDefinition), none: a new object.
#
# Played: AddObject (actors with an appearance), ActorPlayAnimation, AttachCamera,
# CameraChangeNearFarPlanes, PlayConversationLine (subtitles), ScreenFade. Not yet: particles,
# lights, weather, sounds, music, look-at turns, fades of groups, the animation's field of view.
extends Node

const CAMERA_HARDPOINT := 775886752   # the camera rig's hardpoint AttachCamera names in every IGC seen
const ClipAnim = preload("res://viewer/clip_anim.gd")
const IgcMat = preload("res://viewer/igc_materials.gd")
const Weather = preload("res://viewer/weather.gd")
const Lamps = preload("res://viewer/lamps.gd")
const PoseFollowerScript = preload("res://viewer/pose_follower.gd")
const MovieScript = preload("res://viewer/movie.gd")
const MovieSound = preload("res://viewer/movie_sound.gd")
const Rules = preload("res://viewer/rules.gd")
const HeroBody = preload("res://viewer/hero_body.gd")
const StateLooksScript = preload("res://viewer/state_looks.gd")
const ClothScript = preload("res://viewer/cloth_modifier.gd")
const MoreEffects = preload("res://viewer/more_effects.gd")
const Shakes = preload("res://viewer/shakes.gd")
const Records = preload("res://viewer/records.gd")
const Observers = preload("res://viewer/observers.gd")
const EffectCurves = preload("res://viewer/effect_curves.gd")
const AmbientScript = preload("res://viewer/ambient.gd")
const Crowds = preload("res://viewer/crowds.gd")
const NpcDyes = preload("res://viewer/npc_dyes.gd")
const WeatherSky = preload("res://viewer/weather_sky.gd")
const FogVolumes = preload("res://viewer/fog_volumes.gd")

signal line(speaker: String, text: String)   # "" when a line ends
signal finished

var storage
var world: Node3D               # scene space (Z up)
var camera_markers := {}        # hash -> {"at", "fov"} (scene space; scenes.gd)
var camera_paths := {}          # hash -> [Transform3D]
var locators := {}              # hash -> Transform3D (scene space)
var fallback := Transform3D.IDENTITY   # where an unknown locator stands (and logged)
var hero: Node3D = null         # hero.gd node, for eAddType 1
var hero_actor := -1
var veiled := []                # world actors hidden for the cutscene
var faded := []                 # props a FadeGroup event hid, shown again at the end
var _hero_faded := false        # a FadePlayers event hid the hero; shown again at the end
var _stood := {}                # those of the world a shot took -> [entry, their transform before it]: they go back there (stop)
var _taken := {}                # world actors a shot took for itself (eAddType 3): FadeMonsters leaves them
var ambient = null              # ambient.gd node, for eAddType 3
# The IGC's own stage: a second scene viewer (scenes.gd) showing the world the IGC was made in,
# e.g. IGC_POP_Temp. Its locators (pop_origin_1010, ...) place the shots that are not in the game's
# world; while such a shot's camera is on, the stage is shown in place of `view` (10 M18).
var view: Control = null        # the game's scene viewer
var stage: Control = null       # the stage's scene viewer, or null
# A cutscene has one home world: when its root record's origin locator is the stage's and not the
# game world's, a hash both worlds hold (IGC_POP's 1064635158: the stage's bare cave tile and the
# real cave, 0.8 m and 15 degrees apart, with the real one's rocks and bushes in the camera's way)
# is read from the stage.
var _stage_home := false


func _from_stage(h: int, mine: Dictionary, theirs: Dictionary) -> bool:
	return stage != null and h != 0 and theirs.has(h) and (_stage_home or not mine.has(h))


var hero_parent: Node = null
var shot_pick: Array = []         # for checks: window fractions whose meshes the picture names
var shot_at := -1.0             # for checks (--igc-shot=<s>,<png>): a picture of the window at that cutscene time, then quit
var shot_path := ""
# For checks without restarting (--igc-plan=<json>): {"shots": [{"t": s, "png": path, "pick":
# [[x, y]], "vary": [{"name": n, "set": {"<shader file>.<uniform>": v, "sprite_alpha": v}}]}]}.
# At each time the cutscene holds still and each variant's picture is taken (png + "_<name>");
# after the last time the game quits.
var plan: Array = []
var _held := false
var female := false
var hero_class := "Bar"
var view_camera: Camera3D = null
var shots_dir := ""              # for checks: a picture at each camera cut into this folder
# The field of view, degrees over the picture's height (between the bars). From the camera rig's clip
# (one value a key, fUseAnimationFieldOfView), a camera marker's aFOV, or CameraChangeFieldOfView.
# Checked on the game's frame of the opening's shot 1010 (1919 x 931): the clip's 22.9 degrees give
# 45 across, measured there about 43. 35: the events' own default, until the first camera.
var fov := 35.0
var _fov_of := -1               # the object whose clip gives the angle, -1: none
var _fov_track := {}            # CameraChangeFieldOfView: {t0, len, from, to}
var _cam_track := {}            # a camera marker or path under way: {t0, len, poses, first, last}
var camera_fix := Basis.IDENTITY  # turns the hardpoint's axes into Godot's camera axes (-Z forward)
# Ours, until the game's fade groups are read (FadeGroup events, eFadeMethod 4 roof parts): while
# the cutscene plays, world meshes starting this high over its origin, this near, are hidden, so a
# camera above a building sees in (rules cutscene.roof_cut_height, cutscene.roof_cut_radius).
static var CUT_HEIGHT: float = Rules.num("cutscene.roof_cut_height", 2.2)
static var CUT_RADIUS: float = Rules.num("cutscene.roof_cut_radius", 14.0)
var hidden := []

var prep := {}                  # what the worker read (prepare)
var t := 0.0
var next := 0
var playing := false
var objects := {}               # dwID -> {node, root, skel, player, actor, app, kind, until}
var camera: Camera3D = null
var fade_rect: ColorRect = null
var movie_rect: TextureRect = null   # a movie's frame over the picture (PlayMovie)
var movie = null                     # movie.gd, while one plays
var movie_from := 0.0
var _movie_sound: MovieSound = null
# ours: the game shows a cutscene in black bars, its picture about 2.06 : 1 (the user's frame of
# the opening, 1919 x 931); the camera's angle is the picture's, so the bars take off
# what a taller window would show above and below. Not in the data (no aspect field in any IGC type).
# Rule cutscene.picture_aspect.
static var PICTURE_ASPECT: float = Rules.num("cutscene.picture_aspect", 2.06)
var _bars: Array[ColorRect] = []


func _lay_bars() -> void:
	var size := get_viewport().get_visible_rect().size
	var h := maxf(0.0, (size.y - size.x / PICTURE_ASPECT) * 0.5)
	for i in _bars.size():
		var bar := _bars[i]
		if not is_instance_valid(bar):
			continue
		bar.position = Vector2(0, 0 if i == 0 else size.y - h)
		bar.size = Vector2(size.x, h)
var fade_from := Color(0, 0, 0, 0)
var fade_to := Color(0, 0, 0, 0)
var fade_t := 0.0
var fade_len := 0.0
var line_until := 0.0
var hero_was := {}
var stats := {"objects": 0, "clips": 0, "lines": 0, "cameras": 0, "missing_locator": 0, "skipped": 0}


static func _sno(v) -> int:
	if v is Dictionary and v.has("sno"):
		return int(v.sno)
	if v is float or v is int:
		return int(v)
	return -1


# Worker: the flattened timeline and everything it needs (GLBs, clips, hardpoints, texts).
static func prepare(p_storage, main_id: int, p_hero_actor: int, tex: int) -> Dictionary:
	var p := {"main": main_id, "events": [], "length": 0.0, "glbs": {}, "parts": {}, "clips": {}, "apps": {}, "hardpoints": {},
		"keys": {}, "skeletons": {}, "conv": -1, "texts": {}, "nodes": {}, "speakers": {}, "cloth": {}}
	_flatten(p_storage, main_id, 0.0, 0, p)
	# the IGC's stage: the world "IGC_<code>_Temp" its shots were made in, when there is one
	# scenery a shot places: marker sets (group 24, e.g. BG_POP_Mountains), their models
	p["sets"] = {}
	p["set_glbs"] = {}
	for e in p.events:
		var sn = e.ev.get("snoname")
		if String(e.type) != "AddObject" or not (sn is Dictionary) or int(sn.get("group", -1)) != 24:
			continue
		var ms := _sno(sn)
		if ms <= 0 or p.sets.has(ms):
			continue
		var ll: Dictionary = p_storage.marker_sets_layout(PackedInt32Array([ms]))
		p.sets[ms] = ll
		var ia: PackedInt32Array = ll.get("instances", PackedInt32Array())
		var il: PackedInt32Array = ll.get("looks", PackedInt32Array())
		for i in ia.size():
			var key := "%d:%d" % [ia[i], il[i]]
			if not p.set_glbs.has(key):
				var app := ia[i]
				var look := il[i]
				p.set_glbs[key] = Game.glb_cached("s_%d_%d_%d_%d" % [app, look, 0, tex], func(): return p_storage.model_glb(app, 0, look))
	p["stage_world"] = -1
	var code := String(p_storage.sno_info(main_id).get("name", "")).get_slice("_", 1)
	if String(p_storage.sno_info(main_id).get("name", "")).begins_with("IGC_") and code != "":
		for x in p_storage.toc_entries(48):
			if String(x.name) == "IGC_%s_Temp" % code:
				p.stage_world = int(x.id)
				break
	# in time order, by frames (30 a second); within a frame objects first, so that a clip or the
	# camera finds the object added with it
	for e in p.events:
		e["frame"] = int(floor(float(e.t) * 30.0 + 0.5))
	p.events.sort_custom(func(a, b):
		if a.frame != b.frame:
			return a.frame < b.frame
		var a_add: bool = a.type == "AddObject"
		var b_add: bool = b.type == "AddObject"
		if a_add != b_add:
			return a_add
		# within a frame, roots (no parent) before objects hung on them, so the parent is in
		# `objects` when a child (dwActorID) is added
		if a_add:
			var a_par := int(a.ev.get("dwActorID", 0))
			var b_par := int(b.ev.get("dwActorID", 0))
			if (a_par == 0) != (b_par == 0):
				return a_par == 0
		return false)
	# the conversation: the main group's, else "Conv_<name>" names it
	var conv := -1
	var r = JSON.parse_string(p_storage.record_json(main_id))
	if r is Dictionary:
		conv = _sno(r.get("snoConversation"))
	if conv <= 0:
		var nm := String(p_storage.sno_info(main_id).get("name", ""))
		if nm.begins_with("Conv_"):
			for x in p_storage.toc_entries(12):
				if String(x.name) == nm.trim_prefix("Conv_"):
					conv = int(x.id)
					break
	p.conv = conv
	# the conversation's voice bank: group 71 with the same name (CV5, docs/11_conversations.md)
	p.voice_bank = -1
	if conv > 0:
		var conv_name := String(p_storage.sno_info(conv).get("name", ""))
		for x in p_storage.toc_entries(71):
			if String(x.name) == conv_name:
				p.voice_bank = int(x.id)
				break
	if conv > 0:
		p.texts = p_storage.texts(conv)
		var c = JSON.parse_string(p_storage.record_json(conv))
		if c is Dictionary:
			_conv_nodes(c.get("arRootNodes", []), p.nodes)
		for id in p.nodes:
			var sp = p.nodes[id]
			if sp is Dictionary and sp.sno > 0 and not p.speakers.has(sp.sno):
				p.speakers[sp.sno] = String(p_storage.text(sp.sno, "Name"))
	# each shot's weather (AddObject of a group 47 WeatherDefinition, e.g. IGC_POP_Weather_1010)
	p.weathers = {}
	for e in p.events:
		if e.type == "AddObject" and e.ev.get("snoname") is Dictionary and int(e.ev.snoname.get("group", -1)) == 47:
			var w := _sno(e.ev.snoname)
			if w > 0 and not p.weathers.has(w):
				p.weathers[w] = _weather(p_storage, w)
	# actors: appearance, model, animation keys; the hero's keys too
	var actors := {}
	for e in p.events:
		if e.type == "AddObject":
			var add := int(e.ev.get("eAddType", 0))
			var a := p_hero_actor if add == 1 else _sno(e.ev.get("snoname"))
			if a > 0:
				actors[a] = true
	for a in actors:
		var info: Dictionary = p_storage.actor_animations(a)
		var app := int(info.get("appearance", -1))
		if int(p_storage.sno_info(a).get("group", -1)) != 1 or app <= 0:
			continue
		p.apps[a] = app
		p.keys[a] = info.get("animations", {})
		var mi: Dictionary = p_storage.model_info(app)
		p.hardpoints[app] = mi.get("hardpoints", [])
		p.skeletons[app] = mi.get("skeleton", [])
		if a != p_hero_actor and not p.glbs.has(app):
			if Rules.flag("igc.cloth", true):
				p.cloth[app] = HeroBody.load_cloth(p_storage, [{"appearance": app}])
			p.glbs[app] = Game.glb_cached("s_%d_0_0_%d" % [app, tex], func(): return p_storage.model_glb(app, 0, 0))
		# a generated NPC (its appearance an invisible base body, as scenes.gd reads the world's):
		# its parts' models in their dyes, worn on the base's skeleton in _add. Oswen, new in Conv_..._Cine_CPD,
		# was bones without a body. By the actor: two who share the base body each wear their own.
		if a != p_hero_actor and String(p_storage.sno_info(app).get("name", "")).ends_with("_invisible"):
			var its: Array = NpcDyes.dress(p_storage, a)
			p.parts[a] = its.map(func(part): return Game.glb_cached("s_%d_0_0_%d" % [int(part.appearance), tex] + NpcDyes.key_of(part),
				func(): return NpcDyes.model_of(p_storage, part, 0)))
			if Rules.flag("igc.cloth", true):
				p.cloth["of %d" % a] = HeroBody.load_cloth(p_storage, its)
	# crowds (AddObject of a group 172 CrowdDefinition: the people about IGC_AQS_*'s and IGC_T3_HAP_*'s speakers)
	p["crowds"] = {}
	var crowd_models := {}
	for e in p.events:
		if e.type == "AddObject" and e.ev.get("snoname") is Dictionary and int(e.ev.snoname.get("group", -1)) == Crowds.GROUP and _sno(e.ev.snoname) > 0 and not p.crowds.has(_sno(e.ev.snoname)):
			p.crowds[_sno(e.ev.snoname)] = Crowds.read(p_storage, _sno(e.ev.snoname), func(app: int, part := {}) -> PackedByteArray:
				return Game.glb_cached("s_%d_0_0_%d" % [app, tex] + (NpcDyes.key_of(part) if not part.is_empty() else ""),
					func(): return NpcDyes.model_of(p_storage, part, 0) if not part.is_empty() else p_storage.model_glb(app, 0, 0)), crowd_models)
	# volumes of fog (AddObject of a group 76 FogVolumeDefinition, docs/09 W12)
	p["fogs"] = {}
	for e in p.events:
		if e.type == "AddObject" and e.ev.get("snoname") is Dictionary and int(e.ev.snoname.get("group", -1)) == FogVolumes.GROUP and _sno(e.ev.snoname) > 0:
			p.fogs[_sno(e.ev.snoname)] = FogVolumes.of_record(JSON.parse_string(p_storage.record_json(_sno(e.ev.snoname))), float(e.ev.get("flScale", 1.0)))
	# its lights: the definitions of those that bring none of their own, and the pictures thrown
	p["lights"] = {}
	p["thrown"] = {}
	for e in p.events:
		if e.type != "AddObject" or not (e.ev.get("snoname") is Dictionary) or int(e.ev.snoname.get("group", -1)) != EffectLights.GROUP:
			continue
		var id := _sno(e.ev.snoname)
		if id > 0 and (e.ev.get("ptLightInstanceData", []) as Array).is_empty() and not p.lights.has(id):
			var lr = JSON.parse_string(p_storage.record_json(id))
			p.lights[id] = lr.get("tInstanceData") if lr is Dictionary else null
		var pic := _projected(e.ev, p.lights.get(id))
		if pic > 0 and not p.thrown.has(pic) and Rules.flag("cutscene.light_pictures", true):
			var img: Image = StateLooksScript._rgba(p_storage, pic)
			if img != null and not img.is_empty():
				p.thrown[pic] = ImageTexture.create_from_image(img)
	# trails, ropes, shakes, forces, and the fades and other looks of its objects (more_effects.gd)
	p["more"] = {}
	var who := {}      # object number -> its appearance
	for e in p.events:
		var m := MoreEffects.of_event(e.ev)
		if e.type == "AddObject" and m.is_empty():
			who[int(e.ev.get("dwID", -1))] = int(p.apps.get(p_hero_actor if int(e.ev.get("eAddType", 0)) == 1 else _sno(e.ev.get("snoname")), -1))
		if not _is_more(m):
			continue
		e["more"] = m
		var app := int(who.get(int(m.object) if int(m.get("object", 0)) > 0 else int(e.on.get("id", 0)), -1))
		e["more_key"] = MoreEffects.key(m) + ("@%d" % app if m.kind == "look" else "")
		if not p.more.has(e.more_key):
			p.more[e.more_key] = MoreEffects.read(p_storage, m, app)
	# the movies the cutscene plays (PlayMovie: the dream flashes at the end of IGC_POP_Main), read
	# once into a cache of frames (movie.gd); one that cannot be had is left out
	p["movies"] = {}
	for e in p.events:
		if String(e.type) == "PlayMovie":
			var mv := _sno(e.ev.get("snoMovie"))
			if mv > 0 and not p.movies.has(mv):
				var mi2: Dictionary = MovieScript.ensure(p_storage, mv)
				if not mi2.is_empty():
					p.movies[mv] = mi2
					mi2["with"] = MovieSound.read(p_storage, mv)      # its sound and subtitles
	# clips per (animation, appearance); an object number names the latest object added with it
	# (shots reuse the numbers)
	var owner := {}   # dwID -> actor
	var by_name := {}  # IGC clip name -> id, read when first needed
	for e in p.events:
		if e.type == "AddObject":
			var add := int(e.ev.get("eAddType", 0))
			owner[int(e.ev.get("dwID", -1))] = p_hero_actor if add == 1 else _sno(e.ev.get("snoname"))
			continue
		if e.type != "ActorPlayAnimation":
			continue
		var a := int(owner.get(int(e.ev.get("dwActorID", -1)), -1))
		if not p.apps.has(a):
			continue
		var anim := _sno(e.ev.get("snonameAnim"))
		var an := String(e.ev.snonameAnim.get("name", "")) if e.ev.get("snonameAnim") is Dictionary else ""
		if an.begins_with("AnimKey_"):
			anim = int((p.keys[a] as Dictionary).get(an, -1))
			if anim <= 0 and an.begins_with("AnimKey_IGC_") and a == p_hero_actor:
				# not in the hero's anim set: the clip named for the class and sex,
				# AnimKey_IGC_pop1010 -> IGC_POP_t3barbarianm_1010 (found in the files)
				var tail := an.trim_prefix("AnimKey_IGC_")
				var digits := tail.lstrip("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
				var igc_code := tail.trim_suffix(digits).to_upper()
				var want := "IGC_%s_t3%s_%s" % [igc_code, String(p_storage.sno_info(a).get("name", "")).to_lower(), digits]
				if by_name.is_empty():
					for x in p_storage.toc_entries(6):
						if String(x.name).begins_with("IGC_"):
							by_name[String(x.name)] = int(x.id)
				anim = int(by_name.get(want, -1))
		e["anim"] = anim
		e["perm"] = _permutation(e.ev, p_storage, anim)
		var key := "%d:%d:%d" % [anim, int(p.apps[a]), int(e.perm)]
		if anim > 0 and not p.clips.has(key):
			p.clips[key] = p_storage.animation_clip(anim, int(p.apps[a]), int(e.perm))
	return p


# Whether more_effects.gd plays it in a film; the picture's colour, the ends and the camera are the film's own.
static func _is_more(m: Dictionary) -> bool:
	return not m.is_empty() and not (m.kind in ["screen", "end", "camera", "light"])


# Which of an animation's ptPermutations an ActorPlayAnimation plays: nPermutationIndex (0 in 3,558, 1 to 14 in 175), or any with
# fRandomPermutation (16,014, with the index -1).
static func _permutation(ev: Dictionary, p_storage, anim: int) -> int:
	var want := int(ev.get("nPermutationIndex", -1))
	if want == 0 or anim <= 0:
		return 0
	var n := (Records.of(p_storage, anim).get("ptPermutations", []) as Array).size()
	if n < 2:
		return 0
	return want if want > 0 and want < n else randi() % n if want < 0 and int(ev.get("fRandomPermutation", 0)) != 0 else 0


# eAnimBlendTimeMode. HYPOTHESIS: 0 the animation's own time (AnimPermutation.dwBlendTime), 1 the event's flOverriddenBlendTime (the 270
# with one of their own have it), 2 none (its time is 0 in 2,696 of 2,780). OURS: a clip at the very beginning of a shot comes in at once.
static func blend_time(ev: Dictionary, clip: Dictionary) -> float:
	match int(ev.get("eAnimBlendTimeMode", 0)):
		1: return float(ev.get("flOverriddenBlendTime", 0.0))
		2: return 0.0
	var delay := float((ev.get("tConditions", {}) as Dictionary).get("tDelay", 0.0))
	return maxf(0.0, float(clip.get("blend", 0.0))) if delay > AT_ONCE and Rules.flag("anim.blend_by_files", true) else 0.0


const AT_ONCE := 0.05      # s, ours


# `on`: the object the group is played on, {id (dwActorID of the event that adds it), point}; {} on none.
static func _flatten(p_storage, id: int, t0: float, depth: int, p: Dictionary, on := {}) -> void:
	var js: String = p_storage.record_json(id)
	if js == "":
		p["unreadable"] = int(p.get("unreadable", 0)) + 1   # e.g. a shot not in this build's storage
		return
	var r = JSON.parse_string(js)
	if not (r is Dictionary):
		return
	var dur := float(r.get("flDuration", 0.0))
	p.length = maxf(p.length, t0 + dur)
	if not p.has("origins"):
		p["origins"] = {}
	p.origins[id] = int(r.get("szOriginLocatorName", 0))   # where its objects without a locator stand
	for item in r.get("ptEffects", []):
		for ev in item.get("tMsgTriggeredEvents", {}).get("ptTriggerEvent", []):
			var type := String(ev.get("__type", "")).trim_prefix("TriggerEvent")
			# muted events do not play, bMuteExternal's neither: over the game's 1180 IGC groups a
			# shot with muted or externally muted cameras is left with one camera
			var cond: Dictionary = ev.get("tConditions", {})
			if int(cond.get("bMute", 0)) != 0 or int(cond.get("bMuteExternal", 0)) != 0:
				p["muted"] = int(p.get("muted", 0)) + 1
				continue
			var d := float(ev.get("tConditions", {}).get("tDelay", 0.0))
			if type == "AddEffectGroup" and depth < 4:
				var g := _sno(ev.get("snoEffectGroup"))
				if g > 0:
					var to := int(ev.get("dwActorID", 0)) if ev.get("dwActorID") != null else 0
					var links = ev.get("tHardpointLinks")
					var point := int((links[0].get("tInfo", {}) as Dictionary).get("dwHash", 0)) if links is Array and not (links as Array).is_empty() and links[0] is Dictionary else 0
					_flatten(p_storage, g, t0 + d, depth + 1, p, {"id": to, "point": point} if to > 0 else on)
				continue
			p.events.append({"t": t0 + d, "type": type, "ev": ev, "shot_end": t0 + dur, "shot": id, "on": on})


static func _conv_nodes(list: Array, out: Dictionary) -> void:
	var idx := [0]   # the Line nodes in tree order = the conversation bank's sample index
	_conv_walk(list, out, idx)


static func _conv_walk(list: Array, out: Dictionary, idx: Array) -> void:
	for n in list:
		if n is Dictionary:
			var is_line := String(n.get("__type", "")) == "ConversationLineNode"
			var sound := _sno(n.get("snoSoundOverride"))
			var line_index := -1
			if is_line:
				line_index = idx[0]
				idx[0] += 1
			else:
				# a line set's voice and sample index are on its first child line node
				for c in n.get("arChildNodes", []):
					if c is Dictionary and String(c.get("__type", "")) == "ConversationLineNode":
						sound = _sno(c.get("snoSoundOverride"))
						line_index = idx[0]
						break
			out[int(n.get("dwNodeID", -1))] = {"sno": _sno(n.get("snoSpeaker")),
				"name": String(n.snoSpeaker.get("name", "")) if n.get("snoSpeaker") is Dictionary else "",
				"sound": sound, "line": line_index}
			_conv_walk(n.get("arChildNodes", []), out, idx)


# A model of the cutscene, read once (its glTF parsed into nodes) and copied for each object that
# shows it: read anew at each shot, the horse alone held the picture still for 0.4 s at every cut
# while the sound ran on. start() reads them all before the first frame.
var _models := {}   # appearance -> Node3D (null: none)
var _no_shadows := false   # plan "all_shadows": false (a measure of what the shadows cost)
var _last_us := 0   # when the last frame ran (Time.get_ticks_usec), 0: none yet
var _last_frame := ""   # what the last frame's events cost
func _model(app: int) -> Node3D:
	if _models.has(app):
		return _models[app]
	var scene: Node3D = null
	var glb: PackedByteArray = prep.glbs.get(app, PackedByteArray())
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if not glb.is_empty() and doc.append_from_buffer(glb, "", state) == OK:
		scene = doc.generate_scene(state)
		Game.share_textures(scene)
		for c in scene.get_children():
			if c is Node3D:
				(c as Node3D).transform = Transform3D.IDENTITY   # model space (Z up), as scenes.gd does
		_drift_cards(scene)   # drifting snow cards with their own material
		_vat_meshes(scene)    # vertex animation texture effects (the torch fires)
		_cut_outs(scene)      # on the template: its copies share the materials
		_unlit_wanted(scene)
	_models[app] = scene
	return scene


# The cloth of a film's own actors moves as the world's does (docs/07 A10): `worn` is what hero_body.gd load_cloth gave for the body and
# each of its parts, `which` of them it is. OURS: rule igc.cloth, whether it does.
func _hang_cloth(scene: Node3D, worn: Array, which: int) -> void:
	if which >= worn.size() or (worn[which] as Array).is_empty():
		return
	var skels := scene.find_children("*", "Skeleton3D", true, false)
	for pc in worn[which] if not skels.is_empty() else []:
		var m = ClothScript.new()
		m.setup(pc[0], skels[0], pc[1])
		skels[0].add_child(m)
		stats["cloth"] = int(stats.get("cloth", 0)) + 1


# One put in another place at once: its cloth starts from the pose there.
func _cloth_anew(body) -> void:
	if body is Node and is_instance_valid(body):
		for m in MoreEffects.BodyEvents.cloth_of(body):
			m.reset()


# A generated NPC's parts on its base skeleton (ambient.gd _wear does the same for the world's):
# each part's model follows the base's bones by name. The parts' scenes are built once per cutscene.
var _part_models := {}
func _wear_parts(scene: Node3D, actor: int) -> void:
	var glbs: Array = prep.get("parts", {}).get(actor, [])
	if glbs.is_empty():
		return
	var base := scene.find_children("*", "Skeleton3D", true, false)
	if base.is_empty():
		return
	if not _part_models.has(actor):
		var made := []
		for glb in glbs:
			var doc := GLTFDocument.new()
			var state := GLTFState.new()
			if (glb as PackedByteArray).is_empty() or doc.append_from_buffer(glb, "", state) != OK:
				continue
			var ps := doc.generate_scene(state)
			Game.share_textures(ps)
			for c in ps.get_children():
				if c is Node3D:
					(c as Node3D).transform = Transform3D.IDENTITY   # model space, as _model
			ps.set_meta("part", glbs.find(glb))
			made.append(ps)
		_part_models[actor] = made
	for tpl in _part_models[actor]:
		var part: Node3D = (tpl as Node3D).duplicate()
		var own := part.find_children("*", "Skeleton3D", true, false)
		if own.is_empty():
			part.free()
			continue
		scene.add_child(part)
		var follow = PoseFollowerScript.new()
		part.add_child(follow)
		follow.setup(base[0], own[0])
		_hang_cloth(part, prep.get("cloth", {}).get("of %d" % actor, []), int(tpl.get_meta("part", 0)))


func start(p: Dictionary) -> void:
	# the world's actors keep out of the cutscene (the wargs by the road stood in every shot set in
	# the world); those the cutscene takes (eAddType 3) show again in _add
	if ambient != null:
		for a in ambient.actors:
			if (a.node as Node3D).visible:
				(a.node as Node3D).visible = false
				veiled.append(a.node)
	prep = p
	Shakes.film = true
	_extra = []
	fov = 35.0
	_fov_of = -1
	_fov_track = {}
	_cam_track = {}
	for m in _models.values():
		if m != null:
			(m as Node).free()
	_models.clear()
	for arr in _part_models.values():
		for m in arr:
			(m as Node).free()
	_part_models.clear()
	var t_us := Time.get_ticks_usec()
	for app in (p.glbs as Dictionary):
		_model(int(app))
	# what the shots add, read now and not at their cuts: the sets' models, the particles (the shots'
	# and the actors' own) with their sprites
	for key in (p.get("set_glbs", {}) as Dictionary):
		_set_template(String(key))
	_crowds_let_go()
	for id in p.get("crowds", {}):
		_crowds_made[id] = _crowd(p.crowds[id])
	if view != null and view.has_method("warm_particle"):
		for e in p.events:
			if String(e.type) != "AddObject" or not (e.ev.get("snoname") is Dictionary):
				continue
			if int(e.ev.snoname.get("group", -1)) == 27:
				_warm(int(e.ev.snoname.sno))
			elif int(e.ev.get("eAddType", 0)) != 1 and (p.glbs as Dictionary).has(int((p.apps as Dictionary).get(_sno(e.ev.snoname), -1))):
				for ap in _actor_particles(_sno(e.ev.snoname)):
					_warm(int(ap[0]))
	for e in p.events:
		if String(e.type) == "SetIGCMusic" and _sno(e.ev.get("snoMusic")) > 0:
			_music(_sno(e.ev.get("snoMusic")))
		elif _is_sound(e):
			_sound(_sno(e.ev.snoname))
	_voices.clear()
	_built.clear()
	if int(p.get("voice_bank", -1)) > 0:
		for e in p.events:
			if String(e.type) == "PlayConversationLine":
				var li := int((p.nodes as Dictionary).get(int(e.ev.get("dwConversationNodeID", -1)), {}).get("line", -1))
				if li >= 0 and not _voices.has(li):
					_voice(int(p.voice_bank), li)
	# the clips, built on the models read above (the hero's on the hero): each object's clip, by
	# the object's appearance as its AddObject gives it
	var app_of := {}   # object id -> appearance
	for e in p.events:
		var ev: Dictionary = e.ev
		if String(e.type) == "AddObject":
			var add := int(ev.get("eAddType", 0))
			var actor := hero_actor if add == 1 else _sno(ev.get("snoname"))
			app_of[int(ev.get("dwID", -1))] = int((p.apps as Dictionary).get(actor, -1))
		elif String(e.type) == "ActorPlayAnimation":
			var app := int(app_of.get(int(ev.get("dwActorID", -1)), -1))
			var key := "%d:%d" % [int(e.get("anim", -1)), app]
			var clip: Dictionary = (p.clips as Dictionary).get(key, {})
			if _built.has(key) or clip.is_empty() or int(clip.get("keys", 0)) == 0:
				continue
			var root: Node = _models.get(app)
			if root == null and hero != null and app == int((p.apps as Dictionary).get(hero_actor, -2)):
				root = hero.get("model")
			var sk := root.find_children("*", "Skeleton3D", true, false) if root != null else []
			if not sk.is_empty():
				_built[key] = ClipAnim.build(clip, root, sk[0])
	print("igc: %d models, %d lines, %d clips read in %.1f s" % [_models.size(), _voices.size(), _built.size(), (Time.get_ticks_usec() - t_us) / 1e6])
	_last_us = 0
	t = 0.0
	next = 0
	playing = true
	print("igc: %d (%s), %d events, %.1f s, %d actors, %d clips, conversation %d, %d groups unreadable, %d events muted" % [p.main,
		storage.sno_info(int(p.main)).get("name", "?"), (p.events as Array).size(), p.length, (p.apps as Dictionary).size(),
		(p.clips as Dictionary).size(), p.conv, int(p.get("unreadable", 0)), int(p.get("muted", 0))])
	# an unknown locator (a shot's own, e.g. "pop_origin_1010", kept only in the IGC's authoring
	# world) stands at the IGC's first known one (ours)
	var root_origin := int((p.get("origins", {}) as Dictionary).get(int(p.main), 0))
	_stage_home = stage != null and root_origin != 0 and (stage.locators as Dictionary).has(root_origin) and not locators.has(root_origin)
	print("igc: root origin locator %d, home world: %s" % [root_origin, "stage" if _stage_home else "game"])
	for e in p.events:
		var h := int(e.ev.get("szSpawnLocatorName", 0)) if String(e.type) == "AddObject" else 0
		if h != 0 and locators.has(h) and not _from_stage(h, locators, stage.locators if stage != null else {}):
			fallback = locators[h]
			print("igc: origin locator %d at %s" % [h, fallback.origin.snapped(Vector3.ONE * 0.1)])
			break
	# G7: the cutscene's own fade groups (TriggerEventFadeGroup, the inn's walls and roof) run as
	# events; the snow lying on the roof is in no group, so our roof cut over the origin stays too
	var fades := (p.events as Array).filter(func(e): return String(e.type) == "FadeGroup").size()
	if fades > 0 and view != null:
		print("igc: %d fade group events; groups known %s" % [fades, (view.fade_nodes as Dictionary).keys()])
	_cut_roofs(fallback.origin)
	if stage != null:
		print("igc: stage world with %d locators" % (stage.locators as Dictionary).size())
		# the stage's drifting snow cards (vfx_actor_blend_uber materials) with their own material
		var t0 := Time.get_ticks_msec()
		var cards := _drift_cards(stage.world as Node)
		print("igc: %d snow cards on the stage drawn from their material (%d ms)" % [cards, Time.get_ticks_msec() - t0])
	if hero != null:
		hero_parent = hero.get_parent()
		hero_was = {"transform": hero.transform, "controlled": hero.get("controlled")}
		hero.set("controlled", false)
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	movie_rect = TextureRect.new()
	movie_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	movie_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	movie_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	movie_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	movie_rect.visible = false
	layer.add_child(movie_rect)
	fade_rect = ColorRect.new()
	fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade_rect.color = Color(0, 0, 0, 0)
	layer.add_child(fade_rect)
	for i in 2:
		var bar := ColorRect.new()
		bar.color = Color.BLACK
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(bar)
		_bars.append(bar)
	_lay_bars()


# A particle read ahead by the view; those it had not read before are the cutscene's (release).
var _warmed := []
func _warm(particle: int) -> void:
	if not (view.particle_defs as Dictionary).has(particle):
		_warmed.append(particle)
	view.warm_particle(particle)


# Hides the world's meshes over `at` (scene space): roofs and upper floors (ours, see CUT_HEIGHT).
func _cut_roofs(at: Vector3) -> void:
	var inv := world.global_transform.affine_inverse()
	for n in world.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if not mi.visible or mi.mesh == null:
			continue
		var box: AABB = (inv * mi.global_transform) * mi.get_aabb()
		var c := box.get_center()
		if Vector2(c.x - at.x, c.y - at.y).length() > CUT_RADIUS + box.size.length() * 0.5:
			continue
		if box.position.z > at.z + CUT_HEIGHT:
			mi.visible = false
			hidden.append(mi)
	print("igc: %d meshes over the origin hidden" % hidden.size())


func _process(dt: float) -> void:
	_unlit_step()
	if movie != null and movie_rect != null:
		if movie.show(t - movie_from):
			movie_rect.texture = movie.texture
			movie_rect.visible = true
			if _movie_sound != null:
				_movie_sound.tick(t - movie_from)
		else:
			_end_movie_sound()
			movie.close()
			movie = null
			movie_rect.visible = false
	if playing and not _bars.is_empty():
		_lay_bars()
	if shot_at >= 0.0 and playing and t >= shot_at:
		shot_at = -1.0
		_check_shot()
	_step_lights()
	for id in _key_tracks.keys():
		if objects.has(id) and (objects[id] as Dictionary).get("node") is Node3D:
			_key_pose(objects[id].node, _key_tracks[id])
		elif t > float(_key_tracks[id].until):
			_key_tracks.erase(id)
	for id in _key_values:
		var root = (objects.get(id, {}) as Dictionary).get("root")
		if root is Node and is_instance_valid(root):
			stats["surfaces by keys"] = int(stats.get("surfaces by keys", 0)) + LaidValues.play_keys(storage, root, _key_values[id], t)
	if not plan.is_empty() and playing and not _held and t >= float(plan[0].get("t", 0.0)):
		_held = true
		_plan_shot(plan.pop_front())
	if not playing or _held:
		_last_us = 0
		return
	# the cutscene's clock: real time, as the music and voices run, not the frame's delta (Godot cuts
	# a long frame's delta to about 0.14 s, so each stall left the picture behind the sound)
	var now := Time.get_ticks_usec()
	var real := dt if _last_us == 0 else minf((now - _last_us) / 1e6, 0.5)
	_last_us = now
	if real > 0.05:
		print("igc: hitch: %.0f ms ending at %.2f s, after %s" % [real * 1000.0, t + real, _last_frame])
	_last_frame = ""
	t += real
	var events: Array = prep.events
	# a frame's events: objects first, so that a clip or the camera finds its object
	var due := []
	while next < events.size() and float(events[next].t) <= t:
		due.append(events[next])
		next += 1
	for pass_add in [true, false]:
		for e in due:
			if (String(e.type) == "AddObject" and not e.has("more")) != pass_add:      # (an effect after the object it is on)
				continue
			var t_us := Time.get_ticks_usec()
			_run(e)
			var ms := (Time.get_ticks_usec() - t_us) / 1000.0
			if ms > 5.0:
				_last_frame += "%s %.0f ms, " % [e.type, ms]
			if ms > 15.0:
				var sn = (e.ev as Dictionary).get("snoname")
				print("igc: slow event %.0f ms at %.2f s: %s %s" % [ms, t, e.type, String(sn.get("name", "")) if sn is Dictionary else str((e.ev as Dictionary).get("dwActorID", ""))])
	for id in objects.keys():
		var o: Dictionary = objects[id]
		if t >= float(o.until):
			_remove(id)
	_end_extra()
	_step_weather()
	_step_camera()
	if line_until > 0.0 and t >= line_until:
		line_until = 0.0
		line.emit("", "")
	if fade_len > 0.0:
		fade_t += real
		fade_rect.color = fade_from.lerp(fade_to, clampf(fade_t / fade_len, 0.0, 1.0))
	if t >= float(prep.length):
		stop()


# An object moved by keys (TriggerEventObjectKeyFrame.arKeys, e.g. the three torch-coloured point
# lights that slide in front of the statue's face in IGC_POP_5540): one track per channel,
# EffectGroupPosition{X,Y,Z}KeyData, Rotation{Roll,Pitch,Yaw}KeyData (radians), Scale{X,Y,Z}KeyData,
# each a list of (flTime from the event, flValue). The positions are in the cutscene's own frame
# (the one its locators stand in), not relative to the object's locator.
# Ours: straight lines between keys (the tangents seen are all zero), yaw about Z, then pitch
# about Y, then roll about X. EffectGroupMaterialValueKeyData (a value of its materials by keys): laid_values.gd.
const LaidValues = preload("res://viewer/laid_values.gd")
var _key_values := {}   # object id -> its materials' values by keys
var _key_tracks := {}   # object id -> {t0, until, keys}
const _KEY_CHANNELS := {"PositionX": 0, "PositionY": 1, "PositionZ": 2, "RotationRoll": 3, "RotationPitch": 4, "RotationYaw": 5, "ScaleX": 6, "ScaleY": 7, "ScaleZ": 8}
func _key_pose(node: Node3D, track: Dictionary) -> void:
	var v := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0]
	var have := false
	var at := t - float(track.t0)
	for k in (track.keys as Array):
		var ch := String((k as Dictionary).get("__type", "")).trim_prefix("EffectGroup").trim_suffix("KeyData")
		var items: Array = (k as Dictionary).get("arKeyItems", [])
		if not _KEY_CHANNELS.has(ch) or items.is_empty():
			continue
		var val := float(items[items.size() - 1].get("flValue", 0.0))
		for i in items.size():
			var ti := float(items[i].get("flTime", 0.0))
			if at <= ti:
				val = float(items[i].get("flValue", 0.0))
				if i > 0:
					var tp := float(items[i - 1].get("flTime", 0.0))
					val = lerpf(float(items[i - 1].get("flValue", 0.0)), val, (at - tp) / maxf(ti - tp, 1e-4))
				break
		v[int(_KEY_CHANNELS[ch])] = val
		have = true
	if not have:
		return
	var b := Basis(Vector3(0, 0, 1), v[5]) * Basis(Vector3(0, 1, 0), v[4]) * Basis(Vector3(1, 0, 0), v[3]) * Basis.from_scale(Vector3(v[6], v[7], v[8]))
	if node is SpotLight3D:
		b = b * Basis(Vector3.RIGHT, PI)   # a spot shines along its +Z, as in _igc_light
	node.transform = Transform3D(b, Vector3(v[0], v[1], v[2]))


# Where hardpoint `hash` of object `id` is, in `into`'s frame (0: the object itself); null when there is none of the number.
func _object_place(id: int, hash: int, into: Node3D):
	var o: Dictionary = objects.get(id, {})
	var node = o.get("node")
	if not (node is Node3D) or not is_instance_valid(node) or not (node as Node3D).is_inside_tree():
		return null
	var back := into.global_transform.affine_inverse()
	var skel = o.get("skel")
	if hash != 0 and skel is Skeleton3D and is_instance_valid(skel):
		for h in prep.hardpoints.get(int(o.app), []):
			var bone := (skel as Skeleton3D).find_bone(String(h.bone)) if int(h.hash) == hash else -1
			if bone >= 0:
				return back * (skel as Skeleton3D).global_transform * (skel as Skeleton3D).get_bone_global_pose(bone) * (skel as Skeleton3D).get_bone_global_rest(bone).affine_inverse() * Transform3D(Basis(h.rotation), h.position)
	if hash != 0:
		var arm := MoreEffects.weapon_place(node, hash)
		return back * (arm[0] as Node3D).global_transform * (arm[1] as Transform3D) if not arm.is_empty() else null
	return back * (node as Node3D).global_transform


# What more_effects.gd plays: on the object its event names, or the one its group is played on, else at its locator.
var _extra := []      # [{node, number (dwID), until, stays: until the film's end}]
func _more(e: Dictionary) -> void:
	var ev: Dictionary = e.ev
	var m: Dictionary = e.more
	var d: Dictionary = prep.more.get(e.more_key, {})
	if d.is_empty():
		stats["effects not read"] = int(stats.get("effects not read", 0)) + 1
		return
	var into := _world_of(ev, int(e.shot))
	var own := int(ev.get("dwActorID", 0)) if ev.get("dwActorID") != null else 0
	var on := int(m.object) if int(m.get("object", 0)) > 0 else own if own > 0 else int((e.on as Dictionary).get("id", 0))
	var point := int((e.on as Dictionary).get("point", 0)) if own <= 0 else 0
	var at := _locator(ev, int(e.shot)) if on <= 0 else Transform3D.IDENTITY
	var place := func(hash: int): return _object_place(on, hash, into) if on > 0 else at if hash == 0 else null
	var find := func(end: Dictionary):
		if int(end.type) == 0:
			var h := int(end.locator)
			if _from_stage(h, locators, stage.locators if stage != null else {}):
				return into.global_transform.affine_inverse() * (stage.world as Node3D).global_transform * (stage.locators[h] as Transform3D)
			return into.global_transform.affine_inverse() * world.global_transform * (locators[h] as Transform3D) if locators.has(h) else null
		return _object_place(int(end.actor), int(end.hash), into) if int(end.actor) > 0 else null
	if m.kind in ["shake", "rumble"] and on <= 0 and int(ev.get("szSpawnLocatorName", 0)) == 0:
		m = m.merged({"everywhere": true})
	if m.kind == "fade":      # (the world's own actors and the hero may be among the objects: seen again after the film)
		m = m.merged({"back": true})
	var body = (objects.get(on, {}) as Dictionary).get("root")
	if m.kind in ["cloth", "relax"]:
		stats["cloth events"] = int(stats.get("cloth events", 0)) + (1 if MoreEffects.BodyEvents.to_cloth(body, m, d) > 0 else 0)
		return
	var look: Node = AmbientScript._made_of(null, d.glb) if d.has("glb") and body != null and is_instance_valid(body) else null
	var made = MoreEffects.begin(into, d, m, place, point, _transform_of(ev), Callable(), 1.0, Callable(), find, body if body is Node3D and is_instance_valid(body) else null, look)
	if made == null:
		stats["effects without a place"] = int(stats.get("effects without a place", 0)) + 1
		print("igc: %.1f s %s %d of shot %d not begun: object %d%s, hardpoint %d" % [t, m.kind, int(m.id), int(e.shot), on, "" if on <= 0 or objects.has(on) else " (not there)", int(m.get("hash", point))])
		return
	_extra.append({"node": made, "number": int(ev.get("dwID", 0)) if ev.get("dwID") != null else 0, "until": minf(float(e.t) + float(ev.tDuration), float(prep.length)) if float(ev.get("tDuration", 0.0)) > 0.0 else float(e.shot_end), "stays": m.kind in ["fade", "look"]})
	stats["effects"] = int(stats.get("effects", 0)) + 1
	print("igc: %.1f s %s %d on %s" % [t, m.kind, int(m.id), "object %d" % on if on > 0 else "its place"])


static func _transform_of(ev: Dictionary) -> Transform3D:
	return EffectCurves.transform(ev.get("transform"))


# DeleteObject and OutroObject, by the number an effect was added with (their other objects end with their shot).
func _end_number(id: int, at_once: bool) -> void:
	for x in _extra.duplicate():
		if id != 0 and int(x.number) == id and not x.stays:
			_extra.erase(x)
			if is_instance_valid(x.node):
				if at_once:
					x.node.queue_free()
				else:
					x.node.let_go()


# Those whose time is over go out by their own outro; `all`: the film is over.
func _end_extra(all := false) -> void:
	for x in _extra.duplicate():
		if not is_instance_valid(x.node):
			_extra.erase(x)
		elif all or (not x.stays and t >= float(x.until)):
			if all and not x.stays:
				x.node.queue_free()
			else:
				x.node.let_go()
			_extra.erase(x)


func _run(e: Dictionary) -> void:
	var ev: Dictionary = e.ev
	if e.has("more"):
		_more(e)
		return
	if String(e.type) in ["DeleteObject", "OutroObject"]:
		_end_number(int(ev.get("dwID", 0)), String(e.type) == "DeleteObject")
		return
	if _is_sound(e):
		_play_sound(_sno(ev.snoname))
		return
	if String(e.type) == "SetAudioState" and audio_state.is_valid() and ev.get("tAudioState") is Dictionary:
		# TriggerEventSetAudioState.tAudioState {tGroup.uID, tValue.uID}: to the music's states (area_sound.gd)
		var st: Dictionary = ev.tAudioState
		audio_state.call(int(st.get("tGroup", {}).get("uID", 0)), int(st.get("tValue", {}).get("uID", 0)))
		return
	match String(e.type):
		"AddObject":
			_add(e)
		"ActorPlayAnimation":
			_animate(e)
		"ObjectKeyFrame":
			_key_tracks[int(ev.get("dwObjectID", -1))] = {"t0": float(e.t), "until": float(e.t) + float(ev.get("flDuration", 0.0)), "keys": ev.get("arKeys", [])}
			var on := int(ev.get("dwObjectID", -1))
			var laid := LaidValues.keys_of(ev.get("arKeys", []), float(e.t), _key_values.get(on, {}))
			if not laid.is_empty():
				_key_values[on] = laid
		"AttachCamera":
			_attach_camera(e)
		"CameraChangeFieldOfView":
			# radians, over the event's duration. unk_7903775 1: from the present angle (all such
			# events keep aBeginFOV at its default, 35 degrees; the others give their own)
			_fov_of = -1
			_fov_track = {"t0": float(e.t), "len": float(ev.get("tDuration", 0.0)), "to": rad_to_deg(float(ev.get("aEndFOV", deg_to_rad(fov)))),
				"from": fov if int(ev.get("unk_7903775", 0)) != 0 else rad_to_deg(float(ev.get("aBeginFOV", deg_to_rad(fov)))), "easing": int(ev.get("eBlendEasing", 0))}
		"CameraMoveToCameraMarker":
			_camera_to_marker(e)
		"CameraFollowSpline":
			_camera_on_path(e)
		"CameraTransitionToObserver":
			_camera_to_play(e)
		"CameraChangeNearFarPlanes":
			if camera != null:
				camera.near = float(ev.get("flNearPlane", 0.1))
				camera.far = float(ev.get("flFarPlane", 1000.0))
		"PlayConversationLine":
			_say(e)
		"FadePlayers":
			# The player's own body leaves the picture (IGC_PFV_Main at its start, and again in the
			# shots 1010, 1070 and 2100: the drugged wanderer is not seen while the villagers act).
			# The event carries no field but its delay; like FadeGroup's eBehavior 0, it fades out.
			# Ours: at once, and until the cutscene ends or a shot adds the player (eAddType 1).
			# IGC_CPD has the event too (0.5 s) and plays the player all the way (its object
			# 1000, eAddType 1): a player the cutscene holds as its object stays in the picture.
			var held_here := false
			for o in objects.values():
				if o.get("node") == hero:
					held_here = true
			if hero != null and is_instance_valid(hero) and hero.visible and not held_here:
				hero.visible = false
				_hero_faded = true
				print("igc: %.1f s the player fades out" % t)
		"FadeMonsters":
			# The world's monsters, and with bAffectNPCs its people, leave the picture: the
			# cutscene brings its own copies (igc_vani, IGC_NPC_Frac_Prologue_Oswen...), and a
			# world actor shown since the start (by a quest phase, by streaming) stood inside them.
			# Ours: every world actor, people too even without the flag (ambient.gd does not tell
			# a monster from a person); at once.
			var n_veiled := 0
			if ambient != null:
				for a in ambient.actors:
					var an: Node3D = a.node
					if is_instance_valid(an) and an.visible and not _taken.has(an):
						an.visible = false
						veiled.append(an)
						n_veiled += 1
			print("igc: %.1f s world actors fade out (%d more)" % [t, n_veiled])
		"FadeGroup":
			# 10 M18: TriggerEventFadeGroup {nFadeGroup, eBehavior}. HYPOTHESIS: eBehavior 0 fades the
			# group's props out, 1 back in (2 and 3 also occur, 57 of 620 events, and are taken as 0);
			# at once (ours)
			var g := int(ev.get("nFadeGroup", 0))
			var show := int(ev.get("eBehavior", 0)) == 1
			var nodes: Array = (view.fade_nodes as Dictionary).get(g, []) if view != null and view.get("fade_nodes") != null else []
			for n in nodes:
				if is_instance_valid(n):
					(n as Node3D).visible = show
					if not show and not (n in faded):
						faded.append(n)
			print("igc: %.1f s fade group %d %s (%d props)" % [t, g, "in" if show else "out", nodes.size()])
		"ScreenFade":
			var c: Array = ev.get("rgbaFadeColor", [0, 0, 0, 255])
			var col := Color8(int(c[0]), int(c[1]), int(c[2]), 255)
			fade_len = maxf(0.01, float(ev.get("tDuration", 0.5)))
			fade_t = 0.0
			# flag 32 (seen at the end): fade to the colour; otherwise (at the start) from it
			if int(ev.get("dwTriggerFlags", 0)) & 32:
				fade_from = Color(col, 0.0)
				fade_to = col
			else:
				fade_from = col
				fade_to = Color(col, 0.0)
		"PlayMovie":
			# a movie over the picture (the dream flashes: RTC_POP_insert) from the event's time for
			# the movie's own length; under the cinema bars and the screen fade
			var mv := _sno(ev.get("snoMovie"))
			var mi: Dictionary = prep.get("movies", {}).get(mv, {})
			if not mi.is_empty() and movie == null:
				var pl = MovieScript.new()
				if pl.open(mi):
					movie = pl
					movie_from = t
					_movie_sound = MovieSound.new()
					_movie_sound.line.connect(func(words): line.emit("", words))
					_movie_sound.begin(self, mi.get("with", {}))
					print("igc: %.1f s movie %d: %d frames, %.1f s" % [t, mv, int(mi.frames), pl.length()])
			elif mi.is_empty():
				print("igc: %.1f s movie %d not shown (not read)" % [t, mv])
		"SetIGCMusic":
			# 12 M: the game's own music, from the MusicDefinition's play event (.wem -> Ogg)
			var m := _sno(ev.get("snoMusic"))
			if m > 0:
				_play_music(m)


# A shot's weather (WeatherDefinition, group 47): each curve's first value (weather.gd).
static func _weather(p_storage, sno: int) -> Dictionary:
	return Weather.read(p_storage, sno)


var _drift_mats := {}   # material SNO -> ShaderMaterial, or null when not a drifting snow card


# Gives every surface under `root` drawn by a drifting snow card material (the GLB's surface
# materials are named "material_<SNO>", model_export) our shader for it. Returns how many.
func _drift_cards(root: Node) -> int:
	var n := 0
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var sm := mi.mesh.surface_get_material(i)
			if sm == null or not sm.resource_name.begins_with("material_"):
				continue
			var id := int(sm.resource_name.trim_prefix("material_"))
			if not _drift_mats.has(id):
				_drift_mats[id] = IgcMat.drift_material(storage, id)
			if _drift_mats[id] != null:
				mi.set_surface_override_material(i, _drift_mats[id])
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				n += 1
	return n


# Gives each surface whose material is a vertex animation texture effect (IgcMat.vat_material)
# that material. Its vertices move out of the mesh's own box, hence the cull margin (ours, metres; rule
# cutscene.vat_cull_margin).
var _vat_mats := {}
var _vat_ids := {}   # material SNO -> whether it is a VAT effect
func _vat_meshes(root: Node) -> int:
	return IgcMat.vat_pass(storage, root, _vat_ids, _vat_mats)


static func _curve0(c, default = null):
	if c is Dictionary and not (c.get("ptArrayNodes", []) as Array).is_empty():
		return c.ptArrayNodes[0].get("tValueMin", default)
	return default


# Puts a shot's weather on both scene viewers (the game's world and the stage): weather.gd apply.
var _weather_saved := []   # [viewer, environment copy, sun transform, energy, colour] to restore
var _fogs := {}   # viewer -> its fog quad
var _fog_color := Color.BLACK
var _weather_is := {}      # what is laid now
var _weather_way := {}     # a weather coming in: {from, to, since, long, next}
func _apply_weather(w: Dictionary, name: String, seconds := 0.0) -> void:
	if w.is_empty():
		return
	if seconds > 0.0 and not _weather_is.is_empty() and w.get("tod") == _weather_is.get("tod"):
		_weather_way = {"from": _weather_is, "to": w, "since": t, "long": seconds, "next": 0.0}
		print("igc: %.1f s weather %s comes in %.1f s" % [t, name, seconds])
		return
	_weather_way = {}
	_lay_weather(w)
	print("igc: %.1f s weather %s hero light %.2f: fog %s %s 1/%.0f m, sun %s alt %.0f az %.0f x%.2f" % [t, name, float(w.get("hero_intensity", 0.0)), w.get("fogged"), w.get("fog_color"),
		1.0 / maxf(float(w.get("fog_exponent", 0.0)), 1e-6), w.get("sun_color"), float(w.altitude), float(w.azimuth), float(w.sun_intensity) / 150.0])


# A weather on its way in, a step each tenth of a second (ours, as prologue.gd _weather_turns).
func _step_weather() -> void:
	if _weather_way.is_empty() or t < float(_weather_way.next):
		return
	_weather_way.next = t + 0.1
	var share := clampf((t - float(_weather_way.since)) / float(_weather_way.long), 0.0, 1.0)
	_lay_weather(Weather.mix(_weather_way.from, _weather_way.to, share) if share < 1.0 else _weather_way.to)
	if share >= 1.0:
		_weather_way = {}


func _lay_weather(w: Dictionary) -> void:
	_weather_is = w
	for v in [view, stage]:
		if v == null or v.get("env_node") == null or v.get("sun") == null:
			continue
		var e: Environment = v.env_node.environment
		var sun: DirectionalLight3D = v.sun
		if not _weather_saved.any(func(s): return s[0] == v):
			_weather_saved.append([v, e.duplicate(), sun.transform, sun.light_energy, sun.light_color, v.lamps.exposure if v.get("lamps") != null else 0.0])
		Weather.apply(v, w, _fogs)
	_fog_color = w.get("fog_color", Color.BLACK)
	_exposure = float(w.get("exposure", 0.0))
	# the light that follows the hero is the shot's weather's too (pathHeroPoint*), not the play
	# area's: left on, the area's lit the statue of IGC_POP_5540 from the hero parked 8 m away
	if hero != null:
		Weather.hero_light(hero, w)


func _restore_weather() -> void:
	_weather_way = {}
	_weather_is = {}
	for q in _fogs.values():
		if is_instance_valid(q):
			q.queue_free()
	_fogs = {}
	for s in _weather_saved:
		if not is_instance_valid(s[0]):
			continue
		var e: Environment = s[0].env_node.environment
		var saved: Environment = s[1]
		for prop in ["background_mode", "background_color", "ambient_light_source", "ambient_light_color", "fog_enabled", "fog_mode",
				"fog_light_color", "fog_density", "fog_sky_affect"]:
			e.set(prop, saved.get(prop))
		var sun: DirectionalLight3D = s[0].sun
		sun.transform = s[2]
		sun.light_energy = s[3]
		sun.light_color = s[4]
		sun.visible = true
		WeatherSky.let_go(s[0])
		Weather.SkyLook.let_go(s[0])
		Weather.Bloom.lay(e, {})
		if s[0].get("lamps") != null:
			s[0].lamps.set_weather(s[5], -1.0)
	_weather_saved = []
	_exposure = 0.0


# A cutscene light (AddObject of a group 23 LightDefinition, e.g. IGC_Default_PointLight_Dynamic,
# the torches' lights on hardpoint 0x6e7c4448): the event's own ptLightInstanceData[0].
#   eType 1 point (shines all round), 2 spot (along its local +Z, W7a); tStateA: pathColor (RGBA
#   0-255), pathRadius (m, where it ends), pathIntensity (a curve), pathFalloff / pathHotspot (spot
#   half angles, radians), pathFalloffBias (m); nSystemDuration: the seconds the intensity's curve
#   runs before it starts again (a shot's three torch lights have 1.9, 2 and 2.1; the dying torch of
#   IGC_POP_6560 6.2, its curve reaching 0 at 0.79 of it).
# The light falls with the square of the distance and dies at the radius (lamps.gd falloff); its energy is
# intensity * 2^the weather's exposure * Weather.LIGHT_UNIT * LAMP_SHARE (_step_lights).
# HYPOTHESIS: eAffectsGeometry 6 lights the fog alone, no surface: such a light (steady, no shadow, a
# raised flIntensityForFog) stands in the torch's flame beside the full one, and drawn on the hero it
# burnt the face out yellow, where the full light alone lights it well. Drawn as a glow (_fog_glow).
const AFFECTS_FOG := 6
static var SMALL_LIGHT: float = Rules.num("cutscene.small_light", 3.0)   # ours (rule cutscene.small_light), m: a light no larger keeps its own shadow (few things stand in it)
static var IGC_LIGHT_SPECULAR: float = Rules.num("cutscene.light_specular", 0.5)   # ours (rule cutscene.light_specular): the highlights a cutscene light leaves on metal and skin
# What else its record says goes by the same reading as an effect's light (effect_lights.gd): the curves of its radius and its colour, the
# loop of its strength, its flicker and dance. `known`: the definition's tInstanceData, for an event without a light of its own.
const EffectLights = preload("res://viewer/effect_lights.gd")
static func _igc_light(ev: Dictionary, known = null) -> Light3D:
	var data: Array = ev.get("ptLightInstanceData", [])
	if data.is_empty() and known is Dictionary:
		data = [known]
	if data.is_empty() or not (data[0] is Dictionary):
		return null
	var li: Dictionary = data[0]
	var a: Dictionary = li.get("tStateA", {})
	var nodes: Array = (a.get("pathIntensity", {}) as Dictionary).get("ptArrayNodes", []) if a.get("pathIntensity") is Dictionary else []
	var top := 0.0
	var keys := PackedVector2Array()
	for nd in nodes:
		top = maxf(top, float(nd.get("tValueMin", 0.0)))
		keys.append(Vector2(float(nd.get("tTime", 0.0)), float(nd.get("tValueMin", 0.0))))
	if top <= 0.0:
		return null
	var c = _curve0(a.get("pathColor"))
	var node := _make_light(int(li.get("eType", 1)), float(_curve0(a.get("pathRadius"), 5.0)),
		float(_curve0(a.get("pathFalloff"), 0.785)), float(_curve0(a.get("pathHotspot"), 0.26)), float(_curve0(a.get("pathFalloffBias"), 0.0)),
		Color8(int(c[0]), int(c[1]), int(c[2])) if c is Array and c.size() >= 3 else Color.WHITE)
	if node == null:
		return null
	# the fog is lit by the lights for everything (0) and for it alone (6), not by those for some
	# surfaces only (5 beside IGC_POP_5510's torch, a hand's breadth from its flame)
	node.set_meta("fog_x", float(a.get("flIntensityForFog", 1.0)) if int(li.get("eAffectsGeometry", 0)) in [0, AFFECTS_FOG] else 0.0)
	node.light_volumetric_fog_energy = float(node.get_meta("fog_x"))      # in a volume of fog (fog_volumes.gd)
	node.set_meta("intensity", top)   # the brightest; the curve below is a share of it
	if keys.size() >= 2:
		for k in keys.size():
			keys[k].y /= top
		node.set_meta("flicker", keys)
		node.set_meta("flicker_s", maxf(float(li.get("nSystemDuration", 1.0)), 0.05))
	var whole := EffectLights.of_instance(li)
	if not whole.is_empty():
		node.set_meta("whole", whole)
		if Rules.flag("lights.flicker", true) and (whole.flicker != Vector2.ZERO or whole.dance > 0.0):
			node.set_meta("lamp", EffectLights.lamp_of(whole))
	# dwFlags bit 0: the light casts shadows (by reading: the opening's torch-coloured key
	# lights have 2561, its cool fill lights 2560). Without them the statue's face in IGC_POP_5540
	# was lit evenly instead of one side falling into the hood's shadow.
	node.shadow_enabled = (int(li.get("dwFlags", 0)) & 1) != 0
	if int(li.get("eAffectsGeometry", 0)) == AFFECTS_FOG:   # lights the fog alone (_fog_glow)
		node.set_meta("fog_only", true)
		node.shadow_enabled = false
		node.light_cull_mask = 0
	node.set_meta("data_shadow", node.shadow_enabled)
	if node is OmniLight3D:
		(node as OmniLight3D).omni_shadow_mode = OmniLight3D.SHADOW_DUAL_PARABOLOID   # 2 passes, not 6
	node.shadow_bias = 0.03
	node.shadow_blur = float(li.get("flSoftShadowRadius", 8.0)) / 8.0      # HYPOTHESIS: 8, which all but 10 definitions have, is the plain one
	return node


static func _projected(ev: Dictionary, known) -> int:
	var data: Array = ev.get("ptLightInstanceData", [])
	var li = data[0] if not data.is_empty() else known
	if not (li is Dictionary) or int(li.get("eType", 1)) != Lamps.SPOT or int(li.get("dwFlags", 0)) & 1 == 0 or not (li.get("tMatTexProjected") is Dictionary):
		return -1
	return _sno(li.tMatTexProjected.get("snoTex"))


# A light of the cutscene (lamps.gd make). Its energy is set each frame from the metas "intensity" and "unit" (_step_lights).
static func _make_light(kind: int, radius: float, half_angle: float, hotspot: float, bias: float, color: Color) -> Light3D:
	var node := Lamps.make(kind, radius, half_angle, hotspot, bias, color)
	if node == null:
		return null
	node.light_specular = IGC_LIGHT_SPECULAR
	node.add_to_group("igc_lights")
	return node


static func _reach(l: Light3D) -> float:
	return l.get(&"omni_range" if l is OmniLight3D else &"spot_range")


# scenes.gd keeps meshes under 2 m out of the shadows for the sun's sake; beside a light whose own
# record casts shadows they must count: the statue's head of IGC_POP_5540 is such a mesh, and
# without its shadow the torch lit the side of the face that the nose and the hood hide.
# Ours: within the light's reach but no farther than CASTER_NEAR, looked for again once a light has
# moved CASTER_STEP; what no light stands beside any more stops casting (rules
# cutscene.caster_near, cutscene.caster_step).
static var CASTER_NEAR: float = Rules.num("cutscene.caster_near", 4.0)
static var CASTER_STEP: float = Rules.num("cutscene.caster_step", 0.5)
var _casters := []            # the small meshes, listed once per shot (their number told by the group)
var _caster_at := PackedVector3Array()
var _caster_n := -1
var _caster_lights := {}      # light -> where it stood at the last look
var _casting := {}            # index in _casters -> true
func _light_casters() -> void:
	var now := {}
	var moved := false
	for l: Light3D in get_tree().get_nodes_in_group("igc_lights"):
		if l.shadow_enabled and l.is_visible_in_tree():
			now[l] = l.global_position
			if not _caster_lights.has(l) or (_caster_lights[l] as Vector3).distance_to(now[l]) > CASTER_STEP:
				moved = true
	if not moved and now.size() == _caster_lights.size():
		return
	_caster_lights = now
	var count := get_tree().get_node_count_in_group("small_casters")
	if count != _caster_n:
		for i in _casting:
			if is_instance_valid(_casters[i]):
				(_casters[i] as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_casting = {}
		_caster_n = count
		_casters = get_tree().get_nodes_in_group("small_casters")
		_caster_at.resize(_casters.size())
		for i in _casters.size():
			var mi := _casters[i] as MeshInstance3D
			_caster_at[i] = mi.global_transform * mi.get_aabb().get_center()
	var near := {}
	for l: Light3D in now:
		var at: Vector3 = now[l]
		var r := minf(_reach(l), CASTER_NEAR) + 1.0   # half of the largest small mesh
		var r2 := r * r
		for i in _caster_at.size():
			if _caster_at[i].distance_squared_to(at) < r2:
				near[i] = true
	for i in _casting:
		if not near.has(i) and is_instance_valid(_casters[i]):
			(_casters[i] as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i in near:
		if not _casting.has(i) and is_instance_valid(_casters[i]):
			(_casters[i] as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if near.size() != _casting.size():
		print("igc: %.1f s %d small meshes of %d cast a shadow beside %d lights" % [t, near.size(), _casters.size(), now.size()])
	_casting = near


# What else of it changes, and the share of its light the flicker leaves.
func _step_light(l: Light3D, d: Dictionary) -> float:
	if not l.has_meta("t0"):
		l.set_meta("t0", t)
	var age := t - float(l.get_meta("t0"))
	var ph := Lamps.turn_time(age, d.period, d.loop)
	if (d.radius as PackedVector2Array).size() > 1:
		l.set(&"omni_range" if l is OmniLight3D else &"spot_range", maxf(Lamps.value_at(d.radius, ph), 0.1))
	if (d.colors as PackedColorArray).size() > 1:
		l.light_color = Lamps.color_at(d.times, d.colors, ph)
	if not l.has_meta("lamp"):
		return 1.0
	var lamp: Lamps.Lamp = l.get_meta("lamp")
	if lamp.dance > 0.0:
		if not l.has_meta("home"):
			l.set_meta("home", l.position)
		l.position = (l.get_meta("home") as Vector3) + Lamps.dance_at(lamp, age)
	return Lamps.flicker_at(lamp, age) if lamp.flicker != Vector2.ZERO else 1.0


# The cutscene lights' energy now: intensity (its curve at this moment) under the weather's exposure.
var _exposure := 0.0
func _step_lights() -> void:
	_light_casters()
	var unit := Weather.LIGHT_UNIT * Weather.LAMP_SHARE * pow(2.0, _exposure)
	for l: Light3D in get_tree().get_nodes_in_group("igc_lights"):
		var f := 1.0
		if l.has_meta("flicker"):
			var keys: PackedVector2Array = l.get_meta("flicker")
			if not l.has_meta("t0"):
				l.set_meta("t0", t)
			var whole: Dictionary = l.get_meta("whole", {})
			f = Lamps.value_at(keys, Lamps.turn_time(t - float(l.get_meta("t0")), float(l.get_meta("flicker_s")), whole.get("loop", Vector2(0, 1))))
		if l.has_meta("whole"):
			f *= _step_light(l, l.get_meta("whole"))
		var en := float(l.get_meta("intensity", 0.0)) * float(l.get_meta("unit", 1.0)) * unit * f * float(l.get_meta("vary_x", 1.0))
		# the glow in the fog follows the flame's flicker slowly (FOG_FOLLOW), the light on things at once
		var glow := en * float(l.get_meta("fog_x", 0.0))
		l.set_meta("fog_energy", lerpf(float(l.get_meta("fog_energy", glow)), glow, 1.0 - exp(-get_process_delta_time() / FOG_FOLLOW)))
		l.light_energy = 0.0 if l.has_meta("fog_only") else en
		l.set_meta("on_dust", 0.0 if l.has_meta("fog_only") else float(l.get_meta("intensity", 0.0)) * f * float(l.get_meta("vary_x", 1.0)) * pow(2.0, _exposure) * Weather.LAMP_SHARE)
	_light_particles()
	_fog_glow()


# A "_lit" sprite where the sun is weak shows by the cutscene lights that reach its emitter: their
# intensity over the distance squared, in the sun's own units. scenes.gd's sprite material supposes a
# lamp close by (PARTICLE_LAMP); without this the snow from the fleeing horse's hooves in
# IGC_POP_5590 stood as white specks in the dark, metres from the torch.
func _light_particles() -> void:
	var lamps := []
	for l: Light3D in get_tree().get_nodes_in_group("igc_lights"):
		if float(l.get_meta("on_dust", 0.0)) > 0.0 and l.is_visible_in_tree():
			lamps.append(l)
	for e: CPUParticles3D in get_tree().get_nodes_in_group("lit_particles"):
		var m := (e.mesh as QuadMesh).material if e.mesh is QuadMesh else null
		if m == null or not e.is_visible_in_tree():
			continue
		var k: Vector3 = m.get_meta("light_consts", Vector3(3.5, 1.2, 0.08))   # scenes.gd PARTICLE_LAMP, _LIT, _FLOOR
		var sun := float(m.get_meta("sun", 0.0))
		if sun >= k.x:
			e.transparency = 0.0
			e.color = Color.WHITE
			continue
		var lamp := 0.0
		var tint := Color(0, 0, 0)
		for l: Light3D in lamps:
			var d := l.global_position.distance_to(e.global_position)
			var reach := _reach(l)
			if d < reach:
				var share := float(l.get_meta("on_dust")) / maxf(d * d, 0.25) * (1.0 - pow(d / reach, 4.0))
				lamp += share
				tint += l.light_color * share
		var b := float(m.get_meta("brightness", 1.0)) * k.y
		var drawn := clampf(b * k.x, k.z, 1.0)
		if not e.has_meta("told"):
			e.set_meta("told", true)
			print("igc: %.1f s lit particle: brightness %.3f, sun %.2f, lamps %.2f, share %.2f" % [t, b, sun, lamp, clampf(b * maxf(sun, lamp), 0.0, drawn) / drawn])
		# and in the lamps' colour where they outshine the sun (snow by a torch is orange, not white)
		e.color = Color.WHITE.lerp(tint / lamp, lamp / (lamp + sun)) if lamp > 0.0 else Color.WHITE
		e.transparency = 1.0 - clampf(b * maxf(sun, lamp), k.z * 0.25, drawn) / drawn


# The lights' glow in the fog: every point light by its flIntensityForFog (0 for a rig's, whose
# record is not read for it), those that light the fog alone among them. The brightest eight.
# FOG_SCATTER is ours: how much of the light the fog sends to the eye, by the game's frames of
# IGC_POP_5530 and 5590 (the torch's halo); the weather's own fog density is for distance, 0.003 there.
# Rule cutscene.fog_scatter.
static var FOG_SCATTER: float = Rules.num("cutscene.fog_scatter", 0.012)
static var FOG_FOLLOW: float = Rules.num("cutscene.fog_follow", 0.4)   # ours (rule cutscene.fog_follow), s: the curves swing sixfold four times in 2 s; the whole halo leapt with them
const FogGlowShader = preload("res://viewer/fog_glow.gdshader")
var _fog_scatter: float = FOG_SCATTER
func _fog_glow() -> void:
	for q in _fogs.values():
		if not is_instance_valid(q) or not (q as Node3D).is_inside_tree():
			continue
		var list := []
		for l: Light3D in get_tree().get_nodes_in_group("igc_lights"):
			if l is OmniLight3D and l.is_visible_in_tree() and float(l.get_meta("fog_energy", 0.0)) > 0.0 and l.get_world_3d() == (q as Node3D).get_world_3d():
				list.append(l)
		list.sort_custom(func(x, y): return float(x.get_meta("fog_energy")) > float(y.get_meta("fog_energy")))
		var at := PackedVector4Array()
		var col := PackedVector3Array()
		at.resize(8)
		col.resize(8)
		var n := mini(list.size(), 8)
		for i in n:
			var l: OmniLight3D = list[i]
			var c := l.light_color.srgb_to_linear() * (float(l.get_meta("fog_energy")) * _fog_scatter)
			at[i] = Vector4(l.global_position.x, l.global_position.y, l.global_position.z, l.omni_range)
			col[i] = Vector3(c.r, c.g, c.b)
		var gq := (q as Node3D).get_node_or_null("FogGlow") as MeshInstance3D
		if gq == null:
			gq = MeshInstance3D.new()
			gq.name = "FogGlow"
			gq.mesh = QuadMesh.new()
			gq.extra_cull_margin = 16384.0
			gq.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var gm := ShaderMaterial.new()
			gm.shader = FogGlowShader
			gm.render_priority = 127   # over everything transparent
			gq.material_override = gm
			q.add_child(gq)
		gq.visible = n > 0
		var m: ShaderMaterial = gq.material_override
		m.set_shader_parameter("glow_count", n)
		m.set_shader_parameter("glow_at", at)
		m.set_shader_parameter("glow_color", col)


# A sound a shot adds: TriggerEventAddObject / SpawnObject whose snoname is a SoundDefinition
# (group 40). IGC_POP_Main adds one at 0.0 s, Play_RTC_IGC_POP_Main 1277425: the cutscene's whole
# track of sound effects (bank RTC_POP, media Play_RTC_IGC_POP_Main_Media). Read before the
# cutscene starts (with the voices), played at the event's time. The file: the bank event's own
# when the bank's data gives it (wwise_music.gd), else SwStorage.sound_ogg's.
# OURS: its level (sound.cutscene_sound_db); a sound with a range plays unplaced all the same.
var audio_state := Callable()    # (group, value): TriggerEventSetAudioState, to area_sound.gd
var _sounds := {}                # SoundDefinition -> AudioStreamOggVorbis (null: none)
var _sound_players: Array = []
func _is_sound(e: Dictionary) -> bool:
	var sn = (e.ev as Dictionary).get("snoname")
	return (String(e.type) == "AddObject" or String(e.type) == "SpawnObject") and sn is Dictionary and int(sn.get("group", -1)) == 40 and _sno(sn) > 0


func _sound(sound: int):
	if _sounds.has(sound):
		return _sounds[sound]
	if Game.busy:
		return null   # the worker reads the storage: not read now
	var WM = load("res://viewer/wwise_music.gd")
	var whole: Array = load("res://viewer/event_sound.gd").read(storage, sound, false, 1)
	if whole[0] != null:
		_sounds[sound] = whole[0]
		print("igc: sound %d (%s): %s" % [sound, String(storage.sno_info(sound).get("name", "")), whole[2]])
		return whole[0]
	var ogg := PackedByteArray()
	var se: Dictionary = WM.sound_event(storage, sound)
	if int(se.bank) > 0 and storage.has_method("bank_file_ogg"):
		var files: Array = WM.event_files(WM.open(storage, int(se.bank)), int(se.event))
		if not files.is_empty():
			ogg = storage.bank_file_ogg(int(se.bank), int(files[0]))
	if ogg.is_empty():
		ogg = storage.sound_ogg(sound)
	_sounds[sound] = AudioStreamOggVorbis.load_from_buffer(ogg) if not ogg.is_empty() else null
	print("igc: sound %d (%s): %s" % [sound, String(storage.sno_info(sound).get("name", "")),
		("%.1f s read" % (_sounds[sound] as AudioStream).get_length()) if _sounds[sound] != null else "cannot be read"])
	return _sounds[sound]


func _play_sound(sound: int) -> void:
	var stream = _sound(sound)
	if stream == null:
		return
	var pl := AudioStreamPlayer.new()
	pl.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	pl.volume_db = Rules.num("sound.cutscene_sound_db", 0.0)
	pl.stream = stream
	add_child(pl)
	pl.play()
	_sound_players.append(pl)
	print("igc: %.1f s sound %d (%s), %.1f s" % [t, sound, String(storage.sno_info(sound).get("name", "")), (stream as AudioStream).get_length()])


# The music a shot names (TriggerEventSetIGCMusic.snoMusic -> MusicDefinition.tPlayEvent -> Ogg).
var _music_player: AudioStreamPlayer = null
# A track read and its silent lead measured: [stream, lead, bytes], or [] when it cannot be played.
# Read while the cutscene loads (start): at its event it held the first shot for 0.6 s.
var _music_read := {}
# Set by the owner: (MusicDefinition, prepare: bool) -> bool, the play's own music player
# (area_sound.gd with wwise_music.gd), which follows the bank's data to the record's own track and
# changes to and from the area's music by the bank's rules. True: it plays (or readies) the music;
# false: the old way below (file 0 of the bank).
var music_through := Callable()
func _music(music_sno: int) -> Array:
	if _music_read.has(music_sno):
		return _music_read[music_sno]
	if Game.busy:
		return []   # the worker reads the storage (not safe for two threads): not read now, asked again later
	_music_read[music_sno] = []
	if music_through.is_valid() and music_through.call(music_sno, true):
		return []
	var r = JSON.parse_string(storage.record_json(music_sno))
	if not (r is Dictionary):
		return []
	var sd := _sno(r.get("tPlayEvent", {}))
	if sd <= 0:
		return []
	var ogg: PackedByteArray = storage.sound_ogg(sd)
	if ogg.is_empty():
		print("igc: %.1f s music %d: %s" % [t, music_sno, storage.get_error()])
		return []
	var st := AudioStreamOggVorbis.load_from_buffer(ogg)
	if st == null:
		print("igc: %.1f s music %d: cannot parse ogg" % [t, music_sno])
		return []
	st.loop = true
	_music_read[music_sno] = [st, _lead_in(st), ogg.size()]
	return _music_read[music_sno]


func _play_music(music_sno: int) -> void:
	if music_through.is_valid() and music_through.call(music_sno, false):
		print("igc: %.1f s music %d (%s): by the bank's data, through the area's music player" % [t, music_sno, String(storage.sno_info(music_sno).get("name", ""))])
		return
	var read := _music(music_sno)
	if read.is_empty():
		if not _music_read.has(music_sno) and is_inside_tree():
			# not read because the worker was busy: tried again shortly (ours: sound.cutscene_music_retry)
			get_tree().create_timer(Rules.num("sound.cutscene_music_retry", 0.2)).timeout.connect(_play_music.bind(music_sno))
		return
	var stream: AudioStreamOggVorbis = read[0]
	if _music_player == null:
		_music_player = AudioStreamPlayer.new()
		_music_player.volume_db = 6.0   # the track peaks at -8 dB: +6 dB stays below clipping
		add_child(_music_player)
	_music_player.stream = stream
	# the streamed track opens with ~40 s of silence (Wwise starts it at its entry cue): start at the first sound
	var lead := float(read[1])
	stream.loop_offset = lead
	_music_player.play(lead)
	print("igc: music starts %.1f s into the track (silence before)" % lead)
	var master := AudioServer.get_bus_index("Master")
	var devs := AudioServer.get_output_device_list()
	for d in devs:
		if d != "Default":
			AudioServer.set_output_device(d)
			break
	print("igc: %.1f s music %d (%s), %d bytes ogg, %.1f s; device=%s playing=%s master=%.1f dB driver=%s devices=%s" % [t, music_sno, String(storage.sno_info(music_sno).get("name", "")), int(read[2]), stream.get_length(), AudioServer.get_output_device(), _music_player.playing, AudioServer.get_bus_volume_db(master), AudioServer.get_driver_name(), devs])


# Seconds of silence at the start of a stream (decoded off the audio thread's player; ~0.3 s for 40 s
# of Vorbis), a little before the first audible sample; 0 when it starts with sound or never sounds.
static func _lead_in(stream: AudioStream, limit := 90.0) -> float:
	var pb := stream.instantiate_playback()
	if pb == null or not pb.has_method("mix_audio"):
		return 0.0
	pb.start(0.0)
	while pb.get_playback_position() < limit:
		var buf: PackedVector2Array = pb.mix_audio(1.0, 4096)
		if buf.is_empty():
			break
		for i in buf.size():
			if absf(buf[i].x) > 0.003 or absf(buf[i].y) > 0.003:
				var at := pb.get_playback_position() - float(buf.size() - i) / 48000.0
				pb.stop()
				return maxf(0.0, at - 0.25)
	pb.stop()
	return 0.0


# A conversation line's voice (the conversation bank's sample -> Ogg), played over the music.
var _voice_player: AudioStreamPlayer = null
# The cutscene's spoken lines, read before the first frame (start): read as each line came, they
# held the picture for 25-45 ms.
var _voices := {}   # line index -> AudioStreamOggVorbis (null: none)
func _voice(bank: int, index: int) -> AudioStreamOggVorbis:
	var ogg: PackedByteArray = storage.speech_ogg(bank, index)
	var stream: AudioStreamOggVorbis = AudioStreamOggVorbis.load_from_buffer(ogg) if not ogg.is_empty() else null
	if stream == null:
		print("igc: voice %d-%d: %s" % [bank, index, storage.get_error() if ogg.is_empty() else "cannot parse ogg"])
	_voices[index] = stream
	return stream


func _play_voice(bank: int, index: int) -> void:
	var stream: AudioStreamOggVorbis = _voices.get(index) if _voices.has(index) else _voice(bank, index)
	if stream == null:
		return
	if _voice_player == null:
		_voice_player = AudioStreamPlayer.new()
		_voice_player.volume_db = 0.0
		add_child(_voice_player)
	_voice_player.stream = stream
	_voice_player.play()
	print("igc: %.1f s voice %d-%d, %.1f s" % [t, bank, index, stream.get_length()])


func _locator(ev: Dictionary, shot := -1) -> Transform3D:
	var h := _locator_hash(ev, shot)
	if _from_stage(h, locators, stage.locators if stage != null else {}):
		return stage.locators[h]
	if h != 0 and locators.has(h):
		return locators[h]
	if h != 0:
		stats.missing_locator += 1
	return fallback


# The object's locator, else its shot's origin (szOriginLocatorName).
func _locator_hash(ev: Dictionary, shot: int) -> int:
	var h := int(ev.get("szSpawnLocatorName", 0))
	if h == 0 and shot > 0:
		h = int(prep.get("origins", {}).get(shot, 0))
	return h


# The world an object is placed in: the stage's when its locator is the stage's.
func _world_of(ev: Dictionary, shot := -1) -> Node3D:
	var h := _locator_hash(ev, shot)
	if _from_stage(h, locators, stage.locators if stage != null else {}):
		return stage.world
	return world


## The one of the world's `actors` a film takes for its own (eAddType 3): one who was seen when it began (`seen`, their
## nodes) before one hidden, then the nearest to where the film wants him. {} when the scene has none: the film adds a new
## one then, as it does its other objects (OURS; the Lilith and the Yorin of Conv_QST_Scos_Ruins_Cine_SLY, 1391660 and
## 662392, are made for films and stand in no scene).
## `busy`: the nodes the film has out already (its three monks of Conv_QST_Scos_Hills_Cine_CSY are one actor, 962160).
static func in_world(actors: Array, actor: int, at: Vector3, seen: Array, busy := []) -> Dictionary:
	var best := {}
	var best_far := INF
	for a in actors:
		if int(a.get("actor", -1)) != actor or not is_instance_valid(a.get("node")) or a.node in busy:
			continue
		var far := (a.node as Node3D).position.distance_to(at) + (0.0 if a.node in seen else 1e6)
		if far < best_far:
			best_far = far
			best = a
	return best


func _add(e: Dictionary) -> void:
	var ev: Dictionary = e.ev
	var id := int(ev.get("dwID", -1))
	if objects.has(id):
		_remove(id)   # a later shot reuses the number
	var add := int(ev.get("eAddType", 0))
	var actor := hero_actor if add == 1 else _sno(ev.get("snoname"))
	var dur := float(ev.get("tDuration", 0.0))
	var until: float = float(e.t) + dur if dur > 0.0 else float(e.shot_end)
	var q: Dictionary = ev.get("transform", {}).get("q", {})
	var wp: Array = ev.get("transform", {}).get("wp", [0, 0, 0])
	var local := Transform3D(Basis(Quaternion(float(q.get("x", 0)), float(q.get("y", 0)), float(q.get("z", 0)), float(q.get("w", 1)))),
		Vector3(float(wp[0]), float(wp[1]), float(wp[2])))
	var xf := _locator(ev, int(e.shot)) * local
	var into := _world_of(ev, int(e.shot))
	# An object hung on another (dwActorID names the parent object, tHardpointLinks[0] the
	# hardpoint on it, e.g. the torch on the hero's hand): attach there instead of the locator.
	var attach: Node3D = into
	var attach_xf := xf
	var parent_id := int(ev.get("dwActorID", -1))
	# An object played on its owner, not parented and with a locator of its own stands at that locator
	# even if a parent is still written beside it: IGC_POP_5590's fleeing horse names the hero's hand.
	if int(ev.get("fDoNotParent", 0)) != 0 and int(ev.get("fPlayOnOwner", 0)) != 0 and int(ev.get("szSpawnLocatorName", 0)) != 0:
		parent_id = -1
	if parent_id > 0 and objects.has(parent_id):
		var po: Dictionary = objects[parent_id]
		var links: Array = ev.get("tHardpointLinks", [])
		if not links.is_empty() and po.get("skel") != null:
			var hp_hash := int((links[0] as Dictionary).get("tInfo", {}).get("dwHash", 0))
			if hp_hash != 0:
				for h in (prep.hardpoints.get(int(po.app), []) as Array):
					if int((h as Dictionary).get("hash", 0)) == hp_hash:
						var bone := (po.skel as Skeleton3D).find_bone(String(h.bone))
						if bone >= 0:
							var att := BoneAttachment3D.new()
							att.bone_name = String(h.bone)
							(po.skel as Skeleton3D).add_child(att)
							attach = att
							# the hardpoint on its bone (the attachment itself follows the bone alone),
							# then the event's own offset: a torch's light is 0.8 m up the hand's
							# hardpoint, in the flame; without it the torch shone from the fist
							var on_bone := (po.skel as Skeleton3D).get_bone_global_rest(bone).affine_inverse() * Transform3D(Basis(h.rotation), h.position)
							attach_xf = on_bone * local
							print("igc: %.1f s %s hung on %s: hardpoint %s %s, offset %s" % [t, String(ev.get("snoname", {}).get("name", "")) if ev.get("snoname") is Dictionary else "?",
								String(h.bone), on_bone.origin.snapped(Vector3.ONE * 0.01), (on_bone.basis.get_euler() * 57.3).snapped(Vector3.ONE), local.origin])
						break
	if String(ev.get("snoname", {}).get("name", "") if ev.get("snoname") is Dictionary else "") == "camera_rig":
		print("igc: %.1f s camera rig at locator %d %s (known %s)" % [t, int(ev.get("szSpawnLocatorName", 0)), xf.origin.snapped(Vector3.ONE * 0.1),
			locators.has(int(ev.get("szSpawnLocatorName", 0)))])
	var o := {"node": null, "root": null, "skel": null, "player": null, "actor": actor, "app": int(prep.apps.get(actor, -1)),
		"kind": add, "until": until, "attach": attach if attach != into else null}
	var there := in_world(ambient.actors, actor, xf.origin, veiled, objects.values().map(func(x): return x.node)) if add == 3 and ambient != null else {}
	if add == 1 and hero != null:
		var model: Node3D = hero.get("model")
		if hero.get_parent() != into:
			hero.reparent(into, false)
		hero.transform = xf
		_cloth_anew(model)
		hero.visible = true   # a shot that adds the player shows him again after a FadePlayers
		o.node = hero
		o.root = model
		o.player = hero.get("player")
	elif not there.is_empty():
		there.held = true
		if not _stood.has(there.node):
			_stood[there.node] = [there, (there.node as Node3D).transform]
		(there.node as Node3D).visible = true
		_taken[there.node] = true
		o.node = there.node
		o.root = there.node
		o.player = there.player
		o.held = there
		if int(ev.get("szSpawnLocatorName", 0)) != 0:
			(there.node as Node3D).transform = xf * Transform3D(Basis.from_scale(there.scale), Vector3.ZERO)
	elif ev.get("snoname") is Dictionary and int(ev.snoname.get("group", -1)) == 27:
		# a particle system as an object of the shot (blizzard, snow wisps, snow off a branch): the
		# view's emitter, at the object's place and size (flScale), until the object goes
		if view == null or not view.has_method("spawn_particle"):
			stats.skipped += 1
			return
		var holder := Node3D.new()
		holder.name = "p%d" % int(ev.snoname.sno)
		holder.transform = attach_xf * Transform3D(Basis.from_scale(Vector3.ONE * float(ev.get("flScale", 1.0))), Vector3.ZERO)
		attach.add_child(holder)
		var later: bool = view.spawn_particle(int(ev.snoname.sno), Vector3.ZERO, holder)
		if holder.get_child_count() == 0 and not later:   # a mesh particle or one without a sprite: not drawn yet
			holder.queue_free()
			stats["particles not drawn"] = int(stats.get("particles not drawn", 0)) + 1
			return
		var em := (holder.get_child(0) if holder.get_child_count() > 0 else null) as CPUParticles3D      # (none: a model's, or one still to be read)
		if em != null:
			print("igc: %.1f s particle %s: amount %d, life %.1f, size %.2f-%.2f x quad %s, holder scale %.2f, %s from the camera" % [t,
			String(ev.snoname.get("name", "")), em.amount, em.lifetime, em.scale_amount_min, em.scale_amount_max, (em.mesh as QuadMesh).size,
			float(ev.get("flScale", 1.0)), (camera.global_transform.affine_inverse() * holder.global_position).snapped(Vector3.ONE * 0.1) if camera != null and camera.is_inside_tree() else "?"])
		o.node = holder
		o.root = holder
		o.owned = true
		objects[id] = o
		stats["particles"] = int(stats.get("particles", 0)) + 1
		return
	elif ev.get("snoname") is Dictionary and int(ev.snoname.get("group", -1)) == 23:
		var light := _igc_light(ev, prep.get("lights", {}).get(_sno(ev.snoname)))
		if light == null:
			stats.skipped += 1
			return
		light.transform = attach_xf * light.transform
		if _no_shadows:
			light.shadow_enabled = false
		# tMatTexProjected.snoTex: the picture a spot throws (the bars of a window, leaves). The engine throws one only with a shadow.
		var pic := _projected(ev, prep.get("lights", {}).get(_sno(ev.snoname)))
		if light is SpotLight3D and prep.get("thrown", {}).has(pic):
			light.light_projector = prep.thrown[pic]
			stats["pictures thrown"] = int(stats.get("pictures thrown", 0)) + 1
		# Ours: one shadow at a time, the strongest light's that has one (a shot's three torch
		# lights stand within a hand of each other; their shadows all fall the same way, and each
		# drew the forest again: 13-18 frames a second). Not counting the small ones: the statue of
		# IGC_POP_5540 has three of 1 m, and two without shadows shone through its hood.
		if light.shadow_enabled and _reach(light) > SMALL_LIGHT:
			for oid in objects:
				var ol = (objects[oid] as Dictionary).get("node")
				if ol is Light3D and is_instance_valid(ol) and (ol as Light3D).shadow_enabled and _reach(ol) > SMALL_LIGHT:
					if float(ol.get_meta("intensity", 0.0)) >= float(light.get_meta("intensity", 0.0)):
						light.shadow_enabled = false
					else:
						(ol as Light3D).shadow_enabled = false
		attach.add_child(light)
		o.node = light
		o.root = light
		o.owned = true
		objects[id] = o
		stats["lights"] = int(stats.get("lights", 0)) + 1
		return
	elif ev.get("snoname") is Dictionary and int(ev.snoname.get("group", -1)) == 47:
		# TriggerEventAddObject.flBlendInTime (5 s is its default; 1 in 4,083 and 0 in 876, all but a few of them weathers).
		# OURS: the one a shot begins with is there at once, as the picture is cut.
		var delay := float((ev.get("tConditions", {}) as Dictionary).get("tDelay", 0.0))
		_apply_weather(prep.get("weathers", {}).get(_sno(ev.snoname), {}), String(ev.snoname.get("name", "")), float(ev.get("flBlendInTime", 0.0)) if delay > AT_ONCE else 0.0)
		return
	elif ev.get("snoname") is Dictionary and int(ev.snoname.get("group", -1)) == FogVolumes.GROUP:
		var of: Dictionary = (prep.get("fogs", {}) as Dictionary).get(_sno(ev.snoname), {})
		var fog: Node3D = FogVolumes.make(of) if not of.is_empty() else null
		if fog == null:
			stats.skipped += 1
			return
		fog.transform = attach_xf * fog.transform
		attach.add_child(fog)
		o.node = fog
		o.root = fog
		o.owned = true
		objects[id] = o
		stats["fogs"] = int(stats.get("fogs", 0)) + 1
		return
	elif ev.get("snoname") is Dictionary and int(ev.snoname.get("group", -1)) == Crowds.GROUP:
		if not (prep.get("crowds", {}) as Dictionary).has(_sno(ev.snoname)):      # (some name none)
			stats.skipped += 1
			return
		var crowd: Node3D = _crowds_made.get(_sno(ev.snoname))
		_crowds_made.erase(_sno(ev.snoname))
		if crowd == null:      # (a second time in the film)
			crowd = _crowd(prep.get("crowds", {}).get(_sno(ev.snoname), {}))
		crowd.transform = attach_xf * Transform3D(Basis.from_scale(Vector3.ONE * float(ev.get("flScale", 1.0))), Vector3.ZERO)
		attach.add_child(crowd)
		print("igc: %.1f s %s: %d bodies of %d kinds, %d left out, %d not made" % [t, crowd.name, crowd.bodies, crowd.kinds.size(), crowd.left_out, crowd.not_made])
		o.node = crowd
		o.root = crowd
		o.owned = true
		objects[id] = o
		stats["crowds"] = int(stats.get("crowds", 0)) + 1
		stats["people of crowds"] = int(stats.get("people of crowds", 0)) + crowd.bodies
		return
	elif ev.get("snoname") is Dictionary and int(ev.snoname.get("group", -1)) == 24 and prep.sets.has(_sno(ev.snoname)):
		o.node = _scenery(prep.sets[_sno(ev.snoname)], attach_xf)
		_unlit_wanted(o.node)
		attach.add_child(o.node)
		o.owned = true
		objects[id] = o
		stats["scenery"] = int(stats.get("scenery", 0)) + 1
		return
	elif prep.glbs.has(int(o.app)):
		var scene: Node3D = null
		var model := _model(int(o.app))
		if model != null:
			scene = model.duplicate()
		elif not (prep.skeletons.get(int(o.app), []) as Array).is_empty():
			scene = Node3D.new()   # nothing drawn (the camera rig): its bones only, below
		var nm := String(storage.sno_info(actor).get("name", ""))
		if scene != null and nm.contains("Sky_Plain"):
			scene.free()   # ours: a sky card whose material is not read hides the view; the sky stays ours
			scene = null
		if scene != null:
			# the object's own size (flScale, e.g. igc_crow's 0.5): its model and its clip's motion
			scene.transform = attach_xf * Transform3D(Basis.from_scale(Vector3.ONE * float(ev.get("flScale", 1.0))), Vector3.ZERO)
			attach.add_child(scene)
			o.node = scene
			o.root = scene
			var pl := AnimationPlayer.new()
			scene.add_child(pl)
			o.player = pl
			o.owned = true
			_wear_parts(scene, actor)
			_hang_cloth(scene, prep.get("cloth", {}).get(int(o.app), []), 0)
			# a torch's fire: the actor's own particles (fire_Torch_flames, embers, smoke) in its
			# ptMsgTriggeredEvents, placed at each event's transform.wp (the flame's offset).
			if view != null and view.has_method("spawn_particle"):
				for ap in _actor_particles(actor):
					view.spawn_particle(int(ap[0]), ap[1], scene)
	if o.node == null:
		stats.skipped += 1
		print("igc: %.1f s shot %s: object %d %s not added (add type %d, appearance %d, model %s)" % [t,
			str(storage.sno_info(int(e.shot)).get("name", e.shot)), id, str(storage.sno_info(actor).get("name", actor)),
			add, int(o.app), prep.glbs.has(int(o.app))])
		if String(ev.get("snoname", {}).get("name", "") if ev.get("snoname") is Dictionary else "") == "camera_rig":
			print("igc: camera rig not added: app %d, in glbs %s" % [int(o.app), prep.glbs.has(int(o.app))])
		return
	var found := (o.root as Node).find_children("*", "Skeleton3D", true, false)
	if not found.is_empty():
		o.skel = found[0]
	elif o.get("owned", false) and not (prep.skeletons.get(int(o.app), []) as Array).is_empty():
		# no skeleton in the GLB (the camera rig's one mesh is hidden): ours from the bind pose
		o.skel = _make_skeleton(prep.skeletons[int(o.app)])
		(o.node as Node3D).add_child(o.skel)
	if o.player != null and not (o.player as AnimationPlayer).has_animation_library("igc"):
		(o.player as AnimationPlayer).add_animation_library("igc", AnimationLibrary.new())
	objects[id] = o
	stats.objects += 1


# An actor's own particles: [particle, offset] of each group 27 event in its ptMsgTriggeredEvents.
# Read once per actor (the record's JSON was parsed again at every shot that adds the torch).
var _actor_fx := {}
func _actor_particles(actor: int) -> Array:
	if _actor_fx.has(actor):
		return _actor_fx[actor]
	var out := []
	var rec = JSON.parse_string(storage.record_json(actor))
	if rec is Dictionary:
		for me in rec.get("ptMsgTriggeredEvents", []):
			if not (me is Dictionary):
				continue
			for pev in me.get("ptTriggerEvent", []):
				if not (pev is Dictionary):
					continue
				var sn: Variant = pev.get("snoname", {})
				var psno := -1
				if sn is Dictionary:
					psno = int(sn.get("sno", -1))
				if psno > 0 and int(storage.sno_info(psno).get("group", -1)) == 27:
					var tr: Variant = pev.get("transform", {})
					var off := Vector3.ZERO
					if tr is Dictionary:
						var w: Variant = tr.get("wp", [])
						if w is Array and w.size() >= 3:
							off = Vector3(float(w[0]), float(w[1]), float(w[2]))
					out.append([psno, off])
	_actor_fx[actor] = out
	return out


static func _see_through(n: Node, alpha: float) -> void:
	for m in n.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		for i in mi.get_surface_override_material_count():
			var mat := mi.get_active_material(i)
			if mat is StandardMaterial3D:
				var c := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
				c.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				c.albedo_color.a = alpha
				c.cull_mode = BaseMaterial3D.CULL_DISABLED
				mi.set_surface_override_material(i, c)


# The crowds of the film (crowds.gd), made while it loads: one is some hundred nodes for each of its kinds.
var _crowds_made := {}      # crowd -> its node, until its shot adds it
func _crowd(data: Dictionary) -> Node3D:
	return Crowds.build(data, func(s: Node3D):
		Game.share_textures(s)
		_cut_outs(s)
		_unlit_wanted(s))


func _crowds_let_go() -> void:
	for c in _crowds_made.values():
		if is_instance_valid(c):
			(c as Node).free()
	_crowds_made = {}


# One model of a marker set, read once ("appearance:look").
func _set_template(key: String) -> void:
	if templates.has(key):
		return
	templates[key] = null
	var glb: PackedByteArray = prep.set_glbs.get(key, PackedByteArray())
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if not glb.is_empty() and doc.append_from_buffer(glb, "", state) == OK:
		var sc := doc.generate_scene(state)
		Game.share_textures(sc)
		for c in sc.get_children():
			if c is Node3D:
				(c as Node3D).transform = Transform3D.IDENTITY
		templates[key] = sc


# A marker set's models (its layout from marker_sets_layout) under one node at `xf`.
var templates := {}   # "app:look" -> a model scene (model space)
func _scenery(ll: Dictionary, xf: Transform3D) -> Node3D:
	var root := Node3D.new()
	root.transform = xf
	var ia: PackedInt32Array = ll.get("instances", PackedInt32Array())
	var il: PackedInt32Array = ll.get("looks", PackedInt32Array())
	var tf: PackedFloat32Array = ll.get("transforms", PackedFloat32Array())
	for i in ia.size():
		var key := "%d:%d" % [ia[i], il[i]]
		_set_template(key)
		if templates[key] == null:
			continue
		var k := i * 10
		var b := Basis(Quaternion(tf[k + 3], tf[k + 4], tf[k + 5], tf[k + 6])) * Basis.from_scale(Vector3(tf[k + 7], tf[k + 8], tf[k + 9]))
		var node: Node3D = (templates[key] as Node3D).duplicate()
		node.transform = Transform3D(b, Vector3(tf[k], tf[k + 1], tf[k + 2]))
		root.add_child(node)
	# the set's lights (the shot's lighting rigs, e.g. IGC_POP_8530_Lighting_v002), as the scene viewer places them
	for l in ll.get("lights", []):
		if float(l.get("intensity", 0.0)) <= 0.0 or int(l.get("affects", 0)) == AFFECTS_FOG:
			continue   # off, or for the fog alone (_igc_light)
		var n := _make_light(int(l.type), float(l.radius), float(l.falloff), float(l.hotspot), float(l.get("bias", 0.0)), l.color)
		if n == null:
			continue
		n.set_meta("intensity", float(l.intensity))
		n.transform = Transform3D(Basis(l.rotation), l.position) * n.transform
		root.add_child(n)
		stats["lights"] = int(stats.get("lights", 0)) + 1
	for f in ll.get("fogs", []):
		var fog := FogVolumes.make(f)
		if fog != null:
			root.add_child(fog)
	return root


static func _make_skeleton(bones: Array) -> Skeleton3D:
	var sk := Skeleton3D.new()
	var glob := []
	for b in bones:
		sk.add_bone(String(b.name))
		glob.append(Transform3D(Basis(b.rotation), b.position))
	for i in bones.size():
		var par := int(bones[i].parent)
		if par >= 0 and par < bones.size():
			sk.set_bone_parent(i, par)
		var rest: Transform3D = glob[i] if par < 0 or par >= bones.size() else (glob[par] as Transform3D).affine_inverse() * (glob[i] as Transform3D)
		sk.set_bone_rest(i, rest)
		sk.set_bone_pose_position(i, rest.origin)
		sk.set_bone_pose_rotation(i, rest.basis.get_rotation_quaternion())
	return sk


var _built := {}   # "<anim>:<appearance>" -> ClipAnim.build's [Animation, tracks bound]
func _animate(e: Dictionary) -> void:
	var ev: Dictionary = e.ev
	var o: Dictionary = objects.get(int(ev.get("dwActorID", -1)), {})
	if o.is_empty() or o.skel == null or o.player == null:
		print("igc: %.1f s animation %s for object %d: %s" % [t, String(storage.sno_info(int(e.get("anim", -1))).get("name", "?")),
			int(ev.get("dwActorID", -1)), "no such object" if o.is_empty() else "no skeleton or player"])
		return
	var key := "%d:%d:%d" % [int(e.get("anim", -1)), int(o.app), int(e.get("perm", 0))]
	var clip: Dictionary = prep.clips.get(key, {})
	if clip.is_empty() or int(clip.get("keys", 0)) == 0:
		stats["no clip"] = int(stats.get("no clip", 0)) + 1
		print("igc: %.1f s no clip %s for %s" % [t, String(storage.sno_info(int(e.get("anim", -1))).get("name", "?")),
			String(storage.sno_info(int(o.actor)).get("name", "?"))])
		return
	# The clip's own locator (szLocatorName): the actor plays it from there, not from where its
	# AddObject put it. IGC_CPD's player plays AnimKey_IGC_CPD1030 at the inn's locator and
	# AnimKey_IGC_CPD1040 (on the sled) at the one outside; the inn's people, taken from the world
	# at their own places, play the shots' clips at the inn's locator. Without it the body stayed
	# in the inn while the sled left, and the people stood inside one another.
	# Ours: at once (flLocatorBlend, the time of the move, is not played); the node keeps its size.
	var lh := int(ev.get("szLocatorName", 0))
	if lh != 0 and o.get("node") != null and o.get("attach") == null:
		var n: Node3D = o.node
		var into: Node3D = null
		var lx := Transform3D.IDENTITY
		if _from_stage(lh, locators, stage.locators if stage != null else {}):
			lx = stage.locators[lh]
			into = stage.world
		elif locators.has(lh):
			lx = locators[lh]
			into = world
		if into != null and is_instance_valid(n):
			if n.get_parent() != into:
				n.reparent(into, false)
			n.transform = lx * Transform3D(Basis.from_scale(n.transform.basis.get_scale()), Vector3.ZERO)
			_cloth_anew(o.root)
			print("igc: %.1f s object %d to the clip's locator %d %s" % [t, int(ev.get("dwActorID", -1)), lh, str(lx.origin)])
		else:
			stats.missing_locator += 1
			print("igc: %.1f s object %d: the clip's locator %d is not known" % [t, int(ev.get("dwActorID", -1)), lh])
	# built once per clip and model (the copies of a model share their node paths)
	if not _built.has(key):
		_built[key] = ClipAnim.build(clip, o.root, o.skel)
	var built: Array = _built[key]
	var anim: Animation = built[0]
	if int(built[1]) < (clip.tracks as Array).size():
		var other := {}
		for sk: Skeleton3D in o.root.find_children("*", "Skeleton3D", true, false):
			for tr in clip.tracks:
				if sk != o.skel and o.skel.find_bone(tr.bone) < 0 and sk.find_bone(tr.bone) >= 0:
					other[String(tr.bone)] = true
		var lost := []
		for tr in clip.tracks:
			if o.skel.find_bone(tr.bone) < 0 and not other.has(String(tr.bone)):
				lost.append(String(tr.bone))
		print("igc: %.1f s clip %s: %d of %d tracks bound, %d only on other skeletons %s, %d nowhere %s" % [t,
			String(storage.sno_info(int(e.get("anim", -1))).get("name", "?")), int(built[1]), (clip.tracks as Array).size(),
			other.size(), str(other.keys().slice(0, 8)), lost.size(), str(lost.slice(0, 8))])
	if not (clip.get("fov", PackedFloat32Array()) as PackedFloat32Array).is_empty():
		o["fov"] = {"t0": float(e.t), "rate": float(clip.fps) * float(ev.get("flAnimSpeedScale", 1.0)), "keys": clip.fov}
	anim.loop_mode = Animation.LOOP_LINEAR if int(ev.get("eAnimLoopMode", 0)) == 1 else Animation.LOOP_NONE
	var player: AnimationPlayer = o.player
	if not player.has_animation_library("igc"):   # taken off after an earlier cutscene (drop_clips)
		player.add_animation_library("igc", AnimationLibrary.new())
	var lib: AnimationLibrary = player.get_animation_library("igc")
	var name := "c%d" % int(e.get("anim", 0)) if int(e.get("perm", 0)) == 0 else "c%d_%d" % [int(e.anim), int(e.perm)]
	if lib.has_animation(name):
		lib.remove_animation(name)
	lib.add_animation(name, anim)
	var blend := blend_time(ev, clip)
	player.play("igc/" + name, blend)
	player.speed_scale = float(ev.get("flAnimSpeedScale", 1.0))
	stats.clips += 1
	if not o.get("owned", false) and not (player in _lent):
		_lent.append(player)


# A camera marker's axes (X forward, Z up) as Godot's camera's (-Z forward, Y up).
static func _camera_pose(at: Transform3D) -> Transform3D:
	var fwd := at.basis.x.normalized()
	var right := fwd.cross(at.basis.z).normalized()
	return Transform3D(Basis(right, right.cross(fwd), -fwd), at.origin)


# The camera off the rig, standing in a world by itself; its pose there before, if it was in it.
func _free_camera(on_stage: bool):
	var into: Node3D = stage.world if on_stage else world
	var was = null
	if camera == null:
		camera = Camera3D.new()
	elif camera.get_parent() != null:
		if camera.is_inside_tree() and into.is_ancestor_of(camera):
			was = into.global_transform.affine_inverse() * camera.global_transform
		camera.get_parent().remove_child(camera)
	into.add_child(camera)
	camera.make_current()
	_show_world(on_stage)
	stats.cameras += 1
	return was


func _camera_to_marker(e: Dictionary) -> void:
	var ev: Dictionary = e.ev
	var h := int(ev.get("szCameraMarker", 0))
	var on_stage: bool = _from_stage(h, camera_markers, stage.camera_markers if stage != null else {})
	var m: Dictionary = stage.camera_markers[h] if on_stage else camera_markers.get(h, {})
	if m.is_empty():
		print("igc: %.1f s no camera marker %d" % [t, h])
		return
	var was = _free_camera(on_stage)
	var to := _camera_pose(m.at)
	var length := float(ev.get("tDuration", 0.0))
	_cam_track = {"t0": float(e.t), "len": length, "poses": [was, to] if was != null and length > 0.0 else [to], "first": 0.0, "last": 1.0, "easing": int(ev.get("eBlendEasing", 0))}
	_fov_of = -1
	var angle := rad_to_deg(float(m.fov)) if float(m.fov) > 0.0 else fov
	_fov_track = {"t0": float(e.t), "len": length if was != null else 0.0, "from": fov, "to": angle, "easing": int(ev.get("eBlendEasing", 0))}
	_step_camera()
	print("igc: %.1f s camera at marker %d, %.1f degrees" % [t, h, angle])
	_report_camera.call_deferred(int(e.shot))


# The film's camera goes over into the play camera (observers.gd), where the hero will stand after it: 21 shots end so. The
# play camera's own (1526, or none named) is the one in the view, with the player's own zoom; another is set up by its record.
func _camera_to_play(e: Dictionary) -> void:
	var ev: Dictionary = e.ev
	var m := Observers.of_event(ev)
	if view_camera == null or not is_instance_valid(view_camera) or hero == null or hero_was.is_empty():
		return
	var own: Dictionary = hero.observers.own if hero.get("observers") != null else {}
	var o: Dictionary = Observers.read(Game.storage, int(m.id)) if int(m.id) > 0 and int(m.id) != int(own.get("id", 0)) else {}
	var was = _free_camera(false)
	var to := world.global_transform.affine_inverse() * view_camera.global_transform
	var angle: float = view_camera.fov
	if not o.is_empty():
		to = Observers.pose(o, (hero_was.transform as Transform3D).origin)
		angle = rad_to_deg(float(o.fov))
	var length := float(m.seconds) if was != null else 0.0
	_cam_track = {"t0": float(e.t), "len": length, "poses": [was, to] if length > 0.0 else [to], "first": 0.0, "last": 1.0, "easing": int(m.easing)}
	_fov_of = -1
	_fov_track = {"t0": float(e.t), "len": length, "from": fov, "to": angle, "easing": int(m.easing)}
	_step_camera()
	print("igc: %.1f s the camera goes to the play camera in %.1f s (observer %d)" % [t, length, int(m.id)])


# Ours: a curve through the path's nodes, each piece by its length.
func _camera_on_path(e: Dictionary) -> void:
	var ev: Dictionary = e.ev
	var h := int(ev.get("szSplineName", 0))
	var on_stage: bool = _from_stage(h, camera_paths, stage.camera_paths if stage != null else {})
	var nodes: Array = stage.camera_paths[h] if on_stage else camera_paths.get(h, [])
	if nodes.is_empty():
		print("igc: %.1f s no camera path %d" % [t, h])
		return
	_free_camera(on_stage)
	_fov_of = -1
	_cam_track = {"t0": float(e.t), "len": float(ev.get("tDuration", 0.0)), "poses": nodes.map(func(n): return _camera_pose(n)),
		"first": float(ev.get("flFirstPercent", 0.0)), "last": float(ev.get("flLastPercent", 1.0)), "easing": int(ev.get("eEasing", 0))}
	_step_camera()
	print("igc: %.1f s camera on path %d, %d nodes" % [t, h, nodes.size()])
	_report_camera.call_deferred(int(e.shot))


# The camera's place and angle at this moment.
func _step_camera() -> void:
	if camera == null:
		return
	if not _cam_track.is_empty():
		var poses: Array = _cam_track.poses
		var u := clampf((t - float(_cam_track.t0)) / float(_cam_track.len), 0.0, 1.0) if float(_cam_track.len) > 0.0 else 1.0
		var way := lerpf(float(_cam_track.first), float(_cam_track.last), Observers.eased(int(_cam_track.get("easing", 0)), u))
		var total := 0.0
		for i in range(1, poses.size()):
			total += maxf(poses[i].origin.distance_to(poses[i - 1].origin), 1e-4)
		var left := way * total
		camera.transform = poses[0] if poses.size() == 1 or way <= 0.0 else poses[-1]
		for i in range(1, poses.size()):
			var d := maxf(poses[i].origin.distance_to(poses[i - 1].origin), 1e-4)
			if left < d:
				var a: Transform3D = poses[i - 1]
				var b: Transform3D = poses[i]
				var k := left / d
				camera.transform = Transform3D(Basis(a.basis.get_rotation_quaternion().slerp(b.basis.get_rotation_quaternion(), k)),
					a.origin.cubic_interpolate(b.origin, poses[maxi(i - 2, 0)].origin, poses[mini(i + 1, poses.size() - 1)].origin, k))
				break
			left -= d
	if _fov_of >= 0 and objects.has(_fov_of) and (objects[_fov_of] as Dictionary).has("fov"):
		var f: Dictionary = objects[_fov_of].fov
		var keys: PackedFloat32Array = f.keys
		var at := clampf((t - float(f.t0)) * float(f.rate), 0.0, keys.size() - 1.0)
		fov = rad_to_deg(lerpf(keys[int(at)], keys[mini(int(at) + 1, keys.size() - 1)], at - int(at)))
	elif not _fov_track.is_empty():
		var u := clampf((t - float(_fov_track.t0)) / float(_fov_track.len), 0.0, 1.0) if float(_fov_track.len) > 0.0 else 1.0
		fov = lerpf(float(_fov_track.from), float(_fov_track.to), Observers.eased(int(_fov_track.get("easing", 0)), u))
	# the angle is the picture's height; under the bars the window shows more, so it is set across
	var size := get_viewport().get_visible_rect().size
	if size.x < size.y * PICTURE_ASPECT:
		camera.keep_aspect = Camera3D.KEEP_WIDTH
		camera.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(fov) * 0.5) * PICTURE_ASPECT))
	else:
		camera.keep_aspect = Camera3D.KEEP_HEIGHT
		camera.fov = fov


func _attach_camera(e: Dictionary) -> void:
	var ev: Dictionary = e.ev
	var o: Dictionary = objects.get(int(ev.get("dwObjectID", -1)), {})
	if o.is_empty() or o.skel == null:
		print("igc: %.1f s AttachCamera to %d: %s" % [t, int(ev.get("dwObjectID", -1)), "no such object" if o.is_empty() else
			"no skeleton (app %d, glb %d bytes, %d bones)" % [int(o.app), (prep.glbs.get(int(o.app), PackedByteArray()) as PackedByteArray).size(),
			(prep.skeletons.get(int(o.app), []) as Array).size()]])
		return
	var skel: Skeleton3D = o.skel
	var hash := int(ev.get("tHardpointLink", {}).get("tInfo", {}).get("dwHash", CAMERA_HARDPOINT))
	var hp: Dictionary = {}
	for h in prep.hardpoints.get(int(o.app), []):
		if int(h.hash) == hash:
			hp = h
	var parent: Node3D = skel
	var at := Transform3D.IDENTITY
	if not hp.is_empty():
		at = Transform3D(Basis(hp.rotation), hp.position)
		var b := skel.find_bone(hp.bone) if String(hp.bone) != "" else -1
		if b >= 0:
			var att := BoneAttachment3D.new()
			att.bone_name = hp.bone
			skel.add_child(att)
			parent = att
			at = skel.get_bone_global_rest(b).affine_inverse() * at
	_cam_track = {}
	if int(ev.get("fUseAnimationFieldOfView", 0)) != 0:
		_fov_of = int(ev.get("dwObjectID", -1))
		_fov_track = {}
	if camera == null:
		camera = Camera3D.new()
	if camera.get_parent() != null:
		camera.get_parent().remove_child(camera)
	var holder := Node3D.new()
	holder.transform = at
	parent.add_child(holder)
	holder.add_child(camera)
	camera.transform = Transform3D(camera_fix, Vector3.ZERO)
	camera.make_current()
	_show_world(stage != null and stage.world.is_ancestor_of(camera))
	stats.cameras += 1
	_report_camera.call_deferred(int(e.shot))
	if shots_dir != "":
		_cut_picture(t)


# For checks (--shots-every): a picture 0.5 s into each camera cut, named by the cutscene time.
func _cut_picture(at: float) -> void:
	await get_tree().create_timer(0.5).timeout
	if camera != null and camera.is_inside_tree():
		var c := world.global_transform.affine_inverse() * camera.global_transform
		print("igc: %.1f s cut %.1f camera at %s fwd %s" % [t, at, c.origin.snapped(Vector3.ONE * 0.1), (-c.basis.z).snapped(Vector3.ONE * 0.01)])
	var img := get_viewport().get_texture().get_image()
	img.resize(img.get_width() / 2, img.get_height() / 2)
	img.save_png("%s/cut_%06.1f.png" % [shots_dir, at])


func _check_shot() -> void:
	for id in objects:
		var o: Dictionary = objects[id]
		if o.node != null and int(o.actor) > 0 and camera != null and camera.is_inside_tree():
			var n := o.node as Node3D
			var c := camera.global_transform
			var at := n.global_transform.origin
			if o.skel != null and (o.skel as Skeleton3D).get_bone_count() > 1:
				var sk := o.skel as Skeleton3D
				at = sk.global_transform * sk.get_bone_global_pose(mini(1, sk.get_bone_count() - 1)).origin
			var rel := c.affine_inverse() * at
			var in_world := (world.global_transform.affine_inverse() * at) if world != null else at
			print("igc: at %.1f s %s %s from the camera (x right, y up, -z ahead), %s in the world" % [t, String(storage.sno_info(int(o.actor)).get("name", "?")).left(28), rel.snapped(Vector3.ONE * 0.1), in_world.snapped(Vector3.ONE * 0.1)])
	if camera != null and camera.is_inside_tree() and world != null:
		var cw := world.global_transform.affine_inverse() * camera.global_transform
		print("igc: at %.1f s the camera is at %s in the world, looking along %s" % [t, cw.origin.snapped(Vector3.ONE * 0.1), (-cw.basis.z).normalized().snapped(Vector3.ONE * 0.01)])
	print("igc: so far %s" % str(stats))
	for f in shot_pick:
		_pick(f)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shot_path)
	print("igc: picture ", shot_path)
	get_tree().quit()


func _end_movie_sound() -> void:
	if _movie_sound != null:
		_movie_sound.end()
	_movie_sound = null


# Shows the stage in place of the game's view, or back.
func _show_world(on_stage: bool) -> void:
	if stage == null:
		return
	stage.visible = on_stage
	if view != null:
		view.visible = not on_stage


# For checks: where the camera stands and looks (scene space), next to the shot's actors.
func _report_camera(shot: int) -> void:
	await get_tree().process_frame
	if camera == null or not camera.is_inside_tree():
		return
	var inv := world.global_transform.affine_inverse()
	var c := inv * camera.global_transform
	var b := c.basis
	var near := []
	for id in objects:
		var o: Dictionary = objects[id]
		if o.node != null and o.node != camera and int(o.actor) > 0:
			var p: Vector3 = (inv * (o.node as Node3D).global_transform).origin
			near.append("%s %s" % [String(storage.sno_info(int(o.actor)).get("name", "?")).left(24), p.snapped(Vector3.ONE * 0.1)])
	print("igc: %.1f s shot %s camera at %s fwd(-z) %s x %s y %s | %s" % [t, storage.sno_info(shot).get("name", shot),
		c.origin.snapped(Vector3.ONE * 0.1), (-b.z).snapped(Vector3.ONE * 0.01), b.x.snapped(Vector3.ONE * 0.01),
		b.y.snapped(Vector3.ONE * 0.01), ", ".join(near.slice(0, 6))])


func _say(e: Dictionary) -> void:
	var ev: Dictionary = e.ev
	var node := int(ev.get("dwConversationNodeID", -1))
	var sp: Dictionary = prep.nodes.get(node, {})
	var player_line := String(sp.get("name", "")) == "Player"
	var text := _line_text(prep.texts, node, player_line)
	if text == "":
		return
	var who := ""
	if not player_line and not sp.is_empty():
		who = String(prep.speakers.get(int(sp.sno), ""))
		# (a speaker whose record has no name text, the priest of the vision, is shown without one)
	print("igc: %.1f s line %d %s: %s" % [t, node, who if who != "" else ("(hero)" if player_line else "(narrator)"), text])
	line.emit(who, text)
	var line_idx := int(sp.get("line", -1))
	if line_idx >= 0 and int(prep.get("voice_bank", -1)) > 0:
		_play_voice(int(prep.voice_bank), line_idx)
	line_until = t + maxf(1.5, float(ev.get("tDuration", 3.0)))
	stats.lines += 1


# As quest_runner.gd: "Line<node>.<hash>[.<Cls>][.<F|M>]".
func _line_text(texts: Dictionary, node: int, player: bool) -> String:
	var base := ""
	var prefix := "Line%d." % node
	for k in texts:
		var ks := String(k)
		if ks.begins_with(prefix):
			base = prefix + ks.split(".")[1]
			break
	if base == "":
		return ""
	var g := "F" if female else "M"
	var tries := ["%s.%s.%s" % [base, hero_class, g], "%s.%s" % [base, hero_class]] if player else []
	if female:
		tries.append(base + ".F")
	tries.append(base)
	for k in tries:
		if texts.has(k):
			return String(texts[k])
	return ""


func _remove(id: int) -> void:
	var o: Dictionary = objects[id]
	objects.erase(id)
	if _key_values.erase(id) and o.get("root") is Node and is_instance_valid(o.root):
		LaidValues.end_keys(o.root)
	if camera != null and is_instance_valid(o.node) and camera.is_inside_tree() and (o.node as Node).is_ancestor_of(camera):
		camera.get_parent().remove_child(camera)
	if o.get("owned", false):
		if is_instance_valid(o.node):   # else gone with the object it hung on
			(o.node as Node).queue_free()
	elif o.has("held"):
		o.held.held = false
	if o.get("attach") != null and is_instance_valid(o.attach):
		(o.attach as Node).queue_free()


func stop() -> void:
	for m in _models.values():
		if m != null and is_instance_valid(m):
			(m as Node).free()
	_models.clear()
	if not playing:
		return
	playing = false
	Shakes.film = false
	_end_extra(true)
	_end_movie_sound()
	if movie != null:
		movie.close()
	movie = null
	if movie_rect != null and is_instance_valid(movie_rect):
		movie_rect.visible = false
	_restore_weather()
	if _music_player != null:
		_music_player.stop()
	for pl in _sound_players:
		pl.queue_free()
	_sound_players.clear()
	for id in objects.keys():
		_remove(id)
	for k in templates:
		if templates[k] != null:
			(templates[k] as Node).free()
	templates = {}
	if camera != null:
		camera.queue_free()
		camera = null
	for mi in hidden:
		if is_instance_valid(mi):
			mi.visible = true
	hidden = []
	for n in faded:
		if is_instance_valid(n):
			(n as Node3D).visible = true
	faded = []
	if _hero_faded and hero != null and is_instance_valid(hero):
		hero.visible = true
	_hero_faded = false
	_taken.clear()
	# Those it took from the world stand where they stood before it (OURS: the game's server places them by their markers).
	# Prava, Lorath, Neyrelle and Donan (578010) all stayed at the film's one place, 1.1 m from their markers, in the pose it
	# was cut in: the next talk did not find her.
	for n in _stood:
		if not is_instance_valid(n):
			continue
		var of: Dictionary = _stood[n][0]
		(n as Node3D).transform = _stood[n][1]
		var pl = of.get("player")
		if pl is AnimationPlayer and is_instance_valid(pl) and not of.get("dead", false) and String((pl as AnimationPlayer).assigned_animation).begins_with("igc/"):
			if (pl as AnimationPlayer).has_animation("idle"):
				(pl as AnimationPlayer).play("idle")
	_stood = {}
	for n in veiled:   # only those the start hid: actors hidden by their condition stay hidden
		if is_instance_valid(n):
			(n as Node3D).visible = true
	veiled = []
	# the last ScreenFade (to a colour, at the end) must not stay over the game: it left a plain
	# grey screen after the opening, the hero walking unseen behind it
	fade_len = 0.0
	if fade_rect != null and is_instance_valid(fade_rect):
		fade_rect.get_parent().queue_free()
		fade_rect = null
	_bars.clear()
	if view_camera != null:
		view_camera.make_current()
	_show_world(false)
	if hero != null and not hero_was.is_empty():
		if hero_parent != null and hero.get_parent() != hero_parent:
			hero.reparent(hero_parent, false)
		hero.transform = hero_was.transform
		hero.set("controlled", hero_was.controlled)
		if hero.has_method("_play"):
			hero.call("_play", "idle")
	line.emit("", "")
	print("igc: done, %s" % str(stats))
	finished.emit()


# Lets go of all the cutscene read, once it is over (`finished` was told): the models, materials,
# clips, sounds and voices, and the view's particles read for it alone. What the world or the hero
# still shows holds its own materials and meshes, and stays. The node itself stays, light, until the
# next cutscene: it goes on with the world's lit particles and small casters (_step_lights), and with
# the line it may still be saying. Returns the players of the hero and of the world's actors that hold its
# clips (drop_clips, when they play something else).
var _lent := []   # AnimationPlayers not the cutscene's own that were given its clips
func release() -> Array:
	for made in _part_models.values():
		for m in made:
			if is_instance_valid(m):
				(m as Node).free()
	_part_models.clear()
	_crowds_let_go()
	if view != null and is_instance_valid(view) and view.has_method("forget_particles"):
		view.forget_particles(_warmed)
	_warmed = []
	prep = {}
	for d in [objects, _built, _voices, _sounds, _music_read, _drift_mats, _vat_mats, _vat_ids, _actor_fx, _key_tracks, _key_values, _cut_cache, _unlit_wait, _unlit_seen]:
		(d as Dictionary).clear()
	var lent := _lent
	_lent = []
	return lent


# Takes the cutscenes' clips off the players in `lent`; returns those that still play or hold one
# (their pose is that clip's), to be asked again.
static func drop_clips(lent: Array) -> Array:
	var left := []
	for p in lent:
		if not is_instance_valid(p) or not (p as AnimationPlayer).has_animation_library("igc"):
			continue
		if String((p as AnimationPlayer).assigned_animation).begins_with("igc/"):
			left.append(p)
		else:
			(p as AnimationPlayer).remove_animation_library("igc")
	return left


# For checks: the meshes under a point of the window (its fraction), nearest first: their boxes
# the ray goes through, each with its node path and its surfaces' materials.
func _pick(f: Vector2) -> void:
	if camera == null:
		return
	var px := f * get_viewport().get_visible_rect().size
	var from := camera.project_ray_origin(px)
	var dir := camera.project_ray_normal(px)
	var hits := []
	for n in get_tree().root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if not mi.is_visible_in_tree() or mi.mesh == null:
			continue
		var inv := mi.global_transform.affine_inverse()
		var a := inv * from
		var d := (inv.basis * dir).normalized()
		var hit = mi.get_aabb().intersects_ray(a, d)
		if hit == null:
			continue
		var faces := mi.mesh.get_faces()
		var best := INF
		for i in range(0, faces.size(), 3):
			var h = Geometry3D.ray_intersects_triangle(a, d, faces[i], faces[i + 1], faces[i + 2])
			if h != null:
				best = minf(best, (mi.global_transform * (h as Vector3)).distance_to(from))
		if best == INF:
			continue
		var mats := []
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s)
			var more := ""
			if m is BaseMaterial3D:
				var bm := m as BaseMaterial3D
				more = " tex %s metal %.1f%s rough %.1f%s transp %d" % ["yes" if bm.albedo_texture != null else "NO", bm.metallic, "t" if bm.metallic_texture != null else "",
					bm.roughness, "t" if bm.roughness_texture != null else "", bm.transparency]
			mats.append((m.resource_name if m != null else "-") + ("/" + m.get_class() if m != null else "") + more)
		hits.append([best, str(mi.get_path()).right(90), mats])
	hits.sort_custom(func(x, y): return x[0] < y[0])
	for h in hits.slice(0, 4):
		print("igc: pick %s %.1f m %s %s" % [f, h[0], h[1], str(h[2]).left(420)])


# For checks: what lies straight under (and over) the nodes whose name holds `text`: every mesh a
# vertical line through the node's middle (its bones' mean, when it has a skeleton) crosses, with
# the height of the crossing over the node's own origin, hidden meshes marked.
func _under(text: String) -> void:
	var up := (world.global_transform.basis.z).normalized() if world != null else Vector3.UP
	var seen := 0
	for n in get_tree().root.find_children("*", "Node3D", true, false):
		if not String(n.name).to_lower().contains(text.to_lower()) or not (n as Node3D).is_visible_in_tree():
			continue
		var at: Vector3 = (n as Node3D).global_position
		var sk := n.find_children("*", "Skeleton3D", true, false)
		if n is Skeleton3D:
			sk = [n]
		if not sk.is_empty() and (sk[0] as Skeleton3D).get_bone_count() > 0:
			var s3 := sk[0] as Skeleton3D
			var sum := Vector3.ZERO
			var low := INF
			for b in s3.get_bone_count():
				var bp: Vector3 = s3.global_transform * s3.get_bone_global_pose(b).origin
				sum += bp
				low = minf(low, (bp - (n as Node3D).global_position).dot(up))
			at = sum / s3.get_bone_count()
			print("igc: under %s: bones' middle %.2f m over its origin, lowest bone %.2f m" % [n.name, (at - (n as Node3D).global_position).dot(up), low])
		seen += 1
		if seen > 3:
			break
		var base: Vector3 = (n as Node3D).global_position
		var from := at + up * 200.0
		var hits := []
		for m in get_tree().root.find_children("*", "MeshInstance3D", true, false):
			var mi := m as MeshInstance3D
			if mi.mesh == null or n.is_ancestor_of(mi):
				continue
			var inv := mi.global_transform.affine_inverse()
			var a := inv * from
			var d := (inv.basis * -up).normalized()
			if mi.get_aabb().intersects_ray(a, d) == null:
				continue
			var faces := mi.mesh.get_faces()
			for i in range(0, faces.size(), 3):
				var h = Geometry3D.ray_intersects_triangle(a, d, faces[i], faces[i + 1], faces[i + 2])
				if h != null:
					hits.append([((mi.global_transform * (h as Vector3)) - base).dot(up), str(mi.get_path()).right(70), mi.is_visible_in_tree()])
		hits.sort_custom(func(x, y): return x[0] > y[0])
		print("igc: under %s at scene %s: %d crossings" % [n.name, str((world.global_transform.affine_inverse() * at).snapped(Vector3.ONE * 0.1)) if world != null else "?", hits.size()])
		for h in hits.slice(0, 14):
			print("igc: under   %+.2f m %s%s" % [h[0], h[1], "" if h[2] else " HIDDEN"])
	if seen == 0:
		print("igc: under '%s': no such node" % text)


# A model drawn opaque whose colour texture is mostly see-through (IGC_popcard_staticmesh: a
# grass silhouette on a card, its material "alpha 0", IGC_doublesided_pbr): drawn whole it was a
# dark board over the camera. Ours: cut at half alpha when at least a fifth of the texture is
# below it (sampled on a 32 x 32 grid), as the game's card shows only its shape (rules
# cutscene.cutout_alpha, cutscene.cutout_share).
var _cut_cache := {}

# A material whose shader is an unlit one (vfx_actor_opaque_uber_unlit_alphatest: the painted sky
# card DruLair_Sky_01_Matte behind the opening's last shots) glows by itself in the game; the
# model file gives it as an ordinary lit material, so it came out as a dim brown board. Its record
# is read when the worker is idle (the storage serves one thread at a time) and the material is
# made unshaded with the record's values (igc_materials.gd unlit_values).
var _unlit_wait := {}   # material record -> [materials]
var _unlit_seen := {}

func _unlit_wanted(root: Node) -> void:
	if root == null:
		return
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i) as BaseMaterial3D
			if m == null or not m.resource_name.begins_with("material_"):
				continue
			var id := int(m.resource_name.trim_prefix("material_"))
			if id <= 0 or _unlit_seen.has(m.get_instance_id()):
				continue
			_unlit_seen[m.get_instance_id()] = true
			if not _unlit_wait.has(id):
				_unlit_wait[id] = []
			(_unlit_wait[id] as Array).append(m)


func _unlit_step() -> void:
	if _unlit_wait.is_empty() or Game.busy or storage == null:
		return
	var left := 4   # records a frame
	for id in _unlit_wait.keys():
		var v := IgcMat.unlit_values(storage, int(id))
		if not v.is_empty():
			for m in _unlit_wait[id]:
				var bm := m as BaseMaterial3D
				if bm == null:
					continue
				bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				bm.albedo_color = Color(v.colour.x, v.colour.y, v.colour.z, bm.albedo_color.a)
			print("igc: material %d (%s) unlit: colour %s" % [int(id), String(v.shader), (v.colour as Vector3).snapped(Vector3.ONE * 0.01)])
		_unlit_wait.erase(id)
		left -= 1
		if left <= 0:
			break

func _cut_outs(scene: Node) -> void:
	var cut_alpha := Rules.num("cutscene.cutout_alpha", 0.5)
	var cut_most := Rules.num("cutscene.cutout_share", 0.2) * 1024.0   # of the grid's 32 x 32 samples
	for n in scene.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i) as BaseMaterial3D
			if m == null or m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or m.albedo_texture == null:
				continue
			var key := m.albedo_texture.get_rid().get_id()
			if not _cut_cache.has(key):
				var img := m.albedo_texture.get_image()
				var clear := 0
				if img != null and not img.is_empty():
					if img.is_compressed():
						img.decompress()
					for y in 32:
						for x in 32:
							if img.get_pixel(x * img.get_width() / 32, y * img.get_height() / 32).a < cut_alpha:
								clear += 1
				_cut_cache[key] = float(clear) >= cut_most
			if _cut_cache[key]:
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				m.alpha_scissor_threshold = cut_alpha


func _plan_shot(s: Dictionary) -> void:
	for f in s.get("pick", []):
		_pick(Vector2(float(f[0]), float(f[1])))
	var png := String(s.get("png", "user://igc_plan.png"))
	if bool(s.get("perf", false)):
		for sv: SubViewport in get_tree().root.find_children("*", "SubViewport", true, false):
			RenderingServer.viewport_set_measure_render_time(sv.get_viewport_rid(), true)
		for i in 4:
			await RenderingServer.frame_post_draw
		for sv: SubViewport in get_tree().root.find_children("*", "SubViewport", true, false):
			var vr := sv.get_viewport_rid()
			print("igc: plan perf %s: cpu %.1f ms gpu %.1f ms, draw calls %d, objects %d, primitives %d, shadow casters? frame setup %.1f ms" % [sv.name,
				RenderingServer.viewport_get_measured_render_time_cpu(vr), RenderingServer.viewport_get_measured_render_time_gpu(vr),
				RenderingServer.viewport_get_render_info(vr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
				RenderingServer.viewport_get_render_info(vr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME),
				RenderingServer.viewport_get_render_info(vr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME),
				RenderingServer.get_frame_setup_time_cpu()])
			print("igc: plan perf   shadow pass: draw calls %d, objects %d, primitives %d" % [
				RenderingServer.viewport_get_render_info(vr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
				RenderingServer.viewport_get_render_info(vr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME),
				RenderingServer.viewport_get_render_info(vr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)])
	if bool(s.get("textures", false)):
		_texture_report()
	for nm in s.get("under", []):
		_under(String(nm))
	# "find": nodes whose name holds this text: where they stand and whether the camera sees them
	var want := String(s.get("find", "")).to_lower()
	if want != "":
		var hits := 0
		for n3: Node3D in get_tree().root.find_children("*", "Node3D", true, false):
			if not String(n3.name).to_lower().contains(want):
				continue
			hits += 1
			var cam_ok := camera != null and camera.is_inside_tree()
			print("igc: plan find %s at %s visible %s, %.1f m from the camera, in frame %s" % [n3.name, n3.global_position, n3.is_visible_in_tree(),
				n3.global_position.distance_to(camera.global_position) if cam_ok else -1.0,
				camera.is_position_in_frustum(n3.global_position + Vector3(0, 1.5, 0)) if cam_ok else false])
			var box := AABB()
			var first := true
			for mi: MeshInstance3D in n3.find_children("*", "MeshInstance3D", true, false):
				var b: AABB = mi.global_transform * mi.get_aabb()
				box = b if first else box.merge(b)
				first = false
			print("igc: plan find   box %s size %s basis x %s z %s | camera at %s looking %s fov %.1f" % [box.position, box.size, n3.global_basis.x, n3.global_basis.z,
				camera.global_position if cam_ok else Vector3.ZERO, -camera.global_basis.z if cam_ok else Vector3.ZERO, camera.fov if cam_ok else 0.0])
		if hits == 0:
			print("igc: plan find '%s': no such node" % want)
	if bool(s.get("lights", false)):
		for l: Light3D in get_tree().root.find_children("*", "Light3D", true, false):
			if l.is_visible_in_tree() and (l is DirectionalLight3D or camera == null or not camera.is_inside_tree() or l.global_position.distance_to(camera.global_position) < 15.0):
				print("igc: plan light %s %s energy %.2f range %.1f colour %s, %.1f m from the camera, at %s shadow %s" % [l.get_class(), l.name, l.light_energy,
					(l as OmniLight3D).omni_range if l is OmniLight3D else ((l as SpotLight3D).spot_range if l is SpotLight3D else 0.0), l.light_color,
					l.global_position.distance_to(camera.global_position) if camera != null and camera.is_inside_tree() else -1.0, l.global_position, l.shadow_enabled])
	var vary: Array = s.get("vary", [])
	if vary.is_empty():
		vary = [{"name": "", "set": {}}]
	for v in vary:
		for k in (v.get("set", {}) as Dictionary):
			_plan_set(String(k), v.set[k])
		for i in 3:
			await RenderingServer.frame_post_draw
		if bool(s.get("perf", false)):
			var t0 := Time.get_ticks_usec()
			for i in 12:
				await RenderingServer.frame_post_draw
			var line := "igc: plan frame %.1f s [%s]: %.1f ms" % [t, String(v.get("name", "")), (Time.get_ticks_usec() - t0) / 12000.0]
			for sv: SubViewport in get_tree().root.find_children("*", "SubViewport", true, false):
				var vr := sv.get_viewport_rid()
				line += " | cpu %.1f gpu %.1f" % [RenderingServer.viewport_get_measured_render_time_cpu(vr), RenderingServer.viewport_get_measured_render_time_gpu(vr)]
			print(line)
			print("igc: plan memory %.1f s: static %d MB, video %d MB (textures %d, buffers %d), %d objects, %d nodes, %d resources, process %d MB" % [t,
				Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
				Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0, Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0,
				Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
				Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT), OS.get_static_memory_usage() / 1048576.0])
		var out := png if String(v.get("name", "")) == "" else png.get_basename() + "_" + String(v.name) + ".png"
		get_viewport().get_texture().get_image().save_png(out)
		print("igc: plan %.1f s picture %s" % [t, out])
		for oid in objects:   # for checks: where each animated object stands at the picture
			var oo: Dictionary = objects[oid]
			if oo.get("skel") != null and oo.get("node") != null and is_instance_valid(oo.node):
				var on: Node3D = oo.node
				var pl: AnimationPlayer = oo.get("player")
				print("igc: plan   object %d %s at %s, %s, in tree %s, clip %s at %.1f s" % [int(oid), String(storage.sno_info(int(oo.get("actor", -1))).get("name", "?")),
					str(on.global_position.snapped(Vector3.ONE * 0.1)), "shown" if on.is_visible_in_tree() else "hidden", str(on.is_inside_tree()),
					pl.current_animation if pl != null else "-", pl.current_animation_position if pl != null and pl.is_playing() else -1.0])
				var sk: Skeleton3D = oo.skel
				var shown_meshes := 0
				var all_meshes := on.find_children("*", "MeshInstance3D", true, false)
				for mi in all_meshes:
					if (mi as MeshInstance3D).is_visible_in_tree():
						shown_meshes += 1
				var far := Vector3.ZERO   # the bone farthest from the node: where the clip carried the body
				for b in mini(sk.get_bone_count(), 8):
					var bp: Vector3 = (sk.global_transform * sk.get_bone_global_pose(b)).origin
					if bp.distance_to(on.global_position) > far.distance_to(on.global_position) or b == 0:
						far = bp
				print("igc: plan     %d of %d meshes shown, %d bones, body near %s, camera %s" % [shown_meshes, all_meshes.size(), sk.get_bone_count(),
					str(far.snapped(Vector3.ONE * 0.1)), str(camera.global_position.snapped(Vector3.ONE * 0.1)) if camera != null else "-"])
	if plan.is_empty():
		get_tree().quit()
	_held = false


# For checks: the textures the drawn materials hold, by size and format, and how many are copies
# of one picture (each model's GLB brings its own).
func _texture_report() -> void:
	var texs := {}
	var mats := {}
	for n in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
		var list := []
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			for i in (n as MeshInstance3D).mesh.get_surface_count():
				list.append((n as MeshInstance3D).get_active_material(i))
		elif n is MultiMeshInstance3D and (n as MultiMeshInstance3D).multimesh != null and (n as MultiMeshInstance3D).multimesh.mesh != null:
			var mm := (n as MultiMeshInstance3D).multimesh.mesh
			for i in mm.get_surface_count():
				list.append(mm.surface_get_material(i))
		for m in list:
			if m != null:
				mats[m] = true
	for m in mats:
		if m is BaseMaterial3D:
			for tx in [m.albedo_texture, m.normal_texture, m.roughness_texture, m.metallic_texture, m.emission_texture, m.ao_texture]:
				if tx != null:
					texs[tx] = true
		elif m is ShaderMaterial and (m as ShaderMaterial).shader != null:
			for u in (m as ShaderMaterial).shader.get_shader_uniform_list():
				var val = (m as ShaderMaterial).get_shader_parameter(u.name)
				if val is Texture2D:
					texs[val] = true
	var by := {}
	var seen := {}
	var total := 0.0
	var unique := 0.0
	for tx: Texture2D in texs:
		var img := tx.get_image()
		if img == null:
			continue
		var mb := img.get_data_size() / 1048576.0
		total += mb
		var key := "%dx%d f%d mips %s" % [img.get_width(), img.get_height(), img.get_format(), img.has_mipmaps()]
		if not by.has(key):
			by[key] = [0, 0.0]
		by[key][0] += 1
		by[key][1] += mb
		var h := hash(img.get_data())
		if not seen.has(h):
			seen[h] = true
			unique += mb
	var keys := by.keys()
	keys.sort_custom(func(a, b): return by[a][1] > by[b][1])
	for v in [view, stage]:
		if v != null and v.has_method("layer_stats"):
			print("igc: terrain layer sets made: %d" % int(v.layer_stats()[0]))
	print("igc: textures shared while loading: %d of %d" % [Game.shared_stats[1], Game.shared_stats[0]])
	print("igc: textures: %d materials, %d textures %.0f MB, %d distinct pictures %.0f MB" % [mats.size(), texs.size(), total, seen.size(), unique])
	for k in keys.slice(0, 14):
		print("igc: textures   %s: %d, %.0f MB" % [k, by[k][0], by[k][1]])


# "<shader file>.<uniform>" on every ShaderMaterial drawn with that shader (vfx_vat.max_edge);
# "sprite_alpha" scales the particles' sprite materials (their albedo alpha, from 1).
func _plan_set(key: String, value) -> void:
	var mats := {}
	for n in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
		var list := []
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mi := n as MeshInstance3D
			for i in mi.mesh.get_surface_count():
				list.append(mi.get_active_material(i))
		if n is CPUParticles3D and (n as CPUParticles3D).mesh != null:
			list.append((n as CPUParticles3D).mesh.surface_get_material(0))
		for m in list:
			while m != null:
				mats[m] = true
				m = (m as Material).next_pass
	var hit := 0
	if key == "light_attenuation" or key == "light_specular":
		for id in objects:
			var ln = (objects[id] as Dictionary).node
			if ln is Light3D and key == "light_specular":
				(ln as Light3D).light_specular = float(value)
			elif ln is OmniLight3D:
				(ln as OmniLight3D).omni_attenuation = float(value)
			elif ln is SpotLight3D:
				(ln as SpotLight3D).spot_attenuation = float(value)
		return
	if key == "bg":   # the background as a share of the weather's fog colour
		for v in [view, stage]:
			if v != null and v.get("env_node") != null:
				(v.env_node.environment as Environment).background_color = _fog_color * float(value)
		return
	if key == "no_cast_big" or key == "no_cast_name":
		var n := 0
		var tris := 0
		for mi: MeshInstance3D in get_tree().root.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh == null or mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				continue
			var off := false
			if key == "no_cast_big":
				off = mi.get_aabb().get_longest_axis_size() * mi.global_basis.get_scale().x >= float(value)
			else:
				var s := String(mi.name) + " " + String(mi.get_parent().name if mi.get_parent() else "") + " " + mi.mesh.resource_name
				off = s.to_lower().contains(String(value).to_lower())
			if off:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				n += 1
				var am := mi.mesh as ArrayMesh
				if am != null:
					for si in am.get_surface_count():
						tris += int(maxi(am.surface_get_array_index_len(si), 0) / 3.0)
		print("igc: plan %s %s: %d meshes, %d triangles stop casting" % [key, str(value), n, tris])
		return
	if key == "sun_atlas":
		RenderingServer.directional_shadow_atlas_set_size(int(value), true)
		print("igc: plan sun atlas %d" % int(value))
		return
	if key == "shadow_filter":
		RenderingServer.directional_soft_shadow_filter_set_quality(int(value))
		RenderingServer.positional_soft_shadow_filter_set_quality(int(value))
		print("igc: plan shadow filter %d" % int(value))
		return
	if key == "sun_dist" or key == "sun_splits":
		for l: DirectionalLight3D in get_tree().root.find_children("*", "DirectionalLight3D", true, false):
			if key == "sun_dist":
				l.directional_shadow_max_distance = float(value)
			else:
				l.directional_shadow_mode = [DirectionalLight3D.SHADOW_ORTHOGONAL, DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS][clampi(int(value), 0, 2)]
		print("igc: plan %s %s" % [key, str(value)])
		return
	if key == "all_shadows":
		_no_shadows = not bool(value)
		for l: Light3D in get_tree().root.find_children("*", "Light3D", true, false):
			l.shadow_enabled = bool(value) and (not l.has_meta("data_shadow") or bool(l.get_meta("data_shadow")))
		print("igc: plan shadows %s" % str(value))
		return
	if key == "light_shadow":
		for id in objects:
			if (objects[id] as Dictionary).node is Light3D:
				((objects[id] as Dictionary).node as Light3D).shadow_enabled = bool(value)
		return
	if key == "light_energy_x" or key == "light_range_x":
		# the cutscene's lights and its rigs', their data values times `value`
		for l: Light3D in get_tree().get_nodes_in_group("igc_lights"):
			if key == "light_energy_x":
				l.set_meta("vary_x", float(value))
			else:
				var what := "omni_range" if l is OmniLight3D else "spot_range"
				if not l.has_meta("data_range"):
					l.set_meta("data_range", l.get(what))
				l.set(what, float(l.get_meta("data_range")) * float(value))
			hit += 1
		print("igc: plan %s = %s on %d lights" % [key, str(value), hit])
		return
	if key == "light_only":   # one event's object id alone (0: the rig's lights alone, -1: all)
		for l: Light3D in get_tree().get_nodes_in_group("igc_lights"):
			var own := 0
			for id in objects:
				if (objects[id] as Dictionary).node == l:
					own = int(id)
			l.set_meta("vary_x", 1.0 if int(value) < 0 or own == int(value) else 0.0)
		return
	if key == "light_cube" or key == "light_bias" or key == "light_normal_bias":
		for l: Light3D in get_tree().get_nodes_in_group("igc_lights"):
			if key == "light_bias":
				l.shadow_bias = float(value)
			elif key == "light_normal_bias":
				l.shadow_normal_bias = float(value)
			elif l is OmniLight3D:
				(l as OmniLight3D).omni_shadow_mode = OmniLight3D.SHADOW_CUBE if bool(value) else OmniLight3D.SHADOW_DUAL_PARABOLOID
		return
	if key == "show":   # {"class": on}: draw or hide every node of a class (perf: what a frame's time goes on)
		for cls in (value as Dictionary):
			for n in get_tree().root.find_children("*", String(cls), true, false):
				if n is Light3D and String(cls) != "DirectionalLight3D" and n is DirectionalLight3D:
					continue
				(n as Node3D).visible = bool(value[cls])
		return
	if key == "shadows":   # {"class": on}
		for cls in (value as Dictionary):
			for n in get_tree().root.find_children("*", String(cls), true, false):
				(n as Light3D).shadow_enabled = bool(value[cls]) and bool(n.get_meta("data_shadow", true))
		return
	if key == "fog_quads":
		for q in _fogs.values():
			if is_instance_valid(q):
				(q as Node3D).visible = bool(value)
		return
	if key == "scale3d":
		for sv: SubViewport in get_tree().root.find_children("*", "SubViewport", true, false):
			sv.scaling_3d_scale = float(value)
		return
	if key == "fog_glow":
		_fog_scatter = float(value)
		return
	if key == "ambient_x":
		for v in [view, stage]:
			if v != null and v.get("env_node") != null:
				var en: Environment = v.env_node.environment
				if not en.has_meta("data_ambient"):
					en.set_meta("data_ambient", en.ambient_light_energy)
				en.ambient_light_energy = float(en.get_meta("data_ambient")) * float(value)
		return
	if key == "cam_far":
		camera.far = float(value)
		return
	if key == "sun_from":   # [azimuth, altitude], degrees, as weather.gd reads them
		for v in [view, stage]:
			if v != null and v.get("sun") != null and v.get("world") != null:
				Weather.aim_sun(v, float(value[0]), float(value[1]))
		return
	if key == "sun_turn":   # degrees added to the weather's azimuth
		for v in [view, stage]:
			if v != null and v.get("sun") != null and (v.sun as Node).has_meta("azimuth"):
				Weather.aim_sun(v, float(v.sun.get_meta("azimuth")) + float(value), float(v.sun.get_meta("altitude")))
		return
	if key == "sun_x":   # the sun's energy as a share of the weather's
		for v in [view, stage]:
			if v != null and v.get("sun") != null:
				var sn: DirectionalLight3D = v.sun
				if not sn.has_meta("data_energy"):
					sn.set_meta("data_energy", sn.light_energy)
				sn.light_energy = float(sn.get_meta("data_energy")) * float(value)
		return
	for m in mats:
		if key == "sprite_alpha" and m is StandardMaterial3D and (m as StandardMaterial3D).billboard_mode == BaseMaterial3D.BILLBOARD_PARTICLES:
			(m as StandardMaterial3D).albedo_color.a = float(value)
			hit += 1
		elif m is ShaderMaterial and (m as ShaderMaterial).shader != null and key.contains("."):
			if (m as ShaderMaterial).shader.resource_path.get_file().get_basename() == key.get_slice(".", 0):
				(m as ShaderMaterial).set_shader_parameter(key.get_slice(".", 1), value)
				hit += 1
	print("igc: plan %s = %s on %d materials" % [key, str(value), hit])


# Freed while it played: the shakes are the hero's again.
func _exit_tree() -> void:
	if playing:
		Shakes.film = false
