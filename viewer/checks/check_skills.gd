extends SceneTree
## Headless check of skills.gd (the tree's functions and the bar):
##   godot --headless --path . --script res://viewer/checks/check_skills.gd -- <game dir> <definitions> [class sno ...]
## For each class: the tree is read; a hero of level 1 buys nothing; with points he buys an
## unlock node joined to an open hub, puts its power on the bar, cannot buy past the ranks or
## the points, gives ranks back. The save part (to_save / from_save): written, read back through
## JSON and written again it is the same text; a node the tree does not have is dropped.
const Skills := preload("res://viewer/skills.gd")
const CLASSES := 74   # the group of PlayerClassDefinition

var _fails := 0


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var s := SwStorage.new()
	if a.size() < 2 or not s.open(a[0]) or not s.load_definitions(a[1]):
		print("check: FAIL storage")
		quit(1)
		return
	var classes: Array = []
	for i in range(2, a.size()):
		classes.append(int(a[i]))
	if classes.is_empty():
		for e in s.toc_entries(CLASSES):
			classes.append(int(e.id))
	for c in classes:
		var rec = JSON.parse_string(s.record_json(int(c)))
		var kit_ref = rec.get("snoSkillKit") if rec is Dictionary else null
		if not (kit_ref is Dictionary):
			continue
		var tree := Skills.read_tree(s, int(kit_ref.get("sno", -1)))
		var name := String(s.sno_info(int(c)).get("name", str(c)))
		var sk = Skills.new()
		sk.set_tree(tree)
		var unlocks := 0
		var hubs := 0
		for e in sk.nodes:
			if (e.reward as Dictionary).is_empty():
				hubs += 1
			elif int(e.reward.type) == 0:
				unlocks += 1
		_say(sk.ready() and unlocks > 0 and hubs > 0, "%s: tree of kit %d, %d nodes (%d hubs, %d unlocks)" % [name, sk.kit, sk.nodes.size(), hubs, unlocks])
		if not sk.ready():
			continue
		# level 1: no point
		var first := 0
		for e in sk.nodes:
			if int((e.reward as Dictionary).get("type", -1)) == 0 and first == 0:
				sk.level = 60
				if sk.can_buy(int(e.id)) == "":
					first = int(e.id)
				sk.level = 1
		_say(first != 0, "%s: an unlock node can be bought by a hero of level 60 (node %d %s)" % [name, first, sk.node(first).get("reward", {}).get("name", "?")])
		if first == 0:
			continue
		_say(sk.points_total() == 0 and sk.can_buy(first) in ["level", "points"], "%s: at level 1 no point, buying says \"%s\"" % [name, sk.can_buy(first)])
		sk.level = 60
		var pts: int = sk.points_total()
		var bought := 0
		while sk.buy(first):
			bought += 1
		var most: int = sk.max_rank(first)
		_say(bought == mini(pts, most) and sk.rank_of(first) == bought and sk.points_left() == pts - bought,
			"%s: level %d has %d points; node %d took %d ranks of %d, then \"%s\"" % [name, sk.level, pts, first, bought, most, sk.can_buy(first)])
		var power: int = int(sk.node(first).reward.power)
		_say(sk.power_rank(power) == bought and sk.learned_powers().has(power), "%s: power %d learned at rank %d" % [name, power, sk.power_rank(power)])
		_say(sk.assign(power, 1) and sk.skill_at(1) == power and sk.assign(power, 0) and sk.bar()[0] == power and sk.skill_at(1) == 0 and not sk.assign(power, 99),
			"%s: the power goes on the bar, moves between slots, not past the bar: %s" % [name, sk.bar()])
		# a power of the tree not learned stays off the bar
		var other := 0
		for e in sk.nodes:
			if int((e.reward as Dictionary).get("type", -1)) == 0 and int(e.reward.power) != power and not sk.granted_powers.has(int(e.reward.power)):
				other = int(e.reward.power)
				break
		_say(other == 0 or sk.can_assign(other, 2) == "learned", "%s: an unlearned power (%d) is refused the bar" % [name, other])
		# a new hero's first bar: forced, and the kit's granted powers without a point
		var given: Array = sk.granted_powers
		_say(other == 0 or (sk.assign(other, 3, true) and sk.skill_at(3) == other and sk.clear_slot(3)), "%s: the scene's first bar may hold an unlearned power (forced)" % name)
		_say(given.is_empty() or sk.can_assign(int(given[0]), 2) == "", "%s: the kit's granted powers %s go on the bar without a point" % [name, given])
		# the save part (opisy/zapis_gry.md 2.4): written, read through JSON, written again
		_say(Skills.new().to_save().is_empty(), "%s: no tree read and nothing held: no part (the file keeps its own)" % name)
		sk.sets = [{"name": "one", "tree": [{"node": first, "rank": 1}], "bar": [{"slot": 0, "power": power}]}]
		var text := JSON.stringify(sk.to_save())
		var sk2 = Skills.new()
		sk2.set_tree(tree)
		sk2.level = 60
		var told := [0]
		sk2.changed.connect(func(): told[0] += 1)
		sk2.from_save(JSON.parse_string(text))
		_say(JSON.stringify(sk2.to_save()) == text, "%s: saved, read and saved again the part is the same: %s" % [name, text])
		_say(sk2.rank_of(first) == bought and sk2.bar()[0] == power and sk2.last_bought == first and sk2.points_spent() == bought
			and told[0] == 1 and typeof(sk2.ranks.keys()[0]) == TYPE_INT and typeof(sk2.slots.keys()[0]) == TYPE_INT,
			"%s: the read part gives the ranks, the bar and the last node bought, as whole numbers, and says `changed`" % name)
		var ghost := 1
		while not sk.node(ghost).is_empty():
			ghost += 1
		var odd: Dictionary = JSON.parse_string(text)
		odd.tree.append({"node": ghost, "rank": 1})
		odd["last_bought"] = ghost
		sk2.from_save(odd)
		_say(not sk2.ranks.has(ghost) and sk2.last_bought == 0 and sk2.rank_of(first) == bought, "%s: a saved node the tree does not have (%d) is dropped" % [name, ghost])
		# one change of the tree as an operation: all of it or nothing
		sk2.from_save(JSON.parse_string(text))
		_say(not sk2.apply({"node": first, "change": most + 1, "swap": 0}) and JSON.stringify(sk2.to_save()) == text,
			"%s: an operation that cannot be done whole changes nothing" % name)
		_say(sk2.apply({"node": first, "change": -1}) and sk2.rank_of(first) == bought - 1 and sk2.apply({"node": first, "change": 1}) and sk2.rank_of(first) == bought,
			"%s: an operation takes a rank back and buys it again" % name)
		sk2.from_save({})
		_say(sk2.points_spent() == 0 and sk2.bar().max() == 0 and sk2.sets.is_empty() and sk2.last_bought == 0, "%s: an empty part is a new hero's" % name)
		# giving back
		var gave := 0
		while sk.refund(first):
			gave += 1
		_say(gave == bought and sk.points_spent() == 0 and sk.bar()[0] == 0 and sk.can_refund(first) == "none",
			"%s: %d ranks given back, the bar emptied of the power" % [name, gave])
	print("check: all passed" if _fails == 0 else "check: %d FAILED" % _fails)
	quit(0 if _fails == 0 else 1)
