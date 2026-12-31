# A person who is a foe for a while (combat.gd turn_foe), and a foe's life by his rank.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_turned.gd -- <game dir> <definitions.json>
extends SceneTree

const IOSEF := 973772
const KNIGHT := 542480

var _bad := 0


func ok(cond: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	_bad += 0 if cond else 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame      # (the scripts loaded below name the autoload Game, which stands only now)
	var args := OS.get_cmdline_user_args()
	var s := SwStorage.new()
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("usage: -- <game dir> <definitions.json>")
		quit(2)
		return
	var c = load("res://viewer/combat.gd").new(s)
	ok(c.monster(IOSEF).is_empty() and c.stats.actor_life(IOSEF, 40) == 0.0, "a person: no foe, no harm comes to him")
	c.turn_foe(IOSEF)
	var m: Dictionary = c.monster(IOSEF)
	ok(not m.is_empty() and not (m.get("attacks", []) as Array).is_empty(), "turned on the hero he has blows of his own: %s" % str(m.get("attacks", []).map(func(a): return a.name)))
	ok(c.stats.actor_life(IOSEF, 40) > 0.0, "and a life to lose: %.0f" % c.stats.actor_life(IOSEF, 40))
	c.turn_foe(IOSEF, false)
	ok(c.monster(IOSEF).is_empty() and c.stats.actor_life(IOSEF, 40) == 0.0, "the phase over he is a person again")
	var plain: float = c.stats.actor_life(KNIGHT, 40)
	var by := func(rank: int, level: int) -> float: return snappedf(c.stats.actor_life(KNIGHT, level, rank) / c.stats.actor_life(KNIGHT, level), 0.01)
	ok(plain > 0.0 and by.call(5, 40) == 14.0 and by.call(1, 1) == 5.0 and by.call(6, 40) == 6.7 and by.call(3, 40) == 1.0,
		"a foe's life by his rank, from the game's table: %s" % [[1, 2, 3, 4, 5, 6, 7].map(func(k): return by.call(k, 40))])
	print("turned: %d failed" % _bad)
	quit(1 if _bad > 0 else 0)
