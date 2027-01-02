# S9 G4/G5 (docs/00, docs/10 M17): a quest's phases run in order, from the quest record.
#
# From the record (QuestDefinition.arQuestPhases): each phase has callback sets; a set with a link
# (ptLink.dwDestinationPhaseUID) moves the quest to that phase once every callback in it has had
# nNeeded matching events; sets without a link are what the objective shows. A callback waits for
# one event type (tScriptMessageMap.eEventType) whose filters match: a marker (set, nID), a level
# area, a conversation, a named script message.
#
# Events raised here (types as the records use them, 10 M17):
#   52, 60 the hero is within a marker's trigger (trigger_shape.gd), or REACH m of a marker that is none;
#   32 an interaction with an actor: the player's click on it (_on_interacted); a hero that walks
#      by himself (--auto, the opening) does it when he comes within TALK m of its marker (ours);
#   50 the hero is in a level area: the quest's own, once the phase starts (ours: no per-place
#      level areas yet);
#   11 a conversation ended: the player starts it by a click on the person at the callback's marker
#      (_on_interacted, _talks_of); a hero that walks by himself starts it on arrival (ours);
#   36 a named script message: the game's server scripts send them (e.g. "VoiceDone" when a voice
#      line ends); ours: sent when the phase's walk target is reached, or after STAND_IN s without one;
#   10 a conversation begins (a marker, a conversation; _begins); a cinematic one: ours on arrival, as 11; the
#      phase's event-73 callback names the cutscene (snoEffectGroup) the `cutscene` signal asks
#      for; 73 when it has played (cutscene_done);
#   74 sent as the phase starts (no filters; its meaning is not known).
# A kill (0) is raised by combat.gd `killed` (_on_killed). Other events (entering another world) are not raised yet. With `auto`, a
# phase still waiting FORCE_AFTER s after its walk (or its stand-in messages) takes its nearest
# linked set as done (ours, G9), so the chain goes on; the log names the events stood in for.
#
# With `auto` the hero walks to each phase's target by itself (for checks: the whole quest);
# without it the player steers the hero from the start, as in the game (`opening` true walks the
# first phase only: our old scripted opening, kept for checks).
extends Node

const Rules = preload("res://viewer/rules.gd")
const TriggerShape = preload("res://viewer/trigger_shape.gd")   # how far a trigger reaches, by its marker's record
const Stats = preload("res://viewer/stats.gd")
const Reach = preload("res://viewer/reach.gd")
const SignPanel = preload("res://viewer/sign_panel.gd")
const Talks = preload("res://viewer/talks.gd")
const Conditions = preload("res://viewer/quest_conditions.gd")   # the callbacks' own conditions
const GameText = preload("res://viewer/game_text.gd")   # the game's text markup, made plain
const Townsfolk = preload("res://viewer/townsfolk.gd")
const Acting = preload("res://viewer/talk_acting.gd")
const TalkTurns = preload("res://viewer/talk_turns.gd")     # who turns to whom in it
const TalkLines = preload("res://viewer/talk_lines.gd")     # which lines are said, and whose words they are
const TalkLook = preload("res://viewer/talk_look.gd")       # heads turned to who speaks
const Staging = preload("res://viewer/talk_staging.gd")   # a talk's effect group: pauses, camera, the hero's gestures
const Chains = preload("res://viewer/quest_chains.gd")   # the phase a quest starts in
const Mercenaries = preload("res://viewer/mercenaries.gd")
const Ledger = preload("res://viewer/quest_ledger.gd")   # the hero's quest book (its shape is ours)
const VoiceLines = preload("res://viewer/voice_lines.gd")   # a line's length from its record

# Ours, each a rule of rules.gd (sections "quests" and "talks", edited in DevTools):
var REACH: float:         # m within which the hero has reached a marker that names no radius
	get: return Rules.num("quests.reach", 3.0)
var TALK: float:          # m within which the hero talks to / uses what a phase waits for
	get: return Rules.num("quests.talk_reach", 4.0)
var STAND_IN: float:      # s after which the server's messages of a phase are stood in for
	get: return Rules.num("quests.stand_in_seconds", 4.0)
var FORCE_AFTER: float:   # s a phase waits after its walk before auto takes its way on
	get: return Rules.num("quests.force_after", 6.0)
# HYPOTHESIS: event 89 is the same death as event 0, told to the hero who had a part in it: its filters are those of 0 (actor, family,
# group, rank) beside "Self" or "Player" (742 callbacks; the whispers' "Slay Maggots: 50" counts by it). Here each death is the hero's.
const SLAIN := 89
const TALKS := [10, 11]   # a conversation begins, and is over
const USES := [32, 78, 83]   # the player uses an actor (HYPOTHESIS for 78: its filters name a gizmo by its marker or its actor; for 83, a
                             # sign is read: 70 of the gizmos its filters name in all quests are signs, kind 98)
const EVENT_NAMES := {0: "kill", 11: "conversation", 23: "buy an item", 32: "interact", 5: "come out", 45: "group fallen", 46: "group gone", 51: "within a distance", 78: "use", 83: "read", 2: "attack", 8: "life within", 13: "each so many seconds", 21: "quest item had", 43: "walk ended", 53: "leave marker", 57: "power used", 71: "fight's area entered", 75: "enter subzone", 36: "script message", 49: "enter world",
	50: "in area", 52: "reach marker", 60: "marker event", 72: "area event", 74: "phase start"}
# subtitles: reading time (ours: the records' display times are not understood)
var CHARS_PER_SECOND: float:
	get: return Rules.num("talks.chars_per_second", 14.0)
var LINE_LEAST: float:    # ours: s the shortest line stays
	get: return Rules.num("talks.line_least_seconds", 2.0)

signal phase_changed(uid: int, header: String)
signal finished
signal foe_fell(marker_set: int, marker: int)   # a foe that things of its layer stand by (core scene.cpp W3g)
signal counted(uid: int)   # a callback has had one more event, and what stands in the world asks for its count
signal posted(type: int, params: Dictionary)   # every event, for side_quests.gd
signal progressed(header: String)   # the phase's line with its count, after an event that counts towards it
signal sign_read(node: Node3D, text: String)   # a sign the player used, with its text (sign_panel.gd)
var offers = null        # side_play.gd: the quests to be taken of those who stand here (the prologue sets it)
var side = null          # side_quests.gd: the small quests inside this one (the prologue sets it)
signal cutscene(effect_group: int)   # G9: play this in-game cutscene, then call cutscene_done
signal line(speaker: String, text: String)   # "" when a conversation ends
# The same line with what its showing needs (talk_ui.gd): the conversation's eConvType, the shown
# name, the text ("" when the conversation ends) and the speaker in the scene (Node3D or null).
signal said(kind: int, who: String, text: String, at)
signal spoken(conv: int, node: int)   # the line of this node of the conversation is being said
# its voice (area_sound.gd say_line): a canned line's is another conversation's; how: {"by", "ear": who says it and who hears it, "sound"}
signal line_voice(conv: int, node: int, how: Dictionary)
signal audio_state(group: int, value: int)      # a talk's, by its effect group; 0: over
var hero_name := ""   # the hero's shown name in conversations (the prologue sets it)

var storage
var hero: Node3D
var inventory = null     # inventory.gd and items.gd, for a quest's reward (the prologue sets them)
var items = null
var vendors = null       # vendors.gd and its screen ui_vendor.gd (the prologue sets them)
var shop = null
var quest := {}
var texts := {}
var markers := {}        # "set:id" -> {position, sno, name}
var level_area := -1
var hero_class := "Bar"  # the Player lines' class tag
var female := false
# Ours, in place of the game's server scripts: lines said in passing when a phase starts. No record
# in the game's files says when these conversations start (the dependency table only gives them to
# the quest: docs/11_conversations.md CV9); the game's
# server-side quest script does, as it sends the phase its script messages. Each entry is taken
# from the game's own screen: phase uid -> conversations, keyed by the quest's first phase's text
# list id (the quest record carries no id of its own here).
#   449536 (the prologue's first quest), phase 145 "Idź za Vani": Frac_Prologue_Village_07,
#   Vani's "Chyba wiem, o co chodzi. Chodź. Wszystko ci wyjaśnię." as she leads to the fireplace.
const SERVER_ASIDES := {449536: {145: [641776]}}
# A person who leads the hero, read from the quest's own records (no quest or actor is named
# here). A phase asks for it when
#   - a callback of event 84 names a marker and shows the quest's mark there (eIndicatorType 2):
#     the mark is on a person, the one the scene has standing at that marker, and
#   - the phase's way on (a linked set) waits for a script message (36).
# The person then walks to the place the quest stores for the phase the way on leads to
# (QuestPhase.unk_47f8481 of the linked phase), the mark goes with her, and when she stands there
# the awaited message is sent and her marker is where she stands, so the next phase's talk and mark
# are there. Measured on the prologue: phase 145 "Idź za Vani" (84 at Vani's marker, waits for
# "VaniReachedTheFireplace") leads to 142 "Porozmawiaj z Vani", stored at the fire 13 m from the hut.
# Ours: the reading of event 84 as "stay by this person" (its name is not in the definitions) and
# the sending of the message on arrival (the game's server script sends it).
const EVENT_BY_PERSON := 84
var PAST_DOOR: float:     # ours: m beyond a door a led person's place is looked for
	get: return Rules.num("quests.past_door", 12.0)
var LED_MARKER: float:    # ours: m within which a marker is the led person's own
	get: return Rules.num("quests.led_marker", 1.0)
var _led_uid := -1       # the phase a person is leading in (its stand-in messages wait)
var _led := {}           # that person's actor entry
var _asides := 0         # the running aside's number: a newer one, or a conversation, ends it
var quest_id := -1       # the quest's SNO (the prologue sets it), for SERVER_ASIDES
var auto := false        # walk every phase's target
var opening := false     # the first phase is walked without control (off: the player steers)

var phases := {}         # uid -> phase
var current := -1
var counts := {}         # callback uid -> events had
var target := Vector3.INF
var _target_kept := false   # the target is the place the phase keeps, nothing better is known
var target_world := -1   # the world the target's callback names, or -1
# Other worlds of the quest (prologue.gd loads them; world_gates.gd reads their ways in and out).
signal world_wanted(world: int)
# The phase waits for the death of an actor no layer of the scene places (the game's server puts
# it down): put it at `at` and call monster_placed. Ours: `at` is where the phase before led.
signal monster_wanted(actor: int, at: Vector3, count: int)
var last_target := Vector3.INF     # the walk target of the phase before
# Markers put down in play (a prefab's trigger, its points): {position, groups, name}. A "reach a
# marker" callback that names an actor group (ScriptEventParamActorGroup) and no marker handle is
# had within reach of one of that group.
var placed_things := {}      # actor -> the place a prefab put down in play has it at
var placed_markers := []
var _monsters_asked := {}          # "phase:actor" asked for
var _monster_pending := false      # one is being read: the stand-in for its kill waits
   # the quest's way leads into this world: load it and call entered_world
var world := -1            # the world that stands (the prologue sets it; -1: worlds are not followed)
var outer_world := -1      # the world left for this one (a dungeon's outside), or -1
var outer_markers := {}    # that world's markers, "set:id" -> {position, sno, name}
var area_spots := {}       # level area -> where its volume stands in the loaded world
var areas_now := []        # the level areas the hero stands in (area_changed)
var areas_watched := false # somebody tells them (prologue.gd _world_watch); else the quest's own area counts as entered: the
                           # next quest's village, 450 m off, was "reached" while he stood in the cathedral
var _outer_target := false # the phase's objective is a marker of the world left
var _refused := {}         # worlds the prologue could not load (world_refused): not asked for again
# Where the phase shows its mark (the map's pin and the one over the place): the markers of its
# callbacks with eIndicatorType 2. Measured on quest 449536: every callback with a place to go to or
# a person to talk to has 2 (the trigger by the village's mound, Oswen, Vani), every other 3 (the
# door's optional interaction, script messages, world changes).
const INDICATOR_AT_REGION := 1
const INDICATOR_AT_MARKER := 2
var indicators: Array = []
var target_key := ""
var talking := false
var talked := {}         # conversation sno -> true
var log_lines := []


func setup(p_storage, p_hero: Node3D, p_quest: Dictionary, p_texts: Dictionary, p_markers: Dictionary) -> void:
	storage = p_storage
	hero = p_hero
	quest = p_quest
	texts = p_texts
	markers = p_markers
	level_area = _sno(quest.get("snoLevelArea"))
	for ph in quest.get("arQuestPhases", []):
		phases[int(ph.dwUID)] = ph
	var first: int = Chains.start_phase(quest)
	hero.arrived.connect(_on_arrived)
	# a monster's death (combat.gd `killed`) is the quest's kill event, type 0
	if hero.get("combat") != null:
		hero.combat.killed.connect(_on_killed)
		hero.combat.casts.ground = called_places
	_loaded_sets()
	_stand_people()
	var from := _saved_phase(first)   # a save's phase (below: saving), else the first
	_enter(from)
	_saved_counts(from)


# The marker sets the scene has loaded (the keys of `markers`), for the persons' own talks (talks.gd).
func _loaded_sets() -> void:
	if talks == null:
		return
	var seen := {}
	for k in markers:
		seen[int(String(k).get_slice(":", 0))] = true
	talks.set_loaded(seen.keys())


# The people take the state their markers give them (townsfolk.gd:
# MarkerActorData.ptMonsterActorData.snoStartingAnimSetOverride), once each: those of the start, then those who come later
# with a chunk or because they stood far off (scenes.gd _later_actors), looked for once a second (ours).
var _folk_look := 0.0
var _folk_busy := false
func _folk_come(dt: float) -> void:
	_folk_look -= dt
	if _folk_look > 0.0 or _folk_busy:
		return
	_folk_look = 1.0
	_marks_of_party()
	if not _folk_new().is_empty():
		_stand_people()


# The marker of one of a party (party_leader) goes with him: a talk with Lorath beside Prava is where he stands, not at the
# place 80 m back where the two set out (578010, phase 147). It is back at its own place when he is no more.
func _marks_of_party() -> void:
	var amb = hero.get("ambient") if hero != null else null
	if amb == null or not is_instance_valid(amb):
		return
	var here := {}
	for a in amb.actors:
		if a.has("marker_key") and not a.get("dead", false) and is_instance_valid(a.get("node")) and (a.node as Node3D).visible:
			here[a.marker_key] = (a.node as Node3D).position
	for k in markers:
		var m: Dictionary = markers[k]
		if not here.has(k) and not m.has("own_place"):
			continue
		var at: Vector3 = here.get(k, m.get("own_place", m.position))
		# (nearer than a talk asks him to stand at his marker, stands_at: with 1.5 m here and 1 m there one who stopped between
		# the two could not be talked to)
		if at.distance_to(m.position) < minf(1.5, maxf(OWN_MARKER, AT_MARKER) * 0.5):
			continue
		if not m.has("own_place"):
			m["own_place"] = m.position
		m.position = at
		if target_key == k:
			_find_target(current, _led_now)


# Who has not been asked for a marker's state yet.
func _folk_new() -> Array:
	var amb = hero.get("ambient") if hero != null else null
	if amb == null or not is_instance_valid(amb) or amb.has_meta("townsfolk"):   # (a check's, nobody to stand)
		return []
	return amb.actors.filter(func(a): return not a.has("marker_asked") and a.get("player") != null and is_instance_valid(a.get("node")))


func _stand_people() -> void:
	if _folk_busy:
		return
	_folk_busy = true
	await _storage_free()   # not beside the worker: waits a frame at a time, no stall
	await _stand_new()
	_folk_busy = false


func _stand_new() -> void:
	var come := _folk_new()
	if come.is_empty():
		return
	for a: Dictionary in come:
		a["marker_asked"] = true
	if _townsfolk == null:
		_townsfolk = Townsfolk.new(storage)
	var folk = _townsfolk
	var plan: Dictionary = folk.plan(markers, come)
	if (plan.standing as Array).is_empty() or (plan.sets as Dictionary).is_empty():
		return
	var found: Array = await _on_worker(func(): return folk.matches(plan))
	var n := 0
	for m: Dictionary in found:
		m["entry"] = plan.entries[int(m.at)]
		if await _takes(folk, m):
			n += 1
	if n > 0:
		print("quest: %d people stand as their markers say" % n)


func _takes(folk, m: Dictionary) -> bool:
	if not folk.bones(m):
		return false
	var made: Dictionary = await _on_worker(func(): return folk.clips(m))
	var ts := Time.get_ticks_usec()
	var took: bool = folk.take(m, made)
	Game.slow("quest: a person takes the marker's state", ts)
	return took


# The same for those a prefab put down in play has brought (ambient.gd "stance"): a person, or one who keeps the peace till
# a talk with him is had (Elias, 577901:2, chants to the sky). Who is to fight has his own stance.
func _stand_placed() -> void:
	var amb = hero.get("ambient") if hero != null else null
	if amb == null or not is_instance_valid(amb):
		return
	if _townsfolk == null:
		_townsfolk = Townsfolk.new(storage)
	for a: Dictionary in amb.actors.duplicate():
		if int(a.get("stance", 0)) <= 0 or a.has("stance_asked") or not (a.get("peace", false) or amb._is_person(int(a.actor)) and not a.has("fight")):
			continue
		a["stance_asked"] = true
		a["stance_peace"] = a.get("peace", false)
		await _takes(_townsfolk, {"entry": a, "actor": int(a.actor), "anim_set": int(a.stance), "key": "of a prefab", "name": str(a.actor), "set_name": str(a.stance)})


# QD4zf. A foe by his record whom the quest still has the hero talk to at his marker keeps the peace till that talk is had
# (the witch Valtha, 1043093: her marker 592558:471 gives her eTeamIndex 1, she is spoken to in phase 97 of 589390 and fought in
# 41; the hero killed her on his way in, and nobody was there to talk to). Looked for along the phases' ways on, as far as one
# with a small quest (41) or the fall of that very foe.
var _parley_in := 0.0
var _parley_uid := -2
var _parley_at: Array[String] = []
var _parley_with := []      # made_peace()

func _parley(dt: float) -> void:
	_parley_in -= dt
	if _parley_in > 0.0 and _parley_uid == current:
		return
	_parley_in = 1.0
	var amb = hero.get("ambient") if hero != null and is_instance_valid(hero) else null
	if amb == null or not is_instance_valid(amb):
		return
	if _parley_uid != current:
		_parley_uid = current
		_parley_at = talks_ahead(current)
		_parley_with = made_peace(current)
		for actor in Stats.turned.keys():      # (whom an earlier phase had for a foe)
			if hero.get("combat") != null and hero.combat.has_method("turn_foe"):
				hero.combat.turn_foe(actor, false)
	for a: Dictionary in amb.actors:
		if a.has("team") and a.get("peace", false) and not a.get("dead", false) and not a.has("parley") and _turns_on_him(a):
			a.erase("team")
			a.erase("peace")
			if amb.has_method("_is_person") and amb._is_person(int(a.actor)) and hero.get("combat") != null and hero.combat.has_method("turn_foe"):
				hero.combat.turn_foe(int(a.actor))
			print("quest: phase %d: %d, whose marker makes him no foe, is one now" % [current, int(a.actor)])
		var keeps := false
		if int(a.get("actor", -1)) in _parley_with and not a.get("dead", false) and (a.has("parley") or not a.get("peace", false)):
			keeps = true
		elif not a.get("dead", false) and (a.has("parley") or not a.get("peace", false)):
			for mk in _parley_at:
				if markers.has(mk) and int(markers[mk].get("sno", -1)) == int(a.get("actor", -2)) and (a.has("parley") or stands_at(a, mk)):
					keeps = true
					break
		if keeps and not a.has("parley"):
			a["parley"] = true
			a["peace"] = true
			if a.has("fight") or hero.get("combat") != null and not hero.combat.monster(int(a.actor)).is_empty():
				print("quest: %d keeps the peace till the talk with them" % int(a.actor))
		elif not keeps and a.has("parley"):
			a.erase("parley")
			a.erase("peace")


# One whose marker gives him a side that is not the foes' (hollow_boss_QST_Stillborn_03 has 1) is a foe once a phase waits for
# his fall, and what falls leads on (OURS: the game's server changes the side). Those of the hero's own side are named by
# their marker or their kind for that, not by a group: an escort's group falls where it fails. Unless that fall is the only way
# on: the pillars of 593912 phase 214 and the three wolves of 593914 phase 353 have the hero's side by their markers and are to be beaten.
func _turns_on_him(a: Dictionary) -> bool:
	for r in [self, asks]:
		if r == null or not is_instance_valid(r) or not r.phases.has(r.current):
			continue
		var ends: bool = int(r.phases[r.current].get("dwFlags", 0)) & Chains.ENDS
		for cs in r.phases[r.current].get("arCallbackSets", []):
			if (cs.get("ptLink", []) as Array).is_empty() and not ends and not r.life_calls_talk(r.phases[r.current], cs) \
					and not cs.get("arCallbacks", []).any(func(c): return r.life_before_message(r.phases[r.current], c)):      # (Rathma's golem: his marker has 1)
				continue
			for cb in cs.get("arCallbacks", []):
				if not int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in [0, 2, 8, 45]:
					continue
				var mk := _marker_of(cb)
				if mk != "" and markers.has(mk) and int(markers[mk].get("sno", -1)) == int(a.actor):
					if mk == _placed_by(a):
						return true
				elif _actor_of(cb) == int(a.actor):
					return true
				elif int(a.team) != Stats.TEAM_ALLIES or fall_is_the_way(r.phases[r.current]):
					var said := JSON.stringify(cb.get("tScriptMessageMap", {}))
					if said.contains("gbidActorGroup") and _groups_of(a).any(func(g): return said.contains(str(g))):
						return true
	return false


## Whether `cs`, a set that leads nowhere, waits for a share of someone's life (8) in a phase that goes on by the end of a talk
## nobody is named to begin (11 with no marker): he fights till then and the talk follows (1478609 phase 51: Urivar at 5 of 100,
## then the cutscene QST_Naha_X1_Cine_NKU). OURS: no record joins the two.
func life_calls_talk(phase: Dictionary, cs: Dictionary) -> bool:
	if not (cs.get("ptLink", []) as Array).is_empty() or not (cs.get("arCallbacks", []) as Array).any(func(cb): return int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) == LIFE_WITHIN):
		return false
	# (a fall that names the talk's callback in its unk_9c1ea4f brings it about, is_called: he may fall. 2401324 phase 6, 16 -> 40)
	var fallen := {}
	for o in phase.get("arCallbackSets", []):
		for cb in o.get("arCallbacks", []):
			if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) == 0 and int(cb.get("unk_9c1ea4f", 0)) > 0:
				fallen[int(cb.unk_9c1ea4f)] = true
	if (phase.get("arCallbackSets", []) as Array).any(func(o): return (o.get("arCallbacks", []) as Array).any(func(cb):
			return fallen.has(int(cb.get("dwUID", -1))) and int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in [10, 11])):
		return false
	return (phase.get("arCallbackSets", []) as Array).any(func(o): return not (o.get("ptLink", []) as Array).is_empty() and not (o.get("arCallbacks", []) as Array).is_empty() \
		and (o.arCallbacks as Array).all(func(cb): return int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in [10, 11] and _marker_of(cb) == ""))


# Whether the phase goes on by nothing but the fall of a group (45), or kills in one (0).
static func fall_is_the_way(phase: Dictionary) -> bool:
	var lead: Array = phase.get("arCallbackSets", []).filter(func(cs): return not (cs.get("ptLink", []) as Array).is_empty())
	return lead.size() == 1 and (lead[0].get("arCallbacks", []) as Array).all(func(cb): return int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in [0, 45])


# Those of a party: whose marker is linked to the marker of one the quest has sent on his way (the knights, Lorath, Neyrelle
# and Donan of 764964 to Prava's, 54) keep with him (followers.gd). {} for one of no party, or while nobody is sent.
var _sent_ones := {}      # marker -> the actor sent from it
var _set_links := {}      # marker set -> {marker nID -> [nIDs]}
func _read_party_links(set_id: int) -> void:
	_set_links[set_id] = null
	var st = storage
	Game.run_soon(self, func():
			var by_id := {}
			var rec = JSON.parse_string(st.record_json(set_id))
			for mk in (rec.get("tMarkerSet", []) if rec is Dictionary else []):
				if mk is Dictionary and mk.get("ptMarkerLinks") is Array:
					by_id[int(mk.get("nID", -1))] = (mk.ptMarkerLinks as Array).map(func(l): return "%d:%d" % [set_id, int(l.get("nMarkerID", -1))])
			return by_id,
		func(got): _set_links[set_id] = got if got is Dictionary else {})


func party_leader(a: Dictionary) -> Dictionary:
	if _sent_ones.is_empty():
		return {}
	if not a.has("party"):
		var own := _placed_by(a)
		var set_id := int(own.get_slice(":", 0)) if own != "" else 0
		if set_id > 0 and not _set_links.has(set_id):
			_read_party_links(set_id)
		if set_id > 0 and _set_links[set_id] == null:      # (read beside the play: he is of no party till it is there)
			return {}
		a["party"] = _set_links[set_id].get(int(own.get_slice(":", 1)), []) if set_id > 0 else []
		if not (a.party as Array).is_empty():
			a["marker_key"] = own
	for k in a.party:
		var b = _sent_ones.get(k)
		if b != null and not is_same(b, a) and not b.get("dead", false) and is_instance_valid(b.get("node")) and (b.node as Node3D).visible:
			return b
	return {}


# Where one of a party stands once the one sent has come to his place: a set with an escort holds rows of bare places
# (MarkerLocation, numbered one after another): 764964, whose party is 11, has the ten 339-348 round Prava's end of the way
# and two rows of 11 for later; Hell_Horadrim_Escort_Sequence has such rows too. The row is the one with the place nearest to
# where he was sent, within that place's own trigger; that nearest place is his own. HYPOTHESIS: that the rows are this; the
# record does not say who takes which: OURS, in the order of the markers, those nearest to the end first. null while he walks, or without a row.
var _sent_places := {}     # marker of the one sent -> the marker he is sent to
var _party_places := {}    # that marker -> {marker of one of the party -> place}
func party_place(a: Dictionary, b: Dictionary):
	var lead_key: String = b.get("sent_from", "")
	if b.get("leading", false) or not a.has("marker_key") or not _sent_places.has(lead_key):
		return null
	var to: String = _sent_places[lead_key]
	if not markers.has(to):
		return null
	if not _party_places.has(to):
		_party_places[to] = _row_of(to, lead_key)
	return _party_places[to].get(a.marker_key)


func _row_of(to: String, lead_key: String) -> Dictionary:
	var ms := to.get_slice(":", 0)
	var end: Vector3 = markers[to].position
	var ids := []
	for k: String in markers:
		if k.get_slice(":", 0) == ms and String(markers[k].get("name", "")) == "MarkerLocation":
			ids.append(int(k.get_slice(":", 1)))
	ids.sort()
	var near := -1
	for i in ids.size():
		var d := (markers["%s:%d" % [ms, ids[i]]].position as Vector3).distance_to(end)
		if d <= reach_of(markers[to]) and (near < 0 or d < (markers["%s:%d" % [ms, ids[near]]].position as Vector3).distance_to(end)):
			near = i
	if near < 0:
		return {}
	var from := near
	var till := near
	while from > 0 and ids[from] - ids[from - 1] <= 2:
		from -= 1
	while till + 1 < ids.size() and ids[till + 1] - ids[till] <= 2:
		till += 1
	var left: Array = ids.slice(from, till + 1).filter(func(n): return n != ids[near]).map(func(n): return markers["%s:%d" % [ms, n]].position)
	var who: Array = (_set_links[int(ms)] if _set_links.get(int(ms)) is Dictionary else {}).get(int(lead_key.get_slice(":", 1)), []).duplicate()
	who.sort_custom(func(p, q): return int(String(p).get_slice(":", 1)) < int(String(q).get_slice(":", 1)))
	var out := {}
	for k in who:
		if left.is_empty() or not markers.has(k):
			break
		var best: Vector3 = left[0]
		for p: Vector3 in left:
			if p.distance_to(end) < best.distance_to(end):
				best = p
		out[k] = best
		left.erase(best)
	print("quest: %d of the party have places round %s" % [out.size(), to])
	return out


## Whether the quest has him on his way just now.
func is_sent(a: Dictionary) -> bool:
	return a.get("leading", false) and _walkers.values().any(func(w): return is_same(w, a))


# Whether others are linked to the marker of the one sent: he leads them (764964:54 names ten).
func leads_party(a: Dictionary) -> bool:
	party_leader(a)
	return not (a.get("party", []) as Array).is_empty()


# As _sent_to, for one of the hero's side whom the event names by his kind alone (Prava on her way through Caldeum, 578010 phase
# 43, callback 123): his marker and the place, [] for others.
func _ally_sent_to(cb: Dictionary) -> Array:
	var mm: Dictionary = cb.get("tScriptMessageMap", {})
	var who := _actor_of(cb)
	if int(mm.get("eEventType", -1)) != 52 or who <= 0:
		return []
	var place := _marker_of(cb)
	if place == "" or not markers.has(place):
		return []
	for a: Dictionary in hero.ambient.actors:
		if int(a.get("actor", -1)) == who and int(a.get("team", -1)) == Stats.TEAM_ALLIES and is_instance_valid(a.get("node")) and (a.node as Node3D).visible:
			var own := _placed_by(a)
			return [own, place] if own != "" and own != place else []
	return []


## Whether an actor is one the quest talks to in any of its phases, there where the scene has him.
func is_spoken_to(a: Dictionary) -> bool:
	var home: Vector3 = a.get("home", Vector3.INF)
	for u in phases:
		for cs in phases[u].get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in TALKS:
					var mk := _marker_of(cb)
					if mk != "" and markers.has(mk) and int(markers[mk].get("sno", -1)) == int(a.get("actor", -2)) and (markers[mk].position as Vector3).distance_to(home) <= maxf(OWN_MARKER, AT_MARKER):
						return true
	return false


## The markers of the talks the quest has from phase `uid` on, as far as a fight comes first (see _parley).
func talks_ahead(uid: int) -> Array[String]:
	var out: Array[String] = []
	var fought := {}      # markers and actors that fall before
	var seen := {uid: true}
	var ring := [uid]
	while not ring.is_empty():
		var next := []
		for u in ring:
			if not phases.has(u):
				continue
			var ends := false
			for cs in phases[u].get("arCallbackSets", []):
				for cb in cs.get("arCallbacks", []):
					var ty := int(cb.get("tScriptMessageMap", {}).get("eEventType", -1))
					var mk := _marker_of(cb)
					if ty in TALKS and mk != "" and not fought.has(mk) and not (mk in out) and not (u == uid and int(counts.get(int(cb.dwUID), 0)) > 0):
						if not (markers.has(mk) and fought.has(int(markers[mk].get("sno", -1)))):
							out.append(mk)
					elif ty == 41:
						ends = true
					elif ty in [0, 2, 8]:
						if mk != "":
							fought[mk] = true
						if _actor_of(cb) > 0:
							fought[_actor_of(cb)] = true
			if ends:
				continue
			for cs in phases[u].get("arCallbackSets", []):
				for l in cs.get("ptLink", []):
					var to := int(l.get("dwDestinationPhaseUID", -1))
					if not seen.has(to):
						seen[to] = true
						next.append(to)
		ring = next
	return out


# The talk is had and the peace is over: he stands as one who fights.
func _peace_over() -> void:
	var amb = hero.get("ambient") if hero != null else null
	for a: Dictionary in (amb.actors if amb != null and is_instance_valid(amb) else []):
		if a.get("stance_peace", false) and not a.get("peace", false):
			a.erase("stance_peace")
			Townsfolk.own(a)
			var p = a.get("player")
			if p is AnimationPlayer and not (p as AnimationPlayer).is_playing() and (p as AnimationPlayer).has_animation("idle"):
				(p as AnimationPlayer).play("idle")


static func _sno(v) -> int:
	return int(v.sno) if v is Dictionary and v.has("sno") else -1


static func _key(h) -> String:
	return "%d:%d" % [_sno(h.get("snoMarkerSet")), int(h.get("nID", -1))] if h is Dictionary else ""


func header() -> String:
	if current < 0:
		return ""
	for cs in phases[current].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var k := "Callback%dHeader" % int(cb.dwUID)
			if texts.has(k) and _line_shown(cb):
				return _tokens(String(texts[k]), cb)
	return String(texts.get("Phase%dOutsideSubzoneHeader" % current, ""))


# QuestCallback.snoHeaderDisplayCondition: the line is there only while it holds (132 of the quests' callbacks); what cannot be told shows it.
func _line_shown(cb: Dictionary) -> bool:
	var c := _sno(cb.get("snoHeaderDisplayCondition"))
	return c <= 0 or Conditions.holds(c, _facts_of_play()) != false


# Such a condition may change while the phase lasts: looked at each LINE_EACH s (ours), in the phases that have one.
const LINE_EACH := 1.0
var _line_wait := 0.0
var _line_last := ""
var _line_phase := -1
func _line_again(dt: float) -> void:
	_line_wait -= dt
	if _line_wait > 0.0 or current < 0:
		return
	_line_wait = LINE_EACH
	if not phases[current].get("arCallbackSets", []).any(func(cs): return cs.get("arCallbacks", []).any(func(cb): return _sno(cb.get("snoHeaderDisplayCondition")) > 0)):
		return
	var h := header()
	if _line_phase == current and h != _line_last:
		progressed.emit(h)
	_line_phase = current
	_line_last = h


# ---- the places the records draw on the map ----
# QuestCallback.tRegionDefault, and arRegionOverrides in its stead (the first nValidRegionOverrides of them): where on the map the
# thing is to be looked for, in the world snoWorld: eType 1 a circle (vCenterPos, flRadius: 12 m in 1762 of 1883), 0 a
# polygon (vPolygonPoints). 2734 of the 31595 callbacks have one.
static func regions_of(cb: Dictionary) -> Array:
	var own: Array = []
	for r in ((cb.get("arRegionOverrides") as Array).slice(0, int(cb.get("nValidRegionOverrides", 0))) if cb.get("arRegionOverrides") is Array else []):
		own.append(r)
	if not own.any(func(r): return r is Dictionary and int(r.get("bValid", 0)) != 0):
		own = [cb.get("tRegionDefault")]
	var out := []
	for r in own:
		if not (r is Dictionary) or int(r.get("bValid", 0)) == 0:
			continue
		if int(r.get("eType", 0)) == 1:
			var c = r.get("vCenterPos")
			if c is Array and c.size() >= 2 and float(r.get("flRadius", 0.0)) > 0.0:
				out.append({"at": Vector2(c[0], c[1]), "r": float(r.flRadius)})
		else:
			var pts := PackedVector2Array()
			for p in (r.get("vPolygonPoints") if r.get("vPolygonPoints") is Array else []):
				pts.append(Vector2(p[0], p[1]))
			if pts.size() >= 3:
				var mid := Vector2.ZERO
				for p in pts:
					mid += p / pts.size()
				out.append({"at": mid, "points": pts})
	return out


## The regions of the phase the map shows now (hud.gd): of the callbacks that still wait, in the world that stands.
## HYPOTHESIS, from eIndicatorType: 1 shows the region (408 of its 850 callbacks have one), 2 the mark, and the region where the
## mark's own place is not known here (a callback with a region and no marker at all: 751 of 2217).
var regions := []
func _find_regions(uid: int) -> void:
	regions = []
	for w in _waiting_regions(uid):
		var mk := _marker_of(w.cb)
		if int(w.cb.get("eIndicatorType", -1)) == 1 or int(w.cb.get("eIndicatorType", -1)) == INDICATOR_AT_MARKER and not markers.has(mk):
			regions.append_array(w.of)


func _waiting_regions(uid: int) -> Array:
	var out := []
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			if _sno(cb.get("snoWorld")) != world or world <= 0 or int(counts.get(int(cb.dwUID), 0)) >= int(cb.get("nNeeded", 1)) or not allowed(cb):
				continue
			var of := regions_of(cb)
			if not of.is_empty():
				out.append({"cb": cb, "of": of, "on": not (cs.get("ptLink", []) as Array).is_empty()})
	return out


# The middle of the region the phase waits in, for one that names no place of its own (509 phases have a region, no marker and
# no place kept): one that leads on first. OURS that the hero walks to its middle. INF: none.
func _region_place(uid: int) -> Vector3:
	var all := _waiting_regions(uid)
	all.sort_custom(func(a, b): return a.on and not b.on)
	if all.is_empty():
		return Vector3.INF
	var at: Vector2 = all[0].of[0].at
	var z: float = hero.position.z if hero != null else 0.0
	var g = storage.nav_ground(Vector3(at.x, at.y, z)) if storage.has_method("nav_ground") else null
	return Vector3(at.x, at.y, float(g) if g != null else z)


# ---- what a set takes ----
# QuestCallbackSet.arQuestItemsToRemove (324 sets): the things that leave his bag once all of the set has been had.
var _sets_done := {}      # the sets of this phase that are done and had theirs taken
func _take_items() -> void:
	var sets: Array = phases[current].get("arCallbackSets", [])
	for i in sets.size():
		var gone = sets[i].get("arQuestItemsToRemove")
		if not (gone is Array) or (gone as Array).is_empty() or _sets_done.has(i) or inventory == null:
			continue
		var all: Array = sets[i].get("arCallbacks", [])
		if all.is_empty() or not all.all(func(cb): return int(counts.get(int(cb.dwUID), 0)) >= int(cb.get("nNeeded", 1))):
			continue
		_sets_done[i] = true
		for g in gone:
			_take_item(_sno(g.get("snoItem")) if g is Dictionary else -1)


func _take_item(sno: int) -> void:
	for tab in inventory.TABS:
		var cells: Array = inventory.cells(tab)
		for i in cells.size():
			if sno > 0 and cells[i] is Dictionary and int(cells[i].get("sno", 0)) == sno:
				inventory.remove(tab, i)
				print("quest: phase %d takes item %d from his bag" % [current, sno])


# The phase's line has a number in it that is another now: the tracker is told.
var _line_told := ""
func _count_shown() -> void:
	for cs in phases[current].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var text := String(texts.get("Callback%dHeader" % int(cb.dwUID), ""))
			if text == "":
				continue
			if text.findn("{DONE") >= 0 or text.findn("{LEFT}") >= 0:
				var mark := "%d:%d:%d" % [current, int(cb.dwUID), int(counts.get(int(cb.dwUID), 0))]
				if mark != _line_told:
					_line_told = mark
					progressed.emit(header())
			return


# A header's placeholders in capitals ("Zgładź: {MONSTER}") are filled from the callback's
# arSnonameTokens: the shown name (the record's own text "Name") of each record named there, an
# actor for {MONSTER}, a level area for a place. Ours: which token goes to which placeholder is
# taken by their order (the headers read have one of each); a placeholder left without a token,
# or whose record has no name, stays out of the text rather than showing its braces.
func _tokens(text: String, cb: Dictionary) -> String:
	# (waited for only when there is something to read: every phase's header comes here, and with the
	# hero's new clothes under way on the worker the picture stood for 2.7 s)
	var need := int(cb.get("nNeeded", 1))
	var done := mini(int(counts.get(int(cb.dwUID), 0)), need)
	# (the counts, however they are written: {DONE_OVER_NEEDED} in 807 lines, {LEFT} in 335 of the 3750 quests' texts)
	for w in [["{DONE_OVER_NEEDED}", "%d/%d" % [done, need]], ["{DONE}", str(done)], ["{NEEDED}", str(need)], ["{LEFT}", str(need - done)]]:
		text = text.replacen(w[0], w[1])
	if not text.contains("{"):
		return text
	_storage_now()
	var names := []
	for t in cb.get("arSnonameTokens", []):
		# as game.gd shown_text: without the grammar tags a name starts with ("[ms]") and the markup
		var n: String = String(storage.text(_sno(t), "Name")) if _sno(t) > 0 else ""
		names.append(GameText.plain(RegEx.create_from_string("^(\\[[A-Za-z0-9]{1,4}\\])+").sub(n, "")))
	var re := RegEx.create_from_string("\\{([A-Za-z][A-Za-z0-9_]*)(:[^}]*)?\\}")      # ({ITEM:QST_Hawe_Verge3_Spell_Material} names its record too: 589390)
	var out := ""
	var at := 0
	var i := 0
	for m in re.search_all(text):
		out += text.substr(at, m.get_start() - at)
		at = m.get_end()
		if m.get_string(1).begins_with("c_") or m.get_string(1).length() == 1:      # (a colour's or a bold's tag: the tracker's own matter)
			out += m.get_string()
		elif m.get_string(2) != "":      # it writes the record's name itself and has no token: 368502's {ITEM:..Key} stands beside {GIZMO}, whose token is the only one
			var own := m.get_string(2).trim_prefix(":")
			var named: int = {"ITEM": _item_named, "WORLD": _world_named}.get(m.get_string(1).to_upper(), func(_n): return -1).call(own)
			out += GameText.plain(String(storage.text(named, "Name"))) if named > 0 else ""
		elif i < names.size():
			out += String(names[i])
			i += 1
	return (out + text.substr(at)).strip_edges()


# The world of a name, or -1.
static var _worlds_by_name := {}
func _world_named(name: String) -> int:
	if _worlds_by_name.is_empty():
		for e in storage.toc_entries(48):
			_worlds_by_name[String(e.name)] = int(e.id)
	return int(_worlds_by_name.get(name, -1))


# The item of a name among those the quest says it names (arAllReferencedItems), or -1.
func _item_named(name: String) -> int:
	for t in (quest.get("arAllReferencedItems") if quest is Dictionary and quest.get("arAllReferencedItems") is Array else []):
		if t is Dictionary and String(t.get("name", "")) == name:
			return _sno(t)
	return -1


# A quest may end as its last talk begins (event 10 in a closing phase: 602299, phase 111). Its talk is heard to the end
# before the next quest takes its place: the runner went with the talk on its lips, and the hero never got his control back.
var _talk_begins := false
func _finish_after_talk() -> void:
	await get_tree().process_frame
	while talking:
		await get_tree().process_frame
	finished.emit()


# A phase come to again asks for its foes again (632621: the hero left the lair, the fight goes back to its beginning); one who still
# stands is counted before any is asked for.
func _ask_anew(uid: int) -> void:
	for k in _monsters_asked.keys():
		if String(k).begins_with("%d:" % uid):
			_monsters_asked.erase(k)


func _enter(uid: int) -> void:
	if not phases.has(uid):
		current = -1
		print("quest: done")
		_complete()
		if _talk_begins:
			_finish_after_talk()
		else:
			finished.emit()
		return
	current = uid
	_ask_anew(uid)
	_read_talks.clear()
	counts.clear()
	_sets_done.clear()
	_cooled.clear()
	_phase_time = 0.0
	_phase_since = Felled.now()
	_area_looked = false
	_goods_asked(uid)
	_message_waits = false
	_own_started.clear()
	_allowed_now.clear()
	_life_told.clear()
	_life_was.clear()
	for a in _floored:      # (the phase went on by another way: nothing holds him up any more)
		a.erase("life_floor")
		if (_spared.has(int(a.get("actor", -1))) or a.has("called")) and not a.get("dead", false) and is_instance_valid(a.get("node")) and hero != null and hero.get("ambient") != null:
			print("quest: actor %d, beaten, is gone with his phase (OURS)" % int(a.actor))
			hero.ambient.take_out(a)
	_floored.clear()
	var h := header()
	print("quest: phase %d \"%s\"" % [uid, h])
	if h != "" and not (h in _told):
		_told.append(h)
	var ts := Time.get_ticks_usec()
	phase_changed.emit(uid, h)
	_peace_over()
	if talks != null:
		talks.refresh()   # the quest moved on: which talks are on offer is asked anew
	ts = Game.slow("phase: listeners", ts)
	for conv in SERVER_ASIDES.get(quest_id, {}).get(uid, []):
		_aside(int(conv))
	ts = Game.slow("phase: asides", ts)
	_led_uid = -1
	_led = {}
	_lead_since = -1.0
	_lead_ask = 0.0
	var led_to = _lead(uid)
	_led_now = led_to
	_send(uid)
	_path_asked(uid)
	_place_triggers(uid)
	_foes_ahead = false
	_foes_missed = 0.0
	_find_target(uid, led_to)
	_look_for_groups(uid)
	ts = Game.slow("phase: the led person and the target", ts)
	_log_offers(uid)
	_talks_ahead.call_deferred(uid)
	ts = Game.slow("phase: indicators and talk spots", ts)
	_post(74, {})
	if current != uid:
		return
	ts = Game.slow("phase: event 74 posted", ts)
	if not areas_watched:
		_post(50, {"level_area": level_area})
	ts = Game.slow("phase: event 50 posted", ts)
	if current != uid:
		return
	_fell_before(uid)
	if current != uid:
		return
	# and the level areas the hero stands in already (area_changed tells only of a change)
	for a in areas_now.duplicate():
		if (areas_watched or int(a) != level_area) and current == uid:
			_post(50, {"level_area": int(a)})
		if current == uid:
			_post(FIGHT_AREA, {"level_area": int(a)})
	if current != uid:
		return
	if auto or opening:
		if target != Vector3.INF:
			hero.controlled = false
			var view = hero.get("chunks")
			hero.go_to(target, view != null and target_world > 0 and target_world == int(view.auto_world))
			Game.slow("phase: the hero's way", ts)
		else:
			get_tree().create_timer(STAND_IN).timeout.connect(_stand_in_messages.bind(uid))
	else:
		get_tree().create_timer(STAND_IN).timeout.connect(_stand_in_messages.bind(uid))


# The phase's walk target, its marks and the places of its talks and interactions. Asked again when places by group
# have been found (_look_for_groups).
var _led_now = null
var _target_aside := false      # the target is a mark that leads nowhere on, while the phase waits for another world
func _find_target(uid: int, led_to) -> void:
	# the phase's walk target: a marker of a linked set's callback, else of any
	if target != Vector3.INF:
		last_target = target
	target = Vector3.INF
	target_key = ""
	_target_aside = false
	# (first of those that still wait for something: the second of the three growths of 875681 phase 0 once the first fell)
	for pick in [[true, true], [false, true], [true, false], [false, false]]:
		if target_key != "":
			break
		if not pick[1]:      # (before what is done with: 589546 phase 158, the lotus picked, the maggots' nest still to be found)
			target = _small_place(uid)
			if target != Vector3.INF:
				target_world = world
				break
			# nor what is done with before the region of the map of what leads on and still waits (479411 phase 91: the boss's room,
			# once the gate before it is broken)
			if _waiting_regions(uid).any(func(r): return r.on):
				break
		for cs in phases[uid].get("arCallbackSets", []):
			if (not (cs.get("ptLink", []) as Array).is_empty()) != pick[0] or target_key != "":
				continue
			for cb in cs.get("arCallbacks", []):
				if not allowed(cb) or int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) == LEFT_MARKER:
					continue
				if pick[1] and int(counts.get(int(cb.dwUID), 0)) >= int(cb.get("nNeeded", 1)):
					continue
				var mk := _marker_of(cb)
				if mk == "":
					mk = _foe_mark(cb)
				if mk == "":
					mk = _own_foe_mark(cb)
				if mk != "" and markers.has(mk):
					target_key = mk
					target = markers[mk].position
					# (a mark that leads nowhere on, where Taisa says a word on the way, gives way to the way into the world the
					# phase waits for, once that is known: 589546, phase 118)
					_target_aside = not pick[0] and (_wanted_world(uid) > 0 or _goes_on_in(uid) > 0)
					# the callback names the world its marker stands in (snoWorld; null for one
					# in a place entered from here, a cellar): hero.gd walks towards a target of
					# the world in play whose chunk is not read yet
					target_world = _sno(cb.get("snoWorld"))
					break
	# a phase that waits for a level area (event 50, ScriptEventParamLevelArea) walks to that area's
	# volume where the loaded world has one; an objective at a marker of the world left for this
	# one is reached through the way out (prologue.gd)
	_outer_target = false
	if target_key == "" and target == Vector3.INF:
		var pm := _placed_for(uid)
		if not pm.is_empty():
			target = pm.position
	if target_key == "":
		for cs in phases[uid].get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				var mm0: Dictionary = cb.get("tScriptMessageMap", {})
				var mk0 := _marker_of(cb)
				if mk0 != "" and not markers.has(mk0) and outer_markers.has(mk0):
					_outer_target = true
				if int(mm0.get("eEventType", -1)) != 50 or target != Vector3.INF:
					continue
				for f in mm0.get("arEventFilters", []):
					for pf in f.get("pMessageFilter", []):
						if pf is Dictionary and pf.has("snoLevelArea") and area_spots.has(_sno(pf.snoLevelArea)) and target == Vector3.INF:
							target = area_spots[_sno(pf.snoLevelArea)]
	_door_out()
	# Nothing of the loaded world says where it is: the place the phase itself keeps (QuestPhase.unk_47f8481, in the world
	# unk_ed8215b), as "find the hermit's hut" (449862, phase 0), whose area lies in chunks not read yet. 563 phases of all
	# quests keep one and name no marker. The hero walks towards it as to a target of a chunk not read.
	_target_kept = false
	if target == Vector3.INF and not _outer_target:
		var ground = hero.get("chunks") if hero != null else null
		var here_world := int(ground.auto_world) if ground != null else -1
		var kept = phases[uid].get("unk_47f8481")
		var in_world := _sno(phases[uid].get("unk_ed8215b"))
		if kept is Array and kept.size() == 3 and in_world > 0 and in_world == here_world \
				and Vector3(kept[0], kept[1], kept[2]) != Vector3.ZERO:
			target = Vector3(kept[0], kept[1], kept[2])
			target_world = in_world
			_target_kept = true
			print("quest: phase %d keeps its place: %s" % [uid, target.snapped(Vector3.ONE * 0.1)])
	if target == Vector3.INF and not _outer_target:
		target = _talker_place(uid)
		if target == Vector3.INF:
			target = _boss_place(uid)
		if target == Vector3.INF:
			target = _group_place(uid)
		if target == Vector3.INF:
			target = _unplaced_area_place(uid)
		if target == Vector3.INF:
			target = _region_place(uid)
			_target_kept = target != Vector3.INF      # (as the place a phase keeps: whatever is found nearer the truth takes its stead)
		if target != Vector3.INF:
			target_world = world
			print("quest: phase %d leads to %s, by whom it names, its group, its area or the region of the map" % [uid, target.snapped(Vector3.ONE * 0.1)])
	# a led phase has no walk target of the hero's own: the player follows the person himself;
	# with `auto` the hero waits and goes to her in the next phase, so he never stands in her way
	if led_to != null:
		target = Vector3.INF
	_find_regions(uid)
	indicators = []
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mk3 := _marker_of(cb)
			if int(cb.get("eIndicatorType", -1)) == INDICATOR_AT_MARKER and markers.has(mk3) and allowed(cb) and not ((markers[mk3].position as Vector3) in indicators):
				indicators.append(markers[mk3].position)
	# where this phase waits for the player's own doing: a talk (11) or an interaction (32) with an
	# actor. A click on that actor sends the hero there (hero.gd); _on_interacted then counts it.
	if hero != null and "talk_spots" in hero:
		var spots := []
		var things := []
		for cs in phases[uid].get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				var ty := int(cb.get("tScriptMessageMap", {}).get("eEventType", -1))
				var mk2 := _marker_of(cb)
				var talk := _talk_asked(uid, cb)
				if (talk or ty in USES or gives_item(phases[uid], cb)) and markers.has(mk2) and allowed(cb):
					spots.append(markers[mk2].position)
					things.append({"at": markers[mk2].position, "actor": int(markers[mk2].get("sno", -1)), "talk": talk})
		hero.talk_spots = spots
		if hero.get("ambient") != null and is_instance_valid(hero.ambient) and hero.ambient.has_method("set_spot_things"):
			hero.ambient.set_spot_things(things)
		if hero.has_signal("interacted") and not hero.interacted.is_connected(_on_interacted):
			hero.interacted.connect(_on_interacted)


var _lead_since := -1.0     # s the leading person's way is still asked for; -1: not asked yet
var _lead_ask := 0.0        # s to the next asking, 0: none

# The way of a leading person that was not found as the phase began is looked for again.
func _lead_again(dt: float) -> void:
	if _lead_ask <= 0.0:
		return
	_lead_ask -= dt
	_lead_since = maxf(0.0, _lead_since - dt)
	if _lead_ask > 0.0:
		return
	_lead_ask = 0.0
	if current < 0 or _led_uid != current or hero == null or not is_instance_valid(hero):
		return
	var uid := current
	_led_uid = -1
	_led_now = _lead(uid)
	if _led_now == null:
		_find_target(uid, null)
		_stand_in_messages(uid)


# Whether a callback is of one who is no player (ScriptEventParamPlayer.bIsPlayer 0). With a mark over a person it only shows
# whom to follow (567855, phase 121: Donan to the door of the keep, 75 m off); taken as the hero's own talk, the phase waited for ever.
static func _by_another(cb: Dictionary) -> bool:
	for f in cb.get("tScriptMessageMap", {}).get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			if pf is Dictionary and pf.has("bIsPlayer") and int(pf.bIsPlayer) == 0:
				return true
	return false


# Starts the phase's leading person on her way (see EVENT_BY_PERSON); the place, or null.
func _lead(uid: int):
	if hero == null or hero.get("ambient") == null:
		return null
	var at = null       # the person's marker
	var dest = null
	var waits := ""
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			var mk := _marker_of(cb)
			if (int(mm.get("eEventType", -1)) == EVENT_BY_PERSON or _by_another(cb)) and int(cb.get("eIndicatorType", -1)) == INDICATOR_AT_MARKER and markers.has(mk):
				at = markers[mk].position
		if (cs.get("ptLink", []) as Array).is_empty():
			continue
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			if int(mm.get("eEventType", -1)) != 36:
				continue
			for f in mm.get("arEventFilters", []):
				for pf in f.get("pMessageFilter", []):
					if pf is Dictionary and String(pf.get("szString", "")) != "":
						waits = String(pf.szString)
		for l in cs.get("ptLink", []):
			var to: Dictionary = phases.get(int(l.get("dwDestinationPhaseUID", -1)), {})
			var p = to.get("unk_47f8481")
			if p is Array and p.size() == 3 and Vector3(p[0], p[1], p[2]) != Vector3.ZERO:
				dest = Vector3(p[0], p[1], p[2])
	if at == null or dest == null or waits == "":
		return null
	# where the phase itself sends this person (event 52), that is the place, not the next phase's: Eru (1478574 phase 74) was
	# led up a rock 36 m from the mark he was sent to, by turns with the way there, and stood
	var sent = _sent_place(uid, at)
	if sent != null:
		dest = sent
	var amb = hero.ambient
	var a: Dictionary = amb.actor_at(at, LED_MARKER)
	if a.is_empty() or (dest as Vector3).distance_to(at) < LED_MARKER:
		return null
	var from: Vector3 = (a.node as Node3D).position
	# The stored place may be a door (the prologue's is the inn's door marker, 490612:30): the game's
	# server script then walks her on inside ("VaniReachedTheFireplace"). Ours: she goes on to the
	# nearest place marker (MarkerLocation, no actor of its own) beyond the door, up to PAST_DOOR m
	# from it (487411:65 by the inn's fire).
	var door_at = null
	for k in markers:
		if amb.doors.has(int(markers[k].get("sno", -1))) and (markers[k].position as Vector3).distance_to(dest) < LED_MARKER:
			door_at = markers[k].position
	if door_at != null:
		var best := INF
		var way: Vector3 = (door_at as Vector3) - from
		for k in markers:
			var mp: Vector3 = markers[k].position
			var d := mp.distance_to(door_at)
			if String(markers[k].get("name", "")) == "MarkerLocation" and d < PAST_DOOR and d < best and (mp - (door_at as Vector3)).dot(way) > 0.0:
				best = d
				dest = mp
	# no way to the place past the door (the inn's room is cut off in our grid, not solved): she
	# goes as far as the door
	if door_at != null and dest != door_at and not amb.lead(a, dest, door_at):
		print("quest: no way past the door to %s; the leading person goes to the door" % (dest as Vector3).snapped(Vector3.ONE * 0.1))
		dest = door_at
	if not a.get("leading", false) and not amb.lead(a, dest):
		# The ground of the way may not be read yet (767300 phase 11: Lorath's altar is 50 m off, its grid came 24 s later, and
		# the snakes were let out with him still at his first place). OURS: he is asked again each second, as long as the rule says.
		if _lead_since < 0.0:
			_lead_since = Rules.num("quests.lead_wait", 40.0)
			print("quest: no way yet for the leading person to %s: asked again for %.0f s" % [(dest as Vector3).snapped(Vector3.ONE * 0.1), _lead_since])
		if _lead_since > 0.0:
			_led_uid = uid      # (the messages wait with him)
			_lead_ask = 1.0
			return dest
		print("quest: no path for the leading person to ", dest)
		return null
	var key := ""
	for k in markers:
		if (markers[k].position as Vector3).distance_to(from) < LED_MARKER and (key == "" or (markers[k].position as Vector3).distance_to(from) < (markers[key].position as Vector3).distance_to(from)):
			key = k
	_led_uid = uid
	_led = a
	Townsfolk.own(a)   # she leaves her marker: the actor's own stance again (townsfolk.gd)
	print("quest: actor %d leads from %s to %s (marker %s)" % [int(a.actor), from.snapped(Vector3.ONE * 0.1), (dest as Vector3).snapped(Vector3.ONE * 0.1), key])
	var done := func(who: Dictionary) -> void:
		if who != a:
			return
		for k in markers:
			if (markers[k].position as Vector3).distance_to(from) < LED_MARKER:
				markers[k].position = (a.node as Node3D).position
		print("quest: the leading person stands at ", (a.node as Node3D).position.snapped(Vector3.ONE * 0.1))
		if current == uid:
			_led_uid = -1
			_post(36, {"string": waits})
	amb.led.connect(done)
	return dest


# The place a phase's event 52 sends the person at `at` to, null when none does.
func _sent_place(uid: int, at: Vector3):
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var to := _sent_to(cb)
			if not to.is_empty() and markers.has(to[0]) and markers.has(to[1]) and (markers[to[0]].position as Vector3).distance_to(at) < LED_MARKER:
				return markers[to[1]].position
	return null


# QD4r. Event 9: a person passes a named place of the paths linked to their marker (path_walk.gd). OURS (the game's server
# walks them): they set out as the phase begins and stand at each such place until the hero is as near as the phase's own
# event 51 about them asks (553247 phase 84: 4 m of the wolf), and on the way they wait for one who falls behind.
const PathWalk = preload("res://viewer/path_walk.gd")
var _path := {}      # {uid, who (their marker), a, legs, near, walks, stands, pace, t}

func _path_asked(uid: int) -> void:
	if not _path.is_empty() and is_instance_valid(_path.a.get("node")) and _path.a.get("leading", false):
		_path.a.path_i = (_path.a.path as PackedVector3Array).size()     # the phase went on before they were there: they stand
	if not _path.is_empty():
		_path.a.speed = _path.pace
	_path = {}
	if hero == null or hero.get("ambient") == null or storage == null:
		return
	var who := ""
	var names := []
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			if int(mm.get("eEventType", -1)) != 9 or not markers.has(_marker_of(cb)) or (who != "" and _marker_of(cb) != who):
				continue
			for f in mm.get("arEventFilters", []):
				for pf in f.get("pMessageFilter", []):
					if pf is Dictionary and String(pf.get("szString", "")) != "" and int(counts.get(int(cb.dwUID), 0)) < int(cb.get("nNeeded", 1)):
						who = _marker_of(cb)
						names.append(String(pf.szString))
	if names.is_empty():
		_passing_asked(uid)
		return
	var near := Rules.num("quests.path_near", 4.0)
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			if int(mm.get("eEventType", -1)) == 51 and _marker_of(cb) == who:
				for f in mm.get("arEventFilters", []):
					for pf in f.get("pMessageFilter", []):
						if pf is Dictionary and float(pf.get("flRange", 0.0)) > 0.0:
							near = float(pf.flRange)
	var st = storage
	var set_id := int(who.get_slice(":", 0))
	var id := int(who.get_slice(":", 1))
	Game.run_soon(self, func(): return PathWalk.legs(JSON.parse_string(st.record_json(set_id)), id, names),
		func(way: Array):
			if current == uid and hero != null and hero.get("ambient") != null:
				_path_begins(uid, who, way, near))


# A phase that waits for a message and has a person of its own pass triggers on the way (event 52 about an actor who is no
# player: Lorath through the crowd of Temis, 2282531 phase 83). Where they go the places linked to their marker tell, in
# their order; the triggers' events are posted as they pass, and OURS (the game's server sends it) the message where the way ends.
func _passing_asked(uid: int) -> void:
	var waits := ""
	var passes := {}      # trigger -> who is to pass it
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			var event := int(mm.get("eEventType", -1))
			for f in mm.get("arEventFilters", []):
				for pf in f.get("pMessageFilter", []):
					if not pf is Dictionary:
						continue
					if event == 36 and not (cs.get("ptLink", []) as Array).is_empty() and String(pf.get("szString", "")) != "":
						waits = String(pf.szString)
					elif event == 52 and pf.has("snoActor") and markers.has(_marker_of(cb)) and int(counts.get(int(cb.dwUID), 0)) == 0:
						passes[_marker_of(cb)] = _sno(pf.snoActor)
	if waits == "" or passes.is_empty() or _led_uid == uid:
		return
	var actor: int = passes.values()[0]
	if actor in followers_named():
		return
	# their marker: the one a callback of the phase points at, else one of theirs they stand at
	var who := ""
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mk := _marker_of(cb)
			if markers.has(mk) and int(markers[mk].get("sno", -1)) == actor:
				who = mk
	if who == "":
		return
	_led_uid = uid      # (the message waits for the walk)
	var st = storage
	Game.run_soon(self, func(): return PathWalk.places(JSON.parse_string(st.record_json(int(who.get_slice(":", 0)))), int(who.get_slice(":", 1))),
		func(ids: Array):
			if current != uid or hero == null or hero.get("ambient") == null:
				return
			var points := PackedVector3Array()
			for id in ids:
				var k := "%s:%d" % [who.get_slice(":", 0), id]
				if markers.has(k):
					points.append(markers[k].position)
			var a: Dictionary = hero.ambient.actor_at(markers[who].position, LED_MARKER) if markers.has(who) else {}
			if a.is_empty() or points.is_empty():
				print("quest: phase %d: %s does not set out, %s" % [uid, who, "nobody stands there" if a.is_empty() else "no places are linked to the marker"])
				_led_uid = -1
				_stand_in_messages(uid)
				return
			_led = a
			_path = {"uid": uid, "who": who, "a": a, "legs": [{"to": waits, "points": points, "message": true}], "near": INF, "walks": false, "stands": false,
				"pace": float(a.speed), "t": 0.0, "passes": passes}
			Townsfolk.own(a)
			print("quest: phase %d: actor %d (%s) goes by %d places, past %s" % [uid, actor, who, points.size(), ", ".join(passes.keys())])
			_path_on())


func _path_begins(uid: int, who: String, way: Array, near: float) -> void:
	var a: Dictionary = hero.ambient.actor_at(markers[who].position, LED_MARKER)
	if a.is_empty() or way.is_empty():
		print("quest: phase %d: %s goes along no path, %s" % [uid, who, "nobody stands there" if a.is_empty() else "none is linked to the marker"])
		return
	var left: Array = PathWalk.from_here(way, (a.node as Node3D).position)
	_path = {"uid": uid, "who": who, "a": a, "legs": left, "near": near, "walks": false, "stands": false, "pace": float(a.speed), "t": 0.0}
	Townsfolk.own(a)
	print("quest: phase %d: actor %d (%s) goes along %d paths, to %s" % [uid, int(a.actor), who, left.size(), ", ".join(left.map(func(l): return String(l.to)))])
	_path_on()


func _path_on() -> void:
	_path.walks = true
	_path.stands = false
	_path.a.speed = _path.pace * Rules.num("quests.path_pace", 2.0)
	hero.ambient.lead_along(_path.a, _path.legs[0].points)
	_path_clip(_path.a)


func _path_clip(a: Dictionary) -> void:
	if a.player != null:
		(a.player as AnimationPlayer).speed_scale = clampf(float(a.speed) / maxf(float(_path.pace), 0.1), 1.0, Rules.num("followers.clip_fastest", 2.2)) if a.speed > 0.0 else 1.0


const PASSED := 4.0      # ours: m from a trigger's middle at which one who is led has passed it

func _path_goes(dt: float) -> void:
	if _path.is_empty() or current != _path.uid:
		return
	var a: Dictionary = _path.a
	if hero == null or not is_instance_valid(hero) or not is_instance_valid(a.get("node")) or not markers.has(_path.who):
		_path = {}
		return
	_path.t -= dt
	if _path.t > 0.0:
		return
	_path.t = 0.25
	var at: Vector3 = (a.node as Node3D).position
	markers[_path.who].position = at
	if not indicators.is_empty():
		indicators = [at]
	for k in (_path.get("passes", {}) as Dictionary).keys():
		if markers.has(k) and Vector2(at.x - markers[k].position.x, at.y - markers[k].position.y).length() <= PASSED:
			var by: int = _path.passes[k]
			_path.passes.erase(k)
			print("quest: actor %d passes %s" % [by, k])
			_post(52, {"marker": k, "actor": by})
			if _path.is_empty() or current != _path.uid:
				return
	var off: float = at.distance_to((hero as Node3D).position)
	if not _path.walks:
		if off <= _path.near:
			_path_on()
		return
	if a.get("leading", false):
		# waits for one who falls behind
		var ahead := Rules.num("quests.path_ahead", 18.0)
		if _path.stands and off <= ahead * 0.6:
			_path.stands = false
			a.speed = _path.pace * Rules.num("quests.path_pace", 2.0)
			hero.ambient._play(a, "walk")
			_path_clip(a)
		elif not _path.stands and off > ahead:
			_path.stands = true
			a.speed = 0.0
			hero.ambient._play(a, "idle")
			_path_clip(a)
		return
	var there: Dictionary = _path.legs.pop_front()
	_path.walks = false
	a.speed = _path.pace
	_path_clip(a)
	print("quest: %s stands at \"%s\", %s" % [_path.who, there.to, at.snapped(Vector3.ONE * 0.1)])
	var who: String = _path.who
	if _path.legs.is_empty():
		_path = {}
	if there.get("message", false):
		_led_uid = -1
		_post(36, {"string": String(there.to)})
	else:
		_post(9, {"marker": who, "string": String(there.to)})


# the quest mark follows a leading person, and one the phase sends somewhere ("follow Donan", 577819, phase 118): it stood
# where he had set out from till he was there
var _walk_marks := {}      # the walker's marker -> where the mark over him was last put
func _follow_led() -> void:
	for who in _walkers:
		var a: Dictionary = _walkers[who]
		if not is_instance_valid(a.get("node")) or not markers.has(who):
			continue
		var i := indicators.find(_walk_marks.get(who, markers[who].position))
		if i < 0:      # (the marks were set anew meanwhile)
			i = indicators.find(markers[who].position)
		if i >= 0:
			indicators[i] = (a.node as Node3D).position
			_walk_marks[who] = indicators[i]
	if _led_uid == current and current >= 0 and not _led.is_empty() and is_instance_valid(_led.node) and not indicators.is_empty():
		indicators = [(_led.node as Node3D).position]


# A phase in a dungeon that waits for a level area of the world outside ("follow Lilith along the Shore of Sorrows", 486212,
# phase 96), after a phase in which he opened a door here: the way there leads through that door, not back to where he
# came in. OURS (no tile holds a portal there, the game's server puts it down): the prologue takes him out at it.
var way_ahead := Vector3.INF

func _door_out() -> void:
	way_ahead = Vector3.INF
	if outer_world <= 0 or outer_world == world or target != Vector3.INF or last_target == Vector3.INF or hero == null:
		return
	var waits := false
	for cs in phases[current].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) == 50 and _sno(cb.get("snoWorld")) == outer_world:
				waits = true
	var amb = hero.get("ambient")
	if not waits or amb == null or not is_instance_valid(amb):
		return
	for a in amb.actors:
		if a.get("door", false) and is_instance_valid(a.get("node")) and (a.node as Node3D).position.distance_to(last_target) <= 1.0:
			var door: Vector3 = (a.node as Node3D).position
			way_ahead = door
			# a few steps past it, where one can walk there
			var on := Vector2(door.x - hero.position.x, door.y - hero.position.y).normalized() * DOOR_PAST
			var past = storage.nav_floor(door + Vector3(on.x, on.y, 0), 2)
			if past != null and not storage.nav_path(hero.position, past).is_empty():
				way_ahead = past
			target = way_ahead
			target_world = world
			print("quest: phase %d leads out through the door at %s, to world %d: %s (OURS)" % [current, door.snapped(Vector3.ONE * 0.1), outer_world, way_ahead.snapped(Vector3.ONE * 0.1)])
			return
const DOOR_PAST := 4.0


# QD4g. Events 14 (the phase has lasted flTime seconds) and 66 (flTime seconds are left of its countdown, 0: it is over).
# The time stands while a talk or a film goes on.
var _phase_time := 0.0

func _time_told() -> bool:
	for cs in phases[current].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var type := int(cb.get("tScriptMessageMap", {}).get("eEventType", -1))
			if type == 13:      # each flTimeInterval seconds of the phase (as the small quests have it)
				for f in cb.tScriptMessageMap.get("arEventFilters", []):
					for pf in f.get("pMessageFilter", []):
						if pf is Dictionary and pf.has("flTimeInterval"):
							var n := int(_phase_time / maxf(float(pf.flTimeInterval), 0.1))
							var had := int(counts.get(int(cb.dwUID), 0))
							if n > had and had < int(cb.get("nNeeded", 1)):
								counts[int(cb.dwUID)] = n
								if n >= int(cb.get("nNeeded", 1)):
									_post(-1, {})
									return true
				continue
			if (type != 14 and type != 66) or int(counts.get(int(cb.dwUID), 0)) > 0:
				continue
			for f in cb.tScriptMessageMap.get("arEventFilters", []):
				for pf in f.get("pMessageFilter", []):
					if pf is Dictionary and pf.has("flTime") and _phase_time >= (float(pf.flTime) if type == 14 else countdown() - float(pf.flTime)):
						counts[int(cb.dwUID)] = 1
						print("quest: phase %d: %s" % [current, "%.0f s have passed" % float(pf.flTime) if type == 14 else "%.0f s of its countdown are left" % float(pf.flTime)])
						_post(-1, {})
						return true
	return false


# Whether the phase goes on by a countdown that still runs (the bot waits for it).
func counting_down() -> bool:
	return current >= 0 and (phases[current].get("arCallbackSets", []) as Array).any(func(cs):
		return not (cs.get("ptLink", []) as Array).is_empty() and (cs.get("arCallbacks", []) as Array).any(func(cb):
			return int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) == 66 and int(counts.get(int(cb.dwUID), 0)) == 0))


## Seconds the phase's countdown lasts. No field with its length was found: OURS, the rule, or the longest time the
## phase names if that is longer.
func countdown() -> float:
	var length: float = Rules.num("quests.timed_phase_seconds", 30.0)
	for cs in phases[current].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) == 66:
				for f in cb.tScriptMessageMap.get("arEventFilters", []):
					for pf in f.get("pMessageFilter", []):
						if pf is Dictionary:
							length = maxf(length, float(pf.get("flTime", 0.0)))
	return length


# QD4f. Event 52 (a place reached) says who by its first filter and where by its second: the player, an actor, or the
# person of a marker ("follow Meshif to the shelter", 574671 phase 452, callback 486: 580270:30 at 580270:139). The marker
# of that person, or "".
func _sent_to(cb: Dictionary) -> Array:
	var mm: Dictionary = cb.get("tScriptMessageMap", {})
	if int(mm.get("eEventType", -1)) != 52:
		return []
	var keys := []
	for f in mm.get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			if pf is Dictionary and pf.has("tMarkerHandle") and int(pf.get("eParamType", 0)) == 34:
				keys.append(_key(pf.tMarkerHandle))
	return keys if keys.size() == 2 and keys[0] != keys[1] else []


# OURS (the game's server walks them): each such person sets out as the phase begins. The event is posted when they are
# there; where no way leads there, or nobody stands at the marker, when the hero is (_process).
var _walkers := {}      # the person's marker -> the actor on their way
var _unsent := 0.0      # seconds till those who did not stand there yet are looked for again (0: nobody is missing)
func _send(uid: int, again := false) -> void:
	if not again:
		_walkers = {}
		_walk_marks = {}
	_unsent = 0.0
	if hero == null or hero.get("ambient") == null:
		return
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var to := _sent_to(cb)
			if to.is_empty():
				to = _ally_sent_to(cb)
			if to.is_empty() or _walkers.has(to[0]) or not markers.has(to[0]) or not markers.has(to[1]) \
					or (again and int(counts.get(int(cb.dwUID), 0)) > 0):
				continue
			var who: String = to[0]
			var place: String = to[1]
			var a: Dictionary = hero.ambient.actor_at(markers[who].position, LED_MARKER)
			var dest: Vector3 = markers[place].position
			if a.is_empty():      # (after a saved game is loaded the people come later than the phase)
				_unsent = 1.0
				if again:
					continue
			if a.is_empty() or not hero.ambient.lead(a, dest):
				print("quest: phase %d: %s does not walk to %s, %s" % [uid, who, place, "nobody stands there" if a.is_empty() else "no way"])
				continue
			_walkers[who] = a
			_sent_ones[who] = a
			a["sent_from"] = who
			_sent_places[who] = place
			Townsfolk.own(a)
			print("quest: phase %d: actor %d (%s) walks to %s at %s" % [uid, int(a.actor), who, place, dest.snapped(Vector3.ONE * 0.1)])
			var there := func(led: Dictionary) -> void:
				if not is_same(led, a) or not is_instance_valid(a.node):
					return
				markers[who].position = (a.node as Node3D).position
				_one_only(who, a, place)
				if is_same(_walkers.get(who), a):
					_walkers.erase(who)
				print("quest: %s stands at %s" % [who, (a.node as Node3D).position.snapped(Vector3.ONE * 0.1)])
				if current == uid:
					_post(52, {"marker": place, "who": who})
				if current == uid:
					_post(WALK_ENDED, {"marker": who})
			hero.ambient.led.connect(there, CONNECT_REFERENCE_COUNTED)


# The files may have the same person stand at the place already, in that place's own stance (577564:62, 64 and 68 at the
# sandstorm's three shelters). OURS: that one is then the person, and who walked there goes.
func _one_only(who: String, walker: Dictionary, place: String) -> bool:
	var at: Vector3 = markers[place].position
	for b in hero.ambient.actors:
		if is_same(b, walker) or int(b.get("actor", -1)) != int(walker.actor) or not is_instance_valid(b.node) or not (b.node as Node3D).visible:
			continue
		if is_at(markers[place], (b.node as Node3D).position):
			markers[who].position = (b.node as Node3D).position
			if is_instance_valid(walker.node):
				(walker.node as Node3D).visible = false
				walker.leading = false
			return true
	return false


func _marker_of(cb: Dictionary) -> String:
	var to := _sent_to(cb)
	if not to.is_empty():
		return to[1]
	for f in cb.get("tScriptMessageMap", {}).get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			if pf is Dictionary and pf.has("tMarkerHandle"):
				return _key(pf.tMarkerHandle)
	# G9: an interaction (eEventType 32) with an actor names the actor alone
	# (ScriptEventParamActor.snoActor, no tMarkerHandle: quest 449860, callback 122). Ours: its
	# place is the marker that places that actor
	# A talk (10, 11) that names the actor alone goes by the one put down for it (_want_monsters).
	var ty0 := int(cb.get("tScriptMessageMap", {}).get("eEventType", -1))
	if ty0 in TALKS and markers.has("own:%d" % _actor_of(cb)):
		return "own:%d" % _actor_of(cb)
	if ty0 in USES:
		var a := _actor_of(cb)
		if a > 0:
			for k in markers:
				if int(markers[k].get("sno", -1)) == a:
					return k
	var t := _reached_actor(cb)
	if t > 0:
		for k in markers:
			if int(markers[k].get("sno", -1)) == t:
				return k
	# a place told by an actor group: the nearest marker of the layers that is of it
	if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in PLACES_BY_GROUP:
		var best := ""
		for g in _place_groups(cb):
			for k in _group_marks.get(g, []):
				if markers.has(k) and (best == "" or hero != null and hero.position.distance_squared_to(markers[k].position) < hero.position.distance_squared_to(markers[best].position)):
					best = k
		return best
	return ""


# A kill (event 0) of a named actor that the layers place: the marker nearest to the hero where one still stands, "" for
# none (the five growths in the Necropolis' middle hall, quest 549310, phase 77: 20 to 80 m from where the phase begins).
func _foe_mark(cb: Dictionary) -> String:
	if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) != 0 or hero == null or int(counts.get(int(cb.dwUID), 0)) >= int(cb.get("nNeeded", 1)):
		return ""
	var actor := _actor_of(cb)
	if actor <= 0:
		return ""
	var amb = hero.get("ambient")
	var fallen := []
	if amb != null and is_instance_valid(amb):
		for a in amb.actors:
			if int(a.get("actor", -1)) == actor and a.get("dead", false) and is_instance_valid(a.get("node")):
				fallen.append(a.get("marker_at", (a.node as Node3D).position))
	fallen.append_array(_foes_gone.get(actor, []))
	var best := ""
	for k in markers:
		if int(markers[k].get("sno", -1)) != actor or String(k).begins_with("own:"):
			continue
		var p: Vector3 = markers[k].position
		if fallen.any(func(f): return (f as Vector3).distance_to(p) < FOE_STRAYS):
			continue
		if best == "" or hero.position.distance_squared_to(p) < hero.position.distance_squared_to(markers[best].position):
			best = k
	return best


# The same for one no layer places, put down as the phase began (foe_stands): to be killed (0) or beaten (8). The hero may be
# far off then: Taisa was at Elias's chamber 60 m ahead of him (567862 phase 28), and nothing said where to go.
func _own_foe_mark(cb: Dictionary) -> String:
	if not (int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in [0, LIFE_WITHIN]) or hero == null or _of_player(cb):
		return ""
	var actor := _actor_of(cb)
	var key := "own:%d" % actor
	var amb = hero.get("ambient")
	if actor <= 0 or not markers.has(key) or amb == null or not is_instance_valid(amb):
		return ""
	return key if amb.actors.any(func(a): return int(a.get("actor", -1)) == actor and not a.get("dead", false)) else ""


# A foe that shuts a way has fallen: told before its kill is counted, so that the next phase knows.
func _foe_marker_fell(actor: int, at: Vector3) -> void:
	if storage == null or not storage.has_method("foe_watched"):
		return
	for k in markers:
		if int(markers[k].get("sno", -1)) != actor or (markers[k].position as Vector3).distance_to(at) >= FOE_STRAYS:
			continue
		var ms := int(String(k).get_slice(":", 0))
		var id := int(String(k).get_slice(":", 1))
		if ms > 0 and storage.foe_watched(ms, id):
			print("quest: foe %s has fallen, what stood by it goes" % k)
			foe_fell.emit(ms, id)
			_tell_counted.call_deferred(current)


# HYPOTHESIS: a thing the phase waits to be used (32) and that breaks is used by being broken: the gate of 479411 phase 91 (479424:1282),
# behind which the next place lies. Left unused, it stayed the goal after it was gone.
func _broken_used(actor: int, at: Vector3) -> void:
	if not _waits_for(32) or hero == null or hero.get("combat") == null or not (hero.combat.monster(actor).get("attacks", []) as Array).is_empty():
		return      # (the gate is of the monsters' family 412091, "Global_Structure", and has no attack)
	for cs in phases[current].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var k := _marker_of(cb)
			if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) == 32 and int(counts.get(int(cb.dwUID), 0)) == 0 and markers.has(k) \
					and int(markers[k].get("sno", -1)) == actor and (markers[k].position as Vector3).distance_to(at) < FOE_STRAYS:
				print("quest: %s is broken, taken as used" % k)
				_post(32, {"marker": k, "actor": actor})
				return


# The same for one a spawner put out, once no other of that spawner stands.
func _spawner_fell(a: Dictionary) -> void:
	if not a.has("spawn_marker") or storage == null or not storage.has_method("foe_watched"):
		return
	var ms := int(a.spawn_marker[0])
	var id := int(a.spawn_marker[1])
	if ms <= 0 or not storage.foe_watched(ms, id) or hero.ambient.actors.any(func(o):
			return not is_same(o, a) and o.get("spawn_marker") == a.spawn_marker and not o.get("dead", false) and is_instance_valid(o.get("node"))):
		return
	print("quest: the foe of spawner %d:%d has fallen, what stood by it goes" % [ms, id])
	foe_fell.emit(ms, id)
	_tell_counted.call_deferred(current)


# Event 5, HYPOTHESIS: a foe has come out of a spawner (its first filter names who, an actor or a group, the second out of
# which: the spawner's marker, its actor, its group; phase 39 of 449617 waits for one so, the next for that foe's death).
# OURS: one that leads on and names the actor comes once the rest of its set is had and the hero is near the spawner.
# The game's server lets it out by the trigger linked to the spawner. True when the event was told.
const COMES_OUT := 5
var _comes_asked := {}
func _comes_out(uid: int) -> bool:
	var amb = hero.get("ambient")
	if amb == null or not is_instance_valid(amb) or _monster_pending:
		return false
	for cs in phases[uid].get("arCallbackSets", []):
		if (cs.get("ptLink", []) as Array).is_empty():
			continue
		for cb in cs.get("arCallbacks", []):
			if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) != COMES_OUT or int(counts.get(int(cb.dwUID), 0)) >= int(cb.get("nNeeded", 1)):
				continue
			var actor := _actor_of(cb)
			var mk := _marker_of(cb)
			if actor <= 0 or mk != "" and (not markers.has(mk) or hero.position.distance_to(markers[mk].position) >= FOE_NEAR) \
					or (cs.arCallbacks as Array).any(func(c): return not is_same(c, cb) and int(counts.get(int(c.dwUID), 0)) < int(c.get("nNeeded", 1))):
				continue
			if amb.actors.any(func(a): return int(a.get("actor", -1)) == actor and not a.get("dead", false) and not a.get("held", false) and is_instance_valid(a.get("node"))):
				print("quest: actor %d has come out" % actor)
				_post(COMES_OUT, {"actor": actor, "marker": mk})
				return true
			var key := "%d:%d" % [uid, int(cb.dwUID)]
			if not _comes_asked.has(key):
				_comes_asked[key] = true
				_monster_pending = true
				var at: Vector3 = markers[mk].position if mk != "" else last_target if last_target != Vector3.INF else hero.position
				print("quest: phase %d waits for actor %d to come out at %s" % [uid, actor, at.snapped(Vector3.ONE * 0.1)])
				monster_wanted.emit(actor, at, 1)
	return false


# Four times a second while a phase waits for foes the layers place.
func _look_foes_ahead(uid: int) -> void:
	var near := false
	var amb = hero.get("ambient")
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mark := _foe_mark(cb)
			if mark == "" or hero.position.distance_to(markers[mark].position) >= FOE_NEAR or amb == null or not is_instance_valid(amb):
				continue
			var actor := _actor_of(cb)
			near = near or not amb.actors.any(func(a): return int(a.get("actor", -1)) == actor and not a.get("dead", false))
	_foes_missed = _foes_missed + 0.25 if near else 0.0
	if _foes_missed >= FOE_WAIT:
		_foes_ahead = false
		_want_monsters(uid)


const FOE_NEAR := 15.0       # m, OURS: so near a foe's marker he would be seen
const FOE_WAIT := 5.0        # s, OURS: for so long, before he is taken as not there
var _foes_ahead := false
var _foes_missed := 0.0
const FOE_STRAYS := 1.0      # m, OURS: a fallen one this near a marker is that marker's
var _foes_gone := {}         # actor -> places where one fell in this world, for bodies that are gone since


# The events whose place may be told by an actor group: the hero comes to it (52, 60), uses it (32, 78), its mark (84).
const PLACES_BY_GROUP := [11, 52, 60, 32, 78, 83, 84, 53]
var _group_marks := {}      # "0x..." -> the markers ("set:id") that are of it
var _group_foes := {}       # "0x..." -> the markers of those of it that can fall and of the spawners that put them out
const FALLS := [0, 2, 45, 46]
const NEAR_ONE := 51        # the hero comes near one of the group (577936 phase 138: the druids' ghosts)
var _group_sets := {}       # the sets looked through for a group: "group:set"

# The groups a callback names beside the player.
func _place_groups(cb: Dictionary) -> Array:
	var out := []
	for f in cb.get("tScriptMessageMap", {}).get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			if pf is Dictionary and pf.get("gbidActorGroup") != null:
				out.append(pf.gbidActorGroup)
	return out


# The markers of the groups that tell this phase's places are looked for in the layers read, on the worker; then the
# phase's goal is set anew.
func _look_for_groups(uid: int) -> void:
	var want := []
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in PLACES_BY_GROUP + FALLS + [NEAR_ONE]:
				want.append_array(_place_groups(cb))
	if want.is_empty():
		_want_things(uid)
		return
	var sets := {}
	for k in markers:
		var s := int(String(k).get_slice(":", 0))
		if s > 0 and not want.all(func(g): return _group_sets.has("%s:%d" % [g, s])):
			sets[s] = true
	if sets.is_empty():
		_want_things(uid)
		return
	var st = storage
	Game.run_soon(self, func():
		var out := {}
		var foes := {}
		for s in sets:
			var text: String = st.record_json(s)
			if not want.any(func(g): return text.contains(String(g).get_slice("@", 0))):
				continue
			var rec = JSON.parse_string(text)
			for mk in (rec.get("tMarkerSet", []) if rec is Dictionary else []):
				for b in mk.get("ptBase", []):
					for d in (b.get("ptServerData", []) if b is Dictionary and b.get("ptServerData") is Array else []):
						for g in (d.get("arActorGroups", []) if d is Dictionary else []):
							if g in want:
								if not out.has(g):
									out[g] = []
								(out[g] as Array).append("%d:%d" % [s, int(mk.get("nID", -1))])
					var put_out := {}
					_groups_put_out(b.get("ptActorGizmoData") if b is Dictionary else null, put_out, int(s))
					for g in put_out:
						if g in want:
							foes.get_or_add(g, []).append("%d:%d" % [s, int(mk.get("nID", -1))])
		return [out, foes],
		func(both):
			var out: Dictionary = both[0]
			for g in want:
				for s in sets:
					_group_sets["%s:%d" % [g, s]] = true
				for k in out.get(g, []):
					if not (k in _group_marks.get(g, [])):
						_group_marks[g] = _group_marks.get(g, []) + [k]
				for k in out.get(g, []) + both[1].get(g, []):
					if not (k in _group_foes.get(g, [])):
						_group_foes[g] = _group_foes.get(g, []) + [k]
			print("quest: phase %d: places by group %s" % [uid, str(out)])
			if current == uid:
				_find_target(uid, _led_now)
				_want_things(uid))


# The groups a marker's spawner puts out (SpawnerGizmoData.arActorGroups).
static func _groups_put_out(x, into: Dictionary, ms := 0) -> void:
	if x is Dictionary:
		for g in (x.get("arActorGroups") if x.get("arActorGroups") is Array else []):
			into[g] = true
		for g in (x.get("arPrefabScopedActorGroups") if x.get("arPrefabScopedActorGroups") is Array else []):
			into[g] = true
			into["%s@%d" % [g, ms]] = true
		for v in x.values():
			_groups_put_out(v, into, ms)
	elif x is Array:
		for v in x:
			_groups_put_out(v, into, ms)


# Where those of an actor group whose fall the phase waits for stand or come out, the nearest to the hero; Vector3.INF: not
# known. Also where he is to come near one of a group and the map shows it (51). Phase 40 of quest 1478609 names the knights of "(CSD_Naha_Teganze_BurntKnightHideout)" by their group alone.
func _group_place(uid: int) -> Vector3:
	var best := Vector3.INF
	var from: Vector3 = hero.position if hero != null else Vector3.ZERO
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var type := int(cb.get("tScriptMessageMap", {}).get("eEventType", -1))
			if not (type in FALLS or type == NEAR_ONE and int(cb.get("eIndicatorType", -1)) in [INDICATOR_AT_REGION, INDICATOR_AT_MARKER]) or int(counts.get(int(cb.dwUID), 0)) >= int(cb.get("nNeeded", 1)) or not allowed(cb):
				continue
			for g in _place_groups(cb):
				for k in _group_foes.get(g, []):
					if markers.has(k) and (best == Vector3.INF or from.distance_squared_to(markers[k].position) < from.distance_squared_to(best)):
						best = markers[k].position
	return best


# Where the one stands whom a talk names by his actor alone, when a layer has him: the abbot's journal in his library
# (447920, phase 309: 462038 of 831538), or whom the hero is to come near (598875, phase 57: the box in the snakes' den). The nearest to the hero; one who follows him needs no place.
func _talker_place(uid: int) -> Vector3:
	var best := Vector3.INF
	var from: Vector3 = hero.position if hero != null else Vector3.ZERO
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var actor := _actor_of(cb)
			if not (int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in TALKS + [51]) or actor <= 0 or _marker_of(cb) != "" or not allowed(cb) or actor in followers_named():
				continue
			for k in markers:
				if int(markers[k].get("sno", -1)) == actor and (best == Vector3.INF or from.distance_squared_to(markers[k].position) < from.distance_squared_to(best)):
					best = markers[k].position
	return best


# A phase of a world of tiles that waits for a level area none of its tiles has a volume of (_at_unplaced_area) and says no
# place. OURS: it is where the phases after it lead, else the room the world ends in ("..._Boss").
var tile_end := Vector3.INF      # the middle of that room (world_gates.gd end_room)

func _unplaced_area_place(uid: int) -> Vector3:
	# (all that leads on lies in another world: the area is one of that world. Quest 1478607, phase 180: from the cellar out to
	# the plateau, area 1724479, and there into world 1897953)
	if not (tile_areas is Array) or _goes_on_in(uid) > 0:
		return Vector3.INF
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) != 50 or _sno(cb.get("snoWorld")) > 0 and _sno(cb.get("snoWorld")) != world:
				continue
			for f in cb.tScriptMessageMap.get("arEventFilters", []):
				for pf in f.get("pMessageFilter", []):
					var area: int = _sno(pf.get("snoLevelArea")) if pf is Dictionary else -1
					if area > 0 and not (area in areas_now) and not (area in tile_areas) and not area_spots.has(area):
						var ahead := _place_ahead(uid)
						return ahead if ahead != Vector3.INF else tile_end
	return Vector3.INF


# A use (USES) of a thing that no layer read places. By its group: the spawners that put the group out are asked for (the
# corpse with the key, quest 447920, phase 419). By its actor, a thing that is carried (its name says so; in the game the
# corpse drops it): it lies where the phase before led. OURS. Once a phase.
func _want_things(uid: int) -> void:
	var want := []
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var type := int(cb.get("tScriptMessageMap", {}).get("eEventType", -1))
			if not (type in USES or type in [11, 52, 60]) or int(counts.get(int(cb.dwUID), 0)) > 0 or _marker_of(cb) != "":
				continue
			if not (type in USES) and ((cs.get("ptLink", []) as Array).is_empty() or not _placed_for(uid).is_empty()):
				continue
			for g in _place_groups(cb):
				if not _monsters_asked.has("%d:%s" % [uid, g]):
					_monsters_asked["%d:%s" % [uid, g]] = true
					want.append(g)
			var actor := _actor_of(cb)
			var name := String(storage.sno_info(actor).get("name", "")) if actor > 0 else ""
			if type in USES and last_target != Vector3.INF and (name.begins_with("Carryable_") or _of_small_quest(actor, uid)):
				markers["own:%d" % actor] = {"position": last_target, "name": name, "sno": actor}
				print("quest: phase %d waits for the use of %s, which no layer places: it lies at %s (OURS)" % [uid, name, last_target.snapped(Vector3.ONE * 0.1)])
				thing_wanted.emit(actor, last_target)
				_find_target(uid, _led_now)
	if not want.is_empty():
		_monster_pending = true
		print("quest: phase %d has to do with the groups %s, which nothing of stands" % [uid, str(want)])
		groups_wanted.emit(want, false)


signal thing_wanted(actor: int, at: Vector3)     # it is to be seen there


## The actors whose fall the phases right after `uid` wait for, and its own: what is to be read before they are called. So many
## phases on as QuestDefinition.nPhasePreloadDepth says (4 quests: 2 or 3); OURS: one where it says nothing.
func foes_ahead(uid: int) -> Array:
	var out := []
	var todo := [uid]
	var last := [uid]
	for i in maxi(1, int(quest.get("nPhasePreloadDepth", 0))):
		var next := []
		for u in last:
			for cs in phases.get(u, {}).get("arCallbackSets", []):
				for l in cs.get("ptLink", []):
					var to := int(l.get("dwDestinationPhaseUID", -1))
					if not (to in todo):
						todo.append(to)
						next.append(to)
		last = next
	for u in todo:
		for cs in phases.get(u, {}).get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) == 0 and _actor_of(cb) > 0 and not (_actor_of(cb) in out):
					out.append(_actor_of(cb))
	return out


# Whether a used thing without a marker is what a small quest leaves behind: the phase comes after one that waited for that
# quest's end (event 41; 2498640, the seal of Tal Rasha's wing: 2496742 lists it, and no field read tells where). OURS: it
# lies where the phase before led, like what is carried.
func _of_small_quest(actor: int, uid: int) -> bool:
	if actor <= 0 or markers.values().any(func(m): return int(m.get("sno", -1)) == actor):
		return false
	for u in phases:
		for cs in phases[u].get("arCallbackSets", []):
			if (cs.get("ptLink", []) as Array).any(func(l): return int(l.get("dwDestinationPhaseUID", -1)) == uid) \
					and (cs.get("arCallbacks", []) as Array).any(func(cb): return int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) == 41):
				return true
	return false


## Things put out by spawners: where they are, with their groups, as if a layer had placed them.
func things_placed(made: Array) -> void:
	for i in made.size():
		var a: Dictionary = made[i]
		var key := "own:%d:%d" % [Time.get_ticks_usec(), i]
		var mine := false
		for g in a.get("groups", []):
			if phases.has(current) and phases[current].get("arCallbackSets", []).any(func(cs): return cs.get("arCallbacks", []).any(func(cb):
					return int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in PLACES_BY_GROUP and g in _place_groups(cb))):
				_group_marks[g] = _group_marks.get(g, []) + [key]
				mine = true
		if mine:
			markers[key] = {"position": a.position, "name": String(storage.sno_info(int(a.actor)).get("name", "")), "sno": int(a.actor)}
	if phases.has(current):
		_find_target(current, _led_now)


# "X comes to Y" (52, 60) whose Y is an actor, not a marker: DRLG_Generic_Boss_Trigger_Sphere_20m, DSH_Generic_Holdout_Trigger.
func _reached_actor(cb: Dictionary) -> int:
	var fs: Array = cb.get("tScriptMessageMap", {}).get("arEventFilters", [])
	if not (int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in [52, 60]) or fs.size() < 2:
		return -1
	for pf in fs[1].get("pMessageFilter", []):
		if pf is Dictionary and pf.has("snoActor"):
			return _sno(pf.snoActor)
	return -1


# Such a trigger that no layer read places (the game's server puts it down with the holdout or the boss). OURS: it lies
# where the phases after this one lead, the nearest of them that name a marker of the world, else where the one before led.
func _place_triggers(uid: int) -> void:
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var t := _reached_actor(cb)
			if t <= 0 or _marker_of(cb) != "":
				continue
			var at := _place_ahead(uid)
			if at == Vector3.INF:
				at = target if target != Vector3.INF else last_target
			if at == Vector3.INF:
				continue
			var name := String(storage.sno_info(t).get("name", ""))
			markers["own:%d" % t] = {"position": at, "name": name, "sno": t}
			print("quest: phase %d waits at %s, which no layer places: put down at %s (OURS)" % [uid, name, at.snapped(Vector3.ONE * 0.1)])


## A foe a phase waits for that no layer places (_want_monsters) stands now at `at`: that is the goal's place, for the marks
## and the minimap (else there was none once the hero had to come back to it).
func foe_stands(actor: int, at: Vector3) -> void:
	markers["own:%d" % actor] = {"position": at, "name": String(storage.sno_info(actor).get("name", "")), "sno": actor}
	_stand_placed.call_deferred()      # (once the prologue has told who of them keeps the peace)
	_talks_ahead.call_deferred(current)
	if phases.has(current):
		_find_target(current, _led_now)


## Whether the phase waits for the use of what stands on this marker.
func waits_for_use(mk: String) -> bool:
	return phases.has(current) and phases[current].get("arCallbackSets", []).any(func(cs): return cs.get("arCallbacks", []).any(func(cb):
		return int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in USES and int(counts.get(int(cb.dwUID), 0)) == 0 and _marker_of(cb) == mk))


## The hero was put elsewhere at once (a portal within the world): the goal's way is another.
func moved() -> void:
	_step_from = Vector3.INF
	if phases.has(current):
		_find_target(current, _led_now)


func _place_ahead(uid: int) -> Vector3:
	var seen := [uid]
	var i := 0
	while i < seen.size():
		for cs in phases[seen[i]].get("arCallbackSets", []):
			if i > 0:
				for cb in cs.get("arCallbacks", []):
					var k := _marker_of(cb)
					if k != "" and markers.has(k):
						return markers[k].position
			for l in cs.get("ptLink", []):
				var to := int(l.dwDestinationPhaseUID)
				if phases.has(to) and not (to in seen):
					seen.append(to)
		i += 1
	return Vector3.INF


# Whether one at `at` has come to the marker `m`: within its trigger, or REACH m of one that is none.
func is_at(m: Dictionary, at: Vector3) -> bool:
	return TriggerShape.holds(m, at, REACH)


# How far from its middle one has surely come to it.
func reach_of(m: Dictionary) -> float:
	return TriggerShape.least(m, REACH)


func _actor_of(cb: Dictionary) -> int:
	for f in cb.get("tScriptMessageMap", {}).get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			if pf is Dictionary and pf.has("snoActor"):
				return _sno(pf.snoActor)
	return -1


func _on_arrived() -> void:
	if current < 0:
		return
	if opening:
		opening = false
		if not auto:
			hero.controlled = true
			print("quest: the opening walk is over; control given")
	_stand_in_messages(current)


# Ours: a message comes after what the player himself is shown to do in the phase (eIndicatorType 2: a talk, an
# item taken or bought, an interaction): "HasKey" (quest 449860, phase 105) not before the key is his. One such thing
# is enough: phase 39 of quest 669615 shows five talks, one for each sin he may burn (HYPOTHESIS: he picks one).
const OWN_DOINGS := [11, 18, 23, 32, 78]
var _message_waits := false

func _own_doing(uid: int) -> bool:
	var any := false
	var places := []      # shown places of this world to be reached: 1 for each had, else 0
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			if int(cb.get("eIndicatorType", -1)) == INDICATOR_AT_MARKER and int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in OWN_DOINGS and not _by_another(cb):
				if int(counts.get(int(cb.dwUID), 0)) > 0:
					return true
				# a talk with one of a group nobody of is there: he comes with the server's script (the wolf to be followed,
				# quest 577793, phase 191), it is not to be waited for
				if int(cb.tScriptMessageMap.eEventType) == 11 and not _place_groups(cb).is_empty() and _marker_of(cb) == "" \
						and _place_groups(cb).all(func(g): return group_living(g).is_empty()):
					continue
				any = true
			elif int(cb.get("eIndicatorType", -1)) in [INDICATOR_AT_REGION, INDICATOR_AT_MARKER] and int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in [52, 60] \
					and markers.has(_marker_of(cb)) and allowed(cb):
				places.append(mini(1, int(counts.get(int(cb.dwUID), 0))))
	# Where nothing else is shown than a place to come to, the message is told there: "talk to Donan in the cathedral"
	# (577813, phase 8) passed 1.1 km away. 37 phases of 30 quests are so, and 22 more with the place's region shown (1573729,
	# phase 174: the lacuni's queen began to fight while he was 120 m off).
	return not any and (places.is_empty() or 1 in places)


# A callback may be shown in place of another one (unk_9c1ea4f: the other's dwUID). Of the 3750 quests' phases some 190
# show so what the player does (reaches, uses, talks to) before a message: "DoorInvest" (523697, phase 175) is sent
# when he has come to the gate. The message is stood in for once as many such signs as it needs have been had. One whose
# place or person is not in the world is not waited for.
# (45, 46: a group fallen or gone. "Moved", 767300 phase 5, is told of Lorath once the snakes round him are dead.)
const SIGNS := [0, 11, 18, 23, 32, 45, 46, 52, 78]
const GROUP_SIGNS := [45, 46]
func _sign_waits(uid: int, message: Dictionary) -> bool:
	var had := 0
	var can := 0
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			if int(cb.get("unk_9c1ea4f", 0)) != int(message.dwUID) or not (int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in SIGNS) or not allowed(cb):
				continue
			if int(counts.get(int(cb.dwUID), 0)) > 0:
				had += 1
				can += 1
				continue
			var mk := _marker_of(cb)
			var actor := _actor_of(cb)
			if int(cb.tScriptMessageMap.eEventType) in GROUP_SIGNS:
				can += 1
			# the fall of one no layer places, who is called for the phase (_want_monsters): waited for while he is on his way or
			# lives (the corpse trainer 2548751 of 2401330, phase 178: the message of his end came at once, and nobody fought him)
			elif int(cb.tScriptMessageMap.eEventType) == 0 and mk == "" and actor > 0 and _monsters_asked.has("%d:%d" % [uid, actor]):
				if _monster_pending or not _living(cb).is_empty():
					can += 1
			elif mk != "" and markers.has(mk) or mk == "" and actor > 0 and markers.values().any(func(m): return int(m.get("sno", -1)) == actor):
				can += 1
	return had < mini(int(message.get("nNeeded", 1)), can)


## The one message that leads on from a phase whose small quest `id` is done in a set that leads nowhere: "Horadrim_After_Ashava"
## (1120730 phase 468). "" where that end leads on itself, where there are more messages (its other ends: the holdout of 486212,
## phase 241), or where any other thing is left to be done. OURS: that the message comes then; the server's script sends it.
static func after_small(sets: Array, id: int) -> String:
	var its := false
	var word := ""
	for cs in sets:
		var leads: bool = not (cs.get("ptLink", []) as Array).is_empty()
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			var type := int(mm.get("eEventType", -1))
			var filters := []
			for f in mm.get("arEventFilters", []):
				filters.append_array(f.get("pMessageFilter", []))
			if type == 41:
				if leads:
					return ""
				its = its or filters.any(func(pf): return pf is Dictionary and _sno(pf.get("snoQuest")) == id)
			elif leads:
				if type != 36 or word != "":
					return ""
				for pf in filters:
					if pf is Dictionary and String(pf.get("szString", "")) != "":
						word = String(pf.szString)
	return word if its else ""


## The small quests phase `uid` waits for (event 41).
func smalls_of(uid: int) -> Array:
	var out := []
	for cs in phases.get(uid, {}).get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			if int(mm.get("eEventType", -1)) == 41:
				for f in mm.get("arEventFilters", []):
					for pf in f.get("pMessageFilter", []):
						if pf is Dictionary and _sno(pf.get("snoQuest")) > 0 and not (_sno(pf.snoQuest) in out):
							out.append(_sno(pf.snoQuest))
	return out


const COUNTS_DOWN := 16      # QuestPhase.dwFlags (docs/11 QD4g)
## A small quest beside this one begins the countdown that leads to its end. HYPOTHESIS: a message that leads this one on to a
## countdown too is told then: both are the one flight ("CaveEscapeStarted", 1573729 phase 168 -> 244, and phase 12 of 1515999).
func small_counts_down(id: int) -> void:
	var sets: Array = phases.get(current, {}).get("arCallbackSets", [])
	var word := after_small(sets, id)
	if word == "":
		return
	for cs in sets:
		for l in cs.get("ptLink", []):
			if (cs.get("arCallbacks", []) as Array).any(func(cb): return str(cb).contains(word)) \
					and int(phases.get(int(l.get("dwDestinationPhaseUID", -1)), {}).get("dwFlags", 0)) & COUNTS_DOWN:
				print("quest: phase %d: \"%s\" is told as the small quest %d counts down (HYPOTHESIS)" % [current, word, id])
				_post(36, {"string": word})
				return


## A small quest beside this one is a part further, or done (side_quests.gd). HYPOTHESIS: a message that leads on, with "that
## quest done" (41) shown in its place (unk_9c1ea4f), is told then: "..._AstarothEncounter_Phase1Complete" and "Phase2Complete"
## (549187, phases 62 and 66) at the two parts of his life 1042439 looks at. 4 quests and the bounties have such a message.
func small_told(id: int, done := false) -> void:
	if not phases.has(current):
		return
	var sets: Array = phases[current].get("arCallbackSets", [])
	if done:
		var after := after_small(sets, id)
		if after != "":
			print("quest: phase %d: \"%s\" is told by the end of the small quest %d (OURS)" % [current, after, id])
			_post(36, {"string": after})
			return
	for cs in sets:
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			if int(mm.get("eEventType", -1)) != 41 or not mm.get("arEventFilters", []).any(func(f): return f.get("pMessageFilter", []).any(func(pf): return pf is Dictionary and _sno(pf.get("snoQuest")) == id)):
				continue
			for other in sets:
				if (other.get("ptLink", []) as Array).is_empty():
					continue
				for m in other.get("arCallbacks", []):
					if int(m.get("dwUID", -1)) != int(cb.get("unk_9c1ea4f", 0)) or int(m.get("tScriptMessageMap", {}).get("eEventType", -1)) != 36 or int(counts.get(int(m.dwUID), 0)) > 0:
						continue
					for f in m.tScriptMessageMap.get("arEventFilters", []):
						for pf in f.get("pMessageFilter", []):
							if pf is Dictionary and String(pf.get("szString", "")) != "":
								print("quest: phase %d: \"%s\" is told by the small quest %d (OURS)" % [current, String(pf.szString), id])
								_post(36, {"string": String(pf.szString)})
								return


# Where the records have a foe the next phase waits for (prologue.gd _stand_of: Duriel's arena): a message that leads to that
# phase is his ("..._DurielUnburrow", 999342 phase 24) and is told once the hero is within a trigger of his set, not at the first
# of the signs on the way, 80 m before it. OURS: that it is that trigger that tells it (the small quest's script, 1033435, is the server's),
# and FOE_COME where the set has none.
const FOE_COME := 12.0
signal foe_place_wanted(actor: int)
var _foe_places := {}      # "world:actor" -> the markers of his set, where they stand; null: asked for
func foe_place_known(actor: int, of_world: int, marks: Array) -> void:
	_foe_places["%d:%d" % [of_world, actor]] = marks


func _foe_waits(uid: int, cs: Dictionary) -> bool:
	if hero == null or foe_place_wanted.get_connections().is_empty():
		return false
	for l in (cs.get("ptLink") if cs.get("ptLink") is Array else []):
		for cs2 in phases.get(int(l.get("dwDestinationPhaseUID", -1)), {}).get("arCallbackSets", []):
			for cb in cs2.get("arCallbacks", []):
				var actor := _actor_of(cb)
				if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) != 0 or actor <= 0 or markers.values().any(func(m): return int(m.get("sno", -1)) == actor):
					continue
				var key := "%d:%d" % [world, actor]
				if not _foe_places.has(key):
					_foe_places[key] = null
					foe_place_wanted.emit(actor)
				if _foe_places[key] == null:      # (no longer than the look for it takes)
					return true
				var its: Array = _foe_places[key].filter(func(m): return int(m.get("sno", -1)) == actor)
				var gates: Array = _foe_places[key].filter(func(m): return m.has("radius") or m.has("half"))
				if its.is_empty() and gates.is_empty():
					continue
				var at: Vector3 = (gates if not gates.is_empty() else its)[0].position
				if gates.any(func(m): return TriggerShape.holds(m, hero.position, FOE_COME)) or gates.is_empty() and hero.position.distance_to(at) < FOE_COME:
					return false
				if not markers.has(FOE_KEY) or (markers[FOE_KEY].position as Vector3).distance_to(at) > 0.1:
					markers[FOE_KEY] = {"position": at, "name": "the place of %d" % actor, "sno": -1}
				if target_key != FOE_KEY and _signs_had(uid):
					print("quest: phase %d: its message waits till the hero comes to %d's place, %s" % [uid, actor, at.snapped(Vector3.ONE * 0.1)])
					target = at
					target_key = FOE_KEY
					target_world = world
					indicators = [at]
				return true
	return false


# Whether one of the places the phase shows on the way there has been come to, or it shows none.
const FOE_KEY := "own:foe"
func _signs_had(uid: int) -> bool:
	var any := false
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) == 52 and markers.has(_marker_of(cb)):
				any = true
				if int(counts.get(int(cb.dwUID), 0)) > 0:
					return true
	return not any


# Whether one of the messages the phase still waits for may be stood in for.
func _message_due(uid: int) -> bool:
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in [36, POWER_USED] and int(counts.get(int(cb.dwUID), 0)) < int(cb.get("nNeeded", 1)) and not _sign_waits(uid, cb):
				return true
	return false


# A talk (11) whose filter names no marker is nobody's to click: the game starts it itself, as the vision after the
# blood petals (quest 652901, phase 74: event 32 and the conversation of its cutscene in one set). 125 of the chains'
# phases lead on by such a talk. OURS, when: the rest of its set is had, and nothing the player is shown to do is left in the
# other sets (a foe to kill, a place to reach). Of the sets that lead nowhere only an end phase's start one (the prologue's
# last, 654109 phase 56) or one another callback names in its unk_9c1ea4f, as soon as that is had: 32 of the chains' talks
# without a marker are brought about so, most by a thing used, the voice of Airidah in the fog (526162 phase 85) with no way on from its set.
var _own_started := {}   # conversations started so in this phase

func _own_talk() -> bool:
	var ends := int(phases[current].get("dwFlags", 0)) & Chains.ENDS
	var sets: Array = phases[current].get("arCallbackSets", [])
	var left := func(cb): return int(counts.get(int(cb.dwUID), 0)) < int(cb.get("nNeeded", 1))
	for cs in sets:
		var called: bool = (cs.get("arCallbacks", []) as Array).any(func(cb): return is_called(phases[current], int(cb.get("dwUID", -1)), counts))
		if (cs.get("ptLink", []) as Array).is_empty() and not ends and not called:
			continue
		var open: Array = (cs.get("arCallbacks", []) as Array).filter(left)
		# (its beginning, 10, may be waited for beside its end: quest 2402623, phase 276)
		if open.is_empty() or not open.all(allowed) or not open.all(func(cb): return int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in [10, 11] and _marker_of(cb) == ""):
			continue
		if not called and sets.any(func(o): return o != cs and (o.get("arCallbacks", []) as Array).any(func(cb): return int(cb.get("eIndicatorType", -1)) == INDICATOR_AT_MARKER and left.call(cb))):
			continue
		for f in open[0].tScriptMessageMap.get("arEventFilters", []):
			for pf in f.get("pMessageFilter", []):
				var conv: int = _sno(pf.get("snoConversation")) if pf is Dictionary else -1
				if conv > 0 and not _own_started.has(conv):
					_own_started[conv] = true
					print("quest: phase %d starts conversation %d itself" % [current, conv])
					_talk(conv, "")
					return true
	return false


## Whether what brings callback `uid` about has been done in the phase: another callback names it in its unk_9c1ea4f (the
## thing used names the talk that follows, 526162 phase 85: 143 -> 127) and has had its event. HYPOTHESIS.
static func is_called(phase: Dictionary, uid: int, had: Dictionary) -> bool:
	return uid > 0 and phase.get("arCallbackSets", []).any(func(cs): return cs.get("arCallbacks", []).any(func(cb):
		return int(cb.get("unk_9c1ea4f", 0)) == uid and int(cb.get("dwUID", -1)) != uid and int(had.get(int(cb.get("dwUID", -1)), 0)) >= maxi(1, int(cb.get("nNeeded", 1)))))


# Event 18, an item obtained ("Zabierz ze zwłok Vani: ..."): no record says where the item lies. OURS: the thing used
# in a phase that waits for an item gives it; and where a death led to that phase (9 of the 3750 quests: the key of the jailer
# in Guulrahn, 449298 phase 119 -> 138), it was on the one who fell and comes to the bag with the rest he leaves.
# (21 HYPOTHESIS: the same for a quest's own item; its one use that leads on is the lotus to be gathered, 589546 phase 158)
const ITEM_HAD := [18, 21]
## Whether `cb` marks (84) the thing that has the item another callback of the phase waits for: the corpse with the key, 2401326
## phase 46, 59 -> 45 by its unk_9c1ea4f. HYPOTHESIS: using it gives the item.
static func gives_item(phase: Dictionary, cb: Dictionary) -> bool:
	return int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) == 84 and int(cb.get("unk_9c1ea4f", 0)) > 0 and phase.get("arCallbackSets", []).any(func(cs):
		return cs.get("arCallbacks", []).any(func(o): return int(o.get("dwUID", -1)) == int(cb.unk_9c1ea4f) and int(o.get("tScriptMessageMap", {}).get("eEventType", -1)) in ITEM_HAD))


func _hand_items() -> void:
	# (an item of a set that leads nowhere on is another's to give where one that leads on waits for an item too: 589546 phase
	# 158, the lotus picked gave the ichor of the maggots' queen as well)
	var sets: Array = phases[current].get("arCallbackSets", [])
	var on := sets.filter(func(cs): return not (cs.get("ptLink", []) as Array).is_empty() and cs.get("arCallbacks", []).any(func(cb):
		return int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in ITEM_HAD))
	for cs in on if not on.is_empty() else sets:
		for cb in cs.get("arCallbacks", []):
			if not (int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in ITEM_HAD) or int(counts.get(int(cb.dwUID), 0)) > 0:
				continue
			for f in cb.tScriptMessageMap.get("arEventFilters", []):
				for pf in f.get("pMessageFilter", []):
					var sno: int = _sno(pf.get("snoItem")) if pf is Dictionary else -1
					if sno <= 0 or items == null or inventory == null or _has_item(sno):
						continue
					var inst: Dictionary = items.roll(sno, int(hero.get("level")), hash([quest_id, sno]))
					var left := int(inventory.add(inst)) if not inst.is_empty() else 1
					print("quest: item %d (%s) %s" % [sno, String(inst.get("name", "?")), "taken" if left == 0 else "could not be taken"])


## Whether a set of the phase waits for small quest `id` and for an item both: the key of 1478607, phase 322, which the last foe of
## the ambush 1903544 has (its spawner, 1903533:6, names a treasure class of its own, 1914805).
func item_of_small(id: int) -> bool:
	return phases.has(current) and phases[current].get("arCallbackSets", []).any(func(cs):
		var types := {}
		for cb in cs.get("arCallbacks", []):
			var type := int(cb.get("tScriptMessageMap", {}).get("eEventType", -1))
			if type != 41 or cb.tScriptMessageMap.get("arEventFilters", []).any(func(f): return f.get("pMessageFilter", []).any(func(pf): return pf is Dictionary and _sno(pf.get("snoQuest")) == id)):
				types[type] = true
		return types.has(41) and ITEM_HAD.any(func(t): return types.has(t)))


func _has_item(sno: int) -> bool:
	return inventory.TABS.any(func(tab): return inventory.cells(tab).any(func(c): return c is Dictionary and int(c.get("sno", 0)) == sno))


# The items the phase waits for (event 18) that are in his bag, looked at now and then.
func _items_had() -> bool:
	for cs in phases[current].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var type := int(cb.get("tScriptMessageMap", {}).get("eEventType", -1))
			if type in ITEM_HAD and int(counts.get(int(cb.dwUID), 0)) == 0:
				for f in cb.tScriptMessageMap.get("arEventFilters", []):
					for pf in f.get("pMessageFilter", []):
						if pf is Dictionary and _sno(pf.get("snoItem")) > 0 and _has_item(_sno(pf.snoItem)):
							_post(type, {"item": _sno(pf.snoItem)})
							return true
	return false


# Ours: the script messages the phase waits for (the game's server scripts send them).
func _stand_in_messages(uid: int) -> void:
	if uid != current or uid == _led_uid:
		return
	if _outer_target:   # what it waits for lies outside this world: its messages come there
		return
	_want_monsters(uid)
	if auto:
		get_tree().create_timer(FORCE_AFTER).timeout.connect(_force_on.bind(uid))
	if not auto and not _own_doing(uid):
		_message_waits = true   # _process asks again
		return
	_message_waits = false
	# a phase with a small quest beside it (event 41) in another set: the messages are that one's script's, and tell of
	# its other ends ("DV_Standard_Holdout" of 486212, phase 241, leads back to before the holdout)
	var has_small := func(cs): return (cs.get("arCallbacks", []) as Array).any(func(cb): return int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) == 41)
	for cs in phases[uid].get("arCallbackSets", []):
		if not has_small.call(cs) and (phases[uid].get("arCallbackSets", []) as Array).any(has_small):
			continue
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			# Event 57, the hero uses a power (ScriptEventParamPower): those that lead on ask for a gesture (HRO_Emote_Help,
			# 1478607 phase 251) or the town portal, which this game has not. OURS: taken as done, like a message.
			if int(mm.get("eEventType", -1)) == POWER_USED and not (cs.get("ptLink", []) as Array).is_empty() and int(counts.get(int(cb.dwUID), 0)) == 0 \
					and _actor_of(cb) <= 0 and allowed(cb):
				print("quest: phase %d: a power the hero has not is taken as used (callback %d, OURS)" % [uid, int(cb.dwUID)])
				counts[int(cb.dwUID)] = int(cb.get("nNeeded", 1))
				_post(-1, {})
				if current != uid:
					return
				continue
			if int(mm.get("eEventType", -1)) != 36:
				continue
			if not auto and _foe_waits(uid, cs):
				_message_waits = true
				continue
			if not auto and tells_he_left(uid, cs, world):
				_message_waits = true
				continue
			if not auto and _life_waits(uid):
				if _life_said != uid:
					_life_said = uid
					print("quest: phase %d: the message of callback %d waits for the lives it watches (OURS)" % [uid, int(cb.dwUID)])
				_message_waits = true
				continue
			if not auto and _sign_waits(uid, cb):
				if not _message_waits:
					print("quest: phase %d: the message of callback %d waits for what is shown in its place" % [uid, int(cb.dwUID)])
				_message_waits = true      # _process asks again
				continue
			for f in mm.get("arEventFilters", []):
				for pf in f.get("pMessageFilter", []):
					if pf is Dictionary and String(pf.get("szString", "")) != "":
						# (with the person it is told of, where the message names a marker: 30 callbacks of the 942 quests do)
						_post(36, {"string": String(pf.szString), "marker": _marker_of(cb)})
						if current != uid:
							return


# G9, ours: with `auto`, a phase still waiting after its walk takes the linked set that lacks
# the fewest events as done (kills, interactions, other worlds are not raised yet).
func _force_on(uid: int) -> void:
	if uid != current or talking:
		return
	if _monster_pending:   # the monster the phase waits for is being put down
		get_tree().create_timer(1.0).timeout.connect(_force_on.bind(uid))
		return
	if _auto_fells(uid):
		return
	# with `auto` the change of world is really made (ours: it stands in for the player using the
	# gate or the way out), not counted as had
	if world > 0:
		var w := _wanted_world(uid)
		if w <= 0 and _outer_target and outer_world > 0:
			w = outer_world
		if w > 0:
			print("quest: phase %d goes on in world %d" % [uid, w])
			world_wanted.emit(w)
			return
	# a conversation the hero could not walk to is still played (ours)
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			if int(mm.get("eEventType", -1)) == 10 and int(counts.get(int(cb.dwUID), 0)) == 0 and _begins(cb):
				_begin(cb, _marker_of(cb))
				return
			if int(mm.get("eEventType", -1)) != 11 or not allowed(cb):
				continue
			for f in mm.get("arEventFilters", []):
				for pf in f.get("pMessageFilter", []):
					if pf is Dictionary and pf.has("snoConversation") and not talked.has(_sno(pf.snoConversation)):
						print("quest: conversation %d played where the hero stands" % _sno(pf.snoConversation))
						_talk(_sno(pf.snoConversation), _marker_of(cb))
						return
	var best = null
	var best_missing := 1 << 30
	for cs in phases[uid].get("arCallbackSets", []):
		if (cs.get("ptLink", []) as Array).is_empty():
			continue
		var missing := 0
		for cb in cs.get("arCallbacks", []):
			missing += maxi(0, int(cb.get("nNeeded", 1)) - int(counts.get(int(cb.dwUID), 0)))
		if missing < best_missing:
			best_missing = missing
			best = cs
	var names := []
	var sets: Array = [best] if best != null else phases[uid].get("arCallbackSets", [])
	for cs in sets:
		for cb in cs.get("arCallbacks", []):
			if int(counts.get(int(cb.dwUID), 0)) < int(cb.get("nNeeded", 1)):
				var ty := int(cb.get("tScriptMessageMap", {}).get("eEventType", -1))
				names.append("%d %s" % [ty, EVENT_NAMES.get(ty, "?")])
				counts[int(cb.dwUID)] = int(cb.get("nNeeded", 1))
	print("quest: phase %d stood in for: %s" % [uid, ", ".join(names)])
	_post(-1, {})


# Ours, for the checks' `auto` only: a phase that waits for a kill (event 0) has the hero's basic
# attack fell, blow by blow through combat.gd, the nearest monster of the scene whose death that
# callback would count; so the kill reaches the quest the way a player's does. True when the
# phase moved on by it; false (and the stand-in follows) when the scene holds no such monster.
func _auto_fells(uid: int) -> bool:
	var fight = hero.get("combat") if hero != null else null
	var amb = hero.get("ambient") if hero != null else null
	if not Rules.flag("fight.auto_fells", true) or fight == null or amb == null or not is_instance_valid(amb):
		return false
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			if int(mm.get("eEventType", -1)) != 0:
				continue
			while uid == current and int(counts.get(int(cb.dwUID), 0)) < int(cb.get("nNeeded", 1)):
				var best := {}
				var best_d := INF
				for a in amb.actors:
					if a.get("dead", false) or a.get("held", false) or not is_instance_valid(a.get("node")) or not (a.node as Node3D).visible:
						continue
					var actor := int(a.get("actor", -1))
					if fight.monster(actor).is_empty() or amb.life_of(a) <= 0.0:
						continue
					if not _matches(mm, {"actor": actor, "family": int(fight.monster(actor).get("family", -1)), "groups": _groups_of(a), "marker": _placed_by(a)}):
						continue
					var d: float = (a.node as Node3D).position.distance_to(hero.position)
					if d < best_d:
						best_d = d
						best = a
				if best.is_empty():
					print("quest: phase %d waits for a kill (callback %d), and the scene holds no monster it would count" % [uid, int(cb.dwUID)])
					return false
				var blows := 0
				while not best.get("dead", false) and blows < 200:
					fight.strike(best, hero.get("basic_attack"), int(hero.get("level")))
					blows += 1
				print("quest: auto felled %d, %.0f m away, in %d blows; callback %d has %d of %d" % [int(best.get("actor", -1)), best_d, blows, int(cb.dwUID),
					int(counts.get(int(cb.dwUID), 0)), int(cb.get("nNeeded", 1))])
				if not best.get("dead", false):
					return false
	return uid != current


# An event: counted on the current phase's callbacks that match; then a complete linked set moves on.
func _tell_counted(uid: int) -> void:
	if uid == current:
		counted.emit(uid)


func _post(type: int, params: Dictionary) -> void:
	if current < 0:
		return
	posted.emit(type, params)
	if current < 0:
		return
	var asked := false
	var had := false       # what the hero was on his way to is done
	for cs in phases[current].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			if int(mm.get("eEventType", -1)) == type and _matches(mm, params) and allowed(cb) and not _cools(cb):
				counts[int(cb.dwUID)] = int(counts.get(int(cb.dwUID), 0)) + 1
				had = had or (target_key != "" and _marker_of(cb) == target_key and int(counts[int(cb.dwUID)]) == int(cb.get("nNeeded", 1)))
				asked = asked or storage.callback_watched(quest_id, int(cb.dwUID))
				# Event 42 is no event of the world: it counts those of the phase's callbacks of dwFlags 4 (QD4a): the
				# three statues of 447920, phase 170, the three papers of 485695, phase 139. HYPOTHESIS: each of their
				# events is one, up to what they need, or without end with the flag 1.
				var sum := _sum_of(cb)
				if not sum.is_empty() and (int(cb.get("dwFlags", 0)) & 1 or int(counts[int(cb.dwUID)]) <= int(cb.get("nNeeded", 1))):
					counts[int(sum.dwUID)] = int(counts.get(int(sum.dwUID), 0)) + worth(cb, sum, phases[current])
					if int(counts[int(sum.dwUID)]) < int(sum.get("nNeeded", 1)) and int(counts[int(sum.dwUID)]) >= _all_that_feed(sum):
						print("quest: all that could count for callback %d have fallen: %d, of %d asked for (OURS)" % [int(sum.dwUID), int(counts[int(sum.dwUID)]), int(sum.nNeeded)])
						counts[int(sum.dwUID)] = int(sum.nNeeded)
					asked = asked or storage.callback_watched(quest_id, int(sum.dwUID))
	if type in USES and markers.has(params.get("marker", "")):
		_open_doors_of.call_deferred(String(params.marker))
	_take_items()
	if not regions.is_empty():
		_find_regions(current)
	_count_shown()
	if asked:
		_tell_counted.call_deferred(current)   # (not when the phase goes on by it: the next one's conditions are asked then)
	# Ours (the game's server does it): a phase that waits for "entered world W" beside an
	# interaction (the tower's gate, a door with no portal of its own) sends the hero into W once
	# the interaction is had.
	if type == 32 and world > 0:
		var w := _wanted_world(current)
		if w > 0:
			print("quest: the way leads into world %d" % w)
			world_wanted.emit(w)
	var linked := 0
	for cs in phases[current].get("arCallbackSets", []):
		var links: Array = cs.get("ptLink", [])
		if links.is_empty():
			continue
		linked += 1
		var all := true
		for cb in cs.get("arCallbacks", []):
			# event 84 only shows the mark: in the chains' 211 quests it stands alone in 107 sets of 113, none of which
			# leads on; in the 2 that do, a level area to be entered stands beside it
			if int(counts.get(int(cb.dwUID), 0)) < int(cb.get("nNeeded", 1)) \
					and int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) != EVENT_BY_PERSON:
				all = false
		if all:
			_enter(int(links[0].dwDestinationPhaseUID))
			return
	# a phase with no way on (the last, dwFlags 4 in the first quest) ends the quest once each of
	# its callbacks has had its events
	if linked == 0 and _ended():
		_enter(-1)
	elif had:
		var was := target_key
		_find_target(current, _led_now)
		if target_key != was:
			print("quest: %s is done, on to %s at %s" % [was, target_key, target.snapped(Vector3.ONE * 0.1)])


# ScriptMessageMap.flCooldownSeconds (185 callbacks, 0.05 to 180 s). HYPOTHESIS: an event counted, the callback counts no other for that long.
var _cooled := {}      # callback -> msec from which it counts again, in this phase
func _cools(cb: Dictionary) -> bool:
	var s := float(cb.get("tScriptMessageMap", {}).get("flCooldownSeconds", 0.0))
	if s <= 0.0:
		return false
	var uid := int(cb.get("dwUID", -1))
	if Time.get_ticks_msec() < int(_cooled.get(uid, 0)):
		return true
	_cooled[uid] = Time.get_ticks_msec() + int(s * 1000.0)
	return false


# A thing put into its holder (eActorGizmoType 95: the crusader's skull on the pedestal, quest 447920, phase 422) opens the
# doors of the same layer that are kept for the quest (MarkerBaseGizmoData.fQuestRestricted), which the player cannot open.
# OURS: in the game the server's script does it; the records say which doors, not when.
const GIZMO_HOLDER := 95
func _open_doors_of(mk: String) -> void:
	var actor := int(markers[mk].get("sno", -1))
	var set_id := int(mk.get_slice(":", 0))
	if actor <= 0 or set_id <= 0:
		return
	var st = storage
	var ids = await _on_worker(func():
		var a = JSON.parse_string(st.record_json(actor))
		if not (a is Dictionary) or int(a.get("eActorGizmoType", -1)) != GIZMO_HOLDER:
			return []
		var out := []
		var rec = JSON.parse_string(st.record_json(set_id))
		for m in (rec.get("tMarkerSet", []) if rec is Dictionary else []):
			for b in m.get("ptBase", []):
				if not (b is Dictionary) or int(b.get("eGizmoType", -1)) != 0:
					continue
				for g in b.get("ptActorGizmoData", []):
					if (g.get("ptMarkerBaseGizmoData", []) as Array).any(func(x): return int(x.get("fQuestRestricted", 0)) != 0):
						out.append(int(m.get("nID", -1)))
		return out)
	var amb = hero.get("ambient") if hero != null and is_instance_valid(hero) else null
	if amb == null or not is_instance_valid(amb):
		return
	for id in ids:
		var k := "%d:%d" % [set_id, id]
		if markers.has(k) and amb.open_door_at(markers[k].position):
			print("quest: %s is in its place, the door at %s opens" % [String(markers[mk].name), (markers[k].position as Vector3).snapped(Vector3.ONE * 0.1)])


## How much one event of `cb` adds to the counter `sum` (event 42) it feeds. No record says it. OURS: one; but where the
## counter's own set asks for some number of the same fallen beside it (2264776 phase 227: a bar of 1000, and 5 gates of the
## morlu, the group of one of those that feed it), so many of them fill it.
static func worth(cb: Dictionary, sum: Dictionary, phase: Dictionary) -> int:
	var mine: Dictionary = cb.get("tScriptMessageMap", {})
	if int(mine.get("eEventType", -1)) != 0:
		return 1
	for cs in phase.get("arCallbackSets", []):
		var all: Array = cs.get("arCallbacks", [])
		if not all.any(func(c): return int(c.get("dwUID", -1)) == int(sum.get("dwUID", -2))):
			continue
		for c in all:
			var its: Dictionary = c.get("tScriptMessageMap", {})
			var need := int(c.get("nNeeded", 1))
			if need > 1 and int(its.get("eEventType", -1)) == 0 and str(its.get("arEventFilters")) == str(mine.get("arEventFilters")):
				return maxi(1, ceili(float(sum.get("nNeeded", 1)) / need))
	return 1


# How many there are in the layers read of those whose falls feed counter `sum` (event 42). 652439, phase 338, asks for 75 and is fed by
# the falls of two groups, 100 of each: 12 things bear these in all its layers. No field read says how many points one is worth (the
# server's script does). OURS: when all of them have fallen the counter is full. Not told (1 << 30) where anything else feeds it, or a
# spawner puts some of them out.
func _all_that_feed(sum: Dictionary) -> int:
	const UNKNOWN := 1 << 30
	var those := {}
	for cs in phases[current].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			if int(_sum_of(cb).get("dwUID", -1)) != int(sum.dwUID):
				continue
			var groups := _place_groups(cb)
			if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) != 0 or groups.is_empty() or worth(cb, sum, phases[current]) > 1:
				return UNKNOWN
			for g in groups:
				for k in _group_foes.get(g, []):
					if not (k in _group_marks.get(g, [])):
						return UNKNOWN
					if markers.has(k):
						those[k] = true
	return UNKNOWN if those.is_empty() else those.size()


# The event 42 callback of the phase that counts this one's events, or {}.
func _sum_of(cb: Dictionary) -> Dictionary:
	var type := func(c): return int(c.get("tScriptMessageMap", {}).get("eEventType", -1))
	if type.call(cb) == 42 or not phases.has(current):
		return {}
	var to := int(cb.get("unk_9c1ea4f", 0))      # (the callback on whose line it is shown: of two counters, that one)
	var feeds: bool = int(cb.get("dwFlags", 0)) & 4
	var all := []
	for cs in phases[current].get("arCallbackSets", []):
		all.append_array(cs.get("arCallbacks", []))
	var first := {}
	for c in all:
		if type.call(c) != 42:
			continue
		if int(c.dwUID) == to:
			# OURS: a counter nothing of the flag 4 feeds (10 of 362) counts those that name it
			return c if feeds or not all.any(func(o): return int(o.get("dwFlags", 0)) & 4 and type.call(o) != 42) else {}
		if first.is_empty():
			first = c
	return first if feeds else {}


# Whether a phase with no way on has had what ends the quest: every callback of its sets, or a set that gives the
# quest's reward (bGiveFirstTimeReward), once no talk (11) or interaction (32) shown to the player (eIndicatorType 2)
# waits. HYPOTHESIS, from the campaign's end phases: beside the set with the reward they hold hidden ones (a sphere to
# leave, a person to follow) that may never be had.
func _ended() -> bool:
	return _all_had()


func _all_had() -> bool:
	var all := true
	var gave := false
	var waits := false
	var sets: Array = phases[current].get("arCallbackSets", [])
	# (a set that only shows a mark waits for nothing, beside others)
	var real := sets.filter(func(s): return (s.get("arCallbacks", []) as Array).any(func(c): return int(c.get("tScriptMessageMap", {}).get("eEventType", -1)) != EVENT_BY_PERSON))
	for cs in (real if not real.is_empty() else sets):
		var had := true
		for cb in cs.get("arCallbacks", []):
			if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) == EVENT_BY_PERSON and not real.is_empty():
				continue      # (as on the way, _post: 1478615 ends as he and Neyrelle come into the town)
			if int(counts.get(int(cb.dwUID), 0)) < int(cb.get("nNeeded", 1)):
				had = false
				if int(cb.get("eIndicatorType", -1)) == INDICATOR_AT_MARKER and int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in [11, 32]:
					waits = true
		all = all and had
		if had and int(cs.get("bGiveFirstTimeReward", 0)) != 0:
			gave = true
	return all or gave and not waits


# Event 23 (its filters: a shopkeeper's marker and an item): the item is bought there ("Kup: ..." in Kyovashad, quest
# 654109, phase 5). The shop has it among its goods while the phase lasts (vendors.gd quest_goods).
func _goods_asked(uid: int) -> void:
	if vendors == null:
		return
	var goods := {}
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mk := _marker_of(cb)
			if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) != 23 or not markers.has(mk) or int(counts.get(int(cb.dwUID), 0)) > 0:
				continue
			for f in cb.tScriptMessageMap.get("arEventFilters", []):
				for pf in f.get("pMessageFilter", []):
					if pf is Dictionary and _sno(pf.get("snoItem")) > 0:
						goods.get_or_add(int(markers[mk].sno), []).append(_sno(pf.snoItem))
	vendors.quest_wants = goods
	if not goods.is_empty() and shop != null and not shop.bought.is_connected(_on_bought):
		shop.bought.connect(_on_bought)


func _on_bought(inst: Dictionary) -> void:
	if current < 0:
		return
	for cs in phases[current].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mk := _marker_of(cb)
			if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) == 23 and markers.has(mk) and int(markers[mk].sno) == int(shop.actor):
				_post(23, {"item": int(inst.get("sno", 0)), "marker": mk})
				return


# Event 51: the hero is within ScriptEventParamFloatRangeInside.flRange of a marker, an actor or an actor of a group.
func _within(cb: Dictionary, at: Vector3) -> bool:
	var far := 0.0
	var spots := []
	for f in cb.tScriptMessageMap.get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			if not (pf is Dictionary):
				continue
			if pf.has("flRange"):
				far = float(pf.flRange)
			elif pf.has("gbidActorGroup") and not Game.busy:
				spots = group_living(pf.gbidActorGroup).map(func(a): return (a.node as Node3D).position)
			elif pf.has("tMarkerHandle") and markers.has(_key(pf.tMarkerHandle)):
				spots = [markers[_key(pf.tMarkerHandle)].position]
			elif pf.has("snoActor"):
				for k in markers:
					if int(markers[k].get("sno", -1)) == _sno(pf.snoActor):
						spots.append(markers[k].position)
	return spots.any(func(p): return at.distance_to(p) <= far)


# Event 45 (a filter names an actor group, ScriptEventParamActorGroup): HYPOTHESIS, the last living actor of the group
# has died. The groups are those of the markers that placed the actors (_groups_of). Asked at each death.
# Event 46 names a group and nothing else, mostly beside a 45 of the same group (707148 phase 176, 577936 phase 8) or
# where a group is to be wiped out (the barricades of 551991 phase 61): HYPOTHESIS, told together with 45.
const GROUP_FELL := [45, 46]
var _look51 := 0.0       # s until distances are looked at again


## The scene's living actors of an actor group. One far off whose clips are not read yet lives too when he is a monster (the
## second barricade of 551991 phase 61: without him the group fell with the first).
func group_living(group) -> Array:
	var out := []
	var amb = hero.get("ambient") if hero != null else null
	if amb == null or not is_instance_valid(amb):
		return out
	for a in amb.actors:
		if a.get("dead", false) or a.get("held", false) or not is_instance_valid(a.get("node")) or not (a.node as Node3D).visible:
			continue
		if a.get("player") == null and (hero.get("combat") == null or (hero.combat.monster(int(a.get("actor", -1))) as Dictionary).is_empty()):
			continue
		if not a.has("actor_groups"):
			a["actor_groups"] = _groups_of(a)
		if (a.actor_groups as Array).has(group):
			out.append(a)
	return out


# One no blow can harm (no foe by his record) does not keep his group standing: the likeness of the bridge's boss that only comes in
# (2010131, QST_UniqueHollow_X1_Prologue_Theatre) is put out by the same group as the boss himself, 1624520 phase 146. OURS: that
# he goes with the group (the game's own script takes him away).
func _beyond_harm(a: Dictionary) -> bool:
	var stats = hero.combat.get("stats") if hero != null and hero.get("combat") != null else null
	var actor := int(a.get("actor", -1))
	return stats != null and stats.has_method("actor_life") and stats.knows(actor) and float(a.get("life", 0.0)) <= 0.0 and stats.actor_life(actor, 1) == 0.0


# The world a phase waits to be entered (event 49 with ScriptEventParamWorld, not had yet) when
# it is not the one that stands; -1 when there is none.
# Whether a callback's filters name an actor group.
func _names_group(cb: Dictionary) -> bool:
	for f in cb.get("tScriptMessageMap", {}).get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			if pf is Dictionary and pf.has("gbidActorGroup"):
				return true
	return false


# The marker put down in play that a "reach a marker" callback of phase `uid` waits for; {} if none.
func _placed_for(uid: int) -> Dictionary:
	if placed_markers.is_empty() or not phases.has(uid):
		return {}
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			var ty := int(mm.get("eEventType", -1))
			if (ty != 52 and ty != 60) or not _names_group(cb):
				continue
			for pmk in placed_markers:
				if _matches(mm, {"groups": pmk.get("groups", [])}):
					return pmk
	return {}


# A kill (event 0) of a named actor that does not stand in the scene: asked for once.
var asks = null      # the small quest that asks by groups_wanted just now (side_quests.gd); null: this one
var waves_need := 1      # the most kills one callback of the phase counts of them
signal groups_wanted(groups: Array, waves: bool)   # an actor group a phase waits for, nobody of it stands: its spawners put it out

var _spared := {}      # actors put down to be beaten, not killed: they go when their phase is over
# The level areas whose boss (BOSS_BEATEN) the phase still waits for.
func _boss_areas(uid: int) -> Array:
	var out := []
	for cs in phases.get(uid, {}).get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			if int(mm.get("eEventType", -1)) != BOSS_BEATEN or int(counts.get(int(cb.dwUID), 0)) >= int(cb.get("nNeeded", 1)):
				continue
			for f in mm.get("arEventFilters", []):
				for pf in f.get("pMessageFilter", []):
					if pf is Dictionary and _sno(pf.get("snoLevelArea")) > 0:
						out.append(_sno(pf.snoLevelArea))
	return out


var _boss_at := {}      # level area -> where its boss, whom no layer places, came out
## The boss asked for by boss_wanted came out at `at`: a phase that waits for its fall leads there.
func boss_stands(area: int, at: Vector3) -> void:
	_boss_at[area] = at
	if phases.has(current) and target == Vector3.INF and _boss_place(current) != Vector3.INF:
		_find_target(current, _led_now)


func _boss_place(uid: int) -> Vector3:
	for area in _boss_areas(uid):
		if _boss_at.has(area):
			return _boss_at[area]
	return Vector3.INF


# A phase waits for the boss of the area the hero is in (BOSS_BEATEN) and none stands: he is asked for, once.
signal boss_wanted(area: int)
func _want_boss(uid: int, cb: Dictionary, amb) -> void:
	for f in cb.get("tScriptMessageMap", {}).get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			var area: int = _sno(pf.get("snoLevelArea")) if pf is Dictionary else -1
			var key := "%d:boss %d" % [uid, area]
			if area <= 0 or not (area == level_area or area in areas_now) or _monsters_asked.has(key):
				continue
			if amb.actors.any(func(a): return not a.get("dead", false) and is_instance_valid(a.get("node")) and _is_boss(a)):
				continue
			_monsters_asked[key] = true
			_monster_pending = true
			print("quest: phase %d waits for the boss of area %d, none stands: asked for" % [uid, area])
			boss_wanted.emit(area)
			return


func _want_monsters(uid: int) -> void:
	var amb = hero.get("ambient") if hero != null else null
	if amb == null or not is_instance_valid(amb) or not phases.has(uid):
		return
	_want_groups(uid, amb)
	var turns := in_turns and _foes_one_by_one(uid)
	var sets: Array = phases[uid].get("arCallbackSets", [])
	if turns:      # the one whose fall leads on is the last
		sets = sets.filter(func(cs): return (cs.get("ptLink", []) as Array).is_empty()) + sets.filter(func(cs): return not (cs.get("ptLink", []) as Array).is_empty())
	for cs in sets:
		for cb in cs.get("arCallbacks", []):
			var type := int(cb.get("tScriptMessageMap", {}).get("eEventType", -1))
			if (type in TALKS or type in USES or type == 51) and int(counts.get(int(cb.dwUID), 0)) == 0:
				_want_speaker(uid, cb, amb)
			if type == BOSS_BEATEN and int(counts.get(int(cb.dwUID), 0)) == 0 and not _monster_pending:
				_want_boss(uid, cb, amb)
			# (his life brought down to a share, too: Elias in the Black Tomb, 567862 phase 28, whom the client's files place nowhere)
			var to_talk := life_before_message(phases[uid], cb)      # (beaten, and talked to after: he stays)
			var by_life := to_talk or type == LIFE_WITHIN and not (cs.get("ptLink", []) as Array).is_empty() and not _of_player(cb) and not _life_range(cb).is_empty()
			if type != 0 and not by_life or int(counts.get(int(cb.dwUID), 0)) >= int(cb.get("nNeeded", 1)):
				continue
			var actor := _actor_of(cb)
			if by_life and markers.values().any(func(m): return int(m.get("sno", -1)) == actor):
				continue
			var key := "%d:%d" % [uid, actor]
			if actor > 0 and turns and _monsters_asked.has(key):
				return      # he is fought now
			if actor <= 0 or _monsters_asked.has(key):
				continue
			var stand := 0
			for a in amb.actors:
				if int(a.get("actor", -1)) == actor and not a.get("dead", false):
					stand += 1
			var lack := int(cb.get("nNeeded", 1)) - int(counts.get(int(cb.dwUID), 0)) - stand
			if lack <= 0:
				continue
			# those the layers place come with their part of the scene (unless he stands there and there are none:
			# a layer whose condition does not hold)
			var mark := _foe_mark(cb)
			if mark != "" and not (_foes_missed >= FOE_WAIT and hero.position.distance_to(markers[mark].position) < FOE_NEAR):
				_foes_ahead = true
				continue
			_monsters_asked[key] = true
			_monster_pending = true
			var at: Vector3 = last_target if last_target != Vector3.INF else hero.position
			if by_life and not to_talk:
				_spared[actor] = true
			print("quest: phase %d waits for the %s of actor %d, which no layer places: %d asked for at %s" % [uid, "beating" if by_life else "death", actor, lack, at.snapped(Vector3.ONE * 0.1)])
			monster_wanted.emit(actor, at, lack)
			if turns:
				return


# Whether the foes a phase wants dead come one after another: besides their falls it counts a word of the server's as
# many times as there are foes after the first (the trial 1903342: TrialRoom_SpawnNextBoss, 5 times, and six foes).
func _foes_one_by_one(uid: int) -> bool:
	var foes := {}
	var words := 0
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var type := int(cb.get("tScriptMessageMap", {}).get("eEventType", -1))
			if type == 0 and _actor_of(cb) > 0:
				foes[_actor_of(cb)] = true
			elif type == 36:
				words = maxi(words, int(cb.get("nNeeded", 1)))
	return words > 1 and foes.size() == words + 1


# A talk with an actor no layer places, who comes with a prefab (Elias in the chamber of the eye, 577901, whom the phase
# before his fight has the hero and Lorath talk to: 574680, phase 165): that is put down as the phase begins, and all in it
# keep the peace till the talk is over (prologue.gd). OURS, where: as for a foe.
func _want_speaker(uid: int, cb: Dictionary, amb) -> void:
	var actor := _actor_of(cb)
	var key := "talk:%d:%d" % [uid, actor]
	if actor <= 0 or _marker_of(cb) != "" or _monsters_asked.has(key):
		return
	_monsters_asked[key] = true
	for k in markers:
		if int(markers[k].get("sno", -1)) == actor and not markers[k].get("to_come", false):
			return
	if followers_named().has(actor):
		return
	for a in amb.actors:      # it came with a prefab before (the petals with Elias): there it is
		if int(a.get("actor", -1)) == actor and not a.get("dead", false) and is_instance_valid(a.get("node")):
			foe_stands(actor, (a.node as Node3D).position)
			return
	if placed_things.has(actor):
		print("quest: phase %d has to do with %d, which came with a prefab: at %s" % [uid, actor, (placed_things[actor] as Vector3).snapped(Vector3.ONE * 0.1)])
		foe_stands(actor, placed_things[actor])
		return
	var at: Vector3 = last_target if last_target != Vector3.INF else hero.position
	print("quest: phase %d has a talk with actor %d, whom no layer places: asked for at %s" % [uid, actor, at.snapped(Vector3.ONE * 0.1)])
	_monster_pending = true
	monster_wanted.emit(actor, at, 0)


## The follower a phase waits for at a place (52, 60: Lorath in the chamber of Elias, 574680, phase 313), as {actor: marker}.
func errands() -> Dictionary:
	var out := {}
	if not phases.has(current):
		return out
	for linked in [true, false]:
		for cs in phases[current].get("arCallbackSets", []):
			if (not (cs.get("ptLink", []) as Array).is_empty()) != linked:
				continue
			for cb in cs.get("arCallbacks", []):
				var who := _comer(cb)
				var mk := _marker_of(cb)
				if who > 0 and not out.has(who) and mk != "" and markers.has(mk) and int(counts.get(int(cb.dwUID), 0)) == 0 and (linked or _goes_on_by_talk(who)):
					out[who] = mk
	return out


# Whether the phase goes on by a talk with him: then the place a callback that leads nowhere names for him is where he is
# to stand for it (809146 phase 145: Donan at the tomb, 706996:91). HYPOTHESIS.
func _goes_on_by_talk(who: int) -> bool:
	for cs in phases[current].get("arCallbackSets", []):
		if not (cs.get("ptLink", []) as Array).is_empty():
			for cb in cs.get("arCallbacks", []):
				if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in TALKS and _actor_of(cb) == who:
					return true
	return false


# The follower who is to come to a place, -1 where it is somebody else.
func _comer(cb: Dictionary) -> int:
	var mm: Dictionary = cb.get("tScriptMessageMap", {})
	var fs: Array = mm.get("arEventFilters", [])
	if not (int(mm.get("eEventType", -1)) in [52, 60]) or fs.is_empty():
		return -1
	for pf in fs[0].get("pMessageFilter", []):
		if pf is Dictionary and pf.has("snoActor") and _sno(pf.snoActor) in followers_named():
			return _sno(pf.snoActor)
	return -1


var walking_there := {}      # follower -> true while he is on such a way (followers.gd)
func walks_there(cb: Dictionary) -> bool:
	return walking_there.has(_comer(cb))


## He is there.
func follower_came(actor: int, mk: String) -> void:
	walking_there.erase(actor)
	print("quest: the follower %d is at %s" % [actor, mk])
	_post(52, {"marker": mk, "actor": actor})


## Whether the phase in play names this actor, or this actor group.
func names_actor(actor: int) -> bool:
	return phases.has(current) and phases[current].get("arCallbackSets", []).any(func(cs): return cs.get("arCallbacks", []).any(func(cb): return _actor_of(cb) == actor))


func names_group(group) -> bool:
	return phases.has(current) and JSON.stringify(phases[current].get("arCallbackSets", [])).contains(str(group))


## The actors who go with the hero in some phase of the quest (followers.gd).
func followers_named() -> Array:
	return (quest.get("arFollowers", []) as Array).map(func(f): return _sno(f.get("snoActor")) if f is Dictionary else -1) if quest.get("arFollowers") is Array else []


## Whether phase `uid` has a talk with this actor.
func speaks_with(uid: int, actor: int) -> bool:
	return phases.has(uid) and phases[uid].get("arCallbackSets", []).any(func(cs): return cs.get("arCallbacks", []).any(func(cb):
		return int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in TALKS and _actor_of(cb) == actor))


## Whether a talk of the phase has lines of one who goes with the hero, and names no other actor for them: the record of
## 574680 has Lorath out in 313 and in 52, not in 165 between them, where he and Elias talk. HYPOTHESIS: he is there for it.
func talks_with(actor: int) -> bool:
	if talks == null or not phases.has(current):
		return false
	var found := false
	for cs in phases[current].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var conv := _conv_of(cb)
			if conv <= 0 or heard.has(conv) or not (int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in TALKS):
				continue
			var mine = talks.has_part(conv, actor)
			if mine == null:
				return true      # not known yet: asked again
			if not mine:
				continue
			var named := _actor_of(cb)
			if named <= 0:
				named = int((markers.get(_marker_of(cb), {}) as Dictionary).get("sno", -1))
			if named > 0 and named != actor and hero.ambient != null and hero.ambient._facts(named).get("speaker", -2) == hero.ambient._facts(actor).get("speaker", -1):
				return false
			found = true
	return found


## Whether the phase names this actor of the world, or the marker he stands at.
func has_to_do_with(a: Dictionary) -> bool:
	if not phases.has(current):
		return false
	for cs in phases[current].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			if _actor_of(cb) == int(a.get("actor", -2)):
				return true
			var mk := _marker_of(cb)
			if mk != "" and int((markers.get(mk, {}) as Dictionary).get("sno", -1)) == int(a.get("actor", -2)) and stands_at(a, mk):
				return true
	return false


## The phase asks the death of the very one a marker names, and that one has fallen already (the knotted vine 1613326, cut down in
## the fight on the way, 1478615 phase 226): it counts. One such stands again only as its part of the world is read anew, and
## he stood beside its place without end. OURS: what the game's server does then is in no file.
## `gone`: where who fell (a small quest goes by the main one's).
func _fell_before(uid: int, gone := _foes_gone) -> void:
	var amb = hero.get("ambient") if hero != null else null
	if amb == null or not is_instance_valid(amb):
		return
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var key := _marker_of(cb)
			if current != uid or int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) != 0 or not markers.has(key) or int(counts.get(int(cb.dwUID), 0)) > 0:
				continue
			var actor := int(markers[key].get("sno", -1))
			var at: Vector3 = markers[key].position
			if actor <= 0 or not (gone.get(actor, []) as Array).any(func(p): return (p as Vector3).distance_to(at) < FOE_STRAYS):
				continue
			if amb.actors.any(func(a): return int(a.get("actor", -1)) == actor and not a.get("dead", false) and _placed_by(a) == key):
				continue
			print("quest: %d of marker %s fell before its death was asked for" % [actor, key])
			_post(0, {"actor": actor, "marker": key})


## The groups `groups` were asked for and no spawner puts them out. One that has fallen here already, before the phase that
## waits for its fall began (the man eaters round the prisoner in Guulrahn, small quest 1046105, killed from afar), counts as
## fallen then. OURS.
var _groups_fallen := {}
func groups_missing(groups: Array) -> void:
	for g in groups:
		if _groups_fallen.has(g):
			print("quest: the group %s fell before it was waited for" % str(g))
			for ty in GROUP_FELL:
				_post(ty, {"groups": [g]})


# A kill (0, 2) of an actor group's, or the fall of a whole one (45): when none of it stands, the spawners whose monsters
# belong to it (SpawnerGizmoData.arActorGroups) are asked for, once a phase. In the game its server scripts start them.
# `waves`: so many of it are to be killed, more than one lot (30 in the Condemned Mines): they come until the phase ends.
# With `in_turns` (a small quest) of the groups whose falls are shown in place of one and the same message (unk_9c1ea4f) only the
# first that has not fallen: the ambush 1903544 has three, whose spawners start disabled and are switched on group by group.
# HYPOTHESIS: they are its waves, in the order of the record.
var in_turns := false

func _want_groups(uid: int, amb) -> void:
	var want := []
	var turned := {}
	var falls := false
	waves_need = 1
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			if not (int(mm.get("eEventType", -1)) in [0, 2, 45, 46]) or int(counts.get(int(cb.dwUID), 0)) >= int(cb.get("nNeeded", 1)):
				continue
			var told := int(cb.get("unk_9c1ea4f", 0))
			if in_turns and told > 0 and int(mm.eEventType) in GROUP_FELL:
				if turned.has(told):
					continue
				turned[told] = true
			for f in mm.get("arEventFilters", []):
				for pf in f.get("pMessageFilter", []):
					if pf is Dictionary and pf.has("gbidActorGroup") and pf.gbidActorGroup != null and not (pf.gbidActorGroup in want) and not _monsters_asked.has("%d:%s" % [uid, pf.gbidActorGroup]):
						want.append(pf.gbidActorGroup)
						falls = falls or int(mm.eEventType) in GROUP_FELL
						waves_need = maxi(waves_need, int(cb.get("nNeeded", 1)))
	if want.is_empty():
		return
	for a in amb.actors:
		if not a.get("dead", false) and float(a.get("life_max", 0.0)) > 0.0:
			for g in _groups_of(a):
				want.erase(g)
	for g in want:
		_monsters_asked["%d:%s" % [uid, g]] = true
	if not want.is_empty():
		_monster_pending = true
		print("quest: phase %d waits for the groups %s, none of which stands" % [uid, str(want)])
		groups_wanted.emit(want, not falls)


## A small quest beside this one starts and nothing of the world places it: the marker set made for it (53 of the 73 the
## chains' quests wait for have one: its spawners, its boss, its trigger) is asked for; `done` once it stands.
signal escort_wanted(actor: int, at: Vector3, done: Callable)      # a thing that goes a way of its own (side_escort.gd); done(its entry, or null)
signal linked_wanted(marker_set: int, place: Transform3D, ids: Array)   # spawners linked to a trigger it has passed
signal encounter_wanted(small: int, at: Vector3, done: Callable)

## Where that set goes. OURS (the game's server puts it down): the level area its phases name, where one can walk to its
## middle, else where this phase leads, else where the one before led.
var area_ground := Callable()   # (level area) -> places in it near the hero, its middle first (the prologue's)

func encounter_place(record: Dictionary) -> Vector3:
	for ph in record.get("arQuestPhases", []):
		for cs in ph.get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				for f in cb.get("tScriptMessageMap", {}).get("arEventFilters", []):
					for pf in f.get("pMessageFilter", []):
						if not (pf is Dictionary and pf.has("snoLevelArea")):
							continue
						var a := _sno(pf.snoLevelArea)
						var spots: Array = [area_spots[a]] if area_spots.has(a) else area_ground.call(a) if area_ground.is_valid() else []
						for s in spots:
							var p = storage.nav_floor(s, 6)
							if p != null and not storage.nav_path(hero.position, p).is_empty():
								return p
	if target != Vector3.INF and not _target_kept:
		return target
	if last_target != Vector3.INF and not storage.nav_path(hero.position, last_target).is_empty():
		return last_target
	return hero.position


## The actor asked for by monster_wanted stands (or cannot be put down).
func monster_placed() -> void:
	_monster_pending = false


func _wanted_world(uid: int) -> int:
	if not phases.has(uid):
		return -1
	var sets: Array = phases[uid].get("arCallbackSets", [])
	for cs in sets:
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			if only_heard(sets, cs, cb):
				continue
			if int(mm.get("eEventType", -1)) != 49 or int(counts.get(int(cb.dwUID), 0)) >= int(cb.get("nNeeded", 1)):
				continue
			for f in mm.get("arEventFilters", []):
				for pf in f.get("pMessageFilter", []):
					if pf is Dictionary and pf.has("snoWorld") and _sno(pf.snoWorld) > 0 and _sno(pf.snoWorld) != world and not _refused.has(_sno(pf.snoWorld)):
						return _sno(pf.snoWorld)
	return -1


## Whether a callback is a thing heard of and no aim: in a set that leads nowhere beside one that leads on, without end (dwFlags 1)
## and with no indicator (eIndicatorType 3). 2402623, phase 351: that he came out into 69068 before he had seen the memory; taken
## for the way ahead it led him out of it. HYPOTHESIS by the 26 of the chains' quests.
static func only_heard(sets: Array, cs: Dictionary, cb: Dictionary) -> bool:
	return (cs.get("ptLink", []) as Array).is_empty() and int(cb.get("dwFlags", 0)) & 1 != 0 and int(cb.get("eIndicatorType", -1)) == 3 \
		and sets.any(func(x): return not (x.get("ptLink", []) as Array).is_empty())


# The world the phase's open callbacks lie in (snoWorld) when it is another than the one that stands and none of their
# places is in this one: the hero who came out of a dungeon is shown the way back into it.
func _world_of(uid: int) -> int:
	var out := -1
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			if int(counts.get(int(cb.dwUID), 0)) >= int(cb.get("nNeeded", 1)):
				continue
			var w := _sno(cb.get("snoWorld"))
			if w == world or markers.has(_marker_of(cb)):
				return -1
			if out < 0 and w > 0 and not _refused.has(w):
				out = w
	return out


## The world all that is left of the phase lies in, when nothing of it is to be done in world `here`; -1 otherwise. Sets that
## lead nowhere count only where no set leads on.
static func all_in_another(sets: Array, had: Dictionary, here: int) -> int:
	var on := sets.filter(func(cs): return not (cs.get("ptLink", []) as Array).is_empty())
	var out := -1
	for cs in (sets if on.is_empty() else on):
		for cb in cs.get("arCallbacks", []):
			if int(had.get(int(cb.dwUID), 0)) >= int(cb.get("nNeeded", 1)):
				continue
			var w := _sno(cb.get("snoWorld"))
			if w == here and int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) == 49:      # from here into that one
				for f in cb.tScriptMessageMap.get("arEventFilters", []):
					for pf in f.get("pMessageFilter", []):
						if pf is Dictionary and _sno(pf.get("snoWorld")) > 0:
							w = _sno(pf.snoWorld)
			if w <= 0 or w == here or out > 0 and w != out:
				return -1
			out = w
	return out


## Whether something that leads the phase on is still to be done in world `here`. A way back of our own making takes nobody out
## of that world till then (prologue.gd): it stands at the start, which may be beside the very door the phase waits at.
static func open_in(sets: Array, had: Dictionary, here: int) -> bool:
	for cs in sets:
		if not (cs.get("ptLink", []) as Array).is_empty():
			for cb in cs.get("arCallbacks", []):
				if _sno(cb.get("snoWorld")) == here and int(had.get(int(cb.dwUID), 0)) < int(cb.get("nNeeded", 1)):
					return true
	return false


func goes_on_here() -> bool:
	return phases.has(current) and open_in(phases[current].get("arCallbackSets", []), counts, world)


## The markers ("set:id") at which the phase waits for what leads it on.
func waited_markers() -> Array:
	var out := []
	for cs in (phases[current].get("arCallbackSets", []) if phases.has(current) else []):
		if (cs.get("ptLink", []) as Array).is_empty():
			continue
		for cb in cs.get("arCallbacks", []):
			var mk := _marker_of(cb)
			if mk != "" and int(counts.get(int(cb.dwUID), 0)) < int(cb.get("nNeeded", 1)) and not out.has(mk):
				out.append(mk)
	return out


## The level areas the phase's ways on name.
func waited_areas() -> Array:
	var out := []
	for cs in (phases[current].get("arCallbackSets", []) if phases.has(current) else []):
		for cb in (cs.get("arCallbacks", []) if not (cs.get("ptLink", []) as Array).is_empty() else []):
			for f in cb.get("tScriptMessageMap", {}).get("arEventFilters", []):
				for pf in f.get("pMessageFilter", []):
					if pf is Dictionary and _sno(pf.get("snoLevelArea")) > 0 and not out.has(_sno(pf.snoLevelArea)):
						out.append(_sno(pf.snoLevelArea))
	return out


## The world the phase goes on in though it names no way there (prologue.gd _carried_over).
func carried_to() -> int:
	if not phases.has(current) or talking:
		return -1
	var w := all_in_another(phases[current].get("arCallbackSets", []), counts, world)
	return w if w > 0 and not _refused.has(w) else -1


## World `w` cannot be loaded (prologue.gd: a world of a fixed layout is not entered yet): the
## quest goes on as before worlds were followed (with `auto` the waiting phase is stood in for).
func world_refused(w: int) -> void:
	_refused[w] = true
	if auto and current >= 0:
		get_tree().create_timer(FORCE_AFTER).timeout.connect(_force_on.bind(current))


## What was used by him who came into world `w`: {callback: how often it is needed}. The callback "entered world" names in its
## unk_9c1ea4f the use of a thing that leads there (1478570, phase 140: the rope into the mercenaries' hideout, whose group
## stands in no layer), as is_called has it. The game's own way in is that thing; ours may be another place beside it.
static func led_in(phase: Dictionary, w: int) -> Dictionary:
	var out := {}
	var all := []
	for cs in phase.get("arCallbackSets", []):
		all.append_array(cs.get("arCallbacks", []))
	var type := func(cb) -> int: return int(cb.get("tScriptMessageMap", {}).get("eEventType", -1))
	for cb in all:
		if type.call(cb) != 49 or not (cb.tScriptMessageMap.get("arEventFilters", []) as Array).any(func(f):
				return (f.get("pMessageFilter", []) as Array).any(func(pf): return pf is Dictionary and _sno(pf.get("snoWorld")) == w)):
			continue
		for of in all:
			if int(of.get("dwUID", -1)) == int(cb.get("unk_9c1ea4f", 0)) and type.call(of) in USES:
				out[int(of.dwUID)] = maxi(1, int(of.get("nNeeded", 1)))
	return out


## The hero stands in world `w` now (the prologue loaded it): event 49.
func entered_world(w: int) -> void:
	if w != world:
		_small_at = {}
	world = w
	_foes_gone = {}
	print("quest: the hero entered world %d" % w)
	if phases.has(current):
		for uid in led_in(phases[current], w):
			counts[uid] = maxi(int(counts.get(uid, 0)), int(led_in(phases[current], w)[uid]))
	_post(49, {"world": w})


## The level areas the hero stands in changed (the prologue watches the areas' volumes and the
## scenes' area grids): event 72 for each left, event 50 for each entered.
## `areas_of`: the level areas at a place.
func area_changed(left: Array, entered: Array, areas_of := Callable()) -> void:
	for a in left:
		areas_now.erase(int(a))
		# OURS: the fight is not left before the foe it waits for stands (632621, phase 36: his second shape was still being read)
		if _monster_pending and _waits_for(72):
			print("quest: area %d is left before the foe of phase %d stands: not counted (OURS)" % [int(a), current])
			continue
		var foes := _awaited_foes() if areas_of.is_valid() else []
		# OURS: nor is it left by a step aside from a foe beside him (the crab of 1949827: the arena has places of no area in it)
		var beside_foe := hero != null and is_instance_valid(hero) and foes.any(func(p): return (p as Vector3).distance_to(hero.position) < Rules.num("quests.fight_left_from", 32.0))
		_post(72, {"level_area": int(a), "foe_elsewhere": beside_foe or not foes.is_empty() and not foes.any(func(p): return a in areas_of.call(p))})
	for a in entered:
		if not (int(a) in areas_now):
			areas_now.append(int(a))
		_post(50, {"level_area": int(a)})
		_post(FIGHT_AREA, {"level_area": int(a)})
	# he comes to the boss's room after the phase has asked for its foes
	if is_inside_tree() and _boss_areas(current).any(func(a): return a in entered):
		var uid := current
		get_tree().create_timer(STAND_IN).timeout.connect(func():
			if uid == current and not _outer_target:
				_want_monsters(uid))


## The small quest `small` stands at `at`, its own marker: a phase that waits for its end and names no marker leads there.
func small_stands(small: int, at: Vector3) -> void:
	_small_at[small] = at
	if phases.has(current) and _small_place(current) != Vector3.INF:
		_find_target(current, _led_now)


var _small_at := {}      # small quest -> where it stands in this world
# Where a small quest stands whose end (event 41) the phase still waits for; INF: none.
func _small_place(uid: int) -> Vector3:
	for cs in phases[uid].get("arCallbackSets", []) if not _small_at.is_empty() else []:
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			if int(mm.get("eEventType", -1)) != 41 or int(counts.get(int(cb.dwUID), 0)) >= int(cb.get("nNeeded", 1)):
				continue
			for f in mm.get("arEventFilters", []):
				for pf in f.get("pMessageFilter", []):
					if pf is Dictionary and pf.has("snoQuest") and _small_at.has(_sno(pf.snoQuest)):
						return _small_at[_sno(pf.snoQuest)]
	return Vector3.INF


## The level areas whose volumes the tiles of this world hold; null in a world of a fixed layout.
var tile_areas = null

# A dungeon's level areas "_A".."_D" and "_Boss" are parts of the way the game's server gives the tiles it lays; the tiles hold
# no volume of them (quest 577793, phase 71). OURS: the one the phase waits for is entered where the phase's own place is.
func _at_unplaced_area(cb: Dictionary, at: Vector3) -> bool:
	if _outer_target or target == Vector3.INF or target_world != world or _goes_on_in(current) > 0 or (_sno(cb.get("snoWorld")) > 0 and _sno(cb.get("snoWorld")) != world):
		return false
	if at.distance_to(target) > Rules.num("quests.area_unplaced_reach", 8.0):
		return false
	for f in cb.get("tScriptMessageMap", {}).get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			var area: int = _sno(pf.get("snoLevelArea")) if pf is Dictionary else -1
			if area > 0 and not (area in areas_now) and not (area in tile_areas) and not area_spots.has(area):
				print("quest: phase %d: level area %d has no volume here, entered at the phase's place (OURS)" % [current, area])
				_post(50, {"level_area": area})
				return true
	return false


# In the open world the place a phase keeps may lie outside the level area it waits for: "enter the Wailing Hills" (523697,
# phase 208) keeps the dungeon's door, in the Dead Valley; the area of 752911 on its scenes' own grids begins 5 m off, but
# behind a rock, and the way there goes round. There the hero goes on to the nearest place of the area one can walk to
# (OURS); where nothing of it lies within area_way's reach the area is entered where he stands (OURS).
## The level areas the phase waits to be entered.
func areas_awaited() -> Array:
	var out := []
	for cs in phases.get(current, {}).get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			for f in (mm.get("arEventFilters", []) if int(mm.get("eEventType", -1)) == 50 and int(counts.get(int(cb.dwUID), 0)) == 0 else []):
				for pf in f.get("pMessageFilter", []):
					var area: int = _sno(pf.get("snoLevelArea")) if pf is Dictionary else -1
					if area > 0 and not (area in out):
						out.append(area)
	return out


var area_way := Callable()      # (level area, from) -> the place, INF for none (the prologue's; it takes some frames)
var _area_looked := false
func _on_to_area(cb: Dictionary, at: Vector3) -> void:
	if _area_looked or not _target_kept or target == Vector3.INF or target_world != world or not area_way.is_valid() \
			or at.distance_to(target) > Rules.num("quests.area_unplaced_reach", 8.0):
		return
	for f in cb.get("tScriptMessageMap", {}).get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			var area: int = _sno(pf.get("snoLevelArea")) if pf is Dictionary else -1
			if area <= 0 or area in areas_now:
				continue
			_area_looked = true
			var uid := current
			await get_tree().create_timer(Rules.num("quests.area_unread_wait", 5.0)).timeout      # (the ground round him is read meanwhile)
			if uid != current or not _target_kept or area in areas_now:
				return
			var to: Vector3 = await area_way.call(area, at)
			if uid != current or area in areas_now:
				return
			if to == Vector3.INF:
				print("quest: phase %d: level area %d is nowhere near, entered at the phase's place (OURS)" % [uid, area])
				_post(50, {"level_area": area})
				return
			target = to
			_target_kept = false
			print("quest: phase %d: level area %d is gone to at %s, %.0f m from the place the phase keeps" % [uid, area, to.snapped(Vector3.ONE * 0.1), to.distance_to(at)])
			return


## The actors the quest has follow the hero: those its events 91 name (QuestPhase 217 of 577793: NPC_QST_Neyrelle_Follower).
func followers() -> Array:
	var out := []
	for uid in phases:
		for cs in phases[uid].get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) == 91 and _actor_of(cb) > 0 and not (_actor_of(cb) in out):
					out.append(_actor_of(cb))
	return out


## The volumes of level areas read as the hero walks: the one the phase waits for, once it is among them, is where the
## phase is, more exact than the place it keeps.
var _areas_told := 0
func areas_known(volumes: Array) -> void:
	if volumes.size() == _areas_told:
		return
	_areas_told = volumes.size()
	for v in volumes:
		if not area_spots.has(int(v.level_area)):
			area_spots[int(v.level_area)] = v.position
	if not _target_kept or not phases.has(current):
		return
	for cs in phases[current].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			for f in (mm.get("arEventFilters", []) if int(mm.get("eEventType", -1)) == 50 else []):
				for pf in f.get("pMessageFilter", []):
					if pf is Dictionary and pf.has("snoLevelArea") and area_spots.has(_sno(pf.snoLevelArea)):
						_target_kept = false
						target = area_spots[_sno(pf.snoLevelArea)]
						print("quest: the level area %d the phase waits for lies at %s" % [_sno(pf.snoLevelArea), target.snapped(Vector3.ONE * 0.1)])
						return


## The other world the phase leads to, -1 when it is this one or none.
func world_ahead() -> int:
	if not phases.has(current):
		return -1
	var w := _wanted_world(current)
	if w <= 0:
		w = _world_of(current)
	if w <= 0:
		w = _goes_on_in(current)
	return w if w > 0 and w != world else -1


## The world to go to first on the way to world_ahead(): that of the ways given ([world, ...]) it can be reached by at once,
## else the one the phase's own callbacks lie in (their snoWorld), from which the way there goes on.
func world_by(ways: Array) -> int:
	var w := world_ahead()
	if w <= 0 or w in ways:
		return w
	var by := _goes_on_in(current)
	return by if by > 0 and by in ways else w


# The other world in which lies all that leads on from the phase, whatever words on the way are still open here (1478570 phase
# 131: Eru at a mark beside the stairs leads nowhere, Eru at the group 0x85c138a7 of the world below leads on).
func _goes_on_in(uid: int) -> int:
	var sets: Array = phases[uid].get("arCallbackSets", [])
	if sets.all(func(cs): return (cs.get("ptLink", []) as Array).is_empty()):
		return -1
	var w := all_in_another(sets, counts, world)
	return -1 if _refused.has(w) else w


## The ways into other worlds read as the hero walks: a phase that waits for a world entered (event 49) leads to the
## one of that world. Of several the nearest (the list is as the chunks were read: the eye he had just come out of stood beside him,
## and 2401841 phase 424 led him to another 3 km away); one half as far that is read later takes its place.
var _way_shown := [-1, Vector3.INF]      # [phase, the way it leads to]
func portals_known(ways: Array) -> void:
	if not phases.has(current):
		return
	var by_way: bool = _way_shown[0] == current and target == _way_shown[1]
	if not (_target_kept or target == Vector3.INF or _target_aside or by_way):
		return
	var w := world_ahead()
	if w <= 0:
		return
	var here: Vector3 = hero.position if hero != null and is_instance_valid(hero) else Vector3.ZERO
	var its := ways.filter(func(x): return int(x.world) == w)
	its.sort_custom(func(x, y): return here.distance_squared_to(x.position) < here.distance_squared_to(y.position))
	for p in its.slice(0, 1):
		if not by_way or here.distance_to(p.position) < here.distance_to(target) * 0.5:
			_way_shown = [current, p.position]
			_target_kept = false
			_target_aside = false
			target_key = ""
			target = p.position
			if tile_areas == null:      # it lies in the world that stands, maybe in a chunk not read yet: hero.gd takes the far way
				target_world = world
			print("quest: the way into world %d the phase waits for lies at %s (of %d, %s:%s)" % [w, target.snapped(Vector3.ONE * 0.1), its.size(), str(p.get("set", "?")), str(p.get("id", "?"))])
			return


# Where the foes the phase waits for (a kill, event 0, of a named actor) stand, those alive.
func _awaited_foes() -> Array:
	var out := []
	var amb = hero.get("ambient") if hero != null and is_instance_valid(hero) else null
	if amb == null or not is_instance_valid(amb) or not phases.has(current):
		return out
	for cs in phases[current].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) != 0:
				continue
			var actor := _actor_of(cb)
			for a in (amb.actors if actor > 0 else []):
				if int(a.get("actor", -1)) == actor and not a.get("dead", false) and a.get("node") != null and is_instance_valid(a.node):
					out.append(a.node.position)
	return out


## Whether the phase waits for a death that may be this actor's, and it fell (at `when`) before the phase began: it is wanted
## alive again (felled.gd). A kill that names no actor (a family, a group) may be anyone's.
const Felled = preload("res://viewer/felled.gd")
var _phase_since := 0.0
func asks_death_of(actor: int, when: float) -> bool:
	if when >= _phase_since:
		return false
	for cs in phases.get(current, {}).get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var type := int(cb.get("tScriptMessageMap", {}).get("eEventType", -1))
			if (type == 0 or type in GROUP_FELL) and int(counts.get(int(cb.dwUID), 0)) < int(cb.get("nNeeded", 1)) and _actor_of(cb) in [-1, 0, actor]:
				return true
	return false


const LINE_SAID := 12      # a line of a talk begins: ScriptEventParamConversation and the line's dwNodeID as a ScriptEventParamDWORD (12 callbacks; one has 0, a line of none: any)
const OF_CRAFT := {"snoAchievement": "achievement", "snoCrafter": "crafter", "snoItemType": "item_type", "snoRecipe": "recipe"}      # events 28, 24 and 97 (side_play.gd tells them)
func _matches(mm: Dictionary, params: Dictionary) -> bool:
	# Event 72 (a level area left) that names no area: the phases that wait for it are fights (61 of the 91 uses in the
	# chains' quests name the fight's own area, most a boss's), so it is the area of the fight that is left. An area the
	# awaited foe does not stand in is not it (HYPOTHESIS).
	if int(mm.get("eEventType", -1)) == 72 and params.get("foe_elsewhere", false) \
			and not (mm.get("arEventFilters", []) as Array).any(func(f): return (f.get("pMessageFilter", []) as Array).any(func(pf): return pf is Dictionary and pf.has("snoLevelArea"))):
		return false
	for f in mm.get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			if not (pf is Dictionary):
				continue
			if pf.has("tMarkerHandle") and int(pf.get("eParamType", 0)) == 34 and _key(pf.tMarkerHandle) != params.get("marker", "") \
					and not (params.has("who") and params.who == _key(pf.tMarkerHandle)):
				return false
			if pf.has("snoLevelArea") and _sno(pf.snoLevelArea) != int(params.get("level_area", -2)):
				return false
			# ScriptEventParamWorld (event 49, "entered a world"): only where the event names one
			if pf.has("snoWorld") and params.has("world") and _sno(pf.snoWorld) != int(params.world):
				return false
			if pf.has("snoConversation") and _sno(pf.snoConversation) != int(params.get("conversation", -2)):
				return false
			if pf.has("snoActor") and params.has("actor") and _sno(pf.snoActor) != int(params.actor):
				return false
			# a kill may ask for the monster's family (ScriptEventParamMonsterFamilyArchetypeRarity)
			# or for an actor group (ScriptEventParamActorGroup: one of the arActorGroups of the
			# marker that placed the monster, _groups_of)
			if pf.has("snoMonsterFamily") and _sno(pf.snoMonsterFamily) != int(params.get("family", -2)):
				return false
			# (beside the family, where they are named: the kind in it by ActorMonsterData.szArchetype, and the rank; 30 quests)
			if int(pf.get("szArchetype", 0)) != 0 and params.has("archetype") and int(pf.szArchetype) != int(params.archetype) \
					or int(pf.get("eOptionalRarity", -1)) >= 0 and params.has("rarity") and int(pf.eOptionalRarity) != int(params.rarity):
				return false
			if int(mm.get("eEventType", -1)) == LINE_SAID and int(pf.get("dwValue", 0)) > 0 and int(pf.dwValue) != int(params.get("line", -2)):
				return false
			for of in OF_CRAFT:
				if _sno(pf.get(of)) > 0 and _sno(pf[of]) != int(params.get(OF_CRAFT[of], -2)):
					return false
			# (a talk is told by its conversation; the group beside it is of the one who speaks)
			if pf.has("gbidActorGroup") and not (int(mm.get("eEventType", -1)) in [10, 11]) and not (params.get("groups", []) as Array).has(pf.gbidActorGroup):
				return false
			if pf.has("snoItem") and params.has("item") and _sno(pf.snoItem) != int(params.item):
				return false
			if pf.has("snoEffectGroup") and _sno(pf.snoEffectGroup) != int(params.get("effect_group", -2)):
				return false
			if pf.has("snoQuest") and _sno(pf.snoQuest) != int(params.get("quest", -2)):
				return false
			if pf.has("flMaxValue") and params.has("life_range") and [float(pf.get("flMinValue", 0.0)), float(pf.flMaxValue)] != params.life_range:
				return false
			if pf.has("snoSubzone") and not (String((pf.snoSubzone if pf.snoSubzone is Dictionary else {}).get("name", "")) in params.get("zones", [])):
				return false
			# ScriptEventParamMonsterRarity: the rank of the fallen (1515673, phase 67: 4, the stronghold's lord)
			if String(pf.get("__type", "")).ends_with("ParamMonsterRarity") and int(pf.get("eMonsterRarity", -1)) != int(params.get("rarity", -2)):
				return false
			# ScriptEventParamGizmoType: any gizmo of this kind (eActorGizmoType)
			if String(pf.get("__type", "")).ends_with("ParamGizmoType") and int(pf.get("eType", -1)) != int(params.get("gizmo", -2)):
				return false
			if pf.has("szString") and String(pf.szString) != String(params.get("string", "\u0001")):
				return false
	return true


# A monster died (combat.gd): event 0 with its actor, its family (ptMonsterData.snoMonsterFamily)
# and the actor groups of the marker that placed it.
# A kill reads records (the marker set of the actor's groups, once a set): while the loading
# thread reads the game's files the kill waits and is posted the moment that thread's job ends
# (Game.busy_changed, emitted before the next job starts): the storage is one for both.
var _kills_waiting: Array = []
func _on_killed(a: Dictionary) -> void:
	if Game.busy:
		_kills_waiting.append(a)
		if not Game.busy_changed.is_connected(_kills_now):
			Game.busy_changed.connect(_kills_now)
		return
	_kill_posted(a)


func _kills_now(is_busy: bool) -> void:
	if is_busy:
		return
	var waiting := _kills_waiting
	_kills_waiting = []
	for a in waiting:
		_kill_posted(a)


func _kill_posted(a: Dictionary) -> void:
	var actor := int(a.get("actor", -1))
	_reputation_for("snoMonsterActor", actor)   # a kill some reputation counts
	if a.has("rarity"):
		_reputation_for("eMonsterRarity", int(a.rarity))
	var family := -1
	var kind := 0
	if hero != null and hero.get("combat") != null:
		family = int(hero.combat.monster(actor).get("family", -1))
		kind = int(hero.combat.monster(actor).get("archetype", 0))
	var groups := _groups_of(a)
	if is_instance_valid(a.get("node")):
		var stood: Vector3 = a.get("marker_at", (a.node as Node3D).position)   # (a foe who is a piece of his prefab, W3f: his marker's place)
		_foes_gone[actor] = _foes_gone.get(actor, []) + [stood]
		_foe_marker_fell(actor, stood)
		_spawner_fell(a)
	var phase_was := current
	if _waits_for(ATTACKED):      # (felled by one blow: he was attacked too)
		_post(ATTACKED, {"actor": actor, "groups": groups, "marker": _placed_by(a)})
	if _waits_for(LIFE_WITHIN):
		_life_fell(a, {"actor": actor, "groups": groups, "marker": _placed_by(a)})
	# the rank a spawner gave him (eSpawnMonsterRarity), else his own record's (eOverriddenMonsterRarity)
	var rank := int(a.get("rarity", 0))
	if rank <= 0 and hero != null and hero.get("combat") != null:
		rank = int(hero.combat.monster(actor).get("rarity", 0))
	var fell := {"actor": actor, "family": family, "archetype": kind, "rarity": rank, "groups": groups, "marker": _placed_by(a),
			"spawner": "%d:%d" % [a.spawn_marker[0], a.spawn_marker[1]] if a.has("spawn_marker") else ""}
	_post(0, fell)
	if current == phase_was:
		_post(SLAIN, fell)
	if current == phase_was and is_instance_valid(a.get("node")):
		_broken_used(actor, a.get("marker_at", (a.node as Node3D).position))
	if current != phase_was and current >= 0:
		_hand_items()     # what the fallen one had on him: the jailer's key
	if current == phase_was and current >= 0 and markers.has(target_key) and int(markers[target_key].get("sno", -1)) == actor:
		_find_target(current, _led_now)   # the next one
	for g in groups:
		var left := group_living(g).filter(func(o): return o != a)
		if left.all(_beyond_harm):
			print("quest: the group %s has fallen" % str(g))
			for o in left:
				if o.get("spawner", 0) != 0 and hero.ambient.has_method("take_out"):
					print("quest: %d, whom nobody could fell, goes with them" % int(o.actor))
					hero.ambient.take_out(o)
			_groups_fallen[g] = true
			var before := current
			for ty in GROUP_FELL:
				_post(ty, {"groups": [g]})
			if current != before and current >= 0:
				_hand_items()
	if current == phase_was:
		_boss_fell(a)


# Event 92: the boss of a level area is beaten (HYPOTHESIS: 5 of its 7 uses in the quests read name an area whose
# name ends in "_Boss"; a kill of the boss beside it names the event's callback, field 9c1ea4f, as those of event 42 do).
# Told for the areas the hero stands in, once the last boss alive there has fallen.
const BOSS_BEATEN := 92
const RANK_BOSS := 4      # ptMonsterData.eOverriddenMonsterRarity of a boss
func _is_boss(a: Dictionary) -> bool:
	var actor := int(a.get("actor", -1))
	if hero != null and hero.get("combat") != null and int(hero.combat.monster(actor).get("rarity", 0)) == RANK_BOSS:
		return true
	for cs in phases.get(current, {}).get("arCallbackSets", []):
		var all: Array = cs.get("arCallbacks", [])
		for cb in all:
			if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) == 0 and _actor_of(cb) == actor and int(cb.get("unk_9c1ea4f", 0)) > 0 \
					and all.any(func(c): return int(c.dwUID) == int(cb.unk_9c1ea4f) and int(c.get("tScriptMessageMap", {}).get("eEventType", -1)) == BOSS_BEATEN):
				return true
	return false


func _boss_fell(a: Dictionary) -> void:
	if not _is_boss(a):
		return
	var amb = hero.get("ambient") if hero != null else null
	for o in (amb.actors if amb != null and is_instance_valid(amb) else []):
		if o != a and not o.get("dead", false) and not o.get("held", false) and is_instance_valid(o.get("node")) and (o.node as Node3D).visible and _is_boss(o):
			return
	var was := current
	var areas := areas_now.duplicate()
	if not (level_area in areas):
		areas.append(level_area)
	# OURS, as _at_unplaced_area: an area this world of tiles has no volume of is where the boss fell
	if tile_areas is Array:
		for cs in phases.get(current, {}).get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				var mm: Dictionary = cb.get("tScriptMessageMap", {})
				for f in (mm.get("arEventFilters", []) if int(mm.get("eEventType", -1)) == BOSS_BEATEN else []):
					for pf in f.get("pMessageFilter", []):
						var area: int = _sno(pf.get("snoLevelArea")) if pf is Dictionary else -1
						if area > 0 and not (area in areas) and not (area in tile_areas) and not area_spots.has(area):
							areas.append(area)
	print("quest: the boss %d is beaten, in the areas %s" % [int(a.get("actor", -1)), areas])
	for area in areas:
		if current == was:
			_post(BOSS_BEATEN, {"level_area": int(area), "world": world})


# The actor groups of a scene actor: MarkerActorData.ptServerData[0].arActorGroups of the marker
# that placed it (the same "0x..." ids a quest's ScriptEventParamActorGroup.gbidActorGroup names,
# rows of the ActorGroup tables). The scene's actors do not carry their marker, so it is found
# again: the marker of the actor's own record nearest to where the actor was placed, no farther
# than MARKER_OF_ACTOR. Its set's record is read once, when a kill there first asks.
# ours (rules.gd fight.marker_of_actor): m between an actor's place and the marker that placed it, at most
var MARKER_OF_ACTOR: float:
	get: return Rules.num("fight.marker_of_actor", 1.0)
var _set_groups := {}   # marker set -> {marker nID -> arActorGroups}
func _groups_of(a: Dictionary) -> Array:
	if a.get("groups") is Array and not (a.groups as Array).is_empty():   # put out by a spawner, or with a prefab
		return a.groups
	var best := _placed_by(a)
	if best == "":
		return []
	var set_id := int(best.get_slice(":", 0))
	if set_id <= 0:
		return []     # put down by a rule of ours, by no record
	if not _set_groups.has(set_id):
		var by_id := {}
		_storage_now()
		var rec = JSON.parse_string(storage.record_json(set_id))
		if rec is Dictionary:
			for mk in rec.get("tMarkerSet", []):
				var base = mk.get("ptBase") if mk is Dictionary else null
				if not (base is Array) or base.is_empty() or not (base[0] is Dictionary):
					continue
				var server = base[0].get("ptServerData")
				if server is Array and not server.is_empty() and server[0] is Dictionary and server[0].get("arActorGroups") is Array \
						and not (server[0].arActorGroups as Array).is_empty():
					by_id[int(mk.get("nID", -1))] = server[0].arActorGroups
		_set_groups[set_id] = by_id
	return _set_groups[set_id].get(int(best.get_slice(":", 1)), [])


# The markers with an actor, by him: thousands stand in a world, and each blow, each foe looked at asks for his own. Made anew
# when there are more or fewer of them, or after a second (ours).
var _by_actor := {}
var _by_actor_many := -1
var _by_actor_till := 0
func _marks_with(actor: int) -> Array:
	var now := Time.get_ticks_msec()
	if markers.size() != _by_actor_many or now >= _by_actor_till:
		_by_actor_many = markers.size()
		_by_actor_till = now + 1000
		_by_actor = {}
		for k in markers:
			(_by_actor.get_or_add(int(markers[k].get("sno", -1)), []) as Array).append(k)
	return _by_actor.get(actor, [])


# The marker that placed a scene actor, "set:id" ("" when none is near enough): a kill may ask for it by name
# (event 0 with a MarkerHandle: the weak wall of Guulrahn's jail, quest 449298 phase 149).
func _placed_by(a: Dictionary) -> String:
	if a.has("marker_key") and markers.has(a.marker_key) and is_instance_valid(a.get("node")):      # one of a party, wherever he went
		return a.marker_key
	var actor := int(a.get("actor", -1))
	if actor <= 0 or not is_instance_valid(a.get("node")):
		return ""
	var at: Vector3 = (a.node as Node3D).position
	if a.has("marker_at"):
		at = a.marker_at
	elif a.get("fight") is Dictionary and a.fight.get("born") is Vector3:   # (its "home" may have changed: one with no way back)
		at = a.fight.born
	elif a.get("home") is Vector3:
		at = a.home
	var best := ""
	var best_d := MARKER_OF_ACTOR
	for k in _marks_with(actor):
		if not markers.has(k) or int(markers[k].get("sno", -1)) != actor:
			continue
		var d := (markers[k].position as Vector3).distance_to(at)
		if d <= best_d:
			best_d = d
			best = String(k)
	return best


# Where those a foe calls come out: the spawners its marker is linked to (monster_casts.gd). [] while its set is being read.
var _set_spawners := {}   # marker set -> {marker nID -> [spawners' nIDs]}
func called_places(a: Dictionary) -> Array:
	var own := _placed_by(a)
	var ms := int(own.get_slice(":", 0)) if own != "" else 0
	if ms <= 0:
		return []
	if not _set_spawners.has(ms):
		_set_spawners[ms] = {}
		var st = storage
		Game.run_soon(self, func():
				var r = JSON.parse_string(st.record_json(ms))
				return preload("res://viewer/monster_casts.gd").spawner_links(r) if r is Dictionary else {},
			func(got): _set_spawners[ms] = got if got is Dictionary else {})
	return _set_spawners[ms].get(int(own.get_slice(":", 1)), []).map(func(n): return "%d:%d" % [ms, n]).filter(func(k): return markers.has(k)).map(func(k): return markers[k].position)


# The hero used an actor (a click, then the walk to it).
#  - An interaction the phase waits for (event 32 at the marker the actor stands on) is done at once.
#  - A person: the talks on offer (_talks_of). One starts at once; several are put to the player as
#    a list (`choices`), and the one picked comes back through pick().
var uses_waiting := 0       # uses not told to the quest yet (a portal takes him away only after)

func _on_interacted(a: Dictionary) -> void:
	uses_waiting += 1
	var stood: Vector3 = (a.node as Node3D).position if is_instance_valid(a.get("node")) else Vector3.INF      # (a gate sinks, a prop falls, while the worker is waited for)
	await _storage_free()   # not beside the worker: waits a frame at a time, no stall
	uses_waiting -= 1
	if talking or not is_instance_valid(a.get("node")):
		print("quest: the use of actor %d is not heard (%s)" % [int(a.get("actor", -1)), "a talk goes on" if talking else "it is gone"])
		return
	var pos: Vector3 = (a.node as Node3D).position
	var sign_text := SignPanel.text_of(storage, int(a.get("actor", -1)))
	if sign_text != "":
		print("quest: the player reads the sign %d" % int(a.actor))
		sign_read.emit(a.node, sign_text)
	if current >= 0:
		for cs in phases[current].get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				var mm: Dictionary = cb.get("tScriptMessageMap", {})
				var mk := _marker_of(cb)
				if not (int(mm.get("eEventType", -1)) in USES or gives_item(phases[current], cb)) or not stands_at(a, mk, stood) or not allowed(cb):
					continue
				if int(counts.get(int(cb.dwUID), 0)) < maxi(1, int(cb.get("nNeeded", 1))):      # (a wheel to be turned three times: 589392, phase 108)
					print("quest: the player interacted with %s" % String(markers[mk].name))
					_hand_items()
					_post(int(mm.eEventType), {"actor": _actor_of(cb), "marker": mk, "groups": _place_groups(cb)})
					return
	if _names_kind():      # any gizmo of a kind (ScriptEventParamGizmoType): told with its own
		var rec = JSON.parse_string(storage.record_json(int(a.get("actor", -1))))
		var kind := int(rec.get("eActorGizmoType", -1)) if rec is Dictionary else -1
		var was := current
		if kind >= 0:
			_post(32, {"actor": int(a.get("actor", -1)), "gizmo": kind, "marker": _placed_by(a), "groups": _groups_of(a)})
		if current != was:
			return
	if awaited_end(phases.get(current, {}), counts, _passing):
		print("quest: conversation %d is heard out first" % _passing)
		return
	var on_offer := _talks_of(a)
	# a person of service (vendors.gd) opens its screen (ui_vendor.gd), unless a talk of a quest
	# waits with them
	if vendors != null and shop != null and vendors.category(int(a.get("actor", -1))) != "" and not on_offer.any(func(o): return bool(o.quest)):
		if shop.open_for(a.node as Node3D, hero, int(a.actor)):
			print("quest: the player uses the service of actor %d (%s)" % [int(a.actor), vendors.kind(int(a.actor))])
			return
	if on_offer.is_empty():
		return
	if on_offer.size() == 1:
		print("quest: the player talks to actor %d: conversation %d" % [int(a.get("actor", -1)), int(on_offer[0].conv)])
		_talk(int(on_offer[0].conv), String(on_offer[0].marker))
		return
	var labels := []
	var convs := []
	_picked_marker.clear()
	for o in on_offer:
		convs.append(int(o.conv))
		_picked_marker[int(o.conv)] = String(o.marker)
		labels.append({"text": _label(int(o.conv)), "quest": bool(o.quest), "heard": heard.has(int(o.conv))})
	print("quest: actor %d offers %d talks: %s" % [int(a.get("actor", -1)), convs.size(), str(convs)])
	_choice_of = a.node
	choices.emit(GameText.plain(String(storage.text(int(a.actor), "Name"))), labels, convs)


# For checks: who offers which talks as a phase starts (the log's "quest: phase N: ... offers"). LOG_MS a frame (ours): all the
# things of Hell asked at once held the picture for up to 0.49 s at each phase.
const LOG_MS := 2.0
func _log_offers(uid: int) -> void:
	await _storage_free()   # not beside the worker: waits a frame at a time, no stall
	var amb = hero.get("ambient") if hero != null else null
	if amb == null or not is_instance_valid(amb):
		return
	var until := Time.get_ticks_usec() + int(LOG_MS * 1000.0)
	for a in amb.actors.duplicate():
		if Time.get_ticks_usec() >= until:
			await get_tree().process_frame
			await _storage_free()
			if current != uid:
				return
			until = Time.get_ticks_usec() + int(LOG_MS * 1000.0)
		if a.get("player") == null or not is_instance_valid(a.get("node")) or not (a.node as Node3D).visible:
			continue
		var on_offer := _talks_of(a)
		if on_offer.is_empty():
			continue
		var parts := []
		for o in on_offer:
			parts.append("%d%s \"%s\"" % [int(o.conv), " (quest)" if o.quest else "", _label(int(o.conv)).left(40)])
		print("quest: phase %d: %s offers %s" % [uid, String(storage.sno_info(int(a.actor)).get("name", a.actor)), ", ".join(parts)])


# The talks a person offers now, the quest's first: [{conv, marker, quest}].
#  - The quest's: a callback of the current phase waiting for a conversation to end (event 11,
#    tScriptMessageMap.arEventFilters: snoConversation and the tMarkerHandle of the one to talk to),
#    while the actor stands on that marker and the conversation has not been had. The phase is the
#    whole gate: the conversation's own record has none (ConversationDefinition.tRequirementsToBeActive
#    holds seasons only, its lines' snoCondition are empty in every talk of the prologue).
#  - The person's own (talks.gd): the conversations of the actor's or its marker's list, while the
#    list's conditions hold at the quests' present state. A person the quest is walking somewhere
#    offers none (ours).
# ours (rule talks.at_marker): m within which an actor stands on a marker (the stocks' monk is 0.9 m from Oswen)
var AT_MARKER: float:
	get: return Rules.num("talks.at_marker", 0.3)
# ours (rule talks.own_marker): the same for the very actor the marker places: a gate's middle is 0.36 m from its marker
var OWN_MARKER: float:
	get: return Rules.num("talks.own_marker", 1.0)


## Whether a scene actor stands on the marker `mk` ("set:id").
func stands_at(a: Dictionary, mk: String, at := Vector3.INF) -> bool:
	if not markers.has(mk) or not is_instance_valid(a.get("node")):
		return false
	var own: bool = int(markers[mk].get("sno", -2)) == int(a.get("actor", -1))
	return Reach.apart(at if at != Vector3.INF else (a.node as Node3D).position, markers[mk].position) <= (maxf(OWN_MARKER, AT_MARKER) if own else AT_MARKER)


# Whether a callback names a talk to be had with the one of its marker: a talk's end (11), or its beginning (10) where the phase
# waits for the end of the same talk without telling with whom (1948790 phase 151: 10 at Lorath's marker, 11 of any).
func _talk_asked(uid: int, cb: Dictionary) -> bool:
	var type := int(cb.get("tScriptMessageMap", {}).get("eEventType", -1))
	if type != 10:
		return type == 11
	var conv := _conv_of(cb)
	var ends := []
	for cs in phases[uid].get("arCallbackSets", []):
		for c in cs.get("arCallbacks", []):
			if int(c.get("tScriptMessageMap", {}).get("eEventType", -1)) == 11 and _conv_of(c) == conv:
				ends.append(c)
	return conv > 0 and not ends.is_empty() and ends.all(func(c): return _marker_of(c) == "" and _actor_of(c) <= 0)


# A talk with one who goes with the hero, told by his actor alone (809146 phase 145, Donan at the tomb: event 11, no marker):
# it is had where he stands, once he is not on his way to a place any more. The quest's mark is over him.
func _talks_as_follower(a: Dictionary, cb: Dictionary) -> bool:
	var who := int(a.get("actor", -1))
	return who > 0 and a.get("with_hero", false) and _marker_of(cb) == "" and _actor_of(cb) == who and not walking_there.has(who) and not (errands().has(who))


var _follower_spot := Vector3.INF      # where he stood when the talk's place was last set
func _follower_talk_spot() -> void:
	var at := Vector3.INF
	if current >= 0 and phases.has(current) and not talking and not followers_named().is_empty() and hero != null and is_instance_valid(hero) and hero.get("ambient") != null and is_instance_valid(hero.ambient):
		for cs in phases[current].get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) != 11 or _marker_of(cb) != "" or int(counts.get(int(cb.dwUID), 0)) > 0 or not (_actor_of(cb) in followers_named()):
					continue
				for a in hero.ambient.actors:
					if a.get("with_hero", false) and is_instance_valid(a.get("node")) and (a.node as Node3D).visible and _talks_as_follower(a, cb) and allowed(cb):
						at = (a.node as Node3D).position
	if at == _follower_spot and (at == Vector3.INF or at in hero.talk_spots):      # (the spots are set anew as the phase's target moves on)
		return
	if _follower_spot == Vector3.INF:
		print("quest: phase %d: the talk is with one who goes with the hero, at %s" % [current, at.snapped(Vector3.ONE * 0.1)])
	hero.talk_spots = (hero.talk_spots as Array).filter(func(s): return s != _follower_spot) + ([at] if at != Vector3.INF else [])
	indicators = indicators.filter(func(s): return s != _follower_spot) + ([at] if at != Vector3.INF else [])
	if at != Vector3.INF:
		target = at
		target_world = world
	_follower_spot = at


func _talks_of(a: Dictionary) -> Array:
	var out := []
	if not is_instance_valid(a.get("node")):
		return out
	var pos: Vector3 = (a.node as Node3D).position
	if current >= 0:
		for cs in phases[current].get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				var mm: Dictionary = cb.get("tScriptMessageMap", {})
				var mk := _marker_of(cb)
				if not _talk_asked(current, cb) or not (stands_at(a, mk) or _talks_as_follower(a, cb)) or not allowed(cb):
					continue
				for f in mm.get("arEventFilters", []):
					for pf in f.get("pMessageFilter", []):
						if pf is Dictionary and pf.has("snoConversation") and not talked.has(_sno(pf.snoConversation)):
							out.append({"conv": _sno(pf.snoConversation), "marker": mk, "quest": true})
	if side != null:
		out.append_array(side.talks_at(pos))
	if offers != null:
		out.append_array(offers.talks_at(self, a))
	if talks != null and not a.get("leading", false) and not a.get("dead", false):
		for conv in talks.of_actor(int(a.get("actor", -1))):
			var have := false
			for o in out:
				if int(o.conv) == int(conv):
					have = true
			if not have:
				out.append({"conv": int(conv), "marker": "", "quest": false})
	return out


# A talk's entry in a person's list: the conversation's MenuLabel text; ours when it has none: its
# first line.
func _label(conv: int) -> String:
	_storage_now()
	var label: String = GameText.plain(talks.menu_label(conv)) if talks != null else ""
	if label != "":
		return label
	var c = JSON.parse_string(storage.record_json(conv))
	var t: Dictionary = storage.texts(conv)
	for n in (c.get("arRootNodes", []) if c is Dictionary else []):
		for ln: Dictionary in _lines(n):
			if label == "":
				label = GameText.plain(_line_text(t, int(ln.get("dwNodeID", -1)), false), {"female": female})
	return label if label != "" else str(conv)


# The quest goes, and with it who looks whether the hero still stands by the person whose talks are listed: the list
# goes too (it stood on the screen all the way to the next quest's town).
func _exit_tree() -> void:
	_states_over()
	if _choice_of != null:
		_choice_of = null
		choices.emit("", [], [])


# ---- QD4m: a callback's own condition, and events the runner sees for itself ----

var progress := Callable()      # -> the quests' progress as the conditions ask for it (the prologue's); else this quest's alone
var more_facts := Callable()    # -> what else they may ask of the hero and the world (play_facts.gd; the prologue's)
var _more := {}
var _more_at := -1000
var zones := Callable()         # -> names of the subzones the hero stands in (the prologue's)
var _allowed_now := {}          # callback -> [msec, whether its condition let it count]

## Whether the callback's own condition lets it count now; what cannot be told does (quest_conditions.gd).
func allowed(cb: Dictionary) -> bool:
	var c := Conditions.of(cb)
	if c <= 0:
		return true
	var uid := int(cb.get("dwUID", -1))
	var had: Array = _allowed_now.get(uid, [])
	if not had.is_empty() and Time.get_ticks_msec() - int(had[0]) < 250:
		return had[1]
	var yes: bool = Conditions.holds(c, _facts_of_play()) != false
	if had.is_empty() or bool(had[1]) != yes:
		print("quest: phase %d: callback %d %s (condition %d)" % [current, uid, "may count" if yes else "does not count", c])
	_allowed_now[uid] = [Time.get_ticks_msec(), yes]
	return yes


# What a condition may ask for as the play stands (quest_conditions.gd).
func _facts_of_play() -> Dictionary:
	# (the bag, the achievements and the rest are gathered anew at most each quarter of a second, as the answers are: allowed)
	if more_facts.is_valid() and Time.get_ticks_msec() - _more_at >= 250:
		_more = more_facts.call()
		_more_at = Time.get_ticks_msec()
	var facts := _more.duplicate()
	facts.merge({"world": world, "progress": progress.call(current) if progress.is_valid() else {quest_id: [2, current, counts]}}, true)
	var beside = get("main")      # (a small quest: the quests stand as the main one's play has them)
	if beside != null and is_instance_valid(beside) and beside.progress.is_valid():
		facts.merge(beside._facts_of_play(), true)
		facts["world"] = world
		facts.progress[quest_id] = [2, current, counts]
	if hero != null and is_instance_valid(hero) and float(hero.get("life_max") if hero.get("life_max") != null else 0.0) > 0.0:
		facts["life"] = float(hero.life) / float(hero.life_max)
	if items != null and items.has_method("class_index"):
		facts["class"] = int(items.class_index(inventory.class_sno if inventory != null and inventory.get("class_sno") != null else -1))
	var hired: Dictionary = Mercenaries.facts()
	if not hired.is_empty():
		facts["mercenaries"] = hired
	return facts


func _waits_for(type: int) -> bool:
	return phases.has(current) and phases[current].get("arCallbackSets", []).any(func(cs): return cs.get("arCallbacks", []).any(func(cb):
		return int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) == type and int(counts.get(int(cb.dwUID), 0)) < int(cb.get("nNeeded", 1))))


func _names_kind() -> bool:
	return phases.has(current) and phases[current].get("arCallbackSets", []).any(func(cs): return cs.get("arCallbacks", []).any(func(cb):
		return int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) == 32 and (cb.tScriptMessageMap.get("arEventFilters", []) as Array).any(func(f):
			return (f.get("pMessageFilter", []) as Array).any(func(pf): return pf is Dictionary and String(pf.get("__type", "")).ends_with("ParamGizmoType")))))


# HYPOTHESES, from the filters each event carries and from the ways out that stand beside it:
#   2   an actor, a group or the one of a marker is attacked (beside a trigger of the same way on: 535877 phase 137)
#   8   an actor's life comes within flMinValue to flMaxValue per cent (73 in the chains' quests: of one boss 0 to
#       75, 50 and 25, or 60 to 80 and 25 to 40; only 7 lead on)
#   43  the person of a marker has ended his way (Eru to be followed, 1478574 phase 59, beside "448 comes to 461")
#   53  the hero is not, or no longer, within a marker's reach (52 turned round). OURS: one who was never within has left too
#   71  the area of a boss's fight is entered (World, LevelArea ..._BossArena, beside its trigger; 72 is the area left)
#   75  the hero comes into a subzone (525526 phase 0, "go to Firebreak Manor": Scos_Estate)
const ATTACKED := 2
const LIFE_WITHIN := 8
const WALK_ENDED := 43
const LEFT_MARKER := 53
const POWER_USED := 57
const FIGHT_AREA := 71
const INTO_ZONE := 75
var _life_told := {}      # [who, range] -> told in this phase
var _life_was := {}       # the same -> his life in per cent when last looked at
var _floored := []        # those whose life this phase holds up

# Four times a second: those of these events that are a state of the world. True when the phase went on by one.
func _looked() -> bool:
	var uid := current
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var type := int(cb.get("tScriptMessageMap", {}).get("eEventType", -1))
			if not (type in [ATTACKED, LIFE_WITHIN, LEFT_MARKER, INTO_ZONE]) or int(counts.get(int(cb.dwUID), 0)) >= int(cb.get("nNeeded", 1)) or not allowed(cb):
				continue
			match type:
				INTO_ZONE:
					if zones.is_valid():
						_post(type, {"zones": zones.call()})
				LEFT_MARKER:
					_look_left(cb)
				_:
					var calls: bool = type == LIFE_WITHIN and life_calls_talk(phases[uid], cs)
					_look_life(type, cb, calls or not (cs.get("ptLink", []) as Array).is_empty() or life_before_message(phases[uid], cb), calls)
			if current != uid:
				return true
	return false


func _look_left(cb: Dictionary) -> void:
	var mk := _marker_of(cb)
	if not markers.has(mk):
		return
	if not is_at(markers[mk], hero.position):
		_post(LEFT_MARKER, {"marker": mk, "groups": _group_marks.keys().filter(func(g): return mk in _group_marks[g])})


# The living an event of 2 or 8 is about: by actor, by group, or placed by the marker.
func _living(cb: Dictionary) -> Array:
	var amb = hero.get("ambient") if hero != null else null
	if amb == null or not is_instance_valid(amb):
		return []
	for f in cb.tScriptMessageMap.get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			if pf is Dictionary and pf.get("gbidActorGroup") != null:
				return group_living(pf.gbidActorGroup) if not Game.busy else []
	var mk := _marker_of(cb)
	var actor := int(markers[mk].get("sno", -1)) if markers.has(mk) else _actor_of(cb)
	return amb.actors.filter(func(a): return actor > 0 and int(a.get("actor", -1)) == actor and not a.get("dead", false) and not a.get("held", false) \
		and is_instance_valid(a.get("node")) and (not markers.has(mk) or _placed_by(a) == mk))


func _look_life(type: int, cb: Dictionary, leads: bool, calls := false) -> void:
	var range_of := _life_range(cb)
	if type == LIFE_WITHIN and range_of.is_empty():
		return
	# (the hero's own life: 2418726 phase 468)
	if type == LIFE_WITHIN and _of_player(cb):
		if float(hero.get("life_max") if hero.get("life_max") != null else 0.0) > 0.0:
			_told_life(cb, hero.get_instance_id(), 100.0 * float(hero.life) / float(hero.life_max), {})
		return
	for a in _living(cb):
		var whole: float = hero.ambient.life_of(a)
		if whole <= 0.0:
			continue
		var share := 100.0 * float(a.get("life", whole)) / whole
		var who := {"actor": int(a.actor), "groups": a.get("actor_groups", []), "marker": _placed_by(a)}
		var id := (a.node as Object).get_instance_id()
		var was := current
		if type == ATTACKED:
			if share < 100.0 and not _life_told.has([id, ATTACKED]):
				_life_told[[id, ATTACKED]] = true
				_post(type, who)
		else:
			# OURS: he does not fall by a blow that would carry him past what the phase goes on by
			if leads and float(range_of[1]) > 0.0 and float(range_of[1]) < 100.0:
				if share > float(range_of[1]) + 0.01:
					a["life_floor"] = whole * float(range_of[1]) / 100.0
					if not _floored.any(func(o): return is_same(o, a)):
						_floored.append(a)
				else:
					a.erase("life_floor")
					if calls:      # (the scene that follows brings another of him: Urivar_Boss_Bloody after 1478609 phase 51)
						a["called"] = true
			_told_life(cb, id, share, who)
		if current != was:
			return


# QD4zu. Whether `cb` watches the life of one named by his kind (8, in a set that leads nowhere) in a phase that goes on by a
# message: that one is fought down to it and only then the message comes (2401328 phase 60: Rathma's golem at 50 and at 5 of 100,
# "PlayerCompletedSoulSplit", and the talk with him after). OURS, for the game's server sends it. It is so in this one of the 152 quests looked through.
func life_before_message(phase: Dictionary, cb: Dictionary) -> bool:
	if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) != LIFE_WITHIN or _actor_of(cb) <= 0 or _marker_of(cb) != "" or _life_range(cb).is_empty():
		return false
	var message := false
	for cs in phase.get("arCallbackSets", []):
		var leads := not (cs.get("ptLink", []) as Array).is_empty()
		for o in cs.get("arCallbacks", []):
			if leads and int(o.get("dwUID", -1)) == int(cb.get("dwUID", -2)):
				return false
			message = message or leads and int(o.get("tScriptMessageMap", {}).get("eEventType", -1)) == 36
	return message


var _life_said := -1
# Whether the message of set `cs` of phase `uid` says that he left world `w`: it leads to a phase out of which only his entering `w` (49) leads,
# and back to this one (2401841 phase 412 -> 424 "..._PlayerLeftDungeon" -> 412). OURS: it comes once he is elsewhere.
func tells_he_left(uid: int, cs: Dictionary, w: int) -> bool:
	var links: Array = cs.get("ptLink", [])
	return not links.is_empty() and links.all(func(l):
		var sets: Array = phases.get(int(l.get("dwDestinationPhaseUID", -1)), {}).get("arCallbackSets", []).filter(func(s): return not (s.get("ptLink", []) as Array).is_empty())
		return not sets.is_empty() and sets.all(func(s):
			return (s.ptLink as Array).all(func(b): return int(b.get("dwDestinationPhaseUID", -1)) == uid) and not (s.get("arCallbacks", []) as Array).is_empty() \
				and (s.arCallbacks as Array).all(func(cb): return int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) == 49 \
					and (cb.tScriptMessageMap.get("arEventFilters", []) as Array).any(func(f): return (f.get("pMessageFilter", []) as Array).any(func(pf): return pf is Dictionary and _sno(pf.get("snoWorld")) == w)))))


const LIFE_STANDS := 60.0      # OURS: s the message waits for one who does not stand there at all
func _life_waits(uid: int) -> bool:
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			if life_before_message(phases[uid], cb) and int(counts.get(int(cb.dwUID), 0)) < int(cb.get("nNeeded", 1)) and allowed(cb) \
					and (_phase_time < LIFE_STANDS or not _living(cb).is_empty()):
				return true
	return false


# Those fought so whom the quest then has the hero talk to, by their kind, in phase `uid` or before it: they fight no more.
func made_peace(uid: int) -> Array:
	var before := {uid: true}
	var more := true
	while more:
		more = false
		for p in phases:
			if not before.has(p) and phases[p].get("arCallbackSets", []).any(func(cs): return cs.get("ptLink", []).any(func(l): return before.has(int(l.get("dwDestinationPhaseUID", -1))))):
				before[p] = true
				more = true
	var talked_to := {}
	var fought := {}
	for p in before:
		for cs in phases.get(p, {}).get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				if life_before_message(phases[p], cb):
					fought[_actor_of(cb)] = true
				elif int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in [10, 11] and _actor_of(cb) > 0:
					talked_to[_actor_of(cb)] = true
	for cs in phases.get(uid, {}).get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in [0, 2, 8, 45]:
				fought.erase(_actor_of(cb))
	return fought.keys().filter(func(a): return talked_to.has(a))


static func _life_range(cb: Dictionary) -> Array:
	for f in cb.get("tScriptMessageMap", {}).get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			if pf is Dictionary and pf.has("flMaxValue"):
				return [float(pf.get("flMinValue", 0.0)), float(pf.flMaxValue)]
	return []


func _of_player(cb: Dictionary) -> bool:
	return cb.tScriptMessageMap.get("arEventFilters", []).any(func(f): return f.get("pMessageFilter", []).any(func(pf):
		return pf is Dictionary and String(pf.get("__type", "")).ends_with("ParamPlayer")))


# Event 8 is told once for each actor and range in a phase: three of a kind are asked for by one callback (496526 phase 0,
# nNeeded 3), and a boss has several ranges in one phase (574680 phase 52: 60 to 80, 25 to 40). OURS: a range a single blow
# carried him over is told too.
func _told_life(cb: Dictionary, id: int, share: float, who: Dictionary) -> void:
	var r := _life_range(cb)
	var key := [id, r[0], r[1]]
	var before: float = _life_was.get(key, 100.0)
	_life_was[key] = share
	if _life_told.has(key) or share > r[1] + 0.01 or (share < r[0] and before <= r[1]):
		return
	_life_told[key] = true
	var p := who.duplicate()
	p["life_range"] = r
	if _actor_of(cb) in [-1, int(who.get("actor", -1))]:
		print("quest: phase %d: the life of %d is %.1f %%, within %s" % [current, int(who.get("actor", -1)), share, r])
	_post(LIFE_WITHIN, p)


# One that has fallen went through all the ranges below what he had.
func _life_fell(a: Dictionary, who: Dictionary) -> void:
	var uid := current
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			if int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) == LIFE_WITHIN and not _life_range(cb).is_empty() and not _of_player(cb) \
					and is_instance_valid(a.get("node")):
				_told_life(cb, (a.node as Object).get_instance_id(), 0.0, who)
				if current != uid:
					return


func _process(_dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_work(_dt)
	Steps.part("the quest", t0)


const Steps = preload("res://viewer/frame_steps.gd")
var _step_from := Vector3.INF
var _step_phase := -1
func _work(_dt: float) -> void:
	# the installed voice's language, for the lines' lengths: found once, on the worker
	if VoiceLines.language < 0 and not VoiceLines.finding and storage != null:
		var g = get_tree().root.get_node_or_null("Game")
		var st = storage
		if g != null and g.has_method("run") and g.run(func(): return VoiceLines.find_language(st)):
			VoiceLines.finding = true
	elif not _reputations_asked and storage != null and VoiceLines.language >= 0:
		# the reputations' records, once, on the worker (after the language: one job at a time)
		var g2 = get_tree().root.get_node_or_null("Game")
		var st2 = storage
		if g2 != null and g2.has_method("run") and g2.run(func(): return Ledger.read_reputations(st2), func(r): _reputations = r):
			_reputations_asked = true
	_line_again(_dt)
	_lead_again(_dt)
	_parley(_dt)
	_follow_led()
	_follower_talk_spot()
	_path_goes(_dt)
	_folk_come(_dt)
	# the list of a person's talks is taken back when the hero leaves them or another talk begins
	# (CHOICE_LEAVES)
	if _choice_of != null:
		if talking or hero == null or not is_instance_valid(_choice_of) or hero.position.distance_to((_choice_of as Node3D).position) > CHOICE_LEAVES:
			_choice_of = null
			choices.emit("", [], [])
	if current < 0 or hero == null or talking:
		_step_from = Vector3.INF
		return
	var at: Vector3 = hero.position
	# where he was at the last look, in this phase: a trigger he went through between two frames counts (trigger_shape.gd)
	var from := _step_from if _step_phase == current else Vector3.INF
	_step_from = at
	_step_phase = current
	var step := TriggerShape.step_most(_dt)
	_phase_time += _dt
	if _unsent > 0.0:
		_unsent -= _dt
		if _unsent <= 0.0:
			_send(current, true)
	if _time_told():
		return
	_look51 = 0.25 if _look51 <= 0.0 else _look51 - _dt
	if _look51 <= 0.0:
		if _foes_ahead:
			_look_foes_ahead(current)
		if _comes_out(current):
			return
		if not auto and _own_talk():
			return
		if inventory != null and _items_had():
			return
		if _looked():
			return
		if _message_waits and _own_doing(current) and _message_due(current):
			_stand_in_messages(current)
			return
	for cs in phases[current].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			var type := int(mm.get("eEventType", -1))
			if type == 51 and int(counts.get(int(cb.dwUID), 0)) == 0:
				if _look51 <= 0.0 and _within(cb, at):
					var pm := {}
					for f in mm.get("arEventFilters", []):
						for pf in f.get("pMessageFilter", []):
							if pf is Dictionary and pf.has("gbidActorGroup"):
								pm["groups"] = [pf.gbidActorGroup]
					pm["marker"] = _marker_of(cb)
					_post(51, pm)
					return
				continue
			if type == 50 and tile_areas is Array and _look51 <= 0.0 and int(counts.get(int(cb.dwUID), 0)) == 0 and _at_unplaced_area(cb, at):
				return
			if type == 50 and tile_areas == null and _look51 <= 0.0 and int(counts.get(int(cb.dwUID), 0)) == 0:
				_on_to_area(cb, at)
			if type != 52 and type != 60 and type != 11 and not (type in USES) and type != 10 or not allowed(cb):
				continue
			var mk := _marker_of(cb)
			if mk == "" and (type == 52 or type == 60) and not placed_markers.is_empty() and int(counts.get(int(cb.dwUID), 0)) == 0:
				for pmk in placed_markers:
					if TriggerShape.passed(pmk, from, at, step, REACH) and _matches(mm, {"groups": pmk.get("groups", [])}) and _names_group(cb):
						_post(type, {"groups": pmk.get("groups", [])})
						return
			if not markers.has(mk):
				continue
			var m: Dictionary = markers[mk]
			var d := Vector2(at.x - m.position.x, at.y - m.position.y).length()
			if (type == 52 or type == 60) and walks_there(cb):
				continue      # the follower himself is to come there (followers.gd)
			var sent := _sent_to(cb)
			if not sent.is_empty():      # (somebody else is to come there)
				if TriggerShape.passed(m, from, at, step, REACH) and int(counts.get(int(cb.dwUID), 0)) == 0 \
						and (not _walkers.has(sent[0]) or _one_only(sent[0], _walkers[sent[0]], mk) or not is_instance_valid(_walkers[sent[0]].node)):
					_walkers.erase(sent[0])
					_post(52, {"marker": mk, "who": sent[0]})
					return
				continue
			if (type == 52 or type == 60) and TriggerShape.passed(m, from, at, step, REACH) and int(counts.get(int(cb.dwUID), 0)) == 0:
				_post(type, {"marker": mk, "groups": _group_marks.keys().filter(func(g): return mk in _group_marks[g])})
				return
			if type == 10 and d <= TALK and int(counts.get(int(cb.dwUID), 0)) == 0 and _begins(cb):
				_begin(cb, mk)
				return
			# A talk and an interaction are the player's own doing (a click on the actor, _on_interacted).
			# Only a hero that walks by himself (--auto, the opening's scripted walk) does them on
			# arrival within TALK of the actor: ours, in place of the click.
			if (type in USES or type == 11) and not (auto or opening):
				continue
			if type in USES and d <= TALK and int(counts.get(int(cb.dwUID), 0)) == 0:
				print("quest: interact with %s" % String(m.name))
				var actor := _actor_of(cb)
				_post(type, {"actor": actor, "marker": mk})
				# A door (DoorGizmoData): open it (A.1)
				if hero != null and "ambient" in hero and hero.ambient != null and hero.ambient.has_method("open_door_at"):
					hero.ambient.open_door_at(m.position)
				return
			if type == 11 and d <= TALK:
				for f in mm.get("arEventFilters", []):
					for pf in f.get("pMessageFilter", []):
						if pf is Dictionary and pf.has("snoConversation") and not talked.has(_sno(pf.snoConversation)):
							_talk(_sno(pf.snoConversation), mk)
							return


# The conversation said in passing now, -1 none. One whose end (event 11) the phase waits for is heard out: another begun with the
# same person cut "Jest wygnaniem" of 2402623, phase 361, each time, and the phase never ended.
var _passing := -1
static func awaited_end(phase: Dictionary, had: Dictionary, conv: int) -> bool:
	if conv <= 0:
		return false
	for cs in phase.get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			if int(mm.get("eEventType", -1)) == 11 and int(had.get(int(cb.get("dwUID", -1)), 0)) < maxi(1, int(cb.get("nNeeded", 1))) \
					and mm.get("arEventFilters", []).any(func(f): return f.get("pMessageFilter", []).any(func(pf): return pf is Dictionary and pf.has("snoConversation") and _sno(pf.snoConversation) == conv)):
				return true
	return false


# A conversation said in passing (eConvType 0): its line sets one after another, the hero keeps
# control and no event is posted. One line of each set is said (its first text).
func _aside(conv: int) -> void:
	if awaited_end(phases.get(current, {}), counts, _passing):
		return
	await _read_ahead(conv)
	var had: Dictionary = _read_talks.get(conv, {})
	_read_talks.erase(conv)
	var c = had.get("record")
	var t: Dictionary = had.get("texts", {})
	if not (c is Dictionary) or (c.get("arRootNodes", []) as Array).is_empty():
		return
	var nodes := {}
	for n in c.arRootNodes:
		nodes[int(n.dwNodeID)] = n
	_talk_facts = _facts_of_play()
	print("quest: aside %d, %d line sets" % [conv, nodes.size()])
	var id := int(c.arRootNodes[0].dwNodeID)
	var guard := 0
	var kind := int(c.get("eConvType", 0))
	var cast := Acting.cast(c)
	var turned := {}
	_clips_ahead(c)
	_asides += 1
	var mine := _asides
	while nodes.has(id) and guard < 16 and mine == _asides and not talking:
		guard += 1
		var n: Dictionary = nodes[id]
		for ln: Dictionary in _lines(n):
			var lid := int(ln.get("dwNodeID", -1))
			var lset: Dictionary = ln.get("_set", ln)
			var speaker_sno := _sno(ln.get("snoSpeaker"))
			var speaker := String(ln.snoSpeaker.get("name", "")) if ln.get("snoSpeaker") is Dictionary else ""
			var text := GameText.plain(_line_text(t, lid, speaker == "Player"), {"female": female})
			if text == "" and not TalkLines.effect(ln).is_empty():
				await _effect_line(conv, lid, ln)
			if text != "":
				if speaker != "Player" and not (_names.has("%d:Name" % speaker_sno) and _people_known()):
					await _storage_free()
				var who := hero_name if speaker == "Player" else _speaker_name(speaker_sno, speaker)
				var at = hero if speaker == "Player" else null
				# the line's time as in _talk: the record's length of its voice and its set's pause
				VoiceLines.hero_female = female
				var voiced := _voiced(ln)
				var seconds := voiced + float(lset.get("flDurationAdjustment", 0.0)) if voiced > 0.0 else maxf(LINE_LEAST, text.length() / CHARS_PER_SECOND)
				if speaker != "Player":
					var sa := _one_who_speaks(speaker_sno)
					if not sa.is_empty():
						at = sa.node
						_acts(sa, lset, voiced if voiced > 0.0 else seconds, cast, false, turned)
				print("quest: aside line %d %s: %s" % [lid, who, text])
				spoken.emit(conv, lid)
				_post(LINE_SAID, {"conversation": conv, "marker": "", "line": lid})
				_voice_of(conv, lid, ln, at)
				said.emit(kind, who, text, at)
				await get_tree().create_timer(seconds).timeout
		var nxt := int(n.get("dwNextNodeID", -1))
		if nxt == id:
			break
		id = nxt
	_turn_back(turned)
	if mine == _asides and not talking:
		said.emit(kind, "", "", null)


# G5: a conversation, line set by line set along dwNextNodeID; then event 11.
# How it runs follows how it shows (ConversationDefinition.eConvType, Talks.PANEL_KINDS):
#  - a panel talk holds the hero (no control until it ends) and nothing else is said meanwhile;
#  - a bubble talk leaves the player in control; a newer talk or aside takes its place, and a talk
#    cut short this way does not count as had.
# How long a line stays: the length the record gives its voice
# (ConversationLineNode.tDisplayTimes, read in voice_lines.gd) and the pause its line set adds
# (ConversationLineSetNode.flDurationAdjustment, seconds: 0.5 in most sets, 6 and 2 in the aside of
# a person walking). HYPOTHESIS: the pause comes after the line. Ours: a line the record gives no
# length (no voice, or the voice's language not yet found) stays for its reading time
# (CHARS_PER_SECOND, at least LINE_LEAST). The speaking person plays the Talk
# clip of the stance their marker gave them, else their own (townsfolk.gd), for that time.
# `said_by` (the speaker, for a talk of a person of service: vendors.gd talk): whose part of a conversation many
# persons share is said; its record is read by the worker (read_talk) unless kept already.
var _starting := {}   # conversation -> true while its _talk waits for the storage: asked for again meanwhile, it is the same talk
func _talk(conv: int, marker: String, said_by := -1) -> void:
	if _starting.has(conv):
		return
	_starting[conv] = true
	await _storage_free()
	if said_by >= 0 and storage != null and not talk_kept(conv, said_by):
		var st = storage
		keep_talk(conv, await _on_worker(func(): return read_talk(st, conv, [said_by])))
	elif said_by < 0 and storage != null and not _read_talks.has(conv):
		await _read_ahead(conv)
	_starting.erase(conv)
	if storage == null:
		return   # asked before setup(): a window opened while the quest was still being read
	var own: Dictionary = _read_talks.get(conv, {}) if said_by < 0 else _parts.get(_part_key(conv, said_by), {})
	var c = own.record if own.has("record") else JSON.parse_string(storage.record_json(conv))
	var turned := {}   # node id -> [node, the basis it had]: who turned in this conversation
	var kind := int(c.get("eConvType", 0)) if c is Dictionary else 0
	var panel := kind in Talks.PANEL_KINDS
	if is_film(c) and await _film_of(conv, marker):
		return
	talked[conv] = true
	_talk_begins = panel
	_post(10, {"conversation": conv, "marker": marker})
	_talk_begins = false
	_asides += 1
	var mine := _asides
	_passing = conv if not panel else -1
	var was: bool = hero.controlled
	if panel:
		talking = true
		hero.controlled = false
	var t: Dictionary = own.texts if own.has("texts") else storage.texts(conv)
	var nodes := {}
	if c is Dictionary:
		for n in c.get("arRootNodes", []):
			nodes[int(n.dwNodeID)] = n
	print("quest: conversation %d (kind %d, %s), %d line sets" % [conv, kind, "panel" if panel else "bubble", nodes.size()])
	var id: int = int(c.arRootNodes[0].dwNodeID) if c is Dictionary and not (c.get("arRootNodes", []) as Array).is_empty() else -1
	if c is Dictionary and int(c.get("bFadeAtStart", 0)) != 0:
		await _fade()
	var cast := Acting.cast(c)
	if said_by < 0:
		_read_talks.erase(conv)
	var staging: Dictionary = own.get("staging", {}) if Rules.flag("talks.staged", true) else {}
	var turns: Dictionary = own.get("turns", {}) if Rules.flag("talks.turns_by_group", true) else {}
	var ins := Staging.stand_ins(staging, c)
	_stand_ins.merge(ins, true)
	_talk_facts = _facts_of_play()
	if panel and Rules.flag("talks.audio_state", true):
		_states_on = (staging.get("states", {}) as Dictionary).duplicate()
		for g in _states_on:
			audio_state.emit(g, _states_on[g])
	_clips_ahead(c)      # (not waited for: who has no clip yet begins to talk when it is there)
	var risen := _rise(cast) if panel else []
	var guard := 0
	if panel and Staging.lead(staging, id) > 0.0:
		_shoot(staging, id, true)
		await get_tree().create_timer(Staging.lead(staging, id)).timeout
	while nodes.has(id) and guard < 64:
		guard += 1
		var n: Dictionary = nodes[id]
		for ln: Dictionary in _lines(n):
			var lid := int(ln.get("dwNodeID", -1))
			var speaker_sno := _sno(ln.get("snoSpeaker"))
			var speaker := String(ln.snoSpeaker.get("name", "")) if ln.get("snoSpeaker") is Dictionary else ""
			var text := GameText.plain(_line_text(t, lid, speaker == "Player"), {"female": female})
			if text == "" and not TalkLines.effect(ln).is_empty():
				await _effect_line(conv, lid, ln)
			if text != "":
				VoiceLines.hero_female = female
				var voiced := _voiced(ln)
				var lset: Dictionary = ln.get("_set", ln)   # a set said as one line is its own set
				var seconds := voiced + float(lset.get("flDurationAdjustment", 0.0)) if voiced > 0.0 else maxf(LINE_LEAST, text.length() / CHARS_PER_SECOND)
				var acts := voiced if voiced > 0.0 else seconds
				var set_id := int(lset.get("dwNodeID", -1))
				var next := int(n.get("dwNextNodeID", -1))
				var pause := Staging.pause(staging, set_id, next)
				if pause >= 0.0 and voiced > 0.0:
					seconds = voiced + pause
				_group_turns = turns.has(set_id) and (turns[set_id] as Array).any(func(e): return e.what != "look")
				_group_looks = turns.has(set_id) and (turns[set_id] as Array).any(func(e): return e.what == "look")
				if _group_turns or _group_looks:
					_turns_of_group(turns[set_id], turned)
				if panel:
					_shoot(staging, set_id, false)
					_shoot(staging, next, true, seconds)
				if speaker != "Player" and not (_names.has("%d:Name" % speaker_sno) and _people_known()):
					await _storage_free()
				var who := "" if speaker == "Player" else _speaker_name(speaker_sno, speaker)
				var at = hero if speaker == "Player" else null
				if speaker != "Player":
					var sa := _one_who_speaks(speaker_sno)
					if not sa.is_empty():
						at = sa.node
						var nm := _called(GameText.plain(_name_text(int(sa.actor), "Name")), GameText.plain(_name_text(int(sa.actor), "Alt")))
						if nm != "":
							who = nm
						_acts(sa, lset, acts, cast, panel, turned)
				if speaker == "Player":
					_acts({}, lset, acts, cast, panel, turned)
					if panel:
						_hero_gesture(staging, set_id, acts)
				if panel:
					_heed(at, lset, cast, turned)
				_reactions(lset, turned)
				spoken.emit(conv, lid)
				_post(LINE_SAID, {"conversation": conv, "marker": marker, "line": lid})
				_voice_of(conv, lid, ln, at)
				said.emit(kind, who if speaker != "Player" else hero_name, text, at)
				log_lines.append("%s: %s" % [who if who != "" else "(bohater)", text])
				print("quest: line %d %s: %s" % [lid, who if who != "" else "(hero)", text])
				line.emit(who, text)
				await get_tree().create_timer(seconds).timeout
				if not panel and mine != _asides:
					_turn_back(turned)
					_stood_in(ins)
					talked.erase(conv)
					if _passing == conv:
						_passing = -1
					print("quest: conversation %d cut short by a newer one" % conv)
					return
		id = int(n.get("dwNextNodeID", -1))
	heard[conv] = true
	_passing = -1
	_turn_back(turned)
	_stood_in(ins)
	_states_over()
	if panel:
		_shots += 1      # what was still to come of it is not shot
		if hero.has_method("look_to"):
			hero.look_to(null, 1.0, float(staging.get("back", 0.0)), 0.0, {}, int(staging.get("back_easing", 3)))
	line.emit("", "")
	said.emit(kind, "", "", null)
	if c is Dictionary and int(c.get("bFadeAtEnd", 0)) != 0:
		await _fade()
	if panel:
		talking = false
		hero.controlled = was if not auto else false
	var at_phase := current
	_post(11, {"conversation": conv, "marker": marker})
	for a in risen:      # (whose peace the quest has ended with this stands as one who fights already: _peace_over)
		Townsfolk.settle(a)
	if auto and current == at_phase and current >= 0:
		get_tree().create_timer(FORCE_AFTER).timeout.connect(_force_on.bind(current))


# The voice of a line said: a canned one's is the other conversation's. `at`: who says it, null: nobody in the scene.
func _voice_of(conv: int, node: int, ln: Dictionary, at) -> void:
	var from: Dictionary = ln.get("_from", (ln.get("_set", {}) as Dictionary).get("_from", {"conv": conv, "node": node}))
	line_voice.emit(int(from.conv), int(from.node), {"by": at, "ear": hero})


# A line that is a sound in place of words (talk_lines.gd effect): heard at who makes it, for its time.
func _effect_line(conv: int, node: int, ln: Dictionary) -> void:
	var e := TalkLines.effect(ln)
	print("quest: line %d: the sound %d, %.1f s" % [node, int(e.sound), float(e.long)])
	if int(e.sound) > 0:
		line_voice.emit(conv, node, {"by": _speaker_node(ln.get("snoSpeaker")), "ear": hero, "sound": int(e.sound)})
	if float(e.long) > 0.0:
		await get_tree().create_timer(float(e.long)).timeout


var _talk_facts := {}      # what the conditions of the running talk's lines may ask for (quest_conditions.gd)
var _states_on := {}
func _states_over() -> void:
	for g in _states_on:
		audio_state.emit(g, 0)
	_states_on = {}


# The length the record gives the voice of what is said (voice_lines.gd display_seconds), 0 for
# none. A line set said as one line: another speaker's by its first line; the hero's has a line per
# class (ePlayerClass): the line of the hero's class (voice_lines.gd class_of_tag); ours while the
# classes are not read yet: the longest of them, so no class's voice is cut.
func _voiced(ln: Dictionary) -> float:
	if ln.has("tDisplayTimes"):
		return VoiceLines.display_seconds(ln, VoiceLines.language, female)
	var mine := VoiceLines.class_of_tag(hero_class)
	VoiceLines.hero_class = mine
	var best := 0.0
	for c in ln.get("arChildNodes", []) if ln.get("arChildNodes") is Array else []:
		if c is Dictionary and c.has("tDisplayTimes"):
			var t := VoiceLines.display_seconds(c, VoiceLines.language, female)
			if int(c.get("ePlayerClass", -1)) < 0 or int(c.get("ePlayerClass", -1)) == mine:
				return t
			best = maxf(best, t)
	return best


# The storage is not for two threads (game.gd run()): before a read on the main thread the worker's
# job in flight is waited for (Game.wait_worker), so no read here stands beside the worker's.
static func _storage_now() -> void:
	if OS.get_thread_caller_id() != OS.get_main_thread_id():
		return
	var loop = Engine.get_main_loop()
	var g = (loop as SceneTree).root.get_node_or_null("Game") if loop is SceneTree else null
	if g != null and bool(g.get("busy")) and g.has_method("wait_worker"):
		g.wait_worker()


# No storage read beside the worker's (game.gd run(): the storage is not for two threads): what
# reads here waits until the worker is free.
# What `work` gives, done by the game's one worker when its turn comes (here, when there is none).
func _on_worker(work: Callable):
	var loop = Engine.get_main_loop()
	var g = (loop as SceneTree).root.get_node_or_null("Game") if loop is SceneTree else null
	if g == null:
		return work.call()
	var got := []
	while not g.run(work, func(r): got.append(r)):
		if g._busy:      # asked again as the job ends, before others take the next (_storage_free): a talk picked did not begin
			g.wanted = true
			await g.first_turn
		else:
			await (loop as SceneTree).process_frame
	while got.is_empty():
		await (loop as SceneTree).process_frame
	return got[0]


func _storage_free() -> void:
	var loop = Engine.get_main_loop()
	var g = (loop as SceneTree).root.get_node_or_null("Game") if loop is SceneTree else null
	while g != null and g.get("busy") == true:      # (asking sets Game.wanted)
		if g._busy:      # as a job ends, before others take the next: looked at each frame, a person's use was heard 40 s late (535877, phase 150)
			await g.first_turn
		else:
			await (loop as SceneTree).process_frame


# What a line set gives its line besides the words (ConversationLineSetNode):
#   snonameAnim             the speaker's animation for the line: an animation key (group 29:
#                           "AnimKey_Talk", "AnimKey_Talk_Angry", "AnimKey_Ground_Sit_KneesUp_Talk01"),
#                           played with the speaker's own clip of that key, or a clip (group 6);
#   snonameSpeakerToTurnTo  the speaker (group 72, "Player" the hero) the one who speaks turns to;
#   snonameSpeakerToLookAt  the speaker they look at;
#   arListenerReactions     [{snoListener (a speaker), snonameAnim}]: who answers the line with an
#                           animation of their own, played once.
# HYPOTHESES: the animation lasts as long as the line's voice; a person's forward is their local
# +x, as the hero's. Ours: a set that names no animation has the speaker play their Talk clip
# (the stance's or their own, townsfolk.gd); one whose model turns no head (talk_look.gd) looks at
# someone with the whole body (rule talks.look_turns_body); the turn takes talks.turn_seconds; who turned turns
# back when the conversation ends (talks.turn_back); the hero's own reactions are not played
# (hero.gd plays only its walk and stand).
func _speaks(a: Dictionary, seconds: float, ref = null) -> void:
	if not (ref is Dictionary and String(ref.get("name", "")) != "") and a.get("stance_low", false) and not a.get("stance_talk", false):
		return      # he sits, kneels or lies in a stance with no Talk clip: his own Talk is one of a man who stands
	var till := Time.get_ticks_msec() + int(seconds * 1000.0)
	var p = a.get("player")
	var anim := "talk"
	if ref is Dictionary and String(ref.get("name", "")) != "" and await _has_clip(a, "line_" + String(ref.name), ref, true):
		anim = "line_" + String(ref.name)
	else:
		if ref is Dictionary and String(ref.get("name", "")) != "" and not a.get("told_" + String(ref.name), false):
			a["told_" + String(ref.name)] = true
			print("quest: the line names the animation %s, the speaker has no clip of it: Talk instead" % String(ref.name))
		await _has_clip(a, "talk", Townsfolk.TALK, true)   # the person's own Talk clip when the marker's stance gave none
	seconds = (till - Time.get_ticks_msec()) * 0.001
	if seconds <= 0.0 or not is_instance_valid(p) or not (p is AnimationPlayer) or a.get("held", false) or a.get("leading", false) or not (p as AnimationPlayer).has_animation(anim):
		return
	(p as AnimationPlayer).play(anim, 0.2)
	await get_tree().create_timer(seconds).timeout
	var after := String(a.get("talk_idle", "idle"))
	if is_instance_valid(p) and (p as AnimationPlayer).current_animation == anim and (p as AnimationPlayer).has_animation(after):
		(p as AnimationPlayer).play(after, 0.2)


# Whether the person has the clip, read by the worker the first time (townsfolk.gd want_clip): without a wait when he has it.
var _clips_asked := {}
func _has_clip(a: Dictionary, clip: String, ref, loops: bool) -> bool:
	if _townsfolk == null:
		_townsfolk = Townsfolk.new(storage)
	var folk = _townsfolk
	if not is_instance_valid(a.get("node")):
		return false
	var key := "%d:%s" % [(a.node as Node).get_instance_id(), clip]
	while _clips_asked.has(key):
		await get_tree().process_frame
	var job = folk.want_clip(a, clip, ref, loops)
	if job is bool:
		return job
	_clips_asked[key] = true
	await get_tree().process_frame      # a line's voice, asked for in this frame, is read first
	var anim = await _on_worker(func(): return folk.read_clip(job))
	_clips_asked.erase(key)
	return folk.put_clip(a, job, anim)


# A conversation's record, its texts and its people's names, read by the worker: the first texts asked for took the main
# thread more than a second. Kept until it is said.
var _read_talks := {}      # conversation -> {record, texts}
var _reading_talks := {}
var _names := {}           # "<speaker or actor>:<label>" -> the text
func _read_ahead(conv: int) -> void:
	while _reading_talks.has(conv):
		await get_tree().process_frame
	if storage == null or _read_talks.has(conv):
		return
	_reading_talks[conv] = true
	if not _people_known():
		await _storage_free()
	var st = storage
	var actors := {}      # speaker -> actor, of those who stand here
	for a in (hero.ambient.actors if hero != null and hero.get("ambient") != null and hero.ambient.has_method("_facts") else []):
		var s := int(hero.ambient._facts(int(a.actor)).get("speaker", -1)) if int(a.get("actor", -1)) > 0 else -1
		if s > 0:
			(actors.get_or_add(s, {}) as Dictionary)[int(a.actor)] = true
	var view = hero.get("chunks") if hero != null else null
	var play: int = int(view.play_actor) if view != null and "play_actor" in view else -1
	var read: Dictionary = await _on_worker(func():
		var c = JSON.parse_string(st.record_json(conv))
		var names := {}
		var women := {}
		for e in Acting.cast(c):
			var s := _sno(e.speaker)
			names["%d:Name" % s] = String(st.text(s, "Name"))
			for actor in actors.get(s, {}):
				women[actor] = Townsfolk.read_female(st, actor)
				for label in ["Alt", "Name"]:
					names["%d:%s" % [actor, label]] = String(st.text(actor, label))
				if Rules.flag("talks.heads_turn", true):
					TalkLook.read(st, actor)
		if play > 0 and Rules.flag("talks.heads_turn", true):
			TalkLook.read(st, play)
		var with := TalkLines.ready(st, c, st.texts(conv))
		return {"record": with[0], "texts": with[1], "names": names, "women": women, "staging": Staging.of(st, conv, c), "turns": TalkTurns.of(st, conv, Staging)})
	_reading_talks.erase(conv)
	_names.merge(read.names, true)
	if _townsfolk == null:
		_townsfolk = Townsfolk.new(storage)
	for actor in read.women:
		_townsfolk.know_female(actor, read.women[actor])
	_read_talks[conv] = read


# Whether it is read of all who stand here whose lines they say: one not read yet, while the worker reads, says nobody's.
func _people_known() -> bool:
	if hero == null or hero.get("ambient") == null or not hero.ambient.has_method("_facts"):
		return true
	for a in hero.ambient.actors:
		if int(a.get("actor", -1)) > 0 and hero.ambient._facts(int(a.actor)).has("unread"):
			return false
	return true


# A name's text, read ahead or now; what is asked now waits for the worker first.
func _name_text(sno: int, label: String) -> String:
	var key := "%d:%s" % [sno, label]
	if not _names.has(key):
		_storage_now()
		_names[key] = String(storage.text(sno, label))
	return _names[key]


# The clips a conversation's people talk with, those of them who stand here, one after another.
func _clips_ahead(c) -> void:
	if not (c is Dictionary):
		return
	for e in Acting.cast(c):
		if not is_inside_tree():
			return
		if not _people_known():
			await _storage_free()
		var a := _one_who_speaks(_sno(e.speaker))
		if a.is_empty():
			continue
		var ref = e.lset.get("snonameAnim")
		var named: bool = ref is Dictionary and String(ref.get("name", "")) != ""
		if (not named or not await _has_clip(a, "line_" + String(ref.name), ref, true)) and (named or Acting.plays(e.lset) and (not a.get("stance_low", false) or a.get("stance_talk", false))):
			await _has_clip(a, "talk", Townsfolk.TALK, true)


# The talks the phase waits for, and their people's clips, read as it begins and as one of them comes.
func _talks_ahead(uid: int) -> void:
	if not Rules.flag("talks.read_ahead", true) or not phases.has(uid):
		return
	var convs := {}
	for cs in phases[uid].get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var conv := _conv_of(cb)
			if conv > 0 and int(cb.get("tScriptMessageMap", {}).get("eEventType", -1)) in TALKS and not talked.has(conv):
				convs[conv] = true
	for conv in convs:
		await _read_ahead(conv)
		if not is_inside_tree() or current != uid:
			return
		await _clips_ahead((_read_talks.get(conv, {}) as Dictionary).get("record"))


# THE STAGING (talk_staging.gd). Actors who say a speaker's lines while a talk goes on whose group names them: used where
# nobody of that speaker stands in the scene (docs/11_conversations.md CV10).
var _stand_ins := {}      # speaker -> actor
func _stood_in(ins: Dictionary) -> void:
	for s in ins:
		if _stand_ins.get(s, -1) == ins[s]:
			_stand_ins.erase(s)


# The camera's shots of a line set, those before its start (`ahead`; it starts in `starts_in` s, 0: they are due) or after.
var _shots := 0      # the running talk's number for the shots that wait
func _shoot(staging: Dictionary, line_set: int, ahead: bool, starts_in := 0.0) -> void:
	if not Rules.flag("talks.camera", true) or not hero.has_method("look_to"):
		return
	for s in (staging.get("lines", {}).get(line_set, {}) as Dictionary).get("shots", []):
		if (float(s.off) < 0.0) == ahead:
			_shot(s, float(staging.lengths.get(s.observer, 0.0)), maxf(0.0, starts_in + float(s.off)), staging.get("observers", {}).get(s.observer, {}))


func _shot(s: Dictionary, length: float, wait: float, observer := {}) -> void:
	var mine := _shots
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	if mine != _shots or not is_instance_valid(hero):
		return
	var node = hero
	if int(s.to) != Staging.PLAYER:
		node = _staged_node(int(s.to))
	if node == null or (node as Node3D).position.distance_to(hero.position) > Rules.num("talks.camera_farthest", 15.0):
		node = hero
	var own: float = hero.play_length
	hero.look_to(node, length / own if length > 0.0 and own > 0.0 else 1.0, float(s.long), float(s.get("within", 0.0)) if Rules.flag("talks.camera_within", true) else 0.0, observer, int(s.get("easing", 3)))


# The one the group means by an actor: whoever says the lines of that actor's speaker.
func _staged_node(actor: int):
	var amb = hero.get("ambient")
	if amb == null or not amb.has_method("_facts"):
		return null
	var speaker := int(amb._facts(actor).get("speaker", -1))
	var a := _one_who_speaks(speaker) if speaker > 0 else {}
	if a.is_empty() and amb.has_method("speaker_actor"):
		a = amb.speaker_actor(actor, hero.position)
	return a.get("node") if not a.is_empty() else null


# What the hero does as he says a line set: the clips the group gives him by it.
var _hero_part := {}      # the hero as an actor's entry
func _hero_gesture(staging: Dictionary, line_set: int, seconds: float) -> void:
	var view = hero.get("chunks")
	if view == null or not ("play_actor" in view) or hero.get("moving") == true or not is_instance_valid(hero.get("model")):
		return
	for c in (staging.get("lines", {}).get(line_set, {}) as Dictionary).get("clips", []):
		if int(c.by) == Staging.PLAYER:
			if _hero_part.get("node") != hero.model:
				_hero_part = {"actor": int(view.play_actor), "node": hero.model, "player": hero.player}
			_speaks(_hero_part, seconds, c.ref)
			return


# The scene's actor who says a speaker's lines: he who goes with the hero before another of the same person that stands in a
# layer, unless the phase names that one; {} when nobody has them.
func _one_who_speaks(speaker: int) -> Dictionary:
	var amb = hero.get("ambient") if hero != null else null
	if amb == null or not amb.has_method("speaker_actor"):
		return {}
	var other: Dictionary = amb.speaker_actor(speaker, hero.position)
	if other.is_empty() and _stand_ins.has(speaker):
		other = amb.speaker_actor(int(_stand_ins[speaker]), hero.position)
	if not other.is_empty() and not other.get("with_hero", false) and has_to_do_with(other):
		return other
	for a: Dictionary in amb.actors:
		if a.get("with_hero", false) and is_instance_valid(a.get("node")) and int(amb._facts(int(a.actor)).get("speaker", -1)) == speaker:
			return a
	return other


# A line's speaker (`a`; {} the hero) turns and talks. One still on his way (he who goes with the hero) walks up first.
func _acts(a: Dictionary, lset: Dictionary, seconds: float, cast: Array, panel: bool, turned: Dictionary) -> void:
	var till := Time.get_ticks_msec() + int(seconds * 1000.0)
	while a.get("leading", false):
		await get_tree().process_frame
		if Time.get_ticks_msec() >= till or not is_instance_valid(a.get("node")):
			return
	if not a.is_empty() and Acting.plays(lset):
		_speaks(a, (till - Time.get_ticks_msec()) * 0.001, lset.get("snonameAnim"))
	_faces(a, lset, turned, Acting.whom(cast, lset, panel, _is_woman) if Acting.turns(lset, _sno(lset.get("snoSpeaker"))) and Rules.flag("talks.speaker_turns", true) else {})


func _is_woman(speaker: int) -> int:
	var a := _one_who_speaks(speaker)
	if _townsfolk == null:
		_townsfolk = Townsfolk.new(storage)
	if a.is_empty() or not _townsfolk._female.has(int(a.actor)) and Talks.storage_busy():
		return -1
	return 1 if _townsfolk.is_female(int(a.actor)) else 0


# The others of a panel talk turn to the one who speaks (talk_acting.gd turns()).
func _heed(speaker, lset: Dictionary, cast: Array, turned: Dictionary) -> void:
	if speaker == null or not Rules.flag("talks.listeners_turn", true):
		return
	var others := {int(Acting.PLAYER.sno): true}
	for e in cast:
		others[_sno(e.speaker)] = true
	for s in others:
		if s == _sno(lset.get("snoSpeaker")):
			continue
		var a := {} if s == int(Acting.PLAYER.sno) else _one_who_speaks(s)
		if s == int(Acting.PLAYER.sno) or not a.is_empty():
			if not _group_looks and Acting.looks(lset, s):
				_looks_at(a, speaker, turned)
			if Acting.turns(lset, s):
				_turns_to(a, speaker, turned)


# Those whose stance is none to talk in stand as themselves for the talk (townsfolk.gd rise).
func _rise(cast: Array) -> Array:
	var out := []
	for e in cast:
		var a := _one_who_speaks(_sno(e.speaker))
		if not a.is_empty() and not out.any(func(o): return is_same(o, a)):
			Townsfolk.rise(a)
			out.append(a)
	return out


# Where the one a record names as a speaker stands: the hero for "Player", else the scene's
# actor of that speaker nearest the hero; null when the scene has none.
func _speaker_node(ref):
	if not (ref is Dictionary) or String(ref.get("name", "")) == "" or hero == null:
		return null
	if String(ref.name) == "Player":
		return hero
	if hero.get("ambient") == null or not hero.ambient.has_method("speaker_actor"):
		return null
	var a := _one_who_speaks(int(ref.get("sno", -1)))
	return a.get("node") if not a.is_empty() else null


# The one who speaks (`a`: a scene actor's entry, {} for the hero) turns as the line set says; `by_himself`: to whom when it
# names nobody (talk_acting.gd whom()).
func _faces(a: Dictionary, lset: Dictionary, turned: Dictionary, by_himself := {}) -> void:
	var to = _speaker_node(lset.get("snonameSpeakerToTurnTo"))
	var eyes = _speaker_node(lset.get("snonameSpeakerToLookAt"))
	if not _group_looks and Acting.looks(lset, _sno(lset.get("snoSpeaker"))):
		_looks_at(a, eyes if eyes != null else to if to != null else _speaker_node(by_himself), turned)
	var head = TalkLook.known(int(a.get("actor", -1)))      # (one whose head does not turn, turns as a whole)
	if to == null and (head == null or (head as Dictionary).is_empty()) and Rules.flag("talks.look_turns_body", true):
		to = eyes
	if to != null:
		_turns_to(a, to, turned, true)
	elif not by_himself.is_empty():
		_turns_to(a, _speaker_node(by_himself), turned)


# One turns their head to another (talk_look.gd) till they look at somebody else or the talk is over. {}: the hero.
var _lookers := {}        # the node's id -> [the node, its entry, whom, the talk's `turned`]
func _looks_at(a: Dictionary, to, turned: Dictionary, long := 0.0) -> void:
	if storage == null or hero == null or not Rules.flag("talks.heads_turn", true) or not is_instance_valid(to):
		return
	if a.is_empty() or a.get("node") == hero:
		var view = hero.get("chunks")
		if view == null or not ("play_actor" in view) or not is_instance_valid(hero.get("model")):
			return
		a = {"actor": int(view.play_actor), "node": hero.model}
	var who = a.get("node")
	if not is_instance_valid(who) or who == to or to == hero and who == hero.get("model"):
		return
	var id: int = (who as Node).get_instance_id()
	var mine := [who, a, to, turned]
	_lookers[id] = mine
	var of := await _head_of(int(a.get("actor", -1)))
	var seen := await _head_of(_kind_of(to))
	if of.is_empty() or not is_instance_valid(who) or not is_instance_valid(to) or not is_same(_lookers.get(id), mine):
		return
	TalkLook.look(who, of, to, float(seen.get("high", 0.0)))
	if long > 0.0:
		await get_tree().create_timer(long).timeout
		if is_same(_lookers.get(id), mine):
			_lookers.erase(id)
			if is_instance_valid(who):
				TalkLook.look(who, {}, null)


func _kind_of(node) -> int:
	if node == hero:
		var view = hero.get("chunks")
		return int(view.play_actor) if view != null and "play_actor" in view else -1
	for a: Dictionary in hero.ambient.actors if hero.get("ambient") != null else []:
		if is_same(a.get("node"), node):
			return int(a.get("actor", -1))
	return -1


func _head_of(actor: int) -> Dictionary:
	if actor <= 0:
		return {}
	var of = TalkLook.known(actor)
	if of == null:
		var st = storage
		of = await _on_worker(func(): return TalkLook.read(st, actor))
	return of


# `told`: the record names whom he turns to; by himself one keeps still as townsfolk.gd keeps_stance() says.
func _turns_to(a: Dictionary, to, turned: Dictionary, told := false) -> void:
	if _group_turns or not told and Townsfolk.keeps_stance(a):
		return
	var who = hero if a.is_empty() else a.get("node")
	if to == null or not is_instance_valid(to) or not is_instance_valid(who) or who == to or a.get("held", false) or a.get("leading", false):
		return
	var way: Vector3 = (to as Node3D).position - (who as Node3D).position
	if Vector2(way.x, way.y).length() < 0.05:
		return
	var node := who as Node3D
	# aThreshold of ObjectTurnToFace, 25 degrees in every talk's group. HYPOTHESIS: within it only the head turns
	if absf(angle_difference(atan2(node.transform.basis.x.y, node.transform.basis.x.x), atan2(way.y, way.x))) < deg_to_rad(Rules.num("talks.turn_from", 25.0)):
		return
	if not turned.has(node.get_instance_id()):
		turned[node.get_instance_id()] = [node, node.transform.basis, a.get("with_hero", false)]
	print("quest: %s turns to %s" % ["the hero" if a.is_empty() else String(node.name), "the hero" if to == hero else String((to as Node3D).name)])
	_turn(node, atan2(way.y, way.x))


# Turns a node about the scene's up (z) until its local +x points along `yaw`.
func _turn(node: Node3D, yaw: float) -> void:
	var from := node.transform.basis
	var now := atan2(from.x.y, from.x.x)
	var by := wrapf(yaw - now, -PI, PI)
	if absf(by) < 0.02:
		return
	var tw := create_tween()
	tw.tween_method(func(t: float):
		if is_instance_valid(node):
			node.transform.basis = Basis(Vector3(0, 0, 1), by * t) * from, 0.0, 1.0, Rules.num("talks.turn_seconds", 0.4))


# The turns of one line as the talk's effect group has them (talk_turns.gd); what the line set and the listeners would do by themselves
# is left then. One just before the line comes with it (OURS: the line before is timed by its voice, not by the group).
var _group_turns := false
var _group_looks := false
var _turns_told := 0
func _turns_of_group(list: Array, turned: Dictionary) -> void:
	_turns_told += 1
	var mine := _turns_told
	var began := Time.get_ticks_msec()
	for e in list:
		var left := float(e.at) - (Time.get_ticks_msec() - began) * 0.001
		if left > 0.0:
			await get_tree().create_timer(left).timeout
			if mine != _turns_told:
				return
		var a := _one_of_group(int(e.who))
		var to := _one_of_group(int(e.to))
		var node = a.get("node")
		if e.what == "look":
			_looks_at({} if node == hero else a, to.get("node"), turned, float(e.long))
			continue
		if not is_instance_valid(node) or not is_instance_valid(to.get("node")) or a.get("held", false) or a.get("leading", false):
			continue
		var id: int = (node as Node).get_instance_id()
		if e.what == "back" and not turned.has(id):
			continue
		if not turned.has(id):
			turned[id] = [node, (node as Node3D).transform.basis, a.get("with_hero", false)]
		if TalkTurns.turn(node, e, (to.node as Node3D).position, turned[id][1]) > 0.0:
			print("quest: %s turns %s by the talk's group" % [(node as Node).name, "back" if e.what == "back" else "to %s" % (to.node as Node).name])


# The one a talk's group means by an actor (TalkTurns.HERO: the hero): the nearest of the kind to the hero; {} when none stands here.
func _one_of_group(actor: int) -> Dictionary:
	if actor == TalkTurns.HERO:
		return {"node": hero}
	var best := {}
	for a: Dictionary in hero.ambient.actors if hero != null and hero.get("ambient") != null else []:
		if int(a.get("actor", -1)) == actor and is_instance_valid(a.get("node")) and (a.node as Node3D).visible \
				and (best.is_empty() or (a.node as Node3D).position.distance_squared_to(hero.position) < (best.node as Node3D).position.distance_squared_to(hero.position)):
			best = a
	return best


func _turn_back(turned: Dictionary) -> void:
	_group_turns = false
	_group_looks = false
	for id in _lookers.keys():
		if is_same(_lookers[id][3], turned):
			if is_instance_valid(_lookers[id][0]):
				TalkLook.look(_lookers[id][0], {}, null)
			_lookers.erase(id)
	_turns_told += 1
	if not Rules.flag("talks.turn_back", true):
		turned.clear()
		return
	for k in turned:
		var node = turned[k][0]
		if is_instance_valid(node) and node != hero and not turned[k][2]:      # (who goes with the hero has no place to turn back to)
			var b: Basis = turned[k][1]
			_turn(node as Node3D, atan2(b.x.y, b.x.x))
	turned.clear()


func _reactions(lset: Dictionary, _turned: Dictionary) -> void:
	var list = lset.get("arListenerReactions")
	if not (list is Array) or hero == null or hero.get("ambient") == null or not hero.ambient.has_method("speaker_actor"):
		return
	for e in list:
		if not (e is Dictionary) or not (e.get("snoListener") is Dictionary) or not (e.get("snonameAnim") is Dictionary):
			continue
		if String(e.snoListener.get("name", "")) == "Player":
			continue   # ours: see above
		var a := _one_who_speaks(int(e.snoListener.get("sno", -1)))
		var p = a.get("player")
		var anim := "react_" + String(e.snonameAnim.get("name", ""))
		if a.is_empty() or not (p is AnimationPlayer):
			continue
		if not await _has_clip(a, anim, e.snonameAnim, false) or not is_instance_valid(p) or a.get("held", false) or a.get("leading", false):
			continue
		print("quest: %s answers the line with %s" % [String(e.snoListener.get("name", "")), String(e.snonameAnim.get("name", ""))])
		(p as AnimationPlayer).play(anim, 0.2)
		if (p as AnimationPlayer).has_animation(String(a.get("talk_idle", "idle"))):
			(p as AnimationPlayer).queue(String(a.get("talk_idle", "idle")))


# ConversationDefinition.bFadeAtStart / bFadeAtEnd: the picture goes to black and comes back
# (talk_ui.gd draws it). HYPOTHESIS: at the start before the first line, at the end after the last
# and before the quest hears of the conversation. Ours: the times (rules talks.fade_seconds,
# talks.fade_hold).
signal fade(out_seconds: float, hold: float, back_seconds: float)
func _fade() -> void:
	var s: float = Rules.num("talks.fade_seconds", 0.5)
	fade.emit(s, Rules.num("talks.fade_hold", 0.3), s)
	if s > 0.0:
		await get_tree().create_timer(s).timeout


# A CONVERSATION MANY PERSONS SHARE. The words of the persons of service (NPC_Greeting 1013487,
# NPC_Goodbye 1014503, NPC_ItemBought 1015594, ...) are one record for all: its root is a
# ConversationSpeakerSwitchNode with a ConversationSpeakerCaseNode (snoSpeaker) per speaker, 179 of
# them in the greeting, 6.9 MB as text. Only the case of the one who speaks is said. Such a record
# takes a third of a second to read, so the worker reads it, and what is kept is the part of the
# speakers asked for alone: "conversation:speaker" -> {record, texts}. A conversation without such a
# root is every speaker's whole.
const SWITCH := "ConversationSpeakerSwitchNode"
const CASE := "ConversationSpeakerCaseNode"
static var _parts := {}
static func _part_key(conv: int, speaker: int) -> String:
	return "%d:%d" % [conv, speaker]


static func talk_kept(conv: int, speaker: int) -> bool:
	return _parts.has(_part_key(conv, speaker))


## What keep_talk() takes: the parts of `speakers` and where their voices lie. For the worker.
static func read_talk(st, conv: int, speakers: Array) -> Dictionary:
	var c = JSON.parse_string(st.record_json(conv))
	var texts: Dictionary = st.texts(conv)
	var out := {"parts": {}, "voice": VoiceLines.index(st, conv, c, func(cs): return _sno(cs.get("snoSpeaker")) in speakers)}
	for speaker in speakers:
		var part := {"record": c, "texts": texts}
		if c is Dictionary and (c.get("arRootNodes", []) as Array).any(func(n): return String(n.get("__type", "")) == SWITCH):
			part = {"record": (c as Dictionary).duplicate(), "texts": {}}
			var ids := {}
			var roots := []
			for n: Dictionary in c.arRootNodes:
				if String(n.get("__type", "")) == SWITCH:
					n = n.duplicate()
					n["arChildNodes"] = (n.get("arChildNodes", []) as Array).filter(func(cs): return _sno(cs.get("snoSpeaker")) == int(speaker))
				roots.append(n)
				_ids_of(n, ids)
			part.record["arRootNodes"] = roots
			for k in texts:
				if ids.has(String(k).get_slice(".", 0)):
					part.texts[k] = texts[k]
		var with := TalkLines.ready(st, part.record, part.texts)
		part.record = with[0]
		part.texts = with[1]
		out.parts[int(speaker)] = part
	return out


# The labels' heads ("Line160") of a node and all under it.
static func _ids_of(n: Dictionary, into: Dictionary) -> void:
	into["Line%d" % int(n.get("dwNodeID", -1))] = true
	for k in n.get("arChildNodes", []) if n.get("arChildNodes") is Array else []:
		if k is Dictionary:
			_ids_of(k, into)


static func keep_talk(conv: int, read: Dictionary) -> void:
	for speaker in read.parts:
		_parts[_part_key(conv, int(speaker))] = read.parts[speaker]
	VoiceLines.keep(conv, read.voice)


func _case_of_one_here(cases: Array) -> Array:
	var best := []
	var near := INF
	for k in cases:
		var a := _one_who_speaks(_sno(k.get("snoSpeaker"))) if k is Dictionary else {}
		if is_instance_valid(a.get("node")) and (a.node as Node3D).position.distance_to(hero.position) < near:
			near = (a.node as Node3D).position.distance_to(hero.position)
			best = [k]
	return best


# The lines a root node says, in order: a node with a speaker is a line, but for the nodes that
# only choose (a switch's case and a random choice carry the speaker of what is under them); a
# random choice (ConversationRandomChoiceNode) says one of its children (by weight: talk_lines.gd draw), a switch the one case left
# of it (read_talk; with more, the case of the nearest speaker who stands here: HYPOTHESIS), any other node all of them (a case's
# choice, a random selection's line sets, a line set's lines).
func _lines(n: Dictionary) -> Array:
	var type := String(n.get("__type", ""))
	if not TalkLines.said_now(n, _talk_facts):
		return []
	if n.get("snoSpeaker") is Dictionary and type != CASE and not type.contains("RandomChoice"):
		return [n]
	var kids = n.get("arChildNodes")
	if not (kids is Array) or kids.is_empty():
		return []
	if type == SWITCH and kids.size() > 1:
		kids = _case_of_one_here(kids)
	if type.contains("RandomChoice"):
		var one := TalkLines.draw(n, _talk_facts)
		return _lines(one) if not one.is_empty() else []
	var out := []
	for k in kids:
		if k is Dictionary:
			for ln: Dictionary in _lines(k):
				# the line set the line is in, kept with the line (its pause, animation, turns, reactions)
				if not ln.has("_set") and n.has("flDurationAdjustment"):
					ln["_set"] = n
				out.append(ln)
	return out


# The list of a person's talks goes to the player through `choices` (talk_ui.gd draws it): `labels`
# holds, per conversation of `convs`, {text, quest, heard}; the answer comes back through pick().
signal choices(who: String, labels: Array, convs: Array)
var talks = null:        # talks.gd: the persons' own talks (the prologue sets it)
	set(v):
		talks = v
		_loaded_sets()
var heard := {}          # conversation sno -> true: had to its end at least once
var _picked_marker := {} # conversation sno -> the quest's marker it was offered at ("" for a person's own)
var _townsfolk = null    # townsfolk.gd
var _choice_of = null    # the person whose list of talks is open (their node)
# GlobalData.flConversationCancelDistance, 8 m (flConversationNearDistance beside it says 8 too, and a talk's voice is at its full loudness to
# 8 m). HYPOTHESIS: a person's list of talks closes beyond it. The rule, where not 0, is in its place.
const GLOBALS := 1360
static var _cancel_distance := -1.0
var CHOICE_LEAVES: float:
	get:
		var own := Rules.num("talks.choice_leaves", 0.0)
		if own > 0.0:
			return own
		if _cancel_distance < 0.0 and storage != null and not Talks.storage_busy():
			var r = JSON.parse_string(storage.record_json(GLOBALS))
			_cancel_distance = float(r.ptContent[0].get("flConversationCancelDistance", 8.0)) if r is Dictionary and r.get("ptContent") is Array and not r.ptContent.is_empty() else 8.0
		return _cancel_distance if _cancel_distance > 0.0 else 8.0


func pick(conv: int) -> void:
	if _choice_of != null:   # (picked by other than the list's own button: the list goes too)
		choices.emit("", [], [])
	_choice_of = null
	if not talking:
		_talk(conv, String(_picked_marker.get(conv, "")))


# The line's text: keys "Line<node>.<hash>[.<Cls>][.<F|M>]". The hero's lines may have only the
# class forms (".Bar.M", ".Bar"); others a plain form and ".F" for a female hero.
func _line_text(t: Dictionary, node: int, player: bool) -> String:
	var base := ""
	var prefix := "Line%d." % node
	for k in t:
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
		if t.has(k):
			return String(t[k])
	return ""


# The name of one who has two ("Name" and "Alt", 49 people: Eru is "Dziwak" by Alt, Meshif "Dziwny Starzec", the stocks'
# monk "Majaczący Człowiek" as on the game's screen of his talk). No record looked at says when the game turns from one to
# the other. OURS: Alt, till the words of a quest the hero was shown name him; the one they named last. Kept in the book.
func _called(name: String, alt: String) -> String:
	if alt == "" or alt == name:
		return name
	if name == "":
		return alt
	var by: String = named_last(_told, name, alt)
	var key := name + "|" + alt
	if by != "":
		(book.get_or_add("named", {}) as Dictionary)[key] = by
	else:
		by = String(book.get("named", {}).get(key, alt))
	return by


var _told: Array = []      # the words of the quest's phases as they were shown, the last one last

static func named_last(told: Array, name: String, alt: String) -> String:
	for i in range(told.size() - 1, -1, -1):
		var other := names_him(String(told[i]), alt)
		if names_him(String(told[i]), name):
			return name if not other else ""
		if other:
			return alt
	return ""


# Whether `text` has the name, in whatever case it stands: each word of it begins alike but for its last two letters
# (three of a long one; three stay at the least, and a name of three letters whole).
static func names_him(text: String, name: String) -> bool:
	var words := text.to_lower().replace(",", " ").replace(".", " ").replace("\"", " ").replace("”", " ").replace("„", " ").replace(":", " ").split(" ", false)
	for part in name.to_lower().split(" ", false):
		var stem := part.left(maxi(3, part.length() - (2 if part.length() < 7 else 3)))
		if not Array(words).any(func(w): return w == part if part.length() <= 3 else String(w).begins_with(stem)):
			return false
	return name != ""


func _speaker_name(sno: int, fallback: String) -> String:
	if sno > 0:
		var n: String = GameText.plain(_name_text(sno, "Name"))
		if n != "":
			return n
	return fallback.trim_prefix("NPC_").get_slice("_", fallback.trim_prefix("NPC_").get_slice_count("_") - 1)


# A conversation that is a cutscene's: its lines are said in the film, the effect group "Conv_<its name>", as the vision
# after the blood petals (813403 QST_Frac_Pro_Taiga_Cine_PFV, group 939058, 240 s). ConversationDefinition.unk_e1d8535 marks
# them: 1 for all 89 with "Cine" in the name, for 4 of 300 others looked at. False when there is no film: it is said as any other.
# So is one that opens or closes an act (bBookendConversation: 14, 6 of them without the other field, each of those with a
# camera of its own but one).
const CONV_IS_FILM := ["unk_e1d8535", "bBookendConversation"]

static func is_film(c) -> bool:
	return c is Dictionary and CONV_IS_FILM.any(func(k): return int((c as Dictionary).get(k, 0)) != 0)
signal _film_over

func _film_of(conv: int, marker: String) -> bool:
	if cutscene.get_connections().is_empty():
		return false
	var st = storage
	talking = true
	var eg: int = await _on_worker(func():
		var named := "Conv_" + String(st.sno_info(conv).get("name", "?"))
		for x in st.toc_entries(14):
			if String(x.name) == named:
				return int(x.id)
		return -1)
	if eg <= 0:
		talking = false
		return false
	print("quest: conversation %d is the cutscene %d" % [conv, eg])
	talked[conv] = true
	_post(10, {"conversation": conv, "marker": marker})      # (it begins, as any other talk)
	var was: bool = hero.controlled
	hero.controlled = false   # while the film is read too
	cutscene.emit.call_deferred(eg)
	await _film_over
	hero.controlled = was if not auto else false
	heard[conv] = true
	_post(11, {"conversation": conv, "marker": marker})
	return true


# Event 10 says that a conversation begins, 11 that it is over (536307, phase 172, waits for both of one talk with Vigo:
# a condition puts another Vigo by the pyre once it has begun). Where the phase waits for a cutscene too (event 73) the
# conversation is that film, and it begins by itself on arrival; so does one whose end nothing waits for (OURS).
func _begins(cb: Dictionary) -> bool:
	if _phase_film() > 0:
		return true
	var conv := _conv_of(cb)
	for cs in phases[current].get("arCallbackSets", []):
		for c in cs.get("arCallbacks", []):
			if int(c.get("tScriptMessageMap", {}).get("eEventType", -1)) == 11 and _conv_of(c) == conv:
				return false
	return conv > 0 and not talking and not talked.has(conv) and not _starting.has(conv)


func _begin(cb: Dictionary, mk: String) -> void:
	if _phase_film() > 0:
		_start_cutscene(cb, mk)
	else:
		_talk(_conv_of(cb), mk)


static func _conv_of(cb: Dictionary) -> int:
	for f in cb.get("tScriptMessageMap", {}).get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			if pf is Dictionary and pf.has("snoConversation"):
				return _sno(pf.snoConversation)
	return -1


# The cutscene the phase in play waits for (event 73), -1: none.
func _phase_film() -> int:
	var eg := -1
	for cs in phases[current].get("arCallbackSets", []):
		for c in cs.get("arCallbacks", []):
			var mm: Dictionary = c.get("tScriptMessageMap", {})
			if int(mm.get("eEventType", -1)) != 73:
				continue
			for f in mm.get("arEventFilters", []):
				for pf in f.get("pMessageFilter", []):
					if pf is Dictionary and pf.has("snoEffectGroup"):
						eg = _sno(pf.snoEffectGroup)
	return eg


# G9: a cinematic conversation: its cutscene is the effect group the phase's event-73
# callback waits for; the prologue plays it (cutscene signal) and calls cutscene_done.
func _start_cutscene(cb: Dictionary, mk: String) -> void:
	var conv := _conv_of(cb)
	var eg := _phase_film()
	print("quest: cinematic conversation %d, cutscene %d" % [conv, eg])
	talking = true
	_post(10, {"conversation": conv, "marker": mk})
	if eg > 0 and cutscene.get_connections().size() > 0:
		cutscene.emit(eg)
	else:
		cutscene_done(eg)


func cutscene_done(eg: int) -> void:
	talking = false
	var at_phase := current
	_post(73, {"effect_group": eg})
	_film_over.emit()
	if auto and current == at_phase and current >= 0:
		get_tree().create_timer(FORCE_AFTER).timeout.connect(_force_on.bind(current))



# ---- saving (the runner's part of the save, save_game.gd) ----
# The part is the hero's quest book (quest_ledger.gd, where its fields stand: the quests taken with
# their phase and counters, the quests completed, the rewards given, the repeatable quests'
# counts, the tracked quest, renown, and what he found: waypoints and conversations heard). The
# book is the same in play and in the file; the file's numbers are made whole when it is read
# (quest_ledger.gd upgrade). This runner's quest is one taken quest of it: its phase
# (arQuestPhases[].dwUID), the events counted in that phase by callback (arCallbacks[].dwUID,
# against the callback's nNeeded), the conversations had to their end. At setup the quest starts
# at its saved phase, not the first; a quest the book tracks and has as completed ends at once,
# and the chain goes on (a repeatable one whose time has come is taken again).
# The book goes on from runner to runner in one play (the prologue hands it over, as `heard`): a
# runner that was handed one keeps it and does not take the file's, which may be older.
var book := {}
var _saved_state := {}   # this quest's saved entry as it was read, until its counts are taken
var _set_up := false
var _was_done := false   # the save said this quest was completed: nothing is given for it again
signal completed(quest_complete: Dictionary)   # quest_ledger.gd complete()'s answer, with the rewards given


func to_save() -> Dictionary:
	if not _set_up or book.is_empty():
		return book
	# a talk begun and not ended is not kept as had: its event was not counted yet
	var had: Array = []
	for conv in talked:
		if heard.has(conv):
			had.append(int(conv))
	if quest_id > 0 and current >= 0:
		var needed := {}
		for cs in phases.get(current, {}).get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				needed[int(cb.dwUID)] = int(cb.get("nNeeded", 1))
		Ledger.set_phase(book, quest_id, current, counts, had, needed)
	Ledger.set_talks(book, heard.keys())
	return book.duplicate(true)


func from_save(d: Dictionary) -> void:
	if book.is_empty():
		book = Ledger.upgrade(d)


# The phase to start at (`first` without a save of this quest; -1: the quest was done).
func _saved_phase(first: int) -> int:
	_set_up = true
	if book.is_empty():
		book = Ledger.blank()
	# the talks heard are the hero's, not this quest's
	for conv in Ledger.talks_of(book):
		heard[int(conv)] = true
	if quest_id <= 0:
		return first
	var st: Dictionary = Ledger.state_of(book, quest_id)
	if st.is_empty():
		if Ledger.tracked_of(book) == quest_id and Ledger.is_completed(book, quest_id) and not Ledger.repeat_ready(book, quest, quest_id):
			_was_done = true
			return -1
		Ledger.assign(book, quest_id, first)
		return first
	for conv in st.get("talks", []) if st.get("talks") is Array else []:
		talked[int(conv)] = true
	_saved_state = st.duplicate(true)
	return int(st.get("phase", -1)) if phases.has(int(st.get("phase", -1))) else first


# The saved phase's counted events, over what entering it counted again.
func _saved_counts(uid: int) -> void:
	if uid >= 0 and current == uid and not _saved_state.is_empty() and int(_saved_state.get("phase", -1)) == uid:
		var c: Dictionary = Ledger.counts_of(_saved_state)
		for k in c:
			counts[int(k)] = maxi(int(counts.get(int(k), 0)), int(c[k]))
		print("quest: from the save: phase %d, %d callbacks counted" % [uid, c.size()])
	_saved_state = {}


# The quest is done: the book takes it as completed and says what it gives (quest_ledger.gd
# complete, reward_of: the record's reward flag and item, the first time only; the amounts are
# ours). The experience goes through combat.gd gain, gold and the item into the inventory.
func _complete() -> void:
	if quest_id <= 0 or _was_done or not _set_up:
		return
	var level := int(hero.get("level")) if hero != null and "level" in hero else 1
	var fight = hero.get("combat") if hero != null else null
	var need := int(fight.stats.xp_to_next(level)) if fight != null and fight.get("stats") != null else 0
	var qc: Dictionary = Ledger.complete(book, quest, quest_id, level, need)
	_reputation_for("snoQuest", quest_id)
	for rw in qc.rewards:
		print("quest: reward of %d: %d experience, %d gold, items %s" % [quest_id, int(rw.experience), int(rw.gold), str(rw.items)])
		_give(rw, level)
	completed.emit(qc)


# ---- reputation (quest_ledger.gd: the records' gain lists; kept in the book's `renown`) ----
# The reputations' records are read once, on the worker. The hero's points are the book's (all the
# points of each reputation); the level is counted from them by the record's levels each time.
static var _reputations = null   # {sno: ReputationDefinition}; null: not read yet
static var _reputations_asked := false
signal reputation_gained(reward: Dictionary)   # quest_ledger.gd add_reputation()'s answer


# What a deed adds to the reputations (`field`, `key`: quest_ledger.gd reputation_gains).
func _reputation_for(field: String, key: int) -> void:
	# (not before the setup: the book may still be the file's to take, from_save)
	if not _set_up or not (_reputations is Dictionary) or (_reputations as Dictionary).is_empty():
		return
	for g in Ledger.reputation_gains(_reputations, field, key):
		var rw: Dictionary = Ledger.add_reputation(book, int(g.sno_reputation), int(g.amount), _reputations[int(g.sno_reputation)])
		print("quest: reputation %d: +%d (level %d, %d to the next)" % [int(g.sno_reputation), int(g.amount), int(rw.level), int(rw.to_next)])
		reputation_gained.emit(rw)


## A waypoint the hero found (the record that names it): his from now on (the book's found.waypoints).
func activate_waypoint(sno_waypoint: int) -> bool:
	if book.is_empty():
		book = Ledger.blank()
	return Ledger.activate_waypoint(book, sno_waypoint)


func _give(rw: Dictionary, level: int) -> void:
	await _storage_free()   # items are read from the storage: not beside the worker
	if not is_instance_valid(hero):
		return
	var fight = hero.get("combat")
	if fight != null and int(rw.experience) > 0:
		fight.gain(int(rw.experience))
	if inventory == null:
		return
	if int(rw.gold) > 0:
		inventory.add_currency(inventory.CURRENCY_GOLD, int(rw.gold))
	for sno in rw.items:
		if items == null:
			break
		# ours: the reward item's roll is seeded by the quest and the item, so a quest gives the same thing
		var inst: Dictionary = items.roll(int(sno), level, hash([quest_id, int(sno)]))
		var left := int(inventory.add(inst)) if not inst.is_empty() else 1
		if left > 0:
			print("quest: the reward item %d was not taken (no room, or no such item)" % int(sno))
