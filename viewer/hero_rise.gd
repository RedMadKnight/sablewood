# The hero rises from the ground and draws his weapons when a cutscene hands him to the player:
# he lies, gets up, takes the weapons into his hands, and only then stands in the play's pose
# and answers the keys. Every clip is the hero's own class's, from the game's records:
#
#   ActorDefinition.arAnimSets[] -> AnimSetDefinition.ptPowerEntryList[] {snoPower, snoAnim,
#       snoFemaleOverrideAnim}: a power is the key of its clip (combat.gd says the same).
#   THE RISING. Two powers put a player on the ground and raise him, each class's "..._Interact"
#     set has both: Player_Event_Faint_WakeUp (the clip "<class>_HTH_event_faint") and
#     Player_Event_Knockdown_WakeUp ("<class>_HTH_reac_knockDown").
#     PowerDefinition.arPhases[]: PowerPhaseLoop {tPhaseName, arPhaseJumps[
#       PhaseJumpDurationReached {tPhaseToJumpTo, flSeconds 2}]}, then PowerPhaseOneShot {tPhaseName}.
#     AnimationDefinition.ptPermutations[].tPhaseName is the phase a permutation is played in: the
#       faint clip has three (the fall, 46 frames; lying, 6 frames, looped; the rising, 61 frames),
#       the power uses the last two. bForceSheath 1: no weapon in the hands while it lasts.
#     A cutscene puts the player into such a power with TriggerEventActorPlayAnimation
#       {dwActorID: the player's object, snonameAnim: the power} near its end (the prologue's
#       Conv_QST_Frac_Pro_Taiga_Cine_PFV at 239.7 of 240.1 s): wake_of() finds it.
#     The opening cutscene (IGC_POP_Main) names no such power, and no record of the first quest or
#       of its start marker says what the player does when it ends: OURS, the rule
#       play.opening_wake_power says which of the two he rises with (prologue.gd asks).
#   THE DRAWING. Unsheath_Weapons, in the anim set of the weapon class held
#     (AnimSetDefinition.ptWeaponClasses holds ItemTypeDefinition.eWeaponClass of a thing worn):
#     "<class>_<weapons>_event_unsheathe", one permutation.
#     HYPOTHESIS: ptPermutations[0].unk_779d247 is the frame the weapons change place (from the
#     back and the hips to the hands). It is 1 or more on every sheathe and unsheathe clip read
#     (12 of 36 frames on the barbarian's two-weapon draw, 15 of 44 on its sheathing) and -1 on
#     every other clip; the clip's effect group has only sounds. A clip without it: OURS, the
#     rule play.draw_show_share of the clip.
#     OURS: the weapons are drawn after every rising (the game draws them when the forced
#     sheathing ends outside a town: no record says so), the rule play.draw_after_wake.
#   Not made: the weapons sheathed on the back and the hips before the draw (inventory_look.gd
#   does not place them: they are hidden until the frame above), the draw's sounds
#   (snoEffectGroup of the clip), the speed a cutscene gives the power (flAnimSpeedScale).
extends RefCounted

const ClipAnim = preload("res://viewer/clip_anim.gd")
const InventoryLook = preload("res://viewer/inventory_look.gd")
const ClipSound = preload("res://viewer/clip_sound.gd")
const Rules = preload("res://viewer/rules.gd")

const KEY_UNSHEATHE := "Unsheath_Weapons"
const POWERS := 29   # the group of PowerDefinition records: a cutscene's snonameAnim of this group is a power


static func _sno(v) -> int:
	if v is Dictionary:
		return int(v.get("sno", -1))
	return int(v) if (v is float or v is int) else -1


static func _rec(storage, id: int) -> Dictionary:
	if id <= 0:
		return {}
	var text: String = storage.record_json(id)
	var r = JSON.parse_string(text) if not text.is_empty() else null
	return r if r is Dictionary else {}


## The power a cutscene leaves the player in: the last TriggerEventActorPlayAnimation on the
## player's object (AddObject eAddType 1) whose snonameAnim is a power. "" when there is none.
## `p`: igc_player.gd prepare()'s answer. Whether the power is one that raises him is read()'s
## to say (its phases).
static func wake_of(p: Dictionary) -> String:
	var heroes := {}
	var last := ""
	var at := -1.0
	for e in p.get("events", []):
		if not (e is Dictionary) or not (e.get("ev") is Dictionary):
			continue
		var ev: Dictionary = e.ev
		if String(e.get("type", "")) == "AddObject":
			heroes[int(ev.get("dwID", -1))] = int(ev.get("eAddType", 0)) == 1
		elif String(e.get("type", "")) == "ActorPlayAnimation" and bool(heroes.get(int(ev.get("dwActorID", -1)), false)):
			var sn = ev.get("snonameAnim")
			if float(e.get("t", 0.0)) >= at:
				at = float(e.get("t", 0.0))
				last = String(sn.get("name", "")) if sn is Dictionary and int(sn.get("group", -1)) == POWERS else ""
	return last


# The entry of the sets under the power of this name: of the set made for a weapon class held,
# else the first that has it. {} when none has.
static func _entry(sets: Array, power: String, classes: Array) -> Dictionary:
	var first := {}
	var by_class := {}   # weapon class -> the first entry of a set made for it
	for s in sets:
		for e in s.get("ptPowerEntryList", []) if s.get("ptPowerEntryList") is Array else []:
			if not (e is Dictionary) or not (e.get("snoPower") is Dictionary) or String(e.snoPower.get("name", "")) != power:
				continue
			if first.is_empty():
				first = e
			for wc in s.get("ptWeaponClasses", []) if s.get("ptWeaponClasses") is Array else []:
				if not by_class.has(int(wc)):
					by_class[int(wc)] = e
	for c in classes:   # in the order given: the right hand's weapon first
		if by_class.has(int(c)):
			return by_class[int(c)]
	return first


# The sound events of a clip's effect group (AnimationDefinition.ptPermutations[].snoEffectGroup),
# in clip_sound.gd's shape, so that it plays them as it plays every clip's. Read here because
# clip_sound.gd leaves out every effect with a weapon filter, and a draw's sounds all have one:
# EffectGroupDefinition.ptEffects[].arWeaponItemTypes names the item types (ItemDefinition
# .snoItemType of the things held) the effect is for; an effect with none is for all. The other
# filters (arMonsterArchetypes, arActorVariantTypes, arTopology) leave an effect out, as there.
# `tables`: the events' own sound tables are read into it (ClipSound.read_table).
static func _events(storage, group: int, types: Array, tables: Dictionary, out: Array, t0 := 0.0, depth := 0) -> Array:
	if group <= 0 or depth > ClipSound.GROUP_DEPTH:
		return out
	for fx in _rec(storage, group).get("ptEffects", []):
		if not (fx is Dictionary) or not (fx.get("tMsgTriggeredEvents") is Dictionary):
			continue
		var mine := true
		for k in ["arMonsterArchetypes", "arActorVariantTypes", "arTopology"]:
			if fx.get(k) is Array and not (fx.get(k) as Array).is_empty():
				mine = false
		var of: Array = fx.get("arWeaponItemTypes", []) if fx.get("arWeaponItemTypes") is Array else []
		if not of.is_empty():
			var held := false
			for t in of:
				held = held or types.has(_sno(t))
			mine = mine and held
		if not mine:
			continue
		var on := []
		for sf in fx.get("snoSurfaces", []) if fx.get("snoSurfaces") is Array else []:
			on.append(_sno(sf))
		for ev in fx.tMsgTriggeredEvents.get("ptTriggerEvent", []):
			if not (ev is Dictionary):
				continue
			var c: Dictionary = ev.get("tConditions", {}) if ev.get("tConditions") is Dictionary else {}
			if int(c.get("bMute", 0)) != 0:
				continue
			var e := {"t": t0 + float(c.get("tDelay", 0.0)), "chance": float(c.get("flChance", 1.0)), "kind": "", "tag": 0, "table": -1, "sound": -1,
				"surfaces": on, "who": int(c.get("dwConditionFlags", 0)) & ClipSound.WHO_MASK}
			match String(ev.get("__type", "")):
				"TriggerEventAddEffectGroup":
					_events(storage, _sno(ev.get("snoEffectGroup")), types, tables, out, float(e.t), depth + 1)
				"TriggerEventVoice":
					e.kind = "voice"
					e.tag = int(ev.get("szVoiceTypeTag", 0))
					e.table = _sno(ev.get("snoVoiceSoundTable"))
				"TriggerEventFoley":
					e.kind = "foley"
					e.tag = int(ev.get("szFoleyTypeTag", 0))
					e.table = _sno(ev.get("snoFoleySoundTable"))
				"TriggerEventSpawnObject", "TriggerEventAddObject":
					var n = ev.get("snoname")
					if n is Dictionary and int(n.get("group", -1)) == ClipSound.SOUND_GROUP:
						e.kind = "sound"
						e.sound = _sno(n)
			if e.kind != "":
				ClipSound.read_table(storage, int(e.table), tables)
				out.append(e)
	return out


static func _anim_of(e: Dictionary, female: bool) -> int:
	if female and _sno(e.get("snoFemaleOverrideAnim")) > 0:
		return _sno(e.get("snoFemaleOverrideAnim"))
	return _sno(e.get("snoAnim"))


## For the worker. The clips of the rising and of the draw, in the order they are played:
## {"steps": [{what, clip, loop, seconds, show_at, events, tables}], "log": [text]}; `events` and
## `tables` are the clip's sounds (_events) and their sound tables.
##   wake_powers the powers' names, the first that has a looped phase is used (a power without
##               one does not put him on the ground: the opening's last key, AnimKey_IGC_pop8560)
##   worn        the record ids of the things in the hands, the right hand's first (their weapon
##               classes choose the draw's set, the first that has one)
##   draw        whether the weapons are drawn after it
##   show_share  where in the draw clip the weapons appear when the clip has no frame for it
static func read(storage, actor: int, female: bool, wake_powers: Array, worn: Array, draw: bool, show_share: float) -> Dictionary:
	var out := {"steps": [], "log": []}
	var app := int((storage.actor_animations(actor) as Dictionary).get("appearance", -1))
	var sets := []
	for s in _rec(storage, actor).get("arAnimSets", []):
		var r := _rec(storage, _sno(s))
		if not r.is_empty():
			sets.append(r)
	var classes := []
	var types := []   # the item types of the weapons worn: which of a clip's sounds are theirs
	for item in worn:
		var type_id := _sno(_rec(storage, int(item)).get("snoItemType"))
		var wc := int(_rec(storage, type_id).get("eWeaponClass", -1))
		if wc > 0 and not classes.has(wc):
			classes.append(wc)
		if wc > 0 and not types.has(type_id):
			types.append(type_id)
	var wake_power := ""
	var anim := -1
	var phases: Array = []
	var lies := false
	for name in wake_powers:
		if lies:
			break
		var w := _entry(sets, String(name), [])
		anim = _anim_of(w, female) if not w.is_empty() else -1
		phases = _rec(storage, _sno(w.get("snoPower"))).get("arPhases", []) if anim > 0 else []
		wake_power = String(name)
		for ph in phases:
			lies = lies or (ph is Dictionary and String(ph.get("__type", "")) == "PowerPhaseLoop")
	if lies:
		var perms: Array = _rec(storage, anim).get("ptPermutations", [])
		for ph in phases:
			var at := -1
			for i in perms.size():
				if at < 0 and perms[i] is Dictionary and int(perms[i].get("tPhaseName", 0)) == int(ph.get("tPhaseName", -1)):
					at = i
			if at < 0:
				continue
			var clip: Dictionary = storage.animation_clip(anim, app, at)
			if not (clip.get("tracks") is Array) or (clip.tracks as Array).is_empty():
				continue
			var loop := String(ph.get("__type", "")) == "PowerPhaseLoop"
			var seconds := float(clip.get("length", 0.0))
			for j in ph.get("arPhaseJumps", []) if ph.get("arPhaseJumps") is Array else []:
				if loop and j is Dictionary and float(j.get("flSeconds", 0.0)) > 0.0:
					seconds = float(j.flSeconds)
			var tables := {}
			var events := _events(storage, _sno(perms[at].get("snoEffectGroup")), types, tables, [])
			out.steps.append({"what": "wake", "clip": clip, "loop": loop, "seconds": seconds, "show_at": -1.0, "events": events, "tables": tables})
			out.log.append("%s phase %d: permutation %d of %d, %.2f s%s, %d sound events" % [wake_power, int(ph.get("tPhaseName", -1)), at, anim, seconds, " (looped)" if loop else "", events.size()])
	else:
		out.log.append("no rising: the sets have no power of %s with a looped phase" % str(wake_powers))
	if lies and draw and not classes.is_empty():
		var u := _entry(sets, KEY_UNSHEATHE, classes)
		var ua := _anim_of(u, female) if not u.is_empty() else -1
		var up: Array = _rec(storage, ua).get("ptPermutations", []) if ua > 0 else []
		var clip2: Dictionary = storage.animation_clip(ua, app, 0) if ua > 0 else {}
		if clip2.get("tracks") is Array and not (clip2.tracks as Array).is_empty():
			var length := float(clip2.get("length", 0.0))
			var fps := float(up[0].get("flFrameRate", 0.0)) if not up.is_empty() and up[0] is Dictionary else 0.0
			var frame := int(up[0].get("unk_779d247", -1)) if not up.is_empty() and up[0] is Dictionary else -1
			var show_at := float(frame) / fps if frame >= 0 and fps > 0.0 else length * show_share
			var tables2 := {}
			var events2 := _events(storage, _sno(up[0].get("snoEffectGroup")) if not up.is_empty() and up[0] is Dictionary else -1, types, tables2, [])
			var said := []
			for e in events2:
				said.append("%s at %.2f s" % [str(storage.sno_info(int(e.sound)).get("name", "?")) if String(e.kind) == "sound" else "%s tag %d" % [e.kind, int(e.tag)], float(e.t)])
			out.steps.append({"what": "draw", "clip": clip2, "loop": false, "seconds": length, "show_at": minf(show_at, length), "events": events2, "tables": tables2})
			out.log.append("%s for the weapon classes %s: clip %d, %.2f s, the weapons at %.2f s (frame %d); sounds for the item types %s: %s" % [KEY_UNSHEATHE, str(classes), ua, length, show_at, frame, str(types), str(said)])
		else:
			out.log.append("no draw: no clip under \"%s\" for the weapon classes %s" % [KEY_UNSHEATHE, str(classes)])
	return out


## Plays read()'s steps on the hero (hero.gd): he neither moves nor answers keys and clicks
## until the last has ended; the things in his hands appear at the draw's frame (at the end when
## there is no draw). Await it. The hero's own loop is held by its `down` (he lies: nothing moves
## him, no clip of his own is started).
## `sounds`: clip_sound.gd (scenes.gd's), which follows the hero's player: told the steps' sound
## events under the steps' clip names, it plays them as any clip's.
## Until the draw's frame the weapons hang sheathed when inventory_look.gd can do that
## (its sheathe(holder, on)); else they are hidden.
## OURS, rule "play.rise_wait_sounds": he lies on (the looped step goes round) for at most that
## many seconds more while the steps' sounds are still being read, so that none is silent; the
## game's own client has them at hand.
## `note`: for a check; "extra" is set to the seconds he lay longer, "risen" when the lying ended.
static func play(hero: Node3D, data: Dictionary, sounds = null, note: Dictionary = {}) -> void:
	var player = hero.get("player") if hero != null and is_instance_valid(hero) else null
	var model = hero.get("model") if hero != null and is_instance_valid(hero) else null
	var steps: Array = data.get("steps", [])
	var skels: Array = (model as Node).find_children("*", "Skeleton3D", true, false) if model is Node else []
	if not (player is AnimationPlayer) or skels.is_empty() or steps.is_empty():
		if model is Node3D:
			InventoryLook.show_held(model, true)
		return
	var lib: AnimationLibrary = (player as AnimationPlayer).get_animation_library("")
	var steered = hero.get("controlled")
	hero.set("controlled", false)
	hero.set("down", true)
	var names := []
	for i in steps.size():
		var n := "rise_%d" % i
		if lib.has_animation(n):
			lib.remove_animation(n)
		var anim: Animation = ClipAnim.build(steps[i].clip, model, skels[0])[0]
		anim.loop_mode = Animation.LOOP_LINEAR if bool(steps[i].loop) else Animation.LOOP_NONE
		lib.add_animation(n, anim)
		names.append(n)
	var tree := hero.get_tree()
	var total := 0.0
	for st in steps:
		total += float(st.seconds)
	var told := {"sounds": [], "done": sounds == null or not is_instance_valid(sounds) or not sounds.has_method("warming")}
	var more := Rules.num("play.rise_wait_sounds", 4.0)
	_tell_sounds(tree, sounds, names, steps, total + more, told)   # not awaited: it waits for clip_sound.gd's own reading
	_sheathe(model, true)
	for i in steps.size():
		var st: Dictionary = steps[i]
		# the first lies at once (the cutscene left him standing in its last frame); the next
		# follow in the clips' own poses
		(player as AnimationPlayer).play(names[i], 0.0 if i == 0 or bool(steps[i - 1].loop) else 0.1)
		var left := float(st.seconds)
		if float(st.show_at) >= 0.0:
			await tree.create_timer(float(st.show_at)).timeout
			if not is_instance_valid(hero) or not is_instance_valid(model):
				return
			_sheathe(model, false)
			InventoryLook.show_held(model, true)
			left -= float(st.show_at)
		if left > 0.0:
			await tree.create_timer(left).timeout
		if bool(st.loop):
			var extra := 0.0
			while extra < more and is_instance_valid(hero) and (not bool(told.done) or (is_instance_valid(sounds) and not (told.sounds as Array).is_empty() and sounds.warming(told.sounds))):
				await tree.create_timer(0.1).timeout
				extra += 0.1
			note["extra"] = float(note.get("extra", 0.0)) + extra
			note["risen"] = true
			if extra > 0.0:
				print("hero rise: he lay %.1f s longer for the sounds (%s)" % [extra, "read" if extra < more else "not all read"])
		if not is_instance_valid(hero) or not is_instance_valid(model):
			return
	_sheathe(model, false)
	InventoryLook.show_held(model, true)
	hero.set("down", false)
	hero.set("controlled", steered)
	if hero.has_method("_play"):
		hero.call("_play", "idle")


## The sounds (SoundDefinition ids) read()'s steps name outright, to be read ahead (clip_sound.gd
## warm()) while the cutscene still plays.
static func sound_ids(data: Dictionary, of_actor: Dictionary = {}) -> Array:
	var out := []
	for st in data.get("steps", []):
		# as play() resolves them: the step's own tables over the actor's (clip_sound.gd data_of)
		var d := {"tables": (of_actor.get("tables", {}) as Dictionary).duplicate(), "voice": of_actor.get("voice", 0),
			"foley": of_actor.get("foley", []), "run": of_actor.get("run", 0)}
		(d.tables as Dictionary).merge(st.get("tables", {}))
		for e in st.get("events", []):
			var snd: int = ClipSound.event_sound(d, e, true)
			if snd > 0 and not out.has(snd):
				out.append(snd)
	return out


# The weapons to their sheath places and shown (on), or back to the hands (off): inventory_look.gd's
# sheathe(holder, on).
static func _sheathe(model, on: bool) -> void:
	if not (model is Node3D) or not is_instance_valid(model):
		return
	InventoryLook.sheathe(model, on)


# clip_sound.gd reads the hero's sounds once, when it first follows him (after the cutscene): asked
# until it has them (for the length of the steps at most), then given the steps' events under
# their clip names; the sounds themselves are put on its list to read ahead.
static func _tell_sounds(tree: SceneTree, sounds, names: Array, steps: Array, seconds: float, told: Dictionary) -> void:
	var waited := 0.0
	while waited <= seconds:
		if sounds == null or not is_instance_valid(sounds) or not sounds.has_method("data_of"):
			return
		var d: Dictionary = sounds.data_of(int(sounds.get("hero_actor")))
		if not d.is_empty():
			var n := 0
			for i in steps.size():
				var evs: Array = steps[i].get("events", [])
				(d.clips as Dictionary)[names[i]] = evs
				(d.tables as Dictionary).merge(steps[i].get("tables", {}))
				for e in evs:
					var snd: int = ClipSound.event_sound(d, e, true)
					if snd > 0 and sounds.has_method("warm"):
						sounds.warm([snd], true)
						(told.get("sounds", []) as Array).append(snd)
				n += evs.size()
			print("hero rise: %d sound events told to the clip sounds after %.1f s" % [n, waited])
			told["done"] = true
			return
		await tree.create_timer(0.1).timeout
		waited += 0.1
