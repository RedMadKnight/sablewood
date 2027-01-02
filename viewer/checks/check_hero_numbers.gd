# A check of the statistics window: its rows' values against the fight's own (viewer/hero_numbers.gd) and the window (ui_hero_numbers.gd).
#
#   Godot --headless --path <repo> res://viewer/checks/check_hero_numbers.tscn -- <game dir> <definitions.json> [left]
# `left` prints the rows left out, for docs/11_ui.md.
extends Node

const HeroNumbers = preload("res://viewer/hero_numbers.gd")
const HeroResource = preload("res://viewer/hero_resource.gd")
const HeroEffects = preload("res://viewer/hero_effects.gd")
const UiDialog = preload("res://viewer/ui_dialog.gd")
const GameText = preload("res://viewer/game_text.gd")
const FIGHT := ["stats", "combat", "hero_resource", "skill_stacks", "hero", "summons", "states", "stagger", "hero_guard", "power_events", "traits", "hero_effects", "hero_states", "skill_zones"]

var passed := 0
var failed := 0


func _say(good: bool, what: String) -> void:
	if good:
		passed += 1
	else:
		failed += 1
	print("check: %s: %s" % ["ok" if good else "FAIL", what])


func _near(a, b, what: String) -> void:
	_say(a != null and absf(float(a) - float(b)) <= 1e-4 * maxf(1.0, absf(float(b))), "%s: %s, the fight %s" % [what, a, b])


static func _line(names: Array, values: Array, params: Array) -> Dictionary:
	return {"attributes": names, "values": values, "params": params}


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check: FAIL: the game cannot be opened")
		get_tree().quit(2)
		return
	s.set_locale("plpl")
	Game.storage = s

	# the names counted are names the fight's scripts read
	var source := ""
	for f in FIGHT:
		source += FileAccess.get_file_as_string("res://viewer/%s.gd" % f)
	var fight = load("res://viewer/stats.gd").new(s)
	var inside := {}      # what the formulas of the whole numbers the fight asks for are made of
	for n in HeroNumbers.COUNTED:
		if String(n).ends_with("_Total"):
			for t in RegEx.create_from_string("[A-Z][A-Za-z0-9_]+").search_all(String(fight._attribute_row(n).get("formula", ""))):
				inside[t.get_string()] = true
	var strange := []
	for c: String in HeroNumbers.COUNTED:
		var made := (c.begins_with("Multiplicative_") and source.contains('"%s"' % c.trim_prefix("Multiplicative_"))) \
			or (c.ends_with("_Total") and source.contains('"_Total"') and c.trim_suffix("_Total") in HeroNumbers.CORE)
		if not made and not inside.has(c) and not source.contains('"%s"' % c):
			strange.append(c)
	_say(strange.is_empty(), "every counted name is one the fight reads %s" % str(strange))

	var items = load("res://viewer/items.gd").new(s)
	var shown := {}
	var all := {}
	var group_of := {}
	var n := 0
	for g in HeroNumbers.entries(s):
		for e in g.arEntries:
			all[HeroNumbers._id(e)] = true
			group_of[HeroNumbers._id(e)] = n
		n += 1
	_say(all.size() == 306 and n == HeroNumbers.GROUPS.size(), "%d rows in %d groups" % [all.size(), n])
	var inv
	var numbers
	for en in s.toc_entries(74):
		var cls := int(en.id)
		if items.class_index(cls) < 0:
			continue
		inv = load("res://viewer/inventory.gd").new(s, items, cls, 20)
		inv.fill_starting(1)
		_wear(inv, fight, cls, [])
		numbers = HeroNumbers.new(s, inv)
		var rows := 0
		for g in numbers.groups(true):
			for r in g.rows:
				shown[r.id] = true
				rows += 1
				if String(r.tip).contains("{s") or String(r.name).contains("{") or String(r.value) == "" or String(r.tip) == "":
					_say(false, "%s: %d %s = %s: %s" % [en.name, r.id, r.name, r.value, r.tip])
		var now: Array = numbers.groups()
		print("  %s: %d rows, %d of them shown: %s" % [en.name, rows, now.reduce(func(a, g): return a + g.rows.size(), 0),
			", ".join(now.filter(func(g): return g.title != "Waluta").map(func(g): return "%s [%s]" % [g.title, ", ".join(g.rows.map(func(r): return "%s %s" % [GameText.plain(r.name), r.value]))]))])
	_say(shown.size() > 150, "%d of the rows can be shown to some class" % shown.size())
	if args.has("left"):
		for id in all:
			if not shown.has(id):
				print("  left out: %d %d %s" % [group_of[id], id, GameText.plain(String(s.text(HeroNumbers.TEXTS, "%d_name" % id)))])

	# a thing with known lines on the last class: each row against the fight's own number
	var level: int = inv.level
	var core_tag := UiDialog.name_hash("Skill_Primary_Core")
	_wear(inv, fight, inv.class_sno, [{"base": {"armor": 100}, "affixes": [_line(["Crit_Percent_Bonus"], [0.1], [-1]), _line(["Damage_Type_Percent_Bonus"], [0.2], [1]),
		_line(["NonPhysical_Damage_Percent_Bonus"], [0.1], [-1]), _line(["Attack_Speed_Percent_Bonus"], [0.15], [-1]), _line(["Resistance_Bonus"], [200.0], [1]),
		_line(["Damage_Percent_Bonus_Per_Skill_Tag"], [0.3], [core_tag]), _line(["Dodge_Chance_Bonus"], [0.05], [-1]), _line(["Damage_Percent_Bonus_Vs_CC_Target"], [0.25], [2]),
		_line(["Resource_Cost_Reduction_Percent_All"], [0.08], [-1]), _line(["Strength"], [50.0], [-1])]}])
	_near(numbers.value("PlayerHealthMax()"), fight.hero_life(level), "life")
	_near(numbers.value("ComputeCritChance()"), fight.crit_chance({}), "critical chance")
	_near(numbers.value("(1 + Damage_Type_Percent_Bonus#Fire + NonPhysical_Damage_Percent_Bonus) * (1+Multiplicative_Damage_Type_Percent_Bonus#Fire) - 1"), 0.3, "fire")
	_near(numbers.value("Damage_Percent_Bonus_Per_Skill_Tag#Skill_Primary_Core"), 0.3, "a tag")
	_near(numbers.value("Damage_Percent_Bonus_Vs_CC_Target#Stun"), 0.25, "the stunned")
	_near(numbers.value("(1.0+Weapon_Speed_Percent_Bonus-Weapon_Speed_Percent_Reduction) * (1.0+Min(1,Attack_Speed_Percent_Bonus-Attack_Speed_Percent_Reduction)+Min(1,Cast_Speed_Percent_Temp_Bonus-Cast_Speed_Percent_Temp_Reduction))"),
		fight.attacks_per_second({}), "attacks a second")
	_near(numbers.value("1 - (1 - ComputeResistanceDamageReduction(1)) * (1 - ComputeArmorDamageReduction())"), 1.0 - fight.let_through(level, 1), "what armour and resistance take of fire")
	_near(numbers.value("GetToughness(1)"), fight.hero_life(level) / fight.let_through(level, 1), "toughness against fire")
	_near(numbers.value("Min(1,(Cannot_Dodge > 0) ? 0 : Dodge_Chance_Bonus*(1-Dodge_Chance_Reduction_Percent)+Dodge_Chance_Bonus_Additive+Core_Stat_Dodge_Chance_Bonus)"), fight.dodge_chance(level), "dodge")
	_near(numbers.value("UIPrimaryResourceCostReductionPercent()"), 0.08, "the cost")
	_near(numbers.value("Floor(Strength_Total#NONE)"), floorf(fight._number("Strength_Total", level)), "strength")
	_near(numbers.value("Strength_Total - Core_Stats_Bonus_Strength - Strength_Core"), fight._number("Strength_Total", level) - float(fight.core.Strength), "strength by things")
	_near(numbers.value("UIPrimaryResourceMax()"), HeroResource.most(fight, numbers._resource("tPrimaryResource"), level), "the resource")
	_say(numbers.value("Barrier_Bonus_Percent") == null and numbers.value("min(1, AoE_Size_Bonus_Per_Power#Barbarian_Leap)") == null, "what is not reckoned has no value")
	_wear(inv, fight, inv.class_sno, [{"base": {}, "affixes": [_line(["Pet_Health_Bonus_Percent"], [0.2], [-1]), _line(["Pet_Armor_Bonus_Percent"], [0.1], [-1]),
		_line(["NecroArmy_Pet_Type_Health_Bonus_Pct"], [0.3], [2]), _line(["NecroArmy_Pet_Type_Inherit_Thorns_Bonus_Pct"], [0.25], [0]), _line(["Thorns_Flat"], [100.0], [-1]),
		_line(["Werebear_Armor_Percent"], [0.15], [-1]), _line(["Damage_Percent_Bonus_Per_Shapeshift_Form"], [0.12], [1]), _line(["Damage_Percent_Bonus_While_Affected_By_Power"], [0.2], [fight.power_named("Barbarian_Proc_Berserk")])]}])
	var golem := {"type": -1, "unit": 2}
	_near(float(numbers.value("NecroArmy_Pet_Type_Health_Bonus_Pct#2")) + 1.0, HeroEffects.pet_life(fight, golem, 1000.0) / HeroEffects.pet_life(fight, {"type": -1, "unit": 1}, 1000.0), "the golem's life")
	_near(numbers.value("Pet_Health_Bonus_Percent"), 0.2, "the life of summoned ones")
	_near(numbers.value("NecroArmy_Pet_Type_Inherit_Thorns_Bonus_Pct#0+NecroArmy_All_Pet_Types_Inherit_Thorns_Bonus_Pct"), HeroEffects.pet_thorns(fight, {"unit": 0}, level) / HeroEffects.thorns_of(fight, level), "a warrior's thorns")
	_near(numbers.value("(1 + Damage_Percent_Bonus_Per_Shapeshift_Form#1) * (1 + Multiplicative_Damage_Percent_Bonus_Per_Shapeshift_Form#1) - 1"), 0.12, "harm as a werebear")
	_near(numbers.value("Damage_Percent_Bonus_While_Affected_By_Power#Barbarian_Proc_Berserk"), 0.2, "harm in a rage")
	_near(numbers.value("Werebear_Armor_Percent"), 0.15, "a werebear's armour")
	_say(HeroNumbers.written(0.1234, 1, true) == "12,3%" and HeroNumbers.written(1234567, 0, false, true) == "1\u00a0234\u00a0567" and HeroNumbers.written(1.5, 2, false) == "1,50" and HeroNumbers.written(-0.0001, 1, true) == "0,0%",
		"written: %s" % [[HeroNumbers.written(0.1234, 1, true), HeroNumbers.written(1234567, 0, false, true), HeroNumbers.written(1.5, 2, false), HeroNumbers.written(-0.0001, 1, true)]])
	for g in numbers.groups():
		for r in g.rows:
			if r.id in [108, 3, 58, 431, 446]:
				print("  ", r.name, " = ", r.value, " ", r.color, " | ", String(r.tip).c_escape())
	await _window(s, items, inv)
	print("check: %d ok, %d failed" % [passed, failed])
	get_tree().quit(1 if failed > 0 else 0)


func _wear(inv, fight, cls: int, more: Array) -> void:
	inv.fight = fight
	fight.wear(inv.worn_things() + more, inv.core_owns(), cls, inv.level, int(inv.weapon().get("type", 0)))
	fight.hold(inv.weapon(), inv.equipped.values())


# The window by the panel's button: it stands beside the panel, its rows below one another, a group folds.
func _window(s, items, inv) -> void:
	var ui = ClassDB.instantiate("SwUi")
	if ui == null or ui.build_frames(s) == null:
		_say(false, "the interface's pictures")
		return
	get_window().size = Vector2i(1920, 1200)
	var w = load("res://viewer/ui_inventory.gd").new()
	add_child(w)
	w.size = Vector2(1920, 1200)
	_say(w.setup(s, ui, items, inv), "the character's panel")
	w.open()
	w._clicked("MaterialsButton", null)
	var win = w.numbers_window
	for i in 600:      # while the worker reads the world of the hero's model the window waits
		if win != null and win.is_open():
			break
		await get_tree().process_frame
		win = w.numbers_window
	_say(win != null and win.is_open(), "the button opens the window")
	if win == null or not win.is_open():
		return
	var box: Rect2 = win._box.get_global_rect()
	var panel: Rect2 = w.panel.get_global_rect()
	_say(box.size.x > 400 and box.position.x < panel.position.x and box.end.x < panel.position.x + 60 and box.size.y > 1000, "it stands left of the panel: %s beside %s" % [box, panel])
	var rows := []
	for c in win._list.get_children():
		var title := c.find_child("Category_Text", true, false) as Control
		var arrow: Rect2 = c.find_child("Expand_Button", true, false).get_rect()
		_say(arrow.size == Vector2(50, 50) and c.custom_minimum_size.y > 50.0, "a group's strip: %s, %s, the arrow %s" % [title.get_rect(), c.custom_minimum_size, arrow])
		rows.append_array(c.find_child("stackpanel", true, false).get_children().filter(func(r): return r.has_meta("ui_style")))
	var tall: Array = rows.map(func(r): return r.size.y)
	_say(rows.size() > 30 and tall.min() > 20 and tall.max() < 120, "%d rows, %.0f to %.0f high, the first %s" % [rows.size(), tall.min(), tall.max(), rows[0].get_rect()])
	var over := 0
	for i in range(1, rows.size()):
		if rows[i].get_parent() == rows[i - 1].get_parent() and rows[i].position.y + 0.5 < rows[i - 1].position.y + rows[i - 1].size.y:
			over += 1
	_say(over == 0, "no row lies over another (%d)" % over)
	var first: Control = rows[0]
	first.mouse_entered.emit()
	_say(w._tip.visible and w._tip_box.get_child_count() > 1, "a row's words: %s" % (w._tip_box.get_child(0) as RichTextLabel).get_parsed_text())
	first.mouse_exited.emit()
	_say(not w._tip.visible, "and they go")
	var all := rows.size()
	win._shut[String(win.numbers.groups()[0].title)] = true
	win._fill()
	var left: int = win._list.get_children().filter(func(c): return c.find_child("stackpanel", true, false).visible).size()
	_say(left == win._list.get_child_count() - 1 and all > 0, "a group folds")
	# the other tab: the materials he has, by the kinds of the game's table
	inv.add_currency(14, 1200)                                  # iron by its currency
	inv.add_currency(442084, 34)                                # and by its item
	inv.add_currency(38, 7)
	for i in 3:
		await get_tree().process_frame
	_say((win._box.find_child("new_icon_materials", true, false) as Control).visible, "the tab tells of new ones")
	win._box.find_child("Materials_Radio", true, false).pressed.emit()
	for i in 600:
		if win._mats.get_child_count() > 0:
			break
		await get_tree().process_frame
	var kinds: Array = win._mats.get_children().map(func(c): return (c.find_child("Category_Text", true, false)).get_rect())
	var mats := []
	for c in win._mats.get_children():
		mats.append_array(c.find_child("stackpanel", true, false).get_children().filter(func(r): return r.has_meta("ui_style")))
	print("  materials: ", load("res://viewer/materials.gd").groups(s, items, inv.currencies), " ", kinds, " ", mats.map(func(r): return r.get_rect()))
	_say(win._mats.get_child_count() == 2 and mats.size() == 2, "two kinds, a material in each")
	_say(mats.all(func(r): return r.size.y >= 60 and r.size.x > 200 and r.find_child("Materials_New_Icon", true, false).visible), "their rows have a size, and are new")
	_say(load("res://viewer/materials.gd").groups(s, items, inv.currencies)[0].rows[0].count == 1234, "picked up ones and given ones are one number")
	_say(not (win._list.get_parent().get_parent() as Control).visible and win._box.find_child("Mats_Container", true, false).visible, "the statistics made room")
	mats[0].find_child("Material_Entry_BG", true, false).mouse_entered.emit()
	for i in 600:
		if w._tip.visible:
			break
		await get_tree().process_frame
	_say(w._tip.visible and (w._tip_box.get_child(0) as RichTextLabel).get_parsed_text().contains("żelaza"), "a material's tooltip: %s" % (w._tip_box.get_child(0) as RichTextLabel).get_parsed_text())
	win._box.find_child("Stats_Radio", true, false).pressed.emit()
	_say((win._list.get_parent().get_parent() as Control).visible and win._new.is_empty(), "and back")
	w.close()
	_say(not win.is_open(), "it goes with the panel")
