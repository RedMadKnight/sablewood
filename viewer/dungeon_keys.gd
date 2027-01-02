# The keys of dungeons in play: a sigil used from the bag opens one of its dungeons, and what a world's affixes give holds while
# the hero is in it. What an affix is, which there are and what it does: dungeon_affixes.gd.
#
# From the game: the kinds of keys and their dungeons, tiers and affixes (dungeon_affixes.gd), the worlds' names (their own texts),
#   the words "Klucz rangi {s1} aktywny", "Afiksy: {s1}" (InteractOptions 557627), the sound of the opening
#   (GameNotify "nightmaredungeon_started": 967173).
# OURS (the game's server does it): which of the kind's dungeons a key opens, its tier and its affixes are drawn from the key's own
#   seed, so the same key tells and gives the same; the opened dungeon stays opened till another key is used, and is entered by its
#   own way in; the notice stands where the game's others do (ui_notice.gd), the game has a frame of its own for it.
# Part of the save: "dungeon_keys".
extends Node

signal opened(run: Dictionary)
signal entered(ids: Array)         # the affixes in force from now on; []: none

const Affixes = preload("res://viewer/dungeon_affixes.gd")
const Rules = preload("res://viewer/rules.gd")
const Events = preload("res://viewer/dungeon_events.gd")
const Things = preload("res://viewer/dungeon_things.gd")
const States = preload("res://viewer/states.gd")
const SaveGame = preload("res://viewer/save_game.gd")
const UiSound = preload("res://viewer/ui_sound.gd")
const WORDS := 557627
const TIPS := "UIToolTips"
const OPENED_SOUND := 967173
const LEGENDARY := 3

var play
var data := {}
var words := {}                    # "affixes": id -> [name, description], "worlds": world -> name, "labels"
var active := {}                   # what the last key opened: {kind, world, tier, affixes}
var here := []                     # the affixes in force
var _met := {}                     # a condition -> whether it holds
var _world := -2
var _fight = null
var events := Events.new()         # what the affixes in force bring about
var things := Things.new()         # what they put there
var _of_key := false               # the dungeon he is in is the one the key opened
var _had := {}                     # what was slain and found there, from a save or an earlier visit
var _kind := 0                     # the element of the blow that lands on him
var _blows := 0


func setup(p_play) -> void:
	play = p_play
	SaveGame.attach("dungeon_keys", self)
	Affixes.put({}, [])
	Game.run_soon(self, func(): return read(Game.storage), func(d):
		if d is Dictionary:
			take(d))


## The worker's: the affixes, the conditions they ask, and the words shown.
static func read(st) -> Dictionary:
	var d := Affixes.data(st)
	if d.is_empty():
		return {}
	var met := {}
	var said := {}
	for id in d.affixes:
		var a: Dictionary = d.affixes[id]
		var c := int(a.condition)
		if c > 0 and not met.has(c):
			met[c] = bool(st.condition_holds(c))
		var one := Affixes.shown(st, d, [int(id)])
		if not one.is_empty():
			said[int(id)] = one[0]
	for t in (d.get("tributes", {}) as Dictionary).values():
		if int(t.condition) > 0 and not met.has(int(t.condition)):
			met[int(t.condition)] = bool(st.condition_holds(int(t.condition)))
	var worlds := {}
	for k in d.kinds:
		if int(k.item) > 0:
			for w in k.dungeons:
				if not worlds.has(int(w)):
					worlds[int(w)] = String((st.texts(int(w)) as Dictionary).get("Name", ""))
	return {"data": d, "met": met, "words": {"affixes": said, "worlds": worlds, "labels": st.texts(WORDS)}}


func take(d: Dictionary) -> void:
	if d.is_empty():
		return
	data = d.data
	words = d.words
	_met = d.met
	_world = -2      # (asked anew)
	print("dungeon affixes: %d, %d kinds of keys open something, %d worlds have their own" % [(data.affixes as Dictionary).size(),
		(data.kinds as Array).filter(func(k): return int(k.item) > 0 and not (k.dungeons as Array).is_empty()).size(), (data.worlds as Dictionary).size()])
	if play != null and play.get("bag") != null and is_instance_valid(play.bag):
		play.bag.used.connect(use)
		play.bag.more_lines.append(lines_of)


func holds(condition: int) -> bool:
	return bool(_met.get(condition, false))


## What the key would open; {} for another thing.
func of_key(instance: Dictionary) -> Dictionary:
	if data.is_empty():
		return {}
	return Affixes.of_key(data, int(instance.get("sno", -1)), int(instance.get("quality", 0)) >= LEGENDARY,
		hash([int(instance.get("sno", -1)), int(instance.get("seed", 0))]), holds)


func use(instance: Dictionary) -> void:
	var run := of_key(instance)
	if run.is_empty() or int(run.get("condition", -1)) > 0 and not holds(int(run.condition)):      # ("only on the Torment difficulties")
		return
	active = run
	_had = {}
	_of_key = false
	_world = -2
	print("dungeon affixes: a key opens world %d (%s), tier %d, affixes %s; not carried out: %s" % [int(run.world), name_of(int(run.world)), int(run.tier),
		str(names(run.affixes)), str(names(Affixes.untold(data, run.affixes)))])
	if (data.kinds as Array).any(func(k): return k.name == run.kind and k.told):
		if play != null and play.get("progress") != null and play.progress.notice != null:
			play.progress.notice.say(_word("KeyedDungeon_LevelActive", str(int(run.tier))), "%s\n%s" % [name_of(int(run.world)), _word("KeyedDungeon_Affixes", ", ".join(names(run.affixes)))])
		UiSound.play_sound(Game.storage, OPENED_SOUND, "a dungeon opened")
	SaveGame.save("", "a dungeon's key")
	opened.emit(run)


func _word(label: String, s1: String) -> String:
	return String((words.get("labels", {}) as Dictionary).get(label, "{s1}")).replace("{s1}", s1)


func name_of(world: int) -> String:
	return String((words.get("worlds", {}) as Dictionary).get(world, ""))


## The affixes' names, those the game shows.
func names(ids: Array) -> Array:
	return listed(ids).map(func(l): return l[0])


## [name, description] of each that the game shows.
func listed(ids: Array) -> Array:
	var all: Dictionary = words.get("affixes", {})
	return ids.filter(func(i): return all.has(int(i))).map(func(i): return all[int(i)])


## A key's lines in its tip: where it leads, its rank and its affixes. [[text, colour]], as ui_inventory.gd _gem_hints.
func lines_of(instance: Dictionary) -> Array:
	var run := of_key(instance)
	if run.is_empty():
		return []
	var out := [[name_of(int(run.world)), Color(0.93, 0.86, 0.70)], [_word("KeyedDungeon_LevelActive", str(int(run.tier))) if run == active else "%s %d" % [Rules.text("dungeons.rank_word", "Ranga"), int(run.tier)], Color(0.8, 0.8, 0.8)]]
	for l in listed(run.affixes):
		out.append(["%s: %s" % [l[0], l[1]], Color(0.75, 0.75, 0.75)])
	return out


# ---- the world he is in ----

func _process(dt: float) -> void:
	if data.is_empty() or play == null or not (play.get("tiles") is Dictionary):
		return
	var w := int(play.tiles.world) if not (play.tiles as Dictionary).is_empty() else int((play.plan as Dictionary).get("world", -1))
	if w != _world:
		_world = w
		enter(w)
	var c = play.view.get("combat") if is_instance_valid(play.view) else null
	if c != _fight:
		_fight = c
		if c != null:
			Affixes.rank_of = c.stats.rank_by_record
			c.hero_hurt.connect(steal)
			c.told.connect(_told)
			c.hero_hurt.connect(extra)
		events.take(c)
	if c != null and not Affixes.now.is_empty():
		heal(c, dt)
	if c != null:
		events.tick(dt)
	things.tick(play)


## The affixes of this world, its own and those of the key that opened it, hold from now on.
func enter(world: int) -> void:
	var ids := Affixes.own_of(data, world, holds)
	if int(active.get("world", -1)) == world:
		for id in active.affixes:
			if not int(id) in ids:
				ids.append(int(id))
	var opened_one: bool = int(active.get("world", -1)) == world
	if things.list.size() > 0 and _of_key:
		_had = things.to_save()
	_of_key = opened_one
	if play != null:
		var chunks: Array = (play.tiles as Dictionary).get("chunks", []) if play.get("tiles") is Dictionary else []
		things.put(self, Game.storage, data, ids, chunks, hash([world, int(active.get("tier", 0)), ids, str(active.get("affixes", []))]), _had if opened_one else {})
	if ids == here:
		return
	here = ids
	Affixes.put(data, here)
	print("dungeon affixes: world %d: in force %s" % [world, str(names(here))])
	events.put([])
	if not here.is_empty():
		var asked := here
		Game.run_soon(self, func(): return Events.read(load("res://viewer/combat.gd").new(Game.storage), data, asked), func(got):
			if got is Array and asked == here:
				events.put(got))
	entered.emit(here)


## "Non-boss monsters regen x% maximum life per second": those in a fight. (One that lost the hero is whole again anyway.)
func heal(c, dt: float) -> void:
	if not Affixes.now.has("regen"):
		return
	for a in c.fighters():
		if a.get("dead", false) or not a.has("life_max") or float(a.life) <= 0.0 or float(a.life) >= float(a.life_max):
			continue
		a.life = minf(float(a.life_max), float(a.life) + float(a.life_max) * Affixes.more("regen", Affixes.rank(a)) * dt)


## "Non-boss monsters gain x% life steal": of the harm their blow did.
func steal(damage: float, a) -> void:
	if a is Dictionary and Affixes.now.has("steal") and not a.get("dead", false) and a.has("life_max"):
		a.life = minf(float(a.life_max), float(a.life) + damage * Affixes.more("steal", Affixes.rank(a)))


func _told(event: String, use: Dictionary, _a: Dictionary) -> void:
	if event == "hurt":      # (told just before hero_hurt)
		_kind = int(use.get("damage_type", 0))


## "Monsters deal an additional x% of their Physical damage dealt as Fire damage", or as Burning damage over some seconds. HYPOTHESIS: of what
## reached the hero, with his resistance to the other kind in place of his armour; as a harm over time of its own for each blow.
func extra(damage: float, a) -> void:
	if not (a is Dictionary) or not Affixes.now.has("extra") or _kind != 0 or damage <= 0.0 or _fight == null or float(_fight.hero.life) <= 0.0:
		return
	var level: int = _fight.Stats.monster_level(int(_fight.hero.level) if "level" in _fight.hero else 1)
	var state: Dictionary = _fight.state_with(a)
	var plain: float = maxf(0.001, _fight.stats.let_through(level, 0, state))
	for e in Affixes.now.extra:
		var v: float = damage * float(e.v) * float(_fight.stats.let_through(level, int(e.of), state)) / plain
		var seconds := maxf(0.01, float(e.seconds))      # (at once: it falls in the next frame)
		_blows += 1
		States.burn(_fight.on_hero, "affix%d" % _blows, v / seconds, seconds, int(e.of), 1)


func _exit_tree() -> void:
	events.clear()
	things.clear()
	Affixes.put({}, [])
	Affixes.rank_of = Callable()


# ---- the save ----

func to_save() -> Dictionary:
	return active.merged({"things": things.to_save() if _of_key and not things.list.is_empty() else _had}).duplicate(true)


func from_save(d: Dictionary) -> void:
	active = {}
	_had = d.get("things", {}) if d.get("things") is Dictionary else {}
	_of_key = false
	if d.get("affixes") is Array and int(d.get("world", -1)) > 0:
		active = {"kind": String(d.get("kind", "")), "world": int(d.world), "tier": int(d.get("tier", 0)), "affixes": (d.affixes as Array).map(func(i): return int(i))}
	_world = -2
