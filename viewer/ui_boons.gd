# The page of the druid's boons: the dialog DruidSkill_AssignmentPanel (978824) built by ui_panel_page.gd, filled and made to answer here.
#
# From the records: the page itself; the class record's boons (class_ways.gd boons), a spirit's in the slots Progres_MinorSlot_1..4 of the
#   control Spirit_<name> its reputation is named by (DruidSpirit_Deer_Reputation: Spirit_Deer), slot n the boon of standing n; a power's
#   picture (hIconNormal); the slot's states (MinorSkill_Locked, _Unlocked, _Equipped); the texts of DruidSpirit_Panel (670186):
#   "Choose an unlocked boon to activate its effect", one of each spirit, one more of the spirit bonded with, which is pointed at by the
#   starting node (BondingInfo_Unlocked).
# OURS: nothing is offered to the spirits (their offerings and standing are the server's): every boon is open from the record's level on
#   (rule class.boons_open), and the bond with them. {s1} of the bonded text is "how many of one" (HYPOTHESIS).
# NOT DONE: the progress bars of the standing, the effects of a boon unlocked, the page at the spirits' own altar (DruidSpirit_Panel).
extends RefCounted

const ClassWays = preload("res://viewer/class_ways.gd")
const GameText = preload("res://viewer/game_text.gd")
const Rules = preload("res://viewer/rules.gd")
const TEXTS := 670186
const STACK := "Spirit_Progress_Stack"
const SLOT := "Progres_MinorSlot_%d"
const ROOT := "Progress_Starting_Point"
const PICTURE := "boon_picture"


## On the worker, for the class of record `cls`: {boons, names, pictures, texts}; {} for a class without any.
static func read(kit, storage, cls: int) -> Dictionary:
	var c = JSON.parse_string(storage.record_json(cls))
	var of := ClassWays.boons(c) if c is Dictionary else {}
	if of.is_empty():
		return {}
	var out := {"boons": of, "pictures": {}, "texts": {}}
	for b in of.powers:
		var p = JSON.parse_string(storage.record_json(int(b.power)))
		if p is Dictionary and int(p.get("hIconNormal", 0)) != 0:
			out.pictures[int(b.power)] = kit.dlg.image(int(p.hIconNormal))
	for l in ["CurrentBond", "Spirit_None", "BondingInfo_Unlocked", "BondingInfo_Active_Panel", "Spirit_Snake", "Spirit_Wolf", "Spirit_Eagle", "Spirit_Deer"]:
		out.texts[l] = String(storage.text(TEXTS, l))
	GameText.font_colors(storage)
	return out


static func _spirit_control(panel: Control, name: String) -> Control:
	var stack := panel.find_child(STACK, true, false)
	for c in stack.get_children() if stack != null else []:
		if name.contains(String(c.name)):
			return c as Control
	return null


## Makes the page's controls answer: `skills` holds what is chosen (skills.gd).
static func wire(panel: Control, data: Dictionary, skills) -> void:
	for b in data.boons.powers:
		var spirit := _spirit_control(panel, String(b.name))
		var slot := spirit.find_child(SLOT % int(b.step), true, false) as Control if spirit != null else null
		var face := slot.find_child("MinorSkill_Icon", true, false) as Control if slot != null else null
		if face == null:
			continue
		if face.get_node_or_null(PICTURE) == null and data.pictures.get(int(b.power)) != null:
			var pic := TextureRect.new()
			pic.name = PICTURE
			pic.texture = data.pictures[int(b.power)]
			pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
			face.add_child(pic)
			pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		face.set_meta("boon", int(b.power))      # (ui_skill_tip.gd tells what it does)
		_answers(face, func(): skills.pick_boon(int(b.spirit), int(b.power)))
		var root := spirit.find_child(ROOT + "_BG", true, false) as Control
		if root != null and not root.has_meta("answers"):
			_answers(root, func(): skills.pick_bond(int(b.spirit)))


# Over every sibling drawn above it, which would take the click.
static func _answers(c: Control, what: Callable) -> void:
	c.mouse_filter = Control.MOUSE_FILTER_STOP
	if c.has_meta("answers"):
		c.gui_input.disconnect(c.get_meta("answers"))
	var heard := func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			c.accept_event()
			what.call()
	c.set_meta("answers", heard)
	c.gui_input.connect(heard)
	var over: Node = c
	while over.get_parent() is Control and not String(over.name).begins_with("Spirit_"):
		for other in over.get_parent().get_children():
			if other != over and other.get_index() > over.get_index():
				for x in [other] + other.find_children("*", "Control", true, false):
					if x is Control and not (x as Control).has_meta("answers") and not (x as Control).has_meta("boon"):
						(x as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		for x in over.find_children("*", "Control", true, false):
			if x != c and not (x as Control).has_meta("answers") and not (x as Control).has_meta("boon"):
				(x as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		over = over.get_parent()


## Shows what is open, chosen and bonded for a hero of `level`.
static func show(panel: Control, data: Dictionary, skills, level: int) -> void:
	var open: bool = level >= int(data.boons.level) and Rules.flag("class.boons_open", true)
	var held: Array = skills.boon_powers()
	var bonded := ""
	for b in data.boons.powers:
		var spirit := _spirit_control(panel, String(b.name))
		var slot := spirit.find_child(SLOT % int(b.step), true, false) as Control if spirit != null else null
		if slot == null:
			continue
		for s in [["MinorSkill_Locked", not open], ["MinorSkill_Lock_Icon", not open], ["MinorSkill_Unlocked", open], ["MinorSkill_Equipped", open and int(b.power) in held], ["MinorSkill_Previewed", false]]:
			var c := slot.find_child(s[0], true, false) as Control
			if c != null:
				c.visible = s[1]
		var pic := slot.find_child(PICTURE, true, false) as CanvasItem
		if pic != null:
			pic.modulate = Color.WHITE if open else Color(0.4, 0.4, 0.4)
		var bond: bool = open and int(skills.bond) == int(b.spirit)
		for n in ["_Bond", "_Glow"]:
			var c := spirit.find_child(ROOT + n, true, false) as Control
			if c != null:
				c.visible = bond
		if bond:
			bonded = String(data.texts.get(String(spirit.name), ""))
	var said := {"CurrentBond": String(data.texts.CurrentBond).replace("{s1}", bonded if bonded != "" else String(data.texts.Spirit_None)),
		"Bonding_Info": String(data.texts.BondingInfo_Unlocked) if bonded == "" else String(data.texts.BondingInfo_Active_Panel).replace("{s1}", "%d/1" % (1 if skills.boons_of(int(skills.bond)).size() > 1 else 0))}
	for n in said:
		var l := panel.find_child(n, true, false) as Label
		if l != null and open:
			l.text = GameText.plain(said[n])
	for s in [["Locked_Text", not open], ["Lock_Icon", not open]]:
		var c := panel.find_child(s[0], true, false) as Control
		if c != null:
			c.visible = s[1]
