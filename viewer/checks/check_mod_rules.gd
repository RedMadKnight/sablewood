extends SceneTree
# The rules a mod gives (mods.gd rules, rules.gd) and how a saved game's mods are told apart.
#   --headless --path . --script res://viewer/checks/check_mod_rules.gd -- --mods=check_a,check_b
# Makes the two mods in user://mods and takes them away again.

const A := "user://mods/check_a"
const B := "user://mods/check_b"
var failed := 0


func ok(c: bool, what: String) -> void:
	print(("  ok    " if c else "  FAIL  ") + what)
	failed += 0 if c else 1


func _put(dir: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(dir.path_join("rules.json"), FileAccess.WRITE)
	f.store_string(text)


func _init() -> void:
	if DirAccess.dir_exists_absolute(A) or DirAccess.dir_exists_absolute(B):
		print("check_mod_rules: %s or %s is there already, nothing done" % [A, B])
		quit(2)
		return
	_put(A, '{"fight.kills_for_level": 3, "fight.level_cap": 50, "no.such_rule": 1}')
	_put(B, '{"fight.level_cap": 40, "paragon.level_cap": "many"}')
	var Rules = load("res://viewer/rules.gd")
	var Mods = load("res://viewer/mods.gd")
	ok(Mods.on() == ["check_a", "check_b"], "both are on: %s" % str(Mods.on()))
	var own = JSON.parse_string(FileAccess.get_file_as_string(Rules.USER)) if FileAccess.file_exists(Rules.USER) else {}
	if own.has("fight.kills_for_level") or own.has("fight.level_cap") or own.has("paragon.level_cap"):
		print("  the user's own values stand before a mod's: the values are not checked")
	else:
		ok(Rules.whole("fight.kills_for_level", 10) == 3, "a mod's value is read")
		ok(Rules.whole("fight.level_cap", 70) == 40, "of two mods the last one's")
		ok(Rules.whole("paragon.level_cap", 1) == 300, "a value of another kind is refused")
		for r in Rules.all():
			if r.name == "fight.level_cap":
				ok(String(r.text).begins_with("[mod: check_b]") and not r.own, "the rules' screen says whose it is")
	ok(Mods.differ(["check_a", "check_b"]) == "", "the same mods: nothing to tell")
	for was in [["check_a"], ["check_a", "check_b", "gone"], ["check_b", "check_a"], []]:
		ok(Mods.differ(was) != "", "%s: %s" % [str(was), Mods.differ(was)])
	for d in [A, B]:
		DirAccess.remove_absolute(d.path_join("rules.json"))
		DirAccess.remove_absolute(d)
	print("check_mod_rules: %d failed" % failed)
	quit(1 if failed else 0)
