# The sounds of the clips actors play in the play, and of the blows that land: a monster's voice
# when it attacks, reels and dies, the whoosh of its bite, the hero's own attack voice, the hit
# of a weapon on a body. From the game's records alone; nothing here names an actor, a clip or a sound.
#
# THE CHAIN (read with swprobe on the warg 1252106 and the barbarian 176832):
#   the clip an actor plays -> its animation: SwStorage.actor_animations(actor).animations by the
#     key the clip was built from (scenes.gd: "idle" AnimKey_Neutral, "walk" AnimKey_Walk, "death"
#     Stats.death_key, and combat.gd clip_slots: "hit", "run", "attack"); the hero's from
#     step_sound.gd's data (clips[name].anim).
#   AnimationDefinition.ptPermutations[0].snoEffectGroup -> EffectGroupDefinition.ptEffects[]
#     .tMsgTriggeredEvents.ptTriggerEvent[], each with tConditions {tDelay (s into the clip),
#     flChance, bMute (1: the event is switched off in the data; not played)}:
#       TriggerEventVoice {szVoiceTypeTag, snoVoiceSoundTable}   the actor's voice
#       TriggerEventFoley {szFoleyTypeTag, snoFoleySoundTable}   its body, cloth, the whoosh of a blow
#       TriggerEventSpawnObject / TriggerEventAddObject {snoname} whose record is a SoundDefinition
#         (group 40): that sound itself
#       TriggerEventFootstep                                      a step (monsters: the run table)
#     Warg_attack 185991 -> Warg_bite_02: voice tag 3937977656 at 0.133 s (chance 0.8), foley tag
#     489594040 at 0.2 s. Warg_attk_death 224148 -> death_ragdoll: voice and foley tag 122331302.
#     Warg_reac_gethit_F 574030: voice tag 3968722981 (chance 0.5) and a sound object.
#   the table: the event's own, else the actor's ActorDefinition.ptSoundTableData[0]
#     .snoVoiceSoundTable (210467 VOX_Mon_Warg), .arFoleyOverrides[].unk_f77a839[] (210466
#     FOLY_Mon_Warg), .snoRunSoundTable (steps, rows by the ground's surface as in step_sound.gd).
#   SoundTableDefinition.tEntries[]: the row whose szTag is the event's tag (3937977656 ->
#     Play_MON_Warg_VOX_Attack, 122331302 -> Play_MON_Warg_VOX_Death, 489594040 ->
#     Play_MON_Warg_Attack_Bite_Whoosh); no row: snoFallbackTable, then tDefaultEntry.
#     A row holds snoSound (the player's own, "1P"), snoSoundFriendly, snoSoundNotFriendly ("3P").
#   A BLOW THAT LANDS: the one hit has ActorDefinition.ptCombatData[0].snoHitBySoundTable (149368
#     HitBy_Generic for both); its row's dwID is the hitter's ptCombatData[0].eWeaponHitsound (the
#     warg 10 -> Play_IMP_Combat_Bite, the barbarian 1 -> Play_IMP_Combat_Blade). The hero's own
#     blow plays snoSound, a monster's blow on the hero snoSoundNotFriendly.
#   SoundDefinition -> the sound's file as area_sound.gd reads it (the bank's event names the file).
#
# OURS / HYPOTHESIS:
#   - which of a row's three sounds: snoSound for the hero's own actions, snoSoundNotFriendly (else
#     snoSound) for a monster's; snoSoundFriendly (other players, allies) is not used.
#   - an actor with several arFoleyOverrides (the hero: one per worn armour's material tag) plays
#     the tables of what he wears (worn_foley, told by item_sound.gd); with one (a monster) that
#     one's tables.
#   - events are counted from the clip's start, again on every loop (as the footsteps).
#   - EffectItem.arTopology is applied by the actor's ActorDefinition.eTopology (as combat.gd
#     death_effects does); the other filters (arWeaponItemTypes, arMonsterArchetypes,
#     arActorVariantTypes) are not applied: an item with any of them set is left out.
#   - the hero's eWeaponHitsound is the held weapon's (item_sound.gd sets hero_hit_sound from the
#     main hand's item actor), else his actor's; what the blow's power says of its noise (eHitSound, onHitSounds,
#     bPlayNormalHitSound: power_fields.gd sounds) is heard instead of it or beside it. OURS
#     (sound.blow_by_power). HYPOTHESIS: for a blow, sno3PEnemy is a monster's on the hero.
#   - loudness by distance from the hero: a line to nothing at SoundDefinition.flMaxRange.
# NOT DONE: TriggerConditions' other conditions (impact, material, player count), tHardpointLink
# (the actor's position is used), SoundDefinition.snoStopSound.
extends Node

const Steps = preload("res://viewer/frame_steps.gd")
const Observers = preload("res://viewer/observers.gd")
const Rules = preload("res://viewer/rules.gd")

const EffectEnds = preload("res://viewer/effect_ends.gd")
const PowerFields = preload("res://viewer/power_fields.gd")
const Stats = preload("res://viewer/stats.gd")
const WwiseMusic = preload("res://viewer/wwise_music.gd")   # storage_busy()
const SOUND_GROUP := 40          # SoundDefinition records
# TriggerConditions.dwConditionFlags, HYPOTHESIS from the barbarian's attack clip 1205338, whose
# three whoosh sounds differ only in it: 1026 on ..._Whoosh_1P, 1028 on ..._3P_Friendly, 1032 on
# ..._3P_Enemy: bit 2 the player's own actor, bit 4 a friend, bit 8 an enemy; none: everyone.
const WHO_OWN := 2
const WHO_ENEMY := 8
const WHO_MASK := 14
static var GROUP_DEPTH: int = Rules.whole("sound.clip_group_depth", 3)  # ours: effect groups adding effect groups
# Ours (no record gives them):
static var VOICES: int = Rules.whole("sound.clip_voices", 10)  # players: sounds ringing at once
static var SOUND_DB: float = Rules.num("sound.clip_db", -3.0)
static var PITCH: float = Rules.num("sound.clip_pitch", 0.05)  # each sound's pitch within 1 +- this, in place of the bank's other samples
static var FALLBACK_DEPTH: int = Rules.whole("sound.clip_fallback_depth", 4)  # tables falling back on tables
static var NO_RANGE: float = Rules.num("sound.clip_no_range", 40.0)  # m: the reach of a sound whose record gives none

var storage                      # SwStorage
var run_async := Callable()      # as Game.run(work, done) -> bool
signal stepped(node: Node3D, actor: int, side: int, surface: int)      # (step_looks.gd)
var area = null                  # area_sound.gd: the sounds' streams, the ground's surface
var hero: Node3D = null
var ambient = null               # ambient.gd: `actors` [{node, player, actor, dead ...}], last_hit, last_hit_at
var combat = null                # combat.gd: clip_slots, hero_hurt
var view = null                  # scenes.gd
var hero_hit_sound := 0          # the held weapon's eWeaponHitsound (item_sound.gd); 0: the hero actor's own
var hero_foley := {}              # worn_foley() of what the hero wears (item_sound.gd); {}: none
var hero_actor := -1             # the hero's ActorDefinition
var hero_clips := {}             # clip name -> AnimationDefinition (step_sound.gd's data)
var damage_type := 0             # the hero's blow (Stats.death_key: which death clip a monster plays)
var muted := false               # a cutscene or a loading screen
var report := true

var _actors := {}                # actor SNO -> read() result, or "wait"
var _state := {}                 # node instance id -> {"clip", "at"}
var _players: Array = []
var _hit_seen := 0.0
var _said := {}
var _warm: Array = []            # sounds to read ahead


static func _sno(v) -> int:
	if v is Dictionary:
		return int(v.get("sno", -1))
	if v is float or v is int:
		return int(v)
	return -1


static func _record(p_storage, id: int) -> Dictionary:
	if id <= 0:
		return {}
	var r = JSON.parse_string(p_storage.record_json(id))
	return r if r is Dictionary else {}


# ---------------------------------------------------------------- the records (worker thread)

# An animation's sound events, by time: [{t, chance, kind ("voice", "foley", "sound", "step"),
# tag, table, sound, surfaces}].
static func clip_events(p_storage, anim: int, permutation := 0, topology := -1) -> Array:
	var out := []
	var perms = _record(p_storage, anim).get("ptPermutations")
	if not (perms is Array) or (perms as Array).is_empty():
		return out
	var perm = perms[clampi(permutation, 0, (perms as Array).size() - 1)]
	_group_events(p_storage, _sno(perm.get("snoEffectGroup")) if perm is Dictionary else -1, 0.0, 0, out, topology)
	out.sort_custom(func(x, y): return float(x.t) < float(y.t))
	return out


# One effect group's sound events, and those of the groups it adds (TriggerEventAddEffectGroup
# .snoEffectGroup, at its own tDelay: a death clip's group adds actor_death_physical_default,
# which holds the death voice).
# `topology`: the actor's ActorDefinition.eTopology; an effect whose arTopology is set is his only
# when it lists it (a death by fire gives its voice in actor_death_fire under arTopology), and is
# left out when the topology is not known (-1).
static func _group_events(p_storage, group: int, t0: float, depth: int, out: Array, topology := -1) -> void:
	if group <= 0 or depth > GROUP_DEPTH:
		return
	var g := _record(p_storage, group)
	for fx in g.get("ptEffects", []):
		if not (fx is Dictionary) or not (fx.get("tMsgTriggeredEvents") is Dictionary):
			continue
		var filtered := false
		for k in ["arWeaponItemTypes", "arMonsterArchetypes", "arActorVariantTypes"]:
			if fx.get(k) is Array and not (fx.get(k) as Array).is_empty():
				filtered = true
		if fx.get("arTopology") is Array and not (fx.get("arTopology") as Array).is_empty():
			var mine := false
			for tp in fx.arTopology:
				mine = mine or (topology >= 0 and int(tp) == topology)
			filtered = filtered or not mine
		if filtered:
			continue
		var on: Array = []
		for s in fx.get("snoSurfaces", []):
			on.append(_sno(s))
		for ev in fx.tMsgTriggeredEvents.get("ptTriggerEvent", []):
			if not (ev is Dictionary):
				continue
			var c: Dictionary = ev.get("tConditions", {}) if ev.get("tConditions") is Dictionary else {}
			if int(c.get("bMute", 0)) != 0:
				continue
			var e := {"t": t0 + float(c.get("tDelay", 0.0)), "chance": float(c.get("flChance", 1.0)), "kind": "", "tag": 0, "table": -1, "sound": -1, "surfaces": on,
				"who": int(c.get("dwConditionFlags", 0)) & WHO_MASK, "ends": EffectEnds.of(ev)}
			match String(ev.get("__type", "")):
				"TriggerEventAddEffectGroup":
					_group_events(p_storage, _sno(ev.get("snoEffectGroup")), float(e.t), depth + 1, out, topology)
				"TriggerEventVoice":
					e.kind = "voice"
					e.tag = int(ev.get("szVoiceTypeTag", 0))
					e.table = _sno(ev.get("snoVoiceSoundTable"))
				"TriggerEventFoley":
					e.kind = "foley"
					e.tag = int(ev.get("szFoleyTypeTag", 0))
					e.table = _sno(ev.get("snoFoleySoundTable"))
				"TriggerEventFootstep":
					e.kind = "step"
					e.table = _sno(ev.get("snoFootstepSoundTable"))
					e["side"] = int(ev.get("eFootstepSide", 0))
				"TriggerEventMusic":            # snoMusic (MusicDefinition): area_sound.gd play_music_event
					e.kind = "music"
					e.sound = _sno(ev.get("snoMusic"))
				"TriggerEventSetAudioState":    # tAudioState {tGroup.uID, tValue.uID}: area_sound.gd set_audio_state
					var st = ev.get("tAudioState")
					if st is Dictionary and st.get("tGroup") is Dictionary and st.get("tValue") is Dictionary:
						e.kind = "state"
						e.tag = int(st.tGroup.get("uID", 0))
						e.sound = int(st.tValue.get("uID", 0))
				"TriggerEventSpawnObject", "TriggerEventAddObject":
					var n = ev.get("snoname")
					if n is Dictionary and int(n.get("group", -1)) == SOUND_GROUP:
						e.kind = "sound"
						e.sound = _sno(n)
			if e.kind != "":
				out.append(e)


# SoundTableDefinition: {"tags": szTag -> row, "ids": dwID -> row, "default": row, "fallback"};
# a row is [snoSound, snoSoundFriendly, snoSoundNotFriendly].
static func read_table(p_storage, table: int, into: Dictionary, depth := 0) -> void:
	if table <= 0 or into.has(table) or depth > FALLBACK_DEPTH:
		return
	var r := _record(p_storage, table)
	var t := {"tags": {}, "ids": {}, "default": [], "fallback": _sno(r.get("snoFallbackTable"))}
	into[table] = t
	for e in r.get("tEntries", []):
		if not (e is Dictionary):
			continue
		var row := [_sno(e.get("snoSound")), _sno(e.get("snoSoundFriendly")), _sno(e.get("snoSoundNotFriendly"))]
		if int(e.get("szTag", 0)) != 0:
			t.tags[int(e.szTag)] = row
		if int(e.get("dwID", 0)) != 0:
			t.ids[int(e.dwID)] = row
	if r.get("tDefaultEntry") is Dictionary:
		var d: Dictionary = r.tDefaultEntry
		t.default = [_sno(d.get("snoSound")), _sno(d.get("snoSoundFriendly")), _sno(d.get("snoSoundNotFriendly"))]
	read_table(p_storage, int(t.fallback), into, depth + 1)


# What a generated person goes on: [the table of his steps at a run, at a walk], -1 for none of his own. It is his
# NPCComponentSetDefinition.eDefaultLegFootstepType (12 of 255 sets: 2 or 3; arLegFootstepTypeOverrides is empty in all). HYPOTHESIS: the kinds are counted as ActorSoundTableData has its
# tables: 1 snoNPCBarefoot..., 2 snoNPCCloth..., 3 snoNPCLeather...; the women in long dresses have 2, the men of the Frac in boots 3.
const SHOD := ["", "snoNPCBarefoot%sSoundTable", "snoNPCCloth%sSoundTable", "snoNPCLeather%sSoundTable"]
static func shod_tables(p_storage, actor: Dictionary, sounds: Dictionary) -> Array:
	var npc = actor.get("ptNPCData")
	var set_id := _sno(npc[0].get("snoNPCComponentSet")) if npc is Array and not (npc as Array).is_empty() and npc[0] is Dictionary else -1
	if set_id <= 0:
		return [-1, -1]
	var s := _record(p_storage, set_id)
	var kind := int(s.get("eDefaultLegFootstepType", 0))
	if kind <= 0 or kind >= SHOD.size():
		return [-1, -1]
	return [_sno(sounds.get(SHOD[kind] % "Run")), _sno(sounds.get(SHOD[kind] % "Walk"))]


# Everything of one actor: {"actor", "voice", "foley" [tables], "run", "hit_by", "hit_sound",
# "clips" {name -> [events]}, "tables" {table -> read_table}}. `clip_anims`: clip name -> animation.
static func read(p_storage, actor: int, clip_anims: Dictionary) -> Dictionary:
	var out := {"actor": actor, "voice": -1, "foley": [], "run": -1, "hit_by": -1, "hit_sound": 0, "clips": {}, "tables": {}}
	var a := _record(p_storage, actor)
	var st = a.get("ptSoundTableData")
	if st is Array and not (st as Array).is_empty() and st[0] is Dictionary:
		out.voice = _sno(st[0].get("snoVoiceSoundTable"))
		out.run = _sno(st[0].get("snoRunSoundTable"))
		var over = st[0].get("arFoleyOverrides")
		if over is Array and (over as Array).size() == 1 and over[0] is Dictionary:   # ours: see the header
			for t in over[0].get("unk_f77a839", []):
				if _sno(t) > 0:
					(out.foley as Array).append(_sno(t))
	var cd = a.get("ptCombatData")
	if cd is Array and not (cd as Array).is_empty() and cd[0] is Dictionary:
		out.hit_by = _sno(cd[0].get("snoHitBySoundTable"))
		out.hit_sound = int(cd[0].get("eWeaponHitsound", 0))
	var shod := shod_tables(p_storage, a, st[0] if st is Array and not (st as Array).is_empty() and st[0] is Dictionary else {})
	if int(shod[0]) > 0:
		out.run = shod[0]
	for t in [out.voice, out.run, out.hit_by] + (out.foley as Array):
		read_table(p_storage, int(t), out.tables)
	for name in clip_anims:
		var clip: Array = clip_anims[name] if clip_anims[name] is Array else [clip_anims[name], 0]      # [animation, permutation]
		var evs := clip_events(p_storage, int(clip[0]), int(clip[1]), int(a.get("eTopology", -1)) if a.has("eTopology") else -1) if int(clip[0]) > 0 else []
		for e in evs:
			if String(e.kind) == "step" and int(e.table) <= 0 and int(shod[1]) > 0 and String(name).contains("walk"):
				e.table = shod[1]
			read_table(p_storage, int(e.table), out.tables)
		out.clips[name] = evs
	return out


# The hero's foley tables by what he wears. `worn`: [[place, material tag], ...] with place 0 the
# chest's, 1 the helm's, 2 the legs' thing (item actor's arFoleyMaterialTags[0].szTag).
# The actor's ptSoundTableData[0].arFoleyOverrides[] {tFoleyMaterialTag.szTag, unk_f77a839[4]}: the
# entry of the thing's tag gives the table of its place; HYPOTHESIS for the order of the four, read
# from the tables' names (barbarian, tag 851451682: ..._Torso, ..._Helm, ..._Legs, none).
# No entry for the tag: `defaults` (tag -> GlobalAVData.arFoleyMaterialTags[].snoDefaultSoundTable).
# -> {"foley": [tables, chest first], "tables": {table -> read_table}}
static func worn_foley(p_storage, actor: int, worn: Array, defaults: Dictionary) -> Dictionary:
	var out := {"foley": [], "tables": {}}
	var st = _record(p_storage, actor).get("ptSoundTableData")
	var over = st[0].get("arFoleyOverrides") if st is Array and not (st as Array).is_empty() and st[0] is Dictionary else null
	for w in worn:
		var table := -1
		for o in (over if over is Array else []):
			if o is Dictionary and o.get("tFoleyMaterialTag") is Dictionary and int(o.tFoleyMaterialTag.get("szTag", 0)) == int(w[1]):
				var four = o.get("unk_f77a839")
				if four is Array and int(w[0]) < (four as Array).size():
					table = _sno(four[int(w[0])])
				break
		if table <= 0:
			table = int(defaults.get(int(w[1]), -1))
		if table > 0 and not (out.foley as Array).has(table):
			(out.foley as Array).append(table)
			read_table(p_storage, table, out.tables)
	return out


# The row of a table (and the tables it falls back on) for a tag or an id; [] when none.
static func row_of(tables: Dictionary, table: int, tag: int, id: int, depth := 0) -> Array:
	if table <= 0 or not tables.has(table) or depth > FALLBACK_DEPTH:
		return []
	var t: Dictionary = tables[table]
	if tag != 0 and (t.tags as Dictionary).has(tag):
		return t.tags[tag]
	if id != 0 and (t.ids as Dictionary).has(id):
		return t.ids[id]
	var r := row_of(tables, int(t.fallback), tag, id, depth + 1)
	return r if not r.is_empty() else (t.default as Array)


# Of a row's three sounds the one for who acts (see the header).
static func row_sound(row: Array, own: bool) -> int:
	if row.size() < 3:
		return -1
	if own:
		return int(row[0])
	return int(row[2]) if int(row[2]) > 0 else int(row[0])


# The sound of one clip event of an actor; -1: none. `surface`: the ground under it (steps).
static func event_sound(data: Dictionary, e: Dictionary, own: bool, surface := -1) -> int:
	match String(e.kind):
		"sound":
			return int(e.sound)
		"voice":
			return row_sound(row_of(data.tables, int(e.table) if int(e.table) > 0 else int(data.voice), int(e.tag), 0), own)
		"foley":
			var tables: Array = [int(e.table)] if int(e.table) > 0 else (data.foley as Array)
			for t in tables:
				var s := row_sound(row_of(data.tables, int(t), int(e.tag), 0), own)
				if s > 0:
					return s
		"step":
			return row_sound(row_of(data.tables, int(e.table) if int(e.table) > 0 else int(data.run), 0, surface), own)
	return -1


# The sound of a blow: `target`'s hit-by table, the row of `hitter`'s weapon hit sound.
static func hit_sound(target: Dictionary, hitter: Dictionary, own: bool) -> int:
	return row_sound(row_of(target.tables, int(target.hit_by), 0, int(hitter.hit_sound)), own)


## The sounds of an actor's clips that the play may want at once (another's ears: not the hero's
## own versions): every event's sound and, for the steps, the sound of each ground their tables
## name (the world does not say here which ground he will stand on), `most_steps` of them at most.
## For scenes.gd, which reads their files with the world. [sounds, how many of them are steps'].
static func sounds_ahead(data: Dictionary, most_steps: int, own := false) -> Array:
	var out := {}
	var steps := {}
	for name in data.get("clips", {}):
		for e in data.clips[name]:
			if String(e.kind) != "step":
				var s := event_sound(data, e, own, -1)
				if s > 0:
					out[s] = true
				continue
			if most_steps <= 0:
				continue
			var table := int(e.table) if int(e.table) > 0 else int(data.run)
			for depth in FALLBACK_DEPTH + 1:
				if table <= 0 or not (data.tables as Dictionary).has(table):
					break
				var t: Dictionary = data.tables[table]
				for row in (t.ids as Dictionary).values() + [t.default]:
					var s := row_sound(row, false)
					if s > 0 and not out.has(s) and steps.size() < most_steps:
						steps[s] = true
				table = int(t.fallback)
	# The blows that land on him (_blow: the row of his hit-by table for the hitter's weapon): which
	# weapon will hit is not known here, so every row's sound, in the version the play takes (the
	# hero's blow on a monster is the hero's own, a monster's on the hero another's). OURS
	# (sound.clip_ahead_hit_sounds): how many at most. The note is told with the actor's line.
	var hits := {}
	var rows := 0
	var most_hits: int = Rules.whole("sound.clip_ahead_hit_sounds", 24)
	var table := int(data.get("hit_by", -1))
	for depth in FALLBACK_DEPTH + 1:
		if table <= 0 or not (data.tables as Dictionary).has(table):
			break
		var t: Dictionary = data.tables[table]
		for row in (t.ids as Dictionary).values() + [t.default]:
			rows += 1
			var s := row_sound(row, not own)
			if s > 0 and not out.has(s) and not steps.has(s) and hits.size() < most_hits:
				hits[s] = true
		table = int(t.fallback)
	var deaths := []
	for name in data.get("clips", {}):
		if String(name).begins_with("death:"):
			deaths.append("%s %d" % [String(name).trim_prefix("death:"), (data.clips[name] as Array).size()])
	data["ahead_note"] = "read ahead: %d sounds of clips, %d of steps' grounds, %d of blows on him (%d rows of hit-by table %d); events of his deaths: %s" % [
		out.size(), steps.size(), hits.size(), rows, int(data.get("hit_by", -1)), ", ".join(deaths) if not deaths.is_empty() else "none"]
	return [out.keys() + steps.keys() + hits.keys(), steps.size()]


# ---------------------------------------------------------------- in play

# `p_view`: scenes.gd, for its `ambient` and `combat` (made after this, and anew with a new world).
func setup(p_storage, p_area, p_hero: Node3D, p_view, p_hero_actor: int, p_hero_clips: Dictionary) -> void:
	storage = p_storage
	area = p_area
	hero = p_hero
	view = p_view
	hero_actor = p_hero_actor
	hero_clips = p_hero_clips


func _ready() -> void:
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = area.world_bus() if area != null else "Master"   # under the place's reverb (area_sound.gd)
		add_child(p)
		_players.append(p)


## The deaths an actor has clips for (stats.gd DEATH_KEYS and the plain "Death"), as clip names
## "death:<key>" -> animation: ambient.gd puts the clip of the blow's kind in the player's "death"
## when he dies, so "death" alone does not say which clip plays. _follow takes the events of the
## one the scene says it played (the actor's entry: "death_key"), else those of "death".
static func death_anims(an: Dictionary) -> Dictionary:
	var out := {}
	for k in Stats.DEATH_KEYS + ["Death"]:
		if an.has(k):
			out["death:" + String(k)] = int(an[k])
	return out


# The clip name -> animation of an ambient actor, as scenes.gd built its clips.
func _clip_anims(actor: int) -> Dictionary:
	var an: Dictionary = storage.actor_animations(actor).get("animations", {})
	var out := {}
	var keys := [["idle", "AnimKey_Neutral"], ["walk", "AnimKey_Walk"], ["death", Stats.death_key(an, damage_type)]]
	if combat != null:
		keys += combat.clip_slots(actor, an)
	out.merge(death_anims(an))
	for k in keys:
		if an.has(k[1]):
			out[k[0]] = int(an[k[1]]) if k.size() < 3 else [int(an[k[1]]), int(k[2])]
	return out


# An actor of each kind as the world first showed one (_process): whether he was within hearing
# and his clip player (the clip he plays is read first).
var _seen := {}


## An actor's data read elsewhere (scenes.gd reads a monster's with the world, on the worker: in
## play the worker is busy with the world for minutes, and data asked for then came as he took
## his first step, silent). `data`: what read() gave for the actor's clips.
func take(actor: int, data: Dictionary) -> void:
	if actor <= 0 or data.is_empty() or _actors.get(actor) is Dictionary:
		return
	_took(actor, data, _seen.get(actor, {"near": false}), "read with the world")
	# his steps' sounds for the ground one of his kind stands on now, if the world has placed one
	# (else _process asks once he is seen): after a cutscene the worker is busy for long
	var amb = view.get("ambient") if view != null and is_instance_valid(view) else null
	if amb != null and is_instance_valid(amb) and area != null and is_instance_valid(area):
		for a in amb.actors:
			if a is Dictionary and int(a.get("actor", -1)) == actor and a.get("node") != null and is_instance_valid(a.node):
				var ground := int(area.surface_at((a.node as Node3D).position))
				if ground >= 0:
					_step_sounds(actor, ground, false)
					break


# The actor's data is here: kept, and its sounds go to the line of those read ahead.
func _took(actor: int, d: Dictionary, seen: Dictionary, how: String) -> void:
	_actors[actor] = d
	var sounds := {}
	# the clip he plays now last in this list: warm(first) puts each before those waiting, so
	# its sounds are the first read (his next step, not a death cry he may never give)
	var pl = instance_from_id(int(seen.get("player", 0))) if int(seen.get("player", 0)) != 0 else null
	var plays := String((pl as AnimationPlayer).current_animation) if pl is AnimationPlayer else ""
	var names: Array = (d.clips as Dictionary).keys()
	if names.has(plays):
		names.erase(plays)
		names.append(plays)
	for name in names:
		for e in d.clips[name]:
			if String(e.kind) == "step":
				continue   # a step's sound is the ground's: _step_sounds, once he is seen standing
			var s := event_sound(d, e, actor == hero_actor, -1)
			if s > 0:
				sounds[s] = true
	# its blows' own noises (combat.gd, when it is a foe already read)
	if combat != null and actor != hero_actor and combat.get("_monsters") is Dictionary and combat._monsters.has(actor):
		for at in combat._monsters[actor].get("attacks", []):
			for one in [at] + at.get("later", []):
				var its := PowerFields.own_sound(one.get("sounds", {}), false, true)
				if its > 0:
					sounds[its] = true
	# those of an actor within hearing go before the others waiting
	warm(sounds.keys(), bool(seen.near))
	if report:
		var n := 0
		for name in d.clips:
			n += (d.clips[name] as Array).size()
		print("clip sound: actor %d (%s), %s: %d sound events in %d clips, voice table %d, %d foley tables, hit-by table %d, weapon hit sound %d; %d sounds to read ahead" % [actor,
			storage.sno_info(actor).get("name", "?"), how, n, (d.clips as Dictionary).size(), int(d.voice), (d.foley as Array).size(), int(d.hit_by), int(d.hit_sound), sounds.size()])
		if d.has("ahead_note"):
			print("clip sound: actor %d, %s" % [actor, String(d.ahead_note)])


# The sounds of an actor's steps on one ground go to the line (the hero's steps are
# step_sound.gd's). Other grounds are read at his first step on them.
var _stepped := {}   # actor -> true: asked for the ground he was first seen on
func _step_sounds(actor: int, ground: int, first: bool) -> void:
	_stepped[actor] = true
	var d = _actors.get(actor)
	if not (d is Dictionary) or ground < 0 or actor == hero_actor:
		return
	var sounds := {}
	for name in d.clips:
		for e in d.clips[name]:
			if String(e.kind) == "step":
				var s := event_sound(d, e, false, ground)
				if s > 0:
					sounds[s] = true
	warm(sounds.keys(), first)


# The actor's data, read once on the worker; {} until it is there.
func data_of(actor: int) -> Dictionary:
	if _actors.has(actor):
		return {} if _actors[actor] is String else _actors[actor]
	if actor <= 0 or WwiseMusic.storage_busy():
		return {}   # (the actor's animations are read from the storage: not while the worker reads it)
	var anims: Dictionary = hero_clips if actor == hero_actor else _clip_anims(actor)
	var st = storage
	var seen: Dictionary = _seen.get(actor, {"near": true})
	var work := func(): return read(st, actor, anims)
	var done := func(d): _took(actor, d, seen, "read in play")
	if run_async.is_valid():
		if run_async.call(work, done):
			_actors[actor] = "wait"
		return {}
	done.call(work.call())
	return _actors[actor]


## Sounds (SoundDefinition ids) to read ahead, one a frame, so that their first playing is heard.
## `first`: before the others waiting (a sound about to be played).
func warm(sounds: Array, first := false) -> void:
	for s in sounds:
		if int(s) <= 0:
			continue
		# (one read already is not asked for again: it would wait in the line for the worker)
		if area != null and is_instance_valid(area) and not area._pending(int(s)):
			_warm.erase(int(s))
			continue
		if first:
			_warm.erase(int(s))
			_warm.push_front(int(s))
		elif not _warm.has(int(s)):
			_warm.append(int(s))


## Whether any of these sounds given to warm() is still waiting to be read (none named: any at all).
func warming(sounds: Array = []) -> bool:
	if sounds.is_empty():
		return not _warm.is_empty()
	for s in sounds:
		if _warm.has(int(s)):
			return true
	return false


var _ask_at := 0        # whose turn it is among the actors to be looked at for sounds to be read
func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_work(dt)
	Steps.part("the clips' sounds", t0)


func _work(_dt: float) -> void:
	if storage == null or area == null or not is_instance_valid(area) or hero == null or not is_instance_valid(hero):
		return
	# read ahead: one sound at a time, so the first blow is not silent
	if not _warm.is_empty() and not WwiseMusic.storage_busy():
		area._stream(int(_warm[0]), false)
		if not area._pending(int(_warm[0])):
			_warm.pop_front()
	if view != null and is_instance_valid(view):
		ambient = view.get("ambient")
		var c = view.get("combat")
		if c != combat:
			combat = c
			if combat != null and combat.has_signal("hero_hurt") and not combat.hero_hurt.is_connected(_hero_hurt):
				combat.hero_hurt.connect(_hero_hurt)
	if muted or bool(area.get("muted")):
		_state.clear()
		return
	_follow(hero, hero.get("player"), hero_actor, true)
	if ambient != null and is_instance_valid(ambient):
		# (all of them once in "sound.clip_ask_each" s, so many a frame: thousands at once held each other frame for 0.1 s)
		var all: Array = ambient.actors
		var share := mini(clampi(ceili(all.size() * _dt / maxf(0.001, Rules.num("sound.clip_ask_each", 0.25))), 1, Rules.whole("sound.clip_ask_most", 300)), all.size())
		var from := _ask_at if _ask_at < all.size() else 0
		_ask_at = from + share
		for a in all.slice(from, from + share):
			if not (a is Dictionary) or int(a.get("actor", -1)) <= 0 or a.get("node") == null or not is_instance_valid(a.node):
				continue
			var near: bool = (a.node as Node3D).position.distance_to(hero.position) <= NO_RANGE
			# A monster's sounds are read from when he stands in the world with his clips, not from
			# his first clip in hearing (that one was silent), and not from his first fight either:
			# a monster is what combat.gd monster() says of the actor's record. Asked only once the worker has read
			# its kind (met(): asked before, monster() read all its powers here, 0.23 and 0.42 s of a frame) and while the
			# worker is free, and data_of takes the worker for one kind of actor at a time: the
			# world's and the windows' reading is not delayed.
			if a.get("player") != null:
				if not _actors.has(int(a.actor)):
					if not _seen.has(int(a.actor)) or (near and not bool(_seen[int(a.actor)].near)):
						_seen[int(a.actor)] = {"near": near, "player": (a.player as Object).get_instance_id()}
					if combat != null and combat.has_method("monster") and (not combat.has_method("met") or combat.met(int(a.actor))) and not WwiseMusic.storage_busy(false) \
							and not (combat.monster(int(a.actor)) as Dictionary).is_empty():
						data_of(int(a.actor))
				elif _actors[int(a.actor)] is Dictionary and not _stepped.has(int(a.actor)):
					_step_sounds(int(a.actor), int(area.surface_at((a.node as Node3D).position)), near)
		# the monsters combat.gd runs
		for a in (combat.fighters() if combat != null and combat.has_method("fighters") and combat.get("ambient") != null else all):
			if a.has("fight") and int(a.get("actor", -1)) > 0 and is_instance_valid(a.get("node")) and (a.node as Node3D).position.distance_to(hero.position) <= NO_RANGE:
				_follow(a.node, a.get("player"), int(a.actor), false, String(a.get("death_key", "")))
				if int(a.get("winced", 0)) != int(a.get("winced_heard", 0)):      # (a clip over the one that plays: combat.gd react)
					a["winced_heard"] = a.winced
					_pass(a.node, data_of(int(a.actor)), int(a.actor), false, "flinch", "flinch", -0.001, INF)
		# a blow of the hero's that landed (ambient.gd hurt: last_hit, last_hit_at)
		var at := float(ambient.get("last_hit_at")) if "last_hit_at" in ambient else 0.0
		if at != _hit_seen:
			_hit_seen = at
			var t = ambient.get("last_hit")
			if t is Dictionary and int(t.get("actor", -1)) > 0:
				_blow(int(t.actor), hero_actor, true, (t.node as Node3D).position if t.get("node") != null and is_instance_valid(t.node) else hero.position, t.get("blow_sounds", {}))


# One actor's clip against its events: those passed since the last frame are played.
func _follow(node: Node3D, pl, actor: int, own: bool, death_key := "") -> void:
	if not (pl is AnimationPlayer):
		return
	var id := node.get_instance_id()
	if not (pl as AnimationPlayer).is_playing():
		_silence(_state.get(id, {}), false)
		_state.erase(id)
		return
	var d := data_of(actor)
	var playing := String((pl as AnimationPlayer).current_animation)
	var pos := float((pl as AnimationPlayer).current_animation_position)
	var s: Dictionary = _state.get(id, {"clip": "", "at": 0.0})
	if playing != String(s.clip) or (pos < float(s.at) and (pl as AnimationPlayer).get_animation(playing).loop_mode == Animation.LOOP_NONE):
		_silence(s, playing == "death")
		s = {"clip": playing, "at": -0.001}   # the clip starts (or starts again): its events from 0 on
	var was := float(s.at)
	s.at = pos
	_state[id] = s
	if d.is_empty():
		return
	if own and not hero_foley.is_empty() and d.get("worn") != hero_foley:
		d.worn = hero_foley   # what the hero wears now: its foley tables in place of the actor's
		d.foley = hero_foley.foley
		(d.tables as Dictionary).merge(hero_foley.tables)
	if own and not (d.clips as Dictionary).has(playing) and node.has_method("phase_sounds"):      # a phase of a skill: its events came with the skill
		var ps: Dictionary = node.phase_sounds(playing)
		if not ps.is_empty():
			d.clips[playing] = ps.events
			(d.tables as Dictionary).merge(ps.tables)
	# the death the scene played (see death_anims), where its events were read
	var events_of := playing
	if playing == "death" and death_key != "" and (d.clips as Dictionary).has("death:" + death_key):
		events_of = "death:" + death_key
	if report and playing == "death" and was < 0.0 and not _said.has("death %d %s" % [actor, events_of]):
		_said["death %d %s" % [actor, events_of]] = true   # (each sound is told once: this says which clip's events a death took)
		print("clip sound: the death of %d takes the events of \"%s\": %d events" % [actor, events_of, ((d.clips as Dictionary).get(events_of, []) as Array).size()])
	_pass(node, d, actor, own, events_of, playing, was, pos)


# The events of the clip `events_of` between two of its moments.
func _pass(node: Node3D, d: Dictionary, actor: int, own: bool, events_of: String, playing: String, was: float, pos: float) -> void:
	for e in (d.get("clips", {}) as Dictionary).get(events_of, []):
		var t := float(e.t)
		if not ((t > was and t <= pos) if pos >= was else (t > was or t <= pos)):
			continue
		if String(e.kind) == "step" and own:
			continue   # the hero's steps are step_sound.gd's
		if int(e.who) != 0 and (int(e.who) & (WHO_OWN if own else WHO_ENEMY)) == 0:
			continue   # another listener's version of the sound
		if float(e.chance) < 1.0 and randf() > float(e.chance):
			continue
		var surface := int(area.surface_at(node.position)) if String(e.kind) == "step" or not (e.surfaces as Array).is_empty() else -1
		if not (e.surfaces as Array).is_empty() and not (e.surfaces as Array).has(surface):
			continue
		if String(e.kind) == "music":
			area.play_music_event(int(e.sound))
			continue
		if String(e.kind) == "state":
			area.set_audio_state(int(e.tag), int(e.sound))
			continue
		if String(e.kind) == "step":
			stepped.emit(node, actor, int(e.get("side", 0)), surface)
		var sound := event_sound(d, e, own, surface)
		if sound > 0:
			var by := _play(sound, node.position, "%s of %d in clip \"%s\"" % [e.kind, actor, playing])
			var ends: Dictionary = e.get("ends", {})
			if by != null and _state.has(node.get_instance_id()) and (int(ends.get("clip", 0)) != EffectEnds.KEEP or int(ends.get("dead", 0)) != EffectEnds.KEEP):
				(_state[node.get_instance_id()].get_or_add("rings", []) as Array).append([by, by.get_meta("turn"), ends])


# A clip is over (`dead`: for that of his death): the sounds it began that are to end with it (effect_ends.gd) go out.
# OURS: within sound.clip_out s, so that none of them clicks; a clip that goes round is not over.
func _silence(s: Dictionary, dead: bool) -> void:
	for r in s.get("rings", []):
		var how := maxi(int(r[2].get("clip", 0)), int(r[2].get("dead", 0)) if dead else 0)
		var p: AudioStreamPlayer = r[0]
		if how == EffectEnds.KEEP or not is_instance_valid(p) or not p.playing or p.get_meta("turn", -1) != r[1] or not Rules.flag("sound.ends_with_clip", true):
			continue
		var out := create_tween()
		out.tween_property(p, "volume_db", -60.0, Rules.num("sound.clip_out", 0.08) * (1.0 if how == EffectEnds.CUT else 4.0))
		out.tween_callback(func():
			if p.get_meta("turn", -1) == r[1]:
				p.stop())
		p.set_meta("out", out)
	s.erase("rings")


func _hero_hurt(_damage: float, by: Dictionary) -> void:      # (by.blow_sounds: power_fields.gd sounds)
	if int(by.get("actor", -1)) > 0 and hero != null and is_instance_valid(hero):
		_blow(hero_actor, int(by.actor), false, hero.position, by.get("blow_sounds", {}))


# A blow landed on `target` by `hitter` (both ActorDefinition); `own`: the hero's blow.
# `said`: what the blow's power says of its noise: one of its own, a row of the table beside the weapon's or instead of it.
func _blow(target: int, hitter: int, own: bool, at: Vector3, said := {}) -> void:
	if not Rules.flag("sound.blow_by_power", true):
		said = {}
	var its := PowerFields.own_sound(said, own, not own)
	if its > 0:
		_play(its, at, "blow of %d on %d, the power's own" % [hitter, target])
	var t := data_of(target)
	var h := data_of(hitter)
	if t.is_empty() or h.is_empty():
		return
	if own and hero_hit_sound > 0:
		h = h.duplicate()
		h.hit_sound = hero_hit_sound   # the weapon held, not the bare actor's
	if int(said.get("row", 0)) > 0:
		var other := hit_sound(t, h.merged({"hit_sound": int(said.row)}, true), own)
		if other > 0:
			_play(other, at, "blow of %d on %d (the power's hit sound %d)" % [hitter, target, int(said.row)])
	if not said.get("normal", true):
		return
	var sound := hit_sound(t, h, own)
	if sound > 0:
		_play(sound, at, "blow of %d on %d (weapon hit sound %d)" % [hitter, target, int(h.hit_sound)])
	elif report and not _said.has("%d:%d" % [target, hitter]):
		_said["%d:%d" % [target, hitter]] = true
		print("clip sound: no row for weapon hit sound %d in the hit-by table %d of actor %d" % [int(h.hit_sound), int(t.hit_by), target])


var _started := {}      # sound -> when it was last begun (s)

## Whether the record's limits (area_sound.gd limits_of) let the sound begin there now.
func room_for(sound: int, at: Vector3, info: Dictionary, now: float) -> bool:
	if not Rules.flag("sound.record_limits", true):
		return true
	if float(info.get("again", 0.0)) > 0.0 and now - float(_started.get(sound, -1e9)) < float(info.again):
		return false
	var most := int(info.get("most", 0))
	if most <= 0:
		return true
	var n := 0
	for p: AudioStreamPlayer in _players:
		if p.playing and int(p.get_meta("sound", -1)) == sound and at.distance_to(p.get_meta("at", Vector3.INF)) <= float(info.get("apart", 0.0)):
			n += 1
	return n < most


var _turn := 0      # each sound begun has a number
func _play(sound: int, at: Vector3, what: String) -> AudioStreamPlayer:
	var stream = area._stream(sound, false)
	if report and not _said.has(sound) and not WwiseMusic.storage_busy():
		_said[sound] = true
		print("clip sound: %s -> sound %d (%s)" % [what, sound, storage.sno_info(sound).get("name", "?")])
	if stream == null:
		if report and not _said.has(-sound):
			_said[-sound] = true
			print("clip sound: %s -> sound %d is not ready (being read, the worker busy, or it cannot be played): silent this time" % [what, sound])
		return null   # being read (the next one sounds) or cannot be played (area_sound.gd says why)
	if report and not _said.has("played %d" % sound):
		_said["played %d" % sound] = true
		print("clip sound: %s -> sound %d plays" % [what, sound])
	var info: Dictionary = area.sound_info(sound)
	if not room_for(sound, at, info, Time.get_ticks_msec() / 1000.0):
		return null
	var reach := float(info.range)
	if reach <= 0.0:
		reach = NO_RANGE
	var gain := clampf(1.0 - at.distance_to(hero.position + Observers.ear()) / reach, 0.0, 1.0)
	if gain <= 0.01:
		return null
	var p: AudioStreamPlayer = null
	for q: AudioStreamPlayer in _players:
		if not q.playing:
			p = q
			break
	if p == null:   # all ringing: the oldest gives way
		p = _players.pop_front()
		_players.append(p)
	var out = p.get_meta("out") if p.has_meta("out") else null
	if out is Tween and (out as Tween).is_valid():
		(out as Tween).kill()
	_turn += 1
	p.set_meta("turn", _turn)
	p.stream = stream
	p.volume_db = SOUND_DB + linear_to_db(gain)
	var vary: float = PITCH if stream is AudioStreamOggVorbis else 0.0      # (else its bank says how it varies: event_sound.gd)
	p.pitch_scale = randf_range(1.0 - vary, 1.0 + vary)
	p.play()
	p.set_meta("sound", sound)
	p.set_meta("at", at)
	_started[sound] = Time.get_ticks_msec() / 1000.0
	return p
