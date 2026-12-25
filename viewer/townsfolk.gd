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
var _sets := {}          # anim set sno -> {"idle": clip sno, "talk": clip sno, and "_f" forms}


func _init(p_storage) -> void:
	storage = p_storage


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


# `markers`: "set:id" -> {position, sno, ...} (quest_runner.gd's); `actors`: ambient.gd's entries.
# Returns how many people took their marker's state.
func apply(markers: Dictionary, actors: Array) -> int:
	# the people that stand in the scene, and the marker sets that place one of them
	var people := {}
	for a in actors:
		if a.get("player") != null and int(a.get("actor", -1)) > 0 and is_instance_valid(a.get("node")):
			people[int(a.actor)] = true
	var wanted := {}
	for k in markers:
		if people.has(int(markers[k].get("sno", -1))):
			wanted[int(String(k).get_slice(":", 0))] = true
	var done := 0
	for ms in wanted:
		var r = JSON.parse_string(storage.record_json(int(ms)))
		if not (r is Dictionary):
			continue
		for m in r.get("tMarkerSet", []):
			if not (m is Dictionary) or not (m.get("ptBase") is Array) or (m.ptBase as Array).is_empty() or not (m.ptBase[0] is Dictionary):
				continue
			var mad = m.ptBase[0].get("ptMonsterActorData")
			if not (mad is Array) or mad.is_empty() or not (mad[0] is Dictionary):
				continue
			var anim_set := _sno(mad[0].get("snoStartingAnimSetOverride"))
			var key := "%d:%d" % [int(ms), int(m.get("nID", -1))]
			if anim_set <= 0 or not markers.has(key):
				continue
			var actor := _sno(m.get("snoname"))
			for a in actors:
				if int(a.get("actor", -1)) != actor or a.get("player") == null or a.has("idle_own") or a.get("left_marker", false) or not is_instance_valid(a.get("node")):
					continue
				if (a.home as Vector3).distance_to(markers[key].position) > AT_MARKER:
					continue
				if _take(a, anim_set):
					done += 1
					print("townsfolk: %s at marker %s stands as %s" % [String(storage.sno_info(actor).get("name", actor)), key,
						String(storage.sno_info(anim_set).get("name", anim_set))])
				break
	return done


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


func _take(a: Dictionary, anim_set: int) -> bool:
	var actor := int(a.actor)
	if not _appearance.has(actor):
		_appearance[actor] = int((storage.actor_animations(actor) as Dictionary).get("appearance", -1))
		var r = JSON.parse_string(storage.record_json(actor))
		var md = r.get("ptMonsterData") if r is Dictionary else null
		_female[actor] = md is Array and not md.is_empty() and md[0] is Dictionary and int(md[0].get("eGender", 0)) == 1
	var keys := _keys(anim_set)
	var player: AnimationPlayer = a.player
	var node: Node3D = a.node
	var found := node.find_children("*", "Skeleton3D", true, false)
	if found.is_empty() or not player.has_animation_library(""):
		return false
	var lib: AnimationLibrary = player.get_animation_library("")
	var took := false
	for k in ["idle", "talk"]:
		var clip_id := int(keys.get(k + "_f", -1)) if _female[actor] and int(keys.get(k + "_f", -1)) > 0 else int(keys.get(k, -1))
		if clip_id <= 0:
			continue
		var clip: Dictionary = storage.animation_clip(clip_id, int(_appearance[actor]))
		if clip.is_empty():
			continue
		var anim: Animation = ClipAnim.build(clip, node, found[0] as Skeleton3D)[0]
		anim.loop_mode = Animation.LOOP_LINEAR
		if k == "idle":
			if lib.has_animation("idle"):
				a["idle_own"] = lib.get_animation("idle")
				lib.remove_animation("idle")
			else:
				a["idle_own"] = null
			lib.add_animation("idle", anim)
			player.play("idle")
			player.seek(randf() * anim.length, true)
			took = true
		elif not lib.has_animation("talk"):
			lib.add_animation("talk", anim)
	return took


# The actor's own Neutral again, for a person who leaves their marker.
static func own(a: Dictionary) -> void:
	if not a.has("idle_own") or a.get("player") == null:
		return
	var player: AnimationPlayer = a.player
	var lib: AnimationLibrary = player.get_animation_library("")
	if lib.has_animation("idle"):
		lib.remove_animation("idle")
	if lib.has_animation("talk"):
		lib.remove_animation("talk")
	if a.idle_own is Animation:
		lib.add_animation("idle", a.idle_own)
	a.erase("idle_own")
	a["left_marker"] = true


# A person without a Talk clip from a marker's stance (none was given, its set has none, or the
# quest led the person off the marker) speaks with their own: AnimKey_Talk of the actor's own
# animation sets (actor_animations().animations), added as "talk" the first time they speak.
# Returns whether the person has a "talk" clip now.
func own_talk(a: Dictionary) -> bool:
	return own_clip(a, "talk", {"group": KEYS, "name": "AnimKey_Talk"}, true)


## A clip of the person's own under `name` in their player, by what a record names (`ref`: {group,
## name, sno}, e.g. ConversationLineSetNode.snonameAnim): of group 29 an animation key, played
## with the actor's own clip of that key (storage.actor_animations().animations[key name]); of
## group 6 the clip itself. False when the person has no such clip (remembered, not asked again).
## Reads the storage: the caller sees to it that the worker is not reading (quest_runner.gd).
const KEYS := 29
const CLIPS := 6
func own_clip(a: Dictionary, name: String, ref, loops: bool) -> bool:
	var player = a.get("player")
	if not (ref is Dictionary) or not (player is AnimationPlayer) or not is_instance_valid(a.get("node")) or not (player as AnimationPlayer).has_animation_library(""):
		return false
	var lib: AnimationLibrary = (player as AnimationPlayer).get_animation_library("")
	if lib.has_animation(name):
		return true
	if not a.has("no_clip"):
		a["no_clip"] = {}
	if a.no_clip.has(name):
		return false
	var info: Dictionary = storage.actor_animations(int(a.actor))
	var clip_id := -1
	if int(ref.get("group", -1)) == KEYS:
		clip_id = int((info.get("animations", {}) as Dictionary).get(String(ref.get("name", "")), -1))
	elif int(ref.get("group", -1)) == CLIPS:
		clip_id = int(ref.get("sno", -1))
	var found := (a.node as Node3D).find_children("*", "Skeleton3D", true, false)
	var clip: Dictionary = storage.animation_clip(clip_id, int(info.get("appearance", -1))) if clip_id > 0 and not found.is_empty() else {}
	if clip.is_empty():
		a.no_clip[name] = true
		return false
	var anim: Animation = ClipAnim.build(clip, a.node as Node3D, found[0] as Skeleton3D)[0]
	anim.loop_mode = Animation.LOOP_LINEAR if loops else Animation.LOOP_NONE
	lib.add_animation(name, anim)
	print("townsfolk: %s has the clip %d as \"%s\" (%s)" % [String(storage.sno_info(int(a.actor)).get("name", a.actor)), clip_id, name, String(ref.get("name", ""))])
	return true
