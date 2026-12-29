# A check of viewer/save_game.gd (format 2, opisy/zapis_gry.md) and of the to_save / from_save of
# the systems whose parts it keeps.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_save.gd -- <game dir> <definitions.json>
#
# 1. the file's own rules: the list, the file kept before, a file cut short at several lengths, a
#    changed byte, a file of another format (not read, the game goes on without it), delete;
# 2. each part alone: its object is filled, saved, read into a new object, and saved again: the
#    two texts must be the same (a thing, the bag and the purse, the shops, the account's chest,
#    craftsmen and looks); hero, body, campaign, map and objects as their files keep them;
# 3. the whole file: every object attached, save, close, load, new objects attached, save again:
#    each part's text in the file is the same; a save cut between the hero's file and the
#    account's is mended from the file kept before.
# The quest book, the skills and the wardrobe have checks of their own.
# The files go to user://saves_check (removed at the end), never to user://saves.
# A script error would leave it hanging: run it under `timeout`.
extends SceneTree

const QUEST := 449536            # the prologue's first quest: its record names the campaign's world
const VENDOR_NAMES := ["NPC_Frac_Prologue_Vendor_Weapons", "NPC_Frac_Prologue_Vendor_Potions"]

var SaveGame
var failed := 0
var passed := 0
var s                            # SwStorage


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("usage: -- <game dir> <definitions.json>")
		quit(2)
		return
	# scripts are loaded here, not preloaded: some name the autoload Game, which stands only now
	SaveGame = load("res://viewer/save_game.gd")
	SaveGame.dir = "user://saves_check"
	_clean()
	_files()
	s = ClassDB.instantiate("SwStorage")
	if s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check_save: cannot open the game: ", s.get_error() if s != null else "no native module")
		failed += 1
	else:
		_systems()
	_clean()
	print("\ncheck_save: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func ok(cond: bool, what: String) -> bool:
	if cond:
		passed += 1
		print("  ok    ", what)
	else:
		failed += 1
		print("  FAIL  ", what)
	return cond


func _clean() -> void:
	SaveGame.close()
	SaveGame._acct = {}
	var d := DirAccess.open(SaveGame.dir)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	DirAccess.remove_absolute(SaveGame.dir)


# A value as the save file writes it (every digit of a real number).
func _text(v) -> String:
	return JSON.stringify(v, "", true, true)


# A value as a file gives it back (numbers as JSON's, keys as text).
func _through_json(v):
	return JSON.parse_string(_text(v))


# Deep comparison with numbers taken as numbers (1 and 1.0 are the same, floats within 1e-4).
func _same(a, b, path := "") -> String:
	if a is Dictionary and b is Dictionary:
		for k in a:
			if not b.has(k) and not b.has(str(k)):
				return "%s/%s is missing" % [path, k]
			var r := _same(a[k], b[k] if b.has(k) else b[str(k)], "%s/%s" % [path, k])
			if r != "":
				return r
		if a.size() != b.size():
			return "%s: %d keys against %d" % [path, a.size(), b.size()]
		return ""
	if a is Array and b is Array:
		if a.size() != b.size():
			return "%s: %d entries against %d" % [path, a.size(), b.size()]
		for i in a.size():
			var r := _same(a[i], b[i], "%s[%d]" % [path, i])
			if r != "":
				return r
		return ""
	if (a is int or a is float) and (b is int or b is float):
		return "" if absf(float(a) - float(b)) <= 1e-4 * maxf(1.0, absf(float(a))) else "%s: %s against %s" % [path, a, b]
	if typeof(a) != typeof(b) or a != b:
		return "%s: %s against %s" % [path, a, b]
	return ""


func same(a, b, what: String) -> bool:
	var r := _same(_through_json(a), _through_json(b))
	return ok(r == "", what if r == "" else "%s: %s" % [what, r])


# The two saved forms are the same text, letter for letter (where they are not, the first
# difference is told).
func same_text(a, b, what: String) -> bool:
	var ta := _text(a)
	var tb := _text(b)
	if ta == tb:
		return ok(true, what)
	var at := 0
	while at < mini(ta.length(), tb.length()) and ta[at] == tb[at]:
		at += 1
	return ok(false, "%s: the texts part at %d: \"%s\" against \"%s\"" % [what, at, ta.substr(maxi(0, at - 40), 100), tb.substr(maxi(0, at - 40), 100)])


# A part without the fields save_game.gd keeps in it itself.
func _without(part: Dictionary, keys: Array) -> Dictionary:
	var out := part.duplicate(true)
	for k in keys:
		out.erase(k)
	return out


# ======================================================================================
# The file's own rules
# ======================================================================================

func _files() -> void:
	print("\n== the file ==")
	var hero := {"name": "Sprawdzian", "actor": 176832, "class_sno": 169776, "female": false,
		"style": {"face": 1, "hair": 3, "skin": 2, "hair_color": 1292299, "armour": true}, "seasonal": true, "hardcore": false, "solo": false}
	var slot: String = SaveGame.create(hero)
	ok(slot != "", "create gives a slot (%s)" % slot)
	var list: Array = SaveGame.list()
	ok(list.size() == 1 and String(list[0].name) == "Sprawdzian" and int(list[0].actor) == 176832 and int(list[0].level) == 1 and not bool(list[0].started),
		"list shows the new hero: %s" % str(list))
	var body: Dictionary = SaveGame.load(slot)
	ok(not body.is_empty() and SaveGame.current == slot, "load makes it the game in play")
	ok(int(body.get("format", 0)) == 2 and body.get("parts") is Dictionary and body.has("saves"), "the file is {format 2, saves, parts}")
	same(_without(SaveGame.part("hero"), ["created", "played", "mods"]), hero, "the hero part comes back as written")
	ok(int(SaveGame.part("hero").get("created", 0)) > 0 and SaveGame.part("hero").has("played"), "and holds when the hero was made and how long he was played")

	var on: Array = SaveGame.Mods.on()
	ok(SaveGame.part("hero").get("mods") == on and SaveGame.mods_differ() == "", "and the mods he is played with: %s" % str(on))
	SaveGame.state.parts.hero["mods"] = on + ["a mod that is gone"]
	ok(SaveGame.mods_differ().contains("a mod that is gone"), "a missing one is told: %s" % SaveGame.mods_differ())
	SaveGame.state.parts.hero.erase("mods")
	ok(SaveGame.mods_differ() == "", "a file that says nothing of mods tells nothing")

	# a part given by an object, a part with no object (kept), a giver that gives {} (kept)
	var giver := Giver.new()
	giver.d = {"level": 7, "life": 31.5, "position": [1.25, -2.5, 3.0], "facing": 0.75}
	ok(not SaveGame.attach("body", giver), "attach hands nothing over when the file has no such part")
	ok(SaveGame.save("", "check"), "save writes")
	ok(FileAccess.file_exists(SaveGame.path_of(slot) + ".bak") and not FileAccess.file_exists(SaveGame.path_of(slot) + ".tmp"),
		"written beside and renamed: the file before is kept as .bak, no .tmp is left")
	ok(SaveGame.part("hero").get("mods") == on, "a save notes the mods of this run")
	ok(int(SaveGame.state.saves) == 1 and int(SaveGame.account().parts.hero_counts[slot]) == 1 and FileAccess.file_exists(SaveGame.dir.path_join("account.save")),
		"the save is counted, and the account's file holds the count beside the hero's slot")
	SaveGame.close()
	ok(not SaveGame.save("", "check") and SaveGame.last_error != "", "save with no game in play does nothing (%s)" % SaveGame.last_error)
	SaveGame.load(slot)
	var taker := Giver.new()
	ok(SaveGame.attach("body", taker), "attach hands the saved part over")
	same(taker.d, giver.d, "the body part comes back as written")
	same(_without(SaveGame.part("hero"), ["created", "played", "mods"]), hero, "a part with no object stays in the file")
	taker.d = {}
	SaveGame.save("", "check")
	SaveGame.load(slot)
	same(SaveGame.part("body"), giver.d, "a giver that gives {} leaves its part as it was")
	list = SaveGame.list()
	ok(list.size() == 1 and int(list[0].level) == 7, "list shows the saved level (%d)" % int(list[0].level))
	ok(not SaveGame.slots().has("account"), "the account's file is no character")
	SaveGame.close()

	# the file kept before: the newest damaged, the one before it is read
	var path: String = SaveGame.path_of(slot)
	var whole := FileAccess.get_file_as_bytes(path)
	_put(path, whole.slice(0, whole.size() / 2))
	ok(not SaveGame.read(slot).is_empty(), "the newest file cut short: the one kept before it is read")

	# cut short at several lengths, with nothing kept before: must fail, and say why
	DirAccess.remove_absolute(path + ".bak")
	for n in [0, 1, 10, whole.find(10), whole.find(10) + 1, whole.size() / 2, whole.size() - 1]:
		_put(path, whole.slice(0, n))
		var b: Dictionary = SaveGame.read(slot)
		ok(b.is_empty() and SaveGame.last_error != "", "cut short to %d of %d bytes: not read (%s)" % [n, whole.size(), SaveGame.last_error])
	ok(SaveGame.load(slot).is_empty() and SaveGame.current == "", "load of a file cut short: nothing in play")
	ok(SaveGame.list().is_empty(), "list leaves a file cut short out")
	# a changed byte in the body, the same length
	var changed := whole.duplicate()
	changed[whole.size() - 20] = 0x39 if changed[whole.size() - 20] != 0x39 else 0x38
	_put(path, changed)
	ok(SaveGame.read(slot).is_empty(), "a changed byte: not read (%s)" % SaveGame.last_error)
	_put(path, "to nie jest zapis\n{}".to_utf8_buffer())
	ok(SaveGame.read(slot).is_empty(), "another file: not read (%s)" % SaveGame.last_error)
	_put(path, whole)
	ok(not SaveGame.read(slot).is_empty(), "the whole file again: read")

	# a file of another format: whole and unchanged by its own check, yet not read, and the game
	# goes on with nothing in play (every system keeps its starting state)
	var others := {
		"other_0001": [{"format": 1, "saves": 3, "parts": {"hero": hero}}, {}],
		"other_0002": [{"format": 3, "saves": 1, "parts": {"hero": hero, "bag": {"worn": {}}}}, {}],
		# as a build before the format wrote it: the format's name in the check line, none in the body
		"other_0003": [{"created": 1, "saved_at": 2, "saves": 4, "parts": {"hero": hero, "inventory": {"item_list": {"items": []}}}}, {"format": "sablewood-save", "version": 1}],
		"other_0004": [{"format": "2", "saves": 1, "parts": {"hero": hero}}, {}],
	}
	for name in others:
		_put_checked(SaveGame.path_of(name), others[name][0], others[name][1])
		var before := FileAccess.get_file_as_bytes(SaveGame.path_of(name))
		ok(SaveGame.read(name).is_empty() and SaveGame.last_error.contains("format"), "%s, another format: not read (%s)" % [name, SaveGame.last_error])
		ok(SaveGame.load(name).is_empty() and SaveGame.current == "" and SaveGame.part("hero").is_empty(), "%s: load puts nothing in play" % name)
		var lone := Giver.new()
		ok(not SaveGame.attach("bag", lone) and lone.d.is_empty() and not SaveGame.save("", "check"),
			"%s: an object attached then takes nothing and nothing is written" % name)
		ok(FileAccess.get_file_as_bytes(SaveGame.path_of(name)) == before and not FileAccess.file_exists(SaveGame.path_of(name) + ".bak"), "%s: the file is left as it was" % name)
	ok(SaveGame.list().size() == 1, "list: the one readable game, the files of another format left out (%d)" % SaveGame.list().size())
	var next: String = SaveGame.create(hero)
	ok(next != "" and not others.has(next) and next != slot, "a new hero takes a slot of his own (%s)" % next)
	SaveGame.delete(next)
	for name in others:
		for end in ["", ".bak"]:
			DirAccess.remove_absolute(SaveGame.path_of(name) + end)
	# the account's file of another format: a blank account, and a hero still loads
	var acc_path: String = SaveGame.path_of("account")
	var acc_whole := FileAccess.get_file_as_bytes(acc_path)
	for end in ["", ".bak"]:
		DirAccess.remove_absolute(acc_path + end)
	_put_checked(acc_path, {"format": 1, "saves": 9, "parts": {"purse": {"0": 500}, "hero_counts": {slot: 77}}}, {})
	SaveGame._acct = {}
	ok(not SaveGame.account().parts.has("purse") and int(SaveGame.account().get("saves", -1)) == 0, "the account's file of another format: a blank account")
	ok(not SaveGame.load(slot).is_empty() and SaveGame.current == slot, "and a hero loads beside it")
	SaveGame.close()
	_put(acc_path, acc_whole)
	SaveGame._acct = {}

	# the character list kept before the saves, taken over once
	var old := {"actor": 2257570, "class": 7, "female": true, "hardcore": false, "level": 4, "name": "test",
		"picks": {"eye": 6, "face": 2, "hair": 1292342, "name": "test"}, "seasonal": true, "solo": false,
		"style": {"armour": true, "beard": -1, "eye": 1272350, "face": 1, "hair": 17, "hair_color": 1292342, "jewelry": -1, "makeup": 1281241}}
	var heroes_path: String = SaveGame.dir.path_join("heroes_check.json")
	_put(heroes_path, JSON.stringify([old, old]).to_utf8_buffer())
	ok(SaveGame.import_heroes(heroes_path) == 2 and SaveGame.list().size() == 3, "the old character list: 2 heroes taken over (%d in the list)" % SaveGame.list().size())
	ok(SaveGame.import_heroes(heroes_path) == 0, "and not a second time")
	var taken: Dictionary = SaveGame.list()[-1]
	ok(String(taken.name) == "test" and int(taken.actor) == 2257570 and bool(taken.female) and int(taken.level) == 4 and int(taken.style.hair_color) == 1292342,
		"a hero of the list has his name, actor, look and level")

	# delete
	SaveGame.load(slot)
	ok(SaveGame.delete(slot) and SaveGame.current == "" and SaveGame.read(slot).is_empty(), "delete removes the file and ends the game in play")
	ok(not SaveGame.account().parts.hero_counts.has(slot), "and the account forgets the hero's count")
	ok(not SaveGame.delete(slot), "delete of a slot that is gone says so")
	for sl in SaveGame.slots():
		SaveGame.delete(sl)
	ok(SaveGame.list().is_empty(), "all deleted: the list is empty")


func _put(path: String, bytes: PackedByteArray) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()


# A file with a true check line (the body's size and SHA-256, and `more` beside them) before `body`.
func _put_checked(path: String, body: Dictionary, more: Dictionary) -> void:
	var text := JSON.stringify(body).to_utf8_buffer()
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update(text)
	var head := more.duplicate()
	head["bytes"] = text.size()
	head["sha256"] = hc.finish().hex_encode()
	var bytes := (JSON.stringify(head) + "\n").to_utf8_buffer()
	bytes.append_array(text)
	_put(path, bytes)


class Giver:
	extends RefCounted
	var d := {}
	func to_save() -> Dictionary:
		return d
	func from_save(p: Dictionary) -> void:
		d = p


# ======================================================================================
# The systems' parts
# ======================================================================================

func _systems() -> void:
	var Items = load("res://viewer/items.gd")
	var InventoryScript = load("res://viewer/inventory.gd")
	var VendorsScript = load("res://viewer/vendors.gd")
	var HeroScript = load("res://viewer/hero.gd")
	var HeroCustom = load("res://viewer/hero_custom.gd")
	var Prologue = load("res://viewer/prologue.gd")
	var Hud = load("res://viewer/hud.gd")
	var Ambient = load("res://viewer/ambient.gd")
	var made := {}       # part -> the object filled here
	var again := {}      # part -> a new object, to take the saved part

	# ---- hero (hero_custom.gd) ----
	print("\n== hero ==")
	var actor := 176832   # barbarianM
	var cls: int = InventoryScript.class_of_actor(s, actor)
	var hc = HeroCustom.new()
	hc.texts = func(_label: String, fallback: String) -> String: return fallback   # the panel's own, not kept
	hc.image = func(_handle): return null
	hc.setup(s, 0, actor, false)
	for k in ["face", "hair_style", "facial", "eye", "makeup", "jewelry", "marking", "marking_color"]:
		hc.picks[k] = mini(2, maxi(0, (hc.lists.get(k, []) as Array).size() - 1))
	hc.picks.name = "Sprawdzian"
	hc.picks.hardcore = true
	hc.picks.seasonal = false
	var hero_part: Dictionary = hc.to_save()
	print("  ", hero_part)
	ok(int(hero_part.actor) == actor and int(hero_part.class_sno) == cls and cls > 0, "the hero part names the actor %d and its class record %d" % [actor, cls])
	var hc2 = HeroCustom.new()
	hc2.from_save(_through_json(hero_part))
	ok(String(hc2.picks.name) == "Sprawdzian" and bool(hc2.picks.hardcore) and not bool(hc2.picks.seasonal), "name and flags come back")
	var want_style: Dictionary = hc.style()
	want_style.armour = true
	same(HeroCustom.style_of(_through_json(hero_part)), want_style, "the look comes back as the exporter takes it")
	same(HeroCustom.style_of({}), {"face": -1, "hair": -1, "beard": -1, "jewelry": -1, "eye": -1, "makeup": -1, "marking": -1,
		"marking_color": -1, "skin": -1, "hair_color": HeroCustom.DEFAULT_HAIR, "armour": true}, "a save without a look gives the defaults")

	# ---- body (hero.gd) ----
	print("\n== body ==")
	var h1 = HeroScript.new()
	h1.level = 6
	h1.life_max = 180.0
	h1.life = 122.5
	h1.position = Vector3(-1432.25, 148.5, 21.125)
	h1.rotation.z = 1.25
	var body_part: Dictionary = h1.to_save()
	print("  ", body_part)
	var h2 = HeroScript.new()
	h2.from_save(_through_json(body_part))
	ok(h2.level == 6 and is_equal_approx(h2.rotation.z, 1.25) and is_equal_approx(h2.saved_life, 122.5), "level, facing and the life to take come back")
	h2.from_save({})
	ok(h2.level == 6 and h2.saved_life < 0.0, "an empty part leaves the level and gives no life to take")
	var h3 = HeroScript.new()
	h3.from_save({"level": 3, "life": 0.0, "new_field": [1, 2]})
	ok(h3.level == 3 and h3.saved_life < 0.0, "no life left in the save: none to take (the hero comes back whole); an unknown field is passed over")
	made["body"] = h1
	again["body"] = HeroScript.new()

	# ---- things, the bag, the shops ----
	print("\n== a thing, the bag, the shops ==")
	var items = Items.new(s)
	var level := 6
	var inv = InventoryScript.new(s, items, cls, level)
	inv.fill_starting(0)
	inv.add_currency(0, 250000)
	inv.add_currency(424242, 17)   # a currency counted by its item's record
	inv.use_potion()
	var vendors = VendorsScript.new(s, items)
	var shop_actors := []
	for en in s.toc_entries(1):
		if String(en.name) in VENDOR_NAMES:
			shop_actors.append(int(en.id))
	var bought := 0
	var first_shop := -1
	for va in shop_actors:
		if vendors.category(va) != "vendor":
			continue
		var goods: Array = vendors.stock(va, level, cls, 0).duplicate()
		print("  shop %d: %d goods" % [va, goods.size()])
		var n := 0
		for g in goods:
			if n >= 4:
				break
			var why: String = vendors.buy(va, g, inv)
			if why == "":
				n += 1
				bought += 1
				print("    bought %s (%d) quality %d, %d affixes" % [g.name, int(g.sno), int(g.quality), (g.affixes as Array).size()])
		if n > 0 and first_shop < 0:
			first_shop = va
	ok(bought > 0, "%d things bought from the shops for the bag" % bought)
	# things made here too, of every quality the starting things may have
	var seeds := 0
	for e in items.starting_items(cls):
		for ql in items.item(int(e.sno)).get("qualities", [0]):
			seeds += 1
			inv.add(items.roll(int(e.sno), level, 1000 + seeds, int(ql)))
	# a thing sold (the buy-back row), a worn thing worn down, a thing in the chest
	if first_shop > 0:
		var cells: Array = inv.cells(0)
		for i in cells.size():
			if not (cells[i] as Dictionary).is_empty():
				ok(vendors.sell(first_shop, inv, 0, i) == "", "a thing sold to shop %d (buy-back row: %d)" % [first_shop, vendors.buyback.size()])
				break
	ok(vendors.wear(inv) > 0, "the worn things lose durability")
	var rolled := 0
	for tab in InventoryScript.TABS:
		for c in inv.cells(tab):
			if not (c as Dictionary).is_empty():
				for a in c.get("affixes", []):
					if String(a.kind) == "rolled":
						rolled += 1
	ok(rolled > 0, "the bag holds things with rolled affixes (%d affixes)" % rolled)

	# a thing alone
	var sample := {}
	for c in inv.cells(0):
		if not (c as Dictionary).is_empty() and not (c.get("affixes", []) as Array).is_empty():
			sample = c
	if ok(not sample.is_empty(), "a thing with affixes to try: %s (%d)" % [sample.get("name", "?"), int(sample.get("sno", 0))]):
		var first: Dictionary = items.to_save(sample)
		print("  a thing's saved form: ", _text(first))
		same_text(items.to_save(sample), first, "a thing saved twice gives the same text")
		var sd: Dictionary = _through_json(first)
		var back: Dictionary = items.from_save(sd)
		ok(String(back.name) == String(sample.name) and int(back.quality) == int(sample.quality) and int(back.power) == int(sample.power)
			and int(back.get("required_level", 0)) == int(sample.get("required_level", 0)), "made again: name, quality, power and required level the same")
		same_text(items.to_save(back), first, "made again it saves as the same text")
		ok(items.tooltip_text(back) == items.tooltip_text(sample), "its tooltip the same, line for line")
		var lines_same: bool = (back.affixes as Array).size() == (sample.affixes as Array).size()
		for i in mini((back.affixes as Array).size(), (sample.affixes as Array).size()):
			if int(back.affixes[i].sno) != int(sample.affixes[i].sno) or String(back.affixes[i].kind) != String(sample.affixes[i].kind) \
					or not Items._same_values(back.affixes[i].values, sample.affixes[i].values):
				lines_same = false
		ok(lines_same, "its lines the same: record, kind and values, in order")
		var last: Dictionary = sd.rolls[-1]
		if not (last.values as Array).is_empty() and last.values[0] != null:
			var before := float(last.values[0])
			last.values[0] = before + 7.0
			var other: Dictionary = items.from_save(sd)
			ok(is_equal_approx(float(other.affixes[-1].get("rolled_values", other.affixes[-1].values)[0]), before + 7.0),
				"a saved value the draw would not give is kept (its text: \"%s\" -> \"%s\")" % [back.affixes[-1].text, other.affixes[-1].text])
		sd.rolls.pop_back()
		ok((items.from_save(sd).affixes as Array).size() == (sample.affixes as Array).size() - 1, "a line the save does not have is not given")
		sd.erase("rolls")
		ok((items.from_save(sd).affixes as Array).size() == (sample.affixes as Array).size(), "a save without the lines gives the draw's")
	ok(items.from_save({"item": 1, "seed": 3, "level": 3}).is_empty() and items.from_save({}).is_empty() and items.to_save({"sno": 1}).is_empty() and items.to_save({}).is_empty(),
		"a thing the game does not have gives nothing, either way")

	# the chest, the craftsmen, the looks (the account's)
	var put_at := -1
	for i in inv.cells(0).size():
		if not inv.cell(0, i).is_empty():
			put_at = i
	vendors.stash_tab_count()                               # the chest's first tab is made
	vendors.stash_tabs.append({"name": "", "cells": []})   # a second tab, as if bought
	ok(put_at >= 0 and vendors.stash_put(inv, 0, put_at, 1, 7) == "", "a thing of the bag put into cell 7 of the chest's second tab")
	vendors.stash_rename(1, "Zapas")
	vendors.stash_set_icon(1, 3)
	vendors.stash_tab = 1
	vendors.crafter_data(700001).recipes.append_array([11, 12])
	vendors.crafter_data(700002)   # asked for, has learnt nothing: not written
	for sl in inv.slots():
		if inv.equipped.has(sl):
			vendors.transmog_unlock(int(inv.equipped[sl].sno))
	vendors.potion_tier = 2
	vendors.tick(4321.5)

	# ---- the bag (inventory.gd) ----
	var inv_part: Dictionary = inv.to_save()
	print("  bag part: %d worn, %d cells, purse %s, potions %d/%d, level %d, %d bytes" % [(inv_part.worn as Dictionary).size(), (inv_part.cells as Array).size(),
		str(inv_part.get("purse")), int(inv_part.potions), int(inv_part.potions_max), int(inv_part.level), _text(inv_part).length()])
	ok(not (inv_part.worn as Dictionary).is_empty() and not (inv_part.cells as Array).is_empty() and int(inv_part.purse["0"]) == inv.gold() and int(inv_part.purse["424242"]) == 17,
		"the bag part holds worn things by slot, cells, and (with no purse keeper) the currencies by number")
	same_text(inv.to_save(), inv_part, "the bag saved twice gives the same text")
	var inv2 = InventoryScript.new(s, items, cls, 1)
	inv2.from_save(_through_json(inv_part))
	same_text(inv2.to_save(), inv_part, "the bag read into a new one saves as the same text")
	var texts_same := true
	for sl in inv.slots():
		if inv.equipped.has(sl) != inv2.equipped.has(sl) or (inv.equipped.has(sl) and items.tooltip_text(inv.equipped[sl]) != items.tooltip_text(inv2.equipped[sl])):
			texts_same = false
	for tab in InventoryScript.TABS:
		for i in inv.cells(tab).size():
			var a: Dictionary = inv.cells(tab)[i]
			var b: Dictionary = inv2.cells(tab)[i]
			if a.is_empty() != b.is_empty() or (not a.is_empty() and (items.tooltip_text(a) != items.tooltip_text(b) or int(a.get("count", 1)) != int(b.get("count", 1)))):
				texts_same = false
	ok(texts_same, "every worn thing and every cell shows the same tooltip and count")
	ok(inv2.gold() == inv.gold() and inv2.potions == inv.potions and inv2.potions_max == inv.potions_max and inv2.level == level, "gold %d, charges %d, level %d" % [inv2.gold(), inv2.potions, inv2.level])
	ok(is_equal_approx(inv2.weapon_damage().x, inv.weapon_damage().x) and inv2.armor() == inv.armor(), "weapon damage and armour the same")
	var worn_down := false
	for sl in inv2.equipped:
		if inv2.equipped[sl].has("durability") and is_equal_approx(float(inv2.equipped[sl].durability), float(inv.equipped[sl].durability)):
			worn_down = true
	ok(worn_down, "a worn thing's durability comes back")
	var inv3 = InventoryScript.new(s, items, cls, 1)
	inv3.fill_starting(0)
	inv3.add_currency(0, 5)
	inv3.from_save({})
	ok(inv3.equipped.is_empty() and inv3.gold() == 0 and inv3.potions == inv3.potions_max and inv3.free_cells(0) == InventoryScript.COLUMNS * InventoryScript.ROWS,
		"an empty part: nothing worn, an empty bag, no gold, the charges full")
	var odd: Dictionary = _through_json(inv_part)
	var a_thing: Dictionary = (odd.worn as Dictionary).values()[0]
	odd["new_field"] = {"x": 1}
	odd.worn["no_such_slot"] = a_thing.duplicate(true)
	odd.cells.append({"tab": 0, "cell": 100000, "item": a_thing.duplicate(true)})
	odd.cells.append({"tab": 0, "cell": 1, "item": {"item": 1, "seed": 1, "count": 1}})
	odd.cells.append("not a cell")
	var inv4 = InventoryScript.new(s, items, cls, 1)
	inv4.from_save(odd)
	ok(inv4.equipped.size() == inv.equipped.size() and inv4.free_cells(0) == inv.free_cells(0) - 2,
		"an unknown field passed over, a thing the game lacks left out, a thing with no slot or cell of its own put into a free cell")
	var inv5 = InventoryScript.new(s, items, cls, 1)
	inv5.from_save({"worn": [], "cells": {}, "waiting": 3, "purse": []})
	ok(inv5.equipped.is_empty() and inv5.gold() == 0, "fields of another kind than expected: the starting state")
	# a bag too small for what the save holds: the rest waits and is saved again
	var full: Dictionary = _through_json(inv_part)
	for i in InventoryScript.COLUMNS * InventoryScript.ROWS + 2:
		full.cells.append({"tab": 0, "cell": -1, "item": a_thing.duplicate(true)})
	var inv6 = InventoryScript.new(s, items, cls, 1)
	inv6.from_save(full)
	var waits: Array = inv6.to_save().get("waiting", [])
	ok(inv6.free_cells(0) == 0 and waits.size() == (inv_part.cells as Array).size() + 2 - _cells_off_tab(inv_part, 0),
		"more things than the bag has cells: none lost, %d wait in the save" % waits.size())
	# the purse (the account's): asked for, the bag no longer keeps the currencies
	var purse_part: Dictionary = inv.purse().to_save()
	ok(not inv.to_save().has("purse") and int(purse_part["0"]) == inv.gold(), "with a purse keeper the currencies are its own: %s" % str(purse_part))
	var inv7 = InventoryScript.new(s, items, cls, 1)
	var told := [0]
	inv7.currency_changed.connect(func(_c, _n): told[0] += 1)
	inv7.purse().from_save(_through_json(purse_part))
	same_text(inv7.purse().to_save(), purse_part, "the purse read into a new one saves as the same text")
	ok(inv7.gold() == inv.gold() and int(inv7.currencies.get(424242, 0)) == 17 and told[0] >= 2, "and the panel is told of each currency")
	inv7.from_save(_through_json(inv.to_save()))
	ok(inv7.gold() == inv.gold(), "a bag read after the purse leaves the purse as it is")
	made["bag"] = inv
	var inv_b = InventoryScript.new(s, items, cls, 1)
	inv_b.purse()
	again["bag"] = inv_b

	# ---- the shops (vendors.gd) ----
	var v_part: Dictionary = vendors.to_save()
	print("  shops part: %d in the buy-back row, %d shops drawn, clock %.1f s; %d bytes" % [(v_part.buyback as Array).size(), (v_part.stock as Dictionary).size(),
		float(v_part.play_seconds), _text(v_part).length()])
	same_text(vendors.to_save(), v_part, "the shops saved twice give the same text")
	var vendors2 = VendorsScript.new(s, items)
	vendors2.from_save(_through_json(v_part))
	same_text(vendors2.to_save(), v_part, "the shops read into new ones save as the same text, before any shop is opened")
	var shops_same := true
	for va in shop_actors:
		if vendors.category(va) != "vendor":
			continue
		var a: Array = vendors.stock(va, level, cls, 0)
		var b: Array = vendors2.stock(va, level, cls, 0)
		if a.size() != b.size():
			shops_same = false
		for i in mini(a.size(), b.size()):
			if int(a[i].sno) != int(b[i].sno) or int(a[i].seed) != int(b[i].seed):
				shops_same = false
		print("  shop %d: %d goods left, %d after the load" % [va, a.size(), b.size()])
	ok(shops_same and bought > 0, "each shop offers the same goods after the load: what was bought stays bought")
	same_text(vendors2.to_save(), v_part, "and with the shops opened the part is still the same text")
	ok(vendors2.buyback.size() == vendors.buyback.size() and (vendors.buyback.is_empty() or (items.tooltip_text(vendors2.buyback[0].instance) == items.tooltip_text(vendors.buyback[0].instance)
		and int(vendors2.buyback[0].price) == int(vendors.buyback[0].price))), "the buy-back row holds the same thing at the same price")
	ok(is_equal_approx(vendors2.play_seconds, 4321.5) and vendors2.potion_tier == 2 and vendors2.stash_tab == 1, "the clock, the potion's tier and the chest's shown tab come back")
	var vendors3 = VendorsScript.new(s, items)
	vendors3.tick(50.0)
	vendors3.from_save({})
	ok(vendors3.buyback.is_empty() and vendors3.play_seconds == 0.0 and vendors3.potion_tier == 0, "an empty part: an empty buy-back row, fresh shops, the clock at 0")
	vendors3.from_save({"stock": [], "buyback": {}, "new_field": 1})
	vendors3.from_save({"stock": {"x": 1, "12": "no", "13": [5, {"left": 7}]}, "buyback": [3, {"item": {"item": 1}, "price": 4}]})
	ok(vendors3.buyback.is_empty() and vendors3._saved_left.is_empty(), "fields of another kind than expected and a thing the game lacks: passed over")
	made["shops"] = vendors
	again["shops"] = VendorsScript.new(s, items)

	# ---- the account's parts (vendors.gd) ----
	var a_part: Dictionary = vendors.account_to_save()
	print("  account: chest %d tabs, %d things; craftsmen %s; looks %s" % [(a_part.stash.tabs as Array).size(), (a_part.stash.cells as Array).size(), str(a_part.crafters), str(a_part.looks_known)])
	ok((a_part.stash.tabs as Array).size() == 2 and String(a_part.stash.tabs[1].name) == "Zapas" and int(a_part.stash.tabs[1].icon) == 3 and not a_part.stash.tabs[0].has("icon")
		and (a_part.stash.cells as Array).size() == 1 and int(a_part.stash.cells[0].tab) == 1 and int(a_part.stash.cells[0].cell) == 7,
		"the chest: its tabs with name and picture, the taken cell by tab and number")
	ok((a_part.crafters as Dictionary).size() == 1 and a_part.crafters["700001"].recipes == [11, 12] and not (a_part.looks_known.looks as Array).is_empty(),
		"the craftsman's learnt recipes (one who learnt nothing is not written) and the unlocked looks")
	same_text(vendors.account_to_save(), a_part, "the account's parts saved twice give the same text")
	vendors2.account_from_save(_through_json(a_part))
	same_text(vendors2.account_to_save(), a_part, "read into new vendors they save as the same text")
	ok(items.tooltip_text(vendors2.stash_cell(1, 7)) == items.tooltip_text(vendors.stash_cell(1, 7)) and vendors2.stash_tab_name(1) == "Zapas" and vendors2.stash_tab_icon(1) == 3
		and vendors2.crafter_knows(700001, 12) and vendors2.transmog_unlocked(int(a_part.looks_known.looks[0])), "the chest's thing, the tab, the recipes and the looks come back")
	for field in VendorsScript.ACCOUNT_FIELDS:
		same_text(vendors.account_field(field).to_save(), a_part[field], "the keeper of \"%s\" gives that part" % field)
	ok(vendors.account_field("no_such_part") == null, "there is no keeper for a part the vendors do not hold")
	var vendors4 = VendorsScript.new(s, items)
	vendors4.account_field("stash").from_save(_through_json(a_part.stash))
	ok(not vendors4.stash_cell(1, 7).is_empty() and vendors4.crafter_saved.is_empty(), "a keeper takes its own part and leaves the others")
	var odd_a: Dictionary = _through_json(a_part)
	var chest_thing: Dictionary = odd_a.stash.cells[0].item
	odd_a.stash.cells.append({"tab": 9, "cell": 0, "item": chest_thing.duplicate(true)})      # a tab the chest has not
	odd_a.stash.cells.append({"tab": 1, "cell": 7, "item": chest_thing.duplicate(true)})      # a taken cell
	odd_a.stash.cells.append({"tab": 0, "cell": 2, "item": {"item": 1}})                      # a thing the game lacks
	odd_a.stash["new_field"] = 1
	vendors4.account_from_save(odd_a)
	ok(vendors4.stash_count(0) == 2 and vendors4.stash_count(1) == 1 and vendors4.stash_waiting.is_empty(),
		"a thing whose cell is gone or taken goes to the first free cell; a thing the game lacks is left out")
	vendors4.account_from_save({"stash": {"tabs": {}, "cells": 5}, "crafters": {"x": {}, "5": 3}, "looks_known": {"looks": {}}})
	ok(vendors4.stash_count(0) == 0 and vendors4.crafter_saved.is_empty() and vendors4.unlocked_transmogs.is_empty(), "fields of another kind than expected: the starting state")
	vendors4.account_from_save({})
	ok(vendors4.stash_tab_count() >= 1, "an empty account part changes nothing")

	# ---- campaign (prologue.gd) ----
	print("\n== campaign ==")
	var q = JSON.parse_string(s.record_json(QUEST))
	var world := int(q.snoWorldStartLocation.sno) if q.get("snoWorldStartLocation") is Dictionary else -1
	var p1 = Prologue.new()
	ok(p1.to_save().is_empty(), "before the world stands the scene gives nothing")
	p1.quest = QUEST
	p1.plan = {"quest": QUEST, "world": world, "level_area": int(q.snoLevelArea.sno) if q.get("snoLevelArea") is Dictionary else -1, "subzone": 5}
	p1.done_quests = [111, 222]
	p1.played_igcs = [p1.OPENING_IGC]
	p1.world_from = Vector3(-1500.5, 100.25, 20.0)
	p1.world_to = Vector3(-1400.0, 180.0, 25.5)
	var c_part: Dictionary = p1.to_save()
	print("  campaign part: ", c_part)
	ok(int(c_part.world) == world and world > 0, "the campaign part names the world's record (%d)" % world)
	var p2 = Prologue.new()
	p2.from_save(_through_json(c_part))
	ok(p2.quest == QUEST and p2.done_quests == [111, 222] and p2.played_igcs == [p1.OPENING_IGC], "the quest, the quests done and the cutscenes played come back")
	ok(p2.OPENING_IGC in p2.played_igcs, "the opening cutscene is known as played: it is not played again")
	made["campaign"] = p1
	again["campaign"] = Prologue.new()

	# ---- map (hud.gd) ----
	print("\n== map ==")
	var mk_hud := func(rect: Rect2):
		var hd = Hud.new()
		hd.save_world = world
		hd._fog_rect = rect
		hd._fog = Image.create(int(rect.size.x / hd.FOG_M), int(rect.size.y / hd.FOG_M), false, Image.FORMAT_RGBA8)
		hd._fog.fill(hd.CLOSED_COLOR)
		hd._fog_tex = ImageTexture.create_from_image(hd._fog)
		return hd
	var hud1 = mk_hud.call(Rect2(-1536, 96, 192, 192))
	for pt in [Vector2(-1440, 150), Vector2(-1420, 170), Vector2(-1400, 200)]:
		hud1._uncover(pt)
	var open_at := func(hd, pt: Vector2) -> float:
		var c: Vector2 = (pt - hd._fog_rect.position) / hd.FOG_M
		return hd._fog.get_pixel(int(c.x), int(c.y)).a
	var m_part: Dictionary = hud1.to_save()
	print("  map part: world %d, %dx%d, %d bytes" % [world, int(m_part.worlds[str(world)].w), int(m_part.worlds[str(world)].h), JSON.stringify(m_part).length()])
	var hud2 = mk_hud.call(Rect2(-1536, 96, 192, 192))
	hud2.from_save(_through_json(m_part))
	ok(hud2._fog.get_data() == hud1._fog.get_data(), "the same square: the cover comes back pixel for pixel")
	var hud3 = mk_hud.call(Rect2(-1440, 96, 288, 96))   # another part of the same world loaded
	hud3.from_save(_through_json(m_part))
	var agree := true
	for pt in [Vector2(-1420, 170), Vector2(-1400, 150), Vector2(-1430, 120), Vector2(-1350, 150)]:
		if not is_equal_approx(open_at.call(hud3, pt), open_at.call(hud1, pt)):
			agree = false
	ok(agree and open_at.call(hud3, Vector2(-1200, 150)) == 1.0, "another square of the same world: uncovered where the two meet, covered elsewhere")
	var hud4 = mk_hud.call(Rect2(-1536, 96, 192, 192))
	hud4.save_world = world + 1
	hud4.from_save(_through_json(m_part))
	ok(open_at.call(hud4, Vector2(-1440, 150)) == 1.0, "another world: its map stays covered")
	same((hud4.to_save().worlds as Dictionary).keys().size(), 2, "and the save then holds both worlds' covers")
	made["map"] = hud1
	again["map"] = mk_hud.call(Rect2(-1536, 96, 192, 192))

	# ---- objects (ambient.gd) ----
	print("\n== objects ==")
	var mk_amb := func():
		var am = Ambient.new()   # not in the tree: nothing here walks
		am.save_world = world
		am.storage = s
		for e in [[1001, Vector3(1, 2, 0)], [1001, Vector3(9, 2, 0)], [2002, Vector3(4, 4, 0)], [2002, Vector3(6, 6, 1)]]:
			var node := Node3D.new()
			am.add_child(node)
			var pl := AnimationPlayer.new()
			node.add_child(pl)
			var lib := AnimationLibrary.new()
			for nm in ["open", "death"]:
				var an := Animation.new()
				an.length = 1.0
				lib.add_animation(nm, an)
			pl.add_animation_library("", lib)
			am.actors.append({"node": node, "player": pl, "actor": e[0], "home": e[1], "radius": 0.5, "walk": false, "door": e[0] == 1001,
				"life_max": -1.0, "life": -1.0})   # things, not monsters: they break at the first hit
		return am
	var am1 = mk_amb.call()
	am1._open(am1.actors[1])            # the second of two doors of one actor record
	am1.hurt(am1.actors[2], 1.0e9)      # felled
	var o_part: Dictionary = am1.to_save()
	print("  objects part: ", o_part)
	var am2 = mk_amb.call()
	am2.from_save(_through_json(o_part))
	ok(not am2.actors[0].get("opened", false) and am2.actors[1].get("opened", false), "the opened door is open, the other door of the same record is not")
	ok(am2.actors[2].get("dead", false) and not am2.actors[3].get("dead", false) and not (am2.actors[2].node as Node3D).visible,
		"the felled actor is felled and gone, the other of the same record stands")
	same(am2.to_save(), o_part, "and the part saved again is the same")
	made["objects"] = am1
	again["objects"] = mk_amb.call()

	# ---- the whole file: every part through save and load ----
	print("\n== the whole file ==")
	var game_slot: String = SaveGame.create(hero_part)
	SaveGame.load(game_slot)
	# (felled above by the program's clock, before there was a save: here by this save's own, felled.gd now)
	made["objects"].felled = Ambient.Felled.new()
	made["objects"].actors[2]["died_at"] = Ambient.Felled.now()
	for name in made:
		SaveGame.attach(name, made[name], false)
	SaveGame.attach_account("purse", inv.purse(), false)
	for field in VendorsScript.ACCOUNT_FIELDS:
		SaveGame.attach_account(field, vendors.account_field(field), false)
	ok(SaveGame.save("", "check"), "the game saved with %d parts and the account's %d" % [made.size(), 1 + VendorsScript.ACCOUNT_FIELDS.size()])
	var want := {}
	for name in made:
		want[name] = made[name].to_save()
	var want_account: Dictionary = vendors.account_to_save()
	want_account["purse"] = inv.purse().to_save()
	var size := FileAccess.get_file_as_bytes(SaveGame.path_of(game_slot)).size()
	SaveGame.close()
	SaveGame._acct = {}
	var body: Dictionary = SaveGame.load(game_slot)
	ok(not body.is_empty(), "and loaded again (%d bytes; parts: %s; the account's: %s)" % [size, ", ".join((body.parts as Dictionary).keys()), ", ".join((SaveGame.account().parts as Dictionary).keys())])
	var first_file: Dictionary = body.duplicate(true)
	var first_account: Dictionary = (SaveGame.account().parts as Dictionary).duplicate(true)
	same(_without(SaveGame.part("hero"), ["created", "played", "mods"]), hero_part, "hero: the part in the file is the one written")
	var took_campaign: bool = SaveGame.attach("campaign", again["campaign"])   # first, as in play: the world is built from it
	for name in again:
		var took: bool = took_campaign if name == "campaign" else SaveGame.attach(name, again[name])
		if name == "body":
			var place: Dictionary = again["campaign"]._saved_place({"quest": QUEST, "world": world})
			ok(took and not place.is_empty() and (place.at as Vector3).is_equal_approx(h1.position) and again[name].level == h1.level and is_equal_approx(again[name].saved_life, h1.life),
				"body: level %d, life %.1f, and the world is built round the saved place %s" % [again[name].level, again[name].saved_life, place.get("at", "?")])
			ok((place.from as Vector3).is_equal_approx(p1.world_from) and (place.to as Vector3).is_equal_approx(p1.world_to), "body: the same part of the world is loaded again")
			continue
		if name == "campaign":
			ok(took and again[name].quest == QUEST and again[name].done_quests == [111, 222], "campaign: the quest and the quests done")
			continue
		ok(took, "%s: the saved part is handed over" % name)
		if name in ["bag", "shops"]:
			same_text(again[name].to_save(), want[name], "%s: the new object saves the same text" % name)
		else:
			same(again[name].to_save(), want[name], "%s: the new object saves the same part" % name)
	ok(SaveGame.attach_account("purse", inv_b.purse()), "purse: the account's part is handed over")
	same_text(inv_b.purse().to_save(), want_account.purse, "purse: the new bag's purse saves the same text")
	var vendors_b = again["shops"]
	for field in VendorsScript.ACCOUNT_FIELDS:
		var took_a: bool = SaveGame.attach_account(field, vendors_b.account_field(field))
		ok(took_a or (want_account[field] as Dictionary).is_empty(), "%s: the account's part is handed over" % field)
		same_text(vendors_b.account_field(field).to_save(), want_account[field], "%s: the new vendors save the same text" % field)
	var l: Array = SaveGame.list()
	ok(l.size() == 1 and int(l[0].level) == 6 and int(l[0].quest) == QUEST and int(l[0].world) == world and bool(l[0].started),
		"list: level %d, quest %d in world %d" % [int(l[0].level), int(l[0].quest), int(l[0].world)])
	# record ids only: no node path and no record name in the file
	var text := FileAccess.get_file_as_string(SaveGame.path_of(game_slot)) + FileAccess.get_file_as_string(SaveGame.path_of("account"))
	var named := false
	for word in ["NPC_", "Frac_", "res://", "/root/", String(sample.get("name", "")), "barbarian", "Barbarian"]:
		if word != "" and text.contains(word):
			named = true
			print("  the files hold \"%s\"" % word)
	ok(not named, "the files name records by id only: no record name, no node path")
	# save -> load -> save: each part's text in the two files is the same
	ok(SaveGame.save("", "check again"), "saved again from the new objects")
	var second_file: Dictionary = SaveGame.read(game_slot)
	for name in ["bag", "shops"]:
		same_text(second_file.parts.get(name), first_file.parts.get(name), "%s: the same text in the file after save, load, save" % name)
	SaveGame._acct = {}
	for name in ["purse", "stash", "crafters", "looks_known"]:
		same_text(SaveGame.account().parts.get(name), first_account.get(name), "%s: the same text in the account's file after save, load, save" % name)
	ok(int(second_file.saves) == int(first_file.saves) + 1 and int(SaveGame.account().parts.hero_counts[game_slot]) == int(second_file.saves),
		"the hero's file counts its saves and the account holds the same count")
	# where the hero fell: kept in the place part by save_game.gd itself
	SaveGame.note_death(world, Vector3(1, 2, 3))
	ok(SaveGame.save(game_slot, "check") and int(SaveGame.read(game_slot).parts.place.death.world) == world
		and is_equal_approx(float(SaveGame.read(game_slot).parts.place.death.y), 2.0), "place: where the hero fell is kept")
	ok(SaveGame.save(game_slot, "check") and SaveGame.read(game_slot).parts.place.has("death") and SaveGame.read(game_slot).parts.hero.has("played"),
		"and stays through the next save, as the time played does")
	ok(not SaveGame.slots().has("account") and FileAccess.file_exists(SaveGame.dir.path_join("account.save")), "account: its file is account.save and no character")
	# a save cut between the hero's file and the account's: the hero's file is one save ahead of
	# what the account holds for it, and the save before it is the one played
	ok(SaveGame.save(game_slot, "pair"), "cut save: a whole save first")
	var whole: int = int(SaveGame.state.saves)
	ok(int(SaveGame.account().parts.hero_counts[game_slot]) == whole, "cut save: the account holds the hero file's count")
	var cut: Dictionary = SaveGame.state.duplicate(true)
	cut["saves"] = whole + 1
	cut.parts["cut_mark"] = {"x": 1}
	ok(SaveGame._write(game_slot, cut), "cut save: the hero's file alone is written")
	SaveGame.close()
	SaveGame._acct = {}
	var mended: Dictionary = SaveGame.load(game_slot)
	ok(not mended.is_empty() and not mended.parts.has("cut_mark"), "cut save: the save before the cut one is played")
	ok(int(SaveGame.account().parts.hero_counts[game_slot]) == int(SaveGame.state.saves) and int(SaveGame.state.saves) == whole + 1,
		"cut save: the pair is written again at once")
	SaveGame.close()
	SaveGame._acct = {}
	ok(not SaveGame.load(game_slot).parts.has("cut_mark") and int(SaveGame.state.saves) == whole + 1, "cut save: read again it is whole")
	same_text(SaveGame.part("bag"), first_file.parts.get("bag"), "cut save: the bag is the one of the whole save")
	SaveGame.close()
	for o in [h1, h2, h3, hc, hc2, p1, p2, hud1, hud2, hud3, hud4, am1, am2]:
		if is_instance_valid(o):
			o.free()
	for name in again:
		if is_instance_valid(again[name]) and again[name] is Node:
			again[name].free()


# How many of a bag part's taken cells are not on `tab`.
func _cells_off_tab(part: Dictionary, tab: int) -> int:
	var n := 0
	for e in part.cells:
		if int(e.tab) != tab:
			n += 1
	return n
