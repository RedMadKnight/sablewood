extends RefCounted
# How a person stands where a marker put them.
#
# From the records (measured on the prologue's village, marker sets 490612 and 976613):
#   - MarkerSetDefinition.tMarkerSet[].ptBase[0] (MarkerActorData).ptMonsterActorData[0]
#     .snoStartingAnimSetOverride names an AnimSetDefinition for that one placed person: Vani's
#     marker 490612:3 NPC_Idle_Kneel_Prayer, Oswen's 490612:4 NPC_Idle_Kneel_Use, the weapon vendor's
#     976613:2 NPC_Idle_Stand_Lean, Masha's 976613:3 NPC_F_Base_seated_upright, Devmir's 976613:5
#     NPC_Idle_Stand_AroundFire, the potion vendor's 976613:4 NPC_Idle_Sit_Chair_Upright; Tovri's
#     976613:6 names none.
#   - AnimSetDefinition.ptPowerEntryList[] gives a clip per key: snoPower "AnimKey_Neutral" is the
#     state the person stays in, "AnimKey_Talk" the same state while speaking; snoAnim is the clip,
#     snoFemaleOverrideAnim the one for a woman (ActorDefinition.ptMonsterData[0].eGender 1).
# So a person standing on a marker with such a set plays its Neutral clip in place of the actor's
# own (ambient.gd reads the actor's own AnimKey_Neutral), and its Talk clip while they say a line.
# A marker with no set leaves the actor's own Neutral (Tovri).
# That a person does not stroll is ambient.gd's rule (ActorDefinition.ptMonsterData.fIsNPC): the
# records that would say it (arAIBehaviors, snoStartingAIBehaviorOverride: group 3) have no data in
# the client's files.
# Ours: the set is the marker's *starting* one, so a person the quest walks away from the marker
# gets the actor's own Neutral back (own()); the game's server script decides that.

const ClipAnim = preload("res://viewer/clip_anim.gd")
const Rules = preload("res://viewer/rules.gd")
static var AT_MARKER: float = Rules.num("world.townsfolk_at_marker", 0.5)   # ours (rule world.townsfolk_at_marker): m within which an actor stands on a marker

var storage
var _appearance := {}    # actor sno -> appearance sno
var _female := {}        # actor sno -> bool
var _states := {}        # marker set -> [[key, actor, anim set]], its markers that give one a state (worker)
var _sets := {}          # anim set sno -> {"idle": clip sno, "talk": clip sno, and "_f" forms}


# game.gd, for what is kept on disk: found on the main thread, for on the worker the tree gives no node.
static var keeper: Node = null


func _init(p_storage) -> void:
	storage = p_storage
	var loop = Engine.get_main_loop()
	if not is_instance_valid(keeper) and loop is SceneTree:
		keeper = loop.root.get_node_or_null("Game")


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


# Who stands on which marker, and how, is read and made on the worker, a person at a time: the clips
# of the village's six took the main thread a second. plan() on the main thread, matches() and then
# clips() for each of them on the worker, take() on the main thread again.

# `markers`: "set:id" -> {position, sno, ...} (quest_runner.gd's); `actors`: ambient.gd's entries.
# What the worker needs of them, copied.
func plan(markers: Dictionary, actors: Array) -> Dictionary:
	# the people that stand in the scene, and the marker sets that place one of them
	var people := {}
	var standing := []
	var entries := []
	for a in actors:
		if a.get("player") == null or not a.has("home") or int(a.get("actor", -1)) <= 0 or not is_instance_valid(a.get("node")):
			continue
		people[int(a.actor)] = true
		if not a.has("idle_own") and not a.get("left_marker", false):
			standing.append({"at": entries.size(), "actor": int(a.actor), "home": a.home})
			entries.append(a)
	var sets := {}   # marker set -> {"set:id": position}, those of the sets that place one of them
	for k in markers:
		if people.has(int(markers[k].get("sno", -1))):
			sets[int(String(k).get_slice(":", 0))] = {}
	for k in markers:
		var ms := int(String(k).get_slice(":", 0))
		if sets.has(ms):
			sets[ms][k] = markers[k].position
	return {"sets": sets, "standing": standing, "entries": entries}


# Worker: [{at, actor, key, anim_set, name, set_name}], a person with a marker's state each; `at`: the place in
# plan().entries (no entry itself: what a job leaves at the game's end is searched for nodes to free).
func matches(p: Dictionary) -> Array:
	var out := []
	var standing: Array = p.standing
	for ms in p.sets:
		if not _states.has(ms):
			_states[ms] = _states_of(int(ms))
		for m in _states[ms]:
			var key: String = m[0]
			var actor: int = m[1]
			var anim_set: int = m[2]
			if not p.sets[ms].has(key):
				continue
			for i in standing.size():
				var a: Dictionary = standing[i]
				if int(a.actor) != actor or (a.home as Vector3).distance_to(p.sets[ms][key]) > AT_MARKER:
					continue
				out.append({"at": int(a.at), "actor": actor, "key": key, "anim_set": anim_set,
					"name": str(storage.sno_info(actor).get("name", actor)), "set_name": str(storage.sno_info(anim_set).get("name", anim_set))})
				standing.remove_at(i)
				break
	return out


# Worker: read once a set: people come a few at a time.
func _states_of(ms: int) -> Array:
	var out := []
	var text: String = storage.record_json(ms)
	var r = JSON.parse_string(text) if text != "" else null      # (a set that is not in the files)
	for m in (r.get("tMarkerSet", []) if r is Dictionary else []):
		if not (m is Dictionary) or not (m.get("ptBase") is Array) or (m.ptBase as Array).is_empty() or not (m.ptBase[0] is Dictionary):
			continue
		var mad = m.ptBase[0].get("ptMonsterActorData")
		if not (mad is Array) or mad.is_empty() or not (mad[0] is Dictionary):
			continue
		var anim_set := _sno(mad[0].get("snoStartingAnimSetOverride"))
		if anim_set > 0:
			out.append(["%d:%d" % [ms, int(m.get("nID", -1))], _sno(m.get("snoname")), anim_set])
	return out


# Main thread: where a match's skeleton is and what bones it has, for clips(); false when the person
# has none, or is gone, or has left the marker.
func bones(m: Dictionary) -> bool:
	var a: Dictionary = m.entry
	if a.get("player") == null or not is_instance_valid(a.player) or not is_instance_valid(a.get("node")) or a.has("idle_own") or a.get("left_marker", false):
		return false
	var node: Node3D = a.node
	var found := node.find_children("*", "Skeleton3D", true, false)
	if found.is_empty() or not (a.player as AnimationPlayer).has_animation_library(""):
		return false
	m["path"] = node.get_path_to(found[0])
	m["bones"] = ClipAnim.bones_of(found[0] as Skeleton3D)
	return true


# Worker: a match's clips as animations, "idle" and "talk", those there are.
func clips(m: Dictionary) -> Dictionary:
	var actor: int = m.actor
	if not _appearance.has(actor):
		_appearance[actor] = int((storage.actor_animations(actor) as Dictionary).get("appearance", -1))
		is_female(actor)
	var keys := _keys(int(m.anim_set))
	var out := {"own_set": _own_sets(actor).has(int(m.anim_set))}
	for k in ["idle", "talk"]:
		var clip_id := int(keys.get(k + "_f", -1)) if _female[actor] and int(keys.get(k + "_f", -1)) > 0 else int(keys.get(k, -1))
		if clip_id <= 0:
			continue
		var clip := _lasting(clip_id, int(_appearance[actor]))
		if clip.is_empty():
			continue
		var anim: Animation = ClipAnim.build_for(clip, m.path, m.bones)[0]
		anim.loop_mode = Animation.LOOP_LINEAR
		out[k] = anim
	return out


# Worker: the part of a clip that lasts. AnimationDefinition.ePlaybackMode 2 loops as a whole; one that does not may have it
# in phases, a permutation each (ptPermutations[].tPhaseName): npcM_base_HTH_evnt_kneeling_chant 831506 is kneeling down,
# the prayer (ePhasePlaybackMode 2, a loop) and getting up. A stance is the loop; the first, looped, had people stand up and
# kneel down again and again.
func _lasting(clip_id: int, appearance: int) -> Dictionary:
	return lasting_clip(storage, clip_id, appearance)


## Worker: the same, kept on disk: read from the game's files a Talk clip took a second.
static func lasting_clip(st, clip_id: int, appearance: int) -> Dictionary:
	return _kept("lasting_%d_%d" % [clip_id, appearance], ClipAnim.CLIP_FORM + LASTING_FORM, func():
		return st.animation_clip(clip_id, appearance, lasting_phase(st, clip_id)))


# Raised when lasting_phase picks a phase another way.
const LASTING_FORM := "a"


# What `make` gives, kept on disk (game.gd kept_as; rule load.actor_clips_kept); made each time where there is no game (a check).
static func _kept(key: String, mark: String, make: Callable):
	return keeper.kept_as(key, mark, make) if is_instance_valid(keeper) and Rules.flag("load.actor_clips_kept", true) else make.call()


static func lasting_phase(st, clip_id: int) -> int:
	var r = JSON.parse_string(st.record_json(clip_id))
	if r is Dictionary and int(r.get("ePlaybackMode", 0)) != 2 and r.get("ptPermutations") is Array:
		for i in (r.ptPermutations as Array).size():
			if r.ptPermutations[i] is Dictionary and int(r.ptPermutations[i].get("ePhasePlaybackMode", 0)) == 2:
				return i
	return 0


# Worker: the anim sets of the actor's own record.
func _own_sets(actor: int) -> Dictionary:
	var out := {}
	var r = JSON.parse_string(storage.record_json(actor))
	for e in (r.get("arAnimSets", []) if r is Dictionary and r.get("arAnimSets") is Array else []):
		out[_sno(e)] = true
	return out


# Main thread: the person takes the marker's state; whether they did.
func take(m: Dictionary, made: Dictionary) -> bool:
	if not bones(m):   # gone or led away meanwhile
		return false
	var a: Dictionary = m.entry
	var player: AnimationPlayer = a.player
	var lib: AnimationLibrary = player.get_animation_library("")
	if made.has("talk"):      # before his own, which came with him (scenes.gd _read_ambient_one)
		if lib.has_animation("talk"):
			a["talk_own"] = lib.get_animation("talk")
			var speaks := player.current_animation == "talk"
			lib.remove_animation("talk")
			lib.add_animation("talk", made.talk)
			if speaks:
				player.play("talk")
		else:
			lib.add_animation("talk", made.talk)
	if not made.has("idle"):
		return false
	var anim: Animation = made.idle
	var before := player.current_animation
	a["stance_talk"] = made.has("talk")
	a["stance_own"] = made.get("own_set", false)
	if lib.has_animation("idle"):
		a["stance_low"] = _low(a, anim, lib.get_animation("idle"))
		a["idle_own"] = lib.get_animation("idle")
		lib.remove_animation("idle")
	else:
		a["idle_own"] = null
	lib.add_animation("idle", anim)
	if before == "" or before == "idle":   # (one who speaks meanwhile goes on)
		player.play("idle")
		player.seek(randf() * anim.length, true)
	print("townsfolk: %s at marker %s stands as %s" % [m.name, m.key, m.set_name])
	return true


func _keys(anim_set: int) -> Dictionary:
	if not _sets.has(anim_set):
		var out := {}
		var r = JSON.parse_string(storage.record_json(anim_set))
		for e in (r.get("ptPowerEntryList", []) if r is Dictionary else []):
			if not (e is Dictionary) or not (e.get("snoPower") is Dictionary):
				continue
			var k := ""
			match String(e.snoPower.get("name", "")):
				"AnimKey_Neutral":
					k = "idle"
				"AnimKey_Talk":
					k = "talk"
			if k == "":
				continue
			out[k] = _sno(e.get("snoAnim"))
			out[k + "_f"] = _sno(e.get("snoFemaleOverrideAnim"))
		_sets[anim_set] = out
	return _sets[anim_set]


# Whether one sits, kneels or lies in a stance: the bone that is highest in the actor's own Neutral (the head's; the bones
# have no names) is lower. OURS: how much (rule talks.stands_from); no record says it.
func _low(a: Dictionary, stance: Animation, own_idle: Animation) -> bool:
	var found := (a.node as Node3D).find_children("*", "Skeleton3D", true, false)
	if found.is_empty() or (found[0] as Skeleton3D).get_bone_count() == 0:
		return false
	var own_pose := _pose(found[0], own_idle)
	var box := AABB(own_pose[0], Vector3.ZERO)
	for p in own_pose:
		box = box.expand(p)
	var axis := box.get_longest_axis_index()      # one who stands is longest upwards, from about 0 at the feet
	var top := 0
	for i in own_pose.size():
		if absf(own_pose[i][axis]) > absf(own_pose[top][axis]):
			top = i
	return absf(own_pose[top][axis]) > 0.01 and _pose(found[0], stance)[top][axis] / own_pose[top][axis] < Rules.num("talks.stands_from", 0.85)


# Where the bones are at a clip's start, in the skeleton's space.
static func _pose(skel: Skeleton3D, anim: Animation, time := 0.0) -> PackedVector3Array:
	var at := {}
	for t in anim.get_track_count():
		var path := anim.track_get_path(t)
		if path.get_subname_count() == 0 or anim.track_get_key_count(t) == 0:
			continue
		var one: Dictionary = at.get_or_add(String(path.get_subname(0)), {})
		match anim.track_get_type(t):
			Animation.TYPE_POSITION_3D:
				one["p"] = anim.position_track_interpolate(t, time)
			Animation.TYPE_ROTATION_3D:
				one["r"] = anim.rotation_track_interpolate(t, time)
	var out := PackedVector3Array()
	var whole: Array[Transform3D] = []
	for i in skel.get_bone_count():
		var rest := skel.get_bone_rest(i)
		var k: Dictionary = at.get(String(skel.get_bone_name(i)), {})
		var x := Transform3D(Basis(k.r as Quaternion) if k.has("r") else rest.basis, k.get("p", rest.origin))
		var over := skel.get_bone_parent(i)
		if over >= 0 and over < i:
			x = whole[over] * x
		whole.append(x)
		out.append(x.origin)
	return out


## Whether one keeps his place while he talks: he sits, kneels or lies, or his stance has a Talk clip of its own and is not
## one of the actor's own sets (NPC_Idle_Stand_Lean, NPC_Idle_Stand_Stocks; Lorath's NPC_lorath_combat_2HT is his own). OURS.
static func keeps_stance(a: Dictionary) -> bool:
	return a.has("idle_own") and (bool(a.get("stance_low", false)) or bool(a.get("stance_talk", false)) and not bool(a.get("stance_own", false)))


## One whose stance is no stance to talk in (Elias chants to the sky at 577901:2) stands as himself while a talk with him
## lasts. OURS: the records give his stance no Talk clip, and do not say what he does between his lines.
static func rise(a: Dictionary) -> void:
	if keeps_stance(a) or a.get("stance_talk", false) or not (a.get("idle_own") is Animation) or a.has("talk_idle") or not is_instance_valid(a.get("player")):
		return
	var player: AnimationPlayer = a.player
	var lib: AnimationLibrary = player.get_animation_library("")
	if not lib.has_animation("own_idle"):
		lib.add_animation("own_idle", a.idle_own)
	a["talk_idle"] = "own_idle"
	if player.current_animation == "idle":
		player.play("own_idle", 0.4)


## The talk is over: his marker's stance again.
static func settle(a: Dictionary) -> void:
	if not a.has("talk_idle"):
		return
	a.erase("talk_idle")
	if is_instance_valid(a.get("player")) and (a.player as AnimationPlayer).current_animation == "own_idle" and (a.player as AnimationPlayer).has_animation("idle"):
		(a.player as AnimationPlayer).play("idle", 0.4)


## A woman (ActorDefinition.ptMonsterData.eGender 1)? Reads the record the first time.
func is_female(actor: int) -> bool:
	if not _female.has(actor):
		_female[actor] = read_female(storage, actor)
	return _female[actor]


static func read_female(st, actor: int) -> bool:
	var r = JSON.parse_string(st.record_json(actor))
	var md = r.get("ptMonsterData") if r is Dictionary else null
	return md is Array and not md.is_empty() and md[0] is Dictionary and int(md[0].get("eGender", 0)) == 1


func know_female(actor: int, is_one: bool) -> void:
	_female[actor] = is_one


# The actor's own Neutral again, for a person who leaves their marker.
static func own(a: Dictionary) -> void:
	if a.get("player") == null:
		return
	if not a.has("idle_own"):
		a["left_marker"] = true   # the marker's state may still be on its way (take)
		return
	var player: AnimationPlayer = a.player
	var lib: AnimationLibrary = player.get_animation_library("")
	if lib.has_animation("idle"):
		lib.remove_animation("idle")
	if lib.has_animation("talk"):
		lib.remove_animation("talk")
	if a.idle_own is Animation:
		lib.add_animation("idle", a.idle_own)
	if a.get("talk_own") is Animation:
		lib.add_animation("talk", a.talk_own)
	a.erase("talk_own")
	a.erase("idle_own")
	a.erase("talk_idle")
	a["left_marker"] = true


## A clip of the person's own under `name` in their player, by what a record names (`ref`: {group, name, sno}, e.g.
## ConversationLineSetNode.snonameAnim): of group 29 an animation key, played with the actor's own clip of that key
## (storage.actor_animations().animations[key name]); of group 6 the clip itself. A person without a Talk clip from a
## marker's stance (none was given, its set has none, or the quest led the person off the marker) speaks with their own:
## TALK. Read by the worker: half a second to two of them, and read as a line began it held the picture for as long.
##
## Main thread: true when the person has it (or one made for another like him), false when there is none, else what
## read_clip() takes; put_clip() with its answer then.
const KEYS := 29
const CLIPS := 6
const TALK := {"group": KEYS, "name": "AnimKey_Talk"}
static var _made := {}      # what clip on what skeleton -> WeakRef of its Animation
func want_clip(a: Dictionary, name: String, ref, loops: bool):
	var player = a.get("player")
	if not (ref is Dictionary) or not (player is AnimationPlayer) or not is_instance_valid(a.get("node")) or not (player as AnimationPlayer).has_animation_library(""):
		return false
	var lib: AnimationLibrary = (player as AnimationPlayer).get_animation_library("")
	if lib.has_animation(name):
		return true
	if (a.get("no_clip", {}) as Dictionary).has(name):
		return false
	var found := (a.node as Node3D).find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		return false
	var job := {"actor": int(a.actor), "name": name, "ref": ref, "loops": loops, "path": (a.node as Node3D).get_path_to(found[0]), "bones": ClipAnim.bones_of(found[0] as Skeleton3D)}
	job["key"] = "%d|%d|%s|%s|%s|%d" % [job.actor, int(ref.get("group", -1)), String(ref.get("name", ref.get("sno", ""))), loops, job.path, (job.bones as Dictionary).size()]
	var had = _made.get(job.key)
	if had is WeakRef and had.get_ref() != null:
		lib.add_animation(name, had.get_ref())
		return true
	return job


## Worker: the animation, null when the person has no such clip.
func read_clip(job: Dictionary):
	var info: Dictionary = _kept("folkkeys_%d" % int(job.actor), ClipAnim.KEYS_FORM, func():      # (a quarter to half a second from the files)
		var all: Dictionary = storage.actor_animations(int(job.actor))
		return {"appearance": all.get("appearance", -1), "animations": all.animations} if all.has("animations") else {})
	var app := int(info.get("appearance", -1))
	var clip_id := -1
	if int(job.ref.get("group", -1)) == KEYS:
		clip_id = int((info.get("animations", {}) as Dictionary).get(String(job.ref.get("name", "")), -1))
	elif int(job.ref.get("group", -1)) == CLIPS:
		clip_id = int(job.ref.get("sno", -1))
	if clip_id <= 0:
		return null
	var clip: Dictionary = _lasting(clip_id, app) if job.loops else _kept("clip_%d_%d" % [clip_id, app], ClipAnim.CLIP_FORM, func(): return storage.animation_clip(clip_id, app))
	if clip.is_empty():
		return null
	var anim: Animation = ClipAnim.build_for(clip, job.path, job.bones)[0]
	anim.loop_mode = Animation.LOOP_LINEAR if job.loops else Animation.LOOP_NONE
	print("townsfolk: %s has the clip %d as \"%s\" (%s)" % [String(storage.sno_info(int(job.actor)).get("name", job.actor)), clip_id, job.name, String(job.ref.get("name", ""))])
	return anim


## Main thread: whether the person has the clip now.
func put_clip(a: Dictionary, job: Dictionary, anim) -> bool:
	if anim is Animation:
		_made[job.key] = weakref(anim)
	else:
		(a.get_or_add("no_clip", {}) as Dictionary)[job.name] = true      # not asked again
		return false
	if not is_instance_valid(a.get("player")):
		return false
	var lib: AnimationLibrary = (a.player as AnimationPlayer).get_animation_library("")
	if not lib.has_animation(job.name):
		lib.add_animation(job.name, anim)
	return true
