extends Node
# What the play scene keeps of the player's progress, in one node: the tutorials now, the rest as it comes.
#   var progress := PlayerProgress.new(); add_child(progress); progress.setup(prologue)
# Parts of the save: "tutorials" (the hero's), "tutorials_seen" (the account's).

const Events = preload("res://viewer/player_events.gd")
const Tutorials = preload("res://viewer/tutorials.gd")
const UiTutorial = preload("res://viewer/ui_tutorial.gd")
const UiGuide = preload("res://viewer/ui_guide.gd")
const MainTabs = preload("res://viewer/ui_main_tabs.gd")
const SaveGame = preload("res://viewer/save_game.gd")
const Rules = preload("res://viewer/rules.gd")

var play
var events := Events.new()
var tutorials := Tutorials.new()
var window: UiTutorial = null
var guide: UiGuide = null
var ready_to_show := false
var _early := []                  # what happened before the records were read


func setup(p_play) -> void:
	play = p_play
	events.play = play
	SaveGame.attach("tutorials", tutorials)
	SaveGame.attach_account("tutorials_seen", tutorials.account)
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
	window = UiTutorial.new()
	layer.add_child(window)
	window.setup(Game.storage, play.hud.ui, tutorials)
	window.held = func() -> bool:
		return Game.busy or not ready_to_show or guide.is_open() or events.quiet() or (play.runner != null and is_instance_valid(play.runner) and bool(play.runner.talking))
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
			_heard(e[0], e[1])
		_early.clear())


func _heard(what: String, facts: Dictionary) -> void:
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
	if guide != null and ready_to_show and e is InputEventKey and e.pressed and not e.echo \
			and MainTabs.key_matches(e, MainTabs.key_text("game_guide")) and not Game.busy:
		if guide.is_open():
			guide.close()
		else:
			guide.open()
		get_viewport().set_input_as_handled()
