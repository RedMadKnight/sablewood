extends SceneTree
## Check of quest_chains.gd on made-up records: where a quest starts, which one follows.
##   godot --headless --path . --script res://viewer/checks/check_chains.gd
const Chains = preload("res://viewer/quest_chains.gd")


func _init() -> void:
	var bad := 0
	var same := func(what: String, got, want) -> int:
		if got == want:
			return 0
		print("FAILED %s: %s, not %s" % [what, got, want])
		return 1
	bad += same.call("the marked phase", Chains.start_phase({"arQuestPhases": [{"dwUID": 29, "dwFlags": 0}, {"dwUID": 47, "dwFlags": 4}, {"dwUID": 0, "dwFlags": 2}]}), 0)
	bad += same.call("none marked: the first", Chains.start_phase({"arQuestPhases": [{"dwUID": 7}, {"dwUID": 3}]}), 7)
	bad += same.call("no phases", Chains.start_phase({}), -1)
	# 1 leads to 2 and 5; 9 waits for both 3 (after 2) and 5; 4 is a stronghold's
	var c := {1: {"type": 1, "steps": [10, 11], "after": []}, 2: {"type": 1, "steps": [20], "after": [1]}, 3: {"type": 1, "steps": [30], "after": [2]},
		4: {"type": 2, "steps": [40], "after": []}, 5: {"type": 1, "steps": [50], "after": [1]}, 9: {"type": 1, "steps": [90], "after": [3, 5]}, 6: {"type": 1, "steps": [], "after": []}}
	var went := []
	var q := 10
	while q > 0 and went.size() < 20:
		went.append(q)
		q = Chains.next(c, went, q)
	bad += same.call("the order", went, [10, 11, 20, 30, 50, 90])
	bad += same.call("a quest of no chain leads to the first open one", Chains.next(c, [777], 777), 10)
	print("chains: %s" % ("ok" if bad == 0 else "%d FAILED" % bad))
	quit(bad)
