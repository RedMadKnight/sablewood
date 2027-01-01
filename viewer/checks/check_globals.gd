# A check of what the play takes from the globals (group 21): the limits of the currencies, how fast Fortify heals, an aspect on a
# two-handed weapon and on an amulet, from how near and how high a thing is used, how long a skill asked for in a blow is kept,
# what a level opens, how long a loading screen and the talk's log stand; the zoom and the sounds of a skill tree's style.
#
#   Godot --headless --path <repo> res://viewer/checks/check_globals.tscn -- <game dir> <definitions.json>
extends Node

const Globals = preload("res://viewer/globals.gd")
const Items = preload("res://viewer/items.gd")
const Inventory_ = preload("res://viewer/inventory.gd")
const Stacks = preload("res://viewer/skill_stacks.gd")
const Devices = preload("res://viewer/devices.gd")
const Ambient = preload("res://viewer/ambient.gd")
const Hero = preload("res://viewer/hero.gd")
const Progress = preload("res://viewer/player_progress.gd")
const UiDialog = preload("res://viewer/ui_dialog.gd")
const PanelKit = preload("res://viewer/ui_panel_kit.gd")
const Page = preload("res://viewer/ui_panel_page.gd")

var failed := 0
var passed := 0


func _say(good: bool, what: String) -> void:
	if good:
		passed += 1
	else:
		failed += 1
	print("check: %s: %s" % ["ok" if good else "FAIL", what])


class Busy extends Hero:      # a hero whose skill waits for `why`
	var why := "busy"
	var did := []
	func skill_block(_slot := 0) -> String:
		return why
	func skill(slot := 0) -> bool:
		did.append(slot)
		return true


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check: FAIL: the game cannot be opened")
		get_tree().quit(2)
		return
	s.set_locale("plpl")
	Game.storage = s
	var items = Items.new(s)
	_purse(s, items)
	_aspects(s, items)
	_say(is_equal_approx(Stacks.fortify_drain(s, 0.0), 0.01) and is_equal_approx(Stacks.fortify_drain(s, 1.0), 0.1) and is_equal_approx(Stacks.fortify_drain(s, 0.5), 0.055), "Fortify gives back 1 to 10 % of his life a second")
	_reach(s)
	_kept(s)
	_levels(s)
	_say(is_equal_approx(Globals.loop_seconds(s, "tInitialLoadingInfo", 0.0), 3.0), "the loading screen stands 3 s at least")
	_say(is_equal_approx(Globals.num(s, "flPlayerErrorCooldownTime"), 10.0), "10 s between two of his refusals")
	var g: Dictionary = UiDialog.ui_globals(s)
	_say(float(g.flChatMessageTimeUntilFade) == 20.0 and float(g.flChatMessageFadeDuration) == 2.0, "the log stands 20 s and goes in 2 s")
	var look := {}
	var kit = PanelKit.new(s, ClassDB.instantiate("SwUi"), Page.SKILL_TREE_DIALOG)
	Page._zoom_props(kit.raw_fields(Page.TREE_TEMPLATE, Page.TREE_HOST, Page.SKILL_TREE_DIALOG), look)
	_say(is_equal_approx(look.get("UNIT_MIN", 0.0), 0.52) and is_equal_approx(look.get("UNIT_MAX", 0.0), 1.25) and is_equal_approx(look.get("UNIT_FIRST", 0.0), 0.6) and is_equal_approx(look.get("WHEEL", 0.0), 0.3) and look.SOUNDS.is_empty(), "a class's tree: its zoom, no sounds of its own: %s" % [look])
	look = {}
	Page._zoom_props(kit.raw_fields(Page.GENERIC_TREE_TEMPLATE, Page.TREE_HOST, Page.GENERIC_TREE_DIALOG), look)
	_say((look.SOUNDS as Dictionary).size() == 9 and is_equal_approx(look.get("UNIT_MIN", 0.0), 0.65), "the general tree's: %s" % [look])
	print("check: %d well, %d not" % [passed, failed])
	get_tree().quit(1 if failed > 0 else 0)


func _purse(s, items) -> void:
	var cls := 0
	for e in s.toc_entries(74):
		if items.class_index(int(e.id)) >= 0:
			cls = int(e.id)
			break
	var inv = Inventory_.new(s, items, cls, 1)
	var most: int = inv.currency_cap(3)
	inv.add_currency(3, most - 5)
	inv.add_currency(3, 50)
	_say(most == 25000 and int(inv.currencies[3]) == most, "the gambler's counter stops at %d" % most)
	inv.currencies[3] = most + 100      # of an older save
	inv.add_currency(3, 10)
	_say(int(inv.currencies[3]) == most + 100 and inv.spend(3, 200) and int(inv.currencies[3]) == most - 100, "what he has above it stays, and is spent")
	inv.add_currency(3141592, 7)
	_say(inv.currency_cap(0) > 1000000 and inv.currency_cap(3141592) == 0 and int(inv.currencies[3141592]) == 7, "gold up to %d; a thing counted by its record has no limit there" % inv.currency_cap(0))


func _aspects(s, items) -> void:
	var tried := 0
	var good := 0
	for a in items.aspects():
		var rec: Dictionary = items._record(int(a.get("affix", a.get("sno", 0))))
		if int(rec.get("eMagicType", 0)) != 1 or (rec.get("ptItemAffixAttributes", []) as Array).is_empty():
			continue
		var one: Dictionary = items._affix_entry(rec, "aspect", 800, null, 0.5)
		if one.value == null or float(one.value) == 0.0:
			continue
		tried += 1
		var ways := {2.0: {"two_handed": true, "slots": ["main_hand"]}, 1.5: {"slots": ["amulet"]}, 1.0: {"slots": ["head"]}}
		var all := true
		for times in ways:
			var it: Dictionary = items._affix_entry(rec, "aspect", 800, null, 0.5, items._aspect_times(rec, ways[times]))
			all = all and is_equal_approx(float(it.value), float(one.value) * times) and is_equal_approx(float(it.max), float(one.max) * times)
		good += 1 if all else 0
		if tried == 40:
			break
	_say(tried == 40 and good == tried, "%d of %d aspects count twice on a two-handed weapon and half more on an amulet" % [good, tried])
	_say(items._aspect_times({"eMagicType": 2}, {"two_handed": true}) == 1.0, "a unique's own power does not")


func _reach(s) -> void:
	var well := -1
	for e in s.toc_entries(1):
		if String(e.name) == "Healing_Well_Basic":
			well = int(e.id)
			break
	var f: Dictionary = Devices.facts_of(s, well)
	_say(is_equal_approx(float(f.reach), 1.5), "a well is used from 1 m of its body's edge: %.2f" % float(f.get("reach", -1)))
	var amb = Ambient.new()
	amb.storage = s
	amb.stats = Ambient.Stats.new(s)
	var person := -1
	for e in s.toc_entries(1):
		if String(e.name).begins_with("NPC_") and bool(amb._facts(int(e.id)).npc):
			person = int(e.id)
			break
	_say(is_equal_approx(amb.interact_height({"actor": well}), 4.0), "a thing up to 4 m above or below him")
	_say(person > 0 and is_equal_approx(amb.interact_height({"actor": person}), 5.0), "a person up to 5 m")
	if amb is Node:
		amb.free()


func _kept(s) -> void:
	var h := Busy.new()
	h.storage = s
	_say(h._keep_press(2, "busy"), "asked for in a blow it is kept")
	h._kept_press(0.5)
	_say(h.did.is_empty(), "and not done while the blow lasts")
	h.why = ""
	h._kept_press(0.1)
	_say(h.did == [2], "but after it")
	h.why = "busy"
	h._keep_press(1, "busy")
	h._kept_press(1.1)
	h.why = ""
	h._kept_press(0.1)
	_say(h.did == [2], "a second later it is forgotten")
	h.why = "held"
	h._keep_press(1, "held")
	h._kept_press(0.25)
	h.why = ""
	h._kept_press(0.01)
	_say(h.did == [2] and not h._keep_press(0, "resource"), "held it is kept 0.2 s, and without his strength not at all")
	h.free()


func _levels(s) -> void:
	var p = Progress.new()
	p.tutorials.holds = func(_c): return true
	var all := []
	for level in range(1, 101):
		for t in p.level_notes(level):
			all.append("%d %s" % [level, t])
	_say(all.size() == 13 and p.level_notes(2).is_empty(), "what the levels open: %s" % [all])
	p.tutorials.holds = func(_c): return false
	_say(p.level_notes(5).is_empty() and p.level_notes(40).size() == 1, "one with a condition waits for it")
	if p is Node:
		p.free()
