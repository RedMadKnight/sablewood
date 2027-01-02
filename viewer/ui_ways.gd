# Where a hero chooses what his class has of its own beside the druid's boons (class_ways.gd groups): on the class's page (ui_panel_page.gd), a
# sorcerer's enchantments on the page of the skills, for that class has no page of its own.
# From the records: what there is to choose, from which level, how many; an option's picture (hIconNormal, a servant's the one of the skill that raises it)
#   and name, and what it does, told by ui_skill_tip.gd.
# OURS: the look and the place of it: rows of pictures over the page's lower left corner, for the game's own dialogs build these lists in code
#   (WeaponExpertise, NecromancerMechanic, PaladinMechanic, WarlockMechanic, SpiritbornMechanic); the rows' headings (rule class.way_names).
# NOT DONE: the game's own controls of those dialogs, their effects and sounds.
extends RefCounted

const ClassWays = preload("res://viewer/class_ways.gd")
const PowerLines = preload("res://viewer/power_lines.gd")
const GameText = preload("res://viewer/game_text.gd")
const Rules = preload("res://viewer/rules.gd")
const PICTURE := Vector2(44, 44)
const NAME := "class_ways"
const UNITS := ["Warrior", "Mage", "Golem"]      # as the labels of the list NecromancerArmy name the three ("MageSpec2_Label")
const GOLD := Color(0.93, 0.76, 0.35)


## On the worker, for the class of record `cls`: {record, enchants, pictures: {id: Texture2D}, names: {id: String}}; {} for a class with nothing to choose.
static func read(kit, storage, cls: int) -> Dictionary:
	var c = JSON.parse_string(storage.record_json(cls)) if cls > 0 else null
	if not (c is Dictionary):
		return {}
	var enchants: Array = PowerLines.ways(storage).enchants.get(cls, [])
	if ClassWays.groups(c, enchants).is_empty():
		return {}
	var out := {"record": c, "enchants": enchants, "pictures": {}, "names": {}}
	for id in ClassWays.all_powers(c, enchants):
		_know(kit, storage, id, id, out)
	for e in enchants:      # an enchantment is known by its skill
		_know(kit, storage, int(e[0]), int(e[1]), out)
	var d = c.get("tNecroData")
	var units := ClassWays._list(d.get("arNecroArmyUnitTypes")) if d is Dictionary else []
	for u in units.size():
		var kinds := ClassWays._list(units[u].get("arSpecializations"))
		for k in kinds.size():
			var id := ClassWays._sno(kinds[k].get("snoActor"))
			if id > 0:
				_know(kit, storage, ClassWays._sno(units[u].get("snoSkillBarPower")), id, out)
				_name_by(storage, "NecromancerArmy", GameText.token_hash("%sSpec%d_Label" % [UNITS[u], k + 1]), id, out)
	d = c.get("tPaladinData")
	for e in ClassWays._list(d.get("arOathData")) if d is Dictionary else []:      # (hTitle: a label's hash in the list PaladinOath)
		_name_by(storage, "PaladinOath", int(e.get("hTitle", 0)), ClassWays._sno(e.get("snoOathPassivePower")), out)
	d = c.get("tSpiritbornData")
	for e in ClassWays._list(d.get("arSpiritInfo")) if d is Dictionary else []:      # (a spirit's tag of its skills is its name)
		var of := ClassWays._list(e.get("arTypeSpecificData"))
		for t in of[0].get("arSpiritSkillTags", []) if not of.is_empty() and of[0].get("arSpiritSkillTags") is Array else []:
			for o in of:
				_name_by(storage, "SkillTags", String(t).hex_to_int() if t is String else int(t), ClassWays._sno(o.get("snoPassivePower")), out)
				if kit != null and e.get("hSpiritIcon") is Dictionary:
					out.pictures[ClassWays._sno(o.get("snoPassivePower"))] = kit.dlg.image(int(e.hSpiritIcon.get("hImageHandle", 0)))
	GameText.font_colors(storage)
	return out


static func _name_by(storage, list: String, label: int, id: int, out: Dictionary) -> void:
	for e in storage.toc_entries(42):
		if String(e.name) == list:
			var t: Dictionary = storage.texts(int(e.id))
			for k in t:
				if GameText.token_hash(String(k)) == label or GameText.token_hash(String(k).trim_suffix("_TagName")) == label:
					out.names[id] = GameText.plain(String(t[k]))


static func _know(kit, storage, power: int, id: int, out: Dictionary) -> void:
	var p = JSON.parse_string(storage.record_json(power)) if power > 0 else null
	if p is Dictionary and int(p.get("hIconNormal", 0)) != 0 and kit != null:
		out.pictures[id] = kit.dlg.image(int(p.hIconNormal))
	var name := GameText.plain(PowerLines._labelled(storage.texts(power), "name"))
	if name != "" or not out.names.has(id):
		out.names[id] = name


static func _title(key: String) -> String:
	for w in Rules.text("class.way_names", "").split(",", false):
		if w.get_slice("=", 0).strip_edges() == key:
			return w.get_slice("=", 1).strip_edges()
	return key


## Shows the rows over `page` for a hero of `level`; `of_skills`: this is the page of the skills.
static func show(page: Control, data: Dictionary, skills, level: int, of_skills: bool) -> void:
	var was := page.get_node_or_null(NAME)
	if was != null:
		page.remove_child(was)
		was.queue_free()
	if data.is_empty() or skills == null or not Rules.flag("class.ways", true):
		return
	var groups: Array = ClassWays.groups(data.record, data.enchants, skills.ways).filter(func(g): return (g.key == "enchant") == of_skills)
	if groups.is_empty():
		return
	var box := PanelContainer.new()
	box.name = NAME
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.03, 0.03, 0.04, 0.85)
	back.border_color = Color(0.35, 0.3, 0.22)
	back.set_border_width_all(1)
	back.set_content_margin_all(8)
	box.add_theme_stylebox_override("panel", back)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 4)
	box.add_child(rows)
	for g in groups:
		var held: Array = skills.ways.get(g.key, [])
		var title := Label.new()
		title.text = "%s (%d/%d)%s" % [_title(String(g.key)), held.size(), (g.places as Array).filter(func(l): return level >= int(l)).size(), "" if level >= int(g.level) else "  -  %d" % int(g.level)]
		title.add_theme_font_size_override("font_size", 14)
		rows.add_child(title)
		var row := HFlowContainer.new()
		row.custom_minimum_size.x = Rules.num("class.ways_wide", 440.0)
		rows.add_child(row)
		for o in g.options:
			row.add_child(_button(data, g, o, skills, level, int(o.id) in held))
	page.add_child(box)
	box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	box.offset_left = 24
	box.offset_bottom = -24
	box.offset_top = -24


static func _button(data: Dictionary, g: Dictionary, o: Dictionary, skills, level: int, chosen: bool) -> Button:
	var b := Button.new()
	var open: bool = level >= int(g.level) and level >= int(o.level)
	b.custom_minimum_size = PICTURE
	b.focus_mode = Control.FOCUS_NONE
	b.disabled = not open
	b.icon = data.pictures.get(int(o.id))
	b.expand_icon = true
	if b.icon == null or int(o.power) <= 0:
		b.text = String(data.names.get(int(o.id), ""))
		b.add_theme_font_size_override("font_size", 12)
	if int(o.power) > 0:
		b.set_meta("boon", int(o.power))      # (ui_skill_tip.gd tells what it does)
	var look := StyleBoxFlat.new()
	look.bg_color = Color(0.1, 0.1, 0.1)
	look.border_color = GOLD if chosen else Color(0.3, 0.3, 0.3)
	look.set_border_width_all(3 if chosen else 1)
	look.set_content_margin_all(3)
	for s in ["normal", "hover", "pressed", "disabled"]:
		b.add_theme_stylebox_override(s, look)
	b.modulate = Color.WHITE if open else Color(0.45, 0.45, 0.45)
	var room := maxi(1, (g.places as Array).filter(func(l): return level >= int(l)).size())
	b.pressed.connect(func(): skills.pick_way.call_deferred(String(g.key), int(o.id), room))      # (the row is made anew by it)
	return b
