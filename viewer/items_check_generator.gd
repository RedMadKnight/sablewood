# A headless check of what happens to a thing of viewer/items.gd after it is made: sockets,
# wear, and the craftsmen (upgrade, masterwork, temper, enchant), and the greater affixes.
#   godot --headless --path . --script res://viewer/items_check_generator.gd -- <game> <defs> [L<locale>]
# Prints one line per check and "items_check_generator: N passed, M failed".
extends SceneTree

var passed := 0
var failed := 0
var items


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var s := SwStorage.new()
	if a.size() < 2 or not s.open(a[0]) or not s.load_definitions(a[1]):
		print("items_check_generator: <game> <defs> [L<locale>]; ", s.get_error())
		quit(1)
		return
	if a.size() > 2 and a[2].begins_with("L"):
		s.set_locale(a[2].substr(1))
	items = load("res://viewer/items.gd").new(s)
	# the hero of this check: the first class record that is a class in play (one record of the
	# group is not), named outright as the one who reads tooltips and for whom things drop
	var cls := 0
	var others: Array = []
	for ce in s.toc_entries(items.GROUP_CLASSES):
		if int(items.class_index(int(ce.id))) < 0:
			continue
		if cls == 0:
			cls = int(ce.id)
		else:
			others.append(int(ce.id))
	items.drop_class = cls
	items.owner_class = cls
	print("the hero of the check: class %d %s (place %d)" % [cls, String(s.sno_info(cls).get("name", "")), int(items.class_index(cls))])
	items.warm_up(true)

	# one thing of each quality a monster leaves
	var by_quality := {}
	var all: Array = []
	for i in 1500:
		var d: Dictionary = items.drop(40, {"rarity": 4}, cls, 5000 + i)
		if d.is_empty():
			continue
		all.append(d)
		if not by_quality.has(int(d.quality)):
			by_quality[int(d.quality)] = d
	check("things of five qualities dropped (%s)" % str(by_quality.keys()), by_quality.size() >= 5)

	var src: Dictionary = by_quality.get(items.QUALITY_RARE, all[0])

	# every rolled affix has its own seed
	var seeded := true
	for d in all.slice(0, 200):
		for af in d.affixes:
			if String(af.kind) == "rolled" and int(af.get("seed", 0)) <= 0:
				seeded = false
	check("every rolled affix has a seed", seeded)

	# a rare thing's name
	var rare: Dictionary = by_quality.get(items.QUALITY_RARE, {})
	if not rare.is_empty():
		check("a rare thing has a name of its own (%s)" % String(rare.name), String(rare.name) != String(items.item(int(rare.sno)).name))

	# sockets and wear
	var worn := again(by_quality.get(items.QUALITY_MAGIC, all[0]))
	for d in all:
		if int(items.max_sockets(d)) > 0:
			worn = again(d)
			break
	var socketed: bool = items.add_socket(worn)
	check("a socket is added (%s)" % String(worn.name), socketed and int(worn.sockets) == 1)
	# the save (items.gd to_save / from_save): a thing as it dropped, of each quality, and then
	# every thing below after what was done to it
	for q in by_quality:
		saved_again("a dropped thing of quality %d (%s)" % [int(q), String(by_quality[q].name)], by_quality[q])
	worn["durability"] = 0.55
	saved_again("a worn thing with a free socket", worn)
	print("a death takes %s of the durability, worn from %s down" % [str(items.durability_loss()), str(items.low_durability())])
	check("the globals give the wear of a death and the low mark", items.durability_loss() > 0.0 and items.low_durability() > 0.0)

	# the blacksmith's upgrade
	var up := again(by_quality.get(items.QUALITY_RARE, all[0]))
	var p0 := int(up.power)
	var most := int(items.max_upgrades(up))
	var did: bool = items.upgrade(up)
	print("upgrade %s: power %d -> %d, %d of %d" % [up.name, p0, int(up.power), int(up.get("item_upgrades_used", 0)), most])
	check("an upgrade raises the power", did and int(up.power) > p0 and int(up.item_upgrades_used) == 1)
	saved_again("a thing upgraded once", up)
	# the thing of the save goes on as the one in memory does
	var up_back := through_save(up)
	if most > 1 and not up_back.is_empty():
		var twin := again(up)
		check("a thing read from a save takes the next upgrade as the one in memory", items.upgrade(twin) and items.upgrade(up_back)
			and int(up_back.power) == int(twin.power) and items.tooltip_text(up_back) == items.tooltip_text(twin)
			and JSON.stringify(items.to_save(up_back), "", true, true) == JSON.stringify(items.to_save(twin), "", true, true))
	var n_up := 1
	while items.upgrade(up):
		n_up += 1
	check("as many upgrades as the quality takes (%d)" % most, n_up == most)
	saved_again("a thing with all its upgrades", up)

	# masterworking
	var mw := again(by_quality.get(items.QUALITY_LEGENDARY, by_quality.get(items.QUALITY_RARE, all[0])))
	var before := values_of(mw)
	var ranks := 0
	for i in 4:
		if items.masterwork(mw, 100 + i):
			ranks += 1
	var after := values_of(mw)
	print("masterwork %s: rank %d of %d\n  %s\n  %s" % [mw.name, int(mw.get("masterwork_rank", 0)), items.masterwork_ranks().size(), str(before), str(after)])
	var milestone := 0
	for e in mw.affixes:
		milestone += int(e.get("masterwork_rank", 0))
	check("four ranks taken, the values grown, the milestone on one affix", ranks == 4 and str(before) != str(after) and milestone == 1)
	saved_again("a masterworked thing", mw)
	var mw_back := through_save(mw)
	if not mw_back.is_empty():
		items.masterwork_reset(mw_back)
		check("a masterworked thing read from a save gives its drawn values back when the ranks are taken off", same_values(values_of(mw_back), before))
	var plain: Dictionary = by_quality.get(items.QUALITY_NORMAL, {})
	if not plain.is_empty():
		check("a plain thing takes no rank", not items.can_masterwork(plain))
	items.masterwork_reset(mw)
	check("the ranks taken off give the rolled values back", str(values_of(mw)) == str(before) and int(mw.masterwork_rank) == 0)
	saved_again("a thing with its ranks taken off", mw)

	# enchanting
	var en := again(by_quality.get(items.QUALITY_RARE, all[0]))
	var at := -1
	var other := -1
	for i in en.affixes.size():
		if String(en.affixes[i].kind) == "rolled":
			if at < 0:
				at = i
			elif other < 0:
				other = i
	if at >= 0:
		var was := int(en.affixes[at].sno)
		var cost := int(items.enchant_cost(en))
		var changed: bool = items.enchant(en, at, 9)
		print("enchant %s: %d -> %d (%s), the formula's price %d" % [en.name, was, int(en.affixes[at].sno), String(en.affixes[at].text), cost])
		check("a rolled line is changed for another", changed and int(en.affixes[at].sno) != was and int(en.enchant_count) == 1 and cost > 0)
		if other >= 0:
			check("no second line of the thing", not items.enchant(en, other, 10))
		saved_again("an enchanted thing", en)
		var en_back := through_save(en)
		if other >= 0 and not en_back.is_empty():
			check("an enchanted thing read from a save still takes no second line", not items.enchant(en_back, other, 10))
		check("the same line again", items.enchant(en, at, 11) and int(en.enchant_count) == 2)
		saved_again("a thing enchanted twice", en)

	# tempering goes by the hero's class: a recipe whose lines are all another class's gives that
	# class a line and the hero none
	var hero_at := int(items.class_index(cls))
	var foreign := 0
	var foreign_thing := {}
	var foreign_class := 0
	for en3 in s.toc_entries(49):
		if not String(en3.name).begins_with("Tempering_"):
			continue
		for oc in others:
			items.owner_class = int(oc)
			for d in all.slice(0, 150):
				var ch: Array = items.temper_choices(d, int(en3.id))
				if ch.is_empty():
					continue
				var none_for_hero := true
				for af in ch:
					var allow: Array = af.get("fAllowedForPlayerClass", [])
					if hero_at < allow.size() and int(allow[hero_at]) != 0:
						none_for_hero = false
				if none_for_hero:
					foreign = int(en3.id)
					foreign_thing = d
					foreign_class = int(oc)
				break
			if foreign > 0:
				break
		if foreign > 0:
			break
	if foreign > 0:
		items.owner_class = foreign_class
		var theirs := int(items.temper_choices(foreign_thing, foreign).size())
		items.owner_class = cls
		var mine := int(items.temper_choices(foreign_thing, foreign).size())
		print("recipe %s on %s: %d lines for class %s, %d for the hero" % [String(s.sno_info(foreign).get("name", "")), String(foreign_thing.name),
			theirs, String(s.sno_info(foreign_class).get("name", "")), mine])
		check("a recipe of another class gives the hero nothing", theirs > 0 and mine == 0 and not items.temper(again(foreign_thing), foreign, 5))
	else:
		check("a recipe whose lines are all another class's was found", false)
	items.owner_class = cls

	# tempering: the first recipe that gives one of the dropped things a line
	var tempered := {}
	var recipe := 0
	var tried := 0
	for en2 in s.toc_entries(49):
		if not String(en2.name).begins_with("Tempering_"):
			continue
		tried += 1
		for d in all.slice(0, 400):
			if int(d.quality) in [items.QUALITY_RARE, items.QUALITY_LEGENDARY] and not items.temper_choices(d, int(en2.id)).is_empty():
				tempered = again(d)
				recipe = int(en2.id)
				break
		if recipe > 0:
			break
	if recipe > 0:
		var lim: Dictionary = items.temper_limits(tempered)
		var lines0 := int(tempered.affixes.size())
		var ok: bool = items.temper(tempered, recipe, 3)
		var line := {}
		for e in tempered.affixes:
			if String(e.kind) == "tempered":
				line = e
		print("temper %s with %s: %s; limits %s" % [tempered.name, String(s.sno_info(recipe).get("name", "")), String(line.get("text", "-")), str(lim)])
		check("a tempering adds a tempered line", ok and not line.is_empty() and int(tempered.temper_count) == 1 and tempered.affixes.size() == lines0 + 1)
		saved_again("a tempered thing", tempered)
		var more := 1
		while items.temper(tempered, recipe, 10 + more) and more < 20:
			more += 1
		var count := 0
		for e in tempered.affixes:
			if String(e.kind) == "tempered":
				count += 1
		check("no more temperings than the thing takes (%d), no more lines than it holds (%d)" % [int(lim.uses), int(lim.affixes)], more == int(lim.uses) and count <= int(lim.affixes))
		saved_again("a thing tempered to its end", tempered)
		var t_back := through_save(tempered)
		check("a tempered thing read from a save takes no tempering more", not t_back.is_empty() and not items.temper(t_back, recipe, 99))
	else:
		check("a tempering recipe fits one of the dropped things (%d tried)" % tried, false)

	# greater affixes: from the power the globals name
	var gs: Dictionary = items._content.get("tGreaterAffixSpecifier", {})
	var high := int(gs.get("dwMinimumItemPower", 0))
	var great := {}
	var great_thing := {}
	var low_great := false
	for i in 80:
		var d: Dictionary = items.roll(int(src.sno), 40, 900 + i, items.QUALITY_RARE, items.ROLL_VERSION, high)
		for e in d.affixes:
			if bool(e.get("is_greater_affix", false)):
				great = e
				great_thing = d
		for e in items.roll(int(src.sno), 40, 900 + i, items.QUALITY_RARE).affixes:
			if bool(e.get("is_greater_affix", false)):
				low_great = true
	if not great.is_empty():
		print("a greater affix at power %d: %s, rolled %s, shown %s" % [high, String(great.text), str(great.get("rolled_values")), str(great.values)])
	check("greater affixes from power %d only, their values raised" % high, not great.is_empty() and not low_great and str(great.get("rolled_values")) != str(great.values))
	if not great_thing.is_empty():
		saved_again("a thing with a greater affix", great_thing)
		var g_back := through_save(great_thing)
		var kept := 0
		for e in g_back.get("affixes", []):
			if bool(e.get("is_greater_affix", false)) and e.has("rolled_values") and str(e.rolled_values) != str(e.values):
				kept += 1
		check("read from a save its greater affix is greater still, the drawn value under the raised one", kept > 0)
	# what the save is told apart by
	var one: Dictionary = items.to_save(src)
	var two: Dictionary = items.to_save(items.roll(int(src.sno), int(src.level), int(src.seed) + 1, int(src.get("rolled_quality", src.quality))))
	check("two draws of one item save as two texts, one draw as one", JSON.stringify(one) != JSON.stringify(two) and JSON.stringify(one) == JSON.stringify(items.to_save(again(src))))
	check("a thing the game does not have gives nothing", items.from_save({"item": 1, "seed": 5, "level": 40}).is_empty() and items.from_save({}).is_empty())

	print("items_check_generator: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


# A copy of the thing, to change.
func again(d: Dictionary) -> Dictionary:
	return d.duplicate(true)


func values_of(d: Dictionary) -> Array:
	var out: Array = []
	for e in d.affixes:
		if String(e.kind) in ["rolled", "forced", "tempered"]:
			out.append(e.values)
	return out


# The thing as a save's text gives it back ({} when it does not come back).
func through_save(d: Dictionary) -> Dictionary:
	return items.from_save(JSON.parse_string(JSON.stringify(items.to_save(d), "", true, true)))


func same_values(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if not items._same_values(a[i], b[i]):
			return false
	return true


# The save's cases for one thing (opisy/zapis_gry.md p. 5): saved, read and saved again the text
# is the same; the thing read has the same tooltip, lines, values and craftsmen's counters.
func saved_again(what: String, d: Dictionary) -> void:
	var text := JSON.stringify(items.to_save(d), "", true, true)
	var back: Dictionary = items.from_save(JSON.parse_string(text))
	if back.is_empty():
		check("%s: it comes back from its save" % what, false)
		return
	check("%s: saved, read and saved again it is the same text" % what, JSON.stringify(items.to_save(back), "", true, true) == text
		and JSON.stringify(items.to_save(d), "", true, true) == text)
	var same: bool = items.tooltip_text(back) == items.tooltip_text(d) and String(back.name) == String(d.name) and int(back.quality) == int(d.quality) and int(back.power) == int(d.power)
	var la: Array = back.affixes
	var lb: Array = d.affixes
	same = same and la.size() == lb.size()
	for i in mini(la.size(), lb.size()):
		if int(la[i].sno) != int(lb[i].sno) or String(la[i].kind) != String(lb[i].kind) or not items._same_values(la[i].values, lb[i].values):
			same = false
		for k in ["seed", "is_greater_affix", "masterwork_rank", "enchanted"]:
			if int(la[i].get(k, 0)) != int(lb[i].get(k, 0)):
				same = false
	for k in ["item_upgrades_used", "masterwork_rank", "masterwork_attempts", "item_refinement", "temper_count", "enchant_count", "sockets"]:
		if int(back.get(k, 0)) != int(d.get(k, 0)):
			same = false
	if not is_equal_approx(float(back.get("durability", 1.0)), float(d.get("durability", 1.0))):
		same = false
	check("%s: read from its save it has the same tooltip, lines, values and counters" % what, same)


func check(what: String, ok: bool) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
