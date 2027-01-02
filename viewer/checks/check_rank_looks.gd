# Champions and elites are bigger and stand in their aura, and a monster gives up where the globals' record says:
#   Godot --headless --path <repo> --script res://viewer/checks/check_rank_looks.gd -- <game folder> <definitions.json>
extends SceneTree

var _bad := 0


func _say(good: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if good else "FAIL", what])
	if not good:
		_bad += 1


class Amb extends Node3D:
	var actors := []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var st = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not st.open(args[0]) or not st.load_definitions(args[1]):
		print("check: FAIL no storage")
		quit(1)
		return
	root.get_node("Game").storage = st
	var c = load("res://viewer/combat.gd").new(st)
	var amb := Amb.new()
	root.add_child(amb)
	c.ambient = amb
	var r: Dictionary = c.stats.retreat
	_say(is_equal_approx(r.radius, 75.0) and is_equal_approx(r.dungeon, 90.0) and is_equal_approx(r.speed, 7.0) and is_equal_approx(r.teleport, 8.0), "how it gives up: %s" % [r])
	_say(is_equal_approx(c._leash(), 75.0), "out of a dungeon it follows for %.0f m" % c._leash())
	var sizes := {6: 1.1, 1: 1.2, 2: 1.2, 5: 1.25, 7: 1.0}
	for rank in range(8):
		var node := Node3D.new()
		amb.add_child(node)
		var a := {"node": node, "actor": -1, "rank": rank, "scale": Vector3.ONE, "radius": 0.5}
		c._look_of_rank(a)
		var by := float(sizes.get(rank, 1.0))
		_say(is_equal_approx(node.scale.x, by) and is_equal_approx(a.radius, 0.5 * by) and is_equal_approx(a.scale.x, by), "rank %d stands %.2f times its kind's size" % [rank, node.scale.x])
		_say(a.has("shows") == sizes.has(rank), "rank %d: %s" % [rank, a.get("shows", {}).keys()])
	var StateLooks = load("res://viewer/state_looks.gd")
	for rank in [6, 1, 7]:
		var got: Dictionary = StateLooks._read(st, null, "fx%d" % int(c.stats.rank_looks[rank].group), 116344, false, 64)
		# (every event of these groups is muted in the game's files as they are now: then nothing is to be drawn)
		var loud := 0
		var all := 0
		for f in (JSON.parse_string(st.record_json(int(c.stats.rank_looks[rank].group))) as Dictionary).get("ptEffects", []):
			for ev in f.tMsgTriggeredEvents.get("ptTriggerEvent", []):
				all += 1
				loud += 1 if int(ev.tConditions.get("bMute", 0)) == 0 else 0
		_say(all > 0 and (got.items as Array).is_empty() == (loud == 0), "the aura of rank %d: %d parts drawn, %d of %d events not muted" % [rank, got.items.size(), loud, all])
	# what the numbers mean: the conditions named for them
	var Ranks = load("res://viewer/ranks.gd")
	var told := {"Monster_is_Normal": Ranks.PLAIN, "Monster_is_Elite": Ranks.ELITE, "Monster_is_Unique_Elite": Ranks.UNIQUE, "Monster_is_Super_Elite": Ranks.SUPER_ELITE,
		"Monster_is_Champion": Ranks.CHAMPION, "Monster_is_Minion": Ranks.MINION, "ActorIsBoss": Ranks.BOSS}
	for e in st.toc_entries(51):
		if told.has(String(e.name)):
			var of := []
			Ranks._ranks_in(JSON.parse_string(st.record_json(int(e.id))), of)
			_say(of == [told[String(e.name)]], "%s: rank %s" % [e.name, of])
			told.erase(String(e.name))
	_say(told.is_empty(), "each of the names is a record's")
	_say(range(8).filter(func(r): return Ranks.is_elite(r)) == [1, 2, 5, 6] and not Ranks._elites.is_empty(), "the elites are %s" % [Ranks._elites])
	# and how much they live: LevelScaling's row of the level, times the difficulty's
	var rows: Array = (JSON.parse_string(st.record_json(206158)) as Dictionary).ptData[0].tEntries
	var row: Dictionary = rows.filter(func(r): return int(r.nLevel) == 70)[0]
	var plain: float = c.stats.actor_life(197194, 70)
	_say(plain > 0.0 and range(1, 8).all(func(r): return r == Ranks.BOSS or is_equal_approx(c.stats.actor_life(197194, 70, r), plain * float(row.flMonsterRarityHPScalar[r]))),
		"a drowned_melee of level 70 has %.0f, by rank %s times" % [plain, range(1, 8).map(func(r): return snappedf(c.stats.actor_life(197194, 70, r) / plain, 0.1))])
	var R = load("res://viewer/rules.gd")
	R.for_now("fight.difficulty_tier", 5)
	_say(is_equal_approx(c.stats.actor_life(197194, 70), plain * 5.0) and is_equal_approx(c.stats.blow_share(197194), 2.0), "the fifth difficulty: 5 times the life, twice the blow")
	R.for_now("fight.difficulty_tier", 1)
	print("check: all well" if _bad == 0 else "check: failed")
	quit(0 if _bad == 0 else 1)
