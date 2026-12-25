# A check of the wardrobe's save parts (viewer/wardrobe.gd): the hero's part "looks" (to_save /
# from_save) and the account's part "looks_known" (account_part(), look_unlocked, companion_owned).
# No game files are read.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_wardrobe_save.gd
#
# Each part is written, read back through JSON and written again: the text must be the same.
# A script error would leave it hanging: run it under `timeout`.
extends SceneTree

var bad := 0


func ok(c: bool, what: String) -> void:
	if not c:
		bad += 1
	print("  %s %s" % ["ok  " if c else "FAIL", what])


func _initialize() -> void:
	# loaded here, not preloaded: the script names the autoload Game, which stands only now
	var W = load("res://viewer/wardrobe.gd")
	if W == null:
		print("wardrobe save: DIFFERENT (the script does not load)")
		quit(1)
		return
	# nothing chosen
	var a = W.new()
	var fresh := JSON.stringify(a.to_save())
	a.from_save(JSON.parse_string(fresh))
	ok(JSON.stringify(a.to_save()) == fresh, "nothing chosen: saved, read and saved again the part is the same: " + fresh)
	# every choice of the screen
	a.picked = {"helm": 4, "chest": 0, "gloves": -1, "legs": 7, "boots": 2, "main": 1037975, "off": 0, "back": 555001,
		"effect1": 31, "effect2": 0, "pet": 9001, "mount": 8001, "mount_armour": 8002, "mount_trophy": 8003}
	a._items = {"helm": 700004, "legs": 700007, "boots": 700002, "main": 1037975, "back": 555001, "pet": 600001,
		"mount": 623168, "mount_armour": 623200, "mount_trophy": 623300}
	a.dye = 4242
	a.helm_shown = false
	a.title = 77
	ok(a.name_companion(600001, "  Burek  ") and a.pet_names.get(600001) == "Burek" and not a.name_companion(600001, "Burek"),
		"a pet is named (the name trimmed); the same name again changes nothing")
	var limit: int = W.Rules.whole("wardrobe.companion_name_limit", 12)
	ok(a.name_companion(600002, "x".repeat(limit + 5)) and String(a.pet_names[600002]).length() == limit, "a name is cut at the rule's %d letters" % limit)
	var text := JSON.stringify(a.to_save())
	var b = W.new()
	b.from_save(JSON.parse_string(text))
	ok(JSON.stringify(b.to_save()) == text, "every choice: saved, read and saved again the part is the same: " + text)
	ok(b.picked.helm == 4 and b.picked.gloves == -1 and b.picked.main == 1037975 and b.picked.pet == 9001 and b.picked.mount == 8001
		and b.picked.mount_armour == 8002 and b.picked.mount_trophy == 8003 and b.picked.effect1 == 31 and b.dye == 4242
		and not b.helm_shown and b.title == 77 and b.pet_names.get(600001) == "Burek",
		"the read part gives the choices back: armour, held things, effects, pet, mount with its parts, dye, title, names")
	ok(typeof(b.picked.helm) == TYPE_INT and typeof(b.dye) == TYPE_INT and typeof(b.pet_names.keys()[0]) == TYPE_INT and typeof(b._items.helm) == TYPE_INT,
		"the file's numbers are whole again (the pets' records in the names too)")
	# the lists read after the save: a choice is found by its item; an item the game lost is none
	b.choices = {"helm": [{"id": -1, "item": 0, "name": ""}, {"id": 9, "item": 700004, "name": ""}],
		"legs": [{"id": 0, "item": 0, "name": ""}, {"id": 7, "item": 700007, "name": ""}],
		"boots": [{"id": 0, "item": 0, "name": ""}, {"id": 2, "item": 123, "name": ""}],
		"gloves": [{"id": 0, "item": 0, "name": ""}, {"id": -1, "item": 0, "name": ""}]}
	b._settle()
	ok(b.picked.helm == 9, "a saved look whose list numbers it otherwise now is found by its item (helm: %d)" % int(b.picked.helm))
	ok(b.picked.legs == 7 and b.picked.gloves == -1, "a look that stands as saved stays; a choice without an item stays by its id")
	ok(b.picked.boots == 0, "a look whose item the lists no longer have goes back to none")
	# an empty part: a new hero's
	b.choices = {}
	b.from_save({})
	ok(JSON.stringify(b.to_save()) == fresh, "an empty part is a new hero's (nothing chosen)")
	a.free()
	b.free()

	# the account's part
	var known = W.account_part()
	known.from_save({})
	ok(known.to_save().is_empty() and not W.look_unlocked(1037975) and not W.companion_owned(600001) and not W.mount_owned(623168),
		"a new account: no look unlocked, no pet, no mount; nothing to write")
	ok(W.unlock_look(1037975) and not W.unlock_look(1037975) and W.unlock_look(5) and W.own_companion(600001) and W.own_mount(623168) and not W.unlock_look(0),
		"a look, a pet and a mount are the account's once")
	var ktext := JSON.stringify(known.to_save())
	known.from_save({})
	known.from_save(JSON.parse_string(ktext))
	ok(JSON.stringify(known.to_save()) == ktext, "the account's part: saved, read and saved again the same: " + ktext)
	ok(W.look_unlocked(1037975) and W.look_unlocked(5) and not W.look_unlocked(6) and W.companion_owned(600001) and not W.companion_owned(5)
		and W.mount_owned(623168) and typeof(known.held.looks[0]) == TYPE_INT, "the read part says what the account has, in whole numbers")
	known.from_save({})
	print("wardrobe save: ", "OK" if bad == 0 else "DIFFERENT")
	quit(1 if bad > 0 else 0)
