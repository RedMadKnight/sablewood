extends Node
# What the play scene keeps of the player's progress, in one node: the tutorials, the achievements, the collections, the renown.
#   var progress := PlayerProgress.new(); add_child(progress); progress.setup(prologue)
# Parts of the save: "tutorials", "collections", "renown" (the hero's), "tutorials_seen", "achievements" and "rewards" (the account's).

const Events = preload("res://viewer/player_events.gd")
const InventoryLook = preload("res://viewer/inventory_look.gd")
const Tutorials = preload("res://viewer/tutorials.gd")
const Caches = preload("res://viewer/caches.gd")
const DungeonKeys = preload("res://viewer/dungeon_keys.gd")
const UiDungeonAffixes = preload("res://viewer/ui_dungeon_affixes.gd")
const UiTutorial = preload("res://viewer/ui_tutorial.gd")
const UiGuide = preload("res://viewer/ui_guide.gd")
const Achievements = preload("res://viewer/achievements.gd")
const UiAchievements = preload("res://viewer/ui_achievements.gd")
const Rewards = preload("res://viewer/player_rewards.gd")
const Collections = preload("res://viewer/collections.gd")
const Pips = preload("res://viewer/pips.gd")
const UiProfile = preload("res://viewer/ui_profile.gd")
const UiWheel = preload("res://viewer/ui_social_wheel.gd")
const Renown = preload("res://viewer/renown.gd")
const UiRenown = preload("res://viewer/ui_renown.gd")
const UiWorldMap = preload("res://viewer/ui_world_map.gd")
const Ledger = preload("res://viewer/quest_ledger.gd")
const UiNotice = preload("res://viewer/ui_notice.gd")
const UiDialog = preload("res://viewer/ui_dialog.gd")
const MainTabs = preload("res://viewer/ui_main_tabs.gd")
const GameText = preload("res://viewer/game_text.gd")
const SaveGame = preload("res://viewer/save_game.gd")
const Rules = preload("res://viewer/rules.gd")

const PARAGON_LEGENDARY := 4        # ParagonNodeDefinition.eRarityOverride
const RANK_BOSS := 4                # stats.gd RANK_BOSS

var play
var events := Events.new()
var tutorials := Tutorials.new()
var window: UiTutorial = null
var guide: UiGuide = null
var achievements := Achievements.new()
var rewards := Rewards.new()
var screen: UiAchievements = null
var notice: UiNotice = null
var collections := Collections.new()
var profile: UiProfile = null
var wheel: UiWheel = null
var renown := Renown.new()
var regions: UiRenown = null
var mercenary_window = null     # ui_mercenary.gd
var journal = null              # ui_journal.gd
var world_map: UiWorldMap = null
var _renown_waits := []           # deeds told before its records were read: [what, facts]
var _fogs := {}                   # level area -> its fog of war
var _sheathed := false             # his weapons are put away for the emote
var _emote_left := 0.0            # s till the hero stands again as he did
var _emotes_read := {}            # emote -> its clip
var caches := Caches.new()       # the bag's caches, opened
var keys := DungeonKeys.new()     # the dungeons' keys and affixes
var affix_list                    # their list
var ready_to_show := false
var counting := false             # the achievements' records are read
var _silent := false
var _uncounted := []              # what happened before that: [what, facts, facts_now()]
var _before := []                 # [level, quests done] of a hero saved without his tutorials
var _early := []                  # what happened before the records were read


func setup(p_play) -> void:
	play = p_play
	events.play = play
	if not SaveGame.attach("tutorials", tutorials):
		# (paragon levels go on from the last level)
		_before = [maxi(1, int(SaveGame.part("body").get("level", 1))) + int(SaveGame.part("body").get("paragon_level", 0)), (SaveGame.part("campaign").get("done_quests", []) as Array).size()]
	SaveGame.attach_account("tutorials_seen", tutorials.account)
	SaveGame.attach_account("achievements", achievements)
	SaveGame.attach_account("rewards", rewards)
	rewards.play = play
	SaveGame.attach("collections", collections)
	collections.rewards = rewards
	SaveGame.attach("renown", renown)
	rewards.got.connect(_rewarded)
	achievements.earned.connect(_earned)
	achievements.near.connect(func(id): _notice(_said("AchievementNearCompletion", [achievements.all[id].title]), ""))
	tutorials.holds = func(c: int) -> bool: return play.vendors == null or bool(play.vendors._holds(c))
	events.happened.connect(_heard)
	add_child(events)
	if play.hud == null:
		return
	var layer := CanvasLayer.new()
	layer.layer = 4               # with the bag's, under a cutscene's (5)
	add_child(layer)
	guide = UiGuide.new()
	layer.add_child(guide)
	guide.setup(Game.storage, play.hud.ui, tutorials)
	screen = UiAchievements.new()
	layer.add_child(screen)
	screen.setup(Game.storage, play.hud.ui, achievements)
	profile = UiProfile.new()
	layer.add_child(profile)
	profile.setup(Game.storage, play.hud.ui, tutorials)
	profile.book = collections
	profile.hero_name = _hero_named
	profile.play_emote.connect(play_emote)
	wheel = UiWheel.new()
	layer.add_child(wheel)
	wheel.setup(Game.storage, play.hud.ui, collections)
	wheel.chosen.connect(play_emote)
	wheel.asked.connect(func(place): _ask_for(profile, func(): profile.show_page("emote", place)))
	regions = UiRenown.new()
	layer.add_child(regions)
	regions.setup(Game.storage, play.hud.ui, renown)
	regions.claimed.connect(_claimed)
	mercenary_window = preload("res://viewer/ui_mercenary.gd").new()      # (mercenary_play.gd gives it the mercenaries)
	layer.add_child(mercenary_window)
	mercenary_window.setup(Game.storage, play.hud.ui)
	journal = preload("res://viewer/ui_journal.gd").new()
	layer.add_child(journal)
	journal.setup(Game.storage, play.hud.ui, play)
	world_map = UiWorldMap.new()
	layer.add_child(world_map)
	world_map.renown = renown
	world_map.setup(Game.storage, play.hud.ui, play)
	world_map.holds = func(c: int) -> bool: return _devices() == null or _devices().holds(c)
	world_map.knows = func(a: int) -> bool: return _devices() != null and _devices().knows_waypoint(a)
	world_map.used = func(m: Dictionary) -> bool: return _devices() != null and _devices().was_used(int(world_map.map.world), int(m.actor), m.at)
	world_map.won = func(quests: Array) -> bool: return quests.all(func(q): return int(q) in play.done_quests or play.runner != null and is_instance_valid(play.runner) and int(q) in play.runner.book.get("done", []))
	world_map.events = _events_now
	world_map.refused = func() -> String: return play.why_no_travel() if play.has_method("why_no_travel") else ""
	world_map.travel.connect(func(m): play.travel_to(m.place, int(m.level_area), int(world_map.map.world)))
	notice = UiNotice.new()
	layer.add_child(notice)
	notice.setup(Game.storage, play.hud.ui)
	affix_list = UiDungeonAffixes.new()
	layer.add_child(affix_list)
	affix_list.setup(Game.storage, play.hud.ui)
	keys.entered.connect(func(ids): affix_list.tell(keys.listed(ids)))
	add_child(keys)
	keys.setup(play)
	add_child(caches)
	caches.setup(play)
	window = UiTutorial.new()
	layer.add_child(window)
	window.setup(Game.storage, play.hud.ui, tutorials)
	window.held = func() -> bool:
		return Game.busy or not ready_to_show or _any_open() or events.quiet() or (play.runner != null and is_instance_valid(play.runner) and bool(play.runner.talking))
	window.taken = func() -> float: return float(play.hud.target_low)
	window.find_anchor = func(path: String):
		var n := path.get_slice(".", path.get_slice_count(".") - 1)
		for top in [play.bag, play.shop, play.hud]:
			if top != null and is_instance_valid(top):
				var c = top.find_child(n, true, false)
				if c is Control:
					return c
		return null
	Game.busy_changed.connect(_read)
	_read(Game.busy)


# The records are read once, when the worker is free.
func _read(is_busy: bool) -> void:
	if is_busy or ready_to_show:
		return
	var from := Time.get_ticks_msec()
	Game.run(func(): return Tutorials.read(Game.storage), func(d):
		if not (d is Dictionary):
			return
		tutorials.take(d)
		if not _before.is_empty() and (int(_before[0]) > 1 or int(_before[1]) > 0):
			print("progress: %d tutorials count as seen, by a save older than they" % tutorials.pass_by(int(_before[0]), int(_before[1]), play.inventory.currencies if play.inventory != null else {}))
		ready_to_show = true
		if Game.busy_changed.is_connected(_read):
			Game.busy_changed.disconnect(_read)
		print("progress: %d tutorials, the guide's %d chapters: %d ms on the worker" % [tutorials.all.size(), tutorials.guide.size(), Time.get_ticks_msec() - from])
		for e in _early:
			_teach(e[0], e[1])
		_early.clear()
		Game.run_soon(self, func(): return Collections.read(Game.storage), func(c):
			if c is Dictionary:
				collections.take(c)
				print("progress: %d lore entries, %d emotes, %d titles, %d emblems" % [collections.lore.size(), collections.emotes.size(), collections.titles.size(), collections.emblems.size()]))
		Game.run_soon(self, func(): return Renown.read(Game.storage), func(r):
			if r is Dictionary:
				take_renown(r))
		_give_start()
		_read_achievements())


# ---- the regions' renown ----

func take_renown(r: Dictionary) -> void:
	renown.take(r)
	_tie_points()
	print("progress: %d regions with renown, %d worlds with altars" % [renown.regions.size(), renown.altars.size()])
	var was := _silent
	_silent = true        # what the hero did before it was counted: his quests and waypoints
	var run = play.runner
	if run != null and is_instance_valid(run) and run.get("book") is Dictionary:
		var done = (run.book as Dictionary).get("completed", {})
		for q in (done.keys() if done is Dictionary else done):
			renown.quest_done(int(q))
		for w in ((run.book as Dictionary).get("found", {}) as Dictionary).get("waypoints", []):
			renown.mark("waypoints", int(w))
	_silent = was
	for e in _renown_waits:
		_renown_hears(e[0], e[1])
	_renown_waits.clear()


func _tie_points() -> void:
	if play.get("skills") != null:
		play.skills.more_points = func() -> int: return renown.given(Renown.SKILL_POINT)
	if _paragon() != null:
		_paragon().more_points = func() -> int: return renown.given(Renown.PARAGON_POINT)
	if play.vendors != null:
		play.vendors.has_tracked = func(sno: int) -> bool: return renown.tracked.has(sno) or play.mercenaries != null and is_instance_valid(play.mercenaries) and play.mercenaries.mercenaries.tracked(sno)


func _devices():
	return play.view.get("devices") if play.view != null and is_instance_valid(play.view) else null


# The small quests that run beside the one in play, where they are to be looked for.
func _events_now() -> Array:
	var side = play.runner.get("side") if play.runner != null and is_instance_valid(play.runner) else null
	var out := []
	for id in (side.sides if side != null and is_instance_valid(side) else {}):
		var s = side.sides[id]
		if not is_instance_valid(s) or s.indicators.is_empty() and s.regions.is_empty():
			continue
		var at = s.indicators[0] if not s.indicators.is_empty() else null
		if at == null:
			var r: Dictionary = s.regions[0]
			var mid: Vector2 = r.get("at", Vector2.ZERO)
			for p in r.get("points", []):
				mid += p / float(r.points.size())
			at = Vector3(mid.x, mid.y, 0.0)
		out.append({"at": at, "name": String(s.texts.get("Name", "")), "regions": s.regions})
	return out


# A hero who begins with an expansion has the veils lifted and the waypoints the game gives him then (world_map.gd read_gifts).
func _give_start() -> void:
	if world_map == null or world_map.given or int(play.quest) <= 0 or not play.done_quests.is_empty():      # (one who came so far by playing found his own)
		return
	Game.run_soon(self, func(): return Game.kept_as("start_gifts", Game.code_mark(["world_map.gd"]), func(): return UiWorldMap.WorldMap.read_gifts(Game.storage)), func(r):
		var mine = r.get(int(play.quest)) if r is Dictionary else null
		if mine == null or play.runner == null or not is_instance_valid(play.runner) or world_map.given:
			return
		world_map.given = true
		for f in mine.fogs:
			world_map.discover(int(f))
		for w in mine.waypoints:
			play.runner.activate_waypoint(int(w))
		print("world map: begun with an expansion: %d veils lifted, %d waypoints" % [mine.fogs.size(), mine.waypoints.size()]))


# An area he came into: its veil leaves the map of the world.
func _lift(area: int) -> void:
	if world_map == null:
		return
	if _fogs.has(area):
		world_map.discover(int(_fogs[area]))
	else:
		Game.run_soon(self, func(): return Renown.fog_of(Game.storage, area), func(fog):
			if fog is int:
				_fogs[area] = fog
				world_map.discover(fog))


func _renown_hears(what: String, facts: Dictionary) -> void:
	if not Rules.flag("renown.on", true) or not (what in ["quest_done", "used_altar", "used_waypoint", "area", "killed"]):
		return
	if renown.regions.is_empty():
		_renown_waits.append([what, facts])
		return
	match what:
		"quest_done":
			_renown_got(renown.quest_done(int(facts.quest)))
			var rec := _quest_record(int(facts.quest))
			var gives := int(Ledger.reward_of(rec, int(facts.quest), 1, 0).get("tracked_reward", 0))
			if gives > 0:
				renown.tracked[gives] = true
		"used_waypoint":
			_renown_got(renown.mark("waypoints", int(facts.level_area)))
		"used_altar":
			if facts.get("at") is Vector3:
				_renown_got(renown.mark("caches", renown.altar_at(int(play.plan.get("world", -1)), int(facts.actor), facts.at, Rules.num("renown.altar_reach", 3.0))))
		"killed":
			if int(facts.get("rarity", 0)) == RANK_BOSS and Rules.flag("achievements.boss_ends_dungeon", true):
				_renown_got(renown.mark("dungeons", int(play.plan.get("world", -1))))
		"area":
			var a := int(facts.area)
			if _fogs.has(a):
				_renown_got(renown.mark("areas", int(_fogs[a])))
			else:
				Game.run_soon(self, func(): return Renown.fog_of(Game.storage, a), func(fog):
					if fog is int:
						_fogs[a] = fog
						_renown_got(renown.mark("areas", fog)))


func _renown_got(m: Dictionary) -> void:
	if m.is_empty():
		return
	print("renown: %s +%d: %s, %d now" % [m.kind, m.points, renown.regions[m.region].key, renown.points(m.region)])
	_notice(GameText.plain(String(m.title)), "%s: +%d" % [GameText.plain(String(renown.regions[m.region].title)), int(m.points)])


# A region's reward: gold and experience at once, the points counted from what was taken.
func _claimed(gift: Dictionary) -> void:
	if play.inventory != null and int(gift.gold) > 0:
		play.inventory.add_currency(play.inventory.CURRENCY_GOLD, int(gift.gold))
	var fight = play.view.get("combat") if play.view != null and is_instance_valid(play.view) else null
	if fight != null and int(gift.xp) > 0:
		fight.gain(int(gift.xp))
	SaveGame.save("", "renown")


func _hero_named() -> Dictionary:
	var h: Dictionary = SaveGame.part("hero")
	var female := bool(h.get("female", false))
	var of := int(play.inventory.class_sno) if play != null and play.get("inventory") != null else -1
	return {"name": String(h.get("name", "")), "female": female, "record": String(Game.storage.sno_info(of).get("name", "")) if of > 0 else "",
		"class": String(play.inventory.items.class_name_of(of, female)) if of > 0 and play.inventory.get("items") != null else ""}


func _any_open() -> bool:
	return _wanted != null or [guide, screen, profile, wheel, regions, journal, world_map, mercenary_window].any(func(w): return w != null and w.is_open())


# ---- the collections ----

func _collect(what: String, facts: Dictionary) -> void:
	if what == "talked":
		_learn(collections.lore_of_talk(int(facts.conversation)))
	elif what == "touched" and int(facts.actor) > 0:
		Game.run_soon(self, func(): return Collections.lore_of_actor(Game.storage, int(facts.actor)), func(id):
			if id is int and collections.lore.has(id):
				_learn(id)
				# the book is read aloud, as the game does; a talk of the quest's own goes first
				var r = play.runner
				if r != null and is_instance_valid(r) and not r.talking and Rules.flag("collections.read_aloud", true):
					r.pick(int(collections.lore[id].conv)))


func _learn(id: int) -> void:
	if collections.learn(id):
		print("lore: %d %s" % [id, collections.lore[id].name])
		_notice(GameText.plain(String(Game.storage.text(UiProfile.LORE_TEXTS, "Lorebook_Lore_Template"))), GameText.plain(String(collections.lore[id].name)))


func _rewarded(kind: String, sno: int) -> void:
	if kind == "product":
		Game.run_soon(self, func(): return Collections.of_product(Game.storage, sno), func(d):
			for k in (d if d is Dictionary else {}):
				collections.gain(k, int(d[k])))


## The hero makes the gesture of an emote: the clip of its power, once; any step, blow or stun ends it.
func play_emote(id: int) -> void:
	var view = play.view
	if not collections.emotes.has(id) or view == null or view.get("hero") == null or view.get("combat") == null or view.hero.moving or view.hero.attacking > 0.0:
		return
	var actor := int(view.play_actor)
	var app := int(view.get("_hero_app"))
	if _emotes_read.has(id):
		_gesture(_emotes_read[id])
		return
	var fight = view.combat
	Game.run_soon(self, func():
			var use: Dictionary = fight.hero_skill(actor, int(collections.emotes[id].power))
			return [Game.storage.animation_clip(int(use.anim), app), bool(use.get("sheath", false))] if int(use.get("anim", -1)) > 0 else [{}, false],
		func(clip):
			if clip is Array and clip[0] is Dictionary and not (clip[0] as Dictionary).is_empty():
				_emotes_read[id] = clip
				_gesture(clip)
			else:
				print("emote: %d %s has no clip for this hero" % [id, collections.emotes[id].name]))


# `read`: [the clip, whether the weapons are put away for it (PowerDefinition.bForceSheath)].
func _gesture(read: Array) -> void:
	var clip: Dictionary = read[0]
	var hero = play.view.get("hero") if play.view != null else null
	if hero == null or not is_instance_valid(hero) or hero.player == null or hero.moving or hero._stands != "idle":
		return
	hero.set_clips({"emote": clip})
	if hero.player.has_animation("emote"):
		_emote_left = hero.player.get_animation("emote").length
		hero.stand_as("emote", false)
		if read[1] and hero.model is Node3D and not bool(hero.model.get_meta("held_sheathed", false)):
			_sheathed = true
			InventoryLook.sheathe(hero.model, true)


# The character panel's own way to the profile (PlayerProfile_Button), and its marks of what was not looked at (pips.gd).
var _bag = null                   # the panel they were set on
var _bag_marks := []
func _take_bag(bag) -> void:
	_bag = bag
	_bag_marks = Pips.of_dialog(Game.storage, bag)
	Pips.show(_bag_marks, collections)
	bag.opened.connect(func(): Pips.show(_bag_marks, collections))
	var b = bag.find_child("PlayerProfile_Button", true, false)
	if b is BaseButton:
		b.pressed.connect(func():
			if not collections.titles.is_empty():
				bag.close()
				_ask_for(profile, func(): profile.show_page("title")))
	bag.elsewhere["Mercenary"] = func():      # (its page there is the record's bare template: the window stands in its place from the first)
		var was: bool = mercenary_window.is_open()
		close_all()
		if not was:
			mercenary_window.open()


func _process(dt: float) -> void:
	if profile != null and play.bag != null and is_instance_valid(play.bag) and play.bag != _bag:
		_take_bag(play.bag)
	if _emote_left <= 0.0:
		return
	_emote_left -= dt
	var hero = play.view.get("hero") if is_instance_valid(play.view) else null
	if hero == null or not is_instance_valid(hero):
		_emote_left = 0.0
	elif _emote_left <= 0.0 or hero.moving or hero.attacking > 0.0:
		_emote_left = 0.0
		if _sheathed:
			_sheathed = false
			if hero.model is Node3D and is_instance_valid(hero.model):
				InventoryLook.sheathe(hero.model, false)
		if hero._stands == "emote":
			hero.stand_as("idle", false)


# In parts of "achievements.read_ms", each a turn of the worker's: nine seconds of reading in all.
func _read_achievements() -> void:
	var state := {}
	var ms := Rules.whole("achievements.read_ms", 250)
	var over := [false]
	while not over[0]:
		if not is_inside_tree():
			return
		var turn := [false]
		Game.run_soon(self, func(): return Achievements.step(Game.storage, state, ms), func(done):
			over[0] = done == true
			turn[0] = true)
		while not turn[0]:
			if not is_inside_tree():
				return
			await get_tree().process_frame
	take_achievements(state.out)


func take_achievements(d: Dictionary) -> void:
	achievements.take(d)
	counting = true
	if play.vendors != null:
		play.vendors.has_earned = func(id: int) -> bool: return achievements.when.has(id)
	print("progress: %d achievements, %d of them earned" % [achievements.all.size(), achievements.when.size()])
	if world_map != null and Rules.flag("world_map.read_ahead", true):
		world_map.read_ahead()
	_silent = true        # a hero saved before the achievements were counted: his old deeds are listed, not announced
	_catch_up()
	_silent = false
	for e in _uncounted:
		achievements.hear(e[0], e[1], e[2])
	_uncounted.clear()


# What the hero has already: his level, his quests, his reputations. Each of them counts once however often it is told.
func _catch_up() -> void:
	var now := facts_now()
	if play.inventory != null:
		achievements.hear("level", {"level": int(play.inventory.get("level")) if play.inventory.get("level") != null else 1}, now)
	var par = _paragon()
	if par != null:
		achievements.hear("paragon_level", {"level": int(par.paragon_level)}, now)
		achievements.hear("paragon_changed", {}, now)
	var r = play.runner
	if r == null or not is_instance_valid(r) or not (r.get("book") is Dictionary):
		return
	var done = (r.book as Dictionary).get("completed", {})
	for q in (done.keys() if done is Dictionary else done):
		achievements.hear("quest_done", more_of("quest_done", {"quest": int(q)}), now)


func _paragon():
	return play.bag.get("paragon") if play.bag != null and is_instance_valid(play.bag) else null


## What holds of the hero now, for the achievements' conditions.
func facts_now() -> Dictionary:
	var out := {"hardcore": SaveGame.part("hero").get("hardcore") == true, "world_tier": Rules.whole("vendors.world_tier", 0)}
	var world := int(play.plan.get("world", -1))
	var zone := int(achievements.zone_of_world.get(world, -1))
	if zone < 0 and play.population != null and (play.population.areas as Callable).is_valid():
		for a in play.population.areas.call():
			zone = int(achievements.zone_of_area.get(int(a), zone))
	out["zone"] = zone
	out["subzone"] = Achievements.PlaceFacts.dungeon_of(achievements.dungeons, world)
	var inv = play.inventory
	if inv != null:
		out["class"] = int(inv.class_sno)
		var least := 99
		var plain := 99
		for t in inv.equipped.values():
			if (t as Dictionary).is_empty():
				continue
			var f := _thing(t)
			least = mini(least, int(f.iql))
			plain = mini(plain, int(f.iqm))
		# "a full set": every place of the armour and the jewels holds a thing, and some weapon
		if inv.get("BODY_SLOTS") is Dictionary:
			for s in ["helm", "chest", "gloves", "legs", "boots", "amulet", "ring1", "ring2"]:
				if (inv.equipped.get(s, {}) as Dictionary).is_empty():
					least = -1
			if inv.weapon().is_empty():
				least = -1
		out["worn_least"] = least if least < 99 else -1
		out["worn_modifier"] = plain if plain < 99 else -1
	var par = _paragon()
	if par != null:
		out["nodes"] = int(par.points_spent())
		out["legendary_nodes"] = par.owned.keys().filter(func(at): return int(par.node_at(at).get("rarity", 0)) == PARAGON_LEGENDARY).size()
	return out


func _thing(t) -> Dictionary:
	if not (t is Dictionary) or (t as Dictionary).is_empty():
		return {}
	var rec: Dictionary = play.items.item(int(t.get("sno", -1))) if play.items != null else {}
	return {"sno": int(t.get("sno", -1)), "type": int(rec.get("type", -1)), "iqm": int(t.get("quality_modifier", rec.get("quality_modifier", -1))),
		"iql": int(play.items._quality_level(t)) if play.items != null else -1}


## The facts of a happening with what the records' conditions ask besides.
func more_of(what: String, facts: Dictionary) -> Dictionary:
	var f := facts.duplicate()
	if facts.has("instance"):
		f.merge(_thing(facts.instance))
	match what:
		"worn":
			var slots = play.inventory.get("BODY_SLOTS")
			if slots is Dictionary:
				f["body"] = slots.find_key(String(facts.slot)) if slots.find_key(String(facts.slot)) != null else -1
		"killed":
			# OURS: a dungeon is done when its boss falls; what the server asks is not in the files
			if int(facts.get("rarity", 0)) == RANK_BOSS and Rules.flag("achievements.boss_ends_dungeon", true):
				f["ends_dungeon"] = Achievements.PlaceFacts.dungeon_of(achievements.dungeons, int(play.plan.get("world", -1)))
		"quest_done":
			f["name"] = String(Game.storage.sno_info(int(facts.quest)).get("name", ""))
			f["dungeon"] = int(achievements.dungeon_names.get(f.name, -1))
		"bought":
			f["gambler"] = play.vendors != null and String(play.vendors.category(int(facts.get("actor", -1)))) == "gambler"
	return f


func _count(what: String, facts: Dictionary) -> void:
	if not Rules.flag("achievements.on", true):
		return
	if counting:
		achievements.hear(what, more_of(what, facts), facts_now())
	elif what in Achievements.HEARD:
		_uncounted.append([what, more_of(what, facts), facts_now()])


func _earned(id: int) -> void:
	var a: Dictionary = achievements.all[id]
	for w in a.rewards:
		rewards.give(w)
	if achievements.shown(id):
		print("achievement: %d %s: %s" % [id, a.name, a.title])
		_notice(_said("Challenge", []) + ": " + String(a.title), String(a.short) if String(a.short) != "" else String(a.desc))
		SaveGame.save_account("achievement")


func _said(label: String, values: Array) -> String:
	return UiAchievements.said(Game.storage, label, values)


func _notice(head: String, text: String) -> void:
	if notice != null and not _silent and Rules.flag("achievements.notices", true):
		notice.say(head, text)


# What a level opens: GlobalUIData.arLevelUpNotificationData {nLevel, snoCondition, hDisplayedString: the hash of a label of
# the string list LevelUpNotification (1245495)}. The game's own frame for it was not found among the dialogs: it stands
# as the other notices do, under the level's own words (HeroSelect 477790 "Level").
const LEVEL_TEXTS := 1245495
const MENU_TEXTS := 477790
const Reading = preload("res://viewer/reading.gd")
func level_notes(level: int) -> Array[String]:
	var out: Array[String] = []
	var texts := {}
	for e in UiDialog.ui_globals(Game.storage).get("arLevelUpNotificationData", []):
		if int(e.get("nLevel", 0)) != level:
			continue
		var c := Tutorials._sno(e.get("snoCondition"))
		if c > 0 and not tutorials.holds.call(c):
			continue
		if texts.is_empty():
			var all: Dictionary = Game.storage.texts(LEVEL_TEXTS)
			for label in all:
				texts[GameText.token_hash(String(label))] = String(all[label])
		var t := GameText.plain(String(texts.get(int(e.get("hDisplayedString", 0)) & 0xFFFFFFFF, "")))
		if t != "":
			out.append(t)
	return out


func _tell_level(level: int) -> void:
	while not Reading.may():
		await get_tree().process_frame
	for t in level_notes(level):
		_notice(GameText.plain(String(Game.storage.text(MENU_TEXTS, "Level")).replace("{s1}", str(level))), t)


func _heard(what: String, facts: Dictionary) -> void:
	if what == "level":
		_tell_level(int(facts.level))
	_collect(what, facts)
	if what == "area":
		_lift(int(facts.area))
	_renown_hears(what, facts)
	_count(what, facts)
	_teach(what, facts)


func _teach(what: String, facts: Dictionary) -> void:
	if not ready_to_show:
		_early.append([what, facts])
		return
	var more := []
	match what:
		"gained":
			tutorials.on_gained(int(facts.currency))
		"quest_done":
			more = _of_quest(int(facts.quest))
		"level":
			if int(facts.level) >= Rules.whole("tutorials.class_level", 15) and play.items != null and play.inventory != null:
				tutorials.hear("class_" + String(Game.storage.sno_info(int(play.inventory.class_sno)).get("name", "")).to_lower())
	if what.begins_with("shop_"):
		var v = tutorials.on_vendor.get(int(play.vendors.service(int(facts.actor)).get("vendor", -1)))
		if v != null:
			more = [int(v)]
	tutorials.hear(what, more)


# QuestDefinition.snoOnCompleteTutorial, of the runner that has the quest's record.
func _of_quest(quest: int) -> Array:
	var rec := _quest_record(quest)
	var t := Tutorials._sno(rec.get("snoOnCompleteTutorial"))
	var c := Tutorials._sno(rec.get("snoDisplayOnCompleteTutorialCondition"))
	return [t] if t > 0 and (c <= 0 or tutorials.holds.call(c)) else []


func _quest_record(quest: int) -> Dictionary:
	var r = play.runner
	var rec: Dictionary = {}
	if r != null and is_instance_valid(r):
		if int(r.quest_id) == quest:
			rec = r.quest
		elif r.get("side") != null and is_instance_valid(r.side) and r.side.sides.has(quest):
			rec = r.side.sides[quest].quest
	return rec


# The window asked for and not yet open: the worker is at the world's reading nearly all the time (a key pressed then was lost before),
# and a window's making takes seconds, so it is made there too.
var _wanted = null
func _ask_for(w, show := Callable()) -> void:
	close_all()
	var open: Callable = show if show.is_valid() else w.open
	if not w.has_method("make_window"):      # (the map and the mercenaries wait for the worker themselves)
		open.call()
		return
	_wanted = w
	Game.run_soon(self, func(): return w.make_window() if _wanted == w else [], func(made):
		if made is Array and not made.is_empty():
			w.take_window(made)
		if _wanted == w:
			_wanted = null
			open.call())


func close_all() -> void:
	_wanted = null
	for w in [guide, screen, profile, wheel, regions, affix_list, journal, world_map, mercenary_window]:
		if w != null:
			w.close()


func _unhandled_input(e: InputEvent) -> void:
	if guide == null or not (e is InputEventKey) or not e.pressed or e.echo:
		return
	for w in [[guide, "game_guide", ready_to_show], [screen, "achievements", counting],
			[profile, "profile", not collections.titles.is_empty()], [wheel, "social_wheel", not collections.emotes.is_empty()],
			[regions, "renown", not renown.regions.is_empty()], [affix_list, "dungeon_affixes", not keys.here.is_empty()],
			[journal, "journal", play.side_play != null and play.runner != null and is_instance_valid(play.runner)],
			[world_map, "world_map", ready_to_show], [mercenary_window, "mercenaries", mercenary_window.who != null and not mercenary_window.who.book.is_empty()]]:
		if w[2] and MainTabs.key_matches(e, MainTabs.key_text(w[1])):
			if w[0].is_open() or _wanted == w[0]:
				close_all()
			else:
				_ask_for(w[0])
			get_viewport().set_input_as_handled()
			return
