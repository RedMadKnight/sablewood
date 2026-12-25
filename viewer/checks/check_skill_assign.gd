extends SceneTree
## Headless check of ui_skill_assign.gd:
##   godot --headless --path . --script res://viewer/checks/check_skill_assign.gd -- <game dir> <definitions> [class sno ...]
## For each class: the skill kit's hubs give the window's rows (six at most, six skills at most
## in one), and together they hold the kit's arActiveSkillEntries. For the last class the window
## is built from the record, filled, and a skill picked in it is put on the bar.
var Skills = null
var UiSkillAssign = null

var _fails := 0


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


# The windows name Game, which stands only after _initialize: the scripts are loaded in _run.
func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Skills = load("res://viewer/skills.gd")
	UiSkillAssign = load("res://viewer/ui_skill_assign.gd")
	var a := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if a.size() < 2 or s == null or not s.open(a[0]) or not s.load_definitions(a[1]):
		print("check: FAIL storage")
		quit(1)
		return
	var classes: Array = []
	for i in range(2, a.size()):
		classes.append(int(a[i]))
	if classes.is_empty():
		for e in s.toc_entries(74):
			classes.append(int(e.id))
	var last = null
	var windows: Array = []      # the first class, the last, and those with skills at no hub
	for c in classes:
		var rec = JSON.parse_string(s.record_json(int(c)))
		var ref = rec.get("snoSkillKit") if rec is Dictionary else null
		if not (ref is Dictionary):
			continue
		var name := String(s.sno_info(int(c)).get("name", str(c)))
		var tree = Skills.read_tree(s, int(ref.get("sno", -1)))
		if tree.is_empty():
			print("check: %s: no tree" % name)
			continue
		var active := {}
		for e in JSON.parse_string(s.record_json(int(ref.sno))).get("arActiveSkillEntries", []):
			if e.get("snoPower") is Dictionary:
				active[int(e.snoPower.sno)] = String(e.snoPower.name)
		var rows: Array = UiSkillAssign.rows_of(tree.nodes)
		var sizes: Array = []
		var most := 0
		var had := {}
		for r in rows:
			sizes.append("%d: %d" % [int(r.level), (r.powers as Array).size()])
			most = maxi(most, (r.powers as Array).size())
			for p in r.powers:
				had[int(p)] = true
		var missing: Array = []
		for p in active:
			if not had.has(p):
				missing.append(active[p])
		_say(rows.size() <= UiSkillAssign.ROWS and most <= UiSkillAssign.ENTRIES, "%s: %d rows (hub level: skills) %s" % [name, rows.size(), str(sizes)])
		# those at no hub stand in the demons' row, which has four entries
		_say(missing.size() in [0, 4], "%s: %d active skills, %d in the rows, at no hub %s" % [name, active.size(), had.size(), str(missing)])
		if last == null or not missing.is_empty() or c == classes[-1]:
			windows.append([name, tree, active.size()])
		last = tree
	for e in windows:
		_window(s, e[0], e[1], e[2])
	print("check: %d failed" % _fails)
	quit(1 if _fails > 0 else 0)


var _ui = null

func _window(s, name: String, tree: Dictionary, active: int) -> void:
	if _ui == null:
		_ui = ClassDB.instantiate("SwUi")
		_ui.build_frames(s)
	var w = UiSkillAssign.new()
	var built: bool = w.build(s, _ui, int(tree.kit), tree.nodes)
	_say(built, "%s: the window is built from the ActionBar's record" % name)
	if not built:
		return
	root.add_child(w)
	w.place(1000.0, 1030.0)
	var sk = Skills.new()
	sk.set_tree(tree)
	sk.level = 60
	var id := 0
	for e in sk.nodes:
		if id == 0 and int((e.reward as Dictionary).get("type", -1)) == 0 and not sk.granted_powers.has(int(e.reward.power)) and sk.can_buy(int(e.id)) == "":
			id = int(e.id)
	_say(id != 0 and sk.buy(id), "%s: a skill is learned (node %d)" % [name, id])
	var power := int(sk.node(id).get("reward", {}).get("power", 0))
	w.show_skills(sk, {})
	var cells := func() -> Array:
		return w.window.find_children("SkillEntry", "Button", true, false).filter(func(b): return w._on(b))
	var of := func(p: int) -> Array:
		return cells.call().filter(func(b): return int(b.get_meta("power", 0)) == p)
	_say(of.call(power).size() == 1, "%s: the learned skill has one cell (of %d shown)" % [name, cells.call().size()])
	_say(not w.put(1), "%s: with none picked nothing is put on the bar" % name)
	if of.call(power).size() == 1:
		of.call(power)[0].pressed.emit()
	_say(w.picked == power and w.put(1) and sk.skill_at(1) == power, "%s: clicked, it is put on the bar's second slot" % name)
	w.with_locked = true
	w.refresh()
	var all: Array = cells.call()
	_say(all.size() == active, "%s: with the locked ones shown there are %d cells of %d active skills" % [name, all.size(), active])
	var states_ok := true
	var inside := true
	var apart := true
	var box: Rect2 = w.window.get_global_rect()
	for i in all.size():
		var b := all[i] as Button
		var on: Array = ["Skill_Unselected", "Skill_Selected", "Skill_Enchanted"].filter(func(n): return (b.get_node(n) as Control).visible)
		states_ok = states_ok and on == ["Skill_Selected" if sk.bar().has(int(b.get_meta("power"))) else "Skill_Unselected"]
		inside = inside and box.encloses(b.get_global_rect())
		for k in i:
			apart = apart and not b.get_global_rect().intersects((all[k] as Button).get_global_rect())
	_say(states_ok, "%s: each cell shows one state, the bar's own on the skills on the bar" % name)
	_say(inside, "%s: every cell lies in the window %s" % [name, str(box)])
	_say(apart, "%s: no cell covers another" % name)
	w.queue_free()
