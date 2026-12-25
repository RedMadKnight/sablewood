# A headless check of what viewer/items.gd reads for loot: how long the list of all items takes
# (in slices on the main thread, in jobs on a thread), the healing potions by tier, the lines a
# tooltip adds (required level, class, durability, the power's numbers) and unique drops.
#   godot --headless --path . --script res://viewer/items_check_drop.gd -- <game> <defs> [L<locale>]
# Prints one line per check and "items_check_drop: N passed, M failed".
extends SceneTree

var passed := 0
var failed := 0


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var s := SwStorage.new()
	if a.size() < 2 or not s.open(a[0]) or not s.load_definitions(a[1]):
		print("items_check_drop: <game> <defs> [L<locale>]; ", s.get_error())
		quit(1)
		return
	if a.size() > 2 and a[2].begins_with("L"):
		s.set_locale(a[2].substr(1))
	var Items = load("res://viewer/items.gd")

	# the list in jobs on a thread, as the game's worker runs them (one thread per job)
	var items = Items.new(s)
	var t0 := Time.get_ticks_msec()
	var jobs := 0
	var longest := 0
	var done := false
	while not done:
		var j0 := Time.get_ticks_msec()
		var th := Thread.new()
		th.start(func(): return items.index_job())
		done = bool(th.wait_to_finish())
		jobs += 1
		longest = maxi(longest, Time.get_ticks_msec() - j0)
	print("the list of all items on a thread: %d jobs, %d ms in all, the longest %d ms" % [jobs, Time.get_ticks_msec() - t0, longest])
	check("the list is read in jobs", jobs > 1 and items.index_ready())
	var cls := int(s.toc_entries(items.GROUP_CLASSES)[0].id)
	items.drop_class = cls
	t0 = Time.get_ticks_msec()
	items.warm_up()
	print("warm_up (the game runs it under the loading screen): %d ms" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	var first: Dictionary = items.drop(30, {}, cls, 1)
	print("the first drop after it: %d ms (%s)" % [Time.get_ticks_msec() - t0, String(first.get("name", "?"))])
	t0 = Time.get_ticks_msec()
	var leg := {}
	for i in 400:
		leg = items.drop(30, {"rarity": 4}, cls, 1000 + i)
		if int(leg.get("quality", 0)) == items.QUALITY_LEGENDARY:
			break
	print("to the first legendary drop: %d ms (%s)" % [Time.get_ticks_msec() - t0, String(leg.get("name", "?"))])

	# the same in slices on the main thread (a second reader, the storage's reads now warm)
	var items2 = Items.new(s)
	t0 = Time.get_ticks_msec()
	var slices := 0
	longest = 0
	while true:
		var u0 := Time.get_ticks_usec()
		var whole: bool = items2.index_step()
		longest = maxi(longest, int((Time.get_ticks_usec() - u0) / 1000))
		slices += 1
		if whole:
			break
	print("the list in slices on the main thread: %d slices, %d ms in all, the longest %d ms" % [slices, Time.get_ticks_msec() - t0, longest])

	# potions by tier
	var pots: Array = items.potions()
	var levels: Array = []
	var stacks: Array = []
	var rising := true
	for i in pots.size():
		var p: Dictionary = items.item(int(pots[i]))
		levels.append(int(p.get("required_level", 0)))
		stacks.append(int(p.get("stack", 0)))
		if i > 0 and (levels[i] < levels[i - 1] or stacks[i] < stacks[i - 1]):
			rising = false
		if String(p.get("kind", "")) != "potion":
			rising = false
	print("potions by tier: %s, required levels %s, charges %s" % [str(pots), str(levels), str(stacks)])
	check("several potion tiers, each no lower than the one before", pots.size() > 1 and rising)
	var tiers := {}
	for en in s.toc_entries(49):
		var text: String = s.record_json(int(en.id))
		var at := text.find("\"nPotionTier\":")
		if at >= 0 and text.contains("\"eRecipeType\":6,"):
			tiers[int(text.substr(at + 14, 4))] = true
	print("the recipes' potion tiers: %s" % str(tiers.keys()))
	check("as many potions as the recipes have tiers", tiers.size() == pots.size())
	check("potion(tier) is the tier's item", int(items.potion(0).get("sno", 0)) == int(pots[0]) and int(items.potion(99).get("sno", 0)) == int(pots[-1]))
	for l in items.tooltip(items.potion(pots.size() - 1)):
		print("  | %s   <%s>" % [l.text, l.kind])

	# unique drops
	var uniques := 0
	var bad := 0
	var shown := {}
	var by_quality := {}
	t0 = Time.get_ticks_msec()
	for i in 2000:
		var dr: Dictionary = items.drop(40, {"rarity": 4}, cls, 5000 + i)
		by_quality[int(dr.get("quality", -1))] = int(by_quality.get(int(dr.get("quality", -1)), 0)) + 1
		if int(dr.get("quality", 0)) != items.QUALITY_UNIQUE:
			continue
		uniques += 1
		var rolled := 0
		for e in dr.get("affixes", []):
			if e.kind == "rolled":
				rolled += 1
		if rolled > 0 or (dr.get("slots", []) as Array).is_empty() or int(dr.get("required_level", 0)) > 40 or String(dr.get("name", "")) == "":
			bad += 1
		if shown.size() < 2 and not shown.has(int(dr.sno)):
			shown[int(dr.sno)] = dr
	print("2000 drops of a rank 4 monster at level 40: %d ms, qualities %s" % [Time.get_ticks_msec() - t0, str(by_quality)])
	check("unique things drop (%d), with their own affixes only" % uniques, uniques > 0 and bad == 0)
	var none := 0
	for i in 300:
		if int(items.drop(5, {"rarity": 4}, cls, 9000 + i).get("quality", 0)) >= items.QUALITY_UNIQUE:
			none += 1
	check("no unique thing below the level of the rule", none == 0)
	for sno in shown:
		print("unique %d:" % sno)
		for l in items.tooltip(shown[sno]):
			print("  | %s   <%s>" % [l.text, l.kind])

	# the tooltip's lines
	var thing := leg if not leg.is_empty() else first
	var kinds := {}
	for l in items.tooltip(thing):
		kinds[l.kind] = String(l.text)
	check("a worn thing shows its durability (%s)" % String(kinds.get("durability", "")), kinds.has("durability") and String(kinds.durability).contains("100"))
	check("and its price (%s)" % String(kinds.get("value", "")), kinds.has("value"))
	var worn: Dictionary = thing.duplicate(true)
	worn["durability"] = 0.1
	var low := ""
	for l in items.tooltip(worn):
		if l.kind == "durability":
			low = String(l.markup)
	check("a worn-out thing warns (%s)" % low, low.contains("10") and low != String(kinds.get("durability", "")))
	if not leg.is_empty():
		var power := ""
		for l in items.tooltip(leg):
			if l.kind == "aspect":
				power = String(l.text)
		print("  power: %s" % power)
		check("the power's text has its numbers filled in", power != "" and not power.contains("[") and not power.contains("{") and RegEx.create_from_string("[0-9]").search(power) != null)
	var req := {}
	for sno in shown:
		req = shown[sno]
	for i in 300:
		if int(req.get("required_level", 0)) > 0:
			break
		req = items.drop(60, {"rarity": 4}, cls, 20000 + i)
	if int(req.get("required_level", 0)) > 0:
		items.owner_level = 1
		var line := ""
		for l in items.tooltip(req):
			if l.kind == "requirement" and String(l.text).contains(str(int(req.required_level))):
				line = String(l.markup)
		check("a required level is shown, red for a hero below it (%s)" % line, line.contains("c_red"))
		items.owner_level = 0
	else:
		print("no dropped thing names a required level; the potion's line:")
	var pl := ""
	for l in items.tooltip(items.potion(pots.size() - 1)):
		if l.kind == "requirement":
			pl = String(l.text)
	check("the last potion asks its level (%s)" % pl, pl.contains(str(levels[-1])) or levels[-1] == 0)
	# a thing of another class
	var other := {}
	for en in s.toc_entries(items.GROUP_CLASSES):
		if int(en.id) == cls:
			continue
		for st in items.starting_items(int(en.id)):
			var it: Dictionary = items.item(int(st.sno))
			if other.is_empty() and not (it.classes as Array).has(cls):
				other = items.roll(int(st.sno), 1, 1)
	if not other.is_empty():
		items.owner_class = cls
		var said := false
		var nt := String(items._text(items.TEXT_TOOLTIPS, "NotUseableByClass"))
		for l in items.tooltip(other):
			if l.kind == "requirement" and nt != "" and String(l.markup) == nt:
				said = true
		check("a thing of another class says so (%s)" % String(other.name), said)
	print("items_check_drop: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func check(what: String, ok: bool) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
