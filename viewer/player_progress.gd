extends Node
# What the play scene keeps of the player's progress, in one node: the tutorials, the achievements.
#   var progress := PlayerProgress.new(); add_child(progress); progress.setup(prologue)
# Parts of the save: "tutorials" (the hero's), "tutorials_seen", "achievements" and "rewards" (the account's).

const Events = preload("res://viewer/player_events.gd")
const Tutorials = preload("res://viewer/tutorials.gd")
const UiTutorial = preload("res://viewer/ui_tutorial.gd")
const UiGuide = preload("res://viewer/ui_guide.gd")
const Achievements = preload("res://viewer/achievements.gd")
const UiAchievements = preload("res://viewer/ui_achievements.gd")
const Rewards = preload("res://viewer/player_rewards.gd")
const UiNotice = preload("res://viewer/ui_notice.gd")
const MainTabs = preload("res://viewer/ui_main_tabs.gd")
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
var ready_to_show := false
var counting := false             # the achievements' records are read
var _silent := false
var _uncounted := []              # what happened before that: [what, facts, facts_now()]
var _early := []                  # what happened before the records were read


func setup(p_play) -> void:
	play = p_play
	events.play = play
	SaveGame.attach("tutorials", tutorials)
	SaveGame.attach_account("tutorials_seen", tutorials.account)
	SaveGame.attach_account("achievements", achievements)
	SaveGame.attach_account("rewards", rewards)
	rewards.play = play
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
	notice = UiNotice.new()
	layer.add_child(notice)
	notice.setup(Game.storage, play.hud.ui)
	window = UiTutorial.new()
	layer.add_child(window)
	window.setup(Game.storage, play.hud.ui, tutorials)
	window.held = func() -> bool:
		return Game.busy or not ready_to_show or guide.is_open() or screen.is_open() or events.quiet() or (play.runner != null and is_instance_valid(play.runner) and bool(play.runner.talking))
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
		ready_to_show = true
		if Game.busy_changed.is_connected(_read):
			Game.busy_changed.disconnect(_read)
		print("progress: %d tutorials, the guide's %d chapters: %d ms on the worker" % [tutorials.all.size(), tutorials.guide.size(), Time.get_ticks_msec() - from])
		for e in _early:
			_teach(e[0], e[1])
		_early.clear()
		_read_achievements())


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
	out["subzone"] = int(achievements.dungeons.get(world, -1))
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
				f["ends_dungeon"] = int(achievements.dungeons.get(int(play.plan.get("world", -1)), -1))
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


func _heard(what: String, facts: Dictionary) -> void:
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
	var r = play.runner
	var rec: Dictionary = {}
	if r != null and is_instance_valid(r):
		if int(r.quest_id) == quest:
			rec = r.quest
		elif r.get("side") != null and is_instance_valid(r.side) and r.side.sides.has(quest):
			rec = r.side.sides[quest].quest
	var t := Tutorials._sno(rec.get("snoOnCompleteTutorial"))
	var c := Tutorials._sno(rec.get("snoDisplayOnCompleteTutorialCondition"))
	return [t] if t > 0 and (c <= 0 or tutorials.holds.call(c)) else []


func _unhandled_input(e: InputEvent) -> void:
	if guide == null or not (e is InputEventKey) or not e.pressed or e.echo or Game.busy:
		return
	for w in [[guide, "game_guide", ready_to_show], [screen, "achievements", counting]]:
		if w[2] and MainTabs.key_matches(e, MainTabs.key_text(w[1])):
			if w[0].is_open():
				w[0].close()
			else:
				for other in [guide, screen]:
					other.close()
				w[0].open()
			get_viewport().set_input_as_handled()
			return
