# Prints what clip_sound.gd, voice_lines.gd and ui_sound.gd read from the game's records, and
# checks it against what swprobe showed on the prologue's own records:
#   a monster's and the hero's clip sounds and the sounds of their blows on each other,
#   the duck of the music under a voice (the Init bank) and a conversation's voice samples,
#   the click, mouse-over, open and close sounds of a UI dialog's controls.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_fight_ui_sound.gd -- <game dir> <definitions.json>
#       [monster=<ActorDefinition>] [hero=<ActorDefinition>] [conv=<ConversationDefinition>] [dialog=<UIDialogDefinition>] [decode=0]
#
# Defaults: the prologue's warg (1252106), the barbarian (176832), the first quest's first panel
# talk (638991), the inventory (157080). The expectations hold for the defaults only.
# A script error would leave it hanging: run it under `timeout`.
extends SceneTree

var ClipSound = null
var VoiceLines = null
var WwiseMusic = null
var UiSound = null
var ItemSound = null
var Combat = null
var Stats = null

var s
var failed := 0
var decode := true


func _expect(ok: bool, what: String) -> void:
	print("%s: %s" % ["ok" if ok else "FAIL", what])
	if not ok:
		failed += 1


func _name(id: int) -> String:
	return "%d %s" % [id, s.sno_info(id).get("name", "?")] if id > 0 else "none"


func _playable(sound: int) -> String:
	if sound <= 0 or not decode:
		return ""
	var ogg: PackedByteArray = s.sound_ogg(sound)
	return ", Ogg %d bytes" % ogg.size() if not ogg.is_empty() else ", NOT READ (%s)" % s.get_error()


# The windows name Game, which stands only after _initialize: the scripts are loaded in _run.
func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	ClipSound = load("res://viewer/clip_sound.gd")
	VoiceLines = load("res://viewer/voice_lines.gd")
	WwiseMusic = load("res://viewer/wwise_music.gd")
	UiSound = load("res://viewer/ui_sound.gd")
	ItemSound = load("res://viewer/item_sound.gd")
	Combat = load("res://viewer/combat.gd")
	Stats = load("res://viewer/stats.gd")
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("usage: -- <game dir> <definitions.json> [monster=] [hero=] [conv=] [dialog=] [decode=0]")
		quit(2)
		return
	s = SwStorage.new()
	if not s.open(args[0]) or not s.load_definitions(args[1]):
		print("cannot open: ", s.get_error())
		quit(1)
		return
	var monster := 1252106
	var hero := 176832
	var conv := 638991
	var dialog := 157080
	for a in args.slice(2):
		if a.begins_with("monster="):
			monster = int(a.trim_prefix("monster="))
		elif a.begins_with("hero="):
			hero = int(a.trim_prefix("hero="))
		elif a.begins_with("conv="):
			conv = int(a.trim_prefix("conv="))
		elif a.begins_with("dialog="):
			dialog = int(a.trim_prefix("dialog="))
		elif a.begins_with("decode="):
			decode = a.trim_prefix("decode=") != "0"
	var defaults := monster == 1252106 and hero == 176832

	# ---- clips: the monster's as scenes.gd builds them, the hero's as step_sound.gd is given them
	print("== clip sounds")
	var fight = Combat.new(s)
	var data := {}
	for who in [[monster, false], [hero, true]]:
		var actor := int(who[0])
		var an: Dictionary = s.actor_animations(actor).get("animations", {})
		var anims := {}
		var keys = [["idle", "AnimKey_Neutral"], ["walk", "AnimKey_Walk"], ["run", "AnimKey_Run"], ["death", Stats.death_key(an, 0)]] + fight.clip_slots(actor, an)
		if bool(who[1]):
			keys.append(["attack", ""])
			anims["attack"] = int(fight.hero_attack(actor).get("anim", -1))
		for k in keys:
			if an.has(k[1]):
				anims[k[0]] = int(an[k[1]])
		var d = ClipSound.read(s, actor, anims)
		data[actor] = d
		print("actor %s: voice table %s, foley tables %s, run table %s, hit-by table %s, weapon hit sound %d" % [_name(actor), _name(int(d.voice)),
			(d.foley as Array).map(func(t): return _name(int(t))), _name(int(d.run)), _name(int(d.hit_by)), int(d.hit_sound)])
		for name in d.clips:
			print("  clip \"%s\" (animation %s): %d sound events" % [name, _name(int(anims[name])), (d.clips[name] as Array).size()])
			for e in d.clips[name]:
				var sound = ClipSound.event_sound(d, e, bool(who[1]))
				var heard: bool = int(e.who) == 0 or (int(e.who) & (ClipSound.WHO_OWN if bool(who[1]) else ClipSound.WHO_ENEMY)) != 0
				print("    %.3f s %s tag %d chance %.2f%s -> %s%s" % [float(e.t), e.kind, int(e.tag), float(e.chance), "" if heard else " (another listener's: not played)",
					_name(sound) if String(e.kind) != "step" else "(by the ground's surface)", _playable(sound)])
	var m: Dictionary = data[monster]
	var h: Dictionary = data[hero]
	var hero_hits = ClipSound.hit_sound(m, h, true)
	var monster_hits = ClipSound.hit_sound(h, m, false)
	print("the hero's blow on the monster -> %s%s" % [_name(hero_hits), _playable(hero_hits)])
	print("the monster's blow on the hero -> %s%s" % [_name(monster_hits), _playable(monster_hits)])
	if defaults:
		var of := func(clip: String, kind: String) -> Array:
			var out := []
			for e in m.clips.get(clip, []):
				if String(e.kind) == kind:
					out.append(ClipSound.event_sound(m, e, false))
			return out
		_expect((of.call("attack", "voice") as Array).has(187950), "the warg's attack clip has its attack voice (Play_MON_Warg_VOX_Attack)")
		_expect((of.call("attack", "foley") as Array).has(748882), "the warg's attack clip has the bite's whoosh (Play_MON_Warg_Attack_Bite_Whoosh)")
		_expect((of.call("death", "voice") as Array).has(195927), "the warg's death clip has its death voice (Play_MON_Warg_VOX_Death)")
		_expect((of.call("hit", "voice") as Array).has(194922), "the warg's hit clip has its get-hit voice (Play_MON_Warg_VOX_GetHit)")
		_expect(hero_hits == 155616, "the barbarian's blow on the warg is Play_IMP_Combat_Blade (155616)")
		_expect(monster_hits == 417770, "the warg's blow on the hero is Play_IMP_Combat_Bite_3P_Enemy (417770)")

	# ---- the music under a voice, a conversation's samples
	print("== voice lines")
	var dk = VoiceLines.duck(s)
	print("duck of the music under a voice: %s" % dk)
	_expect(bool(dk.found), "the Init bank has a duck of the music bus by a bus under the dialog bus")
	if defaults:
		_expect(is_equal_approx(float(dk.db), -6.0) and is_equal_approx(float(dk.out), 1.0) and is_equal_approx(float(dk.in), 2.0), "it is -6 dB, 1 s down, 2 s back")
	var ix = VoiceLines.index(s, conv)
	print("conversation %s: voice bank %s, %d nodes" % [_name(conv), _name(int(ix.bank)), (ix.nodes as Dictionary).size()])
	_expect(int(ix.bank) > 0, "the conversation has a voice bank of its name")
	var read_ok := 0
	var lines := 0
	for node in ix.nodes:
		var place := int(ix.nodes[node])
		if place < 0:
			continue
		lines += 1
		var note := ""
		if decode and int(ix.bank) > 0:
			var ogg: PackedByteArray = s.speech_ogg(int(ix.bank), place)
			var st: AudioStreamOggVorbis = AudioStreamOggVorbis.load_from_buffer(ogg) if not ogg.is_empty() else null
			note = ", %.1f s" % st.get_length() if st != null else ", not read"
			if st != null:
				read_ok += 1
		print("  node %d -> sample %d%s" % [int(node), place, note])
	if decode:
		_expect(read_ok > 0, "%d of %d nodes' samples are read as Ogg" % [read_ok, lines])

	# ---- a dialog's control sounds
	print("== UI sounds")
	var dialogs := {}
	var map = UiSound.read(s, dialog)
	dialogs[dialog] = map
	var counts := {"click": 0, "over": 0, "open": 0, "close": 0}
	var shown := 0
	for hsh in map:
		var line := []
		for kind in counts:
			var sound = UiSound.sound_of(s, dialogs, dialog, int(hsh), kind)
			if sound > 0:
				counts[kind] += 1
				line.append("%s %s" % [kind, _name(sound)])
		if not line.is_empty() and shown < 40:
			shown += 1
			print("  %s: %s" % [map[hsh].name, ", ".join(line)])
	print("dialog %s: %d controls; with a sound: %s (%d dialogs read for parent styles)" % [_name(dialog), map.size(), counts, dialogs.size()])
	_expect(int(counts.click) > 0 and int(counts.over) > 0, "controls of the dialog have click and mouse-over sounds")
	if dialog == 157080:
		_expect(UiSound.sound_of(s, dialogs, dialog, UiSound.name_hash("sort_inventory"), "click") == 675984, "sort_inventory clicks with Play_UI_Menu_Inv_Sort (675984)")
		_expect(UiSound.sound_of(s, dialogs, dialog, UiSound.name_hash("StatDetailsButton"), "click") == 137607, "StatDetailsButton clicks with Play_UI_Menu_Generic_Button_Click (137607)")
		_expect(int(counts.click) >= 16, "controls whose own style gives no click take it from a parent style (9 have it inline, 16 in all)")
	# ---- a thing's sounds (item_sound.gd); the defaults: a sword, a helm, a health potion
	print("== item sounds")
	for item in [440996, 448025, 946301]:
		var info = ItemSound.read(s, item)
		var line := []
		for act in ["equip", "pickup", "drop", "use", "buy", "sell", "craft", "repair", "salvage"]:
			line.append("%s %s" % [act, _name(ItemSound.sound_for(info, act))])
		print("  item %s: weapon hit sound %d; %s" % [_name(item), int(info.hit_sound), ", ".join(line)])
	var sword = ItemSound.read(s, 440996)
	_expect(ItemSound.sound_for(sword, "equip") == 290458, "the sword is put on with Play_UI_INV_Sword (290458)")
	_expect(ItemSound.sound_for(sword, "pickup") == 1096831, "it is picked up with Play_UI_INV_Sword_Pickup (1096831)")
	_expect(ItemSound.sound_for(sword, "drop") == 291034, "it lands with Play_UI_INV_Sword_Landing (291034)")
	_expect(int(sword.hit_sound) == 1, "its weapon hit sound is 1 (Blade)")
	_expect(ItemSound.sound_for(ItemSound.read(s, 946301), "use") == 291067, "the potion, with no use sound of its own, is used with its inventory sound (291067)")
	# ---- the hero's rustle by what he wears: the helm 448025 (HLM_crft25) on the barbarian
	var helm = ItemSound.read(s, 448025)
	var fdef = ItemSound.foley_defaults(s)
	var wf = ClipSound.worn_foley(s, hero, [[1, int(helm.foley_tag)]], fdef)
	print("== worn foley: helm tag %d -> tables %s (%d default tags)" % [int(helm.foley_tag), str(wf.foley), fdef.size()])
	for t in wf.foley:
		print("  %s" % _name(int(t)))
	_expect(int(helm.foley_tag) != 0 and fdef.size() > 100, "the helm has a material tag and the globals give default tables")
	_expect((wf.foley as Array).size() == 1 and (wf.tables as Dictionary).has(int(wf.foley[0])), "the worn helm gives one foley table, read")
	# ---- the other interface sounds of the dialog's styles (right click, hold, boxes, lists, bars)
	var more := {}
	for hsh in map:
		for kind in UiSound.MORE.values():
			var sound = UiSound.sound_of(s, dialogs, dialog, int(hsh), kind)
			if sound > 0:
				more[kind] = int(more.get(kind, 0)) + 1
				if int(more[kind]) == 1:
					print("  first \"%s\": %s of %s" % [kind, _name(sound), map[hsh].name])
	print("== other UI sounds in dialog %d: %s" % [dialog, str(more)])
	# ---- the place's reverb states do not change the playlist the music's own states pick
	var mus = JSON.parse_string(s.record_json(1440083))   # Music_Frac_Nevesk
	var rev = JSON.parse_string(s.record_json(351325))    # Reverb_Generic_Outdoor_Town
	if mus is Dictionary and rev is Dictionary:
		var se = WwiseMusic.sound_event(s, WwiseMusic._sno(mus.get("tPlayEvent")))
		var bank = WwiseMusic.open(s, int(se.bank))
		var st = WwiseMusic.states_of(mus.get("ptStateValues"))
		var both = WwiseMusic.states_of(rev.get("ptStateValues"))
		both.merge(st, true)
		var d1 = WwiseMusic.describe(bank, int(se.event), st)
		var d2 = WwiseMusic.describe(bank, int(se.event), both)
		print("== music with the reverb's states: path %s -> %s" % [str(d1.get("path")), str(d2.get("path"))])
		_expect(str(d1.get("path")) == str(d2.get("path")) and int(d2.get("segments", 0)) > 0, "the village music's playlist is the same under the reverb's states")
	# ---- the weather's sound of the village (level area 448837, by its parents' chain)
	var WeatherS = load("res://viewer/weather.gd")
	var la = JSON.parse_string(s.record_json(448837))
	var wfields = WeatherS._merged(s, WwiseMusic._sno(la.get("snoWeather"))).get("hOptionalWeatherFields") if la is Dictionary else null
	print("== weather sound of level area 448837: %s" % _name(WwiseMusic._sno(wfields.get("snoSound")) if wfields is Dictionary else -1))
	_expect(wfields is Dictionary and WwiseMusic._sno(wfields.get("snoSound")) == 967171, "the village's weather sounds with Play_Amb_FracPeaks_Weather_Snow (967171)")
	# ---- the dungeon of world 450383: its entry tile's scene 242255 -> audio context -> music,
	# ambience, reverb; the music's event must lead to a playlist in its bank
	var tile = JSON.parse_string(s.record_json(242255))
	var dctx = JSON.parse_string(s.record_json(WwiseMusic._sno(tile.get("snoAudioContext")))) if tile is Dictionary else null
	if dctx is Dictionary:
		var dm = JSON.parse_string(s.record_json(WwiseMusic._sno(dctx.get("snoMusic"))))
		var dr = JSON.parse_string(s.record_json(WwiseMusic._sno(dctx.get("snoReverb"))))
		var dse = WwiseMusic.sound_event(s, WwiseMusic._sno(dm.get("tPlayEvent")))
		var dbank = WwiseMusic.open(s, int(dse.bank))
		var dst = WwiseMusic.states_of(dr.get("ptStateValues")) if dr is Dictionary else {}
		dst.merge(WwiseMusic.states_of(dm.get("ptStateValues")), true)
		var dd = WwiseMusic.describe(dbank, int(dse.event), dst)
		print("== dungeon tile 242255: context %s, music %s (bank %d, path %s, %d segments), ambience %s, reverb %s" % [_name(WwiseMusic._sno(tile.get("snoAudioContext"))),
			_name(WwiseMusic._sno(dctx.get("snoMusic"))), int(dse.bank), str(dd.get("path")), int(dd.get("segments", 0)), _name(WwiseMusic._sno(dctx.get("snoAmbient"))), _name(WwiseMusic._sno(dctx.get("snoReverb")))])
		_expect(int(dd.get("segments", 0)) > 0, "the dungeon's music leads to a playlist in its bank")
		var first: Dictionary = dd.get("first", {})
		_expect(int(first.get("missing", 1)) == 0, "the first segment's files are in the bank (%s)" % str(first.get("clips", [])).left(120))
	# ---- the sounds of the effect groups the game's code starts (item_sound.gd effect)
	for gname in ["global_levelUp", "resurrection_backToLife", "player_global_potionPickup", "player_global_gainedHealth"]:
		var gid := -1
		for x in s.toc_entries(14):
			if String(x.name) == gname:
				gid = int(x.id)
		var gev := []
		ClipSound._group_events(s, gid, 0.0, 0, gev)
		var own := []
		for e in gev:
			if String(e.kind) == "sound" and (int(e.who) == 0 or (int(e.who) & ClipSound.WHO_OWN) != 0):
				own.append(_name(int(e.sound)))
		print("== effect group %s (%d): %s" % [gname, gid, str(own)])
		_expect(not own.is_empty(), "%s gives a sound for the hero himself" % gname)
	var gold = ItemSound.read(s, 52231)   # Gold1
	print("== gold: lands %s, picked up %s" % [_name(ItemSound.sound_for(gold, "land")), _name(ItemSound.sound_for(gold, "pickup"))])
	_expect(ItemSound.sound_for(gold, "pickup") == 1096790 and ItemSound.sound_for(gold, "land") == 341986, "gold lands and is picked up with its own sounds")
	var stash := {}
	_expect(UiSound.sound_of(s, stash, 4044, UiSound.name_hash("StashContainer_Default"), "open") == 390403, "the chest opens with Play_UI_Menu_Stash_Open (390403)")
	_expect(UiSound.sound_of(s, stash, 4044, UiSound.name_hash("StashContainer_Default"), "close") == 390404, "and closes with Play_UI_Menu_Stash_Close (390404)")
	print("%s" % ("PASS" if failed == 0 else "FAILED: %d" % failed))
	quit(0 if failed == 0 else 1)
