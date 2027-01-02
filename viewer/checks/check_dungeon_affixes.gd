# A check of the dungeons' affixes (dungeon_affixes.gd), their keys (dungeon_keys.gd) and their list (ui_dungeon_affixes.gd).
#
#   Godot --headless --path <repo> res://viewer/checks/check_dungeon_affixes.tscn -- <game dir> <definitions.json>
extends Node

const Affixes = preload("res://viewer/dungeon_affixes.gd")
const Keys = preload("res://viewer/dungeon_keys.gd")
const List = preload("res://viewer/ui_dungeon_affixes.gd")
const Stats = preload("res://viewer/stats.gd")
const Loot = preload("res://viewer/loot.gd")
const MonsterCasts = preload("res://viewer/monster_casts.gd")
const GameText = preload("res://viewer/game_text.gd")
const SIGIL := 357908
const FOE := 420318               # Andariel: a boss by her record

# What dungeon_keys.gd asks of the play scene.
class Play extends RefCounted:
	var tiles := {}
	var plan := {"world": 69068}
	var view = null
	var bag = null
	var progress = null


var failed := 0


func _say(good: bool, what: String) -> void:
	failed += int(not good)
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
	_words()
	_say(Affixes.path(s, "plpl") != "", "the file of what they give")
	var d := Affixes.data(s)
	var by := {}
	for id in d.affixes:
		by[d.affixes[id].name] = int(id)
	_say(d.affixes.size() == s.toc_entries(135).size(), "all %d read" % d.affixes.size())
	var done: Array = d.affixes.values().filter(func(a): return not a.does.is_empty())
	_say(done.size() > 40, "%d carried out; %d have a power, %d an event, %d a monster affix" % [done.size(), _with(d, "powers"), _with(d, "events"), _with(d, "monster_affixes")])
	_say((d.worlds as Dictionary).size() == 145, "%d worlds have affixes of their own" % d.worlds.size())

	var read := Keys.read(s)
	var k := Keys.new()
	k.data = read.data
	k.words = read.words
	k._met = read.met
	var kind := Affixes.kind_of(d, SIGIL)
	_say(kind.name == "NightmareDungeon" and kind.dungeons.size() == 103, "the sigil opens a %s: %d dungeons, %d affixes" % [kind.name, kind.dungeons.size(), kind.affixes.size()])
	_say(["1270445", "1270451", "1270459", "1270480", "1270482", "2087753"].all(func(i): return int(d.like.get(i, 0)) == SIGIL) and Affixes.kind_of(d, 1270451) == kind and Affixes.kind_of(d, 2167736).name == "BrimstoneKeep", "the regions' sigils too; keys of the same use: %d" % d.like.size())
	print("check: the kinds of keys: %s" % str(d.kinds.filter(func(x): return int(x.item) > 0).map(func(x): return [x.name, int(x.item), x.dungeons.size(), x.affixes.size()])))
	var tributes: Dictionary = d.tributes
	_say(tributes.size() > 15, "%d tributes are offered" % tributes.size())
	var ranks := {"2077995": 3, "2125688": 2, "2125047": 4, "2125049": 5}      # (the number in the names of their affixes)
	var odd := []
	for i in ranks:
		var t: Dictionary = tributes.get(i, {"kind": "", "tiers": [], "affixes": []})
		if t.kind != "X1_Undercity" or t.tiers != [2.0, 3.0] or not (t.affixes as Array).any(func(a): return String(d.affixes[str(int(a))].name).contains("HealthGlobePenalty_%d" % ranks[i])):
			odd.append(i)
	_say(odd.is_empty(), "each with its own affixes %s" % str(odd))
	_say(tributes.values().filter(func(t): return (t.affixes as Array).is_empty()).size() <= 1, "without any: %s" % str(tributes.keys().filter(func(t): return (tributes[t].affixes as Array).is_empty()).map(func(t): return s.sno_info(int(t)).name)))
	var offered: Dictionary = k.of_key({"sno": 2125049, "seed": 4, "quality": 0})
	_say(offered.world in [1877410, 1877421, 1877428, 2061553, 2061560, 2086292, 2061529, 2061543, 2086304] and k.holds(offered.condition), "one opens a part of the Undercity: %s" % str(k.lines_of({"sno": 2125049, "seed": 4, "quality": 0}).map(func(l): return l[0])))
	var seen := {}
	var worlds := {}
	var bad := []
	for i in 600:
		var legendary := i % 2 == 1
		var key := {"sno": SIGIL, "seed": i, "quality": 3 if legendary else 2}
		var run: Dictionary = k.of_key(key)
		worlds[run.world] = true
		var levels: Array = kind.legendary if legendary else kind.rare
		var counts := {}
		var families := {}
		for id in run.affixes:
			var a: Dictionary = d.affixes[str(id)]
			seen[a.name] = int(seen.get(a.name, 0)) + 1
			counts[int(a.category)] = int(counts.get(int(a.category), 0)) + 1
			if a.unique and families.has(a.family) or not Affixes.may(d, id, run.tier, k.holds):
				bad.append(a.name)
			families[a.family] = true
		var row := {}
		for t in kind.tiers:
			if int(t.tier) > 0 and int(t.tier) <= int(run.tier):
				row = t
		for c in 5:
			if not row.is_empty() and int(counts.get(c, 0)) != int(row.counts[c]):
				bad.append([run.tier, c, counts, row.counts])
		if int(run.tier) < int(levels[0]) or int(run.tier) > int(levels[1]) or k.of_key(key) != run:
			bad.append(run)
	_say(bad.is_empty(), "600 keys: tiers, counts and families as the records say %s" % str(bad.slice(0, 4)))
	_say(worlds.size() > 90, "they lead to %d dungeons" % worlds.size())
	print("check: drawn: %s" % str(seen))
	print("check: of those not carried out: %s" % str(Array(seen.keys()).filter(func(n): return d.affixes[str(by[n])].does.is_empty())))
	var lines: Array = k.lines_of({"sno": SIGIL, "seed": 5, "quality": 3})
	_say(lines.size() >= 3 and lines.all(func(l): return String(l[0]) != "" and not String(l[0]).contains("{s1}")), "a key's lines: %s" % str(lines.map(func(l): return l[0])))
	_say(k.of_key({"sno": 12345, "seed": 1}).is_empty() and k.lines_of({}).is_empty(), "another thing is no key")

	_numbers(s, d, by)
	k.active = k.of_key({"sno": SIGIL, "seed": 5, "quality": 3})
	var world := int(k.active.world)
	k.enter(world)
	_say(k.here == k.active.affixes, "in the dungeon it opened they hold: %s" % str(k.names(k.here)))
	k.enter(-1)
	_say(k.here.is_empty() and Affixes.now.is_empty(), "outside they do not")
	var play := Play.new()
	k.play = play
	k.active = {}
	k.use({"sno": 1270451, "seed": 5, "quality": 3})
	k._process(0.1)
	world = int(k.active.get("world", -1))
	_say(world > 0 and k.here.is_empty(), "a region's sigil used: %s is open, the hero not in it yet" % k.name_of(world))
	play.tiles = {"world": world}
	k._process(0.1)
	_say(k.here == k.active.affixes, "he goes in: they hold")
	play.tiles = {}
	k._process(0.1)
	_say(k.here.is_empty(), "he leaves: they do not")
	Affixes.put(d, [by["Minor_Monster_Lifesteal"] if by.has("Minor_Monster_Lifesteal") else int(d.affixes.keys().filter(func(i): return d.affixes[i].does.any(func(e): return e.what == "steal"))[0])])
	var wolf := {"actor": 187941, "life": 10.0, "life_max": 100.0}
	Affixes.rank_of = func(_a): return 0
	k.steal(100.0, wolf)
	_near(float(wolf.life), 10.0 + 100.0 * Affixes.more("steal"), "his blow heals him")
	Affixes.rank_of = Callable()
	k.enter(-1)
	Affixes.put({}, [])
	var own: Array = d.worlds.keys().filter(func(w): return not Affixes.own_of(d, int(w), k.holds).is_empty())
	k.enter(int(own[0]))
	_say(not k.here.is_empty(), "%d worlds have their own in force now, as %s: %s" % [own.size(), own[0], str(k.here.map(func(i): return d.affixes[str(i)].name))])
	var other := Keys.new()
	other.from_save(JSON.parse_string(JSON.stringify(k.to_save())))
	_say(other.active == k.active, "kept with the game")
	k.enter(-1)
	while not Game.worker_free():      # (it reads the events of the worlds entered; the list waits for it in a play too)
		await get_tree().process_frame

	var UiStorage = load("res://viewer/ui_storage.gd") if ResourceLoader.exists("res://viewer/ui_storage.gd") else null
	var ui = UiStorage.new(s) if UiStorage != null else ClassDB.instantiate("SwUi") if ClassDB.class_exists("SwUi") else null
	var list := List.new()
	add_child(list)
	list.setup(s, ui)
	list.size = Vector2(1920, 1080)
	list.tell(k.listed(k.active.affixes))
	list.open()
	await get_tree().process_frame
	var titles := list.find_children("Dungeon_Affix_Title", "", true, false)
	_say(list.visible and titles.size() == k.listed(k.active.affixes).size(), "the list shows %d" % titles.size())
	var boxes: Array = list._root.get_children().map(func(c): return Rect2(c.position, c.size)) if list._root != null else []
	_say(boxes.size() > 0 and boxes[0].position == Vector2(40, 114) and range(1, boxes.size()).all(func(i): return boxes[i].position.y >= boxes[i - 1].end.y), "where the map's stack is, one under another: %s" % str(boxes))
	list.tell([])
	_say(not list.visible, "none: no list")
	other.free()
	k.free()
	print("check: %s" % ("all well" if failed == 0 else "%d FAILED" % failed))
	get_tree().quit(1 if failed > 0 else 0)


func _with(d: Dictionary, what: String) -> int:
	return d.affixes.values().filter(func(a): return a.has(what)).size()


# The sentences, without the game's own.
func _words() -> void:
	_say(Affixes.of_text("Monsters gain 30% extra life.") == [{"what": "life", "v": 0.3}], "a plain sentence")
	_say(Affixes.of_text("Monsters take 60% less Burning damage.") == [{"what": "taken", "v": -0.6, "element": 1, "dot": true}], "an element over time")
	_say(Affixes.of_text("Monsters take 40% less Fire damage")[0].dot == false, "an element")
	_say(Affixes.of_text("Monsters gain 30% extra life while the moon is full.").is_empty() and Affixes.of_text("").is_empty(), "a sentence not wholly understood gives nothing")
	_say(Affixes.of_text("Monsters deal an additional 30% of their Physical damage dealt as Burning damage over 3 seconds.") == [{"what": "extra", "v": 0.3, "of": 1, "seconds": 3.0}], "harm of another kind, over time")
	_say(Affixes.of_text("Monsters take 50% less damage from distant targets.") == [{"what": "taken", "v": -0.5, "near": false}], "less from afar")


func _near(a: float, b: float, what: String) -> void:
	_say(is_equal_approx(a, b), "%s: %.4f, %.4f awaited" % [what, a, b])


func _numbers(s, d: Dictionary, by: Dictionary) -> void:
	var st := Stats.new(s)
	Affixes.rank_of = st.rank_by_record
	var fire := {"scalar": 1.0, "damage_type": 1}
	var ice := {"scalar": 1.0, "damage_type": 3}
	Affixes.put(d, [])
	var plain := [st.hit_damage(fire, 10), st.hit_damage(ice, 10), st.crit_chance(fire), st.kill_xp(10)]
	Affixes.put(d, [by["Minor_Monster_LessFire"]])
	_near(st.hit_damage(fire, 10), plain[0] * 0.6, "less fire damage")
	_near(st.hit_damage(ice, 10), plain[1], "cold as before")
	Affixes.put(d, [by["Minor_Monster_LessBurning"]])
	_near(st.hit_damage(fire, 10), plain[0], "less burning: a blow of fire as before")
	_near(st.hit_damage(fire.merged({"dot": true}), 10) / plain[0], 0.4, "burning less")
	Affixes.put(d, [by["Major_Berserkers"]])
	_near(st.hit_damage(ice, 10), plain[1] * 1.2, "the reckless take more")
	_near(MonsterCasts.times({"actor": FOE}, "blow"), 1.5, "and strike harder")
	for w in [["life", {"life_max": 100.0}], ["barrier", {"life_max": 100.0}]]:
		var ids: Array = d.affixes.keys().filter(func(i): return d.affixes[i].does.any(func(e): return e.what == w[0]))
		Affixes.put(d, [int(ids[0])])
		var a: Dictionary = w[1]
		Affixes.meet(a)
		var v := float(d.affixes[ids[0]].does[0].v)
		_near(float(a.life_max) if w[0] == "life" else float(a.boons.shield.life), 100.0 * (1.0 + v) if w[0] == "life" else 100.0 * v, "%s by %s" % [w[0], d.affixes[ids[0]].name])
	var kinds := {}
	for i in d.affixes:
		for e in d.affixes[i].does:
			kinds[e.what] = int(kinds.get(e.what, 0)) + 1
	_say(["life", "barrier", "regen", "steal", "pace", "blow", "taken", "crit", "gold", "experience"].all(func(w): return kinds.has(w)), "each kind is some affix's: %s" % str(kinds))
	for w in ["regen", "steal"]:
		var ids: Array = d.affixes.keys().filter(func(i): return d.affixes[i].does.any(func(e): return e.what == w))
		if ids.is_empty():
			continue
		Affixes.put(d, [int(ids[0])])
		var boss := {"actor": FOE}
		_say(Affixes.rank(boss) == 4 and Affixes.more(w, Affixes.rank(boss)) == 0.0 and Affixes.more(w, 0) > 0.0, "%s: %.3f, a boss has none" % [w, Affixes.more(w, 0)])
	for w in ["crit", "experience", "gold"]:
		var ids: Array = d.affixes.keys().filter(func(i): return d.affixes[i].does.any(func(e): return e.what == w))
		if ids.is_empty():
			continue
		Affixes.put(d, [int(ids[0])])
		if w == "crit":
			_near(st.crit_chance(fire), plain[2] + Affixes.more("crit"), "a critical blow comes oftener")
		elif w == "experience":
			_say(st.kill_xp(10) > plain[3], "a kill gives more: %d, %d before" % [st.kill_xp(10), plain[3]])
		else:
			var sums := [0, 0]
			for n in 2:
				Affixes.put(d, [int(ids[0])] if n == 1 else [])
				var l := Loot.new(null, null, -1)
				l.rng.seed = 7
				for i in 200:
					sums[n] += l._draw_gold(50)
			_say(sums[1] > sums[0], "more gold: %d, %d before" % [sums[1], sums[0]])
	Affixes.put(d, [by["X1_Undercity_HealthGlobePenalty_5Unique"]])
	_near(Affixes.more("potions"), -0.75, "fewer healing charges, by the power's own number")
	Affixes.put(d, [by["BuiltIn_MonsterNoLoot_ExceptTreasureGoblins_And_Bosses"]])
	_say(not Affixes.gives({"actor": 187941}) and Affixes.gives({"actor": FOE}) and Affixes.gives({"actor": 187941, "loot_sure": true}), "nothing falls but of bosses and goblins")
	Affixes.put(d, [by["Major_Empowered Elites (Waller)"]])
	_say(Affixes.traits(2) == [674123] and Affixes.traits(0).is_empty() and Affixes.traits(4).is_empty(), "the elites have the Waller's trait")
	for side in ["distant", "close"]:
		var ids: Array = d.affixes.keys().filter(func(i): return d.affixes[i].does.any(func(e): return e.what == "taken" and e.has("near") and bool(e.near) == (side == "close")))
		Affixes.put(d, [int(ids[0])])
		_say(Affixes.harm(0, false, {"near": side == "close"}) < 1.0 and Affixes.harm(0, false, {"near": side != "close"}) == 1.0 and Affixes.harm(0) == 1.0, "less from %s ones" % side)
	Affixes.put(d, [])
	Affixes.rank_of = Callable()
