# The numbers over those the hero strikes (fight_numbers.gd): that each kind of blow of the real combat.gd puts the number it took, by the
# records' sizes, and each state its word; on the made-up flat ground of check_zones.gd.
#   timeout 110 Godot --headless --path <repo> res://viewer/checks/check_fight_numbers.tscn -- <game dir> <definitions.json>
# NOT CHECKED here: how any of it looks.
extends "res://viewer/checks/check_zones.gd"

const FightNumbers = preload("res://viewer/fight_numbers.gd")
const Globals = preload("res://viewer/globals.gd")
const GameText = preload("res://viewer/game_text.gd")


class View extends Node3D:
	var combat = null
	var hero = null


class Hud extends Control:
	var view = null
	func _to_screen(p: Vector3): return Vector2(600 + p.x * 50.0, 600 - p.z * 50.0)


func _last(of: FightNumbers) -> Dictionary:
	return of.shown.back() if not of.shown.is_empty() else {}


func _checks(_ids: Dictionary, _args: PackedStringArray) -> void:
	var hud := Hud.new()
	hud.size = Vector2(1920, 1200)
	hud.view = View.new()
	hud.view.combat = c
	hud.view.hero = hero
	add_child(hud)
	hud.add_child(hud.view)
	var n := FightNumbers.new()
	n.hud = hud
	hud.add_child(n)
	n._process(0.0)
	var st = c.storage
	_say(Globals.num(st, "nFloatingDamageNumberFontSize") == 40.0 and is_equal_approx(n.number_px(0.1), 20.0) and is_equal_approx(n.number_px(3.0), 20.0), "a number is %.1f px of 1200 high" % n.number_px(0.1))
	_say(is_equal_approx(n.word_px(), 20.0), "a word %.1f px" % n.word_px())
	var colors := GameText.font_colors(st)
	for k in ["plain", "crit", "over", "over_crit", "vulnerable", "guard", "state"]:
		_say(colors.get(GameText.token_hash(Rules.text("fight_numbers.color_" + k, ""), false)) == n.color_of(k), "the colour of %s: %s" % [k, n.color_of(k)])

	# a plain blow, one sure to be critical, one that spends Overpower
	var a := _new([])
	a.node.position = Vector3(2, 0, 0)
	a.life = 1e7
	a.life_max = 1e7
	var use := {"power": 1, "name": "a blow", "scalar": 1.0, "class_scalar": -1, "damage_type": 0, "tags": [], "costs": [], "gives": [], "lays": [], "own": []}
	c.stats.given = c.stats.given if "given" in c.stats else {}
	var did: float = c.deals(a, use, 1234567.0, hero.position)
	_say(_last(n).text == "1\u00a0234\u00a0567" and _last(n).kind == "plain", "%.0f dealt, shown %s as %s" % [did, _last(n).text, _last(n).kind])
	c.deals(a, use.merged({"crit": true}), 50.4, hero.position)
	_say(_last(n).text == "50" and _last(n).kind == "crit", "a critical one: %s" % [_last(n)])
	c.deals(a, use.merged({"overpowers": true}), 50.0, hero.position)
	_say(_last(n).kind == "over", "an overpowering one")
	c.deals(a, use.merged({"overpowers": true, "crit": true}), 50.0, hero.position)
	_say(_last(n).kind == "over_crit", "both")
	c.stacks.heaps["overpower"] = {"n": 3, "left": 9.0, "k": {"what": "", "v": 0.0, "each": true, "times": false, "most": 3, "lasts": 9.0, "power": 0}}
	var spender := use.merged({"pays": [{"kind": "overpower", "take": 1, "v": 0.5, "each": false, "most": 0.0}]})
	c.stacks.used(c, spender)
	_say(spender.get("overpowers", false) and is_equal_approx(float(spender.stack_times), 1.5), "a skill that spends a stack overpowers")
	c.stacks.heaps.clear()
	c.stacks.used(c, spender)
	_say(not spender.get("overpowers", false), "and without one it does not")
	var crits := 0
	var all := 0
	for i in 200:
		n.shown.clear()
		if c.strike(a, use, 10) > 0.0 and not n.shown.is_empty():
			all += 1
			crits += 1 if _last(n).kind == "crit" else 0
	_say(all == 200 and crits < 60, "200 blows, 200 numbers, %d critical (chance %.3f)" % [crits, c.stats.crit_chance(use, c.state_with(a))])

	# what it takes none of; a mercenary's; one dead
	n.shown.clear()
	c.deals(a, use.merged({"by_mercenary": true}), 50.0, hero.position)
	_say(n.shown.is_empty(), "a mercenary's blow shows none")
	a["boons"] = {"shield": {"life": 1e6, "left": 9.0}}
	c.deals(a, use, 50.0, hero.position)
	_say(_last(n).text == n._words.Absorb, "a shield takes all: %s" % [_last(n).text])
	a.boons.erase("shield")

	# states, and his own guarding
	n.shown.clear()
	for k in FightNumbers.WORDS:
		c.told.emit("vulnerable" if k == 100 else "control", {"cc": k}, a)
	_say(not n._words.is_empty() and n.shown.size() == FightNumbers.WORDS.size() and n.shown.all(func(o): return o.text != ""), "the states' words: %s" % [n.shown.map(func(o): return o.text)])
	c.told.emit("control", {"cc": 2}, a)
	_say(n.shown.size() == FightNumbers.WORDS.size(), "a word that stands is not put twice")
	c.told.emit("dodge", {}, a)
	c.told.emit("block", {}, a)
	_say(_last(n).text == n._words.Block and _last(n).who == hero.get_instance_id(), "over the hero: %s, %s" % [n.shown[-2].text, _last(n).text])

	# places, their time, and how many at once
	var up := FightNumbers.top_of(a)
	n.shown.clear()
	c.deals(a, use, 50.0, hero.position)
	var plain: float = _last(n).at.z
	a["rank"] = 2
	c.deals(a, use, 50.0, hero.position)
	_say(is_equal_approx(plain, a.node.position.z + up) and is_equal_approx(_last(n).at.z - plain, 0.25), "it begins %.2f m up, an elite's 0.25 m higher" % up)
	for i in 100:
		c.deals(a, use, 50.0, hero.position)
	_say(n.shown.size() == Rules.whole("fight_numbers.most", 60), "no more than %d at once" % n.shown.size())
	Rules.for_now("fight_numbers.show_plain", false)
	n.shown.clear()
	c.deals(a, use, 50.0, hero.position)
	_say(n.shown.is_empty(), "turned off by the rule")
	Rules.for_now("fight_numbers.show_plain", true)
	c.deals(a, use, 50.0, hero.position)
	await get_tree().process_frame
	await get_tree().process_frame
	n._process(1.1)
	_say(n.shown.is_empty(), "gone after its time")
	hud.queue_free()
