# A main page of the hero's panel other than the character's: abilities (the skill tree), the
# class's own page (the necromancer's Book of the Dead, ...), activities. One node per page.
#
#   const UiPanelPage = preload("res://viewer/ui_panel_page.gd")
#   var page := UiPanelPage.new()
#   page.setup(storage, ui, "Abilities", {"class": class_sno, "level": 1, "skills": [power sno...]}, run)
#   page.place(area)                # area: the design size of the screen
#   page.close_asked.connect(...)   # its close button
#
# `screen` is what the main tab's button names (ui_main_tabs.gd: "screen_<name>" without the
# prefix). `run` is the game's single worker (Game.run): fill() reads the storage through it.
# setup() reads records and builds the page's controls, which takes seconds: call it ON the
# worker (the page is not in the scene tree yet) and add the page to the tree when it is done,
# as ui_inventory.gd does; never on the main thread beside the worker.
#
# What is the game's:
#   the dialog named as the screen (group 46: Abilities 1028191, NecromancerMechanic 912699,
#     WarPlanActivities 2518074, ...; a trailing "_Default" of the screen's name is not part of
#     the dialog's) and its own instance for the right-hand panel (the root's child whose name
#     ends with "Right"): frame, plates, texts, buttons, built by ui_panel_kit.gd;
#   the skill tree's contents: the class's skill kit (PlayerClassDefinition.snoSkillKit, group
#     39): arNodes (vPosition, eRootNodeType 0 a reward, 1 a hub of a tier, 2 a joint of the
#     lines; gbidReward names a row of a balance table: snoPower, dwMaxTalentRanks) and
#     arConnections (nIndexNodeA, nIndexNodeB, arCustomPathPositions: the line's bends);
#     a power's picture is its hIconNormal;
#   the necromancer's units: tNecroData.arNecroArmyUnitTypes (snoSkillBarPower: name, picture).
# What is ours (the game does these in its code):
#   how the tree is drawn: its scale, the nodes' sizes and frames, the lines' look and colours,
#     dragging and the wheel (rules panel.tree_*). The game builds each node from a template
#     of the dialog SkillTree (Template_SkillNode, Template_RootNode, ...); NOT DONE: here a
#     node is its picture in a plain frame;
#   the numbers: points to spend (rule panel.skill_points_per_level a level above the first),
#     ranks (a skill the hero has: 1);
#   a screen whose dialog has another name (rule panel.screen_alias).
# The paragon tab shows the hero's boards (paragon.gd, drawn by ui_paragon_board.gd) in the
#   tree's place; a board is chosen at a gate in ui_paragon_choice.gd's window, then previewed,
#   turned and attached. OURS: the refund button on that tab says ParagonBoardUI's RefundAll
#   ("EnterRespecMode", its text in the record, names the skills and a mode we do not have); the
#   button that assigns skills is off there, as the boards' own dialog has none.
# What a class chooses (enchantments, oaths, ...) is ours to draw: ui_ways.gd.
# NOT DONE: the search box, the game's own dialogs of the class pages other than the druid's, the
#   activities' tabs' pages, the paragon page's statistics.
extends Control

signal close_asked

const PanelKit = preload("res://viewer/ui_panel_kit.gd")
const UiDialog = preload("res://viewer/ui_dialog.gd")
const UiSkillAssign = preload("res://viewer/ui_skill_assign.gd")
const Paragon = preload("res://viewer/paragon.gd")
const UiParagonBoard = preload("res://viewer/ui_paragon_board.gd")
const UiParagonChoice = preload("res://viewer/ui_paragon_choice.gd")
const UiParagonGlyph = preload("res://viewer/ui_paragon_glyph.gd")
# OURS: where the window of the glyphs stands over the boards (from their left and lower edge; the record's
# own place, 10 and 70, is a whole screen's), and how far from the top the socket is shown then.
const GLYPHS_AT := Vector2(10, 10)
const SOCKET_AT := 290.0
const Rules = preload("res://viewer/rules.gd")

const GROUP_UI := 46
const INSTANCE_END := "Right"                # the right-hand panel's instance in a dialog's root
const PANEL_STYLE := "PanelStyle_Container"  # StyleWindows: the parent style of every panel template
const CLOSE_BUTTONS := ["ClosePanel", "CloseButton"]
const TREE_HOST := "SkillNodes"              # Template_SkillTree: the control the game fills with nodes
const TREE_WINDOW := "ZoomScrollWrapper"     # what the game scrolls and zooms
const TREE_BACKGROUND := "Background"        # the tree's ground, 6300 x 6300 around the middle
const POINTS_TEXT := "SkillPointsAvailable"
const POINTS_TITLE := "SkillPointsAvailableText"
const LEVEL_TEXT := "level_character_val"
const UNIT_STACK := "UnitStack"              # NecromancerMechanic: the list of unit kinds
const UNIT_TEMPLATE := "Template_UnitEntry"
const UNIT_NAME := "UnitSpellName"
const UNIT_ICON := "UnitIcon"
# controls of a page that show run-time states we have nothing for (ours): fades, masks, the
# pad's cursor, the respec overlays, the search box
const HIDDEN := ["BlackScreen", "Vignette", "Skills_Mask", "GamepadCursor", "TalentContainer", "RespecMode_Overview_Containers",
	"Skill_Assignment_Panel", "Search_Container", "Off_Screen_Markers", "Off_Screen_Markers_Minor", "DebugButtonsKBM",
	"OverlayEater", "StackPanel", "PanelHeader", "Expand_Side_Button"]

# The activities' page (WarPlanActivities): its trees are the skill kits of the tree type 1
# (group 39: Warplans_General, Warplans_Helltide, ...), one a tab of ActivitiesTab_Template in
# Nav_Tabs_Container; the tree is drawn in Content_WarfrontProgression.
const GROUP_SKILL_KIT := 39
const PLANS_TREE_TYPE := 1                   # SkillKitDefinition.eSkillTreeType of an activities' tree
const PLANS_HOST := "Content_WarfrontProgression"
const PLANS_TABS := "Nav_Tabs_Container"
const PLANS_TAB_TEMPLATE := "ActivitiesTab_Template"
# The list of the trees is the game's: the records of group 170 (GenericSkillTreeDefinition) kept
# on the player (bSkillTreeOnPlayer) whose kit is an activities' tree. Each names its kit
# (snoSkillKit), the sign of its tab and root (hRootIcon), the ground under its tree
# (hBackgroundOverride, in place of the picture of GenericSkillTree's Background: 2488 x 2488
# at -1244, -1120 from the tree's middle) and its reputation (snoReputation: the levels that
# give its points). Its name is "Name" of the string list GenericSkillTree_<record's name>.
# Ours: the tabs' order (not in these records): rule panel.plans_first
# names the record shown first, the others follow in the order of their numbers.
const GROUP_GENERIC_TREE := 170
const GROUP_STRINGS := 42
const GENERIC_TREE_DIALOG := 2136720         # GenericSkillTree
const GENERIC_TREE_TEMPLATE := "Template_GenericSkillTree"
const PLAN_TEXTS := "GenericSkillTree_"      # + the record's name: its string list
const PLAN_STATUS := "StatusStack"           # the block over the tree's top: the points and the activity's status
const PLAN_HEADER := "Activity_Header"       # Template_ActivityStatus: the tree's name
static var PLANS_FIRST: String = Rules.text("panel.plans_first", "Warplans_General")
# OURS: whether the plans' trees are locked. The game's server opens them (its screen names the
# campaign's end as the condition); nothing here ends the campaign yet, so they are locked.
static var PLANS_LOCKED: bool = Rules.flag("panel.plans_locked", true)
# Not drawn yet: the game's screen shows a lock on a locked tree's tab, and the tab's template
# (ActivitiesTab_Template) holds no part for it (NewIndicator, Upgrade_Indicator and KitIcon
# alone); the row of tabs stands in the middle there, and its record (Nav_Tabs_Container) has
# no eHorizontalAnchoring, only an unknown unk_40ae369 1.
# The activities' tree is the generic tree's template as Template_ActivityProgressionTree
# instances it: that template's tStyleOverrides for "Background" (the ground's place and its
# picture when the tree's record names none) and for "SkillNodes" (which node template serves
# which node: hSkillNodeTemplate, hTalentNodeTemplate, hRootNodeTemplate; the generic tree's own
# control adds hJunctionNodeTemplate). A node template instances Template_GenericSkillNode and
# writes over its parts: SkillNodeState (the plate's box, out of the node by its nLeft), its
# children Unavailable / Available / Claimed (the plate by state), SkillNode (the picture's
# box), CategoryIcon (the root's sign).
const PLANS_TREE_TEMPLATE := "Template_ActivityProgressionTree"
const NODE_TEMPLATE_FIELDS := {0: "hSkillNodeTemplate", 2: "hTalentNodeTemplate"}   # by the reward's eType
const ROOT_TEMPLATE_FIELD := "hRootNodeTemplate"
const JOINT_TEMPLATE_FIELD := "hJunctionNodeTemplate"
const NODE_STATE := "SkillNodeState"
const NODE_PLATES := {"plain": "Unavailable", "open": "Available", "owned": "Claimed"}
const NODE_PICTURE := "SkillNode"
const ROOT_SIGN := "CategoryIcon"
# The tree's level line: Template_ActivityStatus' ActivityLevel, its text the string list
# X2_WarPlans_UI's "ActivityLevel" with {s1} the hero's level in the tree's reputation and {s2}
# the levels that reputation has (ReputationDefinition.arReputationLevelList).
const PLAN_LEVEL := "ActivityLevel"
const PLAN_STRINGS := 2403998                # X2_WarPlans_UI
const PLAN_LEVELS_FIELD := "arReputationLevelList"
const PLAN_TAB := "PlanTab_"                 # our name of a tab: PlanTab_<index>
# The skill tree's buttons that act here: both respec buttons give every point back (the game
# opens a mode in which ranks are taken back one by one for gold; OURS: all at once, free, as
# skills.gd's refund_all), SkillAssign_Button (Abilities' own legend) puts a skill on the bar.
const REFUND_BUTTONS := ["RefundAll_Button", "EnterRespecMode_Button"]
const ASSIGN_BUTTON := "SkillAssign_Button"
const CENTRED_ROWS := ["KBM_Stack", "KBM_Preview_Stack", "Tabs"]
const BUTTONS_ROW := "KBM_Stack"
# OURS: under the points' block (62 + 18 + 115 in the record); BoardPreview_Text_Container's own
# nTop, 160, lies over it
const PREVIEW_TEXT_TOP := 195.0
# The skill tree's two tabs: the tree's is the one chosen (bRadioButtonDefault); the paragon's
# reads "Mistrzostwo (poz. N)" (SkillsUI ParagonLocked) until the hero has that level.
const TAB_TREE := "Tab_SkillTree"
const TAB_PARAGON := "Tab_Paragon"
const PARAGON_LOCKED := [4276, "ParagonLocked"]
# The level the paragon board opens at. HYPOTHESIS: GlobalData's unnamed field unk_3c98a40, 70, is
# this level: it stands right before nParagonPointsEarnedPerLevel.
static var PARAGON_LEVEL: int = Rules.whole("panel.paragon_level", 70)
const SKILL_TREE_DIALOG := 546515            # SkillTree
const TREE_TEMPLATE := "Template_SkillTree"
const ROOT_TEMPLATE := "Template_RootNode"
const ROOT_GATE := "Gate"
const NODE_TEMPLATES := {0: "Template_SkillNode", 1: "Template_SkillNodeModify", 2: "Template_TalentNode"}
# HYPOTHESIS, ours: a kit's vPosition is in quarters of the templates' pixels. Not in a record.
# Reasons: the tree's ground is 6300 pixels across (Background) and the kits' positions reach
# +-8000, which fits it at a quarter (+-2000) and not as they are; and on the game's screen a
# skill's square (120) is 55 across while a hub and its skill, 1025..1800 apart in the kit, are
# some 120..200 apart: 0.46 for the square, 0.115 for the positions.
static var POSITION_SCALE: float = Rules.num("panel.tree_position_scale", 0.25)
# Ours: the room kept round a tree shown whole, in design pixels.
static var TREE_MARGIN: float = Rules.num("panel.tree_margin", 50.0)
# HYPOTHESIS, by the game's screen of the activities' page: a node's vPosition there is not in
# square units: down the screen a unit is some 1.78 of one across (the general tree's top row
# to its bottom row against its left edge to its right; 16 : 9). No record read gives the number.
static var PLAN_TALL: float = Rules.num("panel.plan_tree_tall", 1.78)

const STYLE_WINDOWS := 207620               # StyleWindows: the frame every panel shares
const FRAMING_TEMPLATE := "PanelTemplate_Framing"

# stack -> its child that takes the room left (see _fill_stacks)
const FILLERS := {"ContentStack": "Content_WarfrontProgression"}
const FILL_ROUNDS := 4                   # a bound of the layout loop: how many times a page is laid out again for its filler's height

# hosts of a page whose templates are not built (ours: pages not shown here; the paragon
# board's alone took as long to build as everything else)
const NOT_BUILT := ["SkillTree_Expanded", "Paragon_Content", "Paragon_Expanded"]

# The zoom of a tree is its record's (TREE_ZOOM, _zoom_props); these stand only for a record that has none.
const TREE_SCALE := 0.11
const TREE_ZOOM_STEP := 1.15
const TREE_ZOOM_MIN := 0.05
const TREE_ZOOM_MAX := 0.5
# A skill tree style's zoom, the unnamed block with flZoomScaleMin, flZoomScaleMax and flMouseWheelZoomSpeed in it, in
# the screen's pixels per pixel of a template. HYPOTHESIS: unk_92c785e is the zoom a tree opens with (0.6 of the class's
# tree, between its least 0.52 and its most 1.25); a notch of the wheel changes the zoom by flMouseWheelZoomSpeed of it.
const TREE_ZOOM := "unk_d9d97e4"
const TREE_ZOOM_FIRST := "unk_92c785e"
# A skill tree style's sounds: [the first rank, a further one, the last one]. HYPOTHESIS: a "talent" is what is not an
# active skill (the sounds' own names: ..._Skill_Learn and ..._Skill_NonActive_Learn).
const SKILL_SOUNDS := ["snoSkillLearnedSound", "snoSkillLearnedRankSound", "snoSkillLearnedMaxSound"]
const TALENT_SOUNDS := ["snoTalentLearnedSound", "snoTalentLearnedRankSound", "snoTalentLearnedMaxSound"]
const REFUND_SOUND := "snoNodeRefundSound"
const REFUND_ALL_SOUND := "snoSellAllSound"
const REFUSED_SOUND := "snoActionFailedSound"
static var NODE_SKILL: float = Rules.num("panel.tree_node_skill", 60.0)
static var NODE_SMALL: float = Rules.num("panel.tree_node_small", 34.0)
static var NODE_HUB: float = Rules.num("panel.tree_node_hub", 110.0)
static var NODE_JOINT: float = Rules.num("panel.tree_node_joint", 10.0)
static var LINE_WIDTH: float = Rules.num("panel.tree_line_width", 4.0)
static var LINE_COLOR: Color = Color.html(Rules.text("panel.tree_line_color", "8a8474"))
static var HUB_COLOR: Color = Color.html(Rules.text("panel.tree_hub_color", "8c1a14"))
static var FRAME_COLOR: Color = Color.html(Rules.text("panel.tree_frame_color", "b8a98a"))
static var RANK_SIZE: int = Rules.whole("panel.tree_rank_size", 16)
static var POINTS_PER_LEVEL: int = Rules.whole("panel.skill_points_per_level", 1)
# Ours: a screen whose dialog is named otherwise, "screen=dialog" pairs.
static var SCREEN_ALIAS: String = Rules.text("panel.screen_alias", "DruidSkills=DruidSkill_AssignmentPanel,Mercenary=Mercenary")

var storage
var ui
var screen := ""
var hero := {}
var run: Callable
var kit: PanelKit
var panel: Control
var tree: TreeView
## The hero's learned skills (viewer/skills.gd, the game's Hero.Skills kept locally), given by
## set_skills(): with it the class's tree buys and gives back ranks; without it the tree only shows.
var skills = null
var _assigning := false                       # the next skill clicked goes to the bar (panel.assign_window off)
var _assign: UiSkillAssign = null             # the window of the skills for the bar (SkillAssign_Button)
var _assign_reading := false
var _paragon_locked := ""                     # "Mistrzostwo (poz. {s1})"
var _paragon_open := ""                       # the tab's own text
## The hero's paragon boards (paragon.gd), given by set_paragon().
var paragon = null
var board: UiParagonBoard = null              # their view, made when the tab is first opened
const UiBoons = preload("res://viewer/ui_boons.gd")
const UiWays = preload("res://viewer/ui_ways.gd")
var _ways := {}                               # what else the class lets him choose (ui_ways.gd read)
var _ways_read := false
var _boons := {}                              # the class's boons (ui_boons.gd read), on their page
var _on_paragon := false                      # the paragon tab is the one chosen
var _paragon_reading := false
var _points_title := ""                       # the skill points' own title
var _choice: UiParagonChoice = null           # the window that chooses a board for a gate
var _choice_reading := false
var _glyphs: UiParagonGlyph = null            # the window of the glyphs for a socket
var _glyphs_reading := false
var _rows_off: Array = []                     # the page's rows of buttons put off for the preview
var _refund_texts := {}                       # refund button -> its own text
var _area := Vector2.ZERO                     # the screen the page was last laid out on
var plan := 0                                 # the activities' tree shown
var _plans: Array = []                        # the activities' trees: {id, name, nodes, lines}
var _reading := {}                            # index of a tree being read -> true
var _plan_tabs: Array = []                    # their tabs
var dialog_id := -1
var filled := false


## The dialog of a screen (-1 none): the dialog named as the screen, without a trailing
## "_Default", or the rule's alias.
static func dialog_for(p_storage, p_screen: String) -> int:
	var names := [p_screen, p_screen.trim_suffix("_Default")]
	for pair in SCREEN_ALIAS.split(",", false):
		var kv := pair.split("=")
		if kv.size() == 2 and String(kv[0]) in names:
			names.append(String(kv[1]))
	var found := -1
	for en in p_storage.toc_entries(GROUP_UI):
		var at := names.find(String(en.name))
		if at < 0:
			for i in names.size():
				if String(names[i]).to_lower() == String(en.name).to_lower():
					at = i
		if at >= 0 and (found < 0 or at > 0):
			found = int(en.id)
	return found


func setup(p_storage, p_ui, p_screen: String, p_hero := {}, p_run := Callable()) -> bool:
	storage = p_storage
	ui = p_ui
	screen = p_screen
	hero = p_hero
	run = p_run
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	dialog_id = dialog_for(storage, screen)
	if dialog_id < 0:
		return false
	kit = PanelKit.new(storage, ui, dialog_id, _clicked)
	if not kit.ok():
		return false
	panel = kit.root_instance(INSTANCE_END, NOT_BUILT)
	if panel == null:
		# no instance of its own: the dialog's panel template (the one with the panels' style)
		for t in kit.dlg.dialog.get("templates", []):
			if int(t.style.get("parent_hash", 0)) == UiDialog.name_hash(PANEL_STYLE):
				panel = kit.panel(String(t.name))
				break
	if panel == null:
		return false
	add_child(panel)
	for n in HIDDEN:
		for c in panel.find_children(n, "Control", true, false):
			(c as Control).visible = false
	# a close button's cross is its tIcon (not in the built style): read from the record of the
	# frame every panel shares (ours: the same cross for a page's own close button)
	var cross := kit.raw_fields(FRAMING_TEMPLATE, CLOSE_BUTTONS[0], STYLE_WINDOWS)
	for n in CLOSE_BUTTONS:
		for c in panel.find_children(n, "Button", true, false):
			(c as Button).text = ""
			if c.get_node_or_null(PanelKit.ICON_NAME) == null:
				kit.add_icon(c as Button, cross)
	var host := panel.find_child(TREE_HOST, true, false) as Control
	if host != null:
		tree = _new_tree(false)
		# The game's own window of the tree (ZoomScrollWrapper) has no size in the record (it is
		# a point in the middle, which the game scrolls and zooms about) and cuts what lies
		# outside: the view goes beside it, right over it, in the control that holds it, and
		# takes that one's whole room (_fit_tree).
		var window := panel.find_child(TREE_WINDOW, true, false) as Control
		var holder: Control = window.get_parent() as Control if window != null else host
		holder.add_child(tree)
		if window != null:
			holder.move_child(tree, window.get_index() + 1)
		var ground := panel.find_child(TREE_BACKGROUND, true, false) as Control
		if ground != null:
			ground.visible = false           # 6300 wide at the game's own zoom: not drawn at ours
	# the activities' page: the room its trees are shown in (one tree a tab, see _read)
	var plans := panel.find_child(PLANS_HOST, true, false) as Control
	if host == null and plans != null:
		tree = _new_tree(true)
		plans.add_child(tree)
		# the tree is the ground of that control: what the template adds (the status at the top,
		# its gradient) lies over it
		plans.move_child(tree, 0)
	for c in panel.find_children(TAB_TREE, "Button", true, false):
		kit.chosen(c as Button, true)
	_paragon_locked = String(storage.text(PARAGON_LOCKED[0], PARAGON_LOCKED[1])) if panel.find_child(TAB_PARAGON, true, false) != null else ""
	_numbers()
	return true


func _new_tree(whole: bool) -> TreeView:
	var look := {"TREE_SCALE": TREE_SCALE, "TREE_ZOOM_STEP": TREE_ZOOM_STEP, "TREE_ZOOM_MIN": TREE_ZOOM_MIN,
		"TREE_ZOOM_MAX": TREE_ZOOM_MAX, "NODE_SKILL": NODE_SKILL, "NODE_SMALL": NODE_SMALL, "NODE_HUB": NODE_HUB,
		"NODE_JOINT": NODE_JOINT, "LINE_WIDTH": LINE_WIDTH, "LINE_COLOR": LINE_COLOR, "HUB_COLOR": HUB_COLOR,
		"FRAME_COLOR": FRAME_COLOR, "RANK_SIZE": RANK_SIZE, "WHOLE": whole, "MARGIN": TREE_MARGIN,
		"POSITION_SCALE": POSITION_SCALE}
	for k in _tree_records():
		look[k] = _tree_look[k]
	var t := TreeView.new(look)
	t.node_clicked.connect(_node_clicked)
	t.can_take = _can_take
	t.clip_contents = true                    # the tree ends at its frame, as the record's wrapper clips
	t.name = "TreeView"
	return t


# What the skill tree's own dialog (SkillTree 546515) says of the tree's look, read once:
#   SIZES: the side of a node by its reward's kind (SkillTreeRewards eType): 0 a skill
#     (Template_SkillNode, 120), 1 a skill's modifier (Template_SkillNodeModify, 95), 2 a passive
#     (Template_TalentNode, 64). HYPOTHESIS for which template serves which kind: by their names
#     and by the sizes on the game's screens (squares, then diamonds, then circles).
#   GATE: the side of a tier's hub: the control Gate of Template_RootNode (275 in its 550).
#   LINE_THICK, LINE_PLAIN, LINE_BOUGHT: the connectors' thickness and colours, the control
#     SkillNodes' fields (the plain ones unk_a185a1, the bought ones tPropsPurchased).
# These are in the templates' pixels; the kit's vPosition is in another unit (see POSITION_SCALE).
static var _tree_look := {}
func _tree_records() -> Dictionary:
	if not _tree_look.is_empty():
		return _tree_look
	var sizes := {}
	var names := NODE_TEMPLATES
	for kind in names:
		var t: Dictionary = kit.template(SKILL_TREE_DIALOG, UiDialog.name_hash(String(names[kind])))
		var w := float(((t.get("style", {}) as Dictionary).get("num", {}) as Dictionary).get("nWidth", 0))
		if w > 0.0:
			sizes[int(kind)] = w
	var out := {"SIZES": sizes}
	var root: Dictionary = kit.template(SKILL_TREE_DIALOG, UiDialog.name_hash(ROOT_TEMPLATE))
	var gate: Dictionary = PanelKit._record_control(root, ROOT_GATE) if not root.is_empty() else {}
	var gw := float(((gate.get("style", {}) as Dictionary).get("num", {}) as Dictionary).get("nWidth", 0))
	if gw > 0.0:
		out["GATE"] = gw
	var fields := kit.raw_fields(TREE_TEMPLATE, TREE_HOST, SKILL_TREE_DIALOG)
	_line_props(fields, out)
	_zoom_props(fields, out)
	# the class's tree names no sounds: those of the game's general tree (GenericSkillTree), whose are called "SkillTree"
	# with nobody's name. HYPOTHESIS
	if (out.SOUNDS as Dictionary).is_empty():
		var of := {}
		_zoom_props(kit.raw_fields(GENERIC_TREE_TEMPLATE, TREE_HOST, GENERIC_TREE_DIALOG), of)
		out["SOUNDS"] = of.SOUNDS
	# the hub's pictures: Gate's children Unlock_BG (an open tier), Lock_BG (a closed one),
	# CategoryIcon (inset by its nLeft and nTop in the Gate) and LockIcon
	for pair in [["Unlock_BG", "GATE_OPEN"], ["Lock_BG", "GATE_LOCKED"], ["CategoryIcon", "GATE_ICON"], ["LockIcon", "GATE_LOCK"]]:
		var f := kit.raw_fields(ROOT_TEMPLATE, String(pair[0]), SKILL_TREE_DIALOG)
		var handle = f.get("hImageFrame")
		if (handle is int or handle is float) and int(handle) != 0:
			var tex: Texture2D = kit.dlg.image(int(handle))
			if tex != null:
				out[pair[1]] = tex
				if String(pair[0]) == "CategoryIcon" and gw > 0.0:
					out["GATE_ICON_INSET"] = float(f.get("nLeft", 0)) / gw
	_tree_look = out
	return _tree_look


func _clicked(control_name: String, _control) -> void:
	if control_name in CLOSE_BUTTONS:
		close_asked.emit()
	elif control_name.begins_with(PLAN_TAB):
		show_plan(int(control_name.trim_prefix(PLAN_TAB)))
	elif control_name in [TAB_TREE, TAB_PARAGON]:
		show_paragon(control_name == TAB_PARAGON)


## Gives the page the hero's paragon boards.
func set_paragon(p_paragon) -> void:
	if paragon == p_paragon:
		return
	if paragon != null and paragon.changed.is_connected(_paragon_changed):
		paragon.changed.disconnect(_paragon_changed)
	paragon = p_paragon
	if paragon != null:
		paragon.changed.connect(_paragon_changed)
	_numbers()


func _paragon_changed() -> void:
	if _on_paragon:
		_numbers()


## Chooses the paragon's tab (its boards in the tree's place) or the tree's. The boards are read on
## the worker the first time; below the level they open at the tab does nothing.
func show_paragon(on: bool) -> void:
	if tree == null or paragon == null or on == _on_paragon or not _plans.is_empty():
		return
	if on and not paragon.is_open():
		return
	if on and board == null:
		_read_paragon()
		return
	_on_paragon = on
	tree.visible = not on
	if board != null:
		board.visible = on
	if _assign != null and on:
		_assign.visible = false
	_end_preview()
	if _choice != null:
		_choice.visible = false
	if _glyphs != null:
		_glyphs.visible = false
	for b in panel.find_children(ASSIGN_BUTTON, "Button", true, false):
		(b as Button).visible = not on
	for n in REFUND_BUTTONS:
		for b in panel.find_children(n, "Button", true, false):
			if not _refund_texts.has(b):
				_refund_texts[b] = (b as Button).text
			var other := String(board.look.TEXTS.refund_all) if on else ""
			(b as Button).text = other if other != "" else String(_refund_texts[b])
	for c in panel.find_children(TAB_TREE, "Button", true, false):
		kit.chosen(c as Button, not on)
	for c in panel.find_children(TAB_PARAGON, "Button", true, false):
		kit.chosen(c as Button, on)
	_numbers()
	if _area != Vector2.ZERO:
		place(_area)                         # the row of buttons has others now
	else:
		_fit_tree()


# An unlocked socket was clicked: the window of the glyphs, made on the worker the first time. A click on the
# same socket closes it.
func _choose_glyph(socket: Vector2i) -> void:
	if not _on_paragon or board == null or not board.preview.is_empty():
		return
	if _glyphs != null:
		if _glyphs.visible and _glyphs.socket == socket:
			_glyphs.visible = false
			return
		var r := _choice_rect()
		var own := _glyphs.own_size().min(r.size)
		_glyphs.place(Rect2(Vector2(r.position.x + GLYPHS_AT.x, r.end.y - own.y - GLYPHS_AT.y), own))
		_glyphs.open(paragon, socket, board.look)
		board.centre_on(socket)
		board.middle.y += (board.size.y / 2.0 - SOCKET_AT) / board.zoom
		board.chosen = socket
		return
	if _glyphs_reading:
		return
	var w := UiParagonGlyph.new()
	var from := Time.get_ticks_msec()
	var done := func(got):
		_glyphs_reading = false
		if got != true or panel == null or not is_instance_valid(panel):
			w.free()
			return
		_glyphs = w
		w.visible = false
		add_child(w)
		w.visibility_changed.connect(func():
			if board != null and not w.visible:
				board.chosen = null)
		print("panel page: the window of glyphs read in %d ms" % (Time.get_ticks_msec() - from))
		_choose_glyph(socket)
	var work := func(): return w.build(storage, ui)
	if not run.is_valid() or not is_inside_tree():
		done.call(work.call())
		return
	_glyphs_reading = true
	if not run.call(work, done):
		_glyphs_reading = false
		w.free()
		get_tree().process_frame.connect(_choose_glyph.bind(socket), CONNECT_ONE_SHOT)   # the worker is busy


# A free gate was clicked: the window of the boards to attach, made on the worker the first time.
func _choose_board(gate: Vector2i) -> void:
	if not _on_paragon or board == null:
		return
	if _glyphs != null:
		_glyphs.visible = false
	if _choice != null:
		_choice.place(_choice_rect())
		_choice.open(paragon, gate, board.look.ICONS)
		return
	if _choice_reading:
		return
	var w := UiParagonChoice.new()
	var icons: Dictionary = board.look.ICONS
	var handles: Array = []
	for id in paragon.order:
		handles.append(int(paragon.boards[id].get("icon", 0)))
	var from := Time.get_ticks_msec()
	var work := func():
		if not w.build(storage, ui):
			return null
		var got := {}
		for h in handles:
			if h != 0 and not icons.has(h):
				got[h] = kit.dlg.image(h)
		return got
	var done := func(got):
		_choice_reading = false
		if not (got is Dictionary) or panel == null or not is_instance_valid(panel):
			w.free()
			return
		_choice = w
		icons.merge(got)
		add_child(w)
		w.visible = false
		# the tree's own legend, off, has a row of the same name: the one that is seen
		var buttons: Control = null
		for c in panel.find_children(BUTTONS_ROW, "Control", true, false):
			if buttons == null and (c as Control).is_visible_in_tree():
				buttons = c as Control
		if buttons != null:
			buttons.get_parent().add_child(w.row)
		else:
			add_child(w.row)
		w.row.visible = false
		add_child(w.told)
		w.told.visible = false
		w.previewed.connect(func(id: int): _preview(id, 0))
		w.turn_asked.connect(func():
			if not board.preview.is_empty():
				_preview(int(board.preview.board), int(board.preview.turn) + 1))
		w.attach_asked.connect(func():
			var p: Dictionary = board.preview
			if not p.is_empty() and paragon.attach(int(p.board), _choice.gate, int(p.turn)):
				_end_preview())
		w.back_asked.connect(func():
			_end_preview()
			_choose_board(_choice.gate))
		print("panel page: the window of paragon boards read in %d ms" % (Time.get_ticks_msec() - from))
		_choose_board(gate)
	if not run.is_valid() or not is_inside_tree():
		done.call(work.call())
		return
	_choice_reading = true
	if not run.call(work, done):
		_choice_reading = false
		w.free()
		get_tree().process_frame.connect(_choose_board.bind(gate), CONNECT_ONE_SHOT)   # the worker is busy


# The boards' view in the page's own pixels.
func _choice_rect() -> Rect2:
	var to_page := get_global_transform().affine_inverse() * board.get_global_transform()
	return to_page * Rect2(Vector2.ZERO, board.size)


# A board shown at the gate, `turn` quarter turns clockwise, with the preview's buttons in the
# place of the page's. OURS: the view goes to the board and out far enough to show it whole.
func _preview(id: int, turn: int) -> void:
	if board.preview.is_empty():
		var wide := float(paragon.width) * float(board.look.PITCH)
		board.zoom = clampf(minf(board.size.x, board.size.y) / wide, board.ZOOM_MIN, board.ZOOM_MAX)
		var slot: Vector2i = paragon.slot_behind(_choice.gate)
		board.centre_on(slot * int(paragon.width) + Vector2i(int(paragon.width) / 2, int(paragon.width) / 2))
	board.preview = {"board": id, "slot": paragon.slot_behind(_choice.gate), "turn": posmod(turn, 4)}
	_choice.visible = false
	_choice.tell_preview(paragon.can_attach(id, _choice.gate))
	_choice.told.visible = true
	_choice.row.visible = true
	for c in panel.find_children(BUTTONS_ROW, "Control", true, false):
		if (c as Control).visible:
			(c as Control).visible = false
			_rows_off.append(c)
	_place_told()
	_lay_preview_row()


func _place_told() -> void:
	var r := _choice_rect()
	var wide := float(((_choice.told.get_meta("ui_style") as Dictionary).get("num", {}) as Dictionary).get("nWidth", 600))
	wide = minf(wide, r.size.x)
	var tall := float(((_choice.told.get_meta("ui_style") as Dictionary).get("num", {}) as Dictionary).get("nHeight", 90))
	_choice.row_kit.place(_choice.told, Rect2(r.position + Vector2((r.size.x - wide) / 2.0, PREVIEW_TEXT_TOP), Vector2(wide, tall)))


# The row laid out in its holder by the record's own place, then centred as the page's rows are.
func _lay_preview_row() -> void:
	var holder := _choice.row.get_parent() as Control
	if holder != null and holder != self:
		_choice.row_kit.dlg._place(_choice.row, {}, holder.size)
		_recentre()


func _end_preview() -> void:
	if _choice == null or board == null or board.preview.is_empty():
		return
	board.preview = {}
	_choice.told.visible = false
	_choice.row.visible = false
	for c in _rows_off:
		(c as Control).visible = true
	_rows_off.clear()


func _read_paragon() -> void:
	if _paragon_reading:
		return
	var cls := int(hero.get("class", -1))
	var had: Dictionary = {"nodes": paragon.nodes, "glyphs": paragon.glyphs} if paragon.ready() else {}
	var from := Time.get_ticks_msec()
	var work := func():
		var data: Dictionary = had if not had.is_empty() else Paragon.read_class(storage, cls)
		var look: Dictionary = UiParagonBoard.read_look(storage, kit, _part) if not data.is_empty() else {}
		if not look.is_empty():
			UiParagonBoard.read_icons(kit, look, data.nodes, data.get("glyphs", {}))
		return {"data": data, "look": look}
	var done := func(got):
		_paragon_reading = false
		if not (got is Dictionary) or (got.look as Dictionary).is_empty() or panel == null or not is_instance_valid(panel):
			return
		if not paragon.ready():
			paragon.set_boards(got.data)
		if not paragon.ready():
			return
		board = UiParagonBoard.new(paragon, got.look)
		tree.get_parent().add_child(board)
		tree.get_parent().move_child(board, tree.get_index() + 1)
		board.gate_chosen.connect(_choose_board)
		board.socket_chosen.connect(_choose_glyph)
		print("panel page: paragon boards read in %d ms, %d attached" % [Time.get_ticks_msec() - from, paragon.attached.size()])
		show_paragon(true)
	if not run.is_valid() or not is_inside_tree():
		done.call(work.call())
		return
	_paragon_reading = true
	if not run.call(work, done):
		_paragon_reading = false
		get_tree().process_frame.connect(_read_paragon, CONNECT_ONE_SHOT)   # the worker is busy


# Reads a tree not read yet (through the worker when there is one) and shows it if its tab is
# still the chosen one.
func _read_plan(index: int) -> void:
	if _reading.has(index):
		return
	var kit_id := int(_plans[index].id)
	var work := func(): return _read_kit(kit_id, PLANS_TREE_TYPE)
	var done := func(got):
		_reading.erase(index)
		if not (got is Dictionary) or index >= _plans.size():
			return
		_plans[index].nodes = got.nodes
		_plans[index].lines = got.lines
		_plans[index]["read"] = true
		if plan == index:
			show_plan(index)
	if run.is_valid() and is_inside_tree():
		_reading[index] = true
		if not run.call(work, done):
			_reading.erase(index)
			get_tree().process_frame.connect(_read_plan.bind(index), CONNECT_ONE_SHOT)   # the worker is busy
		return
	done.call(work.call())


var _plan_level_text := ""

## How many trees the page has tabs for (the activities' page), 0 on a class's tree.
func plan_count() -> int:
	return _plans.size()


## True once what the page reads from the files is on it (fill() done and its result shown).
var _shown := false
func shown_all() -> bool:
	return _shown or (filled and tree == null and panel.find_child(UNIT_STACK, true, false) == null)


## Shows one of the activities' trees (its tab chosen).
func show_plan(index: int) -> void:
	if tree == null or index < 0 or index >= _plans.size():
		return
	plan = index
	for i in _plan_tabs.size():
		kit.chosen(_plan_tabs[i] as Button, i == index)
	if not bool(_plans[index].get("read", true)):
		_read_plan(index)
		return
	tree.by_id = _bought()
	tree.spent = _hub_level()
	tree.ground = _plans[index].get("ground")
	tree.ground_rect = _plans[index].get("ground_rect", Rect2())
	tree.root_sign = _plans[index].get("icon")
	tree.set_tree(_plans[index].nodes, _plans[index].lines, _ranks())
	for c in panel.find_children(PLAN_HEADER, "Label", true, false):
		(c as Label).text = String(_plans[index].get("name", ""))
	# OURS: the hero's level in a tree's reputation is 0 (nothing earns reputation here yet)
	if _plan_level_text != "":
		for c in panel.find_children(PLAN_LEVEL, "Label", true, false):
			(c as Label).text = _plan_level_text.replace("{s1}", "0").replace("{s2}", str(int(_plans[index].get("levels", 0))))
			(c as Label).visible = true          # _slots hid it while its slots were unfilled
	# the header's texts take their widths from what they say (eResizeToFit): laid out again
	if _area != Vector2.ZERO:
		place(_area)
	for c in panel.find_children(PLAN_LEVEL, "Label", true, false):
		print("panel page: level line \"%s\" at %s, shown %s" % [(c as Label).text, str((c as Control).get_global_rect()), str((c as Control).is_visible_in_tree())])
	for i in _plan_tabs.size():
		kit.chosen(_plan_tabs[i] as Button, i == index)


## The hero's numbers on the page (after a level gained).
func set_hero(p_hero: Dictionary) -> void:
	hero = p_hero
	_numbers()
	_show_boons()
	_show_ways()
	if tree != null and filled:
		tree.by_id = _bought()
		tree.spent = _hub_level()
		tree.set_ranks(_ranks())
		tree.queue_redraw()


## Gives the page the hero's learned skills (viewer/skills.gd). The class's tree then shows the
## ranks bought, buys a rank at a left click on a node and gives one back at a right click.
func set_skills(p_skills) -> void:
	if skills == p_skills:
		return
	if skills != null and skills.changed.is_connected(_skills_changed):
		skills.changed.disconnect(_skills_changed)
		skills.boons_changed.disconnect(_show_boons)
		skills.boons_changed.disconnect(_show_ways)
	skills = p_skills
	if skills != null:
		skills.boons_changed.connect(_show_boons)
		skills.boons_changed.connect(_show_ways)
		_wire_boons()
		skills.changed.connect(_skills_changed)
	_wire_skill_buttons()
	_skills_changed()


func _skills_changed() -> void:
	if panel == null or not is_instance_valid(panel):
		return
	_numbers()
	if _assign != null and _assign.visible:
		_assign.refresh()
	if tree != null and _plans.is_empty():
		tree.by_id = _bought()
		tree.spent = _hub_level()
		tree.set_ranks(_ranks())
		tree.queue_redraw()


# True when the class's tree is run by the skills object (its tree read, this page the class's).
# Whether the hero can take a rank of the tree's node now (the node template's plate
# "Available"). A class's tree asks the skills object. An activities' tree, OURS: with a point
# of that activity to spend, a node a line joins to the root or to a node he has; the
# activities' points are not kept locally yet (_plan_points: none), so no node is.
func _can_take(index: int) -> bool:
	if tree == null or index < 0 or index >= tree.nodes.size():
		return false
	var n: Dictionary = tree.nodes[index]
	if not bool(tree.look.get("WHOLE", false)):
		return _bought() and int(n.get("id", 0)) != 0 and String(skills.can_buy(int(n.id))) == ""
	return _plan_points() > 0 and tree.joined(index)


# OURS: the points of an activity the hero has to spend; the game's server counts them, and
# nothing here earns one yet.
func _plan_points() -> int:
	return 0


func _bought() -> bool:
	return skills != null and skills.ready() and _plans.is_empty()


func _wire_skill_buttons() -> void:
	if panel == null:
		return
	for n in REFUND_BUTTONS:
		for b in panel.find_children(n, "Button", true, false):
			if not (b as Button).pressed.is_connected(_refund_all):
				(b as Button).pressed.connect(_refund_all)
	for b in panel.find_children(ASSIGN_BUTTON, "Button", true, false):
		if not (b as Button).pressed.is_connected(_assign_next):
			(b as Button).pressed.connect(_assign_next)


func _refund_all() -> void:
	if _on_paragon:
		paragon.refund_all()
	elif _bought():
		skills.refund_all()
		_tree_sound(REFUND_ALL_SOUND)


# The button opens and closes the window of the skills for the bar (ui_skill_assign.gd), built
# at its first press on the worker. HYPOTHESIS (rule panel.assign_window): that this button
# opens that window. No record names who takes its message (1218); for it speak that the
# Abilities dialog has the tree's own Skill_Assignment_Panel off (bActive 0) and that the
# window's messages are the ones next to it (1214 to 1217).
# OURS: its place, beside the panel, its foot where the record has it over the bar (nBottom 170);
# and with the rule off, that the next learned skill clicked in the tree goes to the bar's first
# empty slot, or to its first slot when none is empty.
const ASSIGN_FOOT := 170.0
func _assign_next() -> void:
	if not _bought() or _on_paragon:
		return
	if not Rules.flag("panel.assign_window", true):
		_assigning = true
		return
	if _assign != null:
		_assign.visible = not _assign.visible
		if _assign.visible:
			_show_assign()
		return
	if _assign_reading:
		return
	var w := UiSkillAssign.new()
	var kit_sno := int(skills.kit)
	var nodes: Array = skills.nodes
	var work := func(): return w.build(storage, ui, kit_sno, nodes)
	var done := func(built):
		_assign_reading = false
		if not built or panel == null or not is_instance_valid(panel):
			w.free()
			return
		_assign = w
		add_child(w)
		_show_assign()
	if not run.is_valid() or not is_inside_tree():
		done.call(work.call())
		return
	_assign_reading = true
	if not run.call(work, done):
		_assign_reading = false
		w.free()
		get_tree().process_frame.connect(_assign_next, CONNECT_ONE_SHOT)   # the worker is busy


func _show_assign() -> void:
	var pictures := {}
	for n in tree.nodes:
		if int(n.get("type", 0)) == 0 and int(n.power) > 0:
			pictures[int(n.power)] = n.icon
	_assign.place(panel.position.x, _area.y - ASSIGN_FOOT)
	_assign.show_skills(skills, pictures)


# A click on a node of the tree: left buys a rank (or, after the assign button, puts the skill
# on the bar), right gives one back. What skills.gd refuses is told in the node's tooltip.
func _node_clicked(index: int, button: int) -> void:
	if not _bought() or tree == null or index < 0 or index >= tree.nodes.size():
		return
	var n: Dictionary = tree.nodes[index]
	var id := int(n.get("id", 0))
	if button == MOUSE_BUTTON_LEFT and _assigning:
		_assigning = false
		if int(n.get("type", 0)) == 0 and int(n.power) > 0:
			var bar: Array = skills.bar()
			var slot := maxi(bar.find(0), 0)
			if not skills.assign(int(n.power), slot):
				tree.tell(index, String(skills.can_assign(int(n.power), slot)))
		return
	if button == MOUSE_BUTTON_LEFT:
		if skills.buy(id):
			var rank := int(skills.rank_of(id))
			var step := 2 if rank >= int(skills.max_rank(id)) and rank > 1 else (0 if rank <= 1 else 1)
			_tree_sound((SKILL_SOUNDS if int(n.get("type", 0)) == 0 else TALENT_SOUNDS)[step])
		else:
			tree.tell(index, String(skills.can_buy(id)))
			_tree_sound(REFUSED_SOUND)
	elif button == MOUSE_BUTTON_RIGHT:
		if skills.refund(id):
			_tree_sound(REFUND_SOUND)
		else:
			tree.tell(index, String(skills.can_refund(id)))
			_tree_sound(REFUSED_SOUND)


# A sound of the shown tree's own style.
func _tree_sound(field: String) -> void:
	var sounds: Dictionary = tree.look.get("SOUNDS", {}) if tree != null else {}
	UiDialog.UiSound.play_sound(storage, int(sounds.get(field, 0)), field)


# The level a tier's hub opens at is the node's dwNodeRequiredPlayerLevel: the hero's level
# says which are open.
func _hub_level() -> int:
	return int(skills.level) if skills != null else int(hero.get("level", 1))


# The ranks the tree shows: with the skills object by node id (rank_of), else, ours, a rank for
# each power the hero's facts list, by power.
func _ranks() -> Dictionary:
	var out := {}
	if _bought():
		return skills.bought()
	for p in hero.get("skills", []):
		out[int(p)] = 1
	return out


func _numbers() -> void:
	if panel == null:
		return
	var level := int(hero.get("level", 1))
	if skills != null and skills.ready():
		level = int(skills.level)   # the level the skill points are counted from
	for c in panel.find_children(LEVEL_TEXT, "Label", true, false):
		(c as Label).text = str(level)
	_fit_level()
	# ours: a point a level above the first, less the skills he has
	var points := maxi(0, (level - 1) * POINTS_PER_LEVEL - maxi(0, (hero.get("skills", []) as Array).size() - 1))
	if skills != null and skills.ready():
		points = int(skills.points_left())   # skills.gd counts them (its rules)
	if paragon != null:
		paragon.level = level
	if _on_paragon:
		points = int(paragon.points_left())
	for c in panel.find_children(POINTS_TITLE, "Label", true, false):
		if _points_title == "":
			_points_title = (c as Label).text
		var title := String(board.look.TEXTS.title) if _on_paragon and board != null else _points_title
		if title != "":
			(c as Label).text = title
	# the number takes its width from what it says (eResizeToFit): with another count of digits the
	# page is laid out again, or "181" shows its middle digit alone
	var longer := false
	for c in panel.find_children(POINTS_TEXT, "Label", true, false):
		longer = longer or (c as Label).text.length() != str(points).length()
		(c as Label).text = str(points)
	for c in panel.find_children(TAB_PARAGON, "Button", true, false):
		if _paragon_open == "":
			_paragon_open = (c as Button).text
		(c as Button).text = _paragon_locked.replace("{s1}", str(PARAGON_LEVEL)) if _paragon_locked != "" and level < PARAGON_LEVEL else _paragon_open
	_slots()
	if longer and _area != Vector2.ZERO:
		place(_area)


# Texts the game fills at run time from what the server keeps ("{s1}/10": a weapon's
# expertise, "Poz. {s1}/{s2}": the activities' rank). Ours, until those are kept locally: a
# text whose only slot is {s1} shows 0 there (nothing gained yet), one with more slots is not
# shown.
func _slots() -> void:
	for c in panel.find_children("*", "Label", true, false):
		var l := c as Label
		if not l.text.contains("{s"):
			continue
		if l.text.contains("{s2}") or l.text.contains("{s3}"):
			l.visible = false
		else:
			l.text = l.text.replace("{s1}", "0")


# The page in parts. Thousands of controls put into the tree at once hold a frame for some 100 ms, so the page is taken
# apart outside the tree (on the worker) and its parts go back, a portion a frame, each to the place it had.
var _parts: Array = []        # [[[holder, index, control], ...] a portion]
func take_apart(most: int) -> void:
	if panel == null or most <= 0:
		return
	var out: Array = []        # [holder, index, control, how many controls]
	_part_of(panel, most, out)
	for p in out:
		(p[0] as Node).remove_child(p[2])
	var held := most
	for p in out:
		if held + int(p[3]) > most:
			_parts.append([])
			held = 0
		_parts[-1].append([p[0], p[1], p[2]])
		held += int(p[3])


# Of a control with more than `most` below it, the children that have fewer, in their order. How many it has.
func _part_of(c: Node, most: int, out: Array) -> void:
	for i in c.get_child_count():
		var k := c.get_child(i)
		var many := _many(k)
		if many > most:
			_part_of(k, most, out)
		else:
			out.append([c, i, k, many])


static func _many(c: Node) -> int:
	var n := 1
	for k in c.get_children():
		n += _many(k)
	return n


## The next portion back in its place; false when the page is whole.
func put_portion() -> bool:
	if _parts.is_empty():
		return false
	for p in _parts.pop_front():
		(p[0] as Node).add_child(p[2])
		(p[0] as Node).move_child(p[2], int(p[1]))
	return true


# A page closed for good before it was whole: the parts outside the tree go with it.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for portion in _parts:
			for p in portion:
				if is_instance_valid(p[2]):
					p[2].free()


## Puts the page on a screen of `area` design pixels, by the record's own place for it.
func place(area: Vector2) -> void:
	if panel == null:
		return
	_area = area
	kit.dlg._place(panel, {}, area)
	# the filler's height follows from where the laid-out stack ends: a few rounds, as a text
	# below it may take another height once it has its width
	var rounds := 0
	for i in FILL_ROUNDS:
		if not _fill_stacks():
			break
		kit.dlg._place(panel, {}, area)
		rounds += 1
	_trace_stacks(rounds)
	_recentre()
	_fit_level()
	_fit_tree()


# A row of buttons the record centres (eHorizontalAnchoring 1) whose buttons take their width
# from their texts: laid out before the buttons had their widths, the row stood off the middle
# (the skill tree's two bottom buttons ran past the screen's right edge). Put where its shown
# buttons are centred in its holder.
# The level's text has no width of its own and is centred (eHorizontalAnchoring 1, nLeft -3): it
# stood as wide as the "1" it was first laid out with, and "10" showed cut to its middle. Its
# width is its text's (measured with its font: a clipped Label says its least width is 0).
func _fit_level() -> void:
	for c in panel.find_children(LEVEL_TEXT, "Label", true, false):
		var l := c as Label
		var holder := l.get_parent() as Control
		var font := l.get_theme_font("font")
		if holder == null or font == null:
			continue
		var wide := font.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x + 4.0
		if wide > l.size.x:
			var off := float(((l.get_meta("ui_style") as Dictionary).get("num", {}) as Dictionary).get("nLeft", 0)) if l.has_meta("ui_style") else 0.0
			l.size.x = wide
			l.position.x = (holder.size.x - wide) / 2.0 + off


func _recentre() -> void:
	for row_name in CENTRED_ROWS:
		for row in panel.find_children(row_name, "Control", true, false):
			var holder := row.get_parent() as Control
			if holder == null or not row.has_meta("ui_style"):
				continue
			if int(((row.get_meta("ui_style") as Dictionary).get("num", {}) as Dictionary).get("eHorizontalAnchoring", 0)) != 1:
				continue
			# its buttons one after another at the widths they have now (a button grows to its
			# text), nStackSpacing between two, and the row in the middle of its holder
			var num: Dictionary = (row.get_meta("ui_style") as Dictionary).get("num", {})
			if float(num.get("bHorizontal", 0)) == 0.0:
				continue
			var gap := float(num.get("nStackSpacing", 0))
			var x := 0.0
			var any := false
			for k in row.get_children():
				if k is Control and (k as Control).visible and k.has_meta("ui_style") and not k.has_meta("ui_piece"):
					var kc := k as Control
					var w := maxf(kc.size.x, kc.get_combined_minimum_size().x)
					if w <= 0.0:
						continue
					kc.position.x = x
					kc.size.x = w
					x += w + gap
					any = true
			if any:
				var r := row as Control
				# and in the middle of its holder's height, its buttons in the middle of its own
				# (eVerticalAnchoring 1 on the row and on each button)
				var tall := 0.0
				for k in row.get_children():
					if k is Control and (k as Control).visible and k.has_meta("ui_style") and not k.has_meta("ui_piece"):
						tall = maxf(tall, maxf((k as Control).size.y, (k as Control).get_combined_minimum_size().y))
				if int(num.get("eVerticalAnchoring", 0)) == 1 and tall > 0.0:
					r.size.y = tall
					r.position.y = (holder.size.y - tall) / 2.0
					for k in row.get_children():
						if k is Control and (k as Control).visible and k.has_meta("ui_style") and not k.has_meta("ui_piece"):
							var ks: Dictionary = (k.get_meta("ui_style") as Dictionary).get("num", {})
							if int(ks.get("eVerticalAnchoring", 0)) == 1:
								(k as Control).position.y = (tall - maxf((k as Control).size.y, (k as Control).get_combined_minimum_size().y)) / 2.0
				r.size.x = x - gap
				r.position.x = (holder.size.x - r.size.x) / 2.0
				# ours: a row wider than its holder ends at the holder's right edge
				if r.size.x > holder.size.x:
					r.position.x = holder.size.x - r.size.x


# A stack whose one child the game fills at run time (the activities' tree) and which the record
# gives no height: that child takes the room the others leave in the stack's holder, so what
# follows it (the currencies' bar) lies at the foot, as in the game. HYPOTHESIS: the game sizes
# it so; the record has no number for it. Measured on the stack as it is laid out (its last
# shown child's foot against the holder's), so the stack's spacing, the children's own offsets
# and a wrapped text's height are all in it. True when a height was set (the page is laid out
# again).
func _fill_stacks() -> bool:
	var changed := false
	for stack_name in FILLERS:
		var stack := panel.find_child(stack_name, true, false) as Control
		var filler := panel.find_child(FILLERS[stack_name], true, false) as Control
		if stack == null or filler == null or not filler.has_meta("ui_style") or not (stack.get_parent() is Control):
			continue
		for k in stack.get_children():
			if k is Control and k != filler and (k as Control).visible and k.has_meta("ui_style") and not k.has_meta("ui_piece") and _enclose(k as Control):
				changed = true
		if changed:
			continue                          # laid out again first, then the filler is measured
		var room := (stack.get_parent() as Control).size.y - stack.position.y
		var foot := 0.0
		for k in stack.get_children():
			if k is Control and (k as Control).visible and k.has_meta("ui_style") and not k.has_meta("ui_piece"):
				foot = maxf(foot, (k as Control).position.y + (k as Control).size.y)
		var num: Dictionary = (filler.get_meta("ui_style") as Dictionary).get("num", {})
		var tall := floorf(filler.size.y + room - foot)
		if tall > 1.0 and absf(room - foot) > 0.5 and absf(float(num.get("nHeight", -1)) - tall) > 0.5:
			num["nHeight"] = tall
			changed = true
	return changed


# A window with no height of its own that encloses its children (nHeight 0, bEncloseChildren)
# and whose children all stretch over it (eVerticalAnchoring 3): ui_dialog.gd takes the tallest
# child's own number (the activities' note stood 128 high by its shadow's nHeight 120, its text
# under the frame's ornament). HYPOTHESIS, by the game's screen (the note some 68 high there): a
# stretched child gives no height, and the window is as tall as its texts need: the text's lines
# with its paddings (flTextPaddingT / B) and its offsets (nTop / nBottom). True when the height
# was set.
func _enclose(c: Control) -> bool:
	var num: Dictionary = (c.get_meta("ui_style") as Dictionary).get("num", {})
	if int(num.get("bEncloseChildren", 0)) == 0 or float(num.get("nHeight", 0)) > 0.0 or c.has_meta("enclosed"):
		return false
	var need := 0.0
	for k in c.get_children():
		if not (k is Control) or not (k as Control).visible or not k.has_meta("ui_style") or k.has_meta("ui_piece"):
			continue
		var kn: Dictionary = (k.get_meta("ui_style") as Dictionary).get("num", {})
		if int(kn.get("eVerticalAnchoring", 0)) != 3:
			return false
		if k is Label:
			var l := k as Label
			var font := l.get_theme_font("font")
			if font == null or l.size.x < 2.0:
				continue
			var wide := l.size.x - float(kn.get("flTextPaddingL", 0)) - float(kn.get("flTextPaddingR", 0))
			var tall := font.get_multiline_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, wide if int(kn.get("bWordWrap", 0)) != 0 else -1.0, l.get_theme_font_size("font_size")).y
			need = maxf(need, tall + float(kn.get("flTextPaddingT", 0)) + float(kn.get("flTextPaddingB", 0)) + float(kn.get("nTop", 0)) + float(kn.get("nBottom", 0)))
	if need <= 0.0:
		return false
	num["nHeight"] = ceilf(need)
	c.set_meta("enclosed", true)
	return true


# For checks, once a page: where the filled stack's children and their own children lie.
var _stacks_traced := false
func _trace_stacks(rounds: int) -> void:
	if _stacks_traced or rounds == 0:
		return
	_stacks_traced = true
	for stack_name in FILLERS:
		var stack := panel.find_child(stack_name, true, false) as Control
		if stack == null or not (stack.get_parent() is Control):
			continue
		var lines: Array = ["holder %s, stack at %s size %s, %d rounds, linked %s" % [str((stack.get_parent() as Control).size), str(stack.position), str(stack.size), rounds, str(kit.dlg.linked)]]
		for k in stack.get_children():
			if not (k is Control) or not k.has_meta("ui_style") or k.has_meta("ui_piece"):
				continue
			lines.append("%s shown %s at %s size %s" % [k.name, str((k as Control).visible), str((k as Control).position), str((k as Control).size)])
			if String(k.name) == String(FILLERS[stack_name]):
				continue
			for g in k.get_children():
				if g is Control and g.has_meta("ui_style"):
					lines.append("  %s%s shown %s at %s size %s least %s%s" % [g.name, " (piece)" if g.has_meta("ui_piece") else "", str((g as Control).visible), str((g as Control).position), str((g as Control).size),
						str((g as Control).get_combined_minimum_size()), (" lines %d clip %s" % [(g as Label).get_line_count(), str((g as Label).clip_text)]) if g is Label else ""])
		print("panel page %s: filled stack: %s" % [screen, "; ".join(lines)])


var _fit_told := false
func _fit_line(c: Control, what: String) -> String:
	var st: Dictionary = c.get_meta("ui_style") if c.has_meta("ui_style") and c.get_meta("ui_style") is Dictionary else {}
	# its tiled style as the dialog keeps it once drawn (type, scale, padding): whether a window's
	# padding narrows what it holds is not known
	var tiled := ""
	var tid := int((st.get("snos", {}) as Dictionary).get("snoTiledStyle", 0)) if (st.get("snos", {}) as Dictionary).get("snoTiledStyle") is float or (st.get("snos", {}) as Dictionary).get("snoTiledStyle") is int else 0
	if tid > 0 and kit != null and kit.dlg != null:
		var kept = kit.dlg._tiled.get(tid)
		tiled = " tiled %d: %s" % [tid, ("type %s scale %s padding %s num %s" % [str(kept.get("type")), str(kept.get("scale")), str(kept.get("padding")), str(kept.get("num"))]) if kept is Dictionary else "not kept by the page's dialog"]
	return "%s %s (%s) at %s size %s clip %s shown %s images %s snos %s%s" % [what, c.name, String(st.get("type", "?")), str(c.global_position), str(c.size), str(c.clip_contents), str(c.visible), str((st.get("images", {}) as Dictionary).keys()), str(st.get("snos", {})), tiled]


# The tree's view over the whole of the nearest control above it that has a size.
func _fit_tree() -> void:
	if tree == null or not is_instance_valid(tree):
		return
	var frame := tree.get_parent() as Control
	while frame != null and frame != panel and (frame.size.x < 2.0 or frame.size.y < 2.0):
		frame.clip_contents = false
		frame = frame.get_parent() as Control
	if frame == null:
		return
	tree.set_anchors_preset(Control.PRESET_TOP_LEFT)
	# what lies over the view's top (the activities' status block): a tree shown whole is fitted
	# under it
	var cover := panel.find_child(PLAN_STATUS, true, false) as Control
	tree.top_cover = cover.size.y if cover != null and cover.visible and bool(tree.look.get("WHOLE", false)) else 0.0
	tree.size = frame.size
	tree.global_position = frame.global_position
	# for the log, once a page: the controls above the tree up to the panel and those beside the
	# one it is fitted to, with their places and what their styles draw (the game's screen has a
	# framed field with margins around the activities' tree; which control gives it is not known)
	if not _fit_told:
		_fit_told = true
		var told: PackedStringArray = []
		var up: Control = tree.get_parent() as Control
		while up != null:
			told.append(_fit_line(up, "above" if up != frame else "FITTED TO"))
			if up == frame:
				for sib in up.get_children():
					if sib is Control and sib != tree:
						told.append("  " + _fit_line(sib as Control, "inside"))
				var over := up.get_parent()
				if over != null:
					for sib in over.get_children():
						if sib is Control and sib != up:
							told.append("  " + _fit_line(sib as Control, "beside"))
			if up == panel:
				break
			up = up.get_parent() as Control
		print("panel page %s: the tree's place: %s" % [screen, " | ".join(told)])
	tree._whole()
	tree._arrange()
	tree.queue_redraw()
	if board != null:
		board.set_anchors_preset(Control.PRESET_TOP_LEFT)
		board.size = tree.size
		board.global_position = tree.global_position
		board.queue_redraw()
		if _choice != null and _choice.visible:
			_choice.place(_choice_rect())
		if _choice != null and not board.preview.is_empty():
			_place_told()


## Reads what the page shows from the game's files, once: through the worker when there is one.
func fill() -> void:
	if panel != null and not _ways_read:
		_read_ways()
	if filled or panel == null:
		return
	if panel.find_child(UiBoons.STACK, true, false) != null:
		_read_boons()
		return
	if tree == null and panel.find_child(UNIT_STACK, true, false) == null:
		filled = true
		return
	var cls := int(hero.get("class", -1))
	var plans := panel.find_child(PLANS_HOST, true, false) != null and panel.find_child(TREE_HOST, true, false) == null
	# asked here: the worker may not look into the tree of controls
	var units := panel.find_child(UNIT_STACK, true, false) != null
	var work := func(): return _read_plans() if plans else _read(cls, units)
	if run.is_valid() and is_inside_tree():
		if not run.call(work, _fill_with):
			get_tree().process_frame.connect(fill, CONNECT_ONE_SHOT)   # the worker is at something else
			return
		filled = true
	else:
		filled = true
		_fill_with(work.call())


func _read_boons() -> void:
	var cls := int(hero.get("class", -1))
	var work := func(): return UiBoons.read(kit, storage, cls)
	var done := func(got):
		if got is Dictionary and not got.is_empty() and panel != null and is_instance_valid(panel):
			_boons = got
			_wire_boons()
			print("panel page %s: %d boons" % [screen, (got.boons.powers as Array).size()])
	if run.is_valid() and is_inside_tree():
		if not run.call(work, done):
			get_tree().process_frame.connect(fill, CONNECT_ONE_SHOT)
			return
		filled = true
	else:
		filled = true
		done.call(work.call())


# The page of the skills (the sorcerer's enchantments) or the class's own one; no other.
func _of_ways() -> bool:
	return panel.find_child(TREE_HOST, true, false) != null and tree != null and board == null or screen.contains("Mechanic") or screen.contains("Expertise")


func _read_ways() -> void:
	if not _of_ways():
		_ways_read = true
		return
	var cls := int(hero.get("class", -1))
	var done := func(got):
		_ways = got if got is Dictionary else {}
		_show_ways()
	if run.is_valid() and is_inside_tree():
		if run.call(func(): return UiWays.read(kit, storage, cls), done):
			_ways_read = true
		else:
			get_tree().process_frame.connect(fill, CONNECT_ONE_SHOT)
	else:
		_ways_read = true
		done.call(UiWays.read(kit, storage, cls))


func _show_ways() -> void:
	if not _ways.is_empty() and panel != null and is_instance_valid(panel):
		UiWays.show(self, _ways, skills, int(hero.get("level", 1)), not (screen.contains("Mechanic") or screen.contains("Expertise")))


func _wire_boons() -> void:
	if _boons.is_empty() or skills == null:
		return
	UiBoons.wire(panel, _boons, skills)
	_show_boons()


func _show_boons() -> void:
	if not _boons.is_empty() and skills != null and panel != null and is_instance_valid(panel):
		UiBoons.show(panel, _boons, skills, int(hero.get("level", 1)))
		if _area != Vector2.ZERO:
			place(_area)


# On the worker: a skill kit's nodes and lines. A node: at, kind (eRootNodeType), level, power,
# ranks, name, icon, big (a skill of the kit's arActiveSkillEntries; in a kit that has none,
# every node with a reward).
# With `only_type` given, a kit of another tree type is left unread (its nodes cost a row and a
# record each: a class's tree has some 270).
func _read_kit(kit_id: int, only_type := -2) -> Dictionary:
	var out := {"id": kit_id, "type": -1, "nodes": [], "lines": []}
	var k = JSON.parse_string(storage.record_json(kit_id))
	if not (k is Dictionary):
		return out
	out.type = int(k.get("eSkillTreeType", -1))
	if only_type != -2 and int(out.type) != only_type:
		return out
	var active := {}
	for e in k.get("arActiveSkillEntries", []):
		if e is Dictionary and e.get("snoPower") is Dictionary:
			active[int(e.snoPower.get("sno", -1))] = true
	for n in k.get("arNodes", []):
		var node := {"at": Vector2(float(n.vPosition[0]), float(n.vPosition[1])), "kind": int(n.get("eRootNodeType", 0)),
			"level": int(n.get("dwNodeRequiredPlayerLevel", 0)), "power": -1, "ranks": 0, "name": "", "icon": null, "big": false, "type": 0,
			"id": int(n.get("dwID", 0))}
		if n.get("gbidReward") != null:
			var row = JSON.parse_string(String(storage.balance_row_json(String(n.gbidReward))))
			if row is Dictionary and int(row.get("snoPower", -1)) > 0:
				node.power = int(row.snoPower)
				node.ranks = int(row.get("dwMaxTalentRanks", 0))
				node.type = int(row.get("eType", 0))
				node.name = String(storage.text(node.power, "Name"))
				# a skill itself (the reward's kind 0), not its modifiers (kind 1: the same power
				# with a szPowerMod) nor a passive (kind 2)
				node.big = node.type == 0
				var p = JSON.parse_string(storage.record_json(node.power))
				if p is Dictionary and int(p.get("hIconNormal", 0)) != 0:
					node.icon = kit.dlg.image(int(p.hIconNormal))
		out.nodes.append(node)
	var big := 0
	for n in out.nodes:
		if n.big:
			big += 1
	print("panel page: kit %d type %d: %d nodes, %d big, %d active skills named" % [kit_id, int(out.type), (out.nodes as Array).size(), big, active.size()])
	for l in k.get("arConnections", []):
		var bends: Array = []
		for b in l.get("arCustomPathPositions", []):
			bends.append(Vector2(float(b[0]), float(b[1])))
		out.lines.append({"a": int(l.nIndexNodeA), "b": int(l.nIndexNodeB), "bends": bends})
	return out


# On the worker: a kit's tree type and the picture of its first reward, nothing more.
func _peek_kit(kit_id: int) -> Dictionary:
	var out := {"id": kit_id, "type": -1, "nodes": [], "lines": [], "icon": null}
	var k = JSON.parse_string(storage.record_json(kit_id))
	if not (k is Dictionary):
		return out
	out.type = int(k.get("eSkillTreeType", -1))
	if int(out.type) != PLANS_TREE_TYPE:
		return out
	return out


static func _list(v) -> Array:
	return v if v is Array else []


# What a template writes over a control of the template it instances (tStyleOverrides by
# szPathToControl), flat as PanelKit._flat gives a style.
func _override_fields(t: Dictionary, path: String) -> Dictionary:
	var out := {}
	for cfg in _list(t.get("ptTemplateInstanceConfig")):
		if not (cfg is Dictionary):
			continue
		for o in _list(cfg.get("tStyleOverrides")):
			if o is Dictionary and String(PanelKit._plain(o.get("szPathToControl"))) == path:
				for st in _list(o.get("tStyle")):
					if st is Dictionary:
						PanelKit._flat(st, out)
	return out


# A control's own fields in a template, with what the template `over` writes for it.
func _part(base: Dictionary, over: Dictionary, path: String) -> Dictionary:
	var fields := {}
	for st in _list(PanelKit._raw_control(base, path).get("ptInlineStyle")):
		if st is Dictionary:
			PanelKit._flat(st, fields)
	if not is_same(base, over):
		fields.merge(_override_fields(over, path), true)
	return fields


# A node template named by a tree control's field ({snoUI, szControlName}): its side, and from
# the node it instances with its own overrides: the plates by state, how far the plate's box
# goes out of the node ("grow", a share of the side), the picture's share of the side ("icon")
# and the root sign's inset ("sign"). {} when the field names none.
func _node_look(ref) -> Dictionary:
	if not (ref is Dictionary):
		return {}
	var h = PanelKit._plain(ref.get("szControlName"))
	var from = PanelKit._plain(ref.get("snoUI"))
	if not (h is float or h is int) or int(h) == 0:
		return {}
	var of := int(from) if (from is float or from is int) and int(from) > 0 else int(kit.id)
	var t := kit.raw_template(of, int(h))
	if t.is_empty():
		return {}
	var own := {}
	for st in _list(t.get("ptInlineStyle")):
		if st is Dictionary:
			PanelKit._flat(st, own)
	var base := t
	var b = own.get("hTemplate")
	if b is Dictionary and int(b.get("szControlName", 0)) != 0:
		var bf = b.get("snoUI")
		var got := kit.raw_template(int(bf.sno) if bf is Dictionary else of, int(b.szControlName))
		if not got.is_empty():
			base = got
	var side := float(own.get("nWidth", 0))
	if side <= 0.0:
		var under := {}
		for st in _list(base.get("ptInlineStyle")):
			if st is Dictionary:
				PanelKit._flat(st, under)
		side = float(under.get("nWidth", 0))
	if side <= 0.0:
		return {}
	var out := {"side": side, "grow": 1.0, "icon": 1.0, "sign": 0.0}
	out.grow = (side - 2.0 * float(_part(base, t, NODE_STATE).get("nLeft", 0))) / side
	var picture := _part(base, t, NODE_PICTURE)
	var left := float(picture.get("nLeft", 0))
	out.icon = clampf((side - left - float(picture.get("nRight", left))) / side, 0.1, 1.0)
	out.sign = clampf(float(_part(base, t, ROOT_SIGN).get("nLeft", 0)) / side, 0.0, 0.45)
	for key in NODE_PLATES:
		var handle = _part(base, t, String(NODE_PLATES[key])).get("hImageFrame")
		if (handle is float or handle is int) and int(handle) != 0:
			var tex: Texture2D = kit.dlg.image(int(handle))
			if tex != null:
				out[key] = tex
	return out


# On the worker: the look of the activities' trees from the records (see PLANS_TREE_TEMPLATE)
# and the ground's place. Keys as the tree view reads them: SIZES and PLATES by the reward's
# kind, GATE and its pictures for the root, JOINT, the lines' colours.
func _plan_look() -> Dictionary:
	var fields := kit.raw_fields(GENERIC_TREE_TEMPLATE, TREE_HOST, GENERIC_TREE_DIALOG)
	var host := kit.raw_template(int(kit.id), UiDialog.name_hash(PLANS_TREE_TEMPLATE))
	fields.merge(_override_fields(host, TREE_HOST), true)
	var sizes := {}
	var plates := {}
	for kind in NODE_TEMPLATE_FIELDS:
		var look := _node_look(fields.get(NODE_TEMPLATE_FIELDS[kind]))
		if not look.is_empty():
			sizes[int(kind)] = float(look.side)
			plates[int(kind)] = look
	var out := {"SIZES": sizes, "PLATES": plates}
	var root := _node_look(fields.get(ROOT_TEMPLATE_FIELD))
	if not root.is_empty():
		out["GATE"] = float(root.side)
		out["GATE_GROW"] = float(root.grow)
		out["GATE_ICON_INSET"] = float(root.sign)
		if root.has("owned") or root.has("open"):
			out["GATE_OPEN"] = root.get("owned", root.get("open"))
		if root.has("plain"):
			out["GATE_LOCKED"] = root.plain
	var joint := _node_look(fields.get(JOINT_TEMPLATE_FIELD))
	if not joint.is_empty():
		out["JOINT"] = float(joint.side)
		# the joint template's own plates, as the root's (drawn in place of our dot)
		out["JOINT_GROW"] = float(joint.get("grow", 1.0))
		if joint.has("owned") or joint.has("open"):
			out["JOINT_OPEN"] = joint.get("owned", joint.get("open"))
		if joint.has("plain"):
			out["JOINT_LOCKED"] = joint.plain
		print("panel page: plans' joint: side %s, grow %s, plates %s" % [str(joint.side), str(joint.get("grow", 1.0)), str(joint.keys())])
	_line_props(fields, out)
	_zoom_props(fields, out)
	# the connectors' own pictures (snoTexPattern, repeated every flTextureRepeatLength): a plain
	# one and a bought one, as thick as flThickness
	# Measured: the plain pattern (1291642) is nearly black by itself (its solid rows, some 35-40%
	# of the height, are 0-28 of 255 bright; the bought one, 1095839, same format, 118-197), so
	# what is drawn is the texture as it is and the game's grey bar of a closed tree comes from
	# elsewhere (another of the style's props, or something added). Left as it is until known.
	# HYPOTHESIS, by the game's screen (grey bars between the nodes of a tree the hero has not
	# begun): the plain connector is tPropsDefault's (2DUI_SkillTreeProgress_Frame_Horizontal),
	# not unk_a185a1's broken chain; with no tPropsDefault the chain stays.
	var plain_from := "tPropsDefault" if fields.get("tPropsDefault") is Dictionary else "unk_a185a1"
	var plain_look := {}
	_line_props({"unk_a185a1": fields.get(plain_from)}, plain_look)
	if plain_look.has("LINE_PLAIN"):
		out["LINE_PLAIN"] = plain_look.LINE_PLAIN
	for pair in [[plain_from, "LINE_TEX"], ["tPropsPurchased", "LINE_TEX_BOUGHT"]]:
		var props = fields.get(pair[0])
		if props is Dictionary:
			var pattern := _sno(props.get("snoTexPattern"))
			var tex: Texture2D = kit.dlg._texture(pattern) if pattern > 0 else null
			# the pattern is the texture's first frame (ptFrame[0]: flU0..flV1), not its whole
			# sheet: a sheet of several frames drawn whole came out as a hair of a line
			if tex != null:
				var tj = JSON.parse_string(storage.record_json(pattern))
				var frames = tj.get("ptFrame") if tj is Dictionary else null
				if frames is Array and not (frames as Array).is_empty() and frames[0] is Dictionary:
					var fr: Dictionary = frames[0]
					var size := Vector2(tex.get_width(), tex.get_height())
					var at := AtlasTexture.new()
					at.atlas = tex
					at.region = Rect2(float(fr.get("flU0", 0.0)) * size.x, float(fr.get("flV0", 0.0)) * size.y,
						(float(fr.get("flU1", 1.0)) - float(fr.get("flU0", 0.0))) * size.x, (float(fr.get("flV1", 1.0)) - float(fr.get("flV0", 0.0))) * size.y)
					print("panel page: connector %s: texture %d, %d frames, sheet %s, first frame %s" % [pair[1], pattern, (frames as Array).size(), str(size), str(at.region)])
					tex = at
			# the pattern is 128 pixels across the line and drawn some 4 to 12: without smaller
			# levels of it only a few of its rows are met and the bar came out black (its
			# lighter edges lost). A copy with those levels, drawn with them (TreeView's filter).
			if tex != null:
				var whole: Image = Game.pixels(tex)   # its sheet may be held in blocks
				if whole != null and not whole.is_empty():
					if whole.is_compressed():
						whole.decompress()
					# for the log: where the bar lies across the pattern and how light it is (16
					# bands of rows: the share of solid pixels and their mean brightness), and the
					# texture record's plain fields (its format), to set beside the game's picture
					var bands: PackedStringArray = []
					var rows := whole.get_height()
					for band in 16:
						var solid := 0.0
						var light := 0.0
						var seen := 0
						for y in range(band * rows / 16, (band + 1) * rows / 16):
							for x in range(0, whole.get_width(), 4):
								var px := whole.get_pixel(x, y)
								seen += 1
								solid += px.a
								light += px.get_luminance() * px.a
						bands.append("%d%%/%d" % [int(100.0 * solid / maxf(1.0, float(seen))), int(255.0 * light / maxf(0.001, solid))])
					var plain_fields: PackedStringArray = []
					var trec = JSON.parse_string(storage.record_json(pattern))
					if trec is Dictionary:
						for k in trec:
							if not (trec[k] is Array or trec[k] is Dictionary):
								plain_fields.append("%s=%s" % [str(k), str(trec[k])])
					print("panel page: connector %s: rows solid%%/brightness %s; record %s; corners %s %s; second colour %s" % [pair[1], " ".join(bands), ", ".join(plain_fields),
						str(props.get("hDownCornerImage")), str(props.get("hUpCornerImage")), str(props.get("unk_f01688c"))])
					# the clear pixels beside the bar are black: averaged into the smaller levels
					# they darkened it; they take their neighbours' colour first
					whole.fix_alpha_edges()
					whole.generate_mipmaps()
					tex = ImageTexture.create_from_image(whole)
			if tex != null:
				out[pair[1]] = tex
				var every = PanelKit._plain(props.get("flTextureRepeatLength"))
				out["LINE_REPEAT"] = float(every) if (every is float or every is int) and float(every) > 0.0 else float(tex.get_width())
	out["TALL"] = PLAN_TALL
	var gf := kit.raw_fields(GENERIC_TREE_TEMPLATE, TREE_BACKGROUND, GENERIC_TREE_DIALOG)
	gf.merge(_override_fields(host, TREE_BACKGROUND), true)
	var ground_at := Rect2(float(gf.get("nLeft", 0)), float(gf.get("nTop", 0)), float(gf.get("nWidth", 0)), float(gf.get("nHeight", 0)))
	out["GROUND_RECT"] = ground_at
	var plain_ground = gf.get("hImageFrame")
	out["GROUND"] = int(plain_ground) if plain_ground is float or plain_ground is int else 0
	print("panel page: plans' look: sides %s, root %s, joint %s, ground %s picture %d" % [str(sizes), str(out.get("GATE", 0)), str(out.get("JOINT", 0)), str(ground_at), int(out.GROUND)])
	return out


static func _sno(v) -> int:
	v = PanelKit._plain(v)
	if v is Dictionary:
		return int(v.get("sno", -1))
	return int(v) if (v is float or v is int) else -1


# The connectors' thickness and colours from a tree control's fields (the plain ones
# unk_a185a1, the bought ones tPropsPurchased).
static func _line_props(fields: Dictionary, out: Dictionary) -> void:
	for pair in [["unk_a185a1", "LINE_PLAIN"], ["tPropsPurchased", "LINE_BOUGHT"]]:
		var props = fields.get(pair[0])
		if props is Dictionary:
			var c = PanelKit._plain(props.get("rgbaColor"))
			if c is Array and (c as Array).size() >= 4:
				out[pair[1]] = Color(float(c[0]) / 255.0, float(c[1]) / 255.0, float(c[2]) / 255.0, float(c[3]) / 255.0)
			var th = PanelKit._plain(props.get("flThickness"))
			if (th is float or th is int) and float(th) > 0.0:
				out["LINE_THICK"] = float(th)


# The zoom and the sounds of a skill tree's style (TREE_ZOOM, SKILL_SOUNDS): UNIT_MIN, UNIT_MAX, UNIT_FIRST, WHEEL and
# SOUNDS of the tree view's look.
static func _zoom_props(fields: Dictionary, out: Dictionary) -> void:
	var z = fields.get(TREE_ZOOM)
	if z is Dictionary:
		for pair in [["flZoomScaleMin", "UNIT_MIN"], ["flZoomScaleMax", "UNIT_MAX"], [TREE_ZOOM_FIRST, "UNIT_FIRST"], ["flMouseWheelZoomSpeed", "WHEEL"]]:
			var v = PanelKit._plain(z.get(pair[0]))
			if (v is float or v is int) and float(v) > 0.0:
				out[pair[1]] = float(v)
	var sounds := {}
	for k in SKILL_SOUNDS + TALENT_SOUNDS + [REFUND_SOUND, REFUND_ALL_SOUND, REFUSED_SOUND]:
		var v = PanelKit._plain(fields.get(k))
		if (v is float or v is int) and int(v) > 0:
			sounds[k] = int(v)
	out["SOUNDS"] = sounds


# On the worker: the activities' trees (every skill kit of the tree type 1, in the order of
# their records: ours, the game's order of the tabs is not in the kits) and a tab for each,
# built from the dialog's template. Ours: a tab's picture is that of its tree's first reward
# (the game sets it at run time), its hint the kit record's name.
func _read_plans() -> Dictionary:
	var out := {"nodes": [], "lines": [], "units": [], "plans": [], "tabs": []}
	var ids: Array = []
	for en in storage.toc_entries(GROUP_GENERIC_TREE):
		ids.append([int(en.id), String(en.name)])
	ids.sort_custom(func(a, b): return a[0] < b[0] if (a[1] == PLANS_FIRST) == (b[1] == PLANS_FIRST) else a[1] == PLANS_FIRST)
	var lists := {}
	for en in storage.toc_entries(GROUP_STRINGS):
		if String(en.name).begins_with(PLAN_TEXTS):
			lists[String(en.name)] = int(en.id)
	var plan_look := _plan_look()
	out["level_text"] = String(storage.text(PLAN_STRINGS, PLAN_LEVEL))
	out["look"] = plan_look
	var ground_rect: Rect2 = plan_look.GROUND_RECT
	for pair in ids:
		var rec = JSON.parse_string(storage.record_json(int(pair[0])))
		var g = rec.get("tGenericSkillTree") if rec is Dictionary else null
		if not (g is Dictionary) or int(g.get("bSkillTreeOnPlayer", 0)) == 0 or not (g.get("snoSkillKit") is Dictionary):
			continue
		# the first tree whole; of the others only their kind: a tree is read when its tab is
		# chosen (show_plan)
		var first := (out.plans as Array).is_empty()
		var kit_id := int(g.snoSkillKit.get("sno", -1))
		var got := _peek_kit(kit_id)
		if int(got.type) != PLANS_TREE_TYPE:
			continue
		if first:
			var whole := _read_kit(kit_id, PLANS_TREE_TYPE)
			if (whole.nodes as Array).is_empty():
				continue
			got.nodes = whole.nodes
			got.lines = whole.lines
		got["record"] = int(pair[0])
		# for the log: the tree's record's fields that are not lists (a second sign for a locked
		# tree would be among them)
		if first:
			var plain := {}
			for k in g:
				if not (g[k] is Array):
					plain[k] = g[k]
			print("panel page: plan record %d %s: %s" % [int(pair[0]), String(pair[1]), str(plain).left(3000)])
		got["name"] = String(storage.text(int(lists[PLAN_TEXTS + String(pair[1])]), "Name")) if lists.has(PLAN_TEXTS + String(pair[1])) else String(pair[1])
		got["read"] = first
		got["reputation"] = int(g.snoReputation.get("sno", -1)) if g.get("snoReputation") is Dictionary else -1
		got["levels"] = 0
		if int(got.reputation) > 0:
			var rep = JSON.parse_string(storage.record_json(int(got.reputation)))
			if rep is Dictionary and rep.get(PLAN_LEVELS_FIELD) is Array:
				got["levels"] = (rep.get(PLAN_LEVELS_FIELD) as Array).size()
		var sign = g.get("hRootIcon")
		var sign_handle := int(sign.get("hImageHandle", 0)) if sign is Dictionary else 0
		got["icon"] = kit.dlg.image(sign_handle) if sign_handle != 0 else null
		var under := int(g.get("hBackgroundOverride", 0)) if not (g.get("hBackgroundOverride") is Dictionary) else int(g.hBackgroundOverride.get("hImageHandle", 0))
		if under == 0:
			under = int(plan_look.GROUND)         # the template's own picture
		got["ground"] = kit.dlg.image(under) if under != 0 else null
		got["ground_rect"] = ground_rect
		print("panel page: plan %s (%d): sign %d %s, ground %d %s at %s" % [String(pair[1]), int(pair[0]), sign_handle, "found" if got.icon != null else "MISSING", under, "found" if got.ground != null else "MISSING", str(ground_rect)])
		var tab_icon: Texture2D = got.get("icon")
		for n in got.nodes:
			if tab_icon == null and n.icon != null:
				tab_icon = n.icon
		var b := kit.panel(PLANS_TAB_TEMPLATE, "%s%d" % [PLAN_TAB, (out.plans as Array).size()]) as Button
		if b != null:
			b.text = ""
			b.tooltip_text = String(got.name)
			# the tab's plates: the tiled styles of the style its template stands on (StyleButtons
			# TabSmall: snoBtnTiledStyleNormal, ...SelectedNormal), which the built button lacks
			var fields := kit.raw_fields(PLANS_TAB_TEMPLATE, PLANS_TAB_TEMPLATE)
			kit.add_plates(b, fields)
			if tab_icon != null:
				var pic := TextureRect.new()
				pic.name = PanelKit.ICON_NAME
				pic.texture = tab_icon
				pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
				var w := float(fields.get("nButtonIconWidth", 36))
				var h := float(fields.get("nButtonIconHeight", 36))
				pic.set_anchors_preset(Control.PRESET_CENTER)
				pic.offset_left = -w / 2.0
				pic.offset_right = w / 2.0
				pic.offset_top = -h / 2.0 + float(fields.get("flButtonIconOffsetY", 0))
				pic.offset_bottom = h / 2.0 + float(fields.get("flButtonIconOffsetY", 0))
				b.add_child(pic)
		out.plans.append(got)
		out.tabs.append(b)
	return out


# On the worker: the class's tree and units as plain data and pictures.
func _read(cls: int, units := true) -> Dictionary:
	var out := {"nodes": [], "lines": [], "units": []}
	var c = JSON.parse_string(storage.record_json(cls))
	if not (c is Dictionary):
		return out
	if tree != null and c.get("snoSkillKit") is Dictionary:
		var got := _read_kit(int(c.snoSkillKit.get("sno", -1)))
		out.nodes = got.nodes
		out.lines = got.lines
	if units and c.get("tNecroData") is Dictionary:
		for u in c.tNecroData.get("arNecroArmyUnitTypes", []):
			var power = u.get("snoSkillBarPower")
			if not (power is Dictionary):
				continue
			var unit := {"power": int(power.sno), "name": String(storage.text(int(power.sno), "Name")), "icon": null}
			var p = JSON.parse_string(storage.record_json(unit.power))
			if p is Dictionary and int(p.get("hIconNormal", 0)) != 0:
				unit.icon = kit.dlg.image(int(p.hIconNormal))
			out.units.append(unit)
	return out


func _fill_with(data) -> void:
	if not (data is Dictionary) or panel == null or not is_instance_valid(panel):
		return
	_shown = true
	if data.has("plans"):
		_plans = data.plans
		_plan_level_text = String(data.get("level_text", ""))
		if tree != null and data.get("look") is Dictionary:
			for k in data.look:
				tree.look[k] = data.look[k]
		_plan_tabs = []
		var stack := panel.find_child(PLANS_TABS, true, false) as Control
		for b in data.tabs:
			if b != null and stack != null:
				stack.add_child(b)
				_plan_tabs.append(b)
		# for the log: what the row's record says of its place and what a tab's template holds
		var parts: PackedStringArray = []
		for i in mini(1, _plan_tabs.size()):
			for c in (_plan_tabs[i] as Control).find_children("*", "Control", true, false):
				if true:
					var cst: Dictionary = c.get_meta("ui_style") if c.has_meta("ui_style") and c.get_meta("ui_style") is Dictionary else {}
					parts.append("%s (%s) shown %s at %s size %s images %s" % [c.name, String(cst.get("type", "?")), str((c as Control).visible), str((c as Control).position), str((c as Control).size), str((cst.get("images", {}) as Dictionary).keys())])
		if stack != null:
			var sst: Dictionary = stack.get_meta("ui_style") if stack.has_meta("ui_style") and stack.get_meta("ui_style") is Dictionary else {}
			print("panel page %s: the plans' tabs: %d tabs (locked %s); the row (%s) says %s; a tab holds: %s; its template's fields: %s" % [screen, _plan_tabs.size(), str(PLANS_LOCKED), String(sst.get("type", "?")), str(sst.get("num", {})), "; ".join(parts), str(kit.raw_fields(PLANS_TAB_TEMPLATE, PLANS_TAB_TEMPLATE))])
		if stack != null and _area != Vector2.ZERO:
			place(_area)
		show_plan(0)
	elif tree != null:
		tree.by_id = _bought()
		tree.spent = _hub_level()
		tree.set_tree(data.nodes, data.lines, _ranks())
	_units(data.units)
	print("panel page %s: %d tree nodes, %d lines, %d units, %d plans" % [screen, (data.nodes as Array).size(), (data.lines as Array).size(), (data.units as Array).size(), (data.get("plans", []) as Array).size()])


# The necromancer's unit kinds: an entry of the dialog's own template per kind, named and
# pictured from the kind's power.
func _units(units: Array) -> void:
	var stack := panel.find_child(UNIT_STACK, true, false) as Control
	if stack == null or units.is_empty():
		return
	for u in units:
		var entry := kit.panel(UNIT_TEMPLATE, "UnitEntry_%d" % int(u.power))
		if entry == null:
			return
		for c in entry.find_children(UNIT_NAME, "Label", true, false):
			(c as Label).text = String(u.name)
		if u.icon != null:
			for c in entry.find_children(UNIT_ICON, "Control", true, false):
				var pic := TextureRect.new()
				pic.texture = u.icon
				pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
				(c as Control).add_child(pic)
				pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		stack.add_child(entry)
	if panel.size.x > 0.0:
		kit.dlg._layout_children(panel, panel.get_meta("ui_style"))


# The skill tree's picture: the nodes' pictures over the lines between them, moved by a drag
# and zoomed by the wheel. All of its look is ours (see the head of the file).
class TreeView extends Control:
	var nodes: Array = []
	var lines: Array = []
	var ranks := {}
	var spent := 0                            # the hero's level: a hub is open from its own level on
	var _first := -1                          # the first tier's hub
	var _opened := false                      # the first tier was framed (_first_tier)
	var by_id := false                        # ranks are by node id (the skills object), not by power
	var ground: Texture2D = null              # the picture under the tree (an activities' tree)
	var ground_rect := Rect2()                # its place about the tree's middle, in the templates' pixels
	var root_sign: Texture2D = null           # the root's sign (an activities' tree: its record's)
	var can_take := Callable()                # (node index) -> bool: a rank of it can be taken now
	var top_cover := 0.0                      # how much of the view's top another control lies over (the activities' status)
	signal node_clicked(index: int, button: int)
	var zoom := 0.11
	var _least := INF                         # the zoom of a tree shown whole: the wheel goes back to it
	var middle := Vector2.ZERO               # the tree's point at the view's middle
	var _dragging := false
	var _labels := {}                         # node index -> its rank label
	var _made := false
	var look := {}                            # the page's own values (an inner class does not see them)

	func _init(p_look: Dictionary) -> void:
		look = p_look
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_STOP
		zoom = _first_zoom()

	# A zoom of the record (a template's pixel on the screen) as this view's own (_unit turned about).
	func _zoom_of(key: String, else_it: float) -> float:
		if not look.has(key):
			return else_it
		return float(look[key]) * maxf(float(look.get("POSITION_SCALE", 0.25)), 0.001) / _tall().y

	func _first_zoom() -> float:
		return _zoom_of("UNIT_FIRST", look.TREE_SCALE)

	func set_tree(p_nodes: Array, p_lines: Array, p_ranks: Dictionary) -> void:
		nodes = p_nodes
		lines = p_lines
		ranks = p_ranks
		# the view starts at the first tier's hub (the hub of the least level)
		var first := -1
		for i in nodes.size():
			if int(nodes[i].kind) == 1 and (first < 0 or int(nodes[i].level) < int(nodes[first].level)):
				first = i
		middle = nodes[first].at if first >= 0 else Vector2.ZERO
		_first = first
		_opened = false
		_first_tier(first)
		_whole()
		_make()
		_arrange()

	# OURS (the record gives the view no first place): a class's
	# tree opens on its first tier: the first hub and what hangs on it up to the next hubs, in
	# the middle of the view and no larger than the record's first zoom, smaller when the tier is wider
	# than the view, down to the record's least. The mouse then drags the tree and its wheel zooms.
	func _first_tier(first: int) -> void:
		zoom = _first_zoom()
		if first < 0 or bool(look.get("WHOLE", false)) or size.x < 2.0 or size.y < 2.0:
			return
		var near := {}
		for l in lines:
			for pair in [[int(l.a), int(l.b)], [int(l.b), int(l.a)]]:
				if not near.has(pair[0]):
					near[pair[0]] = []
				(near[pair[0]] as Array).append(pair[1])
		var seen := {first: true}
		var todo: Array = [first]
		while not todo.is_empty():
			var at: int = todo.pop_back()
			for to in near.get(at, []):
				if to < 0 or to >= nodes.size() or seen.has(to) or int(nodes[to].kind) == 1:
					continue
				seen[to] = true
				todo.append(to)
		var box := Rect2(nodes[first].at, Vector2.ZERO)
		for i in seen:
			box = box.expand(nodes[i].at)
		middle = box.get_center()
		var room := size - Vector2(2.0, 2.0) * float(look.get("MARGIN", 0.0))
		if box.size.x > 1.0 and box.size.y > 1.0 and room.x > 1.0 and room.y > 1.0:
			zoom = clampf(minf(room.x / box.size.x, room.y / box.size.y), minf(_zoom_of("UNIT_MIN", look.TREE_ZOOM_MIN), _first_zoom()), _first_zoom())
		_opened = true

	# A tree shown whole (the activities'): the middle of its nodes at the view's middle, zoomed
	# so that all of them lie in the view, less the margin.
	func _whole() -> void:
		if not bool(look.get("WHOLE", false)) or nodes.is_empty() or size.x < 2.0 or size.y < 2.0:
			return
		var box := Rect2(nodes[0].at, Vector2.ZERO)
		for n in nodes:
			box = box.expand(n.at)
		middle = box.get_center()
		var room := size - Vector2(2.0, 2.0) * float(look.get("MARGIN", 0.0)) - Vector2(0.0, top_cover)
		if box.size.x > 1.0 and box.size.y > 1.0 and room.x > 1.0 and room.y > 1.0:
			# the outermost nodes stand whole inside the room (OURS; the game's picture agrees):
			# a node's side is `side` template pixels, each _unit() = zoom * per long
			var side := 0.0
			for v in (look.get("SIZES", {}) as Dictionary).values():
				side = maxf(side, float(v))
			var per := _tall().y / maxf(float(look.get("POSITION_SCALE", 0.25)), 0.001)
			zoom = minf(room.x / (box.size.x + side * per), room.y / (box.size.y * _tall().y + side * per))
			_least = zoom

	func set_ranks(p_ranks: Dictionary) -> void:
		ranks = p_ranks
		for i in _labels:
			var n: Dictionary = nodes[i]
			(_labels[i] as Label).text = "%d/%d" % [_rank(n), int(n.ranks)]

	func _rank(n: Dictionary) -> int:
		return int(ranks.get(int(n.get("id", 0)) if by_id else int(n.power), 0))

	# Why a click did nothing, shown on the node until the next click on it (skills.gd's word:
	# level, points, link, group, max, ...). OURS: the game says it in its tooltip's own lines.
	func tell(index: int, why: String) -> void:
		for c in get_children():
			if c.has_meta("node") and int(c.get_meta("node")) == index:
				(c as Control).tooltip_text = String(nodes[index].name) + ("" if why == "" else "\n(" + why + ")")

	func _size_of(n: Dictionary) -> float:
		# a template's pixel on the screen: the positions' zoom over their own scale
		var unit := _unit()
		var rel := zoom / maxf(look.TREE_SCALE, 0.001)
		match int(n.kind):
			1: return float(look.GATE) * unit if look.has("GATE") else look.NODE_HUB * rel
			2: return float(look.JOINT) * unit if look.has("JOINT") else look.NODE_JOINT * rel
		var sizes: Dictionary = look.get("SIZES", {})
		if sizes.has(int(n.get("type", 0))):
			return float(sizes[int(n.get("type", 0))]) * unit
		return (look.NODE_SKILL if bool(n.get("big", false)) else look.NODE_SMALL) * rel

	func _make() -> void:
		for c in get_children():
			c.queue_free()
		_labels.clear()
		for i in nodes.size():
			var n: Dictionary = nodes[i]
			if int(n.kind) != 0:
				continue
			var pic := TextureRect.new()
			pic.name = "Node_%d" % i
			pic.texture = n.icon
			pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			pic.mouse_filter = Control.MOUSE_FILTER_PASS
			pic.tooltip_text = String(n.name)
			pic.set_meta("node", i)
			pic.gui_input.connect(_node_input.bind(i))
			add_child(pic)
			if bool(n.get("big", false)) and int(n.ranks) > 1 and not bool(look.get("WHOLE", false)):
				var l := Label.new()
				l.text = "%d/%d" % [_rank(n), int(n.ranks)]
				l.add_theme_font_size_override("font_size", look.RANK_SIZE)
				l.add_theme_color_override("font_outline_color", Color.BLACK)
				l.add_theme_constant_override("outline_size", 4)
				l.mouse_filter = Control.MOUSE_FILTER_IGNORE
				pic.add_child(l)
				_labels[i] = l
		_made = true

	# down the screen a unit of an activities' tree is `TALL` of one across (see PLAN_TALL)
	func _tall() -> Vector2:
		return Vector2(1.0, float(look.get("TALL", 1.0)))

	# A template's pixel on the screen. POSITION_SCALE is the template pixels per unit of a
	# node's position along the axis the unit is longest on (a plan's vertical one, TALL times the
	# horizontal): counted from the horizontal one, the plans' nodes, connectors and ground came
	# out TALL times too small against the game's picture (HYPOTHESIS, as both numbers are).
	func _unit() -> float:
		return zoom * _tall().y / maxf(float(look.get("POSITION_SCALE", 0.25)), 0.001)

	# The middle of the view's free part (under what covers its top).
	func _centre() -> Vector2:
		return size / 2.0 + Vector2(0.0, top_cover / 2.0)

	func _point(at: Vector2) -> Vector2:
		return _centre() + (at - middle) * zoom * _tall()

	# A connector's picture along a line: the pattern repeated every `every` pixels, `thick` wide.
	func _draw_chain(path: PackedVector2Array, tex: Texture2D, thick: float, every: float, tint: Color) -> void:
		every = maxf(every, 2.0)
		for i in path.size() - 1:
			var a := path[i]
			var b := path[i + 1]
			var length := a.distance_to(b)
			if length < 0.5:
				continue
			draw_set_transform(a, (b - a).angle(), Vector2.ONE)
			var x := 0.0
			while x < length:
				var part := minf(every, length - x)
				draw_texture_rect_region(tex, Rect2(x, -thick / 2.0, part, thick), Rect2(0.0, 0.0, float(tex.get_width()) * part / every, float(tex.get_height())), tint)
				x += every
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	func _arrange() -> void:
		if not _made:
			return
		for c in get_children():
			if not c.has_meta("node"):
				continue
			var n: Dictionary = nodes[int(c.get_meta("node"))]
			var s := _size_of(n)
			# a modifier's and a passive's picture sits inside its diamond or circle
			var inner := s if int(n.get("type", 0)) == 0 else s * 0.6
			var plates: Dictionary = (look.get("PLATES", {}) as Dictionary).get(int(n.get("type", 0)), {})
			if not plates.is_empty():
				inner = s * float(plates.get("icon", 1.0))
			(c as Control).size = Vector2(inner, inner)
			(c as Control).position = _point(n.at) - Vector2(inner, inner) / 2.0
			for l in c.get_children():
				if l is Label:
					(l as Label).position = Vector2(s * 0.45, s * 0.85)
		queue_redraw()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			if not _opened and not nodes.is_empty():
				_first_tier(_first)   # the view had no size when the tree came
			_whole()
			_arrange()

	# Ours: a node counts as the hero's when it is a hub whose tier is open (the points spent
	# reach its dwNodeRequiredPlayerLevel) or a reward he has a rank of; a line between two such
	# nodes is drawn as bought.
	func _owned(n: Dictionary) -> bool:
		if int(n.kind) == 1:
			return spent >= int(n.level)
		return int(n.kind) == 0 and _rank(n) > 0

	# Whether a line joins the node, through joints only, to the root or to a node the hero has.
	func joined(index: int) -> bool:
		var seen := {index: true}
		var todo: Array = [index]
		while not todo.is_empty():
			var at: int = todo.pop_back()
			for l in lines:
				var other := int(l.b) if int(l.a) == at else (int(l.a) if int(l.b) == at else -1)
				if other < 0 or other >= nodes.size() or seen.has(other):
					continue
				seen[other] = true
				var o: Dictionary = nodes[other]
				if int(o.kind) == 1 or (int(o.kind) == 0 and _rank(o) > 0):
					return true
				if int(o.kind) == 2:
					todo.append(other)
		return false

	func _draw() -> void:
		if texture_filter != CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS:   # for the connectors' pattern (see _plan_look)
			texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		var rel := zoom / maxf(look.TREE_SCALE, 0.001)
		var unit := _unit()
		var plain: Color = look.get("LINE_PLAIN", look.LINE_COLOR)
		var bought: Color = look.get("LINE_BOUGHT", look.HUB_COLOR)
		if ground != null and ground_rect.size.x > 0.0:
			# the picture is in the templates' pixels about the tree's own middle (not stretched)
			draw_texture_rect(ground, Rect2(_centre() + ground_rect.position * unit - middle * zoom * _tall(), ground_rect.size * unit), false)
		for l in lines:
			if int(l.a) < 0 or int(l.b) < 0 or int(l.a) >= nodes.size() or int(l.b) >= nodes.size():
				continue
			var a: Dictionary = nodes[int(l.a)]
			var b: Dictionary = nodes[int(l.b)]
			var path := PackedVector2Array([_point(a.at)])
			for bend in l.bends:
				path.append(_point(bend))
			path.append(_point(b.at))
			# between two hubs: the record's thick connector; elsewhere our thin line
			var thick: float = float(look.LINE_THICK) * unit if look.has("LINE_THICK") and int(a.kind) == 1 and int(b.kind) == 1 else look.LINE_WIDTH * rel
			var has: bool = _owned(a) and _owned(b)
			var chain: Texture2D = look.get("LINE_TEX_BOUGHT" if has else "LINE_TEX", look.get("LINE_TEX"))
			if chain != null and look.has("LINE_THICK"):
				_draw_chain(path, chain, float(look.LINE_THICK) * unit, float(look.get("LINE_REPEAT", 128.0)) * unit, bought if has else plain)
				continue
			draw_polyline(path, bought if has else plain, maxf(1.0, thick), true)
		for index in nodes.size():
			var n: Dictionary = nodes[index]
			var at := _point(n.at)
			var s := _size_of(n)
			var half := s / 2.0
			var diamond := PackedVector2Array([at + Vector2(0, -half), at + Vector2(half, 0), at + Vector2(0, half), at + Vector2(-half, 0), at + Vector2(0, -half)])
			match int(n.kind):
				1:
					var plate: Texture2D = look.get("GATE_OPEN" if _owned(n) else "GATE_LOCKED")
					if plate != null:
						var wide := s * float(look.get("GATE_GROW", 1.0))
						draw_texture_rect(plate, Rect2(at - Vector2(wide, wide) / 2.0, Vector2(wide, wide)), false)
						var mark: Texture2D = root_sign if root_sign != null else look.get("GATE_ICON")
						if mark != null:
							var inset := s * float(look.get("GATE_ICON_INSET", 0.25))
							# ours: a closed tier's picture dimmed (a class's tree; an activities'
							# tree shows its own sign whole)
							draw_texture_rect(mark, Rect2(at - Vector2(half - inset, half - inset), Vector2(s - 2.0 * inset, s - 2.0 * inset)), false, Color.WHITE if _owned(n) or root_sign != null else Color(1, 1, 1, 0.45))
					else:
						draw_colored_polygon(diamond.slice(0, 4), look.HUB_COLOR if _owned(n) else Color(0.1, 0.09, 0.09))
						draw_polyline(diamond, look.FRAME_COLOR, 2.0, true)
				2:
					var dot: Texture2D = look.get("JOINT_OPEN" if _owned(n) else "JOINT_LOCKED", look.get("JOINT_LOCKED"))
					if dot != null:
						var across := s * float(look.get("JOINT_GROW", 1.0))
						draw_texture_rect(dot, Rect2(at - Vector2(across, across) / 2.0, Vector2(across, across)), false)
					else:
						draw_circle(at, half, plain)
				_:
					# the node template's plate by state (ours for the choice: Claimed with a rank,
					# Available when a rank can be taken now, else Unavailable)
					var plates: Dictionary = (look.get("PLATES", {}) as Dictionary).get(int(n.get("type", 0)), {})
					var state := "plain"
					if not plates.is_empty():
						if _rank(n) > 0:
							state = "owned"
						elif plates.has("open") and can_take.is_valid() and bool(can_take.call(index)):
							state = "open"
					var node_plate: Texture2D = plates.get(state) if not plates.is_empty() else null
					if node_plate != null:
						var wide := s * float(plates.get("grow", 1.0))
						draw_texture_rect(node_plate, Rect2(at - Vector2(wide, wide) / 2.0, Vector2(wide, wide)), false)
						continue
					# ours: a skill a square, its modifier a diamond, a passive a circle
					match int(n.get("type", 0)):
						1:
							draw_colored_polygon(diamond.slice(0, 4), Color(0.07, 0.06, 0.06))
							draw_polyline(diamond, look.FRAME_COLOR, 2.0, true)
						2:
							draw_circle(at, half, Color(0.07, 0.06, 0.06))
							draw_arc(at, half, 0.0, TAU, 32, look.FRAME_COLOR, 2.0, true)
						_:
							draw_rect(Rect2(at - Vector2(half, half) - Vector2(2, 2), Vector2(s + 4, s + 4)), Color(0.07, 0.06, 0.06))
							draw_rect(Rect2(at - Vector2(half, half) - Vector2(2, 2), Vector2(s + 4, s + 4)), look.FRAME_COLOR, false, 2.0)

	# A click on a node's picture (a press and a release without a drag between them).
	var _pressed_at := Vector2.INF
	func _node_input(e: InputEvent, index: int) -> void:
		if not (e is InputEventMouseButton):
			return
		var b := e as InputEventMouseButton
		if not b.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			return
		if b.pressed:
			_pressed_at = b.global_position
		elif _pressed_at != Vector2.INF and _pressed_at.distance_to(b.global_position) < 6.0:
			_pressed_at = Vector2.INF
			node_clicked.emit(index, b.button_index)

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton:
			var b := e as InputEventMouseButton
			if b.button_index == MOUSE_BUTTON_LEFT:
				_dragging = b.pressed
			elif b.pressed and b.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
				var by: float = 1.0 + float(look.WHEEL) if look.has("WHEEL") else float(look.TREE_ZOOM_STEP)
				zoom = clampf(zoom * (by if b.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / by),
					minf(_least, _zoom_of("UNIT_MIN", look.TREE_ZOOM_MIN)), _zoom_of("UNIT_MAX", look.TREE_ZOOM_MAX))
				_arrange()
				accept_event()
		elif e is InputEventMouseMotion and _dragging:
			middle -= (e as InputEventMouseMotion).relative / maxf(zoom, 0.001)
			_arrange()
