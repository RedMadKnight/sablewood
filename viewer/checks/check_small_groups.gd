# A check of the small groups of records: films' sound and subtitles (102), the marks of what is new (181), the sets of charms (109),
# a skill's other element and look (175), the caret (7).
#
#   Godot --headless --path <repo> res://viewer/checks/check_small_groups.tscn -- <game dir> <definitions.json>
extends Node

const Collections = preload("res://viewer/collections.gd")
const Rewards = preload("res://viewer/player_rewards.gd")
const UiProfile = preload("res://viewer/ui_profile.gd")
const Pips = preload("res://viewer/pips.gd")
const MovieSound = preload("res://viewer/movie_sound.gd")
const CharmSets = preload("res://viewer/charm_sets.gd")
const Items = preload("res://viewer/items.gd")
const Stats = preload("res://viewer/stats.gd")
const Combat = preload("res://viewer/combat.gd")
const Remaps = preload("res://viewer/skill_remaps.gd")
const Caret = preload("res://viewer/caret.gd")

var failed := 0
var passed := 0


func _say(good: bool, what: String) -> void:
	if good:
		passed += 1
	else:
		failed += 1
	print("check: %s: %s" % ["ok" if good else "FAIL", what])


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check: FAIL: the game cannot be opened")
		get_tree().quit(2)
		return
	s.set_locale("plpl")
	Game.storage = s
	if args.has("--charms"):
		_charms(s)
		get_tree().quit()
		return
	_films(s)
	_pips(s)
	_charms(s)
	_remaps(s)
	_say(is_equal_approx(snappedf(Caret.frame_seconds(s), 0.001), 0.417), "the caret stands %.3f s and is gone as long" % Caret.frame_seconds(s))
	print("check: %d well, %d not" % [passed, failed])
	get_tree().quit(1 if failed > 0 else 0)


func _films(s) -> void:
	var with_lines := 0
	var out_of_order := 0
	var films := 0
	for e in s.toc_entries(102):
		var j := String(s.record_json(int(e.id)))
		if j == "":
			continue
		films += 1
		var r = JSON.parse_string(j)
		var list := MovieSound._sno(r.get("snoSubtitles"))
		var texts: Dictionary = s.texts(list) if list > 0 else {}
		var lines := MovieSound.lines_of(texts)
		if not lines.is_empty():
			with_lines += 1
		for l in lines:
			if l[1] <= l[0] or String(l[2]).contains("{"):
				out_of_order += 1
				print("  ", e.name, " ", l)
	_say(with_lines > 5 and out_of_order == 0, "%d films, %d with subtitles, each with its time" % [films, with_lines])
	_say(MovieSound.line_at([[1.0, 2.0, "a"], [3.0, 4.0, "b"]], 1.5) == "a" and MovieSound.line_at([[1.0, 2.0, "a"]], 2.5) == "", "a line is said in its time alone")
	var got := MovieSound.read(s, 1690224)
	if not s.has_method("mix_ogg"):
		print("check: left out: the sound (this native library has no mix_ogg)")
		return
	got.mix.wait()
	var w = got.mix.stream
	_say(w is AudioStreamWAV and w.stereo and w.get_length() > 30.0 and not (got.lines as Array).is_empty(), "a film's sound: %.1f s, %d lines" % [w.get_length() if w != null else 0.0, (got.lines as Array).size()])
	if w == null:
		return
	AudioServer.add_bus()
	AudioServer.set_bus_name(AudioServer.bus_count - 1, "Music")
	var said := []
	var m := MovieSound.new()
	m.line.connect(func(x): said.append(x))
	m.begin(self, got)
	_say(AudioServer.is_bus_mute(AudioServer.get_bus_index("Music")), "the world's music is silent under it")
	m.tick(float(got.lines[0][0]) + 0.01)
	_say(m._player != null and m._player.stream == w, "its sound begins once it is mixed")
	m.end()
	_say(said == [got.lines[0][2], ""] and not AudioServer.is_bus_mute(AudioServer.get_bus_index("Music")), "the first line: %s; then the music is back" % str(said))


func _pips(s) -> void:
	var c := Collections.new()
	c.rewards = Rewards.new()
	c.take(Collections.read(s))
	var any := Pips.read(s, 2614793)
	var title := Pips.read(s, 2612839)
	_say(any.size() == 2 and title.size() == 1 and title[0].specific, "the marks' criteria: %s, %s" % [any, title])
	_say(not Pips.lit(any, c), "a new hero has nothing unseen")
	var t := int(c.titles.keys()[0])
	c.rewards.give({"kind": "title", "sno": t})
	_say(Pips.lit(any, c) and Pips.lit(title, c, t) and not Pips.lit(title, c, int(c.titles.keys()[1])), "a title earned lights the button and its own entry")
	_say(not Pips.lit(Pips.read(s, 2614247), c) and not Pips.lit(Pips.read(s, 2612503), c), "not the emblems' mark, nor the shop's")
	var again := Collections.new()
	again.rewards = c.rewards
	again.take(Collections.read(s))
	again.from_save(JSON.parse_string(JSON.stringify(c.to_save())))
	_say(again.is_new("title", t), "a save keeps it unseen")
	var ui = ClassDB.instantiate("SwUi")
	ui.build_frames(s)
	var p := UiProfile.new()
	p.size = Vector2(1920, 1080)
	add_child(p)
	p.setup(s, ui, null)
	p.book = again
	p.show_page("title")
	var dots := p.find_children("Pip", "TextureRect", true, false)
	_say(dots.size() == 2 and dots.all(func(d): return d.texture != null and (d.size as Vector2).distance_to(Vector2(25, 25)) < 0.1), "the profile shows %d marks: the page's and the title's" % dots.size())
	for b in p.find_children("Secondary_Category_RadioButton", "Button", true, false):
		b.mouse_entered.emit()
	_say(not again.is_new("title", t) and not Pips.lit(any, again), "looked at, it is out")
	var old: Dictionary = c.to_save()
	old.erase("seen")
	again.from_save(old)
	_say(again.fresh("title").is_empty(), "what a save from before the marks owns counts as seen")


func _charms(s) -> void:
	var items := Items.new(s)
	var bonus := 0
	for e in s.toc_entries(109):
		var got := CharmSets.of(items, {"snoSetItemBonus": {"sno": int(e.id)}})
		if not got.is_empty() and not (got.tiers as Array).is_empty() and String(got.name) != "" and (got.tiers as Array).all(func(t): return t.need > 1 and t.markup != "" and not String(t.markup).contains("Static Value") and not String(t.markup).contains("?|")):
			bonus += 1
		else:
			print("  not whole: %s %s" % [e.name, str(got)])
	_say(bonus == 45, "%d sets with their tiers' words" % bonus)
	print("  ", "\n  ".join(CharmSets.lines(items, {"record": {"snoSetItemBonus": {"sno": 2245567}}})))


func _remaps(s) -> void:
	var fight := Combat.new(s)
	var st = fight.stats
	var sorc := 0
	for e in s.toc_entries(74):
		if String(e.name) == "Sorcerer":
			sorc = int(JSON.parse_string(s.record_json(int(e.id))).snoActorMale.sno)
	var bolt := 153249
	var plain: Dictionary = st.power_use(sorc, bolt)
	var mod := 0
	for m in st.power_record(bolt).arMods:
		if int(m.dwModId) == 6:
			mod = int(m.szName)
	st.learn({bolt: 1}, {bolt: [mod]})
	var cold: Dictionary = st.power_use(sorc, bolt)
	_say(int(plain.damage_type) == 1 and int(plain.remap) == -1 and int(cold.damage_type) == 3, "Firebolt: kind of damage %d, with its sixth upgrade %d" % [int(plain.damage_type), int(cold.damage_type)])
	_say(int(cold.remap) == 2350115 and int(cold.cast) == 2400623, "its look %d, its cast %d in place of %d" % [int(cold.remap), int(cold.cast), int(plain.cast)])
	var fire := Remaps._hash("Damage_Override_Fire")
	_say(not (cold.tags as Array).has(fire) and (cold.tags as Array).has(Remaps._hash("Damage_Override_Cold")) and not (cold.tags as Array).has(0xe4325724), "its tags changed with it")
	var shown: Dictionary = fight._with_clip(sorc, cold, [])
	_say(str(shown.get("cast_shows", [])).contains("fx2400623@"), "what the cast shows: %s, the clip %d" % [shown.get("cast_shows", []), int(shown.get("swing_effect", -1))])
	# every upgrade of every power that has a look for another element
	var looks := {}
	var n := 0
	var has := 0
	var conditions := 0
	var told := 0
	for e in s.toc_entries(29):
		var name := String(e.name)
		var j := String(s.record_json(int(e.id)))
		if not j.contains('"arDamageRemapConditions":[{'):
			continue
		var p = JSON.parse_string(j)
		has += 1
		conditions += p.arDamageRemapConditions.size()
		told += p.arDamageRemapConditions.filter(func(c): return int(c.unk_a0d2a94) != 0).size()
		if not ["Sorcerer_", "Necromancer_", "Rogue_", "Druid_", "Barbarian_", "Spiritborn_", "Paladin_", "Warlock_"].any(func(x): return name.begins_with(x)):
			continue
		p["__sno"] = int(e.id)
		for m in p.get("arMods", []):
			st.learn({}, {int(e.id): [int(m.szName)]})
			var with := Stats._tags_of(p)
			var type := Stats.damage_type_of(p)
			var look := Remaps.remap(p, type, with)
			if look > 0:
				n += 1
				looks[name] = [look, type]
	st.learn({})
	_say(n > 30, "%d upgrades of %d skills change their look (%d powers have %d conditions, %d of them with unk_a0d2a94)" % [n, looks.size(), has, conditions, told])
