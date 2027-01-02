extends Control
# The mercenaries' window, of the game's dialog Mercenary (1619675): who is hired and who comes as a reinforcement (Template_MercOverviewPanel), the
# list of all (Template_MercsFlyout), and one of them (DetailOverlay): his skills' tree, his skill and its opportunity as a reinforcement, his rapport.
#   var w = UiMercenary.new(); add_child(w); w.setup(storage, ui); w.take(mercenaries); w.open([i, in the Den])
#
# From the records: the templates, their pictures and words; a portrait is MercenaryClassDefinition.hPortrait; a node's place SkillKitDefinition
#   arNodes[].vPosition, its picture the power's hIconNormal; a rank's rewards ReputationDefinition.arReputationLevelList[].arRewards.
# HYPOTHESIS: who is hired is chosen only in the Den, as the window's own words say ("Visit the Den to hire mercenaries"); his skills and the
#   reinforcement's skill anywhere. OURS: the list of all stands beside the window and has a button for each, made of the template of the
#   reinforcements' choices; the tree is shown whole, scaled to its page; the lines between the nodes (the game draws them by code, DrawHookConnectors).
# NOT USED: the effects and storyboards, the controller's prompts, the way to the Den (GoToHideout_Button: its world, Mercenary_Hideout 1472231, is
#   entered only while a quest leads there, prologue.gd _enter_fixed_or; the button waits for a way in at any time).

signal changed

const Rules = preload("res://viewer/rules.gd")
const UiDialog = preload("res://viewer/ui_dialog.gd")
const UiAchievements = preload("res://viewer/ui_achievements.gd")
const GameText = preload("res://viewer/game_text.gd")
const Paragon = preload("res://viewer/paragon.gd")
const Records = preload("res://viewer/mercenary_records.gd")
const DIALOG := 1619675
const REPUTATION := 1582768
const WORDS := 1620001
const PANEL := "Template_MercenaryPanel"
const CHOICE := "Template_Reinforcements_Selection"
const NODE := {0: "Template_MercenarySkillNode", 2: "Template_MercenaryTalentNode"}
const ROOT := "Template_MercenaryRootNode"
const REWARD := "Reward_GridItem"
const TABS := {"Tab_Skills": "TabContent_Skills", "Tab_Reinforcement": "TabContent_Reinforcement", "Tab_Reputation": "TabContent_Reputation"}
const HIDDEN := ["Controller_Stack", "GoToHideout_Button", "TabLeft", "TabRight", "MercDetailClosePrompt", "MercDetailBackPrompt", "MercDetailConfirmBtn",
	"OverlayEater", "InactiveOverlay", "GamepadCursor", "BlackScreen", "vfx_sellAll", "SkillPointsAvailableIcon",
	"Raid_Reward_List_Scrollbox", "Expandable_Objectives_Container", "Rep_HowToLarge_ContainerStack", "Reputation_Extend_Prompt", "Reputation_Extend_Button", "Legend", "Modal_Header", "Reward_List_Header"]

var who                          # mercenaries.gd
var storage
var ui
var in_den := false
var shown := -1                  # whose details are open
var tab := "Tab_Skills"
var words := {}
var choosing := "skill"          # what the reinforcements' choices are: "skill" or "when"
var things := Callable()         # an item -> {name, icon handle}; none: a reward has no picture
var wait_of := Callable()        # a skill -> its cooldown in s
var slot_power := Callable()     # slot -> the power's name on the hero's bar
var purse := Callable()          # -> [the pale marks he has, the most he can have]
var run := Callable()            # (work, done): the worker
var _building := false
var _wants := []                 # what to open when it is built: [whose, in the Den]
var _dlg: UiDialog
var _root: Control
var _box: Control
var _people: Control             # the list of all
var _nodes := {}                 # node id -> Control
var _tree_of := -1
var _facts := {}                 # power -> {name, text, icon}
var _kept := {}                  # item -> what `things` said of it
var _places := {}                # class index -> node id -> Vector2
var _record = null


func setup(p_storage, p_ui) -> void:
	storage = p_storage
	ui = p_ui
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func take(p_who) -> void:
	who = p_who
	who.changed.connect(func():
		if visible:
			_fill.call_deferred())


## Builds the window on the worker, off the tree (its pictures take seconds to unpack). Without `run`: when it is opened.
func prepare() -> void:
	if _box != null or _building or not run.is_valid() or who == null or who.book.is_empty():
		return
	_building = true
	run.call(_make, func(made):
		_building = false
		if made is Array:
			_stand(made)
			if not _wants.is_empty():
				open(_wants[0], _wants[1]))


func is_open() -> bool:
	return visible


func close() -> void:
	visible = false
	_wants = []


## `i`: whose page to show at once (-1: the overview); `den`: whether he may be hired here.
func open(i := -1, den := false) -> void:
	_wants = []
	if who == null or who.book.is_empty():
		return
	if _box == null and run.is_valid():
		_wants = [i, den]
		prepare()
		return
	if not _build():
		return
	in_den = den
	shown = i
	visible = true
	_fill()


func _at(n: String, under: Node = null):
	return (under if under != null else _box).find_child(n, true, false)


func _press(n: String, what: Callable, under: Node = null) -> void:
	var b = _at(n, under)
	if b is BaseButton:
		b.pressed.connect(what)


func _seen(n: String, on: bool, under: Node = null) -> void:
	var c = _at(n, under)
	if c is Control:
		c.visible = on


func _say(n: String, text: String, under: Node = null) -> void:
	var l = _at(n, under)
	if l is Label:
		l.visible = text != ""
		_dlg.rich_text(l, text)
	elif l is Button:
		l.visible = text != ""
		l.text = _dlg._plain(text)


func word(label: String, with := []) -> String:
	var t := String(words.get(label, ""))
	for i in with.size():
		t = t.replace("{s%d}" % (i + 1), str(with[i]))
	return t


func _build() -> bool:
	if _box == null:
		_stand(_make())
	return _box != null


# [the dialog, the panel, its words]; reads records.
func _make() -> Array:
	var d := UiDialog.new(storage, ui)
	d.linked = true
	d.templates_by_hash = true
	d.dialog = d._dialog_of(DIALOG)
	d.dialog_id = DIALOG
	d.instance_template(REWARD, "", REPUTATION).free()      # (read now: made for each rank later)
	for t in [NODE[0], NODE[2], ROOT]:
		d.instance_template(t).free()
	for c in who.book.classes:
		d.image(int(c.get("portrait", 0)))
		for n in c.tree.get("nodes", []):
			if not (n.reward as Dictionary).is_empty():
				d.image(int(facts_of(int(n.reward.power)).icon))
		_spots(int(c.index))
		if things.is_valid():
			for r in ranks_of(int(c.index)):
				for w in r.rewards:
					if int(w.type) == 3:
						_thing(int(w.item))
	return [d, d.instance_template(PANEL), storage.texts(WORDS)]


func _stand(made: Array) -> void:
	_dlg = made[0]
	words = made[2]
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_box = made[1]
	if _box == null:
		return
	_box.visible = true
	_root.add_child(_box)
	for n in HIDDEN:
		for c in _box.find_children(n, "", true, false):
			if c is Control:
				c.visible = false
	_press("ClosePanel", close)
	_press("MercDetailCloseBtn", func():
		shown = -1
		_fill.call_deferred())
	_press("UnitSelectionButton", func(): _look_at(who.hired), _at("MercType_Hire"))
	_press("UnitSelectionButton", func(): _look_at(int(who.helper.index)), _at("MercType_Reinforcement"))
	for t in TABS:
		_press(t, func():
			tab = t
			_fill.call_deferred())
	_press("Reinforcement_SkillNode", func():
		choosing = "skill"
		_fill.call_deferred())
	_press("Reinforcement_OpportunityNode", func():
		choosing = "when"
		_fill.call_deferred())
	for i in range(1, 13):
		var one = _choice(i)
		if one != null:
			_press("OptionListEntry", _chosen.bind(i - 1), one)
	_build_people()


func _choice(i: int):
	var all = _at("Reinforcements_WrapPanel")
	return all.get_node_or_null(str(i)) if all is Control else null


# The list of all: a button for each, and who is hired by a button of the window's own style.
func _build_people() -> void:
	_people = VBoxContainer.new()
	_people.add_theme_constant_override("separation", 10)
	_root.add_child(_people)
	for i in who.trees.size():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		_people.add_child(row)
		var face := TextureButton.new()
		face.name = "Face"
		face.texture_normal = _dlg.image(int(who.class_at(i).get("portrait", 0)))
		face.ignore_texture_size = true
		face.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		face.custom_minimum_size = Vector2(72, 72)
		face.pressed.connect(_look_at.bind(i))
		row.add_child(face)
		var side := VBoxContainer.new()
		row.add_child(side)
		var l := Label.new()
		l.name = "Said"
		side.add_child(l)
		var acts := HBoxContainer.new()
		side.add_child(acts)
		for what in ["Hire", "Help"]:
			var b := Button.new()
			b.name = what
			b.pressed.connect(_act.bind(i, what))
			acts.add_child(b)
		row.set_meta("index", i)


func _act(i: int, what: String) -> void:
	if not in_den:
		return
	if what == "Hire":
		who.hire(-1 if who.hired == i else i)
	else:
		who.enlist(-1 if int(who.helper.index) == i else i)
	changed.emit()


func _look_at(i: int) -> void:
	shown = i if who.open(i) else -1
	_fill.call_deferred()


func _fill() -> void:
	var k := maxf(0.01, size.y / UiDialog.DESIGN.y)
	_root.scale = Vector2(k, k)
	_overview(_at("MercType_Hire"), who.hired, "ModalTitle_HiredMercenary", "ModalTitle_NotHired", "Status_Mercenary_Hired", "StatusInfo_Hired_Active", "StatusInfo_Hire_Inactive")
	_overview(_at("MercType_Reinforcement"), int(who.helper.index), "ModalTitle_Reinforcements", "ModalTitle_ReinforcementsNotEnlisted", "Status_Reinforcement_Active", "StatusInfo_Reinforcement_Active", "StatusInfo_Reinforcement_Inactive")
	_seen("DetailOverlay", shown >= 0)
	for t in TABS:
		_seen(TABS[t], t == tab)
		var b = _at(t)
		if b is BaseButton:
			b.set_pressed_no_signal(t == tab)
	if shown >= 0:
		_say("MercDetailHeaderText", word("Mercenary_NameAndRank", [who.class_at(shown).name, who.level(shown)]))
		match tab:
			"Tab_Skills":
				_tree()
			"Tab_Reinforcement":
				_reinforcement()
			"Tab_Reputation":
				_reputation()
	if shown >= 0 and tab == "Tab_Reputation" and int(who.seen.get(shown, 0)) < who.level(shown):
		who.seen[shown] = who.level(shown)
	_news()
	_purse()
	_list()
	_lay()
	if shown >= 0 and tab == "Tab_Skills":
		_place_tree()
	if shown >= 0 and tab == "Tab_Reputation":
		_place_reputation()


# The marks of what is new (mercenaries.gd news): on the two places and on the tabs of his page.
func _news() -> void:
	for p in [["MercType_Hire", who.hired], ["MercType_Reinforcement", int(who.helper.index)]]:
		_seen("NewIndicator", int(p[1]) >= 0 and who.news(int(p[1])).values().has(true), _at(p[0]))
	var of: Dictionary = who.news(shown) if shown >= 0 else {}
	for m in [["Skill_NewIndicator", "skills"], ["Reinforcement_NewIndicator", "help"], ["Reputation_NewIndicator", "ranks"]]:
		_seen(m[0], bool(of.get(m[1], false)))


# The pale marks he has (CurrencyContainer, its picture and tip by the record).
func _purse() -> void:
	var has: Array = purse.call() if purse.is_valid() else []
	_seen("CurrencyContainer", not has.is_empty())
	if not has.is_empty():
		_say("Currencies_dynamictext", GameText.format_value(float(has[0]), "0"), _at("CurrencyContainer"))
		var c = _at("Inventory_Currency_Merc_Generic_Currency")
		if c is Control:
			c.mouse_filter = Control.MOUSE_FILTER_STOP
			c.tooltip_text = _dlg._plain(String(storage.text(4280, "CurrencyMercenary"))) + ("\n%s / %s" % [GameText.format_value(float(has[0]), "0"), GameText.format_value(float(has[1]), "0")] if int(has[1]) > 0 else "")


func _lay() -> void:
	var k := _root.scale.x
	var area := Vector2(size.x / k, UiDialog.DESIGN.y)
	_root.size = area
	_dlg._place(_box, {}, area)
	var over = _at("MercOverviewPanel")
	if over is Control:
		var left: float = (_root.get_global_transform().affine_inverse() * over.get_global_rect()).position.x
		if shown >= 0 and _at("MercDetailOverlay") is Control:
			left = minf(left, (_root.get_global_transform().affine_inverse() * (_at("MercDetailOverlay") as Control).get_global_rect()).position.x)
		_people.reset_size()
		_people.position = Vector2(maxf(0.0, left - _people.size.x - Rules.num("panel.mercenaries_gap", 30.0)), 140.0)


func _overview(one, i: int, title: String, none: String, state: String, active: String, inactive: String) -> void:
	if not (one is Control):
		return
	var has := i >= 0
	_say("MercType", word(title) if has else word(none), one)
	_seen("MercTypeStack", has, one)
	_say("MercStatus", word(state) if has else "", one)
	_say("MercTypeName", String(who.class_at(i).get("name", "")), one)
	_say("MercRank", word("Mercenary_RapportRank", [who.level(i)]) if has else "", one)
	_say("Status_Info", word(active if has else inactive), one)
	_seen("MercPortrait", has, one)
	_seen("MercIconBackground", has, one)
	_seen("IconFrame", has, one)
	_seen("MercStandby", false, one)
	_seen("MercInactive", false, one)
	_seen("DisabledBackground", false, one)
	_seen("NoMercAssignedFrame", not has, one)
	if has:
		_picture(_at("MercPortrait", one), int(who.class_at(i).portrait))


func _list() -> void:
	for row in _people.get_children():
		var i := int(row.get_meta("index"))
		var there: bool = who.open(i)
		(_at("Face", row) as Control).modulate = Color.WHITE if there else Color(0.35, 0.35, 0.35)
		(_at("Said", row) as Label).text = _dlg._plain(word("Mercenary_NameAndRank", [who.class_at(i).name, who.level(i)]))
		for what in ["Hire", "Help"]:
			var b: Button = _at(what, row)
			b.visible = there and in_den
			var on: bool = who.hired == i if what == "Hire" else int(who.helper.index) == i
			b.text = _dlg._plain(word("MercenaryButton_Remove" if on else "MercenaryButton_Hire" if what == "Hire" else "MercenaryButton_Reinforcement"))
			b.disabled = what == "Help" and who.hired == i      # "must be different characters"


# ---- his tree ----------------------------------------------------------------------------------------------------------

func facts_of(power: int) -> Dictionary:
	if not _facts.has(power):
		var rec = JSON.parse_string(storage.record_json(power))
		var told: Array = Paragon._power_text(storage, power, "n", {})      # (the numbers of its formulas: {"n_4": 4})
		var values := {}
		for k in told[1]:
			values[String(k).replace("n_", "SF_")] = told[1][k]
		if wait_of.is_valid() and float(wait_of.call(power)) > 0.0:
			values["Cooldown Time"] = GameText.format_value(float(wait_of.call(power)), "1")
		var icon = (rec as Dictionary).get("hIconNormal", 0) if rec is Dictionary else 0
		_facts[power] = {"name": GameText.plain(String(storage.text(power, "name"))), "text": GameText.plain(_bare_slots(String(storage.text(power, "desc"))), {"values": values}).strip_edges(),
			"icon": int(icon.get("hImageHandle", 0)) if icon is Dictionary else int(icon)}
	return _facts[power]


# "[SF_2]" is written for "[{SF_2}]" in some.
static func _bare_slots(t: String) -> String:
	return RegEx.create_from_string("\\[(SF_\\d+)\\]").sub(t, "[{$1}]", true)


func _spots(i: int) -> Dictionary:
	if not _places.has(i):
		var out := {}
		var kit = JSON.parse_string(storage.record_json(int(who.class_at(i).tree.kit)))
		for n in (kit as Dictionary).get("arNodes", []) if kit is Dictionary else []:
			out[int(n.dwID)] = Vector2(float(n.vPosition[0]), float(n.vPosition[1]))
		_places[i] = out
	return _places[i]


func _tree() -> void:
	var host = _at("SkillNodes")
	if not (host is Control):
		return
	var t = who.trees[shown]
	if _tree_of != shown:
		for id in _nodes:
			host.remove_child(_nodes[id])
			_nodes[id].queue_free()
		_nodes = {}
		for n in t.nodes:
			var c := _dlg.instance_template(ROOT if int(n.root) != 0 else String(NODE.get(int(n.reward.get("type", 0)), NODE[0])), "Node_%d" % int(n.id))
			if c == null:
				continue
			host.add_child(c)
			_nodes[int(n.id)] = c
			for b in c.find_children("*", "BaseButton", true, false):
				b.mouse_filter = Control.MOUSE_FILTER_IGNORE
			c.mouse_filter = Control.MOUSE_FILTER_STOP
			c.gui_input.connect(_node_input.bind(int(n.id)))
		_tree_of = shown
		var lines := host.get_parent().get_node_or_null("Lines") as Control
		if lines == null:
			lines = Control.new()
			lines.name = "Lines"
			lines.set_meta("ui_piece", true)
			lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
			host.get_parent().add_child(lines)
			host.get_parent().move_child(lines, host.get_index())
			lines.draw.connect(_draw_lines.bind(lines))
	for n in t.nodes:
		var c = _nodes.get(int(n.id))
		if c == null:
			continue
		var has: bool = t.rank_of(int(n.id)) > 0 or int(n.root) != 0
		var can: bool = not has and t.can_buy(int(n.id)) == ""
		_seen("Claimed", has, c)
		_seen("Available", can, c)
		_seen("Unavailable", not has and not can, c)
		for x in ["vfx_skillAvailable", "vfx_skillUnlock", "AvailableIntroGlow", "SkillRank", "CategoryIcon", "LockedState", "SkillNodeBorder", "SkillExclusiveIndicator"]:
			_seen(x, false, c)
		var icon = _at("SkillNode", c)
		if int(n.root) != 0:
			_seen("SkillNode", false, c)
			continue
		var f := facts_of(int(n.reward.power))
		if icon is Control:
			icon.visible = true
			_picture(icon, int(f.icon))
			icon.modulate = Color.WHITE if has or can else Color(0.5, 0.5, 0.5)
		c.tooltip_text = "%s\n%s" % [f.name, f.text]
	_say("SkillPointsAvailable", str(who.points_left(shown)))


## A place of the tree's page for a node of the kit. OURS: the whole tree fits. The nodes are scaled as their places are (ui_panel_page.gd
## POSITION_SCALE: HYPOTHESIS, four units of a place are a pixel of a template).
func _place_tree() -> void:
	var host = _at("SkillNodes")
	var page = _at("TabContent_Skills")
	if not (host is Control and page is Control) or _nodes.is_empty():
		return
	var spots := _spots(shown)
	var all := Rect2(spots[_nodes.keys()[0]], Vector2.ZERO)
	for id in _nodes:
		all = all.expand(spots[id])
	var room: Rect2 = host.get_global_transform().affine_inverse() * (page as Control).get_global_rect()
	var margin := Rules.num("panel.mercenaries_tree_margin", 45.0)
	var k := minf((room.size.x - 2.0 * margin) / maxf(1.0, all.size.x), (room.size.y - 2.0 * margin) / maxf(1.0, all.size.y))
	for id in _nodes:
		var c: Control = _nodes[id]
		_dlg._place(c, {}, Vector2.ZERO)
		c.scale = Vector2.ONE * k / maxf(0.01, Rules.num("panel.tree_position_scale", 0.25))
		c.position = room.get_center() + (spots[id] - all.get_center()) * k - c.size * c.scale * 0.5
	var lines = host.get_parent().get_node_or_null("Lines")
	if lines is Control:
		lines.position = host.position
		lines.queue_redraw()


func _draw_lines(on: Control) -> void:
	if shown < 0 or _tree_of != shown:
		return
	var t = who.trees[shown]
	for n in t.nodes:
		for j in n.links:
			if int(j) <= int(n.index) or not _nodes.has(int(n.id)) or not _nodes.has(int(t.nodes[int(j)].id)):
				continue
			var a: Control = _nodes[int(n.id)]
			var b: Control = _nodes[int(t.nodes[int(j)].id)]
			var both: bool = (int(n.root) != 0 or t.rank_of(int(n.id)) > 0) and (int(t.nodes[int(j)].root) != 0 or t.rank_of(int(t.nodes[int(j)].id)) > 0)
			on.draw_line(a.position + a.size * a.scale * 0.5, b.position + b.size * b.scale * 0.5, Color(0.55, 0.11, 0.08) if both else Color(0.35, 0.33, 0.29), 4.0, true)


func _node_input(e: InputEvent, id: int) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		press_node(id, e.button_index == MOUSE_BUTTON_RIGHT)


func press_node(id: int, back := false) -> bool:
	var ok: bool = who.give_back(shown, id) if back else who.choose(shown, id)
	if ok:
		changed.emit()
	return ok


# ---- a reinforcement ---------------------------------------------------------------------------------------------------

func _help() -> Array:
	var last: Array = who.chosen.get(shown, [-1, -1])
	return [int(who.helper.power), int(who.helper.opportunity)] if int(who.helper.index) == shown else [int(last[0]), int(last[1])]


func title_of(when: int) -> String:
	var o: Dictionary = who.book.opportunities[when]
	if not String(o.title).contains("{powername}"):
		return _dlg._plain(String(o.title))
	var named := String(slot_power.call(when)) if slot_power.is_valid() else ""
	return _dlg._plain(String(o.title).replace("{powername}", named if named != "" else str(when + 1)))


func _reinforcement() -> void:
	var now := _help()
	var skills: Array = who.class_at(shown).skills.keys()
	_say("Info_Text", word("Reinforcement_Info") if in_den or int(who.helper.index) == shown else word("Reinforcement_Info_Hire_Text"))
	_seen("ReinforcementsTrack_MercNode", false)
	_seen("ReinforcementsTrack_Skill", false)
	_seen("ReinforcementsTrack_Opportunity", false)
	_seen("Reinforcements_SkillNode_active", int(now[0]) > 0)
	if int(now[0]) > 0:
		_picture(_at("Reinforcements_SkillNode_SkillIcon"), int(facts_of(int(now[0])).icon))
	_seen("Reinforcements_OpportunityNode_active", int(now[1]) >= 0)
	_seen("Reinforcements_OpportunityNode_inactive", int(now[1]) < 0)
	_say("Reinforcements_BottomContainer_Headline", word("Reinforcements_Select_Skill" if choosing == "skill" else "Reinforcements_Select_Opportunity"))
	_seen("NoMercs_Info_Text", false)
	var n: int = skills.size() if choosing == "skill" else who.book.opportunities.size()
	for i in 12:
		var one = _choice(i + 1)
		if one == null:
			continue
		one.visible = i < n
		if i >= n:
			continue
		for x in ["OptionEntry_Locked", "OptionEntry_Rank", "OptionEntry_NewIndicator"]:
			_seen(x, false, one)
		var b = _at("OptionListEntry", one)
		_seen("OptionEntry_Selected", int(now[0]) == int(skills[i]) if choosing == "skill" else int(now[1]) == i, one)
		_seen("OptionEntry_Keybinding", choosing == "when" and String(who.book.opportunities[i].title).contains("{powername}"), one)
		if choosing == "skill":
			var f := facts_of(int(skills[i]))
			_picture(_at("OptionEntry_Icon", one), int(f.icon))
			if b is Control:
				b.tooltip_text = "%s\n%s" % [f.name, f.text]
		else:
			_picture(_at("OptionEntry_Icon", one), 0)
			_say("Keybinding_Text", str(i + 1), one)
			if b is Control:
				b.tooltip_text = _dlg._plain("%s\n%s" % [title_of(i), String(who.book.opportunities[i].text).replace("{powername}", "")]) if not String(who.book.opportunities[i].title).contains("{powername}") else _dlg._plain(title_of(i))


func _chosen(i: int) -> void:
	var now := _help()
	var skills: Array = who.class_at(shown).skills.keys()
	if shown == who.hired or not in_den and int(who.helper.index) != shown:
		return
	if choosing == "skill" and i < skills.size():
		now[0] = int(skills[i])
	elif choosing == "when" and i < who.book.opportunities.size():
		now[1] = i
	if who.enlist(shown, int(now[0]), int(now[1])):
		changed.emit()


# ---- rapport -----------------------------------------------------------------------------------------------------------

## [points since the last rank, points between the ranks]; past the last rank those to the reward that repeats.
func progress(i: int) -> Array:
	var have: int = who.rapport(i)
	var before := 0
	for r in ranks_of(i):
		if int(r.at) > have:
			return [have - before, int(r.at) - before]
		before = int(r.at)
	var each := Records.repeats(who.class_at(i))
	return [(have - before) % int(each.every), int(each.every)] if int(each.every) > 0 else [0, 0]


## The ranks: [{rank, at (points), got, rewards: [{type, item, money, amount, words}]}], by the record.
func ranks_of(i: int) -> Array:
	var out := []
	var rec: Dictionary = who.class_at(i).record
	for l in rec.get("arReputationLevelList", []):
		var r := out.size() + 1
		var one := {"rank": r, "at": int(l.get("dwReputationRequired", 0)), "got": who.level(i) >= r, "rewards": []}
		for w in l.get("arRewards", []):
			one.rewards.append({"type": int(w.get("eRewardType", 0)), "item": _sno(w.get("snoUIItem")), "money": int(w.get("eCurrencyType", -1)), "amount": int(w.get("dwAmount", 0)), "tracked": _sno(w.get("snoTrackedReward"))})
		out.append(one)
	return out


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else int(v) if v != null else -1


func _thing(item: int) -> Dictionary:
	if not _kept.has(item):
		_kept[item] = things.call(item) if things.is_valid() else {"name": String(storage.text(item, "Name")), "icon": 0}
	return _kept[item]


## What a reward is called.
func reward_words(i: int, w: Dictionary) -> String:
	match int(w.type):
		3:
			return GameText.plain(String(_thing(int(w.item)).get("name", "")))
		5:
			return "%s: %d" % [_dlg._plain(word("Mercenary_AvailablePoints")), int(w.amount)]
		6:
			for u in who.class_at(i).upgrades:
				if int(u.tracked) == int(w.tracked):
					return _dlg._plain(String(u.name))
	return ""


func _reputation() -> void:
	var c: Dictionary = who.class_at(shown)
	var l: int = who.level(shown)
	_say("Current_RepTier_Text", word("Mercenary_RapportRank", [l]))
	_say("HowTo_Description_Text", word("Reputation_InfoText"))
	_say("Organization_Name_Text", String(c.name))
	_seen("Organization_Logo", false)
	_seen("Organization_Portrait", true)
	_picture(_at("Portrait"), int(c.portrait))
	_seen("Repeatable_Reward", false)
	_seen("Tier_Container", true)
	_say("Text", str(l), _at("Tier_Container"))
	var next := progress(shown)
	_say("Next_Reward_Text", "%d / %d" % next if int(next[1]) > 0 else "")
	var list = _at("Reward_List")
	if not (list is Control):
		return
	for old in list.get_children():
		if old.has_meta("rank"):
			list.remove_child(old)
			old.queue_free()
	for r in ranks_of(shown):
		var tile := _dlg.instance_template(REWARD, "Rank_%d" % int(r.rank), REPUTATION)
		if tile == null:
			break
		tile.set_meta("rank", int(r.rank))
		list.add_child(tile)
		for x in ["Reward_QuestButton", "Claimable_Glow", "Claimable_Indicator", "InProgressIcon"]:
			_seen(x, false, tile)
		_seen("Claimed_Overlay", bool(r.got), tile)
		_seen("Checkmark", bool(r.got), tile)
		_say("State_Text", str(int(r.rank)), tile)
		var item := -1
		var said := []
		for w in r.rewards:
			if int(w.type) == 3:
				item = int(w.item)
			var t := reward_words(shown, w)
			if t != "":
				said.append(t)
		var icon := int(_thing(item).get("icon", 0)) if item > 0 else 0
		_seen("Reward_ItemButton", icon != 0, tile)
		_seen("Reward_CurrencyButton", icon == 0, tile)
		if icon != 0:
			_picture(_at("Reward_ItemButton", tile), icon)
		tile.tooltip_text = "\n".join([_dlg._plain(word("Mercenary_RapportRank", [int(r.rank)]))] + said)
		tile.mouse_filter = Control.MOUSE_FILTER_STOP


func _place_reputation() -> void:
	var next := progress(shown)
	# the template is made for a whole panel (1060 high), this page has 766: OURS, its three parts stand from the page's top to its foot
	var page: Rect2 = (_at("TabContent_Reputation") as Control).get_global_rect()
	var k := _root.scale.y
	var head: Control = _at("Rep_Header_Container")
	var foot: Control = _at("Rep_HowTo_Container")
	var mid: Control = _at("Rep_Rewards_Container")
	head.global_position.y = page.position.y + 4.0 * k
	foot.global_position.y = page.end.y - foot.size.y * k
	mid.global_position.y = head.get_global_rect().end.y
	mid.size.y = (foot.global_position.y - mid.global_position.y) / k
	var box: Control = _at("Reward_List_Scrollbox")
	box.global_position.y = mid.global_position.y + 4.0 * k
	box.size.y = mid.size.y - 8.0
	_bar(_at("Reputation_ProgressBar"), float(next[0]) / maxf(1.0, float(next[1])) if int(next[1]) > 0 else 1.0)


# ---- pictures ----------------------------------------------------------------------------------------------------------

# Another picture in a control's place; 0: its own again.
func _picture(c, handle: int) -> void:
	if not (c is Control):
		return
	var tr = c.get_node_or_null("Other")
	if tr == null and handle != 0:
		tr = TextureRect.new()
		tr.name = "Other"
		tr.set_meta("ui_piece", true)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.add_child(tr)
		tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if tr != null:
		tr.visible = handle != 0
		if handle != 0:
			tr.texture = _dlg.image(handle)
	c.self_modulate.a = 0.0 if handle != 0 else 1.0


func _bar(bar, share: float) -> void:
	if not (bar is Control):
		return
	var old = bar.get_node_or_null("Fill")
	if old != null:
		bar.remove_child(old)
		old.queue_free()
	if _record == null:
		_record = JSON.parse_string(storage.record_json(REPUTATION))
	var clip := Control.new()
	clip.name = "Fill"
	clip.set_meta("ui_piece", true)
	clip.clip_contents = true
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(clip)
	clip.size = Vector2(bar.size.x * clampf(share, 0.0, 1.0), bar.size.y)
	var tr := TextureRect.new()
	tr.texture = _dlg.image(UiAchievements._fill_of(_record, "Reputation_ProgressBar"))
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.size = bar.size
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip.add_child(tr)


func _unhandled_input(e: InputEvent) -> void:
	if visible and e.is_action_pressed("ui_cancel"):
		if shown >= 0:
			shown = -1
			_fill.call_deferred()
		else:
			close()
		get_viewport().set_input_as_handled()
