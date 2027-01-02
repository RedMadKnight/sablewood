# The mercenaries in a play: the book of them is read on the worker once, each world's fight gets them, and the people of the Den who belong to one
# (ActorDefinition ptMonsterData.tNPCServiceData: eServiceType 5, eMercenaryClass) hire him when the hero uses them (mercenaries.gd asked).
#   var n = MercenaryPlay.new(); play.add_child(n); n.setup(play)      play: prologue.gd
# OURS: mercenaries.hire and mercenaries.reinforce (with its skill and its opportunity), a class by its number: the choice made in DevTools, beside
# the window's (ui_mercenary.gd). A change of the rule is a choice made; the rule left alone changes nothing, so what the save has stands.
extends Node

const Rules = preload("res://viewer/rules.gd")
const Mercenaries = preload("res://viewer/mercenaries.gd")
const Records = preload("res://viewer/mercenary_records.gd")
const GameText = preload("res://viewer/game_text.gd")
const Barter = preload("res://viewer/mercenary_barter.gd")
const Ledger = preload("res://viewer/quest_ledger.gd")
const Stats = preload("res://viewer/stats.gd")
const SaveGame = preload("res://viewer/save_game.gd")
const ALONE := -2      # a rule's value that chooses nothing
const MARKS := 60      # eCurrencyType of the pale marks (docs/11_mercenaries.md ME6)

var play = null
var mercenaries := Mercenaries.new()
var _wait := 0.0
var _hero = null
var window = null
var _ruled := {}       # rule -> the value acted on


func setup(p_play) -> void:
	play = p_play
	SaveGame.attach("mercenaries", mercenaries)
	mercenaries.done = quest_done
	mercenaries.reads = func(work: Callable, then: Callable) -> bool:      # (in the worker's row: asked for now and then, he waited 50 s)
		Game.run_soon(self, work, then)
		return true
	mercenaries.model = func(app: int, look: int) -> Array:
		var side: int = play.view.tex_max if play.view.tex_max >= 0 else Game.scene_texture_size()
		var glb: PackedByteArray = Game.glb_cached("s_%d_%d_%d_%d" % [app, look, 0, side], func(): return Game.storage.model_glb(app, 0, look))
		return [glb, play.view._packed(glb)]
	mercenaries.pays = func(currency: int, amount: int): play.inventory.add_currency(currency, amount) if play.inventory != null else null
	mercenaries.potions = func(n: int) -> int: return int(play.inventory.add_potions(n)) if play.inventory != null else 0
	Game.run_soon(self, func():
		var book := Records.read(Game.storage)
		Records.understand(Game.storage, Stats.new(Game.storage), book)
		return book,
		func(book):
			mercenaries.take(book)
			_window()
			print("mercenaries: %d classes, %d may be hired" % [book.classes.size(), range(book.classes.size()).filter(func(i): return mercenaries.open(i)).size()]))


func quest_done(id: int) -> bool:
	if id in play.done_quests:
		return true
	var runner = play.runner
	return runner != null and is_instance_valid(runner) and Ledger.is_completed(runner.book, id)


func _process(dt: float) -> void:
	_wait -= dt
	if _wait > 0.0 or play == null or mercenaries.book.is_empty():
		return
	_wait = Rules.num("events.look_every", 0.2)
	var view = play.view if is_instance_valid(play.view) else null
	if view == null:
		return
	mercenaries.join(view.get("combat"))
	var h = view.get("hero")
	if h != null and is_instance_valid(h) and h != _hero and h.has_signal("interacted"):
		_hero = h
		h.interacted.connect(_used)
	_by_rules()
	if play.vendors != null and not play.vendors.barter_upgrades.is_valid():
		play.vendors.barter_upgrades = func(): return Barter.upgrades(mercenaries)
	if play.inventory != null and not _giving:
		_hand_over()


var _giving := false
# The caches of the ranks reached (ReputationDefinition: eRewardType 3, snoUIItem), one at a time; one that finds no room waits.
func _hand_over() -> void:
	var owed := mercenaries.owed_things()
	if owed.is_empty():
		return
	var e: Array = owed[0]
	var inv = play.inventory
	_giving = true
	Game.run_soon(self, func(): return inv.items.roll(int(e[2]), maxi(1, int(inv.level)), hash([int(e[0]), int(e[1]), int(e[2])]) & 0x7fffffff), func(thing):
		_giving = false
		if not (thing is Dictionary) or thing.is_empty():
			mercenaries.hand_over(int(e[0]), int(e[1]))
		elif inv.tab_of(thing) < 0 or inv.free_cells(inv.tab_of(thing)) > 0:
			mercenaries.hand_over(int(e[0]), int(e[1]))
			inv.add(thing, 1)
			print("mercenaries: %s gives %s for rank %d" % [mercenaries.class_at(int(e[0])).name, String(thing.get("name", "?")), int(e[1])])
		else:
			_wait = Rules.num("mercenaries.ask_room_every", 10.0))


# The game's window of them (ui_mercenary.gd), built on the worker once one of them can be hired.
func _window() -> void:
	var p = play.get("progress")
	window = p.mercenary_window if p != null and is_instance_valid(p) else null
	if window == null:
		return
	window.run = func(work: Callable, then: Callable): Game.run_soon(self, work, then)
	window.things = func(item: int) -> Dictionary:
		var it: Dictionary = play.inventory.items.item(item) if play.inventory != null else {}
		return {"name": String(it.get("name", "")), "icon": int((it.get("icon", {}) as Dictionary).get("handle", 0))}
	window.wait_of = func(power: int) -> float:
		for c in mercenaries.book.classes:
			if c.skills.has(power):
				return float(c.skills[power].does.cooldown)
		return 0.0
	window.slot_power = func(slot: int) -> String:      # HYPOTHESIS: the six opportunities of a slot are the bar's, in its order
		var bar: Array = play.skills.bar() if play.get("skills") != null else []
		return GameText.plain(String(Game.storage.text(int(bar[slot]), "name"))) if slot < bar.size() and int(bar[slot]) > 0 else ""
	window.purse = func() -> Array:
		var inv = play.inventory
		return [int(inv.currencies.get(MARKS, 0)), int(inv.currency_cap(MARKS))] if inv != null else [0, 0]
	window.changed.connect(func(): SaveGame.save("", "a mercenary"))
	window.take(mercenaries)
	if range(mercenaries.trees.size()).any(func(i): return mercenaries.open(i)):
		window.prepare()


func _used(a: Dictionary) -> void:
	if play.vendors == null:
		return
	var i := int(play.vendors.service(int(a.get("actor", -1))).get("mercenary", -1))
	if i < 0:
		return
	if window == null:
		mercenaries.asked(i)
	elif mercenaries.open(i):
		play.progress.close_all()
		window.open(i, true)


func _by_rules() -> void:
	var hire := Rules.whole("mercenaries.hire", ALONE)
	if _new("hire", hire) and hire > ALONE and hire != mercenaries.hired:
		mercenaries.hire(hire)
	var help := [Rules.whole("mercenaries.reinforce", ALONE), Rules.whole("mercenaries.reinforce_skill", -1), Rules.whole("mercenaries.reinforce_when", -1)]
	if _new("help", help) and int(help[0]) > ALONE:
		var all: Array = (mercenaries.class_at(help[0]).get("skills", {}) as Dictionary).keys()
		mercenaries.enlist(help[0], int(all[help[1]]) if int(help[1]) >= 0 and int(help[1]) < all.size() else -1, help[2])


func _new(rule: String, v) -> bool:
	if str(_ruled.get(rule)) == str(v):
		return false
	_ruled[rule] = v
	return true
