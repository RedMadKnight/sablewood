# A check of viewer/collections.gd on the game's records, its save, the profile's window (ui_profile.gd) and the action wheel.
#
#   Godot --headless --path <repo> res://viewer/checks/check_collections.tscn -- <game dir> <definitions.json>
extends Node

const Collections = preload("res://viewer/collections.gd")
const Rewards = preload("res://viewer/player_rewards.gd")

var passed := 0
var failed := 0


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
	var c := Collections.new()
	c.rewards = Rewards.new()
	c.take(Collections.read(s))
	_say(c.lore.size() > 300 and c.lore.size() < 422, "%d lore entries outside the seasons" % c.lore.size())
	_say(c.emotes.size() > 150 and c.titles.size() > 1100 and c.emblems.size() > 90, "%d emotes, %d titles, %d emblems" % [c.emotes.size(), c.titles.size(), c.emblems.size()])
	_say(c.owned("emote").size() == 13 and c.owned("emblem").size() == 3 and c.owned("title").is_empty(), "a new hero has 13 emotes, 3 emblems, no title")
	_say(c.wheel_first.size() == 8 and c.emotes.has(c.emote_at(1)) and c.emote_at(0) == -1, "the wheel's first places: %s" % str(c.wheel_first))

	# a book: the actor names its lore
	var id := Collections.lore_of_actor(s, 540101)
	_say(c.lore.has(id) and c.learn(id) and not c.learn(id), "a journal gives its lore once: %s" % c.lore.get(id, {}).get("name", "?"))
	_say(c.lore_of_talk(int(c.lore[id].conv)) == id, "its conversation names it too")
	_say(Collections.words(s, int(c.lore[id].conv)).length() > 100, "its words: %s" % Collections.words(s, int(c.lore[id].conv)).left(120).replace("\n", " "))
	_say(Collections.lore_of_actor(s, 233126) == -1, "a thing without lore gives none")

	# titles: only owned ones are worn, both halves together
	var pre := -1
	var suf := -1
	for t in c.titles:
		if c.titles[t].suffix:
			suf = t
		else:
			pre = t
	c.wear("title", pre)
	_say(c.prefix == -1, "a title not earned is not worn")
	for t in [pre, suf]:
		c.rewards.give({"kind": "title", "sno": t})
		c.wear("title", t)
	_say(c.prefix == pre and c.suffix == suf and c.title(func(x): return x).contains(" "), "both halves: %s" % c.title(func(x): return x))
	c.wear("emblem", c.first_emblems[1])
	c.put_emote(9, c.first_emotes[2])
	var d := Collections.new()
	d.from_save(JSON.parse_string(JSON.stringify(c.to_save())))
	_say(d.to_save() == c.to_save() and d.emblem == c.first_emblems[1] and d.wheel.get(9) == c.first_emotes[2], "the save gives it back")

	# the emote's clip
	var fight = load("res://viewer/combat.gd").new(s)
	var use: Dictionary = fight.hero_skill(75000 if args.size() < 3 else int(args[2]), int(c.emotes[c.first_emotes[0]].power))
	print("  the greeting's use: anim %s" % use.get("anim", "none"))

	var ui = ClassDB.instantiate("SwUi")
	if ui != null and ui.build_frames(s) != null:
		get_window().size = Vector2i(1920, 1200)
		var p = load("res://viewer/ui_profile.gd").new()
		add_child(p)
		p.setup(s, ui, null)
		p.book = c
		p.hero_name = func(): return {"name": "Próba", "class": "Barbarzyńca"}
		_say(p._shown(c.titles[pre].name) != "" and not c.title(p._shown).contains("[") and not c.title(p._shown).contains("|"), "his title reads: %s" % c.title(p._shown))
		p.hero_name = func(): return {"name": "Próba", "class": "Barbarzynka", "female": true}
		var bare := 0
		for t in c.titles:
			var one: String = p._shown(c.titles[t].name)
			if one == "" or one.contains("|") or one.contains(":"):
				bare += 1
				print("  badly read: %d %s -> %s" % [t, c.titles[t].name, one])
		_say(bare == 0 and c.title(p._shown).split(" ").size() > 2, "hers: %s; %d titles badly read" % [c.title(p._shown), bare])
		p.open()
		_say(p.is_open() and p._left.get_child_count() == 4, "the profile: %d chapters" % p._left.get_child_count())
		_say(p._right.get_child_count() == 3, "the card and two titles: %d" % p._right.get_child_count())
		_say(p._right.get_child(0).custom_minimum_size.y > 50, "the card is %s" % p._right.get_child(0).custom_minimum_size)
		for n in [["emblem", 1 + 6], ["emote", 1 + 26], ["lore", 1 + 1]]:
			p.show_page(n[0])
			_say(p._right.get_child_count() == n[1], "page %s: %d rows" % [n[0], p._right.get_child_count()])
		var w = load("res://viewer/ui_social_wheel.gd").new()
		add_child(w)
		w.setup(s, ui, c)
		w.open()
		var seen: int = w._wheel.find_children("Wheel_Input_Emote", "", true, false).filter(func(b): return b.is_visible_in_tree() and b.size.x > 50).size() if w._wheel != null else 0
		_say(seen == 8, "the wheel has %d places" % seen)
		var spots := {}
		for b in w._wheel.find_children("Wheel_Input_Emote", "", true, false).filter(func(x): return x.is_visible_in_tree()):
			spots[b.global_position.round()] = true
		_say(spots.size() == 8, "each at its own spot: %s" % str(spots.keys()).left(200))
	print("check_collections: %d ok, %d failed" % [passed, failed])
	get_tree().quit(1 if failed > 0 else 0)
