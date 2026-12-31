# A check of viewer/player_events.gd and player_progress.gd: a play scene of stand-ins (only what they ask of it) is
# given to them, its parts tell what they tell in play, and the events and the tutorials that follow are looked at.
#
#   Godot --headless --path <repo> res://viewer/checks/check_progress.tscn -- <game dir> <definitions.json>
extends Node

class Fight extends RefCounted:
	signal killed(a)
	signal hero_hurt(damage, by)
	signal hero_dodged(by)
	signal hero_died
	signal hero_revived
	signal levelled(level)
	signal paragon_levelled(level)
	signal told(event, use, a)
	func monster(actor: int) -> Dictionary:
		return {"actor": actor, "family": 7} if actor == 5 else {}

class Things extends RefCounted:
	signal used(a, what)
	var list := []
	func things(_ambient) -> Array:
		return list
	func handles(_a) -> bool:
		return true
	func usable(_a) -> bool:
		return true
	func facts(_actor: int) -> Dictionary:
		return {"kind": "shrine"}

class Hero extends Node3D:
	var life := 100.0
	var life_max := 100.0

class Ambient extends RefCounted:
	var actors := []

class View extends Node3D:
	var combat = Fight.new()
	var devices = Things.new()
	var ambient = Ambient.new()
	var hero = Hero.new()

class Goods extends RefCounted:
	signal changed
	signal slot_changed(slot, instance)
	signal currency_changed(currency, amount)
	signal potions_changed(count, most)
	signal socketed(instance, gem, put)
	const TABS := [0]
	var potions := 3
	var currencies := {0: 100}
	var equipped := {}
	var bag := []
	var class_sno := 0
	func cells(_tab: int) -> Array:
		return bag

class Play extends Node:
	var view = View.new()
	var inventory = Goods.new()
	var plan := {"world": 1}
	var skills = null
	var bag = null
	var shop = null
	var runner = null
	var population = null
	var vendors = null
	var items = null
	var hud = null
	var igc_player = null
	var quest := -1

var passed := 0
var failed := 0
var told := []


func _say(good: bool, what: String) -> void:
	if good:
		passed += 1
	else:
		failed += 1
	print("check: %s: %s" % ["ok" if good else "FAIL", what])


func _had(what: String) -> bool:
	return told.any(func(e): return e[0] == what)


func _look(p) -> void:
	p.events._look = 0.0
	p.events._process(0.01)


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check: FAIL: the game cannot be opened")
		get_tree().quit(2)
		return
	s.set_locale("plpl")
	Game.storage = s
	var play := Play.new()
	add_child(play)
	play.add_child(play.view)
	play.view.add_child(play.view.hero)
	var p = load("res://viewer/player_progress.gd").new()
	add_child(p)
	p.setup(play)
	p.tutorials.take(p.Tutorials.read(s))
	p.ready_to_show = true
	p.events.set_process(false)
	p.events.happened.connect(func(what, facts): told.append([what, facts]))
	_look(p)
	_say(_had("started") and _had("world"), "the hero stands: %s" % str(told))
	_say(p.tutorials.by_name["prologue_movement"] in p.tutorials.waiting, "the first tip waits")
	play.view.hero.position = Vector3(3, 0, 0)
	_look(p)
	_say(_had("moved"), "he moved")
	var n := Node3D.new()
	play.view.add_child(n)
	play.view.ambient.actors = [{"actor": 5, "node": n, "fight": {}}]
	_look(p)
	_look(p)
	_say(told.filter(func(e): return e[0] == "foe_near").size() == 1, "a foe near is told once")
	_say(told.filter(func(e): return e[0] == "near_shrine").size() == 1, "a shrine near is told once")
	play.view.hero.life = 20.0
	_look(p)
	_say(_had("life_low"), "his life is low")
	play.view.combat.told.emit("crit", {"power": 77}, {})
	play.view.combat.told.emit("kill", {"power": 77, "damage_type": 1}, {})
	play.view.combat.killed.emit({"actor": 5, "rarity": 2, "level": 3})
	_say(told.filter(func(e): return e[0] == "killed")[0][1].by == {"power": 77, "damage_type": 1, "crit": true}, "the blow that felled it is told")
	play.view.combat.killed.emit({"actor": 6})
	_say(_had("killed") and _had("broke"), "a foe killed and a thing broken are told apart")
	play.inventory.currency_changed.emit(0, 140)
	play.inventory.currency_changed.emit(3, 5)
	var got := told.filter(func(e): return e[0] == "gained").map(func(e): return [e[1].currency, e[1].amount])
	_say(got == [[0, 40], [3, 5]], "currencies by what was gained: %s" % str(got))
	_say(int(p.tutorials.on_currency[3][0]) in p.tutorials.waiting, "the first of a currency brings the tutorial its row names")
	play.inventory.bag = [{"sno": 9, "seed": 1}, {}]
	play.inventory.changed.emit()
	play.inventory.changed.emit()
	_say(told.filter(func(e): return e[0] == "thing_got").size() == 1, "a new thing is told once")
	told.clear()
	play.view.combat = Fight.new()       # another world's
	_look(p)
	play.view.combat.levelled.emit(2)
	_say(told.filter(func(e): return e[0] == "level").size() == 1, "the new world's fight is listened to")
	_say(not p._uncounted.is_empty(), "%d happenings wait for the achievements' records" % p._uncounted.size())
	p.take_achievements(p.Achievements.read(s))
	_say(p.counting and p._uncounted.is_empty(), "the achievements are read and what waited is counted")
	var first = p.achievements.all.keys().filter(func(i): return p.achievements.all[i].rewards.any(func(w): return w.kind == "title"))[0]
	p.achievements._earn(first)
	_say(not p.rewards.of("title").is_empty(), "a title earned is the account's")
	print("check_progress: %d ok, %d failed" % [passed, failed])
	get_tree().quit(1 if failed > 0 else 0)
