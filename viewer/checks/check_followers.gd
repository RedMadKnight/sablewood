# Those who go with the hero, a quest's doors and what the foes hold, read from the game's records (docs/11 QD4j, QD4k;
# docs/10 "Things in their hands").
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_followers.gd -- <game dir> <definitions.json>
extends SceneTree


var ok := 0
var fail := 0


func _is(what: String, got, want) -> void:
	if got == want:
		ok += 1
	else:
		fail += 1
		print("FAIL %s: %s, not %s" % [what, got, want])


func _initialize() -> void:
	await process_frame      # (the autoloads are named from then on)
	var Combat = load("res://viewer/combat.gd")
	var Followers = load("res://viewer/followers.gd")
	var args := OS.get_cmdline_user_args()
	var s := SwStorage.new()
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("usage: -- <game dir> <definitions.json>")
		quit(2)
		return
	var c = Combat.new(s)
	const LORATH := 447593
	const HAND := 3636304447      # hp_rightweapon
	# Lorath goes to Elias (574680): out in 313, at no place told
	var quest = JSON.parse_string(s.record_json(574680))
	_is("the quest is read", quest is Dictionary, true)
	_is("Lorath is out in phase 313", Followers.of_phase(quest, 313).has(LORATH), true)
	_is("nobody is out in no phase", Followers.of_phase(quest, -5), {})
	_is("one person", Followers.person("NPC_QST_Lorath_Follower"), "NPC_QST_Lorath")
	_is("no follower's name", Followers.person("NPC_QST_Lorath_NonCombat"), "")
	var g: Dictionary = c.gaits(LORATH)
	_is("his paces", "%.1f %.1f %.1f" % [g.get("walk", 0.0), g.get("run", 0.0), g.get("sprint", 0.0)], "1.2 4.5 7.0")
	_is("he is no foe", c.monster(LORATH).is_empty(), true)
	_is("as an ally he has blows", (c.monster(LORATH, true).get("attacks", []) as Array).size() >= 2, true)
	_is("and is still no foe", c.monster(LORATH).is_empty(), true)
	var his: Array = c.carried(LORATH)
	_is("his polearm in his hand", his.size() == 1 and int(his[0].hardpoint) == HAND, true)
	# what foes hold: a crossbow, a sword; the fire skeleton's in a look of its own
	for e in [[187942, 1208165], [187941, 1207111]]:
		var held: Array = c.carried(e[0])
		_is("%d holds %d" % e, held.any(func(h): return int(h.app) == e[1] and int(h.hardpoint) == HAND and int(h.look) == 0), true)
	_is("a fire archer's crossbow has the fire's look", s.toc_entries(1).filter(func(t): return String(t.name) == "skeleton_ranged_fire").all(func(t):
		return c.carried(int(t.id)).any(func(h): return int(h.look) == c.look_index(1208165, 3783782))), true)
	# a shield some clips leave on the ground goes to the hand; a sword has no need of it
	var shield := -1
	for t in s.toc_entries(1):
		if String(t.name) == "skeleton_melee_shield_lightning":
			shield = int(t.id)
	var ai: Dictionary = s.actor_animations(shield)
	var info: Dictionary = s.model_info(int(ai.appearance))
	var clips := []
	for k in ["AnimKey_Neutral", "AnimKey_Run", String(c.monster(shield).attack.name)]:
		if ai.animations.has(k):
			clips.append(s.animation_clip(int(ai.animations[k]), int(ai.appearance)))
	for h in c.carried(shield):
		for p in info.hardpoints:
			if int(p.hash) == int(h.hardpoint):
				_is("%s is kept to the hand" % p.name, not load("res://viewer/held.gd").to_hand(info, p, clips).is_empty(), int(h.hardpoint) != HAND)
				break
	# one who goes first on a way that winds: first away from the place (at x 100), then round to it
	var F = load("res://viewer/followers.gd")
	var goes := {}
	for i in 21:
		F.ahead(goes, Vector3(-i, 0, 0), Vector3.ZERO, Vector3(100, 0, 0))
	_is("20 m on along his way he is ahead", F.ahead(goes, Vector3(-20, 0, 0), Vector3.ZERO, Vector3(100, 0, 0)) > 15.0, true)
	_is("the hero comes up to him", F.ahead(goes, Vector3(-20, 0, 0), Vector3(-14, 0, 0), Vector3(100, 0, 0)) < 8.0, true)
	_is("off his way the place decides", F.ahead(goes, Vector3(-20, 0, 0), Vector3(0, 30, 0), Vector3(100, 0, 0)) < 0.0, true)
	print("followers: ok %d, fail %d" % [ok, fail])
	quit(1 if fail > 0 else 0)
