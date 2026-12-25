# A headless check of viewer/items.gd: prints items of different kinds with their tooltips.
#   godot --headless --path . --script res://viewer/items_check.gd -- <game> <defs> [L<locale>] [sno...]
# Printed: the starting items of every class (rolled at level 1), the potion the globals name,
# every SNO given (as the record describes it, then rolled at levels 1 and 30), and for the type
# of each given SNO the first item that may be rare, the first legendary and the first unique.
extends SceneTree

var items
var out := PackedStringArray()


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var s := SwStorage.new()
	if a.size() < 2 or not s.open(a[0]) or not s.load_definitions(a[1]):
		print("items_check: <game> <defs> [L<locale>] [sno...]; ", s.get_error())
		quit(1)
		return
	var from := 2
	if a.size() > 2 and a[2].begins_with("L"):
		s.set_locale(a[2].substr(1))
		from = 3
	var t0 := Time.get_ticks_msec()
	items = load("res://viewer/items.gd").new(s)
	say("items ready in %d ms; classes %s; %d attribute names; power at level 1, 10, 30: %d, %d, %d" % [
		Time.get_ticks_msec() - t0, str(items._class_index), items._attributes.size(),
		items.level_power(1), items.level_power(10), items.level_power(30)])

	# read_ahead on a worker thread, then a new Items: the same starting items and the same
	# tooltip of a rolled thing as the Items that read all by itself (made above)
	var scr = load("res://viewer/items.gd")
	var playing: Array = []
	for en in s.toc_entries(items.GROUP_CLASSES):
		if items.class_index(int(en.id)) >= 0:
			playing.append(int(en.id))
	var th := Thread.new()
	var ta := Time.get_ticks_msec()
	th.start(func(): scr.read_ahead(s, int(playing[0])))
	th.wait_to_finish()
	var ta1 := Time.get_ticks_msec()
	var items_a = scr.new(s)
	var ta2 := Time.get_ticks_msec()
	items_a.warm_up()
	var ta3 := Time.get_ticks_msec()
	var first_a: Array = items_a.starting_items(int(playing[0]))
	var ta4 := Time.get_ticks_msec()
	var same: bool = items_a._pool_ready and items_a._list_ready
	var differs := ""
	for c in playing:
		var a1: Array = items_a.starting_items(int(c))
		var b1: Array = items.starting_items(int(c))
		if str(a1) != str(b1):
			differs = "starting items of %d" % int(c)
		for st in b1:
			if items_a.tooltip_text(items_a.roll(int(st.sno), 30, 7, items.QUALITY_RARE)) != items.tooltip_text(items.roll(int(st.sno), 30, 7, items.QUALITY_RARE)):
				differs = "tooltip of %d" % int(st.sno)
	say("%s  read ahead on a worker gives the same starting items and tooltips%s (read_ahead %d ms on the worker; then new %d ms, warm_up %d ms, starting_items %d ms, %d things)" % [
		"ok  " if same and differs == "" and not first_a.is_empty() else "FAIL", "" if differs == "" else ": differs at " + differs,
		ta1 - ta, ta2 - ta1, ta3 - ta2, ta4 - ta3, first_a.size()])
	say("%s  what was read ahead is taken once" % ("ok  " if scr._ahead == null else "FAIL"))

	# enchanting: the lines shown for a rare thing's rolled line are the list enchant() draws
	# from: no line the thing holds, chances summing to 1, and what enchant() gives is among them
	var worn: Dictionary = {}
	for n in 40:
		var cand: Dictionary = items.drop(40, {"rarity": 4}, int(playing[0]), 7000 + n)
		if not worn.is_empty() or cand.is_empty() or int(cand.get("quality", -1)) != items.QUALITY_RARE:
			continue
		for i in (cand.affixes as Array).size():
			if String(cand.affixes[i].kind) == "rolled" and worn.is_empty():
				worn = {"thing": cand, "line": i}
	if worn.is_empty():
		say("FAIL  no rare thing with a rolled line to enchant")
	else:
		var thing: Dictionary = worn.thing
		var line := int(worn.line)
		var choices: Array = items.enchant_choices(thing, line)
		var held := {}
		for e in thing.affixes:
			held[int(e.sno)] = true
		var sum := 0.0
		var clean := not choices.is_empty()
		var shown := {}
		for ch in choices:
			sum += float(ch.chance)
			shown[int(ch.sno)] = true
			if held.has(int(ch.sno)) or String(ch.text) == "":
				clean = false
		var among := true
		for sd in 12:
			var copy: Dictionary = thing.duplicate(true)
			if not items.enchant(copy, line, 100 + sd) or not shown.has(int(copy.affixes[line].sno)):
				among = false
		say("%s  enchanting %s, line \"%s\": %d lines to get, chances sum %.3f, none held, 12 enchantings among them: %s" % [
			"ok  " if clean and absf(sum - 1.0) < 0.001 and among else "FAIL", String(thing.name), String(thing.affixes[line].text), choices.size(), sum, str(among)])
		for ch in choices.slice(0, 6):
			say("        %5.1f%%  %s   (%s .. %s)" % [float(ch.chance) * 100.0, String(ch.text), String(ch.text_min), String(ch.text_max)])
	# a line that is not a rolled one (a weapon's own damage, an inherent line) is not changed:
	# the first dropped thing that holds one beside a rolled line
	var unrolled := {}
	for n in 200:
		var cand: Dictionary = items.drop(40, {"rarity": 4}, int(playing[0]), 9000 + n)
		var kinds := {}
		for i in (cand.get("affixes", []) as Array).size():
			if not kinds.has(String(cand.affixes[i].kind)):
				kinds[String(cand.affixes[i].kind)] = i
		if kinds.has("rolled") and kinds.size() > 1:
			for k in kinds:
				if k != "rolled":
					unrolled = {"thing": cand, "line": int(kinds[k]), "kind": k, "rolled": int(kinds["rolled"])}
			break
	if unrolled.is_empty():
		say("FAIL  no dropped thing with a line that is not rolled beside a rolled one")
	else:
		var th2: Dictionary = unrolled.thing
		say("%s  a line that is not rolled has no lines to get and is not changed (%s, line \"%s\" of kind %s; its rolled line has %d)" % [
			"ok  " if items.enchant_choices(th2, int(unrolled.line)).is_empty() and not items.enchant(th2.duplicate(true), int(unrolled.line), 5)
				and not items.enchant_choices(th2, int(unrolled.rolled)).is_empty() else "FAIL",
			String(th2.name), String(th2.affixes[int(unrolled.line)].text), String(unrolled.kind), items.enchant_choices(th2, int(unrolled.rolled)).size()])

	# the codex of powers: a power whose value asks for its rank reads differently at rank 1 and
	# at its highest rank, one that does not reads the same; the list of ranks is the record's
	var ranked := {}
	var codex_seen := {}
	var flat_power := {}
	var bad := ""
	var counted := 0
	var asking := 0
	var own_words := 0       # powers with a codex wording of their own
	var other_words := 0     # ... that differs from the line on a thing
	var still: Array = []    # ask for the rank, yet the line reads the same (said, not failed, when few)
	var unnamed := 0         # ... because the text names none of the affix's values (a placeholder text, static values alone)
	# the hero's numbers a power's text may count with (a weapon's damage), given for this case
	var owner_before: Dictionary = items.owner
	items.owner = {"Weapon_Damage_Min_Total": 100.0, "Weapon_Damage_Delta_Total": 50.0, "Main_Hand_Damage_Percent_Bonus": 0.0}
	var names_value := RegEx.create_from_string("(?i)Affix_(?:Flat_)?Value_\\d")
	for asp in items.aspects():
		var ar: Dictionary = items.aspect_ranks(int(asp.affix))
		if ar.is_empty():
			continue
		counted += 1
		if bool(ar.codex_own):
			own_words += 1
			if String(ar.codex_text_min) != String(ar.text_min):
				other_words += 1
				if codex_seen.is_empty():
					codex_seen = ar
		elif String(ar.codex_text) != String(ar.text) or String(ar.codex_markup) != String(ar.markup):
			bad = "%d has no codex wording, yet its codex line differs" % int(asp.affix)
		if String(ar.codex_text_min) == "" or String(ar.codex_text) == "":
			bad = "%d: an empty codex line" % int(asp.affix)
		if (ar.ranks as Array).size() != 7 or int(ar.max_rank) < 1 or String(ar.text_min) == "":
			bad = "%d: ranks %s, highest %d, line \"%s\"" % [int(asp.affix), str(ar.ranks), int(ar.max_rank), String(ar.text_min)]
		if bool(ar.by_rank):
			asking += 1
			if String(ar.text_min) == String(ar.text_max) and int(ar.max_rank) > 1 and names_value.search(String(s.text(int(asp.affix), "Desc"))) == null:
				unnamed += 1
			elif String(ar.text_min) == String(ar.text_max) and int(ar.max_rank) > 1:
				still.append("%d %s (values %s .. %s)" % [int(asp.affix), String(ar.name), str(ar.lows), str(ar.highs)])
			if ranked.is_empty():
				ranked = ar
		elif String(ar.text_min) != String(ar.text_max):
			bad = "%d does not ask for the rank and reads differently" % int(asp.affix)
		elif flat_power.is_empty():
			flat_power = ar
	items.owner = owner_before
	say("%s  powers by rank: %d powers counted, %d ask for their rank; %d texts name none of the affix's values; %d name one and read the same at both ranks%s" % [
		"ok  " if bad == "" and asking > 0 and still.size() * 20 < asking else "FAIL", counted, asking, unnamed, still.size(), "" if bad == "" else "; " + bad])
	for line in still:
		say("        reads the same: " + String(line))
		say("            its text: " + String(s.text(int(String(line).get_slice(" ", 0)), "Desc")))
	say("        the codex's own wording: %d powers have one, %d of them read differently from the line on a thing" % [own_words, other_words])
	if not codex_seen.is_empty():
		say("          on a thing: %s\n          in the codex: %s" % [String(codex_seen.text), String(codex_seen.codex_text)])
	if not ranked.is_empty():
		say("        %s, ranks %s, highest %d (%s)\n          rank 1: %s\n          highest: %s\n          range: %s" % [String(ranked.name), str(ranked.ranks),
			int(ranked.max_rank), String(ranked.max_rank_by), String(ranked.text_min), String(ranked.text_max), String(ranked.text)])
		# with a thing: the place of its quality modifier in the list (HYPOTHESIS), 0 there = the greatest
		var with_thing: Dictionary = items.aspect_ranks(int(ranked.sno), {"quality_modifier": 1, "power": 800})
		var want := int(ranked.ranks[1]) if int(ranked.ranks[1]) > 0 else int(ranked.max_rank)
		say("%s  with a thing of quality modifier 1 the highest rank is %d (%s)" % ["ok  " if int(with_thing.max_rank) == want else "FAIL", int(with_thing.max_rank), String(with_thing.max_rank_by)])
	say("%s  a record that is no power gives nothing" % ("ok  " if items.aspect_ranks(int(items._pool[0].sno)).is_empty() else "FAIL"))

	# the hero's numbers the texts ask for ("Owner.<attribute>"): every name in the texts of all
	# affix records (Desc, CodexDesc), and whether a formula with it counts when the hero's
	# numbers are owner_numbers() of a weapon held
	var held_weapon: Dictionary = {}
	for n in 60:
		var cand: Dictionary = items.drop(40, {"rarity": 4}, int(playing[0]), 12000 + n)
		if held_weapon.is_empty() and items.weapon_hit(cand).y > 0.0:
			held_weapon = cand
	var numbers: Dictionary = items.owner_numbers([held_weapon], held_weapon)
	say("%s  the hero's numbers of a weapon held (%s): least %s, most adds %s; %d numbers in all" % [
		"ok  " if not held_weapon.is_empty() and float(numbers.get("Weapon_Damage_Min_Total", 0.0)) > 0.0 and float(numbers.get("Weapon_Damage_Delta_Total", 0.0)) > 0.0 else "FAIL",
		String(held_weapon.get("name", "?")), str(numbers.get("Weapon_Damage_Min_Total")), str(numbers.get("Weapon_Damage_Delta_Total")), numbers.size()])
	# the core numbers' totals by the attribute table's formula: 10 of the hero's own, lines of
	# +5, +2 to all, +10% and +20% to all: (10 + 5 + 2) * 1.3; without his own numbers: unknown
	var line_of := func(an, v): return {"attributes": [an], "values": [v]}
	for core_name in ["Strength", "Intelligence", "Willpower", "Dexterity"]:
		var made := {"affixes": [line_of.call(core_name, 5.0), line_of.call("Plus_All_Stats", 2.0),
			line_of.call(core_name + "_Percent_Bonus", 0.1), line_of.call("All_Stats_Percent_Bonus", 0.2)]}
		var totals: Dictionary = items.owner_numbers([made], {}, Vector2.ZERO, {core_name: 10.0})
		var got_total := float(totals.get(core_name + "_Total", -1.0))
		say("%s  %s_Total by the table's formula: %s (22.1 expected); not counted when the hero's own is not given: %s" % [
			"ok  " if absf(got_total - 22.1) < 0.001 and not items.owner_numbers([made], {}).has(core_name + "_Total") else "FAIL",
			core_name, str(got_total), str(not items.owner_numbers([made], {}).has(core_name + "_Total"))])
	var asked_names := {}
	var owner_rx := RegEx.create_from_string("Owner\\.[A-Za-z_0-9]+(?:#[A-Za-z_0-9]+)?")
	for en in s.toc_entries(104):
		for label in ["Desc", "CodexDesc"]:
			var tx := String(s.text(int(en.id), label))
			if tx.contains("Owner."):
				for m in owner_rx.search_all(tx):
					asked_names[m.get_string()] = int(asked_names.get(m.get_string(), 0)) + 1
	var owner_was: Dictionary = items.owner
	items.owner = numbers
	var asked_sorted: Array = asked_names.keys()
	asked_sorted.sort()
	for nm in asked_sorted:
		var got = items._eval(String(nm), 100, 0.5, null, items._owner_vars({}))
		say("        %-70s in %4d texts: %s" % [String(nm), int(asked_names[nm]), ("counted, " + str(got)) if got != null else "NOT counted"])
	say("%s  what a hero starts with and no record gives stays unknown (Crit_Percent_Base)" % (
		"ok  " if items._eval("Owner.Crit_Percent_Base", 100, 0.5, null, items._owner_vars({})) == null else "FAIL"))
	items.owner = owner_was
	say("        (%d names of the hero's numbers in the affixes' texts)" % asked_sorted.size())

	# the adjective beside a type's name stands in the noun's own form: the mark of the type's
	# raw text ("[fs]...") picks the part of the quality's raw text after the same mark. In a
	# language without marks there is nothing to pick and the quality reads as its only text.
	var mark_rx := RegEx.create_from_string("\\[(ms|fs|ns|p|mp|fp|np|m|f|n)\\]([^\\[]*)")
	var quality_keys := ["Normal", "Magic", "Rare", "Legendary", "Unique", "Mythic", "Set"]
	var form_seen := {}       # mark -> how many things
	var form_bad := ""
	for n in 240:
		var made_thing: Dictionary = items.drop(40, {"rarity": 4}, int(playing[n % playing.size()]), 15000 + n)
		if made_thing.is_empty() or (made_thing.slots as Array).is_empty():
			continue
		var noun: Array = mark_rx.search_all(String(s.text(int(made_thing.type), "Name")))
		var mark := String(noun[0].get_string(1)) if noun.size() == 1 else ""
		var raw := String(s.text(items.TEXT_QUALITY, quality_keys[int(made_thing.quality)]))
		var want := ""
		for part in mark_rx.search_all(raw):
			if part.get_string(1) == mark or want == "":
				want = part.get_string(2)
		if want == "":
			want = raw
		if String(made_thing.quality_name) != want:
			form_bad = "%s of type %s [%s]: \"%s\", not \"%s\"" % [made_thing.name, made_thing.type_name, mark, made_thing.quality_name, want]
		if not form_seen.has(mark):
			say("        [%s] %s: %s %s" % [mark, String(made_thing.name), String(made_thing.quality_name), String(made_thing.type_name)])
		form_seen[mark] = int(form_seen.get(mark, 0)) + 1
	say("%s  a quality stands in the form of the type's name: %s%s" % ["ok  " if form_bad == "" and not form_seen.is_empty() else "FAIL", str(form_seen), "" if form_bad == "" else "; " + form_bad])

	# the names of magic and rare things: the adjective stands in the form of its own noun, the
	# item's name of a magic thing and the item's text of a rare one, whose name has one text of
	# the item's lists and one of an affix's. Where the language has marks, feminine and plural
	# nouns are met too.
	var one_mark := func(text: String) -> String:
		var marks_in: Array = mark_rx.search_all(text)
		return String(marks_in[0].get_string(1)) if marks_in.size() == 1 else ""
	var in_form := func(text: String, form: String) -> String:
		var marks_in: Array = mark_rx.search_all(text)
		for part in marks_in:
			if part.get_string(1) == form:
				return part.get_string(2)
		return marks_in[0].get_string(2) if not marks_in.is_empty() else text
	for named_quality in [items.QUALITY_MAGIC, items.QUALITY_RARE]:
		var name_forms := {}     # the noun's mark -> how many names
		var name_bad := ""
		var marked := false      # the language has marks at all
		for n in 240:
			var base_thing: Dictionary = items.drop(40, {"rarity": 4}, int(playing[n % playing.size()]), 15000 + n)
			if base_thing.is_empty() or not (named_quality in items.item(int(base_thing.sno)).qualities):
				continue
			var named: Dictionary = items.roll(int(base_thing.sno), 40, 16000 + n, named_quality)
			var name_parts: Dictionary = named.get("name_parts", {})
			if not name_parts.has("prefix"):
				continue
			var first := ""
			var second := ""
			var noun_mark := ""
			if named_quality == items.QUALITY_MAGIC:
				var plain := String(s.text(int(named.sno), "Name"))
				first = String(s.text(int(name_parts.prefix.affix), "Name_Prefix"))
				noun_mark = one_mark.call(plain)
				if noun_mark == "":
					noun_mark = one_mark.call(String(s.text(int(named.type), "Name")))
				second = in_form.call(plain, "")
			else:
				first = String(s.text(int(name_parts.prefix.list), String(name_parts.prefix.label)))
				second = String(s.text(int(name_parts.suffix.list), String(name_parts.suffix.label)))
				var own_texts := 0
				for side in [["prefix", "snoRareNamePrefixStringList"], ["suffix", "snoRareNameSuffixStringList"]]:
					if items._ref(named.record.get(side[1])) == int(name_parts[side[0]].list):
						own_texts += 1
				if own_texts != 1:
					name_bad = "%s has %d texts of the item's lists" % [named.name, own_texts]
				noun_mark = one_mark.call(second) if one_mark.call(second) != "" else one_mark.call(first)
				second = in_form.call(second, "")
			marked = marked or noun_mark != ""
			var wanted_name: String = (String(in_form.call(first, noun_mark)) + " " + second).strip_edges().replace("  ", " ")   # some texts hold two spaces
			if not String(named.name).begins_with(wanted_name):
				name_bad = "\"%s\", not \"%s\" [%s]" % [named.name, wanted_name, noun_mark]
			if int(name_forms.get(noun_mark, 0)) < 2:
				say("        quality %d [%s] %s" % [named_quality, noun_mark, named.name])
			name_forms[noun_mark] = int(name_forms.get(noun_mark, 0)) + 1
		var all_met: bool = not name_forms.is_empty() and (not marked or (name_forms.has("fs") and name_forms.has("p")))
		say("%s  names of quality %d stand in their noun's form: %s%s" % ["ok  " if name_bad == "" and all_met else "FAIL", named_quality, str(name_forms), "" if name_bad == "" else "; " + name_bad])

	t0 = Time.get_ticks_msec()
	for en in s.toc_entries(items.GROUP_CLASSES):
		var cls := int(en.id)
		if items.class_index(cls) < 0:
			continue
		# the class's name is the game's own text (General list, "PlayerClass<record's name>"),
		# in both forms, not the record's name
		var rec := String(s.sno_info(cls).get("name", ""))
		var listed := String(s.text(items.TEXT_GENERAL, "PlayerClass" + rec))
		var he := String(items.class_name_of(cls, false))
		var she := String(items.class_name_of(cls, true))
		say("%s  class name of %s: \"%s\" / \"%s\" (list text \"%s\")" % [
			"ok  " if listed != "" and he != "" and she != "" and not he.contains("|") and not she.contains("|") else "FAIL", rec, he, she, listed])
		say("\n===== %s (%d, class %d) starts with:" % [items.class_name_of(cls), cls, items.class_index(cls)])
		for st in items.starting_items(cls):
			show(items.roll(int(st.sno), 1, 1), "slot " + String(st.slot))
	say("\n(starting items of all classes in %d ms, the item index included)" % (Time.get_ticks_msec() - t0))

	say("\n===== the potion of the globals")
	for p in items._global(items.GLOBAL_POTIONS).get("arHealthPotions", []):
		show(items.roll(items._ref(p.get("snoPotionItem")), 1, 1), "")

	for i in range(from, a.size()):
		var sno := int(a[i])
		var d: Dictionary = items.item(sno)
		if d.is_empty():
			say("\n%d: no item" % sno)
			continue
		say("\n===== %d as its record describes it" % sno)
		show(d, "")
		say("\n===== %d rolled at level 1 and at level 30 (seed 7)" % sno)
		show(items.roll(sno, 1, 7), "")
		show(items.roll(sno, 30, 7), "")
		t0 = Time.get_ticks_msec()
		var found := {}
		for other in items.items_of_type(int(d.type)):
			var o: Dictionary = items.item(int(other))
			for q in [items.QUALITY_RARE, items.QUALITY_LEGENDARY, items.QUALITY_UNIQUE]:
				if not found.has(q) and o.qualities.has(q) and (o.classes as Array).size() > 0:
					found[q] = int(other)
			if found.size() == 3:
				break
		for q in found:
			say("\n===== type %s: %s, level 30, seed 7" % [d.type_name, items.quality_name(q)])
			var inst: Dictionary = items.roll(int(found[q]), 30, 7, q)
			show(inst, "")
			var again: Dictionary = items.roll(int(found[q]), 30, 7, q)
			say("  same seed gives the same item: %s; another seed differs: %s" % [
				str(items.tooltip_text(inst) == items.tooltip_text(again)),
				str(items.tooltip_text(inst) != items.tooltip_text(items.roll(int(found[q]), 30, 8, q)))])
	var f := FileAccess.open("user://items_check.txt", FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(out))
		f.close()
		print("written: ", ProjectSettings.globalize_path("user://items_check.txt"))
	quit(0)


func say(line: String) -> void:
	out.append(line)
	print(line)


func show(d: Dictionary, note: String) -> void:
	if d.is_empty():
		say("  (no item)")
		return
	var ic: Dictionary = d.get("icon", {})
	say("--- %d %s | type %d %s | kind %s | slot '%s' %s%s | quality %d %s of %s | classes %s | stack %d | size %s | value %d (buy %d) | icon %s %s" % [
		int(d.sno), d.name, int(d.type), d.type_name, d.kind, d.slot, str(d.slots), " two-handed" if d.two_handed else "",
		int(d.quality), d.quality_name, str(d.qualities), str(d.classes), int(d.stack), str(d.size), int(d.value), int(d.buy_value),
		("texture %d frame %d" % [int(ic.texture), int(ic.frame)]) if ic.has("texture") else str(ic), note])
	say("    level %s power %d base %s" % [str(d.get("level", "-")), int(d.get("power", 0)), str(d.base)])
	for e in d.affixes:
		say("    affix %d %s [%s] value %s (%s .. %s): %s" % [int(e.sno), e.name, e.kind, str(e.value), str(e.min), str(e.max), e.text])
	for l in items.tooltip(d):
		say("  | " + (String(l.text) if l.kind != "separator" else "--------") + ("   <" + l.kind + ">" if l.kind != "separator" else ""))
