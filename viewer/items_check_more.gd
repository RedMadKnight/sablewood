# A headless check of the later parts of viewer/items.gd: a weapon's damage in life points,
# gems and sockets, an imprinted power, and what the save keeps of them (with durability).
#   godot --headless --path . --script res://viewer/items_check_more.gd -- <game> <defs> [L<locale>]
# Prints one line per check and "items_check_more: N passed, M failed".
extends SceneTree

var items
var passed := 0
var failed := 0


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var s := SwStorage.new()
	if a.size() < 2 or not s.open(a[0]) or not s.load_definitions(a[1]):
		print("items_check_more: <game> <defs> [L<locale>]; ", s.get_error())
		quit(1)
		return
	if a.size() > 2 and a[2].begins_with("L"):
		s.set_locale(a[2].substr(1))
	items = load("res://viewer/items.gd").new(s)
	items.warm_up()

	# a weapon: the first class's starting one, rolled rare at two levels
	var weapon := 0
	for en in s.toc_entries(items.GROUP_CLASSES):
		for st in items.starting_items(int(en.id)):
			if st.slot == items.SLOT_MAIN_HAND and weapon == 0:
				weapon = int(st.sno)
	var low: Dictionary = items.roll(weapon, 1, 11, items.QUALITY_RARE)
	var high: Dictionary = items.roll(weapon, 60, 11, items.QUALITY_RARE)
	print("weapon %d %s: hit at level 1 %s, at level 60 %s (life points; base %s)" % [weapon, low.get("name", ""), str(items.weapon_hit(low)), str(items.weapon_hit(high)), str(high.get("base", {}))])
	check("a weapon has a hit in life points", items.weapon_hit(low).x > 0.0 and items.weapon_hit(low).y >= items.weapon_hit(low).x)
	check("a better weapon hits harder", items.weapon_hit(high).x > items.weapon_hit(low).x)
	check("the thing rolls its quality's lines less those kept for tempering (quality %d: %d)" % [int(high.quality), _rolled(high)], _rolled(high) == items._affix_count(int(high.quality)) - items._temper_slots(int(high.quality)))

	# a gem: the first item with an effect for each of the three kinds
	var gem := 0
	for en in s.toc_entries(items.GROUP_ITEMS):
		if String(en.name).begins_with("Gem_"):
			var g: Dictionary = items.item(int(en.id))
			if (g.get("socket_effects", []) as Array).size() == 3:
				gem = int(en.id)
				break
	var gd: Dictionary = items.item(gem)
	print("gem %d %s" % [gem, gd.get("name", "")])
	for l in items.tooltip(gd):
		print("  | %s   <%s>" % [l.text, l.kind])
	check("a gem has three effects with texts", gem > 0 and _all_texts(gd.socket_effects))
	check("the weapon takes the weapon's effect", int(high.get("socket_target", -1)) == 0 and not items.gem_effect(gem, 0).is_empty())

	# sockets
	var most: int = items.max_sockets(high)
	check("no gem without a socket", not items.set_gem(high, 0, gem))
	var added := 0
	while items.add_socket(high):
		added += 1
	check("sockets up to the most (%d)" % most, added == most and int(high.get("sockets", 0)) == most)
	if most > 0:
		check("a gem goes in", items.set_gem(high, 0, gem))
		check("not twice in one socket", not items.set_gem(high, 0, gem))
		var lines: PackedStringArray = items.tooltip_lines(high)
		check("the tooltip shows the gem's line", lines.has(String(items.gem_effect(gem, 0).text)))
	# an imprinted power: the first aspect that fits
	var power := 0
	for asp in items.aspects():
		if items.aspect_fits(int(asp.affix), high):
			power = int(asp.affix)
			break
	check("%d aspects, one fits the weapon" % items.aspects().size(), power > 0)
	if power > 0:
		check("imprint", items.imprint(high, power, 5))
		check("the thing is legendary and names the power", int(high.quality) == items.QUALITY_LEGENDARY and int(high.aspect.sno) == power)
		print("  power: ", high.aspect.text)
	high["durability"] = 0.4

	# the save (items.gd to_save / from_save; opisy/zapis_gry.md p. 4): the thing's saved form
	# through the text a file holds, and the thing made again from it
	var saved: Dictionary = items.to_save(high)
	var saved_text := JSON.stringify(saved, "", true, true)
	print("  saved: ", saved_text)
	var back: Dictionary = items.from_save(JSON.parse_string(saved_text))
	check("a thing saved twice gives the same text", JSON.stringify(items.to_save(high), "", true, true) == saved_text)
	check("the save names the item, its seed, level and power", int(saved.get("item", 0)) == weapon and int(saved.get("seed", -1)) == 11 and int(saved.get("level", 0)) == 60
		and int(saved.get("power", 0)) == int(high.power) and (saved.get("rolls", []) as Array).size() == (high.affixes as Array).size())
	check("the save keeps durability (as wear %s)" % str(saved.get("wear")), is_equal_approx(float(back.get("durability", 1.0)), 0.4) and is_equal_approx(float(saved.get("wear", 0.0)), 0.6))
	check("the save keeps sockets and gems", int(back.get("sockets", 0)) == most and (most == 0 or int(back.gems[0]) == gem))
	check("the save keeps the power", power == 0 or (int(back.quality) == items.QUALITY_LEGENDARY and int(back.get("aspect", {}).get("sno", 0)) == power
		and int(back.get("imprinted", 0)) == power and int(back.get("rolled_quality", -1)) == int(high.get("rolled_quality", -2))))
	check("the same name after the save (%s)" % String(back.get("name", "")), String(back.get("name", "")) == String(high.name) and String(high.name) != "")
	check("the same lines after the save", _same_lines(back, high))
	check("the same tooltip after the save", items.tooltip_text(back) == items.tooltip_text(high))
	check("a saved thing saves the same", JSON.stringify(items.to_save(back), "", true, true) == saved_text)
	# a thing never drawn (the item itself: a gem in a cell) and a thing the game does not have
	var plain_gem: Dictionary = items.item(gem).duplicate(true)
	plain_gem["count"] = 3
	var gem_back: Dictionary = items.from_save(JSON.parse_string(JSON.stringify(items.to_save(plain_gem), "", true, true)))
	check("a thing that was never drawn comes back undrawn, with its count", not items.to_save(plain_gem).has("seed") and not gem_back.has("seed") and int(gem_back.get("count", 0)) == 3
		and items.tooltip_text(gem_back) == items.tooltip_text(plain_gem))
	check("a thing the game does not have gives nothing", items.from_save({"item": 1, "seed": 2}).is_empty() and items.to_save({"sno": 1}).is_empty())
	if most > 0:
		check("the gem comes out", items.take_gem(back, 0) == gem and items.take_gem(back, 0) == 0)

	# what a monster leaves
	var t0 := Time.get_ticks_msec()
	var steps := 0
	while not items.index_step():
		steps += 1
	print("the list of all items: %d slices, %d ms" % [steps, Time.get_ticks_msec() - t0])
	var cls := int(s.toc_entries(items.GROUP_CLASSES)[0].id)
	items.drop_class = cls
	for lvl in [1, 30]:
		var by_kind := {}
		var by_quality := {}
		var bad := 0
		t0 = Time.get_ticks_msec()
		for i in 200:
			var dr: Dictionary = items.drop(lvl, {}, -1, i)
			if dr.is_empty() or String(dr.get("name", "")) == "" or (dr.get("slots", []) as Array).is_empty() or int(dr.get("required_level", 0)) > lvl:
				bad += 1
				continue
			by_kind[dr.kind] = int(by_kind.get(dr.kind, 0)) + 1
			by_quality[int(dr.quality)] = int(by_quality.get(int(dr.quality), 0)) + 1
		print("200 drops at level %d: %d ms, kinds %s, qualities %s" % [lvl, Time.get_ticks_msec() - t0, str(by_kind), str(by_quality)])
		check("every drop at level %d is a worn thing the level may use" % lvl, bad == 0)
		check("drops at level %d are of several kinds and qualities" % lvl, by_kind.size() >= 3 and by_quality.size() >= 2)
	var d1: Dictionary = items.drop(30, {}, cls, 5)
	var d2: Dictionary = items.drop(30, {}, cls, 5)
	check("the same seed drops the same thing", not d1.is_empty() and items.tooltip_text(d1) == items.tooltip_text(d2))
	var boss := 0
	var plain := 0
	for i in 200:
		if int(items.drop(30, {"rarity": 3}, cls, i).get("quality", 0)) > 0:
			boss += 1
		if int(items.drop(30, {}, cls, i).get("quality", 0)) > 0:
			plain += 1
	check("a monster of rank leaves better things (%d against %d of 200)" % [boss, plain], boss > plain)

	# the conditions the recipes' ingredients name: all about the item
	var conds := {}
	var seen := 0
	for en in s.toc_entries(49):
		var text: String = s.record_json(int(en.id))
		var at := text.find("\"snoCondition\":{\"sno\":")
		while at >= 0:
			conds[int(text.substr(at + 22, 12))] = String(en.name)
			at = text.find("\"snoCondition\":{\"sno\":", at + 22)
		seen += 1
	var not_item := 0
	var differ := 0
	var plain_item: Dictionary = items.roll(weapon, 1, 3)
	for c in conds:
		if not items.is_item_condition(int(c)):
			not_item += 1
			print("  not about an item: %d (%s)" % [int(c), conds[c]])
		elif items.item_condition(int(c), plain_item) != items.item_condition(int(c), high):
			differ += 1
	print("%d recipes, %d conditions on ingredients; %d tell the level 1 weapon from the level 60 one" % [seen, conds.size(), differ])
	check("the ingredients' conditions are about the item (%d of %d; the rest ask an attribute)" % [conds.size() - not_item, conds.size()], conds.size() > 0 and not_item * 10 < conds.size())
	check("the conditions tell things apart", differ > 0)
	print("items_check_more: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func check(what: String, ok: bool) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
	print("%s  %s" % ["ok  " if ok else "FAIL", what])


func _rolled(d: Dictionary) -> int:
	var n := 0
	for e in d.get("affixes", []):
		if e.kind == "rolled" or e.kind == "forced":
			n += 1
	return n


# Whether two things hold the same lines: record, kind, marks and values, in order.
func _same_lines(a: Dictionary, b: Dictionary) -> bool:
	var la: Array = a.get("affixes", [])
	var lb: Array = b.get("affixes", [])
	if la.size() != lb.size():
		return false
	for i in la.size():
		if int(la[i].sno) != int(lb[i].sno) or String(la[i].kind) != String(lb[i].kind) or String(la[i].text) != String(lb[i].text):
			return false
		for k in ["seed", "is_greater_affix", "masterwork_rank", "enchanted"]:
			if int(la[i].get(k, 0)) != int(lb[i].get(k, 0)):
				return false
		if not items._same_values(la[i].values, lb[i].values):
			return false
	return true


func _all_texts(effects: Array) -> bool:
	for ef in effects:
		if String(ef.text) == "" or String(ef.text).contains("{") or String(ef.name) == "":
			return false
	return true
